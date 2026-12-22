# 可选关系型持久化后端（中文概览）

本文是 [persistence-backends.md](persistence-backends.md) 的中文入口。
SQLite/PostgreSQL 实施计划以英文文档为准。

默认运行时不强制关系型数据库；现有内存/file backend 与 S-expression
persistence 保持兼容。关系型后端是可选部署选择，应通过相同 persistence
contract、迁移、并发和恢复测试验证。
