# Product Acceptance Guide

English | [中文概览](acceptance.zh.md)

This document records the end-to-end acceptance scope for the first
productization wrap-up. The automated suite is deterministic and offline: it
starts local HTTP providers and the repository's mock MCP server, but exercises
the real CLI, runtime assembly, provider transport, tool pipeline, file-backed
sessions, audit/replay, and OTLP HTTP export paths.

## Automated acceptance suite

Run only the product acceptance suite:

```sh
./scripts/check-acceptance.sh
```

The suite is `:ailh.acceptance` (`tests/product-acceptance-tests.lisp`,
66 checks). It is also part of the root `:ailh` suite, so
`./scripts/run-tests.sh` and `./scripts/check.sh` include it.

### Scenario matrix

| Scenario | Real components exercised | Assertions |
| --- | --- | --- |
| `product-acceptance-cli-e2e-stream-tools-session-resume-and-otlp` | Actual `scripts/ailisp-harness` subprocess with SBCL; local HTTP OpenAI-compatible provider over `curl`; SSE streaming; `write`/`read` built-in tools in a workspace; NDJSON event renderer; file session backend; OTLP traces/metrics over HTTP | Exit code 0; NDJSON envelope version/schema; `assistant.delta` and `tool.*` events; final message/usage; workspace file content; `sessions list/export/projection`; `context`; `model`; `diagnostics report`; durable resume in a fresh profile/runtime; OTLP `/v1/traces` and `/v1/metrics` requests |
| `product-acceptance-cli-approval-flow-runs-guarded-bash` | Profile with `:approval-policy :ask`; local HTTP provider; real `bash` tool through permission/approval/sandbox pipeline; interactive CLI prompt | Prompt shown in terminal output; `y` approval; command side effect (`approved.txt`); final assistant message |
| `product-acceptance-cli-mcp-profile-tool-loop` | Profile `:mcp-servers` stdio configuration; mock MCP subprocess; local HTTP provider; model-issued MCP tool call; durable session export; runtime diagnostics | MCP tool call/result in transcript (`MCP__MOCK__ECHO` / `echo: AAPL`); final message; diagnostics report includes MCP status |

### What the automated suite does not call

- No external LLM API is called; credentials are fake test values and the HTTP
  endpoint is loopback.
- No live market-data or external network service is used. The quant-analysis
  workflow is represented by a deterministic prompt/tool flow; market data
  quality depends on the MCP servers or network tools configured in a real
  profile.
- Opt-in live-provider checks elsewhere in the FiveAM suite skip when no real
  credentials are available. For real-provider + user market-data MCP runs, use
  the optional live acceptance template described below.

## Optional market-data MCP health check (no LLM calls)

`scripts/check-market-mcp.sh` is an explicit local diagnostic for a
user-configured market-data MCP server. It does not call an LLM provider, needs
no provider API key, and embeds no market-data credentials. It starts only the
`:MCP-SERVERS` in a safe profile through the existing runtime assembly, checks
server status/readiness, and reports discovered, filtered, and registered tools.
No MCP tool is invoked unless `--call-tool` is supplied; when supplied, the
single call goes through the existing guarded tool pipeline (permissions,
approval policy, sandbox, audit, and output bounds). Restrict tools to
read-only market-data operations with `:AUTO-APPROVE-READ-ONLY-P T`; write tools
fail closed when the profile uses `:APPROVAL-POLICY :NEVER`.

- `profiles/market-mcp.sexp.example` — safe profile template with workspace/
  session placeholders and a `market-data` stdio `:MCP-SERVERS` entry restricted
  by `:ALLOW-TOOLS`/`:DENY-TOOLS`.
- `examples/market-data-mcp/market-data-mcp-wrapper.sh.example` — local wrapper
  example that execs an installed MCP server command from
  `LISP_HARNESS_MARKET_MCP_COMMAND` and can load a credential from the process
  environment or macOS Keychain without storing it in a profile. Copy it outside
  version control, make it executable, and adapt the credential variable name
  to your server.
- `scripts/check-market-mcp.sh` + `scripts/market-mcp-health.lisp` — health
  command and deterministic key=value helper.

```sh
cp profiles/market-mcp.sexp.example ~/.config/ailisp-harness/market-mcp.sexp
# Edit /path/to/... placeholders and point :COMMAND at your real MCP server or
# copied wrapper; never add secrets to the profile.

./scripts/check-market-mcp.sh --profile ~/.config/ailisp-harness/market-mcp.sexp

# Optional one-shot read-only tool probe through the guarded pipeline:
./scripts/check-market-mcp.sh \
  --profile ~/.config/ailisp-harness/market-mcp.sexp \
  --server market-data --call-tool quote --arguments '{"symbol":"AAPL"}'
```

`--profile` can also be supplied via `LISP_HARNESS_MARKET_MCP_PROFILE`, and
`--server`/`--call-tool`/`--arguments` default from
`LISP_HARNESS_MARKET_MCP_SERVER`/`LISP_HARNESS_MARKET_MCP_TOOL`/
`LISP_HARNESS_MARKET_MCP_TOOL_ARGUMENTS`. The output reports per-server
`MCP_SERVER_ID`, `MCP_STATUS`, `MCP_READY`, `MCP_TRANSPORT`,
`MCP_LOADING_POLICY`, `MCP_PROTOCOL_VERSION`, `MCP_INSTRUCTIONS_PRESENT`,
`MCP_DISCOVERED_TOOLS`, `MCP_FILTERED_TOOLS`, `MCP_TOOLS`, `MCP_TOOL_COUNT`, and
`MCP_LAST_ERROR`. With `--call-tool` it reports `TOOL_CALL_ID`, `TOOL_CALL_OK`,
`TOOL_RESULT_LENGTH`, and a one-line truncated `TOOL_RESULT_PREVIEW` (500
characters max), or `TOOL_CALL_ERROR`. The final line is
`MARKET_MCP_HEALTH_OK=true|false`; exit code 0 means all selected servers are
ready with at least one tool and the optional probe succeeded, 1 means unhealthy
or a profile/config failure, and 2 means usage error. Tool names can be remote
names (with `--server`) or full ids such as `MCP__MARKET_DATA__MARKET_QUOTE`.

The deterministic offline suite `:ailh.market-mcp` (88 checks) covers
script usage/validation, healthy ready server with allow/deny filtering,
guarded read-only tool calls, disallowed/invalid tool calls, degraded server
diagnostics, environment defaults, and the example profile/wrapper syntax and
behavior. No external market-data network service is contacted.

## Optional live acceptance template (real provider + user market-data MCP)

This optional flow makes real DeepSeek or OpenAI-compatible provider calls and
uses a user-configured market-data MCP server. It is **not** part of
`./scripts/check.sh` and never runs by default. The deterministic offline suite
`:ailh.live-acceptance` (95 checks) verifies its skip gates, dry-run cost
warning, template preflight, provider mismatch handling, token-price
validation, cost estimation, and end-to-end orchestration against a local mock
HTTP provider + mock MCP server.

### Templates and script

- `profiles/live-acceptance-deepseek.sexp.example` — DeepSeek provider
  (`DEEPSEEK_API_KEY`) + stdio market-data MCP template.
- `profiles/live-acceptance-openai.sexp.example` — OpenAI-compatible provider
  (`OPENAI_API_KEY`, edit `:BASE-URL`/`:MODEL` for gateways) + stdio
  market-data MCP template.
- `scripts/check-live-acceptance.sh` — opt-in orchestrator; prints the cost/token
  warning, runs preflight, invokes `scripts/ailisp-harness`, and verifies the
  durable session.
- `scripts/live-acceptance-verify.lisp` — preflight (safe profile/runtime/
  provider/MCP/credential validation, no network) and post-run verification
  (NDJSON envelopes, final answer, session token totals, optional user-configured
  cost estimate, successful MCP tool result, optional Markdown export). Secrets
  are never printed.

Copy a template outside version control (for example
`~/.config/ailisp-harness/live-acceptance.sexp`), replace every `/path/to/...`
placeholder and the MCP command/arguments, and restrict `:allow-tools` to
read-only market-data tools. Before a live model call, run
`./scripts/check-market-mcp.sh --profile <your-profile>` to validate the MCP
entry without any LLM request. **Never put API keys or market-data secrets in the
profile**; the provider uses the environment credential, and an MCP server that
needs credentials should use a local wrapper/keychain-managed command or a
credential-free endpoint.

### Dry-run, then live run

```sh
cp profiles/live-acceptance-deepseek.sexp.example ~/live-acceptance.sexp
# edit workspace/session/MCP paths; never add secrets to the profile

export DEEPSEEK_API_KEY="..."
export LISP_HARNESS_LIVE_E2E=1
export LISP_HARNESS_LIVE_PROVIDER=deepseek
export LISP_HARNESS_LIVE_PROFILE="$HOME/live-acceptance.sexp"

# Validate profile/runtime/MCP config and print the cost warning only:
./scripts/check-live-acceptance.sh --dry-run

# After reviewing the warning and your provider pricing, make the live call:
LISP_HARNESS_LIVE_OUTPUT_DIR="$HOME/live-acceptance-results" \
  ./scripts/check-live-acceptance.sh
```

Use `LISP_HARNESS_LIVE_PROVIDER=openai` and `OPENAI_API_KEY` with the OpenAI
template. Optional controls: `--model`/`LISP_HARNESS_LIVE_MODEL`,
`--prompt`/`LISP_HARNESS_LIVE_PROMPT`, `--max-turns`/
`LISP_HARNESS_LIVE_MAX_TURNS` (default 4), `--skip-mcp-check`/
`LISP_HARNESS_LIVE_REQUIRE_MCP=0` for a provider-only smoke test,
`LISP_HARNESS_LIVE_OUTPUT_DIR` to retain NDJSON events and Markdown transcript,
and the optional price parameters `--price-input-per-million N`,
`--price-output-per-million N`, `--price-currency LABEL` (or the matching
`LISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION`,
`LISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION`,
`LISP_HARNESS_LIVE_PRICE_CURRENCY` environment variables, currency default
`USD`) to print a post-run token cost estimate. Both prices must be supplied
together or both omitted; prices must be non-negative decimals. The estimate is
computed locally from session token totals and user-entered prices — it is not
a provider invoice and does not query billing APIs.

### Skip conditions and failure behavior

Missing opt-in gates print a clear `SKIP:` message and exit 0 without network
calls:

| Condition | Behavior |
| --- | --- |
| `LISP_HARNESS_LIVE_E2E` is not `1` | `SKIP: live acceptance disabled` |
| `LISP_HARNESS_LIVE_PROVIDER` is unset | `SKIP: ... not set (use deepseek or openai)` |
| `DEEPSEEK_API_KEY` / `OPENAI_API_KEY` is empty | `SKIP: ... is not set` |
| `LISP_HARNESS_LIVE_PROFILE` and `--profile` are unset | `SKIP: no live profile` + template hint |
| Invalid provider value/arguments | usage error exit 2 |

After opt-in gates pass, configuration problems fail loudly (exit 1) before
any provider call: missing profile file, placeholder/missing workspace or MCP
command, provider kind mismatch (`LISP_HARNESS_LIVE_PROVIDER` vs profile),
`:PROVIDER-ID` not matching a concrete entry in `:PROVIDERS` (model routes are
not supported by this template), unresolvable credential env, missing
`:SESSION-DIRECTORY`, invalid/partial price parameters, or no `:MCP-SERVERS`
while `LISP_HARNESS_LIVE_REQUIRE_MCP=1`. Verification fails with
exit 1 if no `run.finished`/final message was recorded, or if no successful
`MCP__*` tool result exists while MCP checking is enabled. Missing prices are
valid and simply report `ESTIMATED_COST=unavailable`.

### Token and cost warning

Before any live request, the script prints a prominent warning containing the
profile, provider, model, credential env name (never the value), MCP count/ids,
turn cap, output cap, session directory, and scope. The shipped templates set
`:DEFAULT-MAX-TOKENS 512` per provider request and the script defaults to
`--max-turns 4`; the default prompt is short and asks for a concise quant
summary. Actual token usage and billing still depend on provider pricing and any
MCP tool schemas/results returned by the user's server. `--dry-run` prints the
same warning (including the configured price line, if any) and validates
everything without making a network call.

When configured, the warning includes the price line
`Token pricing: input=<N>/M output=<N>/M <currency>` and warns that it is only
a user-configured estimate after the run, not billing. On success, verification
prints `VERIFY_OK=1`, MCP call/success counts and tool names, the last model
response total from `run.finished` (`FINAL_RESPONSE_TOTAL_TOKENS=...`),
session-wide token totals from the session projection (`PROMPT_TOKENS`,
`COMPLETION_TOKENS`, `TOTAL_TOKENS`, `RESPONSES_WITH_USAGE`,
`RESPONSES_WITHOUT_USAGE`), the configured prices (`PRICE_INPUT_PER_MILLION`,
`PRICE_OUTPUT_PER_MILLION`, `PRICE_CURRENCY`), and either
`ESTIMATED_INPUT_COST`/`ESTIMATED_OUTPUT_COST`/`ESTIMATED_COST` with
`COST_ESTIMATE_NOTE=user-configured prices; not a provider invoice` (plus a
`COST_ESTIMATE_WARNING` if any successful response lacked usage) or
`ESTIMATED_COST=unavailable` with instructions to set both price variables. The
final message and `LIVE_ACCEPTANCE_PASSED=1` follow. The durable session remains
under the profile's session directory and optional artifacts are written to
`LISP_HARNESS_LIVE_OUTPUT_DIR`.

## Manual acceptance checklist

Run these checks against your own profile and credentials before treating a
deployment as usable. The checklist mirrors the user-facing flow of a normal
terminal session.

### 1. CLI and configuration smoke

```sh
./scripts/ailisp-harness version
./scripts/ailisp-harness help
./scripts/ailisp-harness errors
./scripts/ailisp-harness --profile profile.sexp --dump-config
./scripts/ailisp-harness --profile profile.sexp schema dump
```

- `version`/`help` exit 0.
- `--dump-config` shows composed layers and effective values with credentials
  redacted.
- Profile validation rejects unknown keys, raw secrets, and invalid provider
  configuration with exit code 4.

### 2. Minimal provider run

Use a profile with an OpenAI-compatible or DeepSeek provider entry whose
`:credential-env` names an environment variable (never place the secret in the
profile):

```sh
export DEEPSEEK_API_KEY="..."
./scripts/ailisp-harness --profile profile.sexp \
  run --json --stream --session-id acceptance-smoke \
  "用三句话解释 AAPL 的动量与估值风险。"
```

- Exit code 0.
- Stdout contains versioned NDJSON envelopes (`schema:
  "ailisp-harness.run.event"`, `version: 1`).
- `run.finished` includes the final message and token usage.
- The workspace and session directory contain only expected files under the
  configured sandbox/paths.

### 3. Quant-analysis workflow (US equities)

Use a prompt that asks for a structured analysis, e.g.:

```text
分析 AAPL 当前的美股量化信号：趋势、波动率、成交量、估值和主要风险。
如果已配置行情 MCP 或搜索工具，请先取数并注明数据来源与时间；不要编造实时价格。
输出：数据来源、指标表、结论、风险与不确定性。
```

Verify:

- The model can call configured filesystem tools (`read`/`write`/`edit`/`glob`/
  `grep`), shell tools (`bash`, requiring approval), and MCP tools
  (`MCP__<SERVER>__<TOOL>`).
- Tool calls and results appear in `--json --stream` events and in
  `sessions export ... --format markdown`.
- Without MCP market-data tools, search credentials, or web access, the
  assistant clearly states that it cannot fetch live quotes; do not accept
  fabricated prices as a system pass.
- High-risk `bash` calls prompt for approval in an interactive terminal and are
  auto-denied in non-interactive runs.

### 4. Session lifecycle and context visibility

```sh
./scripts/ailisp-harness --profile profile.sexp sessions list
./scripts/ailisp-harness --profile profile.sexp \
  sessions projection acceptance-smoke --with-messages --with-trace
./scripts/ailisp-harness --profile profile.sexp \
  sessions export acceptance-smoke --format markdown
./scripts/ailisp-harness --profile profile.sexp sessions replay acceptance-smoke
./scripts/ailisp-harness --profile profile.sexp \
  context acceptance-smoke --with-prompt
./scripts/ailisp-harness --profile profile.sexp model
./scripts/ailisp-harness --profile profile.sexp diagnostics report
```

A second `run --session-id acceptance-smoke "follow up"` must resume the durable
history in a fresh process and preserve prior messages/events. Fork/export cut
points and metadata/update commands can be spot-checked from the user guide.

### 5. MCP / LSP profile wiring

Add an MCP server to the profile (`:mcp-servers` with explicit command/working
directory/environment and `:allow-tools`) and restart the CLI. Verify:

- `diagnostics report` shows the server ready (or records a bounded error
  without blocking other servers).
- Only allow-listed MCP tools are registered; denied tools stay absent.
- A prompt that requests the MCP tool results in a tool call/result in the
  session export.

LSP servers are configured similarly with `:lsp-servers` and workspace roots;
their navigation/edit tools use the same permission, approval, sandbox, and
audit pipeline.

### 6. Interactive chat, TUI, cancellation, and slash commands

```sh
./scripts/ailisp-harness --profile profile.sexp chat --plain
# or on a TTY:
./scripts/ailisp-harness --profile profile.sexp chat
```

Spot-check `/help`, `/session`, `/model`, `/compact`, `/export`/session
commands exposed by the command registry, Ctrl-C cooperative cancellation
(SBCL/POSIX), approval prompts, and question prompts. The TUI is a
line-oriented ANSI facade, not a raw-mode editor.

### 7. Remote loopback control and OTLP export

```sh
# Terminal 1
./scripts/ailisp-harness --profile profile.sexp --auth-token local-secret \
  serve socket --port 0

# Terminal 2 (use the printed port)
./scripts/ailisp-harness remote --remote-port PORT \
  --auth-token local-secret capabilities
./scripts/ailisp-harness remote --remote-port PORT \
  --auth-token local-secret snapshot
```

Export a session to a local/collector OTLP HTTP endpoint:

```sh
./scripts/ailisp-harness --profile profile.sexp \
  export otlp acceptance-smoke \
  --endpoint http://127.0.0.1:4318/otlp/v1/logs --signal traces
./scripts/ailisp-harness --profile profile.sexp \
  export otlp acceptance-smoke \
  --endpoint http://127.0.0.1:4318/otlp/v1/logs --signal metrics
```

The exporter is synchronous JSON over HTTP and reports exported span/metric
counts; 2xx responses are success.

## Accepted baseline and limitations

At the current productization baseline, the deterministic acceptance suite
passes 66/66 checks, the market-MCP health suite passes 88/88 checks, the
optional live-template suite passes 95/95 checks, and the full quality gate
(`./scripts/check.sh`) passes with zero compiler warnings and zero test failures
(6412 FiveAM checks: 6410 pass, 2 opt-in live-provider skips).
Known acceptance boundaries:

- Live LLM/API and live market-data acceptance requires user credentials and
  configured MCP/web tools; it is intentionally not part of the offline gate.
  Use the optional `scripts/check-live-acceptance.sh` template flow above, which
  requires explicit `LISP_HARNESS_LIVE_E2E=1` opt-in, prints a cost warning, and
  can optionally compute a local user-priced estimate rather than a provider
  invoice.
- There is no bundled market-data provider, browser engine, or desktop-input
  driver. MCP servers are trusted local processes configured by the user.
- Filesystem writes are workspace-contained; shell execution is one-shot
  `/bin/sh -c` with approval/sandbox policy and no full terminal emulator.
- Sessions are file-backed with single-process writer ownership; cross-process
  locking and indexed cross-session search are not implemented.
- OTLP traces/metrics are deterministic derivations from session events, not
  live wall-clock distributed tracing, and export is synchronous JSON without
  retry queues.

See [performance.md](./performance.md) for the deterministic performance and
stability baseline, and [user-guide.md](./user-guide.md) for the full CLI,
profile, and API reference.
