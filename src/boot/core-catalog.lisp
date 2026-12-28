(in-package #:ailh-boot)
(defun builtin-core-plugin-manifests ()
  "Return fresh built-in core plugin manifest property lists.
These manifests are compiled into the bootstrap host so built-in plugins are
discoverable without user plugin directories. External manifests cannot claim
the :BUILT-IN source type."
  (flet ((manifest (id factory description &key system required-dependencies
                                             provided-services permissions
                                             required-consumed-services
                                             optional-consumed-services
                                             capabilities
                                             runtime-config-bindings
                                             runtime-config-variant)
           (let* ((runtime-config
                   (append (when runtime-config-bindings
                             (list :bindings
                                   (copy-tree runtime-config-bindings)))
                           (when runtime-config-variant
                             (list :variant
                                   (copy-tree runtime-config-variant)))))
                 (consumed
                   (append
                    (mapcar (lambda (entry)
                              (append (copy-tree entry) (list :required t)))
                            required-consumed-services)
                    (mapcar (lambda (entry)
                              (append (copy-tree entry) (list :required nil)))
                            optional-consumed-services)))
                 (resolved-permissions (copy-list permissions))
                 (resolved-capabilities
                   (copy-list (or capabilities resolved-permissions))))
             (append
              (list :id id
                    :system (or system "ailh-services")
                    :factory factory
                    :description description
                    :version "1.0.0"
                    :kernel-compatibility
                    (list :min-version +ailisp-harness-version+)
                    :manifest-version +supported-plugin-manifest-version+
                    :source-type +plugin-source-type-built-in+
                    :dependencies
                    (list :required (copy-list required-dependencies)
                          :optional nil)
                    :lifecycle (copy-list +default-plugin-lifecycle-entry-points+)
                    :provides
                    (list :services (copy-tree provided-services)
                          :events nil)
                    :consumes
                    (list :services consumed :events nil)
                    :configuration nil
                    :capabilities resolved-capabilities
                    :permissions resolved-permissions)
              (when runtime-config
                (list :metadata
                      (list :runtime-config runtime-config)))))))
    (list
     (manifest :core/prompt-registry
               "AILH-CONTEXT:MAKE-PROMPT-REGISTRY-CORE-PLUGIN"
               "Built-in core scope-aware prompt registry plugin."
               :system "ailh-context"
               :provided-services '((:id :prompt-registry :version "1.0")))
     (manifest :core/workspace-instructions
               "AILH-CONTEXT:MAKE-WORKSPACE-INSTRUCTIONS-CORE-PLUGIN"
               "Built-in core workspace instruction loader plugin."
               :system "ailh-context"
               :provided-services
               '((:id :workspace-instructions :version "1.0"))
               :runtime-config-bindings
               '((:config-key :root :source :workspace-root)
                 (:config-key :directory :source :workspace-directory)
                 (:config-key :filenames :source :instruction-filenames)
                 (:config-key :max-file-bytes
                  :source :instruction-max-file-bytes)
                 (:config-key :max-total-bytes
                  :source :instruction-max-total-bytes)))
     (manifest :core/context-budgets
               "AILH-CONTEXT:MAKE-CONTEXT-BUDGETS-CORE-PLUGIN"
               "Built-in core token budget registry plugin."
               :system "ailh-context"
               :provided-services '((:id :context-budgets :version "1.0")))
     (manifest :core/context-compaction
               "AILH-CONTEXT:MAKE-CONTEXT-COMPACTION-CORE-PLUGIN"
               "Built-in core context compaction and spill policy plugin."
               :system "ailh-context"
               :provided-services
               '((:id :context-compaction :version "1.0")
                 (:id :context-spill :version "1.0")))
     (manifest :core/context
               "AILH-CONTEXT-BRIDGE:MAKE-CONTEXT-CORE-PLUGIN"
               "Built-in core context controller plugin."
               :system "ailh-context-bridge"
               :provided-services '((:id :context-controller :version "1.0"))
               :required-consumed-services
               '((:id :context-budgets :contract-version "1.0")
                 (:id :context-compaction :contract-version "1.0")
                 (:id :context-spill :contract-version "1.0")
                 (:id :content-store :contract-version "1.0")))
     (manifest :core/content-store
               "AILH-CONTENT:MAKE-CONTENT-STORE-CORE-PLUGIN"
               "Built-in core content and artifact service capability plugin."
               :system "ailh-content"
               :provided-services '((:id :content-store :version "1.0")
                                    (:id :artifact-service :version "1.0"))
               :required-consumed-services
               '((:id :content-store-backend :contract-version "1.0")))
     (manifest :provider/content-memory
               "AILH-CONTENT:MAKE-CONTENT-MEMORY-BACKEND-PLUGIN"
               "Built-in in-memory content store backend provider plugin."
               :system "ailh-content"
               :provided-services '((:id :content-store-backend :version "1.0"))
               :runtime-config-variant
               '(:source :artifact-directory
                 :plugin-id :provider/content-file))
     (manifest :provider/content-file
               "AILH-CONTENT:MAKE-CONTENT-FILE-BACKEND-PLUGIN"
               "Built-in file-backed content store backend provider plugin."
               :system "ailh-content"
               :provided-services '((:id :content-store-backend :version "1.0"))
               :runtime-config-bindings
               '((:config-key :directory :source :artifact-directory
                  :omit-nil t)))
     (manifest :core/attachment-store
               "AILH-CONTENT:MAKE-ATTACHMENT-STORE-CORE-PLUGIN"
               "Built-in core attachment store capability plugin."
               :system "ailh-content"
               :provided-services '((:id :attachment-store :version "1.0"))
               :required-consumed-services
               '((:id :attachment-store-backend :contract-version "1.0")))
     (manifest :provider/attachment-memory
               "AILH-CONTENT:MAKE-ATTACHMENT-MEMORY-BACKEND-PLUGIN"
               "Built-in in-memory attachment store backend provider plugin."
               :system "ailh-content"
               :provided-services
               '((:id :attachment-store-backend :version "1.0"))
               :runtime-config-bindings
               '((:config-key :max-files :source :attachment-max-files)
                 (:config-key :max-image-bytes
                  :source :attachment-max-image-bytes)
                 (:config-key :max-file-bytes
                  :source :attachment-max-file-bytes)
                 (:config-key :max-total-bytes
                  :source :attachment-max-total-bytes))
               :runtime-config-variant
               '(:source :attachment-directory
                 :plugin-id :provider/attachment-file))
     (manifest :provider/attachment-file
               "AILH-CONTENT:MAKE-ATTACHMENT-FILE-BACKEND-PLUGIN"
               "Built-in file-backed attachment store backend provider plugin."
               :system "ailh-content"
               :provided-services
               '((:id :attachment-store-backend :version "1.0"))
               :runtime-config-bindings
               '((:config-key :directory :source :attachment-directory
                  :omit-nil t)
                 (:config-key :max-files :source :attachment-max-files)
                 (:config-key :max-image-bytes
                  :source :attachment-max-image-bytes)
                 (:config-key :max-file-bytes
                  :source :attachment-max-file-bytes)
                 (:config-key :max-total-bytes
                  :source :attachment-max-total-bytes)))
     (manifest :core/session
               "AILH-SESSION:MAKE-SESSION-CORE-PLUGIN"
               "Built-in core session and projections capability plugin."
               :system "ailh-session"
               :provided-services '((:id :session-persistence :version "1.0")
                                    (:id :session-backend :version "1.0"))
               :permissions '(:session-persistence)
               :required-consumed-services
               '((:id :session-backend-provider :contract-version "1.0")))
     (manifest :provider/session-memory
               "AILH-SESSION:MAKE-SESSION-MEMORY-BACKEND-PLUGIN"
               "Built-in in-memory session backend provider plugin."
               :system "ailh-session"
               :provided-services
               '((:id :session-backend-provider :version "1.0"))
               :permissions '(:session-persistence))
     (manifest :provider/session-file
               "AILH-SESSION:MAKE-SESSION-FILE-BACKEND-PLUGIN"
               "Built-in file-backed session backend provider plugin."
               :system "ailh-session"
               :provided-services
               '((:id :session-backend-provider :version "1.0"))
               :permissions '(:session-persistence))
     (manifest :core/persistence
               "AILH-PERSISTENCE:MAKE-PERSISTENCE-CORE-PLUGIN"
               "Built-in core persistence service capability plugin."
               :system "ailh-persistence"
               :provided-services '((:id :persistence-service :version "1.0"))
               :permissions '(:session-persistence)
               :required-consumed-services
               '((:id :persistence-backend-provider :contract-version "1.0")))
     (manifest :provider/persistence-memory
               "AILH-PERSISTENCE:MAKE-PERSISTENCE-MEMORY-BACKEND-PLUGIN"
               "Built-in in-memory persistence backend provider plugin."
               :system "ailh-persistence"
               :provided-services
               '((:id :persistence-backend-provider :version "1.0"))
               :permissions '(:session-persistence))
     (manifest :provider/persistence-file
               "AILH-PERSISTENCE:MAKE-PERSISTENCE-FILE-BACKEND-PLUGIN"
               "Built-in file-backed persistence backend provider plugin."
               :system "ailh-persistence"
               :provided-services
               '((:id :persistence-backend-provider :version "1.0"))
               :permissions '(:session-persistence))
     (manifest :provider/persistence-postgres "AILH-PERSISTENCE-POSTGRES:MAKE-PERSISTENCE-POSTGRES-BACKEND-PLUGIN"
               "Built-in PostgreSQL persistence backend provider plugin (initial relational provider)." :system "ailh-persistence-postgres" :provided-services '((:id :persistence-backend-provider :version "1.0")) :permissions '(:session-persistence))
     (manifest :provider/persistence-sqlite "AILH-PERSISTENCE-SQLITE:MAKE-PERSISTENCE-SQLITE-BACKEND-PLUGIN"
               "Built-in SQLite persistence backend provider plugin (optional relational adapter)." :system "ailh-persistence-sqlite" :provided-services '((:id :persistence-backend-provider :version "1.0")) :permissions '(:session-persistence))
     (manifest :core/security-manager
               "AILH-SECURITY:MAKE-SECURITY-CORE-PLUGIN"
               "Built-in protected core security policy, approval, capability, audit, and pipeline plugin."
               :system "ailh-security"
               :runtime-config-bindings
               '((:config-key :approval-policy :source :approval-policy))
               :provided-services
               '((:id :security-manager :version "1.0")
                 (:id :security-policy :version "1.0")
                 (:id :capability-service :version "1.0")
                 (:id :approval-service :version "1.0")
                 (:id :audit-service :version "1.0")
                 (:id :security-pipeline :version "1.0"))
               :permissions '(:security :policy :approval))
     (manifest :core/execution-usage-ledger
               "AILH-EXECUTION-CORE:MAKE-EXECUTION-USAGE-LEDGER-CORE-PLUGIN"
               "Built-in protected core execution usage-ledger plugin."
               :system "ailh-execution-core"
               :provided-services
               '((:id :execution-usage-ledger :version "1.0"))
               :permissions '(:execution))
     (manifest :core/execution-service
               "AILH-EXECUTION-CORE:MAKE-EXECUTION-SERVICE-CORE-PLUGIN"
               "Built-in protected core execution service plugin."
               :system "ailh-execution-core"
               :runtime-config-bindings
               '((:config-key :approval-policy :source :approval-policy))
               :provided-services '((:id :execution-service :version "1.0"))
               :permissions '(:execution)
               :required-consumed-services
               '((:id :security-manager :contract-version "1.0")
                 (:id :security-pipeline :contract-version "1.0")
                 (:id :execution-usage-ledger :contract-version "1.0")))
     (manifest :core/execution
               "AILH-EXECUTION-ADAPTERS:MAKE-EXECUTION-CORE-PLUGIN"
               "Built-in protected advanced execution core plugin."
               :system "ailh-execution-adapters"
               :required-dependencies '(:core/security-manager :core/execution-service)
               :runtime-config-bindings
               '((:config-key :workspace-root :source :workspace-root)
                 (:config-key :workspace-directory :source :workspace-directory)
                 (:config-key :terminal-config :source :terminal-config)
                 (:config-key :run-code-config :source :run-code-config)
                 (:config-key :worktree-config :source :worktree-config))
               :provided-services '((:id :execution :version "1.0"))
               :permissions '(:execution)
               :required-consumed-services
               '((:id :execution-service :contract-version "1.0")
                 (:id :security-manager :contract-version "1.0"))
               :optional-consumed-services
               '((:id :browser-adapter :contract-version "1.0")
                 (:id :computer-use-adapter :contract-version "1.0")))
     (manifest :provider/execution-local-process
               "AILH-EXECUTION-ADAPTERS:MAKE-EXECUTION-LOCAL-PROCESS-BACKEND-PLUGIN"
               "Built-in protected local-process execution backend provider plugin."
               :system "ailh-execution-adapters"
               :provided-services
               '((:id :execution-backend-local-process :version "1.0"))
               :permissions '(:execution)
               :required-consumed-services
               '((:id :execution-service :contract-version "1.0")))
     (manifest :provider/execution-terminal
               "AILH-EXECUTION-ADAPTERS:MAKE-EXECUTION-TERMINAL-BACKEND-PLUGIN"
               "Built-in protected terminal execution backend provider plugin."
               :system "ailh-execution-adapters"
               :provided-services
               '((:id :execution-backend-terminal :version "1.0"))
               :permissions '(:execution)
               :required-consumed-services
               '((:id :execution-service :contract-version "1.0")))
     (manifest :provider/execution-browser
               "AILH-EXECUTION-ADAPTERS:MAKE-EXECUTION-BROWSER-BACKEND-PLUGIN"
               "Built-in protected browser execution backend provider plugin."
               :system "ailh-execution-adapters"
               :provided-services
               '((:id :execution-backend-browser :version "1.0"))
               :permissions '(:execution)
               :required-consumed-services
               '((:id :execution-service :contract-version "1.0")))
     (manifest :provider/execution-computer
               "AILH-EXECUTION-ADAPTERS:MAKE-EXECUTION-COMPUTER-BACKEND-PLUGIN"
               "Built-in protected computer-use execution backend provider plugin."
               :system "ailh-execution-adapters"
               :provided-services
               '((:id :execution-backend-computer :version "1.0"))
               :permissions '(:execution)
               :required-consumed-services
               '((:id :execution-service :contract-version "1.0")))
     (manifest :provider/execution-worktree
               "AILH-EXECUTION-ADAPTERS:MAKE-EXECUTION-WORKTREE-BACKEND-PLUGIN"
               "Built-in protected worktree execution backend provider plugin."
               :system "ailh-execution-adapters"
               :provided-services
               '((:id :execution-backend-worktree :version "1.0"))
               :permissions '(:execution)
               :required-consumed-services
               '((:id :execution-service :contract-version "1.0")))
     (manifest :provider/browser-adapter
               "AILH-EXECUTION-ADAPTERS:MAKE-BROWSER-ADAPTER-PROVIDER-PLUGIN"
               "Built-in protected optional browser adapter provider plugin."
               :system "ailh-execution-adapters"
               :provided-services '((:id :browser-adapter :version "1.0"))
               :permissions '(:execution))
     (manifest :provider/computer-use-adapter
               "AILH-EXECUTION-ADAPTERS:MAKE-COMPUTER-USE-ADAPTER-PROVIDER-PLUGIN"
               "Built-in protected optional computer-use adapter provider plugin."
               :system "ailh-execution-adapters"
               :provided-services '((:id :computer-use-adapter :version "1.0"))
               :permissions '(:execution))
     (manifest :core/tool-registry
               "AILH-TOOLS:MAKE-TOOL-REGISTRY-CORE-PLUGIN"
               "Built-in core scope-aware tool registry plugin."
               :system "ailh-tools"
               :provided-services '((:id :tool-registry :version "1.0")))
     (manifest :provider/tool-approval-provider
               "AILH-TOOLS:MAKE-TOOL-APPROVAL-PROVIDER-PLUGIN"
               "Built-in fail-closed optional tool approval provider plugin."
               :system "ailh-tools"
               :provided-services '((:id :tool-approval-provider :version "1.0")))
     (manifest :provider/question-provider
               "AILH-TOOLS:MAKE-QUESTION-PROVIDER-PLUGIN"
               "Built-in fail-closed optional question provider plugin."
               :system "ailh-tools"
               :provided-services '((:id :question-provider :version "1.0")))
     (manifest :core/tool-executor
               "AILH-TOOLS:MAKE-TOOL-EXECUTOR-CORE-PLUGIN"
               "Built-in core guarded tool execution pipeline plugin."
               :system "ailh-tools"
               :required-dependencies '(:core/tool-registry :core/security-manager
                             :core/execution-service)
               :runtime-config-bindings
               '((:config-key :approval-policy :source :approval-policy)
                 (:config-key :sandbox-mode :source :sandbox-mode)
                 (:config-key :workspace-root :source :workspace-root)
                 (:config-key :additional-roots :source :additional-roots)
                 (:config-key :allow-network-p :source :allow-network-p))
               :required-consumed-services
               '((:id :tool-registry :contract-version "1.0")
                 (:id :security-manager :contract-version "1.0")
                 (:id :security-pipeline :contract-version "1.0")
                 (:id :execution-service :contract-version "1.0"))
               :optional-consumed-services
               '((:id :tool-approval-provider :contract-version "1.0")
                 (:id :question-provider :contract-version "1.0"))
               :provided-services '((:id :tool-executor :version "1.0")))
     (manifest :core/builtin-tools
               "AILH-BUILTINS:MAKE-BUILTIN-TOOLS-CORE-PLUGIN"
               "Built-in core first-party tool bundle plugin."
               :system "ailh-builtins"
               :runtime-config-bindings
               '((:config-key :workspace-root :source :workspace-root)
                 (:config-key :workspace-directory :source :workspace-directory)
                 (:config-key :additional-roots :source :additional-roots))
               :required-consumed-services
               '((:id :tool-registry :contract-version "1.0")
                 (:id :tool-executor :contract-version "1.0")
                 (:id :content-store :contract-version "1.0")
                 (:id :attachment-store :contract-version "1.0"))
               :provided-services '((:id :builtin-tools :version "1.0")))
     (manifest :core/mcp
               "AILH-INTEGRATIONS:MAKE-MCP-CORE-PLUGIN"
               "Built-in MCP integration plugin."
               :system "ailh-integrations"
               :runtime-config-bindings
               '((:config-key :sampling-handler
                  :source :mcp-sampling-handler :omit-nil t))
               :required-consumed-services
               '((:id :tool-registry :contract-version "1.0")
                 (:id :tool-executor :contract-version "1.0"))
               :provided-services '((:id :mcp-manager :version "1.0")))
     (manifest :core/lsp
               "AILH-INTEGRATIONS:MAKE-LSP-CORE-PLUGIN"
               "Built-in LSP integration plugin."
               :system "ailh-integrations"
               :required-consumed-services
               '((:id :tool-registry :contract-version "1.0")
                 (:id :tool-executor :contract-version "1.0"))
               :provided-services '((:id :lsp-manager :version "1.0")))
     (manifest :core/model-gateway
               "AILH-LLM:MAKE-MODEL-GATEWAY-CORE-PLUGIN"
               "Built-in core model gateway and provider registry plugin."
               :system "ailh-llm"
               :runtime-config-bindings
               '((:config-key :name :constant "runtime-model-gateway")
                 (:config-key :request-validation :constant nil)
                 (:config-key :budget-middleware :constant nil)
                 (:config-key :telemetry-middleware :constant nil))
               :provided-services '((:id :model-gateway :version "1.0")
                                    (:id :provider-registry :version "1.0"))
               :permissions '(:policy))
     (manifest :core/agent-registry
               "AILH-AGENT-RUNTIME:MAKE-AGENT-REGISTRY-CORE-PLUGIN"
               "Built-in core agent definition registry plugin."
               :system "ailh-agent-runtime"
               :provided-services '((:id :agent-registry :version "1.0")))
     (manifest :core/agent-loop
               "AILH-AGENT-RUNTIME:MAKE-AGENT-LOOP-CORE-PLUGIN"
               "Built-in core agent loop service plugin."
               :system "ailh-agent-runtime"
               :provided-services '((:id :agent-loop :version "1.0")))
     (manifest :core/run-manager
               "AILH-AGENT-RUNTIME:MAKE-RUN-MANAGER-CORE-PLUGIN"
               "Built-in core RFC-0007 Run Manager lifecycle plugin."
               :system "ailh-agent-runtime"
               :required-dependencies '(:core/agent-registry :core/agent-loop)
               :runtime-config-bindings '((:config-key :runtime-id :source :runtime-id))
               :required-consumed-services '((:id :agent-registry :contract-version "1.0") (:id :agent-loop :contract-version "1.0"))
               :optional-consumed-services '((:id :persistence-service :contract-version "1.0"))
               :provided-services '((:id :run-manager :version "1.0")))
     (manifest :core/workspace "AILH-WORKSPACE:MAKE-WORKSPACE-CORE-PLUGIN" "Built-in RFC-0010 Workspace domain plugin." :system "ailh-workspace" :provided-services '((:id :workspace-service :version "1.0")))
     (manifest :core/task "AILH-TASK:MAKE-TASK-CORE-PLUGIN" "Built-in RFC-0010 Task domain plugin." :system "ailh-task" :provided-services '((:id :task-service :version "1.0")))
     (manifest :core/observability "AILH-OBSERVABILITY:MAKE-OBSERVABILITY-CORE-PLUGIN"
               "Built-in observability hooks core plugin." :system "ailh-observability" :provided-services '((:id :observability-hooks :version "1.0")))
     (manifest :core/skills
               "AILH-SKILLS::MAKE-SKILLS-CORE-PLUGIN"
               "Built-in skills registry core plugin."
               :system "ailh-skills"
               :runtime-config-bindings
               '((:config-key :layers :source :skill-layers))
               :provided-services '((:id :skill-registry :version "1.0")
                                       (:id :skill-catalog :version "1.0")))
     (manifest :core/workflow
               "AILH-WORKFLOW:MAKE-WORKFLOW-REGISTRY-CORE-PLUGIN"
               "Built-in core workflow registry plugin."
               :system "ailh-workflow"
               :runtime-config-bindings
               '((:config-key :workflow-directories
                  :source :workflow-directories))
               :provided-services '((:id :workflow-registry :version "1.0")))
     (manifest :core/orchestration-scheduler
               "AILH-ORCHESTRATION:MAKE-ORCHESTRATION-SCHEDULER-CORE-PLUGIN"
               "Built-in core orchestration scheduler plugin."
               :system "ailh-orchestration"
               :provided-services
               '((:id :orchestration-scheduler :version "1.0")))
     (manifest :core/subagent-manager
               "AILH-ORCHESTRATION:MAKE-SUBAGENT-MANAGER-CORE-PLUGIN"
               "Built-in core subagent manager plugin."
               :system "ailh-orchestration"
               :required-dependencies '(:core/agent-loop)
               :runtime-config-bindings
               '((:config-key :max-active-subagents
                  :source :subagent-max-active)
                 (:config-key :max-depth :source :subagent-max-depth)
                 (:config-key :session-directory
                  :source :subagent-session-directory))
               :provided-services '((:id :subagent-manager :version "1.0"))
               :permissions '(:session-persistence)
               :required-consumed-services
               '((:id :agent-loop :contract-version "1.0"))
               :optional-consumed-services
               '((:id :session-persistence :contract-version "1.0")))
     (manifest :core/orchestration
               "AILH-ORCHESTRATION-RUNTIME:MAKE-ORCHESTRATION-RUNTIME-CORE-PLUGIN"
               "Built-in core orchestration runtime and product tools plugin."
               :system "ailh-orchestration-runtime"
               :required-dependencies '(:core/tool-registry :core/tool-executor
                             :core/skills :core/workflow
                             :core/subagent-manager)
               :required-consumed-services
               '((:id :tool-registry :contract-version "1.0")
                 (:id :tool-executor :contract-version "1.0")
                 (:id :skill-registry :contract-version "1.0")
                 (:id :skill-catalog :contract-version "1.0")
                 (:id :workflow-registry :contract-version "1.0")
                 (:id :subagent-manager :contract-version "1.0"))
               :optional-consumed-services
               '((:id :session-persistence :contract-version "1.0"))
               :provided-services
               '((:id :orchestration-runtime :version "1.0")))
     (manifest :core/credential-provider
               "AILH-LLM-PROVIDERS:MAKE-CREDENTIAL-PROVIDER-CORE-PLUGIN"
               "Built-in core environment credential provider plugin."
               :system "ailh-llm-providers"
               :provided-services
               '((:id :credential-provider :version "1.0")))
     (manifest :provider/deepseek
               "AILH-LLM-PROVIDERS:MAKE-DEEPSEEK-PROVIDER-PLUGIN"
               "Built-in DeepSeek provider plugin."
               :system "ailh-llm-providers"
               :required-dependencies '(:core/model-gateway)
               :required-consumed-services
               '((:id :provider-registry :contract-version "1.0"))
               :optional-consumed-services
               '((:id :credential-provider :contract-version "1.0")))
     (manifest :provider/openai-compatible
               "AILH-LLM-PROVIDERS:MAKE-OPENAI-COMPATIBLE-PROVIDER-PLUGIN"
               "Built-in OpenAI-compatible provider plugin."
               :system "ailh-llm-providers"
               :required-dependencies '(:core/model-gateway)
               :required-consumed-services
               '((:id :provider-registry :contract-version "1.0"))
               :optional-consumed-services
               '((:id :credential-provider :contract-version "1.0")))
     (manifest :provider/anthropic
               "AILH-LLM-PROVIDERS:MAKE-ANTHROPIC-PROVIDER-PLUGIN"
               "Built-in Anthropic provider plugin."
               :system "ailh-llm-providers"
               :required-dependencies '(:core/model-gateway)
               :required-consumed-services '((:id :provider-registry :contract-version "1.0"))
               :optional-consumed-services '((:id :credential-provider :contract-version "1.0")))
     (manifest :provider/gemini
               "AILH-LLM-PROVIDERS:MAKE-GEMINI-PROVIDER-PLUGIN"
               "Built-in Gemini provider plugin."
               :system "ailh-llm-providers"
               :required-dependencies '(:core/model-gateway)
               :required-consumed-services '((:id :provider-registry :contract-version "1.0"))
               :optional-consumed-services '((:id :credential-provider :contract-version "1.0")))
     (manifest :core/example "AILH-EXAMPLE:MAKE-EXAMPLE-CORE-PLUGIN" "Built-in minimal example core plugin module following the core plugin template." :system "ailh-example" :provided-services '((:id :example/service :version "1.0"))))))
(defun %builtin-descriptor-from-manifest (manifest)
  (unless (and (listp manifest) (evenp (length manifest)) manifest)
    (error 'invalid-core-plugin-catalog
           :reason (format nil "Built-in core plugin manifest must be a non-empty property list, got ~S."
                           manifest)))
  (let ((allowed '(:id :system :factory :description :version
                   :kernel-compatibility :manifest-version :dependencies
                   :lifecycle :provides :consumes :configuration
                   :capabilities :permissions :source-type :metadata))
        (seen '()))
    (loop for (key nil) on manifest by #'cddr
          do (unless (member key allowed :test #'eq)
               (error 'invalid-core-plugin-catalog
                      :plugin-id (getf manifest :id)
                      :reason (format nil "Unknown built-in core plugin manifest key ~S." key)))
             (when (member key seen :test #'eq)
               (error 'invalid-core-plugin-catalog
                      :plugin-id (getf manifest :id)
                      :reason (format nil "Duplicate built-in core plugin manifest key ~S." key)))
             (push key seen)))
  (let ((source-type (getf manifest :source-type
                           +plugin-source-type-built-in+)))
    (unless (eq source-type +plugin-source-type-built-in+)
      (error 'invalid-core-plugin-catalog
             :plugin-id (getf manifest :id)
             :reason (format nil "Built-in core plugin manifest must declare source type ~S, got ~S."
                             +plugin-source-type-built-in+ source-type)))
    (handler-case
        (make-plugin-descriptor
         :id (getf manifest :id)
         :system (getf manifest :system)
         :factory (getf manifest :factory)
         :description (getf manifest :description)
         :source nil
         :source-type source-type
         :version (getf manifest :version +ailisp-harness-version+)
         :kernel-compatibility (getf manifest :kernel-compatibility)
         :manifest-version (getf manifest :manifest-version
                                 +supported-plugin-manifest-version+)
         :dependencies (getf manifest :dependencies)
         :lifecycle (getf manifest :lifecycle)
         :provides (getf manifest :provides)
         :consumes (getf manifest :consumes)
         :configuration (getf manifest :configuration)
         :capabilities (getf manifest :capabilities)
         :permissions (getf manifest :permissions)
         :metadata (getf manifest :metadata))
      (invalid-plugin-descriptor (condition)
        (error 'invalid-core-plugin-catalog
               :plugin-id (getf manifest :id)
               :reason (format nil "Invalid built-in core plugin manifest: ~A"
                               condition))))))
(defun builtin-core-plugin-descriptors ()
  "Return fresh built-in core plugin descriptors."
  (mapcar #'%builtin-descriptor-from-manifest
          (builtin-core-plugin-manifests)))
(defclass core-plugin-catalog ()
  ((descriptors :initarg :descriptors :initform '()
                :reader %core-plugin-catalog-descriptors)
   (bundles :initarg :bundles :initform '()
            :reader %core-plugin-catalog-bundles))
  (:documentation "Catalog of built-in core plugin descriptors and core bundles.

Descriptors in this catalog have source type :BUILT-IN and are distinct from
external plugin manifests discovered from user plugin directories."))

(defun %normalize-core-plugin-id (value)
  (cond
    ((and value (symbolp value)) value)
    ((and (stringp value) (plusp (length value)))
     (intern (string-upcase (substitute #\- #\_ value)) :keyword))
    (t value)))

(defun %normalize-core-bundle-id (value)
  (cond
    ((keywordp value) value)
    ((and value (symbolp value))
     (intern (string-upcase (substitute #\- #\_ (symbol-name value))) :keyword))
    ((and (stringp value) (plusp (length value)))
     (intern (string-upcase (substitute #\- #\_ value)) :keyword))
    (t value)))

(defun %validate-core-descriptor (descriptor)
  (unless (typep descriptor 'plugin-descriptor)
    (error 'invalid-core-plugin-catalog
           :reason (format nil "Core plugin catalog descriptor must be a PLUGIN-DESCRIPTOR, got ~S."
                           descriptor)))
  (unless (eq (plugin-descriptor-source-type descriptor)
              +plugin-source-type-built-in+)
    (error 'invalid-core-plugin-catalog
           :plugin-id (plugin-descriptor-id descriptor)
           :reason (format nil "Core plugin catalog descriptor ~S must have source type ~S, got ~S."
                           (plugin-descriptor-id descriptor)
                           +plugin-source-type-built-in+
                           (plugin-descriptor-source-type descriptor))))
  descriptor)

(defun %normalize-core-plugin-bundle (bundle descriptor-ids)
  (unless (and (listp bundle) (evenp (length bundle)) bundle)
    (error 'invalid-core-plugin-catalog
           :reason (format nil "Core plugin bundle must be a non-empty property list, got ~S."
                           bundle)))
  (let ((allowed '(:id :description :plugin-ids :default-enabled-p))
        (seen '()))
    (loop for (key nil) on bundle by #'cddr
          do (unless (member key allowed :test #'eq)
               (error 'invalid-core-plugin-catalog
                      :bundle-id (getf bundle :id)
                      :reason (format nil "Unknown core plugin bundle key ~S." key)))
             (when (member key seen :test #'eq)
               (error 'invalid-core-plugin-catalog
                      :bundle-id (getf bundle :id)
                      :reason (format nil "Duplicate core plugin bundle key ~S." key)))
             (push key seen)))
  (let* ((id (%normalize-core-bundle-id (getf bundle :id)))
         (description (getf bundle :description))
         (plugin-ids (getf bundle :plugin-ids))
         (default-enabled-p (getf bundle :default-enabled-p)))
    (unless (and id (symbolp id))
      (error 'invalid-core-plugin-catalog
             :bundle-id (getf bundle :id)
             :reason "Core plugin bundle :ID must be a non-nil symbol."))
    (unless (or (null description) (stringp description))
      (error 'invalid-core-plugin-catalog
             :bundle-id id
             :reason "Core plugin bundle :DESCRIPTION must be NIL or a string."))
    (unless (and (listp plugin-ids) plugin-ids)
      (error 'invalid-core-plugin-catalog
             :bundle-id id
             :reason "Core plugin bundle :PLUGIN-IDS must be a non-empty list."))
    (unless (member default-enabled-p '(t nil) :test #'eq)
      (error 'invalid-core-plugin-catalog
             :bundle-id id
             :reason "Core plugin bundle :DEFAULT-ENABLED-P must be T or NIL."))
    (let ((normalized-ids '())
          (seen-ids '()))
      (dolist (raw-id plugin-ids)
        (let ((plugin-id (%normalize-core-plugin-id raw-id)))
          (unless (and plugin-id (symbolp plugin-id))
            (error 'invalid-core-plugin-catalog
                   :bundle-id id
                   :reason (format nil "Core plugin bundle plugin id must be a non-nil symbol, got ~S."
                                   raw-id)))
          (unless (gethash plugin-id descriptor-ids)
            (error 'invalid-core-plugin-catalog
                   :plugin-id plugin-id
                   :bundle-id id
                   :reason (format nil "Core plugin bundle ~S references unknown built-in plugin ~S."
                                   id plugin-id)))
          (when (member plugin-id seen-ids :test #'eq)
            (error 'invalid-core-plugin-catalog
                   :plugin-id plugin-id
                   :bundle-id id
                   :reason (format nil "Core plugin bundle ~S contains duplicate plugin ~S."
                                   id plugin-id)))
          (push plugin-id seen-ids)
          (setf normalized-ids (append normalized-ids (list plugin-id)))))
      (list :id id
            :description description
            :plugin-ids normalized-ids
            :default-enabled-p (not (null default-enabled-p))))))

(defun make-core-plugin-catalog (&key descriptors bundles)
  "Create and return a validated built-in CORE-PLUGIN-CATALOG.

DESCRIPTORS must all have source type :BUILT-IN and unique ids. BUNDLES are
validated property lists referencing descriptor ids."
  (unless (listp descriptors)
    (error 'invalid-core-plugin-catalog
           :reason "Core plugin catalog descriptors must be a list."))
  (unless (listp bundles)
    (error 'invalid-core-plugin-catalog
           :reason "Core plugin catalog bundles must be a list."))
  (let ((seen-descriptors (make-hash-table :test #'eq))
        (normalized-descriptors '())
        (seen-bundles (make-hash-table :test #'eq))
        (normalized-bundles '()))
    (dolist (descriptor descriptors)
      (%validate-core-descriptor descriptor)
      (let ((id (plugin-descriptor-id descriptor)))
        (when (nth-value 1 (gethash id seen-descriptors))
          (error 'invalid-core-plugin-catalog
                 :plugin-id id
                 :reason (format nil "Duplicate built-in core plugin id ~S in catalog." id)))
        (setf (gethash id seen-descriptors) descriptor)
        (setf normalized-descriptors
              (append normalized-descriptors (list descriptor)))))
    (dolist (bundle bundles)
      (let* ((normalized (%normalize-core-plugin-bundle bundle seen-descriptors))
             (id (getf normalized :id)))
        (when (nth-value 1 (gethash id seen-bundles))
          (error 'invalid-core-plugin-catalog
                 :bundle-id id
                 :reason (format nil "Duplicate built-in core plugin bundle ~S." id)))
        (setf (gethash id seen-bundles) normalized)
        (setf normalized-bundles
              (append normalized-bundles (list normalized)))))
    (make-instance 'core-plugin-catalog
                   :descriptors normalized-descriptors
                   :bundles normalized-bundles)))

(defun default-core-plugin-catalog ()
  "Return a fresh catalog of built-in core plugins and bundles."
  (make-core-plugin-catalog
   :descriptors (builtin-core-plugin-descriptors)
   :bundles (default-core-plugin-bundles)))

(defun core-plugin-catalog-descriptors (catalog)
  "Return CATALOG's built-in descriptors in registration order."
  (check-type catalog core-plugin-catalog)
  (copy-list (%core-plugin-catalog-descriptors catalog)))

(defun core-plugin-catalog-find-descriptor (catalog plugin-id)
  "Return CATALOG's built-in descriptor for PLUGIN-ID, or NIL."
  (check-type catalog core-plugin-catalog)
  (let ((id (%normalize-core-plugin-id plugin-id)))
    (find id (%core-plugin-catalog-descriptors catalog)
          :key #'plugin-descriptor-id :test #'eq)))

(defun core-plugin-catalog-plugin-ids (catalog)
  "Return CATALOG's built-in plugin ids in registration order."
  (mapcar #'plugin-descriptor-id (core-plugin-catalog-descriptors catalog)))

(defun core-plugin-catalog-bundles (catalog)
  "Return a detached copy of CATALOG's core bundle definitions."
  (check-type catalog core-plugin-catalog)
  (copy-tree (%core-plugin-catalog-bundles catalog)))

(defun core-plugin-catalog-bundle-ids (catalog)
  "Return CATALOG's core bundle ids in declaration order."
  (mapcar (lambda (bundle) (getf bundle :id))
          (core-plugin-catalog-bundles catalog)))

(defun core-plugin-catalog-default-bundle-ids (catalog)
  "Return CATALOG's default-enabled core bundle ids in declaration order."
  (loop for bundle in (core-plugin-catalog-bundles catalog)
        when (getf bundle :default-enabled-p)
          collect (getf bundle :id)))

(defun core-plugin-catalog-bundle (catalog bundle-id)
  "Return CATALOG's core bundle definition for BUNDLE-ID, or NIL."
  (check-type catalog core-plugin-catalog)
  (let ((id (%normalize-core-bundle-id bundle-id)))
    (find id (%core-plugin-catalog-bundles catalog)
          :key (lambda (bundle) (getf bundle :id)) :test #'eq)))

(defun core-plugin-descriptor-bundle-ids (catalog plugin-id)
  "Return the core bundle ids in CATALOG that include PLUGIN-ID."
  (check-type catalog core-plugin-catalog)
  (let ((id (%normalize-core-plugin-id plugin-id)))
    (loop for bundle in (%core-plugin-catalog-bundles catalog)
          when (member id (getf bundle :plugin-ids) :test #'eq)
            collect (getf bundle :id))))

(defun %core-bundle-issue (kind message &key plugin-id bundle-id dependency)
  (append (list :issue kind :message message)
          (when plugin-id (list :plugin-id plugin-id))
          (when bundle-id (list :bundle-id bundle-id))
          (when dependency (list :dependency dependency))))

(defun core-plugin-bundle-assembly
    (catalog &key (bundles nil bundles-supplied-p) (disabled-bundles '()))
  "Compute a core bundle selection and dependency-ordered assembly report.

When BUNDLES is omitted, bundles with :DEFAULT-ENABLED-P true are selected.
Returns a property list with :OK, :BUNDLES, :DISABLED-BUNDLES, :PLUGIN-IDS,
:DESCRIPTORS, and :ISSUES."
  (check-type catalog core-plugin-catalog)
  (unless (listp disabled-bundles)
    (error 'core-plugin-bundle-error
           :reason "Disabled core plugin bundles must be a list."))
  (let ((issues '())
        (known-bundles (%core-plugin-catalog-bundles catalog)))
    (flet ((bundle-known-p (id)
             (find id known-bundles
                   :key (lambda (bundle) (getf bundle :id))
                   :test #'eq)))
      (let* ((requested
              (if bundles-supplied-p
                  (progn
                    (unless (listp bundles)
                      (error 'core-plugin-bundle-error
                             :reason "Core plugin bundles must be a list."))
                    (let ((result '()))
                      (dolist (raw bundles)
                        (let ((id (%normalize-core-bundle-id raw)))
                          (cond
                            ((not (bundle-known-p id))
                             (push (%core-bundle-issue
                                    :unknown-bundle
                                    (format nil "Unknown core plugin bundle ~S." raw)
                                    :bundle-id id)
                                   issues))
                            ((not (member id result :test #'eq))
                             (setf result (append result (list id)))))))
                      result))
                  (loop for bundle in known-bundles
                        when (getf bundle :default-enabled-p)
                          collect (getf bundle :id))))
            (disabled (let ((result '()))
                        (dolist (raw disabled-bundles)
                          (let ((id (%normalize-core-bundle-id raw)))
                            (cond
                              ((not (bundle-known-p id))
                               (push (%core-bundle-issue
                                      :unknown-bundle
                                      (format nil "Unknown disabled core plugin bundle ~S." raw)
                                      :bundle-id id)
                                     issues))
                              ((not (member id result :test #'eq))
                               (setf result (append result (list id)))))))
                        result))
            (selected (remove-if (lambda (id) (member id disabled :test #'eq))
                                 requested))
            (selected-plugin-ids '()))
        (dolist (bundle-id selected)
          (let ((bundle (core-plugin-catalog-bundle catalog bundle-id)))
            (dolist (plugin-id (getf bundle :plugin-ids))
              (unless (core-plugin-catalog-find-descriptor catalog plugin-id)
                (push (%core-bundle-issue
                       :unknown-plugin
                       (format nil "Core plugin bundle ~S references missing built-in plugin ~S."
                               bundle-id plugin-id)
                       :plugin-id plugin-id :bundle-id bundle-id)
                      issues))
              (unless (member plugin-id selected-plugin-ids :test #'eq)
                (setf selected-plugin-ids
                      (append selected-plugin-ids (list plugin-id)))))))
        (let ((selected-set (make-hash-table :test #'eq))
              (state (make-hash-table :test #'eq))
              (ordered '())
              (visiting '()))
          (dolist (id selected-plugin-ids)
            (setf (gethash id selected-set) t))
          (dolist (id selected-plugin-ids)
            (let ((descriptor (core-plugin-catalog-find-descriptor catalog id)))
              (when descriptor
                (dolist (dependency (plugin-descriptor-required-dependencies descriptor))
                  (cond
                    ((not (core-plugin-catalog-find-descriptor catalog dependency))
                     (push (%core-bundle-issue
                            :missing-dependency
                            (format nil "Built-in core plugin ~S depends on unknown plugin ~S."
                                    id dependency)
                            :plugin-id id :dependency dependency)
                           issues))
                    ((not (gethash dependency selected-set))
                     (push (%core-bundle-issue
                            :missing-dependency
                            (format nil "Built-in core plugin ~S requires dependency ~S which is not included in the selected bundles."
                                    id dependency)
                            :plugin-id id :dependency dependency)
                           issues)))))))
          (labels ((visit (id)
                     (case (gethash id state)
                       (:done nil)
                       (:visiting
                        (let* ((position (position id visiting :test #'eq))
                               (cycle (append (subseq visiting position) (list id))))
                          (push (%core-bundle-issue
                                 :dependency-cycle
                                 (format nil "Built-in core plugin dependency cycle: ~{~A~^ -> ~}."
                                         cycle)
                                 :plugin-id id)
                                issues)))
                       (t
                        (setf (gethash id state) :visiting)
                        (setf visiting (append visiting (list id)))
                        (let ((descriptor (core-plugin-catalog-find-descriptor catalog id)))
                          (when descriptor
                            (dolist (dependency (plugin-descriptor-required-dependencies descriptor))
                              (when (gethash dependency selected-set)
                                (visit dependency)))))
                        (setf visiting (butlast visiting))
                        (setf (gethash id state) :done)
                        (unless (member id ordered :test #'eq)
                          (setf ordered (append ordered (list id))))))))
            (dolist (id selected-plugin-ids)
              (visit id)))
          (let ((descriptors
                  (mapcar (lambda (id)
                            (core-plugin-catalog-find-descriptor catalog id))
                          ordered)))
            (list :ok (null issues)
                  :bundles selected
                  :disabled-bundles disabled
                  :plugin-ids ordered
                  :descriptors descriptors
                  :issues (nreverse issues))))))))

(defun assemble-core-plugin-bundles
    (catalog &key (bundles nil bundles-supplied-p) (disabled-bundles '()))
  "Assemble and return dependency-ordered descriptors for CATALOG's bundles.

Signals CORE-PLUGIN-BUNDLE-ERROR when the bundle selection has unknown
bundles, missing plugins/dependencies, or dependency cycles."
  (let* ((assembly (apply #'core-plugin-bundle-assembly
                          catalog
                          :disabled-bundles disabled-bundles
                          (when bundles-supplied-p
                            (list :bundles bundles))))
         (issues (getf assembly :issues)))
    (when issues
      (let ((first-issue (first issues)))
        (error 'core-plugin-bundle-error
               :code :bootstrap/bundle-error
               :issues (copy-tree issues)
               :plugin-id (getf first-issue :plugin-id)
               :bundle-id (getf first-issue :bundle-id)
               :reason (getf first-issue :message))))
    (getf assembly :descriptors)))

(defun core-plugin-catalog-report
    (catalog &key (runtime-version +ailisp-harness-version+)
                   (external-descriptors '())
                   (bundles nil bundles-supplied-p)
                   (disabled-bundles '()))
  "Return a compatibility, duplicate, and bundle diagnostic report for CATALOG.

EXTERNAL-DESCRIPTORS are checked for duplicate ids against the built-in
catalog. BUNDLES/DISABLED-BUNDLES are passed to CORE-PLUGIN-BUNDLE-ASSEMBLY."
  (check-type catalog core-plugin-catalog)
  (unless (listp external-descriptors)
    (error 'invalid-core-plugin-catalog
           :reason "External plugin descriptors must be a list."))
  (let ((issues '())
        (reports '()))
    (dolist (descriptor (core-plugin-catalog-descriptors catalog))
      (let* ((id (plugin-descriptor-id descriptor))
             (compatibility
               (plugin-descriptor-compatibility-report
                descriptor :runtime-version runtime-version)))
        (push (list :id id
                    :source-type (plugin-descriptor-source-type descriptor)
                    :version (plugin-descriptor-version descriptor)
                    :bundles (core-plugin-descriptor-bundle-ids catalog id)
                    :compatibility compatibility)
              reports)
        (dolist (issue (getf compatibility :issues))
          (push (append (copy-tree issue)
                        (list :plugin-id id
                              :source-type (plugin-descriptor-source-type descriptor)))
                issues))))
    (dolist (external external-descriptors)
      (unless (typep external 'plugin-descriptor)
        (error 'invalid-core-plugin-catalog
               :reason (format nil "External descriptor must be a PLUGIN-DESCRIPTOR, got ~S."
                               external)))
      (let ((builtin (core-plugin-catalog-find-descriptor
                      catalog (plugin-descriptor-id external))))
        (when builtin
          (let* ((source (plugin-descriptor-source external))
                 (source-text (and source
                                   (handler-case (namestring source)
                                     (error () (princ-to-string source))))))
            (push (list :issue :duplicate-plugin-id
                        :plugin-id (plugin-descriptor-id builtin)
                        :message (format nil "Plugin ~S conflicts between the built-in core catalog and external source~@[ ~A~]."
                                         (plugin-descriptor-id builtin) source-text)
                        :sources (list :built-in source-text)
                        :source-types
                        (list (plugin-descriptor-source-type builtin)
                              (plugin-descriptor-source-type external)))
                  issues)))))
    (let* ((assembly (apply #'core-plugin-bundle-assembly
                            catalog
                            :disabled-bundles disabled-bundles
                            (when bundles-supplied-p
                              (list :bundles bundles))))
           (all-issues (append (nreverse issues)
                               (copy-tree (getf assembly :issues)))))
      (list :ok (null all-issues)
            :source-type +plugin-source-type-built-in+
            :plugins (nreverse reports)
            :bundles (core-plugin-catalog-bundles catalog)
            :bundle-selection
            (list :bundles (getf assembly :bundles)
                  :disabled-bundles (getf assembly :disabled-bundles)
                  :plugin-ids (getf assembly :plugin-ids))
            :issues all-issues))))
