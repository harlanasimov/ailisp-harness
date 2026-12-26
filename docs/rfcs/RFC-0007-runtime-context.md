# RFC-0007: Agent Runtime and Context Management

- **Status:** Draft
- **Architecture:** Modular Monolith implementation layers with All-Plugin Runtime composition
- **Version:** 0.1
- **Date:** 2026-12-22
- **Depends on:** RFC-0001 — AILisp Harness Architecture
- **Depends on:** RFC-0006 — Model Gateway and Provider Protocol
- **Target Implementation:** Common Lisp / SBCL
- **Object Model:** CLOS
- **Concurrency:** Bordeaux-Threads
- **Persistence:** PostgreSQL
- **Execution Model:** Event-driven Agent Loop

---

# 1. Abstract

This RFC specifies the Agent Runtime and Context Management subsystem of AILisp Harness.

The Agent Runtime is responsible for executing AI Agents through a controlled, observable, interruptible, and recoverable execution lifecycle.

It defines:

1. Agent and Agent Definition.
2. Agent Runtime Context.
3. Agent State Machine.
4. Task State Machine.
5. Agent Loop and Execution Control.
6. Context Assembly and Context Window Management.
7. Model Gateway integration.
8. Streaming response consumption.
9. Tool Execution Cycle.
10. Agent Handoff and Delegation.
11. Agent interruption and cancellation.
12. Checkpointing and recovery.
13. Agent lifecycle hooks and middleware.
14. Agent configuration and policies.
15. Observability and execution tracing.

The Agent Runtime MUST consume the provider-independent interfaces defined in RFC-0006.

It MUST NOT depend on provider-specific APIs or directly implement model communication.

The Agent Runtime MUST also delegate external capability execution to Tool Runtime and MUST NOT directly execute arbitrary external commands.

The initial implementation SHOULD be a single-process Modular Monolith
implementation built on SBCL, CLOS, and Bordeaux-Threads, with replaceable
agent, context, model, tool, security, and persistence capabilities composed as
built-in core plugins in the All-Plugin service-driven plugin tree (RFC-0008).

The architecture MUST preserve the possibility of moving Agent execution to external workers in future versions.

---

# 2. Goals

The Agent Runtime MUST provide:

- Explicit Agent definitions.
- Explicit Agent and Task lifecycle management.
- A reusable Agent execution loop.
- Context assembly from messages, instructions, tools, memory, and task state.
- Model Gateway integration.
- Streaming response consumption.
- Tool-call orchestration.
- Tool authorization integration.
- Multi-turn reasoning and execution.
- Execution budgets and termination conditions.
- Agent-to-Agent delegation.
- Task interruption and cancellation.
- Execution checkpoints.
- Recovery after process or worker failure.
- Structured errors and recoverable conditions.
- Execution tracing and observability.

The architecture SHOULD support:

- Persistent Agent sessions.
- Multiple concurrent Agents.
- Hierarchical Agent delegation.
- Dynamic Agent configuration.
- Context compression and summarization.
- Memory retrieval.
- Human approval and intervention.
- Different execution backends.
- Long-running tasks.
- Interactive REPL-based Agent development.

---

# 3. Non-Goals

The Agent Runtime is not responsible for:

- Provider-specific model communication.
- Model protocol serialization.
- Provider authentication.
- Actual Tool implementation.
- Long-term Memory storage implementation.
- Arbitrary shell command execution.
- Container lifecycle management.
- Distributed scheduling.
- GPU scheduling.
- Model training.
- Model fine-tuning.

These responsibilities belong to other subsystems.

The Agent Runtime coordinates these components through explicit interfaces.

---

# 4. Architectural Principles

## 4.1 Agent as an Execution Entity

An Agent is not merely a system prompt plus an LLM call.

An Agent is a managed execution entity with:

- Identity.
- Definition.
- Configuration.
- Runtime state.
- Current task.
- Context.
- Capabilities.
- Execution budget.
- Lifecycle.
- Observability.

## 4.2 Task and Agent Are Different Concepts

An Agent represents an execution-capable entity.

A Task represents a unit of work.

An Agent MAY execute multiple Tasks sequentially.

A Task MAY be delegated to another Agent.

An Agent MAY exist without an active Task.

The Agent state MUST NOT be inferred directly from Task state.

## 4.3 Context Is Explicit

The complete context sent to a model MUST be constructed explicitly for each model invocation.

The Runtime MUST NOT assume that the model provider retains conversation state.

Context Assembly MUST produce an immutable snapshot for each invocation.

## 4.4 Execution Is Interruptible

Every long-running execution MUST support:

- Cancellation.
- Deadline expiration.
- Step limits.
- Token budgets.
- Tool-call limits.
- Human intervention where configured.

## 4.5 Execution Is Recoverable

The Runtime MUST distinguish:

- Live in-memory execution state.
- Persisted execution state.
- Reconstructable model context.
- External side effects.
- Non-recoverable in-flight operations.

The Runtime MUST NOT assume that an SBCL image is the durable source of business state.

## 4.6 Explicit Control Flow

The Agent Loop MUST be implemented as an explicit state machine.

It MUST NOT rely on an unbounded recursive LLM invocation pattern.

Every model invocation, tool execution, handoff, and context update MUST be observable.

---

# 5. High-Level Architecture

In the All-Plugin Architecture (RFC-0008), the components in this
diagram are service-provider domains composed as built-in core plugins rather
than hardwired runtime modules: `:core/agent-registry`, `:core/agent-loop`,
`:core/agent-manager`, `:core/context`, `:core/prompt-registry`,
`:core/context-budgets`, `:core/context-compaction`, and supporting model,
tool, security, and persistence services. Each agent instance receives its own
child scope/context with preset overrides; profile `:plugin-bundles`/`:plugins`
rows select the effective tree and missing required services fail closed.

```text
                       Application
                           |
                           v
                  +-------------------+
                  |   Agent Runtime   |
                  +-------------------+
                           |
             +-------------+-------------+
             |             |             |
             v             v             v
        Agent Manager  Task Manager  Session Manager
             |             |             |
             +-------------+-------------+
                           |
                           v
                    Agent Executor
                           |
             +-------------+-------------+
             |             |             |
             v             v             v
        Agent Loop    Context Engine  Execution Control
             |             |             |
             |             v             |
             |       Context Assembly    |
             |       Context Window      |
             |       Context Snapshot    |
             |                           |
             v                           |
        Model Gateway                    |
        (RFC-0006)                       |
             |                           |
             v                           |
        Model Response                   |
        Stream Events                    |
             |                           |
             v                           |
        Response Processor               |
             |                           |
       +-----+------+                    |
       |            |                    |
       v            v                    |
   Tool Calls   Final Response           |
       |                                 |
       v                                 |
   Tool Runtime                          |
       |                                 |
       v                                 |
   Tool Results                          |
       |                                 |
       +---------------+-----------------+
                       |
                       v
                Execution Journal
                       |
                       v
                 Persistence
```

---

# 6. Package Organization

The initial ASDF system SHOULD use:

```text
ailisp-harness-agents/
├── package.lisp
├── agents.asd
│
├── definitions/
│   ├── agent-definition.lisp
│   ├── agent-factory.lisp
│   ├── agent-config.lisp
│   └── agent-registry.lisp
│
├── runtime/
│   ├── agent.lisp
│   ├── agent-manager.lisp
│   ├── agent-executor.lisp
│   ├── execution-context.lisp
│   ├── lifecycle.lisp
│   └── supervisor.lisp
│
├── tasks/
│   ├── task.lisp
│   ├── task-manager.lisp
│   ├── task-state.lisp
│   ├── task-result.lisp
│   └── task-scheduler.lisp
│
├── loop/
│   ├── agent-loop.lisp
│   ├── loop-state.lisp
│   ├── step-executor.lisp
│   ├── response-processor.lisp
│   └── termination.lisp
│
├── context/
│   ├── context.lisp
│   ├── context-assembler.lisp
│   ├── context-builder.lisp
│   ├── context-window.lisp
│   ├── context-snapshot.lisp
│   ├── context-strategy.lisp
│   └── context-compaction.lisp
│
├── tools/
│   ├── tool-orchestrator.lisp
│   ├── tool-call-handler.lisp
│   ├── tool-result-handler.lisp
│   └── approval.lisp
│
├── delegation/
│   ├── handoff.lisp
│   ├── delegation.lisp
│   ├── child-agent.lisp
│   └── result-aggregation.lisp
│
├── interruption/
│   ├── cancellation.lisp
│   ├── pause-resume.lisp
│   └── deadlines.lisp
│
├── recovery/
│   ├── checkpoint.lisp
│   ├── journal.lisp
│   ├── recovery-manager.lisp
│   └── replay.lisp
│
├── middleware/
│   ├── middleware.lisp
│   └── pipeline.lisp
│
├── observability/
│   ├── events.lisp
│   ├── tracing.lisp
│   └── metrics.lisp
│
└── tests/
    ├── lifecycle-tests.lisp
    ├── loop-tests.lisp
    ├── context-tests.lisp
    ├── tool-tests.lisp
    ├── handoff-tests.lisp
    ├── recovery-tests.lisp
    └── integration-tests.lisp
```

Package boundaries MUST be reflected in ASDF systems or explicit package
dependencies.

Circular dependencies MUST be avoided.

This tree is the implementation substrate for the Agent Runtime core plugins.
At runtime, the modules participate as service contracts and scoped context
contributions (`:agent-registry`, `:agent-loop`, `:agent-manager`,
`:context-controller`, `:prompt-registry`, `:context-budgets`,
`:context-compaction`, `:context-spill`, and `:context-artifacts`), not as
directly constructed objects owned by consumers.

---

# 7. Core Domain Model

## 7.1 Agent Definition

An Agent Definition describes how an Agent should be instantiated.

It is a reusable configuration object, not a running Agent.

```lisp
(defclass agent-definition ()
  ((id
    :initarg :id
    :reader agent-definition-id)

   (name
    :initarg :name
    :reader agent-definition-name)

   (description
    :initarg :description
    :initform nil
    :reader agent-definition-description)

   (instructions
    :initarg :instructions
    :reader agent-definition-instructions)

   (model-policy
    :initarg :model-policy
    :reader agent-definition-model-policy)

   (tools
    :initarg :tools
    :initform nil
    :reader agent-definition-tools)

   (skills
    :initarg :skills
    :initform nil
    :reader agent-definition-skills)

   (context-policy
    :initarg :context-policy
    :initform nil
    :reader agent-definition-context-policy)

   (execution-policy
    :initarg :execution-policy
    :initform nil
    :reader agent-definition-execution-policy)

   (handoff-policy
    :initarg :handoff-policy
    :initform nil
    :reader agent-definition-handoff-policy)

   (metadata
    :initarg :metadata
    :initform nil
    :reader agent-definition-metadata)))
```

An Agent Definition MUST be immutable after registration.

Modifications SHOULD create a new definition version.

## 7.2 Agent Instance

```lisp
(defclass agent ()
  ((id
    :initarg :id
    :reader agent-id)

   (definition
    :initarg :definition
    :reader agent-definition)

   (state
    :initarg :state
    :initform :created
    :accessor agent-state)

   (current-task
    :initform nil
    :accessor agent-current-task)

   (session
    :initarg :session
    :initform nil
    :accessor agent-session)

   (runtime-context
    :initarg :runtime-context
    :reader agent-runtime-context)

   (execution-context
    :initform nil
    :accessor agent-execution-context)

   (parent-agent-id
    :initarg :parent-agent-id
    :initform nil
    :reader agent-parent-id)

   (children
    :initform nil
    :accessor agent-children)

   (created-at
    :initarg :created-at
    :reader agent-created-at)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor agent-metadata)))
```

Agent identity MUST be stable across checkpoint and recovery.

## 7.3 Agent Session

An Agent Session groups related Tasks and conversation history.

```lisp
(defclass agent-session ()
  ((id
    :initarg :id
    :reader session-id)

   (agent-id
    :initarg :agent-id
    :reader session-agent-id)

   (messages
    :initform nil
    :accessor session-messages)

   (status
    :initarg :status
    :initform :active
    :accessor session-status)

   (created-at
    :initarg :created-at
    :reader session-created-at)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor session-metadata)))
```

A session MAY be persistent.

A session MUST NOT be assumed to be identical to an Agent's live execution context.

## 7.4 Agent Execution Context

Execution Context represents the live state required to execute an Agent.

```lisp
(defclass agent-execution-context ()
  ((agent
    :initarg :agent
    :reader execution-context-agent)

   (task
    :initarg :task
    :reader execution-context-task)

   (context
    :initarg :context
    :accessor execution-context-context)

   (loop-state
    :initarg :loop-state
    :accessor execution-context-loop-state)

   (cancellation-token
    :initarg :cancellation-token
    :reader execution-context-cancellation-token)

   (budget
    :initarg :budget
    :accessor execution-context-budget)

   (journal
    :initarg :journal
    :reader execution-context-journal)

   (started-at
    :initarg :started-at
    :reader execution-context-started-at)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor execution-context-metadata)))
```

Execution Context MUST be scoped to one active execution.

It MUST NOT be shared between concurrent Tasks.

---

# 8. Agent State Machine

## 8.1 Agent States

The Agent lifecycle MUST support:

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
RUNNING
   |
   +---------------------+
   |                     |
   v                     v
WAITING               PAUSING
   |                     |
   v                     v
RUNNING                PAUSED
                         |
                         v
                       RUNNING

RUNNING
   |
   +------> STOPPING
   |           |
   |           v
   |         STOPPED
   |
   +------> FAILED
   |
   +------> DISPOSED
```

The authoritative state enumeration is:

```lisp
(:created
 :initializing
 :ready
 :running
 :waiting
 :pausing
 :paused
 :stopping
 :stopped
 :failed
 :disposed)
```

## 8.2 State Semantics

| State | Meaning |
|---|---|
| created | Agent instance exists |
| initializing | Dependencies and runtime resources are being initialized |
| ready | Agent can accept a Task |
| running | Agent is actively executing |
| waiting | Agent is waiting for a tool, child Agent, human, or external event |
| pausing | Agent is transitioning to a safe pause point |
| paused | Agent execution is suspended |
| stopping | Agent is terminating |
| stopped | Agent has stopped normally |
| failed | Agent execution failed |
| disposed | Agent resources have been released |

## 8.3 Valid Transitions

| From | To | Condition |
|---|---|---|
| created | initializing | initialize-agent |
| initializing | ready | Initialization succeeds |
| initializing | failed | Initialization fails |
| ready | running | Task execution begins |
| running | waiting | Awaiting external result |
| waiting | running | External result arrives |
| running | pausing | Pause requested |
| pausing | paused | Safe checkpoint created |
| paused | running | Resume requested |
| running | stopping | Stop requested |
| waiting | stopping | Stop requested |
| paused | stopping | Stop requested |
| stopping | stopped | Cleanup succeeds |
| running | failed | Unrecoverable execution failure |
| waiting | failed | Unrecoverable waiting failure |
| stopped | disposed | dispose-agent |
| failed | disposed | dispose-agent |

An Agent MUST NOT transition directly from `failed` to `running`.

Recovery MUST create a new execution attempt or explicitly restore a checkpoint under the recovery protocol.

## 8.4 State Transition API

```lisp
(defgeneric transition-agent
    (agent new-state &key reason metadata))

(defgeneric valid-agent-transition-p
    (agent old-state new-state))
```

Every successful state transition MUST generate an Agent lifecycle event.

Invalid transitions MUST signal `invalid-agent-state-transition`.

---

# 9. Task State Machine

## 9.1 Task Class

```lisp
(defclass agent-task ()
  ((id
    :initarg :id
    :reader task-id)

   (description
    :initarg :description
    :reader task-description)

   (input
    :initarg :input
    :initform nil
    :reader task-input)

   (state
    :initarg :state
    :initform :created
    :accessor task-state)

   (assigned-agent-id
    :initarg :assigned-agent-id
    :initform nil
    :accessor task-assigned-agent-id)

   (parent-task-id
    :initarg :parent-task-id
    :initform nil
    :reader task-parent-id)

   (result
    :initform nil
    :accessor task-result)

   (error
    :initform nil
    :accessor task-error)

   (budget
    :initarg :budget
    :initform nil
    :accessor task-budget)

   (deadline
    :initarg :deadline
    :initform nil
    :reader task-deadline)

   (created-at
    :initarg :created-at
    :reader task-created-at)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor task-metadata)))
```

## 9.2 Task States

```lisp
(:created
 :queued
 :assigned
 :running
 :waiting
 :paused
 :completed
 :failed
 :cancelled
 :blocked)
```

## 9.3 Task Transition Table

| From | To |
|---|---|
| created | queued |
| created | assigned |
| queued | assigned |
| assigned | running |
| running | waiting |
| waiting | running |
| running | paused |
| paused | running |
| running | completed |
| running | failed |
| running | cancelled |
| waiting | failed |
| waiting | cancelled |
| assigned | cancelled |
| queued | cancelled |
| waiting | blocked |
| blocked | queued |
| paused | cancelled |

A Task MUST have exactly one terminal state:

- completed
- failed
- cancelled

A Task MUST NOT transition out of a terminal state.

## 9.4 Task Result

```lisp
(defclass task-result ()
  ((task-id
    :initarg :task-id
    :reader task-result-task-id)

   (status
    :initarg :status
    :reader task-result-status)

   (content
    :initarg :content
    :initform nil
    :reader task-result-content)

   (artifacts
    :initarg :artifacts
    :initform nil
    :reader task-result-artifacts)

   (metadata
    :initarg :metadata
    :initform nil
    :reader task-result-metadata)))
```

A completed Task MUST have a result object.

A failed Task MUST preserve a structured error.

---

# 10. Agent Lifecycle API

The following public API MUST be provided:

```lisp
(defgeneric make-agent
    (runtime definition &key session parent-agent metadata))

(defgeneric initialize-agent (agent))

(defgeneric start-agent (agent))

(defgeneric stop-agent
    (agent &key reason timeout))

(defgeneric pause-agent
    (agent &key reason))

(defgeneric resume-agent (agent))

(defgeneric dispose-agent (agent))

(defgeneric agent-health (agent))
```

Lifecycle operations MUST be idempotent where practical.

`dispose-agent` MUST release resources owned by the Agent but MUST NOT delete persistent session history unless explicitly requested.

Initialization failure MUST trigger cleanup of partially initialized resources.

---

# 11. Agent Loop

## 11.1 Purpose

The Agent Loop is the central execution mechanism.

It coordinates:

1. Task initialization.
2. Context Assembly.
3. Model invocation.
4. Stream consumption.
5. Response interpretation.
6. Tool execution.
7. Context updates.
8. Termination evaluation.
9. Checkpoint creation.

## 11.2 Agent Loop State

```lisp
(defclass agent-loop-state ()
  ((step-number
    :initarg :step-number
    :initform 0
    :accessor loop-step-number)

   (model-call-count
    :initarg :model-call-count
    :initform 0
    :accessor loop-model-call-count)

   (tool-call-count
    :initarg :tool-call-count
    :initform 0
    :accessor loop-tool-call-count)

   (last-response
    :initform nil
    :accessor loop-last-response)

   (termination-reason
    :initform nil
    :accessor loop-termination-reason)

   (status
    :initarg :status
    :initform :ready
    :accessor loop-status)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor loop-metadata)))
```

## 11.3 Agent Loop Contract

The Agent Loop MUST follow this logical algorithm:

```text
START TASK
    |
    v
VALIDATE EXECUTION POLICY
    |
    v
INITIALIZE EXECUTION CONTEXT
    |
    v
CHECK CANCELLATION AND BUDGET
    |
    v
ASSEMBLE MODEL CONTEXT
    |
    v
VALIDATE CONTEXT WINDOW
    |
    v
CALL MODEL GATEWAY
    |
    v
CONSUME RESPONSE / STREAM
    |
    v
PROCESS MODEL RESPONSE
    |
    +----------------------------+
    |                            |
    v                            v
FINAL RESPONSE                TOOL CALLS
    |                            |
    v                            v
COMPLETE TASK               AUTHORIZE TOOLS
                                 |
                                 v
                            EXECUTE TOOLS
                                 |
                                 v
                            APPEND RESULTS
                                 |
                                 v
                            CHECKPOINT
                                 |
                                 v
                            NEXT LOOP STEP
```

The loop MUST terminate when any of the following occurs:

- Final response is accepted.
- Task is cancelled.
- Task deadline expires.
- Execution budget is exhausted.
- Maximum step count is reached.
- An unrecoverable error occurs.
- A handoff suspends or completes the current execution according to policy.

## 11.4 Core API

```lisp
(defgeneric run-agent
    (agent task &key execution-options))

(defgeneric execute-agent-step
    (agent execution-context))

(defgeneric handle-agent-response
    (agent execution-context response))

(defgeneric handle-agent-error
    (agent execution-context condition))

(defgeneric evaluate-termination
    (agent execution-context response))

(defgeneric finalize-agent-task
    (agent execution-context result))
```

`run-agent` MUST return a Task Result or signal a typed execution condition.

## 11.5 Loop Pseudocode

```lisp
(defun run-agent-loop (agent execution-context)
  (loop
    do
       (check-execution-control execution-context)

       (when (execution-budget-exhausted-p
              execution-context)
         (return
           (terminate-task
            execution-context
            :reason :budget-exhausted)))

       (let* ((snapshot
                (assemble-context
                 agent
                 execution-context))

              (request
                (build-model-request
                 agent
                 execution-context
                 snapshot))

              (response
                (complete
                 (agent-model-gateway agent)
                 request
                 :policy
                 (agent-model-policy agent))))

         (record-model-response
          execution-context
          response)

         (let ((decision
                 (handle-agent-response
                  agent
                  execution-context
                  response)))

           (case decision
             (:continue
              (checkpoint-execution
               execution-context))

             (:completed
              (return
                (finalize-agent-task
                 agent
                 execution-context
                 response)))

             (:waiting
              (return
                (suspend-execution
                 execution-context)))

             (:handoff
              (return
                (execute-agent-handoff
                 agent
                 execution-context)))

             (:failed
              (error
               'agent-execution-error)))))))
```

This pseudocode describes control flow, not a mandatory function decomposition.

The implementation MUST ensure that streaming and non-streaming model calls produce equivalent normalized execution semantics.

---

# 12. Response Processing

## 12.1 Response Types

Agent Runtime MUST interpret normalized Model Response objects from RFC-0006.

The response processor MUST distinguish:

- Normal assistant text.
- Tool calls.
- Refusal.
- Structured output.
- Multimodal output.
- Incomplete output.
- Provider error.

## 12.2 Response Decision

```lisp
(defclass agent-response-decision ()
  ((action
    :initarg :action
    :reader decision-action)

   (payload
    :initarg :payload
    :initform nil
    :reader decision-payload)

   (metadata
    :initarg :metadata
    :initform nil
    :reader decision-metadata)))
```

Supported actions:

```lisp
(:continue
 :completed
 :waiting
 :handoff
 :failed)
```

The decision MUST be generated by Agent Runtime logic, not inferred solely from provider finish-reason strings.

## 12.3 Final Response

A model response MUST NOT automatically complete a Task merely because it contains assistant text.

Task completion MUST follow the Agent Definition's completion policy.

The default policy SHOULD treat a normal assistant response with a valid stop finish reason and no pending tool calls as a candidate final answer.

The Agent Runtime MUST record the completion decision.

---

# 13. Context Management

## 13.1 Purpose

Context Management constructs the exact model input for each invocation.

It is responsible for combining:

- System instructions.
- Developer instructions.
- Agent instructions.
- Task description.
- User input.
- Conversation history.
- Tool definitions.
- Tool results.
- Retrieved memory.
- Relevant artifacts.
- Runtime metadata permitted by policy.

Context Management MUST NOT directly call a model provider.

## 13.2 Context Object

```lisp
(defclass agent-context ()
  ((messages
    :initarg :messages
    :initform nil
    :accessor context-messages)

   (tools
    :initarg :tools
    :initform nil
    :accessor context-tools)

   (memory-references
    :initarg :memory-references
    :initform nil
    :accessor context-memory-references)

   (artifacts
    :initarg :artifacts
    :initform nil
    :accessor context-artifacts)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor context-metadata)

   (created-at
    :initarg :created-at
    :reader context-created-at)))
```

An `agent-context` is an intermediate object.

It MUST NOT be modified after conversion into a Context Snapshot.

## 13.3 Context Snapshot

```lisp
(defclass context-snapshot ()
  ((id
    :initarg :id
    :reader snapshot-id)

   (messages
    :initarg :messages
    :reader snapshot-messages)

   (tools
    :initarg :tools
    :reader snapshot-tools)

   (token-estimate
    :initarg :token-estimate
    :reader snapshot-token-estimate)

   (source-revisions
    :initarg :source-revisions
    :initform nil
    :reader snapshot-source-revisions)

   (created-at
    :initarg :created-at
    :reader snapshot-created-at)

   (metadata
    :initarg :metadata
    :initform nil
    :reader snapshot-metadata)))
```

A Context Snapshot MUST be immutable.

Every model request MUST reference the snapshot used to construct it.

This enables reproducibility, debugging, and recovery.

## 13.4 Context Assembly Pipeline

```text
Agent Definition
       |
       v
System Instructions
       |
       v
Developer Instructions
       |
       v
Task Context
       |
       v
Conversation History
       |
       v
Memory Retrieval
       |
       v
Tool Definitions
       |
       v
Artifact References
       |
       v
Context Policy
       |
       v
Token Estimation
       |
       v
Context Window Management
       |
       v
Context Snapshot
       |
       v
Model Request
```

The exact ordering of instructions MUST be deterministic.

The initial default ordering SHOULD be:

1. System instructions.
2. Developer instructions.
3. Agent instructions.
4. Task-specific instructions.
5. Conversation history.
6. Retrieved memory.
7. Current user input or task update.

Tool definitions MUST be supplied through the Model Request's `tools` field rather than embedded as ordinary text where supported.

Provider-specific message constraints MUST be handled by RFC-0006 adapters.

## 13.5 Context Builder API

```lisp
(defgeneric build-context
    (agent execution-context))

(defgeneric assemble-context
    (agent execution-context))

(defgeneric create-context-snapshot
    (context))

(defgeneric validate-context
    (agent context))

(defgeneric estimate-context-tokens
    (agent context))

(defgeneric compact-context
    (agent context policy))
```

## 13.6 Context Sources

Context sources SHOULD implement a common interface:

```lisp
(defclass context-source ()
  ((name
    :initarg :name
    :reader context-source-name)

   (priority
    :initarg :priority
    :initform 100
    :reader context-source-priority)

   (required-p
    :initarg :required-p
    :initform nil
    :reader context-source-required-p)

   (policy
    :initarg :policy
    :initform nil
    :reader context-source-policy)))
```

```lisp
(defgeneric load-context-source
    (source agent execution-context))
```

Initial context source types SHOULD include:

- Agent instructions.
- Task input.
- Conversation history.
- Memory retrieval.
- Tool catalog.
- Artifact references.
- External task metadata.

Context sources MUST have deterministic ordering.

A failed optional source MAY be skipped with an observable warning.

A failed required source MUST prevent the model request from proceeding.

## 13.7 Context Window Management

The Context Window Manager MUST enforce the selected model's context-window limits.

The total context budget MUST reserve capacity for:

- Input messages.
- Tool definitions.
- Provider overhead.
- Output tokens.
- Safety margin.

The following values MUST be distinguished:

```text
model context window
available input token budget
estimated input tokens
reserved output tokens
actual provider-reported tokens
```

The Gateway's actual usage information MUST be treated as authoritative after a request completes.

## 13.8 Context Compaction

The initial implementation SHOULD support:

1. Sliding window.
2. Message truncation by policy.
3. Explicit summarization.
4. Tool-result compaction.
5. Memory reference substitution.

Compaction MUST preserve:

- System instructions.
- Developer instructions.
- Current task requirements.
- Pending tool calls and their matching results.
- Relevant security and authorization information.
- Required structured data.

Compaction MUST NOT silently remove unresolved tool calls.

A summary MUST be represented as a new Message IR entry with provenance metadata.

Original messages MUST remain recoverable through session history or persistent storage.

## 13.9 Context Provenance

Each context component SHOULD record:

- Source type.
- Source identifier.
- Source revision.
- Retrieval timestamp.
- Inclusion reason.
- Trust classification.

This is required for debugging and later evaluation of context quality.

---

# 14. Model Gateway Integration

The Agent Runtime MUST use the public APIs defined by RFC-0006.

The principal integration points are:

```lisp
(complete gateway request :policy policy)

(stream-complete gateway request :policy policy)
```

The Agent Runtime MUST NOT instantiate provider adapters directly.

## 14.1 Request Construction

```lisp
(defgeneric build-model-request
    (agent execution-context snapshot))
```

This function MUST:

1. Convert Context Snapshot messages into RFC-0006 Message IR.
2. Attach available Tool Definitions.
3. Select the configured model policy.
4. Apply sampling parameters.
5. Apply output limits.
6. Attach correlation and execution metadata.
7. Preserve required modalities.
8. Return a valid Model Request.

## 14.2 Streaming Consumption

When streaming is enabled, Agent Runtime MUST consume RFC-0006 Stream Events.

The response processor SHOULD emit corresponding Agent Runtime events:

```text
agent.model.started
agent.model.first-token
agent.model.text-delta
agent.model.tool-call-started
agent.model.tool-call-completed
agent.model.completed
agent.model.failed
```

The Runtime MAY forward text deltas to a user interface without waiting for the entire model response.

However, incomplete Tool Call arguments MUST NOT be exposed as executable tool requests.

## 14.3 Stream Interruption

If an Agent is cancelled while consuming a model stream:

1. The Agent cancellation token MUST be checked.
2. `cancel-stream` MUST be invoked.
3. The underlying transport MUST be cancelled where supported.
4. Partial output MUST be marked incomplete.
5. The execution journal MUST record the interruption.
6. The Runtime MUST create a recovery checkpoint when safe.

Partial output MUST NOT be treated as a completed assistant message.

---

# 15. Tool Execution Cycle

## 15.1 Separation of Responsibilities

The Agent Runtime orchestrates tool execution.

The Tool Runtime implements and executes tools.

RFC-0006 defines Tool Call and Tool Result representations.

The Tool Runtime owns:

- Tool registry.
- Capability authorization.
- Input validation.
- Tool invocation.
- Execution isolation.
- Tool timeout.
- Tool cancellation.
- Tool result normalization.

## 15.2 Tool Orchestrator

```lisp
(defclass tool-orchestrator ()
  ((tool-runtime
    :initarg :tool-runtime
    :reader orchestrator-tool-runtime)

   (approval-manager
    :initarg :approval-manager
    :initform nil
    :reader orchestrator-approval-manager)

   (configuration
    :initarg :configuration
    :reader orchestrator-configuration)))
```

## 15.3 Tool Execution API

```lisp
(defgeneric process-tool-calls
    (orchestrator agent execution-context tool-calls))

(defgeneric execute-tool-call
    (orchestrator agent execution-context tool-call))

(defgeneric authorize-tool-call
    (orchestrator agent execution-context tool-call))

(defgeneric collect-tool-results
    (orchestrator execution-context executions))
```

## 15.4 Tool Execution Lifecycle

```text
Model Response
      |
      v
Extract Tool Calls
      |
      v
Validate Tool Call Structure
      |
      v
Validate Tool Arguments
      |
      v
Check Tool Capability
      |
      v
Check Execution Policy
      |
      v
Human Approval Required?
      |
      +----------+
      |          |
     Yes         No
      |          |
      v          |
Await Approval  |
      |          |
      +----------+
      |
      v
Invoke Tool Runtime
      |
      v
Execute Tool
      |
      v
Normalize Tool Result
      |
      v
Append Tool Result Message
      |
      v
Checkpoint
      |
      v
Continue Agent Loop
```

## 15.5 Tool Execution Invariants

The following rules MUST hold:

1. Every tool call MUST have a unique call ID.
2. Every tool result MUST reference the original call ID.
3. Tool arguments MUST be parsed before execution.
4. Tool authorization MUST happen before invocation.
5. Tool execution MUST respect the task's execution budget.
6. Tool timeouts MUST be enforced.
7. Tool errors MUST be normalized.
8. A tool call MUST NOT be executed twice merely because a model response is replayed.
9. Tool results MUST be recorded before the next model request.
10. A failed tool call MUST NOT be represented as a successful result.

## 15.6 Parallel Tool Execution

The Runtime MAY execute independent tool calls concurrently.

Parallel execution MUST be explicitly enabled by policy.

The initial implementation SHOULD default to sequential execution.

When parallel execution is enabled:

- Each tool execution MUST have independent execution context.
- Tool results MUST be associated with their original call IDs.
- Result ordering MUST be deterministic when inserted into Message IR.
- Conflicting side effects MUST be prevented or controlled.
- Cancellation MUST propagate to all active tool executions.

The order of returned tool results SHOULD follow the original tool-call order, regardless of completion order.

## 15.7 Human Approval

High-risk tools MAY require human approval.

Approval state MUST be explicit:

```lisp
(:not-required
 :pending
 :approved
 :rejected
 :expired
 :cancelled)
```

A pending approval MUST place the Task into `:waiting` or `:blocked` according to policy.

Approval MUST be bound to:

- Agent ID.
- Task ID.
- Tool Call ID.
- Tool name.
- Validated arguments.
- Expiration deadline.

If tool arguments change after approval, the approval MUST be invalidated.

---

# 16. Agent Handoff and Delegation

## 16.1 Purpose

Agent Handoff allows one Agent to delegate work to another Agent.

Handoff is a controlled execution transfer, not an ordinary model tool call.

The target Agent MUST have its own:

- Identity.
- Definition.
- Execution Context.
- Capabilities.
- Task.
- Budget.
- Lifecycle.

## 16.2 Handoff Types

The initial implementation MUST support:

```lisp
(:delegate
 :handoff
 :parallel
 :consult)
```

Semantics:

| Type | Meaning |
|---|---|
| delegate | Parent assigns a child Task and waits for its result |
| handoff | Parent transfers execution ownership and suspends or terminates its current execution |
| parallel | Parent starts independent child Tasks and continues |
| consult | Parent requests a bounded result from another Agent |

## 16.3 Handoff Request

```lisp
(defclass agent-handoff-request ()
  ((id
    :initarg :id
    :reader handoff-id)

   (source-agent-id
    :initarg :source-agent-id
    :reader handoff-source-agent-id)

   (target-agent-id
    :initarg :target-agent-id
    :initform nil
    :reader handoff-target-agent-id)

   (target-definition-id
    :initarg :target-definition-id
    :initform nil
    :reader handoff-target-definition-id)

   (type
    :initarg :type
    :reader handoff-type)

   (task
    :initarg :task
    :reader handoff-task)

   (context-transfer
    :initarg :context-transfer
    :reader handoff-context-transfer)

   (budget
    :initarg :budget
    :initform nil
    :reader handoff-budget)

   (deadline
    :initarg :deadline
    :initform nil
    :reader handoff-deadline)

   (metadata
    :initarg :metadata
    :initform nil
    :reader handoff-metadata)))
```

Exactly one of `target-agent-id` or `target-definition-id` MUST be supplied.

## 16.4 Context Transfer

Handoff MUST use an explicit Context Transfer object.

```lisp
(defclass context-transfer ()
  ((messages
    :initarg :messages
    :initform nil
    :reader transfer-messages)

   (task-description
    :initarg :task-description
    :reader transfer-task-description)

   (artifacts
    :initarg :artifacts
    :initform nil
    :reader transfer-artifacts)

   (memory-references
    :initarg :memory-references
    :initform nil
    :reader transfer-memory-references)

   (allowed-capabilities
    :initarg :allowed-capabilities
    :initform nil
    :reader transfer-allowed-capabilities)

   (trust-boundaries
    :initarg :trust-boundaries
    :initform nil
    :reader transfer-trust-boundaries)

   (metadata
    :initarg :metadata
    :initform nil
    :reader transfer-metadata)))
```

The child Agent MUST NOT automatically inherit all parent Agent capabilities.

Capabilities MUST be explicitly granted.

The parent MUST NOT transfer hidden runtime credentials or unrestricted access to its internal state.

## 16.5 Handoff State

```lisp
(:created
 :validated
 :accepted
 :running
 :waiting
 :completed
 :failed
 :rejected
 :cancelled)
```

## 16.6 Handoff API

```lisp
(defgeneric request-agent-handoff
    (agent execution-context request))

(defgeneric validate-agent-handoff
    (agent request))

(defgeneric accept-agent-handoff
    (target-agent request))

(defgeneric execute-agent-handoff
    (agent execution-context))

(defgeneric collect-handoff-result
    (agent handoff))

(defgeneric cancel-agent-handoff
    (handoff &key reason))
```

## 16.7 Handoff Semantics

For `:delegate`:

1. Parent creates child Task.
2. Target Agent accepts the Task.
3. Parent enters `:waiting`.
4. Child executes.
5. Child returns Task Result.
6. Parent receives the result.
7. Parent updates Context.
8. Parent resumes its Agent Loop.

For `:handoff`:

1. Parent creates a Handoff Request.
2. Target Agent accepts it.
3. Ownership of the designated Task is transferred according to the execution policy.
4. Parent suspends or completes its current execution.
5. Target Agent continues execution.
6. Result is persisted against the original Task.

Task ownership MUST NOT be duplicated.

For `:parallel`:

1. Parent creates child Tasks.
2. Child Agents execute independently.
3. Parent continues its own execution.
4. Results are collected through a result aggregation policy.

For `:consult`:

1. Parent sends a bounded question or subtask.
2. Target Agent returns a result.
3. Target Agent does not acquire ownership of the parent Task.
4. Parent incorporates the result.

## 16.8 Delegation Constraints

The Runtime MUST enforce:

- Maximum delegation depth.
- Maximum child Agent count.
- Maximum child Task count.
- Aggregate token budget.
- Aggregate tool budget.
- Deadline propagation.
- Capability restrictions.
- Circular delegation prevention.

The initial implementation SHOULD support only bounded delegation.

---

# 17. Execution Budget and Termination

## 17.1 Execution Budget

```lisp
(defclass execution-budget ()
  ((max-steps
    :initarg :max-steps
    :initform 30
    :accessor budget-max-steps)

   (max-model-calls
    :initarg :max-model-calls
    :initform 30
    :accessor budget-max-model-calls)

   (max-tool-calls
    :initarg :max-tool-calls
    :initform 20
    :accessor budget-max-tool-calls)

   (max-input-tokens
    :initarg :max-input-tokens
    :initform nil
    :accessor budget-max-input-tokens)

   (max-output-tokens
    :initarg :max-output-tokens
    :initform nil
    :accessor budget-max-output-tokens)

   (max-cost
    :initarg :max-cost
    :initform nil
    :accessor budget-max-cost)

   (deadline
    :initarg :deadline
    :initform nil
    :accessor budget-deadline)

   (used
    :initarg :used
    :initform nil
    :accessor budget-used)))
```

## 17.2 Budget Accounting

The Runtime MUST track:

- Number of loop steps.
- Number of model calls.
- Number of tool calls.
- Input tokens.
- Output tokens.
- Estimated cost.
- Actual reported cost when available.
- Wall-clock duration.

Parent and child Agents MUST have independently enforced budgets.

A child budget MUST be bounded by the remaining parent budget when delegation policy requires aggregate budget enforcement.

## 17.3 Termination Reasons

```lisp
(:completed
 :cancelled
 :deadline-exceeded
 :step-limit
 :model-call-limit
 :tool-call-limit
 :token-budget-exceeded
 :cost-budget-exceeded
 :context-limit
 :error
 :handoff)
```

Every termination MUST have a recorded reason.

---

# 18. Interruption, Pause, and Resume

## 18.1 Cancellation Token

Agent execution MUST use an explicit cancellation token.

```lisp
(defclass cancellation-token ()
  ((cancelled-p
    :initform nil
    :accessor token-cancelled-p)

   (reason
    :initform nil
    :accessor token-cancellation-reason)

   (lock
    :initarg :lock
    :reader token-lock)

   (callbacks
    :initform nil
    :accessor token-callbacks)))
```

Public API:

```lisp
(defgeneric cancel-execution
    (execution-context &key reason))

(defgeneric execution-cancelled-p
    (execution-context))

(defgeneric register-cancellation-callback
    (token callback))
```

Cancellation MUST be thread-safe.

Cancellation callbacks MUST be invoked at most once.

## 18.2 Safe Points

The Agent Loop MUST check for cancellation at defined safe points:

- Before Context Assembly.
- Before model invocation.
- During stream consumption.
- Before tool authorization.
- Before tool invocation.
- After tool completion.
- Before handoff.
- Before checkpoint commit.

The Runtime SHOULD NOT interrupt a non-idempotent external side effect without first using the Tool Runtime's cancellation contract.

## 18.3 Pause Semantics

Pause is cooperative.

A pause request MUST NOT arbitrarily terminate a running Lisp thread.

The Runtime SHOULD transition to `:pausing`, then wait until the current operation reaches a safe point.

At the safe point:

1. Active streams are closed or safely suspended.
2. Active tool execution is resolved or recorded as in-flight.
3. A checkpoint is created.
4. The Agent transitions to `:paused`.

## 18.4 Resume Semantics

Resume MUST:

1. Load the latest valid checkpoint.
2. Validate Agent Definition compatibility.
3. Validate Task state.
4. Reconstruct Execution Context.
5. Re-establish cancellation and budget state.
6. Rebuild the required Context Snapshot.
7. Resume from the last safe execution boundary.

Resume MUST NOT blindly repeat an uncertain external side effect.

---

# 19. Checkpointing and Recovery

## 19.1 Design

Checkpointing records enough information to reconstruct a safe Agent execution boundary.

The Runtime MUST distinguish:

- Event Journal.
- Execution Checkpoint.
- Session History.
- Context Snapshot.
- External Side Effect Record.

These are separate concepts.

The Event Journal records what happened.

The Checkpoint records the latest reconstructable execution state.

The Session History records conversation messages.

The Context Snapshot records the exact input used for a model invocation.

The External Side Effect Record tracks tool execution and other operations that may not be safely repeated.

## 19.2 Checkpoint Class

```lisp
(defclass execution-checkpoint ()
  ((id
    :initarg :id
    :reader checkpoint-id)

   (agent-id
    :initarg :agent-id
    :reader checkpoint-agent-id)

   (task-id
    :initarg :task-id
    :reader checkpoint-task-id)

   (session-id
    :initarg :session-id
    :reader checkpoint-session-id)

   (sequence
    :initarg :sequence
    :reader checkpoint-sequence)

   (agent-definition-version
    :initarg :agent-definition-version
    :reader checkpoint-definition-version)

   (loop-state
    :initarg :loop-state
    :reader checkpoint-loop-state)

   (task-state
    :initarg :task-state
    :reader checkpoint-task-state)

   (context-snapshot-id
    :initarg :context-snapshot-id
    :initform nil
    :reader checkpoint-context-snapshot-id)

   (budget-state
    :initarg :budget-state
    :reader checkpoint-budget-state)

   (pending-operations
    :initarg :pending-operations
    :initform nil
    :reader checkpoint-pending-operations)

   (created-at
    :initarg :created-at
    :reader checkpoint-created-at)

   (metadata
    :initarg :metadata
    :initform nil
    :reader checkpoint-metadata)))
```

## 19.3 Checkpoint API

```lisp
(defgeneric create-checkpoint
    (execution-context &key reason))

(defgeneric save-checkpoint
    (checkpoint))

(defgeneric load-checkpoint
    (checkpoint-id))

(defgeneric latest-checkpoint
    (agent-id task-id))

(defgeneric validate-checkpoint
    (checkpoint agent-definition))

(defgeneric restore-execution-context
    (agent checkpoint))
```

## 19.4 Checkpoint Boundaries

The Runtime SHOULD checkpoint:

- After Task initialization.
- After each completed model response.
- After tool results are committed.
- Before and after Agent Handoff.
- Before entering a long wait.
- After resuming from a pause.
- Before Task completion.

The Runtime MUST checkpoint before yielding ownership of a Task to another Agent.

## 19.5 External Side Effect Records

Every Tool Runtime execution SHOULD have an associated operation record.

Suggested states:

```lisp
(:prepared
 :authorized
 :running
 :succeeded
 :failed
 :cancelled
 :unknown)
```

The `:unknown` state means the operation may have executed, but its result was not durably recorded.

On recovery, the Runtime MUST NOT automatically rerun an operation in `:unknown` state.

It MUST first attempt reconciliation through the Tool Runtime or require explicit policy-driven intervention.

## 19.6 Recovery Algorithm

```text
WORKER OR PROCESS FAILURE
        |
        v
LOAD TASK AND AGENT STATE
        |
        v
LOAD LATEST CHECKPOINT
        |
        v
VALIDATE DEFINITION VERSION
        |
        v
RECONCILE PENDING TOOL OPERATIONS
        |
        v
RECONSTRUCT EXECUTION CONTEXT
        |
        v
RESTORE BUDGET AND DEADLINE
        |
        v
REBUILD CONTEXT SNAPSHOT
        |
        v
RESUME FROM SAFE BOUNDARY
```

The Runtime MUST record a new execution attempt when recovering from a failed process or worker.

Recovery MUST be idempotent.

## 19.7 Model Request Recovery

An in-flight model request MAY have uncertain completion status.

The Runtime MUST distinguish:

- Not submitted.
- Submitted.
- Response received.
- Response persisted.
- Completion uncertain.

The Runtime SHOULD NOT automatically repeat a potentially billable model request without an explicit retry policy.

---

# 20. Execution Journal and Events

## 20.1 Event Model

The Runtime MUST emit structured events for significant execution transitions.

Required event types include:

```text
agent.created
agent.initialized
agent.started
agent.paused
agent.resumed
agent.stopped
agent.failed
agent.disposed

task.created
task.queued
task.assigned
task.started
task.waiting
task.completed
task.failed
task.cancelled

agent.loop.started
agent.loop.step
agent.context.assembled
agent.model.started
agent.model.completed
agent.model.failed

agent.tool.started
agent.tool.completed
agent.tool.failed
agent.tool.approval-required

agent.handoff.requested
agent.handoff.accepted
agent.handoff.completed
agent.handoff.failed

agent.checkpoint.created
agent.recovery.started
agent.recovery.completed
agent.recovery.failed
```

## 20.2 Event Envelope

```lisp
(defclass agent-event ()
  ((id
    :initarg :id
    :reader agent-event-id)

   (type
    :initarg :type
    :reader agent-event-type)

   (agent-id
    :initarg :agent-id
    :initform nil
    :reader agent-event-agent-id)

   (task-id
    :initarg :task-id
    :initform nil
    :reader agent-event-task-id)

   (session-id
    :initarg :session-id
    :initform nil
    :reader agent-event-session-id)

   (sequence
    :initarg :sequence
    :reader agent-event-sequence)

   (timestamp
    :initarg :timestamp
    :reader agent-event-timestamp)

   (payload
    :initarg :payload
    :initform nil
    :reader agent-event-payload)

   (metadata
    :initarg :metadata
    :initform nil
    :reader agent-event-metadata)))
```

## 20.3 Journal API

```lisp
(defgeneric append-agent-event
    (journal event))

(defgeneric read-agent-events
    (journal agent-id &key after-sequence limit))

(defgeneric replay-agent-events
    (agent events))
```

Event sequence numbers MUST be monotonic within the relevant execution stream.

A durable journal SHOULD use an append-only persistence strategy.

The event journal MUST NOT be treated as an automatic substitute for a complete event-sourced architecture.

The initial implementation MAY use ordinary relational persistence plus append-only event records.

---

# 21. Memory Integration

Memory implementation belongs to RFC-0013.

Agent Runtime defines only the integration boundary.

## 21.1 Memory Interface

```lisp
(defgeneric retrieve-agent-memory
    (agent execution-context query))

(defgeneric store-agent-memory
    (agent execution-context memory-item))

(defgeneric update-agent-memory
    (agent execution-context memory-item))

(defgeneric forget-agent-memory
    (agent execution-context memory-reference))
```

Memory retrieval MUST be explicit.

The Runtime MUST NOT automatically inject all available memory into every model request.

Retrieved memory MUST include provenance and trust metadata.

Memory MUST NOT override system or developer instructions.

Memory MUST NOT be treated as executable instructions unless explicitly validated and authorized.

## 21.2 Memory Context Policy

The Agent Definition MAY configure:

- Retrieval strategy.
- Maximum retrieved items.
- Maximum token budget.
- Allowed memory namespaces.
- Recency weighting.
- Relevance threshold.
- Trust classification.

---

# 22. Agent Middleware and Lifecycle Hooks

## 22.1 Middleware

Agent Runtime SHOULD support middleware at the following points:

```text
before-agent-initialize
after-agent-initialize
before-task-start
after-task-start
before-context-assembly
after-context-assembly
before-model-call
after-model-call
before-tool-execution
after-tool-execution
before-handoff
after-handoff
before-task-completion
after-task-completion
on-agent-error
```

## 22.2 Middleware Interface

```lisp
(defclass agent-middleware ()
  ((name
    :initarg :name
    :reader middleware-name)

   (priority
    :initarg :priority
    :initform 100
    :reader middleware-priority)

   (enabled-p
    :initarg :enabled-p
    :initform t
    :accessor middleware-enabled-p)))
```

```lisp
(defgeneric invoke-agent-middleware
    (middleware hook agent execution-context data))
```

Middleware execution order MUST be deterministic.

Middleware MUST NOT bypass execution budgets or security policy.

---

# 23. Conditions and Restarts

The Runtime SHOULD use Common Lisp Conditions and Restarts for recoverable execution failures.

Required condition types SHOULD include:

```text
agent-error
agent-initialization-error
agent-execution-error
agent-state-transition-error
task-state-transition-error
context-assembly-error
context-window-exceeded
model-invocation-error
tool-execution-error
tool-authorization-error
handoff-error
execution-budget-exceeded
execution-cancelled
execution-deadline-exceeded
checkpoint-error
recovery-error
```

Suggested restarts:

```text
retry-model-call
rebuild-context
use-fallback-model
retry-tool-call
skip-optional-context-source
abort-task
pause-task
```

Restarts MUST NOT bypass:

- Capability authorization.
- Tool approval.
- Security policies.
- Budget limits.
- Task ownership rules.

The default behavior MUST propagate the typed condition when no applicable restart is invoked.

---

# 24. Persistence Model

The initial persistence layer SHOULD use PostgreSQL.

The following logical records MUST be supported:

```text
agent_definitions
agents
agent_sessions
agent_tasks
agent_task_assignments
agent_messages
agent_events
agent_checkpoints
agent_context_snapshots
agent_tool_executions
agent_handoffs
agent_execution_attempts
```

## 24.1 Persistence Rules

1. Agent Definition versions MUST be identifiable.
2. Agent IDs MUST remain stable.
3. Task IDs MUST remain stable.
4. Message ordering MUST be deterministic.
5. Checkpoints MUST reference their source Task and Agent.
6. Tool execution records MUST preserve call IDs.
7. Handoff records MUST preserve ownership transitions.
8. Execution attempts MUST be distinguishable.
9. Persistent data MUST NOT depend on Lisp object identity.
10. CLOS instances MUST be reconstructed from persisted records.

## 24.2 Transaction Boundaries

The Runtime SHOULD use transactional persistence for:

- Task state transitions.
- Checkpoint creation.
- Tool execution result recording.
- Handoff ownership transfer.
- Task completion.

A state transition and its corresponding durable event SHOULD be committed atomically.

External side effects MUST NOT be assumed to participate in PostgreSQL transactions.

---

# 25. Security and Trust Boundaries

## 25.1 Agent Capabilities

An Agent's capabilities MUST be explicitly declared.

The Agent Runtime MUST NOT assume that a child Agent inherits all parent capabilities.

Capabilities SHOULD include:

- Tool access.
- Model access.
- Memory access.
- Filesystem access.
- Network access.
- External execution access.
- Delegation permissions.

## 25.2 Context Trust

The Runtime MUST distinguish:

- System instructions.
- Developer instructions.
- Agent instructions.
- User input.
- Retrieved memory.
- Tool output.
- External documents.
- Model-generated content.

External content MUST be treated as untrusted unless explicitly validated.

Tool output MUST NOT be promoted to privileged instructions.

## 25.3 Handoff Security

Handoff MUST explicitly transfer authorized information and capabilities.

The target Agent MUST receive only the minimum context necessary for the delegated task.

The Runtime MUST record capability grants and context transfer decisions.

## 25.4 Data Isolation

Concurrent Agents MUST NOT share mutable context objects.

Shared immutable artifacts MAY be referenced through controlled identifiers.

---

# 26. Concurrency and Scheduling

## 26.1 Execution Model

The initial implementation SHOULD use Bordeaux-Threads.

Each active Agent Task SHOULD have an isolated execution context.

The Runtime MUST avoid unbounded thread creation.

## 26.2 Scheduler Interface

```lisp
(defclass agent-scheduler ()
  ((configuration
    :initarg :configuration
    :reader scheduler-configuration)

   (queue
    :initarg :queue
    :reader scheduler-queue)

   (workers
    :initarg :workers
    :reader scheduler-workers)))
```

```lisp
(defgeneric schedule-task
    (scheduler task))

(defgeneric cancel-scheduled-task
    (scheduler task-id))

(defgeneric scheduler-start (scheduler))

(defgeneric scheduler-stop (scheduler))

(defgeneric scheduler-health (scheduler))
```

## 26.3 Scheduling Constraints

The scheduler SHOULD enforce:

- Maximum concurrent Agents.
- Maximum concurrent Tasks.
- Per-Agent concurrency limits.
- Per-Task execution limits.
- Queue capacity.
- Task priority.
- Deadline-aware scheduling.

The initial implementation SHOULD use a bounded worker pool.

## 26.4 Execution Isolation

A Bordeaux-Threads thread is not a security boundary.

Untrusted or potentially dangerous tool execution MUST use the Execution Backend defined by RFC-0012.

The Agent Runtime MUST NOT treat thread isolation as process or container isolation.

---

# 27. Public Runtime API

The following API defines the intended public interface.

## 27.1 Agent API

```lisp
(make-agent runtime definition
            &key session parent-agent metadata)

(initialize-agent agent)

(start-agent agent)

(stop-agent agent
            &key reason timeout)

(pause-agent agent
             &key reason)

(resume-agent agent)

(dispose-agent agent)
```

## 27.2 Task API

```lisp
(make-task description
           &key input budget deadline metadata)

(assign-task agent task)

(run-agent agent task
           &key execution-options)

(cancel-task task
             &key reason)

(task-status task)

(task-result task)
```

## 27.3 Context API

```lisp
(build-context agent execution-context)

(assemble-context agent execution-context)

(create-context-snapshot context)

(validate-context agent context)

(compact-context agent context policy)
```

## 27.4 Execution API

```lisp
(execute-agent-step agent execution-context)

(run-agent-loop agent execution-context)

(check-execution-control execution-context)

(checkpoint-execution execution-context)

(restore-execution-context agent checkpoint)
```

## 27.5 Delegation API

```lisp
(request-agent-handoff agent execution-context request)

(validate-agent-handoff agent request)

(accept-agent-handoff target-agent request)

(collect-handoff-result agent handoff)
```

---

# 28. Common Lisp DSL

The Runtime SHOULD provide macros for defining Agents.

## 28.1 define-agent

Conceptual syntax:

```lisp
(define-agent research-agent
  (:description
   "Research and technical analysis agent")

  (:model
   :policy :balanced)

  (:instructions
   "You are a technical research agent.")

  (:tools
   search-web
   read-document
   query-database)

  (:context
   :history-window 20
   :memory-enabled t)

  (:execution
   :max-steps 30
   :max-model-calls 30
   :max-tool-calls 20
   :timeout 600)

  (:delegation
   :enabled t
   :max-depth 2
   :max-children 3))
```

The macro MUST expand into an Agent Definition registration operation.

It MUST NOT instantiate and start an Agent at macro-expansion time.

## 28.2 define-agent-policy

```lisp
(define-agent-policy research-policy
  (:max-steps 30)
  (:max-model-calls 30)
  (:max-tool-calls 20)
  (:max-cost 1.0)
  (:require-tool-approval
   (execute-shell
    write-file
    external-payment)))
```

The exact policy DSL MAY evolve, but policy evaluation MUST remain explicit and testable.

## 28.3 REPL Integration

The implementation SHOULD support:

```lisp
(inspect-agent agent)

(inspect-task task)

(inspect-context agent)

(inspect-execution agent)

(agent-events agent)

(agent-checkpoints agent)

(pause-agent agent)

(resume-agent agent)
```

REPL operations MUST use the same lifecycle and security rules as normal API operations.

---

# 29. Testing Requirements

## 29.1 State Machine Tests

Tests MUST verify:

- Every valid Agent transition.
- Every invalid Agent transition.
- Every valid Task transition.
- Every invalid Task transition.
- Concurrent transition safety.
- Idempotent lifecycle operations.

## 29.2 Agent Loop Tests

Tests MUST cover:

- Normal completion.
- Multiple model calls.
- Tool-call cycles.
- Model errors.
- Tool errors.
- Budget exhaustion.
- Deadline expiration.
- Cancellation.
- Pause and resume.
- Handoff.
- Context-window exhaustion.

## 29.3 Context Tests

Tests MUST cover:

- Instruction ordering.
- Context source ordering.
- Token estimation.
- Context-window validation.
- Compaction.
- Provenance.
- Untrusted content handling.
- Snapshot immutability.
- Snapshot reproducibility.

## 29.4 Tool Tests

Tests MUST verify:

- Tool argument validation.
- Authorization before invocation.
- Approval workflow.
- Tool result correlation.
- Duplicate execution prevention.
- Parallel execution policy.
- Timeout and cancellation.
- Recovery of uncertain operations.

## 29.5 Handoff Tests

Tests MUST cover:

- Delegate.
- Handoff.
- Parallel.
- Consult.
- Capability transfer.
- Context transfer.
- Deadline propagation.
- Budget propagation.
- Circular delegation prevention.
- Parent recovery after child failure.

## 29.6 Recovery Tests

Tests MUST simulate:

- Process restart.
- Worker failure.
- Interrupted model call.
- Interrupted stream.
- Interrupted tool execution.
- Uncertain external side effect.
- Checkpoint corruption.
- Agent Definition version mismatch.
- Duplicate recovery attempts.

---

# 30. Acceptance Criteria

RFC-0007 is considered implemented when:

- [ ] Agent Definition is implemented.
- [ ] Agent instance lifecycle is implemented.
- [ ] Task lifecycle is independent of Agent lifecycle.
- [ ] Agent State Machine is enforced.
- [ ] Task State Machine is enforced.
- [ ] Agent Loop is implemented.
- [ ] Model Gateway integration uses RFC-0006 interfaces.
- [ ] Streaming events are consumed correctly.
- [ ] Context Assembly is deterministic.
- [ ] Context Snapshot is immutable.
- [ ] Context Window Management is implemented.
- [ ] Tool Execution Cycle is implemented.
- [ ] Tool authorization happens before invocation.
- [ ] Tool results are correlated with Tool Calls.
- [ ] Agent Handoff is implemented.
- [ ] Delegation budgets are enforced.
- [ ] Cancellation and pause/resume are implemented.
- [ ] Checkpoint and recovery are implemented.
- [ ] Execution Journal is implemented.
- [ ] Observability events are emitted.
- [ ] PostgreSQL persistence is supported.
- [ ] Tests cover lifecycle, loop, context, tools, handoff, and recovery.

---

# 31. Implementation Roadmap

The implementation MUST proceed incrementally.

## Phase 1 — Domain Model and State Machines

Implement:

- Agent Definition.
- Agent.
- Agent Session.
- Agent Task.
- Task Result.
- Agent State Machine.
- Task State Machine.
- Agent Manager.

Deliverable: Agents and Tasks can be created, initialized, and managed without invoking a model.

## Phase 2 — Basic Agent Loop

Implement:

- Execution Context.
- Execution Budget.
- Agent Loop.
- Model Request Builder.
- Model Gateway integration.
- Final Response handling.

Deliverable: A simple Agent can complete a Task through multiple model calls.

## Phase 3 — Context Management

Implement:

- Context Assembly.
- Context Sources.
- Context Snapshot.
- Token estimation.
- Context Window validation.
- Sliding-window compaction.

Deliverable: Agent requests have deterministic and reproducible model context.

## Phase 4 — Tool Execution Cycle

Implement:

- Tool Call parsing.
- Tool authorization integration.
- Tool Runtime invocation.
- Tool Result handling.
- Tool execution journal.
- Tool approval.

Deliverable: Agent can use tools safely.

## Phase 5 — Streaming and Interruption

Implement:

- Stream Event consumer.
- Incremental response processing.
- Cancellation.
- Pause/resume.
- Deadline enforcement.

Deliverable: Agent execution can be observed and interrupted.

## Phase 6 — Checkpoint and Recovery

Implement:

- Execution Journal.
- Checkpoints.
- Persistence.
- Recovery manager.
- Tool operation reconciliation.

Deliverable: Agent execution can resume from safe boundaries.

## Phase 7 — Agent Delegation

Implement:

- Handoff Request.
- Context Transfer.
- Child Agent lifecycle.
- Delegation budgets.
- Result aggregation.

Deliverable: Bounded multi-Agent execution.

## Phase 8 — Production Hardening

Implement:

- Bounded scheduler.
- Concurrency limits.
- Middleware.
- Advanced context compaction.
- Observability.
- Security policies.
- Failure injection testing.

Deliverable: Production-ready Agent Runtime.

---

# 32. Architectural Decision Records

## ADR-001: Agent and Task Are Separate Entities

Decision: Agent lifecycle and Task lifecycle MUST be independent.

Reason:

- Agents can execute multiple Tasks.
- Tasks can be reassigned.
- Delegation requires independent Task ownership.
- Recovery requires stable Task identity.

## ADR-002: Explicit Agent Loop

Decision: Use an explicit state-driven execution loop.

Reason:

- Observable execution.
- Budget enforcement.
- Interruption.
- Recovery.
- Deterministic testing.

## ADR-003: Immutable Context Snapshots

Decision: Every model invocation MUST reference an immutable Context Snapshot.

Reason:

- Reproducibility.
- Debugging.
- Recovery.
- Context provenance.
- Model evaluation.

## ADR-004: Tool Execution Separation

Decision: Agent Runtime orchestrates; Tool Runtime executes.

Reason:

- Security.
- Capability authorization.
- Execution isolation.
- Independent tool lifecycle.

## ADR-005: Cooperative Interruption

Decision: Agent execution MUST support safe-point interruption.

Reason:

- Avoid arbitrary thread termination.
- Preserve execution consistency.
- Allow checkpointing.
- Prevent uncontrolled external side effects.

## ADR-006: Checkpointed Recovery

Decision: Recover from durable execution boundaries, not raw Lisp process memory.

Reason:

- Process restart support.
- External worker support.
- Persistent execution history.
- Stable recovery semantics.

## ADR-007: Explicit Handoff

Decision: Agent Handoff MUST transfer an explicit Task and Context Transfer object.

Reason:

- Clear ownership.
- Security.
- Budget accounting.
- Traceability.

---

# 33. Future RFCs

The following RFCs SHOULD extend this specification:

- **RFC-0008:** Plugin Packaging and Lifecycle.
- **RFC-0011:** Multi-Agent Orchestration and Scheduling.
- **RFC-0012:** Execution Backend and Security.
- **RFC-0013:** Memory and Retrieval Architecture.
- **RFC-0014:** Lisp-native DSL.
- **RFC-0015:** Persistence and Recovery.
- **RFC-0016:** Lisp Image Lifecycle, Live Programming and Development Environment.
- **RFC-0017:** Observability, Tracing, Evaluation and Agent Quality.
- **RFC-0019:** Developer Experience, Interactive Debugging and Agent Development Workbench.
- **RFC-0021:** Agent Workflow, Planning and Durable Execution.
- **RFC-0027:** RLM and Recursive Inference Runtime.

---

# 34. Final Design Principle

The Agent Runtime is the execution control plane of AILisp Harness.

Its long-term stability depends on seven rules:

1. Agent and Task are independent lifecycle entities.
2. Agent Loop is explicit, bounded, observable, and interruptible.
3. Context Assembly is deterministic and produces immutable snapshots.
4. Model Gateway owns model communication.
5. Tool Runtime owns external capability execution.
6. Agent Handoff transfers explicit tasks, context, and capabilities.
7. Recovery resumes from durable safe boundaries, not from assumptions about in-memory state.

The Agent Runtime MUST remain independent of provider protocols, tool
implementations, and persistence technologies. It is composed from built-in
core plugins and versioned service contracts through the bootstrap host and
profile plugin tree; concrete providers and backends remain replaceable
extension plugins.

It SHOULD provide the stable execution foundation for interactive Agents, autonomous workflows, delegated Agents, and future distributed Agent Workers.