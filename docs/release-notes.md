# Release Notes

## 0.5.0

### Highlights

- **Agent surface convergence (RFC-0007/0009, breaking):** `ailh-agent` and
  `ailh-agent-lifecycle` are merged into `ailh-agent-runtime`; legacy agent
  instance/run/scheduler/middleware modules and `:agent-manager` service
  contracts are removed. Runtime consumers use `:run-manager`,
  `:agent-registry`, `:agent-loop`, and the RFC-0007/0009 public APIs.
- **Model gateway contract alignment (RFC-0006):** provider-neutral message,
  request/response/usage, stream, error, and capability contracts; request
  context, deterministic middleware, routing/aliases, circuit
  breaker/health, bounded retry/fallback, access policy, idempotency and
  uncertain execution, redaction, and token/cost accounting.
- **Model Effect boundary:** `:core/model-gateway` registers `:model/complete`
  and `:model/stream-open` Effect handlers; Agent Runtime and MCP sampling route
  model calls through the Kernel Effect pipeline with policy, authorization,
  cancellation, deadline, budget, and audit enforcement.
- **Model events, usage, and persistence:** ordered `:model/request-*` and
  `:model/stream-*` lifecycle events, observability cost-record conversion and
  usage/cost aggregation, model event persistence codecs, replay helpers, and
  `:core/run-manager` event-store/outbox integration.
- **Provider adapters and offline contracts:** DeepSeek, OpenAI-compatible,
  Anthropic Messages, and Gemini generateContent provider plugins register only
  through `:provider-registry` and plugin lifecycle; plugin configuration uses
  credential references only. Recorded HTTP/SSE fixtures under
  `t/fixtures/providers/` and the `:ailh-llm-provider-contract` suite cover
  streams, error mapping/retry-after/redaction, usage statistics,
  cancellation/timeouts, idempotent retry/duplicate handling, and plugin
  install/replace/uninstall.
- **Exit convergence:** RFC-0006 and RFC-0007 are Refactored; legacy agent
  modules/services are absent; model calls flow through Effects; contract
  matrix and documentation are synchronized and `./scripts/check.sh` passes.

This release follows the pre-1.0 direct-breaking-change policy: superseded
modules, services, and APIs were removed rather than retained as compatibility
shims. Post-0.5.0 hardening follow-ups (multimodal conversion/media limits,
model-spec/tri-state flags, and provider buffering/per-call context extensions)
are tracked in the [RFC-0006 gap matrix](rfc-0006-gap-matrix.md) and
[Roadmap](roadmap.md).

See the [User guide](user-guide.md), [Architecture](architecture.md),
[CHANGELOG](../CHANGELOG.md), and [Error codes](error-codes.md).

## 0.4.0

### Highlights

- All-Plugin runtime with a capability-free bootstrap host, built-in core
  plugins and bundles, protected service contracts, and replaceable providers.
- Unified native block streaming, model capability catalogs, routing/fallback,
  diagnostics, and observability.
- Event-sourced sessions and conversations with projections, replay, fork,
  export, recovery, and durable interaction providers.
- Expanded CLI/TUI, control protocol, ACP/SDK adapters, Emacs interface, and
  deterministic offline acceptance and quality gates.

See the [User guide](user-guide.md), [Architecture](architecture.md),
[CHANGELOG](../CHANGELOG.md), and [Error codes](error-codes.md).
