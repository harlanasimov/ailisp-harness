(in-package #:ailh-application)

;;; Profile provider and routing configuration adapters

(defun application-install-profile-providers (context providers model-routes)
  "Install profile PROVIDERS and MODEL-ROUTES on CONTEXT."
  (dolist (config providers)
    (install-provider-from-config context config))
  (install-model-routes-from-config context model-routes)
  nil)

(defun application-provider-default-model (context provider-id)
  "Return PROVIDER-ID's routing default model when it names a routing provider."
  (let ((route-provider
          (and provider-id
               (handler-case
                   (let ((registry (context-provider-registry context)))
                     (provider-registry-find registry provider-id))
                 (provider-registry-missing () nil)))))
    (and (typep route-provider 'routing-provider)
         (routing-provider-default-model route-provider))))
