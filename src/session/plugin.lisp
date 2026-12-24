(in-package #:ailh-session)

;;; Session core plugin, session service, and backend provider plugins

(defparameter +session-service-contract-version+ "1.0"
  "Contract version for the :SESSION-PERSISTENCE service.")

(defparameter +session-backend-service-contract-version+ "1.0"
  "Contract version for the :SESSION-BACKEND service.")

(defparameter +session-backend-provider-service-contract-version+ "1.0"
  "Contract version for the :SESSION-BACKEND-PROVIDER service.")

(defconstant +session-backend-context-key+ :ailh-session/backend
  "Context key under which the core session plugin installs its backend.")

(defconstant +session-service-context-key+ :ailh-session/service
  "Context key under which the core session plugin installs its service.")

(defun session-backend-kind (backend)
  "Return a keyword describing the storage kind of BACKEND."
  (check-type backend session-backend)
  (cond
    ((typep backend 'file-session-backend) :file)
    ((typep backend 'memory-session-backend) :memory)
    (t :custom)))

(defclass session-service ()
  ((backend :initarg :backend
            :reader session-service-backend))
  (:documentation "Durable session service wrapping a session backend.

The service exposes durable session lifecycle helpers plus projection, replay,
fork, and export operations without requiring consumers to resolve backend
implementations directly."))

(defun make-session-service (&key backend)
  "Create a SESSION-SERVICE over BACKEND."
  (unless (typep backend 'session-backend)
    (error 'invalid-session-store
           :reason (format nil "Session service requires a SESSION-BACKEND, got ~S."
                           backend)))
  (make-instance 'session-service :backend backend))

(defun session-service-report (service)
  "Return a safe diagnostic plist describing SERVICE."
  (check-type service session-service)
  (let ((backend (session-service-backend service)))
    (list :backend-kind (session-backend-kind backend)
          :backend-type (type-of backend)
          :session-count (length (session-backend-ids backend)))))

(defun session-service-open-handle
    (service session-id &key (mode :read) metadata (max-pending-events 32)
                              (auto-flush t) (recover t))
  "Open SESSION-ID through SERVICE's backend."
  (check-type service session-service)
  (open-session-handle (session-service-backend service) session-id
                       :mode mode
                       :metadata metadata
                       :max-pending-events max-pending-events
                       :auto-flush auto-flush
                       :recover recover))

(defun session-service-query (service &key id metadata limit)
  "Query durable sessions through SERVICE's backend."
  (check-type service session-service)
  (session-backend-query (session-service-backend service)
                         :id id :metadata metadata :limit limit))

(defun session-service-import (service session &key (overwrite nil) plugin-composition)
  "Import SESSION snapshot through SERVICE's backend.

PLUGIN-COMPOSITION optionally supplies the current composition for
compatibility validation and recording."
  (check-type service session-service)
  (session-backend-import-session (session-service-backend service)
                                  session
                                  :overwrite overwrite
                                  :plugin-composition plugin-composition))

(defun session-service-fork (service source-id new-id &key cut-sequence metadata plugin-composition)
  "Fork SOURCE-ID into NEW-ID through SERVICE's backend.

PLUGIN-COMPOSITION optionally supplies the current composition for
compatibility validation and recording."
  (check-type service session-service)
  (session-fork (session-service-backend service) source-id new-id
                :cut-sequence cut-sequence
                :metadata metadata
                :plugin-composition plugin-composition))

(defun session-service-project
    (service session-id &key (include-messages t) (include-trace t))
  "Return durable session projections for SESSION-ID through SERVICE."
  (check-type service session-service)
  (let ((handle (session-service-open-handle service session-id :mode :read)))
    (unwind-protect
         (project-session-handle handle
                                 :include-messages include-messages
                                 :include-trace include-trace)
      (session-handle-close handle))))

(defun session-service-replay-log (service session-id)
  "Replay SESSION-ID's durable event log through SERVICE."
  (check-type service session-service)
  (let ((handle (session-service-open-handle service session-id :mode :read)))
    (unwind-protect
         (session-fixture-replay (capture-session-fixture handle))
      (session-handle-close handle))))

(defun session-service-export-data (service session-id &key cut-sequence plugin-composition)
  "Return a safe transcript export plist for SESSION-ID through SERVICE."
  (check-type service session-service)
  (let ((handle (session-service-open-handle service session-id :mode :read)))
    (unwind-protect
         (session-handle-export-data handle
                                     :cut-sequence cut-sequence
                                     :plugin-composition plugin-composition)
      (session-handle-close handle))))

(defun session-service-export-markdown (service session-id &key cut-sequence plugin-composition)
  "Return a Markdown transcript for SESSION-ID through SERVICE."
  (check-type service session-service)
  (let ((handle (session-service-open-handle service session-id :mode :read)))
    (unwind-protect
         (session-handle-export-markdown handle
                                         :cut-sequence cut-sequence
                                         :plugin-composition plugin-composition)
      (session-handle-close handle))))

(defun %session-plugin-install-context (context key value description)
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

(defun %session-core-resolve-backend (context)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (unless registry
      (error 'session-persistence-error
             :reason "Session core plugin requires a kernel service registry."))
    (handler-case
        (let ((backend (service-registry-resolve
                        registry :session-backend-provider :context context)))
          (unless (typep backend 'session-backend)
            (error 'session-persistence-error
                   :reason (format nil "Session backend provider must supply a SESSION-BACKEND, got ~S."
                                   backend)))
          backend)
      (session-error (condition) (error condition))
      (error (condition)
        (error 'session-persistence-error
               :reason (format nil "Could not resolve session backend provider: ~A"
                               condition))))))

(defclass session-core-plugin (plugin)
  ((backend :initarg :backend :initform nil :accessor session-plugin-backend)
   (service :initarg :service :initform nil :accessor session-plugin-service))
  (:documentation "Core session plugin providing :SESSION-PERSISTENCE and :SESSION-BACKEND.

The plugin resolves the active :SESSION-BACKEND-PROVIDER plugin, exposes the
backend as a protected kernel service/context binding, and publishes a
SESSION-SERVICE facade covering lifecycle, projection, replay, fork, and
export operations."))

(defun make-session-core-plugin
    (&key (id :core/session) (version +ailisp-harness-version+))
  "Create the built-in core session plugin."
  (make-instance 'session-core-plugin
                 :id id
                 :name "Core session plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :permissions '(:session-persistence)
                 :trusted-p t
                 :service-contracts
                 (list (list :id :session-persistence
                             :version +session-service-contract-version+)
                       (list :id :session-backend
                             :version +session-backend-service-contract-version+))
                 :required-service-injections
                 (list (list :id :session-backend-provider
                             :contract-version
                             +session-backend-provider-service-contract-version+))))

(defmethod plugin-initialize ((plugin session-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin session-core-plugin) context)
  (let* ((backend (or (session-plugin-backend plugin)
                      (%session-core-resolve-backend context)))
         (service (or (session-plugin-service plugin)
                      (make-session-service :backend backend))))
    (setf (session-plugin-backend plugin) backend
          (session-plugin-service plugin) service)
    (%session-plugin-install-context
     context +session-backend-context-key+ backend
     "restore session backend context binding")
    (%session-plugin-install-context
     context +session-service-context-key+ service
     "restore session service context binding")
    (plugin-provide-service :session-backend
                            :value backend
                            :scope :singleton
                            :contract-version
                            +session-backend-service-contract-version+)
    (plugin-provide-service :session-persistence
                            :value service
                            :scope :singleton
                            :contract-version
                            +session-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Session core plugin ~S started."
                              (plugin-id plugin))
                      :data (append
                             (list :plugin-id (plugin-id plugin)
                                   :service-id :session-persistence
                                   :service-ids
                                   '(:session-persistence :session-backend))
                             (session-service-report service)))
    (diagnostics-emit context :info
                      (format nil "Session backend service ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :session-backend
                                  :backend-kind (session-backend-kind backend)))
    plugin))

(defmethod plugin-stop ((plugin session-core-plugin) context)
  (let ((backend (session-plugin-backend plugin))
        (service (session-plugin-service plugin)))
    (when (or backend service)
      (when (eq (context-get context +session-backend-context-key+ nil) backend)
        (context-remove context +session-backend-context-key+))
      (when (eq (context-get context +session-service-context-key+ nil) service)
        (context-remove context +session-service-context-key+))
      (diagnostics-emit context :info
                        (format nil "Session core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :session-persistence
                                    :service-ids
                                    '(:session-persistence :session-backend))))
    (setf (session-plugin-backend plugin) nil
          (session-plugin-service plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin session-core-plugin) context)
  (declare (ignore context))
  (setf (session-plugin-backend plugin) nil
        (session-plugin-service plugin) nil)
  plugin)

(defmethod plugin-health ((plugin session-core-plugin) context)
  (let ((backend (session-plugin-backend plugin))
        (service (session-plugin-service plugin)))
    (if (and backend
             service
             (eq (context-get context +session-backend-context-key+ nil) backend)
             (eq (context-get context +session-service-context-key+ nil) service))
        :healthy
        :degraded)))

(defclass session-backend-provider-plugin (plugin)
  ((backend :initarg :backend :initform nil
            :accessor session-backend-provider-backend)
   (backend-kind :initarg :backend-kind :initform :memory
                 :reader session-backend-provider-kind))
  (:documentation "Base storage backend provider plugin for :SESSION-BACKEND-PROVIDER."))

(defgeneric %session-backend-provider-build (plugin context)
  (:documentation "Create the session backend implementation for PLUGIN."))

(defmethod plugin-initialize ((plugin session-backend-provider-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-start ((plugin session-backend-provider-plugin) context)
  (let ((backend (or (session-backend-provider-backend plugin)
                     (%session-backend-provider-build plugin context))))
    (unless (typep backend 'session-backend)
      (error 'invalid-session-store
             :reason (format nil "Session backend provider ~S did not create a SESSION-BACKEND."
                             (plugin-id plugin))))
    (setf (session-backend-provider-backend plugin) backend)
    (plugin-provide-service :session-backend-provider
                            :value backend
                            :scope :singleton
                            :contract-version
                            +session-backend-provider-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Session backend provider ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :session-backend-provider
                                  :backend-kind
                                  (session-backend-provider-kind plugin)
                                  :backend-type (type-of backend)))
    plugin))

(defmethod plugin-stop ((plugin session-backend-provider-plugin) context)
  (let ((backend (session-backend-provider-backend plugin)))
    (when backend
      (diagnostics-emit context :info
                        (format nil "Session backend provider ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :session-backend-provider
                                    :backend-kind
                                    (session-backend-provider-kind plugin))))
    (setf (session-backend-provider-backend plugin) nil)
    plugin))

(defmethod plugin-dispose ((plugin session-backend-provider-plugin) context)
  (declare (ignore context))
  (setf (session-backend-provider-backend plugin) nil)
  plugin)

(defmethod plugin-health ((plugin session-backend-provider-plugin) context)
  (declare (ignore context))
  (if (session-backend-provider-backend plugin) :healthy :degraded))

(defclass session-memory-backend-plugin (session-backend-provider-plugin)
  ()
  (:documentation "In-memory session backend provider plugin."))

(defclass session-file-backend-plugin (session-backend-provider-plugin)
  ()
  (:documentation "File-backed session backend provider plugin."))

(defmethod %session-backend-provider-build
    ((plugin session-memory-backend-plugin) context)
  (declare (ignore plugin context))
  (make-memory-session-backend))

(defmethod plugin-config-spec ((plugin session-file-backend-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :directory
                          :type '(or null string)
                          :default nil)
        (make-config-spec :checksum-p
                          :type '(member t nil)
                          :default t)))

(defmethod %session-backend-provider-build
    ((plugin session-file-backend-plugin) context)
  (declare (ignore context))
  (let ((directory (plugin-config-value plugin :directory))
        (checksum-p (plugin-config-value plugin :checksum-p)))
    (unless (and directory (plusp (length directory)))
      (error 'invalid-session-store
             :reason "File session backend provider requires a non-empty :DIRECTORY."))
    (let ((backend (make-file-session-backend
                    :directory directory :checksum-p checksum-p)))
      (ensure-directories-exist (file-session-backend-directory backend))
      backend)))

(defun make-session-memory-backend-plugin
    (&key (id :provider/session-memory)
          (version +ailisp-harness-version+))
  "Create the built-in in-memory session backend provider plugin."
  (make-instance 'session-memory-backend-plugin
                 :id id
                 :name "Memory session backend provider"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :backend-kind :memory
                 :permissions '(:session-persistence)
                 :trusted-p t
                 :service-contracts
                 (list (list :id :session-backend-provider
                             :version
                             +session-backend-provider-service-contract-version+))))

(defun make-session-file-backend-plugin
    (&key (id :provider/session-file)
          (version +ailisp-harness-version+)
          (directory nil directory-supplied-p)
          (checksum-p nil checksum-p-supplied-p))
  "Create the built-in file-backed session backend provider plugin."
  (make-instance 'session-file-backend-plugin
                 :id id
                 :name "File session backend provider"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :backend-kind :file
                 :permissions '(:session-persistence)
                 :trusted-p t
                 :service-contracts
                 (list (list :id :session-backend-provider
                             :version
                             +session-backend-provider-service-contract-version+))
                 :config
                 (append
                  (when directory-supplied-p
                    (list :directory directory))
                  (when checksum-p-supplied-p
                    (list :checksum-p checksum-p)))))
