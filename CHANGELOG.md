# Changelog

All notable changes to AILisp Harness are documented in this file. The project
uses Semantic Versioning and is licensed under AGPL-3.0-only. Detailed release
notes live in [docs/release-notes.md](docs/release-notes.md).

## [0.5.0]

### Highlights

- **Runtime convergence:** merged `ailh-agent`/`ailh-agent-lifecycle` into
  `ailh-agent-runtime`, removed legacy agent modules and `:agent-manager`
  contracts, and aligned consumers to `:run-manager`, `:agent-registry`,
  `:agent-loop`, and RFC-0007/0009 APIs.
- **RFC-0006 model gateway:** provider-neutral message/request/response/stream/
  error/capability contracts, request context, middleware, routing, circuit
  breaker, bounded retry/fallback, access policy, idempotency/uncertain
  execution, redaction, token/cost accounting, and Model Effect handlers.
- **Model events and persistence:** ordered `:model/request-*`/`:model/stream-*`
  events, observability usage/cost aggregation, persistence codecs, event-store
  replay, and outbox integration.
- **Provider adapters and contracts:** DeepSeek, OpenAI-compatible, Anthropic,
  and Gemini provider plugins with credential-reference configuration and
  offline recorded HTTP/SSE fixtures and contract tests.
- **Exit convergence:** RFC-0006 and RFC-0007 are Refactored; contract matrix,
  service/event catalogs, architecture/security/observability/configuration
  docs, and deterministic quality gates are synchronized.

## [0.4.0]

### Highlights

- All-Plugin runtime: capability-free bootstrap host, built-in core plugin
  catalog and bundles, layered profile rows, protected versioned service
  contracts, and transactional plugin lifecycle.
- Provider-independent model gateway with native block streaming, DeepSeek and
  OpenAI-compatible providers, capability catalogs, and routing/fallback.
- Event-sourced sessions and conversations with projections, recovery, fork,
  export, and replay; guarded tool execution with permissions, approvals,
  sandbox policy, and audit.
- Skills, tasks, workflows, subagents, orchestration, MCP/LSP integrations,
  multimodal attachments, execution adapters, and observability/OTLP export.
- CLI/TUI, control protocol, ACP/SDK adapters, Emacs interface, and
  deterministic offline quality gates.

## [0.3.1] — Internal prototype baseline

Initial Common Lisp/SBCL harness with plugin kernel, provider-neutral model
gateway, guarded tool execution, durable sessions, orchestration,
observability, and CLI/Emacs/control interfaces.
