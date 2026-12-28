(in-package #:ailh-security)

(defparameter +security-policy-event-type+ :security/policy
  "Cascade event type used to intercept policy evaluation.

Event data contains :MANAGER and :REQUEST; the event context value starts as
the SECURITY-REQUEST. Listeners may call NEXT and transform the POLICY-DECISION
or return a decision/plist early to short-circuit evaluation.")

(defparameter +security-approval-event-type+ :security/approval
  "Cascade event type used to intercept approval resolution.

Event data contains :CORRELATION-ID, :REQUEST (a SECURITY-APPROVAL-REQUEST),
:METADATA, and :DECISION. The event context value starts as the approval request
and ends as a plist (:APPROVED-P ... :REASON ... :TIMED-OUT-P ...).")

(register-event-type
 (current-event-catalog)
 :type +security-policy-event-type+
 :version 1
 :dispatch-mode :cascade
 :payload-schema '(:plist :allow-unknown-p t
                   :fields ((:manager :any :required-p t)
                            (:request :any :required-p t)))
 :metadata '(:category :kernel-event :owner :security :key-event-p t)
 :replace t)

(register-event-type
 (current-event-catalog)
 :type +security-approval-event-type+
 :version 1
 :dispatch-mode :cascade
 :payload-schema '(:plist :allow-unknown-p t
                   :fields ((:correlation-id (:or :string :keyword :null)
                             :required-p t)
                            (:request :any :required-p t)
                            (:metadata :plist :required-p t)
                            (:decision :any :required-p t)))
 :metadata '(:category :kernel-event :owner :security :key-event-p t)
 :replace t)

;;; Validation helpers

(defun %security-invalid (condition-type reason)
  (error condition-type :reason reason))

(defun %proper-plist-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))
       (evenp (length value))
       (loop for (key nil) on value by #'cddr
             always (keywordp key))))

(defun %non-empty-string-p (value)
  (and (stringp value) (plusp (length value))))

(defun %valid-policy-id-p (value)
  (or (keywordp value)
      (and (symbolp value) value)
      (and (stringp value) (plusp (length value)))))

;;; Principal

(defclass security-principal ()
  ((id :initarg :id
       :reader security-principal-id)
   (kind :initarg :kind
         :initform :agent
         :reader security-principal-kind)
   (attributes :initarg :attributes
               :initform nil
               :reader security-principal-attributes))
  (:documentation "Stable authorization subject for a security policy request.

RFC-0023 extension seam: identity, tenant, and trust layers should resolve and
verify subjects before constructing this principal (using KIND/ATTRIBUTES or a
future principal subtype). Identity proves the subject; this class carries no
permissions or trust score, and execution adapters must never resolve identity."))

(defmethod initialize-instance :after ((principal security-principal) &key)
  (unless (or (keywordp (security-principal-id principal))
              (and (security-principal-id principal)
                   (symbolp (security-principal-id principal)))
              (%non-empty-string-p (security-principal-id principal)))
    (%security-invalid 'invalid-security-request
                       "Security principal id must be a keyword, symbol, or non-empty string."))
  (unless (and (security-principal-kind principal)
               (symbolp (security-principal-kind principal)))
    (%security-invalid 'invalid-security-request
                       "Security principal kind must be a non-nil symbol."))
  (unless (or (null (security-principal-attributes principal))
              (%proper-plist-p (security-principal-attributes principal)))
    (%security-invalid 'invalid-security-request
                       "Security principal attributes must be NIL or a property list.")))

(defun make-security-principal (&key id (kind :agent) attributes)
  "Create a validated SECURITY-PRINCIPAL."
  (make-instance 'security-principal
                 :id id
                 :kind kind
                 :attributes (copy-tree attributes)))

;;; Request

(defclass security-request ()
  ((principal :initarg :principal
              :initform nil
              :reader security-request-principal)
   (action :initarg :action
           :reader security-request-action)
   (resource :initarg :resource
             :initform nil
             :reader security-request-resource)
   (context :initarg :context
            :initform nil
            :reader security-request-context)
   (tool-id :initarg :tool-id
            :initform nil
            :reader security-request-tool-id)
   (permission :initarg :permission
               :initform nil
               :reader security-request-permission)
   (sandbox-policy :initarg :sandbox-policy
                   :initform nil
                   :reader security-request-sandbox-policy)
   (risk-level :initarg :risk-level
               :initform nil
               :reader security-request-risk-level)
   (requires-approval-p :initarg :requires-approval-p
                        :initform nil
                        :reader security-request-requires-approval-p)
   (metadata :initarg :metadata
             :initform nil
             :reader security-request-metadata))
  (:documentation "One security policy evaluation request.

ACTION is a keyword such as :TOOL-CALL, :FILESYSTEM-READ, :FILESYSTEM-WRITE,
:PROCESS-EXECUTE, :NETWORK, :TERMINAL, :BROWSER, :COMPUTER, or :WORKTREE.
RESOURCE is the target object/path/program/URL/tool id. CONTEXT is opaque to
the security package and may carry an execution context or runtime context.

RFC-0023 extension seam: future tenant context, authentication context,
delegation chain, or trust evidence should be validated before authorization
and carried through METADATA or a future request subtype. It must not bypass
AUTHORIZE-SECURITY-REQUEST or be evaluated inside execution adapters."))

(defmethod initialize-instance :after ((request security-request) &key)
  (unless (and (security-request-action request)
               (symbolp (security-request-action request)))
    (%security-invalid 'invalid-security-request
                       "Security request action must be a non-nil symbol."))
  (when (security-request-principal request)
    (unless (typep (security-request-principal request) 'security-principal)
      (%security-invalid 'invalid-security-request
                         "Security request principal must be NIL or a SECURITY-PRINCIPAL.")))
  (when (security-request-tool-id request)
    (unless (and (symbolp (security-request-tool-id request))
                 (security-request-tool-id request))
      (%security-invalid 'invalid-security-request
                         "Security request tool id must be NIL or a non-nil symbol.")))
  (let ((risk-level (security-request-risk-level request)))
    (unless (or (null risk-level)
                (member risk-level '(:low :medium :high :critical) :test #'eq))
      (%security-invalid 'invalid-security-request
                         (format nil "Security request risk-level must be NIL or one of :LOW, :MEDIUM, :HIGH, :CRITICAL, got ~S."
                                 risk-level))))
  (unless (member (security-request-requires-approval-p request) '(t nil) :test #'eq)
    (%security-invalid 'invalid-security-request
                       "Security request :REQUIRES-APPROVAL-P must be T or NIL."))
  (unless (or (null (security-request-metadata request))
              (%proper-plist-p (security-request-metadata request)))
    (%security-invalid 'invalid-security-request
                       "Security request metadata must be NIL or a property list."))
  (setf (slot-value request 'metadata)
        (copy-tree (security-request-metadata request))))

(defun make-security-request (&key principal action resource context tool-id permission
                                  sandbox-policy risk-level requires-approval-p metadata)
  "Create a validated SECURITY-REQUEST."
  (make-instance 'security-request
                 :principal principal
                 :action action
                 :resource resource
                 :context context
                 :tool-id tool-id
                 :permission permission
                 :sandbox-policy sandbox-policy
                 :risk-level risk-level
                 :requires-approval-p requires-approval-p
                 :metadata metadata))

(defun security-request-data (request)
  "Return a safe plist representation of REQUEST."
  (check-type request security-request)
  (list :principal (let ((principal (security-request-principal request)))
                     (and principal
                          (list :id (security-principal-id principal)
                                :kind (security-principal-kind principal)
                                :attributes
                                (copy-tree (security-principal-attributes principal)))))
        :action (security-request-action request)
        :resource (copy-tree (security-request-resource request))
        :tool-id (security-request-tool-id request)
        :risk-level (security-request-risk-level request)
        :requires-approval-p (security-request-requires-approval-p request)
        :metadata (copy-tree (security-request-metadata request))))

;;; Policy decisions

(defclass policy-decision ()
  ((decision :initarg :decision
             :reader policy-decision-decision)
   (reason :initarg :reason
           :initform nil
           :reader policy-decision-reason)
   (matched-rules :initarg :matched-rules
                  :initform nil
                  :reader policy-decision-matched-rules)
   (obligations :initarg :obligations
                :initform nil
                :reader policy-decision-obligations)
   (approval-required-p :initarg :approval-required-p
                        :initform nil
                        :reader policy-decision-approval-required-p)
   (audit-level :initarg :audit-level
                :initform :standard
                :reader policy-decision-audit-level))
  (:documentation "Authorization decision produced by policy evaluation.

DECISION is :ALLOW, :DENY, :REQUIRE-APPROVAL, :ALLOW-WITH-CONSTRAINTS, or
:INDETERMINATE (fail-closed when critical authorization data is unavailable).
OBLIGATIONS is a property list of constraints (for example :MAX-OUTPUT-BYTES)
that callers may enforce; it never expands permissions.

This is an authorization decision, separate from RFC-0024 governance/oversight:
governance hooks and approval resolution run after policy evaluation and may
only deny, request approval, or narrow constraints. Execution adapters consume
the final decision/constraints and never evaluate authorization or governance."))

(defmethod initialize-instance :after ((decision-object policy-decision) &key)
  (let ((decision (policy-decision-decision decision-object))
        (reason (policy-decision-reason decision-object))
        (matched (policy-decision-matched-rules decision-object))
        (obligations (policy-decision-obligations decision-object))
        (approval (policy-decision-approval-required-p decision-object))
        (audit (policy-decision-audit-level decision-object)))
    (unless (member decision '(:allow :deny :require-approval
                               :allow-with-constraints :indeterminate)
                    :test #'eq)
      (%security-invalid 'invalid-policy-decision
                         (format nil "Decision must be :ALLOW, :DENY, :REQUIRE-APPROVAL, :ALLOW-WITH-CONSTRAINTS, or :INDETERMINATE, got ~S."
                                 decision)))
    (unless (or (null reason) (stringp reason))
      (%security-invalid 'invalid-policy-decision
                         "Decision reason must be NIL or a string."))
    (unless (and (listp matched)
                 (handler-case (progn (length matched) t)
                   (type-error () nil)))
      (%security-invalid 'invalid-policy-decision
                         "Decision matched-rules must be a proper list."))
    (unless (or (null obligations) (%proper-plist-p obligations))
      (%security-invalid 'invalid-policy-decision
                         "Decision obligations must be NIL or a property list."))
    (unless (member approval '(t nil) :test #'eq)
      (%security-invalid 'invalid-policy-decision
                         "Decision :APPROVAL-REQUIRED-P must be T or NIL."))
    (unless (member audit '(:none :standard :elevated) :test #'eq)
      (%security-invalid 'invalid-policy-decision
                         "Decision audit-level must be :NONE, :STANDARD, or :ELEVATED."))
    (setf (slot-value decision-object 'obligations)
          (copy-tree obligations)
          (slot-value decision-object 'approval-required-p)
          (or approval (eq decision :require-approval)))))

(defun make-policy-decision (&key decision reason matched-rules obligations
                                 approval-required-p (audit-level :standard))
  "Create a validated POLICY-DECISION."
  (make-instance 'policy-decision
                 :decision decision
                 :reason reason
                 :matched-rules (copy-list matched-rules)
                 :obligations obligations
                 :approval-required-p approval-required-p
                 :audit-level audit-level))

(defun policy-decision-allowed-p (decision)
  "Return true when DECISION permits execution to proceed now.

:REQUIRE-APPROVAL is not considered allowed until an independent approval flow
has approved it and the policy is re-evaluated."
  (check-type decision policy-decision)
  (member (policy-decision-decision decision)
          '(:allow :allow-with-constraints)
          :test #'eq))

(defun policy-decision-denied-p (decision)
  "Return true when DECISION is an explicit denial or fail-closed indeterminate."
  (check-type decision policy-decision)
  (member (policy-decision-decision decision) '(:deny :indeterminate)
          :test #'eq))

(defun policy-decision-indeterminate-p (decision)
  "Return true when DECISION is :INDETERMINATE and must fail closed."
  (check-type decision policy-decision)
  (eq :indeterminate (policy-decision-decision decision)))

(defun policy-decision-constraint (decision key &optional default)
  "Return constraint KEY from DECISION's obligations plist, or DEFAULT."
  (check-type decision policy-decision)
  (getf (policy-decision-obligations decision) key default))

(defun policy-decision-data (decision)
  "Return a safe plist representation of DECISION."
  (check-type decision policy-decision)
  (list :decision (policy-decision-decision decision)
        :reason (policy-decision-reason decision)
        :matched-rules (copy-list (policy-decision-matched-rules decision))
        :obligations (copy-tree (policy-decision-obligations decision))
        :approval-required-p (policy-decision-approval-required-p decision)
        :audit-level (policy-decision-audit-level decision)))

(defun policy-decision-explanation (decision)
  "Return a deterministic human-readable explanation for DECISION."
  (check-type decision policy-decision)
  (with-output-to-string (stream)
    (format stream "decision=~A reason=~A matched-rules=~S obligations=~S approval-required=~A audit-level=~A"
            (policy-decision-decision decision)
            (or (policy-decision-reason decision) "unspecified")
            (policy-decision-matched-rules decision)
            (policy-decision-obligations decision)
            (policy-decision-approval-required-p decision)
            (policy-decision-audit-level decision))))

;;; Policies

(defclass security-policy ()
  ((id :initarg :id
       :reader security-policy-id)
   (name :initarg :name
         :initform nil
         :reader security-policy-name)
   (priority :initarg :priority
             :initform 0
             :reader security-policy-priority)
   (enabled-p :initarg :enabled-p
              :initform t
              :reader security-policy-enabled-p)
   (function :initarg :function
             :initform nil
             :reader %security-policy-function))
  (:documentation "Named security policy rule evaluated by a SECURITY-MANAGER.

Subclasses may implement APPLY-SECURITY-POLICY directly; function policies are
created with MAKE-SECURITY-POLICY."))

(defmethod initialize-instance :after ((policy security-policy) &key)
  (unless (%valid-policy-id-p (security-policy-id policy))
    (%security-invalid 'invalid-security-policy
                       "Policy id must be a keyword, symbol, or non-empty string."))
  (let ((name (security-policy-name policy)))
    (unless (or (null name) (stringp name))
      (%security-invalid 'invalid-security-policy
                         "Policy name must be NIL or a string.")))
  (unless (integerp (security-policy-priority policy))
    (%security-invalid 'invalid-security-policy
                       "Policy priority must be an integer."))
  (unless (member (security-policy-enabled-p policy) '(t nil) :test #'eq)
    (%security-invalid 'invalid-security-policy
                       "Policy enabled flag must be T or NIL."))
  (let ((function (%security-policy-function policy)))
    (unless (or (null function) (functionp function))
      (%security-invalid 'invalid-security-policy
                         "Policy function must be NIL or a function."))))

(defun make-security-policy (&key id name (priority 0) (enabled-p t) function)
  "Create a validated function-backed SECURITY-POLICY.

FUNCTION is called with (MANAGER REQUEST) and may return NIL, a
POLICY-DECISION, or a decision plist with :DECISION/:REASON/:OBLIGATIONS/... keys."
  (unless (or (null function) (functionp function))
    (%security-invalid 'invalid-security-policy
                       "Policy function must be NIL or a function."))
  (make-instance 'security-policy
                 :id id
                 :name name
                 :priority priority
                 :enabled-p enabled-p
                 :function function))

(defgeneric apply-security-policy (policy manager request)
  (:documentation "Evaluate POLICY for MANAGER/REQUEST.

Returns NIL or a POLICY-DECISION (or a decision plist accepted by
%COERCE-POLICY-DECISION)."))

(defmethod apply-security-policy ((policy security-policy) manager request)
  (let ((function (%security-policy-function policy)))
    (and function (funcall function manager request))))

(defun %policy-matched-rules (source rules)
  (remove-duplicates
   (append (list source)
           (if (listp rules) (copy-list rules) nil))
   :from-end t :test #'equal))

(defun %coerce-policy-decision (value source)
  (cond
    ((null value) nil)
    ((typep value 'policy-decision)
     (make-policy-decision
      :decision (policy-decision-decision value)
      :reason (policy-decision-reason value)
      :matched-rules (%policy-matched-rules source
                                            (policy-decision-matched-rules value))
      :obligations (policy-decision-obligations value)
      :approval-required-p (policy-decision-approval-required-p value)
      :audit-level (policy-decision-audit-level value)))
    ((and (listp value)
          (handler-case (progn (length value) t)
            (type-error () nil)))
     (let ((decision (getf value :decision)))
       (unless decision
         (%security-invalid 'invalid-policy-decision
                            (format nil "Policy ~S returned a plist without :DECISION." source)))
       (make-policy-decision
        :decision decision
        :reason (getf value :reason)
        :matched-rules (%policy-matched-rules source (getf value :matched-rules))
        :obligations (getf value :obligations)
        :approval-required-p (and (getf value :approval-required-p) t)
        :audit-level (or (getf value :audit-level) :standard))))
    (t
     (%security-invalid 'invalid-policy-decision
                        (format nil "Policy ~S returned ~S, expected NIL, a POLICY-DECISION, or a decision plist."
                                source value)))))

;;; Security manager

(defclass security-manager ()
  ((name :initarg :name
         :initform "security-manager"
         :reader security-manager-name)
   (policies :initarg :policies
             :initform nil
             :accessor %security-manager-policies)
   (baseline-function :initarg :baseline-function
                      :initform nil
                      :reader %security-manager-baseline-function)
   (event-bus :initarg :event-bus
                   :initform nil
                   :accessor %security-manager-event-bus)
   (pipeline-service :initform nil
                     :accessor %security-manager-pipeline-service)
   (capabilities :initform (make-hash-table :test #'equal)
                 :reader %security-manager-capabilities)
   (capability-order :initform nil
                     :accessor %security-manager-capability-order)
   (capability-listeners :initform nil
                         :accessor %security-manager-capability-listeners)
   (lock :initform (make-lock :name "security-manager")
         :reader %security-manager-lock))
  (:documentation "Central authorization policy manager evaluating ordered policies and baseline restrictions.

RFC-0023 authorization extension seam: future identity-, tenant-, role-, or
trust-aware authorization engines compose through SECURITY-POLICY callbacks or
a future manager subtype while keeping this protocol free of concrete identity
or trust dependencies. RFC-0024 governance/risk/oversight is deliberately not
implemented here; it attaches through SECURITY-GOVERNANCE-HOOK,
SECURITY-APPROVAL-HOOK, and audit sinks after authorization."))

(defmethod initialize-instance :after ((manager security-manager) &key)
  (unless (%non-empty-string-p (security-manager-name manager))
    (%security-invalid 'invalid-security-policy
                       "Security manager name must be a non-empty string."))
  (when (and (%security-manager-baseline-function manager)
             (not (functionp (%security-manager-baseline-function manager))))
    (%security-invalid 'invalid-security-policy
                       "Security manager baseline function must be NIL or a function.")))

(defun make-security-manager (&key (name "security-manager") policies baseline-function
                                        event-bus)
  "Create a SECURITY-MANAGER with optional initial POLICIES.

EVENT-BUS, when supplied, enables :SECURITY/POLICY cascade interception
through the kernel event chain."
  (unless (listp policies)
    (%security-invalid 'invalid-security-policy
                       "Security manager policies must be a list."))
  (dolist (policy policies)
    (unless (typep policy 'security-policy)
      (%security-invalid 'invalid-security-policy
                         (format nil "Security policy must be a SECURITY-POLICY, got ~S."
                                 policy))))
  (when (and event-bus (not (typep event-bus 'event-bus)))
    (%security-invalid 'invalid-security-policy
                       (format nil "Security manager event bus must be NIL or an EVENT-BUS, got ~S."
                               event-bus)))
  (make-instance 'security-manager
                 :name name
                 :policies (copy-list policies)
                 :baseline-function baseline-function
                 :event-bus event-bus))

(defun security-manager-policies (manager)
  "Return MANAGER's enabled policies ordered by descending priority."
  (check-type manager security-manager)
  (with-lock ((%security-manager-lock manager))
    (stable-sort (remove-if-not #'security-policy-enabled-p
                                (copy-list (%security-manager-policies manager)))
                 #'> :key #'security-policy-priority)))

(defun find-policy (manager policy-id)
  "Return POLICY-ID's policy in MANAGER, or NIL."
  (check-type manager security-manager)
  (with-lock ((%security-manager-lock manager))
    (find policy-id (%security-manager-policies manager)
          :key #'security-policy-id :test #'equal)))

(defun register-policy (manager policy &key replace)
  "Register POLICY in MANAGER, replacing same-id policy when REPLACE is true."
  (check-type manager security-manager)
  (check-type policy security-policy)
  (with-lock ((%security-manager-lock manager))
    (let* ((id (security-policy-id policy))
           (existing (find id (%security-manager-policies manager)
                           :key #'security-policy-id :test #'equal)))
      (when (and existing (not replace))
        (%security-invalid 'invalid-security-policy
                           (format nil "Security policy ~S is already registered." id)))
      (if existing
          (setf (%security-manager-policies manager)
                (mapcar (lambda (candidate)
                          (if (equal (security-policy-id candidate) id)
                              policy
                              candidate))
                        (%security-manager-policies manager)))
          (setf (%security-manager-policies manager)
                (append (%security-manager-policies manager) (list policy)))))
    policy))

(defun remove-policy (manager policy-id)
  "Remove POLICY-ID from MANAGER and return true when removed."
  (check-type manager security-manager)
  (with-lock ((%security-manager-lock manager))
    (let ((before (length (%security-manager-policies manager))))
      (setf (%security-manager-policies manager)
            (remove policy-id (%security-manager-policies manager)
                    :key #'security-policy-id :test #'equal))
      (< (length (%security-manager-policies manager)) before))))

(defun %baseline-policy-decision (manager request)
  (let ((function (%security-manager-baseline-function manager)))
    (if function
        (%coerce-policy-decision (funcall function manager request) :baseline)
        (let ((action (security-request-action request))
              (risk (security-request-risk-level request))
              (requires-approval (security-request-requires-approval-p request)))
          (cond
            ((and (eq action :tool-call)
                  (or requires-approval
                      (member risk '(:high :critical) :test #'eq)))
             (make-policy-decision
              :decision :require-approval
              :reason "High-risk or approval-requiring tool call requires independent approval."
              :matched-rules '(:risk-baseline)
              :approval-required-p t
              :audit-level :elevated))
            (t
             (make-policy-decision
              :decision :allow
              :reason "Default baseline allows request; capability boundaries enforce detailed checks."
              :matched-rules '(:baseline)
              :audit-level :standard)))))))

(defun %combine-policy-decisions (decisions)
  (let* ((real (remove-if #'null decisions))
         (decision-rank (lambda (decision)
                          (case (policy-decision-decision decision)
                            (:deny 5)
                            (:indeterminate 4)
                            (:require-approval 3)
                            (:allow-with-constraints 2)
                            (:allow 1)
                            (otherwise 0))))
         (winner (first (sort (copy-list real)
                              #'> :key decision-rank)))
         (obligations '())
         (matched '())
         (approval nil)
         (audit :none))
    (dolist (decision real)
      (setf matched (append matched (policy-decision-matched-rules decision))
            obligations (append obligations (policy-decision-obligations decision))
            approval (or approval (policy-decision-approval-required-p decision))
            audit (case (policy-decision-audit-level decision)
                    (:elevated :elevated)
                    (:standard (if (eq audit :elevated) :elevated :standard))
                    (otherwise audit))))
    (when (null winner)
      (setf winner (make-policy-decision :decision :allow
                                         :reason "No policy matched; default allow."
                                         :matched-rules '(:default)
                                         :audit-level :standard)))
    (make-policy-decision
     :decision (policy-decision-decision winner)
     :reason (policy-decision-reason winner)
     :matched-rules (remove-duplicates matched :test #'equal)
     :obligations obligations
     :approval-required-p approval
     :audit-level audit)))

(defun combine-policy-decisions (decisions)
  "Combine policy DECISIONS with restrictive precedence (deny > approval > constraints > allow)."
  (%combine-policy-decisions decisions))

(defgeneric evaluate-policy (engine request)
  (:documentation "Evaluate REQUEST against security ENGINE and return a POLICY-DECISION.

The default SECURITY-MANAGER method combines baseline and enabled policies;
restrictive decisions (:DENY, :REQUIRE-APPROVAL) take precedence over permissive
decisions, and obligations are merged without expanding authorization."))

(defun %evaluate-policy-direct (manager request)
  (let ((decisions (list (%baseline-policy-decision manager request))))
    (dolist (policy (security-manager-policies manager))
      (push (%coerce-policy-decision
             (apply-security-policy policy manager request)
             (security-policy-id policy))
            decisions))
    (%combine-policy-decisions (nreverse decisions))))

(defmethod evaluate-policy ((manager security-manager) request)
  (check-type request security-request)
  (let ((registry (%security-manager-event-bus manager)))
    (if registry
        (let* ((event (make-runtime-event
                       +security-policy-event-type+
                       :data (list :manager manager :request request)))
               (context (dispatch-event
                         registry event
                         :mode :cascade
                         :value request
                         :continuation
                         (lambda ()
                           (%evaluate-policy-direct manager request)))))
          (or (%coerce-policy-decision (event-context-value context)
                                       :policy-event-chain)
              (make-policy-decision
               :decision :deny
               :reason "Policy event chain returned no decision."
               :matched-rules (list :policy-event-chain))))
        (%evaluate-policy-direct manager request))))

(defgeneric explain-policy-decision (engine &optional decision)
  (:documentation "Return a human-readable explanation of DECISION for ENGINE.

ENGINE may be a SECURITY-MANAGER (or NIL) with DECISION, or DECISION itself
when called with a single argument."))

(defmethod explain-policy-decision ((manager security-manager) &optional decision)
  (declare (ignore manager))
  (check-type decision policy-decision)
  (policy-decision-explanation decision))

(defmethod explain-policy-decision ((manager null) &optional decision)
  (declare (ignore manager))
  (check-type decision policy-decision)
  (policy-decision-explanation decision))

(defmethod explain-policy-decision ((decision policy-decision) &optional ignored)
  (declare (ignore ignored))
  (policy-decision-explanation decision))

(defun default-security-manager ()
  "Return a fresh default SECURITY-MANAGER with no custom policies."
  (make-security-manager :name "default-security-manager"))

(defun security-manager-with-policies (policies &key (name "security-manager"))
  "Return a fresh SECURITY-MANAGER containing POLICIES."
  (make-security-manager :name name :policies policies))

;;; Context injection

(defun install-security-manager (context manager)
  "Install MANAGER as CONTEXT's :SECURITY-MANAGER service and return MANAGER."
  (check-type context context)
  (check-type manager security-manager)
  (context-install-service context :security-manager manager)
  manager)

(defun context-security-manager (context)
  "Return the SECURITY-MANAGER resolved for CONTEXT.
Signal SECURITY-MANAGER-MISSING when no manager is available."
  (check-type context context)
  (multiple-value-bind (manager found-p)
      (context-resolve-service context :security-manager)
    (cond
      ((not found-p) (error 'security-manager-missing))
      ((typep manager 'security-manager) manager)
      (t
       (error 'invalid-security-policy
              :reason (format nil "Context security manager must be a SECURITY-MANAGER, got ~S."
                              manager))))))

(defun install-default-security-manager (context)
  "Standalone helper installing and returning a fresh default SECURITY-MANAGER in CONTEXT."
  (check-type context context)
  (install-security-manager context (default-security-manager)))

(defmethod definition-descriptor-of ((policy security-policy))
  (make-definition-descriptor
   :id (security-policy-id policy)
   :kind :policy
   :version +definition-default-version+
   :schema :security-policy-v1
   :source :builtin
   :owner :security
   :status (if (security-policy-enabled-p policy) :active :disabled)
   :metadata nil
   :content (list :id (security-policy-id policy)
                  :name (security-policy-name policy)
                  :priority (security-policy-priority policy)
                  :enabled-p (security-policy-enabled-p policy)
                  :function-p (not (null (%security-policy-function policy))))))
