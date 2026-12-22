# Optional relational persistence backend (Chinese overview)

This article is the Chinese entrance of [persistence-backends.md](persistence-backends.md).
The SQLite/PostgreSQL implementation plan is subject to the English document.

Default runtime does not enforce relational database; existing memory/file backend and S-expression
persistence remains compatible. Relational backends are optional deployment choices and should be passed through the same persistence
Contract, migration, concurrency and recovery test verification.
