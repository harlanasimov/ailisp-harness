# Acceptance Guide

This guide summarizes acceptance scope, common entry points, and validation gates.

## Scope

- Automated acceptance must be deterministic, offline by default, and use a local HTTP provider, mock MCP, and local fixtures.
- End-to-end acceptance covers CLI, streaming events, built-in tools, persistent sessions, MCP, OTLP, and related integrations.
- Real providers, paid APIs, and market MCP gates must be explicitly opt-in and skip cleanly when credentials or gates are missing.
- The equity-research profile template and bundled skill are validated offline by
  the acceptance suite (template/runtime configuration, skill loading, and XDG
  skill discovery); no network or market-data calls are made.
- Built-in web acceptance runs against local mocks/loopback only and covers
  HTML-to-Markdown extraction, native uncompressed and optional `pdftotext`
  compressed PDF text extraction, PDF page selection/limits with `[page N]`
  labels, total/unread page reporting, and `extractor:` metadata, raw-response
  artifact preservation/retrieval, and binary-safe curl downloads.

Common entry points:

```sh
./scripts/check-acceptance.sh
./scripts/check-live-acceptance.sh --dry-run
./scripts/check-market-mcp.sh --help
```

Complete steps, exit codes, output fields, and known limitations are documented by the scripts and their acceptance suites.

## RFC runtime and domain contract coverage

The full FiveAM suite (`./scripts/run-tests.sh`) runs the focused offline
contract suites for the implemented runtime/domain RFCs in addition to the
end-to-end acceptance suite:

- `:ailh-agent-protocol` (`t/agent/runtime-contracts-tests.lisp`) — RFC-0007
  Run state machine, Run Manager lifecycle/limits/timeout/cancellation/
  persistence, Run events, and RFC-0009 immutable Agent Definition registry,
  Context Snapshot, handoff, and `define-agent`/`define-agent-policy` DSL.
- `:ailh-workspace`, `:ailh-task`, and `:ailh-content`
  (`t/workspace/domain-tests.lisp`, `t/task/domain-tests.lisp`,
  `t/content/artifact-domain-tests.lisp`) — RFC-0010 Session/Workspace/Task/
  Artifact lifecycles, dependencies, completion criteria, retention,
  authorization checks, replaceable stores, and domain events.
- `:ailh-core-plugins`, `:ailh-composition`, `:ailh-boot`, and `:ailh-plugin-*`
  suites — RFC-0005/0008 profile/bundle composition, plugin lifecycle, and
  core plugin activation for the composed `:core/run-manager`,
  `:core/workspace`, `:core/task`, and `:core/content-store` plugins.
- `:ailh-example-core-plugin` (`t/plugins/example-core-plugin-tests.lisp`) —
  the worked core plugin module example (`ailh-example`, `:core-example`).
- `:ailh-llm-events`, `:ailh-agent-model-event-persistence`, and
  `:ailh-observability` — model request/stream event order, usage/cost
  accounting, redaction, persistence codecs/replay/outbox, and observability
  aggregation.
- `:ailh-llm-provider-contract` (`t/llm/provider-contract-tests.lisp`) —
  offline recorded HTTP/SSE fixtures for DeepSeek, OpenAI-compatible, Anthropic,
  and Gemini adapters, provider plugin install/replace/uninstall, credential
  reference validation, retry-after/redaction, usage statistics,
  cancellation/timeouts, and idempotent gateway retry/deduplication.
- `:ailh-persistence-conformance`, `:ailh-persistence-relational`,
  `:ailh-persistence-domain-wiring`, and `:ailh-recovery` — RFC-0015 provider
  protocol conformance, schema migrations, optimistic concurrency, event
  upcasting, transactional outbox/inbox and durable dispatch, idempotency,
  lease epoch fencing, domain codec/snapshot wiring, and RFC-0028 recovery
  storage boundaries.
- `:ailh-identity`, `:ailh-security`, and `:ailh-agent-protocol` — RFC-0023
  identity/principal/tenant/delegation/trust/federation contracts, credential
  references, policy callback composition without a second authorization path,
  fail-closed tenant/revocation/kill-switch/handoff checks, append-only
  security audit logs/traces, and identity acceptance tests.
- `:ailh-dsl` (`t/dsl/rfc0014-tests.lisp`) — RFC-0014 declarative macros,
  compile-time validation and expansion introspection, unified registry
  versioning/namespace isolation, dependency constraints/cycles/graph,
  activation/switch/rollback/audit, immutable definition snapshots,
  policy/Security Manager integration, restarts, and security boundaries.
- Release gate (`./scripts/check.sh`) — zero-warning compilation, full FiveAM
  suite, Emacs checks, CLI smoke checks, documentation consistency, contract
  matrix/service catalog checks, all-plugin boundaries, benchmark invariants,
  coverage floor, and reproducible release archive/executable checks for
  `VERSION` 0.7.0.

The secondary-development example matrix (`examples/mini-app`, `mini-agent`,
`mini-harness`, `mini-harness-profile`, `plugins/hello`, and `profiles/`) is
covered by the architecture/boot/compliance tests and documented in
[examples/README.md](../examples/README.md).

## Kernel conformance validation

The Kernel hardening and upper-layer adoption matrix (K1–K12) is documented in
[Kernel conformance](kernel-conformance.md). It maps each task to source files,
focused tests, and compatibility constraints. Run `./scripts/run-tests.sh` for
the full FiveAM suite and `./scripts/check-docs.sh` after documentation
changes; optional protocol/plugin gates are listed in the matrix.
