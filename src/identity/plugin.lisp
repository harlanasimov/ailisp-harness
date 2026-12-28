(in-package #:ailh-identity)

;;; Protected identity core plugin

(defparameter +identity-service-contract-version+ "1.0"
  "Contract version for the :IDENTITY-SERVICE service.")

(defparameter +tenant-service-contract-version+ "1.0"
  "Contract version for the :TENANT-SERVICE service.")

(defparameter +delegation-service-contract-version+ "1.0"
  "Contract version for the :DELEGATION-SERVICE service.")

(defparameter +trust-service-contract-version+ "1.0"
  "Contract version for the :TRUST-SERVICE service.")

(defparameter +federation-service-contract-version+ "1.0"
  "Contract version for the :FEDERATION-SERVICE service.")

(defparameter +identity-service-ids+
  '(:identity-service :tenant-service :delegation-service :trust-service
    :federation-service))

(defclass identity-core-plugin (plugin)
  ((service :initarg :service
            :initform nil
            :accessor %identity-plugin-service)
   (event-sink :initarg :event-sink
               :initform nil
               :accessor %identity-plugin-event-sink)
   (security-manager :initarg :security-manager
                     :initform nil
                     :accessor %identity-plugin-security-manager)
   (security-pipeline :initarg :security-pipeline
                      :initform nil
                      :accessor %identity-plugin-security-pipeline)
   (store :initarg :store
          :initform nil
          :accessor %identity-plugin-store)
   (persistence-service :initarg :persistence-service
                        :initform nil
                        :accessor %identity-plugin-persistence-service)
   (restore-p :initarg :restore-p
              :initform t
              :accessor %identity-plugin-restore-p))
  (:documentation "Protected core identity plugin providing identity, tenant,
delegation, trust, and federation service contracts."))

(defun make-identity-core-plugin
    (&key (id :core/identity) (version +ailisp-harness-version+)
          service event-sink security-manager security-pipeline
          store persistence-service (restore-p t))
  "Create the protected built-in RFC-0023 identity core plugin."
  (when (and service (not (typep service 'identity-service)))
    (error 'identity-invalid
           :reason "Identity plugin service must be NIL or an IDENTITY-SERVICE."))
  (when (and event-sink (not (functionp event-sink)))
    (error 'identity-invalid
           :reason "Identity plugin event-sink must be NIL or a function."))
  (when (and store (not (typep store 'identity-store)))
    (error 'identity-invalid
           :reason "Identity plugin store must be NIL or an IDENTITY-STORE."))
  (when (and persistence-service
             (not (typep persistence-service 'persistence-service)))
    (error 'identity-invalid
           :reason "Identity plugin persistence-service must be NIL or a PERSISTENCE-SERVICE."))
  (make-instance 'identity-core-plugin
                 :id id
                 :name "Core identity plugin"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :trusted-p t
                 :permissions '(:security)
                 :service service
                 :event-sink event-sink
                 :security-manager security-manager
                 :security-pipeline security-pipeline
                 :store store
                 :persistence-service persistence-service
                 :restore-p restore-p
                 :provided-services
                 (list (list :id :identity-service
                             :version +identity-service-contract-version+)
                       (list :id :tenant-service
                             :version +tenant-service-contract-version+)
                       (list :id :delegation-service
                             :version +delegation-service-contract-version+)
                       (list :id :trust-service
                             :version +trust-service-contract-version+)
                       (list :id :federation-service
                             :version +federation-service-contract-version+))))

(defmethod plugin-initialize ((plugin identity-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defun %identity-plugin-resolve-security-manager (plugin context)
  (or (%identity-plugin-security-manager plugin)
      (nth-value 0 (context-resolve-service context :security-manager))))

(defun %identity-plugin-resolve-persistence-service (plugin context)
  (or (%identity-plugin-persistence-service plugin)
      (multiple-value-bind (service found-p)
          (context-resolve-service context :persistence-service)
        (and found-p service))))

(defmethod plugin-activate ((plugin identity-core-plugin) context)
  (let* ((service
           (or (%identity-plugin-service plugin)
               (make-identity-service
                :event-sink (%identity-plugin-event-sink plugin)
                :security-manager
                (%identity-plugin-resolve-security-manager plugin context)
                :security-pipeline
                (%identity-plugin-security-pipeline plugin)
                :store (%identity-plugin-store plugin)
                :persistence-service
                (%identity-plugin-resolve-persistence-service plugin context)))))
    (setf (%identity-plugin-service plugin) service)
    (when (and (identity-service-store service)
               (%identity-plugin-restore-p plugin))
      (restore-identity-service service))
    (dolist (service-id +identity-service-ids+)
      (plugin-provide-service
       service-id
       :value service
       :scope :singleton
       :contract-version
       (case service-id
         (:identity-service +identity-service-contract-version+)
         (:tenant-service +tenant-service-contract-version+)
         (:delegation-service +delegation-service-contract-version+)
         (:trust-service +trust-service-contract-version+)
         (:federation-service +federation-service-contract-version+))))
    (diagnostics-emit context :info
                      (format nil "Identity core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-ids +identity-service-ids+
                                  :name (identity-service-name service)))
    plugin))

(defmethod plugin-stop ((plugin identity-core-plugin) context)
  (diagnostics-emit context :info
                    (format nil "Identity core plugin ~S stopped."
                            (plugin-id plugin))
                    :data (list :plugin-id (plugin-id plugin)
                                :service-ids +identity-service-ids+))
  (setf (%identity-plugin-service plugin) nil)
  plugin)

(defmethod plugin-unload ((plugin identity-core-plugin) context)
  (declare (ignore context))
  (setf (%identity-plugin-service plugin) nil
        (%identity-plugin-event-sink plugin) nil
        (%identity-plugin-security-manager plugin) nil
        (%identity-plugin-security-pipeline plugin) nil
        (%identity-plugin-store plugin) nil
        (%identity-plugin-persistence-service plugin) nil
        (%identity-plugin-restore-p plugin) t)
  plugin)

(defmethod plugin-health ((plugin identity-core-plugin) context)
  (let ((service (%identity-plugin-service plugin)))
    (if (and service
             (eq (context-resolve-service context :identity-service) service))
        :healthy
        :degraded)))
