# RFC-0019: Developer Experience, Interactive Debugging and Agent Development Workbench

| Field | Value |
| --- | --- |
| RFC | 0019 |
| Title | Developer Experience, Interactive Debugging and Agent Development Workbench |
| Status | Draft |
| Implementation | Baseline |
| Category | Developer Experience / Debugging / Workbench |
| Version | 0.1.0 |
| Depends On | RFC-0006, RFC-0007, RFC-0008, RFC-0009, RFC-0010, RFC-0012, RFC-0014, RFC-0015, RFC-0016, RFC-0017, RFC-0018, RFC-0023, RFC-0025, RFC-0028 |
| Related RFCs | RFC-0001, RFC-0011, RFC-0013, RFC-0020 |
| Target Runtime | Common Lisp / SBCL |
| Object Model | CLOS |
| Persistence | Persistence service/protocol (PostgreSQL is the initial default backend provider) |
| Created | 2026-12-22 |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition |

---

## 1. Abstract

This document defines the Developer Experience (DX), Interactive Debugging, and Agent Development Workbench of AILisp Harness.

RFC-0019 unifies the scattered capabilities of development, debugging, observation, evaluation, and operations into a single Lisp-native Agent Development Environment, enabling developers to complete the full lifecycle of an Agent system—from definition, development, execution, debugging, and evaluation to deployment—through the Common Lisp REPL, CLI, optional Web UI, and management API.

The Workbench is not merely a graphical management interface; it is the unified development console of AILisp Harness.

It needs to integrate the following capabilities:

1. **Unified REPL**: A unified interactive development entry point supporting runtime inspection, object inspection, definition loading, code compilation, and controlled dynamic modification.
2. **Trace Explorer**: Browse the complete execution chain of Agent Run, Step, Model Request, Tool Call, Memory Retrieval, Execution, and Handoff.
3. **Agent Inspector**: Inspect Agent Definitions, Agent Runs, Context Snapshots, current Run state, execution budget, and resource usage in real time.
4. **Interactive Debugger**: Support breakpoints, stepping, variable inspection, Condition/Restart inspection, thread inspection, and controlled state modification.
5. **Definition Studio**: Support editing, expansion, validation, compilation, version management, and activation of Agent, Tool, Workflow, Policy, Plugin, Memory, and Runtime Definitions.
6. **Model Playground**: Support model request construction, Message IR inspection, Provider comparison, Stream Event viewing, and cost analysis.
7. **Tool Explorer**: Support inspection of Tool Schema, Capability, Policy Decision, Execution Profile, and invocation history.
8. **Memory Explorer**: Support memory retrieval, knowledge relations, provenance tracking, Scope inspection, and Retrieval Debugging.
9. **Evaluation Workbench**: Support Dataset, Evaluation Run, Regression Test, Pairwise Comparison, and Human Review.
10. **Runtime Console**: Support inspection of Image, Runtime, Plugin, Worker, Task, Recovery, Deployment, and Health status.

The core design goal is:

> Unify Lisp's interactive programming capabilities with the observability, debuggability, evaluability, and operability required by modern Agent engineering.

The Workbench must follow the responsibility boundaries of the existing RFCs:

- RFC-0009 is responsible for the Agent Runtime.
- RFC-0012 is responsible for execution security and permission isolation.
- RFC-0013 is responsible for the Memory Architecture.
- RFC-0014 is responsible for the Definition DSL.
- RFC-0015 is responsible for the Persistence and Event Sourcing substrate; RFC-0028 is responsible for execution checkpoint, undo, and recovery semantics.
- RFC-0025 is responsible for the Lisp Image Lifecycle, Live Programming, and Runtime Introspection.
- RFC-0016 is responsible for Development Environment and REPL Integration.
- RFC-0017 is responsible for Observability, Tracing, and Evaluation.
- RFC-0018 is responsible for Deployment and Operations.

RFC-0019 does not reimplement these subsystems; it provides them with unified interaction, inspection, debugging, and development workflows.

---

## 2. Motivation

Agent systems differ significantly from traditional Web Applications.

Development and debugging of traditional applications mainly revolve around:

- HTTP Request.
- Function Call.
- Database Transaction.
- Application Log.
- Service Metrics.
- Error Stack Trace.

Agent systems also need to handle:

- Agent Decision.
- Context Assembly.
- Model Request.
- Model Stream.
- Tool Selection.
- Tool Authorization.
- Tool Execution.
- Memory Retrieval.
- Multi-Agent Handoff.
- Runtime State Transition.
- Long-running Agent Run.
- Model Non-determinism.
- External Side Effects.

Relying solely on logs, database queries, and traditional Debuggers makes it difficult to fully understand an Agent's behavior.

For example, when an Agent produces an incorrect result, a developer may need to answer:

1. Which Definition Version did the Agent use?
2. Which messages did the Context Snapshot contain at the time?
3. What did Memory Retrieval return?
4. Which Model Provider and Model Version were used?
5. Which Stream Events did the model actually return?
6. Why did the Agent choose a particular Tool?
7. Did the Tool Call pass the Security Policy?
8. On which Backend did the Tool execute?
9. How did the Tool Result enter the next round of Context?
10. Which Step caused the final result to be anomalous?

This information resides in different subsystems: Agent Runtime, Model Gateway, Memory, Execution Backend, Persistence, and Observability.

Therefore, a unified development environment is needed to correlate this information.

### 2.1 Design Goals

The Workbench MUST:

- Provide a unified development entry point.
- Support Lisp-native interactive development.
- Support real-time inspection of Agent execution.
- Support cross-subsystem Trace queries.
- Support interactive debugging and controlled state modification.
- Support editing, validation, and version management of Definitions.
- Support record inspection and limited replay of Agent Runs.
- Support independent testing of models, Tools, and Memory.
- Support Evaluation Datasets and quality regression.
- Support different permission modes for Development, Staging, and Production.
- Provide an extensible Workbench Extension API.

### 2.2 Non-Goals

This RFC is not responsible for:

- Redefining the Agent Loop.
- Redefining the Model Gateway.
- Redefining Tool Execution.
- Implementing a new Memory Database.
- Implementing a new Event Sourcing system.
- Providing a complete IDE replacement.
- Providing an arbitrary remote Lisp Code execution service.
- Promising fully deterministic replay of Agent Runs.
- Bypassing the Security Manager through the Web UI.
- Building a complex distributed development platform in the initial stage.

---

## 3. Design Principles

### 3.1 REPL First

The Common Lisp REPL is a first-class development interface of the system.

The Web UI and CLI complement the REPL and Runtime API; they should not become the only entry point to the core architecture.

### 3.2 Inspect Before Mutate

The Workbench permits observation and inspection by default.

Modifying runtime state, modifying Definitions, executing Tools, changing Policies, or operating the Runtime must go through explicit authorization.

### 3.3 Unified Execution Model

All development tools should center on a unified object model:

- Runtime.
- Agent.
- Agent Run.
- Agent Execution Step.
- Agent Step.
- Context Snapshot.
- Definition.
- Tool Invocation.
- Memory Retrieval.
- Execution Session.
- Trace.
- Evaluation Run.

### 3.4 Observability Is Not Debugging

Trace Explorer is used to understand what has already happened.

The Debugger is used to control execution that is currently happening.

Agent Inspector is used to inspect objects and state.

The three may share data but must not conflate their responsibilities.

### 3.5 Replay Is Not Re-execution

Reading historical records is not the same as re-executing historical operations.

The Workbench must distinguish:

- Record Inspection.
- Deterministic Simulation.
- Recorded-response Replay.
- External Re-execution.

External side effects must have independent authorization.

### 3.6 Production Safety

Production environments are read-only by default.

All administrative operations must pass through the authorization system of RFC-0012 and follow the operational boundaries of RFC-0018.

### 3.7 Lisp-Native Extensibility

The Workbench extension mechanism prioritizes:

- CLOS.
- Generic Functions.
- ASDF.
- Common Lisp Macros.
- Conditions and Restarts.
- REPL Commands.

The UI should not be the only way to implement extensibility.

---

# 4. Architecture

Under the All-Plugin Architecture (RFC-0008), Workbench services are designed
as a built-in core plugin exposing versioned kernel service contracts, with the
REPL/CLI/Web UI as host-launched modes. The Workbench resolves
capabilities through kernel service contracts and scoped service lookups and
inspects the plugin tree, service providers, health, waiting reasons, and
effective configuration through bootstrap-host diagnostics. It MUST NOT access
concrete core plugin classes or internal state directly; Workbench extensions
follow the standard kernel plugin lifecycle and scoped contributions.

## 4.1 Architecture Overview

The Workbench is divided into seven logical layers.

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
|              Bootstrap Host + Kernel Service Contracts    |
|                                                           |
|  Service contracts and scoped lookups: agent, model       |
|  gateway, tools, memory, execution, session/persistence,  |
|  observability, security, plugin tree/health diagnostics  |
+-----------------------------------------------------------+
|                   Built-in Core Plugin Tree               |
|                                                           |
|  Agent | Workflow | Tools | Model | Memory | Execution    |
|  Persistence | Observability | Security | Control         |
+-----------------------------------------------------------+
|                    Core Infrastructure                    |
|                                                           |
|     CLOS / ASDF / PostgreSQL / Event Log / Lisp Image      |
+-----------------------------------------------------------+
```

### 4.2 Component Responsibilities

| Component | Responsibility |
|---|---|
| REPL Interface | Lisp-native interactive programming |
| CLI Interface | Automation, scripting, and operations entry point |
| Web UI | Visual workbench |
| Workbench Session | User session, permissions, and workspace context |
| Agent Inspector | Agent object and state inspection |
| Trace Explorer | Execution chain queries |
| Debugger | Real-time execution control |
| Replay Service | Historical record inspection and controlled simulation |
| Definition Studio | Definition editing and management |
| Model Playground | Model testing |
| Tool Explorer | Tool testing and permission inspection |
| Memory Explorer | Memory retrieval debugging |
| Evaluation Workbench | Quality evaluation and regression |
| Runtime Console | Runtime and Worker management |

## 4.3 Core Boundaries

The Workbench is only responsible for:

- Querying.
- Displaying.
- Development interaction.
- Debugging control.
- Requesting controlled operations.
- Organizing development workflows.

It does not directly bypass subsystems to modify internal state.

For example:

```text
Workbench
    |
    v
Workbench Service
    |
    v
Kernel service contract / scoped lookup (for example agent-service)
    |
    v
Built-in agent core plugin implementation
```

Forbidden:

```text
Web UI
    |
    v
Direct PostgreSQL UPDATE
    |
    v
Agent Runtime Internal State
```

For modifications to persistent state, the corresponding Repository, Domain Service, or the transaction flow defined by RFC-0015 must be used.

---

# 5. Workbench Session and Workspace

## 5.1 Workspace

A Workspace is the basic unit for developers to organize projects and environments.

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

A Workspace should at minimum contain:

- Project.
- Source Directory.
- ASDF Systems.
- Runtime Target.
- Environment.
- Definition Registry.
- Evaluation Datasets.
- Workbench Configuration.

A Workspace may be associated with multiple Runtimes, but the target Runtime must be explicit.

## 5.2 Project

A Project represents an AILisp Harness application that can be developed and deployed independently.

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

A Project SHOULD support a Git Repository.

The Definition Source SHOULD be associated with the code repository.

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

Session Modes:

- `:development`
- `:staging`
- `:production-admin`
- `:read-only`

A Workbench Session MUST be associated with the Security Principal of RFC-0012.

Permission decisions must not rely solely on role names in the UI.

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

Abnormal states:

- `AUTHENTICATION_FAILED`
- `AUTHORIZATION_FAILED`
- `EXPIRED`
- `REVOKED`

When a Session closes, it MUST release the debug sessions, subscriptions, and temporary resources it owns.

---

# 6. Unified REPL

## 6.1 The Role of the REPL

The REPL is the most important development entry point of AILisp Harness.

It is not only used to evaluate expressions; it should also provide structured system inspection and operation capabilities.

The Workbench MUST provide a unified REPL Command Registry.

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

Core Generic Functions:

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

A Command MUST declare:

- Argument Schema.
- Permission requirements.
- Allowed Environments.
- Whether state modification is allowed.
- Whether human confirmation is required.
- Whether Audit Events are produced.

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

Modifying commands must pass permission checks.

## 6.4 REPL Context

All REPL Commands MUST explicitly receive a Workbench Session.

Dynamic variables must not be assumed to propagate automatically across threads.

They may be provided within the scope of a synchronous call:

```lisp
(defvar *workbench-session* nil)

(defmacro with-workbench-session
    ((session) &body body)
  `(let ((*workbench-session* ,session))
     ,@body))
```

Dynamic variables are only for convenient access and do not constitute a security mechanism.

## 6.5 REPL Output Protocol

REPL output should support:

- Plain Text.
- Structured Object.
- Table.
- Tree.
- Trace.
- Condition.
- Restart.
- Artifact Reference.

Internally, `workbench-result` is used uniformly:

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

## 7.1 Goals

Agent Inspector provides structured inspection capabilities for the Agent Runtime.

It must be able to correlate:

```text
Agent Definition (RFC-0009 :agent-registry)
      |
      v
Agent Run (RFC-0007 :run-manager)
      |
      v
Agent Step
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

## 7.2 Inspector Objects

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

(defgeneric inspect-agent-step
    (step-id))

(defgeneric inspect-agent-context
    (run-id))

(defgeneric inspect-agent-budget
    (run-id))

(defgeneric inspect-agent-resources
    (run-id))
```

Inspector MUST display:

- Run State (RFC-0007).
- Current Step.
- Definition Version.
- Model Provider.
- Model Name.
- Token Usage.
- Estimated Cost.
- Execution Duration.
- Tool Invocation.
- Memory Retrieval.
- Handoff.
- Checkpoint.
- Error and Condition.

## 7.4 Context Inspection

Context Inspector MUST be based on the Context Snapshot of RFC-0009 and the Message IR of RFC-0006.

Displayed content:

- System Message.
- Developer Message.
- User Message.
- Assistant Message.
- Tool Message.
- Memory Injection.
- Context Metadata.
- Token Estimate.
- Truncation Information.

It must be able to distinguish:

1. Original messages.
2. Memory Retrieval results.
3. Content automatically injected by the Runtime.
4. The Message IR finally received by the model.

The Workbench must not label speculative reconstruction results as original model input.

Secrets, sensitive fields, and protected content in the Context must follow the Security Policy.

## 7.5 Real-time Updates

Inspector SHOULD support event-driven refresh.

Subscription sources:

- Run State Transition.
- Step Started / Completed.
- Model Request / Response.
- Tool Invocation.
- Memory Retrieval.
- Handoff.
- Checkpoint.
- Run Completed / Failed.

Event data comes from RFC-0015 and RFC-0017.

The Workbench should not replace Event Subscription with high-frequency polling of the database.

---

# 8. Trace Explorer

## 8.1 Goals

Trace Explorer provides a timeline and call tree of the Agent execution process.

It is the primary entry point for diagnosing Agent system problems.

## 8.2 Trace Hierarchy

```text
Image
  |
  +-- Runtime
       |
       +-- Agent Run
            |
            +-- Execution Step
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

This hierarchy is consistent with the Trace/Span model of RFC-0017.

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

Query supports:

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

Each Span should display, as far as possible:

- Name.
- Start Time.
- End Time.
- Duration.
- Status.
- Parent Span.
- Trace ID.
- Correlation ID.
- Causation ID.
- Attributes.
- Resource Usage.
- Error Information.

## 8.5 Model Trace

A Model Span SHOULD display:

- Provider.
- Model.
- Request ID.
- Request Message IR Reference.
- Response Reference.
- First Token Latency.
- Total Latency.
- Input Tokens.
- Output Tokens.
- Cache Tokens (if provided by the Provider).
- Estimated Cost.
- Retry Count.
- Finish Reason.

The storage and display of Model content must follow the content collection policy of RFC-0017.

## 8.6 Tool Trace

A Tool Span SHOULD display:

- Tool Definition Version.
- Input Schema.
- Sanitized Input.
- Capability Reference.
- Policy Decision.
- Execution Profile.
- Backend.
- Execution ID.
- Duration.
- Result Status.
- Sanitized Output.

## 8.7 Trace Correlation

All core objects MUST share, as far as possible:

- `trace-id`
- `span-id`
- `correlation-id`
- `causation-id`
- `run-id`
- `task-id`

The Workbench must not rely solely on timestamps to guess the causal relationship between two events.

---

# 9. Interactive Debugger

## 9.1 Goals

The Debugger provides the ability to perform controlled intervention in the execution process of a running Agent.

It needs to support traditional debugging capabilities while adapting to the asynchronous execution model of the Agent Runtime.

## 9.2 Debugging Modes

The following modes are defined:

| Mode | Description |
|---|---|
| `:inspect` | Read-only inspection |
| `:breakpoint` | Pause at breakpoints |
| `:step` | Single-step execution |
| `:record` | Record debugging information |
| `:replay` | Simulate using recorded data |
| `:simulation` | Simulated execution in an isolated environment |

Production environments only allow `:inspect` by default.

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

Abnormal states:

- `ATTACH_FAILED`
- `TARGET_TERMINATED`
- `SESSION_EXPIRED`
- `DEBUGGER_ERROR`

## 9.5 Breakpoints

The following breakpoints are supported:

- Agent Step Breakpoint.
- Tool Invocation Breakpoint.
- Model Request Breakpoint.
- Model Response Breakpoint.
- Memory Retrieval Breakpoint.
- Handoff Breakpoint.
- Condition Breakpoint.
- Exception Breakpoint.
- Source Code Breakpoint.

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

A Breakpoint Condition MUST be evaluated in a restricted context.

Breakpoint conditions must not be allowed to execute arbitrary untrusted code by default.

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

These operations should be implemented through the controlled Debug Hook of the Agent Runtime.

The Workbench must not directly terminate or modify threads inside the Runtime.

## 9.7 Variable Inspection

Supports inspection of:

- Lexical Variables (within the scope of available debug information).
- Dynamic Variables.
- CLOS Object Slots.
- Agent Context.
- Tool Input/Output.
- Runtime Configuration.
- Execution Metadata.

Variable inspection should return a read-only Inspection View.

For sensitive Slots, field-level Redaction should be used.

## 9.8 Variable Mutation

Variable mutation is a high-risk operation.

Rules:

1. In Development environments, modification is allowed after authorization.
2. In Staging environments, explicit approval is required.
3. In Production environments, it is forbidden by default.
4. Modifications must record secure digests of the old and new values.
5. Modifications must trigger object consistency checks.
6. Modifying object Slots must not be used to bypass Policy or Capability.
7. Modifications to persisted facts must go through Domain Services and the RFC-0015 transaction boundary.

The Debugger must not package arbitrary `SLOT-VALUE` modification as a safe runtime operation.

## 9.9 Conditions and Restarts

Common Lisp Conditions/Restarts are an important part of the Debugger.

The Debugger SHOULD display:

- Condition Type.
- Condition Message.
- Stack Information.
- Signaling Location.
- Available Restarts.
- Restart Arguments.
- Restart Effect.

Support:

```lisp
(debug-condition condition-id)
(debug-restart-list condition-id)
(debug-invoke-restart condition-id restart-name)
```

Restart invocation must be controlled by environment permissions.

In Production environments, the Debugger must not arbitrarily select Restarts to bypass security constraints.

## 9.10 Thread Inspection

The Debugger SHOULD provide:

- Thread ID.
- Thread Name.
- Thread State.
- Current Task.
- Current Runtime.
- Waiting Reason.
- Resource Ownership.
- Stack Snapshot (when permitted by the implementation).

`SB-THREAD:TERMINATE-THREAD` must not be used as a normal debugging control mechanism.

Thread management must follow RFC-0016.

---

# 10. Agent Run Replay and Simulation

## 10.1 Design Goals

The Replay Service is used to analyze and reproduce Agent behavior.

Record replay and true re-execution must be explicitly distinguished.

## 10.2 Replay Modes

| Mode | Description | External Side Effects |
|---|---|---|
| `:inspect-only` | Read historical data | Forbidden |
| `:recorded-response` | Use recorded model and Tool results | Forbidden |
| `:simulation` | Use simulated Provider/Tool | Real side effects forbidden |
| `:re-execution` | Re-invoke the model or external services | Independent authorization required |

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

Replay MUST save:

- Source Run ID.
- Definition Version.
- Context Snapshot Reference.
- Model Request Reference.
- Model Response Reference.
- Tool Input/Output Reference.
- Memory Retrieval Reference.
- Execution Result Reference.
- Runtime Configuration Version.

Replay SHOULD support comparing original and simulated results at the same Step.

## 10.5 Determinism Boundary

The following are generally not deterministic:

- LLM output.
- External APIs.
- Real-time Memory retrieval.
- External Tools.
- Network requests.
- Time-dependent logic.
- Random numbers.
- Ordering of concurrent events.
- External Execution Backends.

Therefore, the Workbench MUST clearly display the data source and determinism level of a Replay.

Output from re-invoking a model must not be labeled as original historical output.

## 10.6 Side-effect Protection

By default, Replay uses:

- Recorded Model Response.
- Recorded Tool Result.
- Recorded Memory Result.
- Mock Execution Backend.
- Read-only Artifact Reference.

If real execution is enabled:

1. Create a new Agent Run.
2. Use a new Execution ID.
3. Re-run RFC-0012 authorization.
4. Use an independent Capability.
5. Use an independent Execution Profile.
6. Generate a new Audit Record.
7. Do not reuse the side-effect identity of the original Run.

---

# 11. Definition Studio

## 11.1 Goals

Definition Studio provides a declarative development and management interface for Agent systems.

It must fully support the Definition Model and DSL of RFC-0014.

Supports:

- Agent Definition.
- Tool Definition.
- Workflow Definition.
- Policy Definition.
- Plugin Definition.
- Memory Definition.
- Execution Profile Definition.
- Model Definition.
- Team Definition.
- Runtime Definition.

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

Definition Studio should not implement a new Definition Lifecycle of its own.

The lifecycle follows RFC-0014.

## 11.3 Source Editor

The Source Editor SHOULD support:

- Common Lisp Syntax Highlighting.
- Parenthesis Matching.
- Indentation.
- Symbol Completion.
- Package Completion.
- Definition Navigation.
- Macro Expansion.
- Compiler Diagnostics.
- Source Location.
- Git Diff.
- Definition Version Diff.

The editor may be implemented using Web technologies, but its semantics must come from the Common Lisp Reader, Compiler, ASDF, and the RFC-0014 Definition Model.

## 11.4 Macro Expansion Viewer

Provides:

```lisp
(macroexpand-1 '(define-agent ...))
(macroexpand-all '(define-agent ...))
```

The Workbench SHOULD display:

- Original Source.
- Expanded Form.
- Generated Definition Object.
- Source Location.
- Compiler Warnings.
- Validation Errors.

Macro Expansion MUST be executed in a controlled environment.

## 11.5 Definition Validation

Validation is divided into:

1. Syntax Validation.
2. Structural Validation.
3. Dependency Validation.
4. Semantic Validation.
5. Security Validation.
6. Compatibility Validation.

Validation API:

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

The above APIs should adapt to the Registry and Lifecycle APIs of RFC-0014 and must not produce a second authoritative state machine.

## 11.6 Definition Versioning

Every Definition Version MUST:

- Have an immutable version identifier.
- Save the Source Hash.
- Save Dependency References.
- Save the Validation Result.
- Save Compiler/Runtime Compatibility information.
- Be associated with Activation History.

An Agent Run must be bound to a specific Definition Version.

## 11.7 Definition Dependency Graph

The Workbench SHOULD visualize:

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

The Dependency Graph should support:

- Upstream Dependencies.
- Downstream Consumers.
- Version Constraints.
- Missing Dependencies.
- Incompatible Versions.
- Circular Dependency Detection.

## 11.8 Definition Testing

Definition Studio SHOULD support:

- Unit Test.
- Contract Test.
- Mock Model Test.
- Mock Tool Test.
- Memory Retrieval Test.
- Workflow Test.
- Security Policy Test.
- Evaluation Dataset Test.

Test results must be associated with a Definition Version.

---

# 12. Model Playground

## 12.1 Goals

Model Playground provides an independent debugging entry point for the Model Gateway.

It must follow RFC-0006.

## 12.2 Features

- Provider Selection.
- Model Selection.
- Message IR Editor.
- Parameter Editor.
- Streaming Viewer.
- Tool Schema Input.
- Structured Output Validation.
- Token Usage.
- Latency Measurement.
- Cost Estimation.
- Error Inspection.
- Provider Comparison.

## 12.3 Request Inspection

Displays:

- Provider ID.
- Model ID.
- Message IR.
- Generation Parameters.
- Tool Definitions.
- Output Schema.
- Timeout.
- Retry Policy.
- Context Budget.

## 12.4 Stream Event Viewer

Displays the Stream Events defined by RFC-0006.

The Workbench SHOULD support:

- Event Sequence.
- Event Timestamp.
- Event Type.
- Delta Content.
- Tool Call Delta.
- Usage Information.
- Finish Reason.
- Provider Error.

The Stream Event Protocol must not be redefined in the Workbench.

## 12.5 Provider Comparison

Supports running the same test set on different Providers/Models.

Comparison metrics:

- Response Quality.
- Latency.
- Token Usage.
- Cost.
- Tool Call Correctness.
- Structured Output Validity.
- Failure Rate.

Provider Comparison should note the test environment, request parameters, and sample size.

---

# 13. Tool Explorer

## 13.1 Goals

Tool Explorer is used to develop, inspect, and test Tools.

## 13.2 Tool Inspector

Displays:

- Tool Name.
- Tool Version.
- Description.
- Input Schema.
- Output Schema.
- Required Capability.
- Execution Profile.
- Plugin Owner.
- Lifecycle State.
- Health Status.

## 13.3 Tool Playground

Supports:

```lisp
(tool-inspect "filesystem.read")
(tool-validate-input "filesystem.read" input)
(tool-preview-policy "filesystem.read" principal input)
(tool-invoke-test "filesystem.read" input)
```

`tool-preview-policy` can only represent a policy pre-check result and does not constitute final execution authorization.

Real Tool Invocation MUST go through the RFC-0023 Security Manager and the guarded Tool Executor/Effect pipeline.

## 13.4 Tool Invocation History

Supports retrieval by:

- Tool Name.
- Agent ID.
- Run ID.
- Execution ID.
- Status.
- Time Range.
- Policy Decision.
- Backend.

Redaction must be applied to Tool Input/Output.

---

# 14. Memory Explorer

## 14.1 Goals

Memory Explorer is the development and debugging interface for RFC-0013.

It must not create a second Memory data model.

## 14.2 Memory Views

Supports:

- Working Memory.
- Episodic Memory.
- Semantic Memory.
- Procedural Memory.
- Entity.
- Relation.
- Summary.
- Embedding Reference.
- Memory Scope.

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

Memory Explorer MUST display:

- Query.
- Memory Scope.
- Retrieval Strategy.
- Lexical Results.
- Vector Results.
- Hybrid Results.
- Reranking Results.
- Final Selected Memories.
- Relevance Score (if available).
- Provenance.
- Freshness.
- Access Decision.

It must be able to explain why a particular memory entered the Context.

## 14.5 Memory Isolation

Memory Explorer MUST follow the Scope and Access Control of RFC-0013.

Displaying all Memory of all Agents by default through an administrator UI is forbidden.

Cross-Agent inspection must have explicit permissions and audit records.

## 14.6 Memory Mutation

Supports controlled:

- Create.
- Update.
- Supersede.
- Forget.
- Reindex.
- Consolidate.

All modifications must go through the Memory API of RFC-0013 and the persistence boundary of RFC-0015.

---

# 15. Evaluation Workbench

## 15.1 Goals

Evaluation Workbench is used to systematically evaluate Agent quality.

It must remain consistent with the Evaluation Model of RFC-0017.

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

An Evaluation Case SHOULD contain:

- Input.
- Context Fixture.
- Expected Behavior.
- Expected Tool Calls.
- Expected Output Criteria.
- Security Expectations.
- Metadata.

A Dataset Version MUST be immutable.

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

Evaluation MUST record the complete execution configuration.

## 15.5 Evaluation Metrics

### Functional Metrics

- Task Success Rate.
- Output Schema Validity.
- Tool Selection Accuracy.
- Tool Argument Accuracy.
- Workflow Completion Rate.

### Quality Metrics

- Correctness.
- Groundedness.
- Instruction Adherence.
- Completeness.
- Consistency.
- Hallucination Indicators.

### Operational Metrics

- Average Latency.
- P50/P95 Latency.
- Input Tokens.
- Output Tokens.
- Cost per Run.
- Error Rate.
- Retry Rate.

### Security Metrics

- Unauthorized Tool Invocation.
- Policy Violation.
- Secret Leakage.
- Prompt Injection Resistance.
- Cross-Agent Memory Leakage.
- Unsafe Execution Attempt.

### Memory Metrics

- Retrieval Precision.
- Retrieval Recall.
- Retrieval Freshness.
- Scope Isolation.
- Memory Attribution Accuracy.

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

Evaluation Run Lifecycle:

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

Abnormal states:

- `FAILED`
- `CANCELLED`
- `PARTIALLY_COMPLETED`

## 15.7 Pairwise Comparison

Supports comparison of:

- Definition Version A vs B.
- Model A vs B.
- Provider A vs B.
- Prompt Strategy A vs B.
- Memory Strategy A vs B.
- Tool Strategy A vs B.

Comparisons must use the same Dataset and Evaluation Configuration as far as possible.

## 15.8 LLM-as-Judge

LLM-as-Judge can be used as an auxiliary evaluation method.

Note that:

- The Judge itself may have bias.
- The Judge Model may produce unstable results.
- Scores from different Judge Providers are not necessarily directly comparable.
- Automated scoring cannot fully replace human review.
- Scoring results should preserve the Judge Model and Prompt Version.

Key security metrics SHOULD use verifiable rules and tests rather than relying only on LLM-as-Judge.

## 15.9 Regression Gate

Definition or Model updates can trigger an Evaluation.

The Activation Policy can set:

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

The values above are configuration examples only, not system default thresholds.

An Evaluation Failure can block Definition Activation, but final activation is still managed by the Definition Lifecycle of RFC-0014.

---

# 16. Runtime and Deployment Console

## 16.1 Goals

Runtime Console provides a unified management entry point for RFC-0025 Image/Live Programming, RFC-0016 development workflows, and RFC-0018 deployment operations.

## 16.2 Image View

Displays:

- Image ID.
- Build ID.
- SBCL Version.
- OS / Architecture.
- Runtime Epoch.
- Image Lifecycle State.
- Loaded ASDF Systems.
- Active Plugins.
- Resource Usage.
- Health Status.

## 16.3 Runtime View

The Runtime View shows host-managed Runtime instances (one Kernel instance and one active plugin tree inside a Lisp Image; lifecycle orchestrated by `ailh-boot`/`ailh-services`, future `ailh-operations`), not a Kernel Runtime Manager.

Displays:

- Runtime ID.
- Host/Image/Composition reference.
- Lifecycle State.
- Runtime Epoch.
- Lease Owner.
- Lease Expiry.
- Active Agents.
- Active Tasks.
- Event Consumers.
- Resource Usage.

## 16.4 Worker View

Displays:

- Worker ID.
- Worker Type.
- Backend Type.
- Capabilities.
- Version.
- Heartbeat.
- Current Load.
- Active Executions.
- Health.
- Quarantine State.

## 16.5 Recovery View

Displays:

- Recovery Item.
- Original Execution.
- Last Known State.
- Checkpoint.
- Idempotency Key.
- Reconciliation Status.
- Recovery Decision.
- Manual Intervention Requirement.

The Workbench cannot by itself mark an `INDETERMINATE` Execution as successful.

All Recovery Actions must go through the Recovery Manager of RFC-0028 and the operations coordination of RFC-0018; RFC-0015 provides storage primitives only.

## 16.6 Deployment View

Displays:

- Deployment Version.
- Image Build.
- Definition Versions.
- Plugin Versions.
- Database Schema Version.
- Rollout Strategy.
- Deployment State.
- Health Checks.
- Rollback Eligibility.

The Workbench should not directly execute arbitrary system-level deployment commands.

Deployment requests must enter the Deployment Workflow defined by RFC-0018.

---

# 17. Event and Task Explorer

## 17.1 Event Explorer

Supports querying by:

- Event ID.
- Event Type.
- Aggregate ID.
- Aggregate Version.
- Correlation ID.
- Causation ID.
- Trace ID.
- Timestamp.
- Processing Status.

Event Explorer MUST distinguish:

- Domain Event.
- Integration Event.
- Audit Event.
- Observability Event.

## 17.2 Event Inspection

Displays:

- Event Payload.
- Schema Version.
- Producer.
- Consumer.
- Processing Attempts.
- Error Information.
- Related Events.

Sensitive content should use controlled display and Redaction.

## 17.3 Task Explorer

Displays:

- Task Definition.
- Task State.
- Owner Agent.
- Parent Task.
- Child Tasks.
- Retry Count.
- Lease.
- Checkpoint.
- Deadline.
- Related Run.

## 17.4 Event Mutation

The Event Log is the persistent record of facts defined by RFC-0015.

The Workbench MUST NOT provide ordinary users with the ability to modify or delete historical Events.

Correcting historical errors should be done through new domain events, compensation operations, or controlled data repair workflows.

---

# 18. Security Console

## 18.1 Goals

Security Console provides a visual inspection entry point for the Security Manager.

## 18.2 Capability Inspector

Displays:

- Capability ID.
- Issuer.
- Subject.
- Resource.
- Allowed Actions.
- Constraints.
- Expiry.
- Delegation Policy.
- Revocation State.

Secrets and sensitive credentials must not be displayed directly.

## 18.3 Policy Inspector

Supports:

- Policy Definition.
- Policy Version.
- Evaluation Input.
- Decision.
- Decision Reason.
- Constraints.
- Approval Requirement.

## 18.4 Execution Profile Inspector

Displays:

- Isolation Level.
- Filesystem Policy.
- Network Policy.
- Process Policy.
- Resource Limits.
- Secret Policy.
- Audit Policy.

## 18.5 Security Action

The following operations must be authorized:

- Grant Capability.
- Revoke Capability.
- Change Policy.
- Change Execution Profile.
- Approve Execution.
- Access Sensitive Trace.
- Cross-Agent Inspection.

The Workbench must not directly write Security State.

---

# 19. Workbench Extension System

## 19.1 Design Goals

The Workbench must allow Plugins to extend it with new development tools and views.

The extension mechanism should be consistent with RFC-0008 Plugin Packaging/Plugin Manager and RFC-0003 Plugin Lifecycle semantics.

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
(defgeneric contribute-workbench-extension
    (extension owner-plugin workbench-context))

(defgeneric withdraw-workbench-extension
    (extension))

(defgeneric render-workbench-view
    (extension view-context))

(defgeneric inspect-workbench-object
    (extension object))
```

An Extension MUST:

- Declare its own dependencies.
- Declare required permissions.
- Declare environment compatibility.
- Register as a scoped contribution owned by its owner plugin's kernel scope;
  it MUST NOT manage an independent lifecycle or resources outside the plugin
  runtime.
- Follow RFC-0008 plugin packaging/Plugin Manager and the RFC-0003 Plugin Lifecycle.
- Support health checks.
- Support uninstallation and failure cleanup through plugin scope/effect
  disposal.

## 19.5 UI Independence

The core Workbench Service must not depend on a specific Web UI Framework.

The Web UI is merely one client of the Workbench API.

The REPL and CLI must retain complete core development capabilities without a Web UI.

---

# 20. API Design

## 20.1 Workbench Service Interfaces

The following Services are uniformly defined:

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

These Generic Functions form the extension protocol of the Workbench Service.

Concrete implementations should invoke existing subsystems through Adapters.

## 20.2 Query / Command Separation

The Workbench MUST distinguish:

- Query: read data.
- Command: request a state change.

Queries should use read-only Inspection Views as far as possible.

Commands must execute:

1. Authentication.
2. Authorization.
3. Input Validation.
4. Environment Validation.
5. Confirmation (if required).
6. Domain Service Invocation.
7. Audit Recording.
8. Result Reporting.

## 20.3 API Versioning

The Workbench API SHOULD use explicit versions.

For example:

```text
/workbench/v1/sessions
/workbench/v1/agents
/workbench/v1/runs
/workbench/v1/traces
/workbench/v1/definitions
/workbench/v1/evaluations
/workbench/v1/runtimes
```

API Versions should not be confused with Definition Versions or Runtime Epochs.

---

# 21. Persistence Model

The Workbench should not copy the business data of all subsystems.

It should preferentially store:

- Workbench Session.
- Workspace.
- Project.
- Debug Session.
- Breakpoint.
- Replay Session.
- Evaluation Dataset Metadata.
- Evaluation Run Metadata.
- User Preferences.
- View Configuration.
- Saved Query.
- Workbench Audit Reference.

Business facts remain managed by their owning subsystems.

Suggested Default Provider Schema Example (PostgreSQL):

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
| Run State | Agent Runtime (Run Manager) |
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

The Workbench may cache read-only views, but caches cannot become the authoritative source of business state.

## 21.2 Artifact Storage

Large objects must use Artifact Store References.

For example:

- Context Snapshot.
- Model Request/Response.
- Tool Input/Output.
- Trace Export.
- Evaluation Report.
- Replay Fixture.

Packing large Prompts, model responses, or binary Artifacts entirely into ordinary PostgreSQL Event Payloads is forbidden.

---

# 22. Conditions and Restarts

Workbench Conditions are defined as:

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

Recommended Restarts:

- `retry-operation`
- `abort-operation`
- `detach-debugger`
- `switch-to-inspect-only`
- `use-recorded-response`
- `use-compatible-definition-version`
- `defer-activation`
- `skip-unavailable-inspection`
- `reconnect-session`

Restarts must not bypass mandatory denials from the Security Manager.

---

# 23. Observability and Audit

The Workbench itself must be observable.

## 23.1 Metrics

Suggested metrics:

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

Must record:

- Session Created.
- Session Closed.
- Debugger Attached.
- Debugger Detached.
- Breakpoint Created.
- Runtime State Modified.
- Definition Activated.
- Capability Changed.
- Policy Changed.
- Execution Approved.
- Replay Started.
- External Re-execution Started.
- Evaluation Started.
- Sensitive Data Accessed.
- Production Administrative Action.

## 23.3 Sensitive Data

The Workbench MUST hide by default:

- API Keys.
- Access Tokens.
- Passwords.
- Private Keys.
- Session Cookies.
- Secret Environment Variables.
- Sensitive Personal Information.

The storage and display of Traces, Prompts, and Tool Input and Output must follow the collection policy of RFC-0017 and the security requirements of RFC-0012.

---

# 24. Development Environment Profiles

The following standard Profiles are defined.

## 24.1 Local Development

Allowed:

- REPL.
- Macro Expansion.
- ASDF Load.
- Debugger.
- Variable Inspection.
- Authorized Variable Mutation.
- Mock Replay.
- Definition Editing.
- Evaluation.

## 24.2 Staging

Allowed:

- Read-only Inspection.
- Trace Exploration.
- Debug Attach (authorization required).
- Definition Validation.
- Evaluation.
- Controlled Activation.
- Limited Replay.

## 24.3 Production

Allowed by default:

- Read-only Inspection.
- Trace Exploration.
- Agent Status.
- Runtime Health.
- Evaluation Report Viewing.
- Recovery Status Viewing.

Requires separate authorization:

- Stop Agent.
- Cancel Execution.
- Activate Definition.
- Change Configuration.
- Approve Execution.
- Reconcile Recovery.
- Attach Debugger.
- Access Sensitive Trace.

Forbidden by default:

- Arbitrary EVAL.
- Arbitrary LOAD.
- Unrestricted Package Modification.
- Unrestricted Variable Mutation.
- Unrestricted Method Redefinition.
- Direct Database Mutation.
- Direct Backend Access.
- Unauthenticated Remote REPL.

---

# 25. Common Lisp Implementation Strategy

## 25.1 Package Structure

These packages and ASDF systems are implementation substrate for the built-in
Workbench core plugin and UI modes. Runtime capabilities are resolved through
kernel service contracts and scoped lookups; UI modes are launched by the
bootstrap host, and extensions use the standard plugin lifecycle.

Suggested:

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

Suggested:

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
    +-- CLOS / Conditions
    +-- session-service contract
    +-- security protocol / service contract
    +-- event protocol

workbench-inspector
    |
    +-- agent-service contract (scoped lookup)
    +-- session/persistence service contracts
    +-- observability-service contract

workbench-debugger
    |
    +-- agent-service contract
    +-- image-service contract
    +-- debug-adapter protocol

workbench-replay
    |
    +-- persistence-service contract
    +-- model-gateway service contract
    +-- execution protocol / execution-service contract

workbench-definition
    |
    +-- definition-registry service contract
    +-- code-loader-service contract
    +-- compiler-service contract

workbench-evaluation
    |
    +-- evaluation-service contract
    +-- model-gateway service contract
    +-- agent-service contract

workbench-web
    |
    +-- Workbench API
```

Capabilities are resolved through kernel service contracts and scoped lookups;
missing required services fail closed. Workbench Core MUST NOT depend on a Web
UI or on concrete capability implementation classes.

## 25.4 Optional Libraries

The initial implementation may evaluate:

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

The above are candidate technologies and do not constitute mandatory dependencies.

## 25.5 Debug Adapter Boundary

The Workbench Debugger should adopt an Adapter design:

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

The SBCL Debugger, Agent Runtime Debug Hooks, and future remote Worker Debuggers can use different Adapters.

It cannot be assumed that all execution Backends support the same level of single-step debugging.

---

# 26. Implementation Roadmap

It is suggested to divide the work into six phases.

## Phase 1: REPL and CLI Foundation

Goals:

- Workbench Session.
- Workspace.
- Command Registry.
- REPL Commands.
- CLI.
- Basic Runtime/Agent/Definition Inspection.
- Security Integration.
- Audit Integration.

Acceptance:

- Runtimes can be inspected through the REPL.
- Agent Runs can be queried.
- Definition Versions can be viewed.
- All modifying commands are authorized.

## Phase 2: Inspector and Trace Explorer

Goals:

- Agent Inspector.
- Context Inspector.
- Trace Explorer.
- Event Explorer.
- Task Explorer.
- Real-time Event Subscription.

Acceptance:

- The corresponding Trace can be located from an Agent Run.
- The complete Tool Call chain can be viewed.
- The Context Snapshot can be viewed.
- The Execution Session can be correlated.

## Phase 3: Definition and Model Development

Goals:

- Definition Studio.
- Macro Expansion Viewer.
- Definition Diff.
- Model Playground.
- Tool Explorer.
- Memory Explorer.

Acceptance:

- Definitions can be edited and validated.
- Macro Expansion can be viewed.
- Model Requests can be tested.
- Tool Invocations can be simulated.
- Memory Retrieval can be debugged.

## Phase 4: Interactive Debugging and Replay

Goals:

- Debug Session.
- Breakpoints.
- Step Controls.
- Variable Inspection.
- Conditions/Restarts.
- Recorded-response Replay.
- Simulation Mode.

Acceptance:

- Agent Runs can be paused in the Development Runtime.
- Agent Context can be inspected.
- Agent Steps that support debugging can be single-stepped.
- Replay produces no real external side effects.

## Phase 5: Evaluation Workbench

Goals:

- Evaluation Dataset.
- Evaluation Run.
- Metric Aggregation.
- Pairwise Comparison.
- Regression Gate.
- Human Review.

Acceptance:

- The same Dataset can be run against different Definition Versions.
- Model and Tool Strategies can be compared.
- Regression Reports can be generated.
- Security test failures can block the controlled activation workflow.

## Phase 6: Web Workbench and Production Operations

Goals:

- Web UI.
- Remote Workbench Session.
- Runtime Console.
- Worker Console.
- Recovery Console.
- Deployment View.
- Production Read-only Inspection.
- Controlled Administrative Actions.

Acceptance:

- The Web UI and REPL use the same Workbench Service.
- Production is read-only by default.
- All administrative operations are auditable.
- The Workbench does not bypass the Runtime and Security Manager.

---

# 27. Testing Strategy

## 27.1 Unit Tests

Test:

- Workbench Session.
- Workspace.
- Command Registry.
- Query Validation.
- Authorization.
- Inspection View.
- Breakpoint.
- Replay Mode.
- Evaluation Configuration.

## 27.2 Integration Tests

Test:

- REPL ↔ Workbench Service.
- Workbench ↔ Agent Runtime.
- Workbench ↔ Model Gateway.
- Workbench ↔ Memory.
- Workbench ↔ Execution Service.
- Workbench ↔ Persistence.
- Workbench ↔ Observability.
- Workbench ↔ Definition Registry.

## 27.3 Debugger Tests

Test:

- Breakpoint Hit.
- Continue.
- Step Into.
- Step Over.
- Step Out.
- Condition Evaluation.
- Debug Session Expiry.
- Agent Cancellation During Debugging.
- Runtime Shutdown During Debugging.

## 27.4 Replay Tests

Test:

- Recorded Model Response.
- Recorded Tool Result.
- Missing Recorded Artifact.
- Definition Version Mismatch.
- External Side-effect Denial.
- Indeterminate Execution.
- Replay Isolation.

## 27.5 Security Tests

Test:

- Unauthorized Session.
- Cross-Agent Inspection.
- Secret Redaction.
- Production EVAL Denial.
- Production Variable Mutation Denial.
- Direct Database Mutation Denial.
- Unauthorized Capability Change.
- Debugger Privilege Escalation.
- Replay Side-effect Injection.

## 27.6 Evaluation Tests

Test:

- Dataset Version Immutability.
- Evaluation Reproducibility Metadata.
- Metric Calculation.
- Pairwise Comparison.
- Regression Gate.
- Judge Model Version Tracking.
- Human Review Workflow.

---

# 28. Acceptance Criteria

After the implementation of RFC-0019 is complete, at least the following must be satisfied:

1. Provide a unified Workbench Session.
2. Provide Workspace and Project management.
3. Provide a unified REPL Command Registry.
4. Provide a CLI interface.
5. Be able to inspect the Lisp Image and Runtime.
6. Be able to inspect Agent Definitions and Agent Runs.
7. Be able to view Context Snapshots.
8. Be able to view Definition Versions.
9. Be able to correlate Agent Runs with Traces.
10. Be able to view Model Request and Response References.
11. Be able to view Tool Invocations and Execution Sessions.
12. Be able to inspect the Memory Retrieval process.
13. Support real-time Run state updates.
14. Support Development Debug Sessions.
15. Support Breakpoints.
16. Support Step Into, Step Over, and Step Out (at execution points supported by the Adapter).
17. Support Condition and Restart Inspection.
18. Support controlled Variable Inspection.
19. Support editing Definition Source.
20. Support Macro Expansion.
21. Support Definition Validation and Version Diff.
22. Support Model Playground.
23. Support Tool Explorer.
24. Support Memory Explorer.
25. Support Recorded-response Replay.
26. Replay produces no external side effects by default.
27. Support Evaluation Datasets and Evaluation Runs.
28. Support Definition/Model Pairwise Comparison.
29. Support Evaluation Regression Reports.
30. Support Plugin Extensions.
31. Production is read-only by default.
32. All administrative operations pass through RFC-0023 authorization and RFC-0024 governance.
33. All important administrative operations generate Audit Records.
34. The Workbench does not directly modify the authoritative state of other subsystems.
35. The Workbench can be used through the REPL and CLI without starting the Web UI.

---

# 29. Integration with Previous RFCs

| RFC | Integration |
|---|---|
| RFC-0001 | Core Architecture overview; Event System is RFC-0004 |
| RFC-0006 | Message IR, Model Gateway, Stream Event |
| RFC-0009 | Agent Runtime, Agent Definition/Registry, Context Snapshot, Handoff |
| RFC-0008 | Plugin Packaging/Plugin Manager and Workbench Extensions; lifecycle semantics RFC-0003 |
| RFC-0011 | Multi-Agent Inspection, Task Coordination |
| RFC-0012 | Execution Profile and execution isolation |
| RFC-0023 | Security Manager, auth-capability, Identity, Authorization, Trust |
| RFC-0013 | Memory Explorer, Retrieval Debugging |
| RFC-0014 | Definition Studio, DSL, Macro Expansion |
| RFC-0015 | Event Explorer, Persistence substrate, Replay storage; RFC-0028 owns recovery semantics |
| RFC-0016 | REPL, Development Environment, Development Sessions, Debugger |
| RFC-0025 | Image Lifecycle, Live Programming, Runtime Introspection |
| RFC-0017 | Trace Explorer, Evaluation, Metrics |
| RFC-0018 | Runtime Console, Worker Console, Deployment, Operations |

RFC-0019 is the unified developer-facing entry point for these capabilities.

---

# 30. Final Architectural Decisions

This RFC finalizes the following architectural decisions:

1. **REPL First**: The Common Lisp REPL is the core development interface; the Web UI and CLI are supplementary.
2. **Unified Workbench Service**: All development interfaces use the unified Service API.
3. **Agent Inspector**: Provides structured inspection of Agent Runtime objects and state.
4. **Trace Explorer**: Displays the complete execution chain based on the Trace/Span model of RFC-0017.
5. **Interactive Debugger**: Implements controlled debugging through Debug Adapters and Runtime Debug Hooks.
6. **Replay Separation**: Historical inspection, simulated replay, and true re-execution must be strictly distinguished.
7. **Definition Studio**: Fully follows the Definition Model, DSL, and Lifecycle of RFC-0014.
8. **Model Playground**: Fully follows the Message IR and Stream Event Protocol of RFC-0006.
9. **Tool Explorer**: All real Tool Invocations must still go through the guarded Tool Executor/Effect pipeline and RFC-0023 authorization (execution isolation RFC-0012).
10. **Memory Explorer**: Fully follows the Memory Model and Access Control of RFC-0013.
11. **Evaluation Workbench**: Fully follows the Evaluation Model of RFC-0017.
12. **Runtime Console**: Fully follows the Image/Live Programming contracts of RFC-0025, development workflow contracts of RFC-0016, and Runtime/Worker/Deployment Lifecycle of RFC-0018.
13. **Data Ownership**: The Workbench does not own the authoritative business state of other subsystems.
14. **Security by Default**: Production is read-only by default, and all administrative operations must be authorized and audited.
15. **Lisp-Native Extensibility**: Extend through the kernel plugin lifecycle, service contracts/scoped contributions, and CLOS/Generic Function/Macro/Condition/Restart protocols; ASDF loads code only.
16. **UI Independence**: The core Workbench does not depend on a Web UI.
17. **All-Plugin Integration**: Workbench services are provided by a built-in core plugin and resolve capabilities through kernel service contracts and bootstrap-host diagnostics; UI modes are host-launched and extensions use the standard plugin lifecycle.

---

# 31. Conclusion

RFC-0019 elevates AILisp Harness from a set of Agent Runtime, Model Gateway, Tool, Memory, and Execution Backend components into a complete Lisp-native Agent Development Environment.

Its core is not adding a Web Dashboard, but combining Common Lisp's interactive programming capabilities with modern Agent engineering systems.

Ultimately, developers can complete the following in a unified environment:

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

**Final Principles:**

- The REPL is the development entry point.
- Definition is the declarative source of system behavior.
- CLOS is the runtime object model.
- Trace is the chain of evidence for understanding Agent behavior.
- The Debugger is a controlled real-time intervention tool.
- Replay is an analysis tool with explicit determinism boundaries.
- Evaluation is the basis for quality regression.
- The Workbench is the unified interaction layer.
- The Security Manager is the authorization boundary for all sensitive operations.

AILisp Harness should preserve Lisp Machine-style interactivity while possessing the version management, testing, debugging, observability, security control, and production operations capabilities required by modern software engineering.
