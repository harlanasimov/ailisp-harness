# 可观测性（中文概览）

本文是 [observability.md](observability.md) 的中文入口。投影、diagnostics、
OTLP 和数据格式以英文文档为准。

持久化 session event log 是运行时源真。可观测性应通过注入接口提供，
不得引入无界全局日志或日志中的 secret。OTLP 导出、信号和合成 trace/metric
语义需按英文文档中的限制使用。
