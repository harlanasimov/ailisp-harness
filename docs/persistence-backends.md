# Optional relational persistence backends (SQLite / PostgreSQL)

This document records the implementation plan for optional relational storage
backends behind the M33 persistence protocols. The local Common Lisp runtime
does **not** require SQLite, PostgreSQL, or any database driver: the default
implementations are in-memory stores plus portable S-expression file stores for
state repositories, checkpoints, definition snapshots, and the session event
adapter. Relational backends are an opt-in deployment choice for multi-process
or higher-durability installations.

## Goals

- Preserve the generic persistence protocols introduced in M33
  (`repository-*`, `persist-state`, `call-with-transaction`, `append-event`,
  `query-events`, `replay-events`, `verify-event-chain`,
  `create/load/latest/validate/restore/invalidate-checkpoint`,
  definition-snapshot operations, outbox/inbox, idempotency, reconciliation,
  runtime leases, and recovery scanning).
- Keep SBCL as the primary runtime without adding a mandatory C FFI or native
  library dependency to `lisp-harness-persistence` or `lisp-harness`.
- Keep existing session file/memory formats and replay behavior intact. The
  relational event store is an **alternative** `<event-store>`, not a
  replacement for `<session-event-store>`.
- Make durability, concurrency, and transaction boundaries explicit and
  testable through the same contract tests as the memory/file implementations.

## Non-goals

- No schema auto-migration service, distributed transaction coordinator, or
  multi-region replication.
- No mandatory live database in the default test suite or `scripts/check.sh`.
- No change to the security model: database credentials are supplied by the
  deployment environment and are never stored in profiles or source.

## Dependency strategy

1. **Phase 1 (no new Lisp dependency): external adapter process.**
   Implement a small isolated driver process (for example a SQLite CLI/JSON
   bridge or a PostgreSQL wire client) accessed through the existing transport
   process primitives. The Lisp side keeps a database-agnostic adapter and
   speaks a bounded request/response protocol. This is the recommended first
   step for SQLite because it reuses existing process/timeout/transport
   security boundaries and avoids FFI in the agent runtime.
2. **Phase 2 (opt-in system): dedicated ASDF system.**
   Add `lisp-harness-persistence-sql` (or separate `-sqlite` / `-postgresql`
   systems) only if the external-process adapter cannot meet latency or
   transaction requirements. Any FFI/driver dependency must be isolated in an
   optional system that is not a dependency of `lisp-harness`,
   `lisp-harness-persistence`, or the default test suite. Justify the
   dependency in an ADR before adding it.

## Schema plan

A single SQL schema works for both SQLite and PostgreSQL with minimal type
mapping (`TEXT`, `INTEGER`/`BIGINT`, `REAL`/`DOUBLE PRECISION`, `BOOLEAN`,
`TIMESTAMPTZ`).

### `state_entities`

- `repository_key TEXT NOT NULL`
- `entity_id TEXT NOT NULL`
- `kind TEXT`
- `version BIGINT NOT NULL`
- `created_at DOUBLE PRECISION NOT NULL`
- `updated_at DOUBLE PRECISION NOT NULL`
- `metadata_json TEXT NOT NULL`
- `payload_json TEXT NOT NULL`
- `PRIMARY KEY (repository_key, entity_id)`
- Unique/guard updates with `WHERE repository_key = ? AND entity_id = ? AND version = ?`.

### `persistent_events`

- `event_id TEXT PRIMARY KEY`
- `aggregate_type TEXT NOT NULL`
- `aggregate_id TEXT NOT NULL`
- `sequence BIGINT NOT NULL`
- `event_type TEXT NOT NULL`
- `schema_version INTEGER NOT NULL`
- `payload_json TEXT NOT NULL`
- `idempotency_key TEXT`
- `metadata_json TEXT NOT NULL`
- `created_at DOUBLE PRECISION NOT NULL`
- `causation_id TEXT`, `correlation_id TEXT`
- `UNIQUE (aggregate_type, aggregate_id, sequence)`
- `UNIQUE (aggregate_type, aggregate_id, idempotency_key)` (partial/allow NULL)
- `UNIQUE (event_id)` for idempotent replay.

### `agent_checkpoints`

- `checkpoint_id TEXT PRIMARY KEY`
- `run_id TEXT NOT NULL`, `sequence_no BIGINT NOT NULL`
- `event_position BIGINT NOT NULL`, `aggregate_version BIGINT NOT NULL`
- `definition_snapshot_id TEXT`, `runtime_version TEXT NOT NULL`
- `schema_version INTEGER NOT NULL`, `payload_reference TEXT`
- `payload_hash TEXT NOT NULL`, `payload_json TEXT NOT NULL`
- `status TEXT NOT NULL`, `reason TEXT`, `invalidated_reason TEXT`
- `created_at DOUBLE PRECISION NOT NULL`
- `UNIQUE (run_id, sequence_no)`.

### `definition_snapshots`

- `snapshot_id TEXT PRIMARY KEY`
- `definition_id TEXT NOT NULL`, `definition_version TEXT NOT NULL`
- `content_hash TEXT NOT NULL`, `schema_version INTEGER NOT NULL`
- `source_reference TEXT`, `normalized_content_json TEXT NOT NULL`
- `dependencies_json TEXT NOT NULL`, `created_at DOUBLE PRECISION NOT NULL`
- `UNIQUE (definition_id, definition_version)`
- Immutability is enforced by comparing `content_hash` on duplicate
  definition/version inserts and returning the existing snapshot or raising
  `definition-snapshot-conflict`.

### `outbox_records`

- `record_id TEXT PRIMARY KEY`
- `event_id TEXT NOT NULL`, `destination TEXT NOT NULL`
- `status TEXT NOT NULL`, `attempts INTEGER NOT NULL`
- `next_attempt_at DOUBLE PRECISION`, `locked_by TEXT`, `locked_until DOUBLE PRECISION`
- `created_at DOUBLE PRECISION NOT NULL`, `published_at DOUBLE PRECISION`
- `last_error TEXT`
- `UNIQUE (event_id, destination)`
- Index on `(status, next_attempt_at)` for pending claims.

### `inbox_records`

- `consumer TEXT NOT NULL`, `event_id TEXT NOT NULL`
- `status TEXT NOT NULL`, `received_at DOUBLE PRECISION NOT NULL`
- `processed_at DOUBLE PRECISION`, `error TEXT`
- `PRIMARY KEY (consumer, event_id)`.

### `idempotency_records`

- `scope TEXT NOT NULL`, `idempotency_key TEXT NOT NULL`
- `request_hash TEXT NOT NULL`, `status TEXT NOT NULL`
- `result_json TEXT`, `result_ref TEXT`
- `created_at DOUBLE PRECISION NOT NULL`, `expires_at DOUBLE PRECISION`
- `PRIMARY KEY (scope, idempotency_key)`
- `result_json` may be stored as text for portability; large results should use
  `result_ref` to an external artifact store.

### `runtime_leases`

- `runtime_id TEXT PRIMARY KEY`
- `owner TEXT NOT NULL`, `epoch BIGINT NOT NULL`
- `status TEXT NOT NULL`
- `acquired_at DOUBLE PRECISION NOT NULL`
- `heartbeat_at DOUBLE PRECISION NOT NULL`
- `expires_at DOUBLE PRECISION NOT NULL`
- Acquire/renew/release transactions use `SELECT ... FOR UPDATE` on PostgreSQL
  or `BEGIN IMMEDIATE` on SQLite to serialize epoch changes and expire stale
  leases.

### `side_effect_records`

- `id TEXT PRIMARY KEY`
- `idempotency_key TEXT UNIQUE`
- `tool_call_id TEXT`, `session_id TEXT`
- `status TEXT NOT NULL`, `evidence_json TEXT`, `result_json TEXT`
- `created_at DOUBLE PRECISION NOT NULL`, `updated_at DOUBLE PRECISION NOT NULL`
- Index on `(session_id, status)` for unresolved-side-effect scans.

## Transaction and concurrency mapping

- State transitions (`commit-state-transition`) run inside one SQL transaction:
  optimistic state upsert, event append with sequence check, and outbox insert.
  On event sequence or version conflict, the transaction rolls back; no manual
  `%repository-restore` compensation is needed.
- Event append allocates the next sequence under the same transaction and
  verifies `expected-sequence`/supplied sequence; unique constraints provide a
  second line of defense for concurrent writers.
- Lease acquisition expires stale leases and increments `epoch` atomically;
  renew/release verify `(runtime_id, epoch)` in the `WHERE` clause to preserve
  fencing semantics.
- Outbox claims lock rows with `FOR UPDATE SKIP LOCKED` on PostgreSQL or a
  short immediate transaction on SQLite; inbox processing relies on the primary
  key for duplicate delivery suppression.

## Integration plan

1. Add contract tests parameterized over `<state-repository>`, `<event-store>`,
   `<checkpoint-store>`, and `<definition-snapshot-store>` implementations so
   memory/file/SQL backends share the same behavioral assertions. Keep those
   tests opt-in when no database is configured.
2. Implement an external-process SQL adapter first (SQLite local file and
   PostgreSQL via a small JSON request/response bridge), mapping SQL errors to
   existing persistence conditions (`aggregate-version-mismatch`,
   `event-sequence-conflict`, `runtime-lease-conflict`, `runtime-lease-lost`,
   `outbox-error`, `inbox-error`, `idempotency-conflict`).
3. Keep `<session-event-store>` as the default event store for session-log
   compatibility. A relational `<event-store>` is selected explicitly at
   runtime/service construction.
4. Provide configuration keys only through the declarative config schema
   (`:persistence :backend :sqlite|:postgresql`, connection reference, secret
   reference), never hardcoded credentials. Unsupported/missing backends must
   fail closed with a clear configuration error.
5. Add health/diagnostics reporting (backend ping, schema version, migration
   status) and graceful close; no database connection should be opened merely
   by loading `lisp-harness-persistence`.

## Delivery steps

- **P0:** standardized contract test suite for current memory/file stores.
- **P1:** shared SQL adapter protocol + SQLite external-process backend.
- **P2:** PostgreSQL adapter with row-level locking and advisory migration
  checks; optional ASDF system only if justified.
- **P3:** operational documentation, backup/restore notes, and
  performance/failure-mode tests.

The default build and CI remain database-free; relational backends are complete
only when the same persistence and recovery contract tests pass against them.
