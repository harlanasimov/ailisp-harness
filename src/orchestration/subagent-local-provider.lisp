(in-package #:ailh-orchestration)

;;; Local subagent provider implementation

;;; Local provider implementation

(defmethod subagent-provider-open-session ((provider local-subagent-provider)
                                           manager handle)
  (let* ((backend (subagent-manager-backend manager))
         (sid (managed-subagent-session-id handle))
         (metadata (append
                    (list :subagent-name (managed-subagent-name handle)
                          :subagent-provider (managed-subagent-provider-id handle)
                          :subagent-depth (managed-subagent-depth handle))
                    (when (managed-subagent-parent-name handle)
                      (list :subagent-parent (managed-subagent-parent-name handle)))
                    (copy-list (%managed-subagent-metadata handle)))))
    (if (managed-subagent-forked-p handle)
        (let ((source (managed-subagent-forked-from handle)))
          (unless (and (stringp source) (plusp (length source)))
            (error 'invalid-subagent-execution
                   :reason "Fork subagent requires a source session id."))
          (session-fork backend source sid :metadata metadata))
        (progn
          (when (session-backend-exists-p backend sid)
            (error 'duplicate-managed-subagent :identifier sid))
          (open-session-handle backend sid
                               :mode :write
                               :metadata metadata
                               :recover nil)))))

(defun %managed-subagent-context (handle spec)
  (let ((factory (%managed-subagent-context-factory handle))
        (parent (%managed-subagent-parent-context handle)))
    (funcall factory parent spec)))

(defmethod subagent-provider-run ((provider local-subagent-provider)
                                  manager handle)
  (declare (ignore provider))
  (let* ((spec (managed-subagent-spec handle))
         (task (managed-subagent-task handle))
         (session-handle (managed-subagent-session-handle handle))
         (log (session-handle-log session-handle))
         (parent-scope (managed-subagent-scope handle))
         (run-scope (when parent-scope
                      (scope-child parent-scope
                                   :name (list (subagent-id spec) :run))))
         (effective-scope (or run-scope parent-scope))
         (context nil)
         (budgeted nil)
         (agent nil)
         (token (managed-subagent-cancellation-token handle)))
    (unwind-protect
         (handler-case
             (let* ((system-prompt (subagent-system-prompt spec))
                    (has-history-p (not (null (session-log-model-messages log)))))
               (when (and system-prompt has-history-p)
                 (session-log-append
                  log
                  (make-message-event :message (make-system-message system-prompt)
                                      :delivery :normal)))
               (setf context (%managed-subagent-context handle spec))
               (unless (typep context 'context)
                 (error 'invalid-subagent-execution
                        :reason (format nil "Subagent context factory returned ~S, not a CONTEXT."
                                        context)))
               (setf budgeted
                     (make-instance 'budgeted-tool-executor
                                    :inner (subagent-tool-executor spec)
                                    :max-tool-calls (subagent-max-tool-calls spec)))
               (let* ((tool-registry
                        (if effective-scope
                            (make-tool-registry
                             :definitions (tool-registry-definitions
                                           (subagent-tool-registry spec))
                             :scope effective-scope)
                            (subagent-tool-registry spec)))
                      (effective-agent
                        (make-agent
                         :context context
                         :provider-id (subagent-provider-id spec)
                         :model (subagent-model spec)
                         :system-prompt (if has-history-p nil system-prompt)
                         :scope effective-scope
                         :tool-registry tool-registry
                         :tool-executor budgeted
                         :max-turns (subagent-max-turns spec)
                         :temperature (subagent-temperature spec)
                         :max-tokens (subagent-max-tokens spec)
                         :retry-policy (subagent-retry-policy spec)
                         :timeout (subagent-timeout spec)
                         :event-log log
                         :checkpoint-function (make-session-checkpoint-function session-handle))))
                 (setf agent effective-agent
                       (managed-subagent-agent handle) effective-agent)
                 (%append-extension
                  log :subagent
                  (list :action :started
                        :name (managed-subagent-name handle)
                        :session-id (managed-subagent-session-id handle)
                        :provider-id (managed-subagent-provider-id handle)
                        :depth (managed-subagent-depth handle)
                        :task task)
                  :source "subagent-manager"
                  :flush t)
                 (conversation-append-message (agent-conversation effective-agent)
                                              (make-user-message task))
                 (let* ((run-result (run-agent effective-agent
                                               :cancellation-token token))
                        (stop-reason (agent-run-result-stop-reason run-result))
                        (final-message (agent-run-result-final-message run-result))
                        (output (if final-message (message-content final-message) ""))
                        (cancelled-p (or (eq stop-reason :cancelled)
                                         (cancellation-token-cancelled-p token)))
                        (status (if cancelled-p :cancelled :ok))
                        (condition (when cancelled-p
                                     (make-condition 'agent-cancelled :reason
                                                     (or (cancellation-token-reason token)
                                                         "Subagent cancelled."))))
                        (result
                          (make-instance 'subagent-run-result
                                         :subagent-id (subagent-id spec)
                                         :task task
                                         :status status
                                         :condition condition
                                         :agent-run-result run-result
                                         :output output
                                         :stop-reason stop-reason
                                         :turns (agent-run-result-turns run-result)
                                         :tool-call-count (%budgeted-tool-executor-used budgeted)
                                         :budget-exceeded-p
                                         (or (%budgeted-tool-executor-exceeded-p budgeted)
                                             (eq stop-reason :max-turns))
                                         :agent effective-agent
                                         :context context
                                         :name (managed-subagent-name handle)
                                         :session-id (managed-subagent-session-id handle)
                                         :depth (managed-subagent-depth handle)
                                         :forked-p (managed-subagent-forked-p handle))))
                   (%append-extension
                    log :subagent
                    (list :action :settled
                          :name (managed-subagent-name handle)
                          :session-id (managed-subagent-session-id handle)
                          :status status
                          :output output)
                    :source "subagent-manager"
                    :flush t)
                   (session-handle-flush session-handle)
                   result)))
           (error (condition)
             (let* ((cancelled-p (or (typep condition 'agent-cancelled)
                                     (typep condition 'tool-execution-cancelled)
                                     (cancellation-token-cancelled-p token)))
                    (status (if cancelled-p :cancelled :error)))
               (when (and (managed-subagent-session-handle handle)
                          (not (session-handle-closed-p
                                (managed-subagent-session-handle handle))))
                 (ailh-kernel:with-cleanup-errors-ignored
       (%append-extension
                   (session-handle-log (managed-subagent-session-handle handle))
                   :subagent
                   (list :action :settled
                         :name (managed-subagent-name handle)
                         :session-id (managed-subagent-session-id handle)
                         :status status
                         :condition-text (format nil "~A" condition))
                   :source "subagent-manager"
                   :flush t)))
               (make-instance 'subagent-run-result
                              :subagent-id (subagent-id spec)
                              :task task
                              :status status
                              :condition condition
                              :agent-run-result nil
                              :output nil
                              :stop-reason nil
                              :turns 0
                              :tool-call-count
                              (if budgeted (%budgeted-tool-executor-used budgeted) 0)
                              :budget-exceeded-p
                              (if budgeted
                                  (%budgeted-tool-executor-exceeded-p budgeted)
                                  nil)
                              :agent agent
                              :context context
                              :name (managed-subagent-name handle)
                              :session-id (managed-subagent-session-id handle)
                              :depth (managed-subagent-depth handle)
                              :forked-p (managed-subagent-forked-p handle)))))
      (when run-scope
        (scope-dispose run-scope :signal-errors nil)))))
