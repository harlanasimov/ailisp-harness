(in-package #:ailh-kernel)

;;; Protected service contracts and runtime provision enforcement.

(defun kernel-register-protected-service
    (kernel service-id &key permission (contract-version "1.0"))
  "Register SERVICE-ID as a protected kernel service contract on KERNEL.

PERMISSION is the plugin permission required to provide the service.
CONTRACT-VERSION is the protected contract version. Returns the contract
property list."
  (check-type kernel kernel)
  (unless (and service-id (symbolp service-id))
    (error 'invalid-service-definition
           :reason (format nil "Protected service id must be a non-nil symbol, got ~S."
                           service-id)))
  (unless (and permission (symbolp permission))
    (error 'invalid-service-definition
           :reason (format nil "Protected service permission must be a non-nil symbol, got ~S."
                           permission)))
  (unless (%service-contract-version-valid-p contract-version)
    (error 'invalid-service-definition
           :reason (format nil "Protected service contract version must be a dotted numeric string, got ~S."
                           contract-version)))
  (let ((contract (list :id service-id
                        :permission permission
                        :contract-version contract-version)))
    (setf (gethash service-id (%kernel-protected-services kernel)) contract)
    contract))

(defun kernel-protected-service-contract (kernel service-id)
  "Return the protected service contract for SERVICE-ID on KERNEL, or NIL."
  (check-type kernel kernel)
  (copy-tree (gethash service-id (%kernel-protected-services kernel))))

(defun %enforce-protected-service-provision
    (kernel service-id contract-version plugin-id)
  (when kernel
    (let ((contract (kernel-protected-service-contract kernel service-id)))
      (when contract
        (let* ((plugin (and plugin-id (kernel-find-plugin kernel plugin-id)))
               (trusted-p (and plugin (slot-value plugin 'trusted-p)))
               (permissions (and plugin (slot-value plugin 'permissions)))
               (required-permission (getf contract :permission))
               (required-version (getf contract :contract-version)))
          (cond
            ((not trusted-p)
             (error 'protected-service-violation
                    :service-id service-id
                    :plugin-id plugin-id
                    :required-permission required-permission
                    :trusted-p nil
                    :reason
                    (format nil "Plugin ~S is not trusted to provide protected service ~S; explicit profile :TRUSTED-PLUGINS authorization is required."
                            plugin-id service-id)))
            ((and required-permission
                  (not (member required-permission permissions :test #'eq)))
             (error 'protected-service-violation
                    :service-id service-id
                    :plugin-id plugin-id
                    :required-permission required-permission
                    :trusted-p t
                    :reason
                    (format nil "Plugin ~S lacks required permission ~S for protected service ~S."
                            plugin-id required-permission service-id)))
            ((not (service-contract-version-compatible-p contract-version
                                                         required-version))
             (error 'protected-service-violation
                    :service-id service-id
                    :plugin-id plugin-id
                    :required-permission required-permission
                    :trusted-p t
                    :reason
                    (format nil "Protected service ~S requires contract ~S, got ~S."
                            service-id required-version contract-version)))))))))
