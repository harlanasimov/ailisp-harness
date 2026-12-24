(in-package #:ailh-persistence)

;;; Persistence core plugin and storage backend provider plugins

(defparameter +persistence-service-contract-version+ "1.0"
  "Contract version for the :PERSISTENCE-SERVICE service.")

(defparameter +persistence-backend-provider-service-contract-version+ "1.0"
  "Contract version for the :PERSISTENCE-BACKEND-PROVIDER service.")

(defun persistence-service-report (service)
  "Return a safe diagnostic plist describing SERVICE's concrete stores."
  (check-type service persistence-service)
  (list :event-store-type
        (type-of (persistence-service-event-store service))
        :checkpoint-store-type
        (type-of (persistence-service-checkpoint-store service))
        :definition-store-type
        (type-of (persistence-service-definition-store service))
        :outbox-type (type-of (persistence-service-outbox service))
        :inbox-type (type-of (persistence-service-inbox service))
        :idempotency-store-type
        (type-of (persistence-service-idempotency-store service))
        :reconciliation-service-type
        (type-of (persistence-service-reconciliation-service service))
        :state-repository-type
        (type-of (persistence-service-state-repository service))))

(defun %persistence-plugin-install-context (context service)
  (let ((previous (context-get context +persistence-service-context-key+ nil))
        (previous-present-p (context-has-p context +persistence-service-context-key+)))
    (plugin-register-effect
     (lambda ()
       (if previous-present-p
           (context-set context +persistence-service-context-key+ previous)
           (when (eq (context-get context +persistence-service-context-key+ nil)
                     service)
             (context-remove context +persistence-service-context-key+))))
     :description "restore persistence service context binding")
    (install-persistence-service context service)))

(defun %persistence-core-resolve-service (context)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (unless registry
      (error 'invalid-persistence-config
             :reason "Persistence core plugin requires a kernel service registry."))
    (handler-case
        (let ((service (service-registry-resolve
                        registry :persistence-backend-provider
                        :context context)))
          (unless (typep service 'persistence-service)
            (error 'invalid-persistence-config
                   :reason (format nil "Persistence backend provider must supply a PERSISTENCE-SERVICE, got ~S."
                                   service)))
          service)
      (persistence-error (condition) (error condition))
      (error (condition)
        (error 'invalid-persistence-config
               :reason (format nil "Could not resolve persistence backend provider: ~A"
                               condition))))))

(defclass persistence-core-plugin (plugin)
  ((service :initarg :service :initform nil
            :accessor persistence-plugin-service))
  (:documentation "Core plugin providing the protected :PERSISTENCE-SERVICE service.

The plugin resolves the active :PERSISTENCE-BACKEND-PROVIDER plugin, installs
the service under the compatibility context key, and publishes it through the
kernel service registry with scope-owned cleanup, health, and diagnostics."))

(defun make-persistence-core-plugin
    (&key (id :core/persistence) (version +ailisp-harness-version+))
  "Create the built-in core persistence plugin."
  (make-instance 'persistence-core-plugin
                 :id id
                 :name "Core persistence plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :permissions '(:session-persistence)
                 :trusted-p t
                 :service-contracts
                 (list (list :id :persistence-service
                             :version
                             +persistence-service-contract-version+))
                 :required-service-injections
                 (list (list :id :persistence-backend-provider
                             :contract-version
                             +persistence-backend-provider-service-contract-version+))))

(defmethod plugin-initialize ((plugin persistence-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin persistence-core-plugin) context)
  (let ((service (or (persistence-plugin-service plugin)
                     (%persistence-core-resolve-service context))))
    (setf (persistence-plugin-service plugin) service)
    (%persistence-plugin-install-context context service)
    (plugin-provide-service :persistence-service
                            :value service
                            :scope :singleton
                            :contract-version
                            +persistence-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Persistence core plugin ~S started."
                              (plugin-id plugin))
                      :data (append
                             (list :plugin-id (plugin-id plugin)
                                   :service-id :persistence-service)
                             (persistence-service-report service)))
    plugin))

(defmethod plugin-stop ((plugin persistence-core-plugin) context)
  (let ((service (persistence-plugin-service plugin)))
    (when service
      (when (eq (context-get context +persistence-service-context-key+ nil)
                service)
        (context-remove context +persistence-service-context-key+))
      (diagnostics-emit context :info
                        (format nil "Persistence core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :persistence-service)))
    (setf (persistence-plugin-service plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin persistence-core-plugin) context)
  (declare (ignore context))
  (setf (persistence-plugin-service plugin) nil)
  plugin)

(defmethod plugin-health ((plugin persistence-core-plugin) context)
  (let ((service (persistence-plugin-service plugin)))
    (if (and service
             (context-has-p context +persistence-service-context-key+)
             (eq (context-get context +persistence-service-context-key+ nil)
                 service))
        :healthy
        :degraded)))

(defclass persistence-backend-provider-plugin (plugin)
  ((service :initarg :service :initform nil
            :accessor persistence-backend-plugin-service)
   (backend-kind :initarg :backend-kind :initform :memory
                 :reader persistence-backend-plugin-kind))
  (:documentation "Base storage backend provider plugin for :PERSISTENCE-BACKEND-PROVIDER."))

(defgeneric %persistence-backend-plugin-build (plugin context)
  (:documentation "Create the persistence service implementation for PLUGIN."))

(defmethod plugin-initialize ((plugin persistence-backend-provider-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin persistence-backend-provider-plugin) context)
  (let ((service (or (persistence-backend-plugin-service plugin)
                     (%persistence-backend-plugin-build plugin context))))
    (unless (typep service 'persistence-service)
      (error 'invalid-persistence-config
             :reason (format nil "Persistence backend provider ~S did not create a PERSISTENCE-SERVICE."
                             (plugin-id plugin))))
    (setf (persistence-backend-plugin-service plugin) service)
    (plugin-provide-service :persistence-backend-provider
                            :value service
                            :scope :singleton
                            :contract-version
                            +persistence-backend-provider-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Persistence backend provider ~S started."
                              (plugin-id plugin))
                      :data (append
                             (list :plugin-id (plugin-id plugin)
                                   :service-id :persistence-backend-provider
                                   :backend-kind
                                   (persistence-backend-plugin-kind plugin))
                             (persistence-service-report service)))
    plugin))

(defmethod plugin-stop ((plugin persistence-backend-provider-plugin) context)
  (let ((service (persistence-backend-plugin-service plugin)))
    (when service
      (diagnostics-emit context :info
                        (format nil "Persistence backend provider ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :persistence-backend-provider
                                    :backend-kind
                                    (persistence-backend-plugin-kind plugin))))
    (setf (persistence-backend-plugin-service plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin persistence-backend-provider-plugin) context)
  (declare (ignore context))
  (setf (persistence-backend-plugin-service plugin) nil)
  plugin)

(defmethod plugin-health ((plugin persistence-backend-provider-plugin) context)
  (declare (ignore context))
  (if (persistence-backend-plugin-service plugin) :healthy :degraded))

(defclass persistence-memory-backend-plugin (persistence-backend-provider-plugin)
  ()
  (:documentation "In-memory persistence backend provider plugin."))

(defclass persistence-file-backend-plugin (persistence-backend-provider-plugin)
  ()
  (:documentation "File-backed persistence backend provider plugin."))

(defmethod %persistence-backend-plugin-build
    ((plugin persistence-memory-backend-plugin) context)
  (declare (ignore plugin context))
  (make-persistence-service))

(defmethod plugin-config-spec ((plugin persistence-file-backend-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :directory
                          :type '(or null string)
                          :default nil)))

(defun %persistence-file-root (directory)
  (unless (and directory (plusp (length directory)))
    (error 'invalid-persistence-config
           :reason "File persistence backend provider requires a non-empty :DIRECTORY."))
  (let ((root (uiop:ensure-directory-pathname directory)))
    (unless (eq :absolute (first (pathname-directory root)))
      (error 'invalid-persistence-config
             :reason (format nil "File persistence directory must be absolute, got ~S."
                             directory)))
    (ensure-directories-exist root)
    root))

(defun %make-file-persistence-service (directory)
  (let ((root (%persistence-file-root directory)))
    (make-persistence-service
     :event-store (make-memory-event-store)
     :checkpoint-store
     (make-file-checkpoint-store
      :directory (merge-pathnames "checkpoints/" root))
     :definition-store
     (make-file-definition-snapshot-store
      :directory (merge-pathnames "definitions/" root))
     :outbox (make-file-outbox-store
              :directory (merge-pathnames "outbox/" root))
     :inbox (make-file-inbox-store
             :directory (merge-pathnames "inbox/" root))
     :idempotency-store
     (make-file-idempotency-store
      :directory (merge-pathnames "idempotency/" root))
     :reconciliation-service
     (make-file-reconciliation-service
      :directory (merge-pathnames "reconciliation/" root))
     :state-repository
     (make-file-state-repository
      :directory (merge-pathnames "state/" root)))))

(defmethod %persistence-backend-plugin-build
    ((plugin persistence-file-backend-plugin) context)
  (declare (ignore context))
  (%make-file-persistence-service (plugin-config-value plugin :directory)))

(defun make-persistence-memory-backend-plugin
    (&key (id :provider/persistence-memory)
          (version +ailisp-harness-version+))
  "Create the built-in in-memory persistence backend provider plugin."
  (make-instance 'persistence-memory-backend-plugin
                 :id id
                 :name "Memory persistence backend provider"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :backend-kind :memory
                 :permissions '(:session-persistence)
                 :trusted-p t
                 :service-contracts
                 (list (list :id :persistence-backend-provider
                             :version
                             +persistence-backend-provider-service-contract-version+))))

(defun make-persistence-file-backend-plugin
    (&key (id :provider/persistence-file)
          (version +ailisp-harness-version+)
          (directory nil directory-supplied-p))
  "Create the built-in file-backed persistence backend provider plugin."
  (make-instance 'persistence-file-backend-plugin
                 :id id
                 :name "File persistence backend provider"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :backend-kind :file
                 :permissions '(:session-persistence)
                 :trusted-p t
                 :service-contracts
                 (list (list :id :persistence-backend-provider
                             :version
                             +persistence-backend-provider-service-contract-version+))
                 :config
                 (append
                  (when directory-supplied-p
                    (list :directory directory)))))
