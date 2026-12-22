# Error Codes and Exit Codes

This reference documents the stable error codes exposed by the control protocol,
the CLI exit codes, and the canonical LLM/provider failure kinds. The machine-
readable reference lives in `src/control/errors.lisp` and is available at
runtime through `control-error-code-reference` and `control-error-code-find`
(control method `:errors` / `:inspect/error-codes`, CLI command
`lisp-harness errors`).

Each entry has `:code`, `:family` (`:control` or `:provider`), `:category`,
`:description`, `:condition-types` (Lisp condition type names), `:retryable-p`,
and an optional `:cli-exit-code`. Note that `:invalid-request` exists in both
the `:control` and `:provider` families; use the family/category to
disambiguate or inspect the full reference.

## Control protocol codes

| Code | Category | Condition types | Retryable | Notes |
| --- | --- | --- | --- | --- |
| `:invalid-request` | client | `INVALID-CONTROL-REQUEST`, `INVALID-CONTROL-MESSAGE` | no | Malformed envelope/method/params; CLI exit 2 |
| `:unsupported-version` | protocol | `UNSUPPORTED-CONTROL-VERSION` | no | Request declares unsupported protocol version; CLI exit 2 |
| `:unauthorized` | auth | `UNAUTHORIZED-CONTROL-REQUEST` | no | Missing/invalid local control token (CLI normally exits 1) |
| `:unknown-method` | protocol | `UNKNOWN-CONTROL-METHOD` | no | Method not supported by host; CLI exit 2 |
| `:invalid-cursor` | protocol | `INVALID-CONTROL-CURSOR` | no | Malformed or ahead-of-stream follow cursor |
| `:resync-required` | protocol | `CONTROL-RESYNC-REQUIRED` | no | Cursor predates retained events; request a snapshot |
| `:unknown-approval` | not-found | `UNKNOWN-APPROVAL-REQUEST` | no | Unknown approval id; CLI exit 3 |
| `:approval-already-decided` | conflict | `APPROVAL-ALREADY-DECIDED` | no | Approval already resolved |
| `:unknown-question` | not-found | `UNKNOWN-QUESTION-REQUEST` | no | Unknown question id; CLI exit 3 |
| `:question-already-answered` | conflict | `QUESTION-ALREADY-ANSWERED` | no | Question already answered |
| `:timeout` | timeout | `CONTROL-WAIT-TIMEOUT` | yes | Host wait timed out |
| `:agent-busy` | conflict | `CONTROL-AGENT-BUSY`, `AGENT-ALREADY-RUNNING` | yes | Target agent already has an active run |
| `:transport-unavailable` | transport | `CONTROL-TRANSPORT-UNAVAILABLE` | no | Optional transport could not start |
| `:no-host` | not-found | `CONTROL-HOST-MISSING` | no | No default control host installed; CLI exit 3 |
| `:not-found` | not-found | `UNKNOWN-SESSION`, `UNKNOWN-CONTROL-ENTRY` | no | Session/agent/kernel/store entry missing; CLI exit 3 |
| `:failed` | runtime | `HARNESS-ERROR` | no | Domain error while handling the request |
| `:internal-error` | runtime | `ERROR` | no | Unexpected internal error |

`control-host-dispatch` converts conditions to `(:ok nil :error (list :code ...
:message ... :details ...))` responses. Control protocol envelopes are described
in `docs/architecture.md` (M16 section).

## Provider error kinds

Provider failures expose structured metadata (`provider-error-kind`,
`provider-error-code`, `provider-error-request-id`,
`provider-error-status-code`, `provider-error-retry-after`) and are also
retried according to `retryable-error-p`.

| Kind | Category | Condition types | Retryable |
| --- | --- | --- | --- |
| `:timeout` | timeout | `PROVIDER-TIMEOUT-ERROR` | yes |
| `:rate-limit` | rate-limit | `PROVIDER-RATE-LIMIT-ERROR` | yes |
| `:transient` | transient | `PROVIDER-TRANSIENT-ERROR` | yes |
| `:authentication` | auth | `PROVIDER-AUTHENTICATION-ERROR`, `CREDENTIAL-NOT-FOUND` | no |
| `:invalid-request` | client | `PROVIDER-INVALID-REQUEST-ERROR` | no |
| `:context-overflow` | client | `PROVIDER-CONTEXT-OVERFLOW-ERROR` | no |
| `:response` | response | `PROVIDER-RESPONSE-ERROR` | no |
| `:unexpected` | runtime | `PROVIDER-UNEXPECTED-ERROR` | no |
| `:generic` | runtime | `PROVIDER-ERROR` | no |

HTTP status mapping (see `src/llm/errors.lisp`): 408/504 map to timeout, 429 to
rate-limit, 5xx to transient, 401/403 to authentication, 400/404/422 to
invalid-request, context-overflow responses to context-overflow, and malformed
or unexpected responses to response/unexpected/generic as appropriate. Concrete
provider adapters redact resolved credentials from messages and diagnostics.

## Attachment conditions (M25.2)

`lisp-harness.attachments` defines `attachment-error` with:

- `invalid-attachment` — invalid bytes/base64/digest, unsupported or mismatched
  image media, invalid kind/metadata, missing/unreadable file, or dedup
  kind/media conflicts.
- `attachment-limit-exceeded` — image/file/total/count bound exceeded.
- `attachment-not-found` — unknown attachment id or `attachment://` locator.

CLI `--image`/`--file` ingestion converts attachment failures into
`invalid-cli-arguments` (exit code 2); `read_image` converts them into
`builtin-tool-error` tool failures while path authorization failures remain
`tool-permission-denied` from the executor permission pipeline.

## Advanced execution conditions (M25.3)

`lisp-harness.execution.adapters` defines `execution-error` with:

- `invalid-execution-config` — invalid terminal/run_code/worktree config,
  missing executables, invalid language templates, or unsafe worktree directory.
- `terminal-error` and subtypes `terminal-not-found`, `terminal-limit-exceeded`,
  `terminal-unavailable`, `terminal-closed` — persistent terminal session
  failures, unsupported PTY mode, closed/already-exited sessions, or limits.
- `code-execution-error` — run_code boundary/configuration failures.
- `browser-adapter-error` / `browser-adapter-unavailable` and
  `computer-use-adapter-error` / `computer-use-adapter-unavailable` — adapter
  action/validation failures or disabled/unavailable adapters.
- `worktree-error` / `worktree-not-found` — git worktree creation/removal,
  containment, repository, approval-gated git, or unknown active worktree entry.

Built-in advanced tools are often high-risk and `side-effect-p t`, so handler
validation/execution failures on those tools are reported by the tool pipeline as
`tool-outcome-unknown` with the underlying `builtin-tool-error` as cause;
approval/permission/sandbox-denied/timeout/cancellation conditions are re-raised
with their specific types. Read/list style tools surface `builtin-tool-error`
directly. Worktree create/remove and terminal/run_code/browser/computer actions
all emit normal permission/sandbox/approval/side-effect-intent audit events.

## Advanced MCP/LSP conditions (M25.4)

`lisp-harness.integrations` adds typed conditions for protocol capabilities and
authorization:

- `mcp-authorization-error` — invalid authorization config/URL/env/scope
  settings, token endpoint HTTP/JSON failures, or missing OAuth credentials;
  messages redact client secrets/tokens.
- `mcp-capability-error` — operation requires an unsupported/disabled server or
  client capability (for example sampling/elicitation/executeCommand/prompts/
  subscriptions).
- `mcp-sampling-error` — malformed sampling request or handler/provider failure;
  disabled capability maps to JSON-RPC `-32601`, invalid parameters to `-32602`,
  handler failures to `-32603`.
- `mcp-elicitation-error` — invalid elicitation schema/response or handler
  failure; invalid schema maps to `-32602`, handler errors to `-32603`, and no
  question hook/handler declines.
- `lsp-capability-error` — server does not advertise a required formatting,
  rename, code-action, or command capability.
- `lsp-edit-error` — unsupported/malformed WorkspaceEdit, URI/path authorization
  failure, version mismatch, overlapping/invalid ranges, oversized result, or
  rejected file create/rename/delete operations.

New manager tools are ordinary guarded tools: prompt/resource/subscription/sync/
preview tools are low risk, while `lsp_apply_format`/`lsp_apply_rename`/
`lsp_apply_code_action` are medium risk with approval and read+write roots.
Because side-effect tools are marked `side-effect-p t`, handler validation or
execution failures on apply tools surface through the tool pipeline as
`tool-outcome-unknown` with the underlying condition as cause; approval/
permission/sandbox-denied/timeout/cancellation conditions retain their specific
types. MCP server-initiated request errors are returned as JSON-RPC error
responses to the server; HTTP server-initiated requests fail closed with
`mcp-protocol-error`.

## Provider routing and remote client conditions (M25.5)

`lisp-harness.llm.providers` adds:

- `invalid-model-route` (subclass of `invalid-provider-config`) — invalid route
  id/targets/fallback kinds/feature requirements, self-targeting or nested
  routing providers, or unknown route target providers; profile loading maps
  these to invalid profile/config errors (CLI exit code 4).
- Route invocation exhaustion/ineligibility signals
  `provider-invalid-request-error` with code `:no-eligible-target`; fallback
  failures re-signal the last provider error (for example timeout/transient).

`lisp-harness.control` adds:

- `control-client-error` — malformed/mismatched control responses from a client
  transport (`:invalid-response-id`).
- `control-client-transport-error` (`:transport-error`) — closed client,
  connection/setup timeout, loopback validation failure, or read/write/EOF
  failures.
- `control-remote-error` — remote host returned `:ok nil`; carries server
  `:code`/`:details` and the response envelope. CLI `remote` maps
  not-found/approval/question/no-host codes to exit 3, invalid-request/version/
  method/cursor/resync codes to exit 2, and other remote/transport codes to
  exit 1.

## CLI exit codes

Defined in `src/cli/cli.lisp` (`+exit-ok+` … `+exit-config+`, exported from
`lisp-harness.cli`):

| Code | Meaning |
| --- | --- |
| `0` | Success (including `help`/`version`) |
| `1` | Runtime error (profile execution, control host failure, OTLP export failure, etc.) |
| `2` | Usage error (unknown command/option, missing required argument, control `:invalid-request`) |
| `3` | Not found (unknown session, unresolved store entry, control `:not-found`/`:unknown-approval`/`:unknown-question`/`:no-host`) |
| `4` | Profile/config error (malformed or invalid headless profile, provider configuration) |

## Observability error conditions

`lisp-harness.observability` defines `observability-error` with:

- `invalid-otlp-config` — invalid endpoint, headers, service/scope metadata,
  timeout, batch limit, or transport configuration.
- `otlp-export-error` — transport or HTTP export failure; reader accessors
  expose the HTTP status (when available) and the number of records that were
  already exported.

OTLP export failures surface as CLI exit code 1; the session log itself remains
unaffected.
