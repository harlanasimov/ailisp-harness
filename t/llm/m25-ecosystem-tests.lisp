(in-package #:ailh-tests)

(in-suite :ailh-ecosystem-m25)

;;; Helpers

(defmacro m255-with-temp-dir ((pathname) &body body)
  (let ((base (gensym "BASE"))
        (raw (gensym "RAW")))
    `(let* ((,base (uiop:temporary-directory))
            (,raw (merge-pathnames
                   (format nil "ailisp-harness-m255-~D-~D/"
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

(defun m255-cli-run (arguments &key input profile)
  (let ((output (make-string-output-stream))
        (error-output (make-string-output-stream)))
    (let ((code (ailh-cli:run-cli
                 arguments
                 :input (or input (make-string-input-stream ""))
                 :output output
                 :error-output error-output
                 :profile profile)))
      (values code
              (get-output-stream-string output)
              (get-output-stream-string error-output)))))

(defun m255-write-profile (pathname plist)
  (with-open-file (stream pathname :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create
                                   :external-format :utf-8)
    (with-standard-io-syntax
      (let ((*print-readably* t)
            (*print-pretty* nil)
            (*package* (find-package '#:keyword)))
        (prin1 plist stream)
        (terpri stream))))
  pathname)

(defun m255-write-text (path text)
  (ensure-directories-exist path)
  (with-open-file (stream path :direction :output
                               :if-exists :supersede
                               :if-does-not-exist :create
                               :external-format :utf-8)
    (write-string text stream))
  path)

(defclass m255-catalog-provider (fake-provider)
  ((model-capabilities :initarg :model-capabilities
                       :initform nil
                       :reader m255-provider-model-capabilities))
  (:documentation "Fake provider with an advisory model capability catalog for routing tests."))

(defmethod provider-model-capabilities ((provider m255-catalog-provider))
  (copy-list (m255-provider-model-capabilities provider)))

(defun m255-make-provider (&key id responses stream-responses capabilities)
  (make-instance 'm255-catalog-provider
                 :id id
                 :responses (copy-list responses)
                 :stream-responses (copy-list stream-responses)
                 :model-capabilities (copy-list capabilities)))

(defun m255-drain-stream (stream)
  (let ((parts '()))
    (unwind-protect
         (loop for event = (llm-stream-next stream)
               while event
               when (typep event 'text-delta)
                 do (push (text-delta-text event) parts))
      (llm-stream-close stream))
    (apply #'concatenate 'string (nreverse parts))))

(defclass m255-mock-transport (http-transport)
  ((requests :initform nil :accessor m255-transport-requests)
   (status :initarg :status :initform 200 :accessor m255-transport-status)
   (body :initarg :body :initform "{}" :accessor m255-transport-body)))

(defmethod http-transport-send ((transport m255-mock-transport) request)
  (push request (m255-transport-requests transport))
  (make-instance 'http-response
                 :status (m255-transport-status transport)
                 :headers '(("Content-Type" . "application/json"))
                 :body (m255-transport-body transport)
                 :url (http-request-url request)))

(defun m255-make-host (&key (auth-token "secret"))
  (let* ((context (make-context))
         (provider (make-fake-provider :id :fake :responses '("ok"))))
    (install-provider-registry
     context (make-provider-registry :providers (list provider)))
    (make-control-host :context context :auth-token auth-token)))

(defun m255-attribute-value (attributes key)
  (let ((entry (find key (json-array-items attributes)
                     :key (lambda (attribute)
                            (json-object-get attribute "key"))
                     :test #'string=)))
    (and entry
         (let ((value (json-object-get entry "value")))
           (or (json-object-get value "stringValue")
               (json-object-get value "intValue")
               (json-object-get value "boolValue"))))))

(defun m255-telemetry-events ()
  (let* ((usage (make-token-usage :prompt-tokens 10
                                  :completion-tokens 5
                                  :total-tokens 15))
         (response (make-completion-response
                    :message (make-assistant-message "done")
                    :finish-reason :stop
                    :model "telemetry-model"
                    :usage usage))
         (events
           (list
            (make-turn-start-event :turn 1)
            (make-step-start-event :turn 1 :step 1 :kind :model)
            (make-assistant-attempt-end-event
             :turn 1 :step 1 :attempt 1 :status :ok :response response)
            (make-step-end-event :turn 1 :step 1 :kind :model :status :ok)
            (make-step-start-event :turn 1 :step 2 :kind :tool)
            (make-tool-call-event
             :turn 1 :step 2
             :tool-call (make-tool-call :id "call-1" :name :echo
                                        :arguments '(:text "x")))
            (make-tool-result-event
             :turn 1 :step 2 :tool-call-id "call-1" :tool-name :echo
             :observation "tool failed" :status :error :outcome :error)
            (make-step-end-event :turn 1 :step 2 :kind :tool :status :ok)
            (make-turn-end-event :turn 1 :status :ok :stop-reason :completed))))
    (session-log-events (make-session-log :events events))))

;;; Provider capability catalog

(test m255-provider-model-capability-catalog
  (let* ((capability (make-model-capability
                      :model "catalog-model"
                      :context-window 100000
                      :max-output-tokens 4096
                      :supports-streaming-p t
                      :supports-tools-p t
                      :supports-reasoning-p t
                      :supports-images-p t
                      :supports-files-p nil
                      :supports-streaming-v2-p nil
                      :supports-system-prompt-p nil
                      :supports-temperature-p nil
                      :supports-max-tokens-p nil
                      :supports-tool-choice-p t
                      :supports-parallel-tool-calls-p t
                      :metadata '(:source :test)))
         (features (model-capability-features capability))
         (plist (model-capability-plist capability)))
    (is (not (model-capability-supports-streaming-v2-p capability)))
    (is (not (model-capability-supports-system-prompt-p capability)))
    (is (not (model-capability-supports-temperature-p capability)))
    (is (not (model-capability-supports-max-tokens-p capability)))
    (is (model-capability-supports-tool-choice-p capability))
    (is (model-capability-supports-parallel-tool-calls-p capability))
    (is (model-capability-feature-p capability :tool-choice))
    (is (model-capability-feature-p capability :parallel-tool-calls))
    (is (not (model-capability-feature-p capability :streaming-v2)))
    (is (member :tools features))
    (is (not (member :files features)))
    (is (equal '(:source :test) (getf plist :metadata)))
    (is (not (member :streaming-v2 (getf plist :features))))
    (is (not (getf plist :supports-streaming-v2-p)))
    (is (getf plist :supports-tool-choice-p))
    (signals invalid-provider-config
      (make-model-capability :model "bad" :supports-tool-choice-p "yes"))
    (signals invalid-provider-config
      (make-model-capability :model "bad" :supports-parallel-tool-calls-p 1))
    (signals invalid-provider-config
      (model-capability-feature-p capability :unknown-feature)))
  (let* ((provider
           (make-provider-from-config
            (list :kind :openai-compatible
                  :id :catalog-provider
                  :model "catalog-a"
                  :credential-env "M255_MISSING_KEY"
                  :reasoning-effort :medium
                  :model-capabilities
                  (list (list :model "catalog-a"
                              :context-window 64000
                              :supports-tools-p t
                              :supports-reasoning-p t
                              :supports-images-p t
                              :supports-tool-choice-p t)
                        "catalog-b"))))
         (catalog (provider-capability-catalog provider))
         (models (getf catalog :models))
         (summary (getf catalog :summary)))
    (is (eq :openai-compatible (getf catalog :kind)))
    (is (eq :catalog-provider (getf catalog :provider-id)))
    (is (string= "catalog-a" (getf catalog :default-model)))
    (is (= 2 (getf catalog :model-count)))
    (is (= 2 (length models)))
    (is (member :streaming (getf catalog :adapter-features)))
    (is (member :images (getf catalog :adapter-features)))
    (is (member :reasoning-effort (getf catalog :adapter-features)))
    (is (member :tools (getf catalog :features)))
    (is (member :tool-choice (getf catalog :features)))
    (is (not (getf catalog :credential-available-p)))
    (is (eq :openai-compatible (getf summary :kind)))
    (let ((entry (find "catalog-a" models
                       :key (lambda (item) (getf item :model))
                       :test #'string=)))
      (is (getf entry :supports-tool-choice-p))
      (is (getf entry :supports-images-p))
      (is (not (getf entry :supports-files-p)))
      (is (member :tools (getf entry :features)))))
  (let* ((provider
           (make-provider-from-config
            (list :kind :deepseek
                  :id :deepseek-catalog
                  :model "deepseek-chat"
                  :credential-env "M255_MISSING_KEY")))
         (catalog (provider-capability-catalog provider)))
    (is (= 2 (getf catalog :model-count)))
    (is (eq :deepseek (getf catalog :kind)))
    (is (member :streaming-v2 (getf catalog :features)))
    (is (member :tools (getf catalog :features)))))

(test m255-runtime-model-report-and-cli-catalog
  (let* ((context (make-context))
         (provider
           (make-provider-from-config
            (list :kind :openai-compatible
                  :id :report-provider
                  :model "report-model"
                  :credential-env "M255_MISSING_KEY"
                  :model-capabilities
                  (list (list :model "report-model"
                              :context-window 50000
                              :supports-tools-p t
                              :supports-tool-choice-p t
                              :supports-system-prompt-p nil)))))
         (runtime (make-runtime :context context
                                :config (make-runtime-config
                                         :id "m255-report"
                                         :workspace-root (uiop:getcwd)
                                         :workspace-directory (uiop:getcwd))
                                :start-managers nil)))
    (unwind-protect
         (progn
           (install-provider-registry
            context (make-provider-registry :providers (list provider)))
           (let* ((report (runtime-model-report runtime
                                                :provider-id :report-provider
                                                :model "report-model"))
                  (catalog (getf report :provider-catalog))
                  (capability (getf report :model-capability)))
             (is (getf report :provider-found-p))
             (is (eq :openai-compatible (getf catalog :kind)))
             (is (string= "report-model" (getf catalog :default-model)))
             (is (equal '("report-model") (getf report :available-models)))
             (is (getf capability :supports-tool-choice-p))
             (is (not (getf capability :supports-system-prompt-p)))
             (is (member :tool-choice (getf capability :features)))
             (is (member :streaming-v2 (getf capability :features)))))
      (ignore-errors (runtime-close runtime))))
  (m255-with-temp-dir (directory)
    (let ((profile (merge-pathnames "profile.sexp" directory)))
      (m255-write-profile
       profile
       (list :id "m255-model-cli"
             :providers (list (list :kind :openai-compatible
                                    :id :cli-provider
                                    :model "cli-model"
                                    :credential-env "M255_MISSING_KEY"
                                    :model-capabilities
                                    (list (list :model "cli-model"
                                                :context-window 32000
                                                :supports-tools-p t
                                                :supports-tool-choice-p t))))))
      (multiple-value-bind (code output error)
          (m255-cli-run (list "--profile" (namestring profile) "model"))
        (declare (ignore error))
        (is (zerop code))
        (is (search "streaming-v2=yes" output))
        (is (search "tool-choice=yes" output))
        (is (search "Provider features:" output))))))

;;; Model routing and fallback

(test m255-model-route-config-validation-and-catalog
  (let* ((context (make-context))
         (primary (m255-make-provider
                   :id :primary
                   :responses '("primary")
                   :capabilities (list (make-model-capability
                                        :model "p-model"
                                        :supports-tools-p t))))
         (backup (m255-make-provider
                  :id :backup
                  :responses '("backup")
                  :capabilities (list (make-model-capability
                                       :model "b-model"
                                       :supports-tools-p t
                                       :supports-images-p t))))
         (registry (make-provider-registry :providers (list primary backup)))
         (route (make-routing-provider
                 :id :auto
                 :targets '((:provider-id :primary :model "p-model"
                             :requires (:tools))
                            (:provider-id :backup :model "b-model"
                             :requires (:images)))
                 :fallback-on '(:timeout :transient :unknown-provider)
                 :registry registry)))
    (install-provider-registry context registry)
    (provider-registry-register registry route)
    (is (eq :auto (provider-id route)))
    (is (= 2 (length (routing-provider-targets route))))
    (is (equal '(:timeout :transient :unknown-provider)
               (routing-provider-fallback-on route)))
    (is (string= "p-model" (routing-provider-default-model route)))
    (let* ((summary (provider-config-summary route))
           (catalog (provider-capability-catalog route)))
      (is (eq :routing (getf summary :kind)))
      (is (string= "p-model" (getf summary :model)))
      (is (= 2 (length (getf summary :targets))))
      (is (equal '(:timeout :transient :unknown-provider)
                 (getf summary :fallback-on)))
      (is (eq :routing (getf catalog :kind)))
      (is (= 2 (length (getf catalog :targets))))
      (is (member :tools (getf catalog :features)))
      (is (member :images (getf catalog :features)))
      (is (equal '("p-model" "b-model")
                 (mapcar #'model-capability-model
                         (provider-model-capabilities route))))
      (is (string= "b-model"
                   (model-capability-model
                    (provider-model-capability route "b-model")))))
    (is (not (null (resolve-provider context :auto))))
    (signals invalid-model-route
      (make-model-route-target :provider-id :missing :requires '(:not-a-feature)))
    (signals invalid-model-route
      (make-model-route-target :provider-id :primary :requires '(:tools :tools)))
    (signals invalid-model-route
      (make-model-route-target :provider-id :primary :model ""))
    (signals invalid-model-route
      (make-routing-provider :id :bad :targets nil :registry registry))
    (signals invalid-model-route
      (make-routing-provider :id :bad
                             :targets '((:provider-id :bad))
                             :registry registry))
    (signals invalid-model-route
      (make-routing-provider :id :bad
                             :targets '((:provider-id :primary :unknown-key t))
                             :registry registry))
    (signals invalid-model-route
      (make-routing-provider :id :bad
                             :targets '((:provider-id :primary))
                             :fallback-on '(:not-a-kind)
                             :registry registry))
    (signals invalid-model-route
      (make-routing-provider-from-config
       '(:id :bad :targets ((:provider-id :primary))
         :fallback-on (:timeout :timeout))
       :registry registry))
    (signals invalid-model-route
      (make-routing-provider-from-config
       '(:id :bad :targets ((:provider-id :primary)) :extra t)
       :registry registry))
    (signals invalid-model-route
      (make-routing-provider-from-config
       '(:id "not-symbol" :targets ((:provider-id :primary)))
       :registry registry))
    (signals invalid-model-route
      (make-routing-provider-from-config
       '(:id :bad :targets nil)
       :registry registry))))

(test m255-model-route-fallback-complete-stream-and-diagnostics
  (let* ((primary (m255-make-provider
                   :id :primary
                   :responses (list (list :kind :timeout :message "primary timeout"))
                   :stream-responses (list (list :error (list :kind :transient
                                                               :message "stream setup")))))
         (backup (m255-make-provider
                  :id :backup
                  :responses '("backup complete")
                  :stream-responses (list (list :deltas '("backup " "stream")
                                                :finish-reason :stop))))
         (registry (make-provider-registry :providers (list primary backup)))
         (context (make-context))
         (diagnostics (make-recording-diagnostics))
         (route (make-routing-provider
                 :id :auto
                 :targets '((:provider-id :primary :model "primary-model")
                            (:provider-id :backup :model "backup-model"))
                 :registry registry
                 :on-fallback
                 (lambda (event)
                   (diagnostics-emit
                    context :warn
                    (format nil "falling back ~A -> ~A"
                            (getf event :from-provider-id)
                            (getf event :to-provider-id))
                    :data event)))))
    (install-provider-registry context registry)
    (provider-registry-register registry route)
    (context-set context +diagnostics-context-key+ diagnostics)
    (let* ((request (make-completion-request
                     :model "request-model"
                     :messages (list (make-user-message "hello"))))
           (response (complete-once-with-context context :auto request)))
      (is (string= "backup complete"
                   (message-content (completion-response-message response))))
      (is (= 1 (length (fake-provider-calls primary))))
      (is (= 1 (length (fake-provider-calls backup))))
      (let* ((primary-call (first (fake-provider-calls primary)))
             (backup-call (first (fake-provider-calls backup)))
             (primary-request (getf primary-call :request))
             (backup-request (getf backup-call :request)))
        (is (string= "primary-model" (completion-request-model primary-request)))
        (is (string= "backup-model" (completion-request-model backup-request))))
      (let ((attempts (routing-provider-last-attempts route)))
        (is (= 2 (length attempts)))
        (is (eq :error (getf (first attempts) :status)))
        (is (eq :timeout (getf (first attempts) :reason)))
        (is (eq :ok (getf (second attempts) :status)))
        (is (eq :backup (getf (second attempts) :provider-id))))
      (is (some (lambda (entry)
                  (and (eq :warn (getf entry :level))
                       (search "FALLING BACK" (string-upcase (getf entry :message)))))
                (recording-diagnostics-entries diagnostics)))
      (let ((stream (stream-once-with-context context :auto request)))
        (is (string= "backup stream" (m255-drain-stream stream)))
        (is (eq :error (getf (first (routing-provider-last-attempts route)) :status)))
        (is (eq :ok (getf (second (routing-provider-last-attempts route)) :status)))))
    ;; stream-v2 setup fallback
    (let ((stream (stream-v2-once-with-context context :auto
                                              (make-completion-request
                                               :model "request-model"
                                               :messages (list (make-user-message "hi"))))))
      (is (typep stream 'llm-stream))
      (m255-drain-stream stream))))

(test m255-model-route-error-policy-and-feature-routing
  (let* ((primary (m255-make-provider
                   :id :primary
                   :responses (list (list :kind :invalid-request :message "bad request"))
                   :capabilities (list (make-model-capability
                                        :model "p-model"
                                        :supports-tools-p t))))
         (backup (m255-make-provider
                  :id :backup
                  :responses '("backup ok")
                  :capabilities (list (make-model-capability
                                       :model "b-model"
                                       :supports-images-p t))))
         (registry (make-provider-registry :providers (list primary backup)))
         (context (make-context)))
    (install-provider-registry context registry)
    (let ((route (make-routing-provider
                  :id :strict
                  :targets '((:provider-id :primary :model "p-model")
                             (:provider-id :backup :model "b-model"))
                  :fallback-on '(:timeout)
                  :registry registry)))
      (provider-registry-register registry route)
      (let ((request (make-completion-request
                      :model "request-model"
                      :messages (list (make-user-message "hi")))))
        (signals provider-invalid-request-error
          (complete-once-with-context context :strict request))
        (is (= 0 (length (fake-provider-calls backup))))))
    ;; Feature-gated target skipping selects backup.
    (let ((route (make-routing-provider
                  :id :imaging
                  :targets '((:provider-id :primary :model "p-model"
                              :requires (:images))
                             (:provider-id :backup :model "b-model"
                              :requires (:images)))
                  :fallback-on '(:timeout)
                  :registry registry))
          (request (make-completion-request
                    :model "request-model"
                    :messages (list (make-user-message "draw")))))
      (provider-registry-register registry route)
      (let ((response (complete-once-with-context context :imaging request)))
        (is (string= "backup ok"
                     (message-content (completion-response-message response))))
        (is (eq :backup (getf (second (routing-provider-last-attempts route))
                              :provider-id)))
        (is (eq :ineligible (getf (first (routing-provider-last-attempts route))
                                  :status)))
        (is (equal '(:missing-feature :images)
                   (getf (first (routing-provider-last-attempts route)) :reason))))
      ;; No eligible target fails closed.
      (let ((none (make-routing-provider
                   :id :missing-feature
                   :targets '((:provider-id :primary :model "p-model"
                               :requires (:files)))
                   :registry registry)))
        (provider-registry-register registry none)
        (let ((condition
                (handler-case
                    (progn (complete-once-with-context context :missing-feature request)
                           nil)
                  (provider-invalid-request-error (caught) caught))))
          (is (not (null condition)))
          (is (eq :no-eligible-target (provider-error-code condition))))))
    ;; Unknown provider target falls back when configured.
    (let ((route (make-routing-provider
                  :id :missing-target
                  :targets '((:provider-id :does-not-exist)
                             (:provider-id :backup :model "b-model"))
                  :fallback-on '(:unknown-provider)
                  :registry registry)))
      (provider-registry-register registry route)
      (let ((response (complete-once-with-context
                       context :missing-target
                       (make-completion-request
                        :model "request-model"
                        :messages (list (make-user-message "hi"))))))
        (is (string= "backup ok"
                     (message-content (completion-response-message response))))))
    ;; Nested routing providers are rejected during installation.
    (let ((inner (install-model-route-from-config
                  context '(:id :inner
                            :targets ((:provider-id :primary :model "p-model")))))
          (context2 (make-context)))
      (declare (ignore inner))
      (install-provider-registry context2 registry)
      (signals invalid-model-route
        (install-model-route-from-config
         context2 '(:id :outer :targets ((:provider-id :inner))))))))

(test m255-model-route-all-fail-and-disabled-fallback
  (let* ((primary (m255-make-provider
                   :id :primary
                   :responses (list (list :kind :timeout :message "p timeout"))))
         (backup (m255-make-provider
                  :id :backup
                  :responses (list (list :kind :transient :message "b down"))))
         (registry (make-provider-registry :providers (list primary backup)))
         (context (make-context))
         (request (make-completion-request
                   :model "request-model"
                   :messages (list (make-user-message "hi")))))
    (install-provider-registry context registry)
    (let ((route (make-routing-provider
                  :id :both-fail
                  :targets '((:provider-id :primary :model "p")
                             (:provider-id :backup :model "b"))
                  :registry registry)))
      (provider-registry-register registry route)
      (signals provider-transient-error
        (complete-once-with-context context :both-fail request))
      (is (= 1 (length (fake-provider-calls primary))))
      (is (= 1 (length (fake-provider-calls backup))))
      (is (= 2 (length (routing-provider-last-attempts route)))))
    (let ((no-fallback (make-routing-provider
                        :id :no-fallback
                        :targets '((:provider-id :primary :model "p")
                                   (:provider-id :backup :model "b"))
                        :fallback-on nil
                        :registry registry)))
      (provider-registry-register registry no-fallback)
      (fake-provider-clear-calls primary)
      (fake-provider-clear-calls backup)
      (signals provider-timeout-error
        (complete-once-with-context context :no-fallback request))
      (is (= 0 (length (fake-provider-calls backup)))))))

(test m255-profile-model-routes-and-runtime-report
  (m255-with-temp-dir (directory)
    (let* ((profile (merge-pathnames "profile.sexp" directory))
           (session-directory (merge-pathnames "sessions/" directory)))
      (m255-write-profile
       profile
       (list :id "m255-routing"
             :session-directory (namestring session-directory)
             :providers
             (list (list :kind :openai-compatible
                         :id :p1
                         :model "m1"
                         :credential-env "M255_MISSING_KEY"
                         :model-capabilities
                         (list (list :model "m1"
                                     :context-window 64000
                                     :supports-tools-p t)))
                   (list :kind :openai-compatible
                         :id :p2
                         :model "m2"
                         :credential-env "M255_MISSING_KEY"))
             :model-routes
             (list (list :id :auto
                         :targets '((:provider-id :p1)
                                    (:provider-id :p2 :model "m2-backup"))
                         :fallback-on '(:timeout :transient)))
             :provider-id :auto))
      (let ((loaded (load-headless-profile profile)))
        (unwind-protect
             (let* ((runtime (headless-profile-runtime loaded))
                    (context (headless-profile-context loaded))
                    (provider (provider-registry-find
                               (context-provider-registry context) :auto))
                    (report (runtime-model-report runtime :provider-id :auto))
                    (summary (getf report :summary))
                    (catalog (getf report :provider-catalog)))
               (is (eq :auto (headless-profile-provider-id loaded)))
               (is (string= "m1" (headless-profile-model loaded)))
               (is (typep provider 'routing-provider))
               (is (string= "m1" (routing-provider-default-model provider)))
               (is (eq :routing (getf summary :kind)))
               (is (equal '(:timeout :transient) (getf summary :fallback-on)))
               (is (eq :routing (getf catalog :kind)))
               (is (= 2 (length (getf catalog :targets))))
               (is (getf report :model-capability))
               (is (getf (getf report :model-capability) :supports-tools-p)))
          (ignore-errors (runtime-close (headless-profile-runtime loaded)))))
      ;; Unknown route target is a profile/config error.
      (m255-write-profile
       profile
       (list :id "m255-routing-bad"
             :providers (list (list :kind :openai-compatible
                                    :id :p1
                                    :model "m1"
                                    :credential-env "M255_MISSING_KEY"))
             :model-routes (list (list :id :auto
                                       :targets '((:provider-id :missing))))))
      (signals invalid-headless-profile
        (load-headless-profile profile))
      (m255-write-profile
       profile
       (list :id "m255-routing-bad-shape"
             :providers (list (list :kind :openai-compatible
                                    :id :p1
                                    :model "m1"
                                    :credential-env "M255_MISSING_KEY"))
             :model-routes "not-a-list"))
      (signals invalid-headless-profile
        (load-headless-profile profile))
      ;; CLI model command shows route summary for a routed profile.
      (m255-write-profile
       profile
       (list :id "m255-routing-cli"
             :providers (list (list :kind :openai-compatible
                                    :id :p1
                                    :model "m1"
                                    :credential-env "M255_MISSING_KEY"
                                    :model-capabilities
                                    (list (list :model "m1"
                                                :context-window 64000
                                                :supports-tools-p t)))
                              (list :kind :openai-compatible
                                    :id :p2
                                    :model "m2"
                                    :credential-env "M255_MISSING_KEY"))
             :model-routes (list (list :id :auto
                                       :targets '((:provider-id :p1)
                                                  (:provider-id :p2))
                                       :fallback-on '(:timeout)))
             :provider-id :auto))
      (multiple-value-bind (code output error)
          (m255-cli-run (list "--profile" (namestring profile) "model"))
        (declare (ignore error))
        (is (zerop code))
        (is (search "Provider kind: ROUTING" output))
        (is (search "Model route targets: P1 -> P2" output))
        (is (search "Fallback on: TIMEOUT" output))))))

;;; Single-user remote control client and CLI

#+sbcl
(test m255-control-client-socket-and-cli-remote
  (let* ((host (m255-make-host :auth-token "secret"))
         (server (start-control-socket-server host :port 0))
         (port (control-socket-server-port server))
         (client nil)
         (bad-client nil))
    (unwind-protect
         (progn
           (is (control-socket-server-running-p server))
           (setf client (connect-control-socket-client
                         :host "127.0.0.1" :port port :token "secret" :timeout 5))
           (is (control-client-connected-p client))
           (is (eq :socket (control-client-transport client)))
           (is (string= "secret" (control-client-token client)))
           (let ((ping (control-client-ping client)))
             (is (eq t (getf ping :pong)))
             (is (= 1 (getf ping :protocol-version))))
           (let ((capabilities (control-client-capabilities client)))
             (is (member :remote-control (getf capabilities :features)))
             (is (member :socket-client (getf capabilities :features))))
           (let ((snapshot (control-client-snapshot client)))
             (is (= +control-protocol-version+ (getf snapshot :protocol-version))))
           (let ((created (control-client-call
                           client :session/create :params '(:id "remote-s1"))))
             (is (string= "remote-s1" (getf created :id))))
           (let ((followed (control-client-follow client :after 0 :limit 10)))
             (is (integerp (getf followed :cursor)))
             (is (= (getf followed :cursor) (control-client-last-cursor client)))
             (is (not (null (getf followed :events)))))
           (let ((bad (connect-control-socket-client
                       :host "localhost" :port port :token "wrong" :timeout 5)))
             (setf bad-client bad)
             (let ((response (control-client-request bad :ping)))
               (is (null (getf response :ok)))
               (is (eq :unauthorized (getf (getf response :error) :code))))
             (let ((condition
                     (handler-case
                         (progn (control-client-ping bad) nil)
                       (control-remote-error (caught) caught))))
               (is (not (null condition)))
               (is (eq :unauthorized (control-protocol-error-code condition)))
               (is (getf (control-remote-error-response condition) :error))))
           (let ((client2 (connect-control-socket-client
                           :host "127.0.0.1" :port port :token "secret" :timeout 5)))
             (unwind-protect
                  (let ((condition
                          (handler-case
                              (progn (control-client-call client2 :does-not-exist)
                                     nil)
                            (control-remote-error (caught) caught))))
                    (is (not (null condition)))
                    (is (eq :unknown-method (control-protocol-error-code condition))))
               (control-client-close client2)))
           ;; CLI remote operations against the in-process socket server.
           (multiple-value-bind (code output error)
               (m255-cli-run (list "--auth-token" "secret"
                                   "remote" "--remote-port" (format nil "~D" port)
                                   "ping"))
             (is (zerop code) "remote ping failed: ~A" error)
             (is (search ":PONG" output))
             (is (search "COMMON-LISP:T" output)))
           (multiple-value-bind (code output error)
               (m255-cli-run (list "--auth-token" "secret"
                                   "remote" "--remote-port" (format nil "~D" port)
                                   "capabilities"))
             (is (zerop code) "remote capabilities failed: ~A" error)
             (is (search ":REMOTE-CONTROL" output)))
           (multiple-value-bind (code output error)
               (m255-cli-run (list "--auth-token" "secret"
                                   "remote" "--remote-port" (format nil "~D" port)
                                   "follow" "--after" "0" "--limit" "5"))
             (is (zerop code) "remote follow failed: ~A" error)
             (is (search ":CURSOR" output)))
           (let ((params (merge-pathnames "params.sexp" (uiop:temporary-directory))))
             (m255-write-text params "(:id \"remote-cli\" :title \"CLI\")")
             (unwind-protect
                  (multiple-value-bind (code output error)
                      (m255-cli-run
                       (list "--auth-token" "secret"
                             "remote" "--remote-port" (format nil "~D" port)
                             "request" "session/create"
                             "--params-file" (namestring params)))
                    (is (zerop code) "remote request failed: ~A" error)
                    (is (search "remote-cli" output)))
               (ignore-errors (delete-file params))))
           (let ((params (merge-pathnames "m255-missing-params.sexp"
                                          (uiop:temporary-directory))))
             (m255-write-text params "(:id \"missing-session\")")
             (unwind-protect
                  (multiple-value-bind (code output error)
                      (m255-cli-run
                       (list "--auth-token" "secret"
                             "remote" "--remote-port" (format nil "~D" port)
                             "request" "session/get" "--params-file"
                             (namestring params)))
                    (declare (ignore output))
                    (is (= +exit-not-found+ code))
                    (is (search "NOT-FOUND" (string-upcase error) :test #'char-equal)))
               (ignore-errors (delete-file params))))
           (multiple-value-bind (code output error)
               (m255-cli-run (list "--auth-token" "secret"
                                   "remote" "--remote-port" (format nil "~D" port)
                                   "request" "no/such-method"))
             (declare (ignore output))
             (is (= +exit-usage+ code))
             (is (search "UNKNOWN-METHOD" (string-upcase error))))
           (multiple-value-bind (code output error)
               (m255-cli-run (list "--auth-token" "secret" "remote" "ping"))
             (declare (ignore output))
             (is (= +exit-usage+ code))
             (is (search "--remote-port" error)))
           (multiple-value-bind (code output error)
               (m255-cli-run (list "remote" "--remote-port" (format nil "~D" port)
                                   "ping"))
             (declare (ignore output))
             (is (= +exit-usage+ code))
             (is (search "--auth-token" error)))
           (multiple-value-bind (code output error)
               (m255-cli-run (list "--auth-token" "wrong"
                                   "remote" "--remote-port" (format nil "~D" port)
                                   "ping"))
             (declare (ignore output))
             (is (= +exit-error+ code))
             (is (search "UNAUTHORIZED" (string-upcase error))))
           ;; Client input validation and close behavior.
           (signals control-client-transport-error
             (connect-control-socket-client :host "example.com" :port port
                                            :token "secret"))
           (signals control-client-transport-error
             (connect-control-socket-client :host "127.0.0.1" :port 0
                                            :token "secret"))
           (control-client-close client)
           (is (not (control-client-connected-p client)))
           (signals control-client-transport-error
             (control-client-ping client))
           (is (null (control-client-close client))))
      (when client (ignore-errors (control-client-close client)))
      (when bad-client (ignore-errors (control-client-close bad-client)))
      (stop-control-socket-server server))
    (is (not (control-socket-server-running-p server)))))

(test m255-control-stream-client-transport-errors
  (let* ((output (make-string-output-stream))
         (client (make-control-stream-client
                  :input (make-string-input-stream "")
                  :output output
                  :token "secret")))
    (is (eq :stream (control-client-transport client)))
    (is (control-client-connected-p client))
    (signals control-client-transport-error
      (control-client-ping client))
    (is (search ":PING" (get-output-stream-string output)))
    (control-client-close client)
    (is (not (control-client-connected-p client)))
    (signals control-client-transport-error
      (control-client-request client :ping))
    (signals invalid-control-request
      (make-control-stream-client :input nil :output output))))

;;; OTLP traces, metrics, and telemetry summary

(test m255-otlp-trace-metrics-payloads-and-summary
  (let* ((events (m255-telemetry-events))
         (exporter (make-otlp-exporter
                    :endpoint "http://collector.invalid/v1/logs"
                    :service-name "m255-test"
                    :timestamp-function
                    (lambda (event)
                      (+ 1000 (* 100 (session-event-sequence event))))))
         (summary (session-telemetry-summary events))
         (traces (otlp-trace-payload exporter events :session-id "m255-session"))
         (metrics (otlp-metrics-payload exporter events :session-id "m255-session")))
    (is (= 9 (getf summary :events)))
    (is (= 1 (getf summary :turns)))
    (is (= 1 (getf summary :model-steps)))
    (is (= 1 (getf summary :tool-calls)))
    (is (= 1 (getf summary :tool-errors)))
    (is (= 10 (getf summary :prompt-tokens)))
    (is (= 5 (getf summary :completion-tokens)))
    (is (= 15 (getf summary :total-tokens)))
    ;; Traces
    (let* ((resource-spans (json-array-items (json-object-get traces "resourceSpans")))
           (resource-span (first resource-spans))
           (resource (json-object-get resource-span "resource"))
           (scope-spans (json-array-items (json-object-get resource-span "scopeSpans")))
           (scope-span (first scope-spans))
           (scope (json-object-get scope-span "scope"))
           (spans (json-array-items (json-object-get scope-span "spans")))
           (turn-span (find "turn 1" spans
                            :key (lambda (span) (json-object-get span "name"))
                            :test #'string=))
           (model-span (find "model step 1/1" spans
                             :key (lambda (span) (json-object-get span "name"))
                             :test #'string=))
           (tool-span (find "tool step 1/2" spans
                            :key (lambda (span) (json-object-get span "name"))
                            :test #'string=)))
      (is (= 1 (length resource-spans)))
      (is (string= "m255-test"
                   (let ((attr (first (json-array-items
                                       (json-object-get resource "attributes")))))
                     (json-object-get (json-object-get attr "value") "stringValue"))))
      (is (string= "ailisp-harness.session.traces"
                   (json-object-get scope "name")))
      (is (= 3 (length spans)))
      (is (not (null turn-span)))
      (is (not (null model-span)))
      (is (not (null tool-span)))
      (is (string= "1100" (json-object-get turn-span "startTimeUnixNano")))
      (is (string= "1900" (json-object-get turn-span "endTimeUnixNano")))
      (is (string= "1200" (json-object-get model-span "startTimeUnixNano")))
      (is (string= "1400" (json-object-get model-span "endTimeUnixNano")))
      (is (string= "1500" (json-object-get tool-span "startTimeUnixNano")))
      (is (string= "1800" (json-object-get tool-span "endTimeUnixNano")))
      (is (= 32 (length (json-object-get turn-span "traceId"))))
      (is (= 16 (length (json-object-get turn-span "spanId"))))
      (is (string= (json-object-get turn-span "spanId")
                   (json-object-get model-span "parentSpanId")))
      (is (string= (json-object-get turn-span "spanId")
                   (json-object-get tool-span "parentSpanId")))
      (is (string= "10"
                   (m255-attribute-value
                    (json-object-get model-span "attributes")
                    "ailisp_harness.tokens.prompt")))
      (is (string= "5"
                   (m255-attribute-value
                    (json-object-get model-span "attributes")
                    "ailisp_harness.tokens.completion")))
      (is (string= "1"
                   (m255-attribute-value
                    (json-object-get tool-span "attributes")
                    "ailisp_harness.turn")))
      (is (= 1 (json-object-get (json-object-get turn-span "status") "code")))
      (is (= 1 (json-object-get (json-object-get model-span "status") "code")))
      (is (string= "ailisp-harness.session.traces"
                   (json-object-get scope "name"))))
    ;; Metrics
    (let* ((resource-metrics (json-array-items
                              (json-object-get metrics "resourceMetrics")))
           (scope-metrics (first (json-array-items
                                  (json-object-get (first resource-metrics)
                                                   "scopeMetrics"))))
           (scope (json-object-get scope-metrics "scope"))
           (metric-items (json-array-items (json-object-get scope-metrics "metrics")))
           (metric-by-name (lambda (name)
                             (find name metric-items
                                   :key (lambda (metric)
                                          (json-object-get metric "name"))
                                   :test #'string=))))
      (is (= 1 (length resource-metrics)))
      (is (string= "ailisp-harness.session.metrics" (json-object-get scope "name")))
      (is (= 8 (length metric-items)))
      (flet ((metric-value (name)
               (let* ((metric (funcall metric-by-name name))
                      (sum (json-object-get metric "sum"))
                      (point (first (json-array-items
                                     (json-object-get sum "dataPoints")))))
                 (is (eq :true (json-object-get sum "isMonotonic")))
                 (is (= 2 (json-object-get sum "aggregationTemporality")))
                 (is (string= "1100" (json-object-get point "startTimeUnixNano")))
                 (is (string= "1900" (json-object-get point "timeUnixNano")))
                 (json-object-get point "asInt"))))
        (is (string= "9" (metric-value "ailisp_harness.session.events")))
        (is (string= "1" (metric-value "ailisp_harness.session.turns")))
        (is (string= "1" (metric-value "ailisp_harness.session.model_steps")))
        (is (string= "1" (metric-value "ailisp_harness.session.tool_calls")))
        (is (string= "1" (metric-value "ailisp_harness.session.tool_errors")))
        (is (string= "10" (metric-value "ailisp_harness.provider.prompt_tokens")))
        (is (string= "5" (metric-value "ailisp_harness.provider.completion_tokens")))
        (is (string= "15" (metric-value "ailisp_harness.provider.total_tokens")))))
    ;; Endpoint derivation and explicit overrides.
    (is (string= "http://collector.invalid/v1/logs"
                 (otlp-exporter-endpoint exporter)))
    (is (string= "http://collector.invalid/v1/traces"
                 (otlp-exporter-traces-endpoint exporter)))
    (is (string= "http://collector.invalid/v1/metrics"
                 (otlp-exporter-metrics-endpoint exporter)))
    (let ((custom (make-otlp-exporter
                   :endpoint "http://collector.invalid/custom"
                   :traces-endpoint "http://collector.invalid/trace-custom"
                   :metrics-endpoint "http://collector.invalid/metric-custom")))
      (is (string= "http://collector.invalid/trace-custom"
                   (otlp-exporter-traces-endpoint custom)))
      (is (string= "http://collector.invalid/metric-custom"
                   (otlp-exporter-metrics-endpoint custom))))
    (let ((derived (make-otlp-exporter :endpoint "http://collector.invalid")))
      (is (string= "http://collector.invalid/v1/traces"
                   (otlp-exporter-traces-endpoint derived)))
      (is (string= "http://collector.invalid/v1/metrics"
                   (otlp-exporter-metrics-endpoint derived))))
    (signals invalid-otlp-config
      (make-otlp-exporter :endpoint "http://collector.invalid/v1/logs"
                          :traces-endpoint "/relative"))
    (signals invalid-otlp-config
      (make-otlp-exporter :endpoint "http://collector.invalid/v1/logs"
                          :metrics-endpoint "http://collector.invalid/bad space"))))

(test m255-otlp-export-traces-metrics-and-cli-signals
  (let* ((events (m255-telemetry-events))
         (transport (make-instance 'm255-mock-transport))
         (exporter (make-otlp-exporter
                    :endpoint "http://collector.invalid/v1/logs"
                    :transport transport))
         (traces (otlp-export-traces exporter events :session-id "m255-session"))
         (metrics (otlp-export-metrics exporter events :session-id "m255-session"))
         (requests (reverse (m255-transport-requests transport))))
    (is (= 3 (getf traces :exported-spans)))
    (is (= 1 (getf traces :requests)))
    (is (string= "http://collector.invalid/v1/traces" (getf traces :endpoint)))
    (is (= 8 (getf metrics :exported-metrics)))
    (is (= 1 (getf metrics :requests)))
    (is (string= "http://collector.invalid/v1/metrics" (getf metrics :endpoint)))
    (is (= 2 (length requests)))
    (is (string= "http://collector.invalid/v1/traces" (http-request-url (first requests))))
    (is (string= "http://collector.invalid/v1/metrics" (http-request-url (second requests))))
    (is (search "resourceSpans" (http-request-body (first requests))))
    (is (search "resourceMetrics" (http-request-body (second requests)))))
  (m255-with-temp-dir (directory)
    (let* ((session-directory (merge-pathnames "sessions/" directory))
           (profile (merge-pathnames "profile.sexp" directory))
           (fixture (load-session-fixture (m18-fixture-path)))
           (profile-args (list "--profile" (namestring profile))))
      (m18-seed-file-session session-directory "m18-fixture" fixture)
      (m255-write-profile profile
                          (list :id "m255-telemetry-cli"
                                :session-directory (namestring session-directory)))
      (with-mock-server (server
                         (lambda (request stream)
                           (declare (ignore request))
                           (mock-write-response
                            stream :status 200
                            :headers '(("Content-Type" . "application/json"))
                            :body "{}")))
        (multiple-value-bind (code output error)
            (m255-cli-run
             (append (list "export" "otlp" "m18-fixture"
                           "--signal" "traces"
                           "--endpoint" (mock-server-url server "/v1/logs"))
                     profile-args))
          (is (zerop code) "export traces failed: ~A" error)
          (is (search ":EXPORTED-SPANS 1" output))
          (is (string= "/v1/traces"
                       (getf (first (mock-server-requests server)) :path)))
          (is (search "resourceSpans"
                      (getf (first (mock-server-requests server)) :body))))
        (multiple-value-bind (code output error)
            (m255-cli-run
             (append (list "export" "otlp" "m18-fixture"
                           "--signal" "metrics"
                           "--endpoint" (mock-server-url server "/v1/logs"))
                     profile-args))
          (is (zerop code) "export metrics failed: ~A" error)
          (is (search ":EXPORTED-METRICS 8" output))
          (is (string= "/v1/metrics"
                       (getf (second (mock-server-requests server)) :path)))
          (is (search "resourceMetrics"
                      (getf (second (mock-server-requests server)) :body))))
        (multiple-value-bind (code output error)
            (m255-cli-run (append (list "export" "otlp" "m18-fixture"
                                        "--signal" "bogus"
                                        "--endpoint" (mock-server-url server "/v1/logs"))
                                  profile-args))
          (declare (ignore output))
          (is (= +exit-usage+ code))
          (is (search "--signal" error)))))))

#+sbcl
(test m255-cli-serve-socket-subprocess
  (m255-with-temp-dir (directory)
    (let* ((root (asdf:system-source-directory "ailh"))
           (script (namestring (merge-pathnames "scripts/ailisp-harness" root)))
           (profile (merge-pathnames "profile.sexp" directory))
           (session-directory (merge-pathnames "sessions/" directory))
           (process nil)
           (client nil))
      (m255-write-profile
       profile
       (list :id "m255-socket-cli"
             :session-directory (namestring session-directory)))
      (unwind-protect
           (progn
             (setf process
                   (uiop:launch-program
                    (list script
                          "--profile" (namestring profile)
                          "--auth-token" "socket-secret"
                          "serve" "socket" "--port" "0")
                    :output :stream
                    :error-output :stream))
             (let* ((line (sb-ext:with-timeout 60
                            (read-line (uiop:process-info-output process))))
                    (marker "127.0.0.1:")
                    (pos (and (stringp line) (search marker line)))
                    (port (and pos
                               (parse-integer (subseq line (+ pos (length marker)))
                                              :junk-allowed t))))
               (is (stringp line))
               (is (integerp port))
               (is (and (integerp port) (plusp port)))
               (when (and (integerp port) (plusp port))
                 (setf client (connect-control-socket-client
                               :host "127.0.0.1" :port port
                               :token "socket-secret" :timeout 5))
                 (is (string= "socket-secret" (control-client-token client)))
                 (is (eq t (getf (control-client-ping client) :pong)))
                 (multiple-value-bind (code output error)
                     (m255-cli-run
                      (list "--auth-token" "socket-secret"
                            "remote" "--remote-port" (format nil "~D" port)
                            "capabilities"))
                   (is (zerop code) "remote capabilities failed: ~A" error)
                   (is (search ":PROTOCOL-VERSION" output))
                   (is (search ":REMOTE-CONTROL" output))))))
        (when client (ignore-errors (control-client-close client)))
        (when process (ignore-errors (uiop:terminate-process process :urgent t)))
        (when process (ignore-errors (uiop:wait-process process)))))))

(test m255-provider-list-models-catalog-and-remote
  (let* ((deepseek (make-provider-from-config
                    (list :kind :deepseek
                          :id :deepseek-models
                          :model "deepseek-chat"
                          :credential-env "M255_MISSING_KEY")))
         (catalog (ailh-llm:provider-list-models deepseek)))
    (is (eq :catalog (getf catalog :source)))
    (is (not (getf catalog :remote-p)))
    (is (equal '("deepseek-chat" "deepseek-reasoner")
               (getf catalog :available-models)))
    (is (string= "https://api.deepseek.com/models"
                 (ailh-llm-providers::%provider-models-url deepseek))))
  (let* ((transport
           (make-instance
            'm255-mock-transport
            :body "{\"object\":\"list\",\"data\":[{\"id\":\"deepseek-chat\",\"owned_by\":\"deepseek\"}]}"))
         (provider
           (make-provider-from-config
            (list :kind :deepseek
                  :id :deepseek-remote
                  :model "deepseek-chat"
                  :base-url "https://api.deepseek.com/anthropic"
                  :credential-env "M255_DEEPSEEK_KEY")
            :credential-provider
            (make-memory-credential-provider
             :credentials (list (cons "M255_DEEPSEEK_KEY" "deep-secret")))
            :transport transport))
         (result (ailh-llm:provider-list-models provider :refresh t))
         (request (first (m255-transport-requests transport)))
         (models (getf result :models)))
    (is (string= "https://api.deepseek.com/models" (http-request-url request)))
    (is (string= "Bearer deep-secret"
                 (http-header-value (http-request-headers request)
                                    "Authorization")))
    (is (eq :remote (getf result :source)))
    (is (equal '("deepseek-chat") (getf result :available-models)))
    (let ((entry (find "deepseek-chat" models
                       :key (lambda (item) (getf item :id))
                       :test #'string=)))
      (is (not (null entry)))
      (is (= 131072 (getf entry :context-window)))))
  (let* ((transport
           (make-instance
            'm255-mock-transport
            :body "{\"object\":\"list\",\"data\":[{\"id\":\"remote-a\",\"owned_by\":\"mock\"},{\"id\":\"remote-b\"}]}"))
         (provider
           (make-provider-from-config
            (list :kind :openai-compatible
                  :id :remote-models
                  :model "remote-a"
                  :base-url "https://example.invalid/v1"
                  :credential-env "M255_REMOTE_KEY"
                  :model-capabilities
                  (list (list :model "remote-a" :context-window 50000)))
            :credential-provider
            (make-memory-credential-provider
             :credentials (list (cons "M255_REMOTE_KEY" "secret")))
            :transport transport))
         (result (ailh-llm:provider-list-models provider :refresh t))
         (request (first (m255-transport-requests transport)))
         (models (getf result :models)))
    (is (eq :remote (getf result :source)))
    (is (getf result :remote-p))
    (is (equal '("remote-a" "remote-b") (getf result :available-models)))
    (is (string= "https://example.invalid/v1/models" (http-request-url request)))
    (is (eq :get (http-request-method request)))
    (let ((entry (find "remote-a" models
                       :key (lambda (item) (getf item :id))
                       :test #'string=)))
      (is (= 50000 (getf entry :context-window)))
      (is (string= "mock" (getf entry :owned-by)))
      (is (getf entry :remote-p)))
    (let ((entry (find "remote-b" models
                       :key (lambda (item) (getf item :id))
                       :test #'string=)))
      (is (not (null entry)))
      (is (getf entry :remote-p))))
  (let* ((transport (make-instance 'm255-mock-transport
                                   :status 401
                                   :body "{\"error\":{\"message\":\"bad key\"}}"))
         (provider
           (make-provider-from-config
            (list :kind :openai-compatible
                  :id :remote-fail
                  :model "m"
                  :base-url "https://example.invalid/v1"
                  :credential-env "M255_REMOTE_KEY")
            :credential-provider
            (make-memory-credential-provider
             :credentials (list (cons "M255_REMOTE_KEY" "secret")))
            :transport transport)))
    (signals provider-authentication-error
      (ailh-llm:provider-list-models provider :refresh t)))
  (let* ((transport (make-instance 'm255-mock-transport
                                   :status 200
                                   :body "{\"object\":\"list\"}"))
         (provider
           (make-provider-from-config
            (list :kind :openai-compatible
                  :id :remote-malformed
                  :model "m"
                  :base-url "https://example.invalid/v1"
                  :credential-env "M255_REMOTE_KEY")
            :credential-provider
            (make-memory-credential-provider
             :credentials (list (cons "M255_REMOTE_KEY" "secret")))
            :transport transport)))
    (signals provider-response-error
      (ailh-llm:provider-list-models provider :refresh t))))
