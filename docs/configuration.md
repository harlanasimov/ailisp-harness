# Configuration and Priority

This document summarizes the declarative configuration schema, layer
resolution, safe profile parsing, defaults/validation ownership, and error
attribution for AILisp Harness.

## Unified model

Configuration uses one schema and resolution path:

- **`ailh-config` (`src/foundation/config/`)** owns the generic protocol:
  `schema.lisp` defines domains/fields, bounds, choices, defaults, secret
  metadata, child/item domains, `:merge-policy`, and schema dumps;
  `schema-normalizers.lisp` provides built-in value normalizers;
  `schema-validation.lisp` provides type/numeric validation, normalizer/validator
  application, plist normalization/validation, key checks, and effective
  values; `layers.lisp` provides `config-layer`, `resolve-config-layers`,
  generic normalization/path helpers, and the bounded safe S-expression reader;
  `domains.lisp` assembles the cached default registry from registered domain
  metadata; `conditions.lisp` carries domain/key/layer/source attribution.
- **Domain modules declare their own schemas at load time** through
  `register-default-config-domain` (never by adding fields to foundation):
  `content` registers `:attachment`; `builtins` registers `:web`;
  `execution-adapters` registers `:terminal`, `:run-code-language`, `:run-code`,
  and `:worktree`; `integrations` registers `:mcp-authorization`,
  `:mcp-server`, and `:lsp-server`; `llm` registers `:provider`,
  `:model-capability`, `:model-route-target`, and `:model-route`; `runtime`
  registers `:runtime-context`, `:time-context`, and `:runtime`; `management`
  registers `:profile-management`, `:profile-control`, and `:profile`.
- **Domain constructors and runtime/profile loaders consume schema metadata**:
  defaults come from `config-default-value` (or schema `:include-defaults`),
  validation/normalization use `normalize-config-plist`/`validate-config-plist`
  and `config-effective-values`, and domain modules keep only domain-specific
  coercion/checks.
- **Kernel plugin-local configuration remains separate**: `make-config-spec` and
  plugin instance validation live in `src/kernel/config.lisp` and never depend
  on `ailh-config` or capability modules.
- **Kernel configuration is an opaque protocol view**: `src/kernel/config-protocol.lisp`
  defines only `kernel-configuration-p` and `kernel-configuration-dump`.
  Schema, layer, and effective-value resolution live exclusively in
  `ailh-config`; the composition root (management profile composition)
  implements the protocol so kernel startup diagnostics and control inspection
  can display the single foundation-resolved profile configuration.

## Layer precedence and merging

Profile composition layers are ordered by `config-layer-priority` (lower first)
and resolved by `resolve-config-layers` for the `:profile` domain. Precedence,
from lowest to highest:

1. schema default value (and shipped defaults layer);
2. shipped composition (`:headless`, `:tui`, `:serve`);
3. `:extends` parent profile chain (parents before the leaf);
4. current profile;
5. profile-local `:patches`;
6. explicit CLI `--patch` overlays.

Each layer is validated in isolation, then merged into the effective plist;
fields declared with `:merge-policy :deep-merge` merge nested plist keys,
while all other fields replace (`:context`, `:web`, and `:time-context` are the
current deep-merge fields). The effective plist is validated again after merging.
`include-defaults` (or `config-effective-values`) overlays schema defaults in
schema order when callers need complete effective values.

Composition control keys (`:extends`, `:patches`, `:composition`) are stripped
before runtime configuration. The leaf profile selects `:composition` when no
explicit composition override is supplied.

## Profile plugin rows and effective plugin tree

Profiles and patches can describe the plugin tree additively; profiles that do
not use these keys keep the legacy `:plugin-directory`/
`:plugin-directories` discovery/loading behavior and emit deprecation warnings
(see [Deprecations and migration window](#deprecations-and-migration-window)).
All shipped profile examples in `examples/profiles/` use the new model with
zero deprecation warnings; `plugin-tree.sexp.example` is the smallest complete
provider example and `equity-research.sexp.example` combines provider, web,
MCP, and context plugin rows. A minimal shape is:

```lisp
(:id "local"
 :workspace-root "/path/to/workspace"
 :workspace-directory "/path/to/workspace"
 :session-directory "/tmp/ailisp-harness-sessions/"
 :allow-network-p t
 :plugin-bundles (:core-base :core-orchestration)
 :start-plugins t
 :plugins
 ((:id :core/builtin-tools
   :plugin :core/builtin-tools
   :config (:auto-register-p t
            :web-config (:enabled t
                         :search-backend :tavily
                         :search-api-key-env "TAVILY_API_KEY")))
  (:id :core/mcp
   :plugin :core/mcp
   :config (:start-p t :servers ((:id "market-data"
                                  :transport :stdio
                                  :command "/path/to/market-mcp"
                                  :arguments ("--stdio")
                                  :allow-tools ("quote" "fundamentals")
                                  :deny-tools ("write*" "trade*" "order*")
                                  :auto-approve-read-only-p t))))
  (:id :provider/deepseek
   :plugin :provider/deepseek
   :config (:provider-id :deepseek
            :model "deepseek-chat"
            :credential-env "DEEPSEEK_API_KEY")))
 :provider-id :deepseek
 :model "deepseek-chat"
 :max-turns 24)
```

`:provider-id`/`:model`, sandbox/approval/network policy, workspace paths, and
turn limits remain runtime selection/safety keys; composable providers, web/MCP/
LSP servers, skills, workflows, and context settings are selected through
plugin bundles and rows. Explicit-tree profiles set `:start-plugins t` to start
the composed plugin tree during boot. External plugin descriptors for an
explicit tree are discovered from the default per-user plugin store
(`$XDG_DATA_HOME/ailisp-harness/plugins/` or legacy
`$HOME/.ailisp-harness/plugins/`) plus any profile `:plugin-directories`
discovery directories, without enabling legacy automatic directory loading;
only active `:plugins` rows are loaded.

- `:plugins` is a list of plugin rows. Row keys:
  `:id` (row id, required; stable merge key), `:plugin` (plugin descriptor id;
  required for a new row, may be omitted when patching an existing row),
  `:config` (NIL or a safe property list with keyword keys; merged recursively
  across layers, explicit NIL clears), `:disabled` (boolean),
  `:replace` (boolean), and `:service-binding` (NIL, a service id symbol, or
  `(:service ID :contract-version VERSION :required BOOL)`; defaults are
  `"1.0"` and `T`).
- `:plugin-bundles` and `:disabled-plugin-bundles` select or disable built-in
  core plugin bundles. `:plugin-bundles` defaults to `:core-base`; bundle rows
  seed default plugin rows and service bindings before profile/patch rows are
  applied. Built-in bundles are `:core-base` (default twenty-nine core rows,
  including storage core/provider rows, the AP4-02 protected security,
  execution usage-ledger, execution-service, and execution backend provider
  rows, the AP4-03 prompt/workspace/budget/compaction/artifact/context
  controller rows, and the AP4-05 agent registry, loop, and lifecycle manager
  rows), `:core-context` (ten prompt/context/content/attachment
  rows), `:core-storage` (`:core/content-store`,
  `:core/attachment-store`, `:core/session`, `:core/persistence` plus memory
  providers), `:core-tools` (security, ledger, execution service/backend
  providers, tool registry/executor, and `:core/builtin-tools`),
  `:core-integrations` (optional two-row MCP/LSP bundle), `:core-execution` (security, ledger,
  execution service/backend providers, and advanced execution), `:core-model`,
  and the AP3-02 pilot bundles `:core-observability` (`:core/observability`),
  `:core-skills` (`:core/skills`), `:core-orchestration` (ten rows: security,
  execution ledger/service, tool registry/executor, skills, workflow,
  scheduler, subagent manager, and orchestration runtime), and `:core-providers`
  (`:core/model-gateway`, `:provider/deepseek`,
  `:provider/openai-compatible`). Selecting `:core-providers` or
  `:core-storage` together with `:core-base` merges duplicate rows by plugin
  id. Default storage provider rows use the memory backends; replace them in a
  profile or patch with `:replace t` and an absolute
  `:config (:directory "...")` to select file backends, for example
  `(:id :provider/content-memory :plugin :provider/content-file :replace t
  :config (:directory "/var/lib/ailisp-harness/content"))`. Session,
  persistence, and execution backend providers are protected and require the
  built-in `:session-persistence` or `:execution` permission (or explicit
  external `:trusted-plugins` authorization); disabling a backend provider
  makes the corresponding backend unavailable fail-closed. Agent plugin rows
  accept `:core/agent-loop` `:config (:default-max-turns N)` and
  `:core/agent-manager` `:config (:runtime-id "...":persist-p t|nil)`; disabling
  `:core/agent-manager` leaves the runtime fallback factory able to reuse the
  plugin registry/loop context bindings. Orchestration plugin rows accept
  `:core/workflow` `:config (:workflow-directories (...))`,
  `:core/orchestration-scheduler` `:config (:max-concurrent N :policy
  :fifo|:priority)`, `:core/subagent-manager` `:config
  (:max-active-subagents N :max-depth N)`, and `:core/orchestration` `:config
  (:register-tools-p t|nil)`; `:core/skills` also installs the layered catalog
  at `:ailh-skills/catalog`. Disabling `:core/orchestration-scheduler` is
  independent, while disabling the orchestration runtime plugin leaves runtime
  compatibility fallback able to assemble an orchestration runtime from active
  workflow/skill/subagent/tool services when the `:orchestration` runtime bundle
  is enabled; disabling the runtime `:orchestration` bundle suppresses the
  orchestration runtime entirely.
- `:trusted-plugins` is an optional list of external plugin ids explicitly
  trusted to provide or replace protected services (security, execution,
  approval, policy, capability, audit, execution usage ledger, execution
  backend providers, session persistence). It is additive, has no implicit
  default, and merges by replacing the previous layer's list (duplicate or
  invalid entries fail validation). Built-in core plugins are trusted by
  construction; an external provider must also declare the protected
  contract's required `:permissions` in its manifest. An unauthorized external
  plugin fails closed during profile composition, activation, or legacy load
  with `bootstrap-protected-service-error` or `protected-service-violation`.
  Later layers replace the list (clearing it in a patch removes trust);
  protected service provisioning also fails closed for out-of-lifecycle scope
  overlays and direct service-registry calls because protection is enforced on
  every kernel-registry registration path. See
  [Security review](security-review.md).
- Rows merge by `:id` across profile/extends/patch layers. Changing an
  existing row's `:plugin` requires `:replace t` on that layer (or an earlier
  row replacement), otherwise composition fails closed with layer/key/source
  attribution. Duplicate active plugin ids or duplicate active service bindings
  are rejected. Each effective row records `:bundles`, `:sources` (bundle and
  layer provenance), `:status` (`:enabled`/`:disabled`), `:active-p`, and
  `:replaced-plugin` when replaced.
- `bootstrap-profile-dump`, `profile-composition-dump`, and CLI
  `--dump-config` include `:plugin-tree` (`:rows`, `:active-row-ids`,
  `:plugin-ids`, `:service-bindings`, `:plugin-bundles`,
  `:disabled-plugin-bundles`, `:trusted-plugins`, `:issues`), and effective
  `:plugins` contains sanitized canonical rows. Dump/inspect surfaces redact
  schema-marked secrets (for example `:auth-token`) and literal
  `:headers`/`:environment` values to `"[REDACTED]"`, while runtime/effective
  accessors retain actual values. Service-binding entries include
  `:protected-p` and `:required-permission` for protected contracts. Activation loads active rows by plugin id rather
  than row order and delegates start order/waiting/degraded handling to kernel
  service/dependency resolution; when explicit plugin-tree keys are present the
  tree is authoritative over plugin-directory auto-loading. Row `:config` is
  passed as factory initargs; factories that do not accept them fail closed.
  Pilot core plugins validate row `:config` through shared kernel config specs:
  `:core/observability` accepts `:service-name`, `:provenance-enabled`,
  `:cost-enabled`, and `:otlp-endpoint`; `:core/skills` accepts
  `:skill-directories`, `:layer-name`, and `:priority`; `:core/model-gateway`
  accepts `:name`, token/timeout limits, and boolean middleware toggles;
  `:provider/deepseek` and `:provider/openai-compatible` accept provider
  connection/model/credential-environment keys (never raw secrets) plus
  `:model-capabilities` when overriding model capabilities. Context
  core plugins validate config through shared specs: `:core/workspace-instructions`
  accepts `:root`, `:directory`, `:filenames`, `:max-file-bytes`,
  `:max-total-bytes`, and `:role`; `:core/context-budgets` accepts
  `:context-window`, `:output-reserve`, `:pressure-threshold`, and
  `:critical-threshold`; `:core/context-compaction` accepts compaction and spill
  policy keys (`:keep-recent-turns`, `:keep-recent-events`,
  `:prune-tool-results-p`, `:keep-recent-tool-results`, `:max-summary-chars`,
  `:summary-prefix`, `:spill-max-inline-bytes`, `:spill-preview-bytes`,
  `:spill-enabled-p`); `:core/context-artifacts` resolves required
  `:content-store` and `:context-spill` services; `:core/context` accepts
  `:model` and requires the context budget/policy and content services. Tool
  core plugins validate their config through shared specs: `:core/tool-executor`
  accepts `:approval-policy`, `:sandbox-mode`, `:workspace-root`,
  `:additional-roots`, `:allow-network-p`, `:timeout`, and `:max-attempts`;
  `:core/builtin-tools` accepts `:workspace-root`, `:workspace-directory`,
  `:additional-roots`, `:shell-executable`, `:auto-register-p`, and
  `:web-config` (safe plist with the web policy/search keys such as `:enabled`
  → `:enabled-p`, `:allowed-domains`, `:search-backend`, `:search-api-key-env`);
  `:core/mcp` and `:core/lsp` accept `:servers` and `:start-p`; orchestration
  core plugins validate `:workflow-directories`, `:max-concurrent`, `:policy`,
  `:max-active-subagents`, `:max-depth`, and `:register-tools-p`. A disabled row
  does not load or provide its service; a `:replace t` row can
  substitute an external descriptor such as a replacement
  `:observability-hooks` provider. Runtime workspace/budget/compaction/spill
  configuration keeps precedence over matching plugin defaults through AP5-01;
  when values match, runtime consumes the plugin service objects and otherwise
  retains the direct compatibility fallback.

## Deprecations and migration window

AP5-04 adds compatibility adapters and warning-only deprecation diagnostics
for legacy composition inputs; existing profiles still boot and keep their
semantics, but diagnostics report migration guidance. The machine-readable
policy is exposed by `ailh-boot:bootstrap-deprecation-policy` and attached to
bootstrap diagnostics as `:deprecation-policy`.

- **Status/migration window:** `:deprecated`, starting at AP5-04, with earliest
  removal at AP6-06 and at least one published minor release after AP5-04.
  AP6-06 keeps these adapters active because the full removal conditions
  (versioned breaking change, ADR, compatibility-matrix update, migration
  guide, and elapsed migration window) still apply; new profiles must use
  `:plugin-bundles`/`:plugins` rows.
- **Removal conditions:** all shipped examples/templates/docs use `:plugins`
  rows and `:plugin-bundles`/`:disabled-plugin-bundles`; every legacy field has
  a tested replacement; a versioned replacement exists for
  `runtime-capability-plugin`; shipped examples report zero deprecation
  warnings; no supported workflow depends on legacy plugin-directory
  auto-loading; removal is recorded in an ADR, compatibility matrix, release
  notes, migration guide, and versioned breaking change.
- **Warning codes:** `:deprecation/profile-field`,
  `:deprecation/plugin-directory`, `:deprecation/runtime-capability-plugin`.
  Warnings carry `:severity :warning`, `:status :deprecated`, `:field` or
  `:plugin-id`, `:replacement`, `:migration`, `:migration-window`, and
  `:removal-task :ap6-06`. Warnings never make diagnostics `:ok` false and never
  trigger fail-fast startup.

| Legacy input | Deprecation code | Replacement guidance |
| --- | --- | --- |
| `:providers`, `:model-routes` | `:deprecation/profile-field` | Provider plugin rows (`:provider/deepseek` / `:provider/openai-compatible`) under `:plugins` with `:plugin-bundles (:core-base :core-providers)`; credential env references only. |
| `:mcp-servers`, `:lsp-servers` | `:deprecation/profile-field` | `:core/mcp` or `:core/lsp` row with `:config (:servers (...))`, or `:plugin-bundles (:core-base :core-integrations)`. |
| `:skill-directories`, `:workflow-directories` | `:deprecation/profile-field` | `:core/skills` / `:core/workflow` row `:config` with matching directories. |
| `:context` | `:deprecation/profile-field` | `:core/context-budgets` and `:core/context-compaction` row configs. |
| `:web` | `:deprecation/profile-field` | `:core/builtin-tools` row config (the compatibility adapter continues translating `:web` during the migration window). |
| `:bundles`, `:disabled-bundles` | `:deprecation/profile-field` | `:plugin-bundles`, `:disabled-plugin-bundles`, or disabled `:plugins` rows. |
| `:plugin-directory`, `:plugin-directories` | `:deprecation/plugin-directory` | Explicit `:plugins` rows (with `:trusted-plugins` for protected services); directories remain only for descriptor discovery during migration. |
| `runtime-capability-plugin` / `make-runtime-capability-plugin` | `:deprecation/runtime-capability-plugin` | Domain core plugin/`:plugins` row publishing a versioned kernel service contract; construction signals `runtime-capability-plugin-deprecated` warning and host diagnostics report `plugin-deprecation-diagnostics`. |

Deprecation diagnostics are visible in `bootstrap-profile-dump`
(`:deprecations`), `profile-composition-dump` (`:deprecations`),
`--dump-config` (`:deprecations` and `:diagnostics :warnings`),
`bootstrap-host-diagnostics` (`:warnings`/`:deprecations`,
`:warning-summary`, `:deprecation-policy`), `diagnostics`/`diagnostics summary`,
`health`, and `plugin doctor`. Per-field replacements are defined in
`src/boot/deprecation.lisp` (`+bootstrap-legacy-profile-field-migrations+`);
new profiles should use `examples/profiles/plugin-tree.sexp.example` as the
starting template.

## Boot diagnostics and fail-fast output

Bootstrap host operations expose deterministic fail-fast diagnostics through
`bootstrap-host-diagnostics` and the `bootstrap-fail-fast-error` condition.
Reports contain `:ok`, `:stage`, `:state`, `:code`, `:issues`, and `:summary`;
each issue carries a stable `:code` keyword (also present after a failed boot
in health, doctor, and `--dump-config` output):

- `:bootstrap/missing-service` — active plugin required service has no active
  provider.
- `:bootstrap/disabled-required-plugin` — active plugin depends on a disabled
  plugin row or a required service whose provider is disabled.
- `:bootstrap/provider-incompatible` — descriptor/runtime/version-requirement
  incompatibility or contract-version mismatch/provider conflict.
- `:bootstrap/bundle-error` — invalid/unknown core bundle selection,
  unresolved bundle dependency, or bundle assembly error.
- `:bootstrap/partial-startup` — kernel start failed/rolled back or a plugin
  did not reach `:started`/`:degraded` while the kernel is running.
- `:bootstrap/missing-required-plugin` — required plugin dependency is absent
  rather than disabled.

`bootstrap-start`, `bootstrap-activate-plugin-tree`, and
`bootstrap-load-core-plugin-bundles` fail closed on fatal diagnostics. On
failure they stop started plugins in reverse dependency order (disposing
scopes), dispose host service effects, mark the host `:failed`, and retain the
failure issues. `bootstrap-host-health`, management/service health reports,
`plugin doctor`, and CLI `--dump-config` include the diagnostic report; text
formatters print the lowercase stable code for each issue.

## Error attribution and safety

Validation failures identify **layer, key, and source**:

- `invalid-configuration` exposes `invalid-configuration-domain`,
  `invalid-configuration-key`, `invalid-configuration-layer`, and
  `invalid-configuration-source`; its message includes
  `[layer ..., key ..., source ...]` when layer/source context is present.
- `invalid-management-profile` exposes
  `invalid-management-profile-layer`/`-key`/`-source`;
  `invalid-runtime-config` exposes the matching runtime readers. Both preserve
  the attributed context when catching lower-level schema failures, and
  `runtime-config-from-profile-plist` accepts `:source` (propagated into child
  domain validation) so profile loading reports the originating file/layer.
- Profile files are read with `read-safe-config-sexp-file`:
  `*read-eval*` is disabled, trailing data is rejected, input size is bounded,
  and values are checked with `config-safe-value-p` (cycle/depth/length
  bounded). Unsupported objects and unsafe reader forms fail closed. Plugin
  manifest parsing applies comparable safety bounds (1 MiB file, 32 nesting
  depth, node/string limits, cycle/shared-structure rejection) and rejects
  unknown/duplicate keys and external source-type spoofing; see
  [Security review](security-review.md).
- Credentials must not be written to a profile as raw secrets; use environment
  variable references or a credential provider. Dump/inspect output redacts
  schema-marked secret fields and literal MCP/LSP header/environment values,
  but profiles and patches remain trusted operator files: protect their
  permissions and avoid literal credentials. Relative paths resolve from the
  directory containing the referenced profile or patch; explicit CLI patches
  typically resolve from the current directory.
- Runtime profile validation cross-checks explicit legacy `:web`/search
  settings: a profile that explicitly enables `:web` or configures a search
  backend must set `:allow-network-p t` and configure a backend (`:tavily` or
  `:brave` with endpoint/environment credential references); explicit
  `:search-backend :none` opts into web_fetch-only use. New profiles set the
  same keys in `:core/builtin-tools` row `:config (:web-config (...))` (ensure
  `:allow-network-p t`), and external search MCP servers may be configured in
  the `:core/mcp` row `:config (:servers (...))` instead.

## User file locations (XDG Base Directory and legacy default)

Per-user runtime files support the XDG Base Directory Specification and the
legacy default `$HOME/.ailisp-harness/` directory. Resolution lives in
`ailh-platform` (`src/kernel/platform/xdg.lisp`) so it uses the injected
runtime environment and stays independent of capability modules.

XDG base helpers:

| Purpose | Environment variable | Default when unset/invalid | Used by |
| --- | --- | --- | --- |
| Configuration | `XDG_CONFIG_HOME` | `$HOME/.config` | `xdg-config-home`, `xdg-config-directory` |
| Data | `XDG_DATA_HOME` | `$HOME/.local/share` | `xdg-data-home`, `xdg-data-directory` |
| State | `XDG_STATE_HOME` | `$HOME/.local/state` | `xdg-state-home`, `xdg-state-directory`; default `sessions/`, `attachments/`, and `subagent-sessions/` |
| Cache | `XDG_CACHE_HOME` | `$HOME/.cache` | `xdg-cache-home`, `xdg-cache-directory`; default `artifacts/` |
| Runtime | `XDG_RUNTIME_DIR` | none (NIL) | `xdg-runtime-directory`; no fallback is defined by XDG |

Environment values must be non-empty absolute paths; empty, relative, or
invalid values are ignored and fall back to the default above (except
`XDG_RUNTIME_DIR`, whose fallback is `NIL`).

Application user-directory helpers (`user-config-directory`,
`user-data-directory`, `user-state-directory`, `user-cache-directory`, and the
candidate-list helpers `user-config-directories` / `user-data-directories`)
apply this precedence:

1. a valid absolute `XDG_*_HOME` value selects `$XDG_*_HOME/ailisp-harness/`;
2. otherwise, an existing `$HOME/.ailisp-harness/` directory is used;
3. otherwise, the XDG fallback (`$HOME/.config/ailisp-harness/`,
   `$HOME/.local/share/ailisp-harness/`, etc.) applies.

The legacy directory holds `skills/`, `workflows/`, `plugins/`, `profile.sexp`,
`sessions/`, `attachments/`, `subagent-sessions/`, and `artifacts/`. Discovery
scans an existing XDG location and legacy location together, with the preferred
directory first.

Runtime defaults use the resolver for state/cache-backed storage:

- profile/CLI session backend: state `sessions/` unless `--session-dir` or a
  profile `:session-directory` is supplied;
- subagent sessions: state `subagent-sessions/` unless
  `:subagent-session-directory` is supplied;
- attachment store: state `attachments/` unless `:attachment-directory` is
  supplied;
- artifact/content store: cache `artifacts/` unless `:context :artifact-directory` is supplied.

Explicit CLI/profile paths always win: `--profile`, `--session-dir`,
`--plugin-dir`, `:session-directory`, `:plugin-directory`/
`:plugin-directories`, `:skill-directories`, `:workflow-directories`,
`:attachment-directory`, `:artifact-directory`, and
`:subagent-session-directory`. Supplying an explicit `nil` for
`:session-directory`, `:subagent-session-directory`,
`:attachment-directory`, or `:context :artifact-directory` selects memory-only
storage for that component; if no user state/cache directory can be resolved,
the runtime falls back to memory storage.

### Opt-in default profile discovery

`ailh-management:default-profile-path` returns the preferred path:
`$XDG_CONFIG_HOME/ailisp-harness/profile.sexp` when `XDG_CONFIG_HOME` is set,
otherwise `$HOME/.ailisp-harness/profile.sexp` when that legacy directory
exists, otherwise `$HOME/.config/ailisp-harness/profile.sexp`.
`ailh-management:default-profile-paths` returns the candidate profile paths in
the same priority order. `resolve-service-profile` only uses these paths when
no explicit `--profile` / supplied profile is present and discovery is opted in
with `--discover-profile` or `AILISP_HARNESS_DISCOVER_PROFILE=1`. If a candidate
file exists, it is composed exactly like an explicit profile (including
`:extends`, `:patches`, and composition selection); if absent, the existing
no-profile behavior is unchanged and no error is raised. If it exists but is
invalid, profile validation fails closed with a profile/configuration error
(CLI exit code 4). Explicit `--profile` always wins over discovery. No profile
is loaded by default without opt-in. `examples/profiles/profile.sexp.example` is
a generic secret-free starting point for this file; copy it to the XDG or
legacy default location, replace the `/path/to/...` placeholders, and uncomment
one provider example. For stock research with web search/fetch and a read-only
market-data MCP server, start from
`examples/profiles/equity-research.sexp.example` and install the bundled
`examples/skills/equity-research/` skill into the user skills directory (or
configure a `:core/skills` row `:config (:skill-directories (...))`).
