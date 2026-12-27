(in-package #:ailh-llm)

(defclass llm-provider ()
  ((id :initarg :id
       :reader provider-id))
  (:documentation "Base class for LLM providers.

Subclasses implement PROVIDER-COMPLETE and PROVIDER-STREAM. Provider ids are
non-nil symbols, with keywords recommended."))

(defmethod initialize-instance :after ((provider llm-provider) &key)
  (let ((id (provider-id provider)))
    (check-type id (and symbol (not null)))))

(defclass provider-registry ()
  ((providers :initform (make-hash-table :test #'eq)
              :reader %provider-registry-providers)
   (order :initform '()
          :accessor %provider-registry-order)
   (scope :initarg :scope
          :initform nil
          :accessor %provider-registry-scope-slot))
  (:documentation "Registry mapping provider ids to provider instances in registration order.

An optional scope layers :PROVIDER contributions over local registrations."))

(defun provider-registry-scope (registry)
  "Return REGISTRY's attached SCOPE, or NIL."
  (check-type registry provider-registry)
  (%provider-registry-scope-slot registry))

(defun provider-registry-attach-scope (registry scope)
  "Attach SCOPE to REGISTRY (when still unattached) and return REGISTRY."
  (check-type registry provider-registry)
  (check-type scope scope)
  (when (provider-registry-scope registry)
    (error 'provider-error
           :message "Provider registry already has an attached scope."
           :kind :unexpected
           :code :registry-scope-attached))
  (setf (%provider-registry-scope-slot registry) scope)
  registry)

(defun make-provider-registry (&key providers scope)
  "Create a provider registry and register PROVIDERS in order.

SCOPE, when supplied, layers :PROVIDER contributions over local providers."
  (check-type providers list)
  (when (and scope (not (typep scope 'scope)))
    (error 'provider-error
           :message (format nil "Provider registry scope must be NIL or a SCOPE, got ~S."
                            scope)
           :kind :unexpected
           :code :invalid-registry-scope))
  (let ((registry (make-instance 'provider-registry :scope scope)))
    (dolist (provider providers registry)
      (provider-registry-register registry provider))))

(defmethod plugin-contribution-validation-error
    ((namespace (eql :provider)) id value)
  (cond
    ((not (typep value 'llm-provider))
     (format nil "Value for :PROVIDER contribution ~S must be an LLM-PROVIDER." id))
    ((not (equal id (provider-id value)))
     (format nil "Contribution id ~S does not match provider id ~S."
             id (provider-id value)))
    (t nil)))

(defun provider-registry-register (registry provider &key scope replace)
  "Register PROVIDER in REGISTRY under PROVIDER-ID and return PROVIDER.

With :SCOPE supplied, register a reversible :PROVIDER contribution in that
scope and return its EFFECT instead; :REPLACE controls replacement of an
existing same-id contribution. Local registrations made while a resource owner
is active attach a reversible removal resource to that owner. Signals
DUPLICATE-PROVIDER when a local id is already registered."
  (check-type registry provider-registry)
  (let ((id (provider-id provider)))
    (check-type id (and symbol (not null)))
    (if scope
        (progn
          (check-type scope scope)
          (scope-register scope :provider id provider :replace replace))
        (progn
          (when (nth-value 1 (gethash id (%provider-registry-providers registry)))
            (error 'duplicate-provider :provider-id id))
          (setf (gethash id (%provider-registry-providers registry)) provider)
          (setf (%provider-registry-order registry)
                (append (%provider-registry-order registry) (list provider)))
          (when (current-resource-owner)
            (own-resource-in-current-owner
             (make-scope-resource
              (lambda ()
                (when (eq (gethash id (%provider-registry-providers registry))
                          provider)
                  (remhash id (%provider-registry-providers registry))
                  (setf (%provider-registry-order registry)
                        (remove provider (%provider-registry-order registry)
                                :test #'eq))))
              :description (format nil "provider ~S" id))))
          provider))))

(defun %scoped-provider (value provider-id)
  (unless (typep value 'llm-provider)
    (error 'provider-error
           :message (format nil "Scoped :PROVIDER contribution ~S is not an LLM-PROVIDER."
                            provider-id)
           :kind :unexpected
           :code :invalid-scoped-provider))
  value)

(defun provider-registry-find (registry provider-id)
  "Return the provider registered in REGISTRY with PROVIDER-ID, or NIL.

Scoped :PROVIDER contributions override local providers."
  (check-type registry provider-registry)
  (let ((scope (provider-registry-scope registry)))
    (if (and scope (not (scope-disposed-p scope)))
        (multiple-value-bind (value found-p)
            (scope-find scope :provider provider-id)
          (if found-p
              (%scoped-provider value provider-id)
              (gethash provider-id (%provider-registry-providers registry))))
        (gethash provider-id (%provider-registry-providers registry)))))

(defun provider-registry-remove (registry provider-id)
  "Remove PROVIDER-ID from REGISTRY's local registrations.

Return true when a provider was removed, NIL otherwise."
  (check-type registry provider-registry)
  (let ((provider (gethash provider-id (%provider-registry-providers registry))))
    (when provider
      (remhash provider-id (%provider-registry-providers registry))
      (setf (%provider-registry-order registry)
            (remove provider (%provider-registry-order registry) :test #'eq))
      t)))

(defun %merge-providers-with-scope (registry)
  (let ((providers (copy-list (%provider-registry-order registry)))
        (scope (provider-registry-scope registry)))
    (when (and scope (not (scope-disposed-p scope)))
      (dolist (entry (scope-effective-entries scope :provider) providers)
        (let* ((id (car entry))
               (provider (%scoped-provider (cdr entry) id))
               (existing (find id providers
                               :key #'provider-id :test #'equal)))
          (if existing
              (setf (nth (position existing providers :test #'eq) providers) provider)
              (setf providers (append providers (list provider)))))))
    providers))

(defun provider-registry-providers (registry &key (include-scoped-p t))
  "Return REGISTRY's providers in registration order.

With INCLUDE-SCOPED-P true (default) return effective providers including
scoped :PROVIDER contributions; with NIL return local providers only."
  (check-type registry provider-registry)
  (if include-scoped-p
      (%merge-providers-with-scope registry)
      (copy-list (%provider-registry-order registry))))

(defgeneric provider-registry-for-scope (registry scope)
  (:documentation "Return a provider registry view for SCOPE.

The default method copies REGISTRY's local providers and materializes scoped
:PROVIDER contributions from REGISTRY's scope that SCOPE cannot already see
through its lookup chain. When SCOPE is NIL, effective providers are copied
locally. When REGISTRY is NIL, create an empty scoped registry. Custom
registries may specialize this generic to preserve their implementation
behavior."))

(defmethod provider-registry-for-scope ((registry provider-registry) scope)
  (when scope
    (check-type scope scope))
  (if scope
      (progn
        (scope-copy-view-entries (provider-registry-scope registry) scope :provider)
        (make-provider-registry
         :scope scope
         :providers (provider-registry-providers registry :include-scoped-p nil)))
      (make-provider-registry
       :providers (provider-registry-providers registry :include-scoped-p t))))

(defmethod provider-registry-for-scope ((registry null) scope)
  (when scope
    (check-type scope scope))
  (make-provider-registry :scope scope))

(defun provider-registry-ids (registry)
  "Return REGISTRY's effective provider ids in registration order."
  (mapcar #'provider-id (provider-registry-providers registry)))

(defun context-provider-registry (context)
  "Return the provider registry resolved for CONTEXT.
Signal PROVIDER-REGISTRY-MISSING when no registry is available."
  (check-type context context)
  (multiple-value-bind (registry found-p)
      (context-resolve-service context :provider-registry)
    (cond
      ((not found-p) (error 'provider-registry-missing))
      ((typep registry 'provider-registry) registry)
      (t (error 'provider-registry-missing)))))

(defun install-provider-registry (context registry)
  "Install REGISTRY as CONTEXT's :PROVIDER-REGISTRY service and return REGISTRY."
  (check-type context context)
  (check-type registry provider-registry)
  (context-install-service context :provider-registry registry)
  registry)

(defun resolve-provider (context provider-id)
  "Resolve PROVIDER-ID from the provider registry installed in CONTEXT.

Signal PROVIDER-REGISTRY-MISSING when CONTEXT has no registry and
UNKNOWN-PROVIDER when PROVIDER-ID is not registered."
  (check-type context context)
  (check-type provider-id (and symbol (not null)))
  (let ((provider (provider-registry-find (context-provider-registry context)
                                          provider-id)))
    (or provider
        (error 'unknown-provider :provider-id provider-id))))
