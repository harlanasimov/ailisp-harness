# 重构路线图（R0–R6）

[English](refactoring-roadmap.md) | 中文

本文档将 RFC 系列文档提炼出的架构结论转化为现有代码库的重构执行计划。
本文档只覆盖 R0–R6 重构工作流；产品功能里程碑（包括 M36–M40）仍保留在
[路线图](roadmap.zh.md) 中，并且必须复用这里建立的模块与协议边界，而不是继续
扩展当前的单体 package。

相关文档：

- [RFC 索引](rfcs/README.md) 与 [RFC 术语表](rfcs/glossary.md)
- [架构](architecture.zh.md) 与 [架构决策](architecture-decisions.zh.md)
- [开发指南](developer-guide.zh.md) 与 [RFC-0001–RFC-0006 核心状态](rfc-0001-0006-core-status.zh.md)

## 1. 目的与范围

RFC 系列共同指向一个采用显式端口与适配器的模块化单体：定义、控制面、执行面、
持久化、安全/治理、可观测性/评估、交互体验/工作台适配器之间必须通过稳定协议
隔离。当前代码已经实现 RFC-0001–RFC-0006 核心，但仍有多类职责共享 package 和
ASDF system：

- `src/control` 混合了第一方 builtins、runtime 组合、management、应用服务、
  控制面 host 访问、协议和可观测性。
- `src/orchestration` 混合了多 Agent 协调、task、planning、版本化 workflow、
  skills、subagent 和产品集成胶水。
- `src/session` 混合了 session 领域模型、序列化、持久化、恢复和附件。
- `persistence`、`context`、`security`、`execution` 适配器与具体运行时或业务类
  耦合，阻碍独立演进及后续 RFC 模块接入。

本路线图默认**保持现有行为**。除新增明确架构决策和迁移方案外，每项任务都必须
保持以下兼容性表面：

- CLI 参数与用户工作流；
- profile 格式和分层配置优先级；
- control、ACP、SDK JSON-RPC schema；
- session 文件、事件 schema 及 replay/fork/export 语义；
- MCP/LSP 与插件契约。

本路线图不实现新的用户可见产品功能。依赖某个里程碑的功能开发，必须在该里程碑
退出条件通过后才能开始。

## 2. 目标架构概览

| 层级 | 职责 | 主要目标模块 |
| --- | --- | --- |
| L0 平台与内核 | OS/SBCL 适配、context/DI、生命周期、scopes/effects、插件内核、错误与 restart 策略 | `kernel`, `kernel/platform` |
| L1 共享契约 | provider-neutral IR、JSON、transport、事件注册表、配置 schema、telemetry context、跨领域协议契约 | `foundation` |
| L2 能力域 | 模型网关、安全、执行、工具、内置工具、持久化、会话、内容、Agent 运行时、Agent 生命周期、编排、工作流、技能、集成、可观测性，以及未来 memory/governance/DSL | `llm`, `security`, `execution`, `tools`, `builtins`, `persistence`, `session`, `content`, `agent`, `agent-lifecycle`, `orchestration`, `workflow`, `skills`, `integrations`, `observability` |
| L3 应用与控制面 | 组合根、管理、应用服务、控制面 host/plane、协议适配器 | `runtime`, `management`, `services`, `control`, `protocols` |
| L4 交互体验与运维 | CLI、Emacs、未来工作台/开发工具、测试与仿真、部署运维 | `cli`, `emacs`, `devtools`, `testing`, `scripts` |

目标依赖方向：

```text
kernel
  -> foundation
      -> capability domains
          -> runtime
              -> management
              -> services
                  -> control
                  -> protocols
                      -> cli
                          -> product

Rules:
- Capability domains must not import control, runtime, services, protocols, cli, or product.
- Core layers must not depend on concrete providers, storage backends, execution backends, exporters, or UI.
- UI, Emacs, CLI, and future workbench code may use only application services or public protocol clients.
- Runtime is the composition root; it may depend on capability modules, but no capability module may depend on runtime.
```

ASDF 粒度规则：

- 先保留现有粗粒度 system，通过 package、目录、协议和架构测试建立严格模块边界。
- 只有在存在独立依赖方向、可选加载需求、分发边界或可替换实现边界时，才将代码
  提升为新的 ASDF system。
- 不要把 RFC-0002–0018 各自提出的大量微 system 直接复制到一个产品中，形成几十个
  零碎的 ASDF 文件。
- 所有 system 和 package 继续遵循 lowercase kebab-case 命名规则，并共享统一产品
  版本。

## 3. 如何执行本路线图

### 任务元数据

- **优先级 P0**：前置条件或结构性边界。必须在依赖的功能开发或依赖的重构任务开始
  前完成。
- **优先级 P1**：P0 之后的核心收口工作。当任务触及互不相关的模块，并且不会在协议
  或 ASDF 文件上冲突时，可以并行实施。
- **优先级 P2**：卫生清理和后续优化。可在依赖满足后安排，不阻塞产品功能。
- **规模 S**：约一个专注工作日以内；局部文档或测试工作。
- **规模 M**：约二到四天；一个模块边界或协议。
- **规模 L**：约五到八天；跨模块迁移。如果无法在单个变更中完成并审查，应将 L
  任务拆成更小的任务。
- **状态**：`Planned`（计划中）、`In progress`（进行中）、`Blocked`（阻塞）、
  `Done`（完成）。只有满足验收标准和下方完成定义后，任务才能标记为 `Done`。

### 每项任务的完成定义

1. 变更聚焦于指定边界，不重写无关模块。
2. 有无该变更时会失败的相关 FiveAM 测试；默认情况下测试离线、确定性运行。
3. 编译不产生任何新警告。
4. 架构依赖测试通过，不引入新的循环或禁止依赖边。
5. 受影响的英文和中文文档在同一次变更中同步更新。
6. 保持第 1 节列出的兼容性表面；如有有意破坏，必须包含 ADR 和迁移路径。
7. 已审查 `git diff`；临时文件和生成产物已清理。

### 里程碑门禁与冻结规则

每个里程碑设置明确的退出条件。依赖任务未 `Done` 时不得开始当前任务；在负责边界
迁移的里程碑门禁通过前，不得在该边界上实现产品功能。

在 R0–R6 期间，除迁移任务外，新的领域逻辑不得继续加入当前单体 package
（`src/control`、`src/orchestration`、`src/session`）。新代码应先进入目标模块或
协议模块。基线指标和冻结基线记录在
[架构基线指标](architecture-baseline.zh.md)，可通过
`./scripts/architecture-metrics.sh` 复现。

### 推荐顺序与并行轨道

```text
R0 (architecture guardrails and contract inventory)
  -> R1 (shared event, definition, and runtime contracts)
      |- R2 (persistence and content) -----------------------+
      |- R3 (security, execution, tools, builtins) ---------+-> R4 (orchestration, workflow, skills)
      |- R5-01 (observability extraction) -------------------+        |
      |                                                               |
      +---------------------------------------------------------------+-> R5 (runtime, services, control, protocols, config)
                                                                                  -> R6 (hygiene and future RFC integration)
```

- **关键路径：** R0 → R1 → R2/R3 → R4 → R5 → R6。
- **可并行：** R1 完成后，R2 和 R3 基本独立。若 observability 模块所有权已经确定，
  R5-01 可在 R1-01 和 R0-03 完成后启动。
- **必须保持顺序：** R2-02 与 R3-03 必须先于 R4-03；R3-04 与 R4-05 必须先于
  R5-02；R5-04/R5-05/R5-06 必须先于 R5-07 和 R6-03。
- 如果并行任务会修改同一个协议或 ASDF 文件，先落地拥有协议所有权的任务，再由
  依赖任务 rebase。

## 4. 里程碑 R0 — 架构守卫与契约盘点（P0）

目标：在移动代码之前建立可执行的模块边界、经过评审的契约盘点和基线指标。本
里程碑让架构回归问题立即暴露。

| ID | 任务 | 优先级 | 规模 | 依赖 | 验收标准 | 状态 |
| --- | --- | --- | --- | --- | --- | --- |
| R0-01 | 发布目标模块所有权与依赖矩阵。新增 ADR 记录目标层级、允许的导入方向、ASDF 提取规则和现有目录的所有权。 | P0 | S | — | `docs/architecture.md`/`.zh.md` 与 ADR 包含所有权矩阵；评审通过目标边界；无运行时行为变更。 | Done |
| R0-02 | 增加 package 依赖图提取与循环守卫。从现有 `defpackage` 关系推导 package 边，增加架构测试，在任何 package 级循环依赖时失败。 | P0 | M | R0-01 | 检查离线运行；报告 package 边和循环；注入循环的测试证明会失败；记录当前基线。 | Done |
| R0-03 | 增加禁止依赖规则。能力域不得导入 `control`、`runtime`、`services`、`protocols`、`cli` 或 `product`；核心层不得导入具体适配器；UI 不得触达内部状态。临时例外必须显式列出并指定移除里程碑。 | P0 | M | R0-02 | 架构测试对每条禁止边失败；允许列表条目包含负责人和移除里程碑；不存在未列出的违规。 | Done |
| R0-04 | 盘点跨领域契约与重复实现。记录当前事件、定义、请求/结果、安全/审批决策、配置 schema 和持久化 codec 的所有者、生产者、消费者和目标协议。 | P0 | M | R0-01 | 盘点表从架构文档链接；每条重复的配置/策略/事件路径都有目标所有者和迁移任务 ID。 | Done |
| R0-05 | 记录基线指标并加入重构冻结规则。记录每 package 导出数量、大文件热点和禁止依赖基线；记录 R0–R6 期间新领域逻辑不进入旧单体的规则。 | P1 | S | R0-02 | 存在可复现的指标报告；基线已保存；冻结规则写入开发指南和路线图。 | Done |

R0 退出条件：

- 架构测试纳入标准质量门禁，并在新 package 循环或禁止依赖边出现时失败。
- R0-04 盘点通过评审，为 R1–R3 提供契约输入。
- 基线指标和冻结规则已文档化。

## 5. 里程碑 R1 — 共享协议、事件与定义（P0）

目标：将跨领域契约移动到显式协议模块，使事件序列化、定义注册和 Agent context
不再依赖具体实现。

| ID | 任务 | 优先级 | 规模 | 依赖 | 验收标准 | 状态 |
| --- | --- | --- | --- | --- | --- | --- |
| R1-01 | 在 foundation 协议层定义共享事件 envelope、descriptor、版本/upcaster 和注册表 API。 | P0 | M | R0-04 | 事件元数据/版本/升级 API 不导入 agent 或 session 类；注册、重复/版本冲突条件有测试。 | Planned |
| R1-02 | 将 session/agent/workflow 事件序列化迁移到已注册的 descriptor 和 codec。移除序列化器和持久化路径对 agent 事件类的直接导入。 | P0 | M | R1-01, R0-03 | 事件 codec 通过协议注册；序列化测试覆盖旧版和当前事件版本；保持现有 session 事件 JSON 兼容性。 | Planned |
| R1-03 | 定义 Agent 运行时协议：run 状态及转换、context hook、事件查询、工具分发和生命周期观测。Agent loop 实现该协议。 | P0 | M | R0-04 | 协议 package/模块不依赖具体 provider、session 或 control；fake runtime 一致性测试通过；调用方依赖协议。 | Planned |
| R1-04 | 定义共享定义 descriptor 和注册表契约（标识、版本、schema、来源、所有者、状态、生命周期），并将 agent、tool、workflow、policy、skill 定义适配到该契约。 | P0 | M | R0-04 | 存在通用定义契约和校验测试；重复注册表语义被识别并映射或标记移除；版本化行为已文档化。 | Planned |
| R1-05 | 将 `context` 与 Agent 实现解耦。纯 prompt/token 预算/压缩/artifact 逻辑只依赖协议；Agent 专用治理/事件集成保留在 Agent 桥接层。 | P0 | M | R1-03 | `ailh-context` 不再导入 `ailh-agent` 具体实现类；context 行为测试通过；架构测试保护该边界。 | Planned |
| R1-06 | 为事件 codec、定义注册表和运行时协议增加协议一致性 fixture 与测试。更新新模块检查清单中的契约注册点。 | P0 | M | R1-01, R1-02, R1-03, R1-04, R1-05 | 一致性套件离线通过；示例模块端到端使用契约；零编译警告。 | Planned |

R1 退出条件：

- 跨领域事件使用共享 envelope/注册表契约。
- Agent 运行时和定义契约明确，并且无需具体 provider 或持久化实现即可测试。
- Context 不再依赖 Agent 实现内部。

## 6. 里程碑 R2 — 持久化与内容/附件（P0/P1）

目标：使持久化成为协议无关的基础设施模块，并从存储/恢复代码中移除业务领域导入。
在当前产品范围内，Session 仍是唯一业务持久化核心。

| ID | 任务 | 优先级 | 规模 | 依赖 | 验收标准 | 状态 |
| --- | --- | --- | --- | --- | --- | --- |
| R2-01 | 将持久化抽到 `src/persistence/`（仅当依赖和加载检查证明必要时才新建 system）：protocol、repositories、event store、outbox/inbox、checkpoints、definitions、recovery、leases 和 adapters。 | P0 | L | R1-01, R1-04 | 新模块拥有这些文件；依赖限于 kernel/foundation/协议层；ASDF 和测试无警告编译。 | Planned |
| R2-02 | 通过 snapshot/codec 注册反转持久化对领域的依赖。Session、agent、orchestration 注册自己的 codec 和 snapshot；持久化不导入任何 agent 或 session 实现。 | P0 | L | R1-02, R2-01 | 持久化 package 不导入 `ailh-agent` 或 `ailh-session`；恢复/replay/fork 测试通过；架构测试禁止反向边。 | Planned |
| R2-03 | 合并 store/backend 抽象。统一 session 文件/内存存储行为与持久化适配器契约，保持文件格式兼容，并在格式变化时记录迁移。 | P1 | M | R2-01, R2-02 | memory/file 测试使用单一适配器契约；重复存储层已移除；格式兼容或迁移测试已文档化。 | Planned |
| R2-04 | 将 content/artifacts/attachments 抽为共享模块，定义 artifact 标识、定位符、媒体类型和摘要契约。迁移 session 附件及消费者。 | P1 | M | R0-03, R1-04 | 内容/artifact 契约独立于 session 内部；测试覆盖存储、解析、缺失/损坏 artifact 条件和清理。 | Planned |
| R2-05 | 为 memory/file 后端增加持久化一致性与恢复测试：checkpoints、outbox/inbox、幂等、leases、对账，以及 session replay/export/fork。 | P0 | M | R2-01, R2-02, R2-03 | 后端契约套件可复用于未来 PostgreSQL 适配器；测试确定性运行并清理临时目录。 | Planned |

R2 退出条件：

- 持久化可独立于 agent/session 加载并测试。
- Session replay/recovery 语义和文件格式保持兼容。
- Artifact/content 契约不再位于 session 内部。

## 7. 里程碑 R3 — 安全、执行、工具与内置工具（P0/P1）

目标：将安全决策与执行后端、工具定义分离，并将第一方 builtins 移出控制面。

| ID | 任务 | 优先级 | 规模 | 依赖 | 验收标准 | 状态 |
| --- | --- | --- | --- | --- | --- | --- |
| R3-01 | 从 execution 安全代码抽出 `src/security/`：principal、capability、policy、decision、audit。Execution、tools、agent、workflow 依赖安全协议。 | P0 | M | R0-03, R1-04 | 安全模块不包含执行后端实现；反向导入已消除；测试覆盖 capability/decision/audit 行为。 | Planned |
| R3-02 | 统一决策与审批管线。为授权、审批、治理 hook 和执行约束定义单一入口；工具管线、执行服务、workflow 审批和控制面审批全部通过该入口。 | P0 | L | R3-01 | fail-closed、审批、超时、拒绝和审计关联测试通过；重复策略检查被移除或委托；不存在绕过路径。 | Planned |
| R3-03 | 将执行适配器从 tools 移到 `src/execution/adapters/`：terminal、browser、worktree、run-code 适配器及配置。Tools 只依赖执行协议。 | P0 | M | R1-04, R3-01 | `ailh-tools` 不导入执行适配器实现；适配器/配置测试随代码迁移；执行一致性测试通过。 | Planned |
| R3-04 | 将第一方 builtins 从 `src/control/builtins/` 抽到 `src/builtins/`。通过 tool/runtime 注册表注册，不依赖 control。 | P1 | M | R3-02, R3-03 | Builtins 系统/模块不导入 control；工具通过公开注册表注册；CLI/验收测试保持通过。 | Planned |
| R3-05 | 增加安全与执行一致性测试：不可绕过、超时/取消、sandbox/quota 策略、审计关联和平台适配边界。 | P0 | M | R3-01, R3-02, R3-03, R3-04 | 测试覆盖允许/拒绝/不确定策略和外部适配器错误；平台特定代码保持在 platform/transport 适配器之后。 | Planned |
| R3-06 | 记录未来身份/授权/信任（RFC-0017）和治理/监督（RFC-0018）的扩展边界，保持授权与治理分离且不进入执行适配器。 | P1 | S | R3-02 | 架构文档和协议注释标明扩展点；R3 不夹带未来功能实现。 | Planned |

R3 退出条件：

- 安全、执行、工具和 builtins 具有显式单向边界。
- 工具执行无法绕过集中决策/审批管线。
- 执行适配器归 execution 所有，而不是 tools。

## 8. 里程碑 R4 — 编排、工作流与技能（P1）

目标：将编排拆为独立的协调、持久化 workflow 和 skill 能力，并将产品专用集成胶水
移出核心。

| ID | 任务 | 优先级 | 规模 | 依赖 | 验收标准 | 状态 |
| --- | --- | --- | --- | --- | --- | --- |
| R4-01 | 审计 orchestration 导出并制定拆分计划。将当前导出映射到 protocol、task/registry、coordination、workflow、skills、subagent 和 product-adapter 分组；批准最小公开 facade 和导出预算。 | P0 | M | R0-05, R1-04 | 映射通过评审；目标 facade 导出列表已文档化；存在架构/导出预算检查。 | Planned |
| R4-02 | 将 `product-*` 集成文件移出 orchestration，放入 control/services 或产品适配器。核心 orchestration 不得引用 runtime/control 产品胶水。 | P1 | M | R4-01 | 核心 orchestration 不再包含 `product-*` 文件；control 对 orchestration 的依赖保持单向；测试通过。 | Planned |
| R4-03 | 将 workflow 抽到 `src/workflow/`：定义、planning/compiler、DAG 执行、持久化状态/checkpoint/恢复、定时器/信号、重试/补偿和审批。 | P1 | L | R2-02, R3-03, R4-01 | Workflow 只依赖能力协议；持久化执行、顺序性和恢复测试通过；不导入 orchestration 内部。 | Planned |
| R4-04 | 将 skills 抽到 `src/skills/`：skill 定义、目录、选择、延迟加载和能力绑定。Workflow 与 orchestration 通过协议使用 skills。 | P1 | M | R1-04, R4-01 | Skill 测试覆盖发现、选择、缺失 skill 和版本/冲突条件；不依赖 control。 | Planned |
| R4-05 | 精简 orchestration 核心为 registry、tasks/DAG、groups、messaging、coordinator、supervisor、handoff、strategies、aggregation 和 blackboard。按职责拆分大文件并执行导出预算。 | P1 | L | R4-02, R4-03, R4-04 | Orchestration 不再导入 workflow/skills/product 代码；package 导出缩减到批准的 facade；架构测试通过。 | Planned |
| R4-06 | 增加 orchestration/workflow/skills 一致性测试，覆盖确定性调度、DAG 校验、持久化恢复、审批和 skill 选择。 | P1 | M | R4-05 | 测试离线、确定性运行；跨模块依赖守卫通过；英中文档同步更新。 | Planned |

R4 退出条件：

- Orchestration、workflow 和 skills 可以独立加载和测试。
- 产品集成胶水位于应用/控制层。
- 这些模块之间不存在循环或反向依赖。

## 9. 里程碑 R5 — Runtime、服务、控制面、可观测性与配置（P1）

目标：将 `ailh-control` 内部的多个职责拆为清晰的应用与可观测性模块，使 runtime
成为组合根，并统一配置处理。

| ID | 任务 | 优先级 | 规模 | 依赖 | 验收标准 | 状态 |
| --- | --- | --- | --- | --- | --- | --- |
| R5-01 | 将可观测性抽到 `src/observability/`：span/event 桥接、exporters/OTLP、provenance/cost hook 和未来 evaluation/quality 扩展点。通用 telemetry context 仍留在 foundation。 | P1 | M | R0-03, R1-01 | 领域模块不导入 exporter 实现；observability 可独立测试；telemetry 关联测试通过。 | Planned |
| R5-02 | 将 runtime 组合根抽到 `src/runtime/`：profile/config 归一化、系统组装、能力注册和运行报告。 | P1 | L | R3-04, R4-05, R5-01 | 能力模块不导入 runtime；组合测试通过；旧调用方使用新入口且行为不变。 | Planned |
| R5-03 | 将 management 拆到 `src/management/`：profiles、bundles、plugin store/management 和 health。 | P1 | M | R5-02 | Management 只依赖 runtime/service 协议；不导入 control host 或能力内部；测试覆盖 profile 与 health 错误。 | Planned |
| R5-04 | 拆分 services、control 和 protocols：`src/services/` 为应用 facade；`src/control/` 为控制面 host/plane/client/transport/inspect/human-command；`src/protocols/` 为 ACP/SDK JSON-RPC/control wire 适配器。 | P1 | L | R5-02 | Package 依赖单向；控制面传输适配器使用公开服务；架构测试拒绝协议客户端导入内部实现。 | Planned |
| R5-05 | 统一配置 schema 元数据和有效配置解析。领域模块声明 schema/默认值/校验；foundation/runtime 处理分层、归一化和有效值。 | P1 | L | R5-02 | 重复的 normalize 辅助已移除或委托；profiles/层优先级测试通过；错误指出层、键和来源。 | Planned |
| R5-06 | 将 CLI 和 Emacs 集成适配到公开应用服务/协议客户端。为未来工作台保持 human command 与 query 操作分离。 | P1 | M | R5-04 | CLI/Emacs 不导入能力内部或可变运行状态；command/query 边界已文档化并测试。 | Planned |
| R5-07 | 增加应用/控制面/可观测性契约测试：profile 优先级、控制生命周期、query/command 分离和 span/event 关联。 | P1 | M | R5-03, R5-04, R5-05, R5-06 | 契约测试离线通过；文档和架构链接更新；无新警告。 | Planned |

R5 退出条件：

- Runtime 是组合根，且不被能力模块导入。
- Observability、management、services、control、protocols 和 CLI 具有清晰单向依赖。
- 配置只有一条校验/归一化路径。

## 10. 里程碑 R6 — 卫生清理与未来 RFC 接入（P1/P2）

目标：拆分剩余超大文件，固化模块模板，将未来 RFC 映射到稳定边界，并在没有临时
例外的情况下结束重构系列。

| ID | 任务 | 优先级 | 规模 | 依赖 | 验收标准 | 状态 |
| --- | --- | --- | --- | --- | --- | --- |
| R6-01 | 在 R2 抽取后，按职责拆分持久化 recovery 和 MCP client 文件（状态、协议、传输、处理器）。 | P2 | M | R2-05 | 公开行为和测试不变；文件低于项目文件大小阈值；职责已文档化。 | Planned |
| R6-02 | 在 R3/R4 抽取后，按职责拆分 execution remote 与 orchestration task/coordination 文件。 | P2 | M | R3-05, R4-05 | 行为和测试保持不变；模块所有权和依赖方向保持正确。 | Planned |
| R6-03 | 在 R5 配置/服务抽取后，按职责拆分 foundation config schema 和 application service 文件。 | P2 | M | R5-04, R5-05 | 公开 package 保持稳定；测试通过；facade 文件不残留实现逻辑。 | Planned |
| R6-04 | 增加新模块模板和合规测试。在两份开发指南中记录 protocol/model/conditions/validation/runtime/adapters/tests/docs 结构；在架构测试中执行层级、package 和文档规则。 | P1 | M | R5 退出条件 | 模板包含最小示例模块或 fixture；新模块缺少边界或必要文档时合规测试失败。 | Planned |
| R6-05 | 将未来 RFC 模块（M36–M40）映射到稳定目标模块：memory、DSL、evaluation/workbench/testing、identity/governance 和 image/deployment/HA。 | P1 | M | R5 退出条件 | 表格为每个 RFC 领域指定所有者模块/协议/依赖；`docs/roadmap.md` 的 M36–M40 和架构文档引用这些边界；不添加功能代码。 | Planned |
| R6-06 | 最终验证与系列收尾。移除临时依赖允许列表，运行完整质量门禁，记录最终指标和残留豁免（预期为零）。 | P0 | S | R6-01, R6-02, R6-03, R6-04, R6-05 | `./scripts/check.sh` 零警告通过；架构测试在没有临时例外的情况下通过；指标和已知限制已记录。 | Planned |

R6 退出条件：

- 不再存在临时架构允许列表条目。
- 完整仓库质量门禁通过。
- 未来 RFC 工作具有明确模块所有权和依赖规则。
- 本路线图以及架构/开发文档反映最终实现状态。

## 11. 最终完成标准

只有同时满足以下条件，R0–R6 重构系列才算完成：

1. 每项任务均为 `Done`，且验收标准已验证。
2. 架构测试执行 package 循环、层级方向和禁止实现导入检查，且没有临时例外。
3. 能力模块依赖契约，而不是 control/runtime/UI 或具体适配器。
4. 持久化、安全、执行适配器、builtins、workflow、skills、可观测性、runtime、
   services 和 control 具有清晰所有权和单向依赖。
5. 事件、定义和配置契约拥有唯一权威的注册/校验路径。
6. 完整质量门禁零编译警告通过；测试结果和已知限制如实报告。
7. 未来 M36–M40 工作可以在分配的模块/协议边界内实现，无需继续向旧单体添加
   跨领域修改。
