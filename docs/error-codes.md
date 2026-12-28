# Error Codes and Exit Codes

This reference documents the stable, machine-readable error codes, CLI exit codes, and provider failure kinds exposed by AILisp Harness. It is aligned with the current implementation (Harness `0.6.0`).

Error reports must distinguish control protocol, CLI, provider, and module conditions and must be redacted. When adding public error codes, exit codes, or compatibility mappings, update the implementation, tests, and this reference together.

## 1. Sources of truth

- **Structured reference:** `ailh-control:control-error-code-reference` returns a fresh copy of the canonical entries; `control-error-code-find` looks up the first entry matching a `:code` keyword. `ailh-services:application-service-error-code-reference` re-exports the same reference across the service boundary.
- **Control protocol:** `:errors` and `:inspect/error-codes` return the reference; `:diagnostics/report` includes it under `:error-codes` and advertises the `:error-codes` capability. `ailh-control:condition-to-control-error` converts conditions into safe wire error plists.
- **CLI:** `ailisp-harness errors` prints the reference as Lisp data (exit `0`). Error conditions are rendered to stderr and mapped to exit codes by `run-cli` and `%cli-protocol-result` in `src/cli/cli.lisp`/`src/cli/render.lisp`, with constants in `src/cli/context.lisp`.
- **External protocols:** ACP and SDK adapters translate control errors with `condition-to-json-rpc-error` in `src/protocols/json-rpc.lisp`; ACP run failures use JSON-RPC `-32000` with status/stop-reason data.
- **Provider layer:** `src/llm/conditions.lisp`, `src/llm/errors.lisp`, `src/llm/retry.lisp`, and `src/llm/gateway.lisp` define provider conditions, HTTP-status mapping, retryability, and routing fallback behavior.

Canonical error-code entries are data only; callers must still follow the actual CLI/control/service mapping described below.

## 2. Error reference entry fields

Each entry returned by `control-error-code-reference` is a plist with these fields:

| Field | Type | Meaning |
| --- | --- | --- |
| `:code` | keyword | Stable error code within `:family` (for example `:invalid-request`, `:rate-limit`). The same code may appear in both the `:control` and `:provider` families (`:timeout`, `:invalid-request`); disambiguate with `:family`. |
| `:family` | `:control` or `:provider` | Which subsystem owns the code. |
| `:category` | keyword | Coarse classification: `:client`, `:protocol`, `:auth`, `:not-found`, `:conflict`, `:timeout`, `:transport`, `:runtime`, `:rate-limit`, `:transient`, `:response`. |
| `:description` | string | Human-readable summary suitable for diagnostics or UI rendering. |
| `:condition-types` | list of strings | Uppercase Lisp condition type names that produce this code (for example `"INVALID-CONTROL-REQUEST"`). |
| `:retryable-p` | boolean | Advisory retryability flag. Provider `:timeout`, `:rate-limit`, and `:transient` are retryable; control `:timeout` and `:agent-busy` are marked retryable for consumers that implement retry logic. |
| `:cli-exit-code` | integer or `NIL` | Reference hint for typical CLI mapping (`2` usage, `3` not found); `NIL` means no single fixed exit code (fall back to command context, normally `1`, or to explicit mapping below). |

Because `control-error-code-find` returns the first entry with the requested `:code`, callers that need a provider-family entry should scan the full reference and match both `:code` and `:family`.

## 3. CLI exit codes

Constants live in `src/cli/context.lisp`:

| Exit code | Constant | Meaning | Typical causes |
| --- | --- | --- | --- |
| `0` | `+exit-ok+` | Success | Normal command completion, `help`, `version`, `errors`, read/inspect commands, and clean interactive exit. |
| `1` | `+exit-error+` | Runtime error | Agent run failure or cancellation (`run`/`chat`), OTLP export failure, session plugin-composition incompatibility, control request failure without a more specific mapping, unexpected exceptions, generic `cli-error` with default exit code. |
| `2` | `+exit-usage+` | Usage/argument error | Unknown command or option, missing option value, invalid option value or conflicting options, missing required positional arguments (for example `run` without a prompt), `invalid-cli-arguments`, and remote control codes `:invalid-request`, `:unsupported-version`, `:unknown-method`, `:invalid-cursor`, `:resync-required`. |
| `3` | `+exit-not-found+` | Not found | Missing/unknown durable session, agent, kernel/store entry, approval or question id; `--continue` with no durable session; `sessions pick` with no sessions; `models`/`model` with an unknown provider id; remote codes `:not-found`, `:unknown-approval`, `:unknown-question`, `:no-host`; service conditions classified as `:not-found`. |
| `4` | `+exit-config+` | Profile/configuration error | Missing, malformed, or invalid profile; unknown profile keys; invalid profile composition or patch; management/profile validation failure; missing provider id or model for `run`/`chat`; invalid runtime permission/approval overrides; plugin/provider setup failures during profile loading; `config dump`, `schema dump`, and `diagnostics` control failures that are not `:not-found` or `:invalid-request`. |

Actual mapping rules in `run-cli` (evaluated in this order):

1. `invalid-cli-arguments` -> `cli-error-exit-code` (default `2`; JSON code `usage`).
2. `invalid-headless-profile` -> `cli-error-exit-code` (default `4`; JSON code `config`).
3. Other `cli-error` -> its `:exit-code` slot (default `1`; JSON code `error`). For example `run --continue` without a session and `sessions pick` with no sessions signal `cli-error` with exit code `3`.
4. Any other condition -> `service-error-kind`:
   - `:not-found` (for example `service-unknown-session` or `unknown-session`) -> `3`, JSON code `not-found`;
   - `:error` (another `harness-error`) -> `1`, JSON code `error`;
   - `:unexpected` -> `1`, JSON code `error`.

Control responses received through `%cli-protocol-result` override the command's fallback exit code: `:not-found` -> `3`, `:invalid-request` -> `2`, otherwise the command-specific fallback (`1` by default, `4` for `config dump`, `schema dump`, and `diagnostics`). `remote` uses its own explicit mapping for `:not-found`/`:unknown-approval`/`:unknown-question`/`:no-host` -> `3`, usage codes listed above -> `2`, and other remote/transport errors -> `1`.

The `:cli-exit-code` field in the structured reference is therefore a hint, not a complete mapping: for instance, the reference leaves `:invalid-cursor` and `:resync-required` unset, while `remote` maps them to `2`.

### JSON error envelope

When `--json` is present, CLI error handlers emit a versioned NDJSON `cli.error` envelope to stdout in addition to the `ailisp-harness: ...` message on stderr:

```json
{
  "schema": "ailisp-harness.run.event",
  "version": 1,
  "type": "cli.error",
  "sequence": null,
  "run_id": null,
  "data": {
    "code": "usage",
    "message": "Unknown CLI option --wat."
  }
}
```

`data.code` values are `usage` (invalid CLI arguments), `config` (invalid profile/configuration), `not-found` (condition classified by `service-error-kind` as `:not-found`), or `error` (generic `cli-error` and all other failures). The JSON code is condition-based and is not always identical to the numeric exit code (a generic `cli-error` carrying explicit exit `3` still emits `data.code: "error"`). `remote --json` errors print an `:error` object carrying the service `:code` and `:message`.

## 4. Control protocol error responses

The control protocol (`+control-protocol-version+` = `1`) uses versioned line-delimited S-expression envelopes tagged with `:AILISP-HARNESS-CONTROL T`, `:VERSION`, `:ID`, and `:OK`. Error responses have this shape:

```lisp
(:ailisp-harness-control t
 :version 1
 :id "request-id"
 :ok nil
 :error (:code :not-found
         :message "No stored session with id ..."
         :details (:session-id "missing")))
```

`condition-to-control-error` maps server-side conditions as follows:

| Source condition | Wire `:code` | `:message` / `:details` |
| --- | --- | --- |
| `control-protocol-error` subclasses | Condition's own `:code` | Condition report text; `:details` includes `:condition-type` and the condition's details. |
| `unknown-control-entry` | `:not-found` | Condition report; `:details` includes `:kind` and `:id`. |
| `unknown-session` | `:not-found` | Condition report; `:details` includes `:session-id`. |
| `agent-already-running` | `:agent-busy` | Condition report; `:details` is `NIL`. |
| `session-plugin-composition-incompatible` | `:composition-incompatible` | Condition report; `:details` includes `:condition-type`, `:reason`, `:recorded`, `:current`, and `:mismatches`. |
| Other `harness-error` | `:failed` | Condition report; `:details` includes `:condition-type`. |
| Any other error | `:internal-error` | Fixed message `"Internal control error."`; `:details` includes only `:condition-type` (no raw exception payload). |

Wire error data is coerced with safe data rules: finite numbers, keywords, strings, proper lists only; depth limit `32`, list limit `100000`, string limit `1048576` characters. Secret values must not be placed in messages or details; provider and transport errors are sanitized before crossing the control boundary. Malformed wire input is answered with a `:invalid-request` error response and a `NIL` id.

The service boundary translates these into `service-control-error` subclasses while preserving `:code`, `:reason`, `:details`, and `:cause` (`service-control-remote-error`, `service-control-client-transport-error`, `service-control-resync-required`). `service-error-kind` classifies conditions for UI/CLI adapters as `:not-found`, `:error`, or `:unexpected`.

## 5. Control error-code reference

All entries below are returned by `control-error-code-reference`; `—` in the reference exit column means `:cli-exit-code` is `NIL`.

### 5.1 Control family

| Code | Category | Description | Condition types | Retryable | Ref. exit |
| --- | --- | --- | --- | --- | --- |
| `:invalid-request` | `:client` | Malformed request envelope, method, params, or invalid arguments. | `INVALID-CONTROL-REQUEST`, `INVALID-CONTROL-MESSAGE` | no | 2 |
| `:unsupported-version` | `:protocol` | Request declares an unsupported control protocol version. | `UNSUPPORTED-CONTROL-VERSION` | no | 2 |
| `:unauthorized` | `:auth` | Local control auth token is missing or invalid. | `UNAUTHORIZED-CONTROL-REQUEST` | no | — |
| `:unknown-method` | `:protocol` | Requested control method is not supported by the host. | `UNKNOWN-CONTROL-METHOD` | no | 2 |
| `:invalid-cursor` | `:protocol` | Follow cursor is malformed or ahead of the event stream. | `INVALID-CONTROL-CURSOR` | no | — |
| `:resync-required` | `:protocol` | Follow cursor predates retained events; request a fresh snapshot. | `CONTROL-RESYNC-REQUIRED` | no | — |
| `:unknown-approval` | `:not-found` | Approval request id is unknown. | `UNKNOWN-APPROVAL-REQUEST` | no | 3 |
| `:approval-already-decided` | `:conflict` | Approval request has already been resolved. | `APPROVAL-ALREADY-DECIDED` | no | — |
| `:unknown-question` | `:not-found` | Question request id is unknown. | `UNKNOWN-QUESTION-REQUEST` | no | 3 |
| `:question-already-answered` | `:conflict` | Question request has already been answered. | `QUESTION-ALREADY-ANSWERED` | no | — |
| `:timeout` | `:timeout` | Host wait operation exceeded its timeout. | `CONTROL-WAIT-TIMEOUT` | yes | — |
| `:agent-busy` | `:conflict` | Target control agent already has an active run. | `CONTROL-AGENT-BUSY`, `AGENT-ALREADY-RUNNING` | yes | — |
| `:transport-unavailable` | `:transport` | Optional control transport could not be started. | `CONTROL-TRANSPORT-UNAVAILABLE` | no | — |
| `:transport-error` | `:transport` | Control client transport is closed or could not connect/read/write. | `CONTROL-CLIENT-TRANSPORT-ERROR` | no | — |
| `:invalid-response-id` | `:protocol` | Control client received a response whose id did not match the request. | `CONTROL-CLIENT-ERROR` | no | — |
| `:no-host` | `:not-found` | No default control host is installed. | `CONTROL-HOST-MISSING` | no | 3 |
| `:not-found` | `:not-found` | Requested session, agent, kernel, or store entry was not found. | `UNKNOWN-SESSION`, `UNKNOWN-CONTROL-ENTRY` | no | 3 |
| `:composition-incompatible` | `:conflict` | Session recorded plugin composition conflicts with the current host composition. | `SESSION-PLUGIN-COMPOSITION-INCOMPATIBLE` | no | — |
| `:failed` | `:runtime` | A harness domain error occurred while handling the request. | `HARNESS-ERROR` | no | — |
| `:internal-error` | `:runtime` | Unexpected internal error while handling the request. | `ERROR` | no | — |

### 5.2 Provider family

| Code / kind | RFC-0006 category | Description | Condition types | Retryable | Ref. exit |
| --- | --- | --- | --- | --- | --- |
| `:timeout` | `:provider-timeout` | Provider request timed out. | `PROVIDER-TIMEOUT-ERROR` | yes | — |
| `:rate-limit` | `:rate-limit` | Provider rate limit was exceeded; `retry-after` may be present. | `PROVIDER-RATE-LIMIT-ERROR` | yes | — |
| `:quota-exceeded` | `:quota-exceeded` | Provider quota or billing limit was exceeded; `retry-after` may be present. | `PROVIDER-QUOTA-EXCEEDED-ERROR` | yes | — |
| `:transient` | `:provider-unavailable` | Provider transient/availability failure. | `PROVIDER-TRANSIENT-ERROR` | yes | — |
| `:provider-unavailable` | `:provider-unavailable` | Provider or model endpoint is temporarily unavailable. | `PROVIDER-UNAVAILABLE-ERROR` | yes | — |
| `:server-error` | `:server-error` | Provider returned a server-side failure. | `PROVIDER-SERVER-ERROR` | yes | — |
| `:authentication` | `:authentication` | Provider credentials are missing or rejected. | `PROVIDER-AUTHENTICATION-ERROR`, `CREDENTIAL-NOT-FOUND` | no | — |
| `:authorization` | `:authorization` | Provider credentials lack permission for the request. | `PROVIDER-AUTHORIZATION-ERROR` | no | — |
| `:invalid-request` | `:invalid-request` | Provider rejected the request as invalid. | `PROVIDER-INVALID-REQUEST-ERROR` | no | — |
| `:unsupported-capability` | `:unsupported-capability` | Requested feature/capability is not supported or cannot be preserved. | `PROVIDER-UNSUPPORTED-CAPABILITY-ERROR`, `MODEL-CAPABILITY-ERROR` | no | — |
| `:no-eligible-target` | `:invalid-request` | No model route target satisfies feature requirements or is available. | `PROVIDER-INVALID-REQUEST-ERROR` | no | — |
| `:context-overflow` | `:context-length` | Provider reported request context overflow. | `PROVIDER-CONTEXT-OVERFLOW-ERROR` | no | — |
| `:transport` | `:transport` | Provider transport failed before a protocol response. | `PROVIDER-TRANSPORT-ERROR` | yes | — |
| `:content-filter` | `:content-filter` | Provider content filtering rejected or stopped generation. | `PROVIDER-CONTENT-FILTER-ERROR` | no | — |
| `:response` / `:parse-error` | `:parse-error` | Provider returned a malformed or unexpected response. | `PROVIDER-RESPONSE-ERROR`, `PROVIDER-PARSE-ERROR` | no | — |
| `:unexpected` / `:internal` | `:internal` | Provider adapter or gateway encountered an unexpected/internal failure. | `PROVIDER-UNEXPECTED-ERROR`, `PROVIDER-INTERNAL-ERROR` | no | — |
| `:cancelled` | `:cancelled` | Model request or stream was cancelled. | `MODEL-REQUEST-CANCELLED`, `LLM-STREAM-CANCELLED` | no | — |
| `:generic` | `:internal` | Generic provider error without a more specific kind. | `PROVIDER-ERROR` | no | — |

Additional provider-layer notes:

- `provider-error-kind` returns the condition kind (legacy kinds such as `:timeout`, `:rate-limit`, `:transient`, `:authentication`, `:invalid-request`, `:context-overflow`, `:response`, `:unexpected`, `:generic`, plus RFC-0006 kinds such as `:authorization`, `:quota-exceeded`, `:provider-unavailable`, `:server-error`, `:transport`, `:content-filter`, `:parse-error`, `:cancelled`, `:internal`). `provider-error-code` returns the explicit code when supplied (for example `:http-429`, `:no-eligible-target`, or an upstream provider code) and otherwise defaults to the kind.
- `model-error-category` maps every provider condition into the closed RFC-0006 category set in `+model-error-categories+` (`:authentication`, `:authorization`, `:invalid-request`, `:unsupported-capability`, `:rate-limit`, `:quota-exceeded`, `:context-length`, `:provider-unavailable`, `:provider-timeout`, `:transport`, `:server-error`, `:content-filter`, `:cancelled`, `:parse-error`, `:internal`).
- `model-capability-error`, `model-request-budget-error`, and routing failures signaled as `provider-invalid-request-error` belong to the `:invalid-request` family; `model-capability-error` maps to `:unsupported-capability` when raised by capability validation; the routing provider uses code `:no-eligible-target` when every route target is unavailable or lacks required features, while `model-router` signals `routing-error` (a `model-gateway-error`) with code `:no-eligible-candidate` when no candidate satisfies policy constraints.
- `provider-access-denied` subclasses `provider-authorization-error` (category `:authorization`), carries code `:access-denied` and the triggering `provider-access-denied-rule` (for example `:denied-providers`, `:allowed-models`, `:allowed-modalities`, `:allowed-classifications`, `:max-request-cost`, or `:external-network`); access-policy token budgets signal `model-request-budget-error` with `:budget-kind :access-policy-tokens`.
- `provider-circuit-open` subclasses `provider-unavailable-error` (category `:provider-unavailable`), uses code `:circuit-open`, is non-retryable, and indicates the provider/model circuit is open or disabled; half-open probes are bounded by the configured probe count and recovery threshold.
- Retry safety: timeout/transport failures are not retried unless the request context carries an idempotency key or the provider advertises `provider-supports-idempotency-p`; such failures without safe retry are marked with `request-context-uncertain-execution-p` and reason metadata. Parse/timeout/transport failures may mark execution status `:uncertain` until a confirmed success clears it.
- Sensitive data in retry diagnostics, access-policy errors, and metadata is redacted with `redact-sensitive-text`/`redact-sensitive-data`; provider credential resolution remains confined to `ailh-llm-providers`.
- `invalid-provider-config`, `invalid-model-route`, `model-gateway-error`, `model-gateway-missing`, `provider-registry-missing`, `provider-adapter-error`, and `unknown-provider` are module-level LLM errors rather than canonical provider failure kinds. `model-gateway-missing` signals that a context convenience call has no installed model gateway; default construction is only available through the explicit `install-default-model-gateway` helper. In the control protocol these errors surface as `:failed` (or another explicit code if wrapped); profile loading converts provider setup failures to `invalid-headless-profile` (CLI exit `4`).
- `model-effect-error` (subclass of `model-gateway-error`) covers Model Effect boundary failures with codes `:invalid-model-effect`, `:effect-pipeline-missing`, `:invalid-model-effect-result`, `:model-effect-failed`, and `:model-effect-denied`; Kernel Effect pipeline outcomes map to `effect-denied`/`effect-unauthorized`/`unknown-effect-handler`, `model-request-cancelled`, or `provider-timeout-error` as appropriate. Effect audit records capture effect type, status, handler id, and model/provider metadata.
- `security-manager-missing` is a module-level `ailh-security` error signaled when a security-sensitive pipeline, executor, execution service, or context lookup has no explicit security manager; it surfaces in the control protocol as `:failed`. Default managers are only constructed by explicit standalone helpers.
- Provider error kinds and RFC categories are used for routing fallback decisions (`routing-provider` `:fallback-on` defaults include timeout, rate-limit, transient, response, unexpected, authentication, authorization, quota-exceeded, provider-unavailable, provider-timeout, server-error, transport, content-filter, parse-error, internal, and unknown-provider) and for retry decisions (`call-with-retry`). Fallback rebuilds requests while preserving RFC request fields (message IR, tools, tool-choice, response-format, sampling, limits, modalities, metadata, extensions).

### 5.3 Execution and isolation conditions

`ailh-execution-core` exposes structured execution/isolation conditions rather
than new control-protocol codes; they surface through control as `:failed`
with a redacted condition report unless a caller wraps them.

| Condition | Meaning |
| --- | --- |
| `execution-security-denied` | RFC-0023 Security Manager/delegation/approval/policy denied the execution; carries `decision` and `reason`. |
| `execution-profile-denied` | Execution Profile does not allow the operation or requested profile id is unknown; carries `profile-id` and `operation`. |
| `execution-backend-unavailable` | No available backend, or the requested backend is missing/unavailable/closed; `:execution/submit` also signals this when no Effect handler is registered. |
| `unsupported-execution-operation` | Backend does not support the requested operation or lifecycle method. |
| `execution-isolation-unsupported` | Backend cannot satisfy the required isolation level (selection never downgrades). |
| `execution-isolation-unverified` | Subtype of `execution-isolation-unsupported`; an isolation provider failed to prepare/enforce/verify the session; carries `provider-id`. |
| `execution-quota-unsupported` | Backend does not natively enforce required resource limits when quota enforcement is required. |
| `execution-budget-exceeded` / `resource-limit-exceeded` | Usage ledger reservation or result usage exceeds configured backend/principal/agent limits. |
| `execution-cancelled` / `execution-timeout` / `execution-indeterminate` | Lifecycle outcomes propagated by cancellation tokens, deadlines, or unknown external outcomes; indeterminate is terminal and never auto-retried. |
| `invalid-execution-state-transition` | Illegal `execution-session` state-machine move; carries current/new state. |
| `unknown-execution` | Service status/cancel/terminate/collect/cleanup called for an unknown execution id. |

`ailh-tools` maps `execution-security-denied` from an execution boundary back
to `security-policy-denied` and maps service timeout/cancelled results back to
`tool-timeout-error`/`tool-execution-cancelled` so tool-facing contracts remain
stable.

## 6. Provider HTTP mapping and retry policy

`map-provider-status` maps provider HTTP status codes to canonical conditions:

| HTTP status | Provider kind | Condition class | RFC category | Retryable |
| --- | --- | --- | --- | --- |
| `408`, `504` | `:timeout` | `PROVIDER-TIMEOUT-ERROR` | `:provider-timeout` | yes |
| `429` | `:rate-limit` | `PROVIDER-RATE-LIMIT-ERROR` | `:rate-limit` | yes |
| `402` | `:quota-exceeded` | `PROVIDER-QUOTA-EXCEEDED-ERROR` | `:quota-exceeded` | yes |
| `502`, `503`, `529` | `:provider-unavailable` | `PROVIDER-UNAVAILABLE-ERROR` | `:provider-unavailable` | yes |
| Other `5xx` | `:server-error` | `PROVIDER-SERVER-ERROR` | `:server-error` | yes |
| `401` | `:authentication` | `PROVIDER-AUTHENTICATION-ERROR` | `:authentication` | no |
| `403` | `:authorization` | `PROVIDER-AUTHORIZATION-ERROR` | `:authorization` | no |
| `413` | `:context-overflow` | `PROVIDER-CONTEXT-OVERFLOW-ERROR` | `:context-length` | no |
| Other `4xx` | `:invalid-request` | `PROVIDER-INVALID-REQUEST-ERROR` | `:invalid-request` | no |
| Remaining statuses | `:generic` | `PROVIDER-ERROR` | `:internal` | no |

When no explicit `:code` is supplied, HTTP mapping uses `:http-<status>` (for example `:http-429`). OpenAI-compatible and DeepSeek adapters additionally inspect provider error payloads to classify rate-limit, authentication, transient, invalid-request, context-overflow, or response/parse errors, sanitize provider text before constructing conditions, and map provider finish reasons to the canonical RFC-0006 finish reasons while preserving the original provider reason in `:extensions` (`:provider-finish-reason`).

Retry behavior (`call-with-retry`):

- `retryable-error-p` is true for timeout, rate-limit, transient/availability, server, and transport failures (including `provider-timeout-error`, `provider-rate-limit-error`, `provider-quota-exceeded-error` via rate-limit inheritance, `provider-transient-error`, `provider-unavailable-error`, `provider-server-error`, and `provider-transport-error`).
- The default `retry-policy` has `:max-attempts 3`, `:base-delay 0.1` seconds, `:max-delay 5.0` seconds, `:multiplier 2.0`, `:jitter :none`, no `:retryable-errors` filter, and `:respect-retry-after t`; delay after failed attempt `n` is `min(max-delay, base-delay * multiplier^(n-1))`, optionally combined with `:full` or `:equal` jitter.
- For rate-limit errors, a non-negative `retry-after` extends the delay to `max(policy-delay, retry-after)` when `:respect-retry-after` is true.
- `:retryable-errors`, when supplied, restricts retry to matching RFC categories or provider error kinds.
- Non-provider errors thrown inside the operation are wrapped as `:unexpected` with code `:unexpected`; each attempt can be bounded by `call-with-timeout` (timeout maps to `:timeout` with code `:timeout`).
- Retries stop when the condition is not retryable under the policy, a supplied retry-safety predicate denies retry (gateway denies unsafe timeout/transport retries without idempotency), or the attempt budget is exhausted; the last condition is re-signaled.

## 7. JSON-RPC, ACP, and SDK mapping

`condition-to-json-rpc-error` in `src/protocols/json-rpc.lisp` maps protocol and control conditions to JSON-RPC 2.0 error objects:

| Source | JSON-RPC code | Message/data |
| --- | --- | --- |
| Existing `json-rpc-error` | Its own numeric code | Existing message and optional data are preserved. |
| `protocol-control-error` with `:invalid-request` | `-32602` (invalid params) | Control message; `data.control_code` is the lowercase control code string and `data.details` carries control details. |
| `protocol-control-error` with `:unknown-method` | `-32601` (method not found) | Same data shape. |
| `protocol-control-error` with `:not-found` | `-32004` (harness not-found) | Same data shape. |
| `protocol-control-error` with `:unauthorized` | `-32001` (auth required) | Same data shape. |
| `protocol-control-error` with any other control code | `-32000` (server error) | Same data shape. |
| Any other condition | `-32603` (internal error) | Fixed message `"Internal protocol error."`; data carries only `:condition-type`. |

Standard JSON-RPC parse/invalid-request errors use `-32700` and `-32600`. ACP run failures (`status :error`) emit JSON-RPC `-32000` with data containing the run status and stop reason; ACP/SDK request handling otherwise routes exceptions through `condition-to-json-rpc-error`.

## 8. Maintenance checklist

When adding or changing an error code, exit code, or provider failure kind:

1. Update the condition definition and `provider-error-kind`/`condition-to-control-error` mapping as appropriate.
2. Update `src/control/errors.lisp` (or the relevant protocol constant/mapping) and keep `:cli-exit-code` hints consistent with CLI behavior.
3. Add focused tests for classification, wire mapping, redaction, and exit-code behavior.
4. Update this document and any affected user/developer documentation.

Related references: [observability.md](./observability.md), [user-guide.md](./user-guide.md), and [architecture.md](./architecture.md).
