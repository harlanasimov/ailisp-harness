(in-package #:ailh-llm)

;;; Model gateway core plugin and service contracts

(defparameter +model-gateway-service-contract-version+ "1.0"
  "Contract version for the :MODEL-GATEWAY service.")

(defparameter +provider-registry-service-contract-version+ "1.0"
  "Contract version for the :PROVIDER-REGISTRY service.")

(defconstant +runtime-capability-bridge-context-key+
  :ailh-plugin/capability-bridge
  "Optional context hook installed by the host for capability plugin bridges.")

(defun %model-gateway-plugin-middleware (plugin)
  (let ((middleware '()))
    (when (plugin-config-value plugin :request-validation)
      (push (make-request-validation-middleware) middleware))
    (when (plugin-config-value plugin :budget-middleware)
      (push (make-budget-middleware) middleware))
    (when (plugin-config-value plugin :telemetry-middleware)
      (push (make-telemetry-middleware) middleware))
    (nreverse middleware)))

(defun %model-gateway-plugin-install-context
    (plugin context key value install-function description)
  "Install VALUE at CONTEXT KEY with plugin-owned cleanup that restores the previous value."
  (declare (ignore plugin))
  (let ((previous (context-get context key nil))
        (previous-present-p (context-has-p context key)))
    (plugin-register-effect
     (lambda ()
       (if previous-present-p
           (context-set context key previous)
           (when (eq (context-get context key nil) value)
             (context-remove context key))))
     :description description)
    (funcall install-function context value)))

(defclass model-gateway-core-plugin (plugin)
  ((gateway :initarg :gateway :initform nil :accessor model-gateway-plugin-gateway)
   (provider-registry :initarg :provider-registry
                      :initform nil
                      :accessor model-gateway-plugin-provider-registry)
   (created-gateway-p :initform nil :accessor %model-gateway-plugin-created-gateway-p)
   (created-provider-registry-p :initform nil
                                :accessor %model-gateway-plugin-created-provider-registry-p))
  (:documentation "Core model gateway plugin providing :MODEL-GATEWAY and :PROVIDER-REGISTRY.

The plugin validates shared config specs for gateway middleware and limits,
publishes its gateway and provider registry in the kernel service registry and
context, bridges the legacy runtime capability registry when present, and owns
cleanup/health/diagnostics."))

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
        (make-config-spec :budget-middleware
                          :type '(member t nil)
                          :default t)
        (make-config-spec :telemetry-middleware
                          :type '(member t nil)
                          :default t)))

(defun make-model-gateway-core-plugin
    (&key (id :core/model-gateway) (version +ailisp-harness-version+)
          (name nil name-supplied-p)
          (max-prompt-tokens nil max-prompt-tokens-supplied-p)
          (max-total-tokens nil max-total-tokens-supplied-p)
          (default-timeout nil default-timeout-supplied-p)
          (request-validation nil request-validation-supplied-p)
          (budget-middleware nil budget-middleware-supplied-p)
          (telemetry-middleware nil telemetry-middleware-supplied-p))
  "Create the built-in core model gateway plugin."
  (make-instance 'model-gateway-core-plugin
                 :id id
                 :name "Core model gateway plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :service-contracts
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
                  (when budget-middleware-supplied-p
                    (list :budget-middleware budget-middleware))
                  (when telemetry-middleware-supplied-p
                    (list :telemetry-middleware telemetry-middleware)))))

(defun %model-gateway-plugin-resolve-registry (plugin context)
  (let ((existing (context-get context +provider-registry-context-key+ nil)))
    (if (typep existing 'provider-registry)
        (progn
          (setf (%model-gateway-plugin-created-provider-registry-p plugin) nil)
          existing)
        (let ((registry (make-provider-registry)))
          (setf (%model-gateway-plugin-created-provider-registry-p plugin) t)
          (%model-gateway-plugin-install-context
           plugin context +provider-registry-context-key+ registry
           #'install-provider-registry
           "restore provider registry context binding")
          registry))))

(defun %model-gateway-plugin-register-capability-bridge (plugin gateway context)
  (let ((bridge (context-get context +runtime-capability-bridge-context-key+ nil)))
    (when bridge
      (funcall (getf bridge :register)
               :model-gateway
               :contract-version +model-gateway-service-contract-version+
               :value gateway
               :owner (plugin-id plugin))
      (plugin-register-effect
       (lambda ()
         (when (getf bridge :unregister)
           (funcall (getf bridge :unregister) :model-gateway)))
       :description "unregister model gateway runtime capability bridge"))))

(defmethod plugin-initialize ((plugin model-gateway-core-plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-start ((plugin model-gateway-core-plugin) context)
  (let* ((registry (%model-gateway-plugin-resolve-registry plugin context))
         (existing-gateway (context-get context +model-gateway-context-key+ nil))
         (reuse-p (and (typep existing-gateway 'model-gateway)
                       (not (eq (gateway-state existing-gateway) :closed))))
         (gateway
           (if reuse-p
               existing-gateway
               (make-model-gateway
                :name (plugin-config-value plugin :name)
                :context context
                :provider-registry registry
                :middleware (%model-gateway-plugin-middleware plugin)
                :max-prompt-tokens (plugin-config-value plugin :max-prompt-tokens)
                :max-total-tokens (plugin-config-value plugin :max-total-tokens)
                :default-timeout (plugin-config-value plugin :default-timeout)))))
    (unless reuse-p
      (setf (%model-gateway-plugin-created-gateway-p plugin) t)
      (%model-gateway-plugin-install-context
       plugin context +model-gateway-context-key+ gateway
       #'install-model-gateway
       "restore model gateway context binding"))
    (setf (model-gateway-plugin-provider-registry plugin) registry
          (model-gateway-plugin-gateway plugin) gateway)
    (plugin-provide-service :provider-registry
                            :value registry
                            :scope :singleton
                            :contract-version +provider-registry-service-contract-version+)
    (plugin-provide-service :model-gateway
                            :value gateway
                            :scope :singleton
                            :contract-version +model-gateway-service-contract-version+)
    (%model-gateway-plugin-register-capability-bridge plugin gateway context)
    (diagnostics-emit context :info
                      (format nil "Model gateway core plugin ~S started."
                              (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-ids '(:model-gateway :provider-registry)
                                  :reused-gateway-p reuse-p
                                  :gateway-health (gateway-health gateway)))
    plugin))

(defun %model-gateway-plugin-close-gateway (plugin context gateway)
  (when (and gateway
             (%model-gateway-plugin-created-gateway-p plugin)
             (not (eq (gateway-state gateway) :closed)))
    (handler-case
        (gateway-close gateway)
      (error (condition)
        (diagnostics-emit
         context :warn
         (format nil "Model gateway core plugin ~S failed to close gateway: ~A"
                 (plugin-id plugin) condition)
         :data (list :plugin-id (plugin-id plugin)
                     :service-id :model-gateway))))))

(defmethod plugin-stop ((plugin model-gateway-core-plugin) context)
  (let ((gateway (model-gateway-plugin-gateway plugin))
        (registry (model-gateway-plugin-provider-registry plugin)))
    (%model-gateway-plugin-close-gateway plugin context gateway)
    (when (or gateway registry)
      (diagnostics-emit context :info
                        (format nil "Model gateway core plugin ~S stopped."
                                (plugin-id plugin))
                        :data (list :plugin-id (plugin-id plugin)
                                    :service-ids '(:model-gateway :provider-registry))))
    (setf (model-gateway-plugin-gateway plugin) nil
          (model-gateway-plugin-provider-registry plugin) nil
          (%model-gateway-plugin-created-gateway-p plugin) nil
          (%model-gateway-plugin-created-provider-registry-p plugin) nil))
  plugin)

(defmethod plugin-dispose ((plugin model-gateway-core-plugin) context)
  (%model-gateway-plugin-close-gateway
   plugin context (model-gateway-plugin-gateway plugin))
  (setf (model-gateway-plugin-gateway plugin) nil
        (model-gateway-plugin-provider-registry plugin) nil)
  plugin)

(defmethod plugin-health ((plugin model-gateway-core-plugin) context)
  (let ((gateway (model-gateway-plugin-gateway plugin))
        (registry (model-gateway-plugin-provider-registry plugin)))
    (if (and gateway
             registry
             (not (eq (gateway-state gateway) :closed))
             (context-has-p context +model-gateway-context-key+)
             (eq (context-get context +model-gateway-context-key+ nil) gateway)
             (context-has-p context +provider-registry-context-key+)
             (eq (context-get context +provider-registry-context-key+ nil) registry))
        :healthy
        :degraded)))
