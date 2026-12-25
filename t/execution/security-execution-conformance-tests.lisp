(in-package #:ailh-tests)

(in-suite :ailh-security-execution-conformance)

(defclass r305-fake-sandbox-backend (sandbox-backend)
  ())

(defmethod sandbox-backend-name ((backend r305-fake-sandbox-backend))
  (declare (ignore backend))
  :r305-fake)

(defmethod sandbox-backend-available-p ((backend r305-fake-sandbox-backend))
  (declare (ignore backend))
  t)

(defmethod sandbox-backend-enforcement ((backend r305-fake-sandbox-backend))
  (declare (ignore backend))
  (list :level :partial :mechanism :r305-fake :available-p t))

(defun r305-echo-definition (&key (id :r305-echo) timeout
                                  (side-effect-p nil))
  (make-tool-definition
   :id id
   :description "R3-05 conformance echo."
   :parameters (list (make-tool-parameter :name :text :type 'string
                                          :required-p t))
   :timeout timeout
   :side-effect-p side-effect-p))

(defun r305-manager-with-policy (policy-id function &key (name "r305-manager"))
  (make-security-manager
   :name name
   :policies (list (make-security-policy :id policy-id :function function))))

(test r305-tool-pipeline-allowed-denied-and-uncertain-policies
  ;; Allowed-with-constraints executes exactly once and binds the final decision.
  (let* ((definition (r305-echo-definition :id :r305-allowed :timeout 1.0))
         (handler-calls 0)
         (seen-decision nil)
         (seen-timeout nil)
         (manager
           (r305-manager-with-policy
            :r305-constrain
            (lambda (manager request)
              (declare (ignore manager request))
              (make-policy-decision
               :decision :allow-with-constraints
               :reason "r305 constrained allow"
               :obligations '(:timeout 0.25)))))
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :r305-allowed
                  (lambda (arguments execution-context)
                    (incf handler-calls)
                    (setf seen-decision
                          (tool-execution-context-security-decision
                           execution-context)
                          seen-timeout
                          (tool-execution-context-timeout execution-context))
                    (getf arguments :text)))
            :security-manager manager)))
    (is (string= "allowed"
                 (execute-tool-call
                  executor
                  (make-tool-call :id "r305-allowed-1" :name :r305-allowed
                                  :arguments '(:text "allowed"))
                  (make-tool-execution-context :definition definition))))
    (is (= 1 handler-calls))
    (is (eq :allow-with-constraints
            (policy-decision-decision seen-decision)))
    (is (= 0.25 seen-timeout))
    (is (= 1 (getf (tool-executor-metrics executor) :successes))))
  ;; Denied policy fails closed before approval and handler invocation.
  (let* ((definition (r305-echo-definition :id :r305-denied))
         (handler-calls 0)
         (approval-calls 0)
         (manager
           (r305-manager-with-policy
            :r305-deny
            (lambda (manager request)
              (declare (ignore manager request))
              (make-policy-decision :decision :deny
                                    :reason "r305 policy denied"))))
         (executor
           (make-standalone-tool-executor
            :handlers (list :r305-denied
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (incf handler-calls)
                              "blocked"))
            :approval-hook (lambda (request)
                             (declare (ignore request))
                             (incf approval-calls)
                             t)
            :security-manager manager)))
    (handler-case
        (progn
          (execute-tool-call
           executor
           (make-tool-call :id "r305-denied-1" :name :r305-denied
                           :arguments '(:text "x"))
           (make-tool-execution-context :definition definition))
          (fail "Expected SECURITY-POLICY-DENIED."))
      (security-policy-denied (condition)
        (is (search "r305 policy denied"
                    (tool-permission-denied-reason condition)))
        (is (policy-decision-denied-p
             (security-policy-denied-decision condition)))))
    (is (= 0 handler-calls))
    (is (= 0 approval-calls))
    (let ((metrics (tool-executor-metrics executor)))
      (is (= 1 (getf metrics :executions)))
      (is (= 1 (getf metrics :denials)))
      (is (= 0 (getf metrics :successes)))))
  ;; Invalid policy decisions and policy evaluation failures fail closed.
  (let* ((definition (r305-echo-definition :id :r305-uncertain))
         (handler-calls 0)
         (manager
           (r305-manager-with-policy
            :r305-uncertain
            (lambda (manager request)
              (declare (ignore manager request))
              (list :decision :maybe :reason "r305 uncertain policy"))))
         (executor
           (make-standalone-tool-executor
            :handlers (list :r305-uncertain
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (incf handler-calls)
                              "blocked"))
            :security-manager manager)))
    (signals invalid-policy-decision
      (execute-tool-call
       executor
       (make-tool-call :id "r305-uncertain-1" :name :r305-uncertain
                       :arguments '(:text "x"))
       (make-tool-execution-context :definition definition)))
    (is (= 0 handler-calls))
    (is (= 1 (getf (tool-executor-metrics executor) :errors))))
  (let* ((definition (r305-echo-definition :id :r305-policy-error))
         (handler-calls 0)
         (failure nil)
         (manager
           (r305-manager-with-policy
            :r305-policy-error
            (lambda (manager request)
              (declare (ignore manager request))
              (error "r305 policy evaluation failed"))))
         (executor
           (make-standalone-tool-executor
            :handlers (list :r305-policy-error
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (incf handler-calls)
                              "blocked"))
            :security-manager manager)))
    (handler-case
        (progn
          (execute-tool-call
           executor
           (make-tool-call :id "r305-policy-error-1"
                           :name :r305-policy-error
                           :arguments '(:text "x"))
           (make-tool-execution-context :definition definition))
          (fail "Expected policy evaluation failure."))
      (error (condition)
        (setf failure condition)))
    (is (not (null failure)))
    (is (search "r305 policy evaluation failed" (princ-to-string failure)))
    (is (= 0 handler-calls))
    (is (= 1 (getf (tool-executor-metrics executor) :errors))))
  ;; Approval denial and guard denial both fail closed without invoking handlers.
  (let* ((definition (r305-echo-definition :id :r305-approval))
         (handler-calls 0)
         (executor
           (make-standalone-tool-executor
            :handlers (list :r305-approval
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (incf handler-calls)
                              "blocked"))
            :permissions (list (make-tool-permission
                                :tool-id :r305-approval
                                :requires-approval-p t))
            :approval-hook (make-instance 'deny-all-approver))))
    (handler-case
        (progn
          (execute-tool-call
           executor
           (make-tool-call :id "r305-approval-1" :name :r305-approval
                           :arguments '(:text "x"))
           (make-tool-execution-context :definition definition))
          (fail "Expected TOOL-APPROVAL-DENIED."))
      (tool-approval-denied (condition)
        (is (search "denied" (string-downcase
                              (tool-approval-denied-reason condition))))))
    (is (= 0 handler-calls))
    (is (= 1 (getf (tool-executor-metrics executor) :denials))))
  (let* ((definition (r305-echo-definition :id :r305-guard))
         (handler-calls 0)
         (guard-calls 0)
         (executor
           (make-standalone-tool-executor
            :handlers (list :r305-guard
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (incf handler-calls)
                              "blocked"))
            :guards (list (lambda (info)
                            (declare (ignore info))
                            (incf guard-calls)
                            nil)))))
    (handler-case
        (progn
          (execute-tool-call
           executor
           (make-tool-call :id "r305-guard-1" :name :r305-guard
                           :arguments '(:text "x"))
           (make-tool-execution-context :definition definition))
          (fail "Expected TOOL-GUARD-DENIED."))
      (tool-guard-denied (condition)
        (is (eq :r305-guard (tool-guard-denied-tool-id condition)))
        (is (stringp (tool-guard-denied-reason condition)))))
    (is (= 1 guard-calls))
    (is (= 0 handler-calls))
    (is (= 1 (getf (tool-executor-metrics executor) :denials)))))

(test r305-tool-pipeline-timeout-and-cancellation-policy
  ;; Timeout is enforced through the platform timeout boundary, not host sleep.
  (let* ((definition (r305-echo-definition :id :r305-timeout :timeout 0.25))
         (handler-calls 0)
         (observed-timeout nil)
         (platform
           (make-fake-platform
            :timeout-function
            (lambda (timeout function)
              (declare (ignore function))
              (setf observed-timeout timeout)
              (error 'platform-timeout :timeout-seconds timeout))))
         (executor
           (make-standalone-tool-executor
            :handlers (list :r305-timeout
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (incf handler-calls)
                              "late")))))
    (with-platform (platform)
      (handler-case
          (progn
            (execute-tool-call
             executor
             (make-tool-call :id "r305-timeout-1" :name :r305-timeout
                             :arguments '(:text "x"))
             (make-tool-execution-context :definition definition))
            (fail "Expected TOOL-TIMEOUT-ERROR."))
        (tool-timeout-error (condition)
          (is (= 0.25 (tool-timeout-error-timeout condition)))
          (is (stringp (tool-timeout-error-reason condition))))))
    (is (= 0 handler-calls))
    (is (= 0.25 observed-timeout))
    (let ((metrics (tool-executor-metrics executor)))
      (is (= 1 (getf metrics :executions)))
      (is (= 1 (getf metrics :timeouts)))
      (is (= 0 (getf metrics :successes)))))
  ;; Pre-cancelled token stops before the handler runs.
  (let* ((definition (r305-echo-definition :id :r305-cancel-before))
         (token (make-cancellation-token :platform (make-fake-platform)))
         (handler-calls 0)
         (executor
           (make-standalone-tool-executor
            :handlers (list :r305-cancel-before
                            (lambda (arguments execution-context)
                              (declare (ignore arguments execution-context))
                              (incf handler-calls)
                              "blocked")))))
    (cancel-cancellation-token token "r305 cancelled before handler")
    (is (cancellation-token-cancelled-p token))
    (is (string= "r305 cancelled before handler"
                 (cancellation-token-reason token)))
    (handler-case
        (progn
          (execute-tool-call
           executor
           (make-tool-call :id "r305-cancel-before-1"
                           :name :r305-cancel-before
                           :arguments '(:text "x"))
           (make-tool-execution-context
            :definition definition
            :cancellation-token token))
          (fail "Expected TOOL-EXECUTION-CANCELLED."))
      (tool-execution-cancelled (condition)
        (is (search "cancelled"
                    (string-downcase
                     (tool-execution-cancelled-reason condition))))))
    (is (= 0 handler-calls))
    (is (= 1 (getf (tool-executor-metrics executor) :cancellations))))
  ;; Cancellation observed after handler completion fails closed.
  (let* ((definition (r305-echo-definition :id :r305-cancel-during))
         (token (make-cancellation-token :platform (make-fake-platform)))
         (handler-calls 0)
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :r305-cancel-during
                  (lambda (arguments execution-context)
                    (declare (ignore execution-context))
                    (incf handler-calls)
                    (cancel-cancellation-token
                     token "r305 cancelled during handler")
                    (getf arguments :text))))))
    (handler-case
        (progn
          (execute-tool-call
           executor
           (make-tool-call :id "r305-cancel-during-1"
                           :name :r305-cancel-during
                           :arguments '(:text "x"))
           (make-tool-execution-context
            :definition definition
            :cancellation-token token))
          (fail "Expected TOOL-EXECUTION-CANCELLED."))
      (tool-execution-cancelled (condition)
        (is (search "handler-completion"
                    (string-downcase
                     (tool-execution-cancelled-reason condition))))))
    (is (= 1 handler-calls))
    (is (= 1 (getf (tool-executor-metrics executor) :cancellations)))))

(test r305-tool-sandbox-policy-is-fail-closed
  (security-with-temp-root (root)
    (let* ((workspace (security-make-dir root "workspace/"))
           (outside (security-make-dir root "outside/"))
           (existing (security-write-file
                      (security-file workspace "existing.txt") "existing"))
           (outside-file (security-write-file
                          (security-file outside "outside.txt") "outside"))
           (read-only (make-sandbox-policy
                       :mode :read-only
                       :workspace-roots (list workspace)))
           (workspace-write (make-sandbox-policy
                             :mode :workspace-write
                             :workspace-roots (list workspace)
                             :allow-network-p nil))
           (permission (make-tool-permission
                        :tool-id :r305-sandbox
                        :filesystem-read-roots (list workspace outside)
                        :filesystem-write-roots (list workspace outside)))
           (definition (r305-echo-definition
                        :id :r305-sandbox :side-effect-p t)))
      ;; Permission declarations never override sandbox path restrictions.
      (let ((context (make-tool-execution-context
                      :definition definition
                      :permission permission
                      :security-manager (default-security-manager)
                      :sandbox-policy read-only)))
        (is (string= "existing" (read-tool-file context existing)))
        (signals sandbox-denied
          (write-tool-file context
                           (security-file workspace "blocked.txt")
                           "blocked"))
        (is (not (probe-file (security-file workspace "blocked.txt")))))
      (let ((context (make-tool-execution-context
                      :definition definition
                      :permission permission
                      :security-manager (default-security-manager)
                      :sandbox-policy workspace-write)))
        (is (string= "existing" (read-tool-file context existing)))
        (signals sandbox-denied (read-tool-file context outside-file))
        (signals sandbox-denied
          (write-tool-file context outside-file "blocked"
                           :if-exists :supersede)))
      ;; An unavailable sandbox backend fails closed before handler invocation.
      (let* ((handler-calls 0)
             (events '())
             (executor
               (make-standalone-tool-executor
                :handlers (list :r305-sandbox
                                (lambda (arguments execution-context)
                                  (declare (ignore arguments execution-context))
                                  (incf handler-calls)
                                  "blocked"))
                :sandbox-policy workspace-write
                :sandbox-backend (make-unavailable-sandbox-backend
                                  :reason "r305 unavailable"))))
        (signals sandbox-unavailable
          (execute-tool-call
           executor
           (make-tool-call :id "r305-sandbox-1" :name :r305-sandbox
                           :arguments '(:text "x"))
           (make-tool-execution-context
            :definition definition
            :observer (lambda (event)
                        (push (freeze-tool-arguments event) events)))))
        (is (= 0 handler-calls))
        (let ((sandbox-event
                (find :sandbox events
                      :key (lambda (event) (getf event :event)))))
          (is (not (null sandbox-event)))
          (is (eq nil (getf sandbox-event :allowed-p)))
          (is (eq :unavailable (getf sandbox-event :backend-name))))
        (is (= 1 (getf (tool-executor-metrics executor) :errors)))))))

(test r305-execution-service-profile-and-quota-policy
  (let* ((profile (make-execution-profile
                   :id :r305-profile
                   :allowed-operations '(:work)
                   :isolation-level :l0
                   :resource-limits '(:max-output-bytes 10)))
         (ledger (make-execution-usage-ledger
                  :limits '(:work (:executions 2 :tokens 10))))
         (calls 0)
         (backend
           (make-function-execution-backend
            :id :work
            :operations '(:work :other)
            :capabilities (list :operations '(:work :other)
                                :isolation-level :l0)
            :handler (lambda (backend request)
                       (declare (ignore backend request))
                       (incf calls)
                       (make-execution-result
                        :backend-id :work
                        :value :done
                        :stdout "12345"
                        :resource-usage '(:tokens 4 :tool-calls 1)))))
         (service (make-standalone-execution-service
                   :name "r305-quota-service"
                   :default-profile profile
                   :usage-ledger ledger)))
    (unwind-protect
         (progn
           (execution-service-register-backend service backend)
           (signals execution-profile-denied
             (execute-with-service
              service
              (make-execution-request :operation :other :backend-id :work)))
           (is (= 0 calls))
           (handler-case
               (progn
                 (execute-with-service
                  service
                  (make-execution-request
                   :operation :work :backend-id :work
                   :resource-limits '(:max-output-bytes 2)))
                 (fail "Expected RESOURCE-LIMIT-EXCEEDED."))
             (resource-limit-exceeded (condition)
               (is (eq :output-bytes
                       (resource-limit-exceeded-resource condition)))
               (is (= 2 (resource-limit-exceeded-limit condition)))
               (is (= 5 (resource-limit-exceeded-used condition)))
               (is (eq :work
                       (resource-limit-exceeded-backend-id condition)))))
           (is (= 1 calls))
           (signals execution-quota-unsupported
             (execute-with-service
              service
              (make-execution-request
               :operation :work :backend-id :work
               :resource-limits '(:max-tokens 4)
               :metadata '(:require-backend-quota-enforcement t))))
           (is (= 1 calls))
           (execute-with-service
            service
            (make-execution-request :operation :work :backend-id :work))
           (is (= 2 calls))
           (signals execution-budget-exceeded
             (execute-with-service
              service
              (make-execution-request :operation :work :backend-id :work)))
           (is (= 2 calls))
           (let ((l3-profile (make-execution-profile
                              :id :r305-l3
                              :allowed-operations '(:work)
                              :isolation-level :l3)))
             (signals execution-isolation-unsupported
               (execute-with-service
                service
                (make-execution-request
                 :operation :work :backend-id :work :profile l3-profile)))
             (is (= 2 calls))))
      (close-execution-service service))))

(test r305-execution-service-active-cancellation-and-cleanup
  (let* ((manager (make-security-manager :name "r305-cancel-manager"))
         (principal (make-security-principal :id :r305-agent :kind :agent))
         (capability (issue-capability
                      manager
                      :id "r305-capability"
                      :subject :r305-agent
                      :resource :work
                      :actions '(:work)))
         (service (make-standalone-execution-service
                   :name "r305-cancel-service"
                   :security-manager manager))
         (cancelled '())
         (request-id nil)
         (backend
           (make-function-execution-backend
            :id :work
            :operations '(:work)
            :cancel-function
            (lambda (backend execution-id &key reason)
              (declare (ignore backend))
              (push (list execution-id reason) cancelled)
              t)
            :handler
            (lambda (backend request)
              (declare (ignore backend))
              (setf request-id (execution-request-id request))
              (is (= 1 (length (execution-service-active-executions service))))
              (let ((ids (execution-service-cancel-capability
                          service "r305-capability"
                          :reason "r305 active cancellation")))
                (is (equal (list request-id) ids)))
              (make-execution-result
               :backend-id :work
               :value :done
               :metadata (list :usage '(:tokens 2 :tool-calls 1)))))))
    (unwind-protect
         (progn
           (execution-service-register-backend service backend)
           (let ((result (execute-with-service
                          service
                          (make-execution-request
                           :operation :work
                           :backend-id :work
                           :principal principal
                           :capability-token capability
                           :metadata '(:agent-id :r305-agent)))))
             (is (eq :done (execution-result-value result)))
             (is (stringp (getf (execution-result-metadata result)
                                :security-correlation-id)))
             (is (equal (list (list request-id "r305 active cancellation"))
                        cancelled))
             (is (null (execution-service-active-executions service))))
           (let ((failure nil)
                 (failing
                   (make-function-execution-backend
                    :id :failing
                    :operations '(:work)
                    :handler
                    (lambda (backend request)
                      (declare (ignore backend request))
                      (is (= 1 (length
                                (execution-service-active-executions service))))
                      (error "r305 backend failure")))))
             (execution-service-register-backend service failing)
             (handler-case
                 (progn
                   (execute-with-service
                    service
                    (make-execution-request
                     :operation :work :backend-id :failing))
                   (fail "Expected backend failure."))
               (error (condition)
                 (setf failure condition)))
             (is (not (null failure)))
             (is (search "r305 backend failure" (princ-to-string failure)))
             (is (null (execution-service-active-executions service)))))
      (close-execution-service service))))

(test r305-security-audit-correlation-contract
  (let* ((records '())
         (approval-correlation nil)
         (manager
           (make-security-manager
            :name "r305-audit-manager"
            :policies
            (list
             (make-security-policy
              :id :r305-approval-policy
              :function
              (lambda (manager request)
                (declare (ignore manager))
                (when (eq :work (security-request-action request))
                  (make-policy-decision
                   :decision :require-approval
                   :reason "r305 approval required"
                   :obligations '(:timeout 0.5 :max-output-bytes 16)
                   :approval-required-p t)))))))
         (pipeline
           (make-security-decision-pipeline
            :security-manager manager
            :approval-policy :ask
            :approval-hook
            (lambda (request)
              (setf approval-correlation
                    (security-approval-request-correlation-id request))
              (values t "r305 approved"))
            :audit-sink (lambda (record) (push record records))))
         (request (make-security-request
                   :action :work
                   :resource :work
                   :metadata (list :correlation-id "r305-audit-correlation")))
         (result (authorize-security-request pipeline request))
         (record (first records))
         (audit (security-decision-result-audit-record result))
         (audit-data (security-audit-record-data audit)))
    (is (security-decision-result-allowed-p result))
    (is (string= "r305-audit-correlation"
                 (security-decision-result-correlation-id result)))
    (is (string= "r305-audit-correlation" approval-correlation))
    (is (= 1 (length records)))
    (is (typep record 'security-audit-record))
    (is (typep audit 'security-audit-record))
    (is (string= "r305-audit-correlation"
                 (security-audit-record-correlation-id record)))
    (is (string= "r305-audit-correlation"
                 (security-audit-record-correlation-id audit)))
    (is (eq :allowed (security-audit-record-outcome record)))
    (is (eq :allowed (security-audit-record-outcome audit)))
    (is (eq :allowed (getf audit-data :outcome)))
    (is (eq :approved (getf (getf audit-data :approval) :status)))
    (is (string= "r305-audit-correlation"
                 (getf audit-data :correlation-id))))
  (let* ((records '())
         (pipeline
           (make-security-decision-pipeline
            :security-manager
            (r305-manager-with-policy
             :r305-audit-deny
             (lambda (manager request)
               (declare (ignore manager request))
               (make-policy-decision :decision :deny
                                     :reason "r305 audit deny")))
            :audit-sink (lambda (record) (push record records))))
         (request (make-security-request
                   :action :work
                   :resource :work
                   :metadata (list :correlation-id "r305-audit-denied")))
         (result (authorize-security-request pipeline request)))
    (is (security-decision-result-denied-p result))
    (is (string= "r305-audit-denied"
                 (security-decision-result-correlation-id result)))
    (is (= 1 (length records)))
    (is (eq :denied (security-audit-record-outcome (first records))))
    (is (string= "r305-audit-denied"
                 (security-audit-record-correlation-id (first records))))))

(test r305-tool-and-execution-audit-correlation
  (let* ((definition (r305-echo-definition :id :r305-tool-corr))
         (permission (make-tool-permission :tool-id :r305-tool-corr
                                           :requires-approval-p t))
         (events '())
         (guard-correlation nil)
         (approval-correlation nil)
         (executor
           (make-standalone-tool-executor
            :handlers (list :r305-tool-corr
                            (lambda (arguments execution-context)
                              (declare (ignore execution-context))
                              (getf arguments :text)))
            :permissions (list permission)
            :guards (list (lambda (info)
                            (setf guard-correlation
                                  (getf info :correlation-id))
                            t))
            :approval-hook (lambda (request)
                             (setf approval-correlation
                                   (approval-request-correlation-id request))
                             (values t "r305 tool approved")))))
    (is (string= "ok"
                 (execute-tool-call
                  executor
                  (make-tool-call :id "r305-tool-call" :name :r305-tool-corr
                                  :arguments '(:text "ok"))
                  (make-tool-execution-context
                   :definition definition
                   :observer (lambda (event)
                               (push (freeze-tool-arguments event) events))))))
    (is (string= "r305-tool-call" approval-correlation))
    (is (string= approval-correlation guard-correlation))
    (dolist (kind '(:permission :guard :approval-request
                    :approval-decision :side-effect-intent))
      (let ((event (find kind events
                         :key (lambda (item) (getf item :event)))))
        (is (not (null event)))
        (is (string= "r305-tool-call" (getf event :correlation-id))))))
  (let* ((records '())
         (approval-correlation nil)
         (manager
           (make-security-manager
            :name "r305-exec-audit-manager"
            :policies
            (list
             (make-security-policy
              :id :r305-exec-work
              :function
              (lambda (manager request)
                (declare (ignore manager))
                (when (eq :work (security-request-action request))
                  (make-policy-decision
                   :decision :require-approval
                   :reason "r305 exec approval"
                   :obligations '(:timeout 0.5 :max-output-bytes 16)
                   :approval-required-p t)))))))
         (service
           (make-standalone-execution-service
            :name "r305-audit-service"
            :security-manager manager
            :approval-hook
            (lambda (request)
              (setf approval-correlation
                    (security-approval-request-correlation-id request))
              (values t "r305 exec approved"))
            :audit-sink (lambda (record) (push record records))))
         (backend-requests '())
         (backend
           (make-function-execution-backend
            :id :work
            :operations '(:work)
            :handler (lambda (backend request)
                       (declare (ignore backend))
                       (push request backend-requests)
                       (list :value :executed)))))
    (unwind-protect
         (progn
           (execution-service-register-backend service backend)
           (let* ((request
                    (make-execution-request
                     :operation :work
                     :backend-id :work
                     :metadata
                     (list :agent-id :agent-audit
                           :security-context
                           (list :correlation-id "r305-exec-audit"))))
                  (result (execute-with-service service request))
                  (metadata (execution-result-metadata result))
                  (audit (getf metadata :security-audit))
                  (correlation (getf metadata :security-correlation-id))
                  (backend-request (first backend-requests)))
             (is (execution-result-success-p result))
             (is (string= "r305-exec-audit" correlation))
             (is (string= "r305-exec-audit" approval-correlation))
             (is (string= "r305-exec-audit" (getf audit :correlation-id)))
             (is (eq :allowed (getf audit :outcome)))
             (is (eq :approved (getf (getf audit :approval) :status)))
             (is (= 1 (length records)))
             (is (string= "r305-exec-audit"
                          (security-audit-record-correlation-id
                           (first records))))
             (is (= 0.5 (execution-request-timeout backend-request)))
             (is (= 16
                    (getf (execution-request-resource-limits backend-request)
                          :max-output-bytes)))))
      (close-execution-service service))))

(test r305-external-adapter-errors-fail-closed
  (session-with-temp-dir (directory)
    (let* ((workspace (merge-pathnames "workspace/" directory))
           (events '())
           (approvals 0)
           (execution nil))
      (ensure-directories-exist workspace)
      (unwind-protect
           (progn
             (setf execution
                   (make-advanced-execution
                    :security-manager (default-security-manager)
                    :workspace-root workspace
                    :workspace-directory workspace))
             (signals browser-adapter-unavailable
               (advanced-execution-browser-action
                execution :open :url "https://example.test"))
             (signals computer-use-adapter-unavailable
               (advanced-execution-computer-action execution :screenshot))
             (let* ((registry (make-tool-registry))
                    (executor
                      (make-standalone-tool-executor
                       :approval-hook
                       (lambda (request)
                         (incf approvals)
                         (is (stringp
                              (approval-request-correlation-id request)))
                         (values t "r305 adapter approval"))))
                    (definition nil)
                    (policy
                      (make-sandbox-policy
                       :mode :workspace-write
                       :workspace-roots (list workspace)
                       :allow-network-p t)))
               (register-builtin-tools registry executor
                                       :workspace-root workspace
                                       :workspace-directory workspace
                                       :content-store (make-memory-content-store)
                                       :attachment-store (make-attachment-store)
                                       :execution-runtime execution)
               (setf definition (tool-registry-find registry :browser))
               (tool-executor-set-sandbox
                executor policy
                (make-instance 'r305-fake-sandbox-backend))
               (let ((condition
                       (handler-case
                           (progn
                             (execute-tool-call
                              executor
                              (make-tool-call
                               :id "r305-browser-tool"
                               :name :browser
                               :arguments
                               '(:action "open"
                                 :url "https://example.test"))
                              (make-tool-execution-context
                               :definition definition
                               :observer
                               (lambda (event)
                                 (push (freeze-tool-arguments event) events))))
                             nil)
                         (tool-outcome-unknown (caught) caught))))
                 (is (not (null condition)))
                 (is (typep (tool-outcome-unknown-cause condition)
                            'builtin-tool-error))
                 (is (search "Browser action failed"
                             (builtin-tool-error-reason
                              (tool-outcome-unknown-cause condition))))
                 (is (= 1 approvals))
                 (let ((event-kinds
                         (mapcar (lambda (event) (getf event :event))
                                 events)))
                   (is (member :permission event-kinds))
                   (is (member :sandbox event-kinds))
                   (is (member :approval-request event-kinds))
                   (is (member :side-effect-intent event-kinds))))
               (tool-executor-set-sandbox
                executor
                (make-sandbox-policy
                 :mode :workspace-write
                 :workspace-roots (list workspace)
                 :allow-network-p nil)
                (make-instance 'r305-fake-sandbox-backend))
               (let ((condition
                       (handler-case
                           (progn
                             (execute-tool-call
                              executor
                              (make-tool-call
                               :id "r305-browser-network"
                               :name :browser
                               :arguments
                               '(:action "open"
                                 :url "https://example.test"))
                              (make-tool-execution-context
                               :definition definition))
                             nil)
                         (tool-outcome-unknown (caught) caught))))
                 (is (not (null condition)))
                 (is (typep (tool-outcome-unknown-cause condition)
                            'builtin-tool-error))
                 (is (search "sandbox policy"
                             (string-downcase
                              (builtin-tool-error-reason
                               (tool-outcome-unknown-cause condition)))))
                 (is (= 2 approvals)))))
        (when execution (advanced-execution-close execution))))))

(defun r305-source-files (directory)
  (if (uiop:directory-exists-p directory)
      (append
       (uiop:directory-files directory "*.lisp")
       (mapcan #'r305-source-files (uiop:subdirectories directory)))
      nil))

(test r305-platform-specific-code-stays-behind-adapters
  (let ((root (asdf:system-source-directory "ailh"))
        (offenders '())
        (checked 0)
        (needles '("sb-thread" "sb-posix" "sb-ext:" "sb-sys:" "sb-unix:"
                   "#+sbcl" "#-sbcl"
                   "get-internal-real-time" "get-universal-time" "(sleep ")))
    (dolist (module '("security" "execution" "tools" "builtins"))
      (dolist (pathname
                (r305-source-files
                 (merge-pathnames (format nil "src/~A/" module) root)))
        (incf checked)
        (let ((text (uiop:read-file-string pathname)))
          (dolist (needle needles)
            (when (search needle text)
              (push (format nil "~A contains ~A"
                            (namestring pathname) needle)
                    offenders))))))
    (is (> checked 20))
    (is (null (sort (remove-duplicates offenders :test #'string=)
                    #'string<)))
    (let ((adapter (make-fake-runtime-adapter
                    :implementation-name :r305-no-programs
                    :program-supported-p nil)))
      (with-runtime-adapter (adapter)
        (is (null (host-program-supported-p)))
        (signals platform-unavailable
          (run-host-program "/bin/sh" nil :wait t))))))
