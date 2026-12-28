(in-package #:ailh-kernel)

(declaim (ftype (function (t t &rest t) t) kernel-authorize))

(defun %valid-scope-name-p (name)
  (or (and name (symbolp name))
      (and (stringp name) (plusp (length name)))
      (and (consp name)
           (every (lambda (component)
                    (and component (symbolp component)))
                  name))))

(defun %valid-scope-key-p (key)
  (or (and key (symbolp key))
      (and (stringp key) (plusp (length key)))))

(defstruct (scope-entry
            (:constructor %make-scope-entry (namespace id value owner token resource)))
  namespace
  id
  value
  owner
  token
  resource)

(defclass scope ()
  ((id :initarg :id
       :reader scope-id)
   (name :initarg :name
         :reader scope-name)
   (parent :initarg :parent
           :initform nil
           :reader scope-parent)
   (children :initform '()
             :accessor %scope-children)
   (contributions :initform (make-hash-table :test #'equal)
                  :reader %scope-contributions)
   (contribution-order :initform '()
                        :accessor %scope-contribution-order)
   (resources :initform '()
              :accessor %scope-resources)
   (context :initarg :context
            :initform nil
            :reader scope-context)
   (context-owned-p :initarg :context-owned-p
                    :initform nil
                    :reader %scope-context-owned-p)
   (service-registry :initarg :service-registry
                     :initform nil
                     :reader scope-service-registry)
   (service-registry-owned-p :initarg :service-registry-owned-p
                             :initform nil
                             :reader %scope-service-registry-owned-p)
   (event-contract-registry :initarg :event-contract-registry
                            :initform nil
                            :reader scope-event-contract-registry)
   (event-contract-registry-owned-p :initarg :event-contract-registry-owned-p
                                    :initform nil
                                    :reader %scope-event-contract-registry-owned-p)
   (isolated-p :initarg :isolated
               :initform nil
               :reader %scope-isolated-p)
   (cancellation-token :initarg :cancellation-token
                       :accessor scope-cancellation-token)
   (status :initform :active
           :accessor %scope-status-slot)
   (lock :initform (make-lock :name "kernel-scope")
         :reader %scope-lock))
  (:documentation "Lifetime and resource-ownership scope with deterministic cleanup.

A scope has a unique identity, parent link, lifecycle status (:ACTIVE,
:CLOSING, :CLOSED), cancellation token linked to its parent scope, resource
records with cleanup handlers, optional child context and service-registry
overlays, and child scopes. Disposing a scope cancels its token, disposes
children first, then runs resources in reverse registration order, disposes
owned context/overlay definitions, and isolates cleanup failures."))

(defun scope-entry-key (namespace id)
  (list namespace id))

(defun %remove-scope-entry-by-token (scope namespace id token)
  (with-lock ((%scope-lock scope))
    (let* ((key (scope-entry-key namespace id))
           (table (%scope-contributions scope))
           (entry (gethash key table)))
      (when (and entry (eq (slot-value entry 'token) token))
        (remhash key table)
        (setf (%scope-contribution-order scope)
              (remove key (%scope-contribution-order scope) :test #'equal))
        t))))

(defun make-scope (&key parent (name :scope)
                        (context nil context-supplied-p)
                        (dispose-context-p nil)
                        (service-registry nil service-registry-supplied-p)
                        (dispose-service-registry-p nil)
                        (event-contract-registry nil event-contract-registry-supplied-p)
                        (dispose-event-contract-registry-p nil)
                        (isolated nil))
  "Create and return a SCOPE, optionally attached to PARENT.

NAME must be a non-nil symbol, non-empty string, or non-empty list of symbols.
When CONTEXT is omitted and PARENT has a context, a child context is created and
owned by the scope. When SERVICE-REGISTRY is omitted and PARENT has a service
registry, a child overlay registry is created and its local definitions are
disposed with the scope. Explicit registries are borrowed unless
DISPOSE-SERVICE-REGISTRY-P is true. Event contract registries follow the same
borrow/overlay rule via :EVENT-CONTRACT-REGISTRY and
:DISPOSE-EVENT-CONTRACT-REGISTRY-P. When ISOLATED is true, the scope is a strict
lookup boundary; auto-created child context, service-registry, and event
contract registry overlays are also isolated."
  (when parent
    (check-type parent scope))
  (check-type isolated boolean)
  (unless (%valid-scope-name-p name)
    (error 'invalid-scope
           :reason (format nil "Scope name must be a non-nil symbol, non-empty string, or non-empty list of symbols, got ~S."
                           name)))
  (flet ((create-scope ()
           (let* ((resolved-context
                    (cond
                      (context-supplied-p context)
                      ((and parent (scope-context parent))
                       (context-child (scope-context parent) :isolated isolated))
                      (isolated (make-context :isolated t))
                      (t nil)))
                  (context-owned-p
                    (or dispose-context-p
                        (and (not context-supplied-p)
                             (not (null resolved-context)))))
                  (resolved-registry
                    (cond
                      (service-registry-supplied-p service-registry)
                      ((and parent (scope-service-registry parent))
                       (make-service-registry
                        :parent (scope-service-registry parent)
                        :isolated isolated))
                      (t nil)))
                  (registry-owned-p
                    (and (not (null resolved-registry))
                         (or dispose-service-registry-p
                             (not service-registry-supplied-p))))
                  (resolved-contract-registry
                    (cond
                      (event-contract-registry-supplied-p event-contract-registry)
                      ((and parent (scope-event-contract-registry parent))
                       (make-event-contract-registry
                        :parent (scope-event-contract-registry parent)
                        :isolated isolated
                        :inherit-default-contracts nil))
                      (isolated
                       (make-event-contract-registry
                        :isolated t :inherit-default-contracts nil))))
                  (contract-registry-owned-p
                    (and (not (null resolved-contract-registry))
                         (or dispose-event-contract-registry-p
                             (not event-contract-registry-supplied-p)))))
             (when (and resolved-context
                        resolved-registry
                        (null (%context-local-service-registry resolved-context)))
               (context-bind-service-registry resolved-context resolved-registry))
             (when (and resolved-context
                        resolved-contract-registry
                        (null (%context-local-event-contract-registry
                               resolved-context)))
               (context-bind-event-contract-registry
                resolved-context resolved-contract-registry))
             (make-instance 'scope
                            :id (%next-object-id "scope")
                            :name name
                            :parent parent
                            :cancellation-token
                            (ailh-platform:make-cancellation-token
                             :parent (and parent (scope-cancellation-token parent)))
                            :context resolved-context
                            :context-owned-p context-owned-p
                            :service-registry resolved-registry
                            :service-registry-owned-p registry-owned-p
                            :event-contract-registry resolved-contract-registry
                            :event-contract-registry-owned-p
                            contract-registry-owned-p
                            :isolated isolated))))
    (if parent
        (with-lock ((%scope-lock parent))
          (when (%scope-disposed-p parent)
            (error 'scope-disposed :scope parent :operation 'make-scope))
          (let ((scope (create-scope)))
            (setf (%scope-children parent)
                  (append (%scope-children parent) (list scope)))
            scope))
        (create-scope))))

(defun scope-isolated-p (scope)
  "Return true when SCOPE is a strict isolation boundary."
  (check-type scope scope)
  (with-lock ((%scope-lock scope))
    (%scope-isolated-p scope)))

(defun %scope-lookup-parent (scope)
  (unless (%scope-isolated-p scope)
    (scope-parent scope)))

(defun scope-status (scope)
  "Return SCOPE's lifecycle status: :ACTIVE, :CLOSING, or :CLOSED."
  (check-type scope scope)
  (with-lock ((%scope-lock scope))
    (%scope-status-slot scope)))

(defun scope-disposed-p (scope)
  "Return true when SCOPE is closing or closed."
  (check-type scope scope)
  (with-lock ((%scope-lock scope))
    (not (eq (%scope-status-slot scope) :active))))

(defun scope-closing-p (scope)
  "Return true while SCOPE is closing."
  (check-type scope scope)
  (with-lock ((%scope-lock scope))
    (eq (%scope-status-slot scope) :closing)))

(defun %scope-disposed-p (scope)
  (not (eq (%scope-status-slot scope) :active)))

(defun %require-live-scope (scope operation)
  (check-type scope scope)
  (with-lock ((%scope-lock scope))
    (when (%scope-disposed-p scope)
      (error 'scope-disposed :scope scope :operation operation)))
  scope)

(defun scope-cancel (scope &optional reason)
  "Cancel SCOPE's cancellation token and propagate to child scopes."
  (check-type scope scope)
  (%require-live-scope scope 'scope-cancel)
  (ailh-platform:cancel-cancellation-token
   (scope-cancellation-token scope)
   (or reason "Scope was cancelled."))
  scope)

(defun scope-cancelled-p (scope)
  "Return true when SCOPE has been cancelled."
  (check-type scope scope)
  (ailh-platform:cancellation-token-cancelled-p
   (scope-cancellation-token scope)))

(defun scope-children (scope)
  "Return SCOPE's direct child scopes in creation order."
  (check-type scope scope)
  (with-lock ((%scope-lock scope))
    (copy-list (%scope-children scope))))

(defun scope-ancestor-p (ancestor scope)
  "Return true when ANCESTOR is SCOPE or one of its ancestors."
  (check-type ancestor scope)
  (check-type scope scope)
  (loop for current = scope then (scope-parent current)
        while current
        thereis (eq current ancestor)))

(defun %scope-add-resource-locked (scope resource)
  (unless (member resource (%scope-resources scope) :test #'eq)
    (setf (%scope-resources scope)
          (append (%scope-resources scope) (list resource))))
  resource)

(defun %scope-governance-kernel (scope)
  (or *current-kernel*
      (let ((context (scope-context scope)))
        (and context
             (let ((registry (context-service-registry context)))
               (and registry (%service-registry-kernel registry)))))))

(defun %scope-authorize (scope operation &rest details)
  (let ((kernel (%scope-governance-kernel scope)))
    (when kernel
      (apply #'kernel-authorize kernel operation
             :scope scope
             :scope-id (scope-id scope)
             details)))
  t)

(defun scope-add-resource (scope resource)
  "Attach RESOURCE to SCOPE for disposal and return RESOURCE."
  (check-type resource scope-resource)
  (%scope-authorize scope :scope/resource-add
                    :resource resource
                    :resource-id (scope-resource-id resource)
                    :description (scope-resource-description resource)
                    :owner (scope-resource-owner resource))
  (with-lock ((%scope-lock scope))
    (when (%scope-disposed-p scope)
      (error 'scope-disposed :scope scope :operation 'scope-add-resource))
    (%scope-add-resource-locked scope resource)))

(defun scope-register-cleanup (scope function &key description owner)
  "Create a scope resource from cleanup FUNCTION, attach it to SCOPE, and return it."
  (scope-add-resource scope (make-scope-resource function
                                                 :description description
                                                 :owner owner)))

(defun scope-owned-resources (scope &key (include-disposed t))
  "Return a copy of the resources attached to SCOPE in registration order.

When INCLUDE-DISPOSED is NIL, omit resources that have already been disposed or
failed during disposal."
  (check-type scope scope)
  (let ((effects (with-lock ((%scope-lock scope))
                   (copy-list (%scope-resources scope)))))
    (if include-disposed
        effects
        (remove-if #'scope-resource-disposed-p effects))))

(defun scope-resource-summaries (scope &key (include-disposed t))
  "Return detached resource-summary plists for SCOPE's owned resources."
  (check-type scope scope)
  (mapcar #'scope-resource-summary
          (scope-owned-resources scope :include-disposed include-disposed)))

(defclass resource-owner ()
  ((id :initarg :id
       :initform nil
       :reader resource-owner-id)
   (scope :initarg :scope
          :reader resource-owner-scope)
   (parent :initarg :parent
           :initform nil
           :reader resource-owner-parent)
   (kind :initarg :kind
         :initform :custom
         :reader resource-owner-kind)
   (metadata :initarg :metadata
             :initform nil
             :reader resource-owner-metadata))
  (:documentation "Resource owner routing reversible registrations to a scope.

A resource owner is a dynamic ownership identity; the underlying SCOPE stores
scope resources and disposes them in reverse registration order. Plugin
lifecycle bindings use one owner per active plugin scope so service, event,
tool, and permission registrations share the same ownership path."))

(defun make-resource-owner (&key id scope parent (kind :custom) metadata)
  "Create and return a RESOURCE-OWNER owning registrations in SCOPE.

ID is optional owner metadata (typically a plugin id). KIND defaults to
:CUSTOM; plugin lifecycles bind :PLUGIN resource owners."
  (check-type scope scope)
  (check-type parent (or null resource-owner))
  (check-type kind symbol)
  (when id
    (unless (%valid-scope-key-p id)
      (error 'invalid-scope
             :reason (format nil "Resource owner id must be NIL, a symbol, or a non-empty string, got ~S."
                             id))))
  (%require-live-scope scope 'make-resource-owner)
  (make-instance 'resource-owner
                 :id id
                 :scope scope
                 :parent parent
                 :kind kind
                 :metadata metadata))

(defmethod resource-owner-own ((owner resource-owner) (resource scope-resource)
                               &key exclude-scope)
  (check-type exclude-scope (or null scope))
  (when (and (null (scope-resource-owner resource))
             (resource-owner-id owner))
    (setf (%scope-resource-owner resource) (resource-owner-id owner)))
  (unless (and exclude-scope
               (eq exclude-scope (resource-owner-scope owner)))
    (scope-add-resource (resource-owner-scope owner) resource))
  resource)

(defmacro with-resource-owner ((var scope &key id parent (kind :custom))
                             &body body)
  "Execute BODY with VAR bound to a resource owner over SCOPE.

Registrations performed in BODY attach their reversible resources to SCOPE.
The owner itself does not dispose SCOPE; the scope owner remains responsible
for disposal."
  `(let* ((,var (make-resource-owner :scope ,scope
                                   :id ,id
                                   :parent ,parent
                                   :kind ,kind))
          (*current-resource-owner* ,var))
     ,@body))

(defun scope-register (scope namespace id value &key owner replace
                                                   (own-resource-p t))
  "Register VALUE as contribution ID in NAMESPACE within SCOPE.

Returns an EFFECT whose disposal removes the contribution (if it is still
current). Replacing an existing contribution keeps its order position; the
previous contribution's disposer becomes a no-op. Signals
DUPLICATE-SCOPE-CONTRIBUTION when the id already exists unless REPLACE is true.
When OWN-RESOURCE-P is true and a resource owner with a different scope is
active, the returned resource is also owned by that owner."
  (check-type scope scope)
  (unless (and namespace (symbolp namespace))
    (error 'invalid-scope
           :reason (format nil "Scope namespace must be a non-nil symbol, got ~S."
                           namespace)))
  (unless (%valid-scope-key-p id)
    (error 'invalid-scope
           :reason (format nil "Scope contribution id must be a non-nil symbol or non-empty string, got ~S."
                           id)))
  (when owner
    (unless (%valid-scope-key-p owner)
      (error 'invalid-scope
             :reason (format nil "Scope contribution owner must be NIL, a non-nil symbol, or a non-empty string, got ~S."
                             owner))))
  (%scope-authorize scope :scope/register
                    :namespace namespace
                    :id id
                    :value value
                    :owner owner
                    :replace replace)
  (let ((key (scope-entry-key namespace id))
        (token (list :scope-token))
        (resource nil))
    (with-lock ((%scope-lock scope))
      (when (%scope-disposed-p scope)
        (error 'scope-disposed :scope scope :operation 'scope-register))
      (let* ((table (%scope-contributions scope))
             (existing (gethash key table)))
        (when (and existing (not replace))
          (error 'duplicate-scope-contribution :namespace namespace :id id))
        (let* ((new-resource
                 (make-scope-resource
                  (lambda ()
                    (%remove-scope-entry-by-token scope namespace id token))
                  :description (format nil "scope contribution ~S/~S" namespace id)
                  :owner owner))
               (entry (%make-scope-entry namespace id value owner token
                                         new-resource)))
          (setf (gethash key table) entry)
          (unless existing
            (setf (%scope-contribution-order scope)
                  (append (%scope-contribution-order scope) (list key))))
          (%scope-add-resource-locked scope new-resource)
          (setf resource new-resource))))
    (when (and own-resource-p resource)
      (own-resource-in-current-owner resource :exclude-scope scope))
    resource))

(defun scope-find (scope namespace id)
  "Look up contribution ID in NAMESPACE from SCOPE or its ancestors.

Returns (values value found-p). Signals SCOPE-DISPOSED when SCOPE is disposed."
  (check-type scope scope)
  (unless (and namespace (symbolp namespace))
    (error 'invalid-scope
           :reason (format nil "Scope namespace must be a non-nil symbol, got ~S."
                           namespace)))
  (unless (%valid-scope-key-p id)
    (error 'invalid-scope
           :reason (format nil "Scope contribution id must be a non-nil symbol or non-empty string, got ~S."
                           id)))
  (loop for current = scope then (%scope-lookup-parent current)
        while current
        do (multiple-value-bind (value found-p)
               (with-lock ((%scope-lock current))
                 (when (%scope-disposed-p current)
                   (error 'scope-disposed :scope current :operation 'scope-find))
                 (let ((entry (gethash (scope-entry-key namespace id)
                                       (%scope-contributions current))))
                   (if entry
                       (values (slot-value entry 'value) t)
                       (values nil nil))))
             (when found-p
               (return-from scope-find (values value t)))))
  (values nil nil))

(defun scope-get (scope namespace id &optional (default nil default-supplied-p))
  "Return contribution ID from SCOPE or ancestors.

Signals MISSING-SCOPE-CONTRIBUTION if absent and no DEFAULT was supplied."
  (multiple-value-bind (value found-p) (scope-find scope namespace id)
    (cond (found-p value)
          (default-supplied-p default)
          (t (error 'missing-scope-contribution :namespace namespace :id id)))))

(defun scope-remove (scope namespace id)
  "Remove ID from SCOPE's own NAMESPACE contributions.

Returns true when a contribution was removed, NIL otherwise."
  (check-type scope scope)
  (with-lock ((%scope-lock scope))
    (when (%scope-disposed-p scope)
      (error 'scope-disposed :scope scope :operation 'scope-remove)))
  (let ((entry (with-lock ((%scope-lock scope))
                 (gethash (scope-entry-key namespace id)
                          (%scope-contributions scope)))))
    (if entry
        (not (null (scope-resource-dispose (slot-value entry 'resource))))
        nil)))

(defun %scope-chain (scope)
  "Return SCOPE's lookup chain ordered from isolation root to SCOPE."
  (let ((chain '()))
    (loop for current = scope then (scope-parent current)
          while current
          do (push current chain)
             (when (%scope-isolated-p current)
               (return)))
    chain))

(defun scope-lookup-ancestor-p (ancestor scope)
  "Return true when ANCESTOR is visible in SCOPE's lookup chain.

Unlike SCOPE-ANCESTOR-P, traversal stops at isolated scope boundaries."
  (check-type ancestor scope)
  (check-type scope scope)
  (not (null (member ancestor (%scope-chain scope) :test #'eq))))

(defun scope-keys (scope namespace &key include-inherited)
  "Return contribution ids in NAMESPACE.

With INCLUDE-INHERITED true return effective ids across the ancestor chain,
with later scopes overriding values at the same position."
  (check-type scope scope)
  (unless (and namespace (symbolp namespace))
    (error 'invalid-scope
           :reason (format nil "Scope namespace must be a non-nil symbol, got ~S."
                           namespace)))
  (if include-inherited
      (mapcar #'car (scope-effective-entries scope namespace))
      (with-lock ((%scope-lock scope))
        (when (%scope-disposed-p scope)
          (error 'scope-disposed :scope scope :operation 'scope-keys))
        (let ((ids '()))
          (dolist (key (%scope-contribution-order scope) (nreverse ids))
            (when (eq (first key) namespace)
              (let ((entry (gethash key (%scope-contributions scope))))
                (when entry
                  (push (slot-value entry 'id) ids)))))))))

(defun scope-effective-entries (scope namespace)
  "Return effective (ID . VALUE) entries for NAMESPACE from root to SCOPE.

Later scopes override values for the same ID in place; new IDs append in
registration order."
  (check-type scope scope)
  (unless (and namespace (symbolp namespace))
    (error 'invalid-scope
           :reason (format nil "Scope namespace must be a non-nil symbol, got ~S."
                           namespace)))
  (let ((entries '()))
    (dolist (current (%scope-chain scope) (copy-list entries))
      (let ((local-entries
              (with-lock ((%scope-lock current))
                (when (%scope-disposed-p current)
                  (error 'scope-disposed :scope current
                         :operation 'scope-effective-entries))
                (loop for key in (%scope-contribution-order current)
                      when (eq (first key) namespace)
                        append (let ((entry (gethash key (%scope-contributions current))))
                                 (when entry
                                   (list (cons (slot-value entry 'id)
                                               (slot-value entry 'value)))))))))
        (dolist (local local-entries)
          (let ((existing (assoc (car local) entries :test #'equal)))
            (if existing
                (setf (cdr existing) (cdr local))
                (setf entries (append entries (list local))))))))))

(defun %scope-namespace-entries (scope namespace)
  (with-lock ((%scope-lock scope))
    (when (%scope-disposed-p scope)
      (error 'scope-disposed :scope scope :operation 'scope-effective-entries))
    (loop for key in (%scope-contribution-order scope)
          when (eq (first key) namespace)
            append (let ((entry (gethash key (%scope-contributions scope))))
                     (when entry
                       (list (cons (slot-value entry 'id)
                                   (slot-value entry 'value))))))))

(defun %scope-namespaces (scope)
  (let ((namespaces '()))
    (dolist (current (%scope-chain scope) (nreverse namespaces))
      (with-lock ((%scope-lock current))
        (when (%scope-disposed-p current)
          (error 'scope-disposed :scope current :operation 'scope-namespaces))
        (dolist (key (%scope-contribution-order current))
          (let ((namespace (first key)))
            (unless (member namespace namespaces :test #'eq)
              (push namespace namespaces))))))))

(defun scope-copy-view-entries (source-scope target-scope namespace)
  "Return effective entries in NAMESPACE from SOURCE-SCOPE that TARGET-SCOPE
does not already see through its lookup chain.

When TARGET-SCOPE is non-NIL, each returned entry not already registered locally
in TARGET-SCOPE is materialized as a local contribution owned by :SCOPE-VIEW.
This is the shared copy rule for capability *-FOR-SCOPE views: copy local state
and materialize only scoped entries outside the target lookup chain; entries
already visible through inheritance remain live and are never snapshotted."
  (check-type namespace (and symbol (not null)))
  (when target-scope
    (check-type target-scope scope))
  (when (null source-scope)
    (return-from scope-copy-view-entries '()))
  (check-type source-scope scope)
  (let* ((target-chain (and target-scope (%scope-chain target-scope)))
         (entries '()))
    (dolist (current (%scope-chain source-scope))
      (unless (member current target-chain :test #'eq)
        (dolist (local (%scope-namespace-entries current namespace))
          (let ((existing (assoc (car local) entries :test #'equal)))
            (if existing
                (setf (cdr existing) (cdr local))
                (setf entries (append entries (list (cons (car local)
                                                          (cdr local))))))))))
    (when target-scope
      (let ((local-ids (scope-keys target-scope namespace)))
        (dolist (entry entries)
          (unless (member (car entry) local-ids :test #'equal)
            (let ((validation-error
                    (plugin-contribution-validation-error
                     namespace (car entry) (cdr entry))))
              (when validation-error
                (error 'invalid-plugin-contribution
                       :namespace namespace
                       :id (car entry)
                       :reason validation-error)))
            (scope-register target-scope namespace (car entry) (cdr entry)
                            :owner :scope-view
                            :own-resource-p nil)))))
    entries))

(defun scope-child (parent &key (name :child) (isolated nil))
  "Create and attach a child scope to PARENT."
  (%require-live-scope parent 'scope-child)
  (make-scope :parent parent :name name :isolated isolated))

(declaim (ftype (function (t t t) t)
               %protected-service-internal-overlay-allowed-p))

(declaim (ftype (function (t t t t) t)
               %enforce-protected-service-provision))

(defun scope-provide-service (target-scope id &key dependencies inject factory
                                             (value nil value-supplied-p)
                                             (scope :singleton) owner
                                             (contract-version "1.0"))
  "Register a local service override in TARGET-SCOPE's overlay registry.

The definition is owned by TARGET-SCOPE (disposed with its effect chain) and
shadows the parent registry for lookups/resolution through TARGET-SCOPE's
service registry. Returns the effective SERVICE-DEFINITION."
  (check-type target-scope scope)
  (let ((registry (or (scope-service-registry target-scope)
                      (error 'invalid-scope
                             :reason "Scope has no service registry overlay.")))
        (resource nil))
    (%require-live-scope target-scope 'scope-provide-service)
    (when (and *current-kernel*
               (not (%protected-service-internal-overlay-allowed-p
                     *current-kernel* id registry)))
      (%enforce-protected-service-provision *current-kernel* id contract-version
                                            *current-plugin-id*))
    (setf resource
          (apply #'service-registry-register
                 registry id
                 (append (list :dependencies dependencies
                               :inject inject
                               :factory factory
                               :scope scope
                               :owner owner
                               :contract-version contract-version
                               :own-resource-p nil)
                         (when value-supplied-p (list :value value)))))
    (handler-case
        (scope-add-resource target-scope resource)
      (error (condition)
        (scope-resource-dispose resource)
        (error condition)))
    (own-resource-in-current-owner resource :exclude-scope target-scope)
    (or (%service-registry-local-definition registry id)
        (service-registry-find registry id))))

(defun %validate-scope-dispose-timeout (timeout)
  (unless (or (null timeout)
              (and (realp timeout) (>= timeout 0)))
    (error 'invalid-scope
           :reason (format nil
                           "Scope disposal timeout must be NIL or a non-negative real, got ~S."
                           timeout)))
  timeout)

(defun %collect-scope-disposal-errors (scope &key deadline timeout)
  (let ((errors '())
        (children '())
        (resources '())
        (context nil)
        (dispose-context-p nil)
        (registry nil)
        (dispose-registry-p nil)
        (contract-registry nil)
        (dispose-contract-registry-p nil)
        (parent nil))
    (labels ((timeout-condition (operation)
               (make-condition 'scope-cleanup-timeout
                               :scope scope
                               :operation operation
                               :timeout-seconds timeout))
             (call-bounded (operation thunk)
               (if deadline
                   (let ((remaining
                           (ailh-platform:deadline-remaining deadline)))
                     (if (<= remaining 0)
                         (error (timeout-condition operation))
                         (handler-case
                             (ailh-platform:call-with-platform-timeout
                              remaining thunk)
                           (ailh-platform:platform-timeout ()
                             (error (timeout-condition operation))))))
                   (funcall thunk))))
      (with-lock ((%scope-lock scope))
        (unless (eq (%scope-status-slot scope) :active)
          (return-from %collect-scope-disposal-errors '()))
        (setf (%scope-status-slot scope) :closing
              children (reverse (copy-list (%scope-children scope)))
              resources (reverse (copy-list (%scope-resources scope)))
              context (scope-context scope)
              dispose-context-p (%scope-context-owned-p scope)
              registry (scope-service-registry scope)
              dispose-registry-p (%scope-service-registry-owned-p scope)
              contract-registry (scope-event-contract-registry scope)
              dispose-contract-registry-p
              (%scope-event-contract-registry-owned-p scope)
              parent (scope-parent scope)
              (%scope-children scope) '()
              (%scope-resources scope) '()
              (%scope-contribution-order scope) '())
        (clrhash (%scope-contributions scope)))
      (dolist (child children)
        (handler-case
            (let ((child-errors
                    (%collect-scope-disposal-errors
                     child :deadline deadline :timeout timeout)))
              (setf errors (append errors child-errors)))
          (error (condition)
            (setf errors (append errors
                                 (list (list :scope child :condition condition)))))))
      (ailh-platform:cancel-cancellation-token
       (scope-cancellation-token scope)
       "Scope was disposed.")
      (dolist (resource resources)
        (handler-case
            (call-bounded :dispose-resource
                          (lambda () (scope-resource-dispose resource)))
          (error (condition)
            (setf errors (append errors
                                 (list (list :resource resource
                                             :condition condition)))))))
      (when (and context dispose-context-p)
        (handler-case
            (call-bounded :dispose-context
                          (lambda () (context-dispose context)))
          (error (condition)
            (setf errors (append errors
                                 (list (list :context context
                                             :condition condition)))))))
      (when (and registry dispose-registry-p)
        (handler-case
            (call-bounded
             :dispose-service-registry
             (lambda ()
               (%service-registry-dispose-local registry)
               (%service-registry-detach registry)))
          (error (condition)
            (setf errors (append errors
                                 (list (list :service-registry registry
                                             :condition condition)))))))
      (when (and contract-registry dispose-contract-registry-p)
        (handler-case
            (call-bounded
             :dispose-event-contract-registry
             (lambda ()
               (%event-contract-registry-dispose contract-registry)))
          (error (condition)
            (setf errors (append errors
                                 (list (list :event-contract-registry
                                             contract-registry
                                             :condition condition)))))))
      (when parent
        (with-lock ((%scope-lock parent))
          (unless (%scope-disposed-p parent)
            (setf (%scope-children parent)
                  (remove scope (%scope-children parent) :test #'eq)))))
      (with-lock ((%scope-lock scope))
        (setf (%scope-status-slot scope) :closed))
      errors)))

(defun scope-dispose (scope &key (signal-errors t) timeout)
  "Dispose SCOPE, its children, and its effects once.

Children are disposed in reverse creation order before this scope's effects,
which run in reverse registration order. Owned child context and local service
overlay definitions are also disposed. When TIMEOUT is supplied, cleanup
operations share that bounded deadline and unfinished operations are reported
as SCOPE-CLEANUP-TIMEOUT errors. Returns the list of collected error plists
(:SCOPE/:RESOURCE/:CONTEXT/:SERVICE-REGISTRY :CONDITION). When SIGNAL-ERRORS
is true and errors occurred, signals SCOPE-DISPOSAL-ERROR after all disposers
that could run were attempted."
  (check-type scope scope)
  (%validate-scope-dispose-timeout timeout)
  (let* ((deadline (and timeout
                        (ailh-platform:make-platform-deadline timeout)))
         (errors (%collect-scope-disposal-errors
                  scope :deadline deadline :timeout timeout)))
    (when (and errors signal-errors)
      (error 'scope-disposal-error :scope scope :errors errors))
    errors))

(defmacro with-scope ((var &rest initargs) &body body)
  "Execute BODY with VAR bound to a fresh SCOPE, disposing it afterwards."
  `(let ((,var (make-scope ,@initargs)))
     (unwind-protect
          (progn ,@body)
       (scope-dispose ,var :signal-errors nil))))

(defun current-kernel ()
  "Return the kernel bound during the current plugin lifecycle, or NIL."
  *current-kernel*)

(defun current-plugin-id ()
  "Return the plugin id bound during the current plugin lifecycle, or NIL."
  *current-plugin-id*)

(defun current-plugin-scope ()
  "Return the plugin scope bound during the current plugin lifecycle, or NIL."
  *current-plugin-scope*)
