# RFC-0011: Multi-Agent Orchestration and Coordination

| Field | Value |
| --- | --- |
| RFC | 0011 |
| Title | Multi-Agent Orchestration and Coordination |
| Status | Draft |
| Implementation | Refactored |
| Category | Orchestration / Coordination |
| Version | 0.1.0 |
| Depends On | RFC-0003, RFC-0004, RFC-0005, RFC-0007, RFC-0008, RFC-0009, RFC-0010, RFC-0015, RFC-0023, RFC-0028 |
| Related RFCs | RFC-0001, RFC-0006, RFC-0012, RFC-0014, RFC-0021, RFC-0024 |
| Target Runtime | Common Lisp / SBCL |
| Object Model | CLOS |
| Persistence | Persistence service/protocol (PostgreSQL is the initial default backend provider) |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition; shared Runtime, multi-Agent, task-oriented Orchestration |

---

# 1. Abstract

This RFC defines the Multi-Agent Orchestration and Coordination architecture of AILisp Harness.

The goal is to enable multiple Agents to run independently within a shared Runtime and to complete complex tasks through a unified Task, Message, Handoff, and Coordination Protocol.

The system must support:

1. Management of multiple Agent Definitions and concurrent Runs.
2. Agent registration and discovery.
3. Agent identity, role, and capability description.
4. Shared Runtime and independent Agent Context.
5. Task creation, decomposition, assignment, and scheduling.
6. Agent-to-Agent message communication.
7. Agent Handoff and control transfer.
8. Multi-Agent collaboration patterns.
9. Agent Supervisor and failure recovery.
10. Parallel execution and resource coordination.
11. Result aggregation and conflict resolution.
12. Multi-Agent lifecycle management.
13. Persistence and observability of the collaboration process.

This RFC does not require multiple Agents to use different models. Multiple Agents may use the same model, or may use different Model Providers, model parameters, Tools, Memory, and Execution Backends.

**The core of Multi-Agent is the division of work and coordination of control flow among multiple independent execution entities, not simply increasing the number of model calls.**

---

# 2. Design Principles

## 2.1 Shared Runtime, Independent Agents

Multiple Agents share infrastructure:

- Runtime Context.
- Model Gateway.
- Tool Registry.
- Memory Service.
- Execution Backend.
- Event System (RFC-0004).
- Scheduler.
- Persistence.
- Security Manager.
- Observability.

However, each Agent maintains an independent:

- Agent Definition.
- Agent Definition (immutable, RFC-0009).
- Agent Context / Run (RFC-0007/RFC-0009).
- Capabilities.
- Working Memory.
- Conversation History.
- Budget.
- Execution State.

Shared services do not imply shared internal state.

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

Agents communicate through the Message Protocol.

Directly modifying the internal state of other Agents is prohibited by default.

For example, Agent A must not directly modify Agent B's:

- Conversation History.
- Scratchpad.
- Internal State.
- Active Run.
- Tool Execution State.

Information that must be shared should be conveyed through explicit Message, Task Result, or shared resource interfaces.

## 2.3 Task-oriented Execution

Complex work should be modeled as Tasks, rather than as an endlessly growing Agent Conversation.

Each Task should have:

- Task ID.
- Task Type.
- Input Schema.
- Output Schema.
- Dependencies.
- Assigned Agent.
- Execution State.
- Deadline.
- Budget.
- Retry Policy.
- Result.
- Error Information.

Agents are responsible for executing tasks, while the Orchestrator is responsible for managing the relationships between tasks.

## 2.4 Explicit Control Flow

Collaboration between Agents must use explicit control-flow operations:

- Dispatch.
- Delegate.
- Message.
- Handoff.
- Await.
- Join.
- Cancel.
- Retry.
- Escalate.
- Complete.

Actual task transfer cannot be represented merely by an Agent describing in natural language that "I have handed the task to another Agent".

## 2.5 Bounded Autonomy

The autonomy of each Agent must be constrained by:

- Agent Capability.
- Task Scope.
- Runtime Policy.
- Budget.
- Deadline.
- Tool Authorization.
- Delegation Policy.
- Recursion Depth.

An Agent may propose task decompositions and delegation suggestions, but whether delegation is permitted is decided by Orchestrator Policy.

---

# 3. Scope

## 3.1 In Scope

This RFC defines:

- Multi-Agent Runtime.
- Agent Registry.
- Agent Descriptor.
- Agent Group.
- Agent Supervisor.
- Task Graph.
- Task Scheduler.
- Task Assignment.
- Agent Message Protocol.
- Message Router.
- Handoff.
- Delegation.
- Coordination Strategies.
- Parallel Execution.
- Result Aggregation.
- Conflict Resolution.
- Shared Resource Coordination.
- Failure Recovery.
- Multi-Agent Persistence.
- Observability.

## 3.2 Out of Scope

| Area | Specification |
|---|---|
| Single-Agent Run lifecycle and Run Manager | RFC-0007 |
| Agent Definition/Registry, Agent Loop, Context Management | RFC-0009 |
| Task entity and Task lifecycle/state machine | RFC-0010 |
| Plugin Packaging/Plugin Manager | RFC-0008 |
| Plugin lifecycle semantics | RFC-0003 |
| Model Provider and Message IR | RFC-0006 |
| Tool execution pipeline | RFC-0003 / RFC-0022 |
| Identity, Authorization, Capability, Trust | RFC-0023 |
| Memory data model | RFC-0013 |
| Execution Backend and isolation behavior | RFC-0012 |
| DSL and macros | RFC-0014 |
| Persistence storage substrate | RFC-0015 |
| Execution checkpoint/undo/recovery semantics | RFC-0028 |
| Event System and Service Registry | RFC-0004 |

This RFC defines the Multi-Agent collaboration layer and does not reimplement the single-Agent Runtime.

---

# 4. Terminology

| Term | Definition |
|---|---|
| Agent | An independent intelligent execution entity |
| Agent Run | One bounded execution of an immutable Agent Definition (RFC-0007); no mutable Agent Instance is part of the target model |
| Agent Group | A set of Agents with an explicit collaboration relationship |
| Agent Supervisor | A component that manages Agent operation and failure recovery |
| Orchestrator | A control component responsible for coordinating multiple Agents and Tasks |
| Coordinator | The coordination role responsible for a specific collaborative task |
| Task | A unit of work with an explicit objective and result |
| Task Graph | A dependency graph among Tasks |
| Task DAG | A directed task graph without cyclic dependencies |
| Task Assignment | The assignment relationship between a Task and an Agent |
| Message | A structured communication message between Agents |
| Message Router | A message routing component |
| Handoff | An explicit transfer of control between Agents |
| Delegation | An Agent entrusting a subtask to another Agent |
| Join | Waiting for the results of multiple parallel Tasks |
| Aggregation | Merging multiple results into a unified result |
| Shared Context | Controlled shared information accessible to multiple Agents |
| Agent Session | A single multi-Agent collaboration session |
| Workflow | An executable structure describing the task execution flow |

The following must be distinguished:

- Agent: who performs the work.
- Task: what work needs to be done.
- Run: a single execution of an Agent.
- Message: how Agents communicate.
- Workflow: the flow by which Tasks are organized.
- Orchestrator: who is responsible for coordination.

---

# 5. Architecture Overview

In the All-Plugin Architecture (RFC-0008), the Multi-Agent Runtime
components below are service-provider domains composed as built-in core plugins
in the bootstrap-host plugin tree, not hardwired modules. `:core/agent-registry`
(immutable Agent Definitions), `:core/agent-loop` (replaceable execution loop),
`:core/run-manager` (bounded Run lifecycle), `:core/skills`, `:core/workflow`,
`:core/orchestration-scheduler`, `:core/subagent-manager`, and
`:core/orchestration` publish kernel service contracts consumed through scoped
lookups. Consumers MUST depend on those service contracts, not concrete
implementation classes. The legacy agent-manager core plugin/contract is
retired under the RFC-0007/RFC-0009 target contracts.

## 5.1 Main Components

The Multi-Agent Runtime consists of the following components:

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
           Agent Runtime (RFC-0009)
                          |
                  Shared Runtime Services
                          |
       +------------------+------------------+
       |                  |                  |
   Model Gateway      Tool Runtime       Memory Service
```

## 5.2 Component Responsibilities

### Agent Registry

Manages immutable Agent Definitions, lookup, and Agent Capability/Availability metadata through `:agent-registry`; bounded Run lifecycle is owned by `:run-manager` (RFC-0007).

### Agent Factory

Resolves Agent Definitions from `:agent-registry` and delegates execution creation to `:agent-loop`/`:run-manager` contracts.

### Task Coordinator

Responsible for task decomposition, assignment, dependency management, and result aggregation.

### Task Scheduler

Responsible for execution queues, concurrency, priority, and resource scheduling.

### Message Router

Responsible for message delivery, routing, correlation, and reliability.

### Agent Supervisor

Responsible for Agent health status, run monitoring, exception recovery, and lifecycle coordination through `:run-manager` and orchestration contracts.

### Orchestrator

Responsible for controlling the entire multi-Agent collaboration flow.

### Agent Runtime

The execution runtime of Agent Runs, defined by RFC-0007 and RFC-0009.

---

# 6. Agent Descriptor and Registry

## 6.1 Agent Descriptor

An Agent must have a machine-readable capability description.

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

A Descriptor is the basis for discovering and selecting Agents and does not contain an Agent's private runtime state.

## 6.2 Agent Registry

```lisp
(defclass agent-registry ()
  ((definitions
    :initform (make-hash-table :test #'equal)
    :reader agent-registry-definitions)

   (lock
    :initform (bt:make-lock "agent-registry")
    :reader agent-registry-lock)))
```

Core interfaces for the orchestration-facing view of `:agent-registry` (the authoritative immutable Definition registry contract is RFC-0009):

```lisp
(defgeneric register-agent-definition (registry definition))

(defgeneric unregister-agent-definition (registry agent-id version))

(defgeneric find-agent-definition (registry agent-id &key version))

(defgeneric discover-agents (registry
                             &key capabilities task-type availability))

(defgeneric list-agent-definitions (registry &key capability status))
```

Active execution discovery MUST query RFC-0007 `:run-manager`; RFC-0011 MUST NOT keep a second mutable instance registry or mutable Agent State.

The target contract boundary is: `:agent-registry` owns immutable Agent Definitions and lookup/selection metadata, `:agent-loop` owns the replaceable execution strategy, and `:run-manager` owns bounded Run state and transitions. Orchestration may keep lightweight participant/instance references bound to Run IDs, but MUST NOT duplicate Run lifecycle state or recreate the retired `:agent-manager` authority.

## 6.3 Agent Selection

Agent Selection determines the target Agent based on the following factors:

1. Task Type.
2. Required Capabilities.
3. Agent Definition/Participant availability (RFC-0009).
4. Active Run state and load queried through RFC-0007 `:run-manager` (no mutable Agent State).
5. Current Load.
6. Resource Requirements.
7. Execution Budget.
8. Security Policy.
9. Routing Policy.

Agent selection must not rely solely on similarity of natural-language descriptions.

Semantic matching may serve as a candidate discovery mechanism, but the final choice must pass Capability and Policy Validation.

---

# 7. Agent Group

## 7.1 Definition

An Agent Group is a set of Agents with an explicit collaboration boundary.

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

Initially supported:

- Static Group: membership is fixed.
- Dynamic Group: members are selected dynamically based on the task.
- Hierarchical Group: a Coordinator and Worker hierarchy exists.
- Peer Group: members collaborate as peers.

## 7.3 Group Membership

Membership relationships must be explicit:

- Agent ID.
- Agent Role.
- Group Membership.
- Allowed Capabilities.
- Communication Policy.
- Task Assignment Policy.

An Agent may belong to multiple Groups, but its permissions in different Groups must not automatically merge into higher permissions.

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

Stopping a Group does not necessarily destroy its member Agents.

The Group's lifecycle control over its Agents must be explicitly determined by Group Policy.

---

# 8. Task Coordination Model

## 8.1 Task Entity Ownership (RFC-0010)

The Task entity, identity, lifecycle/state machine, dependencies, completion
criteria, and Session/Workspace/Artifact associations are owned by RFC-0010
(`ailh-task`). RFC-0011 MUST NOT define a parallel `agent-task` class, Task
state machine, or Task table; Multi-Agent coordination operates on RFC-0010
Task IDs through the Task domain service.

RFC-0011 adds only coordination-level concepts on top of RFC-0010:

- Task Graph / Task DAG over Task IDs.
- Task Assignment (Task ID + Agent Definition ID + Run/Scope intent).
- Decomposition plans and validation.
- Scheduling/priority/availability policy.
- Coordination strategies and result aggregation.

The legacy `agent-task`/Task state-machine definitions are removed; the
canonical Task state model and `transition-task-state` belong to RFC-0010.

## 8.2 Task Assignment and Ownership

A Task Assignment binds an RFC-0010 Task to an RFC-0009 Agent Definition and a
RFC-0007 Run through `:run-manager`; it MUST NOT mutate an Agent Instance.
Task ownership/lease records are persisted through RFC-0015 and coordinated by
RFC-0011/RFC-0028 recovery boundaries.

## 8.3 Task Hierarchy

Complex tasks can be decomposed into subtasks:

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

The relationship between Task Parent and Child must remain explicit.

After a subtask completes, the parent task decides whether it can proceed according to its Aggregation Policy.

## 8.4 Task DAG

Dependencies can be established between tasks:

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

The Scheduler may only execute Tasks whose required dependencies have all completed.

The Task Graph must be a DAG by default.

Cyclic dependencies must be detected and rejected before execution.

Explicit Loop Workflows may be supported in the future, but loops must have termination conditions, iteration budgets, and maximum execution counts, and must not be implemented implicitly through ordinary Task Dependencies.

---

# 9. Task Coordinator

## 9.1 Responsibilities

The Task Coordinator is responsible for:

- Creating Tasks.
- Decomposing Tasks.
- Establishing dependencies.
- Selecting execution Agents.
- Creating Task Assignments.
- Monitoring execution status.
- Handling failures and retries.
- Aggregating Task Results.
- Determining whether the Root Task is complete.

The Coordinator may be implemented by a dedicated Agent or by a deterministic program.

**It is recommended to use a deterministic Orchestrator by default to manage execution control flow, with LLM Agents proposing task decompositions, selection suggestions, and result interpretation.**

LLM output must not directly determine unvalidated task execution and permission allocation.

## 9.2 Task Decomposition

Task decomposition interfaces:

```lisp
(defgeneric decompose-task (coordinator task context))

(defgeneric validate-task-plan (coordinator plan))

(defgeneric commit-task-plan (coordinator plan))
```

Task decomposition result:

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

A Task Plan must undergo:

1. Schema Validation.
2. Dependency Validation.
3. Cycle Detection.
4. Capability Validation.
5. Budget Validation.
6. Policy Validation.

Only after validation passes may it be committed for execution.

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

A Task has only one Active Assignment by default.

When parallel competition, voting, or multi-model review is required, multiple independent Child Tasks should be created rather than allowing a single Task to be modified simultaneously by multiple Agents.

---

# 10. Task Scheduler

## 10.1 Responsibilities

The Scheduler manages:

- Ready Queue.
- Priority Queue.
- Concurrency Limits.
- Resource Constraints.
- Deadline.
- Retry.
- Cancellation.
- Waiting Tasks.
- Agent Availability.

## 10.2 Scheduling Policy

The initial implementation supports:

- FIFO.
- Priority-based.
- Capability-based.
- Deadline-aware.
- Resource-aware.

Recommended:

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

The following must be configured:

- Maximum number of active Agents in the Runtime.
- Maximum number of active Tasks in the Runtime.
- Maximum number of concurrent Runs per Agent.
- Maximum number of concurrent Tasks per Agent Group.
- Maximum number of concurrent Tool calls.
- Maximum number of concurrent Model Gateway requests.
- Maximum number of concurrent Execution Backend executions.

These limits should be enforced jointly by the Scheduler and each resource service.

Concurrency must not be controlled solely by asking the model to limit it through Agent Prompts.

## 10.4 Resource Reservation

A Task may declare resource requirements:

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

The Scheduler performs resource checks before assignment.

When resources are insufficient:

- Keep in the queue.
- Lower priority.
- Re-select an Agent.
- Reject the task.

The specific policy is determined by the Scheduling Policy.

---

# 11. Agent-to-Agent Message Protocol

## 11.1 Design

Inter-Agent communication uses an independent structured Message Protocol.

This protocol is different from the Model Message IR of RFC-0006.

RFC-0006 defines model input/output messages.

RFC-0011 defines control messages and collaboration messages between Agents.

The two can be converted through explicit Adapters, but must not be mixed into a single data structure.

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

Initially supported:

| Type | Purpose |
|---|---|
| `:request` | Request another Agent to perform work |
| `:response` | Return the result of a request |
| `:inform` | Notify information |
| `:delegate` | Delegate a subtask |
| `:handoff` | Transfer control |
| `:accept` | Accept a task |
| `:reject` | Reject a task |
| `:progress` | Progress notification |
| `:question` | Request additional information |
| `:cancel` | Cancel a task |
| `:interrupt` | Interrupt execution |
| `:error` | Error notification |
| `:result` | Final result |
| `:ack` | Message acknowledgement |

## 11.4 Message Payload

The Payload must have an explicit Schema.

Example:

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

For actual persistence and cross-process transport, versioned DTOs should be used.

Arbitrary CLOS Objects must not be transmitted directly as network messages.

## 11.5 Message Delivery Semantics

The initial version adopts:

- At-least-once Delivery.
- Idempotent Message Handling.
- Explicit Acknowledgement.
- Correlation ID.
- Message Expiration.
- Duplicate Detection.

Exactly-once Delivery is not guaranteed.

The message recipient must be able to identify duplicate messages.

## 11.6 Message Ordering

Message ordering is guaranteed only within an explicit Ordering Scope.

Recommended:

- Same Conversation ID: ordered by Sequence.
- Same Task ID: ordered by Task Event Sequence.
- Different Tasks: no global ordering guarantee.

Global event ordering across Agents should be expressed through the persistent sequence or logical ordering information of the Event Log, rather than depending on thread execution order.

---

# 12. Message Router

## 12.1 Responsibilities

The Message Router is responsible for:

1. Agent address resolution.
2. Group address resolution.
3. Message Validation.
4. Capability Validation.
5. Message Delivery.
6. Acknowledgement.
7. Retry.
8. Duplicate Detection.
9. Expiration.
10. Correlation.
11. Dead Letter Handling.

## 12.2 Routing Targets

Supported:

- Direct Agent Routing.
- Group Routing.
- Task-based Routing.
- Capability-based Routing.
- Coordinator Routing.
- Broadcast.
- Multicast.

Broadcast and Multicast must be restricted by permissions and message scope; broadcasting to all Agents must not be the default.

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

The initial version does not require an independent message server.

It can be implemented based on the RFC-0004 Event System plus a durable message/event-store plugin over RFC-0015 persistence protocols (PostgreSQL initial default provider):

```text
Agent A
   |
   v
Message Router
   |
   v
Message Store / RFC-0004 Event System
   |
   v
Message Router
   |
   v
Agent B
```

When the system scales to multiple processes and remote Workers, the Message Transport can be replaced with NATS, RabbitMQ, or another messaging system.

The Agent Message Protocol must not depend on any specific message middleware.

---

# 13. Delegation and Handoff

## 13.1 Delegation

Delegation means that an Agent entrusts a subtask to another Agent.

Delegation does not necessarily transfer control of the parent Agent.

For example:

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

The parent Agent may continue performing other work or enter a waiting state.

Delegation must create a formal Task Assignment.

## 13.2 Handoff

Handoff means the transfer of execution control from one Agent Run to another Agent Run.

Handoff must follow RFC-0009.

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

## 13.3 Handoff Coordination Request

The handoff transfer object and validation/acceptance/timeout contract are owned
by RFC-0009. RFC-0011 supplies only coordination metadata around that contract:
source/target Agent Definition references, orchestration policy, group/context
references, and target selection. RFC-0011 MUST NOT define a second handoff
transfer struct or lifecycle.

Handoff orchestration MUST preserve RFC-0023 authorization/delegation checks,
RFC-0007 Run creation/suspension, and RFC-0028 checkpoint/recovery boundaries;
context transfer MUST pass only permitted references and MUST NOT copy Secrets
or broaden capabilities.

## 13.4 Handoff vs Delegation

| Aspect | Delegation | Handoff |
|---|---|---|
| Creates a subtask | Yes | Usually creates or associates a task |
| Source Agent continues running | May | Paused by default |
| Control is transferred | Not necessarily | Yes |
| Requires a Checkpoint | Depends | Mandatory |
| Returns a result | Usually required | Per Contract |
| Resumes the source Run | Not necessarily | Optional |

---

# 14. Coordination Strategies

Multi-Agent collaboration must not be limited to a single fixed collaboration pattern.

RFC-0011 defines a unified Coordination Strategy Interface.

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

Sequential execution.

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

Applicable to:

- Research Pipeline.
- Code Review Pipeline.
- Multi-stage Analysis.
- Sequential Validation.

Characteristics:

- Easy to debug.
- Explicit execution order.
- Suitable for work with strong dependencies.

## 14.3 Parallel

Parallel execution.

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

Applicable to:

- Multi-source research.
- Multi-perspective analysis.
- Independent subtasks.
- Parallel data processing.

Concurrency and budget limits must be configured.

## 14.4 Hierarchical

Hierarchical collaboration.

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

Applicable to:

- Complex task decomposition.
- Multi-stage workflows.
- Large-scale Agent Teams.

The Coordinator is responsible for scheduling, and Team Leads are responsible for local coordination.

## 14.5 Supervisor-Worker

The Supervisor assigns tasks, and Workers execute independently.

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

Applicable to:

- Parallelizable tasks.
- Batch processing.
- Code generation and testing.
- Data analysis.

The Supervisor should not repeatedly re-plan all tasks without a clear benefit.

## 14.6 Debate / Review

Multiple Agents independently propose conclusions, which are then validated through a review process.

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

Applicable to:

- Evaluation of complex technical solutions.
- Risk analysis.
- Code review.
- Multi-hypothesis validation.

It must be avoided to mistake multiple Agents that use the same model, the same context, and the same retrieval sources for independent evidence.

## 14.7 Blackboard

Multiple Agents collaborate through a controlled shared workspace.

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

The Blackboard stores structured intermediate artifacts, not arbitrary shared internal Scratchpads.

Each Artifact must have:

- ID.
- Version.
- Owner.
- Access Policy.
- Schema.
- Provenance.
- Created At.
- Updated At.

Updates must use version checks or other concurrency control mechanisms.

## 14.8 Dynamic Collaboration

The Orchestrator dynamically adjusts participating Agents based on task state.

Allowed:

- Adding Agents.
- Removing idle Agents.
- Reassigning tasks.
- Raising priority.
- Triggering human approval.
- Changing the Aggregation Policy.

However, dynamic changes must leave an auditable record.

---

# 15. Result Aggregation

## 15.1 Aggregation Model

After multiple Tasks complete, the Coordinator aggregates the results according to the Aggregation Policy.

```lisp
(defgeneric aggregate-results (aggregator tasks context))
```

Initially supported:

- Concatenate.
- Structured Merge.
- Priority Selection.
- Voting.
- Consensus.
- Reviewer Approval.
- Custom Aggregator.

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

Confidence is auxiliary information either self-reported by Agents or computed by policy; it is not a calibrated probability guarantee.

Result credibility must not be determined solely by Agent self-reported Confidence.

## 15.3 Result Validation

Before aggregation, must:

1. Validate the output Schema.
2. Validate the Task ID.
3. Validate the result source.
4. Validate Artifact References.
5. Check for duplicate results.
6. Check for stale results.
7. Check result completeness.

## 15.4 Conflict Resolution

When multiple Agents produce conflicting outputs, the following may be used:

- Re-run.
- Additional Research.
- Reviewer Agent.
- Evidence-based Ranking.
- Human Approval.
- Explicit Conflict Report.

Facts must not be determined by simple majority voting by default.

For factual tasks, source quality, evidence, and independent verification should take precedence over vote count.

---

# 16. Shared Context and Blackboard

## 16.1 Context Separation

Three kinds of Context must be distinguished:

**Private Agent Context**

Belongs only to a specific Agent Definition/Context or Run as appropriate.

**Task Context**

Belongs to a specific Task and is accessible to authorized participants.

**Shared Group Context**

Belongs to an Agent Group and follows the Group Access Policy.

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

Sharing Context between Agents must go through explicit operations:

```lisp
(defgeneric publish-task-artifact (store task-id artifact))

(defgeneric retrieve-task-artifact (store task-id artifact-id))

(defgeneric share-agent-context (source target policy))

(defgeneric create-shared-context (group-id))

(defgeneric update-shared-context (context artifact
                                   &key expected-version))
```

Shared objects must undergo Schema Validation and Access Control.

## 16.3 Context Consistency

Initially adopted:

- Immutable Snapshot.
- Versioned Artifact.
- Optimistic Concurrency Control.
- Explicit Merge.

A shared-memory model in which multiple Agents directly modify the same mutable Lisp Object is not adopted.

## 16.4 Prompt Injection Boundary

Messages and Artifacts from other Agents are also external input.

Trust must not be granted automatically merely because the sender is an Agent in the same system.

Every shared piece of content must retain its source, trust level, and permission information.

---

# 17. Agent Supervisor

## 17.1 Responsibilities

The Supervisor is responsible for:

- Agent Health Monitoring.
- Agent Lifecycle.
- Run Monitoring.
- Stuck Run Detection.
- Timeout Handling.
- Restart Policy.
- Task Recovery.
- Resource Monitoring.
- Failure Escalation.

## 17.2 Supervision Policy

Initially supported:

```text
:never-restart
:on-failure
:limited-retry
:restart-with-backoff
:manual-recovery
```

The Restart Policy must consider:

- The cause of failure.
- Whether irreversible side effects exist.
- Whether the current Task is recoverable.
- Whether the Checkpoint is valid.
- Whether the budget permits retry.

Failed Agents must not be restarted unconditionally.

## 17.3 Agent Failure

When an Agent fails:

1. Mark the Agent status.
2. Check the Active Run.
3. Save a Checkpoint.
4. Check the Active Task.
5. Determine whether the Task is recoverable.
6. Reassign or cancel the Task.
7. Notify the Coordinator.
8. Publish an event.

If an Agent crashes while performing external side effects, the Idempotency and Indeterminate Execution handling rules of RFC-0009 must be followed.

---

# 18. Budget and Resource Management

## 18.1 Hierarchical Budget

The Multi-Agent system must adopt hierarchical budgets.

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

A child budget must not exceed the parent's remaining budget.

## 18.2 Budget Dimensions

Supported:

- Model Input Tokens.
- Model Output Tokens.
- Model Requests.
- Tool Calls.
- Execution Time.
- Wall-clock Time.
- Memory.
- Network Usage.
- Child Task Count.
- Delegation Depth.
- Concurrent Runs.

## 18.3 Budget Allocation

The Coordinator may allocate budgets to child tasks.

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

All budgets should be metered uniformly by the Runtime.

Resource consumption must not rely solely on Agents reporting it themselves.

## 18.4 Delegation Depth

A maximum Delegation Depth is set by default.

For example:

```text
Coordinator
   |
   +---- Worker A
   |       |
   |       +---- Sub-worker A1
   |
   +---- Worker B
```

Exceeding the maximum depth must reject further delegation or require explicit policy approval.

---

# 19. Security and Capability Delegation

## 19.1 Agent Identity

Each Agent Definition (RFC-0009) and Run (RFC-0007) has an independent identity; there is no separate mutable Agent Instance identity.

It must include at least:

- Agent ID.
- Agent Type.
- Runtime ID.
- Session ID.
- Group Membership.
- Capability Grants.
- Security Principal.

Permission decisions must not rely solely on Agent Name.

## 19.2 Capability Delegation

When delegating tasks, only explicitly authorized Capabilities may be passed.

Permissions follow:

```text
Effective Child Capabilities
    =
Parent Capabilities
    INTERSECT
Delegation Policy
    INTERSECT
Target Agent Policy
```

A child Agent must not obtain permissions beyond the delegator's delegatable scope.

Higher permissions must go through an independent authorization process.

## 19.3 Tool Authorization

The model or Agent proposing a Tool Call does not mean the operation is authorized.

Every Tool Invocation must pass Capability Authorization by the Tool Runtime.

For irreversible or high-risk operations, user approval may be required.

## 19.4 Tenant Isolation

Agents, Tasks, Messages, Artifacts, and Memory of different Tenants must be isolated.

Sharing a Runtime does not mean sharing business data.

Any cross-Tenant communication must go through explicitly authorized shared interfaces.

---

# 20. Persistence and Recovery

## 20.1 Persistent Objects

Recommended for persistence:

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

The Message Router should support a persistent message queue.

Message delivery flow:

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

The Outbox / Inbox Pattern is recommended.

Message sending and business state updates should be coordinated through transactions or a reliable Outbox mechanism.

## 20.3 Task Recovery

After a process crash:

1. Read incomplete Tasks.
2. Check Task Assignments.
3. Read Agent Run Checkpoints.
4. Validate Runtime and Schema Versions.
5. Check incomplete Tool Executions.
6. Recover tasks that can be safely recovered.
7. Reconcile external side effects with uncertain state.
8. Notify the Supervisor and Coordinator.

Exactly-once Task Execution is not guaranteed.

The risk of duplicate side effects is reduced through Idempotency, Deduplication, and state reconciliation.

## 20.4 Event Sourcing Boundary

Agent Messages, Task Transitions, and Coordination Events may use an Append-only Event Log.

However, not all internal Run/Task state is required to use Event Sourcing; the
authoritative Task state machine is RFC-0010 and Run state is RFC-0007.

The initial version may use:

- Persistence Current State Records through RFC-0015 persistence protocols (PostgreSQL initial default provider).
- Append-only Lifecycle Event Tables.
- Checkpoint Snapshots.
- Outbox / Inbox.

It will be extended later based on actual recovery requirements.

---

# 21. API Design

## 21.1 Agent Registry API

```lisp
(register-agent-definition registry definition)

(find-agent-definition registry agent-id :version version)

(discover-agents registry
                 :capabilities '(:research :web-search))

(run-manager-create-run manager request context)
```

`find-agent-definition` and `discover-agents` consume immutable definitions via
RFC-0009 `:agent-registry`; execution creates Runs through RFC-0007
`:run-manager`. There is no `register-agent-instance` API.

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

The Handoff transfer contract, state transitions, and recovery boundaries are owned by RFC-0009 (handoff transfer) and RFC-0007/RFC-0028 (Runs/checkpoints); RFC-0011 owns only orchestration policy, target selection, and group/coordination context around that contract.

---

# 22. DSL

The Multi-Agent DSL should be built on top of the generic DSL foundation of RFC-0014.

Example:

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

Task Workflow:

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

The DSL is declarative configuration; it must not start Agents or execute tasks during macro expansion.

---

# 23. Example: Multi-Agent Research Workflow

Suppose a user submits:

> Research a technical field, analyze industry development, the competitive landscape, and technical risks, and generate a final research report.

It can be organized as:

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

Execution steps:

1. The Orchestrator creates the Root Task.
2. The Coordinator generates the Task Plan.
3. The Validator validates task dependencies and budgets.
4. The Scheduler assigns three Research Tasks.
5. The Agent Group executes in parallel.
6. The Message Router conveys progress and results.
7. The Task Coordinator collects results.
8. The Analysis Agent performs comprehensive analysis.
9. The Reviewer Agent validates conclusions and evidence.
10. The Aggregator generates the final report.
11. The Root Task is marked complete.

Each Agent has an independent Context, but shares authorized research results through Task Artifacts.

---

# 24. Error Handling

Recommended Conditions:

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

Recommended Restarts:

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

Restarts must undergo safety checks; operations with uncertain external side effects must not be retried automatically.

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

Recommended Trace structure:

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

All related events must include:

- Coordination Run ID.
- Task ID.
- Agent ID.
- Agent Run ID.
- Message ID (when applicable).
- Trace ID.
- Correlation ID.
- Causation ID.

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

Recommended:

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

Packages:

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

Dependency direction:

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

The Multi-Agent modules consume RFC-0009 Agent Definition/Context contracts and RFC-0007 Run contracts.

RFC-0009 must not depend in reverse on the Multi-Agent Orchestration implementation.

---

# 27. Concurrency Implementation

## 27.1 Initial Runtime

Recommended for the initial version:

- SBCL.
- Bordeaux-Threads.
- Shared Scheduler.
- PostgreSQL.
- RFC-0004 Event System.
- In-process Message Router.

There is no need to introduce an independent messaging cluster at the start.

## 27.2 Execution Model

Each Agent Run should be managed by the Scheduler.

```text
Task Scheduler
      |
      +---- Agent Run A
      |
      +---- Agent Run B
      |
      +---- Agent Run C
```

An Agent Run may use threads, a task queue, or a future asynchronous execution abstraction.

Do not bind an Agent to a specific permanent thread.

## 27.3 Shared State

Shared data must use an explicit synchronization strategy.

Relying on the following is prohibited:

- Unprotected shared Hash Tables.
- Directly modifying CLOS Slots across threads.
- Implicit dynamic variable propagation.
- Global mutable Conversation Context.

For cross-process collaboration, persistence of Tasks, Messages, and Artifacts must be used.

---

# 28. Testing Requirements

## 28.1 Unit Tests

Must test:

- Agent Registry.
- Agent Discovery.
- Capability Matching.
- Group Membership.
- Task coordination state mapping over RFC-0010 Tasks.
- Task Graph.
- Cycle Detection.
- Dependency Readiness.
- Task Assignment.
- Scheduler Ordering.
- Message Routing.
- Message Deduplication.
- Message Expiration.
- Message Acknowledgement.
- Handoff.
- Delegation.
- Parallel Execution.
- Result Aggregation.
- Budget Enforcement.
- Supervisor Restart Policy.
- Capability Delegation.

## 28.2 Integration Tests

At minimum include:

**Scenario A: Sequential Coordination**

After Agent A completes the task, it hands the result to Agent B.

**Scenario B: Parallel Coordination**

Three Agents complete independent subtasks in parallel, and the Coordinator aggregates the results.

**Scenario C: Failure Recovery**

After a Worker fails, the Supervisor recovers or reassigns the Task.

**Scenario D: Message Retry**

When a Message is delivered repeatedly, the Recipient does not repeatedly execute side effects.

**Scenario E: Handoff**

Agent A transfers control to Agent B, and Agent A is later resumed based on the result.

**Scenario F: Budget Enforcement**

Multiple child Agents consume a shared budget, and the system blocks further execution once the budget is exceeded.

**Scenario G: Security Isolation**

Agent A cannot read Agent B's private Context and cannot use unauthorized Tools.

**Scenario H: Crash Recovery**

After a Runtime crash, incomplete Tasks can be recovered, and external executions with uncertain state are handled correctly.

## 28.3 Load Tests

Test:

- Concurrent execution of multiple Agents.
- Enqueuing a large number of Tasks.
- High-throughput Message traffic.
- Frequent Agent creation and destruction.
- Task timeouts.
- Agent failure storms.
- Shared Resource Contention.
- A large number of Artifact references.

Performance targets should be determined based on real benchmarks after implementing Phase 1, rather than setting unfounded throughput metrics in advance.

---

# 29. Acceptance Criteria

The completed implementation of RFC-0011 must satisfy:

1. Multiple Agent Definitions and concurrent Runs can share the Runtime.
2. Each Run has an independent Context/Scope/Run state; Agent Definitions remain immutable.
3. Agent Registry and Capability Discovery are supported.
4. Static and Dynamic Agent Groups are supported.
5. Task creation, decomposition, and assignment are supported.
6. Task DAG and cyclic dependency detection are supported.
7. Dependency-driven Task Scheduling is supported.
8. Parallel and sequential execution are supported.
9. Structured Agent-to-Agent Messages are supported.
10. Message Routing, Acknowledgement, and Deduplication are supported.
11. Delegation is supported.
12. Handoff is supported.
13. Multiple Coordination Strategies are supported.
14. Result Aggregation and Conflict Resolution are supported.
15. Shared Task Artifacts are supported.
16. Agent Supervisor is supported.
17. Hierarchical Budgets are supported.
18. Capability Delegation is supported.
19. Task and Message persistence are supported.
20. Crash Recovery is supported.
21. Complete Trace and Event Observability are supported.
22. No dependency on a specific Model Provider.
23. No dependency on a specific Message Broker.
24. Agents are not allowed to collaborate by directly modifying the internal state of other Agents or Runs.
25. No mutable Agent Instance/Agent State registry or duplicate Task state machine is exposed; Task lifecycle is RFC-0010 and Run lifecycle is RFC-0007.

---

# 30. Implementation Roadmap

Core orchestration, workflow, scheduler, skills, and subagent capabilities are
provided as built-in core plugins; the phases below retain their original scope,
including distributed collaboration.

It is recommended to implement in five phases.

## Phase 1: Basic Multi-Agent Runtime

Implement:

- Agent Registry.
- Agent Factory.
- Agent Group.
- Shared Runtime Integration.
- Basic Agent Supervisor interfaces.

Acceptance:

Multiple independent Agents can be created and run within a single Runtime.

## Phase 2: Task Orchestration

Implement:

- Task Coordination Model over RFC-0010 Task.
- Task DAG.
- Task Scheduler.
- Task Assignment.
- Task Coordinator.

Acceptance:

A Root Task can be decomposed into multiple subtasks and executed according to dependencies.

## Phase 3: Agent Messaging

Implement:

- Agent Message Protocol.
- Message Router.
- Message Store.
- Acknowledgement.
- Deduplication.
- Direct Routing.
- Group Routing.

Acceptance:

Multiple Agents can collaborate reliably through structured messages.

## Phase 4: Coordination Strategies

Implement:

- Sequential.
- Parallel.
- Hierarchical.
- Supervisor-Worker.
- Review.
- Result Aggregation.
- Blackboard.

Acceptance:

Complex tasks can be completed using different strategies.

## Phase 5: Reliability and Scale

Implement:

- Persistent Coordination.
- Crash Recovery.
- Advanced Supervisor.
- Dynamic Agent Selection.
- Resource-aware Scheduling.
- Remote Agent Worker.
- Distributed Message Transport.

Acceptance:

Cross-process and remote Agent collaboration is supported.

---

# 31. Final Architectural Decisions

| Area | Decision |
|---|---|
| Runtime | Shared Runtime |
| Agent Definition / Run State | Immutable RFC-0009 Agent Definition; Run lifecycle owned RFC-0007; no mutable Agent State |
| Execution | Independent Agent Run |
| Task Management | RFC-0010 Task domain + RFC-0011 coordination model |
| Task Dependencies | DAG |
| Coordination | Strategy Pattern |
| Agent Discovery | RFC-0009 Agent Definition Registry + capability/policy selection |
| Scheduling | Shared Scheduler |
| Communication | Structured Message Protocol |
| Message Delivery | At-least-once + Idempotency |
| Handoff | RFC-0009 handoff transfer contract; RFC-0011 orchestration policy |
| Shared Context | Versioned Artifacts |
| Aggregation | Pluggable Aggregator |
| Supervision | Agent Supervisor |
| Security | Capability Delegation |
| Persistence | RFC-0015 persistence service/protocol (PostgreSQL initial default provider) |
| Event System | RFC-0004 Event System/Dispatcher |
| Runtime Composition | All-Plugin Architecture: bootstrap host + service-driven plugin tree |
| Initial Deployment | In-process bootstrap host + service-driven All-Plugin tree |
| Future Deployment | Distributed Agent Workers |

---

# 32. Relationship to Previous RFCs

```text
RFC-0001: Runtime Architecture
       |
       +--------------------------------+
       |                                |
       v                                v
RFC-0003: Plugin Lifecycle        RFC-0006: Model Gateway
       |                                |
       +----------------+---------------+
                        |
                        v
                RFC-0009: Agent Runtime
                        |
                        v
             RFC-0011: Multi-Agent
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

The Multi-Agent system of AILisp Harness should follow this division of responsibilities:

- Agents are responsible for intelligent decision-making and concrete task execution.
- Tasks are responsible for expressing work objectives, inputs, outputs, and dependencies.
- The Scheduler is responsible for resource and execution scheduling.
- The Orchestrator is responsible for the collaboration flow.
- The Message Router is responsible for communication between Agents.
- The Supervisor is responsible for failure detection and recovery.
- The Runtime and bootstrap host provide shared infrastructure and plugin-tree
  composition; agent, workflow, scheduler, subagent, skill, and security
  capabilities are core plugins behind versioned service contracts.
- The Security Manager is responsible for capability authorization.
- Persistence is responsible for recoverable execution state.

**The most important architectural constraint: Agents are execution entities, Tasks are collaboration units, Messages are communication mechanisms, and the Orchestrator is the control plane. The four must remain independent.**

The system should first implement a single-machine, multi-threaded runtime
composed by the bootstrap host from a service-driven All-Plugin tree, and then
gradually evolve toward cross-process and distributed Multi-Agent collaboration,
rather than introducing complex microservice and distributed messaging
architectures from the start.

---

# 34. Implementation Evidence (M44A)

The in-process orchestration convergence is implemented in
`ailh-orchestration` over RFC-0007 `:run-manager`, RFC-0010 `:task-service`
and Task domain records, RFC-0023 security/tenant decisions, and RFC-0015
persistence protocols:

- Agent descriptor/registry target fields and RFC-0009 definition adapters:
  `agent-registry.lisp`, `registry-api.lisp`, `group-dsl.lisp`.
- Task plans, resource requirements, assignments, coordinator task API, and
  task-service synchronization: `task-planning.lisp`, `task-api.lisp`.
- Message protocol, routing, ordering, acknowledgement, retry, deduplication,
  expiration, dead letters, and durable message events:
  `message.lisp`, `message-delivery.lisp`.
- Coordination run/plan API, Run Manager execution adapter, and recovery
  restart operations: `coordination-run-api.lisp`, `run-execution.lisp`,
  `restarts.lisp`, `coordination-run.lisp`, `coordination-strategy-dispatch.lisp`.
- Scheduler deadline/capability/resource policies, per-agent concurrency,
  resource limits, and deadline failure: `scheduler.lisp`.
- Supervisor restart policies, backoff, stuck-child detection, and health
  reporting: `supervisor.lisp`.
- Capability delegation intersection, handoff grants, tenant isolation, and
  security-aware selection: `capability-delegation.lisp`, `handoff.lisp`,
  `selection.lisp`, `coordinator-selection.lisp`, `coordinator-dispatch.lisp`.
- Extended hierarchical budget dimensions and coordination budget accessors:
  `budget.lisp`.
- Structured RFC conditions and restart operations: `conditions.lisp`,
  `restarts.lisp`.
- Durable codecs/projections for agent messages, task plans, agent groups,
  coordination run suspension/resumption/cancellation: `persistence-codecs.lisp`,
  `coordination-run.lisp`.

Verification: `:ailh-rfc0011` (`t/orchestration/rfc0011-tests.lisp`) covers
messages, task plans/API, budgets, scheduler policies, supervisor restart
policies, capability delegation/tenant isolation, coordination API/recovery,
Run Manager execution, descriptor target fields, and the declarative group
DSL; `:ailh-architecture` enforces the orchestration export/facade budgets in
[orchestration-export-map.md](../orchestration-export-map.md). Distributed
remote worker transport remains future evolution outside the in-process
convergence scope.
