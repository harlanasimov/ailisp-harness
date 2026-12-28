(defpackage #:mini-harness
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:context-resolve-service
                #:harness-error
                #:kernel-plugins
                #:make-plugin-catalog
                #:make-plugin-descriptor
                #:plugin
                #:plugin-activate
                #:plugin-health
                #:plugin-id
                #:plugin-initialize
                #:plugin-provide-service
                #:plugin-state
                #:plugin-stop)
  (:import-from #:ailh-boot
                #:activate-composition
                #:bootstrap-error-reason
                #:bootstrap-host
                #:bootstrap-host-context
                #:bootstrap-host-diagnostics
                #:bootstrap-host-kernel
                #:bootstrap-host-mode
                #:bootstrap-host-state
                #:bootstrap-launch-mode
                #:bootstrap-load-core-plugin-bundles
                #:bootstrap-protected-service-error
                #:bootstrap-register-mode
                #:bootstrap-shutdown
                #:bootstrap-start
                #:invalid-bootstrap-profile
                #:make-bootstrap-host
                #:make-composition-manager
                #:make-profile
                #:resolve-composition)
  (:import-from #:ailh-ir
                #:make-tool-definition
                #:make-tool-parameter)
  (:import-from #:ailh-llm
                #:make-assistant-message
                #:make-fake-provider
                #:make-user-message
                #:message-content
                #:provider-registry-register)
  (:import-from #:ailh-agent-runtime
                #:agent-loop-build-runtime
                #:agent-loop-run
                #:agent-run-result-final-message
                #:agent-run-result-stop-reason
                #:agent-run-result-turns
                #:make-message-event
                #:make-turn-end-event
                #:make-turn-start-event)
  (:import-from #:ailh-agent-protocol
                #:context-controller-for-run
                #:prepare-run-context)
  (:import-from #:ailh-session
                #:session-handle-append-events
                #:session-handle-close
                #:session-handle-flush
                #:session-service-export-data
                #:session-service-open-handle
                #:session-service-project
                #:session-service-query
                #:session-service-report)
  (:import-from #:ailh-workflow
                #:make-workflow
                #:make-workflow-step
                #:workflow-id
                #:workflow-registry-find
                #:workflow-registry-ids
                #:workflow-registry-register)
  (:import-from #:ailh-integrations
                #:mcp-manager-config
                #:mcp-manager-register-server)
  (:import-from #:ailh-tools
                #:make-tool-permission
                #:tool-executor-register
                #:tool-executor-register-permission
                #:tool-registry-register)
  (:documentation "Mini-harness built on AILH-BOOT and selected core plugin bundles.

Programmatic-host example: create a bootstrap host, load core plugin bundles,
start the plugin tree, register a custom host mode, and drive an agent through
the resolved core services (:AGENT-LOOP, :MODEL-GATEWAY, :PROVIDER-REGISTRY,
:TOOL-REGISTRY, :TOOL-EXECUTOR, ...).")
  (:export
   #:+demo-tool-id+
   #:+mini-harness-default-bundles+
   #:+offline-provider-id+
   #:install-demo-tool
   #:install-offline-provider
   #:make-mini-harness
   #:mini-harness
   #:mini-harness-bundles
   #:mini-harness-context
   #:mini-harness-error
   #:mini-harness-error-reason
   #:mini-harness-host
   #:mini-harness-kernel
   #:mini-harness-approval-service
   #:mini-harness-context-demo
   #:mini-harness-mcp-config-demo
   #:make-mini-harness-protected-plugin
   #:mini-harness-protected-plugin
   #:mini-harness-protected-service-demo
   #:mini-harness-register-mode
   #:mini-harness-run-agent
   #:mini-harness-service
   #:mini-harness-service-p
   #:mini-harness-session-demo
   #:mini-harness-workflow-demo
   #:run-app
   #:shutdown-mini-harness
   #:start-mini-harness))
