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
   (list :id :execution-backend-registry
         :contract-version "1.0"
         :category :execution
         :permission :execution
         :description "Protected execution backend registry contract.")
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
         :description "Protected persistence storage provider contract.")
   (list :id :capability-service
         :contract-version "1.0"
         :category :security
         :permission :security
         :description "Protected capability issuance, delegation, validation, and revocation service contract.")
   (list :id :audit-service
         :contract-version "1.0"
         :category :security
         :permission :security
         :description "Protected correlated security audit service contract.")
   (list :id :security-pipeline
         :contract-version "1.0"
         :category :security
         :permission :security
         :description "Protected security decision pipeline service and factory contract.")
   (list :id :execution-usage-ledger
         :contract-version "1.0"
         :category :execution
         :permission :execution
         :description "Protected execution usage ledger and backend budget contract.")
   (list :id :execution-backend-local-process
         :contract-version "1.0"
         :category :execution
         :permission :execution
         :description "Protected local-process execution backend provider contract.")
   (list :id :execution-backend-terminal
         :contract-version "1.0"
         :category :execution
         :permission :execution
         :description "Protected terminal execution backend provider contract.")
   (list :id :execution-backend-browser
         :contract-version "1.0"
         :category :execution
         :permission :execution
         :description "Protected browser execution backend provider contract.")
   (list :id :execution-backend-computer
         :contract-version "1.0"
         :category :execution
         :permission :execution
         :description "Protected computer-use execution backend provider contract.")
   (list :id :execution-backend-worktree
         :contract-version "1.0"
         :category :execution
         :permission :execution
         :description "Protected worktree execution backend provider contract.")
   (list :id :browser-adapter
         :contract-version "1.0"
         :category :execution
         :permission :execution
         :description "Protected optional browser adapter provider contract.")
   (list :id :computer-use-adapter
         :contract-version "1.0"
         :category :execution
         :permission :execution
         :description "Protected optional computer-use adapter provider contract.")
   (list :id :model-gateway
         :contract-version "1.0"
         :category :policy
         :permission :policy
         :description "Protected model gateway, provider routing, model event, and usage/cost accounting contract.")
   (list :id :identity-service
         :contract-version "1.0"
         :category :identity
         :permission :security
         :description "Protected identity and principal registry and authentication provider contract.")
   (list :id :tenant-service
         :contract-version "1.0"
         :category :tenant
         :permission :security
         :description "Protected tenant boundary and trusted tenant-context contract.")
   (list :id :delegation-service
         :contract-version "1.0"
         :category :delegation
         :permission :security
         :description "Protected delegation chain, capability narrowing, and ancestor revocation contract.")
   (list :id :trust-service
         :contract-version "1.0"
         :category :trust
         :permission :security
         :description "Protected trust evidence, policy, and evaluation contract.")
   (list :id :federation-service
         :contract-version "1.0"
         :category :federation
         :permission :security
         :description "Protected identity federation and mapping adapter contract."))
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
    (dolist (contract (plugin-descriptor-provided-services descriptor))
      (let ((service-id (and (listp contract) (getf contract :id))))
        (when service-id
          (let ((protected (protected-service-contract service-id)))
            (when (and protected
                       (not (member (getf protected :id) services
                                    :key (lambda (entry) (getf entry :id))
                                    :test #'eq)))
              (setf services (append services (list protected))))))))
    services))

