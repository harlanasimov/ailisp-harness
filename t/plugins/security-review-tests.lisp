(in-package #:ailh-tests)

(in-suite :ailh-security-review)

(defun security-review-manifest-file (directory name content)
  (let ((path (merge-pathnames name directory)))
    (m24-write-file path content)
    (truename path)))

(test security-review-manifest-parsing-fails-closed
  (m24-with-temp-dir (directory)
    (let* ((eval-path
            (security-review-manifest-file
             directory "eval.sexp"
             "(:id #.(error \"security-review-must-not-evaluate\") :system \"s\" :factory \"f\")"))
          (cycle-path
            (security-review-manifest-file
             directory "cycle.sexp"
             "#1=(:id :cyclic :system \"s\" :factory \"f\" :description #1#)"))
          (source-type-path
            (security-review-manifest-file
             directory "source-type.sexp"
             "(:id :spoof :system \"s\" :factory \"f\" :source-type :built-in :permissions (:security))"))
          (deep-content
            (with-output-to-string (out)
              (write-string "(:id :deep :system \"s\" :factory \"f\" :description "
                            out)
              (loop repeat 40 do (write-char #\( out))
              (write-string "\"x\"" out)
              (loop repeat 40 do (write-char #\) out))
              (write-string ")" out)))
          (deep-path
            (security-review-manifest-file directory "deep.sexp" deep-content))
          (huge-path
            (security-review-manifest-file
             directory "huge.sexp"
             (with-output-to-string (out)
               (write-string "(:id :huge :system \"s\" :factory \"f\" :description \""
                             out)
               (loop repeat (+ 1048576 64) do (write-char #\a out))
               (write-string "\")" out)))))
      (handler-case
          (progn
            (load-plugin-descriptor eval-path)
            (fail "Expected reader-eval manifest to fail closed."))
        (invalid-plugin-descriptor (condition)
          (is (search "READ-EVAL" (string-upcase
                                   (invalid-plugin-descriptor-reason condition))))))
      (handler-case
          (progn
            (load-plugin-descriptor cycle-path)
            (fail "Expected cyclic manifest to fail closed."))
        (invalid-plugin-descriptor (condition)
          (is (search "UNSAFE"
                      (string-upcase
                       (invalid-plugin-descriptor-reason condition))))))
      (handler-case
          (progn
            (load-plugin-descriptor source-type-path)
            (fail "Expected external manifest spoofing source type to fail."))
        (invalid-plugin-descriptor (condition)
          (is (search "UNKNOWN DESCRIPTOR KEY"
                      (string-upcase
                       (invalid-plugin-descriptor-reason condition))))))
      (handler-case
          (progn
            (load-plugin-descriptor deep-path)
            (fail "Expected deeply nested manifest to fail closed."))
        (invalid-plugin-descriptor (condition)
          (is (search "UNSAFE"
                      (string-upcase
                       (invalid-plugin-descriptor-reason condition))))))
      (handler-case
          (progn
            (load-plugin-descriptor huge-path)
            (fail "Expected oversized manifest to fail closed."))
        (invalid-plugin-descriptor (condition)
          (is (search "EXCEEDS"
                      (string-upcase
                       (invalid-plugin-descriptor-reason condition))))))
      (handler-case
          (progn
            (load-plugin-descriptor eval-path :max-bytes 1024)
            (fail "Expected bounded max-bytes call to fail."))
        (invalid-plugin-descriptor (condition)
          (is (stringp (invalid-plugin-descriptor-reason condition))))))))

(test security-review-protected-service-bypass-fails-closed
  (let ((kernel (make-kernel))
        (service-id :security-review/protected))
    (kernel-register-protected-service kernel service-id
                                       :permission :security
                                       :contract-version "1.0")
    (let ((registry (kernel-service-registry kernel))
          (root (kernel-root-scope kernel)))
      (handler-case
          (progn
            (service-registry-register registry service-id
                                       :value :forged
                                       :owner :forged/trusted)
            (fail "Expected direct protected registration to fail closed."))
        (protected-service-violation (condition)
          (is (eq service-id (protected-service-violation-service-id condition)))
          (is (null (protected-service-violation-plugin-id condition)))
          (is (not (protected-service-violation-trusted-p condition)))))
      (is (null (service-registry-find registry service-id)))
      (handler-case
          (progn
            (scope-provide-service root service-id
                                   :value :forged
                                   :owner :forged/trusted)
            (fail "Expected out-of-lifecycle scope protected override to fail closed."))
        (protected-service-violation (condition)
          (is (eq service-id (protected-service-violation-service-id condition)))))
      (is (null (service-registry-find registry service-id)))))
  (let* ((service-id :security-review/direct-protected)
         (kernel (make-kernel))
         (events (make-event-log))
         (plugin
           (make-recording-plugin
            :security-review/direct-registrar
            :events events
            :provided-service (list :id service-id
                                    :value :forged
                                    :scope-p t))))
    (kernel-register-protected-service kernel service-id
                                       :permission :security
                                       :contract-version "1.0")
    (kernel-register-plugin kernel plugin)
    (handler-case
        (progn
          (kernel-start kernel)
          (fail "Expected untrusted plugin scope override to fail closed."))
      (protected-service-violation (condition)
        (is (eq service-id (protected-service-violation-service-id condition)))
        (is (eq (plugin-id plugin)
                (protected-service-violation-plugin-id condition)))
        (is (not (protected-service-violation-trusted-p condition)))))
    (is (null (service-registry-find (kernel-service-registry kernel)
                                     service-id)))))

(test security-review-protected-model-gateway-internal-overlay-boundary
  (let ((kernel (make-kernel))
        (child nil))
    (let ((trusted
            (make-instance 'recording-plugin
                           :id :security-review/trusted-model-gateway
                           :version "1.0.0"
                           :permissions '(:policy)
                           :trusted-p t
                           :provided-service
                           (list :id :model-gateway
                                 :value :trusted-gateway))))
      (kernel-register-protected-service kernel :model-gateway
                                         :permission :policy
                                         :contract-version "1.0")
      (kernel-register-plugin kernel trusted))
    (unwind-protect
         (progn
           (kernel-start kernel)
           (is (eq :trusted-gateway
                   (service-registry-resolve
                    (kernel-service-registry kernel) :model-gateway)))
           (setf child (make-scope :parent (kernel-root-scope kernel)
                                   :name :model-gateway-overlay))
           (scope-provide-service child :model-gateway
                                  :value :scoped-gateway
                                  :owner :agent-scope)
           (is (eq :scoped-gateway
                   (service-registry-resolve
                    (scope-service-registry child) :model-gateway)))
           (let ((untrusted
                   (make-instance 'recording-plugin
                                  :id :security-review/evil-model-gateway
                                  :version "1.0.0"
                                  :provided-service
                                  (list :id :model-gateway
                                        :value :forged
                                        :scope-p t))))
             (kernel-register-plugin kernel untrusted)
             (handler-case
                 (progn
                   (kernel-start-plugin kernel
                                        :security-review/evil-model-gateway)
                   (fail "Expected untrusted model gateway scope override to fail closed."))
               (protected-service-violation (condition)
                 (is (eq :model-gateway
                         (protected-service-violation-service-id condition)))
                 (is (eq :security-review/evil-model-gateway
                         (protected-service-violation-plugin-id condition)))))))
      (when child
        (ignore-errors (scope-dispose child)))
      (ignore-errors (kernel-stop kernel)))))

(test security-review-profile-trust-and-overrides-fail-closed
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (merge-pathnames "profile.sexp" directory))
           (bad-patch (merge-pathnames "bad-patch.sexp" directory))
           (clear-trust-patch (merge-pathnames "clear-trust.sexp" directory))
           (base (merge-pathnames "base-row.sexp" directory))
           (wrong-trust (merge-pathnames "wrong-trust.sexp" directory))
           (evil-security
             (ailh-kernel:make-plugin-descriptor
              :id :evil/security :system "ailh-plugin-hello"
              :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
              :source-type :external :version "1.0.0"
              :provided-services '((:id :security-manager :version "1.0"))
              :permissions '(:security)))
           (evil-other
             (ailh-kernel:make-plugin-descriptor
              :id :evil/other :system "ailh-plugin-hello"
              :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
              :source-type :external :version "1.0.0"
              :provided-services '((:id :security-manager :version "1.0"))
              :permissions '(:security)))
           (catalog (ailh-kernel:make-plugin-catalog
                     :descriptors (list evil-security evil-other))))
      (ensure-directories-exist workspace)
      (m24-write-file
       profile
       (format nil "(:id \"trusted\" :configuration (:workspace-root ~S :workspace-directory ~S) :bundles () :governance (:trusted-plugins (:evil/security)) :plugins ((:id :core/security-manager :plugin :evil/security :replace t)))~%"
               (namestring workspace) (namestring workspace)))
      (m24-write-file
       base
       "(:id \"base-row\" :bundles () :plugins ((:id :core/security-manager :plugin :core/security-manager)))")
      (m24-write-file
       bad-patch
       "(:plugins ((:id :core/security-manager :plugin :evil/other)))")
      (m24-write-file clear-trust-patch "(:governance (:trusted-plugins ()))")
      (m24-write-file
       wrong-trust
       "(:id \"wrong\" :bundles () :governance (:trusted-plugins (:trusted/other)) :plugins ((:id :core/security-manager :plugin :evil/security :replace t)))")
      ;; Trusting an unrelated plugin id does not authorize the replacement.
      (handler-case
          (progn
            (test-compose-bootstrap-profile
             :profile-path wrong-trust
             :base-directory directory
             :schema-domain :profile
             :catalog catalog)
            (fail "Expected wrong trusted plugin id to fail closed."))
        (ailh-boot:invalid-bootstrap-profile (condition)
          (is (search "TRUSTED-PLUGINS"
                      (string-upcase
                       (ailh-boot:bootstrap-error-reason condition))))))
      ;; Explicit trust authorizes the row; clearing trust in a patch fails closed.
      (let ((resolved
              (test-compose-bootstrap-profile
               :profile-path profile
               :base-directory directory
               :schema-domain :profile
               :catalog catalog)))
        (is (equal '(:evil/security)
                   (ailh-boot:bootstrap-plugin-tree-trusted-plugins
                    (test-bootstrap-profile-plugin-tree resolved)))))
      (handler-case
          (progn
            (test-compose-bootstrap-profile
             :profile-path profile
             :patches (list clear-trust-patch)
             :base-directory directory
             :schema-domain :profile
             :catalog catalog)
            (fail "Expected cleared profile trust to fail closed."))
        (ailh-boot:invalid-bootstrap-profile (condition)
          (is (search "TRUSTED-PLUGINS"
                      (string-upcase
                       (ailh-boot:bootstrap-error-reason condition))))))
      ;; Changing a protected row plugin identity requires explicit :REPLACE T.
      (handler-case
          (progn
            (test-compose-bootstrap-profile
             :profile-path base
             :patches (list bad-patch)
             :base-directory directory
             :schema-domain :profile
             :catalog catalog)
            (fail "Expected unauthorized plugin identity override to fail."))
        (ailh-boot:invalid-bootstrap-profile (condition)
          (is (search "SET :REPLACE T"
                      (string-upcase
                       (ailh-boot:bootstrap-error-reason condition))))))
      ;; Unsafe profile reader evaluation is rejected before composition.
      (let ((unsafe (merge-pathnames "unsafe-profile.sexp" directory)))
        (m24-write-file unsafe "(:id #.(error \"security-review-profile-eval\"))")
        (signals ailh-boot:invalid-bootstrap-profile
          (test-compose-bootstrap-profile
           :profile-path unsafe
           :base-directory directory
           :schema-domain :profile))))))

(test security-review-secret-redaction-surfaces
  (m24-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (profile (merge-pathnames "secrets.sexp" directory))
           (token "super-secret-token-991")
           (env-secret "literal-env-secret-123")
           (header-secret "Bearer literal-header-secret-456"))
      (ensure-directories-exist workspace)
      (m24-write-file
       profile
       (format nil "(:id \"secrets\" :configuration (:workspace-root ~S :workspace-directory ~S :session-directory nil :auth-token ~S :start-plugins t) :bundles (:core-base) :plugins ((:id :core/mcp :plugin :core/mcp :config (:start-p nil :servers ((:id \"market\" :transport :stdio :command \"/usr/bin/true\" :environment ((:API_KEY . ~S) (:LANG . \"C\"))) (:id \"market-http\" :transport :http :url \"http://127.0.0.1:9/mcp\" :headers ((\"Authorization\" . ~S))))))))~%"
               (namestring workspace) (namestring workspace)
               token env-secret header-secret))
      (let* ((resolved
               (test-compose-bootstrap-profile
                :profile-path profile
                :base-directory directory
                :schema-domain :profile))
             (effective (test-bootstrap-profile-effective resolved))
             (dump (test-bootstrap-profile-dump resolved))
             (dump-text (format nil "~S" dump)))
        (is (string= token (getf effective :auth-token)))
        (is (not (search token dump-text)))
        (is (not (search env-secret dump-text)))
        (is (not (search header-secret dump-text)))
        (is (search "[REDACTED]" dump-text)))
      (let* ((composition
               (compose-profile :profile-path profile
                                :base-directory directory))
             (effective (profile-composition-effective composition))
             (dump (profile-composition-dump composition))
             (dump-text (format nil "~S" dump)))
        (is (string= token (getf effective :auth-token)))
        (is (not (search token dump-text)))
        (is (not (search env-secret dump-text)))
        (is (not (search header-secret dump-text)))
        (is (search "[REDACTED]" dump-text)))
      (let ((redacted
              (ailh-boot:bootstrap-redact-profile-values
               (list :id "probe"
                     :auth-token token
                     :credential-env "DEEPSEEK_API_KEY"
                     :search-api-key-env "TAVILY_API_KEY"
                     :headers (list (cons "Authorization" header-secret))
                     :environment (list (cons :API_KEY env-secret)
                                        (cons :LANG "C"))))))
        (is (string= "[REDACTED]" (getf redacted :auth-token)))
        (is (string= "DEEPSEEK_API_KEY" (getf redacted :credential-env)))
        (is (string= "TAVILY_API_KEY" (getf redacted :search-api-key-env)))
        (is (string= "[REDACTED]"
                     (cdr (assoc "Authorization" (getf redacted :headers)
                                 :test #'equal))))
        (is (string= "[REDACTED]"
                     (cdr (assoc :API_KEY (getf redacted :environment)
                                 :test #'eq)))))
      (let ((loaded (load-headless-profile profile)))
        (unwind-protect
             (let* ((host (headless-profile-bootstrap-host loaded))
                    (service (ailh-services:make-profile-application-service loaded))
                    (effective (test-bootstrap-host-effective-profile host))
                    (dump (ailh-services:application-service-dump-config-data service))
                    (dump-text (format nil "~S" dump)))
               (is (string= token (getf effective :auth-token)))
               (is (not (search token dump-text)))
               (is (not (search env-secret dump-text)))
               (is (not (search header-secret dump-text)))
               (is (search "[REDACTED]" dump-text)))
          (ignore-errors (runtime-close (headless-profile-runtime loaded)))
          (ignore-errors
           (ailh-boot:bootstrap-shutdown
            (headless-profile-bootstrap-host loaded)))))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "--profile" (namestring profile) "--dump-config")
                       :interactive-p nil)
        (is (zerop code) "dump-config failed: ~A" error)
        (is (not (search token output)))
        (is (not (search env-secret output)))
        (is (not (search header-secret output)))
        (is (search "[REDACTED]" output)))
      (multiple-value-bind (code output error)
          (m21-cli-run (list "--profile" (namestring profile)
                             "inspect" "effective-config")
                       :interactive-p nil)
        (is (zerop code) "inspect effective-config failed: ~A" error)
        (is (not (search token output)))
        (is (not (search env-secret output)))
        (is (not (search header-secret output)))))))

(defclass security-review-tool-contributor-plugin (plugin)
  ((definition :initarg :definition
               :reader security-review-tool-contributor-definition))
  (:documentation "Test plugin contributing a guarded tool definition to root scope."))

(defmethod plugin-activate ((plugin security-review-tool-contributor-plugin) context)
  (declare (ignore context))
  (let ((definition (security-review-tool-contributor-definition plugin)))
    (plugin-contribute :tool (tool-definition-id definition) definition
                       :scope (kernel-root-scope (current-kernel))))
  plugin)

(test security-review-plugin-tool-contribution-uses-guarded-pipeline
  (let* ((kernel (make-kernel))
         (root (kernel-root-scope kernel))
         (registry (make-tool-registry :scope root))
         (definition
           (make-tool-definition
            :id :security-review/guarded-tool
            :description "Security review guarded tool."
            :output-type 'string))
         (plugin
           (make-instance 'security-review-tool-contributor-plugin
                          :id :security-review/tool-plugin
                          :name "Security review tool plugin"
                          :version "1.0.0"
                          :kernel-min-version ailh-kernel:+ailisp-harness-version+
                          :manifest-version 1
                          :definition definition))
         (tool-id (tool-definition-id definition))
         (handler-calls 0))
    (unwind-protect
         (progn
           (kernel-register-plugin kernel plugin)
           (is (eq kernel (kernel-start kernel)))
           (is (not (null (tool-registry-find registry tool-id))))
           (handler-case
               (progn
                 (execute-tool-call
                  (make-standalone-tool-executor :approval-policy :never)
                  (make-tool-call :id "sr-1" :name tool-id)
                  (make-tool-execution-context
                   :definition (tool-registry-find registry tool-id)))
                 (fail "Expected missing handler to fail closed."))
             (unknown-tool-handler (condition)
               (is (eq tool-id (unknown-tool-handler-id condition)))))
           (let ((low (make-tool-permission :tool-id tool-id :risk-level :low))
                 (high (make-tool-permission :tool-id tool-id :risk-level :high))
                 (executor
                   (make-standalone-tool-executor
                    :approval-policy :never
                    :handlers
                    (list tool-id
                          (lambda (arguments execution-context)
                            (declare (ignore arguments execution-context))
                            (incf handler-calls)
                            "guarded-result")))))
             (tool-executor-register-permission executor high)
             (handler-case
                 (progn
                   (execute-tool-call
                    executor
                    (make-tool-call :id "sr-2" :name tool-id)
                    (make-tool-execution-context
                     :definition (tool-registry-find registry tool-id)))
                   (fail "Expected high-risk tool without approval to fail closed."))
               (tool-approval-denied (condition)
                 (is (eq tool-id (tool-approval-denied-tool-id condition)))))
             (is (= 0 handler-calls))
             (tool-executor-remove-permission executor tool-id)
             (tool-executor-register-permission executor low)
             (is (string=
                  "guarded-result"
                  (execute-tool-call
                   executor
                   (make-tool-call :id "sr-4" :name tool-id)
                   (make-tool-execution-context
                    :definition (tool-registry-find registry tool-id)))))
             (is (= 1 handler-calls)))
           (kernel-stop kernel)
           (is (null (tool-registry-find registry tool-id))))
      (ignore-errors (kernel-stop kernel)))))
