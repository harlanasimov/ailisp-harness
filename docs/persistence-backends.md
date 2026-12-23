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
