# Refactoring Roadmap (R0–R6)

This document turns the architecture synthesis of the RFC series into an
execution plan for refactoring the existing implementation. It covers the
R0–R6 refactoring workstream only. Product feature milestones (including
M36–M40) remain in the [Roadmap](roadmap.md); they must consume the module
and protocol boundaries established here rather than extending the current
monolithic packages.

Related documents:

- [RFC index](rfcs/README.md) and [RFC glossary](rfcs/glossary.md)
- [Architecture](architecture.md) and [Architecture decisions](architecture-decisions.md)
- [Future RFC module map](future-module-map.md): M36–M40 owner modules, protocols, and dependencies
- [Orchestration export split plan](orchestration-split-plan.md)
- [Developer guide](developer-guide.md) and [RFC-0001–RFC-0006 core status](rfc-0001-0006-core-status.md)

## 1. Purpose and scope

The RFC series converges on a modular monolith with explicit ports and
adapters: definitions, control plane, execution plane, persistence,
security/governance, observability/evaluation, and experience/workbench
adapters must be separated by stable contracts. The current code implements
the RFC-0001–RFC-0006 core, but several responsibilities still share packages
and ASDF systems:

- `src/control` mixes first-party builtins, runtime composition, management,
  application services, control host access, protocols, and observability.
- `src/orchestration` mixes multi-agent coordination, tasks, planning,
  versioned workflows, skills, subagents, and product integration glue.
- `src/session` mixes session domain models, serialization, persistence,
  recovery, and attachments.
- `persistence`, `context`, `security`, and `execution` adapters are coupled to
  concrete runtime or business classes in ways that would block independent
  evolution and future RFC modules.

This roadmap is **behavior-preserving by default**. Every task must preserve
the existing compatibility surfaces unless an explicit architecture decision
and migration plan are added:

- CLI flags and user workflows;
- profile formats and layered configuration precedence;
- control, ACP, and SDK JSON-RPC schemas;
- session files, event schemas, and replay/fork/export semantics;
- MCP/LSP and plugin contracts.

No task in this roadmap implements new user-facing product features. Feature
work that depends on a milestone may start only after that milestone's exit
gate passes.

## 2. Target architecture summary

| Layer | Responsibility | Primary target modules |
| --- | --- | --- |
| L0 Platform and kernel | OS/SBCL adaptation, context/DI, lifecycle, scopes/effects, plugin kernel, error and restart policy | `kernel`, `kernel/platform` |
| L1 Shared contracts | Provider-neutral IR, JSON, transport, event registry, config schema, telemetry context, cross-domain protocol contracts | `foundation` |
| L2 Capability domains | Model gateway, security, execution, tools, builtins, persistence, session, content, agent runtime, agent lifecycle, orchestration, workflow, skills, integrations, observability, future memory/governance/DSL | `llm`, `security`, `execution`, `tools`, `builtins`, `persistence`, `session`, `content`, `agent`, `agent-lifecycle`, `orchestration`, `workflow`, `skills`, `integrations`, `observability` |
| L3 Application and control plane | Composition root, management, application services, control host/plane, protocol adapters | `runtime`, `management`, `services`, `control`, `protocols` |
| L4 Experience and operations | CLI, Emacs, future workbench/devtools, testing and simulation, deployment operations | `cli`, `emacs`, `devtools`, `testing`, `scripts` |

Target dependency direction:

```text
kernel
  -> foundation
      -> capability domains
          -> runtime
              -> management
              -> services
                  -> control
                  -> protocols
                      -> cli
                          -> product

Rules:
- Capability domains must not import control, runtime, services, protocols, cli, or product.
- Core layers must not depend on concrete providers, storage backends, execution backends, exporters, or UI.
- UI, Emacs, CLI, and future workbench code may use only application services or public protocol clients.
- Runtime is the composition root; it may depend on capability modules, but no capability module may depend on runtime.
```

ASDF granularity rule:

- Keep the existing coarse systems and make module boundaries strict with
  packages, directories, protocols, and architecture tests first.
- Promote code to a new ASDF system only when there is an independent
  dependency direction, optional loading requirement, distribution seam, or
  replaceable implementation boundary.
- Do not copy the many micro-systems proposed independently by RFC-0002–0018
  into a single product with dozens of tiny ASDF files.
- Keep all systems and packages under the lowercase kebab-case naming rule and
  share the product version.

## 3. How to execute this roadmap

### Task metadata

- **Priority P0**: prerequisite or structural boundary. Must finish before
  dependent feature work or before starting a dependent refactoring task.
- **Priority P1**: core consolidation after P0. Can run in parallel when tasks
  touch disjoint modules and do not conflict on protocols or ASDF files.
- **Priority P2**: hygiene and follow-up optimization. Can be scheduled after
  its dependencies without blocking product features.
- **Size S**: up to one focused day; localized documentation or test work.
- **Size M**: roughly two to four days; one module boundary or protocol.
- **Size L**: roughly five to eight days; cross-module migration. Split an L
  task into smaller tasks if it cannot be completed and reviewed in one change.
- **Status**: `Planned`, `In progress`, `Blocked`, or `Done`. A task is
  `Done` only after its acceptance criteria and the definition of done below
  are satisfied.

### Definition of done for every task

1. The change is focused on the named boundary; no unrelated module is
   rewritten.
2. Relevant FiveAM tests exist and fail without the change when practical;
   deterministic tests run offline by default.
3. Compilation produces zero new warnings.
4. Architecture dependency tests pass and introduce no new cycle or forbidden
   edge.
5. Affected documentation is updated in the same change.
6. Compatibility surfaces listed in section 1 are preserved, or an ADR and
   migration path are included.
7. `git diff` is reviewed; temporary files and generated artifacts are removed.

### Milestone gates and freeze rule

Each milestone ends with an explicit exit gate. Do not start a task whose
dependency is not `Done`; do not implement a product feature on a boundary that
is scheduled to move until the owning milestone gate has passed.

During R0–R6, new domain logic must not be added to the current monolith
packages (`src/control`, `src/orchestration`, `src/session`) unless the task is
a migration task. New code goes into the target module or a protocol module
first. The baseline metrics and frozen baseline are recorded in
[Architecture Baseline Metrics](architecture-baseline.md) and reproduced with
`./scripts/architecture-metrics.sh`.

### Recommended order and parallel tracks

```text
R0 (architecture guardrails and contract inventory)
  -> R1 (shared event, definition, and runtime contracts)
      |- R2 (persistence and content) -----------------------+
      |- R3 (security, execution, tools, builtins) ---------+-> R4 (orchestration, workflow, skills)
      |- R5-01 (observability extraction) -------------------+        |
      |                                                               |
      +---------------------------------------------------------------+-> R5 (runtime, services, control, protocols, config)
                                                                                  -> R6 (hygiene and future RFC integration)
```

- **Critical path:** R0 → R1 → R2/R3 → R4 → R5 → R6.
- **Parallelizable:** after R1, R2 and R3 are mostly independent. R5-01
  (observability) can start once R1-01 and R0-03 are complete if its module
  ownership is settled.
- **Must stay ordered:** R2-02 and R3-03 must precede R4-03; R3-04 and R4-05
  must precede R5-02; R5-04/R5-05/R5-06 must precede R5-07 and R6-03.
- If parallel work would edit the same protocol or ASDF file, land the
  protocol-owning task first and rebase the dependent task.

## 4. Milestone R0 — Architecture guardrails and contract inventory (P0)

Goal: establish enforceable module boundaries, a reviewed contract inventory,
and baseline metrics before moving code. This milestone makes regressions
visible immediately.

| ID | Task | Priority | Size | Depends on | Acceptance criteria | Status |
| --- | --- | --- | --- | --- | --- | --- |
| R0-01 | Publish target module ownership and dependency matrix. Add an ADR that records the target layers, allowed import directions, ASDF extraction rule, and ownership of existing directories. | P0 | S | — | `docs/architecture.md` and an ADR contain the ownership matrix; reviewers approve the target boundaries; no runtime code changes. | Done |
| R0-02 | Add package dependency graph extraction and cycle guard. Derive package edges from existing `defpackage` relationships and add an architecture test that fails on any package-level dependency cycle. | P0 | M | R0-01 | The check runs offline; reports package edges and cycles; a seeded cycle test proves it fails; current baseline is recorded. | Done |
| R0-03 | Add forbidden-dependency rules. Enforce capability domains cannot import `control`, `runtime`, `services`, `protocols`, `cli`, or `product`; core layers cannot import concrete adapters; UI cannot reach internal state. Temporary exceptions must be explicit and assigned a removal milestone. | P0 | M | R0-02 | Architecture tests fail on each forbidden edge; allowlist entries include owner and removal milestone; no unlisted violations exist. | Done |
| R0-04 | Inventory cross-domain contracts and duplication. Document current events, definitions, requests/results, security/approval decisions, configuration schemas, and persistence codecs with owner, producers, consumers, and target protocol. | P0 | M | R0-01 | The inventory is linked from the architecture docs; every duplicated config/policy/event path has a target owner and migration task ID. | Done |
| R0-05 | Capture baseline metrics and add the refactoring freeze rule. Record per-package export counts, large-file hotspots, and forbidden-edge baseline; document the rule that new domain logic does not enter old monoliths during R0–R6. | P1 | S | R0-02 | A reproducible metrics report exists; baseline is stored; the freeze rule is documented in the developer guide and roadmap. | Done |

Exit gate R0:

- Architecture tests run as part of the standard quality gate and fail on new
  package cycles or forbidden edges.
- R0-04 inventory is reviewed and provides the contract inputs for R1–R3.
- Baseline metrics and the freeze rule are documented.

## 5. Milestone R1 — Shared protocols, events, and definitions (P0)

Goal: move cross-domain contracts into explicit protocol modules so event
serialization, definition registration, and agent context no longer depend on
concrete implementations.

| ID | Task | Priority | Size | Depends on | Acceptance criteria | Status |
| --- | --- | --- | --- | --- | --- | --- |
| R1-01 | Define the shared event envelope, descriptor, version/upcaster, and registry API in the foundation protocol layer. | P0 | M | R0-04 | Event metadata/version/upcasting APIs exist without importing agent or session classes; registration and duplicate/version conflict conditions have tests. | Done |
| R1-02 | Migrate session/agent/workflow event serialization to registered descriptors and codecs. Remove direct imports of agent event classes from serializers and persistence paths. | P0 | M | R1-01, R0-03 | Event codecs register through the protocol; serialization tests cover old and current event versions; existing session event JSON compatibility is preserved. | Done |
| R1-03 | Define the agent runtime protocol: run state and transitions, context hooks, event query, tool dispatch, and lifecycle observations. The agent loop implements this protocol. | P0 | M | R0-04 | Protocol package/module has no concrete provider, session, or control dependency; fake runtime conformance tests pass; callers depend on the protocol. | Done |
| R1-04 | Define a shared definition descriptor and registry contract (identity, version, schema, source, owner, status, lifecycle) and adapt agent, tool, workflow, policy, and skill definitions to it. | P0 | M | R0-04 | A common definition contract and validation tests exist; duplicate registry semantics are identified and either mapped or marked for removal; versioning behavior is documented. | Done |
| R1-05 | Decouple `context` from the agent implementation. Keep pure prompt/token-budget/compaction/artifact logic dependent on protocols; keep agent-specific governance/event integration in an agent bridge. | P0 | M | R1-03 | `ailh-context` no longer imports concrete `ailh-agent` implementation classes; context behavior tests pass; architecture test protects the boundary. | Done |
| R1-06 | Add protocol conformance fixtures and tests for event codecs, definition registries, and runtime protocol. Update the new-module checklist with the contract registration points. | P0 | M | R1-01, R1-02, R1-03, R1-04, R1-05 | Conformance suite passes offline; a sample module uses the contracts end-to-end; zero compiler warnings. | Done |

Exit gate R1:

- Cross-domain events use the shared envelope/registry contract.
- Agent runtime and definition contracts are explicit and testable without
  concrete providers or persistence implementations.
- Context no longer depends on agent implementation internals.

## 6. Milestone R2 — Persistence and content/attachments (P0/P1)

Goal: make persistence a protocol-independent infrastructure module and remove
business-domain imports from storage/recovery code. Session remains the sole
business persistence core for the current product scope.

| ID | Task | Priority | Size | Depends on | Acceptance criteria | Status |
| --- | --- | --- | --- | --- | --- | --- |
| R2-01 | Extract persistence into `src/persistence/` (and a system only if dependency and loading checks justify it): protocol, repositories, event store, outbox/inbox, checkpoints, definitions, recovery, leases, and adapters. | P0 | L | R1-01, R1-04 | New module owns those files; its dependencies are limited to kernel/foundation/protocol layers; ASDF and tests compile cleanly. | Done |
| R2-02 | Invert persistence-to-domain dependencies using snapshot/codec registration. Session, agent, and orchestration register their own codecs and snapshots; persistence imports no agent or session implementation. | P0 | L | R1-02, R2-01 | Persistence package has no `ailh-agent` or `ailh-session` import; recovery/replay/fork tests pass; architecture test forbids the reverse edge. | Done |
| R2-03 | Consolidate store/backend abstractions. Unify session file/memory store behavior with the persistence adapter contract while preserving file format compatibility and documenting migrations if a format changes. | P1 | M | R2-01, R2-02 | One adapter contract is used by memory/file tests; duplicate store layers are removed; format compatibility or migration tests are documented. | Done |
| R2-04 | Extract content/artifacts/attachments into a shared module with explicit artifact identity, locator, media-type, and digest contracts. Migrate session attachments and consumers. | P1 | M | R0-03, R1-04 | Content/artifact contract is independent of session internals; tests cover storage, resolution, missing/corrupt artifact conditions, and cleanup. | Done |
| R2-05 | Add persistence conformance and recovery tests for memory/file backends: checkpoints, outbox/inbox, idempotency, leases, reconciliation, and session replay/export/fork. | P0 | M | R2-01, R2-02, R2-03 | Backend contract suite is reusable for future PostgreSQL adapters; tests are deterministic and clean temporary directories. | Done |

Exit gate R2:

- Persistence can be loaded and tested independently of agent/session.
- Session replay/recovery semantics and file formats remain compatible.
- Artifact/content contracts no longer live in session internals.

## 7. Milestone R3 — Security, execution, tools, and builtins (P0/P1)

Goal: separate security decisions from execution backends and tool
definitions, and move first-party builtins out of the control plane.

| ID | Task | Priority | Size | Depends on | Acceptance criteria | Status |
| --- | --- | --- | --- | --- | --- | --- |
| R3-01 | Extract `src/security/` from execution security code: principal, capability, policy, decision, audit. Execution, tools, agent, and workflow depend on the security protocol. | P0 | M | R0-03, R1-04 | Security module contains no execution backend implementation; reverse imports are gone; tests cover capability/decision/audit behavior. | Done |
| R3-02 | Unify the decision and approval pipeline. Define one entry for authorization, approval, governance hooks, and execution constraints; route tool pipeline, execution service, workflow approvals, and control approvals through it. | P0 | L | R3-01 | Fail-closed behavior, approval, timeout, denial, and audit correlation tests pass; duplicate policy checks are removed or delegated; no bypass path exists. | Done |
| R3-03 | Move execution adapters from tools to `src/execution/adapters/`: terminal, browser, worktree, and run-code adapters, including their configuration. Tools depend on execution protocol only. | P0 | M | R1-04, R3-01 | `ailh-tools` imports no execution adapter implementation; adapter/config tests move with code; execution conformance tests pass. | Done |
| R3-04 | Extract first-party builtins from `src/control/builtins/` to `src/builtins/`. Register them through the tool/runtime registry with no control dependency. | P1 | M | R3-02, R3-03 | Builtins system/module has no control import; tools are registered through public registries; CLI/acceptance tests remain green. | Done |
| R3-05 | Add security and execution conformance tests: no bypass, timeout/cancel, sandbox/quota policy, audit correlation, and portability boundaries. | P0 | M | R3-01, R3-02, R3-03, R3-04 | Tests cover allowed/denied/uncertain policies and external adapter errors; platform-specific code stays behind platform/transport adapters. | Done |
| R3-06 | Document extension seams for future identity/authorization/trust (RFC-0017) and governance/oversight (RFC-0018), keeping authorization and governance separate and outside execution adapters. | P1 | S | R3-02 | Architecture documentation and protocol comments identify extension points; no future feature implementation is bundled into R3. | Done |

Exit gate R3:

- Security, execution, tools, and builtins have explicit one-way boundaries.
- Tool execution cannot bypass the centralized decision/approval pipeline.
- Execution adapters are owned by execution, not tools.

## 8. Milestone R4 — Orchestration, workflow, and skills (P1)

Goal: split orchestration into independent coordination, durable workflow, and
skill capabilities, and move product-specific glue out of the core.

The R4-01 export audit, group ownership mapping, and approved facade/package
budgets are recorded in the
[Orchestration Export Split Plan](orchestration-split-plan.md).

| ID | Task | Priority | Size | Depends on | Acceptance criteria | Status |
| --- | --- | --- | --- | --- | --- | --- |
| R4-01 | Audit orchestration exports and produce a split plan. Map current exports to protocol, task/registry, coordination, workflow, skills, subagent, and product-adapter groups; approve a minimal public facade and export budget. | P0 | M | R0-05, R1-04 | Mapping is reviewed; target facade export list is documented; architecture/export budget check exists. | Done |
| R4-02 | Move `product-*` integration files out of orchestration into control/services or a product adapter. Core orchestration must not reference runtime/control product glue. | P1 | M | R4-01 | No `product-*` files remain in orchestration core; control-to-orchestration dependency direction is one-way; tests pass. | Done |
| R4-03 | Extract workflow into `src/workflow/`: definitions, planning/compiler, DAG execution, durable state/checkpoint/recovery, timers/signals, retry/compensation, and approvals. | P1 | L | R2-02, R3-03, R4-01 | Workflow depends on capability protocols only; durable execution, ordering, and recovery tests pass; no orchestration internal imports. | Done |
| R4-04 | Extract skills into `src/skills/`: skill definition, catalog, selection, lazy loading, and capability binding. Workflow and orchestration consume skills through protocol. | P1 | M | R1-04, R4-01 | Skill tests cover discovery, selection, missing skills, and version/conflict conditions; no control dependency. | Done |
| R4-05 | Slim orchestration core to registry, tasks/DAG, groups, messaging, coordinator, supervisor, handoff, strategies, aggregation, and blackboard. Split large files by responsibility and enforce the export budget. | P1 | L | R4-02, R4-03, R4-04 | Workflow/skills/product code is no longer imported by orchestration; package exports are reduced to the approved facade; architecture tests pass. | Done |
| R4-06 | Add orchestration/workflow/skills conformance tests for deterministic scheduling, DAG validation, durable recovery, approvals, and skill selection. | P1 | M | R4-05 | Tests run offline and deterministically; cross-module dependency guard passes; docs updated. | Done |

Exit gate R4:

- Orchestration, workflow, and skills can be loaded and tested independently.
- Product integration glue lives in the application/control layer.
- No circular or reverse dependencies remain among these modules.

## 9. Milestone R5 — Runtime, services, control, observability, and config (P1)

Goal: turn the internals of `ailh-control` into clear application and
observability modules, make runtime the composition root, and unify
configuration handling.

| ID | Task | Priority | Size | Depends on | Acceptance criteria | Status |
| --- | --- | --- | --- | --- | --- | --- |
| R5-01 | Extract observability into `src/observability/`: span/event bridge, exporters/OTLP, provenance/cost hooks, and future evaluation/quality seams. Keep generic telemetry context in foundation. | P1 | M | R0-03, R1-01 | Domains do not import exporter implementation; observability is independently testable; telemetry correlation tests pass. | Done |
| R5-02 | Extract the runtime composition root into `src/runtime/`: profile/config normalization, system assembly, capability registration, and runtime reports. | P1 | L | R3-04, R4-05, R5-01 | Capability modules do not import runtime; composition tests pass; old callers use the new entry points without behavior changes. | Done |
| R5-03 | Split management into `src/management/`: profiles, bundles, plugin store/management, and health. | P1 | M | R5-02 | Management depends only on runtime/service protocols; no control host or capability internal imports; tests cover profile and health errors. | Done |
| R5-04 | Split services, control, and protocols: `src/services/` application facade; `src/control/` control host/plane/client/transport/inspect/human-command; `src/protocols/` ACP/SDK JSON-RPC/control wire adapters. | P1 | L | R5-02 | Packages have one-way dependencies; control wire adapters use public services; architecture tests reject internal imports from protocol clients. | Done |
| R5-05 | Unify configuration schema metadata and effective configuration resolution. Domain modules declare schema/defaults/validation; foundation/runtime handles layering, normalization, and effective values. | P1 | L | R5-02 | Duplicate normalize helpers are removed or delegate; profiles/layer precedence tests pass; errors identify layer, key, and source. | Done |
| R5-06 | Adapt CLI and Emacs integrations to public application services/protocol clients only. Keep human commands separate from query operations for a future workbench. | P1 | M | R5-04 | CLI/Emacs code imports no capability internals or mutable runtime state; command/query boundaries are documented and tested. | Done |
| R5-07 | Add application/control/observability contract tests: profile precedence, control lifecycle, query/command separation, and span/event correlation. | P1 | M | R5-03, R5-04, R5-05, R5-06 | Contract tests pass offline; docs and architecture links updated; no new warnings. | Done |

Exit gate R5:

- Runtime is the composition root and is not imported by capability modules.
- Observability, management, services, control, protocols, and CLI have clear
  one-way dependencies.
- Configuration has one validation/normalization path.

## 10. Milestone R6 — Hygiene and future RFC integration (P1/P2)

Goal: split remaining oversized files, codify the module template, map future
RFCs onto the stabilized boundaries, and close the refactoring series without
temporary exceptions.

| ID | Task | Priority | Size | Depends on | Acceptance criteria | Status |
| --- | --- | --- | --- | --- | --- | --- |
| R6-01 | Split persistence recovery and MCP client files by responsibility (state, protocol, transport, handlers) after R2 extraction. | P2 | M | R2-05 | Public behavior and tests are unchanged; files stay below the project file-size threshold; responsibilities are documented. | Done |
| R6-02 | Split execution remote and orchestration task/coordination files by responsibility after R3/R4 extraction. | P2 | M | R3-05, R4-05 | Behavior/tests remain unchanged; module ownership and dependency direction are preserved. | Done |
| R6-03 | Split foundation config schema and application service files by responsibility after R5 config/service extraction. | P2 | M | R5-04, R5-05 | Public packages remain stable; tests pass; no implementation logic remains in facade files. | Done |
| R6-04 | Add the new-module template and compliance tests. Document protocol/model/conditions/validation/runtime/adapters/tests/docs structure in both developer guides; enforce layer, package, and documentation rules in architecture tests. | P1 | M | R5 exit gate | Template contains a minimal example module or fixture; compliance tests fail when a new module omits boundaries or required docs. | Done |
| R6-05 | Map future RFC modules (M36–M40) to the stabilized target modules: memory, DSL, evaluation/workbench/testing, identity/governance, and image/deployment/HA. | P1 | M | R5 exit gate | A table assigns each RFC domain to owner modules/protocols/dependencies; `docs/roadmap.md` M36–M40 and architecture docs reference the boundaries; no feature code is added. | Done |
| R6-06 | Final verification and series closeout. Remove temporary dependency allowlists, run the complete quality gate, and record final metrics and residual waivers (expected: none). | P0 | S | R6-01, R6-02, R6-03, R6-04, R6-05 | `./scripts/check.sh` passes with zero warnings; architecture tests pass with no temporary exceptions; metrics and known limitations are recorded. | Done |

Exit gate R6:

- No temporary architecture allowlist entries remain.
- The full repository quality gate passes.
- Future RFC work has explicit module ownership and dependency rules.
- This roadmap and the architecture/developer docs reflect the final
  implementation state.

R6-06 closeout record: the advanced execution adapter port lives in
`src/execution/execution-core/advanced.lisp` with adapter methods in
`src/execution/adapters/advanced-protocol.lisp`, shared HTTP secret redaction
lives in `src/foundation/transport/http.lisp`, and
`*dependency-rule-exceptions*` is empty. Final reproducible metrics are 38
packages, 202 package edges, 0 cycles, 5751 exported symbols, 401 production
source files, and 105593 production lines; residual architecture waivers and
unresolved closeout TODOs are none. The complete `./scripts/check.sh` gate
passes with zero compiler warnings and 18746 FiveAM checks (18744 pass, 2
opt-in live-provider skips, 0 failures). The subsequent post-R6 compatibility
cleanup (ADR-0138) removed the `ailh-attachments` package, package-level
compatibility re-exports, the M5 `session-store` facade, and CLI attachment
compatibility helpers; the subsequent configuration-ownership cleanup
(ADR-0139) removed the kernel layered-config implementation and added the
minimal kernel configuration protocol, leaving 37 packages, 211 package edges,
0 cycles, 5365 exported symbols, 399 production source files, and 104631
production lines with no residual compatibility shims. The ASDF granularity
split (ADR-0140) then promoted `ailh-platform`, `ailh-llm-providers`,
`ailh-agent-protocol`, `ailh-agent-codec`, `ailh-context`, and
`ailh-context-bridge` to standalone systems with exact package-derived direct
dependencies (31 production module systems, 35 canonical ASDF systems), added
the system-vs-package boundary test, and left the package graph and production
metrics unchanged. The service-owned facade cleanup (ADR-0141) then replaced
the 12 lower-layer re-exports in `ailh-services` with service-owned APIs,
removed two duplicate service export entries, and added
`src/services/conditions.lisp`, leaving 37 packages, 211 edges, 0 cycles, with
5363 export entries, 400 source files, and 104794 production lines. The
dependency and package hygiene cleanup (ADR-0142) then pruned stale package
imports, removed duplicate package definitions, flattened the control host
service files into `src/control/host-*.lisp`, removed the stale
`ailh-control -> ailh-orchestration`,
`ailh-agent-lifecycle -> ailh-agent-protocol`, and
`ailh-builtins -> ailh-telemetry` edges, and froze the `ailh-kernel` (365) and
`ailh-services` (183) export budgets; current production metrics are 37
packages, 208 edges, 0 cycles, 5362 export entries, 400 source files, and
103930 production lines. The full gate passes with 19178 FiveAM checks (19176
pass, 2 opt-in live-provider skips, 0 failures).

## 11. Final completion criteria

The R0–R6 refactoring series is complete only when all of the following are
true:

1. Every task is `Done` with its acceptance criteria verified.
2. Architecture tests enforce package cycles, layer direction, and forbidden
   implementation imports without temporary exceptions.
3. Capability modules depend on contracts, not on control/runtime/UI or
   concrete adapters.
4. Persistence, security, execution adapters, builtins, workflow, skills,
   observability, runtime, services, and control have clear ownership and
   one-way dependencies.
5. Event, definition, and configuration contracts have a single authoritative
   registration/validation path.
6. Full quality gates pass with zero compiler warnings; test results and known
   limitations are reported honestly.
7. Future M36–M40 work can be implemented in the assigned module/protocol
   boundary without adding cross-cutting changes to the old monoliths.
