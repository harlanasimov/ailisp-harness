# Roadmap

The roadmap is organized into bounded milestones that can be planned,
implemented, tested, and reviewed independently. The current runtime follows
the All-Plugin architecture described in [Architecture](architecture.md);
future domain ownership and dependency boundaries are recorded in the
[Future RFC Module Map](future-module-map.md).

## Current product scope

AILisp Harness is a personal Agent platform focused on session-level chat and
automation. **Session is the sole business persistence core**; Context is
provided by core context plugin services over session event projections rather
than a separate persistent business model. The runtime composes capabilities
from built-in core plugins and extension plugins through layered profiles,
versioned service contracts, and the capability-free bootstrap host.

Implemented scope covers the plugin kernel and All-Plugin composition,
provider-independent model gateway and block streaming, guarded tools and
integrations, bounded agent/context runtime, durable sessions, skills,
workflows, orchestration, observability, and CLI/control/Emacs interfaces.

Cross-session memory, long-term project management, personal knowledge bases,
and the other future domains remain deferred to the RFCs listed below. M41–M44
also cover the runtime-architecture refinement RFCs (RFC-0019–RFC-0030)
introduced alongside RFC-0001–RFC-0018.

## Future milestones

### M36 — Memory and knowledge

- RFC-0007 memory and knowledge: working/episodic/semantic/procedural memory,
  scopes, provenance, retention/consolidation, hybrid retrieval, knowledge
  graph, and backend protocols.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M37 — Lisp-native DSL and definition versioning

- RFC-0008 declarative macros, compile-time validation, expansion
  introspection, versioned definition/activation helpers, and audit hooks over
  existing definition/config registries.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M38 — Evaluation, testing, and developer experience

- RFC-0011 evaluation and quality: datasets, evaluators, scoring, regression
  comparison, quality gates, and human feedback over observability/session
  records.
- RFC-0014 testing, simulation, and reliability: deterministic clock/provider/
  tool/environment fixtures, fault injection, contract suites, and reliability
  scenarios.
- RFC-0013 developer experience, debugging, and workbench: workbench read
  models/commands, trace explorer, agent inspector, definition studio, model
  playground, tool/memory/evaluation consoles.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M39 — Identity, authorization, trust, and governance

- RFC-0017 identity, authorization, and trust: identity/principal registry,
  authentication/credential providers, tenant/scope, delegation-chain/signed
  capability adapters, and trust evidence/federation while `ailh-security`
  remains the sole authorization owner.
- RFC-0018 governance, human oversight, and policy lifecycle: risk
  classification, behavior boundaries, governance profiles, policy lifecycle,
  dual approval, oversight sessions, emergency control, and deny-only
  governance hooks.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M40 — Image lifecycle, deployment, and high availability

- RFC-0010 Lisp image lifecycle and live programming: image
  model/lifecycle/identity/bootstrap, build manifest and artifact
  compatibility, FASL/package ownership validation, controlled hot update/
  rollback, and state migration.
- RFC-0012 deployment, operations, and high availability: deployment/upgrade/
  backup/restore/rolling/blue-green primitives, supervision, readiness,
  graceful shutdown, worker registration, scheduler-recovery coordination, and
  explicit HA ownership/failover.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M41 — Minimal kernel, plugin lifecycle, and service/event contracts

- RFC-0019 minimal kernel and runtime architecture: formalize kernel/runtime
  contracts for context, service registry, event dispatcher, fibers, effects,
  scopes, and plugin lifecycle without adding business capabilities.
- RFC-0020 plugin lifecycle, context, scope, and effects: lifecycle states and
  operations, dependency-aware activation/shutdown, context propagation,
  scoped resource ownership, and controlled effect-handler pipelines.
- RFC-0021 service registry and event system: service lifecycle and
  replacement, typed events, synchronous/asynchronous dispatch, handler
  failure isolation, and explicit in-memory delivery semantics.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M42 — Profiles, bundles, and capability discovery

- RFC-0022 plugin composition, profiles, and bundles: declarative composition
  resolution, deterministic dependency ordering, configuration precedence,
  composition lock manifests, profile switching, and governed activation.
- RFC-0029 capability discovery and runtime composition: capability contracts,
  capability registry, discovery/resolution queries, composition plans, and
  authorization-aware provider selection.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M43 — Agent runs, domain entities, recursive inference, and recovery

- RFC-0023 agent execution runtime and run lifecycle: Run Manager, run
  lifecycle states, replaceable Agent Loop, run context/scope, execution
  limits, run events, and failure handling.
- RFC-0024 session, workspace, task, and artifact domain model: distinct
  entities, lifecycles and relationships, storage-independent persistence, and
  authorization/governance integration.
- RFC-0027 RLM and recursive inference runtime: programmable context
  environment, recursive decomposition, inference budgets, result aggregation,
  and inference traces.
- RFC-0028 execution checkpoint, undo, and recovery: checkpoint metadata and
  integrity, reversible/compensatable/irreversible operations, execution
  journal, recovery plans, and controlled resumption.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

### M44 — Live programming, self-modification, and runtime isolation

- RFC-0025 Lisp image, live programming, and runtime introspection: image
  metadata/lifecycle/restore, definition management, controlled dynamic
  modification, and structured introspection.
- RFC-0026 self-modification, code validation, and recovery: Change/ChangeSet
  lifecycle, validation pipeline, risk-based approval, controlled deployment,
  and definition/plugin/image recovery.
- RFC-0030 production runtime isolation and security boundaries: isolation
  levels, trusted/untrusted execution domains, plugin trust, tenant/run
  isolation, filesystem/process/network restrictions, secret protection, and
  incident containment.
- Owner/interface/dependency boundaries: [Future RFC Module Map](future-module-map.md).

The [Future RFC Module Map](future-module-map.md) is the authoritative ownership
and dependency guide for all M36–M44 work; each implementation milestone must
satisfy its RFC acceptance criteria, documentation requirements, and the
quality gate in `./scripts/check.sh`.
