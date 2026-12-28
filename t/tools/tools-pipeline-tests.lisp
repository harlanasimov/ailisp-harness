(in-package #:ailh-tests)

(in-suite :ailh-tools-pipeline)

(defmacro pipeline-with-temp-root ((root) &body body)
  (let ((base (gensym "BASE"))
        (path (gensym "PATH")))
    `(let* ((,base (uiop:temporary-directory))
            (,path (merge-pathnames
                    (format nil "ailisp-harness-pipeline-~D-~D/"
                            (get-universal-time) (random 1000000))
                    (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,path)
       (unwind-protect
            (let ((,root (uiop:ensure-directory-pathname (truename ,path))))
              ,@body)
         (when (probe-file ,path)
           (uiop:delete-directory-tree (uiop:ensure-directory-pathname (truename ,path))
                                       :validate t :if-does-not-exist :ignore))))))

(defun pipeline-make-dir (root name)
  (let ((directory (uiop:ensure-directory-pathname (merge-pathnames name root))))
    (ensure-directories-exist directory)
    directory))

(defun pipeline-file (directory name)
  (merge-pathnames name directory))

(defun pipeline-write-file (path content)
  (ensure-directories-exist path)
  (with-open-file (stream path
                          :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
    (write-string content stream))
  path)

(defun pipeline-read-file (path)
  (with-open-file (stream path :direction :input :external-format :utf-8)
    (with-output-to-string (output)
      (loop for character = (read-char stream nil nil)
            while character
            do (write-char character output)))))

(defun pipeline-echo-definition (&key (id :pipeline-echo) (timeout nil)
                                      (host-mode :in-process)
                                      (concurrency-safety :exclusive)
                                      (side-effect-p nil)
                                      output-type output-validator content-projector)
  (make-tool-definition
   :id id
   :description "Pipeline echo."
   :parameters (list (make-tool-parameter :name :text :type 'string :required-p t))
   :output-type (or output-type t)
   :output-validator output-validator
   :content-projector content-projector
   :timeout timeout
   :host-mode host-mode
   :concurrency-safety concurrency-safety
   :side-effect-p side-effect-p))

(defun pipeline-provider-context (provider)
  (let ((context (make-context)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (install-default-model-gateway context)
    context))

(defclass pipeline-fake-sandbox-backend (sandbox-backend)
  ((available-p :initarg :available-p :initform t :reader pipeline-fake-backend-available-p)))

(defmethod sandbox-backend-name ((backend pipeline-fake-sandbox-backend))
  (declare (ignore backend))
  :pipeline-fake)

(defmethod sandbox-backend-available-p ((backend pipeline-fake-sandbox-backend))
  (pipeline-fake-backend-available-p backend))

(defmethod sandbox-backend-enforcement ((backend pipeline-fake-sandbox-backend))
  (if (sandbox-backend-available-p backend)
      (list :level :partial :mechanism :pipeline-fake :available-p t)
      (list :level :none :mechanism :pipeline-fake :available-p nil)))

(test tool-definition-m11-metadata-and-output-contracts
  (let* ((definition
           (make-tool-definition
            :id :m11-meta
            :description "Metadata."
            :parameters (list (make-tool-parameter :name :text :type 'string :required-p t))
            :output-type 'string
            :output-validator (lambda (result context)
                                (declare (ignore context))
                                (string/= "" result))
            :content-projector (lambda (result context)
                                 (declare (ignore context))
                                 (format nil "projected:~A" result))
            :timeout 1.5
            :host-mode :process
            :concurrency-safety :parallel-safe
            :side-effect-p t)))
    (is (eq 'string (tool-definition-output-type definition)))
    (is (functionp (tool-definition-output-validator definition)))
    (is (functionp (tool-definition-content-projector definition)))
    (is (= 1.5 (tool-definition-timeout definition)))
    (is (eq :process (tool-definition-host-mode definition)))
    (is (eq :parallel-safe (tool-definition-concurrency-safety definition)))
    (is (eq t (tool-definition-side-effect-p definition)))
    (is (string= "ok" (validate-tool-output definition "ok")))
    (is (string= "projected:ok" (project-tool-output definition "ok")))
    (signals invalid-tool-output (validate-tool-output definition ""))
    (signals invalid-tool-output (validate-tool-output definition 42))
    (signals invalid-tool-output (project-tool-output definition 42)))
  (signals invalid-tool-definition (make-tool-definition :id :bad :output-type 42))
  (signals invalid-tool-definition (make-tool-definition :id :bad :timeout 0))
  (signals invalid-tool-definition (make-tool-definition :id :bad :host-mode :bogus))
  (signals invalid-tool-definition (make-tool-definition :id :bad :concurrency-safety :bogus))
  (signals invalid-tool-definition (make-tool-definition :id :bad :side-effect-p :yes))
  (signals invalid-tool-definition (make-tool-definition :id :bad :output-validator 42))
  (signals invalid-tool-definition (make-tool-definition :id :bad :content-projector 42))
  (let* ((bad-projector
           (make-tool-definition
            :id :bad-projector
            :content-projector (lambda (result context)
                                 (declare (ignore result context))
                                 42)))
         (failing-validator
           (make-tool-definition
            :id :failing-validator
            :output-validator (lambda (result context)
                                (declare (ignore result context))
                                (error "validator boom")))))
    (signals invalid-tool-output (project-tool-output bad-projector "ok"))
    (signals invalid-tool-output (validate-tool-output failing-validator "ok"))))

(test tool-pipeline-immutable-arguments-hooks-guards-and-approval
  (let* ((definition (pipeline-echo-definition))
         (permission (make-tool-permission :tool-id :pipeline-echo
                                           :requires-approval-p t))
         (events '())
         (order '())
         (handler-calls 0)
         (approval-calls 0)
         (guard-calls 0)
         (handler-seen nil)
         (approval-seen nil)
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :pipeline-echo
                  (lambda (arguments execution-context)
                    (declare (ignore execution-context))
                    (incf handler-calls)
                    (push :handler order)
                    (setf handler-seen (freeze-tool-arguments arguments))
                    (setf (char (getf arguments :text) 0) #\H)
                    (getf arguments :text)))
            :permissions (list permission)
            :pre-execute-hooks
            (list
             (lambda (info)
               (push :hook-1 order)
               (is (string= "original" (getf (getf info :arguments) :text)))
               (list :arguments (list :text "rewritten")))
             (lambda (info)
               (push :hook-2 order)
               (is (string= "rewritten" (getf (getf info :arguments) :text)))
               (let ((copy (getf info :arguments)))
                 (setf (getf copy :text) "hook-mutated")
                 (setf (getf info :arguments) (list :text "hook-mutated")))
               nil))
            :guards
            (list
             (lambda (info)
               (incf guard-calls)
               (push :guard order)
               (is (string= "rewritten" (getf (getf info :arguments) :text)))
               t))
            :approval-hook
            (lambda (request)
              (incf approval-calls)
              (push :approval order)
              (setf approval-seen (freeze-tool-arguments (approval-request-arguments request)))
              (let ((text (getf (approval-request-arguments request) :text)))
                (setf (char text 0) #\A))
              t)
            :timeout 1)))
    (let ((result
            (execute-tool-call
             executor
             (make-tool-call :id "c1" :name :pipeline-echo
                             :arguments (list :text "original"))
             (make-tool-execution-context
              :definition definition
              :observer (lambda (event) (push (freeze-tool-arguments event) events))))))
      (is (string= "Hewritten" result))
      (is (= 1 handler-calls))
      (is (= 1 approval-calls))
      (is (= 1 guard-calls))
      (is (equal '(:handler :approval :guard :hook-2 :hook-1) order))
      (is (equal '(:text "rewritten") handler-seen))
      (is (equal '(:text "rewritten") approval-seen))
      (let* ((permission-event (find :permission events
                                     :key (lambda (event) (getf event :event))))
             (approval-request (find :approval-request events
                                     :key (lambda (event) (getf event :event))))
             (approval-decision (find :approval-decision events
                                      :key (lambda (event) (getf event :event))))
             (intent (find :side-effect-intent events
                           :key (lambda (event) (getf event :event)))))
        (dolist (event (list permission-event approval-request approval-decision intent))
          (is (not (null event)))
          (is (equal '(:text "rewritten") (getf event :arguments))))
        (is (eq permission (getf permission-event :permission)))
        (is (eq t (getf approval-decision :approved-p))))
      (is (equal '(:executions 1 :successes 1 :errors 0 :denials 0
                   :cancellations 0 :timeouts 0 :unknown-outcomes 0 :retries 0)
                 (tool-executor-metrics executor))))
    (let ((context (make-tool-execution-context :definition definition)))
      (is (null (tool-execution-context-permission context)))
      (is (null (tool-execution-context-timeout context)))
      (signals tool-approval-denied
        (execute-tool-call
         (make-standalone-tool-executor
          :handlers (list :pipeline-echo (lambda (arguments execution-context)
                                          (declare (ignore arguments execution-context))
                                          "should-not-run"))
          :permissions (list permission)
          :approval-policy :never)
         (make-tool-call :id "c2" :name :pipeline-echo :arguments '(:text "x"))
         context))
      (is (null (tool-execution-context-permission context))))))

(test tool-pipeline-guard-fail-closed-and-hook-denial
  (let* ((definition (pipeline-echo-definition))
         (handler-called nil)
         (later-guard-called nil)
         (approval-called nil)
         (events '())
         (executor
           (make-standalone-tool-executor
            :handlers (list :pipeline-echo
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (setf handler-called t)
                              "bad"))
            :guards (list (lambda (info)
                            (declare (ignore info))
                            (values nil "blocked by guard"))
                          (lambda (info)
                            (declare (ignore info))
                            (setf later-guard-called t)
                            t))
            :approval-hook (lambda (request)
                             (declare (ignore request))
                             (setf approval-called t)
                             t))))
    (let ((condition
            (handler-case
                (execute-tool-call
                 executor
                 (make-tool-call :id "g1" :name :pipeline-echo :arguments '(:text "x"))
                 (make-tool-execution-context
                  :definition definition
                  :observer (lambda (event) (push (freeze-tool-arguments event) events))))
              (tool-guard-denied (c) c))))
      (is (not (null condition)))
      (is (string= "blocked by guard" (tool-guard-denied-reason condition)))
      (is (eq :guard-1 (tool-guard-denied-guard condition)))
      (is (not handler-called))
      (is (not later-guard-called))
      (is (not approval-called))
      (let ((guard-event (find :guard events
                               :key (lambda (event) (getf event :event)))))
        (is (not (null guard-event)))
        (is (eq nil (getf guard-event :allowed-p))))
      (is (= 1 (getf (tool-executor-metrics executor) :denials)))
      (is (= 1 (getf (tool-executor-metrics executor) :executions)))))
  (let* ((definition (pipeline-echo-definition))
         (handler-called nil)
         (order '())
         (executor
           (make-standalone-tool-executor
            :handlers (list :pipeline-echo
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (setf handler-called t)
                              (push :handler order)
                              "ok"))
            :pre-execute-hooks
            (list (lambda (info)
                    (declare (ignore info))
                    (push :first order)
                    (handler-case (error "guard boom")
                      (error () nil))
                    nil)
                  (lambda (info)
                    (declare (ignore info))
                    (push :second order)
                    (list :deny t :reason "hook denied"))))))
    (signals tool-guard-denied
      (execute-tool-call
       executor
       (make-tool-call :id "g2" :name :pipeline-echo :arguments '(:text "x"))
       (make-tool-execution-context :definition definition)))
    (is (not handler-called))
    (is (equal '(:second :first) order)))
  (let* ((definition (pipeline-echo-definition))
         (second-called nil)
         (executor
           (make-standalone-tool-executor
            :handlers (list :pipeline-echo (lambda (arguments execution-context)
                                             (declare (ignore arguments execution-context))
                                             "ok"))
            :guards (list (lambda (info)
                            (declare (ignore info))
                            (error "guard failure"))
                          (lambda (info)
                            (declare (ignore info))
                            (setf second-called t)
                            t)))))
    (signals tool-guard-denied
      (execute-tool-call
       executor
       (make-tool-call :id "g3" :name :pipeline-echo :arguments '(:text "x"))
       (make-tool-execution-context :definition definition)))
    (is (not second-called)))
  (let* ((definition (pipeline-echo-definition))
         (handler-called nil)
         (executor
           (make-standalone-tool-executor
            :handlers (list :pipeline-echo (lambda (arguments execution-context)
                                             (declare (ignore arguments execution-context))
                                             (setf handler-called t)
                                             "ok"))
            :pre-execute-hooks (list (lambda (info)
                                       (declare (ignore info))
                                       :not-a-plist)))))
    (signals invalid-tool-pipeline
      (execute-tool-call
       executor
       (make-tool-call :id "g4" :name :pipeline-echo :arguments '(:text "x"))
       (make-tool-execution-context :definition definition)))
    (is (not handler-called))))

(test tool-pipeline-retry-timeout-cancellation-output-and-unknown
  (let* ((definition (pipeline-echo-definition))
         (approvals 0)
         (attempts 0)
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :pipeline-echo
                  (lambda (arguments execution-context)
                    (declare (ignore arguments execution-context))
                    (incf attempts)
                    (if (= attempts 1)
                        (error "transient")
                        "recovered")))
            :permissions (list (make-tool-permission :tool-id :pipeline-echo
                                                     :requires-approval-p t))
            :approval-hook (lambda (request)
                             (declare (ignore request))
                             (incf approvals)
                             t)
            :max-attempts 2
            :retry-p (lambda (condition)
                       (typep condition 'simple-error)))))
    (is (string= "recovered"
                 (execute-tool-call
                  executor
                  (make-tool-call :id "r1" :name :pipeline-echo :arguments '(:text "x"))
                  (make-tool-execution-context :definition definition))))
    (is (= 2 attempts))
    (is (= 1 approvals))
    (let ((metrics (tool-executor-metrics executor)))
      (is (= 1 (getf metrics :retries)))
      (is (= 1 (getf metrics :successes)))))
  (let* ((definition (pipeline-echo-definition :timeout 0.05))
         (start (get-internal-real-time))
         (elapsed 0)
         (condition
           (handler-case
               (execute-tool-call
                (make-standalone-tool-executor
                 :handlers (list :pipeline-echo
                                 (lambda (arguments execution-context)
                                   (declare (ignore arguments execution-context))
                                   (sleep 1)
                                   "late")))
                (make-tool-call :id "t1" :name :pipeline-echo :arguments '(:text "x"))
                (make-tool-execution-context :definition definition))
             (tool-timeout-error (c) c))))
    (setf elapsed (/ (float (- (get-internal-real-time) start))
                     internal-time-units-per-second))
    (is (not (null condition)))
    (is (= 0.05 (tool-timeout-error-timeout condition)))
    (is (< elapsed 0.8)))
  (let* ((definition (pipeline-echo-definition))
         (handler-called nil)
         (executor
           (make-standalone-tool-executor
            :handlers (list :pipeline-echo
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (setf handler-called t)
                              "ok"))))
         (condition
           (handler-case
               (execute-tool-call
                executor
                (make-tool-call :id "c1" :name :pipeline-echo :arguments '(:text "x"))
                (make-tool-execution-context
                 :definition definition
                 :cancellation-token (lambda () t)))
             (tool-execution-cancelled (c) c))))
    (is (not (null condition)))
    (is (not handler-called))
    (is (= 1 (getf (tool-executor-metrics executor) :cancellations))))
  (let* ((definition (pipeline-echo-definition
                      :output-type 'string
                      :content-projector (lambda (result context)
                                           (declare (ignore context))
                                           (format nil "projected:~A" result))))
         (executor
           (make-standalone-tool-executor
            :handlers (list :pipeline-echo
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              "value")))))
    (is (string= "projected:value"
                 (execute-tool-call
                  executor
                  (make-tool-call :id "o1" :name :pipeline-echo :arguments '(:text "x"))
                  (make-tool-execution-context :definition definition)))))
  (let* ((definition (pipeline-echo-definition :output-type 'string))
         (executor
           (make-standalone-tool-executor
            :handlers (list :pipeline-echo
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              42)))))
    (signals invalid-tool-output
      (execute-tool-call
       executor
       (make-tool-call :id "o2" :name :pipeline-echo :arguments '(:text "x"))
       (make-tool-execution-context :definition definition)))
    (is (= 1 (getf (tool-executor-metrics executor) :errors))))
  (let* ((definition (pipeline-echo-definition :side-effect-p t))
         (executor
           (make-standalone-tool-executor
            :handlers (list :pipeline-echo
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (error "boom")))))
         (condition
           (handler-case
               (execute-tool-call
                executor
                (make-tool-call :id "u1" :name :pipeline-echo :arguments '(:text "x"))
                (make-tool-execution-context :definition definition))
             (tool-outcome-unknown (c) c))))
    (is (not (null condition)))
    (is (typep (tool-outcome-unknown-cause condition) 'simple-error))
    (is (= 1 (getf (tool-executor-metrics executor) :unknown-outcomes))))
  (let* ((workspace nil)
         (definition (pipeline-echo-definition :side-effect-p t))
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :pipeline-echo
                  (lambda (arguments execution-context)
                    (declare (ignore arguments))
                    (write-tool-file execution-context
                                     (pipeline-file workspace "blocked.txt")
                                     "no"))))))
    (pipeline-with-temp-root (root)
      (setf workspace (pipeline-make-dir root "ws/"))
      (signals tool-permission-denied
        (execute-tool-call
         executor
         (make-tool-call :id "u2" :name :pipeline-echo :arguments '(:text "x"))
         (make-tool-execution-context :definition definition))))))

(test sandbox-policy-and-backend-fail-closed
  (pipeline-with-temp-root (root)
    (let* ((workspace (pipeline-make-dir root "workspace/"))
           (additional (pipeline-make-dir root "additional/"))
           (outside (pipeline-make-dir root "outside/"))
           (nested (pipeline-make-dir workspace "nested/"))
           (existing (pipeline-write-file (pipeline-file nested "read.txt") "readable"))
           (new-file (pipeline-file nested "new.txt"))
           (outside-file (pipeline-file outside "outside.txt"))
           (additional-file (pipeline-write-file (pipeline-file additional "additional.txt") "additional"))
           (read-only (make-sandbox-policy :mode :read-only
                                           :workspace-roots (list workspace)
                                           :additional-roots (list additional)))
           (workspace-write
             (make-sandbox-policy :mode :workspace-write
                                  :workspace-roots (list workspace)
                                  :additional-roots (list additional)))
           (danger (make-sandbox-policy :mode :danger-full-access)))
      (is (eq :workspace-write (sandbox-policy-mode workspace-write)))
      (is (= 1 (length (sandbox-policy-workspace-roots workspace-write))))
      (is (= 1 (length (sandbox-policy-additional-roots workspace-write))))
      (is (eq nil (sandbox-policy-allow-network-p workspace-write)))
      (let ((summary (sandbox-policy-summary workspace-write)))
        (is (eq :workspace-write (getf summary :mode)))
        (is (= 1 (length (getf summary :workspace-roots))))
        (is (= 1 (length (getf summary :additional-roots)))))
      (signals invalid-sandbox-policy (make-sandbox-policy :mode :bogus))
      (signals invalid-sandbox-policy (make-sandbox-policy :workspace-roots "not-a-list"))
      (signals invalid-sandbox-policy (make-sandbox-policy :workspace-roots (list "relative/")))
      (signals invalid-sandbox-policy (make-sandbox-policy :allow-network-p :yes))
      (is (string= (namestring (truename existing))
                   (namestring (sandbox-authorize-path
                                workspace-write existing :read))))
      (is (namestring (sandbox-authorize-path workspace-write new-file :write)))
      (is (namestring (sandbox-authorize-path workspace-write additional-file :read)))
      (signals sandbox-denied
        (sandbox-authorize-path workspace-write additional-file :write))
      (signals sandbox-denied
        (sandbox-authorize-path workspace-write outside-file :read))
      (signals sandbox-denied
        (sandbox-authorize-path read-only new-file :write))
      (is (namestring (sandbox-authorize-path read-only existing :read)))
      (is (namestring (sandbox-authorize-path danger outside-file :write)))
      (let* ((definition (pipeline-echo-definition :side-effect-p t))
             (handler-called nil)
             (events '())
             (executor
               (make-standalone-tool-executor
                :handlers (list :pipeline-echo
                                (lambda (arguments execution-context)
                                  (declare (ignore arguments execution-context))
                                  (setf handler-called t)
                                  "ok"))
                :sandbox-policy workspace-write
                :sandbox-backend (make-unavailable-sandbox-backend
                                  :reason "test unavailable"))))
        (signals sandbox-unavailable
          (execute-tool-call
           executor
           (make-tool-call :id "s1" :name :pipeline-echo :arguments '(:text "x"))
           (make-tool-execution-context
            :definition definition
            :observer (lambda (event) (push (freeze-tool-arguments event) events)))))
        (is (not handler-called))
        (let ((sandbox-event (find :sandbox events
                                   :key (lambda (event) (getf event :event)))))
          (is (not (null sandbox-event)))
          (is (eq nil (getf sandbox-event :allowed-p)))
          (is (eq :unavailable (getf sandbox-event :backend-name)))
          (is (eq :workspace-write (getf (getf sandbox-event :policy-summary) :mode))))
        (is (= 1 (getf (tool-executor-metrics executor) :errors))))
      (let* ((definition (pipeline-echo-definition :side-effect-p t))
             (seen-policy nil)
             (seen-enforcement nil)
             (events '())
             (executor
               (make-standalone-tool-executor
                :handlers (list :pipeline-echo
                                (lambda (arguments execution-context)
                                  (declare (ignore arguments))
                                  (setf seen-policy
                                        (tool-execution-context-sandbox-policy execution-context)
                                        seen-enforcement
                                        (tool-execution-context-sandbox-enforcement execution-context))
                                  "ok"))
                :sandbox-policy workspace-write
                :sandbox-backend
                (make-instance 'pipeline-fake-sandbox-backend :available-p t))))
        (is (string= "ok"
                     (execute-tool-call
                      executor
                      (make-tool-call :id "s2" :name :pipeline-echo :arguments '(:text "x"))
                      (make-tool-execution-context
                       :definition definition
                       :observer (lambda (event) (push (freeze-tool-arguments event) events))))))
        (is (eq workspace-write seen-policy))
        (is (eq :partial (getf seen-enforcement :level)))
        (is (eq :pipeline-fake (getf seen-enforcement :mechanism)))
        (let ((sandbox-event (find :sandbox events
                                   :key (lambda (event) (getf event :event)))))
          (is (not (null sandbox-event)))
          (is (eq t (getf sandbox-event :allowed-p)))
          (is (eq :pipeline-fake (getf sandbox-event :backend-name)))))
      (let* ((definition (pipeline-echo-definition))
             (permission (make-tool-permission
                          :tool-id :pipeline-echo
                          :filesystem-read-roots (list workspace additional)
                          :filesystem-write-roots (list workspace)))
             (context (make-tool-execution-context
                       :definition definition
                       :permission permission
                       :security-manager (default-security-manager)
                       :sandbox-policy read-only)))
        (is (string= "readable" (read-tool-file context existing)))
        (signals sandbox-denied (write-tool-file context new-file "blocked"))
        (is (string= "additional" (read-tool-file context additional-file))))
      (let ((platform (make-platform-sandbox-backend)))
        (is (typep platform 'sandbox-backend))
        (is (member :level (sandbox-backend-enforcement platform)))
        (let ((seatbelt (make-macos-seatbelt-sandbox-backend)))
          (is (eq :macos-seatbelt (sandbox-backend-name seatbelt)))
          (is (eq (if (sandbox-backend-available-p seatbelt) :full :none)
                  (getf (sandbox-backend-enforcement seatbelt) :level))))
        (let ((bwrap (make-linux-bwrap-sandbox-backend)))
          (is (eq :linux-bwrap (sandbox-backend-name bwrap)))
          (is (eq (if (sandbox-backend-available-p bwrap) :full :none)
                  (getf (sandbox-backend-enforcement bwrap) :level))))
        (let ((windows (make-windows-restricted-token-sandbox-backend)))
          (is (eq :windows-restricted-token
                  (sandbox-backend-name windows)))
          (is (not (sandbox-backend-available-p windows))))
        (let ((unavailable (make-unavailable-sandbox-backend)))
          (signals sandbox-unavailable
            (sandbox-backend-wrap-command unavailable workspace-write
                                          "/bin/echo" '("hi") workspace))))
      (let* ((definition (pipeline-echo-definition))
             (permission (make-tool-permission
                          :tool-id :pipeline-echo
                          :process-executables (list "/bin/echo")
                          :process-working-directories (list workspace)))
             (context (make-tool-execution-context
                       :definition definition
                       :permission permission
                       :security-manager (default-security-manager)
                       :sandbox-policy workspace-write
                       :sandbox-backend
                       (make-instance 'pipeline-fake-sandbox-backend
                                      :available-p t))))
        (let ((result (run-tool-process context "/bin/echo" '("hello") :directory workspace)))
          (is (= 0 (tool-process-result-exit-code result)))
          (is (search "hello" (tool-process-result-stdout result)))))
      (let* ((definition (pipeline-echo-definition))
             (permission (make-tool-permission
                          :tool-id :pipeline-echo
                          :process-executables (list "/bin/echo")
                          :process-working-directories (list workspace)))
             (context (make-tool-execution-context
                       :definition definition
                       :permission permission
                       :security-manager (default-security-manager)
                       :sandbox-policy workspace-write
                       :sandbox-backend (make-unavailable-sandbox-backend))))
        (signals sandbox-unavailable
          (run-tool-process context "/bin/echo" '("hello") :directory workspace))))))

(defun pipeline-process-alive-p (pid)
  (handler-case
      (progn (sb-posix:kill pid 0) t)
    (error () nil)))

(test process-cancellation-timeout-and-tree-cleanup
  #+sb-thread
  (pipeline-with-temp-root (root)
    (let* ((workspace (pipeline-make-dir root "work/"))
           (pid-file (pipeline-file workspace "child.pid"))
           (permission
             (make-tool-permission
              :tool-id :process-test
              :process-executables (list "/bin/sh")
              :process-working-directories (list workspace)))
           (definition (pipeline-echo-definition :id :process-test)))
      (let* ((cancelled nil)
             (context
               (make-tool-execution-context
                :definition definition
                :permission permission
                :security-manager (default-security-manager)
                :cancellation-token (lambda () cancelled)))
             (timer (sb-thread:make-thread
                     (lambda ()
                       (sleep 0.2)
                       (setf cancelled t))))
             (start (get-internal-real-time))
             (condition
               (handler-case
                   (run-tool-process
                    context "/bin/sh"
                    (list "-c"
                          (format nil "echo $$ > ~A; sleep 5" (namestring pid-file)))
                    :directory workspace)
                 (tool-execution-cancelled (c) c))))
        (sb-thread:join-thread timer)
        (is (not (null condition)))
        (is (< (/ (float (- (get-internal-real-time) start))
                  internal-time-units-per-second)
               2.0))
        (let ((pid (parse-integer
                    (string-trim '(#\Newline #\Space #\Return)
                                 (pipeline-read-file pid-file)))))
          (sleep 0.2)
          (is (not (pipeline-process-alive-p pid)))))
      (let* ((start (get-internal-real-time))
             (context (make-tool-execution-context
                       :definition definition
                       :permission permission
                       :security-manager (default-security-manager)
                       :timeout 0.2))
             (condition
               (handler-case
                   (run-tool-process
                    context "/bin/sh"
                    (list "-c"
                          (format nil "echo $$ > ~A; sleep 5" (namestring pid-file)))
                    :directory workspace)
                 (tool-timeout-error (c) c))))
        (is (not (null condition)))
        (is (< (/ (float (- (get-internal-real-time) start))
                  internal-time-units-per-second)
               2.0))
        (let ((pid (parse-integer
                    (string-trim '(#\Newline #\Space #\Return)
                                 (pipeline-read-file pid-file)))))
          (sleep 0.2)
          (is (not (pipeline-process-alive-p pid)))))
      (let* ((timeout-definition
               (make-tool-definition
                :id :process-test
                :description "Process timeout test."
                :timeout 0.2))
             (executor
               (make-standalone-tool-executor
                :handlers
                (list :process-test
                      (lambda (arguments execution-context)
                        (declare (ignore arguments))
                        (format nil "exit:~D"
                                (tool-process-result-exit-code
                                 (run-tool-process
                                  execution-context "/bin/sh"
                                  (list "-c"
                                        (format nil "echo $$ > ~A; sleep 5"
                                                (namestring pid-file)))
                                  :directory workspace)))))
                :permissions (list permission)))
             (condition
               (handler-case
                   (execute-tool-call
                    executor
                    (make-tool-call :id "ph1" :name :process-test :arguments nil)
                    (make-tool-execution-context
                     :definition timeout-definition
                     :permission permission))
                 (tool-timeout-error (c) c))))
        (is (not (null condition)))
        (is (= 1 (getf (tool-executor-metrics executor) :timeouts)))
        (let ((pid (parse-integer
                    (string-trim '(#\Newline #\Space #\Return)
                                 (pipeline-read-file pid-file)))))
          (sleep 0.2)
          (is (not (pipeline-process-alive-p pid))))))))

(test agent-pipeline-audit-events-and-replay
  (pipeline-with-temp-root (root)
    (let* ((workspace (pipeline-make-dir root "workspace/"))
           (definition (pipeline-echo-definition :side-effect-p t))
           (permission (make-tool-permission :tool-id :pipeline-echo
                                             :requires-approval-p t))
           (provider
             (make-fake-provider
              :id :fake
              :responses (list (list :tool-calls
                                     (list (list :id "audit-1"
                                                 :name :pipeline-echo
                                                 :arguments (list :text "hi"))))
                               "done")))
           (context (make-provider-context provider))
           (conversation (make-conversation
                          :messages (list (make-user-message "go"))))
           (sandbox-policy (make-sandbox-policy :mode :workspace-write
                                                :workspace-roots (list workspace)))
           (executor
             (make-standalone-tool-executor
              :handlers
              (list :pipeline-echo
                    (lambda (arguments execution-context)
                      (declare (ignore execution-context))
                      (format nil "echo:~A" (getf arguments :text))))
              :permissions (list permission)
              :pre-execute-hooks
              (list (lambda (info)
                      (declare (ignore info))
                      (list :arguments (list :text "rewritten"))))
              :guards (list (lambda (info)
                              (declare (ignore info))
                              t))
              :approval-hook (lambda (request)
                               (declare (ignore request))
                               t)
              :sandbox-policy sandbox-policy
              :sandbox-backend
              (make-instance 'pipeline-fake-sandbox-backend :available-p t)))
           (agent (make-standalone-agent :context context
                              :provider-id :fake
                              :model "m"
                              :conversation conversation
                              :tool-registry (make-tool-registry
                                              :definitions (list definition))
                              :tool-executor executor))
           (result (run-agent agent))
           (log (session-log-freeze (agent-event-log agent)))
           (events (session-log-events log)))
      (is (eq :completed (agent-run-result-stop-reason result)))
      (is (string= "done" (message-content (agent-run-result-final-message result))))
      (let ((permission-event
              (find-if (lambda (event) (typep event 'permission-event)) events))
            (guard-event
              (find-if (lambda (event) (typep event 'tool-guard-event)) events))
            (sandbox-event
              (find-if (lambda (event) (typep event 'sandbox-event)) events))
            (request-event
              (find-if (lambda (event)
                         (and (typep event 'approval-event)
                              (eq :requested (approval-event-phase event))))
                       events))
            (decision-event
              (find-if (lambda (event)
                         (and (typep event 'approval-event)
                              (eq :decided (approval-event-phase event))))
                       events))
            (intent-event
              (find-if (lambda (event) (typep event 'tool-intent-event)) events))
            (tool-result
              (find-if (lambda (event) (typep event 'tool-result-event)) events)))
        (is (not (null permission-event)))
        (is (eq :allowed (permission-event-outcome permission-event)))
        (is (equal '(:text "rewritten") (permission-event-arguments permission-event)))
        (is (not (null guard-event)))
        (is (eq t (tool-guard-event-allowed-p guard-event)))
        (is (eq :guard-1 (tool-guard-event-guard guard-event)))
        (is (equal '(:text "rewritten") (tool-guard-event-arguments guard-event)))
        (is (not (null sandbox-event)))
        (is (eq :workspace-write (sandbox-event-mode sandbox-event)))
        (is (eq :pipeline-fake (sandbox-event-backend-name sandbox-event)))
        (is (eq t (sandbox-event-allowed-p sandbox-event)))
        (is (eq :partial (getf (sandbox-event-enforcement sandbox-event) :level)))
        (is (equal '(:text "rewritten") (sandbox-event-arguments sandbox-event)))
        (is (not (null request-event)))
        (is (equal '(:text "rewritten") (approval-event-arguments request-event)))
        (is (not (null decision-event)))
        (is (eq t (approval-event-approved-p decision-event)))
        (is (equal '(:text "rewritten") (approval-event-arguments decision-event)))
        (is (not (null intent-event)))
        (is (equal '(:text "rewritten") (tool-intent-event-arguments intent-event)))
        (is (not (null tool-result)))
        (is (eq :ok (tool-result-event-status tool-result)))
        (is (eq :completed (tool-result-event-outcome tool-result)))
        (is (string= "echo:rewritten" (tool-result-event-observation tool-result))))
      (let* ((encoded (encode-session-log log))
             (roundtripped
               (let ((*read-eval* nil)
                     (*print-readably* t))
                 (decode-session-log (read-from-string (write-to-string encoded)))))
             (decoded (session-log-events roundtripped)))
        (let ((permission-event
                (find-if (lambda (event) (typep event 'permission-event)) decoded))
              (guard-event
                (find-if (lambda (event) (typep event 'tool-guard-event)) decoded))
              (sandbox-event
                (find-if (lambda (event) (typep event 'sandbox-event)) decoded))
              (tool-result
                (find-if (lambda (event) (typep event 'tool-result-event)) decoded)))
          (is (eq :allowed (permission-event-outcome permission-event)))
          (is (equal '(:text "rewritten") (permission-event-arguments permission-event)))
          (is (eq t (tool-guard-event-allowed-p guard-event)))
          (is (eq :guard-1 (tool-guard-event-guard guard-event)))
          (is (equal '(:text "rewritten") (tool-guard-event-arguments guard-event)))
          (is (eq :workspace-write (sandbox-event-mode sandbox-event)))
          (is (eq :pipeline-fake (sandbox-event-backend-name sandbox-event)))
          (is (eq t (sandbox-event-allowed-p sandbox-event)))
          (is (equal '(:text "rewritten") (sandbox-event-arguments sandbox-event)))
          (is (eq :ok (tool-result-event-status tool-result)))
          (is (eq :completed (tool-result-event-outcome tool-result)))
          (is (string= "echo:rewritten"
                       (tool-result-event-observation tool-result))))))))

(test agent-sandbox-guard-and-unknown-tool-outcomes
  (pipeline-with-temp-root (root)
    (let* ((workspace (pipeline-make-dir root "workspace/"))
           (definition (pipeline-echo-definition :side-effect-p t))
           (handler-called nil)
           (provider
             (make-fake-provider
              :id :fake
              :responses (list (list :tool-calls
                                     (list (list :id "s1"
                                                 :name :pipeline-echo
                                                 :arguments (list :text "hi"))))
                               "after")))
           (executor
             (make-standalone-tool-executor
              :handlers (list :pipeline-echo
                              (lambda (arguments execution-context)
                                (declare (ignore arguments execution-context))
                                (setf handler-called t)
                                "should-not-run"))
              :sandbox-policy (make-sandbox-policy
                               :mode :workspace-write
                               :workspace-roots (list workspace))
              :sandbox-backend (make-unavailable-sandbox-backend
                                :reason "test unavailable")))
           (agent (make-standalone-agent :context (make-provider-context provider)
                              :provider-id :fake
                              :model "m"
                              :conversation (make-conversation
                                             :messages (list (make-user-message "go")))
                              :tool-registry (make-tool-registry
                                              :definitions (list definition))
                              :tool-executor executor))
           (result (run-agent agent))
           (events (session-log-events (agent-event-log agent))))
      (is (eq :completed (agent-run-result-stop-reason result)))
      (is (string= "after" (message-content (agent-run-result-final-message result))))
      (is (not handler-called))
      (let ((sandbox-event
              (find-if (lambda (event) (typep event 'sandbox-event)) events))
            (tool-result
              (find-if (lambda (event) (typep event 'tool-result-event)) events)))
        (is (not (null sandbox-event)))
        (is (eq nil (sandbox-event-allowed-p sandbox-event)))
        (is (eq :unavailable (sandbox-event-backend-name sandbox-event)))
        (is (not (null tool-result)))
        (is (eq :error (tool-result-event-status tool-result)))
        (is (eq :error (tool-result-event-outcome tool-result)))
        (is (typep (tool-result-event-condition tool-result) 'sandbox-unavailable)))))
  (let* ((definition (pipeline-echo-definition))
         (handler-called nil)
         (provider
           (make-fake-provider
            :id :fake
            :responses (list (list :tool-calls
                                   (list (list :id "g1"
                                               :name :pipeline-echo
                                               :arguments (list :text "hi"))))
                             "handled")))
         (executor
           (make-standalone-tool-executor
            :handlers (list :pipeline-echo
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (setf handler-called t)
                              "no"))
            :guards (list (lambda (info)
                            (declare (ignore info))
                            (values nil "agent guard blocked")))))
         (agent (make-standalone-agent :context (make-provider-context provider)
                            :provider-id :fake
                            :model "m"
                            :conversation (make-conversation
                                           :messages (list (make-user-message "go")))
                            :tool-registry (make-tool-registry
                                            :definitions (list definition))
                            :tool-executor executor))
         (result (run-agent agent))
         (events (session-log-events (agent-event-log agent))))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (not handler-called))
    (let ((guard-event
            (find-if (lambda (event) (typep event 'tool-guard-event)) events))
          (tool-result
            (find-if (lambda (event) (typep event 'tool-result-event)) events)))
      (is (not (null guard-event)))
      (is (eq nil (tool-guard-event-allowed-p guard-event)))
      (is (string= "agent guard blocked" (tool-guard-event-reason guard-event)))
      (is (not (null tool-result)))
      (is (eq :error (tool-result-event-status tool-result)))
      (is (eq :denied (tool-result-event-outcome tool-result)))
      (is (typep (tool-result-event-condition tool-result) 'tool-guard-denied))))
  (let* ((definition (pipeline-echo-definition :side-effect-p t))
         (provider
           (make-fake-provider
            :id :fake
            :responses (list (list :tool-calls
                                   (list (list :id "u1"
                                               :name :pipeline-echo
                                               :arguments (list :text "hi"))))
                             "recovered")))
         (executor
           (make-standalone-tool-executor
            :handlers (list :pipeline-echo
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (error "ambiguous side effect")))))
         (agent (make-standalone-agent :context (make-provider-context provider)
                            :provider-id :fake
                            :model "m"
                            :conversation (make-conversation
                                           :messages (list (make-user-message "go")))
                            :tool-registry (make-tool-registry
                                            :definitions (list definition))
                            :tool-executor executor))
         (result (run-agent agent))
         (events (session-log-events (agent-event-log agent)))
         (tool-result
           (find-if (lambda (event) (typep event 'tool-result-event)) events)))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (string= "recovered" (message-content (agent-run-result-final-message result))))
    (is (not (null tool-result)))
    (is (eq :unknown (tool-result-event-status tool-result)))
    (is (eq :unknown (tool-result-event-outcome tool-result)))
    (is (typep (tool-result-event-condition tool-result) 'tool-outcome-unknown))
    (let* ((encoded (encode-session-log (session-log-freeze (agent-event-log agent))))
           (roundtripped
             (let ((*read-eval* nil)
                   (*print-readably* t))
               (decode-session-log (read-from-string (write-to-string encoded)))))
           (decoded-result
             (find-if (lambda (event) (typep event 'tool-result-event))
                      (session-log-events roundtripped))))
      (is (eq :unknown (tool-result-event-status decoded-result)))
      (is (eq :unknown (tool-result-event-outcome decoded-result)))
      (is (typep (tool-result-event-condition decoded-result)
                 'session-replayed-condition))
      (is (search "TOOL-OUTCOME-UNKNOWN"
                  (session-replayed-condition-type-name
                   (tool-result-event-condition decoded-result)))))))

(test agent-parallel-tool-scheduling-is-deterministic
  (let* ((definition (pipeline-echo-definition :id :parallel-echo
                                               :concurrency-safety :parallel-safe))
         (mutex (sb-thread:make-mutex :name "parallel-test"))
         (active 0)
         (max-active 0)
         (handler-order '())
         (provider
           (make-fake-provider
            :id :fake
            :responses
            (list (list :tool-calls
                        (list (list :id "p1" :name :parallel-echo
                                    :arguments (list :text "one"))
                              (list :id "p2" :name :parallel-echo
                                    :arguments (list :text "two"))))
                  "done")))
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :parallel-echo
                  (lambda (arguments execution-context)
                    (declare (ignore execution-context))
                    (let ((text (getf arguments :text)))
                      (sb-thread:with-mutex (mutex)
                        (incf active)
                        (setf max-active (max max-active active))
                        (push text handler-order))
                      (let ((deadline (+ (get-internal-real-time)
                                         (* 0.5 internal-time-units-per-second))))
                        (loop while (and (sb-thread:with-mutex (mutex) (< active 2))
                                         (< (get-internal-real-time) deadline))
                              do (sleep 0.01)))
                      (sb-thread:with-mutex (mutex)
                        (decf active))
                      (format nil "handled:~A" text))))))
         (agent (make-standalone-agent :context (make-provider-context provider)
                            :provider-id :fake
                            :model "m"
                            :conversation (make-conversation
                                           :messages (list (make-user-message "go")))
                            :tool-registry (make-tool-registry
                                            :definitions (list definition))
                            :tool-executor executor))
         (result (run-agent agent))
         (events (session-log-events (agent-event-log agent)))
         (messages (conversation-messages (agent-conversation agent))))
    (is (eq t (agent-parallel-tool-execution-p agent)))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (= 2 max-active))
    (is (equal '("one" "two") (sort (copy-list handler-order) #'string<)))
    (is (equal '(:user :assistant :tool :tool :assistant)
               (mapcar #'message-role messages)))
    (is (string= "p1" (message-tool-call-id (third messages))))
    (is (string= "handled:one" (message-content (third messages))))
    (is (string= "p2" (message-tool-call-id (fourth messages))))
    (is (string= "handled:two" (message-content (fourth messages))))
    (let ((tool-call-events
            (remove-if-not (lambda (event) (typep event 'tool-call-event)) events))
          (tool-results
            (remove-if-not (lambda (event) (typep event 'tool-result-event)) events)))
      (is (equal '("p1" "p2")
                 (mapcar (lambda (event)
                           (tool-call-id (tool-call-event-tool-call event)))
                         tool-call-events)))
      (is (equal '("p1" "p2")
                 (mapcar #'tool-result-event-tool-call-id tool-results)))
      (is (equal '("handled:one" "handled:two")
                 (mapcar #'tool-result-event-observation tool-results)))
      (is (equal '(:completed :completed)
                 (mapcar #'tool-result-event-outcome tool-results))))
    (let* ((trace (agent-trace agent))
           (tool-steps
             (remove-if-not (lambda (step) (typep step 'tool-step))
                            (agent-trace-steps trace))))
      (is (= 2 (length tool-steps)))
      (is (equal '("p1" "p2")
                 (mapcar (lambda (step)
                           (tool-call-id (tool-step-tool-call step)))
                         tool-steps)))
      (is (equal '("handled:one" "handled:two")
                 (mapcar #'tool-step-result tool-steps))))
    (let ((metrics (tool-executor-metrics executor)))
      (is (= 2 (getf metrics :executions)))
      (is (= 2 (getf metrics :successes)))))
  (let* ((definition (pipeline-echo-definition :id :parallel-echo))
         (mutex (sb-thread:make-mutex :name "exclusive-test"))
         (active 0)
         (max-active 0)
         (provider
           (make-fake-provider
            :id :fake
            :responses
            (list (list :tool-calls
                        (list (list :id "e1" :name :parallel-echo
                                    :arguments (list :text "one"))
                              (list :id "e2" :name :parallel-echo
                                    :arguments (list :text "two"))))
                  "done")))
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :parallel-echo
                  (lambda (arguments execution-context)
                    (declare (ignore execution-context))
                    (sb-thread:with-mutex (mutex)
                      (incf active)
                      (setf max-active (max max-active active)))
                    (sleep 0.05)
                    (sb-thread:with-mutex (mutex)
                      (decf active))
                    (format nil "handled:~A" (getf arguments :text))))))
         (agent (make-standalone-agent :context (make-provider-context provider)
                            :provider-id :fake
                            :model "m"
                            :conversation (make-conversation
                                           :messages (list (make-user-message "go")))
                            :tool-registry (make-tool-registry
                                            :definitions (list definition))
                            :tool-executor executor
                            :parallel-tool-execution-p nil))
         (result (run-agent agent)))
    (is (eq :completed (agent-run-result-stop-reason result)))
    (is (= 1 max-active))))

(test agent-tool-process-cancellation-stops-run-and-child
  #+sb-thread
  (pipeline-with-temp-root (root)
    (let* ((workspace (pipeline-make-dir root "work/"))
           (pid-file (pipeline-file workspace "agent-child.pid"))
           (definition (make-tool-definition
                        :id :agent-process
                        :description "Run a child process."))
           (permission (make-tool-permission
                        :tool-id :agent-process
                        :process-executables (list "/bin/sh")
                        :process-working-directories (list workspace)))
           (provider
             (make-fake-provider
              :id :fake
              :responses (list (list :tool-calls
                                     (list (list :id "proc-1"
                                                 :name :agent-process
                                                 :arguments nil)))
                               "must-not-complete")))
           (executor
             (make-standalone-tool-executor
              :handlers
              (list :agent-process
                    (lambda (arguments execution-context)
                      (declare (ignore arguments))
                      (let ((result
                              (run-tool-process
                               execution-context
                               "/bin/sh"
                               (list "-c"
                                     (format nil "echo $$ > ~A; sleep 5"
                                             (namestring pid-file)))
                               :directory workspace)))
                        (format nil "exit:~D" (tool-process-result-exit-code result)))))
              :permissions (list permission)))
           (token (make-cancellation-token))
           (agent (make-standalone-agent :context (make-provider-context provider)
                              :provider-id :fake
                              :model "m"
                              :conversation (make-conversation
                                             :messages (list (make-user-message "go")))
                              :tool-registry (make-tool-registry
                                              :definitions (list definition))
                              :tool-executor executor
                              :cancellation-token token))
           (thread nil)
           (result nil))
      (setf thread
            (sb-thread:make-thread
             (lambda ()
               (setf result (run-agent agent)))))
      (sleep 0.3)
      (agent-cancel agent "stop tool process")
      (sb-ext:with-timeout 5
        (sb-thread:join-thread thread))
      (is (eq :cancelled (agent-run-result-stop-reason result)))
      (let* ((events (session-log-events (agent-event-log agent)))
             (tool-result
               (find-if (lambda (event) (typep event 'tool-result-event)) events)))
        (is (not (null tool-result)))
        (is (eq :cancelled (tool-result-event-status tool-result)))
        (is (eq :cancelled (tool-result-event-outcome tool-result)))
        (is (typep (tool-result-event-condition tool-result)
                   'tool-execution-cancelled)))
      (let ((pid (parse-integer
                  (string-trim '(#\Newline #\Space #\Return)
                               (pipeline-read-file pid-file)))))
        (sleep 0.2)
        (is (not (pipeline-process-alive-p pid)))))))

(test tool-pipeline-requires-explicit-security-manager
  (let* ((definition (pipeline-echo-definition))
         (handler-called nil)
         (executor
           (make-tool-executor
            :handlers
            (list :pipeline-echo
                  (lambda (arguments execution-context)
                    (declare (ignore arguments execution-context))
                    (setf handler-called t)
                    "ok"))))
         (call (make-tool-call :id "no-manager"
                               :name :pipeline-echo
                               :arguments '(:text "x"))))
    (signals security-manager-missing
      (execute-tool-call
       executor call
       (make-tool-execution-context :definition definition)))
    (is (not handler-called))
    (let ((context (make-context)))
      (install-default-security-manager context)
      (is (string= "ok"
                   (execute-tool-call
                    executor call
                    (make-tool-execution-context
                     :definition definition
                     :context context))))
      (is-true handler-called)))
  (signals security-manager-missing
    (ailh-tools:authorize-tool-operation
     (make-tool-execution-context) :tool-call :target)))

(test tool-execution-routes-through-effect-pipeline-and-propagates-cancellation
  (let* ((kernel (make-kernel))
         (pipeline (kernel-effect-pipeline kernel))
         (root-scope (kernel-root-scope kernel))
         (definition (pipeline-echo-definition :id :effect-echo :side-effect-p t))
         (calls 0)
         (executor
           (make-standalone-tool-executor
            :effect-pipeline pipeline
            :handlers (list :effect-echo
                            (lambda (arguments execution-context)
                              (declare (ignore execution-context))
                              (incf calls)
                              (format nil "effect:~A" (getf arguments :text)))))))
    (is (eq pipeline (tool-executor-effect-pipeline executor)))
    (is (not (null (effect-pipeline-handler pipeline :tool/execute))))
    (let ((security-manager (default-security-manager)))
      (let* ((execution-context
               (make-tool-execution-context
                :context (kernel-context kernel)
                :scope root-scope
                :definition definition
                :security-manager security-manager))
             (call (make-tool-call :id "c1" :name :effect-echo :arguments '(:text "hi"))))
        (is (string= "effect:hi" (execute-tool-call executor call execution-context)))
        (let ((record (car (last (effect-pipeline-audit-records pipeline)))))
          (is (eq :tool/execute (getf record :effect-type)))
          (is (eq :succeeded (getf record :status)))
          (is (eq (scope-id root-scope) (getf record :scope-id)))
          (is (eq :effect-echo (getf (getf record :metadata) :tool-id)))
          (is (string= "c1" (getf (getf record :metadata) :tool-call-id)))))
      (let* ((token (make-cancellation-token))
             (canceled-context
               (make-tool-execution-context
                :context (kernel-context kernel)
                :scope root-scope
                :definition definition
                :security-manager security-manager
                :cancellation-token token))
             (canceled-call (make-tool-call :id "c2" :name :effect-echo :arguments '(:text "bye"))))
        (cancel-cancellation-token token "stop")
        (signals tool-execution-cancelled
          (execute-tool-call executor canceled-call canceled-context))
        (is (= 1 calls))
        (let ((record (car (last (effect-pipeline-audit-records pipeline)))))
          (is (eq :tool/execute (getf record :effect-type)))
          (is (eq :cancelled (getf record :status)))
          (is (eq :effect-echo (getf (getf record :metadata) :tool-id))))))))

(test agent-parallel-tool-calls-run-in-managed-fibers
  (let ((platform (default-native-platform)))
    (when (platform-threading-supported-p platform)
      (with-platform (platform)
        (let* ((kernel (ensure-model-effect-handlers-for-kernel (make-kernel)))
               (context (make-context :parent (kernel-context kernel)))
               (definition (pipeline-echo-definition
                            :id :fiber-echo
                            :concurrency-safety :parallel-safe))
               (lock (make-lock :name "k11-tool-fibers"))
               (fibers '())
               (contexts '())
               (provider (make-fake-provider
                          :id :fake
                          :responses
                          (list (list :tool-calls
                                      (list (list :id "a" :name :fiber-echo
                                                  :arguments (list :text "a"))
                                            (list :id "b" :name :fiber-echo
                                                  :arguments (list :text "b"))))
                                "done")))
               (executor
                 (make-standalone-tool-executor
                  :handlers (list :fiber-echo
                                  (lambda (arguments execution-context)
                                    (declare (ignore execution-context))
                                    (let ((fiber (current-fiber))
                                          (kernel-context (current-context)))
                                      (with-lock (lock)
                                        (push fiber fibers)
                                        (push kernel-context contexts)))
                                    (format nil "fiber:~A" (getf arguments :text))))))
               (agent (make-standalone-agent
                       :context (progn
                                  (install-provider-registry
                                   context
                                   (make-provider-registry :providers (list provider)))
                                  (install-default-model-gateway context)
                                  context)
                       :provider-id :fake
                       :model "m"
                       :conversation (make-conversation
                                      :messages (list (make-user-message "run tools")))
                       :tool-registry (make-tool-registry
                                        :definitions (list definition))
                       :tool-executor executor)))
          (let ((result (run-agent agent)))
            (is (eq :completed (agent-run-result-stop-reason result)))
            (is (= 2 (length fibers)))
            (is (= 2 (length contexts)))
            (is (every (lambda (fiber) (and (typep fiber 'fiber)
                                           (fiber-completed-p fiber)))
                       fibers))
            (is (not (eq (first fibers) (second fibers))))
            (is (every (lambda (item) (eq kernel (context-kernel item)))
                       contexts))))))))
