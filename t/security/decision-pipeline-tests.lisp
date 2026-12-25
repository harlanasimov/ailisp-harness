(in-package #:ailh-tests)

(in-suite :ailh-security)

(test tool-pipeline-routes-authorization-approval-and-audit-correlation
  (let* ((definition
           (make-tool-definition
            :id :pipeline-unified
            :description "Unified pipeline echo."
            :parameters
            (list (make-tool-parameter :name :text :type 'string :required-p t))))
         (permission
           (make-tool-permission :tool-id :pipeline-unified
                                 :requires-approval-p t))
         (events '())
         (guard-correlation nil)
         (approval-correlation nil)
         (executor
           (make-standalone-tool-executor
            :handlers
            (list :pipeline-unified
                  (lambda (arguments execution-context)
                    (declare (ignore execution-context))
                    (getf arguments :text)))
            :permissions (list permission)
            :guards
            (list (lambda (info)
                    (setf guard-correlation (getf info :correlation-id))
                    (is (stringp guard-correlation))
                    t))
            :approval-hook
            (lambda (request)
              (setf approval-correlation
                    (approval-request-correlation-id request))
              (is (stringp approval-correlation))
              (values t "unified approved")))))
    (is (string= "ok"
                 (execute-tool-call
                  executor
                  (make-tool-call :id "unified-1" :name :pipeline-unified
                                  :arguments '(:text "ok"))
                  (make-tool-execution-context
                   :definition definition
                   :observer (lambda (event)
                               (push (freeze-tool-arguments event)
                                     events))))))
    (is (equal guard-correlation approval-correlation))
    (dolist (kind '(:permission :guard :approval-request
                    :approval-decision :side-effect-intent))
      (let ((event (find kind events
                         :key (lambda (item) (getf item :event)))))
        (is (not (null event)))
        (is (equal approval-correlation (getf event :correlation-id)))))
    (let ((decision-event
            (find :approval-decision events
                  :key (lambda (item) (getf item :event)))))
      (is (eq t (getf decision-event :approved-p)))
      (is (string= "unified approved"
                   (getf decision-event :reason))))))

(test execution-service-routes-approval-constraints-and-correlation
  (let* ((manager
           (make-security-manager
            :name "execution-pipeline-manager"
            :policies
            (list
             (make-security-policy
              :id :work-approval
              :function
              (lambda (manager request)
                (declare (ignore manager))
                (when (eq :work (security-request-action request))
                  (make-policy-decision
                   :decision :require-approval
                   :reason "work requires approval"
                   :obligations '(:timeout 0.5 :max-output-bytes 16)
                   :approval-required-p t)))))))
         (approval-requests '())
         (backend-requests '())
         (service
           (make-standalone-execution-service
            :name "execution-pipeline-service"
            :default-profile (make-default-execution-profile)
            :security-manager manager
            :approval-hook
            (lambda (request)
              (push request approval-requests)
              (values t "execution approved"))))
         (backend
           (make-function-execution-backend
            :id :work
            :name "Work"
            :operations '(:work)
            :handler
            (lambda (backend request)
              (declare (ignore backend))
              (push request backend-requests)
              (list :value :executed)))))
    (unwind-protect
         (progn
           (execution-service-register-backend service backend)
           (let* ((request
                    (make-execution-request
                     :operation :work :backend-id :work
                     :metadata '(:agent-id :agent-pipeline)))
                  (result (execute-with-service service request)))
             (is (execution-result-success-p result))
             (is (eq :executed (execution-result-value result)))
             (is (= 1 (length backend-requests)))
             (let ((backend-request (first backend-requests)))
               (is (= 0.5 (execution-request-timeout backend-request)))
               (is (= 16 (getf (execution-request-resource-limits
                                backend-request)
                               :max-output-bytes))))
             (is (= 1 (length approval-requests)))
             (let* ((approval (first approval-requests))
                    (metadata (execution-result-metadata result))
                    (correlation (getf metadata :security-correlation-id))
                    (audit (getf metadata :security-audit)))
               (is (typep approval 'security-approval-request))
               (is (stringp correlation))
               (is (equal correlation
                          (security-approval-request-correlation-id approval)))
               (is (eq :allowed (getf audit :outcome)))
               (is (eq :approved (getf (getf audit :approval) :status)))
               (is (equal correlation (getf audit :correlation-id))))
             (is (policy-decision-allowed-p
                  (execution-request-security-decision request))))
           ;; Approval denial fails closed before backend execution.
           (let ((before (length backend-requests)))
             (signals execution-security-denied
               (execute-with-service
                service
                (make-execution-request :operation :work :backend-id :work)
                :approval-hook (lambda (request)
                                 (declare (ignore request))
                                 (values nil "execution denied"))))
             (is (= before (length backend-requests)))))
      (close-execution-service service))))

(test workflow-approvals-route-through-unified-pipeline
  ;; Versioned workflow approval denied by the Security Manager fails closed.
  (let* ((workflow
           (make-workflow-version
            :id :secured-approval :version "1.0.0"
            :activities
            (list (make-workflow-activity :id :gate :kind :approval
                                          :approval-id :release))))
         (manager
           (make-security-manager
            :name "workflow-policy"
            :policies
            (list
             (make-security-policy
              :id :deny-workflow-approval
              :function
              (lambda (manager request)
                (declare (ignore manager))
                (when (eq :workflow-approval
                          (security-request-action request))
                  (make-policy-decision :decision :deny
                                        :reason "workflow policy denied")))))))
         (denied (run-workflow-version workflow
                                        :run-id "secured-denied"
                                        :security-manager manager)))
    (is (eq :approval-denied
            (workflow-version-run-result-stop-reason denied)))
    (is (eq :denied
            (workflow-activity-result-status
             (first (workflow-version-run-result-activity-results denied))))))
  ;; Versioned approval hook is invoked through the pipeline and recorded.
  (let* ((log (make-session-log))
         (hook-calls 0)
         (workflow
           (make-workflow-version
            :id :secured-hook :version "1.0.0"
            :activities
            (list (make-workflow-activity :id :gate :kind :approval
                                          :approval-id :release))))
         (result (run-workflow-version
                  workflow :event-log log :run-id "secured-hook-run"
                  :security-manager (default-security-manager)
                  :approval-hook (lambda (info)
                                   (incf hook-calls)
                                   (is (eq :secured-hook (getf info :workflow-id)))
                                   (values t "hook approved")))))
    (is (eq :completed (workflow-version-run-result-stop-reason result)))
    (is (= 1 hook-calls))
    (is (string= "hook approved"
                 (workflow-version-run-result-final-output result)))
    (let ((decision (workflow-version-approval-decision
                     log "secured-hook-run" :release)))
      (is (eq t (getf decision :approved-p)))
      (is (string= "hook approved" (getf decision :reason)))
      (is (stringp (getf decision :correlation-id)))))
  ;; Legacy workflow steps also route approval/security through the pipeline.
  (let* ((manager
           (make-security-manager
            :name "legacy-workflow-policy"
            :policies
            (list
             (make-security-policy
              :id :deny-legacy-approval
              :function
              (lambda (manager request)
                (declare (ignore manager))
                (when (eq :workflow-approval
                          (security-request-action request))
                  (make-policy-decision :decision :deny
                                        :reason "legacy workflow denied")))))))
         (workflow
           (make-workflow
            :id :legacy-secured
            :steps (list (make-workflow-step :id :only :prompt "x"))))
         (denied (run-workflow
                  workflow
                  :agent-factory (lambda (step prompt)
                                   (declare (ignore step prompt))
                                   (error "agent factory must not run"))
                  :security-manager manager
                  :approval-hook (lambda (info)
                                   (declare (ignore info))
                                   t))))
    (is (eq :approval-denied (workflow-run-result-stop-reason denied)))
    (is (equal "legacy workflow denied"
               (workflow-approval-denied-reason
                (workflow-run-result-condition denied))))))

(test security-decision-pipeline-requires-explicit-security-manager
  (signals security-manager-missing
    (make-security-decision-pipeline)))

(test security-policy-event-chain-intercepts-evaluation
  (let* ((registry (make-event-registry))
         (manager (make-security-manager :event-registry registry))
         (request (make-security-request
                   :action :filesystem-read
                   :resource "/tmp/policy-event-chain")))
    (event-registry-register
     registry
     +security-policy-event-type+
     (lambda (context next)
       (is (eq request (event-context-value context)))
       (let ((decision (funcall next)))
         (is (policy-decision-allowed-p decision))
         (make-policy-decision
          :decision :deny
          :reason "blocked by policy event chain"
          :matched-rules (list :policy-event-chain)))))
    (let ((decision (evaluate-policy manager request)))
      (is (policy-decision-denied-p decision))
      (is (string= "blocked by policy event chain"
                   (policy-decision-reason decision)))
      (is (member :policy-event-chain
                  (policy-decision-matched-rules decision)
                  :test #'equal))))
  (let* ((registry (make-event-registry))
         (policy-called-p nil)
         (manager
           (make-security-manager
            :event-registry registry
            :policies
            (list
             (make-security-policy
              :id :should-not-run
              :function
              (lambda (manager request)
                (declare (ignore manager request))
                (setf policy-called-p t)
                (make-policy-decision :decision :allow :reason "ran"))))))
         (request (make-security-request
                   :action :filesystem-read
                   :resource "/tmp/policy-short-circuit")))
    (event-registry-register
     registry
     +security-policy-event-type+
     (lambda (context next)
       (declare (ignore context next))
       (make-policy-decision
        :decision :deny
        :reason "short-circuited policy")))
    (let ((decision (evaluate-policy manager request)))
      (is (policy-decision-denied-p decision))
      (is (string= "short-circuited policy"
                   (policy-decision-reason decision)))
      (is (not policy-called-p)))))

(test security-approval-event-chain-intercepts-resolution
  (let* ((registry (make-event-registry))
         (manager (make-security-manager :event-registry registry))
         (hook-calls 0)
         (pipeline
           (make-security-decision-pipeline
            :security-manager manager
            :approval-policy :ask
            :event-registry registry
            :approval-hook
            (lambda (request)
              (check-type request security-approval-request)
              (incf hook-calls)
              (values t "provider-approved"))))
         (request (make-security-request
                   :action :process-execute
                   :resource "echo"
                   :requires-approval-p t)))
    (event-registry-register
     registry
     +security-approval-event-type+
     (lambda (context next)
       (is (typep (event-context-value context)
                  'security-approval-request))
       (let ((result (funcall next)))
         (is (getf result :approved-p))
         (list :approved-p (getf result :approved-p)
               :reason (format nil "chained:~A" (getf result :reason))
               :timed-out-p (getf result :timed-out-p)))))
    (let ((result (authorize-security-request
                   pipeline request :force-approval-p t)))
      (is (security-decision-result-allowed-p result))
      (is (string= "chained:provider-approved"
                   (security-decision-result-approval-reason result)))
      (is (= 1 hook-calls))))
  (let* ((registry (make-event-registry))
         (hook-called-p nil)
         (manager (make-security-manager :event-registry registry))
         (pipeline
           (make-security-decision-pipeline
            :security-manager manager
            :approval-policy :ask
            :event-registry registry
            :approval-hook
            (lambda (request)
              (declare (ignore request))
              (setf hook-called-p t)
              (values t "provider-approved"))))
         (request (make-security-request
                   :action :process-execute
                   :resource "echo")))
    (event-registry-register
     registry
     +security-approval-event-type+
     (lambda (context next)
       (declare (ignore context next))
       (list :approved-p nil
             :reason "denied by approval middleware"
             :timed-out-p nil)))
    (let ((result (authorize-security-request
                   pipeline request :force-approval-p t)))
      (is (security-decision-result-denied-p result))
      (is (string= "denied by approval middleware"
                   (security-decision-result-approval-reason result)))
      (is (not hook-called-p)))))
