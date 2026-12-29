# Cross-Domain Contract Inventory

This document records the cross-domain contracts owned by production modules
under the All-Plugin architecture: event contracts, definition contracts,
request/result models, security and approval decisions, configuration schemas,
and persistence codecs/snapshots. It documents the current owners, producers,
consumers, and public interfaces; ownership follows
[Architecture](architecture.md#3-module-ownership-and-dependency-boundaries) and
[Package Dependency Graph](package-dependencies.md). This inventory is
synchronized with release `0.6.0`.

Related documents:

- [Architecture](architecture.md)
- [Package Dependency Graph](package-dependencies.md)
- [Service Contract Inventory](service-contract-inventory.md) /
  [`service-contracts.sexp`](service-contracts.sexp)
- [Generated Contract and Event Matrix](contract-matrix.md)
- [Orchestration Export and Module Map](orchestration-export-map.md)
- [Future RFC Module Map](future-module-map.md)
- [Phase 2 contracts](phase-2-contracts.md)
- [Developer Guide](developer-guide.md)

## 1. Event contracts

| Contract family | Owner / source | Producers | Consumers | Public interface |
| --- | --- | --- | --- | --- |
| Session event envelope and built-in descriptors | `ailh-agent-codec` codecs and `ailh-event-catalog` descriptors | Agent loop, tools pipeline, context governance, session persistence | Session log/projections/replay/export/fixtures, control event handlers, telemetry, CLI JSON/NDJSON, orchestration projections | `ailh-event-catalog` descriptor/handler APIs and `ailh-agent-codec` session-event codecs; session keeps the public error boundary |
| Durable domain extension events | Owning domain descriptors registered with `ailh-event-catalog`; generic `extension-event` boundary in session/agent code | Orchestration (`:task`, `:job`, `:subagent`, `:supervisor`, `:blackboard`, `:handoff`, `:agent-group`, `:todo-write`, `:plan-mode`, `:goal`, `:coordination-run`), workflow, persistence (`:persistence-event`), control (`:human-command`) | Orchestration/workflow/product projections and recovery, session export/replay, control/CLI event consumers | Versioned domain descriptors; no generic passthrough for new domain contracts |
| RFC-0007/0009/0010 runtime and domain events | `ailh-agent-protocol`, `ailh-agent-runtime`, `ailh-context`, `ailh-context-bridge`, `ailh-session`, `ailh-workspace`, `ailh-task`, `ailh-content` | Run Manager, Agent Loop, context controller, handoff orchestration, Workspace/Task/Artifact domain services, Session aggregate | Host diagnostics, observability, control, session projections, orchestration/workflow projections | `:run/*` lifecycle events, `:model/*`, `:tool/*`, `:context/*`, `:agent/handoff-*`, `:agent/definition-*`, `:session/*`, `:workspace/*`, `:task/*`, `:artifact/*` registered in the bootstrap event catalog with permissive identity-field payload contracts |
| RFC-0023 identity/tenant/delegation/trust/federation events | `ailh-identity` | Identity registry, principal registry, tenant manager, authentication/credential provider, delegation manager, trust evaluator, federation adapter | Security decision pipeline metadata/principal bridge, session/control/observability consumers, persistence outbox | `:identity/*`, `:principal/*`, `:tenant/*`, `:delegation/*`, `:trust/*`, `:federation/*` descriptors registered with permissive payload schemas and listed on the corresponding identity service contracts; credential references are redacted from all payloads |
| Kernel lifecycle/service events | `ailh-kernel` | Plugin lifecycle, kernel service registry | Observability, host diagnostics, management health, plugin tests | `:kernel/service-available`, `:kernel/service-unavailable`, `:kernel/service-rebound`; dispatched `:plugin/<state>` lifecycle events (`:plugin/registered`, `:plugin/activated`, `:plugin/deactivating`, `:plugin/stopped`, `:plugin/failed`, `:plugin/activation-blocked`, `:plugin/degraded`, `:plugin/recovered`, `:plugin/upgraded`, `:plugin/replaced`, `:plugin/health-changed`) with bootstrap event-catalog contracts; lifecycle observer types `:registered`, `:resolved`, `:initialized`, `:activated`, `:deactivating`, `:stopped`, `:unloaded`, `:failed`, `:activation-blocked` |
| Control/command events | `ailh-control` and `ailh-protocols` | Control host, CLI, SDK/ACP adapters | Control clients, CLI renderers, session consumers | Control wire/JSON-RPC 2.0 codecs and public service facades |

## 2. Definition and registry contracts

| Contract family | Owner / source | Producers | Consumers | Public interface |
| --- | --- | --- | --- | --- |
| Event descriptors and handlers | `ailh-event-catalog` descriptors stored in the kernel event contract store; foundation handlers | Domains, session/agent codecs, orchestration/workflow | Kernel `dispatch-event`, session/event serialization, telemetry, control | `register-event-type`, `register-event-handler`, `encode-event-envelope`, kernel `register-event-contract`; optional payload schema, dispatch mode auto-validated during dispatch, key-event invariants, and contract report |
| Versioned definition descriptors | `ailh-definition-registry` | Tools, skills, workflow, agent lifecycle, orchestration, security | Registry lookup/validation, protocol conformance | `definition-descriptor-of`, `definition-registry-register` |
| Shared IR contracts | `ailh-ir` | LLM, content, agent, tools, orchestration | Provider adapters, codecs, projections | `ailh-ir` public value types and validation |
| Configuration schemas | `ailh-config` and owning domains | Each domain registers its schema/domain | Bootstrap host, management, CLI/profile validation | `register-default-config-domain`, schema validation and safe reader helpers |
| Persistence codecs and snapshots | `ailh-persistence` and owning domains (`ailh-session`, `ailh-agent-runtime`, `ailh-workspace`, `ailh-task`, `ailh-content`, `ailh-orchestration`, `ailh-workflow`, `ailh-security`, `ailh-identity`; governance when landed) | Owning-domain event codecs and aggregate snapshots (`session-state`, `workspace-state`, `task-state`, `artifact-state`, `security-audit-record`, `identity-record`, `principal-record`, `credential-record`, `tenant-record`, `delegation-record`, `trust-record`, `trust-evidence`, `trust-policy`, `federation-record`, `identity-mapping`, agent/orchestration/workflow snapshots) | Session/persistence stores, durable outbox delivery, recovery, export/import, identity record store/restore | `register-persistence-event-codec`, `register-persistence-snapshot-codec`, explicit `register-*-persistence-codecs` registration functions (`register-identity-persistence-codecs` redacts event credential references; credential snapshots retain only provider references needed for restart) |
| Persistence provider/store and delivery contracts | `ailh-persistence`, shared `ailh-persistence-sql`, provider plugins `:provider/persistence-memory`/`:file`/`:postgres`/`:sqlite` | Persistence service and provider plugins | Domain stores, run manager/session/* capability consumers | `persistence-service`, `persistence-backend-provider`, `make-persistence-service`, `outbox-dispatcher`, `dispatch-outbox`, `make-outbox-dispatcher`, `pconf-check-*` conformance contracts |
| Identity/principal/credential/tenant/delegation/trust/federation contracts | `ailh-identity` core plugin `:core/identity` | Identity/principal registries, credential-reference providers, trusted tenant contexts, delegation chains, trust records/policies, federation adapters, validated security inputs/policy callback, tenant-scoped identity record store, plugin config schema | `ailh-security` policy manager/callback and validated `security-principal`/`security-request`/capability bridge; host/control/persistence services | `:identity-service`, `:tenant-service`, `:delegation-service`, `:trust-service`, `:federation-service`, `validated-security-principal`, `validated-security-request`, `validated-security-capability`, `validated-security-policy-input`, `make-identity-security-policy`, `register-identity-security-policy`, `principal-to-security-principal`, `make-security-request-for-principal`, `authorize-identity-request`, `identity-authorization-cache-key`, `identity-authorization-trace-data`, `identity-service-revocation-epoch`, `narrow-capability`, `validate-delegation`, `evaluate-trust`, `authenticate-federated-identity`, `identity-store` (`:service-name`/`:restore-p` config; tenant filter), `identity-record-tenant-id`, `persist-identity-service`, `restore-identity-service` |

## 3. Model, security, and execution contracts

| Contract family | Owner / source | Producers | Consumers | Public interface |
| --- | --- | --- | --- | --- |
| Model messages, content blocks, stream events, token/cost usage | `ailh-llm` | Model gateway and provider plugins | Agent, context, session, observability, control | Provider-neutral `ailh-llm` protocols; provider payloads stay in `ailh-llm-providers` |
| Completion/request and response results | `ailh-llm` and `ailh-agent-protocol` | Agent loop, model gateway, providers | Session traces, control, observability | `make-completion-request`, provider completion/stream generics, protocol run entry |
| Security principal/request/capability/decision/audit and authorization/capability/policy event descriptors | `ailh-security` | Security manager plugin, capability lifecycle, policy/capability/authorization event descriptors | Tools, execution, workflow, orchestration, control, agent handoff | `security-manager`, `security-request`, `capability` (subject/audience/scope/constraints), Allow/Deny/Approval/Indeterminate decision support, `authorize-security-request`, approval hooks, `security-audit-record-trace-data`, `security-decision-result-trace-data`, append-only `security-audit-log` (`make-security-audit-log`, `security-audit-log-append`, `security-audit-log-sink`, `security-audit-log-verify`) |
| Identity/principal/credential/tenant/delegation/trust/federation records | `ailh-identity` | Identity/principal registry, authentication/credential provider registry, tenant manager, delegation manager, trust evaluator, federation adapter registry, identity policy callback | `ailh-security` (SECURITY-POLICY callback plus validated principal/request/narrowed capability/policy inputs), host/application/persistence service consumers | Identity/principal models, credential references (no secret material), `tenant-context`, `delegation`/`delegation-chain`, `trust-evidence`/`trust-policy`/`trust-record`, `identity-federation`/`identity-mapping`/`federation-adapter`, `identity-store` record save/load/list/delete and `persist-identity-service`/`restore-identity-service`; no second authorization path and `ailh-security` never imports `ailh-identity` |
| Approval/question flows | `ailh-security` and `ailh-control` | Security manager, control host, tools/execution | CLI/TUI/control clients, workflow/agent loops | Approval policies/hooks, control question/approval methods |
| Execution Service, backend registry, requests/results/sessions, and permissions | `ailh-execution-core`, `ailh-execution-adapters`, `ailh-tools` | Execution Service plugin, backend provider plugins, tool executor | Builtins, integrations, agent loop, orchestration | Target request/result/session/state-machine contracts, separate backend registry, execution profiles/quotas, `:execution/submit` Effect, execution/isolation session provider seam and events, execution-context adapter boundary, tool definitions/permissions/guarded pipeline |

## 4. Composition and protocol surfaces

- **Bootstrap host / plugin composition:** `ailh-boot` composes the plugin tree
  from profiles; plugin descriptors and service contracts declare composition
  dependencies. Session plugin composition metadata records active plugin IDs,
  versions, service providers, and contract versions.
- **Application services:** `ailh-services`, `ailh-application`, and
  `ailh-management` expose host-facing profile, session, diagnostics, health,
  and plugin-management operations over public service APIs.
- **Control / ACP / SDK / Emacs:** `ailh-protocols` and `ailh-control` expose
  query/command methods and wire codecs; `ailh-cli` and Emacs consume public
  service/protocol clients rather than capability internals.
- **Orchestration boundary:** orchestration, workflow, skills, subagent,
  orchestration runtime protocol/plugin, and tool contributions are mapped in
  [Orchestration Export and Module Map](orchestration-export-map.md); the
  module dependency direction is enforced by architecture tests and
  `./scripts/check-all-plugin-boundaries.sh`.

## 5. Contract rules

1. **One owner per contract.** Each domain owns its models, conditions,
   validation, runtime protocol, and definition descriptors. Shared registries
   stay in foundation modules.
2. **Interface-only consumers.** Consumers depend on public protocol/interface
   systems and must not import concrete provider or adapter implementation
   systems.
3. **Versioned changes.** Wire schemas, event/session formats, manifests, and
   service contracts carry explicit versions; breaking changes require
   versioned negotiation or migration, release notes, and updated documentation.
4. **Explicit persistence registration.** Domain codecs and snapshots register
   with `ailh-persistence`; persistence does not reach into domain internals.
5. **Validation at boundaries.** Event, definition, configuration, stream, and
   tool payloads are validated before execution or persistence; untrusted input
   is never evaluated.
6. **Phase 2 contracts.** Run Manager, domain-module split, model/context,
   execution/isolation, persistence/recovery, and workflow/tool/skill contracts
   are frozen in [Phase 2 contracts](phase-2-contracts.md) and ADR D40–D45.

## 6. Verification

- `t/conformance/protocol-conformance-tests.lisp` — event codecs, definition
  registries, runtime protocol, and the end-to-end sample module.
- `t/session/persistence-conformance-tests.lisp`,
  `t/session/persistence-relational-provider-tests.lisp`,
  `t/session/persistence-domain-wiring-tests.lisp`, and `t/recovery/` tests —
  RFC-0015 provider protocol, migration, concurrency, outbox/idempotency,
  lease/reconciliation, recovery-boundary, domain codec/snapshot, and durable
  outbox delivery contracts.
- `t/identity/identity-tests.lisp`,
  `t/identity/identity-security-persistence-tests.lisp`,
  `t/identity/identity-b3-security-tests.lisp`, and
  `t/identity/identity-acceptance-tests.lisp` — RFC-0023 identity/
  principal registry, agent/workload/run identity, credential-reference
  authentication providers, trusted tenant context/isolation/ownership and
  repository filtering, delegation chain/narrowing/ancestor revocation, trust
  evidence/policy/evaluation/versioning, federation/mapping adapters, validated
  security inputs and policy callback composition without a second
  authorization path, structured Allow/Deny/Approval/Indeterminate and
  RBAC/ABAC/ReBAC policy composition, durable identity record store/codecs,
  file persistence round-trips, service restore, fail-closed tenant isolation,
  revocation cache/epoch and kill-switch cascades, cross-agent
  delegation/handoff authorization, authorization trace data, and append-only
  security audit integration. `t/security/audit-log-tests.lisp` covers
  append-only hash-chain verification, redacted trace records, file reopen, and
  tamper/sequence-gap detection.
- `t/architecture/package-graph-tests.lisp` — database-driver confinement guard
  (no capability/shared-substrate source imports SQLite/libpq/DBI drivers).
- `t/agent/runtime-contracts-tests.lisp`, `t/workspace/domain-tests.lisp`,
  `t/task/domain-tests.lisp`, and `t/content/artifact-domain-tests.lisp` —
  RFC-0007/0009/0010 Run/Agent Definition/Context and Workspace/Task/Artifact
  domain contracts, events, lifecycles, and store replacement.
- `t/architecture/package-graph-tests.lisp`, `system-boundary-tests.lisp`, and
  `all-plugin-boundary-tests.lisp` — dependency, system, manifest, and service
  contract boundaries.
- `t/architecture/orchestration-export-budget-tests.lisp` — orchestration,
  workflow, skills, and orchestration runtime export budgets and facades.
- `t/architecture/compliance-tests.lisp` — repository layout, package
  documentation, and future-module map consistency.
- `t/architecture/contract-matrix-tests.lisp` — generated service/event
  diagnostics, key-event payload schema and dispatch mode invariants, and
  generated contract matrix documentation check.
- `./scripts/contract-matrix.sh --check` — generated contract/event matrices
  and synced inventory/export-map/package-dependency counters.
- `./scripts/check.sh` — full quality gate.

RFC-0013 memory and knowledge contracts are implemented by `ailh-memory`
(`src/memory/`): scoped memory records, provenance/ACL/lifecycle/versioning,
guarded write pipeline, keyword/exact/episodic/semantic/hybrid-RRF/graph
retrieval, token-bounded untrusted context projection, knowledge graph bounded
traversal, summaries/fact extraction/conflict/consolidation, declarative memory
DSL macros, configuration domain `:memory`, event/definition descriptors,
persistence codecs, and replaceable vector/embedding/storage protocols.
`:core/memory` is an opt-in core plugin in bundle `:core-memory` providing
`:memory-service` v1.0; acceptance evidence is in
`t/memory/rfc0013-tests.lisp` (`:ailh-memory`) and
`t/memory/memory-core-plugin-tests.lisp` (`:core/memory`).
