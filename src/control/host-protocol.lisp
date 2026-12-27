(in-package #:ailh-control)

(defun control-host-snapshot (host)
  "Return a full UI-neutral snapshot plus the current event cursor."
  (check-type host control-host)
  (%with-host-lock (host)
    (let* ((plane (control-host-plane host))
           (kernel-ids (control-kernel-ids plane))
           (agent-ids (control-agent-ids plane))
           (store-ids (control-store-ids plane))
           (runs (mapcar (lambda (run-id)
                           (control-host-run-summary host
                                                     (gethash run-id (%host-runs host))))
                         (copy-list (%host-run-order host))))
           (approvals (mapcar
                       (lambda (id) (%host-approval-snapshot
                                     (gethash id (%host-approvals host))))
                       (copy-list (%host-approval-order host))))
           (questions (mapcar
                       (lambda (id) (%host-question-snapshot
                                     (gethash id (%host-questions host))))
                       (copy-list (%host-question-order host))))
           (store-sessions
             (loop for store-id in store-ids
                   append (or (%safe-inspect-call
                               (lambda () (sessions-data plane store-id)))
                              '()))))
      (list :protocol-version +control-protocol-version+
            :cursor (%host-current-cursor-locked host)
            :capabilities (control-host-capabilities host)
            :kernels (mapcar (lambda (id) (%safe-inspect-call
                                            (lambda () (kernel-data plane id))))
                             kernel-ids)
            :agents (mapcar (lambda (id) (%safe-inspect-call
                                           (lambda () (agent-summary-data plane id))))
                            agent-ids)
            :sessions (%host-session-summaries-locked host)
            :store-sessions store-sessions
            :runs runs
            :approvals approvals
            :questions questions
            :orchestration
            (let ((orchestration (%host-orchestration-runtime host)))
              (and orchestration (orchestration-runtime-report orchestration)))))))

(defun %dispatch-control-method (host method params)
  (%validate-params params)
  (case method
    (:ping (list :pong t
                 :protocol-version +control-protocol-version+
                 :cursor (control-host-current-cursor host)))
    (:capabilities (control-host-capabilities host))
    (:snapshot (control-host-snapshot host))
    (:follow
     (control-host-follow host
                          :after (%param params :after nil)
                          :limit (%param params :limit +control-default-follow-limit+)))
    (:diagnostics (control-host-diagnostics host
                                            :kernel-id (%param params :kernel-id nil)))
    (:diagnostics/report
     (control-host-diagnostics-report host
                                      :kernel-id (%param params :kernel-id nil)))
    (:errors (control-error-code-reference))
    (:inspect/error-codes (control-error-code-reference))
    ;; Sessions
    (:session/create
     (control-host-session-create host
                                  :id (%param params :id nil)
                                  :metadata (%param params :metadata nil)
                                  :title (%param params :title nil)))
    (:session/list
     (control-host-session-summaries host
                                     :id (%param params :id nil)
                                     :metadata (%param params :metadata nil)
                                     :limit (%param params :limit nil)))
    (:session/get
     (control-host-session-detail host (%require-string params :id)))
    (:session/resume
     (control-host-session-resume host (%require-string params :id)))
    (:session/query
     (control-host-session-query host
                                 :id (%param params :id nil)
                                 :metadata (%param params :metadata nil)
                                 :limit (%param params :limit nil)))
    (:session/projection
     (control-host-session-projection
      host (%require-string params :id)
      :include-messages (%require-boolean params :include-messages :default nil)
      :include-trace (%require-boolean params :include-trace :default nil)))
    (:session/search
     (control-host-session-search
      host (%require-string params :id) (%require-string params :text)
      :case-sensitive (%require-boolean params :case-sensitive :default nil)
      :limit (%param params :limit nil)))
    (:session/delete
     (control-host-session-delete host (%require-string params :id)))
    (:session/update
     (apply #'control-host-session-update host (%require-string params :id)
            (append
             (when (%has-param-p params :metadata)
               (list :metadata (%param params :metadata nil)))
             (when (%has-param-p params :title)
               (list :title (%param params :title nil))))))
    (:session/fork
     (control-host-session-fork
      host (%require-string params :source-id)
      (%require-string params :new-id)
      :cut-sequence (%param params :cut-sequence nil)
      :metadata (%param params :metadata nil)
      :title (%param params :title nil)))
    (:session/export
     (control-host-session-export
      host (%require-string params :id)
      :format (%param params :format :json)
      :cut-sequence (%param params :cut-sequence nil)))
    (:session/replay
     (control-host-session-replay host (%require-string params :id)))
    ;; Orchestration
    (:orchestration/get
     (control-host-orchestration
      host
      :agent-id (%param params :agent-id nil)
      :session-id (%param params :session-id nil)))
    (:orchestration/skills/reload
     (control-host-reload-skills host
                                 :agent-id (%param params :agent-id nil)))
    (:orchestration/workflow/run
     (control-host-run-workflow
      host (%require-string params :workflow-id)
      :input (%param params :input "")
      :agent-id (%param params :agent-id nil)
      :session-id (%param params :session-id nil)
      :provider-id (%param params :provider-id nil)
      :model (%param params :model nil)
      :run-id (%param params :run-id nil)))
    (:orchestration/workflow/resume
     (control-host-resume-workflow
      host (%require-string params :workflow-id)
      (%require-string params :run-id)
      :agent-id (%param params :agent-id nil)
      :session-id (%param params :session-id nil)
      :provider-id (%param params :provider-id nil)
      :model (%param params :model nil)))
    (:orchestration/subagents
     (control-host-orchestration-subagents host))
    (:orchestration/subagent/cancel
     (control-host-cancel-subagent
      host (%require-string params :id)
      :interrupt (%require-boolean params :interrupt :default nil)
      :reason (%param params :reason nil)))
    ;; Agents
    (:agent/create
     (control-host-create-agent
      host
      :id (%param params :id nil)
      :provider-id (%param params :provider-id nil)
      :model (%param params :model nil)
      :session-id (%param params :session-id nil)
      :title (%param params :title nil)
      :system-prompt (%param params :system-prompt nil)
      :max-turns (%param params :max-turns 24)
      :streaming-p (%require-boolean params :streaming-p :default nil))
     (agent-summary-data (control-host-plane host) (%param params :id nil)))
    (:agent/list (agents-data (control-host-plane host)))
    (:agent/get (agent-trace-data (%agent-id-param params)
                                  (control-host-plane host)))
    (:agent/remove
     (control-host-unregister-agent host (%agent-id-param params)))
    (:agent/prompt
     (let* ((agent-id (%agent-id-param params))
            (content-blocks (%control-parse-content-blocks
                             (%param params :content-blocks nil)))
            (prompt (%param params :prompt nil))
            (wait (%require-boolean params :wait :default nil))
            (max-turns (%param params :max-turns nil)))
       (unless (stringp prompt)
         (error 'invalid-control-request
                :reason "Parameter :PROMPT must be a string."))
       (unless (or (plusp (length prompt)) content-blocks)
         (error 'invalid-control-request
                :reason "Parameter :PROMPT must be non-empty unless :CONTENT-BLOCKS are supplied."))
       (control-host-prompt host agent-id prompt
                            :wait wait :max-turns max-turns
                            :content-blocks content-blocks)))
    (:agent/steer
     (control-host-steer-agent host (%agent-id-param params)
                               (%require-string params :message)))
    (:agent/followup
     (control-host-followup-agent host (%agent-id-param params)
                                  (%require-string params :message)))
    (:agent/cancel
     (control-host-cancel-agent host (%agent-id-param params)
                                :reason (%param params :reason nil)))
    (:agent/context
     (control-host-agent-context host (%agent-id-param params)))
    (:agent/compact
     (control-host-compact-agent host (%agent-id-param params)
                                 :reason (%param params :reason "Manual context compaction.")))
    ;; Approvals
    (:approval/list
     (control-host-approvals host
                             :pending-only (%require-boolean
                                            params :pending-only :default nil)))
    (:approval/decide
     (unless (%has-param-p params :approved)
       (error 'invalid-control-request
              :reason "Approval request requires :APPROVED."))
     (control-host-decide-approval host
                                   (%require-string params :request-id)
                                   (%require-boolean params :approved)
                                   :reason (%param params :reason nil)))
    ;; Questions
    (:question/ask
     (control-host-ask-question host
                                (%require-string params :prompt)
                                :options (%param params :options nil)
                                :context (%param params :context nil)))
    (:question/list
     (control-host-questions host
                             :pending-only (%require-boolean
                                            params :pending-only :default nil)))
    (:question/answer
     (control-host-answer-question host
                                   (%require-string params :request-id)
                                   (%param params :answer nil)))
    ;; Public inspection protocol methods
    (:inspect/kernel
     (kernel-data (control-host-plane host) (%param params :kernel-id nil)))
    (:inspect/plugins
     (plugins-data (control-host-plane host) (%param params :kernel-id nil)))
    (:inspect/kernel-config
     (kernel-config-data (control-host-plane host) (%param params :kernel-id nil)))
    (:inspect/kernel-config-schema
     (kernel-config-schema-data (control-host-plane host) (%param params :kernel-id nil)))
    (:inspect/kernel-services
     (kernel-services-data (control-host-plane host) (%param params :kernel-id nil)))
    (:inspect/kernel-plugin-states
     (kernel-plugin-states-data (control-host-plane host)
                                (%param params :kernel-id nil)))
    (:inspect/kernel-service-graph
     (kernel-service-graph-data (control-host-plane host)
                                (%param params :kernel-id nil)))
    (:inspect/kernel-contributions
     (kernel-scoped-contributions-data (control-host-plane host)
                                       (%param params :kernel-id nil)))
    (:inspect/kernel-transactions
     (kernel-transactions-data (control-host-plane host) (%param params :kernel-id nil)))
    (:inspect/store-sessions
     (sessions-data (control-host-plane host) (%param params :store-id nil)))
    (:inspect/store-session
     (session-data (%param params :session-id nil)
                   (control-host-plane host)
                   (%param params :store-id nil)))
    (:inspect/agents
     (agents-data (control-host-plane host)))
    (:inspect/agent-trace
     (agent-trace-data (%param params :agent-id nil)
                       (control-host-plane host)))
    (:inspect/plugin-tree
     (control-host-plugin-tree host))
    (:inspect/plugin-composition
     (control-host-plugin-composition host))
    (:inspect/composition
     (control-host-composition host))
    (:inspect/lock-manifest
     (control-host-lock-manifest host))
    (:inspect/service-providers
     (control-host-service-providers host))
    (:inspect/waiting-reasons
     (control-host-waiting-reasons host))
    (:inspect/effective-config
     (control-host-effective-config host))
    (:inspect/health
     (control-host-health host))
    (otherwise
     (error 'unknown-control-method :method method))))

(defun control-host-dispatch (host request)
  "Validate REQUEST and return a versioned response envelope.

Errors become structured :OK NIL responses; HOST never mutates untrusted input."
  (check-type host control-host)
  (let* ((raw-id (and (listp request) (getf request :id)))
         (request-id (and (stringp raw-id) raw-id)))
    (handler-case
        (progn
          (validate-control-request request)
          (unless (eql (getf request :version) +control-protocol-version+)
            (error 'unsupported-control-version :version (getf request :version)))
          (unless (control-token-equal-p (getf request :token)
                                         (control-host-auth-token host))
            (error 'unauthorized-control-request
                   :reason "Control auth token is missing or invalid."))
          (let* ((method (getf request :method))
                 (params (getf request :params))
                 (result (%dispatch-control-method host method params)))
            (control-success-response request-id result)))
      (control-protocol-error (condition)
        (let* ((error (condition-to-control-error condition)))
          (control-error-response request-id
                                  (getf error :code)
                                  (getf error :message)
                                  :details (getf error :details))))
      (harness-error (condition)
        (let* ((error (condition-to-control-error condition)))
          (control-error-response request-id
                                  (getf error :code)
                                  (getf error :message)
                                  :details (getf error :details))))
      (error (condition)
        (let* ((error (condition-to-control-error condition)))
          (control-error-response request-id
                                  (getf error :code)
                                  (getf error :message)
                                  :details (getf error :details)))))))

(defun control-host-request (host method &key params token)
  "Build an authenticated in-process request for HOST and return its response.

When TOKEN is NIL HOST's local token is used; transport clients must send the
token explicitly in their request envelope."
  (check-type host control-host)
  (let ((id (%with-host-lock (host)
              (format nil "req-~D" (incf (%host-request-counter host)))))
        (effective-token (or token (control-host-auth-token host))))
    (control-host-dispatch host
                           (make-control-request method
                                                 :id id
                                                 :token effective-token
                                                 :params params))))

(defun control-host-call (host method &key params token)
  "Call METHOD on HOST and return the response envelope."
  (control-host-request host method :params params :token token))

(defun control-default-call (method &optional params)
  "Call METHOD on the optional default control host via the protocol bridge."
  (control-host-request (or *control-host*
                            (return-from control-default-call
                              (control-error-response
                               nil :no-host "No default control host is installed.")))
                        method :params params))

(defun control-host-result (response)
  "Return RESPONSE's :RESULT or signal a protocol error for :OK NIL responses."
  (validate-control-response response)
  (if (getf response :ok)
      (getf response :result)
      (let ((error (getf response :error)))
        (error 'invalid-control-request
               :reason (getf error :message)
               :code (getf error :code)
               :details (getf error :details)))))
