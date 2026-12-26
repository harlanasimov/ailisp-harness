# Changelog

All notable changes to AILisp Harness are documented in this file. The project
uses Semantic Versioning and is licensed under AGPL-3.0-only. Detailed release
notes live in [docs/release-notes.md](docs/release-notes.md).

## [Unreleased]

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
