# RFC-0018: Deployment, Operations and High Availability

| Field | Value |
| --- | --- |
| RFC | 0018 |
| Title | Deployment, Operations and High Availability |
| Status | Draft |
| Implementation | Baseline |
| Category | Deployment / Operations / HA |
| Version | 0.1.0 |
| Depends On | RFC-0002, RFC-0005, RFC-0007, RFC-0008, RFC-0009, RFC-0010, RFC-0012, RFC-0015, RFC-0016, RFC-0017, RFC-0025, RFC-0028 |
| Related RFCs | RFC-0001, RFC-0006, RFC-0011, RFC-0013, RFC-0014, RFC-0019, RFC-0024 |
| Target Runtime | Common Lisp / SBCL |
| Persistence | PostgreSQL (replaceable provider; not a Kernel dependency) |
| Created | 2026-12-22 |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition + Isolated Execution Workers |
| Deployment Model | Single Node → Multi-Node → High Availability |

---

## 1. Abstract

This RFC defines the production deployment, operations and maintenance, release and upgrade, high availability, fault recovery, and capacity management architecture for AILisp Harness.

The foundational and capability RFCs have established the core capabilities of AILisp Harness:

- Runtime Architecture.
- Model Gateway.
- Agent Runtime.
- Plugin Lifecycle.
- Multi-Agent Orchestration.
- Execution Backend and Security Isolation.
- Memory Architecture.
- Agent DSL.
- Persistence and Event Sourcing.
- Lisp Image Lifecycle and Live Programming.
- Observability and Agent Quality.

RFC-0018 integrates these capabilities into a complete production deployment system.

The goal is to evolve AILisp Harness from an Agent Runtime that can run in an SBCL REPL into a production system capable of long-term operation, reliable recovery, smooth upgrades, horizontal scaling, and continuous operations.

The system must support:

1. Building, starting, stopping, upgrading, and rolling back the Lisp Image.
2. Host-orchestrated Runtime instance lifecycle management and multi-instance deployment.
3. Independent deployment, registration, scheduling, and fault recovery of Execution Workers.
4. High availability, backup, restore, and Schema Migration for the persistence backend (PostgreSQL default provider).
5. Version management for Plugins, Definitions, and Configuration.
6. Fault recovery for Agent Runs, Tasks, and the Scheduler.
7. Blue-Green, Rolling, and Canary Deployment.
8. Runtime instance Lease, Leader Election, and Fencing through operations/persistence services.
9. Health Checks, Readiness, Liveness, and Graceful Shutdown.
10. Resource management, capacity planning, and autoscaling.
11. Disaster Recovery.
12. Secure operations and auditing in production environments.
13. SLO, SLA, RTO, and RPO management.
14. Automated deployment, monitoring, alerting, and operations tooling.

The core design principles of this RFC:

> A Lisp Image can restart, a Runtime instance can migrate, a Worker can be replaced, business state must be recoverable, execution side effects must be identifiable, and upgrades must be rollbackable.

---

## 2. Goals and Non-Goals

### 2.1 Goals

This RFC MUST define:

- Production Deployment Architecture.
- Image Build and Distribution.
- Runtime Deployment.
- Worker Deployment.
- Database HA.
- Runtime Ownership and Lease.
- Scheduler Recovery.
- Graceful Shutdown.
- Rolling Upgrade.
- Blue-Green Deployment.
- Canary Deployment.
- Database Migration.
- Configuration Management.
- Secret Management Integration.
- Health Check.
- Capacity Management.
- Backup and Restore.
- Disaster Recovery.
- Operational CLI and API.
- Deployment Observability.
- Operational Security.
- Failure Recovery Procedures.

### 2.2 Non-Goals

This RFC is not responsible for:

- Redefining the Agent Runtime.
- Redefining Plugin Lifecycle.
- Redefining Execution Security.
- Redefining Event Sourcing.
- Redefining the Observability Data Model.
- Mandating Kubernetes.
- Mandating a particular cloud provider.
- Requiring the initial version to deploy multiple microservices.
- Guaranteeing high availability of external third-party APIs.
- Guaranteeing that all non-idempotent operations can be retried automatically.
- Treating database primary-replica replication as a complete disaster recovery solution.

### 2.3 Deployment Philosophy

Adopt progressive deployment:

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

The initial deployment SHOULD remain a single SBCL Image running the
capability-free bootstrap host and a profile-composed All-Plugin tree
(RFC-0008).

Independent services should be split out only when actual throughput, fault isolation, or resource isolation requirements are clear.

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
              |  | Bootstrap Host      |  |
              |  | Kernel / Contracts  |  |
              |  | Built-in Core       |  |
              |  | Plugin Tree         |  |
              |  | (agent, workflow,   |  |
              |  |  model, scheduler,  |  |
              |  |  security, memory,  |  |
              |  |  observability)     |  |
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
| Bootstrap Host / Kernel | Profile/bundle/patch composition, plugin lifecycle, service contracts | Lisp Image (non-plugin) |
| Core Plugin Services | Agent, workflow, scheduler, model gateway, memory, security, observability | Lisp Image plugin tree |
| SQLite/PostgreSQL Providers | Persistent state backends | Persistence service / provider plugin |
| Execution Worker | External Execution | Provider plugin / Independent Process/Container |
| Persistence Backend (PostgreSQL default) | Persistent State | Persistence service / provider plugin |
| Artifact Storage | Large Objects and Artifacts | Filesystem/Object Storage |
| Telemetry Collector | Telemetry Routing | Optional Independent Process |
| Backup Service | Database and Artifact Backup | Scheduled Job |

### 3.3 Control Plane and Execution Plane

The system SHOULD explicitly separate the two planes.

**Control Plane:**

- Lisp Image and capability-free bootstrap host/kernel.
- Built-in core plugin services: agent runtime, scheduler, security manager,
  model gateway, memory coordinator, observability, and control.
- Profile plugin-tree composition and kernel plugin lifecycle.

**Execution Plane:**

- Process Worker.
- Container Worker.
- Browser Worker.
- Remote Worker.
- GPU Worker.
- Other Isolated Backends.

The Control Plane is responsible for decision-making, authorization, scheduling, and lifecycle management.

The Execution Plane is responsible for controlled execution.

The Execution Plane must not expand its own privileges or bypass RFC-0012.

### 3.4 Failure Domains

The system distinguishes at least the following failure domains:

1. Lisp Image Process.
2. Runtime Instance.
3. Host Machine.
4. Execution Worker.
5. PostgreSQL Instance.
6. Artifact Storage.
7. Network.
8. External Model Provider.
9. Observability Backend.
10. Deployment Controller.

Each failure domain must have an independent health check and recovery strategy.

---

## 4. Deployment Topologies

### 4.1 Topology A: Single Node

Initially recommended architecture:

```text
+-------------------------------------+
|              Host Node              |
|                                     |
|  +-------------------------------+  |
|  |          SBCL Image           |  |
|  |                               |  |
|  |  API / Bootstrap Host         |  |
|  |  Kernel / Service Contracts   |  |
|  |  Core Plugin Tree / Providers |  |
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

Characteristics:

- Simple deployment.
- Low operational cost.
- Suitable for development, testing, and initial production.
- Concentrated failure domains.
- Cannot provide complete host-level high availability.

It is recommended to manage the PostgreSQL data directory, Artifact Storage, and Worker Workspace separately to avoid sharing temporary directories and data directories.

### 4.2 Topology B: Separated Workers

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

Suitable for:

- High resource requirements for execution tasks.
- Browser, Container, and GPU tasks require independent resources.
- Need to limit the impact of the execution environment on the Lisp Image.
- Need to scale the number of Workers independently.

### 4.3 Topology C: Multi-Node Runtime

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

Multiple Runtime Nodes can share the database and the Worker Pool.

Must address:

- Runtime Ownership.
- Lease Management.
- Task Claiming.
- Scheduler Coordination.
- Duplicate Dispatch.
- Recovery.
- Fencing.
- Shared Resource Access.

### 4.4 Topology D: High Availability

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

Note:

- PostgreSQL HA and Runtime HA are two independent problems.
- Worker HA cannot depend on a single Runtime process.
- The Runtime Lease must prevent an old node from continuing to execute expired tasks after it recovers.
- All write operations on shared resources must support Owner verification and Fencing.

---

## 5. Lisp Image Build and Distribution

### 5.1 Build Principles

The Lisp Image MUST use a reproducible build process.

Build artifacts should include:

- SBCL Version.
- Source Revision.
- ASDF System Versions.
- Plugin Manifest.
- Build Features.
- Runtime Compatibility Metadata.
- Configuration Schema Version.
- Database Schema Compatibility Range.
- Build Timestamp.
- Artifact Hash.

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

It is recommended to use a machine-readable S-expression Manifest:

```lisp
(:image
 (:name "ailisp-harness"
  :version "0.3.1"
  :build-id "build-20261222-001"
  :source-revision "git-commit-hash"
  :sbcl-version "2.x")
 :platform (:os :linux :architecture :x86_64)
 :asdf-systems (ailh-boot ailh-kernel ailh-platform ailh-foundation ...)
 :bundles (:core-base :core-model :core-tools ...)
 :extension-plugin-manifest-version 2
 :database (:schema-min 1 :schema-max 5))
```

ASDF systems are implementation substrate; runtime composition is selected by
canonical RFC-0005 profile sections (`:configuration`, `:bundles`, `:plugins`,
and optional `:extends`/`:patches`/`:governance`). The above is only an example
structure; specific versions and fields are subject to the actual build
environment.

### 5.4 Image Artifact

Deployment artifacts MAY include:

- SBCL Executable.
- Compiled FASL.
- Application Source.
- Plugin Metadata.
- Configuration Templates.
- Startup Script.
- Migration Metadata.

The SBCL Core Image can be used as a deployment optimization, but it must not be treated as a complete backup of business state.

### 5.5 Image Compatibility

Every Image MUST declare:

- Minimum Database Schema.
- Maximum Supported Database Schema.
- Supported Plugin API Version.
- Supported Definition Schema Version.
- Supported Runtime State Version.
- SBCL Compatibility Version.

Compatibility must be validated when the Image starts.

When incompatible, it MUST refuse to enter the READY state and return a clear error.

### 5.6 Artifact Integrity

Production environments MUST:

- Verify the Image Hash.
- Verify the Artifact Signature.
- Pin dependency versions.
- Record the Source Revision.
- Restrict unauthorized Artifact sources.

FASLs must not be downloaded directly from untrusted remote addresses and executed.

---

## 6. Lisp Image and Runtime Instance Lifecycle

### 6.1 Image Lifecycle

Following RFC-0025:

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

Error states:

- `BOOTSTRAP_FAILED`
- `INITIALIZATION_FAILED`
- `UPDATE_FAILED`
- `SHUTDOWN_FAILED`

RFC-0018 does not redefine this state machine; it defines its production deployment and operations behavior.

### 6.2 Runtime Instance, Image, Kernel and Plugin Tree

Runtime lifecycle is host orchestration, not a Kernel component. The canonical relationship is:

| Concept | Definition | Normative Owner |
|---|---|---|
| Lisp Image | Versioned Lisp environment/build artifact started as a process; image lifecycle/metadata/compatibility/save/restore | RFC-0025 / `ailh-image` |
| Runtime instance | One host-orchestrated execution of a composition inside a Lisp Image/process: runtime ID, composition/profile and plan/lock references, one Kernel instance, one active plugin tree, host services, Scope resources, health/readiness, lifecycle state | Bootstrap/application host (`ailh-boot`/`ailh-services`; future `ailh-operations` orchestration) |
| Kernel | Single capability-free mechanism instance: kernel start/stop, Context/Scope/Fiber/Effect/Service/Event/Plugin lifecycle | RFC-0002 / `ailh-kernel` |
| Plugin Tree | Active plugins resolved from Profile/Bundle composition and managed by the Plugin Manager inside a Runtime instance | RFC-0005 / RFC-0008 |
| Composition Manager | Resolves Profiles/Bundles into a Composition Plan/Lock and applies activation/profile switching inside the host-owned Runtime instance | RFC-0005 / `ailh-boot` |

One Lisp Image/process normally hosts one primary Runtime instance. Multiple isolated Runtime instances in one process are limited to embedding and tests. A Runtime instance MUST have independent:

- Runtime ID.
- Host-assigned runtime epoch metadata; durable epoch/lease fencing records are supplied by `ailh-persistence` (RFC-0015).
- Composition/Profile/Plan/Lock references.
- One Kernel instance.
- One active plugin tree.
- Scope/resource ownership.
- Lifecycle State and Health Status.

There is no Kernel Runtime Manager component and no Kernel `create-runtime`, `start-runtime`, `stop-runtime`, or `dispose-runtime` API. Runtime instance start/drain/stop/shutdown is orchestrated by the bootstrap/application host (`bootstrap-start`/`bootstrap-shutdown`, `ailh-services` host/runtime facades, future `ailh-operations` service protocol). The Kernel MUST NOT implement Runtime instance lifecycle, runtime leases/fencing, scheduler, or worker-registry primitives (RFC-0002, ADR D48).

### 6.3 Process Lifecycle

Recommended startup sequence:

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
Resolve Layered Profile/Bundles/Patches
      |
      v
Bootstrap Host Creates Kernel/Context/Plugin Catalog
      |
      v
Start Plugin Tree
(core plugins provide persistence, security, scheduler, agent,
workflow, observability, control services)
      |
      v
Connect Database via Persistence Service
      |
      v
Validate Schema
      |
      v
Acquire Runtime Epoch / Runtime Lease
through Operations/Persistence services
      |
      v
RFC-0028 Recovery Manager performs recovery
using persistence candidate queries and lease fencing
      |
      v
Start Scheduler and Consumers
      |
      v
READY
```

The bootstrap/application host owns Runtime instance orchestration, profile/plugin-tree boot and shutdown, and host services; capabilities are supplied by selected plugins. Runtime lease acquisition/fencing is coordinated through future `ailh-operations` and durable `ailh-persistence` services, not Kernel. Startup order MUST acquire/validate runtime ownership before recovery decisions and MUST avoid accepting new production tasks before recovery and lease validation have completed.

### 6.4 Process Supervision

The SBCL Process SHOULD be managed by an external Supervisor.

Options:

- systemd.
- Docker Restart Policy.
- Kubernetes Pod Controller.
- Nomad.
- Other Process Supervisors.

The Supervisor is responsible for:

- Process Startup.
- Process Restart.
- Exit Code Collection.
- Signal Delivery.
- Resource Limit.
- Process-Level Health Monitoring.

The bootstrap/application host running inside the Lisp Image is responsible for internal Runtime instance lifecycle and Plugin Tree lifecycle (with future `ailh-operations` coordination). The Kernel is responsible only for single-Kernel start/stop and Context/Scope/Fiber/Effect/Service/Event/Plugin mechanisms. The external Supervisor should not directly manage internal Agent Runs.

---

## 7. Runtime Lease, Ownership and Fencing

**Ownership boundary:** Runtime Lease/Fencing is not a Kernel primitive. `ailh-persistence` owns durable lease/fencing records and atomic acquisition/renewal/transfer storage (RFC-0015). Future `ailh-operations` core plugin services own lease coordination, heartbeat, ownership transfer, and fencing validation workflows; the bootstrap/application host invokes them during Runtime instance startup/shutdown and gates readiness; scheduler/execution plugins attach lease validation to protected claims/writes. The Kernel MUST NOT add lease, fencing, scheduler, or worker-registry APIs.

### 7.1 Problem

In a multi-node deployment, the following may occur:

1. Runtime A acquires a task.
2. Runtime A briefly disconnects from the database.
3. The Lease expires.
4. Runtime B takes over the task.
5. Runtime A recovers its connection and continues executing.

Without Fencing, A and B may operate on the same resource concurrently.

### 7.2 Runtime Lease

A Runtime Lease declares that a particular Runtime instance currently owns a particular exclusive resource. The class below is an operations/persistence service contract record, not a Kernel runtime object.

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
(defgeneric acquire-lease (lease-service resource-id owner-id))

(defgeneric renew-lease (lease-service lease))

(defgeneric release-lease (lease-service lease))

(defgeneric validate-lease (lease-service lease))

(defgeneric get-current-owner (lease-service resource-id))
```

These conceptual functions belong to the `ailh-operations`/`ailh-persistence` lease service contract; they are not Kernel APIs.


### 7.4 Lease Rules

- An exclusive resource can have only one valid Owner at a time.
- A Lease must have an expiration time.
- Lease Renew must perform Owner verification.
- A Lease cannot continue to be used after it expires.
- Lease Acquisition must produce a monotonically increasing Epoch.
- Database time or another trusted coordination clock SHOULD be used for expiration decisions.
- Ownership must not be determined solely by the Runtime instance's local clock.

### 7.5 Fencing Token

The Fencing Token is the Lease Epoch.

All protected write operations MUST validate the Token.

For example:

```text
Runtime A: Epoch 10
Runtime A Lease Expires

Runtime B: Epoch 11
Runtime B Acquires Lease

Runtime A Recovers
Runtime A Writes with Epoch 10

Storage Rejects Epoch 10
```

Checking only whether a Lease exists is not sufficient.

The resource side must reject expired Epochs.

### 7.6 PostgreSQL Lease Table

Recommendation:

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

Lease updates MUST be completed through atomic database operations.

It is recommended to validate the current Epoch and update the Lease in the same transaction.

### 7.7 Lease Scope

Leases can be used for:

- Runtime Ownership.
- Scheduler Partition.
- Exclusive Task Claim.
- Singleton Service.
- Migration Lock.
- Plugin Lifecycle Coordination.

A separate Lease should not be created for every ordinary Agent Step.

---

## 8. Scheduler and Task Distribution

**Ownership boundary:** The Task Scheduler is a plugin capability (`ailh-orchestration` over the RFC-0010/RFC-0011 Task domain), not a Kernel primitive. Scheduler recovery decision semantics follow RFC-0028; future `ailh-operations` coordinates recovery startup/lease fencing, and `ailh-persistence` provides transactional claiming/lease/candidate-query storage. Kernel MUST NOT add scheduler primitives.

### 8.1 Scheduler Architecture

The Scheduler is responsible for:

- Task Scheduling.
- Task Claiming.
- Task Dispatch.
- Retry Scheduling.
- Lease Renewal.
- Timeout Detection.
- Recovery Coordination.

The Scheduler must be decoupled from the in-memory state of a single SBCL Process.

### 8.2 Task Claiming

Task claiming must use database transactions or an equivalent atomic coordination mechanism.

PostgreSQL is recommended:

```sql
SELECT id
FROM tasks
WHERE status = 'READY'
  AND scheduled_at <= NOW()
ORDER BY priority DESC, scheduled_at ASC
FOR UPDATE SKIP LOCKED
LIMIT 1;
```

After claiming a task, the Owner, Lease, and status change must be written in the same transaction.

Actual field and status names should remain consistent with the persistence definitions in RFC-0009 and RFC-0015.

### 8.3 Task Execution Semantics

The system SHOULD adopt:

- At-Least-Once Dispatch.
- Idempotent Handler.
- Durable Task State.
- Explicit Task Ownership.
- Lease-Based Recovery.

End-to-end Exactly-Once Execution is not promised.

Tasks may be dispatched repeatedly due to Worker, Runtime, or network failures.

Therefore:

- The Task ID must be stable.
- Tool Invocations must have an Idempotency Key.
- External side effects must support querying and Reconciliation.
- Unknown side effects must be marked as `INDETERMINATE`.

### 8.4 Scheduler Recovery

During host-managed Runtime instance startup, after Runtime Lease acquisition and under RFC-0028 recovery semantics, recovery coordination (future `ailh-operations` with the scheduler plugin) MUST:

1. Read incomplete Tasks through RFC-0015 persistence candidate queries.
2. Check the Task Owner.
3. Check the Lease/Fencing epoch.
4. Check the Heartbeat.
5. Check the associated Execution Session.
6. Check the latest Checkpoint.
7. Determine whether recovery is possible according to RFC-0028.
8. Determine whether Reconciliation is needed.
9. Redispatch recoverable tasks through the scheduler plugin.
10. Hand tasks that cannot be safely recovered to manual handling.

All expired tasks must not be set directly to READY. Scheduler recovery does not add Kernel lease, scheduling, or worker-registry primitives.

---

## 9. Worker Deployment and Management

**Ownership boundary:** Worker Registry and Worker lifecycle coordination belong to future `ailh-operations` core plugin services, with durable registration/heartbeat records in `ailh-persistence` and the execution-plane `remote-worker` protocol owned by RFC-0012/`ailh-execution-core`. Kernel MUST NOT add worker-registry primitives.

### 9.1 Worker Types

Workers MUST support independent deployment.

Initial types:

- Process Worker.
- Container Worker.
- Browser Worker.
- Remote Execution Worker.
- GPU Worker.

Specific Worker execution capabilities follow RFC-0012.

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

Worker Status:

- `:registered`
- `:healthy`
- `:degraded`
- `:draining`
- `:unavailable`
- `:quarantined`
- `:terminated`

### 9.3 Worker Registration

Workers MUST register with the Worker Registry:

- Worker ID.
- Worker Version.
- Host Identity.
- Backend Type.
- Capabilities.
- Supported Execution Profiles.
- Resource Capacity.
- Network Policy.
- Security Configuration.
- Protocol Version.

A Worker can receive tasks only after passing identity verification and capability verification.

### 9.4 Worker Heartbeat

Workers MUST send Heartbeats periodically.

The Heartbeat should include:

- Worker ID.
- Worker Epoch.
- Current Status.
- Active Session Count.
- Resource Usage.
- Health Status.
- Timestamp.

When a Heartbeat is lost:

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

State transitions must take the configured detection window into account; a single network jitter must not immediately mark a Worker as permanently failed.

### 9.5 Worker Draining

A Worker MUST enter Draining before being updated or shut down.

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

After the Draining timeout:

- Tasks that can be safely cancelled may be cancelled.
- Recoverable tasks should save a Checkpoint.
- Tasks with uncertain side effects should enter Reconciliation.
- Execution records of active tasks must not be discarded directly.

### 9.6 Worker Compatibility

A Worker must declare:

- Execution Protocol Version.
- Capability Schema Version.
- Security Profile Compatibility.
- Artifact Protocol Version.
- Supported Runtime Version.

The Runtime must not dispatch tasks to incompatible Workers.

---

## 10. Health Checks and Readiness

### 10.1 Health Check Types

The system must distinguish:

| Check | Purpose |
|---|---|
| Liveness | Whether the Process is still alive |
| Readiness | Whether it can accept new tasks |
| Startup | Whether initialization has completed |
| Dependency Health | Whether dependent services are healthy |
| Runtime Health | Whether the Runtime instance can execute tasks |
| Worker Health | Whether the Worker can accept tasks |

### 10.2 Liveness

Liveness only checks whether the process itself is in a runnable state.

The entire Lisp Image should not be restarted because of a brief Model Provider or database connection failure.

### 10.3 Readiness

Readiness should verify:

- The Image has completed Bootstrap.
- The Runtime instance has entered RUNNING.
- The Database Schema is compatible.
- The Persistence Service is available.
- The Security Manager is available.
- Required Plugin dependencies are ready.
- The Scheduler has completed necessary recovery.
- The Runtime Lease is valid.

### 10.4 Dependency Health

Dependency health states:

- `:healthy`
- `:degraded`
- `:unavailable`
- `:unknown`

The system should support different levels of Readiness.

For example:

- Model Provider failure: tasks that do not depend on that Provider can continue to be accepted.
- Worker failure: tasks that do not require that Worker can be accepted.
- Database failure: new persistent business tasks usually must be stopped.
- Security Manager failure: execution operations requiring authorization must not be allowed to continue.

### 10.5 Health API

Recommendation:

```text
GET /health/live
GET /health/ready
GET /health/startup
GET /health/dependencies
GET /health/runtime
GET /health/workers
```

Health Endpoints must not leak Secrets, internal credentials, or unnecessary infrastructure details.

---

## 11. Graceful Shutdown

### 11.1 Shutdown Objectives

Shutdown must prevent:

- New tasks from continuing to enter.
- Loss of active tasks.
- Tool Invocation state becoming unknown.
- Worker resource leaks.
- Unfinished Database Transactions.
- Plugins not being cleaned up.
- Event Consumers losing unacknowledged messages.

### 11.2 Shutdown Sequence

Shutdown is orchestrated by the bootstrap/application host (with future `ailh-operations` coordination); the Kernel stops only after the plugin tree and host services are drained, and Runtime Leases are released through operations/persistence services.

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

Shutdown MUST support:

- Grace Period.
- Maximum Drain Time.
- Forced Termination Deadline.

When the Deadline is exceeded:

1. Stop accepting new tasks.
2. Save recoverable state.
3. Cancel tasks that can be safely cancelled.
4. Record the state of uncertain operations.
5. Release resources that can be safely released.
6. Exit the Process.

Task completion status must not be falsified to achieve a fast shutdown.

### 11.4 Shutdown Idempotency

Shutdown operations must be idempotent.

Receiving SIGTERM or management API requests repeatedly must not cause duplicate resource cleanup or state corruption.

---

## 12. Deployment and Release Management

### 12.1 Release Artifact

A Release should include:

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

All component versions must be traceable to one another.

### 12.2 Deployment Strategies

The system SHOULD support:

1. Recreate Deployment.
2. Rolling Deployment.
3. Blue-Green Deployment.
4. Canary Deployment.

For the initial production environment, it is recommended to implement Blue-Green first.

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

Blue and Green can run at the same time, but must not hold the same exclusive Runtime Lease simultaneously.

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

Error states:

- `REJECTED`
- `FAILED`
- `ROLLING_BACK`
- `ROLLED_BACK`
- `MANUAL_INTERVENTION_REQUIRED`

### 12.5 Canary Deployment

Canary Deployment first directs a portion of traffic to the new version.

For example:

```text
Version A: 90%
Version B: 10%
```

Observe:

- Error Rate.
- Latency.
- Model Failure Rate.
- Tool Failure Rate.
- Cost per Run.
- Agent Quality Metrics.
- Security Events.

Gradually increase traffic after the preset conditions are met.

If a critical security violation or severe quality regression occurs, traffic increasing must stop.

### 12.6 Rollback

Rollback must consider:

- Image Version.
- Plugin Version.
- Definition Version.
- Runtime Configuration.
- Database Schema.
- Worker Version.
- External API Compatibility.

Rollback cannot be considered complete simply because the Image has been switched back to an old version.

### 12.7 Rollback Rules

- Image Rollback SHOULD retain the old Artifact.
- Definition Rollback should follow RFC-0014.
- Live Update Rollback should follow RFC-0025.
- The database Schema must support a compatibility window.
- External side effects that have already occurred cannot be undone by code rollback.
- Running Agent Runs must continue to be bound to the original Definition Snapshot, or be handled according to an explicit migration strategy.

---

## 13. Database Operations and High Availability

### 13.1 Persistence Backend Role (PostgreSQL Default Provider)

PostgreSQL is the initial default backend provider for the persistence service, not a Kernel dependency. Domain and capability modules depend only on persistence protocols and MUST NOT connect to PostgreSQL directly. The configured persistence backend stores:

- Runtime State.
- Agent Run.
- Task.
- Step.
- Step.
- Event Log.
- Checkpoint.
- Definition.
- Memory Metadata.
- Plugin State.
- Runtime Lease.
- Worker Registry.
- Evaluation Record.
- Cost Record.
- Audit Record.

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

Optional technologies:

- PostgreSQL Streaming Replication.
- Managed PostgreSQL HA.
- Patroni.
- pg_auto_failover.
- Cloud Provider Database HA.

### 13.3 Database Connection Management

The system SHOULD use a unified Database Connection Manager.

It must support:

- Connection Pool.
- Connection Timeout.
- Query Timeout.
- Transaction Timeout.
- Retry Policy.
- Connection Health.
- Pool Exhaustion Detection.

Database Connections must not be created without limit.

### 13.4 Failover

During database failover:

1. Stop writes that cannot be confirmed.
2. Detect the database primary node status.
3. Perform or wait for a controlled Failover.
4. Re-establish connections.
5. Check the current Schema.
6. Check transaction and task states.
7. Perform Reconciliation.
8. Recover the Scheduler.
9. Re-enter READY.

All clients must connect through a stable Database Endpoint and should not be permanently bound to a specific Primary IP.

### 13.5 Schema Migration

Database migrations MUST adopt Expand-and-Contract.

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

Migration must:

- Have a unique Version.
- Support dependencies.
- Allow execution status to be inspected.
- Have a backup and restore strategy.
- Have a clear compatibility window.
- Avoid irreversible changes occurring at the same time as application upgrades.

### 13.6 Database Backup

At least support:

- Full Backup.
- WAL Archiving.
- Point-in-Time Recovery.
- Backup Verification.
- Restore Testing.

Backups must be encrypted and stored in an independent failure domain.

### 13.7 Database Recovery

After restoring the database, the following must be executed:

1. Schema Compatibility Check.
2. Event Log Integrity Check.
3. Runtime Lease Reconciliation.
4. Task Ownership Reconciliation.
5. Execution Session Reconciliation.
6. Checkpoint Validation.
7. Memory Index Consistency Check.
8. Artifact Reference Validation.
9. Scheduler Recovery.

---

## 14. Agent Runtime Recovery

### 14.1 Recovery Principles

Agent Run recovery must follow RFC-0007 (Run lifecycle), RFC-0015 (persistence storage primitives), and RFC-0028 (execution recovery semantics); RFC-0009 Agent Runtime/Context consumes recovery results. RFC-0018 integrates it into the deployment/fault-handling process.

This RFC is responsible for integrating it into the deployment fault-handling process.

### 14.2 Recovery Scenarios

| Failure | Recovery |
|---|---|
| SBCL Process Crash | Restart Image + Recover Runtime instance |
| Host Failure | Start Runtime instance on Another Node |
| Database Disconnect | Pause Persistence-dependent Work |
| Worker Crash | Reconcile Execution Session |
| Model Provider Failure | Retry or Failover Provider |
| Tool Timeout | Check Idempotency and Side Effects |
| Scheduler Crash | Recover Task Claims |
| Network Partition | Lease Expiration + Fencing |
| Artifact Storage Failure | Retry or Mark Dependency Degraded |
| Plugin Initialization Failure | Disable or Roll Back Plugin |

### 14.3 Recovery Integration

RFC-0028 owns Recovery Manager semantics, Recovery Plan/Operation/Lifecycle, checkpoint selection/restoration, and resumption. RFC-0018 defines only an operational integration adapter that connects host Runtime instance orchestration, persistence candidate queries/lease fencing, and scheduler/worker recovery services.

```lisp
(defclass recovery-integration ()
  ((id
    :initarg :id
    :reader recovery-integration-id)

   (runtime-instance-id
    :initarg :runtime-instance-id
    :reader recovery-runtime-instance-id)

   (persistence-service
    :initarg :persistence-service
    :reader recovery-persistence-service)

   (recovery-service
    :initarg :recovery-service
    :reader recovery-service)

   (scheduler
    :initarg :scheduler
    :reader recovery-scheduler)

   (policies
    :initarg :policies
    :initform nil
    :accessor recovery-policies)

   (status
    :initform :idle
    :accessor recovery-integration-status)))
```

Conceptual integration functions delegate to RFC-0028 recovery services and public host/scheduler/persistence protocols:

```lisp
(defgeneric inspect-recovery-state (integration))

(defgeneric recover-runtime-instance (integration runtime-instance-id))

(defgeneric recover-task (integration task-id))

(defgeneric recover-agent-run (integration run-id))

(defgeneric reconcile-execution-session (integration execution-id))

(defgeneric recover-worker (integration worker-id))

(defgeneric recovery-health (integration))
```

### 14.4 Recovery Decision

The Recovery Manager must distinguish:

- `:safe-to-resume`
- `:safe-to-retry`
- `:requires-reconciliation`
- `:requires-manual-intervention`
- `:terminal-failure`

The fact that a Task Lease has expired is not sufficient to conclude that the execution operation did not occur.

### 14.5 Recovery Ordering

Recommended order:

```text
Database Available
       |
       v
Validate Schema
       |
       v
Recover Runtime Instance Ownership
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

Configuration MUST be separated from the Image Artifact.

Configuration sources may include:

- Environment Variables.
- Configuration Files.
- Database Configuration.
- Secret Manager.
- Runtime Configuration Service.

Configuration must have a clear precedence and Schema.

### 15.2 Configuration Categories

| Category | Example |
|---|---|
| Static | Port, Listen Address |
| Runtime | Scheduler Interval, Concurrency |
| Provider | Model Provider Endpoint |
| Security | Execution Policy, Network Policy |
| Database | Pool Size, Timeout |
| Worker | Capacity, Worker Selection |
| Observability | Sampling, Retention |
| Feature Flags | Enable/Disable Features |

### 15.3 Configuration Version

Every Runtime MUST record its current Configuration Version and effective
plugin composition (plugin IDs, versions, service providers, and contract
versions). Configuration is layered through profiles using canonical RFC-0005
`:configuration` (runtime selection/safety keys), `:bundles`, and `:plugins`
sections with optional `:extends`/`:patches`/`:governance`; flat composition
fields are not part of the profile schema, and profiles compose capabilities
only through plugin rows/bundles and service contracts.

Configuration updates should:

1. Parse the new configuration.
2. Validate the Schema.
3. Check dependencies.
4. Check security policies.
5. Generate a new version.
6. Prepare the update.
7. Atomically switch the configuration reference.
8. Verify the running state.
9. Restore the old configuration on failure.

### 15.4 Hot Reload

Configuration hot reload follows RFC-0025 controlled runtime-change rules and RFC-0005 configuration validation.

The following configurations SHOULD support hot reload:

- Logging Level.
- Sampling Policy.
- Worker Scheduling Weight.
- Model Routing.
- Non-Critical Feature Flags.

The following configurations require stricter update controls:

- Security Policy.
- Capability Policy.
- Secret Reference.
- Execution Profile.
- Database Connection.
- Network Egress Policy.

Security approvals must not be bypassed during configuration changes.

---

## 16. Secret and Credential Operations

### 16.1 Secret Management

Production environments MUST use a Secret Manager or an equivalent security mechanism.

Secrets must not:

- Be written to Git.
- Be written to ordinary configuration files.
- Be stored in Trace Payloads.
- Be output to Logs.
- Be placed in Agent Context.
- Be placed in unnecessary Process Arguments.

### 16.2 Secret Rotation

Secret Rotation process:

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

Unnecessary service interruptions during the switchover must be avoided.

### 16.3 Credential Scope

Each Runtime, Worker, and Plugin should use least-privilege Credentials.

Credentials for different environments must be isolated:

- Development.
- Staging.
- Production.

### 16.4 Secret Exposure Response

When a Secret leak is discovered:

1. Immediately restrict access.
2. Revoke or rotate the credential.
3. Identify the scope of impact.
4. Query associated Traces and Audit Records.
5. Check external usage records.
6. Record an Incident.
7. Verify that the old credential is invalid.

---

## 17. Resource and Capacity Management

### 17.1 Resource Categories

The system MUST manage:

- CPU.
- Memory.
- Disk.
- Network.
- Database Connections.
- Worker Slots.
- Agent Concurrency.
- Model Provider Rate Limits.
- GPU Resources.
- Artifact Storage.

### 17.2 Resource Manager

The Resource Manager MUST provide:

- Resource Discovery.
- Resource Reservation.
- Resource Allocation.
- Resource Release.
- Resource Monitoring.
- Resource Limit Enforcement.

### 17.3 Concurrency Limits

It is recommended to set concurrency limits at different levels:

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

Concurrency limits at each level must not bypass one another.

### 17.4 Backpressure

The system MUST apply Backpressure when resources are insufficient.

For example:

- Pause new Task Dispatch.
- Limit Agent Run concurrency.
- Lower the priority of non-critical tasks.
- Limit high-cost Model Requests.
- Place tasks in a persistent queue.
- Return an explicit capacity error.

Threads, coroutines, processes, or Workers must not be created without limit.

### 17.5 Capacity Metrics

At least monitor:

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

Autoscaling SHOULD be based on the actual workload.

It may use:

- Queue Depth.
- Queue Waiting Time.
- Active Worker Sessions.
- CPU Usage.
- Memory Usage.
- Task Duration.
- Provider Rate Limits.

Before scaling out, it must be verified whether the database and external Providers can withstand the increased concurrency.

The Agent Runtime must not be scaled out based solely on CPU usage.

---

## 18. Disaster Recovery

### 18.1 DR Objectives

The system must define:

- RPO: Recovery Point Objective.
- RTO: Recovery Time Objective.

RPO represents the acceptable data loss window.

RTO represents the acceptable recovery time.

These objectives must be configured according to the deployment environment and business criticality; a default number must not be treated as a guarantee for all systems.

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

Disaster recovery process:

1. Declare the Primary Region unavailable.
2. Verify DR data integrity.
3. Confirm the database recovery point.
4. Activate the DR Database.
5. Start the DR Lisp Image.
6. Verify Image and Schema compatibility.
7. Restore Runtime Leases.
8. Check incomplete Tasks.
9. Reconcile Execution Sessions.
10. Recover the Worker Pool.
11. Verify Artifact Access.
12. Verify Model Provider Access.
13. Run Smoke Tests.
14. Open traffic.
15. Monitor SLOs after recovery.

### 18.5 Split-Brain Prevention

The Primary and DR Regions must not simultaneously accept writes for the same business partition.

DR activation must include:

- Ownership Transfer.
- Fencing Epoch updates.
- Database Primary Confirmation.
- Old Region Write Isolation.
- Traffic Routing Update.

Primary/standby switchover must not be implemented solely by modifying DNS.

### 18.6 DR Drills

Production systems SHOULD periodically conduct:

- Process Restart Drill.
- Host Failure Drill.
- Database Restore Drill.
- Worker Failure Drill.
- Runtime Failover Drill.
- Full DR Drill.

Each drill must record:

- Actual RTO.
- Actual RPO.
- Data integrity.
- Number of unrecovered tasks.
- Number of tasks requiring manual handling.
- Failure causes.
- Improvement actions.

---

## 19. Security Operations

### 19.1 Operational Security

Operational privileges themselves must be governed by RFC-0012.

The system SHOULD adopt:

- Role-Based Access Control.
- Capability-Based Authorization.
- mTLS.
- Short-Lived Credentials.
- Admin Audit Log.
- Environment Isolation.
- Network Segmentation.

### 19.2 Administrative Operations

The following operations must be authorized:

- Runtime Start/Stop.
- Runtime Migration.
- Worker Quarantine.
- Plugin Enable/Disable.
- Definition Activation.
- Database Migration.
- Secret Rotation.
- Replay Execution.
- Trace Content Access.
- DR Activation.
- Security Policy Update.

### 19.3 Management API

The Management API must not expose arbitrary Lisp `EVAL`.

Remote management must use explicit operation interfaces.

For example:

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

All operations must:

- Authenticate.
- Authorize.
- Record an Audit Event.
- Have a Correlation ID.
- Support idempotency or explicitly state non-idempotent semantics.

### 19.4 Production REPL

The production REPL follows RFC-0016.

Requirements:

- Disable public remote REPL by default.
- Use SSH, mTLS, or a secure management channel for administrative access.
- Use controlled Packages.
- Restrict dynamic code execution.
- Record sensitive administrative operations.
- Do not provide arbitrary EVAL capability to ordinary Agents.

---

## 20. Observability and SLO

### 20.1 Observability Integration

RFC-0017 provides unified Logs, Metrics, Traces, and Evaluation.

RFC-0018 defines the operational metrics required for production deployment.

Must monitor:

- Image Startup Duration.
- Runtime Readiness.
- Runtime Lease Expiration.
- Scheduler Lag.
- Queue Depth.
- Agent Run Success Rate.
- Agent Run Recovery Rate.
- Worker Availability.
- Database Availability.
- Model Provider Availability.
- Execution Failure Rate.
- Telemetry Export Failure.
- Cost per Run.
- Agent Quality Regression.

### 20.2 Service Level Indicators

Recommended SLIs:

| SLI | Description |
|---|---|
| API Availability | API availability rate |
| Runtime Readiness | Proportion of time the Runtime can accept tasks |
| Task Completion Rate | Proportion of tasks completed successfully |
| Task Queue Latency | Task queueing time |
| Agent Run Latency | Agent Run completion time |
| Worker Availability | Worker availability rate |
| Database Availability | Database availability rate |
| Recovery Success Rate | Recovery success rate for recoverable tasks |

### 20.3 Service Level Objectives

SLOs must be configured according to service capabilities and business tiers.

The initial production environment may use the following example targets for trial operation:

| SLO | Initial Target |
|---|---:|
| API Availability | 99.5% |
| Runtime Readiness | 99.5% |
| Task Dispatch Success | 99.9% |
| Worker Availability | 99.0% |
| Database Availability | 99.9% |
| Telemetry Delivery | 99.0% |
| Recoverable Task Recovery | 99.0% |

These are design starting points, not availability commitments for any deployment environment.

### 20.4 Error Budget

The system SHOULD support Error Budgets.

When service consumption exceeds the preset Error Budget:

- Pause unnecessary higher-risk deployments.
- Prioritize fixing stability issues.
- Reduce non-essential feature updates.
- Increase regression testing.
- Review resource and capacity bottlenecks.

### 20.5 Alerting

Alert severity levels:

- `P0`: Data corruption, major security incidents, complete unavailability of core services.
- `P1`: Severe damage to core business.
- `P2`: Partial feature unavailability or significant performance degradation.
- `P3`: Non-critical issues or capacity warnings.

Alerts must be associated with:

- Service.
- Environment.
- Runtime.
- Trace.
- Incident.
- Runbook.

---

## 21. Operational Procedures and Runbooks

The system MUST provide Runbooks for common failures.

### 21.1 Runtime Crash

Processing steps:

1. Confirm the Process Exit Reason.
2. Check recent Traces and Error Logs.
3. Check Database Connectivity.
4. Have the Supervisor restart the Image.
5. Execute Runtime Bootstrap.
6. Recover the Lease.
7. Check Agent Runs.
8. Reconcile Worker Session.
9. Recover the Scheduler.
10. Verify Readiness.

### 21.2 Database Failure

Processing steps:

1. Confirm the scope of the database failure.
2. Pause new persistent tasks.
3. Check the current Primary.
4. Check Replication Lag.
5. Perform Failover or Restore.
6. Verify the Schema.
7. Check transactions and the Outbox.
8. Recover the Runtime.
9. Recover the Scheduler.
10. Check data consistency.

### 21.3 Worker Failure

Processing steps:

1. Mark the Worker Unavailable.
2. Stop dispatching new tasks to the Worker.
3. Query Active Execution Sessions.
4. Confirm whether the task is still executing.
5. Identify unknown side effects.
6. Perform Reconciliation.
7. Rebuild the Worker.
8. Verify the new Worker Capability.
9. Resume task scheduling.

### 21.4 Deployment Failure

Processing steps:

1. Stop increasing traffic.
2. Preserve diagnostic information for the failed version.
3. Check the database migration status.
4. Check Definition and Plugin Compatibility.
5. Check Active Runs.
6. Determine whether safe Rollback is possible.
7. Perform Rollback or manual recovery.
8. Re-run Smoke Tests.
9. Restore traffic.
10. Generate an Incident Report.

### 21.5 Incident Management

Every P0/P1 Incident MUST create an Incident Record.

Record:

- Incident ID.
- Severity.
- Start Time.
- Detection Time.
- Affected Services.
- Affected Runtime.
- Affected Tasks.
- Customer Impact.
- Root Cause.
- Recovery Actions.
- Data Loss.
- Follow-up Actions.

---

## 22. CLOS API and Operational Model

### 22.1 Core Classes

Recommended additions:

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

Recommended definitions:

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

The system SHOULD provide a unified CLI:

```text
lh
```

The CLI is used for:

- Image management.
- Runtime management.
- Worker management.
- Deployment.
- Recovery.
- Database Operations.
- Plugin management.
- Definition management.
- Observability.
- Evaluation.
- Security Audit.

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

The CLI must call the unified Management API and must not bypass the bootstrap
host/kernel service contracts or the Security Manager on the command line.

### 23.3 REPL Integration

The REPL SHOULD provide:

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

The REPL is an interactive management entry point and should not be the only operations entry point in production.

---

## 24. Testing and Validation

### 24.1 Deployment Tests

Must test:

- Image Build.
- Image Manifest Validation.
- Image Startup.
- Runtime Initialization.
- Plugin Compatibility.
- Schema Compatibility.
- Health Check.
- Graceful Shutdown.
- Deployment Rollback.

### 24.2 HA Tests

Must test:

1. Runtime Node Crash.
2. Runtime Lease Expiration.
3. Fencing Token Rejection.
4. Database Primary Failover.
5. Scheduler Crash.
6. Worker Crash.
7. Network Partition.
8. Duplicate Task Dispatch.
9. Blue-Green Traffic Switch.
10. Canary Rollback.

### 24.3 Recovery Tests

Must verify:

- Agent Run Checkpoint Recovery.
- Task Claim Recovery.
- Execution Session Reconciliation.
- Worker Replacement.
- Runtime Ownership Transfer.
- Database PITR.
- Artifact Restore.
- Definition Version Compatibility.

### 24.4 Chaos Testing

Production-grade deployments SHOULD periodically perform Chaos Testing.

May simulate:

- Process Kill.
- Host Reboot.
- Network Latency.
- Network Partition.
- Database Failover.
- Worker Crash.
- Disk Full.
- Memory Pressure.
- Provider Timeout.
- Telemetry Backend Failure.

Tests must be conducted in an isolated environment and must not inject uncontrolled faults directly into production data or irreversible operations.

### 24.5 Acceptance Criteria

Once RFC-0018 is complete, at least the following must be satisfied:

1. The Lisp Image can be generated through a reproducible build process.
2. Image Artifacts have versions, Hashes, and Manifests.
3. The Image validates database Schema compatibility at startup.
4. Runtime instance lifecycle is orchestrated independently by the bootstrap/application host (future `ailh-operations` coordination) without changing the Kernel.
5. Multiple Runtime instances/processes can share persistent state.
6. Runtime Lease/Fencing through `ailh-operations`/`ailh-persistence` services can prevent duplicate Ownership.
7. Fencing Token can reject write operations from an old Owner.
8. The Scheduler plugin can recover tasks under RFC-0028 semantics after a host-managed Runtime instance restart.
9. Task Dispatch supports idempotent handling.
10. Workers can be registered and deployed independently.
11. Worker Heartbeat can detect failures.
12. Workers support Draining.
13. Reconciliation can be performed after a Worker failure.
14. Health Checks distinguish Liveness and Readiness.
15. The Runtime supports Graceful Shutdown.
16. Blue-Green Deployment is supported.
17. Deployment Verification is supported.
18. Rollback is supported.
19. Database migrations support Expand-and-Contract.
20. The database supports backup and restore testing.
21. Agent Runs can recover from persisted Checkpoints.
22. Uncertain external side effects are not automatically re-executed.
23. Secret Rotation is supported.
24. Resource limits and Backpressure are supported.
25. Capacity monitoring is supported.
26. Disaster Recovery procedures are supported.
27. RTO/RPO objective definitions are supported.
28. Split-Brain Prevention is supported.
29. Operational actions have authorization and audit records.
30. Traces, Metrics, and Logs integrate with RFC-0017.
31. Agent Quality Regression can participate in deployment decisions.
32. The production REPL does not expose unauthorized arbitrary EVAL.
33. Every critical failure has a corresponding Runbook.
34. The system can verify core recovery paths through automated tests.
35. Kernel exposes no Runtime Manager, runtime instance create/start/stop/dispose, runtime lease/fencing, worker-registry, or scheduler-recovery APIs.

---

## 25. Implementation Roadmap

It is recommended to implement in seven phases.

### Phase 1: Production Single Node

Implement:

- SBCL Image Build.
- Build Manifest.
- systemd Process Supervision.
- PostgreSQL Connection Manager.
- Host-orchestrated Runtime Instance Lifecycle.
- Health Checks.
- Structured Logging.
- Graceful Shutdown.

Objective: Move from the development environment to a continuously running single-node production environment.

### Phase 2: Persistence and Recovery

Implement:

- Runtime Instance Recovery.
- Task Recovery.
- Checkpoint Recovery.
- Database Backup.
- Database Restore.
- Schema Migration.
- Operations-coordinated Scheduler Recovery.

Objective: Safely recover tasks after process restarts.

### Phase 3: Separated Worker Pool

Implement:

- Worker Registry.
- Worker Heartbeat.
- Worker Capability Discovery.
- Worker Draining.
- Worker Quarantine.
- Worker Replacement.
- Execution Reconciliation.

Objective: Independently deploy and scale execution environments.

### Phase 4: Multi-Node Runtime

Implement:

- Operations/Persistence Runtime Lease.
- Fencing Token.
- Task Claiming.
- Multi-Node Scheduler.
- Runtime Ownership Transfer.
- Duplicate Dispatch Handling.

Objective: Run multiple Runtime nodes cooperatively.

### Phase 5: Deployment Automation

Implement:

- Build Pipeline.
- Artifact Signing.
- Release Manifest.
- Blue-Green Deployment.
- Rolling Deployment.
- Canary Deployment.
- Automated Rollback.

Objective: Support repeatable releases and upgrades.

### Phase 6: High Availability and DR

Implement:

- PostgreSQL HA.
- Runtime HA.
- Worker HA.
- PITR.
- Backup Verification.
- DR Region.
- DR Drill.
- SLO and Error Budget.

Objective: Meet the high availability and disaster recovery requirements of production environments.

### Phase 7: Advanced Operations

Implement:

- Autoscaling.
- Advanced Capacity Planning.
- Chaos Testing.
- Advanced Incident Management.
- Automated Quality Gate.
- Multi-Region Operations.
- Advanced Cost Optimization.

Objective: Establish a complete production operations system.

---

## 26. Integration with Previous RFCs

| RFC | RFC-0018 Integration |
|---|---|
| RFC-0001 | Image, Runtime instance, Kernel, Plugin, and host lifecycle relationship |
| RFC-0002 | Kernel mechanisms and kernel start/stop only; no Runtime Manager, lease, scheduler, or worker-registry primitives |
| RFC-0006 | Model Provider Failover, Rate Limit, and Gateway Health |
| RFC-0007 | Agent Run lifecycle and Run Manager; recovery boundary consumes RFC-0028 |
| RFC-0008 | Plugin Packaging/Plugin Manager, Version, Compatibility; lifecycle semantics RFC-0003 |
| RFC-0011 | Multi-Agent Task Ownership and Coordination |
| RFC-0012 | Worker Isolation, Security Policy, and Execution Reconciliation |
| RFC-0013 | Memory Persistence, Index Recovery, and Data Consistency |
| RFC-0014 | Definition Version, Activation, and Rollback |
| RFC-0015 | Event Log, Outbox, Checkpoint storage primitives, and Idempotency; recovery semantics owned by RFC-0028 |
| RFC-0025 | Image Lifecycle, Live Programming, Runtime Introspection, and Controlled Updates |
| RFC-0016 | Development Environment, Development Sessions, and Production REPL |
| RFC-0017 | Logs, Metrics, Traces, Evaluation, SLO, and Regression Detection |

---

## 27. Final Architecture Decisions

RFC-0018 establishes the following final architecture principles:

### 27.1 Lisp Image Is Replaceable

The Lisp Image is a runtime environment, not the sole storage location for business state.

The Image can be restarted, upgraded, replaced, and migrated.

### 27.2 Runtime Instance Ownership Must Be Explicit

In a multi-node environment, Runtime instances must maintain unique ownership through Leases and Fencing coordinated by `ailh-operations`/`ailh-persistence` services. Runtime instance lifecycle is host orchestration, not a Kernel component; Kernel exposes no Runtime Manager or lease/scheduler/worker-registry primitives (ADR D48).

### 27.3 Workers Are Independent Failure Domains

Workers must be able to register, scale, isolate, upgrade, and be replaced independently.

A Worker Crash should not directly crash the entire AILisp Harness.

### 27.4 Durable Persistence Is the Authority

The configured durable persistence backend (PostgreSQL initially) is responsible for core persistent facts through persistence protocols; the Event Bus is not a durable event source, and durable events are provided by event-store/outbox plugin services.

Database backups, WAL, PITR, and recovery drills are essential capabilities of a production system.

### 27.5 Recovery Is a First-Class Operation

Recovery is not simply restarting a process.

It must check:

- Runtime Ownership.
- Task State.
- Agent Checkpoint.
- Execution Session.
- External Side Effects.
- Persistence Consistency.

### 27.6 Deployment Is a Controlled State Transition

A release is not simply replacing binary files.

A release must include:

- Artifact Validation.
- Compatibility Validation.
- Database Migration.
- Runtime Activation.

- Health Verification.
- Quality Evaluation.
- Rollback Strategy.

### 27.7 High Availability Must Include Data and Execution

Only having a highly available Runtime process is not enough.

The system must simultaneously consider:

- Database.
- Worker.
- Scheduler.
- Artifact Storage.
- Runtime Lease.
- External Execution.
- Recovery Manager.

### 27.8 Observability and Quality Are Operational Signals

Deployment decisions must not look only at whether the Process is alive.

Attention must also be paid to:

- Agent Quality.
- Task Completion.
- Cost.
- Latency.
- Security.
- Recovery.
- Dependency Health.

### 27.9 Start Simple, Scale by Evidence

Initially adopt:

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

Then evolve according to actual needs:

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

Do not introduce full microservices, a complex service mesh, or distributed messaging infrastructure prematurely during the single-node phase.

### 27.10 Runtime Instance Composition Is All-Plugin

Every deployed Runtime instance boots through the capability-free bootstrap host, which
resolves the profile plugin tree and starts built-in core plugins and extension
plugins through kernel service contracts. Bootstrap host, kernel, platform,
foundation, protocol libraries, and ACP/SDK/control mode adapters are
non-plugin infrastructure; deployment paths resolve capabilities through service
contracts rather than constructing replaceable implementations directly.

---

## 28. Conclusion

RFC-0018 advances the AILisp Harness architecture from a Runtime and Agent Framework to a complete Production System.

The entire system forms the following closed loop:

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

The final architecture can be summarized as:

- **Lisp Image**: A long-running Lisp environment/build artifact (RFC-0025).
- **Runtime instance**: One host-orchestrated composition execution (one Kernel instance + one active plugin tree) inside a Lisp Image/process; managed by the bootstrap/application host (future `ailh-operations` coordination), not a Kernel Runtime Manager.
- **Kernel**: Capability-free mechanisms with single-Kernel start/stop only; no Runtime Manager, lease, scheduler, or worker-registry primitives.
- **Persistence Backend (PostgreSQL default provider)**: The persistent facts and recovery basis through persistence protocols; replaceable and not a Kernel dependency.
- **Worker**: Independently isolated execution resources.
- **Scheduler**: Persistent task scheduling and coordination plugin.
- **Recovery Manager**: RFC-0028 execution recovery semantics and side-effect coordination.
- **Deployment Controller**: Release, upgrade, and rollback.
- **Observability**: Observable infrastructure for the execution process, cost, and quality.
- **Security Manager**: The security boundary across Runtime instances, Workers, and administrative operations.

**Final objective: Build a Lisp-native Agent Platform centered on Common Lisp that is capable of long-term operation, interactive development, dynamic upgrades, fault recovery, horizontal scaling, and production-grade operations.**
