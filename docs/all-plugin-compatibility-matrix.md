# All-Plugin Architecture Compatibility Matrix (AP0-04)

This document records the post-AP6 compatibility policy for the
[All-Plugin Architecture Roadmap (AP0–AP6)](all-plugin-architecture-roadmap.md).
The project is still an internal prototype and has not been publicly
released, so the completed All-Plugin migration maintains **no compatibility
adapters**. Every production, test, and example path uses the plugin-tree
architecture directly.

Related documents:

- [All-Plugin Architecture Roadmap (AP0–AP6)](all-plugin-architecture-roadmap.md)
- [Architecture](architecture.md) and [Architecture decisions](architecture-decisions.md)
- [Configuration](configuration.md)
- [Developer Guide](developer-guide.md)
- [Security Review](security-review.md)

## Policy

Three classifications remain for architecture review:

- **Preserved** — user-facing behavior, CLI commands and exit codes, control /
  ACP / SDK JSON-RPC schemas, session/event/replay formats, MCP/LSP protocols,
  plugin manifest and service-contract shape, and plugin lifecycle semantics.
- **Adapted** — no adapted compatibility rows remain. Profile composition,
  service lookup, runtime assembly, and capability publication use
  `:plugin-bundles`, `:plugins` rows, and versioned kernel service contracts
  only. Removed compatibility adapters include legacy flat profile fields,
  profile `plugin-directory` discovery, the runtime capability registry and
  `runtime-capability-plugin` bridge, deprecation diagnostics, and
  application-level provider/model-route adapters.
- **Versioned breaking change** — an intentional public break requires an ADR,
  versioned negotiation or migration, release notes, and updated docs. During
  internal prototype development, the removal of the legacy profile
  composition format was performed directly under ADR-0184 without maintaining
  a compatibility window: `:profile` validation now rejects legacy flat
  composition keys and requires explicit plugin rows/bundles.

## Surface classification

| Surface | Classification | Notes |
| --- | --- | --- |
| CLI flags, commands, exit codes, human/JSON output | **Preserved** | CLI/control entrypoints resolve through the bootstrap host; inspect and diagnostics expose plugin composition. |
| Profile configuration format | **Versioned breaking change** | Profiles use `:plugin-bundles`, `:disabled-plugin-bundles`, `:trusted-plugins`, `:plugins`, and runtime selection/safety keys only. Legacy flat fields are rejected. |
| Runtime configuration API | **Preserved** | Programmatic `make-runtime-config`/`make-runtime` without a service registry still supports direct runtime assembly for embedding and tests; profile-composed runtimes require declared core plugin services. |
| Control / ACP / SDK JSON-RPC schemas | **Preserved** | Wire schemas and session composition metadata remain stable. |
| Session files, events, projections, replay, fork, export, import | **Preserved** | Plugin composition metadata is recorded and validated on replay/fork/export/import. |
| MCP / LSP integration | **Preserved** | MCP/LSP core plugins own managers and service contracts; config remains plugin-row based. |
| Plugin manifest, store, lifecycle, service contracts | **Preserved** | Manifests declare versioned service contracts, permissions, and lifecycle behavior; no capability-plugin bridge exists. |
| Built-in core plugins and bundles | **Preserved** | Core capabilities are selected by `:plugin-bundles`/`:plugins` rows and can be disabled or replaced transactionally. |
| Examples and templates | **Adapted** | All `examples/profiles/*.example` and plugin docs use plugin rows/bundles directly. |
| Developer APIs and architecture guards | **Preserved** | Public service/application APIs remain; architecture tests assert removed compatibility symbols, files, docs, and config stay absent. |

## Verification

- `t/architecture/architecture-tests.lisp` asserts removed compatibility files
  and exports stay absent and that docs/examples contain no removed legacy
  fields or compatibility sections.
- `t/boot/bootstrap-tests.lisp` asserts legacy profile keys are rejected and
  shipped profile examples compose with plugin rows only.
- `t/architecture/all-plugin-boundary-tests.lisp` verifies package dependency
  boundaries and that this matrix remains linked from the roadmap and
  developer guide.
- `./scripts/check.sh` runs the full quality gate, including architecture
  compliance, docs consistency, FiveAM, CLI, benchmark, coverage, and release
  smoke checks.
