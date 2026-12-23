(in-package #:ailh-security)

(defun %security-approval-non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %security-hook-callable (value)
  (cond
    ((functionp value) value)
    ((and (symbolp value) (fboundp value)) (symbol-function value))
    (t nil)))

(defclass security-approval-request ()
  ((request :initarg :request
            :reader security-approval-request-request)
   (decision :initarg :decision
             :reader security-approval-request-decision)
   (context :initarg :context
            :initform nil
            :reader security-approval-request-context)
   (metadata :initarg :metadata
             :initform nil
             :reader security-approval-request-metadata)
   (correlation-id :initarg :correlation-id
                   :initform nil
                   :reader security-approval-request-correlation-id))
  (:documentation "Domain-neutral request passed to a SECURITY-APPROVAL-HOOK.

REQUEST carries the original SECURITY-REQUEST, DECISION is the policy decision
that required approval, and METADATA is opaque caller context (for example tool
or workflow correlation fields).

RFC-0018 extension seam: future human-oversight, approval-manager, dual-control,
and separation-of-duties flows receive this object and bind decisions to the
immutable request/correlation context. Approval resolves only an approval
requirement and never replaces identity, capability, or authorization checks."))

(defmethod initialize-instance :after ((request security-approval-request) &key)
  (unless (typep (security-approval-request-request request) 'security-request)
    (error 'invalid-security-approval-hook
           :reason "Security approval request :REQUEST must be a SECURITY-REQUEST."))
  (unless (typep (security-approval-request-decision request) 'policy-decision)
    (error 'invalid-security-approval-hook
           :reason "Security approval request :DECISION must be a POLICY-DECISION."))
  (unless (or (null (security-approval-request-metadata request))
              (%proper-plist-p (security-approval-request-metadata request)))
    (error 'invalid-security-approval-hook
           :reason "Security approval request metadata must be NIL or a property list."))
  (let ((correlation (security-approval-request-correlation-id request)))
    (unless (or (null correlation)
                (%security-approval-non-empty-string-p correlation))
      (error 'invalid-security-approval-hook
             :reason "Security approval request correlation-id must be NIL or a non-empty string.")))
  (setf (slot-value request 'metadata)
        (copy-tree (security-approval-request-metadata request))))

(defun make-security-approval-request (&key request decision context metadata
                                            correlation-id)
  "Create a validated SECURITY-APPROVAL-REQUEST."
  (make-instance 'security-approval-request
                 :request request
                 :decision decision
                 :context context
                 :metadata metadata
                 :correlation-id correlation-id))

(defclass security-approval-hook ()
  ()
  (:documentation "Base protocol class for centralized human or automated approval resolution.

RFC-0018 extension seam: future approval managers, human-oversight sessions, and
durable approval workflows implement this hook (or bridge workflow/control
durable approvals) after a policy decision requires approval. Approval must not
grant permissions or bypass capability/authorization validation; execution
adapters must neither implement nor call approval hooks directly."))

(defgeneric request-security-approval (hook request)
  (:documentation "Resolve REQUEST through HOOK and return (values APPROVED-P REASON).

APPROVED-P must be true for execution to proceed; any failure, timeout, or
non-true value fails closed in the security decision pipeline."))

(defmethod request-security-approval ((hook security-approval-hook) request)
  (declare (ignore hook request))
  (error 'invalid-security-approval-hook
         :reason "Approval hook does not implement REQUEST-SECURITY-APPROVAL."))

(defclass function-security-approval-hook (security-approval-hook)
  ((function :initarg :function
             :reader function-security-approval-hook-function))
  (:documentation "SECURITY-APPROVAL-HOOK delegating to a function of one SECURITY-APPROVAL-REQUEST."))

(defun make-function-security-approval-hook (function)
  "Create a function-backed SECURITY-APPROVAL-HOOK."
  (let ((callable (%security-hook-callable function)))
    (unless callable
      (error 'invalid-security-approval-hook
             :reason (format nil "Approval hook must be a function or fbound symbol, got ~S."
                             function)))
    (make-instance 'function-security-approval-hook :function callable)))

(defmethod request-security-approval ((hook function-security-approval-hook) request)
  (funcall (function-security-approval-hook-function hook) request))

(defun normalize-security-approval-hook (hook)
  "Return HOOK normalized to NIL or a SECURITY-APPROVAL-HOOK."
  (cond
    ((null hook) nil)
    ((typep hook 'security-approval-hook) hook)
    ((%security-hook-callable hook) (make-function-security-approval-hook hook))
    (t
     (error 'invalid-security-approval-hook
            :reason (format nil "Approval hook must be NIL, a SECURITY-APPROVAL-HOOK, a function, or an fbound symbol, got ~S."
                            hook)))))

(defclass security-governance-hook ()
  ((id :initarg :id
       :initform nil
       :reader security-governance-hook-id))
  (:documentation "Base protocol class for centralized post-authorization governance hooks.

RFC-0018 extension seam: future governance planes (risk classification,
behavior boundaries, policy lifecycle/versioning, production governance,
emergency control, and oversight policies) plug into these ordered hooks after
policy authorization and before approval/execution. They receive the request,
decision, and correlation id and may return NIL/T, a POLICY-DECISION, or a
decision plist to deny, require approval, or narrow constraints; they must not
expand authorization or live inside execution adapters."))

(defun %normalize-governance-id (id fallback)
  (let ((value (or id fallback)))
    (unless (or (keywordp value)
                (and value (symbolp value))
                (%security-approval-non-empty-string-p value))
      (error 'invalid-security-pipeline
             :reason (format nil "Governance hook id must be NIL, a non-nil symbol, or a non-empty string, got ~S."
                             id)))
    value))

(defgeneric apply-security-governance-hook (hook request decision
                                                      &key context metadata correlation-id)
  (:documentation "Evaluate one governance HOOK after policy authorization.

Returns NIL/T, a POLICY-DECISION, or a decision plist. Restrictive decisions
are combined into the centralized decision; a denial stops later hooks. Errors
fail closed and are re-signaled after audit recording."))

(defmethod apply-security-governance-hook ((hook security-governance-hook) request
                                          decision &key context metadata correlation-id)
  (declare (ignore hook request decision context metadata correlation-id))
  (error 'invalid-security-pipeline
         :reason "Governance hook does not implement APPLY-SECURITY-GOVERNANCE-HOOK."))

(defclass function-security-governance-hook (security-governance-hook)
  ((function :initarg :function
             :reader function-security-governance-hook-function))
  (:documentation "GOVERNANCE hook delegating to a function of one info property list."))

(defun make-function-security-governance-hook (id function)
  "Create a function-backed SECURITY-GOVERNANCE-HOOK identified by ID."
  (let ((callable (%security-hook-callable function))
        (hook-id (%normalize-governance-id id :governance)))
    (unless callable
      (error 'invalid-security-pipeline
             :reason (format nil "Governance hook must be a function or fbound symbol, got ~S."
                             function)))
    (make-instance 'function-security-governance-hook
                   :id hook-id
                   :function callable)))

(defmethod apply-security-governance-hook ((hook function-security-governance-hook)
                                           request decision
                                           &key context metadata correlation-id)
  (funcall (function-security-governance-hook-function hook)
           (list :hook-id (security-governance-hook-id hook)
                 :request request
                 :decision decision
                 :context context
                 :metadata metadata
                 :correlation-id correlation-id)))

(defun normalize-security-governance-hooks (hooks)
  "Return HOOKS normalized to a list of SECURITY-GOVERNANCE-HOOK instances."
  (unless (listp hooks)
    (error 'invalid-security-pipeline
           :reason (format nil "Governance hooks must be a list, got ~S."
                           hooks)))
  (let ((normalized '())
        (index 0))
    (dolist (hook hooks (nreverse normalized))
      (incf index)
      (cond
        ((typep hook 'security-governance-hook)
         (push hook normalized))
        ((%security-hook-callable hook)
         (push (make-function-security-governance-hook
                (intern (format nil "GOVERNANCE-~D" index) :keyword)
                hook)
               normalized))
        (t
         (error 'invalid-security-pipeline
                :reason (format nil "Governance hook must be a function or SECURITY-GOVERNANCE-HOOK, got ~S."
                                hook)))))))
