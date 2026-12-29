# AILisp Harness

A Lisp-native AI Agent Harness built with Common Lisp and SBCL. It provides a
small plugin-based runtime kernel, provider-independent model gateway, guarded
tool execution, durable sessions, and an extensible agent runtime — not a thin
wrapper around an LLM API.

## Current status

Version `0.7.0` (see [CHANGELOG.md](CHANGELOG.md) and
[Release notes](docs/release-notes.md)). The runtime uses the All-Plugin
architecture: a capability-free bootstrap host composes layered profiles into a
service-driven plugin tree, and built-in core plugins and extension plugins
connect through versioned kernel service contracts. See
[Architecture](docs/architecture.md) for layers, modules, and invariants.

## Product scope

This is an early-version personal Agent platform focused on session-level chat.
Context is a core plugin service, while Session is the sole business persistence
core: durable messages, turns, tool calls, trace/history, recovery,
projections, fork/export/replay, and fixtures. Cross-session memory and
knowledge (RFC-0013) and the Lisp-native definition DSL (RFC-0014) are provided
by the L2 `ailh-memory` and L3 `ailh-dsl` modules alongside the session core.

The frozen kernel/plugin/service/event/composition baseline (RFC-0002–RFC-0005
and RFC-0008), RFC-0006 Model Gateway/provider protocol, the
RFC-0007/0009/0010 Run Manager, Agent Runtime/Context, and
Session/Workspace/Task/Artifact domains, RFC-0011 multi-agent orchestration,
RFC-0012 execution backend/isolation boundaries, RFC-0013 memory and
knowledge, RFC-0014 Lisp-native DSL and definition versioning, RFC-0015
persistence substrate (memory/file/PostgreSQL/SQLite providers, domain
codecs/snapshots, and durable outbox delivery), RFC-0021 workflow planning and
durable execution, RFC-0022 skills/tool discovery/marketplace, and the
RFC-0023 identity/authorization/trust substrate (0.6.0 identity/trust scope)
are Refactored. Remaining RFCs and hardening scope are tracked by completion
status in the [Roadmap](docs/roadmap.md).

## Highlights

- **Lisp-native runtime:** CLOS generic functions, conditions/restarts, macros,
  ASDF systems, REPL-first development, and the RFC-0014 declarative definition
  DSL (`ailh-dsl`) with compile-time validation, versioned registry,
  dependency resolution, activation/rollback, and immutable snapshots.
- **Small plugin kernel:** manifests and lifecycle, dependencies, scopes,
  effects/services, typed events, layered configuration, and transactional
  start/stop/replace.
- **Provider-independent model gateway:** DeepSeek, OpenAI-compatible, Anthropic,
  and Gemini provider plugins, native block streaming, retries/timeouts/cancellation, capability
  catalogs, routing/fallback, and token/cost telemetry.
- **Agent runtime and orchestration:** RFC-0007 Run Manager lifecycle,
  RFC-0009 immutable Agent Definition/Context Snapshot runtime, RFC-0010
  Session/Workspace/Task/Artifact domains, event-sourced conversations, bounded
  loops, context governance/compaction, tools, skills, plans, background jobs,
  workflows, subagents, and collaboration.
- **Guarded execution and integrations:** built-in filesystem/search/shell/web
  tools, permissions/approvals, fail-closed sandbox policy, MCP/LSP, multimodal
  attachments, terminal/`run_code`, browser/computer-use adapter protocols,
  and git worktrees.
- **Durable sessions and interfaces:** file-backed event sessions with
  projection/recovery/fork/export/replay, replaceable memory/file/PostgreSQL/
  SQLite persistence providers with owning-domain codecs and durable outbox
  delivery, CLI/TUI (Clingon-based command and option parsing), Emacs
  interface, control protocol, ACP/SDK adapters, diagnostics, and OTLP export.
- **Identity and trust substrate:** `ailh-identity` principals, agent/workload
  identities, credential references, tenant isolation, delegation/trust/
  federation, and fail-closed `ailh-security` policy integration with
  append-only security audit logs.

## Requirements

- [SBCL](https://www.sbcl.org/) (tested with 2.6.11)
- ASDF (bundled with SBCL; tested with 3.3.1)
- [Qlot](https://github.com/fukamachi/qlot) (tested with 1.8.7) for
  project-local Quicklisp dependencies (Clingon CLI parser and FiveAM tests)
- Git, `curl` (default `/usr/bin/curl`), `shasum` or `sha256sum`
- Optional: GNU `tar` (`gtar`), Emacs (byte-compile/ERT checks), and macOS
  `security` (Keychain helper used by the market-data wrapper example)

Dependencies are declared in [qlfile](qlfile), locked in
[qlfile.lock](qlfile.lock), and installed under `.qlot/` by `qlot install`.
Systems are loaded directly from this repository's `.asd` files.

## Quick start

Install dependencies and load the product system:

```sh
qlot install
qlot exec sbcl --noinform --non-interactive \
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
for example `ailisp-harness 0.7.0 (commit d7dda7c)`.

Create `profile-deepseek.sexp` (never put API keys in a profile):

```lisp
(:id "local"
 :version "1.0.0"
 :configuration
 (:session-directory "/tmp/ailisp-harness-sessions/"
  :start-plugins t
  :provider-id :deepseek
  :model "deepseek-chat"
  :system-prompt "You are a concise assistant."
  :max-turns 24)
 :bundles (:core-base :core-orchestration)
 :plugins
 ((:id :core/builtin-tools
   :plugin :core/builtin-tools
   :config (:auto-register-p t))
  (:id :provider/deepseek
   :plugin :provider/deepseek
   :config (:provider-id :deepseek
            :model "deepseek-chat"
            :credential-env "DEEPSEEK_API_KEY"))))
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
variable. Profiles compose capabilities through canonical `:configuration`, `:bundles`, and
`:plugins` sections; flat runtime capability fields are not part of the profile schema.
See the [User guide](docs/user-guide.md) and
[Configuration](docs/configuration.md) for the full CLI and profile reference.
Build a standalone executable with:

```sh
./scripts/build-executable.sh /tmp/ailisp-harness
/tmp/ailisp-harness version
```

## User file locations (default directory and XDG support)

Per-user runtime files default to `$HOME/.ailisp-harness/`. The XDG Base
Directory Specification is still supported: when a valid absolute `XDG_*_HOME`
environment value is set, `$XDG_*_HOME/ailisp-harness/` is used instead.
Explicit CLI options and profile paths always take precedence. Default paths
resolve in this order:

1. a valid absolute `XDG_*_HOME` environment value selects the XDG location;
2. otherwise, `$HOME/.ailisp-harness/` is the default directory.

| Purpose | Environment variable | XDG location | AILisp Harness contents |
| --- | --- | --- | --- |
| Configuration | `XDG_CONFIG_HOME` | `$XDG_CONFIG_HOME/ailisp-harness/` | `skills/`, `workflows/`, and `profile.sexp` |
| Data | `XDG_DATA_HOME` | `$XDG_DATA_HOME/ailisp-harness/` | `plugins/` default plugin store |
| State | `XDG_STATE_HOME` | `$XDG_STATE_HOME/ailisp-harness/` | `sessions/` (default session store), `attachments/` (default attachment store), and `subagent-sessions/` (default subagent sessions) |
| Cache | `XDG_CACHE_HOME` | `$XDG_CACHE_HOME/ailisp-harness/` | `artifacts/` (default artifact/content store directory) |
| Runtime | `XDG_RUNTIME_DIR` | runtime directory | Available through `ailh-platform:xdg-runtime-directory`; no default fallback |

The default directory `$HOME/.ailisp-harness/` provides the same contents
(`skills/`, `workflows/`, `plugins/`, `profile.sexp`, `sessions/`,
`attachments/`, `subagent-sessions/`, and `artifacts/`). Empty or relative
`XDG_*` values are ignored. Existing XDG fallback locations
(`~/.config/ailisp-harness/`, `~/.local/share/ailisp-harness/`,
`~/.local/state/ailisp-harness/`, and `~/.cache/ailisp-harness/`) are still
scanned alongside the default directory for discovery, with the preferred
location first. By default sessions, subagent sessions, attachments, and
artifacts are file-backed in the resolved directories; set the corresponding
profile/runtime value to explicit `nil` (for example `:session-directory nil`
or `:attachment-directory nil`) to select memory-only storage. Explicit
`:headless` profile paths (`:session-directory`, plugin row `:config` values
such as `:skill-directories`/`:workflow-directories`, `--plugin-dir`, etc.) and
explicit `--profile FILE` always take precedence.

Default profile discovery is opt-in and never changes the existing no-profile
CLI behavior unless enabled: pass `--discover-profile` or set
`AILISP_HARNESS_DISCOVER_PROFILE=1`. Discovery looks for
`$XDG_CONFIG_HOME/ailisp-harness/profile.sexp` when `XDG_CONFIG_HOME` is set,
otherwise `$HOME/.ailisp-harness/profile.sexp`, and also scans the XDG fallback
`~/.config/ailisp-harness/profile.sexp`, when `--profile` is omitted and the
file exists; a missing file keeps the no-profile path unchanged, while an
existing invalid file fails with exit code 4. Use `--profile` together with
discovery to keep explicit-file precedence.

Start from the secret-free plugin-row template:

```sh
mkdir -p "$HOME/.ailisp-harness"
cp examples/profiles/profile.sexp.example "$HOME/.ailisp-harness/profile.sexp"
# When XDG_CONFIG_HOME is set, the profile is discovered from
# "$XDG_CONFIG_HOME/ailisp-harness/profile.sexp" instead.
# Edit /path/to/... placeholders and export the provider credential environment variable.
```

See [Configuration](docs/configuration.md) and the
[User guide](docs/user-guide.md).

## End-to-end workflows

### 1. Session lifecycle

```sh
# Create, run, inspect, export, fork, replay, and delete a durable session.
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions create demo \
  --title "AAPL analysis" --metadata owner=me
./scripts/ailisp-harness --profile profile-deepseek.sexp run --session demo \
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
config_dir="$HOME/.ailisp-harness"  # or "$XDG_CONFIG_HOME/ailisp-harness" when set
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
config_dir="$HOME/.ailisp-harness"  # or "$XDG_CONFIG_HOME/ailisp-harness" when set
mkdir -p "$config_dir"
cp examples/profiles/live-acceptance-deepseek.sexp.example "$config_dir/live-acceptance.sexp"
# Edit workspace/session/MCP paths; never add API keys to the profile.

export DEEPSEEK_API_KEY="sk-..."
export AILISP_HARNESS_LIVE_E2E=1
export AILISP_HARNESS_LIVE_PROVIDER=deepseek
export AILISP_HARNESS_LIVE_PROFILE="$config_dir/live-acceptance.sexp"

# Validate profile/MCP setup and print the cost warning only:
./scripts/check-live-acceptance.sh --dry-run

# After reviewing the warning and provider pricing, make the live call:
AILISP_HARNESS_LIVE_OUTPUT_DIR="$HOME/.ailisp-harness/live-acceptance-results" \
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
  `inspect plugin-tree|plugin-composition|composition|lock-manifest|service-providers|waiting-reasons|effective-config|health`
  and `diagnostics` expose bootstrap-host composition and health; profiles use
  `:configuration`/`:bundles`/`:plugins` sections such as
  `examples/profiles/profile.sexp.example`. Durable sessions record their
  effective plugin composition (plugin IDs/versions/service providers/contract
  versions) in `:plugin-composition` metadata; replay/fork/export/import
  validate it and fail clearly on incompatible composition. Emacs default bridge calls can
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
config_dir="$HOME/.ailisp-harness"  # or "$XDG_CONFIG_HOME/ailisp-harness" when set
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
`--session ID` or `--continue` for follow-up questions, and never put API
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

Current baseline: `./scripts/check.sh` passes with zero compiler warnings,
FiveAM tests, Emacs ERT tests, coverage gate, benchmark/stability, and
reproducible release checks. The suite includes focused acceptance,
live-acceptance, market-MCP health, docs consistency, repository compliance,
property, portability, stress, security review, lifecycle fault-injection,
performance caching, and All-Plugin compliance checks. Test reports are written
to `build/reports/` and coverage reports to `coverage/`; CI uploads them as
`test-reports` and `coverage-report` artifacts.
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
│   └── rfcs/            # RFC-0001–RFC-0030 + glossary
├── examples/            # Usage examples grouped by kind
│   ├── market-data-mcp/ # Local credential wrapper example
│   ├── mini-app/        # Standalone minimal-kernel application example
│   ├── mini-agent/      # Custom agent example on kernel/foundation/LLM
│   ├── mini-harness/    # Programmatic bootstrap-host example
│   ├── mini-harness-profile/ # Profile-driven harness variant example
│   ├── plugins/hello/   # Reference plugin (`ailh-plugin-hello`)
│   ├── profiles/        # Safe profile templates (plugin-tree, equity research, MCP, live)
│   └── skills/          # Copyable skill directories (equity-research)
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
| [Security review and threat model](docs/security-review.md) | Assets, trust boundaries, protected services, plugin trust, manifest safety, redaction, profile overrides, and tool/execution boundaries |
| [All-Plugin System Inventory](docs/all-plugin-system-inventory.md) | System/package roles and service contracts |
| [Service contract inventory](docs/service-contract-inventory.md) | Service IDs, contract versions, providers, and consumer rules |
| [Orchestration export map](docs/orchestration-export-map.md) | Orchestration/workflow/skills and orchestration-runtime module ownership and export budgets |
| [All-Plugin Compatibility Matrix](docs/all-plugin-compatibility-matrix.md) | Architecture surface contracts and compatibility rules |
| [Persistence backends](docs/persistence-backends.md) | Replaceable PostgreSQL and SQLite persistence provider plugins |
| [Architecture decisions](docs/architecture-decisions.md) | Design rationale and trade-offs |
| [Acceptance guide](docs/acceptance.md) | Automated/manual acceptance, MCP health, live acceptance |
| [Performance and stability](docs/performance.md) | Benchmark workloads, invariants, and baseline |
| [Error codes](docs/error-codes.md) | Control/CLI/provider error and exit-code reference |
| [Observability](docs/observability.md) | Projections, diagnostics, OTLP export |
| [JSON events](docs/json-events.md) | Headless NDJSON event schema |
| [Release notes](docs/release-notes.md) | Release history and known changes |
| [Roadmap](docs/roadmap.md) | Long-term roadmap and future RFC modules |
| [RFC index](docs/rfcs/README.md) | RFC-0001–RFC-0030 |
| [RFC glossary](docs/rfcs/glossary.md) | Canonical RFC terminology |
| [Development rules](AGENTS.md) | Coding-agent development rules |

## Key limitations

- Concrete provider HTTP uses external `curl`; DeepSeek Messages and
  OpenAI-compatible chat completions are implemented. In-process tool handlers
  retain host Lisp privileges, while OS sandboxing wraps child processes on a
  best-effort, fail-closed basis. Browser/computer-use adapters are disabled by
  default; PTY/terminal support is SBCL/POSIX-specific, and `run_code` has no
  live tool bridge.
- MCP callbacks and notifications are bounded/synchronous; OAuth uses configured
  endpoints and environment references without browser PKCE or persistent token
  storage. LSP is stdio/UTF-16 without push diagnostics or workspace file
  create/rename/delete.
- Orchestration plans/goals and job scheduling have in-process/advisory limits;
  subagents and collaboration use the configured session backend but no
  distributed broker or shared persistent blackboard. Sequential workflows and
  versioned DAG workflows coexist; workflow files cannot define custom Lisp
  output parsers.
- Sessions assume a single writer process and linear search; control is a
  single-user loopback token protocol without TLS or multi-user authorization;
  OTLP export is synchronous HTTP JSON. Cross-session memory and other future
  RFC domains are not implemented (see [Roadmap](docs/roadmap.md)).
- Profiles are trusted operator files using `:configuration`/`:bundles`/`:plugins`
  sections and credential references only. Live acceptance is opt-in and requires user
  credentials and a user-configured market-data MCP; local price estimates are
  not provider invoices.

See [Architecture](docs/architecture.md) and [User guide](docs/user-guide.md)
for the complete limitations and configuration reference.

## License

Copyright (C) 2026 AILisp Harness contributors.

AILisp Harness is licensed under the GNU Affero General Public License v3.0
only. See [LICENSE](LICENSE) for the complete license text.
