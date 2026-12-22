# 架构

[English](architecture.md) | 中文

本文档描述了 AILisp Harness 的当前架构：M0–M25.5
产品基础加上M26–M35架构现代化基础，
包括 M29 应用服务/CLI 控制分解、M31 模型
网关和遥测仪器，M32统一执行后端协议
和安全管理器，M33 持久性/检查点/恢复/租赁基础，M34
代理运行时和插件生命周期完成，以及 M35 编排和
版本化工作流程核心分解。设计规范系列为
索引于 [RFC (English + 中文)](rfcs/README.md)，共享术语位于
[RFC 术语表](rfcs/glossary.md)。当前针对核心的代码审计
RFC-0001 到 RFC-0006 的内容位于
[RFC-0001–RFC-0006 核心状态](rfc-0001-0006-core-status.md)。

## 系统与源码目录布局

AILisp Harness 是由内聚的 ASDF system 组成的单一产品。系统名、包名与源码目录共享
`ailh-` 命名空间前缀。`src/` 下按 system 组织源码；每个 system 目录直接放置其模块
文件，并为每个子包保留独立子目录。

| ASDF system | 源码目录 | 职责 |
| --- | --- | --- |
| `ailh-kernel` | `src/kernel/` | platform 原语与最小插件内核 |
| `ailh-foundation` | `src/foundation/` | 配置、事件注册表、JSON、IR、transport、遥测 |
| `ailh-llm` | `src/llm/` | 与提供方无关的 LLM 网关和具体 provider |
| `ailh-execution` | `src/execution/` | 安全管理器、能力、执行核心 |
| `ailh-tools` | `src/tools/` | 工具契约、受保护执行管线和执行适配器 |
| `ailh-agent` | `src/agent/` | Agent 运行时、共享运行时协议（`protocol/`）、hook、事件循环、所属领域事件 codec（`codec/`）和上下文治理 |
| `ailh-session` | `src/session/` | 会话、附件、持久化和恢复 |
| `ailh-agent-lifecycle` | `src/agent-lifecycle/` | Agent 定义、生命周期和调度 |
| `ailh-orchestration` | `src/orchestration/` | 任务、协作、handoff、workflow 和 subagent |
| `ailh-integrations` | `src/integrations/` | MCP 和 LSP 集成 |
| `ailh-control` | `src/control/` | 内置工具、runtime、管理、控制面、服务、协议和可观测性 |
| `ailh-cli` | `src/cli/` | CLI 和交互接口 |
| `ailh-product` | 以上全部 | 完整产品聚合系统 |

依赖方向无环，并与上表顺序一致。`ailh.asd` 是产品入口（`ailh`），负责加载
兄弟系统定义。`ailh-tests`（`ailh-tests.asd`）包含 FiveAM 测试套件与测试依赖。测试在
`t/` 下按模块组织（`kernel/`、`foundation/`、`llm/`、`execution/`、`tools/`、
`agent/`、`session/`、`agent-lifecycle/`、`orchestration/`、`integrations/`、
`control/`、`cli/`、`plugins/`、`acceptance/`、`architecture/`），共享辅助定义
位于 `t/support/`，确定性数据位于 `t/fixtures/`，并包含独立的 `property/`、
`portability/` 与 `stress/` 套件。`ailh-plugin-example`
（`ailh-plugin-example.asd`）是隔离的示例插件。

## 目标模块所有权与依赖矩阵（R0）

[重构路线图（R0–R6）](refactoring-roadmap.zh.md) 规定了把当前 system 分阶段
重构到目标模块边界的执行计划。本节记录 R0-01 的所有权基线：每个现有源码目录
都在目标层级中有明确归属，允许的导入方向也被显式列出。对应架构决策记录在
ADR-0101。

### 目标层级与目录所有权

| 层级 | 目标模块 | 当前源码归属 | 目标动作 |
| --- | --- | --- | --- |
| L0 平台与内核 | `kernel` | `src/kernel/`、`src/kernel/platform/`（`ailh-kernel`、`ailh-platform`） | 保持为无业务能力的基础层 |
| L1 共享契约 | `foundation` | `src/foundation/config/`、`event-registry/`、`ir/`、`json/`、`telemetry/`、`transport/` | R1 增加共享事件/定义/运行时协议 |
| L2 能力域 | `llm` | `src/llm/`、`src/llm/providers/`（`ailh-llm`、`ailh-llm-providers`） | Provider 适配器保留在模块内部 |
| L2 能力域 | `security` | `src/execution/security/`（`ailh-security`） | R3 抽到 `src/security/`；未来 identity/governance 复用其协议 |
| L2 能力域 | `execution` | `src/execution/execution-core/`（`ailh-execution-core`） | R3 抽到 `src/execution/`；接收 tools 中的执行适配器 |
| L2 能力域 | `tools` | `src/tools/`（`ailh-tools`） | 保留定义/受保护管线；R3 把 `execution-adapters/` 移到 execution |
| L2 能力域 | `builtins` | `src/control/builtins/`（`ailh-builtins`） | R3 抽到 `src/builtins/`；通过 tool/runtime 注册表注册 |
| L2 能力域 | `persistence` | `src/session/persistence/`（`ailh-persistence`） | R2 抽到 `src/persistence/`；只依赖 codec/snapshot 协议 |
| L2 能力域 | `session` | `src/session/`（`ailh-session`） | 保留 session 模型/日志/投影/replay；R2 移除持久化与附件实现 |
| L2 能力域 | `content` | `src/session/attachments/`（`ailh-attachments`） | R2 抽出共享 artifact/attachment 契约 |
| L2 能力域 | `agent` | `src/agent/`、`src/agent/protocol/`、`src/agent/codec/`、`src/agent/context/`（`ailh-agent`、`ailh-agent-protocol`、`ailh-agent-codec`、`ailh-context`） | R1 实现并消费运行时协议；通过协议解耦 context；所属领域事件/payload codec 保留在 agent |
| L2 能力域 | `agent-lifecycle` | `src/agent-lifecycle/`（`ailh-agent-lifecycle`） | 保留定义/实例/运行生命周期与调度 |
| L2 能力域 | `orchestration` | `src/orchestration/`（`ailh-orchestration`） | 精简为协调/任务核心；R4 移出产品胶水 |
| L2 能力域 | `workflow` | 当前位于 `src/orchestration/` 内 | R4 抽到 `src/workflow/`，包含 workflow/planning/持久化执行 |
| L2 能力域 | `skills` | 当前位于 `src/orchestration/` 内 | R4 抽到 `src/skills/`，包含 skill 目录/选择/加载 |
| L2 能力域 | `integrations` | `src/integrations/`（`ailh-integrations`） | 保持 MCP/LSP 为协议驱动的集成 |
| L2 能力域 | `observability` | `src/control/observability/`（`ailh-observability`） | R5 抽到 `src/observability/`；通用 telemetry context 留在 foundation |
| L2 能力域 | 未来 `memory` / `governance` / `dsl` | 暂无源码目录 | 仅在对应 roadmap 任务（M36/M39/M37）边界门禁通过后新增 |
| L3 应用与控制面 | `runtime` | `src/control/runtime/`（`ailh-runtime`） | R5 抽取组合根到 `src/runtime/` |
| L3 应用与控制面 | `management` | `src/control/management/`（`ailh-management`） | R5 抽到 `src/management/` |
| L3 应用与控制面 | `services` | `src/control/services/`（`ailh-services`） | R5 抽应用 facade 到 `src/services/` |
| L3 应用与控制面 | `protocols` | `src/control/protocols/`（`ailh-protocols`） | R5 抽取 ACP/SDK/JSON-RPC/control wire 适配器 |
| L3 应用与控制面 | `control` | `src/control/` 根目录与 `src/control/host-services/`（`ailh-control`） | 各类抽取完成后保留 host/plane/client/transport/inspect/human 命令 |
| L4 交互体验与运维 | `cli` / `emacs` / `devtools` | `src/cli/`、`emacs/`、未来 `src/devtools/` | 只使用应用服务/协议客户端；工作台属于未来 R6/M38 |
| L4 交互体验与运维 | 测试与运维 | `t/`、`scripts/` | 测试镜像目标模块；工具保持离线、确定性 |
| 产品聚合 | `product` | `ailh.asd`、`ailh-product` | 仅做产品聚合，不含业务逻辑 |
| 示例插件 | `ailh-plugin-example` | `plugins/example/` | 隔离示例，不属于核心能力 |

### 允许的导入方向

| 导入方 | 允许导入 | 禁止导入 |
| --- | --- | --- |
| `kernel` / platform | kernel/platform 内部与 CL | 任何能力、应用或 UI 模块 |
| `foundation` | `kernel`、foundation 协议/工具模块 | 能力、应用、UI 模块；具体 provider/backend/exporter |
| 能力域 | `kernel`、`foundation` 以及下方列出的低层能力协议 | `control`、`runtime`、`services`、`protocols`、`cli`、`product`、UI，或核心代码直接依赖具体 provider/storage/execution/exporter 实现 |
| `runtime` | 任意能力模块（仅作为组合根） | UI；能力模块绝不能被 `runtime` 反向依赖 |
| `management` / `services` / `control` / `protocols` | `runtime` 以及下层公开服务/协议 API | 能力内部 package、可变运行时内部状态、循环依赖、UI |
| `cli` / Emacs / 未来工作台 | 仅 `services` 与公开协议客户端 | 能力内部、直接状态修改、持久化内部 |
| `product` | 对能力 system 的聚合依赖 | 业务逻辑或隐藏的重导出 |

能力域目标依赖边：

- `security` 只导入 `kernel` 与 `foundation`。
- `execution` 导入 `kernel`、`foundation` 与 `security`。
- `llm` 及其 provider 适配器导入 `kernel`/`foundation`（provider 可使用
  config、JSON、transport）；不导入 `tools` 或 `agent`。
- `tools` 导入 `kernel`、`foundation`、`ir`、`security` 与执行协议；不导入
  具体执行适配器。
- `builtins` 导入 `tools`、`execution`、`security`、context/content/config
  协议；不导入 `control`。
- `persistence` 导入 `kernel`、`foundation` 与事件/定义/快照协议；不导入
  `agent` 或 `session` 实现。
- `session` 导入 `kernel`、`foundation` 与 agent/persistence/content 协议；
  R2 之后不再拥有持久化或附件实现。
- `agent` 导入 `llm`、`tools`、`security`、执行/持久化协议以及 context 协议；
  `agent-lifecycle` 使用 agent/session/persistence 协议。
- `orchestration`、`workflow`、`skills` 导入 agent/lifecycle/tool/execution/
  security/persistence 协议，彼此之间只能通过显式协议交互；产品/runtime 胶水
  留在这些领域之外。
- `observability` 导入 foundation telemetry 以及事件/持久化协议；不导入
  `control`，也不让领域代码依赖具体 exporter。
- 未来 `memory` 与 `governance` 模块导入 foundation、security、persistence
  以及各自声明的领域协议；不扩展 `session` 或 `control` 内部。

当前仓库存在已知遗留边（例如 `persistence` 依赖 `agent`/`session`、`tools`
依赖执行适配器、`control` 拥有 observability/builtins）。R0-03 会把它们登记为
显式临时例外，并按 roadmap 门禁逐步移除；新增违规必须失败。R0-02 的 package
依赖基线及离线循环检查记录在 [package 依赖图](package-dependencies.zh.md)，
可通过 `./scripts/check-package-dependencies.sh` 运行。R0-03 在同一文档中
记录了能力域/应用、核心/具体适配器、UI/内部状态的禁止依赖规则及显式临时例外
注册表。R0-04 的跨领域契约所有权、生产者/消费者映射和重复实现登记表位于
[跨领域契约与重复实现盘点](contract-inventory.zh.md)。R0-05 的指标基线（各
package 导出数量、文件热点、package 图与禁止依赖边基线）记录在
[架构基线指标](architecture-baseline.zh.md)。

### ASDF system 提取规则

- 保留现有粗粒度 system，先通过 package、目录、协议和架构测试建立严格模块边界。
- 只有当代码具有独立依赖方向、可选加载需求、分发边界或可替换实现边界时，才
  提升为新的 ASDF system；否则在现有 system 内保持 package/目录边界。
- 不要把各个 RFC 独立提出的大量微 system 直接复制到一个产品中。目标模块与
  提取任务以 [重构路线图（R0–R6）](refactoring-roadmap.zh.md) 为准。
- 每个新 system 使用 `ailh-` lowercase kebab-case 命名，共享 `VERSION`，声明
  `AGPL-3.0-only`，把 `test-op` 委托给 `ailh-tests`，源码目录与 package 对齐，
  且必须通过 package 循环与层级守卫。
- 计划中的模块在对应 roadmap 任务门禁通过前只作为逻辑目标，不提前添加占位
  system。

## 目标

AILisp Harness 是一个用 Common Lisp 为 SBCL 编写的 Lisp 原生 AI 代理工具。
它的目标是成为面向生产的代理运行时，具有：

- 一个小的、无功能的内核；
- 插件作为扩展的主要单元；
- 通用函数和CLOS作为稳定的扩展点；
- 通过上下文对象显式依赖注入；
- 核心模块中没有全局可变的运行时状态；
- 代理逻辑、LLM 提供商、工具和会话之间的明确分离。

## 产品定位及当前核心范围

目前的早期版本产品是一个**个人Agent平台，专注于
会话级聊天**：

- **Session是唯一的业务持久化核心。**持久的消息、轮流、
  工具调用/结果、跟踪/状态、令牌使用、压缩事件、预测、
  历史管理、恢复、分叉/导出/重放和固定装置
  `ailh-session` 中的事件源，具有内存/文件后端。
- **Context是一个独立的运行时能力。**提示装配、工作区
  指令、代币预算、上下文治理/压缩、工件、
  内容存储和上下文控制器/调节器接缝位于
  `ailh-context` 和代理运行时。上下文消耗会话历史记录
  但不是第二种业务持久性模型。
- **推迟到以后的 RFC：** 跨会话内存，长期项目
  管理和个人知识库（例如 RFC-0007 / M36）。的
  M33持久层是可选的运行时基础设施（通用状态
  存储库、检查点、发件箱/收件箱、幂等性、协调、租赁、
  恢复）；它没有添加另一个业务持久性核心。

### RFC-0001–RFC-0006 核心审核摘要

| RFC |核心状态|在当前代码中实现核心 |部分或延迟区域 |
| --- | --- | --- | --- |
| RFC-0001 架构 | **核心实施** |小内核/上下文/服务/类型化事件/配置/内省、插件、模型网关、代理/工具、会话持久/重播、安全/执行、可观察性、CLI/控制/Emacs |内存/知识层 (M36/RFC-0007)、DSL (M37)、身份/治理 (M39)、映像生命周期/部署/HA (M40)、可选关系持久性（仅计划）|
| RFC-0002 网关/提供商 | **核心实施，部分表面** |独立于提供商的消息/请求/流 v2 协议、文本/推理/图像/文件/音频/视频/文档/JSON/拒绝/不可信文本/工具结果/工具调用块、工具调用、重试/超时/取消、路由/回退、功能目录（包括音频/视频/文档）、中间件、会计/遥测、DeepSeek 消息 + OpenAI 兼容适配器，具有故障关闭不支持块处理功能|按请求选择工具控制、Anthropic/Gemini 适配器、模型别名、专用断路器；不支持 DeepSeek 原生音频/视频生成；没有增量多模式流增量|
| RFC-0003 运行时/上下文 | **核心实现，部分选择/持久** |代理定义/实例/运行、事件源循环/跟踪、工具、上下文治理/压缩、预算、暂停/恢复、检查点/恢复、完整 RFC 任务生命周期/转换表/结果/错误、调度程序/恢复集成、移交/委托、中间件/调度程序、使用执行分类账使用的安全/预算反馈感知选择 |分布式选择、PostgreSQL持久化 |
| RFC-0004 插件生命周期 | **核心已实施，生态系统部分** |清单/架构/兼容性/依赖项、显式解析/安装/处置/运行状况/迁移/升级、事务替换、服务/效果/范围/事件/配置/秘密引用、本地插件存储/管理 |外部插件协议/信任/签名/市场、插件 DSL (M37)、持久关系插件注册表 |
| RFC-0005 编排| **实施核心和协作战略、当地安全/预算选择和持久协作** |版本化代理描述符/注册表、任务 DAG/存储、调度程序、消息路由器、切换、主管/恢复、分层预算、协调员/取消、顺序和版本化 DAG 工作流程、持久投影、具有生命周期/注册表/审核的静态/动态/分层/对等代理组、统一协调策略接口（顺序/并行/分层/主管-工作人员/辩论-审查/黑板/动态）、代理结果聚合和冲突解决、版本化共享黑板/共享上下文、安全管理器策略评估代理选择（具有执行预算反馈和执行后端分类帐同步）、持久代理组/黑板/协调运行扩展事件（具有投影/恢复和崩溃中断检测）|分布式调度和多进程/运行时黑板；后端账本是进程内/可移植的快照，而不是分布式记账 |
| RFC-0006 执行/安全 | **实现本地核心、能力生命周期和后端使用账本；高级后端延迟** |安全管理器/主体/策略/决策/批准、功能发布/验证/委托/撤销/过期生命周期、执行配置文件/请求/结果/服务协议、功能令牌验证、带有每个后端预算的执行使用分类账、功能/本地进程后端和终端/浏览器/计算机/工作树外观、文件系统/进程/网络/秘密边界、沙箱后端、审计/遥测|加密签名/远程功能、容器/远程工作人员/GPU 后端、远程协议/mTLS、图像供应链/签名管理、操作系统强制的每个后端预算、任意进程的尽力网络隔离 |
完整的每项能力审核、实施文件参考以及已知的
限制在于
[RFC-0001–RFC-0006 核心状态](rfc-0001-0006-core-status.md)。这是一个
当前早期版本范围的实施审核，并非声称每个
每个 RFC 的条款都是完整的。

## 当前范围（M0–M35）

下面的里程碑注释是从 M0 开始的增量实施历史
通过 M35；以上产品定位及RFC核心审核均为当前
总结。

M0 提供了工程基础和最小的插件内核。 M1 转动了
内核成为生产就绪的扩展基础：

- 带验证的声明性插件配置（`config.lisp`）；
- 结构化生命周期事件和观察者（`events.lisp`）；
- 上下文注入诊断（`diagnostics.lisp`）；
- 只读内核和插件自省（`introspection.lisp`）；
- 插件描述符、目录和 ASDF 加载 (`loader.lisp`)；
- 动态启动、停止、卸载和更换操作（`dynamic.lisp`）；
- 可选依赖项、版本要求和聚合缺失依赖项
  报告（`versions.lisp`、`kernel.lisp`）；
- 扩展 FiveAM 套件和`scripts/check.sh`（干净编译+测试）。

M2 在 `ailh-llm` 中添加了独立于提供商的 LLM 层：

- 消息、令牌使用、完成请求/响应和流事件模型；
- 通用功能完成和流协议；
- 通过内核上下文解析提供程序注册表；
- 带有通话录音的确定性脚本假提供商；
- 规范的提供者错误层次结构、HTTP 样式状态映射、重试策略
  具有指数退避和每次尝试超时处理；
- 用于重试警告的上下文诊断集成。

M3 在不同的系统中添加了工具和代理运行时：

- `ailh-tools`: `tool-call`, `tool-parameter`,
  `tool-definition`，参数模式验证，定义注册表和
  将`tool-executor`分开在`execute-tool-call`后面；
- `ailh-agent`: `conversation`, `agent`,
  `agent-run-result`、结构化`model-step`/`tool-step` 跟踪以及
  有界模型 → 工具调用 → 具有最大转保护的观察转循环。

M4 强化工具执行，无需更改工具定义或 LLM
协议：

- `tool-permission` 具有规范文件系统读/写根的声明，
  进程可执行白名单、进程工作目录、风险级别以及
  批准要求（`permissions.lisp`）；
- `approval-request`、`approval-hook`、`request-tool-approval`、功能和
  允许/拒绝批准者和执行者批准执行（`approval.lisp`，
  `executor.lisp`);
- 执行者权限注册表、主动权限绑定/恢复，以及
  `execute-tool-call`执行令；
- 文件系统/进程边界助手 (`boundaries.lisp`)：规范路径
  包含和符号链接安全读/写，列入白名单的规范可执行文件，
  允许的工作目录、显式参数、无 shell 和干净的
  非继承的进程环境；
- `:ailh-tools-security` FiveAM 套件，包括代理循环
集成被拒绝的工具步骤。

M5在`ailh-session`中添加了会话持久化和重放：

- 对话消息和模型/工具跟踪的不可变`session`快照
  具有经过验证的安全 ID 和元数据的步骤；
- 可插入的`session-store`具有上下文解析的通用操作，
  一个插入顺序的内存存储，以及一个具有原子性的 S 表达式文件存储
  更换；
- 消息的安全序列化/反序列化、工具调用、完成
  请求/响应、令牌使用、工具定义/参数、跟踪步骤、
  和错误条件元数据（`*read-eval*`禁用，严格验证）；
- 重播/检查助手（`session-from-agent`，
  `restore-session-conversation`、`restore-session-trace`、`replay-session`、
  `session-summary`、`describe-session`）和代理持久化助手；
- `:ailh-session` FiveAM 套件涵盖模型验证、快照、
  内存/文件存储、格式错误/遍历/评估注入文件、重播
  条件元数据、上下文集成和重放隔离。

M6 在`ailh-orchestration`中添加了技能、工作流程和子代理：

- `skill`，`skill-registry`，确定性选择
  (`select-skill`/`select-skills`)，渲染迅速，安全`skill.sexp`
  描述符加载（内联或裸文件名指令文件），以及
  上下文解析的技能注册表；
- `workflow-step`/`workflow`定义、`workflow-registry`、提示
  模板（`{{input}}`、`{{previous}}`、`{{step:ID}}`）、技能前缀
  提示，在注入代理工厂上连续 `run-workflow`
  步骤/工作流程 `max-turns` 以及在出现第一个错误时停止的结构化结果；
- `subagent` 规格，从父提供者克隆的隔离子上下文
  注册管理机构，`budgeted-tool-executor` 与`max-tool-calls` 一起执行
  代理`max-turns`，结构化`subagent-run-result`值捕获
  错误/预算标志/代理/上下文，以及 `run-subagent-tasks` 顺序
  根据每个任务的新环境和预算进行编排；
- `:ailh-orchestration` FiveAM 套件涵盖模型验证，
  加载/选择、模板、工作流程成功/错误/预算、隔离、
  子代理工具/轮次预算、提供者故障和任务编排。

M7 在 `ailh-control` 中添加了 Emacs 原生检查，并且
`emacs/ailisp-harness.el`：

- 内核、代理和会话存储的显式 `control-plane` 注册表
  具有重复/未知/无效 ID 条件和可选的默认平面
  由 SLY/SLIME/Emacs 入口点使用；
- SLY/SLIME 友好的只读控制命令返回确定性
  检查清单（`kernel-data`、`plugins-data`、`sessions-data`、
  `session-data`、`agents-data`、`agent-trace-data`）和格式化渲染字符串
  （`render-kernel`、`render-plugins`、`render-sessions`、`render-session`、
  `render-agents`、`render-agent-trace`)；
- 项目本地 Emacs Lisp `emacs/ailisp-harness.el` 和 `ailisp-harness-mode`
  只读缓冲区、刷新/退出绑定、SLY/SLIME/注入评估器
  运输和检查命令；
- Lisp `:ailh-control` FiveAM 测试加上 Emacs ERT 测试和
  `scripts/check-emacs.sh` 字节编译，警告为错误。

M8 围绕仅追加会话事件重构了代理运行时：

- 可序列化的`session-event`类用于转弯/步边界、消息、
  工具架构快照、助手尝试和流块、工具调用、
  权限、批准、副作用意图、结果、重试、中断、
  和合成闭门器；
- `session-log` 附加/验证/冻结操作和派生模型消息，
  对话、跟踪和重放投影；
- 事件支持的`conversation`和`agent-trace-log`兼容性视图加上
  可选从现有事件日志恢复；
- 显式 `agent-run-state` 转动/步进相位机与 `pre-step`，
  请求准备、请求错误、辅助流和转向停止挂钩；
- 收件箱/引导/注入/后续控制和合作取消令牌；
- 每步工具架构快照和代理拥有的重试尝试使用
  单次尝试 LLM 助手 (`complete-once-with-context`,
  `stream-once-with-context`);
- 执行者观察者事件记录许可/批准/副作用意图
  在处理程序执行之前；
- `session-log-recover` 关闭未知的不匹配的工具/步骤/转弯
  结果而不是重新运行的副作用；
- 针对单个事件和完整日志的安全 S 表达式编码/解码。

M9 添加了持久会话持久化、恢复、预测、查询和
重播：

- `session-backend`和`session-handle`与`:read`和`session-handle`的能力接缝
  `:write` 模式，后端每会话单作者所有权，有界
  后写批处理、检查点回调、元数据、有界事件读取、
  物化、分叉/沿袭、导入和后端查询/删除操作；
- `memory-session-backend` 和 `file-session-backend`：文件后端
  存储不可变的`genN.sexp`代和仅附加校验和
  `journal.sexp` 每个 `<session-id>/` 目录，截断撕裂的尾部
  打开写入，通过 fsync 以原子方式实现新一代，并且
  导入旧版 M5 `<id>.sexp` 快照文件；
- 版本化存储格式 2 (`+session-storage-format-version+`)，规范
  FNV-1a 校验和，`session-generation` 编码/解码，相邻 v1 快照
  到 v2 事件日志迁移 (`migrate-session-data`,
  `session-log-from-snapshot`);
- 模型请求和顶级工具副作用之前的代理检查点接缝
  （`agent-checkpoint-function`，`make-session-checkpoint-function`）；
- 工具使用、令牌使用、跟踪/对话视图的预测，以及
  压缩状态（`project-session-log`，`project-session-handle`）；
- 事件搜索、元数据/ID 后端查询和平衡会话分叉
  （`session-fork`、`session-handle-fork`、`session-lineage`）；
- 确定性`session-fixture`保存/加载/刷新/重播助手和LLM
  `recording-provider`/`replay-provider` 无凭据包装器
  完整的流媒体重播测试。

M10 添加了上下文治理、提示组装、压缩和工件：
- 带有静态/上下文解析部分的有序`prompt-section-registry`，
  更换/退役通知和确定性缓存安全
  `prompt-snapshot`值；
- 有界工作区指令链加载（`AGENTS.md`和可配置
  等价物），具有编辑检测功能的可刷新加载程序，并且来源持久
  `instruction-event` 具有取代/退休支持的消息；
- `context-budget` 每个模型的预算，`context-budget-registry`，以及
  保守的 `token-meter` 由提供商使用锚点校准
  正常/升高/临界压力阈值；
- 仅记录`compaction-event`记录，确定性区域摘要，
  工具结果剪枝，`compact-region`，`compact-now`，`compact-if-needed`，
  投影感知历史推导、上下文溢出分类和
  恢复；
- `memory-content-store` 中不可变的内容寻址 `artifact` 值
  和 `file-content-store`、`artifact://` 定位器和检索指南，
  超大工具产量和耐用`artifact-event`的溢出政策
  参考文献；
- 协议拥有的 `context-controller` 接缝（`ailh-agent-protocol`）和
  `context-governor` 围绕模型请求准备、响应观察进行集成，
  溢出恢复和工具输出预测。

M11 集中式工具执行并添加了沙箱/并发控制：

- 每 `execute-tool-call` 一个受保护的执行管道 (`pipeline.lisp`)：
  预执行瀑布钩子、单调拒绝防护、失败关闭沙箱
  决议、一次性批准（`:ask`/`:never`）、深度复制冻结论证
  具有确定性摘要的快照、超时/重试/取消包装器、
  输出验证/内容投影和确定性指标；
- 扩展`tool-definition`元数据：输出类型/验证器、内容
  投影仪、超时、主机模式、并发安全和副作用标志，以及
  模式元数据保留在工具模式快照中；
- `sandbox-policy`（`:read-only`、`:workspace-write`、`:danger-full-access`）
  具有规范的工作空间/额外的根和`sandbox-backend`协议；
  尽力而为 macOS Seatbelt、Linux bwrap/Landlock 和 Windows 限制令牌
  报告 `:full`/`:partial`/`:none` 执行并失败关闭的后端
  当不可用时；
- 使用沙箱将`tool-execution-context`移动到`execution-context.lisp`
  策略/后端/执行、取消令牌和超时字段；一个
  `tool-cancellation-requested-p` 通用桥接代理取消令牌；
- 可取消/超时限制的流程执行，具有流程树清理和
  沙盒命令包装在 `boundaries.lisp` 中，加上显式的
  副作用处理程序失败时的`tool-outcome-unknown`语义；
- 耐用`tool-guard-event`、`sandbox-event`和许可`outcome`
  具有安全序列化的审计字段；代理循环并行调度
  具有确定性事件/结果顺序的连续 `:parallel-safe` 工具调用
  和一个`parallel-tool-execution-p`控制。

M12升级了LLM流媒体和失败合约：
- 提供商中立的内容块（`text-block`、`reasoning-block`、
  `image-block`、`file-block`、`tool-call-block`) 进行助理
  带有派生文本内容和工具调用的消息；
- 封闭的 v2 流块（`block-start`、`block-end`、`text-delta`）
  块索引，`reasoning-delta`，`tool-call-delta`，`usage-event`，以及
  终端 `stream-finish` 具有关闭完成原因以及可选错误）和
  可选的边界/时序元数据（`stream-event-index`，
  `stream-event-elapsed-seconds`);
- `stream-block-assembler`和`assistant-stream-accumulator`组装
  块、工具调用参数增量、用法、最终状态、原始事件和
  确定性地计时； `collect-llm-stream-accumulator`且兼容
  `collect-llm-stream`；
- 旧版到 v2 流适配器（`legacy-stream-v2-adapter`，
  `provider-stream-v2`) 加`cancellable-llm-stream`, `llm-stream-cancel`,
  和`llm-cancellation-requested-p`取消传播；
- `kind`、`code`、`request-id`、`message`的结构化提供商故障，
  `status-code`、`retry-after`，加上 `llm-stream-cancelled`；耐用
  会话条件元数据保留提供者失败字段；
- 请求冷冻/消化（`freeze-completion-request`，
  `completion-request-digest`) 和单次尝试 v2 流式处理助手
  (`stream-v2-once-with-context`);
- 扩展的假提供商场景（部分断开、停滞、空响应、
  格式错误的数据、结构化溢出/速率限制错误、工具调用增量、
  取消后）和对 v2 块/事件的无损记录/重放支持，
  时序、结构化错误和部分流故障。

它故意**不**尚未实现具体的 LLM HTTP 提供程序适配器，
超越尽力进程包装器、SQLite/FTS 的生产操作系统沙箱
存储、压缩、跨进程文件锁定/并发、基于LLM
压缩摘要，或工件垃圾收集/加密。

M13 添加了具体的提供者适配器和外部凭证解析
`ailh-providers`：

- DeepSeek Messages（与 Anthropic 兼容）和与 OpenAI 兼容的聊天
  HTTP/SSE 适配器将线路有效负载转换为
  提供商中立的完成和 v2 流协议；
- 凭证引用和环境/内存凭证提供者
  每次操作解析、秘密编辑、原始秘密拒绝和安全
  配置摘要/诊断；
- 带有标准输入配置、私有临时变量的独立的curl子进程HTTP传输
  目录、空闲/总超时、协作取消和结构化
  传输错误映射；
- 通过以下方式进行声明性提供程序配置和上下文安装/选择
  提供商注册表、咨询模型功能目录、归因标头、
  并编辑了提供者诊断；
- 模拟服务器 HTTP/SSE 测试和自跳过的密钥门控实时 E2E 测试
  没有凭据。

M14 将插件内核演变为服务/范围/效果内核：

- 可逆 `effect` 处理器，具有幂等处理、故障捕获功能，
和逆序聚合（`effects.lisp`）；
- 具有继承/覆盖、同级的分层`scope`贡献
  隔离、LIFO 子/效果处理和动态插件绑定
  (`scopes.lisp`);
- 具有显式依赖关系的命名`service-registry`定义，注入
  映射、工厂/值定义、单例/瞬态分辨率、周期和
  可逆注册（`services.lisp`）；
- 输入 `runtime-event`/`event-context` 和 `event-registry`
  `:emit`/`:waterfall`/`:parallel`/`:serial`/`:bail`模式，优先级，一次
  听众、范围资格和孤立的错误（`typed-events.lisp`，
  `kernel-events.lisp`);
- 范围工具/提供者/技能/提示注册表和范围代理/子代理工具
  注册表，具有每个子代理运行的新子范围；
- 每个插件范围与生命周期助手（`plugin-register-effect`，
  `plugin-contribute`、`plugin-provide-service`、`plugin-listen-event`）
  停止/卸载/启动失败时自动处理；
- 事务卸载/替换，在突变、上下文之前进行验证
  快照恢复、旧插件重启回滚、诊断等
  `plugin-transaction`审核记录（`kernel.lisp`、`dynamic.lisp`）；
- 具有优先级、模式/类型的分层配置（`layered-config.lisp`）
  验证、默认/必需的密钥、有效/架构转储/渲染器，以及
  内核启动诊断；
- 控制平面配置、服务和事务自省 (`control`)。

M15 在 `ailh-orchestration` 中发展了编排（现在取决于
`ailh-session`）并向代理添加通用持久扩展事件
事件模型/会话编解码器：

- 分层技能目录（`skill-catalog.lisp`），包含项目/本地/用户/捆绑
  发现优先级、出处、范围解析、持久取代
  目录指令消息、可见性失效和惰性 `:skill`
  加载工具/执行器；
- 具有完整 RFC-0003 任务生命周期的持久任务 DAG (`task.lisp`)
  (`:created`/`:queued`/`:assigned`/`:running`/`:waiting`/`:paused`/
  `:completed`/`:failed`/`:cancelled`/`:blocked`，旧版`:pending`/
  `:in-progress` 保留），严格的过渡/终端状态执行，
  `task-result`/结构化错误，输入/指定代理/父/预算/截止日期
  元数据、`blockedBy` 验证/周期、所有者 ID、咨询写入范围、
  比较并设置修订、确定性预测/重播以及
  `:task_create`/`:task_update`/`:task_query`工具；
- 规划/背景原语（`planning.lisp`）：持久的待办事项写入
  事件/工具、软计划模式和 `:exit_plan` 工具、同一会话目标
  延续，具有注册/已解决生命周期事件的后台作业主机，
  有界输出环、一次性/循环计划和作业工具；
- 托管子代理运行时（`subagent-runtime.lisp`）：命名提供者注册表，
  本地生成/分叉提供者和适配器泛型、异步句柄、持久
  子会话所有权、通过 `session-fork` 分叉历史记录、容量/深度
  限制、名称/会话 ID 查找、消息传递/中断/等待/取消、结构化
儿童成绩；
- 持久的工作流程（`workflow-definition.lisp`/`workflow-run.lisp`）：
  扩展事件运行/步骤记录、结构化输出解析器、取消
  代币、批准边界和预计下一个的`resume-workflow`
  未完成的步骤。

M16 添加了 UI 中立的控制协议、无头 CLI/配置文件启动器和
支持协议的 Emacs 适配器：

- 具有安全线数据验证功能的版本化 S 表达式控制包络，
  reader-eval 禁用解码、本地承载令牌身份验证、结构化错误
  响应、能力发现和请求/响应验证
  (`protocol.lisp`);
- `control-host` 托管控制平面注册表，持久的会话后端，
  上下文，异步代理运行，带光标的有序有界事件环
  关注/重新连接/重新同步、轮询订阅、快照、会话生命周期、
  代理生命周期/提示/引导/跟进/取消、批准/问题往返、
  诊断和协议调度 (`host.lisp`)；
- 具有本地身份验证的行分隔 stdio 和环回 TCP (`127.0.0.1`) 传输
  和格式错误的请求处理（`transport.lisp`）；
- 协议支持的 Emacs 快照/事件/批准缓冲区和提示流程
  保留旧版 SLY/SLIME 检查命令作为兼容性适配器；
- 独立的`ailh-cli`系统，带有安全的无头配置文件、插件/
  提供程序/会话设置、一次性/交互式运行、会话/配置/架构/
  诊断命令、退出代码、stdio `serve` 模式和可执行包装器
  `scripts/ailisp-harness`。

M17在`ailh-integrations`中添加了外部集成支持：

- MCP stdio 和 Streamable HTTP (JSON/SSE) 客户端，具有初始化版本
  协商、分页工具/资源发现、JSON 模式子集验证、
  取消/超时的请求、有限的结果大小和键入的条件；
- MCP 管理器配置，带有工具允许/拒绝过滤器、急切/延迟加载、
  资源工具、服务器指令提示部分、管道安装工具、
  以及每台服务器的确定性诊断；
- LSP stdio Content-Length 客户端和管理器公开定义，
  引用、文档/工作区符号和拉取诊断受到保护
  具有工作空间根路径包含的导航工具；
- 确定性模拟 MCP/LSP 服务器和 FiveAM 集成测试涵盖
  stdio/HTTP/SSE、过滤/延迟加载、路径拒绝、批准/防护、
  超时/取消，以及持久的 M10 溢出重播。

M25.4用MCP提示模板、资源扩展了同一系统
订阅/通知、启发、采样、根和 OAuth 持有者/
客户端凭证/刷新授权；并通过 LSP 文档同步，
通过受保护的编辑管道进行格式化、重命名和代码操作工具。参见
“高级 LSP/MCP 功能 (M25.4)”如下。 M25.5 增加了提供商能力
目录字段/提供者目录、顺序模型路由/回退、
单用户环回控制客户端和 OTLP 跟踪/指标导出器
会议活动；请参阅“提供商能力目录、模型路由、远程客户端、
和遥测（M25.5）”见下文。

M18 添加了可观察性、质量门和分布强化，无需
创建一个新的运行时层：

- 内核中的运行时版本元数据 (`version.lisp`) 和根`VERSION`
  文件；
- 结构化控制/提供者错误代码参考 (`errors.lisp`) 和新的
  控制主机检查方法`:session/projection`、`:session/search`、
  `:errors`、`:inspect/error-codes`、`:diagnostics/report`；
- CLI 命令`sessions projection/search`、`errors`、`diagnostics report` 和
  `export otlp`，版本输出带有release后缀；
- 具有可选 OTLP/HTTP JSON 的独立 `ailh-observability` 系统
  使用注入的HTTP传输或curl后备的日志导出器（`otlp.lisp`）；
- 确定性的承诺会话/记录的提供商固定装置和
  `:ailh-hardening` FiveAM 套件涵盖重放/故障矩阵，
  预测/搜索/诊断、OTLP 有效负载/导出和 CLI 浮出水面
  命令；
- 可重复的构建/发布工具（`scripts/build-executable.sh`，
  `scripts/build-release.sh`, `scripts/check-release.sh`)，确定性
  综合基准 (`scripts/bench.sh`)，SBCL `sb-cover` LCOV
  覆盖范围门 (`scripts/check-coverage.sh`) 和双语自述文件
  一致性检查（`scripts/check-docs.sh`），全部由
  `scripts/check.sh`。

M19 添加了默认的运行时汇编层和 Profile v2，以便正常的 CLI/控制
代理使用配置的工具、MCP/LSP 集成和上下文治理：

- 经过验证的新`ailh-runtime` ASDF 系统 (`src/control/runtime/`)
  `runtime-configuration`、`runtime-config-from-profile-plist`、
  `runtime-config-schema`、`runtime-config-effective-plist`、`runtime`、
  `make-runtime`、`runtime-create-agent`、`runtime-make-agent-factory`、
  `runtime-close`、`runtime-effective-config`、`runtime-diagnostics`；
- 工作区根目录/目录/指令的配置文件 v2 密钥，附加
  只读根、沙箱模式/审批策略/网络策略、MCP/LSP服务器
  定义、技能目录、启用/禁用工具和嵌套 `:context`
  令牌预算/压缩/溢出/工件设置；
- 运行时上下文连接：提示注册表、工作区指令加载器、令牌
  仪表预算、压缩/溢出策略、内容存储、工具注册表/执行器
  具有沙箱策略、技能注册表和自动启动的 MCP/LSP 管理器
  每个服务器启动错误隔离和拆卸；
- 控制主机工厂切换以实现持久会话句柄/事件日志/挂钩，
  以及从组装的运行时创建的 CLI `run`/`chat`/`serve` 代理
  空工具注册表/执行器；运行时上下文键公开注册表并
  插件工具贡献的执行者；
- 有效的配置/架构/诊断 CLI 集成和
  `:ailh-runtime-m19` FiveAM 套件涵盖配置文件验证/编辑，
  模拟 MCP 工具循环、插件式工具贡献、工作区说明、
  上下文策略、格式错误的服务器隔离、LSP 工具和工具过滤器。

M20添加了默认的内置工具包和受保护的执行表面
运行时程序集：

- 新的`ailh-builtins` ASDF 系统（`src/control/builtins/`），包含目录
  仅由`make-runtime`注册的内置工具定义和处理程序：
  文件系统（`read`、`write`、`edit`、`apply_patch`、`glob`、`grep`）、进程
  (`bash`)、网络(`web_fetch`、`web_search`)、互动(`ask_user_question`)、
  和工件检索（`read_artifact`）；
- 文件系统包含和有界输出助手：词法路径规范化，
  规范权限/沙箱授权，符号链接安全 lstat 目录
  遍历、行/字节限制读取、安全父目录创建、文字
  和小子集正则表达式搜索，以及 glob `**` 匹配；
- 通过现有的 `run-tool-process` 保护一次性 shell 执行
  与干净的显式环境、工作目录包含的边界，
  超时/取消、进程树清理、沙箱包装和有界
  标准输出/标准错误；
- Web 配置/策略和传输接缝：Profile v2 `:web` 选项
  启用/域允许拒绝/专用网络/重定向/字节/超时/搜索
  后端设置，可注入 `web-transport` 用于测试，curl 后备，
  不受信任的外部内容包装，以及通过环境进行 Tavilly 搜索
  凭证参考（无硬编码密钥）；
- 控制主机问题钩子往返`ask_user_question`
  （`question.requested`/`question.answered`，超时和运行取消），以及
  用于 M10 溢出工具输出的工件检索工具；
- 工具风险/批准默认值（`read`/`web`/交互性低；编辑中等；
  `bash` 高要求批准），启用/禁用过滤，权限/沙箱
  审计事件、执行器指标和 `:ailh-builtins-m20` FiveAM
  套件包括确定性 MCP/web/shell 定量参考和重播/
  否认路径。

M21 添加了流媒体、交互式终端表面和实时控制事件
现有的运行时、工具、控制主机和会话模型：

- 代理`:tool-event`钩和通用`agent-compact-context`接缝；
- 控制主机助手/工具/步骤/转动/使用/状态事件桥接
  有界有序游标/重新同步环，具有附加协议 v1 功能；
- `ailh-cli` 流渲染器，批准/问题处理，合作
  Ctrl-C 状态，权限覆盖运行时重建，默认斜线命令，
  和 ANSI TUI 立面；
- UI 中立的人类命令注册表 (`src/control/human-command.lisp`)
  目标会话中持久的 `:human-command` 扩展事件。

M22 添加了无头自动化、会话生命周期 UX、上下文/模型可见性、
和有界文本附件：

- 版本化 NDJSON 渲染器（`cli-json-renderer` 和 `src/cli/json.lisp`）
  发出 `ailisp-harness.run.event` v1 信封和 `cli.error` 事件；
- 会话元数据更新/导出/分叉/重播控制方法、标题/沿袭
  摘要/详细信息，`src/session/export.lisp` 转录 JSON/Markdown
  事件日志来源，以及 `sessions` 更新/分叉/导出/重播/挑选 CLI plus
  `chat --pick-session`；
- `agent-context-report` 通用和 `runtime-model-report` /
`runtime-prompt-report` 诊断驱动 `context`/`model` CLI 命令
  和 `/context`/`/model` 斜杠命令；
- 提供者模型能力配置规范化，通用提供者默认值
  方法，以及 OpenAI 兼容的`:reasoning-effort`验证/请求/摘要；
- 有界 UTF-8 `@path`/`--attach` 摄取、`attachment.ingested` 事件、
  带注释的提示块和确定性 `@` 文件完成
  （`src/control/services/attachments.lisp`，由 CLI 重新导出）。

M23将现有的普通模型和CLI编排能力产品化
无需添加新的编排引擎即可使用：

- `src/orchestration/product-runtime.lisp` 和专注
  `product-*-tools.lisp`模块（加上`product-tools.lisp`注册）
  包装现有的技能目录、计划/目标/工作、任务 DAG、工作流程和
  `orchestration-runtime` 和每个会话中的托管子代理组件
  `orchestration-session-state`，通过注册28个模型工具
  标准工具注册表/执行器/权限管道（`skill`；
  `todo_write`/`plan_enter`/`exit_plan_mode`/目标； `task_*`； `job_*`；
  `subagent_*`； `workflow_*`);
- 运行时程序集构建分层技能目录（用户/工作空间/项目/
  profile），加载安全的`workflow.sexp`描述符，创建托管
  子代理管理器，将技能目录注入组装的代理中，以及
  在内核上下文中安装编排运行时；
- 控制主机公开 `:orchestration` 会话投影/细节、运行时
  快照报告、附加方法/功能和 `:orchestration.updated`
  事件； CLI 添加了 `orchestration`、`skills` 和 `workflows` 命令
  编排斜线命令； TUI 状态/渲染表面计划/目标/todos/
  任务/工作/子代理/工作流程。

M24 添加了配置文件/插件操作，但没有扩展内核职责：

- `ailh-management` (`src/control/management/`) 拥有分层安全配置文件
  成分（`compose-profile`、`:extends`/`:patches`，已发货
  `headless`/`tui`/`serve`组合物、来源层、深度合并
  `:context`/`:web`，转储/架构/默认配置）；
- 本地插件商店管理（`plugin-store`，事务性
  安装/删除/为什么/doctor/重新加载/重新启动）和 CLI `plugin` 命令；
- 运行时捆绑门控（内置`:bundles`/`:disabled-bundles`，
  指令、编排、MCP、LSP）、组合健康报告和手册
  技能/MCP/LSP重新加载/回滚助手（`runtime-reload-*`，
  `runtime-reload-all`、`management-health-report`、CLI `health`/`reload`)；
- 分发强化：签入 CI 工作流程、发布清单发布
  源自内核版本元数据和 M24 用户/配置文件/插件文档。

M25.1在M16控制主机上增加了外部协议适配器，无需
更改内核或默认运行时/TUI 路径：

- 带 JSON/控制线的新 `ailh-protocols` 系统 (`src/control/protocols/`)
  转换、JSON-RPC 2.0 编解码器/错误映射/最小客户端，以及
  `control-adapter` 验证内部控制主机调用；
- ACP stdio 服务器（`initialize`、`session/new`、`session/load`、`session/prompt`
流式翻译，`session/cancel`，审批权限桥）；
- SDK JSON-RPC stdio 端点（`initialize`、`ping`、`shutdown`、`control/call`、
  直接控制方法调度）和 CLI `serve [control|acp|sdk]`。

M25.2 添加了有界多模式附件，无需更改内核或
绕过工具/安全管道：

- 新的`ailh-attachments`系统（`src/session/attachments/`）与base64/digest
  助手、PNG/JPEG/GIF/WebP 媒体嗅探、不可变 `attachment` 记录、
  有界内存/文件支持 `attachment-store`，以及图像/文件块
  嵌入有界 base64 `:data` 的适配器；
- LLM用户消息接受有序的文本/图像/文件内容块；会议
  序列化、记录/假提供者和请求摘要保留内联
  附件数据；
- DeepSeek 用户有效负载编码文本/图像/文档块（`source` base64 或
  URL）和 OpenAI 兼容的用户负载编码 `text`/`image_url`/`file`
  部分（数据 URI 或文本文件后备）； RFC-0002 块扩展添加了
  DeepSeek 文档/拒绝/不可信/JSON 文本映射和失败关闭
  音频/视频拒绝，加上 OpenAI 兼容的文档/文件和
  `input_audio` 映射、拒绝响应解析和失败关闭
  视频/音频无数据拒绝；
- 运行时/配置文件附件边界和存储注入（`runtime-attachment-store`），
  effective-config/schema/diagnostics reporting，内置保护`read_image`，
  CLI `--image`/`--file` 摄取`attachment.ingested` 事件，以及
  控制`:agent/prompt :content-blocks`支持。

M25.3 在现有工具管道上添加了高级执行服务：

- 经过验证的新`ailh-execution-adapters`系统（`src/tools/execution-adapters/`）
  终端/run_code/worktree 配置、可执行文件发现、持久 PTY/管道
  终端管理器、具有每个代理活动工作区状态的 git worktree 管理器、
  浏览器/计算机使用的适配器协议，以及`advanced-execution`门面；
- 用于终端会话的内置工具（`src/control/builtins/advanced.lisp`），
  沙盒外部 `run_code`、浏览器/计算机适配器操作和工作树
  创建/进入/退出/列表/删除；
- 运行时配置文件键 `:terminal`、`:run-code`、`:worktrees`、运行时
  `:execution` 注入/浏览器/计算机适配器，`:execution` 报告
  有效的配置/架构/诊断和活动工作树工作空间解析
  对于文件系统/图像/bash/终端/run_code 工具；
- 所有高级工具都经过权限、批准、失败关闭沙箱，
  审计观察员、超时/取消和 M10 溢出/工件预测。

## 分层视图
```text
  ┌─────────────────────────────────────────────┐
  │ Control protocol, CLI/TUI, Emacs (M7/M16/M22)│
  │  versioned host · cursor events · snapshots │
  │  live stream/tool events · human commands   │
  │  orchestration projections/tools/CLI (M23)  │
  │  profile composition · plugin store (M24)   │
  │  bundles · health/reload · CI/release (M24) │
  │  ACP / SDK JSON-RPC stdio adapters (M25.1)  │
  │  projections/search · error codes/diagnostics│
  │  approvals/questions · stdio/socket · CLI/TUI│
  │  protocol-backed/legacy Emacs buffers       │
  ├─────────────────────────────────────────────┤
  │ Default runtime assembly (M19)               │
  │  profile v2 · runtime-config · agent factory │
  │  prompt/instructions · token/compaction/spill│
  │  tool registry/executor · MCP/LSP managers   │
  │  bounded attachment store (M25.2)            │
  │  advanced execution services (M25.3)         │
  ├─────────────────────────────────────────────┤
  │ Built-in tool catalog (M20)                 │
  │  fs · image · bash · advanced · web/ask     │
  ├─────────────────────────────────────────────┤
  │ Observability & distribution (M18)          │
  │  OTLP/HTTP JSON log exporter · version info │
  │  benchmarks · coverage gate · reproducible  │
  │  archive and standalone SBCL executable     │
  ├─────────────────────────────────────────────┤
  │ Orchestration (implemented M6, M15)         │
  │  catalog · tasks · planning/jobs · workflows│
  │  managed/fork subagents · durable runs      │
  ├─────────────────────────────────────────────┤
  │ External integrations (implemented M17)      │
  │  MCP stdio/HTTP client · manager · filters  │
  │  LSP navigation client · guarded tools      │
  │  resources/instructions · bounded payloads  │
  ├─────────────────────────────────────────────┤
  │ Context governance (implemented M10)         │
  │  prompt sections · instructions · token meter│
  │  compaction · artifacts/spill · governor     │
  ├─────────────────────────────────────────────┤
  │ Session persistence & replay (implemented M5,  │
  │  extended M8–M9)                                │
  │  durable handles · generations · journal        │
  │  projections · query · fixtures · replay        │
  ├─────────────────────────────────────────────┤
  │ Agent Runtime (implemented M3, refactored M8)│
  │  event log · state machine · hooks · controls│
  │  conversations · trace projections · retries │
  ├─────────────────────────────────────────────┤
  │ Tools (implemented M3–M4, refactored M11)    │
  │  definitions · registry · executor          │
  │  pipeline · hooks · guards · sandbox        │
  │  permissions · approval · boundaries        │
  ├─────────────────────────────────────────────┤
  │ LLM Provider abstraction (M2, refactored M12)│
  │  messages/blocks · v2 streams · accumulator │
  │  provider protocol · registry · retry · fake│
  │  structured errors · cancellation · replay  │
  ├─────────────────────────────────────────────┤
  │ Plugin Kernel (implemented M0–M1, M14)       │
  │  registry · lifecycle · config · events     │
  │  effects · scopes · services · typed events │
  │  layered config · transactions · loader     │
  │  diagnostics · introspection · context    │
  └─────────────────────────────────────────────┘
        Plugins extend the kernel and future layers
```
内核是基础：它必须保持独立于任何特定的
能力。依赖方向严格是单向的：`config`、`json`，以及
`ir` 仅取决于内核，`transport` 取决于内核，`json`，
`tools` 取决于 `ir`。 `runtime`中的配置消费者，
`providers`、`builtins`、`execution-adapters`、`integrations`、`attachments` 和
`management`依赖于`config`，绝不相反。 `execution-core` 是
内核/平台/安全之上及以下的执行域基础
`execution-adapters`、`tools`、`orchestration`、`runtime`； `agent-lifecycle`
构建于 `agent`、`ir`、`llm`、`session` 和 `persistence` 并由
顶级`runtime`组件。 `llm` 和 `providers` 取决于 `ir`（提供商还依赖于
`json`、`transport` 和 `llm`），但从未在 `tools` 上。 `agent` 建立在 `tools` 的基础上，
`llm`，以及传输取消协议。 `context`、`session`、
`orchestration`、`control`、`protocols`、`integrations`、`builtins`、以及
`observability` 是高于这些基础的消费者（控制也取决于
视察会议；上下文通过代理控制器接缝集成
而不是代理，具体取决于上下文）。未来的接口构建在
这些层（或作为插件提供）从来不在内核内部。

## 源码布局与 ASDF 系统

每个能力系统都在仓库根目录有独立的 `ailh-capability.asd` 定义。`src/` 下的
源码按系统组织：主包文件直接位于 `src/capability/`，子包放在对应子目录中。
`ailh.asd` 定义产品入口（`ailh`），并加载兄弟系统定义。
源文件保持在 1000 行以内，package 定义保持在 600 行以内；更大的模块会拆分为
同 package 的伴随文件，并登记到所属 `.asd` 系统。

系统名和包名统一采用带 `ailh-` 前缀的 lowercase kebab-case（例如 `ailh-execution-core`、
`ailh-execution-adapters`、`ailh-agent-lifecycle`、`ailh-event-registry`、
`ailh-llm-providers`），使源码目录、ASDF system 和 package 保持对齐。

| System | 路径 | 职责 |
| --- | --- | --- |
| `ailh-kernel` | `src/kernel/` | 可注入 platform 原语与主机运行时适配器（`src/kernel/platform/`）及核心插件内核：生命周期、effects/scopes、services、typed events、layered config、事务、introspection、loader |
| `ailh-foundation` | `src/foundation/` | 配置（`config/`）、事件注册表（`event-registry/`）、JSON（`json/`）、IR（`ir/`）、transport 与 socket 适配器（`transport/`）与遥测（`telemetry/`） |
| `ailh-llm` | `src/llm/` | 提供方无关的模型网关、内容块、流式、路由、重试和具体 provider（`providers/`） |
| `ailh-execution` | `src/execution/` | 安全管理器与能力（`security/`）、执行后端协议、profile、用量账本、隔离/配额计划、容器/远程边界（`execution-core/`） |
| `ailh-tools` | `src/tools/` | 工具契约、权限、审批、sandbox 策略/后端、受保护执行管线，以及执行适配器（`execution-adapters/`） |
| `ailh-agent` | `src/agent/` | 事件溯源 Agent 运行时、hooks、controls、turn/step 状态机、trace 和上下文治理（`context/`）；实现 `ailh-agent-protocol` |
| `ailh-agent-protocol` | `src/agent/protocol/` | 与 provider、session、control 无关的 Agent 运行时协议：运行状态/转换、context hook、事件查询、工具分发、生命周期观测和运行入口；位于 `ailh-agent` ASDF 系统内的 package 边界 |
| `ailh-agent-codec` | `src/agent/codec/` | 所属领域共享 payload codec 以及注册到 `ailh-event-registry` 的 descriptor 驱动 session 事件/日志 codec；位于 `ailh-agent` ASDF 系统内的 package 边界 |
| `ailh-session` | `src/session/` | 会话快照、存储、持久句柄/后端、迁移、投影、回放、附件（`attachments/`）和持久化/恢复（`persistence/`）；基于已注册事件 codec 的公开 session 错误边界 |
| `ailh-agent-lifecycle` | `src/agent-lifecycle/` | Agent 定义/实例/运行生命周期、注册表、中间件、调度器、管理器和检查点恢复 |
| `ailh-orchestration` | `src/orchestration/` | 技能目录、持久任务图、调度、handoff、supervisor、角色分组、blackboard、协作、工作流和子代理 |
| `ailh-integrations` | `src/integrations/` | MCP stdio/HTTP 客户端与管理器、LSP 客户端/管理器，以及受保护的集成工具 |
| `ailh-control` | `src/control/` | 内置工具（`builtins/`）、默认 runtime（`runtime/`）、管理（`management/`）、控制面（`host-services/`）、应用服务（`services/`）、协议适配器（`protocols/`）和可观测性（`observability/`） |
| `ailh-cli` | `src/cli/` | 无头 CLI、TUI/REPL、流式渲染器、命令处理器和传输层 |
| `ailh-product` | 全部能力系统 | 依赖上述能力系统的完整产品聚合系统 |
| `ailh-tests` | `t/` | 按模块组织的 FiveAM 测试、共享测试支持、property/portability/stress 套件和确定性 fixture；依赖 `ailh-product`、`ailh-plugin-example` 与 FiveAM |
| `ailh-plugin-example` | `plugins/example/` | 隔离的示例插件 |
| `emacs/ailisp-harness.el` | `emacs/` | 协议驱动的 Emacs 检查、快照/事件/审批缓冲区（非 ASDF 系统） |
| `scripts/ailisp-harness` | `scripts/` | `ailh-cli:cli-main` 的可执行 shell/ASDF 包装器 |
| `scripts/*` | `scripts/` | benchmark、覆盖率门禁、可复现 archive/executable 构建、release smoke 和 `check.sh` 编排 |


核心系统内部的加载顺序是串行的：

1. `package.lisp` — 导出公共内核 API。
2. `version.lisp` — 运行时版本/发布元数据和运行时信息。
3. `protocol.lisp` — 插件、观察者和配置的通用函数。
4. `conditions.lisp` — 条件层次结构（包括 M14 条件）。
5. `error-policy.lisp` — 带显式 restart 的最佳努力清理/取值宏。
6. `context.lisp` — `context` 和访问器函数。
7. `diagnostics.lisp` — 上下文注入的诊断接收器。
8. `effects.lisp` — `effect` 可逆处理器。
9. `scopes.lisp` — `scope` 贡献、生命周期、插件绑定。
10. `events.lisp` — `lifecycle-event` 和 `recording-observer`。
11. `config.lisp` — 插件配置规范和验证。
12. `layered-config.lisp` — 分层配置、模式、有效配置、
转储和渲染器。
13. `services.lisp` — `service-registry` 定义和解析。
14. `typed-events.lisp` — 类型化事件注册、上下文和调度模式。
15. `versions.lisp`——版本解析、比较、需求验证。
16. `plugin.lisp` — `plugin` 基类和初始化验证。
17. `kernel.lisp` — `kernel`，根范围，服务，事件，配置，
    注册表、依赖关系解析、生命周期和事务。
18. `kernel-events.lisp` — 内核类型事件注册/调度助手。
19. `dynamic.lisp` — 事务性单插件启动/停止、卸载、替换。
20. `introspection.lisp` — 插件信息、内核快照、描述函数。
21. `loader.lisp` — 描述符、目录、发现和 ASDF 加载。

`ailh-platform` 内的加载顺序是串行的：

1. `package.lisp` — 导出平台条件、时钟/截止日期/锁/原子/
   取消/线程/调度/进程 API、运行时适配器协议与主机辅助接口。
2. `conditions.lisp` — `platform-error`、超时、取消、不可用与
   无效参数条件。
3. `runtime-adapter.lisp` — `runtime-adapter` 协议、动态
   `*runtime-adapter*`、`with-runtime-adapter` 与主机辅助函数
   （UTF-8 转换、有限数检查、环境变量/命令行/路径辅助、进程与文件
   描述符辅助、中断处理器与镜像保存）。
4. `native-runtime.lisp` — 原生 SBCL 适配器；平台源码中唯一允许引用
   `sb-ext`、`sb-sys`、`sb-posix`、`sb-thread`、`sb-unix` 的文件，
   实现超时、互斥锁/线程、进程启动与控制、POSIX 信号、文件同步/
   目录/元数据、流描述符、中断处理器与镜像保存。
5. `fake-runtime.lisp` — 记录操作并支持按操作覆盖的 mock 运行时适配器，
   用于确定性测试。
6. `protocol.lisp` — `platform`、`clock`、原语类与通用操作协议。
7. `clock.lisp` — `deadline`、截止时间计算与时钟/睡眠/超时便捷入口。
8. `native.lisp` — 原生平台实现，将主机操作委托给当前运行时适配器：
   时钟、超时、互斥/原子、工作线程、进程 kill/alive、文件同步/目录/
   元数据操作。
9. `fake.lisp` — 确定性 fake 时钟/平台、记录的睡眠、同步 fake 工作线程、
   fake 锁/原子/文件委托操作。
10. `scheduler.lisp` — `scheduler-task`、原生工作线程调度器与具有等待/
    停止语义的手动 FIFO 调度器 fixture。
11. `cancellation.lisp` — 由平台原子/锁原语支持的线程安全
    `cancellation-token`。
12. `platform.lisp` — 默认原生平台绑定、动态 `*current-platform*`、
    `with-platform`、锁/原子/调度/线程便捷包装。

`ailh-event-registry`内的加载顺序是串行的：

1. `package.lisp` — 导出 event-envelope/描述符/处理程序类、条件、注册表、
   编解码器、向上转换和调度 API。
2. `conditions.lisp` — 注册表、未知类型、无效版本、重复注册、版本冲突和
   无效 envelope 条件。
3. `envelope.lisp` — 领域无关的 `event-envelope` 值对象、校验、metadata
   检查和构造函数。
4. `registry.lisp` — `event-descriptor`、`event-handler`、`event-registry`、
   描述符/upcaster/处理程序注册，版本化编码/解码、envelope codec、向上转型、
   优先级/回退调度和确定性内省。

`ailh-config`内的加载顺序是串行的：

1. `package.lisp` — 导出模式注册表类/访问器、条件、
   验证/规范化 API 和转储助手。
2. `conditions.lisp` — `config-error`，无效的域/字段/配置
   条件。
3. `schema.lisp` — `config-field`、`config-domain`、`config-schema-registry`、
   注册/继承，边界/类型/枚举/标准化器/秘密元数据，
   验证、有效值和模式/字段转储。
4. `domains.lisp` — 配置文件、运行时、提供者的规范域注册表，
   Web、执行、附件、MCP、LSP、上下文、功能和路由
配置。

`ailh-json`内的加载顺序是串行的：

1. `package.lisp` — 导出共享 JSON 值、条件、编解码器、转换、
   和模式验证 API。
2. `conditions.lisp` — JSON 解析和模式验证条件。
3. `codec.lisp` — JSON 对象/数组模型、解析器、编码器和访问器。
4. `conversion.lisp` — 键/值转换助手和有界 JSON 模式
   子集验证/cl 值标准化。

`ailh-transport` 内的加载顺序是串行的：

1. `package.lisp` — 导出共享传输条件、JSON-RPC 编解码器、
   进程/分帧辅助、TCP socket 适配器协议与 HTTP 传输 API。
2. `conditions.lisp` — `transport-error` 层次结构、JSON-RPC 条件与
   HTTP 传输/配置条件。
3. `socket-adapter.lisp` — `socket-adapter` 协议、`tcp-listener`/
   `tcp-connection` 包装、动态 `*socket-adapter*`、`with-socket-adapter`
   与回环 TCP listener/connection 门面。
4. `native-socket.lisp` — 原生 SBCL 适配器；源码中唯一允许引用
   `sb-bsd-sockets` 的文件，提供回环绑定/监听/接受/连接、socket 流、
   通过平台适配器的就绪轮询以及关闭操作。
5. `fake-socket.lisp` — 记录操作、支持注入内存流并按操作覆盖的 mock
   socket 适配器与 fake TCP 端点。
6. `json-rpc.lisp` — wire 数据转换、JSON-RPC 2.0 消息编解码器、行分帧
   辅助与最小客户端。
7. `process.lisp` — `transport-process`、绝对程序启动、取消/超时感知
   有界行与 Content-Length 分帧、进程树终止。
8. `http.lisp` — `http-request`/`http-response`/`http-transport`、
   验证、curl 配置转义、缓冲与流式 curl 传输及超时/取消清理。

`ailh-ir`内的加载顺序是串行的：

1. `package.lisp` — 导出共享 IR API。
2. `conditions.lisp` — 基本工具错误、无效工具调用/参数/定义条件。
3. `tool-schema.lisp` — `tool-call`, `tool-parameter`, `tool-definition`,
   并验证构造函数。

`ailh-tools`内的加载顺序是串行的：

1. `package.lisp` — 导入和重新导出共享 IR API，导出工具 API。
2. `protocol.lisp` — `execute-tool-call` 和 `request-tool-approval` 泛型。
3. `conditions.lisp` — 执行/注册/权限/沙箱条件。
4. `definition.lisp` — `validate-tool-arguments`，输出验证/投影。
5. `registry.lisp` — `tool-registry`。
6. `permissions.lisp` — `tool-permission`，验证、规范化。
7. `approval.lisp` — `approval-request`、`approval-hook`、批准者。
8. `execution-context.lisp` — `tool-execution-context`，沙盒/取消/
   超时字段，`tool-cancellation-requested-p`。
9. `sandbox.lisp` — `sandbox-policy`，授权，后端协议和
   尽力而为的操作系统后端。
10. `executor.lisp` — `tool-executor`，管道配置/访问器，
    许可/批准注册表、指标、强制执行 `execute-tool-call`。
11. `pipeline.lisp` — 集中保护的执行管道。
12. `boundaries.lisp` — 带沙箱的文件系统和进程边界助手，
    取消、超时和进程树清理。

`ailh-llm`内的加载顺序是串行的：

1. `package.lisp` — 导出公共LLM API。
2. `protocol.lisp` — 提供者、流、取消、v2 适配器和
   可重试泛型。
3. `conditions.lisp` — LLM/提供者/取消条件层次结构。
4. `blocks.lisp` — 文本/推理/图像/文件/工具调用内容块。
5. `model.lisp` — 消息/内容块、令牌使用、请求、响应、
基本流事件，请求冻结/摘要。
6. `stream-events.lisp` — 块开始/结束、推理/工具调用增量、用法
   事件、完成验证、事件类型。
7. `errors.lisp` — 结构化故障代码、状态映射、可重试性。
8. `provider.lisp` — `llm-provider` 基类和 `provider-registry`。
9. `stream.lisp` — 块汇编器，辅助流累加器，
   旧版到 v2 适配器、可取消流、收集器、默认值
   `provider-stream-v2`。
10. `retry.lisp` — 重试策略、超时助手和 `call-with-retry`。
11. `gateway-cost.lisp` — 模型定价与 token/成本计算辅助。
12. `gateway-context.lisp` — 模型网关类、请求上下文与安装辅助。
13. `gateway-middleware.lisp` — 模型中间件链与 `process-model-request`。
14. `client-support.lisp` — 底层 provider 调用、超时与流保护辅助。
15. `gateway.lisp` — 模型网关请求生命周期、路由/回退、能力验证、重试、计量与遥测内部实现。
16. `gateway-stream.lisp` — `gateway-llm-stream` 包装、流事件观察、取消与完成处理。
17. `gateway-api.lisp` — 公共网关 completion/stream/resolve/health/close API 与 routing-provider 方法。
18. `fake.lisp` — 确定性 `fake-provider` 和故障注入
    `fake-stream`。
19. `client.lisp` — 单次尝试助手 (`complete-once-with-context`,
    `stream-once-with-context`、`stream-v2-once-with-context`）和旧版重试
    帮助者（`complete-with-context`，`stream-with-context`）。
20. `recorded.lisp` — `recording-provider`、`replay-provider` 和直播
    用于确定性记录重放（包括部分流故障）的包装器
    和结构化的提供商元数据。

`ailh-agent-protocol`（`src/agent/protocol/`）内的加载顺序是串行的：

1. `package.lisp` — 导出协议条件、运行状态/转换 API、context hook 泛型函数、
   事件查询、工具分发、生命周期观测和运行入口。
2. `conditions.lisp` — `agent-runtime-error` 与
   `invalid-agent-runtime-transition`。
3. `state.lisp` — `agent-run-state`、阶段/转换表、校验和
   `agent-runtime-transition-state`。
4. `context.lisp` — `context-controller` 以及带默认透传/空行为的
   `agent-context-*` hook 泛型函数。
5. `events.lisp` — 运行时事件类型/序号访问器、查询泛型、确定性事件过滤和
   最新事件辅助函数。
6. `tools.lisp` — 工具定义查询、目录列表和受保护分发泛型函数。
7. `lifecycle.lisp` — 生命周期观测和运行时运行入口泛型。

`ailh-agent`内的加载顺序是串行的：

1. `protocol/` — `ailh-agent-protocol`，在 agent package 之前加载，使既有运行
   状态/context 符号可以原样导入并重新导出。
2. `package.lisp` — 导入并重新导出协议状态/context 符号，导出公共 agent API。
3. `conditions.lisp` — 代理/事件/日志条件层次结构。
4. `event.lisp` — `session-event` 类、验证、构造函数。
5. `event-governance.lisp` — 上下文治理事件（`compaction-event`、`artifact-event`、`instruction-event`、`extension-event`）。
6. `log.lisp` — `session-log`，追加/冻结/验证，注册
   模型消息投影处理程序和运行程序、恢复和对话
   投影。
7. `codec/` — `ailh-agent-codec`：共享 payload codec、已注册的内置 session
   事件编码器/解码器、版本/upcaster 接线，以及与现有 wire 格式兼容的
   session-log 形式。
8. `conversation.lisp` — `conversation`（独立或事件支持）。
9. `trace.lisp` — 步骤、事件到轨迹投影、`agent-trace-log`、日志重放。
10. `controls.lisp` — 平台取消令牌重新导出和收件箱队列
    超过平台锁。
11. `hooks.lisp` — `agent-hook-set` 和回调验证。
12. `agent.lisp` — `agent`、`make-agent`、控制助手、`agent-run-result`。
13. `state.lisp` — 具体的 `make-agent-run-state` 校验和基于协议转换的
    `%transition-run-state` 适配器。
14. `loop-steps.lisp` — 状态/事件助手，重试/权限/工具结果处理、
    模型/流请求步骤、协议 context hook/工具分发和并行批次。
15. `loop.lisp` — 引导/后续排水、轮流编排和 `run-agent`。
16. `runtime-protocol.lisp` — agent 对运行时事件查询、工具定义/分发、生命周期
    观测和 `agent-runtime-run` 的实现。

`ailh-agent-codec`（`src/agent/codec/`）内的加载顺序是串行的：

1. `package.lisp` — 导入 agent 事件类、LLM/tool payload 类型与事件注册表 API；
   导出 codec 条件、共享 payload codec 以及 descriptor 驱动的 session 事件/日志形式。
2. `conditions.lisp` — `event-codec-error`。
3. `payload.lisp` — session 快照与事件 codec 共用的 message/content block/tool/
   completion/stream/condition 编码器与解码器。
4. `event-codecs.lisp` — 23 个 session 事件编码器/解码器、
   `register-session-event-codecs`、支持版本/upcaster 的形式与 session-log
   codec；加载时向 `ailh-event-registry` 注册内置 descriptor。

`ailh-session`内的加载顺序是串行的：

1. `package.lisp` — 导出公共会话 API。
2. `conditions.lisp` — 会话/存储/处理/迁移/查询/条件条件。
3. `model.lisp` — `session`，id/元数据验证，访问器。
4. `checksum.lisp` — 规范的 S 表达式打印和校验和助手。
5. `serialization.lisp` — 基于共享 `ailh-agent-codec` payload codec 的旧快照
   S 表达式编码/解码。
6. `event-serialization.lisp` — 基于 `ailh-agent-codec` 事件/日志形式的公开
   session 错误边界，保持 `invalid-session-data` 语义与现有 wire 格式。
7. `replay.lisp` — 代理快照、重播、摘要、描述。
8. `store.lisp` — 存储泛型、内存/文件存储、上下文助手。
9. `migration.lisp`——存储格式版本，`session-generation`，迁移。
10. `persistence.lisp` — 后端接缝，`session-handle`，分叉/导入助手。
11. `projections.lisp` — 注册投影处理程序/运行程序以供工具使用，
    令牌使用情况和压缩状态。
12. `query.lisp` — 事件搜索和后端元数据/id 查询。
13. `memory-backend.lisp` — 内存中持久后端。
14. `file-backend.lisp` — 日志/生成文件后端，撕尾恢复。
15. `fixture.lisp` — 确定性会话装置和重播提供者帮助程序。

`ailh-context`内的加载顺序是串行的：

1. `package.lisp` — 导出公共上下文治理 API。
2. `conditions.lisp` — 上下文治理条件层次结构。
3. `util.lisp` — 规范摘要和 UTF-8 长度/截断助手。
4. `prompt.lisp` — `prompt-section`、注册表、通知、`prompt-snapshot`。
5. `instructions.lisp` — 工作区指令链加载、刷新和同步。
6. `token-meter.lisp` — `context-budget`，预算登记处，`token-meter`。
7. `artifacts.lisp` — `artifact`，内容存储、溢出政策和指导。
8. `compaction.lisp` — 压缩策略/结果、摘要、区域/修剪操作。
9. `governor.lisp` — 溢出分类和`context-governor`。

`ailh-orchestration`内的加载顺序是串行的：

1. `package.lisp` — 导出公共编排API。
2. `conditions.lisp` — 技能/目录/任务/计划/工作流程/子代理/运行时
   条件层次结构。
3. `util.lisp` — 列表/元数据/文件验证、安全数据/摘要助手，以及
   用于日志和句柄的持久扩展事件附加/投影助手。
4. `budget.lisp` — 分层资源预算、截止日期、收费/检查、
   和快照。
5. `agent-registry.lisp` — 版本化的不可变代理描述符和
   能力/任务发现。
6. `message.lisp` — 类型化编排消息和发布/订阅路由器。
7. `skill.lisp` — `skill`，注册、选择、渲染、描述符加载、
   上下文助手。
8. `skill-catalog.lisp` — 分层发现、出处、目录呈现、
   持久的取代注入、可见性失效、惰性`:skill`工具。
9. `task.lisp` — `task-record`，任务 DAG 存储、CAS 更新、预测、
   任务模型工具。
10. `planning.lisp` — 待办事项/工具，软计划模式/退出计划工具，
    同一会话目标、后台作业主机/时间表/工具。
11. `scheduler.lisp` — FIFO/优先级就绪任务波，有界并发，
    和任务图执行。
12. `handoff.lisp` — 委托上下文、切换状态机、路由和
    耐用的投影。
13. `supervisor.lisp` — 委托子项、深度/预算限制、持久状态、
    取消传播，并恢复。
14. `workflow-definition.lisp` — `workflow-step`/`workflow` 定义，
    注册表、提示模板、结果/运行类、预测。
15. `workflow-run.lisp` — 批准/取消，顺序步骤执行，
    结构化输出、持久运行/步骤事件、恢复。
16. `workflow-version-definition.lisp` — 不可变的`workflow-activity` DAG，
    `workflow-version` 哈希/注册表/固定。
17. `workflow-version-events.lisp` — 持久版本化工作流事件，
预测、批准和信号。
18. `workflow-version-activity.lisp` — 活动尝试执行、重试、
    超时、处理程序/代理/等待和输出解析。
19. `workflow-version-run.lisp` — DAG/分支/并行编排，
    补偿、等待/恢复和版本哈希强制。
20. `coordinator.lisp` — 任务/描述符/切换/调度器/主管
    协调和取消传播。
21. `subagent.lisp` — `subagent`，孤立的环境，预算执行者，
    同步结果，`run-subagent`，`run-subagent-tasks`。
22. `subagent-runtime.lisp` — 提供商注册表、本地生成/分叉提供商、
    异步 `managed-subagent` 句柄、管理器限制、持久会话、
    消息传递/中断/等待/取消。
23. `projection.lisp` — 持久的编排/任务/工作/工作流程/切换/
    主管预测。
24. `product-runtime.lisp` — 编排运行时/会话状态、工作流程
    描述符加载、技能目录助手、作业/模板、运行时报告。
25.`product-planning-tools.lisp`、`product-subagent-tools.lisp`、
    `product-workflow-tools.lisp`、`product-job-task-tools.lisp` — 聚焦 M23
    模型工具定义/处理程序。
26. `product-tools.lisp` — 组合工具定义、注册和
    导出的操作助手（子代理取消/中断/等待/消息，技能文本，
    工作流程注册）。

`ailh-control`内的加载顺序是串行的：

1. `package.lisp` — 导出公共控制、协议、主机和传输 API。
2. `conditions.lisp` — 控制平面和协议/批准/主机条件层次结构。
3. `protocol.lisp` — 版本化信封、安全线路数据、编解码器、身份验证令牌。
4. `errors.lisp` — 结构化控制提供者错误代码参考和查找。
5. `plane.lisp` — `control-plane`，注册表，默认平面，id 查找。
6. `inspect.lisp` — 数据转换和格式化渲染功能。
7. `human-command.lisp` — UI 中立的人类/斜线命令注册表和解析器。
8. `host.lisp` — `control-host` 核心模型，事件环/订阅，
   有界事件跟踪、功能发现和共享主机助手。
9. `services/` — 同包下的域服务文件：`session.lisp`
   （持久会话 CRUD/查询/投影/搜索/导出/重播），`approval.lisp`
   （批准/问题快照、挂钩、请求/决定/询问/回答/等待），
   `agent.lisp`（代理/运行生命周期，提示/等待/取消/引导/跟进，
   上下文/压缩/事件日志），`orchestration.lisp`（编排状态，
   技能、工作流程、子代理、人工指挥调度），`management.lisp` 和
   `diagnostics.lisp`（主机诊断）和 `protocol.lisp`（快照、
   调度/请求/调用/结果，默认调用桥）。
10. `event-handlers.lisp` — 注册的控制钩子映射处理程序
    预步、转弯停止、工具事件和辅助流挂钩。
11. `transport.lisp` — 行分隔的 stdio 和环回 TCP 传输
    平台锁/工人。
12. `client.lisp` — 单用户线路协议流/环回套接字客户端，
响应验证/关联、远程/传输错误条件。

`ailh-observability`内的加载顺序是串行的：

1. `package.lisp` — 导出 OTLP 导出器类/访问器和条件。
2. `conditions.lisp` — 无效的 OTLP 配置和导出失败条件。
3. `otlp.lisp` — 端点/标头/信号验证，OTLP JSON 日志负载
   构造、批处理、通过注入传输或curl 进行的HTTP POST、键入错误。
4. `telemetry.lisp` — 从会话导出的确定性 OTLP 跟踪范围/指标
   通过注册的遥测摘要/跨度处理程序、跟踪/指标导出来事件
   帮手。

`ailh-builtins`内的加载顺序是串行的：

1. `package.lisp` — 导出内置工具、Web 配置/传输和目录 API。
2. `conditions.lisp` — 内置工具操作条件。
3. `util.lisp` — 路径规范化、有界读取/输出助手、glob/regex
   匹配、环境规范化和符号链接安全目录遍历。
4. `web-config.lisp` — 验证网络策略/搜索配置并进行清理
   有效的plist。
5. `filesystem.lisp` — `read`/`write`/`edit`/ 的定义和处理程序
   `apply_patch`/`glob`/`grep`。
6. `process.lisp` — 受保护的一次性 `bash` 工具定义/处理程序。
7. `web.lisp` — `web-transport`/请求/响应协议，共享curl HTTP
   传输适配器、URL 策略、重定向、不可信包装以及
   `web_fetch`/`web_search`。
8. `interaction.lisp` — `ask_user_question` 和 `read_artifact` 处理程序。
9. `catalog.lisp` — 内置目录注册和每个工具的权限。

`ailh-runtime`内的加载顺序是串行的：

1. `package.lisp` — 导出运行时条件、配置、程序集、上下文键、能力与代理工厂 API。
2. `conditions.lisp` — `runtime-error`、`invalid-runtime-config`。
3. `config-normalize.lisp` — Profile v2 运行时密钥、路径/配置验证、MCP/LSP 配置强制与规范化辅助。
4. `config.lisp` — `runtime-configuration` 类、构造器、profile/覆盖强制、有效 plist 与模式。
5. `capabilities.lisp` — 运行时能力注册表与提供者插件。
6. `runtime.lisp` — `runtime` 组装、上下文/工具/管理器接线、工具过滤器、提示/工作区/调控器代理创建与关闭。
7. `runtime-report.lisp` — 有效配置、诊断、模型/提示/包报告、skill/workflow 重载与 MCP/LSP 重载辅助。

`ailh-services`内的加载顺序是串行的：

1. `package.lisp` — 导出配置文件、附件、应用程序服务和
   外观 API。
2. `profile.lisp` — 安全的 S 表达式无头配置文件加载器/验证和
   配置文件解析助手。
3. `attachments.lisp` — 有界文本/多模式 CLI 附件摄取和
   `@file` 完成政策。
4. `application.lisp` — `application-service`，组件服务，
   配置文件到服务的构建、控制/运行时/管理/可观察性/
   导出外观委托、插件商店外观、上下文报告、OTLP 导出、
   和编排命令助手。

`ailh-cli`内的加载顺序是串行的：

1. `package.lisp` — 导出 CLI/profile/context/session API 并重新导出
   服务拥有的配置文件/附件符号以实现兼容性。
2. `context.lisp` — 显式 `cli-context` 和 `cli-session` 状态，
   退出代码常量、配置文件解析和服务构建。
3. `parser.lisp` — 参数解析、使用错误和选项验证器。
4. `json.lisp` — JSON/NDJSON 转换和注册事件信封助手。
5. `interactive.lisp` — 流事件渲染器、TUI 外观、批准/问题
   服务外观上的提示、取消状态和异步运行事件循环。
6. `commands.lisp` — 连接到 CLI 状态的默认斜杠/人类命令注册。
7. `render.lisp` — 输出/协议助手、渲染器工厂、附件事件
   渲染和共享文本格式化程序。
8. `session-handlers.lisp` — 会话生命周期/选择器/导出 OTLP 处理程序。
9. `agent-handlers.lisp` — 运行/聊天/上下文/模型/重新加载处理程序。
10. `management-handlers.lisp` — 编排/技能/工作流程/插件/健康
    处理程序。
11. `transport-handlers.lisp` — 精简 `serve` 和 `remote` 传输处理程序。
12. `cli.lisp` — 使用文本、命令调度、`run-cli`、`cli-main` 和
    拥有的运行时清理。

`ailh-integrations`内的加载顺序是串行的：

1. `package.lisp` — 导出 MCP/LSP 配置、客户端、管理器和工具 API。
2. `conditions.lisp` — 集成、MCP 和 LSP 条件层次结构。
3. `util.lisp` — 共享 JSON 转换/模式验证的包装器
   URI/路径帮助程序、配置验证、取消/超时帮助程序。
4. `process.lisp` — 共享传输上的集成条件适配器
   流程运行器、行/内容长度框架、有界框架、stderr 捕获、
   和清理。
5. `mcp-auth.lisp` — MCP HTTP 授权配置验证、环境
   持有者/OAuth 客户端凭证/刷新令牌提供者，编辑描述。
6. `mcp-config.lisp` — MCP 服务器配置，远程工具元数据类，
   远程工具解析和标准化助手。
7. `mcp-client.lisp` — `mcp-client` 构造/生命周期，stdio/HTTP
   传输、JSON-RPC 请求/通知处理、采样/启发/根
   服务器请求处理、OAuth 标头/401 重试。
8. `mcp-features.lisp` — 初始化/功能、分页发现、工具、
   资源、提示、订阅/通知和有限内容
   投影助手。
9. `mcp-manager.lisp` — MCP 服务器管理器，允许/拒绝过滤器，惰性/渴望工具
   安装、资源/提示/订阅工具、指令提示
   部分、采样/诱导处理程序接线、根更新、诊断。
10. `lsp-config.lisp` — LSP 配置、Content-Length JSON-RPC 客户端、连接
    生命周期、请求/通知助手、服务器请求处理
    （工作区/applyEdit、配置、文件夹）。
11. `lsp-features.lisp` — 初始化功能、导航/诊断
    方法、文档/工作区符号、定义/引用/诊断。
12. `lsp-edit.lisp` — 文档同步 (`didOpen`/`didChange`/`didClose`)，UTF-16
    位置映射、文本/工作区编辑解析/应用程序助手、格式化、
    重命名、代码操作和命令方法、功能检查。
13. `lsp-manager.lisp` — LSP 服务器管理器，导航/编辑工具定义，
管道处理程序、工作区根读/写路径检查、审批门控
    应用操作、诊断。

Emacs Lisp 接口位于 ASDF 外部的 `emacs/ailisp-harness.el` 中
在`emacs/ailisp-harness-test.el`进行测试。

## 套餐

该项目使用明确的包定义并避免意外导出。

|套餐 |目的|
| --- | --- |
| `ailh-platform` |可注入时钟、截止时间、睡眠、锁、原子、取消令牌、工作线程/调度器、进程/文件系统操作、主机运行时适配器协议、原生 SBCL 适配器与记录型 mock 适配器 |
| `ailh-kernel` |内核、上下文、插件协议、配置、事件、诊断、效果、范围、服务、类型化事件、分层配置、事务、内省、加载器、条件、错误策略 restart |
| `ailh-event-registry` |共享事件 envelope、版本化描述符、元数据/版本控制、有效负载编解码器/upcasters 和注册的消费者处理程序调度 |
| `ailh-config` |声明性配置模式注册表、域/字段元数据、边界/类型/枚举/默认值/规范化器、验证/有效转储
| `ailh-json` |共享 JSON 对象/数组模型、解析器/编码器、键/值转换和有界 JSON 模式子集验证 |
| `ailh-ir` |共享工具调用、工具参数和工具定义模型/工具 IR 和基本验证条件 |
| `ailh-transport` |共享 JSON-RPC 2.0 编解码器/客户端、行/Content-Length 分帧、进程运行与进程树清理、TCP socket 适配器/门面、HTTP 传输/curl 回退与传输条件 |
| `ailh-tools` |工具验证、范围感知注册表、权限、批准挂钩、执行管道、沙箱策略/后端、文件系统/进程边界；重新导出共享 IR 符号 |
| `ailh-llm` | LLM 模型/内容块、v2 流事件/汇编器/累加器/适配器、范围感知提供程序协议/注册表、模型网关中间件/流/API、重试/错误、伪造/记录/重播提供程序 |
| `ailh-llm-providers` |具体的 DeepSeek/OpenAI 兼容 HTTP/SSE 适配器、提供商配置/工厂、功能、诊断；重新导出共享 JSON/传输兼容性符号 |
| `ailh-agent` |对话、会话与上下文治理事件/日志、注册投影、范围代理配置、有界循环、步骤跟踪、运行时协议实现 |
| `ailh-agent-protocol` |与 provider/session/control 无关的运行时协议：运行状态/转换、context hook、事件查询、工具分发、生命周期观测和运行入口 |
| `ailh-agent-codec` |所属领域 payload codec 与 descriptor 驱动的 session 事件 codec；向 `ailh-event-registry` 注册内置 descriptor、upcaster 和兼容形式 |
| `ailh-session` |会话快照、上下文解析存储、注册投影、重播/检查；基于已注册事件序列化/升级的公开 session 错误边界 |
| `ailh-orchestration` |分层技能目录/惰性加载器、持久任务 DAG、规划/作业、持久可恢复工作流程、范围感知技能注册表、隔离和托管/分叉子代理 |
| `ailh-context` |提示部分/范围感知注册表、工作区说明、令牌预算、压缩、工件/溢出、上下文调控器 |
| `ailh-builtins` |内置工具定义/处理程序、共享 HTTP 传输上的 Web 配置/策略、目录注册和权限 |
| `ailh-control` |控制平面注册表、版本控制协议/主机、会话/代理/运行、实时助手/工具事件桥、人工命令注册表、预测/搜索/错误代码参考/诊断报告、批准/问题往返、stdio/套接字传输、检查数据/渲染器
| `ailh-observability` | OTLP/HTTP JSON 日志导出器、有效负载/批量构建、导出条件 |
| `ailh-runtime` | Profile v2 运行时配置/架构、运行时汇编、内置/MCP/LSP 工具和上下文连接、默认代理工厂、有效配置/诊断 |
| `ailh-cli` |无头配置文件加载器（运行时感知）、CLI 命令（包括投影/搜索/错误/诊断/导出 otlp）、流式一次性/交互式运行、终端批准/问题、斜线命令、TUI 外观、stdio 控制服务器、退出代码 |
| `ailh-plugin-example` |示例插件及其问候服务 |
| `ailh-tests` | FiveAM 测试套件和运行程序 |

每个包仅导出其公共 API。内部助手以 `%` 为前缀
并保持未出口状态。 导出列表按源码、测试、脚本、文档与动态符号查找的实际使用情况审计。
仅以下动态特殊变量属于导出白名单：`*control-host*`、`*control-plane*`、
`*current-platform*`、`*runtime-adapter*` 与 `*socket-adapter*`；原始事件
注册表和遥测上下文/收集器特殊变量保持内部，通过 `with-event-registry`、
`with-telemetry-context` 与 `with-telemetry-collector` 绑定。

## 内核

`kernel`拥有：

- `context` — 与插件共享的依赖注入容器；
- `observers` — 按调用顺序的生命周期观察者；
- `observer-errors` — 记录`(observer . condition)` 次失败；
- `plugins` — 按注册顺序注册的插件；
- `start-order` — 解决了用于逆序关闭的依赖顺序；
- `state` — `:created`、`:running` 或 `:stopped`；
- root `scope` (`kernel-root-scope`) 以及每个插件的子作用域；
- `service-registry` (`kernel-service-registry`);
- `event-registry` (`kernel-event-registry`);
- 分层`layered-config`（`kernel-config`）；
- `plugin-transaction` 审核记录 (`kernel-transactions`)。

公共运营：

|功能|允许的内核状态 |行为 |
| --- | --- | --- |
| `make-kernel` | — |创建内核、上下文、根范围、服务/事件注册表、分层配置和初始观察者 |
| `kernel-register-plugin` | `:created`、`:running` |将新插件注册为`:registered`；永远不会自动启动|
| `kernel-start` | `:created` |验证依赖关系，初始化并启动所有插件，状态 → `:running` |
| `kernel-stop` | `:created`、`:running` |以相反的启动顺序停止启动的插件，状态 → `:stopped` |
| `kernel-start-plugin` | `:running` |启动一个 `:registered` 或 `:stopped` 插件 |
| `kernel-stop-plugin` | `:running` |停止一个活动插件，使其注册为 `:stopped` |
| `kernel-unload-plugin` | `:created`、`:running` |如果处于活动状态，则事务性停止，处置插件范围/贡献，删除插件，状态 → `:unregistered`；在停止失败时恢复上下文快照
| `kernel-replace-plugin`| `:created`、`:running` |以事务方式替换旧插件；在突变之前验证、提交新的或在失败时回滚/重新启动旧的 |
| `kernel-add-observer`、`kernel-remove-observer`、`kernel-observers`、`kernel-observer-errors` |任何|观察者管理与错误自省 |
| `kernel-find-plugin`、`kernel-plugins`、`kernel-running-p` |任何|查找和基本检查|
| `kernel-root-scope`、`kernel-plugin-scope`、`kernel-service-registry`、`kernel-event-registry`、`kernel-config`、`kernel-effective-config`、`kernel-transactions` |任何| M14 内核设施和自省访问器 |
无效操作信号`invalid-kernel-state`或`unknown-plugin`。

`:stopped`之后内核状态为终止状态。停止的内核无法启动或
重新启动；相反，创建一个新的内核实例。

## 插件协议

插件是 `plugin` 子类的 CLOS 实例。该协议定义为
通用函数：

|通用函数|角色 |
| --- | --- |
| `plugin-id` |唯一的非零符号标识符 |
| `plugin-name` |人类可读的名称（默认为 id 的符号名称）|
| `plugin-version` |数字点版本字符串（默认为`"0.2.0"`）|
| `plugin-depends-on` |所需的依赖项 ID |
| `plugin-optional-dependencies` |存在时用于排序的可选依赖 ID |
| `plugin-version-requirements` |已声明依赖项的版本绑定 plist |
| `plugin-status` |当前生命周期状态关键字 |
| `plugin-config` |已验证的配置 plist 副本 |
| `plugin-config-spec` |声明性配置规范条目 |
| `plugin-initialize (plugin context)` |准备资源|
| `plugin-start (plugin context)` |激活插件并发布服务 |
| `plugin-stop (plugin context)` |停用并释放资源 |

`plugin-config-value` 在已验证的配置中查找键，返回
提供默认值或信令`missing-plugin-config-key`。

`plugin-config-spec` 的默认方法返回 NIL；默认方法
`plugin-initialize`、`plugin-start` 和 `plugin-stop` 是无操作返回
插件。

状态转换归内核所有。 `plugin-status` 导出为
访问器进行内省，但直接改变它是在合同之外的。

## 插件生命周期
```text
              register               initialize              start
   :new ───────────────► :registered ───────────► :initialized ─────► :started
                              │                       │                  │
                              │          failure ─────┤      failure ────┤
                              │                       ▼                  ▼
                              │                    :failed            :failed
                              │
                              │       :initialized ── stop ──► :stopped
                              │       :started     ── stop ──► :stopped
                              │                                  │
                              │                  kernel-start-plugin (re-initialize)
                              │                                  ▼
                              │                             :initialized
                              │
                              └───────────── unload / replace ──► :unregistered
   (:initialized, :started, :stopped, :failed) ── unload / replace ──► :unregistered
```
规则：

- `kernel-register-plugin` 需要插件状态`:new`；重用插件
  卸载后的实例被`invalid-plugin-status`拒绝。
- `plugin-initialize` 在注册后、开始前调用。
- 初始化后调用`plugin-start`。
- `plugin-stop` 可能会在 `:initialized` 或 `:started` 之后调用。这允许
  当后面的插件启动失败时回滚以释放资源。
- 一个插件，其初始化或启动方法发出错误信号转换为
  `:failed`；它的插件范围和所有 M14 贡献/效果均已处理
  自动。回滚仍然会停止其他已达到的插件
  `:initialized` 或 `:started`。
- 成功的`plugin-stop`转换到`:stopped`并处置插件
  发射后的范围`:stopped`；失败的`plugin-stop`离开插件
  状态不变，发出 `:failed` 事件，重新发出信号，并离开
  插件范围完好无损，因此卸载/替换可以恢复上下文快照。
- 在正在运行的内核中，`kernel-stop-plugin` 使插件注册在
  状态`:stopped`； `kernel-start-plugin`重新初始化并启动它。
- `kernel-unload-plugin`和`kernel-replace-plugin`结束旧插件
  `:unregistered` 的生命周期。
- `plugin-stop` 故障不会阻止批量 `kernel-stop` 尝试
  停止剩余的插件。

## 配置合约

插件使用 `plugin-config-spec` 声明接受的配置，返回一个
使用 `make-config-spec` 构建的条目列表：
```lisp
(defmethod plugin-config-spec ((plugin example-plugin))
  (list (make-config-spec :greeting
                          :type 'string
                          :default "Hello from the example plugin.")))
```
在实例化时，`:config` initarg（属性列表）将根据
规格：

- 应用默认值；
- 没有默认信号`missing-plugin-config-key`的必需键；
- 未知按键信号`unknown-plugin-config-key`；
- 值失败`:type`信号`invalid-plugin-config-value`；
- 格式错误的属性列表或重复的键信号
  `invalid-plugin-configuration`；
- 格式错误的规格信号`invalid-plugin-config-spec`。

标准化配置按规格顺序存储。 `plugin-config` 返回一个
新鲜副本； `plugin-config-value` 读取具有可选默认值的密钥。那里
没有全局配置变量。

## 生命周期事件和观察者

每个内核转换都会发出一个 `lifecycle-event` ，其中：

- `lifecycle-event-type` — `:registered`、`:initialized`、`:started`、
  `:stopped`、`:failed`、或`:unregistered`；
- `lifecycle-event-kernel` — 发射内核；
- `lifecycle-event-plugin` 和 `lifecycle-event-plugin-id` — 受影响的插件；
- `lifecycle-event-condition` — `:failed` 的错误条件，否则为 NIL。

观察者实施`observe-lifecycle-event (observer event)`。注册他们
经`make-kernel :observers`或`kernel-add-observer`；调用顺序匹配
登记顺序。 `recording-observer` 将事件存储在内存中
（`make-recording-observer`、`recording-observer-events`、
`recording-observer-clear`）。

观察者故障被隔离：内核记录`(observer . condition)`
`kernel-observer-errors` 配对，发出诊断警告，然后继续
通知其余观察员。

## 诊断

通过上下文注入最小的诊断工具
`+diagnostics-context-key+`，保持退出内核状态：

|类型/功能 |角色 |
| --- | --- |
| `diagnostics-sink` |水槽的基类 |
| `diagnostics-write (sink level message &key data)` |接收器通用函数|
| `null-diagnostics` |丢弃消息 |
| `stream-diagnostics` |将 `[LEVEL] message data` 打印到流 |
| `recording-diagnostics` |记录测试/内省条目 |
| `diagnostics-emit (context level message &key data)` |从上下文解析接收器 |

级别为 `:debug`、`:info`、`:warn` 和 `:error`。 `diagnostics-emit` 是
尽力而为：丢失或失败的接收器永远不会中断内核操作。的
内核记录生命周期事件（`:failed`的错误，其他信息），内核
通过该设施发出启动/停止结果和观察员警告。

## 内省

内省返回分离的数据结构：

- `make-plugin-info` → `plugin-info` 包含 id、名称、版本、状态、必需和
  可选的依赖项、版本要求、配置和类名。
- `make-kernel-snapshot` → `kernel-snapshot` 带有状态，有序插件信息，
  开始顺序 ID 和排序的上下文键。
- `describe-plugin` 和 `describe-kernel` 将人类可读的摘要写入
  流式传输并返回他们的论点。

快照复制元数据，因此以后的内核突变不会影响捕获的数据
快照。这些功能是未来 Emacs 的预期基础
界面。

## 插件发现和加载

每个插件目录都包含一个 `plugin.sexp` 清单。例子：
```lisp
(:id :example
 :system "ailh-plugin-example"
 :factory "AILH-PLUGIN-EXAMPLE:MAKE-EXAMPLE-PLUGIN"
 :description "Example plugin that publishes a greeting service while started.")
```
加载管道：

1. `load-plugin-descriptor` 读取一个带有 `*read-eval*` NIL 的 plist 并
   `with-standard-io-syntax`，验证允许的键，并返回
   `plugin-descriptor`。读取时不会评估任何代码。
2. `discover-plugin-descriptors` 扫描目录的直接子目录
   对于 `plugin.sexp` 并返回按插件 ID 排序的描述符。
3. `make-plugin-catalog` / `catalog-register-descriptor` 构建 id → 描述符
   目录保存注册顺序。
4. `load-plugin-system` 跳过镜像中已加载的系统；否则它
   调用`asdf:load-system`并将失败包装在`plugin-load-error`中。
5. `catalog-load-plugin` 解析工厂（函数、符号或
   系统加载后读取的包限定字符串），用 `:initargs` 调用它，
   验证结果是具有预期 id 的 `plugin`，并且可选
   将其注册到`:kernel`而不启动它。

`catalog-load-plugin-system` 仅加载系统的 id。

## 动态操作

- `kernel-start-plugin` 在运行中启动一个已注册或已停止的插件
  内核。必须注册并启动所需的依赖项；失踪的
  信号`plugin-dependency-error` / `plugin-dependency-not-started`。
- `kernel-stop-plugin` 停止一个活动插件。需要启动或初始化
  家属以 `plugin-has-dependents` 阻止停止。
- `kernel-unload-plugin` 检查所有必需的家属（已注册，无论
  的状态），记录一个`plugin-transaction`，快照上下文，停止
  插件激活时，处理其范围/贡献，将其从注册表中删除
  并启动订单，设置状态`:unregistered`，并发出`:unregistered`。
  可选依赖项不会阻止卸载。如果停止失败，上下文
  快照已恢复，插件仍保持其先前活动状态下的注册状态
  状态，记录交易`:failed`，发出诊断信息，并且
  `plugin-unload-error` 带有原因信号。
- `kernel-replace-plugin` 验证替换（id、`:new` 状态、
  依赖项、所需的依赖项注册/启动、版本要求）
  突变前。它记录了`plugin-transaction`、快照上下文和
  注册/启动命令，然后对于主动替换停止/处置旧的
  插件，取消注册它，注册/启动新插件，然后提交
  交易。如果新插件失败，其范围/贡献将被处置并
  删除，上下文/注册表/启动顺序快照恢复，旧插件
  重新初始化并重新启动，交易结束`:rolled-back`或
  `:rollback-failed`。 `plugin-replace-error`携带原因和回滚
  错误；诊断报告失败/恢复状态。

## 依赖顺序和版本

`plugin-depends-on` 声明所需的插件 ID； `plugin-optional-dependencies`
声明可选的 id。

`kernel-start`时：

1. 必须注册所需的依赖项。所有缺少必需的依赖项
   对于插件，在 `plugin-dependency-error` 中一起报告
（`plugin-dependency-error-dependencies`；`...-dependency` 返回第一个）。
2.根据注册的依赖项检查声明的版本要求
   （包括现有的可选选项）。包含数字点线边界
   使用`compare-versions`；违规信号`plugin-version-mismatch`。
3. 插件按拓扑排序，处理已注册的可选依赖项
   作为排序边。登记顺序打破了联系。
4. 无法解析的循环信号 `plugin-dependency-cycle` 以及未解析的 id。

所有验证都发生在任何生命周期方法运行之前。验证失败时
内核保持在`:created`，插件状态不变。

关闭使用与已解析的启动顺序相反的顺序，因此依赖项会先停止
他们的依赖。

## 上下文和依赖注入

`context` 是一个映射非零符号键的每内核容器（关键字是
推荐）到任意值。它被显式传递给每个插件
生命周期方法，可通过`kernel-context`访问。

|功能|行为 |
| --- | --- |
| `make-context` |创建一个空上下文 |
| `context-set` |将键与值关联并返回值 |
| `context-get` |查找一个键；返回提供的默认值，或信号 `missing-context-entry` |
| `context-remove` |拔掉一把钥匙；如果存在则返回 true |
| `context-has-p` |在没有信号的情况下测试按键 |
| `context-keys` |返回一个新的无序列表的键 |

键必须是非零符号；其他值表示类型错误。

这种设计使内核不受全局注册表的影响，并自然地扩展到
诊断接收器、作用域注册表和 M14 服务/事件注册表。

## 插件内核 2.0：效果、范围、服务、类型化事件和分层配置 (M14)

### 可逆的效果和范围

`make-effect` 用 `effect-dispose` 包装了一个处理函数（幂等；
呼叫前已处理的标记；记录错误情况/失败标志），
`effect-disposed-p`、`effect-failed-p`、`effect-condition`、`effect-description`、
`effect-owner`和`dispose-effects`（逆序，错误后继续，
返回 `(:effect effect :condition condition)` plists）。

`scope` 对象带有名称、父/子、命名空间贡献
（`scope-register`、`scope-find`、`scope-get`、`scope-remove`、`scope-keys`、
`scope-effective-entries`）、效果（`scope-effect`、`scope-add-effect`）和
处置状态。有效条目将祖先链根→叶与后来的条目合并
捐款压倒一切；同级范围是隔离的。 `scope-dispose`
按反向创建顺序处理子项，然后在反向注册中生效
顺序，清除贡献，将自身从其父级中删除，是幂等的，并且
收集所有失败后可选择发出`scope-disposal-error`信号。
`with-scope` 在展开时处理临时范围。 `make-scope :name` 接受
非零符号、非空字符串或非空符号列表。

内核根范围是`:kernel`；每个插件生命周期都会收到一个动态
通过 `*current-kernel*` 绑定到其每个插件的子作用域，
`*current-plugin-id*`、`*current-plugin-scope*`（`current-kernel`、
`current-plugin-id`、`current-plugin-scope`）。插件助手
`plugin-register-effect`、`plugin-contribute`、`plugin-provide-service`、以及
`plugin-listen-event` 注册活跃者拥有的处置者/贡献
插件范围并在生命周期范围之外被拒绝。

### 命名服务注册表

`service-registry` 定义（`service-registry-register`、`find`、`ids`、
`unregister`、`resolve`、`service-inject`、`reset-cache`) 声明服务 id，
显式依赖 ID，可选 `:inject` 键→服务映射，恰好是其中之一
`:factory`（用`(dependency-plist context)`调用）或`:value`，以及
`:singleton`/`:transient`范围。分辨率检测未知/缺失/循环/工厂
类型化条件失败，缓存定义上的单例值，以及
返回 `effect` 以进行可逆注册。内核通过以下方式拥有一个注册表
`kernel-service-registry`。

### 类型化事件和调度

`runtime-event` 携带符号类型、复制的 plist 有效负载、源和
内核； `event-context` 携带事件、可变值、结果、错误、
停止标志、模式、内核、范围和可选诊断上下文。
`event-registry-register` 以优先级注册处理程序（优先级较高，并列
注册顺序）、`:once-p`、`:scope`、`:owner`，返回`effect`
（也附加到范围，因此处置会删除侦听器）。调度方式：

- `:emit` — 调用所有符合条件的监听器；隔离/记录错误；结果
  按调用顺序记录的值。
- `:waterfall` — 按顺序调用；非 NIL 返回替换上下文值；停止于
  显式停止、错误或调用后删除。
- `:serial` — 按顺序调用所有内容；非 NIL 返回更新值；仅停止于
  明确停止或错误。
- `:bail` — 在第一次非 NIL 返回、显式停止或错误时停止。
- `:parallel` — 在 SBCL 线程上同时调用符合条件的侦听器，然后
  按侦听器顺序确定性地合并结果/错误/停止状态。

仅当调度范围是其范围或范围时，范围侦听器才符合资格
后裔； `kernel-listen-event`、`kernel-dispatch-event`、以及
`kernel-emit-event` 包装内核事件注册表并发出处理程序失败
通过内核诊断。

### 分层配置

`layered-config` 按整数优先级组成命名为 `config-layer` 的覆盖层
（标准优先级：`:defaults` 0、`:bundle` 10、`:profile` 20、`:project`
30、`:local`40；未知名字 100；相同的优先级保持插入顺序，稍后
获胜）。模式条目声明 `:key`，可选 `:type`，`:default`，以及
`:required-p`；未知的层密钥、类型不匹配、缺少所需的密钥，以及
格式错误的模式/层信号类型化的配置条件。 `effective-config`
按升序优先级应用模式默认值和层并验证
结果。 `layered-config-dump`、`layered-config-schema-dump`、
`render-effective-config`和`render-config-schema`提供确定性
内省; `kernel-start` 在插件生命周期之前解析/验证配置
并发出带有层名称和有效键的错误/成功诊断。

### 事务性插件操作和控制自省

`plugin-transaction`记录操作(`:unload`/`:replace`)，插件id，
旧/新插件，状态（`:pending`，`:committed`，`:committed-with-errors`，
`:failed`、`:rolled-back`、`:rollback-failed`)、条件和回滚错误
通过`kernel-transactions`。 `dynamic.lisp` 快照/恢复上下文和
注册表/启动顺序并在回滚时重新初始化/重新启动旧插件
故障路径。

M7 控制平面公开只读助手：`kernel-config-data`，
`kernel-config-schema-data`、`kernel-services-data`、`kernel-transactions-data`、
`render-kernel-config`、`render-kernel-config-schema`、`render-kernel-services`、
和`render-kernel-transactions`。

## LLM提供者抽象（M2，重构M12）

`ailh-llm`系统是独立于提供者的：它定义了值对象，
内容块、流媒体协议 v2、协议、分辨率、弹性和
故障/重放测试支持，但不依赖于任何具体的 LLM HTTP API。

### 消息、内容块、请求和响应模型

- `message` 带有`:role`（`:system`、`:developer`、`:user`、`:assistant`、
  或`:tool`）和字符串`:content`。助理消息可能携带以下列表
  `tool-call` 对象 (`message-tool-calls`) 并订购 `content-block`
  对象（`message-content-blocks`）；工具消息可能带有相关性
  元数据`tool-call-id`和`tool-name`。构造函数：`make-message`，
  `make-system-message`、`make-user-message`、`make-assistant-message`、
  `make-assistant-message-from-blocks`，`make-tool-message`。供应
  `content-blocks` 和 `content` NIL 从文本块中获取内容并
  从工具调用块派生工具调用。
- 内容块实现`content-block-kind`和`content-block-text`：
  `text-block` (`text-block-text`), `reasoning-block`
  (`reasoning-block-text`), `image-block` (`uri`, 可选`media-type`,
  `alt-text`), `file-block` (`uri`, 可选`media-type`, `name`, `size`,
  `digest`), `audio-block`（uri/媒体类型/格式/模式，可选转录本，
  持续时间、发言者 ID、数据），`video-block`（有序时间戳
  `video-frame`图像帧），`document-block`（源/媒体类型/文件名/
  大小/摘要/文本提取/数据），`json-block`（JSON 安全值/架构），
  `refusal-block`、`untrusted-text-block`（文本/来源）、`tool-result-block`
  （工具调用 ID/名称/内容/错误/元数据），以及 `tool-call-block`
  （`tool-call`）。消息角色验证保持推理/工具调用/工具结果
  阻止用户消息，拒绝阻止系统/开发人员消息，以及
  允许工具消息上的文本/多模式/工具结果块。 `copy-content-block`
  复制一个块；格式错误的块信号`invalid-llm-message`。
- `token-usage` 带有可选的 `prompt-tokens`、`completion-tokens` 和
  计算的或显式的`total-tokens`。用 `make-token-usage` 建造。
- `completion-request`携带`model`（非空字符串），非空
  `messages`列表，可选非负`temperature`，可选正数
  `max-tokens`，以及可选的 `tools` `tool-definition` 对象列表。
  用 `make-completion-request` 构建。 `freeze-completion-request`
  返回深度复制的请求（消息、块、工具调用、工具定义、
  和参数）适合不可变的提供者准备；
  `completion-request-digest` 返回模型的确定性 FNV-1a 摘要，
  采样设置、消息/块/工具调用和工具 ID。
- `completion-response` 带有 `:assistant` `message`，
  `finish-reason`、`model`，以及可选的`token-usage`。构造与
  `make-completion-response`。

所有构造函数都会验证其输入并发出信号 `invalid-llm-message`，
`invalid-completion-request`、`invalid-completion-response`、或
`invalid-stream-event` 带有原因字符串。

### 流媒体协议 v2

- `stream-event`是流块的基类并带有可选
  计时元数据`stream-event-index`和`stream-event-elapsed-seconds`。
  `stream-event-kind` 返回每个块类型的稳定关键字。
- 封闭块协议：
  - `block-start`（`block-index`、`block-type`、可选`metadata`）打开
    `:text`、`:reasoning`、`:image`、`:file`、`:audio`类型的编号块，
    `:video`、`:document`、`:json`、`:refusal`、`:untrusted-text`、
    `:tool-result`，或`:tool-call`；显式块类型完整交付于
    `block-end`（尚无增量模态增量）；
  - `block-end`（`block-index`、`block-type`、可选`content-block`）关闭
    它并为图像/文件块提供完整的内容（或覆盖内置的
    内容）；
  - `text-delta`（`text`，可选`block-index`），`reasoning-delta`
    (`text`, `block-index`), `tool-call-delta` (`block-index`, 可选
    `tool-call-id`/`tool-call-name`/`arguments-delta` plist 片段），以及
    `usage-event`(`usage`)承载增量内容；
  - 兼容旧版本的`stream-finish`带有封闭的完成原因
    （`:stop`、`:tool-calls`、`:max-tokens`、旧版`:length`、`:error`、
    `:aborted`)，可选`usage`，可选终端`error`仅有效
    `:error`。
- `stream-block-assembler`（`make-stream-block-assembler`，
  `stream-block-assembler-feed`、`stream-block-assembler-finish`) 验证
  块排序和组装有序内容块，合并工具调用
  参数、用法、完成原因/错误、事件计数和计时条目
  （`(:ordinal :kind :index :elapsed-seconds)`）。重复启动、未知或
  末端不匹配，针对未打开/关闭/错误类型块的增量，
  工具调用 ID 冲突、完成时未关闭的显式块、缺失
  工具调用 ID/名称或图像/文件内容，以及完成信号后的事件
  `invalid-stream-event` 失败关闭。传统的裸文本增量使用隐式
  块0与M2流兼容；遗留隐式块自动关闭于
  完成。
- `assistant-stream-accumulator` (`make-assistant-stream-accumulator`,
`assistant-stream-accumulate`、`assistant-stream-accumulator-events`/`timing`/
  `blocks`/`terminal-p`/`finish-reason`/`usage`/`finish-error`/`finish`/
  `message`/`response`）记录带有时间的原始块并产生一个
  组装助手`message`或`completion-response`。 `:error`完成
  指示其嵌入的错误条件（或使用代码 `provider-response-error`
  `:stream-finish-error`); `:aborted` 信号`llm-stream-cancelled`结束。
- `llm-stream` 被消耗，`llm-stream-next` 返回下一个事件或
  NIL，与`llm-stream-close`关闭，与合作取消
  `llm-stream-cancel`（默认委托关闭）。 `provider-stream-v2` 是
  v2 提供商通用；它的默认方法将 `provider-stream` 包装为
  `legacy-stream-v2-adapter`，通过 和 传递原生 v2 事件
  升级带有块边界和使用事件的旧文本/结束流。
- `collect-llm-stream` 保持兼容并返回 `(values text
  finish-reason usage events)`； `collect-llm-stream-accumulator` 排干溪流
  进入累加器（不需要终端完成）。

### 提供商协议、注册和取消

- `llm-provider` 有一个非零符号 `provider-id` 并且子类实现
  `provider-complete (provider request)` 和 `provider-stream (provider
  request)`。 `provider-stream-v2` 默认为旧适配器；提供商可能会
  专门用于本机 v2 流。提供者原语是单次尝试；
  他们不会在内部重试。
- `provider-registry` 将提供者 ID 映射到注册中的提供者实例
  订单 (`make-provider-registry`, `provider-registry-register`,
  `provider-registry-find`、`provider-registry-remove`、
  `provider-registry-providers`、`provider-registry-ids`）。
- 注册表安装在内核上下文中
  `+provider-registry-context-key+`经`install-provider-registry`。
  `resolve-provider` 从该上下文和信号中查找提供者 ID
  `provider-registry-missing` 或 `unknown-provider`（视情况而定）。
- 不使用全局提供者注册表或提供者状态。
- 合作取消通过`llm-cancellation-requested-p`曝光
  （`NIL`/功能令牌；代理取消令牌对其进行专门化）和
  `cancellable-llm-stream`（`make-cancellable-llm-stream`）。包装器检查
  每个 `llm-stream-next` 之前/之后的标记，取消内部流，并且
  向 `llm-stream-cancelled` 发出信号，并附上原因/提供商 ID； `llm-stream-cancel`
  合作解锁停滞的流。 `stream-once-with-context`,
  `stream-with-context`、`stream-v2-once-with-context`接受
  `:cancellation-token`。

### 错误、重试、超时和单次尝试帮助程序

LLM 条件源自`llm-error`，它源自内核的
`harness-error`。提供者失败共享一个规范的 `provider-error` 基础
`provider-id`、`message`、`cause`、可选`status-code`、结构化`kind`、
`code`和`request-id`插槽（读者默认种类/代码从条件
直接构造时的类）：

- 可重试：`provider-timeout-error`、`provider-rate-limit-error`（可选
  `retry-after`), `provider-transient-error`;
- 不可重试：`provider-authentication-error`，
  `provider-invalid-request-error`（带有子类
  `provider-context-overflow-error`), `provider-response-error`,
  `provider-unexpected-error`；
- 流取消：`llm-stream-cancelled` (`reason`, `provider-id`)，不是
  提供者重试类。

`retryable-error-p` 对条件进行分类。 `map-provider-status` 映射 HTTP 风格
状态代码（408/504 超时、429 速率限制、5xx 瞬态、401/403
身份验证、413 上下文溢出、4xx 无效请求）和默认代码
`:HTTP-<status>` 除非提供显式代码。 `make-provider-error`
使用可选代码/请求 ID 按类型构造规范条件。会议
条件序列化将提供者失败元数据保留在
`session-replayed-condition-metadata`。

`retry-policy` (`make-retry-policy`) 定义`max-attempts`、`base-delay`、
`max-delay`和`multiplier`。 `retry-policy-delay` 计算上限指数
每次失败尝试的退避。 `call-with-retry` 每次尝试运行一个操作
超时（平台超时适配器映射到 `provider-timeout-error`
`:timeout`)，仅重试可重试错误最多`max-attempts`，荣誉
速率限制 `retry-after`，使用调用者提供的 `sleep-function` 和地图
非提供商错误进入`provider-unexpected-error`。

`complete-with-context` 和 `stream-with-context` 是兼容性助手
重试完成/流建立；中流错误浮出水面
没有自动重播。单次尝试帮助者为`complete-once-with-context`，
`stream-once-with-context`、`stream-v2-once-with-context`；他们验证
响应/流类型并应用超时/错误映射而无需重试调度。
代理运行时使用单次尝试帮助程序，以便持久的尝试/重试记录
仍然是真理的来源。

### 确定性假提供商

`fake-provider` 通过脚本行为实现协议，无需网络
访问：

- 完成行为：成功字符串，预建`completion-response`
  对象、条件对象或具有 `:content`、`:content-blocks` 的 plist，
  `:finish-reason`、`:usage`、`:model`、`:delay`、`:tool-calls`、`:empty-response`、
  `:malformed-data`，以及错误键（`:error`、`:kind`、`:status`、`:message`、
  `:cause`、`:retry-after`、`:code`、`:request-id`）。当存在工具调用时
  如果没有明确的结束原因，则使用`:tool-calls`。
- 流行为：字符串、条件对象或具有 `:deltas` 的 plist，
  显式 `:events` （标记的 plist 或 `stream-event` 对象），`:timings`，
  `:tool-call-deltas`、`:empty-response`、`:finish-reason`、`:usage`、`:delay`、
  `:chunk-delay`，设置错误键，`:after`事件后可选`:mid-error`，
  `:partial-disconnect`（T 与 `:after` 或事件计数），`:malformed-data`，
  `:cancel-after`（N 个事件后发出`llm-stream-cancelled` 信号），
`:stream-stall`/`:stall-after`/`:stall-delay`和`:request-id`。
- 脚本用完后，会重复最后的脚本行为。
- `fake-provider-calls` 返回按时间顺序排列的通话记录
  (`:operation`/`:request`); `fake-provider-clear-calls` 重置日志。

### 录音和重放提供商

- `recording-provider` 包装提供者并将完整/流调用记录为
  可序列化数据：操作、请求（包括内容块）、
  响应/错误、流事件（包括 v2 块、计时元数据和
  完成错误）和结构化提供程序错误元数据。中途失败
  记录他们的部分事件列表和`:error-phase :stream`以便重播
  在同一位置重现故障。
- `replay-provider`（`make-replay-provider`来自赛程/通话、快退/剩余）
  在精确的请求数据比较后重放记录的呼叫，重建
  v2 事件/块/使用/计时，并显示设置或中流错误
  保留种类/代码/请求 ID/状态/重试后元数据。重播状态为
  由提供者实例拥有；不使用全局状态。

### 凭证政策

LLM 抽象不包含凭据，也不包含硬编码的 API 密钥。 M13
具体提供者仅接受 `credential-reference` 对象
配置：

- `environment-credential-reference`命名环境变量；
- `named-credential-reference` 地址明确的本地凭证
  提供商条目；
- `resolve-credential` 通过注入解析引用
  `credential-provider` (`environment-credential-provider` 带注射剂
  `getenv-function`，或`memory-credential-provider`用于测试/应用）
  并返回一个非空字符串或信号`credential-not-found`（一个
  仅包含安全参考标签的身份验证提供程序错误）；
- `:credential-reference`中的原始秘密字符串被拒绝而不回显
  值和环境引用变量名称均经过验证。

秘密按操作解析，仅在请求/流中短暂保存
（在关闭/取消时清除），通过 stdin 配置而不是 argv 传递给curl，
并且从未包含在`provider-config-summary`、提供商诊断、状况中
消息或日志。响应/传输错误文本根据
在秘密成为提供者错误之前解决它；自定义类似身份验证的标头
（`Authorization`、`Cookie`、API 密钥/令牌/秘密名称）被拒绝
凭证参考。假冒提供商不需要凭证。

## 具体提供者和凭证解析 (M13)

`ailh-providers` 取决于内核、共享 IR、JSON、传输和
LLM系统但独立于工具执行系统和代理
运行时。 `ailh-agent`不依赖于具体的提供者；
应用程序在上下文注册表中安装提供程序，并且代理解析
通过 id 来识别它们，保留与提供商无关的代理循环。

### HTTP 传输

`ailh-transport` 拥有共享的 `http-transport` 边界暴露
`http-transport-send`（缓冲）和`http-transport-open-stream`（标头
在主体线被消耗之前解析）。 `ailh-providers` 转口
这些符号是为了兼容性并保留特定于提供商的
`make-http-request` 将验证失败映射到的包装器
`invalid-provider-config`；内置网络工具和 OTLP 导出使用共享
直接运输。默认的 `curl-http-transport` 调用配置的
curl 可执行文件（默认`/usr/bin/curl`）作为独立的子进程：

- 请求方法/URL/标头/正文通过curl的stdin配置传递
  (`--config -`)，避免进程参数中的凭据；标头拒绝
  控制字符和无效的 URL/方法无法关闭；
- 请求主体和 stderr 位于私有 `0700` 临时目录中
  根据请求创建并在关闭/错误时删除；创建正文文件`0600`；
- 读取器线程将curl stdout行转换为互斥锁保护的队列；状态
  行、标题、`1xx` 临时响应和正文行被解析为失败关闭；
- 挂钟空闲和总超时终止卷曲过程并映射到
  `provider-timeout-error` 带有 `:idle-timeout`/`:total-timeout` 代码；
  `llm-stream-cancel` 终止curl并解锁挂起的读取；
-curl 退出代码映射到结构化 HTTP 传输类型（超时、连接、
  TLS、协议/空回复、部分传输、无效 URL、curl 错误）以及
  提供者适配器将它们映射到规范的提供者条件：
  超时 → `provider-timeout-error`，协议/格式错误的空响应 →
  `provider-response-error` (`:malformed-response`), 连接/部分
  转账 → `provider-transient-error`，无效网址 →
  `provider-invalid-request-error`，TLS/不可用的传输 →
  `provider-unexpected-error`。

`http-transport-error`携带种类/退出代码/url/消息；提供者错误
消息在到达呼叫者之前会被编辑/截断。

### 声明性配置和提供者选择

`make-provider-from-config` 接受偶数长度的 plist，其 `:kind` 为
`:deepseek`（也称为 `:deepseek-messages`）或 `:openai-compatible`（也称为 `:deepseek-messages`）或 `:openai-compatible`（也
`:openai`/`:openai-chat`）。未知的密钥和不受支持的每种选项都会失败
关闭。配置支持`:id`、`:base-url`、`:endpoint`、`:model`、
凭证选择（`:credential-reference`、`:credential-env`，或
`:credential-name`），注入`:credential-provider`/`:transport`/
`:diagnostics`、`:headers`、归因标头（`:attribution-headers` 或
`:app-name`/`:app-url`), `:timeout`/`:idle-timeout`, 咨询
`:model-capabilities`、`:auth-header-name`/`:auth-prefix`，以及
`:default-max-tokens`； OpenAI 兼容也接受
`:include-stream-usage`，DeepSeek 接受`:api-version`。

`install-provider-from-config` 将提供程序安装到上下文提供程序中
注册表（`ailh-llm`），使用上下文的凭据提供程序和
除非被覆盖，否则诊断水槽；后续`resolve-provider` /
`complete-with-context` / `stream-with-context` 调用通过以下方式选择提供商
没有全局状态的 id。提供者摘要和诊断仅公开
凭证参考描述、标头名称、模型 ID、超时和
可用性布尔值。

### DeepSeek 消息适配器

`deepseek-provider` 针对 DeepSeek 的 Anthropic 兼容消息 API
（默认基本 URL `https://api.deepseek.com/anthropic`，端点
`/v1/messages`、型号 `deepseek-chat`、`x-api-key` 身份验证，以及
`anthropic-version: 2023-06-01`；可通过配置覆盖）。它：

- 将系统/开发人员消息编码到顶级 `system` 字符串中，
  用户/助理转动加上连续刀具的分组 `tool_result` 块
  消息，以及作为 Anthropic `tools` 的 `tool-definition` 元数据
  `input_schema` 从参数生成的 JSON 模式（小写电线名称，
  类型、描述、默认值、必需列表）；
- 将非流响应解码为辅助内容块（`text`，
  `thinking`/推理，`tool_use` 已映射经过验证的 JSON 对象参数
  到参数符号属性列表），验证停止原因
  (`end_turn`/`stop_sequence`/`refusal`/`pause_turn` → `:stop`, `tool_use` →
  `:tool-calls`，`max_tokens` → `:max-tokens`，未知 → 格式错误的响应），
  和地图使用情况；
- 翻译 SSE 事件（`message_start`、`content_block_start/delta/stop`、
  `message_delta`、`message_stop`、`ping`、`error`）转换为原生 v2 块/文本/
  推理/工具调用增量/使用/完成事件，组装流式传输
  `input_json_delta` 块停止时的工具参数和失败关闭
  JSON/工具参数格式错误、停止时打开块、未知事件/停止
  原因、不完整的流（瞬态`:incomplete-stream`）和结构化
  SSE 错误事件；
- 通过共享状态/错误映射器发出普通 HTTP 错误
  request-id 提取、数字/HTTP-date `retry-after` 解析、正文错误
  消息/代码提取、413 和消息/代码模式上下文溢出
  分类和编辑消息。

### OpenAI 兼容适配器

`openai-compatible-provider` 针对聊天完成网关和
自托管端点（可配置的基本 URL/端点/模型/身份验证/自定义标头；
默认`https://api.openai.com/v1`、`/chat/completions`、`gpt-4o-mini`、
`Authorization: Bearer`）。它：

- 转换系统/开发者/用户/助手/工具消息，助手工具调用
  带有 JSON 编码的参数和工具
  `{"type":"function","function":{name,description,parameters}}`；
- 可选择发送 `stream_options: {"include_usage": true}` 进行流式传输
  （可通过`:include-stream-usage`配置）；
- 解码非流响应，包括 `content` 字符串/部分，
  `reasoning_content`/`reasoning`，多个带有 JSON 参数的 `tool_calls`
  验证，完成原因映射（`stop`、`tool_calls`/`function_call`、
  `length`、`content_filter`、零推导）和用法；
- 翻译 SSE 块（`delta.content`、`delta.reasoning_content`、
  索引 `delta.tool_calls` 片段、完成原因块、使用块，
  `[DONE]` 和错误对象）到本机 v2 事件中，关闭内容块
  在工具块之前，按创建顺序完成所有工具调用，支持
  多个索引工具调用，并且无法关闭格式错误的块/
参数、没有 `[DONE]` 的不完整流或提供者错误。

### 功能、归因和诊断

`model-capability` 记录咨询模型/上下文/输出/流/工具/
推理/图像/文件元数据和可选元数据 plist。
`deepseek-default-model-capabilities` 提供咨询目录；
`provider-model-capabilities` 返回一个新列表并且
`provider-model-capability` 通过型号 id 查找。能力永远不会改变
电线有效载荷。

`make-attribution-headers` 产生安全的 `X-Title`/`HTTP-Referer` 标头
应用程序名称/URL；显式归因/自定义标头经过验证且类似于身份验证
名字被拒绝。每个提供商请求都包含默认的 `User-Agent`，
提供商 API 版本标头、从解析的机密派生的身份验证标头，以及
`Accept`（`application/json`或`text/event-stream`）。

`provider-diagnostics` 向注入的诊断接收器发出结构化事件
（调试请求/模型/端点，信息 HTTP 响应状态，警告 HTTP/传输/
带有状态/代码/请求 ID 和编辑消息的流错误），没有
阻止或泄露秘密。 `provider-config-summary` 返回一个安全的 plist，
和 `provider-credential-available-p` 检查可解析性而不返回或
记录秘密。

### 适配器测试和实时 E2E 策略

`:ailh-llm-providers` FiveAM 套件运行确定性本地测试
一个覆盖 JSON 编解码器的`sb-bsd-sockets`模拟 HTTP/SSE 服务器 (`127.0.0.1:0`)，
凭证提供者/编辑、配置/上下文选择、诊断、线路
有效负载、工具调用、速率限制/重试后、上下文溢出、格式错误/
不完整的流、空闲/总超时、取消和传输失败。
跳过 Live DeepSeek 和 OpenAI 兼容的 E2E 测试，除非两者都
`LISP_HARNESS_LIVE_E2E=1` 和相应的提供商 API 密钥
(`DEEPSEEK_API_KEY`/`OPENAI_API_KEY`) 存在；无钥匙运行是
确定性并且不提出外部请求。

## 工具和分离执行（M3–M4，重构的M11）

`ailh-tools` 系统将描述性工具定义与
执行，并通过一个集中保护的管道路由每个调用。
权限、挂钩、防护、沙盒策略、批准、取消、超时和
输出投影是分层的，而不改变面向模型的调用协议。

### 工具调用

`tool-call`（在共享的`ailh-ir`包中定义并由
`ailh-tools`) 代表模型请求的调用：

- `tool-call-id`：非空相关字符串；
- `tool-call-name`：标识工具的非零符号；
- `tool-call-arguments`：具有非零符号键的属性列表（已复制）。

无效值信号`invalid-tool-call`。

### 工具参数和定义

- `tool-parameter` 声明 `name`、`type`（Common Lisp 类型说明符，
  默认 `T`)、`description`、`required-p` 和可选 `default`
  `default-supplied-p`。无效声明信号
  `invalid-tool-parameter`；不符合其声明类型的默认值将被拒绝。
- `tool-definition` 包含 `id`、`description` 以及唯一的列表
`tool-parameter` 对象。 M11 用 `output-type` 扩展它（默认`T`），
  `output-validator`、`content-projector`、`timeout`（NIL 或正实数），
  `host-mode`（`:in-process`、`:process`、`:remote`）、`concurrency-safety`
  （`:exclusive`默认或`:parallel-safe`）和`side-effect-p`。定义
  包含 **无可执行代码** 并在以下情况下发出信号 `invalid-tool-definition`
  畸形的。
- `tool-definition-find-parameter` 按名称查找参数。
- `validate-tool-arguments` 检查参数是否构成正确的属性列表，
  拒绝非符号/重复/未知密钥，强制执行所需参数并
  参数类型，应用默认值，并返回按以下顺序排序的规范化 plist
  定义的参数。故障信号`invalid-tool-arguments`与
  工具 ID、原始参数和原因。
- `validate-tool-output` 强制`output-type` 并调用可选输出
  验证器；故障信号`invalid-tool-output`故障关闭。
  `project-tool-output` 验证然后应用 `content-projector` 生成
  模型可见的字符串内容（默认情况下字符串不改变地通过）。

### 定义注册表

`tool-registry` 按注册顺序按 id 存储定义
（`make-tool-registry`、`tool-registry-register`、`tool-registry-find`、
`tool-registry-remove`、`tool-registry-definitions`、`tool-registry-ids`）。
注册重复的 id 信号`duplicate-tool`。注册表从来没有
执行工具。

### 执行上下文和执行器

- `tool-execution-context`（`execution-context.lisp`）带有可选
  内核`context`，用于每次调用验证的`tool-definition`，
  活动 `tool-permission` 受管道约束，可选观察者，以及
  M11 字段`sandbox-policy`、`sandbox-backend`、`sandbox-enforcement`、
  `cancellation-token`，和`timeout`。 `tool-cancellation-requested-p` 是
  合作取消通用（`NIL`，功能令牌，或代理的
  `cancellation-token`专门方法）； `tool-execution-cancelled-p`
  评估它失败关闭。
- `tool-executor` 将工具 ID 映射到独立于处理程序函数
  定义注册表（`make-tool-executor`、`tool-executor-register`、
  `tool-executor-find`、`tool-executor-unregister`、`tool-executor-ids`）。
  `make-tool-executor :handlers` 接受函数指示符的 ids plist。
  重复处理程序信号`duplicate-tool-handler`；格式错误或不可调用
  处理程序发出信号`invalid-tool-handler`。
- `tool-executor` 配置集中式管道`:pre-execute-hooks`，
  `:guards`、`:approval-hook`、`:approval-policy`（`:ask`默认或`:never`），
  `:sandbox-policy`、`:sandbox-backend`、`:timeout`、`:max-attempts`（默认
  1) 和 `:retry-p`。导出设置器/访问器函数用于钩子、防护装置、
  批准策略、沙箱对、超时、最大尝试次数、重试谓词和
  确定性指标（`tool-executor-metrics`，
  `tool-executor-reset-metrics`）。当配置沙盒策略时没有
  backend，`make-platform-sandbox-backend`选择主机后端。
- 权限注册和审批钩子 API 不变
  （`tool-executor-register-permission`，`tool-executor-find-permission`，
  `tool-executor-remove-permission`、`tool-executor-permissions`、
  `tool-executor-approval-hook`、`tool-executor-set-approval-hook`）。重复
  权限信号`duplicate-tool-permission`；无效的钩子信号
  `invalid-tool-approval-hook`。
- `execute-tool-call (executor tool-call execution-context)` 是稳定的
  执行入口点并委托给`execute-tool-pipeline`，记录
  执行、成功、错误、拒绝的确定性指标，
  取消、超时、未知结果和重试。
- `freeze-tool-arguments` 深层复制/冻结属性列表参数（包括
  嵌套列表、字符串和向量），并且 `tool-arguments-digest` 返回
  其可读表示的确定性 FNV-1a 摘要。

### 集中执行管道

`execute-tool-pipeline` 对每个工具调用强制执行此顺序：

1. 解决 `tool-call-name` 的处理程序（缺少信号
   `unknown-tool-handler`）并验证/规范化反对的论点
   执行上下文定义（如果存在）。
2. 保存执行上下文权限/沙箱/超时槽并绑定
   在执行期间调用的权限，恢复之前的值
   `unwind-protect` 成功或错误。
3. 使用信息 plist 运行预执行瀑布钩子 (`:tool-call`,
   `:definition`、`:permission`、`:arguments`、`:execution-context`、
   `:hook-index`）。钩子返回 NIL 以继续或返回带有替换的 plist
   `:arguments`（在下一次挂钩/批准之前重新验证并重新冻结）或
   `:deny` 加上可选的 `:reason` 来发出守卫审计事件和信号
   `tool-guard-denied`。挂钩失败/无效返回信号
   `invalid-tool-pipeline` 失败关闭。
4. 发出权限审核观察者事件，最终标准化冻结
   论据。
5. 按顺序运行单调的仅拒绝防护。每个人都会收到冻结的参数
   尝试；返回 NIL、返回 `(values nil reason)` 或信号拒绝
   与 `tool-guard-denied` 并发出一个守卫观察者事件。后来的守卫可以
   绝不重新允许被拒绝的呼叫；拒绝时将跳过警卫/批准/处理程序。
6. 解决活动沙箱策略/后端问题。没有政策，就没有沙盒事件
   被发射； `:danger-full-access`报告`:level :none`；一个可用的
   后端发出一个允许的沙箱事件及其执行 plist；失踪的
   或不可用的后端发出 allowed-p NIL 沙箱事件和信号
   `sandbox-unavailable` 在批准或处理程序执行之前。
7. 使用`requires-approval-p`进行权限一次性审批。
   `:ask`发出`approval-request`，最多调用一次钩子并冻结
   参数，并发出 `approval-decision`；缺少钩子、拒绝或 `:never`
   策略发出 `tool-approval-denied` 信号而不调用处理程序。批准
   永远不会通过处理程序尝试重试。
8. 发出带有冻结参数的副作用意图观察者事件，然后
使用新的深层副本调用处理程序，以便以后的处理程序突变不能
   影响审计事实或批准决定。
9. 使用协作取消检查包装处理程序执行，有效
   超时（执行器、定义和执行上下文超时`min`，
   通过平台超时适配器强制执行），重试（`max-attempts` 加
   `retry-p`），以及未知结果语义。安全条件
   （`tool-approval-denied`、`tool-permission-denied`、`tool-guard-denied`、
   `sandbox-denied`、`sandbox-unavailable`、`tool-outcome-unknown`）是
   直接重新发出信号；副作用定义后的其他失败，
   中/高风险权限，或处理主机模式信号
   `tool-outcome-unknown`承载着最初的因。
10. 通过定义（如果存在）验证/投影输出，或者
    格式化非字符串结果；返回模型可见的字符串内容。

观察者事件的顺序为 `:permission` → `:guard` → `:sandbox` →
`:approval-request` → `:approval-decision` → `:side-effect-intent`；代理人
将它们映射到持久会话事件。审计/事件争论总是很深刻的
冻结执行参数的副本。

### 工具权限

`tool-permission` 是由工具 id 键控的显式功能声明，
用 `make-tool-permission` 构造：

- `filesystem-read-roots` 和 `filesystem-write-roots` — 现有列表
  绝对目录，用 `truename` 规范化；
- `process-executables` — 现有绝对非目录路径的列表，其
  规范名称构成可执行白名单；
- `process-working-directories` — 现有绝对规范列表
  允许作为进程工作目录的目录；
- `risk-level` — `:low`（默认）、`:medium`或`:high`；
- `requires-approval-p` — 明确批准标志；有效审批属实
  当标志为 true 或 `risk-level` 为 `:high` 时。

无效的 ID、风险级别、标志、相对/缺失的根、缺失的可执行文件、
或目录作为可执行声明信号`invalid-tool-permission`。
空的能力列表拒绝相应的能力。

### 批准挂钩

`approval-request`携带`tool-call`，可选`tool-definition`，
`tool-permission`，经过验证的冻结参数 plist，以及
`tool-execution-context`。 `approval-hook` 定义
`request-tool-approval (hook request)`通用协议。内置
实现是 `function-approval-hook` （包装函数或 fbound
符号通过 `make-function-approval-hook`), `allow-all-approver`, 和
`deny-all-approver`。钩子返回 true 表示批准，或 `(values nil reason)`
否认；拒绝原因附于`tool-approval-denied`。外部
策略存储或 UI 可以子类 `approval-hook` 而不更改执行器
来电者。 M11增加`:ask`（最多回调一次）和`:never`（失败关闭
无需询问）批准政策。

### 沙盒策略和后端

- `sandbox-policy`（由`make-sandbox-policy`构成）携带`mode`
  （`:read-only`、`:workspace-write` 或 `:danger-full-access`），规范
现有绝对 `workspace-roots` 和只读 `additional-roots`，以及
  `allow-network-p`。 `sandbox-policy-summary` 产生确定性可序列化
  plist。
- `sandbox-authorize-path`在工作空间+附加根下强制执行`:read`
  和`:workspace-write`模式下工作空间根下的`:write`，拒绝写入
  在`:read-only`中，并绕过`:danger-full-access`中的根检查；否认
  信号`sandbox-denied`。边界路径授权同时适用
  权限根和活动沙箱策略。
- `sandbox-backend` 定义泛型`sandbox-backend-name`，
  `sandbox-backend-available-p`、`sandbox-backend-enforcement`、以及
  `sandbox-backend-wrap-command`，返回
  `(values wrapped-program wrapped-arguments enforcement)`。执行清单
  报告`:level`（`:full`、`:partial`或`:none`）、`:mechanism`，以及
  `:available-p`。
- 内置后端：`unavailable-sandbox-backend`（总是失败关闭），
  `macos-seatbelt-sandbox-backend`（用 `sandbox-exec -p` 包装命令
  配置文件），`linux-bwrap-sandbox-backend`（将根部绑在气泡膜中），
  `linux-landlock-sandbox-backend`（需要外部帮助程序可执行文件），
  和`windows-restricted-token-sandbox-backend`（目前不可用
  存根）。 `make-platform-sandbox-backend` 选择 `:darwin` 上的安全带、bwrap 或
  `:linux` 上的锁、`:windows` 上的 Windows 存根或不可用
  其他地方的后端。不可用的机制总是报告`:none`并失败
  关闭。

### 文件系统边界

`boundaries.lisp` 提供使用执行上下文的活动帮助器
权限和沙箱策略和信号`tool-permission-denied`，
`sandbox-denied`，或 `sandbox-unavailable` 结构化阅读器
授权失败：

- `authorize-tool-path (execution-context path mode)`支持`:read`和
  `:write`。它拒绝缺少活动权限、非字符串/非路径名
  值、NUL 字符和相对路径。现有目标通过解决
  `truename` 因此符号链接和 `..` 遍历在其规范中进行检查
  目的地。对于新的写入目标，文件名和现有的规范
  父目录是必需的，并且目标被合并到规范中
  父母。规范目标必须位于规范根下
  通过目录组件前缀匹配读/写根，并且必须满足
  有效的沙箱策略（如果存在）。
- `read-tool-file`授权`:read`，要求目标命名一个正则
  文件，并返回 UTF-8 内容。
- `write-tool-file` 授权`:write`，验证字符串内容并
  `:if-exists`（`:error`默认、`:supersede`、`:append`），需要一个文件
  name，写入 UTF-8，并返回规范路径名。

### 进程边界

`run-tool-process (execution-context program arguments &key directory
environment timeout)`：

- 需要主动许可和绝对`program`，其规范
  `truename` 是与 `process-executables` 条目完全匹配的常规文件；
- 需要一个绝对存在的`directory`，其规范`truename`低于
允许的 `process-working-directories` 根（没有隐式当前
  目录）；
- 要求 `arguments` 是不带 NUL 的字符串列表，并运行
  直接使用命令列表进行编程，无需 shell 解释；
- 永远不会继承父环境。当 `environment` 被省略或 NIL 时，
  仅`((:lang . "C"))`通过；调用者提供的环境必须是
  `(keyword . string)` 对，无 NUL；
- 当沙盒策略处于活动状态且不是 `:danger-full-access` 时，需要
  工作目录要在策略下可读，需要一个可用的
  后端（否则发出 `sandbox-unavailable` 失败关闭信号），并包装
  通过`sandbox-backend-wrap-command`进行命令；
- 强制有效超时（`timeout` 参数或执行上下文超时）以及协作取消。子进程通过
  `run-host-program` 启动（原生适配器使用 `sb-ext:run-program :wait nil`），
  通过私有临时文件捕获输出，取消/超时会杀死后代和子进程树（通过
  `platform-process-kill` 与 `/bin/ps` 发现尽力发送 TERM 然后 KILL），并清理
  临时文件。不支持程序启动的适配器回退到 UIOP 路径，无需取消/超时进程包装；
- 返回 `tool-process-result` 以及退出代码、stdout 和 stderr；发射
  失败或格式错误的进程请求信号`tool-process-error`。
  非零退出代码在结果中返回而不是引发。

这些仍然是进程内处理程序的应用程序层策略：
必须调用文件系统/进程执行、操作系统沙箱后端的帮助程序
仅覆盖包装的子进程，没有 CPU/内存/文件描述符/输出
强制执行资源限制。

## 代理运行时和事件日志（M3，重构的M8）

`ailh-agent`系统实现了有界的、工具调用代理运行时
在 LLM 提供商抽象和工具协议之上。从M8开始，
仅附加`session-log`是模型可见历史的真相来源
和跟踪状态； `conversation` 和 `agent-trace-log` 是兼容性视图
在日志上。

### 对话兼容性视图

`conversation` 是代理拥有的仅附加消息历史记录：

- `make-conversation` 接受初始 `:messages` 和可选的
  `:system-prompt` 作为 `:system` 消息前置；
- `conversation-append-message` / `conversation-append-messages` 追加
  已验证 `message` 个对象；
- `conversation-messages` 返回新的时间顺序列表；
  `conversation-length`和`conversation-last-message`检查状态。

独立对话保留本地消息缓存。当代理附加时
会话日志，缓存被清除，`conversation-messages`源自
`session-log-model-messages`；附加到对话附加一个
`:message` 事件记录到日志中。

### 会话事件模型

`session-event` 是所有运行时事实的可序列化基类。常见
读者是`session-event-type`、`session-event-sequence`、
`session-event-turn`和`session-event-step`。具体事件类型：
- 边界：`turn-start-event`、`turn-end-event`、`step-start-event`、
  `step-end-event`；
- 模型可见的消息：`message-event`，交付`:normal`、`:inject`、
  `:steer`、`:followup`（消息支持`:system`、`:developer`、`:user`、
  `:assistant` 和 `:tool` 角色）；
- 每步工具模式：`tool-schema-snapshot-event`；
- 助理尝试和直播：`assistant-attempt-start-event`，
  `assistant-attempt-end-event`、`assistant-stream-event`（原始流
  块可能是遗留文本/完成事件或 v2 块/增量/使用/完成事件
  带有计时元数据）；
- 工具管道：`tool-call-event`、`permission-event`（其中`outcome`
  `:allowed`/`:denied`), `tool-guard-event` (守卫, 允许-p, 原因,
  冻结参数），`sandbox-event`（模式、后端、强制、允许-p、
  理由、政策概要、论据），`approval-event`，
  `tool-intent-event`、`tool-result-event`（结果`:completed`、
  `:error`、`:denied`、`:cancelled` 或 `:unknown`）；
- 重试/中断/关闭：`retry-event`、`interruption-event`、
  `closer-event`；
- 上下文治理：`compaction-event`（仅记录摘要范围并修剪
  工具结果序列列表），`artifact-event`（不透明定位器，摘要，
  大小、种类、可选源序列）和`instruction-event`（源
  具有被取代的指令序列的开发人员/系统指令消息）。

尝试/重试/中断/工具管道/压缩/工件事件不是
直接模型可见的消息。 `message-event`s，活跃
`instruction-event`消息和`tool-result-event`观测项目
进入模型历史；压缩事件用其记录的事件范围替换
范围开始处的摘要消息，以及修剪后的工具结果项目有界
占位符观察，而原始事实保留在日志中。成功
助理尝试另外附加一个 `message-event` 携带
助理消息；失败或取消的尝试永远不会发生。

### 会话日志和预测

`session-log` 按顺序存储事件，分配连续的从 1 开始的序列
附加数字，并验证事件边界。 `session-log-freeze` 运行
拒绝之前的验证稍后附加 `session-log-frozen`。
`session-log-events` 返回一个新的时间顺序列表。

- `session-log-model-messages` 派生出按时间顺序排列的 `message` 历史
  消息/指令事件和工具结果，应用压缩摘要，
  取代指令过滤和修剪工具结果占位符。
- `session-log-conversation` 返回一个全新的独立对话视图。
- `session-log-project-trace` 将模型/工具步骤引入全新的
  `agent-trace-log`； `session-log-recover` 关闭无与伦比的工具、步骤和
  转动 `:unknown` 结果并关闭而不是重新执行边
  影响。
- `replay-session-log` 返回包含派生的 `session-log-replay`
  对话和跟踪视图。
- `encode-session-event`/`decode-session-event` 和
  `ailh-session` 提供`encode-session-log`/`decode-session-log`
所有运行时和上下文事件的安全 S 表达式往返；已解码
  条件成为`session-replayed-condition`元数据。已注册 descriptor 与 codec
  位于 `ailh-agent-codec`（`src/agent/codec/`）；session 保留公开错误边界和
  兼容性表面。
- `session-log-compaction-state` 导出压缩计数、活动摘要，以及
  从压缩事件中修剪工具结果计数（或保留显式
  `:compaction-state` 元数据以实现兼容性）。

### 代理配置

`agent`（由`make-agent`创建）成立：

- `context`、`provider-id` 和 `model` — 提供者解析和每次尝试
  完成/流式调用使用 `complete-once-with-context` 或
  `stream-once-with-context`；
- `conversation` — `conversation` （或者一个新的种子
  `:system-prompt`)，附于`event-log`；
- `event-log` — `session-log` 事实来源，可选择提供给简历；
- `tool-registry` 和 `tool-executor` — 工具定义和执行处理程序；
- `trace` — 事件支持的`agent-trace-log`；
- `inbox` (`agent-inbox-queue`) — 引导/后续控制队列；
- `hooks` (`agent-hook-set`) — 预处理、准备请求、请求错误、
  助理流和转向停止回调；
- `checkpoint-function` — 在模型请求和工具之前持久刷新回调
  副作用；
- `context-controller` — 可选上下文
  用于请求准备、溢出恢复、响应的治理接缝
  观察和工具输出预测；
- `streaming-p`、`sleep-function` 和 `cancellation-token` — 运行控制；
- `parallel-tool-execution-p` (默认 true) — 连续安排
  `:parallel-safe` 工具在 SBCL 线程上同时调用，同时保持
  确定性事件/结果顺序； `:exclusive` 工具始终按顺序运行；
- `max-turns`（默认 8）、`max-context-recoveries`（默认 2）、`temperature`、
  `max-tokens`、`retry-policy` 和 `timeout` — 运行设置；
- `last-run-state` — 最新的 `agent-run-state`。

设置信号`invalid-agent-configuration`无效。继续使用
现有事件日志和非空对话需要消息等效。
`agent-inject-message` 立即记录注入的用户消息；
`agent-steer-message` 和 `agent-followup-message` 排队消息；
`agent-cancel` 和 `agent-reset-cancellation` 管理合作取消。

### 显式转动/步进状态机

`run-agent (agent &key max-turns hooks cancellation-token)` 强制执行
可重入保护并通过阶段驱动显式 `agent-run-state`
`:idle → :turn-start → :model-step → :tool-step → :turn-end` 和终点站
`:completed`、`:max-turns`、`:cancelled` 或 `:error`。

每个有界回合：

1. 记录`turn-start-event`并将排队的`:steer`消息排出到消息中
   事件。
2. 调用`pre-step`钩子，从派生对话构建请求
   历史和当前工具定义，调用 `prepare-request` 钩子，并且
   记录`tool-schema-snapshot-event`加上型号`step-start-event`。
3. 对于该步骤中的每次重试尝试，重复使用该请求和架构快照。
   每次尝试记录 `assistant-attempt-start-event` 然后
`assistant-attempt-end-event` 带有响应/错误/取消和流
   事件或时间表 `retry-event` 带退避延迟，`retryable-error-p`，
   速率限制 `retry-after`、诊断和 `request-error` 挂钩。
4. 成功后，将记录助手`message-event`和模型`step-end-event`。
   对于流代理，实际流事件（旧版或 v2 块/增量/使用/
   finish chunks）被记录并传递给 `assistant-stream` 钩子，然后
   由`assistant-stream-accumulator`组装成块，工具调用，使用，
   以及助理的回应；不完整的流信号`invalid-stream-event`，
   终端`:error`/提供商错误变成持久的失败尝试，可以
   重试，并且`:aborted`/取消以取消的尝试结束运行/
   步数/转弯记录。对于完成代理来说，一个文本 delta 和 finish 是
   投射到等效的流事件中。
5. 将每个工具调用作为其自己的工具步骤执行。记录工具调用事件
   执行前；执行者观察者回调附加权限结果，
   防护、沙箱、批准请求/决定和冻结参数副作用
   处理程序运行之前的意图事件。连续`:parallel-safe`通话
   （启用后）在带有缓冲审核事件的 SBCL 线程批处理中执行
   按确定的调用顺序重播； `:exclusive` 调用按顺序运行。
   成功/错误/被拒绝/取消/未知结果和`step-end-event`跟随；
   工具执行取消被转换为 `agent-cancelled` 之后
   取消的工具结果和步骤事件是持久的。
6. 当预算剩余时，在无工具转向后耗尽 `:followup` 消息，并且
   继续；否则记录`turn-end-event`并调用`turn-stopping`。
7. 以`:completed`、`:max-turns`、`:cancelled`停止；取消支票
   发生在转弯/尝试/流边界并附加`interruption-event`。
   记录提供者的故障并重新发出信号；工具故障变成错误
   观察，以便模型能够继续下去。

`ailh-llm`仍然暴露`complete-with-context`并且
`stream-with-context` 作为独立重试的便利，但代理运行时
拥有重试调度，因此尝试是持久的步骤事件。

### 结构化步骤跟踪兼容性视图

每个跟踪步骤都是一个 `agent-step` 和 `index`（从 1 开始）、`turn`、`kind`，
`status`（`:ok`、`:error`、`:cancelled` 或 `:unknown`）和可选错误
`condition`：

- `model-step` (`:model-call`) 携带请求和可选响应；
- `tool-step` (`:tool-call`) 携带`tool-call`、原始参数和
  观察结果。

事件支持的跟踪在每个事件上派生通过 `session-log-project-trace` 的步骤
阅读； `agent-trace-add-step` 将手动步骤转换为事件。独立式
迹线保留本地向量并且 `agent-trace-clear` 仍然支持
他们；事件支持的跟踪仅是附加的。

### 运行结果

`agent-run-result` 暴露`final-message`、`stop-reason`（`:completed`、
`:max-turns`，或`:cancelled`），`turns`（已完成的模型步骤），以及
`last-response`。

## 会话保持和重放（M5）

Session是当前早期版本中唯一的业务持久化核心
产品。 M5引入了快照会话/存储； M8/M9/M22 经久耐用
会话事件日志和预测主要运行时路径（代、
日志、校验和、恢复、查询、分叉/导出/重放、固定装置）。背景
是下一节中描述的独立运行时功能，而不是
第二个业务持久化模型； M33 持久性服务是可选的
用于恢复/检查点/租赁的运行时基础设施。

`ailh-session` 系统将代理状态捕获为不可变快照
并将它们保留在可插入存储抽象后面。这取决于代理
运行时并且不会改变代理循环或提供者协议。

### 会话模型

- `session` 持有经过验证的安全`id`（最多 128 个非空字符串
  ASCII 字母、数字、`-`、`_` 或 `.`，不包括 `.` 和 `..`）、元数据
  属性列表、按时间顺序排列的 `message` 对象和按时间顺序排列的
  `model-step`/`tool-step` 对象。
- `make-session` 验证所有字段并复制顶级列表；读者
  `session-metadata`、`session-messages`、`session-steps` 新鲜回归
  列表。 `session-message-count` 和 `session-step-count` 报告大小。
- `session-from-agent`快照`(agent-conversation agent)`消息和
  `(agent-trace agent)`步，无需修改代理；后期代理活动
  不会改变捕获的会话。

### 存储和序列化

- `session-store`定义了一个通用协议：`session-store-save`（upsert），
  `session-store-load`、`session-store-delete`、`session-store-ids`，以及
  `session-store-contains-p`。商店从`context`下解决
  `+session-store-context-key+` 经 `install-session-store` 和
  `context-session-store`；缺少商店信号`session-store-missing`。
- `memory-session-store` 按插入顺序按 id 存储快照
  支持通过`make-memory-session-store :sessions`播种。
- `file-session-store` 每个会话绝对存储一个 `<id>.sexp` 文件
  目录。保存验证 ID，写入临时文件，然后自动执行
  替换目标；列表返回排序后的 id。文件 I/O 失败是
  包裹在 `session-persistence-error` 中，缺少会话信号
  `unknown-session`，以及格式错误的内容信号`invalid-session-data`。
- S-表达式格式包括显式版本标记和编码
  消息、工具调用、完成请求/响应、令牌使用、工具
  定义/参数、跟踪步骤和错误条件类型/消息
  元数据。读取将 `*read-eval*` 绑定到 NIL，使用复制的标准
  可读，拒绝空/尾随数据，验证 ids/版本/形状，以及
  拒绝存储的 id 与请求的 id 不同的文件。
- 序列化条件不能重构为任意条件类；
  它们变成了 `session-replayed-condition` 实例，保留了原始实例
  输入名称和报告文本，同时保留跟踪步骤的 `error` 条件。
- M8 增加 `encode-session-event`/`decode-session-event` 和
  `encode-session-log`/`decode-session-log` 用于代理事件模型，
  完整日志（包括冻结状态），使用相同的安全 S 表达式
  纪律。会话快照仍然是版本 1 消息/步骤快照；
  M9 添加了版本 2 持久事件会话，同时保留快照存储。

### 重播和检查

- `restore-session-conversation` 从会话返回新的`conversation`
  消息； `restore-session-trace`克隆进入新的`agent-trace-log`
  带有时间索引。
- `replay-session` 返回包含会话 ID 的 `session-replay`，
  元数据、恢复的对话和恢复的跟踪。重复回放
  彼此隔离并与会话快照隔离。
- `session-summary` 返回确定性的计数列表（消息、步骤、
  模型步骤、工具步骤、错误步骤、元数据）； `describe-session` 写了一个
  人类可读的摘要到流并返回会话。
- `save-session-with-context`、`load-session-with-context`、
  `persist-agent-session`和`persist-agent-session-with-context`提供
  方便集成，无需将代理循环与持久性耦合。

### 持久会话句柄和后端 (M9)

- `session-backend`是持久能力接缝。后端提供
  会话 ID、存在/删除、查询、快照导入和低级
  加载/追加/同步/实现操作。后端跟踪活跃的作家，以便
  一次只有一个写句柄可以拥有一个会话；读取句柄加载
  物化生成（加上有效的日志记录）到`session-log`。
- `session-handle` 是每会话持久接口。 `open-session-handle`
  接受 `:mode`（`:read` 或 `:write`）、`:metadata`、`:max-pending-events`、
  `:auto-flush`和`:recover`。 Write 处理内存中的追加事件并刷新
  有界批次； `session-handle-flush` 写入并同步待处理事件，
  `session-handle-checkpoint` 在指定边界处刷新，并且
  `session-handle-materialize` 刷新并原子写入一个新的不可变的
  更新元数据时生成。
- `session-handle-read-events`可进行有界检查
  （`:from`/`:to`/`:after`/`:limit`）和`session-handle-read-event-at`；
  `session-backend-query` 按会话 ID 和元数据过滤，而
  `session-log-search`/`session-handle-search` 扫描规范事件文本。
- `session-fork`/`session-handle-fork` 通过剪切序列复制事件，运行
  `session-log-recover` 因此不完整的转弯/步骤/工具事实得到合成
  关闭者，记录`:forked-from`/`:fork-sequence`血统，并留下源头
  不变。 `session-lineage` 读取谱系元数据。
- `make-session-checkpoint-function` 将句柄适配到代理中
  `checkpoint-function`回调。代理在每次模型尝试之前调用它
  在顶级工具副作用处理程序之前，提示持久刷新。

### 文件和内存事件存储（M9）

- `memory-session-backend` 保留每个会话的事件生成和元数据
内存中并支持快照导入；它对于测试和嵌入式很有用
  在没有文件系统状态的情况下运行。
- `file-session-backend` 将每个会话存储在 `<directory>/<session-id>/` 中：
  不可变的 `genN.sexp` 文件保存已检查的生成快照，并且
  `journal.sexp` 在基本生成之后附加校验和事件记录。
  物化写入一个临时文件并自动重命名，同步
  SBCL 上的文件/目录状态，并且从不重写上一代文件。
- 日志加载会验证校验和并忽略无效/撕裂的尾部
  阅读。打开损坏的会话进行写入会截断撕裂的尾部并
  重写有效的日志记录，以便后续追加从干净的状态继续
  日志。恢复附加合成闭合器以获得无与伦比的工具结果、步骤、
  并轮流而不是重新执行副作用。
- 检测并迁移旧版 M5 文件存储（`<id>.sexp` 快照）
  首先写入 `<id>/gen1.sexp` plus 日记，同时保留遗产
  文件以实现兼容性。 `session-backend-import-session` 导入快照
  会话到具有重复/覆盖语义的后端。

### 版本化生成和迁移 (M9)

- `+session-storage-format-version+` 为 2。`encode-session-generation` 且
  `decode-session-generation` 将 `session-generation` 值序列化为
  `(:ailisp-harness-session :version 2 :id ... :metadata ... :generation ...
  :events (...) [:checksum "..."])`；校验和使用确定性规范
  在有效负载上打印和 FNV-1a 64。
- `migrate-session-data` 执行相邻迁移：版本 1 快照是
  解码，用 `session-log-from-snapshot` 转换（交错消息
  和模型/工具步骤进入运行时事件），并编码为版本 2
  几代人。不支持的版本和不相邻的跳转信号
  `unsupported-session-version`。

### 投影、查询和固定装置 (M9)

- `session-log-tool-usage` 按工具汇总工具调用/结果，包括
  正常/错误/拒绝/取消/未知/未解决计数； `session-log-token-usage`
  总结成功的尝试响应使用情况； `session-log-compaction-state` 阅读
  保留的压缩元数据键； `project-session-log` 和
  `project-session-handle` 捆绑消息、跟踪和使用预测。
- `session-log-search` 返回匹配的事件序列号/类型/事件
  扫描规范事件编码； `session-backend-query` 返回排序后的结果
  按 ID/元数据过滤的会话摘要。
- `session-fixture` 捕获会话日志和可选的提供者固定装置，
  确定性序列化，并支持 `save-session-fixture`，
  `load-session-fixture`、`refresh-session-fixture`、以及
  `session-fixture-replay`。 `make-fixture-replay-provider` 构建 LLM 回放
  来自固定装置的提供者。
- `ailh-llm` 添加 `recording-provider`/`replay-provider` 及其
  流对应者。记录捕获完整/流请求、响应、
  错误和流事件作为可序列化的数据；重播验证请求
数据、重播完整响应/错误或流事件和信号
  当脚本出现分歧时，规范的不匹配/耗尽条件。

## 上下文治理、提示组装、压缩和工件 (M10)

上下文是一种独立的运行时功能：它组装提示/部分，
工作区说明、令牌预算、压缩决策和工件
代理运行，通过显式运行时接缝消耗会话历史记录，而不是
拥有事业的坚持。持久的上下文相关事实被记录为
会话事件/预测（例如指令/压缩/工件
事件）。

`ailh-context`系统依赖于内核、工具、LLM和代理。它
实现上下文治理而不使代理运行时依赖于它：
运行时协议（`ailh-agent-protocol`）暴露 `context-controller` 通用接缝，并且
`context-governor` 专门研究它们。

### 快速组装

- `prompt-section` 持有非零符号 `name`、静态字符串或
  上下文解析的函数内容、`cacheable-p` 标志和元数据。
- `prompt-section-registry`保留注册顺序并支持
  `prompt-registry-register`（重复 -> `duplicate-prompt-section`），
  `prompt-registry-replace`、`prompt-registry-retire`、查找、枚举和
  按时间顺序排列的`:replaced`/`:retired`通知。
- `render-prompt-snapshot` / `assemble-prompt` 解析启用非空
  将上下文的部分放入不可变的`prompt-snapshot`携带有序
  部分记录、组合文本、通知和确定性摘要
  有序名称、文本、可缓存性、元数据和通知。变化动态
  上下文内容更改摘要；相同的输入产生相同的结果
  缓存安全的快照。 `prompt-snapshot-message` 将快照文本转换为
  系统/开发者/用户消息。
- 注册表可以安装在`+prompt-registry-context-key+`下的上下文中
  使用 `install-prompt-registry` 并使用 `context-prompt-registry` 检索。

### 工作区指令链

- `load-workspace-instruction-chain` 在一个目录中从根目录到目标目录
  工作空间根目录，读取配置的文件名（默认`AGENTS.md`，
  `AGENTS.txt`，`AGENTS.lisp`）按确定顺序。规范路径和
  符号链接目标必须保留在根目录内；简单的文件名经过验证
  反对遍历。
- 读取受每个文件和整个链的限制；截断的内容和链
  已标记。每个`workspace-instruction`记录规范路径、名称、
  内容、摘要、大小、截断和元数据。
- `workspace-instruction-message` 创建源`:developer`（或
  可配置）消息； `record-instruction-chain` 附加耐用
  `instruction-event` 条记录。 `workspace-instruction-loader` 重新加载
  `refresh-workspace-instructions` 具有基于摘要的变化检测，以及
  `sync-workspace-instructions` 仅附加已更改的源代码 `supersedes`
  指向先前活动事件的链接以及已删除文件的停用消息。
  投影会跳过被取代的指令，同时保留完整的日志历史记录。
### 代币预算和计量

- `context-budget` 定义每个模型的上下文窗口、输出保留和
  压力/临界阈值； `context-budget-registry` 映射模型字符串
  到默认预算。
- `token-meter` 结合了保守的字符/消息/工具开销
  启发式（或自定义估计器）与记录的提供者使用锚点
  `token-meter-record-usage`。校准比率至少被限制在 1.0
  因此锚点永远不会使估计变得不那么保守，并且锚点是有界的。
- `estimate-text-tokens`、`estimate-message-tokens`、
  `estimate-tool-definition-tokens`和`estimate-request-tokens`产生
  确定性估计。 `token-meter-pressure` /
  `context-budget-pressure` 返回 `:normal`、`:elevated` 或 `:critical`
  具有比率、估计令牌、可用令牌和阈值的级别。

### 工件、内容存储和溢出策略

- `artifact` 是具有不透明 `artifact://<id>` 定位器的不可变元数据，
  种类、媒体类型、容量、摘要和元数据。 `content-store-put` /
  `content-store-attach` 是内容寻址和确定性的；重复的
  content 在内存存储中返回相同的工件。
- `content-store` 具有内存中和文件支持的实现
  `content-store-get`、`content-store-exists-p`、`content-store-delete`。
  文件存储在其目录下自动写入内容寻址文件。
- `spill-policy` 控制超大内容溢出。 `spill-content` 和
  `spill-tool-output` 返回工件以及检索指导
  当内容超出内联限制时进行有界预览；少量内容残留
  内联。 `artifact-retrieval-guidance` 记录不透明定位器和
  `content-store-get`检索路径。
- 工件有效负载存在于内容存储中；耐用`artifact-event`
  记录携带定位器/摘要/大小/种类和可选源序列，因此
  引用可以在重播和文件持久性中保存下来。

### 仅日志压缩和溢出恢复

- `compaction-event` 记录区域压缩 (`start-sequence`/
  `end-sequence`，摘要消息）或工具结果序列的修剪
  (`pruned-sequences`)，加上策略(`:region`，`:prune`，`:overflow`，
  `:manual`）、原因、工件参考和元数据。之前的日志事件是
  从未改变； `session-log-append` 验证序列参考、工具结果
  修剪目标和不重叠的范围。
- `compaction-policy` 控制保留（`keep-recent-turns`，
  `keep-recent-events`，`keep-recent-tool-results`），修剪启用，
  摘要限制/前缀，以及可选的摘要器。
  `summarize-compaction-region` 是一个通用能力接缝
  确定性提取默认值，包括消息、指令、工具
  调用、工具结果和之前的摘要行。
- `compact-region` 显式地将序列范围压缩为摘要消息；
  `prune-tool-results` 追加剪枝事件； `compact-now` 强制修剪和
  自动旧区压缩； `compact-if-needed` 仅作用于非正态
象征性压力，如果有压力，首先修剪并压缩旧区域
  仍然存在。 `request-with-log-messages` 从预计日志重建请求
  历史。
- 上下文溢出按`context-overflow-kind`/分类
  `context-overflow-condition-p` 对应 `provider-context-overflow-error`，HTTP 413
  映射和消息模式（`context length`、`context window`、
  `context_length_exceeded`，令牌限制短语）。提供商错误图
  `:context-overflow` 和状态 413 至 `provider-context-overflow-error`。
- `context-governor` 集成了计量、压实和溢出存储：
  在模型请求之前，它运行 `compact-if-needed`；成功回复后
  它记录代币使用锚点；当上下文溢出时，它会强制 `compact-now`
  使用 `:overflow` 策略并在历史记录发生时返回替换请求
  减少；在记录工具结果之前，它会溢出过大的观察结果并且
  返回代理的工件元数据以附加 `artifact-event`。
  代理使用 `max-context-recoveries` 运行绑定溢出恢复重试，并且
  记录成功上下文恢复的零延迟`retry-event`s。

## 技能、工作流程和子代理 (M6)

`ailh-orchestration`系统依赖内核、工具、LLM、代理、
和会话（M15 中添加的会话依赖项）。它提供技能、工作流程、
子代理、任务/计划/作业原语和持久的编排记录
无需修改代理循环。原始 M6 功能扩展为
下面的 M15 部分。

### 技能

- `skill` 持有非零符号 `id`、非空 `name` 和 `instructions`，
  `description`、关键字符号和元数据 plist。 `make-skill` 验证
  领域； `skill-keywords`/`skill-metadata` 返回新副本。
- `skill-registry` 按注册顺序中的 id 存储技能
  `skill-registry-register`（重复 -> `duplicate-skill`），
  `skill-registry-find`、`skill-registry-remove`、`skill-registry-skills`、
  `skill-registry-ids`和`resolve-skill`（未知 -> `unknown-skill`）。
- 选择是确定性的：`select-skills`小写提示并得分
  关键字子字符串匹配（权重 2）、id 子字符串匹配和名称
  子串匹配；联系保留注册顺序。 `select-skill`退货
  顶级匹配或 NIL；可选 `:limit` 必须是正整数。
- `render-skill-prompt` 在提示前加上 `Skill: <name>`、说明、
  和一个空行。
- 加载：`load-skill-file`读取属性列表`skill.sexp`描述符
  `*read-eval*` 禁用和尾随数据拒绝。接受的密钥为 `:id`
  （必填）、`:name`、`:description`、`:keywords`、`:metadata`，以及
  `:instructions` 或 `:instructions-file` 之一；指令文件必须是
  描述符旁边解析的安全裸文件名。描述符格式错误
  信号`invalid-skill-descriptor`； I/O 故障信号`skill-load-error`。
  `discover-skill-files` 找到已排序的直接子目录 `skill.sexp` 文件
  通过名称字符串； `load-skill-registry` 加载并注册按 id 排序的技能。
- 上下文助手：`+skill-registry-context-key+`、`install-skill-registry`、
  和 `context-skill-registry`（缺失 -> `skill-registry-missing`）。

### 工作流程

- `workflow-step` 可容纳 `id`、`description`、`prompt` 模板，可选
  `skill-id`，可选的`max-turns`，以及元数据。 `workflow` 持有 `id`，
  `description`，独特步骤的非空列表，可选工作流程
  `max-turns`，以及元数据；重复步骤 ID 信号
  `duplicate-workflow-step`。 `workflow-registry` 支持注册/查找/
  删除/列出重复 ID 上带有 `duplicate-workflow` 的内容。
- `render-workflow-prompt` 替代 `{{input}}`、`{{previous}}`，以及
  `{{step:ID}}`（匹配步骤 id 符号名称，不区分大小写）
  输出列表；空/未知/未闭合占位符信号
  `invalid-workflow-template`，而无效参数类型信号
  `invalid-workflow-execution`。
- `run-workflow` 验证参数，然后按顺序运行步骤。对于每个
  步骤它呈现提示，前缀来自已解决技能的指令
  （显式 `:skill-registry`，否则 `skill-registry-missing`），调用
  注入代理工厂为`(factory step rendered-prompt)`，附加一个`:user`
  带有渲染提示的消息，并使用有效的命令运行返回的代理
  最大匝数 `(or step-max-turns workflow-max-turns)` （或代理默认值
  两者均为零）。
- 每个步骤都会产生一个`workflow-step-result`（步骤、步骤id、索引、渲染
  提示、输出、代理运行结果、状态 `:ok`/`:error`、条件）。的
  第一个错误停止执行并返回 `workflow-run-result` 并停止
  原因`:error`，累计步骤结果，之前的最终输出，以及
  错误情况；所有成功运行返回 `:completed` 以及最终输出。

### 子代理

- `subagent`指定`id`、`provider-id`、`model`，可选`system-prompt`，
  `tool-registry`、`tool-executor`、`max-turns`（默认 4）、`max-tool-calls`
  （默认 8；无限制）、`temperature`、`max-tokens`、`retry-policy` 和
  `timeout`；无效设置信号`invalid-subagent`。
- `make-isolated-subagent-context` 创建一个新的 `context` 包含一个新的
  提供者注册表中填充了父母的提供者（如果存在）；其他
  父条目不会被复制，子突变不会影响父条目。
- `run-subagent` 验证参数，创建一个新的子上下文（默认
  隔离上下文或显式`:context-factory (parent subagent)`），包装
  内部`budgeted-tool-executor`中的子代理工具执行器，创建一个
  `agent` 与 `max-turns`，附加 `:user` 任务消息，并运行它。
  预算执行程序对允许的工具调用和信号进行计数
  `subagent-budget-exceeded`（种类/限制/已使用/工具 ID）当 `max-tool-calls` 为
  超过；代理将其记录为工具错误观察并继续，
  当达到工具预算时，结果报告 `budget-exceeded-p` 或
  `run-agent`停在`:max-turns`。
- `subagent-run-result`公开子代理ID，任务，状态（`:ok`/`:error`），
条件、代理运行结果、输出、停止原因、轮次、工具调用计数、
  Budget-exceeded-p、创建的代理和子上下文。执行错误有
  捕获状态为`:error`；无效的调用参数/上下文工厂是
  验证或捕获为`invalid-subagent-execution`。
- `run-subagent-tasks` 按顺序单独运行任务字符串列表
  具有新背景和预算的孤立调用，返回结果
  订单。

## Orchestration 2.0：目录、持久记录、托管子代理、工作流程 (M15)

### 通用持久扩展事件

`extension-event`（代理事件模型，由会话编码/解码
序列化）带有非零符号`kind`，安全可序列化`data`
（符号/字符串/实数/NIL/T 的正确嵌套列表），以及可选的 `source`。
扩展事件仅记录：它们不贡献模型消息，
被恢复/预测跳过，通过会话确定性往返
日志/装置，并让编排子系统投射持久状态，而无需
将代理事件模型耦合到域类。

### 分层技能目录和惰性加载器

`skill-layer` 命名一个具有优先级的目录（标准`:bundled` 0，
`:user` 10、`:local` 20、`:project` 30；未知 100，允许显式覆盖）。
`make-skill-catalog`拥有范围`skill-registry`和图层列表；
`skill-catalog-reload` 从低到高扫描层，拒绝重复的 id
层，较高层覆盖较低层，记录每个 id 的出处，并构建
确定性的 ID 排序本地注册表，同时保留范围覆盖。
`skill-catalog-add-layer`/`remove-layer`/`invalidate`凹凸单调
可见度修正；图层编辑后重新加载是明确的。

`render-skill-catalog` 发出仅元数据的面向模型的文本（id/name/
描述/关键字）。 `inject-skill-catalog` 附加替代
`instruction-event`来源`"skill-catalog"`携带修订/摘要/ID
元数据丢失/过时（或强制）； `skill-catalog-injected-p`比较
最新的目录说明元数据，以及
`invalidate-skill-catalog-visibility` 进行修订并注入新鲜感
取代消息。惰性 `:skill` 工具验证字符串 id，解析它
从目录中不区分大小写（包括范围覆盖），并返回
完整的技能说明； `install-skill-loader` 注册其定义并
`make-skill-loader-executor` 创建处理程序执行器。

### 持久任务 DAG

`task-record` 存储非空字符串 id、标题/描述、RFC 生命周期
状态（`:created`/`:queued`/`:assigned`/`:running`/`:waiting`/`:paused`/
`:completed`/`:failed`/`:cancelled`/`:blocked`；遗产`:pending`/`:in-progress`
保持接受），输入，指定代理 ID，父任务 ID，`blockedBy`
任务 ID 字符串、可选所有者、`task-result` 结果、结构化错误、
预算快照、截止日期、创建时间、咨询写入范围字符串、修订、
和元数据。 `task-store` 以会话日志或写入句柄为目标并追加
`:task`扩展事件（`:created`/`:updated`，可选先前状态/
原因元数据）并通过句柄进行刷新。

`valid-task-transition-p` 和 `task-terminal-status-p` 强制执行 RFC-0003
转接表（终端`:completed`/`:failed`/`:cancelled`无出站
过渡；允许无操作相同状态更新）。 `task-store-update`
强制转换，当 RFC 任务完成时需要 `task-result`，并且
当任务失败时需要一个结构化错误；生命周期助手
`task-store-queue`、`task-store-assign`、`task-store-start`、`task-store-wait`、
`task-store-pause`、`task-store-resume`、`task-store-block`、
`task-store-requeue`、`task-store-complete`、`task-store-fail`、
`task-store-cancel`和`task-store-transition`驱动显式转换。
`task-result` 使用安全方式公开任务 ID/状态/内容/工件/元数据
plist 往返。调度程序通过以下方式推进 RFC 任务
创建→排队→分配→运行并记录完成结果或结构化
失败；遗留任务保留 M35 `:pending`→`:in-progress`→`:completed`/
`:blocked`行为。恢复扫描所有非终端任务状态。

`project-tasks`/`task-projection` 折叠创建时每个 id 的最后一条记录
订单。 `task-store-create` 拒绝重复项，验证阻止程序的存在以及
周期； `task-store-update` 需要 `:expected-revision`（CAS；陈旧 ->
`task-revision-conflict`) 并重新验证参考文献/周期/修订增量；
`task-store-query`支持status/owner/`:ready-only`（所有拦截器已完成）。
模型工具 `:task_create`、`:task_update`、`:task_query` 验证不受信任
通过工具管道和渲染/创建/更新/查询任务状态的参数
（包括生命周期字段）； `make-task-tool-executor` 捆绑处理程序。

### 规划、目标和后台工作

- 待办事项：`write-todos` 附加持久的 `todo-write` 扩展事件
  已验证的项目列表； `project-todos` 返回最新副本。 `:todo_write`
  工具/处理程序包装了这个。
- 软计划模式：`enter-plan-mode`/`exit-plan-mode`追加`plan-mode`事件；
  `plan-mode-p` / `plan-mode-state` 投影最新的标志/原因/摘要。
  `:exit_plan` 工具/处理程序退出并带有摘要。模式是建议性的。
- 目标：`set-session-goal`、`continue-session-goal`、
  `complete-session-goal`、`cancel-session-goal` 追加 `goal` 事件；
  `session-goal` 项目当前目标状态/延续/最后原因/
  总结； `goal-continuation-message` 产生继续提示。目标
  存在于同一会话日志中并在完成后拒绝继续。
- 后台作业：`job-manager`通过日志/句柄注册作业
  可调用函数、种类、元数据和有界输出限制；生命周期
  扩展事件记录`:registered`、`:started`、`:settled`（有错误或
  结果总结）。 `background-job` 存储状态、结果、条件和
  有界输出环由 `job-emit-output` 供电。 `job-manager-run-job` 运行
  注册作业同步到已结算状态； `job-manager-schedule` 添加一个
  `job-schedule` 具有到期日和可选间隔； `job-manager-run-due-jobs`
由于一次性计划而引发火灾并重新排队重复计划（留下
  为下一次发生的作业注册）。 `:job_list`、`:job_status`、
  `:job_run` 工具公开主机状态。

### 托管子代理：提供者、持久性、分叉和控件

`subagent-provider`/`local-subagent-provider` 在 a 中公开命名提供者
`subagent-provider-registry`；管理器默认寄存器`:local`（spawn）和
`:fork`（分叉）提供商。适配器泛型 `subagent-provider-open-session`
（准备持久会话状态）和`subagent-provider-run`（执行句柄）
形成外部 ACP/Codex/Claude/DSH 型适配器的可选接口。
`subagent-manager` 拥有提供者注册表，一个会话后端（默认
内存），`max-active-subagents`，`max-depth`，默认上下文/范围，以及
名称/会话 ID 句柄映射。

`subagent-manager-spawn` 验证名称/任务/规范/提供者、父级查找、
深度 (`> max-depth` -> `subagent-depth-exceeded`), 有效容量
(`>= max-active-subagents` -> `subagent-capacity-exceeded`), 标识符
唯一性，有效范围，并通过同步打开子会话
启动 SBCL 工作线程之前提供程序（否则同步回退）。
本地生成打开一个带有子代理元数据的新写入会话句柄；本地分叉
需要分叉提供者和源会话 ID 并使用 `session-fork` 进行复制
历史/血统进入新的子会话。本地运行在上构建代理
会话日志（系统提示注入分叉历史记录），检查点
句柄，使用句柄取消令牌运行，持续 `:subagent`
启动/解决扩展事件，刷新/关闭句柄，并返回
`subagent-run-result` 扩展名称/会话 ID/深度/分叉-p；取消
运行以状态 `:cancelled` 和 `agent-cancelled` 条件稳定。

处理公开状态/结果/代理/会话/范围/令牌/中断元数据；
`subagent-wait` 轮询直至解决并返回结果； `subagent-cancel`
取消合作代币； `subagent-interrupt` 设置中断和
取消； `subagent-send-message` 附加持久的 `:steer`/`:inject`/
`:followup`/`:normal` 用户消息事件发送到活动子日志并刷新。
`subagent-manager-find` 按名称或会话 ID 解析； `subagent-manager-names`
和 `subagent-manager-session-ids` 保留生成顺序； `subagent-lineage`
公开分叉元数据。

### 持久工作流程运行、取消、批准和恢复

`workflow-step`增加可选的`output-parser`； `workflow-step-result` 添加
`structured-output`； `workflow-run-result` 添加 `run-id` 并且
`structured-outputs` 列表。 `run-workflow`接受可选的`:event-log`
（`session-log`或写`session-handle`），`:run-id`，`:cancellation-token`，
和`:approval-hook`。 Run/step生命周期被记录为`:workflow`扩展
事件（`run-started`、`run-resumed`、`step-started`、`step-finished`、
`run-finished`) 带有状态/停止原因/下一步索引/条件文本和
结构化输出。

`project-workflow-runs`/`project-workflow-run` 确定性折叠事件
进入运行状态（状态、下一个未完成的步骤、步骤结果、结构化输出、
最终输出）。在每个步骤之前，循环都会检查取消标记；一个
在步骤之前或期间取消记录步骤/运行取消并返回
`workflow-cancelled`。批准挂钩接收工作流程/运行/步骤/索引/提示/
输入上下文，并可能有理由拒绝，产生状态 `:approval-denied`
和`workflow-approval-denied`。步骤错误保留先前的行为（首先
错误停止运行），同时记录持久错误事件。 `resume-workflow`
需要事件日志和运行 ID，拒绝已完成/未知/不匹配的运行，
恢复先前成功的步骤结果/输出/结构化输出，附加
`run-resumed` 事件，并从预计的下一步继续，无需
重新运行已完成的步骤。

## 应用程序服务层和控制/CLI 分解 (M29)

M29 通过显式将控制主机和 CLI 转变为瘦传输/UI 层
服务：

- `ailh-services`拥有安全的`headless-profile`加载器，CLI
  附件策略，以及包装`control-host`的`application-service`，
  可选配置文件和运行时。组件对象分离会话、代理、
  批准/问题、编排、管理、诊断、事件、运输、
  和出口责任。 `application-service-*` 代表们保留
  现有的控制主机 API 行为，同时允许 CLI、协议和
  嵌入器依赖于一个外观而不是运行时/管理/可观察性
  内部结构。 `ensure-application-service` 接受服务、配置文件或控制
  主机向后兼容。
- `ailh-control`将`control-host`核心状态保持在`host.lisp`并且
  移动会话、批准/问题、代理/运行、编排、诊断和
  请求将代码分派到`control/services/`下的域文件中，同时
  保留公共符号和行为。
- `ailh-cli` 没有进程全局 `*cli-*` 动态变量。每个
  调用构建一个`cli-context`（选项、流、配置文件覆盖、
  拥有的运行时跟踪、TTY/interactive/json 标志、事件回调、
  工作区根），每次交互式/一次性运行都会构建一个 `cli-session`
  （上下文、配置文件、服务、代理/会话 ID、渲染器、取消状态）。
  取消处理程序捕获显式取消状态而不是全局取消状态。
  CLI 处理程序和渲染器仅调用应用程序服务包装器；简介和
  附件代码移至服务，CLI 为 API 重新导出相同的符号
  兼容性。
- `ailh-protocols` 控制适配器、ACP 和 SDK 服务器接受其中之一
  `:host`或`:service`；适配器请求/跟随/光标跟踪经过
  应用程序服务门面。现有的 `:host` 调用者保持兼容。
- 大型模块沿域边界分割，无需更改包
  API：MCP 配置/客户端/功能、LSP 配置/功能、工作流程
  定义/运行、产品运行时/工具和代理循环步骤/转弯循环。
- M29测试涵盖门面、服务强制、协议服务构建、
  显式 CLI 状态/边界检查、控制/服务模块存在以及
分割文件大小限制。 `:ailh-services` 和 M29 架构
  检查补充了现有的控制、CLI、Emacs、ACP 和 SDK 套件。

## 模型网关和可观测性仪器（M31）

M31 提供独立于提供商的`model-gateway` 和结构化遥测
模型调用关键路径上的上下文，然后通过以下方式传播相关性
代理、工具、集成、执行和会话事件。

### 遥测系统 (`src/foundation/telemetry/`)

- `ailh-telemetry`在`llm`之前加载并且仅依赖于主
  系统和平台。它定义了`telemetry-context`（trace、span、parent
  跨度、相关性、会话、代理、运行、任务、运行时和请求 ID 加
  元数据）、子/覆盖传播和公共 `with-telemetry-context` 绑定宏；
  原始 `*telemetry-context*` 动态变量属于内部实现。
- Span/metric/log记录是经过验证的CLOS对象，具有安全的数据plist
  交涉。 `telemetry-collector` 提供有界线程安全
  缓冲区、掉落计数器、运行状况、清除/刷新/关闭和导出器通用
  协议； `call-with-telemetry-span`/`with-telemetry-span` 绑定孩子
  上下文，记录状态/持续时间/错误，并保留多个值。
- 导出器是实现 `initialize-telemetry-exporter` 的可选插件，
  `export-telemetry-spans/metrics/logs`，健康，处置。核心系统
  不附带 OTLP 依赖性。

### 模型网关和瘦提供商

- `model-request-context`记录请求生命周期/归因状态：
  提供者/模型选择、尝试、重试、回退、使用/来源、成本、
  完成原因、错误、持续时间、流指标和相关字段。
- `model-gateway` 拥有有序中间件（`model-middleware` 和函数
  适配器）：默认请求截止日期验证、提示/累积令牌
  预算、遥测元数据以及自定义中间件。完成和
  当能力元数据时，流式传输验证提供者/模型能力范围
  存在，通过 `routing-provider` 后备（如果适用），应用
  重试策略，验证响应/流类型和帐户提供商或
  确定性的估计使用量和可选的用户配置的定价成本。
- 模型能力元数据、提供者自省泛型和路由/
  后备策略现在位于`ailh-llm`（`src/llm/model-capability.lisp`，
  `src/llm/routing.lisp`）。 `ailh-providers` 进口/再出口那些
  符号并仅保留具体的 HTTP/SSE 适配器和特定于提供商的
  配置。现有的 `complete-*`/`stream-*` 上下文助手和路由
  提供者委托给网关。
- `gateway-complete`、`gateway-stream`、`gateway-stream-v2`、`gateway-health`、
  `gateway-resolve-model`、`gateway-pricing`、`gateway-close`、以及
  `install-model-gateway`/`context-model-gateway`构成公共网关API。
  运行时程序集在其上下文中安装网关并使用网关支持的
  MCP 采样助手；网关诊断显示在运行时报告中。

### 相关性和检测

- 代理运行绑定根遥测上下文并记录运行、转弯、模型步骤、
和工具步骤跨度加上代理计数器；工具执行记录
  `tool.execute`跨度和`tool.executions`度量； MCP/LSP请求记录
  请求跨度；浏览器、计算机使用、终端、工作树和 `run_code`
  操作记录执行跨度/指标。并行工具工作者传播
  将捕获的遥测上下文和收集器放入工作线程中。
- `session-event` 具有可选的跟踪/跨度/相关槽标记在附加上
  从当前的遥测环境。 `encode-session-event` 发出这些键
  仅当存在时，因此遥测上下文和现有 v1 之外的事件
  装置保持字节兼容；解码恢复可选字段。
- 现有会话日志 OTLP 日志/跟踪/指标导出未更改。可选的
  `src/control/observability/telemetry-bridge.lisp` 添加 `otlp-telemetry-exporter`
  通过共享 HTTP 实现通用遥测导出器方法
  传输收集的跨度、指标和日志，无需添加提供程序
  或传输实现依赖性。

### M31 的边界和限制

- 遥测仍然是一个具有同步刷新的进程内有界记录器；
  保留缓冲区以供检查（调用者可以清除或关闭），并且
  没有后台导出守护程序/重试队列或持久跟踪存储。
- 当提供商未公开​​任何功能条目时，功能元数据是建议性的；
  定价估算使用用户配置的费率，并且绝不是提供商发票。
  预调度取消仍然由流守卫强制执行，因此现有
  流创建行为被保留。
- 代理/会话相关字段从当前动态附加
  背景；跑步前创建的事件（例如初始对话
  预测）仍然不相关。 OTLP protobuf/gRPC 仍然不受支持。

## 统一执行后端和安全管理器（M32）

M32 将安全策略决策与执行机制分开，并将
每个工具、流程、终端前面的单个故障关闭决策点，
浏览器/计算机和工作树操作。

### 安全经理 (`src/execution/security/`)

- 新的`ailh-security`系统仅依赖于主系统和
  平台。它定义了`security-principal`，`security-request`（动作，
  资源、工具 ID、权限、沙箱策略、风险级别、批准标志、
  元数据），`policy-decision`（`:allow`，`:deny`，`:require-approval`，
  `:allow-with-constraints`加上原因、匹配规则、义务、批准
  标志，审核级别），`security-policy`，以及线程安全`security-manager`。
- `evaluate-policy` 结合基线决策（高风险/需要批准
  工具调用需要批准；其他操作允许详细执行
  继续）并制定优先政策。限制性优先获胜
  (`:deny` > `:require-approval` > `:allow-with-constraints` > `:allow`);
  匹配的策略 ID 和义务被合并，并且策略无法扩展
  授权。 `register-policy`/`remove-policy`/`find-policy`,
  `explain-policy-decision`和`combine-policy-decisions`是公共的。
- `security-manager` 安装在内核上下文中
  `install-security-manager`/`context-security-manager` 并注入工具中
  执行器、执行服务和高级执行包。政策是
  返回决策或决策 plist 的普通回调；失败的决定
  信号结构化安全条件。
- 能力生命周期（`capability.lisp`）：`capability`记录id、发行者、
  主题、资源、操作、约束、发布/到期时间戳、委托
  策略、父/撤销 ID、撤销状态、撤销策略
  （默认`:prevent-new`、`:cancel-active`或`:terminate-active`），以及
  元数据。 `issue-capability`、`register-capability`、`find-capability`、
  `list-capabilities`、`revoke-capability`（可选级联到后代
  覆盖每次调用策略），`delegate-capability`（更窄
  操作/约束/到期和有界 `:max-depth`/`:actions` 委托
  策略，继承撤销策略），`validate-capability`（主题/
  资源/操作、操作/资源前缀/会话/任务/代理约束、
  到期、撤销和祖先撤销/到期），以及
  支持`effective-capabilities`。 `make-capability`、`issue-capability`、
  和`delegate-capability`接受`:session-id`/`:task-id`/`:agent-id`
  合并到约束中的方便关键字，以及 `capability-constraint`
  读取绑定值。 `register-capability-revocation-listener`/
  `unregister-capability-revocation-listener` 通知已注册的回调
  撤销状态提交后`(capability policy reason)`。代表团
  评估 `:capability-delegate` 的安全管理器策略（父级
  主体）和`:capability-grant`（目标主体），信令
  `capability-delegation-denied` 做出否定决定。条件包括
  `capability-invalid`、`capability-denied`、`capability-expired`、
  `capability-revoked`和`capability-delegation-denied`。

### 执行核心和服务（`src/execution/execution-core/`）

- 新的`ailh-execution-core`系统依赖于主系统，
  平台、安全。它定义了`execution-profile`（隔离级别
  `:L0`–`:L5`，允许的操作，文件系统/网络/进程/资源/秘密/
  审核策略、默认/可信/受限 shell/浏览器沙箱工厂），
  `execution-request`、`execution-result` 和 `execution-backend` 以及
  通用生命周期和操作（`initialize-backend`、`start-backend`、
  `stop-backend`、`dispose-backend`、`ensure-backend-started`、
  `backend-health`、`backend-capability-descriptor`、`execute`、
  `cancel-execution`、`execution-status`、`terminate-execution`、
  `collect-execution-output`、`cleanup-execution`）。
- `function-execution-backend` 使回调函数适应协议；
  基地`execute`因缺失/拒绝决策、个人资料违规而无法关闭，
  不支持的操作、未运行/已处置/不可用的后端以及所有
  后端共享相同的`execute :around`授权门，因此后端
无法授予自己许可。
- `execution-service` 拥有后端注册表、默认配置文件、安全性
  经理和`execution-usage-ledger`。 `execute-with-service` 验证
  配置文件，验证针对服务的任何请求 `capability-token`
  安全管理器，评估或组合请求的安全决策
  服务管理器（限制性决策失败关闭），选择/自动启动
  一个后端，自动保留后端执行能力，注册
  主动执行（`execution-service-active-executions`），路由执行，
  将实际标准化使用提交到分类帐，强制配置文件/请求
  资源限制（`resource-limit-exceeded`），并附加结果元数据。
  后端发生故障时，预留将作为一次执行提交
  重新抛出之前尽力而为。该服务安装了一项功能
  其安全管理器上的撤销侦听器：撤销功能
  政策 `:cancel-active`/`:terminate-active` 调用
  `execution-service-cancel-capability`，调用所属后端
  `cancel-execution`/`terminate-execution` 用于活动请求的钩子（后端
  每个请求都会隔离错误），而 `:prevent-new` 留下活动请求
  运行并阻止新的。 `execution-service-health` 和
  `close-execution-service` 公开后端/账本状态，删除监听器，
  并处置后端； `install-execution-service`/`context-execution-service`
  将服务注入到内核上下文中。
- `execution-result` 带有可选的 `resource-usage` 以及开始/完成
  时间戳和持续时间； `execution-result-usage` 提取标准化
  `:executions :turns :tool-calls :tokens` 加上后端指标
  (`:cpu-time :wall-clock-time :memory-bytes :disk-bytes :output-bytes
  :network-bytes :process-count :artifacts`) 来自槽或结果元数据。
  `function-execution-backend` 自动测量挂钟持续时间
  并用 `:wall-clock-time` 填充无资源的后端；本地进程
  处理程序报告 `:wall-clock-time`、`:process-count` 和 `:output-bytes`。
  每个后端、每个主体 `execution-usage-ledger` (`ledger.lisp`) 条记录，
  以及每个代理对有界序列编号记录的使用情况，计算
  剩余/耗尽的后端预算 (`execution-budget-exceeded`)，并公开
  `execution-usage-ledger-record/check/reserve/records/snapshot/data/from-data/reset`。
  预订是 `execution-reservation` 原子创建的对象
  `execution-usage-ledger-reserve`（待定预订不计入有效
  预算并可通过`execution-usage-ledger-reserved-usage`/查看
  `execution-usage-ledger-reservations`), 最终确定
  `execution-usage-ledger-commit`（返回更新的用法和记录序列，
  拒绝超出预算的实际值而不进行记录）或通过
  `execution-usage-ledger-release`。服务成果包括
  `:execution-backend-id`、`:execution-usage`、以及
  `:execution-usage-sequence` 用于编排反馈的元数据。要求
`:resource-limits`键必须是非负实数值的关键字；的
  服务将配置文件限制和请求限制（请求覆盖）映射到
  账本资源键 (`:max-output-bytes` → `:output-bytes`, `:max-tokens` →
  `:tokens`，以及其他标准指标）和信号
  `resource-limit-exceeded` 包含后端 id、资源、已使用、限制和原因
  提交实际使用后。

### 工具管道和内置执行迁移

- `src/tools/` 取决于安全性和执行核心。 `tool-executor`
  和 `tool-execution-context` 携带显式安全管理器，
  安全决策和执行服务字段（无全局变量）；
  `security-policy-denied` `tool-permission-denied` 的子类
  附决定。管道评估`:tool-call`政策决定
  在预执行钩子之后，在守卫/沙箱/批准之前，保留现有的
  观察者事件排序；需要批准的决定（包括政策
  `:require-approval`) 完成现有的一次性审批流程。
- `authorize-tool-operation` 是常用的边界决策助手
  文件系统路径授权、进程准备和 Web 网络检查。
  流程决策可以携带 `:timeout`/`:timeout-seconds` 和
  `:max-output-bytes` 义务，绑定准备好的流程调用。
  本地进程后端（`function-execution-backend` id
  `:local-process`) 通过以下方式执行准备好的流程
  `run-tool-process`/`execute-with-service`；一个新的本地流程服务是
  当调用者没有运行时服务时使用，保留现有的工具错误
  条件和结果形状。
- `src/tools/execution-adapters/` 寄存器 `:terminal`、`:browser`、`:computer`、`:worktree`、
  以及共享执行服务上的`:local-process`后端。终端，
  浏览器/计算机使用和工作树外观功能保持其遥测
  跨度/指标，评估安全管理器，通过后端路由
  协议，并解包 `execution-result` 值。内置处理程序传递
  通过浏览器/计算机/终端操作激活工具执行上下文
  网络/浏览器网络检查请咨询安全经理。 `run_code`继续
  通过本地进程使用准备好的沙盒子进程路径
  后端。
- 运行时程序集创建或接受安全管理器和执行服务，
  传递给高级执行和工具执行器，将它们安装在
  内核上下文，包括 `:security` 和 `:execution-service` 健康状况
  诊断/有效配置，并在运行时关闭时关闭服务。

### 容器/远程隔离和后端配额强制执行（`isolation.lisp`、`container.lisp`、`remote.lisp`）

- `isolation.lisp` 标准化 RFC-0006 隔离级别 (`:L0`–`:L5`) 和
  后端隔离/配额声明。 `backend-declared-isolation-level`,
  `backend-declared-resource-enforcement`、`backend-enforces-resource-p`、
  `backend-isolation-descriptor`、`backend-supports-isolation-level-p`
  通过`backend-capability-descriptor`暴露后端能力；
`execution-isolation-plan` 将配置文件/请求限制合并到
  `:backend-enforced-limits` 和 `:service-enforced-limits`。
  `prepare-execution-isolation` 是通用后端钩子（默认分区
  限制使用后端声明）； `validate-execution-isolation`失败
  当配置文件需要时，用 `execution-isolation-unsupported` 关闭
  `:L2`+ 隔离（或显式元数据要求）针对较弱的后端，
  和 `execution-quota-unsupported` 当
  `:require-backend-quota-enforcement`已设置，但后端无法强制执行
  请求的资源。 `execute-with-service` 将计划附加到后端
  请求元数据（`execution-request-isolation-plan`），保留/提交
  账本和以前一样，记录`:execution-isolation-level`/`:execution-isolation`
  结果元数据，并保留执行后资源限制检查
  纵深防御；没有声明的后端（函数/本地进程）保留
  所有限制均由服务强制执行并保持兼容。
- `container.lisp` 定义`container-profile` 非 root 用户，只读
  根文件系统、受限只读挂载、网络模式白名单、CPU/
  内存/PID/FD/磁盘/超时限制、安全功能白名单、seccomp/AppArmor
  字段和摘要固定。 `validate-container-profile`拒绝特权
  模式，root用户，可写root，主机/docker-socket/读写挂载，主机
  网络、不安全功能、缺少 seccomp/digest 或注册表/运行时
  违反许可名单 (`container-security-violation`)。 `container-driver`
  是抽象运行时边界（创建/启动/等待/状态/停止/删除）；
  `make-function-container-driver` 和 `make-unavailable-container-driver`
  提供可注射/故障关闭适配器。 `container-execution-backend`
  声明`:L3`容器隔离和本机CPU/wall/memory/disk/output/
  网络/进程配额，映射有效限制（协议`:max-*`或
  容器字段）到驱动程序配置文件中，拒绝请求尝试
  覆盖安全敏感的容器字段，跟踪活动容器
  (`container-execution-backend-active-containers`)，强制资源限制
  根据驱动程序结果，并保证在成功/失败时停止/删除清理。
  `make-container-sandbox-execution-profile` 是匹配的配置文件。
- `remote.lisp`定义经过身份验证的`remote-worker`身份
  （证书指纹、运行时 ID、操作、支持的配置文件、
  资源容量、软件版本、健康状况）、线程安全
  `worker-registry`（`register-worker`拒绝未经认证的工人或
  缺少`remote-worker-untrusted`的指纹；
  `discover-workers` 过滤能力/个人资料/健康状况；检查容量
  与 `worker-has-capacity-p`），并进行版本控制
  `remote-execution-message` 涵盖 RFC 消息类型的信封，
  协议版本、worker/execution/request/correlation id、序列、
  时间戳和身份验证上下文。 `validate-remote-execution-message` 验证
  协议版本、worker/auth 身份、ids、重播序列和可选
时钟偏差。 `remote-execution-payload-digest` 提供规范的 FNV-1a
  有效负载的完整性摘要（不包括 `:integrity`）。
  `remote-execution-channel` 是抽象传输边界
  函数/消息适配器 (`make-function-remote-channel`)。
  `remote-worker-execution-backend`声明`:L5`远程隔离
  本地配额，选择第一个健康的经过身份验证的工人
  操作/配置文件/容量匹配（或`:remote-worker-id`元数据），
  调度 `:execution-submit` 有效负载仅限于操作/参数/
  配置文件/限制/隔离计划/功能/工件/幂等性密钥，验证
  工作人员/执行/协议/身份验证/重播/完整性/工件哈希/状态/截止日期/
  结果幂等性，拒绝重复的执行 ID
  (`remote-protocol-error`)，通过路由取消/终止/状态/清理
  通道，并将结果/使用情况报告回分类账。
  `make-remote-worker-execution-profile` 是匹配的 `:L5` 配置文件。

### M32 的边界和限制

- 策略是同步评估的进程内 Lisp 回调；没有
  持久策略存储、远程策略服务或加密来源
  用于决策（调用者在可信代码中构造请求/决策）。
- 内置后端是进程内函数适配器加上本地进程
  后端。容器和远程工作人员支持是适配器边界
  可注入的驱动程序/通道：没有具体的 Docker/Podman/OCI 调用，
  网络传输、mTLS 握手或 GPU 工作调度程序被捆绑。
- 容器配置文件验证强制执行 RFC 安全默认值，但实际情况
  强制执行取决于配置的驱动程序/运行时；远程工作者
  协议摘要是确定性完整性检查 (FNV-1a)，而不是
  必须提供加密工作者签名和传输身份验证
  通过渠道部署。
- 在实施时强制执行义务（进程超时/输出界限）；
  其他义务记录在调用者/后端需要履行的决策中。
- 现有操作系统沙箱、权限根和审批流程保持独立
  防御层；安全管理器策略拒绝是一个额外的故障关闭
  门，不能替代沙箱强制或操作系统隔离。
- 功能是由安全管理器验证的进程内值/ID，而不是
  签名的远程令牌；授权缩小了行动/限制/期限/深度，并且
  评估`:capability-delegate`/`:capability-grant`政策，但没有
  外部发行者/信任存储或跨进程撤销通道。撤销
  监听器是同步进程内回调；主动取消需要
  后端来实现取消/终止挂钩。
- 执行使用分类帐是一个进程内线程安全的分类帐，具有可移植性
  快照/数据往返；它根据报告的使用情况强制执行后端预算
  后端调度之前/之后（预订涵盖并发飞行
  容量，而不是操作系统 cgroup/rlimit 强制执行），并且没有远程/共享账本。
待处理的预留是短暂的，不能从快照数据中恢复；
  执行后配置文件/请求资源限制违规将在之后报告
  使用情况会被记录，并且不会回滚分类帐。记录是有界的
  `:max-records`（最旧的丢弃）。

## 持久性、检查点、恢复和租赁 (M33)

M33 添加 `ailh-persistence` 作为专用持久层，具体取决于
仅在主系统、平台、代理和会话上；它不依赖于
控制、运行时、编排或提供者。

### 状态存储库和交易接缝（`src/session/persistence/model.lisp`，`service.lisp`）

- `persistent-entity`/`persistent-record`携带id，版本，时间戳，
  元数据、种类和有效负载。 `state-repository` 定义`repository-get`，
  `repository-save`、`repository-delete`、`repository-list`、
  `repository-exists-p`、`persist-state`、`call-with-transaction`。
- 内存和文件（可移植 S 表达式、原子写入）存储库强制执行
  通过`expected-version`、增量版本、支持实现乐观并发
  确定性过滤/限制/偏移，并在重新打开时保留数据。
- `persistence-service` 捆绑事件/检查点/定义存储，
  发件箱/收件箱、幂等性、协调和注册状态存储库。
  `commit-state-transition` 持久化状态，追加事件，并将事件入队
  发件箱记录；状态写入失败后，它会恢复之前的状态
  存储库状态（文件存储库写入是原子的）。

### 事件存储和会话兼容性 (`src/session/persistence/event-store.lisp`)

- `persistent-event` 包括事件 id、聚合类型/id、序列、事件
  类型、模式版本、有效负载、幂等键、元数据、时间戳和
  因果关系/相关性。 `event-store` 提供`append-event`（与
  `expected-sequence`), `get-event`, `query-events`, `get-event-position`,
  `replay-events`、`verify-event-chain`；内存存储强制连续
  每个聚合序列、事件 ID/幂等性重复数据删除和链验证。
- `session-event-store` 适应现有的`session-backend`，无需
  改变会话格式：持久事件被序列化为标准
  `:persistence-event` 扩展事件，来源为 `"persistence"`，通过编写
  禁用恢复的读/写会话句柄，并通过
  相同的查询/重放/验证接口。不安全的聚合 ID 映射到确定性
  会话 ID；文件和内存会话后端都保持兼容
  现有读者和重播。

### 检查点和定义快照 (`src/session/persistence/snapshot.lisp`)

- `agent-checkpoint` 记录运行id、顺序、事件位置、聚合
  版本、可选定义快照 ID、运行时/架构版本、有效负载
  参考/哈希、有效负载、活动/无效/过期状态、原因和
  时间戳。检查点存储验证架构和有效负载哈希、计算
  有效负载摘要，选择最新的活动检查点，恢复有效负载上下文，
  并使检查点无效；内存和文件存储保留跨过的检查点
重新开放。
- `definition-snapshot` 存储规范化的定义内容、内容哈希、
  架构/源元数据和依赖项。商店通过以下方式强制不变性
  定义 ID/版本和内容哈希，检测冲突，验证哈希，以及
  解析引用的依赖快照。跳过恢复检查点选择
  无效的检查点和定义快照丢失的检查点或
  无效，回退到之前的有效检查点。

### 传递、幂等性和不确定的副作用（`delivery.lisp`、`idempotency.lisp`、`reconciliation.lisp`）

- 事务发件箱支持`(event-id, destination)`入队
  重复数据删除、租约未决索赔、发布、失败重试/退避以及
  死信标记；收件箱支持重复收据抑制和
  `inbox-process-once` 失败重试的语义。
- 以`(scope, key)`存储请求哈希、状态为键的幂等记录
  (`:running`、`:completed`、`:failed`、`:unknown`)、结果/参考和
  到期。 `call-with-idempotency` 重播已完成的结果，拒绝哈希
  冲突，抑制并发/未知的重新执行，重试失败的记录，
  并标记错误失败。
- 协调副作用记录由幂等键和轨道作为键控
  工具调用/会话身份、状态（`:intent`、`:completed`、`:failed`、
  `:retry-safe`、`:indeterminate`、`:manual`、`:reconciled`）、证据，以及
  结果。证据图已完成/成功到`:resume`，未执行/失败
  `:retry`，正在运行/待定/未知`:reconcile`，以及手动`:manual`。

### 运行时租用、恢复管理器和启动接缝 (`recovery.lisp`)

- `runtime-lease` 存储运行时ID、所有者、纪元、获取/心跳/
  过期时间戳和状态。租约收购拒绝未到期的活动
  租约、过期租约同时增加纪元、续订/释放
  验证纪元，并有效租赁检查栅栏陈旧纪元。
- `recovery-manager` 拥有策略、运行时 id/epoch/lease、会话/事件/状态
  扫描仪、检查点/定义存储和协调。扫描仪识别
  未完成的代理运行（开放回合/步骤/工具意图），待批准，
  未完成的任务（所有非终端 RFC 和遗留状态：
  `:pending`/`:in-progress`/`:blocked`/`:created`/`:queued`/`:assigned`/
  `:running`/`:waiting`/`:paused`），且不完整
  工作流程（最新操作不是`run-finished`，具有开放步骤策略处理）
  来自会话日志、事件存储和状态存储库。
- 恢复决策来自保守政策（`:resume`、`:replay`、
  `:reconcile`、`:retry`、`:manual` 等）。恢复记录尝试、追加
  `:recovery.action` 事件，在可用时恢复检查点，并用于
  中断的代理运行打开会话写入句柄并启用恢复
  附加合成的未知工具结果/关闭器，无需重新执行工具；
  跟踪未解决的副作用以进行协调。 `run-recovery-cycle`
  返回计数/结果/外部效果状态，以及 `recovery-status` 报告
经理/租赁状态。 `application-service-recovery` 于 `ailh-services`
  通过应用程序服务的会话后端公开启动恢复。
- 可选的关系存储计划（SQLite/PostgreSQL 模式、锁定、
  交易、集成步骤）记录在
  [持久化后端.md](./persistence-backends.md);没有数据库后端
  本地运行的强制要求。

### M33 的边界和限制

- 内存存储（发件箱、收件箱、幂等性、协调、运行时租赁）
  是进程本地的；文件存储用于状态存储库、检查点和
  定义快照，不适用于租约/发件箱/收件箱/幂等性。
- 运行时租赁防护在运行时内是协作的，并且不会取代
  会话写入者的跨进程文件锁定；假设节点时钟
  租约到期时合理同步。
- 检查点恢复调用者提供的有效负载 plist 和引用，而不是完整的
  运行时/操作系统映像；定义快照验证存储的内容/哈希而不是
  执行定义。
- 恢复不会自动重新执行不确定的外部副作用：
  它标记协调/重试运行并记录证据。任务/工作流程/
  批准是报告/分类的，而不是由批准转变为新的状态
  恢复经理。
- 关系/SQLite/PostgreSQL 后端被记录为可选计划；
  当前的测试涵盖内存/文件存储和会话适配器。


## 代理运行时和插件生命周期完成 (M34)

M34 将不可变代理定义与运行时实例分离并运行，添加
具有中间件/调度程序接缝的托管运行生命周期，完成插件
体现兼容性和生命周期操作，并移动运行时子系统
版本化能力注册表背后的构建。

### 代理定义、实例、运行和管理器

- 新`ailh-agent-lifecycle`取决于主系统、平台、IR、LLM、
  代理、会话和持久性。 `agent-definition` 存储 id/name/version/
  描述/说明/模型策略/工具/技能/功能/支持-
  任务/上下文策略/执行策略/切换策略/中间件/元数据+
  内容哈希； `make-agent-definition` 验证并复制标准化数据，
  和`agent-definition-from-data`/`agent-definition-snapshot-id`/
  `agent-definition-valid-p` 提供可移植的往返和哈希检查。
- `agent-registry` 注册定义（有序、锁定），查找最新的
  按 id 定义，并发现按功能过滤的定义或
  支持的任务。 `agent-instance` 使用显式转换表、转换历史记录和数据跟踪状态 (`:created :initializing
  :ready :running :waiting :pausing :paused :stopping :stopped :failed
  :disposed`)
  往返。 `agent-run` 跟踪状态 (`:queued :running :paused
  :recovering :completed :failed :cancelled`)、下一个/剩余回合、检查点
  id、暂停标志、结果、历史记录和数据往返。
- 中间件（`agent-middleware`和`run-agent-middleware-chain`）运行
`(lambda (context next) ...)` 按顺序/名称/确定顺序运行
  原始索引。 `agent-scheduler` 定义计划/等待/取消接缝
  同步参考调度器和`run-with-agent-scheduler`。
- `agent-manager` 结合了代理注册表、可选的持久性服务
  （默认为内存存储）、调度程序、中间件、代理构建器和运行时
  ID。它保留定义快照、实例/运行状态记录和运行
  事件；公开托管定义注册/恢复、实例/运行
  创建、运行执行、暂停/恢复、检查点和恢复。运行
  检查点携带定义快照 ID 和可移植消息 plist，
  下一回合和剩余回合； `recover-managed-agent-run` 恢复
  当注册表中不存在时保留定义快照并恢复
  运行代理循环。
- 代理循环依次添加 `agent-paused` 以及暂停检查调用
  边界（检查点函数接收`:pause`），运行状态转弯限制，
  `:paused`阶段，以及`:initial-turn`延续。 `pause-agent-run` 记录
  检查点和暂停运行； `resume-agent-run` 重建对话/工具
  记录来自检查点的数据并从下一回合继续。

### 插件清单兼容性和生命周期

- 内核插件描述符验证清单模式和允许的密钥、版本
  字符串、运行时最小/最大兼容性范围、依赖版本
  需求和服务合同（显式 ID 和字符串版本）。
  `plugin-descriptor-compatibility-report`/`validate-plugin-descriptor-
  compatibility` 产生结构化兼容性问题，并且
  `plugin-bundle-report`/`validate-plugin-bundle` 检查清单/ASDF 捆绑包
  `catalog-load-plugin` 实例化插件之前的一致性。
- 通用生命周期操作`plugin-resolve`、`plugin-install-resources`、
  `plugin-dispose`、`plugin-health`、`plugin-migrate`、以及
  `plugin-upgrade-instance` 有默认实现，因此现有插件
  保持兼容。内核操作`kernel-resolve-plugin`，
  `kernel-install-plugin`、`kernel-dispose-plugin`、`kernel-health-check`，以及
  `kernel-upgrade-plugin` 使生命周期明确。升级需要严格
  更高版本，在事务之前调用新插件的迁移钩子
  替换，发出升级事件，并保留安装的旧插件，如果
  迁移失败。服务定义/注册接受点分数字
  合同版本。
- 管理插件商店序列化新的清单字段，包括
  `plugin-why`/doctor 输出中的兼容性/捆绑详细信息，并公开
  `plugin-store-upgrade` 版本增加和可选安装/内核
  升级验证。

### 运行时能力注册

- `ailh-runtime` 添加了带有版本控制的线程安全功能注册表
  合约验证、上下文注入工厂或值、查找/注册/
  取消注册/解析/ids 操作和上下文安装帮助程序。
  `runtime-capability-plugin`启动时注册其能力，
停止时取消注册，并根据注册报告运行状况。
- `register-default-runtime-capabilities` 注册提示的默认值
  注册表、内容存储、附件存储、安全管理器、执行
  服务、执行运行时、工具注册表、工具执行器、模型网关和
  代理管理器，无需覆盖现有提供商。
- `make-runtime` 接受能力注册表、代理管理器和持久性
  服务；通过注册表解析运行时子系统（因此插件或
  自定义提供程序可以替换默认提供程序），通过有效的安全/执行
  构建上下文中的对象，将提供程序/代理管理器安装到上下文中，
  并报告有效配置中的功能 ID 和代理管理器状态
  和诊断。 `ailh-runtime` 现在取决于
  `ailh-agent-lifecycle`。

### M34 的边界和限制

- 代理实例/运行、注册表、中间件链、调度程序和
  能力注册表是进程本地的，除非通过显式持久化
  经理的持久化服务；参考调度程序执行
  同步并且中间件在进程内运行。
- 暂停在代理循环转弯边界处是协作的；检查站保留
  消息/转向数据和定义快照而不是完整的 Lisp/OS 映像。
  恢复恢复运行的对话检查点和定义快照；
  它不会重播不确定的外部副作用（参见 M33）。
- 定义快照和哈希验证规范化的数据内容；他们不是
  加密签名，并且不会对任意 Lisp 定义进行沙箱处理。
  插件包/兼容性验证检查清单/ASDF 元数据，而不是
  远程存储库或包签名；迁移回调是可信的
  进程内代码。
- 运行时能力提供者在进程内注册，带有点版本
  兼容性；没有远程发现、跨进程注册表或分布式
  调度程序存在。

## 编排运行时和版本化工作流核心 (M35)

M35将编排层分解为显式的、可测试的模块，并添加
分层预算、持久监督、消息路由、切换、任务
调度/取消，以及不可变版本的 DAG 工作流程，同时保留
顺序`workflow` API 和 M23 产品工具。

### 分解的编排模块

- `budget.lisp`提供线程安全的`orchestration-budget`实例
  `:turns`、`:tool-calls` 和 `:tokens` 的非负限制，继承
  截止日期/超时约束、祖先传播的使用和剩余
  容量，`charge-budget`/`check-budget`，以及便携式快照。失败
  收费不会改变使用情况；截止日期和限制信号
  `orchestration-budget-exceeded`。
- `agent-registry.lisp` 定义不可变版本化 `agent-descriptor` 记录
  （功能、支持的任务、提供者/模型/系统提示/工具提示，
  元数据、内容哈希）和最新版本的线程安全注册表
  查找、幂等重复处理、冲突检测、功能/任务
  发现和便携式数据往返。
- `message.lisp` 定义`orchestration-message` 和有界历史
  `message-router` 支持接收者/发送者/种类模式、顺序和
  时间戳、通配符路由和每个处理程序的错误隔离。
- `handoff.lisp` 定义了不可变的 `delegation-context` 链
  `delegation-depth-exceeded`、`handoff-request` 过渡
  (`:requested`/`:accepted`/`:rejected`/`:completed`/`:failed`/`:cancelled`),
  描述符路由 `request-handoff` 具有功能检查、消息发射、
  和持久的切换投影。
- `scheduler.lisp` 按照 FIFO/优先级顺序计划就绪任务，执行有界
  并发波（使用平台线程进行并行回调
  可用），通过 CAS 修订更新任务状态，记录波历史，
  并将任务图驱动到已完成/阻止/取消/超出预算状态。
- `supervisor.lisp` 跟踪委托子级与父级/深度/取消/
  预算状态，强制执行最大授权深度
  (`delegation-depth-exceeded`)，运行具有取消感知功能的子可调用对象
  上下文，递归传播取消，并附加持久主管
  `project-supervisors`/`project-supervisor-state` 使用的事件和
  `restore-supervisor`。
- `coordinator.lisp` 结合了任务存储、描述符注册表、调度程序、
  消息路由器、管理器、根预算和切换。它提交/发送
  任务（自动描述符选择或显式代理 ID），创建
  切换、运行任务波/图、传递任务取消
  通过依赖和切换，并取消根令牌、任务、切换，
  和督导孩子。可选的安全经理/负责人和预算
  反馈槽强制执行描述符选择策略，跳过反馈耗尽
  代理，并公开 `coordinator-record-agent-usage` 以及反馈快照
  `coordinator-report`。
- `projection.lisp` 拥有持久的投影（`project-jobs`，
  `project-subagents`、`project-orchestration-state`)，包括工作流程
  版本运行、交接、主管、代理组、黑板和
  协调运行； M23工具分为重点
  `product-planning-tools.lisp`、`product-subagent-tools.lisp`、
  `product-workflow-tools.lisp`，`product-job-task-tools.lisp`，还有一个小
  合计`product-tools.lisp`。
- `result-aggregation.lisp` 定义不可变的 `agent-result` 对象
  输出模式、任务/源/工件、重复、陈旧性和完整性
  验证； `aggregate-results` 支持连接、结构化合并、
  优先级、投票、共识、审阅者、人工批准和自定义聚合器；
  冲突检测/解决返回明确的冲突报告或应用
  优先级/证据/投票/审稿人/批准/自定义策略，已标记投票
  对于事实主张不具有权威性。
- `blackboard.lisp`提供不可变版本的`shared-artifact`快照
  以及具有乐观并发性的线程安全`blackboard`
  (`blackboard-update`/`blackboard-version-conflict`)，读/写访问
策略、出处/信任级别（默认`:untrusted`）、有界快照、
  工件历史、持久的`:blackboard`扩展事件、投影/恢复
  (`project-blackboards`, `restore-blackboard`) 和 RFC 共享上下文
  操作`create-shared-context`、`publish-task-artifact`、
  `retrieve-task-artifact`、`share-agent-context`、以及
  `update-shared-context`。
- `selection.lisp` 将代理选择连接到安全管理器策略
  评估与执行预算反馈：`evaluate-agent-selection-security`
  构建 `:agent-dispatch` 安全请求（默认资源 = 代理 ID，
  包括任务/主要元数据），`authorize-agent-selection` 强制执行
  允许/拒绝决策，以及每个代理的 `coordination-budget-feedback` 记录
  具有耗尽、快照和基于游标的使用/负载/限制
  `coordination-budget-feedback-sync-execution-ledger` / 协调器同步
  帮手。预算助手收取结果使用元数据费用（`:turns`，
  `:tool-calls`、`:tokens`，包括执行后端`:execution-usage`)
  根编排预算并标记超出预算的结果。当一个
  策略上下文提供执行账本，结果承载
  后端/序列元数据自动同步新的分类帐记录。
- `coordination-run.lisp` 持续存在 `:coordination-run` 扩展事件
  计划/调度/最终确定阶段、项目运行 (`project-coordination-runs`)、
  并恢复它们（`restore-coordination-run`），标记非最终运行
  `:interrupted` / `:recoverable-p` 用于崩溃恢复。
- `coordination-strategy.lisp`定义统一
  `coordination-strategy`通用相（`initialize-coordination`，
  `plan-coordination`、`dispatch-coordination`、
  `collect-coordination-results`、`aggregate-coordination-results`、
  `finalize-coordination`)、工厂/建设者、会员标准化、
  安全管理器/预算感知选择、使用反馈和运行持久性；
  `coordination-strategies.lisp`实现了内置的顺序、并行
  （有界平台线程批次）、分层、supervisor-worker（单个
  工人失败的重新分配）、辩论/审查、黑板和动态
  （可审核的调整和人工批准暂停）策略加上
  `run-coordination-strategy`（计划/结果/汇总/最终确定数据和
  超出预算状态传播）。
- `group.lisp`定义不可变`agent-group-member`记录和可变
  `agent-group` 具有显式转换验证的生命周期/成员资格，
  静态/动态/分层/对等类型、注册表、组策略/策略、
  持久的`:agent-group`扩展审核/快照事件
  `project-agent-groups`/`restore-agent-group`和`coordinate-agent-group`
  （对小组成员和策略进行积极的小组协调；转发
  组日志作为协调事件目标）。

### 版本化工作流程活动图

- `workflow-activity`支持`:agent`、`:handler`、`:timer`、
  `:signal`、`:approval`，带 DAG `depends-on`、分支条件、输出
解析器、最大尝试次数/重试延迟/重试谓词、超时、补偿
  回调、技能 ID、最大回合数和等待元数据。 `workflow-version` 拒绝
  重复/未知/循环活动，存储不可变的内容哈希，以及
  在多版本 `workflow-version-registry` 中注册
  `workflow-version-find`（最新版本）和`workflow-version-pin`。
- `run-workflow-version` 分波执行就绪活动，跳过传播
  分支（除非`run-after-skip-p`），可选择运行并行就绪波
  到`max-parallel`，记录活动尝试/重试/超时/结构化
  输出，并按逆完成顺序补偿已完成的活动
  失败、取消、批准被拒绝或预算用尽。
- 持久的`:workflow-version`扩展事件涵盖运行开始/恢复/
  等待/完成，活动开始/重试/等待/完成，批准
  决策、信号传递和补偿生命周期。
  `project-workflow-version-runs` 重建运行/活动状态。
- 计时器活动等待，直到提供的`:now`达到`:due-at`；信号
  活动等待`workflow-version-signal`有效负载；审批活动
  等待 `workflow-version-decide` 决定或批准挂钩（记录
  一个持久的决定）。 `resume-workflow-version` 从持久状态继续
  并拒绝不同的工作流程 ID/版本/内容哈希
  `workflow-version-mismatch`。

### M35 的边界和限制

- 编排运行时注册表、历史记录、路由器状态、活动调度程序
  工作人员和内存中事件/任务状态是进程本地的；耐用性来了
  来自会话扩展事件和调用者提供的日志/句柄。没有
  分布式调度程序、用于编排的跨进程租约执行，或者
  外部消息代理。
- 并行调度和工作流波在以下情况下使用进程内平台线程：
  可用，否则按顺序运行；结果收集在
  确定性定义/就绪顺序，但并行的完成/事件顺序
  回调不是全局同步的。
- 预算使用情况跟踪编排资源（`:turns`、`:tool-calls`、
  `:tokens`) 由呼叫者/活动明确收费，而不是实际提供商
  计费；工作流程版本/活动哈希覆盖标准化结构
  定义和可调用存在，而不是函数体。补偿，
  重试谓词、条件、处理程序和批准挂钩是可信的
  进程内 Lisp 回调。
- 切换/主管协调器状态更改仅在以下情况下才持久：
  提供了日志/句柄目标；消息路由器历史记录限制在内存中；
  恢复的主管将之前运行的孩子视为已取消，因为
  没有活着的工人拥有它们。持久批准/信号使用仅附加事件
  具有最新决策/当前有效负载语义。
- 代理组、策略运行和黑板是进程本地运行时
  其快照/投影通过可选的方式持久存在的对象
  `:agent-group`、`:blackboard` 和 `:coordination-run` 会话扩展
事件（包括版本历史记录和崩溃中断检测），但是
  没有分布式/多进程共享工作空间或跨进程
  租赁。策略代理执行者、动态规划者、审核者和
  人工批准回调是可信的进程内 Lisp 回调；选择
  评估安全管理器策略并使用执行分类帐/后端
  分布式时通过结果元数据或显式账本同步提供使用反馈
  调度和远程/共享执行账本仍然被推迟。外部
  代理消息/工件保留明确的来源和 `:untrusted` 信任
  提示注入边界的默认级别。

## 控制协议、无头 CLI 和协议支持的 Emacs (M16)

### 版本控制协议

`ailh-control` 保留旧版 M7 `control-plane` 注册表并
检查功能，并在之上添加版本化、UI 中立的协议
`protocol.lisp`和`host.lisp`。

- 信封是带有版本标记 `:ailisp-harness-control t` 的属性列表
  (`+control-protocol-version+` = 1)，请求ID，可选的本地承载令牌，
  方法关键字和安全线参数；响应带有 `:ok t` + `:result` 或
  `:ok nil` + `:error`（`:code`、`:message`、`:details`）。允许的线路数据是
  有界 NIL/T/关键字/字符串/有限实数/真列表；解码用途
  `*read-eval* nil`，关键字读取包，并拒绝尾随形式或
  非线符号。
- `control-host`拥有一个控制平面，持久的`session-backend`，上下文，
  有序有界事件环（`:event-limit`），单调序列游标，
  异步运行/批准/问题表和互斥体。 `control-host-follow`返回
  `:more-p` 和 `:latest-cursor` 有界批次中的光标后的事件；
  早于保留事件的游标信号`control-resync-required`及前面
  光标信号`invalid-control-cursor`。 `control-host-subscribe`提供了
  轮询游标订阅。为 session/agent/run/approval/ 发出事件
  问题生命周期加上代理预步/转弯停止挂钩。
- 方法：`:ping`、`:capabilities`、`:snapshot`、`:follow`、`:diagnostics`、
  通过持久后端进行会话创建/列表/获取/恢复/查询/删除，
  代理创建/列表/获取/删除/提示/引导/跟进/取消、批准
  列出/决定、提问/列出/回答和 `:inspect/*` 兼容性方法
  对于内核/插件/配置/架构/服务/交易/存储会话/代理/
  痕迹。 `control-host-dispatch` 验证信封/版本/身份验证并转换
  将条件转化为结构化错误代码； `control-host-request/call/result`
  是值得信赖的进程内助手，并且 `*control-host*` +
  `control-default-call` 提供可选的SLY/Emacs 桥接器。
- `:agent/prompt` 注入提示并在 SBCL 线程上运行代理
  代理刷新的合作取消令牌； `:wait t` 块
  结算。 `:agent/steer`/`:agent/followup` 将收件箱消息排入队列（代理
  当线程可用时，收件箱操作受互斥保护）；
  `:agent/cancel` 使用工具协作取消和阻止审批等待
管道取消/进程清理继承自M11。运行记录
  `:run.started`/`:run.finished` 包含状态、停止原因、转弯、最终消息、
  以及病情摘要；持久会话句柄在完成时被刷新。
- 审批拦截在代理执行器上使用`control-approval-hook`：
  `:approval.requested` 使用安全工具/权限/参数数据发出，并且
  工作线程阻止轮询直到`:approval/decide`（或超时/运行
  取消），然后发出 `:approval.decided` 并将决策返回给
  工具管道。问题遵循相同的询问/列表/回答/事件模式
  应答等待和超时错误。
- `transport.lisp` 中的本地传输是行分隔的 S 表达式请求
  通过 stdio (`control-stdio-loop`/`control-serve-stream`) 和环回 TCP
  （仅`start-control-socket-server`绑定`127.0.0.1`，0.0.0.0被拒绝），
  强制执行主机的本地不记名令牌并返回结构化
  `:invalid-request` 对格式错误的行的响应。

### 无头 CLI 和配置文件

`ailh-cli` 提供了一个单独的无头入口点：

- `headless-profile`/`load-headless-profile`（实施于
  `ailh-services` 并由 CLI 重新导出）读取一个安全的 S 表达式
  来自文件的 plist（`*read-eval* nil`，仅允许的键，重复的键
  拒绝）
  支持`:id`、`:session-directory`、`:plugin-directory`、
  `:start-plugins`、`:providers`、`:provider-id`、`:model`、`:system-prompt`、
  `:max-turns`和`:auth-token`。配置文件组装上下文、内核、控制
  平面、文件或内存会话后端，加载插件描述符/目录和
  通过安全配置（无原始秘密）注册提供程序，并可选择启动
  插件。他们从不修改用户 Emacs/SBCL 配置。
- `run-cli` 解析选项/命令并返回记录的退出代码（`0` 好的，
  `1` 运行时错误、`2` 使用情况、`3` 未找到、`4` 配置文件/配置错误），无
  退出进程； `cli-main` 运行进程参数并退出。
- 命令：`help`、`version`、`snapshot`、`capabilities`、`follow`、`approvals`、
  `questions`、`sessions list/create/resume/query/delete`、`config dump`、
  `schema dump`、`diagnostics`、`serve`（stdio 控制协议、令牌
  必需），`run`一次性流式无头代理，以及`chat`交互式
  流媒体/TUI 循环。通过运行创建/附加持久会话绑定代理
  控制主机，启动异步运行，跟随有界光标事件进行渲染
  助理/工具/状态/使用输出，处理审批/问题往返
  （在 TTY 上交互式或非交互式故障安全），并刷新/关闭
  注销时的会话句柄。
- M21选项：`--stream`/`--no-stream`、`--tui`/`--plain`、
  `--permission-mode`（`read-only`、`workspace-write`、`danger-full-access`）、
  `--approval-policy`（`ask`、`never`）和可重复的`--add-dir`。运行时
  权限覆盖重建经过验证的运行时配置，同时保留
  配置文件/会话/提供者绑定。
- 人类命令在主机注册表上注册；默认`/help`，
`/session`、`/resume`、`/model`、`/permissions`、`/skills`、`/compact` 和
  `/quit` 调度外部模型消息并持久化 `:human-command` 扩展
  事件。 `/compact` 调用与提供商无关的 `agent-compact-context` 接缝。
- `scripts/ailisp-harness`是可执行包装加载`ailh-cli`
  通过 ASDF 并调用 `cli-main`；编译输出发送到 stderr 所以
  协议/标准输出输出保持干净。 `scripts/check.sh`编译CLI
  系统并运行版本/帮助烟雾检查。

### 支持协议的 Emacs 适配器

`emacs/ailisp-harness.el` 现在支持两种模式：

- 当设置`ailisp-harness-protocol-transport-function`时（测试/自定义客户端），
  请求作为协议 plist 发送，并检查响应是否`:ok`/`:error`；
  当 nil 时，默认桥评估
  `ailh-control:control-default-call` 通过 SLY/SLIME 或注射
  `ailisp-harness-eval-function`。遗留检查命令
  (`ailisp-harness-kernel/plugins/sessions/session/agents/agent-trace`)消耗
  配置传输时的协议`:inspect/*`/`:session/*`方法
  否则保留原始渲染形式兼容性路径。
- 新增`ailisp-harness-snapshot`显示协议快照并存储其光标；
  `ailisp-harness-events`/`ailisp-harness-follow-events` 追加光标跟随
  没有重复的事件； `ailisp-harness-approvals` 提交待批准
  在`ailisp-harness-approval-mode`（`a`批准，`d`拒绝，`g`刷新，`q`
  退出）； `ailisp-harness-prompt-pending-approvals` 提示通过
  `ailisp-harness-read-approval-function`（默认`y-or-n-p`）并发送
  `:approval/decide` 决定； `ailisp-harness-prompt` 发送 `:agent/prompt`。
- ERT 测试涵盖注入协议快照/事件/光标重新连接、协议
  检查命令、批准缓冲区/提示决策和遗留表格
  无需实时 SLY/SLIME 服务器即可兼容。

## 外部集成：MCP 和 LSP 工具 (M17)

`ailh-integrations` 是一个独立的 ASDF 系统，取决于
`ailh`、`ailh-tools`、`ailh-context`、以及
`ailh-providers`。它从不直接执行外部工具结果并且
通过正常的 `tool-definition` / 暴露每一个外部能力
`tool-executor` 注册，所以 M11 管道（许可、警卫、
批准、沙箱、审计观察员、超时/取消）和 M10 泄漏
服务依然具有权威性。

### MCP 客户端和管理器

`mcp-server-config` 支持`:stdio`（绝对现有命令，显式
参数、规范工作目录、显式环境）或 `:http`
（绝对 `http(s)` URL，经过验证的标头）。 Stdio 使用换行符分隔的 JSON
通过共享传输过程/成帧在交互式 SBCL 子过程上
层； HTTP 使用共享的curl HTTP 传输
`Content-Type: application/json`、`Accept: application/json, text/event-stream`、
和`MCP-Protocol-Version`。初始化发送客户端信息/功能和
协商`+mcp-protocol-version+`（`2025-03-26`；也接受`2024-11-05`），
然后发送`notifications/initialized`。请求可合作取消
和每次调用超时；已取消/超时的 stdio 请求发送
`notifications/cancelled`。结果被验证为不受信任的 JSON，并带有
有界 4 MiB 结果上限并映射到类型化 `mcp-*` 条件（运输、
协议、协商、JSON-RPC错误、工具错误、负载太大、超时、
取消）。工具发现可对多达 32 页/1000 个工具进行分页并进行验证
针对支持的 JSON 架构子集的输入架构。工具调用项目
文本/资源/资源链接/图像/音频内容转换为有界字符串；资源
支持分页列表/读取。

`mcp-manager` 拥有设置驱动的服务器配置和活动客户端。
配置控制允许/拒绝工具过滤器（确切名称或尾随`*`），
急切或延迟加载、只读自动批准和写入批准要求。
Eager 服务器在启动时安装发现的工具；懒惰的服务器安装一个
`mcp__<server>__load_tools` 按需加载工具的工具。服务器广告
资源还安装`list_resources`/`read_resource`工具。工具 ID 为
`MCP__<SERVER>__<TOOL>` 关键字，具有正常参数定义，远程主机
从只读/破坏性注释派生的模式、超时和权限
（高风险/破坏性写入默认需要批准）。服务器说明
当出现提示时，成为可缓存的提示部分（`:MCP-INSTRUCTIONS-<SERVER>`）
提供注册表。管理器启动将每个服务器的故障隔离到
诊断（`:registered`、`:loading`、`:ready`、`:lazy`、`:error`），无需
对直接 `mcp-manager-load-server` 呼叫者隐藏条件。资源和
超过 M10 溢出阈值的工具输出流经现有代理
循环/调速器作为工件引用和持久事件。

### LSP 客户端和管理器

`lsp-server-config` 验证绝对现有的语言服务器命令，
显式参数/环境/工作目录、语言 ID、超时和
规范工作区根目录（默认为工作目录）。
`lsp-client` 在本地使用 `Content-Length` 标头构建 JSON-RPC
子流程，发送初始化工作区文件夹和导航功能，
在等待匹配响应时处理服务器请求/通知，以及
超时/取消时发送 `$/cancelRequest`。定义结果，
引用、文档符号、工作区符号和拉诊断
验证和标准化（Location/LocationLink、DocumentSymbol/SymbolInformation、
Diagnostic）转换为具有有限大小的 JSON 字符串。

`lsp-manager` 启动配置的服务器（记录每个服务器的诊断和
错误）和`install-lsp-tools`注册了五个只读远程工具：
`:lsp_definition`、`:lsp_references`、`:lsp_document_symbols`、
`:lsp_workspace_symbols`和`:lsp_diagnostics`。基于路径的工具调用
`authorize-tool-path` 使用活动权限的规范文件系统读取
根并另外要求目标位于所选服务器的内部
工作空间根；在任何服务器之前发出违规信号`tool-permission-denied`
要求。未知服务器 ID 信号`lsp-unknown-server`。每个处理程序转发
执行上下文的取消标记和超时，并启动/初始化
如果需要，可以延迟配置客户端。

### 安全和限制

外部 MCP/LSP 服务器及其输出被视为不受信任的数据：
模式和协议信封经过验证，有效负载受到限制，流程
启动避免 shell 并仅继承显式环境，并且失败关闭
权限/批准/沙箱行为适用于已注册的工具。 M25.4 增加
受保护的 MCP 提示/订阅/启发/采样/根/OAuth 授权
和 LSP 文档同步/格式化/重命名/代码操作工具；剩余限制包括
HTTP 服务器发起的回调、交互式 OAuth 授权代码/PKCE 和
发现、后台通知推送、LSP工作区文件操作/推送
诊断/完成和非 stdio LSP 传输。

## 高级 LSP/MCP 功能 (M25.4)

`ailh-integrations` 扩展了M17而不改变内核或默认值
TUI 路径。新类型的条件是 `mcp-authorization-error`，
`mcp-capability-error`/`mcp-sampling-error`/`mcp-elicitation-error`,
`lsp-capability-error`和`lsp-edit-error`。

### MCP 高级功能

- **配置：** `mcp-server-config` 增益 `:authorization`、`:roots`、
  `:sampling-policy` (`:disabled`/`:allow`), `:sampling-max-tokens` (1–32768,
  默认 1024) 和 `:elicitation-policy` (`:disabled`/`:ask`)。授权
  仅限 HTTP，并在 stdio 上或原始 `Authorization` 标头被拒绝
  存在； root 是经过重复数据删除的规范目录，转换为 `file://`
  条目；无效的策略/URL/env/根值信号`invalid-integration-config`。
- **授权 (`mcp-auth.lisp`):** `mcp-authorization-provider` 变体
  仅从环境变量解析秘密（可注入 getenv 用于测试）
  或 OAuth 令牌端点：环境承载、OAuth 客户端凭证，以及
  OAuth 刷新令牌授予。令牌在互斥体下缓存并过期，
  在 HTTP 401 上失效并重试一次，作为 `Authorization: Bearer ...` 发送，
  并且从未登录过；令牌端点 HTTP/JSON 错误映射到
  `mcp-authorization-error` 秘密已被编辑。配置/有效
  描述仅公开类型/URL/客户端 ID/环境名称/范围。
- **客户端功能：**初始化广告资源订阅/列表
  改变，提示列表改变，根列表改变，`sampling`仅当政策
  是`:allow`并且存在处理程序，并且仅当策略`:ask`时才是`elicitation`。
  Stdio 请求读取处理服务器发起的 `ping`、`roots/list`、
  `elicitation/create`、`sampling/createMessage`； HTTP 正文记录
  通知但拒绝服务器发起的请求 `mcp-protocol-error`
  （失败关闭）。
- **提示：** `mcp-client-list-prompts` 分页/验证提示描述符
  和参数元数据； `mcp-client-get-prompt` 验证字符串参数并
  将文本/资源/resource_link/图像/音频内容投影到有界文本。
  当功能包括时，经理会安装 `LIST_PROMPTS`/`GET_PROMPT` 工具
`prompts`，低风险的阅读工具审批政策。
- **资源订阅：** `mcp-client-subscribe-resource`/
  `unsubscribe-resource` 发出 JSON-RPC 调用； `notifications/resources/updated`
  （和其他服务器通知）经过验证并存储在有界的
  100 个条目的客户端队列 (`mcp-client-notifications`,
  `mcp-client-clear-notifications`）。 `mcp-client-poll-notifications` 排干
  队列，对于具有正超时的 stdio，发送有界 `ping` 进行刷新
  等待输入。管理员安装`SUBSCRIBE_RESOURCE`/`UNSUBSCRIBE_RESOURCE`/
  `POLL_NOTIFICATIONS` 当资源广告订阅支持时；通知
  可以通过工具/API 观察更新（无后台读取器线程）。
- **启发：** `elicitation/create` 支持有界消息 (8 KiB)，
  平面原始 JSON 模式属性（字符串/数字/整数/布尔值，最大 32，
  需要验证），以及 `accept`/`decline`/`cancel` 响应。与
  `:elicitation-policy :ask`，客户端/管理器处理程序或活动工具
  执行问题钩子被要求提供一个 JSON 对象；有效的模式符合
  回复内容变为 `accept`，非 JSON/取消回复下降，并且没有
  钩子下降。残疾客户返回`-32601`；返回格式错误的模式
  `-32602`；处理程序错误返回`-32603`。
- **采样：** `sampling/createMessage` 验证 1–64 条短信（最多
  集成负载）、可选系统提示符（64 KiB）、温度 [0,2]、
  停止序列 (≤16)、模型首选项以及将 `maxTokens` 固定到
  配置每台服务器的限制。处理程序（客户端/管理器注入或运行时
  提供商支持的关闭）返回辅助文本/模型/停止原因；残疾人
  功能返回`-32601`，格式错误的输入`-32602`，处理程序失败
  `-32603`。运行时`make-runtime`接受`:mcp-sampling-handler`，
  `:mcp-sampling-provider`和`:mcp-sampling-model`，构建一个
  `complete-once-with-context` 来自上下文提供者注册表的处理程序
  可用，公开 `runtime-mcp-sampling-handler`，并在 MCP 中保留它
  重新加载； CLI 配置文件传递配置文件提供者/模型。采样永不暴露
  利用工具连接到服务器。
- **根：**返回`roots/list`配置的根；客户/经理
  set-roots 操作验证路径并发送 `notifications/roots/list_changed`
  初始化后；诊断包括根 URI。
- **管理器工具：**提示/订阅工具通过相同的方式注册
  `_mcp-register-tool` 路径（定义、处理程序、权限），具有动态
  `*mcp-active-execution-context*` 绑定，因此引发可以使用主动
  问题挂钩和调用继承取消/超时/审核/溢出行为。

### LSP 文档同步和受保护的编辑

- **客户端状态：** `lsp-client` 跟踪打开的文档（URI/路径/语言/
  版本/文本）。 `lsp-client-did-open`、`lsp-client-did-change`、
  `lsp-client-did-close`、`lsp-client-sync-document`、以及
  `lsp-client-open-documents` 保持单调版本并选择相同的
  内容无操作；文档经过验证/限制，读取内容为 UTF-8。
- **功能/请求：**初始化广告 UTF-16 位置，
  同步、格式化、重命名文字支持、代码操作、
  workspaceEdit/documentChanges/applyEdit/workspaceFolders/configuration，以及
  发布诊断元数据。能力检查（`lsp-capability-error`）守卫
  格式化/重命名/codeAction/executeCommand。服务器请求现在处理
  `workspace/applyEdit`（仅限显式处理程序），`workspace/workspaceFolders`，
  功能注册/取消注册以及进度创建。
- **格式化/重命名/代码操作：** `lsp-client-format-edits`/
  `lsp-client-format-document`标准化`TextEdit[]`； `lsp-client-rename-edit`/
  `lsp-client-rename` 解析 `WorkspaceEdit` (`changes`/`documentChanges`，两者
  文本文档版本和资源操作元数据）； `lsp-client-code-actions-data`/
  `lsp-client-code-actions` 解析有限制的命令/编辑（200 个操作，10000 个
  编辑，有界文本）； `lsp-client-execute-command` 需要
  `executeCommandProvider` 并支持每次调用应用编辑处理程序。
- **安全编辑应用程序：** `lsp-edit.lisp` 将 UTF-16 位置转换为
  字符偏移（包括代理对），拒绝超出范围/反转/
  重叠编辑、确定性地应用编辑并检查结果大小。
  经理应用帮助程序使用 `authorize-tool-path
  :write` 以及选定服务器工作区根遏制来授权每个目标，拒绝文件
  创建/重命名/删除操作，根据打开文档版本验证
  通过受保护的边界进行编辑、读/应用/写，并重新同步打开
  服务器文档。默认服务器`workspace/applyEdit`响应返回
  `applied:false`；代码操作命令路径提供了一个适用的处理程序
  通过相同的授权管道，无需重新锁定客户端。
- **工具：** 9 个新工具与 5 个导航工具一起安装：
  `lsp_open_document`、`lsp_change_document`、`lsp_close_document`、`lsp_format`、
  `lsp_apply_format`、`lsp_rename`、`lsp_apply_rename`、`lsp_code_actions`、以及
  `lsp_apply_code_action`。预览/同步工具风险低/无需批准；申请
  工具具有中等风险，具有批准和文件系统读+写根；全部
  处理程序在请求之前同步当前磁盘或显式缓冲区文本，使用
  取消/超时，返回有界JSON，并通过M11审核/批准流程
  和 M10 溢出投影。 LSP 诊断包括开放文档摘要；
  运行时清理可以安全地暴露它们。

## 提供商能力目录、模型路由、远程客户端和遥测 (M25.5)

M25.5 扩展了现有的提供者、控制和可观察性系统，而无需
更改内核、默认 TUI 路径或 M19–M25.4 行为。

### 提供商能力目录

- `model-capability` 添加咨询布尔标志
  `supports-streaming-v2-p`、`supports-system-prompt-p`、
  `supports-temperature-p`、`supports-max-tokens-p`、
  `supports-tool-choice-p`、`supports-parallel-tool-calls-p`、
  `supports-audio-p`、`supports-video-p` 和 `supports-documents-p`（已验证，
对现有目录条目默认保守）。 `model-capability-feature-p`
  将功能关键字映射到标志，`model-capability-features`返回支持
  特征，并且 `model-capability-plist` 发出安全描述符。
  `+model-capability-feature-keywords+`定义了支持的特征词汇。
- `provider-adapter-features`报告适配器级功能（`:streaming`，
  `:streaming-v2`，工具/系统/温度/最大令牌/图像/文件/文档
  对于 HTTP 适配器； OpenAI 兼容在配置时添加 `:reasoning-effort`）。
  `provider-capability-catalog` 组成provider-id/kind/default-model/safe
  摘要、凭证可用性、适配器功能、模型描述符、模型
  计数和合并特征。路由提供商包括他们的安全目标/
  后备摘要。
- 配置 `:model-capabilities` plists 接受所有新标志；运行时
  `runtime-model-report` 包括 `:provider-catalog` 以及更丰富的
  `:model-capability`/`:capabilities`，CLI `model` 打印新标志，
  提供者功能，以及路由目标/后备策略。

### 模型路由和回退（`src/llm/routing.lisp`，从 M31 中的提供者移出）

- `model-route-target` 保存目标提供商 ID，可选模型覆盖，
  和可选的 `:requires` 功能列表（根据模型功能进行验证
  词汇）。 `routing-provider`是普通`llm-provider`注册
  在提供商注册表中的路由 ID 下；它保存有序目标 (1-16)，
  `:fallback-on` 列表、注册表参考、可选的诊断回调，以及
  最后一次调用尝试记录。
- 路由配置 plist (`:id :targets :fallback-on`) 通过以下方式进行验证
  输入`invalid-model-route`；自我定位和定位另一个路由
  提供程序被拒绝（安装验证目标存在）。默认
  后备类型有超时/速率限制/瞬态/响应/意外/
  身份验证/未知提供商； `NIL` 禁用回退。型材接受
  `:model-routes`，提供程序安装后调用；路由提供商默认
  模型源自第一个目标的显式模型或提供者配置的模型。
- 召唤（`provider-complete`、`provider-stream`、`provider-stream-v2`）
  解析每个目标提供者，导出有效模型（目标覆盖，
  提供者配置的模型，或请求模型），仅在以下情况下重建请求
  模型更改，检查 `:requires` 与 `provider-model-capability`
  （缺少目录条目或缺少功能标志着目标不合格），并且
  调用目标错误安全装箱作为提供者错误。仅发生回退
  仅当存在另一个目标时才针对已配置的故障类型；流媒体
  回退适用于流设置（一旦流返回，中流
  故障传播不变）。所有不符合条件的路线信号
  `provider-invalid-request-error`，使用代码`:no-eligible-target`。
  尝试记录暴露目标/提供者/模型/状态/原因/安全条件
  元数据；诊断回调接收安全路线/从/到/尝试/原因
plists 并在配置文件安装时连接到上下文诊断接收器。

### 单用户远程控制客户端(`src/control/client.lisp`)

- `control-client` 包装用户提供的输入/输出流
  (`make-control-stream-client`) 或 SBCL 环回 TCP 套接字
  （`connect-control-socket-client`，主机限制为`127.0.0.1`/`localhost`，
  端口 1–65535，可选设置超时）。它是线程不安全的并且是单用户的
  设计；套接字客户端拥有/关闭其流/套接字。
- `control-client-request` 分配连续的请求 ID，写入版本化的
  令牌验证的信封，读取/验证响应信封，验证
  id 相关性，并返回信封。 `control-client-call`返回
  `:result` 或信号 `control-remote-error` 携带服务器代码/详细信息以及
  回应；传输故障信号`control-client-transport-error`。
  帮助程序提供 ping/功能/快照/跟踪以及最后光标跟踪。
- CLI 添加 `serve socket [--port N]` （需要像 `serve control` 这样的身份验证令牌，
  绑定`127.0.0.1`，用实际端口打印监听行，运行直到
  停止）和`remote`（`ping|capabilities|snapshot|follow|approvals|questions|
  request METHOD [--params-file FILE]`）通过环回与令牌要求和
  远程代码到退出代码的映射。控制主机能力广告
  `:remote-control`、`:socket-client`、`:model-routing`、以及
  `:provider-capability-catalog`。这不是多用户/TLS 部署；远程
  预计将通过 SSH/本地端口转发到达主机。

### OTLP 跟踪、指标和遥测摘要 (`src/control/observability/telemetry.lisp`)

- `otlp-trace-payload` 从会话事件中导出确定性`resourceSpans`：
  转弯跨度和子模型/工具步骤跨度（仅限步骤开始/结束和助手
  尝试创建步骤跨度）、32 十六进制跟踪 ID、16 十六进制跨度 ID/父 ID 通过
  来自导出器的确定性 FNV-1a 哈希、状态代码、开始/结束时间
  `:timestamp-function` 或序列派生的后备，以及来自的令牌属性
  助理尝试回应。
- `otlp-metrics-payload` 构建累计 `resourceMetrics` 总和（聚合
  时间性 2，单调）用于会话事件、完成的回合、模型步骤，
  工具调用、工具错误和提示/完成/总令牌总数。
  `session-telemetry-summary` 在本地公开相同的计数/令牌。
- `otlp-exporter`添加经过验证的`traces-endpoint`/`metrics-endpoint`插槽；
  当省略时，它们从`/v1/logs`端点派生到`/v1/traces`并且
  `/v1/metrics` 或附加`/v1/<signal>`。 `otlp-export-traces`/
  `otlp-export-metrics` 和会话句柄便利导出器执行一项
  每个信号同步 JSON POST； `export otlp --signal logs|traces|metrics`
  将日志保留为默认值。导出仍然是出站并且永远不会改变
  持久的会话日志；没有 protobuf/gRPC、异步重试队列、通用
  每个工具调用范围，或分布式上下文传播。

## 可观察性、质量门和分布 (M18)
### 运行时元数据和错误代码参考

`ailh-kernel`暴露`+ailisp-harness-version+`/`+ailisp-harness-release+`，
`ailisp-harness-version-string`和`ailisp-harness-runtime-info`（实施，
实施版本、版本、发布）。 CLI 版本输出包括
发布后缀，以及存储库根记录中的 `VERSION` `0.2.0`。

`ailh-control`加上`control-error-code-reference`并且
`errors.lisp`中的`control-error-code-find`，描述稳定控制
协议代码（请求/版本/身份验证/光标/批准/问题/超时/繁忙/
传输/未找到/失败/内部）、提供程序故障类型、CLI 退出代码、
和可重试性/注释。该引用是普通的读取时不可变的数据，因此客户端
诊断可以提供一致的代码；请参阅[错误代码.md](error-codes.md)。

### 控制主机和 CLI 会话检查

控制主机增加了五个方法：`:session/projection`（持久会话
元数据、生成、事件/消息/跟踪计数、工具/令牌使用、压缩
状态，并选择加入投影消息/跟踪），`:session/search`（线性
默认情况下不区分大小写的事件搜索，具有序列/类型/事件匹配和
区分大小写选项），`:errors`/`:inspect/error-codes`（错误代码
参考）和`:diagnostics/report`（运行时信息、协议版本、运行状况
`:ok`、功能、诊断摘要和错误代码）。能力
宣传`:session-projections`、`:session-search`、`:error-codes`，以及
`:diagnostics-report`。 CLI 将它们公开为 `sessions projection SESSION-ID
[--with-messages] [--with-trace]`、`sessions search SESSION-ID TEXT
[--case-sensitive]`、`errors` 和 `diagnostics report`。

### OTLP/HTTP JSON 日志导出器

`ailh-observability`是一个独立的ASDF系统，取决于核心
内核、会话和提供程序系统。 `otlp-exporter` 验证绝对值
`http(s)`端点，显式标头列表，服务/范围/版本元数据，
正超时、记录批次限制和运输。 `otlp-log-payload` 构建
OTLP JSON `resourceLogs` 有效负载（规范事件 S 表达式主体加上
事件类型/序列/会话/回合/步骤属性和可选时间戳），
`otlp-export-events` 批量记录限制内的记录，`otlp-export-session-log`/
`otlp-export-session-handle` 通过读取持久会话日志和 POST 批次
注入 `http-transport` 或默认的共享卷曲传输，接受 2xx 和
将传输/协议故障映射到`otlp-export-error`。会话日志
仍然是运行时的事实来源； OTLP 导出是出站且同步的。
参见 [observability.md](observability.md)。

### 质量门、基准、覆盖范围和包装

- `scripts/bench.sh` 在确定性合成上运行 `scripts/benchmark.lisp`
  事件工作负载（默认 40 轮 × 13 个事件，2 次迭代）并验证
  第二个日志的编码摘要与第一个日志匹配，然后运行
  具有真正内置工具执行的代理循环的最大（10，迭代）周期，
  运行时组装/幂等关闭、文件支持的会话持久化/重新打开、
以及具有结构不变性和摘要门的 OTLP 跟踪/度量推导。
  时间仅供参考；见`docs/performance.md`。
- `scripts/check-acceptance.sh` 和 `:ailh-acceptance` 套件（也
  由完整的 FiveAM 套件运行）练习真实的 CLI 子进程、本地 HTTP
  兼容 OpenAI 的 SSE 提供程序、内置工具、持久的会话生命周期和
  简历、交互式审批、配置文件 MCP stdio 集成和 OTLP HTTP
  跟踪/指标导出；参见`docs/acceptance.md`。
- 可选现场验收（`scripts/check-live-acceptance.sh`+
  `scripts/live-acceptance-verify.lisp` + `profiles/live-acceptance-*.sexp.example`)
  在`check.sh`之外：它需要显式的`LISP_HARNESS_LIVE_E2E=1`，
  提供商密钥/环境，以及用户编辑的带有市场数据 MCP 的配置文件；失踪
  盖茨跳过（出口 0），预检验证配置/凭证/种类不匹配
  如果没有网络，任何实时请求之前都会出现显着的令牌/成本警告，
  运行后验证需要非空的最终答案加上成功
  `MCP__*` 启用 MCP 检查时的工具结果。可选用户提供
  代币价格根据会话代币总数生成本地估计成本摘要
  （明确不是提供商发票）。 `:ailh-live-acceptance`
  套件（95 个检查）测试跳过门、模板/试运行、价格验证和
  估计和确定性的本地模拟编排。
- 可选市场数据 MCP 健康状况 (`scripts/check-market-mcp.sh` +
  `scripts/market-mcp-health.lisp` + `profiles/market-mcp.sexp.example` +
  `examples/market-data-mcp/market-data-mcp-wrapper.sh.example`）组装
  配置文件运行时没有 LLM 提供商调用，报告每个服务器的状态和
  过滤工具，并可选择通过受保护的管道执行一个工具；
  `:ailh-market-mcp` 套件（88 个检查）确定性地涵盖了它。
- `scripts/run-tests.sh` 运行完整 FiveAM 套件；`run-tests` 写出
  `build/reports/fiveam-junit.xml` 与 `build/reports/fiveam-summary.txt`
  （可用 `AILH_TEST_REPORT_DIR` 覆盖目录）。测试系统按模块目录组织，并包含
  确定性的 `:ailh-property`、`:ailh-portability` 与 `:ailh-stress` 套件
  （`AILH_STRESS_SCALE` 可放大压力测试，默认 1）。
- `scripts/check-coverage.sh` 在 SBCL `sb-cover` 下运行完整 FiveAM 套件，
  写出 `coverage/lcov.info` 与 `coverage/summary.txt`，仅统计 `src/` 系统文件，
  低于 `LISP_HARNESS_COVERAGE_MIN`（默认 40%）时失败。
- GitHub Actions 运行 `./scripts/check.sh`，即使门禁失败也会上传 `test-reports`
  （`build/reports/fiveam-junit.xml`、`build/reports/fiveam-summary.txt`）与
  `coverage-report`（`coverage/lcov.info`、`coverage/summary.txt`）artifact。
- `scripts/build-executable.sh` 保存独立的 SBCL 可执行文件
  `cli-main` 作为顶层。`scripts/build-release.sh` 从 Git 可见文件构建可复现源
  tarball，并生成 `BUILD-MANIFEST.sexp`、标准化 mtimes/ownership 和 gzip
  标头以及写入 `.sha256`。manifest 记录产品版本/release/许可证、Git commit
  与工作区状态、Lisp 实现及版本、ASDF 版本、依赖版本、构建配置和目标平台；
  `check-release.sh` 校验这些字段、断言两个构建共享摘要，并对解压后的 CLI
  与独立可执行文件进行冒烟测试。
- `scripts/check.sh` 运行每个系统的干净编译（包括
  可观察性）、FiveAM 测试（包括验收）、Emacs 检查、CLI 烟雾
  测试、双语自述文件一致性检查、基准/稳定性、覆盖范围
  门，并通过一个命令释放检查。
- `scripts/check-docs.sh`（助手`scripts/docs-consistency-check.lisp`）检查
  `README.md` 与 `README.zh.md` 匹配标题级别序列，
  相同的隔离代码块、跨语言链接目标奇偶校验（忽略
  语言切换链接）以及有效的相关链接；可选`PROJECT_ROOT`
论证支持孤立测试。它不判断语义翻译
  质量。

## 默认运行时程序集和配置文件 v2 (M19)

`ailh-runtime` 位于功能系统之上、CLI 之下。它
不添加内核知识：它组成现有的提示/上下文、工具
管道、会话、编排和集成系统到默认
代理运行时。

- `runtime-configuration` 由 `make-runtime-config` 构建或
  `runtime-config-from-profile-plist`。它解析工作区根目录/目录
  和说明文件、附加只读根、沙箱/批准/网络
  设置、验证的 MCP/LSP 服务器配置（已解析的相对路径
  针对配置文件目录）、技能目录、启用/禁用工具
  名称，以及上下文窗口/压缩/溢出/工件选项。无效值
  信号`invalid-runtime-config`； CLI 配置文件加载将它们包装为退出代码
  `4` 配置文件错误。
- `make-runtime`构建提示段注册表、工作区指令
  加载器、预算注册表、压缩/溢出策略、内容存储（文件存储
  当`:artifact-directory`配置时），技能注册表，工具
  具有沙箱策略和批准策略的注册表/执行器，并启动MCP/LSP
  经理。每个服务器管理器的错误被隔离并报告
  `runtime-diagnostics`； `runtime-close` 幂等地关闭管理器。
  MCP 服务器指令注册到共享提示注册表中。
- 运行时上下文键公开运行时、工具注册表和工具执行器
  （`context-runtime`、`context-runtime-tool-registry`、
  `context-runtime-tool-executor`) 因此运行时创建后加载的插件可以
  贡献工具/服务。已安装`:enabled-tools`/`:disabled-tools`过滤器
  工具； MCP 延迟加载应使用每个服务器允许/拒绝过滤器。
- `runtime-create-agent` 使用运行时注册表/执行器创建代理，
  每个型号的令牌计和`context-governor`，系统提示结合
  组装的提示部分、持久的工作区指令同步以及
  可选主机提供的会话句柄/检查点功能。控制主机
  准备会话句柄/事件日志/挂钩并将它们传递给`:agent-factory`；
  CLI `run`/`chat`/`serve` 使用 `runtime-make-agent-factory`，消除了
  组装配置文件的旧默认空工具执行器路径。
- `runtime-effective-config` 返回清理后的配置（环境条目
  仅名称和 HTTP 标头名称，而不是标头/环境值）以及实时提示
  部分、注册工具、技能和经理诊断。 CLI `config
  dump`、`schema dump`和`diagnostics`附加运行时有效配置，
  分别是架构和实时诊断。
- Profile v2 支持`:workspace-root`、`:workspace-directory`、
  `:additional-roots`、`:sandbox-mode`、`:approval-policy`、
  `:allow-network-p`、`:mcp-servers`、`:lsp-servers`、`:skill-directories`、
  `:enabled-tools`、`:disabled-tools`、`:instruction-files`、
  `:instruction-max-file-bytes`、`:instruction-max-total-bytes`、以及
`:context`（`:context-window`、`:output-reserve`、`:pressure-threshold`、
  `:critical-threshold`，压实选项，溢出选项，
  `:artifact-directory`）。

已知的 M19 限制：运行时共享一个工具注册表/执行器和批准
勾引其代理人； MCP/LSP 管理器按 CLI 进程启动并关闭
拆解时。流媒体/审批交互由上面的M20/M21提供。

## 内置工具和保护执行（M20）

`ailh-builtins` 提供默认基线工具目录，同时
保留工具定义/执行器分离和 M11 保护管道。
`register-builtin-tools`在运行时注册后被`make-runtime`调用，
存在执行者、内容存储和策略；保留简单的工具注册表
除非调用者显式注册工具，否则不会填充。

- **定义和权限** — `builtin-tool-definitions` 描述
  `read`、`write`、`edit`、`apply_patch`、`glob`、`grep`、`bash`、`web_fetch`、
  `web_search`、`ask_user_question`、`read_artifact`。运行时注册
  安装绑定到规范的处理程序和 `tool-permission` 声明
  工作区/附加根：读/glob/grep 低风险只读，写/编辑/
  apply_patch 中等风险工作空间写入，bash 高风险需要批准
  和 shell 可执行文件/工作目录白名单、web/interaction/artifact
  低风险。 `:enabled-tools`/`:disabled-tools` 过滤已安装的目录。
- **文件系统边界** — 针对工作空间解析相对路径
  目录；词法规范化拒绝 NUL/空路径和规范
  授权在包含和沙箱检查之前解析符号链接。
  `glob`/`grep` 使用 lstat 遍历目录并跳过符号链接和非常规
  文件；读取/输出受字节/行/结果限制； `write` 可选地创建
  仅在授权最近的现有目录后才丢失父目录
  祖先；验证所有替换后，编辑/修补会自动运行。
- **进程边界** — `bash` 运行 `/bin/sh -c` 至 `run-tool-process`
  具有明确的清洁环境（`LANG=C`除非提供）、工作区
  工作目录包含、执行器/工具/用户最小超时、
  协作取消、进程树终止、沙箱后端包装、
  和有界的标准输出/标准错误。超出上限的字节将被标记为截断。
- **Web 策略和传输** — `web-config` 验证允许/拒绝
  域、`:allow-private-network-p`、重定向/字节/超时边界和搜索
  后端设置（具有显式端点和环境的`:none`或`:tavily`
  凭证名称）。 `web-transport` 可注射（`function` 运输
  测试）带有卷曲后备；请求验证 HTTP(S) URL，拒绝
  凭据/不支持的方案，强制执行沙箱网络访问和域
  每跳策略、遵循有界重定向、限制响应字节和包装输出
  在不受信任的外部内容标记中。没有硬编码的凭据。
- **交互和工件** — `ask_user_question` 使用
  `question-hook` 由控制主机绑定，这会创建一个悬而未决的问题，
发出事件，阻塞直到答案到达，并处理超时或运行
  使用 `tool-question-error` 取消。没有钩子的直接运行时会失败
  关闭。 `read_artifact` 从运行时内容中检索有界切片
  商店，向特工提供 M10 泄漏物品。
- **可观察性** - 内置重用权限/沙箱/批准/副作用
  审计事件、副作用意图检查点、执行器指标和上下文
  州长泄漏。 `runtime-diagnostics` 包括经过净化的 `:web` 政策和
  注册工具；配置文件 v2 转储包括 `:web`，不含环境/标头
  价值观。

已知的 M20 限制：`grep` 正则表达式是一个小子集，`glob`/`grep` 跳过符号链接，
shell 执行是一次性的，没有 PTY/作业控制或每个子可执行文件
shell 内的白名单，curl/web 响应被下载然后被限制，
仅 Tavily 内置为搜索后端，并且批准/问题挂钩
由代理在一个运行时共享。提供交互式审批演示
通过 M21。

## 交互式 CLI/TUI、实时事件和人工命令 (M21)

M21 将控制事件流连接到终端工作流程，无需更改
M20 工具管道或会话格式：

- **代理钩缝：** `agent-hook-set` 获得 `:tool-event` 回调
  （`:started`/`:finished` 带有工具/呼叫/状态/结果/条件/预计
  观察）； `context-controller` 获得`agent-compact-context`
  按需压实。代理循环在不知道的情况下发出这些钩子
  客户端或渲染器。
- **控制主桥：**辅助流事件变为`assistant.delta`，
  `assistant.tool-call-delta`、`assistant.usage`、`assistant.stream-finished`、
  和`assistant.block`；预步骤/工具/转钩添加`turn.started/finished`，
  `step.started/finished`、`tool.requested/started/finished/denied/failed`；
  运行摘要包含令牌使用情况。事件使用现有的有界序列
  响铃、光标跟随、重新同步和协议 v1 安全线路数据；功能添加
  `:live-events`、`:streaming`、`:human-commands`、`:interactive-control`。
- **人类命令：** `human-command-registry` 存储标准化命令和
  处理程序； `control-host-dispatch-human-command` 发出开始/完成/失败
  events，将 `:human-command` 扩展事件附加到附加会话中
  记录，并且从不注入模型消息。 CLI 安装 `/help`、`/session`、
  `/resume`、`/model`、`/permissions`、`/skills`、`/compact` 和 `/quit`。
- **流式 CLI 和 TUI：** `ailh-cli` 异步运行代理并
  轮询光标批次、渲染流式助手文本、工具卡/进度/
  结果预览、使用/步骤/转弯/状态行和错误。批准提示
  显示工具/参数/风险并通过`control-host-decide-approval`做出决定；
  问题通过`control-host-answer-question`提示回答；
  非交互式运行自动拒绝批准并自动回答问题以避免
  阻塞。 Ctrl-C 设置由事件循环处理的协作取消标志。
  `cli-event-renderer`和`cli-tui`共享相同的事件渲染；
`cli-tui` 添加 ANSI 隔屏重画、回滚、状态栏、工具
  卡片和历史/斜杠完成助手。 `--stream`/`--no-stream`,
  `--tui`/`--plain`、`--permission-mode`、`--approval-policy`、`--add-dir`
  选择行为；权限标志重建经过验证的运行时配置。

已知的 M21 限制：TUI 输入是面向行的（无原始模式编辑或按键）
历史导航）； Ctrl-C 处理是 SBCL 特定且协作的；直播
事件是有界的内存游标轮询（缓慢的客户端从
快照）；非交互式问题会收到占位符答案，而不是
交互解决；渲染是纯文本，没有 markdown/图像。

## 无头 NDJSON、会话可见性和附件 (M22)

M22 将现有的控制/会话/上下文/提供程序机制公开给脚本
和终端用户，无需添加第二个运行时：

- **NDJSON 渲染器：** `cli-json-renderer` 子类化事件渲染器并
  每个控制事件发出一个版本化信封
  （`{"schema":"ailisp-harness.run.event","version":1,"type":...,
  "sequence":...,"run_id":...,"data":...}`）。 `cli-json-value` 标准化 Lisp
  plists/关键字/t 作为snake_case 对象/字符串/布尔值；错误变成
  `cli.error` 放入信封并保留退出代码。 `run -` 读取有界标准输入；
  `--session-id`别名`--session`。架构记录于
  `docs/json-events.md`。
- **会话生命周期：** `session-handle-update-metadata` 合并元数据/标题
  并在保留事件的同时重新实现； `session-handle-export-data`
  (`ailisp-harness.session.transcript` v1) 和
  `session-handle-export-markdown` 保留事件日志来源和支持
  剪切序列。控制主机添加`:session/update`、`:session/fork`、
  `:session/export`、`:session/replay`、`:agent/context`、`:agent/compact`
  具有附加能力的方法；会议摘要包括头衔/血统。
  CLI 添加了 `sessions update/fork/export/replay/pick`、`--title/--format/
  --cut-sequence/--output`、`chat --pick-session` 和 `--compact`。
- **上下文/模型可见性：** `agent-context-report` 报告估计
  代币、压力、预算、使用锚点、压缩策略/计数/最后一个事件；
  `runtime-model-report` 报告经过编辑的提供商摘要、凭证
  可用性、能力目录/上下文限制以及推理工作；
  `runtime-prompt-report` 报告提示摘要/部分和工作区
  指令链来源/内容。 CLI `context`/`model` 和斜杠
  `/context`/`/model` 渲染这些； `context SESSION-ID` 也预估会期
  使用运行时预算注册表的消息令牌/压力。
- **提供商/模型配置：**配置文件/提供商`:model-capabilities`接受
  功能实例、plist 或模型字符串并对它们进行规范化；
  `llm-provider` 获得安全的默认功能/摘要/凭证方法。
  仅`openai-compatible-provider`接受`:reasoning-effort`
  (`:low`/`:medium`/`:high`)，在请求正文中发送`reasoning_effort`，并且
  在摘要中公开它； DeepSeek 因配置错误而拒绝它。
- **附件：** `cli-ingest-attachments` 解析显式 `--attach` 路径
  和相对于工作空间目录的空格 `@path` 标记，强制执行
  规范工作区/附加根包含，拒绝目录，NUL/
  二进制数据、无效 UTF-8 以及超过 64 KiB 的文件，上限为 4 个文件/128 KiB
  总计，按规范路径进行重复数据删除，将有界文本块附加到
  提示，并发出 `attachment.ingested` 控制事件。
  `cli-attachment-complete` 提供有界、隐藏过滤的 `@` 补全
  在工作区根目录下（连接到`cli-tui-complete-input`）。

已知的 M22 限制：NDJSON 是 stdout 行输出而不是双向
协议；二进制/图像/PDF 附件和 markdown-link 语法被推迟到
M25；附件路径相对于工作区目录解析； `--json`力
禁用交互式批准/问题；实时会话写句柄阻止
并发元数据更新；推理工作是特定于适配器的。

## 编排产品化（M23）

M23 将 Orchestration 2.0 引擎与用户/产品层分开：

- **运行时/会话绑定：** `orchestration-runtime` 保存工具执行
  上下文、技能目录、工作流注册表、子代理管理器和正在运行的
  运行时的工具注册表/执行器。 `orchestration-session-state-for` 懒惰地创造
  `session-log` 或持久的任务存储和作业管理器
  `session-handle`，并将运行时作业模板同步到每个会话中。
  编排工具处理程序解析活动会话
  `tool-execution-context-agent` → `agent-event-log`，因此父代理和子代理
  工具写入自己的持久日志。
- **分层技能：** `make-runtime` 构建有序层
  `~/.ailisp-harness/skills`（用户，优先级10），`<workspace-directory>/skills`
  （工作空间，25），`<workspace-root>/skills`（项目，30），并配置
  `:skill-directories`（个人资料，40+）。现有目录已规范化
  并传递到`skill-catalog`；懒惰`skill`、`skills list/reload`、
  `runtime-reload-skill-catalog`和`/skill`在同一目录上运行。
  `orchestration-inject-skill-catalog` 仅记录持久目录指令
  当技能存在时，避免空提示污染。
- **模型工具：** `orchestration-tool-definitions` 注册 M15/M23
  具有低风险读取工具和中等风险变异工具的功能（无
  编排级审批提示；底层文件系统/shell/web 工具
  保留自己的权限/沙箱/批准）。 `:enabled-tools`/
  `:disabled-tools` 过滤仍然适用于运行时/代理创建。
- **工作流程文件：** `load-workflow-file` 安全读取单个
  `workflows/<id>/workflow.sexp` `(:id :description :steps :metadata
  :max-turns)` plist，其中 `:steps` 条目在 `*read-eval* nil` 下使用 `:id :description :prompt
  :skill-id :max-turns :metadata` 和关键字包。
  后面的目录会覆盖前面的定义。执行保持顺序
  通过 `run-orchestration-workflow`/`resume-orchestration-workflow`，其中
需要显式的提供者 ID 和模型并重用运行时代理工厂；
  注册到 `runtime-register-workflow` 的编程工作流程可能会携带
  Lisp 输出解析器。
- **子代理/作业：**托管子代理使用运行时的工具注册表/执行器
  加上父代理的提供者/模型，强制执行`:subagent-max-active`/
  `:subagent-max-depth`，默认为内存会话后端，切换到
  设置 `:subagent-session-directory` 时的文件后端。职位已登记
  作为运行时模板（`runtime-register-job`）并通过`job_run_due`勾选；
  时间表保留在内存中并由调用者驱动。
- **Control/CLI/TUI:** 控制主机将 `:orchestration` 添加到会话
  投影/细节，`:orchestration` 运行时报告到快照，附加
  方法`:orchestration/get`、`:orchestration/skills/reload`、
  `:orchestration/workflow/run|resume`、`:orchestration/subagents`、
  `:orchestration/subagent/cancel`，并在之后发出`:orchestration.updated`
  编排工具完成。 CLI 添加 `orchestration [SESSION-ID]`，
  `skills list/reload`, `workflows list/run/resume/status` (`--input`,
  `--run-id`), 斜杠命令`/skill`, `/orchestration`, `/plan`, `/todos`,
  `/goal`、`/tasks`、`/jobs`、`/subagents`、`/workflow` 和 TUI 状态字段
  对于计划/目标/待办事项/任务/工作/子代理/工作流程。

已知的 M23 限制（带有 M35 扩展）：M23 单工厂工作流程运行程序
是连续的，并且它的描述符文件无法编码 Lisp 输出解析器（M35
添加带有分支、有界并行波的版本化 DAG 工作流程，
重试/超时、计时器/信号/批准、补偿和持久恢复）；
编排工具风险中等，没有每次调用批准提示，并且依赖
关于风险行为的基础工具政策；工作时间表是
驻留在内存中并由调用者勾选；计划模式/目标是建议性的；子代理
除非配置，否则子会话使用内存后端；团队/角色
协作由父子管理的子代理、任务DAG、
进程内 M35 消息路由器/协调器、父级可见事件、代理组、
以及进程内版本化黑板而不是分布式多代理
经纪人。

## 配置文件、捆绑包和插件管理 (M24)

配置模式域、验证优先级（模式默认值、出厂时
组合、`:extends`、配置文件、配置文件/CLI 补丁、捆绑包、环境
参考文献和秘密参考文献）记录在
[配置.md](configuration.md)。

M24 将操作/配置知识保留在内核之外并将其放入
`ailh-management` 系统加上运行时配置/CLI 接缝：

- **分层配置文件：** `read-safe-profile-file` 读取一个 S 表达式 plist
  在安全的阅读器/包设置下使用 `*read-eval* nil`。 `compose-profile`
  发货默认层（优先级 0），选定的发货组合
  （`:headless`/`:tui`/`:serve`，优先级5），`:extends`剖面父链
  （优先级增量，从引用配置文件解析的相对路径
  目录）、叶配置文件、配置文件 `:patches` 和 CLI `--patch` 覆盖
（从 cwd 解析的每个补丁路径）。仅`:context`和`:web`深度合并
  逐个按键；其他键替换。构图控制键（`:extends`、
  `:patches`、`:composition`) 在运行时之前从有效值中剥离
  配置。循环、深度过大、重复/未知键、不安全值以及
  无效类型引发 `invalid-management-profile`；个人资料读者仍然
  拒绝原始提供商机密。转储暴露层出处、有效 plist、
  运行时配置和没有环境/标头值的架构。
- **捆绑包：**运行时配置默认添加 `:bundles`/`:disabled-bundles`
  定义`(:builtin-tools :workspace-instructions :orchestration :mcp
  :lsp)`。 `make-runtime` 之前咨询`runtime-config-bundle-enabled-p`
  注册内置工具、加载工作区指令、构建
  技能/工作流程/子代理/编排工具，以及创建 MCP/LSP 管理器；
  `runtime-bundle-report` 和诊断呈现启用/禁用定义。
  未知的包名称无法验证；禁用编排会跳过技能
  安全地进行注册表安装和上下文注入。
- **插件存储：** `plugin-store` 使用主目录（默认
  `~/.ailisp-harness/plugins/`、配置文件 `:plugin-directory` 或 CLI
  `--plugin-dir`）加上额外的发现目录（`:plugin-directories`）。
  `plugin-install` 复制包含 `plugin.sexp` 的源目录
  事务性（临时目录+替换，可选`:force`），
  `plugin-install-system` 为现有的 ASDF 系统编写安全清单，
  和`plugin-remove`/`plugin-why`/`plugin-doctor`验证ID并报告
  描述符/系统/工厂/依赖/加载/注册状态。 CLI `plugin
  list/add/remove/why/doctor/reload/restart` 解析存储，加载
  需要时配置内核，并使用 `kernel-replace-plugin`/
  `kernel-register-plugin`/`kernel-start-plugin` 用于事务生命周期
  操作。
- **生命值和重新加载：** `runtime-reload-mcp`/`runtime-reload-lsp` 删除旧的
  工具 ID、关闭旧管理器、构建/启动替换、重新应用工具过滤器、
  并在失败时重新启动旧配置；禁用的捆绑包返回
  `:bundle-disabled` 无需启动服务器。 `runtime-reload-skills` 别名
  目录重新加载，`runtime-reload-all` 聚合技能/MCP/LSP 结果。
  `management-health-report` 结合了运行时诊断、内核/插件
  快照或控制诊断、插件医生、组合摘要、捆绑包
  报告并标记问题（`:healthy`/`:degraded`）； CLI `health [--json]`
  渲染文本或 JSON，以及每层 `reload [all|skills|mcp|lsp]` 报告
  状态。手动重装权威；没有启动观察程序/守护进程。

已知的 M24 限制：插件存储基于本地副本/清单，没有软件包
管理器、市场、签名验证或自动监视重新加载；
ASDF/工厂检查取决于当前映像中加载的系统；交易性的
内核替换无法消除任意插件的副作用； `:context`/`:web`
是唯一深度合并的配置文件密钥； MCP/LSP 重新加载批量重启管理器
无需淘汰陈旧的提示说明部分； CI 工作流程需要网络
Quicklisp 安装，并且不通过托管运行者冒烟测试进行
这个存储库。

## 外部协议适配器（M25.1）

外部协议支持是 UI 中立 M16 控件上的适配器层
主持人；内核、代理循环、提供程序和默认 CLI/TUI 路径是
不变：

- **传输/编解码器：** `ailh-protocols` (`src/control/protocols/`) 实现
  基于 stdio 的行分隔 JSON-RPC 2.0，严格请求/通知/响应
  解析，标准错误代码（`-32700`/`-32600`/`-32601`/`-32602`/`-32603`），
  控制代码映射 (`:invalid-request` → `-32602`, `:unknown-method` →
  `-32601`、`:not-found`→`-32004`、`:unauthorized`→`-32001`、其他控制
  失败 → `-32000` 与 `control_code`/`details` 数据），最小
  `json-rpc-client`，以及可转换的 JSON/控制线助手。无效的 JSON
  产生解析错误响应并且 stdio 循环继续。
- **控制适配器：** `control-adapter` 包装 `control-host`，标准化
  方法字符串/关键字，并使用主机的调用 `control-host-request`
  本地身份验证令牌。没有协议适配器绕过控制主机的方法或
  其会话/代理/批准/问题状态；可选的 `:streaming-p` 参数
  `:agent/create` 为适配器创建的代理启用实时事件流。
- **ACP stdio 服务器：** `make-acp-server`/`acp-serve-stream` 实现
  `initialize`（协议版本1、`agentInfo`、`loadSession`、
  提示/mcp 功能），`session/new`（创建持久控制会话并
  来自适配器/提供商/模型/最大转数默认值的流代理），`session/load`
  （恢复持久控制会话并重播用户/助理文本
  `session/update`), `session/prompt`（仅文本内容块；启动异步
  控制运行并将控制事件转换为 ACP `agent_message_chunk`，
  `agent_thought_chunk`、`tool_call` 和 `tool_call_update` 通知，然后
  返回`stopReason`）和`session/cancel`通知/请求（映射到
  控制`:agent/cancel`）。待定的控制批准被桥接为
  `session/request_permission` 带有允许/拒绝选项的请求并得到答复
  经`:approval/decide`；互动问题会收到不受支持的通知。
  非空 ACP `mcpServers` 在配置文件指导下被拒绝； `cwd` 是
  已记录但不会覆盖配置文件工作区。 ACP提示工人运行
  在 SBCL 线程中（具有同步回退）并同步 stdout 写入；
  EOF 等待活跃的提示工作者。
- **SDK JSON-RPC stdio 端点：** `make-sdk-server`/`sdk-serve-stream` 公开
  `initialize`、`ping`、`shutdown`、显式 `control/call`（方法 + 参数）、
  以及直接调度广告控制方法（例如
  `session/create`、`session/list`、`snapshot`）通过 JSON-RPC 2.0。 JSON 参数
  转换为控制 plist，控制结果转换为 Snake_case JSON。
- **CLI:** `serve [control|acp|sdk]` 选择 S 表达式控制传输
（不变，仍然需要显式身份验证令牌）或 ACP/SDK stdio
  适配器。 ACP/SDK stdio 模式使用配置文件的provider/model/system-prompt/
  max-turns 默认值并且是本地信任适配器（启动的进程边界
  值得信赖；内部控制主机身份验证使用主机令牌）。

已知的 M25.1 限制：适配器仅限 stdio 且本地信任；可选的网络
远程 API (HTTP/websocket/SSE) 未实现。 ACP支持文本提示和
仅权限审批桥接（无图片/资源链接提示内容，无
ACP 管理的 MCP 服务器，无交互式问题映射）； `cwd` 被记录但是
运行时工作空间仍然是配置文件定义的； SDK公开了控制协议
没有 HTTP/TLS 或每次调用外部授权的本地 stdio。

## 多式联运附件 (M25.2)

多模式支持是现有 LLM 模型、运行时的附加层，
提供程序、CLI 和内置工具管道：

- **附件子系统：** `ailh-attachments` (`src/session/attachments/`)
  提供 Base64 编码/解码、FNV-1a 64 位十六进制摘要、媒体嗅探
  仅限 PNG/JPEG/GIF/WebP，以及 `attachment` 元数据（`id`、`kind`、`media-type`、
  `name`、`size`、`digest`、`bytes`、安全`metadata`）与`attachment://id`
  定位器。 `attachment-store` 默认情况下是内存支持的，或者是文件支持的
  目录（`.bytes`/`.meta` 安全的 S 表达式文件，尽力加载
  创作）。默认范围为 8 个附件，每个图像 2 MiB，每个文件 1 MiB，
  总共 4 MiB；字节通过摘要派生的 id 进行重复数据删除并进行验证
  种类/媒体/限制/计数/总计。 `attachment-to-image-block`/`file-block` 嵌入
  base64 `:data` 除非 `:include-data nil`。
- **内容模型：** `image-block`/`file-block` 获得可选的非空
  base64 `data` 插槽；扩展的 RFC-0002 块集现在还包括音频、
  视频帧、文档、JSON、拒绝、不可信文本和工具结果块。
  用户消息接受文本/多模式/JSON/不受信任的块（不
  推理/工具调用/工具结果），辅助消息接受整个块
  设置，工具消息接受文本/多模式/工具结果块，以及
  系统/开发人员消息拒绝块。会话快照编码，
  记录/伪造的提供者、流组装、消息角色验证和请求
  摘要保留新块。嵌入的 base64 有效负载受以下限制
  附件存储限制，但在会话日志/块中重复并膨胀
  线/会话大小大约为 4/3。
- **提供者有效负载：** DeepSeek 适配器将用户内容块编码为
  内联数据时使用 base64 的 `text`/`image`/`document` JSON 条目 `source`
  存在，否则 URL `source`；共享现有的辅助块编码
  不变。 OpenAI兼容适配器将用户内容编码为`text`，
  `image_url`（数据 URI 或 URI）和 `file` 部分（内联数据时的数据 URI
  存在，否则为文本 `[file attachment: ...]` 占位符）。文字
  没有块仍然是纯字符串以实现向后兼容性。 ACP提示
内容仍然是纯文本。
- **运行时/配置/内置：**配置文件/运行时键`:attachment-directory`，
  `:attachment-max-files`、`:attachment-max-image-bytes`、
  `:attachment-max-file-bytes`和`:attachment-max-total-bytes`配置
  运行时存储； `make-runtime`接受注入的`:attachment-store`，通过
  共享存储到`register-builtin-tools`，暴露
  有效配置中的`runtime-attachment-store`和表面`:attachments`以及
  诊断。 `read_image` 是一个低风险、读根、无需批准的内置程序
  通过标准执行者权限解析工作区包含的文件/
  审核管道，通过存储验证图像，并返回 JSON 描述符
  元数据/定位器（不是模型可见图像块或 OCR）。
- **CLI/控制：** `--image FILE`/`--file FILE`（可重复）`run`/`chat`
  解析工作区包含的路径，摄取到运行时存储中，发出
  `attachment.ingested` 带有种类/媒体类型/附件 ID/定位器的事件，以及
  传递带有提示文本的图像/文件块； `--attach` 保留有界 UTF-8
  文本语义。聊天媒体选项适用于下一个提示并在之后清除
  提交。控制`:agent/prompt`接受可选的`:content-blocks`安全
  线 plist（`:type :text|:image|:file` 加上特定于类型的字段和可选
  base64 `:data`); `control-host-start-agent-prompt`/`control-host-prompt`
  接受块对象并在存在块时允许出现空提示。
  控制线上的内联数据仍然受到其有界字符串限制。

已知的 M25.2 限制：附件是有界的本地有效负载（没有任意媒体）
转码、OCR/视觉分析、SVG 或清除之外的驱逐）； `read_image`
仅返回元数据/定位器； `--image`/`--file` 聊天选项是一次性的
没有聊天中附件命令的下一个提示； ACP 提示仍为纯文本；
没有数据的 OpenAI 兼容文件降级为文本占位符；控制线
内联数据的大小是有限的。

## 高级执行 (M25.3)

高级执行是现有工具之上的受保护的功能层，
许可、批准、沙箱、审计和输出预测管道，无需
内核变化：

- **终端管理员 (`src/tools/execution-adapters/terminal.lisp`):** `terminal-config`
  限制活动会话（默认 4），挂起的输出缓冲区 (256 KiB)，返回
  输出字节（64 KiB），默认等待超时，模式（`:auto`/`:pty`/`:pipe`），
  和可选的外壳。 `terminal-manager` 拥有运行时范围的会话，其密钥为
  `term-N`； `terminal_open` 通过 `prepare-tool-process` 生成外壳
  （权限白名单/沙盒包装器/授权目录）使用 SBCL
  `run-program :pty` 与 PTY 流或带有 stdin/stdout/stderr 的管道合并。
  后台读取器线程将输出附加到有界的挂起缓冲区中
  （用截断标志删除最旧的字符）； `terminal_send` 写道
  输入（可选换行符），在有界取消感知切片中等待，以及
  排出输出； `terminal_read`排水沟； `terminal_list`/`terminal_close`暴露
摘要/关闭进程树； `runtime-close` 关闭所有会话。 PTY 是
  仅限 SBCL/POSIX；管道模式需要 POSIX shell。
- **运行代码（`src/tools/execution-adapters/config.lisp`，`src/control/builtins/advanced.lisp`）：**
  `run-code-config` 验证启用标志、源/超时/输出边界，
  默认语言和语言白名单（`:name`，绝对现有
  `:executable`，`:arguments`含`{script}`，安全`:extension`）。默认
  发现添加了 `:shell`，外部 SBCL `:lisp`（显式 `--core` + 脚本，所以
  清洁环境有效）、`:python3`和`:node`仅在存在时；简介
  `:languages` 条目按名称合并/覆盖。 `run_code` 写出独特的
  通过`write-tool-file`（权限+
  沙箱写授权），执行`[executable args... script ...extra]`
  通过`run-tool-process`（权限白名单、失败关闭沙箱包装、
  干净的`LANG=C`环境，超时，取消，每个流输出限制），
  格式化`language`/`exit_code`/stdout/stderr，并删除其中的脚本
  `unwind-protect`。代码永远不会在harness Lisp 映像中进行评估；没有直播
  工具回调桥已实现。
- **浏览器/计算机使用适配器 (`src/tools/execution-adapters/adapters.lisp`):**
  `browser-adapter`暴露`open/navigate/snapshot/click/type/screenshot/close`
  具有明确的会话 ID； `computer-use-adapter`暴露
  `screenshot/click/type/key`。默认禁用的适配器无法关闭
  不具备的条件。函数适配器接受经过验证的 plist
  用于可信注入的函数（测试/用户）。 `advanced-execution` 曲目
  活动浏览器会话并验证 HTTP(S) URL、参数形状和
  适配器可用性；内置`browser`/`computer`工具属于高风险/
  需要批准，在浏览器网络之前检查沙箱`:allow-network-p`
  操作，发出 JSON 结果，并且不返回原始图形负载。
- **工作树管理器（`src/tools/execution-adapters/worktree.lisp`）：**
  `worktree-config` 验证启用标志、安全工作区相对目录
  （默认 `.ailisp-harness/worktrees`）、最大工作树（默认 8）和 git
  可执行的发现。 `worktree-manager` 规范化工作空间根，
  拒绝`.`/`..`/绝对遍历和符号链接转义，真实运行
  `git worktree add [--detach|-b branch]` 和 `git worktree remove --force`
  通过 `run-tool-process` 具有审批门控权限，跟踪条目并
  每个代理的活动工作树状态。 `worktree_create/enter/exit/list/remove`
  工具返回 JSON；活动工作空间分辨率被注入内置
  filesystem/image/bash/terminal/run_code 处理程序，因此进入工作树
  重定向相对路径和子进程工作目录，无需
  进程全局 chdir。权限仍然植根于基础工作区根目录
  （工作树位于其下方）； macOS 安全带配置文件明确允许
  `/dev/null` 写入 git 所需的内容。
- **运行时/配置文件接线：** `:terminal`、`:run-code` 和 `:worktrees` 配置文件
plists 规范化为配置对象（`%runtime-validate-plist-keys` 安全密钥
  检查），出现在有效的配置和架构中，并经过验证，失败关闭。
  `make-runtime` 接受 `:execution`、`:browser-adapter`，并且
  `:computer-use-adapter`，暴露`runtime-execution`，报告`:execution`
  诊断/有效配置，并在运行时关闭时关闭执行资源。
  内置注册共享运行时执行外观和工作空间
  提供者；所有新工具仍可按 `:enabled-tools`/ 进行过滤
  `:disabled-tools` 并通过集中管道，包括泄漏
  超大终端/run_code 结果的投影。

已知的 M25.3 限制：终端捕获仅为文本，没有完整的终端
仿真/屏幕模型，会话是运行时本地/通过 id 共享的，PTY 是
仅限 SBCL/POSIX，并且等待使用有界轮询； run_code 取决于配置
外部解释器并且没有实时工具回调桥；浏览器/计算机使用
适配器默认被禁用，需要可信编程注入（无
捆绑的浏览器/桌面驱动程序；适配器内部结构位于沙箱之外）；
工作树需要 git 存储库，仅跟踪当前运行时，
不要迁移hooks/config/instructions，并且创建/删除需要高风险
批准。

## Emacs 原生界面 (M7)

`ailh-control`系统提供只读控制平面和
检查命令设计为从 SLY/SLIME 或任何外部调用
评估者。 Emacs Lisp 包 `emacs/ailisp-harness.el` 渲染结果
在只读缓冲区中。

### 控制平面和注册表

- `control-plane` 显式注册内核、代理和会话存储
  由非零符号或非空字符串 id 键控，保留注册
  订单。操作：`control-kernel-register/find/remove/ids`，
  `control-agent-register/find/remove/ids`，以及
  `control-store-register/find/remove/ids`。重复的 ids 信号
  `duplicate-control-entry`；无效 ID 信号`invalid-control-id`；查找
  故障信号`unknown-control-entry`。
- `*control-plane*` 是一个可选的默认平面，仅在命令调用者时使用
  省略显式的`plane`； `install-control-plane`/`default-control-plane`
  管理它并缺少默认信号`control-plane-missing`。
- 通过省略 id 的查找选择第一个注册的条目。查找通过
  符号/字符串仅在大小写或符号名称上有所不同
  不区分大小写的名称匹配，这使得 Emacs 字符串提示方便，同时
  保留准确的 id 进行注册。

### 检查数据和 Slime/Slynk 友好命令

所有检查函数都接受可选的显式`plane`；当省略时，它们
使用`*control-plane*`。它们返回确定性的 plist 或格式化字符串
SLY/SLIME 可以编组为简单值：

- 内核/插件：`kernel-data`（id、状态、启动顺序、上下文键、插件
  plists），`plugins-data`，`render-kernel`，`render-plugins`。
- 内核 M14 设施：`kernel-config-data`（层数、有效值、
模式），`kernel-config-schema-data`，`kernel-services-data`（定义
  ids/依赖项/注入/范围/所有者/值标志），`kernel-transactions-data`
  （操作/插件/状态/条件/回滚错误）及其
  `render-kernel-*` 渲染器。
- 会话：`sessions-data`（带有`:store-id`的摘要plist），
  `session-data`（摘要以及消息和步骤 plist），
  `render-sessions`，`render-session`。 Session id NIL 选择第一个存储的
  会议； store id NIL 选择第一个商店。
- 代理跟踪：`agents-data`（id/provider/model/running/message 和 step
  计数），`agent-trace-data`（对话消息 plist 和结构化步骤
  plists），`render-agents`，`render-agent-trace`。 Agent id NIL 选择第一个
  注册代理。
- 消息 plist 携带角色/内容/工具调用元数据。模型步骤 plists 携带
  请求模型/消息计数/工具 ID 和响应消息/完成/模型/用法
  数据；工具步骤 plist 携带调用 id/名称/参数/结果；错误条件
  表示为报告文本加上原始条件类型名称。

### Emacs 缓冲区和传输

- `emacs/ailisp-harness.el` 通过 `sly-eval` 评估 Lisp 控制形式，然后
  `slime-eval`，或注入的`ailisp-harness-eval-function`（用于测试和
  海关运输）；如果没有可用的，则表示用户错误。
- 命令`ailisp-harness-kernel`、`ailisp-harness-plugins`、
  `ailisp-harness-sessions`、`ailisp-harness-session`、
  `ailisp-harness-agents`和`ailisp-harness-agent-trace`评估匹配
  渲染命令并以只读方式显示字符串`ailisp-harness-mode`
  缓冲区（源自 `special-mode`）。会话/代理提示接受空
  用于选择第一个条目的字符串。
- `g` 通过重新评估其形式来刷新缓冲区，`q` 退出窗口，并且
  缓冲区刷新函数是缓冲区本地的。加载包不会改变
  全局 Emacs 配置或键绑定。

## 插件示例

`ailh-plugin-example` 演示了协议：

- `example-plugin` 子类 `plugin` 并声明 `:greeting`
  具有字符串类型和默认值的配置规范。
- `plugin-start` 将 `greeting-service` 发布到上下文中
  `+greeting-service-key+`。
- `plugin-stop` 删除该服务。
- `plugins/example/plugin.sexp`描述了如何加载它。
- 该插件位于其自己的 ASDF 系统中，仅依赖于 `ailh`，
  证明内核不依赖插件。

## 错误模型

所有线束条件均源自 `harness-error`：
```text
harness-error
├── context-error
│   └── missing-context-entry
├── invalid-version-string
├── kernel-error
│   ├── invalid-kernel-state
│   ├── duplicate-plugin
│   ├── unknown-plugin
│   └── kernel-stop-error
├── plugin-error
│   ├── invalid-plugin-status
│   ├── plugin-dependency-error
│   ├── plugin-dependency-not-started
│   ├── plugin-dependency-cycle
│   ├── plugin-has-dependents
│   ├── plugin-id-mismatch
│   ├── plugin-version-mismatch
│   ├── invalid-plugin-version-requirement
│   ├── invalid-plugin-configuration
│   ├── unknown-plugin-config-key
│   ├── missing-plugin-config-key
│   ├── invalid-plugin-config-value
│   └── invalid-plugin-config-spec
├── plugin-descriptor-error
│   ├── invalid-plugin-descriptor
│   ├── duplicate-plugin-descriptor
│   ├── unknown-plugin-descriptor
│   ├── plugin-load-error
│   └── invalid-plugin-instance
├── llm-error
│   ├── invalid-llm-message
│   ├── invalid-completion-request
│   ├── invalid-completion-response
│   ├── invalid-stream-event
│   ├── invalid-retry-policy
│   ├── provider-registry-missing
│   ├── unknown-provider
│   ├── duplicate-provider
│   ├── llm-stream-cancelled
│   └── provider-error
│       ├── provider-timeout-error
│       ├── provider-rate-limit-error
│       ├── provider-transient-error
│       ├── provider-authentication-error
│       ├── provider-invalid-request-error
│       │   └── provider-context-overflow-error
│       ├── provider-response-error
│       └── provider-unexpected-error
├── tool-error
│   ├── invalid-tool-call
│   ├── invalid-tool-parameter
│   ├── invalid-tool-definition
│   ├── invalid-tool-arguments
│   ├── invalid-tool-output
│   ├── invalid-tool-handler
│   ├── invalid-tool-pipeline
│   ├── duplicate-tool
│   ├── unknown-tool
│   ├── duplicate-tool-handler
│   ├── unknown-tool-handler
│   ├── invalid-tool-permission
│   ├── duplicate-tool-permission
│   ├── invalid-tool-approval-hook
│   ├── tool-approval-denied
│   ├── tool-permission-denied
│   ├── tool-guard-denied
│   ├── tool-timeout-error
│   ├── tool-execution-cancelled
│   ├── tool-outcome-unknown
│   ├── invalid-sandbox-policy
│   ├── invalid-sandbox-backend
│   ├── sandbox-unavailable
│   ├── sandbox-denied
│   └── tool-process-error
├── agent-error
│   ├── invalid-agent-configuration
│   ├── agent-already-running
│   ├── agent-cancelled
│   ├── invalid-agent-hook
│   └── session-log-error
│       ├── invalid-session-event
│       ├── invalid-session-log
│       └── session-log-frozen
├── session-error
│   ├── invalid-session-id
│   ├── invalid-session
│   ├── invalid-session-data
│   ├── invalid-session-store
│   ├── session-store-missing
│   ├── unknown-session
│   ├── session-persistence-error
│   ├── invalid-session-mode
│   ├── session-not-writable
│   ├── session-handle-closed
│   ├── session-write-locked
│   ├── session-already-exists
│   ├── unsupported-session-version
│   ├── invalid-session-migration
│   ├── invalid-session-query
│   └── invalid-session-fixture
├── context-governance-error
│   ├── invalid-prompt-section
│   ├── duplicate-prompt-section
│   ├── unknown-prompt-section
│   ├── invalid-prompt-registry
│   ├── invalid-context-budget
│   ├── invalid-token-meter
│   ├── invalid-workspace-instructions
│   ├── invalid-compaction
│   ├── invalid-content-store
│   ├── invalid-artifact
│   └── artifact-not-found
├── orchestration-error
│   ├── skill-error
│   │   ├── invalid-skill
│   │   ├── duplicate-skill
│   │   ├── unknown-skill
│   │   ├── skill-registry-missing
│   │   ├── invalid-skill-descriptor
│   │   ├── skill-load-error
│   │   └── invalid-skill-selection
│   ├── workflow-error
│   │   ├── invalid-workflow
│   │   ├── invalid-workflow-step
│   │   ├── duplicate-workflow
│   │   ├── duplicate-workflow-step
│   │   ├── invalid-workflow-template
│   │   └── invalid-workflow-execution
│   └── subagent-error
│       ├── invalid-subagent
│       ├── invalid-subagent-execution
│       └── subagent-budget-exceeded
├── control-plane-error
│   ├── invalid-control-id
│   ├── duplicate-control-entry
│   ├── unknown-control-entry
│   ├── control-plane-missing
│   └── control-host-missing
└── control-protocol-error
    ├── invalid-control-request
    ├── invalid-control-message
    ├── unsupported-control-version
    ├── unauthorized-control-request
    ├── unknown-control-method
    ├── invalid-control-cursor
    ├── control-resync-required
    ├── unknown-approval-request
    ├── approval-already-decided
    ├── unknown-question-request
    ├── question-already-answered
    ├── control-wait-timeout
    ├── control-agent-busy
    └── control-transport-unavailable
```
M19 添加 `runtime-error` 和 `invalid-runtime-config` （和原因访问器）
运行时/配置文件配置失败。

M20 在 `ailh-builtins` 中添加 `builtin-tool-error`（原因访问器）
内置工具操作/验证失败，以及 `tool-question-error` /
`ailh-tools`中的`invalid-tool-question-hook`用于问题挂钩接线
和用户问题往返失败。工具权限/沙箱/批准拒绝
继续使用现有的 M4/M11 条件层次结构。

M18 将 `observability-error` 与 `invalid-otlp-config` 相加，
`otlp-export-error`（携带 HTTP 状态和导出记录数）
`ailh-observability`。控制错误代码参考文档
数据，而不是新的条件层次结构。

条件带有用于程序检查的读卡器访问器。重播轨迹
条件使用 `session-replayed-condition`，直接携带 `error` 子类
原始条件类型名称、报告消息和可选元数据 plist
（包括结构化提供程序失败类型/代码/请求 ID/状态/重试后
对于提供商错误）。

生产代码不使用 `ignore-errors`。清理操作使用
`ailh-kernel:with-cleanup-errors-ignored` 与 `:ignore-cleanup-error` restart；
最佳努力探测使用 `ailh-kernel:with-best-effort-value` 与
`:use-best-effort-value` restart；其他失败使用显式
`handler-case`/`handler-bind`。`call-with-runtime-timeout` 提供
`:continue-without-timeout` restart，使调用方可在无超时情况下重跑操作。
合规测试强制检查生产代码零 `ignore-errors`、动态特殊变量导出白名单、
测试/benchmark package 显式导入以及源码大小上限。

## 边界和非目标

- 依赖方向是单向的：`kernel ← config`，`kernel ← json`，
  `kernel ← ir ← tools`、`kernel ← json ← transport`、以及
  `kernel ← ir ← llm ← agent`；具体提供者依赖于`config`、`ir`、
  `json`、`transport` 和 `llm`，但不是 `tools`。
  协议、集成、内置和可观察性取决于共享
  传输层无需导入提供者内部结构。 `context`、`session`、
  `orchestration`、`control`、`cli`和`integrations`是单独的消费者
  高于代理运行时（控制取决于会话；CLI 取决于
  控制/会话/提供者；集成取决于工具/环境/传输-
  支持提供商兼容性）。内核不能依赖于 JSON、传输、
  工具、LLM、代理、会话、上下文、编排、控制、CLI 或
  集成模块。
- 工具定义不包含可执行代码；执行力存在于
  `tool-executor` 并且始终以显式方式遍历集中式管道
  权限声明、仅拒绝防护、批准、沙箱策略以及
  边界助手。进程内处理程序的安全性仍然是应用程序层：
  绕过边界助手的处理程序以主机 Lisp 权限运行；
  尽最大努力操作系统沙箱后端仅包装子进程，不可用
  后端失败关闭，并且没有权限分离或资源限制
  强制执行。
- 代理循环支持非流式完成步骤和可选的
  流步骤 (`streaming-p`) 通过
  辅助流累加器；流协议 v2 涵盖文本、推理、
  具有块/增量/使用/终端块的图像、文件和工具调用块。
  图像和文件块在块末尾作为完整块传递，而不是
  比增量字节片段。
- 提供者失败暴露结构化种类/代码/请求 ID/状态/重试后
  元数据和持久会话重播在重播时保留该元数据
  条件；具体的 M13 适配器将 HTTP/SSE/传输故障映射到这些
规范条件并编辑消息中已解决的秘密以及
  诊断。具体提供程序需要外部curl可执行文件并使用
  HTTP/1.1；没有原生 Lisp HTTP/TLS 堆栈或代理配置
  超出了curl的环境。
- 事件日志通过 M9 会话句柄/后端保持持久且不可变
  世代、日志附加、校验和、断尾恢复以及
  投影，但写入器锁定仅在进程内，并且没有
  跨进程协调、压缩或 SQLite/FTS 后端。
- 令牌计量是一种通过使用锚点校准的保守启发式方法，而不是
  模型分词器。压缩摘要默认为确定性提取
  摘要；可以提供自定义摘要器，但基于 LLM 的摘要是
  不是内置的。提示注册表和工作区指令加载器是
  呼叫者连接到代理对话的显式组件。
- 上下文工件内容存储是内容寻址且不可变的，但具有
  没有垃圾收集、压缩或加密；工件有效负载字节是
  与持久的`artifact-event`参考分开存储。
- 除可选的`:parallel-safe`工具外，每个代理循环都是单线程的
  SBCL 线程上的批处理； M35编排调度和工作流波可能
  还使用进程内平台线程进行并行回调。并行
  处理程序必须明确分类和自同步；他们的审计
  事件按工作人员缓冲并在加入后按调用顺序记录，并且
  会话日志不是通用的多写入器存储。合作社
  取消令牌不是线程安全锁并且不提供抢占
  保证超出处理程序/进程轮询。
- 内核生命周期操作是单线程的；没有并发保证。
- `:stopped` 之后内核无法重新启动。
- 插件清单是本地可信文件；加载插件系统执行
  通过 ASDF 编写 Lisp 代码。
- 版本字符串是数字点组成部分； semver 预发布/构建
  不支持元数据。
- 配置通过 M28 声明性架构注册表进行验证
  （域、默认值、类型、规范化器、秘密引用标记、有效
  转储）具有分层优先级：架构默认值、交付组合、父级
  `:extends` 链、当前配置文件、配置文件本地补丁和 CLI `--patch`
  覆盖。运行时能力`:bundles`/`:disabled-bundles`，安全配置文件
  原始秘密时支持 S 表达式加载和秘密引用
  值被拒绝/编辑。没有市场/模块 HMR，自动
  配置文件发现或持久设置服务；插件级配置是
  通过插件 initargs/factories 和模式域进行验证。
- M14范围/处置器是进程内、单线程生命周期；交易性的
  插件回滚恢复注册表/上下文/范围状态并重新启动旧的
  插件，但无法撤消任意外部副作用或保证恢复
  当旧插件重新启动失败时（`:rollback-failed`）。
- 存在用于 DeepSeek 消息和 OpenAI 兼容聊天的具体适配器
  仅完成（无 Anthropic 或 Gemini 适配器）；模型能力目录
  是模型网关中的咨询和重试/回退/路由策略。
  凭证通过环境、配置文件秘密引用或
  内存中的凭证提供程序，已解析的机密在内存中是暂时的
  并从错误/诊断中进行了编辑。核心内容块覆盖文本，
  推理、图像、文件、音频、视频、文档、结构化 JSON、拒绝、
  不受信任的文本、工具结果和工具调用。支持提供者适配器映射
  阻止并关闭不支持的失败：DeepSeek 拒绝音频/视频，
  而 OpenAI 兼容的地图输入音频与内联数据、文件/文档、
  拒绝/不受信任/JSON 文本回退，并拒绝没有数据的视频/音频。
  如果没有提供者，DeepSeek 推理块不会重播回 API
  签名，并且没有提供商流增量多模式增量。
- 工具处理程序超时通过平台超时适配器强制执行（原生 SBCL 适配器中使用
  `sb-ext:with-timeout`）；进程超时/取消和进程树清理使用主机进程适配器门面。
  流式处理是协作的：取消检查在
  块边界或通过显式 `llm-stream-cancel`；阻止提供商
  忽略取消不能被抢占。流重试重新启动整个
  模型步骤而不是中途恢复；退避没有抖动。
- LLM输出和模型建议的工具参数不可信；图式
  验证、权限声明、批准挂钩和边界助手是
  在工具执行之前强制执行，但基于路径的检查保留残余
  TOCTOU 窗口和资源限制未实现。
- 旧版 `session` 快照保留整个快照捕获以实现兼容性；
  现代运行时使用 M9/M22 事件支持的会话句柄和增量
  附加、生成/日志/校验和、预测、查询/搜索、
  分叉/导出/重放、夹具记录/重放以及版本化迁移。会议
  文件仍然依赖于元数据/参数的可读 Lisp 值，并且具有
  仅进程内写入者所有权：没有跨进程文件锁，
  压缩，或 SQLite/FTS 索引。
- 文件会话存储序列化支持的模型/工具/扩展事件和
  保留重播的条件类型名称/报告文本/提供者元数据
  比原始条件对象。重放重建会话/投影状态
  无需重新执行模型调用或工具处理程序；不确定的外部
  效果被记录/协调，而不是盲目重放（M33）。
- 技能保留本地属性列表`skill.sexp`描述符，具有内联或
  裸文件名指令文本； M15添加分层发现/目录/懒惰
  加载但不加载 Markdown 前端解析器、键入的技能参数模式，或者
  自动文件系统观察器（重新加载/失效是明确的）。
- 遗留的单工厂`workflow`路径保持顺序； M15 增加
  持久扩展活动、结构化产出、取消/批准
边界，并从下一个未完成的步骤继续。 M35 添加了不可变
  版本化 DAG 工作流程，具有分支/跳跃传播、有界并行波、
  重试/超时、计时器/信号/批准、补偿和版本/哈希
  检查。 Agent分组，统一协调策略（包括
  辩论/评论、黑板和动态协作）、结果聚合、
  冲突解决是在过程中实施的；一个脚本化的 PTC 引擎，
  持久/分布式黑板和策略运行、安全
  管理器/执行后端感知代理选择，以及自动分布式
  日程安排仍被推迟。批准挂钩是同步且结构化的
  输出解析器必须返回安全的可序列化数据才能持久保存。
- 托管子代理运行时使用带有协作取消功能的 SBCL 线程
  轮询等待；消息传递附加持久日志事件，但会话日志
  不是通用的多作者商店。经理处理/工作计划图
  位于内存中，重启后不会自动重新水化；外部的
  提供者适配器只是一个接口（没有 ACP/Codex/Claude/DSH 客户端）。
  同步 `run-subagent` 子上下文仍然只复制父提供者
  登记处；必须配置工具/诊断/权限/服务
  明确地。后台作业在调用者/主机tick中同步执行，并且
  作业输出环被限制在内存中，而不是每行完全持久。
- 控制协议事件历史记录是一个有界的内存环，并且传递是
  游标轮询；保留事件背后的客户端必须从快照重新同步。
  主机运行/批准/问题和订阅游标是进程本地的并且
  重启后不补水；持久会话保留在会话后端。
  本地身份验证是每个请求的不记名令牌，没有 TLS 或多用户
  授权，套接字传输仅环回，以及 ACP/Web Remote/SDK
  兼容性适配器被推迟到协议客户端工作。
- Emacs 快照/事件/批准缓冲区是纯只读文本，由
  命令，没有实时推送观察程序、结构化小部件或完成 UI。
  旧命令使用可选的默认控制平面；协议命令使用
  注入的传输或默认主机桥。 Elisp ERT 检查使用情况
  注入传输和字节编译；他们不开始现场 SLY/SLIME
  服务器集成测试。
- 无头 CLI 配置文件加载受信任的插件 ASDF 系统和提供商配置
  参考文献（没有原始秘密）； CLI 没有守护进程、配置迁移、
  或交互式审批 UI，可执行包装器启动 SBCL
  从存储库 ASDF 系统调用。
- MCP 集成涵盖 stdio 和 Streamable HTTP (JSON/SSE)、初始化
  协议协商、工具/资源/提示、资源订阅、
  启发、采样、根和 OAuth 持有者/客户端凭证/刷新
  授权。剩余限制：HTTP 服务器发起的回调是
  不支持/失败关闭； OAuth 缺少交互式授权代码/PKCE，
元数据发现和持久令牌存储​​；通知被捕获
  在阅读时或通过 ping-poll 而不是后台推送；抽样要求
  仅选择加入处理程序/提供程序和文本内容；启发需要一个
  用于接受和平面原始模式的问题挂钩/处理程序；标准输入输出
  子进程需要绝对现有的命令/目录并且显式
  环境。管理器过滤/延迟加载是显式的，急切的失败是
  仅在诊断中出现，MCP 工具依赖于由
  经理。
- LSP 集成仅限 stdio，涵盖导航、拉动诊断和
  文档同步/格式化/重命名/代码操作工具。他们不实施
  工作区文件创建/重命名/删除操作，推送诊断/完成，
  非 UTF-16 编码或非 stdio 传输；刀具路径必须存在
  所选服务器的规范工作区根目录内的文件，应用工具
  需要批准，并且语言服务器可执行文件经过可信配置
  命令。

- M18 控制会话投影/搜索和 CLI `sessions projection/search`
  需要一个已配置的持久会话后端（CLI 配置文件包括一个）；
  `diagnostics report` 需要一个安装内核/控制平面的配置文件。
  投影消息/跟踪有效负载是可选的，并且仅受会话限制
  内容；搜索是线性事件扫描，没有索引或跨会话
  端点。
- OTLP 导出支持 HTTP 上的 JSON 日志、跟踪和指标，但不支持
  protobuf/gRPC、异步队列/重试守护进程或跨会话批处理。
  会话日志日志请求在`--max-records`内同步/批处理；
  会话派生的跟踪/指标请求是每个信号一个同步 POST
  从事件列表派生（仅限转弯/步骤跨度，序列/时间戳函数
  时间）。 M31 添加了可选的通用遥测收集器范围/指标/日志
  通过`otlp-telemetry-exporter`导出，具有相同的同步共享
  HTTP 传输。端点必须是绝对`http(s)`（跟踪/度量路径
  除非明确，否则从日志中派生），标头是明确的，默认传输
  shells 到 `curl`，并且导出失败表现为键入错误，而无需
  重试。
- M25.5模型路由/回退是顺序且非嵌套的；特征门控用途
  咨询模型能力目录（缺少能力条目是不合格的）；
  回退仅适用于完整和流设置（中流错误
  传播）；尝试记录/诊断位于内存中。 M31集中了这个
  模型网关中的策略和功能元数据 (`ailh-llm`)，添加
  请求上下文、记账和通用代理/工具/MCP/LSP/执行跨度
  相关性传播到会话事件中。远程控制客户端有
  没有 TLS/多用户身份验证的单用户环回线路协议客户端；
  会话派生的 OTLP 跟踪/指标 ID 仍然是确定性的合成 ID，
  而通用跨度则在有界的进程内遥测缓冲区中捕获。
- 覆盖门是 SBCL/sb-cover 特定的，强制运行全套套件
加载（~20 秒），报告聚合 `src/` 行覆盖率，而不是每个文件/
  分支阈值，并且可能因选择加入跳过的测试和 SBCL 版本而异。
- 源档案的再现性取决于 Git 文件选择和 GNU
  `tar`（bsdtar 后备是尽力而为）；未跟踪的构建/覆盖输出是
  排除。独立可执行文件是特定于平台的，捆绑未经测试
  依赖项，并且没有签名/公证/安装程序。
- 基准测试使用确定性合成装置/提供者和断言摘要
  和结构不变量；时间是信息性的，没有记忆/分析
  线束、历史或 SLO 门。普通受理离线（本地
  HTTP/MCP 模拟，无外部 LLM 或市场数据网络调用）；现场提供者
  E2E 仍然是选择性加入。可选的实时模板需要显式
  `LISP_HARNESS_LIVE_E2E=1`，打印代币/成本警告并限制代币/回合，
  无门跳过，并依赖于用户提供的配置文件/MCP 凭据
  （永远不要在个人资料中透露原始秘密）。质量门通过`scripts/check.sh`运行；
  `.github/workflows/check.yml` 镜像它但安装 Quicklisp/FiveAM
  网络。
- M25.1 外部协议适配器是仅限 stdio 的本地信任层
  控制主机； ACP 仅支持文本提示和批准桥接（无 ACP
  MCP 服务器/配置，无图像/资源链接块，无问题映射，`cwd`
  不覆盖配置文件工作区），SDK 没有 HTTP/TLS 或外部身份验证，
  并且可选的 Web Remote API 未实现。
- M25.3高级执行是受保护的本地能力层：持久
  终端是文本/捕获会话（SBCL/POSIX PTY 或管道，在一个
  运行时，无终端模拟器/屏幕模型，有界轮询等待）；运行代码
  仅执行子进程中配置的外部语言可执行文件
  没有实时工具回调桥和临时工作区脚本；浏览器和
  计算机使用的适配器默认为禁用/故障关闭，并且需要可信
  编程适配器注入（没有捆绑的浏览器引擎或真实的操作系统输入
  司机；适配器内部结构位于沙箱之外）；工作树需要 git，
  位于安全的工作空间相对目录下，仅跟踪当前运行时
  条目，不要在进入/退出时更新 hooks/config/workspace 指令，并且
  创建/删除需要高风险批准。沙盒 macOS 安全带命令
  明确允许 `/dev/null` 写入以实现 git 兼容性。
- M25.2 附件是有界的本地 base64/文件有效负载：默认存储限制
  （8 个文件，2 MiB/图像，1 MiB/文件，总共 4 MiB）是可配置的，图像是
  仅嗅探为 PNG/JPEG/GIF/WebP，有效负载字节嵌入为 base64
  `:data` 在内容块/会话快照中（4/3 通货膨胀加上存储
  重复），并且除了`attachment-store-clear`之外没有驱逐。
  `read_image` 验证/存储并返回元数据/定位器而不是
  模型-可见图像块或 OCR； CLI `--image`/`--file` 适用于 `run` 或
  下一个`chat`提示（`--attach`保持UTF-8文本）； ACP 提示仍然存在
纯文本；没有数据的 OpenAI 兼容文件块成为文本占位符；
  control `:agent/prompt :content-blocks` 内联数据受控件限制
  线绳捆扎。
- M24 配置文件/插件表面是附加的：插件管理是本地的
  基于副本/清单（没有包管理器/市场/签名检查或
  观看重新加载），ASDF/工厂检查取决于当前图像，重新加载
  无法撤消任意插件副作用，只能进行`:context`/`:web`深度合并，
  MCP/LSP 重新加载会重新启动管理器，而无需提示部分停用，并且 CI
  工作流程取决于网络 Quicklisp 设置。
- M23编排产品表面是可附加的：编排工具是
  默认注册并可通过 `:enabled-tools`/`:disabled-tools` 进行过滤；
  M23 单工厂工作流程运行器是顺序的，其 `workflow.sexp`
  描述符无法编码自定义 Lisp 输出解析器（M35 添加版本化 DAG
  具有分支/并行波/批准/计时器/信号且持久的工作流程
  简历）；作业调度在内存中/调用者勾选；目标和计划模式是
  咨询；默认情况下，子代理会话是有内存支持的；描述符
  工作流程运行需要显式提供程序/模型（工具/CLI 继承自
  活性剂/概况）；编排工具完成发出有界的
  `:orchestration.updated` 快照而不是增量增量。
- M22 无头 NDJSON 仅涵盖运行事件和错误（无交互式
  反向通道）； `--attach`/`@path` 附件是 UTF-8 文本，限制为 4
  文件/每个 64 KiB/总共 128 KiB，包含工作区根目录（多模式
  `--image`/`--file`区块到达M25.2；没有 Markdown 嵌入）； `--compact`
  适用于第一次提示之前的`run`/`chat`，不适用于`context`。当实时代理持有会话元数据时，会话元数据更新无法运行
  会话写句柄。推理工作仅由
  OpenAI 兼容适配器。
- M19/M20/M21默认运行时程序集共享一个工具注册表/执行器，
  运行时跨代理的批准挂钩和问题挂钩。 CLI `run`/`chat`
  在 TTY 上以交互方式流式传输事件和提示；非交互式运行失败
  安全地（自动拒绝批准、自动回答问题）而不是挂起。的
  TUI 外观在 ANSI 备用屏幕 shell 内逐行读取输入
  （历史记录和斜杠完成助手存在；原始模式键编辑不存在
  已实现），Ctrl-C 处理是 SBCL 特定的协作取消。
  MCP/LSP 服务器在每次 CLI 调用时启动，并隔离到诊断中
  失败；运行时安装的`:enabled-tools`/`:disabled-tools`过滤工具
  创建/代理创建，而延迟 MCP 加载应使用每服务器允许/
  拒绝过滤器。有效的配置转储编辑环境/HTTP 标头值，
  但配置文件仍然可以包含文字非秘密环境/标头值
  并且插件加载仍然是受信任的 ASDF 代码。
- M20 内置工具是面向工作区的：符号链接被 `glob`/ 跳过
  `grep`；正则表达式匹配器支持一小部分； shell 是一次性的
`/bin/sh -c` 没有 PTY/作业控制，并且不限制生成的命令
  沙箱政策之外的外壳内部； web 卷曲后备边界
  下载并仅支持 Tavily 搜索（env 凭证）或注入
  功能；直接运行时没有问题钩子失败关闭
  `ask_user_question`。 M21 现场活动是附加协议 v1 活动
  有界内存环；落后的客户端仍然必须从
  快照，终端渲染是与行/SSE 无关的文本，没有丰富的内容
  降价或图像渲染。
- 当前早期版本范围有意排除跨会话内存，
  长期项目管理和个人知识库；记忆与知识
  计划用于 RFC-0007 / M36。 RFC-0001–RFC-0006 核心差距和延期
  高级功能（提供商/内容块覆盖、分布式协调
  和共享账本、签名/远程功能、容器/远程执行
  后端和关系持久性）编目于
  [RFC-0001–RFC-0006 核心状态](rfc-0001-0006-core-status.md)。
