# Observability

This document describes runtime telemetry, event-derived spans/metrics,
OTLP/HTTP export, provenance/cost hooks, and future evaluation/quality seams.

The persistent session event log is the runtime source of observability data.
Observability must use the injected interfaces and must not introduce unbounded
global logs or leak secrets into logs. OTLP export, signals, and derived
trace/metric semantics must follow the documented restrictions.

## System ownership

Observability is split between generic telemetry infrastructure and the
standalone `ailh-observability` system (`src/observability/`):

- `ailh-telemetry` in `ailh-foundation` (`src/foundation/telemetry/`) owns
  generic `telemetry-context`, span/metric/log records, the bounded
  thread-safe collector, and the abstract exporter protocol:
  `initialize-telemetry-exporter`, `export-telemetry-spans`,
  `export-telemetry-metrics`, `export-telemetry-logs`,
  `telemetry-exporter-health`, and `dispose-telemetry-exporter`.
- `ailh-observability` depends only on `ailh-kernel`, `ailh-foundation`, and
  `ailh-session`. It owns the session-event to span/metric bridge
  (`telemetry.lisp`), OTLP/HTTP JSON exporters and payload builders (`otlp.lisp`,
  `telemetry-bridge.lisp`), provenance records/hooks (`provenance.lisp`), cost
  records/hooks/aggregation (`cost.lisp`), and validation/conditions
  (`conditions.lisp`, `support.lisp`).
- Capability domains (LLM, agent, tools, execution, integrations, orchestration,
  workflow, skills, session, and builtins) do not import `ailh-observability`
  or OTLP exporter implementations. Application services in `ailh-control`
  consume the public observability API for export commands and CLI/introspection
  surfaces; architecture tests guard this direction.

## Event bridge and OTLP export

- `session-telemetry-summary` derives event counts, turns, model/tool steps,
  tool calls/errors, and prompt/completion/total token totals from session
  events.
- `otlp-trace-payload` derives deterministic `resourceSpans` (turn spans with
  child model/tool step spans, deterministic trace/span ids, status, timing, and
  token attributes); `otlp-metrics-payload` derives cumulative
  `resourceMetrics` totals. Both consume the exporter `:timestamp-function`
  when supplied and otherwise fall back to sequence-derived timestamps.
- `otlp-exporter` validates absolute `http(s)` endpoints, header alists,
  service/scope/version metadata, timeouts, record batch limits, and an injected
  `http-transport`. `otlp-log-payload`/`otlp-export-events` batch bounded
  `resourceLogs` JSON records and require 2xx responses; transport/protocol
  failures map to `otlp-export-error`, invalid configuration to
  `invalid-otlp-config`.
- Logs are the default `export otlp` signal; `--signal logs|traces|metrics`
  selects the endpoint (`/v1/logs`, `/v1/traces`, `/v1/metrics`, derived from the
  configured endpoint when omitted). Export is synchronous, outbound, and never
  mutates the durable session log.
- `make-otlp-telemetry-exporter` wraps an `otlp-exporter` as a generic telemetry
  exporter, so a `telemetry-collector` flushes collected spans, metrics, and logs
  to the three OTLP endpoints over the shared HTTP transport.

## Provenance records and hooks

RFC-0017 provenance contracts live in `provenance.lisp`:

- `provenance-record` carries `id`, `run-id`, `source-type` (`:agent-definition`,
  `:model-definition`, `:prompt`, `:context-snapshot`, `:memory-item`,
  `:tool-definition`, `:tool-result`, `:execution-result`,
  `:external-document`, `:human-input`, `:evaluation-record`), `source-id`,
  optional `source-version`/`content-hash`, `parent-references`, `trust-level`,
  timestamp, and safe-data metadata.
- `make-provenance-record` validates identifiers, source types, parent
  references, trust level, timestamp, and metadata. `provenance-record-data`/
  `provenance-record-from-data` provide a portable plist roundtrip, and
  `provenance-record-attributes` emits deterministic telemetry attribute keys.
- `provenance-hook`/`apply-provenance-hook` plus
  `make-function-provenance-hook` are the extension protocol.
  `collect-provenance-records` takes an explicit `:hooks` list (no global
  mutable registry), invokes each hook with an event-info plist (`:event`,
  `:encoded`, `:event-type`, `:sequence`, `:turn`, `:step`, `:session-id`), and
  coerces NIL, a record, a plist, or a list of records in event/hook order.
  Invalid records or hook results signal `invalid-provenance-record` or
  `invalid-observability-hook`.

## Cost records, hooks, and aggregation

RFC-0017 cost/resource accounting lives in `cost.lisp`:

- `cost-record` carries `id`, `run-id`, optional `operation-id`, `cost-type`
  (`:model-input`, `:model-output`, `:model-cache`, `:tool`, `:external-api`,
  `:execution`, `:storage`, `:infrastructure`), provider, quantity, unit,
  optional monetary `amount`/`currency`, pricing version, calculation source
  (`:provider-reported`, `:pricing-table`, `:estimated`, `:allocated`),
  timestamp, and safe-data metadata. Estimates and provider-reported charges are
  explicitly separated.
- Validation, portable `cost-record-data`/`cost-record-from-data` roundtrip, and
  deterministic `cost-record-attributes` follow the provenance pattern.
- `cost-hook`/`apply-cost-hook`, `make-function-cost-hook`, and
  `collect-cost-records` use the same explicit injected hook protocol; invalid
  input signals `invalid-cost-record`/`invalid-observability-hook`.
- `aggregate-cost-records` returns deterministic `:record-count`,
  `:amount-by-currency` totals (records with `NIL` amount still count but do not
  contribute; missing currency groups under `""`), and `:count-by-type`, sorted
  by currency/type symbol name, optionally filtered by `:run-id`.
- Model lifecycle events (`:model/request-completed`, `:model/request-failed`,
  `:model/stream-completed`, `:model/stream-cancelled`) are converted into
  `:model-input`/`:model-output` cost records by `model-event-cost-records`;
  `aggregate-model-event-usage-cost` returns deterministic cumulative token
  usage, usage-source counts, latency totals, per-request summaries, and cost
  amount/type aggregation filtered optionally by `:run-id`.

## Future evaluation and quality extension seams

Evaluation and quality are documented seams, not implemented engines:

- Future `future-evaluation` modules attach through explicit
  `provenance-hook`/`cost-hook` injection, session-event consumers, or telemetry
  collector listeners. They may produce provenance records with
  `:source-type :evaluation-record` and own evaluator definitions, datasets,
  scoring, and evaluation reports.
- Future `future-quality` modules derive quality signals/reports from versioned
  session, provenance, cost, and telemetry records and publish results through
  injected exporter or persistence boundaries; they never mutate session
  history.
- `ailh-observability` does not evaluate model output, invoke an evaluator, or
  depend on a model-provider package. Evaluation/quality modules stay outside
  execution adapters and capability internals; any score/quality schema change
  requires versioned serialization or migrations.

## Contract tests

The offline `:ailh-application-control-observability-contract` suite
(`t/conformance/application-control-observability-contract-tests.lisp`)
verifies span/event correlation with a fake provider and an in-memory
telemetry collector:

- a `telemetry-context` trace id, span id, correlation id, and session id
  propagate through agent/model/tool spans and correlated session events;
  span parent links form a tree around `agent.run`, and event encode/decode
  round-trips preserve trace/span/correlation fields;
- session event span ids correlate with collected span ids and turn
  start/end sequences;
- OTLP trace payloads derived from the session log share a deterministic trace
  id, parent step spans to their matching turn span, and expose matching event
  start/end sequence attributes and status codes, while
  `session-telemetry-summary` totals match the session events.

## Reliability, security, and limitations

- Record metadata is validated as bounded safe data (symbols, strings,
  characters, reals, proper lists, and plists only; no arbitrary objects,
  functions, or cyclic/unbounded structures). Inputs and outputs are copied to
  avoid accidental mutation; secrets must not be placed in metadata, logs, or
  attributes.
- Observability errors derive from `observability-error` with
  `observability-error-reason`: `invalid-otlp-config`, `otlp-export-error`,
  `invalid-provenance-record`, `invalid-cost-record`, and
  `invalid-observability-hook`.
- The collector is an in-process bounded recorder with synchronous flush; there
  is no background export daemon, retry queue, or persistent trace store. OTLP
  supports JSON over HTTP through an injected transport or curl fallback, not
  protobuf/gRPC or distributed context propagation. There is no evaluator
  engine, quality scoring, dataset store, or quality dashboard.
