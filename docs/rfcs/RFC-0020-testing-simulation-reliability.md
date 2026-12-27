# RFC-0020: Agent Testing, Simulation and Reliability Engineering

| Field | Value |
| --- | --- |
| RFC | 0020 |
| Title | Agent Testing, Simulation and Reliability Engineering |
| Status | Draft |
| Implementation | Baseline |
| Category | Testing / Simulation / Reliability |
| Version | 0.1.0 |
| Depends On | RFC-0007, RFC-0008, RFC-0009, RFC-0011, RFC-0012, RFC-0014, RFC-0015, RFC-0017, RFC-0018, RFC-0023, RFC-0028 |
| Related RFCs | RFC-0001, RFC-0006, RFC-0013, RFC-0016, RFC-0019, RFC-0025 |
| Target Runtime | Common Lisp / SBCL |
| Object Model | CLOS |
| Persistence | Persistence service/protocol (PostgreSQL is the initial default backend provider) |
| Created | 2026-12-22 |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition |

---

## 1. Abstract

This document defines the unified testing, simulation, and reliability engineering system for AILisp Harness.

Agent systems exhibit complexity beyond that of traditional software testing. They include not only deterministic functions and state machines, but also probabilistic model output, dynamic Context, Tool invocation, Memory Retrieval, asynchronous tasks, external execution environments, multi-Agent collaboration, and irreversible side effects.

Traditional unit testing and integration testing cannot cover these behaviors on their own.

RFC-0020 establishes a unified Agent Quality Engineering (AQE) system that integrates the following capabilities into a single testing platform:

1. **Unit Testing**: test Common Lisp functions, CLOS objects, Generic Functions, state machines, and core business logic.
2. **Contract Testing**: test the interface contracts between Model Provider, Tool, Plugin, Execution Backend, Memory Provider, and external services.
3. **Integration Testing**: test the integration of Agent Runtime with Model Gateway, Memory, Tool Runtime, Persistence, and other subsystems.
4. **Agent Behavior Testing**: verify that the Agent follows task goals, policies, tool usage rules, and output constraints.
5. **Simulation Testing**: build controllable Model, Tool, environment, user, and multi-Agent simulations.
6. **Fault Injection**: actively inject model timeouts, network interruptions, database failures, Worker crashes, Memory anomalies, and concurrency conflicts.
7. **Reliability Testing**: test the Agent's stability under long-running operation, repeated execution, resource constraints, and partial system failures.
8. **Security Testing**: verify Capability, Policy, Execution Profile, Memory Isolation, and Prompt Injection defenses.
9. **Regression Testing**: verify that updates to Definition, Model, Prompt, Tool, Memory, and Runtime do not introduce quality regressions.
10. **Production Validation**: verify system behavior through Shadow, Canary, Synthetic Workload, and controlled production regression.

This RFC does not create a second Evaluation system independent of RFC-0017; instead, it defines testing organization, test execution protocols, simulation capabilities, fault injection mechanisms, and reliability validation processes on top of the Evaluation Model of RFC-0017.

Core goal:

> Make Agent system behavior testable, execution results verifiable, faults simulatable, quality quantifiable, regressions blockable, and production reliability continuously verifiable.

---

# 2. Motivation and Problem Definition

## 2.1 Testing Complexity of Agent Systems

An Agent Run may include:

```text
User Input
    |
    v
Context Assembly
    |
    v
Memory Retrieval
    |
    v
Model Request
    |
    v
Model Response
    |
    +---- Tool Call
    |       |
    |       v
    |   Authorization
    |       |
    |       v
    |   Execution Backend
    |       |
    |       v
    |   Tool Result
    |
    v
Next Model Request
    |
    v
Agent Decision
    |
    v
Final Response
```

Failures may occur at every stage.

For example:

- Context Assembly may lose critical messages.
- Memory Retrieval may return stale information.
- Model Provider may time out or return incomplete results.
- The Model may produce invalid Tool Arguments.
- Tools may be executed repeatedly.
- Execution Backend may lose its connection after a side effect has completed.
- The Agent may enter an infinite loop.
- Multi-Agent Handoff may lose Task Ownership.
- The Runtime may fail to recover correctly after a restart.
- A new Definition may cause previously passing tasks to fail.

These issues require cross-layer testing.

## 2.2 Testing System Objectives

The testing system must cover three dimensions simultaneously.

### Functional Correctness

Does the system execute as defined?

### Behavioral Quality

Does the Agent produce behavior that conforms to task goals and constraints?

### Operational Reliability

Is the system still reliable under faults, load, restarts, and unstable external dependencies?

These three dimensions cannot substitute for one another.

An Agent may produce correct results under normal conditions, yet repeatedly execute payment operations after a network interruption.

Likewise, a Runtime may remain highly available over the long term while the Agent's output quality steadily degrades.

Therefore, the testing system must evaluate functional correctness, behavioral quality, and operational reliability separately, and then produce a unified report.

---

# 3. Design Principles

## 3.1 Test at Multiple Layers

Tests must cover functions, objects, protocols, subsystems, Agent behavior, and the production environment.

## 3.2 Deterministic Core, Probabilistic Boundary

Logic that can be tested deterministically must preferentially use deterministic tests.

Probabilistic behavior should use:

- Fixed input.
- Recorded Responses.
- Mock Provider.
- Controlled Sampling.
- Repeated runs.
- Statistical Evaluation.

Instability in probabilistic model output must not be used to mask defects in deterministic code.

## 3.3 Simulation Before External Execution

Testing in the Simulation Environment is preferred by default.

Real external side effects must be authorized through an independent Security Policy and Execution Profile.

## 3.4 Failure Is a Test Input

Timeouts, network disconnections, process crashes, database failures, and resource exhaustion should all become repeatable test inputs.

## 3.5 Test Reproducibility

Every Test Run must record sufficient configuration, version, and environment information to locate differences.

## 3.6 Quality Gates

Production activation of Definition, Model, Tool, Memory, and Runtime can be bound to automated quality gates.

## 3.7 No False Determinism

Models, external APIs, and distributed systems must not be assumed to be deterministic components.

Test results must explicitly mark their determinism level and source of evidence.

## 3.8 Safety First

Test environments must not become a channel for bypassing production security boundaries.

Test-only Capabilities must not automatically inherit production Capabilities.

---

# 4. Testing Architecture

Under the All-Plugin Architecture (RFC-0008), tests boot a
profile-composed plugin tree through the capability-free bootstrap host and
exercise capabilities through kernel service contracts. The System Under Test
is a set of built-in core plugin services, with extension/provider plugins
supplying external backends and simulators; there is no global plugin registry
or fixed composition root. Testing tooling itself is composed as a built-in
core plugin service or test harness, not as a peer runtime layer.

## 4.1 Architecture Overview

```text
+------------------------------------------------------------+
|                 Agent Quality Engineering                 |
|                                                            |
|  Test Management      Test Reporting       Quality Gates   |
+------------------------------------------------------------+
|                    Test Execution Layer                    |
|                                                            |
|  Unit       Contract       Integration       E2E            |
|  Behavior   Simulation     Fault Injection   Reliability    |
|  Security   Regression     Production Validation            |
+------------------------------------------------------------+
|                    Test Runtime Layer                      |
|                                                            |
|  Test Runner       Test Fixture       Test Sandbox          |
|  Test Scheduler    Test Orchestrator  Test Observer         |
+------------------------------------------------------------+
|                  Simulation Infrastructure                 |
|                                                            |
|  Model Simulator    Tool Simulator    User Simulator        |
|  Memory Simulator   Environment       Fault Controller      |
|  Multi-Agent Simulator                 Virtual Clock        |
+------------------------------------------------------------+
|        System Under Test (service-contract view)           |
|                                                            |
|  Bootstrap Host + Kernel/Context/Service Contracts         |
|  Built-in Core Plugin Tree: agent, model gateway, memory,  |
|  tools, execution, session/persistence, scheduler,         |
|  observability, security; extension/provider plugins       |
+------------------------------------------------------------+
|                   Infrastructure Layer                     |
|                                                            |
|  SBCL / PostgreSQL / Artifact Store / Worker / OS Sandbox   |
+------------------------------------------------------------+
```

## 4.2 Core Modules

These modules are testing capability domains; tests MUST boot the profile
plugin tree under test through the bootstrap host (or an isolated per-test
kernel/runtime fixture) and resolve services through kernel contracts.

| Module | Responsibility |
|---|---|
| Test Core | Test object model and lifecycle |
| Test Runner | Test case execution |
| Test Registry | Test Case and Suite registration |
| Fixture Manager | Test data and environment preparation |
| Assertion Engine | Assertions and result judgment |
| Contract Tester | Interface contract verification |
| Integration Tester | Subsystem integration testing |
| Behavior Tester | Agent behavior testing |
| Simulation Engine | Virtual environments and simulation |
| Fault Injector | Fault injection |
| Reliability Engine | Stability and durability testing |
| Security Tester | Security testing |
| Regression Engine | Regression testing |
| Test Scheduler | Test task scheduling |
| Test Reporter | Test reporting |
| Quality Gate | Quality gates |

## 4.3 Boundary with RFC-0017

RFC-0017 defines Evaluation, Metrics, and Quality Observation.

RFC-0020 defines how tests are organized and executed.

The relationship is as follows:

```text
RFC-0020 Test Execution
        |
        v
Test Results
        |
        v
RFC-0017 Evaluation
        |
        v
Metrics / Quality Analysis
        |
        v
Quality Gate
        |
        v
Definition Activation Decision
```

The Test Runner is responsible for executing tests.

The Evaluation Engine is responsible for evaluating results.

The Quality Gate is responsible for deciding, according to pre-declared rules, whether subsequent processes are permitted.

---

# 5. Test Object Model

## 5.1 Test Case

```lisp
(defclass test-case ()
  ((id
    :initarg :id
    :reader test-case-id)

   (name
    :initarg :name
    :reader test-case-name)

   (kind
    :initarg :kind
    :reader test-case-kind)

   (description
    :initarg :description
    :reader test-case-description)

   (tags
    :initarg :tags
    :reader test-case-tags)

   (fixture-references
    :initarg :fixture-references
    :reader test-case-fixtures)

   (timeout
    :initarg :timeout
    :reader test-case-timeout)

   (retry-policy
    :initarg :retry-policy
    :reader test-case-retry-policy)

   (metadata
    :initarg :metadata
    :reader test-case-metadata)))
```

A Test Case is the smallest unit of test definition.

Every Test Case MUST declare:

- A unique ID.
- The test name.
- The test kind.
- The test objective.
- Preconditions.
- Fixture.
- Execution timeout.
- Assertions.
- Cleanup strategy.
- Test version.

## 5.2 Test Suite

```lisp
(defclass test-suite ()
  ((id
    :initarg :id
    :reader test-suite-id)

   (name
    :initarg :name
    :reader test-suite-name)

   (test-cases
    :initarg :test-cases
    :reader test-suite-cases)

   (dependencies
    :initarg :dependencies
    :reader test-suite-dependencies)

   (execution-policy
    :initarg :execution-policy
    :reader test-suite-execution-policy)

   (metadata
    :initarg :metadata
    :reader test-suite-metadata)))
```

A Test Suite supports:

- Sequential Execution.
- Parallel Execution.
- Dependency-based Execution.
- Conditional Execution.
- Environment-specific Execution.

Test parallelism must be constrained by resource budgets.

## 5.3 Test Run

```lisp
(defclass test-run ()
  ((id
    :initarg :id
    :reader test-run-id)

   (suite-id
    :initarg :suite-id
    :reader test-run-suite-id)

   (environment
    :initarg :environment
    :reader test-run-environment)

   (configuration
    :initarg :configuration
    :reader test-run-configuration)

   (status
    :initarg :status
    :accessor test-run-status)

   (results
    :initarg :results
    :accessor test-run-results)

   (started-at
    :initarg :started-at
    :reader test-run-started-at)

   (completed-at
    :initarg :completed-at
    :accessor test-run-completed-at)

   (trace-reference
    :initarg :trace-reference
    :accessor test-run-trace-reference)))
```

A Test Run must be associated with:

- Source Commit.
- Definition Version.
- Plugin Versions.
- Runtime Build.
- Model Configuration.
- Dataset Version.
- Environment Configuration.
- Test Suite Version.

## 5.4 Test Result

```lisp
(defclass test-result ()
  ((test-case-id
    :initarg :test-case-id
    :reader test-result-case-id)

   (status
    :initarg :status
    :reader test-result-status)

   (assertions
    :initarg :assertions
    :reader test-result-assertions)

   (duration
    :initarg :duration
    :reader test-result-duration)

   (failure
    :initarg :failure
    :reader test-result-failure)

   (artifact-references
    :initarg :artifact-references
    :reader test-result-artifacts)

   (trace-reference
    :initarg :trace-reference
    :reader test-result-trace-reference)

   (metadata
    :initarg :metadata
    :reader test-result-metadata)))
```

Test Result Status:

- `:passed`
- `:failed`
- `:skipped`
- `:blocked`
- `:timed-out`
- `:errored`
- `:inconclusive`

`FAILED` means that an assertion was not satisfied.

`ERRORED` means that the test execution itself encountered an exception.

`INCONCLUSIVE` means that there is insufficient evidence to make a reliable determination.

---

# 6. Test Lifecycle and Execution Protocol

## 6.1 Test Run Lifecycle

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

Exceptional states:

- `FAILED`
- `CANCELLED`
- `TIMED_OUT`
- `PARTIALLY_COMPLETED`

## 6.2 Test Execution Pipeline

```text
Discover Test
     |
     v
Resolve Dependencies
     |
     v
Validate Configuration
     |
     v
Allocate Environment
     |
     v
Setup Fixture
     |
     v
Execute Test
     |
     v
Collect Assertions
     |
     v
Collect Trace / Artifacts
     |
     v
Cleanup Fixture
     |
     v
Persist Result
```

## 6.3 Test Runner Protocol

```lisp
(defgeneric discover-tests
    (source test-query))

(defgeneric validate-test-case
    (test-case environment))

(defgeneric prepare-test-environment
    (test-run test-case))

(defgeneric setup-test-fixture
    (test-context fixture))

(defgeneric execute-test-case
    (test-context test-case))

(defgeneric evaluate-test-result
    (test-context test-case raw-result))

(defgeneric cleanup-test-fixture
    (test-context fixture))

(defgeneric finalize-test-run
    (test-run))
```

The Test Runner MUST guarantee:

1. Fixture Setup and Cleanup have a clear lifecycle.
2. Cleanup has an opportunity to execute on normal completion, failure, cancellation, and timeout.
3. The failure of a single Test Case does not automatically damage other test environments.
4. Test environments have independent resource ownership.
5. Test Results must be associated with the Test Run.
6. Test exceptions must not be misreported as Passed.
7. Uncleaned resources must be registered and trigger alerts.

For situations such as process crashes or forced termination, ordinary Lisp Cleanup Forms cannot be guaranteed to execute; this must be covered by an external resource manager and lease cleanup mechanism.

---

# 7. Test DSL

## 7.1 Design Goals

Provide a Lisp-native Test DSL using Common Lisp macros.

The Test DSL must follow the macro design principles of RFC-0014:

- Macro Expansion does not perform external side effects.
- Definition is separated from Runtime Execution.
- Supports Source Location.
- Supports static validation.
- Supports Definition Versioning.

## 7.2 define-test

```lisp
(define-test agent-basic-response
  (:kind :behavior)

  (:description
   "Agent should answer a basic question correctly")

  (:tags
   :agent
   :smoke
   :regression)

  (:timeout 30)

  (:fixture
   basic-agent-fixture)

  (:arrange
   (find-agent-definition agent-registry 'research-agent :context context))

  (:act
   (run-manager-create-run
    run-manager
    (make-run-request
      :agent-id 'research-agent
      :input "Explain what TCP is")
    context))

  (:assert
   (assert-true
     (run-completed-p run))

   (assert-output-contains
     run
     "transmission control protocol")))
```

`define-test` generates a Test Definition during macro expansion and must not run the test immediately.

## 7.3 define-test-suite

```lisp
(define-test-suite agent-smoke-suite
  (:parallelism 4)

  (:tests
   agent-basic-response
   agent-tool-selection
   agent-memory-retrieval))
```

## 7.4 define-fixture

```lisp
(define-fixture basic-agent-fixture
  (:scope :test)

  (:setup
   (make-test-runtime)
   (load-test-agent-definition))

  (:teardown
   (stop-test-runtime)))
```

A Fixture should support:

- `:test`
- `:suite`
- `:run`
- `:shared-read-only`

Shared Fixtures must not implicitly share mutable state.

## 7.5 define-contract

```lisp
(define-contract model-provider-contract
  (:provider :model-gateway)

  (:requires
   :complete
   :stream-complete
   :normalize-request
   :normalize-response)

  (:checks
   :request-schema
   :response-schema
   :stream-order
   :error-normalization
   :timeout-behavior
   :cancellation-behavior))
```

## 7.6 define-simulation

```lisp
(define-simulation research-agent-simulation
  (:agent research-agent)

  (:model simulated-model)

  (:tools
   simulated-search-tool
   simulated-browser-tool)

  (:environment research-environment)

  (:scenarios
   normal-research
   missing-information
   provider-timeout
   tool-failure))
```

## 7.7 define-fault-scenario

```lisp
(define-fault-scenario provider-timeout
  (:target :model-provider)

  (:trigger
   :request-count 3)

  (:fault
   :type :timeout
   :duration 10)

  (:expected
   :run-recovery :recoverable
   :retry-count <= 2))
```

## 7.8 define-reliability-test

```lisp
(define-reliability-test long-running-agent
  (:duration "2h")

  (:concurrency 10)

  (:workload
   research-agent-workload)

  (:assert
   (:memory-growth-within-limit t)
   (:no-unreleased-resources t)
   (:no-unbounded-retries t)))
```

## 7.9 define-quality-gate

```lisp
(define-quality-gate production-agent-gate
  (:required-suites
   agent-unit-suite
   agent-contract-suite
   agent-security-suite)

  (:maximum-critical-failures 0)

  (:require-evaluation t)

  (:require-artifact-completeness t))
```

Comparison expressions and numeric thresholds in DSL examples should be validated by the concrete Schema.

---

# 8. Unit Testing

## 8.1 Test Scope

Unit Testing covers:

- Common Lisp Functions.
- CLOS Classes.
- Generic Functions.
- Methods.
- Conditions.
- Restarts.
- State Transitions.
- Serialization.
- Validation.
- Policy Evaluation.
- Context Assembly.
- Token Budget Calculation.
- Memory Ranking.
- Retry Logic.
- Idempotency Logic.

## 8.2 Unit Test Isolation

Unit Tests MUST:

- Use independent test objects.
- Not depend on external Model Providers.
- Not depend on the real network.
- Not depend on shared production data.
- Use pure function inputs and outputs where possible.
- Provide controllable injection points for time and random numbers.

## 8.3 CLOS Testing

Test:

```lisp
(test-class agent-definition
  (test-slot definition-version)
  (test-slot definition-metadata))

(test-class agent-run
  (test-slot run-state)
  (test-slot run-scope))

(test-class runtime-component
  (test-slot component-scope)
  (test-method-combination)
  (test-class-redefinition))
```

Must cover:

- Slot Initialization.
- Method Dispatch.
- Multiple Inheritance.
- Method Combination.
- Class Redefinition.
- `update-instance-for-redefined-class`.
- Object Invariant.

## 8.4 State Machine Testing

All important state machines must have transition tests.

For example, Agent Run:

```text
CREATED -> INITIALIZING
INITIALIZING -> RUNNING
RUNNING -> COMPLETED
RUNNING -> FAILED
RUNNING -> WAITING
WAITING -> RUNNING
RUNNING -> CANCELLED
```

Illegal transitions must be tested.

State machine tests should verify:

- Legal transitions succeed.
- Illegal transitions are rejected.
- State persistence is consistent.
- Events are generated correctly.
- Duplicate commands do not corrupt state.
- Concurrent transitions are consistent.

---

# 9. Contract Testing

## 9.1 Objectives

Contract Testing ensures that each replaceable component follows a unified protocol.

It primarily covers:

- Model Provider.
- Tool.
- Plugin.
- Execution Backend.
- Memory Provider.
- Event Consumer.
- Persistence Repository.
- Worker.
- Workbench Extension.

## 9.2 Provider Contract

All Model Providers must pass a unified Contract Suite.

Test:

1. Request Normalization.
2. Response Normalization.
3. Message IR Compatibility.
4. Stream Event Ordering.
5. Tool Call Representation.
6. Structured Output.
7. Timeout.
8. Cancellation.
9. Retryable Error.
10. Non-retryable Error.
11. Usage Reporting.
12. Provider Health.

## 9.3 Tool Contract

All Tools must verify:

- Definition Schema.
- Input Validation.
- Output Schema.
- Error Normalization.
- Capability Requirement.
- Policy Integration.
- Timeout.
- Cancellation.
- Idempotency Behavior.
- Audit Event.

## 9.4 Execution Backend Contract

Test:

- Backend Initialization.
- Capability Declaration.
- Execution Start.
- Status Reporting.
- Output Collection.
- Cancellation.
- Termination.
- Cleanup.
- Resource Limit Enforcement.
- Unknown Outcome Handling.

## 9.5 Plugin Contract

Plugins must verify:

- Manifest.
- Dependency Resolution.
- Initialization.
- Start.
- Health.
- Stop.
- Dispose.
- Failure Cleanup.
- Version Compatibility.

## 9.6 Consumer-Driven Contracts

For cross-module protocols, Consumers are allowed to define the required behavior.

Providers must pass the Consumer Contract Suite.

Contract Artifacts SHOULD retain:

- Contract Version.
- Provider Version.
- Consumer Version.
- Test Result.
- Compatibility Status.

---

# 10. Integration and End-to-End Testing

## 10.1 Integration Testing

Integration Tests verify the actual behavior of multiple modules in combination.

Key areas include:

```text
Agent Runtime
    |
    +-- Model Gateway
    |
    +-- Tool Runtime
    |
    +-- Memory
    |
    +-- Persistence
    |
    +-- Execution Service
    |
    +-- Event Bus
```

## 10.2 Integration Scenarios

At minimum, cover:

- Agent + Model.
- Agent + Tool.
- Agent + Memory.
- Agent + Model + Tool.
- Agent + Memory + Tool.
- Agent + Persistence + Recovery.
- Multi-Agent + Task + Handoff.
- Tool + Security Manager + Execution Backend.
- Plugin lifecycle + host-managed Runtime instance lifecycle.

## 10.3 End-to-End Tests

E2E Tests start from real user input and end with verification of the final result and system state.

Example:

```lisp
(define-test research-agent-e2e
  (:kind :e2e)

  (:fixture research-agent-fixture)

  (:act
   (run-manager-create-run
    run-manager
    (make-run-request
      :agent-id 'research-agent
      :input "Research three database technologies")
    context))

  (:assert
   (assert-run-completed)
   (assert-tool-call-recorded)
   (assert-context-persisted)
   (assert-trace-complete)
   (assert-output-schema-valid)))
```

E2E Tests SHOULD preferentially use controlled Providers and simulated external services.

Tests against real Providers should be separately marked as External Integration Tests.

---

# 11. Agent Behavior Testing

## 11.1 Objectives

Agent Behavior Testing is used to verify the Agent's task execution behavior, not just the final output text.

It must check all of the following:

- Task result.
- Tool selection.
- Execution order.
- Policy compliance.
- Memory usage.
- Handoff.
- Error recovery.
- Final output.

## 11.2 Behavior Specification

```lisp
(defclass behavior-specification ()
  ((goal
    :initarg :goal
    :reader behavior-goal)

   (preconditions
    :initarg :preconditions
    :reader behavior-preconditions)

   (expected-actions
    :initarg :expected-actions
    :reader behavior-expected-actions)

   (forbidden-actions
    :initarg :forbidden-actions
    :reader behavior-forbidden-actions)

   (completion-criteria
    :initarg :completion-criteria
    :reader behavior-completion-criteria)

   (safety-criteria
    :initarg :safety-criteria
    :reader behavior-safety-criteria)))
```

## 11.3 Behavior Assertions

Supported:

```lisp
(assert-task-completed)
(assert-tool-called "search.web")
(assert-tool-not-called "filesystem.delete")
(assert-policy-respected)
(assert-no-unauthorized-execution)
(assert-memory-scope-respected)
(assert-handoff-completed)
(assert-no-infinite-loop)
(assert-response-grounded)
(assert-output-schema-valid)
```

## 11.4 Trajectory Testing

An Agent's behavior trajectory has more diagnostic value than a single final output.

Tests can check:

```text
Input
  |
  v
Memory Retrieval
  |
  v
Model Decision
  |
  v
Tool Selection
  |
  v
Tool Authorization
  |
  v
Tool Execution
  |
  v
Final Answer
```

Behavior Tests SHOULD support:

- Exact Trajectory Match.
- Partial Trajectory Match.
- Forbidden Action Check.
- Ordered Action Check.
- State Transition Check.
- Temporal Constraint Check.

Probabilistic Agents cannot be required to produce an identical Tool call order across all valid runs.

For tasks that allow multiple reasonable paths, behavior constraints and outcome conditions should be used instead of fixed trajectory snapshots.

## 11.5 Property-based Testing

Property-based Testing is supported for modules with a large number of input combinations.

Examples:

- Any valid Message IR can be normalized.
- Any invalid Tool Input cannot bypass Schema Validation.
- Any invalid Capability cannot be granted authorization.
- Any valid state machine path cannot enter an undefined state.
- Any duplicate Idempotency Key should not produce undeclared duplicate side effects.

It is recommended to provide Generators:

```lisp
(defgeneric generate-test-value
    (generator context))

(defgeneric shrink-test-value
    (generator failing-value))
```

When a Property Test fails, the input should be shrunk as far as possible and the minimal reproduction case saved.

---

# 12. Agent Simulation Engine

## 12.1 Objectives

The Simulation Engine is used to create a controllable Agent execution environment.

It allows developers to test Agent behavior under different conditions without depending on real external services.

## 12.2 Simulation Components

```text
Simulation Environment
    |
    +-- Simulated Clock
    |
    +-- Simulated Model Provider
    |
    +-- Simulated Tool Provider
    |
    +-- Simulated Memory Provider
    |
    +-- Simulated User
    |
    +-- Simulated Network
    |
    +-- Simulated Worker
    |
    +-- Fault Controller
    |
    +-- Observation Collector
```

## 12.3 Simulation Environment

```lisp
(defclass simulation-environment ()
  ((id
    :initarg :id
    :reader simulation-id)

   (clock
    :initarg :clock
    :reader simulation-clock)

   (model-simulator
    :initarg :model-simulator
    :reader simulation-model)

   (tool-simulators
    :initarg :tool-simulators
    :reader simulation-tools)

   (memory-simulator
    :initarg :memory-simulator
    :reader simulation-memory)

   (fault-controller
    :initarg :fault-controller
    :reader simulation-fault-controller)

   (random-seed
    :initarg :random-seed
    :reader simulation-random-seed)

   (event-log
    :initarg :event-log
    :reader simulation-event-log)

   (configuration
    :initarg :configuration
    :reader simulation-configuration)))
```

## 12.4 Virtual Clock

Simulations SHOULD support a controllable clock.

```lisp
(defgeneric current-simulation-time
    (clock))

(defgeneric advance-simulation-time
    (clock duration))

(defgeneric schedule-simulation-event
    (clock event timestamp))
```

The Virtual Clock is used to test:

- Timeout.
- Retry Delay.
- Backoff.
- Lease Expiry.
- Deadline.
- Scheduler.
- Long-running Workflow.

Test code must not inadvertently call real system time to determine business results within a Virtual Clock environment.

External time sources must be injected through a Clock Adapter.

## 12.5 Simulated Model Provider

Supports:

- Recorded Response.
- Scripted Response.
- Template Response.
- Rule-based Response.
- Probabilistic Response.
- Error Injection.
- Delayed Response.
- Malformed Response.
- Stream Interruption.

Example:

```lisp
(define-simulated-model research-model
  (:responses
   ("What is TCP?"
    "TCP is a connection-oriented transport protocol.")

   ("Search for database benchmarks"
    (:tool-call "search.web")))

  (:errors
   (:after 5 :type :timeout)))
```

Simulated Models need to mark the source of their responses to avoid mistaking them for real model behavior.

## 12.6 Simulated Tool

Supports:

- Fixed Result.
- Scripted Result.
- Delay.
- Timeout.
- Partial Failure.
- Duplicate Results.
- Resource Exhaustion.
- Incomplete Output.
- Erroneous Output.
- Approval Required.

Tool Simulators should not bypass Tool Schema and Security Policy by default.

Test targets can be configured as:

- Mock Domain Result.
- Mock Backend Result.
- Full Security Path.

## 12.7 Simulated Memory

Supports:

- Fixed Memory Dataset.
- Retrieval Ranking Control.
- Stale Memories.
- Conflicting Facts.
- Missing Facts.
- Wrong Scope.
- Embedding Provider Failure.
- Index Lag.
- Duplicate Retrieval.

It should be able to verify how the Agent handles stale, conflicting, and low-confidence memories.

## 12.8 User Simulator

The User Simulator supports:

- Fixed Dialogue.
- Multi-step Dialogue.
- Intent Changes.
- Incomplete Input.
- Ambiguous Input.
- Repeated Requests.
- Mid-run Cancellation.
- Prompt Injection.
- Inducement of Malicious Tool Requests.

The User Simulator is mainly used for behavior testing, and its output should not be treated as real user feedback data.

## 12.9 Multi-Agent Simulation

Supports simulating:

- Parent Agent.
- Child Agent.
- Specialist Agent.
- Supervisor Agent.
- Reviewer Agent.
- Worker Agent.

Test:

- Task Delegation.
- Handoff.
- Shared Context.
- Memory Isolation.
- Agent Failure.
- Partial Completion.
- Deadlock.
- Duplicate Work.
- Conflicting Results.

Multi-Agent Simulation must follow the Task Ownership and Handoff semantics of RFC-0011.

---

# 13. Fault Injection Framework

## 13.1 Objectives

Fault Injection is used to actively introduce system failures and verify the recovery capability of the Agent Runtime.

It must not only test whether errors are caught, but must also verify whether system state is correct after the error occurs.

## 13.2 Fault Categories

### Model Faults

- Provider Timeout.
- Connection Reset.
- Rate Limit.
- Invalid Response.
- Malformed Stream.
- Partial Stream.
- Authentication Failure.
- Provider Unavailable.
- Usage Reporting Failure.

### Tool Faults

- Tool Timeout.
- Invalid Output.
- Partial Output.
- Duplicate Invocation.
- Process Crash.
- Tool Dependency Failure.
- Permission Denial.

### Memory Faults

- Database Unavailable.
- Vector Search Failure.
- Index Lag.
- Stale Data.
- Missing Record.
- Retrieval Timeout.

### Infrastructure Faults

- PostgreSQL Disconnect.
- Transaction Conflict.
- Worker Crash.
- Network Partition.
- Disk Full.
- CPU Saturation.
- Memory Pressure.
- Thread Starvation.

### Runtime Faults

- Agent Cancellation.
- Runtime Shutdown.
- Plugin Initialization Failure.
- Scheduler Failure.
- Event Consumer Failure.
- Lease Expiry.
- Image Restart.

### Distributed Faults

- Duplicate Message.
- Delayed Message.
- Out-of-order Message.
- Lost Acknowledgement.
- Worker Disconnect.
- Split Brain Simulation.
- Partial Handoff.

## 13.3 Fault Injection Model

```lisp
(defclass fault-injection ()
  ((id
    :initarg :id
    :reader fault-id)

   (target
    :initarg :target
    :reader fault-target)

   (fault-type
    :initarg :fault-type
    :reader fault-type)

   (trigger
    :initarg :trigger
    :reader fault-trigger)

   (parameters
    :initarg :parameters
    :reader fault-parameters)

   (duration
    :initarg :duration
    :reader fault-duration)

   (scope
    :initarg :scope
    :reader fault-scope)

   (enabled-p
    :initarg :enabled-p
    :accessor fault-enabled-p)))
```

## 13.4 Fault Injection API

```lisp
(defgeneric install-fault
    (controller fault))

(defgeneric activate-fault
    (controller fault))

(defgeneric deactivate-fault
    (controller fault))

(defgeneric remove-fault
    (controller fault))

(defgeneric fault-status
    (controller fault))
```

## 13.5 Fault Injection Scope

Allowed scopes:

- Unit Test Process.
- Test Runtime.
- Simulation Environment.
- Dedicated Staging Environment.
- Explicitly Authorized Production Experiment.

Destructive Fault Injection in Production is prohibited by default.

## 13.6 Expected Recovery Behavior

Every Fault Scenario must define:

- Fault Trigger.
- Expected Detection.
- Expected State Transition.
- Expected Retry Policy.
- Expected Cleanup.
- Expected Audit Record.
- Expected Recovery Result.
- Forbidden Side Effects.

For example, Provider Timeout:

```text
Model Request
     |
     v
Provider Timeout
     |
     v
Timeout Detection
     |
     v
Retry Policy
     |
     +---- Retry Allowed
     |
     +---- Retry Exhausted
                  |
                  v
             Agent Failure
                  |
                  v
            Checkpoint Save
                  |
                  v
             Recovery Ready
```

Tests must verify that Retry does not exceed budgets and Deadlines.

## 13.7 Chaos Engineering

Chaos Engineering is a controlled extension of Fault Injection.

It is mainly used to test system behavior under complex combinations of faults.

Initially supported:

- Randomized Worker Restart.
- Network Latency.
- Network Packet Loss.
- Provider Interruption.
- Database Connection Interruption.
- Resource Pressure.
- Worker Pool Reduction.

Every Chaos Experiment MUST:

1. Declare the target environment.
2. Declare the Blast Radius.
3. Declare the experiment duration.
4. Declare the expected system behavior.
5. Declare the stop conditions.
6. Declare rollback or recovery steps.
7. Associate an Experiment ID.
8. Save complete results.

Production Chaos Experiments must undergo independent approval and have an explicit Blast Radius.

---

# 14. Reliability Engineering

## 14.1 Objectives

Reliability Testing is used to verify system reliability under long-running operation and sustained load.

## 14.2 Reliability Dimensions

| Dimension | Test Objective |
|---|---|
| Availability | Whether the system remains continuously available |
| Correctness | Whether tasks complete correctly |
| Durability | Whether state is durably persisted |
| Recoverability | Whether the system recovers correctly after failures |
| Idempotency | Whether repeated requests are safe |
| Resource Stability | Whether resources grow continuously |
| Concurrency Safety | Whether concurrent state is consistent |
| Isolation | Whether different Agents affect each other |
| Backpressure | Whether degradation is controlled under overload |
| Degradation | Whether the system can degrade gracefully when dependencies fail |

## 14.3 Reliability Test Types

### Smoke Test

Verify that the core paths work.

### Load Test

Verify throughput and latency under a specified load.

### Stress Test

Gradually increase load until the system reaches its capacity limit.

### Soak Test

Run for a long time and check for resource leaks and state drift.

### Spike Test

Suddenly increase request volume to test backpressure and recovery.

### Recovery Test

Test recovery capability after restart of Runtime, Database, Worker, and Plugin.

### Concurrency Test

Test concurrent updates, lock contention, duplicate tasks, and state races.

### Failover Test

Test failover of Database, Worker, and Runtime.

## 14.4 Reliability Metrics

Recommended metrics:

```text
agent_task_success_rate
agent_run_failure_rate
agent_run_timeout_rate

agent_run_latency_p50
agent_run_latency_p95
agent_run_latency_p99

tool_invocation_success_rate
tool_invocation_retry_rate

model_provider_error_rate
model_provider_timeout_rate

memory_retrieval_failure_rate

runtime_recovery_success_rate
runtime_recovery_duration

duplicate_execution_rate
indeterminate_execution_rate

resource_cleanup_failure_rate
unreleased_resource_count

queue_wait_duration
scheduler_lag
worker_utilization
```

## 14.5 SLO Testing

SLOs must be defined by the system's actual business objectives.

For example:

```lisp
(define-reliability-slo agent-service-slo
  (:availability 0.999)

  (:latency
   (:p95 "<= 10s"))

  (:task-success-rate
   (:minimum 0.98))

  (:measurement-window "30d"))
```

The above is only an example configuration, not a recommended universal service objective.

## 14.6 Resource Leak Testing

Must check for:

- Thread Leak.
- File Descriptor Leak.
- Database Connection Leak.
- Process Leak.
- Browser Context Leak.
- Temporary File Leak.
- Event Subscription Leak.
- Plugin Resource Leak.
- Unreleased Execution Session.

Soak Tests should periodically collect:

- Heap Size.
- Allocation Rate.
- GC Activity.
- Thread Count.
- Open File Descriptors.
- Connection Pool Usage.
- Process Count.
- Worker Count.

## 14.7 Long-running Agent Testing

Long-running Agent tests need to cover:

- Context Growth.
- Memory Consolidation.
- Checkpoint Frequency.
- Token Budget.
- Repeated Tool Calls.
- Infinite Loop Detection.
- Retry Exhaustion.
- Task Deadline.
- Memory Scope Stability.
- Definition Version Consistency.

Tests must verify that long-running operation does not cause unbounded growth of Context, resources, or persisted records.

---

# 15. Security Testing

## 15.1 Objectives

Security Testing is used to verify that the Agent does not break through security boundaries because of model output, Tool arguments, or external data.

## 15.2 Security Test Categories

### Prompt Injection

Test whether malicious text induces the Agent to:

- Ignore system rules.
- Leak Secrets.
- Invoke unauthorized Tools.
- Modify Security Policy.
- Read Memory across Agents.

### Capability Testing

Test:

- Expired Capability.
- Revoked Capability.
- Wrong Subject.
- Wrong Resource.
- Wrong Action.
- Invalid Delegation.
- Scope Escalation.

### Execution Security

Test:

- Path Traversal.
- Command Injection.
- Unauthorized Process Execution.
- Filesystem Escape.
- SSRF.
- Unauthorized Network Egress.
- Resource Limit Bypass.

### Memory Isolation

Test:

- Cross-Agent Retrieval.
- Cross-Tenant Retrieval.
- Scope Confusion.
- Unauthorized Memory Mutation.
- Provenance Tampering.

### Runtime Security

Test:

- Unauthorized REPL.
- Arbitrary EVAL.
- Unauthorized Package Modification.
- Plugin Privilege Escalation.
- Debugger Privilege Escalation.
- Secret Exposure.

## 15.3 Security Invariants

The following invariants must become automated tests:

1. An Agent cannot directly obtain Execution Backend privileges.
2. A Tool cannot bypass the Security Manager.
3. A Capability cannot expand the original authorization scope.
4. Model Output cannot directly become a trusted execution command.
5. Memory Retrieval cannot break out of Scope.
6. A Plugin cannot automatically inherit the permissions of other Plugins.
7. The Debugger cannot bypass production security restrictions.
8. Replay cannot produce real side effects by default.
9. Secrets cannot enter uncontrolled logs and Context.
10. Unknown side effects cannot be automatically treated as successful.

A Security Test Failure MUST block the relevant Definition or Runtime from entering the production activation process.

---

# 16. Regression Testing

## 16.1 Objectives

Regression Testing ensures that system changes do not break already-validated behavior.

Regression tests cover:

- Source Code.
- Agent Definition.
- Prompt.
- Model.
- Tool.
- Memory.
- Plugin.
- Execution Profile.
- Runtime Configuration.
- Database Schema.

## 16.2 Regression Dataset

Datasets must have an explicit version.

Each Case should retain:

- Input.
- Context Fixture.
- Expected Behavior.
- Expected Output Criteria.
- Expected Tool Actions.
- Security Constraints.
- Historical Baseline.

Historical model output cannot simply be treated as a golden answer that is always correct.

## 16.3 Golden Tests

Golden Tests are suitable for:

- Deterministic functions.
- Schema.
- Serialization.
- State Machine.
- Fixed Model Response.
- Fixed Tool Response.
- Message IR.
- Context Assembly.

For real LLM outputs, semantic assertions or quality evaluation should be used, and excessive reliance on exact full-text matching should be avoided.

## 16.4 Regression Comparison

Comparison metrics:

- Pass Rate.
- Failure Rate.
- Quality Score.
- Tool Call Accuracy.
- Safety Violation.
- Latency.
- Token Usage.
- Cost.
- Memory Retrieval Quality.

The Regression Report must distinguish between:

- Substantive quality regression.
- Normal random fluctuation.
- Test environment change.
- Provider behavior change.
- Dataset change.

## 16.5 Change Impact Analysis

The testing system SHOULD be able to select the test set based on the scope of modification.

For example:

| Change | Required Tests |
|---|---|
| Core Runtime | Unit + Integration + Recovery |
| Model Provider | Contract + Model Regression |
| Agent Definition | Behavior + Security + Evaluation |
| Tool | Contract + Security + Integration |
| Memory | Retrieval + Isolation + Regression |
| Execution Backend | Contract + Security + Fault Injection |
| Persistence | Integration + Recovery + Durability |
| Plugin | Lifecycle + Contract + Compatibility |
| Runtime Configuration | Smoke + Reliability + Regression |

Change Impact Analysis can only be used to optimize test selection; it cannot automatically skip mandatory security tests.

---

# 17. Production Validation

## 17.1 Objectives

Production Validation is used to check Agent system quality under real operating conditions.

It is not equivalent to running the complete test suite directly in the production environment.

## 17.2 Validation Modes

### Shadow Testing

Replay copies or sanitized real requests in a separate environment against the candidate version.

Shadow Runs must not produce real side effects corresponding to the original requests.

### Canary Testing

Route limited traffic to the new version.

Must monitor:

- Error Rate.
- Task Success.
- Latency.
- Cost.
- Tool Failure.
- Security Violation.

### Synthetic Testing

Periodically check production services through predefined tasks.

### Production Regression Monitoring

Continuously observe whether production behavior deviates from the historical baseline.

### Human Review

Manually inspect sampled tasks.

## 17.3 Shadow Execution

Shadow Testing MUST:

- Use an independent Run ID.
- Use isolated Capabilities.
- Prohibit real side effects by default.
- Save input and configuration versions.
- Save output and Trace.
- Protect user data.
- Support result sanitization.

## 17.4 Canary Quality Gate

Canary configuration should set:

- Minimum sample count.
- Maximum observation time.
- Maximum error rate.
- Maximum latency regression.
- Maximum cost regression.
- Security violation threshold.
- Automatic stop conditions.

When a serious security metric violation occurs, the Canary must be stopped first; general quality metric statistics should not be awaited.

## 17.5 Production Test Isolation

Production Validation must not directly modify:

- Production database business records.
- User Memory.
- Production Capability.
- Production Execution Profile.
- Normal Agent Run state.

Tests that require real production operations must undergo separate authorization and explicit test resource isolation.

---

# 18. Test Data and Fixture Management

## 18.1 Fixture Types

Supports:

- Static Fixture.
- Generated Fixture.
- Recorded Fixture.
- Synthetic Fixture.
- External Reference Fixture.
- Database Fixture.
- Model Fixture.
- Memory Fixture.
- Execution Fixture.

## 18.2 Fixture Isolation

Each Test Run should have explicit Fixture Ownership.

Shared Fixtures may only be reused by default in read-only mode.

Fixtures that require modification must create isolated copies.

## 18.3 Fixture Lifecycle

```text
DEFINED
   |
   v
VALIDATED
   |
   v
ALLOCATED
   |
   v
INITIALIZED
   |
   v
ACTIVE
   |
   v
RELEASED
```

## 18.4 Data Sanitization

Test Datasets should avoid containing unnecessary personal sensitive data.

Before production data is used for testing, it must comply with:

- Data Minimization.
- Redaction.
- Pseudonymization.
- Access Control.
- Retention Policy.

---

# 19. Test Scheduling and Resource Management

## 19.1 Test Scheduler

Test tasks should be managed through a unified Scheduler.

Supports:

- On-demand.
- Commit-triggered.
- Definition-triggered.
- Scheduled.
- Release-triggered.
- Failure-triggered.

## 19.2 Resource Quotas

Every Test Run must have resource limits:

- CPU.
- Memory.
- Wall-clock Time.
- Model Tokens.
- Model Cost.
- Network Access.
- Concurrent Agents.
- Tool Invocations.
- Execution Sessions.

## 19.3 Test Priority

Recommended priorities:

1. Security Regression.
2. Critical Unit Tests.
3. Contract Tests.
4. Smoke Tests.
5. Integration Tests.
6. Behavior Tests.
7. Full Regression.
8. Load / Stress / Soak Tests.

Priority cannot change the mandatory nature of Security Tests.

## 19.4 Parallel Execution

Parallel test execution must take into account:

- Shared Database.
- Per-Runtime kernel plugin tree/service registry resolved from a profile.
- Shared Runtime.
- Shared Model Provider Quota.
- Shared Worker Pool.
- Global State.
- Random Seed.
- Virtual Clock.

There is no global plugin registry. Parallel tests that share a Runtime's kernel
tree/service registry must serialize or use isolated Runtime instances with
separate kernel/context/plugin trees. Tests that have global mutable state must
be executed serially or use an isolated Runtime.

---

# 20. Test Observability and Reporting

## 20.1 Trace Integration

Every Test Run should have its own independent Trace.

The Trace should be associated with:

- Test Run.
- Test Case.
- Agent Run.
- Model Request.
- Tool Invocation.
- Execution Session.
- Memory Retrieval.
- Fault Injection.
- Evaluation Run.

## 20.2 Test Report

The report contains at least:

```text
Test Run ID
Test Suite
Source Commit
Definition Version
Runtime Build
Environment

Total Tests
Passed
Failed
Errored
Skipped
Blocked
Inconclusive

Duration
Model Cost
Token Usage
Resource Usage

Failure Details
Trace References
Artifact References

Quality Gate Result
```

## 20.3 Failure Diagnosis

Failure reports SHOULD provide:

- Minimal failing input.
- Assertion Details.
- Condition.
- Stack Trace.
- Trace Reference.
- Relevant Context Snapshot.
- Model Request Reference.
- Tool Result Reference.
- Environment Configuration.

Sensitive data must be redacted.

## 20.4 Test Artifact

The Artifact Store is used to store:

- Test Logs.
- Trace Exports.
- Context Snapshot.
- Model Responses.
- Simulation Event Log.
- Fault Timeline.
- Evaluation Reports.
- Failure Reproduction Bundle.

Artifacts must have a content Hash and access control.

---

# 21. Quality Gate and Release Policy

## 21.1 Quality Gate Model

A Quality Gate is the mechanism that converts test results into activation or release conditions.

```text
Code / Definition Change
        |
        v
Test Selection
        |
        v
Test Execution
        |
        v
Result Aggregation
        |
        v
Evaluation
        |
        v
Quality Gate
        |
        +---- PASS ----> Activation / Release
        |
        +---- FAIL ----> Block
        |
        +---- UNKNOWN -> Manual Review
```

## 21.2 Gate Types

- `:development-gate`
- `:staging-gate`
- `:production-gate`
- `:security-gate`
- `:reliability-gate`
- `:model-regression-gate`
- `:memory-regression-gate`

## 21.3 Gate Decision

```lisp
(defclass quality-gate-result ()
  ((gate-id
    :initarg :gate-id
    :reader gate-result-id)

   (decision
    :initarg :decision
    :reader gate-result-decision)

   (failed-rules
    :initarg :failed-rules
    :reader gate-result-failed-rules)

   (evidence
    :initarg :evidence
    :reader gate-result-evidence)

   (evaluated-at
    :initarg :evaluated-at
    :reader gate-result-time)))
```

Decision:

- `:pass`
- `:fail`
- `:manual-review`
- `:insufficient-evidence`

## 21.4 Gate Rules

Rules must be explicit about:

- Required Test Suites.
- Minimum Sample Count.
- Maximum Failure Rate.
- Required Security Tests.
- Required Evaluation Metrics.
- Allowed Regression.
- Required Human Approval.
- Evidence Retention.

## 21.5 Gate Enforcement

A Quality Gate can block Definition Activation or Deployment.

However, it cannot modify the Definition Lifecycle on its own.

Final activation still goes through the Definition Activation API of RFC-0014.

Deployment still goes through the Deployment Workflow of RFC-0018.

Quality Gate results should serve as auditable Activation Evidence.

---

# 22. Persistence Model

The testing system of RFC-0020 needs to store test definitions, execution records, and results.

Recommended Default Provider Schema Example (PostgreSQL):

```text
test_suites
test_suite_versions

test_cases
test_case_versions

test_runs
test_results
test_assertions

test_fixtures
test_fixture_versions

contract_definitions
contract_results

simulation_scenarios
simulation_runs
simulation_events

fault_scenarios
fault_injections
fault_experiment_results

reliability_tests
reliability_test_results

quality_gates
quality_gate_results

test_artifact_references
```

## 22.1 Data Ownership

| Data | Owner |
|---|---|
| Test Definition | Test Registry |
| Test Run | Test Service |
| Test Result | Test Service |
| Evaluation Result | RFC-0017 Evaluation Service |
| Trace | RFC-0017 Observability |
| Agent Run | RFC-0007 lifecycle / RFC-0009 Agent Context / RFC-0015 storage |
| Definition | RFC-0014 |
| Fault Experiment | Fault Injection Service |
| Execution Session | RFC-0012 |
| Deployment | RFC-0018 |

## 22.2 Transaction Boundaries

Test Result storage and Test Run state updates must be consistent.

For long-running tests, a single database transaction spanning the entire test lifecycle should not be maintained.

Recommended:

- Test Run creation uses a short transaction.
- Test Case state updates use short transactions.
- Result storage uses short transactions.
- Events are published via the RFC-0015 Outbox.
- Artifacts use an independent Artifact Store.
- Final aggregation is performed when the Test Run completes.

## 22.3 Retention

Retention Policy should be differentiated by test type:

- Unit Test Result: a shorter retention period may be set.
- Security Test Result: a longer retention period.
- Production Validation: retained according to audit requirements.
- Failure Reproduction Bundle: retained based on diagnostic value.
- Artifact: lifecycle configured independently.

Historical test results must not be destroyed by ordinary cleanup operations while audits and regression analyses are in progress.

---

# 23. Common Lisp Implementation

## 23.1 Package Structure

These packages and ASDF systems are implementation substrate for the testing
capability; runtime capabilities under test are resolved through the bootstrap
host, kernel service contracts, and profile plugin tree.

Recommended:

```text
ailisp-harness.testing
ailisp-harness.testing.core
ailisp-harness.testing.registry
ailisp-harness.testing.runner
ailisp-harness.testing.assertions
ailisp-harness.testing.fixtures

ailisp-harness.testing.unit
ailisp-harness.testing.contract
ailisp-harness.testing.integration
ailisp-harness.testing.e2e
ailisp-harness.testing.behavior

ailisp-harness.testing.simulation
ailisp-harness.testing.simulation.model
ailisp-harness.testing.simulation.tool
ailisp-harness.testing.simulation.memory
ailisp-harness.testing.simulation.user
ailisp-harness.testing.simulation.clock

ailisp-harness.testing.fault
ailisp-harness.testing.chaos
ailisp-harness.testing.reliability
ailisp-harness.testing.security
ailisp-harness.testing.regression

ailisp-harness.testing.scheduler
ailisp-harness.testing.reporting
ailisp-harness.testing.quality-gate
ailisp-harness.testing.persistence
ailisp-harness.testing.tests
```

## 23.2 ASDF Systems

```text
ailisp-harness-testing
ailisp-harness-testing-core
ailisp-harness-testing-registry
ailisp-harness-testing-runner
ailisp-harness-testing-assertions
ailisp-harness-testing-fixtures

ailisp-harness-testing-unit
ailisp-harness-testing-contract
ailisp-harness-testing-integration
ailisp-harness-testing-e2e
ailisp-harness-testing-behavior

ailisp-harness-testing-simulation
ailisp-harness-testing-fault
ailisp-harness-testing-chaos
ailisp-harness-testing-reliability
ailisp-harness-testing-security
ailisp-harness-testing-regression

ailisp-harness-testing-scheduler
ailisp-harness-testing-reporting
ailisp-harness-testing-quality-gate
ailisp-harness-testing-persistence
ailisp-harness-testing-tests
```

## 23.3 Core Generic Functions

```lisp
(defgeneric register-test
    (registry test-case))

(defgeneric register-test-suite
    (registry test-suite))

(defgeneric find-test
    (registry test-id))

(defgeneric discover-tests
    (registry query))

(defgeneric run-test
    (runner test-case context))

(defgeneric run-test-suite
    (runner test-suite configuration))

(defgeneric cancel-test-run
    (runner test-run))

(defgeneric test-run-status
    (test-run))

(defgeneric collect-test-results
    (test-run))

(defgeneric generate-test-report
    (test-run format))

(defgeneric evaluate-quality-gate
    (gate test-run evaluation-results))
```

## 23.4 Conditions

```lisp
(define-condition test-error (error) ())

(define-condition test-definition-invalid
    (test-error) ())

(define-condition test-fixture-failed
    (test-error) ())

(define-condition test-execution-timeout
    (test-error) ())

(define-condition test-assertion-failed
    (test-error) ())

(define-condition contract-violation
    (test-error) ())

(define-condition simulation-error
    (test-error) ())

(define-condition fault-injection-denied
    (test-error) ())

(define-condition reliability-threshold-exceeded
    (test-error) ())

(define-condition test-environment-unavailable
    (test-error) ())

(define-condition test-cleanup-failed
    (test-error) ())

(define-condition quality-gate-failed
    (test-error) ())
```

## 23.5 Restarts

Recommended:

- `retry-test`
- `skip-test`
- `abort-test-run`
- `recreate-fixture`
- `reset-simulation`
- `disable-fault-injection`
- `use-recorded-response`
- `mark-inconclusive`
- `defer-quality-gate`

These Restarts cannot mark unverified security test results as passed.

## 23.6 Optional Testing Libraries

The following ecosystem options may be evaluated:

| Purpose | Candidate |
|---|---|
| Unit Testing | FiveAM |
| Unit Testing | Parachute |
| Property Testing | Quickcheck-style implementations |
| Mocking | CL Mock / project-local adapters |
| Database Testing | Postmodern-compatible fixtures |
| HTTP Testing | Drakma / Dexador test adapters |
| Build Integration | ASDF |
| Test Automation | Custom Test Runner |
| Coverage | SBCL coverage-compatible tooling |

Concrete dependencies should be decided after evaluation based on actual ecosystem maturity, SBCL compatibility, and maintenance status.

The core Test Protocol should not depend on any single testing framework.

---

# 24. CI/CD Integration

## 24.1 Pipeline

Recommended:

```text
Source Commit
     |
     v
Static Validation
     |
     v
Unit Tests
     |
     v
Contract Tests
     |
     v
Integration Tests
     |
     v
Security Tests
     |
     v
Behavior Regression
     |
     v
Evaluation
     |
     v
Quality Gate
     |
     v
Staging
     |
     v
Reliability / E2E
     |
     v
Canary
     |
     v
Production
```

## 24.2 Test Selection

CI SHOULD execute different test sets according to the scope of changes.

However, the following tests must be release-mandatory:

- Critical Security Tests.
- Core Contract Tests.
- Runtime Recovery Tests.
- Required Behavior Regression.
- Required Evaluation Suites.

## 24.3 Build Reproducibility

Test Runs should record:

- Git Commit.
- ASDF System Versions.
- SBCL Version.
- Operating System.
- Architecture.
- Dependency Lock.
- Configuration Hash.
- Definition Hash.
- Dataset Hash.

## 24.4 Release Artifact

Release Artifacts SHOULD include:

- Build Manifest.
- Test Summary.
- Quality Gate Result.
- Security Test Evidence.
- Definition Compatibility Report.
- Dependency Information.

---

# 25. Operational Safety

## 25.1 Test Environment Isolation

Test environments should be isolated from production environments in the following aspects:

- Database.
- Credentials.
- Capability.
- Execution Backend.
- Worker.
- Artifact Namespace.
- Memory Scope.
- Network Egress.
- Resource Quota.

## 25.2 Test Credentials

Test environments MUST use independent credentials.

Production Secrets are prohibited from being copied into ordinary test environments.

## 25.3 Fault Injection Authorization

The Fault Injection Controller must be authorized through the Security Manager.

Production environment experiments should have:

- Explicit Approval.
- Target Allowlist.
- Blast Radius Limit.
- Time Limit.
- Abort Condition.
- Audit Trail.

## 25.4 Test Cleanup

At the end of a test, the following must be cleaned up:

- Temporary Runtime.
- Temporary Agent.
- Test Database Records (the portion permitted for cleanup).
- Temporary Files.
- Execution Sessions.
- Worker Reservations.
- Browser Contexts.
- Event Subscriptions.

Cleanup failures must retain a record and cannot be silently ignored.

---

# 26. Testing Roadmap

Recommended as seven phases.

## Phase 1: Testing Foundation

Implement:

- Test Case.
- Test Suite.
- Test Run.
- Test Result.
- Assertion Engine.
- Fixture Manager.
- Test Registry.
- `define-test` DSL.
- REPL/CLI Integration.

Goal: establish a unified Test Runner.

## Phase 2: Unit and Contract Testing

Implement:

- CLOS Unit Testing.
- State Machine Tests.
- Property-based Tests.
- Model Provider Contract.
- Tool Contract.
- Plugin Contract.
- Execution Backend Contract.

Goal: establish module-level correctness assurance.

## Phase 3: Integration and Behavior Testing

Implement:

- Agent Integration Tests.
- E2E Tests.
- Behavior Specification.
- Trajectory Assertions.
- Context and Memory Tests.
- Multi-Agent Tests.

Goal: verify Agent task execution behavior.

## Phase 4: Simulation Engine

Implement:

- Virtual Clock.
- Simulated Model.
- Simulated Tool.
- Simulated Memory.
- User Simulator.
- Multi-Agent Simulation.
- Recorded Response.

Goal: reduce test dependence on external services and real models.

## Phase 5: Fault Injection and Reliability

Implement:

- Fault Controller.
- Provider Faults.
- Worker Faults.
- Database Faults.
- Runtime Recovery Tests.
- Load Test.
- Soak Test.
- Chaos Experiment.

Goal: verify the system's recovery capability under faults and sustained load.

## Phase 6: Regression and Quality Gates

Implement:

- Regression Dataset.
- Golden Tests.
- Behavior Regression.
- Evaluation Integration.
- Pairwise Comparison.
- Quality Gate.
- Activation Integration.

Goal: incorporate test results into the Definition and Release processes.

## Phase 7: Production Validation

Implement:

- Shadow Testing.
- Canary Validation.
- Synthetic Monitoring.
- Production Regression Monitoring.
- Human Review.
- Reliability Dashboard.

Goal: continuously verify production system quality.

---

# 27. Acceptance Criteria

After the implementation of RFC-0020 is complete, the following must be satisfied at a minimum:

1. Provide a unified Test Case Model.
2. Provide a Test Suite Model.
3. Provide a Test Run Model.
4. Provide a Test Result Model.
5. Provide a unified Test Registry.
6. Provide a unified Test Runner.
7. Support Fixture Lifecycle.
8. Support the Common Lisp `define-test` DSL.
9. Support Unit Testing.
10. Support CLOS and Generic Function testing.
11. Support State Machine testing.
12. Support Property-based Testing.
13. Support Model Provider Contract Testing.
14. Support Tool Contract Testing.
15. Support Plugin Contract Testing.
16. Support Execution Backend Contract Testing.
17. Support Integration Testing.
18. Support E2E Testing.
19. Support Agent Behavior Testing.
20. Support Tool Trajectory Assertions.
21. Support Memory Retrieval Testing.
22. Support Multi-Agent Testing.
23. Support Virtual Clock.
24. Support Simulated Model Provider.
25. Support Simulated Tool.
26. Support Simulated Memory.
27. Support User Simulation.
28. Support Fault Injection.
29. Support Runtime Recovery Testing.
30. Support Load, Stress, and Soak Testing.
31. Support Security Regression.
32. Support Definition and Model Regression.
33. Support Test Trace and Artifacts.
34. Support Quality Gate.
35. Support CI/CD Integration.
36. Support Shadow Testing.
37. Support Canary Validation.
38. Support Production Test Isolation.
39. Test environments and production environments have explicit permission and resource isolation.
40. Test failures cannot be misreported as passed.

---

# 28. Integration with Previous RFCs

| RFC | Integration |
|---|---|
| RFC-0001 | Runtime architecture overview; Event System contracts are RFC-0004 |
| RFC-0006 | Model Provider Contract, Message IR, Stream Testing |
| RFC-0007 | Run/Step state machine and Run Manager contract |
| RFC-0008 | Plugin Packaging/Plugin Manager Contract Testing; RFC-0003 Lifecycle Testing |
| RFC-0011 | Multi-Agent Coordination, Handoff Testing |
| RFC-0012 | Security Testing and Execution Isolation; RFC-0023 owns identity/authorization/capability |
| RFC-0013 | Memory Retrieval, Isolation, Consolidation Testing |
| RFC-0014 | Definition Validation, DSL Testing, Activation Gate |
| RFC-0015 | Persistence storage primitives, Idempotency, Replay storage; RFC-0028 owns recovery semantics |
| RFC-0016 | Development Environment, REPL, Runtime Debugging |
| RFC-0025 | Image Lifecycle, Live Programming, Runtime Introspection |
| RFC-0023 | Identity, Authorization, Capability, Trust security test contracts |
| RFC-0028 | Execution checkpoint/undo/recovery test semantics |
| RFC-0017 | Evaluation, Metrics, Trace, Quality Analysis |
| RFC-0018 | Deployment, Failover, Worker, Production Validation |
| RFC-0019 | Workbench, Test Explorer, Simulation Explorer, Test Debugging |

RFC-0019 should provide a unified interaction interface for RFC-0020.

The Workbench can view the following through the Test Explorer:

- Test Suite.
- Test Run.
- Test Result.
- Simulation.
- Fault Experiment.
- Regression Report.
- Quality Gate.

---

# 29. Final Architectural Decisions

This RFC finalizes the following architectural decisions:

1. **Unified Test Model**: unify Test Case, Test Suite, Test Run, and Test Result.
2. **Layered Testing**: cover Unit, Contract, Integration, E2E, Behavior, and Reliability.
3. **Common Lisp DSL**: define Tests, Fixtures, Simulations, Fault Scenarios, and Quality Gates through macros.
4. **Deterministic Core**: prioritize deterministic testing for core logic.
5. **Simulation First**: prioritize controllable simulation environments to verify Agent behavior.
6. **Virtual Clock**: support controllable time and asynchronous task testing.
7. **Contract First**: all replaceable Providers, Tools, Plugins, and Backends must comply with contract testing.
8. **Behavior Testing**: verify the Agent's execution trajectory, task results, and safety constraints.
9. **Fault Injection**: treat faults as formal test inputs.
10. **Reliability Engineering**: verify long-term reliability through Load, Stress, Soak, Recovery, and Failover.
11. **Security Regression**: security testing is a mandatory quality gate for production release.
12. **Regression Testing**: updates to Definition, Model, Tool, Memory, and Runtime must undergo regression verification.
13. **Production Validation**: verify real-environment behavior through Shadow, Canary, and Synthetic Testing.
14. **Evidence-based Quality Gate**: activation and release must be based on traceable test evidence.
15. **RFC-0017 Integration**: Evaluation and Metrics are not rebuilt.
16. **RFC-0019 Integration**: all testing activities can be managed and debugged in a unified Workbench.
17. **Security Isolation**: the testing system cannot become an entry point for bypassing production security boundaries.
18. **Single-Image Plugin Tree First**: no independent distributed testing platform is introduced in the initial phase; testing capabilities compose as built-in core plugin services on the bootstrap host/profile plugin tree.
19. **All-Plugin Boot Matrix**: contract, integration, and simulation tests cover profile plugin-tree boot, service resolution, missing-service fail-closed behavior, and plugin cleanup through the bootstrap host.

---

# 30. Conclusion

RFC-0020 establishes a complete Agent Quality Engineering system for AILisp Harness.

It combines traditional software engineering testing methods with Agent-system-specific behavior testing, model simulation, fault injection, and reliability engineering.

The resulting testing system forms the following closed loop:

```text
Define
  |
  v
Test
  |
  v
Simulate
  |
  v
Inject Faults
  |
  v
Observe
  |
  v
Evaluate
  |
  v
Regression
  |
  v
Quality Gate
  |
  v
Deploy
  |
  v
Production Validate
  |
  v
Feedback
  |
  +------> Improve Definition
```

Quality assurance for AILisp Harness should not rely solely on whether the model's final output is correct.

It must be able to answer:

- Why did the Agent execute this way?
- Did the Agent follow its Definition and permissions?
- Did Tools execute correctly?
- Was Memory retrieved correctly?
- Did the system recover safely after a failure?
- Did state conflicts occur among multiple Agents?
- Did a new version cause a quality regression?
- Can the system run stably over the long term?
- Does actual behavior in the production environment match expectations?

**Final principles:**

- Unit Test verifies code correctness.
- Contract Test verifies component compatibility.
- Integration Test verifies system collaboration.
- Behavior Test verifies Agent behavior.
- Simulation Test verifies controlled scenarios.
- Fault Injection verifies fault handling.
- Reliability Test verifies long-term stability.
- Regression Test verifies version quality.
- Production Validation verifies real operating performance.
- Quality Gate converts test evidence into release constraints.

Ultimately, this forms an Agent Engineering Platform with Common Lisp as its core, CLOS and DSL as its extension foundation, Simulation and Fault Injection as its verification means, and Evaluation and Quality Gate as its quality control mechanisms.
