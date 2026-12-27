# All-Plugin Compatibility Matrix

This document records the compatibility policy for AILisp Harness under the
All-Plugin architecture. The project is an internal prototype; every
production, test, and example path uses the plugin-tree composition model
directly.

Related documents:

- [Architecture](architecture.md)
- [Configuration](configuration.md)
- [Developer Guide](developer-guide.md)
- [Security Review](security-review.md)
- [Service Contract Inventory](service-contract-inventory.md)

## Policy

Compatibility surfaces fall into three classes:

- **Preserved** — user-facing behavior, CLI commands and exit codes, control /
  ACP / SDK JSON-RPC schemas, session/event/replay formats, MCP/LSP protocols,
  plugin manifest and service-contract shape, and plugin lifecycle semantics.
- **Current composition** — profiles use canonical RFC-0005 `:version`,
  `:configuration`, `:bundles`, `:plugins`, and optional `:governance` sections;
  runtime assembly, service lookup, and capability publication use versioned
  kernel service contracts, the capability-free bootstrap host, and
  `ailh-services` host facades.
- **Versioned breaking change** — an intentional public break requires
  versioned negotiation or migration, release notes, and updated
  documentation. The profile schema uses the current plugin-row composition
  format only; flat composition keys are not part of the schema.

## Surface classification

| Surface | Classification | Notes |
| --- | --- | --- |
| CLI flags, commands, exit codes, human/JSON output | **Preserved** | CLI and control entrypoints resolve through the bootstrap host; inspect and diagnostics expose plugin composition. |
| Profile configuration format | **Current composition** | Profiles use `:version`, `:configuration`, `:bundles`, `:plugins`, and optional `:governance`; runtime selection/safety keys live in `:configuration`. |
| Runtime configuration API | **Current composition** | Programmatic `make-runtime` requires a kernel service registry and resolves core services from plugin contracts; runtime configuration is core-only and legacy flat capability fields are rejected. |
| Control / ACP / SDK JSON-RPC schemas | **Preserved** | Wire schemas and session composition metadata remain stable. |
| Session files, events, projections, replay, fork, export, import | **Preserved** | Plugin composition metadata is recorded and validated on replay/fork/export/import. |
| MCP / LSP integration | **Preserved** | MCP/LSP core plugins own managers and service contracts; configuration is plugin-row based. |
| Plugin manifest, store, lifecycle, service contracts | **Preserved** | Manifests declare versioned service contracts, permissions, and lifecycle behavior. |
| Built-in core plugins and bundles | **Preserved** | Core capabilities are selected by `:bundles`/`:plugins` and can be disabled or replaced transactionally. |
| Examples and templates | **Current composition** | All `examples/profiles/*.example` and plugin docs use plugin rows and bundles directly. |
| Developer APIs and architecture guards | **Preserved** | Public service/application APIs remain; architecture tests enforce package boundaries, host allowlists, and constructor allowlists. |

## Verification

- `t/architecture/architecture-tests.lisp` checks package/system dependency
  boundaries, plugin descriptor contracts, and documentation references.
- `t/architecture/all-plugin-compliance-tests.lisp` covers dependency guards,
  the reviewed host allowlist, constructor allowlists, core plugin contract
  coverage, and the profile/plugin-tree boot matrix.
- `t/architecture/all-plugin-boundary-tests.lisp` verifies package dependency
  boundaries and the service contract inventory guard.
- `t/boot/bootstrap-tests.lisp` verifies profile composition, trust,
  activation, and plugin-tree startup behavior.
- `./scripts/check.sh` runs the full quality gate, including architecture
  compliance, documentation consistency, FiveAM, CLI, benchmark, coverage,
  and release smoke checks.
