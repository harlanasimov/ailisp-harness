(in-package #:ailh-boot)

(defparameter +protected-plugin-permissions+
  '(:security :execution :approval :policy :session-persistence)
  "Plugin permissions recognized for protected service contracts.")

(defparameter +protected-service-contracts+
  (list
   (list :id :security-manager
         :contract-version "1.0"
         :category :security
         :permission :security
         :description "Security manager authorization, policy, and approval pipeline contract.")
   (list :id :security-policy
         :contract-version "1.0"
         :category :policy
         :permission :policy
         :description "Security policy evaluation contract.")
   (list :id :execution-service
         :contract-version "1.0"
         :category :execution
         :permission :execution
         :description "Protected execution service contract.")
   (list :id :execution
         :contract-version "1.0"
         :category :execution
         :permission :execution
         :description "Protected execution adapter contract.")
   (list :id :approval-service
         :contract-version "1.0"
         :category :approval
         :permission :approval
         :description "Protected approval coordination contract.")
   (list :id :approval
         :contract-version "1.0"
         :category :approval
         :permission :approval
         :description "Protected approval gate contract.")
   (list :id :policy-service
         :contract-version "1.0"
         :category :policy
         :permission :policy
         :description "Protected policy evaluation service contract.")
   (list :id :policy
         :contract-version "1.0"
         :category :policy
         :permission :policy
         :description "Protected policy contract.")
   (list :id :session-persistence
         :contract-version "1.0"
         :category :session-persistence
         :permission :session-persistence
         :description "Protected durable session persistence contract.")
   (list :id :session-backend
         :contract-version "1.0"
         :category :session-persistence
         :permission :session-persistence
         :description "Protected session backend persistence contract.")
   (list :id :session-backend-provider
         :contract-version "1.0"
         :category :session-persistence
         :permission :session-persistence
         :description "Protected session backend storage provider contract.")
   (list :id :persistence-service
         :contract-version "1.0"
         :category :session-persistence
         :permission :session-persistence
         :description "Protected persistence service contract.")
   (list :id :persistence-backend-provider
         :contract-version "1.0"
         :category :session-persistence
         :permission :session-persistence
         :description "Protected persistence storage provider contract."))
  "Protected/trusted service contracts that require explicit trust and permission.")

(defun protected-service-contracts ()
  "Return fresh copies of all protected service contract definitions."
  (copy-tree +protected-service-contracts+))

(defun protected-service-contract (service-id)
  "Return the protected service contract for SERVICE-ID, or NIL."
  (let ((normalized (%normalize-core-plugin-id service-id)))
    (find normalized +protected-service-contracts+
          :key (lambda (contract) (getf contract :id))
          :test #'eq)))

(defun protected-service-p (service-id)
  "Return true when SERVICE-ID names a protected service contract."
  (not (null (protected-service-contract service-id))))

(defun plugin-permission-p (permission)
  "Return true when PERMISSION is a recognized protected plugin permission."
  (member permission +protected-plugin-permissions+ :test #'eq))

(defun plugin-permission-satisfies-p (permissions required)
  "Return true when plugin PERMISSIONS satisfy REQUIRED protected permission."
  (or (null required)
      (and (listp permissions)
           (member required permissions :test #'eq))))

(defun plugin-descriptor-protected-services (descriptor)
  "Return protected contract entries declared by plugin DESCRIPTOR service contracts."
  (let ((services '()))
    (dolist (contract (plugin-descriptor-service-contracts descriptor))
      (let ((service-id (and (listp contract) (getf contract :id))))
        (when service-id
          (let ((protected (protected-service-contract service-id)))
            (when (and protected
                       (not (member (getf protected :id) services
                                    :key (lambda (entry) (getf entry :id))
                                    :test #'eq)))
              (setf services (append services (list protected))))))))
    services))

