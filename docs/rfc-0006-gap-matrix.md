# RFC-0006 Model Gateway Contract Gap Matrix

This document records the alignment between `ailh-llm` /
`ailh-llm-providers` and
[RFC-0006 Model Gateway and Provider Protocol](./rfcs/RFC-0006-gateway-provider.md).
It is maintained as the implementation ledger for M37A; the focused contract
suite is `t/llm/rfc0006-contract-tests.lisp` (`:ailh-llm-contract`).

Status legend:

- **Aligned** — provider-neutral contract and validation implemented in the
  core layer with focused contract tests.
- **Existing + aligned naming** — the repository already had an equivalent
  contract under a local name; RFC-0006 accessors/aliases and validation were
  added without leaking provider details into `ailh-llm`.
- **Partial** — the core contract exists, but a sub-feature remains tracked in
  [Roadmap](roadmap.md).
- **Deferred** — not part of the current gateway-contract alignment; tracked in
  the M37A follow-up bullets and the roadmap.

## 1. Core boundary and principles (RFC-0006 §4–§5)

| RFC requirement | Current implementation | Status / remaining work |
| --- | --- | --- |
| Provider-neutral core package and isolated provider adapters | `ailh-llm` owns message/request/response/stream/error/capability contracts; `ailh-llm-providers` owns DeepSeek/OpenAI-compatible payloads, credentials, HTTP/SSE, and provider plugins. Architecture and all-plugin boundary tests enforce the dependency direction. | Aligned |
| No vendor payloads, credentials, or protocol details in core | Core models expose `metadata`/`extensions`; provider adapters preserve raw finish reasons and payload extensions only through opaque metadata. Credential resolution remains in `ailh-llm-providers`. | Aligned |
| Loss-aware normalization | Request/response/stream metadata and extensions are copied and preserved; routing/fallback preserves request format, sampling, limits, modalities, metadata, and extensions; adapter finish-reason normalization preserves the raw provider reason in response extensions. | Aligned |
| Explicit capabilities | Capability catalogs, feature predicates, modality support values, `model-error-category`, and `validate-model-request` live in `ailh-llm`; adapters only report capabilities. | Aligned |

## 2. Message IR and content blocks (RFC-0006 §6–§7)

| RFC requirement | Current implementation | Status / remaining work |
| --- | --- | --- |
| Stable message id, role validation, name, metadata, extensions | `message` exposes `id`, `role`, `name`, `metadata`, `extensions`; constructors accept all fields; metadata/extensions copied and validated; roles are `:system :developer :user :assistant :tool`. | Aligned |
| Content parts with metadata/extensions | All `content-block` subclasses carry validated `metadata` and `extensions`; `copy-content-block` preserves both. Local term `content-block` is the canonical repository name for RFC `content-part`. | Existing + aligned naming |
| Required content types | Text, reasoning, image, audio, video, document, JSON, refusal, untrusted-text, tool-call, tool-result blocks are implemented with constructors and role validation. | Existing + aligned naming |
| Tool definition, tool call, tool result, tool choice | `ailh-ir` owns tool definitions/calls; `ailh-llm` owns tool-call/tool-result blocks and request tool fields; tool choice accepts `:auto`, `:none`, `:required`, `(:tool name)` and is validated. | Existing + aligned naming |
| Message content as block sequence | `message-content` remains the text convenience view; `message-content-blocks` returns the canonical content-block sequence used by providers/streams. | Existing + aligned naming |

## 3. Model request, response, and usage (RFC-0006 §8)

| RFC requirement | Current implementation | Status / remaining work |
| --- | --- | --- |
| Model request fields and accessors | `model-request` (subclass of `completion-request`) supports `request-id`, model, messages, tools, tool-choice, response-format, sampling, limits, modalities, metadata, extensions, plus legacy temperature/max-tokens convenience fields; `request-*` and `model-request-*` accessors are exported. | Aligned |
| Sampling parameters and limits validation | Sampling/limits are provider-neutral plists with closed key sets and value/range validation; `make-model-request` rejects unknown keys and invalid values; request limits distinguish input and output token limits. A dedicated `defstruct` surface from the RFC sketch is represented by validated plists rather than structs. | Aligned (plist representation) |
| Response format distinction | `:text`, `:json`, and `(:json-schema schema)` are distinct and validated; non-text formats require structured-output capability during gateway validation. | Aligned |
| Model response fields and accessors | `model-response` (subclass of `completion-response`) supports response id, model, provider/provider-id, message, canonical finish reason, usage, latency, metadata, and extensions; `response-*` and `model-response-*` accessors are exported; `:id`, `:provider`, `:raw-metadata` aliases are accepted by constructors/slots. | Aligned |
| Canonical finish reasons + provider reason preservation | `+model-finish-reasons+` is `(:stop :length :tool-calls :content-filter :refusal :cancelled :error :unknown)`; validation rejects legacy values such as `:max-tokens`/`:aborted`; DeepSeek and OpenAI-compatible adapters normalize provider reasons and preserve the original in `extensions` (`:provider-finish-reason`). | Aligned |
| Usage fields and estimated flag | `token-usage` provides input/output aliases plus cached-input, reasoning, audio-input/output, image-input, and `estimated-p`; missing values stay NIL; total is derived when omitted. | Aligned |

## 4. Streaming event protocol and interface (RFC-0006 §9)

| RFC requirement | Current implementation | Status / remaining work |
| --- | --- | --- |
| Event envelope (`request-id`, `sequence`, `timestamp`, `metadata`) | All `stream-event` instances validate and expose the envelope; `llm-stream-next :around` stamps a monotonic zero-based `sequence`, propagates stream `request-id`, and fills a timestamp when absent. `event-*` RFC accessors are exported. | Aligned |
| Canonical event types and classes | Stream-start, message-start, content-start/end, text-delta, reasoning-delta, tool-call-start/delta/complete, audio-delta, audio-transcript-delta, video-frame, message-end, usage-update, and terminal stream-end/error/cancelled events are defined with constructors and `stream-event-kind` values; legacy block constructors return canonical content-start/content-end; `text-delta-event`, `tool-call-delta-event`, and `usage-update-event` superclasses preserve existing subtype compatibility. | Aligned |
| Terminal event semantics | `make-stream-finish` returns `stream-end`, `stream-error-event`, or `stream-cancelled` by finish reason; `stream-error` requires an error condition; error conditions are only valid for error terminals. | Aligned |
| Stream interface | `model-stream` is the RFC base class; `llm-stream` is a compatible subclass; `stream-next` returns `(values event present-p)`; `cancel-stream`/`close-stream` delegate to existing cancellable/close operations. | Aligned |
| Provider stream invariants | Fake and SSE provider streams emit `stream-start` before content events and exactly one terminal event; the block assembler ignores informational events and continues to assemble content/tool blocks; cancellation and cleanup paths remain covered by existing tests. | Aligned |
| Backpressure / bounded buffering | Existing stream implementations are incremental and cancellation-aware. | Partial (provider-specific buffering limits remain adapter hardening) |

## 5. Multimodal and capability negotiation (RFC-0006 §10, §12)

| RFC requirement | Current implementation | Status / remaining work |
| --- | --- | --- |
| Modality enumeration and request output/input separation | `+model-modalities+` defines `:text :image :audio :video :document :spatial :structured-json`; request `modalities` describes output; input modalities derive from message blocks. | Aligned |
| Native/transformed/unsupported/unknown support reporting | `model-capabilities` (subclass-compatible with `model-capability`) reports input/output modalities and per-modality support maps with `:native/:transformed/:unsupported/:unknown`; explicit support maps are merged with derived defaults. | Aligned |
| Capability validation before serialization | Gateway and `validate-model-request` validate tool support, tool-choice, structured output, context window, max input/output token limits, input/output modality support, and sampling parameter compatibility. | Aligned |
| Explicit unknown capability values | Modality support maps allow `:unknown`; boolean capability flags remain explicit T/NIL with defaults (NIL means unsupported, not silently unknown). | Partial (flags do not carry a tri-state value) |
| Model specification registry | Provider/model resolution uses provider registry and capability catalogs (`gateway-resolve-model`, `provider-model-capabilities`). A standalone `model-spec` record is not introduced. | Deferred |
| Explicit conversion recording and media fetch limits | Multimodal blocks validate shape/size constraints and external URLs stay untrusted; recording `:transformed` conversions into request/response metadata and per-modality fetch/size policy enforcement are not yet centralized in the gateway. | Deferred |

## 6. Provider adapter protocol (RFC-0006 §11, §16–§17)

| RFC requirement | Current implementation | Status / remaining work |
| --- | --- | --- |
| Adapter base, registry, capability/health introspection | `llm-provider` base class, provider registry, `provider-model-capabilities`, and added `provider-capabilities`/`provider-health` generics; concrete adapters remain in `ailh-llm-providers`. | Aligned |
| Provider completion/stream invocation context | Gateway request context carries request id, correlation/trace/span, deadline, cancellation, idempotency key, execution status/uncertainty, agent/run/task/runtime/session ids, attempts, provider/model, usage/cost, and middleware policy; request metadata/extensions hints are propagated and explicit contexts retain precedence. `provider-complete`/`provider-stream` keep `(provider request)` signatures; gateway/request-context supplies context and policy. | Partial (per-call provider `:context`/`:policy` keyword arguments are not added to the provider generics) |
| SSE/HTTP transport, cancellation, error redaction | SSE parser, HTTP transport, cancellation, sanitized errors, and bounded cleanup live in `ailh-llm-providers`; transport failures map to `provider-transport-error`/category `:transport`. | Aligned |
| Provider access policy and security classification enforcement | `provider-access-policy` validates allowed/denied providers/models/modalities/classifications, request cost, token budget, and external-network restrictions; enforced by `access-policy-middleware` for direct providers and by gateway target checks for routing targets. Access decisions are recorded on request context and denials signal `provider-access-denied` with the triggering rule. | Aligned |
| Credential isolation | Credential resolution, environment/named references, and redaction are exclusively in `ailh-llm-providers`; core never stores or logs secrets. | Aligned |

## 7. Gateway, routing, retry, and resilience (RFC-0006 §13–§15)

| RFC requirement | Current implementation | Status / remaining work |
| --- | --- | --- |
| Gateway class, request context, middleware, accounting | `model-gateway`, `model-request-context`, deterministic middleware pipeline (`request-validation`, `access-policy`, `token-estimate`, `budget`, `telemetry` by priority), telemetry spans/metrics, pricing, token usage (including cached/reasoning fields), and provider-vs-estimated cost accounting are implemented; request context propagates request/correlation/trace/span, deadline, cancellation, idempotency, execution status, and agent/run/task/runtime/session identity; RFC wrapper names `model-gateway-complete`, `model-gateway-stream`, `model-gateway-resolve-model`, `model-gateway-health`, `model-gateway-close` are exported. | Aligned |
| Error categories and condition hierarchy | `+model-error-categories+` and `model-error-category` normalize provider conditions into the closed RFC category set; new typed conditions cover authorization, quota, transport, internal, content-filter, unsupported-capability, parse, unavailable, and server failures; old provider classes remain for compatibility and map to canonical categories. | Aligned |
| HTTP status/error mapping | `map-provider-status` maps 401 authentication, 403 authorization, 402 quota, 408/504 timeout, 429 rate-limit, 502/503/529 provider-unavailable, other 5xx server-error, 413 context-length, other 4xx invalid-request, and remaining codes to generic provider errors. | Aligned |
| Bounded retry policy | `retry-policy` supports max-attempts, base/max delay, multiplier, jitter strategies (`:none/:full/:equal`), retryable-error filters, and retry-after support (`respect-retry-after`); `call-with-retry` honors retry-after and an optional retry-safety predicate. Gateway retries timeout/transport failures only when an idempotency key is present or `provider-supports-idempotency-p` is true; otherwise the failure is marked uncertain and re-signaled. | Aligned |
| Bounded fallback and request preservation | `routing-provider` tries ordered targets with bounded fallback; fallback kinds include RFC categories; fallback rebuilds model requests while preserving request id, message IR, tools, tool choice, response format, sampling, limits, modalities, metadata, and extensions. Required capabilities (request-derived or target `requires`) are validated on each target so fallback never silently downgrades capability. | Aligned |
| Model router strategies and aliases | `model-router` implements `routing-policy` (`:explicit :priority :capability :cost :latency :round-robin`), constraints (features, modalities, tools, structured output, context/output bounds, cost/latency limits, allowed/denied providers/models, classification/residency), preferences, health filtering, aliases, deterministic tie-breaking, and `routing-result` with alternatives/reason; gateway target resolution integrates router decisions and model aliases. | Aligned |
| Health states and circuit breaker | `provider-health-registry`/`circuit-breaker` implement `:healthy/:degraded/:open/:half-open/:disabled` states with configurable failure threshold/observation window/open duration/half-open probes/recovery threshold and injectable clock; gateway checks health before dispatch, records success/failure, signals `provider-circuit-open` with code `:circuit-open`, and supports half-open recovery; router filters open/disabled candidates. | Aligned |
| Idempotency/uncertain execution metadata | Request context records `idempotency-key`, `execution-status` (`:pending/:dispatched/:completed/:streaming/:failed/:cancelled/:uncertain`), and uncertain-execution flags/reason; timeout/transport/parse-error failures may mark uncertain execution; `provider-supports-idempotency-p` advertises provider support; idempotency-key retries clear uncertainty only after confirmed success. | Aligned |

## 8. Observability, cost, configuration, and tests (RFC-0006 §18, §19, §23–§24)

| RFC requirement | Current implementation | Status / remaining work |
| --- | --- | --- |
| Telemetry, metrics, request traces, cost model | Gateway spans/metrics, stream metrics, usage-source accounting, pricing lookup, and cost computation exist; token usage preserves cached/reasoning/audio/image fields and marks estimated usage, cost records include prompt/completion/cached tokens and estimated flag, and retry diagnostics/access-policy error paths redact sensitive values (`redact-sensitive-text`/`redact-sensitive-data`). | Aligned |
| Model Effect boundary | `ailh-llm` defines `:model/complete` and `:model/stream-open` Effect classes/handlers owned by `:core/model-gateway`; plugin activation registers handlers on the Kernel Effect pipeline and stop/unload unregisters them. Handlers resolve the gateway per executing context, enforce Effect policy/authorization/cancellation/deadline and Effect budget, enforce provider access policy, propagate request context/deadline/cancellation into gateway calls, map outcomes to structured conditions, and record Effect audit metadata. Agent Runtime and MCP sampling submit model Effects instead of calling the gateway directly. Tests cover handler lifecycle, fail-closed policy/authorization, timeout/cancellation aborts, and no-bypass guards. | Aligned |
| Model lifecycle event/usage persistence | Gateway emits ordered `:model/request-started`/`:model/request-completed`/`:model/request-failed` and `:model/stream-started`/`:model/stream-completed`/`:model/stream-cancelled` events through the Kernel Event System with correlation/audit metadata, provider/model/finish-reason, latency, stream metrics, usage, cost, and redacted error/metadata. Event descriptors declare a dedicated payload schema. Observability converts terminal model events into `cost-record`s and aggregates usage/cost (`model-event-cost-records`, `aggregate-model-event-usage-cost`). Agent Runtime registers model event persistence codecs and `record-model-event`/`replay-model-events`/`install-model-event-persistence` helpers; the `:core/run-manager` plugin persists model events into `:persistence-service` event stores and enqueues them on the `:model-events` outbox destination. | Aligned |
| Configuration schema and validation | Provider/model-capability/model-route config domains are registered and validated; capability schema now includes structured output, input/output modalities, modality support maps, and sampling parameters; credentials remain references. | Aligned |
| Offline deterministic contract tests | `t/llm/rfc0006-contract-tests.lisp` (`:ailh-llm-contract`) covers message IR, content block metadata, model request/response/usage, stream events/envelope/interface, typed errors/categories/status mapping, retry policy, capability negotiation validation, gateway capability rejection, provider introspection, and routing fallback preservation. `t/llm/gateway-policy-resilience-tests.lisp` (`:ailh-llm-resilience`) covers request-context propagation, deterministic middleware order, router strategies/aliases/constraints, circuit breaker/half-open recovery, fallback without capability downgrade, timeout/cancellation/budget, idempotency/uncertain execution, access policy, redaction, and cost/accounting using fake providers only. `t/llm/model-effect-tests.lisp` (`:ailh-llm-effect`) covers Model Effect handler registration/unregistration/cleanup, policy/authorization fail-closed behavior, budget, deadline, cancellation, audit, and streaming; `t/llm/model-event-tests.lisp` (`:ailh-llm-events`) covers event order, usage/cost payloads, redaction, aggregation, and descriptors; `t/agent/model-effect-boundary-tests.lisp` (`:ailh-agent-effect`) covers Agent Loop Effect routing, policy/authorization denial, timeout/cancellation aborts, and static no-bypass guards; `t/agent/model-event-persistence-tests.lisp` (`:ailh-agent-model-event-persistence`) covers persistence codecs, redaction, event-store replay, idempotency, and outbox enqueue; `t/observability/model-cost-tests.lisp` covers terminal-event cost records and usage/cost aggregation. Existing provider/recorded/fake tests cover adapters and replay. | Aligned |
| RFC acceptance criteria | Message/request/response/stream/error/capability, request context/middleware/router/circuit-breaker/access-policy, Model Effect boundary, model lifecycle event/usage/cost persistence, redaction, and accounting tests pass offline without real network; provider adapters remain isolated. Multimodal conversion metadata/media-fetch limits remain M37A follow-ups. | Partial |

## 9. Verification

Run the focused contract suite and LLM suites:

```sh
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "ailh.asd"))' \
  --eval '(asdf:load-asd (truename "ailh-tests.asd"))' \
  --eval '(asdf:load-system "ailh-tests")' \
  --eval '(let ((r (fiveam:run :ailh-llm-contract))) (fiveam:explain! r))'
```

The full quality gate is `./scripts/check.sh`; the focused gateway tests are
`t/llm/rfc0006-contract-tests.lisp`,
`t/llm/gateway-policy-resilience-tests.lisp`,
`t/llm/model-effect-tests.lisp`, `t/llm/llm-model-tests.lisp`,
`t/llm/llm-stream-tests.lisp`, `t/llm/llm-retry-tests.lisp`,
`t/llm/providers-tests.lisp`, `t/llm/m25-ecosystem-tests.lisp`,
`t/llm/model-event-tests.lisp`, `t/agent/model-effect-boundary-tests.lisp`,
`t/agent/model-event-persistence-tests.lisp`, and
`t/observability/model-cost-tests.lisp`.

## 10. Remaining M37A work from this matrix

1. Multimodal conversion metadata recording, per-modality media-fetch/size
   limits, standalone `model-spec` registry, and tri-state capability flags.
2. Provider adapter contract expansion (recorded/live-gated provider plugin
   validation and optional additional providers).
