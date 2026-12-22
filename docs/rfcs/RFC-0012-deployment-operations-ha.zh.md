# RFC-0012：Deployment, Operations and High Availability

- **Status**: Draft
- **Version**: 0.1.0
- **Created**: 2026-12-22
- **Target Implementation**: Common Lisp / SBCL / CLOS
- **Architecture**: Modular Monolith + Isolated Execution Workers
- **Primary Database**: PostgreSQL
- **Deployment Model**: Single Node → Multi-Node → High Availability
- **Dependencies**: RFC-0001 ～ RFC-0011

---

## 1. Abstract

本 RFC 定义 AILisp Harness 的生产部署、运行维护、升级发布、高可用性、故障恢复和容量管理架构。

RFC-0001 至 RFC-0011 已经建立了 AILisp Harness 的核心能力：

- Runtime Architecture。
- Model Gateway。
- Agent Runtime。
- Plugin Lifecycle。
- Multi-Agent Orchestration。
- Execution Backend and Security Isolation。
- Memory Architecture。
- Agent DSL。
- Persistence and Event Sourcing。
- Lisp Image Lifecycle and Live Programming。
- Observability and Agent Quality。

RFC-0012 将这些能力整合为完整的生产部署体系。

目标是让 AILisp Harness 从一个可以在 SBCL REPL 中运行的 Agent Runtime，演进为能够长期运行、可靠恢复、平滑升级、水平扩展和持续运维的生产系统。

系统必须支持：

1. Lisp Image 的构建、启动、停止、升级和回滚。
2. Runtime 的生命周期管理和多实例部署。
3. Execution Worker 的独立部署、注册、调度和故障恢复。
4. PostgreSQL 的高可用、备份、恢复和 Schema Migration。
5. Plugin、Definition 和 Configuration 的版本管理。
6. Agent Run、Task 和 Scheduler 的故障恢复。
7. Blue-Green、Rolling 和 Canary Deployment。
8. Runtime Lease、Leader Election 和 Fencing。
9. Health Check、Readiness、Liveness 和 Graceful Shutdown。
10. 资源管理、容量规划和自动扩缩容。
11. Disaster Recovery。
12. 生产环境的安全运维和审计。
13. SLO、SLA、RTO 和 RPO 管理。
14. 自动化部署、监控、告警和运维工具。

本 RFC 的核心设计原则：

> Lisp Image 可以重启，Runtime 可以迁移，Worker 可以替换，业务状态必须可恢复，执行副作用必须可识别，升级必须可回滚。

---

## 2. Goals and Non-Goals

### 2.1 Goals

本 RFC MUST 定义：

- Production Deployment Architecture。
- Image Build and Distribution。
- Runtime Deployment。
- Worker Deployment。
- Database HA。
- Runtime Ownership and Lease。
- Scheduler Recovery。
- Graceful Shutdown。
- Rolling Upgrade。
- Blue-Green Deployment。
- Canary Deployment。
- Database Migration。
- Configuration Management。
- Secret Management Integration。
- Health Check。
- Capacity Management。
- Backup and Restore。
- Disaster Recovery。
- Operational CLI and API。
- Deployment Observability。
- Operational Security。
- Failure Recovery Procedures。

### 2.2 Non-Goals

本 RFC 不负责：

- 重新定义 Agent Runtime。
- 重新定义 Plugin Lifecycle。
- 重新定义 Execution Security。
- 重新定义 Event Sourcing。
- 重新定义 Observability Data Model。
- 强制采用 Kubernetes。
- 强制采用某个云厂商。
- 要求初始版本部署多个微服务。
- 保证外部第三方 API 的高可用性。
- 保证所有非幂等操作都可以自动重试。
- 将数据库主从复制视为完整的灾难恢复方案。

### 2.3 Deployment Philosophy

采用渐进式部署：

```text
Phase 1: Single Node
          |
          v
Phase 2: Separated Workers
          |
          v
Phase 3: Multiple Runtime Nodes
          |
          v
Phase 4: High Availability
          |
          v
Phase 5: Multi-Region / Disaster Recovery
```

初始部署 SHOULD 保持模块化单体。

只有在实际吞吐量、故障隔离或资源隔离需求明确时，才拆分独立服务。

---

## 3. System Deployment Architecture

### 3.1 Logical Architecture

```text
                    Users / API Clients
                            |
                            v
                     API Gateway
                            |
                            v
              +---------------------------+
              |     AILisp Harness Nodes    |
              |                           |
              |  +---------------------+  |
              |  |    SBCL Lisp Image  |  |
              |  |                     |  |
              |  | Runtime Manager     |  |
              |  | Agent Runtime       |  |
              |  | Model Gateway       |  |
              |  | Plugin Manager      |  |
              |  | Scheduler           |  |
              |  | Memory Services     |  |
              |  | Observability       |  |
              |  +---------------------+  |
              +---------------------------+
                            |
             +--------------+--------------+
             |              |              |
             v              v              v
        PostgreSQL      Worker Pool     External APIs
             |              |
             |              +-------------------+
             |              |        |          |
             |              v        v          v
             |          Process   Container   Browser
             |          Worker    Worker      Worker
             |
             v
       Backup / Archive

              Observability Pipeline
                       |
                       v
                OTLP Collector
                       |
              +--------+--------+
              |        |        |
              v        v        v
            Traces   Metrics    Logs
```

### 3.2 Deployment Components

| Component | Responsibility | Deployment |
|---|---|---|
| API Gateway | External API Entry | Optional Independent Process |
| Lisp Image | Main Application Runtime | SBCL Process |
| Runtime Manager | Runtime Lifecycle | Lisp Image |
| Scheduler | Task Dispatch | Runtime Component |
| Agent Runtime | Agent Execution | Runtime Component |
| Model Gateway | Model Provider Access | Runtime Component |
| Plugin Manager | Plugin Lifecycle | Runtime Component |
| Execution Worker | External Execution | Independent Process/Container |
| PostgreSQL | Persistent State | Database Service |
| Artifact Storage | Large Objects and Artifacts | Filesystem/Object Storage |
| Telemetry Collector | Telemetry Routing | Optional Independent Process |
| Backup Service | Database and Artifact Backup | Scheduled Job |

### 3.3 Control Plane and Execution Plane

系统 SHOULD 明确区分两个平面。

**Control Plane：**

- Lisp Image。
- Runtime Manager。
- Agent Runtime。
- Scheduler。
- Security Manager。
- Plugin Manager。
- Model Gateway。
- Memory Coordinator。
- Observability Coordinator。

**Execution Plane：**

- Process Worker。
- Container Worker。
- Browser Worker。
- Remote Worker。
- GPU Worker。
- Other Isolated Backends。

Control Plane 负责决策、授权、调度和生命周期管理。

Execution Plane 负责受控执行。

Execution Plane 不得自行扩大权限或绕过 RFC-0006。

### 3.4 Failure Domains

系统至少区分以下故障域：

1. Lisp Image Process。
2. Runtime Instance。
3. Host Machine。
4. Execution Worker。
5. PostgreSQL Instance。
6. Artifact Storage。
7. Network。
8. External Model Provider。
9. Observability Backend。
10. Deployment Controller。

每种故障域都必须有独立的健康检查和恢复策略。

---

## 4. Deployment Topologies

### 4.1 Topology A：Single Node

初始推荐架构：

```text
+-------------------------------------+
|              Host Node              |
|                                     |
|  +-------------------------------+  |
|  |          SBCL Image           |  |
|  |                               |  |
|  |  API / Runtime / Agent        |  |
|  |  Scheduler / Plugins          |  |
|  |  Model / Memory / Telemetry   |  |
|  +-------------------------------+  |
|                                     |
|  +-------------------------------+  |
|  |      Execution Workers        |  |
|  |  Process / Container          |  |
|  +-------------------------------+  |
|                                     |
|  +-------------------------------+  |
|  |        PostgreSQL             |  |
|  +-------------------------------+  |
+-------------------------------------+
```

特点：

- 部署简单。
- 运维成本低。
- 适合开发、测试和初始生产。
- 故障域集中。
- 无法提供完整的主机级高可用。

建议将 PostgreSQL 数据目录、Artifact Storage 和 Worker Workspace 分别管理，避免共享临时目录和数据目录。

### 4.2 Topology B：Separated Workers

```text
               AILisp Harness Node
                       |
                       v
                  PostgreSQL
                       |
                       v
                Worker Registry
                       |
          +------------+------------+
          |            |            |
          v            v            v
      Worker A      Worker B     Worker C
      Process       Container    Browser
```

适合：

- 执行任务资源需求较高。
- Browser、Container 和 GPU 任务需要独立资源。
- 需要限制执行环境对 Lisp Image 的影响。
- 需要独立扩展 Worker 数量。

### 4.3 Topology C：Multi-Node Runtime

```text
                  Load Balancer
                        |
             +----------+----------+
             |                     |
             v                     v
         Runtime A             Runtime B
             |                     |
             +----------+----------+
                        |
                        v
                    PostgreSQL
                        |
             +----------+----------+
             |          |          |
             v          v          v
          Worker A   Worker B   Worker C
```

多个 Runtime Node 可以共享数据库和 Worker Pool。

必须解决：

- Runtime Ownership。
- Lease Management。
- Task Claiming。
- Scheduler Coordination。
- Duplicate Dispatch。
- Recovery。
- Fencing。
- Shared Resource Access。

### 4.4 Topology D：High Availability

```text
                  Load Balancer
                        |
              +---------+---------+
              |                   |
              v                   v
          Runtime A            Runtime B
          ACTIVE               STANDBY
              |                   |
              +---------+---------+
                        |
                 PostgreSQL HA
                        |
              +---------+---------+
              |                   |
              v                   v
           Primary             Standby
                        |
                 Worker Pool
                        |
             +----------+----------+
             |          |          |
             v          v          v
          Worker A   Worker B   Worker C
```

注意：

- PostgreSQL HA 和 Runtime HA 是两个独立问题。
- Worker HA 不能依赖单个 Runtime 进程。
- Runtime Lease 必须防止旧节点恢复后继续执行过期任务。
- 所有共享资源写操作必须支持 Owner 验证和 Fencing。

---

## 5. Lisp Image Build and Distribution

### 5.1 Build Principles

Lisp Image MUST 采用可重复构建流程。

构建产物应包含：

- SBCL Version。
- Source Revision。
- ASDF System Versions。
- Plugin Manifest。
- Build Features。
- Runtime Compatibility Metadata。
- Configuration Schema Version。
- Database Schema Compatibility Range。
- Build Timestamp。
- Artifact Hash。

### 5.2 Build Pipeline

```text
Source Repository
       |
       v
Dependency Resolution
       |
       v
Compile ASDF Systems
       |
       v
Run Unit Tests
       |
       v
Run Integration Tests
       |
       v
Run Security Checks
       |
       v
Build Lisp Image
       |
       v
Generate Manifest
       |
       v
Sign Artifact
       |
       v
Publish Artifact
```

### 5.3 Build Manifest

建议使用机器可读的 Manifest：

```yaml
image:
  name: ailisp-harness
  version: 0.1.0
  build_id: build-20261222-001
  source_revision: git-commit-hash
  sbcl_version: "2.x"

platform:
  os: linux
  architecture: x86_64

systems:
  - ailisp-harness-core
  - ailisp-harness-runtime
  - ailisp-harness-agents
  - ailisp-harness-observability

database:
  schema_min: 1
  schema_max: 5

plugins:
  manifest_version: 1
```

以上仅为示例结构，具体版本和字段以实际构建环境为准。

### 5.4 Image Artifact

部署产物 MAY 包括：

- SBCL Executable。
- Compiled FASL。
- Application Source。
- Plugin Metadata。
- Configuration Templates。
- Startup Script。
- Migration Metadata。

SBCL Core Image 可以作为部署优化手段，但不能将其视为完整的业务状态备份。

### 5.5 Image Compatibility

每个 Image MUST 声明：

- Minimum Database Schema。
- Maximum Supported Database Schema。
- Supported Plugin API Version。
- Supported Definition Schema Version。
- Supported Runtime State Version。
- SBCL Compatibility Version。

Image 启动时必须验证兼容性。

不兼容时 MUST 拒绝进入 READY 状态，并给出明确错误。

### 5.6 Artifact Integrity

生产环境 MUST：

- 验证 Image Hash。
- 验证 Artifact Signature。
- 固定依赖版本。
- 记录 Source Revision。
- 限制未授权 Artifact 来源。

不得从不可信的远程地址直接下载并执行 FASL。

---

## 6. Lisp Image and Runtime Lifecycle

### 6.1 Image Lifecycle

沿用 RFC-0010：

```text
CREATED
   |
   v
BOOTSTRAPPING
   |
   v
INITIALIZING
   |
   v
READY
   |
   v
RUNNING
   |
   v
MAINTENANCE
   |
   v
SHUTTING_DOWN
   |
   v
STOPPED
```

错误状态：

- `BOOTSTRAP_FAILED`
- `INITIALIZATION_FAILED`
- `UPDATE_FAILED`
- `SHUTDOWN_FAILED`

RFC-0012 不重新定义该状态机，而是定义其生产部署和运维行为。

### 6.2 Runtime Lifecycle

一个 Image 可以管理多个 Runtime。

Runtime MUST 具有独立：

- Runtime ID。
- Runtime Epoch。
- Configuration Version。
- Definition Registry。
- Resource Ownership。
- Lifecycle State。
- Health Status。

### 6.3 Process Lifecycle

建议启动流程：

```text
Operating System
      |
      v
SBCL Process
      |
      v
Load Application Image
      |
      v
Validate Build Manifest
      |
      v
Load Configuration
      |
      v
Connect Database
      |
      v
Validate Schema
      |
      v
Initialize Core Services
      |
      v
Load Plugins
      |
      v
Run Recovery Manager
      |
      v
Acquire Runtime Lease
      |
      v
Start Scheduler and Consumers
      |
      v
READY
```

启动顺序 MUST 避免在 Recovery 和 Lease 验证完成前接受新的生产任务。

### 6.4 Process Supervision

SBCL Process SHOULD 由外部 Supervisor 管理。

可选：

- systemd。
- Docker Restart Policy。
- Kubernetes Pod Controller。
- Nomad。
- Other Process Supervisors。

Supervisor 负责：

- Process Startup。
- Process Restart。
- Exit Code Collection。
- Signal Delivery。
- Resource Limit。
- Process-Level Health Monitoring。

Lisp Image 负责内部 Runtime 和 Plugin 生命周期。

外部 Supervisor 不应直接管理内部 Agent Run。

---

## 7. Runtime Lease, Ownership and Fencing

### 7.1 Problem

多节点部署中，可能出现：

1. Runtime A 获得任务。
2. Runtime A 与数据库短暂断开。
3. Lease 过期。
4. Runtime B 接管任务。
5. Runtime A 恢复连接并继续执行。

如果没有 Fencing，A 和 B 可能同时操作相同资源。

### 7.2 Runtime Lease

Runtime Lease 用于声明某个 Runtime 当前拥有某个可独占资源。

```lisp
(defclass runtime-lease ()
  ((lease-id
    :initarg :lease-id
    :reader lease-id)

   (resource-id
    :initarg :resource-id
    :reader lease-resource-id)

   (owner-runtime-id
    :initarg :owner-runtime-id
    :reader lease-owner-id)

   (epoch
    :initarg :epoch
    :reader lease-epoch)

   (expires-at
    :initarg :expires-at
    :reader lease-expires-at)

   (renewed-at
    :initarg :renewed-at
    :reader lease-renewed-at)

   (status
    :initarg :status
    :accessor lease-status)))
```

### 7.3 Lease Operations

```lisp
(defgeneric acquire-lease (manager resource-id owner-id))

(defgeneric renew-lease (manager lease))

(defgeneric release-lease (manager lease))

(defgeneric validate-lease (manager lease))

(defgeneric get-current-owner (manager resource-id))
```

### 7.4 Lease Rules

- 一个独占资源同一时间只能有一个有效 Owner。
- Lease 必须有过期时间。
- Lease Renew 必须进行 Owner 验证。
- Lease 过期后不能继续使用。
- Lease Acquisition 必须产生单调递增的 Epoch。
- 数据库时间或其他可信协调时钟 SHOULD 用于过期判断。
- 不得仅依赖 Runtime 本地时钟决定所有权。

### 7.5 Fencing Token

Fencing Token 是 Lease Epoch。

所有受保护的写操作 MUST 验证 Token。

例如：

```text
Runtime A: Epoch 10
Runtime A Lease Expires

Runtime B: Epoch 11
Runtime B Acquires Lease

Runtime A Recovers
Runtime A Writes with Epoch 10

Storage Rejects Epoch 10
```

只检查 Lease 是否存在是不够的。

资源端必须拒绝过期 Epoch。

### 7.6 PostgreSQL Lease Table

建议：

```sql
CREATE TABLE runtime_leases (
    resource_id TEXT PRIMARY KEY,
    owner_runtime_id TEXT NOT NULL,
    epoch BIGINT NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    renewed_at TIMESTAMPTZ NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL
);
```

Lease 更新 MUST 通过原子数据库操作完成。

建议在同一事务中验证当前 Epoch 并更新 Lease。

### 7.7 Lease Scope

Lease 可以用于：

- Runtime Ownership。
- Scheduler Partition。
- Exclusive Task Claim。
- Singleton Service。
- Migration Lock。
- Plugin Lifecycle Coordination。

不应为每个普通 Agent Step 都创建独立 Lease。

---

## 8. Scheduler and Task Distribution

### 8.1 Scheduler Architecture

Scheduler 负责：

- Task Scheduling。
- Task Claiming。
- Task Dispatch。
- Retry Scheduling。
- Lease Renewal。
- Timeout Detection。
- Recovery Coordination。

Scheduler 必须与单个 SBCL Process 的内存状态解耦。

### 8.2 Task Claiming

任务领取必须使用数据库事务或等价的原子协调机制。

推荐使用 PostgreSQL：

```sql
SELECT id
FROM tasks
WHERE status = 'READY'
  AND scheduled_at <= NOW()
ORDER BY priority DESC, scheduled_at ASC
FOR UPDATE SKIP LOCKED
LIMIT 1;
```

领取任务后，必须在同一事务中写入 Owner、Lease 和状态变更。

实际字段和状态名称应与 RFC-0003、RFC-0009 的持久化定义保持一致。

### 8.3 Task Execution Semantics

系统 SHOULD 采用：

- At-Least-Once Dispatch。
- Idempotent Handler。
- Durable Task State。
- Explicit Task Ownership。
- Lease-Based Recovery。

不承诺端到端 Exactly-Once Execution。

任务可能因 Worker、Runtime 或网络故障被重复派发。

因此：

- Task ID 必须稳定。
- Tool Invocation 必须具备 Idempotency Key。
- 外部副作用必须支持查询和 Reconciliation。
- 未知副作用必须标记为 `INDETERMINATE`。

### 8.4 Scheduler Recovery

Runtime 启动时：

1. 读取未完成 Task。
2. 检查 Task Owner。
3. 检查 Lease。
4. 检查 Heartbeat。
5. 检查关联 Execution Session。
6. 检查最近 Checkpoint。
7. 判断是否可以恢复。
8. 判断是否需要 Reconciliation。
9. 重新派发可恢复任务。
10. 将无法安全恢复的任务交给人工处理。

不得将所有过期任务直接设置为 READY。

---

## 9. Worker Deployment and Management

### 9.1 Worker Types

Worker MUST 支持独立部署。

初始类型：

- Process Worker。
- Container Worker。
- Browser Worker。
- Remote Execution Worker。
- GPU Worker。

Worker 具体执行能力遵循 RFC-0006。

### 9.2 Worker Registry

```lisp
(defclass worker-registration ()
  ((worker-id
    :initarg :worker-id
    :reader worker-id)

   (worker-type
    :initarg :worker-type
    :reader worker-type)

   (host-id
    :initarg :host-id
    :reader worker-host-id)

   (capabilities
    :initarg :capabilities
    :reader worker-capabilities)

   (resource-capacity
    :initarg :resource-capacity
    :reader worker-resource-capacity)

   (resource-usage
    :initarg :resource-usage
    :reader worker-resource-usage)

   (status
    :initarg :status
    :accessor worker-status)

   (heartbeat-at
    :initarg :heartbeat-at
    :accessor worker-heartbeat-at)

   (version
    :initarg :version
    :reader worker-version)))
```

Worker Status：

- `:registered`
- `:healthy`
- `:degraded`
- `:draining`
- `:unavailable`
- `:quarantined`
- `:terminated`

### 9.3 Worker Registration

Worker MUST 向 Worker Registry 注册：

- Worker ID。
- Worker Version。
- Host Identity。
- Backend Type。
- Capabilities。
- Supported Execution Profiles。
- Resource Capacity。
- Network Policy。
- Security Configuration。
- Protocol Version。

Worker 只有通过身份验证和能力验证后才能接收任务。

### 9.4 Worker Heartbeat

Worker MUST 定期发送 Heartbeat。

Heartbeat 应包含：

- Worker ID。
- Worker Epoch。
- Current Status。
- Active Session Count。
- Resource Usage。
- Health Status。
- Timestamp。

Heartbeat 丢失时：

```text
HEALTHY
   |
   v
HEARTBEAT_MISSED
   |
   v
DEGRADED
   |
   v
UNAVAILABLE
   |
   v
RECONCILIATION
```

状态转换必须结合配置的检测窗口，不能因单次网络抖动立即判定 Worker 已永久失效。

### 9.5 Worker Draining

Worker 更新或关闭前 MUST 进入 Draining。

```text
HEALTHY
   |
   v
DRAINING
   |
   +----> Stop Accepting New Tasks
   |
   +----> Finish Safe Active Tasks
   |
   +----> Checkpoint Recoverable Tasks
   |
   +----> Reconcile Unknown Tasks
   |
   v
STOPPED
```

Draining 超时后：

- 可安全取消的任务可以取消。
- 可恢复任务应保存 Checkpoint。
- 不确定副作用的任务应进入 Reconciliation。
- 不得直接丢弃活动任务的执行记录。

### 9.6 Worker Compatibility

Worker 必须声明：

- Execution Protocol Version。
- Capability Schema Version。
- Security Profile Compatibility。
- Artifact Protocol Version。
- Supported Runtime Version。

Runtime 不得向不兼容 Worker 派发任务。

---

## 10. Health Checks and Readiness

### 10.1 Health Check Types

系统必须区分：

| Check | Purpose |
|---|---|
| Liveness | Process 是否仍然存活 |
| Readiness | 是否可以接受新任务 |
| Startup | 是否完成初始化 |
| Dependency Health | 依赖服务是否健康 |
| Runtime Health | Runtime 是否可执行任务 |
| Worker Health | Worker 是否可以接受任务 |

### 10.2 Liveness

Liveness 只检查进程自身是否处于可运行状态。

不应因为短暂的 Model Provider 或数据库连接故障就重启整个 Lisp Image。

### 10.3 Readiness

Readiness 应验证：

- Image 已完成 Bootstrap。
- Runtime 已进入 RUNNING。
- Database Schema 兼容。
- Persistence Service 可用。
- Security Manager 可用。
- Plugin 必要依赖已就绪。
- Scheduler 已完成必要的恢复。
- Runtime Lease 有效。

### 10.4 Dependency Health

依赖健康状态：

- `:healthy`
- `:degraded`
- `:unavailable`
- `:unknown`

系统应支持不同级别的 Readiness。

例如：

- Model Provider 故障：可以继续接收不依赖该 Provider 的任务。
- Worker 故障：可以接收不需要该 Worker 的任务。
- Database 故障：通常必须停止新的持久化业务任务。
- Security Manager 故障：不得允许需要授权的执行操作继续进行。

### 10.5 Health API

建议：

```text
GET /health/live
GET /health/ready
GET /health/startup
GET /health/dependencies
GET /health/runtime
GET /health/workers
```

Health Endpoint 不得泄露 Secret、内部凭据或不必要的基础设施细节。

---

## 11. Graceful Shutdown

### 11.1 Shutdown Objectives

Shutdown 必须防止：

- 新任务继续进入。
- 活动任务丢失。
- Tool Invocation 状态不明。
- Worker 资源泄露。
- Database Transaction 未完成。
- Plugin 未清理。
- Event Consumer 丢失未确认消息。

### 11.2 Shutdown Sequence

```text
Receive Shutdown Signal
         |
         v
Mark Runtime Not Ready
         |
         v
Stop Accepting New Requests
         |
         v
Stop Scheduler Dispatch
         |
         v
Drain Active Agent Runs
         |
         v
Persist Checkpoints
         |
         v
Stop Event Consumers
         |
         v
Stop Plugins
         |
         v
Flush Critical Records
         |
         v
Release Runtime Leases
         |
         v
Cleanup Resources
         |
         v
Shutdown Lisp Image
```

### 11.3 Shutdown Deadline

Shutdown MUST 支持：

- Grace Period。
- Maximum Drain Time。
- Forced Termination Deadline。

超过 Deadline 时：

1. 停止接收新任务。
2. 保存可恢复状态。
3. 取消安全可取消的任务。
4. 对不确定操作记录状态。
5. 释放可以安全释放的资源。
6. 退出 Process。

不得为了快速关闭而伪造任务完成状态。

### 11.4 Shutdown Idempotency

Shutdown 操作必须幂等。

重复收到 SIGTERM 或管理 API 请求，不得造成重复资源清理或状态损坏。

---

## 12. Deployment and Release Management

### 12.1 Release Artifact

一个 Release 应包含：

```text
Release
├── Lisp Image
├── Build Manifest
├── Plugin Manifest
├── Definition Versions
├── Database Migration
├── Configuration Schema
├── Worker Images
├── Compatibility Matrix
├── Test Reports
└── Release Notes
```

所有组件版本必须具有可追踪关系。

### 12.2 Deployment Strategies

系统 SHOULD 支持：

1. Recreate Deployment。
2. Rolling Deployment。
3. Blue-Green Deployment。
4. Canary Deployment。

初始生产环境建议先实现 Blue-Green。

### 12.3 Blue-Green Deployment

```text
              Load Balancer
                    |
              Active Blue
                    |
                    v
                PostgreSQL

Deploy Green
     |
     v
Start Green
     |
     v
Validate Green
     |
     v
Run Smoke Tests
     |
     v
Run Evaluation Tests
     |
     v
Switch Traffic
     |
     v
Drain Blue
     |
     v
Stop Blue
```

Blue 和 Green 可以同时运行，但不得同时拥有相同的独占 Runtime Lease。

### 12.4 Deployment Lifecycle

```text
CREATED
   |
   v
VALIDATING
   |
   v
PREPARING
   |
   v
DEPLOYING
   |
   v
STARTING
   |
   v
VERIFYING
   |
   v
ACTIVATING
   |
   v
DRAINING_OLD
   |
   v
COMPLETED
```

错误状态：

- `REJECTED`
- `FAILED`
- `ROLLING_BACK`
- `ROLLED_BACK`
- `MANUAL_INTERVENTION_REQUIRED`

### 12.5 Canary Deployment

Canary Deployment 先让一部分流量进入新版本。

例如：

```text
Version A: 90%
Version B: 10%
```

观察：

- Error Rate。
- Latency。
- Model Failure Rate。
- Tool Failure Rate。
- Cost per Run。
- Agent Quality Metrics。
- Security Events。

满足预设条件后逐步扩大流量。

如果出现关键安全违规或严重质量回归，必须停止扩大流量。

### 12.6 Rollback

Rollback 必须考虑：

- Image Version。
- Plugin Version。
- Definition Version。
- Runtime Configuration。
- Database Schema。
- Worker Version。
- External API Compatibility。

不能简单将 Image 换回旧版本就认为 Rollback 完成。

### 12.7 Rollback Rules

- Image Rollback SHOULD 保留旧 Artifact。
- Definition Rollback 应遵循 RFC-0008。
- Live Update Rollback 应遵循 RFC-0010。
- 数据库 Schema 必须支持兼容窗口。
- 已经产生的外部副作用不能通过代码回滚撤销。
- 运行中的 Agent Run 必须继续绑定原始 Definition Snapshot，或按明确的迁移策略处理。

---

## 13. Database Operations and High Availability

### 13.1 PostgreSQL Role

PostgreSQL 是 AILisp Harness 的核心持久化基础设施。

保存：

- Runtime State。
- Agent Run。
- Task。
- Turn。
- Step。
- Event Log。
- Checkpoint。
- Definition。
- Memory Metadata。
- Plugin State。
- Runtime Lease。
- Worker Registry。
- Evaluation Record。
- Cost Record。
- Audit Record。

### 13.2 Database HA Topology

```text
             Application Nodes
                     |
                     v
              Database Endpoint
                     |
            +--------+--------+
            |                 |
            v                 v
         Primary           Standby
            |
            v
      WAL Replication
```

可选技术：

- PostgreSQL Streaming Replication。
- Managed PostgreSQL HA。
- Patroni。
- pg_auto_failover。
- Cloud Provider Database HA。

### 13.3 Database Connection Management

系统 SHOULD 使用统一 Database Connection Manager。

必须支持：

- Connection Pool。
- Connection Timeout。
- Query Timeout。
- Transaction Timeout。
- Retry Policy。
- Connection Health。
- Pool Exhaustion Detection。

Database Connection 不得无限创建。

### 13.4 Failover

数据库故障切换时：

1. 停止不可确认的写操作。
2. 检测数据库主节点状态。
3. 执行或等待受控 Failover。
4. 重新建立连接。
5. 检查当前 Schema。
6. 检查事务和任务状态。
7. 执行 Reconciliation。
8. 恢复 Scheduler。
9. 重新进入 READY。

所有客户端必须通过稳定的 Database Endpoint 连接，不应永久绑定某个 Primary IP。

### 13.5 Schema Migration

数据库迁移 MUST 采用 Expand-and-Contract。

```text
Release N
   |
   v
Expand Schema
   |
   v
Deploy Compatible Application
   |
   v
Backfill Data
   |
   v
Verify Data
   |
   v
Switch Application
   |
   v
Contract Old Schema
```

Migration 必须：

- 具有唯一 Version。
- 支持依赖关系。
- 可检查执行状态。
- 有备份和恢复策略。
- 有明确的兼容窗口。
- 避免不可逆修改与应用升级同时发生。

### 13.6 Database Backup

至少支持：

- Full Backup。
- WAL Archiving。
- Point-in-Time Recovery。
- Backup Verification。
- Restore Testing。

备份必须加密并存放于独立故障域。

### 13.7 Database Recovery

恢复数据库后必须执行：

1. Schema Compatibility Check。
2. Event Log Integrity Check。
3. Runtime Lease Reconciliation。
4. Task Ownership Reconciliation。
5. Execution Session Reconciliation。
6. Checkpoint Validation。
7. Memory Index Consistency Check。
8. Artifact Reference Validation。
9. Scheduler Recovery。

---

## 14. Agent Runtime Recovery

### 14.1 Recovery Principles

Agent Run 的恢复必须遵循 RFC-0003 和 RFC-0009。

本 RFC 负责将其整合到部署故障处理流程中。

### 14.2 Recovery Scenarios

| Failure | Recovery |
|---|---|
| SBCL Process Crash | Restart Image + Recover Runtime |
| Host Failure | Start Runtime on Another Node |
| Database Disconnect | Pause Persistence-dependent Work |
| Worker Crash | Reconcile Execution Session |
| Model Provider Failure | Retry or Failover Provider |
| Tool Timeout | Check Idempotency and Side Effects |
| Scheduler Crash | Recover Task Claims |
| Network Partition | Lease Expiration + Fencing |
| Artifact Storage Failure | Retry or Mark Dependency Degraded |
| Plugin Initialization Failure | Disable or Roll Back Plugin |

### 14.3 Recovery Manager

```lisp
(defclass recovery-manager ()
  ((id
    :initarg :id
    :reader recovery-manager-id)

   (runtime-manager
    :initarg :runtime-manager
    :reader recovery-runtime-manager)

   (persistence-manager
    :initarg :persistence-manager
    :reader recovery-persistence-manager)

   (scheduler
    :initarg :scheduler
    :reader recovery-scheduler)

   (policies
    :initarg :policies
    :initform nil
    :accessor recovery-policies)

   (status
    :initform :idle
    :accessor recovery-manager-status)))
```

Generic Functions：

```lisp
(defgeneric inspect-recovery-state (manager))

(defgeneric recover-runtime (manager runtime-id))

(defgeneric recover-task (manager task-id))

(defgeneric recover-agent-run (manager run-id))

(defgeneric reconcile-execution-session (manager execution-id))

(defgeneric recover-worker (manager worker-id))

(defgeneric recovery-health (manager))
```

### 14.4 Recovery Decision

Recovery Manager 必须区分：

- `:safe-to-resume`
- `:safe-to-retry`
- `:requires-reconciliation`
- `:requires-manual-intervention`
- `:terminal-failure`

不能仅凭 Task Lease 过期判断执行操作没有发生。

### 14.5 Recovery Ordering

建议顺序：

```text
Database Available
       |
       v
Validate Schema
       |
       v
Recover Runtime Ownership
       |
       v
Load Definitions
       |
       v
Initialize Plugins
       |
       v
Inspect Incomplete Runs
       |
       v
Inspect Worker Sessions
       |
       v
Reconcile External Side Effects
       |
       v
Restore Checkpoints
       |
       v
Start Scheduler
       |
       v
Accept New Tasks
```

---

## 15. Configuration Management

### 15.1 Configuration Principles

Configuration MUST 与 Image Artifact 分离。

配置来源可以包括：

- Environment Variables。
- Configuration Files。
- Database Configuration。
- Secret Manager。
- Runtime Configuration Service。

配置必须有明确的优先级和 Schema。

### 15.2 Configuration Categories

| Category | Example |
|---|---|
| Static | Port、Listen Address |
| Runtime | Scheduler Interval、Concurrency |
| Provider | Model Provider Endpoint |
| Security | Execution Policy、Network Policy |
| Database | Pool Size、Timeout |
| Worker | Capacity、Worker Selection |
| Observability | Sampling、Retention |
| Feature Flags | Enable/Disable Features |

### 15.3 Configuration Version

每个 Runtime MUST 记录当前 Configuration Version。

配置更新应：

1. 解析新配置。
2. 验证 Schema。
3. 检查依赖。
4. 检查安全策略。
5. 生成新版本。
6. 准备更新。
7. 原子切换配置引用。
8. 验证运行状态。
9. 失败时恢复旧配置。

### 15.4 Hot Reload

配置热更新遵循 RFC-0010。

以下配置 SHOULD 支持热更新：

- Logging Level。
- Sampling Policy。
- Worker Scheduling Weight。
- Model Routing。
- Non-Critical Feature Flags。

以下配置需要更严格的更新控制：

- Security Policy。
- Capability Policy。
- Secret Reference。
- Execution Profile。
- Database Connection。
- Network Egress Policy。

不得在配置变更时绕过安全审批。

---

## 16. Secret and Credential Operations

### 16.1 Secret Management

生产环境 MUST 使用 Secret Manager 或等价安全机制。

Secret 不得：

- 写入 Git。
- 写入普通配置文件。
- 保存到 Trace Payload。
- 输出到 Log。
- 放入 Agent Context。
- 放入不必要的 Process Arguments。

### 16.2 Secret Rotation

Secret Rotation 流程：

```text
Create New Credential
       |
       v
Register New Secret Version
       |
       v
Validate New Credential
       |
       v
Update Runtime Reference
       |
       v
Verify Provider Access
       |
       v
Revoke Old Credential
```

必须避免在切换过程中造成不必要的服务中断。

### 16.3 Credential Scope

每个 Runtime、Worker 和 Plugin 应使用最小权限 Credential。

不同环境的凭据必须隔离：

- Development。
- Staging。
- Production。

### 16.4 Secret Exposure Response

发现 Secret 泄露时：

1. 立即限制访问。
2. 撤销或轮换凭据。
3. 识别影响范围。
4. 查询关联 Trace 和 Audit Record。
5. 检查外部使用记录。
6. 记录 Incident。
7. 验证旧凭据失效。

---

## 17. Resource and Capacity Management

### 17.1 Resource Categories

系统 MUST 管理：

- CPU。
- Memory。
- Disk。
- Network。
- Database Connections。
- Worker Slots。
- Agent Concurrency。
- Model Provider Rate Limits。
- GPU Resources。
- Artifact Storage。

### 17.2 Resource Manager

Resource Manager MUST 提供：

- Resource Discovery。
- Resource Reservation。
- Resource Allocation。
- Resource Release。
- Resource Monitoring。
- Resource Limit Enforcement。

### 17.3 Concurrency Limits

建议在不同层级设置并发限制：

```text
Global Runtime Limit
        |
        v
Tenant Limit
        |
        v
Agent Limit
        |
        v
Task Limit
        |
        v
Tool / Worker Limit
```

每层并发限制不能互相绕过。

### 17.4 Backpressure

系统 MUST 在资源不足时实施 Backpressure。

例如：

- 暂停新 Task Dispatch。
- 限制 Agent Run 并发。
- 降低非关键任务优先级。
- 限制高成本 Model Request。
- 将任务放入持久化队列。
- 返回明确的容量错误。

不得无限制创建线程、协程、进程或 Worker。

### 17.5 Capacity Metrics

至少监控：

```text
runtime_cpu_usage
runtime_memory_usage
runtime_active_runs
runtime_queue_depth
runtime_active_connections
worker_active_sessions
worker_available_slots
database_pool_usage
database_query_latency
artifact_storage_usage
model_provider_rate_limit_remaining
```

### 17.6 Autoscaling

自动扩缩容 SHOULD 以实际工作负载为依据。

可使用：

- Queue Depth。
- Queue Waiting Time。
- Active Worker Sessions。
- CPU Usage。
- Memory Usage。
- Task Duration。
- Provider Rate Limits。

扩容前必须验证数据库和外部 Provider 是否能够承受增加的并发。

不能只根据 CPU 使用率扩容 Agent Runtime。

---

## 18. Disaster Recovery

### 18.1 DR Objectives

系统必须定义：

- RPO：Recovery Point Objective。
- RTO：Recovery Time Objective。

RPO 表示可接受的数据丢失窗口。

RTO 表示可接受的恢复时间。

这些目标必须按部署环境和业务重要性配置，不能将某个默认数字视为所有系统的保证。

### 18.2 DR Scenarios

| Scenario | Recovery Strategy |
|---|---|
| Single Process Crash | Supervisor Restart |
| Host Failure | Re-deploy on Another Host |
| Database Primary Failure | Database Failover |
| Database Data Loss | PITR Restore |
| Artifact Storage Failure | Replication / Backup Restore |
| Worker Pool Failure | Recreate Workers |
| Region Failure | DR Region Activation |
| Credential Compromise | Credential Rotation and Access Revocation |

### 18.3 DR Architecture

```text
             Primary Region
                   |
          +--------+--------+
          |                 |
          v                 v
      Runtime Pool      PostgreSQL
          |                 |
          v                 v
       Workers          WAL Archive
                            |
                            v
                       DR Region
                            |
                    +-------+-------+
                    |               |
                    v               v
                 Runtime        PostgreSQL
                 Standby          Standby
```

### 18.4 DR Activation

灾难恢复流程：

1. 宣告 Primary Region 不可用。
2. 验证 DR 数据完整性。
3. 确认数据库恢复点。
4. 激活 DR Database。
5. 启动 DR Lisp Image。
6. 验证 Image 和 Schema 兼容性。
7. 恢复 Runtime Lease。
8. 检查未完成 Task。
9. Reconcile Execution Sessions。
10. 恢复 Worker Pool。
11. 验证 Artifact Access。
12. 验证 Model Provider Access。
13. 执行 Smoke Tests。
14. 开放流量。
15. 监控恢复后的 SLO。

### 18.5 Split-Brain Prevention

Primary 和 DR Region 不得同时接受同一业务分区的写入。

DR 激活必须包含：

- Ownership Transfer。
- Fencing Epoch 更新。
- Database Primary Confirmation。
- Old Region Write Isolation。
- Traffic Routing Update。

不能只通过 DNS 修改实现主备切换。

### 18.6 DR Drills

生产系统 SHOULD 定期进行：

- Process Restart Drill。
- Host Failure Drill。
- Database Restore Drill。
- Worker Failure Drill。
- Runtime Failover Drill。
- Full DR Drill。

每次演练必须记录：

- 实际 RTO。
- 实际 RPO。
- 数据完整性。
- 未恢复任务数量。
- 需要人工处理的任务数量。
- 失败原因。
- 改进措施。

---

## 19. Security Operations

### 19.1 Operational Security

运维权限本身必须受到 RFC-0006 管理。

系统 SHOULD 采用：

- Role-Based Access Control。
- Capability-Based Authorization。
- mTLS。
- Short-Lived Credentials。
- Admin Audit Log。
- Environment Isolation。
- Network Segmentation。

### 19.2 Administrative Operations

以下操作必须经过授权：

- Runtime Start/Stop。
- Runtime Migration。
- Worker Quarantine。
- Plugin Enable/Disable。
- Definition Activation。
- Database Migration。
- Secret Rotation。
- Replay Execution。
- Trace Content Access。
- DR Activation。
- Security Policy Update。

### 19.3 Management API

Management API 不应暴露任意 Lisp `EVAL`。

远程管理必须使用明确的操作接口。

例如：

```text
POST /admin/runtime/start
POST /admin/runtime/stop
POST /admin/runtime/restart
POST /admin/workers/{id}/drain
POST /admin/workers/{id}/quarantine
POST /admin/deployments
POST /admin/recovery
GET  /admin/runtime/status
GET  /admin/worker/status
GET  /admin/deployment/status
```

所有操作必须：

- 进行身份验证。
- 进行授权。
- 记录 Audit Event。
- 具有 Correlation ID。
- 支持幂等性或明确说明非幂等语义。

### 19.4 Production REPL

生产 REPL 遵循 RFC-0010。

要求：

- 默认关闭公共远程 REPL。
- 管理入口使用 SSH、mTLS 或安全管理通道。
- 使用受控 Package。
- 限制动态代码执行。
- 记录敏感管理操作。
- 不向普通 Agent 提供任意 EVAL 能力。

---

## 20. Observability and SLO

### 20.1 Observability Integration

RFC-0011 提供统一的 Logs、Metrics、Traces 和 Evaluation。

RFC-0012 定义生产部署所需的运维指标。

必须监控：

- Image Startup Duration。
- Runtime Readiness。
- Runtime Lease Expiration。
- Scheduler Lag。
- Queue Depth。
- Agent Run Success Rate。
- Agent Run Recovery Rate。
- Worker Availability。
- Database Availability。
- Model Provider Availability。
- Execution Failure Rate。
- Telemetry Export Failure。
- Cost per Run。
- Agent Quality Regression。

### 20.2 Service Level Indicators

建议 SLI：

| SLI | Description |
|---|---|
| API Availability | API 可用率 |
| Runtime Readiness | Runtime 可接收任务的时间比例 |
| Task Completion Rate | 任务成功完成比例 |
| Task Queue Latency | 任务排队时间 |
| Agent Run Latency | Agent Run 完成时间 |
| Worker Availability | Worker 可用比例 |
| Database Availability | 数据库可用比例 |
| Recovery Success Rate | 可恢复任务的恢复成功比例 |

### 20.3 Service Level Objectives

SLO 必须按服务能力和业务等级配置。

初始生产环境可使用以下示例目标进行试运行：

| SLO | Initial Target |
|---|---:|
| API Availability | 99.5% |
| Runtime Readiness | 99.5% |
| Task Dispatch Success | 99.9% |
| Worker Availability | 99.0% |
| Database Availability | 99.9% |
| Telemetry Delivery | 99.0% |
| Recoverable Task Recovery | 99.0% |

这些是设计起点，不是对任何部署环境的可用性承诺。

### 20.4 Error Budget

系统 SHOULD 支持 Error Budget。

当服务消耗超过预设 Error Budget 时：

- 暂停非必要风险较高的部署。
- 优先修复稳定性问题。
- 减少非必要功能更新。
- 增加回归测试。
- 审查资源和容量瓶颈。

### 20.5 Alerting

告警分级：

- `P0`：数据损坏、重大安全事件、核心服务完全不可用。
- `P1`：核心业务严重受损。
- `P2`：部分功能不可用或性能显著退化。
- `P3`：非关键问题或容量预警。

告警必须关联：

- Service。
- Environment。
- Runtime。
- Trace。
- Incident。
- Runbook。

---

## 21. Operational Procedures and Runbooks

系统 MUST 为常见故障提供 Runbook。

### 21.1 Runtime Crash

处理步骤：

1. 确认 Process Exit Reason。
2. 检查最近 Trace 和 Error Log。
3. 检查 Database Connectivity。
4. 由 Supervisor 重启 Image。
5. 执行 Runtime Bootstrap。
6. 恢复 Lease。
7. 检查 Agent Run。
8. Reconcile Worker Session。
9. 恢复 Scheduler。
10. 验证 Readiness。

### 21.2 Database Failure

处理步骤：

1. 确认数据库故障范围。
2. 暂停新持久化任务。
3. 检查当前 Primary。
4. 检查 Replication Lag。
5. 执行 Failover 或 Restore。
6. 验证 Schema。
7. 检查事务和 Outbox。
8. 恢复 Runtime。
9. 恢复 Scheduler。
10. 检查数据一致性。

### 21.3 Worker Failure

处理步骤：

1. 标记 Worker Unavailable。
2. 停止向 Worker 派发新任务。
3. 查询 Active Execution Sessions。
4. 确认任务是否仍在执行。
5. 识别未知副作用。
6. 执行 Reconciliation。
7. 重建 Worker。
8. 验证新 Worker Capability。
9. 恢复任务调度。

### 21.4 Deployment Failure

处理步骤：

1. 停止扩大流量。
2. 保留失败版本的诊断信息。
3. 检查数据库迁移状态。
4. 检查 Definition 和 Plugin Compatibility。
5. 检查 Active Runs。
6. 判断是否可以安全 Rollback。
7. 执行 Rollback 或人工恢复。
8. 重新执行 Smoke Tests。
9. 恢复流量。
10. 生成 Incident Report。

### 21.5 Incident Management

每个 P0/P1 Incident MUST 创建 Incident Record。

记录：

- Incident ID。
- Severity。
- Start Time。
- Detection Time。
- Affected Services。
- Affected Runtime。
- Affected Tasks。
- Customer Impact。
- Root Cause。
- Recovery Actions。
- Data Loss。
- Follow-up Actions。

---

## 22. CLOS API and Operational Model

### 22.1 Core Classes

建议新增：

```text
deployment
deployment-plan
deployment-artifact
deployment-target
deployment-health
deployment-controller
runtime-lease
fencing-token
worker-registration
worker-pool
worker-capacity
worker-health
recovery-manager
recovery-operation
database-health
database-backup
database-restore
schema-migration
configuration-version
configuration-activation
incident
runbook
service-level-objective
error-budget
```

### 22.2 Deployment API

```lisp
(defgeneric validate-deployment (deployment))

(defgeneric prepare-deployment (deployment))

(defgeneric deploy-release (deployment))

(defgeneric verify-deployment (deployment))

(defgeneric activate-deployment (deployment))

(defgeneric rollback-deployment (deployment))

(defgeneric deployment-status (deployment))
```

### 22.3 Worker API

```lisp
(defgeneric register-worker (registry worker))

(defgeneric unregister-worker (registry worker-id))

(defgeneric update-worker-heartbeat (registry worker-id))

(defgeneric find-worker (registry worker-id))

(defgeneric list-workers (registry))

(defgeneric drain-worker (registry worker-id))

(defgeneric quarantine-worker (registry worker-id))

(defgeneric select-worker (registry execution-request))
```

### 22.4 Recovery API

```lisp
(defgeneric inspect-recovery-state (manager))

(defgeneric start-recovery (manager target))

(defgeneric execute-recovery-plan (manager plan))

(defgeneric verify-recovery (manager target))

(defgeneric abort-recovery (manager recovery-id))
```

### 22.5 Operational Conditions

建议定义：

```lisp
deployment-error
deployment-artifact-invalid
deployment-incompatible
deployment-health-check-failed
deployment-rollback-failed

runtime-lease-conflict
runtime-lease-expired
runtime-fencing-rejected
runtime-ownership-lost

worker-registration-failed
worker-heartbeat-timeout
worker-incompatible
worker-drain-timeout
worker-quarantined

database-unavailable
database-schema-incompatible
database-migration-failed
database-restore-failed

recovery-failed
recovery-incomplete
recovery-requires-reconciliation
recovery-manual-intervention-required

configuration-invalid
configuration-activation-failed

capacity-exceeded
resource-exhausted
backpressure-activated

disaster-recovery-required
disaster-recovery-failed
split-brain-detected
```

---

## 23. CLI and Developer Operations

### 23.1 CLI Objectives

系统 SHOULD 提供统一 CLI：

```text
lh
```

CLI 用于：

- Image 管理。
- Runtime 管理。
- Worker 管理。
- Deployment。
- Recovery。
- Database Operations。
- Plugin 管理。
- Definition 管理。
- Observability。
- Evaluation。
- Security Audit。

### 23.2 Proposed Commands

```bash
# Image
lh image build
lh image inspect
lh image verify
lh image list

# Runtime
lh runtime start
lh runtime stop
lh runtime restart
lh runtime status
lh runtime list

# Worker
lh worker list
lh worker inspect <worker-id>
lh worker drain <worker-id>
lh worker quarantine <worker-id>

# Deployment
lh deploy validate
lh deploy apply
lh deploy status
lh deploy rollback

# Recovery
lh recovery inspect
lh recovery plan
lh recovery run
lh recovery status

# Database
lh db status
lh db migrate
lh db backup
lh db restore
lh db verify

# Plugin
lh plugin list
lh plugin inspect <plugin-id>
lh plugin enable <plugin-id>
lh plugin disable <plugin-id>

# Observability
lh trace inspect <trace-id>
lh run inspect <run-id>
lh metrics query
lh cost report

# Evaluation
lh eval run
lh eval compare
lh eval report

# Security
lh security audit
lh security policy inspect
lh security worker inspect
```

CLI 必须调用统一 Management API，不得在命令行中绕过 Runtime Manager 或 Security Manager。

### 23.3 REPL Integration

REPL SHOULD 提供：

```lisp
(image-status)

(runtime-list)

(runtime-inspect runtime-id)

(worker-list)

(worker-inspect worker-id)

(deployment-status deployment-id)

(recovery-status)

(trace-inspect trace-id)

(run-inspect run-id)

(eval-report evaluation-run-id)

(database-health)

(system-health)
```

REPL 是交互式管理入口，不应成为生产环境唯一的运维入口。

---

## 24. Testing and Validation

### 24.1 Deployment Tests

必须测试：

- Image Build。
- Image Manifest Validation。
- Image Startup。
- Runtime Initialization。
- Plugin Compatibility。
- Schema Compatibility。
- Health Check。
- Graceful Shutdown。
- Deployment Rollback。

### 24.2 HA Tests

必须测试：

1. Runtime Node Crash。
2. Runtime Lease Expiration。
3. Fencing Token Rejection。
4. Database Primary Failover。
5. Scheduler Crash。
6. Worker Crash。
7. Network Partition。
8. Duplicate Task Dispatch。
9. Blue-Green Traffic Switch。
10. Canary Rollback。

### 24.3 Recovery Tests

必须验证：

- Agent Run Checkpoint Recovery。
- Task Claim Recovery。
- Execution Session Reconciliation。
- Worker Replacement。
- Runtime Ownership Transfer。
- Database PITR。
- Artifact Restore。
- Definition Version Compatibility。

### 24.4 Chaos Testing

生产级部署 SHOULD 定期进行 Chaos Testing。

可以模拟：

- Process Kill。
- Host Reboot。
- Network Latency。
- Network Partition。
- Database Failover。
- Worker Crash。
- Disk Full。
- Memory Pressure。
- Provider Timeout。
- Telemetry Backend Failure。

测试必须在隔离环境中进行，不能直接对生产数据和不可逆操作进行无控制注入。

### 24.5 Acceptance Criteria

RFC-0012 完成后，至少满足：

1. Lisp Image 可以通过可重复构建流程生成。
2. Image Artifact 具有版本、Hash 和 Manifest。
3. Image 启动时验证数据库 Schema 兼容性。
4. Runtime 生命周期可独立管理。
5. 多个 Runtime 可以共享持久化状态。
6. Runtime Lease 可以防止重复 Ownership。
7. Fencing Token 可以拒绝旧 Owner 的写操作。
8. Scheduler 可以在 Runtime 重启后恢复任务。
9. Task Dispatch 支持幂等处理。
10. Worker 可以独立注册和部署。
11. Worker Heartbeat 可以检测故障。
12. Worker 支持 Draining。
13. Worker 故障后可以执行 Reconciliation。
14. Health Check 区分 Liveness 和 Readiness。
15. Runtime 支持 Graceful Shutdown。
16. 支持 Blue-Green Deployment。
17. 支持 Deployment Verification。
18. 支持 Rollback。
19. 数据库迁移支持 Expand-and-Contract。
20. 数据库支持备份和恢复测试。
21. Agent Run 可以从持久化 Checkpoint 恢复。
22. 不确定外部副作用不会被自动重复执行。
23. 支持 Secret Rotation。
24. 支持资源限制和 Backpressure。
25. 支持容量监控。
26. 支持 Disaster Recovery 流程。
27. 支持 RTO/RPO 目标定义。
28. 支持 Split-Brain Prevention。
29. 运维操作具有授权和审计记录。
30. Trace、Metrics 和 Logs 与 RFC-0011 集成。
31. Agent Quality Regression 可以参与部署决策。
32. 生产 REPL 不暴露未授权任意 EVAL。
33. 所有关键故障都有对应 Runbook。
34. 系统可以通过自动化测试验证核心恢复路径。

---

## 25. Implementation Roadmap

建议分七个阶段实施。

### Phase 1：Production Single Node

实现：

- SBCL Image Build。
- Build Manifest。
- systemd Process Supervision。
- PostgreSQL Connection Manager。
- Runtime Lifecycle。
- Health Checks。
- Structured Logging。
- Graceful Shutdown。

目标：从开发环境进入可持续运行的单节点生产环境。

### Phase 2：Persistence and Recovery

实现：

- Runtime Recovery。
- Task Recovery。
- Checkpoint Recovery。
- Database Backup。
- Database Restore。
- Schema Migration。
- Scheduler Recovery。

目标：进程重启后能够安全恢复任务。

### Phase 3：Separated Worker Pool

实现：

- Worker Registry。
- Worker Heartbeat。
- Worker Capability Discovery。
- Worker Draining。
- Worker Quarantine。
- Worker Replacement。
- Execution Reconciliation。

目标：执行环境独立部署和扩容。

### Phase 4：Multi-Node Runtime

实现：

- Runtime Lease。
- Fencing Token。
- Task Claiming。
- Multi-Node Scheduler。
- Runtime Ownership Transfer。
- Duplicate Dispatch Handling。

目标：多个 Runtime 节点协同运行。

### Phase 5：Deployment Automation

实现：

- Build Pipeline。
- Artifact Signing。
- Release Manifest。
- Blue-Green Deployment。
- Rolling Deployment。
- Canary Deployment。
- Automated Rollback。

目标：支持可重复发布和升级。

### Phase 6：High Availability and DR

实现：

- PostgreSQL HA。
- Runtime HA。
- Worker HA。
- PITR。
- Backup Verification。
- DR Region。
- DR Drill。
- SLO and Error Budget。

目标：满足生产环境的高可用和灾难恢复要求。

### Phase 7：Advanced Operations

实现：

- Autoscaling。
- Advanced Capacity Planning。
- Chaos Testing。
- Advanced Incident Management。
- Automated Quality Gate。
- Multi-Region Operations。
- Advanced Cost Optimization。

目标：建立完整的生产运维体系。

---

## 26. Integration with Previous RFCs

| RFC | RFC-0012 Integration |
|---|---|
| RFC-0001 | Image、Runtime、Plugin 和基础生命周期 |
| RFC-0002 | Model Provider Failover、Rate Limit 和 Gateway Health |
| RFC-0003 | Agent Run、Task、Checkpoint 和 Recovery |
| RFC-0004 | Plugin Version、Compatibility 和 Lifecycle |
| RFC-0005 | Multi-Agent Task Ownership 和 Coordination |
| RFC-0006 | Worker Isolation、Security Policy 和 Execution Reconciliation |
| RFC-0007 | Memory Persistence、Index Recovery 和 Data Consistency |
| RFC-0008 | Definition Version、Activation 和 Rollback |
| RFC-0009 | Event Log、Outbox、Checkpoint、Recovery 和 Idempotency |
| RFC-0010 | Image Lifecycle、Live Update、Runtime Management 和 Blue-Green Image |
| RFC-0011 | Logs、Metrics、Traces、Evaluation、SLO 和 Regression Detection |

---

## 27. Final Architecture Decisions

RFC-0012 确定以下最终架构原则：

### 27.1 Lisp Image Is Replaceable

Lisp Image 是运行环境，不是业务状态的唯一保存位置。

Image 可以重启、升级、替换和迁移。

### 27.2 Runtime Ownership Must Be Explicit

多节点环境中，Runtime 必须通过 Lease 和 Fencing 维护唯一 Ownership。

### 27.3 Workers Are Independent Failure Domains

Worker 必须能够独立注册、扩展、隔离、升级和替换。

Worker Crash 不应直接导致整个 AILisp Harness 崩溃。

### 27.4 PostgreSQL Is the Persistence Authority

PostgreSQL 负责核心持久化事实。

数据库备份、WAL、PITR 和恢复演练是生产系统的必要能力。

### 27.5 Recovery Is a First-Class Operation

Recovery 不是简单重启进程。

它必须检查：

- Runtime Ownership。
- Task State。
- Agent Checkpoint。
- Execution Session。
- External Side Effects。
- Persistence Consistency。

### 27.6 Deployment Is a Controlled State Transition

发布不是简单替换二进制文件。

发布必须包含：

- Artifact Validation。
- Compatibility Validation。
- Database Migration。
- Runtime Activation。
- Health Verification。
- Quality Evaluation。
- Rollback Strategy。

### 27.7 High Availability Must Include Data and Execution

只有 Runtime 进程高可用是不够的。

系统必须同时考虑：

- Database。
- Worker。
- Scheduler。
- Artifact Storage。
- Runtime Lease。
- External Execution。
- Recovery Manager。

### 27.8 Observability and Quality Are Operational Signals

部署决策不能只看 Process 是否存活。

还必须关注：

- Agent Quality。
- Task Completion。
- Cost。
- Latency。
- Security。
- Recovery。
- Dependency Health。

### 27.9 Start Simple, Scale by Evidence

初始采用：

```text
Single SBCL Image
       +
PostgreSQL
       +
Local Execution Worker
       +
Structured Observability
       +
Automated Backup
       +
Process Supervision
```

随后按实际需求演进：

```text
Multi-Node Runtime
       +
Independent Worker Pool
       +
Database HA
       +
Blue-Green Deployment
       +
Runtime Fencing
       +
Disaster Recovery
```

不要在单机阶段提前引入完整微服务、复杂服务网格或分布式消息基础设施。

---

## 28. Conclusion

RFC-0012 将 AILisp Harness 的架构从 Runtime 和 Agent Framework 推进到完整的 Production System。

整个系统形成以下闭环：

```text
Development
     |
     v
Build
     |
     v
Release
     |
     v
Deploy
     |
     v
Runtime
     |
     v
Agent Execution
     |
     v
Observability
     |
     v
Evaluation
     |
     v
Recovery / Optimization
     |
     v
Upgrade
     |
     +--------------------+
                          |
                          v
                       Runtime
```

最终架构可以概括为：

- **Lisp Image**：长期运行的动态计算环境。
- **Runtime**：可管理的 Agent 服务实例。
- **PostgreSQL**：持久化事实和恢复依据。
- **Worker**：独立隔离的执行资源。
- **Scheduler**：持久化任务调度和协调。
- **Recovery Manager**：故障恢复和副作用协调。
- **Deployment Controller**：发布、升级和回滚。
- **Observability**：执行过程、成本和质量的可观测基础设施。
- **Security Manager**：跨 Runtime、Worker 和管理操作的安全边界。

**最终目标：构建一个以 Common Lisp 为核心、能够长期运行、交互式开发、动态升级、故障恢复、水平扩展并具备生产级运维能力的 Lisp-native Agent Platform。**
