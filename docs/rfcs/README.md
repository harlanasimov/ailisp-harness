# AILisp Harness RFCs

This directory contains the AILisp Harness architecture and design RFC series.

Each RFC is maintained as a single English document (`.md`). Technical
identifiers, code blocks, diagrams, and DSL/JSON/Lisp examples are preserved
verbatim.

See the [RFC Glossary](./glossary.md) for canonical terminology used across the
19 RFCs (term, definition, and primary RFC references).

All RFCs use the All-Plugin Runtime composition model (RFC-0004):
replaceable product capabilities are provided by built-in core plugins or
extension plugins in a service-driven plugin tree booted by the capability-free
bootstrap host. Layered ASDF modules, packages, and protocol/service-definition
libraries remain implementation substrate; profiles compose plugins through
`:plugin-bundles` and `:plugins` rows. Component diagrams in the RFCs describe
service-provider domains rather than hardwired runtime modules.

| RFC | Document | Topic | Status |
| --- | --- | --- | --- |
| RFC-0000 | [RFC-0000](./RFC-0000-lisp-engineering-standard.md) | Common Lisp engineering standard | Accepted — project foundation |
| RFC-0001 | [RFC-0001](./RFC-0001-ailisp-harness-architecture.md) | AILisp Harness architecture and runtime specification | Accepted |
| RFC-0002 | [RFC-0002](./RFC-0002-gateway-provider.md) | Model Gateway and provider protocol | Draft |
| RFC-0003 | [RFC-0003](./RFC-0003-runtime-context.md) | Agent Runtime and Context Management | Draft |
| RFC-0004 | [RFC-0004](./RFC-0004-plugin-lifecycle.md) | Plugin Packaging and Lifecycle | Draft |
| RFC-0005 | [RFC-0005](./RFC-0005-orchestration-coordination.md) | Multi-Agent Orchestration and Coordination | Draft |
| RFC-0006 | [RFC-0006](./RFC-0006-execution-isolation.md) | Execution Backend and Security Isolation | Draft |
| RFC-0007 | [RFC-0007](./RFC-0007-memory-knowledge.md) | Memory Architecture and Knowledge Management | Draft |
| RFC-0008 | [RFC-0008](./RFC-0008-dsl-native-programming.md) | Agent DSL and Lisp-Native Programming Model | Draft |
| RFC-0009 | [RFC-0009](./RFC-0009-persistence-event-recovery.md) | Persistence, Event Sourcing and Runtime Recovery | Draft |
| RFC-0010 | [RFC-0010](./RFC-0010-lisp-image-lifecycle.md) | Lisp Image Lifecycle, Live Programming and Development Environment | Draft |
| RFC-0011 | [RFC-0011](./RFC-0011-observability-tracing-evaluation-quality.md) | Observability, Tracing, Evaluation and Agent Quality | Draft |
| RFC-0012 | [RFC-0012](./RFC-0012-deployment-operations-ha.md) | Deployment, Operations and High Availability | Draft |
| RFC-0013 | [RFC-0013](./RFC-0013-experience-debugging-workbench.md) | Developer Experience, Interactive Debugging and Agent Development Workbench | Draft |
| RFC-0014 | [RFC-0014](./RFC-0014-testing-simulation-reliability.md) | Agent Testing, Simulation and Reliability Engineering | Draft |
| RFC-0015 | [RFC-0015](./RFC-0015-workflow-planning-execution.md) | Agent Workflow, Planning and Durable Execution | Draft |
| RFC-0016 | [RFC-0016](./RFC-0016-skills-tool-marketplace.md) | Agent Skills, Tool Discovery and Capability Marketplace | Draft |
| RFC-0017 | [RFC-0017](./RFC-0017-identity-authorization-trust.md) | Agent Identity, Authorization and Trust Management | Draft |
| RFC-0018 | [RFC-0018](./RFC-0018-governance-oversight-policy.md) | Agent Governance, Human Oversight and Policy Lifecycle Management | Draft |

## Conventions

- Canonical filename: `RFC-NNNN-topic.md`.
- RFCs retain consistent heading structure, section numbering, and fenced code blocks.
- Code, diagrams, protocol fields, identifiers, and DSL examples remain unchanged.
- RFC-0000–0003 originated in English; RFC-0004–0018 were originally drafted in Chinese and translated to English. The English `.md` files are canonical.
- Terminology follows [glossary.md](./glossary.md); code and protocol identifiers are never translated.
