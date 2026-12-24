# Changelog

All notable changes to AILisp Harness are documented in this file.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and the project uses Semantic Versioning. Detailed release notes live in
[docs/release-notes.md](docs/release-notes.md).

## [Unreleased]

### Added

- Completed the All-Plugin Architecture migration (AP0–AP6): capability-free
  bootstrap host, built-in core plugin catalog/bundles, service-driven plugin
  tree composition, protected service contracts, session plugin composition
  recording, lifecycle fault-injection and performance baselines/caching,
  consolidated architecture compliance tests, and complete RFC/documentation
  closeout. Added the full RFC-0001–RFC-0006 implementation audit in
  `docs/rfc-0001-0006-core-status.md`.
- Added `web_fetch` content extraction and raw-response artifacts:
  HTML/XHTML responses are converted to bounded Markdown with `title`,
  `published_at`, headings, lists, links, quotes, and preformatted blocks while
  dropping scripts/styles/navigation/footer noise; PDF responses extract text
  from uncompressed content streams natively and fall back to the optional
  `pdftotext` executable (`AILISP_HARNESS_PDFTOTEXT` overrides discovery) for
  compressed PDFs. Raw responses are always stored in the runtime content store
  (`:web-content`; textual bodies as identity text, PDF/binary bodies as base64
  with encoding metadata) and the untrusted wrapper includes artifact locator,
  media type, encoding, byte count, `content-format`, and extraction errors.
  Binary-safe curl transport downloads PDFs without text-line corruption, and
  the default `:max-bytes` increased from 65536 to 1048576 (the equity-research
  template uses 2 MiB).
- Added PDF page selection and limits to `web_fetch`: `:pdf-pages` accepts
  1-based selectors such as `"1-5,8,10-12"`, `:max-pdf-pages` and the new
  `:web :max-pdf-pages` policy (default 20, range 1-100) bound extraction, and
  extracted PDF text is labeled with `[page N]` markers (`pages:`,
  `pages-truncated:`, `missing-pages:` wrapper fields) for citations. The
  wrapper now also reports `extractor:` (`builtin`, `pdftotext`, `builtin-html`,
  `raw`, or `none`) so callers can distinguish native extraction, `pdftotext`
  fallback, HTML conversion, and raw/binary responses.
- Added PDF total/unread page reporting to `web_fetch` output: total pages are
  derived from the PDF page tree/page objects and optionally from `pdfinfo`
  (`AILISP_HARNESS_PDFINFO`, `PATH`, or standard paths), with bounded execution;
  wrapper fields `total-pages:` and `unread-pages:` (when known) and page-limit
  notes now show whether unread pages remain.
- Added `:readiness` diagnostics to `runtime-diagnostics` and `runtime-health-report`:
  per-MCP-server status/ready/usable/reason/message entries plus web fetch and
  search readiness (backend, credential-env availability as a boolean, network
  policy, degradation reason, and missing-credential/network issues without
  exposing secret values).
- Added CLI `diagnostics summary`, enhanced `health` output with web readiness,
  and added startup `[diagnostic]` warnings in `run`/`chat` for non-ready MCP
  servers and configured-but-degraded search backends (pointing to
  `diagnostics summary`) so degradation is visible before the model encounters
  tool errors.

- Added `:brave` as a built-in web search backend alongside `:tavily`, with
  backend-specific request mapping and a documented read-only search MCP
  alternative.
- Extended `web_search` with optional `:topic`, `:time-range`, `:days`,
  `:start-date`, `:end-date`, `:include-domains`, and `:exclude-domains`
  parameters; Tavily/Brave requests now send the corresponding backend fields,
  and formatted results preserve `published_date` and `score` metadata.
- Added profile cross-field validation with clear errors for explicitly enabled
  web tools when `:allow-network-p` is NIL or no search backend is configured
  (unless `:search-backend :none` is explicitly declared for web_fetch-only
  profiles).

- Added automatic model-capability context budgets: when a profile does not
  explicitly set `:context-window`, runtime agents follow the selected model's
  `:context-window`; explicit profile windows are capped at the model capability
  and reported with a budget source. The schema fallback default is now 32768
  tokens, and model reports include `:configured-explicit-p`, `:budget-source`,
  and `:capped-p`.

- Added `:time-context` runtime/profile configuration and a dynamic
  non-cacheable `:TIME-CONTEXT` prompt section injecting UTC and DST-aware US
  Eastern time (plus optional local time) and US equity weekday/session context
  into the system prompt; configurable through `:enabled`, `:timezones`, and
  `:market-session-p`, and enabled by default.
- Added `examples/profiles/equity-research.sexp.example`, combining a
  tool-capable provider, Tavily web search/fetch, a read-only market-data MCP
  server, larger context/turn budgets, disabled write/shell tools, and
  auto-approved read-only MCP research with write/trade/order patterns denied.
- Added the bundled `equity-research` skill
  (`examples/skills/equity-research/skill.sexp` + `instructions.md`) with a
  fixed research workflow, dated source citations, explicit
  facts/inferences/risks, read-only and untrusted-input rules, and
  not-investment-advice boundaries.
- Added offline acceptance and compliance coverage for the equity-research
  profile template, runtime configuration, skill loading, and XDG skill
  discovery.
- Added CLI `run`/`chat --continue` to resume the most recently active durable
  session with its prior user, assistant, and tool context, plus backend-derived
  `:updated-at` session summary activity timestamps (ADR-0154).
- Added `ailh-llm:provider-list-models` and remote provider `/models` listing
  for OpenAI-compatible and DeepSeek providers, with bounded response parsing,
  local capability metadata merge, and redacted provider error mapping.
- Added CLI `models [PROVIDER-ID] [--refresh|--offline] [--json]` for
  provider-supported model lists.
- Added per-user application-directory helpers to `ailh-platform`
  (`user-config-directory`, `user-data-directory`, `user-state-directory`,
  `user-cache-directory`, `user-config-directories`, `user-data-directories`)
  that support XDG locations and the legacy `$HOME/.ailisp-harness/` directory.
- Added `ailh-management:default-profile-paths` and
  `default-plugin-directories` for dual-location discovery.

### Changed

- Removed dead transitional capability-factory compatibility exports
  (`make-core-*` from `ailh-runtime`, `make-builtins-core-plugin`,
  `make-mcp-integration-core-plugin`, `make-lsp-integration-core-plugin`);
  built-in core plugin descriptors use domain plugin factories. Legacy profile
  composition fields/plugin-directory discovery and `runtime-capability-plugin`
  were also removed for the internal prototype (ADR-0184): profiles reject
  legacy composition fields through the `:profile-runtime` schema and all
  production, test, example, and documentation paths use plugin rows/service
  contracts directly. Production metrics are 39 packages, 217 edges, 453
  source files with 55 active service contracts (23 protected).
- Renamed the loadable example plugin to the `:hello` reference plugin
  (`ailh-plugin-hello`, `examples/plugins/hello/`) and expanded it into a
  practical template demonstrating declarative configuration, lifecycle hooks,
  context publication with reversible effects, named service registration
  (`:hello/greeting`, contract version `1.0`), scoped contributions, typed
  event handling (`:hello/greet`), health reporting, disposal, and a complete
  `plugin.sexp` manifest with version, runtime minimum, and service contract
  metadata.

- Raised the default primary agent and profile turn budget from 8 to 24 turns
  (TUI composition 32, serve/headless 24), matching multi-step research
  workflows such as equity analysis; the equity-research profile template now
  uses 30 turns. Explicit low budgets (such as live acceptance cost caps and
  subagent/workflow defaults) remain unchanged.

- Renamed ASDF system `ailh-execution` to `ailh-execution-core` and its
  definition file to `ailh-execution-core.asd`, aligning system, package, and
  source-directory names and removing the system-boundary exception (ADR-0153).
- Simplified the execution-core ASDF definition to use `:pathname "src/execution/core"` with
  direct components, removing the redundant `core` module wrapper.
- Moved the `agent-lifecycle` test module from `t/agent-lifecycle/` to
  `t/agent/lifecycle/` and nested it under the agent test module in
  `ailh-tests.asd`.
- Moved `src/execution/execution-core/` to `src/execution/core/` while preserving
  the `ailh-execution` ASDF system, `ailh-execution-core` package name, exports,
  and dependency direction (ADR-0152).
- Moved `src/agent-lifecycle/` to `src/agent/lifecycle/` while preserving the
  `ailh-agent-lifecycle` ASDF system, package name, exports, and dependency
  direction (ADR-0151).
- Default user directories now resolve to a valid absolute `XDG_*_HOME`
  location first, an existing `$HOME/.ailisp-harness/` directory second, and
  the XDG specification fallback last. User skills/workflows, plugin discovery,
  and opt-in profile discovery consider both existing XDG and legacy locations
  while explicit CLI/profile paths keep precedence (ADR-0148).
- Wired state/cache resolution into runtime defaults: sessions default to the
  state `sessions/` directory, subagent sessions to `subagent-sessions/`,
  attachments to `attachments/`, and artifacts to the cache `artifacts/`
  directory. Explicit `nil` for the corresponding profile/runtime fields selects
  memory-only storage; test and benchmark scripts isolate XDG directories
  (ADR-0149).
- Extended `runtime-model-report` and services diagnostics with
  `:refresh-models` and provider model-list metadata; CLI reports expose
  provider model discovery (ADR-0150).

## [0.3.1] - 2026-12-23

### Changed

- Bumped the product version to `0.3.1`.
- Unified product-specific prefixes on `AILISP_HARNESS_*`,
  `ailisp_harness.*`/`ailisp_harness_*`, and `ailisp-harness` across
  environment variables, telemetry attributes/metrics, scripts, examples,
  tests, and documentation (ADR-0147).

## [0.3.0] - 2026-12-23

### Added

- Added XDG Base Directory resolution to `ailh-platform`
  (`xdg-config-home`, `xdg-data-home`, `xdg-state-home`, `xdg-cache-home`,
  `xdg-runtime-directory`, and application-directory helpers) over the
  injectable runtime environment.
- Added XDG behavior tests for platform precedence/fallbacks, default plugin
  store resolution, and default user skill/workflow discovery, plus an
  architecture compliance guard confining host home-directory access to the
  platform resolver.
- Added opt-in XDG default profile discovery: `ailh-management:default-profile-path`
  returns `$XDG_CONFIG_HOME/ailisp-harness/profile.sexp`, and CLI
  `--discover-profile` / `AILISP_HARNESS_DISCOVER_PROFILE=1` loads it only when
  `--profile` is omitted; explicit and no-profile behavior are unchanged.
- Added `examples/profiles/profile.sexp.example`, a generic secret-free profile
  template with placeholders, provider examples, and discovery instructions.
- Added the GNU Affero General Public License v3.0 (`LICENSE`) and aligned all
  ASDF systems on the `AGPL-3.0-only` license identifier.
- Added repository contribution, code-of-conduct, and editor configuration
  files (`CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `.editorconfig`).
- Added Git commit, Lisp implementation/version, ASDF version, dependency
  version, build configuration, and target platform metadata to the
  reproducible release manifest.
- Added documentation strings for all exported hand-written functions, classes,
  conditions, and non-accessor generic functions; generated slot accessors are
  covered by the documented exception.
- Documented RFC-0000 naming exceptions in `docs/naming-exceptions.md`.
- Added an exported-symbol naming compliance test.
- Added CLOS host runtime and TCP socket adapter protocols with native SBCL
  implementations, recording mock adapters, native compatibility tests, and
  mock implementation tests.
- Added `ailh-kernel:with-cleanup-errors-ignored` and
  `ailh-kernel:with-best-effort-value` error-policy macros with explicit
  `:ignore-cleanup-error` and `:use-best-effort-value` restarts, plus a
  `:continue-without-timeout` restart on `call-with-runtime-timeout`.
- Added compliance tests for zero production `ignore-errors`, the reviewed
  dynamic-special export allowlist, explicit test/benchmark package imports,
  orchestration export internalization, and source/package size bounds.
- Added module-organized test directories, shared `t/support/` helpers, and
  deterministic `:ailh-property`, `:ailh-portability`, and `:ailh-stress`
  suites included in the root `:ailh` suite.
- Added JUnit/summary test reports (`build/reports/`), LCOV/summary coverage
  reports (`coverage/`), and GitHub Actions artifacts `test-reports` and
  `coverage-report`.

### Changed

- Bumped the product version to `0.3.0` and replaced the development milestone
  (`Mxxx`) version suffix with a build-time Git commit ID
  (`git describe --tags --always --dirty`) in CLI version output, runtime
  diagnostics, SDK/ACP initialize metadata, and release manifests.
- User-scoped default directories now follow the XDG Base Directory
  Specification: user skills/workflows default to
  `$XDG_CONFIG_HOME/ailisp-harness/{skills,workflows}/` and the local plugin
  store defaults to `$XDG_DATA_HOME/ailisp-harness/plugins/`; the legacy
  `~/.ailisp-harness/...` defaults were removed. Explicit CLI/profile paths
  continue to take precedence.
- Renamed the standard test directory from `tests/` to RFC-0000's `t/` and
  updated `ailh-tests`, test fixtures, scripts, and documentation.
- Every production ASDF system now exposes an ASDF `test-op` that delegates to
  the `ailh-tests` suite.
- Unified public symbol naming on RFC-0000: removed angle brackets from CLOS
  classes/structures, renamed conversion helpers from `->` to `-to-`, renamed
  internal status keywords to kebab-case, and renamed `%`-prefixed defstruct
  names to kebab-case.
- Centralized `sb-ext`, `sb-sys`, `sb-posix`, `sb-thread`, `sb-unix`, and
  `sb-bsd-sockets` usage in `src/kernel/platform/native-runtime.lisp` and
  `src/foundation/transport/native-socket.lisp`; core modules, control
  transports, tools, CLI, and scripts now use portable adapters/facades.
- Resolved symbol collisions by renaming `plugin-info` to `make-plugin-info`,
  `kernel-snapshot` to `make-kernel-snapshot`, `task-result` to
  `task-result-of`, `inbox-record` to `find-inbox-record`,
  `side-effect-record` to `find-side-effect-record`, `native-platform` to
  `default-native-platform`, `agent-group-member` to `find-agent-group-member`,
  `orchestration-session-state` to `orchestration-session-state-for`, and the
  runtime capability accessor to `runtime-capability-registry-of`; renamed
  colliding classes to `agent-inbox-queue`, `agent-trace-log`, `agent-hook-set`,
  `context-controller`, and `runtime-configuration` (keeping the
  `runtime-config` accessor and profile keyword).
- Audited `ailh-orchestration` exports against actual source, test, script,
  documentation, and dynamic lookup use and removed 274 unused exports
  (946 to 672); compacted the export list into grouped lines.
- Replaced all 139 production `ignore-errors` forms with explicit error-policy
  macros or `handler-case`; production source contains zero `ignore-errors`.
- Replaced project package `:use` lists in `t/package.lisp` and
  `scripts/benchmark.lisp` with `(:use #:cl)` and explicit `:import-from`.
- Split oversized same-package source files into ASDF-registered companions:
  `config-normalize.lisp`/`config.lisp`, `runtime.lisp`/`runtime-report.lisp`,
  `event.lisp`/`event-governance.lisp`, and
  `gateway.lisp`/`gateway-stream.lisp`/`gateway-api.lisp`.
- Unexported raw `*event-registry*`, `*telemetry-context*`, and
  `*telemetry-collector*` dynamic specials, keeping only the reviewed
  `*control-host*`, `*control-plane*`, `*current-platform*`,
  `*runtime-adapter*`, and `*socket-adapter*` export allowlist.
- Reorganized the test suite into module subdirectories under `t/`, extracted
  shared test helpers into `t/support/` to remove cross-file load-order
  dependencies, and updated `ailh-tests.asd`, mock server paths, and compliance
  tests accordingly.
- Extended `run-tests` and `scripts/check-coverage.sh` to emit report artifacts
  and updated CI to upload them; compliance tests enforce module test layout
  and report upload configuration.

## [0.2.0] - 2026-12-23

- Release `M35` orchestration and workflow core decomposition.
- See [docs/release-notes.md](docs/release-notes.md) for the complete release
  history and verification baseline.
