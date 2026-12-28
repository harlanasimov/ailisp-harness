(defpackage #:ailh-skills
  (:use #:cl)
  (:import-from #:ailh-kernel
                #:harness-error
                #:+ailisp-harness-version+
                #:plugin-id
                #:context
                #:context-resolve-service
                #:context-install-service
                #:plugin
                #:plugin-config-spec
                #:plugin-initialize
                #:plugin-activate
                #:plugin-stop
                #:plugin-unload
                #:plugin-health
                #:make-config-spec
                #:plugin-config-value
                #:plugin-register-resource
                #:plugin-provide-service
                #:current-resource-owner
                #:make-scope-resource
                #:own-resource-in-current-owner
                #:diagnostics-emit
                #:current-plugin-scope
                #:scope
                #:scope-find
                #:scope-effective-entries
                #:scope-copy-view-entries
                #:scope-register
                #:scope-disposed-p
                #:plugin-contribution-validation-error)
  (:import-from #:ailh-definition-registry
                #:+definition-default-version+
                #:definition-descriptor-of
                #:make-definition-descriptor)
  (:import-from #:ailh-tools
                #:make-tool-executor
                #:tool-registry-register)
  (:import-from #:ailh-llm
                #:make-system-message)
  (:import-from #:ailh-agent-runtime
                #:make-instruction-event
                #:instruction-event
                #:instruction-event-source
                #:instruction-event-metadata
                #:session-event-sequence
                #:session-log
                #:session-log-events
                #:session-log-append)
  (:import-from #:ailh-session
                #:session-handle
                #:session-handle-log
                #:session-handle-append-event
                #:session-handle-flush)
  (:import-from #:ailh-ir
                #:make-tool-definition
                #:make-tool-parameter)
  (:documentation "Skill definitions, registries, selection, layered catalogs, lazy loading, and tool binding.")
  (:export
   #:context-skill-catalog #:context-skill-registry #:install-skill-catalog
   #:discover-skill-files #:duplicate-skill #:duplicate-skill-id
   #:inject-skill-catalog #:install-skill-loader #:install-skill-registry #:invalid-skill
   #:invalid-skill-descriptor #:invalid-skill-layer #:invalid-skill-selection #:load-skill-file
   #:load-skill-registry #:make-skill #:make-skill-catalog #:make-skill-layer
   #:make-skill-registry #:render-skill-catalog #:render-skill-prompt
   #:resolve-skill #:select-skill #:select-skills #:skill
   #:skill-catalog #:skill-catalog-find #:skill-catalog-ids #:skill-catalog-layers
   #:skill-catalog-for-scope
   #:skill-catalog-registry #:skill-catalog-reload #:skill-catalog-revision #:skill-catalog-skills
   #:skill-description #:skill-error #:skill-id #:skill-instructions
   #:skill-keywords #:skill-layer #:skill-layer-directory #:skill-layer-name
   #:skill-layer-priority #:skill-load-error #:skill-loader-tool-definition #:skill-metadata
   #:skill-name #:skill-registry #:skill-registry-attach-scope #:skill-registry-find
   #:skill-registry-ids #:skill-registry-missing #:skill-registry-register #:skill-registry-remove
   #:skill-registry-scope #:skill-registry-skills #:unknown-skill #:unknown-skill-id))
