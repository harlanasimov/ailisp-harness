# AILisp Harness RFC Glossary

**AILisp Harness RFC 术语表**

This glossary is the canonical bilingual terminology reference for the RFC-0001–RFC-0018 series in this directory. It is maintained alongside the [RFC index](./README.md). Use these terms consistently across English and Simplified Chinese RFCs, architecture notes, implementation comments, and review discussions.

本术语表是 `docs/rfcs/` 中 RFC-0001 至 RFC-0018 的中英文核心术语规范，与 [RFC 索引](./README.md) 配套使用。英文版、中文版 RFC、架构说明、实现注释和评审讨论应使用下列统一术语。

## 1. Usage Rules / 使用规则

- **Code and identifiers stay verbatim.** Do not translate API names, DSL forms, condition names, JSON fields, file names, protocol method names, CLI flags, or code spans. 代码与标识符保持原样，不翻译。
- **First mention may be bilingual.** In Chinese prose, write `English Term（中文术语）` on first mention when disambiguation is useful, then use the canonical Chinese term. 中文正文首次出现时可写 `English Term（中文术语）`，之后使用规范中文术语。
- **Keep established acronyms and product names.** AILisp Harness, Common Lisp, SBCL, CLOS, MOP, ASDF, REPL, FASL, MCP, ACP, JSON-RPC, OTLP, HTTP, SSE, PostgreSQL, and RFC numbers remain unchanged. 既有缩写和产品名保持不变。
- **RFC normative keywords** map as follows: `MUST` = 必须; `MUST NOT` = 不得 (or 禁止 for a hard prohibition); `SHOULD` = 应当; `SHOULD NOT` = 不应; `MAY` = 可以; `RECOMMENDED` = 建议; `OPTIONAL` = 可选. RFC 规范性关键词保持 `MUST`/`SHOULD`/`MAY` 的规范强度，不将其弱化为普通建议。
- **Do not conflate related but distinct concepts.** In particular: Identity ≠ Authorization; Authentication ≠ Authorization; Permission ≠ Capability; Skill ≠ Tool ≠ Capability; Plugin ≠ Skill Package; Runtime State ≠ Persistent State; Trace ≠ Log ≠ Metric; Replay ≠ Re-execution; Approval ≠ permanent Permission.

## 2. Canonical Chinese Choices / 统一中文用词

| English concept | Canonical Chinese | Avoid or clarify / 说明 |
| --- | --- | --- |
| Provider | 提供方 | Avoid 提供商 and 供应商 unless quoting an external vendor name. |
| Delegation | 委派 | Avoid 委托; Delegator / Delegate are 委派方 / 被委派方. |
| Handoff | 交接 | Do not use 委派 for a control/context transfer. |
| Scope | 作用域 | For defined ownership/security/memory scopes; use 范围 for a generic range or extent. |
| Trace / Tracing | Trace（追踪记录） / 追踪 | Use `Trace` for the data object when precision matters; avoid 跟踪 for telemetry tracing. |
| Effect / Side Effect | Effect（效果/副作用） / 副作用 | Keep `Effect` for kernel-managed disposable resources; Side Effect is external state mutation. |
| Authentication / Authorization | 身份验证 / 授权 | Never translate Authentication as 授权; use 授权 only for Authorization. |
| Approval / Permission | 审批 / 权限 | Approval is a decision on a specific request; it does not automatically create permission. |
| Skill / Tool / Capability | 技能 / 工具 / 能力（Capability） | Keep these distinct; Capability is an authorized grant or operation scope. |
| Runtime / Agent Runtime | 运行时 / 智能体运行时（Agent Runtime） | Keep component names when referring to named runtime components. |
| Runtime Lease / Fencing Token | 运行时租约 / 栅栏令牌（Fencing Token） | Keep the protocol term `Fencing Token` in parentheses when needed. |
| Readiness / Liveness / Graceful Shutdown | 就绪 / 存活 / 优雅关闭 | Do not use 健康 for all three; Health is 健康检查 as a broader concept. |
| Outbox / Inbox | Outbox / Inbox（收件箱） | Outbox and Inbox are protocol/pattern names; keep them when referring to tables or components. |
| Reconciliation | 核对（Reconciliation） | Use for resolving uncertain external side effects; keep Reconciliation for the component/status. |

## 3. Normative Keywords / 规范性关键词

| Keyword | 中文 | Notes / 说明 |
| --- | --- | --- |
| MUST | 必须 | Mandatory requirement. |
| MUST NOT | 不得 | Mandatory prohibition; 禁止 may be used for an absolute ban. |
| SHOULD | 应当 | Recommended unless a valid reason justifies otherwise. |
| SHOULD NOT | 不应 | Discouraged unless justified. |
| MAY | 可以 | Permitted but optional. |
| RECOMMENDED | 建议 | Recommended practice. |
| OPTIONAL | 可选 | Not required. |

## 4. Core Terminology / 核心术语

### 4.1 Platform, Runtime, and Lisp-Native Foundations

Primary sources: RFC-0001, RFC-0004, RFC-0008, RFC-0010.

| English | 中文 | Definition / 说明 | RFC |
| --- | --- | --- | --- |
| **AILisp Harness** | AILisp Harness（项目名） | The Lisp-native AI Agent Harness specified by this RFC series; keep the project name untranslated. | RFC-0001 |
| **Common Lisp** | Common Lisp | Primary implementation language; standard language features are treated as architectural primitives. | RFC-0001 |
| **SBCL** | SBCL | Primary target Common Lisp implementation. | RFC-0001 |
| **Lisp-native** | Lisp 原生 | Using Common Lisp capabilities (CLOS, generic functions, macros, conditions/restarts, MOP, REPL) as first-class architectural building blocks. | RFC-0001 |
| **Runtime** | 运行时 | The managed execution environment that owns configuration, services, components, resources, and lifecycle. | RFC-0001 |
| **Runtime Kernel** | 运行时内核 | The minimal core providing runtime context, service container, DI, events, effects, introspection, lifecycle, and loading; independent of concrete agents and LLMs. | RFC-0001 |
| **Kernel** | 内核 | Shorthand for Runtime Kernel. | RFC-0001, RFC-0014 |
| **Runtime Context** | 运行时上下文 | The root container and dependency-injection boundary for runtime-managed resources and services. | RFC-0001 |
| **Context** | 上下文 | An explicit container for execution data or dependencies; qualify it when needed, e.g. Runtime Context, Agent Execution Context, Shared Context. | RFC-0001, RFC-0002, RFC-0003 |
| **Service Container** | 服务容器 | Runtime component that registers, resolves, and manages named services. | RFC-0001 |
| **Service Registry** | 服务注册表 | Registry of named service bindings; also used for plugin-provided services. | RFC-0001, RFC-0004 |
| **Dependency Injection (DI)** | 依赖注入（DI） | Explicitly supplying dependencies through Runtime Context instead of global mutable state. | RFC-0001 |
| **Effect** | Effect（效果/副作用） | A runtime-registered resource or side effect with an explicit owner and reverse-order cleanup; keep `Effect` for kernel-managed objects and use `Side Effect` for external mutations. | RFC-0001 |
| **Scope** | 作用域 | An ownership or access boundary for resources, memory, plugins, capabilities, or execution; use 范围 only for a general range or extent. | RFC-0001, RFC-0004, RFC-0007, RFC-0017 |
| **Lifecycle** | 生命周期 | An explicit set of states, transitions, hooks, and cleanup rules for a runtime-managed component. | RFC-0001, RFC-0004, RFC-0010, RFC-0012 |
| **Event Bus** | 事件总线 | Decoupled runtime publish/subscribe transport for structured events. | RFC-0001, RFC-0009 |
| **Generic Function** | 泛型函数 | CLOS polymorphic dispatch point used as a stable extension interface. | RFC-0001 |
| **CLOS / MOP** | CLOS / MOP | Common Lisp Object System and Metaobject Protocol; primary object model and controlled introspection mechanism. | RFC-0001 |
| **Macro** | 宏 | Compile-time Lisp transformation used to build declarative DSLs. | RFC-0001, RFC-0008 |
| **Condition / Restart** | 条件 / 重启 | Common Lisp mechanism for structured error signaling and recoverable execution. | RFC-0001 |
| **REPL** | REPL | Interactive read-eval-print loop; a first-class development and inspection interface. | RFC-0010, RFC-0013 |
| **ASDF** | ASDF | Common Lisp system definition and build facility; loads code but does not manage runtime lifecycle. | RFC-0001, RFC-0004, RFC-0010 |
| **Lisp Image** | Lisp 镜像 | A materialized Lisp runtime image; it is reproducible deployment state, not durable business state. | RFC-0010, RFC-0012 |
| **Modular Monolith** | 模块化单体 | A single-process deployment with explicit internal module boundaries; the initial architectural style. | RFC-0001, RFC-0012 |
| **Execution Fabric** | 执行织网 | The layer providing execution services, backends, workers, tools, and isolated execution environments. | RFC-0001 |
| **Plugin** | 插件 | A runtime-managed extension component with manifest, explicit lifecycle, owned resources, and optional services; Plugin Manager is responsible for its lifecycle. | RFC-0004 |
| **Plugin Definition / Plugin Instance** | 插件定义 / 插件实例 | Static CLOS definition of a plugin versus the object actually running in a specific runtime. | RFC-0004 |
| **Plugin Scope** | 插件作用域 | The resource ownership and cleanup scope belonging to a plugin instance. | RFC-0004 |
| **Plugin Manager / Plugin Resolver** | 插件管理器 / 插件解析器 | Component managing plugin lifecycle vs component resolving dependencies and version constraints. | RFC-0004 |
| **Plugin Manifest** | 插件清单 | Metadata, version, dependency, configuration, and lifecycle declaration for a plugin package. | RFC-0004 |
| **Plugin Bundle** | 插件包（Plugin Bundle） | A distributable package containing a plugin and its related resources. | RFC-0004 |
| **Extension Point / Service Contract** | 扩展点 / 服务契约 | Stable interface through which a plugin extends the system vs the service interface it promises to the runtime. | RFC-0004 |
| **Definition** | 定义 | A declarative, inspectable, versioned object produced by the DSL and registered in the runtime. | RFC-0008 |
| **Definition Registry** | 定义注册表 | Registry of named definitions and their versions. | RFC-0008 |
| **DSL** | 领域特定语言（DSL） | Declarative Lisp-native language for agents, tools, workflows, tests, or other definitions. | RFC-0008 |
| **Macro Expansion** | 宏展开 | Compile-time transformation of DSL forms into canonical forms or runtime objects. | RFC-0008 |
| **Hot Update / Live Programming** | 热更新 / 实时编程 | Controlled runtime replacement under explicit lifecycle rules vs interactive REPL-based development; neither permits unrestricted mutation. | RFC-0010 |
| **FASL** | FASL | Compiled Common Lisp file managed by the compile/load pipeline. | RFC-0010 |
| **Package / Symbol** | 包 / 符号 | Common Lisp namespace and symbol constructs; these are not security boundaries. | RFC-0006, RFC-0010 |

### 4.2 Model Gateway and Provider Protocol

Primary sources: RFC-0002.

| English | 中文 | Definition / 说明 | RFC |
| --- | --- | --- | --- |
| **Model Gateway** | 模型网关 | Provider-independent interface through which all model interactions pass; it owns Message IR, streaming, routing, and provider adapters. | RFC-0002 |
| **Provider** | 提供方 | A model or API implementation behind a Provider Adapter; use 提供方, not 提供商 or 供应商, in RFC prose. | RFC-0002 |
| **Model Provider** | 模型提供方 | A provider of an LLM or inference endpoint. | RFC-0002 |
| **Provider Adapter** | 提供方适配器 | Component translating between canonical Message IR and a provider-specific wire protocol. | RFC-0002 |
| **Provider Registry** | 提供方注册表 | Runtime-context-scoped registry of provider instances and selection metadata. | RFC-0002 |
| **Model Capability / Provider Capability** | 模型能力 / 提供方能力 | Normalized model features and limits vs adapter/provider-level feature support. | RFC-0002 |
| **Model Router** | 模型路由器 | Component selecting a provider/model using routing policy and capability requirements. | RFC-0002 |
| **Routing Policy** | 路由策略 | Rules governing model selection, capability matching, and fallback. | RFC-0002 |
| **Fallback** | 回退 | Controlled switch to another provider or model after an eligible failure. | RFC-0002 |
| **Retry / Timeout / Cancellation** | 重试 / 超时 / 取消 | Re-attempting an eligible failure, bounding wait time, and cooperatively aborting an operation. | RFC-0002, RFC-0003 |
| **Message IR** | 消息中间表示（Message IR） | Normalized, provider-independent message representation; the common input/output contract for the gateway. | RFC-0002 |
| **Message** | 消息 | A role-tagged conversation item composed of one or more content blocks. | RFC-0002 |
| **Content Block** | 内容块 | A structured part of a message: text, image, audio, video, document, structured JSON, refusal, or untrusted content. | RFC-0002 |
| **Multimodal Content** | 多模态内容 | Text and non-text content represented through the same Message IR and request pipeline. | RFC-0002 |
| **Tool Calling Protocol** | 工具调用协议 | Normalized representation of tool definitions, calls, results, and tool choice. | RFC-0002 |
| **Model Request / Model Response** | 模型请求 / 模型响应 | Normalized request parameters/messages vs normalized output and metadata. | RFC-0002 |
| **Sampling Parameters** | 采样参数 | Model request controls such as temperature, top-p, and token limits. | RFC-0002 |
| **Token / Token Usage** | 令牌（Token） / 令牌用量 | Unit of model text accounting and the reported or estimated input/output token consumption. | RFC-0002 |
| **Streaming Event Protocol** | 流式事件协议 | Normalized ordered sequence of incremental model events, including text deltas, tool events, and usage updates. | RFC-0002 |
| **Normalization** | 归一化 | Converting provider-specific messages, events, and capabilities into canonical forms. | RFC-0002 |
| **Capability Discovery** | 能力发现 | Discovering and normalizing provider/model capabilities and limits. | RFC-0002 |
| **Refusal / Untrusted Content** | 拒答（Refusal） / 不可信内容 | A model refusal response vs external/model content treated as data rather than trusted instructions. | RFC-0002, RFC-0006 |
| **Cost Accounting** | 成本核算 | Recording, computing, and attributing model cost from token usage and prices. | RFC-0002, RFC-0011 |

### 4.3 Agent Runtime, Context, and Orchestration

Primary sources: RFC-0003, RFC-0005, RFC-0008, RFC-0015.

| English | 中文 | Definition / 说明 | RFC |
| --- | --- | --- | --- |
| **Agent** | 智能体（Agent） | An independent intelligent execution entity; an Agent is who performs work, while a Task is what work is done. | RFC-0003, RFC-0005 |
| **Agent Definition** | 智能体定义 | Static declaration of agent identity, configuration, capabilities, and policies. | RFC-0003, RFC-0008 |
| **Agent Instance** | 智能体实例 | A running instance of an Agent Definition with concrete execution state. | RFC-0003 |
| **Agent Session** | 智能体会话 | A persistent conversation and execution context spanning multiple turns/runs. | RFC-0003 |
| **Agent Execution Context** | 智能体执行上下文 | The per-run context containing messages, tools, budget, execution state, and correlation identifiers. | RFC-0003 |
| **Agent Runtime** | 智能体运行时（Agent Runtime） | Runtime that executes agents with explicit lifecycle, context management, cancellation, checkpoints, and recovery. | RFC-0003 |
| **Agent Loop** | 智能体循环（Agent Loop） | Bounded loop of model steps, tool steps, and observations with stop conditions and budget enforcement. | RFC-0003 |
| **Agent State Machine / Task State Machine** | 智能体状态机 / 任务状态机 | Explicit state and transition models for an agent instance vs a task; keep Agent and Task states separate. | RFC-0003, RFC-0005 |
| **Turn / Step** | 轮次（Turn） / 步骤（Step） | A Turn is one model invocation plus its tool handling; a Step is an individual model step or tool step inside a turn. | RFC-0003 |
| **Agent Run** | 智能体运行（Agent Run） | A single execution of an agent for a task, composed of turns, steps, model calls, tool calls, and recovery points. | RFC-0003, RFC-0011 |
| **Conversation / Final Response** | 对话 / 最终响应 | Ordered message sequence maintained by the agent vs the result returned when the loop terminates. | RFC-0003 |
| **Context Management** | 上下文管理 | Assembling, budgeting, compressing, and selecting context for model calls. | RFC-0003 |
| **Context Window** | 上下文窗口 | The usable context/token budget for a model call. | RFC-0003, RFC-0007 |
| **Context Assembly** | 上下文组装 | Building model input from instructions, messages, tools, memory, and task state. | RFC-0003, RFC-0007 |
| **Prompt** | 提示词（Prompt） | Instructions and data presented to the model; prompts are not a security or governance boundary. | RFC-0003, RFC-0018 |
| **Compaction** | 压缩（Compaction） | Summarizing, pruning, or spilling context to fit budget while preserving essential state. | RFC-0003 |
| **Budget** | 预算 | Explicit limits on turns, tokens, time, cost, or execution resources. | RFC-0003, RFC-0006 |
| **Hook / Middleware** | 钩子（Hook） / 中间件 | Extension callback at defined execution points vs composable wrapper around execution operations. | RFC-0003, RFC-0008 |
| **Handoff** | 交接 | Explicit transfer of control and sufficient context between agents; distinct from Delegation. | RFC-0003, RFC-0005 |
| **Delegation** | 委派 | Entrusting a scoped task or subset of authority to another agent or subject; use 委派, not 委托. | RFC-0005, RFC-0017 |
| **Agent Registry / Agent Factory** | Agent 注册表 / Agent 工厂 | Registry of agent descriptors vs component that creates agent instances. | RFC-0005 |
| **Agent Descriptor / Agent Group** | Agent 描述符 / Agent 组 | Metadata describing an agent's role and constraints vs a group of agents with an explicit collaboration relationship. | RFC-0005 |
| **Agent Supervisor** | Agent 监督器 | Component managing agent operation, lifecycle, and failure recovery. | RFC-0005 |
| **Orchestrator** | 编排器 | Control component coordinating multiple agents and tasks. | RFC-0005 |
| **Coordinator** | 协调器 | Role responsible for coordinating a specific collaborative task. | RFC-0005 |
| **Multi-Agent Orchestration** | 多智能体编排 | Coordination of multiple agents and tasks using explicit messages, tasks, groups, and control flow. | RFC-0005 |
| **Coordination Strategy** | 协调策略 | Implemented policy for how multi-agent work is decomposed, assigned, and synchronized. | RFC-0005 |
| **Task** | 任务 | A work unit with an explicit objective, inputs, state, and result. | RFC-0005, RFC-0015 |
| **Task Coordinator / Task Scheduler** | 任务协调器 / 任务调度器 | Component decomposing and assigning tasks vs component scheduling ready tasks under limits and policy. | RFC-0005 |
| **Task Graph / Task DAG** | 任务图 / 任务 DAG | A dependency graph among tasks vs a directed acyclic task dependency graph. | RFC-0005 |
| **Task Assignment** | 任务分配 | The binding of a task to the agent responsible for it. | RFC-0005 |
| **Message Router** | 消息路由器 | Component routing structured agent-to-agent messages to explicit targets. | RFC-0005 |
| **Join / Aggregation** | 汇合（Join） / 聚合 | Waiting for parallel task results vs merging multiple results into one result. | RFC-0005 |
| **Shared Context** | 共享上下文 | Controlled information explicitly shared among multiple agents. | RFC-0005 |
| **Bounded Autonomy** | 有界自主 | Agent autonomy bounded by tasks, budgets, permissions, and explicit control flow. | RFC-0005, RFC-0018 |
| **Workflow** | 工作流 | An executable structure describing how tasks and steps are organized and executed. | RFC-0015 |
| **Workflow Definition / Workflow Instance** | 工作流定义 / 工作流实例 | Static, versioned workflow specification vs a running or persisted instance of it. | RFC-0015 |
| **Workflow Step / Workflow Engine** | 工作流步骤 / 工作流引擎 | A step within a workflow instance vs the runtime component that advances durable instances. | RFC-0015 |
| **workflow-checkpoint** | 工作流检查点（workflow-checkpoint） | Persisted workflow state at a safe recovery boundary. | RFC-0015 |
| **Plan / Planner** | 计划 / 规划器 | Structured execution plan vs component that creates and revises plans. | RFC-0015 |
| **Durable Execution** | 持久化执行（Durable Execution） | Execution that survives crashes through durable state, checkpoints, and recovery. | RFC-0015 |
| **Activity** | 活动（Activity） | A concrete recoverable execution unit invoked by a workflow. | RFC-0015 |
| **Compensation** | 补偿 | A corrective action for a previously committed business side effect. | RFC-0015 |
| **Human-in-the-loop** | 人工介入（Human-in-the-loop） | An explicit human decision or approval step in an automated flow. | RFC-0015, RFC-0018 |

### 4.4 Tools, Execution, Security, and Isolation

Primary sources: RFC-0003, RFC-0006, RFC-0016.

| English | 中文 | Definition / 说明 | RFC |
| --- | --- | --- | --- |
| **Tool** | 工具 | A callable operation unit exposed through a standard interface; Tool describes the operation, not the full task strategy. | RFC-0016 |
| **Tool Runtime** | 工具运行时 | Runtime layer that executes and governs tools independently of specific execution backends. | RFC-0001, RFC-0003 |
| **Tool Definition / Tool Call / Tool Result** | 工具定义 / 工具调用 / 工具结果 | Schema and metadata vs structured invocation vs structured output or error. | RFC-0002, RFC-0003, RFC-0016 |
| **Tool Choice** | 工具选择 | Model request policy controlling whether and how tools may be called. | RFC-0002 |
| **Tool Registry** | 工具注册表 | Registry of available tool definitions. | RFC-0003 |
| **Tool Execution Pipeline** | 工具执行管线 | The runtime pipeline applying validation, authorization, approval, sandbox, retry, and output handling to tool execution. | RFC-0001, RFC-0006 |
| **Tool Permission** | 工具权限 | Declarative authorization requirements attached to a tool. | RFC-0006 |
| **Permission** | 权限 | An allowed operation or access granted by authorization and policy. | RFC-0006, RFC-0017 |
| **Approval** | 审批 | An explicit authorization decision by a principal with authority for a specific request; it does not create a permanent permission. | RFC-0018 |
| **Approval Policy** | 审批策略 | Rules deciding when an action requires approval and what happens when no approval is available. | RFC-0006, RFC-0018 |
| **Risk Level** | 风险等级 | Classification used to gate autonomy, approval, and execution controls. | RFC-0018 |
| **Side Effect** | 副作用 | A mutation of external state caused by an operation. | RFC-0006, RFC-0009 |
| **Security Manager** | 安全管理器 | Component enforcing identity, capability, policy, and execution security decisions. | RFC-0006 |
| **Threat Model** | 威胁模型 | Structured description of protected assets, threat actors, scenarios, and security boundaries. | RFC-0006 |
| **Security Boundary** | 安全边界 | A boundary enforced by OS, process, or isolation mechanisms rather than Lisp packages or dynamic bindings. | RFC-0006 |
| **Default Deny / Least Privilege** | 默认拒绝 / 最小权限 | Deny unless explicitly authorized vs grant only what the current task requires. | RFC-0006, RFC-0017 |
| **Fail Closed** | 失败关闭（Fail Closed） | Deny or stop safely when security, authorization, or policy state cannot be verified. | RFC-0018 |
| **Capability** | 能力（Capability） | An authorized, scoped, non-forgeable credential or grant expressing allowed operations; distinguish from Permission and from Skill/Tool. | RFC-0006, RFC-0016, RFC-0017 |
| **Capability Scope** | 能力作用域 | The resource, action, time, and tenant limits bound to a capability. | RFC-0006 |
| **Capability-based Security** | 基于能力的安全 | Security model in which possession of a valid scoped capability authorizes an operation. | RFC-0006 |
| **Execution Service** | 执行服务 | Control interface that validates and dispatches execution requests. | RFC-0006 |
| **Execution Backend** | 执行后端 | Concrete isolation and execution implementation, such as a local process, container, or worker. | RFC-0006 |
| **Execution Request / Execution Result** | 执行请求 / 执行结果 | Structured request to execute an operation vs its structured outcome and side-effect metadata. | RFC-0006 |
| **Execution Session** | 执行会话 | Persistent handle and state for an execution environment. | RFC-0006 |
| **Execution Profile** | 执行配置（Execution Profile） | Declarative statement of the security and isolation attributes of an execution environment. | RFC-0006 |
| **Isolation Level** | 隔离级别 | The degree of isolation provided by an execution profile or backend. | RFC-0006 |
| **Indeterminate Execution** | 不确定执行（Indeterminate Execution） | An execution whose external side effect cannot be confirmed; it requires reconciliation rather than blind retry. | RFC-0006, RFC-0009 |
| **Idempotency** | 幂等性 | The property that repeating an operation does not create additional side effects. | RFC-0009 |
| **Workspace / Host Filesystem** | 工作区 / 主机文件系统 | The configured tool and execution root vs filesystem outside the isolated execution boundary. | RFC-0006 |
| **Secret** | Secret（密钥/秘密） | Sensitive credential or value that must not be exposed to models, logs, or diagnostics. | RFC-0006, RFC-0011 |

### 4.5 Memory, Persistence, Image Lifecycle, and Recovery

Primary sources: RFC-0007, RFC-0009, RFC-0010.

| English | 中文 | Definition / 说明 | RFC |
| --- | --- | --- | --- |
| **Memory System** | 记忆系统 | Subsystem that stores, retrieves, updates, compresses, and governs agent memory. | RFC-0007 |
| **Memory Record / Memory Item** | 记忆记录 / 记忆项 | Base durable memory object with type, scope, provenance, and permissions vs an individual retrievable memory item. | RFC-0007 |
| **Memory Scope** | 记忆作用域 | The ownership and access boundary of memory, such as Tenant, Agent, Session, Task, or Project. | RFC-0007 |
| **Memory Provenance** | 记忆来源（Provenance） | Origin, transformations, validation, and trust history of a memory item. | RFC-0007 |
| **memory-fact / memory-summary / Embedding Reference** | 记忆事实（memory-fact） / 记忆摘要（memory-summary） / 嵌入引用 | Structured proposition with confidence and validity vs condensed summary vs reference to a stored embedding vector. | RFC-0007 |
| **Working Memory** | 工作记忆 | Short-term memory used within an active task or session. | RFC-0007 |
| **Episodic Memory** | 情景记忆 | Memory of interaction or task episodes and their sequence of events. | RFC-0007 |
| **Semantic Memory** | 语义记忆 | Long-term generalized facts and knowledge. | RFC-0007 |
| **Procedural Memory** | 程序记忆 | Knowledge of how to perform procedures, tools, or workflows. | RFC-0007 |
| **Episode / Episode Event** | 情节（Episode） / 情节事件 | A recorded task or interaction episode vs a structured event within it. | RFC-0007 |
| **Knowledge Graph** | 知识图谱 | A graph of entities and typed relations representing structured knowledge. | RFC-0007 |
| **Entity / Relation** | 实体 / 关系 | A node in the knowledge graph vs a typed edge between entities or resources. | RFC-0007 |
| **Retrieval / Reranking** | 检索 / 重排 | Querying memory for relevant items via vector, keyword, or hybrid methods vs re-scoring retrieved candidates. | RFC-0007 |
| **Consolidation / Forgetting** | 整合 / 遗忘 | Combining and updating memories into consistent knowledge vs controlled expiry or removal of memory. | RFC-0007 |
| **Persistence** | 持久化 | Durable storage of state that survives a process or Lisp Image restart. | RFC-0009 |
| **Persistent Entity / Source of Truth** | 持久化实体 / 权威数据源 | An entity with stable identity and durable state vs the authoritative store for a given state. | RFC-0009 |
| **Consistency Model** | 一致性模型 | Guarantees about ordering, visibility, and durability of state changes. | RFC-0009 |
| **Event Sourcing** | 事件溯源（Event Sourcing） | Deriving state from an ordered event history; RFC-0009 uses a hybrid model rather than full event sourcing for every entity. | RFC-0009 |
| **Event Log** | 事件日志 | An append-only ordered record of committed facts, distinct from the Event Bus. | RFC-0009 |
| **Event Payload Versioning / Upcaster** | 事件载荷版本化 / 事件升级器 | Versioned event payload schemas vs a component that transforms old payloads on read or projection. | RFC-0009 |
| **Transactional Outbox / Inbox** | 事务性 Outbox / Inbox（收件箱） | Reliable event publication via transactionally written outbox rows vs durable consumer records for deduplication. | RFC-0009 |
| **Optimistic Concurrency** | 乐观并发控制 | Concurrency control using version checks instead of long-held locks. | RFC-0009 |
| **Idempotency Key** | 幂等键 | A scoped key that makes repeated requests or deliveries safe. | RFC-0009 |
| **Snapshot / Projection / Replay** | 快照 / 投影 / 重放 | Persisted state copy vs read model derived from events or state vs re-processing recorded events to reproduce results. | RFC-0009 |
| **Checkpoint** | 检查点 | A durable snapshot at a recovery boundary containing execution state and provenance. | RFC-0009, RFC-0015 |
| **Recovery Manager** | 恢复管理器 | Component that scans, decides, and executes recovery for unfinished work after restart. | RFC-0009 |
| **Reconciliation** | 核对（Reconciliation） | Determining the real status of uncertain external side effects; required for indeterminate execution. | RFC-0009 |
| **Image Manager / Image Bootstrap** | 镜像管理器 / 镜像启动引导 | Component managing Lisp Image lifecycle vs controlled runtime initialization after image start. | RFC-0010 |
| **Development Session** | 开发会话 | A REPL or workbench session bound to an image, project, and workspace context. | RFC-0010, RFC-0013 |

### 4.6 Observability, Testing, Deployment, and Workbench

Primary sources: RFC-0011, RFC-0012, RFC-0013, RFC-0014.

| English | 中文 | Definition / 说明 | RFC |
| --- | --- | --- | --- |
| **Observability** | 可观测性 | The capability to understand agent and runtime behavior through traces, metrics, logs, evidence, and cost accounting. | RFC-0011 |
| **Observability Context** | 可观测性上下文 | Telemetry context correlating a trace, spans, agent run, and runtime. | RFC-0011 |
| **Trace** | Trace（追踪记录） | An end-to-end logical execution record composed of spans; use 追踪 for the tracing activity and keep `Trace` for the data object when precision matters. | RFC-0011 |
| **Span** | Span（跨度） | One timed operation or interval within a trace. | RFC-0011 |
| **Trace Context** | 追踪上下文 | Propagated trace, span, correlation, and causation identifiers connecting operations. | RFC-0011 |
| **Metrics / Logs** | 指标 / 日志 | Aggregated numeric measurements vs timestamped structured diagnostic records. | RFC-0011 |
| **Telemetry** | 遥测 | Collected traces, metrics, logs, events, and evidence from runtime execution. | RFC-0011 |
| **Instrumentation** | 埋点（Instrumentation） | The set of instrumentation points and APIs that emit telemetry from components. | RFC-0011 |
| **Decision Evidence / Execution Provenance** | 决策证据 / 执行溯源（Execution Provenance） | Auditable records explaining why a decision was made and how an execution result was produced. | RFC-0011 |
| **Provenance Record / Evidence Graph** | 溯源记录 / 证据图 | A structured provenance record vs a directed dependency graph connecting evidence. | RFC-0011 |
| **Evaluation / Agent Quality** | 评估（Evaluation） / 智能体质量 | Quality evaluation process vs measurable quality attributes of agent behavior and outputs. | RFC-0011, RFC-0014 |
| **Quality Gate** | 质量门禁 | Automated rule set that blocks or allows promotion based on test, evaluation, and reliability results. | RFC-0014 |
| **Regression Detection** | 回归检测 | Detecting quality or behavior degradation after a definition, prompt, tool, or model change. | RFC-0011, RFC-0014 |
| **Cardinality Control** | 基数控制 | Bounding label combinations on metrics to keep telemetry manageable. | RFC-0011 |
| **Cost Model / Cost Record / Cost Attribution** | 成本模型 / 成本记录 / 成本归集 | The calculation model vs a recorded cost entry vs assigning cost to a run, agent, or resource. | RFC-0011 |
| **Deployment / Operations / High Availability** | 部署 / 运维 / 高可用 | Production deployment, operation, and fault-tolerant availability concerns. | RFC-0012 |
| **Control Plane / Execution Plane** | 控制平面 / 执行平面 | Decision, authorization, scheduling, and lifecycle layer vs controlled execution layer. | RFC-0012 |
| **Failure Domain** | 故障域 | A bounded region whose failure should be isolated and independently monitored. | RFC-0012 |
| **Topology** | 拓扑 | A defined deployment arrangement of runtime, workers, and infrastructure components, such as Topology A-D. | RFC-0012 |
| **Build Pipeline / Build Manifest / Image Artifact** | 构建流水线 / 构建清单 / 镜像制品 | Reproducible build process, its metadata, and the resulting deployable image artifact. | RFC-0012 |
| **Artifact Integrity / Process Supervision** | 制品完整性 / 进程监督 | Verification that an artifact is intact vs supervision and restart policy for runtime processes. | RFC-0012 |
| **Runtime Lease / Fencing Token** | 运行时租约 / 栅栏令牌（Fencing Token） | Exclusive ownership lease with an epoch token used to reject stale owners and writes. | RFC-0012 |
| **Readiness / Liveness / Graceful Shutdown** | 就绪 / 存活 / 优雅关闭 | Health states and controlled shutdown that drains and releases resources safely. | RFC-0012 |
| **Rollback** | 回滚 | Restoring a previous image, definition, or policy while accounting for already-committed side effects. | RFC-0010, RFC-0012 |
| **Workbench / Development Workbench** | 工作台 / 智能体开发工作台 | Unified development console providing REPL, inspection, debugging, replay, and evaluation tools. | RFC-0013 |
| **Agent Inspector / Trace Explorer** | Agent 检查器 / Trace 浏览器 | Structured inspection of agent objects and state vs browsing complete execution traces. | RFC-0013 |
| **Replay Is Not Re-execution** | 重放不等于重新执行 | Replay reuses recorded data; it does not automatically repeat external side effects. | RFC-0013 |
| **Test Case / Test Suite / Test Run / Test Result** | 测试用例 / 测试套件 / 测试运行 / 测试结果 | Core testing objects with explicit lifecycle, status, and structured results. | RFC-0014 |
| **Fixture / Contract / Simulation** | 夹具（Fixture） / 契约（Contract） / 仿真（Simulation） | Test setup data/environment vs interface contract tests vs controlled simulated environments. | RFC-0014 |
| **Fault Injection / Fault Scenario** | 故障注入 / 故障场景 | Deliberately introducing faults vs a defined scenario describing the injected fault and expected recovery. | RFC-0014 |
| **Reliability Engineering / Reproducibility** | 可靠性工程 / 可复现性 | Engineering discipline for validating recovery and reliability vs ability to repeat a test or run with recorded inputs. | RFC-0014 |

### 4.7 Identity, Trust, and Governance

Primary sources: RFC-0016, RFC-0017, RFC-0018.

| English | 中文 | Definition / 说明 | RFC |
| --- | --- | --- | --- |
| **Skill** | 技能 | Reusable task knowledge and behavior guidance describing how to accomplish a class of tasks; not the same as a Tool. | RFC-0016 |
| **Skill Package / Capability Bundle** | 技能包 / 能力束 | An installable, versioned skill distribution unit vs a composed, verified capability set. | RFC-0016 |
| **Tool Provider** | 工具提供方 | A local module, plugin, or remote service that implements Tool definitions. | RFC-0016 |
| **Marketplace** | 市场（Marketplace） | Discovery, publication, installation, update, and distribution mechanism for capabilities. | RFC-0016 |
| **Tool Discovery / Capability Selection** | 工具发现 / 能力选择 | Finding available tools vs selecting suitable skills/tools for a task context. | RFC-0016 |
| **Identity** | 身份 | A record uniquely identifying an entity; identity alone grants no permission. | RFC-0017 |
| **Principal** | 主体（Principal） | A security subject recognized by the authorization system and participating in decisions. | RFC-0017 |
| **Subject / Actor** | 请求主体 / 执行主体 | The Principal on whose behalf a request is made vs the Principal directly performing an operation; they may differ. | RFC-0017 |
| **Delegator / Delegate** | 委派方 / 被委派方 | The party granting delegated authority vs the party receiving it. | RFC-0017 |
| **Resource** | 资源 | An object or data item protected by identity, authorization, and tenant policies. | RFC-0017 |
| **Tenant / Tenant Isolation** | 租户 / 租户隔离 | A top-level logical security boundary vs default separation between tenants. | RFC-0017 |
| **Identity Provider / Identity Registry** | 身份提供方 / 身份注册表 | External or local issuer of identity credentials vs registry of known identities. | RFC-0017 |
| **Authentication** | 身份验证（Authentication） | Verifying a principal's credential or identity; distinct from Authorization. | RFC-0017 |
| **Authorization** | 授权（Authorization） | Deciding whether a principal may perform a specific operation. | RFC-0017 |
| **Authorization Engine / Trust Engine** | 授权引擎 / 信任引擎 | Component making authorization decisions vs component evaluating identity, provenance, history, and risk trust. | RFC-0017 |
| **Trust / Trust Level** | 信任 / 信任等级 | A contextual judgment about a subject, issuer, package, service, or environment vs its scoped trust rating. | RFC-0017 |
| **Capability Manager / Delegation Manager** | 能力管理器 / 委派管理器 | Components issuing, verifying, and revoking capabilities vs managing scoped delegation relationships. | RFC-0017 |
| **Impersonation / Federation** | 身份冒充（Impersonation） / 联合（Federation） | Acting as another principal with explicit authority vs cross-domain trust and identity federation. | RFC-0017 |
| **Revocation** | 撤销 | Invalidating an identity, capability, trust relationship, or delegation; must be enforceable. | RFC-0017 |
| **Governance** | 治理（Governance） | Unified management of behavior boundaries, authorization rules, risk tolerance, approval requirements, and production operation. | RFC-0018 |
| **Governance Plane** | 治理平面 | The layer above Identity and Trust Plane that manages policy, risk, oversight, approvals, and emergency control. | RFC-0018 |
| **Policy** | 策略（Policy） | A verifiable, versioned, auditable set of allow, deny, or constrained rules. | RFC-0018 |
| **Policy Lifecycle** | 策略生命周期 | Creation, validation, testing, approval, rollout, monitoring, rollback, and retirement of policies. | RFC-0018 |
| **Risk / Risk Classification** | 风险 / 风险分类 | Potential harm and likelihood in context vs classifying operations by risk dimensions and levels. | RFC-0018 |
| **Behavior Boundary / Autonomy Profile** | 行为边界 / 自主配置档 | The explicit range of autonomous action vs a reusable configuration of risk and oversight requirements. | RFC-0018 |
| **Human Oversight** | 人工监督 | Human ability to supervise, approve, restrict, pause, and intervene in agent behavior. | RFC-0018 |
| **Approval Workflow** | 审批工作流 | Structured flow for single, multi-person, or separation-of-duties approval decisions. | RFC-0018 |
| **Immutable Approval Context** | 不可变审批上下文 | The exact request, parameters, resources, risk assessment, and policy version bound to an approval. | RFC-0018 |
| **Separation of Duties** | 职责分离 | Requiring different principals for policy creation, approval, publication, and audit. | RFC-0018 |
| **Emergency Control** | 紧急控制 | Pause, revoke, freeze, or enable emergency deny policy for affected agents, workflows, or systems. | RFC-0018 |
| **Governance Audit** | 治理审计 | Auditable record of governance decisions, approvals, policy changes, and accountability chains. | RFC-0018 |
| **Production Governance** | 生产治理 | Continuous governance of agents, policies, tools, workflows, and execution in production. | RFC-0018 |

## 5. Maintenance / 维护规则

- New RFC terms should be added here first when they recur across more than one RFC or affect cross-RFC interfaces.
- When an RFC changes a term, update the English and Chinese RFCs and this glossary in the same change.
- Preserve the `RFC-NNNN` references in glossary rows; they identify the primary defining specification, not every mention.

