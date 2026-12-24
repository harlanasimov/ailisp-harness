(in-package #:ailh-boot)

(defun %bootstrap-composition-contract-entry (contract)
  (let ((service-id (getf contract :id))
        (contract-version (or (getf contract :version) "1.0")))
    (when (and service-id (symbolp service-id) (stringp contract-version))
      (list :service-id service-id
            :contract-version (copy-seq contract-version)))))

(defun %bootstrap-composition-plugin-entry (plugin)
  (list :plugin-id (plugin-id plugin)
        :version (plugin-version plugin)
        :status (plugin-status plugin)
        :service-contracts
        (sort (remove nil
                      (mapcar #'%bootstrap-composition-contract-entry
                              (plugin-service-contracts plugin)))
              #'string<
              :key (lambda (contract)
                     (symbol-name (getf contract :service-id))))))

(defun %bootstrap-composition-service-provider (registry service-id)
  (let ((definition (service-registry-find registry service-id)))
    (when definition
      (let ((owner (service-definition-owner definition)))
        (list :service-id service-id
              :plugin-id (or owner :bootstrap-host)
              :contract-version (copy-seq
                                 (service-definition-contract-version definition))
              :protected-p (protected-service-p service-id))))))

(defun bootstrap-host-plugin-composition (host)
  "Return the effective plugin composition snapshot for HOST.

The snapshot records plugin ids, versions, statuses, declared service
contracts, and effective service providers with contract versions and
protected-contract flags. It is safe to store in session metadata, export, and
control wire responses."
  (check-type host bootstrap-host)
  (let* ((kernel (bootstrap-host-kernel host))
         (registry (kernel-service-registry kernel))
         (plugins
           (sort (mapcar #'%bootstrap-composition-plugin-entry
                         (kernel-plugins kernel))
                 #'string<
                 :key (lambda (plugin)
                        (symbol-name (getf plugin :plugin-id)))))
         (providers
           (sort (loop for service-id
                         in (service-registry-ids registry :include-inherited t)
                       for provider =
                         (%bootstrap-composition-service-provider
                          registry service-id)
                       when provider
                         collect provider)
                 #'string<
                 :key (lambda (provider)
                        (symbol-name (getf provider :service-id))))))
    (list :schema-version 1
          :status :recorded
          :plugins plugins
          :service-providers providers)))
