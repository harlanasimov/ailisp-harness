# 架构基线指标（R0-05）

[English](architecture-baseline.md) | 中文

本文档保存 R0-05 架构重构基线。指标可通过
`./scripts/architecture-metrics.sh` 复现，覆盖 package 导出数量、大文件热点
以及 package 依赖/禁止依赖边基线。该基线用于比较 R0–R6 的进展，不是永久
上限。

相关文档：

- [重构路线图（R0–R6）](refactoring-roadmap.zh.md)
- [架构](architecture.zh.md) 与 [架构决策](architecture-decisions.zh.md)
- [package 依赖图](package-dependencies.zh.md)
- [跨领域契约与重复实现盘点](contract-inventory.zh.md)
- [开发指南](developer-guide.zh.md)

## 1. 复现报告

在仓库根目录运行：

```sh
./scripts/architecture-metrics.sh
```

脚本扫描生产源码 `src/` 的源文件和 package 定义，通过
`./scripts/check-package-dependencies.sh --format sexp` 读取 package 依赖图，
并输出确定性报告。它不加载外部服务，也不需要凭据。可传入可选的项目根目录
参数用于仓库副本：

```sh
./scripts/architecture-metrics.sh /path/to/project-root
```

## 2. 基线摘要

以下为 R0-05 捕获、并在 R1-01/R1-02/R1-03 后刷新的当前生产源码树基线：

| 指标 | 基线 |
| --- | --- |
| 生产 package 数量 | 32 |
| Package 依赖边数量 | 166 |
| Package 依赖循环数量 | 0 |
| 总导出符号数 | 5272 |
| 生产 Lisp 源文件数量 | 320 |
| 生产 Lisp 源码行数 | 98740 |

## 3. 各 package 导出数量

导出数量来自生产 `src/**/package.lisp` 的 `defpackage` `:export` 列表，按数量
降序、package 名称升序排列。

| Package | 导出数量 |
| --- | --- |
| `ailh-orchestration` | 674 |
| `ailh-llm` | 420 |
| `ailh-kernel` | 392 |
| `ailh-execution-core` | 337 |
| `ailh-persistence` | 318 |
| `ailh-agent` | 287 |
| `ailh-tools` | 249 |
| `ailh-control` | 216 |
| `ailh-integrations` | 175 |
| `ailh-context` | 167 |
| `ailh-session` | 167 |
| `ailh-platform` | 165 |
| `ailh-agent-lifecycle` | 157 |
| `ailh-services` | 157 |
| `ailh-llm-providers` | 156 |
| `ailh-transport` | 149 |
| `ailh-runtime` | 132 |
| `ailh-execution-adapters` | 125 |
| `ailh-security` | 106 |
| `ailh-cli` | 98 |
| `ailh-telemetry` | 91 |
| `ailh-protocols` | 79 |
| `ailh-config` | 67 |
| `ailh-event-registry` | 64 |
| `ailh-management` | 53 |
| `ailh-attachments` | 50 |
| `ailh-agent-protocol` | 45 |
| `ailh-builtins` | 42 |
| `ailh-json` | 39 |
| `ailh-observability` | 38 |
| `ailh-ir` | 32 |
| `ailh-agent-codec` | 25 |

最大的导出面就是主要重构目标：`ailh-orchestration`（拆分出
orchestration/workflow/skills 并缩减 facade）、`ailh-llm`（将 gateway/providers
收在协议之后）以及 `ailh-kernel`（只保留小规模公开内核 API）。每个抽取任务
都应复核导出数量；本表是对比基线，不要求保留当前所有导出。

## 4. 大文件热点

R0-05 时按行数排序的前 15 个生产 Lisp 文件：

| 文件 | 行数 |
| --- | --- |
| `src/session/persistence/recovery.lisp` | 999 |
| `src/execution/execution-core/remote.lisp` | 997 |
| `src/integrations/mcp-client.lisp` | 962 |
| `src/orchestration/coordination-strategy.lisp` | 931 |
| `src/llm/providers/openai-compatible.lisp` | 926 |
| `src/orchestration/task.lisp` | 925 |
| `src/foundation/config/schema.lisp` | 915 |
| `src/control/services/application.lisp` | 896 |
| `src/orchestration/result-aggregation.lisp` | 880 |
| `src/agent/loop-steps.lisp` | 871 |
| `src/orchestration/group.lisp` | 847 |
| `src/agent/event.lisp` | 846 |
| `src/llm/providers/deepseek.lisp` | 833 |
| `src/execution/security/capability.lisp` | 802 |
| `src/cli/interactive.lisp` | 798 |

合规上限为单个源码文件 1000 行、单个 `package.lisp` 600 行。上述热点已在
R2–R6 中安排按职责拆分；在拆分前不得继续增长，接近上限的文件应先拆分再
增加新职责。

## 5. 禁止依赖边基线

Package 依赖图为 **32 个 package、166 条边、0 个循环**。R0-03 禁止依赖规则
当前有 **0 条未登记违规**和 **2 条显式临时例外**：

| 规则 | 来源 | 目标 | 所有者 | 移除里程碑 |
| --- | --- | --- | --- | --- |
| 核心/具体适配器 | `ailh-builtins` | `ailh-execution-adapters` | R3-03/R3-04（builtins/execution） | R3 |
| 核心/具体适配器 | `ailh-integrations` | `ailh-llm-providers` | R6-01（integrations/transport） | R6 |

完整边列表和例外原因见 [package 依赖图](package-dependencies.zh.md)。架构
测试会在出现新的 package 循环、未登记禁止边、过期例外或无目标层级分类的
新生产 package 时失败。

## 6. 重构冻结规则（R0–R6）

在 R0–R6 重构系列期间：

- 不要把新的领域逻辑加入当前单体目录 `src/control/`、`src/orchestration/` 或
  `src/session/`；迁移任务可以把已有代码移出这些目录。
- 新代码应首先进入目标模块或协议模块，遵循
  [目标所有权矩阵](architecture.zh.md) 与
  [ADR-0101](architecture-decisions.zh.md)。
- 现有遗留依赖只能作为显式临时例外；新依赖或新功能不得依赖旧单体边界。
- 在同一次变更中更新相关双语文档、契约盘点和架构测试。迁移任务结束时应重新
  运行 `./scripts/architecture-metrics.sh`，并在路线图/任务报告中记录有意的
  基线变化。

该规则及里程碑门禁也记录在 [重构路线图](refactoring-roadmap.zh.md) 和
[开发指南](developer-guide.zh.md) 中。
