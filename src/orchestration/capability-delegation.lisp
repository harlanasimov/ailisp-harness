(in-package #:ailh-orchestration)

;;; RFC-0011 capability delegation and tenant isolation helpers

(defun %capability-delegation-list (value description)
  (cond
    ((null value) nil)
    ((and (%proper-list-p value)
          (every (lambda (item) (and item (symbolp item))) value))
     (copy-list value))
    (t
     (%capability-delegation-invalid
      (format nil "~A must be a list of non-NIL symbols, got ~S." description value)))))

(defun %capability-delegation-invalid (reason)
  (error 'delegation-denied :reason reason
         :requested-capabilities nil))

(defun %capability-delegation-policy-allowed (policy)
  (cond
    ((null policy) nil)
    ((eq policy t) :all)
    ((and (symbolp policy) (not (keywordp policy))) :all)
    ((and (%proper-list-p policy)
          (every (lambda (item) (and item (symbolp item))) policy))
     (copy-list policy))
    ((%plist-p policy)
     (cond
       ((eq (getf policy :deny) t) '())
       ((%plist-has-key-p policy :allowed-capabilities)
        (%capability-delegation-list (getf policy :allowed-capabilities)
                                     "Delegation policy allowed-capabilities"))
       ((%plist-has-key-p policy :max-capabilities)
        (%capability-delegation-list (getf policy :max-capabilities)
                                     "Delegation policy max-capabilities"))
       (t :all)))
    (t
     (%capability-delegation-invalid
      (format nil "Delegation policy must be NIL, T, a symbol, a capability list, or a plist, got ~S."
              policy)))))

(defun effective-delegated-capabilities (parent-capabilities delegation-policy
                                         target-capabilities)
  "Return the effective delegated capabilities.

Effective child capabilities are the intersection of PARENT-CAPABILITIES,
DELEGATION-POLICY, and TARGET-CAPABILITIES, preserving parent order."
  (let* ((parent (%capability-delegation-list parent-capabilities
                                              "Parent capabilities"))
         (target (%capability-delegation-list target-capabilities
                                              "Target agent capabilities"))
         (allowed (%capability-delegation-policy-allowed delegation-policy)))
    (remove-if-not
     (lambda (capability)
       (and (member capability target :test #'eq)
            (or (eq allowed :all)
                (member capability allowed :test #'eq))))
     parent)))

(defun check-capability-delegation (requested-capabilities parent-capabilities
                                    delegation-policy target-capabilities
                                    &key agent-id)
  "Validate requested delegated capabilities against the effective grant.

Signals DELEGATION-DENIED when any requested capability is not delegated.
Returns the effective capability list."
  (let* ((requested (%capability-delegation-list requested-capabilities
                                                 "Requested capabilities"))
         (effective (effective-delegated-capabilities
                     parent-capabilities delegation-policy target-capabilities)))
    (dolist (capability requested)
      (unless (member capability effective :test #'eq)
        (error 'delegation-denied
               :agent-id agent-id
               :requested-capabilities (copy-list requested)
               :reason (format nil "Capability ~S is not within the delegated capability scope."
                               capability))))
    effective))

(defun %tenant-id-p (value)
  (or (and value (symbolp value))
      (%orchestration-non-empty-string-p value)))

(defun %tenant-value-equal-p (left right)
  (or (equal left right)
      (and (stringp left) (stringp right) (string-equal left right))
      (and (symbolp left) (stringp right) (string-equal (symbol-name left) right))
      (and (stringp left) (symbolp right) (string-equal left (symbol-name right)))))

(defun tenant-isolation-allowed-p (source-tenant target-tenant)
  "Return true when an operation across SOURCE-TENANT and TARGET-TENANT is allowed."
  (or (null source-tenant)
      (null target-tenant)
      (%tenant-value-equal-p source-tenant target-tenant)))

(defun authorize-tenant-isolation (source-tenant target-tenant
                                   &key condition-maker context)
  "Validate tenant isolation, signaling a fail-closed condition when crossed.

CONDITION-MAKER is a function of a reason string; the default signals
DELEGATION-DENIED. Returns true when allowed."
  (when (and source-tenant
             (not (%tenant-id-p source-tenant)))
    (error 'delegation-denied
           :reason (format nil "Source tenant id must be NIL, a symbol, or non-empty string, got ~S."
                           source-tenant)))
  (when (and target-tenant
             (not (%tenant-id-p target-tenant)))
    (error 'delegation-denied
           :reason (format nil "Target tenant id must be NIL, a symbol, or non-empty string, got ~S."
                           target-tenant)))
  (unless (tenant-isolation-allowed-p source-tenant target-tenant)
    (let ((reason (format nil "Tenant isolation violation: ~S cannot access ~S."
                          source-tenant target-tenant)))
      (if condition-maker
          (funcall condition-maker reason)
          (error 'delegation-denied :reason reason :context context))))
  t)

(defun %selection-task-tenant (task)
  (cond
    ((typep task 'task-record)
     (or (getf (task-metadata task) :tenant-id)
         (getf (task-metadata task) :identity-tenant-id)))
    ((%plist-p task)
     (or (getf task :tenant-id)
         (getf task :identity-tenant-id)
         (getf (getf task :metadata) :tenant-id)))
    (t nil)))
