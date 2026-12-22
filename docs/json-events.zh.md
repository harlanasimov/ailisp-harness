# 无头 NDJSON 事件（中文概览）

本文是 [json-events.md](json-events.md) 的中文入口。事件 envelope、字段、
schema 和兼容性规则以英文文档为准。

`ailisp-harness run --json` 每行输出一个 JSON 对象。格式应保持
`schema`、`version` 和增量兼容。新增事件类型或字段不应破坏既有消费者。
