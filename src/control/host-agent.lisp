(in-package #:ailh-control)

(defun control-host-run-summary (host run)
  "Return a safe summary plist for control RUN."
  (declare (ignore host))
  (check-type run control-run)
  (list :run-id (control-run-id run)
        :agent-id (control-run-agent-id run)
        :session-id (control-run-session-id run)
        :status (control-run-status run)
        :stop-reason (control-run-stop-reason run)
        :turns (control-run-turns run)
        :final-message (control-run-final-message run)
        :condition (control-run-condition-text run)
        :condition-type (control-run-condition-type run)
        :usage (when (or (%control-run-usage-prompt-tokens run)
                         (%control-run-usage-completion-tokens run)
                         (%control-run-usage-total-tokens run))
                 (list :prompt-tokens (%control-run-usage-prompt-tokens run)
                       :completion-tokens (%control-run-usage-completion-tokens run)
                       :total-tokens (%control-run-usage-total-tokens run)))))

(defun %agent-summary-data (plane id)
  (let ((agent (control-agent-find plane id)))
    (list :id id
          :provider-id (agent-provider-id agent)
          :model (agent-model agent)
          :running-p (agent-running-p agent)
          :message-count (length (conversation-messages (agent-conversation agent)))
          :step-count (length (agent-trace-steps (agent-trace agent))))))

(defun agent-summary-data (plane id)
  (multiple-value-bind (agent actual-id) (%lookup-control-entry plane :agent id)
    (declare (ignore agent))
    (%agent-summary-data plane actual-id)))

;;; Session lifecycle over durable session backends

(defun %control-bounded-text (value &optional (limit 2048))
  (let ((text (cond
                ((stringp value) value)
                ((null value) "")
                (t (princ-to-string value)))))
    (if (> (length text) limit)
        (concatenate 'string (subseq text 0 limit) "...[truncated]")
        text)))

(defun %control-usage-data (usage)
  (when usage
    (list :prompt-tokens (token-usage-prompt-tokens usage)
          :completion-tokens (token-usage-completion-tokens usage)
          :total-tokens (token-usage-total-tokens usage))))

(defun %host-note-usage-locked (run usage)
  (when (and run usage)
    (let ((prompt (token-usage-prompt-tokens usage))
          (completion (token-usage-completion-tokens usage))
          (total (token-usage-total-tokens usage)))
      (when prompt (setf (%control-run-usage-prompt-tokens run) prompt))
      (when completion (setf (%control-run-usage-completion-tokens run) completion))
      (when total (setf (%control-run-usage-total-tokens run) total)))))

(defun %control-tool-call-data (call)
  (when call
    (list :id (tool-call-id call)
          :name (tool-call-name call)
          :arguments (copy-tree (tool-call-arguments call)))))

(defun %dispatch-control-mapping (mapping host agent-id info)
  (call-event-handler (current-event-catalog)
                      :control
                      mapping
                      (list host agent-id info)
                      :name :agent-event
                      :default nil))

(defun %control-agent-pre-step-hook (host agent-id info)
  (%dispatch-control-mapping :hook/pre-step host agent-id info))

(defun %control-agent-turn-stopping-hook (host agent-id info)
  (%dispatch-control-mapping :hook/turn-stopping host agent-id info))

(defun %control-agent-tool-event-hook (host agent-id info)
  (%dispatch-control-mapping :hook/tool-event host agent-id info))

(defun %control-agent-assistant-stream-hook (host agent-id info)
  (%dispatch-control-mapping :hook/assistant-stream host agent-id info))

(defun %control-agent-hooks (host agent-id)
  (make-agent-hooks
   :pre-step (lambda (info) (%control-agent-pre-step-hook host agent-id info))
   :assistant-stream (lambda (info)
                       (%control-agent-assistant-stream-hook host agent-id info))
   :tool-event (lambda (info)
                 (%control-agent-tool-event-hook host agent-id info))
   :turn-stopping (lambda (info)
                    (%control-agent-turn-stopping-hook host agent-id info))))

(defun make-control-host-agent-scope
    (&key context parent (name :control-host-agent-provider))
  "Create and return a dedicated control-host agent scope with a service registry.

CONTEXT is the base context to child; when omitted, PARENT scope's context is
used. The returned scope owns its child context and service-registry overlay so
disposing the attached agent or scope releases both. Use this helper when
constructing a scoped agent (pass it as :SCOPE) instead of creating a bare scope
without a service registry."
  (when parent
    (unless (typep parent 'scope)
      (error 'invalid-control-request
             :reason (format nil "Agent scope :PARENT must be a live SCOPE, got ~S."
                             parent))))
  (let ((base-context (or context
                          (and parent (scope-context parent)))))
    (unless (typep base-context 'context)
      (error 'invalid-control-request
             :reason "MAKE-CONTROL-HOST-AGENT-SCOPE requires :CONTEXT or a :PARENT scope with a context."))
    (let* ((parent-registry
             (or (and parent (scope-service-registry parent))
                 (context-service-registry base-context)
                 (make-service-registry)))
           (registry (make-service-registry :parent parent-registry))
           (child-context (context-child base-context))
           (scope (make-scope
                   :parent parent
                   :name name
                   :context child-context
                   :service-registry registry
                   :dispose-context-p t
                   :dispose-service-registry-p t)))
      scope)))

(defun control-host-ensure-agent-scope
    (agent &key (name :control-host-agent-provider))
  "Return AGENT's provider-capable scope, attaching one when AGENT is scope-less.

If AGENT already has a scope with a service registry, that scope is returned.
If AGENT has a bare scope without a service registry, signals
INVALID-CONTROL-REQUEST; construct scoped agents with
MAKE-CONTROL-HOST-AGENT-SCOPE so control-host registration can install
approval/question provider overrides without shared executor mutation."
  (check-type agent agent)
  (let* ((scope (agent-scope agent))
         (registry (and scope (scope-service-registry scope))))
    (cond
      ((and scope registry)
       scope)
      (scope
       (error 'invalid-control-request
              :reason "AGENT already has a scope without a service registry overlay; construct scoped agents with MAKE-CONTROL-HOST-AGENT-SCOPE before control-host registration."))
      (t
       (let ((new-scope
               (make-control-host-agent-scope
                :context (agent-context agent) :name name)))
         (agent-attach-scope agent new-scope :owns-scope-p t)
         new-scope)))))

(defun %control-host-install-agent-providers (host agent &key (approval-p t)
                                                        (question-p t))
  "Install control host approval/question providers on AGENT's scoped registry.

Returns true when scoped provider services were installed. Scope-less agents
receive a dedicated agent scope/context service-registry overlay via
CONTROL-HOST-ENSURE-AGENT-SCOPE. Agents that already have a scope without a
service-registry overlay fail closed; runtime paths never mutate a shared tool
executor's approval/question hooks."
  (when (or approval-p question-p)
    (let ((scope (control-host-ensure-agent-scope agent)))
      (when approval-p
        (scope-provide-service
         scope :tool-approval-provider
         :value (make-control-approval-hook host)
         :contract-version
         +tool-approval-provider-service-contract-version+
         :owner :control-host))
      (when question-p
        (scope-provide-service
         scope :question-provider
         :value (make-control-question-hook host)
         :contract-version
         +question-provider-service-contract-version+
         :owner :control-host))
      t)))

(defun control-host-register-agent (host id agent &key session-id (control-approvals t))
  "Register AGENT under ID in HOST's plane and install host interaction providers.

When CONTROL-APPROVALS is true a CONTROL-APPROVAL-HOOK bound to HOST is
published as a scoped :TOOL-APPROVAL-PROVIDER service override for AGENT, and a
CONTROL-QUESTION-HOOK is published as its scoped :QUESTION-PROVIDER override,
so UI clients receive approval and question requests without mutating shared
tool executors. SESSION-ID records optional session association for diagnostics."
  (check-type host control-host)
  (check-type agent agent)
  (when session-id
    (unless (stringp session-id)
      (error 'invalid-control-request
             :reason "Agent :SESSION-ID must be a string.")))
  (%with-host-lock (host)
    (control-agent-register (control-host-plane host) id agent)
    (handler-case
        (%control-host-install-agent-providers
         host agent :approval-p control-approvals)
      (error (condition)
        (control-agent-remove (control-host-plane host) id)
        (error condition)))
    (when session-id
      (setf (gethash id (%host-agent-sessions host)) session-id))
    (%host-emit-locked host :agent.registered
                       (%agent-summary-data (control-host-plane host) id))
    agent))

(defun %host-attached-session-p (host session-id)
  (loop for value being the hash-values of (%host-agent-sessions host)
        thereis (equal value session-id)))

(defun %host-prepare-agent-session (host id session-id &key title)
  (let ((handle nil)
        (created-session-p nil))
    (when session-id
      (%with-host-lock (host)
        (unless (and (stringp session-id) (plusp (length session-id)))
          (error 'invalid-control-request
                 :reason "Agent :SESSION-ID must be a non-empty string."))
        (when (%host-attached-session-p host session-id)
          (error 'invalid-control-request
                 :reason (format nil "Session ~S is already attached to a control agent."
                                 session-id)))
        (let ((backend (control-host-session-backend host)))
          (unless (session-backend-exists-p backend session-id)
            (setf created-session-p t))
          (setf handle (open-session-handle
                        backend session-id
                        :mode :write
                        :metadata (when created-session-p
                                    (%host-metadata-with-composition
                                     host
                                     (append (list :control-agent id)
                                             (when (and (stringp title)
                                                        (plusp (length title)))
                                               (list :title title)))))))
          (when (and handle (not created-session-p)
                     (stringp title) (plusp (length title)))
            (session-handle-update-metadata handle :title title)))))
    (values handle created-session-p
            (if handle (session-handle-log handle) (make-session-log)))))

(defun control-host-create-agent (host &key id provider-id model session-id
                                       system-prompt (max-turns 24)
                                       (streaming-p nil) title)
  "Create and register a control-host agent, optionally bound to a durable session.

HOST must carry an explicit agent factory supplied by host composition/runtime
services; a missing factory fails closed because the control layer does not
assemble capability components. The factory is called with a creation plist and
must return an AGENT. The host prepares the durable event log/session handle and
passes :EVENT-LOG, :SESSION-HANDLE, :HOOKS, and :SESSION-CREATED-P so assembled
agents keep host-owned session persistence."
  (check-type host control-host)
  (unless (%valid-control-id-p id)
    (error 'invalid-control-request
           :reason "Agent :ID must be a non-empty symbol or string."))
  (unless (and provider-id (symbolp provider-id))
    (error 'invalid-control-request
           :reason "Agent :PROVIDER-ID must be a non-nil symbol."))
  (unless (and (stringp model) (plusp (length model)))
    (error 'invalid-control-request
           :reason "Agent :MODEL must be a non-empty string."))
  (unless (and (integerp max-turns) (plusp max-turns))
    (error 'invalid-control-request
           :reason "Agent :MAX-TURNS must be a positive integer."))
  (when (and system-prompt (not (stringp system-prompt)))
    (error 'invalid-control-request
           :reason "Agent :SYSTEM-PROMPT must be NIL or a string."))
  (unless (member streaming-p '(t nil) :test #'eq)
    (error 'invalid-control-request
           :reason "Agent :STREAMING-P must be T or NIL."))
  (when (and title (not (stringp title)))
    (error 'invalid-control-request
           :reason "Agent :TITLE must be NIL or a string."))
  (let ((factory (control-host-agent-factory host)))
    (unless factory
      (error 'invalid-control-request
             :reason "Control host requires an explicit agent factory supplied by host services/runtime."))
    (multiple-value-bind (handle created-session-p log)
        (%host-prepare-agent-session host id session-id :title title)
      (handler-case
          (let* ((hooks (%control-agent-hooks host id))
                 (agent
                   (funcall factory
                            (list :host host
                                  :id id
                                  :provider-id provider-id
                                  :model model
                                  :session-id session-id
                                  :system-prompt system-prompt
                                  :max-turns max-turns
                                  :streaming-p streaming-p
                                  :context (control-host-context host)
                                  :event-log log
                                  :session-handle handle
                                  :session-created-p created-session-p
                                  :hooks hooks))))
            (unless (typep agent 'agent)
              (error 'invalid-control-request
                     :reason "Control host agent factory did not return an AGENT."))
            (%with-host-lock (host)
              (when (and session-id (%host-attached-session-p host session-id))
                (error 'invalid-control-request
                       :reason (format nil "Session ~S is already attached to a control agent."
                                       session-id)))
              (control-agent-register (control-host-plane host) id agent)
              (handler-case
                  (%control-host-install-agent-providers host agent)
                (error (condition)
                  (control-agent-remove (control-host-plane host) id)
                  (error condition)))
              (setf (gethash id (%host-agent-sessions host)) session-id)
              (when handle
                (setf (gethash id (%host-agent-handles host)) handle))
              (when created-session-p
                (%host-emit-locked host :session.created
                                   (%host-session-summary host session-id)))
              (%host-emit-locked host :agent.registered
                                 (%agent-summary-data (control-host-plane host) id)))
            agent)
        (error (condition)
          (when handle
            (ailh-kernel:with-cleanup-errors-ignored
       (session-handle-close handle)))
          (error condition))))))

(defun %host-flush-agent-handle (host agent-id)
  (let ((handle (%with-host-lock (host)
                  (gethash agent-id (%host-agent-handles host)))))
    (when handle
      (handler-case
          (unless (session-handle-closed-p handle)
            (session-handle-flush handle))
        (error () nil)))))

(defun %host-complete-run (host run status stop-reason turns final-message condition)
  (%host-flush-agent-handle host (control-run-agent-id run))
  (let ((condition-text (%condition-text condition))
        (condition-type (%condition-type condition)))
    (%with-host-lock (host)
      (setf (control-run-status run) status
            (control-run-stop-reason run) stop-reason
            (control-run-turns run) (or turns 0)
            (control-run-final-message run) final-message
            (control-run-condition-text run) condition-text
            (control-run-condition-type run) condition-type)
      (when (eq (gethash (control-run-agent-id run) (%host-active-runs host)) run)
        (remhash (control-run-agent-id run) (%host-active-runs host)))
      (let ((summary (control-host-run-summary host run)))
        (%host-emit-locked host :run.finished summary)
        summary))))

(defun %control-run-worker (host run)
  (let ((*control-current-run* run)
        (agent (control-run-agent run)))
    (handler-case
        (let* ((result (run-agent agent :max-turns (control-run-max-turns run)))
               (stop-reason (agent-run-result-stop-reason result))
               (message (agent-run-result-final-message result))
               (status (if (eq stop-reason :cancelled) :cancelled :completed)))
          (%host-complete-run host run status stop-reason
                              (agent-run-result-turns result)
                              (and message (message-content message))
                              nil))
      (error (condition)
        (%host-complete-run host run :error nil
                            (or (and (agent-last-run-state agent)
                                     (agent-run-state-turns (agent-last-run-state agent)))
                                0)
                            nil condition)))))

(defun %start-control-run-fiber (host run)
  (let* ((agent (control-run-agent run))
         (scope (agent-scope agent))
         (scope-live-p (and scope (not (scope-disposed-p scope))))
         (context (or (and scope-live-p (scope-context scope))
                      (agent-context agent)))
         (kernel (context-kernel context))
         (supervisor (and kernel (kernel-fiber-supervisor kernel)))
         (fiber
           (apply #'make-fiber
                  (append
                   (list :name (format nil "control-run-~A" (control-run-id run))
                         :supervisor supervisor
                         :context context
                         :cancellation-token (control-run-token run)
                         :metadata (list :run-id (control-run-id run)
                                         :agent-id (control-run-agent-id run)
                                         :session-id (control-run-session-id run))
                         :function (lambda () (%control-run-worker host run)))
                   (when scope-live-p (list :scope scope))))))
    (setf (control-run-fiber run) fiber)
    (fiber-start fiber)
    fiber))

(defun %control-block-plist-p (value)
  (and (%proper-list-p value) (evenp (length value))))

(defun %control-block-optional-string (plist key context)
  (when (%has-param-p plist key)
    (let ((value (%param plist key)))
      (unless (or (null value) (eq value :null) (stringp value))
        (error 'invalid-control-request
               :reason (format nil "~A :~A must be a string." context key)))
      (if (stringp value) value nil))))

(defun %control-parse-content-block (form)
  (unless (%control-block-plist-p form)
    (error 'invalid-control-request
           :reason "Content block must be a property list."))
  (let* ((raw-type (%param form :type))
         (type (cond
                 ((keywordp raw-type) raw-type)
                 ((stringp raw-type)
                  (intern (string-upcase raw-type) :keyword))
                 (t raw-type))))
    (case type
      (:text
       (unless (and (stringp (%param form :text))
                    (plusp (length (%param form :text))))
         (error 'invalid-control-request
                :reason "Text content block requires a non-empty :TEXT string."))
       (make-text-block (%param form :text)))
      (:image
       (let ((uri (%param form :uri))
             (media-type (%control-block-optional-string form :media-type "Image block"))
             (alt-text (%control-block-optional-string form :alt-text "Image block"))
             (data (%control-block-optional-string form :data "Image block")))
         (unless (and (stringp uri) (plusp (length uri)))
           (error 'invalid-control-request
                  :reason "Image content block requires a non-empty :URI string."))
         (make-image-block uri :media-type media-type :alt-text alt-text :data data)))
      (:file
       (let ((uri (%param form :uri))
             (media-type (%control-block-optional-string form :media-type "File block"))
             (name (%control-block-optional-string form :name "File block"))
             (data (%control-block-optional-string form :data "File block"))
             (size (%param form :size nil))
             (digest (%control-block-optional-string form :digest "File block")))
         (unless (and (stringp uri) (plusp (length uri)))
           (error 'invalid-control-request
                  :reason "File content block requires a non-empty :URI string."))
         (make-file-block uri :media-type media-type :name name
                              :size size :digest digest :data data)))
      (otherwise
       (error 'invalid-control-request
              :reason (format nil "Content block :TYPE must be :TEXT, :IMAGE, or :FILE, got ~S." type))))))

(defun %control-parse-content-blocks (value)
  (when value
    (unless (%proper-list-p value)
      (error 'invalid-control-request
             :reason "Content :BLOCKS must be a proper list of block plists."))
    (mapcar #'%control-parse-content-block value)))

(defun control-host-start-agent-prompt (host agent-id prompt &key max-turns content-blocks)
  "Start an asynchronous agent run and return its running summary.

PROMPT is a string; optional CONTENT-BLOCKS may carry user text/image/file
blocks (the prompt string remains the textual message content)."
  (check-type host control-host)
  (unless (and (stringp prompt)
               (or (plusp (length prompt)) content-blocks))
    (error 'invalid-control-request
           :reason "Agent prompt must be a non-empty string or include content blocks."))
  (when (and content-blocks
             (not (and (listp content-blocks)
                       (every (lambda (block) (typep block 'content-block))
                              content-blocks))))
    (error 'invalid-control-request
           :reason "Agent prompt content blocks must be a list of CONTENT-BLOCK instances."))
  (when (and max-turns (not (and (integerp max-turns) (plusp max-turns))))
    (error 'invalid-control-request
           :reason "Agent :MAX-TURNS must be NIL or a positive integer."))
  (let ((run nil))
    (%with-host-lock (host)
      (multiple-value-bind (agent actual-id)
          (%lookup-control-entry (control-host-plane host) :agent agent-id)
        (when (or (agent-running-p agent)
                  (gethash actual-id (%host-active-runs host)))
          (error 'control-agent-busy :agent-id actual-id))
        (let* ((token (agent-reset-cancellation agent))
               (run-id (format nil "run-~D" (incf (%host-run-counter host))))
               (session-id (gethash actual-id (%host-agent-sessions host))))
          (agent-inject-message
           agent
           (if content-blocks
               (make-user-message prompt :content-blocks content-blocks)
               prompt))
          (setf run (make-instance 'control-run
                                   :run-id run-id
                                   :agent-id actual-id
                                   :agent agent
                                   :session-id session-id
                                   :prompt prompt
                                   :max-turns max-turns
                                   :token token))
          (setf (gethash run-id (%host-runs host)) run)
          (setf (%host-run-order host)
                (append (%host-run-order host) (list run-id)))
          (setf (gethash actual-id (%host-active-runs host)) run)
          (remhash actual-id (%host-agent-turns host))
          (let ((started-summary (control-host-run-summary host run)))
            (%host-emit-locked host :run.started started-summary)
            (when (platform-threading-supported-p)
              (%start-control-run-fiber host run))))))
    (unless run
      (error 'invalid-control-request :reason "Could not start agent run."))
    (progn
      (unless (platform-threading-supported-p)
        (%control-run-worker host run))
      (control-host-run-summary host run))))

(defun control-host-wait-for-run (host run-id &key timeout)
  "Wait for RUN-ID to settle and return its summary, or signal CONTROL-WAIT-TIMEOUT."
  (check-type host control-host)
  (unless (and (stringp run-id) (plusp (length run-id)))
    (error 'invalid-control-request
           :reason "Run id must be a non-empty string."))
  (when (and timeout (not (and (realp timeout) (plusp timeout))))
    (error 'invalid-control-request
           :reason "Wait timeout must be NIL or a positive real."))
  (let ((deadline (when timeout (make-platform-deadline timeout))))
    (loop
      (let ((run (gethash run-id (%host-runs host))))
        (unless run
          (error 'unknown-control-entry :kind :run :id run-id))
        (unless (eq (control-run-status run) :running)
          (return (control-host-run-summary host run)))
        (when (and deadline (deadline-expired-p deadline))
          (error 'control-wait-timeout :kind :run :id run-id))
        (platform-sleep 0.005)))))

(defun control-host-prompt (host agent-id prompt &key wait max-turns content-blocks)
  "Prompt an agent, optionally waiting for the run to settle."
  (let ((summary (control-host-start-agent-prompt host agent-id prompt
                                                  :max-turns max-turns
                                                  :content-blocks content-blocks)))
    (if wait
        (control-host-wait-for-run host (getf summary :run-id))
        summary)))

(defun control-host-cancel-agent (host agent-id &key reason)
  "Request cooperative cancellation of AGENT-ID's active run."
  (check-type host control-host)
  (unless (or (null reason) (stringp reason))
    (error 'invalid-control-request
           :reason "Cancellation reason must be NIL or a string."))
  (%with-host-lock (host)
    (multiple-value-bind (agent actual-id)
        (%lookup-control-entry (control-host-plane host) :agent agent-id)
      (let ((run (gethash actual-id (%host-active-runs host))))
        (agent-cancel agent reason)
        (let ((effective-reason (or reason
                                    (cancellation-token-reason
                                     (agent-cancellation-token agent)))))
          (when run
            (%host-emit-locked host :run.cancel-requested
                               (list :run-id (control-run-id run)
                                     :agent-id actual-id
                                     :reason effective-reason)))
          (list :cancelled-p (not (null run))
                :agent-id actual-id
                :run-id (and run (control-run-id run))
                :reason effective-reason))))))

(defun control-host-steer-agent (host agent-id message)
  "Queue MESSAGE for delivery at agent AGENT-ID's next model step."
  (check-type host control-host)
  (unless (and (stringp message) (plusp (length message)))
    (error 'invalid-control-request
           :reason "Steer message must be a non-empty string."))
  (%with-host-lock (host)
    (multiple-value-bind (agent actual-id)
        (%lookup-control-entry (control-host-plane host) :agent agent-id)
      (agent-steer-message agent message)
      (%host-emit-locked host :agent.steer
                         (list :agent-id actual-id :message message))
      (list :queued-p t :agent-id actual-id :delivery :steer))))

(defun control-host-followup-agent (host agent-id message)
  "Queue MESSAGE as a followup for agent AGENT-ID."
  (check-type host control-host)
  (unless (and (stringp message) (plusp (length message)))
    (error 'invalid-control-request
           :reason "Followup message must be a non-empty string."))
  (%with-host-lock (host)
    (multiple-value-bind (agent actual-id)
        (%lookup-control-entry (control-host-plane host) :agent agent-id)
      (agent-followup-message agent message)
      (%host-emit-locked host :agent.followup
                         (list :agent-id actual-id :message message))
      (list :queued-p t :agent-id actual-id :delivery :followup))))

(defun control-host-unregister-agent (host id)
  "Cancel, unregister, and detach resources for agent ID; return true when removed."
  (check-type host control-host)
  (%with-host-lock (host)
    (multiple-value-bind (agent actual-id)
        (%lookup-control-entry (control-host-plane host) :agent id)
      (agent-cancel agent "Agent unregistered from control host.")
      (handler-case
          (dispose-agent agent)
        (error () nil))
      (let ((handle (gethash actual-id (%host-agent-handles host))))
        (when handle
          (ailh-kernel:with-cleanup-errors-ignored
       (session-handle-close handle))
          (remhash actual-id (%host-agent-handles host))))
      (remhash actual-id (%host-agent-sessions host))
      (remhash actual-id (%host-active-runs host))
      (remhash actual-id (%host-agent-turns host))
      (control-agent-remove (control-host-plane host) actual-id)
      (%host-emit-locked host :agent.removed (list :id actual-id))
      t)))

;;; Approval and question roundtrips
