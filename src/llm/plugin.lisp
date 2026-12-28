(in-package #:ailh-llm)

;;; Model gateway core plugin and service contracts

(defparameter +model-gateway-service-contract-version+ "1.0"
  "Contract version for the :MODEL-GATEWAY service.")

(defparameter +provider-registry-service-contract-version+ "1.0"
  "Contract version for the :PROVIDER-REGISTRY service.")

(defun %model-gateway-plugin-middleware (plugin)
  (let ((middleware '()))
    (when (plugin-config-value plugin :request-validation)
      (push (make-request-validation-middleware) middleware))
    (when (plugin-config-value plugin :access-policy-middleware)
      (push (make-provider-access-policy-middleware) middleware))
    (when (plugin-config-value plugin :token-estimate-middleware)
      (push (make-token-estimate-middleware) middleware))
    (when (plugin-config-value plugin :budget-middleware)
      (push (make-budget-middleware) middleware))
    (when (plugin-config-value plugin :telemetry-middleware)
      (push (make-telemetry-middleware) middleware))
    (nreverse middleware)))

(defclass model-gateway-core-plugin (plugin)
  ((gateway :initarg :gateway :initform nil :accessor model-gateway-plugin-gateway)
   (provider-registry :initarg :provider-registry
                      :initform nil
                      :accessor model-gateway-plugin-provider-registry)
   (created-gateway-p :initform nil :accessor %model-gateway-plugin-created-gateway-p)
   (created-provider-registry-p :initform nil
                                :accessor %model-gateway-plugin-created-provider-registry-p)
   (effect-pipeline :initform nil
                    :accessor %model-gateway-plugin-effect-pipeline)
   (complete-effect-handler :initform nil
                            :accessor %model-gateway-plugin-complete-effect-handler)
   (stream-open-effect-handler :initform nil
                               :accessor %model-gateway-plugin-stream-open-effect-handler))
  (:documentation "Core model gateway plugin providing :MODEL-GATEWAY and :PROVIDER-REGISTRY.

The plugin validates shared config specs for gateway middleware and limits,
publishes its gateway and provider registry in the kernel service registry and
context, and owns cleanup/health/diagnostics."))

(defmethod plugin-config-spec ((plugin model-gateway-core-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :name
                          :type 'string
                          :default "model-gateway")
        (make-config-spec :max-prompt-tokens
                          :type '(or null integer)
                          :default nil)
        (make-config-spec :max-total-tokens
                          :type '(or null integer)
                          :default nil)
        (make-config-spec :default-timeout
                          :type '(or null real)
                          :default nil)
        (make-config-spec :request-validation
                          :type '(member t nil)
                          :default t)
        (make-config-spec :access-policy-middleware
                          :type '(member t nil)
                          :default t)
        (make-config-spec :token-estimate-middleware
                          :type '(member t nil)
                          :default t)
        (make-config-spec :budget-middleware
                          :type '(member t nil)
                          :default t)
        (make-config-spec :telemetry-middleware
                          :type '(member t nil)
                          :default t)))

(defun make-model-gateway-core-plugin
    (&key (id :core/model-gateway) (version +ailisp-harness-version+)
          gateway provider-registry
          (name nil name-supplied-p)
          (max-prompt-tokens nil max-prompt-tokens-supplied-p)
          (max-total-tokens nil max-total-tokens-supplied-p)
          (default-timeout nil default-timeout-supplied-p)
          (request-validation nil request-validation-supplied-p)
          (access-policy-middleware nil access-policy-middleware-supplied-p)
          (token-estimate-middleware nil token-estimate-middleware-supplied-p)
          (budget-middleware nil budget-middleware-supplied-p)
          (telemetry-middleware nil telemetry-middleware-supplied-p))
  "Create the built-in core model gateway plugin."
  (make-instance 'model-gateway-core-plugin
                 :id id
                 :name "Core model gateway plugin"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :gateway gateway
                 :provider-registry provider-registry
                 :provided-services
                 (list (list :id :model-gateway
                             :version +model-gateway-service-contract-version+)
                       (list :id :provider-registry
                             :version +provider-registry-service-contract-version+))
                 :config
                 (append
                  (when name-supplied-p (list :name name))
                  (when max-prompt-tokens-supplied-p
                    (list :max-prompt-tokens max-prompt-tokens))
                  (when max-total-tokens-supplied-p
                    (list :max-total-tokens max-total-tokens))
                  (when default-timeout-supplied-p
                    (list :default-timeout default-timeout))
                  (when request-validation-supplied-p
                    (list :request-validation request-validation))
                  (when access-policy-middleware-supplied-p
                    (list :access-policy-middleware access-policy-middleware))
                  (when token-estimate-middleware-supplied-p
                    (list :token-estimate-middleware token-estimate-middleware))
                  (when budget-middleware-supplied-p
                    (list :budget-middleware budget-middleware))
                  (when telemetry-middleware-supplied-p
                    (list :telemetry-middleware telemetry-middleware)))))

(defun %model-gateway-plugin-existing-service (context service-id)
  (let* ((kernel (current-kernel))
         (registry (and kernel (kernel-service-registry kernel))))
    (when registry
      (handler-case
          (service-registry-resolve registry service-id :context context)
        (error () nil)))))

(defmethod plugin-initialize ((plugin model-gateway-core-plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-activate ((plugin model-gateway-core-plugin) context)
  (let* ((supplied-registry
           (or (model-gateway-plugin-provider-registry plugin)
               (let ((existing
                       (%model-gateway-plugin-existing-service
                        context :provider-registry)))
                 (and (typep existing 'provider-registry) existing))))
         (registry (or supplied-registry (make-provider-registry)))
         (supplied-gateway
           (or (model-gateway-plugin-gateway plugin)
               (let ((existing
                       (%model-gateway-plugin-existing-service
                        context :model-gateway)))
                 (and (typep existing 'model-gateway) existing))))
         (reuse-p (and (typep supplied-gateway 'model-gateway)
                       (not (eq (gateway-state supplied-gateway) :closed))))
         (gateway
           (if reuse-p
               supplied-gateway
               (make-model-gateway
                :name (plugin-config-value plugin :name)
                :context context
                :provider-registry registry
                :middleware (%model-gateway-plugin-middleware plugin)
                :max-prompt-tokens (plugin-config-value plugin :max-prompt-tokens)
                :max-total-tokens (plugin-config-value plugin :max-total-tokens)
                :default-timeout (plugin-config-value plugin :default-timeout)))))
    (setf (%model-gateway-plugin-created-gateway-p plugin) (not reuse-p)
          (%model-gateway-plugin-created-provider-registry-p plugin)
          (null supplied-registry)
          (model-gateway-plugin-provider-registry plugin) registry
          (model-gateway-plugin-gateway plugin) gateway)
    (when (not reuse-p)
      (plugin-register-resource
       (lambda ()
         (when (not (eq (gateway-state gateway) :closed))
           (handler-case
               (gateway-close gateway)
             (error (condition)
               (diagnostics-emit
                context :warn
                (format nil "Model gateway core plugin ~S failed to close gateway: ~A"
                        (plugin-id plugin) condition)
                :data (list :plugin-id (plugin-id plugin)
                            :service-id :model-gateway))))))
       :description "close model gateway"))
    (plugin-provide-service :provider-registry
                            :value registry
                            :scope :singleton
                            :contract-version +provider-registry-service-contract-version+)
    (plugin-provide-service :model-gateway
                            :value gateway
                            :scope :singleton
                            :contract-version +model-gateway-service-contract-version+)
    (let* ((kernel (current-kernel))
           (pipeline (and kernel (kernel-effect-pipeline kernel))))
      (unless (typep pipeline 'effect-pipeline)
        (%model-effect-invalid
         "The :core/model-gateway plugin requires the Kernel Effect pipeline."
         :effect-pipeline-missing))
      (multiple-value-bind (complete stream-open)
          (install-model-effect-handlers pipeline :owner (plugin-id plugin))
        (setf (%model-gateway-plugin-effect-pipeline plugin) pipeline
              (%model-gateway-plugin-complete-effect-handler plugin) complete
              (%model-gateway-plugin-stream-open-effect-handler plugin) stream-open)))
    (diagnostics-emit context :info
                      (format nil "Model gateway core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-ids '(:model-gateway :provider-registry)
                                  :reused-gateway-p reuse-p
                                  :gateway-health (gateway-health gateway)))
    plugin))

(defun %model-gateway-plugin-unregister-effect-handlers (plugin)
  (let ((pipeline (%model-gateway-plugin-effect-pipeline plugin))
        (complete (%model-gateway-plugin-complete-effect-handler plugin))
        (stream-open (%model-gateway-plugin-stream-open-effect-handler plugin)))
    (when pipeline
      (when complete
        (effect-pipeline-unregister-handler pipeline complete))
      (when stream-open
        (effect-pipeline-unregister-handler pipeline stream-open)))
    (setf (%model-gateway-plugin-effect-pipeline plugin) nil
          (%model-gateway-plugin-complete-effect-handler plugin) nil
          (%model-gateway-plugin-stream-open-effect-handler plugin) nil))
  plugin)

(defmethod plugin-stop ((plugin model-gateway-core-plugin) context)
  (let ((gateway (model-gateway-plugin-gateway plugin))
        (registry (model-gateway-plugin-provider-registry plugin)))
    (when (or gateway registry)
      (diagnostics-emit context :info
                        (format nil "Model gateway core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-ids '(:model-gateway :provider-registry))))
    (%model-gateway-plugin-unregister-effect-handlers plugin)
    (setf (model-gateway-plugin-gateway plugin) nil
          (model-gateway-plugin-provider-registry plugin) nil
          (%model-gateway-plugin-created-gateway-p plugin) nil
          (%model-gateway-plugin-created-provider-registry-p plugin) nil))
  plugin)

(defmethod plugin-unload ((plugin model-gateway-core-plugin) context)
  (declare (ignore context))
  (%model-gateway-plugin-unregister-effect-handlers plugin)
  (setf (model-gateway-plugin-gateway plugin) nil
        (model-gateway-plugin-provider-registry plugin) nil)
  plugin)

(defmethod plugin-health ((plugin model-gateway-core-plugin) context)
  (let ((gateway (model-gateway-plugin-gateway plugin))
        (registry (model-gateway-plugin-provider-registry plugin)))
    (if (and gateway
             registry
             (not (eq (gateway-state gateway) :closed))
             (eq (context-resolve-service context :model-gateway) gateway)
             (eq (context-resolve-service context :provider-registry) registry))
        :healthy
        :degraded)))
