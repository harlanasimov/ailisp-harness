# Future RFC Module Map (R6-05)

This document is the R6-05 planning deliverable. It maps the future roadmap
milestones M36–M40 and their RFCs to stabilized owner modules, protocol
boundaries, allowed dependencies, and integration points. It adds no feature
code, packages, exports, schemas, or runtime dependencies; future implementation
tasks must start from these boundaries and the R6-04 module template
(`templates/new-module/`).

Related documents:

- [Roadmap](roadmap.md) milestones M36–M40
- [Refactoring Roadmap (R0–R6)](refactoring-roadmap.md)
- [Architecture](architecture.md) and [Architecture decisions](architecture-decisions.md)
- [Contract inventory](contract-inventory.md)
- [Developer guide](developer-guide.md)

## 1. Mapping rules

1. **One owner per contract.** Each new domain owns its models, conditions,
   validation, runtime protocol, and definitions; shared registries stay in
   foundation (`ailh-config`, `ailh-event-registry`,
   `ailh-definition-registry`, `ailh-telemetry`, `ailh-transport`), and
   persistence codecs/snapshots are registered by the owning domain with
   `ailh-persistence`.
2. **Layer direction is fixed.** Future modules use the target layers in
   [Architecture](architecture.md#target-module-ownership-and-dependency-matrix-r0):
   capability domains (L2) may import kernel/foundation and lower capability
   protocols only; authoring/application/operations modules (L3) may compose
   public capability protocols and runtime APIs; experience/devtools (L4)
   consume public `ailh-services` and `ailh-protocols` facades only.
3. **Composition belongs to runtime/services.** `ailh-runtime` remains the
   composition root. `ailh-services`, `ailh-control`, and `ailh-protocols` expose
   application and wire operations; capability modules never import them or are
   imported by them in reverse.
4. **Registration, not hardcoding.** New modules declare config schemas through
   `register-default-config-domain`, event definitions/codecs through the event
   registry, definition descriptors through the definition registry, and
   persistence codecs/snapshots through the persistence registry.
5. **Invariants are non-negotiable.** Authorization stays centralized in
   `ailh-security`; identity/trust is not authority; governance is separate and
   may only deny, require approval, or narrow authorization; execution adapters
   never evaluate identity/authorization/trust/governance; memory is never
   authoritative over instructions or policy; single-node local execution stays
   the default and multi-node/HA is opt-in and explicitly configured.
6. **Template and compliance apply before code.** A future module must add its
   package to the layer map, tests/suite registration, and documentation
   required by the R6-04 compliance guards before implementation lands.

## 2. Master mapping table

| Milestone / RFC | Future domain and owner module(s) | Protocol and registration ownership | Allowed dependencies | Integration and forbidden boundaries |
| --- | --- | --- | --- | --- |
| **M36 / RFC-0007** Memory and knowledge | Future `ailh-memory` at `src/memory/` (**L2 capability**): working/episodic/semantic/procedural memory, scopes, provenance, lifecycle/retention/consolidation, hybrid retrieval, knowledge graph, backend protocol; optional memory adapters stay inside `src/memory/adapters/` | `ailh-memory` owns memory records/protocol/generics, scope/provenance conditions, retrieval/lifecycle/backend protocols, and memory definition descriptors; registers config schema, event/definition descriptors, and persistence codecs with existing foundation/persistence registries; `ailh-content` owns content identity/locator/digest/artifact contracts | `ailh-kernel`, `ailh-platform`, foundation (`ailh-config`, `ailh-event-registry`, `ailh-definition-registry`, `ailh-json`, `ailh-telemetry`), `ailh-content`, `ailh-persistence`, `ailh-security` protocol (for policy-gated memory operations), `ailh-llm` protocol only for injected embedding/rerank providers, `ailh-agent-protocol`/`ailh-context` protocol for opt-in retrieval hooks | Composed by `ailh-runtime`/`ailh-services`; CLI/Emacs/workbench consume through services/protocols. Forbidden: importing concrete `ailh-agent`, `ailh-control`, `ailh-runtime`, `ailh-services`, `ailh-protocols`, `ailh-cli`, `ailh-product-adapter`, provider/storage implementations, or concrete `ailh-observability` exporters. Memory retrieval is opt-in, token-bounded, provenance-tracked, and never overrides system/developer instructions or policy |
| **M37 / RFC-0008** Lisp-native DSL and definition versioning | Existing `ailh-definition-registry` (L1 foundation) owns definition descriptors/status/versions/registry; existing `ailh-config` (L1 foundation) owns schema metadata/validation; future `ailh-dsl` at `src/dsl/` (**L3 authoring layer**) owns declarative macros, compile-time validation, expansion introspection, versioned definition/activation helpers, and audit hooks | `ailh-definition-registry` remains the single versioned definition protocol; `ailh-dsl` exposes macro/expansion/compiler helpers and emits existing CLOS/Generic Function/definition-registry objects; no parallel definition store or runtime protocol | `ailh-kernel`, `ailh-platform`, foundation modules, and public definition/registration APIs of target domains: `ailh-ir`/`ailh-tools`, `ailh-agent-protocol`/`ailh-agent-lifecycle`, `ailh-workflow`, `ailh-llm`, `ailh-security`, `ailh-memory`, `ailh-persistence`, and kernel plugin protocols | `ailh-dsl` expands at compile/load time to existing public CLOS/registration APIs; capability modules never import `ailh-dsl` (no reverse dependency), and DSL must not import control/runtime/services/protocols/CLI/product-adapter/deployment or mutate hidden global registries. Direct CLOS/Generic Function APIs remain first-class alternatives |
| **M38 / RFC-0011** Evaluation and quality | Future `ailh-evaluation` at `src/evaluation/` (**L3 quality/engineering service**): evaluation datasets, evaluators, scoring, regression comparison, quality gates, and human feedback; evaluation consumes trace/event/provenance/cost records | `ailh-evaluation` owns evaluation models/protocols/results/conditions and evaluation definition descriptors; uses foundation event/definition/config registries and session/telemetry/observability public record protocols; no exporter or OTLP implementation | `ailh-kernel`, `ailh-platform`, foundation, public `ailh-observability` record/hook protocols (not concrete exporters), `ailh-session`/`ailh-persistence` public event/trace storage APIs, `ailh-agent-protocol`, `ailh-orchestration`/`ailh-workflow` public result contracts, `ailh-testing` public fixtures only where evaluation tests need them | Composed by `ailh-services` and consumed by workbench/CLI via public services; capability domains and `ailh-observability` core must not import `ailh-evaluation`. No live-provider or credential dependency in default evaluation gates; results use versioned records and deterministic scoring |
| **M38 / RFC-0014** Testing, simulation, and reliability | Future `ailh-testing` at `src/testing/` (**L4 developer/testing tooling**): reusable test/simulation DSL, deterministic clock/provider/tool/environment fixtures, fault injection, contract suites, and reliability scenarios; ordinary `ailh-tests` remains the repository suite runner | `ailh-testing` owns test/simulation fixtures/protocols and scenario definitions; reuses foundation event/definition/config registries and public fake/replay provider/backend protocols rather than adding parallel runtime contracts | `ailh-kernel`, `ailh-platform`, foundation, `ailh-llm` public fake/replay provider APIs, `ailh-tools`/`ailh-execution-core` public protocols, `ailh-session`/`ailh-persistence` fixtures, `ailh-orchestration`/`ailh-workflow`/`ailh-skills`/`ailh-security` public protocols, `ailh-observability`/`ailh-evaluation` public read APIs | Used by `ailh-tests`, evaluation, workbench, and opt-in developer scenarios; production capability modules, runtime, control, services, and protocols must not depend on `ailh-testing`. No hidden global mocks, real credentials, network calls, or unbounded background processes |
| **M38 / RFC-0013** Developer experience, debugging, and workbench | Future `ailh-devtools` at `src/devtools/` (**L4 experience/workbench**): workbench read models and commands, REPL/command adapters, trace explorer, agent inspector, definition studio, model playground, tool explorer, memory explorer, evaluation console, and runtime console | `ailh-devtools` owns workbench command/read-model protocols and client-side adapters; queries/commands use public `ailh-services` methods and `ailh-protocols` envelopes (including query/command separation and human commands); no new control-host or capability internal protocol | Public `ailh-services` and `ailh-protocols` facades only; workbench/CLI/Emacs may use pure UI formatting and public protocol clients. Read services for traces/evaluation/memory/definitions are exposed by `ailh-services` from their owner modules | Forbidden: importing `ailh-control`, `ailh-runtime`, persistence/capability internals, mutable runtime/control state, or bypassing services/protocols. CLI and Emacs remain thin clients over the same public protocol/services boundary; production safety and approval controls are not weakened by workbench debugging commands |
| **M39 / RFC-0017** Identity, authorization, and trust | Existing `ailh-security` (L2) remains the sole owner of `security-principal`, `security-request`, `capability`, policy decisions, authorization pipeline, approval hooks, and audit records; future `ailh-identity` at `src/identity/` (**L2 capability**) owns identity/principal registry, authentication/credential providers, tenant/scope, delegation-chain/signed/persistent capability adapters, and trust evidence/federation | `ailh-security` owns authorization/policy/capability/audit protocol and `authorize-security-request` entry; `ailh-identity` owns identity/authentication/tenant/trust/delegation records and supplies validated principals/requests/capabilities/policy inputs. No second authorization path; authorization engines compose as `ailh-security` policy managers/callbacks | `ailh-kernel`, `ailh-platform`, foundation, `ailh-persistence` for durable identity/credential/tenant/trust/delegation records and codecs, `ailh-security` protocol (`security-principal`, `security-request`, `capability`, `authorize-security-request`); external authentication/trust providers are injected adapters | Composed by `ailh-runtime`/`ailh-services`/`ailh-control`; UI via services/protocols. `ailh-security` must never depend on `ailh-identity`; execution adapters/backends/tools/LLM providers never resolve identity/tenants, evaluate trust, or grant authorization; credentials are references only and never logged; tenant isolation and revocation fail closed; trust never bypasses authorization |
| **M39 / RFC-0018** Governance, human oversight, and policy lifecycle | Future `ailh-governance` at `src/governance/` (**L2 capability**): risk classification, behavior boundaries, governance profiles, policy lifecycle/versioning/simulation/rollback, dual approval, human-oversight sessions, production governance, and emergency control | `ailh-governance` owns risk/governance/policy-lifecycle/oversight/emergency records and governance policy definitions; attaches to `ailh-security` through `security-governance-hook`, `security-approval-hook`, and audit sinks; durable policy/approval records use `ailh-persistence` and existing workflow/control durable approval adapters | `ailh-kernel`, `ailh-platform`, foundation, `ailh-security` protocol (hooks, decision types, audit types), `ailh-persistence` (policy/approval/audit records and codecs), `ailh-workflow` public approval contracts for durable approval coordination | Composed by `ailh-runtime`/`ailh-services`/`ailh-control`; CLI/workbench via services/protocols. Authorization and governance stay separate decisions: governance runs after authorization and may only deny, require approval, or narrow constraints, never expand permission. Forbidden: governance policy in execution adapters, tool handlers, or prompts; identity/trust modules must not depend on governance; single-user local mode stays first-class |
| **M40 / RFC-0010** Lisp image lifecycle and live programming | Future `ailh-image` at `src/image/` (**L3 operations/authoring**): image model/lifecycle/identity/bootstrap, build manifest and artifact compatibility, FASL/package ownership validation, controlled hot update/rollback, and state migration; existing `ailh-runtime` keeps runtime composition and runtime lifecycle separate from images | `ailh-image` owns image lifecycle/identity/manifest/compatibility protocols and image definition descriptors; uses `ailh-content` artifact/digest contracts, `ailh-persistence` snapshots/state migrations, and `ailh-platform` process/filesystem primitives; REPL/workbench image commands consume public image/service APIs | `ailh-kernel`, `ailh-platform`, foundation (`config`, `json`, `event-registry`, `definition-registry`, `telemetry`), `ailh-content`, `ailh-persistence`, and public `ailh-runtime` lifecycle protocols where coordinated | Composed by `ailh-operations` and `ailh-services`; CLI/devtools consume via public services/protocols. `ailh-runtime`/capability modules never import `ailh-image`; image lifecycle does not mutate live runtime state without controlled lifecycle/rollback and state migration; image artifacts are content-addressed and verified before activation |
| **M40 / RFC-0012** Deployment, operations, and high availability | Future `ailh-operations` at `src/operations/` (**L3 operations**): deployment/upgrade/backup/restore/rolling/blue-green primitives, runtime/process supervision, health/readiness, graceful shutdown coordination, worker registration, scheduler-recovery coordination, and explicit HA ownership/failover; existing `ailh-persistence` owns runtime lease/ownership/fencing and future relational persistence backend adapters; `ailh-runtime` owns runtime composition/lifecycle; `ailh-platform` owns process/health primitives; `ailh-execution-core` keeps the remote execution protocol; `ailh-orchestration` keeps task/DAG scheduling | `ailh-operations` owns deployment/ops/readiness/failover protocols; `ailh-persistence` owns durable lease/fencing records and relational storage backend protocol implementations; `ailh-runtime` owns runtime manager/composition lifecycle APIs; `ailh-control`/`ailh-services` expose ops commands/status; CLI/devtools consume public services/protocols | `ailh-kernel`, `ailh-platform`, foundation, `ailh-runtime` public lifecycle APIs, `ailh-persistence` lease/state/backup protocols, `ailh-image` public protocol, `ailh-security` protocol for high-risk operation authorization, and generic `ailh-telemetry` context; optional relational backend stays inside `ailh-persistence` adapters | `ailh-operations` may depend on `ailh-runtime`/`ailh-image`/persistence public protocols; `ailh-runtime` and capability modules must not import `ailh-operations` (no cycle). Operations never imports capability internals, concrete exporters, or moves policy into execution adapters. Single-node local execution remains the default; multi-node/HA, leases with fencing, and relational persistence are explicit opt-in configuration. Worker registration coordinates runtime/runtime-worker ownership and does not replace the execution-plane `remote-worker` protocol |

### Already stabilized RFC owners

| RFC | Existing owner boundary | Notes for future work |
| --- | --- | --- |
| RFC-0009 Persistence, event sourcing, recovery | `ailh-persistence` (`src/persistence/`) | Stores, event/snapshot registries, recovery, reconciliation, leases, and idempotency are stable; future relational backends implement the same protocols and conformance checkers; domain codecs stay with owning domains |
| RFC-0015 Workflow, planning, durable execution | `ailh-workflow` (`src/workflow/`) plus `ailh-orchestration` task DAG | Definitions, versioned DAG execution, projections, approvals, timers/signals, retries, and compensation are stable; future DSL (M37) expands to existing public APIs |
| RFC-0016 Skills, tool discovery, capability marketplace | `ailh-skills` (`src/skills/`), `ailh-tools` (`src/tools/`), `ailh-integrations` (`src/integrations/`) | Definitions, catalogs, selection, and guarded tools are stable; external marketplace signing/trust and identity integration attach through future `ailh-identity`/`ailh-governance` and explicit approval, not core skill/tool internals |

## 3. Layer and dependency summary

| Layer | Future module(s) | Primary dependency direction | Must not import |
| --- | --- | --- | --- |
| L2 Capability | `ailh-memory` (M36), `ailh-identity` + `ailh-governance` (M39) | kernel/platform/foundation plus lower capability public protocols; composition via runtime/services | runtime, services, control, protocols, CLI, product-adapter, operations/image, concrete providers/exporters; security never imports identity/governance |
| L3 Authoring / quality / operations | `ailh-dsl` (M37), `ailh-evaluation` (M38), `ailh-image` + `ailh-operations` (M40) | public capability protocols and foundation; runtime/public operations protocols for composition/coordination | capability internals, mutable runtime/control state, UI packages; capability modules must not import L3 modules; runtime must not import operations/image |
| L4 Experience / tooling | `ailh-devtools` and `ailh-testing` (M38), existing CLI/Emacs | public `ailh-services`/`ailh-protocols` clients and public test/evaluation read APIs | control-host/runtime/capability/persistence internals, hidden global state, live credentials in default paths |

## 4. Existing seams future work must reuse

- **Security and governance seams:** `security-principal`, `security-request`,
  `capability`, `authorize-security-request`, `security-governance-hook`,
  `security-approval-hook`, `security-decision-result`, and
  `security-audit-record`; see the R3-06 extension-seam table in
  [Architecture](architecture.md#future-identity-authorization-trust-and-governanceoversight-extension-seams-r3-06).
- **Observability/evaluation seams:** generic telemetry context/records/collector
  in `ailh-telemetry`; session-event span/metric bridge, OTLP exporters, and
  provenance/cost hooks in `ailh-observability`; future evaluation/quality
  records live outside exporter core. See the R5-01 extension-seam section in
  [Architecture](architecture.md#future-evaluation-and-quality-extension-seams-r5-01).
- **Definition/event/config/persistence registries:** `ailh-definition-registry`,
  `ailh-event-registry`, `register-default-config-domain`, and
  `register-persistence-event-codec` / `register-persistence-snapshot-codec`.
- **Runtime/services/control seams:** `ailh-runtime` is the only composition
  root; `ailh-services` exposes application operations; `ailh-control` and
  `ailh-protocols` remain transport/control facades; `ailh-cli` and Emacs use
  only services/protocol clients; human commands remain separate from query
  operations.

## 5. Non-goals for R6-05

- No packages, ASDF systems, source files, exports, schemas, event descriptors,
  or runtime dependencies are added by this map.
- No implementation of M36–M40 features is included; implementation milestones
  must follow their roadmap acceptance criteria, the R6-04 template, and the
  boundaries above.
- Existing RFCs remain the detailed behavioral specifications; this table only
  assigns ownership and dependency direction.
