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
