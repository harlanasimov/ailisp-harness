# package 依赖图

[English](package-dependencies.md) | 中文

本文档记录 [重构路线图（R0–R6）](refactoring-roadmap.zh.md) 中 R0-02 建立的
package 级依赖基线。检查脚本读取生产源码 `src/**/package.lisp`，提取
`defpackage` 的 `:use` 与 `:import-from`/`:shadowing-import-from` 边，输出依赖图，
并在存在任何 package 级循环时失败。

## 如何运行

```sh
./scripts/check-package-dependencies.sh
./scripts/check-package-dependencies.sh /path/to/project-root
```

脚本离线且确定性运行，只扫描 `src/`；测试 package 与隔离示例插件不属于生产依赖图。
可传入可选的项目根目录，用于 fixture 与循环注入测试。

## R0-02 基线

R0-02 初始基线记录了 30 个 package、158 条边、无循环。R1-02 增加所属领域 `ailh-agent-codec`、R1-03 增加 `ailh-agent-protocol` package 后，当前生产图为 32 个 package、166 条边、无循环。

```text
Package dependency graph: 32 packages, 166 edges
  ailh-agent -> ailh-agent-protocol, ailh-event-registry, ailh-kernel, ailh-llm, ailh-platform, ailh-telemetry, ailh-tools, ailh-transport
  ailh-agent-codec -> ailh-agent, ailh-event-registry, ailh-kernel, ailh-llm, ailh-tools
  ailh-agent-lifecycle -> ailh-agent, ailh-ir, ailh-kernel, ailh-llm, ailh-persistence, ailh-platform
  ailh-agent-protocol -> ailh-kernel
  ailh-attachments -> ailh-config, ailh-kernel, ailh-llm, ailh-platform
  ailh-builtins -> ailh-attachments, ailh-config, ailh-context, ailh-execution-adapters, ailh-json, ailh-kernel, ailh-platform, ailh-telemetry, ailh-tools, ailh-transport
  ailh-cli -> ailh-control, ailh-event-registry, ailh-json, ailh-kernel, ailh-platform, ailh-protocols, ailh-services
  ailh-config -> ailh-kernel
  ailh-context -> ailh-agent, ailh-kernel, ailh-llm, ailh-tools
  ailh-control -> ailh-agent, ailh-event-registry, ailh-kernel, ailh-llm, ailh-orchestration, ailh-platform, ailh-session, ailh-tools
  ailh-event-registry -> ailh-kernel
  ailh-execution-adapters -> ailh-config, ailh-execution-core, ailh-kernel, ailh-platform, ailh-security, ailh-telemetry, ailh-tools
  ailh-execution-core -> ailh-kernel, ailh-platform, ailh-security
  ailh-integrations -> ailh-config, ailh-context, ailh-json, ailh-kernel, ailh-llm-providers, ailh-platform, ailh-telemetry, ailh-tools, ailh-transport
  ailh-ir -> ailh-kernel
  ailh-json -> ailh-kernel
  ailh-kernel -> ailh-platform
  ailh-llm -> ailh-config, ailh-ir, ailh-kernel, ailh-platform, ailh-telemetry
  ailh-llm-providers -> ailh-config, ailh-ir, ailh-json, ailh-kernel, ailh-llm, ailh-platform, ailh-transport
  ailh-management -> ailh-config, ailh-kernel, ailh-runtime
  ailh-observability -> ailh-event-registry, ailh-json, ailh-kernel, ailh-session, ailh-telemetry, ailh-transport
  ailh-orchestration -> ailh-agent, ailh-execution-core, ailh-kernel, ailh-llm, ailh-platform, ailh-security, ailh-session, ailh-tools
  ailh-persistence -> ailh-agent, ailh-kernel, ailh-platform, ailh-session
  ailh-platform -> (none)
  ailh-protocols -> ailh-control, ailh-json, ailh-kernel, ailh-platform, ailh-services, ailh-transport
  ailh-runtime -> ailh-agent, ailh-agent-lifecycle, ailh-attachments, ailh-builtins, ailh-config, ailh-context, ailh-execution-adapters, ailh-execution-core, ailh-integrations, ailh-kernel, ailh-llm, ailh-llm-providers, ailh-orchestration, ailh-platform, ailh-security, ailh-session, ailh-tools
  ailh-security -> ailh-kernel, ailh-platform
  ailh-services -> ailh-attachments, ailh-config, ailh-context, ailh-control, ailh-kernel, ailh-llm, ailh-llm-providers, ailh-management, ailh-observability, ailh-orchestration, ailh-persistence, ailh-runtime, ailh-session
  ailh-session -> ailh-agent, ailh-agent-codec, ailh-event-registry, ailh-kernel, ailh-llm, ailh-platform, ailh-tools
  ailh-telemetry -> ailh-kernel, ailh-platform
  ailh-tools -> ailh-execution-core, ailh-ir, ailh-kernel, ailh-platform, ailh-security, ailh-telemetry
  ailh-transport -> ailh-json, ailh-kernel, ailh-platform
Cycles: none
```

基线中包含后续 roadmap 任务将移除的已知遗留边（例如 `ailh-persistence` 到
`ailh-agent`/`ailh-session`，以及 `ailh-tools` 到 `ailh-execution-adapters`）。
这些是架构发现，而不是批准的目标依赖边。架构测试在每次运行时强制执行
**无循环**守卫，并使用注入循环的 fixture 证明发生循环时检查会失败。

## 禁止依赖规则（R0-03）

架构测试强制执行三类规则：

1. **能力域/应用边界：** 能力 package 不得导入 `ailh-control`、`ailh-runtime`、
   `ailh-services`、`ailh-protocols`、`ailh-management`、`ailh-cli` 或
   `ailh-product`。
2. **核心/具体适配器边界：** 核心 package（kernel、foundation 以及具体适配器
   package 之外的能力模块）不得导入 `ailh-llm-providers` 或
   `ailh-execution-adapters`（以及未来加入具体适配器注册表的 package）。
3. **UI/内部状态边界：** `ailh-cli` 不得导入能力 package、`ailh-runtime` 或
   `ailh-management`。

临时例外必须在架构测试中显式登记，并包含所有者和移除里程碑。未登记的违规会
失败，不再匹配当前违规的过期条目也会失败。注入边的测试证明每类规则都会拒绝
禁止依赖。

当前临时例外：

| 规则 | 来源 | 目标 | 所有者 | 移除里程碑 | 原因 |
| --- | --- | --- | --- | --- | --- |
| 核心/具体适配器 | `ailh-builtins` | `ailh-execution-adapters` | R3-03/R3-04（builtins/execution） | R3 | Builtins 仍接收高级执行 facade；R3 抽取 builtins 并移动执行适配器。 |
| 核心/具体适配器 | `ailh-integrations` | `ailh-llm-providers` | R6-01（integrations/transport） | R6 | MCP HTTP 客户端复用 provider HTTP transport；R6 拆分 MCP 客户端并移动共享 HTTP transport 边界。 |

## 相关文档

- [架构](architecture.zh.md) 与 [目标所有权/依赖矩阵](architecture.zh.md#目标模块所有权与依赖矩阵r0)
- [重构路线图（R0–R6）](refactoring-roadmap.zh.md)
- [RFC-0000 Lisp 工程标准](rfcs/RFC-0000-lisp-engineering-standard.zh.md)
