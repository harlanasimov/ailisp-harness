(in-package #:ailh-agent-runtime)

;;; Run Manager core plugin (RFC-0007)

(defparameter +run-manager-service-contract-version+ "1.0"
  "Contract version for the :RUN-MANAGER service.")

(defun %runtime-resolve-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (unless registry
      (error 'run-manager-unavailable
             :reason (format nil "Run Manager plugin requires kernel service registry to resolve ~S."
                             service-id)))
    (handler-case
        (service-registry-resolve registry service-id :context context)
      (error (condition)
        (error 'run-manager-unavailable
               :reason (format nil "Could not resolve required Run Manager service ~S: ~A"
                               service-id condition))))))

(defun %runtime-resolve-optional-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (when registry
      (handler-case
          (service-registry-resolve registry service-id :context context)
        (error () nil)))))

(defclass run-manager-core-plugin (plugin)
  ((manager :initarg :manager :initform nil
            :accessor run-manager-plugin-manager)
   (agent-registry :initarg :agent-registry :initform nil
                   :accessor %run-manager-plugin-registry)
   (agent-loop :initarg :agent-loop :initform nil
               :accessor %run-manager-plugin-loop)
   (created-p :initform nil
              :accessor %run-manager-plugin-created-p))
  (:documentation "Core plugin providing the :RUN-MANAGER service.

Requires :AGENT-REGISTRY and :AGENT-LOOP services, optionally resolves
:PERSISTENCE-SERVICE, constructs or reuses a RUN-MANAGER, and publishes the
RFC-0007 Run lifecycle service contract."))

(defmethod plugin-config-spec ((plugin run-manager-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :runtime-id
                          :type 'string
                          :default "run-manager")
        (make-config-spec :persist-p
                          :type '(member t nil)
                          :default t)
        (make-config-spec :max-concurrent-runs
                          :type '(or null (integer 1))
                          :default nil)))

(defun make-run-manager-core-plugin
    (&key (id :core/run-manager) (version +ailisp-harness-version+)
          manager agent-registry agent-loop
          (runtime-id nil runtime-id-supplied-p)
          (persist-p nil persist-p-supplied-p)
          (max-concurrent-runs nil max-concurrent-runs-supplied-p))
  "Create the built-in core Run Manager plugin."
  (when (and manager (not (typep manager 'run-manager)))
    (error 'run-manager-unavailable
           :reason (format nil "Run manager plugin requires a RUN-MANAGER, got ~S."
                           manager)))
  (when (and agent-registry (not (typep agent-registry 'agent-registry)))
    (error 'agent-definition-invalid
           :reason "Run manager plugin registry must be an AGENT-REGISTRY."))
  (when (and agent-loop (not (typep agent-loop 'agent-loop)))
    (error 'run-manager-unavailable
           :reason "Run manager plugin loop must be an AGENT-LOOP."))
  (make-instance 'run-manager-core-plugin
                 :id id
                 :name "Core Run Manager plugin"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :manager manager
                 :agent-registry agent-registry
                 :agent-loop agent-loop
                 :config
                 (list :runtime-id (if runtime-id-supplied-p
                                       runtime-id
                                       "run-manager")
                       :persist-p (if persist-p-supplied-p
                                      persist-p
                                      t)
                       :max-concurrent-runs
                       (if max-concurrent-runs-supplied-p
                           max-concurrent-runs
                           nil))
                 :required-services
                 '((:id :agent-registry :contract-version "1.0")
                   (:id :agent-loop :contract-version "1.0"))
                 :optional-services
                 '((:id :persistence-service :contract-version "1.0"))
                 :provided-services
                 (list (list :id :run-manager
                             :version
                             +run-manager-service-contract-version+))))

(defmethod plugin-initialize ((plugin run-manager-core-plugin) context)
  (declare (ignore plugin context))
  nil)

(defmethod plugin-activate ((plugin run-manager-core-plugin) context)
  (let* ((registry (or (%run-manager-plugin-registry plugin)
                       (%runtime-resolve-service context :agent-registry)))
         (loop (or (%run-manager-plugin-loop plugin)
                   (%runtime-resolve-service context :agent-loop)))
         (runtime-id (plugin-config-value plugin :runtime-id))
         (persist-p (plugin-config-value plugin :persist-p))
         (max-concurrent (plugin-config-value plugin :max-concurrent-runs))
         (persistence (when persist-p
                        (%runtime-resolve-optional-service
                         context :persistence-service)))
         (manager
           (or (run-manager-plugin-manager plugin)
               (make-run-manager
                :registry registry
                :agent-loop loop
                :context context
                :event-kernel (current-kernel)
                :runtime-id runtime-id
                :max-concurrent-runs max-concurrent
                :persistence-service persistence))))
    (unless (typep registry 'agent-registry)
      (error 'run-manager-unavailable
             :reason "Run manager plugin requires :AGENT-REGISTRY to provide an AGENT-REGISTRY."))
    (unless (typep loop 'agent-loop)
      (error 'run-manager-unavailable
             :reason "Run manager plugin requires :AGENT-LOOP to provide an AGENT-LOOP."))
    (unless (typep manager 'run-manager)
      (error 'run-manager-unavailable
             :reason (format nil "Run manager plugin requires a RUN-MANAGER, got ~S."
                             manager)))
    (unless (and (stringp runtime-id) (plusp (length runtime-id)))
      (error 'run-manager-unavailable
             :reason "Run manager runtime-id must be a non-empty string."))
    (setf (run-manager-plugin-manager plugin) manager
          (%run-manager-plugin-registry plugin) registry
          (%run-manager-plugin-loop plugin) loop
          (%run-manager-plugin-created-p plugin) t)
    (plugin-provide-service :run-manager
                            :value manager
                            :scope :singleton
                            :contract-version
                            +run-manager-service-contract-version+)
    (when persistence
      (let ((event-store (persistence-service-event-store persistence)))
        (when (typep event-store 'event-store)
          (install-model-event-persistence
           (current-kernel) event-store
           :outbox (persistence-service-outbox persistence)
           :owner (plugin-id plugin)))))
    (diagnostics-emit context :info
                      (format nil "Run Manager core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :run-manager
                                  :runtime-id (run-manager-runtime-id manager)
                                  :agent-loop-type (type-of loop)
                                  :persist-p persist-p
                                  :persistence-present-p (not (null persistence))
                                  :max-concurrent-runs max-concurrent))
    plugin))

(defmethod plugin-stop ((plugin run-manager-core-plugin) context)
  (let ((manager (run-manager-plugin-manager plugin)))
    (when manager
      (handler-case
          (run-manager-shutdown manager :context context)
        (error () nil))
      (diagnostics-emit context :info
                        (format nil "Run Manager core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-id :run-manager)))
    (setf (run-manager-plugin-manager plugin) nil
          (%run-manager-plugin-registry plugin) nil
          (%run-manager-plugin-loop plugin) nil
          (%run-manager-plugin-created-p plugin) nil)
    plugin))

(defmethod plugin-unload ((plugin run-manager-core-plugin) context)
  (declare (ignore context))
  (setf (run-manager-plugin-manager plugin) nil
        (%run-manager-plugin-registry plugin) nil
        (%run-manager-plugin-loop plugin) nil
        (%run-manager-plugin-created-p plugin) nil)
  plugin)

(defmethod plugin-health ((plugin run-manager-core-plugin) context)
  (let ((manager (run-manager-plugin-manager plugin)))
    (if (and manager
             (typep manager 'run-manager)
             (eq (context-resolve-service context :run-manager) manager)
             (eq (run-manager-health manager context) :healthy))
        :healthy
        :degraded)))
