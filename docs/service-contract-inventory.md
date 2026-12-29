# All-Plugin Service Contract Inventory

This document is the All-Plugin service contract inventory. It audits service
IDs, contract versions, interface/system ownership, provider/implementation
systems, event names, required/optional service dependencies, and consumer
dependencies.

The canonical source data is the service contract catalog in
`src/boot/service-contract-catalog-core.lisp`,
`src/boot/service-contract-catalog-runtime.lisp`,
`src/boot/service-contract-catalog-platform.lisp`, and
`src/boot/service-contract-catalog.lisp`, combined with built-in plugin
descriptors and protected-contract definitions. The machine-readable artifact
[`docs/service-contracts.sexp`](service-contracts.sexp) is generated from that
catalog by `./scripts/contract-matrix.sh --write`; never edit it by hand, and
verify drift with `./scripts/contract-matrix.sh --check`.
`scripts/all-plugin-boundary-check.lisp` (run through
`./scripts/check-all-plugin-boundaries.sh`) and
`t/architecture/service-contract-tests.lisp` cross-check the generated artifact
and source catalog against runtime capabilities, built-in core descriptors,
protected contracts, host mode service resolution, and the reference
`:hello/greeting` plugin.

Related documents:

- [Architecture](architecture.md)
- [All-Plugin System and Contract Inventory](all-plugin-system-inventory.md)
- [All-Plugin Compatibility Matrix](all-plugin-compatibility-matrix.md)
- [Generated Contract and Event Matrix](contract-matrix.md)
- [Cross-Domain Contract Inventory](contract-inventory.md)
- [Developer Guide](developer-guide.md)
- [RFC-0008: Plugin Packaging and Plugin Manager](rfcs/RFC-0008-plugin-lifecycle.md)

## 1. Contract model

Every contract entry in `docs/service-contracts.sexp` has these fields:

| Field | Meaning |
| --- | --- |
| `:id` | Unique keyword service identifier used in kernel services, manifests, and runtime capabilities. |
| `:contract-version` | Dotted numeric service contract version (`"1.0"`; compatibility follows `service-contract-version-compatible-p`). Kernel plugin descriptors/manifests spell this entry as `:version` inside `:service-contracts`; protected and host contracts use `:contract-version`. |
| `:status` | `:active` (currently registered/resolved), `:reserved` (protected contract registered for a future provider), or `:planned` (planned contract). |
| `:kind` | `:core-service`, `:host-service`, or `:reference-service`. |
| `:category` / `:protected` / `:permissions` | Protected-service metadata copied from `src/boot/service-protection.lisp`; non-protected contracts have `:protected nil` and empty permissions. |
| `:owner-system` | System that owns the contract definition/registration and service ID. |
| `:interface-system` | Protocol/interface system consumers may depend on. |
| `:implementation-systems` | Additional concrete provider/adapter systems that consumers must not import; empty when the implementation and interface are not split yet. |
| `:provider-plugin` | Primary providing built-in core plugin, reference plugin, or `nil` for host-provided services. |
| `:provider-plugins` | Optional additive list of all provider plugins for replaceable-provider contracts (for example memory/file storage backends); must include `:provider-plugin`. |
| `:required-services` / `:optional-services` | Service contract IDs required or optional for this service. |
| `:consumer-systems` | Systems that consume the interface contract; they must depend on `:interface-system` and must not depend on any `:implementation-systems`. |
| `:composition-systems` | Host/application systems allowed to wire concrete providers during host composition; they must be host-role systems. |
| `:events` | Typed event names observed/emitted for the contract lifecycle. |
| `:notes` | Ownership and lifecycle notes. |

Canonical service lifecycle typed events are
`:kernel/service-available`, `:kernel/service-unavailable`, and
`:kernel/service-rebound`. Service registry lifecycle states are
`Registered -> Initialized -> Available -> Unavailable -> Unregistered` with
`Failed` when validation, activation, or execution cannot proceed safely; only
`Available` services resolve. Required/optional dependency declarations support
contract/min/max version constraints, cycle detection, consumer-impact
analysis, and controlled fail-safe replacement. Active provider replacement
stops and restarts affected required/optional service consumers around the
provider swap; declared injections are tracked by kernel service handles that
resolve live provider values and report provider identity/generation. Kernel lifecycle observer event types are
`:registered`, `:initialized`, `:waiting`, `:started`, `:degraded`,
`:stopped`, `:failed`, and `:unregistered`. The same lifecycle transitions are
published through the RFC-0004 Event Dispatcher as typed `:plugin/<state>`
events (such as `:plugin/registered`, `:plugin/activated`, `:plugin/stopped`,
`:plugin/failed`) with bootstrap event-catalog payload contracts. The reference
plugin additionally emits `:hello/greet`; see its `plugin.sexp` and README.

## 2. Finalized service contracts

`C` = common service events (`:kernel/service-available`,
`:kernel/service-unavailable`, `:kernel/service-rebound`).
Dependencies are service IDs.

<!-- generated-service-contracts:start -->
| Service ID | Version / status | Owner / interface system | Provider plugin / implementation systems | Required / optional services | Protected | Consumers |
| --- | --- | --- | --- | --- | --- | --- |
| `:prompt-registry` | `1.0` active | `ailh-context` / `ailh-context` | `:core/prompt-registry` / — | — / — | No | `ailh-application`, `ailh-context-bridge`, `ailh-integrations`, `ailh-services` (`C`) |
| `:workspace-instructions` | `1.0` active | `ailh-context` / `ailh-context` | `:core/workspace-instructions` / — | — / — | No | `ailh-services` (`C`) |
| `:context-budgets` | `1.0` active | `ailh-context` / `ailh-context` | `:core/context-budgets` / — | — / — | No | `ailh-context-bridge`, `ailh-services` (`C`) |
| `:context-compaction` | `1.0` active | `ailh-context` / `ailh-context` | `:core/context-compaction` / — | — / — | No | `ailh-context-bridge`, `ailh-services` (`C`) |
| `:context-spill` | `1.0` active | `ailh-context` / `ailh-context` | `:core/context-compaction` / — | — / — | No | `ailh-context-bridge`, `ailh-services` (`C`) |
| `:content-store` | `1.0` active | `ailh-content` / `ailh-content` | `:core/content-store` / — | `:content-store-backend` / — | No | `ailh-application`, `ailh-builtins`, `ailh-context`, `ailh-context-bridge`, `ailh-services` (`C`) |
| `:content-store-backend` | `1.0` active | `ailh-content` / `ailh-content` | `:provider/content-memory`, `:provider/content-file` / — | — / — | No | provider-only replacement contract |
| `:attachment-store` | `1.0` active | `ailh-content` / `ailh-content` | `:core/attachment-store` / — | `:attachment-store-backend` / — | No | `ailh-application`, `ailh-builtins`, `ailh-context`, `ailh-services` (`C`) |
| `:attachment-store-backend` | `1.0` active | `ailh-content` / `ailh-content` | `:provider/attachment-memory`, `:provider/attachment-file` / — | — / — | No | provider-only replacement contract |
| `:security-manager` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | — / — | Yes (`:security`) | `ailh-execution-core`, `ailh-orchestration`, `ailh-services`, `ailh-tools`, `ailh-workflow` (`C`) |
| `:security-policy` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | — / — | Yes (`:policy`) | `ailh-execution-core`, `ailh-orchestration`, `ailh-services`, `ailh-tools`, `ailh-workflow` (`C`) |
| `:approval-service` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | `:security-manager` / — | Yes (`:approval`) | `ailh-execution-core`, `ailh-tools` (`C`) |
| `:capability-service` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | `:security-manager` / — | Yes (`:security`) | `ailh-execution-core`, `ailh-services`, `ailh-tools` (`C`) |
| `:audit-service` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | `:security-manager` / — | Yes (`:security`) | `ailh-execution-core`, `ailh-services`, `ailh-tools` (`C`) |
| `:security-pipeline` | `1.0` active | `ailh-security` / `ailh-security` | `:core/security-manager` / — | `:security-manager` / — | Yes (`:security`) | `ailh-execution-core`, `ailh-tools`, `ailh-workflow` (`C`) |
| `:identity-service` | `1.0` active | `ailh-identity` / `ailh-identity` | `:core/identity` / — | — / `:security-manager`, `:security-pipeline`, `:persistence-service` | Yes (`:identity`) | provider-only replacement contract |
| `:tenant-service` | `1.0` active | `ailh-identity` / `ailh-identity` | `:core/identity` / — | — / `:security-manager`, `:persistence-service` | Yes (`:tenant`) | provider-only replacement contract |
| `:delegation-service` | `1.0` active | `ailh-identity` / `ailh-identity` | `:core/identity` / — | — / `:security-manager`, `:capability-service`, `:persistence-service` | Yes (`:delegation`) | provider-only replacement contract |
| `:trust-service` | `1.0` active | `ailh-identity` / `ailh-identity` | `:core/identity` / — | — / `:security-manager`, `:persistence-service` | Yes (`:trust`) | provider-only replacement contract |
| `:federation-service` | `1.0` active | `ailh-identity` / `ailh-identity` | `:core/identity` / — | — / `:identity-service`, `:trust-service`, `:persistence-service` | Yes (`:federation`) | provider-only replacement contract |
| `:execution-service` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:core/execution-service` / — | `:security-manager`, `:security-pipeline`, `:execution-usage-ledger` / — | Yes (`:execution`) | `ailh-builtins`, `ailh-orchestration`, `ailh-services`, `ailh-tools` (`C`) |
| `:execution-backend-registry` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:core/execution-service` / — | — / — | Yes (`:execution`) | provider-only replacement contract |
| `:execution` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:core/execution` / `ailh-execution-adapters` | `:execution-service`, `:security-manager` / `:execution-backend-local-process`, `:execution-backend-terminal`, `:execution-backend-browser`, `:execution-backend-computer`, `:execution-backend-worktree`, `:browser-adapter`, `:computer-use-adapter` | Yes (`:execution`) | `ailh-builtins`, `ailh-tools` (`C`) |
| `:execution-usage-ledger` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:core/execution-usage-ledger` / — | — / — | Yes (`:execution`) | provider-only replacement contract |
| `:execution-backend-local-process` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:provider/execution-local-process` / `ailh-execution-adapters` | `:execution-service` / — | Yes (`:execution`) | provider-only replacement contract |
| `:example/service` | `1.0` active | `ailh-example` / `ailh-example` | `:core/example` / — | — / — | No | provider-only replacement contract |
| `:execution-backend-terminal` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:provider/execution-terminal` / `ailh-execution-adapters` | `:execution-service` / — | Yes (`:execution`) | provider-only replacement contract |
| `:execution-backend-browser` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:provider/execution-browser` / `ailh-execution-adapters` | `:execution-service` / — | Yes (`:execution`) | provider-only replacement contract |
| `:execution-backend-computer` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:provider/execution-computer` / `ailh-execution-adapters` | `:execution-service` / — | Yes (`:execution`) | provider-only replacement contract |
| `:execution-backend-worktree` | `1.0` active | `ailh-execution-core` / `ailh-execution-core` | `:provider/execution-worktree` / `ailh-execution-adapters` | `:execution-service` / — | Yes (`:execution`) | provider-only replacement contract |
| `:browser-adapter` | `1.0` active | `ailh-execution-adapters` / `ailh-execution-adapters` | `:provider/browser-adapter` / — | — / — | Yes (`:execution`) | provider-only replacement contract |
| `:computer-use-adapter` | `1.0` active | `ailh-execution-adapters` / `ailh-execution-adapters` | `:provider/computer-use-adapter` / — | — / — | Yes (`:execution`) | provider-only replacement contract |
| `:tool-registry` | `1.0` active | `ailh-tools` / `ailh-tools` | `:core/tool-registry` / — | — / — | No | `ailh-agent-runtime`, `ailh-builtins`, `ailh-control`, `ailh-integrations`, `ailh-orchestration`, `ailh-orchestration-runtime`, `ailh-services`, `ailh-skills` (`C`) |
| `:tool-provider-registry` | `1.0` active | `ailh-tools` / `ailh-tools` | `:core/tool-registry` / — | — / — | No | `ailh-skills` (`C`) |
| `:tool-executor` | `1.0` active | `ailh-tools` / `ailh-tools` | `:core/tool-executor` / — | `:tool-registry`, `:security-manager`, `:security-pipeline`, `:execution-service` / `:tool-approval-provider`, `:question-provider` | No | `ailh-agent-runtime`, `ailh-builtins`, `ailh-control`, `ailh-integrations`, `ailh-orchestration`, `ailh-orchestration-runtime`, `ailh-services`, `ailh-skills` (`C`) |
| `:tool-approval-provider` | `1.0` active | `ailh-tools` / `ailh-tools` | `:provider/tool-approval-provider` / — | — / — | No | provider-only replacement contract |
| `:question-provider` | `1.0` active | `ailh-tools` / `ailh-tools` | `:provider/question-provider` / — | — / — | No | provider-only replacement contract |
| `:builtin-tools` | `1.0` active | `ailh-builtins` / `ailh-builtins` | `:core/builtin-tools` / — | `:tool-registry`, `:tool-executor`, `:content-store`, `:attachment-store` / `:execution` | No | `ailh-services` (`C`) |
| `:mcp-manager` | `1.0` active | `ailh-integrations` / `ailh-integrations` | `:core/mcp` / — | `:tool-registry`, `:tool-executor` / `:prompt-registry` | No | `ailh-services` (`C`) |
| `:lsp-manager` | `1.0` active | `ailh-integrations` / `ailh-integrations` | `:core/lsp` / — | `:tool-registry`, `:tool-executor` / — | No | `ailh-services` (`C`) |
| `:model-gateway` | `1.0` active | `ailh-llm` / `ailh-llm` | `:core/model-gateway` / `ailh-llm-providers` | — / `:provider-registry` | Yes (`:policy`) | `ailh-agent-codec`, `ailh-agent-runtime`, `ailh-content`, `ailh-context`, `ailh-context-bridge`, `ailh-control`, `ailh-orchestration`, `ailh-services`, `ailh-session`, `ailh-skills`, `ailh-workflow` (`C`) |
| `:provider-registry` | `1.0` active | `ailh-llm` / `ailh-llm` | `:core/model-gateway` / — | — / — | No | `ailh-application`, `ailh-llm-providers`, `ailh-orchestration`, `ailh-services` (`C`) |
| `:credential-provider` | `1.0` active | `ailh-llm-providers` / `ailh-llm-providers` | `:core/credential-provider` / — | — / — | No | provider-only replacement contract |
| `:agent-registry` | `1.0` active | `ailh-agent-runtime` / `ailh-agent-runtime` | `:core/agent-registry` / — | — / — | No | `ailh-agent-runtime`, `ailh-services` (`C`) |
| `:agent-loop` | `1.0` active | `ailh-agent-runtime` / `ailh-agent-runtime` | `:core/agent-loop` / — | — / — | No | `ailh-agent-runtime`, `ailh-orchestration`, `ailh-services` (`C`) |
| `:run-manager` | `1.0` active | `ailh-agent-protocol` / `ailh-agent-protocol` | `:core/run-manager` / — | `:agent-registry`, `:agent-loop` / `:persistence-service` | No | `ailh-services` (`C`) |
| `:workspace-service` | `1.0` active | `ailh-workspace` / `ailh-workspace` | `:core/workspace` / — | — / — | No | provider-only replacement contract |
| `:task-service` | `1.0` active | `ailh-task` / `ailh-task` | `:core/task` / — | — / — | No | provider-only replacement contract |
| `:artifact-service` | `1.0` active | `ailh-content` / `ailh-content` | `:core/content-store` / — | — / `:content-store` | No | provider-only replacement contract |
| `:memory-service` | `1.0` active | `ailh-memory` / `ailh-memory` | `:core/memory` / — | — / `:security-manager`, `:persistence-service` | No | provider-only replacement contract |
| `:context-controller` | `1.0` active | `ailh-agent-protocol` / `ailh-agent-protocol` | `:core/context` / `ailh-context-bridge` | `:context-budgets`, `:context-compaction`, `:context-spill`, `:content-store` / — | No | `ailh-agent-runtime`, `ailh-services` (`C`) |
| `:session-persistence` | `1.0` active | `ailh-session` / `ailh-session` | `:core/session` / — | `:session-backend-provider` / `:persistence-service` | Yes (`:session-persistence`) | `ailh-application`, `ailh-control`, `ailh-observability`, `ailh-orchestration`, `ailh-orchestration-runtime`, `ailh-services`, `ailh-skills`, `ailh-workflow` (`C`) |
| `:session-backend` | `1.0` active | `ailh-session` / `ailh-session` | `:core/session` / — | `:session-backend-provider` / — | Yes (`:session-persistence`) | `ailh-application`, `ailh-control`, `ailh-orchestration`, `ailh-orchestration-runtime`, `ailh-services` (`C`) |
| `:session-backend-provider` | `1.0` active | `ailh-session` / `ailh-session` | `:provider/session-memory`, `:provider/session-file` / — | — / — | Yes (`:session-persistence`) | provider-only replacement contract |
| `:persistence-service` | `1.0` active | `ailh-persistence` / `ailh-persistence` | `:core/persistence` / — | `:persistence-backend-provider` / — | Yes (`:session-persistence`) | `ailh-agent-runtime`, `ailh-orchestration`, `ailh-session`, `ailh-workflow` (`C`) |
| `:persistence-backend-provider` | `1.0` active | `ailh-persistence` / `ailh-persistence` | `:provider/persistence-memory`, `:provider/persistence-file`, `:provider/persistence-postgres`, `:provider/persistence-sqlite` / — | — / — | Yes (`:session-persistence`) | provider-only replacement contract |
| `:observability-hooks` | `1.0` active | `ailh-observability` / `ailh-observability` | `:core/observability` / — | — / `:session-persistence` | No | `ailh-application` (`C`) |
| `:skill-registry` | `1.0` active | `ailh-skills` / `ailh-skills` | `:core/skills` / — | — / — | No | `ailh-orchestration-runtime`, `ailh-services`, `ailh-workflow` (`C`) |
| `:skill-catalog` | `1.0` active | `ailh-skills` / `ailh-skills` | `:core/skills` / — | — / — | No | `ailh-orchestration-runtime` (`C`) |
| `:workflow-registry` | `1.0` active | `ailh-workflow` / `ailh-workflow` | `:core/workflow` / — | — / — | No | `ailh-orchestration-runtime`, `ailh-services` (`C`) |
| `:workflow-service` | `1.0` active | `ailh-workflow` / `ailh-workflow` | `:core/workflow` / — | — / `:task-service`, `:security-manager`, `:security-pipeline`, `:skill-registry` | No | `ailh-orchestration-runtime`, `ailh-services` (`C`) |
| `:orchestration-scheduler` | `1.0` active | `ailh-orchestration` / `ailh-orchestration` | `:core/orchestration-scheduler` / — | — / — | No | provider-only replacement contract |
| `:subagent-manager` | `1.0` active | `ailh-orchestration` / `ailh-orchestration` | `:core/subagent-manager` / — | `:agent-loop` / `:session-persistence` | No | `ailh-orchestration-runtime`, `ailh-services` (`C`) |
| `:orchestration-runtime` | `1.0` active | `ailh-orchestration-runtime-protocol` / `ailh-orchestration-runtime-protocol` | `:core/orchestration` / `ailh-orchestration-runtime` | `:tool-registry`, `:tool-executor`, `:skill-registry`, `:skill-catalog`, `:workflow-registry`, `:subagent-manager` / `:session-persistence` | No | `ailh-application`, `ailh-control`, `ailh-services` (`C`) |
| `:host/control-plane` | `1.0` active | `ailh-services` / `ailh-control` | host-provided / — | — / — | No | `ailh-services` (`C`) |
| `:host/session-backend` | `1.0` active | `ailh-services` / `ailh-session` | host-provided / — | — / — | No | — (composition: `ailh-services`) |
| `:host/runtime` | `1.0` active | `ailh-services` / `ailh-services` | host-provided / — | — / — | No | `ailh-services` (`C`) |
| `:host/control-host-factory` | `1.0` active | `ailh-services` / `ailh-control` | host-provided / — | `:host/control-plane`, `:host/session-backend`, `:host/runtime` / — | No | `ailh-services` (`C`) |
| `:hello/greeting` | `1.0` active | `ailh-plugin-hello` / `ailh-plugin-hello` | `:hello` / — | — / — | No | reference only (`C`) |
<!-- generated-service-contracts:end -->

## 2.1 Built-in core plugin activation

Built-in core plugins are registered in `ailh-boot`'s core catalog and
documented in [Core Plugin Template](core-plugin-template.md). They publish
observability hooks, skills, workflow, orchestration scheduler/subagent
manager/runtime, context services, model gateway/providers, content/attachment
stores and `:artifact-service`, session/persistence services, protected
security/execution services and backend providers, tool registry/executor,
built-in tools, MCP/LSP managers, agent registry/loop/manager/run-manager
services, and RFC-0010 workspace/task domain services. The plugins preserve
scoped contributions, plugin-tree bundle gating, and plugin lifecycle cleanup.

| Core plugin | Built-in bundle | Services | Config spec keys |
| --- | --- | --- | --- |
| `:core/observability` (`ailh-observability`) | `:core-observability` | `:observability-hooks` | `:service-name`, `:provenance-enabled`, `:cost-enabled`, `:otlp-endpoint` |
| `:core/skills` (`ailh-skills`) | `:core-skills`, `:core-orchestration` | `:skill-registry`, `:skill-catalog` | `:skill-directories`, `:layer-name`, `:priority` |
| `:core/workflow` (`ailh-workflow`) | `:core-orchestration` | `:workflow-registry` | `:workflow-directories` |
| `:core/orchestration-scheduler` (`ailh-orchestration`) | `:core-orchestration` | `:orchestration-scheduler` | `:max-concurrent`, `:policy` |
| `:core/subagent-manager` (`ailh-orchestration`) | `:core-orchestration` | `:subagent-manager` | `:max-active-subagents`, `:max-depth` (requires `:agent-loop`; optional `:session-persistence`) |
| `:core/orchestration` (`ailh-orchestration-runtime`) | `:core-orchestration` | `:orchestration-runtime` | `:register-tools-p` (requires `:tool-registry`, `:tool-executor`, `:skill-registry`, `:skill-catalog`, `:workflow-registry`, `:subagent-manager`; optional `:session-persistence`) |
| `:core/prompt-registry` (`ailh-context`) | `:core-base`, `:core-context` | `:prompt-registry`; kernel root-scope attachment for `:prompt` contributions | — |
| `:core/workspace-instructions` (`ailh-context`) | `:core-base`, `:core-context` | `:workspace-instructions` | `:root`, `:directory`, `:filenames`, `:max-file-bytes`, `:max-total-bytes`, `:role` |
| `:core/context-budgets` (`ailh-context`) | `:core-base`, `:core-context` | `:context-budgets` | `:context-window`, `:output-reserve`, `:pressure-threshold`, `:critical-threshold` |
| `:core/context-compaction` (`ailh-context`) | `:core-base`, `:core-context` | `:context-compaction`, `:context-spill` | `:keep-recent-turns`, `:keep-recent-events`, `:prune-tool-results-p`, `:keep-recent-tool-results`, `:max-summary-chars`, `:summary-prefix`, `:spill-max-inline-bytes`, `:spill-preview-bytes`, `:spill-enabled-p` |
| `:core/context` (`ailh-context-bridge`) | `:core-base`, `:core-context` | `:context-controller` | `:model` (required `:context-budgets`, `:context-compaction`, `:context-spill`, `:content-store` services; provides per-agent controllers through `context-controller-for-run`) |
| `:core/model-gateway` (`ailh-llm`) | `:core-base`, `:core-model`, `:core-providers` | `:model-gateway`, `:provider-registry` | `:name`, `:max-prompt-tokens`, `:max-total-tokens`, `:default-timeout`, `:request-validation`, `:access-policy-middleware`, `:token-estimate-middleware`, `:budget-middleware`, `:telemetry-middleware` |
| `:core/credential-provider` (`ailh-llm-providers`) | `:core-base`, `:core-providers` | `:credential-provider` | — (environment credential provider by default) |
| `:provider/deepseek`, `:provider/openai-compatible`, `:provider/anthropic`, `:provider/gemini` (`ailh-llm-providers`) | `:core-providers` | register into `:provider-registry` (required service injection); optional `:credential-provider` service injection | provider id/base URL/endpoint/model/timeouts/credential env or credential name/default max tokens/replace-provider and API-specific keys |
| `:core/content-store` (`ailh-content`) | `:core-base`, `:core-context`, `:core-storage` | `:content-store`, `:artifact-service` (artifact metadata/version/provenance over content store) | — (resolves `:content-store-backend`) |
| `:provider/content-memory`, `:provider/content-file` (`ailh-content`) | `:core-base`, `:core-context`, `:core-storage` | `:content-store-backend` | `:directory` (file provider only) |
| `:core/attachment-store` (`ailh-content`) | `:core-base`, `:core-context`, `:core-storage` | `:attachment-store` | — (resolves `:attachment-store-backend`) |
| `:provider/attachment-memory`, `:provider/attachment-file` (`ailh-content`) | `:core-base`, `:core-context`, `:core-storage` | `:attachment-store-backend` | `:directory` (file provider only) |
| `:core/session` (`ailh-session`) | `:core-base`, `:core-storage` | `:session-persistence`, `:session-backend` | — (resolves `:session-backend-provider`) |
| `:provider/session-memory`, `:provider/session-file` (`ailh-session`) | `:core-base`, `:core-storage` | `:session-backend-provider` (protected) | `:directory`, `:checksum-p` (file provider only) |
| `:core/persistence` (`ailh-persistence`) | `:core-base`, `:core-storage` | `:persistence-service` | — (resolves `:persistence-backend-provider`) |
| `:provider/persistence-memory`, `:provider/persistence-file` (`ailh-persistence`) | `:core-base`, `:core-storage` | `:persistence-backend-provider` (protected) | `:directory` (file provider only) |
| `:provider/persistence-postgres` (`ailh-persistence-postgres`) | provider replacement row (no default bundle) | `:persistence-backend-provider` (protected, initial relational provider) | `:host`, `:port`, `:database-name`, `:username`, `:password-env`, `:sslmode`, `:connect-timeout` |
| `:provider/persistence-sqlite` (`ailh-persistence-sqlite`) | provider replacement row (no default bundle) | `:persistence-backend-provider` (protected, optional relational adapter) | `:database-path`, `:busy-timeout-ms` |
| `:core/security-manager` (`ailh-security`) | `:core-base`, `:core-tools`, `:core-execution` | `:security-manager`, `:security-policy`, `:capability-service`, `:approval-service`, `:audit-service`, `:security-pipeline` (protected) | `:manager-name`, `:audit-max-records`, `:approval-policy`, `:approval-timeout` |
| `:core/execution-usage-ledger` (`ailh-execution-core`) | `:core-base`, `:core-tools`, `:core-execution` | `:execution-usage-ledger` (protected) | `:limits`, `:default-limits`, `:max-records` |
| `:core/execution-service` (`ailh-execution-core`) | `:core-base`, `:core-tools`, `:core-execution` | `:execution-service`, `:execution-backend-registry` (protected) | `:name`, `:approval-policy`, `:approval-timeout`, `:idempotency-max-records` |
| `:provider/execution-local-process`, `:provider/execution-terminal`, `:provider/execution-browser`, `:provider/execution-computer`, `:provider/execution-worktree` (`ailh-execution-adapters`) | `:core-base`, `:core-tools`, `:core-execution` | corresponding protected `:execution-backend-*` contract | — (required `:execution-service` injection) |
| `:core/execution` (`ailh-execution-adapters`) | `:core-base`, `:core-tools`, `:core-execution` | `:execution` (protected) | `:workspace-root`, `:workspace-directory`; optional `:browser-adapter`/`:computer-use-adapter` services (or constructor `:browser-adapter`/`:computer-use-adapter` injection) |
| `:provider/browser-adapter`, `:provider/computer-use-adapter` (`ailh-execution-adapters`) | `:core-base`, `:core-execution` | `:browser-adapter`, `:computer-use-adapter` (protected) | — (disabled default adapter; optional explicit `:adapter` injection) |
| `:core/tool-registry` (`ailh-tools`) | `:core-base`, `:core-tools` | `:tool-registry`; kernel root-scope `:TOOL` attachment | — |
| `:core/tool-executor` (`ailh-tools`) | `:core-base`, `:core-tools`, `:core-orchestration` | `:tool-executor` | `:approval-policy`, `:sandbox-mode`, `:workspace-root`, `:additional-roots`, `:allow-network-p`, `:timeout`, `:max-attempts`; optional `:tool-approval-provider`/`:question-provider` services |
| `:provider/tool-approval-provider`, `:provider/question-provider` (`ailh-tools`) | `:core-base`, `:core-tools`, `:core-orchestration` | `:tool-approval-provider`, `:question-provider` | — (fail-closed default hooks; optional explicit `:provider` injection; scoped context/agent overrides supported) |
| `:core/builtin-tools` (`ailh-builtins`) | `:core-tools` | `:builtin-tools`; scoped `:TOOL` contributions | `:workspace-root`, `:workspace-directory`, `:additional-roots`, `:shell-executable`, `:auto-register-p` (requires `:tool-registry`, `:tool-executor`, `:content-store`, `:attachment-store` services) |
| `:core/mcp` (`ailh-integrations`) | `:core-integrations` | `:mcp-manager`; root-scoped MCP tool/prompt contributions | `:servers`, `:start-p` |
| `:core/lsp` (`ailh-integrations`) | `:core-integrations` | `:lsp-manager`; root-scoped LSP tool contributions | `:servers`, `:start-p` |
| `:core/agent-registry` (`ailh-agent-runtime`) | `:core-base` | `:agent-registry` (RFC-0009 immutable Agent Definition registry) | — |
| `:core/agent-loop` (`ailh-agent-runtime`) | `:core-base` | `:agent-loop`, `agent-loop`/`default-agent-loop` protocol service | `:default-max-turns` |
| `:core/run-manager` (`ailh-agent-runtime`) | `:core-base` | `:run-manager` (RFC-0007 Run Manager; requires `:agent-registry` and `:agent-loop`, optional `:persistence-service`) | `:runtime-id`, `:persist-p`, `:max-concurrent-runs` |
| `:core/workspace` (`ailh-workspace`) | `:core-base` | `:workspace-service` (RFC-0010 Workspace domain) | — |
| `:core/task` (`ailh-task`) | `:core-base` | `:task-service` (RFC-0010 Task domain) | — |

Built-in core plugins are activated through the bootstrap host core catalog and
profile bundles. `:core-base` composes the default storage, session,
persistence, security, execution, context, tool, credential provider, agent
registry/loop and `:core/run-manager`, `:core/workspace`, `:core/task`,
and model gateway plugins; `:core-tools`, `:core-execution`, `:core-context`, `:core-storage`,
`:core-integrations`, `:core-observability`, `:core-skills`,
`:core-orchestration`, and `:core-providers` provide additive bundles that can
be selected alongside `:core-base`. Rows can be disabled or replaced with
profile/patch rules (`:disabled t`, `:replace t`); for example
`:provider/content-memory` can be replaced by `:provider/content-file`, and
`:provider/execution-*` rows can be replaced by alternate backend providers.

<!-- generated-service-contract-summary:start -->
The core catalog contains 57 built-in descriptors and the service contract
inventory contains 69 contracts (69 active, 0 reserved, 0 planned), including
28 protected contracts. The table above and these counts are generated from
the canonical service contract source catalog and the built-in core catalog by
`scripts/contract-matrix.sh --write`. The generated machine-readable artifact is
`docs/service-contracts.sexp`. Plugin scopes dispose backend registrations
and service publications on stop/rollback; health and structured diagnostics
report the started service/provider identity.
<!-- generated-service-contract-summary:end -->

Profile-composed runtime assembly resolves `:model-gateway`, `:content-store`,
`:attachment-store`, `:context-controller`, `:security-manager`,
`:execution-service`, `:execution`, `:prompt-registry`, `:tool-registry`,
`:tool-executor`, `:run-manager`, `:agent-loop`, context
budget/compaction/spill, MCP/LSP managers, and skill catalog/workflow
registry/subagent manager/orchestration runtime through these kernel service
contracts without reverse dependencies. The composed core tree additionally
publishes `:agent-registry`, `:run-manager`, `:workspace-service`,
`:task-service`, and `:artifact-service` for RFC-0007/0009/0010 operations.
Runtime agent creation resolves `:agent-loop` through the service contract and
invokes `agent-loop-build-runtime`; a missing service fails closed instead of
calling `make-agent` directly. Control hosts resolve
`:orchestration-runtime` through the host service resolver, registered kernel
service registries, or the host context service registry; context keys are not
used.
LLM context convenience helpers require the gateway installed by the runtime or
`:core/model-gateway` plugin and signal `model-gateway-missing` when it is
absent; default gateway construction is limited to the explicit
`install-default-model-gateway` standalone helper. Security-sensitive tool and
execution pipelines require an explicit `SECURITY-MANAGER` and signal
`security-manager-missing` when none is installed or injected; standalone
callers use `install-default-security-manager` or `default-security-manager`
explicitly. `make-control-host` requires explicit plane, session backend, and
context collaborators. `make-runtime` requires a
kernel service registry and resolves every core component through these
contracts; there is no direct-constructor fallback. The constructor
allowlist covers reviewed embedding/test fixtures and remaining direct
constructors.
## 3. Consumer and implementation boundary rules

1. **Interface ownership is explicit.** Every contract names one
   `:owner-system` and one `:interface-system`; both must exist as loaded
   packages/ASDF systems. Contract owners should move implementation details
   behind the interface while preserving existing service IDs and versions.
2. **Consumers depend only on interfaces.** A system listed in
   `:consumer-systems` must directly depend on `:interface-system`. It must not
   directly depend on any `:implementation-systems` entry.
3. **No capability may import concrete implementations.** For every contract,
   production protocol-role and core-role packages may not import any
   `:implementation-systems` package (`ailh-execution-adapters` for `:execution`,
   `ailh-llm-providers` for `:model-gateway`, `ailh-context-bridge` for
   `:context-controller`). Runtime resolves `:context-controller` through the
   protocol interface and calls `context-controller-for-run` with each agent's
   model and effective budget; a missing service makes `make-runtime` fail
   closed.
4. **Host composition exceptions are explicit.** Host packages
   (`ailh-services`) that wire concrete providers during composition are
   recorded in `:composition-systems` and are not listed as
   capability consumers. Concrete capability/provider consumption routes
   through `ailh-application` as a normal consumer. A declared consumer that is
   also an implementation is rejected.
5. **Service dependency graph is acyclic.** Required/optional service IDs must
   exist, cannot reference themselves or duplicate/conflict between
   required/optional lists, and the dependency graph must contain no cycles.
6. **Protected contracts stay protected.** Every contract in
   `+protected-service-contracts+` must exist with matching ID, version,
   category, and required permission; protected inventory entries must declare
   `:protected t` and a permission. External replacement still requires
   explicit profile `:governance (:trusted-plugins ...)` authorization.

## 4. Architecture guard behavior

`./scripts/check-all-plugin-boundaries.sh` reads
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
- existing package/manifest boundary violations and cycles;
- reintroduced service contract `:context-key` fields, rejected as unknown
  service-contract fields;
- any use of removed context-key operations
  (`context-get`/`context-has-p`/`context-set`/`context-remove`/`context-keys`),
  in any production source file (`:context-key-bypasses-service-registry`).
  Contexts carry structured execution metadata only; consumers use
  `context-diagnostics-sink` for the diagnostics sink, and approval/question,
  security-governance, browser/computer-use hooks and adapters are injected
  through plugin construction/config or optional adapter services. Service
  consumers must use `context-resolve-service` or a domain service helper;
  registry-bound contexts resolve only through their authoritative service
  registry.

The report prints the contract count/status summary and contract dependency
cycle status; seeded fixtures in
`t/architecture/all-plugin-boundary-tests.lisp` cover implementation-edge,
interface-edge, cycle, unknown service-contract field rejection, and removal of context-key dependency injection.
