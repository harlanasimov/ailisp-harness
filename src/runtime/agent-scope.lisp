(in-package #:ailh-runtime)

;;; Scoped agent resolution for plugin contributions

(defclass agent-scope-state ()
  ((runtime :initarg :runtime :reader %agent-scope-state-runtime)
   (context :initarg :context :reader %agent-scope-state-context)
   (scope :initarg :scope :reader %agent-scope-state-scope)
   (base-system-prompt :initarg :base-system-prompt
                       :reader %agent-scope-state-base-system-prompt)
   (prompt-registry :initarg :prompt-registry
                    :reader %agent-scope-state-prompt-registry)
   (provider-registry :initarg :provider-registry
                      :reader %agent-scope-state-provider-registry)
   (gateway :initarg :gateway
            :reader %agent-scope-state-gateway)
   (skill-catalog :initarg :skill-catalog
                  :reader %agent-scope-state-skill-catalog)
   (skill-registry :initarg :skill-registry
                   :reader %agent-scope-state-skill-registry)
   (tool-registry :initarg :tool-registry
                  :reader %agent-scope-state-tool-registry)
   (skill-catalog-injected-p :initform nil
                             :accessor %agent-scope-state-skill-catalog-injected-p)))

(defun %runtime-combine-system-prompt (runtime system-prompt
                                                &optional prompt-registry context)
  (let* ((registry (or prompt-registry (runtime-prompt-registry runtime)))
         (snapshot (assemble-prompt registry (or context (runtime-context runtime))))
         (prompt-text (prompt-snapshot-text snapshot))
         (has-system (and (stringp system-prompt) (plusp (length system-prompt))))
         (has-prompt (and (stringp prompt-text) (plusp (length prompt-text)))))
    (cond
      ((and has-system has-prompt)
       (concatenate 'string system-prompt (string #\Newline)
                    (string #\Newline) prompt-text))
      (has-system system-prompt)
      (has-prompt prompt-text)
      (t nil))))

(defun %runtime-scoped-prompt-registry (runtime scope)
  (make-prompt-section-registry
   :scope scope
   :sections (prompt-registry-sections (runtime-prompt-registry runtime)
                                        :include-scoped-p nil)))

(defun %runtime-scoped-provider-registry (context scope)
  (let* ((base (handler-case (context-provider-registry context)
                 (provider-registry-missing () nil)))
         (providers (and base (provider-registry-providers base))))
    (make-provider-registry :providers (copy-list providers) :scope scope)))

(defun %runtime-scoped-skill-catalog (runtime scope)
  (let ((base (runtime-skill-catalog runtime)))
    (if base
        (make-skill-catalog :layers (skill-catalog-layers base) :scope scope)
        (make-skill-catalog :scope scope))))

(defun %runtime-scoped-gateway (runtime context provider-registry)
  (let ((base (or (runtime-model-gateway runtime)
                  (context-get context +model-gateway-context-key+ nil))))
    (if (typep base 'model-gateway)
        (make-model-gateway
         :name (model-gateway-name base)
         :context context
         :provider-registry provider-registry
         :middleware (model-gateway-middleware base)
         :configuration (model-gateway-configuration base)
         :pricing (model-gateway-pricing base)
         :telemetry-collector (model-gateway-telemetry-collector base)
         :default-retry-policy (model-gateway-default-retry-policy base)
         :default-timeout (model-gateway-default-timeout base)
         :max-prompt-tokens (model-gateway-max-prompt-tokens base)
         :max-total-tokens (model-gateway-max-total-tokens base))
        (make-model-gateway :context context
                            :provider-registry provider-registry))))

(defun %runtime-apply-agent-preset (scope preset)
  "Contribute PRESET's scoped tools, prompts, skills, and providers into SCOPE."
  (when preset
    (check-type preset agent-preset)
    (check-type scope scope)
    (dolist (definition (agent-preset-tool-definitions preset))
      (scope-register scope :tool (tool-definition-id definition) definition
                      :replace t :owner :agent-preset))
    (dolist (section (agent-preset-prompt-sections preset))
      (scope-register scope :prompt (prompt-section-name section) section
                      :replace t :owner :agent-preset))
    (dolist (skill (agent-preset-skills preset))
      (scope-register scope :skill (skill-id skill) skill
                      :replace t :owner :agent-preset))
    (dolist (provider (agent-preset-providers preset))
      (scope-register scope :provider (provider-id provider) provider
                      :replace t :owner :agent-preset)))
  scope)

(defun %runtime-prepare-agent-scope (runtime context scope base-system-prompt
                                                       &optional preset)
  (%runtime-apply-agent-preset scope preset)
  (let* ((prompt-registry (%runtime-scoped-prompt-registry runtime scope))
         (provider-registry (%runtime-scoped-provider-registry context scope))
         (gateway (%runtime-scoped-gateway runtime context provider-registry))
         (skill-catalog (%runtime-scoped-skill-catalog runtime scope))
         (skill-registry (skill-catalog-registry skill-catalog))
         (tool-registry
           (make-tool-registry
            :scope scope
            :definitions
            (tool-registry-definitions (runtime-tool-registry runtime)
                                        :include-scoped-p nil))))
    (install-prompt-registry context prompt-registry)
    (install-provider-registry context provider-registry)
    (install-model-gateway context gateway)
    (install-skill-registry context skill-registry)
    (make-instance 'agent-scope-state
                   :runtime runtime
                   :context context
                   :scope scope
                   :base-system-prompt base-system-prompt
                   :prompt-registry prompt-registry
                   :provider-registry provider-registry
                   :gateway gateway
                   :skill-catalog skill-catalog
                   :skill-registry skill-registry
                   :tool-registry tool-registry)))

(defun %runtime-inject-scoped-skill-catalog (state log)
  (let ((catalog (%agent-scope-state-skill-catalog state)))
    (when (and catalog (skill-catalog-skills catalog))
      (inject-skill-catalog catalog log)
      (setf (%agent-scope-state-skill-catalog-injected-p state) t))))

(defun %runtime-update-system-message (messages text)
  (let ((system-seen nil)
        (result '()))
    (dolist (message messages)
      (if (and (not system-seen) (eq (message-role message) :system))
          (progn
            (setf system-seen t)
            (when text
              (push (make-system-message text) result)))
          (push message result)))
    (when (and text (not system-seen))
      (setf result (cons (make-system-message text) result)))
    (nreverse result)))

(defun %runtime-scoped-prepare-request (state log request)
  (let* ((runtime (%agent-scope-state-runtime state))
         (context (%agent-scope-state-context state))
         (base-system-prompt (%agent-scope-state-base-system-prompt state))
         (prompt-registry (%agent-scope-state-prompt-registry state))
         (skill-catalog (%agent-scope-state-skill-catalog state))
         (messages (completion-request-messages request)))
    (when skill-catalog
      (let ((injected-p (%agent-scope-state-skill-catalog-injected-p state))
            (before (session-log-length log)))
        (when (or injected-p (skill-catalog-skills skill-catalog))
          (inject-skill-catalog skill-catalog log)
          (when (or injected-p (> (session-log-length log) before))
            (setf (%agent-scope-state-skill-catalog-injected-p state) t))
          (when (> (session-log-length log) before)
            (setf messages (session-log-model-messages log))))))
    (let* ((prompt-text
             (%runtime-combine-system-prompt runtime base-system-prompt
                                             prompt-registry context))
           (updated-messages (%runtime-update-system-message messages prompt-text)))
      (make-completion-request
       :model (completion-request-model request)
       :messages updated-messages
       :temperature (completion-request-temperature request)
       :max-tokens (completion-request-max-tokens request)
       :tools (copy-list (completion-request-tools request))))))

(defun %runtime-merge-scope-hooks (hooks state log)
  (let ((scope-prepare
          (lambda (request)
            (%runtime-scoped-prepare-request state log request))))
    (if hooks
        (let ((existing-prepare (agent-hooks-prepare-request hooks)))
          (make-agent-hooks
           :pre-step (agent-hooks-pre-step hooks)
           :prepare-request
           (lambda (info)
             (let* ((prepared (and existing-prepare (funcall existing-prepare info)))
                    (request (if (typep prepared 'completion-request)
                                 prepared
                                 (getf info :request))))
               (funcall scope-prepare request)))
           :request-error (agent-hooks-request-error hooks)
           :assistant-stream (agent-hooks-assistant-stream hooks)
           :tool-event (agent-hooks-tool-event hooks)
           :turn-stopping (agent-hooks-turn-stopping hooks)))
        (make-agent-hooks
         :prepare-request
         (lambda (info)
           (funcall scope-prepare (getf info :request)))))))
