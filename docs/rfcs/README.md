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

| RFC | Document | Topic | Status |
| --- | --- | --- | --- |
| RFC-0000 | [RFC-0000](./RFC-0000-lisp-engineering-standard.md) | Common Lisp engineering standard | Accepted — project foundation |
| RFC-0001 | [RFC-0001](./RFC-0001-ailisp-harness-architecture.md) | AILisp Harness architecture and runtime specification | Accepted |
| RFC-0002 | [RFC-0002](./RFC-0002-minimal-kernel-runtime.md) | Minimal Kernel and Runtime Architecture | Proposed |
| RFC-0003 | [RFC-0003](./RFC-0003-plugin-lifecycle.md) | Plugin Lifecycle, Context, Scope and Effects | Proposed |
| RFC-0004 | [RFC-0004](./RFC-0004-service-event.md) | Service Registry and Event System | Proposed |
| RFC-0005 | [RFC-0005](./RFC-0005-profiles-bundles.md) | Plugin Composition, Profiles and Bundles | Proposed |
| RFC-0006 | [RFC-0006](./RFC-0006-gateway-provider.md) | Model Gateway and Provider Protocol | Draft |
| RFC-0007 | [RFC-0007](./RFC-0007-agent-runtime-lifecycle.md) | Agent Execution Runtime and Run Lifecycle | Proposed |
| RFC-0008 | [RFC-0008](./RFC-0008-plugin-lifecycle.md) | Plugin Packaging and Lifecycle | Draft |
| RFC-0009 | [RFC-0009](./RFC-0009-runtime-context.md) | Agent Runtime and Context Management | Draft |
| RFC-0010 | [RFC-0010](./RFC-0010-session-workspace-task.md) | Session, Workspace, Task and Artifact Domain Model | Proposed |
| RFC-0011 | [RFC-0011](./RFC-0011-orchestration-coordination.md) | Multi-Agent Orchestration and Coordination | Draft |
| RFC-0012 | [RFC-0012](./RFC-0012-execution-isolation.md) | Execution Backend and Security Isolation | Draft |
| RFC-0013 | [RFC-0013](./RFC-0013-memory-knowledge.md) | Memory Architecture and Knowledge Management | Draft |
| RFC-0014 | [RFC-0014](./RFC-0014-dsl-native-programming.md) | Agent DSL and Lisp-Native Programming Model | Draft |
| RFC-0015 | [RFC-0015](./RFC-0015-persistence-event-recovery.md) | Persistence and Event Sourcing Substrate | Draft |
| RFC-0016 | [RFC-0016](./RFC-0016-lisp-image-lifecycle.md) | Development Environment and REPL Integration | Draft |
| RFC-0017 | [RFC-0017](./RFC-0017-observability-tracing-evaluation-quality.md) | Observability, Tracing, Evaluation and Agent Quality | Draft |
| RFC-0018 | [RFC-0018](./RFC-0018-deployment-operations-ha.md) | Deployment, Operations and High Availability | Draft |
| RFC-0019 | [RFC-0019](./RFC-0019-experience-debugging-workbench.md) | Developer Experience, Interactive Debugging and Agent Development Workbench | Draft |
| RFC-0020 | [RFC-0020](./RFC-0020-testing-simulation-reliability.md) | Agent Testing, Simulation and Reliability Engineering | Draft |
| RFC-0021 | [RFC-0021](./RFC-0021-workflow-planning-execution.md) | Agent Workflow, Planning and Durable Execution | Draft |
| RFC-0022 | [RFC-0022](./RFC-0022-skills-tool-marketplace.md) | Agent Skills, Tool Discovery and Capability Marketplace | Draft |
| RFC-0023 | [RFC-0023](./RFC-0023-identity-authorization-trust.md) | Agent Identity, Authorization and Trust Management | Draft |
| RFC-0024 | [RFC-0024](./RFC-0024-governance-oversight-policy.md) | Agent Governance, Human Oversight and Policy Lifecycle Management | Draft |
| RFC-0025 | [RFC-0025](./RFC-0025-lisp-live-programming.md) | Lisp Image, Live Programming and Runtime Introspection | Proposed |
| RFC-0026 | [RFC-0026](./RFC-0026-self-modification.md) | Self-Modification, Code Validation and Recovery | Proposed |
| RFC-0027 | [RFC-0027](./RFC-0027-RLM-recursive-runtime.md) | RLM and Recursive Inference Runtime | Proposed |
| RFC-0028 | [RFC-0028](./RFC-0028-checkpoint-undo-recovery.md) | Execution Checkpoint, Undo and Recovery | Proposed |
| RFC-0029 | [RFC-0029](./RFC-0029-discovery-composition.md) | Generic Capability Catalog, Query and Provider Resolution | Proposed |
| RFC-0030 | [RFC-0030](./RFC-0030-runtime-isolation.md) | Production Runtime Isolation and Security Boundaries | Proposed |

## Conventions

- Canonical filename: `RFC-NNNN-topic.md`.
- RFC numbering follows architecture and implementation dependency order; insert new RFCs in dependency order with a documented migration when renumbering is required.
- RFC `Dependencies` / `Depends On` headers list only the contract RFCs directly consumed by that RFC's normative interfaces; background, integration, or later references belong in relationship sections or `Related Specifications`, not in the dependency list.
- RFCs retain consistent heading structure, section numbering, and fenced code blocks.
- Code, diagrams, protocol fields, identifiers, and DSL examples remain unchanged.
- RFC-0000–0001, RFC-0002–0007, RFC-0009–0010, and RFC-0025–0030 were drafted in English; RFC-0008 and RFC-0011–0024 were originally drafted in Chinese and translated to English. The English `.md` files are canonical.
- Terminology follows [glossary.md](./glossary.md); code and protocol identifiers are never translated.
