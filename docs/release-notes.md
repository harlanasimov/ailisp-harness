# Release Notes

## Unreleased — All-Plugin architecture closeout (AP6-06)

### Removed

- Removed dead transitional compatibility factories with no runtime callers:
  ten `make-core-*` exports from `ailh-runtime`,
  `make-builtins-core-plugin` from `ailh-builtins`, and
  `make-mcp-integration-core-plugin` / `make-lsp-integration-core-plugin` from
  `ailh-integrations`; architecture guards assert the symbols remain absent.
  Built-in core plugin descriptors use domain plugin factories. For the
  internal prototype (ADR-0184), all compatibility adapters were removed:
  legacy profile fields, profile plugin-directory discovery,
  `runtime-capability-registry`/`runtime-capability-plugin`,
  `src/boot/deprecation.lisp`, `src/runtime/capabilities.lisp`,
  `src/application/providers.lisp`, and deprecation diagnostics. Profiles now
  reject legacy flat composition keys through the `:profile-runtime` schema.

### Changed

- Completed the RFC-0001–RFC-0006 implementation audit
  (`docs/rfc-0001-0006-core-status.md`), updated RFC index/status headers
  (RFC-0001 accepted/core implemented, RFC-0002–0006 core implemented with
  partial/deferred areas, RFC-0004 records AP0–AP6 completion), and refreshed
  README, user/developer/configuration/architecture/compatibility/roadmap/
  inventory/package/release/changelog documentation to remove stale transition
  claims. No unresolved TODO/FIXME markers remain in production scripts/tests.
- Production metrics become 39 packages, 217 edges, 0 cycles, 5918 exports
  (`ailh-runtime` 171, `ailh-builtins` 59, `ailh-integrations` 185,
  `ailh-boot` 149), 453 production source files, and 126319 production lines;
  service contracts remain 55 (55 active, 23 protected).

### Verification

- `./scripts/check.sh` passes with zero compiler warnings and
  32734 FiveAM checks (32732 pass, 2 opt-in live-provider skips, 0 fail), 7 Emacs ERT tests, documentation consistency; benchmark/stability, coverage gate (67.7%), and
  reproducible release checks pass.

## Unreleased — Consolidated architecture compliance gates (AP6-05)

### Added

- Added `t/architecture/all-plugin-compliance-tests.lisp` (suite
  `:ailh-all-plugin-compliance`) consolidating dependency guards, the reviewed
  host allowlist, AST-based no-direct-constructor checks, built-in core plugin
  contract-test coverage, and the tree boot matrix for core bundles, shipped
  compositions/profiles, and alternate storage providers.
- Extended `scripts/all-plugin-boundary-check.lisp` to print the reviewed host
  allowlist and reject duplicate role-allowlist entries, with fixture tests for
  unclassified packages and capability-to-host imports.

### Changed

- Direct construction of replaceable core components is now guarded by a
  reviewed allowlist of 33 constructors and 111 canonical/plugin/compatibility
  fallback sites; new sites fail the default test run until explicitly
  reviewed.
- Every built-in core plugin descriptor/system is mapped to contract tests and
  verified for contract inventory, protection, and factory contract parity; all
  catalog core bundles and shipped profile examples are booted and checked for
  load/start/health/shutdown cleanup.

### Verification

- Targeted `:ailh-all-plugin-compliance` suite passes (2373 checks);
  `./scripts/check-all-plugin-boundaries.sh` passes with host allowlist output
  and zero violations; full `./scripts/check.sh` passes with zero compiler
  warnings. Production metrics remain 39 packages, 217 edges, 5931 exports,
  453 source files, 126420 lines, and 55 active service contracts (23
  protected).

## Unreleased — Performance baselines and scoped service resolution caching (AP6-04)

### Added

- Extended `scripts/benchmark.lisp` (run via `./scripts/bench.sh`) with
  deterministic plugin-tree resolution, warmed bootstrap-host startup, scoped
  service lookup, prompt assembly, and agent create/run split workloads, with
  structural/digest invariants and informational timings.
- Committed reference benchmark output in `docs/performance-baseline.sexp` and
  documented fields, workloads, invariants, and the caching/regression policy
  in `docs/performance.md`.
- Added `t/kernel/performance-caching-tests.lisp` (suite
  `:ailh-performance-caching`) covering singleton/effective-definition cache
  hits, missing-entry invalidation, child overlay shadow/restore, parent
  replacement, explicit reset-cache, scope disposal, detached-overlay parent
  replacement visibility, and prompt registry/snapshot ordering.

### Changed

- Child service-registry overlays now cache effective service definitions with
  per-registry mutation generations; register/unregister/dispose invalidates
  lookup and singleton caches across descendants, root registries read local
  tables directly, and detached overlays bypass the lookup cache and revalidate
  parent definitions. Replacement/disposal semantics remain unchanged.
- Prompt section merging and snapshot rendering use linear list construction
  while preserving section order, text, and digests; dynamic sections are still
  re-resolved per request.

### Verification

- `./scripts/bench.sh` passes with all existing and new deterministic
  invariants/digests; targeted `:ailh-performance-caching` suite passes.
  `./scripts/check.sh` passes with zero compiler warnings.

## Unreleased — Security review, manifest bounds, protected-service hardening, and dump redaction (AP6-03)

### Added

- Added [Security review and threat model](security-review.md) covering
  protected services, external plugin trust, manifest parsing safety, secret
  redaction, profile overrides, and tool/execution boundaries, with an evidence
  matrix and residual-risk checklist.
- Added `t/plugins/security-review-tests.lisp` (suite `:ailh-security-review`)
  with adversarial/misconfigured plugin cases for manifest parsing, protected
  service bypass attempts, profile trust/overrides, secret redaction, and
  guarded plugin tool execution.

### Security

- Plugin manifest parsing (`load-plugin-descriptor`) now bounds input (1 MiB
  default file size, 32 nesting depth, 16384 nodes, 1 MiB string/symbol
  length), rejects cyclic/shared structures, and preserves `*read-eval* nil`
  and strict single-form/known-key validation.
- Protected service contracts are enforced on every kernel service-registry
  registration, including scope overlays and direct registry calls outside a
  plugin lifecycle; caller-supplied `:owner` cannot bypass trusted plugin
  identity.
- Profile, composition, application-service dump, and host/control inspect
  surfaces redact schema-marked secrets (such as `:auth-token`) and literal
  MCP/LSP `:headers`/`:environment` values to `"[REDACTED]"`; runtime/effective
  configuration accessors retain actual values for provider/MCP/LSP startup.
- Added ADR-0180.

### Verification

- Focused suite `:ailh-security-review` passes with the existing loader,
  bootstrap, security/execution plugin, tools, services, control, CLI, and
  architecture suites. `./scripts/check.sh` passes with zero compiler warnings.

## Unreleased — Lifecycle fault injection and causal failure health (AP6-02)

### Fixed

- Failed plugin initialize/start now restores the context snapshot captured
  before the lifecycle method; failed kernel startup restores the original
  start snapshot.
- Bulk `kernel-stop` and startup rollback dispose the plugin scope best-effort
  after a plugin stop method fails, preventing leaked plugin threads, child
  processes, services, service listeners, and scopes while transactional
  unload/replace still retain the old scope for rollback.
- `kernel-health-check` reports `:failed` plugins as `:unhealthy` with
  `:error` and a `:plugin-failed` issue; management `plugin-why`,
  `plugin-doctor`, and health summaries report failed plugins and their actual
  failure cause even when the kernel stopped after failed startup. Control
  diagnostics inherit the same issues.

### Verification

- Added `t/kernel/lifecycle-fault-injection-tests.lisp` (suite
  `:ailh-lifecycle-faults`) with startup/initialize failure, startup rollback
  with failing stop, bulk shutdown stop failure, unload/replace failure and
  rollback-failed, service disappearance/waiting/degraded recovery, provider
  stop-failure consumer restore/restart failure, and bootstrap-host
  startup/shutdown failure tests using real worker threads and child processes,
  child scopes, and effects. `./scripts/check.sh` passes with zero compiler
  warnings.

## Unreleased — Session plugin composition recording (AP6-01)

### Added

- Durable sessions created through the CLI/control host now record effective
  plugin composition under `:plugin-composition` metadata (schema version 1):
  plugin IDs, versions, statuses, declared service contracts, and service
  providers with contract versions and protected flags.
- `bootstrap-host-plugin-composition` captures the active bootstrap-host
  composition; control exposes `control-host-plugin-composition` and
  `:inspect/plugin-composition`, and diagnostics/`--dump-config` include
  `:plugin-composition`.
- Session composition APIs (`validate-session-plugin-composition`,
  `migrate-session-plugin-composition`, `session-metadata-plugin-composition`,
  `session-metadata-with-plugin-composition`, `session-plugin-composition-report`,
  `assert-session-plugin-composition-compatible`,
  `session-replay-plugin-composition-report`) validate/migrate recorded
  composition and compare it with current host composition.
- Replay/fork/export/import now validate or migrate composition: legacy
  sessions without metadata migrate to `:legacy-unrecorded` (or current
  composition where supplied); incompatible replay/fork/import fails clearly
  with `session-plugin-composition-incompatible` / control error
  `:composition-incompatible`; JSON export and control replay include
  `:plugin-composition` and `:plugin-composition-report`, and Markdown export
  prints a composition summary.

### Verification

- Focused session, control, services, CLI, and architecture tests cover schema
  validation, legacy migration, compatible/incompatible comparisons, import/
  fork/export/replay behavior, control error mapping, real profile composition
  (plugin versions, service providers, contract versions), and inspect/dump
  surfaces. `./scripts/check.sh` passes with zero compiler warnings.

## Unreleased — All-plugin examples and documentation migration (AP5-05)

### Changed

- Migrated all shipped profile templates to the `:plugin-bundles` +
  `:plugins` rows composition model (no compatibility adapters remain):
  `equity-research.sexp.example`, `market-mcp.sexp.example`,
  `live-acceptance-deepseek.sexp.example`/`live-acceptance-openai.sexp.example`,
  `plugin-tree.sexp.example`, and `profile.sexp.example`.
- Added profile-row support for `:core/builtin-tools` `:web-config` (safe plist
  validation/coercion, service exposure, and runtime readiness/effective-config
  resolution), provider `:model-capabilities`, and explicit-tree external
  descriptor discovery from the default per-user plugin store.
- Updated the market-MCP and live-acceptance helpers to use plugin-row MCP and
  provider configuration exclusively.
- Updated user, configuration, developer, architecture, core-plugin template,
  README, examples, and hello plugin documentation; added a developer guide for
  adding core and extension plugins and ADR-0177.

### Verification

- Targeted suites cover migrated examples, plugin-row web/provider/MCP
  behavior, explicit-tree store discovery, hello bootstrap-host/profile-row
  loading, market-MCP helpers, live acceptance, architecture guards, and
  documentation consistency; `./scripts/check.sh` passes with zero compiler
  warnings.

## Unreleased — Reference `hello` plugin example

### Added

- Added a complete reference plugin at `examples/plugins/hello/`
  (`ailh-plugin-hello`, plugin id `:hello`) with:
  - declarative string configuration for `:greeting`, `:recipient`, and
    `:punctuation` (defaulting to `Hello, AILisp Harness!`) plus config
    validation;
  - `plugin-initialize`, `plugin-start`, `plugin-stop`, `plugin-dispose`, and
    `plugin-health` lifecycle hooks;
  - context publication (`+greeting-service-key+`) with a reversible cleanup
    effect, named service registration (`:hello/greeting`, contract `1.0`),
    scoped contribution (`:hello`/`:greeting`), and a `:hello/greet` typed event
    listener with optional `:recipient` data;
  - a full `plugin.sexp` manifest with version `1.0.0`, runtime minimum
    `0.3.1`, manifest version, service contract metadata, and a usage/copying
    guide (`examples/plugins/hello/README.md`).
- Added `ailh-hello-plugin` tests (37 checks) covering config defaults and
  validation, service registry/context/scope publication, event responses,
  health, stop cleanup, and restart state rebuilds; updated loader,
  introspection, management store, M34 manifest fixtures, architecture
  naming/boundary, compliance, and documentation tests/examples.

### Changed

- Renamed `examples/plugins/example/` (`ailh-plugin-example`) to
  `examples/plugins/hello/` (`ailh-plugin-hello`) and updated the ASDF system,
  package, plugin id, factory symbol, test suite, CLI examples, and active
  documentation references. The plugin still depends only on `ailh-kernel`.

### Verification

- Targeted suites passed: `:ailh-hello-plugin` (37 checks), `:ailh-loader`
  (47 checks), `:ailh-introspection` (29 checks), `:ailh-management-m24`
  (214 checks), `:ailh-m34` (203 checks), `:ailh-architecture` (5339 checks),
  `:ailh-docs` (18 checks), and `:ailh-compliance` (1089 checks).
- `./scripts/check.sh` passes with zero compiler warnings, 19774 FiveAM checks
  (19772 pass, 2 opt-in live-provider skips, 0 failures), 7 Emacs ERT tests,
  coverage gate (66.9%), and reproducible release checks.

## Unreleased — PDF page ranges and extraction provenance

### Added

- Added `web_fetch` PDF page selection (`:pdf-pages` with 1-based selectors
  such as `"1-5,8,10-12"`), page limits (`:max-pdf-pages` override and
  `:web :max-pdf-pages` policy default 20, range 1-100), and `[page N]` page
  markers in extracted PDF text plus wrapper fields `pages:`,
  `pages-truncated:`, and `missing-pages:`. Page selections over the limit,
  malformed selectors, and reversed ranges fail with clear
  `builtin-tool-error` diagnostics; the raw response artifact is still
  preserved for inspection.
- Added `extractor:` provenance metadata to `web_fetch` output:
  `builtin` (native PDF content-stream extraction), `pdftotext` (compressed
  PDF fallback), `builtin-html` (HTML-to-Markdown), `raw` (plain text), or
  `none` (binary/failed extraction).
- Compressed-PDF fallback now runs `pdftotext` in bounded page ranges with a
  shared timeout and extracts page numbers from form-feed page boundaries;
  native uncompressed extraction exposes per-stream pages for selection and
  labeling.
- Added `total-pages:` and `unread-pages:` wrapper fields: total page counts are
  parsed from the PDF page tree/page objects, with an optional bounded `pdfinfo`
  fallback (`AILISP_HARNESS_PDFINFO`, `PATH`, or standard paths) when native
  parsing cannot determine the count; page-limit notes now include the total
  and unread page count when known so agents can tell whether pages remain.

### Verification

- Builtins tests cover default PDF page limits and truncation notes, explicit
  page selectors (single, discontiguous, missing pages), invalid/over-limit
  selector rejection, `:max-pdf-pages` override handling, uncompressed and
  `pdftotext` multi-page extraction with `[page N]` markers, `total-pages:`/
  `unread-pages:` values and limit-note details, and `extractor:` fields for
  HTML, native PDF, `pdftotext`, text, and binary responses.
- `./scripts/check.sh` passes with zero compiler warnings, 19745 FiveAM
  checks (19743 pass, 2 opt-in live-provider skips, 0 failures), 7 Emacs ERT
  tests, coverage gate (66.9%), and reproducible release checks.

## Unreleased — Web fetch extraction and PDF support

### Added

- `web_fetch` now extracts readable content from HTML/XHTML into Markdown
  (title, publication date/time, headings, paragraphs, lists, links, emphasis,
  blockquotes, and preformatted blocks) while suppressing scripts, styles,
  navigation, footers, forms, and other boilerplate. It prefers the first
  substantial `<article>`, then `<main>`, then `<body>`.
- `web_fetch` extracts PDF text from uncompressed content streams natively and
  falls back to an optional `pdftotext` binary (resolved from
  `AILISP_HARNESS_PDFTOTEXT`, `PATH`, or standard Homebrew/Linux locations) for
  compressed PDFs such as SEC filings and earnings reports; process execution is
  timeout/cancellation/bounded-output supervised.
- Every successful `web_fetch` stores the raw response as a `:web-content`
  artifact in the runtime content store. Textual responses are stored as text;
  PDF and other binary responses are stored as base64 with `:encoding "base64"`
  and the original media type/status/byte-length metadata. The untrusted wrapper
  now reports `title`, `published_at`, `artifact`, artifact media type/encoding/
  bytes, `content-format`, and non-fatal extraction notices; `read_artifact` can
  retrieve the preserved original.
- Added a binary-safe curl transport path for `web_fetch` so PDF downloads are
  not decoded as text lines; requests still honor domain policy, redirects,
  timeout, cancellation, and response byte bounds.

### Changed

- Raised the default `:web :max-bytes` from 65536 to 1048576 so typical HTML and
  PDF documents are downloaded intact before extraction; the equity-research
  profile template now uses `:max-bytes 2097152`.

### Verification

- Builtins tests cover HTML Markdown extraction and boilerplate removal at the
  metadata level, raw artifact preservation/retrieval, native uncompressed PDF
  extraction and base64 artifact round-trip, compressed PDF `pdftotext`
  fallback when available, invalid/binary response fallback with preserved
  artifacts, and binary PDF download through the curl transport against a local
  mock server.
- `./scripts/check.sh` passes with zero compiler warnings, 19685 FiveAM checks
  (19683 pass, 2 opt-in live-provider skips, 0 failures), 7 Emacs ERT tests,
  coverage gate (66.8%), and reproducible release checks.

## Unreleased — Search/fetch and MCP readiness diagnostics

### Added

- Extended `runtime-diagnostics` with `:readiness` for MCP servers (`:id`,
  `:status`, `:ready-p`, `:lazy-p`, `:usable-p`, `:degraded-p`, `:reason`,
  `:message`) and web tools (`:fetch` / `:search` status, backend, network
  policy, credential env name and availability boolean, degradation reason) and
  added degraded MCP/web-search entries to `:issues`. Existing MCP single-server
  failure isolation is preserved; credential values are never exposed.
- Added CLI `diagnostics summary` readable output, included web readiness in
  `health` text output, and made `run`/`chat` print `[diagnostic]` warnings
  before starting when MCP servers or a configured search backend are not ready
  (for example missing secret env vars or network policy disabled), directing
  users to `diagnostics summary`. Default intentionally-unconfigured web search
  (`:search-backend :none`) and disabled web tools remain quiet and do not mark
  health degraded.

### Verification

- Runtime tests cover missing/present search credential readiness, secret
  redaction, injected search function readiness, default unconfigured/network
  status without false degradation, and MCP readiness fields. CLI tests cover
  `diagnostics summary` output and startup warnings on a degraded runtime.
- `./scripts/check.sh` passes with zero compiler warnings, 19632 FiveAM checks
  (19630 pass, 2 opt-in live-provider skips, 0 failures), 7 Emacs ERT tests,
  coverage gate (66.8%), and reproducible release checks.

## Unreleased — Web search backends, filters, and profile validation

### Added

- Added a built-in `:brave` search backend (HTTP GET with `X-Subscription-Token`
  header, freshness/news mapping, `site:` domain filters, and Brave
  `web.results` parsing) alongside `:tavily`; `:none` remains the default and
  `web_search` now returns a clear configuration error mentioning backends,
  injected search functions, and search MCP servers.
- Added `web_search` filters `:topic` (`general`/`news`/`finance`),
  `:time-range` (`day`/`week`/`month`/`year`), `:days`, `:start-date`,
  `:end-date`, `:include-domains`, and `:exclude-domains`. Tavily requests send
  `topic`, `time_range`, `days`, `start_date`, `end_date`, `include_domains`,
  and `exclude_domains`; result parsing and formatting preserve
  `published_date` and `score` metadata.
- Added runtime profile validation with clear `invalid-runtime-config` errors
  when a profile explicitly enables web tools/search but `:allow-network-p` is
  NIL or no search backend is configured; `:search-backend :none` explicitly
  opts into web_fetch-only use. Documented a read-only search/news MCP
  configuration alternative.

### Verification

- Builtins tests cover profile validation errors, default `:none` error text,
  Tavily/Brave request construction, domain/time/news filters, metadata
  preservation, Brave config validation, and invalid option rejection.
- `./scripts/check.sh` passes with zero compiler warnings, 19586 FiveAM checks
  (19584 pass, 2 opt-in live-provider skips, 0 failures), 7 Emacs ERT tests,
  coverage gate (66.8%), and reproducible release checks.

## Unreleased — Model-aware context budgets and higher turn defaults

### Changed

- Context budgets now follow the selected model capability's `:context-window`
  when a profile leaves `:context-window` unset. Explicit profile values are
  honored up to the model capability and capped with a diagnostic budget source
  when they exceed it. The schema fallback default increased from 8192 to 32768
  tokens, and `runtime-model-report` / CLI `model` output now report whether the
  window came from the profile, model capability, default, or a capped explicit
  value.
- Raised the primary agent and profile `:max-turns` default from 8 to 24 (TUI
  composition 32; headless/serve 24), and the equity-research profile template
  now uses 30 turns.

### Verification

- New runtime tests cover automatic model capability budgets, explicit profile
  budgets, explicit windows exceeding model capability, unknown-model fallback,
  budget-report fields, and agent token-meter selection. Existing schema, agent,
  and CLI report tests were updated for the new defaults.
- `./scripts/check.sh` passes with zero compiler warnings, 19540 FiveAM checks
  (19538 pass, 2 opt-in live-provider skips, 0 failures), 7 Emacs ERT tests,
  coverage gate (66.7%), and reproducible release checks.

## Unreleased — Current date/time prompt context

### Added

- Added the `:time-context` runtime/profile configuration (schema defaults through
  the shared configuration registry) with `:enabled` (default `t`),
  `:timezones` (default `(:utc :us-eastern)`; supports `:utc`, `:us-eastern`,
  and `:local`), and `:market-session-p` (default `t`).
- Added a dynamic, non-cacheable `:TIME-CONTEXT` prompt section installed into
  the runtime prompt registry. It renders current UTC time, DST-aware US Eastern
  time (`EST`/`EDT` with `UTC-05:00`/`UTC-04:00`), optional local time, and the
  US equity weekday/session phase (`pre-market`, `regular session`,
  `after-hours`, or `closed`; exchange holidays are not evaluated), plus
  guidance to verify source timestamps before calling data "latest".
- Integrated the section into runtime assembly, effective config/schema, profile
  normalization/merge (deep-merge), permission-override copies, and the
  equity-research profile template; setting `:time-context (:enabled nil)` omits
  the section.

### Verification

- New runtime tests cover winter/summer DST formatting, weekend/session phases,
  runtime-create-agent system prompt injection, defaults, disabled behavior,
  local/UTC/US-Eastern selection, and invalid timezone/key rejection; schema
  and architecture tests cover the new domain and runtime source file.

## Unreleased — Equity research profile and skill

### Added

- Added `examples/profiles/equity-research.sexp.example`: one copyable profile
  that combines a tool-capable DeepSeek provider, Tavily `web_search`/`web_fetch`,
  and a read-only market-data MCP server for US-listed equity research. It sets
  `:allow-network-p t`, `:approval-policy :never`, a 30-turn budget, a 65536
  token context window, disabled write/shell/browser tools, and an MCP server
  configuration with restricted `:allow-tools`, write/trade/order `:deny-tools`,
  `:auto-approve-read-only-p t`, and `:require-approval-for-writes-p t`.
- Added the bundled `equity-research` skill under `examples/skills/` with a
  fixed research workflow, dated source-citation requirements, separation of
  facts/inferences/risks, read-only and untrusted-input rules, and
  research-only/not-investment-advice boundaries.
- Documented the copy-and-run workflow in `README.md`, `examples/README.md`,
  `docs/user-guide.md`, and related architecture/configuration/acceptance notes.

### Verification

- New offline acceptance tests validate the profile template, runtime
  configuration conversion (MCP/web/context/network/approval/disabled tools),
  provider capability metadata, skill loading, instructions, and XDG user-skill
  discovery. Compliance checks verify the new example assets; full
  `./scripts/check.sh` remains the release gate.

## Unreleased — Persistent CLI chat continuation (ADR-0154)

### Added

- Added `--continue` to CLI `run` and `chat` to resume the most recently active
  durable session; explicit `--session`/`--session-id` resume remains
  unchanged, and conflicting flag combinations are rejected as usage errors.
- Added backend-derived `:updated-at` activity timestamps to session summaries
  so continuation selects the latest durable session deterministically across
  file and memory backends.
- Added CLI multi-turn tests verifying prior user/assistant context is restored
  across processes and backends, including `chat` within one invocation followed
  by `chat --continue` and `run --continue` in a fresh runtime.

### Verification

- Targeted CLI tests, architecture/compliance checks, and the full
  `./scripts/check.sh` quality gate validate persistent multi-turn context and
  unchanged package/export boundaries.

## Unreleased — Execution-core system rename (ADR-0153)

### Changed

- Renamed the ASDF system `ailh-execution` to `ailh-execution-core` and its
  definition file to `ailh-execution-core.asd`. The package name, source
  directory `src/execution/core/`, exports, package dependencies, and runtime
  behavior are unchanged.
- Updated dependent ASDF systems, loader/compile/coverage scripts,
  architecture and package-graph tests, and active documentation to the new
  system name; removed the obsolete execution-core system-boundary exception.
- Historical release notes and ADRs retain the previous system name where they
  record earlier decisions.

### Verification

- Architecture, system-boundary, package-graph, conformance, and full
  `./scripts/check.sh` quality gates validate the renamed system and dependency
  closure.

## Unreleased — Layout follow-up cleanup (ADR-0151/ADR-0152 follow-up)

### Changed

- Simplified `ailh-execution.asd` to point directly at `src/execution/core`
  with direct `:components`, removing the redundant `core` module wrapper.
- Moved the agent-lifecycle test module from `t/agent-lifecycle/` to
  `t/agent/lifecycle/` and nested it under the agent test module in
  `ailh-tests.asd`; updated the compliance module mapping accordingly.
- Completed active architecture/developer documentation for the agent-family
  `lifecycle` system and the execution-core path layout.

### Verification

- Architecture, compliance, documentation, and full `./scripts/check.sh`
  quality gates validate the test-module and ASDF path cleanup.

## Unreleased — Execution-core source layout (ADR-0152)

### Changed

- Moved the execution protocol core source directory from
  `src/execution/execution-core/` to `src/execution/core/` so the execution
  family uses the consistent `core/` and `adapters/` role layout. The ASDF
  system name `ailh-execution`, package name `ailh-execution-core`, public
  symbols, package dependencies, and test modules are unchanged.
- Updated source-path references in architecture tests and active architecture,
  developer-guide, contract-inventory, baseline, roadmap, and changelog
  documentation.

### Verification

- `system-vs-package-dependency-boundaries`, architecture source-path tests,
  and the full `./scripts/check.sh` quality gate validate the relocated system.

## Unreleased — Agent-lifecycle source layout (ADR-0151)

### Changed

- Moved the `ailh-agent-lifecycle` source directory from `src/agent-lifecycle/`
  to `src/agent/lifecycle/` so all independent agent-family systems are grouped
  under `src/agent/`. The ASDF system name, package name, public symbols, test
  module, and `ailh-agent-lifecycle -> ailh-agent` dependency are unchanged.
- Updated source-path references in architecture tests and active architecture,
  developer-guide, contract-inventory, baseline, and changelog documentation.

### Verification

- `system-vs-package-dependency-boundaries`, architecture source-path tests,
  and the full `./scripts/check.sh` quality gate validate the relocated system.

## Unreleased — Provider model listing CLI (ADR-0150)

### Added

- Added `ailh-llm:provider-list-models`, returning configured capability
  catalogs by default and optionally querying HTTP provider `/models` endpoints
  (OpenAI-compatible and DeepSeek, with DeepSeek `/anthropic` base handling and
  Bearer authentication). Remote results validate/deduplicate model IDs, bound
  responses to 512 models/256-character IDs, merge local capability metadata,
  and map HTTP/transport failures through provider errors without exposing
  credentials.
- Added CLI `models [PROVIDER-ID] [--refresh|--offline] [--json]` to list
  provider-supported models, auto-refreshing when a credential is available,
  falling back to the catalog with a remote error diagnostic on automatic
  failure, requiring remote success with `--refresh`, and forcing catalog-only
  output with `--offline`.

### Changed

- `runtime-model-report` accepts `:refresh-models` and includes provider
  `:models`, `:model-list-source`, `:model-list-remote-p`, and
  `:model-list-count`; the services diagnostics facade forwards
  `:refresh-models`. CLI parser adds `--refresh` and `--offline`.
- Updated README, user guide, architecture, ADR-0150, changelog, and tests for
  provider model discovery.

### Verification

- LLM provider/ecosystem tests cover catalog and mock-transport remote model
  listing, URL/auth construction, metadata merge, malformed/large/error
  responses, and provider error mapping.
- CLI tests cover catalog output, local mock-server remote `/models` queries,
  automatic fallback, `--refresh`, `--offline`, and `--json` output.

## Unreleased — State/cache user-directory defaults (ADR-0149)

### Changed

- Runtime defaults now use the resolved user state/cache directories:
  profile/CLI sessions use state `sessions/`, subagent sessions use state
  `subagent-sessions/`, the attachment store uses state `attachments/`, and the
  artifact/content store uses cache `artifacts/`. Missing user home directories
  fall back to the existing memory storage.
- Supplying explicit `nil` for `:session-directory`,
  `:subagent-session-directory`, `:attachment-directory`, or
  `:context :artifact-directory` selects memory-only storage for that
  component; explicit paths still take precedence.
- Test, acceptance, coverage, and benchmark scripts now isolate XDG
  config/data/state directories and the application cache directory so default
  persistence stays off the host user directories.
- Updated README, configuration, user guide, architecture, developer guide,
  examples, ADR-0149, and tests for the state/cache defaults.

### Verification

- Platform, management, runtime, and CLI tests cover XDG/legacy state/cache
  defaults, explicit memory overrides, and file-backed store/session creation.

## Unreleased — XDG and legacy user-directory compatibility (ADR-0148)

### Added

- Added `ailh-platform` per-user application-directory helpers
  (`user-config-directory`, `user-data-directory`, `user-state-directory`,
  `user-cache-directory`, `user-config-directories`, `user-data-directories`)
  and `ailh-management` discovery helpers (`default-profile-paths`,
  `default-plugin-directories`).

### Changed

- Default user paths support both XDG locations and the legacy default
  `$HOME/.ailisp-harness/` directory. Resolution prefers a valid absolute
  `XDG_*_HOME` value, then an existing `$HOME/.ailisp-harness/` directory, then
  the XDG fallback. Runtime skills/workflows, plugin discovery, and opt-in
  profile discovery scan existing XDG and legacy locations together, with the
  preferred location first; explicit CLI/profile paths still take precedence.
- Updated README, configuration, user guide, architecture, developer guide,
  ADR-0148, examples, and templates for the dual-location behavior.

### Verification

- Targeted platform, management, runtime, and CLI tests cover legacy-only,
  XDG-only, explicit-XDG-over-legacy, and coexistence resolution.

## 0.3.1 — Product prefix naming unification (ADR-0147)

### Changed

- Bumped the product version to `0.3.1`.
- Renamed all environment variables from the old prefix to the `AILISP_HARNESS_`
  prefix, including `AILISP_HARNESS_DISCOVER_PROFILE`,
  `AILISP_HARNESS_CONTROL_TOKEN`, `AILISP_HARNESS_GIT_COMMIT`,
  `AILISP_HARNESS_BUILD_OUTPUT`, `AILISP_HARNESS_COVERAGE_MIN`,
  `AILISP_HARNESS_LIVE_*`, and `AILISP_HARNESS_MARKET_MCP_*`.
- Renamed observability attributes and metrics from the old underscore prefix
  to `ailisp_harness.*` and `ailisp_harness_*`, including model-gateway
  component labels, provenance/cost attributes, session/token metrics, OTLP
  event attributes, tests, and RFC-0011 examples.
- Updated remaining `lisp-harness` examples in RFC-0000 to `ailisp-harness`
  and updated README, guides, examples, scripts, source, and tests to the
  unified naming. Historical decision/release notes describing earlier renames
  and architecture guards asserting legacy system/package absence retain their
  prior names per ADR-0097.

### Verification

- `./scripts/check.sh` passes with zero compiler warnings, 19269 FiveAM checks
  (19267 pass, 2 opt-in live-provider skips, 0 failures), Emacs 7/7, CLI smoke,
  documentation consistency, benchmark, coverage 66.8% (minimum 40%), and
  reproducible release checks. Acceptance, CLI, LLM, observability,
  conformance, and management suites exercise the renamed environment
  variables and telemetry keys.

## 0.3.0 — Product version and commit metadata (ADR-0146)

### Added

- Added build-time Git commit metadata (`+ailisp-harness-commit+`,
  `:git-describe` in `BUILD-MANIFEST.sexp`, and `"commit"` in SDK
  `serverInfo` and ACP `agentInfo`), injected through
  `AILISP_HARNESS_GIT_COMMIT` from `git describe --tags --always --dirty`.
- `scripts/build-executable.sh` and `scripts/ailisp-harness` include the commit
  ID in the standalone executable and source-run CLI; extracted release
  archives fall back to `BUILD-MANIFEST.sexp` when no `.git` metadata exists.

### Changed

- Bumped the product version to `0.3.0`.
- Replaced development milestone release metadata (`M35`) with the Git commit
  ID in CLI version output, `ailisp-harness-version-string`, runtime
  diagnostics, SDK/ACP initialize metadata, and release manifests. `version`
  now prints `ailisp-harness 0.3.0 (commit <id>)`.
- Removed `+ailisp-harness-release+`, `+cli-release+`, runtime `:release`,
  SDK `serverInfo.release`, and manifest `:release`; updated
  `scripts/check-release.sh` to verify commit metadata and reject milestone
  release output (ADR-0146).

### Verification

- Targeted kernel, introspection, CLI, SDK/ACP protocol, hardening, and
  compliance tests cover version/commit metadata and the absence of milestone
  release output.
- `./scripts/check.sh` passes with zero compiler warnings, 19269 FiveAM checks
  (19267 pass, 2 opt-in live-provider skips, 0 failures), Emacs 7/7, CLI smoke,
  documentation consistency, benchmark, coverage 66.8% (minimum 40%), and
  reproducible release checks. `./scripts/ailisp-harness version`, the built
  standalone executable, and an extracted source archive all report the
  `0.3.0` version and Git commit ID, and release checks reject milestone output.

## 0.3.0 — Opt-in XDG default profile discovery (ADR-0145)

### Added

- Added `ailh-management:default-profile-path`, returning
  `$XDG_CONFIG_HOME/ailisp-harness/profile.sexp` (fallback
  `~/.config/ailisp-harness/profile.sexp`).
- Added opt-in default profile discovery in `resolve-service-profile`:
  `--discover-profile` or `AILISP_HARNESS_DISCOVER_PROFILE=1` loads the XDG
  default profile when `--profile` is omitted and the file exists. Explicit
  `--profile` always wins; a missing file preserves the unchanged no-profile
  path; an invalid discovered profile fails closed with exit code 4.
- Added the generic secret-free profile template
  `examples/profiles/profile.sexp.example` with placeholders, provider
  examples, and opt-in discovery instructions.
- Added management and CLI tests for the XDG profile path, discovery flag and
  environment opt-in, explicit-profile precedence, missing/invalid targets,
  and unchanged no-profile behavior, plus validation of the generic template.

### Changed

- Documented default profile discovery, precedence, and fallback behavior in
  README, configuration, user guide, architecture, developer guide, and
  ADR-0145.

### Verification

- Targeted management and CLI discovery tests pass (2 + 25 checks), and the
  generic profile template validation/compliance checks pass (11 + 1 checks).
  `./scripts/check.sh` passes with zero compiler warnings, 19257 FiveAM checks
  (19255 pass, 2 opt-in live-provider skips, 0 failures), Emacs 7/7, CLI smoke,
  documentation consistency, benchmark, coverage 66.8% (minimum 40%), and
  reproducible release checks.

## 0.3.0 — XDG Base Directory compliance (ADR-0144)

### Added

- `ailh-platform` now owns XDG Base Directory resolution
  (`src/kernel/platform/xdg.lisp`): `xdg-config-home`, `xdg-data-home`,
  `xdg-state-home`, `xdg-cache-home`, `xdg-runtime-directory`, and
  application-directory helpers (`xdg-config-directory`,
  `xdg-data-directory`, `xdg-state-directory`, `xdg-cache-directory`). Values
  are read through the injectable runtime environment; only non-empty absolute
  `XDG_*` paths are accepted, with specification fallbacks under `$HOME` (and
  no fallback for `XDG_RUNTIME_DIR`).
- Default user directories now map to XDG locations:
  `$XDG_CONFIG_HOME/ailisp-harness/skills/` and
  `$XDG_CONFIG_HOME/ailisp-harness/workflows/` for runtime user skills and
  workflows, and `$XDG_DATA_HOME/ailisp-harness/plugins/` for the local plugin
  store (`ailh-management` now depends directly on `ailh-platform`).
- Tests for XDG environment precedence, fallback defaults, invalid
  empty/relative values, runtime directory semantics, invalid application
  names, default plugin directory resolution, runtime skill/workflow discovery,
  and a compliance guard confining direct `user-homedir-pathname` use to the
  platform resolver.
- Documentation of XDG locations and migration from the removed
  `~/.ailisp-harness/` defaults in README, configuration, user guide,
  architecture, developer guide, and ADR-0144.

### Changed

- Explicit CLI/profile paths (`--profile`, `--session-dir`, `--plugin-dir`,
  `:plugin-directory`, `:skill-directories`, `:workflow-directories`,
  `:session-directory`, `:attachment-directory`, `:artifact-directory`,
  `:subagent-session-directory`) remain higher priority than XDG defaults.
  Workspace-scoped `.ailisp-harness/worktrees` and `.ailisp-harness-run-code-*`
  paths and the memory default for unconfigured file stores are unchanged.

### Verification

- Targeted platform, management, runtime, and compliance XDG tests pass
  (29 + 2 + 4 + 1 checks). `./scripts/check.sh` passes with zero compiler
  warnings, 19218 FiveAM checks (19216 pass, 2 opt-in live-provider skips, 0
  failures), Emacs 7/7, CLI smoke, documentation consistency, benchmark,
  coverage 66.8% (minimum 40%), and reproducible release checks.

## 0.3.0 — Test organization and CI reports (RFC-0000 Phase 5)

### Added

- Module-organized test directories under `t/` plus shared `t/support/`
  helpers, with `ailh-tests.asd` updated to load support and module components
  in dependency order.
- Deterministic `:ailh-property` (JSON/session round-trip and version
  comparison invariants), `:ailh-portability` (runtime/socket adapter binding,
  feature flags, UTF-8, Unicode JSON/session serialization), and `:ailh-stress`
  (large JSON/session workloads and concurrent workers/locks/atomics/scheduler;
  scale with `AILH_STRESS_SCALE`) suites under `:ailh`.
- Test reports `build/reports/fiveam-junit.xml` and
  `build/reports/fiveam-summary.txt` written by `run-tests`, plus
  `coverage/summary.txt` written by `scripts/check-coverage.sh`.
- GitHub Actions `test-reports` and `coverage-report` artifact uploads (always
  run even when the quality gate fails), plus compliance tests enforcing the
  module test layout and CI report configuration.

### Changed

- Moved 62 test files into module directories and extracted cross-file helpers
  into `t/support/` so tests are independent and order-free; updated mock
  integration server path/root resolution.
- Extended compliance tests for module layout, and expanded the developer guide,
  architecture documentation, and ADR-0100.

### Verification

- `./scripts/check.sh` passes with zero compiler warnings, 10791 FiveAM checks
  (10789 pass, 2 opt-in live-provider skips; property 403, portability 41,
  stress 80 checks), 6 Emacs ERT tests, coverage gate (67.2%; minimum 40%),
  documentation consistency checks, and release manifest/executable smoke
  checks. JUnit XML parsing validates 482 test cases; coverage summary and
  report artifacts are generated as configured.

## 0.3.0 — API, error policy, and module cleanup (RFC-0000 Phase 4)

### Added

- Added `ailh-kernel:with-cleanup-errors-ignored` and
  `ailh-kernel:with-best-effort-value` error-policy macros with explicit
  `:ignore-cleanup-error` and `:use-best-effort-value` restarts.
- Added the `:continue-without-timeout` restart to
  `ailh-platform:call-with-runtime-timeout`.
- Added tests for error-policy macro/restart behavior, the timeout restart,
  zero production `ignore-errors`, the dynamic-special export allowlist,
  explicit test/benchmark imports, orchestration export internalization, and
  source/package size bounds.

### Changed

- Audited `ailh-orchestration` exports against actual use and removed 274
  unused exports (946 to 672); compacted the export list into grouped lines.
- Replaced all 139 production `ignore-errors` forms with explicit error-policy
  macros or `handler-case`; production source now contains zero
  `ignore-errors`.
- Replaced `:use` of project packages in `t/package.lisp` and
  `scripts/benchmark.lisp` with `(:use #:cl)` plus explicit `:import-from`
  declarations.
- Split oversized same-package source files into ASDF-registered companions:
  `config-normalize.lisp`/`config.lisp`, `runtime.lisp`/`runtime-report.lisp`,
  `event.lisp`/`event-governance.lisp`, and
  `gateway.lisp`/`gateway-stream.lisp`/`gateway-api.lisp`.
- Unexported raw `*event-registry*`, `*telemetry-context*`, and
  `*telemetry-collector*` dynamic specials; the reviewed export allowlist is
  `*control-host*`, `*control-plane*`, `*current-platform*`,
  `*runtime-adapter*`, and `*socket-adapter*`.

### Verification

- `./scripts/check.sh` passes with zero compiler warnings, 10220 FiveAM checks
  (10218 pass, 2 opt-in live-provider skips), 6 Emacs ERT tests, coverage gate
  (67.2%; 51273/76318 lines), documentation consistency checks, and release
  manifest/executable smoke checks.

## 0.3.0 — Host adapter consolidation (RFC-0000 Phase 3)

### Added

- Added the CLOS `runtime-adapter` protocol, native SBCL adapter, and
  recording `fake-runtime-adapter` in `ailh-platform`; added the
  `socket-adapter` protocol, native `sb-bsd-sockets` adapter, and fake TCP
  endpoint adapter in `ailh-transport`.
- Added native compatibility tests and mock implementation tests in
  `t/platform-tests.lisp` and `t/transport-tests.lisp`, plus an architecture
  test that confines host extension packages and SBCL feature conditionals to
  the two adapter implementation files.

### Changed

- Centralized `sb-ext`, `sb-sys`, `sb-posix`, `sb-thread`, and `sb-unix` in
  `src/kernel/platform/native-runtime.lisp`; native platform methods,
  JSON/integration utilities, transport process/HTTP handling, tool process and
  terminal boundaries, CLI interrupt handling, and build scripts now call the
  portable `ailh-platform` facade.
- Centralized `sb-bsd-sockets` in
  `src/foundation/transport/native-socket.lisp`; control socket server/client
  now use the portable `ailh-transport` TCP facade.

### Verification

- `./scripts/check.sh` passes with zero compiler warnings, 9866 FiveAM checks
  (9864 pass, 2 opt-in live-provider skips), 6 Emacs ERT tests, coverage gate
  (66.5%), documentation consistency checks, and release manifest/executable
  smoke checks.

## 0.3.0 — Naming unification (RFC-0000 Phase 2)

### Changed

- Removed angle brackets from all CLOS classes and structures, using lowercase
  kebab-case singular nouns; resolved class/function collisions with explicit
  renames such as `make-plugin-info`, `make-kernel-snapshot`, `task-result-of`,
  `find-inbox-record`, `find-side-effect-record`, `default-native-platform`,
  `find-agent-group-member`, `orchestration-session-state-for`, and
  `runtime-capability-registry-of`; renamed colliding classes to
  `agent-inbox-queue`, `agent-hook-set`, `agent-trace-log`,
  `context-controller`, and `runtime-configuration` (keeping the
  `runtime-config` accessor and profile keyword).
- Renamed conversion helpers from `->` to `-to-`, internal status keywords to
  `:in-progress`/`:not-started`, `%`-prefixed defstructs to kebab-case, and
  documented external wire/protocol keyword, generated accessor docstring, and
  `%` prefix exceptions in [naming exceptions](naming-exceptions.md).
- Completed documentation strings for exported hand-written functions, classes,
  conditions, and non-accessor generic functions; added an exported-symbol
  naming compliance test.

### Verification

- `./scripts/check.sh` passes with zero compiler warnings, 9762 FiveAM checks
  (9760 pass, 2 opt-in live-provider skips), 6 Emacs ERT tests, coverage gate
  (66.5%), documentation consistency checks, and release manifest/executable
  smoke checks; the repository compliance suite now has 65 checks.

## 0.3.0 — Repository and release compliance (RFC-0000 Phase 1)

### Added

- Added GNU Affero General Public License v3.0 only (`LICENSE`) and declared
  `:license "AGPL-3.0-only"` in every ASDF system.
- Added `CHANGELOG.md`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, and
  `.editorconfig`.
- Release archives now record Git commit/dirty state, Lisp implementation and
  version, ASDF version, dependency versions, build configuration, and target
  platform in `BUILD-MANIFEST.sexp`; `scripts/check-release.sh` validates the
  required metadata.

### Changed

- Renamed the test directory from `tests/` to RFC-0000's `t/` and updated
  `ailh-tests.asd`, test fixture paths, scripts, and documentation.
- Every production ASDF system now provides a `test-op` that delegates to the
  `ailh-tests` suite; `asdf:test-system` works for `ailh` and capability systems
  when sibling system definitions are loaded.

### Verification

- `./scripts/check.sh` passes with zero compiler warnings, 9761 FiveAM checks
  (9759 pass, 2 opt-in live-provider skips), 6 Emacs ERT tests, coverage gate
  (66.5%), documentation consistency checks, and release manifest/executable
  smoke checks.

## 0.2.0 — Orchestration and workflow core decomposition (M35)

### Highlights

- **Decomposed orchestration core:** explicit modules for hierarchical
  `orchestration-budget` resources/deadlines (`budget.lisp`), versioned
  immutable `agent-descriptor` registry/discovery (`agent-registry.lisp`),
  typed orchestration messages and publish/subscribe `message-router`
  (`message.lisp`), delegation contexts and `handoff-request` state machine/
  projection (`handoff.lisp`), priority/FIFO bounded-concurrency task
  scheduling (`scheduler.lisp`), durable delegation `supervisor` with depth
  limits/cancellation propagation/restore (`supervisor.lisp`), and a
  `orchestration-coordinator` tying tasks, descriptors, handoffs, scheduler,
  supervisor, budgets, and messages together (`coordinator.lisp`).
- **Budgets, delegation, and cancellation:** hierarchical budgets propagate
  usage to ancestors, inherit the strictest deadline, reject over-limit charges
  without mutating usage, and expose snapshots. Delegation/handoff depth limits
  signal `delegation-depth-exceeded`; task cancellation propagates transitively
  through task dependencies and handoffs; coordinator/supervisor cancellation
  cancels tokens, children, tasks, and handoffs; durable supervisor events
  project and restore state.
- **Versioned workflow graphs:** immutable `workflow-activity` DAGs and
  `workflow-version` definitions with content hashes, cycle validation,
  multi-version registry, and pinning support `:agent`, `:handler`, `:timer`,
  `:signal`, and `:approval` activities. Execution supports branch conditions
  and skip propagation, optional bounded parallel waves, retries/retry
  predicates/delays, platform timeouts, output parsers, reverse-order
  compensation on failure/cancellation/denial/budget exhaustion, and durable
  approvals/signals/timers. Runs project from `:workflow-version` extension
  events, resume after waits/failures, and reject definition version/hash
  mismatches on resume.
- **Module/tool decomposition:** durable orchestration projections moved to
  `projection.lisp`; M23 model tool wrappers split into focused
  `product-planning-tools.lisp`, `product-subagent-tools.lisp`,
  `product-workflow-tools.lisp`, `product-job-task-tools.lisp`, and a small
  combined `product-tools.lisp`. Existing sequential `workflow` and M23
  product tool APIs remain compatible.
- **Tests/docs:** new `:ailh-m35` suite (339 checks) and M35
  architecture boundary checks (107 checks); ADR-0088 and roadmap/architecture/
  user-guide/README docs updated with boundaries and limitations.

### Non-CLI identifiers and source documentation naming cleanup

- Standardized source docstrings, Emacs UI copy, protocol `title` fields,
  plugin descriptions, benchmark comments, and test fixtures on the product
  name `AILisp Harness`.
- Renamed remaining non-CLI identifiers from the previous `lisp-harness` form
  to `ailisp-harness`: Emacs package/files/commands/buffer names, config and
  workspace directories (`~/.ailisp-harness`, `~/.config/ailisp-harness`,
  `.ailisp-harness`), session/control/JSON/transcript/OTLP wire tags and
  schemas, HTTP User-Agent, protocol client/server names, telemetry fallback
  session id, runtime helper symbols (`+ailisp-harness-version+`,
  `+ailisp-harness-release+`, `ailisp-harness-version-string`,
  `ailisp-harness-runtime-info`), temporary path prefixes, documentation paths,
  and RFC-0001 filenames/links (ADR-0097).
- Updated source, tests, fixtures, Emacs ERT tests, scripts, and documentation
  together; historical ADR/release notes and legacy-name architecture checks
  retain prior names intentionally.

### CLI named `ailisp-harness`

- Renamed the CLI wrapper script to `scripts/ailisp-harness` and updated CLI
  usage/help, version output, error prefixes, control-socket notice, executable
  smoke paths, docs examples, and tests to `ailisp-harness`.
- Changed the default built executable to `build/ailisp-harness` and release
  archive/manifest names to `ailisp-harness-*`; `scripts/check-release.sh`
  verifies the new wrapper, binary, and version output (ADR-0096).
- Non-CLI identifiers were left unchanged at this step and subsequently
  standardized to `ailisp-harness` (ADR-0097).

### Canonical `ailh` system and package prefix

- Renamed the primary kernel system to `ailh`, the test system to `ailh-tests`,
  and every subsystem to `ailh-<component>` (where `ailh` abbreviates AILisp
  Harness), together with matching root `.asd` files.
- Renamed all Common Lisp packages to `ailh.*` (for example `ailh-kernel`,
  `ailh-event-registry`, `ailh-execution-core`, `ailh-agent-lifecycle`,
  `ailh-llm-providers`, `ailh-plugin-hello`) and renamed helper script
  packages to dot-separated `ailh.*` names. FiveAM suite keywords and context
  keys follow the same prefix.
- Applied a hard switch without ASDF aliases/package nicknames across systems,
  scripts, tests, plugin manifests, and active documentation; the architecture
  naming test now rejects legacy system/package names (ADR-0095).
- Non-system/package identifiers were left unchanged at this step and later
  standardized to `ailisp-harness` by ADR-0097 (Emacs package/commands, config
  directories, session/control tags, JSON/transcript/OTLP schemas, User-Agent,
  protocol names, and runtime helper symbols).

### ASDF system and package naming standardization

- Standardized every subsystem ASDF definition on RFC-aligned hyphenated names
  (`ailh-<component>`) and split each definition into its own
  `ailh-<component>.asd` file; `ailh.asd` remains the primary
  kernel system and loads sibling definitions for single-entry workflows.
- Standardized package names on dot-separated hierarchy:
  `ailh-event-registry`, `ailh-execution-core`,
  `ailh-execution-adapters`, `ailh-agent-lifecycle`, and
  `ailh-llm-providers`; slash system names and hyphenated package
  segments were removed as a hard switch.
- Added an architecture convention test enforcing the naming scheme, and
  synchronized build scripts, tests, plugin manifests, and documentation
  (ADR-0094).

### Module naming alignment

- Renamed the legacy agent-runtime module → `ailh-agent-lifecycle`
  (`src/agent-lifecycle/`, package `ailh-agent-lifecycle`), the legacy
  execution-protocol module → `ailh-execution-core` (`src/execution/execution-core/`,
  package `ailh-execution-core`), and the legacy execution module →
  `ailh-execution-adapters` (`src/tools/execution-adapters/`, package
  `ailh-execution-adapters`) to clarify core/adapters/lifecycle layering.
- Renamed condition bases to `agent-lifecycle-error` /
  `execution-core-error`, internal lifecycle helpers to `agent-lifecycle-*`,
  and the FiveAM suite to `:ailh-execution-adapters-m25`. This is a
  hard switch with no legacy aliases; ASDF systems, packages, tests, scripts,
  and documentation were updated together (ADR-0093).

### RFC-0006 remote/container isolation and unified quota enforcement follow-up

- **Isolation/quota plans:** `isolation.lisp` adds RFC-0006 isolation levels,
  backend capability descriptor fields (`backend-declared-isolation-level`,
  `backend-declared-resource-enforcement`, `backend-enforces-resource-p`,
  `backend-isolation-descriptor`), `execution-isolation-plan`,
  `prepare-execution-isolation`, and `validate-execution-isolation`. The
  execution service splits profile/request limits into backend-enforced and
  service-enforced groups, attaches plans to backend requests/results
  (`execution-request-isolation-plan`), fails closed with
  `execution-isolation-unsupported`/`execution-quota-unsupported` when required
  isolation/backend quota enforcement is unavailable, and keeps local backends
  and ledger feedback compatible.
- **Container backend boundary:** `container.lisp` adds `container-profile`
  with security validation (non-root, read-only root, restricted read-only
  mounts, network/capability/seccomp/digest/registry/runtime allowlists),
  abstract `container-driver` lifecycle, function/unavailable drivers,
  `container-execution-backend` with L3 isolation/native quota reporting,
  request security-field override rejection, active container tracking, and
  guaranteed cleanup; add `make-container-sandbox-execution-profile`.
- **Remote worker backend boundary:** `remote.lisp` adds authenticated
  `remote-worker` identities, `worker-registry` registration/discovery/
  capacity checks, versioned `remote-execution-message` validation with
  auth/replay/deadline checks, canonical payload integrity digests, abstract
  `remote-execution-channel`, and `remote-worker-execution-backend` with
  L5 isolation/native quota reporting, duplicate-id rejection, cancel/
  terminate/status routing, and strict result validation; add
  `make-remote-worker-execution-profile`.
- **Tests/docs:** new `:ailh-m32` tests cover plan/service integration,
  container security/lifecycle/limits, worker registry/protocol validation,
  and remote backend success/error/cancel/capacity paths (M32 suite: 682
  checks); ADR-0092 and architecture/user-guide/core-status/roadmap docs are
  updated.

### RFC-0006 capability delegation and resource accounting follow-up

- **Policy-aware delegation and revocation policies:** capability delegation
  evaluates Security Manager `:capability-delegate`/`:capability-grant`
  policies and attaches the denying decision to `capability-delegation-denied`;
  capabilities carry a revocation policy (`:prevent-new` default,
  `:cancel-active`, `:terminate-active`), support `:session-id`/`:task-id`/
  `:agent-id` convenience constraints with `capability-constraint`, and expose
  revocation listeners (`register-capability-revocation-listener`/
  `unregister-capability-revocation-listener`). `execution-service` listens
  for revocations and cancels/terminates active execution requests through
  backend hooks (`execution-service-active-executions`,
  `execution-service-cancel-capability`), isolating backend errors.
- **Reservations, active tracking, and resource limits:** the execution usage
  ledger adds atomic `execution-reservation` reserve/commit/release capacity
  accounting (`execution-usage-ledger-reserve/commit/release`,
  `execution-usage-ledger-reserved-usage/reservations`) so pending reservations
  count against backend budgets; `execute-with-service` reserves before
  dispatch, commits actual usage (best-effort one execution on error), and
  enforces merged profile/request `:resource-limits` via
  `resource-limit-exceeded` after recording usage. Request limit entries are
  validated keyword/non-negative-real pairs. Function backends report
  wall-clock duration and `execution-result` carries start/completion/duration
  fields; the local process handler reports wall-clock, process count, and
  output bytes.
- **Tests/docs:** M32 suite had 467 checks after this step; ADR-0091 records the design and
  architecture/user-guide/core-status/roadmap docs are updated.

### RFC-0006 execution usage ledger and capability lifecycle follow-up

- **Capability lifecycle:** `src/execution/security/capability.lisp` adds
  `capability` issue/register/find/list/validate/effective/revoke/delegate
  APIs with subject/resource/actions/constraints, expiry, ancestor/cascade
  revocation, constrained delegation, and structured capability conditions.
  Execution requests accept `:capability-token` and the execution service
  validates it before policy evaluation.
- **Execution usage ledger and backend budgets:**
  `src/execution/execution-core/ledger.lisp` adds `execution-usage-ledger` tracking
  backend/principal/agent usage, bounded records, per-backend/default limits,
  remaining/exhausted checks, atomic `execution-budget-exceeded` enforcement,
  and portable data round-trips. `execution-service` records normalized
  result usage and attaches `:execution-backend-id`/`:execution-usage`/
  `:execution-usage-sequence` metadata.
- **Selection/budget feedback integration:** orchestration recognizes execution
  usage metadata and adds cursor-based `coordination-budget-feedback-sync-execution-ledger`,
  `coordination-budget-feedback-record-execution-result`, and
  `coordinator-sync-execution-ledger`; strategy contexts can supply
  `:execution-ledger` for automatic per-agent sync, and root budgets charge
  backend usage. M32 suite: 682 checks; M35 suite: 782 checks.
- **Verification:** `./scripts/check.sh` passes with zero compiler warnings,
  9836 FiveAM checks (9834 pass, 2 opt-in live-provider skips, 0 failures),
  6 Emacs ERT tests, coverage gate (66.9%), and reproducible release checks.

### RFC-0005 advanced selection and persistent collaboration follow-up

- **Security and budget-aware selection:** `selection.lisp` evaluates Security
  Manager `:agent-dispatch` policies with principals/task metadata for
  coordinator and strategy selection, records decisions on plan assignments,
  and signals `agent-selection-denied` with the policy decision/denied ids.
  `coordination-budget-feedback` tracks per-agent limits/usage/load, filters
  exhausted candidates, and feeds strategy planning; root budgets pre-charge
  turns, charge normalized result usage, and propagate `:budget-exceeded`
  statuses. Coordinator exposes `coordinator-record-agent-usage` and feedback
  snapshots in reports.
- **Durable collaboration projection:** `:agent-group` events now carry group
  snapshots, `:blackboard` events carry artifact/version snapshots, and
  `:coordination-run` events record planned/dispatched/finalized phases. Added
  projection/restore APIs (`project-agent-groups`, `restore-agent-group`,
  `project-blackboards`, `restore-blackboard`, `project-coordination-runs`,
  `restore-coordination-run`) across log serialization; non-finalized runs
  restore as `:interrupted`/`:recoverable-p` for crash recovery, and
  `project-orchestration-state` includes groups, blackboards, and runs.
- **Structure/tests:** built-in strategies moved to `coordination-strategies.lisp`
  to keep modules within the M35 size boundary; focused M35 tests cover policy
  denial, feedback selection, budget/token exhaustion, group/blackboard
  persistence, and crash recovery (M35 suite: 760 checks).
- **Verification:** `./scripts/check.sh` passes with zero compiler warnings,
  9142 FiveAM checks (9140 pass, 2 opt-in live-provider skips, 0 failures),
  6 Emacs ERT tests, coverage gate (66.9%), and reproducible release checks.

### Verification (M35)

`./scripts/check.sh` passes with zero compiler warnings, 8647 FiveAM checks
(8645 pass, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests, CLI
smoke, documentation consistency check (15 headings, 11 code blocks, 56
relative links), benchmark/stability, coverage (~66.7%), and reproducible
release smoke checks.

## 0.1.0 — Agent runtime and plugin lifecycle completion (M34)

### Highlights

- **Agent lifecycle:** new `ailh-agent-lifecycle` system (main/platform/IR/
  LLM/agent/session/persistence only) splits immutable/versioned
  `agent-definition` records (normalized data, content hash, snapshot IDs)
  from `agent-instance` and `agent-run` state machines with explicit
  transition tables/history/data round-trips. `agent-registry` supports
  latest-definition lookup and capability/task discovery; `agent-manager`
  combines registry, scheduler, middleware, agent builder, and persistence
  (definition snapshots, state records, run events, checkpoints, recovery).
- **Pause/resume, middleware, and scheduling:** `agent-middleware` runs
  deterministic ordered `(lambda (context next) ...)` chains; `agent-scheduler`
  defines schedule/await/cancel seams with a synchronous reference scheduler.
  The agent loop supports pause checks/checkpoint `:pause`, run-state turn
  limits, `:paused` phase, and `:initial-turn` continuation.
  `pause-agent-run`/`resume-agent-run` rebuild messages/turns from persisted
  checkpoints, and `checkpoint-agent-run`/`recover-managed-agent-run` round-trip
  through M33 persistence and definition snapshots.
- **Plugin manifest compatibility and lifecycle:** descriptors validate manifest
  schema, runtime min/max ranges, dependency version requirements, and versioned
  service contracts, with compatibility and bundle reports gating catalog loads.
  Added explicit `plugin-resolve`, `plugin-install-resources`, `plugin-dispose`,
  `plugin-health`, `plugin-migrate`, and `plugin-upgrade-instance` generics plus
  `kernel-resolve-plugin`, `kernel-install-plugin`, `kernel-dispose-plugin`,
  `kernel-health-check`, and transactional migration-before-replace
  `kernel-upgrade-plugin`; service contracts carry dotted numeric versions.
  Management plugin store serialization/why/doctor and `plugin-store-upgrade`
  expose the extended metadata/operations.
- **Runtime capability provider registration:** `ailh-runtime` adds a
  version-checked capability registry with context-injected providers and
  `runtime-capability-plugin` lifecycle registration/unregistration/health.
  `make-runtime` now resolves prompt registry, content/attachment stores,
  security manager, execution service/runtime, tool registry/executor, model
  gateway, and agent manager through capability providers (defaults registered
  centrally, custom providers/plugins can override), installs the registry and
  agent manager in context, and reports capabilities/agent-manager in effective
  configuration/diagnostics.
- **Tests/docs:** new `:ailh-m34` suite (203 checks) and M34 architecture
  boundary checks (74 checks); ADR-0087 and roadmap/architecture/user-guide/
  README docs updated with boundaries and limitations.

### Verification (M34)

`./scripts/check.sh` passes with zero compiler warnings, 8201 FiveAM checks
(8198 pass, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests, CLI
smoke, documentation consistency check (15 headings, 11 code blocks, 56
relative links), benchmark/stability, coverage (~66.4%), and reproducible
release smoke checks.

## 0.1.0 — Persistence, checkpoints, recovery, and leases (M33)

### Highlights

- **Persistence system:** new `ailh-persistence` system (main/platform/
  agent/session only) defines `persistent-entity`/`persistent-record`,
  `state-repository` generics with optimistic concurrency and transaction
  seams, memory/file state repositories, append-only `event-store` with
  sequence/idempotency dedup/query/replay/chain verification, memory event store,
  and a `session-event-store` adapter writing standard `:persistence-event`
  extension events into existing session logs without changing session formats.
- **Checkpoints and definition snapshots:** memory/file checkpoint stores with
  payload hashes, schema/runtime metadata, definition snapshot references,
  validation/restore/invalidation, and latest-active selection; immutable
  definition-snapshot stores with content hashes, dependency resolution, and
  conflict detection.
- **Delivery, idempotency, reconciliation:** transactional outbox (dedup,
  lease claims, publish/fail/backoff/dead-letter) and inbox
  (`inbox-process-once`), idempotency records (`call-with-idempotency` replay/
  conflict/running/unknown/failure/expiration), and side-effect reconciliation
  with evidence mapping to `:resume`/`:retry`/`:reconcile`/`:manual`.
- **Recovery and leases:** `runtime-lease` with epochs/fencing/expiry,
  `recovery-manager` with conservative policy, incomplete-run/task/workflow/
  approval scanners over sessions/events/state repositories, checkpoint fallback
  and restore, recovery attempt/event recording, and session recovery without
  re-executing uncertain tool side effects. `commit-state-transition` provides
  transactional state/event/outbox updates with rollback; `application-service-recovery`
  exposes startup recovery over the application service's session backend.
- **Tests/docs:** new `:ailh-m33` suite (337 checks) and M33 architecture
  boundary checks; ADR-0086, architecture/roadmap/user-guide/README docs updated,
  and an optional relational/SQLite/PostgreSQL implementation plan added in
  [persistence-backends.md](./persistence-backends.md) without adding a
  mandatory database dependency.

### Verification (M33)

`./scripts/check.sh` passes with zero compiler warnings, 7924 FiveAM checks
(7922 pass, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests, CLI
smoke, documentation consistency check (15 headings, 11 code blocks, 56
relative links), benchmark/stability, coverage (~66.5%), and reproducible
release smoke checks.

## 0.1.0 — Unified execution backends and security manager (M32)

### Highlights

- **Security Manager:** new `ailh-security` system (main + platform
  only) defines `security-principal`, `security-request`,
  `policy-decision` (`:allow`/`:deny`/`:require-approval`/
  `:allow-with-constraints`, reason, matched rules, obligations, approval flag,
  audit level), `security-policy`, and thread-safe `security-manager`.
  `evaluate-policy` combines baseline restrictions with prioritized policies
  using restrictive precedence, merges matched policy ids/obligations,
  `combine-policy-decisions`, `explain-policy-decision`, policy
  registration/removal/lookup, and context injection are available.
- **Execution core and service:** new `ailh-execution-core`
  system (main + platform + security) defines validated execution profiles
  (isolation `:L0`–`:L5`, allowed operations, filesystem/network/process/
  resource/secret/audit policies plus default/trusted/restricted-shell/
  browser-sandbox profiles), execution requests/results, unified backend
  lifecycle/execute/cancel/status/terminate/collect/cleanup/health generics,
  and a `function-execution-backend` adapter. `execute :around` fails closed
  on missing/denied decisions, profile violations, unsupported operations, and
  non-running/unavailable/disposed backends; `execution-service` registers/
  selects/auto-starts backends, evaluates or combines security decisions
  against its manager, reports backend health, closes/disposes backends, and
  installs through the context.
- **Tool pipeline migration:** `ailh-tools` now depends on security and
  execution-core. Executors/execution contexts carry explicit security
  manager/decision/execution-service fields; `security-policy-denied` subclasses
  `tool-permission-denied`; the pipeline evaluates `:tool-call` policy decisions
  before guards/sandbox/approval without changing observer order and routes
  `:require-approval` through the existing approval flow. `authorize-tool-operation`
  covers filesystem/process/web boundaries, enforces process timeout/output
  obligations, and `run-tool-process` executes through the `:local-process`
  function backend/service (with a fresh local service fallback) while
  preserving tool result/error shapes.
- **Execution/runtime migration:** `ailh-execution-adapters` registers
  `:terminal`, `:browser`, `:computer`, `:worktree`, and `:local-process`
  backends on a shared execution service; terminal/browser/computer/worktree
  facades keep their telemetry spans/metrics, evaluate Security Manager
  decisions, route through backends, and unwrap results. Built-in handlers pass
  active execution context through browser/computer/terminal actions and web/
  browser network checks consult the Security Manager; `run_code` continues via
  the prepared sandboxed subprocess path/backend. Runtime creates/accepts both
  manager and service, wires them into advanced execution/tool executor/context,
  exposes `:security` and `:execution-service` health in diagnostics/effective
  configuration, and disposes the service on close.
- **Tests/docs:** new `:ailh-m32` suite (250 checks) and M32
  architecture dependency/migration boundaries cover security policy model/
  precedence/context, execution profiles/requests/results/backend lifecycle/
  fail-closed authorization, service routing/health/close, tool/process/network
  integration, and runtime backend execution. ADR-0085 and architecture/
  roadmap/user-guide/README docs updated; existing guarded-tool/security/
  execution tests remain compatible.

### Verification (M32)

`./scripts/check.sh` passes with zero compiler warnings, 7507 FiveAM checks
(7505 pass, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests, CLI
smoke, documentation consistency check (15 headings, 11 code blocks, 54
relative links), benchmark/stability, coverage (~66.5%), and reproducible
release smoke checks.

## 0.1.0 — Model gateway and observability instrumentation (M31)

### Highlights

- **Telemetry foundation:** new `ailh-telemetry` system provides
  `telemetry-context` correlation (trace/span/parent/correlation/session/
  agent/run/task/runtime/request IDs), child overrides, `telemetry-span`,
  `telemetry-metric`, `telemetry-log`, a bounded thread-safe
  `telemetry-collector` with drop counters/health/flush/shutdown, dynamic
  context/collector binding helpers, and an optional exporter generic protocol.
  It depends only on the main system and platform.
- **Model gateway:** `ailh-llm` now owns model capability metadata,
  provider introspection, routing/fallback policy, `model-request-context`,
  and `model-gateway` with ordered middleware (deadline validation, token
  budgets, telemetry metadata), capability validation, request lifecycle,
  retry/fallback, provider/estimated token accounting, user-configured pricing
  estimates, streaming metrics, and model request/attempt spans and metrics.
  Concrete providers import/re-export the moved symbols and stay thin adapters;
  existing context helpers and routing providers delegate to the gateway.
- **Correlation propagation:** agent runs record run/turn/model-step/tool-step
  spans and metrics; tool execution, MCP/LSP requests, browser/computer/
  terminal/worktree/`run_code` execution record spans and metrics; parallel tool
  workers inherit context/collector; `session-event` gains optional trace/
  span/correlation fields stamped from the active telemetry context and encoded
  only when present (v1 fixture compatible). Runtime assembly installs a model
  gateway and reports its health; MCP sampling routes through it.
- **Optional OTLP bridge:** existing session-log OTLP log/trace/metric APIs are
  unchanged; `otlp-telemetry-exporter` (`src/observability/telemetry-bridge.lisp`)
  implements the generic exporter protocol over the shared HTTP transport for
  collected spans, metrics, and logs without adding a provider/transport
  dependency to observability.
- **Tests/docs:** new `:ailh-m31` suite (272 checks) and M31
  architecture dependency boundaries cover gateway/telemetry/correlation/
  pricing/OTLP behavior; ADR-0084 and architecture/roadmap/user-guide/README docs
  updated. Existing provider/stream/routing/session tests remain compatible.

### Verification (M31)

`./scripts/check.sh` passes with zero compiler warnings, 7208 FiveAM checks
(7206 pass, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests, CLI
smoke, documentation consistency check (15 headings, 11 code blocks, 54
relative links), benchmark/stability, coverage (66.4%), and reproducible release
smoke checks.

## 0.1.0 — Application service layer and control/CLI decomposition (M29)

### Highlights

- **Application service facade:** new `ailh-services` system owns the
  safe `headless-profile` loader, CLI attachment policy, and
  `application-service` with session, agent, approval/question,
  orchestration, management, diagnostics, event, transport, and export
  components. `application-service-*` delegates, `make-application-service`,
  `make-profile-application-service`, `ensure-application-service`, and
  `resolve-service-profile` provide a single boundary for CLI, protocols,
  TUI/Emacs/ACP/SDK, and embedders without exposing runtime/management/
  observability internals. CLI re-exports the moved profile/attachment symbols
  for API compatibility.
- **Control decomposition:** `src/control/host.lisp` now contains the
  `control-host` core model/event/capability layer plus domain service files
  under `src/control/host-*.lisp` for session, approval/question, agent/run,
  orchestration, management, diagnostics, and protocol dispatch. Public control
  symbols and behavior are unchanged.
- **Explicit CLI state:** all process-global `*cli-*` dynamic variables,
  including active-run/JSON flags, were removed. `run-cli` constructs a
  `cli-context` and interactive/one-shot runs use `cli-session`; cancellation
  handlers capture explicit cancel state. CLI is split into context, parser,
  renderer, session/agent/management/transport handler, and dispatcher modules,
  and no longer depends directly on runtime, management, observability,
  providers, or attachments.
- **Protocol and module splits:** control adapters, ACP, and SDK servers accept
  `:service` as well as `:host` while preserving existing `:host` behavior;
  MCP, LSP, orchestration product/workflow, and agent loop files are split along
  domain boundaries with unchanged package APIs.
- **Tests/docs:** new `:ailh-services` suite (16 checks) and M29
  architecture boundary checks (dependency, no-global-state, no-direct-host,
  module-presence, split-size) cover the decomposition; ADR-0083,
  architecture/roadmap/README docs updated. Existing CLI/control/Emacs/ACP/SDK
  behavior remains compatible.

### Verification (M29)

`./scripts/check.sh` passes with zero compiler warnings, 6916 FiveAM checks
(6914 pass, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests, CLI
smoke, documentation consistency check (15 headings, 11 code blocks, 54
relative links), benchmark/stability, coverage (66.4%), and reproducible release
smoke checks.

## 0.1.0 — Event registry, versioning, and platform runtime primitives (M30)

### Highlights

- **Platform primitives:** new dependency-free `ailh-platform` system
  provides injectable clocks/deadlines/sleepers, thread-safe locks, atomics,
  cancellation tokens, workers/schedulers, process signaling, and file sync/
  metadata operations. Native SBCL/POSIX implementations are default; a fake
  platform/clock and manual FIFO scheduler provide deterministic tests. Core
  modules no longer call `sb-thread`, `sb-ext:with-timeout`, `sb-posix`,
  `get-internal-real-time`, `get-universal-time`, or bare `sleep` directly.
- **Event registry:** new `ailh-event-registry` system registers
  descriptor metadata, versions, encoders/decoders, and ordered upcasters for
  all 23 built-in session events. v1 remains implicit in encoded envelopes for
  byte-compatible old logs/fixtures; missing versions decode as v1 and future/
  invalid versions fail closed. New event types need one class definition and
  descriptor registration.
- **Registered consumers:** session serialization, session/agent projections,
  telemetry summary/span/metric mappings, control live-hook mappings, and CLI
  NDJSON envelopes dispatch through registered handlers with priority/fallback
  semantics and dynamic registry overrides.
- **Tests/docs:** new `:ailh-platform` (64 checks) and
  `:ailh-event-registry` (136 checks) suites plus M30 architecture
  boundary checks; ADR-0082 and architecture/roadmap/user-guide/README docs
  updated. No CLI or profile behavior changed.

### Verification (M30)

`./scripts/check.sh` passes with zero compiler warnings, 6844 FiveAM checks
(6842 pass, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests, CLI
smoke, documentation consistency check (15 headings, 11 code blocks, 54
relative links), benchmark/stability, coverage (66.5%), and reproducible
release smoke checks.

## 0.1.0 — Unified configuration schema and validation (M28)

### Highlights

- **Schema registry:** new `ailh-config` system with declarative
  `config-field`/`config-domain`/`config-schema-registry` metadata,
  domain inheritance, defaults, type/range/enum/required/control/secret flags,
  nested child/item domain validation, built-in normalizers, and effective
  value/schema dumps.
- **Unified validation:** profile, runtime, provider, capability/route, web,
  terminal, run-code/worktree, MCP server/authorization, LSP server, and
  attachment configuration now validate through the canonical registry while
  preserving existing condition classes and profile v2 compatibility. Duplicate
  key lists and basic validators were removed from CLI, management, runtime,
  web, execution, provider, integration, and attachment config modules.
- **Schema inspection/docs:** `profile-config-schema` and
  `runtime-config-schema` (and thus `ailisp-harness --dump-config-schema`) derive
  from the registry and include schema version/domain coverage. Precedence for
  schema defaults, shipped compositions, `:extends`, profiles, patches,
  bundles, environment-backed secret references, and credential resolution is
  documented in `docs/configuration.md`; ADR-0081 and architecture/roadmap/docs
  updated.
- **Tests:** new `:ailh-configuration` suite (94 checks) plus config
  architecture dependency coverage; existing suites remain green.

### Verification (M28)

`./scripts/check.sh` passes with zero compiler warnings, 6634 FiveAM checks
(6632 pass, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests, CLI
smoke, documentation consistency check (15 headings, 11 code blocks, 53
relative links), benchmark/stability, coverage (66.6%), and reproducible
release smoke checks.

## 0.1.0 — Architecture modernization foundation (M26–M27)

### Highlights

- **M26 shared model/tool IR:** introduced `ailh-ir` and moved
  tool-call/tool-parameter/tool-definition classes, constructors, and base
  validation conditions out of `ailh-tools`. `llm` and `providers` now
  depend on `ir` instead of `tools`, with tools re-exporting the shared API for
  compatibility.
- **M27 shared JSON and transport:** introduced `ailh-json` (canonical
  JSON parser/encoder, key/value conversion, schema validation) and
  `ailh-transport` (shared JSON-RPC codec/client, line and
  Content-Length framing, bounded cancellable process runner with process-tree
  cleanup, and shared curl HTTP transport). Providers, protocols, integrations,
  builtins, CLI, and observability now consume the shared primitives while
  retaining compatibility symbols and protocol-specific error mapping.
- **Tests/docs:** new `:ailh-json` (30 checks) and
  `:ailh-transport` (27 checks) suites plus architecture dependency
  coverage; `docs/architecture.md`, ADR-0079/ADR-0080, and `docs/roadmap.md`
  updated. No user-facing CLI or profile behavior changed.

### Verification (M26–M27)

`./scripts/check.sh` passes with zero compiler warnings, 6522 FiveAM checks
(6520 pass, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests, CLI
smoke, documentation consistency check (15 headings, 11 code blocks, 52
relative links), benchmark/stability, coverage (66.5%), and reproducible
release smoke checks.

## 0.1.0 — README consistency check

### Highlights

- **Documentation consistency script:** new `scripts/check-docs.sh` wrapper and
  `scripts/docs-consistency-check.lisp` SBCL helper validate `README.md`
  fenced code blocks and relative links. Exit codes are 0 (success), 1
  (invalid content/broken link), and 2 (usage error); optional `PROJECT_ROOT`
  supports isolated testing, and `--help` prints usage.
- **Quality gate integration:** `scripts/check.sh` now runs
  `./scripts/check-docs.sh`; `README.md` and `docs/user-guide.md` document the
  command, and `AGENTS.md` requires running it after README changes.
- **Tests/docs:** new deterministic FiveAM suite `:ailh-docs` covers repository
  pass, usage/error handling, minimal README validation, unclosed code block
  detection, and broken relative link detection. Architecture and user guide
  updated.

### Verification (documentation consistency check)

`./scripts/check.sh` passes with zero compiler warnings, 6435 FiveAM checks
(6433 pass, 2 opt-in live-provider skips, 0 failures; new
`:ailh-docs` adds 23 checks), 6 Emacs ERT tests, CLI smoke,
documentation consistency check (15 headings, 11 code blocks, 52 relative
links), benchmark/stability, coverage (66.7%), and reproducible release smoke
checks. The script verifies closed fenced code blocks and valid relative
links.

## 0.1.0 — Optional market-data MCP health check and wrapper example

### Highlights

- **Market-data MCP profile and wrapper example:** new
  `examples/profiles/market-mcp.sexp.example` (no LLM provider required, read-only
  allow/deny tool restrictions) and
  `examples/market-data-mcp/market-data-mcp-wrapper.sh.example` demonstrating
  local environment/macOS Keychain credential loading around a user-installed
  MCP server via `AILISP_HARNESS_MARKET_MCP_COMMAND`. No API keys are embedded; the
  profile never contains secrets.
- **Health/diagnostics command:** new `scripts/check-market-mcp.sh` and helper
  `scripts/market-mcp-health.lisp` start only the profile's `:MCP-SERVERS`
  through the existing runtime assembly, require no provider API key, and report
  per-server `MCP_STATUS`/`MCP_READY`/`MCP_DISCOVERED_TOOLS`/
  `MCP_FILTERED_TOOLS`/`MCP_TOOLS`/`MCP_TOOL_COUNT`/`MCP_LAST_ERROR`. Exit codes
  distinguish healthy (0), unhealthy/config failure (1), and usage error (2).
- **Optional guarded tool probe:** `--call-tool NAME` (remote name plus
  `--server`, or full `MCP__...` id) with `--arguments JSON` invokes exactly one
  tool through the existing permission/approval/sandbox/audit/output-bounds
  pipeline; no tool is called without the flag. Read-only probes use
  `:AUTO-APPROVE-READ-ONLY-P T`; writes fail closed under
  `:APPROVAL-POLICY :NEVER`. Results are reported as a one-line truncated
  preview. Environment defaults `AILISP_HARNESS_MARKET_MCP_PROFILE`/`_SERVER`/
  `_TOOL`/`_TOOL_ARGUMENTS` are supported.
- **Live workflow integration:** the live acceptance templates and
  `scripts/check-live-acceptance.sh --help` now point users to
  `./scripts/check-market-mcp.sh --profile ...` to validate the market-data MCP
  before spending tokens on a live provider call.
- **Tests/docs:** new deterministic FiveAM suite `:ailh-market-mcp`
  (88 checks) covers usage/validation, ready server filtering, guarded read-only
  and disallowed/invalid tool calls, degraded server diagnostics, environment
  defaults, and example profile/wrapper syntax and execution. Docs updated in
  `docs/acceptance.md`, user guide, README, architecture, observability,
  roadmap, and limitations.

### Verification (market-data MCP health check)

`./scripts/check.sh` passes with zero compiler warnings, 6412 FiveAM checks
(6410 pass, 2 opt-in live-provider skips, 0 failures; new
`:ailh-market-mcp` adds 88 checks), 6 Emacs ERT tests, CLI smoke,
benchmark/stability, coverage, and reproducible release smoke checks. No
external market-data network call is made by the automated suite.

## 0.1.0 — Optional live acceptance template with user-priced cost estimate (real provider + market-data MCP)

### Highlights

- **Live acceptance templates:** new `examples/profiles/live-acceptance-deepseek.sexp.example`
  and `examples/profiles/live-acceptance-openai.sexp.example` safe profiles with
  environment-based credentials (`DEEPSEEK_API_KEY`/`OPENAI_API_KEY`), explicit
  `:default-max-tokens 512`/`:max-turns 4` cost caps, and a user-editable stdio
  market-data `:mcp-servers` entry restricted to read-only tools. Templates
  contain no secrets and instruct users to use a credential-managing wrapper
  for MCP secrets rather than writing keys into profiles.
- **Opt-in orchestrator (`scripts/check-live-acceptance.sh`):** not part of
  `scripts/check.sh`; requires `AILISP_HARNESS_LIVE_E2E=1`,
  `AILISP_HARNESS_LIVE_PROVIDER=deepseek|openai`, matching API key env, and an
  edited profile. Missing gates print clear `SKIP:` messages and exit 0.
  Preflight runs before any network call and fails loudly on missing
  profile/placeholders, provider-kind mismatch, unresolvable credentials,
  missing session directory, or missing MCP when required.
- **Cost/token warning and caps:** before any live call the script prints a
  prominent `WARNING: LIVE ACCEPTANCE — POSSIBLE API CHARGES` block with
  provider/model, credential env name (never value), MCP ids/count, turn cap,
  output cap, session dir, and scope. `--dry-run` validates and prints the
  warning without network. Optional `AILISP_HARNESS_LIVE_MODEL`,
  `AILISP_HARNESS_LIVE_PROMPT`, `AILISP_HARNESS_LIVE_MAX_TURNS`,
  `AILISP_HARNESS_LIVE_REQUIRE_MCP`/`--skip-mcp-check`, and
  `AILISP_HARNESS_LIVE_OUTPUT_DIR` (NDJSON + Markdown artifacts) are supported.
- **Optional token cost estimate (user-configured prices):** new
  `--price-input-per-million`, `--price-output-per-million`, and
  `--price-currency` flags (or
  `AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION`/`...OUTPUT...`/`...CURRENCY`
  environment variables, default `USD`). Both prices must be supplied together
  as non-negative decimals; invalid or partial values fail preflight before any
  network call. The warning and dry-run output show the configured
  `Token pricing:` line. Post-run verification reports session-wide prompt/
  completion/total tokens and response usage counts, then either computes
  `ESTIMATED_INPUT_COST`/`ESTIMATED_OUTPUT_COST`/`ESTIMATED_COST` with
  `COST_ESTIMATE_NOTE=user-configured prices; not a provider invoice` (plus a
  warning when any successful response lacked usage) or prints
  `ESTIMATED_COST=unavailable`. This is a local estimate from user-entered
  prices and session token usage, not billing-API data or a provider invoice.
- **Verification helper (`scripts/live-acceptance-verify.lisp`):** preflight
  safely validates profile/runtime/provider/MCP config and optional prices
  without network and without printing secrets; post-run verification checks
  NDJSON schema/`run.finished`/final message/session token usage and durable
  session events, requiring a successful `MCP__*` tool result when MCP checking
  is enabled (default), then prints `VERIFY_OK=1` and
  `LIVE_ACCEPTANCE_PASSED=1`.
- **Tests/docs:** new deterministic FiveAM suite `:ailh-live-acceptance`
  (95 checks) covers skip gates/help cost notice, both template preflights and
  dry-run warnings, provider mismatch, price validation and estimation,
  unavailable-without-prices behavior, no-MCP require/skip behavior, and full
  script orchestration against a local mock HTTP provider + mock MCP server.
  Docs updated in `docs/acceptance.md`, user guide, README, architecture,
  observability guide, roadmap, and limitations.

### Verification (live acceptance template)

`./scripts/check.sh` passes with zero compiler warnings, 6324 FiveAM checks
(6322 pass, 2 opt-in live-provider skips, 0 failures; new
`:ailh-live-acceptance` adds 95 checks), 6 Emacs ERT tests, CLI smoke,
benchmark/stability, coverage, and reproducible release smoke checks. No
external provider or market-data network call is made by the automated suite.

## 0.1.0 — First productization wrap-up: E2E acceptance, performance/stability baseline, user docs

### Highlights

- **End-to-end product acceptance:** new FiveAM suite
  `:ailh-acceptance` (`t/product-acceptance-tests.lisp`, 66 checks)
  and focused `./scripts/check-acceptance.sh`. Scenarios exercise the actual
  `scripts/ailisp-harness` subprocess with a local HTTP OpenAI-compatible
  provider over `curl` and SSE streaming, built-in `write`/`read` tools,
  versioned NDJSON events, durable session list/export/projection/replay/resume
  in a fresh runtime, `context`/`model`/`diagnostics report`, interactive
  approval with guarded `bash`, profile-driven MCP stdio tool loop, and OTLP
  HTTP traces/metrics export. No external API or market-data network call is
  required.
- **Performance/stability baseline:** `scripts/benchmark.lisp` extended with
  max(10, ITERATIONS) cycles of agent loop (real built-in tool execution via a
  deterministic in-process provider), runtime assembly with double-close
  idempotence and constant registered tool count, file-backed session
  persistence/reopen invariants, and deterministic OTLP trace/metric payload
  generation; existing synthetic projection/search/fixture digest gate
  preserved. Timings are informational; gates assert digests and structural
  invariants only.
- **User documentation:** new [docs/acceptance.md](acceptance.md) (scenario
  matrix, manual acceptance checklist including US-equity quant workflow,
  MCP/LSP, approvals, sessions, remote control, OTLP and limitations) and
  [docs/performance.md](performance.md) (workload definitions, invariants,
  recorded baseline, limits). README, user guide, observability guide,
  architecture limitations, and roadmap updated with current commands, links,
  and productization status.

### Verification (productization wrap-up)

`./scripts/check.sh` passes with zero compiler warnings, 6229 FiveAM checks
(6227 pass, 2 opt-in live-provider skips, 0 failures; new
`:ailh-acceptance` adds 66 checks), 6 Emacs ERT tests, CLI smoke checks,
extended benchmark/stability gate, coverage gate, and reproducible
release/executable smoke checks.

## 0.1.0 — M25.5: Provider/session ecosystem extensions

### Highlights

- **Provider capability catalog:** additional model capability flags
  (`supports-streaming-v2-p`, `supports-system-prompt-p`,
  `supports-temperature-p`, `supports-max-tokens-p`, `supports-tool-choice-p`,
  `supports-parallel-tool-calls-p`), feature queries/plists, and
  `provider-capability-catalog` (adapter/model features, default model, models,
  credential availability, safe summary); runtime model reports and CLI `model`
  output include the richer catalog, and config normalization accepts the new
  flags.
- **Model fallback/routing (`src/llm/providers/routing.lisp`):**
  `model-route-target`/`routing-provider` with ordered targets, optional
  model overrides, feature requirements (`:requires` checked against advisory
  model capabilities), configurable `:fallback-on` failure kinds, request/model
  rewriting, stream and stream-v2 setup fallback, attempt records, redacted
  fallback diagnostics, and fail-closed nested/ineligible route handling.
  Profiles add `:model-routes` installed after providers; route provider default
  models derive from the first effective target; CLI/runtime diagnostics expose
  safe route summaries.
- **Single-user remote control client (`src/control/client.lisp`):**
  stream/socket `control-client`, `control-client-request`/`call` with
  response validation/correlation, typed `control-remote-error` (code/details/
  response) and transport errors, ping/capabilities/snapshot/follow helpers with
  cursor tracking, loopback-only socket connect with timeout, CLI `serve socket [--port N]`, and CLI `remote` (`ping|capabilities|snapshot|follow|approvals|questions|request METHOD [--params-file FILE]`) mapping remote codes to exit
  codes. Single-user loopback/tunneled design, not multi-user/TLS deployment.
- **OTLP traces/metrics (`src/observability/telemetry.lisp`):**
  deterministic `otlp-trace-payload` turn/step spans with trace/span IDs,
  parent relationships, status, token attributes, and timestamp-function
  fallback; `otlp-metrics-payload` cumulative session counters/token sums;
  `session-telemetry-summary`; `otlp-export-traces`/`otlp-export-metrics` and
  session-handle convenience exporters with derived or explicit `v1/traces` /
  `v1/metrics` endpoints; CLI `export otlp --signal logs|traces|metrics`.
- **Tests:** new FiveAM suite `:ailh-ecosystem-m25` (287 checks) covers
  catalog/config/runtime/CLI report output, routing validation/fallback/stream/
  feature gating/all-fail/profile loading, remote socket/stream clients and CLI
  remote commands, and OTLP trace/metric payload/export/CLI signal behavior.
- Docs/ADR/roadmap/user guide/error-code/observability documentation updated.

### Verification (M25.5)

`./scripts/check.sh` passes with zero compiler warnings, 6163 FiveAM checks
(6161 pass, 2 opt-in live-provider skips, 0 failures), 287 checks in the new
`:ailh-ecosystem-m25` suite, 6 Emacs ERT tests, CLI smoke checks,
benchmark gate, coverage gate, and reproducible release/executable smoke checks.
Known M25.5 limits: routing is sequential/non-nested and feature checks depend
on advisory capability catalogs; streaming fallback only covers stream setup;
remote clients are single-user loopback line-protocol clients without TLS/multi-
user auth; OTLP traces span turns/steps only and metrics use cumulative sums with
no protobuf/gRPC/async retry queue.

## 0.1.0 — M25.4: Advanced LSP/MCP capabilities

### Highlights

- **MCP advanced capabilities (`src/integrations/mcp-auth.lisp`,
  `mcp-client.lisp`, `mcp-manager.lisp`):** HTTP bearer/OAuth
  client-credentials/refresh authorization providers (env-only secrets, cached
  tokens, expiry/redaction, one 401 retry); configured roots with `roots/list`
  and list-changed notifications; prompt templates (`prompts/list`/`prompts/get`
  APIs plus `LIST_PROMPTS`/`GET_PROMPT` manager tools); resource
  subscribe/unsubscribe, bounded notification queue, `mcp-client-poll-notifications`
  and manager tools; stdio server-initiated `elicitation/create` and
  `sampling/createMessage` handling with opt-in capability advertisement,
  schema/content validation, question-hook integration and typed JSON-RPC
  errors; disabled or unsupported callbacks fail closed.
- **MCP profile/runtime wiring:** `:authorization`, `:roots`,
  `:sampling-policy`, `:sampling-max-tokens`, `:elicitation-policy` profile
  keys normalize into effective config/schema/diagnostics; runtime accepts
  `:mcp-sampling-handler`/`:mcp-sampling-provider`/`:mcp-sampling-model`, builds
  a provider-backed bounded sampling handler, exposes
  `runtime-mcp-sampling-handler`, and preserves it across reload; CLI profiles
  pass profile provider/model.
- **LSP document sync and guarded editing (`src/integrations/lsp-edit.lisp`,
  `lsp-client.lisp`, `lsp-manager.lisp`):** document tracking
  (`didOpen`/`didChange`/`didClose`/sync), formatting, rename, code actions and
  command execution; UTF-16 position conversion, overlap/bounds/version checks,
  WorkspaceEdit parsing with resource-operation rejection; 9 new tools
  (`lsp_open_document`, `lsp_change_document`, `lsp_close_document`,
  `lsp_format`, `lsp_apply_format`, `lsp_rename`, `lsp_apply_rename`,
  `lsp_code_actions`, `lsp_apply_code_action`) alongside the 5 navigation tools;
  apply tools require medium-risk approval and read/write roots; server
  `workspace/applyEdit` documents default to `applied:false`, with an explicit
  authorized handler only on the code-action command path.
- **Conditions/exports:** `mcp-authorization-error`, `mcp-capability-error`,
  `mcp-sampling-error`, `mcp-elicitation-error`, `lsp-capability-error`,
  `lsp-edit-error`; new client/manager/config/tool API exports in
  `ailh-integrations`, plus `%base64-encode-string`/`%form-urlencode`
  helpers.
- **Tests/fixtures:** deterministic mock MCP (`advanced` behavior with prompts,
  subscriptions, server-initiated callbacks) and mock LSP (document store,
  edit/format/rename/code actions, executeCommand, `utf16`/`no_caps` behavior);
  new FiveAM suite `:ailh-integrations-m25` (183 checks).
- Docs/ADR/roadmap/user guide/error-code reference updated for M25.4.

### Verification (M25.4)

`./scripts/check.sh` passes with zero compiler warnings, 5876 FiveAM checks
(5874 pass, 2 opt-in live-provider skips, 0 failures), 183 checks in the new
`:ailh-integrations-m25` suite, 6 Emacs ERT tests, CLI smoke checks,
benchmark gate, coverage gate, and reproducible release/executable smoke checks.
Known M25.4 limits: MCP HTTP server-initiated callbacks are unsupported/fail
closed; notifications are captured while reading or via ping-poll (no background
push); OAuth lacks interactive authorization-code/PKCE, metadata discovery, and
persistent token storage; sampling is opt-in text-only; elicitation supports flat
primitive schemas and needs a question hook/handler; LSP remains stdio/UTF-16
only without push diagnostics, completion, or file operations; LSP server
`workspace/applyEdit` requires an explicit handler; high-risk LSP apply validation
failures surface as `tool-outcome-unknown`.

## 0.1.0 — M25.3: Advanced execution

### Highlights

- New `ailh-execution-adapters` ASDF system (`src/tools/execution-adapters/`):
  `terminal-config`/`terminal-manager` persistent PTY/pipe shell sessions
  with bounded pending buffers/output, cancellation-aware waits, limits, and
  runtime-owned cleanup; `run-code-config` external language allowlist
  (shell/Lisp/Python/Node discovery, validated executables/`{script}` args and
  source/timeout/output bounds); `worktree-config`/`worktree-manager` real
  git worktrees with safe directory/symlink containment and per-agent active
  state; `browser-adapter`/`computer-use-adapter` protocols with fail-closed
  disabled defaults and function-backed trusted adapters; `advanced-execution`
  facade/report.
- Built-in tools (`src/control/builtins/advanced.lisp`): `terminal_open`,
  `terminal_send`, `terminal_read`, `terminal_close`, `terminal_list`, `run_code`,
  `browser`, `computer`, `worktree_create`, `worktree_enter`, `worktree_exit`,
  `worktree_list`, and `worktree_remove`. High-risk process/desktop/git tools
  require approval; all reuse permissions, fail-closed sandbox wrapping,
  cancellation/timeout, audit observer events, and M10 spill/artifact projection.
- `run_code` always executes configured external executables in child processes
  via the shared process boundary, writes/cleans transient workspace scripts, and
  never evaluates model code in the harness Lisp image; `:arguments` appends
  explicit argv entries.
- Active worktree workspace resolution is wired into filesystem/image/bash/
  terminal/run_code built-ins without global chdir; worktree paths stay under
  the base workspace root and require git + approval for create/remove.
- Runtime/profile config: `:terminal`, `:run-code`, and `:worktrees` plists
  validate into configs and appear in effective config/schema/diagnostics
  (`:execution`); `make-runtime` accepts `:execution`, `:browser-adapter`, and
  `:computer-use-adapter`, exposes `runtime-execution`, and closes terminal/
  browser resources on runtime close. macOS Seatbelt sandbox profile now allows
  `/dev/null` writes required by git.
- Browser network actions validate HTTP(S) URLs and require sandbox
  `:allow-network-p`; adapter results are JSON, with no raw graphics payloads.
- New FiveAM suite `:ailh-execution-adapters-m25` (173 checks) covers config/
  schema/wiring, persistent pipe/PTY terminal state/bounds/policy, run_code
  languages/bounds/approval/sandbox/timeout/cleanup, browser/computer adapters/
  network policy/audit, worktree create/enter/exit/remove/symlink rejection, and
  output spill reuse.
- Docs/ADR/roadmap/user guide updated for M25.3; M25.4 advanced LSP/MCP and
  M25.5 provider/session ecosystem extensions were subsequently delivered, while
  the optional Web Remote API remains pending.

### Verification (M25.3)

`./scripts/check.sh` passes with zero compiler warnings, 5693 FiveAM checks
(5691 passed, 2 opt-in live-provider skips, 0 failures), 173 checks in the new
`:ailh-execution-adapters-m25` suite, 6 Emacs ERT tests, CLI smoke checks,
benchmark gate, coverage gate, and reproducible release/executable smoke checks.
Known M25.3 limits: terminal tools capture text without terminal emulation and
share sessions per runtime; PTY is SBCL/POSIX-only; `run_code` has no live
tool-callback bridge and depends on configured external interpreters; browser/
computer-use adapters are disabled by default requiring trusted injection (no
bundled browser/OS driver; adapter internals are outside the sandbox); worktrees
require git, are tracked only for the current runtime, do not migrate config/
hooks/instructions, and create/remove need high-risk approval.

## 0.1.0 — M25.2: Multimodal attachments

### Highlights

- New `ailh-attachments` ASDF system (`src/session/attachments/`): base64
  encode/decode, FNV-1a digest, PNG/JPEG/GIF/WebP media sniffing, immutable
  `attachment` records (`attachment://id` locators), and a bounded memory- or
  file-backed `attachment-store` (defaults: 8 files, 2 MiB/image, 1 MiB/file,
  4 MiB total; dedup and persisted `.bytes`/`.meta` safe files). Block adapters
  embed bounded base64 `:data`.
- LLM content blocks/model: optional non-empty base64 `:data` on image/file
  blocks; user messages accept ordered text/image/file blocks; session
  snapshots, recorded/fake providers, and request digests preserve inline data
  when present. System/developer/tool messages still reject blocks.
- Provider payload conversion: DeepSeek user messages emit text/image/document
  arrays with base64 `source` (or URL when no inline data); OpenAI-compatible
  user messages emit `text`, `image_url` (data URI or URI), and `file` parts
  (data URI when inline, otherwise textual placeholder). Existing text-only
  payloads stay unchanged.
- Runtime/profile config: new `:attachment-directory`, `:attachment-max-files`,
  `:attachment-max-image-bytes`, `:attachment-max-file-bytes`, and
  `:attachment-max-total-bytes` keys; runtime accepts `:attachment-store`
  injection, exposes `runtime-attachment-store`, shares the store with built-in
  tools, and reports `:attachments` in effective config/schema/diagnostics.
- Built-in `read_image` tool (`src/control/builtins/image.lisp`): low-risk read-root
  permission, no approval, workspace containment/symlink protection, image
  validation, bounded ingestion into the runtime store, and JSON descriptor
  output (`attachment_id`, `locator`, `kind`, `media_type`, `name`, `size`,
  `digest`, `alt_text`); executes through the standard permission/audit
  pipeline.
- CLI `run`/`chat` `--image FILE`/`--file FILE` (repeatable): workspace-root
  contained ingestion, `attachment.ingested` event data extended with
  kind/media-type/attachment-id/locator, and user image/file blocks with prompt
  text (chat media clears after the next prompt). Existing `--attach` UTF-8
  text behavior is preserved.
- Control host `:agent/prompt` accepts optional `:content-blocks` safe wire
  plists (`:type :text|:image|:file`); `control-host-start-agent-prompt`/
  `control-host-prompt` accept `:content-blocks` block objects and allow an
  empty prompt string when blocks are present.
- New FiveAM suite `:ailh-multimodal-m25` (164 checks) covers
  base64/media sniffing, store dedup/bounds/persistence, block/model/session
  roundtrips, provider payloads, CLI `--image`/`--file` (run/chat), control
  content blocks, and guarded `read_image` behavior.
- Docs/ADR/roadmap/user guide updated for M25.2; M25.3 advanced execution,
  M25.4 advanced LSP/MCP, and M25.5 provider/session extensions were subsequently
  delivered, while the optional Web Remote API remains pending.

### Verification (M25.2)

`./scripts/check.sh` passes with zero compiler warnings, 5520 FiveAM checks
(5518 passed, 2 opt-in live-provider skips, 0 failures), 164 checks in the new
`:ailh-multimodal-m25` suite, 6 Emacs ERT tests, CLI smoke checks,
benchmark gate, coverage gate, and reproducible release/executable smoke checks.
Known M25.2 limits: attachments are bounded local base64/file payloads (PNG/
JPEG/GIF/WebP only, no SVG/OCR/eviction); base64 `:data` is duplicated in blocks
and session snapshots (~4/3 inflation); `read_image` returns metadata/locator,
not a model-visible image block; CLI `--image`/`--file` applies to `run` or the
next `chat` prompt while `--attach` stays text-only; ACP prompts remain
text-only; OpenAI file blocks without data fall back to text placeholders; and
control `:agent/prompt :content-blocks` inline data is limited by the control
wire string bound.

## 0.1.0 — M25.1: External protocol adapters (ACP and SDK JSON-RPC stdio)

### Highlights

- New `ailh-protocols` ASDF system (`src/protocols/`): JSON-RPC 2.0
  codec, standard error/control-code mapping, minimal line-oriented
  `json-rpc-client`, JSON/control wire conversion, and `control-adapter`
  authenticating internal calls through the M16 control host.
- ACP stdio server (`make-acp-server`, `acp-serve-stream`):
  `initialize` capability advertisement, `session/new`, `session/load` with
  durable message replay, `session/prompt` translating async control events
  into ACP `session/update` notifications (`agent_message_chunk`,
  `agent_thought_chunk`, `tool_call`, `tool_call_update`) and stop reasons,
  `session/cancel` cancellation, and approval bridging via
  `session/request_permission` → `:approval/decide`. Text prompt content only;
  non-empty ACP `mcpServers` are rejected with profile guidance.
- SDK JSON-RPC 2.0 stdio endpoint (`make-sdk-server`, `sdk-serve-stream`):
  `initialize`, `ping`, `shutdown`, `control/call` (method + params), and direct
  dispatch of control-protocol methods with JSON params/results and structured
  JSON-RPC errors.
- CLI `serve [control|acp|sdk]`: existing S-expression control transport
  preserved (token required); ACP/SDK stdio are local-trust adapters using
  profile provider/model/system-prompt/max-turns defaults and internal host
  auth. Control `:agent/create` accepts optional `:streaming-p`.
- New FiveAM suite `:ailh-protocols-m25` (78 checks) covers codec/error
  mapping/minimal client, SDK endpoint and `serve sdk` CLI smoke, ACP
  initialize/session/prompt streaming/load replay/errors, cancellation,
  approval bridging, and `serve acp` CLI smoke.
- Docs/ADR/roadmap/user guide updated for M25.1; optional Web Remote API,
  multimodal attachments, advanced execution, advanced LSP/MCP, and provider/
  session ecosystem extensions remain pending M25 tasks.

### Verification (M25.1)

`./scripts/check.sh` passes with zero compiler warnings, 5352 FiveAM checks
(5350 passed, 2 opt-in live-provider skips, 0 failures), 78 checks in the new
`:ailh-protocols-m25` suite, 6 Emacs ERT tests, CLI smoke checks,
benchmark gate, coverage gate, and reproducible release/executable smoke checks.
Known M25.1 limits: stdio-only/local-trust adapters; optional Web Remote API not
implemented; ACP text prompts plus approval bridge only (no images/resource
links, no ACP mcpServers config, no interactive question mapping; `cwd` recorded
but does not override profile workspace); SDK stdio has no HTTP/TLS or per-call
external authorization.

## 0.1.0 — M24: Plugin/profile management, bundles/patches, and distribution UX

### Highlights

- Layered safe profile composition in new `ailh-management` system
  (`src/management/profile.lisp`): shipped defaults, `headless`/`tui`/`serve`
  compositions (`--composition`), `:extends` inheritance chains, profile
  `:patches`, repeatable CLI `--patch FILE` overlays, ordered provenance layers,
  `:context`/`:web` key-by-key deep merge, cycle/depth/safety/type validation,
  control-key stripping, `--dump-config`, `--dump-default-config`, and
  `--dump-config-schema` (profile/runtime/bundle schema) while keeping
  `*read-eval* nil` and rejecting raw provider secrets.
- Default pluggable runtime bundles: profile/runtime keys
  `:bundles`/`:disabled-bundles` with definitions `(:builtin-tools :workspace-instructions :orchestration :mcp :lsp)`. Disabled bundles gate
  built-in tools, workspace instructions, orchestration/skills/workflows/
  subagents, and MCP/LSP managers, report enabled/disabled definitions via
  `runtime-bundle-report`, and appear in effective config/diagnostics.
- Local plugin management store and CLI (`src/management/plugins.lisp`,
  default `~/.ailisp-harness/plugins/`, profile `:plugin-directory`/
  `:plugin-directories`, CLI `--plugin-dir`): `plugin list`, `plugin add PATH`
  or `--system SYSTEM --id ID --factory FACTORY`, `plugin remove ID`, `plugin why ID`, `plugin doctor [ID]`, `plugin reload ID`, `plugin restart ID`, and
  `--force`; transactional directory/manifest installs, safe ID/path checks,
  descriptor/duplicate discovery, ASDF/factory/dependency diagnostics, and
  kernel transactional replace/restart.
- Manual reload and health diagnostics: `runtime-reload-mcp`/
  `runtime-reload-lsp` remove old tools, replace managers, reapply filters, roll
  back on startup failure, and return `:bundle-disabled` when gated;
  `runtime-reload-skills`/`runtime-reload-all`; combined
  `management-health-report` (runtime/MCP/LSP/tools, kernel/plugin state, plugin
  doctor, composition, bundles, issues); CLI `health [--json]` and
  `reload [all|skills|mcp|lsp]`; text formatters and degraded diagnostics.
- Distribution hardening: `.github/workflows/check.yml` mirrors
  `scripts/check.sh` (installs SBCL/Emacs/curl, Quicklisp/FiveAM, runs the gate,
  uploads release artifacts); `scripts/build-release.sh` derives the manifest
  release from `src/kernel/version.lisp`; README, architecture/ADR, roadmap, and
  user-guide documentation updated with M24 installation/profile/plugin notes
  and limits.
- New FiveAM suite `:ailh-management-m24` (200 checks) covering layered
  composition/patches/compositions/dumps/schema, bundle gating/reporting, plugin
  store/CLI/reload/restart, mock MCP/LSP/skill reload, health/degraded reports,
  and diagnostics/JSON output.

### Verification (M24)

`./scripts/check.sh` passes with zero compiler warnings, 5274 FiveAM checks
(5272 passed, 2 opt-in live-provider skips, 0 failures), 200 checks in the new
`:ailh-management-m24` suite, 6 Emacs ERT tests, CLI smoke checks,
benchmark gate, coverage gate, and reproducible release/executable smoke checks.
Known M24 limits: plugin store is local copy/manifest based without package
manager/marketplace/signature checks/watched reload; ASDF/factory checks depend
on the current image; transactional reload cannot undo arbitrary plugin side
effects; only `:context`/`:web` deep-merge; MCP/LSP reload restarts managers
without prompt-section retirement; the CI workflow requires network Quicklisp
setup and has not run on a hosted runner yet.

## 0.1.0 — M23: Orchestration productization

### Highlights

- Orchestration runtime binding: new `src/orchestration/product.lisp` defines
  `orchestration-runtime` and per-session `orchestration-session-state` and
  registers 28 model-facing orchestration tools by default through the standard
  tool registry/executor/permission/audit pipeline: `skill`; `todo_write`,
  `plan_enter`/`exit_plan_mode`, session goals; `task_create/update/query`;
  `job_list/status/run/run_due`; `subagent_spawn/fork/list/status/wait/message/cancel/interrupt`; and `workflow_list/status/run/resume`.
- Layered skills and lazy loading: runtime builds ordered layers from user
  `~/.ailisp-harness/skills`, workspace, project, and profile `:skill-directories`;
  agent creation injects a durable skill-catalog instruction only when skills
  exist; `skills list/reload` CLI and `/skill` (list/load/reload) operate on the
  same catalog with deterministic revision/digest invalidation.
- Planning, goals, tasks, and jobs: durable todo/plan/goal/task-DAG/job
  projections are exposed via tools, `/plan`, `/todos`, `/goal`, `/tasks`,
  `/jobs`, `/orchestration`, and `orchestration [SESSION-ID]`; runtime job
  templates (`runtime-register-job`) sync into per-session job managers and are
  ticked by `job_run_due`.
- Subagent and workflow productization: bounded managed subagents use runtime
  `:subagent-max-active`/`:subagent-max-depth`, optional file-backed child
  sessions via `:subagent-session-directory`, fork lineage, parent-visible
  `:subagent` events, and `/subagents` cancel/interrupt; safe
  `workflows/<id>/workflow.sexp` descriptors (plus `:workflow-directories`,
  later directories overriding earlier) run/resume sequentially with structured
  outputs, cancellation, and durable run/step events through
  `workflows list/run/resume/status`, `/workflow`, model tools, and control
  methods. Programmatic workflows with Lisp output parsers remain available via
  `runtime-register-workflow`.
- Visibility and control/CLI/TUI: control session projection/detail include
  `:orchestration`; snapshot includes the orchestration report; capabilities and
  methods add orchestration endpoints; tool completion emits
  `:orchestration.updated` (also available in `run --json` NDJSON); TUI status
  fields render plan/goal/todos/tasks/jobs/subagents/workflows; new profile keys
  `:workflow-directories`, `:subagent-max-active`, `:subagent-max-depth`,
  `:subagent-session-directory`; new CLI options `--input`/`--run-id`.
- New FiveAM suite `:ailh-orchestration-m23` (238 checks) covering
  skill layering/reload, planning/goals/tasks/jobs durability, subagent
  spawn/fork/wait/cancel/depth bounds, workflow descriptors/CLI/control/cancel/
  resume, NDJSON events, projections, and TUI status.

### Verification (M23)

`./scripts/check.sh` passes with zero compiler warnings, 5074 FiveAM checks
(5072 passed, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests,
CLI smoke checks, benchmark gate, coverage gate, and reproducible release
archive/executable smoke checks.

## 0.1.0 — M22: Headless automation, session lifecycle UX, and context visibility

### Highlights

- Versioned NDJSON headless run mode (`run --json`): one
  `ailisp-harness.run.event` v1 envelope per control event (streaming deltas,
  usage, turn/step/tool lifecycle, approvals, `attachment.ingested`,
  `agent.compacted`, `run.finished` with final message/usage), `cli.error`
  envelopes preserving exit codes, bounded `run -` stdin prompts,
  `--session-id` alias, and documented schema/exit codes in
  `docs/json-events.md`.
- Session lifecycle UX: titles and fork lineage in summaries/detail;
  metadata-update rematerialization preserving events; `sessions update`,
  `sessions fork` (with cut sequence), `sessions export` (versioned
  `ailisp-harness.session.transcript` JSON or Markdown transcript with event-log
  provenance and `--output`), `sessions replay`, numbered `sessions pick`, and
  `chat --pick-session`; control protocol adds `:session/update`,
  `:session/fork`, `:session/export`, `:session/replay`, `:agent/context`, and
  `:agent/compact` with additive capabilities.
- Context/usage visibility: `agent-context-report` plus `context [SESSION-ID]`
  and `/context` show model/context budget, estimated tokens, pressure, usage
  anchors, compaction policy/state/count, prompt sections/digest, and workspace
  instruction sources (optional prompt text/instruction content); `--compact`
  compacts before the first prompt and emits `agent.compacted` while preserving
  log-only compaction events and replay; `context SESSION-ID` estimates session
  token use/pressure via the runtime budget registry.
- Provider/model UX: `model [PROVIDER-ID]` and enhanced `/model` show safe
  provider summaries, credential availability, capability catalogs/context
  limits, and reasoning-effort health; declarative `:model-capabilities`
  plists/strings normalize to `model-capability`; OpenAI-compatible accepts
  validated `:reasoning-effort` (`:low`/`:medium`/`:high`) in config, request
  body, and summary while DeepSeek rejects it with a clear profile/config
  error; generic `llm-provider` gains safe default report methods.
- Bounded text attachments and workspace completion: repeatable `--attach` and
  inline `@path` ingestion (max 4 files, 64 KiB each, 128 KiB total, UTF-8
  only, NUL/binary/invalid-UTF-8/outside-root/oversize rejection, canonical
  deduplication), annotated prompt blocks, `attachment.ingested` events, and
  deterministic hidden-filtered `@` completion wired into TUI completion
  helpers; binary/image attachments remain M25.
- New FiveAM suite `:ailh-cli-m22` (133 checks) covering NDJSON
  streaming/stdin/errors, session-id resume/replay, fork/export/update/picker,
  context/model visibility, reasoning-effort/config validation, control
  methods/agent context, and attachment bounds/completion/events.

### Verification (M22)

`./scripts/check.sh` passes with zero compiler warnings, 4836 FiveAM checks
(4834 passed, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests,
CLI smoke checks, benchmark gate, coverage gate, and reproducible release
archive/executable smoke checks.

## 0.1.0 — M21: Interactive CLI/TUI, streaming events, cancellation, and approvals

### Highlights

- Control-host live event bridge from agent hooks: incremental assistant chunks
  (`assistant.delta`), tool-call deltas, usage, stream-finished/block events,
  turn/step transitions, tool lifecycle (`tool.requested`/`started`/`finished`/
  `denied`/`failed`), run status, and run-summary token usage over the existing
  bounded cursor/resync event ring; additive protocol-v1 capabilities
  (`:live-events`, `:streaming`, `:human-commands`, `:interactive-control`).
- Streaming `run`/`chat` terminal client: live assistant text, tool progress
  and result previews, usage/step/turn/status lines, errors, cooperative Ctrl-C
  cancellation, `--stream`/`--no-stream`, and non-TTY final-message fallback.
- Interactive approval/question flows: terminal approve/deny prompts with tool
  arguments/risk, question answer prompts, non-interactive fail-safe auto-deny/
  auto-answer handling, and host approval timeout fail-closed behavior.
- Permission controls: `--permission-mode` (`read-only`, `workspace-write`,
  `danger-full-access`), `--approval-policy` (`ask`, `never`), and repeatable
  `--add-dir` rebuild validated runtime configuration while preserving
  profile/session/provider setup.
- Plugin-extensible human/slash command registry with `/help`, `/session`,
  `/resume`, `/model`, `/permissions`, `/skills`, `/compact`, and `/quit`;
  commands dispatch outside model messages and persist `:human-command`
  extension events in the session log.
- Full-screen TUI facade (`chat --tui`, default on TTY, `--plain` for the line
  REPL) with ANSI alternate-screen scrollback, status bar, tool cards, history/
  completion helpers, selectors, and approval/question prompts.
- New FiveAM suite `:ailh-cli-m21` (139 checks) covering live event
  ordering/usage/tool lifecycle, first-token timing, cancellation, approvals
  allow/deny/timeout, non-interactive fail-safe, permission/add-dir enforcement,
  slash-command persistence and `/resume`, registry extension, and TUI
  snapshots/completion.

### Verification (M21)

`./scripts/check.sh` passes with zero compiler warnings, 4703 FiveAM checks
(4701 passed, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests,
CLI smoke checks, benchmark gate, coverage gate, and reproducible release
archive/executable smoke checks.

## 0.1.0 — M20: Core built-in tools and guarded execution

### Highlights

- New `ailh-builtins` ASDF system (`src/control/builtins/`) registered by
  `make-runtime` with the default tool catalog: `read`, `write`, `edit`,
  `apply_patch`, `glob`, `grep`, `bash`, `web_fetch`, `web_search`,
  `ask_user_question`, and `read_artifact`.
- Filesystem tools with canonical workspace/additional-root containment,
  symlink-safe checks and walkers, bounded output, safe nested directory
  creation, exact/multi-edit patching, glob `**` matching, literal/simple-regex
  grep, and M10 artifact spill/retrieval.
- Guarded one-shot `bash` (`/bin/sh -c`) with clean explicit environments,
  working-directory containment, timeouts, cooperative cancellation, process-
  tree cleanup, sandbox wrapping, and bounded stdout/stderr.
- Web tools with `web-transport` injection and curl fallback, Profile v2
  `:web` domain/private-network/redirect/byte/timeout/search settings, sandbox
  network enforcement, untrusted external-content wrapping, and explicit
  Tavily search using an environment credential name (no hardcoded keys).
- `ask_user_question` control-host question roundtrip with answer/timeout/run-
  cancellation handling, plus `read_artifact` for spilled outputs.
- Permissions/risk defaults, enable/disable filtering, audit events, executor
  metrics, sanitized runtime diagnostics/schema/config for `:web`, and FiveAM
  suite `:ailh-builtins-m20` (179 checks) including a deterministic
  mock-MCP/web/shell US-equity quant reference, durable replay, and denial
  paths.

### Verification (M20)

`./scripts/check.sh` passes with zero compiler warnings, 4564 FiveAM checks
(4562 passed, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests,
CLI smoke checks, benchmark gate, coverage 23023/36147 lines (63.7%, minimum
40%), and reproducible release archive/executable smoke checks.

## 0.1.0 — M19: Default runtime assembly, Profile v2, and MCP/tool wiring

### Highlights

- New `ailh-runtime` ASDF system: validated `runtime-configuration`, runtime
  assembly, context/tool/MCP/LSP wiring, default agent factory, effective
  config/diagnostics.
- Safe Profile v2 keys for workspace/instructions, additional roots,
  sandbox/approval/network policy, MCP/LSP servers, skill/tool filters, and
  nested context budget/compaction/spill/artifact settings; config/schema/
  diagnostics dumps include runtime data while redacting environment/header
  values.
- Control-host factory handoff now carries durable session handles/event logs/
  hooks; CLI `run`/`chat`/`serve` agents use the assembled runtime (MCP/LSP
  tools and workspace instructions/context governance active by default).
- FiveAM suite `:ailh-runtime-m19` (97 checks) covers validation/
  redaction, mock MCP tool loops, plugin-style tool contribution, context
  policies, malformed server isolation, LSP tools, filters, and CLI profile
  runs.

### Verification (M19)

`./scripts/check.sh` passes with zero compiler warnings, 4385 FiveAM checks
(4383 passed, 2 opt-in live-provider skips, 0 failures), 6 Emacs ERT tests,
benchmark gate, coverage 22822/35825 lines (63.7%, minimum 40%), and
reproducible release archive/executable smoke checks.

## 0.1.0 — M18: Observability, quality gates, and distribution hardening

### Highlights

- Runtime version/release metadata (`ailisp-harness-version-string`,
  `ailisp-harness-runtime-info`) plus root `VERSION` (`0.1.0`) and CLI version
  release suffix.
- Control-host and CLI session inspection: `:session/projection`,
  `:session/search`, `:errors`, `:inspect/error-codes`, `:diagnostics/report`;
  CLI `sessions projection`, `sessions search`, `errors`, `diagnostics report`.
- Structured error-code reference and documentation ([error-codes.md](error-codes.md)).
- Optional OTLP/HTTP JSON log exporter in a separate `ailh-observability`
  system and CLI `export otlp` ([observability.md](observability.md)).
- Deterministic session/recorded-provider fixture and `:ailh-hardening`
  FiveAM suite (163 checks): byte-identical fixture refresh, recorded provider
  replay/rewind/partial faults, mock provider fault matrix, projections/search/
  diagnostics, OTLP payload/batching/headers/errors, CLI observability commands.
- Quality gates: deterministic benchmark (`scripts/bench.sh`, digest-verified
  synthetic workload), SBCL `sb-cover` LCOV coverage gate
  (`scripts/check-coverage.sh`), clean-compile warning gate, and full
  `scripts/check.sh` orchestration.
- Distribution: `scripts/build-executable.sh` (standalone SBCL executable with
  `cli-main` toplevel), `scripts/build-release.sh` (reproducible Git-visible
  source tarball + `BUILD-MANIFEST.sexp` + `.sha256`), and
  `scripts/check-release.sh` (two-build digest equality + packaged CLI and
  executable smoke tests).

### Verification

`./scripts/check.sh` passes with zero compiler warnings, 4288 FiveAM checks
(4286 passed, 2 opt-in live-provider skips), 6 Emacs ERT tests, CLI smoke checks,
deterministic benchmark, coverage gate (22695/35720 lines, 63.5% at release
time), and reproducible release/executable smoke tests.

### Runtime and build requirements

- SBCL (tested 2.6.11) with bundled ASDF (tested 3.3.1) and `sb-cover`.
- Quicklisp/FiveAM for the test suite only (not required by the standalone
  executable).
- `curl` (default `/usr/bin/curl`) for concrete LLM providers, MCP HTTP, and the
  default OTLP HTTP transport.
- `git`, `shasum`/`sha256sum`, `gzip`, and preferably GNU `tar` (`gtar`) for
  reproducible release archives; `bsdtar` fallback is best-effort.
- Emacs optional for interface checks; `bash` for scripts.

### Building and packaging

```sh
./scripts/build-executable.sh /tmp/ailisp-harness
/tmp/ailisp-harness version
./scripts/build-release.sh dist
./scripts/check-release.sh
```

The standalone executable is platform/architecture-specific and unsigned.
Release archives contain source plus `VERSION`, `BUILD-MANIFEST.sexp`, scripts,
and ASDF systems; they exclude ignored build/coverage outputs.

### Known limitations (M18-specific)

- OTLP export is synchronous log-only JSON over HTTP (no spans, metrics,
  protobuf/gRPC, retries, or queue); session projections/search are unindexed
  linear views requiring a configured session backend/control host.
- Coverage is aggregate SBCL `sb-cover` line coverage of `src/`, not per-file/
  branch thresholds; benchmark timings are informational.
- Release archive reproducibility depends on GNU `tar`; no CI workflow is
  checked in, and quality gates run via `scripts/check.sh`.
- See `README.md` ("Current limitations") and `docs/architecture.md` for the
  full runtime limitations carried from M0–M17.
