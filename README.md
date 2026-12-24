# AILisp Harness

A Lisp-native AI Agent Harness built with Common Lisp and SBCL. It provides a
small plugin-based runtime kernel, provider-independent model gateway, guarded
tool execution, durable sessions, and an extensible agent runtime — not a thin
wrapper around an LLM API.

## Current status

Version `0.3.1` (with subsequent work tracked in [CHANGELOG.md](CHANGELOG.md)
and [Release notes](docs/release-notes.md)). Milestones M0–M35 are complete,
and the All-Plugin Architecture migration **AP0–AP6 is complete**: the
capability-free bootstrap host composes layered profiles into a service-driven
plugin tree, 44 built-in core plugin descriptors and 11 core bundles provide
replaceable capabilities behind 55 active service contracts (23 protected), and
every shipped example profile uses `:plugin-bundles`/`:plugins` rows. The
All-Plugin work also adds protected-service enforcement, session plugin
composition recording/replay validation, lifecycle fault-injection coverage,
deterministic performance baselines and scoped service caching, and consolidated
architecture compliance gates (dependency/host allowlists, direct-constructor
check, core plugin contract matrix, and tree boot matrix). See
[Roadmap](docs/roadmap.md), [All-Plugin Architecture Roadmap](docs/all-plugin-architecture-roadmap.md),
and [Release notes](docs/release-notes.md) for details.
## Product scope

This is an early-version personal Agent platform focused on session-level chat.
Context is an independent runtime capability, while Session is the sole business
persistence core: durable messages, turns, tool calls, trace/history, recovery,
projections, fork/export/replay, and fixtures. Cross-session memory, long-term
project management, and personal knowledge bases are intentionally deferred to
later RFCs (for example RFC-0007 / M36).

The core capabilities of RFC-0001 through RFC-0006 are implemented with
documented partial and deferred areas; see
[RFC-0001–RFC-0006 core status](docs/rfc-0001-0006-core-status.md).

## Highlights

- **Lisp-native runtime:** CLOS, generic functions, conditions/restarts, macros,
  MOP, ASDF, and REPL are first-class architectural tools.
- **Small plugin kernel:** explicit plugin manifests and lifecycle, dependency
  resolution, scopes/effects/services, typed events, layered configuration, and
  transactional start/stop/unload/replace.
- **Provider-independent model gateway:** DeepSeek Messages and
  OpenAI-compatible HTTP/SSE adapters, streaming protocol v2, retry/timeout/
  cancellation, model capability catalogs and remote provider model listing,
  ordered model routing/fallback, middleware, token/cost accounting, and
  correlation-aware telemetry.
- **Agent runtime:** event-sourced conversations/traces, bounded model/tool
  loops, context governance and compaction, dynamic current date/time and US
  market-session prompt context (`:time-context`), subagents, skills,
  tasks/plans, background jobs, durable sequential workflows, and versioned DAG
  workflows with branching, parallel waves, retries, approvals, timers,
  signals, and compensation.
- **Guarded tools and execution:** built-in filesystem/search/shell/web tools
  (HTML-to-Markdown and optional `pdftotext`-backed PDF text extraction with
  page ranges, `[page N]` citations, total/unread page counts, extractor
  provenance, and preserved raw-response artifacts), permissions, approvals,
  fail-closed
  sandbox policy, MCP/LSP integrations,
  optional multimodal attachments, persistent terminal/PTY, sandboxed
  `run_code`, browser/computer-use adapter protocols, git worktrees, and a
  unified execution backend protocol with an explicit fail-closed Security
  Manager policy layer, plus container/remote-worker isolation adapter
  boundaries with backend-native quota planning.
- **Durable sessions and observability:** file-backed session generations and
  journals, projections, search, replay, fork/export, control protocol,
  headless NDJSON events, diagnostics, and OTLP/HTTP logs, traces, and metrics.
- **All-Plugin runtime composition:** capability-free bootstrap host, built-in
  core plugin catalog and bundles, layered profile plugin tree, service-driven
  activation/replacement/disable/rollback, protected contracts, session
  composition recording, plugin contributions scoped per agent, and reviewed
  compatibility/deprecation adapters.
- **Interfaces:** headless CLI, interactive TUI/REPL, Emacs interface, stdio/
  loopback TCP control services, ACP and SDK JSON-RPC stdio adapters, and a
  single-user remote control client.

## Requirements

- [SBCL](https://www.sbcl.org/) (tested with 2.6.11)
- ASDF (bundled with SBCL; tested with 3.3.1)
- [Quicklisp](https://www.quicklisp.org/beta/) for FiveAM (tested with 1.4.3)
- Git, `curl` (default `/usr/bin/curl`), `shasum` or `sha256sum`
- Optional: GNU `tar` (`gtar`), Emacs (byte-compile/ERT checks), and macOS
  `security` (Keychain helper used by the market-data wrapper example)

The system is loaded directly from this repository's `.asd` files; it is not
installed into Quicklisp's local projects.

## Quick start

Load the core kernel system:

```sh
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "ailh.asd"))' \
  --eval '(asdf:load-system "ailh")'
```

Run the CLI wrapper:

```sh
./scripts/ailisp-harness help
./scripts/ailisp-harness version
```

`version` prints the product version from `VERSION` and the Git commit ID
injected by the wrapper/build scripts (`git describe --tags --always --dirty`),
for example `ailisp-harness 0.3.1 (commit 65af6fd)`.

Create `profile-deepseek.sexp` (never put API keys in a profile):

```lisp
(:id "local"
 :session-directory "/tmp/ailisp-harness-sessions/"
 :plugin-bundles (:core-base :core-orchestration)
 :start-plugins t
 :plugins
 ((:id :core/builtin-tools
   :plugin :core/builtin-tools
   :config (:auto-register-p t))
  (:id :provider/deepseek
   :plugin :provider/deepseek
   :config (:provider-id :deepseek
            :model "deepseek-chat"
            :credential-env "DEEPSEEK_API_KEY")))
 :provider-id :deepseek
 :model "deepseek-chat"
 :system-prompt "You are a concise assistant."
 :max-turns 24)
```

Run a one-shot prompt or interactive chat:

```sh
export DEEPSEEK_API_KEY="sk-..."
./scripts/ailisp-harness --profile profile-deepseek.sexp run "Introduce yourself."
./scripts/ailisp-harness --profile profile-deepseek.sexp chat --session chat-1
./scripts/ailisp-harness --profile profile-deepseek.sexp chat --continue
```

Each `run`/`chat` turn is appended to the durable session; `--continue`
resumes the most recently active session and `--session ID` resumes a specific
one, preserving prior user/assistant/tool context across processes.

Query provider-supported models:

```sh
./scripts/ailisp-harness --profile profile-deepseek.sexp models deepseek
./scripts/ailisp-harness --profile profile-deepseek.sexp models deepseek --refresh --json
```

`models` uses the configured capability catalog by default and tries the
provider's `/models` endpoint when a credential is available; `--offline` keeps
catalog-only output and `--refresh` requires a successful remote query.

For an OpenAI-compatible endpoint, use a `:provider/openai-compatible` plugin row
with `:base-url`/`:endpoint` and the `OPENAI_API_KEY` credential environment
variable. New profiles use `:plugin-bundles` and `:plugins` rows; legacy flat
composition fields load with deprecation migration diagnostics. See the
[User guide](docs/user-guide.md) and [Configuration](docs/configuration.md) for
the full CLI and profile reference.
Build a standalone executable with:

```sh
./scripts/build-executable.sh /tmp/ailisp-harness
/tmp/ailisp-harness version
```

## User file locations (XDG and legacy default)

Per-user runtime files support the XDG Base Directory Specification and the
legacy default `$HOME/.ailisp-harness/` directory. Explicit CLI options and
profile paths always take precedence. Default paths resolve in this order:

1. a valid absolute `XDG_*_HOME` environment value selects the XDG location;
2. otherwise, an existing `$HOME/.ailisp-harness/` directory is used;
3. otherwise, the XDG specification fallback under `$HOME` applies.

| Purpose | Environment variable | XDG fallback | AILisp Harness contents |
| --- | --- | --- | --- |
| Configuration | `XDG_CONFIG_HOME` | `~/.config` | `ailisp-harness/skills/`, `ailisp-harness/workflows/`, and `ailisp-harness/profile.sexp` |
| Data | `XDG_DATA_HOME` | `~/.local/share` | `ailisp-harness/plugins/` default plugin store |
| State | `XDG_STATE_HOME` | `~/.local/state` | `ailisp-harness/sessions/` (default session store), `ailisp-harness/attachments/` (default attachment store), and `ailisp-harness/subagent-sessions/` (default subagent sessions) |
| Cache | `XDG_CACHE_HOME` | `~/.cache` | `ailisp-harness/artifacts/` (default artifact/content store directory) |
| Runtime | `XDG_RUNTIME_DIR` | none (unset) | Available through `ailh-platform:xdg-runtime-directory`; no default fallback |

Empty or relative `XDG_*` values are ignored. The legacy default directory
`$HOME/.ailisp-harness/` provides the same contents (`skills/`, `workflows/`,
`plugins/`, `profile.sexp`, `sessions/`, `attachments/`,
`subagent-sessions/`, and `artifacts/`); discovery also scans an existing XDG
location and legacy location together (preferred location first). By default
sessions, subagent sessions, attachments, and artifacts are file-backed in the
resolved state/cache directories; set the corresponding profile/runtime value
to explicit `nil` (for example `:session-directory nil` or
`:attachment-directory nil`) to select memory-only storage. Explicit
`:headless` profile paths (`:session-directory`, plugin row `:config` values such
as `:skill-directories`/`:workflow-directories`, legacy `:plugin-directory`, etc.)
and explicit `--profile FILE` always take precedence.

Default profile discovery is opt-in and never changes the existing no-profile
CLI behavior unless enabled: pass `--discover-profile` or set
`AILISP_HARNESS_DISCOVER_PROFILE=1`. Discovery looks for
`$XDG_CONFIG_HOME/ailisp-harness/profile.sexp` or
`$HOME/.ailisp-harness/profile.sexp` (and the XDG fallback
`~/.config/ailisp-harness/profile.sexp`) when `--profile` is omitted and the
file exists; a missing file keeps the no-profile path unchanged, while an
existing invalid file fails with exit code 4. Use `--profile` together with
discovery to keep explicit-file precedence.

Start from the generic secret-free template:

```sh
mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/ailisp-harness"
cp examples/profiles/profile.sexp.example \
   "${XDG_CONFIG_HOME:-$HOME/.config}/ailisp-harness/profile.sexp"
# Or use the legacy default location:
# mkdir -p "$HOME/.ailisp-harness"
# cp examples/profiles/profile.sexp.example "$HOME/.ailisp-harness/profile.sexp"
# Edit /path/to/... placeholders and uncomment one provider example.
```

See [Configuration](docs/configuration.md) and the
[User guide](docs/user-guide.md).

## End-to-end workflows

### 1. Session lifecycle

```sh
# Create, run, inspect, export, fork, replay, and delete a durable session.
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions create demo \
  --title "AAPL analysis" --metadata owner=me
./scripts/ailisp-harness --profile profile-deepseek.sexp run --session-id demo \
  --json --stream "Summarize AAPL fundamentals."
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions list
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions projection demo \
  --with-messages --with-trace
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions export demo \
  --format markdown --output demo.md
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions fork demo demo-fork \
  --title "What-if"
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions replay demo
./scripts/ailisp-harness --profile profile-deepseek.sexp chat --session demo
./scripts/ailisp-harness --profile profile-deepseek.sexp run --continue "Follow up."
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions delete demo-fork
```

### 2. Guarded tools, permissions, and approvals

```sh
./scripts/ailisp-harness --profile profile-deepseek.sexp \
  --permission-mode workspace-write --approval-policy ask --add-dir /data \
  run "Inspect the workspace and summarize risks."
```

Use `--permission-mode read-only|workspace-write|danger-full-access` and
`--approval-policy ask|never`. High-risk tools (such as `bash`) prompt on an
interactive terminal; non-interactive runs auto-deny and fail closed. Attach
bounded text/images/files with `--attach`, `--image`, or `--file`.

### 3. Market-data MCP health check (no LLM calls)

Start from the secret-free template and point the `:core/mcp` row `:COMMAND` at
your installed MCP server or local wrapper:

```sh
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/ailisp-harness"
mkdir -p "$config_dir"
cp examples/profiles/market-mcp.sexp.example "$config_dir/market-mcp.sexp"
# Edit /path/to/... placeholders and :COMMAND; never put secrets in the profile.

./scripts/check-market-mcp.sh --profile "$config_dir/market-mcp.sexp"

# Optional one-shot read-only tool probe through the guarded tool pipeline:
./scripts/check-market-mcp.sh \
  --profile "$config_dir/market-mcp.sexp" \
  --server market-data --call-tool quote --arguments '{"symbol":"AAPL"}'
```

This runs only the profile's configured MCP servers, needs no provider API key,
and reports server readiness plus discovered/filtered tools. Exit codes: `0`
healthy, `1` unhealthy or configuration error, `2` usage. The wrapper example
is `examples/market-data-mcp/market-data-mcp-wrapper.sh.example` (copy it to a
private location, make it executable, and set `AILISP_HARNESS_MARKET_MCP_COMMAND`).
Validate the MCP before real model calls; see
[Acceptance guide](docs/acceptance.md) for output fields and skip/failure rules.

### 4. Optional live acceptance (opt-in, may incur API charges)

```sh
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/ailisp-harness"
mkdir -p "$config_dir"
cp examples/profiles/live-acceptance-deepseek.sexp.example "$config_dir/live-acceptance.sexp"
# Edit workspace/session/MCP paths; never add API keys to the profile.

export DEEPSEEK_API_KEY="sk-..."
export AILISP_HARNESS_LIVE_E2E=1
export AILISP_HARNESS_LIVE_PROVIDER=deepseek
export AILISP_HARNESS_LIVE_PROFILE="${XDG_CONFIG_HOME:-$HOME/.config}/ailisp-harness/live-acceptance.sexp"

# Validate profile/MCP setup and print the cost warning only:
./scripts/check-live-acceptance.sh --dry-run

# After reviewing the warning and provider pricing, make the live call:
AILISP_HARNESS_LIVE_OUTPUT_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/ailisp-harness/live-acceptance-results" \
  ./scripts/check-live-acceptance.sh \
  --price-input-per-million 0.27 \
  --price-output-per-million 1.10 \
  --price-currency USD
```

Use `AILISP_HARNESS_LIVE_PROVIDER=openai` with the OpenAI template. Missing opt-in
gates print `SKIP:` and exit 0 without network calls. The script prints a
token/cost warning, caps turns/output tokens, optionally computes a local cost
estimate from user-supplied prices (not a provider invoice), and verifies the
final answer, NDJSON events, durable session, and MCP tool result. It is never
part of `scripts/check.sh`; see [Acceptance guide](docs/acceptance.md) for all
skip conditions, options, and outputs.

### 5. Emacs and protocol interfaces

- Emacs interface: `emacs/ailisp-harness.el` provides protocol-backed inspection
  and approval buffers over the public application service/protocol client
  boundary; see [User guide](docs/user-guide.md).
- Control services: `serve` (stdio control), `serve socket`, `serve acp`,
  `serve sdk`; connect over loopback with `remote ...` when needed. CLI
  `inspect plugin-tree|plugin-composition|service-providers|waiting-reasons|effective-config|health`
  and `diagnostics` expose bootstrap-host composition, health, and deprecation
  warnings/migration guidance for legacy profile, plugin-directory, and
  runtime-capability-plugin inputs; new profiles can start from
  `examples/profiles/plugin-tree.sexp.example`. Durable sessions record their
  effective plugin composition (plugin IDs/versions/service providers/contract
  versions) in `:plugin-composition` metadata; replay/fork/export/import
  validate or migrate it and fail clearly on incompatible composition. Emacs default bridge calls can
  install a bootstrap host with
  `ailh-protocols:protocol-install-bootstrap-host`.
- Details and limitations: [Architecture](docs/architecture.md),
  [Configuration](docs/configuration.md), and
  [Observability](docs/observability.md).

### 6. Equity research with web and market-data MCP

`examples/profiles/equity-research.sexp.example` combines a tool-capable LLM
provider, `web_search`/`web_fetch` (Tavily), and a read-only market-data MCP
server, with the bundled `equity-research` skill. It enables outbound network,
raises the turn/context budgets through core plugin rows, disables write/shell
tools, and keeps only read-only MCP tools with trading/order patterns denied.

```sh
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/ailisp-harness"
mkdir -p "$config_dir/skills"
cp examples/profiles/equity-research.sexp.example "$config_dir/profile.sexp"
cp -R examples/skills/equity-research "$config_dir/skills/"
# Edit /path/to/... placeholders and the market-data MCP command.

export DEEPSEEK_API_KEY="sk-..."
export TAVILY_API_KEY="..."
./scripts/ailisp-harness --discover-profile run --stream \
  "分析 GOOGL 的基本面、资金面、消息面，给出结论、关键数据和来源链接"
```

The agent loads the `equity-research` skill, queries read-only market-data
tools, uses web search/fetch for news and primary sources (HTML pages are
converted to Markdown and PDF filings extracted to text, with raw responses kept
as artifacts), and must cite sources
and dates while separating facts, inferences, and risks. The skill ends every
report with a research-only/not-investment-advice disclaimer. Validate the MCP
entry first with `./scripts/check-market-mcp.sh --profile "$config_dir/profile.sexp"`;
adjust the `:core/mcp` row `:ALLOW-TOOLS`/`:DENY-TOOLS` to the server's read-only tool names. Use
`--session-id ID` or `--continue` for follow-up questions, and never put API
keys in the profile or wrapper file.

## Development and quality gates

```sh
./scripts/run-tests.sh          # FiveAM suite (includes acceptance/live/market-MCP suites)
./scripts/check-acceptance.sh   # Focused E2E acceptance suite
./scripts/check-emacs.sh        # Emacs byte-compile + ERT
./scripts/bench.sh              # Deterministic benchmark/stability gate
./scripts/check-coverage.sh     # SBCL sb-cover LCOV gate (default minimum 40%)
./scripts/check-release.sh      # Reproducible release + executable smoke
./scripts/check-docs.sh         # README structure/code/link consistency
./scripts/check.sh              # Full quality gate
```

Current baseline: `./scripts/check.sh` passes with zero compiler warnings and
32734 FiveAM checks (32732 pass, 2 opt-in live-provider skips, 0 fail), 7 Emacs ERT tests, coverage gate (67.7%), benchmark/stability, and reproducible release checks. The suite includes focused acceptance, live-acceptance,
market-MCP health, docs consistency, repository compliance, property,
portability, stress, M32–M35, security review, lifecycle fault-injection,
performance caching, and AP6-05 consolidated compliance checks. Test reports are
written to `build/reports/` and coverage reports to `coverage/`; CI uploads them
as `test-reports` and `coverage-report` artifacts.
Details: [Performance](docs/performance.md) and
[Release notes](docs/release-notes.md).

Keep `README.md` synchronized with the detailed documentation whenever
user-facing CLI, profile, script, workflow, or documentation behavior changes.

## Project layout

```text
ailisp-harness/
├── src/                 # Capability modules organized by ASDF system
├── t/                   # Module-organized FiveAM suites, support, fixtures, property/portability/stress
├── docs/                # Detailed guides, architecture, acceptance, performance, RFCs
│   └── rfcs/            # RFC-0001–RFC-0018 + glossary
├── examples/            # Usage examples grouped by kind
│   ├── market-data-mcp/ # Local credential wrapper example
│   ├── plugins/hello/   # Reference plugin (`ailh-plugin-hello`)
│   ├── profiles/        # Safe profile templates (plugin-tree, equity research, MCP, live)
│   └── skills/          # Copyable skill directories (equity-research)
├── templates/           # Contributor module scaffolding (`new-module`)
├── scripts/             # CLI wrapper, quality gates, live/MCP helpers
├── emacs/               # Emacs interface and ERT tests
├── ailh.asd             # Product entry point + sibling system loader
├── ailh-*.asd           # Capability and product ASDF systems
├── ailh-plugin-hello.asd
├── ailh-tests.asd
├── CHANGELOG.md         # Release history (Keep a Changelog)
├── CONTRIBUTING.md      # Contribution workflow and validation gates
├── CODE_OF_CONDUCT.md   # Community conduct policy
├── LICENSE              # GNU Affero General Public License v3.0 only
└── .editorconfig        # Shared editor defaults
```

## Documentation

| Document | Contents |
| --- | --- |
| [Developer guide](docs/developer-guide.md) | Repository layout, architecture boundaries, development workflow, tests, and contribution checklist |
| [Naming exceptions](docs/naming-exceptions.md) | Recorded RFC-0000 naming exceptions for wire identifiers, generated accessors, and internal prefixes |
| [Contributing guide](CONTRIBUTING.md) | Contribution workflow, coding rules, validation gates, and license terms |
| [Changelog](CHANGELOG.md) | Notable project changes and release history |
| [User guide](docs/user-guide.md) | CLI, profile reference, Lisp API, workflows, limits |
| [Architecture](docs/architecture.md) | Current layers, module responsibilities, boundaries, contracts, package map, and subsystem reference |
| [Security review and threat model](docs/security-review.md) | AP6-03 assets, trust boundaries, protected services, plugin trust, manifest safety, redaction, profile overrides, and tool/execution boundaries |
| [Architecture history](docs/architecture-history.md) | Historical M0–M35 milestone notes and R1–R6 refactoring/cleanup logs |
| [All-Plugin Architecture Roadmap](docs/all-plugin-architecture-roadmap.md) | AP0–AP6 architecture migration delivery record and exit gates |
| [All-Plugin System Inventory](docs/all-plugin-system-inventory.md) | System/package roles, service contracts, and compatibility boundaries |
| [All-Plugin Compatibility Matrix](docs/all-plugin-compatibility-matrix.md) | Frozen compatibility/adaptation decisions and migration policy |
| [RFC-0001–RFC-0006 core status](docs/rfc-0001-0006-core-status.md) | Current code audit: implemented core, partial and deferred RFC areas |
| [Persistence backends](docs/persistence-backends.md) | Optional SQLite/PostgreSQL storage plan |
| [Architecture decisions](docs/architecture-decisions.md) | Design rationale and trade-offs |
| [Acceptance guide](docs/acceptance.md) | Automated/manual acceptance, MCP health, live acceptance |
| [Performance and stability](docs/performance.md) | Benchmark workloads, invariants, and baseline |
| [Error codes](docs/error-codes.md) | Control/CLI/provider error and exit-code reference |
| [Observability](docs/observability.md) | Projections, diagnostics, OTLP export |
| [JSON events](docs/json-events.md) | Headless NDJSON event schema |
| [Release notes](docs/release-notes.md) | Release history and known changes |
| [Roadmap](docs/roadmap.md) | Completed milestones and next work |
| [RFC index](docs/rfcs/README.md) | RFC-0001–RFC-0018 |
| [RFC glossary](docs/rfcs/glossary.md) | Canonical RFC terminology |
| [Development rules](AGENTS.md) | Coding-agent development rules |

## Key limitations

- External `curl` is required for concrete provider HTTP/SSE transport; only
  DeepSeek Messages and OpenAI-compatible chat completions are implemented.
- In-process tool handlers retain host Lisp privileges; OS sandboxing applies to
  wrapped child processes and is best-effort/fail-closed by platform. Browser/
  computer-use adapters are disabled by default and require trusted adapters;
  PTY/terminal support is SBCL/POSIX-specific; `run_code` uses configured local
  language executables with no live tool bridge.
- MCP HTTP server-initiated callbacks are unsupported/fail closed; notifications
  are read/ping-poll only; OAuth is configured-token/environment only; LSP is
  stdio/UTF-16 with no push diagnostics or workspace file create/rename/delete.
- The legacy single-factory workflow API remains sequential; M35 adds
  versioned DAG workflows (branching, bounded parallel waves, retries, timers,
  signals, approvals, compensation), and RFC-0005 adds in-process agent groups,
  unified coordination strategies, result aggregation/conflict resolution, and
  versioned shared blackboards. Agent/coordinator selection evaluates Security
  Manager policies and execution-budget feedback (including the execution usage
  ledger), group/blackboard/coordination-run state is durable through session
  extension events with projection/restore and crash-interruption detection,
  and capabilities have an issue/validate/delegate/revoke/expire lifecycle with
  backend-level usage budgets. Distributed/multi-process coordination/
  blackboards, shared/remote execution ledgers, OS-enforced quotas, and signed
  remote capabilities remain deferred. Background jobs/plan/goal state have
  in-memory or advisory limits; managed subagents provide async waits but rely
  on the configured session backend.
- This early version focuses on session-level chat: cross-session memory,
  long-term project management, and personal knowledge bases are not implemented
  (planned for RFC-0007 / M36). RFC-0001–RFC-0006 core paths are implemented
  with partial/deferred areas such as per-request tool-choice control,
  Anthropic/Gemini adapters, distributed/multi-process coordination, shared
  execution ledgers, signed remote capabilities, container/remote-worker
  backends, and relational persistence; see the
  [RFC core status](docs/rfc-0001-0006-core-status.md).
- Local auth is a single-user bearer token; there is no TLS, multi-user
  authorization, or Web Remote API (ACP/SDK adapters are local stdio only).
- Legacy flat profile composition keys, plugin-directory discovery, and
  `runtime-capability-plugin` remain accepted through compatibility adapters
  with warning-only deprecation diagnostics; removal requires the documented
  AP5-04 conditions (ADR, compatibility-matrix update, versioned breaking
  change, migration guide, and elapsed migration window).
- Live acceptance is opt-in, needs user credentials and a user-configured
  market-data MCP; no vendor market-data adapter is bundled, and price estimates
  are local estimates rather than provider invoices. Never put secrets in
  profiles.

See [Architecture](docs/architecture.md) and [User guide](docs/user-guide.md)
for the complete limitations and configuration reference.

## License

Copyright (C) 2026 AILisp Harness contributors.

AILisp Harness is licensed under the GNU Affero General Public License v3.0
only. See [LICENSE](LICENSE) for the complete license text.
