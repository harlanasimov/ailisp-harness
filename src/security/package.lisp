(defpackage #:lisp-harness.security
  (:use #:cl)
  (:import-from #:lisp-harness.kernel
                #:harness-error
                #:<context>
                #:context-get
                #:context-set)
  (:import-from #:lisp-harness.platform
                #:make-lock
                #:with-lock)
  (:documentation "Explicit security manager, capability-aware policy decisions, and security decision records.")
  (:export
   ;; Conditions
   #:security-error
   #:security-error-reason
   #:invalid-security-request
   #:invalid-security-request-reason
   #:invalid-security-policy
   #:invalid-security-policy-reason
   #:invalid-policy-decision
   #:invalid-policy-decision-reason
   ;; Principal and request
   #:<security-principal>
   #:make-security-principal
   #:security-principal-id
   #:security-principal-kind
   #:security-principal-attributes
   #:<security-request>
   #:make-security-request
   #:security-request-principal
   #:security-request-action
   #:security-request-resource
   #:security-request-context
   #:security-request-tool-id
   #:security-request-permission
   #:security-request-sandbox-policy
   #:security-request-risk-level
   #:security-request-requires-approval-p
   #:security-request-metadata
   #:security-request-data
   ;; Policy decisions
   #:<policy-decision>
   #:make-policy-decision
   #:policy-decision-decision
   #:policy-decision-reason
   #:policy-decision-matched-rules
   #:policy-decision-obligations
   #:policy-decision-approval-required-p
   #:policy-decision-audit-level
   #:policy-decision-allowed-p
   #:policy-decision-denied-p
   #:policy-decision-constraint
   #:policy-decision-data
   #:policy-decision-explanation
   ;; Policies and manager
   #:<security-policy>
   #:make-security-policy
   #:security-policy-id
   #:security-policy-name
   #:security-policy-priority
   #:security-policy-enabled-p
   #:apply-security-policy
   #:<security-manager>
   #:make-security-manager
   #:security-manager-name
   #:security-manager-policies
   #:register-policy
   #:remove-policy
   #:find-policy
   #:evaluate-policy
   #:combine-policy-decisions
   #:explain-policy-decision
   #:default-security-manager
   #:security-manager-with-policies
   ;; Context injection
   #:+security-manager-context-key+
   #:install-security-manager
   #:context-security-manager))
