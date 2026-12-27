(in-package #:ailh-kernel)

(declaim (ftype (function (t t t t) t)
                %enforce-protected-service-provision))

;;; Active plugin scope bindings (bound dynamically by the kernel lifecycle)

(defvar *current-kernel* nil
  "Kernel currently invoking a plugin lifecycle or helper.")

(defvar *current-plugin-id* nil
  "Plugin id currently executing a lifecycle method.")

(defvar *current-plugin-scope* nil
  "Plugin scope bound while a plugin lifecycle method is running.")

(defparameter +missing-service-definition+ (list :missing-service-definition)
  "Sentinel cached in child registry effective-definition lookups for absence.")

(defclass service-definition ()
  ((id :initarg :id
       :reader service-definition-id)
   (dependencies :initarg :dependencies
                 :initform '()
                 :reader service-definition-dependencies)
   (inject :initarg :inject
           :initform nil
           :reader service-definition-inject)
   (factory :initarg :factory
            :initform nil
            :reader service-definition-factory)
   (value :initarg :value
          :initform nil
          :reader service-definition-value)
   (value-supplied-p :initarg :value-supplied-p
                     :initform nil
                     :reader %service-definition-value-supplied-p)
   (scope :initarg :scope
          :initform :singleton
          :reader service-definition-scope)
   (owner :initarg :owner
          :initform nil
          :reader service-definition-owner)
   (contract-version :initarg :contract-version
                     :initform "1.0"
                     :reader service-definition-contract-version)
   (cache :initform (make-hash-table :test #'eq)
          :reader %service-definition-cache)
   (cache-lock :initform (make-lock :name "service-definition-cache")
               :reader %service-definition-cache-lock))
  (:documentation "Definition of a named injectable service.

Exactly one of :FACTORY or :VALUE is supplied. FACTORY is called with
(DEPENDENCY-PLIST CONTEXT); DEPENDENCY-PLIST maps injection keys to resolved
dependency values. Singleton cache entries are keyed by resolving registry so
child registries with local overrides never share cached parent values."))

(defun %validate-service-dependencies (dependencies)
  (unless (listp dependencies)
    (error 'invalid-service-definition
           :reason (format nil "Service dependencies must be a list, got ~S."
                           dependencies)))
  (dolist (dependency dependencies)
    (unless (and dependency (symbolp dependency))
      (error 'invalid-service-definition
             :reason (format nil "Service dependency must be a non-nil symbol, got ~S."
                             dependency))))
  (copy-list dependencies))

(defun %normalize-service-inject (inject dependencies)
  (cond
    ((null inject)
     (loop for dependency in dependencies
           append (list dependency dependency)))
    ((and (listp inject) (evenp (length inject)))
     (let ((seen '()))
       (loop for (key service-id) on inject by #'cddr
             do (unless (and key (symbolp key))
                  (error 'invalid-service-definition
                         :reason (format nil "Service injection key must be a non-nil symbol, got ~S."
                                         key)))
                (unless (and service-id (symbolp service-id))
                  (error 'invalid-service-definition
                         :reason (format nil "Service injection target must be a non-nil symbol, got ~S."
                                         service-id)))
                (unless (member service-id dependencies :test #'eq)
                  (error 'invalid-service-definition
                         :reason (format nil "Injected service ~S is not listed in :DEPENDENCIES."
                                         service-id)))
                (when (member key seen :test #'eq)
                  (error 'invalid-service-definition
                         :reason (format nil "Duplicate service injection key ~S." key)))
                (push key seen))
       (copy-list inject)))
    (t
     (error 'invalid-service-definition
            :reason "Service :INJECT must be a property list mapping keys to dependency ids."))))

(defclass service-registry ()
  ((parent :initarg :parent
           :initform nil
           :reader service-registry-parent)
   (children :initform '()
             :accessor %service-registry-children)
   (detached-p :initform nil
               :accessor %service-registry-detached-p)
   (isolated-p :initarg :isolated
               :initform nil
               :reader %service-registry-isolated-p)
   (definitions :initform (make-hash-table :test #'eq)
                :reader %service-registry-definitions)
   (order :initform '()
          :accessor %service-registry-order)
   (listeners :initform '()
              :accessor %service-registry-listeners)
   (listener-errors :initform '()
                    :accessor %service-registry-listener-errors)
   (kernel :initarg :kernel
           :initform nil
           :accessor %service-registry-kernel)
   (definition-cache :initform (make-hash-table :test #'eq)
                     :reader %service-registry-definition-cache)
   (cache-generation :initform 0
                     :accessor %service-registry-cache-generation)
   (lock :initform (make-lock :name "service-registry")
         :reader %service-registry-lock))
  (:documentation "Registry of named services with explicit dependency injection.

A registry may have a PARENT registry. Local definitions shadow parent
definitions for lookups and resolution without mutating the parent; removing
or disposing local definitions restores parent lookup. An isolated registry is
a strict lookup boundary and does not fall back to its parent."))

(defun make-service-registry (&key parent definitions (isolated nil))
  "Create an empty service registry, optionally inheriting from PARENT.

DEFINITIONS is optional; use SERVICE-REGISTRY-REGISTER to add services.
When ISOLATED is true, the registry remains linked to PARENT for ownership and
kernel inheritance but does not fall back to parent definitions."
  (check-type parent (or null service-registry))
  (check-type isolated boolean)
  (when definitions
    (error 'invalid-service-definition
           :reason "Use SERVICE-REGISTRY-REGISTER to add service definitions."))
  (let ((registry (make-instance 'service-registry
                                 :parent parent
                                 :isolated isolated
                                 :kernel (and parent (%service-registry-kernel parent)))))
    (when parent
      (with-lock ((%service-registry-lock parent))
        (setf (%service-registry-children parent)
              (append (%service-registry-children parent) (list registry)))))
    registry))

(defun service-registry-isolated-p (registry)
  "Return true when REGISTRY is a strict isolation boundary."
  (check-type registry service-registry)
  (with-lock ((%service-registry-lock registry))
    (%service-registry-isolated-p registry)))

(defun %service-registry-lookup-parent (registry)
  (unless (%service-registry-isolated-p registry)
    (service-registry-parent registry)))

(defun %service-registry-chain (registry)
  "Return REGISTRY's lookup chain ordered from isolation root to REGISTRY."
  (let ((chain '()))
    (loop for current = registry then (service-registry-parent current)
          while current
          do (push current chain)
             (when (%service-registry-isolated-p current)
               (return)))
    chain))

(defun %service-registry-child-registries (registry)
  (with-lock ((%service-registry-lock registry))
    (copy-list (%service-registry-children registry))))

(defun %service-registry-descendants (registry)
  (let ((seen '())
        (queue (list registry)))
    (loop while queue
          do (let ((current (pop queue)))
               (dolist (child (%service-registry-child-registries current))
                 (unless (member child seen :test #'eq)
                   (push child seen)
                   (push child queue)))))
    seen))

(defun %service-registry-local-definition (registry id)
  (with-lock ((%service-registry-lock registry))
    (gethash id (%service-registry-definitions registry))))

(defun %service-definition-cache-get (definition registry)
  (with-lock ((%service-definition-cache-lock definition))
    (gethash registry (%service-definition-cache definition))))

(defun %service-definition-cache-set (definition registry value)
  (with-lock ((%service-definition-cache-lock definition))
    (setf (gethash registry (%service-definition-cache definition)) value))
  value)

(defun %service-definition-cache-clear (definition registry)
  (with-lock ((%service-definition-cache-lock definition))
    (remhash registry (%service-definition-cache definition)))
  definition)

(defun %service-registry-detach (registry)
  "Detach REGISTRY from its parent's cache-invalidation children list."
  (let ((parent (service-registry-parent registry)))
    (when parent
      (with-lock ((%service-registry-lock parent))
        (setf (%service-registry-children parent)
              (remove registry (%service-registry-children parent)
                      :test #'eq))))
    (with-lock ((%service-registry-lock registry))
      (clrhash (%service-registry-definition-cache registry))
      (incf (%service-registry-cache-generation registry)))
    (setf (%service-registry-detached-p registry) t))
  registry)

(defun %service-registry-clear-cache (registry)
  "Invalidate singleton and effective-definition caches for REGISTRY and descendants."
  (dolist (target (cons registry (%service-registry-descendants registry)))
    (with-lock ((%service-registry-lock target))
      (clrhash (%service-registry-definition-cache target))
      (incf (%service-registry-cache-generation target)))
    (dolist (current (%service-registry-chain target))
      (let ((definitions '()))
        (with-lock ((%service-registry-lock current))
          (maphash (lambda (id definition)
                     (declare (ignore id))
                     (push definition definitions))
                   (%service-registry-definitions current)))
        (dolist (definition definitions)
          (%service-definition-cache-clear definition target))))))

(defun %normalize-service-factory (factory)
  (cond
    ((functionp factory) factory)
    ((and factory (symbolp factory) (fboundp factory)) (symbol-function factory))
    (t nil)))

(defun %service-contract-version-valid-p (version)
  (and (stringp version)
       (plusp (length version))
       (every (lambda (character)
                (or (digit-char-p character) (char= character #\.)))
              version)))

(defun %service-contract-major-version (version)
  (let ((dot (position #\. version)))
    (parse-integer (if dot (subseq version 0 dot) version))))

(defun service-contract-version-compatible-p (available required)
  "Return true when AVAILABLE contract version satisfies REQUIRED.

Both versions are dotted numeric strings. The major version must match and
AVAILABLE must be greater than or equal to REQUIRED."
  (unless (and (%service-contract-version-valid-p available)
               (%service-contract-version-valid-p required))
    (return-from service-contract-version-compatible-p nil))
  (and (= (%service-contract-major-version available)
          (%service-contract-major-version required))
       (>= (compare-versions available required) 0)))

(defun %service-registry-add-listener (registry listener)
  (check-type registry service-registry)
  (check-type listener function)
  (with-lock ((%service-registry-lock registry))
    (setf (%service-registry-listeners registry)
          (append (%service-registry-listeners registry) (list listener))))
  listener)

(defun %service-registry-notify-listeners (registry type id definition)
  (when definition
    (let* ((change (list :type type
                         :id id
                         :contract-version
                         (service-definition-contract-version definition)
                         :owner (service-definition-owner definition)))
           (listeners
             (with-lock ((%service-registry-lock registry))
               (copy-list (%service-registry-listeners registry)))))
      (dolist (listener listeners)
        (handler-case
            (funcall listener change)
          (error (condition)
            (with-lock ((%service-registry-lock registry))
              (setf (%service-registry-listener-errors registry)
                    (append (%service-registry-listener-errors registry)
                            (list (list :listener listener
                                        :condition condition
                                        :change change))))))))
      change)))

(defun %service-registry-remove-local (registry id definition)
  (let ((removed nil))
    (with-lock ((%service-registry-lock registry))
      (let ((current (gethash id (%service-registry-definitions registry))))
        (when (eq current definition)
          (remhash id (%service-registry-definitions registry))
          (setf (%service-registry-order registry)
                (remove id (%service-registry-order registry) :test #'eq))
          (setf removed t))))
    (when removed
      (%service-registry-clear-cache registry)
      (%service-registry-notify-listeners registry :unregistered id definition))
    removed))

(defun %service-registry-dispose-local (registry)
  "Remove all local definitions from REGISTRY, restoring parent lookup."
  (check-type registry service-registry)
  (let ((entries '()))
    (with-lock ((%service-registry-lock registry))
      (dolist (id (%service-registry-order registry))
        (let ((definition (gethash id (%service-registry-definitions registry))))
          (when definition
            (push (cons id definition) entries))))
      (clrhash (%service-registry-definitions registry))
      (setf (%service-registry-order registry) '()))
    (setf entries (nreverse entries))
    (%service-registry-clear-cache registry)
    (dolist (entry entries)
      (%service-registry-notify-listeners registry :unregistered
                                          (car entry) (cdr entry)))
    (length entries)))

(defun service-registry-register (registry id &key dependencies inject factory
                                               (value nil value-supplied-p)
                                               (scope :singleton) owner
                                               (contract-version "1.0")
                                               (own-resource-p t))
  "Register a service definition ID in REGISTRY and return an EFFECT that
unregisters it when disposed.

DEPENDENCIES is a list of service ids resolved before this service. INJECT,
when supplied, is a plist mapping factory argument keys to dependency ids; by
default each dependency is injected under its own id. FACTORY is called with
(DEPENDENCY-PLIST CONTEXT) and VALUE supplies a constant service; specify
exactly one. SCOPE is :SINGLETON (cached first resolution) or :TRANSIENT
(resolved on every lookup). OWNER is optional metadata (for example a plugin
id). A local definition shadows a parent registry definition while registered.
When OWN-RESOURCE-P is true and a resource owner is active, the returned
resource is also owned by that owner."
  (check-type registry service-registry)
  (unless (and id (symbolp id))
    (error 'invalid-service-definition
           :reason (format nil "Service id must be a non-nil symbol, got ~S." id)))
  (unless (%service-contract-version-valid-p contract-version)
    (error 'invalid-service-definition
           :reason (format nil "Service contract version must be a dotted numeric string, got ~S."
                           contract-version)))
  (let ((kernel (%service-registry-kernel registry)))
    (when kernel
      (%enforce-protected-service-provision kernel id contract-version
                                            *current-plugin-id*)))
  (when (%service-registry-local-definition registry id)
    (error 'duplicate-service :service-id id))
  (unless (member scope '(:singleton :transient) :test #'eq)
    (error 'invalid-service-definition
           :reason (format nil "Service scope must be :SINGLETON or :TRANSIENT, got ~S."
                           scope)))
  (let* ((raw-factory factory)
         (factory (when raw-factory (%normalize-service-factory raw-factory))))
    (when (and raw-factory (null factory))
      (error 'invalid-service-definition
             :reason (format nil "Service factory must be a function or fbound symbol, got ~S."
                             raw-factory)))
    (when (and factory value-supplied-p)
      (error 'invalid-service-definition
             :reason "Specify exactly one of :FACTORY or :VALUE for a service."))
    (when (and (null factory) (not value-supplied-p))
      (error 'invalid-service-definition
             :reason "Service definition requires :FACTORY or :VALUE."))
    (let* ((dependencies (%validate-service-dependencies dependencies))
           (inject (%normalize-service-inject inject dependencies))
           (definition
             (make-instance 'service-definition
                            :id id
                            :dependencies dependencies
                            :inject inject
                            :factory factory
                            :value value
                            :value-supplied-p value-supplied-p
                            :scope scope
                            :owner owner
                            :contract-version contract-version))
           (effect (make-scope-resource
                    (lambda ()
                      (%service-registry-remove-local registry id definition))
                    :description (format nil "service ~S" id)
                    :owner owner)))
      (with-lock ((%service-registry-lock registry))
        (when (nth-value 1 (gethash id (%service-registry-definitions registry)))
          (error 'duplicate-service :service-id id))
        (setf (gethash id (%service-registry-definitions registry)) definition)
        (setf (%service-registry-order registry)
              (append (%service-registry-order registry) (list id))))
      (%service-registry-clear-cache registry)
      (%service-registry-notify-listeners registry :registered id definition)
      (when own-resource-p
        (own-resource-in-current-owner effect))
      effect)))

(defun service-definition-value-supplied-p (definition)
  "Return true when DEFINITION supplies a constant :VALUE rather than a factory."
  (check-type definition service-definition)
  (%service-definition-value-supplied-p definition))

(defun %service-registry-find-uncached (registry id)
  (loop for current = registry then (%service-registry-lookup-parent current)
        while current
        do (multiple-value-bind (definition found-p)
               (with-lock ((%service-registry-lock current))
                 (gethash id (%service-registry-definitions current)))
             (when found-p
               (return-from %service-registry-find-uncached definition))))
  nil)

(defun service-registry-find (registry id)
  "Return the effective SERVICE-DEFINITION for ID in REGISTRY, or NIL.

Root registries read their local definition table directly. Child overlay
registries cache effective lookups with mutation-generation invalidation so
scoped lookups avoid repeated ancestor-chain traversal."
  (check-type registry service-registry)
  (cond
    ((or (null (service-registry-parent registry))
         (%service-registry-isolated-p registry))
     (with-lock ((%service-registry-lock registry))
       (gethash id (%service-registry-definitions registry))))
    ((%service-registry-detached-p registry)
     (%service-registry-find-uncached registry id))
    (t
     (multiple-value-bind (cached found-p generation)
         (with-lock ((%service-registry-lock registry))
           (multiple-value-bind (cached found-p)
               (gethash id (%service-registry-definition-cache registry))
             (values cached found-p
                     (%service-registry-cache-generation registry))))
       (if found-p
           (if (eq cached +missing-service-definition+) nil cached)
           (let ((definition (%service-registry-find-uncached registry id)))
             (with-lock ((%service-registry-lock registry))
               (when (= generation (%service-registry-cache-generation registry))
                 (setf (gethash id (%service-registry-definition-cache registry))
                       (if definition definition +missing-service-definition+))))
             definition))))))

(defun service-registry-ids (registry &key include-inherited)
  "Return local service ids in registration order.

With INCLUDE-INHERITED true return effective ids across the ancestor chain,
keeping a parent position when a local override has the same id and appending
new local ids."
  (check-type registry service-registry)
  (if (not include-inherited)
      (with-lock ((%service-registry-lock registry))
        (copy-list (%service-registry-order registry)))
      (let ((ids '()))
        (dolist (current (%service-registry-chain registry) (copy-list ids))
          (dolist (id (with-lock ((%service-registry-lock current))
                        (copy-list (%service-registry-order current))))
            (unless (member id ids :test #'eq)
              (setf ids (append ids (list id)))))))))

(defun service-registry-unregister (registry id)
  "Unregister local service ID from REGISTRY, returning true when removed.

Looks only in REGISTRY's local definitions so a child registry cannot remove a
parent definition; removing a local override restores parent lookup."
  (check-type registry service-registry)
  (let ((definition (%service-registry-local-definition registry id)))
    (if definition
        (%service-registry-remove-local registry id definition)
        nil)))

(defun %resolve-service-dependency (registry dependency parent stack context)
  (let ((definition (service-registry-find registry dependency)))
    (unless definition
      (error 'missing-service-dependency
             :service-id parent
             :dependency dependency)))
  (service-registry-resolve registry dependency :context context :stack stack))

(defun service-registry-resolve (registry id &key context (stack nil))
  "Resolve service ID through REGISTRY, injecting declared dependencies.

Signals UNKNOWN-SERVICE when ID is absent, MISSING-SERVICE-DEPENDENCY for a
missing dependency, SERVICE-DEPENDENCY-CYCLE on cycles, and
SERVICE-FACTORY-ERROR when a factory fails. :SINGLETON values are cached on
the definition; :TRANSIENT values are recomputed each call. STACK is internal
cycle tracking."
  (check-type registry service-registry)
  (let ((definition (service-registry-find registry id)))
    (unless definition
      (error 'unknown-service :service-id id))
    (when (member id stack :test #'eq)
      (error 'service-dependency-cycle
             :service-ids (reverse (cons id stack))))
    (when (and (eq (service-definition-scope definition) :singleton)
               (not (%service-registry-detached-p registry)))
      (multiple-value-bind (value found-p)
          (%service-definition-cache-get definition registry)
        (when found-p
          (return-from service-registry-resolve value))))
    (let* ((next-stack (cons id stack))
           (values-by-id
             (loop for dependency in (service-definition-dependencies definition)
                   collect (cons dependency
                                 (%resolve-service-dependency
                                  registry dependency id next-stack context))))
           (injected
             (loop for (key service-id) on (service-definition-inject definition) by #'cddr
                   for pair = (assoc service-id values-by-id :test #'eq)
                   collect key
                   collect (cdr pair)))
           (value
             (cond
               ((%service-definition-value-supplied-p definition)
                (service-definition-value definition))
               (t
                (handler-case
                    (funcall (service-definition-factory definition) injected context)
                  (error (condition)
                    (error 'service-factory-error
                           :service-id id
                           :cause condition)))))))
      (when (and (eq (service-definition-scope definition) :singleton)
                 (not (%service-registry-detached-p registry)))
        (%service-definition-cache-set definition registry value))
      value)))


(defun context-service-registry (context)
  "Return the service registry associated with CONTEXT, or NIL.

The lookup checks CONTEXT and its context ancestors for a bound service
registry. A context associated with a registry treats that registry as the
authoritative service source."
  (check-type context context)
  (loop for current = context then (%context-lookup-parent current)
        while current
        for registry = (%context-local-service-registry current)
        when registry do (return registry)))

(defun context-bind-service-registry (context registry)
  "Bind REGISTRY as CONTEXT's local authoritative service registry.

Returns CONTEXT. Bindings are explicit context wiring; normal kernel and scope
creation establish them automatically."
  (check-type context context)
  (check-type registry service-registry)
  (with-lock ((%context-lock context))
    (%context-live-p context 'context-bind-service-registry)
    (setf (%context-local-service-registry context) registry))
  context)

(defun ensure-context-service-registry (context)
  "Return CONTEXT's bound service registry, creating one when absent.

A root standalone context receives a new authoritative registry bound locally.
Child contexts inherit an ancestor registry when one exists. Returns the
effective registry."
  (check-type context context)
  (or (context-service-registry context)
      (let ((registry (make-service-registry :isolated (context-isolated-p context))))
        (context-bind-service-registry context registry)
        registry)))

(defun context-install-service (context id value &key (contract-version "1.0") owner)
  "Register VALUE as service ID in CONTEXT's authoritative service registry.

Creates and binds a standalone registry when CONTEXT has none. Standalone
registries allow replacing an existing local definition; kernel-bound
registries enforce normal duplicate/protection rules. Returns VALUE."
  (check-type context context)
  (check-type id (and symbol (not null)))
  (let* ((registry (ensure-context-service-registry context))
         (existing (%service-registry-local-definition registry id)))
    (when (and existing (null (%service-registry-kernel registry)))
      (service-registry-unregister registry id))
    (service-registry-register registry id
                               :value value
                               :contract-version contract-version
                               :owner owner))
  value)

(defun context-resolve-service (context id)
  "Resolve service ID through CONTEXT's bound service registry.

Returns (VALUES VALUE FOUND-P). Contexts without a bound service registry
resolve nothing; there is no context-key fallback."
  (check-type context context)
  (check-type id (and symbol (not null)))
  (let ((registry (context-service-registry context)))
    (if registry
        (let ((definition (service-registry-find registry id)))
          (if definition
              (values (service-registry-resolve registry id :context context) t)
              (values nil nil)))
        (values nil nil))))

(defun service-inject (registry ids &key context)
  "Resolve IDS and return a plist mapping each id to its service value."
  (check-type registry service-registry)
  (unless (listp ids)
    (error 'invalid-service-definition
           :reason (format nil "Service injection ids must be a list, got ~S." ids)))
  (loop for id in ids
        append (list id (service-registry-resolve registry id :context context))))

(defun service-registry-reset-cache (registry &key include-inherited)
  "Clear cached singleton values for REGISTRY and return REGISTRY.

By default only local definitions are reset; INCLUDE-INHERITED true also resets
definitions visible from parent registries for this registry."
  (check-type registry service-registry)
  (let ((registries (if include-inherited
                        (%service-registry-chain registry)
                        (list registry))))
    (dolist (target registries)
      (let ((definitions '()))
        (with-lock ((%service-registry-lock target))
          (maphash (lambda (id definition)
                     (declare (ignore id))
                     (push definition definitions))
                   (%service-registry-definitions target)))
        (dolist (definition definitions)
          (%service-definition-cache-clear definition target)))))
  registry)
