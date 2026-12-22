# AILisp Harness RFCs

This directory contains the AILisp Harness architecture and design RFC series.

Each RFC is available in English (`.md`) and Simplified Chinese (`.zh.md`). Technical identifiers, code blocks, diagrams, and DSL/JSON/Lisp examples are preserved verbatim across both languages.

See the [RFC Glossary](./glossary.md) for the canonical bilingual terminology used across the 19 RFCs (English term, 中文术语, definition, and primary RFC references).

For the current code audit of the core capabilities in RFC-0001 through RFC-0006, see [RFC-0001–RFC-0006 Core Implementation Status](../rfc-0001-0006-core-status.md). The audit distinguishes implemented core paths from partial and explicitly deferred features for the early session-centric product scope.

| RFC | English | 中文 | Topic |
| --- | --- | --- | --- |
| RFC-0000 | [English](./RFC-0000-lisp-engineering-standard.md) | [中文](./RFC-0000-lisp-engineering-standard.zh.md) | Common Lisp engineering standard |
| RFC-0001 | [English](./RFC-0001-ailisp-harness-architecture.md) | [中文](./RFC-0001-ailisp-harness-architecture.zh.md) | AILisp Harness architecture and runtime specification |
| RFC-0002 | [English](./RFC-0002-gateway-provider.md) | [中文](./RFC-0002-gateway-provider.zh.md) | Model Gateway and provider protocol |
| RFC-0003 | [English](./RFC-0003-runtime-context.md) | [中文](./RFC-0003-runtime-context.zh.md) | Agent Runtime and Context Management |
| RFC-0004 | [English](./RFC-0004-plugin-lifecycle.md) | [中文](./RFC-0004-plugin-lifecycle.zh.md) | Plugin Packaging and Lifecycle |
| RFC-0005 | [English](./RFC-0005-orchestration-coordination.md) | [中文](./RFC-0005-orchestration-coordination.zh.md) | Multi-Agent Orchestration and Coordination |
| RFC-0006 | [English](./RFC-0006-execution-isolation.md) | [中文](./RFC-0006-execution-isolation.zh.md) | Execution Backend and Security Isolation |
| RFC-0007 | [English](./RFC-0007-memory-knowledge.md) | [中文](./RFC-0007-memory-knowledge.zh.md) | Memory Architecture and Knowledge Management |
| RFC-0008 | [English](./RFC-0008-dsl-native-programming.md) | [中文](./RFC-0008-dsl-native-programming.zh.md) | Agent DSL and Lisp-Native Programming Model |
| RFC-0009 | [English](./RFC-0009-persistence-event-recovery.md) | [中文](./RFC-0009-persistence-event-recovery.zh.md) | Persistence, Event Sourcing and Runtime Recovery |
| RFC-0010 | [English](./RFC-0010-lisp-image-lifecycle.md) | [中文](./RFC-0010-lisp-image-lifecycle.zh.md) | Lisp Image Lifecycle, Live Programming and Development Environment |
| RFC-0011 | [English](./RFC-0011-observability-tracing-evaluation-quality.md) | [中文](./RFC-0011-observability-tracing-evaluation-quality.zh.md) | Observability, Tracing, Evaluation and Agent Quality |
| RFC-0012 | [English](./RFC-0012-deployment-operations-ha.md) | [中文](./RFC-0012-deployment-operations-ha.zh.md) | Deployment, Operations and High Availability |
| RFC-0013 | [English](./RFC-0013-experience-debugging-workbench.md) | [中文](./RFC-0013-experience-debugging-workbench.zh.md) | Developer Experience, Interactive Debugging and Agent Development Workbench |
| RFC-0014 | [English](./RFC-0014-testing-simulation-reliability.md) | [中文](./RFC-0014-testing-simulation-reliability.zh.md) | Agent Testing, Simulation and Reliability Engineering |
| RFC-0015 | [English](./RFC-0015-workflow-planning-execution.md) | [中文](./RFC-0015-workflow-planning-execution.zh.md) | Agent Workflow, Planning and Durable Execution |
| RFC-0016 | [English](./RFC-0016-skills-tool-marketplace.md) | [中文](./RFC-0016-skills-tool-marketplace.zh.md) | Agent Skills, Tool Discovery and Capability Marketplace |
| RFC-0017 | [English](./RFC-0017-identity-authorization-trust.md) | [中文](./RFC-0017-identity-authorization-trust.zh.md) | Agent Identity, Authorization and Trust Management |
| RFC-0018 | [English](./RFC-0018-governance-oversight-policy.md) | [中文](./RFC-0018-governance-oversight-policy.zh.md) | Agent Governance, Human Oversight and Policy Lifecycle Management |

## Conventions

- English canonical filename: `RFC-NNNN-topic.md`
- Simplified Chinese filename: `RFC-NNNN-topic.zh.md`
- Both versions keep the same heading structure, section numbering, and fenced code blocks.
- Prose, tables, notes, and warnings are translated; code, diagrams, protocol fields, identifiers, and DSL examples remain unchanged.
- RFC-0000 originated in English; its `.zh.md` file is a Simplified Chinese translation.
- RFC-0001–0003 originated in English; their `.zh.md` files are Simplified Chinese translations.
- RFC-0004–0018 originated in Chinese; their `.zh.md` files preserve the original Chinese content, and their `.md` files are faithful English translations.
- Terminology across both language versions follows [glossary.md](./glossary.md); code and protocol identifiers are never translated.
