# RFC-0005: Multi-Agent Orchestration and Coordination

- **Status:** Draft
- **Version:** 0.1.0
- **Target Implementation:** Common Lisp / SBCL
- **Architecture:** Shared Runtime, Multi-Agent, Task-oriented Orchestration
- **Object Model:** CLOS
- **Persistence:** PostgreSQL
- **Dependencies:** RFC-0001, RFC-0002, RFC-0003, RFC-0004

---

# 1. Abstract

本 RFC 定义 AILisp Harness 的 Multi-Agent Orchestration and Coordination 架构。

目标是让多个 Agent 能够在共享 Runtime 中独立运行，并通过统一的 Task、Message、Handoff 和 Coordination Protocol 完成复杂任务。

系统需要支持：

1. 多 Agent 实例管理。
2. Agent 注册与发现。
3. Agent 身份、角色和能力描述。
4. 共享 Runtime 与独立 Agent Context。
5. Task 创建、分解、分配和调度。
6. Agent-to-Agent 消息通信。
7. Agent Handoff 和控制权转移。
8. 多 Agent 协作模式。
9. Agent Supervisor 和故障恢复。
10. 并行执行与资源协调。
11. 结果聚合和冲突解决。
12. 多 Agent 生命周期管理。
13. 协作过程的持久化和可观测性。

本 RFC 不要求多个 Agent 使用不同模型。多个 Agent 可以使用相同模型，也可以使用不同的 Model Provider、模型参数、Tools、Memory 和 Execution Backend。

**Multi-Agent 的核心是多个独立执行主体之间的任务分工和控制流协调，而不是简单增加模型调用次数。**

---

# 2. Design Principles

## 2.1 Shared Runtime, Independent Agents

多个 Agent 共享基础设施：

- Runtime Context。
- Model Gateway。
- Tool Registry。
- Memory Service。
- Execution Backend。
- Event Bus。
- Scheduler。
- Persistence。
- Security Manager。
- Observability。

但每个 Agent 保持独立的：

- Agent Definition。
- Agent Instance。
- Agent Context。
- Agent Run。
- Capabilities。
- Working Memory。
- Conversation History。
- Budget。
- Execution State。

共享服务不意味着共享内部状态。

```text
                   AILisp Harness Runtime
                            |
       +--------------------+--------------------+
       |                    |                    |
   Model Gateway        Tool Runtime         Memory Service
       |                    |                    |
       +--------------------+--------------------+
                            |
                     Multi-Agent Runtime
                            |
             +--------------+--------------+
             |              |              |
          Agent A         Agent B         Agent C
             |              |              |
        Agent Context  Agent Context  Agent Context
        Agent Run      Agent Run      Agent Run
        Capabilities   Capabilities   Capabilities
             |              |              |
             +--------------+--------------+
                            |
                     Task Coordinator
                            |
                     Shared Scheduler
```

## 2.2 Message-based Coordination

Agent 之间通过 Message Protocol 通信。

禁止默认直接修改其他 Agent 的内部状态。

例如，Agent A 不应直接修改 Agent B 的：

- Conversation History。
- Scratchpad。
- Internal State。
- Active Run。
- Tool Execution State。

需要共享的信息应通过明确的 Message、Task Result 或共享资源接口传递。

## 2.3 Task-oriented Execution

复杂工作应被建模为 Task，而不是一段无限增长的 Agent Conversation。

每个 Task 应具有：

- Task ID。
- Task Type。
- Input Schema。
- Output Schema。
- Dependencies。
- Assigned Agent。
- Execution State。
- Deadline。
- Budget。
- Retry Policy。
- Result。
- Error Information。

Agent 负责执行任务，Orchestrator 负责管理任务之间的关系。

## 2.4 Explicit Control Flow

Agent 之间的协作必须通过明确的控制流操作：

- Dispatch。
- Delegate。
- Message。
- Handoff。
- Await。
- Join。
- Cancel。
- Retry。
- Escalate。
- Complete。

不能仅依靠 Agent 在自然语言中描述“我已经把任务交给另一个 Agent”来代表实际的任务转移。

## 2.5 Bounded Autonomy

每个 Agent 的自主权必须受到以下约束：

- Agent Capability。
- Task Scope。
- Runtime Policy。
- Budget。
- Deadline。
- Tool Authorization。
- Delegation Policy。
- Recursion Depth。

Agent 可以提出任务分解和委派建议，但是否允许委派由 Orchestrator Policy 决定。

---

# 3. Scope

## 3.1 In Scope

本 RFC 定义：

- Multi-Agent Runtime。
- Agent Registry。
- Agent Descriptor。
- Agent Group。
- Agent Supervisor。
- Task Graph。
- Task Scheduler。
- Task Assignment。
- Agent Message Protocol。
- Message Router。
- Handoff。
- Delegation。
- Coordination Strategies。
- Parallel Execution。
- Result Aggregation。
- Conflict Resolution。
- Shared Resource Coordination。
- Failure Recovery。
- Multi-Agent Persistence。
- Observability。

## 3.2 Out of Scope

| 领域 | 规范 |
|---|---|
| 单个 Agent 生命周期和 Agent Loop | RFC-0003 |
| Plugin Packaging 和 Lifecycle | RFC-0004 |
| Model Provider 和 Message IR | RFC-0002 |
| Tool 执行与权限 | Tool Runtime / RFC-0006 |
| Memory 数据模型 | RFC-0007 |
| Execution Backend 安全隔离 | RFC-0006 |
| DSL 和宏 | RFC-0008 |
| 持久化和恢复 | RFC-0009 |

本 RFC 定义多 Agent 协作层，不重新实现单 Agent Runtime。

---

# 4. Terminology

| 名称 | 定义 |
|---|---|
| Agent | 独立的智能执行主体 |
| Agent Instance | Agent Definition 的运行实例 |
| Agent Group | 一组具有明确协作关系的 Agent |
| Agent Supervisor | 管理 Agent 运行和故障恢复的组件 |
| Orchestrator | 负责协调多个 Agent 和 Task 的控制组件 |
| Coordinator | 负责某个协作任务的协调角色 |
| Task | 一个有明确目标和结果的工作单元 |
| Task Graph | Task 之间的依赖关系图 |
| Task DAG | 无循环依赖的有向任务图 |
| Task Assignment | Task 与 Agent 的分配关系 |
| Message | Agent 之间的结构化通信消息 |
| Message Router | 消息路由组件 |
| Handoff | Agent 之间的显式控制权转移 |
| Delegation | Agent 将子任务委派给其他 Agent |
| Join | 等待多个并行 Task 的结果 |
| Aggregation | 将多个结果合并为统一结果 |
| Shared Context | 多个 Agent 可以访问的受控共享信息 |
| Agent Session | 一次多 Agent 协作会话 |
| Workflow | 描述任务执行流程的可执行结构 |

必须区分：

- Agent：谁执行工作。
- Task：需要完成什么工作。
- Run：某个 Agent 的一次执行。
- Message：Agent 如何通信。
- Workflow：Task 按什么流程组织。
- Orchestrator：谁负责协调。

---

# 5. Architecture Overview

## 5.1 Main Components

Multi-Agent Runtime 由以下组件组成：

```text
                 Multi-Agent Runtime
                          |
      +-------------------+-------------------+
      |                   |                   |
 Agent Registry      Task Coordinator     Message Router
      |                   |                   |
 Agent Factory       Task Scheduler       Message Bus
      |                   |                   |
      +-------------------+-------------------+
                          |
                    Agent Supervisor
                          |
              +-----------+-----------+
              |           |           |
           Agent A     Agent B     Agent C
              |           |           |
           Agent Runtime (RFC-0003)
                          |
                  Shared Runtime Services
                          |
       +------------------+------------------+
       |                  |                  |
   Model Gateway      Tool Runtime       Memory Service
```

## 5.2 Component Responsibilities

### Agent Registry

管理 Agent Definition、Agent Instance、Agent Capability 和 Agent Availability。

### Agent Factory

根据 Agent Definition 创建 Agent Instance。

### Task Coordinator

负责任务分解、分配、依赖管理和结果聚合。

### Task Scheduler

负责执行队列、并行度、优先级和资源调度。

### Message Router

负责消息投递、路由、关联和可靠性。

### Agent Supervisor

负责 Agent 健康状态、运行监控、异常恢复和生命周期管理。

### Orchestrator

负责整个多 Agent 协作流程的控制。

### Agent Runtime

每个 Agent 的实际执行引擎，由 RFC-0003 定义。

---

# 6. Agent Descriptor and Registry

## 6.1 Agent Descriptor

Agent 必须具有机器可读的能力描述。

```lisp
(defclass agent-descriptor ()
  ((agent-type
    :initarg :agent-type
    :reader agent-descriptor-type)

   (name
    :initarg :name
    :reader agent-descriptor-name)

   (description
    :initarg :description
    :reader agent-descriptor-description)

   (version
    :initarg :version
    :reader agent-descriptor-version)

   (capabilities
    :initarg :capabilities
    :reader agent-descriptor-capabilities)

   (input-schema
    :initarg :input-schema
    :reader agent-descriptor-input-schema)

   (output-schema
    :initarg :output-schema
    :reader agent-descriptor-output-schema)

   (supported-tasks
    :initarg :supported-tasks
    :reader agent-descriptor-supported-tasks)

   (resource-requirements
    :initarg :resource-requirements
    :reader agent-descriptor-resource-requirements)

   (metadata
    :initarg :metadata
    :reader agent-descriptor-metadata)))
```

Descriptor 是发现和选择 Agent 的基础，不包含 Agent 的私有运行状态。

## 6.2 Agent Registry

```lisp
(defclass agent-registry ()
  ((definitions
    :initform (make-hash-table :test #'equal)
    :reader agent-registry-definitions)

   (instances
    :initform (make-hash-table :test #'equal)
    :reader agent-registry-instances)

   (lock
    :initform (bt:make-lock "agent-registry")
    :reader agent-registry-lock)))
```

核心接口：

```lisp
(defgeneric register-agent-definition (registry definition))

(defgeneric unregister-agent-definition (registry agent-type))

(defgeneric register-agent-instance (registry instance))

(defgeneric unregister-agent-instance (registry agent-id))

(defgeneric find-agent-definition (registry agent-type))

(defgeneric find-agent-instance (registry agent-id))

(defgeneric discover-agents (registry
                             &key capabilities task-type availability))

(defgeneric list-agent-instances (registry
                                  &key state group-id))
```

## 6.3 Agent Selection

Agent Selection 根据以下因素决定目标 Agent：

1. Task Type。
2. Required Capabilities。
3. Agent Availability。
4. Agent State。
5. Current Load。
6. Resource Requirements。
7. Execution Budget。
8. Security Policy。
9. Routing Policy。

Agent 选择不能仅依赖自然语言描述的相似度。

语义匹配可以作为候选发现机制，但最终必须经过 Capability 和 Policy Validation。

---

# 7. Agent Group

## 7.1 Definition

Agent Group 是一组具有明确协作边界的 Agent。

```lisp
(defclass agent-group ()
  ((id
    :initarg :id
    :reader agent-group-id)

   (name
    :initarg :name
    :reader agent-group-name)

   (members
    :initarg :members
    :accessor agent-group-members)

   (coordinator
    :initarg :coordinator
    :accessor agent-group-coordinator)

   (coordination-strategy
    :initarg :coordination-strategy
    :accessor agent-group-strategy)

   (policy
    :initarg :policy
    :accessor agent-group-policy)

   (metadata
    :initarg :metadata
    :accessor agent-group-metadata)))
```

## 7.2 Group Types

初始支持：

- Static Group：成员固定。
- Dynamic Group：根据任务动态选择成员。
- Hierarchical Group：存在 Coordinator 和 Worker 层级。
- Peer Group：成员之间对等协作。

## 7.3 Group Membership

成员关系必须明确：

- Agent ID。
- Agent Role。
- Group Membership。
- Allowed Capabilities。
- Communication Policy。
- Task Assignment Policy。

一个 Agent 可以属于多个 Group，但其不同 Group 的权限不能自动合并成更高权限。

## 7.4 Group Lifecycle

```text
CREATED
   |
   v
INITIALIZED
   |
   v
ACTIVE
   |
   v
DRAINING
   |
   v
STOPPED
   |
   v
DISPOSED
```

Group 的停止不必然销毁成员 Agent。

Group 对 Agent 的生命周期控制必须由 Group Policy 明确决定。

---

# 8. Task Model

Task 是 Multi-Agent 系统最重要的协作抽象。

## 8.1 Task Object

```lisp
(defclass agent-task ()
  ((id
    :initarg :id
    :reader task-id)

   (type
    :initarg :type
    :reader task-type)

   (description
    :initarg :description
    :reader task-description)

   (input
    :initarg :input
    :accessor task-input)

   (output
    :initform nil
    :accessor task-output)

   (status
    :initform :created
    :accessor task-status)

   (parent-task-id
    :initarg :parent-task-id
    :initform nil
    :reader task-parent-id)

   (dependencies
    :initarg :dependencies
    :initform nil
    :accessor task-dependencies)

   (assigned-agent-id
    :initform nil
    :accessor task-assigned-agent-id)

   (priority
    :initarg :priority
    :initform 0
    :accessor task-priority)

   (deadline
    :initarg :deadline
    :initform nil
    :accessor task-deadline)

   (budget
    :initarg :budget
    :accessor task-budget)

   (retry-policy
    :initarg :retry-policy
    :accessor task-retry-policy)

   (result
    :initform nil
    :accessor task-result)

   (error
    :initform nil
    :accessor task-error)))
```

## 8.2 Task State Machine

```text
CREATED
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
   |           |
   |           v
   +-------- RUNNING
   |
   v
COMPLETED

Additional terminal states:
FAILED
CANCELLED
REJECTED
```

合法转换：

| From | To |
|---|---|
| CREATED | QUEUED |
| CREATED | REJECTED |
| QUEUED | ASSIGNED |
| QUEUED | CANCELLED |
| ASSIGNED | RUNNING |
| ASSIGNED | QUEUED |
| RUNNING | WAITING |
| RUNNING | COMPLETED |
| RUNNING | FAILED |
| RUNNING | CANCELLED |
| WAITING | RUNNING |
| WAITING | FAILED |
| WAITING | CANCELLED |

所有状态转换必须通过统一的 `transition-task-state`。

非法状态转换必须触发 Condition。

## 8.3 Task Hierarchy

复杂任务可以分解为子任务：

```text
Root Task
   |
   +---- Task A
   |       |
   |       +---- Task A1
   |       +---- Task A2
   |
   +---- Task B
   |
   +---- Task C
```

Task Parent 和 Child 之间必须保持明确关系。

子任务完成后，父任务根据其 Aggregation Policy 判断是否可以继续。

## 8.4 Task DAG

任务之间可以建立依赖关系：

```text
Task A --------+
               |
               v
            Task C ------> Task E
               ^
               |
Task B --------+

Task D ------------------> Task E
```

Scheduler 只能执行所有必需依赖均已完成的 Task。

Task Graph 默认必须是 DAG。

循环依赖必须在执行前检测并拒绝。

未来可以支持显式 Loop Workflow，但循环必须有终止条件、迭代预算和最大执行次数，不能通过普通 Task Dependency 隐式实现。

---

# 9. Task Coordinator

## 9.1 Responsibilities

Task Coordinator 负责：

- 创建 Task。
- 分解 Task。
- 建立依赖关系。
- 选择执行 Agent。
- 创建 Task Assignment。
- 监控执行状态。
- 处理失败和重试。
- 聚合 Task Result。
- 判断 Root Task 是否完成。

Coordinator 可以由专门的 Agent 实现，也可以由确定性程序实现。

**推荐默认使用确定性 Orchestrator 管理执行控制流，LLM Agent 负责提出任务分解、选择建议和结果解释。**

不能让 LLM 输出直接决定未经验证的任务执行和权限分配。

## 9.2 Task Decomposition

任务分解接口：

```lisp
(defgeneric decompose-task (coordinator task context))

(defgeneric validate-task-plan (coordinator plan))

(defgeneric commit-task-plan (coordinator plan))
```

任务分解结果：

```lisp
(defstruct task-plan
  root-task-id
  tasks
  dependencies
  assignments
  aggregation-policy
  budget
  metadata)
```

Task Plan 必须经过：

1. Schema Validation。
2. Dependency Validation。
3. Cycle Detection。
4. Capability Validation。
5. Budget Validation。
6. Policy Validation。

只有验证通过后才能提交执行。

## 9.3 Assignment

```lisp
(defstruct task-assignment
  id
  task-id
  agent-id
  assigned-at
  deadline
  capability-grants
  budget
  status
  idempotency-key)
```

一个 Task 默认只有一个 Active Assignment。

需要并行竞争、投票或多模型评审时，应创建多个独立的 Child Task，而不是让一个 Task 被多个 Agent 同时修改。

---

# 10. Task Scheduler

## 10.1 Responsibilities

Scheduler 管理：

- Ready Queue。
- Priority Queue。
- Concurrency Limits。
- Resource Constraints。
- Deadline。
- Retry。
- Cancellation。
- Waiting Tasks。
- Agent Availability。

## 10.2 Scheduling Policy

初始实现支持：

- FIFO。
- Priority-based。
- Capability-based。
- Deadline-aware。
- Resource-aware。

推荐采用：

```text
Task Priority
      |
      v
Dependency Readiness
      |
      v
Capability Matching
      |
      v
Agent Availability
      |
      v
Budget Validation
      |
      v
Assignment
```

## 10.3 Concurrency Limits

必须设置：

- Runtime 最大活动 Agent 数量。
- Runtime 最大活动 Task 数量。
- Agent 最大并发 Run 数量。
- Agent Group 最大并发 Task 数量。
- Tool 最大并发调用数量。
- Model Gateway 最大并发请求数量。
- Execution Backend 最大并发执行数量。

这些限制应由 Scheduler 和各资源服务共同执行。

不能仅通过 Agent Prompt 要求模型控制并发。

## 10.4 Resource Reservation

Task 可以声明资源需求：

```lisp
(defstruct task-resource-requirements
  model-class
  max-model-concurrency
  max-tool-concurrency
  memory-budget
  execution-profile
  timeout
  network-access)
```

Scheduler 在分配前进行资源检查。

资源不足时：

- 保留在队列。
- 降低优先级。
- 重新选择 Agent。
- 拒绝任务。

具体策略由 Scheduling Policy 决定。

---

# 11. Agent-to-Agent Message Protocol

## 11.1 Design

Agent 间通信使用独立的结构化 Message Protocol。

该协议与 RFC-0002 的 Model Message IR 不同。

RFC-0002 定义模型输入输出消息。

RFC-0005 定义 Agent 之间的控制消息和协作消息。

两者可以通过明确的 Adapter 转换，但不能直接混为一套数据结构。

## 11.2 Message Object

```lisp
(defstruct agent-message
  id
  session-id
  group-id
  conversation-id
  sender-agent-id
  recipient-agent-id
  recipient-group-id
  message-type
  correlation-id
  causation-id
  task-id
  run-id
  sequence
  created-at
  expires-at
  content-type
  payload
  trust-level
  metadata)
```

## 11.3 Message Types

初始支持：

| Type | 作用 |
|---|---|
| `:request` | 请求其他 Agent 执行工作 |
| `:response` | 返回请求结果 |
| `:inform` | 通知信息 |
| `:delegate` | 委派子任务 |
| `:handoff` | 转移控制权 |
| `:accept` | 接受任务 |
| `:reject` | 拒绝任务 |
| `:progress` | 进度通知 |
| `:question` | 请求补充信息 |
| `:cancel` | 取消任务 |
| `:interrupt` | 中断执行 |
| `:error` | 错误通知 |
| `:result` | 最终结果 |
| `:ack` | 消息确认 |

## 11.4 Message Payload

Payload 必须具有明确 Schema。

示例：

```lisp
(make-agent-message
 :id "msg-001"
 :sender-agent-id "research-agent"
 :recipient-agent-id "analysis-agent"
 :message-type :request
 :task-id "task-001"
 :content-type "application/json"
 :payload
 '(:objective "Analyze the research findings"
   :input-reference "artifact://research/001"))
```

实际持久化和跨进程传输时应使用版本化 DTO。

不能将任意 CLOS Object 直接作为网络消息传输。

## 11.5 Message Delivery Semantics

初始版本采用：

- At-least-once Delivery。
- Idempotent Message Handling。
- Explicit Acknowledgement。
- Correlation ID。
- Message Expiration。
- Duplicate Detection。

不承诺 Exactly-once Delivery。

消息接收端必须能够识别重复消息。

## 11.6 Message Ordering

消息顺序只在明确的 Ordering Scope 内保证。

推荐：

- 同一个 Conversation ID：按 Sequence 排序。
- 同一个 Task ID：按 Task Event Sequence 排序。
- 不同 Task：不保证全局顺序。

跨 Agent 的全局事件顺序应由 Event Log 的持久化序列或逻辑顺序信息表达，而不是依赖线程执行顺序。

---

# 12. Message Router

## 12.1 Responsibilities

Message Router 负责：

1. Agent 地址解析。
2. Group 地址解析。
3. Message Validation。
4. Capability Validation。
5. Message Delivery。
6. Acknowledgement。
7. Retry。
8. Duplicate Detection。
9. Expiration。
10. Correlation。
11. Dead Letter Handling。

## 12.2 Routing Targets

支持：

- Direct Agent Routing。
- Group Routing。
- Task-based Routing。
- Capability-based Routing。
- Coordinator Routing。
- Broadcast。
- Multicast。

Broadcast 和 Multicast 必须受到权限和消息范围限制，不能默认向所有 Agent 广播。

## 12.3 Routing API

```lisp
(defgeneric send-agent-message (router message))

(defgeneric receive-agent-message (router agent-id
                                   &key timeout))

(defgeneric route-agent-message (router message))

(defgeneric acknowledge-agent-message (router message-id agent-id))

(defgeneric retry-agent-message (router message-id))

(defgeneric dead-letter-message (router message reason))

(defgeneric subscribe-agent-messages (router agent-id handler))

(defgeneric unsubscribe-agent-messages (router subscription-id))
```

## 12.4 Router Architecture

初始版本不需要独立消息服务器。

可以基于 RFC-0001 Event Bus 和 PostgreSQL Message Store 实现：

```text
Agent A
   |
   v
Message Router
   |
   v
Message Store / Event Bus
   |
   v
Message Router
   |
   v
Agent B
```

当系统扩展到多个进程和远程 Worker 时，可以将 Message Transport 替换为 NATS、RabbitMQ 或其他消息系统。

Agent Message Protocol 不应依赖某个特定消息中间件。

---

# 13. Delegation and Handoff

## 13.1 Delegation

Delegation 表示 Agent 将一个子任务委派给其他 Agent。

Delegation 不必然转移父 Agent 的控制权。

例如：

```text
Coordinator Agent
       |
       +---- Delegate Task A -> Research Agent
       |
       +---- Delegate Task B -> Analysis Agent
       |
       +---- Wait for Results
       |
       +---- Aggregate
```

父 Agent 可以继续执行其他工作，也可以进入等待状态。

Delegation 必须创建正式的 Task Assignment。

## 13.2 Handoff

Handoff 表示执行控制权从一个 Agent Run 转移到另一个 Agent Run。

Handoff 必须遵循 RFC-0003。

```text
Agent A Run
    |
    v
Handoff Request
    |
    v
Validate Target Agent
    |
    v
Validate Capability Delegation
    |
    v
Create Checkpoint
    |
    v
Agent A Suspended
    |
    v
Agent B Run
    |
    v
Agent B Result
    |
    v
Resume Agent A (if requested)
```

## 13.3 Handoff Contract

```lisp
(defstruct agent-handoff-contract
  source-agent-id
  target-agent-id
  source-run-id
  target-task-id
  purpose
  input
  input-schema
  output-schema
  context-references
  capability-grants
  deadline
  budget
  idempotency-key)
```

必须遵守：

- 只传递完成目标所必需的信息。
- 不默认复制整个 Agent Context。
- 不默认传递 Secret。
- 不自动继承来源 Agent 的全部 Capability。
- 目标 Agent 必须重新进行权限验证。
- Handoff 必须具有明确的接受、拒绝和超时语义。
- 父 Run 的恢复必须基于 Checkpoint。

## 13.4 Handoff vs Delegation

| 对比 | Delegation | Handoff |
|---|---|---|
| 是否创建子任务 | 是 | 通常创建或关联任务 |
| 来源 Agent 是否继续运行 | 可以 | 默认暂停 |
| 控制权是否转移 | 不一定 | 是 |
| 是否需要 Checkpoint | 视情况 | 必须 |
| 是否返回结果 | 通常需要 | 根据 Contract |
| 是否恢复来源 Run | 不一定 | 可选 |

---

# 14. Coordination Strategies

多 Agent 不应该只有一种固定协作模式。

RFC-0005 定义统一的 Coordination Strategy Interface。

## 14.1 Strategy Interface

```lisp
(defclass coordination-strategy ()
  ((name
    :initarg :name
    :reader coordination-strategy-name)

   (policy
    :initarg :policy
    :reader coordination-strategy-policy)))

(defgeneric initialize-coordination (strategy context))

(defgeneric plan-coordination (strategy task context))

(defgeneric dispatch-coordination (strategy plan context))

(defgeneric collect-coordination-results (strategy plan context))

(defgeneric aggregate-coordination-results (strategy results context))

(defgeneric finalize-coordination (strategy context))
```

## 14.2 Sequential

顺序执行。

```text
Agent A
   |
   v
Agent B
   |
   v
Agent C
   |
   v
Final Result
```

适用：

- Research Pipeline。
- Code Review Pipeline。
- Multi-stage Analysis。
- Sequential Validation。

特点：

- 容易调试。
- 执行顺序明确。
- 适合存在强依赖的工作。

## 14.3 Parallel

并行执行。

```text
           Coordinator
                |
       +--------+--------+
       |        |        |
       v        v        v
    Agent A  Agent B  Agent C
       |        |        |
       +--------+--------+
                |
                v
           Aggregator
```

适用：

- 多来源研究。
- 多角度分析。
- 独立子任务。
- 并行数据处理。

必须设置并发和预算限制。

## 14.4 Hierarchical

层级协作。

```text
             Coordinator
                   |
          +--------+--------+
          |                 |
      Team Lead A       Team Lead B
          |                 |
      +---+---+         +---+---+
      |       |         |       |
      v       v         v       v
    Agent   Agent     Agent   Agent
```

适用：

- 复杂任务分解。
- 多阶段工作流。
- 大规模 Agent Team。

Coordinator 负责调度，Team Lead 负责局部协调。

## 14.5 Supervisor-Worker

Supervisor 分配任务，Worker 独立执行。

```text
            Supervisor
                 |
      +----------+----------+
      |          |          |
      v          v          v
   Worker A   Worker B   Worker C
      |          |          |
      +----------+----------+
                 |
            Supervisor
```

适用：

- 可并行任务。
- 批量处理。
- 代码生成与测试。
- 数据分析。

Supervisor 不应在没有明确收益的情况下反复重新规划所有任务。

## 14.6 Debate / Review

多个 Agent 独立提出结论，再通过评审流程进行验证。

```text
          Problem
              |
       +------+------+
       |      |      |
       v      v      v
    Agent A Agent B Agent C
       |      |      |
       +------+------+
              |
           Reviewer
              |
              v
          Final Result
```

适用：

- 复杂技术方案评估。
- 风险分析。
- 代码审查。
- 多假设验证。

必须避免把多个使用相同模型、相同上下文和相同检索来源的 Agent 误认为独立证据。

## 14.7 Blackboard

多个 Agent 通过受控的共享工作区协作。

```text
       Agent A
          |
          v
    Shared Blackboard
          ^
          |
       Agent B

          ^
          |
       Agent C
```

Blackboard 保存结构化中间产物，而不是任意共享内部 Scratchpad。

每个 Artifact 必须具有：

- ID。
- Version。
- Owner。
- Access Policy。
- Schema。
- Provenance。
- Created At。
- Updated At。

更新必须使用版本检查或其他并发控制机制。

## 14.8 Dynamic Collaboration

Orchestrator 根据任务状态动态调整参与 Agent。

允许：

- 增加 Agent。
- 移除空闲 Agent。
- 重新分配任务。
- 提升优先级。
- 触发人工审批。
- 更改 Aggregation Policy。

但动态变化必须留下可审计记录。

---

# 15. Result Aggregation

## 15.1 Aggregation Model

多个 Task 完成后，Coordinator 根据 Aggregation Policy 汇总结果。

```lisp
(defgeneric aggregate-results (aggregator tasks context))
```

初始支持：

- Concatenate。
- Structured Merge。
- Priority Selection。
- Voting。
- Consensus。
- Reviewer Approval。
- Custom Aggregator。

## 15.2 Result Object

```lisp
(defstruct agent-result
  id
  task-id
  agent-id
  run-id
  status
  output
  output-schema
  artifacts
  provenance
  confidence
  created-at
  metadata)
```

Confidence 是 Agent 自报或策略计算的辅助信息，不是经过校准的概率保证。

不能仅凭 Agent 自报 Confidence 决定结果可信度。

## 15.3 Result Validation

聚合之前必须：

1. 验证输出 Schema。
2. 验证 Task ID。
3. 验证结果来源。
4. 验证 Artifact Reference。
5. 检查重复结果。
6. 检查过期结果。
7. 检查结果完整性。

## 15.4 Conflict Resolution

多个 Agent 输出冲突时，可以采用：

- Re-run。
- Additional Research。
- Reviewer Agent。
- Evidence-based Ranking。
- Human Approval。
- Explicit Conflict Report。

不能默认通过简单多数投票认定事实。

对于事实性任务，来源质量、证据和独立验证应优先于投票数量。

---

# 16. Shared Context and Blackboard

## 16.1 Context Separation

必须区分三种 Context：

**Private Agent Context**

只属于特定 Agent Instance。

**Task Context**

属于某个 Task，允许被授权的参与者访问。

**Shared Group Context**

属于 Agent Group，遵循 Group Access Policy。

```text
Runtime Context
      |
      +---- Agent A Private Context
      |
      +---- Agent B Private Context
      |
      +---- Task Context
      |
      +---- Group Shared Context
```

## 16.2 Context Sharing

Agent 之间共享 Context 必须通过显式操作：

```lisp
(defgeneric publish-task-artifact (store task-id artifact))

(defgeneric retrieve-task-artifact (store task-id artifact-id))

(defgeneric share-agent-context (source target policy))

(defgeneric create-shared-context (group-id))

(defgeneric update-shared-context (context artifact
                                   &key expected-version))
```

共享对象必须经过 Schema Validation 和 Access Control。

## 16.3 Context Consistency

初始采用：

- Immutable Snapshot。
- Versioned Artifact。
- Optimistic Concurrency Control。
- Explicit Merge。

不采用多个 Agent 直接修改同一份可变 Lisp Object 的共享内存模型。

## 16.4 Prompt Injection Boundary

来自其他 Agent 的消息和 Artifact 也属于外部输入。

不能因为发送者是同一个系统中的 Agent，就自动赋予可信任等级。

每个共享内容必须保留来源、信任级别和权限信息。

---

# 17. Agent Supervisor

## 17.1 Responsibilities

Supervisor 负责：

- Agent Health Monitoring。
- Agent Lifecycle。
- Run Monitoring。
- Stuck Run Detection。
- Timeout Handling。
- Restart Policy。
- Task Recovery。
- Resource Monitoring。
- Failure Escalation。

## 17.2 Supervision Policy

初始支持：

```text
:never-restart
:on-failure
:limited-retry
:restart-with-backoff
:manual-recovery
```

Restart Policy 必须考虑：

- 失败原因。
- 是否存在不可逆副作用。
- 当前 Task 是否可恢复。
- Checkpoint 是否有效。
- 预算是否允许重试。

不能无条件重启失败的 Agent。

## 17.3 Agent Failure

当 Agent 失败：

1. 标记 Agent 状态。
2. 检查 Active Run。
3. 保存 Checkpoint。
4. 检查 Active Task。
5. 判断 Task 是否可恢复。
6. 重新分配或取消 Task。
7. 通知 Coordinator。
8. 发布事件。

如果 Agent 在执行外部副作用时崩溃，必须遵循 RFC-0003 的 Idempotency 和 Indeterminate Execution 处理规则。

---

# 18. Budget and Resource Management

## 18.1 Hierarchical Budget

多 Agent 系统必须采用分层预算。

```text
Runtime Budget
      |
      v
Session Budget
      |
      v
Group Budget
      |
      v
Task Budget
      |
      v
Agent Run Budget
      |
      v
Model / Tool / Execution Budget
```

子级预算不得突破父级剩余预算。

## 18.2 Budget Dimensions

支持：

- Model Input Tokens。
- Model Output Tokens。
- Model Requests。
- Tool Calls。
- Execution Time。
- Wall-clock Time。
- Memory。
- Network Usage。
- Child Task Count。
- Delegation Depth。
- Concurrent Runs。

## 18.3 Budget Allocation

Coordinator 可以给子任务分配预算。

```lisp
(defstruct coordination-budget
  max-child-tasks
  max-agent-runs
  max-model-requests
  max-input-tokens
  max-output-tokens
  max-tool-calls
  max-wall-clock
  max-recursion-depth)
```

所有预算应由 Runtime 统一计量。

不能仅依赖 Agent 自行报告的资源消耗。

## 18.4 Delegation Depth

默认设置最大 Delegation Depth。

例如：

```text
Coordinator
   |
   +---- Worker A
   |       |
   |       +---- Sub-worker A1
   |
   +---- Worker B
```

超过最大深度必须拒绝继续委派，或要求显式策略批准。

---

# 19. Security and Capability Delegation

## 19.1 Agent Identity

每个 Agent Instance 必须有独立身份。

至少包括：

- Agent ID。
- Agent Type。
- Runtime ID。
- Session ID。
- Group Membership。
- Capability Grants。
- Security Principal。

不能仅凭 Agent Name 进行权限判断。

## 19.2 Capability Delegation

委派任务时只能传递明确授权的 Capability。

权限遵循：

```text
Effective Child Capabilities
    =
Parent Capabilities
    INTERSECT
Delegation Policy
    INTERSECT
Target Agent Policy
```

子 Agent 不能获得超过委派方可委派范围的权限。

更高权限必须经过独立授权流程。

## 19.3 Tool Authorization

模型或 Agent 提出 Tool Call 不代表该操作已经授权。

每一次 Tool Invocation 都必须经过 Tool Runtime 的 Capability Authorization。

对于不可逆或高风险操作，可以要求用户审批。

## 19.4 Tenant Isolation

不同 Tenant 的 Agent、Task、Message、Artifact 和 Memory 必须隔离。

共享 Runtime 不等于共享业务数据。

任何跨 Tenant 通信必须通过显式授权的共享接口。

---

# 20. Persistence and Recovery

## 20.1 Persistent Objects

建议持久化：

```text
agent_groups
agent_group_members
agent_descriptors
agent_sessions
agent_messages
agent_tasks
task_dependencies
task_assignments
task_results
task_artifacts
coordination_plans
coordination_runs
agent_handoffs
agent_supervision_events
```

## 20.2 Message Persistence

Message Router 应支持持久化消息队列。

消息投递流程：

```text
Create Message
      |
      v
Persist Message
      |
      v
Publish Delivery Event
      |
      v
Resolve Recipient
      |
      v
Deliver Message
      |
      v
Recipient Acknowledgement
      |
      v
Mark Delivered
```

建议使用 Outbox / Inbox Pattern。

消息发送和业务状态更新应通过事务或可靠的 Outbox 机制协调。

## 20.3 Task Recovery

进程崩溃后：

1. 读取未完成 Task。
2. 检查 Task Assignment。
3. 读取 Agent Run Checkpoint。
4. 验证 Runtime 和 Schema Version。
5. 检查未完成的 Tool Execution。
6. 恢复可安全恢复的任务。
7. 对状态不确定的外部副作用进行 Reconciliation。
8. 通知 Supervisor 和 Coordinator。

不承诺 Exactly-once Task Execution。

通过 Idempotency、Deduplication 和状态核对降低重复副作用风险。

## 20.4 Event Sourcing Boundary

Agent Message、Task Transition 和 Coordination Event 可以采用 Append-only Event Log。

但不要求所有 Agent 内部状态都必须采用 Event Sourcing。

初始版本可以采用：

- PostgreSQL Current State Tables。
- Append-only Lifecycle Event Tables。
- Checkpoint Snapshots。
- Outbox / Inbox。

后续根据实际恢复需求扩展。

---

# 21. API Design

## 21.1 Agent Registry API

```lisp
(register-agent-definition registry definition)

(register-agent-instance registry instance)

(discover-agents registry
                 :capabilities '(:research :web-search))

(find-agent-instance registry agent-id)
```

## 21.2 Group API

```lisp
(defgeneric create-agent-group (runtime definition))

(defgeneric add-agent-to-group (group agent))

(defgeneric remove-agent-from-group (group agent))

(defgeneric start-agent-group (group))

(defgeneric stop-agent-group (group))

(defgeneric dispose-agent-group (group))
```

## 21.3 Task API

```lisp
(defgeneric create-task (coordinator specification))

(defgeneric decompose-task (coordinator task context))

(defgeneric submit-task (scheduler task))

(defgeneric assign-task (scheduler task agent))

(defgeneric execute-task (coordinator task))

(defgeneric cancel-task (coordinator task-id))

(defgeneric retry-task (coordinator task-id))

(defgeneric get-task (coordinator task-id))

(defgeneric get-task-result (coordinator task-id))
```

## 21.4 Coordination API

```lisp
(defgeneric create-coordination-run (orchestrator request))

(defgeneric plan-coordination (orchestrator run))

(defgeneric validate-coordination-plan (orchestrator plan))

(defgeneric execute-coordination (orchestrator plan))

(defgeneric suspend-coordination (orchestrator run-id))

(defgeneric resume-coordination (orchestrator run-id))

(defgeneric cancel-coordination (orchestrator run-id))

(defgeneric coordination-status (orchestrator run-id))
```

## 21.5 Message API

```lisp
(send-agent-message router message)

(receive-agent-message router agent-id)

(acknowledge-agent-message router message-id agent-id)

(route-agent-message router message)
```

## 21.6 Handoff API

```lisp
(agent-handoff source-agent target-agent
               :task task
               :context context
               :policy policy)
```

实际 Handoff 的 Checkpoint、状态转移和恢复由 RFC-0003 的 Agent Runtime 接口执行。

---

# 22. DSL

Multi-Agent DSL 应建立在 RFC-0008 的通用 DSL 基础之上。

示例：

```lisp
(define-agent-group research-team

  (:version "0.1.0")

  (:coordination :hierarchical)

  (:coordinator research-coordinator)

  (:members
    research-agent
    analysis-agent
    reviewer-agent)

  (:policy
    (:max-concurrency 3)
    (:max-delegation-depth 2)
    (:require-result-validation t))

  (:aggregation
    :reviewer-approval))
```

Task Workflow：

```lisp
(define-workflow research-workflow

  (:input-schema research-request-schema)

  (:tasks

    (research
      :agent research-agent
      :output research-result)

    (analysis
      :agent analysis-agent
      :depends-on (research)
      :output analysis-result)

    (review
      :agent reviewer-agent
      :depends-on (analysis)
      :output final-review))

  (:aggregation
    :structured-merge))
```

DSL 是声明式配置，不应在宏展开期间启动 Agent 或执行任务。

---

# 23. Example: Multi-Agent Research Workflow

假设用户提交：

> 研究一个技术领域，分析产业发展、竞争格局、技术风险，并生成最终研究报告。

可以组织成：

```text
                  User Request
                       |
                       v
                Coordinator Agent
                       |
                Task Decomposition
                       |
          +------------+------------+
          |            |            |
          v            v            v
     Research A   Research B   Research C
          |            |            |
          v            v            v
     Technology    Industry      Market
      Research     Research      Research
          |            |            |
          +------------+------------+
                       |
                       v
                 Analysis Agent
                       |
                       v
                 Review Agent
                       |
                       v
                 Final Report
```

执行步骤：

1. Orchestrator 创建 Root Task。
2. Coordinator 生成 Task Plan。
3. Validator 验证任务依赖和预算。
4. Scheduler 分配三个 Research Task。
5. Agent Group 并行执行。
6. Message Router 传递进度和结果。
7. Task Coordinator 收集结果。
8. Analysis Agent 进行综合分析。
9. Reviewer Agent 验证结论和证据。
10. Aggregator 生成最终报告。
11. Root Task 标记完成。

每个 Agent 有独立 Context，但通过 Task Artifact 共享经过授权的研究结果。

---

# 24. Error Handling

建议 Conditions：

```lisp
(define-condition orchestration-error (error)
  ((run-id :initarg :run-id
           :reader orchestration-error-run-id)))

(define-condition agent-not-registered (orchestration-error) ())

(define-condition agent-unavailable (orchestration-error) ())

(define-condition task-dependency-error (orchestration-error) ())

(define-condition task-cycle-detected (orchestration-error) ())

(define-condition task-assignment-failed (orchestration-error) ())

(define-condition message-delivery-failed (orchestration-error) ())

(define-condition message-expired (orchestration-error) ())

(define-condition coordination-budget-exceeded (orchestration-error) ())

(define-condition delegation-denied (orchestration-error) ())

(define-condition handoff-failed (orchestration-error) ())

(define-condition aggregation-failed (orchestration-error) ())

(define-condition agent-group-unavailable (orchestration-error) ())

(define-condition task-result-invalid (orchestration-error) ())
```

建议 Restarts：

```lisp
retry-task-assignment
reassign-task
skip-optional-task
reduce-concurrency
cancel-child-task
escalate-to-coordinator
request-human-approval
abort-coordination
```

Restart 必须经过安全检查，不能自动重试存在不确定外部副作用的操作。

---

# 25. Observability

## 25.1 Events

```text
agent.registered
agent.discovered
agent.group.created
agent.group.started
agent.group.stopped

task.created
task.decomposed
task.queued
task.assigned
task.started
task.waiting
task.completed
task.failed
task.cancelled

agent.message.created
agent.message.delivered
agent.message.acknowledged
agent.message.expired
agent.message.failed

agent.delegation.started
agent.delegation.completed
agent.handoff.started
agent.handoff.completed

coordination.started
coordination.planned
coordination.completed
coordination.failed
coordination.suspended
coordination.resumed

agent.supervisor.failure-detected
agent.supervisor.restarted
agent.supervisor.escalated

task.result.aggregated
task.result.conflict-detected
```

## 25.2 Trace Hierarchy

建议 Trace 结构：

```text
Coordination Run
    |
    +---- Root Task
    |        |
    |        +---- Agent A Run
    |        |        |
    |        |        +---- Model Exchange
    |        |        +---- Tool Invocation
    |        |
    |        +---- Agent B Run
    |        |
    |        +---- Agent C Run
    |
    +---- Aggregation Task
             |
             +---- Reviewer Run
```

所有相关事件必须包含：

- Coordination Run ID。
- Task ID。
- Agent ID。
- Agent Run ID。
- Message ID（适用时）。
- Trace ID。
- Correlation ID。
- Causation ID。

## 25.3 Metrics

```text
agent_instances_active
agent_runs_active
agent_runs_failed
agent_runs_completed

tasks_queued
tasks_running
tasks_waiting
tasks_failed
tasks_completed

task_queue_wait_seconds
task_execution_duration_seconds
task_retry_total

agent_messages_sent
agent_messages_delivered
agent_messages_failed
agent_message_delivery_latency_seconds

coordination_runs_active
coordination_runs_failed
coordination_duration_seconds

agent_group_concurrency
agent_model_token_usage
agent_tool_invocations
agent_delegation_depth
```

---

# 26. ASDF System Organization

建议：

```text
ailisp-harness-agent-registry
ailisp-harness-agent-groups
ailisp-harness-agent-supervisor
ailisp-harness-task-protocol
ailisp-harness-task-graph
ailisp-harness-task-scheduler
ailisp-harness-task-coordinator
ailisp-harness-agent-messaging
ailisp-harness-message-router
ailisp-harness-agent-handoff
ailisp-harness-coordination
ailisp-harness-aggregation
ailisp-harness-orchestration
ailisp-harness-orchestration-persistence
ailisp-harness-orchestration-tests
```

Package：

```text
ailisp-harness.multi-agent.protocol
ailisp-harness.multi-agent.registry
ailisp-harness.multi-agent.groups
ailisp-harness.multi-agent.supervisor
ailisp-harness.multi-agent.tasks
ailisp-harness.multi-agent.task-graph
ailisp-harness.multi-agent.scheduler
ailisp-harness.multi-agent.coordinator
ailisp-harness.multi-agent.messaging
ailisp-harness.multi-agent.router
ailisp-harness.multi-agent.handoff
ailisp-harness.multi-agent.strategies
ailisp-harness.multi-agent.aggregation
ailisp-harness.multi-agent.persistence
ailisp-harness.multi-agent.conditions
ailisp-harness.multi-agent.dsl
```

依赖方向：

```text
multi-agent.protocol
       |
       +---- registry
       |
       +---- tasks
       |       |
       |       +---- task-graph
       |       +---- scheduler
       |       +---- coordinator
       |
       +---- messaging
       |       |
       |       +---- router
       |
       +---- groups
       |
       +---- supervisor
       |
       +---- strategies
       |
       +---- aggregation
       |
       +---- orchestration
```

Multi-Agent 模块依赖 RFC-0003 的 Agent Runtime Protocol。

RFC-0003 不应反向依赖 Multi-Agent Orchestration 实现。

---

# 27. Concurrency Implementation

## 27.1 Initial Runtime

初始版本推荐：

- SBCL。
- Bordeaux-Threads。
- Shared Scheduler。
- PostgreSQL。
- RFC-0001 Event Bus。
- In-process Message Router。

不需要一开始引入独立消息集群。

## 27.2 Execution Model

每个 Agent Run 应由 Scheduler 管理。

```text
Task Scheduler
      |
      +---- Agent Run A
      |
      +---- Agent Run B
      |
      +---- Agent Run C
```

Agent Run 可以使用线程、任务队列或未来的异步执行抽象。

不要将 Agent 与某个永久线程绑定。

## 27.3 Shared State

共享数据必须使用明确的同步策略。

禁止依赖：

- 未保护的共享 Hash Table。
- 跨线程直接修改 CLOS Slot。
- 隐式动态变量传播。
- 全局可变 Conversation Context。

对于跨进程协作，必须通过持久化 Task、Message 和 Artifact 实现。

---

# 28. Testing Requirements

## 28.1 Unit Tests

必须测试：

- Agent Registry。
- Agent Discovery。
- Capability Matching。
- Group Membership。
- Task State Machine。
- Task Graph。
- Cycle Detection。
- Dependency Readiness。
- Task Assignment。
- Scheduler Ordering。
- Message Routing。
- Message Deduplication。
- Message Expiration。
- Message Acknowledgement。
- Handoff。
- Delegation。
- Parallel Execution。
- Result Aggregation。
- Budget Enforcement。
- Supervisor Restart Policy。
- Capability Delegation。

## 28.2 Integration Tests

至少包括：

**Scenario A: Sequential Coordination**

Agent A 完成任务后，将结果交给 Agent B。

**Scenario B: Parallel Coordination**

三个 Agent 并行完成独立子任务，再由 Coordinator 汇总。

**Scenario C: Failure Recovery**

Worker 失败后，Supervisor 恢复或重新分配 Task。

**Scenario D: Message Retry**

Message 重复投递时，Recipient 不重复执行副作用。

**Scenario E: Handoff**

Agent A 将控制权转移给 Agent B，之后根据结果恢复 Agent A。

**Scenario F: Budget Enforcement**

多个子 Agent 消耗共享预算，超过预算后系统阻止进一步执行。

**Scenario G: Security Isolation**

Agent A 无法读取 Agent B 的私有 Context，也不能使用未授权 Tool。

**Scenario H: Crash Recovery**

Runtime 崩溃后能够恢复未完成 Task，并正确处理状态不确定的外部执行。

## 28.3 Load Tests

测试：

- 多 Agent 并发运行。
- 大量 Task 入队。
- Message 高吞吐。
- Agent 频繁创建和销毁。
- Task 超时。
- Agent 失败风暴。
- Shared Resource Contention。
- 大量 Artifact 引用。

性能目标应在实现 Phase 1 后基于真实基准确定，不预先设定缺乏依据的吞吐量指标。

---

# 29. Acceptance Criteria

RFC-0005 实现完成必须满足：

1. 支持多个 Agent Instance 共享 Runtime。
2. 每个 Agent 拥有独立 Context 和 Run。
3. 支持 Agent Registry 和 Capability Discovery。
4. 支持 Static 和 Dynamic Agent Group。
5. 支持 Task 创建、分解和分配。
6. 支持 Task DAG 和循环依赖检测。
7. 支持依赖驱动的 Task Scheduling。
8. 支持并行和顺序执行。
9. 支持结构化 Agent-to-Agent Message。
10. 支持 Message Routing、Acknowledgement 和 Deduplication。
11. 支持 Delegation。
12. 支持 Handoff。
13. 支持多种 Coordination Strategy。
14. 支持 Result Aggregation 和 Conflict Resolution。
15. 支持共享 Task Artifact。
16. 支持 Agent Supervisor。
17. 支持分层 Budget。
18. 支持 Capability Delegation。
19. 支持 Task 和 Message 持久化。
20. 支持 Crash Recovery。
21. 支持完整的 Trace 和 Event Observability。
22. 不依赖某个具体 Model Provider。
23. 不依赖某个具体 Message Broker。
24. 不允许 Agent 通过直接修改其他 Agent 内部状态实现协作。

---

# 30. Implementation Roadmap

建议分五个阶段实现。

## Phase 1: Basic Multi-Agent Runtime

实现：

- Agent Registry。
- Agent Factory。
- Agent Group。
- Shared Runtime Integration。
- Agent Supervisor 基础接口。

验收：

能够在一个 Runtime 中创建和运行多个独立 Agent。

## Phase 2: Task Orchestration

实现：

- Task Model。
- Task State Machine。
- Task DAG。
- Task Scheduler。
- Task Assignment。
- Task Coordinator。

验收：

可以把一个 Root Task 分解为多个子任务并按依赖执行。

## Phase 3: Agent Messaging

实现：

- Agent Message Protocol。
- Message Router。
- Message Store。
- Acknowledgement。
- Deduplication。
- Direct Routing。
- Group Routing。

验收：

多个 Agent 能够通过结构化消息进行可靠协作。

## Phase 4: Coordination Strategies

实现：

- Sequential。
- Parallel。
- Hierarchical。
- Supervisor-Worker。
- Review。
- Result Aggregation。
- Blackboard。

验收：

可以使用不同策略完成复杂任务。

## Phase 5: Reliability and Scale

实现：

- Persistent Coordination。
- Crash Recovery。
- Advanced Supervisor。
- Dynamic Agent Selection。
- Resource-aware Scheduling。
- Remote Agent Worker。
- Distributed Message Transport。

验收：

支持跨进程和远程 Agent 协作。

---

# 31. Final Architectural Decisions

| Area | Decision |
|---|---|
| Runtime | Shared Runtime |
| Agent State | Independent Agent Instance |
| Execution | Independent Agent Run |
| Task Management | Explicit Task Model |
| Task Dependencies | DAG |
| Coordination | Strategy Pattern |
| Agent Discovery | Capability-based Registry |
| Scheduling | Shared Scheduler |
| Communication | Structured Message Protocol |
| Message Delivery | At-least-once + Idempotency |
| Handoff | RFC-0003 Handoff Contract |
| Shared Context | Versioned Artifacts |
| Aggregation | Pluggable Aggregator |
| Supervision | Agent Supervisor |
| Security | Capability Delegation |
| Persistence | PostgreSQL |
| Event System | RFC-0001 Event Bus |
| Initial Deployment | In-process Modular Monolith |
| Future Deployment | Distributed Agent Workers |

---

# 32. Relationship to Previous RFCs

```text
RFC-0001: Runtime Architecture
       |
       +--------------------------------+
       |                                |
       v                                v
RFC-0004: Plugin Lifecycle        RFC-0002: Model Gateway
       |                                |
       +----------------+---------------+
                        |
                        v
                RFC-0003: Agent Runtime
                        |
                        v
             RFC-0005: Multi-Agent
                 Orchestration
                        |
          +-------------+-------------+
          |             |             |
          v             v             v
       Task          Message       Coordination
      Scheduler      Router         Strategies
          |             |             |
          +-------------+-------------+
                        |
                        v
                 Shared Runtime
```

## 33. Final Architectural Principle

AILisp Harness 的 Multi-Agent 系统应遵循以下分工：

- Agent 负责智能决策和具体任务执行。
- Task 负责表达工作目标、输入、输出和依赖。
- Scheduler 负责资源和执行调度。
- Orchestrator 负责协作流程。
- Message Router 负责 Agent 之间的通信。
- Supervisor 负责故障检测和恢复。
- Runtime 负责共享基础设施。
- Security Manager 负责能力授权。
- Persistence 负责可恢复的执行状态。

**最重要的架构约束：Agent 是执行主体，Task 是协作单元，Message 是通信机制，Orchestrator 是控制平面。四者必须保持独立。**

系统应首先实现单机、多线程、共享 Runtime 的 Modular Monolith，再逐步演进到跨进程和分布式 Multi-Agent，而不是一开始就引入复杂的微服务和分布式消息架构。