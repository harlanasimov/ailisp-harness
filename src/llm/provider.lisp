(in-package #:lisp-harness.llm)

(defconstant +provider-registry-context-key+ :lisp-harness.llm/provider-registry
  "Context key under which a <PROVIDER-REGISTRY> is stored.")

(defclass <llm-provider> ()
  ((id :initarg :id
       :reader provider-id))
  (:documentation "Base class for LLM providers.

Subclasses implement PROVIDER-COMPLETE and PROVIDER-STREAM. Provider ids are
non-nil symbols, with keywords recommended."))

(defmethod initialize-instance :after ((provider <llm-provider>) &key)
  (let ((id (provider-id provider)))
    (check-type id (and symbol (not null)))))

(defclass <provider-registry> ()
  ((providers :initform (make-hash-table :test #'eq)
              :reader %provider-registry-providers)
   (order :initform '()
          :accessor %provider-registry-order))
  (:documentation "Registry mapping provider ids to provider instances in registration order."))

(defun make-provider-registry (&key providers)
  "Create a provider registry and register PROVIDERS in order."
  (check-type providers list)
  (let ((registry (make-instance '<provider-registry>)))
    (dolist (provider providers registry)
      (provider-registry-register registry provider))))

(defun provider-registry-register (registry provider)
  "Register PROVIDER in REGISTRY under PROVIDER-ID and return PROVIDER.

Signals DUPLICATE-PROVIDER when the id is already registered."
  (check-type registry <provider-registry>)
  (let ((id (provider-id provider)))
    (check-type id (and symbol (not null)))
    (when (nth-value 1 (gethash id (%provider-registry-providers registry)))
      (error 'duplicate-provider :provider-id id))
    (setf (gethash id (%provider-registry-providers registry)) provider)
    (setf (%provider-registry-order registry)
          (append (%provider-registry-order registry) (list provider)))
    provider))

(defun provider-registry-find (registry provider-id)
  "Return the provider registered in REGISTRY with PROVIDER-ID, or NIL."
  (check-type registry <provider-registry>)
  (gethash provider-id (%provider-registry-providers registry)))

(defun provider-registry-remove (registry provider-id)
  "Remove PROVIDER-ID from REGISTRY.

Return true when a provider was removed, NIL otherwise."
  (check-type registry <provider-registry>)
  (let ((provider (provider-registry-find registry provider-id)))
    (when provider
      (remhash provider-id (%provider-registry-providers registry))
      (setf (%provider-registry-order registry)
            (remove provider (%provider-registry-order registry) :test #'eq))
      t)))

(defun provider-registry-providers (registry)
  "Return REGISTRY's providers in registration order."
  (check-type registry <provider-registry>)
  (copy-list (%provider-registry-order registry)))

(defun provider-registry-ids (registry)
  "Return REGISTRY's provider ids in registration order."
  (mapcar #'provider-id (provider-registry-providers registry)))

(defun context-provider-registry (context)
  "Return the provider registry installed in CONTEXT.

Signal PROVIDER-REGISTRY-MISSING when none is installed."
  (check-type context <context>)
  (or (context-get context +provider-registry-context-key+ nil)
      (error 'provider-registry-missing)))

(defun install-provider-registry (context registry)
  "Install REGISTRY in CONTEXT and return REGISTRY."
  (check-type context <context>)
  (check-type registry <provider-registry>)
  (context-set context +provider-registry-context-key+ registry))

(defun resolve-provider (context provider-id)
  "Resolve PROVIDER-ID from the provider registry installed in CONTEXT.

Signal PROVIDER-REGISTRY-MISSING when CONTEXT has no registry and
UNKNOWN-PROVIDER when PROVIDER-ID is not registered."
  (check-type context <context>)
  (check-type provider-id (and symbol (not null)))
  (let ((provider (provider-registry-find (context-provider-registry context)
                                          provider-id)))
    (or provider
        (error 'unknown-provider :provider-id provider-id))))
