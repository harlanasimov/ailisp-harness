# Product Acceptance Guide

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

The suite is `:lisp-harness.acceptance` (`tests/product-acceptance-tests.lisp`,
66 checks). It is also part of the root `:lisp-harness` suite, so
`./scripts/run-tests.sh` and `./scripts/check.sh` include it.

### Scenario matrix

| Scenario | Real components exercised | Assertions |
| --- | --- | --- |
| `product-acceptance-cli-e2e-stream-tools-session-resume-and-otlp` | Actual `scripts/lisp-harness` subprocess with SBCL; local HTTP OpenAI-compatible provider over `curl`; SSE streaming; `write`/`read` built-in tools in a workspace; NDJSON event renderer; file session backend; OTLP traces/metrics over HTTP | Exit code 0; NDJSON envelope version/schema; `assistant.delta` and `tool.*` events; final message/usage; workspace file content; `sessions list/export/projection`; `context`; `model`; `diagnostics report`; durable resume in a fresh profile/runtime; OTLP `/v1/traces` and `/v1/metrics` requests |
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
  credentials are available.

## Manual acceptance checklist

Run these checks against your own profile and credentials before treating a
deployment as usable. The checklist mirrors the user-facing flow of a normal
terminal session.

### 1. CLI and configuration smoke

```sh
./scripts/lisp-harness version
./scripts/lisp-harness help
./scripts/lisp-harness errors
./scripts/lisp-harness --profile profile.sexp --dump-config
./scripts/lisp-harness --profile profile.sexp schema dump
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
./scripts/lisp-harness --profile profile.sexp \
  run --json --stream --session-id acceptance-smoke \
  "用三句话解释 AAPL 的动量与估值风险。"
```

- Exit code 0.
- Stdout contains versioned NDJSON envelopes (`schema:
  "lisp-harness.run.event"`, `version: 1`).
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
./scripts/lisp-harness --profile profile.sexp sessions list
./scripts/lisp-harness --profile profile.sexp \
  sessions projection acceptance-smoke --with-messages --with-trace
./scripts/lisp-harness --profile profile.sexp \
  sessions export acceptance-smoke --format markdown
./scripts/lisp-harness --profile profile.sexp sessions replay acceptance-smoke
./scripts/lisp-harness --profile profile.sexp \
  context acceptance-smoke --with-prompt
./scripts/lisp-harness --profile profile.sexp model
./scripts/lisp-harness --profile profile.sexp diagnostics report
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
./scripts/lisp-harness --profile profile.sexp chat --plain
# or on a TTY:
./scripts/lisp-harness --profile profile.sexp chat
```

Spot-check `/help`, `/session`, `/model`, `/compact`, `/export`/session
commands exposed by the command registry, Ctrl-C cooperative cancellation
(SBCL/POSIX), approval prompts, and question prompts. The TUI is a
line-oriented ANSI facade, not a raw-mode editor.

### 7. Remote loopback control and OTLP export

```sh
# Terminal 1
./scripts/lisp-harness --profile profile.sexp --auth-token local-secret \
  serve socket --port 0

# Terminal 2 (use the printed port)
./scripts/lisp-harness remote --remote-port PORT \
  --auth-token local-secret capabilities
./scripts/lisp-harness remote --remote-port PORT \
  --auth-token local-secret snapshot
```

Export a session to a local/collector OTLP HTTP endpoint:

```sh
./scripts/lisp-harness --profile profile.sexp \
  export otlp acceptance-smoke \
  --endpoint http://127.0.0.1:4318/otlp/v1/logs --signal traces
./scripts/lisp-harness --profile profile.sexp \
  export otlp acceptance-smoke \
  --endpoint http://127.0.0.1:4318/otlp/v1/logs --signal metrics
```

The exporter is synchronous JSON over HTTP and reports exported span/metric
counts; 2xx responses are success.

## Accepted baseline and limitations

At the first productization wrap-up, the deterministic acceptance suite passes
66/66 checks, and the full quality gate (`./scripts/check.sh`) passes with zero
compiler warnings and zero test failures. Known acceptance boundaries:

- Live LLM/API and live market-data acceptance requires user credentials and
  configured MCP/web tools; it is intentionally not part of the offline gate.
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
