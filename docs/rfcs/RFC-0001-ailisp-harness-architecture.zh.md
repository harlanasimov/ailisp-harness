# AILisp Harness 架构 RFC v0.1

**标题：** AILisp Harness —— 架构与运行时规范  
**RFC：** 0001  
**版本：** 0.1.0  
**状态：** Proposed（提案中）  
**日期：** 2026-12-22  
**语言：** Common Lisp  
**主要实现：** SBCL  
**架构：** Lisp 原生模块化单体（Lisp-native Modular Monolith）  
**类别：** 软件架构 / Agent 运行时（Agent Runtime）  
**目标：** 长期个人 Agent 计算环境

---

# 1. 摘要

AILisp Harness 是一个以 Lisp 为原生语言、可扩展的多智能体（multi-agent）计算环境，主要使用 Common Lisp 实现。

其目标是提供统一的运行时，用于构建、运行、扩展和演进个人 AI Agent 系统。

该平台支持：

- 多种 LLM 提供方与模型路由。
- 多个自主 Agent 与多 Agent 编排。
- 可扩展的 Tool（工具）、Skill（技能）、Plugin（插件）与 Workflow（工作流）。
- 多种执行环境，包括本地进程、容器、浏览器和远程工作节点（remote worker）。
- 持久化记忆、上下文工程（context engineering）与知识管理。
- 运行时自省（runtime introspection）、实时编程（live programming）与受控热更新。
- 与外部 Agent 生态系统和协议的互操作性。

AILisp Harness 的架构灵感来自：

- Cordis：运行时上下文（Runtime Context）、服务注入、类型化事件、生命周期管理与 Effect（效果/副作用）。
- Claude Code：Agent 循环（Agent Loop）、Hooks、Skills、子 Agent、上下文工程与权限管理。
- OpenAI Codex：插件打包、技能分发与可扩展工具生态。
- 现代 Agent 互操作性：MCP、ACP、JSON-RPC 与外部执行环境。

其首要架构特色在于使用 Common Lisp 作为运行时、Agent 对象系统、插件系统以及领域特定语言（DSL）的原生语言。

Common Lisp 的各项能力被视为架构原语（architectural primitive），而非实现细节：

- CLOS：用于可扩展的运行时对象。
- 泛型函数（Generic Functions）：用于多态分派。
- 宏（Macros）：用于声明式 DSL。
- 条件与重启（Conditions and Restarts）：用于可恢复执行。
- MOP：用于受控的运行时自省与扩展。
- REPL：用于交互式开发。
- ASDF：用于模块化系统构建。
- Lisp 镜像（Lisp Image）：用于长期运行的交互式计算环境。

该项目旨在从模块化的单进程运行时演进为分布式 Agent 计算环境，而无需对其核心对象模型进行根本性变更。

---

# 2. 目标与非目标

## 2.1 目标

AILisp Harness 必须提供以下能力。

### G1. 运行时可扩展性

运行时必须支持动态注册、初始化、启动、停止和卸载插件。

插件必须能够提供服务、工具、事件处理器、Agent、技能和执行后端。

### G2. 模型独立性

Agent 实现不得直接依赖单个 LLM 提供方的 API。

所有模型交互都必须通过经过归一化的模型网关（Model Gateway）。

### G3. Agent 独立性

Agent 定义必须独立于其执行实例。

Agent 定义描述身份、配置、能力和策略。Agent 实例（Agent Instance）表示具体的执行上下文。

### G4. 多 Agent 编排

系统必须支持任务委派、消息传递、并发执行、分层编排和共享任务状态。

### G5. 执行环境独立性

工具运行时（Tool Runtime）必须独立于具体的执行后端。

同一套 Tool 抽象可以使用本地 Lisp 函数、外部进程、容器或远程服务实现。

### G6. 长期持久化

重要的执行状态必须能够在进程终止后恢复。

持久化任务状态、Agent 状态、会话、记忆和执行历史不得仅依赖 Lisp 镜像内存。

### G7. 安全与治理

平台必须提供：

- 基于能力的授权（capability-based authorization）。
- 工具执行策略。
- 人工审批。
- 密钥（Secret）管理。
- 执行隔离。
- 审计日志。
- 资源预算。

### G8. Lisp 原生编程

系统应当提供声明式 Lisp DSL，用于定义：

- 插件。
- Agent。
- 工具。
- 技能。
- 工作流。
- 策略。
- 运行时配置档（Runtime Profile）。

### G9. 生态系统互操作性

平台应当支持 MCP、ACP、外部 Skill 以及兼容的插件包格式。

### G10. 增量演进

架构必须允许各模块独立实现、替换和升级。

## 2.2 非目标

以下内容明确不属于 v0.1 的范围：

1. 实现操作系统内核。
2. 实现 LLM 或训练基础模型。
3. 实现 GPU 推理引擎。
4. 实现浏览器引擎。
5. 实现完整的分布式数据库。
6. 实现新的编程语言。
7. 提供不受限制的自主代码修改。
8. 要求所有插件都用 Common Lisp 编写。
9. 要求所有执行任务都在 Lisp 镜像内运行。
10. 在初始版本中实现完全分布式的 Agent 集群。

系统将在适当之处复用成熟的外部基础设施。

---

# 3. 架构原则

## 3.1 Lisp 原生优先

Common Lisp 是主要的实现语言和扩展语言。

在 CLOS、泛型函数、宏、条件和重启能够提供实质性架构价值之处，系统应当使用它们。

不得仅为模仿其他编程语言的架构而引入不必要的抽象层。

## 3.2 运行时优先

运行时内核（Runtime Kernel）必须独立于具体的 Agent 应用。

Agent 应用是运行时服务的消费者，不属于内核的一部分。

## 3.3 模块化单体优先

初始架构必须是模块化单体（Modular Monolith）。

内部组件通过以下方式通信：

- CLOS 对象。
- 泛型函数。
- 运行时上下文。
- 事件总线（Event Bus）。
- 显式接口。

外部进程通信使用已定义的协议。

除非存在明确的运维需求，否则不应将模块拆分为网络服务。

## 3.4 显式生命周期

每个拥有资源的组件都必须具备显式生命周期。

资源创建时必须建立相应的清理机制。

## 3.5 显式依赖管理

依赖必须在组件初始化之前声明并解析。

除非未来 RFC 明确定义了受支持的循环解析机制，否则必须拒绝循环依赖。

## 3.6 显式执行边界

不得仅因实现语言支持动态加载，就让不受信任的代码在受信任的运行时内执行。

原生 Lisp 插件属于受信任代码扩展。

不受信任的代码或第三方代码必须使用隔离的执行后端。

## 3.7 持久化状态不是运行时状态

运行时对象与持久化领域状态必须分离。

CLOS 实例可以包含瞬态运行状态，但持久状态必须通过显式持久化接口表示。

## 3.8 向后兼容性

公共内核 API 必须进行版本管理。

破坏性变更必须记录在文档中。

实验性接口必须明确标记。

---

# 4. 高层架构

## 4.1 逻辑架构

```text
+------------------------------------------------------------+
|                     User Interfaces                        |
|                                                            |
|       REPL | CLI | TUI | Web UI | HTTP API | ACP           |
+------------------------------------------------------------+
                            |
+------------------------------------------------------------+
|                  Agent Applications                        |
|                                                            |
| Research | Coding | Personal Assistant | Quant | Knowledge |
+------------------------------------------------------------+
                            |
+------------------------------------------------------------+
|                 Multi-Agent Orchestrator                   |
|                                                            |
| Scheduler | Delegation | Message Bus | Budget Manager      |
+------------------------------------------------------------+
                            |
+------------------------------------------------------------+
|                    Agent Runtime                           |
|                                                            |
| Agent Loop | Context | Memory | Skills | Tools | Hooks     |
+------------------------------------------------------------+
                            |
+------------------------------------------------------------+
|                 Plugin & Service Runtime                   |
|                                                            |
| Plugin Manager | DI | Events | Effects | Lifecycle         |
+------------------------------------------------------------+
                            |
+------------------------------------------------------------+
|                 Integration & Execution                    |
|                                                            |
| Model Gateway | MCP | ACP | Shell | Browser | Workers      |
+------------------------------------------------------------+
                            |
+------------------------------------------------------------+
|                  Common Lisp Runtime                       |
|                                                            |
| SBCL | CLOS | MOP | Conditions | Threads | ASDF | REPL      |
+------------------------------------------------------------+

Cross-cutting Infrastructure:

Security | Persistence | Observability | Configuration
Resource Governance | Audit | Serialization
```

## 4.2 架构分层

### 第 1 层：Lisp 运行时

职责：

- Lisp 实现。
- 对象系统。
- 线程管理。
- 系统加载。
- 条件与重启。
- 交互式开发。

### 第 2 层：运行时内核

职责：

- 运行时上下文。
- 服务容器。
- 事件总线。
- 插件生命周期。
- Effect 管理。
- 依赖解析。
- 运行时自省。

### 第 3 层：Agent 基础设施

职责：

- 模型网关。
- 工具注册表。
- 技能。
- Agent 循环。
- 上下文工程。
- Agent 状态。

### 第 4 层：编排

职责：

- 任务调度。
- Agent 委派。
- 消息传递。
- 并行执行。
- 预算管理。

### 第 5 层：执行织网（Execution Fabric）

职责：

- 本地执行。
- 进程执行。
- 容器执行。
- 浏览器执行。
- 远程执行。
- GPU 工作节点。

### 第 6 层：应用

职责：

- 个人助理。
- 编程 Agent。
- 研究 Agent。
- 量化 Agent。
- 知识 Agent。
- 自定义 Agent 应用。

---

# 5. 运行时内核规范

运行时内核是最重要的基础组件。

它必须能够独立于 LLM 和 Agent 子系统使用。

## 5.1 内核模块

```text
kernel/
├── context.lisp
├── services.lisp
├── lifecycle.lisp
├── events.lisp
├── effects.lisp
├── conditions.lisp
├── dependencies.lisp
├── configuration.lisp
├── registry.lisp
└── introspection.lisp
```

## 5.2 运行时上下文

运行时上下文是所有由运行时管理的资源的根容器。

它提供：

- 服务注册表。
- 插件注册表。
- 事件总线。
- Effect 注册表。
- 运行时配置。
- 生命周期状态。
- 运行时元数据。

### CLOS 定义

```lisp
(defclass runtime-context ()
  ((id
    :initarg :id
    :reader context-id)

   (services
    :initform (make-hash-table :test #'equal)
    :reader context-services)

   (plugins
    :initform (make-hash-table :test #'equal)
    :reader context-plugins)

   (event-bus
    :initarg :event-bus
    :accessor context-event-bus)

   (effect-registry
    :initarg :effect-registry
    :accessor context-effect-registry)

   (configuration
    :initarg :configuration
    :accessor context-configuration)

   (state
    :initform :created
    :accessor context-state)

   (lock
    :initform (bt:make-lock "runtime-context")
    :reader context-lock)))
```

### 内核 API

```lisp
(defgeneric initialize-context (context))

(defgeneric start-context (context))

(defgeneric stop-context (context))

(defgeneric dispose-context (context))

(defgeneric context-state-of (context))

(defgeneric context-lookup (context key))
```

公共便捷函数：

```lisp
(make-runtime-context &key id configuration)

(start-runtime context)

(stop-runtime context)

(dispose-runtime context)

(current-runtime)

(with-runtime (context) &body body)
```

### 动态运行时绑定

内核可以暴露：

```lisp
(defvar *runtime-context* nil)
```

不得假定动态绑定会自动跨线程或跨进程传播。

后台任务必须显式捕获并恢复所需的运行时上下文。

## 5.3 服务容器

服务是具名的运行时依赖。

### API

```lisp
(register-service context name service
                  &key replace-p metadata)

(resolve-service context name)

(find-service context name)

(unregister-service context name)

(list-services context)
```

### 泛型函数

```lisp
(defgeneric service-start (service context))

(defgeneric service-stop (service context))

(defgeneric service-health (service context))
```

### 要求

1. 服务名称在同一个运行时上下文内必须唯一。
2. 除非显式授权替换，否则重复注册必须失败。
3. 服务解析必须返回已注册的对象。
4. 必须验证服务依赖。
5. 服务替换不得静默地使活跃消费者失效。
6. 服务必须声明生命周期所有权。
7. 服务清理必须幂等。

## 5.4 依赖注入

内核必须支持显式依赖注入（Dependency Injection）。

服务可以声明依赖：

```lisp
(defclass market-data-service ()
  ((database
    :initarg :database
    :reader market-database)

   (http-client
    :initarg :http-client
    :reader market-http-client)))
```

插件可以声明：

```lisp
(:depends-on
  :database
  :http-client)
```

依赖解析器必须：

1. 构建依赖图。
2. 检测缺失依赖。
3. 检测循环。
4. 计算初始化顺序。
5. 计算逆序关闭顺序。
6. 拒绝未解析的强制依赖。

可选依赖可以单独声明。

## 5.5 Effect 管理

Effect 表示必须清理的资源或副作用。

示例：

- 事件订阅。
- 后台任务。
- 文件监视器。
- 网络连接。
- 服务注册。
- 工具注册。

### CLOS 定义

```lisp
(defclass runtime-effect ()
  ((id
    :initarg :id
    :reader effect-id)

   (owner
    :initarg :owner
    :reader effect-owner)

   (cleanup
    :initarg :cleanup
    :reader effect-cleanup)

   (state
    :initform :active
    :accessor effect-state)))
```

### API

```lisp
(register-effect context owner cleanup-function)

(dispose-effect context effect-id)

(dispose-effects context owner)

(list-effects context owner)
```

要求：

- 清理必须幂等。
- 清理应当按注册的逆序执行。
- 清理失败必须记录。
- 单次清理失败不得阻止无关的清理操作。
- Effect 必须具有可识别的所有者。

---

# 6. 插件架构

## 6.1 插件定义

Plugin 是由运行时管理的扩展包。

它可以提供：

- 服务。
- 工具。
- Agent。
- 技能。
- 事件处理器。
- 模型提供方。
- 执行后端。
- 工作流组件。
- UI 扩展。

### 基类

```lisp
(defclass harness-plugin ()
  ((id
    :initarg :id
    :reader plugin-id)

   (name
    :initarg :name
    :reader plugin-name)

   (version
    :initarg :version
    :reader plugin-version)

   (dependencies
    :initarg :dependencies
    :initform nil
    :reader plugin-dependencies)

   (capabilities
    :initarg :capabilities
    :initform nil
    :reader plugin-capabilities)

   (state
    :initform :discovered
    :accessor plugin-state)

   (context
    :accessor plugin-context)

   (effects
    :initform nil
    :accessor plugin-effects)))
```

## 6.2 插件生命周期泛型函数

```lisp
(defgeneric plugin-resolve (plugin context))

(defgeneric plugin-install (plugin context))

(defgeneric plugin-initialize (plugin context))

(defgeneric plugin-start (plugin context))

(defgeneric plugin-stop (plugin context))

(defgeneric plugin-dispose (plugin context))

(defgeneric plugin-health (plugin context))
```

所有生命周期方法必须能够安全处理重复调用，或者显式拒绝无效的重复状态转换。

## 6.3 插件协议

插件必须实现生命周期协议。

```text
DISCOVERED
    |
    v
RESOLVED
    |
    v
INSTALLED
    |
    v
INITIALIZED
    |
    v
STARTED
    |
    v
STOPPING
    |
    v
STOPPED
    |
    v
DISPOSED
```

失败状态转换：

```text
RESOLVED
    |
    v
INSTALLING
    |
    +------> FAILED
    |
    v
INITIALIZED
    |
    +------> FAILED
    |
    v
STARTED
    |
    +------> FAILED
```

安装失败时必须触发对已成功获取资源的回滚。

关闭失败不得阻止其余清理操作。

## 6.4 插件包格式

推荐的包结构：

```text
example-plugin/
├── plugin.json
├── example-plugin.asd
├── src/
│   ├── package.lisp
│   ├── plugin.lisp
│   ├── services.lisp
│   └── tools.lisp
├── skills/
├── agents/
├── workflows/
├── hooks/
├── mcp/
├── resources/
└── README.md
```

### 清单（Manifest）

```json
{
  "name": "example-plugin",
  "version": "0.1.0",
  "description": "Example AILisp Harness plugin",
  "runtime": {
    "type": "common-lisp",
    "system": "example-plugin"
  },
  "dependencies": [
    {
      "name": "ailisp-harness-core",
      "version": ">=0.1.0"
    }
  ],
  "capabilities": [
    "tools",
    "skills"
  ],
  "permissions": [
    "filesystem.read"
  ],
  "entrypoint": "EXAMPLE-PLUGIN:MAKE-PLUGIN"
}
```

### 插件兼容性

插件兼容性必须从三个相互独立的维度进行评估：

1. 清单兼容性。
2. 能力兼容性。
3. 运行时兼容性。

可以导入外部插件格式，但不保证能够复现其原始执行环境。

## 6.5 插件隔离

定义了两种插件执行类别。

### 原生插件

在受信任的 Lisp 镜像内运行。

要求：

- 显式信任。
- 版本兼容性。
- 依赖验证。
- 生命周期所有权。
- Effect 清理。

### 外部插件

在受信任的 Lisp 镜像之外运行。

可能的环境：

- Python。
- Node.js。
- Rust。
- Go。
- MCP 服务器。
- 容器。
- 远程进程。

外部插件必须通过已定义的协议适配器进行通信。

---

# 7. 生命周期状态机

## 7.1 运行时生命周期

```text
CREATED
   |
   v
INITIALIZING
   |
   v
READY
   |
   v
STARTING
   |
   v
RUNNING
   |
   v
STOPPING
   |
   v
STOPPED
   |
   v
DISPOSED
```

失败状态：

```text
INITIALIZING / STARTING
           |
           v
         FAILED
           |
           v
        CLEANUP
           |
           v
        STOPPED
```

运行时不变量：

1. 初始化成功之前，不得将服务暴露为就绪状态。
2. 关闭开始后必须拒绝新任务，明确允许的清理任务除外。
3. 释放资源之前应当排空活跃任务。
4. 释放操作必须幂等。
5. 已释放的运行时不得重新启动。

## 7.2 Agent 生命周期

```text
CREATED
   |
   v
READY
   |
   v
RUNNING
   |
   +------> WAITING
   |
   +------> WAITING_APPROVAL
   |
   +------> RECOVERING
   |
   v
COMPLETED
```

终止状态备选：

```text
FAILED
CANCELLED
TIMED_OUT
```

Agent 状态与 Task（任务）状态必须分离。

在其生命周期内，Agent 可以执行多个任务，但须遵守并发策略。

不得将 Agent 定义与 Agent 执行实例混为一谈。

## 7.3 任务生命周期

```text
PENDING
   |
   v
QUEUED
   |
   v
ASSIGNED
   |
   v
RUNNING
   |
   +------> WAITING
   |
   +------> WAITING_APPROVAL
   |
   +------> RECOVERING
   |
   v
COMPLETED
```

备选终止状态：

```text
FAILED
CANCELLED
TIMED_OUT
```

每个 Task 必须包含：

- 唯一 ID。
- 父任务 ID（如适用）。
- 被分配的 Agent ID。
- 创建时间戳。
- 截止时间。
- 预算。
- 执行状态。
- 结果引用。
- 错误信息。
- 关联 ID（Correlation ID）。

---

# 8. 事件系统规范

## 8.1 事件架构

事件系统在运行时组件之间提供解耦通信。

它支持：

1. 同步事件。
2. 异步事件。
3. 串行事件处理器。
4. 并行事件处理器。
5. 瀑布式中介件（waterfall middleware）。
6. 决策事件。
7. 生命周期事件。

## 8.2 事件对象

```lisp
(defclass harness-event ()
  ((id
    :initarg :id
    :reader event-id)

   (name
    :initarg :name
    :reader event-name)

   (payload
    :initarg :payload
    :reader event-payload)

   (timestamp
    :initarg :timestamp
    :reader event-timestamp)

   (correlation-id
    :initarg :correlation-id
    :reader event-correlation-id)

   (metadata
    :initarg :metadata
    :initform nil
    :reader event-metadata)))
```

## 8.3 事件总线 API

```lisp
(defgeneric subscribe-event
    (bus event-name handler
     &key priority once owner))

(defgeneric unsubscribe-event
    (bus subscription-id))

(defgeneric publish-event
    (bus event))

(defgeneric publish-event-async
    (bus event))

(defgeneric list-subscriptions
    (bus event-name))
```

## 8.4 事件处理器语义

事件处理器必须按照确定性的排序策略执行。

默认顺序：

1. 优先级较高者优先。
2. 注册顺序作为并列时的决胜条件。

除非事件显式定义了可变语义，否则处理器不得修改原始事件负载。

默认情况下，事件应当是不可变的。

## 8.5 错误处理

处理器失败必须被独立记录。

事件总线必须支持可配置的策略：

- 继续。
- 停止当前分派。
- 重试。
- 传播条件（condition）。

默认行为：

- 同步分派：传播第一个未处理的错误。
- 异步分派：记录失败，并继续分派给无关的处理器。

## 8.6 事件类型

核心生命周期事件：

```text
runtime.created
runtime.initialized
runtime.started
runtime.stopping
runtime.stopped

plugin.discovered
plugin.installed
plugin.initialized
plugin.started
plugin.stopped
plugin.failed

agent.created
agent.started
agent.completed
agent.failed

task.created
task.assigned
task.started
task.completed
task.failed
task.cancelled

model.requested
model.responded
model.failed

tool.requested
tool.started
tool.completed
tool.failed

memory.created
memory.updated
memory.retrieved
```

事件名称必须使用稳定的命名空间。

## 8.7 条件与重启

对于可恢复的运行时故障，应当使用条件与重启机制。

示例：

- 模型超时。
- 提供方不可用。
- 工具执行失败。
- 缺少可选服务。
- 任务取消。
- 资源耗尽。

可能的恢复策略：

```lisp
(restart-case
    (execute-operation)

  (retry ()
    (execute-operation))

  (use-fallback ()
    (execute-fallback-operation))

  (skip ()
    nil)

  (abort ()
    (throw 'operation-aborted nil)))
```

重启策略必须遵守重试限制和执行预算。

不得将条件机制用作正常业务返回值的替代品。

---

# 9. Agent 运行时架构

## 9.1 Agent 对象模型

Agent 模型由以下部分组成：

```text
Agent Definition
      |
      v
Agent Instance
      |
      v
Agent Execution
      |
      v
Task Execution
```

### 基础 Agent 类

```lisp
(defclass agent ()
  ((id
    :initarg :id
    :reader agent-id)

   (name
    :initarg :name
    :accessor agent-name)

   (model-policy
    :initarg :model-policy
    :accessor agent-model-policy)

   (system-prompt
    :initarg :system-prompt
    :accessor agent-system-prompt)

   (tools
    :initarg :tools
    :initform nil
    :accessor agent-tools)

   (skills
    :initarg :skills
    :initform nil
    :accessor agent-skills)

   (memory
    :initarg :memory
    :accessor agent-memory)

   (policy
    :initarg :policy
    :accessor agent-policy)))
```

### Agent 泛型函数

```lisp
(defgeneric initialize-agent (agent context))

(defgeneric build-context (agent task))

(defgeneric run-agent (agent task))

(defgeneric execute-agent-step (agent state))

(defgeneric handle-agent-error (agent condition))

(defgeneric agent-handoff (agent target task))

(defgeneric stop-agent (agent))
```

## 9.2 Agent 循环

Agent 循环必须实现为显式状态机。

它不得依赖特定提供方的 API 格式。

必需阶段：

```text
Task Input
    |
    v
Task Planning
    |
    v
Context Construction
    |
    v
Model Request
    |
    v
Response Normalization
    |
    +------> Final Response
    |
    v
Tool Call Validation
    |
    v
Permission Check
    |
    v
Approval Check
    |
    v
Tool Execution
    |
    v
Result Processing
    |
    v
Context Update
    |
    +------> Next Model Request
```

## 9.3 执行约束

每次 Agent 执行都必须支持：

- 最大步数。
- Token 预算。
- 时间预算。
- 工具调用预算。
- 取消。
- 截止时间。
- 重试策略。
- 执行追踪（execution trace）。

## 9.4 上下文工程

上下文管理器必须组装：

- 系统指令。
- 用户请求。
- 对话历史。
- 相关记忆。
- 可用工具。
- 技能。
- Agent 状态。
- 任务状态。
- 相关外部信息。

在可能的情况下，上下文组装应当是确定性的。

上下文压缩必须保留关键约束以及对原始记录的引用。

---

# 10. 模型网关

## 10.1 架构

```text
Agent Runtime
      |
      v
Model Gateway
      |
      +---- Provider Registry
      |
      +---- Model Router
      |
      +---- Request Normalizer
      |
      +---- Response Normalizer
      |
      +---- Streaming Adapter
      |
      +---- Usage Tracker
      |
      +---- Retry / Fallback
      |
      v
Provider Adapters
      |
      +---- OpenAI
      +---- Anthropic
      +---- DeepSeek
      +---- Ollama
      +---- llama.cpp
      +---- Other Providers
```

## 10.2 提供方接口

```lisp
(defclass model-provider ()
  ((name
    :initarg :name
    :reader provider-name)

   (capabilities
    :initarg :capabilities
    :reader provider-capabilities)))

(defgeneric provider-health (provider))

(defgeneric provider-models (provider))

(defgeneric complete (provider request))

(defgeneric stream-complete
    (provider request callback))

(defgeneric normalize-request
    (provider request))

(defgeneric normalize-response
    (provider response))
```

## 10.3 内部消息表示

系统必须定义内部归一化对话模型。

支持的消息类型：

```text
SYSTEM
USER
ASSISTANT
TOOL
```

支持的内容类型：

```text
TEXT
IMAGE
AUDIO
VIDEO
STRUCTURED_DATA
```

支持的助手输出：

```text
TEXT_RESPONSE
TOOL_CALL
STRUCTURED_OUTPUT
REFUSAL
```

归一化模型必须在需要时保留提供方特定的元数据。

提供方特定的扩展不得污染通用 Agent API。

## 10.4 模型路由

路由策略可以考虑：

- 任务类型。
- 模型能力。
- 上下文窗口。
- 延迟。
- 成本。
- 可靠性。
- 隐私要求。
- 提供方可用性。

模型回退必须区分：

1. 执行前的请求失败。
2. 可能已执行后的请求失败。
3. 响应解析失败。
4. 工具执行失败。

非幂等操作不得盲目重放。

---

# 11. 工具与技能架构

## 11.1 工具模型

Tool 表示一种可执行能力。

```lisp
(defclass agent-tool ()
  ((name
    :initarg :name
    :reader tool-name)

   (description
    :initarg :description
    :reader tool-description)

   (input-schema
    :initarg :input-schema
    :reader tool-input-schema)

   (permission
    :initarg :permission
    :reader tool-permission)

   (execution-backend
    :initarg :execution-backend
    :reader tool-execution-backend)))
```

## 11.2 工具 API

```lisp
(defgeneric validate-tool-input (tool input))

(defgeneric authorize-tool (tool context))

(defgeneric invoke-tool (tool input context))

(defgeneric tool-result-schema (tool))
```

## 11.3 工具执行流水线

```text
Model Tool Call
      |
      v
Tool Registry
      |
      v
Input Validation
      |
      v
Authorization
      |
      v
Human Approval
      |
      v
Execution Backend
      |
      v
Result Normalization
      |
      v
Agent Context
```

工具授权必须独立于模型生成的指令。

工具参数必须在执行前验证。

## 11.4 技能模型

Skill 是由指令、参考资料和可选脚本组成的可复用包。

建议结构：

```text
skills/
└── code-review/
    ├── SKILL.md
    ├── references/
    ├── scripts/
    └── assets/
```

技能加载器应当支持外部 Agent Skills 规范。

不得仅因技能已被加载就自动赋予其执行权限。

## 11.5 工具注册表

```lisp
(register-tool registry tool)

(unregister-tool registry tool-name)

(find-tool registry tool-name)

(list-tools registry)

(list-tools-for-agent registry agent)
```

工具注册必须验证名称唯一性和输入 schema。

---

# 12. 多 Agent 编排

## 12.1 编排器职责

编排器（Orchestrator）管理：

- Agent 注册表。
- 任务注册表。
- 任务调度。
- Agent 委派。
- 消息传递。
- 并发。
- 预算管理。
- 执行取消。

## 12.2 Agent 通信

Agent 通信必须使用显式消息或任务协议。

Agent 不得依赖对另一个 Agent 私有可变状态的直接访问。

### 消息类型

```text
TASK_REQUEST
TASK_ACCEPTED
TASK_REJECTED
TASK_PROGRESS
TASK_RESULT
TASK_FAILED
TASK_CANCELLED
AGENT_HANDOFF
APPROVAL_REQUIRED
```

每条消息必须包含：

- 消息 ID。
- 发送方 ID。
- 接收方 ID。
- 消息类型。
- 关联 ID。
- 负载。
- 时间戳。

## 12.3 协调模型

系统应当支持：

1. 监督者 / 工作者（Supervisor / Worker）。
2. 分层 Agent。
3. 对等（Peer-to-Peer）。
4. 流水线。
5. 辩论 / 共识。
6. 黑板（Blackboard）。

这些模型应当复用同一套任务调度器和 Agent 运行时。

## 12.4 资源治理

编排器必须支持：

- 最大并发任务数。
- 最大并发 Agent 数。
- 每个 Agent 的 Token 预算。
- 每个 Task 的超时。
- 全局资源预算。
- 最大委派深度。
- 最大重试次数。

默认必须禁止无限递归的 Agent 委派。

---

# 13. 执行后端架构

## 13.1 执行后端接口

```lisp
(defclass execution-backend ()
  ((name
    :initarg :name
    :reader backend-name)

   (capabilities
    :initarg :capabilities
    :reader backend-capabilities)))

(defgeneric execute (backend request))

(defgeneric cancel-execution (backend execution-id))

(defgeneric execution-status (backend execution-id))

(defgeneric terminate-backend (backend))
```

## 13.2 必需的执行后端类别

### 本地后端

运行受信任的 Lisp 函数。

### 进程后端

运行外部命令。

### Python 后端

在外部进程或环境中运行 Python 程序。

### 容器后端

使用兼容 OCI 的容器运行隔离工作负载。

### 浏览器后端

通过外部浏览器运行时提供浏览器自动化。

### 远程后端

通过 RPC、SSH 或其他受支持的传输方式在远程机器上执行任务。

### GPU 后端

将推理和 GPU 工作负载委派给外部引擎。

## 13.3 执行结果

每次执行都必须产生归一化结果：

```text
ExecutionResult
├── execution_id
├── status
├── exit_code
├── stdout
├── stderr
├── artifacts
├── duration
├── resource_usage
└── error
```

执行结果应当引用外部制品（artifact），而不是嵌入任意大小的二进制数据。

## 13.4 安全边界

本地后端必须仅限于受信任代码。

外部执行必须支持：

- 超时。
- 取消。
- 资源限制。
- 工作目录限制。
- 环境变量控制。
- 网络策略。
- 文件系统限制。

---

# 14. 持久化与记忆

## 14.1 持久化架构

推荐将 PostgreSQL 作为主数据库。

核心持久化领域：

```text
Persistence
├── Runtime Metadata
├── Agent Definitions
├── Agent Instances
├── Sessions
├── Messages
├── Tasks
├── Task Events
├── Tool Calls
├── Plugin Registry
├── Approvals
├── Memory
└── Model Usage
```

## 14.2 事件日志

重要状态转换应当记录为仅追加（append-only）事件。

事件日志应当支持：

- 执行历史。
- 审计。
- 恢复。
- 调试。
- 重放。
- 成本分析。

不得将事件日志与同步内存事件总线混为一谈。

## 14.3 记忆层

记忆运行时（Memory Runtime）定义了四类逻辑记忆。

### 工作记忆

当前执行状态与临时上下文。

### 情景记忆

过去任务、决策、结果和经验。

### 语义记忆

知识、文档、实体与关系。

### 程序性记忆

技能、工作流、可复用流程以及经验证有效的策略。

## 14.4 记忆 API

```lisp
(defgeneric remember (store item))

(defgeneric recall (store query))

(defgeneric search-memory (store query))

(defgeneric update-memory (store id item))

(defgeneric forget-memory (store id))

(defgeneric consolidate-memory (store))
```

记忆操作必须在可能时保留来源信息（provenance）。

记忆巩固（consolidation）应当区分经验证的事实与模型生成的解释。

---

# 15. 安全与权限架构

安全是一项横切运行时职责。

## 15.1 基于能力的安全

Tool 和 Plugin 必须声明所需能力。

能力示例：

```text
filesystem.read
filesystem.write
shell.execute
network.request
database.read
database.write
browser.navigate
browser.interact
container.execute
model.invoke
agent.delegate
```

能力必须由策略授予。

模型生成的请求不得为自身授予额外权限。

## 15.2 权限级别

建议的执行级别：

```text
LEVEL 0: Read-only
LEVEL 1: Local reversible operation
LEVEL 2: External operation
LEVEL 3: Destructive operation
LEVEL 4: Financial or irreversible operation
```

高风险操作应当要求显式审批。

## 15.3 审批 API

```lisp
(defgeneric request-approval (policy request))

(defgeneric approve-request (approval))

(defgeneric reject-request (approval))

(defgeneric approval-status (approval))
```

审批记录必须包含：

- 请求身份。
- 请求的能力。
- Agent 身份。
- 执行上下文。
- 决策。
- 时间戳。
- 过期时间。

审批必须绑定到具体操作，且不得授权未来无关的操作。

## 15.4 密钥

密钥不得存储在：

- Agent 提示词。
- 技能文件。
- 插件清单。
- 普通事件负载。
- 无访问限制的日志。

应当实现专门的 Secret Provider 接口。

---

# 16. DSL 规范

系统提供声明式 Lisp DSL。

DSL 宏是通往运行时 API 的编译期接口。

宏在普通宏展开期间不得包含隐藏的生命周期副作用。

## 16.1 插件 DSL

```lisp
(define-plugin :filesystem
  (:version "0.1.0")

  (:depends-on
    :runtime
    :security)

  (:provides
    :filesystem
    :filesystem-tools)

  (:initialize
    (initialize-filesystem))

  (:start
    (register-filesystem-tools))

  (:stop
    (shutdown-filesystem)))
```

该宏必须展开为：

- 插件元数据。
- CLOS 类或构造函数。
- 生命周期方法。
- 依赖声明。
- 注册元数据。

## 16.2 Agent DSL

```lisp
(define-agent research-agent

  (:model :deepseek-reasoner)

  (:role
    "Research and analysis agent")

  (:skills
    :web-research
    :data-analysis)

  (:tools
    :web-search
    :market-data)

  (:memory
    :session
    :long-term)

  (:policy
    :read-only)

  (:budget
    :max-steps 30
    :max-tokens 50000))
```

## 16.3 工具 DSL

```lisp
(define-tool :filesystem-read

  (:description
    "Read a file from an authorized workspace")

  (:input-schema
    filesystem-read-schema)

  (:permission
    :filesystem.read)

  (:handler
    #'read-authorized-file))
```

## 16.4 工作流 DSL

```lisp
(define-workflow research-workflow

  (:input symbol)

  (step collect-data
    :agent data-agent)

  (step analyze-data
    :agent analyst-agent
    :after collect-data)

  (step review
    :agent reviewer-agent
    :after analyze-data)

  (step report
    :agent report-agent
    :after review))
```

工作流编译器必须验证：

- 步骤唯一性。
- 依赖存在性。
- 依赖循环。
- 输入与输出兼容性。
- 执行策略。

## 16.5 策略 DSL

```lisp
(define-policy research-policy

  (allow :filesystem.read)

  (allow :network.request)

  (deny :shell.execute)

  (require-approval :filesystem.write)

  (limit :max-tool-calls 50)

  (limit :max-execution-time 600))
```

策略评估必须在执行时进行。

编译期验证不能取代运行时授权。

## 16.6 DSL 实现规则

所有 DSL 都必须：

1. 具有文档化的语法。
2. 具有确定性的宏展开。
3. 验证必需参数。
4. 产生有意义的编译错误。
5. 暴露展开结果以用于调试。
6. 避免不必要的全局状态。
7. 在适当情况下支持程序化构造。

公共 DSL 宏应当使用宏展开测试进行测试。

---

# 17. 配置与配置档

运行时必须支持分层配置。

推荐的优先级顺序：

```text
Built-in Defaults
      |
      v
System Configuration
      |
      v
User Configuration
      |
      v
Profile Configuration
      |
      v
Environment Overrides
      |
      v
Explicit Runtime Overrides
```

配置档（Profile）表示可复用的运行时配置。

示例：

```text
profiles/
├── default/
├── coding/
├── research/
├── quant/
└── personal/
```

配置档可以定义：

- 启用的插件。
- 可用模型。
- 默认模型策略。
- Agent 定义。
- 技能。
- 工具权限。
- 执行后端。
- 记忆配置。
- 资源预算。

配置档不得覆盖硬性安全限制。

---

# 18. ASDF 系统架构

ASDF 是主要的系统构建机制。

项目必须组织为可独立加载的系统。

## 18.1 建议的系统层级

```text
ailisp-harness.asd

ailisp-harness-core.asd
ailisp-harness-plugin.asd
ailisp-harness-events.asd
ailisp-harness-runtime.asd

ailisp-harness-models.asd
ailisp-harness-agents.asd
ailisp-harness-tools.asd
ailisp-harness-skills.asd
ailisp-harness-orchestration.asd

ailisp-harness-mcp.asd
ailisp-harness-acp.asd
ailisp-harness-execution.asd

ailisp-harness-memory.asd
ailisp-harness-persistence.asd
ailisp-harness-security.asd
ailisp-harness-observability.asd

ailisp-harness-dsl.asd
ailisp-harness-cli.asd
ailisp-harness-api.asd

ailisp-harness-tests.asd
```

## 18.2 依赖规则

依赖图必须遵循以下原则：

1. 内核不得依赖 Agent 运行时。
2. 内核不得依赖具体的模型提供方。
3. 插件系统可以依赖内核。
4. Agent 运行时可以依赖内核和插件接口。
5. 模型提供方必须依赖模型接口。
6. 工具实现必须依赖工具接口。
7. 编排必须依赖 Agent 接口。
8. 执行后端必须依赖执行接口。
9. UI 必须依赖公共 API，而不是内部实现细节。
10. 测试可以依赖所有相关实现系统。

必须禁止 ASDF 系统之间的循环依赖。

## 18.3 核心系统示例

```lisp
(asdf:defsystem "ailisp-harness-core"
  :description "AILisp Harness Runtime Kernel"

  :version "0.1.0"

  :depends-on
  ("bordeaux-threads")

  :serial nil

  :components
  ((:file "src/kernel/package")
   (:file "src/kernel/conditions")
   (:file "src/kernel/context")
   (:file "src/kernel/services")
   (:file "src/kernel/dependencies")
   (:file "src/kernel/effects")
   (:file "src/kernel/events")
   (:file "src/kernel/lifecycle")
   (:file "src/kernel/introspection")))
```

实际依赖图必须反映在组件依赖中，或由项目构建过程进行验证。

首选 `:serial nil` 以实现显式的组件顺序控制。

## 18.4 包组织

推荐的包层级：

```text
LH.CORE
LH.CORE.CONTEXT
LH.CORE.SERVICES
LH.CORE.EVENTS
LH.CORE.EFFECTS

LH.PLUGINS
LH.MODELS
LH.AGENTS
LH.TOOLS
LH.SKILLS
LH.ORCHESTRATION

LH.EXECUTION
LH.MEMORY
LH.PERSISTENCE
LH.SECURITY

LH.DSL
LH.CLI
LH.API

LH.TESTS
```

包命名必须保持一致。

不应导出内部符号。

公共 API 必须有意识地导出。

## 18.5 依赖管理

可以使用 Quicklisp 和 Ultralisp 进行依赖发现与安装。

生产构建应当使用可复现的依赖版本。

项目必须维护依赖清单，并记录特定于实现的依赖。

---

# 19. 可观测性

系统必须提供结构化的运行可见性。

## 19.1 日志

日志应当包含：

- 时间戳。
- 严重级别。
- 组件。
- 运行时 ID。
- Agent ID。
- 任务 ID。
- 追踪 ID（Trace ID）。
- 关联 ID。
- 消息。
- 结构化元数据。

敏感信息必须脱敏。

## 19.2 指标

建议的指标：

```text
runtime_uptime
plugin_loaded_total
plugin_failed_total

agent_execution_total
agent_execution_duration
agent_execution_failed_total

model_request_total
model_request_duration
model_token_usage
model_cost

tool_execution_total
tool_execution_duration
tool_execution_failed_total

task_queue_depth
task_execution_duration
task_retry_total

memory_retrieval_total
memory_retrieval_duration
```

## 19.3 追踪

每个 Task 都必须具有 Trace ID。

模型请求、工具执行、Agent 委派和外部执行应当表示为跨度（span）。

追踪上下文必须通过显式元数据跨进程边界传播。

---

# 20. 测试规范

测试是架构的强制性组成部分。

系统必须支持单元测试、集成测试、契约测试、基于属性的测试（property-based tests）和端到端测试。

## 20.1 测试框架

推荐最初使用 FiveAM 作为测试框架。

测试应当按 ASDF 系统组织。

## 20.2 测试类别

### A. 内核单元测试

必需的测试：

- 运行时上下文创建。
- 运行时状态转换。
- 服务注册。
- 服务解析。
- 重复服务检测。
- 依赖解析。
- 依赖循环检测。
- Effect 注册。
- Effect 清理。
- Effect 清理顺序。
- 清理失败处理。

### B. 插件测试

必需的测试：

- 插件发现。
- 清单解析。
- 依赖验证。
- 插件安装。
- 插件初始化。
- 插件启动。
- 插件关闭。
- 插件释放。
- 安装失败回滚。
- 启动失败回滚。
- 重复生命周期调用。
- 插件卸载。
- 资源清理。

### C. 事件系统测试

必需的测试：

- 事件订阅。
- 事件取消订阅。
- 处理器排序。
- 优先级排序。
- 一次性订阅。
- 同步分派。
- 异步分派。
- 处理器失败。
- 取消。
- 并发发布。
- 基于所有者的清理。

### D. Agent 运行时测试

必需的测试：

- Agent 创建。
- Agent 初始化。
- 上下文构建。
- 模型请求。
- 响应归一化。
- 工具调用。
- 多步执行。
- Token 预算强制。
- 步数预算强制。
- 超时。
- 取消。
- 恢复。
- 最终响应生成。

### E. 模型网关测试

必需的测试：

- 请求归一化。
- 响应归一化。
- 提供方选择。
- 提供方回退。
- 流式传输。
- 工具调用归一化。
- 提供方错误。
- 超时。
- 使用量跟踪。
- 成本计算。

### F. 工具测试

必需的测试：

- 工具注册。
- 输入 schema 验证。
- 权限强制。
- 审批要求。
- 执行超时。
- 取消。
- 结果归一化。
- 失败报告。

### G. 多 Agent 测试

必需的测试：

- 任务创建。
- 任务分配。
- 任务委派。
- 消息投递。
- 并发执行。
- 预算强制。
- 委派深度。
- 任务取消。
- 工作者失败。
- 结果聚合。

### H. 持久化测试

必需的测试：

- 会话持久化。
- 任务持久化。
- 事件持久化。
- 记忆持久化。
- 事务回滚。
- 进程重启恢复。
- Schema 迁移。

### I. DSL 测试

必需的测试：

- 宏展开。
- 无效语法。
- 缺少必需字段。
- 重复声明。
- 依赖验证。
- 工作流循环检测。
- 策略编译。
- 运行时注册。

## 20.3 基于属性的测试

应当使用生成的输入测试以下不变量。

1. 已释放的 Effect 不得执行清理超过一次。
2. 已停止的 Plugin 不得仍注册为已启动状态。
3. 包含循环的依赖图必须被拒绝。
4. 未授权的 Tool 绝不能执行。
5. 已取消的 Task 不得转换回 RUNNING。
6. 已完成的 Task 必须具有终止结果。
7. 运行时释放后不得遗留其拥有的活跃 Effect。
8. 重复释放运行时必须保持安全。

## 20.4 并发测试

并发测试必须覆盖：

- 同时服务查找。
- 并发事件分派。
- 并发任务提交。
- 活跃任务执行期间关闭插件。
- 取消竞态。
- 重复任务调度。
- 资源清理竞态。

测试必须在可能时使用确定性同步原语，而不是依赖任意休眠。

## 20.5 集成测试

外部系统必须可由测试替身（test double）替换。

必需的集成环境：

- Mock LLM 提供方。
- 本地 HTTP 服务器。
- 临时 PostgreSQL 数据库。
- Mock MCP 服务器。
- 临时文件系统工作区。
- Mock 执行后端。

真实外部 API 测试必须是可选的，且不得作为普通 CI 的必要条件。

## 20.6 验收标准

初始内核版本仅在以下条件满足时才算合格：

1. 可以创建和释放运行时上下文。
2. 可以注册和解析多个服务。
3. 依赖被正确解析。
4. 可以加载和卸载插件。
5. 插件失败会触发回滚。
6. 事件订阅被正确清理。
7. Effect 按逆序释放。
8. 运行时自省能够检查活跃服务和插件。
9. 所有内核测试通过。
10. 系统可以在没有 LLM 提供方的情况下运行。

首个 Agent 运行时版本仅在以下条件满足时才算合格：

1. 至少两个模型提供方可以通过同一套 Agent API 使用。
2. 多轮工具调用正常工作。
3. 流式传输正常工作。
4. 权限得到强制执行。
5. 任务预算得到强制执行。
6. 会话可以持久化。
7. Agent 执行追踪可用。

---

# 21. 开发与实现指南

## 21.1 编码规范

所有源代码必须遵循一致的 Common Lisp 约定。

建议：

- 小写符号名。
- 以连字符分隔的标识符。
- 显式包定义。
- 导出公共接口。
- 小型、可组合的函数。
- 将泛型函数用于有意义的多态。
- 仅在宏能够提供真正声明式价值之处使用宏。
- 显式资源所有权。
- 将条件用于异常状态。

## 21.2 错误处理

系统应当区分：

- 领域错误。
- 运行时错误。
- 集成错误。
- 可恢复条件。
- 致命条件。

普通局部错误处理应当使用 `handler-case`。

在动态恢复有意义的场景，应当使用 `handler-bind` 与 Restarts。

不得静默吞掉错误。

## 21.3 并发

Bordeaux-Threads 是初始的可移植性抽象。

实现必须记录任何 SBCL 特有的并发行为。

不得假定线程局部状态或动态绑定状态会自动传播。

## 21.4 外部依赖

外部依赖必须隔离在接口之后。

替换 HTTP 客户端、数据库后端或并发实现不应需要修改 Agent 业务逻辑。

## 21.5 文档

每个公共模块都必须记录：

- 用途。
- 公共 API。
- 对象模型。
- 生命周期。
- 依赖。
- 错误行为。
- 线程安全保障。
- 使用示例。
- 测试。

---

# 22. 初始实现路线图

## 阶段 0：运行时内核

实现：

```text
Runtime Context
Service Container
Dependency Resolver
Plugin Manager
Lifecycle Manager
Event Bus
Effect Manager
Runtime Inspector
```

交付物：

一个独立的 Lisp 运行时，能够在不需要任何 LLM 集成的情况下加载、启动、检查、停止和卸载插件。

## 阶段 1：单 Agent 运行时

实现：

```text
Model Gateway
Provider Adapters
Agent Object Model
Agent Loop
Tool Registry
Tool Calling
Skills Loader
Session Management
Permission System
```

交付物：

一个可用的单 Agent 平台。

## 阶段 2：插件生态系统

实现：

```text
Plugin Manifest
Plugin Loader
Plugin Registry
Skills Compatibility
MCP Client
Bundle Manager
Profile Manager
```

交付物：

可安装、可复用的 Agent 扩展。

## 阶段 3：多 Agent

实现：

```text
Agent Registry
Task Scheduler
Message Bus
Supervisor
Worker Agents
Delegation
Budget Manager
```

交付物：

一个多 Agent 执行环境。

## 阶段 4：持久化与执行织网

实现：

```text
PostgreSQL
Event Store
Memory Runtime
Python Backend
Process Backend
Container Backend
Browser Backend
Remote Worker
```

交付物：

一个持久化、可恢复的 Agent 平台。

## 阶段 5：Lisp 原生 Agent 环境

实现：

```text
Agent DSL
Workflow DSL
Policy DSL
Live Programming
Advanced Inspector
ACP
TUI / Web UI
Plugin Distribution
```

交付物：

一个可编程的 Agent 计算环境。

---

# 23. 架构决策记录（ADR）

除非被后续 RFC 取代，以下决策对 v0.1 具有约束力。

| ADR | 决策 | 状态 |
|---|---|---|
| ADR-001 | SBCL 是主要实现 | 已接受 |
| ADR-002 | CLOS 是原生运行时对象模型 | 已接受 |
| ADR-003 | 初始部署采用模块化单体 | 已接受 |
| ADR-004 | 运行时上下文是资源所有权边界 | 已接受 |
| ADR-005 | 插件使用显式生命周期协议 | 已接受 |
| ADR-006 | Effect 被注册并显式释放 | 已接受 |
| ADR-007 | 事件总线独立于持久化事件日志 | 已接受 |
| ADR-008 | Agent 状态与 Task 状态分离 | 已接受 |
| ADR-009 | 模型网关归一化提供方 API | 已接受 |
| ADR-010 | 工具使用基于能力的授权 | 已接受 |
| ADR-011 | 外部执行与 Lisp 镜像隔离 | 已接受 |
| ADR-012 | PostgreSQL 是初始持久化后端 | 已接受 |
| ADR-013 | MCP 是初始的外部工具互操作协议 | 已接受 |
| ADR-014 | ACP 是计划中的 Agent 互操作接口 | 提案中 |
| ADR-015 | DSL 使用 Common Lisp 宏实现 | 已接受 |
| ADR-016 | 运行时状态与持久化状态分离 | 已接受 |
| ADR-017 | 多 Agent 执行使用共享调度器 | 已接受 |

---

# 24. 开放问题与未来 RFC

以下主题需要单独的设计文档。

### RFC-0002：模型网关与提供方协议

详细定义归一化消息表示、流式协议、工具调用、多模态内容、提供方路由与回退。

### RFC-0003：Agent 运行时与上下文工程

详细定义 Agent 状态机、Agent 执行语义、上下文构建器（Context Builder）、Token 预算、Hooks 与恢复。

### RFC-0004：插件打包与分发

清单 schema、包安装、版本解析、依赖锁定、签名验证与外部插件兼容性。

### RFC-0005：多 Agent 编排

任务模型、调度器、Agent 消息协议、并发、委派、协调与预算。

### RFC-0006：执行后端与安全

进程隔离、容器执行、文件系统策略、网络限制、浏览器执行与远程工作节点。

### RFC-0007：记忆与知识架构

工作记忆、情景记忆、语义记忆与程序性记忆；检索；巩固；来源信息；以及长期知识。

### RFC-0008：Lisp 原生 DSL

Agent DSL、插件 DSL、工具 DSL、工作流 DSL、策略 DSL、宏展开、验证与编译。

### RFC-0009：持久化与恢复

数据库 schema、事件日志、任务检查点（checkpointing）、崩溃恢复、迁移与状态恢复。

### RFC-0010：实时编程与 Lisp 镜像

REPL 集成、运行时检查、热更新、事务式插件升级、镜像部署以及受控的 Agent 辅助代码演进。

---

# 25. 最终架构声明

AILisp Harness 并非旨在成为又一个用 Common Lisp 实现的 LLM Agent 框架。

它旨在成为一个 Lisp 原生的 Agent 计算环境。

运行时内核提供可编程的基础。

插件系统提供可扩展性。

Agent 运行时提供自主执行能力。

编排器提供多 Agent 协调能力。

执行织网提供对外部计算资源的访问。

记忆运行时提供长期知识与经验。

DSL 系统提供用于描述和组合整个环境的原生语言。

Common Lisp 不仅仅是实现语言。它还是平台的主要扩展语言、对象系统、配置语言和交互式编程环境。

长期目标是创建一个系统，使人类与 AI Agent 能够协作检查、编程、扩展和演进持久化计算环境。

**核心架构原则：**

> 首先将运行时构建为可编程的 Lisp 环境。将 Agent 构建为一等运行时参与者。通过可组合的运行时能力而非特定于应用的抽象来构建 Agent 平台。

---

**RFC-0001 结束**

**版本：** 0.1.0  
**状态：** Proposed（提案中）  
**下一里程碑：** RFC-0002 —— 模型网关与提供方协议