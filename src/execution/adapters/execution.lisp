(in-package #:ailh-execution-adapters)

;;; Advanced execution facade combining terminal, run_code, adapters, and worktrees

(defun %validate-http-url (url description)
  (unless (and (stringp url) (plusp (length url)) (<= (length url) 2048))
    (error 'browser-adapter-error
           :reason (format nil "~A must be a non-empty URL string." description)))
  (when (or (position #\Null url)
            (some (lambda (character)
                    (member character '(#\Space #\Tab #\Newline #\Return)
                            :test #'char=))
                  url))
    (error 'browser-adapter-error
           :reason (format nil "~A must not contain whitespace or NUL characters." description)))
  (let* ((lower (string-downcase url))
         (scheme (cond
                   ((uiop:string-prefix-p "https://" lower) "https://")
                   ((uiop:string-prefix-p "http://" lower) "http://")
                   (t nil))))
    (unless scheme
      (error 'browser-adapter-error
             :reason (format nil "~A must use http:// or https://, got ~S."
                             description url)))
    (let ((rest (subseq url (length scheme))))
      (when (or (zerop (length rest))
                (char= (char rest 0) #\/))
        (error 'browser-adapter-error
               :reason (format nil "~A must include a host, got ~S." description url)))))
  url)

(defun %normalize-execution-action (action description)
  (let ((key (cond
               ((keywordp action) action)
               ((and (stringp action) (plusp (length action)))
                (intern (string-upcase (substitute #\- #\_ action)) :keyword))
               ((and (symbolp action) action)
                (intern (string-upcase (substitute #\- #\_ (symbol-name action))) :keyword))
               (t nil))))
    (unless key
      (error 'execution-error
             :reason (format nil "~A must be a keyword or string, got ~S."
                             description action)))
    key))

(defun %adapter-ready (adapter)
  (unless (browser-adapter-available-p adapter)
    (error 'browser-adapter-unavailable
           :reason (format nil "Browser adapter ~S is not available; inject a browser adapter."
                           (browser-adapter-name adapter))))
  adapter)

(defun %computer-adapter-ready (adapter)
  (unless (computer-use-adapter-available-p adapter)
    (error 'computer-use-adapter-unavailable
           :reason (format nil "Computer-use adapter ~S is not available; inject an adapter."
                           (computer-use-adapter-name adapter))))
  adapter)

(defclass advanced-execution ()
  ((workspace-root :initarg :workspace-root :reader advanced-execution-workspace-root)
   (workspace-directory :initarg :workspace-directory
                        :reader advanced-execution-workspace-directory)
   (terminal-config :initarg :terminal-config
                    :reader advanced-execution-terminal-config)
   (run-code-adapter :initarg :run-code-adapter
                     :reader advanced-execution-run-code-adapter)
   (worktree-config :initarg :worktree-config
                    :reader advanced-execution-worktree-config)
   (terminal-manager :initarg :terminal-manager
                     :reader advanced-execution-terminal-manager)
   (worktree-manager :initarg :worktree-manager
                     :reader advanced-execution-worktree-manager)
   (browser-adapter :initarg :browser-adapter
                    :reader advanced-execution-browser-adapter)
   (computer-use-adapter :initarg :computer-use-adapter
                         :reader advanced-execution-computer-use-adapter)
   (browser-lock :initform (%make-lock "advanced-execution-browser")
                 :reader %advanced-execution-browser-lock)
   (browser-active-session :initform nil
                           :accessor %advanced-execution-browser-active-session)
   (execution-service :initarg :execution-service
                      :initform nil
                      :reader advanced-execution-execution-service)
   (security-manager :initarg :security-manager
                     :initform nil
                     :reader advanced-execution-security-manager)
   (close-execution-service-p :initarg :close-execution-service-p
                              :initform t
                              :reader %advanced-execution-close-execution-service-p)
   (closed-p :initform nil :accessor %advanced-execution-closed-p))
  (:documentation "Runtime-owned advanced execution services.

Execution-adapter boundary: identity, authorization, trust, and governance
extension seams live in AILH-SECURITY and the decision pipeline, not here;
this facade routes requests through the security/execution protocols and only
applies the resulting decisions and constraints."))

(defun %canonical-directory (value description)
  (handler-case
      (let* ((directory (uiop:ensure-directory-pathname value))
             (true (truename directory)))
        (when (or (null true) (pathname-name true))
          (error 'invalid-execution-config
                 :reason (format nil "~A is not a directory: ~S" description value)))
        (uiop:ensure-directory-pathname true))
    (invalid-execution-config (condition) (error condition))
    (error (condition)
      (error 'invalid-execution-config
             :reason (format nil "Invalid ~A ~S: ~A" description value condition)))))


;;; Advanced execution facade bodies

(defun advanced-execution-terminal-shell (execution)
  "Return the configured terminal shell."
  (check-type execution advanced-execution)
  (terminal-manager-shell (advanced-execution-terminal-manager execution)))

(defun advanced-execution-run-code-config (execution)
  "Return the configured run_code configuration for EXECUTION."
  (check-type execution advanced-execution)
  (run-code-adapter-config (advanced-execution-run-code-adapter execution)))

(defun advanced-execution-code-executables (execution)
  "Return configured language executables for run_code."
  (check-type execution advanced-execution)
  (mapcar (lambda (entry) (getf entry :executable))
          (run-code-config-languages
           (advanced-execution-run-code-config execution))))

(defun advanced-execution-worktree-git-executable (execution)
  "Return the git executable used for worktree operations."
  (check-type execution advanced-execution)
  (worktree-manager-git-executable
   (advanced-execution-worktree-manager execution)))

(defun advanced-execution-workspace-for (execution execution-context fallback)
  "Resolve the active workspace directory for EXECUTION-CONTEXT."
  (check-type execution advanced-execution)
  (worktree-manager-effective-directory
   (advanced-execution-worktree-manager execution)
   execution-context
   (or fallback (advanced-execution-workspace-directory execution))))

(defun %browser-session-id (execution session-id)
  (let ((id (or session-id
                (%with-terminal-lock ((%advanced-execution-browser-lock execution))
                  (%advanced-execution-browser-active-session execution)))))
    (unless (and (stringp id) (plusp (length id)))
      (error 'browser-adapter-error
             :reason "No active browser session; call BROWSER open first or pass :SESSION-ID."))
    id))

(defun %browser-set-active-session (execution session-id)
  (%with-terminal-lock ((%advanced-execution-browser-lock execution))
    (setf (%advanced-execution-browser-active-session execution) session-id)))

(defun %browser-clear-active-session (execution session-id)
  (%with-terminal-lock ((%advanced-execution-browser-lock execution))
    (when (or (null session-id)
              (equal (%advanced-execution-browser-active-session execution) session-id))
      (setf (%advanced-execution-browser-active-session execution) nil))))

(defun %advanced-execution-browser-action-body (execution action
                                                 &key session-id url selector text)
  (check-type execution advanced-execution)
  (when (%advanced-execution-closed-p execution)
    (error 'browser-adapter-error :reason "Advanced execution service is closed."))
  (let* ((adapter (%adapter-ready (advanced-execution-browser-adapter execution)))
         (action-key (%normalize-execution-action action "Browser action")))
    (case action-key
      (:open
       (%validate-http-url url "Browser URL")
       (let* ((result (browser-adapter-open adapter url))
              (id (if (and (stringp result) (plusp (length result)))
                      result
                      (error 'browser-adapter-error
                             :reason "Browser adapter open must return a non-empty session id string."))))
         (%browser-set-active-session execution id)
         (list :action :open :session-id id :result id)))
      (:navigate
       (let ((id (%browser-session-id execution session-id)))
         (%validate-http-url url "Browser URL")
         (list :action :navigate :session-id id
               :result (browser-adapter-navigate adapter id url))))
      (:snapshot
       (let ((id (%browser-session-id execution session-id)))
         (list :action :snapshot :session-id id
               :result (browser-adapter-snapshot adapter id))))
      (:click
       (let ((id (%browser-session-id execution session-id)))
         (unless (and (stringp selector) (plusp (length selector)))
           (error 'browser-adapter-error :reason "Browser click requires a non-empty :SELECTOR."))
         (list :action :click :session-id id
               :result (browser-adapter-click adapter id selector))))
      (:type
       (let ((id (%browser-session-id execution session-id)))
         (unless (and (stringp selector) (plusp (length selector)))
           (error 'browser-adapter-error :reason "Browser type requires a non-empty :SELECTOR."))
         (unless (stringp text)
           (error 'browser-adapter-error :reason "Browser type requires a string :TEXT."))
         (list :action :type :session-id id
               :result (browser-adapter-type adapter id selector text))))
      (:screenshot
       (let ((id (%browser-session-id execution session-id)))
         (list :action :screenshot :session-id id
               :result (browser-adapter-screenshot adapter id))))
      (:close
       (let ((id (%browser-session-id execution session-id)))
         (let ((result (browser-adapter-close adapter id)))
           (%browser-clear-active-session execution id)
           (list :action :close :session-id id :result result))))
      (otherwise
       (error 'browser-adapter-error
              :reason (format nil "Unsupported browser action ~S." action))))))


(defun %advanced-execution-computer-action-body (execution action
                                                 &key x y button text key)
  (check-type execution advanced-execution)
  (when (%advanced-execution-closed-p execution)
    (error 'computer-use-adapter-error :reason "Advanced execution service is closed."))
  (let* ((adapter (%computer-adapter-ready
                   (advanced-execution-computer-use-adapter execution)))
         (action-key (%normalize-execution-action action "Computer action")))
    (case action-key
      (:screenshot
       (list :action :screenshot
             :result (computer-use-adapter-screenshot adapter)))
      (:click
       (unless (and (integerp x) (>= x 0) (integerp y) (>= y 0))
         (error 'computer-use-adapter-error
                :reason "Computer click requires non-negative integer :X and :Y."))
       (let ((effective-button (or button "left")))
         (unless (and (stringp effective-button) (plusp (length effective-button)))
           (error 'computer-use-adapter-error
                  :reason "Computer click :BUTTON must be a non-empty string."))
         (list :action :click
               :result (computer-use-adapter-click adapter x y effective-button))))
      (:type
       (unless (stringp text)
         (error 'computer-use-adapter-error
                :reason "Computer type requires a string :TEXT."))
       (list :action :type
             :result (computer-use-adapter-type adapter text)))
      (:key
       (unless (and (stringp key) (plusp (length key)))
         (error 'computer-use-adapter-error
                :reason "Computer key requires a non-empty :KEY string."))
       (list :action :key
             :result (computer-use-adapter-key adapter key)))
      (otherwise
       (error 'computer-use-adapter-error
              :reason (format nil "Unsupported computer action ~S." action))))))



;;; Unified execution backends and routing helpers

(defun %execution-tool-id (execution-context)
  (and execution-context
       (execution-context-tool-id execution-context)))

(defun %register-backend-when-missing (service backend)
  (unless (execution-service-find-backend service (execution-backend-id backend))
    (execution-service-register-backend service backend))
  service)

(defun %make-backend-result (backend-id value)
  (make-execution-result :backend-id backend-id :status :completed :value value))

(defun %terminal-backend-handler (backend request)
  (declare (ignore backend))
  (let* ((params (ailh-execution-core:execution-request-parameters request))
         (action (getf params :action))
         (manager (getf params :manager))
         (execution-context (getf params :execution-context)))
    (%make-backend-result
     :terminal
     (case action
       (:open
        (%terminal-manager-open-body
         manager execution-context
         :working-directory (getf params :working-directory)
         :mode (getf params :mode)))
       (:send
        (%terminal-manager-send-body
         manager execution-context
         (getf params :session-id)
         (getf params :input)
         :newline (getf params :newline)
         :wait-ms (getf params :wait-ms)))
       (:read
        (%terminal-manager-read-body
         manager execution-context
         (getf params :session-id)
         :wait-ms (getf params :wait-ms)))
       (:close
        (%terminal-manager-close-body manager (getf params :session-id)))
       (otherwise
        (error 'ailh-execution-core:unsupported-execution-operation
               :operation :terminal
               :backend-id :terminal
               :reason (format nil "Unsupported terminal backend action ~S." action)))))))

(defun %browser-backend-handler (backend request)
  (declare (ignore backend))
  (let* ((params (ailh-execution-core:execution-request-parameters request))
         (execution (getf params :execution)))
    (%make-backend-result
     :browser
     (%advanced-execution-browser-action-body
      execution (getf params :action)
      :session-id (getf params :session-id)
      :url (getf params :url)
      :selector (getf params :selector)
      :text (getf params :text)))))

(defun %computer-backend-handler (backend request)
  (declare (ignore backend))
  (let* ((params (ailh-execution-core:execution-request-parameters request))
         (execution (getf params :execution)))
    (%make-backend-result
     :computer
     (%advanced-execution-computer-action-body
      execution (getf params :action)
      :x (getf params :x)
      :y (getf params :y)
      :button (getf params :button)
      :text (getf params :text)
      :key (getf params :key)))))

(defun %worktree-backend-handler (backend request)
  (declare (ignore backend))
  (let* ((params (ailh-execution-core:execution-request-parameters request))
         (action (getf params :action))
         (manager (getf params :manager))
         (execution-context (getf params :execution-context)))
    (%make-backend-result
     :worktree
     (case action
       (:create
        (%worktree-manager-create-body
         manager execution-context (getf params :name)
         :branch (getf params :branch)))
       (:enter
        (%worktree-manager-enter-body manager execution-context (getf params :name)))
       (:exit
        (%worktree-manager-exit-body manager execution-context))
       (:remove
        (%worktree-manager-remove-body manager execution-context (getf params :name)))
       (otherwise
        (error 'ailh-execution-core:unsupported-execution-operation
               :operation :worktree
               :backend-id :worktree
               :reason (format nil "Unsupported worktree backend action ~S." action)))))))

(defun make-terminal-execution-backend ()
  "Create the standard terminal execution backend."
  (make-function-execution-backend
   :id :terminal :name "Terminal execution backend" :operations '(:terminal)
   :handler #'%terminal-backend-handler
   :capabilities (list :operations '(:terminal) :isolation-level :l3)))

(defun make-browser-execution-backend ()
  "Create the standard browser execution backend."
  (make-function-execution-backend
   :id :browser :name "Browser execution backend" :operations '(:browser)
   :handler #'%browser-backend-handler
   :capabilities (list :operations '(:browser) :isolation-level :l3)))

(defun make-computer-execution-backend ()
  "Create the standard computer-use execution backend."
  (make-function-execution-backend
   :id :computer :name "Computer-use execution backend" :operations '(:computer)
   :handler #'%computer-backend-handler
   :capabilities (list :operations '(:computer) :isolation-level :l3)))

(defun make-worktree-execution-backend ()
  "Create the standard worktree execution backend."
  (make-function-execution-backend
   :id :worktree :name "Worktree execution backend" :operations '(:worktree)
   :handler #'%worktree-backend-handler
   :capabilities (list :operations '(:worktree) :isolation-level :l2)))

(defun %local-process-backend-handler (backend request)
  (let* ((parameters (ailh-execution-core:execution-request-parameters request))
         (execution-context (getf parameters :execution-context))
         (prepared (getf parameters :prepared))
         (started (platform-monotonic-seconds))
         (result (execution-execute-prepared-process execution-context prepared))
         (completed (platform-monotonic-seconds))
         (duration (max 0 (- completed started)))
         (stdout (execution-process-result-stdout result))
         (stderr (execution-process-result-stderr result)))
    (make-execution-result
     :execution-id (ailh-execution-core:execution-request-id request)
     :backend-id (execution-backend-id backend)
     :status :completed
     :exit-code (execution-process-result-exit-code result)
     :stdout stdout
     :stderr stderr
     :stdout-truncated-p (execution-process-result-stdout-truncated-p result)
     :stderr-truncated-p (execution-process-result-stderr-truncated-p result)
     :started-at started
     :completed-at completed
     :duration duration
     :resource-usage (list :wall-clock-time duration
                           :process-count 1
                           :output-bytes (+ (length stdout) (length stderr)))
     :value result)))

(defun make-local-process-execution-backend (&key (id :local-process)
                                                   (name "Local process execution backend"))
  "Create the unified execution backend that runs prepared child processes.

The backend executes prepared processes through the execution-context protocol,
so authorization remains at the service boundary and the adapter layer stays
independent of tool-pipeline implementation details."
  (make-function-execution-backend
   :id id
   :name name
   :operations '(:process)
   :handler #'%local-process-backend-handler
   :capabilities (list :operations '(:process)
                       :isolation-level :l3
                       :sandbox-aware-p t)
   :configuration (list :kind :local-process)))

(defun %register-advanced-backends (service)
  (%register-backend-when-missing service (make-terminal-execution-backend))
  (%register-backend-when-missing service (make-browser-execution-backend))
  (%register-backend-when-missing service (make-computer-execution-backend))
  (%register-backend-when-missing service (make-worktree-execution-backend))
  (%register-backend-when-missing service (make-local-process-execution-backend))
  service)

(defun %execute-routed-operation (execution-service security-manager execution-context
                                  operation action resource parameters)
  "Submit one advanced operation through the unified execution backend protocol.

This is an execution-adapter routing helper, not a policy extension point:
identity/tenant/trust inputs and governance/oversight hooks belong to the
security protocol/pipeline, and this helper only forwards request metadata so
the Execution Service authorizes it fail-closed at the Effect boundary."
  (let* ((service (or execution-service
                      (make-execution-service
                       :name "advanced-execution-routed"
                       :default-profile (make-default-execution-profile)
                       :security-manager (or security-manager
                                             (error 'security-manager-missing)))))
         (effective-service (%register-advanced-backends service))
         (tool-id (%execution-tool-id execution-context))
         (request-context (and execution-context
                               (execution-context-context execution-context)))
         (request (make-execution-request
                   :operation operation
                   :parameters parameters
                   :context request-context
                   :tool-id tool-id
                   :principal (and execution-context
                                   (execution-context-principal execution-context))
                   :capability-token
                   (and execution-context
                        (execution-context-capability-token execution-context))
                   :timeout (and execution-context
                                 (execution-context-timeout execution-context))
                   :metadata (append
                              (list :security-action action
                                    :security-resource resource
                                    :execution-operation operation
                                    :execution-action action)
                              (when execution-context
                                (list :permission
                                      (execution-context-permission
                                       execution-context)
                                      :sandbox-policy
                                      (execution-context-sandbox-policy
                                       execution-context))))))
         (result (execution-submit-request effective-service request
                                           :context request-context)))
    (execution-result-value result)))

;;; Telemetry-instrumented execution facade operations

(defun terminal-manager-open (manager execution-context &key working-directory mode)
  "Open a new terminal session through MANAGER."
  (call-with-telemetry-span
   "execution.terminal.open" :execution
   (lambda ()
     (prog1
         (%execute-routed-operation
          (terminal-manager-execution-service manager)
          (terminal-manager-security-manager manager)
          execution-context :terminal :terminal (or working-directory :terminal)
          (list :action :open :manager manager
                :execution-context execution-context
                :working-directory working-directory :mode mode))
       (%execution-record-metric
        "execution.operations" (list :execution.kind "terminal"
                                     :execution.operation "open"))))
   :attributes (%terminal-telemetry-attributes manager "open" :mode mode)))

(defun terminal-manager-send (manager execution-context session-id input
                              &key (newline t) (wait-ms 200))
  "Send INPUT to terminal session IDENTIFIER in MANAGER."
  (call-with-telemetry-span
   "execution.terminal.send" :execution
   (lambda ()
     (prog1
         (%execute-routed-operation
          (terminal-manager-execution-service manager)
          (terminal-manager-security-manager manager)
          execution-context :terminal :terminal session-id
          (list :action :send :manager manager
                :execution-context execution-context
                :session-id session-id :input input
                :newline newline :wait-ms wait-ms))
       (%execution-record-metric
        "execution.operations" (list :execution.kind "terminal"
                                     :execution.operation "send"))))
   :attributes (%terminal-telemetry-attributes manager "send"
                                               :session-id session-id)))

(defun terminal-manager-read (manager execution-context session-id
                              &key (wait-ms 0))
  "Read output from terminal session IDENTIFIER in MANAGER."
  (call-with-telemetry-span
   "execution.terminal.read" :execution
   (lambda ()
     (prog1
         (%execute-routed-operation
          (terminal-manager-execution-service manager)
          (terminal-manager-security-manager manager)
          execution-context :terminal :terminal session-id
          (list :action :read :manager manager
                :execution-context execution-context
                :session-id session-id :wait-ms wait-ms))
       (%execution-record-metric
        "execution.operations" (list :execution.kind "terminal"
                                     :execution.operation "read"))))
   :attributes (%terminal-telemetry-attributes manager "read"
                                               :session-id session-id)))

(defun terminal-manager-close (manager session-id &key execution-context)
  "Close terminal session IDENTIFIER in MANAGER."
  (call-with-telemetry-span
   "execution.terminal.close" :execution
   (lambda ()
     (prog1
         (%execute-routed-operation
          (terminal-manager-execution-service manager)
          (terminal-manager-security-manager manager)
          execution-context :terminal :terminal session-id
          (list :action :close :manager manager
                :execution-context execution-context
                :session-id session-id))
       (%execution-record-metric
        "execution.operations" (list :execution.kind "terminal"
                                     :execution.operation "close"))))
   :attributes (%terminal-telemetry-attributes manager "close"
                                               :session-id session-id)))

(defun worktree-manager-create (manager execution-context name &key branch)
  "Create a worktree named NAME through MANAGER."
  (call-with-telemetry-span
   "execution.worktree.create" :execution
   (lambda ()
     (prog1
         (%execute-routed-operation
          (worktree-manager-execution-service manager)
          (worktree-manager-security-manager manager)
          execution-context :worktree :worktree name
          (list :action :create :manager manager
                :execution-context execution-context
                :name name :branch branch))
       (%execution-record-metric
        "execution.operations" (list :execution.kind "worktree"
                                     :execution.operation "create"))))
   :attributes (%worktree-telemetry-attributes "create" :name name
                                               :branch branch)))

(defun worktree-manager-enter (manager execution-context name)
  "Enter the worktree named NAME through MANAGER."
  (call-with-telemetry-span
   "execution.worktree.enter" :execution
   (lambda ()
     (prog1
         (%execute-routed-operation
          (worktree-manager-execution-service manager)
          (worktree-manager-security-manager manager)
          execution-context :worktree :worktree name
          (list :action :enter :manager manager
                :execution-context execution-context :name name))
       (%execution-record-metric
        "execution.operations" (list :execution.kind "worktree"
                                     :execution.operation "enter"))))
   :attributes (%worktree-telemetry-attributes "enter" :name name)))

(defun worktree-manager-exit (manager execution-context)
  "Exit the current worktree through MANAGER."
  (call-with-telemetry-span
   "execution.worktree.exit" :execution
   (lambda ()
     (prog1
         (%execute-routed-operation
          (worktree-manager-execution-service manager)
          (worktree-manager-security-manager manager)
          execution-context :worktree :worktree :exit
          (list :action :exit :manager manager
                :execution-context execution-context))
       (%execution-record-metric
        "execution.operations" (list :execution.kind "worktree"
                                     :execution.operation "exit"))))
   :attributes (%worktree-telemetry-attributes "exit")))

(defun worktree-manager-remove (manager execution-context name)
  "Remove the worktree named NAME through MANAGER."
  (call-with-telemetry-span
   "execution.worktree.remove" :execution
   (lambda ()
     (prog1
         (%execute-routed-operation
          (worktree-manager-execution-service manager)
          (worktree-manager-security-manager manager)
          execution-context :worktree :worktree name
          (list :action :remove :manager manager
                :execution-context execution-context :name name))
       (%execution-record-metric
        "execution.operations" (list :execution.kind "worktree"
                                     :execution.operation "remove"))))
   :attributes (%worktree-telemetry-attributes "remove" :name name)))

(defun advanced-execution-browser-action (execution action
                                          &key session-id url selector text
                                            execution-context)
  "Execute browser adapter ACTION through the browser backend and return a result plist.

Actions: :OPEN :NAVIGATE :SNAPSHOT :CLICK :TYPE :SCREENSHOT :CLOSE."
  (call-with-telemetry-span
   "execution.browser" :execution
   (lambda ()
     (prog1
         (%execute-routed-operation
          (advanced-execution-execution-service execution)
          (advanced-execution-security-manager execution)
          execution-context :browser :browser (or url action)
          (list :action action :execution execution
                :session-id session-id :url url
                :selector selector :text text
                :execution-context execution-context))
       (%execution-record-metric
        "execution.operations" (list :execution.kind "browser"
                                     :execution.action
                                     (%execution-action-name action)))))
   :attributes (list :execution.kind "browser"
                     :execution.action (%execution-action-name action)
                     :execution.session_id (and session-id session-id))))

(defun advanced-execution-computer-action (execution action
                                           &key x y button text key
                                             execution-context)
  "Execute computer-use adapter ACTION through the computer backend and return a result plist.

Actions: :SCREENSHOT :CLICK :TYPE :KEY."
  (call-with-telemetry-span
   "execution.computer" :execution
   (lambda ()
     (prog1
         (%execute-routed-operation
          (advanced-execution-execution-service execution)
          (advanced-execution-security-manager execution)
          execution-context :computer :computer action
          (list :action action :execution execution
                :x x :y y :button button :text text :key key
                :execution-context execution-context))
       (%execution-record-metric
        "execution.operations" (list :execution.kind "computer"
                                     :execution.action
                                     (%execution-action-name action)))))
   :attributes (list :execution.kind "computer"
                     :execution.action (%execution-action-name action))))

(defun make-advanced-execution (&key workspace-root workspace-directory
                                     (terminal-config (make-terminal-config))
                                     (run-code-config (make-run-code-config))
                                     (worktree-config (make-worktree-config))
                                     browser-adapter computer-use-adapter
                                     execution-service security-manager
                                     (register-backends t)
                                     (close-execution-service-p t))
  "Create an ADVANCED-EXECUTION service bundle for a runtime workspace."
  (check-type terminal-config terminal-config)
  (check-type run-code-config run-code-config)
  (check-type worktree-config worktree-config)
  (unless (or (null execution-service) (typep execution-service 'execution-service))
    (error 'invalid-execution-config
           :reason (format nil "Execution service must be NIL or an EXECUTION-SERVICE, got ~S."
                           execution-service)))
  (unless (or (null security-manager) (typep security-manager 'security-manager))
    (error 'invalid-execution-config
           :reason (format nil "Security manager must be NIL or a SECURITY-MANAGER, got ~S."
                           security-manager)))
  (let* ((root (%canonical-directory workspace-root "Workspace root"))
         (directory (%canonical-directory (or workspace-directory root)
                                          "Workspace directory"))
         (browser (or browser-adapter (make-disabled-browser-adapter)))
         (computer (or computer-use-adapter (make-disabled-computer-use-adapter)))
         (effective-service
           (or execution-service
               (make-execution-service
                :name "advanced-execution"
                :default-profile (make-default-execution-profile)
                :security-manager security-manager)))
         (effective-security-manager
           (or security-manager
               (execution-service-security-manager effective-service)
               (error 'security-manager-missing))))
    (unless (typep browser 'browser-adapter)
      (error 'invalid-execution-config
             :reason (format nil "Browser adapter must be a BROWSER-ADAPTER, got ~S."
                             browser)))
    (unless (typep computer 'computer-use-adapter)
      (error 'invalid-execution-config
             :reason (format nil "Computer-use adapter must be a COMPUTER-USE-ADAPTER, got ~S."
                             computer)))
    (unless (member register-backends '(t nil) :test #'eq)
      (error 'invalid-execution-config
             :reason (format nil "Register-backends must be T or NIL, got ~S."
                             register-backends)))
    (unless (member close-execution-service-p '(t nil) :test #'eq)
      (error 'invalid-execution-config
             :reason (format nil "Close-execution-service-p must be T or NIL, got ~S."
                             close-execution-service-p)))
    (when register-backends
      (%register-advanced-backends effective-service))
    (make-instance 'advanced-execution
                   :workspace-root root
                   :workspace-directory directory
                   :terminal-config terminal-config
                   :run-code-adapter (make-run-code-adapter :config run-code-config)
                   :worktree-config worktree-config
                   :terminal-manager
                   (make-terminal-manager
                    :config terminal-config
                    :execution-service effective-service
                    :security-manager effective-security-manager)
                   :worktree-manager
                   (make-worktree-manager
                    :workspace-root root
                    :config worktree-config
                    :execution-service effective-service
                    :security-manager effective-security-manager)
                   :browser-adapter browser
                   :computer-use-adapter computer
                   :execution-service effective-service
                   :security-manager effective-security-manager
                   :close-execution-service-p close-execution-service-p)))

(defun advanced-execution-close (execution)
  "Close terminal sessions, active browser session, and mark EXECUTION closed."
  (check-type execution advanced-execution)
  (unless (%advanced-execution-closed-p execution)
    (let ((active (%with-terminal-lock ((%advanced-execution-browser-lock execution))
                    (%advanced-execution-browser-active-session execution))))
      (when active
        (ailh-kernel:with-cleanup-errors-ignored
       (browser-adapter-close
                        (advanced-execution-browser-adapter execution) active))
        (%browser-clear-active-session execution nil)))
    (ailh-kernel:with-cleanup-errors-ignored
       (terminal-manager-close-all
                    (advanced-execution-terminal-manager execution)))
    (when (and (%advanced-execution-close-execution-service-p execution)
               (advanced-execution-execution-service execution))
      (ailh-kernel:with-cleanup-errors-ignored
       (close-execution-service (advanced-execution-execution-service execution))))
    (setf (%advanced-execution-closed-p execution) t))
  execution)

(defun advanced-execution-execution-health (execution)
  "Return unified execution service/backend health for EXECUTION."
  (check-type execution advanced-execution)
  (execution-service-health (advanced-execution-execution-service execution)))

(defun advanced-execution-report (execution)
  "Return a summary report of configured advanced execution adapters."
  (check-type execution advanced-execution)
  (let ((browser (advanced-execution-browser-adapter execution))
        (computer (advanced-execution-computer-use-adapter execution)))
    (list :closed-p (%advanced-execution-closed-p execution)
          :terminal (terminal-manager-summary
                     (advanced-execution-terminal-manager execution))
          :run-code (run-code-config-effective-plist
                     (advanced-execution-run-code-config execution))
          :worktrees (worktree-manager-summary
                      (advanced-execution-worktree-manager execution))
          :browser (list :name (browser-adapter-name browser)
                         :available-p (browser-adapter-available-p browser))
          :computer (list :name (computer-use-adapter-name computer)
                          :available-p (computer-use-adapter-available-p computer))
          :execution-service
          (advanced-execution-execution-health execution))))
