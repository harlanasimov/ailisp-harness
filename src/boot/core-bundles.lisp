(in-package #:ailh-boot)

(defun default-core-plugin-bundles ()
  "Return built-in core plugin bundle definitions."
  (list
   (list :id :core-base
         :description "Base built-in core capability bundles for the runtime."
         :plugin-ids '(:core/prompt-registry
                       :core/workspace-instructions
                       :core/context-budgets
                       :core/context-compaction
                       :core/content-store
                       :provider/content-memory
                       :core/attachment-store
                       :provider/attachment-memory
                       :core/context
                       :core/session
                       :provider/session-memory
                       :core/persistence
                       :provider/persistence-memory
                       :core/security-manager
                       :core/identity
                       :core/execution-usage-ledger
                       :core/execution-service
                       :provider/execution-local-process
                       :provider/execution-terminal
                       :provider/execution-browser
                       :provider/execution-computer
                       :provider/execution-worktree
                       :provider/browser-adapter
                       :provider/computer-use-adapter
                       :core/execution
                       :core/tool-registry
                       :provider/tool-approval-provider
                       :provider/question-provider
                       :core/tool-executor
                       :core/credential-provider
                       :core/model-gateway
                       :core/agent-registry
                       :core/agent-loop
                       :core/run-manager
                       :core/workspace
                       :core/task)
         :default-enabled-p t)
   (list :id :core-context
         :description "Prompt, context governance, content, and attachment core plugins."
         :plugin-ids '(:core/prompt-registry
                       :core/workspace-instructions
                       :core/context-budgets
                       :core/context-compaction
                       :core/content-store
                       :provider/content-memory
                       :core/attachment-store
                       :provider/attachment-memory
                       :core/context)
         :default-enabled-p nil)
   (list :id :core-storage
         :description "Session, persistence, projections, and content/artifact store core plugins."
         :plugin-ids '(:core/content-store
                       :provider/content-memory
                       :core/attachment-store
                       :provider/attachment-memory
                       :core/session
                       :provider/session-memory
                       :core/persistence
                       :provider/persistence-memory)
         :default-enabled-p nil)
   (list :id :core-tools
         :description "Guarded tool registry/executor core plugins and their dependencies."
         :plugin-ids '(:core/security-manager
                       :core/execution-usage-ledger
                       :core/execution-service
                       :provider/execution-local-process
                       :provider/execution-terminal
                       :provider/execution-browser
                       :provider/execution-computer
                       :provider/execution-worktree
                       :core/tool-registry
                       :provider/tool-approval-provider
                       :provider/question-provider
                       :core/tool-executor
                       :core/builtin-tools)
         :default-enabled-p nil)
   (list :id :core-integrations
         :description "Optional MCP and LSP integration core plugins."
         :plugin-ids '(:core/mcp
                       :core/lsp)
         :default-enabled-p nil)
   (list :id :core-execution
         :description "Security, execution core services, and execution backend provider plugins."
         :plugin-ids '(:core/security-manager
                       :core/execution-usage-ledger
                       :core/execution-service
                       :provider/execution-local-process
                       :provider/execution-terminal
                       :provider/execution-browser
                       :provider/execution-computer
                       :provider/execution-worktree
                       :provider/browser-adapter
                       :provider/computer-use-adapter
                       :core/execution)
         :default-enabled-p nil)
   (list :id :core-model
         :description "Model gateway core plugin."
         :plugin-ids '(:core/model-gateway)
         :default-enabled-p nil)
   (list :id :core-observability
         :description "Observability hooks core plugin."
         :plugin-ids '(:core/observability)
         :default-enabled-p nil)
   (list :id :core-skills
         :description "Skills registry core plugin."
         :plugin-ids '(:core/skills)
         :default-enabled-p nil)
   (list :id :core-orchestration
         :description "Skills, workflow, scheduler, subagent manager, and orchestration runtime core plugins with tool pipeline dependencies."
         :plugin-ids '(:core/security-manager
                       :core/execution-usage-ledger
                       :core/execution-service
                       :core/tool-registry
                       :provider/tool-approval-provider
                       :provider/question-provider
                       :core/tool-executor
                       :core/agent-loop
                       :core/skills
                       :core/workflow
                       :core/orchestration-scheduler
                       :core/subagent-manager
                       :core/orchestration)
         :default-enabled-p nil)
   (list :id :core-providers
         :description "Model gateway, credential provider, and built-in LLM provider plugins."
         :plugin-ids '(:core/model-gateway
                       :core/credential-provider
                       :provider/deepseek
                       :provider/openai-compatible
                       :provider/anthropic
                       :provider/gemini)
         :default-enabled-p nil)
   (list :id :core-memory
         :description "Optional RFC-0013 memory and knowledge core plugin."
         :plugin-ids '(:core/memory)
         :default-enabled-p nil)
   (list :id :core-example
         :description "Minimal built-in example core plugin module."
         :plugin-ids '(:core/example)
         :default-enabled-p nil)))

