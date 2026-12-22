# 跨领域契约与重复实现盘点（R0-04）

[English](contract-inventory.md) | 中文

本文档是 [重构路线图（R0–R6）](refactoring-roadmap.zh.md) 的 R0-04 契约盘点。
它记录当前跨领域契约的当前/目标所有者、生产者、消费者、目标协议，以及后续
里程碑需要移除的重复路径。这是盘点文档，不改变运行时行为：R0-04 不改变任何
行为或兼容性表面。

范围：R0-04 工作树中 `src/` 下的生产源码。不包含仅测试定义、隔离示例插件和
生成产物。所有者与依赖方向遵循 [ADR-0101](architecture-decisions.zh.md)
及 [目标所有权矩阵](architecture.zh.md)。
Package 图裸线和临时依赖例外见 [package 依赖图](package-dependencies.zh.md)。

**下文的所有权术语：**

- **当前所有者/来源**：契约当前所在位置。
- **生产者**：构造或发出该契约的模块。
- **消费者**：解码、投影、校验或使用该契约的模块。
- **目标所有者/协议**：来自 ADR-0101 的目标模块与协议边界；不意味着立即重命名。
- **迁移任务**：负责移动或移除该路径的路线图任务 ID。R0-04 不执行这些迁移。

## 1. 事件契约

| 契约族 | 当前所有者/来源 | 生产者 | 消费者 | 目标协议/所有者 | 迁移任务 |
| --- | --- | --- | --- | --- | --- |
| **Session 事件 envelope 与内置事件 descriptor** | 事件类位于 `src/agent/event.lisp` 与 `event-governance.lisp`；所属领域 payload codec、23 个内置 descriptor 与兼容形式位于 `src/agent/codec/`（`ailh-agent-codec`）；公开 session 错误包装位于 `src/session/event-serialization.lisp`；descriptor/handler 位于 `src/foundation/event-registry/` | Agent loop（`src/agent/loop-steps.lisp`、`log.lisp`、`trace.lisp`）、工具管线、context 治理、session 迁移 | Session 日志/投影/replay/export/fixture（`src/session/`）、控制事件 handler（`src/control/event-handlers.lisp`）、遥测（`src/control/observability/telemetry.lisp`）、CLI JSON/NDJSON（`src/cli/json.lisp`）、编排投影（`src/orchestration/`） | Foundation 的 `event-descriptor`/版本/upcaster/codec 契约，加 `ailh-agent-codec` 注册的所属领域 session 事件 codec；session 保留公开错误边界；注册表属于 `foundation`（`ailh-event-registry`） | R1-01、R1-02（codec 已迁移） |
| **持久领域扩展事件** | 通用 `extension-event` 位于 `src/agent/event-governance.lisp`（`:kind`、`:data`、`:source`）；kind 包含编排的 `:task`、`:job`、`:subagent`、`:supervisor`、`:workflow`、`:workflow-version`、`:blackboard`、`:handoff`、`:agent-group`、`:todo-write`、`:plan-mode`、`:goal`、`:coordination-run`，持久化的 `:persistence-event`，控制面的 `:human-command` | 编排（`src/orchestration/*`）、持久化事件存储（`src/session/persistence/event-store.lisp`）、控制 host 编排服务（`src/control/host-services/orchestration.lisp`） | 编排投影/恢复（`task.lisp`、`projection.lisp`、`blackboard.lisp`、`group.lisp`、`supervisor.lisp`、`handoff.lisp`、`planning.lisp`、`workflow-*.lisp`）、持久化恢复（`src/session/persistence/recovery.lisp`）、session export/replay、control/CLI 事件消费者 | 由所属领域向 `foundation/event-registry` 注册的版本化领域 descriptor；拆分所有者 `orchestration`、`workflow`、`skills`、`persistence`、`control`；新的领域契约不再使用通用 `:extension` 透传 | R1-01、R1-02、R2-02、R4-03、R4-05、R5-04 |
| **内核生命周期与类型化事件** | 内核事件 API 位于 `src/kernel/events.lisp`、`typed-events.lisp`、`kernel-events.lisp` | 内核生命周期操作与插件（`src/kernel/`） | 内核 observer、诊断、introspection、插件/control 诊断 | 内核拥有的生命周期/类型化事件与 observer 协议；与 `foundation` 中的版本化领域事件注册表分离（R1-01 记录边界） | R1-01 |
| **控制 host 事件流 / NDJSON 与 wire 事件** | 控制 host 事件环（`src/control/host.lisp`）、hook 到事件映射（`src/control/event-handlers.lisp`）、控制协议 envelope（`src/control/protocol.lisp`）、CLI NDJSON（`src/cli/json.lisp`） | 控制 host 与事件 hook 映射；应用服务事件（`src/control/services/application.lisp`） | CLI/TUI、Emacs、ACP/SDK/wire 适配器（`src/control/protocols/`）、远程控制客户端（`src/control/client.lisp`） | `control`/`protocols` 拥有的控制协议事件 envelope；wire 适配器只使用公开服务/控制协议，不访问能力内部 | R5-04、R5-06 |
| **持久事件 envelope 与 session 事件存储适配器** | `persistent-event` 位于 `src/session/persistence/event-store.lisp`；`session-event-store` 把持久事件作为 `:persistence-event` 扩展事件存入 session 日志 | 持久化服务与 memory/file 事件存储（`src/session/persistence/service.lisp`、`event-store.lisp`） | 持久化恢复、outbox/inbox/幂等/对账、session 事件适配器、通过 session 日志读取的编排投影 | 持久化拥有的 event envelope 加 foundation 事件 descriptor/codec；R2 后持久化不导入 `agent` 或 `session` 实现 | R1-02、R2-01、R2-02 |
| **遥测记录与事件派生的可观测性** | Foundation 遥测记录/上下文（`src/foundation/telemetry/`）；遥测 handler 与 OTLP bridge 位于 `src/control/observability/telemetry.lisp` 和 `telemetry-bridge.lisp` | 注册到 `:telemetry` 的领域插桩和事件 handler；control host/agent/tool 遥测 hook | 遥测 collector、OTLP exporter、遥测摘要、诊断 | Foundation 遥测上下文/关联协议加 observability 拥有的 exporter/record 协议；领域代码依赖 foundation 遥测，不依赖 exporter 实现 | R5-01、R1-02 |

## 2. 定义契约

| 契约族 | 当前所有者/来源 | 生产者 | 消费者 | 目标协议/所有者 | 迁移任务 |
| --- | --- | --- | --- | --- | --- |
| **Agent 定义与调度 descriptor** | `agent-definition` 位于 `src/agent-lifecycle/definition.lisp`；`agent-descriptor` 位于 `src/orchestration/agent-registry.lisp`；运行时 `agent` 位于 `src/agent/agent.lisp`；`subagent` 位于 `src/orchestration/subagent.lisp` | Agent lifecycle registry/manager；编排 descriptor registry；runtime/control 组装；subagent 工具/运行时 | Agent lifecycle scheduler/manager、编排 selection/supervisor/handoff、runtime 组合、控制服务 | `agent-lifecycle`/foundation 协议拥有的共享定义 descriptor/registry 契约（标识、版本、schema、来源、所有者、状态、生命周期）；编排 descriptor 适配到它 | R1-04、R4-05 |
| **Tool 定义与 schema** | 共享 `tool-definition`/`tool-call`/`tool-parameter` IR 位于 `src/foundation/ir/tool-schema.lisp`；校验位于 `src/tools/definition.lisp`；权限位于 `src/tools/permissions.lisp` | Builtins、MCP/LSP 管理器、tool registry、runtime | LLM 请求编码、tool registry/pipeline/executor、agent/session schema 快照、control/telemetry | `tools`（`ailh-tools`）拥有的共享 IR 加 tools 协议；权限/审批语义由 tools/security 管线拥有 | R1-04、R3-03 |
| **Workflow 定义与版本** | 旧版 `workflow`/`workflow-step` 位于 `src/orchestration/workflow-definition.lisp`；版本化 `workflow-version`/`workflow-activity` 位于 `src/orchestration/workflow-version-definition.lisp` | Workflow registry、runtime/product workflow 工具、编排产品适配器 | Workflow run/resume、版本化 workflow 引擎、编排投影、控制服务 | `workflow` 领域拥有单一 definition/version 协议并支持共享定义 descriptor；旧版兼容性显式保留 | R1-04、R4-03 |
| **Skill 与 skill-catalog 定义** | `skill`/`skill-registry` 位于 `src/orchestration/skill.lisp`；`skill-layer`/`skill-catalog` 位于 `src/orchestration/skill-catalog.lisp` | Skill 文件/目录、runtime 组装、编排 skill 选择 | Agent context/skill 渲染、workflow/agent 执行、runtime/control | `skills` 领域拥有 skill 定义/目录/选择/加载协议；workflow/orchestration 通过协议使用 | R1-04、R4-04 |
| **Task、planning、group、supervisor、handoff 与 blackboard 定义** | `task-record`/`task-result`（`task.lisp`）、job/planning 记录（`planning.lisp`）、`handoff-request`/`delegation-context`（`handoff.lisp`）、`agent-group`（`group.lisp`）、`supervisor`（`supervisor.lisp`）、`shared-artifact`/`blackboard`（`blackboard.lisp`） | 编排工具、coordinator、group/blackboard/supervisor API、产品 runtime | 编排 scheduler/投影/恢复、控制服务、agent runtime | `orchestration` 拥有协调/task 协议；workflow/skills 在 R4 移入各自领域；定义 descriptor 支持在 R1-04 | R1-04、R4-05 |
| **安全策略、权限与审批定义** | `security-policy`/`security-request`（`src/execution/security/model.lisp`）、`tool-permission`（`src/tools/permissions.lisp`）、`approval-request`/`approval-hook`（`src/tools/approval.lisp`）、控制审批记录（`src/control/host.lisp`）、workflow 审批事件（`workflow-version-events.lisp`） | 安全管理器调用方、tool registry/builtins/integrations、control host、workflow 引擎 | 工具管线、执行服务、控制审批 hook/客户端、workflow resume、审计/遥测 | `security` 拥有决策/能力/策略协议；tools 拥有 tool-permission 声明；control/workflow/persistence 只拥有决策协议的传输/持久适配器 | R3-01、R3-02、R4-03、R5-04 |
| **插件 manifest 与插件配置定义** | `plugin`/manifest 加载位于 `src/kernel/plugin.lisp`、`loader.lisp`；插件配置 spec 位于 `src/kernel/config.lisp`；management store 位于 `src/control/management/plugins.lisp` | 插件加载器/目录、management/plugin store、runtime 组装 | 内核生命周期/context、management health/reload、runtime 组装 | 内核拥有插件 manifest/生命周期定义；management 拥有 profile/store 操作；应用配置注册属于 `foundation/config`（R5-05 记录边界） | R5-03、R5-05 |
| **持久化定义快照** | 通用 `definition-snapshot` 与 `snapshot-data` 位于 `src/session/persistence/snapshot.lisp` | 持久化服务；agent/定义快照辅助（`agent-definition-snapshot-id`、编排 descriptor 数据） | 定义快照存储、恢复、agent manager/restore | 持久化拥有快照记录/codec 协议；定义规范化/hash 契约来自 R1-04 的共享定义 descriptor | R1-04、R2-02 |

## 3. 请求/结果契约

| 契约族 | 当前所有者/来源 | 生产者 | 消费者 | 目标协议/所有者 | 迁移任务 |
| --- | --- | --- | --- | --- | --- |
| **LLM 消息、完成请求/响应、流事件与内容块** | `src/llm/model.lisp`、`blocks.lisp`、`stream-events.lisp`、`protocol.lisp`（`ailh-llm`） | Agent loop、模型网关/中间件、fake/recorded provider、session 迁移 | Provider、agent 线程状态、session 事件序列化、control/CLI 事件渲染、遥测/成本统计 | `llm` 拥有的 provider-neutral LLM 模型/流协议；共享事件序列化通过 foundation 事件 descriptor | R1-02、R1-03 |
| **Tool 调用、结果与 schema 快照** | 共享 IR 位于 `src/foundation/ir/tool-schema.lisp`；校验/管线位于 `src/tools/`；事件形式 `tool-call-event`/`tool-result-event` 位于 `src/agent/event.lisp` | Agent/tool 管线、builtins、MCP/LSP 集成工具 | LLM 消息编码、session 日志/投影、control/NDJSON、遥测、编排工具 | 共享 IR 加 tools 协议；事件 payload 使用 session 事件 descriptor/codec 契约 | R1-02、R1-04、R3-03 |
| **执行请求、结果、profile 与用量账本** | `src/execution/execution-core/model.lisp`、`profile.lisp`、`service.lisp`、`ledger.lisp` | 工具管线、runtime/control 组装、执行适配器 | 执行后端、执行服务、账本/预算选择、遥测 | `execution` 拥有请求/结果/profile/账本协议；安全决策通过安全协议进入，而不是临时字段 | R3-02、R3-03 |
| **Agent 运行时状态、运行结果与生命周期 run** | `agent`/`agent-run-result`（`src/agent/agent.lisp`）、`src/agent/protocol/`（`ailh-agent-protocol`）中的 run 状态/转换、context hook、事件查询、工具分发与生命周期观测、`src/agent/runtime-protocol.lisp` 中的具体协议适配器、`agent-run`（`src/agent-lifecycle/registry.lisp`） | Agent loop（协议泛型消费者）、runtime-protocol 适配器、hook/control 层、lifecycle manager、control host runs | Control host/CLI、session/trace 投影、编排、context hook 特化方、agent 恢复 | `ailh-agent-protocol` 拥有 run 状态/转换、context hook、事件查询、工具分发、生命周期观测和运行入口（R1-03 由 `agent` 实现）；`agent-run-result` 在结果抽取前仍为具体 agent 数据；lifecycle 拥有定义/实例/运行生命周期；control 使用公开服务协议 | R1-03（协议）、R1-04、后续 context/control 消费者 |
| **编排、task、workflow 与 subagent 结果** | `agent-result`（`result-aggregation.lisp`）、`task-result`（`task.lisp`）、`workflow-step-result`/`workflow-run-result`（`workflow-definition.lisp`）、`workflow-version-run-result`/`workflow-activity-result`（`workflow-version-events.lisp`）、`subagent-run-result`（`subagent.lisp`） | 编排 coordinator/supervisor/workflow/subagent、产品 runtime | 编排投影、聚合/协调、控制服务、CLI/control 结果 | 拆分协议：`orchestration` 协调/task 结果；`workflow` activity/run 结果；`skills` 选择结果；跨边界结果使用定义/事件 descriptor | R4-03、R4-04、R4-05 |
| **Control 请求/响应/事件 envelope 与协议适配器结果** | Control 协议 plist（`src/control/protocol.lisp`）、host 分发（`host.lisp`、`host-services/`）、应用服务请求（`services/application.lisp`）、ACP/SDK/wire 适配器（`protocols/`） | CLI、Emacs、外部 ACP/SDK/control 客户端、control host | Control host/plane/client、协议适配器、CLI/TUI/Emacs、自动化 | `protocols` 拥有构建在公开 `services`/`control` 协议之上的 wire 适配器；结果 envelope 使用版本化控制协议，而不是原始领域对象 | R5-04、R5-06 |
| **持久化状态、事件、检查点、恢复与投递结果** | `state-repository`/`persistent-record`（`persistence/model.lisp`）、`persistent-event`/`event-store`（`event-store.lisp`）、`agent-checkpoint`/`definition-snapshot`（`snapshot.lisp`）、`recovery-candidate`/`recovery-result`（`recovery.lisp`）、outbox/inbox/幂等/对账记录 | 持久化服务、runtime/agent/orchestration 调用方、session 事件适配器 | 恢复管理器、runtime 启动、session replay、outbox/inbox/幂等/对账消费者、编排投影 | `persistence` 拥有后端无关的 repository/event/checkpoint/snapshot/recovery 协议与 codec；领域模块注册快照/事件 codec，不导入持久化内部 | R2-01、R2-02、R2-05 |

## 4. 安全与审批决策契约

| 契约族 | 当前所有者/来源 | 生产者 | 消费者 | 目标协议/所有者 | 迁移任务 |
| --- | --- | --- | --- | --- | --- |
| **安全评估请求、principal、策略决策与能力** | `src/execution/security/model.lisp` 与 `capability.lisp`（`ailh-security`） | 工具管线（`src/tools/pipeline.lisp`）、执行服务（`execution-core/service.lisp`）、编排选择与 workflow 工具通道 | 执行服务/后端、工具管线、审计/遥测、control/runtime 诊断 | `security` 拥有 principal/请求/能力/策略决策协议；execution/tools/agent/workflow 依赖安全协议，而不是安全内部实现 | R3-01、R3-02 |
| **Tool 权限与审批请求/hook** | `tool-permission`（`src/tools/permissions.lisp`）、`approval-request`/`approval-hook`（`src/tools/approval.lisp`）、管线执行（`src/tools/pipeline.lisp`） | Tool registry、builtins、MCP/LSP 管理器、runtime/control 设置 | 受保护工具管线、控制审批 hook、遥测/审计 | `tools` 拥有 tool permission 声明与审批请求；集中决策/审批管线由 `security` + tools 边界共同拥有 | R3-02、R3-03、R3-04 |
| **Control 审批与问题记录** | `control-approval`/`control-question`/`control-host`（`src/control/host.lisp`）、审批快照/hook（`src/control/host-services/approval.lisp`） | Control host、工具审批 hook 路由、用户输入 | CLI/TUI/Emacs、协议客户端、工具管线调用方 | `control` 拥有人工审批/问题传输与持久 host 记录；决策策略属于安全协议；公开协议适配器只消费公开接口 | R3-02、R5-04、R5-06 |
| **Workflow 审批决策** | `workflow-version-approval-decision`/`workflow-version-decide` 及 `:approval-decided` 扩展数据（`src/orchestration/workflow-version-events.lisp`）、workflow 审批 hook（`workflow-run.lisp`、`workflow-version-run.lisp`） | Workflow 引擎/工具、control 人工命令 | Workflow resume/确定性投影、编排/控制结果 | `workflow` 拥有持久审批状态/事件协议；审批策略/决策语义使用安全/审批协议 | R3-02、R4-03 |
| **恢复审批/未知结果策略** | `recovery-policy`/`recovery-candidate`/`recovery-result`（`src/session/persistence/recovery.lisp`） | 持久化恢复管理器与 runtime 启动 | 持久化服务、runtime 恢复流程、编排/workflow 恢复 | `persistence` 拥有恢复策略/结果协议；审批策略决策通过安全/审批协议路由，而非重复策略逻辑 | R2-01、R2-05、R3-02 |
| **运行时审批策略配置** | `foundation/config/domains.lisp` `:runtime` schema 中的 `:approval-policy` 字段；runtime/profile 归一化位于 `src/control/runtime/config.lisp`、`config-normalize.lisp` | Profile/runtime 配置输入 | Runtime 组装、tool executor/pipeline、control host 默认值 | Foundation 配置 schema 提供字段元数据；runtime 拥有有效配置；tools/security 通过协议消费有效策略 | R3-02、R5-05 |

## 5. 配置 schema

| Schema/域族 | 当前所有者/来源 | 生产者 | 消费者 | 目标协议/所有者 | 迁移任务 |
| --- | --- | --- | --- | --- | --- |
| **规范 schema 注册表** | `src/foundation/config/schema.lisp`、`domains.lisp`、`conditions.lisp`（`ailh-config`）；18 个注册域：`:runtime-context`、`:web`、`:terminal`、`:run-code-language`、`:run-code`、`:worktree`、`:attachment`、`:mcp-authorization`、`:mcp-server`、`:lsp-server`、`:runtime`、`:profile-management`、`:profile-control`、`:profile`、`:provider`、`:model-capability`、`:model-route-target`、`:model-route` | Foundation 配置 schema；领域构造器与 runtime/profile loader | Runtime/profile/management、provider 配置、集成配置、执行适配器配置、builtins web 配置、附件 store、CLI profile/service | `foundation` 拥有声明式 schema/校验/有效值协议；领域模块注册 schema 元数据和默认值；runtime 拥有分层解析 | R5-05 |
| **插件本地配置与分层配置** | `src/kernel/config.lisp`（`make-config-spec`、插件配置校验）、`layered-config.lisp` | 插件、内核 loader、runtime 插件管理 | 内核插件初始化、插件目录/loader、runtime 组装 | 内核拥有插件本地配置契约；应用/profile 配置仍归 foundation；R5-05 记录并测试边界 | R5-03、R5-05 |
| **Runtime 与 profile 配置模型** | `src/control/runtime/config.lisp`（`runtime-configuration`）、`config-normalize.lisp`、`runtime-report.lisp`；`src/control/management/profile.lisp`；`src/control/services/profile.lisp` | Profile 文件、分层 profile 组合、环境/默认值、CLI/服务选项 | Runtime 组装、应用服务、CLI、control、诊断/有效配置 | `runtime` 拥有有效 runtime 配置；`management` 拥有 profile 组合/store；foundation 拥有 schema/校验；R5-05 移除重复归一化 | R5-02、R5-03、R5-05 |
| **Provider 与模型能力/路由配置** | `src/llm/providers/config.lisp`、`src/llm/routing.lisp`；schema 域 `:provider`、`:model-capability`、`:model-route-target`、`:model-route` | Profile/runtime provider 配置、provider registry、路由选择 | Provider 构造、路由/回退、runtime 报告/CLI 诊断 | `llm` 拥有 provider/模型/路由配置协议；foundation 配置拥有 schema 注册；runtime 解析有效值 | R5-05 |
| **Web 配置** | `src/control/builtins/web-config.lisp`；schema 域 `:web` | Runtime/profile web 段、builtins catalog | Builtins web handler、runtime 有效配置/诊断 | 随 `builtins` 移到 `src/builtins/`；R5-05 统一 schema/归一化 | R3-04、R5-05 |
| **执行适配器配置（terminal、run-code、worktree）** | `src/tools/execution-adapters/config.lisp`；schema 域 `:terminal`、`:run-code-language`、`:run-code`、`:worktree` | Runtime/profile 执行段、advanced execution facade | Terminal/run-code/worktree 适配器与 builtins advanced 工具 | 随执行适配器移到 `src/execution/adapters/`；R5-05 统一 schema/归一化 | R3-03、R5-05 |
| **MCP/LSP 集成配置** | `src/integrations/mcp-config.lisp`、`lsp-config.lisp`、`mcp-auth.lisp`；schema 域 `:mcp-authorization`、`:mcp-server`、`:lsp-server` | Profile/runtime 集成段、MCP/LSP 管理器 | MCP/LSP 客户端、管理器、runtime 安装器 | `integrations` 拥有集成配置对象；foundation schema/runtime 有效配置拥有共享校验/归一化 | R5-05（配置）；R6-01（MCP 客户端拆分） |
| **附件/内容配置** | `src/session/attachments/store.lisp`；schema 域 `:attachment` | Runtime/profile attachment 段、CLI attachment 选项 | 附件 store、builtins/tools 内容使用、runtime 有效配置 | 随 content/attachments 移到共享内容模块；R5-05 统一 schema/归一化 | R2-04、R5-05 |
| **CLI/服务与管理配置** | `src/control/services/profile.lisp`、`src/control/management/profile.lisp`、`src/cli/parser.lisp`、`src/control/runtime/config-normalize.lisp` | CLI 参数、profile 文件、服务选项 | Headless profile/service、runtime 配置、诊断 | 应用服务/management 暴露有效配置；CLI 只传递公开输入；R5-05 合并校验 | R5-02、R5-03、R5-05、R5-06 |

## 6. 持久化 codec 与序列化

| Codec 族 | 当前所有者/来源 | 生产者 | 消费者 | 目标协议/所有者 | 迁移任务 |
| --- | --- | --- | --- | --- | --- |
| **Session 事件日志 codec** | `src/agent/codec/` payload/事件 codec；公开错误包装位于 `src/session/event-serialization.lisp`；快照/迁移/file backend 位于 `src/session/serialization.lisp`、`migration.lisp`、`file-backend.lisp`；descriptor 位于 `src/foundation/event-registry/` | Session 日志追加、session generation/file backend、旧快照迁移 | File/memory session backend、replay/export/fixture、持久化 session 事件存储适配器、投影 | Foundation 事件 descriptor/codec 契约与 agent 注册的 codec，加 session 拥有的公开错误/日志持久化协议 | R1-02、R2-01、R2-02、R2-03 |
| **持久实体与事件 codec** | `src/session/persistence/model.lisp`（`%entity-to-data`/`%data-to-entity`）、`event-store.lisp`（`persistent-event-data`/`%persistent-event-from-data`）、`util.lisp`（S-expression 文件辅助） | Memory/file 状态 repository 与事件存储、持久化服务 | 恢复、outbox/inbox/幂等/对账、session 事件存储适配器、编排投影 | 持久化拥有的可移植 record/event codec 协议；不导入 agent/session 实现 | R2-01、R2-02 |
| **检查点与定义快照 codec** | `src/session/persistence/snapshot.lisp`（`agent-checkpoint`、`definition-snapshot`、`snapshot-data`、`%snapshot-from-data`） | 检查点/定义快照存储、持久化服务 | 恢复管理器、agent-lifecycle manager 恢复、runtime 启动 | 持久化快照协议加 R1-04 的共享定义 descriptor/hash 契约 | R1-04、R2-01、R2-02 |
| **投递、幂等与对账记录 codec** | `src/session/persistence/delivery.lisp`、`idempotency.lisp`、`reconciliation.lisp` | Outbox/inbox 存储、幂等存储、对账服务 | 持久化服务、恢复/对账调用方、runtime 编排 | 持久化消息/幂等/对账协议；codec 使用相同的可移植 record envelope | R2-01、R2-05 |
| **旧 session 快照/generation 与 fixture codec** | `src/session/migration.lisp`、`file-backend.lisp`、`fixture.lisp`、`serialization.lisp` | 旧 session 升级、持久 file backend、确定性 fixture | Session backend 加载、replay/fixture reader、兼容性测试 | Session 拥有的兼容/迁移 codec；保留格式版本或在 R2-03 增加显式迁移 | R2-02、R2-03 |
| **扩展事件 payload 与安全数据 codec** | 编排 `%safe-data-p`/`%copy-extension-data`/plist payload 构造器（`src/orchestration/util.lisp` 及领域文件）；持久化 `persistent-event` payload；控制 `control-message-safe-p`/`%control-data`（`src/control/protocol.lisp`） | 编排领域、持久化适配器、control host | 编排投影/恢复、持久化恢复、control wire/NDJSON 客户端 | 持久领域事件使用 foundation 事件 descriptor/codec 契约；控制 wire 拥有自己的有界传输 codec；不再按领域形成独立 payload 孤岛 | R1-02、R4-03、R4-05、R5-04 |

## 7. 重复实现登记表

R0-04 识别的每条重复配置、策略或事件路径都必须具有目标所有者和迁移任务。
以下登记表对 R1–R5 具有规范效力；任何条目都不是允许的永久例外。

| ID | 领域 | 当前重复路径 | 当前所有者 | 目标所有者 | 迁移任务 | 预期结果 |
| --- | --- | --- | --- | --- | --- | --- |
| DUP-EVT-01 | Session 事件模型/codec/registry 分裂 | 事件类位于 `agent/event.lisp`/`event-governance.lisp`；codec/descriptor 注册位于 `agent/codec/`（`ailh-agent-codec`），公开 session 错误包装位于 `session/event-serialization.lisp`；descriptor 存储位于 `foundation/event-registry/` | `agent`、`session`、`foundation` | Session 事件协议 + `foundation/event-registry` | R1-01、R1-02 | 单一版本化事件 envelope/descriptor 契约；codec 由所属领域注册；序列化器/持久化不再导入具体事件类 |
| DUP-EVT-02 | 持久领域扩展事件与投影 | 通用 `extension-event` kind 与 plist payload 遍布编排（`task`、`job`、`subagent`、`supervisor`、`workflow`、`workflow-version`、`blackboard`、`handoff`、`agent-group`、planning、coordination）、持久化（`:persistence-event`）、控制（`:human-command`），以及 `agent`、`session`、`control`、`cli` 中的投影 | `agent`、`orchestration`、`persistence`、`control`、`session` | 所属领域（`orchestration`、`workflow`、`skills`、`persistence`、`control`）+ `foundation/event-registry` | R1-02、R2-02、R4-03、R4-05、R5-04 | 每个持久领域契约拥有类型化/版本化 descriptor 和单一投影/消费者边界；`:extension` 只作为兼容传输，不作为新 schema 的家 |
| DUP-EVT-03 | 持久事件与 session 事件 envelope | `persistent-event` 位于 `session/persistence/event-store.lisp`；`session-event` 位于 `agent/event.lisp`；`session-event-store` 把持久事件包装为 `:persistence-event` `extension-event` | `persistence`、`agent`、`session` | `persistence` 事件协议 + foundation 事件契约 | R1-01、R2-01、R2-02 | 持久化记录拥有自己的类型化 descriptor/codec；session 适配器是显式兼容桥，持久化不再依赖 agent/session |
| DUP-EVT-04 | 事件消费者与投影 handler 分散 | 投影 handler 位于 `agent/log.lisp`、`session/projections.lisp`、`control/event-handlers.lisp`、`control/observability/telemetry.lisp`、`cli/json.lisp`；编排投影位于 `orchestration/projection.lisp` 及领域文件 | `agent`、`session`、`control`、`cli`、`orchestration` | `foundation/event-registry` handler registry + 领域投影所有者 | R1-02、R5-01 | 消费者注册类型化 handler；在使用 descriptor 足够的地方不再维护针对具体事件类的重复 switch 表 |
| DUP-DEF-01 | Agent 定义模型与 hash | `agent-definition`（`agent-lifecycle/definition.lisp`）、`agent-descriptor`（`orchestration/agent-registry.lisp`）、运行时 `agent`（`agent/agent.lisp`）、`subagent`（`orchestration/subagent.lisp`）；独立 canonical-data/digest 辅助 | `agent-lifecycle`、`orchestration`、`agent` | `agent-lifecycle` 定义协议 + foundation 定义 descriptor | R1-04、R4-05 | 共享定义 descriptor/registry 的标识/版本/schema/content-hash 契约；编排通过协议适配 descriptor |
| DUP-DEF-02 | 旧版与版本化 workflow 定义 | `workflow`/`workflow-step`（`workflow-definition.lisp`）对比 `workflow-version`/`workflow-activity`（`workflow-version-definition.lisp`） | `orchestration` | `workflow` | R1-04、R4-03 | `workflow` 内单一 workflow 定义/版本模型；旧版兼容显式并由测试覆盖 |
| DUP-DEF-03 | Skill 与 catalog 定义 | `skill`/`skill-registry`（`skill.lisp`）对比 `skill-layer`/`skill-catalog`（`skill-catalog.lisp`） | `orchestration` | `skills` | R1-04、R4-04 | Skill 定义/目录/选择/加载协议归 `skills`；调用方使用协议 |
| DUP-DEF-04 | 编排 task/planning/group/supervisor/blackboard/handoff 定义 | `task.lisp`、`planning.lisp`、`group.lisp`、`supervisor.lisp`、`blackboard.lisp`、`handoff.lisp` 中分散的记录、metadata 辅助和 plist 序列化 | `orchestration` | `orchestration` | R1-04、R4-05 | 定义/结果 schema 共享 descriptor 约定，并位于编排协议之后 |
| DUP-DEF-05 | Tool 定义与校验/权限/快照 | 共享 `tool-definition` 位于 `foundation/ir/tool-schema.lisp`；校验位于 `tools/definition.lisp`；权限位于 `tools/permissions.lisp`；schema 快照事件位于 `agent/event.lisp` | `foundation`、`tools`、`agent` | `foundation/ir` + `tools` | R1-04、R3-03 | 共享 IR 是唯一 tool-definition schema；tools 拥有校验/执行行为；事件使用已注册 descriptor |
| DUP-DEC-01 | 安全、权限与审批决策路径 | `policy-decision`/security manager（`execution/security/`）、`tool-permission`/`approval-request`（`tools/permissions.lisp`、`approval.lisp`、`pipeline.lisp`）、`control-approval`（`control/host.lisp`）、workflow `:approval-decided`（`workflow-version-events.lisp`）、恢复 `:approval` 策略（`session/persistence/recovery.lisp`）、runtime `:approval-policy` 配置 | `execution`、`tools`、`control`、`orchestration`、`persistence`、`foundation` | `security` 决策协议；`tools` 权限声明；`control`/`workflow`/`persistence` 适配器 | R3-01、R3-02、R4-03、R5-04、R5-05、R2-05 | 单一决策/审批管线与单一审计路径；适配器只拥有传输/持久状态；不再重复策略检查 |
| DUP-CFG-01 | 配置 schema 校验与归一化 | Schema 声明位于 `foundation/config/domains.lisp`；领域构造器校验位于 `builtins/web-config.lisp`、`execution-adapters/config.lisp`、`integrations/*-config.lisp`、`llm/providers/config.lisp`、`session/attachments/store.lisp`；runtime 归一化位于 `control/runtime/config-normalize.lisp`；profile 校验位于 `control/management/profile.lisp`、`control/services/profile.lisp`；插件 spec 位于 `kernel/config.lisp` | `foundation`、`runtime`、`management`、`services`、`builtins`、`execution-adapters`、`integrations`、`llm`、`attachments`、`kernel` | `foundation` schema registry + `runtime` 有效配置；领域模块拥有领域默认值/构造器 | R5-05（配合模块移动 R2-04、R3-03、R3-04、R5-02、R5-03、R5-06） | 单一 schema/校验/归一化路径；领域模块注册元数据和默认值；插件本地配置边界已文档化 |
| DUP-CFG-02 | 领域配置所有权散落在单体/control 模块 | Web 配置在 `control/builtins/`、执行适配器配置在 `tools/execution-adapters/`、附件配置在 `session/attachments/`、profile/service 配置在 `control/`、provider 配置在 `llm/providers/` | `control`、`tools`、`session`、`llm` | 按目标所有权矩阵归 `builtins`、`execution`、`content`、`management`/`services`、`llm` | R2-04、R3-03、R3-04、R5-02、R5-03、R5-05 | 配置模型随所属领域移动并注册到共享 schema；不存在 control 拥有的领域配置 |
| DUP-COD-01 | Session 事件/快照 codec 位置 | 所属领域事件/payload codec 位于 `agent/codec/`；session 错误包装与快照/迁移/fixture codec 位于 `session/serialization.lisp`、`session/event-serialization.lisp`、`session/migration.lisp`、`session/file-backend.lisp`、`session/fixture.lisp`；持久化适配器位于 `session/persistence/event-store.lisp` | `agent`、`session`、`persistence` | Foundation 事件 descriptor/codec + session/persistence 协议 | R1-02、R2-02、R2-03 | 事件 codec 在所属领域按 descriptor 注册；持久化 codec 位于 persistence；session 格式版本与迁移显式 |
| DUP-COD-02 | 持久记录/事件/检查点/投递/恢复 codec 与文件布局 | `persistence/model.lisp` entity codec、`event-store.lisp` event codec、`snapshot.lisp` checkpoint/definition codec、`delivery.lisp`、`idempotency.lisp`、`reconciliation.lisp` 文件/S-expression 布局 | `persistence` | `persistence` | R2-01、R2-02、R2-05 | 单一可移植 record/codec 协议，带 memory/file 后端一致性测试；持久化内部不含 session 特定序列化 |
| DUP-COD-03 | 定义规范化与摘要重复 | `agent-lifecycle/definition.lisp` canonical data/digest、`orchestration/agent-registry.lisp` descriptor canonical data/digest、workflow version canonical data、持久化 definition snapshot | `agent-lifecycle`、`orchestration`、`persistence` | 共享定义 descriptor/规范化协议 + 持久化快照协议 | R1-04、R2-02、R4-03 | 单一 canonical 定义标识/版本/content-hash 约定；定义快照存储规范化后的 descriptor 数据 |

## 8. 后续里程碑的开放边界与交接说明

- **R1** 在移动持久化、编排或控制代码之前发布共享的事件/定义/运行时协议契约。
  R1-01 增加了领域无关的 envelope/upcaster 协议；R1-02 将 session 事件与共享
  payload codec 移到 agent 拥有的 `ailh-agent-codec` package，同时保持 session
  公开错误边界和 wire 格式兼容。扩展事件 kind 仍作为兼容传输，直到所属领域在
  R2/R4/R5 注册版本化 descriptor。
- **R2** 负责持久化抽取与 codec 独立；必须保留现有 session 存储格式/版本
  （`+session-storage-format-version+` = 2 与旧快照 v1）或增加经过测试的显式迁移。
- **R3** 负责安全/执行/工具/builtins 边界抽取；在简化 workflow/control 审批适配器
  之前，安全决策协议必须先成为单一授权/审批接缝。
- **R4** 负责拆分 orchestration/workflow/skills 并移出产品胶水；旧版 workflow
  与版本化 workflow 定义以及 skill catalog 层必须在各自所属领域内收敛。
- **R5** 负责 runtime/services/control/protocols 抽取、observability 抽取和配置
  schema/归一化合并；R5-06 必须确保 CLI/Emacs/control 只使用公开服务/协议。
- **已知遗留依赖例外**（见 [package 依赖图](package-dependencies.zh.md)）继续由
  R3（`ailh-builtins -> ailh-execution-adapters`）与 R6
  （`ailh-integrations -> ailh-llm-providers`）跟踪；R0-04 不改变它们。

## 9. 本盘点的验证

- 盘点覆盖事件、定义、请求/结果、安全/审批、配置 schema 与持久化 codec 族。
- 每条重复登记表行都具有目标所有者和迁移任务 ID。
- 盘点已从 [架构](architecture.zh.md) 和 [重构路线图](refactoring-roadmap.zh.md)
  链接；R0-04 不改变任何运行时代码或兼容性表面。
