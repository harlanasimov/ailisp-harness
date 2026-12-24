# All-Plugin Architecture Compatibility Matrix (AP0-04)

This document is the frozen compatibility matrix for the
[All-Plugin Architecture Roadmap (AP0–AP6)](all-plugin-architecture-roadmap.md).
It classifies each user, operator, developer, and wire-format surface so every
migration task makes explicit compatibility decisions instead of accidentally
changing external behavior.

This is a planning and governance deliverable: it adds no runtime code,
schemas, packages, or dependencies.

Related documents:

- [All-Plugin Architecture Roadmap (AP0–AP6)](all-plugin-architecture-roadmap.md)
- [All-Plugin System and Contract Inventory](all-plugin-system-inventory.md)
- [ADR-0155: Adopt All-Plugin Architecture target boundaries](architecture-decisions.md#adr-0155-adopt-all-plugin-architecture-target-boundaries)
- [Architecture](architecture.md) and [Architecture decisions](architecture-decisions.md)
- [Developer Guide](developer-guide.md) and [User Guide](user-guide.md)
- [Configuration](configuration.md) and [JSON events](json-events.md)
- [Error codes](error-codes.md) and [Acceptance guide](acceptance.md)
- [RFC-0004: Plugin Packaging and Lifecycle](rfcs/RFC-0004-plugin-lifecycle.md)

## 1. Freeze rules and classifications

Every AP task must check the rows applicable to its surface before merging and
must run the relevant compatibility tests. The matrix is frozen at AP0-04; any
change to a row's classification or compatibility promise requires an ADR
update, an explicit matrix change, migration notes, and tests.

| Classification | Contract |
| --- | --- |
| **Preserved** | Existing names, formats, fields, semantics, exit codes, and observable behavior remain compatible. Additive optional fields/events are allowed only where the owning schema/protocol says the format is additive/version-negotiable; no field removal, rename, type change, or meaning change without moving the row to a versioned breaking change. |
| **Adapted** | Existing external input/output remains accepted through a compatibility adapter/translation layer while the internal implementation moves to the plugin tree. Legacy inputs may emit an actionable deprecation/migration diagnostic, but must not fail solely because of the migration. Removing the compatibility path requires a versioned breaking change. |
| **Versioned breaking change** | A breaking change is permitted only with an explicit format/protocol/manifest/schema version increment, reader negotiation or legacy reader/upgrader, documented migration path, ADR rationale, tests for both old and new versions, and release/user documentation. Unknown or incompatible versions fail closed with a clear error. |

At AP0-04 no existing surface is pre-authorized as a versioned breaking change:
existing surfaces are classified as **Preserved** or **Adapted**. A later task
may reclassify a surface only by updating this matrix, adding an ADR and
migration/versioning plan, and covering both old and new behavior in tests.

### Required compatibility gates

- `./scripts/check.sh` — full compile/test/docs/guard/release gate.
- `./scripts/check-acceptance.sh` — offline CLI/profile/session/MCP acceptance
  flows.
- `./scripts/check-docs.sh` — README structure/link check.
- `./scripts/check-all-plugin-boundaries.sh` — AP0-03 dependency guard.
- Relevant FiveAM suites in `t/` for CLI, profiles, control/ACP/SDK, session,
  event codecs, MCP/LSP, plugins, examples, and architecture boundaries.
- For a versioned change, add explicit tests proving old-version read/migration
  or clear negotiation failure in addition to the new-version path.

### Security and safety invariants

Compatibility never overrides safety:

- Profiles and S-expression files keep `*read-eval*` disabled, trailing-data
  rejection, bounded input, and raw-secret rejection.
- Existing approval, sandbox, network, filesystem, capability-token, and audit
  boundaries remain fail-closed during and after migration.
- Protected service contracts (security, execution, approval, policy, session
  persistence) cannot be replaced by an untrusted external plugin without
  explicit policy authorization (AP2-05 implemented kernel/profile/plugin-tree
  enforcement and `:trusted-plugins` authorization; AP6-03 extends security
  verification).
- Secret redaction and credential-reference rules remain unchanged.

## 2. CLI and headless surfaces

| Surface | Current contract | Classification | Required migration behavior | Owner tasks |
| --- | --- | --- | --- | --- |
| CLI command tree, flags, aliases, defaults, and exit codes (`run`, `chat`, `sessions`, `orchestration`, `skills`, `workflows`, `context`, `model`, `models`, `config`, `schema`, `diagnostics`, `plugin`, `health`, `reload`, `serve`, `remote`, `export otlp`, `capabilities`, `snapshot`, `follow`, `approvals`, `questions`, `--profile`, `--patch`, `--discover-profile`, `--plugin-dir`, `--session`, `--session-id`, `--continue`, `--json`, `--stream`, `--attach`, `--image`, `--file`, TUI/permission flags) | Documented in [User Guide](user-guide.md) and [Error codes](error-codes.md) | **Preserved** | Keep command names, accepted options, defaults, exit-code mapping, and error-code semantics. Internal boot/plugin changes must not change CLI arguments or results. New commands/options are additive; removing/renaming requires versioned breaking change and migration notes. | AP5-03, AP5-04, AP6-06 |
| CLI text/JSON/NDJSON output (`run --json`, diagnostics/health/report JSON) | [JSON events](json-events.md) plus CLI formatters | **Preserved** | Keep envelope `schema`/`version`/delta compatibility and existing JSON keys/types. New event types or optional fields are additive only; never silently remove or reinterpret existing fields. | AP4-01, AP5-03, AP5-04, AP6-01 |
| Interactive TUI/REPL, streaming renderers, approvals/questions, slash/human commands | [User Guide](user-guide.md), CLI tests, Emacs/control tests | **Preserved** | Preserve terminal prompts, slash commands, human-command dispatch, session `:human-command` events, and streaming behavior while services move behind plugins. | AP5-03, AP5-04 |
| CLI/bootstrap composition path (`services/profile` → `ailh-boot` → `runtime` → plugin tree) | AP2-01 capability-free `ailh-boot` host for profiles/kernel/context/catalog/plugin-tree/mode launch; AP2-04 host composition/service resolution in `services/host-composition.lisp` with `:host/*` services, mode service requirements, and owned-host shutdown cleanup | **Adapted** | Keep all existing profile/CLI behavior through the bootstrap host and compatibility adapter; all host modes (`headless`, `tui`, `serve`, `control`, `socket`, `acp`, `sdk`, Emacs/control transports) launch through host mode launch and resolve required host services; entrypoints do not directly assemble control/runtime/session components; owned hosts shut down the plugin tree in reverse dependency order before owned runtimes close; emit actionable diagnostics when legacy composition fields are used; remove legacy path only via versioned breaking change. | AP2-01, AP2-03, AP2-04, AP5-01, AP5-04 |
| `--dump-config`, `--dump-default-config`, `--dump-config-schema` | M24 layered config dump and schema dump plus AP2-06 `:diagnostics` report | **Adapted** | Preserve existing keys, redaction, layer/provenance ordering, and valid output. Add plugin/service tree, fail-fast `:diagnostics` (`:ok`/`:stage`/`:code`/`:issues`/`:summary` with stable `:code` keywords), and additive schema domains as optional fields; document new fields and keep legacy profile dumps interpretable. | AP2-03, AP2-06, AP5-04 |
| `diagnostics`, `health [--json]`, `reload [all\|skills\|mcp\|lsp]`, `plugin list/add/remove/why/doctor/reload/restart` | M24 management commands and health/plugin diagnostic reports plus AP2-06 bootstrap diagnostics | **Adapted** | Preserve subcommand names, auth/path behavior, existing JSON keys, and failure isolation. Add plugin-tree/service/readiness fields and additive bootstrap `:bootstrap`/`:bootstrap-diagnostics` reports and issues with stable `:code` keywords and lowercase text codes; legacy plugin directories and store paths remain accepted. | AP2-02, AP2-06, AP4-04, AP5-04 |
| Boot fail-fast diagnostics (`bootstrap-host-diagnostics`, `bootstrap-fail-fast-error`, health/doctor/config-dump issues) | AP2-06 `ailh-boot` diagnostics module, `ailh-management` health formatter, `ailh-services` health/doctor/config dump facades | **Adapted** | Preserve existing health/doctor/config-dump keys and exit codes. Add structured `:diagnostics` reports and issue `:code` values (`:bootstrap/missing-service`, `:bootstrap/disabled-required-plugin`, `:bootstrap/provider-incompatible`, `:bootstrap/bundle-error`, `:bootstrap/partial-startup`, `:bootstrap/missing-required-plugin`); boot failures clean up kernels/scopes/services and mark hosts failed. | AP2-06 |
| `serve` control/stdio/socket, `remote`, `export otlp`, Emacs protocol-client commands | Control/SDK/ACP/Emacs interfaces | **Preserved** | Keep public command syntax, transport/auth behavior, event/result shapes, and Emacs client expectations; internal control/application pluginization must not leak into external protocol behavior. | AP5-02, AP5-03 |

## 3. Profiles, configuration, and user paths

| Surface | Current contract | Classification | Required migration behavior | Owner tasks |
| --- | --- | --- | --- | --- |
| Profile file syntax, safe S-expression reader, trailing-data/size/type bounds, no raw secrets | [Configuration](configuration.md) | **Preserved** | Keep reader safety, rejection of unknown/duplicate keys, secret rejection, relative-path resolution, and deterministic validation errors. New plugin-row syntax must use the same safe parser. | AP2-03, AP5-04 |
| Layer precedence (`schema defaults` → shipped composition → `:extends` → profile → profile `:patches` → CLI `--patch`) and deep-merge/replace rules | [Configuration](configuration.md) | **Preserved** | Keep layer order, merge policies (`:context`, `:web`, `:time-context`), composition stripping, and validation after every layer. Plugin-tree composition layers must preserve this precedence. | AP2-03, AP2-04, AP5-04 |
| Existing profile keys and semantics: providers/model routes, MCP/LSP servers, web/search, context/time-context, bundles/disabled bundles, plugin directories, session/attachment/artifact/subagent directories, sandbox/approval/network, permissions, skills/workflows, `:start-plugins`, etc. | [Configuration](configuration.md) and example profiles | **Adapted** | Continue accepting existing keys and semantics through compatibility translation into services/plugin rows. New plugin-tree keys are additive. Rejecting/removing an existing key requires a versioned breaking change and migration tooling. | AP2-03, AP3-02, AP4-01–AP4-06, AP5-04 |
| Layered profile plugin rows (`:plugins` row id/plugin/config/disabled/replace/service-binding, `:plugin-bundles`, `:disabled-plugin-bundles`, `:trusted-plugins`) and effective plugin tree dump | AP2-03 `ailh-boot` plugin-tree composition, AP2-05 protected-service trust authorization, `bootstrap-activate-plugin-tree`, management/services profile facades | **Adapted** | Existing profiles without plugin-tree keys keep legacy plugin-directory discovery/loading. Additive keys merge by row id, merge `:config` recursively (explicit NIL clears), require `:replace t` to change a row's plugin id, fail closed on duplicate active plugin/service-binding conflicts, and expose traceable `:plugin-tree`/effective `:plugins` in `--dump-config`. `:trusted-plugins` is additive with no implicit default and authorizes external protected-service providers; unauthorized protected providers fail closed. Activation is service-driven rather than row-order-driven and explicit trees are authoritative over auto-loading. | AP2-03, AP2-04, AP2-05, AP2-06 |
| Shipped compositions and default bundles (`headless`, `tui`, `serve`, built-in runtime bundles) | M24 profile composition and bundle definitions | **Adapted** | Preserve composition names, defaults, bundle IDs, and `:disabled-bundles` behavior while mapping them to core plugin bundles. New core plugin rows are additive; disabling existing optional bundles must keep its effect. | AP2-02, AP2-03, AP2-04, AP5-04 |
| Opt-in default profile discovery (`--discover-profile`, `AILISP_HARNESS_DISCOVER_PROFILE=1`) | [Configuration](configuration.md) | **Preserved** | Keep explicit `--profile` precedence, opt-in behavior, candidate order, invalid-profile fail-closed exit code, and no-profile behavior. | AP2-03, AP5-03 |
| User directories and file layout (`XDG_*`, legacy `$HOME/.ailisp-harness/`, profile/skills/workflows/plugins/sessions/attachments/artifacts paths) | ADR-0144/0148/0149 and [Configuration](configuration.md) | **Preserved** | Keep XDG/legacy resolution, env validation, explicit CLI/profile override precedence, and existing file locations; plugin store and new built-in catalogs must not relocate user data silently. | AP2-02, AP5-04 |
| Configuration schema version (`+config-schema-version+` = 1) and schema dumps | `src/foundation/config/` | **Adapted** | Preserve existing domain/field names and semantics. Plugin/service domains are additive; schema output gains new domains/fields with provenance. Any incompatible schema/format change requires a version bump and migration path. | AP2-03, AP5-04 |
| Environment variables (`XDG_*`, `AILISP_HARNESS_*`, provider credential env references, control auth token) | [Configuration](configuration.md), [User Guide](user-guide.md) | **Preserved** | Keep accepted variable names, precedence, secret-reference behavior, and redaction. New variables are additive and documented. | AP3-02, AP5-04, AP6-03 |

## 4. Control, ACP, and SDK protocol surfaces

| Surface | Current contract | Classification | Required migration behavior | Owner tasks |
| --- | --- | --- | --- | --- |
| Control protocol v1 envelope, `:version` = 1, method names, query/command split, error mapping, auth token, stdio/TCP transports | `+control-protocol-version+` in `src/control/protocol.lisp` | **Preserved** | Keep control protocol version 1 and existing methods/fields/request IDs/error codes. New inspect or plugin-tree fields are additive. A breaking wire change requires control protocol version 2 with negotiation and legacy-handler compatibility/migration. | AP5-02, AP5-03, AP6-01 |
| Control host/plane/client/inspect and human-command runtime status | `src/control/` public protocol/client | **Adapted** | Keep public control results and session/agent/approval/question behavior through new service/plugin providers. Internal host/plane construction may change; inspect payloads may add plugin/service/composition fields additively. | AP5-02, AP5-03 |
| ACP stdio server (`initialize`, `session/new`, `session/load`, `session/prompt`, `session/update`, `session/cancel`, `session/request_permission`) | `src/protocols/acp.lisp` and [User Guide](user-guide.md) | **Preserved** | Keep method names, streaming update shape, playback, cancellation, and approval bridge behavior. ACP implementation may move to a host/protocol plugin but must use public application services. | AP5-03 |
| SDK JSON-RPC stdio server (`initialize`, `ping`, `shutdown`, `control/call`, direct control methods, `protocolVersion`/`controlProtocolVersion`) | `src/protocols/sdk.lisp` | **Preserved** | Keep wire methods, version fields, authentication/error behavior, and protocol responses. Internal host/application composition changes must be transparent. | AP5-03 |
| Control/ACP/SDK authentication, timeouts, cancellation, and error semantics | `src/control`, `src/services`, `src/protocols` | **Preserved** | Preserve fail-closed auth, timeout ownership, structured errors, and no secret leakage. Pluginization must not bypass control-plane auth or approval/question hooks. | AP5-03, AP6-03 |

## 5. Session, event, and persistence schemas

| Surface | Current contract | Classification | Required migration behavior | Owner tasks |
| --- | --- | --- | --- | --- |
| Session file storage (M9 immutable `genN.sexp` generations + checksummed journal, legacy M5 snapshot read/migration) and `+session-storage-format-version+` = 2 | [Persistence Backends](persistence-backends.md) | **Preserved** | Keep reading old snapshot files and current generation/journal files, migration behavior, checksums, and atomic replacement. Any new format change requires a version increment and reader/upgrader; old files must remain readable or fail with explicit version errors. | AP4-01, AP6-01 |
| Session snapshot serialization (`+session-format-version+` = 1), session fields/metadata/messages/steps and fixture format (`+session-fixture-format-version+` = 1) | `src/session/serialization.lisp`, `migration.lisp`, `fixture.lisp` | **Preserved** | Keep valid existing serialized sessions/fixtures readable and exportable. New optional fields require delta-compatible readers/upgraders; breaking field changes require version bump and migration. | AP4-01, AP6-01 |
| Durable session/event schemas, descriptor-backed event registry/upcasters, projections, replay/fork/export/import semantics | `ailh-event-registry` and session suites | **Preserved** | Keep event type ids, versions/upcasters, ordering, replay/fork/export/import semantics, and checksum behavior. New events/fields are additive with descriptor/version registration; incompatible changes require descriptor version/upcaster or storage format migration. | AP4-01, AP4-05, AP6-01 |
| Plugin-composition metadata on sessions (new optional recording of plugin IDs/versions/service providers/contract versions) | New AP6 capability | **Adapted** | Add optional metadata without breaking old session reads. Replay/fork/export/import must validate recorded composition and either apply a documented migration or fail clearly; absent metadata on old sessions must remain accepted. | AP6-01 |
| Persistence backend protocol and store record formats (state repository, event store, checkpoints, definition snapshots, outbox/inbox, idempotency, leases, reconciliation; memory/file backends) | [Persistence Backends](persistence-backends.md) | **Preserved** | Keep store contract behavior, portable S-expression record formats, digest/path compatibility, and recovery semantics. Backend plugin providers must pass the same conformance suites; relational backends remain additive optional providers. | AP4-01, AP6-01 |
| Session-directed CLI commands and output (`sessions list/create/update/fork/export/replay/pick/resume/query/projection/search/delete`, `context`, `orchestration`) | [User Guide](user-guide.md) | **Preserved** | Keep command semantics, JSON/export formats, and session behavior; plugin tree changes must not change session ids, generations, projections, or replay results. | AP4-01, AP5-03 |

## 6. MCP and LSP integration surfaces

| Surface | Current contract | Classification | Required migration behavior | Owner tasks |
| --- | --- | --- | --- | --- |
| MCP profile configuration (`:mcp-servers`, stdio/HTTP, allow/deny tools, filters, instructions, auth env references, resources/prompts/sampling/roots) | [Configuration](configuration.md), [User Guide](user-guide.md) | **Preserved** | Keep existing keys, path resolution, validation, secret-reference rules, and server lifecycle. Integration pluginization translates the same profile keys; new plugin-row configuration is additive. | AP4-04 |
| MCP client/server protocol behavior (tools, resources, prompts, sampling, roots, OAuth/bearer auth, failure isolation, cleanup) | `ailh-integrations`, MCP acceptance tests | **Preserved** | Keep tool/resource naming and guarded pipeline behavior, per-server failure isolation, timeout/cleanup, and read-only/approval rules. A plugin provider must not bypass guarded execution or expose secrets in diagnostics. | AP4-04, AP6-03 |
| LSP profile configuration and tools (`:lsp-servers`, document sync/edit tools, UTF-16 positions, write authorization/approval, workspace edits) | [Configuration](configuration.md), [User Guide](user-guide.md), LSP tests | **Preserved** | Keep server config keys, tool names/schemas, edit guards, approval behavior, and diagnostics. LSP manager pluginization must preserve failure isolation and workspace-edit rejection defaults. | AP4-04 |
| MCP/LSP diagnostics, health, readiness, and reload output (`health`, `reload mcp/lsp`, runtime readiness) | M24/M25 diagnostics and readiness tests | **Adapted** | Preserve existing per-server status/reason/usable/ready fields and reload behavior; add plugin/service identity or tree provenance additively. Missing servers/backend degradation must remain visible before tool errors. | AP2-06, AP4-04 |

## 7. Plugin manifests, lifecycle, and plugin store

| Surface | Current contract | Classification | Required migration behavior | Owner tasks |
| --- | --- | --- | --- | --- |
| `plugin.sexp` manifest syntax/fields: `:id`, `:system`, `:factory`, `:description`, `:version`, runtime min/max, `:manifest-version` 1, `:depends-on`, `:optional-dependencies`, `:version-requirements`, `:service-contracts`, plus additive `:required-service-injections`/`:optional-service-injections`/`:permissions` | `src/kernel/loader.lisp`, `examples/plugins/hello/plugin.sexp` | **Preserved** | Keep manifest version 1 accepted with current validation and factory resolution. Service injection, permissions, and trust metadata (`:permissions` normalized keyword list; profile `:trusted-plugins` for external protected providers) are additive fields validated according to manifest version; incompatible manifest schema changes require manifest-version increase and reader compatibility. | AP1-01, AP2-02, AP2-05 |
| Plugin lifecycle protocol/status transitions and generic operations (`resolve`, `initialize`, `start`, `stop`, `dispose`, `health`, `migrate`, `upgrade`, dynamic replace/unload, transactional rollback) | `ailh-kernel` plugin protocol and M34 lifecycle | **Adapted** | Existing plugins (`:hello`, test plugins) must keep working with current lifecycle methods and statuses. Service-injection `:waiting`/`:degraded` states, `:waiting`/`:degraded`/`:recovered` lifecycle events with optional `data`, typed `:kernel/service-available`/`:kernel/service-unavailable`/`:kernel/service-rebound` notifications, and additive `plugin-info` waiting/degraded/provider diagnostics are additive; old methods/configs remain valid. Service removal stops required consumers into `:waiting`; replacement/upgrade must rebind active consumers or fail with `plugin-service-rebind-error` and roll back. Breaking lifecycle semantics require contract version and migration. | AP1-01–AP1-06, AP2-02 |
| Service contracts and plugin identity (`:hello/greeting` 1.0, runtime capability IDs `:prompt-registry`, `:content-store`, `:security-manager`, `:execution-service`, `:tool-registry`, `:tool-executor`, `:model-gateway`, `:agent-manager`, etc.) | Kernel service registry and runtime capability registry; [Service Contract Inventory](service-contract-inventory.md) / [`service-contracts.sexp`](service-contracts.sexp) | **Adapted** | Preserve existing service IDs/contract versions and context keys through compatibility bridges while moving providers to kernel services. New services/versions are additive; removing/renaming existing IDs requires explicit version/migration and ADR. The AP3-01 inventory and all-plugin boundary guard must be updated for any new/changed service ID, contract version, provider plugin, implementation system, or consumer edge. | AP1-01–AP1-05, AP3-01, AP3-02, AP5-01, AP5-04 |
| Canonical service contract inventory and guard (`docs/service-contract-inventory.md`, `docs/service-contracts.sexp`, `scripts/all-plugin-boundary-check.lisp`, `t/architecture/service-contract-tests.lisp`) | AP3-01 service contract inventory and architecture guard | **Adapted** | Keep existing service IDs, versions, contexts, and provider behavior unchanged. New contracts/providers/consumers are additive entries validated against the package graph; consumers must not import concrete implementation systems, implementation boundaries fail closed, and host composition exceptions remain explicit. | AP3-01, AP3-02, AP4-01–AP4-06, AP5-04 |
| Plugin contributions, scopes, effects, typed events, and service-provided lifecycle resources | Kernel plugin scope/effect/event API | **Preserved** | Keep contribution namespaces (`:tool`, `:prompt`, `:provider`, `:skill`), effect rollback, scope disposal, event dispatch modes, and health semantics. New child context/scope lookup, local service registry overlays, and `scope-provide-service` are additive; `plugin-contribute` adds optional target `:scope` and `:replace` plus namespace validation via `plugin-contribution-validation-error`/`invalid-plugin-contribution`, and scoped registries add `:replace` and disposed-scope local fallback without changing existing calls; snapshot/control diagnostics add `:plugin-states`, `:service-graph`, `:scoped-contributions`, `:health`, and additive inspect methods. Runtime `:scope`/`runtime-create-agent :scope` add agent-local scoped tool/prompt/skill/provider overlays and dynamic refresh without changing unscoped callers. Old root context/scope calls remain valid, and overrides must not leak across agent/session scopes or outlive their scope. | AP1-04–AP1-06, AP3-03, AP4-07 |
| Local plugin store layout, install/remove/upgrade/doctor/reload/restart behavior (`$XDG_DATA_HOME/ailisp-harness/plugins/`, legacy fallback), plugin source directories/CLI | [User Guide](user-guide.md), M24 plugin store | **Preserved** | Keep user paths, local directory/manifest install semantics, `plugin` CLI commands, and diagnostics. Built-in core plugin catalog is additive and must not alter external plugin store layout or precedence silently. | AP2-02, AP2-03, AP5-04 |
| Built-in core plugin catalog, descriptor source type (`:built-in` vs `:external`), core bundle assembly, and built-in diagnostics in `plugin list/why/doctor` | `ailh-boot` core catalog, kernel descriptor source type, management/services plugin facades | **Preserved** | Built-ins are discoverable without user plugin directories; `:source-type`, `:built-in-p`, `:bundles`, `:builtin-plugin-ids`, `:permissions`, `:protected-services`, duplicate-conflict and compatibility diagnostics are additive fields. Built-in descriptors remain trusted and external providers of protected contracts require explicit `:trusted-plugins` authorization in diagnostics/profiles; same-id external descriptors are diagnosed rather than silently replacing built-ins. Existing external store commands and fields remain intact. | AP2-02, AP2-03, AP2-05 |
| Plugin manifest dependency/cycle and compatibility rules (missing/incompatible dependency, version ranges, runtime compatibility, bundle report) | Kernel loader/compatibility reports | **Preserved** | Keep current rejection/rollback behavior and structured errors; plugin manifest dependency cycles remain rejected. Changes to compatibility rules require versioned contract/manifest handling. | AP1-01, AP1-02, AP2-02 |
| Pilot core plugin bundles and config specs (`:core/observability`, `:core/skills`, `:core/model-gateway`, `:provider/deepseek`, `:provider/openai-compatible`; bundles `:core-observability`, `:core-skills`, `:core-providers`) | [Configuration](configuration.md), [Core Plugin Template](core-plugin-template.md), `ailh-boot` core catalog | **Adapted** | At AP3-02 delivery `:core-base` retained its original ten rows; AP4-01 expanded it to sixteen rows (storage core/provider rows) and added `:core-storage` as an opt-in storage subset. Pilot bundles remain additive/opt-in and profile rows may disable or replace rows with `:replace t`. Keep existing context keys and legacy runtime `:model-gateway` capability resolution through the runtime bridge. Provider configs accept credential environment references only, never raw secrets; replacement/rollback must restore prior providers and dispose context bindings. | AP3-02, AP3-03, AP3-04, AP4-01, AP6-03 |
| Storage core plugins and provider backends (`:core/content-store`, `:core/attachment-store`, `:core/session`, `:core/persistence`; providers `:provider/content-memory`/`-file`, `:provider/attachment-memory`/`-file`, `:provider/session-memory`/`-file`, `:provider/persistence-memory`/`-file`; bundle `:core-storage`) | [Configuration](configuration.md), [Core Plugin Template](core-plugin-template.md), [Service Contract Inventory](service-contract-inventory.md), `ailh-content`/`ailh-session`/`ailh-persistence` plugin modules | **Adapted** | Preserve session format/version, storage file layout, replay/fork/export/import, persistence record formats, context keys (`:ailh-content/content-store`, `:ailh-content/attachment-store`, `:ailh-session/service`, `:ailh-session/backend`, `:ailh-persistence/service`), runtime `:content-store`/`:attachment-store` bridges, and existing memory defaults. File providers require absolute directories and preserve data across restarts; session/persistence backend provider contracts are protected and require `:session-persistence` permission plus explicit `:trusted-plugins` authorization for external providers. Persistence file provider uses file stores for state/checkpoint/definition/outbox/inbox/idempotency/reconciliation while the event store remains memory-backed until a file event store is introduced. | AP4-01, AP4-03, AP5-01, AP6-01 |
| Protected security and execution core plugins (`:core/security-manager`, `:core/execution-usage-ledger`, `:core/execution-service`, `:core/execution`; providers `:provider/execution-local-process`, `:provider/execution-terminal`, `:provider/execution-browser`, `:provider/execution-computer`, `:provider/execution-worktree`) | [Configuration](configuration.md), [Core Plugin Template](core-plugin-template.md), [Service Contract Inventory](service-contract-inventory.md), `ailh-security`/`ailh-execution-core`/`ailh-execution-adapters` plugin modules | **Adapted** | Preserve `:security-manager` and `:execution-service` context keys, runtime capability bridges, existing decision-pipeline/approval/capability/audit semantics, execution backend fail-closed behavior, and profile/plugin syntax. New security/execution contracts are additive and protected; external providers require `:security`, `:policy`, `:approval`, or `:execution` permissions plus explicit `:trusted-plugins` authorization. Disabling a backend provider makes its backend unavailable instead of falling back; provider stop/restart restores or unregisters backends cleanly. `:core-base` expanded to 22 rows and `:core-tools`/`:core-execution` include the ledger, execution service, providers, and execution facade. | AP4-02, AP4-04, AP5-01, AP6-03 |

## 8. Examples, developer APIs, and documentation surfaces

| Surface | Current contract | Classification | Required migration behavior | Owner tasks |
| --- | --- | --- | --- | --- |
| Example profiles (`profile.sexp.example`, `equity-research.sexp.example`, `market-mcp.sexp.example`, `live-acceptance-deepseek.sexp.example`, `live-acceptance-openai.sexp.example`) | `examples/profiles/` and acceptance tests | **Adapted** | Preserve filenames/placeholders and existing loadability through legacy-key adaptation; migrate content additively to plugin rows/bundles and keep documented commands working. Never embed raw secrets. | AP5-05 |
| `examples/plugins/hello` (`ailh-plugin-hello`, `:hello` id, `:greeting` config, service contract, scope contribution, event, manifest) | [hello README](../examples/plugins/hello/README.md) | **Preserved** | Keep `plugin.sexp`, system/package/factory, plugin id, service contract, and reference behavior loadable with the new plugin runtime. Update docs only additively or with a documented migration. | AP3-02, AP5-05 |
| `examples/skills/equity-research` (`skill.sexp` + instructions) and skill directory loading | [Examples](../examples/README.md), skill tests | **Preserved** | Keep descriptor format, instructions, discovery directories, and skill behavior while skill registry becomes a core plugin/service. | AP4-06, AP5-05 |
| `examples/market-data-mcp` wrapper and market-MCP acceptance path | [Examples](../examples/README.md), market MCP checks | **Preserved** | Keep wrapper contract and credential handling; integration pluginization must preserve read-only/profile filtering and health diagnostics. | AP4-04, AP5-05 |
| Public ASDF systems, package names, exported Lisp APIs, and constructors used by examples/tests (`make-runtime`, `make-kernel`, `make-headless-profile`, service install helpers, etc.) | `docs/architecture.md` package map and exports | **Adapted** | Preserve public system/package names and documented APIs where practical; legacy constructors delegate to services/plugin tree during migration. New plugin systems are additive. Removing/renaming public APIs requires versioning/deprecation/migration and ADR. | AP1-01–AP1-06, AP5-01–AP5-04, AP6-06 |
| Structured error codes, condition types, CLI exit codes, and diagnostics provenance | [Error codes](error-codes.md), CLI/architecture tests | **Preserved** | Keep existing error-code meanings/exit mappings and structured condition fields; new codes/fields are additive. Changing an existing code/meaning requires versioned migration and docs. | AP5-03, AP5-04, AP6-03 |
| Observability structured events/OTLP attributes, provenance/cost records | [Observability](observability.md), OTLP tests | **Preserved** | Keep existing attribute names/units/semantics; plugin/service provenance is additive. Breaking telemetry changes require schema/version documentation and migration. | AP3-02, AP6-01, AP6-04 |
| Documentation and example commands (`README.md`, user/developer/acceptance/error/JSON/config docs) | User and developer docs | **Adapted** | Keep documented commands and contracts accurate after each task; update docs in the same change, run `./scripts/check-docs.sh` after README changes, and remove stale architecture/plugin claims. | AP5-05, AP6-06 |

## 9. Compatibility references by migration task

Every AP task must check the rows above that match its touched surface:

| Tasks | Primary compatibility rows |
| --- | --- |
| AP0-03, AP0-04 | Architecture guards; this matrix; CLI/profile/control/session/MCP/plugin/example rows as freeze baseline. |
| AP1-01–AP1-06 | Plugin manifest, lifecycle protocol, service contracts/context keys, plugin contributions/scopes/events, manifest dependency/cycle rules. |
| AP2-01–AP2-06 | CLI/bootstrap composition path, config dumps, diagnostics/health, profile layers/keys, shipped compositions, user paths, plugin store/catalog, protected services. |
| AP3-01–AP3-04 | Profile keys, shipped bundles, provider/service contracts, examples/hello, error/diagnostic/provenance surfaces. |
| AP4-01–AP4-07 | Session storage/serialization/events/replay/persistence, MCP/LSP config/behavior/diagnostics, profile keys, service contracts, skills/workflows/examples, agent-scoped behavior. |
| AP5-01–AP5-05 | CLI commands/flags/formats, profile/dump compatibility, control/ACP/SDK, plugin store/CLI, Emacs/control, examples and developer docs, public Lisp APIs/error codes. |
| AP6-01–AP6-06 | Session composition/replay metadata, storage/event migrations, observability/error-code compatibility, security/replay/fault tests, examples/docs, and final compatibility verification. |

## 10. Change procedure

1. Identify every affected row in this matrix before editing code or profiles.
2. If a change is `Preserved` or `Adapted`, add/update compatibility tests and
   preserve old inputs/outputs through the relevant adapter/diagnostic path.
3. If a breaking change is unavoidable, move the row to **Versioned breaking
   change**, bump the owning schema/protocol/manifest/storage version, add
   negotiation/reader migration, update an ADR, release notes, user/developer
   documentation, and tests for old and new versions.
4. Run the compatibility gates listed in section 1; record intentional
   baseline changes in the [Architecture Baseline Metrics](architecture-baseline.md)
   and migration task report.
5. Update the matrix and the
   [All-Plugin Architecture Roadmap](all-plugin-architecture-roadmap.md) in the
   same change. Do not leave stale compatibility claims in documentation.
