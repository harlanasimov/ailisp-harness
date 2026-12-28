(in-package #:ailh-security)

;;; Security capability model and lifecycle

(defun %capability-fail (type capability-id reason)
  (error type :capability-id capability-id :reason reason))

(defun %proper-list-p (value)
  (and (listp value)
       (handler-case (progn (length value) t)
         (type-error () nil))))

(defun %capability-id-p (value)
  (or (keywordp value)
      (and value (symbolp value))
      (%non-empty-string-p value)))

(defun %capability-principal-id (value description)
  (cond
    ((typep value 'security-principal) (security-principal-id value))
    ((%capability-id-p value) value)
    (t (%security-invalid 'capability-invalid
                          (format nil "~A must be a principal or capability id, got ~S."
                                  description value)))))

(defun %capability-resource-p (value)
  (or (%capability-id-p value)
      (and (%proper-list-p value)
           value
           (every #'%capability-id-p value))))

(defun %normalize-capability-actions (value)
  (let ((actions (if (listp value) value (list value))))
    (unless (and (%proper-list-p actions)
                 actions
                 (every #'%capability-id-p actions))
      (%security-invalid 'capability-invalid
                         (format nil "Capability actions must be a non-empty list of identifiers, got ~S."
                                 value)))
    (copy-list actions)))

(defun %capability-safe-data-p (value)
  (cond
    ((member value '(t nil) :test #'eq) t)
    ((or (numberp value) (stringp value) (symbolp value) (characterp value)) t)
    ((consp value)
     (and (%proper-list-p value)
          (every #'%capability-safe-data-p value)))
    (t nil)))

(defun %normalize-capability-constraints (value description)
  (unless (or (null value) (%proper-plist-p value))
    (%security-invalid 'capability-invalid
                       (format nil "~A must be NIL or a property list, got ~S."
                               description value)))
  (unless (or (null value) (%capability-safe-data-p value))
    (%security-invalid 'capability-invalid
                       (format nil "~A must contain safe data values, got ~S."
                               description value)))
  (copy-tree value))

(defun %normalize-capability-delegation-policy (value)
  (unless (or (null value) (%proper-plist-p value))
    (%security-invalid 'capability-invalid
                       (format nil "Capability delegation-policy must be NIL or a property list, got ~S."
                               value)))
  (when value
    (let ((allowed (getf value :allowed :missing))
          (delegable (getf value :delegable :missing))
          (max-depth (getf value :max-depth :missing))
          (actions (getf value :actions :missing)))
      (unless (or (eq allowed :missing) (member allowed '(t nil) :test #'eq))
        (%security-invalid 'capability-invalid
                           "Capability delegation-policy :allowed must be T or NIL."))
      (unless (or (eq delegable :missing) (member delegable '(t nil) :test #'eq))
        (%security-invalid 'capability-invalid
                           "Capability delegation-policy :delegable must be T or NIL."))
      (unless (or (eq max-depth :missing)
                  (and (integerp max-depth) (>= max-depth 0)))
        (%security-invalid 'capability-invalid
                           "Capability delegation-policy :max-depth must be a non-negative integer."))
      (unless (or (eq actions :missing)
                  (and (%proper-list-p actions)
                       actions
                       (every #'%capability-id-p actions)))
        (%security-invalid 'capability-invalid
                           "Capability delegation-policy :actions must be a non-empty list of identifiers."))))
  (copy-tree value))

(defparameter +capability-revocation-policies+
  '(:prevent-new :cancel-active :terminate-active)
  "Supported revocation effects on already-running executions.")

(defun %normalize-capability-revocation-policy (value &optional (default :prevent-new))
  (let ((policy (or value default)))
    (unless (member policy +capability-revocation-policies+ :test #'eq)
      (%security-invalid 'capability-invalid
                         (format nil "Capability revocation-policy must be one of ~S, got ~S."
                                 +capability-revocation-policies+ value)))
    policy))

(defun %capability-context-constraints (constraints session-id task-id agent-id)
  (let ((result (copy-tree constraints)))
    (when session-id
      (setf (getf result :session-id) session-id))
    (when task-id
      (setf (getf result :task-id) task-id))
    (when agent-id
      (setf (getf result :agent-id) agent-id))
    result))

(defclass capability ()
  ((id :initarg :id :reader capability-id)
   (issuer :initarg :issuer :reader capability-issuer)
   (subject :initarg :subject :reader capability-subject)
   (resource :initarg :resource :reader capability-resource)
   (actions :initarg :actions :reader %capability-actions)
   (constraints :initarg :constraints :initform nil :reader %capability-constraints)
   (issued-at :initarg :issued-at :reader capability-issued-at)
   (expires-at :initarg :expires-at :initform nil :reader capability-expires-at)
   (delegation-policy :initarg :delegation-policy :initform nil
                      :reader %capability-delegation-policy)
   (parent-id :initarg :parent-id :initform nil :reader capability-parent-id)
   (revocation-id :initarg :revocation-id :initform nil :reader capability-revocation-id)
   (revoked-p :initform nil :accessor %capability-revoked-p)
   (revoked-at :initform nil :accessor %capability-revoked-at)
   (revocation-reason :initform nil :accessor %capability-revocation-reason)
   (revocation-policy :initarg :revocation-policy :initform :prevent-new
                      :accessor %capability-revocation-policy)
   (metadata :initarg :metadata :initform nil :reader %capability-metadata)
   (lock :initform (make-lock :name "security-capability")
         :reader %capability-lock))
  (:documentation "Issued authorization credential bound to subject, resource, actions, constraints, expiry, delegation policy, and revocation state.

RFC-0023 extension seam: future tenant, issuer, delegation-chain, and signed or
persistent capability adapters may populate/validate these fields, but a
capability remains a finite authorization credential whose delegation only
narrows scope. Trust evaluation is separate from capability validity, approval
cannot expand a capability, and execution adapters only validate/forward
capability tokens through the security protocol."))

(defmethod initialize-instance :after ((capability capability) &key)
  (let ((id (capability-id capability))
        (issuer (capability-issuer capability))
        (subject (%capability-principal-id (capability-subject capability)
                                          "Capability subject"))
        (resource (capability-resource capability))
        (actions (%normalize-capability-actions (%capability-actions capability)))
        (issued-at (capability-issued-at capability))
        (expires-at (capability-expires-at capability)))
    (unless (%capability-id-p id)
      (%security-invalid 'capability-invalid "Capability id must be a keyword, symbol, or non-empty string."))
    (unless (%capability-id-p issuer)
      (%security-invalid 'capability-invalid "Capability issuer must be a keyword, symbol, or non-empty string."))
    (unless (%capability-resource-p resource)
      (%security-invalid 'capability-invalid "Capability resource must be an identifier or list of identifiers."))
    (unless (and (realp issued-at) (not (minusp issued-at)))
      (%security-invalid 'capability-invalid "Capability issued-at must be a non-negative real."))
    (unless (or (null expires-at) (and (realp expires-at) (not (minusp expires-at))))
      (%security-invalid 'capability-invalid "Capability expires-at must be NIL or a non-negative real."))
    (unless (or (null (capability-parent-id capability))
                (%capability-id-p (capability-parent-id capability)))
      (%security-invalid 'capability-invalid "Capability parent-id must be NIL or a valid identifier."))
    (unless (or (null (capability-revocation-id capability))
                (%capability-id-p (capability-revocation-id capability)))
      (%security-invalid 'capability-invalid "Capability revocation-id must be NIL or a valid identifier."))
    (%normalize-capability-constraints (capability-constraints capability) "Capability constraints")
    (%normalize-capability-delegation-policy (capability-delegation-policy capability))
    (%normalize-capability-revocation-policy (%capability-revocation-policy capability))
    (%normalize-capability-constraints (capability-metadata capability) "Capability metadata")
    (with-lock ((%capability-lock capability))
      (setf (slot-value capability 'actions) actions
            (slot-value capability 'subject) subject))))

(defun %capability-audience-p (value)
  (or (%capability-id-p value)
      (and (%proper-list-p value)
           value
           (every #'%capability-id-p value))))

(defun %capability-with-audience (constraints audience)
  (cond
    ((null audience) constraints)
    ((not (%capability-audience-p audience))
     (%security-invalid 'capability-invalid
                        (format nil "Capability audience must be an identifier or identifier list, got ~S."
                                audience)))
    (t
     (let ((result (copy-tree (or constraints '()))))
       (setf (getf result :audience) (copy-tree audience))
       result))))

(defun make-capability (&key id issuer subject resource actions constraints
                            issued-at expires-at delegation-policy parent-id
                            revocation-id revocation-policy metadata
                            session-id task-id agent-id audience)
  "Create a validated CAPABILITY without registering it in a manager."
  (make-instance 'capability
                 :id id
                 :issuer issuer
                 :subject subject
                 :resource resource
                 :actions actions
                 :constraints (%capability-context-constraints
                               (%capability-with-audience constraints audience)
                               session-id task-id agent-id)
                 :issued-at (or issued-at (platform-universal-time))
                 :expires-at expires-at
                 :delegation-policy delegation-policy
                 :parent-id parent-id
                 :revocation-id (or revocation-id
                                   (format nil "revocation-~A" (gensym "CAP-")))
                 :revocation-policy revocation-policy
                 :metadata metadata))

(defun capability-actions (capability)
  "Return a fresh copy of CAPABILITY's allowed action ids."
  (check-type capability capability)
  (copy-list (%capability-actions capability)))

(defun capability-constraints (capability)
  "Return a fresh copy of CAPABILITY's constraint plist."
  (check-type capability capability)
  (copy-tree (%capability-constraints capability)))

(defun capability-delegation-policy (capability)
  "Return a fresh copy of CAPABILITY's delegation policy plist."
  (check-type capability capability)
  (copy-tree (%capability-delegation-policy capability)))

(defun capability-metadata (capability)
  "Return a fresh copy of CAPABILITY's metadata plist."
  (check-type capability capability)
  (copy-tree (%capability-metadata capability)))

(defun capability-revoked-p (capability)
  "Return true when CAPABILITY has been revoked."
  (check-type capability capability)
  (with-lock ((%capability-lock capability))
    (and (%capability-revoked-p capability) t)))

(defun capability-revocation-reason (capability)
  "Return the reason recorded when CAPABILITY was revoked, if any."
  (check-type capability capability)
  (with-lock ((%capability-lock capability))
    (%capability-revocation-reason capability)))

(defun capability-revocation-policy (capability)
  "Return CAPABILITY's revocation policy keyword."
  (check-type capability capability)
  (with-lock ((%capability-lock capability))
    (%capability-revocation-policy capability)))

(defun capability-constraint (capability key &optional default)
  "Return CAPABILITY's value for a single constraint KEY, if present."
  (check-type capability capability)
  (getf (capability-constraints capability) key default))

(defun capability-audience (capability)
  "Return CAPABILITY's explicit audience constraint, or NIL."
  (check-type capability capability)
  (capability-constraint capability :audience))

(defun capability-data (capability)
  "Return a safe plist representation of CAPABILITY including revocation state."
  (check-type capability capability)
  (with-lock ((%capability-lock capability))
    (list :id (capability-id capability)
          :issuer (capability-issuer capability)
          :subject (capability-subject capability)
          :resource (copy-tree (capability-resource capability))
          :actions (copy-list (%capability-actions capability))
          :constraints (copy-tree (%capability-constraints capability))
          :audience (capability-audience capability)
          :issued-at (capability-issued-at capability)
          :expires-at (capability-expires-at capability)
          :delegation-policy (copy-tree (%capability-delegation-policy capability))
          :parent-id (capability-parent-id capability)
          :revocation-id (capability-revocation-id capability)
          :revoked-p (and (%capability-revoked-p capability) t)
          :revoked-at (%capability-revoked-at capability)
          :revocation-reason (%capability-revocation-reason capability)
          :revocation-policy (%capability-revocation-policy capability)
          :metadata (copy-tree (%capability-metadata capability)))))

(defun %capability-check-self-active (capability now &key ancestor-id)
  (with-lock ((%capability-lock capability))
    (when (%capability-revoked-p capability)
      (error 'capability-revoked
             :capability-id (capability-id capability)
             :ancestor-id ancestor-id
             :revocation-reason (%capability-revocation-reason capability)
             :revoked-at (%capability-revoked-at capability)
             :reason (or (%capability-revocation-reason capability)
                         "Capability has been revoked.")))
    (let ((expires (capability-expires-at capability)))
      (when (and expires (>= now expires))
        (error 'capability-expired
               :capability-id (capability-id capability)
               :expires-at expires
               :now now
               :reason (format nil "Capability ~S expired at ~A." (capability-id capability) expires)))))
  capability)

(defun capability-active-p (capability &key now)
  "Return true when CAPABILITY itself is neither revoked nor expired."
  (check-type capability capability)
  (let ((now (or now (platform-universal-time)))
        (revoked nil)
        (expires (capability-expires-at capability)))
    (with-lock ((%capability-lock capability))
      (setf revoked (%capability-revoked-p capability)))
    (and (not revoked)
         (or (null expires) (< now expires)))))

(defun %capability-ancestor-chain (manager capability)
  (let ((seen (make-hash-table :test #'equal))
        (current capability)
        (chain '()))
    (loop for parent-id = (capability-parent-id current)
          while parent-id
          do (when (gethash parent-id seen)
               (error 'capability-invalid
                      :capability-id (capability-id capability)
                      :reason "Capability parent chain contains a cycle."))
             (setf (gethash parent-id seen) t)
             (let ((parent (gethash parent-id (%security-manager-capabilities manager))))
               (unless parent
                 (error 'capability-invalid
                        :capability-id (capability-id capability)
                        :reason (format nil "Parent capability ~S is not registered." parent-id)))
               (setf chain (append chain (list parent))
                     current parent)))
    chain))

(defun register-capability (manager capability &key replace)
  "Register CAPABILITY in MANAGER's capability registry."
  (check-type manager security-manager)
  (check-type capability capability)
  (with-lock ((%security-manager-lock manager))
    (let* ((id (capability-id capability))
           (existing (gethash id (%security-manager-capabilities manager))))
      (when (and existing (not replace))
        (%security-invalid 'capability-invalid
                           (format nil "Capability ~S is already registered." id)))
      (unless existing
        (setf (%security-manager-capability-order manager)
              (append (%security-manager-capability-order manager) (list id))))
      (setf (gethash id (%security-manager-capabilities manager)) capability)))
  capability)

(defun issue-capability (manager &key id issuer subject resource actions constraints
                                  issued-at expires-at delegation-policy parent-id
                                  revocation-id revocation-policy metadata
                                  session-id task-id agent-id audience)
  "Issue and register a new capability in MANAGER.

SUBJECT must be a principal or principal id. Defaults: issuer is the manager
name, actions are normalized to a list, issued-at is the current universal
time, and delegation-policy defaults to NIL (delegation allowed unless
`:allowed nil` or `:delegable nil`)."
  (check-type manager security-manager)
  (let* ((subject-id (%capability-principal-id subject "Capability subject"))
         (effective-issued-at (or issued-at (platform-universal-time)))
         (capability
           (make-capability
            :id (or id (format nil "cap-~A" (gensym "CAP-")))
            :issuer (or issuer (security-manager-name manager))
            :subject subject-id
            :resource resource
            :actions actions
            :constraints constraints
            :audience audience
            :issued-at effective-issued-at
            :expires-at expires-at
            :delegation-policy delegation-policy
            :parent-id parent-id
            :revocation-id revocation-id
            :revocation-policy revocation-policy
            :metadata metadata
            :session-id session-id :task-id task-id :agent-id agent-id)))
    (register-capability manager capability)))

(defun find-capability (manager capability-id)
  "Return the registered capability for CAPABILITY-ID (or capability object id), or NIL."
  (check-type manager security-manager)
  (let ((id (if (typep capability-id 'capability)
                (capability-id capability-id)
                capability-id)))
    (with-lock ((%security-manager-lock manager))
      (gethash id (%security-manager-capabilities manager)))))

(defun list-capabilities (manager &key subject active-only (now (platform-universal-time)))
  "Return capabilities registered in MANAGER in issuance order."
  (check-type manager security-manager)
  (let ((subject-id (and subject (%capability-principal-id subject "Capability subject")))
        (caps nil))
    (with-lock ((%security-manager-lock manager))
      (dolist (id (%security-manager-capability-order manager))
        (let ((capability (gethash id (%security-manager-capabilities manager))))
          (when (and capability
                     (or (null subject-id)
                         (equal subject-id (capability-subject capability))))
            (setf caps (append caps (list capability)))))))
    (if active-only
        (remove-if-not (lambda (capability)
                         (handler-case
                             (progn
                               (let ((chain (%capability-ancestor-chain manager capability)))
                                 (%capability-check-self-active capability now)
                                 (dolist (ancestor chain)
                                   (%capability-check-self-active ancestor now :ancestor-id (capability-id ancestor)))
                                 t))
                           (capability-error () nil)))
                       caps)
        caps)))

(defun %capability-ancestor-of-p (manager candidate ancestor-id)
  (handler-case
      (let ((seen (make-hash-table :test #'equal))
            (current candidate))
        (loop for parent-id = (capability-parent-id current)
              while parent-id
              do (when (gethash parent-id seen) (return nil))
                 (setf (gethash parent-id seen) t)
                 (when (equal parent-id ancestor-id) (return t))
                 (setf current (find-capability manager parent-id))))
    (capability-error () nil)))

(defun register-capability-revocation-listener (manager function)
  "Register FUNCTION to be called when capabilities are revoked.

Listeners receive `(capability policy reason)` after revocation state is
committed. Returns FUNCTION."
  (check-type manager security-manager)
  (unless (functionp function)
    (%security-invalid 'capability-invalid "Capability revocation listener must be a function."))
  (with-lock ((%security-manager-lock manager))
    (unless (member function (%security-manager-capability-listeners manager) :test #'eq)
      (setf (%security-manager-capability-listeners manager)
            (append (%security-manager-capability-listeners manager) (list function)))))
  function)

(defun unregister-capability-revocation-listener (manager function)
  "Remove FUNCTION from MANAGER's capability revocation listeners."
  (check-type manager security-manager)
  (with-lock ((%security-manager-lock manager))
    (let ((before (length (%security-manager-capability-listeners manager))))
      (setf (%security-manager-capability-listeners manager)
            (remove function (%security-manager-capability-listeners manager) :test #'eq))
      (< (length (%security-manager-capability-listeners manager)) before))))

(defun %capability-revocation-listeners (manager)
  (with-lock ((%security-manager-lock manager))
    (copy-list (%security-manager-capability-listeners manager))))

(defun %notify-capability-revocation (manager capability policy reason)
  (dolist (listener (%capability-revocation-listeners manager))
    (handler-case
        (funcall listener capability policy reason)
      (error () nil))))

(defun revoke-capability (manager capability &key reason (cascade t)
                                                revocation-policy
                                                (now (platform-universal-time)))
  "Revoke CAPABILITY (id or object) in MANAGER.

When CASCADE is true (default), descendants are revoked as well. When
REVOCATION-POLICY is supplied it must be one of `:prevent-new`,
`:cancel-active`, or `:terminate-active`; otherwise each capability keeps its
own policy. Registered listeners are notified after state is committed. Returns
the revoked capability or NIL when it is not registered."
  (check-type manager security-manager)
  (when revocation-policy
    (%normalize-capability-revocation-policy revocation-policy))
  (let* ((id (if (typep capability 'capability)
                 (capability-id capability)
                 capability))
         (target (find-capability manager id)))
    (when target
      (let ((to-revoke (if cascade
                           (remove-if-not
                            (lambda (candidate)
                              (or (equal (capability-id candidate) id)
                                  (%capability-ancestor-of-p manager candidate id)))
                            (list-capabilities manager))
                           (list target)))
            (notifications '()))
        (dolist (item to-revoke)
          (let ((effective-policy
                  (or revocation-policy
                      (%capability-revocation-policy item)
                      :prevent-new))
                (newly-revoked nil))
            (with-lock ((%capability-lock item))
              (unless (%capability-revoked-p item)
                (setf (%capability-revoked-p item) t
                      (%capability-revoked-at item) now
                      (%capability-revocation-reason item)
                      (or reason "revoked")
                      (%capability-revocation-policy item) effective-policy
                      newly-revoked t)))
            (when newly-revoked
              (setf notifications
                    (append notifications (list (list item effective-policy)))))))
        (dolist (notification notifications)
          (%notify-capability-revocation manager (first notification)
                                         (second notification)
                                         (or reason "revoked")))))
      target))

(defun %capability-depth (manager capability)
  (length (%capability-ancestor-chain manager capability)))

(defun %capability-actions-subset-p (child parent)
  (or (member :all parent :test #'eq)
      (and (not (member :all child :test #'eq))
           (every (lambda (action) (member action parent :test #'equal))
                  child))))

(defun %capability-narrow-constraints (parent-constraints child-constraints)
  (let ((parent (copy-tree parent-constraints))
        (child (copy-tree child-constraints)))
    (when (null child)
      (return-from %capability-narrow-constraints parent))
    (loop for (key value) on child by #'cddr
          do (let ((parent-value (getf parent key :missing)))
               (unless (eq parent-value :missing)
                 (cond
                   ((and (numberp parent-value) (numberp value))
                    (when (> value parent-value)
                      (%security-invalid 'capability-delegation-denied
                                         (format nil "Delegated constraint ~S (~A) broadens parent limit ~A."
                                                 key value parent-value))))
                   ((and (listp parent-value) (listp value))
                    (when (some (lambda (item)
                                  (not (member item parent-value :test #'equal)))
                                value)
                      (%security-invalid 'capability-delegation-denied
                                         (format nil "Delegated constraint ~S broadens parent list." key))))
                   ((equal parent-value value) nil)
                   ((and parent-value (null value)) nil)
                   (t
                    (%security-invalid 'capability-delegation-denied
                                       (format nil "Delegated constraint ~S conflicts with parent constraint."
                                               key)))))
               (setf (getf parent key) value)))
    parent))

(defun %capability-set-policy-value (plist key value)
  (let ((copy (copy-list plist)))
    (let ((tail (loop for candidate on copy by #'cddr
                      when (eq (car candidate) key) return candidate)))
      (if tail
          (progn (setf (cadr tail) value) copy)
          (append copy (list key value))))))

(defun %capability-derived-delegation-policy (parent-policy child-policy)
  (let* ((parent-copy (copy-tree parent-policy))
         (parent-max (and parent-policy (getf parent-policy :max-depth)))
         (parent-actions (and parent-policy (getf parent-policy :actions)))
         (remaining (and parent-max (max 0 (1- parent-max))))
         (result (or parent-copy nil)))
    (when parent-policy
      (let ((allowed (getf parent-policy :allowed t))
            (delegable (getf parent-policy :delegable t)))
        (unless (and allowed delegable)
          (%capability-fail 'capability-delegation-denied nil
                            "Parent capability delegation policy denies delegation."))))
    (when remaining
      (setf result (%capability-set-policy-value result :max-depth remaining)))
    (when child-policy
      (let ((child-max (getf child-policy :max-depth :missing))
            (child-actions (getf child-policy :actions :missing))
            (child-allowed (getf child-policy :allowed :missing))
            (child-delegable (getf child-policy :delegable :missing)))
        (unless (or (eq child-allowed :missing)
                    (member child-allowed '(t nil) :test #'eq))
          (%capability-fail 'capability-delegation-denied nil
                            "Child capability delegation-policy :allowed must be T or NIL."))
        (unless (or (eq child-delegable :missing)
                    (member child-delegable '(t nil) :test #'eq))
          (%capability-fail 'capability-delegation-denied nil
                            "Child capability delegation-policy :delegable must be T or NIL."))
        (unless (eq child-max :missing)
          (when (and remaining (> child-max remaining))
            (%capability-fail 'capability-delegation-denied nil
                              "Child capability max-depth broadens parent delegation policy.")))
        (unless (eq child-actions :missing)
          (when (and parent-actions
                     (not (every (lambda (action)
                                   (or (member action parent-actions :test #'equal)
                                       (member :all parent-actions :test #'eq)))
                                 child-actions)))
            (%capability-fail 'capability-delegation-denied nil
                              "Child capability delegation actions broaden parent policy.")))
        (when (not (eq child-allowed :missing))
          (when (and child-allowed parent-policy
                     (not (getf parent-policy :allowed t)))
            (%capability-fail 'capability-delegation-denied nil
                              "Child capability broadens parent allowed policy."))
          (setf result (%capability-set-policy-value result :allowed child-allowed)))
        (when (not (eq child-delegable :missing))
          (when (and child-delegable parent-policy
                     (not (getf parent-policy :delegable t)))
            (%capability-fail 'capability-delegation-denied nil
                              "Child capability broadens parent delegable policy."))
          (setf result (%capability-set-policy-value result :delegable child-delegable)))
        (when (not (eq child-max :missing))
          (setf result (%capability-set-policy-value result :max-depth child-max)))
        (when (not (eq child-actions :missing))
          (setf result (%capability-set-policy-value result :actions (copy-list child-actions))))))
    (or result (and child-policy (copy-tree child-policy)))))

(defun %capability-delegate-policy-check (manager parent target-id actions)
  (let* ((parent-id (capability-id parent))
         (resource (capability-resource parent))
         (parent-principal
           (make-security-principal :id (capability-subject parent) :kind :agent))
         (target-principal
           (make-security-principal :id target-id :kind :agent))
         (metadata (list :capability-id parent-id
                         :parent-id parent-id
                         :target target-id
                         :actions (copy-list actions)))
         (delegate-request
           (make-security-request
            :principal parent-principal
            :action :capability-delegate
            :resource resource
            :metadata metadata))
         (grant-request
           (make-security-request
            :principal target-principal
            :action :capability-grant
            :resource resource
            :metadata metadata))
         (delegate-decision (evaluate-policy manager delegate-request))
         (grant-decision (evaluate-policy manager grant-request)))
    (unless (policy-decision-allowed-p delegate-decision)
      (error 'capability-delegation-denied
             :capability-id parent-id
             :decision delegate-decision
             :reason (or (policy-decision-reason delegate-decision)
                         "Security policy denied capability delegation.")))
    (unless (policy-decision-allowed-p grant-decision)
      (error 'capability-delegation-denied
             :capability-id parent-id
             :decision grant-decision
             :reason (or (policy-decision-reason grant-decision)
                         "Security policy denied capability grant to target.")))
    t))

(defun delegate-capability (manager capability target &key actions constraints
                                                  expires-at delegation-policy
                                                  metadata id revocation-policy
                                                  session-id task-id agent-id
                                                  (now (platform-universal-time)))
  "Delegate CAPABILITY to TARGET with a subset of actions, constraints, and expiry.

Signals capability-delegation-denied when delegation is disallowed or would
broaden the parent's authority. RFC-0023 extension seam: future delegation-chain
and tenant validation may gate the call, but this operation remains
narrowing-only and propagates revocation policy to descendants."
  (check-type manager security-manager)
  (let* ((parent (if (typep capability 'capability)
                     (or (find-capability manager (capability-id capability)) capability)
                     (or (find-capability manager capability)
                         (%security-invalid 'capability-invalid
                                            (format nil "Unknown capability ~S." capability))))))
    (%capability-check-self-active parent now)
    (dolist (ancestor (%capability-ancestor-chain manager parent))
      (%capability-check-self-active ancestor now :ancestor-id (capability-id ancestor)))
    (let* ((target-id (%capability-principal-id target "Delegated capability target"))
           (parent-actions (capability-actions parent))
           (parent-constraints (capability-constraints parent))
           (parent-expires (capability-expires-at parent))
           (parent-policy (capability-delegation-policy parent))
           (child-actions (%normalize-capability-actions (or actions parent-actions)))
           (child-expires (or expires-at parent-expires))
           (depth (1+ (%capability-depth manager parent))))
      (unless (%capability-actions-subset-p child-actions parent-actions)
        (%security-invalid 'capability-delegation-denied
                           "Delegated capability actions exceed parent actions."))
      (unless (or (null parent-expires)
                  (and child-expires (<= child-expires parent-expires)))
        (%security-invalid 'capability-delegation-denied
                           "Delegated capability expiry exceeds parent expiry."))
      (let* ((allowed (getf parent-policy :allowed t))
             (delegable (getf parent-policy :delegable t))
             (max-depth (getf parent-policy :max-depth))
             (policy-actions (getf parent-policy :actions))
             (effective-policy
               (%capability-derived-delegation-policy parent-policy delegation-policy)))
        (unless (and allowed delegable)
          (%capability-fail 'capability-delegation-denied nil
                            "Parent capability does not allow delegation."))
        (when (and max-depth (> depth max-depth))
          (%capability-fail 'capability-delegation-denied nil
                            "Capability delegation exceeds parent max-depth."))
        (when (and policy-actions
                   (not (every (lambda (action)
                                 (or (member action policy-actions :test #'equal)
                                     (member :all policy-actions :test #'eq)))
                               child-actions)))
          (%capability-fail 'capability-delegation-denied nil
                            "Delegated capability actions exceed parent delegation policy."))
        (%capability-delegate-policy-check manager parent target-id child-actions)
        (let* ((child-constraints
                 (%capability-narrow-constraints
                  parent-constraints
                  (%capability-context-constraints
                   constraints session-id task-id agent-id)))
               (child
                 (issue-capability
                  manager
                  :id id
                  :issuer (security-manager-name manager)
                  :subject target-id
                  :resource (capability-resource parent)
                  :actions child-actions
                  :constraints child-constraints
                  :issued-at now
                  :expires-at child-expires
                  :delegation-policy effective-policy
                  :parent-id (capability-id parent)
                  :revocation-policy (or revocation-policy
                                         (%capability-revocation-policy parent)
                                         :prevent-new)
                  :metadata (append (list :delegated-from (capability-id parent))
                                    (copy-tree metadata)))))
          child)))))

(defun %capability-resource-matches-p (allowed requested)
  (or (eq allowed :all)
      (equal allowed '*)
      (equal allowed requested)
      (and (listp allowed)
           (some (lambda (candidate)
                   (or (eq candidate :all)
                       (equal candidate '*)
                       (equal candidate requested)))
                 allowed))))

(defun %capability-action-matches-p (actions action)
  (or (member :all actions :test #'eq)
      (member '* actions :test #'equal)
      (member action actions :test #'equal)))

(defun %capability-constraints-match-p (capability action resource principal context)
  (let ((constraints (capability-constraints capability))
        (context (if (%proper-plist-p context) context nil)))
    (when constraints
      (let ((operations (or (getf constraints :operations)
                            (getf constraints :actions))))
        (when (and operations
                   (not (and (listp operations)
                             (or (member action operations :test #'equal)
                                 (member :all operations :test #'eq)))))
          (%capability-fail 'capability-denied (capability-id capability) (format nil "Capability action ~S is not in constrained operations ~S."
                                             action operations))))
      (let ((prefix (getf constraints :resource-prefix)))
        (when (and prefix
                   (not (and (stringp prefix)
                             (stringp resource)
                             (search prefix resource))))
          (%capability-fail 'capability-denied (capability-id capability) "Capability resource-prefix constraint is not satisfied.")))
      (dolist (key '(:session-id :task-id :agent-id))
        (let ((expected (getf constraints key)))
          (when (and expected context)
            (unless (equal expected (getf context key))
              (%capability-fail 'capability-denied (capability-id capability) (format nil "Capability ~S constraint ~S=~S does not match request ~S."
                                                 key key expected (getf context key)))))))
      (when (and (getf constraints :agent-id) principal
                 (not (equal (getf constraints :agent-id) principal)))
        (%capability-fail 'capability-denied (capability-id capability) "Capability agent-id constraint does not match principal."))
      (let ((audience (getf constraints :audience)))
        (when audience
          (let ((request-audience (and context (getf context :audience))))
            (unless (and request-audience
                         (or (equal audience request-audience)
                             (and (listp audience)
                                  (member request-audience audience :test #'equal))))
              (%capability-fail 'capability-denied (capability-id capability)
                                "Capability audience constraint is not satisfied."))))))))

(defun validate-capability (manager capability principal resource action
                            &key (now (platform-universal-time)) context
                              require-registered)
  "Validate CAPABILITY (id or CAPABILITY) for PRINCIPAL, RESOURCE, and ACTION.

Signals capability-invalid/capability-denied, capability-expired, or
capability-revoked. With :REQUIRE-REGISTERED true, a capability object must be
registered in MANAGER."
  (check-type manager security-manager)
  (let* ((capability
           (cond
             ((typep capability 'capability)
              (let ((registered (find-capability manager (capability-id capability))))
                (if require-registered
                    (or registered
                        (%capability-fail 'capability-invalid (capability-id capability) "Capability token is not registered with the security manager."))
                    (or registered capability))))
             (t
              (or (find-capability manager capability)
                  (%capability-fail 'capability-invalid capability (format nil "Unknown capability ~S." capability))))))
         (id (capability-id capability))
         (principal-id (%capability-principal-id principal "Capability validation principal")))
    (%capability-check-self-active capability now)
    (dolist (ancestor (%capability-ancestor-chain manager capability))
      (%capability-check-self-active ancestor now :ancestor-id (capability-id ancestor)))
    (unless (equal principal-id (capability-subject capability))
      (%capability-fail 'capability-denied id (format nil "Capability subject ~S does not match principal ~S."
                                         (capability-subject capability) principal-id)))
    (unless (%capability-resource-matches-p (capability-resource capability) resource)
      (%capability-fail 'capability-denied id (format nil "Capability resource ~S does not match requested resource ~S."
                                         (capability-resource capability) resource)))
    (unless (%capability-action-matches-p (capability-actions capability) action)
      (%capability-fail 'capability-denied id (format nil "Capability actions ~S do not include ~S."
                                         (capability-actions capability) action)))
    (%capability-constraints-match-p capability action resource principal-id context)
    capability))

(defun effective-capabilities (manager principal &key resource action
                                                    (now (platform-universal-time)) context)
  "Return active capabilities held by PRINCIPAL, optionally filtered by RESOURCE/ACTION."
  (check-type manager security-manager)
  (let ((principal-id (%capability-principal-id principal "Effective capability principal")))
    (remove-if-not
     (lambda (capability)
       (and (or (null resource)
                (%capability-resource-matches-p
                 (capability-resource capability) resource))
            (or (null action)
                (%capability-action-matches-p
                 (capability-actions capability) action))
            (handler-case
                (progn
                  (%capability-constraints-match-p
                   capability
                   (or action (first (capability-actions capability)))
                   (or resource (capability-resource capability))
                   principal-id context)
                  t)
              (capability-error () nil))))
     (list-capabilities manager :subject principal-id :active-only t :now now))))
