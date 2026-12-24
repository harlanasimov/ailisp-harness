# RFC-0009: Persistence, Event Sourcing and Runtime Recovery

- **RFC:** 0009
- **Title:** Persistence, Event Sourcing and Runtime Recovery
- **Status:** Draft
- **Version:** 0.1.0
- **Created:** 2026-12-22
- **Target Implementation:** Common Lisp / SBCL / CLOS
- **Primary Database:** PostgreSQL
- **Architecture:** Modular Monolith implementation layers with All-Plugin Runtime composition
- **Dependencies:** RFC-0001, RFC-0002, RFC-0003, RFC-0004, RFC-0005, RFC-0006, RFC-0007, RFC-0008

---

## 1. Abstract

This document defines the persistence, event recording, consistency control, Checkpoint, crash recovery, and runtime reconstruction mechanisms of AILisp Harness.

Harness is a long-running Agent Runtime. An Agent Run may last minutes, hours, or even days, and involves multiple Tasks, Model Requests, Tool Executions, Workflows, Memory operations, and external Execution Backends.

A Lisp Image may stop running due to process crashes, host restarts, database connection interruptions, Plugin updates, Runtime upgrades, or manual maintenance. Therefore, the system must not treat CLOS objects, dynamic variables, thread state, and the in-memory Event Bus inside a Lisp Image as a reliable foundation for persistence.

This RFC establishes the following infrastructure:

1. **Persistent State:** Persistence of runtime state such as Agents, Runs, Tasks, Turns, Steps, and Workflows.
2. **Event Log:** Immutable, auditable, and replayable event records.
3. **Transactional Consistency:** Consistency between state changes and event records.
4. **Checkpoint:** Recoverable snapshots of Agent Runs and Workflows.
5. **Definition Snapshot:** Immutable execution versions of Definitions such as Agents, Tools, Workflows, and Policies.
6. **Recovery Manager:** Scans, identifies, and recovers unfinished work after a Lisp Image restarts.
7. **Idempotency:** Control over duplicate requests, duplicate events, and duplicate recovery operations.
8. **Reconciliation:** Reconciliation of external side effects and unknown execution outcomes.

Core design principle:

> PostgreSQL stores the authoritative persistent state; the Event Log stores committed facts; Checkpoints store the execution snapshots required for recovery; the Lisp Image is merely a rebuildable runtime environment.

This RFC does not require the entire system to fully adopt Event Sourcing; instead, it adopts a hybrid persistence model of **Relational State + Append-only Event Log + Transactional Outbox + Checkpoint**.

---

## 2. Goals

### 2.1 Goals

The system MUST support:

- Recovery of Agent Runs across Lisp Image restarts.
- Persistence, state transitions, and rescheduling of Tasks.
- State tracking for Agent Turns, Agent Steps, and Tool Executions.
- Reliable writes, queries, and bounded replay of the Event Log.
- Separation of responsibilities between the Event Bus and the Event Log.
- Transactional consistency between State Mutation and Event Publication.
- Transactional Outbox / Inbox.
- Checkpoint creation, loading, validation, and recovery.
- Version pinning and content addressing of Definition Snapshots.
- Idempotent execution and deduplication of duplicate events.
- Identification and reconciliation of uncertain states involving external side effects.
- Concurrency control when multiple Agents share a Runtime.
- Database migration, Schema Versioning, and Runtime Version Compatibility.
- Automatic recovery, delayed recovery, and manual intervention after a crash.

### 2.2 Non-Goals

This RFC is not responsible for:

- Redefining the complete execution loop of the Agent Runtime (RFC-0003).
- Redefining Multi-Agent Orchestration (RFC-0005).
- Redefining Tool Security and Execution Isolation (RFC-0006).
- Redefining Memory Retrieval and the Knowledge Graph (RFC-0007).
- Redefining the Definition DSL and Live Programming (RFC-0008).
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
resolves profile `:plugin-bundles`/`:plugins` rows, boots the service-driven
plugin tree, and records the effective plugin composition in session metadata;
replay, fork, export, and import validate or migrate that recorded composition
(RFC-0004). The diagram and packages below are logical service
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

The system is divided into six logical layers:

| Layer | Responsibility |
|---|---|
| State Store | Stores the current authoritative business state |
| Event Store | Stores immutable events |
| Outbox / Inbox | Reliable event delivery and deduplication |
| Checkpoint Store | Stores execution recovery snapshots |
| Definition Store | Stores immutable Definition Versions |
| Recovery Store | Stores recovery tasks, Leases, and Reconciliation state |

All logical layers initially use the same PostgreSQL database, but they MUST be accessed through independent Repository and Service interfaces.

### 3.3 Source of Truth

Different data types have different authoritative sources:

| Data | Source of Truth |
|---|---|
| Current Agent Run state | Agent Run State Table |
| Current Task state | Task State Table |
| Current Turn / Step state | Corresponding State Table |
| Committed business events | Event Log |
| Events not yet delivered | Outbox |
| Consumer processing records | Inbox |
| Recoverable execution snapshots | Checkpoint Store |
| Definition Version | Definition Store |
| True external execution outcomes | Execution Backend / External System |
| Memory Records | RFC-0007 Memory Store |

The Event Log records committed facts, but this does not mean that every business table must be rebuilt through event replay.

### 3.4 Consistency Model

The initial system adopts:

- PostgreSQL Transactional Consistency.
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

Agent Runtime objects defined by RFC-0003 must be associated with these persistent records through stable IDs.

---

## 5. Database Schema

### 5.1 General Requirements

The database uses PostgreSQL.

Table names use `snake_case`, primary keys uniformly use `id`, and time fields uniformly use `timestamptz`.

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

When the Runtime restarts, it generates a new Epoch, and unfinished work from the old Epoch is taken over by the Recovery Manager.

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

An Agent Run must bind:

- Agent Definition Snapshot.
- Runtime Compatibility Version.
- Initial Security Context Reference.
- Related Task.
- Current Checkpoint.

An Agent Run must not automatically change its execution semantics because the Agent Definition is updated.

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

Message IR uses the normalized structure defined in RFC-0002.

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

Task states are constrained by the lifecycles defined in RFC-0003 and RFC-0005.

The database must reject illegal state transitions, at least by enforcing validation at the Repository layer.

### 5.6 Workflow Tables

#### workflow_runs

Stores the Workflow Definition Snapshot, status, inputs/outputs, and execution progress.

#### workflow_steps

Stores the stable identity, execution order, dependencies, and status of Workflow Steps.

Workflow state and recovery semantics follow RFC-0005.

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

Specific Execution Request and Session states follow RFC-0006.

An external Tool must not be considered unexecuted merely because the Agent Step is incomplete.

---

## 6. Event Sourcing and Event Log

### 6.1 Event Sourcing Boundary

This project adopts Hybrid Event Sourcing.

The following data uses State + Event:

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

The following data does not require full Event Sourcing:

- Runtime configuration
- Repository indexes
- Temporary caches
- Embedding Cache
- Derived Search Index
- Recomputable statistical data

The lifecycle and audit of Memory Records are defined by RFC-0007; this RFC only provides the common event infrastructure.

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

State changes and their corresponding events must be committed in the same PostgreSQL Transaction.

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
| PostgreSQL Transaction | ACID |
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

## 9. Checkpoint Architecture

### 9.1 Purpose

Checkpoints are used to reduce recovery cost.

They store the recoverable state of an Agent Run at specific execution boundaries.

A Checkpoint is neither a memory Dump of the Lisp Image nor a binary serialization of arbitrary CLOS Objects.

Checkpoints must use an explicit, versioned, verifiable Serialization Contract.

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

A Checkpoint SHOULD contain:

- Agent Run ID.
- Agent Definition Snapshot ID.
- Current Agent Run state.
- Current Turn ID.
- Current Step ID.
- Completed Step References.
- Message IR References.
- Context Snapshot Reference.
- Task References.
- Workflow Position.
- Memory Reference.
- Budget Usage.
- Cancellation State.
- Event Position.
- Runtime Compatibility Version.

A Checkpoint should not contain:

- Active thread handles.
- Process Pointers.
- Socket Descriptors.
- Database Connections.
- Memory addresses of arbitrary Closures.
- Dynamic variables that have not been persisted.
- Raw Secrets.
- Capabilities that can bypass RFC-0006.
- External process states that cannot be safely recovered.

### 9.5 Checkpoint Consistency

Checkpoints must be created at consistency boundaries.

Recommended process:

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

The Checkpoint Artifact should first be written to the Artifact Store, and then the database reference is committed.

If the database transaction fails, orphaned Artifacts may appear in the Artifact Store and are later cleaned up by a Garbage Collector.

You must not commit the Checkpoint database record first and then assume the external Artifact was definitely written successfully.

### 9.6 Checkpoint Frequency

The system SHOULD support:

- Turn Boundary Checkpoint.
- Task Completion Checkpoint.
- Workflow Step Boundary Checkpoint.
- Tool Execution Boundary Checkpoint.
- Periodic Checkpoint.
- Manual Checkpoint.

Initial default policy:

1. Create a Checkpoint after an Agent Turn completes.
2. For long-running Workflows, create Checkpoints at Step Boundaries.
3. High-cost or long-running tasks may be configured with Periodic Checkpoints.
4. Record persistent state before and after Tool Execution, though a full Checkpoint does not necessarily need to be created.
5. Create a Recovery Checkpoint whenever possible on failure or interruption.

Checkpoint frequency is determined by configuration; a large number of redundant snapshots should not be produced merely in pursuit of fine-grained recovery.

---

## 10. Definition Snapshot

### 10.1 Requirement

According to RFC-0008, Definitions can be dynamically modified and new versions can be activated.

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

## 11. Runtime Recovery

### 11.1 Recovery Goals

When the Lisp Image restarts, the Recovery Manager must be able to:

1. Confirm Runtime Ownership.
2. Identify the previous Runtime Epoch.
3. Scan unfinished Agent Runs.
4. Scan unfinished Tasks.
5. Scan unfinished Workflows.
6. Validate Definition Snapshots.
7. Find the latest valid Checkpoint.
8. Check external Execution status.
9. Resume work that can safely continue.
10. Place work whose status cannot be determined into manual handling or a Reconciliation state.

### 11.2 Recovery Manager

Definition:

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

Core API:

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

Exceptional states:

- `FAILED`
- `BLOCKED`
- `MANUAL_INTERVENTION_REQUIRED`
- `CANCELLED`

The Recovery Manager must record every recovery attempt.

### 11.4 Recovery Decision

Each Run enters one of the following decisions:

| Decision | Meaning |
|---|---|
| RESUME | Can safely continue |
| REPLAY | Can replay deterministic events after the Checkpoint |
| RECONCILE | External side effects need to be checked |
| RETRY | The operation is provably safe and idempotent |
| CANCEL | Terminate according to the cancellation request |
| MANUAL | Manual confirmation is required |
| ABORT | Unrecoverable or violates security policy |

The default policy must be conservative.

If it cannot be determined whether an external operation has already produced side effects, do not directly RETRY.

### 11.5 Recovery Candidate Scan

Scan example:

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

The actual query must take Runtime Ownership, Lease, Deadline, and Cancellation state into account.

You must not conclude that all executions of an old Runtime have safely stopped merely because its old Runtime Heartbeat has timed out.

### 11.6 Runtime Epoch and Lease

Runtime startup:

1. Create a new Runtime Epoch.
2. Acquire the Runtime Lease.
3. Verify whether the Lease of the old Epoch has expired.
4. Confirm whether active executions of the old Runtime exist.
5. Enter the Recovery phase.
6. Start accepting new tasks after completing the necessary recovery.

Leases use a short validity period and periodic Heartbeats.

Lease transfer must be implemented through transactions or Conditional Update.

When an old Runtime resumes running, it must check whether the Lease is still valid. A Runtime that has lost its Lease must not continue claiming tasks or committing new authoritative state changes.

For external side effects, a Lease cannot guarantee that an already-started old process stops immediately, so Backend Fencing and execution status verification from RFC-0006 are still required.

### 11.7 Recovery Checkpoint Selection

During recovery, select a Checkpoint that:

- Passes Payload Hash verification.
- Has a Schema Version that can be upgraded.
- Has an available Definition Snapshot.
- Is compatible with the Runtime Version.
- Has an Aggregate Version consistent with the Event Position.
- Is not marked as invalid or expired.

If the latest Checkpoint does not meet the conditions, it may fall back to the previous valid Checkpoint.

A Checkpoint must not be selected solely based on `created_at`.

### 11.8 Event Replay

Replay is used to reconstruct deterministic state after a Checkpoint.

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

Replay must satisfy:

- Event Sequence continuity checks.
- Event Schema Upcasting.
- Aggregate Version verification.
- Deterministic Reducer.
- Side Effect Suppression.

**Replay must not re-execute model requests, Tool Invocations, or external Executions.**

External operations can only be determined as needing continuation through Reconciliation.

Definition:

```lisp
(defgeneric apply-event
    (aggregate event))

(defgeneric replay-events
    (aggregate events))

(defgeneric verify-event-chain
    (event-store aggregate-id))
```

Event Replay is only responsible for state reconstruction, not for regenerating historical side effects.

### 11.9 Recovery of External Operations

This is the key risk point of system recovery.

Consider:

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

After a restart, the system must not assume an API request failed merely because there is no result record.

Recovery logic:

1. Read the original Idempotency Key.
2. Query the external service's execution record.
3. Query the Execution Backend status.
4. If a completed result exists, restore the result reference.
5. If it can be proven that the operation was not executed, it may be safely resubmitted.
6. If it cannot be confirmed, mark it as `INDETERMINATE`.
7. Enter manual handling according to the risk policy.

For Execution Sessions in RFC-0006, follow their `INDETERMINATE` semantics.

### 11.10 Recovery Policy

It is recommended to provide:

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

This DSL is implemented by extending `define-policy` from RFC-0008.

Recovery Policy must not override the mandatory security constraints of RFC-0006.

---

## 12. Task Recovery and Scheduling

### 12.1 Task Claiming

The Task Scheduler must not rely on an in-memory queue as the authoritative task source.

PostgreSQL is the persistent foundation of the Task Queue.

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

### 12.2 Task Lease

A Task Lease contains:

- Owner ID
- Lease Expiration
- Heartbeat
- Claim Version

Workers must periodically renew the Lease.

If the Lease expires, the Task can be claimed again, but it must first be checked whether the previous execution has already produced side effects.

### 12.3 Task Retry

Retry must distinguish between:

- Never Started
- Started Without External Side Effect
- External Side Effect Confirmed
- External Side Effect Unknown
- Completed

Only operations that can be proven safe may be retried automatically.

A Retry Policy contains at least:

- Maximum Attempts
- Backoff Strategy
- Maximum Delay
- Deadline
- Error Classification
- Idempotency Requirement

---

## 13. Persistence of Memory

The Memory Architecture is the responsibility of RFC-0007.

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

Deletion and retention policies follow RFC-0007.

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

## 15. Runtime Recovery and Lisp Image Lifecycle

### 15.1 Image Independence

The Lisp Image is not a persistent database.

The system must not assume that the following can reliably survive a restart:

- Dynamic Binding
- Thread State
- In-memory Queue
- CLOS Instance
- Open Socket
- DB Connection
- Process Handle
- Closure
- Runtime Scheduler State

These objects must be reconstructable from persistent records, or must be explicitly marked as unrecoverable during recovery.

### 15.2 Startup Sequence

Recommended Runtime startup sequence:

```text
Load Lisp Image
     |
Load ASDF Systems
     |
Bootstrap Host: resolve profile/bundles/patches,
create kernel/context/catalog
     |
Boot/start plugin tree (core plugins register persistence, event,
security, scheduler, agent, workflow, observability services)
     |
Connect PostgreSQL via persistence service
     |
Verify Schema Version / Compatibility
     |
Acquire Runtime Lease
     |
Run Recovery Manager
     |
Restore Scheduler / Start Event Consumers
     |
Mark Runtime READY
     |
Accept New Tasks
```

The bootstrap host owns profile/plugin-tree boot and shutdown; the plugin
lifecycle follows RFC-0004. Persistence, event, scheduler, and recovery
capabilities are services supplied by selected plugins rather than fixed
initialization steps.

The Recovery Manager should complete the critical state scan before accepting new tasks.

The system may be configured with a restricted startup mode that only allows health checks and management operations during recovery.

### 15.3 Graceful Shutdown

Normal shutdown:

1. Stop accepting new Tasks.
2. Stop claiming new Tasks.
3. Send cooperative stop requests to Agent Runs.
4. Wait for safe execution boundaries.
5. Save necessary Checkpoints.
6. Persist the final state.
7. Stop Event Consumers.
8. Flush the Outbox.
9. Shut down the plugin tree through the bootstrap host.
10. Release the Runtime Lease.
11. Close database connections.
12. Exit the Lisp Image.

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

PostgreSQL stores Artifact Metadata and References.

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

The persistence system must integrate with the RFC-0006 Security Architecture.

### 18.1 Security Requirements

- Agents can only access data within their authorized scope.
- Agents cannot directly modify the Event Log.
- Plugins cannot bypass Repository Authorization.
- The Recovery Manager must re-verify Capabilities.
- Definition Snapshots must not contain plaintext Secrets.
- Event Payloads must undergo sensitive field filtering.
- Checkpoints must enforce data access control.
- Artifact References must be protected by authorization.
- Cross-Agent Memory and Task Access must follow RFC-0005 and RFC-0007.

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

### 19.3 Recovery Dashboard

Management interfaces SHOULD provide:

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
| RFC-0001 | Runtime Lifecycle, Event Bus, Runtime Context |
| RFC-0002 | Message IR, Model Request/Response, Stream Event Protocol |
| RFC-0003 | Agent Run, Turn, Step, Context Snapshot, Checkpoint, Handoff |
| RFC-0004 | Plugin Lifecycle, Plugin Version, Migration |
| RFC-0005 | Multi-Agent Task, Workflow, Coordination, Handoff |
| RFC-0006 | Execution Session, Security Audit, Capability, Reconciliation |
| RFC-0007 | Memory Record, Episode, Knowledge Graph, Consolidation |
| RFC-0008 | Definition, Definition Snapshot, DSL, Live Programming |

### 22.1 RFC-0003

The Agent Runtime no longer treats in-memory Agent Run state as the sole state.

Runs, Turns, Steps, and Checkpoints must be managed through the Persistence Service.

During recovery, state is reconstructed through Snapshot + Event Replay.

### 22.2 RFC-0004

Plugins must declare:

- Persistence Schema Dependency.
- Migration Requirements.
- Event Schema Version.
- Recovery Compatibility.
- Shutdown Behavior.

Durable session metadata records effective plugin composition (plugin IDs,
versions, service providers, and contract versions) so replay, fork, export,
and import can validate or migrate the composition. Uninstalling a Plugin must
not delete historical data still referenced by Agent Runs or Definition
Snapshots.

### 22.3 RFC-0005

Multiple Agents share the Task Store and Event Infrastructure.

Task Ownership, Leases, Handoffs, and Recovery must be persisted.

### 22.4 RFC-0006

Execution Results and Session states must be able to correspond to Agent Steps.

Unknown Outcomes must enter Reconciliation and must not be bypassed through ordinary Agent Retry.

### 22.5 RFC-0007

Memory Persistence uses the same database infrastructure, but Memory Lifecycle, Scope, Retention, and Retrieval are still managed by RFC-0007.

### 22.6 RFC-0008

Definition Snapshots serve as immutable dependencies of Agent Runs.

When Live Programming activates a new version, it does not change the Definition Snapshot of existing Runs.

---

## 23. ASDF System Layout

These systems are implementation substrate; runtime persistence and session
capabilities are exposed through `:core/session` and `:core/persistence` core
plugins, with durable backends supplied by provider plugins. Recommended:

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

Recommended split of ASDF Systems:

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

The core Persistence Protocol should not depend on PostgreSQL implementation details.

The PostgreSQL Adapter is the initial default implementation.

---

## 24. Testing Strategy

### 24.1 Unit Tests

Must cover:

- Event Serialization.
- Event Schema Validation.
- Event Upcasting.
- Aggregate Version.
- State Transition Validation.
- Checkpoint Serialization.
- Checkpoint Hash Verification.
- Definition Snapshot Verification.
- Idempotency Key.
- Recovery Decision.
- Event Replay.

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

Require that no partial commits occur across state, events, and Outbox.

### 24.3 Crash Recovery Tests

Must simulate:

**Scenario A: Crash in the middle of a Run**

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

Expected: the Run can recover from the latest valid Checkpoint.

**Scenario B: External Tool has executed, but the result is not persisted**

```text
Tool Request
External Side Effect Completed
Lisp Image Crashed
Runtime Restarted
Reconciliation
```

Expected: unknown side effects must not be automatically re-executed.

**Scenario C: Crash before Outbox publication**

```text
State Updated
Event Appended
Outbox Inserted
Transaction Committed
Lisp Image Crashed
```

Expected: after restart, the Dispatcher can continue delivery.

**Scenario D: Duplicate Event delivery**

Expected: the Inbox ensures the consumer's database state is not updated twice.

**Scenario E: Definition has been upgraded**

```text
Run A Uses Definition V1
Definition V2 Activated
Runtime Restarted
Run A Recovered
Run B Created
```

Expected: Run A uses V1; Run B uses V2.

**Scenario F: Runtime Lease expires**

Expected: an old Runtime that has lost its Lease cannot continue committing authoritative state changes.

**Scenario G: Corrupted Checkpoint**

Expected: after Hash verification fails, select the previous valid Checkpoint or enter Manual Intervention.

### 24.4 Property-Based Tests

Recommended verification:

- Aggregate Version increases monotonically.
- Event Sequence increases monotonically.
- Event Log has no overwrites.
- Replay results are consistent with the corresponding state projection.
- Repeated processing of the same Event does not change the final result.
- Definition Snapshot content Hash is stable.
- Checkpoint Restore does not introduce illegal states.
- Uncertain external side effects are never silently judged as failures.

---

## 25. Implementation Roadmap

### Phase 1: PostgreSQL Persistence Foundation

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

### Phase 3: Checkpoint

Implement:

- Checkpoint Serializer.
- Checkpoint Store.
- Artifact Reference.
- Hash Verification.
- Snapshot Restore.

Acceptance:

- Agent Runs can save and restore Checkpoints.
- Does not depend on Lisp Object Memory Layout.
- Corrupted Checkpoints can be detected.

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

### Phase 5: Recovery Manager

Implement:

- Runtime Epoch.
- Runtime Lease.
- Incomplete Run Scan.
- Task Recovery.
- Checkpoint Recovery.
- Event Replay.
- External Execution Reconciliation.

Acceptance:

- Recoverable Runs can be recovered after Lisp Image restart.
- Uncertain external executions enter Reconciliation.
- Incompatible Snapshots are not silently loaded.

### Phase 6: Hardening

Implement:

- Crash Injection Tests.
- Recovery Dashboard.
- Audit Integrity.
- Retention Policy.
- Backup and Restore.
- Database Failover Tests.

Acceptance:

- Can pass complete fault injection tests.
- After PostgreSQL backup and restore, Event, Checkpoint, and Run states remain consistent.
- The Recovery Manager can identify unrecoverable work and provide explicit reasons.

---

## 26. Operational Requirements

### 26.1 Backup

The initial deployment must have:

- PostgreSQL periodic backups.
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
- PostgreSQL.
- Local Artifact Store.
- One Recovery Manager.
- One Outbox Dispatcher.
- One Task Scheduler.
- Optionally multiple controlled Worker Processes.

Kafka, a standalone Event Store, or distributed microservices are not needed.

---

## 27. Acceptance Criteria

Completion of the RFC-0009 implementation must satisfy:

1. Agent Runs, Tasks, Turns, and Steps have persistent identities.
2. Run state and event records can be committed in the same transaction.
3. The Event Log is Append-only.
4. Outbox can reliably recover delivery.
5. Inbox can prevent duplicate database state updates.
6. Aggregate Version can detect concurrency conflicts.
7. Checkpoints are versioned, verifiable, and recoverable data structures.
8. Definition Snapshots are immutable and can be verified through Hashes.
9. Agent Runs can recover across Lisp Image restarts.
10. Event Replay does not re-execute historical external side effects.
11. Unknown external execution outcomes enter `INDETERMINATE` or Reconciliation.
12. Runtime Lease can prevent an old Runtime that has lost ownership from continuing to commit authoritative state.
13. The Recovery Manager can scan and recover unfinished Runs and Tasks.
14. Schema Migration and Event Schema Versioning are independent of each other.
15. Reference relationships among Artifacts, Events, Checkpoints, and Snapshots can be audited.
16. Crash Injection Tests can cover the main transaction and recovery failure windows.

---

## 28. Final Design Decisions

This RFC establishes the following architectural decisions:

1. PostgreSQL is the initial sole authoritative persistence database.
2. A hybrid model of Relational State + Append-only Event Log is adopted.
3. Not all business objects are required to use full Event Sourcing.
4. State changes, Event Log writes, and Outbox writes must be committed in the same transaction.
5. The Event Bus is not an authoritative persistence source.
6. Outbox uses At-least-once Delivery.
7. Inbox uses persistent deduplication.
8. Exactly-once external side effects are not promised.
9. Agent Runs recover using Checkpoint + Event Replay.
10. Replay only restores deterministic state and does not re-execute external side effects.
11. Definition Snapshots are immutable, and Agent Runs pin a reference to a Snapshot.
12. The Recovery Manager is responsible for recovery across Lisp Images.
13. Runtime Lease and Epoch are used to manage running ownership.
14. Unknown external execution outcomes must enter Reconciliation.
15. CLOS objects can be reconstructed, but in-memory Lisp Image state must not be treated as persistent fact.
16. The Artifact Store and PostgreSQL are associated through stable References and Hashes.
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

**Core principle: The Lisp Image can restart at any time, but the identity, state, event history, Definition Versions, and recovery basis of Agent Runs must persist continuously.**

---

## 29. Future RFCs

Recommended follow-up designs:

- **RFC-0010: Lisp Image Lifecycle, Live Programming and Development Environment**: Defines the long-running Lisp Image, REPL, Live Programming, controlled code loading, hot reload, Runtime Introspection, and development environment.
- **RFC-0011: Observability, Tracing, Evaluation and Agent Quality**: Defines Metrics, Tracing, Logging, Agent Evaluation, Replay-based Testing, Benchmark, and quality evaluation systems.
- **RFC-0012: Runtime Deployment, Operations and High Availability**: Defines multi-process deployment, Worker Pool, database high availability, backup and restore, and operational maintenance strategies.