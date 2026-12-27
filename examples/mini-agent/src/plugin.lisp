(in-package #:mini-agent)

(defconstant +mini-agent-service-id+ :mini-agent/service
  "Kernel service id under which the plugin publishes the MINI-AGENT.")

(defclass mini-agent-plugin (plugin)
  ((agent :initform nil
          :accessor %mini-agent-plugin-agent)
   (provider :initform nil
             :accessor %mini-agent-plugin-provider)
   (provider-registry :initform nil
                      :accessor %mini-agent-plugin-provider-registry)
   (gateway :initform nil
            :accessor %mini-agent-plugin-gateway))
  (:documentation "Kernel plugin that wires and publishes the mini-agent.

On activation it publishes three kernel services:
- :PROVIDER-REGISTRY with the custom AILH-LLM provider registry;
- :MODEL-GATEWAY with the model gateway over that registry;
- :MINI-AGENT/SERVICE with the configured MINI-AGENT instance.

All publications are attached to the plugin scope and removed on stop."))

(defun mini-agent-plugin-agent (plugin)
  "Return PLUGIN's MINI-AGENT instance, or NIL."
  (check-type plugin mini-agent-plugin)
  (%mini-agent-plugin-agent plugin))

(defmethod plugin-config-spec ((plugin mini-agent-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :model
                          :type 'string
                          :default "mini-agent-demo")
        (make-config-spec :system-prompt
                          :type 'string
                          :default "You are a minimal custom agent.")
        (make-config-spec :max-turns
                          :type '(integer 1)
                          :default 4)))

(defun make-mini-agent-plugin (&key (id :mini-agent)
                                    (version "0.1.0")
                                    (model nil model-supplied-p)
                                    (system-prompt nil system-prompt-supplied-p)
                                    (max-turns nil max-turns-supplied-p))
  "Create a MINI-AGENT-PLUGIN with validated model, prompt, and turn options."
  (make-instance 'mini-agent-plugin
                 :id id
                 :name "Mini Agent Plugin"
                 :version version
                 :kernel-min-version +ailisp-harness-version+
                 :provided-services
                 (list (list :id :provider-registry :version "1.0")
                       (list :id :model-gateway :version "1.0")
                       (list :id +mini-agent-service-id+ :version "1.0"))
                 :configuration-requirements
                 '(:optional (:model :system-prompt :max-turns))
                 :capabilities '(:mini-agent)
                 :config (append
                          (when model-supplied-p
                            (list :model model))
                          (when system-prompt-supplied-p
                            (list :system-prompt system-prompt))
                          (when max-turns-supplied-p
                            (list :max-turns max-turns)))))

(defmethod plugin-initialize ((plugin mini-agent-plugin) context)
  (let* ((provider (make-instance 'mini-provider
                                  :id +mini-agent-provider-id+))
         (registry (make-provider-registry :providers (list provider)))
         (gateway (make-model-gateway
                   :context context
                   :provider-registry registry
                   :name "mini-agent-gateway"))
         (agent (make-mini-agent
                 :context context
                 :provider-id +mini-agent-provider-id+
                 :model (plugin-config-value plugin :model)
                 :system-prompt (plugin-config-value plugin :system-prompt)
                 :max-turns (plugin-config-value plugin :max-turns)
                 :tools (list (make-echo-tool)))))
    (setf (%mini-agent-plugin-agent plugin) agent
          (%mini-agent-plugin-provider plugin) provider
          (%mini-agent-plugin-provider-registry plugin) registry
          (%mini-agent-plugin-gateway plugin) gateway)
    plugin))

(defmethod plugin-activate ((plugin mini-agent-plugin) context)
  (unless (mini-agent-plugin-agent plugin)
    (plugin-initialize plugin context))
  (plugin-provide-service :provider-registry
                          :value (%mini-agent-plugin-provider-registry plugin)
                          :scope :singleton
                          :contract-version "1.0")
  (plugin-provide-service :model-gateway
                          :value (%mini-agent-plugin-gateway plugin)
                          :scope :singleton
                          :contract-version "1.0")
  (plugin-provide-service +mini-agent-service-id+
                          :value (mini-agent-plugin-agent plugin)
                          :scope :singleton
                          :contract-version "1.0")
  (diagnostics-emit
   context :info
   (format nil "Mini-agent plugin ~S activated." (plugin-id plugin))
   :data (list :plugin-id (plugin-id plugin)
               :service-id +mini-agent-service-id+
               :provider-id +mini-agent-provider-id+
               :model (plugin-config-value plugin :model)))
  plugin)

(defmethod plugin-stop ((plugin mini-agent-plugin) context)
  (when (mini-agent-plugin-agent plugin)
    (diagnostics-emit
     context :info
     (format nil "Mini-agent plugin ~S stopped." (plugin-id plugin))
     :data (list :plugin-id (plugin-id plugin)
                 :service-id +mini-agent-service-id+)))
  (setf (%mini-agent-plugin-agent plugin) nil
        (%mini-agent-plugin-provider plugin) nil
        (%mini-agent-plugin-provider-registry plugin) nil
        (%mini-agent-plugin-gateway plugin) nil)
  plugin)

(defmethod plugin-unload ((plugin mini-agent-plugin) context)
  (declare (ignore context))
  (setf (%mini-agent-plugin-agent plugin) nil
        (%mini-agent-plugin-provider plugin) nil
        (%mini-agent-plugin-provider-registry plugin) nil
        (%mini-agent-plugin-gateway plugin) nil)
  plugin)

(defmethod plugin-health ((plugin mini-agent-plugin) context)
  (let ((agent (mini-agent-plugin-agent plugin)))
    (if (and agent
             (eq (context-resolve-service context +mini-agent-service-id+)
                 agent))
        :healthy
        :degraded)))
