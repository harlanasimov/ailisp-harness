# Optional Relational Persistence Backend

This document summarizes the optional SQLite/PostgreSQL persistence implementation plan.

PostgreSQL is the initial default backend provider for the persistence service,
not a Kernel dependency. Backend selection is a profile/plugin-composition
choice; domain and capability modules depend only on persistence protocols and
never connect to PostgreSQL or another database directly. The in-memory Event
Bus is not a durable event source; durable events are stored and delivered
through event-store/outbox plugin services.

The default runtime does not require a relational database; the existing memory/file backend and S-expression persistence remain compatible. Relational backends are optional deployment choices and must pass the same persistence contract, migration, concurrency, and recovery tests.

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
| Event store | `memory-event-store` | `session-event-store` over `file-session-backend` |
| Checkpoints | `memory-checkpoint-store` | `file-checkpoint-store` |
| Definition snapshots | `memory-definition-snapshot-store` | `file-definition-snapshot-store` |
| Outbox/inbox | `memory-outbox-store`, `memory-inbox-store` | `file-outbox-store`, `file-inbox-store` |
| Idempotency | `memory-idempotency-store` | `file-idempotency-store` |
| Runtime leases | `memory-runtime-lease-store` | `file-runtime-lease-store` |
| Reconciliation | `reconciliation-service` | `file-reconciliation-service` |
| Session replay/export/fork | `memory-session-backend` | `file-session-backend` |

Persistent event serialization requires a registered event codec for the event
type and schema version. Unregistered event types fail closed with
`invalid-persistence-codec` instead of retaining unchecked generic payloads.

File stores use validated absolute directories, portable S-expression plists,
atomic temporary-file replacement (`rename-file-overwriting-target`), and
digest-derived record filenames. Path digests normalize string internal
representations so the same logical key resolves identically whether supplied
as a literal or formatted string. File-backed outbox/inbox/idempotency/reconciliation/lease stores
persist delivery attempts, claims, results, side-effect evidence, and lease
epochs across reopening.

`t/session/persistence-conformance-tests.lisp` (`:ailh-persistence-conformance`)
defines reusable `pconf-check-*-contract` checkers for every store family and
runs them against memory and file backends. It also runs a recovery scenario
over memory and file stores (including reopening file stores and lease
fencing), plus session replay/export/fork conformance. Future relational
adapters (SQLite/PostgreSQL) must provide the same protocols and be added to
these contract checkers rather than duplicating behavior tests.
