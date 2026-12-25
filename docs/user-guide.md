# AILisp Harness Function List and Usage Guide

This article is intended for ordinary users and developers who are accessing for the first time. Based on AILisp Harness `0.3.1` and its All-Plugin architecture, it organizes available functions, CLI/Emacs usage, configuration methods, Lisp API entries, and known limitations.

> Runtime environment: SBCL (currently verified 2.6.11), ASDF, `curl`. Testing requires Quicklisp + FiveAM; Emacs interface optional. Projects do not modify global Emacs/SBCL configuration.

## Product positioning and architecture

The current early version is **Personal Agent Platform for Session Level Chat**, built on the All-Plugin architecture:

- **Bootstrap host and plugin tree:** the capability-free bootstrap host (`ailh-boot`) creates the kernel/context/plugin catalog, resolves layered profiles into an effective plugin tree, boots and shuts down the tree, and launches host modes. Kernel/platform/foundation and protocol libraries remain non-plugin infrastructure; replaceable capabilities are provided by built-in core plugins and extension/provider plugins through kernel service contracts.
- **Session is the only persistent business core**: messages, rounds, tool calls/results, Trace/status, token usage, compression events, historical projection, recovery, fork/export/playback, and fixtures are stored in the persistence session of `ailh-session` in an event-sourced manner (default memory/file backend).
- **Context is provided by core plugins**: prompt assembly, workspace instructions, token budget, context governance/compression, artifact/content storage, and context controller/governor are core plugin services. Pure context logic lives in `ailh-context` over the agent runtime protocol; shared content contracts, artifacts, content stores, spill policy, and attachments live in `ailh-content`; the agent-side bridge (`ailh-context-bridge`) owns the governor and concrete event/log integration. Context consumes session history but is not a second set of persistence business models.
- **Current focus**: manage sessions, messages, recovery, and history well.
- **Future capabilities**: cross-session memory, long-term project management, personal knowledge bases, and the other future RFC modules are not implemented yet; persistence infrastructure (state warehouse, checkpoint, outbox/inbox, idempotency, reconciliation, lease, recovery) is optional runtime support, not a new business persistence core.

Implemented core capabilities include the capability-free bootstrap host and core plugin catalog/tree, kernel/context/services/typed events/configuration/introspection, provider-independent model gateway with DeepSeek and OpenAI-compatible provider plugins, agent/tools/context/session persistence and replay, security/execution/observability, orchestration/workflow/skills, MCP/LSP integrations, and CLI/control/ACP/SDK/Emacs interfaces. Future RFC modules cover memory/knowledge (RFC-0007), Lisp DSL (RFC-0008), image lifecycle/deployment (RFC-0010/RFC-0012), evaluation/workbench/testing (RFC-0011/RFC-0013/RFC-0014), identity/governance (RFC-0017/RFC-0018), and optional relational persistence.

## 1. Quick start

### 1.1 View CLI help and version

```sh
./scripts/ailisp-harness help
./scripts/ailisp-harness version
```

Output example: `ailisp-harness 0.3.1 (commit 65af6fd)`. The commit ID comes from `git describe --tags --always --dirty` when launched through the wrapper or built executable.

### 1.2 Minimum profile

Profile is a list of safe S-expression properties (no code execution, unknown/duplicate keys rejected, raw secrets prohibited):

```lisp
;; profile.sexp
(:id "local"
 :workspace-root "/path/to/workspace"
 :workspace-directory "/path/to/workspace"
 :session-directory "/tmp/ailisp-harness-sessions/"
 :plugin-bundles (:core-base :core-orchestration)
 :start-plugins t
 :plugins
 ((:id :core/builtin-tools
   :plugin :core/builtin-tools
   :config (:auto-register-p t)))
 :max-turns 24)
```

A secret-free starting point is `examples/profiles/profile.sexp.example`
(complete plugin rows/bundles and provider row example); copy it and replace
the `/path/to/...` placeholders.
Profiles use `:plugin-bundles` plus `:plugins` rows; flat composition fields
are not part of the profile schema.

Use the persistent session directory (you can also use `--session-dir DIR` directly without writing profile):

```sh
./scripts/ailisp-harness --profile profile.sexp sessions create demo --metadata owner=me
./scripts/ailisp-harness --profile profile.sexp sessions list
./scripts/ailisp-harness --profile profile.sexp sessions projection demo --with-messages --with-trace
./scripts/ailisp-harness --profile profile.sexp sessions update demo --title "Quantitative Analysis"
./scripts/ailisp-harness --profile profile.sexp sessions fork demo demo-fork --title "branch"
./scripts/ailisp-harness --profile profile.sexp sessions export demo --format markdown --output demo.md
./scripts/ailisp-harness --profile profile.sexp sessions export demo --format json
./scripts/ailisp-harness --profile profile.sexp sessions replay demo
./scripts/ailisp-harness --profile profile.sexp sessions pick
```

Sessions created through the CLI/control host record the effective plugin
composition in `:PLUGIN-COMPOSITION` metadata (plugin IDs, versions, statuses,
declared service contracts, and effective service providers with contract
versions and protected flags). `replay`, `fork`, `export`, and snapshot
`import` validate and migrate this record: old sessions without it migrate to a
`:LEGACY-UNRECORDED` record (or the current composition when the host supplies
one on fork/import), compatible plugin-version or provider replacements are
reported as non-fatal mismatches, and missing plugins/services or incompatible
major contract versions fail clearly with
`session-plugin-composition-incompatible` (control error code
`:composition-incompatible`). Exported JSON data and control replay results
include `:PLUGIN-COMPOSITION` and `:PLUGIN-COMPOSITION-REPORT`; Markdown export
prints a composition summary. Use `ailisp-harness --profile ... inspect
plugin-composition` to inspect the current host composition.

### 1.3 Configure LLM provider and run

Provider credentials can only be provided through environment variables or named references, not written into the profile:

```lisp
;; profile-deepseek.sexp
(:id "local"
 :workspace-root "/path/to/workspace"
 :workspace-directory "/path/to/workspace"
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

```sh
export DEEPSEEK_API_KEY="sk-..."
./scripts/ailisp-harness --profile profile-deepseek.sexp run "Hello, introduce yourself"
./scripts/ailisp-harness --profile profile-deepseek.sexp chat --session chat-1
./scripts/ailisp-harness --profile profile-deepseek.sexp chat --continue
./scripts/ailisp-harness --profile profile-deepseek.sexp run --json --stream --session-id chat-1 "Continue analysis"
./scripts/ailisp-harness --profile profile-deepseek.sexp run --json - < task.txt
./scripts/ailisp-harness --profile profile-deepseek.sexp run --attach notes.txt "Analysis @notes.txt"
./scripts/ailisp-harness --profile profile-deepseek.sexp context chat-1 --with-instructions
./scripts/ailisp-harness --profile profile-deepseek.sexp model
./scripts/ailisp-harness --profile profile-deepseek.sexp orchestration chat-1
./scripts/ailisp-harness --profile profile-deepseek.sexp skills list
./scripts/ailisp-harness --profile profile-deepseek.sexp skills reload
./scripts/ailisp-harness --profile profile-deepseek.sexp workflows list
./scripts/ailisp-harness --profile profile-deepseek.sexp workflows run flow --input "AAPL" --session chat-1 --run-id r1
./scripts/ailisp-harness --profile profile-deepseek.sexp workflows resume flow r1 --session chat-1
./scripts/ailisp-harness --profile profile-deepseek.sexp workflows status chat-1 --run-id r1
```

Every prompt in `chat` and `run` is appended to the durable session. Use
`--session ID` to resume a specific session or `--continue` to resume the most
recently active durable session; prior user, assistant, and tool messages are
restored into subsequent model requests across CLI invocations.

Enter `/quit`, `:quit`, `:exit` or `quit` into `chat` to exit. OpenAI-compatible services use a `:provider/openai-compatible` plugin row `:config` with `:base-url`/`:endpoint` and `:credential-env "OPENAI_API_KEY"` (the default credential environment variable for that provider).

In the terminal, `run`/`chat` defaults to streaming display of assistant incremental text, tool progress/results, status/token usage and errors; when it is not TTY or `--no-stream`, it falls back to only outputting the final answer. `chat` defaults to a full-screen TUI shell on TTY, `--plain` switches to a line-streamed REPL. In interactive mode, approval/questions will prompt terminal input; non-interactive operation will automatically reject approval, automatically answer and give instructions, and will not hang.

#### 1.3.1 Equity research quick start

`examples/profiles/equity-research.sexp.example` combines a tool-capable LLM
provider, `web_search`/`web_fetch` (Tavily), and a read-only market-data MCP
server with the bundled `equity-research` skill. The profile enables
`:allow-network-p t`, sets `:approval-policy :never`, raises `:max-turns` to 30,
configures `:core/context-budgets`/`:core/context-compaction` plugin rows with a
65536 context window, configures web/MCP/provider behavior in plugin rows,
disables write/shell/browser tools, auto-approves read-only MCP tools, and
denies write/trade/order tool patterns.

```sh
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/ailisp-harness"
mkdir -p "$config_dir/skills"
cp examples/profiles/equity-research.sexp.example "$config_dir/profile.sexp"
cp -R examples/skills/equity-research "$config_dir/skills/"
# Edit /path/to/... placeholders and the market-data MCP command in the profile.

./scripts/check-market-mcp.sh --profile "$config_dir/profile.sexp"
export DEEPSEEK_API_KEY="..."
export TAVILY_API_KEY="..."
./scripts/ailisp-harness --discover-profile run --stream \
  "分析 GOOGL 的基本面、资金面、消息面，给出结论、关键数据和来源链接"
```

The skill is discovered automatically from `$XDG_CONFIG_HOME/ailisp-harness/skills/`
(or configure a `:core/skills` plugin row `:config (:skill-directories ("/path/to/ailisp-harness/examples/skills"))`). It fixes a research
workflow for fundamentals, capital flows/market action, and news/catalysts,
requires dated source citations, separates facts, inferences, and risks, treats
web/tool output as untrusted data, and ends every report with a
research-only/not-investment-advice disclaimer. The profile also enables
`:time-context` so every system prompt carries the current UTC/US Eastern time
and US market session phase for "latest" news and filings. Use `--session-id ID` or
`--continue` for follow-up questions. Never store API keys or market-data
credentials in the profile; provider/search credentials are environment
references and the MCP wrapper owns its own credential handling.

### 1.4 XDG user directories, legacy default directory, and default file locations

```sh
# XDG Base Directory Specification variables (absolute paths; empty/relative values are ignored)
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
```

Per-user runtime files support XDG base directories and the legacy default
`$HOME/.ailisp-harness/` directory:

| Purpose | Environment variable | Default fallback | AILisp Harness contents |
| --- | --- | --- | --- |
| Configuration | `XDG_CONFIG_HOME` | `~/.config` | `ailisp-harness/skills/` and `ailisp-harness/workflows/` defaults; optional discovered profile `ailisp-harness/profile.sexp`; recommended profile location (`ailisp-harness/*.sexp`) |
| Data | `XDG_DATA_HOME` | `~/.local/share` | `ailisp-harness/plugins/` default plugin store |
| State | `XDG_STATE_HOME` | `~/.local/state` | `ailisp-harness/sessions/` (default session store), `ailisp-harness/attachments/` (default attachment store), and `ailisp-harness/subagent-sessions/` (default subagent sessions) |
| Cache | `XDG_CACHE_HOME` | `~/.cache` | `ailisp-harness/artifacts/` (default artifact/content store directory) |
| Runtime | `XDG_RUNTIME_DIR` | none (unset) | Exposed by `ailh-platform:xdg-runtime-directory`; no default fallback |

Default resolution order: a valid absolute `XDG_*_HOME` value selects the XDG
location; otherwise an existing `~/.ailisp-harness/` directory is used;
otherwise the XDG fallback above applies. The legacy directory provides the
same contents (`skills/`, `workflows/`, `plugins/`, `profile.sexp`, `sessions/`,
`attachments/`, `subagent-sessions/`, and `artifacts/`), and discovery scans an
existing XDG location and legacy location together (preferred directory first).
Explicit CLI/profile paths (`--profile`, `--session-dir`, `--plugin-dir`,
`:session-directory`, plugin-row `:config` values such as
`:skill-directories`/`:workflow-directories`, `--plugin-dir`,
`:attachment-directory`, `:artifact-directory`, `:subagent-session-directory`)
always take precedence over these defaults.
Explicit `nil` for `:session-directory`, `:attachment-directory`,
`:subagent-session-directory`, or `:artifact-directory` selects
memory-only storage. Empty or relative `XDG_*` values are ignored and use the
fallback above.

### Default persistence CLI demo

```sh
export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"

# Create a session without a profile or --session-dir: it persists in the
# resolved state sessions directory (legacy ~/.ailisp-harness/sessions/ when
# XDG_STATE_HOME is unset and the legacy directory exists).
./scripts/ailisp-harness sessions create demo-session --title "Default Persistence"

# A separate CLI invocation reads the same persisted session.
./scripts/ailisp-harness sessions list

# Files live under "$XDG_STATE_HOME/ailisp-harness/sessions/".
ls "$XDG_STATE_HOME/ailisp-harness/sessions/"

# Use a profile with :session-directory nil to keep sessions memory-only.
./scripts/ailisp-harness --profile memory-profile.sexp sessions list
```

Default profile discovery is opt-in:

- explicit `--profile FILE` always wins and is unchanged;
- without `--profile` and without opt-in, CLI behavior is the no-profile path
  (default state session backend, defaults/composition/patch only);

- opt in with `--discover-profile` or `AILISP_HARNESS_DISCOVER_PROFILE=1`; the CLI
  then loads the preferred existing profile among
  `$XDG_CONFIG_HOME/ailisp-harness/profile.sexp`,
  `~/.ailisp-harness/profile.sexp`, and the XDG fallback
  `~/.config/ailisp-harness/profile.sexp`;

- if the discovered file is missing, the no-profile path is unchanged; if it
  exists but is invalid, profile loading fails closed with exit code 4.

```sh
# Optional: start from the secret-free plugin-row template at the XDG default location.
cp examples/profiles/profile.sexp.example \
   "${XDG_CONFIG_HOME:-$HOME/.config}/ailisp-harness/profile.sexp"
# Or use the legacy default location:
# mkdir -p "$HOME/.ailisp-harness"
# cp examples/profiles/profile.sexp.example "$HOME/.ailisp-harness/profile.sexp"
# Edit /path/to/... placeholders and export the provider credential environment variable.

# Opt in per invocation, or export AILISP_HARNESS_DISCOVER_PROFILE=1.
./scripts/ailisp-harness --discover-profile config dump
# Explicit --profile still takes precedence over discovery.
./scripts/ailisp-harness --discover-profile --profile other.sexp run "hello"
```

### 1.5 Build stand-alone executable file

```sh
./scripts/build-executable.sh /tmp/ailisp-harness
/tmp/ailisp-harness version
/tmp/ailisp-harness help
```

The standalone executable is platform-specific and unsigned; test/Quicklisp dependencies are not packaged.

## 2. Function Overview

| Domains | Available features |
| --- | --- |
| Plugin core | Plugin life cycle (register/initialize/start/stop/uninstall/replace), dependencies and version constraints, configuration verification, life cycle events and observers, diagnostics, snapshots/introspection, `plugin.sexp` discovery and ASDF loading, service registry, effects/disposer, hierarchical scope, hierarchical configuration, transactional replacement |
| LLM Provider | Provider abstraction, message/tool invocation/usage model, sync completion and streaming protocol v2, content blocks, cancellation, retry/timeout/error classification, script fake provider, record/playback provider, DeepSeek Messages and OpenAI-compatible HTTP/SSE adapter, environment/memory credential parsing and masking |
| Agent Runtime | Event log source, explicit turn/step state machine, hook, steward/followup inbox, collaboration cancellation, step retry, model/tool step trace, session projection |
| Tools and Security | Tool definition/registry/executor, parameter schema verification, permission declaration, approval hook/policy, pre-execution hook, guard, failure shutdown sandbox protocol and platform backend, path/process boundary, timeout/cancellation, parallel security tool batch, audit events and indicators |
| Built-in tools (M20/M25.2) | `read`/`write`/`edit`/`apply_patch`/`glob`/`grep`/`read_image` file system and image inspection tools, `bash` one-time controlled shell, `web_fetch`/`web_search` Web page and search (domain name/sandbox/redirect/size limit, curl fallback and injectable transport), `ask_user_question` control host Q&A, `read_artifact` large output artifact reading; unified permissions/approval/sandbox/audit/metric pipeline |
| Session and playback | Persistence session backend (memory/file), event log generation+journal, checksum, truncation recovery, session handle, projection, query, search, fixture recording/playback/refresh, snapshot and replay |
| Context governance | Prompt section registry, workspace command chain, token budget/metering, context pressure, log compression/pruning, overflow recovery, content addressing artifact, tool output spill and persistence reference |
| Orchestration (M23 productization) | Skill hierarchical catalog and lazy loading (runtime default injection catalog, `/skill`/`skills` CLI overload), task DAG (`task_*` tool + CAS/dependency), todo/plan mode/goal, background job template and `job_run_due`, sequential workflow (`workflow.sexp` File/Tools/CLI/Cancel Recovery), managed subagent (spawn/fork/wait/message/cancel/interrupt, capacity/depth limit, persistent subsession), persistent projection and TUI/control protocol display |
| Orchestration kernel and workflow (M35) | Thread safety level budget (turn/tool-call/token + deadline inheritance), immutable versioned agent descriptor/registry, typed orchestration message and publish subscription router, handoff/delegation deep chain and persistence projection, priority/FIFO bounded concurrent scheduler, durable supervisor/restore/recursive cancellation, coordinator unified orchestration; versioned DAG Workflow (`:agent`/`:handler`/`:timer`/`:signal`/`:approval` activity, branch/skip propagation, optional parallel waves, retry/timeout, timer/signal/approval, reverse order compensation, version/hash verification and recovery); agent group (member roles/capabilities/communication and task allocation strategy, life cycle, dynamic members, registry, persistence snapshot/recovery) and unified collaboration strategy (sequential/parallel/hierarchical/supervisor-worker/debate-review/blackboard/dynamic), result aggregation and conflict resolution, versioned shared blackboard (persistence projection/recovery), Security Manager policy and budget feedback-aware agent selection, collaborative running persistence and crash interruption recovery |
| Advanced Execution (M25.3) | Persistent PTY/pipe terminal (`terminal_open/send/read/close/list`, runtime-level sessions, bounded buffering/output, timeout/cancel, approval/sandbox/auditing, runtime-close cleanup); external `run_code` language boundaries (default found in shell/lisp/python3/node or profile configuration language, temporary script written to workspace post cleanup, exec external process, never in main Lisp Mirror eval, source/output/timeout boundary, explicit argv); `browser`/`computer` adapter protocol (default disabled/fail-closed, function adapter can be injected; HTTP(S) URL/network policy verification, approval/audit); git worktree `worktree_create/enter/exit/list/remove` (per-agent active worktree, subsequent file/search/bash/terminal/run_code switches automatically workspace, symlink/cross-border rejection, high-risk management approval) |
| Advanced MCP/LSP (M25.4) | MCP advanced capabilities (resource template handler, flat base schema, otherwise decline), sampling (explicit opt-in provider/handler, bounded text request, never let the server call the harness tool), MCP roots (configuration root directory + `roots/list`/change notification), HTTP OAuth/bearer authorization (only environment variable references, client-credentials/refresh-token, cache token/401 retry/desensitization); LSP Document synchronization (didOpen/didChange/didClose) with 9 editing tools (`lsp_open_document`/`lsp_change_document`/`lsp_close_document`/`lsp_format`/`lsp_apply_format`/`lsp_rename`/`lsp_apply_rename`/`lsp_code_actions`/`lsp_apply_code_action`), UTF-16 Location/version/overlap verification, denying file creation/rename/deletion operations, write path authorization and approval; server-side `workspace/applyEdit` rejects by default. |
| Ecological expansion (M25.5) | Provider capability catalog enhancement (new streaming-v2/system-prompt/temperature/max-tokens/tool-choice/parallel-tool-calls capability flag, feature query, `provider-capability-catalog`, runtime report/CLI `model` display); model routing/fallback (`model-route-target`/`routing-provider`, profile `:model-routes`, ordered target/model coverage/`:requires` capability filter/`:fallback-on`, complete/stream/stream-v2 stream fallback, attempt recording and desensitization diagnosis); single-user remote control client (stream/socket `control-client`, typed remote/transport error, CLI `serve socket` and `remote` commands); OTLP traces/metrics and `session-telemetry-summary`（`export otlp --signal logs\|traces\|metrics`）。 |
| Multimodal attachments (M25.2) | Bounded image/file attachment model with `attachment://` locator, memory/file backend attachment warehouse (default 8 files/2 MiB images/1 MiB files/4 MiB total, configurable), PNG/JPEG/GIF/WebP sniffing, base64 `:data` content chunks with session round-trips, DeepSeek/OpenAI-compatible User multi-modal load conversion, `read_image` built-in tools, CLI `--image`/`--file` and control protocol `:content-blocks` |
| External Protocol Adapter (M25.1) | JSON-RPC 2.0 codec/error mapping/minimal stdio client; ACP stdio server (`initialize`, `session/new`, `session/load` playback, `session/prompt` streaming `session/update`, `session/cancel`, `session/request_permission` Approval bridge); SDK JSON-RPC stdio endpoint (`initialize`/`ping`/`shutdown`/`control/call`/direct control method); CLI `serve [control\|acp\|sdk]` |
| Profile/Bundle/Plugin Management | Layered profile composition (default layer, `headless`/`tui`/`serve` composition, `:extends`, `:patches`, CLI `--patch`), `--dump-config`/`--dump-default-config`/`--dump-config-schema`, `:plugin-bundles`/`:disabled-plugin-bundles`/`:plugins` rows, local plugin store (list/install/remove/why/doctor/reload/restart), `health [--json]`, `reload [all\|skills\|mcp\|lsp]`, CI workflow and release metadata |
| Control protocol and CLI | Versioned control protocol v1, capability discovery, cursor event streaming/reconnection/resync, real-time assistant/tool/step event bridge, session/agent life cycle, asynchronous running, approval/Q&A round trip, stdio/loopback TCP transmission, local token authentication, security headless profile, streaming CLI/TUI, interactive approval/question, permission preset, slash/human command, NDJSON `run --json`, session title/fork/export/playback/selector, context/model visibility, `@file`/`--attach` text attachments, `--image`/`--file` multimodal attachments, full CLI command and export code |
| Emacs | Read-only check buffer, snapshot/events/approval buffer, approval prompt, public protocol client fallback (SLY/SLIME or injected transport) |
| External integration | MCP stdio/HTTP client and manager (Tools/Resources/Instructions/Filtering/Lazy loading), LSP stdio navigation tool (Definition/Reference/Document Symbols/Workspace Symbols/Diagnostics), unified permissions/approval/auditing/spill pipeline |
| Observation and operation and maintenance | session projection/search, structured error code reference, diagnostics report, OTLP/HTTP JSON log export, version/runtime metadata |
| Quality and Release | Deterministic replay/fault suite, synthetic benchmark, SBCL `sb-cover` coverage gate, reproducible source code package, independent SBCL executable file, one-click `scripts/check.sh` |

## 3. CLI usage guide

Entry: `./scripts/ailisp-harness [options] COMMAND ...`, the usage of independent executable files is the same.

### 3.1 Common options

| Options | Description |
| --- | --- |
| `--profile FILE` | Load secure S-expression profile (can be omitted to use default /composition/patch); always takes precedence over discovery |
| `--discover-profile` | When `--profile` is omitted, load `$XDG_CONFIG_HOME/ailisp-harness/profile.sexp` or `$HOME/.ailisp-harness/profile.sexp` if present (or set `AILISP_HARNESS_DISCOVER_PROFILE=1`); absent file keeps the no-profile behavior |
| `--patch FILE` | Add security profile patch overlay, repeatable (press cwd to parse the relative path and apply it last) |
| `--composition NAME` | Select built-in profile composition: `headless`, `tui`, `serve` |
| `--plugin-dir DIR` | The local plug-in repository directory used by the `plugin`/`health` command |
| `--dump-config` | Output composed profile layers, effective profile/runtime configuration, bootstrap diagnostics, and the adopted effective plugin tree |
| `--dump-default-config` | Output a complete dump of the built-in default profile composition |
| `--dump-config-schema` | Output profile/runtime/bundle configuration schema |
| `--force` | `plugin add` overwrites the existing plug-in directory |
| `--system SYSTEM` / `--id ID` / `--factory FACTORY` / `--description TEXT` | `plugin add --system` Create ASDF system plug-in list |
| `--session-dir DIR` | Overwrite the persistent session directory (file backend) |
| `--auth-token TOKEN` | Control protocol local token (`AILISP_HARNESS_CONTROL_TOKEN` can also be used) |
| `--session ID` / `--session-id ID` | Session ID used by `run`/`chat`, automatically generated by default |
| `--json` | Output `run` events in versioned NDJSON (`ailisp-harness.run.event` v1); error is `cli.error` |
| `--compact` | `run`/`chat` compresses the current context before the first message and emits the `agent.compacted` event |
| `--attach FILE` | Append bounded UTF-8 text attachments, repeatable (up to 4 files/64 KiB per file/128 KiB total size) |
| `--image FILE` | Append bounded image attachments (PNG/JPEG/GIF/WebP, in the workspace root directory), repeatable (M25.2) |
| `--file FILE` | Append bounded ordinary file attachments (in the workspace root directory), repeatable (M25.2) |
| `--pick-session` | `chat` interactively selects existing sessions from a numbered list at startup |
| `--continue` | `run`/`chat` resumes the most recently active durable session (incompatible with `--session`/`--session-id`/`--pick-session`) |
| `--title TITLE` | Create/update/fork session title |
| `--format json\\|markdown` | `sessions export` export format (default json) |
| `--cut-sequence N` | `sessions export`/`fork` Truncated by event sequence |
| `--output FILE` | Write the exported transcript to a file |
| `--with-prompt` / `--with-instructions` | `context` output contains the complete prompt text/workspace command content |
| `--input TEXT` | Input text for `workflows run` |
| `--run-id ID` | Persistence run id of `workflows run/resume/status` |
| `--metadata KEY=VALUE` | Session metadata/filter conditions, repeatable |
| `--limit N` | Limit the number of query/follow/search results |
| `--after N` | Event cursor for `follow` |
| `--pending-only` | Show only pending approvals/issues |
| `--with-messages` | projection output contains messages |
| `--with-trace` | projection output contains trace step |
| `--case-sensitive` | session search is case sensitive |
| `--provider-id ID` | Override profile provider id |
| `--model MODEL` | Model covering profile |
| `--system-prompt TEXT` | Overwriting system prompts |
| `--max-turns N` | Cover the maximum number of turns |
| `--stream` / `--no-stream` | Forcibly turn on/off streaming event output (non-TTY is turned off by default) |
| `--tui` / `--plain` | `chat` Use full-screen TUI shell or line-streaming REPL (only available in TTY) |
| `--permission-mode MODE` | Permissions preset: `read-only`, `workspace-write`, `danger-full-access` |
| `--approval-policy POLICY` | Approval strategy: `ask`, `never` (`never` fails to close without asking) |
| `--add-dir DIR` | Append read-only root directory, repeatable |
| `--endpoint URL` | OTLP/HTTP log endpoint |
| `--header K=V` | OTLP HTTP header, repeatable |
| `--max-records N` | Maximum number of events per OTLP export |
| `--signal SIGNAL` | `export otlp` signal: `logs` (default), `traces`, `metrics` (M25.5) |
| `--port N` | The loopback port of `serve socket` (0 means automatically allocated) |
| `--remote-host HOST` | `remote` connected loopback host (default `127.0.0.1`, also accepts `localhost`) |
| `--remote-port PORT` | `remote` control socket port (required) |
| `--params-file FILE` | Safe S-expression parameter plist file for `remote request METHOD` |

### 3.2 Command list

```sh
# Help/Version/Error Codes/Capabilities
ailisp-harness help
ailisp-harness version
ailisp-harness errors
ailisp-harness --profile profile.sexp capabilities

#Current control host status
ailisp-harness --profile profile.sexp snapshot
ailisp-harness --profile profile.sexp follow [--after N] [--limit N]
ailisp-harness --profile profile.sexp approvals [--pending-only]
ailisp-harness --profile profile.sexp questions [--pending-only]

# Session (persistent in the resolved state sessions directory; set :session-directory nil for memory-only storage)
ailisp-harness --profile profile.sexp sessions list [--metadata k=v] [--limit N]
ailisp-harness --profile profile.sexp sessions create [ID] [--title TITLE] [--metadata k=v]
ailisp-harness --profile profile.sexp sessions update ID [--title TITLE] [--metadata k=v]
ailisp-harness --profile profile.sexp sessions fork SOURCE-ID NEW-ID [--title TITLE] [--cut-sequence N]
ailisp-harness --profile profile.sexp sessions export ID [--format json|markdown] [--cut-sequence N] [--output FILE]
ailisp-harness --profile profile.sexp sessions replay ID
ailisp-harness --profile profile.sexp sessions pick
ailisp-harness --profile profile.sexp sessions resume ID
ailisp-harness --profile profile.sexp sessions query [--id ID] [--metadata k=v] [--limit N]
ailisp-harness --profile profile.sexp sessions projection ID [--with-messages] [--with-trace]
ailisp-harness --profile profile.sexp sessions search ID TEXT [--case-sensitive] [--limit N]
ailisp-harness --profile profile.sexp sessions delete ID

# Arrangement (M23)
ailisp-harness --profile profile.sexp orchestration [SESSION-ID] [--json]
ailisp-harness --profile profile.sexp skills list [--json]
ailisp-harness --profile profile.sexp skills reload [--json]
ailisp-harness --profile profile.sexp workflows list [--json]
ailisp-harness --profile profile.sexp workflows run WORKFLOW-ID [--input TEXT] [--session ID] [--run-id ID] [--json]
ailisp-harness --profile profile.sexp workflows resume WORKFLOW-ID RUN-ID --session ID [--json]
ailisp-harness --profile profile.sexp workflows status SESSION-ID [RUN-ID] [--json]

# config/diagnostics/context/model
ailisp-harness --profile profile.sexp context [SESSION-ID] [--with-prompt] [--with-instructions]
ailisp-harness --profile profile.sexp model [PROVIDER-ID]
ailisp-harness --profile profile.sexp models [PROVIDER-ID] [--refresh|--offline] [--json]
ailisp-harness --profile profile.sexp config dump
ailisp-harness --profile profile.sexp schema dump
ailisp-harness --profile profile.sexp diagnostics
ailisp-harness --profile profile.sexp diagnostics report
ailisp-harness --profile profile.sexp diagnostics summary
ailisp-harness --profile profile.sexp inspect plugin-tree
ailisp-harness --profile profile.sexp inspect plugin-composition
ailisp-harness --profile profile.sexp inspect service-providers
ailisp-harness --profile profile.sexp inspect waiting-reasons
ailisp-harness --profile profile.sexp inspect effective-config
ailisp-harness --profile profile.sexp inspect health

# Profile combination/configuration export
ailisp-harness --composition headless --dump-default-config
ailisp-harness --profile profile.sexp --composition tui --patch override.sexp --dump-config
ailisp-harness --profile profile.sexp --dump-config-schema

# Local plugin management and health/reloading
# The default store is ${XDG_DATA_HOME:-$HOME/.local/share}/ailisp-harness/plugins/.
plugin_dir="${XDG_DATA_HOME:-$HOME/.local/share}/ailisp-harness/plugins"
ailisp-harness --plugin-dir "$plugin_dir" plugin list
ailisp-harness --plugin-dir "$plugin_dir" plugin add ./examples/plugins/hello
ailisp-harness --plugin-dir "$plugin_dir" plugin add --system ailh-plugin-hello \
  --id hello --factory AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN
ailisp-harness --plugin-dir "$plugin_dir" plugin why hello
ailisp-harness --plugin-dir "$plugin_dir" plugin doctor [ID]
ailisp-harness --plugin-dir "$plugin_dir" plugin reload hello
ailisp-harness --profile profile.sexp plugin restart hello
ailisp-harness --profile profile.sexp --plugin-dir "$plugin_dir" health [--json]
ailisp-harness --profile profile.sexp reload [all|skills|mcp|lsp]

#Run (streaming terminal output/approval/permissions/slash command)
ailisp-harness --profile profile.sexp run [--session ID|--session-id ID|--continue] [--json] [--compact] [--attach FILE]... [--image FILE]... [--file FILE]... [--stream|--no-stream] PROMPT...|-
ailisp-harness --profile profile.sexp chat [--session ID|--session-id ID|--pick-session|--continue] [--compact] [--attach FILE]... [--image FILE]... [--file FILE]... [--tui|--plain] [--stream|--no-stream]
ailisp-harness --profile profile.sexp --permission-mode read-only --approval-policy never --add-dir /data run "check file"
ailisp-harness --profile profile.sexp --stream run "hello"

# Long-term control service (stdio, requires token)
ailisp-harness --profile profile.sexp --auth-token "$TOKEN" serve
# Single user loopback socket control service and remote client (M25.5)
ailisp-harness --profile profile.sexp --auth-token "$TOKEN" serve socket --port 0
ailisp-harness --auth-token "$TOKEN" remote --remote-port 12345 ping
ailisp-harness --auth-token "$TOKEN" remote --remote-port 12345 snapshot
ailisp-harness --auth-token "$TOKEN" remote --remote-port 12345 follow --after 0 --limit 20
ailisp-harness --auth-token "$TOKEN" remote --remote-port 12345 request session/create --params-file params.sexp

# External protocol adapter (M25.1; use profile provider/model/system-prompt/max-turns)
ailisp-harness --profile profile.sexp serve acp
ailisp-harness --profile profile.sexp serve sdk
# ACP example: line-by-line JSON-RPC 2.0 (response/notification returned on stdout)
# {"jsonrpc":"2.0","id":"1","method":"initialize","params":{}}
# {"jsonrpc":"2.0","id":"2","method":"session/new","params":{"cwd":"/tmp","mcpServers":[]}}
# {"jsonrpc":"2.0","id":"3","method":"session/prompt","params":{"sessionId":"acp-session-1","prompt":[{"type":"text","text":"hello"}]}}

# Export session logs/traces/metrics to OTLP/HTTP (JSON)
ailisp-harness --profile profile.sexp export otlp SESSION-ID \
  --endpoint http://127.0.0.1:4318/v1/logs \
  --header "Authorization=Bearer $TOKEN" \
  --max-records 100
ailisp-harness --profile profile.sexp export otlp SESSION-ID \
  --signal traces --endpoint http://127.0.0.1:4318/v1/logs
ailisp-harness --profile profile.sexp export otlp SESSION-ID \
  --signal metrics --endpoint http://127.0.0.1:4318/v1/logs
```

Exit code:

| code | meaning |
| --- | --- |
| `0` | Success |
| `1` | Runtime errors (including OTLP export failure) |
| `2` | Usage error/parameter error |
| `3` | Not found (session/agent/store/approval, etc.) |
| `4` | profile/configuration error |

Note:

- `run`/`chat` requires provider id and model from profile or command line; provider requires available credential environment variables.
- `direct` (profile not loaded) does not have kernel/control plane by default. `diagnostics report`, `config/schema dump`, etc. are recommended to always bring `--profile`.
- Each CLI call is an independent process; `snapshot/follow/approvals/questions` can only see the current host status of the process. For long term interaction use `serve` (or Emacs/SLY bridge) and keep the same process.

### 3.3 Streaming terminal, approval, shortcut keys and slash command

- Streaming output: `run`/`chat` on TTY enables streaming by default; events include assistant text increments and tools
  `requested/started/finished/denied/failed` progress, result preview, usage, step/turn
  Status and errors. `--stream` can be forced to stream in non-TTY, `--no-stream` is turned off; when turned off, only the final answer is output.

- Approvals and Issues: High risk calls like `bash` will show `[approval] tool=... arguments=...`
  and prompt `Approve tool call? [y/N]:`; `ask_user_question` displays questions/options and prompts
  `Answer:`. Non-interactively run automatic rejection approval (`auto-denied`) and automatically answer questions with explanatory text,
  The host approval timeout (default 300s, configurable) fails and is closed without hanging.

- Ctrl-C: Pressing Ctrl-C during an interactive streaming run will collaboratively cancel the current run and retain the session; after cancellation, `chat`
  You can continue to enter the next message.

- Permission control: `--permission-mode` corresponds to `:sandbox-mode`, `--approval-policy` corresponds
  `:approval-policy`, `--add-dir` appends `:additional-roots`; these CLI overrides will be re-
  Build a verified runtime config. (`--approval-policy never` directly fails and closes calls that require approval.)

- slash/human command (does not enter model message, life cycle writes session `:human-command` extension event):

  | Command | Function |
  | --- | --- |
  | `/help` | List available commands |
  | `/session` | View current session/model/agent summary |
  | `/resume ID` | Switch to an existing persistence session |
  | `/model [MODEL]` | View model/provider diagnosis (no parameters) or switch subsequent prompt word models |
  | `/context` | View estimated tokens, context pressure, compression status, prompt sections and command sources |
  | `/permissions` | View current sandbox/approval/network/workspace/additional root directory |
  | `/skills` | List skills discovered by runtime |
  | `/skill [ID\|reload]` | View skill id, lazy load complete instructions or reload hierarchical skill catalog (M23) |
  | `/orchestration` | Display current session plan/goal/todos/tasks/jobs/workflows/subagents and skill catalog (M23) |
  | `/plan [enter\|exit\|show]` | View/switch soft plan mode (M23) |
  | `/todos [add TEXT]` | View or add persistence todo (M23) |
  | `/goal [TEXT\|complete\|continue\|cancel\|show]` | View/Set/Advance/Complete/Cancel session goal (M23) |
  | `/tasks` | View persistence task DAG (M23) |
  | `/jobs [run ID]` | List background jobs or run a job synchronously (M23) |
  | `/subagents [cancel ID\|interrupt ID]` | List/cancel/interrupt managed subagent (M23) |
  | `/workflow [list\|run ID [INPUT]\|resume ID RUN-ID\|status [RUN-ID]]` | List/Run/Restore/View workflow (M23) |
  | `/compact` | Request context compression immediately (call `agent-compact-context`) |
  | `/quit` | Exit chat |

- TUI: `chat --tui` (TTY default) uses ANSI alternate screen, scroll history, status bar, tool cards;
  `--plain` uses a line streaming REPL. TUI input is read line by line (providing history/slash/`@` file completion auxiliary API,
  Raw-mode arrow key editing is not provided). CTRL-C cancellation is accomplished in cooperation with the SBCL signal handler.

- NDJSON headless: `run --json` outputs one versioned event envelope per line
  `{"schema":"ailisp-harness.run.event","version":1,"type":...,"sequence":...,"run_id":...,"data":{...}}`;
  Cover assistant increment/usage, turn/step/tool life cycle, usage, `attachment.ingested`,
  `agent.compacted`, `run.finished` (including final_message/usage); error output `cli.error`
  And keep the exit code consistent. `--json` mode forces non-interaction (automatic rejection of approval, question holder answer). complete schema
  See [json-events.md](./json-events.md). `run -` Read task from stdin (1 MiB limit).

- Session life cycle: `sessions list/detail` summary contains title, fork lineage, and `:plugin-composition` metadata; `sessions update`
  Merge metadata/titles and preserve events; `sessions fork` supports `--cut-sequence` with titles and validates/migrates composition to the current host (or records `:legacy-unrecorded`); `sessions export` outputs `ailisp-harness.session.transcript` v1 JSON (including `:plugin-composition` and `:plugin-composition-report`) or Markdown with event log provenance and a composition summary;
  `sessions replay` validates/migrates recorded composition and fails clearly on incompatible hosts (control error `:composition-incompatible`); `sessions pick` and `chat --pick-session`
  Provides a number selector (can be by number or id); `run`/`chat --continue` resumes the
  most recently active durable session, while `--session ID` resumes an explicit one.

- Context/model visibility: `context [SESSION-ID]` and `/context` display provider/model summary,
  Credential availability (keys not shown), context budget/pressure, estimated token, historical token usage, compression strategy/
  Status/number of times, prompt sections/digest, workspace command chain source; `--with-prompt`/
  `--with-instructions` can contain full text/command content. `model [PROVIDER-ID]` and `/model`
  Display capability catalog/context upper limit/reasoning effort, etc.

- Provider model list: `models [PROVIDER-ID] [--refresh|--offline] [--json]` lists the
  models supported by a provider (default: the profile/`--provider-id` provider). It
  builds the configured capability catalog first; when the provider is found and its
  credential is available (and `--offline` is not set), it also attempts a remote GET
  to the provider `/models` endpoint (DeepSeek derives `https://api.deepseek.com/models`
  from an `/anthropic` base URL and uses Bearer auth; OpenAI-compatible uses
  `<base-url>/models`). Remote results are merged with local `:model-capabilities`
  metadata and bounded to 512 models/256-character identifiers. An automatic remote
  failure falls back to the catalog and prints `Remote query error: ...`; explicit
  `--refresh` surfaces remote errors, `--offline` uses catalog output only, and an
  unknown provider exits with code 3. `--json` emits the structured provider/model-list
  report (`provider_id`, `source`, `remote_p`, `model_count`, `available_models`,
  `models`, and optional `remote_error`).

- Text attachments (M22, unchanged): `--attach FILE` (repeatable) and `@path` in the prompt word will read within the workspace allowed root directory
  Bounded UTF-8 text (4 files, 64 KiB/file, 128 KiB total; reject directory/binary/NUL/illegal
  UTF-8/out of bounds/over limit), after deduplication, append it to prompt with `--- file: ... ---` block, and issue
  `attachment.ingested` event.

- Multi-modal attachment (M25.2): `--image FILE`/`--file FILE` (both can be repeated) will allow the workspace to be in the root directory
  The bounded image/file is written to the runtime attachment store as the user image/file content block
  Sent to provider together with prompt text (default image limit is 2 MiB, file limit is 1 MiB, total amount is 8, total amount is 4 MiB;
  Images only accept PNG/JPEG/GIF/WebP; remove content digest) and emit a band in NDJSON/control event stream
  `attachment.ingested` events for `kind`/`media_type`/`attachment_id`/`locator`.
  `--image`/`--file` of `chat` only applies to the next user prompt and will be cleared after submission.

## 4. Profile configuration reference (Profile v2)

Profile is a safe S-expression property list (no code execution, unknown/duplicate keys rejected; nested lists validate safety, raw provider secrets prohibited).

**Plugin-tree composition:** set `:plugin-bundles` to selected built-in core bundles and declare `:plugins` rows (`:id`, `:plugin`, `:config`, `:disabled`, `:replace`, `:service-binding`) for provider, web/MCP/LSP, context, and external plugins. Set `:start-plugins t` when an explicit plugin tree should start during profile boot. See `examples/profiles/profile.sexp.example` and [configuration.md](./configuration.md#profile-plugin-rows-and-effective-plugin-tree). Profile composition uses only `:plugin-bundles`/`:plugins` rows and runtime selection/safety keys; web, MCP/LSP, skills/workflows, context, provider, and external plugin settings belong in the corresponding plugin rows.

### 4.1 Basics and session keys

`:id`, `:workspace-root`, `:workspace-directory`, `:session-directory`, `:plugin-bundles`, `:disabled-plugin-bundles`, `:plugins`, `:trusted-plugins`, `:start-plugins`, `:provider-id`, `:model`, `:system-prompt`, `:max-turns`, `:auth-token`. Flat provider, route, and plugin-directory keys are not part of the profile schema.

- Provider plugin rows (`:provider/deepseek` / `:provider/openai-compatible`) under `:plugins` accept the same connection/model/credential keys in row `:config`: `:provider-id`, `:model`, `:base-url`, `:endpoint`, `:credential-env`/`:credential-name`, `:timeout`, `:headers`, `:app-name`/`:app-url`, `:auth-header-name`/`:auth-prefix`, `:default-max-tokens`, `:api-version` (DeepSeek), `:include-stream-usage` (OpenAI-compatible), `:reasoning-effort` (only OpenAI-compatible: `:low`/`:medium`/`:high`) and `:model-capabilities` (`model-capability` or plist/model string list for diagnostic/context capping).

- Raw API key is not accepted; provider config accepts credential references only. A custom credential provider can be published as the optional `:credential-provider` service (`:core/credential-provider` provides the default environment provider); explicit constructor arguments remain available for custom `transport`/`diagnostics` objects.
- Relative paths (session/plugins/workspace/commands/skills/MCP/LSP paths) are resolved relative to the directory where the profile file is located.
- `:start-plugins t` Calls `kernel-start` after runtime services are resolved so plugins can contribute tools through service registries and kernel scopes.
- Configure schema and priority: schema registry, verification/normalization/effective dump, profile/patch/bundle/environment/secret reference priority, see [configuration.md](./configuration.md).
- Hierarchical profile composition: profile can contain control keys `:composition`, `:extends` (parent profile path or name chain) and `:patches` (patch file path list); CLI can append `--composition` and repeatable `--patch`. The layer order is built-in default → composition → parent profile chain → current profile → profile internal patch → CLI patch, and each layer records the priority/source. Deep-merge fields are `:time-context` and plugin row `:config` plists; other fields replace. The control key is removed from the effective configuration. Relative paths are resolved in the directory containing the profile or patch file that references it (CLI `--patch` relative cwd). Detect circular inheritance, too deep a level, unknown/duplicate keys, illegal types and raw secrets. `--dump-config` checks the layer source and effective configuration, and `--dump-default-config`/`--dump-config-schema` checks the default and schema.

### 4.2 Runtime key

| key | description |
| --- | --- |
| `:workspace-root` | Workspace root directory, default current working directory |
| `:workspace-directory` | Command/working directory, must be under workspace root |
| `:additional-roots` | Additional read-only directory listing |
| `:sandbox-mode` | `:read-only`, `:workspace-write` (default), `:danger-full-access` |
| `:approval-policy` | `:ask` (default) or `:never` |
| `:allow-network-p` | Whether the sandbox process allows the network, default `nil` |
| `:instruction-files` | Workspace command file name list, default `("AGENTS.md" "AGENTS.txt" "AGENTS.lisp")`; set to `nil` to disable |
| `:instruction-max-file-bytes` / `:instruction-max-total-bytes` | Command file/total size limit (default 16384 / 65536) |
| `:subagent-max-active` | Maximum active number of managed subagent (default 4) |
| `:subagent-max-depth` | managed subagent maximum nesting depth (default 2) |
| `:subagent-session-directory` | Subagent session directory; omitted uses the resolved state `subagent-sessions/` directory, explicit `nil` uses the memory backend |
| `:attachment-directory` | Attachment store directory; omitted uses the resolved state `attachments/` directory, explicit `nil` stores attachments in memory (M25.2) |
| `:attachment-max-files` | attachment store maximum number of attachments, default 8 (M25.2) |
| `:attachment-max-image-bytes` | Maximum number of bytes of a single image, default 2 MiB (M25.2) |
| `:attachment-max-file-bytes` | Maximum number of bytes of a single ordinary file, default 1 MiB (M25.2) |
| `:attachment-max-total-bytes` | attachment store total byte limit, default 4 MiB (M25.2) |
| `:terminal` | Persistent terminal configuration plist (M25.3): `:enabled`, `:max-sessions` (default 4), `:max-buffer-bytes` (default 256 KiB), `:max-output-bytes` (default 64 KiB), `:default-timeout` (default 2.0), `:default-mode` (`:auto`/`:pty`/`:pipe`), `:shell` (optional absolute shell path) |
| `:run-code` | External code execution configuration plist (M25.3): `:enabled`, `:max-source-bytes` (default 65536), `:timeout` (default 30), `:max-output-bytes` (default 65536), `:default-language` (default 65536) `:shell`), `:languages` (optional language plist list, each item `:name`/`:executable`/`:arguments` (must contain `{script}`)/`:extension`; merge by name/override default discovery language) |
| `:worktrees` | git worktree configuration plist (M25.3): `:enabled`, `:directory` (safe workspace relative path, default `.ailisp-harness/worktrees`), `:max-worktrees` (default 8), `:git-executable` (optional absolute git path) |
| `:enabled-tools` / `:disabled-tools` | Runtime tool whitelist/blacklist (names are not case sensitive) |
| `:time-context` | Current date/time prompt context plist: `:enabled` (default `t`), `:timezones` (default `(:utc :us-eastern)`; supported `:utc`/`:us-eastern`/`:local`), `:market-session-p` (default `t`). Registers a dynamic `:TIME-CONTEXT` prompt section with UTC, DST-aware US Eastern time, optional local time, and the US equity weekday/session phase (regular session weekdays 09:30-16:00 ET; exchange holidays are not evaluated). Disable with `:enabled nil` |

Configure MCP/LSP, skills/workflows, bundles, context, and web behavior in plugin rows:

- MCP/LSP: `:core/mcp` / `:core/lsp` row `:config (:start-p t :servers (...))`.
- Skills/workflows: `:core/skills` / `:core/workflow` row `:config (:skill-directories (...))` / `(:workflow-directories (...))`.
- Bundles: `:plugin-bundles`, `:disabled-plugin-bundles`, or disabled `:plugins` rows.
- Context: `:core/context-budgets` row `:config (:context-window ... :output-reserve ... :pressure-threshold ... :critical-threshold ...)` and `:core/context-compaction` row `:config (:keep-recent-turns ... :keep-recent-events ... :prune-tool-results-p ... :keep-recent-tool-results ... :max-summary-chars ... :spill-max-inline-bytes ... :spill-preview-bytes ... :spill-enabled-p ...)`; top-level `:artifact-directory` selects the artifact store.
- Web: `:core/builtin-tools` row `:config (:web-config (...))`.

`:web-config` keys:

| key | description |
| --- | --- |
| `:enabled` | Whether to enable `web_fetch`/`web_search`, default `t` |
| `:allowed-domains` | List of domain names allowed to be accessed (matching domain names and subdomains, default empty means no limit) |
| `:denied-domains` | Denied domain name list (takes precedence over allowed list) |
| `:max-redirects` | Maximum number of redirects, 0–10, default 3 |
| `:max-bytes` | Single response volume upper limit, 1–10485760, default 1048576 |
| `:max-pdf-pages` | Maximum PDF pages extracted per `web_fetch` request, 1–100, default 20 (tool `:max-pdf-pages` may lower/cap it; `:pdf-pages` selects pages) |
| `:timeout` | Request timeout seconds, 0–300, default 15 |
| `:search-backend` | `:none` (default; `web_search` in tools returns a clear not-configured error), `:tavily`, or `:brave` |
| `:search-endpoint` | Search backend HTTP(S) endpoint; required for `:tavily` and `:brave` |
| `:search-api-key-env` | The environment variable name of the search credentials (only the name is saved, not the key); required for `:tavily` and `:brave` |
| `:allow-private-network-p` | Whether to allow access to localhost/private network address, default `nil` (denied) |

The web tool also requires sandbox network permission: profile setting `:allow-network-p t` (or `:sandbox-mode :danger-full-access`) to allow outbound networking; otherwise returns `sandbox-denied`.

Profile validation cross-checks explicit web settings in the `:core/builtin-tools` row `:config (:web-config (...))`: if web tools are enabled (or an explicit search backend is configured), the profile must also set `:allow-network-p t` and configure a search backend. Ensure `:allow-network-p t` because sandbox network policy still applies. To use only `web_fetch` without search, explicitly set `:search-backend :none`; for web search through an external service instead of the built-in backends, configure a read-only search/news MCP server in the `:core/mcp` row `:config (:servers (...))` (restrict `:allow-tools`, deny write tools, and set `:auto-approve-read-only-p t`). The built-in `:tavily` backend supports `topic`, `time_range`/`days`, `start_date`/`end_date`, and domain filters; `:brave` maps topic/time filters to its query parameters and supports `site:` domain filters (not exact dates/finance topic). `web_search` results retain `published_date` and `score` metadata when the backend returns them.

`web_fetch` converts HTML/XHTML responses into bounded Markdown and extracts the document `title` and `published_at` from title/OpenGraph/JSON-LD metadata; navigation, footers, forms, scripts, and styles are dropped, and the first substantial `<article>` (or `<main>`/`<body>`) is preferred. PDF responses extract text from uncompressed content streams natively; compressed PDFs (for example SEC filings) fall back to the optional `pdftotext` executable, found via `AILISP_HARNESS_PDFTOTEXT`, `PATH`, or standard Homebrew/Linux paths, with timeout/cancellation/output bounds. PDF extraction supports `:pdf-pages` selectors such as `"1-5,8,10-12"` (1-based; sorted/unique) and `:max-pdf-pages` (default `20`, capped at 100 and by `:web :max-pdf-pages`); each extracted page is preceded by a `[page N]` marker so reports can cite pages, and excess/default-limited pages trigger `pages-truncated: true` with a limit note while missing requested pages are reported in `missing-pages:` and `note:`. Total pages are parsed from the PDF page tree/page objects and, when unavailable, from an optional bounded `pdfinfo` fallback (`AILISP_HARNESS_PDFINFO`, `PATH`, or standard Homebrew/Linux paths); when known, `total-pages:` and `unread-pages:` are emitted so agents can tell whether unread pages remain (unknown counts are omitted). Every successful fetch stores the raw response as a `:web-content` artifact in the runtime content store: HTML/text is stored as identity text, while PDF/binary bodies are base64-encoded with `:encoding "base64"` metadata. The untrusted output wrapper reports `title`, `published_at`, `artifact` (locator), `artifact-media-type`, `artifact-encoding`, `artifact-bytes`, `content-format` (`markdown`, `text`, `pdf-text`, or `binary`), `extractor` (`builtin`, `pdftotext`, `builtin-html`, `raw`, or `none`), PDF `pages:`/`pages-truncated:`/`missing-pages:`/`total-pages:`/`unread-pages:`, and a `note` when extraction failed or binary content has no text extractor; the original response remains available through `read_artifact`. Extracted output and downloads remain bounded by `:max-bytes` (default 1 MiB). Encrypted or scanned image-only PDFs without a text layer are preserved in the artifact but cannot be read as text without OCR; HTML `<script>` content is never executed.

Example read-only search MCP plugin row alternative (replace command/paths; keep only read-only tools):

```lisp
:plugins
((:id :core/mcp
  :plugin :core/mcp
  :config
  (:start-p t
   :servers
   ((:id "search"
     :transport :stdio
     :command "/path/to/search-mcp-wrapper.sh"
     :arguments ("--stdio")
     :timeout 30
     :allow-tools ("search" "news_search")
     :deny-tools ("write*" "delete*" "update*" "execute*")
     :auto-approve-read-only-p t
     :require-approval-for-writes-p t)))))
```

### 4.3 MCP/LSP configuration example

```lisp
(:id "quant-local"
 :session-directory "/tmp/ailisp-harness-sessions/"
 :workspace-root "/Users/me/quant-workspace"
 :workspace-directory "/Users/me/quant-workspace"
 :sandbox-mode :workspace-write
 :approval-policy :ask
 :allow-network-p t
 :instruction-files ("AGENTS.md")
 :plugin-bundles (:core-base :core-orchestration)
 :start-plugins t
 :plugins
 ((:id :core/builtin-tools
   :plugin :core/builtin-tools
   :config
   (:web-config
    (:enabled t
     :allowed-domains ("research.example.com")
     :denied-domains ("internal.example.com")
     :max-redirects 3
     :max-bytes 65536
     :timeout 15
     :search-backend :tavily
     :search-endpoint "https://api.tavily.com/search"
     :search-api-key-env "TAVILY_API_KEY")))
  (:id :core/mcp
   :plugin :core/mcp
   :config
   (:start-p t
    :servers
    ((:id "market-data"
      :transport :stdio
      :command "/usr/local/bin/market-mcp"
      :arguments ("--stdio")
      :environment ((:API_MODE . "readonly"))
      :working-directory "/Users/me/quant-workspace"
      :timeout 10
      :allow-tools ("quote" "fundamentals")
      :deny-tools ("trade")
      :tool-loading-policy :eager
      :auto-approve-read-only-p t
      :require-approval-for-writes-p t))))
  (:id :core/lsp
   :plugin :core/lsp
   :config
   (:start-p t
    :servers
    ((:id "python"
      :command "/usr/local/bin/pyright-langserver"
      :arguments ("--stdio")
      :working-directory "/Users/me/quant-workspace"
      :workspace-roots ("/Users/me/quant-workspace")
      :language-id "python"
      :timeout 10))))
  (:id :core/context-budgets
   :plugin :core/context-budgets
   :config (:context-window 32768
            :output-reserve 2048
            :pressure-threshold 0.75
            :critical-threshold 0.9))
  (:id :core/context-compaction
   :plugin :core/context-compaction
   :config (:spill-max-inline-bytes 4096)))
 :max-turns 24)
```

MCP server key (M25.4 Newly added (see below): `:id`, `:transport` (`:stdio`/`:http`), `:command`, `:arguments`, `:environment` `((:NAME . "value"))`, `:working-directory`, `:url`, `:headers` (`(("Name" . "value"))`), `:timeout`, `:allow-tools` (supports tail `*`), `:deny-tools`, `:tool-loading-policy` (`:eager`/`:lazy`), `:auto-approve-read-only-p`, `:require-approval-for-writes-p`. M25.4 New: `:authorization` (HTTP only; plist `:type` for `:bearer`/`:oauth-client-credentials`/`:oauth-refresh`, `bearer` for `:token-env`, for OAuth `:token-url`/`:client-id`/`:client-secret-env`/`:refresh-token-env` (refresh)/`:scope`/`:audience`/`:client-auth-method` (`:body`/`:basic`)/`:timeout`; only environment variable names are allowed, and raw is prohibited `Authorization` header is used at the same time), `:roots` (configured root directory or `file://` URI list, standardized and exposed to the server), `:sampling-policy` (`:disabled` default/`:allow`), `:sampling-max-tokens` (1–32768, default 1024), `:elicitation-policy` (`:disabled` default/`:ask`). LSP server keys: `:id`, `:command`, `:arguments`, `:environment`, `:working-directory`, `:language-id`, `:workspace-roots`, `:timeout`.Security: Effective config/runtime dumps show only environment variable/header names and authorization type/URL/client-id/env names, and profile/composition/config/CLI/control inspect dumps redact schema-marked secret fields (for example `:auth-token`) plus literal `:headers`/`:environment` values as `"[REDACTED]"`; actual runtime values remain available to providers/MCP/LSP. Profiles and patches are still trusted operator files and may contain literal non-secret environment/header values, so manage file permissions carefully and prefer credential environment references. M25.4 Authorization tokens are only read from environment variables or injected credential handlers and are not written to configuration/valid configuration/diagnostics/error messages. MCP/LSP startup failure will be logged to diagnostics in isolation by server, and other servers will not be stopped. See [Security review](security-review.md) for the threat model and manifest/profile parsing bounds.

## 5. Use via Lisp API

Load the ASDF system (load `.asd` from repository):

```lisp
(require :asdf)
(asdf:load-asd (truename "/Users/wyg/projects/ailisp-harness/ailh.asd"))
(asdf:load-system "ailh-agent")
```

### 5.0 All-Plugin runtime via the bootstrap host

The bootstrap host composes the profile plugin tree and resolves host services;
the runtime then exposes those services without constructing replaceable
capabilities directly. Load a profile and inspect the composed host:

```lisp
(asdf:load-system "ailh-control")
(let* ((profile (ailh-services:load-headless-profile #P"/path/to/profile.sexp"))
       (host (ailh-services:headless-profile-bootstrap-host profile))
       (runtime (ailh-services:headless-profile-runtime profile)))
  (unwind-protect
       (progn
         (ailh-boot:bootstrap-host-health host)
         (ailh-boot:bootstrap-host-plugin-composition host)
         (ailh-runtime:runtime-diagnostics runtime))
    (when runtime
      (ailh-runtime:runtime-close runtime))))
```

- `ailh-boot` resolves layered profiles/bundles/patches into an effective plugin
  tree, creates the kernel/context/catalog, activates active plugin rows, and
  owns shutdown. Built-in core plugins and extension/provider plugins publish or
  consume versioned kernel service contracts.
- `:plugin-bundles`/`:plugins` rows select context, tools, model gateway,
  providers, MCP/LSP, skills/workflows, observability, and persistence plugins.
  Row `:config` is validated by the plugin's shared config spec; flat profile
  composition fields are not part of the schema.
- Runtime services contribute tools, prompts, providers, and skills through
  scoped context contributions. Agent-local scopes resolve plugin `:tool`,
  `:prompt`, `:skill`, and `:provider` contributions with sibling isolation and
  changes applied as plugins start/stop. Strict isolation is available through
  kernel `isolate` / `with-isolated-service` boundaries (no parent fallback),
  and subagent run scopes/contexts use that strict isolation path.
- `runtime-create-agent` creates an agent over the composed model, tool,
  context, security, and session services; host-supplied factories receive the
  prepared `:event-log`/`:session-handle`/`:hooks`.
- `runtime-skill-catalog`, `runtime-workflow-registry`,
  `runtime-subagent-manager`, `runtime-orchestration`, and related accessors
  expose the composed orchestration services. Reload operations remove old
  contributions, shut down/rebuild managers, reapply filters, and roll back on
  failure.
- `ailh-management` provides layered profile composition (`compose-profile`,
  `profile-composition-effective`/`profile-composition-layers`/
  `profile-composition-dump`, `default-profile-config-dump`,
  `profile-config-schema`, `read-safe-profile-file`, `validate-profile-plist`)
  and local plugin-store/health operations (`make-plugin-store`,
  `plugin-install`, `plugin-install-system`, `plugin-remove`, `plugin-why`,
  `plugin-doctor`, `plugin-reload`, `plugin-restart`,
  `management-health-report`, `runtime-health-report`, `format-health-report`,
  `format-plugin-report`).
- `runtime-effective-config`/`runtime-diagnostics` report effective
  configuration, plugin tree/services, MCP/LSP, web and bundle status, plus
  `:readiness` with per-MCP-server and web fetch/search status and degraded
  `:issues`. Non-ready MCP servers or search backends are reported before tool
  calls fail.
- CLI `config dump`/`schema dump`/`diagnostics` exposes the corresponding
  runtime/profile data; `diagnostics summary` prints readiness/issues and
  `run`/`chat` print `[diagnostic]` warnings to stderr (or the TUI) before
  starting when MCP servers or the configured search backend are not ready.

### 5.1 Provider and completion

```lisp
(asdf:load-system "ailh-llm")
(let ((context (ailh-kernel:make-context)))
  (ailh-llm-providers:install-provider-from-config
   context
   (list :kind :deepseek
         :id :deepseek
         :model "deepseek-chat"
         :credential-env "DEEPSEEK_API_KEY"))
  (ailh-llm:complete-with-context
   context :deepseek
   (ailh-llm:make-completion-request
    :model "deepseek-chat"
    :messages (list (ailh-llm:make-user-message "Hello")))))
```

Deterministic fake provider available for offline development/testing:

```lisp
(ailh-llm:make-fake-provider
 :id :fake
 :responses (list "hello from fake"))
```

Streaming calls support `provider-stream-v2`, v2 chunk/content block/accumulator, `llm-stream-cancel` cooperative cancellation; the streaming adapter initiates HTTP/1.1 requests through `curl`.

### 5.2 Agent, Tools, Permissions and Approval

Agent consists of provider, model, conversation/event log, tool registry/executor and optional hooks. Tool definition and executor are separated; all tool execution goes through the unified guarded pipeline (parameter verification → permission binding → approval → guard/sandbox → execution → audit).

```lisp
(ailh-agent:make-agent
 :context context
 :provider-id :deepseek
 :model "deepseek-chat"
 :system-prompt "You are helpful."
 :tool-registry registry
 :tool-executor executor
 :max-turns 24)
```

- Tool definitions: `make-tool-definition`, `make-tool-parameter`, `make-tool-registry`, `tool-registry-register`.
- Actuators: `make-tool-executor`, `tool-executor-register`, `tool-executor-register-permission`, `tool-executor-set-guards`, `tool-executor-set-sandbox`, `tool-executor-metrics`. `tool-executor-set-approval-hook` and `tool-executor-set-question-hook` are standalone/embedding helpers only; runtime/plugin paths use scoped interaction providers.
- Permissions: `make-tool-permission` (read/write root directory, executable program, working directory, risk level, whether approval is required).
- Approval: `make-approval-request`, allow-all/deny-all/function approval hook, or `control-approval-hook` that controls the host. Core profiles publish fail-closed `:provider/tool-approval-provider` and `:provider/question-provider` services by default; control hosts install per-agent scoped provider overrides instead of mutating shared tool executors, give scope-less agents a dedicated scope/registry overlay via `control-host-ensure-agent-scope`, provide `make-control-host-agent-scope` when constructing scoped agents, and fail closed when an agent's existing scope has no service registry.
- Boundary assists: `authorize-tool-path`, `read-tool-file`, `write-tool-file`, `run-tool-process` (path inclusion, symlink check, no shell, explicit parameters and environment variables).
- Sandbox strategy: `make-sandbox-policy`, `make-platform-sandbox-backend` (macOS seatbelt, Linux bwrap/Landlock, fail-closed if not available).

### 5.2.1 Built-in tools

The bootstrap host's `:core/builtin-tools` plugin registers the following tools by default; their definition and execution are separated and unified through permissions/approval/guard/sandbox/timeout/cancellation/audit events/indicators and the context spill pipeline:

| Tools | Parameters (commonly used) | Description and permissions |
| --- | --- | --- |
| `read` | `:path`, `:start-line`, `:max-lines`, `:max-bytes` | Read UTF-8 files in workspace/extra read-only root; row/byte limit (default 2000 rows, 200000 bytes, 1MiB max); low risk, no approval required |
| `write` | `:path`, `:content`, `:create-directories` (default `t`) | Write files in the workspace root; parent directories can be created in the authorized root; symlink escape is denied; medium risk |
| `edit` | `:path`, `:old-text`, `:new-text`, `:replace-all` | Exact text replacement; ambiguity/not found failure; medium risk |
| `apply_patch` | `:path`, `:edits` (`(:old-text ... :new-text ... :replace-all ...)` list) | Verify all replacements and write back once; medium risk |
| `glob` | `:pattern`, `:path`, `:max-results` | `*`/`?`/`**` match normal files; do not follow/return symlinks; results are relative to the search base; low risk |
| `grep` | `:pattern`, `:path`, `:include`, `:fixed-strings` (default `t`), `:ignore-case`, `:max-matches`, `:max-line-chars` | Default literal substring; `:fixed-strings nil` Enable small regex (`.` `*` `+` `?` `^` `$`, escapes, character classes/ranges); `include` Match by filename without `/`; skip symlinks/binaries; low risk |
| `bash` | `:command`, `:working-directory`, `:timeout`, `:environment`, `:max-output-bytes` | `/bin/sh -c` One-time command; working directory must be within the workspace root; clean explicit environment variables (default only `LANG=C`); timeout/collaboration cancellation/process tree cleaning/sandbox packaging; output truncated by stream; high risk, approval required by default |
| `web_fetch` | `:url`, `:timeout`, `:max-bytes`, `:pdf-pages`, `:max-pdf-pages` | Subject to `:web` domain name/private network/redirect/byte/timeout and sandbox network policy; extracts HTML to Markdown and PDF to text (native uncompressed streams plus optional `pdftotext` fallback) with `[page N]` markers and `pages:`/`extractor:`/`total-pages:`/`unread-pages:` metadata, preserves raw responses as `:web-content` artifacts (base64 for PDF/binary), and wraps output as untrusted external content; `web-transport` can be injected, default binary-safe curl fallback; low risk |
| `web_search` | `:query`, `:limit`, `:topic`, `:time-range`, `:days`, `:start-date`, `:end-date`, `:include-domains`, `:exclude-domains` | Requires configured search backend (`:tavily` or `:brave` + endpoint/environment credentials), an injected `:web-search-function`, or a search MCP server; supports news/time/domain filters depending on backend, preserves `published_date`/`score` when returned, and marks results as untrusted; low risk |
| `ask_user_question` | `:prompt`, `:options`, `:context` | By controlling the host's question round-trip blocking and waiting for answers; supports timeout/run cancellation; fails to close when question hook is not configured; low risk |
| `read_artifact` | `:locator`, `:offset`, `:max-bytes` | Read M10 spill artifacts to the content store (such as large tool output), there is an offset/byte limit; low risk |

Description:

- High risk `bash` has `requires-approval-p t` by default. Embedded/host invocation can inject an approval hook; when running through the control host or CLI terminal, the control client/terminal prompts for approval (non-interactive running automatically rejects and explains). `approval-policy :never` rejects calls that require approval.
- `ask_user_question` relies on the question hook installed by the control host; if `runtime-create-agent` is used directly without a hook, an error will be returned. Control automatic installation when host creates/registers agent.
- Testing/embedding scenarios can use `ailh-builtins:make-function-web-transport` to inject HTTP transport, inject a web search function through built-in tools plugin configuration or a custom plugin factory, and use `allow-all-approver` or other approval hook strategies.
- When large files/tools output more than `:spill-max-inline-bytes` of `:context`, they will be spilled into artifacts by context management, and the model can be retrieved with `read_artifact`.

### 5.3 Session persistence, playback and projection

```lisp
(asdf:load-system "ailh-session")
(let* ((backend (ailh-session:make-file-session-backend
                 :directory #P"/tmp/ailisp-harness-sessions/"))
       (handle (ailh-session:open-session-handle
                backend "demo" :mode :write)))
  (unwind-protect
       (progn
         (ailh-session:session-handle-append-event handle event)
         (ailh-session:session-handle-flush handle)
         (ailh-session:session-handle-projection handle))
    (ailh-session:session-handle-close handle)))
```

Available session capabilities include: `session-handle-append-event(s)`, `session-handle-flush`, `session-handle-checkpoint`, `session-handle-materialize`, `session-handle-read-events`, `session-handle-fork`, `session-handle-search`, `session-handle-projection`, `session-log-recover`, `session-log-model-messages`, `session-log-project-trace`, plugin-composition helpers (`+session-plugin-composition-metadata-key+`, `validate-session-plugin-composition`, `migrate-session-plugin-composition`, `session-metadata-plugin-composition`, `session-metadata-with-plugin-composition`, `session-plugin-composition-report`, `assert-session-plugin-composition-compatible`, `session-replay-plugin-composition-report`; `ailh-boot:bootstrap-host-plugin-composition` captures the active host composition), and session fixtures Record/playback. `session-fork`, `session-service-fork`, `session-service-import`, `session-handle-export-data`/`session-handle-export-markdown`, and `session-service-export-*` accept optional `:plugin-composition` to validate against and migrate to the current host composition. The file backend uses immutable generation + journal, checksums, torn-tail recovery and v1→v2 migration. Session is currently the only persistent business core; Context is provided by core context plugin services that obtain history through session event projection rather than building a separate persistent business data model.

### 5.4 Skill, task, Workflow, Subagent

```lisp
(asdf:load-system "ailh-orchestration")
(asdf:load-system "ailh-orchestration-runtime-protocol")
(asdf:load-system "ailh-orchestration-runtime")
(asdf:load-system "ailh-skills")
(asdf:load-system "ailh-workflow")
```

- **Skills** (`ailh-skills`, `src/skills/`, `:core/skills` plugin): `make-skill`, `make-skill-registry`, `select-skill(s)`, `render-skill-prompt`, `load-skill-file`, `load-skill-registry`, plus `make-skill-layer`/`make-skill-catalog` hierarchical directories, scopes and lazy loading `:skill` tools. `skill.sexp` uses a property list (such as `:id :name :description :instructions`/`:instructions-file :keywords :metadata`) and discovers `skill.sexp` in the directory.
- **Task/Plan**: `task-store-create`/`task-store-update`/`task-store-query`, `task-projection`, task tool (`:task_create`, `:task_update`, `:task_query`); RFC-0003 Complete task life cycle: status `:created`/`:queued`/`:assigned`/`:running`/`:waiting`/`:paused`/`:completed`/`:failed`/`:cancelled`/`:blocked` (Keep the old `:pending`/`:in-progress`), `valid-task-transition-p`/`task-terminal-status-p`, `task-result` with structured errors, and `task-store-transition`/`task-store-queue`/`task-store-assign`/`task-store-start`/`task-store-wait`/`task-store-pause`/`task-store-resume`/`task-store-block`/`task-store-requeue`/`task-store-complete`/`task-store-fail`/`task-store-cancel`; `:todo_write`, plan mode, goal; job manager and `:job_list`/`:job_status`/`:job_run`.
- **Workflow** (`ailh-workflow`, `src/workflow/`): `make-workflow-step`, `make-workflow`, `make-workflow-registry`, `run-workflow`; step template supports `{{input}}`, `{{previous}}`, `{{step:ID}}`; `:event-log` can be passed for persistent operation, supported `:cancellation-token`, `:approval-hook`, `:output-parser` and `resume-workflow` (recovered from next unfinished step by persistence projection). Versioned DAG workflows add `make-workflow-activity`, `make-workflow-version`, `make-workflow-version-registry`, `run-workflow-version`, `resume-workflow-version`, `workflow-version-decide`, `workflow-version-signal`, supporting branch/parallel waves/retry/timeout/approval/timer/signal/compensation. See [architecture.md](./architecture.md) for details.
- **Subagent**: `make-subagent`, `run-subagent`, `run-subagent-tasks` (independent sub-context, turn/tool budget, fork history; `make-subagent` requires explicit tool registry/executor collaborators, optional `:agent-loop` selects the execution loop, and scoped tool/provider registries honor their `-for-scope` generics), plus managed subagent provider, asynchronous handle, message/interrupt/wait/cancel and persistent sub-session. `:core/subagent-manager` requires and resolves the `:agent-loop` service and fails closed when it is unavailable.
- **RFC-0005 Collaboration and selection**: `make-agent-group`/`start-agent-group`/`add-agent-to-group`/`coordinate-agent-group`, `make-coordination-strategy` (sequential/parallel/hierarchical/supervisor-worker/debate-revi ew/blackboard/dynamic), `run-coordination-strategy`, `make-blackboard`/`blackboard-publish`/`blackboard-update`, `aggregate-results`; `make-security-manager`/`make-security-policy`/`make-security-principal` Use `:security-manager`/`:principal` context to select authorization, `make-coordination-budget-feedback`/`coordination-budget-feedback-snapshot` record agent-by-agent usage and load, `coordination-budget-feedback-sync-execution-ledger`/`coordinator-sync-execution-ledger`/`coordinator-record-agent-usage` synchronize execution of back-end ledger or update feedback; persistent use `project-agent-groups`/`restore-agent-group`, `project-blackboards`/`restore-blackboard`, `project-coordination-runs`/`restore-coordination-run`, non-finalized operation reverts to `:interrupted`/`:recoverable-p`.
- **RFC-0006 Capability and Execution Ledger**: used on `make-security-manager` `issue-capability`/`register-capability`/`find-capability`/`list-capabilities`/`validate-capability`/`effective-capabilities`/`delegate-capability`/`revoke-capability` (supports action/constraint/expiry narrowing and `:max-depth` Delegation strategy, cascaded revocation, ancestor revocation/expiration detection, `:session-id`/`:task-id`/`:agent-id` convenience constraints, `capability-constraint`); delegation evaluates strategy `:capability-delegate`/`:capability-grant` and carries the decision through `capability-delegation-denied` on rejection; capability with revocation strategy `:prevent-new` (default)/`:cancel-active`/`:terminate-active` can be monitored for cancellation through `register-capability-revocation-listener`/`unregister-capability-revocation-listener`. `execute-with-service` will call the backend cancellation/termination hook according to the policy for active execution. `make-execution-request` supports `:capability-token` (capability object or id) and non-negative real `:resource-limits` (such as `:max-output-bytes`/`:max-tokens`). `execute-with-service` verifies capabilities and reads `execution-service-usage-ledger` before policy evaluation, tracking `execution-service-active-executions`, execution `execution-service-cancel-capability`, and limit the signal by profile/request after submitting the usage `resource-limit-exceeded`; `make-execution-usage-ledger`/`execution-usage-ledger-record`/`execution-usage-ledger-check`/`execution-usage-ledger-reserve`/`execution-usage-ledger-commit`/`execution-usage-ledger-release`/`execution-usage-ledger-reserved-usage`/`execution-usage-ledger-reservations`/`execution-usage-ledger-backend-usage`/`execution-usage-ledger-agent-usage`/`execution-usage-ledger-principal-usage`/`execution-usage-ledger-snapshot`/`execution-usage-ledger-data`/`execution-usage-ledger-from-data` Manage backend-level budgets, reservations to be submitted, and usage records; `execution-result-usage` extracts `:executions`/`:turns`/`:tool-calls`/`:tokens` and CPU/wall clock/memory/disk/output/network and other indicators. The function backend and local process backend will automatically report the time consumption/number of processes/output bytes. Policy results are synchronized into selection feedback and root budget via `:execution-usage` metadata or explicit ledger. Isolation and quota boundaries: `prepare-execution-isolation`/`validate-execution-isolation`/`execution-request-isolation-plan` generate and verify `execution-isolation-plan` (`backend-enforces-resource-p`, `backend-declared-isolation-level`, `backend-declared-resource-enforcement`), request metadata `:require-backend-quota-enforcement`/`:require-backend-isolation-p`/`:require-isolation-level` can force the backend native quota and isolation level, failure signal `execution-quota-unsupported`/`execution-isolation-unsupported`; the container adapter provides `make-container-sandbox-execution-profile`, `make-container-profile`/`validate-container-profile` (reject privileged/root/writable root/host mount/host network/danger capability/missing digest or seccomp), `make-function-container-driver`/`make-unavailable-container-driver` and `make-container-execution-backend`; provided by the remote worker adapter `make-remote-worker-execution-profile`, `make-worker-registry`/`register-worker`/`discover-workers`/`validate-remote-execution-message`/`remote-execution-payload-digest`, `make-function-remote-channel` and `make-remote-worker-execution-backend`.
- **Orchestration product entry**: consumer code resolves the `:orchestration-runtime` service through `ailh-orchestration-runtime-protocol`; the core `:core/orchestration` plugin is implemented by `ailh-orchestration-runtime`. `orchestration-runtime`/`make-orchestration-runtime` bind catalog, workflow registry, subagent manager and runtime tool registry/executor to sessions; `orchestration-tool-definitions`/`orchestration-register-tools` register model tools; `orchestration-session-state-for` Create persistent task/task manager; `load-workflow-file`/`load-workflow-registry`/`workflow-from-descriptor` Safely read `workflow.sexp` (key `:id :description :steps :metadata :max-turns`, step key `:id :description :prompt :skill-id :max-turns :metadata`); `run-orchestration-workflow`/`resume-orchestration-workflow`/`orchestration-workflow-result-summary` Execute/recover and output structured snippets; `project-orchestration-state` summarizes todos/plan/goal/tasks/jobs/workflow-runs/subagents/skill-catalog/agent-groups/blackboards/coordination-runs.

### 5.5 Plug-in

Plugins are CLOS `plugin` subclasses and are loaded via the `plugin.sexp` description:

```lisp
(:id :hello
 :system "ailh-plugin-hello"
 :factory "AILH-PLUGIN-HELLO:MAKE-HELLO-PLUGIN"
 :description "Reference plugin providing a configurable greeting service, scoped contribution, and typed event response."
 :version "1.0.0"
 :runtime-min-version "0.3.1"
 :manifest-version 1
 :service-contracts ((:id :hello/greeting :version "1.0")))
```

Plugins can declare required or optional service injections alongside the
existing `:depends-on` plugin dependencies:

```lisp
:required-service-injections (:prompt-registry
                              (:id :security-manager :contract-version "1.0"))
:optional-service-injections ((:id :diagnostics))
```

A service injection entry is either a service-id symbol (default contract
version `"1.0"`) or a plist `(:id SERVICE-ID :contract-version STRING)`.
Duplicate service ids, a service listed as both required and optional, invalid
or unknown keys, non-dotted contract versions, and injecting a service the
plugin itself provides in `:service-contracts` are rejected during validation.
Manifests without service injections continue to work unchanged with their
existing `:depends-on` and version-requirement declarations.

Manifests may also declare `:metadata`, a property list of safe declarative
metadata. The known `:runtime-config` entry supports runtime-value `:bindings`
for row `:config` defaults and an optional `:variant` plugin-id replacement;
its structure is validated and explicit row `:config` takes precedence.

Manifests may also declare `:permissions`, a list of permission keywords such
as `(:security)` or `(:execution)`. External plugins that provide or replace a
protected service (security, execution, approval, policy, or session
persistence) must declare the contract's required permission and be explicitly
listed in the profile's `:trusted-plugins` list; built-in core plugins are
trusted by construction. An unauthorized provider fails closed during profile
composition, activation, or runtime provision, and runtime provision signals
`protected-service-violation`. `plugin why/doctor` reports `permissions`,
`protected-services`, and any missing-permission or authorization issues.

At runtime, required service availability drives activation. A contract is
compatible when its major version matches and the available version is greater
than or equal to the requested version. Plugins missing required services enter
`:waiting` without running initialize/start; plugins missing optional services
start as `:degraded`. Service registration/removal emits
`:kernel/service-available`/`:kernel/service-unavailable` typed events and
reconciles activation: waiting plugins start when services appear, required
service removal stops consumers into `:waiting`, and optional service removal
degrades without restarting. Duplicate providers signal
`plugin-service-conflict`; service cycles signal `plugin-service-cycle`.
Lifecycle observers additionally receive `:waiting`, `:degraded`, and
`:recovered` events whose `data` identifies missing services or dependencies.

For every declared required or optional injection the kernel maintains a
tracked service handle (`plugin-service-handles`, `plugin-service-handle`,
`current-plugin-service-handle`). Handles expose the injection id, contract
version, required flag, owner plugin, live availability, current provider id,
generation, and resolution count through `service-handle-report`; they never
cache a service value. Plugins resolve through `service-handle-resolve` or
`plugin-resolve-service` (with `:optional t` for optional injections), which
query the current kernel service registry on every call. Plugins that cache
resolved component references during `plugin-start` must clear them in
`plugin-stop` so a restart rebinds them; the core security, execution, model
gateway/provider, tool, context, and orchestration runtime plugins follow this
contract.

Replacing or upgrading an active provider stops active consumers whose required
or optional injections reference any changed service contract in reverse start
order, stops and swaps the provider, starts the replacement, then restarts the
affected consumers in start order (including transitive service consumers).
Consumers re-resolve via their handles during restart, so provider replacement
changes consumer behavior. If required services are not restored, replacement
fails explicitly with `plugin-service-rebind-error` (wrapped by
`plugin-replace-error`), stops any replacement-restarted consumers, and
restores and restarts the old provider and its consumers. Restored replacements
emit typed `:kernel/service-rebound` events; optional consumers restarted
without their optional service become `:degraded`.

`make-kernel-snapshot` exposes per-plugin `:waiting-reasons`,
`:degraded-reasons`, and `:service-providers` diagnostics; `kernel-health-check`
reports waiting/degraded plugins with the same reasons and top-level
`:waiting-plugins`/`:degraded-plugins` ids. Failed plugins are reported
`:unhealthy` with an `:error` cause and a `:plugin-failed` issue. Management
`plugin why`/`plugin doctor` and health reports report
`:waiting-for-services`/`:degraded-services`/`:plugin-failed` issues with
provider details and failure causes, including failed plugins after startup
rollback.

Contexts and scopes support child hierarchies. `make-context :parent` or
`context-child` creates a child context whose lookups fall back to its parent;
local `context-set` overrides are isolated and `context-remove` reveals the
parent value again. `context-dispose`/`with-context` dispose children in reverse
creation order and reject subsequent access with `context-disposed`. Scopes
created under a scope with a context/service registry automatically own a child
context and a local service-registry overlay; `scope-context`,
`scope-service-registry`, and `scope-provide-service` expose local context and
service overrides. Disposing a scope deterministically removes effects,
contributions, owned contexts, and local service overrides, restoring parent
lookup even when a disposer fails (`scope-disposal-error` reports collected
failures after cleanup).

Plugins publish tool, prompt, provider, and skill contributions with
`plugin-contribute`, either in their own plugin scope (default) or in an
explicit target scope such as the kernel root scope; stop/unload/failed start
always removes the contribution. `:replace t` replaces an existing same-id
contribution in that scope; without it, duplicates signal
`duplicate-scope-contribution`. Contribution values are validated per
namespace before registration and invalid values signal
`invalid-plugin-contribution`. Tool, prompt, provider, and skill registries
created with `:scope` resolve scoped contributions over local definitions and
fall back to local definitions after the attached scope is disposed.

Plugin lifecycles bind a `:plugin` effect fiber over the plugin scope so
context key updates, service definitions, event listeners, tool
definitions/handlers/permissions, local or scoped provider definitions, prompt
sections, skills, and scoped contributions all register reversible effects
through one ownership path. `plugin-stop` no longer repeats
cleanup for effect-managed resources; stopping, unloading, or rolling back a
failed start/transaction disposes the scope's effects in reverse order.
`plugin-info-owned-effects`, `kernel-plugin-owned-effects`, and
`plugin-transaction-owned-effects` expose detached summaries (description,
owner, disposed/failed state, condition), and control/management plugin and
transaction inspection reports include them as `:owned-effects`.

`make-kernel-snapshot` and control/CLI diagnostics expose plugin states
(`:plugin-states`), the effective service graph (`:service-graph`, including
provider/dependency/consumer edges and missing required/optional services), and
scoped contribution summaries (`:scoped-contributions`). Kernel health issues
detail waiting/degraded/unhealthy/failed plugins with reasons, provider
diagnostics, and lifecycle failure causes; `describe-kernel`, `render-kernel`,
`render-plugins`, `health`, and `diagnostics summary` render those details.

```lisp
(let* ((catalog (ailh-kernel:make-plugin-catalog
                 :descriptors
                 (ailh-kernel:discover-plugin-descriptors #P"examples/plugins/")))
       (kernel (ailh-kernel:make-kernel)))
  (ailh-kernel:catalog-load-plugin catalog :hello :kernel kernel)
  (ailh-kernel:kernel-start kernel)
  (ailh-kernel:context-resolve-service
   (ailh-kernel:kernel-context kernel)
   :hello/greeting))
```

The `:hello` reference plugin also registers the `:hello/greeting` kernel service, contributes `:hello`/`:greeting` in its plugin scope, and answers `:hello/greet` typed events (with optional `:recipient` data) while started. Its source in `examples/plugins/hello/` shows declarative configuration, lifecycle hooks, reversible effects, and disposal; it depends only on `ailh-kernel`.

Plug-ins can declare configuration schema, dependency/version constraints, services, hierarchical scope resources (tool/provider/skill/prompt, etc.), effect disposer, and support transactional start/stop/unload/replace.

Local plugin repository (default `$XDG_DATA_HOME/ailisp-harness/plugins/`, fallback `~/.local/share/ailisp-harness/plugins/`):

```lisp
(asdf:load-system "ailh-control")
(let* ((store (ailh-management:make-plugin-store))
       (kernel (ailh-kernel:make-kernel)))
  (ailh-management:plugin-install store #P"examples/plugins/hello" :force t)
  (ailh-management:plugin-why store :hello :kernel kernel)
  (ailh-management:plugin-doctor store :kernel kernel)
  (ailh-management:plugin-reload store :hello :kernel kernel)
  (ailh-management:management-health-report
   runtime :kernel kernel :plugin-store store))
```

Boot failures fail fast with stable diagnostic codes
(`:bootstrap/missing-service`, `:bootstrap/disabled-required-plugin`,
`:bootstrap/provider-incompatible`, `:bootstrap/bundle-error`,
`:bootstrap/partial-startup`, `:bootstrap/missing-required-plugin`) and clean
up started plugins/scopes and host services. The same issues appear in
`health`, `plugin doctor`, and `--dump-config` output under diagnostic/issue
fields and readable text with lowercase codes.

`plugin-install` transactionally copies the local directory containing `plugin.sexp` to the repository (`plugin-install-system` writes a manifest for an existing ASDF system); `plugin-reload` uses transactional replacement for registered kernel plug-ins, otherwise the plug-in is registered; `plugin-restart` only starts stopped kernel plug-ins. `plugin why/doctor` reports manifest/ASDF/factory/dependencies/loading/registration/status, permissions/protected-service diagnostics and issues; ASDF/factory checks dependencies on the current Lisp image.

### 5.6 MCP and LSP

```lisp
(asdf:load-system "ailh-integrations")
(let* ((config (ailh-integrations:make-mcp-server-config
                :id "filesystem"
                :transport :stdio
                :command "/usr/local/bin/mcp-server-fs"
                :arguments '("/workspace")
                :working-directory "/workspace"
                :timeout 10))
       (manager (ailh-integrations:make-mcp-manager
                 :servers (list config)))
       (registry (ailh-tools:make-tool-registry))
       (executor (ailh-tools:make-tool-executor)))
  (unwind-protect
       (ailh-integrations:mcp-manager-start
        manager :registry registry :executor executor)
    (ailh-integrations:mcp-manager-close manager)))
```

- MCP: supports stdio and Streamable HTTP (JSON/SSE); `make-mcp-server-config` can be configured with allow/deny filtering, `:tool-loading-policy :eager/:lazy`, read-only automatic approval/write approval required, and M25.4's `:authorization`/`:roots`/`:sampling-policy`/`:sampling-max-tokens`/`:elicitation-policy`; the tool id is in the form `MCP__<SERVER>__<TOOL>`; resource tool `list_resources`/`read_resource`; server instructions can be used as prompt sections. M25.4 also provides prompt tools (`LIST_PROMPTS`/`GET_PROMPT`), subscription tools (`SUBSCRIBE_RESOURCE`/`UNSUBSCRIBE_RESOURCE`/`POLL_NOTIFICATIONS`), stdio server-side elicitation/sampling/roots callbacks and HTTP OAuth/bearer authorization (see 5.10 for details).
- LSP: `make-lsp-server-config` (absolute executable, working directory, `:workspace-roots`, language id, timeout) + `make-lsp-manager` + `lsp-manager-start :registry ... :executor ...`, installs five read-only navigation tools (`:lsp_definition`, `:lsp_references`, `:lsp_document_symbols`, `:lsp_workspace_symbols`, `:lsp_diagnostics`) as well as M25.4's nine document synchronization/editing tools (see 5.10, 14 in total). The path must be located in the workspace and passed permission check; application editing tools need to be approved and read and write the root directory.
- MCP/LSP tools are common pipeline tools. After permissions/approval/guard/cancel/audit, the output can be spilled into artifacts by M10.

### 5.7 External Protocol Adapter

```lisp
(asdf:load-system "ailh-control")
;; ACP stdio server over a control host (provider/model defaults required)
(let* ((host *control-host*)
       (acp (ailh-protocols:make-acp-server
             :host host :provider-id :fake :model "fake-model" :max-turns 24)))
  ;; Usually called from CLI `serve acp` with streams:
  (ailh-protocols:acp-serve-stream
   acp :input *standard-input* :output *standard-output*))
;; SDK JSON-RPC stdio endpoint
(let ((sdk (ailh-protocols:make-sdk-server :host *control-host*)))
  (ailh-protocols:sdk-serve-stream
   sdk :input *standard-input* :output *standard-output*))
```

- The adapter calls `control-host-request` via `make-control-adapter` using the controlling host's local token, without bypassing the M16 session/agent/approval/issue/event status, and without modifying the kernel, runtime, or default TUI paths.
- JSON-RPC 2.0 line protocol: standard error codes `-32700`/`-32600`/`-32601`/`-32602`/`-32603`; control error mapping is `-32602` (invalid-request), `-32601` (unknown-method), `-32004` (not-found), `-32001` (unauthorized), other `-32000`, and `control_code`/`details` in error `data`.
- ACP: `initialize` declares protocolVersion 1, `agentInfo`, `loadSession`, prompt/mcp capabilities; `session/new` creates a persistent control session + streaming agent (agent/model/max-turns from adapter/profile); `session/load` restores the session and uses `user_message_chunk`/`agent_message_chunk` plays back existing text; `session/prompt` only accepts text content blocks, starts an asynchronous control run and converts `:assistant.delta`/tool events into `session/update`'s `agent_message_chunk`, `agent_thought_chunk`, `tool_call`, `tool_call_update`, and finally returns `stopReason` (`end_turn`/`cancelled`/`max_turn_requests`); `session/cancel` (notification or request) maps to control `:agent/cancel`; tool approval passes server→client's `session/request_permission` and control `:approval/decide` round trip (allow_once/reject_once). Non-empty ACP `mcpServers` will be rejected (MCP please configure it in profile); interactive questions will automatically answer the "not supported" prompt.
- SDK JSON-RPC: `initialize`, `ping`, `shutdown`, `control/call` (params are `{"method":"session/create","params":{...}}`) and direct method dispatch (such as `session/create`, `session/list`, `snapshot`); JSON params are converted to control plist, and control results are converted to snake_case JSON. Minimum client: `make-json-rpc-client`, `json-rpc-client-request`, `json-rpc-client-call`, `json-rpc-client-notifications`.
- Control `:agent/create` Added optional parameter `:streaming-p` (default nil) for the adapter to enable streaming events; the existing caller will not be changed.

### 5.8 Multimodal Attachment

```lisp
(asdf:load-system "ailh-session")
;; Directly create bounded attachment repositories and convert them into user content blocks
(let* ((store (make-attachment-store :max-image-bytes (* 2 1024 1024)))
       (attachment (attachment-store-ingest-file store "chart.png" :kind :image))
       (block (attachment-to-image-block attachment :alt-text "AAPL chart")))
  (list (attachment-id attachment)          ; att-<digest>
        (attachment-locator attachment)     ; attachment://att-...
        (image-block-data block))) ; base64 (default include-data t)
;; Get the shared attachment repository from the runtime
(let ((store (runtime-attachment-store runtime)))
  (attachment-store-summary store))
;; User messages/requests can carry ordered text/image/file content blocks
(make-user-message "Please analyze this picture"
                   :content-blocks (list (attachment-to-image-block attachment)))
```

- Added attachment support (owned by the shared `ailh-content` system in `src/content/`): base64 codec, FNV-1a digest, PNG/JPEG/GIF/WebP sniffing, `attachment` and memory/file backend `attachment-store` (default 8 files/2 MiB images/1 MiB files/4 MiB total, digest-derived ids to deduplicate, validated `.bytes`/`.meta` secure S-expression files loaded fail-closed as `attachment-corrupt`), `attachment-to-image-block`/`attachment-to-file-block`.
- `image-block`/`file-block` Add optional non-empty base64 `:data`; user messages can carry ordered text/image/file blocks; system/developer/tool ​​still rejects content blocks. session snapshot, recorded/fake provider and request digest retain `:data` if present (omitted when nil for compatibility with existing fixtures/digest).
- Provider conversion: Added `make-audio-block`, `make-video-block`/`make-video-frame`, `make-document-block`, `make-json-block`, `make-refusal-block`, `make-untrusted-text-block`, `make-tool-result-block`, support session/serialization, recorded fixture, stream block and message digest; role verification rejects system/developer Reasoning/tool-call/tool-result in content block, user message. The `supports-audio-p`/`supports-video-p`/`supports-documents-p` and `:audio`/`:video`/`:documents` features are added to the capability catalog. The gateway will verify the capabilities in blocks. Provider conversion: DeepSeek output `text`/`image`/`document` (`file`/`document`), `json`/`refusal`/`untrusted-text` with text payload explicit conversion, audio/video fail-closed; OpenAI-compatible output `text`/`image_url`/`file` (`file`/`document`)/`input_audio` (audio requires inline data and format), `json`/`refusal`/`untrusted-text` explicitly converted to text, video or audio without inline data fail-closed; the refusal field in the response resolves to a refusal block. Ordinary text messages without content blocks retain the original string payload.
- Runtime/profile: the built-in attachment plugin builds the shared store from `:attachment-*` profile configuration; programmatic embedding can inject an `:attachment-store`; `runtime-attachment-store` exposes the shared store, and the built-in tool registration is shared with `read_image`; the effective configuration/schema/diagnostics contains `:attachments` information.
- `read_image` built-in tools: low risk, only read the root directory, no approval required; verify the workspace path and image format through the unified executor's permissions/sandbox/audit pipeline, write to the shared store, and return JSON Description (`attachment_id`/`locator`/`kind`/`media_type`/`name`/`size`/`digest`/`alt_text`). Note that it returns metadata/locator, does not directly use the image as an image block visible to the model, and does not do OCR.
- Control host: `:agent/prompt` supports optional `:content-blocks` security wire plist (`:type` is included with `:text`/`:image`/`:file` `:uri`/`:media-type`/`:alt-text`/`:name`/`:size`/`:digest`/`:data`, etc.); `control-host-start-agent-prompt`/`control-host-prompt` supports `:content-blocks` content block objects, and allows empty prompt strings when content blocks exist. The control wire's inline base64 data is still subject to the upper limit on the control protocol string length; the in-process CLI path does not obey this limit.
- Known boundaries: Attachments are bounded local base64/file payloads (no OCR/visual analysis/SVG/auto elimination); inline `:data` appears in both content blocks and session snapshots (about 4/3 bloated and duplicated with file store); OpenAI file blocks are downgraded to text placeholders without inline data; ACP prompt still only supports text.

### 5.9 Advanced Execution

```lisp
;; Profile/plist example (safe S-expression, can be placed in profile)
;; (:terminal (:max-sessions 4 :max-buffer-bytes 262144 :max-output-bytes 65536
;;             :default-mode :auto)
;;  :run-code (:enabled t :timeout 30 :max-source-bytes 65536
;;             :languages ((:name :python3 :executable "/usr/bin/python3"
;;                          :arguments ("-I" "{script}") :extension "py")))
;;  :worktrees (:directory ".ailisp-harness/worktrees" :max-worktrees 8))

;; Programmatic runtime from the active plugin service registry
(let* ((runtime (ailh-runtime:make-runtime
                 :context context
                 :config config
                 :scope (ailh-kernel:kernel-root-scope kernel)
                 :service-registry
                 (ailh-kernel:kernel-service-registry kernel))))
  (ailh-runtime:runtime-execution runtime))
```

- `ailh-execution-adapters` system (`src/execution/adapters/`): `terminal-config`/`terminal-manager`, `run-code-config`/`run-code-adapter`, `worktree-config`/`worktree-manager`, `browser-adapter`/`computer-use-adapter` protocols and function adapter, optional `:provider/browser-adapter`/`:provider/computer-use-adapter` provider plugins, `advanced-execution` facade/report; `ailh-tools` depends only on the execution core protocol.
- New built-in tools (`src/builtins/advanced.lisp`, standalone `ailh-builtins` system; all use unified permissions/approval/sandbox/audit/timeout cancellation/output spill Pipeline): `terminal_open`, `terminal_send`, `terminal_read`, `terminal_close`, `terminal_list`, `run_code`, `browser`, `computer`, `worktree_create`, `worktree_enter`, `worktree_exit`, `worktree_list`, `worktree_remove`.
- Terminal: `:auto` uses PTY by default when SBCL POSIX is supported, otherwise pipe; each session has a background reader thread and a bounded pending buffer (the oldest character is discarded when full and marked truncated), `terminal_send` delivers output after a cancelable shard wait, `terminal_close`/`runtime-close` cleans up the process tree; output overruns can trigger context spill/artifact handling.
- `run_code`: Language must be an absolute executable in the configuration + `{script}` parameter template; found by default `:shell`, external SBCL `:lisp` (explicit `--core` to fit clean env), and `:python3`/`:node` when present. Script temporarily writes to active workspace's `.ailisp-harness-run-code-*` file and deletes with `unwind-protect`; passes `run-tool-process` with clean `LANG=C` environment, permissions executable allowlist, fail-closed sandbox, timeout/cancel execution, output with `language`/`exit_code`/stdout/stderr boundary markers. The code is never eval'd in the host Lisp image, and tool callbacks are not bridged directly into the child process (to avoid bypassing approvals).
- Browser/computer: `browser` tool executes `open/navigate/snapshot/click/type/screenshot/close` (`:url`/`:selector`/`:text`/`:session-id`) via `:action`; `computer` executes `screenshot/click/type/key` (`:x`/`:y`/`:button`/`:text`/`:key`). The default disabled adapter fail-closed; browser `open/navigate` only accepts HTTP(S) URLs and is subject to sandbox `:allow-network-p`; both are high risk and require approval; return JSON results. Trusted embedders can supply `make-function-browser-adapter` / `make-function-computer-use-adapter` through `make-browser-adapter-provider-plugin` / `make-computer-use-adapter-provider-plugin` (published as `:browser-adapter` / `:computer-use-adapter` services) or explicit `make-execution-core-plugin` constructor injection. Runtime and plugin composition resolve these services through the kernel service registry; no context key is used.
- Worktree: `worktree_create` (optional `:branch`) creates a real git worktree in the relative directory of the safe workspace; `worktree_enter`/`worktree_exit` switches the active workspace of the current agent, and then files/search/pictures/bash/terminal/run_code are parsed according to the active worktree; `worktree_list`/`worktree_remove` View/delete; `worktree_create`/`remove` high risk requires approval; non-git repositories, duplicate/illegal names, quantity exceeding limits, and symlink escapes are rejected.
- Runtime configuration: `:terminal`/`:run-code`/`:worktrees` enter valid core runtime configuration, schema and diagnostics (`:execution`); execution backend providers are selected through `:provider/execution-*` plugin rows, optional browser/computer-use adapters through `:provider/browser-adapter`/`:provider/computer-use-adapter` rows, while `make-runtime` resolves execution through the kernel service registry with no direct-constructor fallback. `runtime-close` closes the terminal and active browser session. macOS Seatbelt profile additionally allows `/dev/null` to write (required for git to run).

### 5.10 MCP advanced capabilities and LSP document editing

```lisp
;; MCP advanced configuration example (only HTTP supports :authorization; stdio disabled)
(let ((config (ailh-integrations:make-mcp-server-config
               :id "quant-mcp"
               :transport :http
               :url "https://mcp.example.com/rpc"
               :authorization (list :type :oauth-client-credentials
                                    :token-url "https://auth.example.com/token"
                                    :client-id "ailisp-harness"
                                    :client-secret-env "QUANT_CLIENT_SECRET"
                                    :scope "mcp.read")
               :roots (list "/Users/me/quant-workspace")
               :sampling-policy :allow
               :sampling-max-tokens 1024
               :elicitation-policy :ask)))
  ;; Available at runtime: :mcp-sampling-provider/:mcp-sampling-model to build provider processor
  (ailh-integrations:mcp-server-config-authorization config))

;; MCP client advanced API (manager also provides corresponding tools)
(ailh-integrations:mcp-client-list-prompts client)
(ailh-integrations:mcp-client-get-prompt client "analyze" '(("symbol" . "AAPL")))
(ailh-integrations:mcp-client-subscribe-resource client "market://quotes/AAPL")
(ailh-integrations:mcp-client-poll-notifications client :timeout 1.0)
(ailh-integrations:mcp-client-clear-notifications client)
(ailh-integrations:mcp-client-set-roots client '("/Users/me/quant-workspace"))

;; MCP manager injects elicitation/sampling handler (can also be provided by runtime provider handler)
(ailh-integrations:make-mcp-manager
 :servers (list config)
 :elicitation-handler (lambda (request) (list :action :accept :content (list :confirm t)))
 :sampling-handler (lambda (request) (list :role :assistant
                                         :content "sampled text"
                                         :model "fake-model")))

;; LSP document synchronization and editing tool (the client needs to support the corresponding capabilities; the apply tool needs approval)
;; Tools: lsp_open_document, lsp_change_document, lsp_close_document,
;; lsp_format、lsp_apply_format、lsp_rename、lsp_apply_rename、
;; lsp_code_actions、lsp_apply_code_action
(let ((manager (ailh-integrations:make-lsp-manager
                :servers (list lsp-config))))
  (ailh-integrations:lsp-tool-definitions manager)) ; 14 tool definitions
```

- **MCP prompts:** `prompts/list` pagination/description verification (parameter metadata) and `prompts/get` (string parameter verification, project text/resource/resource_link/image/audio content as bounded text); manager installs `LIST_PROMPTS`/`GET_PROMPT` tools when declaring `prompts` capabilities on the server.
- **MCP resource subscription/notification:** `resources/subscribe`/`unsubscribe`, bounded 100 notification queue; `notifications/resources/updated` and other notifications are recorded when processing the response, `mcp-client-poll-notifications` can send ping on stdio with timeout to refresh the input and then take away the notification (no background reader thread push); manager is installed when the server supports subscription `SUBSCRIBE_RESOURCE`/`UNSUBSCRIBE_RESOURCE`/`POLL_NOTIFICATIONS` Tools.
- **MCP elicitation:** Only handles `elicitation/create` initiated by the stdio server; verifies the flat basic type JSON schema (up to 32 attributes); the default processor asks the user to input a JSON object through the question hook of the current tool execution context. The legal and compliant schema is `accept`, the cancel/illegal/no hook is decline; `-32601` is returned when the capability is turned off, and the illegal schema is returned `-32602`, processor error returns `-32603`.
- **MCP sampling:** Only declare sampling capability when `:sampling-policy :allow` and processor/provider are configured; verify 1–64 text messages, systemPrompt upper limit 64 KiB, temperature [0,2], stopSequences ≤16, and limit maxTokens to the server configuration upper limit; handler returns assistant text/model/stopReason; the server will not obtain the harness tool. Runtime builds the provider processor from runtime/profile provider/model settings; programmatic embedding can inject `:mcp-sampling-handler`/`:mcp-sampling-provider`/`:mcp-sampling-model`, and read it through `runtime-mcp-sampling-handler`; this processor is retained when reloading MCP.
- **MCP roots/authorization:** `:roots` normalizes to a `file://` entry and responds to `roots/list`; `mcp-client-set-roots`/`mcp-manager-set-roots` is updated to send `notifications/roots/list_changed`. HTTP `:authorization` supports `:bearer` (`token-env`), `:oauth-client-credentials`, `:oauth-refresh` (refresh-token); the token cache expires and is invalidated with a 401 retry. The key only comes from environment variables/injection processors and will not appear in diagnostics/errors; callbacks initiated by the HTTP server are still fail-closed and are not supported.
- **LSP document synchronization/editing:** Client tracks open documents (`didOpen`/`didChange`/`didClose`/sync, monotonic version, rejects repeated synchronization without changes); new `lsp-client-format-edits`/`format-document`, `rename-edit`/`rename`, `code-actions-data`/`code-actions`, `execute-command`; `WorkspaceEdit` simultaneously parses `changes`/`documentChanges` (including version text editing and resource operation metadata); UTF-16 Position (including surrogate pairs) conversion, out-of-bounds/reverse/overlap rejection, upper limit on result size; the apply tool first performs `authorize-tool-path :write` and workspace-root inclusion checks on the selected server for each target, verifies the version of the open document, reads and writes through protected boundaries and resynchronizes the document; rejects file create/rename/delete operations. The server side `workspace/applyEdit` returns `applied:false` by default, and only the code-action command path provides authorized handlers.
- **LSP New Tools and Permissions:** `lsp_open_document`/`lsp_change_document`/`lsp_close_document`/`lsp_format`/`lsp_rename`/`lsp_code_actions` It is low-risk read-only/synchronized/preview (no approval required, read the root directory); `lsp_apply_format`/`lsp_apply_rename`/`lsp_apply_code_action` is medium-risk (requires approval, read-write root directory); if the ability is not met, return `lsp-capability-error`. `runtime-reload-lsp` removes all 14 LSP tools; LSP diagnostics include a summary of open documents.

### 5.11 Provider capability catalog, model routing, remote control and telemetry

```lisp
;; Provider capability catalog (model-capability new flag and provider-level catalog)
(let* ((capability (ailh-llm-providers:make-model-capability
                    :model "my-model"
                    :context-window 64000
                    :supports-tools-p t
                    :supports-tool-choice-p t))
       (provider (ailh-llm-providers:make-provider-from-config
                  (list :kind :openai-compatible
                        :id :my-provider
                        :model "my-model"
                        :credential-env "MY_API_KEY"
                        :model-capabilities (list capability)))))
  (ailh-llm-providers:model-capability-feature-p capability :tool-choice)
  (ailh-llm-providers:model-capability-plist capability)
  (ailh-llm-providers:provider-capability-catalog provider))

;; Example provider rows in a Profile
;; (:plugin-bundles (:core-base :core-providers)
;;  :start-plugins t
;;  :plugins
;;  ((:id :provider/deepseek
;;    :plugin :provider/deepseek
;;    :config (:provider-id :deepseek :model "deepseek-chat"
;;             :credential-env "DEEPSEEK_API_KEY"))
;;   (:id :backup-provider
;;    :plugin :provider/openai-compatible
;;    :config (:provider-id :backup :model "gpt-4o-mini"
;;             :credential-env "OPENAI_API_KEY"))))
;; Programmatic routing (the target provider must be in the registry)
(let* ((registry (ailh-llm:make-provider-registry :providers (list provider)))
       (route (ailh-llm-providers:make-routing-provider
               :id :auto
               :targets '((:provider-id :my-provider :model "my-model"))
               :fallback-on '(:timeout :transient)
               :registry registry)))
  (ailh-llm:provider-registry-register registry route)
  (ailh-llm-providers:routing-provider-last-attempts route))

;; Single user loopback control client
#+sbcl
(let ((client (ailh-control:connect-control-socket-client
               :host "127.0.0.1" :port 12345 :token "secret" :timeout 5)))
  (unwind-protect
       (progn
         (ailh-control:control-client-ping client)
         (ailh-control:control-client-call
          client :session/create :params '(:id "remote-s1"))
         (ailh-control:control-client-follow client :after 0 :limit 20))
    (ailh-control:control-client-close client)))

;; OTLP traces/metrics (session log event -> payload or export directly)
(let* ((exporter (ailh-observability:make-otlp-exporter
                  :endpoint "http://127.0.0.1:4318/v1/logs"))
       (events (ailh-session:session-log-events log)))
  (ailh-observability:session-telemetry-summary events)
  (ailh-observability:otlp-trace-payload exporter events :session-id "s1")
  (ailh-observability:otlp-metrics-payload exporter events :session-id "s1")
  (ailh-observability:otlp-export-traces exporter events :session-id "s1")
  (ailh-observability:otlp-export-metrics exporter events :session-id "s1"))
```

- **Capability Catalog:** Added new capability flags `:supports-streaming-v2-p`, `:supports-system-prompt-p`, `:supports-temperature-p`, `:supports-max-tokens-p`, `:supports-tool-choice-p`, `:supports-parallel-tool-calls-p`; `model-capability-feature-p`/`model-capability-features`/`model-capability-plist`, `provider-adapter-features`, `provider-capability-catalog`. runtime `runtime-model-report` adds `:provider-catalog`; CLI `model` displays new flags/provider features/routing targets and fallback strategies. Capabilities are still advisory metadata, not protocol guarantees.
- **Model routing:** The routing is a common provider (`routing-provider`), which can be directly selected with `provider-id`. Try the targets in order, support target `:model` coverage, `:requires` capability filtering (the capability catalog lacks corresponding models or features, skip the target; if all are unqualified, return `provider-invalid-request-error` code `:no-eligible-target`), `:fallback-on` specifies the fallback error kind (default timeout/rate-limit/transient/response/unexpected/authentication/unknown-provider, `nil` disabled). The **stream establishment phase** of `complete`, `stream`, and `stream-v2` supports rollback; errors in the middle after the stream has been established are still propagated as they are. `routing-provider-last-attempts` returns the most recent attempt record (target/provider/model/status/reason) and writes fallback diagnostics to context diagnostics (security metadata only).
- **Remote control client:** `control-client` supports existing stream (`make-control-stream-client`) or loopback socket (`connect-control-socket-client`, only `127.0.0.1`/`localhost`, optional timeout). `control-client-request` returns the verified response envelope (verification protocol version, response id association), `control-client-call` returns result or throws `control-remote-error` (including server code/details/response); the transmission/EOF/timeout error is `control-client-transport-error`. Convenience function `control-client-ping/capabilities/snapshot/follow` (follow maintenance `control-client-last-cursor`). CLI `serve socket [--port N]` binds 127.0.0.1, prints the actual port and requires a token; the `remote` subcommand supports `ping/capabilities/snapshot/follow/approvals/questions/request METHOD [--params-file FILE]`, and remote errors such as unknown/invalid/not found are mapped to the CLI exit code (2/3/1). Single-user local/SSH port forwarding scenario only, no TLS/multi-user authorization.
- **Telemetry:** `otlp-trace-payload` Constructs deterministic `resourceSpans` from session events (turn span + model/tool step subspan, trace/span/parent id, state, token attribute, `:timestamp-function` or sequence time fallback; only step-start/step-end/assistant-attempt-end produces step span); `otlp-metrics-payload` produces cumulative sum metrics (number of events, completion turn, model step, tool call/error, prompt/completion/total tokens, aggregation temporality 2, monotonic); `session-telemetry-summary` returns local summary. exporter adds `:traces-endpoint`/`:metrics-endpoint` (when not provided, it is deduced from `/v1/logs` to `/v1/traces`/`/v1/metrics` or adds `/v1/<signal>`); `otlp-export-traces`/`otlp-export-metrics` and session-handle versions are POSTed once each; CLI `export otlp --signal logs|traces|metrics` default logs. Still synchronous JSON over HTTP, no protobuf/gRPC, retry queue, per-tool-call span or distributed trace context.

## 6. Control protocol and Emacs

### 6.1 Control Protocol v1

Requests and responses use a list of properties that can be safely serialized. It is recommended to view the full list of methods via `help`/`capabilities`. Example request:

```lisp
(:ailisp-harness-control t
 :version 1
 :id "req-1"
 :token "local-secret"
 :method :snapshot
 :params nil)
```

`serve` reads and writes stdio with one S-expression request per line and one response per line. Main methods:

- `:ping`, `:capabilities`, `:snapshot`, `:follow`, `:diagnostics`, `:diagnostics/report`, `:errors`, `:inspect/error-codes`
- `:session/create/list/get/resume/query/delete/projection/search/export/fork/update/replay` (`replay` validates recorded plugin composition against the host and returns `:plugin-composition`/`:plugin-composition-report`; incompatible composition returns `:composition-incompatible`)

- `:agent/create/list/get/remove/prompt/steer/followup/cancel`
- `:approval/list/decide`, `:question/ask/list/answer`
- `:inspect/kernel`, `:inspect/plugins`, `:inspect/kernel-config`, `:inspect/kernel-config-schema`, `:inspect/kernel-services`, `:inspect/kernel-plugin-states`, `:inspect/kernel-service-graph`, `:inspect/kernel-contributions`, `:inspect/kernel-transactions`, `:inspect/store-sessions`, `:inspect/store-session`, `:inspect/agents`, `:inspect/agent-trace`
- `:inspect/plugin-tree`, `:inspect/plugin-composition`, `:inspect/service-providers`, `:inspect/waiting-reasons`, `:inspect/effective-config`, `:inspect/health` (bootstrap-host plugin tree, effective plugin composition snapshot with plugin IDs/versions/service providers/contract versions, provider diagnostics, waiting/degraded reasons, effective profile/runtime/tree config, and combined kernel/bootstrap health; also included in `:diagnostics`/`:diagnostics/report`)

Protocol features: local bearer token, event ring buffer and cursor reconnection (if it falls behind, `resync-required` will be returned and the snapshot needs to be taken again), asynchronous operation, approval/question and answer waiting, stdio and TCP transmission that only binds `127.0.0.1`. Can be used directly in Lisp:

```lisp
(asdf:load-system "ailh-control")
(let* ((host (ailh-control:make-control-host
              :plane (ailh-control:make-control-plane)
              :session-backend (ailh-session:make-memory-session-backend)
              :context (ailh-kernel:make-context)
              :auth-token "local-secret"))
       (response (ailh-control:control-host-call host :snapshot)))
  (getf response :ok))
```

### 6.2 Emacs

Load Elisp in the project (without modifying the global configuration):

```elisp
(add-to-list 'load-path "/Users/wyg/projects/ailisp-harness/emacs/")
(require 'ailisp-harness)
```

Commonly used commands:

- `M-x ailisp-harness-kernel`, `ailisp-harness-plugins`, `ailisp-harness-sessions`, `ailisp-harness-session`, `ailisp-harness-agents`, `ailisp-harness-agent-trace`

- `M-x ailisp-harness-snapshot` (show snapshot and record cursor)
- `M-x ailisp-harness-events` / `ailisp-harness-follow-events` (event buffer, `g` refresh)
- `M-x ailisp-harness-approvals` (approval buffer, `a` approve, `d` reject, `g` refresh, `q` exit)
- `M-x ailisp-harness-prompt-pending-approvals` (pop up `y-or-n-p` approval one by one)
- `M-x ailisp-harness-prompt` (send prompt to specified agent)

By default, the public `ailh-protocols:protocol-control-default-call` bridge is called through SLY/SLIME; you can also set `ailisp-harness-protocol-transport-function` to inject a custom protocol transport, or `ailisp-harness-eval-function` to inject a custom evaluator. All inspection commands use protocol methods (`:inspect/*`/`:session/*`) and never call `ailh-control` render forms directly. Install a bootstrap host in the Lisp image with `(ailh-protocols:protocol-install-bootstrap-host host)` to route default calls through its `:host/control-host-factory` service (clear with `(ailh-protocols:protocol-clear-bootstrap-host)`); a direct default control host can be installed when the protocol is used without a bootstrap host. Buffer is read-only text, and refresh is triggered by commands (no real-time push).

## 7. Observation, diagnosis and export

- **Projection**: View session metadata, generation, event/message/trace count, tool/token usage, compression status; messages and traces are not included by default and need to be explicitly `--with-messages`/`--with-trace`.

- **Search**: Linear search for text in a single session event. The default is case insensitivity. `--case-sensitive` and `--limit` are available.
- **Error code**: `ailisp-harness errors` or control methods `:errors` / `:inspect/error-codes` return a structured reference of control/provider/CLI exit codes; see [error-codes.md](./error-codes.md) for a full description.
- **Diagnostics report**: `ailisp-harness --profile ... diagnostics report` summarizes runtime/implementation version, protocol version, health status, capabilities, diagnostic summary and error codes; `diagnostics summary` shows MCP server readiness and web fetch/search readiness/degradation reasons in readable text, and `run`/`chat` print startup `[diagnostic]` warnings for degraded components. Diagnostics and `inspect` expose the bootstrap-host plugin tree, effective plugin composition (plugin IDs, versions, service providers, and contract versions), service providers, waiting/degraded reasons, effective config, and combined health without breaking existing wire keys; `--dump-config` and session creation/replay/export/fork/import surfaces include composition metadata. Diagnostics and health inspect the bootstrap-host plugin tree and effective plugin composition; flat profile fields are not part of the schema. See [configuration.md](./configuration.md) and `examples/profiles/profile.sexp.example`.
- **OTLP export**: `export otlp` or `otlp-export-session-handle` sends the event log to the OTLP/HTTP JSON endpoint in batches (resource/scope/logRecords, the event body is a standard S-expression, with event type/serial number/session/turn/step attributes); 2xx is considered successful, and `otlp-export-error` is thrown on failure. By default curl is used, which injects `http-transport`.
- See [observability.md](./observability.md) for detailed instructions.

## 8. Testing, Quality Access and Release

```sh
./scripts/check.sh # One-click full quality gate
./scripts/run-tests.sh # FiveAM full testing (including acceptance testing)
./scripts/check-acceptance.sh # End-to-end product acceptance suite
./scripts/check-market-mcp.sh --help # Optional market MCP health check/diagnosis (no LLM API key required)
./scripts/check-emacs.sh       # Emacs byte-compile + ERT
./scripts/bench.sh # Deterministic performance/stability benchmark
./scripts/check-coverage.sh # SBCL sb-cover LCOV coverage
./scripts/check-release.sh # Reproducible source package + executable smoke
./scripts/check-docs.sh # Verify README.md structure, code blocks, and relative links
./scripts/check-all-plugin-boundaries.sh # Package/host/plugin dependency boundaries
./scripts/build-release.sh # Generate release package, BUILD-MANIFEST.sexp and .sha256
./scripts/build-executable.sh # Generate stand-alone SBCL executable file
```

Quality gates cover zero compiler warnings, FiveAM suites, Emacs ERT,
documentation consistency, All-Plugin boundary/compliance checks, security
review, lifecycle fault-injection, performance caching, acceptance/live/
market-MCP checks, benchmark/coverage, and reproducible release checks. CI
mirrors the gates via `.github/workflows/check.yml` (requires network
Quicklisp/FiveAM setup). Reports are written to `build/reports/` and coverage
reports to `coverage/`.

The All-Plugin architecture is verified by dependency/host allowlists,
direct-constructor allowlists, core plugin service-contract coverage, and
profile/plugin-tree boot matrices. Runtime profiles compose built-in core
plugins and extension plugins through `:plugin-bundles`/`:plugins` rows;
missing required services and unauthorized protected providers fail closed.

### 8.1 End-to-end acceptance and performance/stability baseline

- **Offline end-to-end acceptance**: `./scripts/check-acceptance.sh` runs `:ailh-acceptance` via real `scripts/ailisp-harness` child process, local HTTP OpenAI-compatible simulation provider (real curl/SSE), built-in `write`/`read` tools, file session persistence/restore/export/projection, interactive approval/`bash` sandbox, MCP stdio profile Wiring, and export of real OTLP HTTP traces/metrics to verify complete user links. No external API key or network required; see [acceptance.md](./acceptance.md) for a checklist for real model/market acceptance.

- **Performance/stability baseline**: `./scripts/bench.sh` (optional `TURNS` and `ITERATIONS`, default 40 and 2), in addition to synthesizing session projection/search/fixture, also executes 10 rounds of workloads such as agent loop (real built-in tool execution), runtime assembly/idempotent shutdown, file session persistence/reopening, OTLP trace/metric derivation, etc. Access control only asserts deterministic digest and structural invariants (without comparing actual time consumption) to avoid flaky caused by machine speed; see [performance.md](./performance.md) for the measurement method and current machine baseline.
- **User Acceptance Checklist**: Ordinary users can first verify CLI/profile/provider, quantitative analysis prompt words, session life cycle, MCP/LSP, interactive approval, remote loopback control and OTLP export according to the manual checklist of [acceptance.md](./acceptance.md).

### 8.2 Optional Live acceptance template (real DeepSeek/OpenAI + user market MCP)

Ordinary offline acceptance uses simulated provider/MCP and does not incur charges. To do small-scale live acceptance using the real model and the user’s own market MCP:

- **Template files**: `examples/profiles/live-acceptance-deepseek.sexp.example` (`DEEPSEEK_API_KEY`) and `examples/profiles/live-acceptance-openai.sexp.example` (`OPENAI_API_KEY`, OpenAI-compatible gateway can be changed to `:base-url`/`:model`). Replace `/path/to/...` placeholder and quote MCP's `:command`/`:arguments` after copying to a private location; ` :allow-tools` only retains the read-only quote tool. **Do not write the API key or market key into the profile**: provider reads credentials through environment variables; if MCP requires a key, please use the local wrapper command that takes the value from the system environment/keychain.
- **Explicit opt-in and skip conditions**: Only if `AILISP_HARNESS_LIVE_E2E=1`, `AILISP_HARNESS_LIVE_PROVIDER=deepseek|openai`, the key environment variable corresponding to the provider, and `AILISP_HARNESS_LIVE_PROFILE` or `--profile` are provided at the same time will the request actually be initiated. When either gate is missing, the script prints a clear `SKIP:` and exits with 0, and no network call is generated. After opt-in, if the profile does not exist, the placeholder is not replaced, the provider kind does not match, the credential is not available, there is no `:session-directory`, or no active `:core/mcp` plugin row with configured `:servers` is present and MCP acceptance is required, an error will be reported with exit code 1 before any model call.
- **token/cost hints and caps**: The script prints the prominent `WARNING: LIVE ACCEPTANCE — POSSIBLE API CHARGES` before any real call, listing the profile/provider/model/MCP/session directory, `--max-turns` (default 4) and profile's `:DEFAULT-MAX-TOKENS` (template is 512). The default prompt is about 338 characters, requiring a concise answer; the actual token usage and cost still depend on the provider and the pricing tool schema/results returned by the market MCP. `--dry-run` only does preflight and cost prompts, and does not call the network. `AILISP_HARNESS_LIVE_MODEL`, `AILISP_HARNESS_LIVE_PROMPT`, `AILISP_HARNESS_LIVE_MAX_TURNS`, `AILISP_HARNESS_LIVE_REQUIRE_MCP` (default 1, requires at least one successful `MCP__*` tool result; set to 0 or `--skip-mcp-check` to test provider only), `AILISP_HARNESS_LIVE_OUTPUT_DIR` optional.
- **Optional token fee estimate (user configured price)**: You can additionally pass in `--price-input-per-million N`, `--price-output-per-million N`, `--price-currency NAME` (default `USD`), or the corresponding environment variables `AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION`, `AILISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION`, `AILISP_HARNESS_LIVE_PRICE_CURRENCY`. Both prices must be provided at the same time or omitted at the same time, and the price is a non-negative decimal; illegal or incomplete prices will report an error before calling the model. The price will be displayed in the `Token pricing:` warning line and dry-run output before the call; after the actual run, `ESTIMATED_INPUT_COST`, `ESTIMATED_OUTPUT_COST`, `ESTIMATED_COST` will be calculated based on the accumulated prompt/completion token of the session, and `COST_ESTIMATE_NOTE=user-configured prices; not a provider invoice` will be printed (if a successful response does not return usage, `COST_ESTIMATE_WARNING` will also be printed). When the price is not configured, `ESTIMATED_COST=unavailable` is output, and the fee will not be forged. This estimate is only calculated locally based on the price entered by the user. The provider bill is not queried, and it is not the actual invoice amount. Please refer to the provider pricing page/bill.
- **Run Example**:

```sh
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/ailisp-harness"
mkdir -p "$config_dir"
cp examples/profiles/live-acceptance-deepseek.sexp.example "$config_dir/live-acceptance.sexp"
# Edit the workspace/session/MCP path (do not write any keys)

export DEEPSEEK_API_KEY="..."
export AILISP_HARNESS_LIVE_E2E=1
export AILISP_HARNESS_LIVE_PROVIDER=deepseek
export AILISP_HARNESS_LIVE_PROFILE="${XDG_CONFIG_HOME:-$HOME/.config}/ailisp-harness/live-acceptance.sexp"

./scripts/check-live-acceptance.sh --dry-run # Only verify + display fee prompts
# Fill in the following price according to your current provider pricing; confirm the cost before making the actual call
AILISP_HARNESS_LIVE_OUTPUT_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/ailisp-harness/live-acceptance-results" \
  ./scripts/check-live-acceptance.sh \
  --price-input-per-million 0.27 --price-output-per-million 1.10 --price-currency USD
```

- **Verification results**: When successful, output `VERIFY_OK=1`, MCP call/success times and tool name, `FINAL_RESPONSE_TOTAL_TOKENS` (token number of the last model response in `run.finished`), session cumulative token Statistics (`PROMPT_TOKENS`, `COMPLETION_TOKENS`, `TOTAL_TOKENS`, `RESPONSES_WITH_USAGE`, `RESPONSES_WITHOUT_USAGE`), price and fee estimate fields (or `PRICE_*_PER_MILLION=unset`, `ESTIMATED_COST=unavailable`), final answer, and `LIVE_ACCEPTANCE_PASSED=1`; sessions are retained in the profile's session directory, and NDJSON is additionally saved when `AILISP_HARNESS_LIVE_OUTPUT_DIR` is set. Events and Markdown transcript. This script does not run in `./scripts/check.sh`; the deterministic test suite `:ailh-live-acceptance` (95 checks) covers skip gate, fee tip/dry-run, template preflight, provider mismatch, price verification/estimation, unavailable behavior when no price, and full orchestration of local mock provider+MCP with no calls to external networks.

### 8.3 Optional market MCP adaptation example and health check (no LLM API Key required)

Ordinary users can not call the model, but only verify the real market MCP service configured by themselves:

- **Template and wrapper example**:
  - `examples/profiles/market-mcp.sexp.example`: Minimal security profile using the `:core/mcp` plugin row with the `market-data` stdio server, read-only `:allow-tools` and `:deny-tools`; replaces `/path/to/...` placeholder and `:command` after copying to a private location.
  - `examples/market-data-mcp/market-data-mcp-wrapper.sh.example`: local wrapper example. Copy to outside version control (such as `~/.local/bin/market-data-mcp-wrapper`), `chmod +x`, specify the real market MCP server executable file you installed through the environment variable `AILISP_HARNESS_MARKET_MCP_COMMAND`; optionally read the credentials from the process environment `MARKET_DATA_API_KEY` or macOS Keychain (adjust the variable name/keychain service according to your MCP server document). **Do not write any API keys into profile or wrapper files**.
- **Health check command**: `./scripts/check-market-mcp.sh --profile "${XDG_CONFIG_HOME:-$HOME/.config}/ailisp-harness/market-mcp.sexp"` only starts the MCP server configured in the profile, verifies the initialization status and prints `MCP_SERVER_ID`, `MCP_STATUS`, `MCP_READY`, `MCP_DISCOVERED_TOOLS`, `MCP_FILTERED_TOOLS`, `MCP_TOOLS`, `MCP_TOOL_COUNT`, `MCP_LAST_ERROR` and other fields; no LLM provider will be called, and no provider API key is required.
- **Optional single read-only tool detection**: No MCP tools are executed by default; only one tool call is executed through the existing permissions/approval/sandbox/audit/output capacity pipeline when `--call-tool NAME` is passed in:

```sh
./scripts/check-market-mcp.sh \
  --profile "${XDG_CONFIG_HOME:-$HOME/.config}/ailisp-harness/market-mcp.sexp" \
  --server market-data --call-tool quote --arguments '{"symbol":"AAPL"}'
```

The output consists of `TOOL_CALL_ID`, `TOOL_CALL_OK`, `TOOL_RESULT_LENGTH` and `TOOL_RESULT_PREVIEW` truncated to a single line of 500 characters, failing which `TOOL_CALL_ERROR` is output; finally `MARKET_MCP_HEALTH_OK=true|false`. An exit code of 0 indicates that the selected server is ready and there are available tools (if the tool is called, the call is successful), 1 indicates that it is unhealthy or the configuration/profile failed, and 2 indicates a usage error. `--profile`/`--server`/`--call-tool`/`--arguments` are also available separately as `AILISP_HARNESS_MARKET_MCP_PROFILE`/`AILISP_HARNESS_MARKET_MCP_SERVER`/`AILISP_HARNESS_MARKET_MCP_TOOL`/`AILISP_HARNESS_MARKET_MCP_TOOL_ARGUMENTS`. If the profile uses `:approval-policy :never`, the writing tool will fail-closed; the read-only tool requires `:auto-approve-read-only-p t` (or corresponding approval configuration). It is recommended to run this health check before real live acceptance to avoid misdiagnosing MCP configuration problems as model problems.

- **Offline testing**: Deterministic suite `:ailh-market-mcp` (88 checks) covers command usage/verification, healthy server allow/deny filtering, controlled read-only tool calls, denied/illegal tool calls, degraded server diagnostics, environment variable default values, and the syntax and behavior of the example profile/wrapper; will not access the external market network.

## 9. Known limitations and precautions

1. **Built-in tools are available but still have boundaries**: `read`/`write`/`edit`/`apply_patch`/`glob`/`grep`/`read_image`, `bash`, `web_fetch`/`web_search`, `ask_user_question`, `read_artifact` It has been registered by default with the runtime; but `glob`/`grep` skips symlink, `grep` regularity only supports a small subset, the shell is a one-time `/bin/sh -c` (no persistent PTY/job control, does not limit the subcommand of restarting within the shell, only relies on sandbox/permissions), curl web response is downloaded and then truncated according to the upper byte limit (HTML is converted to Markdown and PDF text extraction falls back to optional `pdftotext` with bounded `:max-pdf-pages`/`:pdf-pages` selection, `[page N]` labels, and optional `pdfinfo` total-page detection; encrypted/scanned PDFs remain artifact-only), built-in search supports Tavily or Brave backends (environment variable credentials) or an injected search function (which receives query/limit only); profile validation rejects explicit web enablement without network access and without a configured backend unless `:search-backend :none` is declared; `bash` defaults to high risk and requires approval. Approval will be prompted for terminal interaction and automatically rejected for non-interactive operation.
2. **MCP/LSP can now be started automatically through profile configuration**, but MCP/LSP manager is started independently for each CLI process and closed when exiting; MCP resources/tools/prompt/subscription tools will be filtered by allow/deny and global enabled/disabled. M25.4 has provided MCP prompt templates, elicitation, resource subscription, sampling, OAuth/bearer authorization, roots and LSP document synchronization/editing capabilities (see clauses 9 and 18 for boundaries).
3. **Provider scope**: only implements DeepSeek Messages and OpenAI-compatible chat completions; HTTP relies on external `curl`, no native TLS/HTTP stack; the underlying model gateway supports configurable retry/timeout, and the agent loop defaults to retrying a single model call based on step boundaries; M25.2 already supports user-side image/file request blocks (DeepSeek uses base64/URL source, OpenAI-compatible uses data URI/file part or text placeholder; OpenAI file blocks without inline data are downgraded to text), DeepSeek reasoning block playback is still not supported.
4. **Profile security restrictions**: raw provider/credential secrets in profile config are prohibited; profiles are read as bounded, read-only safe S-expressions without evaluation, and plugin manifests are similarly bounded with cycle/shared-structure rejection. Plugin loading still executes trusted Lisp code through ASDF (in-process plugins are trusted code), and there are no common settings files/environment variables to override the parser or configure migration. Protected service provisioning requires explicit `:trusted-plugins` plus manifest permissions and is enforced on scope/direct registry paths; dump/inspect surfaces redact known secret fields and literal header/environment values while runtime values remain real. See [Security review](security-review.md).
5. **Session concurrency limit**: File backend has generation/journal/checksum/recovery, but writer ownership is limited to a single Lisp process, there is no cross-process file locking, compression or SQLite/FTS; search is linear scan, no index, and does not support cross-session search.
6. **Control protocol limitations**: Events, operations, approvals, and problem statuses are in the host process memory and will not be restored after the host restarts; event loop overflow requires snapshot/resync; local token authentication, no TLS/multi-user authorization; TCP only loopback; Emacs buffer has no real-time push.
7. **Tool and Sandbox Limitations**: The in-process handler has host Lisp permissions, and boundary auxiliary functions need to be used explicitly; the OS sandbox only wraps the child process and is best-effort (macOS seatbelt/Linux bwrap/Landlock, fail-closed if the Windows backend is unavailable); no CPU/memory/fd resource restrictions; timeout/cancellation is cooperative.
8. **Orchestration limitations**: The old single factory `workflow` is executed sequentially; M35 has provided versioned DAG workflow (branching, restricted parallel waves, retry/timeout, timer/signal/approval, compensation and persistent recovery), and implemented RFC-0005 agent group, unified collaboration strategy (including debate/review, blackboard/dynamic), result aggregation and conflict resolution, Security Manager/budget feedback-aware agent Selection; execution back-end ledger usage can be entered into the selection feedback/root budget through result metadata or explicit synchronization; group/blackboard/collaboration runs can be projected, restored, and recognized for crash interruptions through session extended events, but are still in-process objects, without distributed/multi-process shared blackboard, cross-process scheduling, or remote shared ledgers; approval hooks are executed synchronously with collaboration callbacks; plans/goal are in the same session advisory state; job scheduling is in memory and is ticked by the caller Execution, restart will not automatically restore; skills is a `skill.sexp` attribute list, and Markdown front-matter/parameter schema is not supported.
9. **MCP/LSP limitations**: MCP's HTTP server-initiated callbacks (elicitation/sampling/roots) are not supported and fail-closed; notifications are only captured when processing responses or explicit ping-poll (no background push); OAuth only supports configured token endpoint + environment variable key (no browser authorization-code/PKCE, metadata discovery or persistent token storage); sampling requires an explicit processor/provider And text only; elicitation only flat base schema and decline when no question hook/handler. LSP is still only stdio/UTF-16 and does not implement push diagnosis/completion or workspace file create/rename/delete operations; the server `workspace/applyEdit` requires explicit authorization of the handler; the high-risk apply tool handler verification failure manifests as `tool-outcome-unknown`.
10. **Observation/Release Limitations**: OTLP only synchronizes HTTP JSON (logs/traces/metrics, no protobuf/gRPC/retry queue; session-log traces/metrics are deterministically derived for session events; M31's collector span/metric/log is exported synchronously via optional `otlp-telemetry-exporter`, collector buffer is bounded and flush is not emptied); coverage is `sb-cover` Aggregated line coverage; reproducible archiving preferentially relies on GNU tar (`bsdtar` is a best-effort fallback); independent executable files are platform-dependent and unsigned; `.github/workflows/check.yml` mirror `scripts/check.sh` has been provided (quicklisp/FiveAM needs to be installed online, and has not yet been verified by the hosting runner).
11. **Product-based acceptance and benchmark limitations**: The default acceptance suite is an offline deterministic check, using a local simulated HTTP provider/MCP server, and does not call the real LLM or market service; the data correctness of real quantitative analysis depends on the MCP/search tools and credentials configured by the user, and the warehouse does not have a built-in market source or browser engine. `scripts/check-live-acceptance.sh` provides a real provider + user market MCP template with explicit opt-in (`AILISP_HARNESS_LIVE_E2E=1`), which will print token/fee warnings and skip when a gate is missing; `scripts/check-market-mcp.sh` only performs local MCP health checks and optional single-time controlled tool detection. The started MCP server may access the network/consume quotas on its own. The warehouse does not bundle real market services or vendor API adaptation implementations, wrapper The example requires the user to install and configure the real MCP server by themselves; the `:DEFAULT-MAX-TOKENS 512` and `--max-turns 4` of the template are only the cost upper limit and are not equal to the actual bill; the optional price parameters only estimate the cost locally based on the user input price and session token, and do not query the bill and are not guaranteed to be consistent with the actual invoice; MCP credentials cannot be written into the profile and require the user's own environment/keychain wrapper. `scripts/bench.sh` only records informational time consumption and asserts digest/structural invariants, without historical baseline database, memory/allocation benchmarks or latency SLO; Benchmark's agent loop uses an in-process fake provider and measures harness overhead rather than network/provider latency.
12. **M22 Automation/Attachment Limitations**: `--json` only single-line NDJSON output to stdout (not a bidirectional protocol), streaming chunks still depend on the streaming switch; `--attach`/`@path` still only support bounded UTF-8 text (multimodal images/binary by M25.2 `--image`/`--file` provides), `@path` breaks words according to white space, and the relative path of the attachment is parsed according to the workspace directory (absolute paths are available and must be located in the allowed root directory), without PDF text extraction or Markdown link parsing; `--compact` only works before the first message of `run`/`chat` (`context` command does not support compression); `sessions update` will fail due to write lock when the active agent holds the session write handle; `reasoning_effort` is only supported by the OpenAI-compatible adapter; TUI's `@` completion is an auxiliary API and has not been connected to raw-mode key completion.
13. **M19–M21 runtime/interaction limitations**: Multiple Agents in the runtime share the same tool executor/registry, approval hook and question hook; `:enabled-tools`/`:disabled-tools` filters all installed built-in/MCP/LSP tools (the built-in tool is named `READ`, `WRITE`, `EDIT`, `APPLY_PATCH`, `GLOB`, `GREP`, `BASH`, `WEB_FETCH`, `WEB_SEARCH`, `ASK_USER_QUESTION`, `READ_ARTIFACT`), lazy loading MCP Tools please use `:allow-tools`/`:deny-tools` in server configuration. The default workspace of the runtime is the current directory, and the profile can be specified explicitly; the default `:allow-network-p nil` will prevent web outbound, and the profile needs to be explicitly turned on. M21's TUI is a text shell: full-screen ANSI redraw but input is read line by line, no raw-mode arrow key history/editing; history and slash completion auxiliary API are available but do not drive live keystrokes; Ctrl-C cancels to SBCL specific and collaborative; non-interactive questions automatically answer placeholder text; live events are still bounded memory cursor polling, lag requires snapshot resync; terminal rendering is plain text, no markdown/image support.
14. **M23 orchestration restrictions**: Orchestration tools are registered by default and most are medium risk, but they do not trigger additional approval (underlying files/shells/web tools still go through their own permissions/approval/sandbox); M23 single-factory workflow is executed sequentially, and M35 also has versioned DAG workflows that support branching/parallelism/compensation, etc., but the `workflow.sexp` description file still cannot carry a custom Lisp output parser (requires `runtime-register-workflow` or versioned workflow API programmatic registration); descriptor/CLI operation requires explicit provider/model (tool/CLI inherits from the current agent/profile); job schedule is in memory state, requires `job_run_due` or caller tick, restart will not restore; plan mode/goal is the same session advisory state; subagent sub-sessions use the state `subagent-sessions/` directory by default (set `:subagent-session-directory nil` for memory); team/role collaboration supports parent-child subagent + task DAG + M35 in-process message router/coordinator + agent group/collaboration strategy/versioned blackboard + parent session event, but there is no distributed broker or persistent shared blackboard; no prompt will be injected when the skill catalog is empty.
15. **Profile/plugin store restrictions**: The local plugin store is copy/list based, without a package manager, marketplace, download signature verification, or automatic watched reload; `plugin why/doctor` ASDF/factory checks depend on the systems and packages loaded in the current Lisp image; transactional reload/restart cannot undo plugin side effects; profile deep-merge fields are `:time-context` and plugin-row `:config`, other fields replace, and patch control keys are not allowed; MCP/LSP reload rebuilds the manager and does not retire old prompt instruction sections; `--patch` relative paths are relative to the cwd, while `:extends`/`:patches` within a profile resolve relative to the profile directory; CI relies on network Quicklisp.
16. **M25.1 External protocol limitations**: `serve acp`/`serve sdk` are local stdio adapters only and trust the startup process boundary (use host token internally to regulate the control protocol); optional Web Remote API (HTTP/WebSocket/SSE) has not been implemented yet. ACP only supports text prompt and tool approval permission bridge: reject non-empty `mcpServers` (MCP is configured through `:core/mcp` profile plugin rows), does not map interaction issues (automatically returns unsupported prompts), `session/new` and `cwd` only record and do not change the profile workspace; do not support image/resource link content blocks. SDK endpoints have no HTTP/TLS and no additional external authentication. ACP prompt uses threads under SBCL to execute asynchronously and serialize stdout writes; non-threaded implementations fall back to synchronous.
17. **M25.2 Multimodal Attachment Limitation**: Attachment is bounded local base64/file payload: default 8 files/2 MiB image/1 MiB file/4 MiB total (profile configurable), images only sniff PNG/JPEG/GIF/WebP (SVG/OCR/visual analysis is not supported), no elimination mechanism except `attachment-store-clear`; attachment bytes will also be in base64 `:data` writes content block with session snapshot (about 4/3 bloated and duplicated with file store); `read_image` returns metadata/locator instead of model-visible image block; CLI `--image`/`--file` acts on the next prompt of `run` or `chat` (`--attach` Still plain text and the restrictions remain unchanged), there is no slash command to add a separate image in the middle of the chat; the ACP prompt still only supports text; the inline base64 of the control protocol `:agent/prompt :content-blocks` is subject to the upper limit of the wire string length.
18. **M25.3 Advanced Execution Limitations**: The terminal tool captures text streams (no full terminal emulation/screen model/cursor control), sessions are shared by id within a single runtime, PTY only supports SBCL/POSIX (otherwise pipe, POSIX shell required), wait/close is bounded sleep + collaborative cancellation; `run_code` only executes configured external language executables (default discovery depends on whether the host exists) shell/SBCL/Python/Node), the temporary script is located in the workspace and cleaned up at the end, uses a clean `LANG=C` environment, does not provide a live bridge of the callback harness tool (to prevent bypassing approval); the browser/computer-use adapter is disabled/fail-closed by default, the warehouse does not bundle the browser engine or real desktop input/display driver, a trusted adapter must be injected through `:provider/browser-adapter`/`:provider/computer-use-adapter` provider plugins or `make-execution-core-plugin` constructor injection, and the internal behavior of the adapter is outside the sandbox; the worktree is required to exist `.git`, only manages the current runtime creation items in the relative directory of the workspace (runtime restart does not restore the list), enter/exit does not migrate git hooks/config or reload workspace instructions, create/remove requires high-risk approval and git permissions; high-risk side-effect tools uniformly behave as `tool-outcome-unknown` when the internal verification of the handler fails (cause is a specific builtin Error), permission/approval/sandbox denial/timeout/cancel retention conditions respectively.
19. **M25.4 Advanced MCP/LSP Limitations**: MCP elicitation/sampling/roots server requests are only processed synchronously by stdio, and HTTP callbacks are fail-closed; MCP notifications have no background reader push and can only be obtained when reading the response or `poll_notifications` (ping is sent with timeout), and the queue limit is 100; MCP sampling is disabled by default and can only be explicitly configured with the processor/provider Later statement, text content limit/64 messages/64 KiB systemPrompt, maxTokens limited by `:sampling-max-tokens` (max 32768); elicitation only supports flat base type attributes (max 32) and requires question hook/processor to accept; MCP roots need to be explicitly configured/updated; OAuth bearer/OAuth Tokens only come from environment variables or injected credential processors. Tokens are only cached in process memory and not dropped to disk. Interactive authorization codes/PKCE, dynamic client registration or protected resource metadata discovery are not provided. HTTP 401 is only automatically retried once. LSP document synchronization/editing only supports UTF-16 location and stdio. The apply tool requires approval and reading and writing of the root directory. Version mismatch/overlapping editing/out-of-bounds/exceeding 4 MiB/file create/rename/delete are all rejected; the server `workspace/applyEdit` is rejected by default, and only the authorized code-action command path can be applied according to authorization; push diagnosis/completion/non-stdio transmission is not implemented; high-risk side-effect apply tools are in the handler When the internal verification fails, it behaves as `tool-outcome-unknown` (cause is `lsp-edit-error`/`lsp-capability-error`, etc.), and permissions/approval/sandbox/timeout/cancel retain the original conditions.
20. **M25.5 Ecological expansion restrictions**: Model routing is executed in order and nesting is not allowed (the target cannot be another routing provider and cannot be self-referenced); `:requires` relies on the advisory capability directory. When the directory lacks target model entries, it is judged to be unqualified (fail closed) and the real model capabilities will not be automatically detected; streaming fallback only covers the flow establishment phase, and failures in the middle of the established stream are propagated as they are; routing attempt records and fallback diagnosis are only in memory and are not persisted. Provider model listing uses a single GET `/models` request without pagination and requires a provider with that endpoint plus an available credential; it is bounded to 512 models and merges only local capability metadata. The remote control client is a single-user loopback protocol (`127.0.0.1`/`localhost`), without TLS/multi-user authorization/connection pool; `serve socket` only binds loopback, please use SSH/local port forwarding across hosts; `--params-file` only accepts a secure S-expression attribute list. OTLP traces/metrics are deterministically derived from session events: trace/span id is a synthetic value rather than real-time tracing, span only covers turn and model/tool step (no tool-call span or W3C trace context propagation), metrics is the cumulative sum of the entire event list; exported as synchronous JSON over HTTP, no protobuf/gRPC, asynchronous queue/retry, cross-session batch; traces/metrics request does not follow `--max-records` Batch.
21. **M32 Execution Backend and Security Manager Limitations**: Security Manager policies are in-process synchronous Lisp callbacks, no persistent policy storage, remote policy services or decision cryptographic provenance (requests/decisions are constructed from trusted code); built-in backend adds local sub-process backend to in-process function adapter, container/remote worker/real browser engine backend is still a future implementation; obligations are only enforced where implemented (process timeout/max-output), and the remaining records are adhered to by the caller/backend in the decision-making; the existing OS sandbox, permission root directory and approval process are still independent defense layers, and Security Manager rejection is an additional fail-closed level rather than a replacement; when runtime service is not provided, a temporary local process service will be created.
22. **Persistence/recovery/lease restrictions**: memory outbox/inbox/idempotent/reconciliation/runtime lease is only valid within the process; file storage covers the state warehouse, checkpoint and definition snapshot, but does not cover lease/outbox; the session event adapter still persists `:persistence-event` extended events in session files/memory logs, and does not provide cross-process file locks or distributed transactions; lease fencing is runtime Internal collaboration, assuming that node clocks are roughly synchronized; checkpoint restores the payload plist/reference passed in by the caller, not the complete runtime/OS image; the scan/results of the recovery manager will not automatically advance the task/workflow/approval status; uncertain external side effects are only recorded and marked as reconcile/retry according to the policy, and will not be automatically replayed; the SQLite/PostgreSQL backend currently only has the design plan (`docs/persistence-backends.md`), and there is no default database dependency or implemented SQL backend.
23. **Agent runtime and plugin lifecycle limitations**: agent instance/run, registry, middleware chain, scheduler and capability registry default to in-process state (definition snapshot, status record, running events and checkpoints are only explicitly placed through the manager persistence service); refer to scheduler for synchronous execution, middleware runs sequentially within the process; pauses only take effect collaboratively at the turn boundary of the agent loop, checkpoint saves messages/turn and definition snapshot, which is not complete Lisp/OS mirror, recovery does not automatically replay pending external side effects; definition snapshot/hash only verifies canonical data content, not cryptographic signatures, and does not sandbox arbitrary Lisp definitions; plugin bundle/compatibility checks are based on manifest/ASDF metadata, no remote repository/signature verification is provided, migration callbacks are trusted in-process Lisp code; capability provider is an in-process version compatibility registry, no remote discovery, cross-process registry or distributed scheduling.
24. **M35 Orchestration/Workflow Limitations**: Orchestration runtime registry, history, message router, active scheduling worker thread, agent group/blackboard/collaborative running and memory task/event status are in-process status by default (persistence relies on session log/handle extended events provided by the caller: `:agent-group`/`:blackboard`/`:coordination-run`, which can be projected/restored after serialization round trip, unfinalized collaborative running is restored to `:interrupted`/`:recoverable-p`), no distributed scheduling, orchestration-level cross-process lease, multi-process shared blackboard or external message broker; agent selection will evaluate the Security Manager policy and consume the results usage metadata or explicit synchronized execution backend ledger feedback, but will not directly access the remote/shared ledger; parallel scheduling/workflow waves/parallel proposals In-process threads are used when the platform supports threads, otherwise sequential execution, results are collected in definition/ready order, but the completion of parallel callbacks/event order are not globally synchronized; the budget only counts the orchestration resources explicitly deducted (`:turns`/`:tool-calls`/`:tokens`), not the actual provider token bill; workflow version/activity hash covers the normalized structure definition and callable Whether it exists or not, the function body is not covered; compensation, conditions, handler, retry predicate, approval hook, agent executor, dynamic planner, reviewer and manual approval callbacks are all Lisp callbacks in the trusted process; handoff/supervisor status is only persisted when log/handle is provided, previously running subtasks will be considered canceled during restore, approval/signal events are append-only and are subject to the latest decision/load; the results are aggregated `:vote` Explicit marking does not apply to factual conclusions, and conflicts default to explicit reports/errors rather than simple majority decisions.
25. **Early product scope and future RFCs**: Currently positioned as a session-level personal Agent platform; Session is the only persistent business core, and Context is provided by core context plugin services. Cross-session memory, long-term project management, and personal knowledge bases are not implemented (future RFC-0007). Per-request tool-choice control, Anthropic/Gemini adapters, external plugin protocols/signatures/marketplace, advanced identity/governance, distributed coordination/ledgers, container/remote-worker/GPU backends, and optional SQLite/PostgreSQL persistence remain future work.
## 10. Related documents

- [README.md](../README.md)

- [User Acceptance Guide (E2E Checklist and Scenario Matrix)](./acceptance.md)
- [Performance and Stability Baseline](./performance.md)
- [Architecture Description](./architecture.md)
- [Persistence backend plan](./persistence-backends.md)
- [Error code and exit code](./error-codes.md)
- [Observability](./observability.md)
- [Release Notes](./release-notes.md)
- [Roadmap](./roadmap.md)
- [RFC index](./rfcs/README.md)
