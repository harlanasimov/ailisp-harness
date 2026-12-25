(defpackage #:ailh-product-adapter
  (:use #:cl)
  (:import-from #:ailh-orchestration-runtime
                #:+orchestration-runtime-context-key+
                #:+orchestration-runtime-service-contract-version+
                #:context-orchestration-runtime
                #:install-orchestration-runtime
                #:load-workflow-file
                #:load-workflow-registry
                #:make-orchestration-runtime
                #:orchestration-cancel-subagent
                #:orchestration-inject-skill-catalog
                #:orchestration-interrupt-subagent
                #:orchestration-register-job
                #:orchestration-register-tools
                #:orchestration-register-workflow
                #:orchestration-reload-skill-catalog
                #:orchestration-run-due-jobs
                #:orchestration-runtime
                #:orchestration-runtime-report
                #:orchestration-runtime-skill-catalog
                #:orchestration-runtime-subagent-list
                #:orchestration-runtime-subagent-manager
                #:orchestration-runtime-tool-executor
                #:orchestration-runtime-tool-registry
                #:orchestration-runtime-workflow-agent-factory
                #:orchestration-runtime-workflow-registry
                #:orchestration-session-job-manager
                #:orchestration-session-state-for
                #:orchestration-skill-text
                #:orchestration-tool-definitions
                #:orchestration-tool-id-p
                #:orchestration-tool-ids
                #:orchestration-workflow-result-summary
                #:project-jobs
                #:project-orchestration-state
                #:project-subagents
                #:resume-orchestration-workflow
                #:run-orchestration-workflow
                #:orchestration-runtime-core-plugin
                #:make-orchestration-runtime-core-plugin)
  (:export
   #:+orchestration-runtime-context-key+ #:context-orchestration-runtime
   #:install-orchestration-runtime #:load-workflow-file #:load-workflow-registry
   #:make-orchestration-runtime #:orchestration-cancel-subagent
   #:orchestration-inject-skill-catalog #:orchestration-interrupt-subagent
   #:orchestration-register-job #:orchestration-register-tools
   #:orchestration-register-workflow #:orchestration-reload-skill-catalog
   #:orchestration-run-due-jobs #:orchestration-runtime
   #:orchestration-runtime-report #:orchestration-runtime-skill-catalog
   #:orchestration-runtime-subagent-list
   #:orchestration-runtime-subagent-manager
   #:orchestration-runtime-tool-executor #:orchestration-runtime-tool-registry
   #:orchestration-runtime-workflow-agent-factory
   #:orchestration-runtime-workflow-registry #:orchestration-session-job-manager
   #:orchestration-session-state-for #:orchestration-skill-text
   #:orchestration-tool-definitions #:orchestration-tool-id-p
   #:orchestration-tool-ids #:orchestration-workflow-result-summary
   #:project-jobs #:project-orchestration-state #:project-subagents
   #:resume-orchestration-workflow #:run-orchestration-workflow
   ;; Orchestration runtime core plugin
   #:+orchestration-runtime-service-contract-version+
   #:orchestration-runtime-core-plugin
   #:make-orchestration-runtime-core-plugin)
  (:documentation "Deprecated application-layer compatibility facade re-exporting the orchestration runtime API and core plugin symbols."))
