# 架构（中文概览）

本文是 [architecture.md](architecture.md) 的中文入口。权威全文以英文文档为准；
RFC 双语规范见 [rfcs/README.md](rfcs/README.md)。

## 核心目标

- 保持 kernel 小巧且无能力依赖；
- 使用插件、CLOS 和 Generic Function 提供扩展点；
- 通过 context 显式注入依赖；
- 分离 agent、provider、tool、session 和 orchestration；
- 保持 ASDF 依赖方向无循环；
- 兼容性表面采用版本或迁移机制。

## 当前主要系统

kernel/platform/config/IR/transport 之上分为 provider/LLM、agent/context/tool、
security/execution、session/persistence/runtime，以及
services/control/CLI/protocol/integration 等应用与接口层。

会话是早期产品的持久化业务核心；context 是独立运行时能力，不是第二套业务
持久化核心。跨会话 memory、长期项目管理和知识库等能力仍以后续 RFC 为准。

完整模块清单、milestone 历史、RFC 核心审计、已实现能力和已知限制见英文原文。
