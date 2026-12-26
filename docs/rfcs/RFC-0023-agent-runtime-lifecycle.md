# RFC-0023: Agent Execution Runtime and Run Lifecycle

| Field | Value |
|---|---|
| RFC | 0023 |
| Title | Agent Execution Runtime and Run Lifecycle |
| Status | Proposed |
| Category | Agent Runtime |
| Version | 1.0 |

## 1. Abstract

This RFC defines the Agent Execution Runtime and Run Lifecycle of AILisp Harness.

The Agent Runtime provides the execution environment for running Agents, coordinating model interactions, invoking tools, processing results, and managing execution state.

A Run represents one bounded execution instance of an Agent. It has an explicit lifecycle, execution Context, resource Scope, and observable outcome.

This RFC establishes a model-independent and plugin-driven execution architecture without coupling the Kernel to a specific LLM provider, Agent Loop, or orchestration strategy.

## 2. Design Principles

The implementation MUST follow these principles:

1. **Runtime Independence:** Agent execution MUST remain independent of the Kernel implementation.
2. **Explicit Execution:** Every Agent execution MUST be represented by a Run.
3. **Replaceable Agent Loop:** Agent Loop implementations MUST be replaceable through runtime interfaces.
4. **Controlled Tool Execution:** Tool invocations MUST pass through the Effect and governance mechanisms.
5. **Bounded Execution:** Every Run MUST have defined execution limits and termination conditions.
6. **Observable Execution:** Execution state, events, errors, and outcomes MUST be traceable.
7. **Structured Cancellation:** Cancellation MUST propagate through managed execution components.
8. **Failure Isolation:** Individual Run failures MUST NOT silently terminate unrelated Runs.

## 3. Agent Execution Architecture

The Agent Execution Runtime is responsible for coordinating Agent execution using Kernel and plugin capabilities.

```text
+-----------------------------------------------+
|              Agent Definition                 |
+-----------------------------------------------+
|             Agent Execution Runtime           |
|                                               |
| Run Manager | Agent Loop | Execution Control  |
+-----------------------------------------------+
|             Execution Components              |
|                                               |
| Model Adapter | Tool Executor | Memory Access  |
| Policy Engine | Event Integration             |
+-----------------------------------------------+
|               Kernel Runtime                  |
|                                               |
| Context | Scope | Fibers | Effects | Services |
+-----------------------------------------------+
```

The Agent Execution Runtime MUST be implemented as a plugin or plugin composition.

It MUST NOT introduce mandatory Agent-specific dependencies into the Kernel.

## 4. Core Execution Concepts

The runtime MUST distinguish the following concepts:

| Concept | Responsibility |
|---|---|
| Agent | Defines an executable autonomous or semi-autonomous entity |
| Run | Represents one bounded Agent execution |
| Execution Step | Represents one logical step within a Run |
| Model Invocation | Represents one interaction with a model provider |
| Tool Invocation | Represents one requested tool operation |
| Execution Context | Carries execution metadata and runtime references |
| Execution Result | Represents the final outcome of a Run |

These concepts MUST have independent identities and lifecycle semantics.

A Run MAY contain multiple execution steps, model invocations, and tool invocations.

## 5. Run Lifecycle

### 5.1 Lifecycle States

Every Run MUST follow a defined lifecycle:

```text
Created
   |
Queued
   |
Starting
   |
Running
   |
+-------------------------------+
|                               |
Waiting                     Finalizing
|                               |
Running                         |
                                |
+-------------------------------+
|       |       |       |       |
Completed Failed Cancelled TimedOut
```

A Run MAY enter `Failed`, `Cancelled`, or `TimedOut` from any applicable active state.

### 5.2 Lifecycle Operations

| Operation | Responsibility |
|---|---|
| Create | Allocate Run identity and initial metadata |
| Queue | Schedule execution |
| Start | Initialize execution resources |
| Execute | Run the selected Agent Loop |
| Suspend | Temporarily stop execution when supported |
| Resume | Continue a suspended Run |
| Cancel | Request controlled termination |
| Finalize | Release resources and persist final state |

Every lifecycle transition MUST be validated and observable.

### 5.3 Terminal States

The following states are terminal:

- `Completed`: Execution finished successfully.
- `Failed`: Execution terminated due to an unrecoverable error.
- `Cancelled`: Execution was explicitly cancelled.
- `TimedOut`: Execution exceeded an applicable deadline.

Terminal Runs MUST NOT transition back to active states.

A new execution MUST create a new Run.

## 6. Run Manager

The Run Manager controls Run creation, scheduling, lifecycle transitions, and termination.

It MUST provide:

- Unique Run identifiers.
- Run creation and lookup.
- Execution scheduling.
- Lifecycle state management.
- Cancellation and timeout handling.
- Active Run tracking.
- Execution result reporting.
- Run-level resource cleanup.

The Run Manager MUST prevent invalid lifecycle transitions and duplicate finalization.

Run persistence MAY be delegated to a storage plugin.

## 7. Agent Loop

### 7.1 Execution Contract

The Agent Loop defines the logic that drives an Agent's execution.

It MAY implement:

- Model interaction.
- Context construction.
- Reasoning and response generation.
- Tool selection.
- Tool invocation.
- Result processing.
- Continuation or termination decisions.

The Agent Loop MUST be replaceable without modifying the Run Manager or Kernel.

### 7.2 Execution Interface

The runtime SHOULD define a stable Agent Loop contract supporting:

- Execution initialization.
- Step execution.
- Execution continuation.
- Cancellation handling.
- Result production.
- Error reporting.

Different Agent Loop implementations MAY support different execution strategies, including:

- ReAct-style execution.
- Tool-calling execution.
- Workflow-driven execution.
- Multi-Agent delegation.
- Custom Lisp-native execution.

The Kernel MUST NOT prescribe a specific reasoning algorithm.

## 8. Execution Pipeline

A Run SHOULD follow a consistent execution pipeline:

```text
Run Creation
     |
Context and Scope Initialization
     |
Agent Loop Initialization
     |
Execution Step
     |
Model Invocation
     |
Action Evaluation
     |
Tool / Effect Execution
     |
Result Processing
     |
Continue or Finalize
     |
Run Finalization
```

Not every Run requires model or tool invocation.

Every external operation MUST pass through the applicable Effect Handler and governance controls.

## 9. Execution Context and Scope

Every Run MUST have:

- A unique execution identifier.
- An associated Agent identity.
- An execution Context.
- A dedicated Run Scope.
- A cancellation signal.
- Execution metadata.
- Applicable resource and execution limits.

Child operations MUST inherit the appropriate execution Context.

All Run-owned resources MUST be registered with the Run Scope.

Run finalization MUST close its Scope and release owned resources.

## 10. Execution Control

The runtime MUST support the following controls:

| Control | Requirement |
|---|---|
| Timeout | Enforce Run-level deadlines |
| Cancellation | Support explicit termination requests |
| Step Limit | Restrict excessive execution steps |
| Invocation Limit | Restrict model and tool invocation counts |
| Resource Limit | Support execution resource constraints |
| Concurrency Limit | Control simultaneous Runs |
| Policy Check | Enforce applicable execution policies |

Limits MAY be configured at Agent, Profile, or Run level.

More restrictive governance policies MUST take precedence over runtime configuration.

## 11. Tool and Model Integration

### 11.1 Model Integration

Model providers MUST be accessed through replaceable Model Adapter interfaces.

The Agent Runtime MUST NOT depend directly on a specific model vendor or API implementation.

Model invocation metadata SHOULD include:

- Provider and model identifiers.
- Request and response metadata.
- Token usage, when available.
- Latency.
- Errors and retry information.

### 11.2 Tool Integration

Tool execution MUST follow the Tool and Effect contracts.

The Agent Runtime MUST NOT execute arbitrary tool implementations by bypassing authorization, policy checks, or execution tracking.

Tool invocations MUST be independently identifiable and traceable to their parent Run.

## 12. Events and Observability

The Agent Runtime MUST integrate with the Event System defined in RFC-0021.

It SHOULD publish lifecycle events including:

- `run.created`
- `run.queued`
- `run.started`
- `run.step.started`
- `run.step.completed`
- `run.waiting`
- `run.resumed`
- `run.cancelled`
- `run.completed`
- `run.failed`
- `run.timed_out`

Events MUST include Run identity and relevant correlation metadata.

The runtime SHOULD expose execution traces, metrics, and structured logs.

Sensitive prompts, credentials, and tool results MUST follow applicable data protection policies.

## 13. Failure Handling

The runtime MUST distinguish:

- Model invocation failures.
- Tool execution failures.
- Policy violations.
- Agent Loop failures.
- Resource exhaustion.
- Cancellation.
- Execution timeout.

Recoverable failures MAY trigger retry or continuation policies.

Retries MUST be bounded and MUST NOT automatically repeat non-idempotent external operations.

An unrecoverable failure MUST transition the Run to `Failed` and trigger resource cleanup.

## 14. Common Lisp API Requirements

The implementation SHOULD expose stable interfaces with the following conceptual APIs:

```lisp
(define-agent ...)
(define-agent-loop ...)

(create-run ...)
(start-run ...)
(cancel-run ...)
(resume-run ...)

(get-run ...)
(run-status ...)
(run-result ...)

(execute-agent ...)
```

These names define conceptual interfaces, not mandatory function signatures.

The implementation SHOULD support declarative Agent and Agent Loop definitions through the Lisp-native DSL defined in RFC-0008.

Agent execution MUST remain separate from Agent definition and registration.

## 15. Acceptance Criteria

The implementation is compliant when:

1. Agents can execute through the Agent Runtime without Kernel modification.
2. Every execution has a unique Run identity.
3. Run lifecycle transitions are explicitly managed.
4. Agent Loop implementations are replaceable.
5. Every Run has an associated Context and Scope.
6. Cancellation and timeout are supported.
7. Model and tool invocations are independently traceable.
8. Tool execution respects Effect and governance contracts.
9. Run failures trigger appropriate cleanup.
10. Run outcomes and lifecycle events are observable.

## 16. Relationship to Other RFCs

| RFC | Relationship |
|---|---|
| RFC-0008 | Defines Agent and execution-related Lisp DSL |
| RFC-0016 | Defines Skills, Tools, and Capability Discovery |
| RFC-0017 | Defines Agent Identity and Authorization |
| RFC-0018 | Defines Governance and Human Oversight |
| RFC-0019 | Defines the Minimal Kernel and Runtime Architecture |
| RFC-0020 | Defines Plugin Lifecycle, Context, Scope, and Effects |
| RFC-0021 | Defines Service Registry and Event System |
| RFC-0022 | Defines Plugin Composition, Profiles, and Bundles |

This RFC defines Agent execution and Run lifecycle contracts. Session management, workspace management, task coordination, and artifact management SHOULD be specified separately.

## 17. Final Principles

AILisp Harness MUST preserve the following execution guarantees:

- Agents define behavior; Runs execute behavior.
- Every Run has an explicit lifecycle and bounded execution context.
- Agent Loops remain replaceable.
- Model and tool integrations remain provider-independent.
- All external operations pass through controlled execution paths.
- Execution failures and outcomes remain observable.
- Run finalization reliably releases owned resources.

**An Agent defines what can execute. A Run defines one execution. The Agent Runtime controls how that execution progresses, terminates, and produces an outcome.**

