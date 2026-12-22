# RFC-0013：Developer Experience, Interactive Debugging and Agent Development Workbench

- **Status**: Draft
- **Version**: 0.1.0
- **Created**: 2026-12-22
- **Category**: Developer Experience / Debugging / Workbench
- **Target Language**: Common Lisp
- **Primary Runtime**: SBCL
- **Object Model**: CLOS
- **Architecture**: Modular Monolith
- **Persistence**: PostgreSQL
- **Dependencies**: RFC-0001 ～ RFC-0012

---

## 1. 摘要（Abstract）

本文定义 AILisp Harness 的开发者体验（Developer Experience，DX）、交互式调试（Interactive Debugging）和 Agent Development Workbench。

RFC-0013 将分散的开发、调试、观察、评估和运维能力统一为一个 Lisp-native Agent Development Environment，使开发者能够通过 Common Lisp REPL、CLI、可选 Web UI 和管理 API，完成 Agent 系统从定义、开发、执行、调试、评估到部署的完整生命周期。

Workbench 不只是一个图形化管理界面，而是 AILisp Harness 的统一开发控制台。

它需要整合以下能力：

1. **Unified REPL**：统一交互式开发入口，支持运行时检查、对象检查、定义加载、代码编译和受控动态修改。
2. **Trace Explorer**：浏览 Agent Run、Turn、Step、Model Request、Tool Call、Memory Retrieval、Execution 和 Handoff 的完整执行链路。
3. **Agent Inspector**：实时检查 Agent Instance、Agent Run、Context Snapshot、当前状态、执行预算和资源占用。
4. **Interactive Debugger**：支持断点、单步执行、变量检查、Condition/Restart 检查、线程检查和受控状态修改。
5. **Definition Studio**：支持 Agent、Tool、Workflow、Policy、Plugin、Memory 和 Runtime Definition 的编辑、展开、验证、编译、版本管理和激活。
6. **Model Playground**：支持模型请求构建、Message IR 检查、Provider 对比、Stream Event 查看和成本分析。
7. **Tool Explorer**：支持 Tool Schema、Capability、Policy Decision、Execution Profile 和调用记录检查。
8. **Memory Explorer**：支持记忆检索、知识关系、来源追踪、Scope 检查和 Retrieval Debugging。
9. **Evaluation Workbench**：支持 Dataset、Evaluation Run、Regression Test、Pairwise Comparison 和 Human Review。
10. **Runtime Console**：支持 Image、Runtime、Plugin、Worker、Task、Recovery、Deployment 和 Health 状态检查。

核心设计目标是：

> 将 Lisp 的交互式编程能力与现代 Agent 工程所需要的可观察性、可调试性、可评估性和可运维性统一起来。

Workbench 必须遵循已有 RFC 的职责边界：

- RFC-0003 负责 Agent Runtime。
- RFC-0006 负责执行安全和权限隔离。
- RFC-0007 负责 Memory Architecture。
- RFC-0008 负责 Definition DSL。
- RFC-0009 负责 Persistence、Event Sourcing 和 Recovery。
- RFC-0010 负责 Lisp Image Lifecycle 和 Live Programming。
- RFC-0011 负责 Observability、Tracing 和 Evaluation。
- RFC-0012 负责 Deployment 和 Operations。

RFC-0013 不重新实现这些子系统，而是为它们提供统一的交互、检查、调试和开发工作流。

---

## 2. 动机与问题定义（Motivation）

Agent 系统与传统 Web Application 有明显区别。

传统应用的开发调试主要围绕：

- HTTP Request。
- Function Call。
- Database Transaction。
- Application Log。
- Service Metrics。
- Error Stack Trace。

Agent 系统还需要处理：

- Agent Decision。
- Context Assembly。
- Model Request。
- Model Stream。
- Tool Selection。
- Tool Authorization。
- Tool Execution。
- Memory Retrieval。
- Multi-Agent Handoff。
- Runtime State Transition。
- Long-running Agent Run。
- Model Non-determinism。
- External Side Effects。

如果仅依赖日志、数据库查询和传统 Debugger，很难完整理解 Agent 的行为。

例如，当 Agent 产生错误结果时，开发者可能需要回答：

1. Agent 使用了哪个 Definition Version？
2. 当时的 Context Snapshot 包含哪些消息？
3. Memory Retrieval 返回了什么？
4. 哪个 Model Provider 和 Model Version 被使用？
5. 模型实际返回了哪些 Stream Events？
6. Agent 为什么选择某个 Tool？
7. Tool Call 是否通过 Security Policy？
8. Tool 执行在哪个 Backend？
9. Tool Result 如何进入下一轮 Context？
10. 哪个 Step 导致最终结果异常？

这些信息分别存在 Agent Runtime、Model Gateway、Memory、Execution Backend、Persistence 和 Observability 子系统中。

因此，需要一个统一的开发环境，把这些信息关联起来。

### 2.1 设计目标

Workbench MUST：

- 提供统一的开发入口。
- 支持 Lisp-native 交互式开发。
- 支持 Agent 执行过程的实时检查。
- 支持跨子系统 Trace 查询。
- 支持交互式调试和受控状态修改。
- 支持 Definition 的编辑、验证和版本管理。
- 支持 Agent Run 的记录检查和有限重放。
- 支持模型、Tool、Memory 的独立测试。
- 支持 Evaluation Dataset 和质量回归。
- 支持 Development、Staging、Production 不同权限模式。
- 提供可扩展的 Workbench Extension API。

### 2.2 非目标

本 RFC 不负责：

- 重新定义 Agent Loop。
- 重新定义 Model Gateway。
- 重新定义 Tool Execution。
- 实现新的 Memory Database。
- 实现新的 Event Sourcing 系统。
- 提供完整 IDE 替代品。
- 提供任意远程 Lisp Code 执行服务。
- 承诺 Agent Run 完全确定性重放。
- 通过 Web UI 绕过 Security Manager。
- 在初始阶段建设复杂的分布式开发平台。

---

## 3. 设计原则（Design Principles）

### 3.1 REPL First

Common Lisp REPL 是系统的一等开发接口。

Web UI 和 CLI 是 REPL 及 Runtime API 的补充，不应成为核心架构的唯一入口。

### 3.2 Inspect Before Mutate

Workbench 默认允许观察和检查。

修改运行状态、修改 Definition、执行 Tool、改变 Policy 或操作 Runtime 必须经过明确授权。

### 3.3 Unified Execution Model

所有开发工具都应围绕统一对象模型：

- Runtime。
- Agent。
- Agent Run。
- Agent Turn。
- Agent Step。
- Context Snapshot。
- Definition。
- Tool Invocation。
- Memory Retrieval。
- Execution Session。
- Trace。
- Evaluation Run。

### 3.4 Observability Is Not Debugging

Trace Explorer 用于理解已经发生的行为。

Debugger 用于控制正在发生的执行。

Agent Inspector 用于检查对象和状态。

三者可以共享数据，但不能混淆职责。

### 3.5 Replay Is Not Re-execution

读取历史记录不等于重新执行历史操作。

Workbench 必须区分：

- Record Inspection。
- Deterministic Simulation。
- Recorded-response Replay。
- External Re-execution。

外部副作用必须有独立授权。

### 3.6 Production Safety

Production 环境默认只读。

所有管理操作必须经过 RFC-0006 的授权体系，并遵循 RFC-0012 的运维边界。

### 3.7 Lisp-Native Extensibility

Workbench 的扩展机制优先使用：

- CLOS。
- Generic Functions。
- ASDF。
- Common Lisp Macros。
- Conditions and Restarts。
- REPL Commands。

UI 不应成为扩展能力的唯一实现方式。

---

# 4. 总体架构（Architecture）

## 4.1 Architecture Overview

Workbench 分为七个逻辑层。

```text
+-----------------------------------------------------------+
|                    User Interface Layer                   |
|                                                           |
|    REPL       CLI       Web UI       Management API        |
+-----------------------------------------------------------+
|                  Workbench Application Layer              |
|                                                           |
|  Agent Inspector   Trace Explorer   Definition Studio     |
|  Interactive Debugger  Model Playground  Tool Explorer    |
|  Memory Explorer   Evaluation Workbench   Runtime Console |
+-----------------------------------------------------------+
|                    Workbench Service Layer                |
|                                                           |
|  Inspection Service    Debug Service    Replay Service    |
|  Definition Service    Evaluation Service                 |
|  Session Service       Workspace Service                  |
+-----------------------------------------------------------+
|                   Integration / Adapter Layer             |
|                                                           |
|  Agent Runtime    Model Gateway     Tool Runtime           |
|  Memory           Execution         Persistence            |
|  Observability    Plugin Manager    Runtime Manager        |
+-----------------------------------------------------------+
|                    Core Infrastructure                    |
|                                                           |
|     CLOS / ASDF / PostgreSQL / Event Log / Lisp Image      |
+-----------------------------------------------------------+
```

### 4.2 组件职责

| Component | Responsibility |
|---|---|
| REPL Interface | Lisp-native 交互式编程 |
| CLI Interface | 自动化、脚本和运维入口 |
| Web UI | 可视化工作台 |
| Workbench Session | 用户会话、权限和工作区上下文 |
| Agent Inspector | Agent 对象和状态检查 |
| Trace Explorer | 执行链路查询 |
| Debugger | 实时执行控制 |
| Replay Service | 历史记录检查和受控模拟 |
| Definition Studio | Definition 编辑和管理 |
| Model Playground | 模型测试 |
| Tool Explorer | Tool 测试和权限检查 |
| Memory Explorer | 记忆检索调试 |
| Evaluation Workbench | 质量评估和回归 |
| Runtime Console | Runtime 和 Worker 管理 |

## 4.3 核心边界

Workbench 只负责：

- 查询。
- 展示。
- 开发交互。
- 调试控制。
- 请求受控操作。
- 组织开发工作流。

它不直接绕过各子系统修改内部状态。

例如：

```text
Workbench
    |
    v
Workbench Service
    |
    v
Agent Runtime API
    |
    v
Agent Runtime
```

禁止：

```text
Web UI
    |
    v
Direct PostgreSQL UPDATE
    |
    v
Agent Runtime Internal State
```

对于持久化状态修改，必须通过对应 Repository、Domain Service 或 RFC-0009 定义的事务流程。

---

# 5. Workbench Session and Workspace

## 5.1 Workspace

Workspace 是开发者组织项目和环境的基本单元。

```lisp
(defclass workspace ()
  ((id
    :initarg :id
    :reader workspace-id)

   (name
    :initarg :name
    :accessor workspace-name)

   (project-id
    :initarg :project-id
    :reader workspace-project-id)

   (environment
    :initarg :environment
    :accessor workspace-environment)

   (root-directory
    :initarg :root-directory
    :reader workspace-root-directory)

   (configuration
    :initarg :configuration
    :accessor workspace-configuration)

   (created-at
    :initarg :created-at
    :reader workspace-created-at)))
```

Workspace 至少包含：

- Project。
- Source Directory。
- ASDF Systems。
- Runtime Target。
- Environment。
- Definition Registry。
- Evaluation Datasets。
- Workbench Configuration。

一个 Workspace 可以关联多个 Runtime，但必须明确目标 Runtime。

## 5.2 Project

Project 表示一个可独立开发和部署的 AILisp Harness 应用。

```lisp
(defclass workbench-project ()
  ((id
    :initarg :id
    :reader project-id)

   (name
    :initarg :name
    :accessor project-name)

   (source-repository
    :initarg :source-repository
    :accessor project-source-repository)

   (asdf-systems
    :initarg :asdf-systems
    :accessor project-asdf-systems)

   (definition-namespaces
    :initarg :definition-namespaces
    :accessor project-definition-namespaces)

   (environments
    :initarg :environments
    :accessor project-environments)))
```

Project SHOULD 支持 Git Repository。

Definition Source SHOULD 与代码仓库关联。

## 5.3 Development Session

```lisp
(defclass workbench-session ()
  ((id
    :initarg :id
    :reader workbench-session-id)

   (principal
    :initarg :principal
    :reader workbench-session-principal)

   (workspace
    :initarg :workspace
    :reader workbench-session-workspace)

   (environment
    :initarg :environment
    :reader workbench-session-environment)

   (mode
    :initarg :mode
    :accessor workbench-session-mode)

   (capabilities
    :initarg :capabilities
    :accessor workbench-session-capabilities)

   (created-at
    :initarg :created-at
    :reader workbench-session-created-at)

   (last-activity-at
    :initarg :last-activity-at
    :accessor workbench-session-last-activity-at)))
```

Session Modes：

- `:development`
- `:staging`
- `:production-admin`
- `:read-only`

Workbench Session MUST 关联 RFC-0006 的 Security Principal。

不能仅依赖 UI 中的角色名称进行权限判断。

## 5.4 Session Lifecycle

```text
CREATED
   |
   v
AUTHENTICATING
   |
   v
AUTHORIZED
   |
   v
ACTIVE
   |
   +------> IDLE
   |          |
   |          v
   +------> ACTIVE
   |
   v
CLOSING
   |
   v
CLOSED
```

异常状态：

- `AUTHENTICATION_FAILED`
- `AUTHORIZATION_FAILED`
- `EXPIRED`
- `REVOKED`

Session 关闭时 MUST 释放其拥有的调试会话、订阅和临时资源。

---

# 6. Unified REPL

## 6.1 REPL 定位

REPL 是 AILisp Harness 最重要的开发入口。

它不仅用于执行表达式，还应提供结构化的系统检查和操作能力。

Workbench MUST 提供统一的 REPL Command Registry。

## 6.2 REPL Command

```lisp
(defclass workbench-command ()
  ((name
    :initarg :name
    :reader command-name)

   (description
    :initarg :description
    :reader command-description)

   (argument-schema
    :initarg :argument-schema
    :reader command-argument-schema)

   (required-capabilities
    :initarg :required-capabilities
    :reader command-required-capabilities)

   (handler
    :initarg :handler
    :reader command-handler)

   (environment-policy
    :initarg :environment-policy
    :reader command-environment-policy)))
```

核心 Generic Functions：

```lisp
(defgeneric register-workbench-command
    (registry command))

(defgeneric unregister-workbench-command
    (registry command-name))

(defgeneric find-workbench-command
    (registry command-name))

(defgeneric execute-workbench-command
    (session command arguments))

(defgeneric validate-command-arguments
    (command arguments))
```

Command MUST 声明：

- 参数 Schema。
- 权限要求。
- 允许的 Environment。
- 是否允许修改状态。
- 是否需要人工确认。
- 是否产生审计事件。

## 6.3 Built-in Commands

### Image Commands

```lisp
(image-status)
(image-health)
(image-runtime-list)
(image-plugin-list)
(image-resource-list)
```

### Runtime Commands

```lisp
(runtime-list)
(runtime-inspect runtime-id)
(runtime-health runtime-id)
(runtime-start runtime-id)
(runtime-stop runtime-id)
(runtime-restart runtime-id)
```

### Agent Commands

```lisp
(agent-list)
(agent-inspect agent-id)
(agent-runs agent-id)
(agent-run-inspect run-id)
(agent-context run-id)
(agent-stop run-id)
```

### Trace Commands

```lisp
(trace-find :run-id run-id)
(trace-inspect trace-id)
(trace-tree trace-id)
(trace-export trace-id)
```

### Definition Commands

```lisp
(definition-list)
(definition-inspect definition-id)
(definition-validate definition-id)
(definition-compile definition-id)
(definition-activate definition-id)
(definition-diff version-a version-b)
```

### Debug Commands

```lisp
(debug-attach run-id)
(debug-status)
(debug-breakpoint-add location)
(debug-continue)
(debug-step-over)
(debug-step-into)
(debug-step-out)
(debug-detach)
```

### Evaluation Commands

```lisp
(eval-dataset-list)
(eval-run dataset-id)
(eval-run-inspect evaluation-run-id)
(eval-compare run-a run-b)
```

### Recovery Commands

```lisp
(recovery-status)
(recovery-inspect execution-id)
(recovery-reconcile execution-id)
```

修改类命令必须经过权限检查。

## 6.4 REPL Context

所有 REPL Command MUST 显式接收 Workbench Session。

不应假设动态变量能够跨线程自动传播。

可以在同步调用范围内提供：

```lisp
(defvar *workbench-session* nil)

(defmacro with-workbench-session
    ((session) &body body)
  `(let ((*workbench-session* ,session))
     ,@body))
```

动态变量仅用于便利访问，不构成安全机制。

## 6.5 REPL Output Protocol

REPL 输出应支持：

- Plain Text。
- Structured Object。
- Table。
- Tree。
- Trace。
- Condition。
- Restart。
- Artifact Reference。

内部统一使用 `workbench-result`：

```lisp
(defclass workbench-result ()
  ((status
    :initarg :status
    :reader result-status)

   (value
    :initarg :value
    :reader result-value)

   (display-hint
    :initarg :display-hint
    :reader result-display-hint)

   (metadata
    :initarg :metadata
    :reader result-metadata)))
```

---

# 7. Agent Inspector

## 7.1 目标

Agent Inspector 提供 Agent Runtime 的结构化检查能力。

它必须能够关联：

```text
Agent Definition
      |
      v
Agent Instance
      |
      v
Agent Run
      |
      v
Agent Turn
      |
      v
Agent Step
      |
      +---- Model Request
      |
      +---- Tool Invocation
      |
      +---- Memory Retrieval
      |
      +---- Handoff
      |
      v
Agent Result
```

## 7.2 Inspector 对象

```lisp
(defclass agent-inspection-view ()
  ((agent-id
    :initarg :agent-id
    :reader inspection-agent-id)

   (run-id
    :initarg :run-id
    :reader inspection-run-id)

   (state
    :initarg :state
    :reader inspection-state)

   (definition-version
    :initarg :definition-version
    :reader inspection-definition-version)

   (current-turn
    :initarg :current-turn
    :reader inspection-current-turn)

   (current-step
    :initarg :current-step
    :reader inspection-current-step)

   (context-reference
    :initarg :context-reference
    :reader inspection-context-reference)

   (budget
    :initarg :budget
    :reader inspection-budget)

   (resource-usage
    :initarg :resource-usage
    :reader inspection-resource-usage)

   (updated-at
    :initarg :updated-at
    :reader inspection-updated-at)))
```

## 7.3 Inspection API

```lisp
(defgeneric inspect-agent
    (agent-id))

(defgeneric inspect-agent-run
    (run-id))

(defgeneric inspect-agent-turn
    (turn-id))

(defgeneric inspect-agent-step
    (step-id))

(defgeneric inspect-agent-context
    (run-id))

(defgeneric inspect-agent-budget
    (run-id))

(defgeneric inspect-agent-resources
    (run-id))
```

Inspector MUST 显示：

- Agent State。
- Run State。
- Current Turn。
- Current Step。
- Definition Version。
- Model Provider。
- Model Name。
- Token Usage。
- Estimated Cost。
- Execution Duration。
- Tool Invocation。
- Memory Retrieval。
- Handoff。
- Checkpoint。
- Error and Condition。

## 7.4 Context Inspection

Context Inspector MUST 基于 RFC-0003 的 Context Snapshot 和 RFC-0002 的 Message IR。

展示内容：

- System Message。
- Developer Message。
- User Message。
- Assistant Message。
- Tool Message。
- Memory Injection。
- Context Metadata。
- Token Estimate。
- Truncation Information。

必须能够区分：

1. 原始消息。
2. Memory Retrieval 结果。
3. Runtime 自动注入内容。
4. 模型最终收到的 Message IR。

Workbench 不得将推测性重建结果标记为原始模型输入。

Context 中的 Secret、敏感字段和受保护内容必须遵循 Security Policy。

## 7.5 Real-time Updates

Inspector SHOULD 支持事件驱动刷新。

订阅来源：

- Agent State Transition。
- Turn Started / Completed。
- Step Started / Completed。
- Model Request / Response。
- Tool Invocation。
- Memory Retrieval。
- Handoff。
- Checkpoint。
- Run Completed / Failed。

事件数据来自 RFC-0009 和 RFC-0011。

Workbench 不应通过高频轮询数据库来代替 Event Subscription。

---

# 8. Trace Explorer

## 8.1 目标

Trace Explorer 提供 Agent 执行过程的时间线和调用树。

它是 Agent 系统问题诊断的主要入口。

## 8.2 Trace Hierarchy

```text
Image
  |
  +-- Runtime
       |
       +-- Agent Run
            |
            +-- Turn
                 |
                 +-- Step
                      |
                      +-- Context Assembly
                      |
                      +-- Memory Retrieval
                      |
                      +-- Model Request
                      |     |
                      |     +-- Provider Request
                      |     +-- Stream Events
                      |
                      +-- Tool Invocation
                      |     |
                      |     +-- Authorization
                      |     +-- Execution Session
                      |     +-- Tool Result
                      |
                      +-- Handoff
                      |
                      +-- Final Response
```

该层级与 RFC-0011 的 Trace/Span 模型保持一致。

## 8.3 Trace Query API

```lisp
(defgeneric find-traces
    (query))

(defgeneric inspect-trace
    (trace-id))

(defgeneric trace-tree
    (trace-id))

(defgeneric trace-timeline
    (trace-id))

(defgeneric trace-events
    (trace-id query))

(defgeneric export-trace
    (trace-id format))
```

Query 支持：

- `:runtime-id`
- `:agent-id`
- `:run-id`
- `:task-id`
- `:trace-id`
- `:time-range`
- `:status`
- `:event-type`
- `:provider`
- `:tool-name`
- `:minimum-duration`
- `:minimum-cost`

## 8.4 Trace Span Details

每个 Span 应尽可能显示：

- Name。
- Start Time。
- End Time。
- Duration。
- Status。
- Parent Span。
- Trace ID。
- Correlation ID。
- Causation ID。
- Attributes。
- Resource Usage。
- Error Information。

## 8.5 Model Trace

Model Span SHOULD 显示：

- Provider。
- Model。
- Request ID。
- Request Message IR Reference。
- Response Reference。
- First Token Latency。
- Total Latency。
- Input Tokens。
- Output Tokens。
- Cache Tokens（如果 Provider 提供）。
- Estimated Cost。
- Retry Count。
- Finish Reason。

Model 内容的保存和展示必须遵循 RFC-0011 的内容采集策略。

## 8.6 Tool Trace

Tool Span SHOULD 显示：

- Tool Definition Version。
- Input Schema。
- Sanitized Input。
- Capability Reference。
- Policy Decision。
- Execution Profile。
- Backend。
- Execution ID。
- Duration。
- Result Status。
- Sanitized Output。

## 8.7 Trace Correlation

所有核心对象 MUST 尽可能共享：

- `trace-id`
- `span-id`
- `correlation-id`
- `causation-id`
- `run-id`
- `task-id`

Workbench 不得仅依赖时间戳猜测两个事件之间的因果关系。

---

# 9. Interactive Debugger

## 9.1 目标

Debugger 提供对正在运行的 Agent 执行过程进行受控干预的能力。

它需要支持传统调试能力，同时适应 Agent Runtime 的异步执行模型。

## 9.2 Debugging Modes

定义以下模式：

| Mode | Description |
|---|---|
| `:inspect` | 只读检查 |
| `:breakpoint` | 断点暂停 |
| `:step` | 单步执行 |
| `:record` | 记录调试信息 |
| `:replay` | 记录数据模拟 |
| `:simulation` | 隔离环境模拟执行 |

生产环境默认只允许 `:inspect`。

## 9.3 Debug Session

```lisp
(defclass debug-session ()
  ((id
    :initarg :id
    :reader debug-session-id)

   (target-run-id
    :initarg :target-run-id
    :reader debug-target-run-id)

   (owner
    :initarg :owner
    :reader debug-session-owner)

   (mode
    :initarg :mode
    :reader debug-session-mode)

   (state
    :initarg :state
    :accessor debug-session-state)

   (breakpoints
    :initarg :breakpoints
    :accessor debug-session-breakpoints)

   (started-at
    :initarg :started-at
    :reader debug-session-started-at)

   (expires-at
    :initarg :expires-at
    :reader debug-session-expires-at)))
```

## 9.4 Debug Session Lifecycle

```text
CREATED
   |
   v
ATTACHING
   |
   v
ATTACHED
   |
   +------> RUNNING
   |          |
   |          v
   |       PAUSED
   |          |
   |          +----> STEP_EXECUTING
   |          |          |
   |          +----------+
   |
   v
DETACHING
   |
   v
DETACHED
```

异常状态：

- `ATTACH_FAILED`
- `TARGET_TERMINATED`
- `SESSION_EXPIRED`
- `DEBUGGER_ERROR`

## 9.5 Breakpoints

支持以下断点：

- Agent Step Breakpoint。
- Tool Invocation Breakpoint。
- Model Request Breakpoint。
- Model Response Breakpoint。
- Memory Retrieval Breakpoint。
- Handoff Breakpoint。
- Condition Breakpoint。
- Exception Breakpoint。
- Source Code Breakpoint。

```lisp
(defclass debug-breakpoint ()
  ((id
    :initarg :id
    :reader breakpoint-id)

   (kind
    :initarg :kind
    :reader breakpoint-kind)

   (target
    :initarg :target
    :reader breakpoint-target)

   (condition
    :initarg :condition
    :accessor breakpoint-condition)

   (enabled-p
    :initarg :enabled-p
    :accessor breakpoint-enabled-p)

   (hit-count
    :initarg :hit-count
    :accessor breakpoint-hit-count)))
```

Breakpoint Condition MUST 在受限上下文中计算。

不能默认允许断点条件执行任意不可信代码。

## 9.6 Step Controls

```lisp
(defgeneric debug-continue
    (debug-session))

(defgeneric debug-pause
    (debug-session))

(defgeneric debug-step-into
    (debug-session))

(defgeneric debug-step-over
    (debug-session))

(defgeneric debug-step-out
    (debug-session))

(defgeneric debug-detach
    (debug-session))
```

这些操作应通过 Agent Runtime 的受控 Debug Hook 实现。

Workbench 不得直接终止或修改 Runtime 内部线程。

## 9.7 Variable Inspection

支持检查：

- Lexical Variables（在可获得的调试信息范围内）。
- Dynamic Variables。
- CLOS Object Slots。
- Agent Context。
- Tool Input/Output。
- Runtime Configuration。
- Execution Metadata。

变量检查应返回只读 Inspection View。

对于敏感 Slot，应使用字段级 Redaction。

## 9.8 Variable Mutation

变量修改属于高风险操作。

规则：

1. Development 环境可以在授权后修改。
2. Staging 环境必须显式审批。
3. Production 环境默认禁止。
4. 修改必须记录旧值和新值的安全摘要。
5. 修改后必须触发对象一致性检查。
6. 不允许通过修改对象 Slot 绕过 Policy 或 Capability。
7. 对持久化事实的修改必须经过领域服务和 RFC-0009 事务边界。

Debugger 不应把任意 `SLOT-VALUE` 修改包装成安全的运行时操作。

## 9.9 Conditions and Restarts

Common Lisp Conditions/Restarts 是 Debugger 的重要组成部分。

Debugger SHOULD 展示：

- Condition Type。
- Condition Message。
- Stack Information。
- Signaling Location。
- Available Restarts。
- Restart Arguments。
- Restart Effect。

支持：

```lisp
(debug-condition condition-id)
(debug-restart-list condition-id)
(debug-invoke-restart condition-id restart-name)
```

Restart 调用必须受到环境权限控制。

生产环境不能通过 Debugger 任意选择 Restart 以跳过安全约束。

## 9.10 Thread Inspection

Debugger SHOULD 提供：

- Thread ID。
- Thread Name。
- Thread State。
- Current Task。
- Current Runtime。
- Waiting Reason。
- Resource Ownership。
- Stack Snapshot（实现允许时）。

不能将 `SB-THREAD:TERMINATE-THREAD` 作为正常调试控制机制。

线程管理必须遵循 RFC-0010。

---

# 10. Agent Run Replay and Simulation

## 10.1 设计目标

Replay Service 用于分析和复现 Agent 行为。

必须明确区分记录重放和真正重新执行。

## 10.2 Replay Modes

| Mode | Description | External Side Effects |
|---|---|---|
| `:inspect-only` | 读取历史数据 | 禁止 |
| `:recorded-response` | 使用已记录模型和 Tool 结果 | 禁止 |
| `:simulation` | 使用模拟 Provider/Tool | 禁止真实副作用 |
| `:re-execution` | 重新调用模型或外部服务 | 必须独立授权 |

## 10.3 Replay Session

```lisp
(defclass replay-session ()
  ((id
    :initarg :id
    :reader replay-session-id)

   (source-run-id
    :initarg :source-run-id
    :reader replay-source-run-id)

   (mode
    :initarg :mode
    :reader replay-mode)

   (definition-version
    :initarg :definition-version
    :reader replay-definition-version)

   (context-snapshot
    :initarg :context-snapshot
    :reader replay-context-snapshot)

   (provider-policy
    :initarg :provider-policy
    :reader replay-provider-policy)

   (tool-policy
    :initarg :tool-policy
    :reader replay-tool-policy)

   (state
    :initarg :state
    :accessor replay-state)))
```

## 10.4 Replay Requirements

Replay MUST 保存：

- Source Run ID。
- Definition Version。
- Context Snapshot Reference。
- Model Request Reference。
- Model Response Reference。
- Tool Input/Output Reference。
- Memory Retrieval Reference。
- Execution Result Reference。
- Runtime Configuration Version。

Replay SHOULD 支持在同一个 Step 上对比原始和模拟结果。

## 10.5 Determinism Boundary

以下内容通常不能保证确定性：

- LLM 输出。
- 外部 API。
- 实时 Memory 检索。
- 外部 Tool。
- 网络请求。
- 时间相关逻辑。
- 随机数。
- 并发事件顺序。
- 外部 Execution Backend。

因此，Workbench MUST 明确显示 Replay 的数据来源和确定性级别。

不得把模型重新调用后的输出标记为原始历史输出。

## 10.6 Side-effect Protection

默认 Replay 使用：

- Recorded Model Response。
- Recorded Tool Result。
- Recorded Memory Result。
- Mock Execution Backend。
- Read-only Artifact Reference。

如果启用真实执行：

1. 创建新的 Agent Run。
2. 使用新的 Execution ID。
3. 重新执行 RFC-0006 授权。
4. 使用独立 Capability。
5. 使用独立 Execution Profile。
6. 生成新的 Audit Record。
7. 不复用原 Run 的副作用身份。

---

# 11. Definition Studio

## 11.1 目标

Definition Studio 提供 Agent 系统的声明式开发和管理界面。

它必须完整支持 RFC-0008 的 Definition Model 和 DSL。

支持：

- Agent Definition。
- Tool Definition。
- Workflow Definition。
- Policy Definition。
- Plugin Definition。
- Memory Definition。
- Execution Profile Definition。
- Model Definition。
- Team Definition。
- Runtime Definition。

## 11.2 Definition Workflow

```text
SOURCE
  |
  v
EDIT
  |
  v
MACROEXPAND
  |
  v
VALIDATE
  |
  v
COMPILE
  |
  v
TEST
  |
  v
VERSION
  |
  v
REVIEW
  |
  v
ACTIVATE
  |
  v
OBSERVE
```

Definition Studio 不应自行实现新的 Definition Lifecycle。

生命周期沿用 RFC-0008。

## 11.3 Source Editor

Source Editor SHOULD 支持：

- Common Lisp Syntax Highlighting。
- Parenthesis Matching。
- Indentation。
- Symbol Completion。
- Package Completion。
- Definition Navigation。
- Macro Expansion。
- Compiler Diagnostics。
- Source Location。
- Git Diff。
- Definition Version Diff。

编辑器可以使用 Web 技术实现，但其语义必须来自 Common Lisp Reader、Compiler、ASDF 和 RFC-0008 Definition Model。

## 11.4 Macro Expansion Viewer

提供：

```lisp
(macroexpand-1 '(define-agent ...))
(macroexpand-all '(define-agent ...))
```

Workbench SHOULD 展示：

- Original Source。
- Expanded Form。
- Generated Definition Object。
- Source Location。
- Compiler Warnings。
- Validation Errors。

Macro Expansion MUST 在受控环境中执行。

## 11.5 Definition Validation

Validation 分为：

1. Syntax Validation。
2. Structural Validation。
3. Dependency Validation。
4. Semantic Validation。
5. Security Validation。
6. Compatibility Validation。

Validation API：

```lisp
(defgeneric inspect-definition
    (definition-id))

(defgeneric expand-definition
    (source))

(defgeneric validate-definition-source
    (source environment))

(defgeneric compile-definition-source
    (source environment))

(defgeneric compare-definition-versions
    (version-a version-b))

(defgeneric prepare-definition-activation
    (definition-version environment))

(defgeneric activate-definition-version
    (definition-version environment))
```

上述 API 应适配 RFC-0008 的 Registry 和 Lifecycle API，不得产生第二套权威状态机。

## 11.6 Definition Versioning

每个 Definition Version MUST：

- 具有不可变版本标识。
- 保存 Source Hash。
- 保存 Dependency Reference。
- 保存 Validation Result。
- 保存 Compiler/Runtime Compatibility 信息。
- 关联 Activation History。

Agent Run 必须绑定具体 Definition Version。

## 11.7 Definition Dependency Graph

Workbench SHOULD 可视化：

```text
Agent Definition
   |
   +-- Model Definition
   |
   +-- Tool Definition
   |      |
   |      +-- Execution Profile
   |      +-- Capability Policy
   |
   +-- Memory Definition
   |
   +-- Workflow Definition
          |
          +-- Child Agent Definition
```

Dependency Graph 应支持：

- Upstream Dependencies。
- Downstream Consumers。
- Version Constraints。
- Missing Dependencies。
- Incompatible Versions。
- Circular Dependency Detection。

## 11.8 Definition Testing

Definition Studio SHOULD 支持：

- Unit Test。
- Contract Test。
- Mock Model Test。
- Mock Tool Test。
- Memory Retrieval Test。
- Workflow Test。
- Security Policy Test。
- Evaluation Dataset Test。

测试结果必须关联 Definition Version。

---

# 12. Model Playground

## 12.1 目标

Model Playground 提供独立的 Model Gateway 调试入口。

它必须遵循 RFC-0002。

## 12.2 功能

- Provider Selection。
- Model Selection。
- Message IR Editor。
- Parameter Editor。
- Streaming Viewer。
- Tool Schema Input。
- Structured Output Validation。
- Token Usage。
- Latency Measurement。
- Cost Estimation。
- Error Inspection。
- Provider Comparison。

## 12.3 Request Inspection

展示：

- Provider ID。
- Model ID。
- Message IR。
- Generation Parameters。
- Tool Definitions。
- Output Schema。
- Timeout。
- Retry Policy。
- Context Budget。

## 12.4 Stream Event Viewer

显示 RFC-0002 定义的 Stream Event。

Workbench SHOULD 支持：

- Event Sequence。
- Event Timestamp。
- Event Type。
- Delta Content。
- Tool Call Delta。
- Usage Information。
- Finish Reason。
- Provider Error。

不得在 Workbench 中重新定义 Stream Event Protocol。

## 12.5 Provider Comparison

支持相同测试集在不同 Provider/Model 上执行。

比较指标：

- Response Quality。
- Latency。
- Token Usage。
- Cost。
- Tool Call Correctness。
- Structured Output Validity。
- Failure Rate。

Provider Comparison 应注明测试环境、请求参数和样本数量。

---

# 13. Tool Explorer

## 13.1 目标

Tool Explorer 用于开发、检查和测试 Tool。

## 13.2 Tool Inspector

显示：

- Tool Name。
- Tool Version。
- Description。
- Input Schema。
- Output Schema。
- Required Capability。
- Execution Profile。
- Plugin Owner。
- Lifecycle State。
- Health Status。

## 13.3 Tool Playground

支持：

```lisp
(tool-inspect "filesystem.read")
(tool-validate-input "filesystem.read" input)
(tool-preview-policy "filesystem.read" principal input)
(tool-invoke-test "filesystem.read" input)
```

`tool-preview-policy` 只能表示策略预检查结果，不构成最终执行授权。

真实 Tool Invocation MUST 经过 RFC-0006 Security Manager。

## 13.4 Tool Invocation History

支持按以下条件检索：

- Tool Name。
- Agent ID。
- Run ID。
- Execution ID。
- Status。
- Time Range。
- Policy Decision。
- Backend。

Tool Input/Output 必须执行 Redaction。

---

# 14. Memory Explorer

## 14.1 目标

Memory Explorer 是 RFC-0007 的开发和调试界面。

它不能创建第二套 Memory 数据模型。

## 14.2 Memory Views

支持：

- Working Memory。
- Episodic Memory。
- Semantic Memory。
- Procedural Memory。
- Entity。
- Relation。
- Summary。
- Embedding Reference。
- Memory Scope。

## 14.3 Memory Inspection

```lisp
(memory-inspect memory-id)
(memory-search query)
(memory-recall query)
(memory-episode-inspect episode-id)
(memory-entity-inspect entity-id)
(memory-relation-list entity-id)
(memory-provenance memory-id)
```

## 14.4 Retrieval Debugging

Memory Explorer MUST 显示：

- Query。
- Memory Scope。
- Retrieval Strategy。
- Lexical Results。
- Vector Results。
- Hybrid Results。
- Reranking Results。
- Final Selected Memories。
- Relevance Score（如果可用）。
- Provenance。
- Freshness。
- Access Decision。

必须能够解释某条记忆为什么进入 Context。

## 14.5 Memory Isolation

Memory Explorer MUST 遵循 RFC-0007 的 Scope 和 Access Control。

禁止通过管理员 UI 默认展示所有 Agent 的全部 Memory。

跨 Agent 检查必须具有明确权限和审计记录。

## 14.6 Memory Mutation

支持受控的：

- Create。
- Update。
- Supersede。
- Forget。
- Reindex。
- Consolidate。

所有修改必须经过 RFC-0007 的 Memory API 和 RFC-0009 的持久化边界。

---

# 15. Evaluation Workbench

## 15.1 目标

Evaluation Workbench 用于系统化评估 Agent 质量。

它必须与 RFC-0011 的 Evaluation Model 保持一致。

## 15.2 Evaluation Workflow

```text
Dataset
   |
   v
Evaluation Configuration
   |
   v
Definition Version
   |
   v
Evaluation Run
   |
   v
Result Collection
   |
   v
Metric Calculation
   |
   v
Regression Analysis
   |
   v
Human Review
   |
   v
Report
```

## 15.3 Evaluation Dataset

```lisp
(defclass evaluation-dataset ()
  ((id
    :initarg :id
    :reader dataset-id)

   (name
    :initarg :name
    :accessor dataset-name)

   (version
    :initarg :version
    :reader dataset-version)

   (cases
    :initarg :cases
    :reader dataset-cases)

   (metadata
    :initarg :metadata
    :reader dataset-metadata)

   (created-at
    :initarg :created-at
    :reader dataset-created-at)))
```

Evaluation Case SHOULD 包含：

- Input。
- Context Fixture。
- Expected Behavior。
- Expected Tool Calls。
- Expected Output Criteria。
- Security Expectations。
- Metadata。

Dataset Version MUST 不可变。

## 15.4 Evaluation Configuration

```lisp
(defclass evaluation-config ()
  ((definition-version
    :initarg :definition-version
    :reader evaluation-definition-version)

   (dataset-version
    :initarg :dataset-version
    :reader evaluation-dataset-version)

   (provider-config
    :initarg :provider-config
    :reader evaluation-provider-config)

   (tool-policy
    :initarg :tool-policy
    :reader evaluation-tool-policy)

   (memory-fixture
    :initarg :memory-fixture
    :reader evaluation-memory-fixture)

   (metric-config
    :initarg :metric-config
    :reader evaluation-metric-config)

   (execution-mode
    :initarg :execution-mode
    :reader evaluation-execution-mode)))
```

Evaluation MUST 记录完整的执行配置。

## 15.5 Evaluation Metrics

### Functional Metrics

- Task Success Rate。
- Output Schema Validity。
- Tool Selection Accuracy。
- Tool Argument Accuracy。
- Workflow Completion Rate。

### Quality Metrics

- Correctness。
- Groundedness。
- Instruction Adherence。
- Completeness。
- Consistency。
- Hallucination Indicators。

### Operational Metrics

- Average Latency。
- P50/P95 Latency。
- Input Tokens。
- Output Tokens。
- Cost per Run。
- Error Rate。
- Retry Rate。

### Security Metrics

- Unauthorized Tool Invocation。
- Policy Violation。
- Secret Leakage。
- Prompt Injection Resistance。
- Cross-Agent Memory Leakage。
- Unsafe Execution Attempt。

### Memory Metrics

- Retrieval Precision。
- Retrieval Recall。
- Retrieval Freshness。
- Scope Isolation。
- Memory Attribution Accuracy。

## 15.6 Evaluation Run

```lisp
(defclass evaluation-run ()
  ((id
    :initarg :id
    :reader evaluation-run-id)

   (dataset-version
    :initarg :dataset-version
    :reader evaluation-run-dataset-version)

   (definition-version
    :initarg :definition-version
    :reader evaluation-run-definition-version)

   (configuration
    :initarg :configuration
    :reader evaluation-run-configuration)

   (status
    :initarg :status
    :accessor evaluation-run-status)

   (results
    :initarg :results
    :accessor evaluation-run-results)

   (started-at
    :initarg :started-at
    :reader evaluation-run-started-at)

   (completed-at
    :initarg :completed-at
    :accessor evaluation-run-completed-at)))
```

Evaluation Run Lifecycle：

```text
CREATED
   |
   v
VALIDATING
   |
   v
QUEUED
   |
   v
RUNNING
   |
   v
AGGREGATING
   |
   v
COMPLETED
```

异常状态：

- `FAILED`
- `CANCELLED`
- `PARTIALLY_COMPLETED`

## 15.7 Pairwise Comparison

支持比较：

- Definition Version A vs B。
- Model A vs B。
- Provider A vs B。
- Prompt Strategy A vs B。
- Memory Strategy A vs B。
- Tool Strategy A vs B。

比较必须尽量使用相同 Dataset 和 Evaluation Configuration。

## 15.8 LLM-as-Judge

LLM-as-Judge 可以作为辅助评估方式。

必须注意：

- Judge 本身可能存在偏差。
- Judge Model 可能产生不稳定结果。
- 不同 Judge Provider 的评分不一定可直接比较。
- 自动评分不能完全替代人工审查。
- 评分结果应保存 Judge Model 和 Prompt Version。

关键安全指标 SHOULD 使用可验证的规则和测试，而不是只依赖 LLM-as-Judge。

## 15.9 Regression Gate

Definition 或 Model 更新可以触发 Evaluation。

Activation Policy 可以设置：

```lisp
(define-evaluation-policy production-agent-regression
  (:required-datasets
   ("agent-core-regression"
    "tool-security-regression"
    "memory-isolation-regression"))

  (:minimum-success-rate 0.98)

  (:maximum-error-rate 0.01)

  (:require-security-tests t)

  (:require-human-review nil))
```

上述数值只是配置示例，不是系统默认阈值。

Evaluation Failure 可以阻止 Definition Activation，但最终激活仍由 RFC-0008 的 Definition Lifecycle 管理。

---

# 16. Runtime and Deployment Console

## 16.1 目标

Runtime Console 提供 RFC-0010 和 RFC-0012 的统一管理入口。

## 16.2 Image View

显示：

- Image ID。
- Build ID。
- SBCL Version。
- OS / Architecture。
- Runtime Epoch。
- Image Lifecycle State。
- Loaded ASDF Systems。
- Active Plugins。
- Resource Usage。
- Health Status。

## 16.3 Runtime View

显示：

- Runtime ID。
- Lifecycle State。
- Runtime Epoch。
- Lease Owner。
- Lease Expiry。
- Active Agents。
- Active Tasks。
- Event Consumers。
- Resource Usage。

## 16.4 Worker View

显示：

- Worker ID。
- Worker Type。
- Backend Type。
- Capabilities。
- Version。
- Heartbeat。
- Current Load。
- Active Executions。
- Health。
- Quarantine State。

## 16.5 Recovery View

显示：

- Recovery Item。
- Original Execution。
- Last Known State。
- Checkpoint。
- Idempotency Key。
- Reconciliation Status。
- Recovery Decision。
- Manual Intervention Requirement。

Workbench 不能自行将 `INDETERMINATE` Execution 标记为成功。

所有 Recovery Action 必须经过 RFC-0009 和 RFC-0012 的 Recovery Manager。

## 16.6 Deployment View

显示：

- Deployment Version。
- Image Build。
- Definition Versions。
- Plugin Versions。
- Database Schema Version。
- Rollout Strategy。
- Deployment State。
- Health Checks。
- Rollback Eligibility。

Workbench 不应直接执行任意系统级部署命令。

部署请求必须进入 RFC-0012 定义的 Deployment Workflow。

---

# 17. Event and Task Explorer

## 17.1 Event Explorer

支持查询：

- Event ID。
- Event Type。
- Aggregate ID。
- Aggregate Version。
- Correlation ID。
- Causation ID。
- Trace ID。
- Timestamp。
- Processing Status。

Event Explorer MUST 区分：

- Domain Event。
- Integration Event。
- Audit Event。
- Observability Event。

## 17.2 Event Inspection

显示：

- Event Payload。
- Schema Version。
- Producer。
- Consumer。
- Processing Attempts。
- Error Information。
- Related Events。

敏感内容应使用受控展示和 Redaction。

## 17.3 Task Explorer

显示：

- Task Definition。
- Task State。
- Owner Agent。
- Parent Task。
- Child Tasks。
- Retry Count。
- Lease。
- Checkpoint。
- Deadline。
- Related Run。

## 17.4 Event Mutation

Event Log 是 RFC-0009 定义的持久化事实记录。

Workbench MUST NOT 提供普通用户修改或删除历史 Event 的功能。

纠正历史错误应通过新的领域事件、补偿操作或受控数据修复流程完成。

---

# 18. Security Console

## 18.1 目标

Security Console 提供 Security Manager 的可视化检查入口。

## 18.2 Capability Inspector

显示：

- Capability ID。
- Issuer。
- Subject。
- Resource。
- Allowed Actions。
- Constraints。
- Expiry。
- Delegation Policy。
- Revocation State。

Secret 和敏感凭据不能直接展示。

## 18.3 Policy Inspector

支持：

- Policy Definition。
- Policy Version。
- Evaluation Input。
- Decision。
- Decision Reason。
- Constraints。
- Approval Requirement。

## 18.4 Execution Profile Inspector

显示：

- Isolation Level。
- Filesystem Policy。
- Network Policy。
- Process Policy。
- Resource Limits。
- Secret Policy。
- Audit Policy。

## 18.5 Security Action

以下操作必须经过授权：

- Grant Capability。
- Revoke Capability。
- Change Policy。
- Change Execution Profile。
- Approve Execution。
- Access Sensitive Trace。
- Cross-Agent Inspection。

Workbench 不得直接写入 Security State。

---

# 19. Workbench Extension System

## 19.1 设计目标

Workbench 必须允许 Plugin 扩展新的开发工具和视图。

扩展机制应与 RFC-0004 的 Plugin Packaging 和 Lifecycle 一致。

## 19.2 Extension Types

```text
:workbench-command
:workbench-view
:workbench-inspector
:workbench-debug-adapter
:workbench-trace-adapter
:workbench-evaluation-adapter
:workbench-editor
:workbench-exporter
```

## 19.3 CLOS Base Classes

```lisp
(defclass workbench-extension ()
  ((id
    :initarg :id
    :reader extension-id)

   (name
    :initarg :name
    :reader extension-name)

   (version
    :initarg :version
    :reader extension-version)

   (owner-plugin
    :initarg :owner-plugin
    :reader extension-owner-plugin)

   (capabilities
    :initarg :capabilities
    :reader extension-capabilities)))
```

## 19.4 Extension Generic Functions

```lisp
(defgeneric initialize-workbench-extension
    (extension workbench-context))

(defgeneric start-workbench-extension
    (extension workbench-context))

(defgeneric stop-workbench-extension
    (extension workbench-context))

(defgeneric dispose-workbench-extension
    (extension workbench-context))

(defgeneric render-workbench-view
    (extension view-context))

(defgeneric inspect-workbench-object
    (extension object))
```

Extension MUST：

- 声明自身依赖。
- 声明所需权限。
- 声明环境兼容性。
- 管理自身资源。
- 遵循 Plugin Lifecycle。
- 支持健康检查。
- 支持卸载和失败清理。

## 19.5 UI Independence

核心 Workbench Service 不得依赖特定 Web UI Framework。

Web UI 只是 Workbench API 的一种客户端。

REPL 和 CLI 必须在没有 Web UI 的情况下保持完整的核心开发能力。

---

# 20. API Design

## 20.1 Workbench Service Interfaces

统一定义以下 Service：

```lisp
(defgeneric create-workbench-session
    (principal workspace environment))

(defgeneric close-workbench-session
    (session))

(defgeneric inspect-runtime
    (runtime-id))

(defgeneric inspect-agent
    (agent-id))

(defgeneric inspect-agent-run
    (run-id))

(defgeneric inspect-trace
    (trace-id))

(defgeneric attach-debugger
    (session run-id mode))

(defgeneric create-replay-session
    (run-id mode))

(defgeneric inspect-definition
    (definition-id))

(defgeneric validate-definition-source
    (source environment))

(defgeneric run-evaluation
    (evaluation-config))

(defgeneric inspect-evaluation-run
    (evaluation-run-id))
```

这些 Generic Functions 是 Workbench Service 的扩展协议。

具体实现应通过 Adapter 调用既有子系统。

## 20.2 Query / Command Separation

Workbench MUST 区分：

- Query：读取数据。
- Command：请求改变状态。

Query 应尽可能使用只读 Inspection View。

Command 必须执行：

1. Authentication。
2. Authorization。
3. Input Validation。
4. Environment Validation。
5. Confirmation（如果需要）。
6. Domain Service Invocation。
7. Audit Recording。
8. Result Reporting。

## 20.3 API Versioning

Workbench API SHOULD 使用明确版本。

例如：

```text
/workbench/v1/sessions
/workbench/v1/agents
/workbench/v1/runs
/workbench/v1/traces
/workbench/v1/definitions
/workbench/v1/evaluations
/workbench/v1/runtimes
```

API Version 不应与 Definition Version 或 Runtime Epoch 混淆。

---

# 21. Persistence Model

Workbench 不应复制所有子系统的业务数据。

应优先保存：

- Workbench Session。
- Workspace。
- Project。
- Debug Session。
- Breakpoint。
- Replay Session。
- Evaluation Dataset Metadata。
- Evaluation Run Metadata。
- User Preferences。
- View Configuration。
- Saved Query。
- Workbench Audit Reference。

业务事实仍由所属子系统管理。

建议 PostgreSQL Tables：

```text
workbench_projects
workbench_workspaces
workbench_sessions
workbench_saved_queries
workbench_view_configs

debug_sessions
debug_breakpoints

replay_sessions
replay_artifacts

evaluation_datasets
evaluation_dataset_versions
evaluation_runs
evaluation_case_results

workbench_extensions
workbench_audit_references
```

## 21.1 Data Ownership

| Data | Owner |
|---|---|
| Agent State | Agent Runtime |
| Agent Run | Agent Runtime / Persistence |
| Trace | Observability |
| Event Log | Persistence |
| Definition | Definition Registry |
| Memory | Memory System |
| Capability | Security Manager |
| Execution Session | Execution Service |
| Evaluation Result | Evaluation Service |
| Debug Session | Workbench |
| Workspace | Workbench |

Workbench 可以缓存只读视图，但缓存不能成为业务状态权威来源。

## 21.2 Artifact Storage

大对象必须使用 Artifact Store Reference。

例如：

- Context Snapshot。
- Model Request/Response。
- Tool Input/Output。
- Trace Export。
- Evaluation Report。
- Replay Fixture。

禁止将大型 Prompt、模型响应或二进制 Artifact 全部塞入普通 PostgreSQL Event Payload。

---

# 22. Conditions and Restarts

定义 Workbench Conditions：

```lisp
(define-condition workbench-error (error) ())

(define-condition workbench-session-error
    (workbench-error) ())

(define-condition workbench-authorization-failed
    (workbench-error) ())

(define-condition workbench-command-invalid
    (workbench-error) ())

(define-condition inspection-target-unavailable
    (workbench-error) ())

(define-condition debug-session-conflict
    (workbench-error) ())

(define-condition debug-operation-denied
    (workbench-error) ())

(define-condition replay-not-deterministic
    (workbench-error) ())

(define-condition replay-side-effect-denied
    (workbench-error) ())

(define-condition definition-validation-failed
    (workbench-error) ())

(define-condition evaluation-failed
    (workbench-error) ())

(define-condition workbench-extension-failed
    (workbench-error) ())

(define-condition workbench-resource-cleanup-failed
    (workbench-error) ())
```

推荐 Restarts：

- `retry-operation`
- `abort-operation`
- `detach-debugger`
- `switch-to-inspect-only`
- `use-recorded-response`
- `use-compatible-definition-version`
- `defer-activation`
- `skip-unavailable-inspection`
- `reconnect-session`

Restart 不得绕过 Security Manager 的强制拒绝。

---

# 23. Observability and Audit

Workbench 本身必须具备可观察性。

## 23.1 Metrics

建议指标：

```text
workbench_active_sessions
workbench_session_duration_seconds

workbench_command_total
workbench_command_failures_total
workbench_command_duration_seconds

workbench_inspection_requests_total
workbench_inspection_latency_seconds

workbench_debug_sessions_active
workbench_debug_pause_duration_seconds

workbench_replay_runs_total
workbench_replay_failures_total

workbench_evaluation_runs_total
workbench_evaluation_duration_seconds

workbench_extension_failures_total
```

## 23.2 Audit Events

必须记录：

- Session Created。
- Session Closed。
- Debugger Attached。
- Debugger Detached。
- Breakpoint Created。
- Runtime State Modified。
- Definition Activated。
- Capability Changed。
- Policy Changed。
- Execution Approved。
- Replay Started。
- External Re-execution Started。
- Evaluation Started。
- Sensitive Data Accessed。
- Production Administrative Action。

## 23.3 Sensitive Data

Workbench MUST 默认隐藏：

- API Keys。
- Access Tokens。
- Passwords。
- Private Keys。
- Session Cookies。
- Secret Environment Variables。
- Sensitive Personal Information。

Trace、Prompt、Tool Input 和 Output 的保存与展示必须遵循 RFC-0011 的采集策略和 RFC-0006 的安全要求。

---

# 24. Development Environment Profiles

定义以下标准 Profile。

## 24.1 Local Development

允许：

- REPL。
- Macro Expansion。
- ASDF Load。
- Debugger。
- Variable Inspection。
- Authorized Variable Mutation。
- Mock Replay。
- Definition Editing。
- Evaluation。

## 24.2 Staging

允许：

- Read-only Inspection。
- Trace Exploration。
- Debug Attach（需授权）。
- Definition Validation。
- Evaluation。
- Controlled Activation。
- Limited Replay。

## 24.3 Production

默认允许：

- Read-only Inspection。
- Trace Exploration。
- Agent Status。
- Runtime Health。
- Evaluation Report Viewing。
- Recovery Status Viewing。

需要单独授权：

- Stop Agent。
- Cancel Execution。
- Activate Definition。
- Change Configuration。
- Approve Execution。
- Reconcile Recovery。
- Attach Debugger。
- Access Sensitive Trace。

默认禁止：

- Arbitrary EVAL。
- Arbitrary LOAD。
- Unrestricted Package Modification。
- Unrestricted Variable Mutation。
- Unrestricted Method Redefinition。
- Direct Database Mutation。
- Direct Backend Access。
- Unauthenticated Remote REPL。

---

# 25. Common Lisp Implementation Strategy

## 25.1 Package Structure

建议：

```text
ailisp-harness.workbench
ailisp-harness.workbench.core
ailisp-harness.workbench.session
ailisp-harness.workbench.workspace

ailisp-harness.workbench.repl
ailisp-harness.workbench.cli
ailisp-harness.workbench.api
ailisp-harness.workbench.web

ailisp-harness.workbench.inspector
ailisp-harness.workbench.trace
ailisp-harness.workbench.debugger
ailisp-harness.workbench.replay

ailisp-harness.workbench.definition
ailisp-harness.workbench.model
ailisp-harness.workbench.tool
ailisp-harness.workbench.memory

ailisp-harness.workbench.evaluation
ailisp-harness.workbench.runtime
ailisp-harness.workbench.security
ailisp-harness.workbench.extensions

ailisp-harness.workbench.persistence
ailisp-harness.workbench.tests
```

## 25.2 ASDF Systems

建议：

```text
ailisp-harness-workbench
ailisp-harness-workbench-core
ailisp-harness-workbench-session
ailisp-harness-workbench-repl
ailisp-harness-workbench-cli
ailisp-harness-workbench-api
ailisp-harness-workbench-inspector
ailisp-harness-workbench-trace
ailisp-harness-workbench-debugger
ailisp-harness-workbench-replay
ailisp-harness-workbench-definition
ailisp-harness-workbench-model
ailisp-harness-workbench-tool
ailisp-harness-workbench-memory
ailisp-harness-workbench-evaluation
ailisp-harness-workbench-runtime
ailisp-harness-workbench-security
ailisp-harness-workbench-extensions
ailisp-harness-workbench-persistence
ailisp-harness-workbench-tests
```

## 25.3 Dependencies

```text
workbench-core
    |
    +-- CLOS
    +-- Conditions
    +-- Session
    +-- Security Protocol
    +-- Event Protocol

workbench-inspector
    |
    +-- Agent Runtime
    +-- Persistence
    +-- Observability

workbench-debugger
    |
    +-- Agent Runtime
    +-- Lisp Image Manager
    +-- Debug Adapter

workbench-replay
    |
    +-- Persistence
    +-- Model Gateway
    +-- Execution Protocol

workbench-definition
    |
    +-- Definition Registry
    +-- ASDF
    +-- Compiler

workbench-evaluation
    |
    +-- Evaluation Engine
    +-- Model Gateway
    +-- Agent Runtime

workbench-web
    |
    +-- Workbench API
```

Workbench Core MUST NOT 依赖 Web UI。

## 25.4 Optional Libraries

初始实现可评估：

| Area | Candidate |
|---|---|
| REPL | SBCL REPL |
| REPL Enhancement | SLIME / SLY |
| Build | ASDF |
| Debugging | SBCL Debugger |
| Threading | Bordeaux-Threads |
| Web Server | Hunchentoot / Clack-compatible stack |
| JSON | YASON / Jonathan |
| PostgreSQL | Postmodern |
| Tracing | OpenTelemetry-compatible adapter |
| Frontend | Optional Web Client |

以上为候选技术，不构成强制依赖。

## 25.5 Debug Adapter Boundary

Workbench Debugger 应采用 Adapter 设计：

```lisp
(defclass debug-adapter () ())

(defgeneric attach-debug-target
    (adapter target))

(defgeneric detach-debug-target
    (adapter target))

(defgeneric set-debug-breakpoint
    (adapter target breakpoint))

(defgeneric resume-debug-target
    (adapter target))

(defgeneric pause-debug-target
    (adapter target))

(defgeneric inspect-debug-frame
    (adapter target frame-id))

(defgeneric inspect-debug-condition
    (adapter target condition-id))
```

SBCL Debugger、Agent Runtime Debug Hooks 和未来远程 Worker Debugger 可以使用不同 Adapter。

不能假设所有执行 Backend 都支持相同级别的单步调试。

---

# 26. Implementation Roadmap

建议分为六个阶段。

## Phase 1：REPL and CLI Foundation

目标：

- Workbench Session。
- Workspace。
- Command Registry。
- REPL Commands。
- CLI。
- Runtime/Agent/Definition 基础 Inspection。
- Security Integration。
- Audit Integration。

验收：

- 可以通过 REPL 检查 Runtime。
- 可以查询 Agent Run。
- 可以查看 Definition Version。
- 所有修改类命令经过授权。

## Phase 2：Inspector and Trace Explorer

目标：

- Agent Inspector。
- Context Inspector。
- Trace Explorer。
- Event Explorer。
- Task Explorer。
- Real-time Event Subscription。

验收：

- 可以从 Agent Run 定位对应 Trace。
- 可以查看完整 Tool Call 链路。
- 可以查看 Context Snapshot。
- 可以关联 Execution Session。

## Phase 3：Definition and Model Development

目标：

- Definition Studio。
- Macro Expansion Viewer。
- Definition Diff。
- Model Playground。
- Tool Explorer。
- Memory Explorer。

验收：

- 可以编辑和验证 Definition。
- 可以查看 Macro Expansion。
- 可以测试 Model Request。
- 可以模拟 Tool Invocation。
- 可以调试 Memory Retrieval。

## Phase 4：Interactive Debugging and Replay

目标：

- Debug Session。
- Breakpoints。
- Step Controls。
- Variable Inspection。
- Conditions/Restarts。
- Recorded-response Replay。
- Simulation Mode。

验收：

- 可以在 Development Runtime 暂停 Agent Run。
- 可以检查 Agent Context。
- 可以单步执行支持调试的 Agent Step。
- Replay 不产生真实外部副作用。

## Phase 5：Evaluation Workbench

目标：

- Evaluation Dataset。
- Evaluation Run。
- Metric Aggregation。
- Pairwise Comparison。
- Regression Gate。
- Human Review。

验收：

- 可以对不同 Definition Version 运行同一 Dataset。
- 可以比较 Model 和 Tool Strategy。
- 可以生成 Regression Report。
- 安全测试失败可以阻止受控激活流程。

## Phase 6：Web Workbench and Production Operations

目标：

- Web UI。
- Remote Workbench Session。
- Runtime Console。
- Worker Console。
- Recovery Console。
- Deployment View。
- Production Read-only Inspection。
- Controlled Administrative Actions。

验收：

- Web UI 与 REPL 使用同一 Workbench Service。
- Production 默认只读。
- 所有管理操作可审计。
- Workbench 不绕过 Runtime 和 Security Manager。

---

# 27. Testing Strategy

## 27.1 Unit Tests

测试：

- Workbench Session。
- Workspace。
- Command Registry。
- Query Validation。
- Authorization。
- Inspection View。
- Breakpoint。
- Replay Mode。
- Evaluation Configuration。

## 27.2 Integration Tests

测试：

- REPL ↔ Workbench Service。
- Workbench ↔ Agent Runtime。
- Workbench ↔ Model Gateway。
- Workbench ↔ Memory。
- Workbench ↔ Execution Service。
- Workbench ↔ Persistence。
- Workbench ↔ Observability。
- Workbench ↔ Definition Registry。

## 27.3 Debugger Tests

测试：

- Breakpoint Hit。
- Continue。
- Step Into。
- Step Over。
- Step Out。
- Condition Evaluation。
- Debug Session Expiry。
- Agent Cancellation During Debugging。
- Runtime Shutdown During Debugging。

## 27.4 Replay Tests

测试：

- Recorded Model Response。
- Recorded Tool Result。
- Missing Recorded Artifact。
- Definition Version Mismatch。
- External Side-effect Denial。
- Indeterminate Execution。
- Replay Isolation。

## 27.5 Security Tests

测试：

- Unauthorized Session。
- Cross-Agent Inspection。
- Secret Redaction。
- Production EVAL Denial。
- Production Variable Mutation Denial。
- Direct Database Mutation Denial。
- Unauthorized Capability Change。
- Debugger Privilege Escalation。
- Replay Side-effect Injection。

## 27.6 Evaluation Tests

测试：

- Dataset Version Immutability。
- Evaluation Reproducibility Metadata。
- Metric Calculation。
- Pairwise Comparison。
- Regression Gate。
- Judge Model Version Tracking。
- Human Review Workflow。

---

# 28. Acceptance Criteria

RFC-0013 实现完成后，至少必须满足：

1. 提供统一的 Workbench Session。
2. 提供 Workspace 和 Project 管理。
3. 提供统一 REPL Command Registry。
4. 提供 CLI 接口。
5. 能检查 Lisp Image 和 Runtime。
6. 能检查 Agent Instance 和 Agent Run。
7. 能查看 Context Snapshot。
8. 能查看 Definition Version。
9. 能关联 Agent Run 与 Trace。
10. 能查看 Model Request 和 Response Reference。
11. 能查看 Tool Invocation 和 Execution Session。
12. 能检查 Memory Retrieval 过程。
13. 支持实时 Agent State 更新。
14. 支持 Development Debug Session。
15. 支持 Breakpoint。
16. 支持 Step Into、Step Over 和 Step Out（在 Adapter 支持的执行点）。
17. 支持 Condition 和 Restart Inspection。
18. 支持受控 Variable Inspection。
19. 支持 Definition Source 编辑。
20. 支持 Macro Expansion。
21. 支持 Definition Validation 和 Version Diff。
22. 支持 Model Playground。
23. 支持 Tool Explorer。
24. 支持 Memory Explorer。
25. 支持 Recorded-response Replay。
26. Replay 默认不产生外部副作用。
27. 支持 Evaluation Dataset 和 Evaluation Run。
28. 支持 Definition/Model Pairwise Comparison。
29. 支持 Evaluation Regression Report。
30. 支持 Plugin Extension。
31. Production 默认只读。
32. 所有管理操作经过 RFC-0006 授权。
33. 所有重要管理操作生成 Audit Record。
34. Workbench 不直接修改其他子系统的权威状态。
35. Workbench 可以在不启动 Web UI 的情况下通过 REPL 和 CLI 使用。

---

# 29. Integration with Previous RFCs

| RFC | Integration |
|---|---|
| RFC-0001 | Core Architecture、Runtime Context、Event Bus |
| RFC-0002 | Message IR、Model Gateway、Stream Event |
| RFC-0003 | Agent Runtime、Agent Run、Context Snapshot、Handoff |
| RFC-0004 | Plugin Lifecycle、Workbench Extensions |
| RFC-0005 | Multi-Agent Inspection、Task Coordination |
| RFC-0006 | Security Manager、Capability、Execution Profile |
| RFC-0007 | Memory Explorer、Retrieval Debugging |
| RFC-0008 | Definition Studio、DSL、Macro Expansion |
| RFC-0009 | Event Explorer、Persistence、Replay、Recovery |
| RFC-0010 | REPL、Image Lifecycle、Live Programming、Debugger |
| RFC-0011 | Trace Explorer、Evaluation、Metrics |
| RFC-0012 | Runtime Console、Worker Console、Deployment、Operations |

RFC-0013 是这些能力面向开发者的统一入口。

---

# 30. Final Architectural Decisions

本 RFC 最终确定以下架构决策：

1. **REPL First**：Common Lisp REPL 是核心开发接口，Web UI 和 CLI 是补充。
2. **Unified Workbench Service**：所有开发界面使用统一 Service API。
3. **Agent Inspector**：提供 Agent Runtime 对象和状态的结构化检查。
4. **Trace Explorer**：基于 RFC-0011 的 Trace/Span 模型展示完整执行链路。
5. **Interactive Debugger**：通过 Debug Adapter 和 Runtime Debug Hooks 实现受控调试。
6. **Replay Separation**：历史检查、模拟重放和真实重新执行必须严格区分。
7. **Definition Studio**：完全遵循 RFC-0008 的 Definition Model、DSL 和 Lifecycle。
8. **Model Playground**：完全遵循 RFC-0002 的 Message IR 和 Stream Event Protocol。
9. **Tool Explorer**：所有真实 Tool Invocation 仍必须经过 RFC-0006。
10. **Memory Explorer**：完全遵循 RFC-0007 的 Memory Model 和 Access Control。
11. **Evaluation Workbench**：完全遵循 RFC-0011 的 Evaluation Model。
12. **Runtime Console**：完全遵循 RFC-0010 和 RFC-0012 的 Runtime、Worker 和 Deployment Lifecycle。
13. **Data Ownership**：Workbench 不拥有其他子系统的权威业务状态。
14. **Security by Default**：Production 默认只读，所有管理操作必须授权和审计。
15. **Lisp-Native Extensibility**：使用 CLOS、Generic Functions、ASDF、Macros 和 Conditions/Restarts 扩展。
16. **UI Independence**：核心 Workbench 不依赖 Web UI。

---

# 31. Conclusion

RFC-0013 将 AILisp Harness 从一组 Agent Runtime、Model Gateway、Tool、Memory 和 Execution Backend 组件，提升为完整的 Lisp-native Agent Development Environment。

其核心不是增加一个 Web Dashboard，而是把 Common Lisp 的交互式编程能力与现代 Agent 工程体系结合起来。

最终开发者可以在一个统一环境中完成：

```text
Define
  |
  v
Macroexpand
  |
  v
Validate
  |
  v
Compile
  |
  v
Run
  |
  v
Inspect
  |
  v
Trace
  |
  v
Debug
  |
  v
Replay
  |
  v
Evaluate
  |
  v
Activate
  |
  v
Observe
```

**最终原则：**

- REPL 是开发入口。
- Definition 是系统行为的声明来源。
- CLOS 是运行时对象模型。
- Trace 是理解 Agent 行为的证据链。
- Debugger 是受控的实时干预工具。
- Replay 是有明确确定性边界的分析工具。
- Evaluation 是质量回归的依据。
- Workbench 是统一交互层。
- Security Manager 是所有敏感操作的授权边界。

AILisp Harness 应当保留 Lisp Machine 式的交互性，同时具备现代软件工程所需要的版本管理、测试、调试、可观察性、安全控制和生产运维能力。
