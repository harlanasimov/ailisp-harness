(in-package #:ailh-kernel)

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

(defun context-kernel (context)
  "Return the Kernel associated with CONTEXT's service registry, or NIL.

This bridges upper-layer execution context propagation to Kernel-scoped
mechanisms such as managed Fibers and Effect pipelines without exposing
service-registry internals."
  (check-type context context)
  (let ((registry (context-service-registry context)))
    (and registry (%service-registry-kernel registry))))
