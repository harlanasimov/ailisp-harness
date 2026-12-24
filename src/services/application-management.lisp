(in-package #:ailh-services)

;;; Application service plugin store, health report, and attachment ingestion facade

;;; Plugin store and health facade

(defun %service-plugin-store (service &key plugin-dir)
  (let* ((profile (application-service-profile service))
         (profile-dirs (and profile (headless-profile-plugin-directories profile)))
         (default-dirs (unless (or plugin-dir profile-dirs)
                         (default-plugin-directories)))
         (primary (cond
                    (plugin-dir (%resolve-profile-directory plugin-dir (uiop:getcwd)))
                    (profile-dirs (first profile-dirs))
                    (t (or (first default-dirs) (default-plugin-directory)))))
         (extras (cond
                   (plugin-dir profile-dirs)
                   (profile-dirs (rest profile-dirs))
                   (t (rest default-dirs)))))
    (make-plugin-store :directory primary :extra-directories extras)))

(defun %service-core-plugin-catalog (service)
  (let ((host (application-service-bootstrap-host service)))
    (or (and host (bootstrap-host-core-catalog host))
        (default-core-plugin-catalog))))

(defun %service-plugin-list-descriptors (builtin-catalog external-descriptors)
  (let ((seen (make-hash-table :test #'eq))
        (result '()))
    (flet ((add (descriptor)
             (let ((id (plugin-descriptor-id descriptor)))
               (unless (nth-value 1 (gethash id seen))
                 (setf (gethash id seen) t)
                 (setf result (append result (list descriptor)))))))
      (dolist (descriptor (core-plugin-catalog-descriptors builtin-catalog))
        (add descriptor))
      (dolist (descriptor external-descriptors)
        (add descriptor)))
    result))

(defun application-service-plugin-list (service &key plugin-dir)
  "List installed plugins through SERVICE."
  (let* ((store (%service-plugin-store service :plugin-dir plugin-dir))
         (kernel (let ((profile (application-service-profile service)))
                   (and profile (headless-profile-kernel profile))))
         (builtin-catalog (%service-core-plugin-catalog service))
         (descriptors (%service-plugin-list-descriptors
                       builtin-catalog (plugin-store-descriptors store)))
         (plugins (mapcar (lambda (descriptor)
                            (plugin-why store (plugin-descriptor-id descriptor)
                                        :kernel kernel
                                        :builtin-catalog builtin-catalog))
                          descriptors)))
    (list :ok t
          :directory (namestring (plugin-store-directory store))
          :directories (mapcar #'namestring (plugin-store-directories store))
          :builtin-plugin-ids (core-plugin-catalog-plugin-ids builtin-catalog)
          :plugins plugins)))

(defun application-service-plugin-add
    (service &key path force system id factory description plugin-dir)
  "Install a plugin directory through SERVICE."
  (let* ((store (%service-plugin-store service :plugin-dir plugin-dir))
         (kernel (let ((profile (application-service-profile service)))
                   (and profile (headless-profile-kernel profile))))
         (descriptor
           (if system
               (plugin-install-system store
                                      :id id :system system :factory factory
                                      :description description :force force)
               (plugin-install store path :force force))))
    (append (list :ok t :installed-p t)
            (plugin-why store (plugin-descriptor-id descriptor) :kernel kernel))))

(defun application-service-plugin-remove (service id &key plugin-dir)
  "Remove a plugin through SERVICE."
  (let* ((store (%service-plugin-store service :plugin-dir plugin-dir))
         (removed (plugin-remove store id)))
    (list :ok t :removed-p t
          :plugin-id id
          :path (namestring removed))))

(defun application-service-plugin-why (service id &key plugin-dir)
  "Explain plugin resolution and state through SERVICE."
  (let* ((store (%service-plugin-store service :plugin-dir plugin-dir))
         (kernel (let ((profile (application-service-profile service)))
                   (and profile (headless-profile-kernel profile))))
         (builtin-catalog (%service-core-plugin-catalog service)))
    (plugin-why store id :kernel kernel :builtin-catalog builtin-catalog)))

(defun %service-bootstrap-host-diagnostics (service stage)
  (let ((host (application-service-bootstrap-host service)))
    (and host (bootstrap-host-diagnostics host :stage stage))))

(defun %service-bootstrap-issues (diagnostics)
  (mapcar (lambda (issue)
            (append (list :kind :bootstrap) (copy-tree issue)))
          (getf diagnostics :issues)))

(defun application-service-plugin-doctor (service &key id plugin-dir)
  "Return plugin diagnostics for SERVICE, including bootstrap fail-fast issues."
  (let* ((store (%service-plugin-store service :plugin-dir plugin-dir))
         (profile (application-service-profile service))
         (kernel (and profile (headless-profile-kernel profile)))
         (builtin-catalog (%service-core-plugin-catalog service))
         (bootstrap-diagnostics
           (%service-bootstrap-host-diagnostics service :doctor))
         (bootstrap-issues (%service-bootstrap-issues bootstrap-diagnostics))
         (bootstrap-warnings
           (copy-tree (getf bootstrap-diagnostics :warnings))))
    (if id
        (let* ((why (plugin-why store id :kernel kernel
                                :builtin-catalog builtin-catalog))
               (issues (append
                        (mapcar (lambda (issue)
                                  (append (list :plugin-id (getf why :id)) issue))
                                (getf why :issues))
                        bootstrap-issues)))
          (list :ok (null issues)
                :plugins (list why)
                :issues issues
                :warnings bootstrap-warnings
                :bootstrap-diagnostics bootstrap-diagnostics))
        (let* ((report (plugin-doctor store :kernel kernel
                                      :builtin-catalog builtin-catalog))
               (issues (append (getf report :issues) bootstrap-issues)))
          (setf (getf report :ok) (null issues)
                (getf report :issues) issues
                (getf report :warnings) bootstrap-warnings
                (getf report :bootstrap-diagnostics) bootstrap-diagnostics)
          report))))

(defun application-service-plugin-reload (service id &key plugin-dir)
  "Reload a plugin through SERVICE."
  (let* ((store (%service-plugin-store service :plugin-dir plugin-dir))
         (kernel (let ((profile (application-service-profile service)))
                   (and profile (headless-profile-kernel profile)))))
    (append (list :ok t) (plugin-reload store id :kernel kernel))))

(defun application-service-plugin-restart (service id)
  "Restart a plugin through SERVICE."
  (let ((kernel (let ((profile (application-service-profile service)))
                  (and profile (headless-profile-kernel profile)))))
    (unless kernel
      (error 'invalid-cli-arguments
             :reason "plugin restart requires a profile with a kernel."))
    (append (list :ok t) (plugin-restart kernel id))))

(defun application-service-health-report (service &key plugin-dir)
  "Return the management health report for SERVICE including bootstrap diagnostics."
  (let* ((host (%service-host service))
         (bootstrap-host (application-service-bootstrap-host service))
         (profile (application-service-profile service))
         (runtime (application-service-runtime service))
         (diagnostics (control-host-diagnostics host))
         (store (%service-plugin-store service :plugin-dir plugin-dir))
         (builtin-catalog (%service-core-plugin-catalog service))
         (bootstrap-diagnostics
           (%service-bootstrap-host-diagnostics service :health))
         (kernel (or (and profile (headless-profile-kernel profile))
                     (and bootstrap-host
                          (bootstrap-host-kernel bootstrap-host))))
         (report
           (management-health-report
            runtime
            :kernel kernel
            :control-diagnostics diagnostics
            :plugin-store store
            :composition (and profile (headless-profile-composition profile))
            :builtin-catalog builtin-catalog
            :bootstrap-diagnostics bootstrap-diagnostics)))
    (append report
            (list :plugin-tree (copy-tree (getf diagnostics :plugin-tree))
                  :service-providers
                  (copy-tree (getf diagnostics :service-providers))
                  :waiting-reasons
                  (copy-tree (getf diagnostics :waiting-reasons))
                  :effective-config
                  (copy-tree (getf diagnostics :effective-config))
                  :bootstrap-health
                  (copy-tree (getf diagnostics :bootstrap-health))))))

(defun service-format-health-report (report)
  "Format a service health REPORT for UI consumers."
  (format-health-report report))

(defun service-format-plugin-report (report)
  "Format a service plugin REPORT for UI consumers."
  (format-plugin-report report))

;;; Attachment ingestion facade (keeps runtime config/store out of CLI)

(defun application-service-ingest-attachments (service prompt explicit-paths)
  "Ingest text attachments into SERVICE's attachment store."
  (let ((config (application-service-runtime-config service)))
    (service-ingest-attachments prompt explicit-paths config)))

(defun application-service-ingest-media-attachments (service image-paths file-paths)
  "Ingest multimodal attachments into SERVICE's attachment store."
  (let* ((config (application-service-runtime-config service))
         (store (application-service-runtime-attachment-store service)))
    (service-ingest-media-attachments store image-paths file-paths config)))
