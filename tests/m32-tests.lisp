(in-package #:lisp-harness.tests)

(in-suite :lisp-harness.m32)

(defun m32-policy (id function &key (priority 0) (enabled-p t))
  (make-security-policy :id id
                        :name (string id)
                        :priority priority
                        :enabled-p enabled-p
                        :function function))

(defun m32-allow-decision (&key obligations)
  (make-policy-decision :decision (if obligations :allow-with-constraints :allow)
                        :reason "m32 test allow"
                        :matched-rules '(:m32-test)
                        :obligations obligations))

(defun m32-deny-decision (&optional (reason "m32 test deny"))
  (make-policy-decision :decision :deny
                        :reason reason
                        :matched-rules '(:m32-test-deny)))

(defun m32-approval-decision (&optional (reason "m32 test approval"))
  (make-policy-decision :decision :require-approval
                        :reason reason
                        :matched-rules '(:m32-test-approval)
                        :approval-required-p t))

(defun m32-policy-function (action decision)
  (lambda (manager request)
    (declare (ignore manager))
    (when (eq action (security-request-action request))
      decision)))

(test m32-security-principal-request-and-decision-model
  (let* ((principal (make-security-principal
                     :id :agent-1
                     :kind :agent
                     :attributes (list :role :tester)))
         (request (make-security-request
                   :principal principal
                   :action :tool-call
                   :resource :echo
                   :tool-id :echo
                   :risk-level :low
                   :metadata (list :reason :test)))
         (allow (make-policy-decision :decision :allow :reason "ok"))
         (deny (m32-deny-decision))
         (approval (m32-approval-decision))
         (constraints (make-policy-decision
                       :decision :allow-with-constraints
                       :reason "limited"
                       :obligations '(:timeout 2 :max-output-bytes 512))))
    (is (eq :agent-1 (security-principal-id principal)))
    (is (eq :agent (security-principal-kind principal)))
    (is (equal '(:role :tester) (security-principal-attributes principal)))
    (is (eq :tool-call (security-request-action request)))
    (is (eq :echo (security-request-tool-id request)))
    (is (equal '(:role :tester)
               (getf (getf (security-request-data request) :principal)
                     :attributes)))
    (is (policy-decision-allowed-p allow))
    (is (policy-decision-allowed-p constraints))
    (is (not (policy-decision-allowed-p deny)))
    (is (policy-decision-denied-p deny))
    (is (not (policy-decision-allowed-p approval)))
    (is (policy-decision-approval-required-p approval))
    (is (= 2 (policy-decision-constraint constraints :timeout)))
    (is (= 512 (policy-decision-constraint constraints :max-output-bytes)))
    (is (null (policy-decision-constraint constraints :missing)))
    (is (= 99 (policy-decision-constraint constraints :missing 99)))
    (is (eq :deny (getf (policy-decision-data deny) :decision)))
    (is (search "DENY" (policy-decision-explanation deny)))
    (signals invalid-security-request
      (make-security-principal :id nil))
    (signals invalid-security-request
      (make-security-principal :id :x :kind 42))
    (signals invalid-security-request
      (make-security-request :action nil))
    (signals invalid-security-request
      (make-security-request :action :tool-call :risk-level :extreme))
    (signals invalid-security-request
      (make-security-request :action :tool-call :principal 42))
    (signals invalid-security-request
      (make-security-request :action :tool-call :metadata '(:odd)))
    (signals invalid-policy-decision
      (make-policy-decision :decision :maybe))
    (signals invalid-policy-decision
      (make-policy-decision :decision :allow :obligations '(:bad)))
    (signals invalid-policy-decision
      (make-policy-decision :decision :allow :audit-level :verbose))))

(test m32-security-manager-policies-precedence-and-context
  (let* ((deny-policy (m32-policy :deny-echo
                                  (m32-policy-function :echo (m32-deny-decision))
                                  :priority 1))
         (allow-policy (m32-policy :allow-echo
                                   (m32-policy-function :echo
                                                        (make-policy-decision :decision :allow
                                                                              :reason "allowed"))
                                   :priority 100))
         (require-policy (m32-policy :require-network
                                     (m32-policy-function :network
                                                          (m32-approval-decision))
                                     :priority 5))
         (constraint-policy
           (m32-policy :constraints-process
                       (m32-policy-function
                        :process-execute
                        (make-policy-decision :decision :allow-with-constraints
                                              :reason "limited process"
                                              :obligations '(:timeout 3
                                                             :max-output-bytes 1024)))
                       :priority 20))
         (disabled-policy (m32-policy :disabled-deny
                                      (m32-policy-function :resource (m32-deny-decision))
                                      :enabled-p nil))
         (manager (make-security-manager
                   :name "m32-test-manager"
                   :policies (list allow-policy deny-policy require-policy
                                   constraint-policy disabled-policy)))
         (call-request (make-security-request :action :echo :resource :echo
                                              :tool-id :echo :risk-level :low))
         (process-request (make-security-request :action :process-execute
                                                 :resource "/bin/echo"))
         (network-request (make-security-request :action :network
                                                 :resource "https://example.com")))
    (is (string= "m32-test-manager" (security-manager-name manager)))
    (is (= 4 (length (security-manager-policies manager))))
    (is (not (member disabled-policy (security-manager-policies manager))))
    (is (eq allow-policy (first (security-manager-policies manager))))
    (is (eq deny-policy (find-policy manager :deny-echo)))
    (let ((decision (evaluate-policy manager call-request)))
      (is (policy-decision-denied-p decision))
      (is (member :deny-echo (policy-decision-matched-rules decision) :test #'equal))
      (is (search "m32 test deny" (policy-decision-reason decision))))
    (is (policy-decision-allowed-p (evaluate-policy manager process-request)))
    (let ((decision (evaluate-policy manager process-request)))
      (is (eq :allow-with-constraints (policy-decision-decision decision)))
      (is (= 3 (policy-decision-constraint decision :timeout)))
      (is (= 1024 (policy-decision-constraint decision :max-output-bytes))))
    (let ((decision (evaluate-policy manager network-request)))
      (is (eq :require-approval (policy-decision-decision decision)))
      (is (policy-decision-approval-required-p decision)))
    (let ((decision (evaluate-policy manager
                                     (make-security-request :action :tool-call
                                                            :resource :echo
                                                            :tool-id :echo
                                                            :risk-level :high))))
      (is (eq :require-approval (policy-decision-decision decision)))
      (is (policy-decision-approval-required-p decision)))
    (is (search "DENY"
                (string-upcase
                 (explain-policy-decision manager (evaluate-policy manager call-request)))))
    (is (null (find-policy manager :missing)))
    (signals invalid-security-policy
      (register-policy manager deny-policy))
    (let ((replacement (m32-policy :deny-echo
                                   (m32-policy-function :echo (m32-deny-decision "replaced")))))
      (register-policy manager replacement :replace t)
      (is (eq replacement (find-policy manager :deny-echo)))
      (is (eq :deny (policy-decision-decision (evaluate-policy manager call-request)))))
    (is (remove-policy manager :deny-echo))
    (is (not (remove-policy manager :deny-echo)))
    (is (policy-decision-allowed-p (evaluate-policy manager call-request)))
    ;; Baseline high-risk tool call requires approval without custom policies.
    (let ((default (default-security-manager))
          (high (make-security-request :action :tool-call :resource :danger
                                       :tool-id :danger :risk-level :high)))
      (let ((decision (evaluate-policy default high)))
        (is (eq :require-approval (policy-decision-decision decision)))
        (is (policy-decision-approval-required-p decision))
        (is (member :risk-baseline (policy-decision-matched-rules decision) :test #'equal))))
    ;; Plist policy results are validated and coerced; malformed results fail.
    (let* ((plist-manager
             (make-security-manager
              :policies (list (m32-policy
                               :plist
                               (lambda (manager request)
                                 (declare (ignore manager request))
                                 (list :decision :allow-with-constraints
                                       :obligations '(:max-bytes 10)))))))
           (decision (evaluate-policy plist-manager process-request)))
      (is (policy-decision-allowed-p decision))
      (is (= 10 (policy-decision-constraint decision :max-bytes))))
    (let* ((bad-manager
             (make-security-manager
              :policies (list (m32-policy
                               :bad
                               (lambda (manager request)
                                 (declare (ignore manager request))
                                 (list :reason "missing decision")))))))
      (signals invalid-policy-decision
        (evaluate-policy bad-manager call-request)))
    ;; Context injection.
    (let ((context (make-context)))
      (is (null (context-security-manager context :create nil)))
      (let ((default (context-security-manager context :create t)))
        (is (typep default '<security-manager>))
        (is (eq default (context-security-manager context))))
      (is (eq manager (install-security-manager context manager)))
      (is (eq manager (context-security-manager context :create nil)))
      (is (eq manager (context-get context +security-manager-context-key+))))
    (signals invalid-security-policy
      (make-security-manager :policies (list 42)))))

(test m32-execution-profiles-requests-results-and-function-backend
  (let* ((default (make-default-execution-profile))
         (trusted (make-trusted-internal-execution-profile))
         (shell (make-restricted-shell-execution-profile))
         (browser (make-browser-sandbox-execution-profile)))
    (is (eq :default (execution-profile-id default)))
    (is (eq :l1 (execution-profile-isolation-level default)))
    (is (execution-profile-allows-operation-p default :anything))
    (is (eq :l0 (execution-profile-isolation-level trusted)))
    (is (execution-profile-allows-operation-p trusted :browser))
    (is (execution-profile-allows-operation-p shell :process))
    (is (not (execution-profile-allows-operation-p shell :browser)))
    (is (execution-profile-allows-operation-p browser :browser))
    (is (not (execution-profile-allows-operation-p browser :process)))
    (is (execution-profile-allows-operation-p nil :anything))
    (is (eq :restricted-shell (getf (execution-profile-data shell) :id)))
    (signals invalid-execution-profile
      (make-execution-profile :id nil))
    (signals invalid-execution-profile
      (make-execution-profile :id :bad :isolation-level :l9))
    (signals invalid-execution-profile
      (make-execution-profile :id :bad :allowed-operations '(1 2)))
    (signals invalid-execution-profile
      (make-execution-profile :id :bad :resource-limits '(:bad))))
  (let* ((decision (m32-allow-decision))
         (request (make-execution-request
                   :operation :echo
                   :backend-id :echo
                   :profile (make-default-execution-profile)
                   :parameters (list :text "hi")
                   :metadata (list :source :test)
                   :security-decision decision)))
    (is (not (null (execution-request-id request))))
    (is (eq :echo (execution-request-operation request)))
    (is (eq :echo (execution-request-backend-id request)))
    (is (eq :echo (getf (execution-request-data request) :operation)))
    (is (eq :allow (getf (getf (execution-request-data request) :security-decision)
                         :decision)))
    (let ((copy (make-execution-request :operation :echo :parameters (list :a 1))))
      (is (not (eq (execution-request-id copy) (execution-request-id request)))))
    (signals invalid-execution-request
      (make-execution-request :operation nil))
    (signals invalid-execution-request
      (make-execution-request :operation :echo :timeout 0))
    (signals invalid-execution-request
      (make-execution-request :operation :echo :parameters '(:odd)))
    (signals invalid-execution-request
      (make-execution-request :operation :echo :metadata '(:odd)))
    (signals invalid-execution-request
      (make-execution-request :operation :echo :profile 42))
    (signals invalid-execution-request
      (make-execution-request :operation :echo :security-decision 42))
    (signals invalid-execution-request
      (make-execution-request :operation :echo :backend-id 42)))
  (let* ((ok (make-execution-result :execution-id :e1 :backend-id :fake
                                    :status :completed :exit-code 0
                                    :stdout "ok" :metadata '(:x 1)))
         (failed-exit (make-execution-result :status :completed :exit-code 2))
         (failed (make-execution-result :status :failed :stderr "bad")))
    (is (execution-result-success-p ok))
    (is (not (execution-result-success-p failed-exit)))
    (is (not (execution-result-success-p failed)))
    (is (string= "ok" (execution-result-stdout ok)))
    (is (eq :completed (getf (execution-result-data ok) :status)))
    (signals invalid-execution-request
      (make-execution-result :status :made-up))
    (signals invalid-execution-request
      (make-execution-result :exit-code "not-an-int"))
    (signals invalid-execution-request
      (make-execution-result :stdout 42))
    (is (equal '(:value 7)
               (list :value
                     (execution-result-value
                      (coerce-execution-result 7 nil :backend-id :x)))))
    (is (string= "out"
                 (execution-result-stdout
                  (coerce-execution-result (list :stdout "out" :exit-code 0) nil
                                           :backend-id :x)))))
  ;; Function backend lifecycle, fail-closed execute, and capabilities.
  (let* ((events '())
         (available-p t)
         (backend
           (make-function-execution-backend
            :id :echo-backend
            :name "Echo backend"
            :operations '(:echo)
            :handler (lambda (backend request)
                       (declare (ignore backend))
                       (list :stdout (format nil "~A"
                                             (getf (execution-request-parameters request)
                                                   :text))
                             :exit-code 0
                             :value :echoed))
            :availability-function (lambda (backend)
                                     (declare (ignore backend))
                                     available-p)
            :health-function (lambda (backend)
                               (declare (ignore backend))
                               (list :custom :ok))
            :initialize-function (lambda (backend) (declare (ignore backend)) (push :init events))
            :start-function (lambda (backend) (declare (ignore backend)) (push :start events))
            :stop-function (lambda (backend) (declare (ignore backend)) (push :stop events))
            :dispose-function (lambda (backend) (declare (ignore backend)) (push :dispose events))
            :cancel-function (lambda (backend execution-id &key reason)
                               (declare (ignore backend))
                               (list :cancelled execution-id reason))
            :status-function (lambda (backend execution-id)
                               (declare (ignore backend))
                               (list :status execution-id))
            :terminate-function (lambda (backend execution-id &key reason)
                                  (declare (ignore backend))
                                  (list :terminated execution-id reason))
            :collect-function (lambda (backend execution-id &key stream)
                                (declare (ignore backend))
                                (list :collected execution-id stream))
            :cleanup-function (lambda (backend execution-id)
                                (declare (ignore backend))
                                (list :cleaned execution-id))))
         (allowed (m32-allow-decision))
         (denied (m32-deny-decision))
         (profile (make-default-execution-profile)))
    (is (eq :stopped (execution-backend-status backend)))
    (is (not (execution-backend-initialized-p backend)))
    (is (backend-supports-operation-p backend :echo))
    (is (not (backend-supports-operation-p backend :other)))
    (is (equal '(:echo) (getf (backend-capability-descriptor backend) :operations)))
    (is (eq :ok (getf (backend-health backend) :custom)))
    (is (backend-available-p backend))
    (is (string= "Echo backend" (execution-backend-name backend)))
    (signals execution-backend-unavailable
      (execute backend (make-execution-request :operation :echo :security-decision allowed)))
    (start-backend backend)
    (is (eq :running (execution-backend-status backend)))
    (is (execution-backend-initialized-p backend))
    (is (equal '(:custom :ok) (list :custom (getf (backend-health backend) :custom))))
    (let ((health (backend-health backend)))
      (is (eq :echo-backend (getf health :backend-id)))
      (is (eq :running (getf health :status)))
      (is (not (null (getf health :available))))
      (is (not (null (getf health :initialized-p)))))
    (signals execution-security-denied
      (execute backend (make-execution-request :operation :echo)))
    (signals execution-security-denied
      (execute backend (make-execution-request :operation :echo
                                               :security-decision denied)))
    (signals execution-profile-denied
      (execute backend
               (make-execution-request
                :operation :echo :security-decision allowed
                :profile (make-execution-profile :id :restricted :allowed-operations '(:other)))))
    (signals unsupported-execution-operation
      (execute backend
               (make-execution-request
                :operation :other :security-decision allowed)))
    (let ((result (execute backend
                           (make-execution-request
                            :operation :echo :security-decision allowed
                            :profile profile
                            :parameters (list :text "hello")))))
      (is (execution-result-success-p result))
      (is (eq :echo-backend (execution-result-backend-id result)))
      (is (eq :echoed (execution-result-value result)))
      (is (string= "hello" (execution-result-stdout result))))
    (is (equal '(:cancelled :exec-1 "stop")
               (cancel-execution backend :exec-1 :reason "stop")))
    (is (equal '(:status :exec-1) (execution-status backend :exec-1)))
    (is (equal '(:terminated :exec-1 "now")
               (terminate-execution backend :exec-1 :reason "now")))
    (is (equal '(:collected :exec-1 :stdout)
               (collect-execution-output backend :exec-1 :stream :stdout)))
    (is (equal '(:cleaned :exec-1) (cleanup-execution backend :exec-1)))
    (setf available-p nil)
    (is (not (backend-available-p backend)))
    (signals execution-backend-unavailable
      (execute backend
               (make-execution-request :operation :echo :security-decision allowed)))
    (setf available-p t)
    (stop-backend backend)
    (is (eq :stopped (execution-backend-status backend)))
    (dispose-backend backend)
    (is (eq :disposed (execution-backend-status backend)))
    (is (member :init events))
    (is (member :start events))
    (is (member :stop events))
    (is (member :dispose events))
    (signals execution-backend-unavailable
      (start-backend backend)))
  ;; Base backend signals unsupported lifecycle operations.
  (let* ((base (make-instance '<execution-backend> :id :base :name "Base"
                              :capabilities '(:operations (:echo))))
         (allowed (m32-allow-decision)))
    (start-backend base)
    (is (eq :running (execution-backend-status base)))
    (signals unsupported-execution-operation
      (execute base (make-execution-request :operation :echo :security-decision allowed)))
    (is (eq :stopped (progn (stop-backend base) (execution-backend-status base))))
    (signals unsupported-execution-operation
      (cancel-execution base :exec-1))
    (signals unsupported-execution-operation
      (cleanup-execution base :exec-1))))

(test m32-execution-service-routing-security-and-health
  (let* ((manager (make-security-manager :name "service-manager"))
         (profile (make-default-execution-profile))
         (service (make-execution-service :name "m32-service"
                                         :default-profile profile
                                         :security-manager manager))
         (echo-backend
           (make-function-execution-backend
            :id :echo
            :name "Echo"
            :operations '(:echo :other)
            :handler (lambda (backend request)
                       (declare (ignore backend))
                       (list :value (list :operation (execution-request-operation request)
                                          :text (getf (execution-request-parameters request)
                                                      :text))))))
         (other-backend
           (make-function-execution-backend
            :id :other
            :name "Other"
            :operations '(:other)
            :handler (lambda (backend request)
                       (declare (ignore backend request))
                       :other-result))))
    (is (eq manager (execution-service-security-manager service)))
    (is (eq profile (execution-service-default-profile service)))
    (is (null (execution-service-find-backend service :echo)))
    (is (eq echo-backend (execution-service-register-backend service echo-backend)))
    (is (eq other-backend (execution-service-register-backend service other-backend)))
    (signals invalid-execution-backend
      (execution-service-register-backend service echo-backend))
    (is (= 2 (length (execution-service-backends service))))
    (is (eq echo-backend (execution-service-find-backend service :echo)))
    (signals invalid-execution-backend
      (make-execution-service :backends (list 42)))
    ;; Service evaluates missing decisions and routes/auto-starts backends.
    (let* ((request (make-execution-request
                     :operation :echo :parameters (list :text "routed")))
           (selected (select-execution-backend service request)))
      (is (eq echo-backend selected))
      (is (eq :stopped (execution-backend-status selected)))
      (let ((result (execute-with-service service request)))
        (is (execution-result-success-p result))
        (is (equal '(:operation :echo :text "routed")
                   (execution-result-value result)))
        (is (eq :running (execution-backend-status selected)))
        (is (execution-backend-initialized-p selected))
        (is (not (null (execution-request-security-decision request))))
        (is (policy-decision-allowed-p
             (execution-request-security-decision request)))))
    ;; Requested backend-id is honored; unknown/unavailable fails closed.
    (let ((result (execute-with-service
                   service
                   (make-execution-request :operation :other
                                           :backend-id :other
                                           :security-decision (m32-allow-decision)))))
      (is (eq :other-result (execution-result-value result)))
      (is (eq :running (execution-backend-status other-backend))))
    (signals execution-backend-unavailable
      (execute-with-service
       service
       (make-execution-request :operation :other
                               :backend-id :missing
                               :security-decision (m32-allow-decision))))
    ;; Security Manager decisions enforced by the service.
    (register-policy manager
                     (m32-policy :deny-echo
                                 (m32-policy-function :echo (m32-deny-decision "service deny"))))
    (handler-case
        (progn
          (execute-with-service service
                                (make-execution-request
                                 :operation :echo
                                 :security-decision (m32-allow-decision)))
          (fail "Expected EXECUTION-SECURITY-DENIED for an explicitly denied existing decision."))
      (execution-security-denied (condition)
        (is (policy-decision-denied-p (execution-security-denied-decision condition)))))
    (handler-case
        (progn
          (execute-with-service service (make-execution-request :operation :echo))
          (fail "Expected EXECUTION-SECURITY-DENIED from service manager policy."))
      (execution-security-denied (condition)
        (is (policy-decision-denied-p (execution-security-denied-decision condition)))
        (is (search "service deny" (execution-security-denied-reason condition)))))
    (remove-policy manager :deny-echo)
    (register-policy manager
                     (m32-policy :require-echo
                                 (m32-policy-function :echo (m32-approval-decision))))
    (handler-case
        (progn
          (execute-with-service service (make-execution-request :operation :echo))
          (fail "Expected EXECUTION-SECURITY-DENIED for require-approval policy in service."))
      (execution-security-denied (condition)
        (is (policy-decision-approval-required-p
             (execution-security-denied-decision condition)))))
    (remove-policy manager :require-echo)
    ;; Profile restriction denies before backend selection.
    (let ((restricted-service
            (make-execution-service
             :name "restricted"
             :default-profile (make-restricted-shell-execution-profile)
             :security-manager manager)))
      (execution-service-register-backend restricted-service
                                          (make-function-execution-backend
                                           :id :echo :operations '(:echo)
                                           :handler (lambda (backend request)
                                                      (declare (ignore backend request))
                                                      :nope)))
      (signals execution-profile-denied
        (execute-with-service
         restricted-service
         (make-execution-request :operation :echo
                                 :security-decision (m32-allow-decision))))
      (close-execution-service restricted-service))
    ;; Health and close lifecycle.
    (let* ((health (execution-service-health service))
           (ids (mapcar (lambda (entry) (getf entry :backend-id))
                        (getf health :backends))))
      (is (string= "m32-service" (getf health :name)))
      (is (= 2 (getf health :backend-count)))
      (is (not (null (getf health :healthy-p))))
      (is (member :echo ids :test #'equal))
      (is (member :other ids :test #'equal)))
    (is (close-execution-service service))
    (is (execution-service-closed-p service))
    (is (eq :disposed (execution-backend-status echo-backend)))
    (signals execution-backend-unavailable
      (execute-with-service service (make-execution-request :operation :echo)))
    (signals execution-backend-unavailable
      (execution-service-register-backend
       service
       (make-function-execution-backend :id :late :operations '(:echo)
                                        :handler (lambda (b r)
                                                   (declare (ignore b r))
                                                   nil))))
    ;; Service default security manager when omitted.
    (let ((default-service (make-execution-service :name "default-manager")))
      (is (typep (execution-service-security-manager default-service) '<security-manager>))
      (close-execution-service default-service))
    ;; Context injection.
    (let ((context (make-context))
          (installed (make-execution-service :name "context-service")))
      (is (null (context-execution-service context)))
      (is (eq installed (install-execution-service context installed)))
      (is (eq installed (context-execution-service context)))
      (is (eq installed (context-get context +execution-service-context-key+)))
      (let ((created (context-execution-service (make-context) :create t)))
        (is (typep created '<execution-service>)))
      (close-execution-service installed)))
  ;; evaluate-execution-security builds decisions from request metadata.
  (let* ((manager (make-security-manager :name "eval-manager"))
         (high (make-execution-request
                :operation :echo
                :metadata (list :security-action :tool-call
                                :security-resource :danger
                                :risk-level :high))))
    (signals execution-security-denied
      (evaluate-execution-security high :security-manager manager))
    (let ((allowed (make-execution-request
                    :operation :echo
                    :metadata (list :security-action :echo
                                    :security-resource :echo))))
      (is (policy-decision-allowed-p
           (evaluate-execution-security allowed :security-manager manager)))
      (is (policy-decision-allowed-p
           (execution-request-security-decision allowed))))))

(test m32-tool-pipeline-and-boundaries-use-security-manager
  (let* ((definition (make-tool-definition
                      :id :secure-echo
                      :description "Echo."
                      :parameters (list (make-tool-parameter :name :text
                                                             :type 'string
                                                             :required-p t))))
         (permission (make-tool-permission :tool-id :secure-echo :risk-level :low))
         (handler-calls 0)
         (last-decision nil)
         (manager
           (make-security-manager
            :name "pipeline-manager"
            :policies
            (list (m32-policy
                   :deny-secure-echo
                   (lambda (manager request)
                     (declare (ignore manager))
                     (when (and (eq (security-request-action request) :tool-call)
                                (eq :secure-echo (security-request-tool-id request)))
                       (m32-deny-decision "pipeline policy deny")))))))
         (executor
           (make-tool-executor
            :handlers (list :secure-echo
                            (lambda (arguments execution-context)
                              (incf handler-calls)
                              (setf last-decision
                                    (tool-execution-context-security-decision
                                     execution-context))
                              (getf arguments :text)))
            :permissions (list permission)
            :security-manager manager))
         (call (make-tool-call :id "c1" :name :secure-echo
                               :arguments (list :text "hi")))
         (execution-context (make-tool-execution-context :definition definition)))
    (handler-case
        (progn
          (execute-tool-call executor call execution-context)
          (fail "Expected SECURITY-POLICY-DENIED."))
      (security-policy-denied (condition)
        (is (eq :secure-echo (tool-permission-denied-tool-id condition)))
        (is (eq :security-policy (tool-permission-denied-operation condition)))
        (is (eq :secure-echo (tool-permission-denied-target condition)))
        (is (search "pipeline policy deny" (tool-permission-denied-reason condition)))
        (is (policy-decision-denied-p (security-policy-denied-decision condition)))))
    (is (= 0 handler-calls))
    (is (null (tool-execution-context-security-decision execution-context)))
    (is (= 1 (getf (tool-executor-metrics executor) :denials)))
    ;; Allow-with-constraints decisions are stored for handlers.
    (remove-policy manager :deny-secure-echo)
    (register-policy manager
                     (m32-policy
                      :constrain-secure-echo
                      (lambda (manager request)
                        (declare (ignore manager))
                        (when (eq (security-request-action request) :tool-call)
                          (make-policy-decision
                           :decision :allow-with-constraints
                           :reason "constrained"
                           :obligations '(:max-bytes 32))))))
    (is (string= "hi" (execute-tool-call executor call execution-context)))
    (is (= 1 handler-calls))
    (is (eq :allow-with-constraints (policy-decision-decision last-decision)))
    (is (= 32 (policy-decision-constraint last-decision :max-bytes)))
    (is (null (tool-execution-context-security-decision execution-context)))
    ;; Require-approval from a policy triggers the approval flow.
    (let ((hook-calls 0))
      (remove-policy manager :constrain-secure-echo)
      (register-policy manager
                       (m32-policy :approve-secure-echo
                                   (m32-policy-function :tool-call
                                                        (m32-approval-decision))))
      (tool-executor-set-approval-hook
       executor
       (lambda (request)
         (incf hook-calls)
         (is (typep request '<approval-request>))
         (is (eq :secure-echo
                 (tool-permission-tool-id (approval-request-permission request))))
         t))
      (is (string= "hi" (execute-tool-call executor call execution-context)))
      (is (= 1 hook-calls)))
    (let ((denied-executor
            (make-tool-executor
             :handlers (list :secure-echo (lambda (arguments execution-context)
                                            (declare (ignore arguments execution-context))
                                            "should-not-run"))
             :permissions (list permission)
             :security-manager manager
             :approval-hook (make-instance '<deny-all-approver>))))
      (signals tool-approval-denied
        (execute-tool-call denied-executor call
                           (make-tool-execution-context :definition definition)))))
  ;; Filesystem and process boundary decisions.
  (security-with-temp-root (root)
    (let* ((read-root (security-make-dir root "read/"))
           (work-root (security-make-dir root "work/"))
           (file (security-write-file (security-file read-root "note.txt") "hello"))
           (permission (make-tool-permission
                        :tool-id :fs
                        :filesystem-read-roots (list read-root)
                        :process-executables (list "/bin/echo")
                        :process-working-directories (list work-root)))
           (deny-fs-manager
             (make-security-manager
              :name "fs-manager"
              :policies (list (m32-policy :deny-read
                                          (m32-policy-function :filesystem-read
                                                               (m32-deny-decision "no reads"))))))
           (fs-context (make-tool-execution-context
                        :permission permission
                        :security-manager deny-fs-manager)))
      (handler-case
          (progn
            (read-tool-file fs-context (namestring file))
            (fail "Expected SECURITY-POLICY-DENIED for filesystem read."))
        (security-policy-denied (condition)
          (is (eq :fs (tool-permission-denied-tool-id condition)))
          (is (eq :filesystem-read (tool-permission-denied-operation condition)))
          (is (string= (namestring file)
                       (namestring (tool-permission-denied-target condition))))
          (is (policy-decision-denied-p (security-policy-denied-decision condition)))))
      (let* ((allow-fs-manager (make-security-manager :name "fs-allow"))
             (allow-context (make-tool-execution-context
                             :permission permission
                             :security-manager allow-fs-manager)))
        (is (string= "hello" (read-tool-file allow-context (namestring file)))))
      (let* ((constraint-manager
               (make-security-manager
                :name "process-manager"
                :policies
                (list (m32-policy
                       :limit-process
                       (m32-policy-function
                        :process-execute
                        (make-policy-decision
                         :decision :allow-with-constraints
                         :reason "bounded process"
                         :obligations '(:timeout 0.25 :max-output-bytes 4)))))))
             (process-context (make-tool-execution-context
                               :permission permission
                               :security-manager constraint-manager))
             (prepared (prepare-tool-process process-context "/bin/echo"
                                             (list "abcdefgh")
                                             :directory work-root
                                             :timeout 5
                                             :max-output-bytes 100)))
        (is (= 1/4 (getf prepared :timeout)))
        (is (= 4 (getf prepared :max-output-bytes)))
        (is (eq :allow-with-constraints
                (policy-decision-decision (getf prepared :security-decision))))
        (let ((result (run-tool-process process-context "/bin/echo"
                                        (list "abcdefgh")
                                        :directory work-root
                                        :timeout 5
                                        :max-output-bytes 100)))
          (is (= 0 (tool-process-result-exit-code result)))
          (is (string= "abcd" (tool-process-result-stdout result)))
          (is (tool-process-result-stdout-truncated-p result)))
        ;; Local process service/backends are used for execution and fail closed.
        (let* ((service (make-local-process-execution-service))
               (backend (execution-service-find-backend service :local-process))
               (service-context (make-tool-execution-context
                                 :permission permission
                                 :security-manager (make-security-manager :name "local")
                                 :execution-service service)))
          (is (typep backend '<function-execution-backend>))
          (is (eq :stopped (execution-backend-status backend)))
          (signals execution-security-denied
            (execute backend
                     (make-execution-request :operation :process
                                             :parameters (list))))
          (let ((result (run-tool-process service-context "/bin/echo"
                                          (list "via-service")
                                          :directory work-root)))
            (is (string= "via-service"
                         (string-right-trim '(#\Newline)
                                            (tool-process-result-stdout result))))
            (is (eq :running (execution-backend-status backend))))
          (close-execution-service service))))))

(test m32-runtime-wires-security-manager-and-execution-service
  (security-with-temp-root (workspace)
    (let* ((manager (make-security-manager
                     :name "runtime-m32-manager"
                     :policies
                     (list (m32-policy :deny-browser
                                       (m32-policy-function :browser
                                                            (m32-deny-decision "browser blocked"))))))
           (browser-adapter
             (make-function-browser-adapter
              :functions (list :open (lambda (arguments)
                                       (declare (ignore arguments))
                                       "browser-session-1"))))
           (context (make-context))
           (profile (list :id "m32"
                          :workspace-root (namestring workspace)
                          :workspace-directory (namestring workspace)
                          :sandbox-mode :workspace-write
                          :approval-policy :ask
                          :allow-network-p t
                          :mcp-servers '()
                          :lsp-servers '()))
           (config (runtime-config-from-profile-plist
                    profile :base-directory workspace :id "m32"))
           (runtime (make-runtime
                     :context context
                     :config config
                     :start-managers nil
                     :security-manager manager
                     :browser-adapter browser-adapter
                     :approval-hook (make-instance '<allow-all-approver>))))
      (unwind-protect
           (let* ((service (runtime-execution-service runtime))
                  (execution (runtime-execution runtime))
                  (executor (runtime-tool-executor runtime)))
             (is (typep runtime '<runtime>))
             (is (eq manager (runtime-security-manager runtime)))
             (is (typep service '<execution-service>))
             (is (eq manager (execution-service-security-manager service)))
             (is (eq manager (context-security-manager context :create nil)))
             (is (eq service (context-execution-service context)))
             (is (eq manager (tool-executor-security-manager executor)))
             (is (eq service (tool-executor-execution-service executor)))
             (is (eq manager (advanced-execution-security-manager execution)))
             (is (eq service (advanced-execution-execution-service execution)))
             (let* ((health (advanced-execution-execution-health execution))
                    (ids (mapcar (lambda (entry) (getf entry :backend-id))
                                 (getf health :backends))))
               (dolist (id '(:terminal :browser :computer :worktree :local-process))
                 (is (member id ids :test #'equal))))
             (let* ((diagnostics (runtime-diagnostics runtime))
                    (effective (runtime-effective-config runtime)))
               (is (string= "runtime-m32-manager"
                            (getf (getf diagnostics :security) :name)))
               (is (eq :deny-browser
                       (first (getf (getf diagnostics :security) :policies))))
               (is (not (null (getf diagnostics :execution-service))))
               (is (not (null (getf effective :execution-service)))))
             ;; Runtime-installed security manager blocks browser resource actions.
             (let* ((registry (runtime-tool-registry runtime))
                    (definition (tool-registry-find registry :browser))
                    (tool-context (make-tool-execution-context
                                   :definition definition
                                   :context context))
                    (call (make-tool-call
                           :id "browser-deny"
                           :name :browser
                           :arguments (list :action "open"
                                            :url "https://example.com"))))
               (handler-case
                   (progn
                     (execute-tool-call executor call tool-context)
                     (fail "Expected SECURITY-POLICY-DENIED for browser resource action."))
                 (security-policy-denied (condition)
                   (is (eq :browser (tool-permission-denied-operation condition)))
                   (is (policy-decision-denied-p
                        (security-policy-denied-decision condition))))))
             ;; Direct execution facade also evaluates the shared manager.
             (handler-case
                 (progn
                   (advanced-execution-browser-action
                    execution :open :url "https://example.com")
                   (fail "Expected SECURITY-POLICY-DENIED from routed browser facade."))
               (security-policy-denied (condition)
                 (is (eq :browser (tool-permission-denied-operation condition)))))
             ;; Close stops backends and marks the unified service closed.
             (runtime-close runtime)
             (is (runtime-closed-p runtime))
             (is (execution-service-closed-p service)))
        (when (and runtime (not (runtime-closed-p runtime)))
          (runtime-close runtime)))))
  ;; A default runtime routes a permitted browser action through the backend.
  (security-with-temp-root (workspace)
    (let* ((browser-adapter
             (make-function-browser-adapter
              :functions (list :open (lambda (arguments)
                                       (declare (ignore arguments))
                                       "browser-session-2"))))
           (context (make-context))
           (profile (list :id "m32-ok"
                          :workspace-root (namestring workspace)
                          :workspace-directory (namestring workspace)
                          :sandbox-mode :workspace-write
                          :approval-policy :ask
                          :allow-network-p t
                          :mcp-servers '()
                          :lsp-servers '()))
           (config (runtime-config-from-profile-plist
                    profile :base-directory workspace :id "m32-ok"))
           (runtime (make-runtime
                     :context context
                     :config config
                     :start-managers nil
                     :browser-adapter browser-adapter
                     :approval-hook (make-instance '<allow-all-approver>))))
      (unwind-protect
           (let* ((executor (runtime-tool-executor runtime))
                  (service (runtime-execution-service runtime))
                  (definition (tool-registry-find (runtime-tool-registry runtime) :browser))
                  (tool-context (make-tool-execution-context
                                 :definition definition
                                 :context context))
                  (call (make-tool-call
                         :id "browser-ok"
                         :name :browser
                         :arguments (list :action "open"
                                          :url "https://example.com"))))
             (let ((output (execute-tool-call executor call tool-context)))
               (is (search "browser-session-2" output))
               (let ((backend (execution-service-find-backend service :browser)))
                 (is (eq :running (execution-backend-status backend)))
                 (is (execution-backend-initialized-p backend)))))
        (when (and runtime (not (runtime-closed-p runtime)))
          (runtime-close runtime))))))
