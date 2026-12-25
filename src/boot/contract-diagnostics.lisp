(in-package #:ailh-boot)

(defun %bootstrap-contract-descriptor-entry (descriptor contract)
  (let* ((service-id (getf contract :id))
         (version (or (getf contract :version) "1.0"))
         (protected (protected-service-contract service-id)))
    (when (and service-id (symbolp service-id))
      (list :service-id service-id
            :contract-version version
            :provider-plugin (plugin-descriptor-id descriptor)
            :provider-system (plugin-descriptor-system descriptor)
            :protected-p (not (null protected))
            :category (getf protected :category)
            :permissions (let ((permission (getf protected :permission)))
                            (if permission (list permission) '()))
            :required-services
            (mapcar (lambda (entry) (getf entry :id))
                    (plugin-descriptor-required-service-injections descriptor))
            :optional-services
            (mapcar (lambda (entry) (getf entry :id))
                    (plugin-descriptor-optional-service-injections descriptor))))))

(defun bootstrap-service-contract-matrix ()
  "Return service contract entries generated from the built-in core catalog.

Entries are aggregated by service ID with provider plugin/system lists,
contract versions, protected metadata, and required/optional services."
  (let* ((catalog (default-core-plugin-catalog))
         (descriptors (core-plugin-catalog-descriptors catalog))
         (entries '())
         (by-id (make-hash-table :test #'eq)))
    (dolist (descriptor descriptors)
      (dolist (contract (plugin-descriptor-service-contracts descriptor))
        (let ((entry (%bootstrap-contract-descriptor-entry descriptor contract)))
          (when entry
            (push entry entries)
            (push entry (gethash (getf entry :service-id) by-id))))))
    (let ((matrix '()))
      (maphash
       (lambda (service-id service-entries)
         (let* ((sorted (sort (copy-list service-entries)
                              #'string<
                              :key (lambda (entry)
                                     (symbol-name
                                      (getf entry :provider-plugin)))))
                (first (first sorted))
                (versions (remove-duplicates
                           (mapcar (lambda (entry)
                                     (getf entry :contract-version))
                                   sorted)
                           :test #'equal)))
           (push (list :service-id service-id
                       :contract-version (if (= (length versions) 1)
                                             (first versions)
                                             versions)
                       :provider-plugins
                       (mapcar (lambda (entry) (getf entry :provider-plugin))
                               sorted)
                       :provider-systems
                       (remove-duplicates
                        (mapcar (lambda (entry) (getf entry :provider-system))
                                sorted)
                        :test #'equal)
                       :protected-p (getf first :protected-p)
                       :category (getf first :category)
                       :permissions (copy-list (getf first :permissions))
                       :required-services
                       (sort (remove-duplicates
                              (loop for entry in sorted
                                    append (copy-list
                                            (getf entry :required-services)))
                              :test #'eq)
                             #'string< :key #'symbol-name)
                       :optional-services
                       (sort (remove-duplicates
                              (loop for entry in sorted
                                    append (copy-list
                                            (getf entry :optional-services)))
                              :test #'eq)
                             #'string< :key #'symbol-name))
                 matrix)))
       by-id)
      (sort matrix #'string< :key (lambda (entry)
                                    (symbol-name (getf entry :service-id)))))))

(defun %bootstrap-contract-issue (code service-id &rest details)
  (append (list :code code :service-id service-id) details))

(defun bootstrap-service-contract-diagnostics ()
  "Return generated diagnostics for built-in service contracts and protected services."
  (let* ((matrix (bootstrap-service-contract-matrix))
         (by-id (make-hash-table :test #'eq))
         (issues '()))
    (dolist (entry matrix)
      (setf (gethash (getf entry :service-id) by-id) entry))
    (dolist (entry matrix)
      (let ((service-id (getf entry :service-id))
            (version (getf entry :contract-version)))
        (unless (stringp version)
          (push (%bootstrap-contract-issue
                 :service-contract-version-conflict service-id
                 :versions (copy-list version))
                issues))
        (when (getf entry :protected-p)
          (unless (getf entry :category)
            (push (%bootstrap-contract-issue
                   :protected-contract-missing-category service-id)
                  issues))
          (unless (getf entry :permissions)
            (push (%bootstrap-contract-issue
                   :protected-contract-missing-permission service-id)
                  issues)))))
    (dolist (protected (protected-service-contracts))
      (let* ((service-id (getf protected :id))
             (entry (gethash service-id by-id))
             (version (getf protected :contract-version)))
        (unless entry
          (push (%bootstrap-contract-issue
                 :protected-contract-missing-provider service-id
                 :required-version version)
                issues))
        (when entry
          (let ((actual (getf entry :contract-version)))
            (unless (equal actual version)
              (push (%bootstrap-contract-issue
                     :protected-contract-version-mismatch service-id
                     :required-version version
                     :actual-version actual)
                    issues)))
          (unless (eq (getf entry :category) (getf protected :category))
            (push (%bootstrap-contract-issue
                   :protected-contract-category-mismatch service-id
                   :required-category (getf protected :category)
                   :actual-category (getf entry :category))
                  issues))
          (unless (member (getf protected :permission)
                          (getf entry :permissions) :test #'eq)
            (push (%bootstrap-contract-issue
                   :protected-contract-permission-mismatch service-id
                   :required-permission (getf protected :permission)
                   :actual-permissions (getf entry :permissions))
                  issues)))))
    (dolist (descriptor (core-plugin-catalog-descriptors
                         (default-core-plugin-catalog)))
      (let ((plugin-id (plugin-descriptor-id descriptor)))
        (dolist (injection (plugin-descriptor-required-service-injections descriptor))
          (let* ((service-id (getf injection :id))
                 (required-version (or (getf injection :contract-version) "1.0"))
                 (entry (gethash service-id by-id)))
            (unless entry
              (push (%bootstrap-contract-issue
                     :required-service-contract-missing service-id
                     :provider-plugin plugin-id
                     :required-version required-version)
                    issues))
            (when (and entry (stringp (getf entry :contract-version)))
              (unless (%bootstrap-service-contract-version-compatible-p
                       (getf entry :contract-version) required-version)
                (push (%bootstrap-contract-issue
                       :required-service-contract-version-mismatch service-id
                       :provider-plugin plugin-id
                       :required-version required-version
                       :available-version (getf entry :contract-version))
                      issues)))))))
    (setf issues
          (sort (remove-duplicates issues :test #'equal)
                (lambda (left right)
                  (let ((left-key (format nil "~A/~A"
                                          (getf left :service-id)
                                          (getf left :code)))
                        (right-key (format nil "~A/~A"
                                           (getf right :service-id)
                                           (getf right :code))))
                    (string< left-key right-key)))))
    (list :ok (null issues)
          :summary (list :contracts (length matrix)
                         :protected-contracts
                         (count-if (lambda (entry)
                                     (getf entry :protected-p))
                                   matrix)
                         :issue-count (length issues))
          :issues issues
          :contracts matrix)))

(defun bootstrap-contract-diagnostics
    (&key (event-registry (current-event-registry)))
  "Return generated diagnostics for service contracts and event descriptors."
  (let* ((services (bootstrap-service-contract-diagnostics))
         (events (event-registry-contract-report event-registry)))
    (list :ok (and (getf services :ok) (getf events :ok))
          :summary (list :service-contracts
                         (getf (getf services :summary) :contracts)
                         :protected-contracts
                         (getf (getf services :summary) :protected-contracts)
                         :event-descriptors
                         (getf (getf events :summary) :descriptors)
                         :key-events
                         (getf (getf events :summary) :key-events)
                         :issue-count
                         (+ (length (getf services :issues))
                            (length (getf events :issues))))
          :issues (append (copy-tree (getf services :issues))
                          (copy-tree (getf events :issues)))
          :service-contracts services
          :event-contracts events)))
