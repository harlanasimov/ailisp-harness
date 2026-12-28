(in-package #:ailh-tests)

(in-suite :ailh-m45a)

(defun m45a-echo-backend (&key (id :echo) (level :l2) (operation :echo)
                               handler cancel-function terminate-function
                               cleanup-function)
  (make-function-execution-backend
   :id id
   :name (format nil "M45A backend ~A" id)
   :operations (list operation)
   :capabilities (list :operations (list operation)
                       :isolation-level level)
   :handler (or handler
                (lambda (backend request)
                  (declare (ignore backend))
                  (make-execution-result
                   :value (list :operation (execution-request-operation request)
                                :data (ailh-execution-core:execution-request-input request))
                   :stdout "m45a-stdout"
                   :stderr "m45a-stderr"
                   :status :completed)))
   :cancel-function cancel-function
   :terminate-function terminate-function
   :cleanup-function cleanup-function))

(test m45a-backend-registry-is-separate-and-exposes-health
  (let* ((first (m45a-echo-backend :id :first :operation :one))
         (second (m45a-echo-backend :id :second :operation :two))
         (registry (ailh-execution-core:make-execution-backend-registry))
         (service (make-execution-service :name "registry-service"
                                          :backend-registry registry
                                          :security-manager (make-security-manager)
                                          :default-profile (make-execution-profile
                                                            :id :registry-profile
                                                            :isolation-level :l2))))
    (is (typep registry 'ailh-execution-core:execution-backend-registry))
    (is (eq first (ailh-execution-core:execution-backend-registry-register
                   registry first)))
    (is (eq first (ailh-execution-core:execution-backend-registry-find
                   registry :first)))
    (signals invalid-execution-backend
      (ailh-execution-core:execution-backend-registry-register registry first))
    (is (eq second (ailh-execution-core:execution-backend-registry-register
                    registry second :replace t)))
    (is (= 2 (length (ailh-execution-core:execution-backend-registry-backends
                      registry))))
    (let ((health (ailh-execution-core:execution-backend-registry-health
                   registry)))
      (is (= 2 (getf health :backend-count)))
      (is (getf health :healthy-p)))
    (is (eq registry (ailh-execution-core:execution-service-backend-registry service)))
    (is (eq first (execution-service-find-backend service :first)))
    (let ((health (execution-service-health service)))
      (is (not (null (getf health :backend-registry))))
      (is (= 0 (getf health :session-count)))
      (is (= 0 (getf health :active-executions))))
    (is (ailh-execution-core:execution-backend-registry-unregister
         registry :first))
    (is (null (execution-service-find-backend service :first)))
    (close-execution-service service)))

(test m45a-request-result-target-fields-and-session-state-machine
  (let* ((principal (make-security-principal :id :agent-m45a :kind :agent))
         (profile (make-execution-profile :id :m45a-profile
                                          :isolation-level :l2
                                          :allowed-operations :all))
         (request (make-execution-request
                   :id "m45a-request-id"
                   :operation :echo
                   :principal principal
                   :agent-id :agent-m45a
                   :task-id :task-m45a
                   :run-id :run-m45a
                   :profile profile
                   :input '(:payload "hello")
                   :deadline 30
                   :idempotency-key "m45a-idem"
                   :metadata '(:source :m45a))))
    (is (eq principal (ailh-execution-core:execution-request-principal request)))
    (is (eq :agent-m45a (ailh-execution-core:execution-request-agent-id request)))
    (is (eq :task-m45a (ailh-execution-core:execution-request-task-id request)))
    (is (eq :run-m45a (ailh-execution-core:execution-request-run-id request)))
    (is (eq :m45a-profile (ailh-execution-core:execution-request-profile-id request)))
    (is (equal '(:payload "hello")
               (ailh-execution-core:execution-request-input request)))
    (is (equal '(:payload "hello")
               (execution-request-parameters request)))
    (is (= 30 (ailh-execution-core:execution-request-deadline request)))
    (is (equal "m45a-idem"
               (ailh-execution-core:execution-request-idempotency-key request)))
    (let ((from-parameters (make-execution-request
                            :operation :echo :parameters '(:text "legacy"))))
      (is (equal '(:text "legacy")
                 (ailh-execution-core:execution-request-input from-parameters))))
    (let ((result (make-execution-result
                   :execution-id "m45a-request-id"
                   :status :failed
                   :exit-code 7
                   :stdout-reference :stdout-ref
                   :stderr-reference :stderr-ref
                   :artifact-references '(:artifact-a)
                   :error-code :execution-timeout
                   :error-message "timed out"
                   :started-at 1
                   :ended-at 2
                   :resource-usage '(:wall-clock-time 1))))
      (is (eq :stdout-ref
              (ailh-execution-core:execution-result-stdout-reference result)))
      (is (eq :stderr-ref
              (ailh-execution-core:execution-result-stderr-reference result)))
      (is (equal '(:artifact-a)
                 (ailh-execution-core:execution-result-artifact-references
                  result)))
      (is (eq :execution-timeout
              (ailh-execution-core:execution-result-error-code result)))
      (is (string= "timed out"
                   (ailh-execution-core:execution-result-error-message result)))
      (is (= 2 (ailh-execution-core:execution-result-ended-at result)))))
  (let* ((session (ailh-execution-core:make-execution-session
                   :id :m45a-session :request-id "req" :backend-id :echo))
         (sequence '(:created :validating :authorized :queued :starting
                     :running :finalizing :completed)))
    (is (ailh-execution-core:execution-state-transition-allowed-p
         :created :validating))
    (is (not (ailh-execution-core:execution-state-transition-allowed-p
              :created :running)))
    (dolist (state (cdr sequence))
      (ailh-execution-core:transition-execution-state
       session state :reason "test"))
    (is (eq :completed (ailh-execution-core:execution-session-state session)))
    (is (ailh-execution-core:execution-session-terminal-p session))
    (is (= (length sequence)
           (length (getf (ailh-execution-core:execution-session-data session)
                         :transitions))))
    (signals ailh-execution-core:invalid-execution-state-transition
      (ailh-execution-core:transition-execution-state session :running))
    (let ((indeterminate (ailh-execution-core:make-execution-session
                          :id :m45a-indeterminate :state :indeterminate)))
      (is (ailh-execution-core:execution-session-terminal-p indeterminate))
      (signals ailh-execution-core:invalid-execution-state-transition
        (ailh-execution-core:transition-execution-state
         indeterminate :failed)))))

(test m45a-service-lifecycle-isolation-events-idempotency-and-cleanup
  (let* ((manager (make-security-manager :name "m45a-manager"))
         (profile (make-execution-profile :id :m45a-profile
                                          :isolation-level :l3
                                          :allowed-operations :all))
         (bus (make-event-bus))
         (events '())
         (captured-session nil)
         (cleanup-ids '())
         (handler-calls 0)
         (backend (m45a-echo-backend
                   :id :echo :level :l3 :operation :echo
                   :handler (lambda (backend request)
                              (declare (ignore backend))
                              (incf handler-calls)
                              (setf captured-session
                                    (ailh-execution-core:execution-request-isolation-session
                                     request))
                              (make-execution-result
                               :value (list :input
                                            (ailh-execution-core:execution-request-input
                                             request))
                               :stdout "m45a-out"
                               :stderr "m45a-err"
                               :resource-usage '(:output-bytes 8)
                               :status :completed))
                   :cleanup-function (lambda (backend execution-id)
                                       (declare (ignore backend))
                                       (push execution-id cleanup-ids)
                                       t))))
    (dolist (type (append ailh-execution-core:+execution-event-types+
                          '(:isolation/prepared)))
      (event-bus-register
       bus type
       (lambda (context)
         (push (runtime-event-type (event-context-event context)) events))))
    (let ((service (make-execution-service
                    :name "m45a-service"
                    :security-manager manager
                    :default-profile profile
                    :event-bus bus)))
      (unwind-protect
           (progn
             (is (eq profile (ailh-execution-core:execution-service-find-profile
                              service :m45a-profile)))
             (execution-service-register-backend service backend)
             (let* ((request (make-execution-request
                              :id "m45a-lifecycle"
                              :operation :echo
                              :backend-id :echo
                              :profile-id :m45a-profile
                              :input '(:hello "world")
                              :idempotency-key "m45a-lifecycle-key"))
                    (result (ailh-execution-core:execution-service-submit
                             service request)))
               (is (= 1 handler-calls))
               (is (eq :completed (execution-result-status result)))
               (is (equal '(:input (:hello "world"))
                          (execution-result-value result)))
               (is (string= "m45a-out" (execution-result-stdout result)))
               (is (string= "m45a-err" (ailh-execution-core:execution-result-stderr result)))
               (is (not (null captured-session)))
               (is (typep captured-session 'ailh-execution-core:isolation-session))
               (is (ailh-execution-core:isolation-session-released-p
                    captured-session))
               (let ((metadata (execution-result-metadata result))
                     (session (ailh-execution-core:execution-service-session
                               service "m45a-lifecycle")))
                 (is (eq :completed (ailh-execution-core:execution-session-state session)))
                 (is (equal "m45a-lifecycle"
                            (ailh-execution-core:execution-session-id session)))
                 (is (not (null (getf metadata :execution-session-id))))
                 (is (not (null
                           (getf metadata
                                 :execution-isolation-session-id))))
                 (is (eq :m45a-profile (getf metadata :execution-profile-id)))
                 (is (equal "m45a-lifecycle-key"
                            (getf metadata :idempotency-key))))
               (is (eq :completed (ailh-execution-core:execution-service-status
                                   service "m45a-lifecycle")))
               (is (member "m45a-lifecycle" cleanup-ids :test #'equal))
               (is (member :execution/requested events :test #'eq))
               (is (member :execution/authorized events :test #'eq))
               (is (member :isolation/prepared events :test #'eq))
               (is (member :execution/started events :test #'eq))
               (is (member :execution/completed events :test #'eq)))
             ;; Idempotency key returns the cached result without re-execution.
             (let ((result (ailh-execution-core:execution-service-submit
                            service
                            (make-execution-request
                             :id "m45a-lifecycle-2"
                             :operation :echo
                             :backend-id :echo
                             :profile-id :m45a-profile
                             :input '(:hello "world")
                             :idempotency-key "m45a-lifecycle-key"))))
               (is (= 1 handler-calls))
               (is (eq :completed (execution-result-status result))))
             (is (eq :not-found
                     (ailh-execution-core:execution-service-status
                      service :missing-execution))))
        (close-execution-service service)))))

(test m45a-fail-closed-selection-isolation-profile-and-provider
  (let* ((manager (make-security-manager))
         (profile (make-execution-profile :id :m45a-l3
                                          :isolation-level :l3
                                          :allowed-operations :all))
         (handler-calls 0)
         (backend (m45a-echo-backend
                   :id :echo :level :l2 :operation :echo
                   :handler (lambda (backend request)
                              (declare (ignore backend request))
                              (incf handler-calls)
                              :should-not-run))))
    ;; Requested missing backend, unsupported operation, isolation downgrade.
    (let ((service (make-execution-service
                    :name "selection-service"
                    :security-manager manager
                    :default-profile profile)))
      (unwind-protect
           (progn
             (execution-service-register-backend service backend)
             (signals execution-backend-unavailable
               (ailh-execution-core:execution-service-submit
                service
                (make-execution-request :operation :echo
                                        :backend-id :missing)))
             (signals unsupported-execution-operation
               (ailh-execution-core:execution-service-submit
                service
                (make-execution-request :operation :other
                                        :backend-id :echo)))
             (signals ailh-execution-core:execution-isolation-unsupported
               (ailh-execution-core:execution-service-submit
                service
                (make-execution-request :operation :echo
                                        :backend-id :echo)))
             (is (= 0 handler-calls)))
        (close-execution-service service)))
    ;; No candidate backend for an operation fails closed without selecting.
    (let ((service (make-execution-service
                    :name "no-candidate-service"
                    :security-manager manager
                    :default-profile (make-execution-profile
                                      :id :no-candidate
                                      :isolation-level :l2
                                      :allowed-operations :all))))
      (unwind-protect
           (progn
             (execution-service-register-backend
              service
              (m45a-echo-backend :id :only-echo :level :l2 :operation :echo))
             (signals execution-backend-unavailable
               (ailh-execution-core:execution-service-submit
                service
                (make-execution-request :operation :unserved))))
        (close-execution-service service)))
    ;; Security manager policy denial fails closed before dispatch.
    (let* ((deny-manager (make-security-manager :name "m45a-deny-manager"))
           (calls 0)
           (service (make-execution-service
                     :name "denied-service"
                     :security-manager deny-manager
                     :default-profile (make-execution-profile
                                       :id :denied-profile
                                       :isolation-level :l2
                                       :allowed-operations :all))))
      (register-policy
       deny-manager
       (make-security-policy
        :id :m45a-deny-echo
        :name "M45A deny echo"
        :function (lambda (manager request)
                    (declare (ignore manager))
                    (when (eq :echo (security-request-action request))
                      (make-policy-decision
                       :decision :deny
                       :reason "m45a policy denied")))))
      (unwind-protect
           (progn
             (execution-service-register-backend
              service
              (m45a-echo-backend
               :id :echo :level :l2 :operation :echo
               :handler (lambda (backend request)
                          (declare (ignore backend request))
                          (incf calls)
                          :never)))
             (handler-case
                 (progn
                   (ailh-execution-core:execution-service-submit
                    service
                    (make-execution-request :operation :echo
                                            :backend-id :echo))
                   (fail "Expected EXECUTION-SECURITY-DENIED."))
               (execution-security-denied (condition)
                 (is (search "m45a policy denied"
                             (execution-security-denied-reason condition)))))
             (is (= 0 calls)))
        (close-execution-service service)))
    ;; Unknown profile and profile operation restriction fail closed.
    (let ((service (make-execution-service
                    :name "profile-service"
                    :security-manager manager
                    :default-profile (make-execution-profile
                                      :id :echo-only
                                      :isolation-level :l2
                                      :allowed-operations '(:echo)))))
      (unwind-protect
           (progn
             (execution-service-register-backend
              service
              (m45a-echo-backend :id :echo :level :l2 :operation :echo))
             (signals execution-profile-denied
               (ailh-execution-core:execution-service-submit
                service
                (make-execution-request :operation :echo
                                        :profile-id :unknown-profile)))
             (signals execution-profile-denied
               (ailh-execution-core:execution-service-submit
                service
                (make-execution-request :operation :other
                                        :backend-id :echo))))
        (close-execution-service service)))
    ;; Explicit isolation provider that cannot verify fails closed.
    (let* ((calls 0)
           (provider (ailh-execution-core:make-local-isolation-provider
                      :id :unverified-provider :levels '(:l3)
                      :verified-p nil))
           (service (make-execution-service
                     :name "provider-service"
                     :security-manager manager
                     :default-profile profile
                     :isolation-provider provider))
           (backend (m45a-echo-backend
                     :id :l3-backend :level :l3 :operation :echo
                     :handler (lambda (backend request)
                                (declare (ignore backend request))
                                (incf calls)
                                :never))))
      (unwind-protect
           (progn
             (execution-service-register-backend service backend)
             (signals ailh-execution-core:execution-isolation-unverified
               (ailh-execution-core:execution-service-submit
                service
                (make-execution-request :operation :echo
                                        :backend-id :l3-backend)))
             (is (= 0 calls)))
        (close-execution-service service)))))

(test m45a-isolation-provider-contract-prepare-enforce-verify-release
  (let* ((profile (ailh-execution-core:make-isolation-profile
                   :profile-id :isolation-test :level :l2
                   :trust-level :restricted))
         (provider (ailh-execution-core:make-local-isolation-provider
                    :id :test-isolation-provider :levels '(:l0 :l1 :l2))))
    (is (eq :test-isolation-provider
            (ailh-execution-core:isolation-provider-id provider)))
    (let ((capabilities
            (ailh-execution-core:isolation-provider-capabilities provider)))
      (is (member :l2 (getf capabilities :levels) :test #'eq)))
    (is (eq t (ailh-execution-core:isolation-provider-check-profile
               provider profile)))
    (signals ailh-execution-core:execution-isolation-unsupported
      (ailh-execution-core:isolation-provider-check-profile
       provider (ailh-execution-core:make-isolation-profile
                 :profile-id :too-strong :level :l4)))
    (let* ((session (ailh-execution-core:isolation-provider-prepare
                     provider nil profile)))
      (is (typep session 'ailh-execution-core:isolation-session))
      (is (eq :created (ailh-execution-core:isolation-session-state session)))
      (is (eq :l2 (ailh-execution-core:isolation-session-level session)))
      (is (eq session (ailh-execution-core:isolation-provider-enforce
                       provider session)))
      (is (eq :enforced (ailh-execution-core:isolation-session-state session)))
      (is (ailh-execution-core:isolation-provider-verify provider session))
      (is (eq :verified (ailh-execution-core:isolation-session-state session)))
      (is (eq session (ailh-execution-core:isolation-provider-release
                       provider session)))
      (is (ailh-execution-core:isolation-session-released-p session)))
    (let ((health (ailh-execution-core:isolation-provider-health provider)))
      (is (getf health :healthy-p)))))

(test m45a-execution-submit-effect-lifecycle-and-fail-closed-paths
  (let* ((manager (make-security-manager :name "m45a-effect-manager"))
         (profile (make-execution-profile :id :effect-profile
                                          :isolation-level :l2
                                          :allowed-operations :all))
         (calls 0)
         (backend (m45a-echo-backend
                   :id :effect-backend :level :l2 :operation :echo
                   :handler (lambda (backend request)
                              (declare (ignore backend))
                              (incf calls)
                              (make-execution-result
                               :value (execution-request-id request)
                               :status :completed))))
         (service (make-execution-service
                   :name "effect-service"
                   :security-manager manager
                   :default-profile profile))
         (context (make-context))
         (pipeline (make-effect-pipeline)))
    (unwind-protect
         (progn
           (execution-service-register-backend service backend)
           (ailh-execution-core:install-execution-submit-effect-handler
            pipeline service :owner :m45a-test)
           (is (eq :execution/submit
                   (effect-handler-type
                    (effect-pipeline-handler pipeline :execution/submit))))
           (let ((request (make-execution-request
                           :id "m45a-effect-success"
                           :operation :echo
                           :backend-id :effect-backend)))
             (let ((result (ailh-execution-core:submit-execution-effect
                            pipeline request :context context)))
               (is (typep result 'ailh-execution-core:execution-result))
               (is (string= "m45a-effect-success"
                            (execution-result-value result))))
             (is (= 1 calls)))
           ;; No-handler Effect fails closed before a backend is selected.
           (let ((empty-pipeline (make-effect-pipeline)))
             (signals execution-backend-unavailable
               (ailh-execution-core:submit-execution-effect
                empty-pipeline
                (make-execution-request
                 :id "m45a-no-handler"
                 :operation :echo
                 :backend-id :effect-backend)
                :context context))
             (is (= 1 calls)))
           ;; Pre-cancelled Effect token propagates cancellation fail-closed.
           (let ((token (make-cancellation-token)))
             (cancel-cancellation-token token "m45a cancelled")
             (signals ailh-execution-core:execution-cancelled
               (ailh-execution-core:submit-execution-effect
                pipeline
                (make-execution-request
                 :id "m45a-effect-cancel"
                 :operation :echo
                 :backend-id :effect-backend)
                :context context
                :cancellation-token token))
             (is (= 1 calls)))
           ;; Expired Effect deadline fails closed as an execution timeout.
           (let ((deadline (make-platform-deadline 0.001)))
             (platform-sleep 0.02)
             (signals ailh-execution-core:execution-timeout
               (ailh-execution-core:submit-execution-effect
                pipeline
                (make-execution-request
                 :id "m45a-effect-deadline"
                 :operation :echo
                 :backend-id :effect-backend)
                :context context
                :deadline deadline))
             (is (= 1 calls))))
      (ailh-execution-core:close-execution-service service)))
  ;; Effect pipeline policy denial maps to execution security denial.
  (let* ((manager (make-security-manager))
         (profile (make-execution-profile :id :effect-deny-profile
                                          :isolation-level :l2
                                          :allowed-operations :all))
         (calls 0)
         (backend (m45a-echo-backend
                   :id :denied-backend :level :l2 :operation :echo
                   :handler (lambda (backend request)
                              (declare (ignore backend request))
                              (incf calls)
                              :never)))
         (service (make-execution-service
                   :name "denied-effect-service"
                   :security-manager manager
                   :default-profile profile))
         (pipeline (make-effect-pipeline
                    :policy-checker (lambda (effect context)
                                      (declare (ignore effect context))
                                      (values nil "m45a-effect-policy-denied"))))
         (context (make-context)))
    (unwind-protect
         (progn
           (execution-service-register-backend service backend)
           (ailh-execution-core:install-execution-submit-effect-handler
            pipeline service :owner :m45a-test)
           (signals execution-security-denied
             (ailh-execution-core:submit-execution-effect
              pipeline
              (make-execution-request
               :id "m45a-effect-denied"
               :operation :echo
               :backend-id :denied-backend)
              :context context))
           (is (= 0 calls))
           (is (eq :denied
                   (getf (car (last (effect-pipeline-audit-records pipeline)))
                         :status))))
      (ailh-execution-core:close-execution-service service))))

(test m45a-service-cancel-terminate-timeout-and-resource-limits
  (let* ((manager (make-security-manager :name "m45a-lifecycle-manager"))
         (profile (make-execution-profile :id :m45a-run-profile
                                          :isolation-level :l2
                                          :allowed-operations :all))
         (cancel-ids '())
         (terminate-ids '())
         (cleanup-ids '())
         (backend nil)
         (service nil))
    (setf backend
          (m45a-echo-backend
           :id :controlled :level :l2 :operation :echo
           :cancel-function (lambda (backend execution-id &key reason)
                              (declare (ignore backend reason))
                              (push execution-id cancel-ids)
                              t)
           :terminate-function (lambda (backend execution-id &key reason)
                                 (declare (ignore backend reason))
                                 (push execution-id terminate-ids)
                                 t)
           :cleanup-function (lambda (backend execution-id)
                               (declare (ignore backend))
                               (push execution-id cleanup-ids)
                               t)
           :handler (lambda (backend request)
                      (declare (ignore backend))
                      (ailh-execution-core:execution-service-cancel
                       service (execution-request-id request)
                       :reason "handler requested cancellation")
                      (make-execution-result
                       :value :cancelled-late :status :completed))))
    (setf service (make-execution-service
                   :name "controlled-service"
                   :security-manager manager
                   :default-profile profile))
    (unwind-protect
         (progn
           (execution-service-register-backend service backend)
           (let ((result (ailh-execution-core:execution-service-submit
                          service
                          (make-execution-request
                           :id "m45a-cancel"
                           :operation :echo
                           :backend-id :controlled))))
             (is (eq :cancelled (execution-result-status result)))
             (is (eq :execution-cancelled
                     (ailh-execution-core:execution-result-error-code result)))
             (is (equal '("m45a-cancel") cancel-ids))
             (is (member "m45a-cancel" cleanup-ids :test #'equal))
             (is (eq :cancelled
                     (ailh-execution-core:execution-session-state
                      (ailh-execution-core:execution-service-session
                       service "m45a-cancel")))))
           (signals ailh-execution-core:unknown-execution
             (ailh-execution-core:execution-service-cancel
              service :no-such-execution))
           (signals ailh-execution-core:unknown-execution
             (ailh-execution-core:execution-service-terminate
              service :no-such-execution))
           (signals ailh-execution-core:unknown-execution
             (ailh-execution-core:execution-service-cleanup
              service :no-such-execution)))
      (close-execution-service service)))
  ;; Service deadline enforcement returns a timed-out result and session state.
  (let* ((manager (make-security-manager))
         (profile (make-execution-profile :id :m45a-timeout-profile
                                          :isolation-level :l2
                                          :allowed-operations :all))
         (service (make-execution-service
                   :name "timeout-service"
                   :security-manager manager
                   :default-profile profile)))
    (unwind-protect
         (progn
           (execution-service-register-backend
            service
            (m45a-echo-backend
             :id :slow :level :l2 :operation :echo
             :handler (lambda (backend request)
                        (declare (ignore backend request))
                        (platform-sleep 0.2)
                        :too-late)))
           (let ((result (ailh-execution-core:execution-service-submit
                          service
                          (make-execution-request
                           :id "m45a-timeout"
                           :operation :echo
                           :backend-id :slow
                           :timeout 0.03))))
             (is (eq :timed-out (execution-result-status result)))
             (is (eq :execution-timeout
                     (ailh-execution-core:execution-result-error-code result)))
             (is (eq :timed-out
                     (ailh-execution-core:execution-session-state
                      (ailh-execution-core:execution-service-session
                       service "m45a-timeout"))))))
      (close-execution-service service))))

(test m45a-adapters-detach-from-tools-and-use-execution-context-boundary
  (let* ((root (asdf:system-source-directory "ailh"))
         (adapters-deps (asdf:system-depends-on
                         (asdf:find-system "ailh-execution-adapters")))
         (offenders '()))
    (is (not (member "ailh-tools" adapters-deps :test #'string=)))
    (dolist (file (uiop:directory-files
                   (merge-pathnames "src/execution/adapters/" root)
                   "*.lisp"))
      (let ((source (uiop:read-file-string file)))
        (when (or (search "ailh-tools" source)
                  (search "authorize-tool-operation" source)
                  (search "tool-execution-context" source)
                  (search "tool-process-result" source))
          (push (file-namestring file) offenders))))
    (is (null offenders)
        "adapter sources must not import tools or evaluate tool authorization: ~{~A~^, ~}"
        offenders))
  ;; Adapter local-process backend executes prepared work behind the service boundary.
  (let* ((manager (make-security-manager :name "m45a-local-process-manager"))
         (profile (make-execution-profile :id :m45a-process-profile
                                          :isolation-level :l2
                                          :allowed-operations '(:process)))
         (service (make-execution-service
                   :name "m45a-local-process-service"
                   :security-manager manager
                   :default-profile profile))
         (echo (or (probe-file "/bin/echo")
                   (probe-file "/usr/bin/echo")))
         (result nil))
    (unwind-protect
         (progn
           (is (not (null echo)))
           (execution-service-register-backend
            service
            (ailh-execution-adapters:make-local-process-execution-backend))
           (setf result
                 (ailh-execution-core:execution-service-submit
                  service
                  (make-execution-request
                   :id "m45a-local-process"
                   :operation :process
                   :backend-id :local-process
                   :parameters
                   (list :prepared
                         (list :program (namestring echo)
                               :arguments '("m45a-process-ok")
                               :directory nil
                               :environment nil
                               :timeout 5
                               :max-output-bytes 1024)))))
           (is (eq :completed (execution-result-status result)))
           (is (search "m45a-process-ok" (execution-result-stdout result)))
           (is (= 0 (execution-result-exit-code result)))
           (is (typep (execution-result-value result)
                      'ailh-execution-core:execution-process-result))
           (is (search "m45a-process-ok"
                       (ailh-execution-core:execution-process-result-stdout
                        (execution-result-value result)))))
      (close-execution-service service))))

(test m45a-plugin-and-contract-catalog-advertise-registry-and-events
  (is (ailh-boot:protected-service-p :execution-backend-registry))
  (let ((events (ailh-event-catalog:event-catalog-types
                 (ailh-event-catalog:current-event-catalog))))
    (dolist (type ailh-execution-core:+execution-event-types+)
      (is (member type events :test #'eq)))
    (dolist (type ailh-execution-core:+isolation-event-types+)
      (is (member type events :test #'eq))))
  (let ((manifest (find :core/execution-service
                        (ailh-boot:builtin-core-plugin-manifests)
                        :key (lambda (entry) (getf entry :id)))))
    (is (not (null manifest)))
    (is (member :execution-backend-registry
                (mapcar (lambda (entry) (getf entry :id))
                        (getf (getf manifest :provides) :services))
                :test #'eq))))
