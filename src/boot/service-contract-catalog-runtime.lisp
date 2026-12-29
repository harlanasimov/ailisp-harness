(in-package #:ailh-boot)

(defparameter +service-contract-inventory-part-2+
  '
((:id :execution-backend-terminal :contract-version "1.0" :status :active :kind
  :core-service :category :execution :owner-system "ailh-execution-core"
  :interface-system "ailh-execution-core" :implementation-systems
  ("ailh-execution-adapters") :provider-plugin :provider/execution-terminal
  :required-services (:execution-service) :optional-services nil :consumer-systems nil
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:execution) :notes
  "Protected terminal execution backend provider contract.")
 (:id :execution-backend-browser :contract-version "1.0" :status :active :kind
  :core-service :category :execution :owner-system "ailh-execution-core"
  :interface-system "ailh-execution-core" :implementation-systems
  ("ailh-execution-adapters") :provider-plugin :provider/execution-browser
  :required-services (:execution-service) :optional-services nil :consumer-systems nil
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:execution) :notes
  "Protected browser execution backend provider contract.")
 (:id :execution-backend-computer :contract-version "1.0" :status :active :kind
  :core-service :category :execution :owner-system "ailh-execution-core"
  :interface-system "ailh-execution-core" :implementation-systems
  ("ailh-execution-adapters") :provider-plugin :provider/execution-computer
  :required-services (:execution-service) :optional-services nil :consumer-systems nil
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:execution) :notes
  "Protected computer-use execution backend provider contract.")
 (:id :execution-backend-worktree :contract-version "1.0" :status :active :kind
  :core-service :category :execution :owner-system "ailh-execution-core"
  :interface-system "ailh-execution-core" :implementation-systems
  ("ailh-execution-adapters") :provider-plugin :provider/execution-worktree
  :required-services (:execution-service) :optional-services nil :consumer-systems nil
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:execution) :notes
  "Protected worktree execution backend provider contract.")
 (:id :browser-adapter :contract-version "1.0" :status :active :kind :core-service
  :category :execution :owner-system "ailh-execution-adapters" :interface-system
  "ailh-execution-adapters" :implementation-systems nil :provider-plugin
  :provider/browser-adapter :required-services nil :optional-services nil
  :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:execution) :notes
  "Protected optional browser adapter provider contract; :core/execution resolves it from the service registry and falls back to a disabled adapter when absent.")
 (:id :computer-use-adapter :contract-version "1.0" :status :active :kind :core-service
  :category :execution :owner-system "ailh-execution-adapters" :interface-system
  "ailh-execution-adapters" :implementation-systems nil :provider-plugin
  :provider/computer-use-adapter :required-services nil :optional-services nil
  :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:execution) :notes
  "Protected optional computer-use adapter provider contract; :core/execution resolves it from the service registry and falls back to a disabled adapter when absent.")
 (:id :tool-registry :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-tools" :interface-system "ailh-tools"
  :implementation-systems nil :provider-plugin :core/tool-registry :required-services nil
  :optional-services nil :consumer-systems
  ("ailh-agent-runtime" "ailh-builtins" "ailh-control"
   "ailh-integrations" "ailh-orchestration" "ailh-orchestration-runtime" "ailh-services"
   "ailh-skills")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Scope-aware tool definition registry served by :core/tool-registry with kernel root-scope :TOOL contributions.")
 (:id :tool-provider-registry :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-tools" :interface-system "ailh-tools"
  :implementation-systems nil :provider-plugin :core/tool-registry :required-services nil
  :optional-services nil :consumer-systems ("ailh-skills")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Tool provider and binding registry served by :core/tool-registry for RFC-0022 discovery and deterministic failover selection; bindings never bypass guarded execution.")
 (:id :tool-executor :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-tools" :interface-system "ailh-tools"
  :implementation-systems nil :provider-plugin :core/tool-executor :required-services
  (:tool-registry :security-manager :security-pipeline :execution-service)
  :optional-services (:tool-approval-provider :question-provider) :consumer-systems
  ("ailh-agent-runtime" "ailh-builtins" "ailh-control" "ailh-integrations" "ailh-orchestration"
   "ailh-orchestration-runtime" "ailh-services" "ailh-skills")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Centralized guarded tool execution pipeline served by :core/tool-executor over :tool-registry, :security-manager, :security-pipeline, and :execution-service.")
 (:id :tool-approval-provider :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-tools" :interface-system "ailh-tools"
  :implementation-systems nil :provider-plugin :provider/tool-approval-provider
  :required-services nil :optional-services nil :consumer-systems nil
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Optional tool approval provider service served by :provider/tool-approval-provider (fail-closed deny-all default). The tool pipeline resolves scoped agent-context overrides before falling back to executor hooks or fail-closed denial.")
 (:id :question-provider :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-tools" :interface-system "ailh-tools"
  :implementation-systems nil :provider-plugin :provider/question-provider
  :required-services nil :optional-services nil :consumer-systems nil
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Optional user-question provider service served by :provider/question-provider (fail-closed question-unavailable default). The tool pipeline resolves scoped agent-context overrides before falling back to executor hooks or fail-closed question errors.")
 (:id :builtin-tools :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-builtins" :interface-system "ailh-builtins"
  :implementation-systems nil :provider-plugin :core/builtin-tools :required-services
  (:tool-registry :tool-executor :content-store :attachment-store) :optional-services
  (:execution) :consumer-systems ("ailh-services") :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "First-party built-in tool bundle service; requires tool registry/executor and content/attachment store services; definitions are contributed as scoped :TOOL entries and handlers/permissions register through the guarded executor.")
 (:id :mcp-manager :contract-version "1.0" :status :active :kind :core-service :category
  nil :owner-system "ailh-integrations" :interface-system "ailh-integrations"
  :implementation-systems nil :provider-plugin :core/mcp :required-services
  (:tool-registry :tool-executor) :optional-services (:prompt-registry) :consumer-systems
  ("ailh-services") :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "MCP server manager integration service preserving allow/deny filters, guarded tool installation, prompt instructions, failure isolation, and cleanup.")
 (:id :lsp-manager :contract-version "1.0" :status :active :kind :core-service :category
  nil :owner-system "ailh-integrations" :interface-system "ailh-integrations"
  :implementation-systems nil :provider-plugin :core/lsp :required-services
  (:tool-registry :tool-executor) :optional-services nil :consumer-systems
  ("ailh-services") :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "LSP server manager integration service preserving navigation/edit tools, workspace boundaries, approval requirements, and cleanup.")
 (:id :model-gateway :contract-version "1.0" :status :active :kind :core-service
  :category :policy :owner-system "ailh-llm" :interface-system "ailh-llm"
  :implementation-systems ("ailh-llm-providers") :provider-plugin :core/model-gateway
  :required-services nil :optional-services (:provider-registry) :consumer-systems
  ("ailh-agent-codec" "ailh-agent-runtime" "ailh-content" "ailh-context"
   "ailh-context-bridge" "ailh-control" "ailh-orchestration" "ailh-services"
   "ailh-session" "ailh-skills" "ailh-workflow")
  :composition-systems ("ailh-services") :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :model/request-started :model/request-completed :model/request-failed
   :model/stream-started :model/stream-completed :model/stream-cancelled)
  :protected t :permissions (:policy) :notes
  "Provider-neutral model gateway; concrete provider adapters are provider implementation packages and host services wire them during composition. Emits redacted model request/stream lifecycle events with correlation/audit metadata and usage/cost accounting.")
 (:id :provider-registry :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-llm" :interface-system "ailh-llm"
  :implementation-systems nil :provider-plugin :core/model-gateway :required-services nil
  :optional-services nil :consumer-systems
  ("ailh-application" "ailh-llm-providers" "ailh-orchestration" "ailh-services")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Provider registration/selection contract served by the built-in :core/model-gateway plugin; concrete provider plugins consume ailh-llm only.")
 (:id :credential-provider :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-llm-providers" :interface-system "ailh-llm-providers"
  :implementation-systems nil :provider-plugin :core/credential-provider
  :required-services nil :optional-services nil :consumer-systems nil
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Optional credential provider service served by the built-in :core/credential-provider plugin; provider plugins and provider config resolve it through the service registry and fall back to an environment credential provider when absent.")
 (:id :agent-registry :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-agent-runtime" :interface-system
  "ailh-agent-runtime" :implementation-systems nil :provider-plugin
  :core/agent-registry :required-services nil :optional-services nil :consumer-systems
  ("ailh-agent-runtime" "ailh-services") :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "RFC-0009 immutable Agent Definition registry core plugin contract.")
 (:id :agent-loop :contract-version "1.0" :status :active :kind :core-service :category
  nil :owner-system "ailh-agent-runtime" :interface-system "ailh-agent-runtime" :implementation-systems
  nil :provider-plugin :core/agent-loop :required-services nil :optional-services nil
  :consumer-systems ("ailh-agent-runtime" "ailh-orchestration" "ailh-services")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Replaceable RFC-0007/RFC-0009 agent loop service; Run Manager and runtime consumers resolve it through the service registry and invoke the agent-loop-initialize/step/continue-p/cancel/finalize contract; context keys are not used. Default implementation delegates bounded runtime execution to the stable AILH-AGENT-PROTOCOL AGENT-RUNTIME-RUN generic.")
 (:id :run-manager :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-agent-protocol" :interface-system
  "ailh-agent-protocol" :implementation-systems nil
  :provider-plugin :core/run-manager :required-services (:agent-registry :agent-loop)
  :optional-services (:persistence-service) :consumer-systems ("ailh-services")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :run/created :run/queued :run/started :run/step-started :run/step-completed
   :run/waiting :run/resumed :run/finalizing :run/cancelled :run/completed
   :run/failed :run/timed-out)
  :protected nil :permissions nil :notes
  "RFC-0007 canonical Run Manager service core plugin owning Run creation, lookup, scheduling coordination, state transitions, cancellation/timeout, active tracking, result reporting, and finalization cleanup; resolves :agent-registry and :agent-loop through the service registry and optional persistence/outbox stores.")
 (:id :workspace-service :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-workspace" :interface-system "ailh-workspace"
  :implementation-systems nil :provider-plugin :core/workspace :required-services nil
  :optional-services nil :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :workspace/created :workspace/activated :workspace/suspended :workspace/archived
   :workspace/deleted)
  :protected nil :permissions nil :notes
  "RFC-0010 Workspace domain service core plugin owning Workspace identity, lifecycle, ownership/tenant metadata, resource references, access policy, and retention rules.")
 (:id :task-service :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-task" :interface-system "ailh-task"
  :implementation-systems nil :provider-plugin :core/task :required-services nil
  :optional-services nil :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :task/created :task/ready :task/started :task/completed :task/failed
   :task/cancelled :task/blocked)
  :protected nil :permissions nil :notes
  "RFC-0010 Task domain service core plugin owning Task identity, objective, dependency DAG, lifecycle, completion criteria, and Run/Artifact references.")
 (:id :artifact-service :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-content" :interface-system "ailh-content"
  :implementation-systems nil :provider-plugin :core/content-store
  :required-services nil :optional-services (:content-store) :consumer-systems nil
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :artifact/created :artifact/available :artifact/superseded :artifact/archived
   :artifact/deleted)
  :protected nil :permissions nil :notes
  "RFC-0010 Artifact domain service core plugin owning artifact metadata, lifecycle, version lineage, provenance, integrity, retention, and content-store references.")
 (:id :memory-service :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-memory" :interface-system "ailh-memory"
  :implementation-systems nil :provider-plugin :core/memory :required-services nil
  :optional-services (:security-manager :persistence-service)
  :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :memory/created :memory/validated :memory/persisted
   :memory/indexing-started :memory/indexing-completed :memory/indexing-failed
   :memory/activated :memory/updated :memory/superseded :memory/expired
   :memory/deleted :memory/accessed :memory/search-executed
   :memory/consolidation-started :memory/consolidation-completed
   :memory/fact-extracted :memory/conflict-detected :memory/summary-created
   :memory/provider-state :episode/created :entity/created :entity/updated
   :entity/deleted :relation/created :relation/deleted)
  :protected nil :permissions nil :notes
  "RFC-0013 memory and knowledge service core plugin owning scoped memory records, provenance, lifecycle, hybrid retrieval, token-bounded context projection, knowledge graph, consolidation, and policy-gated access.")))
