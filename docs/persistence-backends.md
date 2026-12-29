# Relational Persistence Providers (PostgreSQL and SQLite)

This document summarizes the replaceable relational persistence provider
plugins and their shared SQL substrate.

PostgreSQL is the initial default backend provider for the persistence service
(`:provider/persistence-postgres`), and SQLite is an optional relational
adapter (`:provider/persistence-sqlite`). Both are replaceable provider
plugins and neither is a Kernel dependency.
Backend selection is a profile/plugin-composition choice: replace
`:provider/persistence-memory` with a provider row containing explicit
connection configuration. Domain and capability modules depend only on
persistence protocols and never connect to PostgreSQL/SQLite directly or import
database drivers. The in-memory Event Bus is not a durable event source;
durable events are stored and delivered through event-store/outbox plugin
services.

The default runtime does not require a relational database; the existing
memory/file backends and S-expression persistence remain compatible and remain
the default profile providers. Relational backends are optional deployment
choices and pass the same persistence contract, migration, concurrency, and
recovery tests.

## Module and plugin layout

| Module | Role |
| --- | --- |
| `ailh-persistence-sql` | Shared SQL persistence substrate: `sql-backend` driver protocol, recursive lock/transactions, schema bootstrap and migration registry, and SQL implementations of state repositories, event store, checkpoint payload/metadata store, definition snapshots, outbox/inbox, idempotency, runtime leases, and reconciliation side-effect storage. Imports only `ailh-persistence`/`ailh-platform`; capabilities never import a database driver. |
| `ailh-persistence-postgres` | Initial relational provider plugin (`:provider/persistence-postgres`) over native libpq FFI; lazy connection, safe conninfo construction, `:password-env` credential reference, schema bootstrap, and `make-sql-persistence-service`. |
| `ailh-persistence-sqlite` | Optional SQLite adapter plugin (`:provider/persistence-sqlite`) over native libsqlite3 FFI; absolute file paths or `:memory:`, busy timeout, schema bootstrap, and `make-sql-persistence-service`. |

Provider configuration:

- PostgreSQL (`:provider/persistence-postgres`): `:host` (default
  `"127.0.0.1"`), `:port` (default `5432`), `:database-name` (required),
  `:username`, `:password-env` (environment variable name; secret value is
  never stored in config/logs), `:sslmode`, and `:connect-timeout` (seconds,
  default `5`). `postgres-connection-string` exposes the safe password-free
  libpq conninfo for diagnostics; descriptions omit secret values.
- SQLite (`:provider/persistence-sqlite`): `:database-path` (absolute file path
  or `":memory:"`) and `:busy-timeout-ms` (default `5000`).

Both providers expose `sql-backend` implementations with `:dialect` `:postgres`
or `:sqlite`, lazy connect/disconnect, parameterized `?` statements (translated
to `$n` for libpq), and a shared schema migration
(`001-initial-schema`) recorded in `ailh_schema_migrations` with checksum
verification. `ailh-persistence-sql` owns the SQL tables:
`ailh_state_entities`, `ailh_events`, `ailh_checkpoint_metadata`,
`ailh_checkpoint_payloads`, `ailh_definition_snapshots`, `ailh_outbox`,
`ailh_inbox`, `ailh_idempotency`, `ailh_runtime_leases`, and
`ailh_side_effect_records`.

Native library discovery checks `AILH_SQLITE_LIBRARY` /
`AILH_LIBPQ_LIBRARY` first, then platform-specific default paths; failures fail
closed with `sql-persistence-error` and a safe diagnostic reason.

## Session backend contract

The durable `session-backend` API in `ailh-session` is the only session
storage contract. `memory-session-backend` and `file-session-backend` implement
the shared domain-neutral `persistence-session-adapter-*` and event-backend
protocols in `ailh-persistence`.

File format:

- `file-session-backend` uses one `<session-id>/` directory per session
  containing immutable `genN.sexp` generation files plus an append-only
  checksummed `journal.sexp`.
- Sessions are always written in the generation/journal format.
- `session-backend-import-session` imports snapshot sessions into a backend
  with duplicate/overwrite semantics.
- Tests cover generation/journal round-trips, torn-tail recovery, checksums,
  and malformed/trailing version handling.

## Memory/file persistence backend matrix

File-backed implementations cover the remaining persistence stores
and one reusable conformance suite for all memory/file backends:

| Store/family | Memory implementation | File implementation |
| --- | --- | --- |
| State repository | `memory-state-repository` | `file-state-repository` |
| Event store (append-only, schema versioning/upcasting) | `memory-event-store` | `session-event-store` over `file-session-backend` |
| Checkpoint payload/metadata | `memory-checkpoint-store` | `file-checkpoint-store` |
| Definition snapshots | `memory-definition-snapshot-store` | `file-definition-snapshot-store` |
| Outbox/inbox | `memory-outbox-store`, `memory-inbox-store` | `file-outbox-store`, `file-inbox-store` |
| Idempotency | `memory-idempotency-store` | `file-idempotency-store` |
| Runtime leases (epoch fencing) | `memory-runtime-lease-store` | `file-runtime-lease-store` |
| Reconciliation markers | `reconciliation-service` | `file-reconciliation-service` |
| Session replay/export/fork | `memory-session-backend` | `file-session-backend` |

## Persistence substrate boundaries (RFC-0015)

`ailh-persistence` owns storage primitives only. Recovery decisions and
checkpoint/reconciliation semantics live in the separate L2 `ailh-recovery`
module (RFC-0028):

- **Event log:** append-only per-aggregate sequences with idempotency dedup,
  optimistic sequence checks, `replay-events`/`read-event-range` ordered reads,
  and chain verification. Event payloads are decoded with versioned codecs;
  historical payloads decode at their stored schema version and explicit
  upcasting (`upcast-event` / `upcast-event-payload`, `:target-version :latest`)
  transforms payloads only on read.
- **Checkpoint storage:** payloads and metadata are stored separately.
  `store-checkpoint-payload` durably writes and hashes a payload before
  `store-checkpoint-metadata` commits metadata; `verify-checkpoint-integrity`
  rechecks presence, schema support, active status, and hash.
  `mark-checkpoint-invalid` and `delete-expired-checkpoints` provide
  invalidation and retention primitives. Semantic checkpoint creation,
  selection, validation, and restoration (`create-checkpoint`,
  `latest-checkpoint`, `restore-checkpoint`) belong to `ailh-recovery`.
- **Runtime epoch/lease fencing:** `acquire-runtime-lease` derives the next
  epoch (or validates an explicit `:epoch`), accepts `:ttl`, rejects
  unexpired leases and mismatched epochs, and `renew-runtime-lease` fences
  heartbeats by epoch.
- **Recovery support queries:** `find-incomplete-executions` filters stored
  repository records by unfinished status/owner/kind without deciding recovery
  actions; `record-reconciliation-required` stores an indeterminate marker;
  `get-event-position`, `read-event-range`, and `verify-event-chain` expose
  ordered replay reads.
- **Reconciliation storage:** persistence stores side-effect intents,
  results, and indeterminate/reconciliation-required markers, plus queries for
  unresolved records. Reconciliation decisions and retry policy are evaluated
  in `ailh-recovery`.
- **Schema migration registry:** `schema-migration` records versioned,
  checksummed up/down steps; `schema-migration-registry` registers and orders
  them, computes pending migrations from applied versions, and verifies applied
  `schema_migrations` records against registered checksums. Relational provider
  plugins own connection pooling, transactional execution, and SQL files.

Persistent event serialization requires a registered event codec for the event
type and schema version. Unregistered event types fail closed with
`invalid-persistence-codec` instead of retaining unchecked generic payloads.
Version mismatches and missing upcasters fail with `event-schema-invalid`.

File stores use validated absolute directories, portable S-expression plists,
atomic temporary-file replacement (`rename-file-overwriting-target`), and
digest-derived record filenames. Path digests normalize string internal
representations so the same logical key resolves identically whether supplied
as a literal or formatted string. File-backed outbox/inbox/idempotency/reconciliation/lease stores
persist delivery attempts, claims, results, side-effect evidence, and lease
epochs across reopening.

`t/session/persistence-conformance-tests.lisp` (`:ailh-persistence-conformance`)
defines reusable `pconf-check-*-contract` checkers for every store family and
runs them against memory and file backends, including checkpoint
payload/metadata storage separation, event upcasting, recovery candidate
queries, reconciliation-required markers, and explicit lease epochs. It also
runs a recovery scenario over memory and file stores (including reopening file
stores and lease fencing), plus session replay/export/fork conformance.

## Domain codec and snapshot registration

Owning domain modules register their own persistence codecs and snapshots into
`ailh-persistence` at load time (and expose explicit `register-*-persistence-codecs`
functions for tests and replacement registries):

| Owner | Event codecs | Snapshot source reference |
| --- | --- | --- |
| `ailh-session` | `:session/created`, `:session/activated`, `:session/idle`, `:session/closed` | `session-state` |
| `ailh-agent-runtime` | agent definition/run and `:model/*` lifecycle events | `agent-definition` |
| `ailh-workspace` | `:workspace/created`, `:workspace/activated`, `:workspace/suspended`, `:workspace/archived`, `:workspace/deleted` | `workspace-state` |
| `ailh-task` | `:task/created`, `:task/ready`, `:task/started`, `:task/completed`, `:task/failed`, `:task/cancelled`, `:task/blocked` | `task-state` |
| `ailh-content` | `:artifact/created`, `:artifact/available`, `:artifact/superseded`, `:artifact/archived`, `:artifact/deleted` | `artifact-state` |
| `ailh-orchestration` | orchestration coordination/blackboard/handoff/plan events | `orchestration-agent-descriptor` |
| `ailh-workflow` | `:workflow`, `:workflow-version` | `orchestration-workflow-version`, `workflow-instance`, `workflow-checkpoint` |
| `ailh-security` | `:security/policy`, `:security/approval` | `security-audit-record` |
| `ailh-identity` | `:identity/*`, `:principal/*`, `:tenant/*`, `:delegation/*`, `:trust/*`, `:federation/*` | `identity-record`, `principal-record`, `credential-record`, `tenant-record`, `delegation-record`, `trust-record`, `trust-evidence`, `trust-policy`, `federation-record`, `identity-mapping` |

Security event and audit snapshot codecs normalize embedded security objects to
safe plists and redact sensitive keys such as tokens, API keys, passwords, and
authorization credentials before persistence. Append-only security audit entries
can also be stored through `security-audit-log` over persistence state
repositories (memory/file/SQL providers) as hash-chained `:security-audit-record`
entries with sequence continuity verification and no update/delete/clear API.
Identity codecs preserve safe
credential provider references (never secret material) in credential snapshot
records while redacting credential locators from event payloads and diagnostic
data; `ailh-identity` exposes `identity-store` record operations (including
`:tenant-id` ownership metadata and tenant-scoped list/load/delete filtering)
and `persist-identity-service` / `restore-identity-service` over persistence
state repositories and persistence services, so identity records survive
memory/file/SQL provider restarts without importing a database driver. Governance codecs
will register with the same mechanism when `ailh-governance` lands. Unregistered
event types and malformed snapshot payloads continue to fail closed with
`invalid-persistence-codec`.

`t/session/persistence-domain-wiring-tests.lisp`
(`:ailh-persistence-domain-wiring`) verifies every owning-domain event and
snapshot codec registration, snapshot round-trips, security redaction, and
fail-closed malformed input handling. Identity record codecs, credential
reference persistence, memory/file state repositories, optimistic concurrency,
and service restore are covered by
`t/identity/identity-security-persistence-tests.lisp`; tenant-scoped identity
repository filtering and RFC-0023 acceptance evidence are covered by
`t/identity/identity-acceptance-tests.lisp`; append-only audit log reopen/tamper
detection is covered by `t/security/audit-log-tests.lisp`.

## Durable outbox dispatcher

`ailh-persistence` provides `outbox-dispatcher` as the storage-only delivery
primitive: `make-outbox-dispatcher` (or
`make-persistence-service-outbox-dispatcher` to reuse a persistence service's
outbox, event store, inbox, idempotency store, and reconciliation service) and
`dispatch-outbox`. The dispatcher:

- claims due records for an optional `:destination` filter under a lease and
  loads the stored persistent event;
- invokes the injected handler as `(handler persistent-event outbox-record)`
  and marks the record published only after successful delivery;
- records publication in the idempotency store (`:outbox-publish` scope), so a
  crash after publish but before marking the outbox record recovers without
  invoking the handler again;
- optionally deduplicates consumer handling through an `inbox-store`
  (`make-outbox-inbox-handler` or the dispatcher's `:inbox` slot);
- records normal failures for retry with `:max-attempts`/`:backoff-seconds`,
  transitions exhausted records to `:dead-letter`, and maps
  `outbox-delivery-uncertain` outcomes to reconciliation-required side-effect
  markers without blindly republishing.

Outbox destinations are application-provided delivery sinks; the dispatcher is
not tied to the in-memory Event Bus. Model lifecycle events persisted by
`ailh-agent-runtime` are delivered through the same outbox primitive.

`t/session/persistence-relational-provider-tests.lisp`
(`:ailh-persistence-relational`) runs the same `pconf-check-*` family against
the SQLite provider on a temporary database file, verifies provider plugin
catalog metadata/config validation, SQL transaction rollback, and Unicode/
quoting value round-trips. PostgreSQL provider configuration, safe conninfo,
credential-reference failure, catalog metadata, and descriptor contract checks
run by default. Full PostgreSQL provider conformance is opt-in: set
`AILH_TEST_POSTGRES_PORT` to a dedicated fresh PostgreSQL database (optional
`AILH_TEST_POSTGRES_HOST` default `127.0.0.1`, `AILH_TEST_POSTGRES_DATABASE`
default `postgres`, `AILH_TEST_POSTGRES_USERNAME` default `postgres`,
`AILH_TEST_POSTGRES_PASSWORD_ENV`), then run
`./scripts/run-tests.sh`; without that variable the PostgreSQL conformance
test skips cleanly.

Relational adapters use the same conformance checkers rather than duplicating
behavior tests. No capability module may import a database driver; provider
FFI connectors live behind the provider plugins and shared SQL substrate.

## RFC-0015 exit gate

RFC-0015 is **Refactored** (M38A exit gate). The exit gate is covered by:

- `:ailh-persistence-conformance` (`pconf-check-*` contracts for state
  repository, event log/upcasting, checkpoint payload/metadata, definition
  snapshots, outbox/inbox/idempotency, runtime leases, reconciliation markers,
  schema migrations, optimistic concurrency, and recovery scenarios over
  memory and file stores);
- `:ailh-persistence-relational` (the same contracts plus transactional
  rollback, Unicode/quoting round-trips, provider plugin/config validation,
  and SQLite conformance by default; full PostgreSQL conformance is opt-in via
  `AILH_TEST_POSTGRES_PORT` against a dedicated fresh database);
- `:ailh-persistence-domain-wiring` (owning-domain event/snapshot codecs,
  redaction, durable outbox dispatch, idempotent publish/reconcile, retry,
  dead-letter, inbox dedupe, restart recovery, and model-event delivery);
- the architecture guard `persistence-database-drivers-are-confined-to-provider-packages`
  ensuring no capability or shared-substrate source imports a database driver;
- synchronized service/event/contract inventories (`./scripts/contract-matrix.sh
  --check`) and documentation checks.
