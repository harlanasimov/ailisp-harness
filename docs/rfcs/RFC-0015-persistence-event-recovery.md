# RFC-0015: Persistence and Event Sourcing Substrate

| Field | Value |
| --- | --- |
| RFC | 0015 |
| Title | Persistence and Event Sourcing Substrate |
| Status | Accepted |
| Implementation | Refactored |
| Category | Persistence / Event Sourcing |
| Version | 0.1.0 |
| Depends On | RFC-0002, RFC-0003, RFC-0004, RFC-0005, RFC-0008 |
| Related RFCs | RFC-0001, RFC-0006, RFC-0007, RFC-0009, RFC-0010, RFC-0011, RFC-0012, RFC-0013, RFC-0014, RFC-0016, RFC-0018, RFC-0021, RFC-0023, RFC-0024, RFC-0025, RFC-0028 |
| Target Runtime | Common Lisp / SBCL |
| Persistence | PostgreSQL (replaceable provider; not a Kernel dependency) |
| Created | 2026-12-22 |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition |

---

## 1. Abstract

This document defines the persistence substrate, event recording, consistency control, checkpoint storage primitives, and runtime reconstruction data of AILisp Harness.

Harness is a long-running Agent Runtime. An Agent Run may last minutes, hours, or even days, and involves multiple Tasks, Model Requests, Tool Executions, Workflows, Memory operations, and external Execution Backends.

A Lisp Image may stop running due to process crashes, host restarts, database connection interruptions, Plugin updates, Runtime upgrades, or manual maintenance. Therefore, the system must not treat CLOS objects, dynamic variables, thread state, and the in-memory Event Bus inside a Lisp Image as a reliable foundation for persistence.

**Scope boundary (ADR D44):** RFC-0015 owns only the persistence substrate: Repository, Codec, Event Log, transactional Outbox/Inbox, idempotency records, runtime epoch/lease fencing, checkpoint payload/metadata storage, Definition Snapshot storage, and recovery-support queries. Execution checkpoint scope, undo/compensation, execution journal semantics, Recovery Plan/Operation/Lifecycle/Decision, and resumption are owned by RFC-0028, which consumes these persistence primitives. RFC-0015 MUST NOT define a second Recovery Manager or competing recovery lifecycle.

This RFC establishes the following infrastructure:

1. **Persistent State:** Persistence of runtime state such as Agent Definitions/Context references, Runs, Steps, Tasks, Sessions, Workspaces, Artifacts, and Workflows.
2. **Event Log:** Immutable, auditable, and ordered event records.
3. **Transactional Consistency:** Consistency between state changes, event records, and outbox records.
4. **Checkpoint Storage Primitive:** Versioned, integrity-verifiable checkpoint payload/metadata storage and atomic metadata commit; semantic checkpointing belongs to RFC-0028.
5. **Definition Snapshot:** Immutable execution versions of Definitions such as Agents, Tools, Workflows, and Policies.
6. **Runtime Lease and Recovery Support:** Runtime epoch/lease fencing, incomplete-execution candidate queries, event replay storage primitives, and reconciliation records consumed by RFC-0028.
7. **Idempotency:** Control over duplicate requests, duplicate events, and duplicate delivery.
8. **Reconciliation Storage:** Persistence of unknown/indeterminate external execution outcomes and reconciliation state; reconciliation decisions belong to RFC-0028 and RFC-0012.

Core design principle:

> The persistence service's configured durable backend (PostgreSQL as the initial default provider) stores authoritative persistent state through persistence protocols; the Event Log stores committed facts; the Checkpoint Store stores versioned checkpoint payloads and metadata; RFC-0028 owns checkpoint selection, undo, and recovery semantics; the in-memory Event Bus is not a durable event source—durable events are provided by the event-store/outbox plugin services; the Lisp Image is merely a rebuildable runtime environment.

This RFC does not require the entire system to fully adopt Event Sourcing; instead, it adopts a hybrid persistence model of **Relational State + Append-only Event Log + Transactional Outbox + Checkpoint Storage**.

---

## 2. Goals

### 2.1 Goals

The system MUST support:

- Persistence, state transitions, and durable records for Agent Runs, Steps, Tasks, and Tool Execution references, plus RFC-0009/0010 references.
- Reliable writes, ordered queries, bounded reads, and schema-versioned upcasting hooks for the Event Log.
- Separation of responsibilities between the Event Bus and the Event Log.
- Transactional consistency between State Mutation, Event Log append, and Outbox insert.
- Transactional Outbox / Inbox primitives with duplicate-safe persistence semantics.
- Checkpoint storage primitives: versioned payload/metadata persistence, payload hash/reference integrity, atomic metadata commit, invalidation markers, and retention hooks.
- Version pinning and content addressing of Definition Snapshots.
- Idempotency records for requests, events, and operations.
- Persistence of uncertain external execution outcomes as reconciliation-required records.
- Runtime epoch and lease fencing records that prevent stale owners from committing authoritative changes.
- Indexed candidate queries and ordered event reads for RFC-0028 recovery semantics.
- Concurrency control when multiple Agents share a Runtime.
- Database migration, Schema Versioning, and Runtime Version Compatibility.

### 2.2 Non-Goals

This RFC is not responsible for:

- Defining checkpoint scope, checkpoint frequency, checkpoint selection, restore semantics, undo/compensation, Recovery Plan/Operation/Recovery Lifecycle, recovery decisions, or execution resumption (RFC-0028).
- Defining a Recovery Manager or a competing recovery state machine (RFC-0028).
- Redefining the complete execution loop of the Agent Runtime (RFC-0007/RFC-0009).
- Redefining Multi-Agent Orchestration (RFC-0011) or Task scheduling policy (RFC-0010/RFC-0011).
- Redefining Tool Security and Execution Isolation (RFC-0012).
- Redefining Memory Retrieval and the Knowledge Graph (RFC-0013).
- Redefining the Definition DSL and Live Programming (RFC-0014, RFC-0025).
- Defining Lisp Image lifecycle, live programming, or runtime introspection (RFC-0025).
- Defining Development Environment or REPL workflow semantics (RFC-0016).
- Providing distributed transactions across multiple independent databases.
- Providing strict Exactly-once external execution guarantees.
- Forcing all database entities to use Event Sourcing.
- Introducing Kafka, Pulsar, Cassandra, or a standalone distributed Event Store in the initial phase.

---

## 3. Architecture

Persistence and recovery capabilities are provided through the built-in
`:core/session` and `:core/persistence` core plugins and the protected
session-persistence/persistence contracts, with concrete backends as provider
plugins (`:provider/session-*`, `:provider/persistence-*`). The bootstrap host
resolves canonical RFC-0005 profile `:configuration`/`:bundles`/`:plugins`
sections, boots the service-driven plugin tree, and records the effective
plugin composition in session metadata;
replay, fork, export, and import validate or migrate that recorded composition
(RFC-0008). The diagram and packages below are logical service
domains and implementation substrate, not fixed composition-root wiring.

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
      Persistence Backend (PostgreSQL default)
                        |
        +---------------+----------------+
        |               |                |
   Checkpoint       Definition       Recovery Support
     Store           Snapshot          (leases/queries)
        |               |                |
        +---------------+----------------+
                        |
               Runtime Reconstruction
        (semantic recovery decisions: RFC-0028)
```

### 3.2 Persistence Layers

The system is divided into six logical layers:

| Layer | Responsibility |
|---|---|
| State Store | Stores the current authoritative business state |
| Event Store | Stores immutable events |
| Outbox / Inbox | Reliable event delivery and deduplication |
| Checkpoint Store | Stores execution recovery snapshots |
| Definition Store | Stores immutable Definition Versions |
| Recovery Support Store | Stores runtime epochs, leases, checkpoint metadata, and reconciliation records consumed by RFC-0028 |

All logical layers initially use the same persistence backend instance (PostgreSQL as the default provider), but they MUST be accessed through independent Repository and Service protocols. Domain and capability modules depend only on persistence protocols and MUST NOT connect to PostgreSQL directly.

### 3.3 Source of Truth

Different data types have different authoritative sources:

| Data | Source of Truth |
|---|---|
| Current Agent Run state | Agent Run State Table |
| Current Task state | Task State Table |
| Current Agent Step state | Corresponding State Table |
| Committed business events | Event Log |
| Events not yet delivered | Outbox |
| Consumer processing records | Inbox |
| Recoverable execution snapshots | Checkpoint Store |
| Definition Version | Definition Store |
| True external execution outcomes | Execution Backend / External System |
| Memory Records | RFC-0013 Memory Store |

The Event Log records committed facts, but this does not mean that every business table must be rebuilt through event replay.

### 3.4 Consistency Model

The initial system adopts:

- Persistence Backend Transactional Consistency (PostgreSQL default provider).
- ACID Transactions.
- Optimistic Concurrency Control.
- Append-only Event Log.
- At-least-once Event Delivery.
- Idempotent Event Handlers.
- Explicit Recovery and Reconciliation.

Exactly-once Execution across external systems is not promised.

---

## 4. Core Persistence Model

### 4.1 Persistent Object Identity

All persisted entities MUST use stable IDs.

Recommended:

- UUIDv7: IDs for primary business entities.
- UUID: IDs for Capabilities, Requests, Correlations, and so on.
- Content Hash: Definition Snapshots and large immutable Artifacts.
- Monotonic Sequence: Event Ordering and Entity Versioning.

Relying on Lisp Object Addresses, CLOS Object Identity, or thread-local variables as persistent identity is not allowed.

### 4.2 Persistent Entity

Define a common CLOS abstraction:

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

All business objects that need persistence SHOULD have a stable Serialization Contract.

The internal memory layout of arbitrary CLOS Objects must not be used directly as a long-term database format.

### 4.3 Core Persistent Entities

At minimum, the following must be persisted:

- Runtime Instance / Runtime Epoch
- Agent Definition Reference (immutable Definition/version snapshot; RFC-0009)
- Agent Run (RFC-0007)
- Agent Step (RFC-0007)
- Task, Session, Workspace, Artifact references (RFC-0010)
- Workflow Run / Workflow Step (RFC-0021)
- Handoff (RFC-0009)
- Tool Invocation
- Execution Request
- Execution Session Reference
- Event
- Checkpoint (storage primitive; semantics RFC-0028)
- Definition Snapshot
- Recovery Attempt
- Idempotency Record

Agent Definition/Context objects (RFC-0009), Run/Step objects (RFC-0007),
Task/Session/Workspace/Artifact objects (RFC-0010), and Workflow objects
(RFC-0021) use stable IDs and persistence protocols; there is no persistent
mutable instance or separate Turn entity in the target model.

---

## 5. Persistence Schema (Default Provider Example)

### 5.1 General Requirements

The persistence backend is selected through the persistence service; PostgreSQL is the initial default provider and is not a Kernel dependency. Domain and capability modules depend only on persistence protocols and MUST NOT connect to a database directly.

The SQL layout below is an illustrative default-provider schema; logical persistence contracts are provider-neutral. Table names use `snake_case`, primary keys uniformly use `id`, and time fields are provider-mapped timestamp types (`timestamptz` in the PostgreSQL default provider).

All important state tables SHOULD contain:

- `id`
- `version`
- `created_at`
- `updated_at`

JSONB is used for extended attributes, structured Metadata, and versioned Payloads, and should not be used to replace all relational fields.

### 5.2 Runtime Tables

#### runtime_instances

Records the logical identity and running Epoch of the Runtime.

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

`epoch` represents one Runtime startup cycle.

When the Runtime restarts, it generates a new Epoch, and unfinished work from the old Epoch is exposed to the RFC-0028 Recovery Manager through persistence queries.

The same logical Runtime can persist across multiple Lisp Image lifecycles.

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

Lease is used to identify Runtime Ownership.

Lease cannot replace Capability or Security Authorization.

### 5.3 Agent Definition, Run and Step Tables

#### agent_definitions (reference index)

The canonical Agent Definition/version content is owned by RFC-0009 and stored through RFC-0015 Definition Snapshots; this table is only an index/reference record.

```sql
CREATE TABLE agent_definitions (
    id UUID PRIMARY KEY,
    definition_id UUID NOT NULL,
    definition_version TEXT NOT NULL,
    definition_snapshot_id UUID NOT NULL,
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
    agent_definition_id UUID NOT NULL REFERENCES agent_definitions(id),
    runtime_id UUID NOT NULL REFERENCES runtime_instances(id),
    runtime_epoch BIGINT NOT NULL,

    status TEXT NOT NULL,
    current_step_id UUID,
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

An Agent Run must bind:

- Agent Definition Snapshot.
- Runtime Compatibility Version.
- Initial Security Context Reference.
- Related Task.
- Current Checkpoint.

An Agent Run must not automatically change its execution semantics because the Agent Definition is updated.

### 5.4 Agent Execution Steps

Agent execution progress is represented by Run-bound Steps (RFC-0007); there is no separate Turn entity in the target model.

#### agent_steps

```sql
CREATE TABLE agent_steps (
    id UUID PRIMARY KEY,
    run_id UUID NOT NULL REFERENCES agent_runs(id),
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
    UNIQUE(run_id, sequence_no)
);
```

Message IR uses the normalized structure defined in RFC-0006. Model/tool
invocation records reference their owning Run/Step; model calls and tool calls
remain distinct invocation records.

When a Message is persisted, its Schema Version must be stored.

For large Message Payloads, an Artifact Reference may be used instead of writing binary or large content directly into the state table.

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

Task state/lifecycle is owned by RFC-0010 (Task domain); RFC-0011 coordinates Task Graph, assignment and scheduling. Persistence enforces valid state values through repository validation.

The database must reject illegal state transitions, at least by enforcing validation at the Repository layer.

### 5.6 Workflow Tables

#### workflow_runs

Stores the Workflow Definition Snapshot, status, inputs/outputs, and execution progress.

#### workflow_steps

Stores the stable identity, execution order, dependencies, and status of Workflow Steps.

Workflow state/lifecycle is owned by RFC-0021; execution recovery semantics are owned by RFC-0028; RFC-0015 owns only durable state/event/outbox storage.

Workflow execution state cannot be kept solely in local variables or Closures of the Lisp Image.

### 5.7 Tool and Execution References

Tool Invocations and Execution Sessions must have persistent associations.

It is recommended to store:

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

Specific Execution Request and Session states follow RFC-0012.

An external Tool must not be considered unexecuted merely because the Agent Step is incomplete.

---

## 6. Event Sourcing and Event Log

### 6.1 Event Sourcing Boundary

This project adopts Hybrid Event Sourcing.

The following data uses State + Event:

- Agent Run
- Task
- Agent Step
- Agent Step
- Workflow Run
- Tool Invocation
- Execution Lifecycle
- Definition Activation
- Checkpoint storage events (semantic checkpoint lifecycle is owned by RFC-0028)
- Recovery events emitted by RFC-0028 services

The following data does not require full Event Sourcing:

- Runtime configuration
- Repository indexes
- Temporary caches
- Embedding Cache
- Derived Search Index
- Recomputable statistical data

The lifecycle and audit of Memory Records are defined by RFC-0013; this RFC only provides the common event infrastructure.

### 6.2 Event Structure

Definition:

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

Events must have:

- A globally unique `event-id`.
- An explicit `event-type`.
- `event-version`.
- Aggregate Identity.
- Aggregate Version.
- Correlation ID.
- Causation ID.
- Occurred At.
- Recorded At.
- Schema Version.
- Payload.

`occurred_at` is the time the business event occurred, and `recorded_at` is the time the database recorded it. The two must not be confused.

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

Recommended indexes:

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

The Event Log MUST use Append-only semantics.

The application layer is not allowed to UPDATE or DELETE committed events.

For database privileges, event write privileges should be separated from event read privileges.

### 6.4 Event Categories

Standard event types:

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

**Step Events**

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

Event types must be stable, and event names must not be reused arbitrarily.

### 6.5 Event Ordering

The Event Log provides ordering within an Aggregate.

Events of the same Aggregate must strictly increase according to `sequence_no`.

No global business ordering is promised across different Aggregates.

Database timestamps are not used as a strict basis for event ordering.

For the same Aggregate:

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

Sequence Numbers must be controlled through Aggregate Version updates within a transaction and unique constraints.

Generating sequence numbers outside a transaction using `MAX(sequence_no) + 1` is prohibited.

### 6.6 Event Payload Versioning

Each Event Type must have a Schema Version.

The system MUST support:

- Event Payload Validation.
- Event Schema Version.
- Upcasting.
- Backward-compatible Reader.
- Historical Event Inspection.

Event upgrades are implemented through Upcasters:

```lisp
(defgeneric upcast-event
    (event-type from-version to-version payload))
```

The original Event Log must not be overwritten by the upgrade process.

Upcasters may only transform events during read or projection.

---

## 7. Transactional State and Event Consistency

### 7.1 Core Rule

State changes and their corresponding events must be committed in the same durable persistence transaction (PostgreSQL default provider).

Incorrect approach:

```text
Update Agent Run
Commit

Publish Event
```

If the process crashes between the two steps, state and events become inconsistent.

Correct approach:

```text
BEGIN

Update Agent Run
Insert Event Log
Insert Outbox Record

COMMIT
```

Publishing to the Event Bus happens after the transaction commits and is handled by the Outbox Dispatcher.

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

The Outbox Dispatcher is responsible for:

1. Querying records pending delivery.
2. Acquiring a short-term Lease.
3. Sending events to the Event Bus.
4. Marking the delivery status.
5. Retrying with backoff on failure.
6. Entering Dead Letter status when a limit is exceeded.

Multiple Dispatchers may claim tasks concurrently using `FOR UPDATE SKIP LOCKED`.

Outbox delivery may produce duplicates.

Consumers must be idempotent.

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

Consumer processing logic:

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

The Inbox record and the consumer's business state changes must be committed in the same transaction.

If a consumer calls an external service, the Inbox alone cannot guarantee idempotency of the external call; an independent Idempotency Key and Reconciliation must be used.

### 7.4 Transaction API

Definition:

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

`commit-state-transition` is the main business entry point.

Illustration:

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

In this example, all write operations must share the same transaction connection and transaction context.

---

## 8. Optimistic Concurrency and Idempotency

### 8.1 Optimistic Concurrency

All important Aggregates MUST use Versioning.

When updating:

```sql
UPDATE agent_runs
SET status = $1,
    version = version + 1,
    updated_at = now()
WHERE id = $2
  AND version = $3;
```

If the number of updated rows is zero, a concurrency conflict occurs.

Updates from other Workers or Runtimes must not be silently overwritten.

Define Conditions:

- `concurrency-conflict`
- `aggregate-version-mismatch`
- `event-sequence-conflict`

### 8.2 Aggregate Locking

General state updates prefer Optimistic Concurrency.

For task claiming, Lease transfer, and critical state transitions, the following may be used:

- `SELECT ... FOR UPDATE`
- Conditional UPDATE
- `SKIP LOCKED`

Do not wait for model responses, execute external Tools, or perform long network requests while holding a database transaction lock.

### 8.3 Idempotency Key

The following operations MUST support Idempotency Keys:

- Agent Run Creation
- Task Creation
- Tool Invocation
- Execution Request
- External API Request
- Workflow Step Execution
- Recovery Operation

Recommended:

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

For the same Key:

- Same Request Hash: return the existing execution record or result.
- Different Request Hash: reject the request.
- Still executing: return the existing running state.
- Result unknown: enter Reconciliation; do not assume failure.

The scope of an Idempotency Key must be explicit; it is not acceptable to simply share one global Key space across the entire system.

### 8.4 Delivery Guarantees

This system provides:

| Operation | Guarantee |
|---|---|
| Durable Persistence Transaction | ACID (PostgreSQL default provider) |
| Event Log Append | Transactional |
| Outbox Delivery | At-least-once |
| Inbox Processing | Effectively-once DB mutation |
| External Tool Execution | Depends on backend and idempotency |
| External Side Effects | No universal exactly-once guarantee |

The following must be clearly distinguished:

- Event Delivered
- Event Consumed
- Handler Committed
- External Side Effect Completed

These four states must not be conflated.

---

## 9. Checkpoint Storage Primitives

### 9.1 Ownership Boundary

RFC-0028 owns execution checkpoint semantics: checkpoint scope, consistency boundaries, creation schedules/frequency, selection, validation, restore, undo/compensation, and resumption.

RFC-0015 owns only the durable storage primitives used by RFC-0028:

- Persisted checkpoint metadata and payload references.
- Payload format/schema version references.
- Content hash and integrity verification.
- Atomic metadata commit with event/outbox records.
- Invalidation markers and retention/deletion primitives.
- Indexed lookups by execution owner, sequence, and event position.

RFC-0015 MUST NOT define a second Checkpoint Manager, checkpoint content policy, checkpoint frequency policy, or restore algorithm.

### 9.2 Stored Metadata

The persistence layer SHOULD store at least:

- Unique checkpoint ID.
- Execution owner reference (Run, Task, or Workflow).
- Sequence/event position metadata supplied by RFC-0028.
- Definition Snapshot reference where applicable.
- Runtime/schema/format version metadata.
- Payload reference and content hash.
- Integrity/status marker (`valid`, `invalid`, or `expired` storage marker).
- Creation timestamp and optional reason/metadata.

Payload contents and their semantic meaning are defined by RFC-0028. Active thread handles, process pointers, socket descriptors, database connections, raw secrets, and unrecoverable external process state MUST NOT be persisted.

### 9.3 Storage and Commit Rules

Checkpoint storage MUST use an explicit, versioned, verifiable serialization contract and MUST NOT treat arbitrary in-memory CLOS state or SBCL memory dumps as portable checkpoints.

Write sequence:

```text
Serialize payload (caller/RFC-0028 responsibility)
    |
Write payload to Artifact Store
    |
Verify payload hash
    |
BEGIN TRANSACTION
    |
Insert checkpoint metadata
    |
Optionally update execution latest-checkpoint reference
    |
Append checkpoint event / Insert Outbox record
    |
COMMIT
```

The payload MUST be durable and hash-verifiable before metadata is committed. A failed transaction may leave orphaned payloads for later garbage collection; metadata MUST NOT be committed before the payload is available.

### 9.4 Storage API Boundary

Persistence provides storage-only operations such as `store-checkpoint-payload`, `load-checkpoint-payload`, `load-checkpoint-metadata`, `list-checkpoint-metadata`, `verify-checkpoint-integrity`, `mark-checkpoint-invalid`, and `delete-expired-checkpoints`.

Semantic operations such as `create-checkpoint`, `restore-checkpoint`, `select-recovery-checkpoint`, `undo-operation`, and `resume-run` are defined by RFC-0028 and MUST call these storage primitives.

### 9.5 Definition Snapshot Independence

Checkpoint metadata MAY reference immutable Definition Snapshots. Definition Snapshots remain independently addressable and MUST NOT be deleted while referenced by retained checkpoints or Runs.

---

## 10. Definition Snapshot

### 10.1 Requirement

According to RFC-0014, Definitions can be dynamically modified and new versions can be activated.

However, a running Agent Run must preserve its original execution semantics.

Therefore:

> Each Agent Run must pin a reference to an immutable Definition Snapshot.

The same applies to:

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

Definition Snapshots must be:

- Immutable.
- Content-addressable.
- Versioned.
- Hash-verifiable.
- Schema-versioned.
- Reconstructable.

Snapshot content includes the normalized structure of the Definition and references to the necessary execution configuration.

Arbitrary compiled SBCL Machine Code should not be treated as a cross-version-stable Definition format.

Runtime loading should reconstruct based on the Snapshot and a compatible
Plugin/Runtime implementation. Durable session metadata must record the
effective plugin composition (plugin IDs, versions, service providers, and
contract versions); replay/fork/export/import validate or migrate that
composition before reconstructing runtime state.

### 10.5 Policy and Security Snapshot

A Security Policy Snapshot does not mean that old permissions remain valid forever.

Even if an Agent Run is bound to an old Definition Snapshot:

- Capabilities may still expire.
- Capabilities may still be revoked.
- Security Policies may still impose new mandatory restrictions.
- Execution Profiles may still be disabled by administrators.
- External execution requests must still be re-authorized.

Immediate tightening of security policies takes precedence over the historical consistency of a Definition Snapshot.

### 10.6 Snapshot Dependency Graph

Definition Snapshots should record dependencies:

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

Dependencies must be verifiable.

If a Plugin Version, service provider, contract version, or Runtime Interface
referenced by a Snapshot or recorded plugin composition is unavailable or
incompatible, the Run must enter a Compatibility Error or Manual Intervention
state, and must not silently load an incompatible version or substitute a
different provider without an explicit migration.

---

## 11. Runtime Lease, Epoch and Recovery Persistence Support

### 11.1 Ownership Boundary

RFC-0028 owns the Recovery Manager, Recovery Plan, Recovery Operation, recovery lifecycle, recovery decisions, checkpoint selection, undo/compensation coordination, event-replay semantics, external operation reconciliation decisions, and execution resumption.

This section defines only the persistence-owned records and primitives that RFC-0028 consumes. It MUST NOT define a competing Recovery Manager or recovery lifecycle.

### 11.2 Runtime Epoch and Lease

Runtime startup uses persistence primitives to:

1. Create a new Runtime Epoch record.
2. Acquire the Runtime Lease transactionally.
3. Verify whether the previous Epoch's Lease has expired.
4. Expose whether active executions from the previous Runtime are still recorded.
5. Validate lease ownership before committing authoritative state changes.

Leases use a short validity period and periodic heartbeats. Lease transfer MUST use transactions or conditional updates. A Runtime that has lost its Lease MUST NOT continue claiming tasks or committing new authoritative state changes.

For external side effects, a Lease cannot guarantee that an already-started old process stops immediately; backend fencing and execution status verification from RFC-0012 remain required.

Recovery-phase orchestration after lease acquisition is owned by RFC-0028.

### 11.3 Recovery Candidate Queries

Persistence exposes indexed queries for incomplete Runs, Tasks, Workflows, executions, checkpoints, and reconciliation-required records. Queries MUST account for Runtime Ownership, Lease state, deadlines, and cancellation state.

Example candidate query:

```sql
SELECT id, status, runtime_id, runtime_epoch
FROM agent_runs
WHERE status IN ('queued', 'running', 'waiting', 'paused', 'recovering')
ORDER BY created_at;
```

These queries return candidates only. They MUST NOT decide `RESUME`, `REPLAY`, `RECONCILE`, `RETRY`, `CANCEL`, `MANUAL`, or `ABORT`; those decisions belong to RFC-0028.

### 11.4 Event Store and Replay Primitives

Persistence provides append-only event storage, sequential reads, schema-version/upcasting hooks, and chain verification. RFC-0028 defines when and how event replay reconstructs execution state and enforces side-effect suppression.

**Storage replay primitives MUST NOT re-execute model requests, Tool Invocations, or external Executions.**

### 11.5 Reconciliation Records

Persistence stores:

- Idempotency keys and operation identity records.
- External execution references and persisted outcomes when known.
- `INDETERMINATE`/reconciliation-required markers.
- Audit records and references to RFC-0012 execution sessions.

Persistence MUST NOT implement the reconciliation decision algorithm or retry policy; those belong to RFC-0028, RFC-0012, and owning backend plugins.

### 11.6 Recovery Policy Storage

Recovery policies are reference/configuration data that MAY be stored through the persistence service. The policy DSL and evaluation semantics are owned by RFC-0028 (extending RFC-0014), not by RFC-0015.

---

## 12. Task Queue Persistence and Lease Primitives

### 12.1 Task Claim Transaction

The Task Scheduler must not rely on an in-memory queue as the authoritative task source. The persistence service's durable backend (PostgreSQL initially) provides the persistent Task Queue primitive; domain modules use persistence protocols rather than direct database access.

Example:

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

The actual implementation must write the Task Claim, status events, and Outbox in the same transaction.

### 12.2 Task Lease Storage

A Task Lease record contains:

- Owner ID.
- Lease Expiration.
- Heartbeat metadata.
- Claim Version.

Workers must periodically renew the Lease. If the Lease expires, persistence marks the claim as reclaimable; whether and how the Task is retried or reconciled is owned by RFC-0028 and the Task/Orchestration RFCs.

### 12.3 Retry Metadata Storage

Persistence stores retry metadata such as attempts, next-attempt time, backoff/deadline fields, error classification references, and idempotency keys. Retry classification and policy evaluation are owned by RFC-0010, RFC-0011, RFC-0021, or RFC-0028 as applicable; RFC-0015 provides storage and conditional update primitives only.

---

## 13. Persistence of Memory

The Memory Architecture is the responsibility of RFC-0013.

This RFC defines common persistence constraints:

1. Memory Records must have stable IDs.
2. Memory Scope must be persisted.
3. Memory Provenance must be traceable.
4. Memory Access Control must be verifiable.
5. Consistency repair must be supported between Memory Indexes and Memory Records.
6. Embeddings and Vector Indexes may be updated asynchronously.
7. Memory Consolidation must support repeated execution and idempotent processing.
8. Agent Runs must record the Memory Context Snapshot used or a reconstructable reference.

Temporary results of Memory Retrieval need not all be persisted, but input context that affects important decisions should have auditable references.

Deletion and retention policies follow RFC-0013.

---

## 14. Event Bus Integration

The Event Log and the Event Bus are different system components.

### 14.1 Event Log

Responsible for:

- Durable Storage
- Historical Query
- Audit
- Replay
- Recovery

### 14.2 Event Bus

Responsible for:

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

Notifications lost in the Event Bus can be recovered by scanning the Event Log and Outbox.

No business-critical state may rely solely on in-memory Event Bus messages.

---

## 15. Persistence Startup, Shutdown and Image Hooks

### 15.1 Image Independence

The Lisp Image is not a persistent database.

The system must not assume that the following can reliably survive a restart:

- Dynamic Binding.
- Thread State.
- In-memory Queue.
- CLOS Instance.
- Open Socket.
- DB Connection.
- Process Handle.
- Closure.
- Runtime Scheduler State.

These objects must be reconstructable from persistent records, or must be explicitly marked as unrecoverable during recovery. Lisp Image lifecycle, live programming, and runtime introspection are owned by RFC-0025; development environment and REPL workflows are owned by RFC-0016.

### 15.2 Startup Hooks

Persistence exposes the following startup hooks to the bootstrap host and selected plugins:

```text
Load Lisp Image / ASDF Systems
     |
Bootstrap Host resolves profile/bundles and boots plugin tree (RFC-0005/0008)
     |
Persistence service connects and verifies Schema Version / Compatibility
     |
Persistence service exposes Runtime Epoch / Lease acquisition primitives
     |
Persistence service exposes Recovery Candidate Queries and checkpoint metadata
     |
RFC-0028 Recovery Manager (plugin/service) performs recovery decisions
     |
Persistence service exposes replay reads and outbox dispatch primitives
     |
Mark Runtime READY and accept new work according to bootstrap host policy
```

Persistence MUST NOT own the recovery decision sequence or mark executions resumed; RFC-0028 does. The bootstrap host owns profile/plugin-tree boot and shutdown; plugin lifecycle semantics follow RFC-0003 and packaging/Plugin Manager implementation follows RFC-0008. Persistence, event, scheduler, and recovery capabilities are services supplied by selected plugins rather than fixed initialization steps.

### 15.3 Graceful Shutdown Hooks

Normal shutdown interacts with persistence as follows:

1. Stop accepting and claiming new work.
2. Let higher layers drain or preserve recoverable execution state.
3. Persist final state and requested checkpoint payload/metadata through RFC-0028/RFC-0015 primitives.
4. Flush the Outbox.
5. Shut down the plugin tree through the bootstrap host.
6. Release the Runtime Lease and close database connections.

Tasks that time out or cannot end safely must retain recoverable state; Completed must not be fabricated just to achieve a graceful exit.

---

## 16. Runtime Schema and Migration

### 16.1 Migration Strategy

Use versioned database migrations.

Recommended:

- SQL Migration Files.
- ASDF Migration Loader.
- Migration Version Table.
- Transactional Migration.
- Explicit Rollback Strategy.

Schema Migrations must be traceable.

### 16.2 Migration Table

```sql
CREATE TABLE schema_migrations (
    version TEXT PRIMARY KEY,
    checksum TEXT NOT NULL,
    applied_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    execution_time_ms BIGINT
);
```

Migrations must not silently modify historical events that have already been committed.

Event Schema Version and Database Schema Version are two different concepts.

### 16.3 Compatibility

At startup, the Runtime must check:

- Database Schema Compatibility.
- Event Schema Compatibility.
- Checkpoint Schema Compatibility.
- Definition Snapshot Compatibility.
- Plugin Compatibility.

If incompatibilities exist, enter the Startup Blocked state instead of attempting speculative conversion.

---

## 17. Artifact Storage

Large data should not be placed directly in the Event Log or state tables.

An independent Artifact Store is recommended:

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

The persistence service stores Artifact Metadata and References through its configured backend (PostgreSQL default provider).

An Artifact Reference should contain:

- Artifact ID
- Storage Provider
- Object Key
- Content Hash
- Size
- Media Type
- Schema Version
- Access Policy
- Created At

Artifacts must be subject to Access Control.

An Artifact URL must not be treated directly as an authorization credential.

The Artifact Store may first implement a local filesystem Adapter and later support S3-compatible Storage.

The initial implementation should maintain a unified interface.

---

## 18. Security and Audit

The persistence system must integrate with the RFC-0012 Security Architecture.

### 18.1 Security Requirements

- Agents can only access data within their authorized scope.
- Agents cannot directly modify the Event Log.
- Plugins cannot bypass Repository Authorization.
- RFC-0028 recovery operations must re-verify Capabilities and current authorization.
- Definition Snapshots must not contain plaintext Secrets.
- Event Payloads must undergo sensitive field filtering.
- Checkpoints must enforce data access control.
- Artifact References must be protected by authorization.
- Cross-Agent Memory and Task Access must follow RFC-0011 and RFC-0013.

### 18.2 Audit Integrity

The Event Log SHOULD implement Append-only behavior using controlled database roles.

For higher audit requirements, the following may be added:

- Periodic Hash Chain.
- Batch Merkle Root.
- External Immutable Archive.
- Signed Audit Manifest.

The initial version does not require introducing a complex distributed cryptographic audit system.

### 18.3 Data Retention

The following must be distinguished:

- Operational Event
- Audit Event
- Debug Log
- Model Trace
- Memory Record
- Artifact

Different data uses different Retention Policies.

Deleting business data must not automatically delete audit records that must be retained by law or according to security policy.

For sensitive data, prefer references and controlled storage to avoid copying it into multiple immutable logs.

---

## 19. Observability

Persistence and Recovery must provide observability.

### 19.1 Metrics

Recommended metrics:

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

All persisted events and operations should propagate the following wherever possible:

- Trace ID
- Correlation ID
- Causation ID
- Agent Run ID
- Task ID
- Runtime Epoch

Causality should be preserved across Agent Handoffs.

### 19.3 Recovery Support Data

Management interfaces SHOULD expose persistence-owned data consumed by RFC-0028:

- Incomplete Run/Task candidate records.
- Pending Outbox Events.
- Dead Letter Events.
- Invalid/expired Checkpoint storage markers.
- Indeterminate execution records.
- Expired Leases.
- Schema Compatibility Errors.

Recovery-attempt metrics and recovery decisions are owned by RFC-0028 and exposed through RFC-0017 interfaces.

---

## 20. Conditions and Restarts

Define the following Conditions:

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

Recommended Restarts:

- `retry-transaction`
- `reload-aggregate`
- `retry-event-delivery`
- `use-previous-checkpoint`
- `defer-recovery`
- `request-manual-intervention`
- `abort-recovery`

Restarts must not bypass security restrictions, repeatedly execute unknown side effects, or silently discard committed events.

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

`repository-delete` only applies to entities that are allowed to be deleted.

The Event Log and Immutable Definition Snapshots must not be modified through ordinary Repository Delete.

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

### 21.4 Checkpoint Storage API

```lisp
(defgeneric store-checkpoint-payload
    (store checkpoint-id payload &key metadata))

(defgeneric load-checkpoint-payload
    (store checkpoint-id))

(defgeneric load-checkpoint-metadata
    (store checkpoint-id))

(defgeneric list-checkpoint-metadata
    (store owner-id &key limit))

(defgeneric verify-checkpoint-integrity
    (store checkpoint-id))

(defgeneric mark-checkpoint-invalid
    (store checkpoint-id reason))

(defgeneric delete-expired-checkpoints
    (store &key before))
```

Checkpoint generation, selection, restore, undo/compensation, and recovery APIs are defined by RFC-0028.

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

### 21.6 Recovery Persistence Support API

```lisp
(defgeneric acquire-runtime-lease
    (store runtime-id epoch &key ttl))

(defgeneric renew-runtime-lease
    (store runtime-id epoch))

(defgeneric release-runtime-lease
    (store runtime-id epoch))

(defgeneric find-incomplete-executions
    (store &key owner limit))

(defgeneric read-event-range
    (store aggregate-id &key from-sequence limit))

(defgeneric verify-event-chain
    (store aggregate-id))

(defgeneric record-reconciliation-required
    (store execution-id details))
```

Recovery decisions, recovery plans/operations/lifecycle, checkpoint selection/restoration, and execution resumption APIs are defined by RFC-0028.

---

## 22. Integration with Previous RFCs

| RFC | Integration |
|---|---|
| RFC-0001 | Architecture overview; Event System/Event Bus contracts are RFC-0004 |
| RFC-0006 | Message IR, Model Request/Response, Stream Event Protocol |
| RFC-0007 | Agent Execution Runtime, Run/Step lifecycle, Context/Scope references |
| RFC-0008 | Plugin Packaging/Plugin Manager, Plugin Version, Migration; lifecycle semantics RFC-0003 |
| RFC-0009 | Agent Definition/Registry, Context Snapshot, Handoff references |
| RFC-0010 | Session, Workspace, Task, Artifact ownership |
| RFC-0011 | Multi-Agent coordination over RFC-0010 Task/RFC-0007 Run |
| RFC-0012 | Execution Session, Execution Audit, Execution Profile |
| RFC-0013 | Memory Record, Episode, Knowledge Graph, Consolidation |
| RFC-0014 | Definition Model/DSL; Definition Snapshot storage via this RFC |
| RFC-0016 | Development Environment and REPL integration |
| RFC-0021 | Workflow execution semantics consuming this persistence substrate |
| RFC-0023 | Identity, Authorization, Trust, Audit decision references |
| RFC-0025 | Lisp Image lifecycle, Live Programming, Runtime Introspection |
| RFC-0028 | Execution checkpoint/undo/recovery semantics consuming this persistence substrate |

### 22.1 RFC-0007/RFC-0009/RFC-0010

The execution runtime no longer treats in-memory state as the sole state. Runs and Steps (RFC-0007), Agent Definition/Context references (RFC-0009), and Session/Workspace/Task/Artifact references (RFC-0010) are persisted through the Persistence Service. Recovery decisions and reconstruction semantics are owned by RFC-0028.

### 22.2 RFC-0008

Plugins must declare:

- Persistence Schema Dependency.
- Migration Requirements.
- Event Schema Version.
- Recovery Compatibility.
- Shutdown Behavior.

Durable session metadata records effective plugin composition (plugin IDs, versions, service providers, and contract versions) so replay, fork, export, and import can validate or migrate the composition. Uninstalling a Plugin must not delete historical data still referenced by Agent Runs or Definition Snapshots.

### 22.3 RFC-0011

Multiple Agents share the Task Store and Event Infrastructure. Task Ownership and Leases are persisted; recovery and coordination decisions follow RFC-0011 and RFC-0028.

### 22.4 RFC-0012

Execution Results and Session states must be able to correspond to Agent Steps. Unknown Outcomes must be persisted as reconciliation-required records and must not be bypassed through ordinary Agent Retry.

### 22.5 RFC-0013

Memory Persistence uses the same database infrastructure, but Memory Lifecycle, Scope, Retention, and Retrieval are still managed by RFC-0013.

### 22.6 RFC-0014 and RFC-0025

Definition Snapshots serve as immutable dependencies of Agent Runs. When Live Programming activates a new version under RFC-0025, it does not change the Definition Snapshot of existing Runs.

### 22.7 RFC-0028

RFC-0028 is the sole owner of execution checkpoint scope/consistency, undo/compensation, execution journal semantics, recovery plans/operations, recovery lifecycle and decisions, and resumption. RFC-0015 provides only persistence storage and query primitives (checkpoint payload/metadata store, event log/outbox/inbox, leases, candidate queries, reconciliation records). RFC-0015 MUST NOT define a competing Recovery Manager or recovery lifecycle.

---

## 23. ASDF System Layout

These systems are implementation substrate; runtime persistence and session capabilities are exposed through `:core/session` and `:core/persistence` core plugins, with durable backends supplied by provider plugins. Recommended persistence substrate layout:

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
        replay-store.lisp

    messaging/
        outbox.lisp
        inbox.lisp
        dispatcher.lisp

    checkpoints/
        checkpoint-store.lisp
        serializer.lisp
        validation.lisp

    definitions/
        snapshot.lisp
        snapshot-store.lisp
        dependency-resolution.lisp

    recovery-support/
        lease.lisp
        candidate-query.lisp
        reconciliation-store.lisp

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
        checkpoint-storage-tests.lisp
        lease-tests.lisp
        crash-tests.lisp
```

Recommended split of ASDF Systems:

```text
ailisp-harness-persistence
ailisp-harness-persistence-postgres
ailisp-harness-event-store
ailisp-harness-event-bus-bridge
ailisp-harness-checkpoint-store
ailisp-harness-definition-store
ailisp-harness-artifacts
ailisp-harness-persistence-tests
```

`ailh-recovery` (RFC-0028) is a separate L2 module implementing execution checkpoint/undo/recovery semantics on top of these persistence protocols; it is not part of the persistence substrate layout.

The core Persistence Protocol MUST NOT depend on PostgreSQL implementation details. PostgreSQL is a replaceable backend provider selected through plugin/profile composition, not a Kernel dependency. Domain and capability modules depend only on persistence protocols and MUST NOT connect directly to PostgreSQL. The in-memory Event Bus is not a durable event source; durable events are stored and delivered by event-store/outbox core plugin services. The PostgreSQL Adapter is the initial default implementation.

---

## 24. Testing Strategy

### 24.1 Unit Tests

Must cover persistence substrate behavior:

- Event Serialization.
- Event Schema Validation.
- Event Upcasting.
- Aggregate Version.
- State Transition Validation.
- Checkpoint payload serialization, storage round-trip, and hash verification.
- Definition Snapshot Verification.
- Idempotency Key.
- Lease acquisition, renewal, expiry, and conditional update.
- Candidate query ordering and filtering.
- Event Log ordered reads and chain verification.

Checkpoint scope/selection/restore, undo/compensation, recovery decisions, and resumption tests belong to RFC-0028.

### 24.2 Transaction Tests

Must test:

1. State update succeeds but Event write fails.
2. Event write succeeds but Outbox write fails.
3. Transaction Commit fails.
4. Concurrent Aggregate updates.
5. Duplicate Event Append.
6. Duplicate Outbox delivery.
7. Duplicate Inbox consumption.
8. Database connection drops mid-transaction.
9. Checkpoint payload write succeeds but metadata commit fails (orphan cleanup).
10. Checkpoint metadata commit fails but payload remains addressable for garbage collection.

Require that no partial commits occur across state, events, and Outbox, and that checkpoint metadata is never committed before payload durability.

### 24.3 Persistence Crash and Restart Tests

Must simulate:

**Scenario A: Crash after checkpoint metadata commit**

```text
Checkpoint payload stored
Metadata committed
Lisp Image Crashed
Runtime Restarted
```

Expected: stored checkpoint metadata and payload hash remain verifiable; candidate query returns the record for RFC-0028 recovery.

**Scenario B: External Tool has executed, but the result is not persisted**

Expected: persistence supports recording a reconciliation-required/indeterminate marker; the semantic reconciliation decision belongs to RFC-0028/RFC-0012.

**Scenario C: Crash before Outbox publication**

Expected: after restart, the Dispatcher can continue delivery.

**Scenario D: Duplicate Event delivery**

Expected: Inbox prevents duplicate consumer database state updates.

**Scenario E: Definition Version change**

Expected: persisted Definition Snapshots remain immutable; existing Run records retain their Snapshot reference.

**Scenario F: Runtime Lease expires**

Expected: an old Runtime that has lost its Lease cannot continue committing authoritative state changes.

**Scenario G: Corrupted Checkpoint payload**

Expected: storage integrity verification fails and exposes invalid metadata; fallback/selection behavior is governed by RFC-0028.

### 24.4 Property-Based Tests

Recommended verification:

- Aggregate Version increases monotonically.
- Event Sequence increases monotonically.
- Event Log has no overwrites.
- Event reads are ordered deterministically.
- Repeated processing of the same Event does not change the final result.
- Definition Snapshot content Hash is stable.
- Checkpoint storage round-trip preserves payload hash and metadata.
- Uncertain external side effects are never silently judged as failures.

---

## 25. Implementation Roadmap

### Phase 1: Persistence Protocol Foundation and PostgreSQL Default Provider

Implement:

- Database Connection Pool.
- Transaction Manager.
- Schema Migration.
- Base Repository.
- Agent Run Repository.
- Task Repository.
- Optimistic Concurrency.

Acceptance:

- Agent Runs and Tasks can be persisted.
- Historical state can be queried after Runtime restart.
- Concurrent updates are not silently overwritten.

### Phase 2: Event Log and Outbox

Implement:

- Event Model.
- Event Store.
- Event Schema Versioning.
- Transactional Outbox.
- Inbox.
- Event Bus Bridge.

Acceptance:

- Atomic commit of State Mutation and Event Log.
- Outbox can continue delivery after a crash.
- Duplicate events do not commit consumer database state twice.

### Phase 3: Checkpoint Storage Substrate

Implement:

- Checkpoint Serializer and payload codec.
- Checkpoint Store and artifact references.
- Hash verification, metadata commit, invalidation, retention.
- Storage-only checkpoint API.

Acceptance:

- Checkpoint payload/metadata round-trip with integrity verification.
- Storage does not depend on Lisp object memory layout.
- Corrupted payloads are detected.
- Semantic creation/selection/restore remains in RFC-0028.

### Phase 4: Definition Snapshot

Implement:

- Definition Snapshot Store.
- Content Hash.
- Dependency Resolution.
- Compatibility Validation.

Acceptance:

- Agent Runs are permanently bound to a Definition Version.
- Definition updates do not change running Runs.
- Snapshots can be reconstructed from persisted data.

### Phase 5: Runtime Lease and Recovery Support Primitives

Implement:

- Runtime Epoch and Runtime Lease.
- Incomplete-execution candidate queries.
- Task Lease storage.
- Ordered event replay reads and chain verification.
- Reconciliation-required record storage.
- Recovery policy reference storage.

Acceptance:

- Persistence exposes lease fencing and candidate queries to RFC-0028.
- Uncertain external executions can be recorded as reconciliation-required.
- Persistence owns no Recovery Manager or recovery decision lifecycle.

### Phase 6: Hardening

Implement:

- Crash Injection Tests.
- Persistence support data for recovery dashboards.
- Audit Integrity.
- Retention Policy.
- Backup and Restore.
- Database Failover Tests.

Acceptance:

- Can pass complete persistence fault injection tests.
- After default persistence backend (PostgreSQL) backup and restore, Event, Checkpoint, and Run records remain consistent.
- Persistence exposes structured invalid/unrecoverable candidate data for RFC-0028.

---

## 26. Operational Requirements

### 26.1 Backup

The initial deployment must have:

- Default persistence backend periodic backups (PostgreSQL).
- WAL Archiving.
- Point-in-Time Recovery.
- Artifact Store backups.
- Definition Snapshot backups.

Database and Artifact Store backups must be coordinated to avoid a situation where references exist in the database but the Artifact is already lost.

### 26.2 Retention

By default, the Event Log retains critical state and security audit events for the long term.

Ordinary Debug Events may have a Retention period configured.

Checkpoints may retain the latest N valid versions according to policy.

A Definition Snapshot must not be deleted as long as it is still referenced by a Run, Workflow, Audit, or other persisted object.

### 26.3 Garbage Collection

The Artifact Garbage Collector must:

1. Scan all valid Artifact References.
2. Mark orphaned Artifacts.
3. Wait for the Grace Period.
4. Verify again that there are no new references.
5. Delete unreferenced Artifacts.
6. Record a cleanup event.

Artifacts must not be deleted solely based on file age.

### 26.4 Initial Deployment

Recommended for the initial version:

- Single SBCL Lisp Image.
- Persistence service with PostgreSQL default backend provider.
- Local Artifact Store.
- One RFC-0028 Recovery Manager service (when enabled).
- One Outbox Dispatcher.
- One Task Scheduler.
- Optionally multiple controlled Worker Processes.

Kafka, a standalone Event Store, or distributed microservices are not needed.

---

## 27. Acceptance Criteria

Completion of the RFC-0015 implementation must satisfy:

1. Agent Runs/Steps, Tasks, and domain entity references have persistent identities.
2. Run state, event records, and outbox records can be committed in the same transaction.
3. The Event Log is append-only and supports ordered reads.
4. Outbox can reliably recover delivery.
5. Inbox can prevent duplicate database state updates.
6. Aggregate Version can detect concurrency conflicts.
7. Checkpoint payloads and metadata are versioned, hash-verifiable, and stored atomically.
8. Definition Snapshots are immutable and can be verified through hashes.
9. Event replay storage primitives provide ordered reads without executing external side effects.
10. Unknown external execution outcomes can be persisted as reconciliation-required/indeterminate records.
11. Runtime Lease fencing prevents an old Runtime that has lost ownership from continuing to commit authoritative state.
12. Persistence exposes candidate queries and lease/checkpoint metadata to RFC-0028.
13. Schema Migration and Event Schema Versioning are independent of each other.
14. Reference relationships among Artifacts, Events, Checkpoints, and Snapshots can be audited.
15. Crash Injection Tests cover the main transaction and storage failure windows.
16. RFC-0015 defines no competing Recovery Manager, checkpoint selection/restore lifecycle, or recovery state machine; those semantics are owned by RFC-0028.

---

## 28. Final Design Decisions

This RFC establishes the following architectural decisions:

1. Persistence is accessed only through persistence protocols; PostgreSQL is the initial default backend provider, not a Kernel dependency, and domain modules never connect to a database directly.
2. A hybrid model of Relational State + Append-only Event Log is adopted.
3. Not all business objects are required to use full Event Sourcing.
4. State changes, Event Log writes, and Outbox writes must be committed in the same transaction.
5. The Event Bus is not an authoritative persistence source.
6. Outbox uses At-least-once Delivery.
7. Inbox uses persistent deduplication.
8. Exactly-once external side effects are not promised.
9. Persistence stores versioned checkpoint payloads/metadata and ordered events; RFC-0028 owns checkpoint selection, undo, and recovery semantics.
10. Replay storage primitives only reconstruct deterministic state reads and never re-execute external side effects.
11. Definition Snapshots are immutable, and Agent Runs pin a reference to a Snapshot.
12. RFC-0028 owns the Recovery Manager, recovery lifecycle/decisions, and resumption; RFC-0015 owns persistence substrate, leases, and candidate queries consumed by RFC-0028.
13. Runtime Lease and Epoch are used to manage running ownership and fencing.
14. Unknown external execution outcomes are persisted as reconciliation-required records; reconciliation decisions follow RFC-0028/RFC-0012.
15. CLOS objects can be reconstructed, but in-memory Lisp Image state must not be treated as persistent fact.
16. The Artifact Store and persistence backend (PostgreSQL default provider) are associated through stable References and Hashes.
17. The initial architecture remains a single-machine runtime composed through the bootstrap host and a service-driven All-Plugin tree and does not introduce unnecessary distributed infrastructure.

Final architecture:

```text
                 Common Lisp / SBCL
                         |
        Bootstrap Host + Service-Driven Plugin Tree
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
        Persistence Backend (PostgreSQL default)
                         |
          +--------------+--------------+
          |              |              |
       Outbox          Recovery Support   Definition
       / Inbox         (leases, queries)  Snapshots
          |              |              |
       Event Bus   RFC-0028 Recovery   Immutable Data
                         |
                    Artifact Store
```

**Core principle: The Lisp Image can restart at any time, but the identity, state, event history, Definition Versions, and storage substrate of Agent Runs must persist continuously; RFC-0028 defines how that substrate is used for execution recovery.**

---

## 29. Future RFCs

Recommended follow-up designs:

- **RFC-0016: Development Environment and REPL Integration**: Defines developer workflows, REPL sessions, development/staging/production modes, and development tooling boundaries over RFC-0025 Image/Live Programming contracts.
- **RFC-0025: Lisp Image, Live Programming and Runtime Introspection**: Sole normative owner for Image lifecycle, Live Programming, runtime introspection, and Definition change protocols.
- **RFC-0028: Execution Checkpoint, Undo and Recovery**: Sole owner for execution checkpoint semantics, undo/compensation, Recovery Plan/Operation/Lifecycle, reconciliation decisions, and resumption.
- **RFC-0017: Observability, Tracing, Evaluation and Agent Quality**: Defines Metrics, Tracing, Logging, Agent Evaluation, Replay-based Testing, Benchmark, and quality evaluation systems.
- **RFC-0018: Runtime Deployment, Operations and High Availability**: Defines multi-process deployment, Worker Pool, database high availability, backup and restore, and operational maintenance strategies.
