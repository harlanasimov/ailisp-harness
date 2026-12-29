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
  `:model-capability`, `:model-route-target`, and `:model-route`;
  `ailh-services` registers `:time-context`, `:runtime` (core runtime
  settings only), `:profile-management`, `:profile-control`, and `:profile`.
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
  `ailh-config`; management profile composition implements the protocol so
  kernel startup diagnostics and control inspection can display the single
  foundation-resolved profile configuration.

## Layer precedence and merging

RFC-0005 Profile/Bundle composition layers are ordered by fixed precedence,
from lowest to highest:

1. Plugin Defaults;
2. Bundle Configuration;
3. Profile Configuration (shipped composition `:headless`/`:tui`/`:serve`,
   `:extends` parents, current profile, profile-local `:patches`, and CLI
   `--patch` overlays are resolved into this tier);
4. Environment Configuration;
5. Explicit Runtime Overrides.

Each layer is validated in isolation, then merged into the effective plist;
fields declared with `:merge-policy :deep-merge` merge nested plist keys,
while all other fields replace (`:time-context` and plugin row `:config` plists
are the deep-merge fields). The effective plist is validated again after merging.
`include-defaults` (or `config-effective-values`) overlays schema defaults in
schema order when callers need complete effective values.

Composition control keys (`:extends`, `:patches`, `:composition`) are control
metadata and are stripped before runtime configuration. The leaf profile
selects `:composition` when no explicit composition override is supplied.

## Profile plugin rows and effective plugin tree

Profiles and patches describe the plugin tree additively through canonical
RFC-0005 sections: `:configuration` (runtime selection/safety keys),
`:bundles` (selected built-in or registered bundles), `:plugins` (plugin
rows), and optional `:governance` (`:trusted-plugins`); flat composition fields
are not part of the profile schema. All shipped examples in
`examples/profiles/` use this canonical format; `profile.sexp.example` is the
smallest complete provider example, the RFC-0005 §5.2 scenario templates
(`development`, `agent-runtime`, `coding-agent`, `research-agent`,
`production`, `minimal`) cover typical deployment scenarios, and
`equity-research.sexp.example` combines provider, web, MCP, and context plugin
rows. A minimal shape is:

```lisp
(:id "local"
 :version "1.0.0"
 :configuration
 (:workspace-root "/path/to/workspace"
  :workspace-directory "/path/to/workspace"
  :session-directory "/tmp/ailisp-harness-sessions/"
  :allow-network-p t
  :provider-id :deepseek
  :model "deepseek-chat"
  :max-turns 24)
 :bundles (:core-base :core-orchestration)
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
            :credential-env "DEEPSEEK_API_KEY"))))
```

`:configuration` holds runtime selection/safety keys: `:provider-id`/`:model`,
`:start-plugins`, sandbox/approval/network policy, workspace paths,
`:time-context`, attachment limits, and turn limits; composable providers,
web/MCP/LSP servers, skills, workflows, and context budget/compaction settings
are selected through plugin bundles and rows. Flat runtime capability keys
(for example `:mcp-servers`, `:lsp-servers`, `:web`, `:skill-directories`, or
`:context`) are rejected, as are legacy flat bundle-selection keys,
profile-level `:config`/`:runtime`/`:plugin-defaults`, and legacy trust or
bundle aliases inside `:configuration`; trust belongs under `:governance`. Explicit-tree profiles set `:start-plugins t` in
`:configuration` to start the composed plugin tree during boot. External plugin descriptors for an
explicit tree are discovered from the default per-user plugin store
(`$HOME/.ailisp-harness/plugins/`, or `$XDG_DATA_HOME/ailisp-harness/plugins/`
when `XDG_DATA_HOME` is set); only active `:plugins` rows are loaded.

- `:plugins` is a list of plugin rows. Row keys:
  `:id` (row id, required; stable merge key), `:plugin` (plugin descriptor id;
  required for a new row, may be omitted when patching an existing row),
  `:config` (NIL or a safe property list with keyword keys; merged recursively
  across layers, explicit NIL clears), `:disabled` (boolean),
  `:replace` (boolean), and `:service-binding` (NIL, a service id symbol, or
  `(:service ID :contract-version VERSION :required BOOL)`; defaults are
  `"1.0"` and `T`). A disabled row is retained in the effective plugin tree for
  provenance but is excluded from catalog resolution, activation order, and
  boot, so it MAY use a placeholder or not-yet-installed third-party plugin id
  (the scenario profiles in `examples/profiles/` use `:third-party/...`
  placeholder rows; enable them after installing or adding the plugin).
- `:bundles` selects built-in core or registered bundles and defaults to
  `:core-base`; bundle rows seed default plugin rows and service bindings
  before profile/patch rows are applied. Governance trust uses
  `:governance (:trusted-plugins (...))`. Built-in bundles are `:core-base`
  (default thirty-six core rows, including
  prompt/workspace/context-budget/context-compaction/context-controller rows,
  content/attachment/session/persistence core and memory-provider rows,
  protected security, execution usage-ledger, execution-service, execution
  backend provider, and optional browser/computer-use adapter provider rows,
  advanced execution, tool registry/executor, tool approval/question provider
  rows, credential provider, model gateway, agent registry/loop/manager and
  `:core/run-manager` rows, and `:core/workspace`/`:core/task` domain rows),
  `:core-context` (nine
  prompt/context/content/attachment rows), `:core-storage`
  (`:core/content-store`, `:core/attachment-store`, `:core/session`,
  `:core/persistence` plus memory providers; PostgreSQL and SQLite persistence
  providers are available as replacement rows), `:core-tools` (security, ledger,
  execution service/backend providers, tool registry/executor, and
  `:core/builtin-tools` plus tool approval/question provider rows),
  `:core-integrations` (optional two-row MCP/LSP
  bundle), `:core-execution` (security, ledger, execution service/backend
  providers, optional browser/computer-use adapter providers, and advanced
  execution), `:core-model`, `:core-observability`
  (`:core/observability`), `:core-skills` (`:core/skills`),
  `:core-orchestration` (thirteen rows: security, execution ledger/service, tool
  registry/executor, tool approval/question provider rows, agent loop, skills,
  workflow, scheduler, subagent manager, and orchestration runtime), and `:core-providers` (`:core/model-gateway`,
  `:core/credential-provider`, `:provider/deepseek`,
  `:provider/openai-compatible`, `:provider/anthropic`,
  `:provider/gemini`). Selecting `:core-providers` or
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
  `:core/run-manager` `:config (:runtime-id "..." :persist-p t|nil
  :max-concurrent-runs N|nil)` (requires `:agent-registry` and `:agent-loop`
  services, optionally resolves `:persistence-service`); disabling
  `:core/run-manager` removes the `:run-manager` service and profile startup
  fails closed. `:core/content-store` also publishes
  `:artifact-service`; `:core/workspace` and `:core/task` publish the
  `:workspace-service` and `:task-service` domain services and have no row
  config keys. Orchestration plugin rows accept
  `:core/workflow` `:config (:workflow-directories (...))`,
  `:core/orchestration-scheduler` `:config (:max-concurrent N :policy
  :fifo|:priority)`, `:core/subagent-manager` `:config
  (:max-active-subagents N :max-depth N)` (requires the `:agent-loop`
  service and fails closed when it is unavailable), and `:core/orchestration` `:config
  (:register-tools-p t|nil)`; `:core/skills` also publishes the layered catalog as the
  `:skill-catalog` service. Disabling `:core/orchestration-scheduler` is
  independent; disabling `:core/orchestration` removes the
  `:orchestration-runtime` service and orchestration features are unavailable
  in the composed runtime.
- Profile files declare trust as `:governance (:trusted-plugins (...))`,
  carried into effective configuration as `:trusted-plugins`: an optional list
  of external plugin ids explicitly trusted to provide or replace protected
  services (security, execution,
  approval, policy, capability, audit, execution usage ledger, execution
  backend providers, session persistence). It is additive, has no implicit
  default, and merges by replacing the previous layer's list (duplicate or
  invalid entries fail validation). Built-in core plugins are trusted by
  construction; an external provider must also declare the protected
  contract's required `:permissions` in its manifest. An unauthorized external
  plugin fails closed during profile composition or activation with
  `bootstrap-protected-service-error` or `protected-service-violation`.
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
  `:plugin-ids`, `:service-bindings`, internal bundle-selection and
  disabled-bundle metadata, `:trusted-plugins`, `:issues`), and effective
  `:plugins` contains sanitized canonical rows. Dump/inspect surfaces redact
  schema-marked secrets (for example `:auth-token`) and literal
  `:headers`/`:environment` values to `"[REDACTED]"`, while runtime/effective
  accessors retain actual values. Service-binding entries include
  `:protected-p` and `:required-permission` for protected contracts. Activation
  loads active rows by plugin id rather than row order and delegates start
  order/waiting/degraded handling to kernel service/dependency resolution;
  active rows are authoritative and directory discovery only resolves
  descriptors referenced by those rows. Row `:config` is
  passed as factory initargs; factories that do not accept them fail closed.
  Runtime/profile composition supplies row config defaults through
  descriptor-declared `:runtime-config` metadata (including memory-to-file
  provider variants when runtime artifact/attachment directories are set), for
  both built-in descriptors and external `plugin.sexp` descriptors; external
  `:metadata` is loaded as a bounded safe property list and known
  `:runtime-config` bindings/variants are validated before composition.
  Explicit row `:config` always wins. Static defaults remain in each plugin's
  `plugin-config-spec`.
  Pilot core plugins validate row `:config` through shared kernel config specs:
  `:core/observability` accepts `:service-name`, `:provenance-enabled`,
  `:cost-enabled`, and `:otlp-endpoint`; `:core/skills` accepts
  `:skill-directories`, `:layer-name`, and `:priority`; `:core/model-gateway`
  accepts `:name`, token/timeout limits, and boolean middleware toggles
  (`:request-validation`, `:access-policy-middleware`,
  `:token-estimate-middleware`, `:budget-middleware`,
  `:telemetry-middleware`);
  `:provider/deepseek`, `:provider/openai-compatible`,
  `:provider/anthropic`, and `:provider/gemini` accept provider
  connection/model/credential-reference keys (`:credential-env` or
  `:credential-name`; never raw secrets) plus `:model-capabilities` when
  overriding model capabilities (capability entries
  accept structured-output, input/output modality lists, per-direction modality
  support maps with `:native/:transformed/:unsupported/:unknown`, and supported
  sampling parameter keys); they optionally
  inject the `:credential-provider` service when `:core/credential-provider`
  or a replacement credential provider is active. Context
  core plugins validate config through shared specs: `:core/workspace-instructions`
  accepts `:root`, `:directory`, `:filenames`, `:max-file-bytes`,
  `:max-total-bytes`, and `:role`; `:core/context-budgets` accepts
  `:context-window`, `:output-reserve`, `:pressure-threshold`, and
  `:critical-threshold`; `:core/context-compaction` accepts compaction and spill
  policy keys (`:keep-recent-turns`, `:keep-recent-events`,
  `:prune-tool-results-p`, `:keep-recent-tool-results`, `:max-summary-chars`,
  `:summary-prefix`, `:spill-max-inline-bytes`, `:spill-preview-bytes`,
  `:spill-enabled-p`); `:core/context` accepts
  `:model` and requires the context budget/policy and content services. Tool
  core plugins validate their config through shared specs: `:core/tool-executor`
  accepts `:approval-policy`, `:sandbox-mode`, `:workspace-root`,
  `:additional-roots`, `:allow-network-p`, `:timeout`, and `:max-attempts`;
  `:core/builtin-tools` requires `:tool-registry`, `:tool-executor`,
  `:content-store`, and `:attachment-store` services and accepts
  `:workspace-root`, `:workspace-directory`, `:additional-roots`,
  `:shell-executable`, `:auto-register-p`, and `:web-config` (safe plist with
  the web policy/search keys such as `:enabled` → `:enabled-p`,
  `:allowed-domains`, `:search-backend`, `:search-api-key-env`);
  `:core/mcp` and `:core/lsp` accept `:servers` and `:start-p`; orchestration
  core plugins validate `:workflow-directories`, `:max-concurrent`, `:policy`,
  `:max-active-subagents`, `:max-depth`, and `:register-tools-p`;
  `:core/security-manager` accepts `:manager-name`, `:audit-max-records`,
  `:approval-policy` (`:ask`, `:never`, `:defer`), and `:approval-timeout`;
  `:core/execution-service` accepts `:name`, `:approval-policy`,
  `:approval-timeout`, and `:idempotency-max-records` (default `1000`) and
  publishes both `:execution-service` and `:execution-backend-registry`;
  `:core/identity` accepts `:service-name` (default
  `"default-identity-service"`) and `:restore-p` (default `t`), restoring
  durable identity records from the injected/context-resolved
  `:persistence-service` when enabled. The optional `:core/memory` plugin accepts
  `:service-name`, `:restore-p`, `:default-mode` (`:keyword`, `:semantic`,
  `:hybrid`, `:episodic`, `:graph`, `:exact`, or `:auto`; default `:hybrid`),
  `:max-results` (default `20`), `:default-token-budget` (default `1024`),
  `:require-provenance` (default `t`), and `:respect-tenant-isolation` (default
  `t`); the `:memory` configuration domain also declares `:memory-enabled`,
  `:memory-storage-provider`, optional `:memory-vector-store-provider` /
  `:memory-embedding-provider`, and `:memory-consolidation-strategy`. Memory
  remains opt-in through bundle `:core-memory` and provides `:memory-service`. A disabled row
  does not load or provide its service; a `:replace t` row can
  substitute an external descriptor such as a replacement
  `:observability-hooks` provider. Identity records persisted through
  `identity-store` carry `:tenant-id` metadata and can be scoped with
  `make-identity-store :tenant-id` or `identity-store-list :tenant-id` for
  fail-closed tenant repository filtering. When profile composition supplies a kernel
  service registry, the runtime resolves required core components
  (prompt/context/context-controller/content/attachment/security/execution/
  tools/model/agent manager) from active plugin services and fails closed if a
  required service is missing; the core tree also publishes `:run-manager`,
  `:workspace-service`, `:task-service`, and `:artifact-service` for agent Run
  and RFC-0010 domain operations. The runtime calls `context-controller-for-run`
  for each agent model and effective context budget, resolves the required
  `:agent-loop` service to build agents, and does not fall back to a context
  binding or direct `make-agent` construction. Per-agent prompt, provider,
  skill catalog, tool registry, and model gateway instances are requested
  through capability scoped-construction generics rather than runtime
  constructors. Programmatic `make-runtime`
  requires `:service-registry` and has no direct-constructor fallback, and
  runtime configuration itself contains only core runtime settings rather than
  capability components. Low-level `make-agent`, `make-subagent`, and
  `make-context-governor` also require explicitly injected tool, policy, and
  store collaborators; standalone test construction helpers live under
  `t/support/`. Profile composition and recomposition source providers
  from active provider plugin rows; recomposition does not copy caller-injected
  provider registries across contexts.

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
  did not reach `:activated`, or remained blocked/degraded, while the kernel is
  running.
- `:bootstrap/missing-required-plugin` — required plugin dependency is absent
  rather than disabled.
- `:bootstrap/kernel-failure` — the Kernel reported a fatal consistency failure
  through `kernel-report-failure`; the bootstrap host recorded the failure and
  performed controlled shutdown (stopping the plugin tree, disposing host
  services, and marking the host `:failed`).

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
- Profile plugin composition validation cross-checks explicit web/search settings in the
  `:core/builtin-tools` row `:config (:web-config (...))`: when web tools are
  enabled or a search backend is configured, the profile must set
  `:allow-network-p t` and configure a backend (`:tavily` or `:brave` with
  endpoint/environment credential references); explicit `:search-backend :none`
  opts into web_fetch-only use. External search MCP servers may be configured
  in the `:core/mcp` row `:config (:servers (...))` instead.

## User file locations (default directory and XDG Base Directory)

Per-user runtime files default to the simple `$HOME/.ailisp-harness/`
directory. The XDG Base Directory Specification is still supported: a valid
absolute `XDG_*_HOME` environment value selects `$XDG_*_HOME/ailisp-harness/`;
otherwise the default `$HOME/.ailisp-harness/` is used. Resolution lives in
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
2. otherwise, the default `$HOME/.ailisp-harness/` directory is used.

The default directory holds `skills/`, `workflows/`, `plugins/`, `profile.sexp`,
`sessions/`, `attachments/`, `subagent-sessions/`, and `artifacts/`. Existing
XDG fallback locations (`$HOME/.config/ailisp-harness/`,
`$HOME/.local/share/ailisp-harness/`, etc.) remain supported for discovery:
candidate lists scan existing XDG fallback and default locations together, with
the preferred directory first.

Runtime defaults use the resolver for state/cache-backed storage:

- profile/CLI session backend: `sessions/` under state unless `--session-dir`
  or a profile `:session-directory` is supplied;
- subagent sessions: `subagent-sessions/` under state unless
  `:subagent-session-directory` is supplied;
- attachment store: `attachments/` under state unless `:attachment-directory`
  is supplied;
- artifact/content store: `artifacts/` under cache unless
  `:artifact-directory` is supplied.

Explicit CLI/profile paths always win: `--profile`, `--session-dir`,
`--plugin-dir`, `:session-directory`, `:attachment-directory`,
`:artifact-directory`, and `:subagent-session-directory`. Skill, workflow, and
provider directories are configured on the corresponding plugin rows. Supplying
an explicit `nil` for `:session-directory`, `:subagent-session-directory`,
`:attachment-directory`, or `:artifact-directory` selects memory-only storage
for that component; if no user state/cache directory can be resolved, the
runtime falls back to memory storage.

### Opt-in default profile discovery

`ailh-management:default-profile-path` returns the preferred path:
`$XDG_CONFIG_HOME/ailisp-harness/profile.sexp` when `XDG_CONFIG_HOME` is set,
otherwise `$HOME/.ailisp-harness/profile.sexp`.
`ailh-management:default-profile-paths` returns the candidate profile paths in
the same priority order, also including an existing XDG fallback
`$HOME/.config/ailisp-harness/profile.sexp`. `resolve-service-profile` only uses
these paths when
no explicit `--profile` / supplied profile is present and discovery is opted in
with `--discover-profile` or `AILISP_HARNESS_DISCOVER_PROFILE=1`. If a candidate
file exists, it is composed exactly like an explicit profile (including
`:extends`, `:patches`, and composition selection); if absent, the existing
no-profile behavior is unchanged and no error is raised. If it exists but is
invalid, profile validation fails closed with a profile/configuration error
(CLI exit code 4). Explicit `--profile` always wins over discovery. No profile
is loaded by default without opt-in. `examples/profiles/profile.sexp.example` is
a secret-free plugin-row starting point for this file; copy it to the default
`$HOME/.ailisp-harness/` (or `$XDG_CONFIG_HOME/ailisp-harness/` when configured)
location, replace the `/path/to/...` placeholders, and export
the provider credential environment variable. For stock research with web search/fetch and a read-only
market-data MCP server, start from
`examples/profiles/equity-research.sexp.example` and install the bundled
`examples/skills/equity-research/` skill into the user skills directory (or
configure a `:core/skills` row `:config (:skill-directories (...))`).
