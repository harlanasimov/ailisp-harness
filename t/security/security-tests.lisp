(in-package #:ailh-tests)

(in-suite :ailh-security)

(test security-decision-audit-level-contract
  (let ((default (make-policy-decision :decision :allow :reason "default"))
        (none-allow (make-policy-decision :decision :allow
                                          :reason "none"
                                          :audit-level :none))
        (none-deny (make-policy-decision :decision :deny
                                         :reason "none"
                                         :audit-level :none))
        (standard (make-policy-decision
                   :decision :allow-with-constraints
                   :reason "standard"
                   :obligations '(:max-bytes 64)
                   :audit-level :standard))
        (elevated (make-policy-decision
                   :decision :require-approval
                   :reason "elevated"
                   :obligations '(:max-output-bytes 32)
                   :audit-level :elevated)))
    (is (eq :standard (policy-decision-audit-level default)))
    (is (eq :none (policy-decision-audit-level none-allow)))
    (is (eq :elevated (policy-decision-audit-level elevated)))
    (is (eq :elevated (getf (policy-decision-data elevated) :audit-level)))
    (is (search "audit-level=ELEVATED"
                (policy-decision-explanation elevated)))
    (let ((combined (combine-policy-decisions
                     (list none-allow standard elevated))))
      (is (eq :require-approval (policy-decision-decision combined)))
      (is (policy-decision-approval-required-p combined))
      (is (eq :elevated (policy-decision-audit-level combined)))
      (is (= 64 (getf (policy-decision-obligations combined) :max-bytes)))
      (is (= 32 (getf (policy-decision-obligations combined)
                      :max-output-bytes))))
    (let ((standard-combined (combine-policy-decisions
                              (list none-allow standard))))
      (is (eq :allow-with-constraints
              (policy-decision-decision standard-combined)))
      (is (eq :standard (policy-decision-audit-level standard-combined))))
    (let ((none-combined (combine-policy-decisions
                          (list none-allow none-deny))))
      (is (eq :deny (policy-decision-decision none-combined)))
      (is (eq :none (policy-decision-audit-level none-combined))))
    (signals invalid-policy-decision
      (make-policy-decision :decision :allow :audit-level :verbose))))

(test security-policy-evaluation-propagates-audit-level
  (let* ((manager (make-security-manager :name "audit-manager"))
         (principal (make-security-principal :id :agent-audit))
         (high-risk (make-security-request
                     :principal principal
                     :action :tool-call
                     :resource "shell"
                     :risk-level :high))
         (low-risk (make-security-request
                    :principal principal
                    :action :tool-call
                    :resource "read_file"
                    :risk-level :low)))
    (let ((decision (evaluate-policy manager high-risk)))
      (is (eq :require-approval (policy-decision-decision decision)))
      (is (policy-decision-approval-required-p decision))
      (is (eq :elevated (policy-decision-audit-level decision)))
      (is (member :risk-baseline (policy-decision-matched-rules decision)
                  :test #'equal)))
    (let ((decision (evaluate-policy manager low-risk)))
      (is (policy-decision-allowed-p decision))
      (is (eq :standard (policy-decision-audit-level decision))))
    (register-policy
     manager
     (make-security-policy
      :id :audit-deny
      :priority 10
      :function (lambda (manager request)
                  (declare (ignore manager request))
                  (list :decision :deny
                        :reason "audit deny"
                        :audit-level :elevated))))
    (let ((decision (evaluate-policy manager low-risk)))
      (is (policy-decision-denied-p decision))
      (is (eq :elevated (policy-decision-audit-level decision)))
      (is (equal "audit deny" (policy-decision-reason decision)))
      (is (eq :elevated (getf (policy-decision-data decision)
                              :audit-level))))))

(test security-capability-delegation-and-revocation-contract
  (let* ((manager (make-security-manager :name "capability-manager"))
         (now 2000)
         (root (issue-capability
                manager
                :id "cap-root"
                :subject :alice
                :resource :execution
                :actions '(:execute :inspect)
                :issued-at now
                :expires-at (+ now 100)
                :delegation-policy '(:allowed t :max-depth 1))))
    (is (capability-active-p root :now now))
    (is (eq root (validate-capability manager root :alice :execution
                                      :execute :now now)))
    (signals capability-denied
      (validate-capability manager root :alice :execution :write :now now))
    (signals capability-expired
      (validate-capability manager root :alice :execution :execute
                           :now (+ now 100)))
    (let ((child (delegate-capability manager root :bob
                                      :actions '(:execute)
                                      :metadata '(:purpose :audit)
                                      :now now)))
      (is (equal "cap-root" (capability-parent-id child)))
      (is (equal '(:delegated-from "cap-root" :purpose :audit)
                 (capability-metadata child)))
      (is (eq child (validate-capability manager child :bob :execution
                                         :execute :now now)))
      (signals capability-delegation-denied
        (delegate-capability manager child :carol :now now))
      (revoke-capability manager root :reason "audit-revoked"
                         :cascade nil :now now)
      (is (capability-revoked-p root))
      (is (string= "audit-revoked"
                   (capability-revocation-reason root)))
      (handler-case
          (progn
            (validate-capability manager child :bob :execution
                                 :execute :now now)
            (is nil "expected ancestor revocation"))
        (capability-revoked (condition)
          (is (equal "cap-root"
                     (capability-revoked-ancestor-id condition)))
          (is (string= "audit-revoked"
                       (capability-revoked-revocation-reason condition))))))
    (is (null (effective-capabilities manager :alice :now now)))))

(test security-decision-pipeline-audit-and-constraints
  (let* ((manager
           (make-security-manager
            :name "pipeline-unit-manager"
            :policies
            (list
             (make-security-policy
              :id :unit-constrain
              :priority 10
              :function
              (lambda (manager request)
                (declare (ignore manager request))
                (make-policy-decision
                 :decision :allow-with-constraints
                 :reason "constrained"
                 :obligations '(:max-output-bytes 128 :timeout 2)
                 :audit-level :elevated))))))
         (approval-requests '())
         (audit-records '())
         (governance-calls '())
         (pipeline
           (make-security-decision-pipeline
            :security-manager manager
            :approval-policy :ask
            :approval-hook
            (lambda (request)
              (push request approval-requests)
              (values t "approved"))
            :governance-hooks
            (list
             (make-function-security-governance-hook
              :gov-1
              (lambda (info)
                (is (stringp (getf info :correlation-id)))
                (push :gov-1 governance-calls)
                (make-policy-decision
                 :decision :allow-with-constraints
                 :reason "governance constraints"
                 :obligations '(:max-bytes 64))))
             (make-function-security-governance-hook
              :gov-2
              (lambda (info)
                (declare (ignore info))
                (push :gov-2 governance-calls)
                nil)))
            :audit-sink (lambda (record) (push record audit-records))))
         (request
           (make-security-request
            :principal (make-security-principal :id :agent-1)
            :action :tool-call
            :resource :unit
            :metadata '(:run-id "run-1"))))
    (let ((result (authorize-security-request
                   pipeline request :force-approval-p t)))
      (is (security-decision-result-allowed-p result))
      (is (not (security-decision-result-denied-p result)))
      (is (eq :allow-with-constraints
              (policy-decision-decision
               (security-decision-result-decision result))))
      (is (= 128 (security-decision-result-constraint
                  result :max-output-bytes)))
      (is (= 64 (security-decision-result-constraint result :max-bytes)))
      (is (= 2 (security-decision-result-constraint result :timeout)))
      (is (security-decision-result-approval-required-p result))
      (is (security-decision-result-approval-resolved-p result))
      (is (security-decision-result-approval-approved-p result))
      (is (security-decision-result-approval-requested-p result))
      (is (string= "approved"
                   (security-decision-result-approval-reason result)))
      (is (equal '(:gov-1 :gov-2) (reverse governance-calls)))
      (is (= 1 (length approval-requests)))
      (let ((correlation
              (security-decision-result-correlation-id result))
            (seen (first approval-requests))
            (audit (first audit-records)))
        (is (typep seen 'security-approval-request))
        (is (equal correlation
                   (security-approval-request-correlation-id seen)))
        (is (eq :unit
                (security-request-resource
                 (security-approval-request-request seen))))
        (is (equal correlation
                   (security-audit-record-correlation-id audit)))
        (is (eq :allowed (security-audit-record-outcome audit)))
        (let ((data (security-audit-record-data audit)))
          (is (equal correlation (getf data :correlation-id)))
          (is (= 64 (getf (getf data :constraints) :max-bytes)))
          (is (eq :approved (getf (getf data :approval) :status))))))))

(test security-decision-pipeline-fail-closed-and-timeouts
  ;; Policy denial fails closed and never requests approval.
  (let* ((approval-calls 0)
         (audit-records '())
         (manager
           (make-security-manager
            :name "pipeline-deny"
            :policies
            (list
             (make-security-policy
              :id :deny-all
              :function
              (lambda (manager request)
                (declare (ignore manager request))
                (make-policy-decision :decision :deny
                                      :reason "policy denied"))))))
         (pipeline
           (make-security-decision-pipeline
            :security-manager manager
            :approval-hook (lambda (request)
                             (declare (ignore request))
                             (incf approval-calls)
                             t)
            :audit-sink (lambda (record) (push record audit-records))))
         (request (make-security-request
                   :action :tool-call :resource :unit)))
    (let ((result (authorize-security-request
                   pipeline request :force-approval-p t)))
      (is (security-decision-result-denied-p result))
      (is (null (security-decision-result-approval-requested-p result)))
      (is (= 0 approval-calls))
      (is (eq :denied (security-audit-record-outcome
                       (first audit-records))))))
  ;; Governance denial stops later hooks and approval.
  (let* ((later-hook-called nil)
         (approval-called nil)
         (pipeline
           (make-security-decision-pipeline
            :security-manager (make-security-manager :name "gov-deny")
            :approval-hook (lambda (request)
                             (declare (ignore request))
                             (setf approval-called t)
                             t)
            :governance-hooks
            (list
             (make-function-security-governance-hook
              :deny-hook
              (lambda (info)
                (declare (ignore info))
                (make-policy-decision :decision :deny
                                      :reason "governance denied")))
             (make-function-security-governance-hook
              :later-hook
              (lambda (info)
                (declare (ignore info))
                (setf later-hook-called t)
                nil)))))
         (result
           (authorize-security-request
            pipeline
            (make-security-request :action :tool-call :resource :unit)
            :force-approval-p t)))
    (is (security-decision-result-denied-p result))
    (is (not later-hook-called))
    (is (not approval-called))
    (is (eq :deny-hook
            (getf (first (security-decision-result-governance-results result))
                  :hook-id))))
  ;; Approval policy :never and missing hook fail closed.
  (let* ((request (make-security-request :action :tool-call :resource :unit))
         (never-pipeline
           (make-security-decision-pipeline
            :security-manager (make-security-manager :name "never")
            :approval-policy :never))
         (no-hook-pipeline
           (make-security-decision-pipeline
            :security-manager (make-security-manager :name "no-hook")))
         (never-result
           (authorize-security-request never-pipeline request
                                       :force-approval-p t))
         (no-hook-result
           (authorize-security-request no-hook-pipeline request
                                       :force-approval-p t)))
    (is (security-decision-result-denied-p never-result))
    (is (search "NEVER"
                (security-decision-result-approval-reason never-result)))
    (is (policy-decision-approval-required-p
         (security-decision-result-decision never-result)))
    (is (security-decision-result-denied-p no-hook-result))
    (is (search "no approval hook"
                (string-downcase
                 (security-decision-result-approval-reason no-hook-result)))))
  ;; Hook denial, timeout, and signaled errors fail closed.
  (let* ((request (make-security-request :action :tool-call :resource :unit))
         (deny-pipeline
           (make-security-decision-pipeline
            :security-manager (make-security-manager :name "deny-hook")
            :approval-hook (lambda (request)
                             (declare (ignore request))
                             (values nil "needs review"))))
         (timeout-pipeline
           (make-security-decision-pipeline
            :security-manager (make-security-manager :name "timeout-hook")
            :approval-timeout 0.05
            :approval-hook (lambda (request)
                             (declare (ignore request))
                             (sleep 0.2)
                             t)))
         (error-pipeline
           (make-security-decision-pipeline
            :security-manager (make-security-manager :name "error-hook")
            :approval-hook (lambda (request)
                             (declare (ignore request))
                             (error "hook exploded")))))
    (let ((denied (authorize-security-request
                   deny-pipeline request :force-approval-p t))
          (timed-out (authorize-security-request
                      timeout-pipeline request :force-approval-p t))
          (failed (authorize-security-request
                   error-pipeline request :force-approval-p t)))
      (is (security-decision-result-denied-p denied))
      (is (string= "needs review"
                   (security-decision-result-approval-reason denied)))
      (is (security-decision-result-denied-p timed-out))
      (is (security-decision-result-approval-timed-out-p timed-out))
      (is (search "timed out"
                  (security-decision-result-approval-reason timed-out)))
      (is (security-decision-result-denied-p failed))
      (is (search "failed"
                  (string-downcase
                   (security-decision-result-approval-reason failed))))))
  ;; Governance hook errors fail closed and are audited.
  (let* ((audit-records '())
         (pipeline
           (make-security-decision-pipeline
            :security-manager (make-security-manager :name "gov-error")
            :governance-hooks
            (list
             (make-function-security-governance-hook
              :boom
              (lambda (info)
                (declare (ignore info))
                (error "governance exploded"))))
            :audit-sink (lambda (record) (push record audit-records)))))
    (signals error
      (authorize-security-request
       pipeline
       (make-security-request :action :tool-call :resource :unit)))
    (is (= 1 (length audit-records)))
    (is (eq :error (security-audit-record-outcome
                    (first audit-records))))))

(test security-decision-pipeline-defer-resolved-and-capability
  (let* ((manager (make-security-manager :name "defer-manager"))
         (request (make-security-request :action :tool-call :resource :unit))
         (defer-pipeline
           (make-security-decision-pipeline
            :security-manager manager :approval-policy :defer)))
    (let ((waiting (authorize-security-request
                    defer-pipeline request :force-approval-p t)))
      (is (not (security-decision-result-allowed-p waiting)))
      (is (not (security-decision-result-denied-p waiting)))
      (is (security-decision-result-approval-required-p waiting))
      (is (not (security-decision-result-approval-resolved-p waiting)))
      (is (not (security-decision-result-approval-requested-p waiting)))
      (is (eq :pending-approval
              (security-audit-record-outcome
               (security-decision-result-audit-record waiting)))))
    (let ((approved
            (authorize-security-request
             defer-pipeline request
             :force-approval-p t
             :resolved-approval (list :approved-p t :reason "manual ok")))
          (denied
            (authorize-security-request
             defer-pipeline request
             :force-approval-p t
             :resolved-approval (list :approved-p nil :reason "manual no"))))
      (is (security-decision-result-allowed-p approved))
      (is (security-decision-result-approval-resolved-p approved))
      (is (security-decision-result-approval-approved-p approved))
      (is (string= "manual ok"
                   (security-decision-result-approval-reason approved)))
      (is (security-decision-result-denied-p denied))
      (is (policy-decision-approval-required-p
           (security-decision-result-decision denied)))))
  ;; Capability tokens are validated through the same pipeline entry.
  (let* ((manager (make-security-manager :name "cap-pipeline"))
         (principal (make-security-principal :id :agent-cap))
         (capability (issue-capability
                      manager :id "cap-pipeline" :subject :agent-cap
                      :resource :work :actions '(:execute)))
         (pipeline (make-security-decision-pipeline
                    :security-manager manager))
         (request (make-security-request
                   :principal principal :action :execute :resource :work)))
    (is (security-decision-result-allowed-p
         (authorize-security-request
          pipeline request :capability-token capability)))
    (revoke-capability manager capability :reason "revoked")
    (signals capability-revoked
      (authorize-security-request
       pipeline request
       :capability-token capability
       :capability-context '(:agent-id :agent-cap)))))
