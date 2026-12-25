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
   :context-key :prompt-registry
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-application" "ailh-context-bridge"
                      "ailh-integrations" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Scope-aware prompt section registry served by the built-in :core/prompt-registry context plugin; runtime context key :prompt-registry.")
  (:id :workspace-instructions
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-context"
   :interface-system "ailh-context"
   :implementation-systems ()
   :provider-plugin :core/workspace-instructions
   :context-key :ailh-context/workspace-instructions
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
   :context-key :ailh-context/context-budgets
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
   :context-key :ailh-context/context-compaction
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
   :context-key :ailh-context/context-spill
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-context-bridge" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Spill policy core plugin service.")
  (:id :context-artifacts
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-context"
   :interface-system "ailh-context"
   :implementation-systems ()
   :provider-plugin :core/context-artifacts
   :context-key :ailh-context/context-artifacts
   :required-services (:content-store :context-spill)
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Context artifact spill/event service core plugin backed by content and spill services.")
  (:id :content-store
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-content"
   :interface-system "ailh-content"
   :implementation-systems ()
   :provider-plugin :core/content-store
   :context-key :ailh-content/content-store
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
   :context-key nil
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
   :context-key :ailh-content/attachment-store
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
   :context-key nil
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
   :context-key :ailh-security/manager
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
   :context-key nil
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
   :context-key nil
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
   :context-key nil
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
   :context-key nil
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
   :context-key nil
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
   :context-key nil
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
   :context-key nil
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
   :context-key nil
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
   :context-key nil
   :required-services (:audit-service)
   :optional-services ()
   :consumer-systems ("ailh-execution-core" "ailh-runtime" "ailh-tools")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:security)
   :notes "Protected security audit record/sink contract.")
  (:id :execution-service
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :execution
   :owner-system "ailh-execution-core"
   :interface-system "ailh-execution-core"
   :implementation-systems ()
   :provider-plugin :core/execution-service
   :context-key :ailh-execution-core/service
   :required-services (:security-manager :execution-usage-ledger)
   :optional-services (:security-audit)
   :consumer-systems ("ailh-builtins" "ailh-orchestration" "ailh-runtime"
                      "ailh-tools")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:execution)
   :notes "Protected execution service core plugin contract; consumes the protected security manager, usage ledger, and optional security audit services.")
  (:id :execution
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category :execution
   :owner-system "ailh-execution-core"
   :interface-system "ailh-execution-core"
   :implementation-systems ("ailh-execution-adapters")
   :provider-plugin :core/execution
   :context-key nil
   :required-services (:execution-service :security-manager)
   :optional-services (:execution-backend-local-process :execution-backend-terminal :execution-backend-browser :execution-backend-computer :execution-backend-worktree)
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
   :context-key :ailh-execution-core/usage-ledger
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
   :context-key nil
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
   :context-key nil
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
   :context-key nil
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
   :context-key nil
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
   :context-key nil
   :required-services (:execution-service)
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected t
   :permissions (:execution)
   :notes "Protected worktree execution backend provider contract.")
  (:id :tool-registry
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-tools"
   :interface-system "ailh-tools"
   :implementation-systems ()
   :provider-plugin :core/tool-registry
   :context-key :ailh-runtime/tool-registry
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-agent" "ailh-builtins" "ailh-control"
                      "ailh-execution-adapters" "ailh-integrations"
                      "ailh-orchestration" "ailh-product-adapter"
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
   :context-key :ailh-runtime/tool-executor
   :required-services (:tool-registry :security-manager :execution-service)
   :optional-services ()
   :consumer-systems ("ailh-agent" "ailh-builtins" "ailh-control"
                      "ailh-integrations" "ailh-orchestration"
                      "ailh-product-adapter" "ailh-runtime" "ailh-skills")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Centralized guarded tool execution pipeline served by :core/tool-executor over :tool-registry, :security-manager, and :execution-service.")
  (:id :builtin-tools
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-builtins"
   :interface-system "ailh-builtins"
   :implementation-systems ()
   :provider-plugin :core/builtin-tools
   :context-key :ailh-builtins/builtin-tools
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
   :context-key :ailh-integrations/mcp-manager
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
   :context-key :ailh-integrations/lsp-manager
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
   :context-key :ailh-llm/model-gateway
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
   :context-key :ailh-llm/provider-registry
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
  (:id :agent-registry
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-agent-lifecycle"
   :interface-system "ailh-agent-lifecycle"
   :implementation-systems ()
   :provider-plugin :core/agent-registry
   :context-key :ailh-agent-lifecycle/agent-registry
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
   :context-key :ailh-agent/agent-loop
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-agent-lifecycle" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Replaceable agent loop service; runtime resolves it through the service registry and invokes agent-loop-build-runtime; context key remains an observation binding. Default implementation builds AGENT runtimes and delegates run entry to the stable AILH-AGENT-PROTOCOL AGENT-RUNTIME-RUN generic.")
  (:id :agent-manager
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-agent-lifecycle"
   :interface-system "ailh-agent-lifecycle"
   :implementation-systems ()
   :provider-plugin :core/agent-manager
   :context-key :ailh-runtime/agent-manager
   :required-services (:agent-registry :agent-loop :model-gateway)
   :optional-services (:persistence-service)
   :consumer-systems ("ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Agent lifecycle service core plugin covering definitions/instances/runs, pause/resume, checkpoints, and recovery; consumes :agent-registry, :agent-loop, and optional persistence.")
  (:id :context-controller
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-agent-protocol"
   :interface-system "ailh-agent-protocol"
   :implementation-systems ("ailh-context-bridge")
   :provider-plugin :core/context
   :context-key :ailh-context/context-controller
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
   :context-key :ailh-session/service
   :required-services (:session-backend-provider)
   :optional-services (:persistence-service)
   :consumer-systems ("ailh-application" "ailh-control"
                      "ailh-observability" "ailh-orchestration"
                      "ailh-product-adapter" "ailh-runtime" "ailh-skills"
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
   :context-key :ailh-session/backend
   :required-services (:session-backend-provider)
   :optional-services ()
   :consumer-systems ("ailh-application" "ailh-control"
                      "ailh-orchestration" "ailh-product-adapter"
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
   :context-key nil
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
   :context-key :ailh-persistence/service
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
   :context-key nil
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
   :context-key :ailh-observability/service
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
   :context-key :ailh-orchestration/skill-registry
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-product-adapter" "ailh-runtime"
                      "ailh-workflow")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Skill registry/loader contract served by the built-in :core/skills plugin; historical context key is preserved.")
  (:id :workflow-registry
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-workflow"
   :interface-system "ailh-workflow"
   :implementation-systems ()
   :provider-plugin :core/workflow
   :context-key :ailh-workflow/registry
   :required-services ()
   :optional-services ()
   :consumer-systems ("ailh-product-adapter" "ailh-runtime")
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
   :context-key :ailh-orchestration/scheduler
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
   :context-key :ailh-orchestration/subagent-manager
   :required-services ()
   :optional-services (:session-persistence)
   :consumer-systems ("ailh-product-adapter" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Managed subagent runtime and coordination provider service served by the built-in :core/subagent-manager plugin with optional session-service backend.")
  (:id :orchestration-runtime
   :contract-version "1.0"
   :status :active
   :kind :core-service
   :category nil
   :owner-system "ailh-product-adapter"
   :interface-system "ailh-product-adapter"
   :implementation-systems ()
   :provider-plugin :core/orchestration
   :context-key :ailh-orchestration/runtime
   :required-services (:tool-registry :tool-executor :skill-registry
                      :workflow-registry :subagent-manager)
   :optional-services (:session-persistence)
   :consumer-systems ("ailh-control" "ailh-runtime")
   :composition-systems ()
   :events (:kernel/service-available :kernel/service-unavailable
            :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Orchestration product runtime (workflows, jobs, subagents, product tools) served by the built-in :core/orchestration plugin.")
  (:id :host/control-plane
   :contract-version "1.0"
   :status :active
   :kind :host-service
   :category nil
   :owner-system "ailh-services"
   :interface-system "ailh-control"
   :implementation-systems ()
   :provider-plugin nil
   :context-key nil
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
   :context-key nil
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
   :context-key nil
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
   :context-key nil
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
   :context-key nil
   :required-services ()
   :optional-services ()
   :consumer-systems ()
   :composition-systems ()
   :events (:hello/greet :kernel/service-available
            :kernel/service-unavailable :kernel/service-rebound)
   :protected nil
   :permissions ()
   :notes "Reference external plugin service contract; used by the hello example and tests.")))
