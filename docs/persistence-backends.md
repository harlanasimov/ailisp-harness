# Optional Relational Persistence Backend

This document summarizes the optional SQLite/PostgreSQL persistence implementation plan.

The default runtime does not require a relational database; the existing memory/file backend and S-expression persistence remain compatible. Relational backends are optional deployment choices and must pass the same persistence contract, migration, concurrency, and recovery tests.

## Session store/backend contract and migration

R2-03 consolidated the M5 snapshot `session-store` compatibility API onto the
M9 `session-backend` implementation. `memory-session-store` and
`file-session-store` now delegate storage to `memory-session-backend` and
`file-session-backend`; snapshot save imports the snapshot as a durable event
session and snapshot load reconstructs it through the shared log projections.
Both stores and backends implement the same domain-neutral
`persistence-session-adapter-*` contract in `ailh-persistence`, with snapshot
stores also advertising the snapshot save/load capability and event backends
advertising the event read/append/recover capability.

File format migration:

- `file-session-backend` keeps the M9 format: one `<session-id>/` directory per
  session containing immutable `genN.sexp` generation files plus an append-only
  checksummed `journal.sexp`.
- New `file-session-store` saves write the M9 generation/journal format. Legacy
  M5 `<session-id>.sexp` version-1 snapshot files remain readable through
  `file-session-backend` and through `session-store-load`; saving that session
  replaces the legacy file with generation storage.
- `migrate-session-data` converts version-1 snapshot S-expressions to version-2
  event generations, and opening a legacy session through a file backend for
  write materializes `gen1.sexp` while leaving the legacy file available.
- Compatibility tests cover legacy snapshot reads, save-time replacement with
  generation storage, legacy backend write-open import, and malformed/trailing
  version handling.


## Memory/file persistence backend matrix (R2-05)

R2-05 added file-backed implementations for the remaining persistence stores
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

File stores use validated absolute directories, portable S-expression plists,
atomic temporary-file replacement (`rename-file-overwriting-target`), and
digest-derived record filenames. Path digests normalize string internal
representations so the same logical key resolves identically whether supplied
as a literal or formatted string; legacy path digests remain resolvable for
existing files. File-backed outbox/inbox/idempotency/reconciliation/lease stores
persist delivery attempts, claims, results, side-effect evidence, and lease
epochs across reopening.

`t/session/persistence-conformance-tests.lisp` (`:ailh-persistence-conformance`)
defines reusable `pconf-check-*-contract` checkers for every store family and
runs them against memory and file backends. It also runs a recovery scenario
over memory and file stores (including reopening file stores and lease
fencing), plus session replay/export/fork conformance. Future relational
adapters (SQLite/PostgreSQL) must provide the same protocols and be added to
these contract checkers rather than duplicating behavior tests.
