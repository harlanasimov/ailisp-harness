(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.cli.m21)

(defmacro m21-with-temp-dir ((pathname) &body body)
  (let ((base (gensym "BASE"))
        (raw (gensym "RAW")))
    `(let* ((,base (uiop:temporary-directory))
            (,raw (merge-pathnames
                   (format nil "lisp-harness-m21-~D-~D/"
                           (get-universal-time) (random 1000000))
                   (uiop:ensure-directory-pathname ,base))))
       (ensure-directories-exist ,raw)
       (unwind-protect
            (let ((,pathname (uiop:ensure-directory-pathname (truename ,raw))))
              ,@body)
         (when (probe-file ,raw)
           (uiop:delete-directory-tree
            (uiop:ensure-directory-pathname (truename ,raw))
            :validate t :if-does-not-exist :ignore))))))

(defun m21-cli-run (arguments &key input profile
                                    (interactive-p nil interactive-p-supplied-p)
                                    on-event)
  (let ((output (make-string-output-stream))
        (error-output (make-string-output-stream)))
    (let ((args (list arguments
                      :input (or input (make-string-input-stream ""))
                      :output output
                      :error-output error-output
                      :profile profile
                      :on-event on-event)))
      (when interactive-p-supplied-p
        (setf args (append args (list :interactive-p interactive-p))))
      (let ((code (apply #'run-cli args)))
        (values code
                (get-output-stream-string output)
                (get-output-stream-string error-output))))))

(defun m21-make-profile (provider &key workspace-root
                                     sandbox-mode approval-policy
                                     additional-roots (max-turns 6)
                                     (session-backend (make-memory-session-backend)))
  (let* ((context (make-context))
         (config (make-runtime-config
                  :id "m21-cli"
                  :workspace-root workspace-root
                  :workspace-directory workspace-root
                  :sandbox-mode (or sandbox-mode :workspace-write)
                  :approval-policy (or approval-policy :ask)
                  :additional-roots additional-roots)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (let ((kernel (make-kernel :context context)))
      (make-headless-profile :id "m21-cli"
                             :context context
                             :kernel kernel
                             :session-backend session-backend
                             :provider-id :fake
                             :model "fake-model"
                             :max-turns max-turns
                             :runtime-config config))))

(defun m21-make-runtime-host (provider &key workspace-root event-limit
                                            sandbox-mode approval-policy
                                            additional-roots approval-timeout)
  (let* ((context (make-context))
         (config (make-runtime-config
                  :id "m21-host"
                  :workspace-root workspace-root
                  :workspace-directory workspace-root
                  :sandbox-mode (or sandbox-mode :workspace-write)
                  :approval-policy (or approval-policy :ask)
                  :additional-roots additional-roots)))
    (install-provider-registry
     context
     (make-provider-registry :providers (list provider)))
    (let* ((runtime (make-runtime :context context :config config))
           (host (make-control-host
                  :context context
                  :agent-factory (runtime-make-agent-factory runtime)
                  :approval-timeout approval-timeout
                  :event-limit (or event-limit 1024))))
      (values host runtime context))))

(defun m21-collect-until-finished (host cursor run-id &key (timeout 5))
  (let ((events '())
        (deadline (+ (get-internal-real-time)
                     (round (* timeout internal-time-units-per-second))))
        (finished nil))
    (loop
      (handler-case
          (let ((batch (control-host-follow host :after cursor :limit 128)))
            (setf cursor (getf batch :cursor))
            (dolist (event (getf batch :events))
              (push (list :time (get-internal-real-time) :event event) events)
              (when (and (eq (getf event :type) :run.finished)
                         (equal (getf (getf event :data) :run-id) run-id))
                (setf finished event))))
        (error () nil))
      (when finished (return))
      (when (>= (get-internal-real-time) deadline)
        (error "Timed out waiting for run ~A" run-id))
      (sleep 0.01))
    (values (nreverse events) finished)))

(defun m21-event-types (timed-events)
  (mapcar (lambda (entry) (getf (getf entry :event) :type)) timed-events))

(test m21-control-host-live-stream-events-order-usage-and-tools
  (m21-with-temp-dir (workspace)
    (let* ((provider
             (make-fake-provider
              :id :fake
              :stream-responses
              (list (list :deltas '("first " "second")
                          :finish-reason :stop
                          :usage '(:prompt-tokens 10
                                   :completion-tokens 4
                                   :total-tokens 14)
                          :chunk-delay 0.08)))))
      (multiple-value-bind (host runtime context)
          (m21-make-runtime-host provider :workspace-root workspace)
        (declare (ignore context))
        (unwind-protect
             (progn
               (control-host-create-agent host
                                          :id "stream-agent"
                                          :provider-id :fake
                                          :model "fake-model"
                                          :streaming-p t)
               (let* ((cursor (control-host-current-cursor host))
                      (started (control-host-start-agent-prompt
                                host "stream-agent" "hello"))
                      (run-id (getf started :run-id)))
                 (multiple-value-bind (timed-events finished)
                     (m21-collect-until-finished host cursor run-id)
                   (let* ((types (m21-event-types timed-events))
                          (delta-entry
                            (find :assistant.delta timed-events
                                  :key (lambda (entry)
                                         (getf (getf entry :event) :type))))
                          (finish-entry
                            (find :run.finished timed-events
                                  :key (lambda (entry)
                                         (getf (getf entry :event) :type))))
                          (sequences
                            (mapcar (lambda (entry)
                                      (getf (getf entry :event) :sequence))
                                    timed-events)))
                     (is (member :turn.started types))
                     (is (member :step.started types))
                     (is (member :assistant.delta types))
                     (is (member :assistant.usage types))
                     (is (member :assistant.stream-finished types))
                     (is (member :step.finished types))
                     (is (member :turn.finished types))
                     (is (member :run.finished types))
                     (is (every (lambda (left right) (< left right))
                                sequences (cdr sequences)))
                     (is (not (null delta-entry)))
                     (is (not (null finish-entry)))
                     (is (< (getf delta-entry :time)
                            (getf finish-entry :time)))
                     (is (string= "first "
                                  (getf (getf (getf delta-entry :event) :data) :text)))
                     (is (eq :completed (getf (getf finished :data) :status)))
                     (is (string= "first second"
                                  (getf (getf finished :data) :final-message)))
                     (is (= 14 (getf (getf (getf finished :data) :usage)
                                     :total-tokens)))))))
          (ignore-errors (runtime-close runtime)))))))

(test m21-control-host-tool-lifecycle-step-events-and-cancellation
  (m21-with-temp-dir (workspace)
    (with-open-file (stream (merge-pathnames "sample.txt" workspace)
                            :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
      (write-string "sample-data" stream))
    (let ((provider
            (make-fake-provider
             :id :fake
             :responses
             (list (list :tool-calls
                         (list (list :id "call-1"
                                     :name :read
                                     :arguments (list :path "sample.txt")))
                         :finish-reason :tool-calls)
                   "read complete"))))
      (multiple-value-bind (host runtime context)
          (m21-make-runtime-host provider :workspace-root workspace)
        (declare (ignore context))
        (unwind-protect
             (progn
               (control-host-create-agent host
                                          :id "tool-agent"
                                          :provider-id :fake
                                          :model "fake-model")
               (let* ((cursor (control-host-current-cursor host))
                      (started (control-host-start-agent-prompt
                                host "tool-agent" "read sample"))
                      (run-id (getf started :run-id)))
                 (multiple-value-bind (timed-events finished)
                     (m21-collect-until-finished host cursor run-id)
                   (let* ((types (m21-event-types timed-events))
                          (finished-tool
                            (find :tool.finished timed-events
                                  :key (lambda (entry)
                                         (getf (getf entry :event) :type))))
                          (data (and finished-tool
                                     (getf (getf finished-tool :event) :data))))
                     (is (member :tool.requested types))
                     (is (member :tool.started types))
                     (is (member :tool.finished types))
                     (is (member :step.finished types))
                     (is (eq :completed (getf (getf finished :data) :status)))
                     (is (not (null data)))
                     (is (eq :ok (getf data :status)))
                     (is (eq :completed (getf data :outcome)))
                     (is (search "sample-data" (or (getf data :output-preview) "")))))))
          (ignore-errors (runtime-close runtime)))))
    ;; Cooperative cancellation mid-stream.
    (let* ((slow-provider
             (make-fake-provider
              :id :slow
              :stream-responses
              (list (list :deltas '("one" "two" "three")
                          :finish-reason :stop
                          :chunk-delay 0.15))))
           (cancel-host nil)
           (cancel-runtime nil)
           (cancel-context nil))
      (multiple-value-setq (cancel-host cancel-runtime cancel-context)
        (m21-make-runtime-host slow-provider :workspace-root workspace))
      (unwind-protect
           (progn
             (control-host-create-agent cancel-host
                                        :id "cancel-agent"
                                        :provider-id :slow
                                        :model "fake-model"
                                        :streaming-p t)
             (let* ((cursor (control-host-current-cursor cancel-host))
                    (started (control-host-start-agent-prompt
                              cancel-host "cancel-agent" "stream"))
                    (run-id (getf started :run-id))
                    (saw-delta nil)
                    (deadline (+ (get-internal-real-time)
                                 (round (* 5 internal-time-units-per-second)))))
               (loop until saw-delta do
                 (let ((batch (control-host-follow
                               cancel-host :after cursor :limit 64)))
                   (setf cursor (getf batch :cursor))
                   (dolist (event (getf batch :events))
                     (when (eq (getf event :type) :assistant.delta)
                       (setf saw-delta t))))
                 (when (>= (get-internal-real-time) deadline)
                   (error "No streaming delta observed for cancellation test."))
                 (unless saw-delta (sleep 0.01)))
               (control-host-cancel-agent cancel-host "cancel-agent"
                                          :reason "Test cancellation")
               (let ((finished
                       (control-host-wait-for-run cancel-host run-id
                                                  :timeout 5)))
                 (is (eq :cancelled (getf finished :status)))
                 (is (eq :cancelled (getf finished :stop-reason))))))
        (ignore-errors (runtime-close cancel-runtime))))))

(test m21-control-host-approval-timeout-fails-closed
  (m21-with-temp-dir (workspace)
    (let* ((provider
             (make-fake-provider
              :id :fake
              :responses
              (list (list :tool-calls
                          (list (list :id "bash-timeout" :name :bash
                                      :arguments (list :command
                                                       "printf timeout > timeout.txt")))
                          :finish-reason :tool-calls)
                    "after timeout")))
           (started-at (get-internal-real-time)))
      (multiple-value-bind (host runtime context)
          (m21-make-runtime-host provider
                                 :workspace-root workspace
                                 :approval-timeout 0.05)
        (declare (ignore context))
        (unwind-protect
             (progn
               (control-host-create-agent host
                                          :id "timeout-agent"
                                          :provider-id :fake
                                          :model "fake-model")
               (let ((summary (control-host-prompt host "timeout-agent"
                                                   "run shell" :wait t)))
                 (is (eq :completed (getf summary :status)))
                 (is (string= "after timeout" (getf summary :final-message)))
                 (is (null (probe-file (merge-pathnames "timeout.txt" workspace))))
                 (is (< (- (get-internal-real-time) started-at)
                        (round (* 3 internal-time-units-per-second))))
                 (let ((approvals (control-host-approvals host)))
                   (is (= 1 (length approvals)))
                   (is (eq :denied (getf (first approvals) :status)))
                   (is (eq t (getf (first approvals) :timed-out-p))))))
          (ignore-errors (runtime-close runtime)))))))

(test m21-cli-streaming-first-token-and-cancel
  (m21-with-temp-dir (workspace)
    (let* ((provider
             (make-fake-provider
              :id :fake
              :stream-responses
              (list (list :deltas '("one " "two")
                          :finish-reason :stop
                          :usage '(:prompt-tokens 5 :completion-tokens 2 :total-tokens 7)
                          :chunk-delay 0.08))))
           (profile (m21-make-profile provider :workspace-root workspace))
           (seen '()))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "--stream" "run" "hello")
                       :profile profile
                       :on-event (lambda (event context)
                                   (declare (ignore context))
                                   (push (list (get-internal-real-time)
                                               (getf event :type))
                                         seen)))
        (is (zerop code) "streaming run failed: ~A" error)
        (is (string= "one two" (string-trim '(#\Newline) output)))
        (is (search "[usage]" error))
        (let* ((ordered (nreverse seen))
               (delta-entry (find :assistant.delta ordered
                                  :key (lambda (entry) (second entry))))
               (finish-entry (find :run.finished ordered
                                   :key (lambda (entry) (second entry))))
               (delta-time (first delta-entry))
               (finish-time (first finish-entry)))
          (is (integerp delta-time))
          (is (integerp finish-time))
          (is (< delta-time finish-time))))
      ;; Mid-run cancellation through the CLI event loop.
      (let* ((slow-provider
               (make-fake-provider
                :id :fake
                :stream-responses
                (list (list :deltas '("x1" "x2" "x3" "x4")
                            :finish-reason :stop
                            :chunk-delay 0.2))))
             (slow-profile (m21-make-profile slow-provider :workspace-root workspace))
             (cancelled-p nil))
        (multiple-value-bind (code output error)
            (m21-cli-run (list "--stream" "run" "cancel")
                         :profile slow-profile
                         :on-event
                         (lambda (event context)
                           (when (and (not cancelled-p)
                                      (eq (getf event :type) :assistant.delta))
                             (setf cancelled-p t)
                             (control-host-cancel-agent
                              (getf context :host)
                              (getf context :agent-id)
                              :reason "Test CLI cancellation"))))
          (declare (ignore output))
          (is (= +exit-error+ code))
          (is (search "cancelled" (string-downcase error))))))))

(test m21-cli-approval-question-and-noninteractive-fail-safe
  (m21-with-temp-dir (workspace)
    (let* ((command "printf approved > approved.txt")
           (provider
             (make-fake-provider
              :id :fake
              :responses
              (list (list :tool-calls
                          (list (list :id "bash-1" :name :bash
                                      :arguments (list :command command)))
                          :finish-reason :tool-calls)
                    "after approval")))
           (profile (m21-make-profile provider :workspace-root workspace)))
      (multiple-value-bind (code output error)
          (m21-cli-run '("run" "run the shell command")
                       :profile profile
                       :interactive-p t
                       :input (make-string-input-stream (format nil "y~%")))
        (is (zerop code) "approval run failed: ~A" error)
        (is (string= "after approval" (string-trim '(#\Newline) output)))
        (is (search "[approval]" error))
        (is (search "approved" error))
        (is (probe-file (merge-pathnames "approved.txt" workspace)))))
    ;; Interactive denial blocks the tool handler.
    (let* ((provider
             (make-fake-provider
              :id :fake
              :responses
              (list (list :tool-calls
                          (list (list :id "bash-2" :name :bash
                                      :arguments (list :command
                                                       "printf denied > denied.txt")))
                          :finish-reason :tool-calls)
                    "after denial")))
           (profile (m21-make-profile provider :workspace-root workspace))
           (event-types '()))
      (multiple-value-bind (code output error)
          (m21-cli-run '("run" "run the shell command")
                       :profile profile
                       :interactive-p t
                       :input (make-string-input-stream (format nil "n~%"))
                       :on-event (lambda (event context)
                                   (declare (ignore context))
                                   (push (getf event :type) event-types)))
        (is (zerop code) "denial run failed: ~A" error)
        (is (string= "after denial" (string-trim '(#\Newline) output)))
        (is (search "denied" error))
        (is (member :tool.denied event-types))
        (is (null (probe-file (merge-pathnames "denied.txt" workspace))))))
    ;; Non-interactive approval fails closed without hanging.
    (let* ((provider
             (make-fake-provider
              :id :fake
              :responses
              (list (list :tool-calls
                          (list (list :id "bash-3" :name :bash
                                      :arguments (list :command
                                                       "printf noninteractive > noninteractive.txt")))
                          :finish-reason :tool-calls)
                    "after auto denial")))
           (profile (m21-make-profile provider :workspace-root workspace)))
      (multiple-value-bind (code output error)
          (m21-cli-run '("run" "run the shell command") :profile profile)
        (is (zerop code) "non-interactive run failed: ~A" error)
        (is (string= "after auto denial" (string-trim '(#\Newline) output)))
        (is (search "auto-denied" error))
        (is (null (probe-file (merge-pathnames "noninteractive.txt" workspace))))))
    ;; --approval-policy never fails closed without asking.
    (let* ((provider
             (make-fake-provider
              :id :fake
              :responses
              (list (list :tool-calls
                          (list (list :id "bash-4" :name :bash
                                      :arguments (list :command
                                                       "printf never > never.txt")))
                          :finish-reason :tool-calls)
                    "after never policy")))
           (profile (m21-make-profile provider :workspace-root workspace)))
      (multiple-value-bind (code output error)
          (m21-cli-run '("--approval-policy" "never" "run" "run shell")
                       :profile profile)
        (is (zerop code) "approval-policy never run failed: ~A" error)
        (is (string= "after never policy" (string-trim '(#\Newline) output)))
        (is (null (probe-file (merge-pathnames "never.txt" workspace))))
        (is (not (search "Approve tool call" error)))))
    ;; Interactive question roundtrip and non-interactive auto-answer.
    (let* ((provider
             (make-fake-provider
              :id :fake
              :responses
              (list (list :tool-calls
                          (list (list :id "q-1" :name :ask_user_question
                                      :arguments (list :prompt "Pick a color"
                                                       :options '("red" "blue"))))
                          :finish-reason :tool-calls)
                    "question done")))
           (profile (m21-make-profile provider :workspace-root workspace)))
      (multiple-value-bind (code output error)
          (m21-cli-run '("run" "ask me")
                       :profile profile
                       :interactive-p t
                       :input (make-string-input-stream (format nil "blue~%")))
        (is (zerop code) "question run failed: ~A" error)
        (is (string= "question done" (string-trim '(#\Newline) output)))
        (is (search "[question]" error))
        (is (search "answered" error))))
    (let* ((provider
             (make-fake-provider
              :id :fake
              :responses
              (list (list :tool-calls
                          (list (list :id "q-2" :name :ask_user_question
                                      :arguments (list :prompt "Pick a color")))
                          :finish-reason :tool-calls)
                    "question noninteractive")))
           (profile (m21-make-profile provider :workspace-root workspace)))
      (multiple-value-bind (code output error)
          (m21-cli-run '("run" "ask me") :profile profile)
        (is (zerop code) "non-interactive question failed: ~A" error)
        (is (string= "question noninteractive" (string-trim '(#\Newline) output)))
        (is (search "auto-answered" error))))))

(test m21-cli-permission-presets-add-dir-and-config-dump
  (m21-with-temp-dir (base)
    (let* ((workspace (merge-pathnames "workspace/" base))
           (external (merge-pathnames "external/" base))
           (external-file (merge-pathnames "secret.txt" external)))
      (ensure-directories-exist workspace)
      (ensure-directories-exist external)
      (with-open-file (stream external-file
                              :direction :output :if-exists :supersede
                              :if-does-not-exist :create)
        (write-string "secret-token-value" stream))
      ;; Read-only preset blocks write tools.
      (let* ((provider
               (make-fake-provider
                :id :fake
                :responses
                (list (list :tool-calls
                            (list (list :id "w-1" :name :write
                                        :arguments (list :path "out.txt" :content "blocked")))
                            :finish-reason :tool-calls)
                      "write attempted")))
             (profile (m21-make-profile provider :workspace-root workspace)))
        (multiple-value-bind (code output error)
            (m21-cli-run '("--permission-mode" "read-only" "run" "write file")
                         :profile profile)
          (is (zerop code) "read-only run failed: ~A" error)
          (is (string= "write attempted" (string-trim '(#\Newline) output)))
          (is (null (probe-file (merge-pathnames "out.txt" workspace))))))
      ;; Default workspace-write allows the write.
      (let* ((provider
               (make-fake-provider
                :id :fake
                :responses
                (list (list :tool-calls
                            (list (list :id "w-2" :name :write
                                        :arguments (list :path "out.txt" :content "allowed")))
                            :finish-reason :tool-calls)
                      "write done")))
             (profile (m21-make-profile provider :workspace-root workspace)))
        (multiple-value-bind (code output error)
            (m21-cli-run '("run" "write file") :profile profile)
          (is (zerop code) "workspace-write run failed: ~A" error)
          (is (string= "write done" (string-trim '(#\Newline) output)))
          (is (probe-file (merge-pathnames "out.txt" workspace)))))
      ;; --add-dir extends read roots; verify through persisted session search.
      (let* ((provider
               (make-fake-provider
                :id :fake
                :responses
                (list (list :tool-calls
                            (list (list :id "r-1" :name :read
                                        :arguments (list :path (namestring external-file))))
                            :finish-reason :tool-calls)
                      "read done")))
             (profile (m21-make-profile provider :workspace-root workspace)))
        (multiple-value-bind (code output error)
            (m21-cli-run (list "--add-dir" (namestring external)
                               "--session" "s-add-dir" "run" "read external")
                         :profile profile)
          (is (zerop code) "add-dir run failed: ~A" error)
          (is (string= "read done" (string-trim '(#\Newline) output))))
        (multiple-value-bind (code output error)
            (m21-cli-run '("sessions" "search" "s-add-dir" "secret-token-value")
                         :profile profile)
          (is (zerop code) "search failed: ~A" error)
          (is (search "secret-token-value" output))))
      (let* ((provider
               (make-fake-provider
                :id :fake
                :responses
                (list (list :tool-calls
                            (list (list :id "r-2" :name :read
                                        :arguments (list :path (namestring external-file))))
                            :finish-reason :tool-calls)
                      "read denied")))
             (profile (m21-make-profile provider :workspace-root workspace)))
        (multiple-value-bind (code output error)
            (m21-cli-run '("--session" "s-no-add-dir" "run" "read external")
                         :profile profile)
          (is (zerop code) "without add-dir run failed: ~A" error)
          (is (string= "read denied" (string-trim '(#\Newline) output))))
        (multiple-value-bind (code output error)
            (m21-cli-run '("sessions" "search" "s-no-add-dir" "secret-token-value")
                         :profile profile)
          (is (zerop code) "search without add-dir failed: ~A" error)
          (is (string= "" output))))
      ;; Config dump reflects CLI permission overrides.
      (let* ((provider (make-fake-provider :id :fake :responses '("unused")))
             (profile (m21-make-profile provider :workspace-root workspace)))
        (multiple-value-bind (code output error)
            (m21-cli-run (list "--permission-mode" "read-only"
                               "--approval-policy" "never"
                               "--add-dir" (namestring external)
                               "config" "dump")
                         :profile profile)
          (is (zerop code) "config dump failed: ~A" error)
          (is (plusp (length output)) "config dump output was empty (error: ~A)" error)
          (let* ((data (with-standard-io-syntax
                         (let ((*read-eval* nil)
                               (*package* (find-package '#:keyword)))
                           (read-from-string output))))
                 (runtime (getf data :runtime)))
            (is (eq :read-only (getf runtime :sandbox-mode)))
            (is (eq :never (getf runtime :approval-policy)))
            (is (member (namestring (uiop:ensure-directory-pathname
                                     (truename external)))
                        (getf runtime :additional-roots)
                        :test #'string=)))))
      ;; Invalid option values are usage errors.
      (multiple-value-bind (code output error)
          (m21-cli-run '("--permission-mode" "bogus" "config" "dump"))
        (declare (ignore output))
        (is (= +exit-usage+ code))
        (is (search "Invalid --permission-mode" error)))
      (multiple-value-bind (code output error)
          (m21-cli-run '("--approval-policy" "sometimes" "config" "dump"))
        (declare (ignore output))
        (is (= +exit-usage+ code))
        (is (search "Invalid --approval-policy" error))))))

(test m21-cli-slash-commands-persist-and-human-command-registry
  (let* ((provider (make-fake-provider
                    :id :fake
                    :responses '("model answer")))
         (backend (make-memory-session-backend))
         (profile (m21-make-profile provider
                                    :workspace-root (uiop:getcwd)
                                    :session-backend backend))
         (input (make-string-input-stream
                 (format nil "/help~%/session~%/model~%/model fake-model-2~%/permissions~%/skills~%/compact~%/quit~%"))))
    (multiple-value-bind (code output error)
        (m21-cli-run '("--session" "slash-session" "chat")
                     :profile profile
                     :input input)
      (is (zerop code) "slash command chat failed: ~A" error)
      (is (search "Available commands" output))
      (is (search "Session: slash-session" output))
      (is (search "Model: fake-model" output))
      (is (search "Model set to fake-model-2" output))
      (is (search "Permission mode:" output))
      (is (search "Skills:" output))
      (is (null (fake-provider-calls provider))))
    (let ((handle (open-session-handle backend "slash-session" :mode :read)))
      (unwind-protect
           (let ((extension-events
                   (remove-if-not (lambda (event)
                                    (and (typep event '<extension-event>)
                                         (eq (extension-event-kind event) :human-command)))
                                  (session-log-events (session-handle-log handle)))))
             (is (>= (length extension-events) 2))
             (is (some (lambda (event)
                         (eq (getf (extension-event-data event) :phase) :started))
                       extension-events))
             (is (some (lambda (event)
                         (eq (getf (extension-event-data event) :phase) :finished))
                       extension-events)))
        (session-handle-close handle)))
    ;; Model switch applies to the next prompt.
    (let ((input (make-string-input-stream
                  (format nil "/model fake-model-2~%hello~%/quit~%"))))
      (multiple-value-bind (code output error)
          (m21-cli-run '("chat") :profile profile :input input)
        (is (zerop code) "model switch chat failed: ~A" error)
        (is (search "model answer" output))
        (let ((calls (fake-provider-calls provider)))
          (is (= 1 (length calls)))
          (is (eq :complete (getf (first calls) :operation)))
          (is (string= "fake-model-2"
                       (completion-request-model
                        (getf (first calls) :request)))))))
    ;; /resume switches to an existing durable session.
    (let* ((resume-provider (make-fake-provider
                             :id :fake
                             :responses '("first answer" "second answer")))
           (resume-backend (make-memory-session-backend))
           (resume-profile (m21-make-profile resume-provider
                                             :workspace-root (uiop:getcwd)
                                             :session-backend resume-backend)))
      (multiple-value-bind (code output error)
          (m21-cli-run '("--session" "resume-target" "run" "first prompt")
                       :profile resume-profile)
        (is (zerop code) "seed resume failed: ~A" error)
        (is (string= "first answer" (string-trim '(#\Newline) output))))
      (let ((input (make-string-input-stream
                    (format nil "/resume resume-target~%second prompt~%/quit~%"))))
        (multiple-value-bind (code output error)
            (m21-cli-run '("chat") :profile resume-profile :input input)
          (is (zerop code) "resume chat failed: ~A" error)
          (is (search "Switching to session resume-target" output))
          (is (search "second answer" output))))
      (multiple-value-bind (code output error)
          (m21-cli-run '("sessions" "search" "resume-target" "second prompt")
                       :profile resume-profile)
        (is (zerop code) "resume search failed: ~A" error)
        (is (search "second prompt" output))))
    ;; Plugin-extensible registry dispatch outside model messages.
    (let* ((registry (make-human-command-registry))
           (command (register-human-command
                     registry "ping"
                     :description "Reply with pong."
                     :usage "/ping TEXT"
                     :handler (lambda (arguments context)
                                (list :output (format nil "pong ~A ~A"
                                                      arguments
                                                      (getf context :session-id))
                                      :action :none)))))
      (declare (ignore command))
      (is (equal '("ping") (human-command-names registry)))
      (let ((parsed (parse-human-command "/ping hello world")))
        (is (string= "ping" (getf parsed :name)))
        (is (string= "hello world" (getf parsed :arguments))))
      (let ((result (dispatch-human-command registry "ping" "x" '(:session-id "s1"))))
        (is (string= "pong x s1" (getf result :output)))
        (is (eq :none (getf result :action))))
      ))
  ;; Direct control-host lifecycle events for human commands.
  (let ((host (make-control-host)))
    (control-host-register-human-command
     host "echo"
     :description "Echo args."
     :handler (lambda (arguments context)
                (declare (ignore context))
                (list :output (format nil "echo:~A" arguments)
                      :action :none)))
    (let ((result (control-host-dispatch-human-command host "echo" "hi")))
      (is (string= "echo:hi" (getf result :output))))
    (let* ((follow (control-host-follow host :after 0 :limit 16))
           (types (mapcar (lambda (event) (getf event :type))
                          (getf follow :events))))
      (is (member :human-command.started types))
      (is (member :human-command.finished types)))))

(test m21-tui-facade-rendering-and-completion
  (let* ((input (make-string-input-stream ""))
         (output (make-string-output-stream))
         (error-output (make-string-output-stream))
         (tui (make-cli-tui
               :input input
               :output output
               :error-output error-output
               :streaming-p t
               :interactive-p t
               :tty-p nil
               :ansi-p nil
               :command-names '("help" "model" "permissions" "quit"))))
    (is (equal '("model") (cli-tui-complete-input tui "/m")))
    (is (equal '("help") (cli-tui-complete-input tui "/he")))
    (is (equal '("help" "model" "permissions" "quit")
               (cli-tui-complete-input tui "/")))
    (is (null (cli-tui-complete-input tui "hello")))
    (cli-tui-record-input tui "first")
    (cli-tui-record-input tui "second")
    (cli-tui-record-input tui "first")
    (is (equal '("second" "first") (cli-tui-input-history tui)))
    (cli-render-event tui
                      (list :sequence 1 :type :assistant.delta
                            :data (list :kind :text-delta :text "hello ")))
    (cli-render-event tui
                      (list :sequence 2 :type :tool.started
                            :data (list :tool-id "bash" :turn 1 :step 2)))
    (cli-render-event tui
                      (list :sequence 3 :type :tool.finished
                            :data (list :tool-id "bash" :turn 1 :step 2
                                        :status :ok :outcome :completed
                                        :output-preview "ok")))
    (cli-render-event tui
                      (list :sequence 4 :type :assistant.usage
                            :data (list :usage (list :prompt-tokens 3
                                                     :completion-tokens 2
                                                     :total-tokens 5))))
    (cli-ui-present-final tui "hello world")
    (cli-tui-set-status-field tui :session "s1")
    (cli-tui-set-status-field tui :model "m1")
    (cli-tui-set-status-field tui :permission-mode :workspace-write)
    (let ((snapshot (cli-tui-snapshot tui)))
      (is (search "hello " snapshot))
      (is (search "tool bash" snapshot))
      (is (search "tool bash [started]" snapshot))
      (is (search "tool bash [finished]" snapshot))
      (is (search "status=ready" snapshot))
      (is (search "session=s1" snapshot))
      (is (search "model=m1" snapshot))
      (is (search "permission-mode=WORKSPACE-WRITE" snapshot))
      (is (search "tokens=5" snapshot))
      (is (search "> " snapshot)))
    (cli-tui-enter tui)
    (is (cli-tui-active-p tui))
    (cli-tui-leave tui)
    (is (not (cli-tui-active-p tui))))
  ;; Stream renderer deduplicates streamed text vs final message.
  (let* ((output (make-string-output-stream))
         (error-output (make-string-output-stream))
         (renderer (make-cli-event-renderer
                    :input (make-string-input-stream "")
                    :output output
                    :error-output error-output
                    :streaming-p t
                    :interactive-p nil
                    :tty-p nil)))
    (cli-render-event renderer
                      (list :sequence 1 :type :assistant.delta
                            :data (list :kind :text-delta :text "streamed")))
    (cli-ui-present-final renderer "streamed")
    (is (string= (format nil "streamed~%") (get-output-stream-string output)))))
