# AILisp Harness RFCs

This directory contains the AILisp Harness architecture and design RFC series.

Each RFC is maintained as a single English document (`.md`). Technical
identifiers, code blocks, diagrams, and DSL/JSON/Lisp examples are preserved
verbatim.

See the [RFC Glossary](./glossary.md) for canonical terminology used across the
31 RFCs (RFC-0000–RFC-0030; term, definition, and primary RFC references).

RFCs are numbered in architecture and implementation dependency order:
foundation (RFC-0000–RFC-0001), core kernel, plugin lifecycle, service/event
and composition contracts (RFC-0002–RFC-0005), runtime, agent, domain, data,
quality and governance capabilities (RFC-0006–RFC-0024), and live programming,
evolution, recursive inference, recovery, capability discovery and production
isolation (RFC-0025–RFC-0030). Later RFCs build on the contracts and boundaries
defined earlier unless their relationship section explicitly narrows the scope.
The runtime architecture series (RFC-0002–RFC-0005, RFC-0007–RFC-0010,
RFC-0025–RFC-0030) remains consistent with the All-Plugin composition model.
Phase 2 implementation interfaces derived from RFC-0006, RFC-0007, RFC-0009,
RFC-0010, RFC-0012, RFC-0015, RFC-0021, RFC-0022, RFC-0028, and RFC-0030 are
frozen in [Phase 2 contracts](../phase-2-contracts.md) and ADR D40–D45.

All RFCs use the All-Plugin Runtime composition model (RFC-0008):
replaceable product capabilities are provided by built-in core plugins or
extension plugins in a service-driven plugin tree booted by the capability-free
bootstrap host. Layered ASDF modules, packages, and protocol/service-definition
libraries remain implementation substrate; profiles compose plugins through the
canonical `:configuration`, `:bundles`, and `:plugins` sections plus optional
`:extends`/`:patches`/`:governance`. Component diagrams in the RFCs describe
service-provider domains rather than hardwired runtime modules.

| RFC | Document | Topic | Status | Implementation |
| --- | --- | --- | --- | --- |
| RFC-0000 | [RFC-0000](./RFC-0000-lisp-engineering-standard.md) | Common Lisp engineering standard | Accepted | Refactored |
| RFC-0001 | [RFC-0001](./RFC-0001-ailisp-harness-architecture.md) | AILisp Harness architecture and runtime specification | Accepted | Partial |
| RFC-0002 | [RFC-0002](./RFC-0002-minimal-kernel-runtime.md) | Minimal Kernel and Runtime Architecture | Accepted | Refactored |
| RFC-0003 | [RFC-0003](./RFC-0003-plugin-lifecycle.md) | Plugin Lifecycle, Context, Scope and Effects | Accepted | Refactored |
| RFC-0004 | [RFC-0004](./RFC-0004-service-event.md) | Service Registry and Event System | Accepted | Refactored |
| RFC-0005 | [RFC-0005](./RFC-0005-profiles-bundles.md) | Plugin Composition, Profiles and Bundles | Accepted | Refactored |
| RFC-0006 | [RFC-0006](./RFC-0006-gateway-provider.md) | Model Gateway and Provider Protocol | Accepted | Refactored |
| RFC-0007 | [RFC-0007](./RFC-0007-agent-runtime-lifecycle.md) | Agent Execution Runtime and Run Lifecycle | Accepted | Refactored |
| RFC-0008 | [RFC-0008](./RFC-0008-plugin-lifecycle.md) | Plugin Packaging and Plugin Manager | Accepted | Refactored |
| RFC-0009 | [RFC-0009](./RFC-0009-runtime-context.md) | Agent Runtime and Context Management | Accepted | Refactored |
| RFC-0010 | [RFC-0010](./RFC-0010-session-workspace-task.md) | Session, Workspace, Task and Artifact Domain Model | Accepted | Refactored |
| RFC-0011 | [RFC-0011](./RFC-0011-orchestration-coordination.md) | Multi-Agent Orchestration and Coordination | Draft | Refactored |
| RFC-0012 | [RFC-0012](./RFC-0012-execution-isolation.md) | Execution Backend and Security Isolation | Accepted | Refactored |
| RFC-0013 | [RFC-0013](./RFC-0013-memory-knowledge.md) | Memory Architecture and Knowledge Management | Draft | Refactored |
| RFC-0014 | [RFC-0014](./RFC-0014-dsl-native-programming.md) | Agent DSL and Lisp-Native Programming Model | Draft | Refactored |
| RFC-0015 | [RFC-0015](./RFC-0015-persistence-event-recovery.md) | Persistence and Event Sourcing Substrate | Accepted | Refactored |
| RFC-0016 | [RFC-0016](./RFC-0016-lisp-image-lifecycle.md) | Development Environment and REPL Integration | Draft | Baseline |
| RFC-0017 | [RFC-0017](./RFC-0017-observability-tracing-evaluation-quality.md) | Observability, Tracing, Evaluation and Agent Quality | Draft | Baseline |
| RFC-0018 | [RFC-0018](./RFC-0018-deployment-operations-ha.md) | Deployment, Operations and High Availability | Draft | Baseline |
| RFC-0019 | [RFC-0019](./RFC-0019-experience-debugging-workbench.md) | Developer Experience, Interactive Debugging and Agent Development Workbench | Draft | Baseline |
| RFC-0020 | [RFC-0020](./RFC-0020-testing-simulation-reliability.md) | Agent Testing, Simulation and Reliability Engineering | Draft | Baseline |
| RFC-0021 | [RFC-0021](./RFC-0021-workflow-planning-execution.md) | Agent Workflow, Planning and Durable Execution | Draft | Refactored |
| RFC-0022 | [RFC-0022](./RFC-0022-skills-tool-marketplace.md) | Agent Skills, Tool Discovery and Capability Marketplace | Draft | Refactored |
| RFC-0023 | [RFC-0023](./RFC-0023-identity-authorization-trust.md) | Agent Identity, Authorization and Trust Management | Accepted | Refactored |
| RFC-0024 | [RFC-0024](./RFC-0024-governance-oversight-policy.md) | Agent Governance, Human Oversight and Policy Lifecycle Management | Draft | Baseline |
| RFC-0025 | [RFC-0025](./RFC-0025-lisp-live-programming.md) | Lisp Image, Live Programming and Runtime Introspection | Proposed | Baseline |
| RFC-0026 | [RFC-0026](./RFC-0026-self-modification.md) | Self-Modification, Code Validation and Recovery | Proposed | Planned |
| RFC-0027 | [RFC-0027](./RFC-0027-RLM-recursive-runtime.md) | RLM and Recursive Inference Runtime | Proposed | Planned |
| RFC-0028 | [RFC-0028](./RFC-0028-checkpoint-undo-recovery.md) | Execution Checkpoint, Undo and Recovery | Proposed | Baseline |
| RFC-0029 | [RFC-0029](./RFC-0029-discovery-composition.md) | Generic Capability Catalog, Query and Provider Resolution | Proposed | Baseline |
| RFC-0030 | [RFC-0030](./RFC-0030-runtime-isolation.md) | Production Runtime Isolation and Security Boundaries | Proposed | Baseline |

RFC-0006 acceptance evidence and non-blocking post-0.5.0 hardening follow-ups are tracked in the [RFC-0006 gap matrix](../rfc-0006-gap-matrix.md).

## RFC metadata schema

Every RFC starts with the same two-column metadata table. Required fields and
value formats are:

| Field | Format |
| --- | --- |
| RFC | Four-digit RFC number matching the filename |
| Title | Title matching the H1 heading |
| Status | Design lifecycle: `Draft`, `Proposed`, `Accepted`, or `Superseded` |
| Implementation | Roadmap maturity: `Planned`, `Partial`, `Baseline`, or `Refactored` |
| Category | Architecture/domain category |
| Version | Semantic version `MAJOR.MINOR.PATCH` |
| Depends On | Direct contract RFCs as `RFC-NNNN` list, or `None` |
| Related RFCs | Non-dependency related RFCs as `RFC-NNNN` list, or `None` |

`Status` is the design approval state; `Implementation` mirrors the RFC refactor
status in [../roadmap.md](../roadmap.md) and is checked by repository tests.
Optional additional metadata rows may follow the required rows in the same
table format. RFC headers are validated by architecture tests, including
filename/title/number consistency, status/version vocabulary, dependency and
related-RFC syntax, acyclic direct dependencies, and README/roadmap
synchronization.

## Conventions

- Canonical filename: `RFC-NNNN-topic.md`.
- RFC numbering follows architecture and implementation dependency order; insert new RFCs in dependency order with a documented migration when renumbering is required.
- RFC `Depends On` headers list only the contract RFCs directly consumed by that RFC's normative interfaces; background, integration, or later references belong in relationship sections or `Related RFCs`, not in the dependency list.
- RFC-0003 is the sole plugin lifecycle semantics authority; RFC-0008 owns packaging, manifest v2, Plugin Manager implementation, and lifecycle entry points that consume RFC-0003.
- Ownership boundaries follow ADR D52: RFC-0023 owns identity/authorization/auth-capability/Trust/Tenant and the Security Manager; RFC-0012 consumes those decisions for execution isolation; RFC-0024 owns governance; RFC-0030 owns isolation providers. RFC-0007 owns Run/Step lifecycle, RFC-0009 owns immutable Agent Definitions/Registry and Context, and RFC-0010 owns Session/Workspace/Task/Artifact; there is no mutable Agent Instance/Agent State or persistent Turn entity. RFC-0004 owns the sole Service Registry/Event System; RFC-0015 owns persistence storage primitives and RFC-0028 owns execution recovery semantics.
- The frozen implementation baseline is RFC-0002, RFC-0003, RFC-0004, RFC-0005, and RFC-0008; implementation proceeds in dependency order: RFC-0007 Run execution substrate, then RFC-0009 Agent Runtime/Context, then RFC-0010 Session/Workspace/Task/Artifact domain layer. New Kernel mechanisms require an explicit ADR, at least two independent upper-layer consumers, and a versioned compatibility/migration plan (ADR D51).
- RFCs retain consistent heading structure, section numbering, and fenced code blocks.
- Code, diagrams, protocol fields, identifiers, and DSL examples remain unchanged.
- RFC-0000–0001, RFC-0002–0007, RFC-0009–0010, and RFC-0025–0030 were drafted in English; RFC-0008 and RFC-0011–0024 were originally drafted in Chinese and translated to English. The English `.md` files are canonical.
- Terminology follows [glossary.md](./glossary.md); code and protocol identifiers are never translated.
