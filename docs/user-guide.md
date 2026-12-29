# AILisp Harness User Guide

A practical guide to the CLI, profiles, workflows, Lisp API, control protocol,
and limitations of AILisp Harness.

> Runtime: SBCL, ASDF, and `curl`. Dependencies are managed by Qlot, the CLI is
> parsed with Clingon, and tests use FiveAM; the Emacs interface is optional.
> Repository scripts do not modify global Emacs, SBCL, or Quicklisp
> configuration. Run `qlot install` once before using the scripts.

## Product positioning and architecture

AILisp Harness is a personal Agent platform for session-level chat and
automation built on the All-Plugin architecture:

- **Bootstrap host and plugin tree:** the capability-free `ailh-boot` host
  composes layered profiles into an effective plugin tree and owns startup and
  shutdown. Built-in core plugins and extension/provider plugins connect through
  versioned kernel service contracts.
- **Session is the persistence core:** messages, turns, tool calls/results,
  traces, usage, compression, projections, recovery, fork/export/replay, and
  fixtures are event-sourced in `ailh-session` with memory or file backends.
- **Context is a core plugin service:** prompt assembly, workspace
  instructions, budgets, compaction, artifacts, and attachments consume session
  history without introducing another persistence model.
- **Scope:** session management, recovery, and history are complete; the
  All-Plugin kernel/composition baseline (RFC-0002–RFC-0005/0008),
  RFC-0007/0009/0010 Run Manager, Agent Runtime/Context, Session, Workspace,
  Task, and Artifact domains, RFC-0011 multi-agent orchestration, RFC-0012
  execution backend/isolation boundaries, RFC-0013 memory and knowledge,
  RFC-0014 Lisp-native DSL and definition versioning, the RFC-0015 persistence
  substrate (memory/file/PostgreSQL/SQLite providers, owning-domain
  codecs/snapshots, and durable outbox delivery), RFC-0021 workflow planning
  and durable execution, RFC-0022 skills/tool discovery/marketplace, and the
  RFC-0023 identity/authorization/trust substrate (0.6.0 identity/trust scope)
  are Refactored/implemented. Remaining RFC domains (governance/oversight,
  capability discovery, isolation, recovery, inference, deployment/HA,
  evaluation/workbench, and self-modification) are tracked in the
  [Roadmap](roadmap.md) and [Future RFC Module Map](future-module-map.md).

## 1. Quick start

### 1.1 CLI help and version

```sh
./scripts/ailisp-harness help
./scripts/ailisp-harness version
```

### 1.2 Minimum profile

Profiles are validated safe S-expressions: unknown or duplicate keys are
rejected and raw secrets are prohibited. Start from
`examples/profiles/profile.sexp.example` and replace the `/path/to/...`
placeholders.

```lisp
(:id "local"
 :version "1.0.0"
 :configuration
 (:workspace-root "/path/to/workspace"
  :workspace-directory "/path/to/workspace"
  :session-directory "/tmp/ailisp-harness-sessions/"
  :start-plugins t
  :max-turns 24)
 :bundles (:core-base :core-orchestration)
 :plugins
 ((:id :core/builtin-tools
   :plugin :core/builtin-tools
   :config (:auto-register-p t))))
```

Composition uses canonical `:configuration`, `:bundles`, and `:plugins` sections;
flat provider, route, and plugin-directory fields are not part of the schema. Relative paths resolve
from the profile file's directory.

### 1.3 Configure an LLM provider

Provider credentials are supplied through environment variables or explicit
credential references, never profile literals:

```lisp
(:id "local"
 :version "1.0.0"
 :configuration
 (:workspace-root "/path/to/workspace"
  :workspace-directory "/path/to/workspace"
  :session-directory "/tmp/ailisp-harness-sessions/"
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

```sh
export DEEPSEEK_API_KEY="..."
./scripts/ailisp-harness --profile profile-deepseek.sexp run "Hello"
./scripts/ailisp-harness --profile profile-deepseek.sexp chat --session chat-1
./scripts/ailisp-harness --profile profile-deepseek.sexp chat --continue
./scripts/ailisp-harness --profile profile-deepseek.sexp run --json --stream --session chat-1 "Continue"
./scripts/ailisp-harness --profile profile-deepseek.sexp run --json - < task.txt
./scripts/ailisp-harness --profile profile-deepseek.sexp run --attach notes.txt "Analyze @notes.txt"
./scripts/ailisp-harness --profile profile-deepseek.sexp context chat-1 --with-instructions
./scripts/ailisp-harness --profile profile-deepseek.sexp model
./scripts/ailisp-harness --profile profile-deepseek.sexp orchestration chat-1
./scripts/ailisp-harness --profile profile-deepseek.sexp skills list
./scripts/ailisp-harness --profile profile-deepseek.sexp workflows run flow --input "AAPL" --session chat-1 --run-id r1
```

OpenAI-compatible services use the `:provider/openai-compatible` row with
`:base-url` or `:endpoint` and `:credential-env "OPENAI_API_KEY"`.
Anthropic Messages and Gemini generateContent services use the
`:provider/anthropic` (`ANTHROPIC_API_KEY`) and `:provider/gemini`
(`GEMINI_API_KEY`) rows with the same reference-only credential contract;
`:credential-name` selects a named credential provider entry instead of an
environment variable. Built-in provider plugins register through
`:provider-registry` and the normal plugin lifecycle, so they can be replaced or
disabled by profile rows/patch operations.

Every `run`/`chat` prompt is appended to the durable session. Use `--session ID`
to resume a specific session, or `--continue` for the most recently active one.
In `chat`, exit with `/quit`, `:quit`, `:exit`, or `quit`.

Terminal behavior:

- `run`/`chat` stream assistant/tool/turn updates on a TTY.
  `--stream`/`--no-stream` override this; non-TTY defaults to final output only.
- Streaming output separates user-visible live events from debug/observability
  lines. Live status/tool/approval lines use the `[live]` prefix and live
  colors; debug/observability lines (usage, steps, turns, orchestration,
  compaction, stream completion, diagnostics) use the `[debug]` prefix and a
  dim gray color. Assistant text uses the live text color. ANSI colors are
  enabled only on TTYs and are omitted from non-TTY and JSON output.
- `chat` defaults to the full-screen TUI on a TTY; `--plain` selects the
  line-streamed REPL.
- Interactive approvals and questions prompt the terminal. Non-interactive
  runs reject approvals and answer questions with explanatory placeholders.
- Ctrl-C cooperatively cancels the current run while preserving the session.

### 1.4 Default user directory, XDG support, and profile discovery

AILisp Harness stores per-user files in `~/.ailisp-harness/` by default. When a
valid absolute `XDG_*_HOME` variable is set, the XDG location
`$XDG_*_HOME/ailisp-harness/` is used instead:

| Purpose | Variable | Contents |
| --- | --- | --- |
| Config | `XDG_CONFIG_HOME` | `ailisp-harness/skills/`, `workflows/`, optional `profile.sexp` |
| Data | `XDG_DATA_HOME` | `ailisp-harness/plugins/` plugin store |
| State | `XDG_STATE_HOME` | `sessions/`, `attachments/`, `subagent-sessions/` |
| Cache | `XDG_CACHE_HOME` | `artifacts/` content store |

The default `~/.ailisp-harness/` directory holds the same contents, and
existing XDG fallback locations (such as `~/.config/ailisp-harness/`) are still
scanned for discovery. Explicit CLI/profile paths and `:session-directory`
take precedence. Explicit `nil` for session, attachment, subagent-session, or
artifact directories selects memory-only storage.

Profile discovery is opt-in via `--discover-profile` or
`AILISP_HARNESS_DISCOVER_PROFILE=1`. Explicit `--profile` always wins. A
discovered but invalid profile fails closed with exit code 4.

### 1.5 Stand-alone executable

```sh
./scripts/build-executable.sh /tmp/ailisp-harness
/tmp/ailisp-harness version
```

The executable is platform-specific and unsigned; test dependencies are not
packaged.

## 2. CLI reference

Entry: `./scripts/ailisp-harness [options] COMMAND ...`.

### 2.1 Common options

| Option | Description |
| --- | --- |
| `--profile FILE` | Load a profile; overrides discovery |
| `--discover-profile` | Load the preferred existing user profile when present |
| `--patch FILE` | Apply a profile patch overlay (repeatable) |
| `--composition NAME` | Select `headless`, `tui`, or `serve` composition |
| `--dump-config`, `--dump-default-config`, `--dump-config-schema` | Dump composed configuration, defaults, or schema |
| `--session-dir DIR` | Override the file session directory |
| `--session ID`, `--continue`, `--pick-session` | Select, resume, or pick a durable session |
| `--json`, `--compact` | Versioned NDJSON run events; compact context before the first prompt |
| `--attach FILE`, `--image FILE`, `--file FILE` | Bounded text, image, or file attachments (repeatable) |
| `--stream` / `--no-stream`, `--tui` / `--plain` | Stream display and chat interface overrides |
| `--provider-id ID`, `--model MODEL`, `--system-prompt TEXT`, `--max-turns N` | Runtime overrides |
| `--permission-mode MODE` | `read-only`, `workspace-write`, or `danger-full-access` |
| `--approval-policy POLICY` | `ask` or `never` (fails closed when approval is needed) |
| `--add-dir DIR` | Additional read-only root (repeatable) |
| `--auth-token TOKEN` | Local control token (or `AILISP_HARNESS_CONTROL_TOKEN`) |
| `--metadata KEY=VALUE`, `--title TITLE`, `--limit N`, `--after N` | Session/filtering options |
| `--format json\|markdown`, `--output FILE`, `--cut-sequence N` | Export/fork options |
| `--input TEXT`, `--run-id ID` | Workflow input and run ID |
| `--endpoint URL`, `--header K=V`, `--max-records N`, `--signal logs\|traces\|metrics` | OTLP export options |
| `--port N`, `--remote-host HOST`, `--remote-port PORT`, `--params-file FILE` | Socket service and remote client options |

### 2.2 Main commands

```sh
# Information and host status
ailisp-harness help | version | errors
ailisp-harness --profile p.sexp capabilities | snapshot | follow | approvals | questions

# Sessions
ailisp-harness --profile p.sexp sessions list [--metadata k=v] [--limit N]
ailisp-harness --profile p.sexp sessions create [ID] [--title TITLE] [--metadata k=v]
ailisp-harness --profile p.sexp sessions update ID [--title TITLE] [--metadata k=v]
ailisp-harness --profile p.sexp sessions fork SOURCE NEW [--title TITLE] [--cut-sequence N]
ailisp-harness --profile p.sexp sessions export ID [--format json|markdown] [--output FILE]
ailisp-harness --profile p.sexp sessions replay ID | resume ID | pick
ailisp-harness --profile p.sexp sessions query | search ID TEXT | projection ID [--with-messages] [--with-trace] | delete ID

# Orchestration
ailisp-harness --profile p.sexp orchestration [SESSION-ID] [--json]
ailisp-harness --profile p.sexp skills list | reload [--json]
ailisp-harness --profile p.sexp workflows list [--json]
ailisp-harness --profile p.sexp workflows run WORKFLOW-ID [--input TEXT] [--session ID] [--run-id ID]
ailisp-harness --profile p.sexp workflows resume WORKFLOW-ID RUN-ID --session ID
ailisp-harness --profile p.sexp workflows status SESSION-ID [RUN-ID]

# Configuration, diagnostics, model, context
ailisp-harness --profile p.sexp config dump | schema dump | diagnostics [report|summary]
ailisp-harness --profile p.sexp context [SESSION-ID] [--with-prompt] [--with-instructions]
ailisp-harness --profile p.sexp model [PROVIDER-ID] | models [PROVIDER-ID] [--refresh|--offline] [--json]
ailisp-harness --profile p.sexp inspect plugin-tree|plugin-composition|service-providers|waiting-reasons|effective-config|health

# Plugins and health
ailisp-harness --plugin-dir DIR plugin list | add PATH | why ID | doctor [ID] | reload ID
ailisp-harness --profile p.sexp plugin restart ID | health [--json] | reload [all|skills|mcp|lsp]

# Run and chat
ailisp-harness --profile p.sexp run [--session ID|--continue] [--json] [--compact] [--attach FILE]... PROMPT...|-
ailisp-harness --profile p.sexp chat [--session ID|--pick-session|--continue] [--tui|--plain] [--stream|--no-stream]

# Services and protocol adapters
ailisp-harness --profile p.sexp --auth-token "$TOKEN" serve
ailisp-harness --profile p.sexp --auth-token "$TOKEN" serve socket --port 0
ailisp-harness --auth-token "$TOKEN" remote --remote-port PORT ping|snapshot|follow|request
ailisp-harness --profile p.sexp serve acp | serve sdk

# OTLP export
ailisp-harness --profile p.sexp export otlp SESSION-ID \
  --signal traces --endpoint http://127.0.0.1:4318/v1/logs --max-records 100
```

Exit codes: `0` success, `1` runtime error, `2` usage error, `3` not found,
`4` profile/configuration error.

Each CLI call is an independent process; `snapshot`, `follow`, `approvals`, and
`questions` observe only that process' host. Use `serve` or the Emacs/Lisp
control interface for long-lived interaction.

### 2.3 Chat commands and JSON runs

Human slash commands do not enter model messages:

| Command | Purpose |
| --- | --- |
| `/help`, `/session`, `/quit` | Help, current session summary, exit |
| `/resume ID`, `/model [MODEL]`, `/context`, `/permissions` | Session and runtime inspection/switching |
| `/skills`, `/skill [ID\|reload]` | Inspect or load skills |
| `/orchestration`, `/plan [enter\|exit\|show]` | Orchestration summary and plan mode |
| `/todos [add TEXT]`, `/goal [...]`, `/tasks`, `/jobs [run ID]` | Todo, goal, task DAG, and background jobs |
| `/subagents [cancel ID\|interrupt ID]`, `/workflow [...]` | Managed subagents and workflows |
| `/compact` | Compact context immediately |

`run --json` emits one versioned NDJSON envelope per line
(`ailisp-harness.run.event` v1) covering assistant deltas, tool/turn/step
lifecycle, usage, attachments, compaction, and `run.finished`; failures emit
`cli.error`. See [JSON events](json-events.md).

Session composition metadata is recorded at creation and validated on replay,
fork, export, and import. Missing plugins/services or incompatible major
contract versions fail with `session-plugin-composition-incompatible`
(control code `:composition-incompatible`).

## 3. Profile configuration

Profiles are safe S-expression plists validated against the schema. See
[Configuration](configuration.md) for the complete key reference, schema
precedence, plugin-row details, and layered composition rules.

### 3.1 Core keys

- Identity/session: `:id`, `:workspace-root`, `:workspace-directory`,
  `:session-directory`, `:attachment-directory`, `:artifact-directory`,
  `:subagent-session-directory`.
- Composition: `:version`, `:configuration`, `:bundles`, `:plugins`,
  `:governance` (`:trusted-plugins`), `:extends`, `:patches`; selection and
  safety keys such as `:start-plugins` and `:composition` live in
  `:configuration` (or the profile's `:composition` option).
- Runtime: `:provider-id`, `:model`, `:system-prompt`, `:max-turns`,
  `:sandbox-mode`, `:approval-policy`, `:allow-network-p`,
  `:additional-roots`, `:enabled-tools`, `:disabled-tools`,
  `:instruction-files`, `:time-context`, `:auth-token`.
- Limits: `:subagent-max-active`, `:subagent-max-depth`, attachment limits
  (`:attachment-max-*`), terminal/programmatic-execution settings
  (`:terminal`, `:run-code`, `:worktrees`).

Plugin rows (`:id`, `:plugin`, `:config`, `:disabled`, `:replace`,
`:service-binding`) configure MCP/LSP, skills/workflows, context budgets and
compaction, web behavior, and providers. Raw provider credentials are rejected;
use environment variable or credential-reference names.

The RFC-0005 Composition Manager applies fixed five-tier precedence:
Plugin Defaults → Bundle Configuration → Profile Configuration → Environment
Configuration → Explicit Runtime Overrides. `:extends` chains, shipped
composition defaults, and profile-local/CLI patches resolve into Profile
Configuration; `:time-context` and plugin-row `:config` deep-merge while other
fields replace. Cycles, invalid keys, and unsafe forms fail closed. Use
`--dump-config` to inspect layer sources and the effective result.

### 3.2 MCP, LSP, and web example

```lisp
(:id "research"
 :version "1.0.0"
 :configuration (:allow-network-p t :approval-policy :never)
 :bundles (:core-base :core-orchestration)
 :plugins
 ((:id :core/builtin-tools
   :plugin :core/builtin-tools
   :config (:web-config (:enabled t
                         :search-backend :tavily
                         :search-endpoint "https://api.tavily.com/search"
                         :search-api-key-env "TAVILY_API_KEY")))
  (:id :core/mcp
   :plugin :core/mcp
   :config (:start-p t
            :servers ((:id "market-data"
                       :transport :stdio
                       :command "/path/to/market-mcp"
                       :arguments ("--stdio")
                       :timeout 10
                       :allow-tools ("quote" "fundamentals")
                       :deny-tools ("trade")
                       :auto-approve-read-only-p t))))
  (:id :core/lsp
   :plugin :core/lsp
   :config (:start-p t
            :servers ((:id "python"
                       :command "pyright-langserver"
                       :arguments ("--stdio")
                       :language-id "python"))))
  (:id :core/context-budgets
   :plugin :core/context-budgets
   :config (:context-window 32768 :output-reserve 2048))
  (:id :core/context-compaction
   :plugin :core/context-compaction
   :config (:spill-max-inline-bytes 4096))))
```

MCP server keys include transport (`:stdio`/`:http`), command/arguments,
environment, URL/headers, timeout, allow/deny filters, tool loading policy
(`:eager`/`:lazy`), approval flags, HTTP authorization references, roots,
sampling policy, and elicitation policy. LSP servers configure command,
arguments, environment, language ID, workspace roots, and timeout. Dumps redact
secrets and literal header/environment values. See
[Security review](security-review.md) for trust boundaries.

## 4. Lisp API

Load a system through ASDF (for example `(asdf:load-system "ailh-agent-runtime")`).

### 4.1 Bootstrap host runtime

```lisp
(asdf:load-system "ailh-control")
(let* ((profile (ailh-services:load-headless-profile #P"/path/to/profile.sexp"))
       (host (ailh-services:headless-profile-bootstrap-host profile))
       (runtime (ailh-services:headless-profile-runtime profile)))
  (unwind-protect
       (progn
         (ailh-boot:bootstrap-host-health host)
         (ailh-boot:bootstrap-host-plugin-composition host)
         (ailh-services:runtime-diagnostics runtime))
    (when runtime (ailh-services:runtime-close runtime))))
```

Host runtime accessors expose diagnostics, effective configuration, skills,
workflows, subagents, orchestration, and agent creation. Runtime services
contribute tools, prompts, providers, skills, and session state through scoped
contexts; scoped views follow one allocation/copy rule and strict isolation is
available for subagents. Reload operations remove old contributions and roll
back on failure.

### 4.2 Provider, agent, and tools

```lisp
(asdf:load-system "ailh-llm")
(let ((context (ailh-kernel:make-context)))
  (ailh-llm-providers:install-provider-from-config
   context
   (list :kind :deepseek :id :deepseek :model "deepseek-chat"
         :credential-env "DEEPSEEK_API_KEY"))
  (ailh-llm:complete-with-context
   context :deepseek
   (ailh-llm:make-completion-request
    :model "deepseek-chat"
    :messages (list (ailh-llm:make-user-message "Hello")))))
```

Use `make-fake-provider` for deterministic offline tests. Streaming uses the
single native block protocol generic `provider-stream` with cancelable,
incremental events.

Agent creation takes an explicit context, provider/model, tool registry,
executor, and limits. Tool definitions are separate from execution; every call
flows through the guarded pipeline for validation, permissions, approval,
sandbox policy, audit, and output bounds. See
[Developer guide](developer-guide.md) for extension points and
[Service contract inventory](service-contract-inventory.md) for contracts.

### 4.3 Sessions, orchestration, and integrations

- `ailh-session` provides the RFC-0010 Session aggregate, event-sourced
  persistence, projections, search, export, fork, replay, and recovery over
  memory/file backends.
- `ailh-workspace` and `ailh-task` provide the Workspace and Task domain
  services (`:workspace-service`, `:task-service` with lifecycle, resource
  references, dependency DAG, completion criteria, and retention), and
  `ailh-content` provides `:artifact-service` over the content store.
- `ailh-agent-runtime` provides the RFC-0007 Run Manager (`:run-manager`
  service), RFC-0009 Agent Definition registry API (`define-agent`,
  `define-agent-policy`, `get-agent-definition`,
  `register-agent-definition-version`), and handoff orchestration;
  `ailh-context` provides immutable Context Snapshots.
- `ailh-orchestration`, `ailh-workflow`, and `ailh-skills` provide tasks,
  plans/goals, workflows, managed subagents, skills, and collaboration.
- MCP/LSP, external protocol adapters (ACP/SDK), multimodal attachments, and
  advanced execution (terminal, external `run_code`, browser/computer-use
  adapters, git worktrees) use the same guarded tool and approval pipeline.
- Provider capability catalogs, routing/fallback, remote loopback control,
  and OTLP metrics/traces/logs are exposed through runtime services and CLI.

## 5. Control protocol and Emacs

The control protocol uses serializable property-list requests:

```lisp
(:ailisp-harness-control t :version 1 :id "req-1"
 :token "local-secret" :method :snapshot :params nil)
```

`serve` exchanges one request/response per line over stdio. Local loopback TCP
is available through `serve socket`. Protocol features include capabilities,
event cursors and resync, asynchronous runs, approval/question round trips,
session/agent lifecycle, inspection methods (`:inspect/*`), and diagnostics.

```lisp
(asdf:load-system "ailh-control")
(let* ((host (ailh-control:make-control-host
              :plane (ailh-control:make-control-plane)
              :session-backend (ailh-session:make-memory-session-backend)
              :context (ailh-kernel:make-context)
              :auth-token "local-secret")))
  (getf (ailh-control:control-host-call host :snapshot) :ok))
```

The Emacs package under `emacs/` provides read-only snapshot/events/approval
buffers and prompt commands. It calls protocol methods through the public
transport bridge and never loads control internals directly. See
[Protocol conformance](developer-guide.md) and `emacs/README.md` if present.

## 6. Observation and diagnostics

- `sessions projection` shows metadata, message/trace counts, usage, and
  compression state; request messages/traces explicitly.
- `sessions search` scans one session linearly with optional case sensitivity
  and limits.
- `errors` and `:errors` return the structured error-code reference; see
  [Error codes](error-codes.md).
- `diagnostics report` summarizes versions, health, capabilities, and error
  codes; `diagnostics summary` reports MCP/web readiness and degradation.
- `export otlp` sends session logs, traces, or metrics as batched HTTP JSON.
  See [Observability](observability.md).

## 7. Testing and release

```sh
qlot install                     # install project-local dependencies
./scripts/check.sh               # full quality gate
./scripts/run-tests.sh           # FiveAM suites
./scripts/check-acceptance.sh    # offline end-to-end acceptance
./scripts/check-all-plugin-boundaries.sh
./scripts/check-docs.sh
./scripts/check-emacs.sh
./scripts/bench.sh
./scripts/check-coverage.sh
./scripts/check-release.sh
./scripts/build-executable.sh
```

Offline gates cover clean compilation, FiveAM tests, Emacs ERT, documentation,
All-Plugin boundaries, acceptance, benchmark, coverage, and reproducible
release checks. Live model or market MCP checks are opt-in and print cost
warnings; see [Acceptance](acceptance.md) and [Performance](performance.md).

## 8. Known limitations

- **Tools and sandbox:** built-in tools and MCP/LSP share the guarded pipeline.
  The OS sandbox wraps child processes on a best-effort basis; timeout and
  cancellation are cooperative, and some platforms fail closed. `bash` runs as
  a one-shot `/bin/sh -c`; persistent terminals and external `run_code` use
  explicit bounded execution. Browser/computer-use adapters are disabled by
  default and require a trusted injected adapter.
- **Providers and networking:** providers use `curl` for HTTP rather than a
  native TLS stack. Streaming is incremental and cancelable; provider-specific
  capabilities vary. Model routing is ordered, non-nested, and relies on the
  configured capability catalog.
- **Sessions and persistence:** the file backend supports generation/journal
  integrity and recovery but assumes one writer process; search is linear.
  Some runtime state is in-process and is not restored after restart.
- **Orchestration:** plans/goals are session advisory state; in-memory job
  scheduling is ticked by callers; collaboration and blackboards remain
  in-process without a distributed broker. Workflow files cannot carry custom
  Lisp output parsers; register complex workflows programmatically.
- **MCP/LSP:** callbacks and notifications are bounded and mostly synchronous;
  OAuth uses configured endpoints and environment references without browser
  PKCE or persistent token storage; LSP is stdio/UTF-16 (no push diagnostics or
  completion, and file create/rename/delete are rejected). Server-initiated
  workspace edits require explicit authorization.
- **Control protocol:** single-user, loopback-only, token-authenticated, no
  TLS/multi-user authorization; event buffers are bounded and require snapshot
  resync when lagging. Emacs buffers refresh on command and have no real-time
  push.
- **Observability:** OTLP export is synchronous HTTP JSON (no gRPC/protobuf or
  queued retries); trace/span IDs are deterministic derivatives of session
  events.
- **Plugins and profiles:** plugins execute trusted in-process Lisp; profile
  `:governance (:trusted-plugins ...)` plus manifest permissions gate protected
  services. The
  local plugin store is copy/list based without marketplace or signatures.
  Profiles are trusted operator files—protect permissions and prefer credential
  references.
- **Acceptance and release:** default tests are offline and deterministic;
  live checks require explicit opt-in and user credentials. Standalone
  executables are platform-specific and unsigned.

## 9. Related documents

- [Architecture](architecture.md) and
  [Architecture decisions](architecture-decisions.md)
- [Configuration](configuration.md) and [Developer guide](developer-guide.md)
- [Roadmap](roadmap.md), [Release notes](release-notes.md), and
  [Acceptance](acceptance.md)
- [Error codes](error-codes.md), [JSON events](json-events.md), and
  [Observability](observability.md)
- [Security review](security-review.md) and
  [Persistence backends](persistence-backends.md)
