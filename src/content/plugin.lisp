(in-package #:ailh-content)

;;; Content/artifact store core plugins and storage backend provider plugins

(defparameter +content-store-service-contract-version+ "1.0"
  "Contract version for the :CONTENT-STORE service.")

(defparameter +content-store-backend-service-contract-version+ "1.0"
  "Contract version for the :CONTENT-STORE-BACKEND provider service.")

(defparameter +attachment-store-service-contract-version+ "1.0"
  "Contract version for the :ATTACHMENT-STORE service.")

(defparameter +attachment-store-backend-service-contract-version+ "1.0"
  "Contract version for the :ATTACHMENT-STORE-BACKEND provider service.")

(defconstant +content-store-context-key+ :ailh-content/content-store
  "Context key under which the core content store plugin installs its store.")

(defconstant +attachment-store-context-key+ :ailh-content/attachment-store
  "Context key under which the core attachment store plugin installs its store.")

(defconstant +runtime-capability-bridge-context-key+
  :ailh-plugin/capability-bridge
  "Optional context hook installed by the host for capability plugin bridges.")

(defun %plugin-install-context-binding (context key value description)
  (let ((previous (context-get context key nil))
        (previous-present-p (context-has-p context key)))
    (plugin-register-effect
     (lambda ()
       (if previous-present-p
           (context-set context key previous)
           (when (eq (context-get context key nil) value)
             (context-remove context key))))
     :description description)
    (context-set context key value)))

(defun %plugin-register-runtime-capability
    (plugin context id value contract-version)
  (let ((bridge (context-get context +runtime-capability-bridge-context-key+ nil)))
    (when bridge
      (funcall (getf bridge :register)
               id
               :contract-version contract-version
               :value value
               :owner (plugin-id plugin))
      (plugin-register-effect
       (lambda ()
         (when (getf bridge :unregister)
           (funcall (getf bridge :unregister) id)))
       :description (format nil "unregister ~S runtime capability bridge" id)))))

(defun %resolve-provider-service (context service-id condition-maker)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (unless registry
      (funcall condition-maker
               (format nil "Plugin requires kernel service registry to resolve ~S."
                       service-id)))
    (handler-case
        (service-registry-resolve registry service-id :context context)
      (error (condition)
        (funcall condition-maker
                 (format nil "Could not resolve required backend service ~S: ~A"
                         service-id condition))))))

;;; Content store core plugin and providers

(defclass content-store-core-plugin (plugin)
  ((store :initarg :store :initform nil :accessor content-store-plugin-store))
  (:documentation "Core plugin providing the :CONTENT-STORE service.

The plugin resolves a configured :CONTENT-STORE-BACKEND provider plugin,
publishes the store as a kernel service and context binding, and bridges the
legacy runtime :CONTENT-STORE capability when the host supplies the bridge."))

(defun make-content-store-core-plugin
    (&key (id :core/content-store) (version +ailisp-harness-version+))
  "Create the built-in core content store plugin."
  (make-instance 'content-store-core-plugin
                 :id id
                 :name "Core content store plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :service-contracts
                 (list (list :id :content-store
                             :version +content-store-service-contract-version+))
                 :required-service-injections
                 (list (list :id :content-store-backend
                             :contract-version
                             +content-store-backend-service-contract-version+))))

(defmethod plugin-initialize ((plugin content-store-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin content-store-core-plugin) context)
  (let* ((store (or (content-store-plugin-store plugin)
                    (%resolve-provider-service
                     context :content-store-backend
                     (lambda (reason)
                       (error 'invalid-content-store :reason reason)))))
         (store (progn
                  (unless (typep store 'content-store)
                    (error 'invalid-content-store
                           :reason (format nil "Backend service ~S must provide a CONTENT-STORE, got ~S."
                                           :content-store-backend store)))
                  store)))
    (setf (content-store-plugin-store plugin) store)
    (%plugin-install-context-binding
     context +content-store-context-key+ store
     "restore content store context binding")
    (plugin-provide-service :content-store
                            :value store
                            :scope :singleton
                            :contract-version
                            +content-store-service-contract-version+)
    (%plugin-register-runtime-capability
     plugin context :content-store store
     +content-store-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Content store core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :content-store
                                  :backend-kind (if (typep store 'file-content-store)
                                                    :file
                                                    :memory)
                                  :store-type (type-of store)))
    plugin))

(defmethod plugin-stop ((plugin content-store-core-plugin) context)
  (let ((store (content-store-plugin-store plugin)))
    (when store
      (when (eq (context-get context +content-store-context-key+ nil) store)
        (context-remove context +content-store-context-key+))
      (diagnostics-emit context :info
                        (format nil "Content store core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :content-store)))
    (setf (content-store-plugin-store plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin content-store-core-plugin) context)
  (declare (ignore context))
  (setf (content-store-plugin-store plugin) nil)
  plugin)

(defmethod plugin-health ((plugin content-store-core-plugin) context)
  (let ((store (content-store-plugin-store plugin)))
    (if (and store
             (context-has-p context +content-store-context-key+)
             (eq (context-get context +content-store-context-key+ nil) store))
        :healthy
        :degraded)))

(defclass content-store-backend-provider-plugin (plugin)
  ((store :initarg :store :initform nil :accessor content-backend-plugin-store)
   (backend-kind :initarg :backend-kind :initform :memory
                 :reader content-backend-plugin-kind))
  (:documentation "Base storage backend provider plugin for :CONTENT-STORE-BACKEND."))

(defgeneric %content-backend-plugin-build-store (plugin context)
  (:documentation "Create the content store implementation for PLUGIN."))

(defmethod plugin-initialize ((plugin content-store-backend-provider-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin content-store-backend-provider-plugin) context)
  (let ((store (or (content-backend-plugin-store plugin)
                   (%content-backend-plugin-build-store plugin context))))
    (unless (typep store 'content-store)
      (error 'invalid-content-store
             :reason (format nil "Content backend provider ~S did not create a CONTENT-STORE."
                             (plugin-id plugin))))
    (setf (content-backend-plugin-store plugin) store)
    (plugin-provide-service :content-store-backend
                            :value store
                            :scope :singleton
                            :contract-version
                            +content-store-backend-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Content store backend provider ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :content-store-backend
                                  :backend-kind (content-backend-plugin-kind plugin)
                                  :store-type (type-of store)))
    plugin))

(defmethod plugin-stop ((plugin content-store-backend-provider-plugin) context)
  (let ((store (content-backend-plugin-store plugin)))
    (when store
      (diagnostics-emit context :info
                        (format nil "Content store backend provider ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :content-store-backend
                                    :backend-kind
                                    (content-backend-plugin-kind plugin))))
    (setf (content-backend-plugin-store plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin content-store-backend-provider-plugin) context)
  (declare (ignore context))
  (setf (content-backend-plugin-store plugin) nil)
  plugin)

(defmethod plugin-health ((plugin content-store-backend-provider-plugin) context)
  (declare (ignore context))
  (if (content-backend-plugin-store plugin) :healthy :degraded))

(defclass content-memory-backend-plugin (content-store-backend-provider-plugin)
  ()
  (:documentation "In-memory content store backend provider plugin."))

(defclass content-file-backend-plugin (content-store-backend-provider-plugin)
  ()
  (:documentation "File-backed content store backend provider plugin."))

(defmethod %content-backend-plugin-build-store
    ((plugin content-memory-backend-plugin) context)
  (declare (ignore plugin context))
  (make-memory-content-store))

(defmethod plugin-config-spec ((plugin content-file-backend-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :directory
                          :type '(or null string)
                          :default nil)))

(defmethod %content-backend-plugin-build-store
    ((plugin content-file-backend-plugin) context)
  (declare (ignore context))
  (let ((directory (plugin-config-value plugin :directory)))
    (unless (and directory (plusp (length directory)))
      (error 'invalid-content-store
             :reason "File content backend provider requires a non-empty :DIRECTORY."))
    (make-file-content-store :directory directory)))

(defun make-content-memory-backend-plugin
    (&key (id :provider/content-memory)
          (version +ailisp-harness-version+))
  "Create the built-in in-memory content store backend provider plugin."
  (make-instance 'content-memory-backend-plugin
                 :id id
                 :name "Memory content store backend provider"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :backend-kind :memory
                 :service-contracts
                 (list (list :id :content-store-backend
                             :version
                             +content-store-backend-service-contract-version+))))

(defun make-content-file-backend-plugin
    (&key (id :provider/content-file)
          (version +ailisp-harness-version+)
          (directory nil directory-supplied-p))
  "Create the built-in file-backed content store backend provider plugin."
  (make-instance 'content-file-backend-plugin
                 :id id
                 :name "File content store backend provider"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :backend-kind :file
                 :service-contracts
                 (list (list :id :content-store-backend
                             :version
                             +content-store-backend-service-contract-version+))
                 :config
                 (append
                  (when directory-supplied-p
                    (list :directory directory)))))

;;; Attachment store core plugin and providers

(defclass attachment-store-core-plugin (plugin)
  ((store :initarg :store :initform nil :accessor attachment-store-plugin-store))
  (:documentation "Core plugin providing the :ATTACHMENT-STORE service."))

(defun make-attachment-store-core-plugin
    (&key (id :core/attachment-store) (version +ailisp-harness-version+))
  "Create the built-in core attachment store plugin."
  (make-instance 'attachment-store-core-plugin
                 :id id
                 :name "Core attachment store plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :service-contracts
                 (list (list :id :attachment-store
                             :version
                             +attachment-store-service-contract-version+))
                 :required-service-injections
                 (list (list :id :attachment-store-backend
                             :contract-version
                             +attachment-store-backend-service-contract-version+))))

(defmethod plugin-initialize ((plugin attachment-store-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin attachment-store-core-plugin) context)
  (let* ((store (or (attachment-store-plugin-store plugin)
                    (%resolve-provider-service
                     context :attachment-store-backend
                     (lambda (reason)
                       (error 'invalid-attachment :reason reason)))))
         (store (progn
                  (unless (typep store 'attachment-store)
                    (error 'invalid-attachment
                           :reason (format nil "Backend service ~S must provide an ATTACHMENT-STORE, got ~S."
                                           :attachment-store-backend store)))
                  store)))
    (setf (attachment-store-plugin-store plugin) store)
    (%plugin-install-context-binding
     context +attachment-store-context-key+ store
     "restore attachment store context binding")
    (plugin-provide-service :attachment-store
                            :value store
                            :scope :singleton
                            :contract-version
                            +attachment-store-service-contract-version+)
    (%plugin-register-runtime-capability
     plugin context :attachment-store store
     +attachment-store-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Attachment store core plugin ~S started."
                              (plugin-id plugin))
                      :data (append
                             (list :plugin-id (plugin-id plugin)
                                   :service-id :attachment-store)
                             (attachment-store-summary store)))
    plugin))

(defmethod plugin-stop ((plugin attachment-store-core-plugin) context)
  (let ((store (attachment-store-plugin-store plugin)))
    (when store
      (when (eq (context-get context +attachment-store-context-key+ nil) store)
        (context-remove context +attachment-store-context-key+))
      (diagnostics-emit context :info
                        (format nil "Attachment store core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :attachment-store)))
    (setf (attachment-store-plugin-store plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin attachment-store-core-plugin) context)
  (declare (ignore context))
  (setf (attachment-store-plugin-store plugin) nil)
  plugin)

(defmethod plugin-health ((plugin attachment-store-core-plugin) context)
  (let ((store (attachment-store-plugin-store plugin)))
    (if (and store
             (context-has-p context +attachment-store-context-key+)
             (eq (context-get context +attachment-store-context-key+ nil) store))
        :healthy
        :degraded)))

(defclass attachment-store-backend-provider-plugin (plugin)
  ((store :initarg :store :initform nil :accessor attachment-backend-plugin-store)
   (backend-kind :initarg :backend-kind :initform :memory
                 :reader attachment-backend-plugin-kind))
  (:documentation "Base storage backend provider plugin for :ATTACHMENT-STORE-BACKEND."))

(defgeneric %attachment-backend-plugin-build-store (plugin context)
  (:documentation "Create the attachment store implementation for PLUGIN."))

(defmethod plugin-initialize ((plugin attachment-store-backend-provider-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin attachment-store-backend-provider-plugin) context)
  (let ((store (or (attachment-backend-plugin-store plugin)
                   (%attachment-backend-plugin-build-store plugin context))))
    (unless (typep store 'attachment-store)
      (error 'invalid-attachment
             :reason (format nil "Attachment backend provider ~S did not create an ATTACHMENT-STORE."
                             (plugin-id plugin))))
    (setf (attachment-backend-plugin-store plugin) store)
    (plugin-provide-service :attachment-store-backend
                            :value store
                            :scope :singleton
                            :contract-version
                            +attachment-store-backend-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Attachment store backend provider ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :attachment-store-backend
                                  :backend-kind
                                  (attachment-backend-plugin-kind plugin)
                                  :store-type (type-of store)))
    plugin))

(defmethod plugin-stop ((plugin attachment-store-backend-provider-plugin) context)
  (let ((store (attachment-backend-plugin-store plugin)))
    (when store
      (diagnostics-emit context :info
                        (format nil "Attachment store backend provider ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :attachment-store-backend
                                    :backend-kind
                                    (attachment-backend-plugin-kind plugin))))
    (setf (attachment-backend-plugin-store plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin attachment-store-backend-provider-plugin) context)
  (declare (ignore context))
  (setf (attachment-backend-plugin-store plugin) nil)
  plugin)

(defmethod plugin-health ((plugin attachment-store-backend-provider-plugin) context)
  (declare (ignore context))
  (if (attachment-backend-plugin-store plugin) :healthy :degraded))

(defclass attachment-memory-backend-plugin (attachment-store-backend-provider-plugin)
  ()
  (:documentation "In-memory attachment store backend provider plugin."))

(defclass attachment-file-backend-plugin (attachment-store-backend-provider-plugin)
  ()
  (:documentation "File-backed attachment store backend provider plugin."))

(defun %attachment-backend-limit-config-specs ()
  (list (make-config-spec :max-files
                          :type '(or null integer)
                          :default nil)
        (make-config-spec :max-image-bytes
                          :type '(or null integer)
                          :default nil)
        (make-config-spec :max-file-bytes
                          :type '(or null integer)
                          :default nil)
        (make-config-spec :max-total-bytes
                          :type '(or null integer)
                          :default nil)))

(defun %attachment-backend-store-limits (plugin)
  (append
   (loop for key in '(:max-files :max-image-bytes :max-file-bytes :max-total-bytes)
         for value = (plugin-config-value plugin key)
         when value
           append (list key value))))

(defmethod plugin-config-spec ((plugin attachment-memory-backend-plugin))
  (declare (ignore plugin))
  (%attachment-backend-limit-config-specs))

(defmethod plugin-config-spec ((plugin attachment-file-backend-plugin))
  (declare (ignore plugin))
  (append (list (make-config-spec :directory
                                  :type '(or null string)
                                  :default nil))
          (%attachment-backend-limit-config-specs)))

(defmethod %attachment-backend-plugin-build-store
    ((plugin attachment-memory-backend-plugin) context)
  (declare (ignore context))
  (apply #'make-attachment-store
         (%attachment-backend-store-limits plugin)))

(defmethod %attachment-backend-plugin-build-store
    ((plugin attachment-file-backend-plugin) context)
  (declare (ignore context))
  (let ((directory (plugin-config-value plugin :directory)))
    (unless (and directory (plusp (length directory)))
      (error 'invalid-attachment
             :reason "File attachment backend provider requires a non-empty :DIRECTORY."))
    (apply #'make-attachment-store
           :directory directory
           (%attachment-backend-store-limits plugin))))

(defun %attachment-backend-factory-config
    (directory directory-supplied-p max-files max-files-supplied-p
     max-image-bytes max-image-bytes-supplied-p max-file-bytes
     max-file-bytes-supplied-p max-total-bytes max-total-bytes-supplied-p)
  (append
   (when directory-supplied-p (list :directory directory))
   (when max-files-supplied-p (list :max-files max-files))
   (when max-image-bytes-supplied-p (list :max-image-bytes max-image-bytes))
   (when max-file-bytes-supplied-p (list :max-file-bytes max-file-bytes))
   (when max-total-bytes-supplied-p
     (list :max-total-bytes max-total-bytes))))

(defun make-attachment-memory-backend-plugin
    (&key (id :provider/attachment-memory)
          (version +ailisp-harness-version+)
          (max-files nil max-files-supplied-p)
          (max-image-bytes nil max-image-bytes-supplied-p)
          (max-file-bytes nil max-file-bytes-supplied-p)
          (max-total-bytes nil max-total-bytes-supplied-p))
  "Create the built-in in-memory attachment store backend provider plugin."
  (make-instance 'attachment-memory-backend-plugin
                 :id id
                 :name "Memory attachment store backend provider"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :backend-kind :memory
                 :service-contracts
                 (list (list :id :attachment-store-backend
                             :version
                             +attachment-store-backend-service-contract-version+))
                 :config
                 (%attachment-backend-factory-config
                  nil nil
                  max-files max-files-supplied-p
                  max-image-bytes max-image-bytes-supplied-p
                  max-file-bytes max-file-bytes-supplied-p
                  max-total-bytes max-total-bytes-supplied-p)))

(defun make-attachment-file-backend-plugin
    (&key (id :provider/attachment-file)
          (version +ailisp-harness-version+)
          (directory nil directory-supplied-p)
          (max-files nil max-files-supplied-p)
          (max-image-bytes nil max-image-bytes-supplied-p)
          (max-file-bytes nil max-file-bytes-supplied-p)
          (max-total-bytes nil max-total-bytes-supplied-p))
  "Create the built-in file-backed attachment store backend provider plugin."
  (make-instance 'attachment-file-backend-plugin
                 :id id
                 :name "File attachment store backend provider"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :backend-kind :file
                 :service-contracts
                 (list (list :id :attachment-store-backend
                             :version
                             +attachment-store-backend-service-contract-version+))
                 :config
                 (%attachment-backend-factory-config
                  directory directory-supplied-p
                  max-files max-files-supplied-p
                  max-image-bytes max-image-bytes-supplied-p
                  max-file-bytes max-file-bytes-supplied-p
                  max-total-bytes max-total-bytes-supplied-p)))
