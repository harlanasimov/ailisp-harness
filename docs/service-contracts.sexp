;;; Canonical All-Plugin service contract inventory.
;;; Read by scripts/all-plugin-boundary-check.lisp and validated by
;;; t/architecture/architecture-tests.lisp. Keep in sync with
;;; docs/service-contract-inventory.md and runtime/core-catalog/protected
;;; contract declarations.

(:schema :ailh-service-contract-inventory-v1
 :schema-version 1
 :common-events (:kernel/service-available
                 :kernel/service-unavailable
                 :kernel/service-rebound)
 :lifecycle-event-types (:registered :initialized :waiting :started
                        :degraded :stopped :failed :unregistered)
 :contracts
 ((:id :prompt-registry
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-context"
   :interface-system "ailh-context"
   :implementation-systems ()
   :provider-plugin :core/prompt-registry
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-application" "ailh-context-bridge"
                      "ailh-integrations" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Scope-aware prompt section registry served by the built-in :core/prompt-registry context plugin; consumers resolve :prompt-registry through the service registry.")
  (:id :workspace-instructions
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-context"
   :interface-system "ailh-context"
   :implementation-systems ()
   :provider-plugin :core/workspace-instructions
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Workspace instruction loader core plugin service; runtime resolves matching configured loaders and uses the configured default when absent.")
  (:id :context-budgets
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-context"
   :interface-system "ailh-context"
   :implementation-systems ()
   :provider-plugin :core/context-budgets
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-context-bridge" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Context token budget registry core plugin service.")
  (:id :context-compaction
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-context"
   :interface-system "ailh-context"
   :implementation-systems ()
   :provider-plugin :core/context-compaction
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-context-bridge" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Compaction policy core plugin service.")
  (:id :context-spill
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-context"
   :interface-system "ailh-context"
   :implementation-systems ()
   :provider-plugin :core/context-compaction
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-context-bridge" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Spill policy core plugin service.")
  (:id :content-store
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-content"
   :interface-system "ailh-content"
   :implementation-systems ()
   :provider-plugin :core/content-store
   :required-services (:content-store-backend)
   :optional-services ()
   :consumer-systems ("ailh-application" "ailh-builtins" "ailh-context"
                      "ailh-context-bridge" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Content/artifact store core plugin service; resolves an active backend provider plugin.")
  (:id :content-store-backend
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-content"
   :interface-system "ailh-content"
   :implementation-systems ()
   :provider-plugin :provider/content-memory
   :provider-plugins (:provider/content-memory :provider/content-file)
   :required-services ()
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Replaceable content/artifact storage backend provider contract; exactly one active provider plugin supplies the concrete store to :core/content-store.")
  (:id :attachment-store
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-content"
   :interface-system "ailh-content"
   :implementation-systems ()
   :provider-plugin :core/attachment-store
   :required-services (:attachment-store-backend)
   :optional-services ()
   :consumer-systems ("ailh-application" "ailh-builtins" "ailh-context"
                      "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Attachment store core plugin service; resolves an active storage backend provider plugin.")
  (:id :attachment-store-backend
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-content"
   :interface-system "ailh-content"
   :implementation-systems ()
   :provider-plugin :provider/attachment-memory
   :provider-plugins (:provider/attachment-memory :provider/attachment-file)
   :required-services ()
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Replaceable attachment storage backend provider contract; exactly one active provider plugin supplies the concrete store to :core/attachment-store.")
  (:id :security-manager
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :security
   :owner-system "ailh-security"
   :interface-system "ailh-security"
   :implementation-systems ()
   :provider-plugin :core/security-manager
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-execution-core" "ailh-orchestration"
                      "ailh-runtime" "ailh-tools" "ailh-workflow")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:security)
   :notes "Protected security core plugin manager contract; also exposes policy, approval, capability, and audit services.")
  (:id :security-policy
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :policy
   :owner-system "ailh-security"
   :interface-system "ailh-security"
   :implementation-systems ()
   :provider-plugin :core/security-manager
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-execution-core" "ailh-orchestration"
                      "ailh-runtime" "ailh-tools" "ailh-workflow")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:policy)
   :notes "Protected security policy engine contract; exposed by the protected security core plugin.")
  (:id :policy-service
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :policy
   :owner-system "ailh-security"
   :interface-system "ailh-security"
   :implementation-systems ()
   :provider-plugin :core/security-manager
   :required-services (:security-policy)
   :optional-services ()
   :consumer-systems ("ailh-execution-core" "ailh-tools")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:policy)
   :notes "Protected policy evaluation service contract backed by the security manager.")
  (:id :policy
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :policy
   :owner-system "ailh-security"
   :interface-system "ailh-security"
   :implementation-systems ()
   :provider-plugin :core/security-manager
   :required-services (:policy-service)
   :optional-services ()
   :consumer-systems ("ailh-execution-core" "ailh-tools")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:policy)
   :notes "Protected policy contract evaluated by the security manager.")
  (:id :approval-service
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :approval
   :owner-system "ailh-security"
   :interface-system "ailh-security"
   :implementation-systems ()
   :provider-plugin :core/security-manager
   :required-services (:security-manager)
   :optional-services ()
   :consumer-systems ("ailh-execution-core" "ailh-tools")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:approval)
   :notes "Protected approval coordination pipeline contract.")
  (:id :approval
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :approval
   :owner-system "ailh-security"
   :interface-system "ailh-security"
   :implementation-systems ()
   :provider-plugin :core/security-manager
   :required-services (:approval-service)
   :optional-services ()
   :consumer-systems ("ailh-execution-core" "ailh-tools")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:approval)
   :notes "Protected approval gate contract backed by the decision pipeline.")
  (:id :capability-service
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :security
   :owner-system "ailh-security"
   :interface-system "ailh-security"
   :implementation-systems ()
   :provider-plugin :core/security-manager
   :required-services (:security-manager)
   :optional-services ()
   :consumer-systems ("ailh-execution-core" "ailh-runtime" "ailh-tools")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:security)
   :notes "Protected capability issuance, delegation, validation, and revocation service backed by the security manager.")
  (:id :capability-token
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :security
   :owner-system "ailh-security"
   :interface-system "ailh-security"
   :implementation-systems ()
   :provider-plugin :core/security-manager
   :required-services (:capability-service)
   :optional-services ()
   :consumer-systems ("ailh-execution-core" "ailh-runtime" "ailh-tools")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:security)
   :notes "Protected capability-token validation contract backed by the security manager.")
  (:id :audit-service
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :security
   :owner-system "ailh-security"
   :interface-system "ailh-security"
   :implementation-systems ()
   :provider-plugin :core/security-manager
   :required-services (:security-manager)
   :optional-services ()
   :consumer-systems ("ailh-execution-core" "ailh-runtime" "ailh-tools")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:security)
   :notes "Protected correlated security audit service and bounded sink contract.")
  (:id :security-audit
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :security
   :owner-system "ailh-security"
   :interface-system "ailh-security"
   :implementation-systems ()
   :provider-plugin :core/security-manager
   :required-services (:audit-service)
   :optional-services ()
   :consumer-systems ("ailh-execution-core" "ailh-runtime" "ailh-tools")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:security)
   :notes "Protected security audit record/sink contract.")
  (:id :security-pipeline
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :security
   :owner-system "ailh-security"
   :interface-system "ailh-security"
   :implementation-systems ()
   :provider-plugin :core/security-manager
   :required-services (:security-manager)
   :optional-services ()
   :consumer-systems ("ailh-execution-core" "ailh-tools" "ailh-workflow")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:security)
   :notes "Protected security pipeline service and factory; injects security manager, event bus, audit sink, and governance/approval defaults for workflow, execution, and tool consumers.")
  (:id :execution-service
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :execution
   :owner-system "ailh-execution-core"
   :interface-system "ailh-execution-core"
   :implementation-systems ()
   :provider-plugin :core/execution-service
   :required-services (:security-manager :security-pipeline :execution-usage-ledger)
   :optional-services ()
   :consumer-systems ("ailh-builtins" "ailh-orchestration" "ailh-runtime"
                      "ailh-tools")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:execution)
   :notes "Protected execution service core plugin contract; consumes the protected security manager, security pipeline, and usage ledger services.")
  (:id :execution
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :execution
   :owner-system "ailh-execution-core"
   :interface-system "ailh-execution-core"
   :implementation-systems ("ailh-execution-adapters")
   :provider-plugin :core/execution
   :required-services (:execution-service :security-manager)
   :optional-services (:execution-backend-local-process :execution-backend-terminal :execution-backend-browser :execution-backend-computer :execution-backend-worktree :browser-adapter :computer-use-adapter)
   :consumer-systems ("ailh-builtins" "ailh-tools")
   :composition-systems ("ailh-runtime")
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:execution)
   :notes "Protected advanced execution core plugin contract; backend providers register into the protected execution service and concrete adapters remain implementation packages.")
  (:id :execution-usage-ledger
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :execution
   :owner-system "ailh-execution-core"
   :interface-system "ailh-execution-core"
   :implementation-systems ()
   :provider-plugin :core/execution-usage-ledger
   :required-services ()
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:execution)
   :notes "Protected execution usage-ledger and backend budget service contract.")
  (:id :execution-backend-local-process
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :execution
   :owner-system "ailh-execution-core"
   :interface-system "ailh-execution-core"
   :implementation-systems ("ailh-execution-adapters")
   :provider-plugin :provider/execution-local-process
   :required-services (:execution-service)
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:execution)
   :notes "Protected local-process execution backend provider contract.")
  (:id :execution-backend-terminal
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :execution
   :owner-system "ailh-execution-core"
   :interface-system "ailh-execution-core"
   :implementation-systems ("ailh-execution-adapters")
   :provider-plugin :provider/execution-terminal
   :required-services (:execution-service)
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:execution)
   :notes "Protected terminal execution backend provider contract.")
  (:id :execution-backend-browser
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :execution
   :owner-system "ailh-execution-core"
   :interface-system "ailh-execution-core"
   :implementation-systems ("ailh-execution-adapters")
   :provider-plugin :provider/execution-browser
   :required-services (:execution-service)
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:execution)
   :notes "Protected browser execution backend provider contract.")
  (:id :execution-backend-computer
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :execution
   :owner-system "ailh-execution-core"
   :interface-system "ailh-execution-core"
   :implementation-systems ("ailh-execution-adapters")
   :provider-plugin :provider/execution-computer
   :required-services (:execution-service)
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:execution)
   :notes "Protected computer-use execution backend provider contract.")
  (:id :execution-backend-worktree
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :execution
   :owner-system "ailh-execution-core"
   :interface-system "ailh-execution-core"
   :implementation-systems ("ailh-execution-adapters")
   :provider-plugin :provider/execution-worktree
   :required-services (:execution-service)
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:execution)
   :notes "Protected worktree execution backend provider contract.")
  (:id :browser-adapter
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :execution
   :owner-system "ailh-execution-adapters"
   :interface-system "ailh-execution-adapters"
   :implementation-systems ()
   :provider-plugin :provider/browser-adapter
   :required-services ()
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:execution)
   :notes "Protected optional browser adapter provider contract; :core/execution resolves it from the service registry and falls back to a disabled adapter when absent.")
  (:id :computer-use-adapter
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :execution
   :owner-system "ailh-execution-adapters"
   :interface-system "ailh-execution-adapters"
   :implementation-systems ()
   :provider-plugin :provider/computer-use-adapter
   :required-services ()
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:execution)
   :notes "Protected optional computer-use adapter provider contract; :core/execution resolves it from the service registry and falls back to a disabled adapter when absent.")
  (:id :tool-registry
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-tools"
   :interface-system "ailh-tools"
   :implementation-systems ()
   :provider-plugin :core/tool-registry
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-agent" "ailh-builtins" "ailh-control"
                      "ailh-execution-adapters" "ailh-integrations"
                      "ailh-orchestration" "ailh-orchestration-runtime"
                      "ailh-runtime" "ailh-skills")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Scope-aware tool definition registry served by :core/tool-registry with kernel root-scope :TOOL contributions.")
  (:id :tool-executor
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-tools"
   :interface-system "ailh-tools"
   :implementation-systems ()
   :provider-plugin :core/tool-executor
   :required-services (:tool-registry :security-manager :security-pipeline :execution-service)
   :optional-services (:tool-approval-provider :question-provider)
   :consumer-systems ("ailh-agent" "ailh-builtins" "ailh-control"
                      "ailh-integrations" "ailh-orchestration"
                      "ailh-orchestration-runtime" "ailh-runtime" "ailh-skills")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Centralized guarded tool execution pipeline served by :core/tool-executor over :tool-registry, :security-manager, :security-pipeline, and :execution-service.")
  (:id :tool-approval-provider
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-tools"
   :interface-system "ailh-tools"
   :implementation-systems ()
   :provider-plugin :provider/tool-approval-provider
   :required-services ()
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Optional tool approval provider service served by :provider/tool-approval-provider (fail-closed deny-all default). The tool pipeline resolves scoped agent-context overrides before falling back to executor hooks or fail-closed denial.")
  (:id :question-provider
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-tools"
   :interface-system "ailh-tools"
   :implementation-systems ()
   :provider-plugin :provider/question-provider
   :required-services ()
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Optional user-question provider service served by :provider/question-provider (fail-closed question-unavailable default). The tool pipeline resolves scoped agent-context overrides before falling back to executor hooks or fail-closed question errors.")
  (:id :builtin-tools
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-builtins"
   :interface-system "ailh-builtins"
   :implementation-systems ()
   :provider-plugin :core/builtin-tools
   :required-services (:tool-registry :tool-executor
                       :content-store :attachment-store)
   :optional-services (:execution)
   :consumer-systems ("ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "First-party built-in tool bundle service; requires tool registry/executor and content/attachment store services; definitions are contributed as scoped :TOOL entries and handlers/permissions register through the guarded executor.")
  (:id :mcp-manager
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-integrations"
   :interface-system "ailh-integrations"
   :implementation-systems ()
   :provider-plugin :core/mcp
   :required-services (:tool-registry :tool-executor)
   :optional-services (:prompt-registry)
   :consumer-systems ("ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "MCP server manager integration service preserving allow/deny filters, guarded tool installation, prompt instructions, failure isolation, and cleanup.")
  (:id :lsp-manager
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-integrations"
   :interface-system "ailh-integrations"
   :implementation-systems ()
   :provider-plugin :core/lsp
   :required-services (:tool-registry :tool-executor)
   :optional-services ()
   :consumer-systems ("ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "LSP server manager integration service preserving navigation/edit tools, workspace boundaries, approval requirements, and cleanup.")
  (:id :model-gateway
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-llm"
   :interface-system "ailh-llm"
   :implementation-systems ("ailh-llm-providers")
   :provider-plugin :core/model-gateway
   :required-services ()
   :optional-services (:provider-registry)
   :consumer-systems ("ailh-agent" "ailh-agent-codec" "ailh-agent-lifecycle"
                      "ailh-content" "ailh-context" "ailh-context-bridge"
                      "ailh-control" "ailh-orchestration" "ailh-runtime"
                      "ailh-session" "ailh-skills" "ailh-workflow")
   :composition-systems ("ailh-services")
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Provider-neutral model gateway; concrete provider adapters are provider implementation packages and host services wire them during composition.")
  (:id :provider-registry
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-llm"
   :interface-system "ailh-llm"
   :implementation-systems ()
   :provider-plugin :core/model-gateway
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-application" "ailh-llm-providers"
                      "ailh-orchestration" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Provider registration/selection contract served by the built-in :core/model-gateway plugin; concrete provider plugins consume ailh-llm only.")
  (:id :credential-provider
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-llm-providers"
   :interface-system "ailh-llm-providers"
   :implementation-systems ()
   :provider-plugin :core/credential-provider
   :required-services ()
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Optional credential provider service served by the built-in :core/credential-provider plugin; provider plugins and provider config resolve it through the service registry and fall back to an environment credential provider when absent.")
  (:id :agent-registry
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-agent-lifecycle"
   :interface-system "ailh-agent-lifecycle"
   :implementation-systems ()
   :provider-plugin :core/agent-registry
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Agent definition/instance/run registry core plugin contract; shared by the :core/agent-manager lifecycle plugin.")
  (:id :agent-loop
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-agent"
   :interface-system "ailh-agent"
   :implementation-systems ()
   :provider-plugin :core/agent-loop
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-agent-lifecycle" "ailh-orchestration" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Replaceable agent loop service; runtime and subagent manager resolve it through the service registry and invoke agent-loop-build-runtime/agent-loop-run; context keys are not used. Default implementation builds AGENT runtimes and delegates run entry to the stable AILH-AGENT-PROTOCOL AGENT-RUNTIME-RUN generic.")
  (:id :agent-manager
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-agent-lifecycle"
   :interface-system "ailh-agent-lifecycle"
   :implementation-systems ()
   :provider-plugin :core/agent-manager
   :required-services (:agent-registry :agent-loop :model-gateway :tool-registry :tool-executor)
   :optional-services (:persistence-service)
   :consumer-systems ("ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Agent lifecycle service core plugin covering definitions/instances/runs, pause/resume, checkpoints, and recovery; consumes :agent-registry, :agent-loop, :tool-registry, :tool-executor, and optional persistence. Lifecycle build/run requires the manager's injected AGENT-LOOP and fails closed without it.")
  (:id :context-controller
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-agent-protocol"
   :interface-system "ailh-agent-protocol"
   :implementation-systems ("ailh-context-bridge")
   :provider-plugin :core/context
   :required-services (:context-budgets :context-compaction
                       :context-spill :content-store)
   :optional-services ()
   :consumer-systems ("ailh-agent" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Active context controller core plugin service in ailh-context-bridge over the governor protocol; requires context budget/policy and content services; runtime resolves the service contract and calls context-controller-for-run for each agent/model.")
  (:id :session-persistence
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :session-persistence
   :owner-system "ailh-session"
   :interface-system "ailh-session"
   :implementation-systems ()
   :provider-plugin :core/session
   :required-services (:session-backend-provider)
   :optional-services (:persistence-service)
   :consumer-systems ("ailh-application" "ailh-control"
                      "ailh-observability" "ailh-orchestration"
                      "ailh-orchestration-runtime" "ailh-runtime" "ailh-skills"
                      "ailh-workflow")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:session-persistence)
   :notes "Protected durable session persistence/projection/replay/export service contract.")
  (:id :session-backend
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :session-persistence
   :owner-system "ailh-session"
   :interface-system "ailh-session"
   :implementation-systems ()
   :provider-plugin :core/session
   :required-services (:session-backend-provider)
   :optional-services ()
   :consumer-systems ("ailh-application" "ailh-control"
                      "ailh-orchestration" "ailh-orchestration-runtime"
                      "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:session-persistence)
   :notes "Protected session backend/handle protocol contract.")
  (:id :session-backend-provider
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :session-persistence
   :owner-system "ailh-session"
   :interface-system "ailh-session"
   :implementation-systems ()
   :provider-plugin :provider/session-memory
   :provider-plugins (:provider/session-memory :provider/session-file)
   :required-services ()
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:session-persistence)
   :notes "Protected replaceable session storage provider contract; exactly one active provider plugin supplies the durable backend to :core/session.")
  (:id :persistence-service
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :session-persistence
   :owner-system "ailh-persistence"
   :interface-system "ailh-persistence"
   :implementation-systems ()
   :provider-plugin :core/persistence
   :required-services (:persistence-backend-provider)
   :optional-services ()
   :consumer-systems ("ailh-agent-lifecycle" "ailh-application"
                      "ailh-orchestration" "ailh-session" "ailh-workflow")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:session-persistence)
   :notes "Protected persistence service contract; concrete backends must pass persistence conformance tests.")
  (:id :persistence-backend-provider
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :session-persistence
   :owner-system "ailh-persistence"
   :interface-system "ailh-persistence"
   :implementation-systems ()
   :provider-plugin :provider/persistence-memory
   :provider-plugins (:provider/persistence-memory
                      :provider/persistence-file)
   :required-services ()
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:session-persistence)
   :notes "Protected replaceable persistence storage provider contract; exactly one active provider plugin supplies the concrete stores to :core/persistence.")
  (:id :observability-hooks
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-observability"
   :interface-system "ailh-observability"
   :implementation-systems ()
   :provider-plugin :core/observability
   :required-services ()
   :optional-services (:session-persistence)
   :consumer-systems ("ailh-application")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Observability provenance/cost hooks and OTLP exporter service served by the built-in :core/observability plugin.")
  (:id :skill-registry
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-skills"
   :interface-system "ailh-skills"
   :implementation-systems ()
   :provider-plugin :core/skills
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-orchestration-runtime" "ailh-runtime"
                      "ailh-workflow")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Skill registry/loader contract served by the built-in :core/skills plugin; consumers resolve :skill-registry through the service registry.")
  (:id :skill-catalog
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-skills"
   :interface-system "ailh-skills"
   :implementation-systems ()
   :provider-plugin :core/skills
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-orchestration-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Layered skill catalog served by the built-in :core/skills plugin.")
  (:id :workflow-registry
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-workflow"
   :interface-system "ailh-workflow"
   :implementation-systems ()
   :provider-plugin :core/workflow
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-orchestration-runtime" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Workflow registry and durable workflow engine definition service served by the built-in :core/workflow plugin.")
  (:id :orchestration-scheduler
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-orchestration"
   :interface-system "ailh-orchestration"
   :implementation-systems ()
   :provider-plugin :core/orchestration-scheduler
   :required-services ()
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Deterministic task-graph scheduler service served by the built-in :core/orchestration-scheduler plugin.")
  (:id :subagent-manager
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-orchestration"
   :interface-system "ailh-orchestration"
   :implementation-systems ()
   :provider-plugin :core/subagent-manager
   :required-services (:agent-loop)
   :optional-services (:session-persistence)
   :consumer-systems ("ailh-orchestration-runtime" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Managed subagent runtime and coordination provider service served by the built-in :core/subagent-manager plugin; resolves :agent-loop for subagent execution and optionally uses the session-service backend.")
  (:id :orchestration-runtime
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-orchestration-runtime-protocol"
   :interface-system "ailh-orchestration-runtime-protocol"
   :implementation-systems ("ailh-orchestration-runtime")
   :provider-plugin :core/orchestration
   :required-services (:tool-registry :tool-executor :skill-registry
                      :skill-catalog :workflow-registry :subagent-manager)
   :optional-services (:session-persistence)
   :consumer-systems ("ailh-application" "ailh-control" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Orchestration product runtime (workflows, jobs, subagents, product tools) served by the built-in :core/orchestration plugin in the core ailh-orchestration-runtime package; consumers depend on ailh-orchestration-runtime-protocol and resolve :orchestration-runtime through the service contract, using the authoritative service registry.")
  (:id :host/control-plane
   :contract-version "1.0"
   :status :active
   :kind :host-service
   :category nil
   :owner-system "ailh-services"
   :interface-system "ailh-control"
   :implementation-systems ()
   :provider-plugin nil
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-services")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Host-provided control plane for serve/control/socket/ACP/SDK modes.")
  (:id :host/session-backend
   :contract-version "1.0"
   :status :active
   :kind :host-service
   :category nil
   :owner-system "ailh-services"
   :interface-system "ailh-session"
   :implementation-systems ()
   :provider-plugin nil
   :required-services ()
   :optional-services ()
   :consumer-systems ()
   :composition-systems ("ailh-services")
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Host-provided file or memory session backend resolved for every host mode.")
  (:id :host/runtime
   :contract-version "1.0"
   :status :active
   :kind :host-service
   :category nil
   :owner-system "ailh-runtime"
   :interface-system "ailh-runtime"
   :implementation-systems ()
   :provider-plugin nil
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-services")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Host-provided runtime composed for profile and mode launches.")
  (:id :host/control-host-factory
   :contract-version "1.0"
   :status :active
   :kind :host-service
   :category nil
   :owner-system "ailh-services"
   :interface-system "ailh-control"
   :implementation-systems ()
   :provider-plugin nil
   :required-services (:host/control-plane :host/session-backend :host/runtime)
   :optional-services ()
   :consumer-systems ("ailh-services")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Deferred control-host factory service used by protocol modes.")
  (:id :hello/greeting
   :contract-version "1.0"
   :status :active
   :kind :reference-service
   :category nil
   :owner-system "ailh-plugin-hello"
   :interface-system "ailh-plugin-hello"
   :implementation-systems ()
   :provider-plugin :hello
   :required-services ()
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:hello/greet :kernel/service-available
            :kernel/service-unavailable :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Reference external plugin service contract; used by the hello example and tests.")))
