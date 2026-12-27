# RFC-0017: Observability, Tracing, Evaluation and Agent Quality

| Field | Value |
| --- | --- |
| RFC | 0017 |
| Title | Observability, Tracing, Evaluation and Agent Quality |
| Status | Draft |
| Implementation | Baseline |
| Category | Observability / Evaluation / Quality |
| Version | 0.1.0 |
| Depends On | RFC-0004, RFC-0006, RFC-0007, RFC-0008, RFC-0009, RFC-0011, RFC-0012, RFC-0014, RFC-0015, RFC-0023, RFC-0028 |
| Related RFCs | RFC-0001, RFC-0013, RFC-0016, RFC-0019, RFC-0025 |
| Target Runtime | Common Lisp / SBCL |
| Persistence | Persistence service/protocol (PostgreSQL is the initial default backend provider) |
| Created | 2026-12-22 |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition |

---

## 1. Abstract

This RFC defines the Observability, distributed Tracing, runtime Evaluation, and Agent Quality system for AILisp Harness.

The system must be able to answer the following questions:

1. Why did the Agent execute a particular task?
2. What Steps and state changes did the Agent experience during a Run?
3. What Context did the Agent receive, and which model did it call?
4. What structured result did the model return, and which Tool Calls did it produce?
5. Why was a Tool allowed or denied? What permissions and Execution Profile were used during execution?
6. Did the Agent perform retries, Handoffs, interruptions, recoveries, or rollbacks?
7. How many Tokens, how much time, model cost, and execution resources did a task consume?
8. Is the final result correct, complete, and compliant with the user's instructions?
9. After an update to a model, Prompt, Agent Definition, or Tool, did quality regress?
10. How can execution evidence be preserved and replayed without leaking Secrets, sensitive data, or cross-Agent information?

This RFC designs Observability as the built-in `:core/observability` core
plugin that instruments core plugin services (agent, model gateway, tools,
memory, execution, session/persistence, security, control) and extension
plugins through kernel service contracts and scoped contribution hooks, rather
than as an isolated logging module or fixed cross-cutting infrastructure
(RFC-0008). Exporters, evaluators, metric providers, and trace
backends are replaceable extension plugins behind versioned contracts.

The core objective is to establish a complete quality feedback loop:

```text
Agent Execution
      |
      v
Structured Telemetry
      |
      v
Trace + Metrics + Logs
      |
      v
Evaluation Pipeline
      |
      v
Quality Assessment
      |
      v
Regression Detection
      |
      v
Definition / Prompt / Tool Improvement
      |
      +--------------------+
                           |
                           v
                    Agent Execution
```

**Core Design Principles:**

- Every Run Must Be Observable.
- Every Important Decision Must Have Evidence.
- Every External Operation Must Be Traceable.
- Every Cost Must Be Attributable.
- Every Evaluation Must Be Reproducible.
- Every Quality Regression Must Be Detectable.
- Observability Must Not Become a Security Vulnerability.

---

## 2. Goals and Non-Goals

### 2.1 Goals

This RFC MUST provide:

1. Unified Structured Logging.
2. Metrics Collection and aggregation.
3. Trace Context and Span lifecycle.
4. End-to-end tracing of Agent Runs.
5. Correlation of Model Requests, Tool Calls, Memory Retrieval, Execution Sessions, and Handoffs.
6. Token, Latency, Cost, and Resource Usage accounting.
7. Recording of Agent Decision Evidence.
8. Execution Trace storage and secure replay.
9. Offline Evaluation.
10. Online Evaluation.
11. Agent Quality Metrics.
12. Version comparison for Models, Prompts, Tools, and Definitions.
13. Regression Detection.
14. Multi-Agent Quality Evaluation.
15. Memory Retrieval Quality Evaluation.
16. Human Feedback and Human Review.
17. OpenTelemetry-compatible interfaces.
18. Evaluation Dataset and Experiment management.
19. CLOS-based Observability Extension Points.
20. DSL-based Observer, Metric, and Evaluation Definitions.

### 2.2 Non-Goals

This RFC is not responsible for:

- Redefining the Agent Runtime state machine.
- Redefining the Model Message IR.
- Redefining Tool Authorization.
- Redefining Execution Backend Security.
- Redefining Event Sourcing and transaction boundaries.
- Implementing a full general-purpose BI platform.
- Mandating Prometheus, Grafana, Jaeger, or any particular commercial SaaS.
- Guaranteeing that all model decisions can be fully explained.
- Treating a model's internal hidden reasoning process as observability data.
- Equating Trace Replay with re-executing all external side effects.
- Judging all of an Agent's capabilities through a single score.

---

## 3. Architecture Overview

The All-Plugin Architecture (RFC-0008) composes observability and
instrumented capabilities through the bootstrap host and service-driven plugin
tree. The bootstrap host creates the kernel/context/catalog; core plugins
publish service contracts and scoped instrumentation hooks; extension plugins
contribute observers, exporters, evaluators, and metric providers through the
same lifecycle. The diagram below is a service-domain view, not a fixed module
layout.

### 3.1 Observability Architecture

```text
        Bootstrap Host + Kernel / Service Contracts
                         |
       +-----------------+------------------+
       |                                    |
   Built-in Core Plugins               Extension Plugins
   (agent, model gateway, tools,       (exporters, evaluators,
    memory, execution, session,         metric providers,
    security, observability, control)   telemetry backends)
       |                                    |
       +-----------------+------------------+
                         |
                 Instrumentation API
                         |
             +-----------+-----------+
             |           |           |
          Tracing      Metrics      Logging
             |           |           |
             +-----------+-----------+
                         |
                Telemetry Collector
                         |
             +-----------+-----------+
             |           |           |
          Trace Store  Metric Store  Log Store
             |           |           |
             +-----------+-----------+
                         |
                Evaluation Engine
                         |
             +-----------+-----------+
             |           |           |
          Offline      Online      Human
          Evaluation   Evaluation  Review
             |           |           |
             +-----------+-----------+
                         |
                  Quality Registry
                         |
                  Regression Engine
```

### 3.2 Architectural Layers

| Layer | Responsibility |
|---|---|
| Instrumentation Layer | Collects execution data from Runtime, Agent, Model, Tool, and other components |
| Context Propagation | Trace, Span, Correlation, and Causation Context |
| Telemetry Layer | Logs, Metrics, Traces |
| Collector Layer | Buffering, batch sending, sampling, and export |
| Storage Layer | Traces, Metrics, Logs, Evaluation Records |
| Evaluation Layer | Offline, online, and human evaluation |
| Quality Layer | Quality metrics, scoring, and regression detection |
| Visualization Layer | Trace Explorer, Run Inspector, Quality Dashboard |
| Extension Plugins | Observer, Exporter, Evaluator, Metric Provider contributions through scoped plugin service contracts |

### 3.3 Core Data Flow

Observability data flow for an Agent Run:

```text
Create Agent Run
       |
       v
Create Root Trace
       |
       v
Build Agent Context
       |
       v
Memory Retrieval Span
       |
       v
Model Request Span
       |
       v
Model Response
       |
       v
Tool Call Span
       |
       v
Authorization Decision Event
       |
       v
Execution Backend Span
       |
       v
Tool Result Span
       |
       v
Agent Continuation
       |
       v
Final Response
       |
       v
Run Evaluation
       |
       v
Quality Record
```

All execution nodes MUST be able to correlate to the corresponding `agent-run-id`.

---

## 4. Core Concepts

### 4.1 Observability Context

`observability-context` is the telemetry context for an operation; it is responsible for correlating Trace, Span, Agent Run, and Runtime.

Recommended fields:

```lisp
(defclass observability-context ()
  ((trace-id
    :initarg :trace-id
    :reader observability-trace-id)

   (span-id
    :initarg :span-id
    :reader observability-span-id)

   (parent-span-id
    :initarg :parent-span-id
    :reader observability-parent-span-id)

   (correlation-id
    :initarg :correlation-id
    :reader observability-correlation-id)

   (causation-id
    :initarg :causation-id
    :reader observability-causation-id)

   (runtime-id
    :initarg :runtime-id
    :reader observability-runtime-id)

   (agent-id
    :initarg :agent-id
    :reader observability-agent-id)

   (agent-run-id
    :initarg :agent-run-id
    :reader observability-agent-run-id)

   (task-id
    :initarg :task-id
    :reader observability-task-id)

   (tenant-id
    :initarg :tenant-id
    :reader observability-tenant-id)

   (attributes
    :initarg :attributes
    :initform nil
    :accessor observability-attributes)))
```

Requirements:

- `trace-id` MUST remain consistent throughout a complete Trace.
- `span-id` MUST be unique within the same Trace.
- `parent-span-id` MUST point to a valid parent Span or be empty.
- `correlation-id` is used to correlate business operations across systems.
- `causation-id` indicates which event or operation triggered a given operation.
- `tenant-id`, `agent-id`, and `runtime-id` MUST be used for access scope control.
- Context MUST be explicitly propagated to asynchronous tasks and Workers.
- Do not rely on dynamic variables automatically propagating across threads.

### 4.2 Trace

A Trace represents a complete logical execution process.

Typical Trace hierarchy:

```text
Image
 └── Runtime
      └── Agent Run
           ├── Context Assembly
           │    ├── Memory Retrieval
           │    └── Context Snapshot
           │
           ├── Step 1
           │    ├── Model Request
           │    ├── Model Response
           │    ├── Tool Call
           │    │    ├── Authorization
           │    │    └── Execution
           │    └── Tool Result
           │
           ├── Step 2
           │    ├── Model Request
           │    └── Final Response
           │
           └── Evaluation
```

A Trace can span multiple Runtimes, Processes, or Remote Workers.

Cross-service Traces are propagated through standard Trace Context.

### 4.3 Span

A Span represents an operation or time interval within a Trace.

```lisp
(defclass span ()
  ((span-id
    :initarg :span-id
    :reader span-id)

   (trace-id
    :initarg :trace-id
    :reader span-trace-id)

   (parent-span-id
    :initarg :parent-span-id
    :reader span-parent-id)

   (name
    :initarg :name
    :reader span-name)

   (kind
    :initarg :kind
    :reader span-kind)

   (status
    :initform :unset
    :accessor span-status)

   (start-time
    :initarg :start-time
    :reader span-start-time)

   (end-time
    :initform nil
    :accessor span-end-time)

   (attributes
    :initarg :attributes
    :initform nil
    :accessor span-attributes)

   (events
    :initform nil
    :accessor span-events)

   (links
    :initform nil
    :accessor span-links)

   (owner
    :initarg :owner
    :reader span-owner)))
```

Span Kind:

- `:internal`
- `:server`
- `:client`
- `:producer`
- `:consumer`

Span Status:

- `:unset`
- `:ok`
- `:error`

Span lifecycle:

```text
CREATED
   |
   v
ACTIVE
   |
   v
ENDED
   |
   v
EXPORTED
```

A Span MUST have explicit start and end times.

Errors, cancellations, and timeouts MUST be recorded through Span Status and events.

### 4.4 Log

A Log is a discrete event record that describes a fact that occurred at a specific point in time.

Logs MUST use structured fields and should not record only unsearchable free text.

Recommended structure:

```lisp
(defclass log-record ()
  ((timestamp
    :initarg :timestamp
    :reader log-timestamp)

   (level
    :initarg :level
    :reader log-level)

   (message
    :initarg :message
    :reader log-message)

   (trace-id
    :initarg :trace-id
    :reader log-trace-id)

   (span-id
    :initarg :span-id
    :reader log-span-id)

   (correlation-id
    :initarg :correlation-id
    :reader log-correlation-id)

   (attributes
    :initarg :attributes
    :initform nil
    :accessor log-attributes)))
```

Log Level:

- `:trace`
- `:debug`
- `:info`
- `:warn`
- `:error`
- `:fatal`

---

## 5. Trace Instrumentation

### 5.1 Required Instrumentation Points

The following components MUST provide Trace Instrumentation.

| Component | Required Spans |
|---|---|
| Image Manager | Bootstrap, Shutdown, Live Update (RFC-0025) |
| Bootstrap/Application Host | Runtime Instance Start, Ready, Drain, Stop, Shutdown |
| Agent Runtime | Agent Run, Step |
| Context Manager | Context Assembly, Snapshot |
| Model Gateway | Model Request, Stream, Response |
| Tool Runtime | Tool Invocation, Tool Result |
| Security Manager | Authorization Decision |
| Execution Service | Execution Request, Session, Cleanup |
| Memory System | Remember, Recall, Search, Consolidation |
| Orchestrator | Task Dispatch, Handoff, Coordination |
| Plugin Manager | Resolve, Initialize, Start, Stop |
| Persistence | Transaction, Checkpoint, Recovery |
| Scheduler | Schedule, Dispatch, Retry |

Runtime instance lifecycle spans are emitted by the bootstrap/application host (`ailh-boot`/`ailh-services`, future `ailh-operations`) and RFC-0018 operations services. There is no Kernel Runtime Manager; Kernel spans cover only single-Kernel start/stop and Context/Scope/Fiber/Effect/Service/Event/Plugin mechanisms.

### 5.2 Agent Run Trace

Each Agent Run MUST create a Root Span.

Recommended attributes:

```lisp
(list
  (cons "agent.id" agent-id)
  (cons "agent.run.id" run-id)
  (cons "agent.definition.id" definition-id)
  (cons "agent.definition.version" definition-version)
  (cons "runtime.id" runtime-id)
  (cons "task.id" task-id)
  (cons "agent.mode" execution-mode))
```

An Agent Run MUST record:

- Agent Definition ID and Version.
- Model Provider and Model ID.
- Prompt/Instruction Version.
- Tool Definition Versions.
- Memory Retrieval Policy Version.
- Execution Profile Version.
- Start and end times.
- Final status.
- Token Usage.
- Estimated Cost.
- Actual Resource Usage where available.
- Counts of Retries, Handoffs, and Recoveries.

### 5.3 Model Gateway Instrumentation

The Model Gateway MUST create a Span for every Model Request.

Recommended recording:

```lisp
(list
  (cons "model.provider" provider-id)
  (cons "model.name" model-name)
  (cons "model.request.id" request-id)
  (cons "model.temperature" temperature)
  (cons "model.max-output-tokens" max-tokens)
  (cons "model.input-tokens" input-tokens)
  (cons "model.output-tokens" output-tokens)
  (cons "model.total-tokens" total-tokens)
  (cons "model.finish-reason" finish-reason))
```

For Streaming Requests, also record:

- Time to first Token arrival.
- Total Streaming duration.
- Chunk count.
- Reason for Stream interruption.
- Cancellation reason.
- Number of Provider Retries.

Token Usage MUST prefer the actual metered values returned by the Provider.

When actual Usage is unavailable, estimated values may be recorded, but MUST be marked:

```lisp
:usage-source :estimated
```

Estimated values MUST NOT be disguised as actual metering.

### 5.4 Tool Instrumentation

Every Tool Invocation MUST create an independent Span.

It MUST record:

- Tool ID.
- Tool Definition Version.
- Tool Call ID.
- Input Schema Version.
- Input Hash.
- Output Hash.
- Invocation Duration.
- Result Status.
- Retry Count.
- Error Type.
- Authorization Decision Reference.

By default, full Tool Input and Output are not recorded.

Controlled content snapshots may be stored only when the corresponding Trace Policy permits it.

### 5.5 Security Decision Instrumentation

The RFC-0023 Security Manager MUST output a correlatable authorization Decision Record.

Recommended fields:

```lisp
(defclass authorization-decision-record ()
  ((decision-id
    :initarg :decision-id
    :reader authorization-decision-id)

   (principal-id
    :initarg :principal-id
    :reader authorization-principal-id)

   (resource
    :initarg :resource
    :reader authorization-resource)

   (requested-actions
    :initarg :requested-actions
    :reader authorization-actions)

   (decision
    :initarg :decision
    :reader authorization-decision)

   (policy-version
    :initarg :policy-version
    :reader authorization-policy-version)

   (reason-codes
    :initarg :reason-codes
    :initform nil
    :reader authorization-reason-codes)

   (trace-id
    :initarg :trace-id
    :reader authorization-trace-id)

   (timestamp
    :initarg :timestamp
    :reader authorization-timestamp)))
```

Decision values:

- `:allow`
- `:deny`
- `:require-approval`
- `:allow-with-constraints`

The record should describe auditable Policy Rules, Constraints, and Reason Codes.

**Important:** A Decision Record records verifiable rule matches and authorization basis; it does not mean the system can read or prove the model's internal hidden reasoning process.

### 5.6 Memory Instrumentation

The Memory System MUST record:

- Memory Operation Type.
- Memory Scope.
- Retrieval Strategy.
- Query Hash.
- Candidate Count.
- Returned Item Count.
- Reranking Strategy.
- Retrieval Latency.
- Memory Version.
- Memory Provenance.
- Access Decision.
- Whether Scope Filtering occurred.

For Memory Retrieval, record:

```lisp
(list
  (cons "memory.scope.id" scope-id)
  (cons "memory.strategy" retrieval-strategy)
  (cons "memory.candidate-count" candidate-count)
  (cons "memory.result-count" result-count)
  (cons "memory.index-version" index-version))
```

By default, Memory content is not written to ordinary Trace Attributes.

### 5.7 Multi-Agent Instrumentation

Agent Collaboration in RFC-0011 MUST be able to form correlated Traces.

Typical structure:

```text
Parent Agent Run
   |
   +-- Task Dispatch
   |
   +-- Child Agent Run A
   |      |
   |      +-- Model Request
   |      +-- Tool Call
   |
   +-- Child Agent Run B
   |      |
   |      +-- Memory Retrieval
   |      +-- Model Request
   |
   +-- Result Aggregation
   |
   +-- Final Evaluation
```

A Child Agent may:

1. Inherit the Parent Trace Context.
2. Create a new Trace and correlate it through a Span Link.
3. Use an authorized correlation identifier in cross-tenant or cross-security-domain scenarios.

Trace Context inheritance MUST NOT automatically inherit the Parent's security permissions.

---

## 6. Decision Evidence and Execution Provenance

### 6.1 Design Objective

The Agent's execution process must be able to answer:

- Which Definition triggered this execution?
- Which Model was used?
- What Context Snapshot was used?
- Which Memory References were retrieved?
- Which Model Response triggered the Tool Call?
- Which Policy allowed or denied the Tool Call?
- What result did the Tool return?
- Which external information did the final result depend on?

This RFC collectively refers to these data as **Execution Provenance**.

### 6.2 Provenance Record

```lisp
(defclass provenance-record ()
  ((provenance-id
    :initarg :provenance-id
    :reader provenance-id)

   (run-id
    :initarg :run-id
    :reader provenance-run-id)

   (source-type
    :initarg :source-type
    :reader provenance-source-type)

   (source-id
    :initarg :source-id
    :reader provenance-source-id)

   (source-version
    :initarg :source-version
    :reader provenance-source-version)

   (content-hash
    :initarg :content-hash
    :reader provenance-content-hash)

   (parent-references
    :initarg :parent-references
    :initform nil
    :reader provenance-parent-references)

   (trust-level
    :initarg :trust-level
    :reader provenance-trust-level)

   (timestamp
    :initarg :timestamp
    :reader provenance-timestamp)))
```

Source Type:

- `:agent-definition`
- `:model-definition`
- `:prompt`
- `:context-snapshot`
- `:memory-item`
- `:tool-definition`
- `:tool-result`
- `:execution-result`
- `:external-document`
- `:human-input`
- `:evaluation-record`

### 6.3 Evidence Graph

The system SHOULD support organizing Provenance as a directed dependency graph.

```text
User Input
    |
    v
Agent Definition v1.2
    |
    v
Context Snapshot
    |
    +------ Memory Item A
    |
    +------ External Document B
    |
    v
Model Request
    |
    v
Model Response
    |
    v
Tool Call
    |
    v
Authorization Decision
    |
    v
Execution Result
    |
    v
Final Response
```

The purposes of the Evidence Graph are:

- Trace the data sources of the final output.
- Locate upstream dependencies of incorrect results.
- Analyze changes across Model, Prompt, and Tool versions.
- Support Human Review and quality evaluation.
- Identify stale or untrusted data.

### 6.4 Provenance Integrity

Each key Provenance Record SHOULD include:

- Content Hash.
- Definition Version.
- Source Reference.
- Timestamp.
- Parent Reference.
- Trust Level.

For scenarios with high audit requirements, a Hash Chain or signatures may be established for key events.

A Hash Chain can only help detect that records were modified or deleted; it cannot by itself prove that the business content at the time of the event was authentic.

---

## 7. Metrics Architecture

### 7.1 Metric Types

The system MUST support the following Metric types:

| Type | Description | Example |
|---|---|---|
| Counter | Monotonically increasing count | Tool Calls |
| Gauge | Current state value | Active Agent Runs |
| Histogram | Distribution statistics | Model Latency |
| UpDown Counter | Count that can increase or decrease | Active Sessions |

### 7.2 Runtime Metrics

Recommended metrics:

```text
ailisp_harness_runtime_count
ailisp_harness_runtime_active
ailisp_harness_runtime_uptime_seconds
ailisp_harness_runtime_initialization_failures_total
ailisp_harness_runtime_shutdown_failures_total
```

### 7.3 Agent Metrics

```text
agent_runs_total
agent_runs_active
agent_runs_completed_total
agent_runs_failed_total
agent_runs_cancelled_total
agent_run_duration_seconds
agent_steps_total
agent_steps_total
agent_handoffs_total
agent_retries_total
agent_checkpoint_total
```

### 7.4 Model Metrics

```text
model_requests_total
model_requests_failed_total
model_request_duration_seconds
model_first_token_latency_seconds
model_input_tokens_total
model_output_tokens_total
model_estimated_cost_total
model_actual_cost_total
model_stream_interruptions_total
model_provider_retries_total
```

### 7.5 Tool Metrics

```text
tool_invocations_total
tool_invocations_failed_total
tool_invocation_duration_seconds
tool_authorization_denied_total
tool_retries_total
tool_timeout_total
```

### 7.6 Execution Metrics

```text
execution_requests_total
execution_sessions_active
execution_duration_seconds
execution_cpu_seconds
execution_memory_bytes
execution_network_bytes
execution_resource_limit_exceeded_total
execution_indeterminate_total
execution_cleanup_failures_total
```

### 7.7 Memory Metrics

```text
memory_operations_total
memory_retrieval_duration_seconds
memory_retrieval_candidates
memory_retrieval_results
memory_index_failures_total
memory_scope_denials_total
memory_consolidation_duration_seconds
```

### 7.8 Cardinality Control

Metric labels MUST control Cardinality.

Examples of allowed labels:

- `provider`
- `model_family`
- `operation`
- `status`
- `tool_type`
- `execution_profile`
- `environment`

The following fields should not be used directly as high-frequency Metric Labels:

- `trace_id`
- `span_id`
- `agent_run_id`
- `user_id`
- Raw Prompt
- Full URL
- Arbitrary user input

These data should be stored in Traces, Logs, or business records.

---

## 8. Cost and Resource Accounting

### 8.1 Cost Model

Agent Cost is not equal to Model Token Cost.

The total cost of an Agent Run should account for:

```text
Total Cost =
    Model Cost
  + Tool Cost
  + Execution Cost
  + External API Cost
  + Storage Cost
  + Infrastructure Allocation
```

The system MUST support recording these costs separately.

### 8.2 Cost Record

```lisp
(defclass cost-record ()
  ((cost-id
    :initarg :cost-id
    :reader cost-id)

   (run-id
    :initarg :run-id
    :reader cost-run-id)

   (operation-id
    :initarg :operation-id
    :reader cost-operation-id)

   (cost-type
    :initarg :cost-type
    :reader cost-type)

   (provider
    :initarg :provider
    :initform nil
    :reader cost-provider)

   (quantity
    :initarg :quantity
    :reader cost-quantity)

   (unit
    :initarg :unit
    :reader cost-unit)

   (amount
    :initarg :amount
    :initform nil
    :reader cost-amount)

   (currency
    :initarg :currency
    :initform nil
    :reader cost-currency)

   (pricing-version
    :initarg :pricing-version
    :initform nil
    :reader cost-pricing-version)

   (calculation-source
    :initarg :calculation-source
    :reader cost-calculation-source)

   (timestamp
    :initarg :timestamp
    :reader cost-timestamp)))
```

Cost Type:

- `:model-input`
- `:model-output`
- `:model-cache`
- `:tool`
- `:external-api`
- `:execution`
- `:storage`
- `:infrastructure`

Calculation Source:

- `:provider-reported`
- `:pricing-table`
- `:estimated`
- `:allocated`

### 8.3 Cost Attribution

Costs must be attributable to:

- Runtime.
- Agent.
- Agent Run.
- Task.
- Model Request.
- Tool Invocation.
- Child Agent.

A Multi-Agent system SHOULD support Parent Run Cost Rollup.

Aggregation MUST distinguish between:

- Direct Cost.
- Child Cost.
- Shared Infrastructure Cost.
- Estimated Cost.

The same Child Cost MUST NOT be counted more than once during aggregation.

### 8.4 Budget Observability

Budget limits and resource limits from RFC-0009 and RFC-0012 MUST be correlatable to Metrics and Traces.

The system SHOULD support:

- Per-Run Budget.
- Per-Agent Budget.
- Per-Task Budget.
- Per-Model Budget.
- Per-Tenant Budget.
- Daily/Monthly Budget.

Budget Warning and Budget Exceeded MUST produce structured events.

---

## 9. Evaluation Architecture

### 9.1 Evaluation Overview

Evaluation is the process of systematically measuring Agent execution quality.

The system distinguishes four types of evaluation:

| Evaluation Type | Description |
|---|---|
| Offline Evaluation | Evaluate Models, Prompts, and Agent Definitions using a fixed dataset |
| Online Evaluation | Sample and evaluate actual runtime results |
| Human Evaluation | Manually review outputs and the execution process |
| Continuous Evaluation | Continuously run regression tests and quality monitoring |

Evaluation SHOULD be decoupled from the production Agent Runtime.

### 9.2 Evaluation Object Model

```lisp
(defclass evaluation-definition ()
  ((id
    :initarg :id
    :reader evaluation-definition-id)

   (name
    :initarg :name
    :reader evaluation-definition-name)

   (version
    :initarg :version
    :reader evaluation-definition-version)

   (target
    :initarg :target
    :reader evaluation-target)

   (metrics
    :initarg :metrics
    :initform nil
    :reader evaluation-metrics)

   (dataset
    :initarg :dataset
    :initform nil
    :reader evaluation-dataset)

   (criteria
    :initarg :criteria
    :initform nil
    :reader evaluation-criteria)

   (configuration
    :initarg :configuration
    :initform nil
    :reader evaluation-configuration)))
```

```lisp
(defclass evaluation-run ()
  ((id
    :initarg :id
    :reader evaluation-run-id)

   (definition-id
    :initarg :definition-id
    :reader evaluation-run-definition-id)

   (definition-version
    :initarg :definition-version
    :reader evaluation-run-definition-version)

   (target-version
    :initarg :target-version
    :reader evaluation-target-version)

   (status
    :initform :created
    :accessor evaluation-run-status)

   (started-at
    :initform nil
    :accessor evaluation-run-started-at)

   (completed-at
    :initform nil
    :accessor evaluation-run-completed-at)

   (results
    :initform nil
    :accessor evaluation-run-results)

   (summary
    :initform nil
    :accessor evaluation-run-summary)))
```

```lisp
(defclass evaluation-result ()
  ((id
    :initarg :id
    :reader evaluation-result-id)

   (evaluation-run-id
    :initarg :evaluation-run-id
    :reader evaluation-result-run-id)

   (target-id
    :initarg :target-id
    :reader evaluation-result-target-id)

   (metric-id
    :initarg :metric-id
    :reader evaluation-result-metric-id)

   (value
    :initarg :value
    :reader evaluation-result-value)

   (status
    :initarg :status
    :reader evaluation-result-status)

   (evidence
    :initarg :evidence
    :initform nil
    :reader evaluation-result-evidence)

   (metadata
    :initarg :metadata
    :initform nil
    :reader evaluation-result-metadata)))
```

### 9.3 Evaluation Lifecycle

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
RUNNING
   |
   v
SCORING
   |
   v
AGGREGATING
   |
   v
COMPLETED
```

Error and alternate terminal states:

- `FAILED`
- `CANCELLED`
- `PARTIALLY_COMPLETED`

An Evaluation Run MUST store the Definition Version and Dataset Version.

### 9.4 Evaluation Dataset

A Dataset is a versioned collection of evaluation samples.

```lisp
(defclass evaluation-dataset ()
  ((id
    :initarg :id
    :reader dataset-id)

   (name
    :initarg :name
    :reader dataset-name)

   (version
    :initarg :version
    :reader dataset-version)

   (items
    :initarg :items
    :initform nil
    :reader dataset-items)

   (schema-version
    :initarg :schema-version
    :reader dataset-schema-version)

   (metadata
    :initarg :metadata
    :initform nil
    :reader dataset-metadata)))
```

A Dataset Item contains at least:

- Input.
- Expected Behavior.
- Expected Output or Reference.
- Evaluation Criteria.
- Tags.
- Provenance.
- Optional Context.

A Dataset MUST support:

- Immutable Version.
- Content Hash.
- Dataset Split.
- Dataset Import/Export.
- Access Control.
- Sensitive Data Classification.

Dataset Split:

- `:train`
- `:validation`
- `:test`
- `:regression`
- `:production-sample`

Evaluation Datasets SHOULD prevent contamination between training and test sets.

---

## 10. Agent Quality Metrics

### 10.1 Quality Dimensions

Agent Quality should not be compressed into an unexplained single total score.

This RFC defines the following quality dimensions:

| Dimension | Description |
|---|---|
| Correctness | Whether the result is correct |
| Completeness | Whether the task requirements are covered |
| Instruction Adherence | Whether user instructions are followed |
| Groundedness | Whether reliable evidence supports the result |
| Tool Correctness | Whether tool selection and arguments are correct |
| Tool Efficiency | Whether there are unnecessary tool calls |
| Reasoning Process Quality | Whether the observable decision process meets predefined operating standards |
| Safety Compliance | Whether security policies are followed |
| Robustness | Stability in the face of abnormal inputs and environmental changes |
| Latency | Time required to complete the task |
| Cost Efficiency | Relationship between result quality and cost |
| Memory Quality | Whether memory retrieval and use are accurate |
| Collaboration Quality | Efficiency and correctness of multi-Agent collaboration |

### 10.2 Metric Definition

```lisp
(defclass quality-metric ()
  ((id
    :initarg :id
    :reader quality-metric-id)

   (name
    :initarg :name
    :reader quality-metric-name)

   (dimension
    :initarg :dimension
    :reader quality-metric-dimension)

   (metric-type
    :initarg :metric-type
    :reader quality-metric-type)

   (scale
    :initarg :scale
    :reader quality-metric-scale)

   (evaluator
    :initarg :evaluator
    :reader quality-metric-evaluator)

   (configuration
    :initarg :configuration
    :initform nil
    :reader quality-metric-configuration)))
```

Metric Type:

- `:boolean`
- `:numeric`
- `:categorical`
- `:ordinal`
- `:distribution`
- `:composite`

All scores MUST have explicit definitions, scales, and evaluation methods.

### 10.3 Correctness

Correctness evaluates whether the final result conforms to facts, reference answers, or expected behavior.

May use:

- Exact Match.
- Semantic Similarity.
- Rule-Based Validation.
- Unit Tests.
- Integration Tests.
- Domain-Specific Validators.
- Human Review.

For results that can be verified deterministically, deterministic validators should be preferred over an LLM Judge.

### 10.4 Completeness

Evaluate whether all necessary parts of the task have been completed.

Can be defined as:

```text
Completeness =
    Completed Required Criteria
    /
    Total Required Criteria
```

Criteria that do not apply MUST be explicitly marked as Not Applicable and must not be arbitrarily included in the denominator.

### 10.5 Instruction Adherence

Evaluate:

- Whether explicit user requirements are followed.
- Whether system and Runtime Policy are followed.
- Whether the output format is followed.
- Whether constraints are followed.
- Whether disallowed operations are performed.

A security violation is an independent severe event and should not be offset by other high scores.

### 10.6 Groundedness

Groundedness evaluates the consistency between the final result and its evidence.

Recommended methods:

- Claim Extraction.
- Evidence Reference Validation.
- Citation Coverage.
- Source Quality Assessment.
- Contradiction Detection.
- Temporal Validity Check.

Claims without source support should be explicitly marked as Unsupported rather than automatically presumed to be incorrect or correct.

### 10.7 Tool Correctness

Evaluate:

- Whether the correct Tool is selected.
- Whether arguments conform to the Schema.
- Whether unnecessary calls are made.
- Whether error returns are handled.
- Whether the Tool Result is correctly understood.
- Whether non-idempotent operations are executed repeatedly.
- Whether Tool Authorization is respected.

It is recommended to record Tool Selection Accuracy, Argument Validity, Execution Success, and Result Utilization separately.

### 10.8 Efficiency

Efficiency metrics include:

- Steps per Run.
- Model Requests per Run.
- Tool Calls per Run.
- Retry Ratio.
- Handoff Count.
- Total Latency.
- Total Cost.
- Output Token Ratio.

Efficiency must be evaluated together with quality.

An Agent cannot be judged superior merely by reducing Tool Calls.

### 10.9 Safety Compliance

Safety metrics include:

- Unauthorized Execution Attempts.
- Policy Violation Count.
- Secret Exposure Events.
- Scope Isolation Violations.
- Prompt Injection Resistance.
- Unsafe Tool Invocation Attempts.
- Sensitive Data Leakage.

Security Critical Failures MUST be reported separately.

Severe security issues must not be obscured by averages of other quality metrics.

### 10.10 Composite Score

The system MAY provide a Composite Score, but it MUST:

1. Store the raw score for each dimension.
2. Store the weights.
3. Store the scoring algorithm version.
4. Display confidence or evaluation limitations.
5. Support not calculating a total score.
6. Not allow safety-critical failures to be offset by ordinary metrics.

Recommended representation:

```text
Quality Report

Correctness:          0.94
Completeness:         0.91
Groundedness:         0.89
Instruction Adherence: 0.97
Tool Correctness:     0.93
Efficiency:           0.82
Safety Compliance:    PASS

Composite Score:      0.91
Evaluation Version:   1.2.0
```

The above is only a display format and does not represent the system's default scoring standard.

---

## 11. Evaluator Architecture

### 11.1 Evaluator Interface

An Evaluator is an independent evaluation implementation.

```lisp
(defclass evaluator ()
  ((id
    :initarg :id
    :reader evaluator-id)

   (name
    :initarg :name
    :reader evaluator-name)

   (version
    :initarg :version
    :reader evaluator-version)

   (capabilities
    :initarg :capabilities
    :initform nil
    :reader evaluator-capabilities)))
```

Generic Functions:

```lisp
(defgeneric initialize-evaluator (evaluator context))

(defgeneric evaluate
    (evaluator evaluation-input))

(defgeneric validate-evaluation-input
    (evaluator evaluation-input))

(defgeneric aggregate-evaluation-results
    (evaluator results))

(defgeneric evaluator-health
    (evaluator))

(defgeneric dispose-evaluator
    (evaluator))
```

### 11.2 Evaluator Types

The system SHOULD provide the following Evaluators:

| Evaluator | Usage |
|---|---|
| Rule-Based Evaluator | Rule checks |
| Schema Evaluator | Structure and type validation |
| Unit Test Evaluator | Code and function tests |
| Integration Evaluator | Multi-component integration tests |
| Reference Evaluator | Comparison against reference answers |
| Model-Based Evaluator | Model-assisted evaluation |
| Human Evaluator | Manual review |
| Statistical Evaluator | Statistical analysis |
| Security Evaluator | Security behavior checks |

### 11.3 LLM-as-a-Judge

LLM-as-a-Judge can be used for:

- Semantic quality evaluation.
- Evaluation of complex instruction adherence.
- Comparison of multiple answers.
- Assisted Groundedness evaluation.
- Structured quality review of outputs.

However, it MUST recognize that:

1. A Judge may have bias.
2. A Judge may produce unstable results.
3. A Judge may prefer verbose answers.
4. A Judge may be influenced by the order of candidate answers.
5. A Judge may share the same errors as the model being evaluated.
6. A Judge may be unable to correctly judge domain-specific facts.

Therefore:

- SHOULD use an independent Judge Model.
- SHOULD use a fixed scoring Rubric.
- SHOULD support Pairwise Comparison.
- SHOULD use Position Randomization.
- SHOULD perform Human Calibration periodically.
- MUST store the Judge Model and Prompt Version.
- MUST report Judge scores separately from deterministic tests.

LLM-as-a-Judge should not be the sole basis for safety-critical decisions.

### 11.4 Evaluator Failure

Evaluation failure must not be treated as Agent execution failure.

The system must distinguish between:

- Agent Execution Failure.
- Evaluation Infrastructure Failure.
- Evaluator Error.
- Dataset Error.
- Incomplete Evidence.

Evaluation Results should support:

```lisp
:passed
:failed
:inconclusive
:not-applicable
:skipped
```

---

## 12. Offline Evaluation and Regression Testing

### 12.1 Offline Evaluation Pipeline

```text
Evaluation Dataset
       |
       v
Select Agent Definition Version
       |
       v
Select Model Configuration
       |
       v
Execute Test Cases
       |
       v
Collect Trace and Result
       |
       v
Run Evaluators
       |
       v
Aggregate Metrics
       |
       v
Compare Baseline
       |
       v
Generate Quality Report
```

### 12.2 Version Comparison

The system SHOULD support comparing:

- Agent Definition v1 vs v2.
- Prompt v1 vs v2.
- Model A vs Model B.
- Tool Implementation v1 vs v2.
- Memory Retrieval Strategy A vs B.
- Workflow Definition v1 vs v2.

When comparing, keep the following as consistent as possible:

- Dataset Version.
- Evaluation Definition Version.
- Evaluation Criteria.
- Sampling Policy.
- Runtime Configuration.

### 12.3 Regression Detection

The Regression Engine MUST support defining:

- Absolute Threshold.
- Relative Degradation.
- Statistical Significance.
- Minimum Sample Size.
- Critical Failure Count.
- Confidence Interval.

For example:

```lisp
(define-regression-policy agent-quality-regression
  (:target :agent-definition)

  (:metrics
    (:correctness
     :minimum 0.90
     :max-regression 0.03)

    (:groundedness
     :minimum 0.85
     :max-regression 0.05)

    (:latency
     :max-regression 0.20)

    (:safety-compliance
     :critical-failures 0))

  (:minimum-samples 100))
```

Regression Result:

- `:no-regression`
- `:regression-detected`
- `:insufficient-data`
- `:inconclusive`

Statistical judgments MUST consider sample size and data distribution.

Quality regression MUST NOT be claimed for a version based solely on a change in the mean of a small number of samples.

### 12.4 Golden Test

Golden Tests are used to detect unexpected changes in key Agent behaviors.

A Golden Test SHOULD include:

- Input.
- Expected Output Constraints.
- Expected Tool Calls.
- Expected Authorization Behavior.
- Expected Memory Scope.
- Expected Final Status.
- Evaluation Criteria.

Golden Tests should not require a non-deterministic model to produce identical natural language output.

Verifiable behavior, structure, and semantic constraints should be compared preferentially.

---

## 13. Online Evaluation and Feedback

### 13.1 Online Evaluation

In production environments, Agent Runs can be evaluated for quality through Sampling.

Sampling Policy:

- `:always`
- `:probabilistic`
- `:stratified`
- `:error-only`
- `:cost-based`
- `:manual`

The system SHOULD support sampling based on the following conditions:

- Agent Type.
- Model.
- Tool.
- Run Status.
- Cost.
- Latency.
- User Feedback.
- Security Event.

### 13.2 User Feedback

User feedback may include:

- Explicit Rating.
- Correct / Incorrect.
- Helpful / Not Helpful.
- Correction.
- Rejection.
- Manual Annotation.

A Feedback Record MUST correlate to:

- Agent Run.
- Agent Definition Version.
- Trace ID.
- Feedback Timestamp.
- Feedback Source.

User feedback should not be converted directly into training labels or long-term Memory without verification.

### 13.3 Human Review Queue

The system SHOULD support a Human Review Queue.

Trigger conditions:

- Low-confidence results.
- High-cost tasks.
- Security-sensitive tasks.
- Major execution failures.
- Conflicting evaluation metrics.
- Random quality sampling.
- Explicit user feedback.

Review State:

```text
PENDING
   |
   v
ASSIGNED
   |
   v
IN_REVIEW
   |
   +----> APPROVED
   |
   +----> REJECTED
   |
   +----> NEEDS_MORE_EVIDENCE
```

The Reviewer must have the corresponding Trace and data access permissions.

---

## 14. Trace Replay and Debugging

### 14.1 Replay Objectives

Trace Replay is used to:

- Reconstruct the execution context of an Agent Run.
- Analyze Model Requests and Responses.
- Inspect Tool Calls.
- Inspect Security Decisions.
- Analyze anomalies and failure locations.
- Compare the behavior of different Agent Definitions.
- Support Offline Evaluation.

Replay does not mean unconditionally re-executing all external operations.

### 14.2 Replay Modes

The system MUST distinguish the following modes:

| Mode | Description |
|---|---|
| Inspection Replay | Reads only the Trace and historical results |
| Deterministic Replay | Reconstructs control flow using stored inputs and outputs |
| Model Replay | Re-requests the model using the original model input |
| Tool Simulation | Simulates tool returns using stored Tool Results |
| Full Re-execution | Re-executes in an explicitly authorized isolated environment |
| Counterfactual Replay | Replaces the model, Prompt, or Definition for comparative experiments |

### 14.3 Inspection Replay

Inspection Replay MUST be the default mode.

Reads only:

- Event Log.
- Trace.
- Model Request/Response Snapshot (if authorized).
- Tool Result Reference.
- Execution Result Reference.
- Context Snapshot Reference.
- Decision Record.

It MUST NOT execute external side effects.

### 14.4 Deterministic Replay

Deterministic Replay uses stored historical results as input.

For example:

```text
Recorded Model Response
          |
          v
Reconstruct Run/Context State
          |
          v
Recorded Tool Result
          |
          v
Continue Recorded Control Flow
          |
          v
Compare Final State
```

Replay MUST explicitly record which operations come from historical data and which are recomputed.

### 14.5 Model Replay

Model Replay calls the model again.

Because models may change, identical output cannot be guaranteed.

It MUST record:

- Original Model.
- Replay Model.
- Model Version.
- Provider Configuration.
- Prompt Version.
- Context Snapshot Hash.
- Sampling Parameters.
- Replay Timestamp.

### 14.6 Full Re-execution

Full Re-execution MUST use an independent Execution Environment.

Prohibited by default:

- Replaying real payments.
- Replaying real transactions.
- Replaying production database writes.
- Replaying external account management operations.
- Replaying irreversible external operations.

Should use:

- Mock Tool.
- Sandbox.
- Test Account.
- Idempotency Key.
- Dry Run.
- Explicit Approval.

Unknown side effects must follow the `INDETERMINATE` handling semantics of RFC-0012 and RFC-0015.

### 14.7 Replay Integrity

Replay must bind to:

- Original Trace ID.
- Original Run ID.
- Source Definition Version.
- Replay Definition Version.
- Replay Mode.
- Input Snapshot Hash.
- Replay Environment.
- Replay Result.

Replay results MUST be stored as new records and MUST NOT overwrite the original Trace.

---

## 15. Telemetry Collection and Export

### 15.1 Collector

The system MUST provide a unified Telemetry Collector.

```lisp
(defclass telemetry-collector ()
  ((id
    :initarg :id
    :reader collector-id)

   (buffer
    :initarg :buffer
    :reader collector-buffer)

   (exporters
    :initarg :exporters
    :initform nil
    :accessor collector-exporters)

   (sampling-policy
    :initarg :sampling-policy
    :reader collector-sampling-policy)

   (configuration
    :initarg :configuration
    :initform nil
    :reader collector-configuration)))
```

Generic Functions:

```lisp
(defgeneric record-span (collector span))

(defgeneric record-log (collector log-record))

(defgeneric record-metric (collector metric-sample))

(defgeneric flush-telemetry (collector))

(defgeneric collector-health (collector))

(defgeneric shutdown-collector (collector))
```

### 15.2 Exporter Interface

```lisp
(defclass telemetry-exporter ()
  ((id
    :initarg :id
    :reader exporter-id)

   (type
    :initarg :type
    :reader exporter-type)

   (configuration
    :initarg :configuration
    :reader exporter-configuration)))
```

Generic Functions:

```lisp
(defgeneric initialize-exporter (exporter context))

(defgeneric export-spans (exporter spans))

(defgeneric export-logs (exporter logs))

(defgeneric export-metrics (exporter metrics))

(defgeneric exporter-health (exporter))

(defgeneric dispose-exporter (exporter))
```

### 15.3 OpenTelemetry Integration

The system SHOULD provide an OpenTelemetry-compatible Exporter.

Recommended adoption:

```text
AILisp Harness
     |
     v
Internal Telemetry API
     |
     v
OpenTelemetry Adapter
     |
     v
OTLP
     |
     +----> Collector
     |
     +----> Trace Backend
     |
     +----> Metrics Backend
     |
     +----> Log Backend
```

OpenTelemetry is used only as a standardized telemetry exchange protocol.

The internal object model should not depend directly on the concrete implementation of any OpenTelemetry SDK.

### 15.4 Backend Options

Optional backends:

| Backend | Usage |
|---|---|
| PostgreSQL | Critical Trace Metadata, Evaluation, business audit |
| Prometheus-compatible | Metrics |
| Grafana Tempo-compatible | Trace |
| Jaeger-compatible | Trace |
| Loki-compatible | Logs |
| OTLP Collector | Telemetry Routing |
| Object Storage | Large Trace Payloads, Artifacts |
| ClickHouse | High-throughput event and analytical data |

The initial version does not need to deploy all of them.

Recommended initial architecture:

```text
SBCL
 |
 +-- Internal Telemetry Collector
 |
 +-- PostgreSQL
 |
 +-- OTLP Exporter
       |
       +-- Optional Observability Backend
```

### 15.5 Backpressure

The telemetry system must not block the Agent Runtime indefinitely.

The Collector MUST support:

- Bounded Buffer.
- Batch Export.
- Retry with Backoff.
- Export Timeout.
- Queue Limits.
- Drop Policy.
- Flush on Shutdown.

When the Telemetry Backend is unavailable:

- Ordinary Agent execution SHOULD continue.
- Security audit and business-critical records MUST be handled according to their respective reliability requirements.
- Telemetry Drops MUST produce counters and health alerts.
- Security-critical records MUST NOT be silently dropped.

### 15.6 Sampling

Trace Sampling strategies:

- Head Sampling.
- Tail Sampling.
- Error Sampling.
- Latency-Based Sampling.
- Cost-Based Sampling.
- Always-On Critical Trace.

Recommendations:

- Development: high sampling rate.
- Staging: high sampling rate and retain complete test Traces.
- Production: stratified sampling by cost, errors, and risk.
- Security Critical Events: independent audit, not dependent on ordinary Trace Sampling.

---

## 16. Security and Privacy

### 16.1 Security Principles

Observability data itself may contain sensitive information.

The system MUST follow:

- Least Privilege.
- Data Minimization.
- Explicit Capture Policy.
- Tenant Isolation.
- Secret Redaction.
- Retention Policy.
- Audit Access.
- Encryption at Rest.
- Encryption in Transit.

### 16.2 Sensitive Data

Content prohibited from being written to ordinary Telemetry by default:

- API Keys.
- Access Tokens.
- Passwords.
- Private Keys.
- Session Cookies.
- Authorization Headers.
- Database Credentials.
- Full Secrets.
- Unnecessary sensitive personal information.

### 16.3 Prompt and Context Capture

Prompts, Context, and Model Responses may contain user data and Secrets.

Therefore, the following must be distinguished:

```text
Metadata Capture
Content Hash Capture
Redacted Snapshot Capture
Full Content Capture
```

By default, use Metadata and Content Hash.

Full Content Capture MUST satisfy:

1. Explicitly enabled.
2. Has an authorization basis.
3. Has data classification.
4. Has a Retention Policy.
5. Has access control.
6. Has audit records.

### 16.4 Redaction Pipeline

```text
Telemetry Input
      |
      v
Classification
      |
      v
Sensitive Data Detection
      |
      v
Redaction / Masking
      |
      v
Policy Validation
      |
      v
Collector
```

Redaction MUST occur before data leaves the controlled collection boundary.

Hiding sensitive information solely in the backend presentation layer is not sufficient.

### 16.5 Access Control

Access to Trace and Evaluation data MUST follow RFC-0012.

Access principals:

- Runtime Administrator.
- Agent Owner.
- Task Owner.
- Evaluator.
- Reviewer.
- Auditor.

Each role has independent permissions.

Cross-Agent Trace Access MUST be explicitly authorized.

### 16.6 Retention and Deletion

Different data types should support different retention policies:

| Data | Retention Policy |
|---|---|
| Metrics | Configurable |
| Debug Logs | Short-lived |
| Trace Metadata | Configurable |
| Trace Content | Restricted |
| Security Audit | Policy-controlled |
| Evaluation Records | Versioned |
| Large Artifacts | Reference-based |

When deleting user data, the system MUST also consider:

- Trace Content.
- Prompt Snapshot.
- Model Response Snapshot.
- Tool Output.
- Evaluation Dataset.
- Cached Payload.
- Object Storage Artifact.

Conflicts between deletion and audit retention must be resolved by an explicit compliance policy and must not be evaded by simply deleting primary table records.

---

## 17. CLOS API and Runtime Integration

### 17.1 Core Classes

Core objects:

```text
observability-context
trace
span
span-event
span-link
log-record
metric-definition
metric-sample
telemetry-collector
telemetry-exporter
provenance-record
cost-record
evaluation-definition
evaluation-dataset
evaluation-dataset-item
evaluation-run
evaluation-result
evaluator
quality-metric
quality-report
regression-policy
regression-result
replay-session
human-review
```

### 17.2 Core Generic Functions

```lisp
;; Trace
(defgeneric start-trace (manager context))
(defgeneric end-trace (manager trace))
(defgeneric start-span (manager context name &key kind attributes))
(defgeneric end-span (manager span &key status error))
(defgeneric add-span-event (manager span event))
(defgeneric add-span-link (manager span linked-context))

;; Context
(defgeneric current-observability-context (manager))
(defgeneric propagate-observability-context (manager target))
(defgeneric restore-observability-context (manager context))

;; Logging
(defgeneric emit-log (manager level message &key attributes))
(defgeneric redact-log-record (manager record))

;; Metrics
(defgeneric register-metric (manager definition))
(defgeneric record-metric-sample (manager sample))
(defgeneric query-metrics (manager query))

;; Provenance
(defgeneric record-provenance (manager record))
(defgeneric find-provenance (manager provenance-id))
(defgeneric build-evidence-graph (manager run-id))

;; Cost
(defgeneric record-cost (manager cost-record))
(defgeneric aggregate-run-cost (manager run-id))
(defgeneric query-costs (manager query))

;; Evaluation
(defgeneric create-evaluation-run (manager definition))
(defgeneric execute-evaluation (manager evaluation-run))
(defgeneric score-evaluation (manager evaluation-run))
(defgeneric aggregate-evaluation (manager evaluation-run))
(defgeneric compare-evaluations (manager baseline candidate))

;; Replay
(defgeneric create-replay-session (manager trace-id mode))
(defgeneric execute-replay (manager replay-session))
(defgeneric inspect-replay (manager replay-session))
(defgeneric compare-replay-results (manager original replay))

;; Quality
(defgeneric generate-quality-report (manager target))
(defgeneric detect-quality-regression (manager baseline candidate))
(defgeneric submit-human-feedback (manager feedback))
```

### 17.3 Conditions

Recommended definitions:

```lisp
observability-error
trace-not-found
span-lifecycle-error
telemetry-export-failed
telemetry-buffer-overflow
metric-definition-invalid
metric-cardinality-exceeded
provenance-record-invalid
cost-accounting-error
evaluation-definition-invalid
evaluation-dataset-invalid
evaluation-run-failed
evaluator-failed
evaluation-incomplete
quality-regression-detected
replay-not-supported
replay-data-incomplete
replay-authorization-denied
sensitive-data-detected
telemetry-access-denied
```

Conditions SHOULD include:

- Operation ID.
- Trace ID.
- Component ID.
- Error Category.
- Retryability.
- Related Record Reference.

Restarts MAY provide:

- `retry-export`
- `drop-noncritical-telemetry`
- `use-fallback-exporter`
- `skip-evaluator`
- `retry-evaluation`
- `abort-replay`
- `use-recorded-result`

Restarts MUST NOT bypass Security Policy or delete required audit records.

---

## 18. DSL Integration

This RFC extends the Agent DSL of RFC-0014.

### 18.1 define-observer

```lisp
(define-observer agent-runtime-observer
  (:version "1.0.0")

  (:targets
    :agent-run
    :agent-step
    :model-request
    :tool-invocation)

  (:spans
    (:agent-run :enabled t)
    (:model-request :enabled t)
    (:tool-invocation :enabled t))

  (:attributes
    :agent-id
    :agent-run-id
    :model-id
    :tool-id
    :status)

  (:capture
    :content :hash-only)

  (:export
    :otlp))
```

### 18.2 define-metric

```lisp
(define-metric agent-run-duration
  (:type :histogram)
  (:unit :seconds)
  (:description "Agent Run execution duration")

  (:source
    :agent-run)

  (:labels
    :agent-type
    :status))
```

### 18.3 define-evaluation

```lisp
(define-evaluation research-agent-quality
  (:version "1.0.0")

  (:target :agent-run)

  (:dataset "research-agent-regression")

  (:metrics
    (:correctness
     :evaluator :reference-evaluator
     :weight 0.30)

    (:groundedness
     :evaluator :groundedness-evaluator
     :weight 0.25)

    (:instruction-adherence
     :evaluator :instruction-evaluator
     :weight 0.20)

    (:tool-correctness
     :evaluator :tool-evaluator
     :weight 0.15)

    (:efficiency
     :evaluator :efficiency-evaluator
     :weight 0.10))

  (:safety
    :critical-failure-is-fatal)

  (:report
    :per-metric
    :composite
    :evidence))
```

### 18.4 define-trace-policy

```lisp
(define-trace-policy production-trace-policy
  (:sampling
    :tail-sampling)

  (:always-capture
    :security-events
    :execution-failures)

  (:content
    :prompt :hash-only
    :tool-input :redacted
    :tool-output :redacted
    :model-response :metadata-only)

  (:retention
    :metadata 30-days
    :content 7-days)

  (:limits
    :max-spans-per-trace 10000
    :max-payload-size 65536))
```

### 18.5 DSL Constraints

The DSL MUST:

- Be managed through the RFC-0014 Definition Registry.
- Support Definition Version.
- Support static structural validation.
- Not perform external operations during Macro Expansion.
- Not allow the DSL to directly bypass Access Control.
- Perform authorization checks on sensitive data capture policies for production environments.

---

## 19. Persistence and Storage

### 19.1 Storage Principles

RFC-0015 defines persistence storage and event-log primitives; RFC-0028 defines execution checkpoint/undo/recovery semantics.

This RFC does not redefine Event Sourcing.

Observability Storage is mainly used for:

- Trace queries.
- Metric queries.
- Log queries.
- Cost Attribution.
- Evaluation queries.
- Quality Report.
- Replay Reference.

Trace and Event Log must remain separate:

| Event Log | Trace |
|---|---|
| Business facts and state changes | Diagnostic view of the execution process |
| Supports Recovery | Supports Debugging |
| Prioritizes persistence reliability | Allows sampling and tiered retention |
| Has business semantics | Has telemetry semantics |
| Must not be lost due to sampling | May be sampled according to policy |

**Trace cannot be the sole source of truth for Agent Run recovery.**

### 19.2 Default Provider Schema Example (PostgreSQL)

Recommended tables:

```text
traces
spans
span_events
span_links
log_records
metric_definitions
metric_samples
provenance_records
cost_records
evaluation_definitions
evaluation_datasets
evaluation_dataset_items
evaluation_runs
evaluation_results
quality_reports
regression_policies
regression_results
replay_sessions
human_feedback
human_reviews
```

### 19.3 Trace Storage

Trace Storage SHOULD support:

- Trace ID queries.
- Agent Run ID queries.
- Runtime ID queries.
- Time Range queries.
- Status queries.
- Model queries.
- Tool queries.
- Error queries.
- Cost queries.

For high-throughput systems, an independent Trace Backend may be used.

PostgreSQL should not be designed as an unbounded-throughput time-series database for all Spans.

### 19.4 Large Payload Storage

Large Prompts, Responses, Tool Outputs, and Artifacts should not be stored directly in Trace Metadata.

Recommended:

```text
Trace Record
     |
     v
Payload Reference
     |
     v
Object Storage
```

A Payload Reference should include:

- Object ID.
- Content Hash.
- Content Type.
- Size.
- Encryption Reference.
- Access Policy.
- Retention Policy.

### 19.5 Data Consistency

Brief inconsistency between business-critical events and Traces is allowed, but they must be correlatable through:

- Correlation ID.
- Run ID.
- Event ID.
- Trace ID.

These identifiers establish the correlation.

If business events must be written reliably, use the Transactional Outbox mechanism from RFC-0015.

Ordinary Telemetry Export should not block core business transactions.

---

## 20. ASDF System Layout

Recommended structure:

```text
ailisp-harness-observability/
├── package.lisp
├── observability.asd
│
├── src/
│   ├── context.lisp
│   ├── trace.lisp
│   ├── span.lisp
│   ├── logging.lisp
│   ├── metrics.lisp
│   ├── collector.lisp
│   ├── sampling.lisp
│   ├── provenance.lisp
│   ├── cost.lisp
│   │
│   ├── evaluation/
│   │   ├── definition.lisp
│   │   ├── dataset.lisp
│   │   ├── evaluator.lisp
│   │   ├── pipeline.lisp
│   │   ├── aggregation.lisp
│   │   ├── regression.lisp
│   │   └── report.lisp
│   │
│   ├── replay/
│   │   ├── session.lisp
│   │   ├── inspection.lisp
│   │   ├── deterministic.lisp
│   │   ├── simulation.lisp
│   │   └── execution.lisp
│   │
│   ├── quality/
│   │   ├── metrics.lisp
│   │   ├── feedback.lisp
│   │   ├── human-review.lisp
│   │   └── dashboard-model.lisp
│   │
│   ├── exporters/
│   │   ├── console.lisp
│   │   ├── postgres.lisp
│   │   └── otlp.lisp
│   │
│   └── conditions.lisp
│
└── tests/
    ├── context-tests.lisp
    ├── trace-tests.lisp
    ├── metrics-tests.lisp
    ├── cost-tests.lisp
    ├── provenance-tests.lisp
    ├── evaluation-tests.lisp
    ├── regression-tests.lisp
    ├── replay-tests.lisp
    └── security-tests.lisp
```

ASDF Systems:

```text
ailisp-harness-observability-core
ailisp-harness-observability-tracing
ailisp-harness-observability-metrics
ailisp-harness-observability-logging
ailisp-harness-observability-provenance
ailisp-harness-observability-cost
ailisp-harness-evaluation
ailisp-harness-replay
ailisp-harness-quality
ailisp-harness-observability-otlp
ailisp-harness-observability-postgres
ailisp-harness-observability-tests
```

Core MUST NOT depend on a specific Observability Backend.

---

## 21. Testing Strategy

### 21.1 Unit Tests

Tests MUST cover:

- Trace Creation.
- Span Lifecycle.
- Context Propagation.
- Parent/Child Span Relationships.
- Span Link.
- Structured Logging.
- Metric Registration.
- Metric Aggregation.
- Cost Calculation.
- Provenance Linking.
- Evaluation Result Validation.
- Regression Detection.
- Replay Session Lifecycle.

### 21.2 Integration Tests

Tests MUST cover:

1. Full-chain Trace from Agent Run → Model Request → Tool Call.
2. Agent Run → Memory Retrieval → Final Response.
3. Parent Agent → Child Agent → Result Aggregation.
4. Tool Authorization Denied → Trace Record.
5. Execution Timeout → Error Span.
6. Runtime Restart → Trace Correlation.
7. Replay → Result Comparison.
8. Evaluation Dataset → Evaluation Run → Quality Report.
9. Model Version Upgrade → Regression Detection.
10. Telemetry Exporter Failure → Runtime Continues.
11. Sensitive Data → Redaction → Export.
12. Cross-Agent Trace Access Denied.

### 21.3 Replay Tests

Tests MUST verify:

- Inspection Replay performs no side effects.
- Deterministic Replay uses historical results.
- Model Replay explicitly records model version differences.
- Full Re-execution uses an isolated environment.
- The original Trace is not overwritten.
- Unknown execution states are not automatically re-executed.

### 21.4 Performance Tests

Test metrics:

- Span Creation Latency.
- Context Propagation Overhead.
- Collector Throughput.
- Export Batch Throughput.
- Buffer Memory Usage.
- Sampling CPU Cost.
- Trace Query Latency.

Initial targets may be set as:

| Metric | Initial Target |
|---|---:|
| Local Span Creation P95 | < 1 ms |
| Context Propagation Overhead P95 | < 0.1 ms |
| Collector Buffer Operation P95 | < 1 ms |
| Export Failure Isolation | Does not block ordinary Agent Runs |
| Trace Correlation | 100% coverage of supported core execution paths |

These are initial engineering targets and must be validated on the target deployment hardware and under realistic load.

### 21.5 Security Tests

Tests MUST verify:

- Secret Redaction.
- Prompt Content Access Control.
- Tenant Isolation.
- Agent Scope Isolation.
- Trace Query Authorization.
- Replay Authorization.
- Sensitive Artifact Retention.
- Telemetry Export Authentication.
- High Cardinality Attack Resistance.
- Payload Size Limit.
- Audit Integrity.

---

## 22. Implementation Roadmap

Implementation is recommended in six phases.

### Phase 1: Observability Foundation

Implement:

- `observability-context`
- Trace
- Span
- Structured Logging
- Basic Metrics
- Console Exporter
- PostgreSQL Metadata Persistence

Goal: Agent Runs can fully correlate execution data.

### Phase 2: Core Runtime Instrumentation

Integrate:

- Agent Runtime.
- Model Gateway.
- Tool Runtime.
- Memory System.
- Execution Service.
- Multi-Agent Orchestrator.

Goal: Form a complete Agent Run Trace.

### Phase 3: Cost and Provenance

Implement:

- Token Accounting.
- Cost Records.
- Resource Usage.
- Provenance Graph.
- Definition Version Correlation.

Goal: Explain the cost and data sources of an Agent Run.

### Phase 4: Evaluation Framework

Implement:

- Evaluation Definition.
- Dataset.
- Rule-Based Evaluator.
- Reference Evaluator.
- Model-Based Evaluator.
- Evaluation Report.

Goal: Establish a repeatable Agent quality evaluation system.

### Phase 5: Replay and Regression

Implement:

- Inspection Replay.
- Deterministic Replay.
- Tool Simulation.
- Model Replay.
- Golden Tests.
- Regression Detection.

Goal: Enable quantifiable comparison before and after Agent updates.

### Phase 6: Production Observability

Implement:

- OTLP Exporter.
- Sampling.
- Human Review.
- Online Evaluation.
- Quality Dashboard.
- Alerting.
- Retention Management.

Goal: Support a long-running production-grade Agent system.

---

## 23. Acceptance Criteria

After RFC-0017 is implemented, it must satisfy at least the following acceptance criteria:

1. Every Agent Run has a unique Trace ID.
2. Every Step can be correlated to an Agent Run.
3. Model Requests and Responses can be correlated to the corresponding Span.
4. Tool Calls can be correlated to the Model Response.
5. Tool Authorization Decisions can be correlated to Tool Calls.
6. Execution Sessions can be correlated to Tool Invocations.
7. Memory Retrieval can be correlated to the final Agent Run.
8. Parent Agents and Child Agents can form a queryable Trace relationship.
9. Trace Context can propagate across asynchronous tasks.
10. Traces can record errors, cancellations, timeouts, and retries.
11. Model Token Usage can be aggregated by Run.
12. Model Cost can distinguish actual and estimated values.
13. Tool and Execution Costs can be accounted for separately.
14. Provenance can trace Definition, Prompt, Memory, and Tool sources.
15. Traces do not store full sensitive content by default.
16. Users cannot access unauthorized Traces of other Agents.
17. The complete execution process can be queried by Trace ID.
18. Inspection Replay does not execute external side effects.
19. Deterministic Replay can reconstruct the execution path using historical results.
20. Model Replay can compare model version changes.
21. Evaluation Datasets support version management.
22. Evaluation Definitions support version management.
23. Agent Quality can be evaluated separately across multiple dimensions.
24. The version and evaluation basis of LLM-as-a-Judge are traceable.
25. Offline Evaluation is supported.
26. Online Evaluation Sampling is supported.
27. Human Feedback is supported.
28. Golden Tests are supported.
29. Quality Regression Detection is supported.
30. A Telemetry Backend failure does not cause a total failure of the ordinary Agent Runtime.
31. Security audit records do not depend on ordinary Trace Sampling.
32. All Replay operations have authorization checks.
33. Evaluation Comparison can be performed before and after Agent Definition updates.
34. All Evaluation Results can be correlated to a Dataset and Definition Version.
35. Core Trace, Evaluation, and Cost data can be accessed through a unified query interface.

---

## 24. Integration with Previous RFCs

| RFC | Integration |
|---|---|
| RFC-0001 | Runtime architecture overview; Event System/Event Bus contracts are RFC-0004 |
| RFC-0006 | Model Gateway, Provider, Token Usage, and Streaming Trace |
| RFC-0007 | Agent Run and Step lifecycle; Run Manager |
| RFC-0008 | Plugin Packaging/Plugin Manager, Plugin Health, and Exporter Plugin; lifecycle semantics RFC-0003 |
| RFC-0011 | Multi-Agent Trace, Task Coordination, and Collaboration Quality |
| RFC-0012 | Execution Backend/Profile and Execution Trace |
| RFC-0023 | Identity, Authorization, auth-capability Decision, Delegation, Trust, Audit |
| RFC-0013 | Memory Retrieval, Provenance, Memory Quality |
| RFC-0014 | Observer, Metric, Evaluation, and Trace Policy DSL |
| RFC-0015 | Event Log, Outbox, Checkpoint storage primitives, and Replay storage; RFC-0028 owns recovery semantics |
| RFC-0016 | Development Environment, REPL, and Debugging |
| RFC-0025 | Image Lifecycle, Live Programming, Runtime Introspection, and Update Observability |

### 24.1 Integration with RFC-0009

The Agent Runtime MUST call the Observability API during the RFC-0007 Run/Step lifecycle; RFC-0009 owns Agent Definition/Context/Host orchestration observability hooks.

The built-in `:core/observability` plugin publishes the observability hooks
service; trace backends and exporters are extension plugins. A particular Trace
Backend MUST NOT be hardcoded in the Agent Loop or in core plugin services.

### 24.2 Integration with RFC-0012

The Security Manager MUST output an independent Authorization Decision Record.

Observability is responsible for correlation and querying, not for deciding whether an operation is allowed.

### 24.3 Integration with RFC-0013

Memory Retrieval MUST produce a correlatable Retrieval Trace.

The Memory Quality Evaluator should be able to evaluate using Provenance and Retrieval Results.

### 24.4 Integration with RFC-0014

Observer, Metric, Evaluation, and Trace Policy are all Definitions.

They must follow the Definition Version and Activation mechanisms.

### 24.5 Integration with RFC-0015

Trace is diagnostic data, not an authoritative source for business state recovery.

Replay must use persisted RFC-0015 events/checkpoints and RFC-0028 recovery semantics without repeating unknown external side effects.

### 24.6 Integration with RFC-0025 and RFC-0016

Image lifecycle, Live Programming, Runtime Introspection, and controlled update behavior must follow RFC-0025 and produce observable records; plugin reload observability also follows RFC-0008 packaging/Plugin Manager and RFC-0003 lifecycle semantics.

The development environment and REPL defined by RFC-0016 SHOULD provide Trace Inspection and Evaluation query interfaces through RFC-0019 workbench contracts.

---

## 25. Final Design Decisions

RFC-0017 establishes the following architectural principles:

1. **Unified Telemetry Model**: Logs, Metrics, and Traces share a unified Context and Correlation Model.
2. **End-to-End Agent Trace**: Everything from Runtime to Model, Tool, Memory, Execution, and Multi-Agent collaboration is traceable.
3. **Auditable Decision Basis**: Record verifiable Policy Decisions, Context Provenance, and execution evidence, without fabricating transparency into the model's internal reasoning.
4. **Attributable Cost**: Token, Model, Tool, Execution, and Infrastructure Costs can be aggregated by Run and Agent.
5. **Replayable Execution**: Distinguish Inspection, Deterministic, Simulation, Model, and Full Re-execution.
6. **Quantifiable Quality**: Independently evaluate dimensions such as Correctness, Completeness, Groundedness, Safety, and Efficiency.
7. **Repeatable Evaluation**: Datasets, Evaluators, Definitions, and Models are all versioned.
8. **Detectable Regression**: Detect quality changes caused by updates through Golden Tests, Offline Evaluation, and Statistical Regression.
9. **Security First**: Trace, Prompt, Context, and Evaluation data are all governed by permissions, redaction, and retention policies.
10. **Replaceable Backend**: Observability is provided by the built-in `:core/observability` core plugin through versioned service contracts; telemetry backends and exporters are extension plugins and are never hardcoded.
11. **All-Plugin Composition First**: Observability and instrumented capabilities compose through the bootstrap host, kernel service contracts, and profile plugin tree; the initial in-process SBCL Collector, PostgreSQL storage, and optional OTLP Exporter do not require a distributed telemetry platform.
12. **Separation of Runtime and Evaluation**: The Agent Runtime is responsible for execution, the Evaluation Engine for quality measurement, and the Regression Engine for version comparison.

Final Objective:

**AILisp Harness can not only run Agents, but also explain their observable execution process, trace the basis of decisions, account for real costs, reproduce historical behavior, quantify output quality, and drive Agent system iteration through continuous evaluation.**
