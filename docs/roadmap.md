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

Completed capabilities include:

- Plugin kernel, service/event registries, scoped contexts, transactional
  lifecycle, and safe plugin manifests.
- Provider-neutral model gateway with DeepSeek/OpenAI-compatible provider
  plugins, streaming, routing, retries, and token/cost accounting.
- Guarded tool pipeline, built-in filesystem/search/shell/web tools, MCP/LSP
  integrations, permissions, approvals, sandbox policy, and audit.
- Bounded agent loop, context governance/budgets/compaction, session
  persistence/replay/fork/export, and plugin composition metadata.
- Skills, durable workflows, orchestration/task/planning/jobs, subagents, and
  multi-agent coordination strategies.
- CLI/TUI, control protocol/ACP/SDK adapters, Emacs interface, diagnostics,
  health, OTLP observability, local plugin management, and layered profiles.
- All-Plugin composition: bootstrap host, core catalog/bundles, protected
  service contracts, session composition recording, lifecycle fault injection,
  performance baselines/caching, and architecture compliance gates.

Cross-session memory, long-term project management, personal knowledge bases,
and the other future domains remain deferred to the RFCs listed below.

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

The [Future RFC Module Map](future-module-map.md) is the authoritative ownership
and dependency guide for all M36–M40 work; each implementation milestone must
satisfy its RFC acceptance criteria, documentation requirements, and the
quality gate in `./scripts/check.sh`.
