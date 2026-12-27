(in-package #:ailh-control)

;;; Data conversion helpers

(defun %condition-text (condition)
  (when condition
    (princ-to-string condition)))

(defun %condition-type (condition)
  (when condition
    (prin1-to-string (type-of condition))))

(defun %message-data (message)
  (list :role (message-role message)
        :content (message-content message)
        :tool-calls
        (mapcar (lambda (call)
                  (list :id (tool-call-id call)
                        :name (tool-call-name call)
                        :arguments (copy-list (tool-call-arguments call))))
                (message-tool-calls message))
        :tool-call-id (message-tool-call-id message)
        :tool-name (message-tool-name message)))

(defun %usage-data (usage)
  (when usage
    (list :prompt-tokens (token-usage-prompt-tokens usage)
          :completion-tokens (token-usage-completion-tokens usage)
          :total-tokens (token-usage-total-tokens usage))))

(defun %request-data (request)
  (when request
    (list :model (completion-request-model request)
          :message-count (length (completion-request-messages request))
          :temperature (completion-request-temperature request)
          :max-tokens (completion-request-max-tokens request)
          :tool-ids (mapcar #'tool-definition-id (completion-request-tools request)))))

(defun %response-data (response)
  (when response
    (list :message (%message-data (completion-response-message response))
          :finish-reason (completion-response-finish-reason response)
          :model (completion-response-model response)
          :usage (%usage-data (completion-response-usage response)))))

(defun %step-data (step)
  (let ((base
          (list :index (agent-step-index step)
                :turn (agent-step-turn step)
                :kind (agent-step-kind step)
                :status (agent-step-status step)
                :condition (%condition-text (agent-step-condition step))
                :condition-type (%condition-type (agent-step-condition step)))))
    (cond
      ((typep step 'model-step)
       (append base
               (list :request (%request-data (model-step-request step))
                     :response (%response-data (model-step-response step)))))
      ((typep step 'tool-step)
       (let ((call (tool-step-tool-call step)))
         (append base
                 (list :tool-call-id (tool-call-id call)
                       :tool-name (tool-call-name call)
                       :arguments (copy-list (tool-step-arguments step))
                       :result (tool-step-result step)))))
      (t
       base))))

(defun %plugin-info-data (info)
  (list :id (plugin-info-id info)
        :name (plugin-info-name info)
        :version (plugin-info-version info)
        :status (plugin-info-status info)
        :state (plugin-info-state info)
        :dependencies (copy-list (plugin-info-dependencies info))
        :optional-dependencies (copy-list (plugin-info-optional-dependencies info))
        :version-requirements (copy-tree (plugin-info-version-requirements info))
        :waiting-reasons (copy-tree (plugin-info-waiting-reasons info))
        :degraded-reasons (copy-tree (plugin-info-degraded-reasons info))
        :service-providers (copy-tree (plugin-info-service-providers info))
        :owned-resources (copy-tree (plugin-info-owned-resources info))
        :class-name (prin1-to-string (plugin-info-class-name info))
        :config (copy-tree (plugin-info-config info))))

(defun %control-backend-session-ids (backend)
  (session-backend-ids backend))

(defun %control-backend-load-session (backend session-id)
  (unless (session-backend-exists-p backend session-id)
    (error 'unknown-session :session-id session-id))
  (let ((handle (open-session-handle backend session-id :mode :read :recover nil)))
    (unwind-protect
         (let* ((log (session-handle-log handle))
                (messages (session-log-model-messages log))
                (steps (agent-trace-steps (session-log-project-trace log))))
           (make-session :id session-id
                         :metadata (session-handle-metadata handle)
                         :messages messages
                         :steps steps))
      (session-handle-close handle))))

(defun %resolve-session (plane session-id store-id)
  (multiple-value-bind (store actual-store-id)
      (%lookup-control-entry plane :session-store store-id)
    (let* ((requested (cond
                        ((null session-id) nil)
                        ((symbolp session-id) (symbol-name session-id))
                        (t session-id)))
           (id (or requested
                   (let ((ids (%control-backend-session-ids store)))
                     (and ids (first ids))))))
      (unless id
        (error 'unknown-control-entry :kind :session :id nil))
      (let ((session
              (handler-case
                  (%control-backend-load-session store id)
                (unknown-session ()
                  (error 'unknown-control-entry :kind :session :id id)))))
        (values session id actual-store-id)))))

;;; Kernel and plugin data

(defun kernel-data (&optional plane kernel-id)
  "Return a deterministic inspection plist for a registered kernel.

The selected kernel defaults to the first registered kernel when KERNEL-ID is
NIL. Selecting an unknown kernel signals UNKNOWN-CONTROL-ENTRY."
  (let ((plane (%ensure-control-plane plane)))
    (multiple-value-bind (kernel actual-id)
        (%lookup-control-entry plane :kernel kernel-id)
      (let ((snapshot (make-kernel-snapshot kernel)))
        (list :id actual-id
              :state (kernel-snapshot-state snapshot)
              :start-order (copy-list (kernel-snapshot-start-order snapshot))
              :context-metadata (copy-tree (kernel-snapshot-context-metadata snapshot))
              :plugins (mapcar #'%plugin-info-data
                               (kernel-snapshot-plugins snapshot))
              :plugin-states
              (copy-tree (kernel-snapshot-plugin-states snapshot))
              :service-graph
              (copy-tree (kernel-snapshot-service-graph snapshot))
              :scoped-contributions
              (copy-tree (kernel-snapshot-scoped-contributions snapshot)))))))

(defun plugins-data (&optional plane kernel-id)
  "Return the plugin inspection plists for a registered kernel."
  (copy-list (getf (kernel-data plane kernel-id) :plugins)))

(defun kernel-plugin-states-data (&optional plane kernel-id)
  "Return structured plugin state summaries for a registered kernel."
  (copy-tree (getf (kernel-data plane kernel-id) :plugin-states)))

(defun kernel-service-graph-data (&optional plane kernel-id)
  "Return the effective service graph for a registered kernel."
  (copy-tree (getf (kernel-data plane kernel-id) :service-graph)))

(defun kernel-scoped-contributions-data (&optional plane kernel-id)
  "Return scoped contribution summaries for a registered kernel."
  (copy-tree (getf (kernel-data plane kernel-id) :scoped-contributions)))

;;; Configuration, service, and transaction data

(defun kernel-config-data (&optional plane kernel-id)
  "Return the configuration protocol view for a registered kernel.

The result contains :KERNEL-ID, :LAYERS (lowest to highest precedence),
:EFFECTIVE resolved values, and :SCHEMA metadata. The kernel consumes the
minimal configuration protocol; schema, layer, and effective resolution are
owned by AILH-CONFIG and provided by the composition root. Selecting an
unknown kernel signals UNKNOWN-CONTROL-ENTRY."
  (let ((plane (%ensure-control-plane plane)))
    (multiple-value-bind (kernel actual-id)
        (%lookup-control-entry plane :kernel kernel-id)
      (append (list :kernel-id actual-id)
              (kernel-configuration-dump (kernel-config kernel))))))

(defun kernel-config-schema-data (&optional plane kernel-id)
  "Return only the schema description for a registered kernel's configuration."
  (copy-list (getf (kernel-config-data plane kernel-id) :schema)))

(defun kernel-services-data (&optional plane kernel-id)
  "Return service definition plists for a registered kernel in registration order."
  (let ((plane (%ensure-control-plane plane)))
    (multiple-value-bind (kernel actual-id)
        (%lookup-control-entry plane :kernel kernel-id)
      (declare (ignore actual-id))
      (let ((registry (kernel-service-registry kernel)))
        (mapcar (lambda (id)
                  (let ((definition (service-registry-find registry id)))
                    (list :id (service-definition-id definition)
                          :dependencies (copy-list
                                         (service-definition-dependencies definition))
                          :inject (copy-list (service-definition-inject definition))
                          :scope (service-definition-scope definition)
                          :owner (service-definition-owner definition)
                          :value-supplied-p
                          (service-definition-value-supplied-p definition))))
                (service-registry-ids registry))))))

(defun kernel-transactions-data (&optional plane kernel-id)
  "Return plugin transaction audit records for a registered kernel."
  (let ((plane (%ensure-control-plane plane)))
    (multiple-value-bind (kernel actual-id)
        (%lookup-control-entry plane :kernel kernel-id)
      (declare (ignore actual-id))
      (mapcar (lambda (transaction)
                (list :operation (plugin-transaction-operation transaction)
                      :plugin-id (plugin-transaction-plugin-id transaction)
                      :status (plugin-transaction-status transaction)
                      :condition (plugin-transaction-condition transaction)
                      :rollback-errors
                      (copy-list (plugin-transaction-rollback-errors transaction))
                      :owned-resources
                      (copy-tree (plugin-transaction-owned-resources transaction))))
              (kernel-transactions kernel)))))

;;; Session data

(defun sessions-data (&optional plane store-id)
  "Return summary plists for all sessions in the selected store."
  (let ((plane (%ensure-control-plane plane)))
    (multiple-value-bind (store actual-store-id)
        (%lookup-control-entry plane :session-store store-id)
      (mapcar (lambda (id)
                (let ((session
                        (handler-case
                            (%control-backend-load-session store id)
                          (unknown-session ()
                            (error 'unknown-control-entry :kind :session :id id)))))
                  (append (list :store-id actual-store-id)
                          (session-summary session))))
              (%control-backend-session-ids store)))))

(defun session-data (session-id &optional plane store-id)
  "Return a detailed inspection plist for SESSION-ID in the selected store.

When SESSION-ID is NIL the first session in the store is selected."
  (let ((plane (%ensure-control-plane plane)))
    (multiple-value-bind (session actual-id actual-store-id)
        (%resolve-session plane session-id store-id)
      (declare (ignore actual-id))
      (append (session-summary session)
              (list :store-id actual-store-id
                    :messages (mapcar #'%message-data (session-messages session))
                    :steps (mapcar #'%step-data (session-steps session)))))))

;;; Agent data

(defun agents-data (&optional plane)
  "Return summary plists for all registered agents in PLANE."
  (let* ((plane (%ensure-control-plane plane))
         (ids (control-agent-ids plane)))
    (mapcar (lambda (id)
              (let ((agent (control-agent-find plane id)))
                (list :id id
                      :provider-id (agent-provider-id agent)
                      :model (agent-model agent)
                      :running-p (agent-running-p agent)
                      :message-count (length (conversation-messages
                                              (agent-conversation agent)))
                      :step-count (length (agent-trace-steps
                                           (agent-trace agent))))))
            ids)))

(defun agent-trace-data (agent-id &optional plane)
  "Return conversation and structured trace data for a registered agent.

When AGENT-ID is NIL the first registered agent is selected."
  (let ((plane (%ensure-control-plane plane)))
    (multiple-value-bind (agent actual-id)
        (%lookup-control-entry plane :agent agent-id)
      (let ((messages (conversation-messages (agent-conversation agent)))
            (steps (agent-trace-steps (agent-trace agent))))
        (list :id actual-id
              :provider-id (agent-provider-id agent)
              :model (agent-model agent)
              :running-p (agent-running-p agent)
              :message-count (length messages)
              :step-count (length steps)
              :messages (mapcar #'%message-data messages)
              :steps (mapcar #'%step-data steps))))))

;;; Rendering helpers

(defun %write-message-lines (stream messages)
  (if (null messages)
      (format stream "  (none)~%")
      (loop for message in messages
            for index from 1
            do (format stream "  ~D. [~S] ~S"
                       index
                       (message-role message)
                       (message-content message))
               (when (message-tool-calls message)
                 (format stream " tool-calls=~S"
                         (mapcar (lambda (call)
                                   (list :id (tool-call-id call)
                                         :name (tool-call-name call)
                                         :arguments (copy-list (tool-call-arguments call))))
                                 (message-tool-calls message))))
               (when (message-tool-call-id message)
                 (format stream " tool-call-id=~S" (message-tool-call-id message)))
               (when (message-tool-name message)
                 (format stream " tool-name=~S" (message-tool-name message)))
               (terpri stream))))

(defun %write-step-lines (stream steps)
  (if (null steps)
      (format stream "  (none)~%")
      (dolist (step steps)
        (format stream "  ~D. ~S turn=~D status=~S"
                (agent-step-index step)
                (agent-step-kind step)
                (agent-step-turn step)
                (agent-step-status step))
        (when (agent-step-condition step)
          (format stream " condition=~A (~A)"
                  (princ-to-string (agent-step-condition step))
                  (prin1-to-string (type-of (agent-step-condition step)))))
        (cond
          ((typep step 'model-step)
           (let ((request (model-step-request step))
                 (response (model-step-response step)))
             (when request
               (format stream " request-model=~S messages=~D tools=~S"
                       (completion-request-model request)
                       (length (completion-request-messages request))
                       (mapcar #'tool-definition-id
                               (completion-request-tools request))))
             (when response
               (format stream " response=~S finish=~S"
                       (message-content (completion-response-message response))
                       (completion-response-finish-reason response)))))
          ((typep step 'tool-step)
           (let ((call (tool-step-tool-call step)))
             (format stream " tool=~S id=~S args=~S result=~S"
                     (tool-call-name call)
                     (tool-call-id call)
                     (tool-step-arguments step)
                     (tool-step-result step)))))
        (terpri stream))))

(defun render-kernel (&optional plane kernel-id)
  "Render a readable kernel and plugin summary string for Emacs buffers."
  (let ((data (kernel-data plane kernel-id)))
    (with-output-to-string (stream)
      (format stream "Kernel ~S~%  state: ~S~%  start order: ~{~S~^, ~}~%  context: ~{~S~^, ~}~%  plugins (~D):~%"
              (getf data :id)
              (getf data :state)
              (getf data :start-order)
              (getf data :context-metadata)
              (length (getf data :plugins)))
      (let ((plugins (getf data :plugins)))
        (if (null plugins)
            (format stream "    (none)~%")
            (dolist (plugin plugins)
              (format stream "    ~S [~A] version=~A status=~S dependencies=~{~S~^, ~} optional=~{~S~^, ~}~%"
                      (getf plugin :id)
                      (getf plugin :name)
                      (getf plugin :version)
                      (getf plugin :status)
                      (getf plugin :dependencies)
                      (getf plugin :optional-dependencies)))))
      (let* ((graph (getf data :service-graph))
             (services (getf graph :services))
             (contributions (getf data :scoped-contributions)))
        (format stream "  services (~D):~%" (length services))
        (dolist (service services)
          (format stream "    ~S available=~S provider=~S reason=~S~%"
                  (getf service :id)
                  (getf service :available-p)
                  (getf service :provider-id)
                  (getf service :reason)))
        (format stream "  scoped contribution scopes: ~D~%"
                (length contributions))))))

(defun render-plugins (&optional plane kernel-id)
  "Render detailed plugin inspection text for a registered kernel."
  (let* ((data (kernel-data plane kernel-id))
         (plugins (getf data :plugins)))
    (with-output-to-string (stream)
      (format stream "Plugins for kernel ~S (~D):~%"
              (getf data :id)
              (length plugins))
      (if (null plugins)
          (format stream "  (none)~%")
          (dolist (plugin plugins)
            (format stream "Plugin ~S [~A]~%  version: ~A~%  status: ~S~%  class: ~A~%  dependencies: ~{~S~^, ~}~%  optional dependencies: ~{~S~^, ~}~%  version requirements: ~S~%  config: ~S~%"
                    (getf plugin :id)
                    (getf plugin :name)
                    (getf plugin :version)
                    (getf plugin :status)
                    (getf plugin :class-name)
                    (getf plugin :dependencies)
                    (getf plugin :optional-dependencies)
                    (getf plugin :version-requirements)
                    (getf plugin :config))
            (when (getf plugin :waiting-reasons)
              (format stream "  waiting reasons: ~S~%"
                      (getf plugin :waiting-reasons)))
            (when (getf plugin :degraded-reasons)
              (format stream "  degraded reasons: ~S~%"
                      (getf plugin :degraded-reasons)))
            (when (getf plugin :service-providers)
              (format stream "  service providers: ~S~%"
                      (getf plugin :service-providers)))
            (when (getf plugin :owned-resources)
              (format stream "  owned effects: ~S~%"
                      (getf plugin :owned-resources))))))))

(defun %control-render-config-schema-entry-p (entry)
  (and (listp entry) (getf entry :key)))

(defun %control-render-config-schema-data (schema stream)
  (cond
    ((null schema)
     (format stream "(no configuration schema)~%"))
    ((and (listp schema)
          (every #'%control-render-config-schema-entry-p schema))
     (dolist (entry schema)
       (format stream "~S type=~A required=~S default=~S~%"
               (getf entry :key)
               (or (getf entry :type) "any")
               (getf entry :required-p)
               (if (getf entry :default-supplied-p)
                   (getf entry :default)
                   :none))))
    (t
     (format stream "~S~%" schema))))

(defun %control-render-config-data (data stream)
  (let ((layers (getf data :layers)))
    (format stream "Layers (~D):~%" (length layers))
    (if (null layers)
        (format stream "  (none)~%")
        (dolist (layer layers)
          (format stream "  ~S priority=~D values=~S~%"
                  (getf layer :name)
                  (getf layer :priority)
                  (getf layer :values))))
    (format stream "Effective: ~S~%" (getf data :effective))
    (format stream "Schema:~%")
    (%control-render-config-schema-data (getf data :schema) stream)))

(defun render-kernel-config (&optional plane kernel-id)
  "Render a readable configuration protocol summary for a registered kernel."
  (let ((plane (%ensure-control-plane plane)))
    (multiple-value-bind (kernel actual-id)
        (%lookup-control-entry plane :kernel kernel-id)
      (let ((data (kernel-configuration-dump (kernel-config kernel))))
        (with-output-to-string (stream)
          (format stream "Configuration for kernel ~S~%" actual-id)
          (%control-render-config-data data stream))))))

(defun render-kernel-config-schema (&optional plane kernel-id)
  "Render a readable configuration schema summary for a registered kernel."
  (let ((plane (%ensure-control-plane plane)))
    (multiple-value-bind (kernel actual-id)
        (%lookup-control-entry plane :kernel kernel-id)
      (declare (ignore actual-id))
      (with-output-to-string (stream)
        (%control-render-config-schema-data
         (getf (kernel-configuration-dump (kernel-config kernel)) :schema)
         stream)))))

(defun render-kernel-services (&optional plane kernel-id)
  "Render a readable service registry summary for a registered kernel."
  (let* ((plane (%ensure-control-plane plane))
         (data (kernel-services-data plane kernel-id)))
    (with-output-to-string (stream)
      (format stream "Services (~D):~%" (length data))
      (if (null data)
          (format stream "  (none)~%")
          (dolist (service data)
            (format stream "  ~S scope=~S owner=~S dependencies=~{~S~^, ~} inject=~S value=~S~%"
                    (getf service :id)
                    (getf service :scope)
                    (getf service :owner)
                    (getf service :dependencies)
                    (getf service :inject)
                    (getf service :value-supplied-p)))))))

(defun render-kernel-transactions (&optional plane kernel-id)
  "Render plugin transaction audit records for a registered kernel."
  (let* ((plane (%ensure-control-plane plane))
         (data (kernel-transactions-data plane kernel-id)))
    (with-output-to-string (stream)
      (format stream "Plugin transactions (~D):~%" (length data))
      (if (null data)
          (format stream "  (none)~%")
          (dolist (transaction data)
            (format stream "  ~S ~S status=~S condition=~S rollback-errors=~D owned-resources=~D~%"
                    (getf transaction :operation)
                    (getf transaction :plugin-id)
                    (getf transaction :status)
                    (if (getf transaction :condition)
                        (princ-to-string (getf transaction :condition))
                        :none)
                    (length (getf transaction :rollback-errors))
                    (length (getf transaction :owned-resources))))))))

(defun render-sessions (&optional plane store-id)
  "Render a readable session list string for Emacs buffers."
  (let ((plane (%ensure-control-plane plane)))
    (multiple-value-bind (store actual-store-id)
        (%lookup-control-entry plane :session-store store-id)
      (let ((ids (%control-backend-session-ids store)))
        (with-output-to-string (stream)
          (format stream "Sessions in store ~S (~D):~%" actual-store-id (length ids))
          (if (null ids)
              (format stream "  (none)~%")
              (dolist (id ids)
                (let* ((session (%control-backend-load-session store id))
                       (summary (session-summary session)))
                  (format stream "  ~S messages=~D steps=~D model=~D tool=~D error=~D metadata=~S~%"
                          (getf summary :id)
                          (getf summary :message-count)
                          (getf summary :step-count)
                          (getf summary :model-step-count)
                          (getf summary :tool-step-count)
                          (getf summary :error-step-count)
                          (getf summary :metadata))))))))))

(defun render-session (session-id &optional plane store-id)
  "Render a readable session inspection string for Emacs buffers.

When SESSION-ID is NIL the first session in the store is selected."
  (let ((plane (%ensure-control-plane plane)))
    (multiple-value-bind (session actual-id actual-store-id)
        (%resolve-session plane session-id store-id)
      (let ((summary (session-summary session)))
        (with-output-to-string (stream)
          (format stream "Session ~S (store ~S)~%  metadata: ~S~%  messages: ~D~%  steps: ~D (model=~D, tool=~D, error=~D)~%Messages (~D):~%"
                  actual-id
                  actual-store-id
                  (getf summary :metadata)
                  (getf summary :message-count)
                  (getf summary :step-count)
                  (getf summary :model-step-count)
                  (getf summary :tool-step-count)
                  (getf summary :error-step-count)
                  (session-message-count session))
          (%write-message-lines stream (session-messages session))
          (format stream "Steps (~D):~%" (session-step-count session))
          (%write-step-lines stream (session-steps session)))))))

(defun render-agents (&optional plane)
  "Render a readable agent list string for Emacs buffers."
  (let* ((plane (%ensure-control-plane plane))
         (data (agents-data plane)))
    (with-output-to-string (stream)
      (format stream "Agents (~D):~%" (length data))
      (if (null data)
          (format stream "  (none)~%")
          (dolist (agent data)
            (format stream "  ~S provider=~S model=~S messages=~D steps=~D running=~S~%"
                    (getf agent :id)
                    (getf agent :provider-id)
                    (getf agent :model)
                    (getf agent :message-count)
                    (getf agent :step-count)
                    (getf agent :running-p)))))))

(defun render-agent-trace (agent-id &optional plane)
  "Render a readable agent conversation and trace string for Emacs buffers.

When AGENT-ID is NIL the first registered agent is selected."
  (let ((plane (%ensure-control-plane plane)))
    (multiple-value-bind (agent actual-id)
        (%lookup-control-entry plane :agent agent-id)
      (let ((messages (conversation-messages (agent-conversation agent)))
            (steps (agent-trace-steps (agent-trace agent))))
        (with-output-to-string (stream)
          (format stream "Agent ~S (provider=~S model=~S running=~S)~%Conversation (~D):~%"
                  actual-id
                  (agent-provider-id agent)
                  (agent-model agent)
                  (agent-running-p agent)
                  (length messages))
          (%write-message-lines stream messages)
          (format stream "Trace (~D):~%" (length steps))
          (%write-step-lines stream steps))))))
