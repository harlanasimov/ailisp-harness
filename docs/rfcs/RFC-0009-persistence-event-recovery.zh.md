# RFC-0009: Persistence, Event Sourcing and Runtime Recovery

- **RFC:** 0009
- **Title:** Persistence, Event Sourcing and Runtime Recovery
- **Status:** Draft
- **Version:** 0.1.0
- **Created:** 2026-12-22
- **Target Implementation:** Common Lisp / SBCL / CLOS
- **Primary Database:** PostgreSQL
- **Architecture:** Modular Monolith
- **Dependencies:** RFC-0001, RFC-0002, RFC-0003, RFC-0004, RFC-0005, RFC-0006, RFC-0007, RFC-0008

---

## 1. Abstract

本文定义 AILisp Harness 的持久化、事件记录、一致性控制、Checkpoint、崩溃恢复和运行时重建机制。

Harness 是一个长期运行的 Agent Runtime。Agent Run 可能持续数分钟、数小时甚至数天，并涉及多个 Task、Model Request、Tool Execution、Workflow、Memory 操作和外部 Execution Backend。

Lisp Image 可能因为进程崩溃、主机重启、数据库连接中断、Plugin 更新、Runtime 升级或人工维护而停止运行。因此，系统不能将 Lisp Image 中的 CLOS 对象、动态变量、线程状态和内存中的 Event Bus 视为可靠的持久化基础。

本 RFC 建立以下基础设施：

1. **Persistent State:** Agent、Run、Task、Turn、Step、Workflow 等运行时状态的持久化。
2. **Event Log:** 不可变、可审计、可重放的事件记录。
3. **Transactional Consistency:** 状态变更与事件记录之间的一致性。
4. **Checkpoint:** Agent Run 和 Workflow 的可恢复快照。
5. **Definition Snapshot:** Agent、Tool、Workflow、Policy 等 Definition 的不可变执行版本。
6. **Recovery Manager:** Lisp Image 重启后扫描、识别和恢复未完成的工作。
7. **Idempotency:** 对重复请求、重复事件和重复恢复操作进行控制。
8. **Reconciliation:** 对外部副作用和未知执行结果进行核对。

核心设计原则：

> PostgreSQL 保存权威持久化状态；Event Log 保存已提交的事实；Checkpoint 保存恢复所需的执行快照；Lisp Image 只是可重建的运行环境。

本 RFC 不要求整个系统全面采用 Event Sourcing，而采用 **Relational State + Append-only Event Log + Transactional Outbox + Checkpoint** 的混合持久化模型。

---

## 2. Goals

### 2.1 Goals

系统 MUST 支持：

- Agent Run 跨 Lisp Image 重启恢复。
- Task 的持久化、状态转换和重新调度。
- Agent Turn、Agent Step 和 Tool Execution 的状态追踪。
- Event Log 的可靠写入、查询和有限范围重放。
- Event Bus 与 Event Log 的职责分离。
- State Mutation 和 Event Publication 的事务一致性。
- Transactional Outbox / Inbox。
- Checkpoint 创建、加载、验证和恢复。
- Definition Snapshot 的版本固定和内容寻址。
- 幂等执行与重复事件去重。
- 对外部副作用的不确定状态进行识别和协调。
- 多 Agent 共享 Runtime 下的并发控制。
- 数据库迁移、Schema Versioning 和 Runtime Version Compatibility。
- 崩溃后的自动恢复、延迟恢复和人工干预。

### 2.2 Non-Goals

本 RFC 不负责：

- 重新定义 Agent Runtime 的完整执行循环（RFC-0003）。
- 重新定义 Multi-Agent Orchestration（RFC-0005）。
- 重新定义 Tool Security 和 Execution Isolation（RFC-0006）。
- 重新定义 Memory Retrieval 和 Knowledge Graph（RFC-0007）。
- 重新定义 Definition DSL 和 Live Programming（RFC-0008）。
- 提供跨多个独立数据库的分布式事务。
- 提供严格的 Exactly-once 外部执行保证。
- 强制所有数据库实体使用 Event Sourcing。
- 在初始阶段引入 Kafka、Pulsar、Cassandra 或独立分布式 Event Store。

---

## 3. Architecture

### 3.1 High-level Architecture

```text
                    Lisp Image
                        |
              +---------+---------+
              |                   |
         Agent Runtime       Workflow Runtime
              |                   |
              +---------+---------+
                        |
                 Persistence API
                        |
              +---------+---------+
              |                   |
        State Repository      Event Service
              |                   |
              |              Event Writer
              |                   |
              |              Event Log
              |                   |
              |             Outbox Dispatcher
              |                   |
              |                Event Bus
              |                   |
              +---------+---------+
                        |
                 PostgreSQL
                        |
        +---------------+----------------+
        |               |                |
   Checkpoint       Definition        Recovery
     Store           Snapshot          Manager
        |               |                |
        +---------------+----------------+
                        |
               Runtime Reconstruction
```

### 3.2 Persistence Layers

系统分为六个逻辑层：

| Layer | Responsibility |
|---|---|
| State Store | 保存当前权威业务状态 |
| Event Store | 保存不可变事件 |
| Outbox / Inbox | 可靠事件投递与去重 |
| Checkpoint Store | 保存执行恢复快照 |
| Definition Store | 保存不可变 Definition Version |
| Recovery Store | 保存恢复任务、Lease 和 Reconciliation 状态 |

所有逻辑层初始使用同一个 PostgreSQL 数据库，但必须通过独立 Repository 和 Service 接口访问。

### 3.3 Source of Truth

不同数据类型具有不同权威来源：

| Data | Source of Truth |
|---|---|
| Agent Run 当前状态 | Agent Run State Table |
| Task 当前状态 | Task State Table |
| Turn / Step 当前状态 | 对应 State Table |
| 已提交的业务事件 | Event Log |
| 尚未投递的事件 | Outbox |
| 消费者处理记录 | Inbox |
| 可恢复执行快照 | Checkpoint Store |
| Definition Version | Definition Store |
| 外部执行真实结果 | Execution Backend / External System |
| Memory Records | RFC-0007 Memory Store |

Event Log 记录已提交的事实，但不意味着每张业务表都必须通过事件重放才能重建。

### 3.4 Consistency Model

初始系统采用：

- PostgreSQL Transactional Consistency。
- ACID Transactions。
- Optimistic Concurrency Control。
- Append-only Event Log。
- At-least-once Event Delivery。
- Idempotent Event Handlers。
- Explicit Recovery and Reconciliation。

不承诺跨外部系统 Exactly-once Execution。

---

## 4. Core Persistence Model

### 4.1 Persistent Object Identity

所有持久化实体 MUST 使用稳定 ID。

建议：

- UUIDv7：主要业务实体 ID。
- UUID：Capability、Request、Correlation 等 ID。
- Content Hash：Definition Snapshot 和大型不可变 Artifact。
- Monotonic Sequence：Event Ordering 和 Entity Version。

不允许依赖 Lisp Object Address、CLOS Object Identity 或线程局部变量作为持久化身份。

### 4.2 Persistent Entity

定义公共 CLOS 抽象：

```lisp
(defclass persistent-entity ()
  ((id
    :initarg :id
    :reader entity-id)
   (version
    :initarg :version
    :accessor entity-version)
   (created-at
    :initarg :created-at
    :reader entity-created-at)
   (updated-at
    :initarg :updated-at
    :accessor entity-updated-at)
   (metadata
    :initarg :metadata
    :accessor entity-metadata)))
```

所有需要持久化的业务对象 SHOULD 具有稳定的 Serialization Contract。

不得直接将任意 CLOS Object 的内部内存布局当作长期数据库格式。

### 4.3 Core Persistent Entities

至少需要持久化：

- Runtime Instance / Runtime Epoch
- Agent Definition Reference
- Agent Instance
- Agent Run
- Agent Turn
- Agent Step
- Task
- Workflow Run
- Workflow Step
- Handoff
- Tool Invocation
- Execution Request
- Execution Session Reference
- Event
- Checkpoint
- Definition Snapshot
- Recovery Attempt
- Idempotency Record

RFC-0003 定义的 Agent Runtime 对象必须通过稳定 ID 与这些持久化记录关联。

---

## 5. Database Schema

### 5.1 General Requirements

数据库采用 PostgreSQL。

表名使用 `snake_case`，主键统一使用 `id`，时间字段统一使用 `timestamptz`。

所有重要状态表 SHOULD 包含：

- `id`
- `version`
- `created_at`
- `updated_at`

JSONB 用于扩展属性、结构化 Metadata 和版本化 Payload，不应用于替代所有关系字段。

### 5.2 Runtime Tables

#### runtime_instances

记录 Runtime 的逻辑身份和运行 Epoch。

```sql
CREATE TABLE runtime_instances (
    id UUID PRIMARY KEY,
    name TEXT NOT NULL,
    runtime_version TEXT NOT NULL,
    schema_version INTEGER NOT NULL,
    status TEXT NOT NULL,
    epoch BIGINT NOT NULL DEFAULT 1,
    started_at TIMESTAMPTZ,
    stopped_at TIMESTAMPTZ,
    last_heartbeat_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    version BIGINT NOT NULL DEFAULT 1
);
```

`epoch` 表示一次 Runtime 启动周期。

Runtime 重启时生成新的 Epoch，旧 Epoch 中未完成的工作由 Recovery Manager 接管。

同一逻辑 Runtime 可以跨多个 Lisp Image 生命周期持续存在。

#### runtime_leases

```sql
CREATE TABLE runtime_leases (
    runtime_id UUID PRIMARY KEY REFERENCES runtime_instances(id),
    owner_id UUID NOT NULL,
    epoch BIGINT NOT NULL,
    lease_expires_at TIMESTAMPTZ NOT NULL,
    heartbeat_at TIMESTAMPTZ NOT NULL,
    version BIGINT NOT NULL DEFAULT 1
);
```

Lease 用于识别 Runtime Ownership。

Lease 不能代替 Capability 或 Security Authorization。

### 5.3 Agent Tables

#### agents

```sql
CREATE TABLE agents (
    id UUID PRIMARY KEY,
    definition_id UUID NOT NULL,
    definition_version TEXT NOT NULL,
    status TEXT NOT NULL,
    metadata JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    version BIGINT NOT NULL DEFAULT 1
);
```

#### agent_runs

```sql
CREATE TABLE agent_runs (
    id UUID PRIMARY KEY,
    agent_id UUID NOT NULL REFERENCES agents(id),
    runtime_id UUID NOT NULL REFERENCES runtime_instances(id),
    runtime_epoch BIGINT NOT NULL,

    status TEXT NOT NULL,
    current_turn_id UUID,
    latest_checkpoint_id UUID,

    definition_snapshot_id UUID NOT NULL,

    parent_run_id UUID,
    task_id UUID,

    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,

    deadline_at TIMESTAMPTZ,
    cancellation_requested_at TIMESTAMPTZ,

    error_code TEXT,
    error_message TEXT,

    metadata JSONB NOT NULL DEFAULT '{}',

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    version BIGINT NOT NULL DEFAULT 1
);
```

Agent Run 必须绑定：

- Agent Definition Snapshot。
- Runtime Compatibility Version。
- 初始 Security Context Reference。
- 相关 Task。
- 当前 Checkpoint。

Agent Run 不得因为 Agent Definition 更新而自动改变其执行语义。

### 5.4 Agent Turn and Step

#### agent_turns

```sql
CREATE TABLE agent_turns (
    id UUID PRIMARY KEY,
    run_id UUID NOT NULL REFERENCES agent_runs(id),
    sequence_no BIGINT NOT NULL,
    status TEXT NOT NULL,
    input_message_ref TEXT,
    output_message_ref TEXT,
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    error_code TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    version BIGINT NOT NULL DEFAULT 1,
    UNIQUE(run_id, sequence_no)
);
```

#### agent_steps

```sql
CREATE TABLE agent_steps (
    id UUID PRIMARY KEY,
    run_id UUID NOT NULL REFERENCES agent_runs(id),
    turn_id UUID NOT NULL REFERENCES agent_turns(id),
    sequence_no BIGINT NOT NULL,
    step_type TEXT NOT NULL,
    status TEXT NOT NULL,
    input_ref TEXT,
    output_ref TEXT,
    idempotency_key TEXT,
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    error_code TEXT,
    metadata JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    version BIGINT NOT NULL DEFAULT 1,
    UNIQUE(turn_id, sequence_no)
);
```

Message IR 使用 RFC-0002 定义的规范化结构。

持久化 Message 时必须保存其 Schema Version。

对于大型 Message Payload，可使用 Artifact Reference，而不是将二进制或大型内容直接写入状态表。

### 5.5 Task Tables

#### tasks

```sql
CREATE TABLE tasks (
    id UUID PRIMARY KEY,
    parent_task_id UUID REFERENCES tasks(id),
    owner_agent_id UUID,
    assigned_agent_id UUID,
    workflow_run_id UUID,

    task_type TEXT NOT NULL,
    status TEXT NOT NULL,
    priority INTEGER NOT NULL DEFAULT 0,

    input_ref TEXT,
    result_ref TEXT,

    idempotency_key TEXT,
    retry_count INTEGER NOT NULL DEFAULT 0,
    max_retries INTEGER NOT NULL DEFAULT 3,

    lease_owner UUID,
    lease_expires_at TIMESTAMPTZ,

    deadline_at TIMESTAMPTZ,

    error_code TEXT,
    error_message TEXT,

    metadata JSONB NOT NULL DEFAULT '{}',

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    version BIGINT NOT NULL DEFAULT 1
);
```

Task 状态由 RFC-0003 和 RFC-0005 定义的生命周期约束。

数据库必须拒绝非法状态转换，至少在 Repository 层强制验证。

### 5.6 Workflow Tables

#### workflow_runs

保存 Workflow Definition Snapshot、状态、输入输出和执行进度。

#### workflow_steps

保存 Workflow Step 的稳定身份、执行顺序、依赖关系和状态。

Workflow 状态和恢复语义遵循 RFC-0005。

Workflow 的执行状态不能仅保存在 Lisp Image 的局部变量或 Closure 中。

### 5.7 Tool and Execution References

Tool Invocation 和 Execution Session 必须具有持久化关联。

建议保存：

- Tool Invocation ID
- Agent Run ID
- Agent Step ID
- Tool Definition Snapshot
- Execution Request ID
- Execution Session ID
- Idempotency Key
- Authorization Decision Reference
- Execution Status
- Result Artifact Reference

具体 Execution Request 和 Session 状态遵循 RFC-0006。

不能仅因为 Agent Step 未完成，就认定外部 Tool 尚未执行。

---

## 6. Event Sourcing and Event Log

### 6.1 Event Sourcing Boundary

本项目采用 Hybrid Event Sourcing。

以下数据采用 State + Event：

- Agent Run
- Task
- Agent Turn
- Agent Step
- Workflow Run
- Tool Invocation
- Execution Lifecycle
- Definition Activation
- Checkpoint Lifecycle
- Recovery Lifecycle

以下数据不要求完整 Event Sourcing：

- Runtime 配置
- Repository 索引
- 临时缓存
- Embedding Cache
- Derived Search Index
- 可重新计算的统计数据

Memory Record 的生命周期和审计由 RFC-0007 定义，本 RFC 仅提供公共事件基础设施。

### 6.2 Event Structure

定义：

```lisp
(defclass persistent-event ()
  ((event-id
    :initarg :event-id
    :reader event-id)
   (event-type
    :initarg :event-type
    :reader event-type)
   (event-version
    :initarg :event-version
    :reader event-version)
   (aggregate-type
    :initarg :aggregate-type
    :reader event-aggregate-type)
   (aggregate-id
    :initarg :aggregate-id
    :reader event-aggregate-id)
   (aggregate-version
    :initarg :aggregate-version
    :reader event-aggregate-version)
   (sequence-no
    :initarg :sequence-no
    :reader event-sequence-no)
   (occurred-at
    :initarg :occurred-at
    :reader event-occurred-at)
   (recorded-at
    :initarg :recorded-at
    :reader event-recorded-at)
   (correlation-id
    :initarg :correlation-id
    :reader event-correlation-id)
   (causation-id
    :initarg :causation-id
    :reader event-causation-id)
   (run-id
    :initarg :run-id
    :reader event-run-id)
   (task-id
    :initarg :task-id
    :reader event-task-id)
   (payload
    :initarg :payload
    :reader event-payload)
   (metadata
    :initarg :metadata
    :reader event-metadata)))
```

事件必须具备：

- 全局唯一 `event-id`。
- 明确的 `event-type`。
- `event-version`。
- Aggregate Identity。
- Aggregate Version。
- Correlation ID。
- Causation ID。
- Occurred At。
- Recorded At。
- Schema Version。
- Payload。

`occurred_at` 是业务事件发生时间，`recorded_at` 是数据库记录时间。二者不能混用。

### 6.3 Event Table

```sql
CREATE TABLE event_log (
    event_id UUID PRIMARY KEY,

    event_type TEXT NOT NULL,
    event_version INTEGER NOT NULL,

    aggregate_type TEXT NOT NULL,
    aggregate_id UUID NOT NULL,
    aggregate_version BIGINT NOT NULL,
    sequence_no BIGINT NOT NULL,

    correlation_id UUID,
    causation_id UUID,

    runtime_id UUID,
    runtime_epoch BIGINT,

    run_id UUID,
    task_id UUID,

    occurred_at TIMESTAMPTZ NOT NULL,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    payload JSONB NOT NULL,
    metadata JSONB NOT NULL DEFAULT '{}',

    UNIQUE(aggregate_type, aggregate_id, sequence_no)
);
```

建议索引：

```sql
CREATE INDEX idx_event_log_aggregate
ON event_log(aggregate_type, aggregate_id, sequence_no);

CREATE INDEX idx_event_log_run
ON event_log(run_id, recorded_at);

CREATE INDEX idx_event_log_task
ON event_log(task_id, recorded_at);

CREATE INDEX idx_event_log_correlation
ON event_log(correlation_id);

CREATE INDEX idx_event_log_type_time
ON event_log(event_type, recorded_at);
```

Event Log MUST 采用 Append-only 语义。

应用层不允许 UPDATE 或 DELETE 已提交事件。

对数据库权限，应将事件写入权限与事件读取权限分开。

### 6.4 Event Categories

标准事件类型：

**Runtime Events**

- `runtime.started`
- `runtime.stopping`
- `runtime.stopped`
- `runtime.recovered`
- `runtime.health_changed`

**Agent Events**

- `agent.created`
- `agent.initialized`
- `agent.run.started`
- `agent.run.paused`
- `agent.run.resumed`
- `agent.run.completed`
- `agent.run.failed`
- `agent.run.cancelled`

**Turn and Step Events**

- `agent.turn.started`
- `agent.turn.completed`
- `agent.step.started`
- `agent.step.completed`
- `agent.step.failed`

**Task Events**

- `task.created`
- `task.assigned`
- `task.started`
- `task.progressed`
- `task.completed`
- `task.failed`
- `task.cancelled`
- `task.requeued`

**Tool and Execution Events**

- `tool.invocation.started`
- `tool.invocation.completed`
- `tool.invocation.failed`
- `execution.requested`
- `execution.authorized`
- `execution.started`
- `execution.completed`
- `execution.failed`
- `execution.indeterminate`

**Checkpoint Events**

- `checkpoint.created`
- `checkpoint.validated`
- `checkpoint.restored`
- `checkpoint.rejected`

**Definition Events**

- `definition.registered`
- `definition.activated`
- `definition.deactivated`
- `definition.deprecated`

**Recovery Events**

- `recovery.started`
- `recovery.run_detected`
- `recovery.run_resumed`
- `recovery.run_reconciled`
- `recovery.run_aborted`
- `recovery.completed`

事件类型必须稳定，事件名称不能随意复用。

### 6.5 Event Ordering

Event Log 提供 Aggregate 内部顺序。

同一个 Aggregate 的事件必须按照 `sequence_no` 严格递增。

不同 Aggregate 之间不承诺全局业务顺序。

数据库时间戳不作为严格事件排序依据。

对于同一个 Aggregate：

```text
Aggregate Version 1
    |
Event Sequence 1
    |
Aggregate Version 2
    |
Event Sequence 2
    |
Aggregate Version 3
```

Sequence Number 必须通过事务内的 Aggregate Version 更新和唯一约束进行控制。

禁止通过 `MAX(sequence_no) + 1` 在事务外生成序列号。

### 6.6 Event Payload Versioning

每种 Event Type 必须具有 Schema Version。

系统 MUST 支持：

- Event Payload Validation。
- Event Schema Version。
- Upcasting。
- Backward-compatible Reader。
- Historical Event Inspection。

事件升级通过 Upcaster 实现：

```lisp
(defgeneric upcast-event
    (event-type from-version to-version payload))
```

原始 Event Log 不得被升级过程覆盖。

Upcaster 只能在读取或投影过程中转换事件。

---

## 7. Transactional State and Event Consistency

### 7.1 Core Rule

状态变更与对应事件必须在同一个 PostgreSQL Transaction 中提交。

错误做法：

```text
Update Agent Run
Commit

Publish Event
```

如果进程在两步之间崩溃，就会产生状态与事件不一致。

正确做法：

```text
BEGIN

Update Agent Run
Insert Event Log
Insert Outbox Record

COMMIT
```

Event Bus 的发布发生在事务提交之后，由 Outbox Dispatcher 负责。

### 7.2 Transactional Outbox

```sql
CREATE TABLE event_outbox (
    id UUID PRIMARY KEY,
    event_id UUID NOT NULL REFERENCES event_log(event_id),

    destination TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',

    attempts INTEGER NOT NULL DEFAULT 0,
    next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    locked_by UUID,
    locked_until TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    published_at TIMESTAMPTZ,

    UNIQUE(event_id, destination)
);
```

Outbox Dispatcher 负责：

1. 查询待投递记录。
2. 获取短期 Lease。
3. 将事件发送给 Event Bus。
4. 标记投递状态。
5. 失败时退避重试。
6. 超过限制时进入 Dead Letter 状态。

多个 Dispatcher 可使用 `FOR UPDATE SKIP LOCKED` 并发领取任务。

Outbox 发送可能发生重复。

消费者必须具备幂等能力。

### 7.3 Inbox

```sql
CREATE TABLE event_inbox (
    consumer_name TEXT NOT NULL,
    event_id UUID NOT NULL,
    received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    processed_at TIMESTAMPTZ,
    status TEXT NOT NULL DEFAULT 'received',
    error_message TEXT,
    PRIMARY KEY (consumer_name, event_id)
);
```

消费者处理逻辑：

```text
BEGIN

Insert Inbox Record
    |
Already Exists?
    |
Yes -> Skip
    |
No
    |
Apply Consumer State Mutation
    |
Mark Inbox Processed

COMMIT
```

Inbox 记录与消费者业务状态变更必须在同一事务中提交。

如果消费者调用外部服务，Inbox 不能独自保证外部调用幂等，必须使用独立 Idempotency Key 和 Reconciliation。

### 7.4 Transaction API

定义：

```lisp
(defgeneric call-with-transaction
    (database function &key isolation-level))

(defgeneric persist-state
    (repository entity &key expected-version))

(defgeneric append-event
    (event-store event))

(defgeneric enqueue-outbox
    (outbox event destination))

(defgeneric commit-state-transition
    (persistence-service aggregate new-state event))
```

`commit-state-transition` 是主要业务入口。

示意：

```lisp
(defun complete-agent-step (step-id result)
  (call-with-transaction
   *database*
   (lambda ()
     (let* ((step (load-agent-step step-id))
            (event (make-step-completed-event step result)))
       (validate-state-transition step :completed)
       (persist-state *step-repository*
                      (update-step-state step :completed)
                      :expected-version (entity-version step))
       (append-event *event-store* event)
       (enqueue-outbox *outbox* event "runtime-event-bus")))))
```

此示例中所有写操作必须共享同一事务连接和事务上下文。

---

## 8. Optimistic Concurrency and Idempotency

### 8.1 Optimistic Concurrency

所有重要 Aggregate MUST 使用 Version。

更新时：

```sql
UPDATE agent_runs
SET status = $1,
    version = version + 1,
    updated_at = now()
WHERE id = $2
  AND version = $3;
```

如果更新行数为零，则产生并发冲突。

不得静默覆盖其他 Worker 或 Runtime 的更新。

定义 Condition：

- `concurrency-conflict`
- `aggregate-version-mismatch`
- `event-sequence-conflict`

### 8.2 Aggregate Locking

一般状态更新优先使用 Optimistic Concurrency。

对于任务领取、Lease 转移和关键状态转换，可使用：

- `SELECT ... FOR UPDATE`
- Conditional UPDATE
- `SKIP LOCKED`

不得在持有数据库事务锁时等待模型响应、执行外部 Tool 或进行长时间网络请求。

### 8.3 Idempotency Key

以下操作 MUST 支持 Idempotency Key：

- Agent Run Creation
- Task Creation
- Tool Invocation
- Execution Request
- External API Request
- Workflow Step Execution
- Recovery Operation

建议：

```sql
CREATE TABLE idempotency_records (
    scope TEXT NOT NULL,
    idempotency_key TEXT NOT NULL,
    request_hash TEXT NOT NULL,
    status TEXT NOT NULL,
    result_ref TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ,
    PRIMARY KEY(scope, idempotency_key)
);
```

同一个 Key：

- 相同 Request Hash：返回已有执行记录或结果。
- 不同 Request Hash：拒绝请求。
- 仍在执行：返回已有运行状态。
- 结果未知：进入 Reconciliation，不得假设失败。

Idempotency Key 的作用域必须明确，不能简单地在整个系统中共享一个全局 Key 空间。

### 8.4 Delivery Guarantees

本系统提供：

| Operation | Guarantee |
|---|---|
| PostgreSQL Transaction | ACID |
| Event Log Append | Transactional |
| Outbox Delivery | At-least-once |
| Inbox Processing | Effectively-once DB mutation |
| External Tool Execution | Depends on backend and idempotency |
| External Side Effects | No universal exactly-once guarantee |

必须明确区分：

- Event Delivered
- Event Consumed
- Handler Committed
- External Side Effect Completed

这四个状态不能混为一谈。

---

## 9. Checkpoint Architecture

### 9.1 Purpose

Checkpoint 用于降低恢复成本。

它保存 Agent Run 在特定执行边界上的可恢复状态。

Checkpoint 不是 Lisp Image 的内存 Dump，也不是对任意 CLOS Object 的二进制序列化。

Checkpoint 必须采用显式、版本化、可验证的 Serialization Contract。

### 9.2 Checkpoint Object

```lisp
(defclass agent-checkpoint ()
  ((id
    :initarg :id
    :reader checkpoint-id)
   (run-id
    :initarg :run-id
    :reader checkpoint-run-id)
   (sequence-no
    :initarg :sequence-no
    :reader checkpoint-sequence-no)
   (event-position
    :initarg :event-position
    :reader checkpoint-event-position)
   (definition-snapshot-id
    :initarg :definition-snapshot-id
    :reader checkpoint-definition-snapshot-id)
   (runtime-version
    :initarg :runtime-version
    :reader checkpoint-runtime-version)
   (schema-version
    :initarg :schema-version
    :reader checkpoint-schema-version)
   (payload-reference
    :initarg :payload-reference
    :reader checkpoint-payload-reference)
   (payload-hash
    :initarg :payload-hash
    :reader checkpoint-payload-hash)
   (created-at
    :initarg :created-at
    :reader checkpoint-created-at)))
```

### 9.3 Checkpoint Table

```sql
CREATE TABLE checkpoints (
    id UUID PRIMARY KEY,

    run_id UUID NOT NULL REFERENCES agent_runs(id),
    sequence_no BIGINT NOT NULL,

    aggregate_version BIGINT NOT NULL,
    event_position BIGINT NOT NULL,

    definition_snapshot_id UUID NOT NULL,

    runtime_version TEXT NOT NULL,
    schema_version INTEGER NOT NULL,

    payload_ref TEXT NOT NULL,
    payload_hash TEXT NOT NULL,

    status TEXT NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    UNIQUE(run_id, sequence_no)
);
```

### 9.4 Checkpoint Contents

Checkpoint SHOULD 包含：

- Agent Run ID。
- Agent Definition Snapshot ID。
- 当前 Agent Run 状态。
- 当前 Turn ID。
- 当前 Step ID。
- 已完成的 Step References。
- Message IR References。
- Context Snapshot Reference。
- Task References。
- Workflow Position。
- Memory Reference。
- Budget Usage。
- Cancellation State。
- Event Position。
- Runtime Compatibility Version。

Checkpoint 不应包含：

- 活跃线程句柄。
- Process Pointer。
- Socket Descriptor。
- 数据库 Connection。
- 任意 Closure 的内存地址。
- 未持久化的动态变量。
- 原始 Secret。
- 可绕过 RFC-0006 的 Capability。
- 无法安全恢复的外部进程状态。

### 9.5 Checkpoint Consistency

Checkpoint 必须在一致性边界创建。

推荐流程：

```text
Acquire Run Lock
    |
Load Current Aggregate State
    |
Verify Aggregate Version
    |
Serialize Recoverable State
    |
Write Checkpoint Artifact
    |
Verify Payload Hash
    |
BEGIN TRANSACTION
    |
Insert Checkpoint Metadata
Update Run.latest_checkpoint_id
Append checkpoint.created Event
Insert Outbox Record
    |
COMMIT
    |
Release Run Lock
```

Checkpoint Artifact 应先写入 Artifact Store，再提交数据库引用。

如果数据库事务失败，Artifact Store 中可能出现孤立 Artifact，后续由 Garbage Collector 清理。

不能先提交 Checkpoint 数据库记录，再假设外部 Artifact 一定写入成功。

### 9.6 Checkpoint Frequency

系统 SHOULD 支持：

- Turn Boundary Checkpoint。
- Task Completion Checkpoint。
- Workflow Step Boundary Checkpoint。
- Tool Execution Boundary Checkpoint。
- Periodic Checkpoint。
- Manual Checkpoint。

初始默认策略：

1. Agent Turn 完成后创建 Checkpoint。
2. 长时间运行的 Workflow 按 Step Boundary 创建 Checkpoint。
3. 高成本或长耗时任务可配置 Periodic Checkpoint。
4. Tool Execution 前后记录持久化状态，但不一定创建完整 Checkpoint。
5. 失败或中断时尽可能创建 Recovery Checkpoint。

Checkpoint 频率由配置决定，不应为了追求高恢复粒度而产生大量冗余快照。

---

## 10. Definition Snapshot

### 10.1 Requirement

根据 RFC-0008，Definition 可以动态修改和激活新版本。

但一个正在运行的 Agent Run 必须保持其原始执行语义。

因此：

> 每个 Agent Run 必须固定引用一个不可变 Definition Snapshot。

同样适用于：

- Tool Definition
- Workflow Definition
- Policy Definition
- Model Configuration
- Memory Policy
- Execution Profile

### 10.2 Definition Snapshot Model

```lisp
(defclass definition-snapshot ()
  ((id
    :initarg :id
    :reader snapshot-id)
   (definition-id
    :initarg :definition-id
    :reader snapshot-definition-id)
   (definition-version
    :initarg :definition-version
    :reader snapshot-definition-version)
   (content-hash
    :initarg :content-hash
    :reader snapshot-content-hash)
   (schema-version
    :initarg :schema-version
    :reader snapshot-schema-version)
   (source-reference
    :initarg :source-reference
    :reader snapshot-source-reference)
   (normalized-content
    :initarg :normalized-content
    :reader snapshot-normalized-content)
   (created-at
    :initarg :created-at
    :reader snapshot-created-at)))
```

### 10.3 Snapshot Table

```sql
CREATE TABLE definition_snapshots (
    id UUID PRIMARY KEY,

    definition_id UUID NOT NULL,
    definition_version TEXT NOT NULL,

    content_hash TEXT NOT NULL UNIQUE,

    schema_version INTEGER NOT NULL,

    source_ref TEXT NOT NULL,
    normalized_content JSONB NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),

    UNIQUE(definition_id, definition_version)
);
```

### 10.4 Snapshot Rules

Definition Snapshot 必须：

- Immutable。
- Content-addressable。
- Versioned。
- Hash-verifiable。
- Schema-versioned。
- Reconstructable。

Snapshot 内容包含 Definition 的规范化结构和必要的执行配置引用。

不应将任意编译后的 SBCL Machine Code 当作跨版本稳定的 Definition 格式。

运行时加载应根据 Snapshot 和兼容的 Plugin/Runtime 实现重建。

### 10.5 Policy and Security Snapshot

Security Policy Snapshot 不意味着旧权限永远有效。

即使 Agent Run 绑定旧 Definition Snapshot：

- Capability 仍可能过期。
- Capability 仍可能被撤销。
- Security Policy 仍可施加新的强制限制。
- Execution Profile 仍可能被管理员禁用。
- 外部执行请求仍必须重新授权。

安全策略的即时收紧优先于 Definition Snapshot 的历史一致性。

### 10.6 Snapshot Dependency Graph

Definition Snapshot 应记录依赖：

```text
Agent Snapshot
    |
    +-- Model Configuration Snapshot
    |
    +-- Tool Definition Snapshots
    |
    +-- Workflow Snapshot
    |
    +-- Memory Policy Snapshot
    |
    +-- Security Policy Reference
    |
    +-- Execution Profile Reference
```

依赖关系必须可验证。

Snapshot 引用的 Plugin Version 或 Runtime Interface 不可用时，Run 必须进入 Compatibility Error 或 Manual Intervention 状态，不得静默加载不兼容版本。

---

## 11. Runtime Recovery

### 11.1 Recovery Goals

当 Lisp Image 重启时，Recovery Manager 必须能够：

1. 确认 Runtime Ownership。
2. 识别上次 Runtime Epoch。
3. 扫描未完成 Agent Run。
4. 扫描未完成 Task。
5. 扫描未完成 Workflow。
6. 验证 Definition Snapshot。
7. 查找最新有效 Checkpoint。
8. 检查外部 Execution 状态。
9. 恢复可安全继续的工作。
10. 将不可确定的工作置于人工处理或 Reconciliation 状态。

### 11.2 Recovery Manager

定义：

```lisp
(defclass recovery-manager ()
  ((runtime-context
    :initarg :runtime-context
    :reader recovery-runtime-context)
   (state-repository
    :initarg :state-repository
    :reader recovery-state-repository)
   (event-store
    :initarg :event-store
    :reader recovery-event-store)
   (checkpoint-store
    :initarg :checkpoint-store
    :reader recovery-checkpoint-store)
   (reconciliation-service
    :initarg :reconciliation-service
    :reader recovery-reconciliation-service)
   (recovery-policy
    :initarg :recovery-policy
    :reader recovery-policy)))
```

核心 API：

```lisp
(defgeneric initialize-recovery-manager (manager))

(defgeneric scan-incomplete-runs (manager))

(defgeneric scan-incomplete-tasks (manager))

(defgeneric scan-incomplete-workflows (manager))

(defgeneric validate-recovery-candidate (manager candidate))

(defgeneric select-recovery-checkpoint (manager run))

(defgeneric restore-agent-run (manager run checkpoint))

(defgeneric reconcile-external-execution (manager execution))

(defgeneric recover-agent-run (manager run-id))

(defgeneric recover-task (manager task-id))

(defgeneric recover-workflow (manager workflow-run-id))

(defgeneric run-recovery-cycle (manager))

(defgeneric recovery-status (manager))
```

### 11.3 Recovery Lifecycle

```text
CREATED
   |
SCANNING
   |
CANDIDATES_FOUND
   |
VALIDATING
   |
RECONCILING
   |
RESTORING
   |
RESUMING
   |
COMPLETED
```

异常状态：

- `FAILED`
- `BLOCKED`
- `MANUAL_INTERVENTION_REQUIRED`
- `CANCELLED`

Recovery Manager 必须记录每一次恢复尝试。

### 11.4 Recovery Decision

每个 Run 进入以下决策之一：

| Decision | Meaning |
|---|---|
| RESUME | 可以安全继续 |
| REPLAY | 可以从 Checkpoint 后重放确定性事件 |
| RECONCILE | 需要核对外部副作用 |
| RETRY | 操作可证明安全且具有幂等性 |
| CANCEL | 根据取消请求终止 |
| MANUAL | 需要人工确认 |
| ABORT | 不可恢复或违反安全策略 |

默认策略必须保守。

如果无法确定外部操作是否已经产生副作用，不得直接 RETRY。

### 11.5 Recovery Candidate Scan

扫描示例：

```sql
SELECT id, status, runtime_id, runtime_epoch
FROM agent_runs
WHERE status IN (
    'queued',
    'running',
    'waiting',
    'paused',
    'recovering'
)
ORDER BY created_at;
```

实际查询必须结合 Runtime Ownership、Lease、Deadline 和 Cancellation 状态。

不能仅凭旧 Runtime Heartbeat 超时就立即判定其所有执行都已安全停止。

### 11.6 Runtime Epoch and Lease

Runtime 启动：

1. 创建新的 Runtime Epoch。
2. 获取 Runtime Lease。
3. 验证旧 Epoch 的 Lease 是否过期。
4. 确认是否存在旧 Runtime 的活跃执行。
5. 进入 Recovery 阶段。
6. 完成必要恢复后开始接受新任务。

Lease 采用短期有效期和周期性 Heartbeat。

Lease 转移必须通过事务或 Conditional Update 实现。

旧 Runtime 恢复运行时，必须检测 Lease 是否仍然有效。失去 Lease 的 Runtime 不得继续领取任务或提交新的权威状态变更。

对外部副作用，Lease 不能保证已经启动的旧进程立即停止，因此仍然需要 RFC-0006 的 Backend Fencing 和执行状态核对。

### 11.7 Recovery Checkpoint Selection

恢复时选择：

- Payload Hash 验证通过。
- Schema Version 可升级。
- Definition Snapshot 可用。
- Runtime Version 兼容。
- Aggregate Version 与 Event Position 一致。
- 未被标记为无效或过期。

如果最新 Checkpoint 不符合条件，可以回退到前一个有效 Checkpoint。

不能只依据 `created_at` 选择 Checkpoint。

### 11.8 Event Replay

Replay 用于重建 Checkpoint 之后的确定性状态。

```text
Checkpoint N
    |
Event N+1
    |
Event N+2
    |
Event N+3
    |
Current State
```

Replay 必须满足：

- Event Sequence 连续性检查。
- Event Schema Upcasting。
- Aggregate Version 验证。
- Deterministic Reducer。
- Side Effect Suppression。

**Replay 不得重新执行模型请求、Tool Invocation 或外部 Execution。**

外部操作只能通过 Reconciliation 判断是否需要继续。

定义：

```lisp
(defgeneric apply-event
    (aggregate event))

(defgeneric replay-events
    (aggregate events))

(defgeneric verify-event-chain
    (event-store aggregate-id))
```

Event Replay 只负责状态重建，不负责重新产生历史副作用。

### 11.9 Recovery of External Operations

这是系统恢复的关键风险点。

考虑：

```text
Agent
  |
Tool Invocation
  |
External API Request
  |
External API Successfully Executes
  |
Lisp Image Crashes
  |
Result Not Persisted
```

重启后，系统不能因为没有结果记录就假定 API 请求失败。

恢复逻辑：

1. 读取原始 Idempotency Key。
2. 查询外部服务执行记录。
3. 查询 Execution Backend 状态。
4. 如果存在已完成结果，恢复结果引用。
5. 如果能够证明未执行，可以安全重新提交。
6. 如果无法确认，标记为 `INDETERMINATE`。
7. 根据风险策略进入人工处理。

对于 RFC-0006 的 Execution Session，遵循其 `INDETERMINATE` 语义。

### 11.10 Recovery Policy

建议提供：

```lisp
(define-recovery-policy default-recovery-policy
  (:agent-run
   :on-crash :checkpoint-resume
   :on-unknown-outcome :reconcile
   :on-incompatible-definition :manual)

  (:task
   :on-crash :requeue-if-unstarted
   :on-running :reconcile
   :on-max-retries :manual)

  (:workflow
   :on-crash :resume-from-checkpoint
   :on-unknown-step :reconcile)

  (:external-execution
   :on-unknown-outcome :indeterminate
   :on-timeout :query-backend
   :on-unavailable-backend :manual))
```

该 DSL 由 RFC-0008 的 `define-policy` 扩展实现。

Recovery Policy 不能覆盖 RFC-0006 的强制安全约束。

---

## 12. Task Recovery and Scheduling

### 12.1 Task Claiming

Task Scheduler 不能依赖内存队列作为权威任务来源。

PostgreSQL 是 Task Queue 的持久化基础。

示例：

```sql
WITH candidate AS (
    SELECT id
    FROM tasks
    WHERE status = 'queued'
      AND (lease_expires_at IS NULL OR lease_expires_at < now())
      AND (deadline_at IS NULL OR deadline_at > now())
    ORDER BY priority DESC, created_at ASC
    FOR UPDATE SKIP LOCKED
    LIMIT 1
)
UPDATE tasks
SET status = 'assigned',
    lease_owner = $1,
    lease_expires_at = now() + interval '30 seconds',
    updated_at = now(),
    version = version + 1
WHERE id IN (SELECT id FROM candidate)
RETURNING *;
```

实际实现必须将 Task Claim、状态事件和 Outbox 写入同一个事务。

### 12.2 Task Lease

Task Lease 包含：

- Owner ID
- Lease Expiration
- Heartbeat
- Claim Version

Worker 必须定期续租。

如果 Lease 过期，Task 可以被重新领取，但必须先检查之前的执行是否已经产生副作用。

### 12.3 Task Retry

Retry 必须区分：

- Never Started
- Started Without External Side Effect
- External Side Effect Confirmed
- External Side Effect Unknown
- Completed

只有可以证明安全的操作才能自动 Retry。

Retry Policy 至少包含：

- Maximum Attempts
- Backoff Strategy
- Maximum Delay
- Deadline
- Error Classification
- Idempotency Requirement

---

## 13. Persistence of Memory

Memory Architecture 由 RFC-0007 负责。

本 RFC 定义公共持久化约束：

1. Memory Record 必须具有稳定 ID。
2. Memory Scope 必须持久化。
3. Memory Provenance 必须可追溯。
4. Memory Access Control 必须可验证。
5. Memory Index 与 Memory Record 之间必须支持一致性修复。
6. Embedding 和 Vector Index 可以异步更新。
7. Memory Consolidation 必须支持重复执行和幂等处理。
8. Agent Run 必须记录所使用的 Memory Context Snapshot 或可重建的引用。

Memory Retrieval 的临时结果不必全部持久化，但影响重要决策的输入上下文应具有可审计的引用。

删除和保留策略遵循 RFC-0007。

---

## 14. Event Bus Integration

Event Log 和 Event Bus 是不同的系统组件。

### 14.1 Event Log

负责：

- Durable Storage
- Historical Query
- Audit
- Replay
- Recovery

### 14.2 Event Bus

负责：

- Runtime Notification
- Plugin Notification
- Agent Coordination
- Scheduler Trigger
- Async Processing

### 14.3 Event Flow

```text
Business Transaction
       |
       +--> State Store
       |
       +--> Event Log
       |
       +--> Outbox
                |
             Dispatcher
                |
             Event Bus
                |
       +--------+--------+
       |                 |
   Scheduler        Plugin Consumer
       |                 |
   Agent Runtime     Other Services
```

Event Bus 中丢失的通知可以通过 Event Log 和 Outbox 扫描恢复。

任何业务关键状态都不得仅依赖 Event Bus 内存消息。

---

## 15. Runtime Recovery and Lisp Image Lifecycle

### 15.1 Image Independence

Lisp Image 不是持久化数据库。

系统不得假设以下内容能够可靠跨重启恢复：

- Dynamic Binding
- Thread State
- In-memory Queue
- CLOS Instance
- Open Socket
- DB Connection
- Process Handle
- Closure
- Runtime Scheduler State

这些对象必须能够从持久化记录重建，或者在恢复时被明确标记为不可恢复。

### 15.2 Startup Sequence

建议 Runtime 启动流程：

```text
Load Lisp Image
     |
Load ASDF Systems
     |
Initialize Configuration
     |
Connect PostgreSQL
     |
Verify Schema Version
     |
Acquire Runtime Lease
     |
Initialize Plugins
     |
Initialize Persistence Services
     |
Initialize Event Infrastructure
     |
Run Recovery Manager
     |
Restore Scheduler
     |
Start Event Consumers
     |
Mark Runtime READY
     |
Accept New Tasks
```

Plugin 生命周期遵循 RFC-0004。

Recovery Manager 应在接受新任务之前完成关键状态扫描。

系统可以配置受限启动模式，在恢复过程中只允许健康检查和管理操作。

### 15.3 Graceful Shutdown

正常关闭：

1. 停止接受新 Task。
2. 停止领取新 Task。
3. 向 Agent Run 发送协作式停止请求。
4. 等待安全的执行边界。
5. 保存必要 Checkpoint。
6. 持久化最终状态。
7. 停止 Event Consumers。
8. 刷新 Outbox。
9. 停止 Plugins。
10. 释放 Runtime Lease。
11. 关闭数据库连接。
12. 退出 Lisp Image。

超时或无法安全结束的任务必须保留可恢复状态，不得为了优雅退出而伪造 Completed。

---

## 16. Runtime Schema and Migration

### 16.1 Migration Strategy

采用版本化数据库迁移。

推荐：

- SQL Migration Files。
- ASDF Migration Loader。
- Migration Version Table。
- Transactional Migration。
- Explicit Rollback Strategy。

Schema Migration 必须可追踪。

### 16.2 Migration Table

```sql
CREATE TABLE schema_migrations (
    version TEXT PRIMARY KEY,
    checksum TEXT NOT NULL,
    applied_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    execution_time_ms BIGINT
);
```

Migration 不得静默修改已经提交的历史事件。

Event Schema Version 与 Database Schema Version 是两个不同概念。

### 16.3 Compatibility

Runtime 启动时必须检查：

- Database Schema Compatibility。
- Event Schema Compatibility。
- Checkpoint Schema Compatibility。
- Definition Snapshot Compatibility。
- Plugin Compatibility。

如果存在不可兼容情况，应进入 Startup Blocked 状态，而不是尝试猜测性转换。

---

## 17. Artifact Storage

大型数据不应直接放入 Event Log 或状态表。

建议独立 Artifact Store：

```text
Artifact Store
    |
    +-- Agent Message Payloads
    +-- Context Snapshots
    +-- Checkpoint Payloads
    +-- Tool Outputs
    +-- Execution Logs
    +-- Generated Files
    +-- Model Attachments
```

PostgreSQL 保存 Artifact Metadata 和 Reference。

Artifact Reference 应包含：

- Artifact ID
- Storage Provider
- Object Key
- Content Hash
- Size
- Media Type
- Schema Version
- Access Policy
- Created At

Artifact 必须经过 Access Control。

不得将 Artifact URL 直接视为授权凭证。

Artifact Store 可以先实现本地文件系统 Adapter，之后支持 S3-compatible Storage。

初始实现应保持统一接口。

---

## 18. Security and Audit

持久化系统必须与 RFC-0006 Security Architecture 集成。

### 18.1 Security Requirements

- Agent 只能访问其授权范围内的数据。
- Agent 不能直接修改 Event Log。
- Plugin 不能绕过 Repository Authorization。
- Recovery Manager 必须重新验证 Capability。
- Definition Snapshot 不得包含明文 Secret。
- Event Payload 必须执行敏感字段过滤。
- Checkpoint 必须执行数据访问控制。
- Artifact Reference 必须受授权保护。
- Cross-Agent Memory 和 Task Access 必须遵循 RFC-0005、RFC-0007。

### 18.2 Audit Integrity

Event Log SHOULD 使用受控数据库角色实现 Append-only。

对于更高审计要求，可增加：

- Periodic Hash Chain。
- Batch Merkle Root。
- External Immutable Archive。
- Signed Audit Manifest。

初始版本不要求引入复杂的分布式密码学审计系统。

### 18.3 Data Retention

必须区分：

- Operational Event
- Audit Event
- Debug Log
- Model Trace
- Memory Record
- Artifact

不同数据采用不同 Retention Policy。

删除业务数据不能自动删除依法或按安全策略必须保留的审计记录。

敏感数据尽量采用引用和受控存储，避免复制到多个不可变日志中。

---

## 19. Observability

Persistence 和 Recovery 必须提供可观测性。

### 19.1 Metrics

建议指标：

- `persistence_transaction_total`
- `persistence_transaction_failure_total`
- `persistence_transaction_duration_seconds`
- `event_log_append_total`
- `event_outbox_pending`
- `event_outbox_delivery_failure_total`
- `event_inbox_duplicate_total`
- `event_consumer_lag`
- `checkpoint_create_total`
- `checkpoint_restore_total`
- `checkpoint_validation_failure_total`
- `recovery_run_total`
- `recovery_failure_total`
- `recovery_duration_seconds`
- `recovery_manual_intervention_total`
- `task_lease_expiration_total`
- `task_requeue_total`
- `execution_indeterminate_total`

### 19.2 Trace Context

所有持久化事件和操作应尽可能传播：

- Trace ID
- Correlation ID
- Causation ID
- Agent Run ID
- Task ID
- Runtime Epoch

跨 Agent Handoff 时应保留因果关系。

### 19.3 Recovery Dashboard

管理接口 SHOULD 提供：

- Incomplete Runs
- Incomplete Tasks
- Pending Outbox Events
- Dead Letter Events
- Invalid Checkpoints
- Indeterminate Executions
- Recovery Attempts
- Expired Leases
- Schema Compatibility Errors

---

## 20. Conditions and Restarts

定义以下 Conditions：

```lisp
(define-condition persistence-error (error) ())
(define-condition transaction-failed (persistence-error) ())
(define-condition concurrency-conflict (persistence-error) ())
(define-condition aggregate-version-mismatch (persistence-error) ())
(define-condition event-sequence-conflict (persistence-error) ())
(define-condition event-schema-invalid (persistence-error) ())
(define-condition event-replay-failed (persistence-error) ())
(define-condition checkpoint-invalid (persistence-error) ())
(define-condition checkpoint-incompatible (persistence-error) ())
(define-condition definition-snapshot-missing (persistence-error) ())
(define-condition recovery-failed (persistence-error) ())
(define-condition recovery-blocked (persistence-error) ())
(define-condition external-outcome-unknown (persistence-error) ())
(define-condition idempotency-conflict (persistence-error) ())
(define-condition artifact-unavailable (persistence-error) ())
(define-condition runtime-lease-lost (persistence-error) ())
```

建议 Restarts：

- `retry-transaction`
- `reload-aggregate`
- `retry-event-delivery`
- `use-previous-checkpoint`
- `defer-recovery`
- `request-manual-intervention`
- `abort-recovery`

Restart 不得绕过安全限制、重复执行未知副作用或静默丢弃已提交事件。

---

## 21. Common Lisp API

### 21.1 Persistence Service

```lisp
(defclass persistence-service ()
  ((database :initarg :database :reader persistence-database)
   (repositories :initarg :repositories
                 :reader persistence-repositories)
   (event-store :initarg :event-store
                :reader persistence-event-store)
   (checkpoint-store :initarg :checkpoint-store
                     :reader persistence-checkpoint-store)))
```

### 21.2 Repository Generic Functions

```lisp
(defgeneric repository-get (repository id))

(defgeneric repository-save
    (repository entity &key expected-version))

(defgeneric repository-delete
    (repository id &key expected-version))

(defgeneric repository-list
    (repository &key filters limit offset))

(defgeneric repository-exists-p
    (repository id))
```

`repository-delete` 只适用于允许删除的实体。

Event Log 和 Immutable Definition Snapshot 不允许通过普通 Repository Delete 修改。

### 21.3 Event Store API

```lisp
(defgeneric append-event (store event))

(defgeneric get-event (store event-id))

(defgeneric query-events
    (store &key aggregate-type aggregate-id run-id task-id
                event-type after-sequence limit))

(defgeneric get-event-position (store aggregate-type aggregate-id))

(defgeneric replay-events (store aggregate-id &key from-sequence))

(defgeneric verify-event-chain (store aggregate-id))
```

### 21.4 Checkpoint API

```lisp
(defgeneric create-checkpoint
    (store run &key reason))

(defgeneric load-checkpoint
    (store checkpoint-id))

(defgeneric latest-checkpoint
    (store run-id))

(defgeneric validate-checkpoint
    (store checkpoint))

(defgeneric restore-checkpoint
    (store run checkpoint))

(defgeneric invalidate-checkpoint
    (store checkpoint-id reason))
```

### 21.5 Definition Snapshot API

```lisp
(defgeneric create-definition-snapshot
    (store definition))

(defgeneric load-definition-snapshot
    (store snapshot-id))

(defgeneric find-definition-snapshot
    (store definition-id version))

(defgeneric verify-definition-snapshot
    (store snapshot))

(defgeneric resolve-definition-dependencies
    (store snapshot))
```

### 21.6 Recovery API

```lisp
(defgeneric scan-incomplete-runs (manager))

(defgeneric scan-incomplete-tasks (manager))

(defgeneric recover-agent-run (manager run-id))

(defgeneric recover-task (manager task-id))

(defgeneric recover-workflow (manager workflow-run-id))

(defgeneric reconcile-external-execution (manager execution-id))

(defgeneric run-recovery-cycle (manager))

(defgeneric recovery-status (manager))
```

---

## 22. Integration with Previous RFCs

| RFC | Integration |
|---|---|
| RFC-0001 | Runtime Lifecycle、Event Bus、Runtime Context |
| RFC-0002 | Message IR、Model Request/Response、Stream Event Protocol |
| RFC-0003 | Agent Run、Turn、Step、Context Snapshot、Checkpoint、Handoff |
| RFC-0004 | Plugin Lifecycle、Plugin Version、Migration |
| RFC-0005 | Multi-Agent Task、Workflow、Coordination、Handoff |
| RFC-0006 | Execution Session、Security Audit、Capability、Reconciliation |
| RFC-0007 | Memory Record、Episode、Knowledge Graph、Consolidation |
| RFC-0008 | Definition、Definition Snapshot、DSL、Live Programming |

### 22.1 RFC-0003

Agent Runtime 不再把内存中的 Agent Run 状态视为唯一状态。

Run、Turn、Step 和 Checkpoint 必须通过 Persistence Service 管理。

恢复时通过 Snapshot + Event Replay 重建状态。

### 22.2 RFC-0004

Plugin 必须声明：

- Persistence Schema Dependency。
- Migration Requirements。
- Event Schema Version。
- Recovery Compatibility。
- Shutdown Behavior。

Plugin 卸载不得删除仍被 Agent Run 或 Definition Snapshot 引用的历史数据。

### 22.3 RFC-0005

多个 Agent 共享 Task Store 和 Event Infrastructure。

Task Ownership、Lease、Handoff 和 Recovery 必须持久化。

### 22.4 RFC-0006

Execution Result 和 Session 状态必须能够与 Agent Step 对应。

Unknown Outcome 必须进入 Reconciliation，不得通过普通 Agent Retry 绕过。

### 22.5 RFC-0007

Memory Persistence 使用相同数据库基础设施，但 Memory Lifecycle、Scope、Retention 和 Retrieval 仍由 RFC-0007 管理。

### 22.6 RFC-0008

Definition Snapshot 作为 Agent Run 的不可变依赖。

Live Programming 激活新版本时，不改变已有 Run 的 Definition Snapshot。

---

## 23. ASDF System Layout

建议：

```text
ailisp-harness-persistence/
    package.lisp
    persistence.lisp

    database/
        connection.lisp
        transaction.lisp
        migrations.lisp
        schema-version.lisp

    repositories/
        base.lisp
        runtime.lisp
        agents.lisp
        tasks.lisp
        workflows.lisp
        executions.lisp

    events/
        event.lisp
        event-store.lisp
        event-schema.lisp
        upcasting.lisp
        replay.lisp

    messaging/
        outbox.lisp
        inbox.lisp
        dispatcher.lisp

    checkpoints/
        checkpoint.lisp
        serializer.lisp
        checkpoint-store.lisp
        validation.lisp

    definitions/
        snapshot.lisp
        snapshot-store.lisp
        dependency-resolution.lisp

    recovery/
        recovery-manager.lisp
        recovery-policy.lisp
        recovery-scan.lisp
        recovery-execution.lisp
        reconciliation.lisp

    artifacts/
        artifact-store.lisp
        filesystem-adapter.lisp

    observability/
        metrics.lisp
        tracing.lisp

    tests/
        persistence-tests.lisp
        transaction-tests.lisp
        event-tests.lisp
        checkpoint-tests.lisp
        recovery-tests.lisp
        crash-tests.lisp
```

建议拆分 ASDF Systems：

```text
ailisp-harness-persistence
ailisp-harness-persistence-postgres
ailisp-harness-event-store
ailisp-harness-event-bus-bridge
ailisp-harness-checkpoint
ailisp-harness-definition-store
ailisp-harness-recovery
ailisp-harness-artifacts
ailisp-harness-persistence-tests
```

核心 Persistence Protocol 不应依赖 PostgreSQL 实现细节。

PostgreSQL Adapter 是初始默认实现。

---

## 24. Testing Strategy

### 24.1 Unit Tests

必须覆盖：

- Event Serialization。
- Event Schema Validation。
- Event Upcasting。
- Aggregate Version。
- State Transition Validation。
- Checkpoint Serialization。
- Checkpoint Hash Verification。
- Definition Snapshot Verification。
- Idempotency Key。
- Recovery Decision。
- Event Replay。

### 24.2 Transaction Tests

必须测试：

1. State 更新成功但 Event 写入失败。
2. Event 写入成功但 Outbox 写入失败。
3. Transaction Commit 失败。
4. 并发 Aggregate 更新。
5. 重复 Event Append。
6. Outbox 重复投递。
7. Inbox 重复消费。
8. Transaction 中途数据库连接断开。

要求状态、事件和 Outbox 不出现部分提交。

### 24.3 Crash Recovery Tests

必须模拟：

**Scenario A：Run 中途崩溃**

```text
Run Started
Turn Completed
Checkpoint Created
Lisp Image Crashed
Runtime Restarted
Recovery Manager
Checkpoint Restored
Run Resumed
```

预期：Run 能从最近有效 Checkpoint 恢复。

**Scenario B：外部 Tool 已执行，结果未持久化**

```text
Tool Request
External Side Effect Completed
Lisp Image Crashed
Runtime Restarted
Reconciliation
```

预期：不得自动重复执行未知副作用。

**Scenario C：Outbox 发布前崩溃**

```text
State Updated
Event Appended
Outbox Inserted
Transaction Committed
Lisp Image Crashed
```

预期：重启后 Dispatcher 能继续投递。

**Scenario D：Event 重复投递**

预期：Inbox 确保消费者数据库状态不重复更新。

**Scenario E：Definition 已升级**

```text
Run A Uses Definition V1
Definition V2 Activated
Runtime Restarted
Run A Recovered
Run B Created
```

预期：Run A 使用 V1；Run B 使用 V2。

**Scenario F：Runtime Lease 失效**

预期：失去 Lease 的旧 Runtime 不能继续提交权威状态变更。

**Scenario G：Checkpoint 损坏**

预期：Hash 验证失败后选择前一个有效 Checkpoint，或者进入 Manual Intervention。

### 24.4 Property-Based Tests

建议验证：

- Aggregate Version 单调递增。
- Event Sequence 单调递增。
- Event Log 不发生覆盖。
- Replay 结果与对应状态投影一致。
- 重复处理同一 Event 不改变最终结果。
- Definition Snapshot 内容 Hash 稳定。
- Checkpoint Restore 不引入非法状态。
- 不确定外部副作用永不被静默判定为失败。

---

## 25. Implementation Roadmap

### Phase 1: PostgreSQL Persistence Foundation

实现：

- Database Connection Pool。
- Transaction Manager。
- Schema Migration。
- Base Repository。
- Agent Run Repository。
- Task Repository。
- Optimistic Concurrency。

验收：

- Agent Run 和 Task 可以持久化。
- Runtime 重启后可以查询历史状态。
- 并发更新不会静默覆盖。

### Phase 2: Event Log and Outbox

实现：

- Event Model。
- Event Store。
- Event Schema Versioning。
- Transactional Outbox。
- Inbox。
- Event Bus Bridge。

验收：

- State Mutation 与 Event Log 原子提交。
- Outbox 能够在崩溃后继续投递。
- 重复事件不会重复提交消费者数据库状态。

### Phase 3: Checkpoint

实现：

- Checkpoint Serializer。
- Checkpoint Store。
- Artifact Reference。
- Hash Verification。
- Snapshot Restore。

验收：

- Agent Run 可以保存和恢复 Checkpoint。
- 不依赖 Lisp Object Memory Layout。
- 损坏 Checkpoint 能够被检测。

### Phase 4: Definition Snapshot

实现：

- Definition Snapshot Store。
- Content Hash。
- Dependency Resolution。
- Compatibility Validation。

验收：

- Agent Run 固定绑定 Definition Version。
- Definition 更新不会改变运行中的 Run。
- Snapshot 能够从持久化数据重建。

### Phase 5: Recovery Manager

实现：

- Runtime Epoch。
- Runtime Lease。
- Incomplete Run Scan。
- Task Recovery。
- Checkpoint Recovery。
- Event Replay。
- External Execution Reconciliation。

验收：

- Lisp Image 重启后能恢复可恢复 Run。
- 不确定的外部执行进入 Reconciliation。
- 不兼容 Snapshot 不会被静默加载。

### Phase 6: Hardening

实现：

- Crash Injection Tests。
- Recovery Dashboard。
- Audit Integrity。
- Retention Policy。
- Backup and Restore。
- Database Failover Tests。

验收：

- 能够通过完整的故障注入测试。
- PostgreSQL 备份恢复后，Event、Checkpoint、Run 状态保持一致。
- Recovery Manager 能够识别无法恢复的工作并提供明确原因。

---

## 26. Operational Requirements

### 26.1 Backup

初始部署必须具有：

- PostgreSQL 定期备份。
- WAL Archiving。
- Point-in-Time Recovery。
- Artifact Store 备份。
- Definition Snapshot 备份。

数据库与 Artifact Store 的备份必须协调，避免数据库存在引用但 Artifact 已丢失。

### 26.2 Retention

Event Log 默认长期保留关键状态和安全审计事件。

普通 Debug Event 可以设置 Retention。

Checkpoint 可以按策略保留最近 N 个有效版本。

Definition Snapshot 只要仍被 Run、Workflow、Audit 或其他持久化对象引用，就不得删除。

### 26.3 Garbage Collection

Artifact Garbage Collector 必须：

1. 扫描所有有效 Artifact References。
2. 标记孤立 Artifact。
3. 等待 Grace Period。
4. 再次验证没有新引用。
5. 删除无引用 Artifact。
6. 记录清理事件。

不得仅根据文件年龄删除 Artifact。

### 26.4 Initial Deployment

初始版本推荐：

- 单个 SBCL Lisp Image。
- PostgreSQL。
- 本地 Artifact Store。
- 一个 Recovery Manager。
- 一个 Outbox Dispatcher。
- 一个 Task Scheduler。
- 可选多个受控 Worker Process。

不需要 Kafka、独立 Event Store 或分布式微服务。

---

## 27. Acceptance Criteria

RFC-0009 完成实施必须满足：

1. Agent Run、Task、Turn 和 Step 具有持久化身份。
2. Run 状态和事件记录可以在同一事务中提交。
3. Event Log 是 Append-only。
4. Outbox 可以可靠恢复投递。
5. Inbox 可以阻止重复数据库状态更新。
6. Aggregate Version 能够检测并发冲突。
7. Checkpoint 是版本化、可验证、可恢复的数据结构。
8. Definition Snapshot 不可变且可通过 Hash 验证。
9. Agent Run 可以跨 Lisp Image 重启恢复。
10. Event Replay 不会重新执行历史外部副作用。
11. 外部未知执行结果会进入 `INDETERMINATE` 或 Reconciliation。
12. Runtime Lease 能够阻止失去所有权的旧 Runtime 继续提交权威状态。
13. Recovery Manager 可以扫描并恢复未完成 Run 和 Task。
14. Schema Migration 和 Event Schema Versioning 相互独立。
15. Artifact、Event、Checkpoint 和 Snapshot 之间的引用关系可以审计。
16. Crash Injection Tests 能覆盖主要事务和恢复故障窗口。

---

## 28. Final Design Decisions

本 RFC 确立以下架构决定：

1. PostgreSQL 是初始唯一权威持久化数据库。
2. 采用 Relational State + Append-only Event Log 的混合模式。
3. 不要求所有业务对象完整 Event Sourcing。
4. 状态变更、Event Log 和 Outbox 必须在同一事务中提交。
5. Event Bus 不作为权威持久化来源。
6. Outbox 采用 At-least-once Delivery。
7. Inbox 采用持久化去重。
8. 不承诺外部副作用 Exactly-once。
9. Agent Run 使用 Checkpoint + Event Replay 恢复。
10. Replay 只恢复确定性状态，不重新执行外部副作用。
11. Definition Snapshot 不可变，Agent Run 固定引用 Snapshot。
12. Recovery Manager 负责跨 Lisp Image 恢复。
13. Runtime Lease 和 Epoch 用于运行所有权管理。
14. 未知外部执行结果必须进入 Reconciliation。
15. CLOS 对象可以重建，但不能将 Lisp Image 内存状态作为持久化事实。
16. Artifact Store 与 PostgreSQL 通过稳定 Reference 和 Hash 关联。
17. 初始架构保持模块化单体，不引入不必要的分布式基础设施。

最终架构：

```text
                 Common Lisp / SBCL
                         |
                 AILisp Harness Runtime
                         |
          +--------------+--------------+
          |              |              |
      Agent Runtime  Workflow Runtime  Scheduler
          |              |              |
          +--------------+--------------+
                         |
                  Persistence API
                         |
          +--------------+--------------+
          |              |              |
       State Store    Event Store   Checkpoint Store
          |              |              |
          +--------------+--------------+
                         |
                     PostgreSQL
                         |
          +--------------+--------------+
          |              |              |
       Outbox          Recovery     Definition
       / Inbox         Manager      Snapshots
          |              |              |
       Event Bus     Reconciliation  Immutable Data
                         |
                    Artifact Store
```

**核心原则：Lisp Image 可以随时重启，但 Agent Run 的身份、状态、事件历史、Definition Version 和恢复依据必须持续存在。**

---

## 29. Future RFCs

建议后续设计：

- **RFC-0010: Lisp Image Lifecycle, Live Programming and Development Environment**：定义长期运行的 Lisp Image、REPL、Live Programming、受控代码加载、热更新、Runtime Introspection 和开发环境。
- **RFC-0011: Observability, Tracing, Evaluation and Agent Quality**：定义 Metrics、Tracing、Logging、Agent Evaluation、Replay-based Testing、Benchmark 和质量评估体系。
- **RFC-0012: Runtime Deployment, Operations and High Availability**：定义多进程部署、Worker Pool、数据库高可用、备份恢复和运行维护策略。