# RFC-0015：Agent Workflow, Planning and Durable Execution

- **Status**: Draft
- **Version**: 0.1.0
- **Created**: 2026-12-22
- **Category**: Workflow / Planning / Orchestration / Durable Execution
- **Target Language**: Common Lisp
- **Primary Runtime**: SBCL
- **Object Model**: CLOS
- **Architecture**: Modular Monolith
- **Persistence**: PostgreSQL
- **Dependencies**: RFC-0001 ～ RFC-0014

---

## 1. 摘要（Abstract）

本文定义 AILisp Harness 的 Agent Workflow、Planning 和 Durable Execution 体系。

Agent Runtime（RFC-0003）负责单个 Agent Run 的执行循环；Multi-Agent Orchestration（RFC-0005）负责多个 Agent 之间的协调；Persistence and Recovery（RFC-0009）负责持久化状态、事件记录和恢复机制。

但复杂任务通常跨越多个 Agent Run、Tool Invocation、外部系统、人工审批和较长时间窗口。单个 Agent Loop 或简单的任务队列不足以可靠地管理这些任务。

例如：

- 研究一个复杂技术领域，分阶段完成资料收集、交叉验证、分析和报告。
- 让多个 Specialist Agent 分别研究，再由 Supervisor Agent 汇总。
- 执行需要人工审批的代码部署、文件修改或外部业务操作。
- 等待外部事件、用户回复或指定时间后继续任务。
- 执行持续数小时、数天甚至数周的工作流。
- 在 Runtime、Worker 或 Image 重启后，从上次确认的执行位置恢复。
- 当某个步骤失败时，执行重试、替代路径、补偿操作或人工介入。
- 对模型生成的计划进行验证、审批、版本固定和受控执行。

RFC-0015 建立统一的 Workflow and Durable Execution Engine，将以下能力纳入同一架构：

1. **Task Planning**：将复杂目标拆解为可验证的任务、步骤和依赖关系。
2. **Workflow Definition**：通过 Common Lisp DSL 定义静态和动态工作流。
3. **Workflow Orchestration**：支持 DAG、条件分支、循环、并行、子工作流和多 Agent 协作。
4. **Durable Execution**：将工作流状态、步骤结果和执行事件持久化。
5. **Long-running Execution**：支持等待、定时器、外部信号、暂停和恢复。
6. **Human-in-the-loop**：支持人工审批、任务确认、补充信息和人工接管。
7. **Failure Handling**：支持重试、超时、补偿、降级、恢复和人工介入。
8. **Workflow Versioning**：确保正在执行的工作流绑定不可变版本。
9. **Agent Integration**：将 Agent Run、Task、Tool、Memory、Execution Backend 纳入统一工作流。
10. **Observability and Testing**：集成 RFC-0011 的 Trace/Evaluation 和 RFC-0014 的测试、仿真及可靠性验证。

核心原则：

> Agent 负责理解和执行局部任务，Planner 负责形成任务计划，Workflow Engine 负责管理执行顺序和状态，Durable Execution 负责保证进程重启后可以安全恢复，Security Manager 负责授权，Human Approval 负责需要人工决策的关键边界。

---

# 2. 动机与问题定义（Motivation）

## 2.1 单个 Agent Run 不等于复杂任务

RFC-0003 定义的 Agent Run 适合执行一个相对完整的 Agent 任务。

但是复杂任务可能包含：

```text
Research Project
    |
    +-- Collect Requirements
    |
    +-- Research Technology A
    |
    +-- Research Technology B
    |
    +-- Compare Results
    |
    +-- Verify Sources
    |
    +-- Human Review
    |
    +-- Generate Final Report
    |
    +-- Publish Artifact
```

这里的每个步骤可能具有不同的执行主体：

- Agent。
- Tool。
- Workflow Service。
- External Worker。
- Human Operator。
- Scheduled Trigger。

这些步骤也可能具有不同的执行时间：

- 几毫秒的本地函数。
- 几秒的模型调用。
- 几分钟的外部执行。
- 数小时的仿真任务。
- 数天的人工审批等待。

因此，Workflow 必须是独立于 Agent Run 的持久化执行实体。

## 2.2 需要解决的问题

### Planning Problem

如何将自然语言目标转换成结构化、可验证和可执行的任务计划？

### Orchestration Problem

如何管理步骤依赖、并行执行、条件分支和跨 Agent 协作？

### Durability Problem

如何在进程崩溃、Worker 退出或 Runtime 重启后恢复执行？

### Coordination Problem

如何处理多个 Agent、Tool 和外部系统之间的执行关系？

### Human Approval Problem

如何在关键操作前暂停，等待人工审批，并确保审批与具体操作参数绑定？

### Failure Handling Problem

如何区分可重试错误、不可重试错误、已发生副作用但结果未知的错误，以及需要补偿的失败？

### Long-running Execution Problem

如何在长时间等待期间释放资源，并在未来事件到达时继续执行？

---

# 3. 设计目标与非目标（Goals and Non-goals）

## 3.1 Goals

RFC-0015 必须实现：

- 统一 Workflow Definition Model。
- 统一 Planning Model。
- Workflow DAG 和控制流。
- 多种 Workflow Step 类型。
- Workflow、Task、Agent Run 之间的关联。
- Durable Workflow Execution。
- Checkpoint 和 Recovery。
- Timer、Signal 和 External Event。
- Human Approval。
- Retry、Timeout 和 Compensation。
- Long-running Workflow。
- Workflow Versioning。
- Workflow Observability。
- Workflow Testing and Simulation。
- Lisp-native Workflow DSL。
- 与现有 Runtime、Persistence、Security 和 Plugin 架构集成。

## 3.2 Non-goals

本 RFC 不试图：

1. 替代 RFC-0003 的 Agent Loop。
2. 替代 RFC-0005 的 Multi-Agent Coordination。
3. 重新定义 RFC-0009 的持久化和事件日志协议。
4. 重新定义 RFC-0006 的 Security Manager。
5. 提供完整通用 BPMN 实现。
6. 强制引入 Temporal、Cadence 或其他外部 Workflow Engine。
7. 承诺所有外部副作用具有 Exactly-once Execution。
8. 将所有 Agent 规划逻辑固定为静态 DAG。
9. 让 LLM 自行控制持久化状态和安全权限。
10. 将长时间运行的 Workflow 绑定到某个 Lisp Thread 或 Image 进程。

初始实现采用 Common Lisp 原生 Workflow Engine + PostgreSQL Durable State。

---

# 4. 核心概念与职责边界（Core Concepts）

## 4.1 Workflow

Workflow 是一个具有明确目标、步骤、依赖、状态和生命周期的持久化执行单元。

Workflow 可以包含：

- Agent Task。
- Agent Run。
- Tool Invocation。
- Human Approval。
- Timer。
- External Signal。
- Conditional Branch。
- Parallel Branch。
- Sub-workflow。
- Compensation。
- Wait Operation。

Workflow 是业务执行过程的顶层协调实体。

## 4.2 Workflow Definition

Workflow Definition 是工作流的声明式定义。

它描述：

- Workflow 输入和输出。
- Steps。
- Dependencies。
- Control Flow。
- Retry Policy。
- Timeout Policy。
- Compensation Policy。
- Security Requirements。
- Human Approval Requirements。
- Version Constraints。

Workflow Definition 遵循 RFC-0008 的 Definition Registry 和 Versioning 规范。

## 4.3 Workflow Instance

Workflow Instance 是某个 Workflow Definition 的一次实际执行。

每个 Instance 必须绑定一个不可变的 Definition Version。

Workflow Instance 可以在不同 Runtime 和 Image 生命周期之间持续存在。

## 4.4 Workflow Step

Workflow Step 是 Workflow 中的一个执行单元。

例如：

- 调用 Agent。
- 调用 Tool。
- 执行 Lisp Function。
- 等待外部事件。
- 请求人工审批。
- 启动子 Workflow。

Step 是 Workflow 的最小编排单元，但不一定是最小执行单位。

例如，Agent Step 可以启动一个包含多个 Model Request 和 Tool Call 的 Agent Run。

## 4.5 Task

Task 是需要完成的具体工作单元。

Task 可以被 Agent、Worker 或外部执行主体执行。

Task 与 Workflow Step 的关系：

- 一个 Workflow Step 可以创建一个或多个 Task。
- 一个 Task 可以由一个 Agent Run 执行。
- 一个 Task 可以关联多个 Agent Run，例如失败后重新分配。
- 一个 Workflow 可以包含多个 Task。

Task 的业务状态遵循 RFC-0003 和 RFC-0009 的定义。

## 4.6 Durable Execution

Durable Execution 是一种执行模式：

> Workflow 的逻辑状态、关键执行结果和恢复所需信息必须持久化，使 Workflow 不依赖某个进程、线程或 Lisp Image 的持续存活。

Durable Execution 不意味着外部副作用天然只执行一次。

对于外部操作，必须结合 Idempotency Key、执行状态查询、Reconciliation 和 Compensation 处理不确定性。

## 4.7 Planning

Planning 是将目标转换为任务结构和执行策略的过程。

Planning 可以由：

- Deterministic Planner。
- Rule-based Planner。
- LLM-based Planner。
- Human Planner。
- Hybrid Planner。

完成。

Planner 产生 Plan，不直接拥有 Workflow Execution 权限。

---

# 5. 整体架构（Architecture）

## 5.1 Architecture Overview

```text
+-------------------------------------------------------------+
|                    Workflow Management                      |
|                                                             |
|  Workflow Registry       Workflow Inspector                 |
|  Workflow Versioning     Workflow Administration             |
+-------------------------------------------------------------+
|                    Planning Layer                           |
|                                                             |
|  Goal Interpreter        Plan Generator                      |
|  Plan Validator          Plan Optimizer                      |
|  Plan Approval           Plan Compiler                       |
+-------------------------------------------------------------+
|                  Workflow Orchestration                     |
|                                                             |
|  Workflow Engine         DAG Scheduler                       |
|  Step Dispatcher         Branch Evaluator                    |
|  Parallel Coordinator    Sub-workflow Manager                |
+-------------------------------------------------------------+
|                   Durable Execution                         |
|                                                             |
|  State Manager           Checkpoint Manager                  |
|  Event Processor         Recovery Manager                    |
|  Timer Service           Signal Service                      |
|  Retry Manager           Compensation Manager                |
+-------------------------------------------------------------+
|                  Human Interaction Layer                    |
|                                                             |
|  Approval Manager        Human Task Manager                  |
|  Notification Adapter    Escalation Manager                  |
+-------------------------------------------------------------+
|                  Execution Integrations                     |
|                                                             |
|  Agent Runtime           Tool Runtime                        |
|  Multi-Agent             Execution Backend                   |
|  Memory                  External Services                   |
+-------------------------------------------------------------+
|                  Persistence and Security                   |
|                                                             |
|  PostgreSQL              Event Log / Outbox                  |
|  Artifact Store          Security Manager                    |
+-------------------------------------------------------------+
```

## 5.2 核心模块

| Module | Responsibility |
|---|---|
| Workflow Registry | Workflow Definition 注册与查询 |
| Workflow Compiler | Definition 编译和结构验证 |
| Planner | 目标拆解和 Plan 生成 |
| Plan Validator | 计划验证和风险检查 |
| Plan Optimizer | 计划优化和执行约束 |
| Workflow Engine | Workflow 状态和控制流 |
| DAG Scheduler | Step 依赖和调度 |
| Step Dispatcher | Step 执行分配 |
| Durable State Manager | Workflow 持久化状态 |
| Checkpoint Manager | Checkpoint 创建和恢复 |
| Recovery Manager | 故障后的执行恢复 |
| Timer Service | 持久化定时任务 |
| Signal Service | 外部事件和信号 |
| Retry Manager | 重试策略 |
| Compensation Manager | 补偿操作 |
| Approval Manager | 人工审批 |
| Human Task Manager | 人工任务管理 |
| Workflow Observer | Trace 和 Metrics |
| Workflow Test Adapter | RFC-0014 测试集成 |

## 5.3 控制平面与执行平面

Workflow Engine 是控制平面，不直接承担所有具体工作。

```text
                 Workflow Engine
                        |
                        v
                 Step Dispatcher
                        |
       +----------------+----------------+
       |                |                |
       v                v                v
   Agent Runtime    Tool Runtime    Human Task
       |                |                |
       v                v                v
   Model Gateway   Execution Backend  Approval UI
       |
       v
   Agent Result
       |
       v
   Workflow State Update
```

Workflow Engine MUST 负责：

- 决定下一步执行什么。
- 检查 Step Dependencies。
- 检查 Workflow State。
- 管理执行预算和 Deadline。
- 处理重试和恢复。
- 处理人工审批。
- 保存执行状态。

Workflow Engine MUST NOT 绕过 RFC-0006 的 Security Manager。

---

# 6. Workflow Object Model

## 6.1 workflow-definition

```lisp
(defclass workflow-definition ()
  ((id
    :initarg :id
    :reader workflow-definition-id)

   (name
    :initarg :name
    :reader workflow-definition-name)

   (version
    :initarg :version
    :reader workflow-definition-version)

   (input-schema
    :initarg :input-schema
    :reader workflow-definition-input-schema)

   (output-schema
    :initarg :output-schema
    :reader workflow-definition-output-schema)

   (steps
    :initarg :steps
    :reader workflow-definition-steps)

   (dependencies
    :initarg :dependencies
    :reader workflow-definition-dependencies)

   (policies
    :initarg :policies
    :reader workflow-definition-policies)

   (metadata
    :initarg :metadata
    :reader workflow-definition-metadata)))
```

Workflow Definition 应保存规范化后的结构化表示，而不是仅依赖宏展开后的临时 Lisp 代码。

## 6.2 workflow-instance

```lisp
(defclass workflow-instance ()
  ((id
    :initarg :id
    :reader workflow-id)

   (definition-id
    :initarg :definition-id
    :reader workflow-definition-id-of)

   (definition-version
    :initarg :definition-version
    :reader workflow-version-of)

   (definition-hash
    :initarg :definition-hash
    :reader workflow-definition-hash)

   (status
    :initarg :status
    :accessor workflow-status)

   (input
    :initarg :input
    :reader workflow-input)

   (output
    :initarg :output
    :accessor workflow-output)

   (current-state
    :initarg :current-state
    :accessor workflow-current-state)

   (deadline
    :initarg :deadline
    :accessor workflow-deadline)

   (started-at
    :initarg :started-at
    :reader workflow-started-at)

   (completed-at
    :initarg :completed-at
    :accessor workflow-completed-at)

   (correlation-id
    :initarg :correlation-id
    :reader workflow-correlation-id)

   (metadata
    :initarg :metadata
    :accessor workflow-metadata)))
```

Workflow Instance 必须引用不可变 Definition Snapshot。

## 6.3 workflow-step-definition

```lisp
(defclass workflow-step-definition ()
  ((id
    :initarg :id
    :reader step-definition-id)

   (name
    :initarg :name
    :reader step-definition-name)

   (kind
    :initarg :kind
    :reader step-definition-kind)

   (dependencies
    :initarg :dependencies
    :reader step-definition-dependencies)

   (input-mapping
    :initarg :input-mapping
    :reader step-definition-input-mapping)

   (output-schema
    :initarg :output-schema
    :reader step-definition-output-schema)

   (retry-policy
    :initarg :retry-policy
    :reader step-definition-retry-policy)

   (timeout-policy
    :initarg :timeout-policy
    :reader step-definition-timeout-policy)

   (compensation
    :initarg :compensation
    :reader step-definition-compensation)

   (metadata
    :initarg :metadata
    :reader step-definition-metadata)))
```

## 6.4 workflow-step-instance

```lisp
(defclass workflow-step-instance ()
  ((id
    :initarg :id
    :reader step-instance-id)

   (workflow-id
    :initarg :workflow-id
    :reader step-instance-workflow-id)

   (definition-step-id
    :initarg :definition-step-id
    :reader step-instance-definition-step-id)

   (status
    :initarg :status
    :accessor step-instance-status)

   (attempt
    :initarg :attempt
    :accessor step-instance-attempt)

   (input
    :initarg :input
    :accessor step-instance-input)

   (output
    :initarg :output
    :accessor step-instance-output)

   (error
    :initarg :error
    :accessor step-instance-error)

   (started-at
    :initarg :started-at
    :accessor step-instance-started-at)

   (completed-at
    :initarg :completed-at
    :accessor step-instance-completed-at)

   (execution-reference
    :initarg :execution-reference
    :accessor step-instance-execution-reference)))
```

Step Instance 是一次具体执行的持久化记录。

## 6.5 plan

```lisp
(defclass execution-plan ()
  ((id
    :initarg :id
    :reader plan-id)

   (goal
    :initarg :goal
    :reader plan-goal)

   (steps
    :initarg :steps
    :reader plan-steps)

   (dependencies
    :initarg :dependencies
    :reader plan-dependencies)

   (assumptions
    :initarg :assumptions
    :reader plan-assumptions)

   (constraints
    :initarg :constraints
    :reader plan-constraints)

   (risk-assessment
    :initarg :risk-assessment
    :reader plan-risk-assessment)

   (estimated-cost
    :initarg :estimated-cost
    :reader plan-estimated-cost)

   (estimated-duration
    :initarg :estimated-duration
    :reader plan-estimated-duration)

   (status
    :initarg :status
    :accessor plan-status)

   (version
    :initarg :version
    :reader plan-version)))
```

Plan 必须是独立于 Workflow Instance 的对象。

Planner 可以生成多个候选 Plan，但只有经过验证并满足审批要求的 Plan 才能进入执行阶段。

## 6.6 workflow-checkpoint

```lisp
(defclass workflow-checkpoint ()
  ((id
    :initarg :id
    :reader checkpoint-id)

   (workflow-id
    :initarg :workflow-id
    :reader checkpoint-workflow-id)

   (sequence
    :initarg :sequence
    :reader checkpoint-sequence)

   (state-reference
    :initarg :state-reference
    :reader checkpoint-state-reference)

   (definition-hash
    :initarg :definition-hash
    :reader checkpoint-definition-hash)

   (event-position
    :initarg :event-position
    :reader checkpoint-event-position)

   (created-at
    :initarg :created-at
    :reader checkpoint-created-at)

   (metadata
    :initarg :metadata
    :reader checkpoint-metadata)))
```

Checkpoint 必须能够关联：

- Workflow Definition Version。
- Workflow State Version。
- Event Sequence。
- Completed Step Results。
- Pending Signals。
- Active Timers。
- Outstanding Approval Requests。
- Recovery Metadata。

Checkpoint 不是替代 RFC-0009 Event Log 的另一套事实来源。

---

# 7. Workflow State Machine

## 7.1 Workflow Instance States

```text
CREATED
   |
   v
VALIDATING
   |
   v
READY
   |
   v
RUNNING
   |
   +------> WAITING
   |           |
   |           +----> RUNNING
   |
   +------> PAUSED
   |           |
   |           +----> RUNNING
   |
   +------> COMPENSATING
   |           |
   |           +----> COMPENSATED
   |
   +------> COMPLETED
   |
   +------> FAILED
   |
   +------> CANCELLED
   |
   +------> TIMED_OUT
   |
   +------> MANUAL_INTERVENTION_REQUIRED
```

## 7.2 状态定义

| State | Meaning |
|---|---|
| `:created` | 已创建 |
| `:validating` | 正在验证输入和 Definition |
| `:ready` | 满足启动条件 |
| `:running` | 正在执行 |
| `:waiting` | 等待 Signal、Timer 或 Approval |
| `:paused` | 被显式暂停 |
| `:compensating` | 正在执行补偿 |
| `:completed` | 正常完成 |
| `:failed` | 执行失败 |
| `:cancelled` | 已取消 |
| `:timed-out` | Workflow Deadline 到期 |
| `:compensated` | 补偿流程完成 |
| `:manual-intervention-required` | 需要人工介入 |

## 7.3 Step States

```text
PENDING
   |
   v
READY
   |
   v
SCHEDULED
   |
   v
RUNNING
   |
   +----> WAITING
   |          |
   |          +----> RUNNING
   |
   +----> COMPLETED
   |
   +----> RETRY_WAIT
   |          |
   |          +----> READY
   |
   +----> FAILED
   |
   +----> CANCELLED
   |
   +----> TIMED_OUT
   |
   +----> INDETERMINATE
   |
   +----> SKIPPED
```

`INDETERMINATE` 表示系统无法确定外部副作用是否已经发生。

这类 Step 不得被简单地当作普通失败自动重试。

必须执行 Reconciliation，或者进入人工介入流程。

## 7.4 State Transition Rules

所有状态变化必须经过统一状态转换接口。

```lisp
(defgeneric transition-workflow-state
    (workflow target-state reason))

(defgeneric transition-step-state
    (step target-state reason))
```

状态转换必须：

- 验证当前状态。
- 验证目标状态。
- 检查版本和并发条件。
- 持久化新状态。
- 记录对应 Event。
- 更新关联资源。
- 触发后续调度。

并发状态更新必须使用乐观锁或数据库锁，防止多个 Worker 同时推进同一个 Workflow。

---

# 8. Planning Architecture

## 8.1 Planning Pipeline

```text
User Goal
    |
    v
Goal Interpretation
    |
    v
Constraint Extraction
    |
    v
Context Retrieval
    |
    v
Candidate Plan Generation
    |
    v
Plan Validation
    |
    v
Risk and Cost Assessment
    |
    v
Plan Optimization
    |
    v
Approval (if required)
    |
    v
Workflow Compilation
    |
    v
Workflow Execution
```

## 8.2 Goal Interpreter

Goal Interpreter 将自然语言目标转换成结构化任务目标。

需要识别：

- Primary Objective。
- Expected Outcome。
- Required Artifacts。
- Constraints。
- Deadline。
- Budget。
- Required Skills。
- Required Tools。
- Security Requirements。
- Human Approval Requirements。

Goal Interpreter 可以使用 Model Gateway，但输出必须经过 Schema Validation。

## 8.3 Planner Types

### Deterministic Planner

基于固定规则和算法生成计划。

适用于：

- 固定业务流程。
- 已知任务模板。
- 规则明确的操作。
- 标准化工作流。

### LLM Planner

使用模型分析目标、拆解步骤和生成候选执行计划。

适用于：

- 复杂研究任务。
- 不确定任务。
- 动态任务拆解。
- 多 Agent 分工。

### Hybrid Planner

结合确定性约束和 LLM 规划。

这是推荐的默认模式。

LLM 可以提出执行方案，但不能自行决定是否绕过预算、权限、审批或 Workflow Policy。

## 8.4 Planner Protocol

```lisp
(defgeneric interpret-goal
    (planner goal context))

(defgeneric extract-constraints
    (planner goal context))

(defgeneric generate-candidate-plans
    (planner goal constraints))

(defgeneric validate-plan
    (validator plan context))

(defgeneric assess-plan-risk
    (validator plan context))

(defgeneric optimize-plan
    (optimizer plan constraints))

(defgeneric approve-plan
    (approval-manager plan approval-context))

(defgeneric compile-plan
    (compiler plan))
```

## 8.5 Plan Validation

Plan Validator 必须检查：

1. 所有 Step 是否具有有效 ID。
2. Dependency 是否存在。
3. DAG 是否存在非法循环。
4. 输入输出 Schema 是否兼容。
5. Tool 是否存在。
6. Agent Definition 是否可用。
7. Capability 是否满足要求。
8. Execution Profile 是否满足限制。
9. Deadline 是否可行。
10. 预算是否超限。
11. 是否存在未声明的外部副作用。
12. 是否需要人工审批。
13. 是否存在无法处理的失败路径。
14. 是否存在未定义的 Compensation。

对于显式循环，应通过受控 Loop Construct 表达，而不是允许任意 Dependency Cycle。

## 8.6 Plan Optimization

Plan Optimizer 可以优化：

- Step Ordering。
- Parallelism。
- Agent Assignment。
- Model Selection。
- Tool Selection。
- Cost。
- Latency。
- Resource Consumption。

优化不得改变任务目标、安全约束和强制依赖关系。

## 8.7 Plan Risk Assessment

每个 Plan SHOULD 具有风险评估结果：

- `:low`
- `:medium`
- `:high`
- `:critical`

风险评估至少考虑：

- External Side Effects。
- Irreversibility。
- Data Sensitivity。
- Financial Impact。
- Security Impact。
- Execution Scope。
- Dependency Reliability。
- Recovery Complexity。

风险评估结果用于审批策略，不直接代替 RFC-0006 Policy Decision。

---

# 9. Workflow Definition and Control Flow

## 9.1 Workflow Model

Workflow 支持两种主要形式：

### Declarative Workflow

通过 DSL 明确声明执行结构。

适用于稳定、可复用和需要审计的流程。

### Dynamic Workflow

运行时根据任务结果和受控 Planner 生成后续步骤。

适用于开放式研究和不确定任务。

Dynamic Workflow 必须将新生成的步骤作为新的、经过验证的 Definition Fragment 或 Plan Revision 纳入持久化记录。

不能在恢复时重新运行 LLM 并假定它会生成相同计划。

## 9.2 Workflow Step Types

初始支持：

| Step Type | Description |
|---|---|
| `:function` | 执行受信任的 Lisp Function |
| `:agent` | 执行 Agent Run |
| `:tool` | 执行 Tool |
| `:parallel` | 并行执行多个分支 |
| `:sequence` | 顺序执行多个步骤 |
| `:condition` | 条件分支 |
| `:loop` | 有边界的循环 |
| `:subworkflow` | 启动子 Workflow |
| `:approval` | 等待人工审批 |
| `:signal` | 等待外部信号 |
| `:timer` | 等待指定时间 |
| `:transform` | 数据转换 |
| `:compensation` | 执行补偿操作 |
| `:human-task` | 等待人工完成任务 |

## 9.3 Sequence

```lisp
(define-workflow document-research
  (:steps
   (step collect-sources
     :type :agent)

   (step analyze-sources
     :type :agent
     :after (collect-sources))

   (step generate-report
     :type :agent
     :after (analyze-sources))))
```

## 9.4 Parallel Execution

```lisp
(define-workflow technology-comparison
  (:steps
   (parallel research
     (step research-a
       :type :agent
       :agent technology-researcher)

     (step research-b
       :type :agent
       :agent security-researcher)

     (step research-c
       :type :agent
       :agent performance-researcher))

   (step compare-results
     :type :agent
     :after (research))))
```

Parallel Step 必须具有：

- 最大并发数。
- 分支完成策略。
- 失败处理策略。
- 结果聚合策略。
- 分支取消策略。

支持：

- `:all`：等待所有分支。
- `:any`：任意一个成功即可满足完成条件。
- `:quorum`：达到指定成功数量。
- `:best-effort`：允许部分失败。

未完成分支是否继续执行必须由 Workflow Policy 明确决定。

## 9.5 Conditional Branch

```lisp
(define-workflow conditional-review
  (:steps
   (step analyze
     :type :agent)

   (condition review-required
     :after (analyze)

     (:when
      (>= (result-risk-level analyze) 3)
      (step human-review
        :type :approval))

     (:else
      (step automatic-review
        :type :agent)))))
```

Condition 应使用受控表达式和可验证的输入，不应直接执行模型生成的任意 Lisp Code。

## 9.6 Loop

```lisp
(define-workflow iterative-research
  (:steps
   (loop improve-report
     :max-iterations 5
     :until (report-quality-sufficient-p)

     (step research
       :type :agent)

     (step evaluate
       :type :agent))))
```

Loop 必须声明：

- 最大迭代次数。
- 终止条件。
- 每次迭代预算。
- 总 Deadline。
- 失败处理。

无限循环默认禁止。

## 9.7 Sub-workflow

```lisp
(define-workflow main-research
  (:steps
   (step research
     :type :subworkflow
     :workflow detailed-research)

   (step review
     :type :agent
     :after (research))))
```

Sub-workflow 必须：

- 具有独立 Workflow ID。
- 关联 Parent Workflow ID。
- 继承受限的安全上下文。
- 具有独立生命周期。
- 支持取消传播策略。
- 支持输出 Schema 验证。

---

# 10. Durable Execution Model

## 10.1 核心要求

Durable Workflow 不得依赖：

- Lisp Thread 长期存活。
- 某个 Runtime Instance 持续运行。
- 某个 Worker 进程持续运行。
- 某个 Agent Run 不间断执行。
- 内存中的闭包或动态变量保存唯一状态。

所有可恢复的执行进度必须能够从持久化状态重建。

## 10.2 Durable Step Boundary

每个 Step 执行必须划分为明确阶段：

```text
PENDING
   |
   v
CLAIMED
   |
   v
STARTING
   |
   v
EXECUTING
   |
   v
RESULT_RECORDED
   |
   v
COMMITTED
```

异常状态：

- `RETRY_PENDING`
- `FAILED`
- `CANCELLED`
- `INDETERMINATE`

核心规则：

**Step Result 必须先持久化，再允许后续依赖 Step 进入可执行状态。**

## 10.3 Execution Protocol

```text
1. Load Workflow State
2. Validate Workflow Version
3. Find Ready Steps
4. Acquire Step Lease
5. Validate Input
6. Authorize Execution
7. Persist Execution Intent
8. Dispatch Step
9. Execute Step
10. Collect Result
11. Persist Result
12. Commit Step State
13. Publish Step Completion Event
14. Evaluate Downstream Dependencies
15. Schedule Next Steps
```

如果系统在第 8～11 步之间崩溃，必须根据具体 Step 类型进行 Reconciliation。

不能假设没有收到结果就意味着执行没有发生。

## 10.4 Durable Function Requirements

对于 `:function` Step：

- Function 必须具有稳定的 Definition ID。
- Function Version 必须可追溯。
- 输入和输出必须可序列化。
- 不允许将唯一执行状态保存在全局动态变量中。
- 不允许依赖未持久化的闭包状态。
- 外部副作用必须通过明确的 Activity/Tool 边界执行。

对于长时间运行或具有副作用的 Function，建议包装成独立 Activity，而不是直接在 Workflow Engine 内执行。

## 10.5 Workflow State Persistence

Workflow State 必须持久化：

- Workflow Status。
- Current Step State。
- Step Attempt。
- Step Inputs。
- Step Outputs。
- Dependency State。
- Retry Schedule。
- Deadline。
- Pending Timer。
- Pending Signal。
- Approval State。
- Compensation State。
- Definition Version。
- State Version。

大型输出和二进制对象必须保存在 Artifact Store，通过 Reference 关联。

---

# 11. Durable Activities and Side Effects

## 11.1 Activity Model

Activity 是由 Workflow Engine 调度、由外部执行主体完成的具体工作。

例如：

- Agent Run。
- Tool Invocation。
- Process Execution。
- Browser Automation。
- Remote Worker Task。
- Database Operation。

Activity 与 Workflow Step 的区别：

- Step 定义工作流中的逻辑步骤。
- Activity 是该步骤实际发起的执行实例。

一个 Step 可以创建多个 Activity Attempt。

## 11.2 Activity Object

```lisp
(defclass workflow-activity ()
  ((id
    :initarg :id
    :reader activity-id)

   (workflow-id
    :initarg :workflow-id
    :reader activity-workflow-id)

   (step-id
    :initarg :step-id
    :reader activity-step-id)

   (attempt
    :initarg :attempt
    :reader activity-attempt)

   (activity-type
    :initarg :activity-type
    :reader activity-type)

   (idempotency-key
    :initarg :idempotency-key
    :reader activity-idempotency-key)

   (status
    :initarg :status
    :accessor activity-status)

   (input-reference
    :initarg :input-reference
    :reader activity-input-reference)

   (result-reference
    :initarg :result-reference
    :accessor activity-result-reference)

   (external-reference
    :initarg :external-reference
    :accessor activity-external-reference)

   (started-at
    :initarg :started-at
    :accessor activity-started-at)

   (completed-at
    :initarg :completed-at
    :accessor activity-completed-at)))
```

## 11.3 Idempotency

所有具有外部副作用的 Activity SHOULD 使用稳定 Idempotency Key。

建议：

```text
workflow-id
+ step-id
+ logical-operation-id
```

Attempt ID 不应默认包含在逻辑操作的幂等键中，否则每次重试都会生成新的操作身份。

具体执行尝试可以拥有独立 Attempt ID，但应继续引用同一个逻辑操作 Idempotency Key。

## 11.4 Exactly-once Semantics

系统不得宣称对任意外部系统实现 Exactly-once Execution。

推荐采用：

- At-least-once Dispatch。
- Idempotent Activity。
- Durable Intent。
- Result Persistence。
- External Reconciliation。
- Explicit Indeterminate State。

如果外部服务支持 Idempotency Key、Operation ID 或查询接口，应优先使用。

如果无法确认副作用是否发生，应进入 `:indeterminate`，不能自动重复执行高风险操作。

## 11.5 Activity Reconciliation

```lisp
(defgeneric reconcile-activity
    (activity external-context))

(defgeneric inspect-activity-status
    (activity external-context))

(defgeneric retry-activity
    (activity retry-context))

(defgeneric terminate-activity
    (activity reason))
```

Reconciliation 结果：

- `:completed`
- `:not-started`
- `:running`
- `:failed`
- `:indeterminate`
- `:manual-review`

---

# 12. Retry, Timeout and Compensation

## 12.1 Retry Policy

```lisp
(defclass retry-policy ()
  ((max-attempts
    :initarg :max-attempts
    :reader retry-max-attempts)

   (initial-delay
    :initarg :initial-delay
    :reader retry-initial-delay)

   (max-delay
    :initarg :max-delay
    :reader retry-max-delay)

   (backoff
    :initarg :backoff
    :reader retry-backoff)

   (jitter
    :initarg :jitter
    :reader retry-jitter)

   (retryable-errors
    :initarg :retryable-errors
    :reader retry-errors)

   (deadline
    :initarg :deadline
    :reader retry-deadline)))
```

支持：

- Fixed Delay。
- Exponential Backoff。
- Exponential Backoff with Jitter。
- Custom Retry Policy。

## 12.2 Retry Rules

以下错误通常可以考虑重试：

- Temporary Network Failure。
- Rate Limit。
- Provider Temporary Unavailable。
- Transient Database Error。
- Worker Temporarily Unavailable。

以下错误默认不自动重试：

- Invalid Input。
- Schema Violation。
- Authorization Denied。
- Capability Expired。
- Policy Denied。
- Permanent Configuration Error。
- Unsupported Operation。

重试必须同时受到：

- Maximum Attempts。
- Workflow Deadline。
- Activity Deadline。
- Budget。
- Retryable Error Classification。

约束。

## 12.3 Timeout Types

支持：

- Workflow Timeout。
- Step Timeout。
- Activity Timeout。
- Approval Timeout。
- Signal Timeout。
- Human Task Timeout。

Timeout 必须明确后续行为：

- Retry。
- Fail。
- Cancel。
- Escalate。
- Continue with Default。
- Manual Intervention。

对于高风险人工审批，默认不能将超时解释为自动批准。

## 12.4 Compensation Model

对于具有业务副作用的多步骤工作流，可以采用 Saga 风格补偿。

例如：

```text
Reserve Resource
      |
      v
Create Order
      |
      v
Process Payment
      |
      v
Deliver Service
```

如果后续步骤失败，系统可能需要：

```text
Cancel Order
      |
      v
Refund Payment
      |
      v
Release Resource
```

Compensation 不是数据库事务 Rollback。

它是一个新的、具有独立副作用和失败可能性的业务操作。

## 12.5 Compensation Policy

每个可补偿 Step 可以声明：

- Compensation Action。
- Compensation Input。
- Compensation Idempotency Key。
- Compensation Deadline。
- Compensation Retry Policy。
- Compensation Failure Policy。

Compensation MUST：

1. 使用独立 Activity。
2. 经过安全授权。
3. 记录执行结果。
4. 支持幂等。
5. 不假设一定成功。

## 12.6 Compensation Ordering

默认按照已成功完成的相关 Step 的逆序执行补偿。

对于并行分支，应根据明确的依赖和业务补偿规则决定顺序，不能简单地假设所有分支都存在全局线性顺序。

## 12.7 Compensation Failure

补偿失败时：

- 不得将 Workflow 标记为 `:compensated`。
- 必须记录失败的 Compensation Activity。
- 应尝试受策略允许的安全重试。
- 超出自动恢复范围后进入 `:manual-intervention-required`。

---

# 13. Human-in-the-loop and Approval

## 13.1 设计目标

Human-in-the-loop 允许 Workflow 在需要人工判断、授权或输入时暂停。

适用场景：

- 高风险 Tool 调用。
- 外部文件发布。
- 生产部署。
- 资金或资产操作。
- 重要数据删除。
- 研究结论审核。
- 不确定计划确认。
- 需要补充用户信息的任务。

## 13.2 Approval Model

```lisp
(defclass approval-request ()
  ((id
    :initarg :id
    :reader approval-id)

   (workflow-id
    :initarg :workflow-id
    :reader approval-workflow-id)

   (step-id
    :initarg :step-id
    :reader approval-step-id)

   (requested-by
    :initarg :requested-by
    :reader approval-requested-by)

   (approver-policy
    :initarg :approver-policy
    :reader approval-approver-policy)

   (action-summary
    :initarg :action-summary
    :reader approval-action-summary)

   (action-hash
    :initarg :action-hash
    :reader approval-action-hash)

   (status
    :initarg :status
    :accessor approval-status)

   (expires-at
    :initarg :expires-at
    :reader approval-expires-at)

   (decision
    :initarg :decision
    :accessor approval-decision)

   (decided-by
    :initarg :decided-by
    :accessor approval-decided-by)

   (decided-at
    :initarg :decided-at
    :accessor approval-decided-at)))
```

## 13.3 Approval States

```text
PENDING
   |
   +----> APPROVED
   |
   +----> REJECTED
   |
   +----> EXPIRED
   |
   +----> CANCELLED
   |
   +----> SUPERSEDED
```

## 13.4 Approval Binding

Approval MUST 绑定：

- Workflow ID。
- Step ID。
- Requested Action。
- Action Parameters Hash。
- Target Resource。
- Security Principal。
- Capability Scope。
- Expiration Time。
- Definition Version。

如果执行参数、目标资源、权限范围或关键上下文发生变化，原审批必须失效或重新审批。

不能将对某个操作的审批复用于另一个不同操作。

## 13.5 Approval Decision

支持：

- `:approve`
- `:reject`
- `:request-changes`
- `:request-information`
- `:delegate`

Delegate 必须满足审批策略和权限要求。

## 13.6 Approval API

```lisp
(defgeneric create-approval-request
    (manager workflow step action))

(defgeneric approve-request
    (manager approval principal decision))

(defgeneric reject-request
    (manager approval principal reason))

(defgeneric expire-approval
    (manager approval))

(defgeneric validate-approval
    (manager approval action-context))
```

## 13.7 Approval Security

Approval 不等同于 Capability。

审批仅表示某个主体对特定操作表达了允许意见。

实际执行仍必须经过 RFC-0006 的 Security Manager 和 Policy Evaluation。

审批不能扩大当前 Principal 的授权范围，也不能替代 Capability Validation。

## 13.8 Human Task

Human Task 与 Approval 不同。

Approval 是一个授权或决策请求。

Human Task 是需要人完成的工作，例如：

- 输入缺失信息。
- 审查报告。
- 修改任务参数。
- 提交外部系统资料。
- 处理异常。
- 确认业务结果。

Human Task 应支持：

- Assignment。
- Due Date。
- Priority。
- Status。
- Input Schema。
- Output Schema。
- Escalation Policy。
- Audit History。

## 13.9 Human Task Lifecycle

```text
CREATED
   |
   v
ASSIGNED
   |
   v
IN_PROGRESS
   |
   +----> COMPLETED
   |
   +----> REJECTED
   |
   +----> CANCELLED
   |
   +----> EXPIRED
```

## 13.10 Long-running Approval

Approval 等待期间：

- Workflow 状态变为 `:waiting`。
- 不应占用长期 Lisp Thread。
- 不应持有数据库事务。
- 必须持久化 Approval Request。
- 可以通过 Notification Adapter 通知审批人。
- 审批完成后通过 Signal Service 恢复 Workflow。

---

# 14. Timer, Signal and External Events

## 14.1 Timer Service

Timer 用于安排未来执行。

场景包括：

- 延迟执行。
- Retry Backoff。
- 定期任务。
- Approval Deadline。
- External Event Timeout。
- Scheduled Workflow。
- SLA Escalation。

Timer 必须持久化，不得依赖进程内 Timer 作为唯一调度依据。

## 14.2 Timer Object

```lisp
(defclass workflow-timer ()
  ((id
    :initarg :id
    :reader timer-id)

   (workflow-id
    :initarg :workflow-id
    :reader timer-workflow-id)

   (step-id
    :initarg :step-id
    :reader timer-step-id)

   (due-at
    :initarg :due-at
    :reader timer-due-at)

   (status
    :initarg :status
    :accessor timer-status)

   (idempotency-key
    :initarg :idempotency-key
    :reader timer-idempotency-key)))
```

## 14.3 Signal Service

Signal 用于接收外部事件并推进 Workflow。

例如：

- 用户提交审批。
- 外部 API 返回任务完成通知。
- Worker 报告执行结果。
- 文件上传完成。
- 支付状态发生变化。
- 监控系统报告异常。
- 外部业务系统发送 Webhook。

## 14.4 Signal Object

```lisp
(defclass workflow-signal ()
  ((id
    :initarg :id
    :reader signal-id)

   (workflow-id
    :initarg :workflow-id
    :reader signal-workflow-id)

   (signal-name
    :initarg :signal-name
    :reader signal-name)

   (payload
    :initarg :payload
    :reader signal-payload)

   (source
    :initarg :source
    :reader signal-source)

   (received-at
    :initarg :received-at
    :reader signal-received-at)

   (idempotency-key
    :initarg :idempotency-key
    :reader signal-idempotency-key)))
```

## 14.5 Signal Processing

Signal Processing 必须：

- 验证 Signal Source。
- 验证 Workflow Ownership。
- 验证 Payload Schema。
- 验证 Idempotency Key。
- 检查 Signal 是否过期。
- 防止重复处理。
- 记录处理结果。
- 通过 Workflow State Machine 推进状态。

## 14.6 Wait for Signal

```lisp
(define-workflow external-review
  (:steps
   (step submit-review
     :type :tool)

   (step wait-for-review
     :type :signal
     :signal "review.completed"
     :timeout "72h")

   (step finalize
     :type :agent
     :after (wait-for-review))))
```

Signal Wait 必须支持：

- 单次 Signal。
- 多种 Signal。
- 超时。
- 取消。
- 重复 Signal。
- 错误 Signal。
- Signal 到达时 Workflow 已终止。

---

# 15. Dynamic Planning and Workflow Evolution

## 15.1 Dynamic Plan Revision

复杂任务可能在执行过程中发现新的需求。

例如：

```text
Initial Plan
     |
     v
Research
     |
     v
New Dependency Discovered
     |
     v
Generate Plan Revision
     |
     v
Validate Revision
     |
     v
Approve if Required
     |
     v
Activate New Plan Revision
```

## 15.2 Plan Revision

```lisp
(defclass plan-revision ()
  ((id
    :initarg :id
    :reader plan-revision-id)

   (workflow-id
    :initarg :workflow-id
    :reader plan-revision-workflow-id)

   (base-revision
    :initarg :base-revision
    :reader plan-revision-base)

   (new-plan
    :initarg :new-plan
    :reader plan-revision-plan)

   (change-summary
    :initarg :change-summary
    :reader plan-revision-summary)

   (validation-result
    :initarg :validation-result
    :reader plan-revision-validation)

   (status
    :initarg :status
    :accessor plan-revision-status)))
```

## 15.3 Revision Rules

Plan Revision 必须：

1. 引用原始 Plan。
2. 保存变更内容。
3. 通过 Schema 和 Dependency Validation。
4. 重新计算成本和 Deadline。
5. 检查安全影响。
6. 需要时重新审批。
7. 生成不可变版本。
8. 保存激活事件。

## 15.4 Active Workflow Update

默认禁止直接覆盖正在执行的 Workflow Definition。

允许的更新方式：

- 创建 Plan Revision。
- 在允许的边界插入新 Step。
- 修改尚未执行且符合兼容策略的 Step。
- 创建新的 Sub-workflow。
- 取消旧 Workflow 并启动新 Workflow。

以下内容必须触发额外安全和兼容性验证：

- Security Policy。
- Capability Scope。
- Execution Profile。
- Approval Requirements。
- External Side Effect。
- 已经开始执行的 Activity。

## 15.5 Immutable Execution History

Plan Revision 不得修改历史执行事实。

已经完成的 Step、Approval、Activity 和 Compensation 记录必须保留。

---

# 16. Workflow Scheduling and Concurrency

## 16.1 Scheduler Responsibilities

Workflow Scheduler 负责：

- 查找 Ready Workflow。
- 查找 Ready Step。
- 检查依赖。
- 检查 Deadline。
- 检查 Resource Quota。
- 分配 Worker。
- 获取执行 Lease。
- 调度 Timer。
- 处理 Retry。
- 恢复失效执行。

## 16.2 Step Lease

Step Lease 用于防止多个 Worker 同时拥有同一 Step 的执行权。

Lease 至少包含：

- Workflow ID。
- Step ID。
- Owner ID。
- Lease Expiry。
- Epoch。
- Fencing Token。
- Heartbeat。

## 16.3 Lease Rules

1. 同一个 Step 在同一 Epoch 内只能有一个有效 Owner。
2. Lease 过期后可以被重新分配。
3. 新 Owner 必须使用更高 Fencing Token。
4. 旧 Owner 的延迟写入必须被拒绝。
5. 外部副作用仍必须依赖 Idempotency 和 Reconciliation。
6. Lease 不得被视为外部操作的 Exactly-once 保证。

## 16.4 Concurrency Limits

支持：

- Workflow-level Concurrency。
- Step-level Concurrency。
- Agent-level Concurrency。
- Tenant-level Concurrency。
- Resource-level Concurrency。

资源限制必须与 RFC-0006 和 RFC-0012 的资源管理体系一致。

## 16.5 Parallel Step Scheduling

并行分支应通过 Scheduler 统一管理。

Workflow Engine 不应为每个并行 Step 创建长期驻留的专属 Thread。

Worker 可以通过短生命周期执行任务，并在完成后释放资源。

---

# 17. Workflow Recovery

## 17.1 Recovery Principles

Workflow Recovery 必须遵循 RFC-0009 的持久化和恢复模型。

核心原则：

- PostgreSQL 是持久化事实来源。
- Event Log 是追加式执行历史。
- Workflow State 可以通过持久化状态和事件重建。
- Checkpoint 用于加速恢复。
- Activity Result 必须持久化。
- 未知外部副作用必须进行 Reconciliation。
- Recovery 不得绕过当前安全策略。

## 17.2 Recovery Pipeline

```text
Runtime Startup
      |
      v
Load Active Workflows
      |
      v
Inspect Workflow State
      |
      v
Inspect Step State
      |
      v
Inspect Active Leases
      |
      v
Inspect Pending Activities
      |
      v
Reconcile External Operations
      |
      v
Restore Timers and Signals
      |
      v
Restore Pending Approvals
      |
      v
Determine Recovery Action
      |
      v
Resume / Retry / Wait / Manual Review
```

## 17.3 Recovery Decisions

```lisp
(defgeneric classify-workflow-recovery
    (workflow recovery-context))

(defgeneric reconcile-workflow
    (workflow recovery-context))

(defgeneric resume-workflow
    (workflow recovery-context))

(defgeneric suspend-workflow
    (workflow reason))

(defgeneric fail-workflow
    (workflow reason))

(defgeneric require-manual-intervention
    (workflow reason))
```

Recovery Decision：

- `:safe-to-resume`
- `:safe-to-retry`
- `:wait-for-signal`
- `:reconcile-required`
- `:manual-intervention-required`
- `:terminal-failure`

## 17.4 Crash Windows

必须测试以下情况：

### Crash Before Activity Dispatch

如果执行 Intent 已持久化，但 Activity 尚未启动，应通过 Reconciliation 确认没有执行，再允许重试。

### Crash During Activity

如果外部 Activity 仍在运行，应通过外部 Execution Reference 查询状态。

### Crash After Side Effect but Before Result Persistence

这是最重要的不确定性窗口。

必须检查外部系统状态，不能直接重新执行。

### Crash After Result Persistence but Before Workflow Advancement

应从持久化结果继续推进后续 Step，不得重新执行已成功 Activity。

### Crash During Compensation

必须恢复 Compensation Activity，并根据外部结果判断是否需要继续。

## 17.5 Recovery and Security

恢复时必须重新验证：

- Principal。
- Capability。
- Capability Expiration。
- Revocation。
- Current Policy。
- Execution Profile。
- Target Resource。

历史审批不能自动替代当前授权验证。

如果安全策略发生变化，Workflow 应进入重新审批、等待或人工介入流程。

---

# 18. Multi-Agent Workflow Integration

## 18.1 Integration with RFC-0005

Workflow Engine 与 Multi-Agent Orchestration 的职责如下：

| Component | Responsibility |
|---|---|
| Workflow Engine | 跨步骤的持久化业务流程 |
| Multi-Agent Orchestrator | Agent 之间的协作和消息路由 |
| Agent Runtime | 单个 Agent Run |
| Task Manager | 具体 Task 的状态和所有权 |
| Scheduler | Workflow Step 和 Task 的调度 |

## 18.2 Agent Assignment

Workflow Step 可以指定：

- 固定 Agent Definition。
- Agent Role。
- Agent Team。
- Capability Requirement。
- Skill Requirement。
- Model Requirement。

动态 Agent Assignment 必须经过受控的选择策略。

## 18.3 Agent Step

```lisp
(step research
  :type :agent
  :agent research-agent
  :input
  (:topic workflow.input.topic)
  :output-schema research-result-schema)
```

Agent Step 启动时：

1. 创建 Task。
2. 绑定 Agent Definition Version。
3. 创建 Agent Run。
4. 传递 Workflow Context Reference。
5. 传递最小权限 Capability。
6. 执行 Agent Runtime。
7. 收集 Agent Result。
8. 验证输出。
9. 保存 Step Result。
10. 推进 Workflow。

## 18.4 Context Boundary

Workflow Context 不应自动成为 Agent 的全部 Prompt Context。

应根据 Step Input Mapping 构建最小必要上下文。

不同 Agent 之间默认不共享全部 Memory。

Memory Scope 仍遵循 RFC-0007 的隔离规则。

## 18.5 Agent Failure

当 Agent Run 失败时，Workflow Engine 根据策略决定：

- Retry Agent Run。
- 创建新的 Agent Assignment。
- 调用备用 Agent。
- 修改 Plan。
- 请求人工帮助。
- 终止 Workflow。

如果 Agent 已经产生外部副作用，必须先完成 Reconciliation，再决定是否重新分配。

---

# 19. Budget, Deadline and Resource Management

## 19.1 Budget Model

Workflow 可以定义全局预算：

- Model Token Budget。
- Model Cost Budget。
- Tool Invocation Budget。
- Execution Time Budget。
- Worker Resource Budget。
- External API Budget。
- Human Approval Deadline。

## 19.2 Budget Object

```lisp
(defclass workflow-budget ()
  ((max-model-tokens
    :initarg :max-model-tokens
    :reader budget-max-model-tokens)

   (max-model-cost
    :initarg :max-model-cost
    :reader budget-max-model-cost)

   (max-tool-calls
    :initarg :max-tool-calls
    :reader budget-max-tool-calls)

   (max-duration
    :initarg :max-duration
    :reader budget-max-duration)

   (max-concurrency
    :initarg :max-concurrency
    :reader budget-max-concurrency)

   (current-usage
    :initarg :current-usage
    :accessor budget-current-usage)))
```

## 19.3 Budget Enforcement

预算必须在调度和执行边界检查。

不能只依赖 Agent Prompt 要求模型节省 Token 或减少 Tool 调用。

当预算不足时，支持：

- `:stop`
- `:pause`
- `:degrade`
- `:request-approval`
- `:switch-to-approved-alternative`

预算扩大必须经过明确授权。

## 19.4 Deadline Propagation

Workflow Deadline 应传递到 Step 和 Activity。

子任务的 Deadline 不得超过其父 Workflow 的剩余 Deadline，除非通过明确的业务策略重新安排。

## 19.5 Long-running Resource Management

Workflow 等待期间：

- 不保留数据库事务。
- 不长期占用 Worker。
- 不保留无必要的模型连接。
- 不保留不必要的 Browser Context。
- 不依赖进程内 Timer。
- 不持有不必要的 Runtime Resource。

需要保留的状态必须持久化或使用受控外部资源引用。

---

# 20. Workflow Security Model

## 20.1 Security Boundary

Workflow Engine 不构成安全授权系统。

所有敏感操作必须经过 RFC-0006。

```text
Planner
   |
   v
Workflow Definition
   |
   v
Workflow Engine
   |
   v
Step Dispatcher
   |
   v
Security Manager
   |
   v
Policy Decision
   |
   v
Execution / Tool / Agent
```

## 20.2 Principal Propagation

每个 Workflow 必须保存：

- Initiating Principal。
- Current Execution Principal。
- Delegation Chain。
- Tenant。
- Workflow Ownership。

子 Agent 和 Worker 的权限必须遵循 RFC-0006 的 Delegation 规则。

## 20.3 Capability Propagation

Capability 传播必须满足：

```text
Child Capability
    <= Parent Capability
    ∩ Delegation Policy
    ∩ Target Policy
    ∩ Runtime Policy
```

Workflow 不得通过拆分 Step、创建 Sub-workflow 或委派 Agent 扩大权限。

## 20.4 Untrusted Planning Output

LLM 生成的 Plan、Step Description、Tool Arguments 和 External Event Payload 都属于不可信输入。

必须经过：

- Schema Validation。
- Dependency Validation。
- Security Policy Evaluation。
- Resource Validation。
- Approval Validation。

禁止将模型生成的任意 Lisp 代码直接加载到生产 Lisp Image。

## 20.5 Approval and Authorization Separation

人工审批和 Security Authorization 必须分别执行。

Approval 不能绕过：

- Capability Validation。
- Policy Evaluation。
- Execution Profile。
- Tenant Isolation。
- Resource Restrictions。

## 20.6 Workflow Cancellation Security

取消 Workflow 不等于可以任意终止外部系统操作。

取消时必须根据 Activity 类型判断：

- Safe to Cancel。
- Cancellation Requested。
- Cannot Cancel。
- Compensation Required。
- Indeterminate。

---

# 21. Workflow Observability

## 21.1 Trace Hierarchy

Workflow Trace 必须集成 RFC-0011。

建议层级：

```text
Workflow
  |
  +-- Plan
  |
  +-- Step
  |     |
  |     +-- Activity
  |     |     |
  |     |     +-- Agent Run
  |     |     |
  |     |     +-- Model Request
  |     |     |
  |     |     +-- Tool Invocation
  |     |     |
  |     |     +-- Execution Session
  |     |
  |     +-- Approval
  |
  +-- Timer
  |
  +-- Signal
  |
  +-- Compensation
  |
  +-- Recovery
```

## 21.2 Required Metrics

```text
workflow_created_total
workflow_completed_total
workflow_failed_total
workflow_cancelled_total

workflow_duration_seconds
workflow_wait_duration_seconds
workflow_queue_duration_seconds

workflow_step_success_rate
workflow_step_failure_rate
workflow_step_retry_rate

workflow_activity_indeterminate_total
workflow_recovery_total
workflow_recovery_success_rate

workflow_approval_wait_seconds
workflow_approval_rejection_total

workflow_compensation_total
workflow_compensation_failure_total

workflow_budget_exceeded_total
workflow_active_count
workflow_pending_step_count
```

## 21.3 Workflow Events

建议事件：

- `workflow.created`
- `workflow.validated`
- `workflow.started`
- `workflow.paused`
- `workflow.resumed`
- `workflow.waiting`
- `workflow.completed`
- `workflow.failed`
- `workflow.cancelled`
- `workflow.plan-revised`
- `workflow.step-ready`
- `workflow.step-started`
- `workflow.step-completed`
- `workflow.step-failed`
- `workflow.activity-indeterminate`
- `workflow.approval-requested`
- `workflow.approval-decided`
- `workflow.timer-fired`
- `workflow.signal-received`
- `workflow.compensation-started`
- `workflow.compensation-completed`
- `workflow.recovery-started`
- `workflow.recovery-completed`

这些事件应通过 RFC-0009 的 Event Log 和 Outbox 机制持久化和发布。

---

# 22. Persistence Model

## 22.1 PostgreSQL Schema

建议：

```text
workflow_definitions
workflow_definition_versions

workflow_instances
workflow_state_versions

workflow_steps
workflow_step_instances
workflow_step_dependencies

workflow_plans
workflow_plan_revisions

workflow_activities
workflow_activity_attempts

workflow_checkpoints

workflow_timers
workflow_signals
workflow_signal_deliveries

workflow_approvals
workflow_approval_decisions

workflow_human_tasks
workflow_human_task_assignments

workflow_compensations
workflow_compensation_attempts

workflow_budgets
workflow_resource_usage

workflow_leases
workflow_recovery_records
```

## 22.2 Persistence Ownership

| Data | Owner |
|---|---|
| Workflow Definition | RFC-0008 Definition Registry |
| Workflow Instance | Workflow Service |
| Plan | Planning Service |
| Step Instance | Workflow Service |
| Activity | Workflow Activity Manager |
| Agent Run | RFC-0003 / RFC-0009 |
| Task | RFC-0003 / RFC-0009 |
| Event Log | RFC-0009 |
| Checkpoint | RFC-0009 / Workflow Service |
| Approval | Approval Manager |
| Capability | RFC-0006 |
| Memory | RFC-0007 |
| Trace | RFC-0011 |
| Test Result | RFC-0014 |
| Deployment | RFC-0012 |

## 22.3 Transaction Boundaries

Workflow Engine 必须避免长事务。

推荐事务边界：

1. 创建 Workflow。
2. 更新 Workflow State。
3. Claim Step Lease。
4. 创建 Activity Intent。
5. 保存 Activity Result。
6. 更新 Step State。
7. 创建 Approval。
8. 处理 Approval Decision。
9. 处理 Signal。
10. 更新 Timer。
11. 保存 Compensation Result。

每个事务必须尽量短。

## 22.4 Transactional Outbox

当 Workflow 状态变更需要发布 Event 时，必须使用 RFC-0009 定义的 Outbox 机制。

避免出现：

- 数据库状态已经更新，但事件没有发布。
- 事件已经发布，但数据库状态没有提交。

## 22.5 Data Versioning

所有 Workflow Definition、Plan Revision 和 State Transition 必须具有版本信息。

建议：

- `definition_version`
- `plan_revision`
- `state_version`
- `event_sequence`
- `activity_attempt`

状态更新应通过 Version Check 防止并发覆盖。

---

# 23. Common Lisp Implementation

## 23.1 Package Structure

建议：

```text
ailisp-harness.workflow
ailisp-harness.workflow.core
ailisp-harness.workflow.registry
ailisp-harness.workflow.compiler
ailisp-harness.workflow.engine
ailisp-harness.workflow.scheduler
ailisp-harness.workflow.steps
ailisp-harness.workflow.activities

ailisp-harness.workflow.planning
ailisp-harness.workflow.validation
ailisp-harness.workflow.optimization

ailisp-harness.workflow.durable
ailisp-harness.workflow.checkpoint
ailisp-harness.workflow.recovery

ailisp-harness.workflow.retry
ailisp-harness.workflow.compensation
ailisp-harness.workflow.timer
ailisp-harness.workflow.signal

ailisp-harness.workflow.approval
ailisp-harness.workflow.human-task

ailisp-harness.workflow.security
ailisp-harness.workflow.persistence
ailisp-harness.workflow.observability
ailisp-harness.workflow.testing
ailisp-harness.workflow.tests
```

## 23.2 ASDF Systems

```text
ailisp-harness-workflow
ailisp-harness-workflow-core
ailisp-harness-workflow-registry
ailisp-harness-workflow-compiler
ailisp-harness-workflow-engine
ailisp-harness-workflow-scheduler
ailisp-harness-workflow-activities

ailisp-harness-workflow-planning
ailisp-harness-workflow-validation
ailisp-harness-workflow-optimization

ailisp-harness-workflow-durable
ailisp-harness-workflow-checkpoint
ailisp-harness-workflow-recovery

ailisp-harness-workflow-retry
ailisp-harness-workflow-compensation
ailisp-harness-workflow-timer
ailisp-harness-workflow-signal

ailisp-harness-workflow-approval
ailisp-harness-workflow-human-task

ailisp-harness-workflow-security
ailisp-harness-workflow-persistence
ailisp-harness-workflow-observability
ailisp-harness-workflow-testing
ailisp-harness-workflow-tests
```

## 23.3 Core Generic Functions

```lisp
(defgeneric register-workflow
    (registry definition))

(defgeneric find-workflow-definition
    (registry workflow-id version))

(defgeneric validate-workflow-definition
    (compiler definition))

(defgeneric compile-workflow
    (compiler definition))

(defgeneric create-workflow
    (engine definition input context))

(defgeneric start-workflow
    (engine workflow))

(defgeneric pause-workflow
    (engine workflow reason))

(defgeneric resume-workflow
    (engine workflow context))

(defgeneric cancel-workflow
    (engine workflow reason))

(defgeneric schedule-ready-steps
    (scheduler workflow))

(defgeneric dispatch-workflow-step
    (dispatcher step context))

(defgeneric execute-workflow-activity
    (activity-manager activity))

(defgeneric persist-workflow-state
    (state-manager workflow))

(defgeneric create-workflow-checkpoint
    (checkpoint-manager workflow))

(defgeneric recover-workflow
    (recovery-manager workflow))

(defgeneric revise-workflow-plan
    (planner workflow new-plan))

(defgeneric compensate-workflow
    (compensation-manager workflow reason))
```

## 23.4 Conditions

```lisp
(define-condition workflow-error (error) ())

(define-condition workflow-definition-invalid
    (workflow-error) ())

(define-condition workflow-plan-invalid
    (workflow-error) ())

(define-condition workflow-dependency-cycle
    (workflow-error) ())

(define-condition workflow-state-conflict
    (workflow-error) ())

(define-condition workflow-step-failed
    (workflow-error) ())

(define-condition workflow-deadline-exceeded
    (workflow-error) ())

(define-condition workflow-budget-exceeded
    (workflow-error) ())

(define-condition workflow-activity-indeterminate
    (workflow-error) ())

(define-condition workflow-lease-lost
    (workflow-error) ())

(define-condition workflow-recovery-failed
    (workflow-error) ())

(define-condition workflow-compensation-failed
    (workflow-error) ())

(define-condition workflow-approval-expired
    (workflow-error) ())

(define-condition workflow-signal-invalid
    (workflow-error) ())

(define-condition workflow-security-denied
    (workflow-error) ())
```

## 23.5 Restarts

推荐：

- `retry-workflow-step`
- `skip-optional-step`
- `wait-for-external-event`
- `request-human-intervention`
- `reconcile-external-activity`
- `restart-subworkflow`
- `use-approved-plan-revision`
- `abort-workflow`
- `start-compensation`
- `defer-workflow`

Restarts 只能提供经过验证的恢复路径。

不能通过 Restart 绕过安全授权、审批或状态一致性约束。

---

# 24. Workflow DSL

## 24.1 Design Principles

Workflow DSL 必须遵循 RFC-0008。

宏负责：

- 解析 Workflow 语法。
- 构建 Definition。
- 生成规范化 Step Graph。
- 验证结构。
- 保存 Source Information。

宏展开阶段不得：

- 调用 Model。
- 调用 Tool。
- 访问数据库。
- 启动 Worker。
- 执行外部副作用。
- 请求人工审批。

## 24.2 define-workflow

```lisp
(define-workflow software-research
  (:version "1.0.0")

  (:description
   "Research a software technology and produce a verified report")

  (:input
   ((topic :type string :required t)
    (depth :type keyword :default :normal)))

  (:output
   ((report :type artifact-reference)
    (summary :type string)))

  (:budget
   (:max-model-cost 5.0)
   (:max-tool-calls 30)
   (:max-duration "6h")
   (:max-concurrency 4))

  (:steps
   (step collect-sources
     :type :agent
     :agent research-agent)

   (step verify-sources
     :type :agent
     :agent verification-agent
     :after (collect-sources))

   (step write-report
     :type :agent
     :agent report-agent
     :after (verify-sources))

   (step review-report
     :type :approval
     :after (write-report))))
```

## 24.3 define-plan

```lisp
(define-plan research-plan
  (:goal "Evaluate a technology architecture")

  (:constraints
   (:deadline "24h")
   (:budget 20.0)
   (:require-source-verification t))

  (:steps
   (plan-step research
     :agent research-agent)

   (plan-step verify
     :agent verification-agent
     :after (research))

   (plan-step report
     :agent report-agent
     :after (verify))))
```

## 24.4 define-activity

```lisp
(define-activity publish-artifact
  (:input-schema publish-input-schema)

  (:idempotency required)

  (:capability
   :resource artifact-store
   :actions (:write))

  (:retry
   :max-attempts 3)

  (:timeout "60s"))
```

## 24.5 define-approval-policy

```lisp
(define-approval-policy production-deployment-approval
  (:required-approvers 1)

  (:roles
   :deployment-operator)

  (:expires-after "24h")

  (:on-expiry :manual-intervention)

  (:bind-to
   :action-hash
   :target-resource
   :definition-version))
```

## 24.6 define-compensation

```lisp
(define-compensation cancel-resource-reservation
  (:for reserve-resource)

  (:activity release-resource)

  (:idempotency required)

  (:retry
   :max-attempts 5)

  (:on-failure :manual-intervention))
```

## 24.7 Dynamic Plan DSL

动态生成的 Plan 不应直接通过 `eval` 在生产环境中执行。

应通过：

```lisp
(generate-plan ...)
    |
    v
(normalize-plan ...)
    |
    v
(validate-plan ...)
    |
    v
(authorize-plan ...)
    |
    v
(approve-plan-if-required ...)
    |
    v
(compile-plan ...)
    |
    v
(activate-plan ...)
```

Plan Activation 必须生成持久化版本和审计事件。

---

# 25. Integration with RFC-0013 Workbench

RFC-0013 的 Developer Workbench 应提供 Workflow 专用管理和调试能力。

## 25.1 Workflow Explorer

展示：

- Workflow Definitions。
- Workflow Instances。
- Workflow Versions。
- Current State。
- Active Steps。
- Pending Approvals。
- Pending Timers。
- Pending Signals。
- Recovery Status。

## 25.2 Workflow Graph Viewer

使用 DAG 视图显示：

- Step Dependencies。
- Parallel Branches。
- Conditional Branches。
- Loop。
- Sub-workflow。
- Compensation Path。

节点状态应显示：

- Pending。
- Running。
- Waiting。
- Completed。
- Failed。
- Indeterminate。
- Compensating。

## 25.3 Plan Inspector

显示：

- Original Goal。
- Candidate Plans。
- Assumptions。
- Constraints。
- Risk Assessment。
- Estimated Cost。
- Estimated Duration。
- Plan Revision History。

## 25.4 Step Inspector

显示：

- Input。
- Output。
- Attempt History。
- Activity References。
- Tool Calls。
- Agent Runs。
- Trace。
- Error。
- Retry History。

敏感信息必须遵循 RFC-0006 的权限和脱敏规则。

## 25.5 Human Approval Console

支持：

- Approval Request。
- Action Summary。
- Parameter Diff。
- Resource Target。
- Risk Assessment。
- Expiration。
- Approve。
- Reject。
- Request Changes。

审批操作必须经过 Authentication、Authorization 和 Audit。

## 25.6 Recovery Console

支持：

- Inspect Indeterminate Activity。
- Reconcile Activity。
- Resume Workflow。
- Retry Safe Step。
- Cancel Workflow。
- Start Compensation。
- Require Manual Intervention。

不能提供不受约束的数据库字段直接修改入口。

---

# 26. Testing and Simulation

RFC-0015 的测试必须集成 RFC-0014。

## 26.1 Unit Tests

覆盖：

- Workflow State Machine。
- DAG Validation。
- Dependency Evaluation。
- Branch Evaluation。
- Loop Termination。
- Retry Calculation。
- Deadline Propagation。
- Budget Accounting。
- Plan Validation。
- Approval Binding。

## 26.2 Durable Execution Tests

必须模拟：

- Runtime Restart。
- Image Restart。
- Worker Crash。
- Database Disconnect。
- Duplicate Dispatch。
- Lost Acknowledgement。
- Result Persistence Failure。
- Lease Expiration。
- Fencing Token Conflict。

## 26.3 Human Approval Tests

测试：

- Approval。
- Rejection。
- Expiration。
- Duplicate Decision。
- Unauthorized Approver。
- Modified Action Parameters。
- Stale Definition Version。
- Revoked Capability。

## 26.4 Compensation Tests

测试：

- Compensation Success。
- Compensation Retry。
- Compensation Failure。
- Partial Compensation。
- Duplicate Compensation。
- Compensation After Runtime Restart。

## 26.5 Long-running Workflow Tests

测试：

- 多小时执行。
- 多日等待。
- Timer Recovery。
- Signal Recovery。
- Approval Recovery。
- Plan Revision。
- Resource Cleanup。
- Context Growth。
- Memory Stability。

## 26.6 Simulation Requirements

Simulation Environment 应支持：

- Virtual Clock。
- Simulated Agent。
- Simulated Model Provider。
- Simulated Tool。
- Simulated External Service。
- Simulated Approval。
- Fault Injection。
- Recorded Activity Result。

测试必须验证 Workflow 重启后能根据持久化状态恢复，而不是重新从初始 Plan 执行。

---

# 27. Operational Deployment

## 27.1 Deployment Model

Workflow Engine 初始运行在 AILisp Harness Runtime 中。

Workflow Instance 的持久化状态独立于 Image。

可以通过多个 Worker 处理不同 Workflow Step。

## 27.2 Worker Types

建议：

- Workflow Coordinator。
- Agent Worker。
- Tool Worker。
- Execution Worker。
- Timer Worker。
- Signal Worker。
- Approval Worker。

初期可以在同一 Runtime 中实现多个逻辑 Worker Pool，不需要一开始拆分成独立微服务。

## 27.3 Horizontal Scaling

扩展时：

- Workflow State 仍由 PostgreSQL 管理。
- Scheduler 使用 Lease 和 Fencing Token。
- Worker 通过持久化任务队列领取 Step。
- Activity 通过 Idempotency Key 防止重复副作用。
- Worker 不持有 Workflow 唯一状态。

## 27.4 Graceful Shutdown

Runtime 关闭时：

1. 停止接收新 Workflow。
2. 停止分配新 Step。
3. 允许安全的 Activity 完成。
4. 保存运行状态。
5. 对可暂停 Activity 发起受控暂停。
6. 保存 Checkpoint。
7. 释放 Lease。
8. 清理资源。
9. 保留可恢复的 Workflow。

不能为了快速关闭而直接丢弃正在执行的 Activity 状态。

---

# 28. Implementation Roadmap

建议分为八个阶段。

## Phase 1：Workflow Core

实现：

- Workflow Definition。
- Workflow Instance。
- Workflow Step。
- State Machine。
- Definition Registry Integration。
- DAG Validation。
- Basic Workflow DSL。

目标：支持确定性顺序工作流。

## Phase 2：Scheduler and Activity

实现：

- Step Scheduler。
- Activity Model。
- Activity Dispatch。
- Lease。
- Idempotency Key。
- Result Persistence。
- Agent Step。
- Tool Step。

目标：支持 Agent 和 Tool 组合工作流。

## Phase 3：Durable Execution

实现：

- Durable State。
- Checkpoint。
- Recovery。
- Event Integration。
- Activity Reconciliation。
- Retry。
- Timeout。

目标：支持 Runtime 重启后的安全恢复。

## Phase 4：Planning Engine

实现：

- Goal Interpreter。
- Deterministic Planner。
- LLM Planner。
- Plan Validator。
- Risk Assessment。
- Plan Compiler。
- Plan Revision。

目标：支持自然语言目标到可执行工作流的转换。

## Phase 5：Advanced Workflow

实现：

- Parallel。
- Condition。
- Loop。
- Sub-workflow。
- Dynamic Planning。
- Compensation。
- Saga。

目标：支持复杂任务编排。

## Phase 6：Human-in-the-loop

实现：

- Approval Manager。
- Human Task Manager。
- Approval Policy。
- Timer。
- Signal。
- Notification Adapter。
- Escalation。

目标：支持长时间等待和人工决策。

## Phase 7：Workbench and Testing

实现：

- Workflow Explorer。
- Graph Viewer。
- Plan Inspector。
- Step Inspector。
- Recovery Console。
- RFC-0014 Workflow Test Adapter。
- Simulation。
- Fault Injection。

目标：形成完整的开发、调试和验证闭环。

## Phase 8：Production Reliability

实现：

- Multi-Worker Scheduling。
- Load Testing。
- Long-running Workflow Testing。
- Failover。
- Recovery Automation。
- SLO Monitoring。
- Canary Validation。
- Operational Runbooks。

目标：支持生产级长时间运行任务。

---

# 29. Acceptance Criteria

RFC-0015 实现完成后，至少必须满足：

1. 提供统一 Workflow Definition Model。
2. 提供 Workflow Instance Model。
3. 提供 Workflow Step Model。
4. 提供 Workflow Activity Model。
5. Workflow Definition 具有不可变版本。
6. Workflow Instance 绑定明确 Definition Version。
7. 支持 DAG Validation。
8. 支持 Sequential Execution。
9. 支持 Parallel Execution。
10. 支持 Conditional Branch。
11. 支持有界 Loop。
12. 支持 Sub-workflow。
13. 支持 Agent Step。
14. 支持 Tool Step。
15. 支持 Human Task Step。
16. 支持 Approval Step。
17. 支持 Timer Step。
18. 支持 Signal Step。
19. 支持 Dynamic Planning。
20. 支持 Plan Validation。
21. 支持 Plan Revision。
22. 支持 Plan Risk Assessment。
23. 支持 Durable Workflow State。
24. 支持 Durable Activity。
25. 支持 Activity Idempotency。
26. 支持 Indeterminate State。
27. 支持 Activity Reconciliation。
28. 支持 Checkpoint。
29. 支持 Runtime Restart Recovery。
30. 支持 Worker Crash Recovery。
31. 支持 Retry Policy。
32. 支持 Workflow、Step 和 Activity Timeout。
33. 支持 Compensation。
34. 支持 Human Approval。
35. Approval 绑定具体操作参数和版本。
36. 支持 Approval Expiration。
37. 支持 External Signal。
38. 支持 Persistent Timer。
39. 支持 Workflow Budget。
40. 支持 Deadline Propagation。
41. 支持 Multi-Agent Integration。
42. 支持 Workflow Observability。
43. 支持 RFC-0014 Workflow Testing。
44. 支持 Workflow Simulation。
45. 支持 Fault Injection。
46. 支持 Workflow Explorer。
47. 支持 Workflow Recovery Console。
48. 所有敏感操作遵循 RFC-0006。
49. Workflow State 和 Event Log 遵循 RFC-0009。
50. 不将 Exactly-once Execution 作为未经证明的系统保证。

---

# 30. Integration with Previous RFCs

| RFC | Integration |
|---|---|
| RFC-0001 | Runtime、Scheduler、Event Bus、Service Architecture |
| RFC-0002 | Model Gateway、Message IR、Planner Model Calls |
| RFC-0003 | Agent Runtime、Agent Run、Context、Checkpoint |
| RFC-0004 | Workflow Engine、Activity、Planner Plugin |
| RFC-0005 | Multi-Agent Coordination、Task Delegation、Handoff |
| RFC-0006 | Capability、Policy、Execution Profile、Approval Security |
| RFC-0007 | Planning Context、Memory Retrieval、Knowledge |
| RFC-0008 | Workflow DSL、Definition Registry、Versioning |
| RFC-0009 | Durable State、Event Log、Checkpoint、Recovery、Outbox |
| RFC-0010 | Lisp Image、Runtime Lifecycle、Live Programming |
| RFC-0011 | Workflow Trace、Metrics、Evaluation |
| RFC-0012 | Worker Deployment、Lease、Failover、Operations |
| RFC-0013 | Workflow Explorer、Plan Inspector、Recovery Console |
| RFC-0014 | Workflow Tests、Simulation、Fault Injection、Regression |

---

# 31. Final Architectural Decisions

RFC-0015 最终确定：

1. **Workflow First-class Object**：Workflow 是独立于 Agent Run 和 Task 的持久化执行实体。
2. **Planning and Execution Separation**：Planner 生成 Plan，Workflow Engine 执行经过验证的 Plan。
3. **Declarative Workflow**：静态工作流通过 Common Lisp DSL 定义。
4. **Controlled Dynamic Workflow**：动态计划必须经过验证、版本化和授权。
5. **Durable State**：Workflow 状态独立于 Lisp Image 和 Worker 生命周期。
6. **Activity Boundary**：外部副作用必须通过可追踪的 Activity 执行。
7. **Idempotent Execution**：采用 At-least-once Dispatch 和幂等执行，不承诺任意外部操作 Exactly-once。
8. **Explicit Indeterminate State**：未知副作用必须进入 Reconciliation。
9. **Human-in-the-loop**：审批和人工任务是正式 Workflow Step。
10. **Approval Binding**：审批绑定操作参数、目标资源、Principal 和 Definition Version。
11. **Persistent Timer and Signal**：等待和定时任务不能依赖进程内状态。
12. **Compensation over False Rollback**：跨系统副作用使用显式补偿，而不是假设可以回滚。
13. **Immutable History**：Plan Revision 不得修改历史执行事实。
14. **Security by Construction**：Workflow 不得绕过 RFC-0006。
15. **Recovery First**：Durable Execution 必须从故障恢复角度设计，而不是仅从正常执行路径设计。
16. **Modular Monolith First**：先实现单机 PostgreSQL Durable Workflow Engine，再逐步扩展多 Worker。
17. **Workbench Integration**：Workflow 的规划、执行、审批和恢复统一进入 RFC-0013 Workbench。
18. **Testing Integration**：所有关键执行路径必须能够通过 RFC-0014 仿真和故障注入验证。

---

# 32. Conclusion

RFC-0015 为 AILisp Harness 建立统一的复杂任务规划、工作流编排和持久化执行体系。

整个 Agent 平台的执行模型由此形成明确分层：

```text
User Goal
    |
    v
Planner
    |
    v
Execution Plan
    |
    v
Plan Validation
    |
    v
Workflow Definition / Plan Revision
    |
    v
Workflow Engine
    |
    +----> Agent Runtime
    |
    +----> Tool Runtime
    |
    +----> Multi-Agent Orchestrator
    |
    +----> Human Approval
    |
    +----> External Worker
    |
    v
Durable Activity Result
    |
    v
Workflow State Update
    |
    v
Checkpoint / Event Log
    |
    v
Next Step / Wait / Compensation / Completion
```

这使系统能够从简单的单 Agent 对话执行，逐步发展为能够长期运行的复杂任务自动化平台。

它可以：

- 将自然语言目标转化为结构化执行计划。
- 将复杂任务拆解为多个 Agent 和 Tool 步骤。
- 并行执行独立任务。
- 根据执行结果动态调整计划。
- 在关键操作前等待人工审批。
- 在外部事件到达后继续执行。
- 在 Runtime 或 Worker 崩溃后恢复。
- 对已发生的业务副作用执行补偿。
- 对无法确认的操作进行人工核查。
- 在长期运行中持续监控成本、时间和资源。

**最终原则：**

- Planner 决定如何组织工作。
- Workflow Engine 决定何时执行下一步。
- Agent Runtime 负责完成 Agent 任务。
- Activity 负责承载具体执行。
- Security Manager 决定操作是否被允许。
- Human Operator 负责关键人工决策。
- Persistence Layer 保证执行状态可恢复。
- Recovery Manager 负责处理不确定性和故障。

最终形成：

**Common Lisp-native Planning + Durable Workflow + Multi-Agent Orchestration + Human-in-the-loop + Reliable Execution。**

AILisp Harness 不再只是一个 Agent Runtime，而是一个能够规划、协调、执行、等待、恢复和持续完成复杂任务的长期运行 Agent Operating Environment。
