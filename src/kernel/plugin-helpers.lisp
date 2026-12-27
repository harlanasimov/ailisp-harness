(in-package #:ailh-kernel)

(defun %require-plugin-scope (operation)
  (or *current-plugin-scope*
      (error 'invalid-scope
             :reason (format nil "~A requires an active plugin scope." operation))))

(defun plugin-register-resource (function &key description)
  "Create an effect and attach it to the current plugin scope.

Plugins call this during initialize/start to register reversible
contributions; stopping, unloading, or failed start disposes them."
  (let ((scope (%require-plugin-scope 'plugin-register-resource))
        (owner *current-plugin-id*))
    (scope-add-resource scope
                      (make-scope-resource function
                                   :description description
                                   :owner owner))))

(defun plugin-contribute (namespace id value &key replace
                                                    (scope nil scope-supplied-p))
  "Register a scoped contribution and return its effect.

The contribution is registered in SCOPE when supplied, otherwise in the current
plugin scope. When a different target scope is used, a wrapper effect in the
current plugin scope also disposes the contribution on stop/unload/failed
start. Namespace-specific validation runs through
PLUGIN-CONTRIBUTION-VALIDATION-ERROR; conflicting ids signal
DUPLICATE-SCOPE-CONTRIBUTION unless :REPLACE is true."
  (let* ((plugin-scope (%require-plugin-scope 'plugin-contribute))
         (target-scope (if scope-supplied-p scope plugin-scope)))
    (check-type target-scope scope)
    (let ((validation-error
            (plugin-contribution-validation-error namespace id value)))
      (when validation-error
        (error 'invalid-plugin-contribution
               :namespace namespace
               :id id
               :reason validation-error)))
    (let ((effect (scope-register target-scope namespace id value
                                  :owner *current-plugin-id*
                                  :replace replace)))
      (when (and (not (eq target-scope plugin-scope))
                 (null (current-resource-owner)))
        (handler-case
            (plugin-register-resource
             (lambda () (scope-resource-dispose effect))
             :description (format nil "dispose contribution ~S/~S"
                                  namespace id))
          (error (condition)
            (scope-resource-dispose effect)
            (error condition))))
      effect)))

(defun plugin-provide-service (id &key dependencies inject factory
                                         (value nil value-supplied-p)
                                         (scope :singleton) (contract-version "1.0"))
  "Register service ID in the current kernel and attach its disposer to the
current plugin scope. Returns the SERVICE-DEFINITION."
  (let ((kernel (or *current-kernel*
                    (error 'invalid-service-definition
                           :reason "plugin-provide-service requires an active kernel.")))
        (plugin-scope (%require-plugin-scope 'plugin-provide-service)))
    (%enforce-protected-service-provision kernel id contract-version
                                          *current-plugin-id*)
    (let* ((registry (kernel-service-registry kernel))
           (existing (%service-registry-local-definition registry id)))
      (when (and existing
                 (null (service-definition-owner existing))
                 value-supplied-p
                 (service-definition-value-supplied-p existing)
                 (eq (service-definition-value existing) value))
        (let ((effect (make-scope-resource
                      (lambda () (service-registry-unregister registry id))
                      :description (format nil "adopted service ~S" id)
                      :owner *current-plugin-id*)))
          (scope-add-resource plugin-scope effect)
          (return-from plugin-provide-service
            (service-registry-find registry id))))
      (let ((effect (apply #'service-registry-register
                           registry
                           id
                           (append (list :dependencies dependencies
                                         :inject inject
                                         :factory factory
                                         :scope scope
                                         :owner *current-plugin-id*
                                         :contract-version contract-version)
                                   (when value-supplied-p (list :value value))))))
        (unless (current-resource-owner)
          (scope-add-resource plugin-scope effect))
        (service-registry-find registry id)))))

(defun plugin-listen-event (type handler &key (priority 0) once-p)
  "Register a global typed event listener whose disposer is owned by the current
plugin scope. Returns the listener EFFECT."
  (let ((kernel (or *current-kernel*
                    (error 'invalid-event-handler
                           :reason "plugin-listen-event requires an active kernel.")))
        (plugin-scope (%require-plugin-scope 'plugin-listen-event)))
    (let ((effect (event-bus-register (kernel-event-bus kernel)
                                           type handler
                                           :priority priority
                                           :once-p once-p
                                           :owner *current-plugin-id*)))
      (unless (current-resource-owner)
        (scope-add-resource plugin-scope effect))
      effect)))
