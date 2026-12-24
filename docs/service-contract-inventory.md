# All-Plugin Service Contract Inventory (AP3-01)

This document is the AP3-01 finalized service contract inventory for the
[All-Plugin Architecture Roadmap (AP0–AP6)](all-plugin-architecture-roadmap.md).
It audits service IDs, contract versions, interface/system ownership,
provider/implementation systems, event names, required/optional service
dependencies, and consumer dependencies.

The machine-readable source of truth is
[`docs/service-contracts.sexp`](service-contracts.sexp). It is validated by
`scripts/all-plugin-boundary-check.lisp` (run through
`./scripts/check-all-plugin-boundaries.sh`) and by
`t/architecture/service-contract-tests.lisp`, which cross-checks it against
runtime capabilities, built-in core descriptors, protected contracts, host mode
service resolution, and the reference `:hello/greeting` plugin.

Related documents:

- [All-Plugin Architecture Roadmap](all-plugin-architecture-roadmap.md)
- [All-Plugin System and Contract Inventory](all-plugin-system-inventory.md)
- [All-Plugin Architecture Compatibility Matrix](all-plugin-compatibility-matrix.md)
- [Cross-Domain Contract and Duplication Inventory](contract-inventory.md)
- [Architecture](architecture.md) and [Architecture decisions](architecture-decisions.md)
- [RFC-0004: Plugin Packaging and Lifecycle](rfcs/RFC-0004-plugin-lifecycle.md)

## 1. Contract model

Every contract entry in `docs/service-contracts.sexp` has these fields:

| Field | Meaning |
| --- | --- |
| `:id` | Unique keyword service identifier used in kernel services, manifests, and runtime capabilities. |
| `:contract-version` | Dotted numeric service contract version (`"1.0"`; compatibility follows `service-contract-version-compatible-p`). Kernel plugin descriptors/manifests spell this entry as `:version` inside `:service-contracts`; protected and host contracts use `:contract-version`. |
| `:status` | `:active` (currently registered/resolved), `:reserved` (protected contract registered for future provider cutover), or `:planned` (target contract for AP3/AP4/AP5). |
| `:kind` | `:core-service`, `:host-service`, or `:reference-service`. |
| `:category` / `:protected` / `:permissions` | Protected-service metadata copied from `src/boot/service-protection.lisp`; non-protected contracts have `:protected nil` and empty permissions. |
| `:owner-system` | System that owns the contract definition/registration and service ID. |
| `:interface-system` | Protocol/interface system consumers may depend on. |
| `:implementation-systems` | Additional concrete provider/adapter systems that consumers must not import; empty when the implementation and interface are not split yet. |
| `:provider-plugin` | Primary providing built-in core plugin, reference plugin, or `nil` for host-provided services. |
| `:provider-plugins` | Optional additive list of all provider plugins for replaceable-provider contracts (for example memory/file storage backends); must include `:provider-plugin`. |
| `:context-key` | Compatibility context key, or `nil` when only kernel service/runtime accessors apply. |
| `:required-services` / `:optional-services` | Service contract IDs required or optional for this service. |
| `:consumer-systems` | Systems that consume the interface contract; they must depend on `:interface-system` and must not depend on any `:implementation-systems`. |
| `:composition-systems` | Host/application systems allowed to wire concrete providers during transitional composition; they must be host-role systems. |
| `:events` | Typed event names observed/emitted for the contract lifecycle. |
| `:notes` | Compatibility and ownership notes. |

Canonical service lifecycle typed events are
`:kernel/service-available`, `:kernel/service-unavailable`, and
`:kernel/service-rebound`. Kernel lifecycle observer event types are
`:registered`, `:initialized`, `:waiting`, `:started`, `:degraded`,
`:stopped`, `:failed`, and `:unregistered`. The reference plugin additionally
emits `:hello/greet`; see its `plugin.sexp` and README.

## 2. Finalized service contracts

`C` = common service events (`:kernel/service-available`,
`:kernel/service-unavailable`, `:kernel/service-rebound`).
Dependencies are service IDs.

| Service ID | Version / status | Owner / interface system | Provider plugin / implementation systems | Context key | Required / optional services | Protected | Consumers |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `:prompt-registry` | `1.0` active | `ailh-context` / `ailh-context` | `:core/prompt-registry` / — | `:prompt-registry` | — / — | No | `ailh-application`, `ailh-context-bridge`, `ailh-integrations`, `ailh-runtime` (`C`) |
| `:workspace-instructions` | `1.0` active | `ailh-context` / `ailh-context` | `:core/workspace-instructions` / — | `:ailh-context/workspace-instructions` | — / — | No | `ailh-runtime` (`C`) |
| `:context-budgets` | `1.0` active | `ailh-context` / `ailh-context` | `:core/context-budgets` / — | `:ailh-context/context-budgets` | — / — | No | `ailh-context-bridge`, `ailh-runtime` (`C`) |
| `:context-compaction` | `1.0` active | `ailh-context` / `ailh-context` | `:core/context-compaction` / — | `:ailh-context/context-compaction` | — / — | No | `ailh-context-bridge`, `ailh-runtime` (`C`) |
| `:context-spill` | `1.0` active | `ailh-context` / `ailh-context` | `:core/context-compaction` / — | `:ailh-context/context-spill` | — / — | No | `ailh-context-bridge`, `ailh-runtime` (`C`) |
| `:context-artifacts` | `1.0` active | `ailh-context` / `ailh-context` | `:core/context-artifacts` / — | `:ailh-context/context-artifacts` | `:content-store`, `:context-spill` / — | No | — |
| `:content-store` | `1.0` active | `ailh-content` / `ailh-content` | `:core/content-store` / — | `:ailh-content/content-store` | `:content-store-backend` / — | No | `ailh-application`, `ailh-builtins`, `ailh-context`, `ailh-context-bridge`, `ailh-runtime` (`C`) |
| `:content-store-backend` | `1.0` active | `ailh-content` / `ailh-content` | `:provider/content-memory`, `:provider/content-file` / — | — | — / — | No | provider-only replacement contract |
| `:attachment-store` | `1.0` active | `ailh-content` / `ailh-content` | `:core/attachment-store` / — | `:ailh-content/attachment-store` | `:attachment-store-backend` / — | No | `ailh-application`, `ailh-builtins`, `ailh-context`, `ailh-runtime` (`C`) |
| `:attachment-store-backend` | `1.0` active | `ailh-content` / `ailh-content` | `:provider/attachment-memory`, `:provider/attachment-file` / — | — | — / — | No | provider-only replacement contract |
| `:security-manager` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | `:ailh-security/manager` | — / — | Yes (`:security`) | `ailh-execution-core`, `ailh-orchestration`, `ailh-runtime`, `ailh-tools`, `ailh-workflow` (`C`) |
| `:security-policy` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | — | — / — | Yes (`:policy`) | `ailh-execution-core`, `ailh-orchestration`, `ailh-runtime`, `ailh-tools`, `ailh-workflow` (`C`) |
| `:policy-service` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | — | `:security-policy` / — | Yes (`:policy`) | `ailh-execution-core`, `ailh-tools` (`C`) |
| `:policy` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | — | `:policy-service` / — | Yes (`:policy`) | `ailh-execution-core`, `ailh-tools` (`C`) |
| `:approval-service` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | — | `:security-manager` / — | Yes (`:approval`) | `ailh-execution-core`, `ailh-tools` (`C`) |
| `:approval` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | — | `:approval-service` / — | Yes (`:approval`) | `ailh-execution-core`, `ailh-tools` (`C`) |
| `:capability-service` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | — | `:security-manager` / — | Yes (`:security`) | `ailh-execution-core`, `ailh-runtime`, `ailh-tools` (`C`) |
| `:capability-token` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | — | `:capability-service` / — | Yes (`:security`) | `ailh-execution-core`, `ailh-runtime`, `ailh-tools` (`C`) |
| `:audit-service` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | — | `:security-manager` / — | Yes (`:security`) | `ailh-execution-core`, `ailh-runtime`, `ailh-tools` (`C`) |
| `:security-audit` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | — | `:audit-service` / — | Yes (`:security`) | `ailh-execution-core`, `ailh-runtime`, `ailh-tools` (`C`) |
| `:execution-service` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:core/execution-service` / — | `:ailh-execution-core/service` | `:security-manager`, `:execution-usage-ledger` / `:security-audit` | Yes (`:execution`) | `ailh-builtins`, `ailh-orchestration`, `ailh-runtime`, `ailh-tools` (`C`) |
| `:execution-usage-ledger` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:core/execution-usage-ledger` / — | `:ailh-execution-core/usage-ledger` | — / — | Yes (`:execution`) | — |
| `:execution-backend-local-process` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:provider/execution-local-process` / `ailh-execution-adapters` | — | `:execution-service` / — | Yes (`:execution`) | provider-only protected replacement contract |
| `:execution-backend-terminal` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:provider/execution-terminal` / `ailh-execution-adapters` | — | `:execution-service` / — | Yes (`:execution`) | provider-only protected replacement contract |
| `:execution-backend-browser` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:provider/execution-browser` / `ailh-execution-adapters` | — | `:execution-service` / — | Yes (`:execution`) | provider-only protected replacement contract |
| `:execution-backend-computer` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:provider/execution-computer` / `ailh-execution-adapters` | — | `:execution-service` / — | Yes (`:execution`) | provider-only protected replacement contract |
| `:execution-backend-worktree` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:provider/execution-worktree` / `ailh-execution-adapters` | — | `:execution-service` / — | Yes (`:execution`) | provider-only protected replacement contract |
| `:execution` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:core/execution` / `ailh-execution-adapters` | — | `:execution-service`, `:security-manager` / `:execution-backend-local-process`, `:execution-backend-terminal`, `:execution-backend-browser`, `:execution-backend-computer`, `:execution-backend-worktree` | Yes (`:execution`) | `ailh-builtins`, `ailh-tools` (`C`); composition: `ailh-runtime` |
| `:tool-registry` | `1.0` active | `ailh-tools` / `ailh-tools` | `:core/tool-registry` / — | `:ailh-runtime/tool-registry` | — / — | No | `ailh-agent`, `ailh-builtins`, `ailh-control`, `ailh-execution-adapters`, `ailh-integrations`, `ailh-orchestration`, `ailh-product-adapter`, `ailh-runtime`, `ailh-skills` (`C`) |
| `:tool-executor` | `1.0` active | `ailh-tools` / `ailh-tools` | `:core/tool-executor` / — | `:ailh-runtime/tool-executor` | `:tool-registry`, `:security-manager`, `:execution-service` / — | No | `ailh-agent`, `ailh-builtins`, `ailh-control`, `ailh-integrations`, `ailh-orchestration`, `ailh-product-adapter`, `ailh-runtime`, `ailh-skills` (`C`) |
| `:builtin-tools` | `1.0` active | `ailh-builtins` / `ailh-builtins` | `:core/builtin-tools` / — | `:ailh-builtins/builtin-tools` | `:tool-registry`, `:tool-executor` / `:content-store`, `:attachment-store`, `:execution` | No | `ailh-runtime` (`C`) |
| `:mcp-manager` | `1.0` active | `ailh-integrations` / `ailh-integrations` | `:core/mcp` / — | `:ailh-integrations/mcp-manager` | `:tool-registry`, `:tool-executor` / `:prompt-registry` | No | `ailh-runtime` (`C`) |
| `:lsp-manager` | `1.0` active | `ailh-integrations` / `ailh-integrations` | `:core/lsp` / — | `:ailh-integrations/lsp-manager` | `:tool-registry`, `:tool-executor` / — | No | `ailh-runtime` (`C`) |
| `:model-gateway` | `1.0` active | `ailh-llm` / `ailh-llm` | `:core/model-gateway` / `ailh-llm-providers` | `:ailh-llm/model-gateway` | — / `:provider-registry` | No | `ailh-agent`, `ailh-agent-codec`, `ailh-agent-lifecycle`, `ailh-content`, `ailh-context`, `ailh-context-bridge`, `ailh-control`, `ailh-orchestration`, `ailh-runtime`, `ailh-session`, `ailh-skills`, `ailh-workflow` (`C`); composition: `ailh-services` |
| `:provider-registry` | `1.0` active | `ailh-llm` / `ailh-llm` | `:core/model-gateway` / — | `:ailh-llm/provider-registry` | — / — | No | `ailh-application`, `ailh-llm-providers`, `ailh-orchestration`, `ailh-runtime` (`C`) |
| `:agent-registry` | `1.0` active | `ailh-agent-lifecycle` / `ailh-agent-lifecycle` | `:core/agent-registry` / — | `:ailh-agent-lifecycle/agent-registry` | — / — | No | `ailh-runtime` (`C`) |
| `:agent-loop` | `1.0` active | `ailh-agent` / `ailh-agent` | `:core/agent-loop` / — | `:ailh-agent/agent-loop` | — / — | No | `ailh-agent-lifecycle`, `ailh-runtime` (`C`) |
| `:agent-manager` | `1.0` active | `ailh-agent-lifecycle` / `ailh-agent-lifecycle` | `:core/agent-manager` / — | `:ailh-runtime/agent-manager` | `:agent-registry`, `:agent-loop`, `:model-gateway` / `:persistence-service` | No | `ailh-runtime` (`C`) |
| `:context-controller` | `1.0` active | `ailh-agent-protocol` / `ailh-agent-protocol` | `:core/context` / `ailh-context-bridge` | `:ailh-context/context-controller` | `:context-budgets`, `:context-compaction`, `:context-spill`, `:content-store` / — | No | `ailh-agent` (`C`); composition: `ailh-runtime` |
| `:session-persistence` | `1.0` active | `ailh-session` / `ailh-session` | `:core/session` / — | `:ailh-session/service` | `:session-backend-provider` / `:persistence-service` | Yes (`:session-persistence`) | `ailh-application`, `ailh-control`, `ailh-observability`, `ailh-orchestration`, `ailh-product-adapter`, `ailh-runtime`, `ailh-skills`, `ailh-workflow` (`C`) |
| `:session-backend` | `1.0` active | `ailh-session` / `ailh-session` | `:core/session` / — | `:ailh-session/backend` | `:session-backend-provider` / — | Yes (`:session-persistence`) | `ailh-application`, `ailh-control`, `ailh-orchestration`, `ailh-product-adapter`, `ailh-runtime` (`C`) |
| `:session-backend-provider` | `1.0` active | `ailh-session` / `ailh-session` | `:provider/session-memory`, `:provider/session-file` / — | — | — / — | Yes (`:session-persistence`) | provider-only protected replacement contract |
| `:persistence-service` | `1.0` active | `ailh-persistence` / `ailh-persistence` | `:core/persistence` / — | `:ailh-persistence/service` | `:persistence-backend-provider` / — | Yes (`:session-persistence`) | `ailh-agent-lifecycle`, `ailh-application`, `ailh-orchestration`, `ailh-session`, `ailh-workflow` (`C`) |
| `:persistence-backend-provider` | `1.0` active | `ailh-persistence` / `ailh-persistence` | `:provider/persistence-memory`, `:provider/persistence-file` / — | — | — / — | Yes (`:session-persistence`) | provider-only protected replacement contract |
| `:observability-hooks` | `1.0` active | `ailh-observability` / `ailh-observability` | `:core/observability` / — | `:ailh-observability/service` | — / `:session-persistence` | No | `ailh-application` (`C`) |
| `:skill-registry` | `1.0` active | `ailh-skills` / `ailh-skills` | `:core/skills` / — | `:ailh-orchestration/skill-registry` | — / — | No | `ailh-product-adapter`, `ailh-runtime`, `ailh-workflow` (`C`) |
| `:workflow-registry` | `1.0` active | `ailh-workflow` / `ailh-workflow` | `:core/workflow` / — | `:ailh-workflow/registry` | — / — | No | `ailh-product-adapter`, `ailh-runtime` (`C`) |
| `:orchestration-scheduler` | `1.0` active | `ailh-orchestration` / `ailh-orchestration` | `:core/orchestration-scheduler` / — | `:ailh-orchestration/scheduler` | — / — | No | — |
| `:subagent-manager` | `1.0` active | `ailh-orchestration` / `ailh-orchestration` | `:core/subagent-manager` / — | `:ailh-orchestration/subagent-manager` | — / `:session-persistence` | No | `ailh-product-adapter`, `ailh-runtime` (`C`) |
| `:orchestration-runtime` | `1.0` active | `ailh-product-adapter` / `ailh-product-adapter` | `:core/orchestration` / — | `:ailh-orchestration/runtime` | `:tool-registry`, `:tool-executor`, `:skill-registry`, `:workflow-registry`, `:subagent-manager` / `:session-persistence` | No | `ailh-control`, `ailh-runtime` (`C`) |
| `:host/control-plane` | `1.0` active | `ailh-services` / `ailh-control` | host-provided / — | — | — / — | No | `ailh-services` (`C`) |
| `:host/session-backend` | `1.0` active | `ailh-services` / `ailh-session` | host-provided / — | — | — / — | No | — (composition: `ailh-services`) |
| `:host/runtime` | `1.0` active | `ailh-runtime` / `ailh-runtime` | host-provided / — | — | — / — | No | `ailh-services` (`C`) |
| `:host/control-host-factory` | `1.0` active | `ailh-services` / `ailh-control` | host-provided / — | — | `:host/control-plane`, `:host/session-backend`, `:host/runtime` / — | No | `ailh-services` (`C`) |
| `:hello/greeting` | `1.0` active | `ailh-plugin-hello` / `ailh-plugin-hello` | `:hello` / — | — | — / — | No | reference only (`C`, `:hello/greet`) |

## 2.1 AP3-02 and AP4-01 through AP4-06 core plugins

AP3-02 activates the pilot observability, skills, and model gateway/provider
contracts. AP4-01 activates session/persistence/content/attachment core
services and replaceable storage backend provider contracts. AP4-02 activates
the protected security policy/approval/capability/audit services, execution
usage ledger, and execution backend provider contracts. AP4-03 activates the
context/system-prompt services: scope-aware prompt registry, workspace
instructions, token budgets, compaction/spill policies, artifact spill/event
service, and the context controller governor. AP4-04 activates the tool
registry/guarded tool executor, first-party built-in tool bundle, and MCP/LSP
integration manager services; the tool plugins preserve scoped `:TOOL`
contributions and runtime bundle gating. AP4-05 activates the agent loop and
agent registry services plus the agent-manager lifecycle plugin covering
definitions/instances/runs, pause/resume, checkpoints, and recovery while
keeping `ailh-agent-protocol` stable. AP4-06 activates workflow registry,
orchestration scheduler, managed subagent manager, and orchestration runtime
services; the skills plugin also exposes its layered catalog at
`:ailh-skills/catalog`, and the orchestration runtime consumes the workflow,
skill, subagent, tool registry, and tool executor services. All are built-in
core plugins registered in `ailh-boot`'s core catalog and documented in
[Core Plugin Template](core-plugin-template.md):

| Core plugin | Built-in bundle | Services / context keys | Config spec keys |
| --- | --- | --- | --- |
| `:core/observability` (`ailh-observability`) | `:core-observability` | `:observability-hooks`, `:ailh-observability/service` | `:service-name`, `:provenance-enabled`, `:cost-enabled`, `:otlp-endpoint` |
| `:core/skills` (`ailh-skills`) | `:core-skills`, `:core-orchestration` | `:skill-registry`, context keys `:ailh-orchestration/skill-registry` and `:ailh-skills/catalog` | `:skill-directories`, `:layer-name`, `:priority` |
| `:core/workflow` (`ailh-workflow`) | `:core-orchestration` | `:workflow-registry`, context `:ailh-workflow/registry` | `:workflow-directories` |
| `:core/orchestration-scheduler` (`ailh-orchestration`) | `:core-orchestration` | `:orchestration-scheduler`, context `:ailh-orchestration/scheduler` | `:max-concurrent`, `:policy` |
| `:core/subagent-manager` (`ailh-orchestration`) | `:core-orchestration` | `:subagent-manager`, context `:ailh-orchestration/subagent-manager` | `:max-active-subagents`, `:max-depth` (optional `:session-persistence`) |
| `:core/orchestration` (`ailh-product-adapter`) | `:core-orchestration` | `:orchestration-runtime`, context `:ailh-orchestration/runtime` | `:register-tools-p` (requires `:tool-registry`, `:tool-executor`, `:skill-registry`, `:workflow-registry`, `:subagent-manager`; optional `:session-persistence`) |
| `:core/prompt-registry` (`ailh-context`) | `:core-base`, `:core-context` | `:prompt-registry`, context `:prompt-registry`, runtime `:prompt-registry` bridge, kernel root-scope attachment for `:prompt` contributions | — |
| `:core/workspace-instructions` (`ailh-context`) | `:core-base`, `:core-context` | `:workspace-instructions`, context `:ailh-context/workspace-instructions` | `:root`, `:directory`, `:filenames`, `:max-file-bytes`, `:max-total-bytes`, `:role` |
| `:core/context-budgets` (`ailh-context`) | `:core-base`, `:core-context` | `:context-budgets`, context `:ailh-context/context-budgets` | `:context-window`, `:output-reserve`, `:pressure-threshold`, `:critical-threshold` |
| `:core/context-compaction` (`ailh-context`) | `:core-base`, `:core-context` | `:context-compaction`, `:context-spill`, context keys `:ailh-context/context-compaction` and `:ailh-context/context-spill` | `:keep-recent-turns`, `:keep-recent-events`, `:prune-tool-results-p`, `:keep-recent-tool-results`, `:max-summary-chars`, `:summary-prefix`, `:spill-max-inline-bytes`, `:spill-preview-bytes`, `:spill-enabled-p` |
| `:core/context-artifacts` (`ailh-context`) | `:core-base`, `:core-context` | `:context-artifacts`, context `:ailh-context/context-artifacts` | — (requires `:content-store` and `:context-spill` services) |
| `:core/context` (`ailh-context-bridge`) | `:core-base`, `:core-context` | `:context-controller`, context `:ailh-context/context-controller` | `:model` (required `:context-budgets`, `:context-compaction`, `:context-spill`, `:content-store` services) |
| `:core/model-gateway` (`ailh-llm`) | `:core-base`, `:core-model`, `:core-providers` | `:model-gateway`, `:provider-registry`, context keys `:ailh-llm/model-gateway` and `:ailh-llm/provider-registry`, legacy runtime `:model-gateway` bridge | `:name`, `:max-prompt-tokens`, `:max-total-tokens`, `:default-timeout`, `:request-validation`, `:budget-middleware`, `:telemetry-middleware` |
| `:provider/deepseek`, `:provider/openai-compatible` (`ailh-llm-providers`) | `:core-providers` | register into `:provider-registry` (required service injection) | provider id/base URL/endpoint/model/timeouts/credential env/default max tokens/replace-provider and API-specific keys |
| `:core/content-store` (`ailh-content`) | `:core-base`, `:core-context`, `:core-storage` | `:content-store`, `:ailh-content/content-store`, runtime `:content-store` bridge | — (resolves `:content-store-backend`) |
| `:provider/content-memory`, `:provider/content-file` (`ailh-content`) | `:core-base`, `:core-context`, `:core-storage` | `:content-store-backend` | `:directory` (file provider only) |
| `:core/attachment-store` (`ailh-content`) | `:core-base`, `:core-context`, `:core-storage` | `:attachment-store`, `:ailh-content/attachment-store`, runtime `:attachment-store` bridge | — (resolves `:attachment-store-backend`) |
| `:provider/attachment-memory`, `:provider/attachment-file` (`ailh-content`) | `:core-base`, `:core-context`, `:core-storage` | `:attachment-store-backend` | `:directory` (file provider only) |
| `:core/session` (`ailh-session`) | `:core-base`, `:core-storage` | `:session-persistence`, `:session-backend`, context keys `:ailh-session/service` and `:ailh-session/backend` | — (resolves `:session-backend-provider`) |
| `:provider/session-memory`, `:provider/session-file` (`ailh-session`) | `:core-base`, `:core-storage` | `:session-backend-provider` (protected) | `:directory`, `:checksum-p` (file provider only) |
| `:core/persistence` (`ailh-persistence`) | `:core-base`, `:core-storage` | `:persistence-service`, context key `:ailh-persistence/service` | — (resolves `:persistence-backend-provider`) |
| `:provider/persistence-memory`, `:provider/persistence-file` (`ailh-persistence`) | `:core-base`, `:core-storage` | `:persistence-backend-provider` (protected) | `:directory` (file provider only) |
| `:core/security-manager` (`ailh-security`) | `:core-base`, `:core-tools`, `:core-execution` | `:security-manager`, `:security-policy`, `:policy-service`, `:policy`, `:capability-service`, `:capability-token`, `:approval-service`, `:approval`, `:audit-service`, `:security-audit` (protected), context `:ailh-security/manager`, runtime `:security-manager` bridge | `:manager-name`, `:audit-max-records`, `:approval-policy`, `:approval-timeout` |
| `:core/execution-usage-ledger` (`ailh-execution-core`) | `:core-base`, `:core-tools`, `:core-execution` | `:execution-usage-ledger` (protected), context `:ailh-execution-core/usage-ledger` | `:limits`, `:default-limits`, `:max-records` |
| `:core/execution-service` (`ailh-execution-core`) | `:core-base`, `:core-tools`, `:core-execution` | `:execution-service` (protected), context `:ailh-execution-core/service`, runtime `:execution-service` bridge | `:name`, `:approval-policy`, `:approval-timeout` |
| `:provider/execution-local-process`, `:provider/execution-terminal`, `:provider/execution-browser`, `:provider/execution-computer`, `:provider/execution-worktree` (`ailh-execution-adapters`) | `:core-base`, `:core-tools`, `:core-execution` | corresponding protected `:execution-backend-*` contract | — (required `:execution-service` injection) |
| `:core/execution` (`ailh-execution-adapters`) | `:core-base`, `:core-tools`, `:core-execution` | `:execution` (protected), runtime `:execution` bridge | `:workspace-root`, `:workspace-directory` |
| `:core/tool-registry` (`ailh-tools`) | `:core-base`, `:core-tools` | `:tool-registry`, context `:ailh-runtime/tool-registry` (plus runtime `:tool-registry` bridge), kernel root-scope `:TOOL` attachment | — |
| `:core/tool-executor` (`ailh-tools`) | `:core-base`, `:core-tools` | `:tool-executor`, context `:ailh-runtime/tool-executor` (plus runtime `:tool-executor` bridge) | `:approval-policy`, `:sandbox-mode`, `:workspace-root`, `:additional-roots`, `:allow-network-p`, `:timeout`, `:max-attempts` |
| `:core/builtin-tools` (`ailh-builtins`) | `:core-tools` | `:builtin-tools`, context `:ailh-builtins/builtin-tools`; scoped `:TOOL` contributions | `:workspace-root`, `:workspace-directory`, `:additional-roots`, `:shell-executable`, `:auto-register-p` |
| `:core/mcp` (`ailh-integrations`) | `:core-integrations` | `:mcp-manager`, context `:ailh-integrations/mcp-manager`; root-scoped MCP tool/prompt contributions | `:servers`, `:start-p` |
| `:core/lsp` (`ailh-integrations`) | `:core-integrations` | `:lsp-manager`, context `:ailh-integrations/lsp-manager`; root-scoped LSP tool contributions | `:servers`, `:start-p` |
| `:core/agent-registry` (`ailh-agent-lifecycle`) | `:core-base` | `:agent-registry`, context `:ailh-agent-lifecycle/agent-registry` | — |
| `:core/agent-loop` (`ailh-agent`) | `:core-base` | `:agent-loop`, context `:ailh-agent/agent-loop`, `agent-loop`/`default-agent-loop` protocol service | `:default-max-turns` |
| `:core/agent-manager` (`ailh-agent-lifecycle`) | `:core-base` | `:agent-manager`, context `:ailh-runtime/agent-manager` plus runtime `:agent-manager` bridge; lifecycle/pause/resume/checkpoint/recovery operations | `:runtime-id`, `:persist-p` |

AP3-02 preserved the original ten `:core-base` rows at delivery; AP4-01 extends
`:core-base` to sixteen rows by replacing the content/attachment descriptors
with domain core plugins and adding the memory storage provider plugins plus
session/persistence core plugins and providers. AP4-02 extends `:core-base` to
twenty-two rows by adding the protected execution usage ledger, execution
backend provider plugins, and domain security/execution plugins. AP4-03 extends
`:core-base` to twenty-seven rows and `:core-context` to ten rows with the
prompt registry, workspace instructions, context budgets, compaction/spill,
context artifacts, and context controller plugins. AP4-04 keeps `:core-base`
at twenty-seven rows, expands `:core-tools` to eleven rows with
`:core/builtin-tools`, and adds the opt-in `:core-integrations` bundle
(`:core/mcp`, `:core/lsp`). AP4-05 expands `:core-base` to twenty-nine rows
with `:core/agent-registry` and `:core/agent-loop`, moving the existing
`:core/agent-manager` descriptor to the real lifecycle plugin; AP4-06 keeps
`:core-base` at twenty-nine rows and grows the catalog to 44 descriptors with
the workflow, scheduler, subagent-manager, and orchestration runtime plugins.
The opt-in
`:core-storage` bundle assembles the storage subset, while `:core-observability`,
`:core-skills`, `:core-orchestration`, and `:core-providers` remain opt-in.
`:core-orchestration` includes the security/execution/tool dependencies plus
the skills, workflow, scheduler, subagent-manager, and orchestration runtime
rows. :core-tools and
`:core-execution` include the ledger, execution service, backend providers, and
`:core/execution` so they start without missing required services. Existing
profiles without explicit plugin rows receive the expanded default rows;
profiles can disable or replace rows (`:provider/content-memory` →
`:provider/content-file`, `:provider/execution-*`, `:core/context`, etc.) with
`:replace t`. Twenty-three contracts are protected (security, policy, approval,
capability, audit, execution, execution-service, execution-usage-ledger,
execution backend providers, and session/persistence); the context services are
replaceable core services. The service-contract inventory now contains 55
contracts (55 active, 0 reserved, 0 planned). Plugin scopes dispose context
bindings, backend registrations, and service publications on stop/rollback;
health and structured diagnostics report the started service/provider identity.
Profile-composed runtime assembly resolves `:model-gateway`, `:content-store`,
`:attachment-store`, `:security-manager`, `:execution-service`, `:execution`,
`:prompt-registry`, `:tool-registry`, `:tool-executor`, `:agent-manager`,
context budget/compaction/spill, agent loop/manager, MCP/LSP managers, and
skill catalog/workflow registry/subagent manager/orchestration runtime through
these kernel service contracts without reverse dependencies. Transitional
runtime capability registries/bridges were removed under ADR-0184; programmatic
`make-runtime` without a service registry uses reviewed direct defaults
(`src/runtime/defaults.lisp`, AP6-05 allowlist).

## 3. Consumer and implementation boundary rules

1. **Interface ownership is explicit.** Every contract names one
   `:owner-system` and one `:interface-system`; both must exist as loaded
   packages/ASDF systems. Contract owners should move implementation details
   behind the interface while preserving existing service IDs, versions, and
   context keys.
2. **Consumers depend only on interfaces.** A system listed in
   `:consumer-systems` must directly depend on `:interface-system`. It must not
   directly depend on any `:implementation-systems` entry.
3. **No capability may import concrete implementations.** For every contract,
   production protocol-role and core-role packages may not import any
   `:implementation-systems` package (`ailh-execution-adapters` for `:execution`,
   `ailh-llm-providers` for `:model-gateway`, `ailh-context-bridge` for
   `:context-controller`).
4. **Host composition exceptions are explicit.** Transitional host packages
   (`ailh-runtime`, `ailh-services`) that wire concrete providers during
   composition are recorded in `:composition-systems`, must have host role,
   and are not listed as capability consumers. They must be removed as part of
   AP5-01/AP5-04. AP5-02 routes concrete capability/provider consumption
   through `ailh-application` as a normal consumer, leaving only remaining
   composition exceptions for AP5-01/AP5-04 cutover. A declared consumer that is
   also an implementation is rejected.
5. **Service dependency graph is acyclic.** Required/optional service IDs must
   exist, cannot reference themselves or duplicate/conflict between
   required/optional lists, and the dependency graph must contain no cycles.
6. **Protected contracts stay protected.** Every contract in
   `+protected-service-contracts+` must exist with matching ID, version,
   category, and required permission; protected inventory entries must declare
   `:protected t` and a permission. External replacement still requires
   explicit profile `:trusted-plugins` authorization (AP2-05).

## 4. Architecture guard behavior

`./scripts/check-all-plugin-boundaries.sh` now reads
`docs/service-contracts.sexp` (when present) and fails closed on:

- duplicate/missing/unknown contract fields, invalid IDs/versions/status/kind,
  invalid owner/interface/implementation/consumer/composition system names;
- service dependency self-references, unknown dependency IDs, required/optional
  conflicts, duplicate dependencies, and service dependency cycles;
- protected metadata inconsistencies;
- consumer systems that do not depend on the interface system;
- any consumer or protocol/core package edge to a declared concrete
  implementation system;
- non-host composition systems;
- existing package/manifest boundary violations and cycles.

The report prints the contract count/status summary and contract dependency
cycle status; seeded fixtures in
`t/architecture/all-plugin-boundary-tests.lisp` cover implementation-edge,
interface-edge, and cycle rejection.
