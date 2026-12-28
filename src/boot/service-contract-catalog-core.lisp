(in-package #:ailh-boot)

(defparameter +service-contract-inventory-part-1+
  '
((:id :prompt-registry :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-context" :interface-system "ailh-context"
  :implementation-systems nil :provider-plugin :core/prompt-registry :required-services
  nil :optional-services nil :consumer-systems
  ("ailh-application" "ailh-context-bridge" "ailh-integrations" "ailh-services")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Scope-aware prompt section registry served by the built-in :core/prompt-registry context plugin; consumers resolve :prompt-registry through the service registry.")
 (:id :workspace-instructions :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-context" :interface-system "ailh-context"
  :implementation-systems nil :provider-plugin :core/workspace-instructions
  :required-services nil :optional-services nil :consumer-systems ("ailh-services")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Workspace instruction loader core plugin service; runtime resolves matching configured loaders and uses the configured default when absent.")
 (:id :context-budgets :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-context" :interface-system "ailh-context"
  :implementation-systems nil :provider-plugin :core/context-budgets :required-services
  nil :optional-services nil :consumer-systems ("ailh-context-bridge" "ailh-services")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Context token budget registry core plugin service.")
 (:id :context-compaction :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-context" :interface-system "ailh-context"
  :implementation-systems nil :provider-plugin :core/context-compaction
  :required-services nil :optional-services nil :consumer-systems
  ("ailh-context-bridge" "ailh-services") :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes "Compaction policy core plugin service.")
 (:id :context-spill :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-context" :interface-system "ailh-context"
  :implementation-systems nil :provider-plugin :core/context-compaction
  :required-services nil :optional-services nil :consumer-systems
  ("ailh-context-bridge" "ailh-services") :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes "Spill policy core plugin service.")
 (:id :content-store :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-content" :interface-system "ailh-content"
  :implementation-systems nil :provider-plugin :core/content-store :required-services
  (:content-store-backend) :optional-services nil :consumer-systems
  ("ailh-application" "ailh-builtins" "ailh-context" "ailh-context-bridge"
   "ailh-services")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Content/artifact store core plugin service; resolves an active backend provider plugin.")
 (:id :content-store-backend :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-content" :interface-system "ailh-content"
  :implementation-systems nil :provider-plugin :provider/content-memory :provider-plugins
  (:provider/content-memory :provider/content-file) :required-services nil
  :optional-services nil :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Replaceable content/artifact storage backend provider contract; exactly one active provider plugin supplies the concrete store to :core/content-store.")
 (:id :attachment-store :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-content" :interface-system "ailh-content"
  :implementation-systems nil :provider-plugin :core/attachment-store :required-services
  (:attachment-store-backend) :optional-services nil :consumer-systems
  ("ailh-application" "ailh-builtins" "ailh-context" "ailh-services") :composition-systems
  nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Attachment store core plugin service; resolves an active storage backend provider plugin.")
 (:id :attachment-store-backend :contract-version "1.0" :status :active :kind
  :core-service :category nil :owner-system "ailh-content" :interface-system
  "ailh-content" :implementation-systems nil :provider-plugin :provider/attachment-memory
  :provider-plugins (:provider/attachment-memory :provider/attachment-file)
  :required-services nil :optional-services nil :consumer-systems nil
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Replaceable attachment storage backend provider contract; exactly one active provider plugin supplies the concrete store to :core/attachment-store.")
 (:id :security-manager :contract-version "1.0" :status :active :kind :core-service
  :category :security :owner-system "ailh-security" :interface-system "ailh-security"
  :implementation-systems nil :provider-plugin :core/security-manager :required-services
  nil :optional-services nil :consumer-systems
  ("ailh-execution-core" "ailh-orchestration" "ailh-services" "ailh-tools"
   "ailh-workflow")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :authorization/requested :authorization/allowed :authorization/denied
   :authorization/approval-required :authorization/indeterminate
   :capability/issued :capability/validated :capability/denied :capability/revoked
   :policy/created :policy/updated :policy/published :policy/revoked)
  :protected t :permissions (:security) :notes
  "Protected security core plugin manager contract; canonical shared services are :security-manager, :security-policy, :capability-service, :approval-service, :audit-service, and :security-pipeline; owns authorization, capability, and policy lifecycle event descriptors.")
 (:id :security-policy :contract-version "1.0" :status :active :kind :core-service
  :category :policy :owner-system "ailh-security" :interface-system "ailh-security"
  :implementation-systems nil :provider-plugin :core/security-manager :required-services
  nil :optional-services nil :consumer-systems
  ("ailh-execution-core" "ailh-orchestration" "ailh-services" "ailh-tools"
   "ailh-workflow")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :policy/created :policy/updated :policy/published :policy/revoked)
  :protected t :permissions (:policy) :notes
  "Protected canonical security policy engine contract; exposed by the protected security core plugin with versioned policy lifecycle event descriptors.")
 (:id :approval-service :contract-version "1.0" :status :active :kind :core-service
  :category :approval :owner-system "ailh-security" :interface-system "ailh-security"
  :implementation-systems nil :provider-plugin :core/security-manager :required-services
  (:security-manager) :optional-services nil :consumer-systems
  ("ailh-execution-core" "ailh-tools") :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:approval) :notes
  "Protected canonical approval coordination pipeline contract.")
 (:id :capability-service :contract-version "1.0" :status :active :kind :core-service
  :category :security :owner-system "ailh-security" :interface-system "ailh-security"
  :implementation-systems nil :provider-plugin :core/security-manager :required-services
  (:security-manager) :optional-services nil :consumer-systems
  ("ailh-execution-core" "ailh-services" "ailh-tools") :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :capability/issued :capability/validated :capability/denied :capability/revoked)
  :protected t :permissions (:security) :notes
  "Protected canonical capability issuance, delegation, validation, audience/scope/constraint enforcement, and revocation service backed by the security manager.")
 (:id :audit-service :contract-version "1.0" :status :active :kind :core-service
  :category :security :owner-system "ailh-security" :interface-system "ailh-security"
  :implementation-systems nil :provider-plugin :core/security-manager :required-services
  (:security-manager) :optional-services nil :consumer-systems
  ("ailh-execution-core" "ailh-services" "ailh-tools") :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:security) :notes
  "Protected canonical correlated security audit service, bounded in-memory sink, and append-only hash-chained security-audit-log over persistence protocols; redacted trace data helpers keep audit facts provider-neutral and tamper-evident.")
 (:id :security-pipeline :contract-version "1.0" :status :active :kind :core-service
  :category :security :owner-system "ailh-security" :interface-system "ailh-security"
  :implementation-systems nil :provider-plugin :core/security-manager :required-services
  (:security-manager) :optional-services nil :consumer-systems
  ("ailh-execution-core" "ailh-tools" "ailh-workflow") :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :authorization/requested :authorization/allowed :authorization/denied
   :authorization/approval-required :authorization/indeterminate
   :capability/validated :capability/denied)
  :protected t :permissions (:security) :notes
  "Protected security pipeline service and factory; injects security manager, event bus, audit sink, and governance/approval defaults for workflow, execution, tool, and handoff consumers; supports Allow/Deny/Approval/Indeterminate decisions and redacted traces.")
 (:id :identity-service :contract-version "1.0" :status :active :kind :core-service
  :category :identity :owner-system "ailh-identity" :interface-system "ailh-identity"
  :implementation-systems nil :provider-plugin :core/identity :required-services nil
  :optional-services (:security-manager :security-pipeline :persistence-service)
  :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :identity/registered :identity/verified :identity/activated :identity/suspended
   :identity/revoked :identity/credential-rotated :identity/credential-revoked
   :principal/created :principal/updated :principal/disabled)
  :protected t :permissions (:security) :notes
  "Protected RFC-0023 identity and principal registry, agent/workload/run identity, credential-reference authentication provider, validated security-principal/request bridge, identity authorization cache key/trace helpers, revocation epoch/kill-switch cascades, and durable identity record store over persistence protocols.")
 (:id :tenant-service :contract-version "1.0" :status :active :kind :core-service
  :category :tenant :owner-system "ailh-identity" :interface-system "ailh-identity"
  :implementation-systems nil :provider-plugin :core/identity :required-services nil
  :optional-services (:security-manager :persistence-service) :consumer-systems nil
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :tenant/created :tenant/updated :tenant/suspended :tenant/revoked
   :tenant/membership-created :tenant/membership-revoked)
  :protected t :permissions (:security) :notes
  "Protected RFC-0023 tenant registry, trusted tenant-context creation, isolation levels, tenant/scope boundary checks, and tenant-scoped identity record filtering.")
 (:id :delegation-service :contract-version "1.0" :status :active :kind :core-service
  :category :delegation :owner-system "ailh-identity" :interface-system "ailh-identity"
  :implementation-systems nil :provider-plugin :core/identity :required-services nil
  :optional-services (:security-manager :capability-service :persistence-service)
  :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :delegation/created :delegation/accepted :delegation/rejected :delegation/revoked)
  :protected t :permissions (:security) :notes
  "Protected RFC-0023 delegation record/chain registry with max-depth enforcement, monotonic capability narrowing, ancestor revocation propagation, and tenant-scoped durable records.")
 (:id :trust-service :contract-version "1.0" :status :active :kind :core-service
  :category :trust :owner-system "ailh-identity" :interface-system "ailh-identity"
  :implementation-systems nil :provider-plugin :core/identity :required-services nil
  :optional-services (:security-manager :persistence-service) :consumer-systems nil
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :trust/evaluated :trust/updated :trust/revoked)
  :protected t :permissions (:security) :notes
  "Protected RFC-0023 versioned trust evidence, trust policy, trust record, and contextual trust evaluation service; trust never bypasses authorization.")
 (:id :federation-service :contract-version "1.0" :status :active :kind :core-service
  :category :federation :owner-system "ailh-identity" :interface-system "ailh-identity"
  :implementation-systems nil :provider-plugin :core/identity :required-services nil
  :optional-services (:identity-service :trust-service :persistence-service)
  :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound
   :federation/created :federation/verified :federation/revoked)
  :protected t :permissions (:security) :notes
  "Protected RFC-0023 identity federation, explicit identity-mapping adapter, and external credential validation service without internal capability propagation or system-principal mapping.")
 (:id :execution-service :contract-version "1.0" :status :active :kind :core-service
  :category :execution :owner-system "ailh-execution-core" :interface-system
  "ailh-execution-core" :implementation-systems nil :provider-plugin
  :core/execution-service :required-services
  (:security-manager :security-pipeline :execution-usage-ledger) :optional-services nil
  :consumer-systems ("ailh-builtins" "ailh-orchestration" "ailh-services" "ailh-tools")
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:execution) :notes
  "Protected execution service core plugin contract; consumes the protected security manager, security pipeline, and usage ledger services.")
 (:id :execution-backend-registry :contract-version "1.0" :status :active :kind
  :core-service :category :execution :owner-system "ailh-execution-core"
  :interface-system "ailh-execution-core" :implementation-systems nil
  :provider-plugin :core/execution-service :required-services nil :optional-services
  nil :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:execution) :notes
  "Protected execution backend registry contract owned by the execution service plugin; providers register and resolve backends through the service registry rather than calling adapter internals.")
 (:id :execution :contract-version "1.0" :status :active :kind :core-service :category
  :execution :owner-system "ailh-execution-core" :interface-system "ailh-execution-core"
  :implementation-systems ("ailh-execution-adapters") :provider-plugin :core/execution
  :required-services (:execution-service :security-manager) :optional-services
  (:execution-backend-local-process :execution-backend-terminal
   :execution-backend-browser :execution-backend-computer :execution-backend-worktree
   :browser-adapter :computer-use-adapter)
  :consumer-systems ("ailh-builtins" "ailh-tools") :composition-systems ("ailh-services")
  :events (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:execution) :notes
  "Protected advanced execution core plugin contract; backend providers register into the protected execution service and concrete adapters remain implementation packages.")
 (:id :execution-usage-ledger :contract-version "1.0" :status :active :kind :core-service
  :category :execution :owner-system "ailh-execution-core" :interface-system
  "ailh-execution-core" :implementation-systems nil :provider-plugin
  :core/execution-usage-ledger :required-services nil :optional-services nil
  :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:execution) :notes
  "Protected execution usage-ledger and backend budget service contract.")
 (:id :execution-backend-local-process :contract-version "1.0" :status :active :kind
  :core-service :category :execution :owner-system "ailh-execution-core"
  :interface-system "ailh-execution-core" :implementation-systems
  ("ailh-execution-adapters") :provider-plugin :provider/execution-local-process
  :required-services (:execution-service) :optional-services nil :consumer-systems nil
  :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected t :permissions (:execution) :notes
  "Protected local-process execution backend provider contract.")
 (:id :example/service :contract-version "1.0" :status :active :kind :core-service
  :category nil :owner-system "ailh-example" :interface-system "ailh-example"
  :implementation-systems nil :provider-plugin :core/example :required-services nil
  :optional-services nil :consumer-systems nil :composition-systems nil :events
  (:kernel/service-available :kernel/service-unavailable :kernel/service-rebound)
  :protected nil :permissions nil :notes
  "Example runtime rendering service served by the built-in :core/example plugin; demonstrates adding a minimal core plugin module with contract catalog and boundary registration.")))
