(in-package #:ailh-memory)

(defclass memory-core-plugin (plugin)
  ((service :initarg :service :initform nil :accessor %memory-plugin-service)
   (store :initarg :store :initform nil :accessor %memory-plugin-store)
   (vector-store :initarg :vector-store :initform nil
                 :accessor %memory-plugin-vector-store)
   (embedder :initarg :embedder :initform nil
             :accessor %memory-plugin-embedder)
   (token-counter :initarg :token-counter :initform nil
                  :accessor %memory-plugin-token-counter)
   (security-manager :initarg :security-manager :initform nil
                     :accessor %memory-plugin-security-manager)
   (security-pipeline :initarg :security-pipeline :initform nil
                      :accessor %memory-plugin-security-pipeline)
   (event-sink :initarg :event-sink :initform nil
               :accessor %memory-plugin-event-sink))
  (:documentation "Built-in RFC-0013 Memory and Knowledge core plugin."))

(defmethod plugin-config-spec ((plugin memory-core-plugin))
  (declare (ignore plugin))
  (list
   (make-config-spec :service-name
                     :type '(or null string)
                     :default "default-memory-service")
   (make-config-spec :restore-p
                     :type '(member t nil)
                     :default t)
   (make-config-spec :default-mode
                     :type '(member :keyword :semantic :hybrid :episodic :graph
                                    :exact :auto)
                     :default :hybrid)
   (make-config-spec :max-results
                     :type '(integer 1)
                     :default 20)
   (make-config-spec :default-token-budget
                     :type '(integer 1)
                     :default 1024)
   (make-config-spec :require-provenance
                     :type '(member t nil)
                     :default t)
   (make-config-spec :respect-tenant-isolation
                     :type '(member t nil)
                     :default t)))

(defun make-memory-core-plugin
    (&key (id :core/memory) (version +ailisp-harness-version+)
          service store vector-store embedder embedding-provider token-counter
          security-manager security-pipeline event-sink
          (service-name nil service-name-supplied-p)
          (restore-p nil restore-p-supplied-p)
          (default-mode nil default-mode-supplied-p)
          (max-results nil max-results-supplied-p)
          (default-token-budget nil token-budget-supplied-p)
          (require-provenance nil require-provenance-supplied-p)
          (respect-tenant-isolation nil tenant-isolation-supplied-p))
  "Create the built-in RFC-0013 Memory and Knowledge core plugin."
  (when (and service (not (typep service 'memory-service)))
    (error 'memory-validation-failed
           :reason "Memory plugin service must be NIL or a MEMORY-SERVICE."))
  (when (and store (not (typep store 'memory-store)))
    (error 'memory-validation-failed
           :reason "Memory plugin store must be NIL or a MEMORY-STORE."))
  (when (and vector-store (not (typep vector-store 'vector-store)))
    (error 'memory-validation-failed
           :reason "Memory plugin vector-store must be NIL or a VECTOR-STORE."))
  (when (and event-sink (not (functionp event-sink)))
    (error 'memory-validation-failed
           :reason "Memory plugin event-sink must be NIL or a function."))
  (when (and default-mode-supplied-p
             (not (memory-retrieval-mode-p default-mode)))
    (error 'memory-validation-failed
           :reason (format nil "Unsupported memory plugin default-mode ~S."
                           default-mode)))
  (when (and max-results-supplied-p
             (not (and (integerp max-results) (plusp max-results))))
    (error 'memory-validation-failed
           :reason "Memory plugin max-results must be a positive integer."))
  (when (and token-budget-supplied-p
             (not (and (integerp default-token-budget)
                       (plusp default-token-budget))))
    (error 'memory-validation-failed
           :reason "Memory plugin default-token-budget must be a positive integer."))
  (make-instance
   'memory-core-plugin
   :id id
   :name "Core memory and knowledge plugin"
   :version version
   :kernel-min-version +ailisp-harness-version+
   :service service
   :store store
   :vector-store vector-store
   :embedder (or embedder embedding-provider)
   :token-counter token-counter
   :security-manager security-manager
   :security-pipeline security-pipeline
   :event-sink event-sink
   :configuration-requirements
   (list :optional '(:service-name :restore-p :default-mode :max-results
                     :default-token-budget :require-provenance
                     :respect-tenant-isolation))
   :config
   (append
    (when service-name-supplied-p (list :service-name service-name))
    (when restore-p-supplied-p (list :restore-p restore-p))
    (when default-mode-supplied-p (list :default-mode default-mode))
    (when max-results-supplied-p (list :max-results max-results))
    (when token-budget-supplied-p
      (list :default-token-budget default-token-budget))
    (when require-provenance-supplied-p
      (list :require-provenance require-provenance))
    (when tenant-isolation-supplied-p
      (list :respect-tenant-isolation respect-tenant-isolation)))
   :provided-services
   (list (list :id :memory-service
               :version +memory-service-contract-version+))))

(defun %memory-plugin-resolve-service (context contract)
  (when context
    (handler-case
        (nth-value 0 (context-resolve-service context contract))
      (error () nil))))

(defmethod plugin-initialize ((plugin memory-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-activate ((plugin memory-core-plugin) context)
  (let* ((service
           (or (%memory-plugin-service plugin)
               (let ((store (or (%memory-plugin-store plugin)
                                (make-memory-store)))
                     (vector-store (%memory-plugin-vector-store plugin)))
                 (setf (%memory-plugin-store plugin) store)
                 (make-memory-service
                  :store store
                  :vector-store vector-store
                  :embedder (%memory-plugin-embedder plugin)
                  :token-counter (%memory-plugin-token-counter plugin)
                  :security-manager
                  (or (%memory-plugin-security-manager plugin)
                      (%memory-plugin-resolve-service context :security-manager))
                  :security-pipeline
                  (or (%memory-plugin-security-pipeline plugin)
                      (%memory-plugin-resolve-service context :security-pipeline))
                  :event-sink (%memory-plugin-event-sink plugin)
                  :default-mode (or (plugin-config-value plugin :default-mode)
                                    :hybrid)
                  :max-results (or (plugin-config-value plugin :max-results)
                                   20)
                  :default-token-budget
                  (or (plugin-config-value plugin :default-token-budget)
                      1024)
                  :require-provenance
                  (let ((value (plugin-config-value plugin :require-provenance)))
                    (if (null value) t value))
                  :respect-tenant-isolation
                  (let ((value (plugin-config-value plugin
                                                    :respect-tenant-isolation)))
                    (if (null value) t value)))))))
    (setf (%memory-plugin-service plugin) service)
    (plugin-provide-service :memory-service
                            :value service
                            :scope :singleton
                            :contract-version +memory-service-contract-version+)
    (diagnostics-emit context :info
                      (format nil "Memory core plugin ~S started." (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :memory-service
                                  :store-type (type-of (memory-service-store service))))
    plugin))

(defmethod plugin-stop ((plugin memory-core-plugin) context)
  (diagnostics-emit context :info
                    (format nil "Memory core plugin ~S stopped." (plugin-id plugin))
                    :data (list :plugin-id (plugin-id plugin)
                                :service-id :memory-service))
  (setf (%memory-plugin-service plugin) nil)
  plugin)

(defmethod plugin-unload ((plugin memory-core-plugin) context)
  (declare (ignore context))
  (setf (%memory-plugin-service plugin) nil
        (%memory-plugin-store plugin) nil
        (%memory-plugin-vector-store plugin) nil)
  plugin)

(defmethod plugin-health ((plugin memory-core-plugin) context)
  (declare (ignore context))
  (let ((service (%memory-plugin-service plugin)))
    (if (and service (eq (memory-service-health service) :healthy))
        :healthy
        :degraded)))
