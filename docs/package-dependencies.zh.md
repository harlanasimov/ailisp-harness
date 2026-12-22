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

当前生产 package 初始基线：30 个 package，158 条边，无循环。

```text
Package dependency graph: 30 packages, 158 edges
  ailh-agent -> ailh-event-registry, ailh-kernel, ailh-llm, ailh-platform, ailh-telemetry, ailh-tools, ailh-transport
  ailh-agent-lifecycle -> ailh-agent, ailh-ir, ailh-kernel, ailh-llm, ailh-persistence, ailh-platform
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
  ailh-session -> ailh-agent, ailh-event-registry, ailh-kernel, ailh-llm, ailh-platform, ailh-tools
  ailh-telemetry -> ailh-kernel, ailh-platform
  ailh-tools -> ailh-execution-core, ailh-ir, ailh-kernel, ailh-platform, ailh-security, ailh-telemetry
  ailh-transport -> ailh-json, ailh-kernel, ailh-platform
Cycles: none
```

基线中包含后续 roadmap 任务将移除的已知遗留边（例如 `ailh-persistence` 到
`ailh-agent`/`ailh-session`，以及 `ailh-tools` 到 `ailh-execution-adapters`）。
这些是架构发现，而不是批准的目标依赖边。架构测试在每次运行时强制执行
**无循环**守卫，并使用注入循环的 fixture 证明发生循环时检查会失败。

## 相关文档

- [架构](architecture.zh.md) 与 [目标所有权/依赖矩阵](architecture.zh.md#目标模块所有权与依赖矩阵r0)
- [重构路线图（R0–R6）](refactoring-roadmap.zh.md)
- [RFC-0000 Lisp 工程标准](rfcs/RFC-0000-lisp-engineering-standard.zh.md)
