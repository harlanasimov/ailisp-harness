# RFC-0027: RLM and Recursive Inference Runtime

| Field | Value |
| --- | --- |
| RFC | 0027 |
| Title | RLM and Recursive Inference Runtime |
| Status | Proposed |
| Implementation | Planned |
| Category | Recursive Inference Runtime |
| Version | 1.0.0 |
| Depends On | RFC-0002, RFC-0003, RFC-0004, RFC-0006, RFC-0007, RFC-0009, RFC-0010, RFC-0012, RFC-0023, RFC-0024 |
| Related RFCs | RFC-0013, RFC-0015, RFC-0026, RFC-0028 |
| Project | AILisp Harness |

---

## 1. Abstract

This RFC defines the Recursive Inference Runtime (RIR) for AILisp Harness, providing a foundation for Recursive Language Model (RLM) execution.

RLM enables an inference process to inspect, decompose, transform, and recursively process large or complex inputs through programmable environments and nested model calls.

Instead of requiring a single model invocation to process an entire context, RLM treats context as an external computational environment that can be explored and manipulated through controlled operations.

The runtime MUST support:

- Recursive inference and nested model invocations.
- Programmable context inspection and transformation.
- Dynamic decomposition of complex inference tasks.
- Intermediate result management.
- Bounded execution and resource accounting.
- Integration with Agent Runs, Tools, and Governance.

**RLM is an inference capability, not a Memory or Knowledge Management system.**

## 2. Design Principles

1. **Context as Environment:** Large inputs SHOULD be represented as accessible computational resources rather than automatically placed into model context.
2. **Recursive Decomposition:** An inference process MAY create smaller inference tasks to process selected portions of its input.
3. **Programmable Execution:** Common Lisp provides the orchestration environment for context inspection, transformation, and recursive execution.
4. **Bounded Recursion:** Every recursive operation MUST have explicit depth, resource, and execution limits.
5. **Model Independence:** The runtime MUST support different models and inference providers.
6. **Result Composition:** Intermediate results MUST be explicitly collected, evaluated, and composed.
7. **Governed Execution:** Model calls, tool calls, and dynamic code execution MUST follow runtime authorization policies.

## 3. Core Domain Model

| Entity | Responsibility |
|---|---|
| Inference | One logical inference operation. |
| Inference Context | The input and contextual resources available to an Inference. |
| Context Environment | A programmable interface for inspecting and manipulating context. |
| Inference Node | One inference step within a recursive execution tree. |
| Child Inference | A nested inference delegated by a parent node. |
| Inference Result | The output of an inference node. |
| Inference Budget | Resource and execution limits for an inference hierarchy. |
| Inference Trace | The execution history and parent-child relationships. |

An Inference MAY contain multiple Inference Nodes.

Each Inference Node MUST have:

- A unique identifier.
- A parent identifier, if nested.
- A model and inference configuration.
- An input reference.
- An execution Context and Scope.
- A resource budget.
- A lifecycle state.
- A result or failure record.

## 4. Recursive Inference Architecture

The Recursive Inference Runtime SHOULD consist of the following components:

| Component | Responsibility |
|---|---|
| Inference Manager | Creates and manages inference operations. |
| Context Environment | Exposes input data and programmable context operations. |
| Recursive Executor | Executes inference nodes and manages recursive delegation. |
| Model Adapter | Provides provider-independent model invocation. |
| Result Manager | Collects and composes intermediate results. |
| Budget Manager | Enforces recursion and resource limits. |
| Inference Scheduler | Controls execution order and concurrency. |
| Trace Manager | Records inference hierarchy and execution history. |

These components MAY be implemented as independent plugins.

The Kernel MUST provide only the underlying execution, Context, Scope, Effect, and lifecycle mechanisms.

## 5. Context Environment

The Context Environment is the central abstraction of RLM.

It exposes large or structured inputs through programmable operations without requiring the entire input to be included in every model invocation.

The environment SHOULD support:

- Context inspection and metadata retrieval.
- Selective reading and extraction.
- Search and filtering.
- Chunking and segmentation.
- Transformation and aggregation.
- Intermediate variable storage.
- Reference-based access to external resources.

Context resources MUST have explicit ownership, access permissions, and lifecycle rules.

The Context Environment MUST distinguish between:

- **Input Data:** Original information supplied to the inference.
- **Derived Data:** Intermediate representations and transformations.
- **Working State:** Temporary variables and execution state.
- **Inference Results:** Outputs produced by inference nodes.

The Context Environment is not a replacement for RFC-0013 Memory Architecture or RFC-0010 Artifact Management.

## 6. Recursive Execution Model

The Recursive Executor MUST support hierarchical inference.

A typical execution follows:

1. Initialize the Inference and Context Environment.
2. Invoke the root model with the task and available environment operations.
3. Interpret the model's response.
4. Execute permitted environment operations.
5. Create child inferences when additional reasoning or processing is required.
6. Collect and evaluate child results.
7. Continue, revise, or terminate recursive execution.
8. Compose and return the final result.

A child inference MAY create additional child inferences, subject to inherited execution policies and budgets.

The runtime MUST support different execution strategies:

- Sequential recursion.
- Parallel recursive delegation.
- Conditional recursion.
- Iterative refinement.
- Hierarchical aggregation.

The exact inference algorithm MUST remain replaceable.

## 7. Inference Lifecycle

Each Inference MUST follow a managed lifecycle:

`Created → Initialized → Running ↔ Waiting → Aggregating → Completed`

Additional terminal states:

- Failed
- Cancelled
- Timed Out
- Budget Exhausted

Requirements:

- Parent and child lifecycle states MUST remain independently observable.
- Parent cancellation MUST propagate to active descendants by default.
- Child failure MUST be represented explicitly and MUST NOT silently become a successful result.
- Completed results MUST remain distinguishable from partial results.
- A terminal Inference MUST NOT be resumed as a new execution; a new Inference MUST be created.

## 8. Budget and Resource Management

Recursive inference MUST be bounded.

The Budget Manager SHOULD enforce:

| Budget | Purpose |
|---|---|
| Maximum Depth | Limits recursive nesting. |
| Maximum Nodes | Limits total inference nodes. |
| Model Call Limit | Limits model invocations. |
| Token Budget | Limits total token consumption. |
| Time Budget | Limits execution duration. |
| Concurrency Limit | Limits simultaneous child inferences. |
| Context Budget | Limits context operations and data access. |
| Tool Budget | Limits external tool execution. |

Child inferences MUST inherit restrictions from their parent.

A child MAY receive a smaller allocated budget but MUST NOT independently increase the overall execution budget.

Budget exhaustion MUST trigger a defined termination or graceful degradation policy.

## 9. Result Aggregation

The Result Manager MUST support collecting results from recursive inference nodes.

It SHOULD provide:

- Structured result references.
- Parent-child result association.
- Result validation.
- Duplicate and conflict detection.
- Partial result handling.
- Summarization and aggregation.
- Final output composition.

Intermediate results SHOULD remain accessible until the owning Inference is finalized or its retention policy expires.

The runtime MUST preserve provenance so that final outputs can be traced to their contributing inference nodes and source inputs.

## 10. Execution Isolation and Governance

RLM execution MUST integrate with RFC-0023, RFC-0024, RFC-0003, RFC-0012, and RFC-0030; any Definition/plugin/evaluation change that requires dynamic modification MUST use the governed RFC-0025/RFC-0026 change paths when enabled.

Requirements:

1. Recursive model calls MUST use authorized Model Adapters.
2. Context operations MUST enforce resource-level access control.
3. Tool execution MUST pass through the Effect and governance pipeline.
4. Dynamic Lisp evaluation MUST execute only behind RFC-0012/RFC-0030 isolation/authorization boundaries; changing Definitions or plugins MUST follow RFC-0025/RFC-0026 governed change paths.
5. Child inferences MUST inherit applicable identity, trust, and policy constraints.
6. Recursive execution MUST NOT bypass approval requirements through delegation.
7. Untrusted code MUST execute within appropriate OS-level isolation.
8. Sensitive context data MUST NOT be exposed to unauthorized child inferences.

## 11. Observability and Traceability

The runtime MUST expose an inference execution tree.

Each trace SHOULD record:

- Inference and parent identifiers.
- Model and provider information.
- Input and context references.
- Context operations.
- Child inference creation.
- Model invocation metadata.
- Budget consumption.
- Result references.
- Errors, cancellation, and termination reasons.

The Trace Manager SHOULD support inspecting individual nodes and reconstructing the overall inference hierarchy.

Sensitive prompts, inputs, and outputs MUST follow applicable data retention and access policies.

## 12. Common Lisp API Requirements

AILisp Harness SHOULD expose a Lisp-native API for recursive inference.

Conceptual interfaces:

```lisp
(define-inference ...)
(define-inference-strategy ...)
(create-inference ...)
(start-inference ...)
(create-child-inference ...)
(invoke-model ...)
(context-read ...)
(context-search ...)
(context-transform ...)
(context-store ...)
(collect-inference-results ...)
(aggregate-inference-results ...)
(get-inference ...)
(inference-status ...)
(inference-trace ...)
(cancel-inference ...)
```

These interfaces describe architectural capabilities, not mandatory function signatures.

Inference strategies SHOULD be replaceable through Lisp functions, generic interfaces, or plugins.

## 13. Acceptance Criteria

An implementation conforms to this RFC when:

1. Large inputs can be accessed through a programmable Context Environment.
2. Inference operations can create and manage nested child inferences.
3. Recursive execution supports sequential and parallel delegation.
4. Resource budgets are enforced across the entire inference hierarchy.
5. Child execution inherits applicable security and governance constraints.
6. Intermediate results can be collected and composed.
7. Execution trees and resource consumption are observable.
8. Model providers and recursive inference strategies are replaceable.
9. RLM execution remains independent of the Kernel and Memory subsystem.

## 14. Relationship to Other RFCs

- **RFC-0013:** Defines persistent Memory and Knowledge Management.
- **RFC-0002:** Defines the Minimal Kernel and Runtime Architecture.
- **RFC-0003:** Defines Plugin Lifecycle, Context, Scope, and Effects.
- **RFC-0004:** Defines Service Registry and Event System.
- **RFC-0007:** Defines Agent Execution Runtime and Run Lifecycle.
- **RFC-0010:** Defines Session, Workspace, Task, and Artifact.
- **RFC-0026:** Defines Self-Modification, Code Validation, and Change Recovery (Related; any self-modification path is opt-in and governed).

An Agent Run MAY invoke one or more Inferences. An Inference MAY contain recursive child inferences, but MUST remain an independent execution domain with its own lifecycle and budgets.

## 15. Final Principles

AILisp Harness SHOULD treat recursive inference as a programmable AI runtime capability rather than a fixed Agent Loop implementation.

Common Lisp provides the control environment; models provide inference capabilities; the Context Environment provides access to large inputs; and the Recursive Executor coordinates decomposition and result composition.

**RLM turns context processing into bounded, recursive computation within a governed Lisp runtime.**
