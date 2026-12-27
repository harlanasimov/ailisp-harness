(defpackage #:mini-harness
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:context-resolve-service
                #:harness-error
                #:kernel-plugins)
  (:import-from #:ailh-boot
                #:bootstrap-host
                #:bootstrap-host-context
                #:bootstrap-host-diagnostics
                #:bootstrap-host-kernel
                #:bootstrap-host-mode
                #:bootstrap-host-state
                #:bootstrap-launch-mode
                #:bootstrap-load-core-plugin-bundles
                #:bootstrap-register-mode
                #:bootstrap-shutdown
                #:bootstrap-start
                #:make-bootstrap-host)
  (:import-from #:ailh-ir
                #:make-tool-definition
                #:make-tool-parameter)
  (:import-from #:ailh-llm
                #:make-fake-provider
                #:message-content
                #:provider-registry-register)
  (:import-from #:ailh-agent
                #:agent-loop-build-runtime
                #:agent-loop-run
                #:agent-run-result-final-message
                #:agent-run-result-stop-reason
                #:agent-run-result-turns)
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
   #:mini-harness-register-mode
   #:mini-harness-run-agent
   #:mini-harness-service
   #:mini-harness-service-p
   #:run-app
   #:shutdown-mini-harness
   #:start-mini-harness))
