(in-package #:mini-harness)

(defun core-service-ids ()
  "Core service contracts exercised by the mini-harness example."
  '(:agent-loop
    :agent-manager
    :run-manager
    :model-gateway
    :provider-registry
    :tool-registry
    :tool-executor
    :builtin-tools
    :session-persistence
    :context-controller
    :security-manager
    :execution-service
    :workspace-service
    :skill-catalog
    :workflow-registry
    :orchestration-runtime
    :mcp-manager
    :lsp-manager))

(defun %mini-mode-launcher (harness)
  (lambda (host arguments)
    (let* ((prompt (or (getf arguments :prompt) "hello mini harness"))
           (result (mini-harness-run-agent harness prompt))
           (final-message (agent-run-result-final-message result)))
      (format t "mode: ~S~%" (bootstrap-host-mode host))
      (format t "prompt: ~S~%" prompt)
      (format t "agent stop: ~S~%" (agent-run-result-stop-reason result))
      (format t "agent turns: ~D~%" (agent-run-result-turns result))
      (format t "agent final: ~S~%"
              (and final-message
                   (message-content final-message)))
      result)))

(defun mini-harness-register-mode (harness &key (mode :mini))
  "Register the custom host MODE on HARNESS's bootstrap host."
  (check-type harness mini-harness)
  (bootstrap-register-mode
   (mini-harness-host harness)
   mode
   (%mini-mode-launcher harness))
  mode)

(defun run-app ()
  "Start the mini-harness, run the demo agent through a custom host mode, and stop."
  (let ((harness (make-mini-harness)))
    (unwind-protect
         (progn
           (start-mini-harness harness)
           (install-demo-tool harness)
           (install-offline-provider harness)
           (format t "mini-harness started: ~D plugins~%"
                   (length (kernel-plugins (mini-harness-kernel harness))))
           (format t "available core services: ~{~S~^, ~}~%"
                   (remove-if-not (lambda (id)
                                    (mini-harness-service-p harness id))
                                  (core-service-ids)))
           (mini-harness-register-mode harness :mode :mini)
           (bootstrap-launch-mode
            (mini-harness-host harness)
            :mini
            :arguments (list :prompt "hello mini harness"))
           (let ((session (mini-harness-session-demo harness))
                 (context (mini-harness-context-demo harness))
                 (workflow (mini-harness-workflow-demo harness))
                 (mcp (mini-harness-mcp-config-demo harness)))
             (format t "session persistence: backend=~S messages=~D events=~D~%"
                     (getf session :backend-kind)
                     (getf session :message-count)
                     (getf session :event-count))
             (format t "context controller: snapshot-produced=~S messages=~D model=~S~%"
                     (not (null (getf context :snapshot-id)))
                     (getf context :snapshot-message-count)
                     (getf context :snapshot-model))
             (format t "workflow registry: ~{~S~^, ~}~%"
                     (getf workflow :workflow-ids))
             (format t "mcp config: server=~S transport=~S command=~S~%"
                     (getf mcp :server-id)
                     (getf mcp :transport)
                     (getf mcp :command))
             (mini-harness-protected-service-demo))
           (format t "host diagnostics ok: ~S~%"
                   (getf (bootstrap-host-diagnostics
                          (mini-harness-host harness) :stage :inspect)
                         :ok)))
      (shutdown-mini-harness harness)
      (format t "host state after shutdown: ~S~%"
              (bootstrap-host-state (mini-harness-host harness))))))
