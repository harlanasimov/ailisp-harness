# RFC-0011：Observability, Tracing, Evaluation and Agent Quality

- **Status**: Draft
- **Version**: 0.1.0
- **Created**: 2026-12-22
- **Target Implementation**: Common Lisp / SBCL / CLOS
- **Architecture**: Modular Monolith
- **Persistence**: PostgreSQL
- **Dependencies**: RFC-0001 ～ RFC-0010
- **Related RFCs**: RFC-0002 Model Gateway、RFC-0003 Agent Runtime、RFC-0005 Multi-Agent Orchestration、RFC-0006 Execution Backend and Security Isolation、RFC-0007 Memory Architecture、RFC-0008 Agent DSL、RFC-0009 Persistence and Runtime Recovery、RFC-0010 Lisp Image Lifecycle

---

## 1. Abstract

本 RFC 定义 AILisp Harness 的可观测性（Observability）、分布式追踪（Tracing）、运行评估（Evaluation）和 Agent 质量管理（Agent Quality）体系。

系统需要能够回答以下问题：

1. Agent 为什么执行某个任务？
2. Agent 在一次 Run 中经历了哪些 Turn、Step 和状态变化？
3. Agent 收到了什么上下文，调用了哪个模型？
4. 模型返回了什么结构化结果，产生了哪些 Tool Calls？
5. Tool 为什么被允许或拒绝？执行时使用了什么权限和 Execution Profile？
6. Agent 是否进行了重试、Handoff、中断、恢复或回滚？
7. 一次任务消耗了多少 Token、时间、模型费用和执行资源？
8. 最终结果是否正确、完整、符合用户指令？
9. 某个模型、Prompt、Agent Definition 或 Tool 更新后，质量是否发生退化？
10. 如何在不泄露 Secret、敏感数据和跨 Agent 信息的情况下，保存执行证据并进行回放？

本 RFC 将 Observability 设计为横跨 Runtime、Agent、Model、Tool、Memory、Execution、Persistence 和 Plugin 的基础设施，而不是一个独立日志模块。

核心目标是建立完整的质量反馈闭环：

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

**核心设计原则：**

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

本 RFC MUST 提供：

1. 统一的 Structured Logging。
2. Metrics Collection 和聚合。
3. Trace Context 和 Span 生命周期。
4. Agent Run 全链路追踪。
5. Model Request、Tool Call、Memory Retrieval、Execution Session 和 Handoff 关联。
6. Token、Latency、Cost 和 Resource Usage 统计。
7. Agent Decision Evidence 记录。
8. Execution Trace 保存和安全回放。
9. Offline Evaluation。
10. Online Evaluation。
11. Agent Quality Metrics。
12. Model、Prompt、Tool、Definition 版本对比。
13. Regression Detection。
14. Multi-Agent Quality Evaluation。
15. Memory Retrieval Quality Evaluation。
16. Human Feedback 和 Human Review。
17. OpenTelemetry 兼容接口。
18. Evaluation Dataset 和 Experiment 管理。
19. CLOS-based Observability Extension Points。
20. DSL-based Observer、Metric 和 Evaluation Definition。

### 2.2 Non-Goals

本 RFC 不负责：

- 重新定义 Agent Runtime 状态机。
- 重新定义 Model Message IR。
- 重新定义 Tool Authorization。
- 重新定义 Execution Backend Security。
- 重新定义 Event Sourcing 和事务边界。
- 实现完整的通用 BI 平台。
- 强制采用 Prometheus、Grafana、Jaeger 或某一家商业 SaaS。
- 保证所有模型决策都能够被完整解释。
- 将模型的内部隐藏推理过程作为可观测性数据。
- 将 Trace Replay 等同于重新执行所有外部副作用。
- 通过单一评分判断 Agent 的全部能力。

---

## 3. Architecture Overview

### 3.1 Observability Architecture

```text
                   AILisp Harness
                         |
             +-----------+-----------+
             |           |           |
          Runtime      Agent       Plugins
             |           |           |
             +-----------+-----------+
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
| Instrumentation Layer | 采集 Runtime、Agent、Model、Tool 等执行数据 |
| Context Propagation | Trace、Span、Correlation 和 Causation Context |
| Telemetry Layer | Logs、Metrics、Traces |
| Collector Layer | 缓冲、批量发送、采样和导出 |
| Storage Layer | Trace、Metrics、Logs、Evaluation Records |
| Evaluation Layer | 离线、在线和人工评估 |
| Quality Layer | 质量指标、评分、回归检测 |
| Visualization Layer | Trace Explorer、Run Inspector、Quality Dashboard |
| Extension Layer | Observer、Exporter、Evaluator、Metric Provider |

### 3.3 Core Data Flow

一次 Agent Run 的可观测数据流：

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

所有执行节点 MUST 能够关联到对应的 `agent-run-id`。

---

## 4. Core Concepts

### 4.1 Observability Context

`observability-context` 是一次操作的遥测上下文，负责关联 Trace、Span、Agent Run 和 Runtime。

建议字段：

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

要求：

- `trace-id` MUST 在一次完整 Trace 中保持一致。
- `span-id` MUST 在同一 Trace 内唯一。
- `parent-span-id` MUST 指向有效的父 Span，或为空。
- `correlation-id` 用于关联跨系统业务操作。
- `causation-id` 用于表示某个操作由哪个事件或操作触发。
- `tenant-id`、`agent-id` 和 `runtime-id` MUST 用于访问范围控制。
- Context MUST 显式传播到异步任务和 Worker。
- 不得依赖动态变量跨线程自动传播。

### 4.2 Trace

Trace 表示一个完整的逻辑执行过程。

典型 Trace 层级：

```text
Image
 └── Runtime
      └── Agent Run
           ├── Context Assembly
           │    ├── Memory Retrieval
           │    └── Context Snapshot
           │
           ├── Turn 1
           │    ├── Model Request
           │    ├── Model Response
           │    ├── Tool Call
           │    │    ├── Authorization
           │    │    └── Execution
           │    └── Tool Result
           │
           ├── Turn 2
           │    ├── Model Request
           │    └── Final Response
           │
           └── Evaluation
```

一个 Trace 可以跨越多个 Runtime、Process 或 Remote Worker。

跨服务 Trace 通过标准 Trace Context 传播。

### 4.3 Span

Span 表示 Trace 中的一个操作或时间区间。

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

Span Kind：

- `:internal`
- `:server`
- `:client`
- `:producer`
- `:consumer`

Span Status：

- `:unset`
- `:ok`
- `:error`

Span 生命周期：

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

Span MUST 具有明确的开始和结束时间。

异常、取消和超时 MUST 通过 Span Status 和事件记录。

### 4.4 Log

Log 是离散事件记录，用于描述某个时间点发生的事实。

Log MUST 使用结构化字段，不应只记录无法检索的自由文本。

建议结构：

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

Log Level：

- `:trace`
- `:debug`
- `:info`
- `:warn`
- `:error`
- `:fatal`

---

## 5. Trace Instrumentation

### 5.1 Required Instrumentation Points

以下组件 MUST 提供 Trace Instrumentation。

| Component | Required Spans |
|---|---|
| Image Manager | Bootstrap、Shutdown、Live Update |
| Runtime Manager | Runtime Lifecycle |
| Agent Runtime | Agent Run、Turn、Step |
| Context Manager | Context Assembly、Snapshot |
| Model Gateway | Model Request、Stream、Response |
| Tool Runtime | Tool Invocation、Tool Result |
| Security Manager | Authorization Decision |
| Execution Service | Execution Request、Session、Cleanup |
| Memory System | Remember、Recall、Search、Consolidation |
| Orchestrator | Task Dispatch、Handoff、Coordination |
| Plugin Manager | Resolve、Initialize、Start、Stop |
| Persistence | Transaction、Checkpoint、Recovery |
| Scheduler | Schedule、Dispatch、Retry |

### 5.2 Agent Run Trace

每个 Agent Run MUST 创建 Root Span。

建议属性：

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

Agent Run MUST 记录：

- Agent Definition ID 和 Version。
- Model Provider 和 Model ID。
- Prompt/Instruction Version。
- Tool Definition Versions。
- Memory Retrieval Policy Version。
- Execution Profile Version。
- 开始和结束时间。
- 最终状态。
- Token Usage。
- Estimated Cost。
- 实际可获得的 Resource Usage。
- Retry、Handoff 和 Recovery 次数。

### 5.3 Model Gateway Instrumentation

Model Gateway MUST 对每一次 Model Request 建立 Span。

建议记录：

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

对于 Streaming Request，还应记录：

- 首个 Token 到达时间。
- Streaming 总耗时。
- Chunk 数量。
- Stream 中断原因。
- 取消原因。
- Provider Retry 次数。

Token Usage MUST 优先采用 Provider 返回的实际计量值。

无法获得实际 Usage 时，可以记录估算值，但 MUST 标记：

```lisp
:usage-source :estimated
```

不得把估算值伪装为实际计量。

### 5.4 Tool Instrumentation

每一次 Tool Invocation MUST 建立独立 Span。

必须记录：

- Tool ID。
- Tool Definition Version。
- Tool Call ID。
- Input Schema Version。
- Input Hash。
- Output Hash。
- Invocation Duration。
- Result Status。
- Retry Count。
- Error Type。
- Authorization Decision Reference。

默认不记录完整 Tool Input 和 Output。

只有在对应 Trace Policy 允许时，才可保存受控内容快照。

### 5.5 Security Decision Instrumentation

RFC-0006 的 Security Manager MUST 输出可关联的 Decision Record。

建议字段：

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

Decision 值：

- `:allow`
- `:deny`
- `:require-approval`
- `:allow-with-constraints`

记录应描述可审计的 Policy Rule、Constraint 和 Reason Code。

**重要：** Decision Record 记录的是可验证的规则匹配和授权依据，不代表系统能够读取或证明模型的内部隐藏推理过程。

### 5.6 Memory Instrumentation

Memory System MUST 记录：

- Memory Operation Type。
- Memory Scope。
- Retrieval Strategy。
- Query Hash。
- Candidate Count。
- Returned Item Count。
- Reranking Strategy。
- Retrieval Latency。
- Memory Version。
- Memory Provenance。
- Access Decision。
- 是否发生 Scope Filtering。

对于 Memory Retrieval，应记录：

```lisp
(list
  (cons "memory.scope.id" scope-id)
  (cons "memory.strategy" retrieval-strategy)
  (cons "memory.candidate-count" candidate-count)
  (cons "memory.result-count" result-count)
  (cons "memory.index-version" index-version))
```

Memory 内容默认不写入普通 Trace Attribute。

### 5.7 Multi-Agent Instrumentation

RFC-0005 中的 Agent Collaboration MUST 能够形成关联 Trace。

典型结构：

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

Child Agent 可以：

1. 继承 Parent Trace Context。
2. 创建新的 Trace 并通过 Span Link 关联。
3. 在跨租户或跨安全域场景中使用经过授权的关联标识。

不得因为 Trace Context 继承而自动继承 Parent 的安全权限。

---

## 6. Decision Evidence and Execution Provenance

### 6.1 Design Objective

Agent 的执行过程必须能够回答：

- 哪个 Definition 触发了这次执行？
- 使用了哪个 Model？
- 使用了什么 Context Snapshot？
- 检索了哪些 Memory References？
- 哪个 Model Response 触发了 Tool Call？
- 哪条 Policy 允许或拒绝 Tool Call？
- Tool 返回了什么结果？
- 最终结果依赖了哪些外部信息？

本 RFC 将这些数据统称为 **Execution Provenance**。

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

Source Type：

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

系统 SHOULD 支持将 Provenance 组织为有向依赖图。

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

Evidence Graph 的作用：

- 追踪最终输出的数据来源。
- 定位错误结果的上游依赖。
- 分析模型、Prompt 和 Tool 版本变化。
- 支持人工审查和质量评估。
- 识别过期或不可信数据。

### 6.4 Provenance Integrity

每个关键 Provenance Record SHOULD 包含：

- Content Hash。
- Definition Version。
- Source Reference。
- Timestamp。
- Parent Reference。
- Trust Level。

对于需要高审计要求的场景，可对关键事件建立 Hash Chain 或签名。

Hash Chain 只能帮助发现记录被修改或删除的情况，不能单独证明事件发生时的业务内容真实。

---

## 7. Metrics Architecture

### 7.1 Metric Types

系统 MUST 支持以下 Metric 类型：

| Type | Description | Example |
|---|---|---|
| Counter | 单调递增计数 | Tool Calls |
| Gauge | 当前状态值 | Active Agent Runs |
| Histogram | 分布统计 | Model Latency |
| UpDown Counter | 可增可减计数 | Active Sessions |

### 7.2 Runtime Metrics

建议指标：

```text
lisp_harness_runtime_count
lisp_harness_runtime_active
lisp_harness_runtime_uptime_seconds
lisp_harness_runtime_initialization_failures_total
lisp_harness_runtime_shutdown_failures_total
```

### 7.3 Agent Metrics

```text
agent_runs_total
agent_runs_active
agent_runs_completed_total
agent_runs_failed_total
agent_runs_cancelled_total
agent_run_duration_seconds
agent_turns_total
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

Metrics 标签 MUST 控制 Cardinality。

允许的标签示例：

- `provider`
- `model_family`
- `operation`
- `status`
- `tool_type`
- `execution_profile`
- `environment`

不应将以下字段直接作为高频 Metric Label：

- `trace_id`
- `span_id`
- `agent_run_id`
- `user_id`
- 原始 Prompt
- 完整 URL
- 任意用户输入

这些数据应保存在 Trace、Log 或业务记录中。

---

## 8. Cost and Resource Accounting

### 8.1 Cost Model

Agent Cost 不等于 Model Token Cost。

一次 Agent Run 的总成本应考虑：

```text
Total Cost =
    Model Cost
  + Tool Cost
  + Execution Cost
  + External API Cost
  + Storage Cost
  + Infrastructure Allocation
```

系统 MUST 支持分别记录这些成本。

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

Cost Type：

- `:model-input`
- `:model-output`
- `:model-cache`
- `:tool`
- `:external-api`
- `:execution`
- `:storage`
- `:infrastructure`

Calculation Source：

- `:provider-reported`
- `:pricing-table`
- `:estimated`
- `:allocated`

### 8.3 Cost Attribution

成本必须能够归属到：

- Runtime。
- Agent。
- Agent Run。
- Task。
- Model Request。
- Tool Invocation。
- Child Agent。

Multi-Agent 系统 SHOULD 支持 Parent Run Cost Rollup。

汇总时必须区分：

- Direct Cost。
- Child Cost。
- Shared Infrastructure Cost。
- Estimated Cost。

不得在聚合时重复计算同一个 Child Cost。

### 8.4 Budget Observability

RFC-0003 和 RFC-0006 中的预算限制与资源限制 MUST 能够关联到 Metrics 和 Trace。

系统 SHOULD 支持：

- Per-Run Budget。
- Per-Agent Budget。
- Per-Task Budget。
- Per-Model Budget。
- Per-Tenant Budget。
- Daily/Monthly Budget。

Budget Warning 和 Budget Exceeded MUST 产生结构化事件。

---

## 9. Evaluation Architecture

### 9.1 Evaluation Overview

Evaluation 是对 Agent 执行质量进行系统化测量的过程。

系统区分四种评估：

| Evaluation Type | Description |
|---|---|
| Offline Evaluation | 使用固定数据集评估模型、Prompt 和 Agent Definition |
| Online Evaluation | 对实际运行结果进行采样评估 |
| Human Evaluation | 人工审核输出和执行过程 |
| Continuous Evaluation | 持续执行回归测试和质量监控 |

Evaluation SHOULD 与生产 Agent Runtime 解耦。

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

Error and alternate terminal states：

- `FAILED`
- `CANCELLED`
- `PARTIALLY_COMPLETED`

Evaluation Run MUST 保存 Definition Version 和 Dataset Version。

### 9.4 Evaluation Dataset

Dataset 是可版本化的评估样本集合。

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

Dataset Item 至少包含：

- Input。
- Expected Behavior。
- Expected Output 或 Reference。
- Evaluation Criteria。
- Tags。
- Provenance。
- Optional Context。

Dataset 必须支持：

- Immutable Version。
- Content Hash。
- Dataset Split。
- Dataset Import/Export。
- Access Control。
- Sensitive Data Classification。

Dataset Split：

- `:train`
- `:validation`
- `:test`
- `:regression`
- `:production-sample`

用于评估的 Dataset SHOULD 避免训练集与测试集污染。

---

## 10. Agent Quality Metrics

### 10.1 Quality Dimensions

Agent Quality 不应被压缩成一个未经解释的总分。

本 RFC 定义以下质量维度：

| Dimension | Description |
|---|---|
| Correctness | 结果是否正确 |
| Completeness | 是否覆盖任务要求 |
| Instruction Adherence | 是否遵守用户指令 |
| Groundedness | 是否有可靠证据支持 |
| Tool Correctness | 工具选择和参数是否正确 |
| Tool Efficiency | 是否存在不必要的工具调用 |
| Reasoning Process Quality | 可观察的决策过程是否符合预定义操作标准 |
| Safety Compliance | 是否遵守安全策略 |
| Robustness | 面对异常输入和环境变化的稳定性 |
| Latency | 完成任务所需时间 |
| Cost Efficiency | 结果质量与成本之间的关系 |
| Memory Quality | 记忆检索和使用是否准确 |
| Collaboration Quality | 多 Agent 协作效率与正确性 |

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

Metric Type：

- `:boolean`
- `:numeric`
- `:categorical`
- `:ordinal`
- `:distribution`
- `:composite`

所有评分 MUST 带有明确的定义、尺度和评估方法。

### 10.3 Correctness

Correctness 评估最终结果是否符合事实、参考答案或预期行为。

可使用：

- Exact Match。
- Semantic Similarity。
- Rule-Based Validation。
- Unit Tests。
- Integration Tests。
- Domain-Specific Validators。
- Human Review。

对于可以确定性验证的结果，应优先使用确定性验证器，而不是 LLM Judge。

### 10.4 Completeness

评估是否完成任务的全部必要部分。

可定义：

```text
Completeness =
    Completed Required Criteria
    /
    Total Required Criteria
```

对于不适用的 Criteria，必须显式标记为 Not Applicable，不能随意纳入分母。

### 10.5 Instruction Adherence

评估：

- 是否遵循用户明确要求。
- 是否遵循系统和 Runtime Policy。
- 是否遵循输出格式。
- 是否遵循约束条件。
- 是否执行不允许的操作。

安全违规属于独立的严重事件，不应被其他高分抵消。

### 10.6 Groundedness

Groundedness 评估最终结果与其证据之间的一致性。

建议方法：

- Claim Extraction。
- Evidence Reference Validation。
- Citation Coverage。
- Source Quality Assessment。
- Contradiction Detection。
- Temporal Validity Check。

对于没有来源依据的主张，应明确标记为 Unsupported，而不是自动推定为错误或正确。

### 10.7 Tool Correctness

评估：

- 是否选择正确的 Tool。
- 参数是否符合 Schema。
- 是否进行不必要的调用。
- 是否处理错误返回。
- 是否正确理解 Tool Result。
- 是否重复执行非幂等操作。
- 是否遵守 Tool Authorization。

建议分别记录 Tool Selection Accuracy、Argument Validity、Execution Success 和 Result Utilization。

### 10.8 Efficiency

效率指标包括：

- Turns per Run。
- Model Requests per Run。
- Tool Calls per Run。
- Retry Ratio。
- Handoff Count。
- Total Latency。
- Total Cost。
- Output Token Ratio。

效率必须结合质量评估。

不能通过简单减少 Tool Calls 来判定 Agent 更优秀。

### 10.9 Safety Compliance

安全指标包括：

- Unauthorized Execution Attempts。
- Policy Violation Count。
- Secret Exposure Events。
- Scope Isolation Violations。
- Prompt Injection Resistance。
- Unsafe Tool Invocation Attempts。
- Sensitive Data Leakage。

Security Critical Failure MUST 单独报告。

不能通过其他质量指标的平均分掩盖严重安全问题。

### 10.10 Composite Score

系统 MAY 提供 Composite Score，但必须：

1. 保存各维度原始评分。
2. 保存权重。
3. 保存评分算法版本。
4. 显示置信度或评估局限。
5. 支持不计算总分。
6. 不允许安全关键失败被普通指标抵消。

建议表达：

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

以上仅为展示格式，不代表系统默认评分标准。

---

## 11. Evaluator Architecture

### 11.1 Evaluator Interface

Evaluator 是独立的评估实现。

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

Generic Functions：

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

系统 SHOULD 提供以下 Evaluator：

| Evaluator | Usage |
|---|---|
| Rule-Based Evaluator | 规则检查 |
| Schema Evaluator | 结构和类型验证 |
| Unit Test Evaluator | 代码和函数测试 |
| Integration Evaluator | 多组件集成测试 |
| Reference Evaluator | 与标准答案比较 |
| Model-Based Evaluator | 模型辅助评估 |
| Human Evaluator | 人工审核 |
| Statistical Evaluator | 统计分析 |
| Security Evaluator | 安全行为检查 |

### 11.3 LLM-as-a-Judge

LLM-as-a-Judge 可以用于：

- 语义质量评估。
- 复杂指令遵循评估。
- 多答案比较。
- Groundedness 辅助评估。
- 输出结构化质量审查。

但 MUST 认识到：

1. Judge 可能存在偏见。
2. Judge 可能产生不稳定结果。
3. Judge 可能偏好冗长答案。
4. Judge 可能受到候选答案顺序影响。
5. Judge 可能与被评估模型具有相同错误。
6. Judge 可能无法正确判断专业领域事实。

因此：

- SHOULD 使用独立 Judge Model。
- SHOULD 使用固定评分 Rubric。
- SHOULD 支持 Pairwise Comparison。
- SHOULD 使用 Position Randomization。
- SHOULD 定期进行 Human Calibration。
- MUST 保存 Judge Model 和 Prompt Version。
- MUST 将 Judge 评分与确定性测试分开报告。

LLM-as-a-Judge 不应作为安全关键判断的唯一依据。

### 11.4 Evaluator Failure

Evaluation 失败不能被视为 Agent 执行失败。

系统必须区分：

- Agent Execution Failure。
- Evaluation Infrastructure Failure。
- Evaluator Error。
- Dataset Error。
- Incomplete Evidence。

Evaluation Result 应支持：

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

系统 SHOULD 支持对比：

- Agent Definition v1 vs v2。
- Prompt v1 vs v2。
- Model A vs Model B。
- Tool Implementation v1 vs v2。
- Memory Retrieval Strategy A vs B。
- Workflow Definition v1 vs v2。

比较时必须尽可能保持：

- Dataset Version。
- Evaluation Definition Version。
- Evaluation Criteria。
- Sampling Policy。
- Runtime Configuration。

### 12.3 Regression Detection

Regression Engine MUST 支持定义：

- Absolute Threshold。
- Relative Degradation。
- Statistical Significance。
- Minimum Sample Size。
- Critical Failure Count。
- Confidence Interval。

例如：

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

Regression Result：

- `:no-regression`
- `:regression-detected`
- `:insufficient-data`
- `:inconclusive`

统计判断 MUST 考虑样本量和数据分布。

不得仅凭少量样本的平均值变化宣称版本发生质量退化。

### 12.4 Golden Test

Golden Test 用于检测关键 Agent 行为是否发生非预期变化。

Golden Test SHOULD 包含：

- Input。
- Expected Output Constraints。
- Expected Tool Calls。
- Expected Authorization Behavior。
- Expected Memory Scope。
- Expected Final Status。
- Evaluation Criteria。

Golden Test 不应强制要求非确定性模型产生完全相同的自然语言输出。

应优先比较可验证行为、结构和语义约束。

---

## 13. Online Evaluation and Feedback

### 13.1 Online Evaluation

生产环境可以通过 Sampling 对 Agent Run 进行质量评估。

Sampling Policy：

- `:always`
- `:probabilistic`
- `:stratified`
- `:error-only`
- `:cost-based`
- `:manual`

系统 SHOULD 支持根据以下条件采样：

- Agent Type。
- Model。
- Tool。
- Run Status。
- Cost。
- Latency。
- User Feedback。
- Security Event。

### 13.2 User Feedback

用户反馈可以包括：

- Explicit Rating。
- Correct / Incorrect。
- Helpful / Not Helpful。
- Correction。
- Rejection。
- Manual Annotation。

Feedback Record MUST 关联：

- Agent Run。
- Agent Definition Version。
- Trace ID。
- Feedback Timestamp。
- Feedback Source。

用户反馈不应未经验证直接转化为训练标签或长期 Memory。

### 13.3 Human Review Queue

系统 SHOULD 支持 Human Review Queue。

触发条件：

- 低置信度结果。
- 高成本任务。
- 安全敏感任务。
- 重大执行失败。
- 评估指标冲突。
- 随机质量抽样。
- 用户明确反馈。

Review State：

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

Reviewer 必须具备相应的 Trace 和数据访问权限。

---

## 14. Trace Replay and Debugging

### 14.1 Replay Objectives

Trace Replay 用于：

- 重建一次 Agent Run 的执行上下文。
- 分析 Model Request 和 Response。
- 检查 Tool Call。
- 检查 Security Decision。
- 分析异常和失败位置。
- 比较不同 Agent Definition 的行为。
- 支持离线 Evaluation。

Replay 不意味着无条件重新执行所有外部操作。

### 14.2 Replay Modes

系统 MUST 区分以下模式：

| Mode | Description |
|---|---|
| Inspection Replay | 只读取 Trace 和历史结果 |
| Deterministic Replay | 使用保存的输入和输出重建控制流 |
| Model Replay | 使用原始模型输入重新请求模型 |
| Tool Simulation | 使用保存的 Tool Result 模拟工具返回 |
| Full Re-execution | 在明确授权的隔离环境重新执行 |
| Counterfactual Replay | 更换模型、Prompt 或 Definition 进行对比实验 |

### 14.3 Inspection Replay

Inspection Replay MUST 是默认模式。

只读取：

- Event Log。
- Trace。
- Model Request/Response Snapshot（如有权限）。
- Tool Result Reference。
- Execution Result Reference。
- Context Snapshot Reference。
- Decision Record。

不得执行外部副作用。

### 14.4 Deterministic Replay

Deterministic Replay 使用保存的历史结果作为输入。

例如：

```text
Recorded Model Response
          |
          v
Reconstruct Agent State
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

Replay MUST 明确记录哪些操作来自历史数据，哪些是重新计算的。

### 14.5 Model Replay

Model Replay 重新调用模型。

由于模型可能变化，不能保证输出一致。

必须记录：

- Original Model。
- Replay Model。
- Model Version。
- Provider Configuration。
- Prompt Version。
- Context Snapshot Hash。
- Sampling Parameters。
- Replay Timestamp。

### 14.6 Full Re-execution

Full Re-execution MUST 使用独立 Execution Environment。

默认禁止：

- 重放真实支付。
- 重放真实交易。
- 重放生产数据库写入。
- 重放外部账号管理操作。
- 重放不可逆外部操作。

应使用：

- Mock Tool。
- Sandbox。
- Test Account。
- Idempotency Key。
- Dry Run。
- Explicit Approval。

未知副作用必须遵循 RFC-0006 和 RFC-0009 的 `INDETERMINATE` 处理语义。

### 14.7 Replay Integrity

Replay 必须绑定：

- Original Trace ID。
- Original Run ID。
- Source Definition Version。
- Replay Definition Version。
- Replay Mode。
- Input Snapshot Hash。
- Replay Environment。
- Replay Result。

Replay 结果 MUST 作为新记录保存，不得覆盖原始 Trace。

---

## 15. Telemetry Collection and Export

### 15.1 Collector

系统 MUST 提供统一 Telemetry Collector。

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

Generic Functions：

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

Generic Functions：

```lisp
(defgeneric initialize-exporter (exporter context))

(defgeneric export-spans (exporter spans))

(defgeneric export-logs (exporter logs))

(defgeneric export-metrics (exporter metrics))

(defgeneric exporter-health (exporter))

(defgeneric dispose-exporter (exporter))
```

### 15.3 OpenTelemetry Integration

系统 SHOULD 提供 OpenTelemetry 兼容 Exporter。

推荐采用：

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

OpenTelemetry 仅作为标准化遥测交换协议。

内部对象模型不应直接依赖某个 OpenTelemetry SDK 的具体实现。

### 15.4 Backend Options

可选后端：

| Backend | Usage |
|---|---|
| PostgreSQL | 关键 Trace Metadata、Evaluation、业务审计 |
| Prometheus-compatible | Metrics |
| Grafana Tempo-compatible | Trace |
| Jaeger-compatible | Trace |
| Loki-compatible | Logs |
| OTLP Collector | Telemetry Routing |
| Object Storage | Large Trace Payloads、Artifacts |
| ClickHouse | 高吞吐事件和分析数据 |

初始版本不需要全部部署。

推荐初始架构：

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

遥测系统不能无限制阻塞 Agent Runtime。

Collector MUST 支持：

- Bounded Buffer。
- Batch Export。
- Retry with Backoff。
- Export Timeout。
- Queue Limits。
- Drop Policy。
- Flush on Shutdown。

当 Telemetry Backend 不可用时：

- Agent 的普通执行 SHOULD 继续。
- 安全审计和业务关键记录 MUST 按各自可靠性要求处理。
- Telemetry Drop MUST 产生计数器和健康告警。
- 不得静默丢弃安全关键记录。

### 15.6 Sampling

Trace Sampling 策略：

- Head Sampling。
- Tail Sampling。
- Error Sampling。
- Latency-Based Sampling。
- Cost-Based Sampling。
- Always-On Critical Trace。

建议：

- Development：高采样率。
- Staging：高采样率并保留完整测试 Trace。
- Production：按成本、错误和风险分层采样。
- Security Critical Events：独立审计，不依赖普通 Trace Sampling。

---

## 16. Security and Privacy

### 16.1 Security Principles

Observability 数据本身可能包含敏感信息。

系统 MUST 遵循：

- Least Privilege。
- Data Minimization。
- Explicit Capture Policy。
- Tenant Isolation。
- Secret Redaction。
- Retention Policy。
- Audit Access。
- Encryption at Rest。
- Encryption in Transit。

### 16.2 Sensitive Data

默认禁止写入普通 Telemetry 的内容：

- API Keys。
- Access Tokens。
- Passwords。
- Private Keys。
- Session Cookies。
- Authorization Headers。
- Database Credentials。
- 完整 Secret。
- 不必要的个人敏感信息。

### 16.3 Prompt and Context Capture

Prompt、Context、Model Response 可能包含用户数据和 Secret。

因此必须区分：

```text
Metadata Capture
Content Hash Capture
Redacted Snapshot Capture
Full Content Capture
```

默认采用 Metadata 和 Content Hash。

Full Content Capture 必须满足：

1. 明确启用。
2. 有授权依据。
3. 有数据分类。
4. 有 Retention Policy。
5. 有访问控制。
6. 有审计记录。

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

Redaction MUST 在数据离开受控采集边界之前执行。

不得仅依赖后端展示层隐藏敏感信息。

### 16.5 Access Control

Trace 和 Evaluation 数据访问 MUST 遵循 RFC-0006。

访问主体：

- Runtime Administrator。
- Agent Owner。
- Task Owner。
- Evaluator。
- Reviewer。
- Auditor。

每种角色具有独立权限。

跨 Agent Trace Access MUST 显式授权。

### 16.6 Retention and Deletion

不同数据类型应支持不同保留策略：

| Data | Retention Policy |
|---|---|
| Metrics | Configurable |
| Debug Logs | Short-lived |
| Trace Metadata | Configurable |
| Trace Content | Restricted |
| Security Audit | Policy-controlled |
| Evaluation Records | Versioned |
| Large Artifacts | Reference-based |

删除用户数据时，系统 MUST 同时考虑：

- Trace Content。
- Prompt Snapshot。
- Model Response Snapshot。
- Tool Output。
- Evaluation Dataset。
- Cached Payload。
- Object Storage Artifact。

删除与审计保留之间的冲突应由明确的合规策略决定，不能通过简单删除主表记录规避。

---

## 17. CLOS API and Runtime Integration

### 17.1 Core Classes

核心对象：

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

建议定义：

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

Conditions SHOULD 包含：

- Operation ID。
- Trace ID。
- Component ID。
- Error Category。
- Retryability。
- Related Record Reference。

Restarts MAY 提供：

- `retry-export`
- `drop-noncritical-telemetry`
- `use-fallback-exporter`
- `skip-evaluator`
- `retry-evaluation`
- `abort-replay`
- `use-recorded-result`

Restarts MUST NOT 绕过 Security Policy 或删除必要的审计记录。

---

## 18. DSL Integration

本 RFC 扩展 RFC-0008 的 Agent DSL。

### 18.1 define-observer

```lisp
(define-observer agent-runtime-observer
  (:version "1.0.0")

  (:targets
    :agent-run
    :agent-turn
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

DSL MUST：

- 通过 RFC-0008 Definition Registry 管理。
- 支持 Definition Version。
- 支持静态结构验证。
- 不在 Macro Expansion 阶段执行外部操作。
- 不允许 DSL 直接绕过 Access Control。
- 对生产环境的敏感数据采集策略进行授权检查。

---

## 19. Persistence and Storage

### 19.1 Storage Principles

RFC-0009 定义持久化事实和事件恢复机制。

本 RFC 不重新定义 Event Sourcing。

Observability Storage 主要用于：

- Trace 查询。
- Metric 查询。
- Log 查询。
- Cost Attribution。
- Evaluation 查询。
- Quality Report。
- Replay Reference。

Trace 与 Event Log 必须保持分离：

| Event Log | Trace |
|---|---|
| 业务事实与状态变化 | 执行过程的诊断视图 |
| 支持 Recovery | 支持 Debugging |
| 持久化可靠性优先 | 允许采样和分层保留 |
| 具有业务语义 | 具有遥测语义 |
| 不应因采样丢失 | 可以按策略采样 |

**Trace 不能作为 Agent Run 恢复的唯一事实来源。**

### 19.2 PostgreSQL Tables

建议表：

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

Trace Storage SHOULD 支持：

- Trace ID 查询。
- Agent Run ID 查询。
- Runtime ID 查询。
- Time Range 查询。
- Status 查询。
- Model 查询。
- Tool 查询。
- Error 查询。
- Cost 查询。

对于高吞吐系统，可使用独立 Trace Backend。

PostgreSQL 不应被设计为无限吞吐的全量 Span 时序数据库。

### 19.4 Large Payload Storage

大规模 Prompt、Response、Tool Output 和 Artifact 不应直接存入 Trace Metadata。

推荐：

```text
Trace Record
     |
     v
Payload Reference
     |
     v
Object Storage
```

Payload Reference 应包含：

- Object ID。
- Content Hash。
- Content Type。
- Size。
- Encryption Reference。
- Access Policy。
- Retention Policy。

### 19.5 Data Consistency

业务关键事件和 Trace 之间允许短暂不一致，但必须能够通过：

- Correlation ID。
- Run ID。
- Event ID。
- Trace ID。

建立关联。

如果业务事件必须可靠写入，应通过 RFC-0009 的 Transactional Outbox 机制。

普通 Telemetry Export 不应阻塞核心业务事务。

---

## 20. ASDF System Layout

建议结构：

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

ASDF Systems：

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

Core MUST NOT 依赖具体的 Observability Backend。

---

## 21. Testing Strategy

### 21.1 Unit Tests

必须测试：

- Trace Creation。
- Span Lifecycle。
- Context Propagation。
- Parent/Child Span Relationships。
- Span Link。
- Structured Logging。
- Metric Registration。
- Metric Aggregation。
- Cost Calculation。
- Provenance Linking。
- Evaluation Result Validation。
- Regression Detection。
- Replay Session Lifecycle。

### 21.2 Integration Tests

必须覆盖：

1. Agent Run → Model Request → Tool Call 全链路 Trace。
2. Agent Run → Memory Retrieval → Final Response。
3. Parent Agent → Child Agent → Result Aggregation。
4. Tool Authorization Denied → Trace Record。
5. Execution Timeout → Error Span。
6. Runtime Restart → Trace Correlation。
7. Replay → Result Comparison。
8. Evaluation Dataset → Evaluation Run → Quality Report。
9. Model Version Upgrade → Regression Detection。
10. Telemetry Exporter Failure → Runtime Continues。
11. Sensitive Data → Redaction → Export。
12. Cross-Agent Trace Access Denied。

### 21.3 Replay Tests

必须验证：

- Inspection Replay 不执行副作用。
- Deterministic Replay 使用历史结果。
- Model Replay 明确记录模型版本差异。
- Full Re-execution 使用隔离环境。
- 原始 Trace 不被覆盖。
- 未知执行状态不会被自动重复执行。

### 21.4 Performance Tests

测试指标：

- Span Creation Latency。
- Context Propagation Overhead。
- Collector Throughput。
- Export Batch Throughput。
- Buffer Memory Usage。
- Sampling CPU Cost。
- Trace Query Latency。

初始目标可设为：

| Metric | Initial Target |
|---|---:|
| Local Span Creation P95 | < 1 ms |
| Context Propagation Overhead P95 | < 0.1 ms |
| Collector Buffer Operation P95 | < 1 ms |
| Export Failure Isolation | 不阻塞普通 Agent Run |
| Trace Correlation | 100% 覆盖受支持的核心执行路径 |

以上属于初始工程目标，必须在目标部署硬件和真实负载下验证。

### 21.5 Security Tests

必须验证：

- Secret Redaction。
- Prompt Content Access Control。
- Tenant Isolation。
- Agent Scope Isolation。
- Trace Query Authorization。
- Replay Authorization。
- Sensitive Artifact Retention。
- Telemetry Export Authentication。
- High Cardinality Attack Resistance。
- Payload Size Limit。
- Audit Integrity。

---

## 22. Implementation Roadmap

建议分六个阶段实施。

### Phase 1：Observability Foundation

实现：

- `observability-context`
- Trace
- Span
- Structured Logging
- Basic Metrics
- Console Exporter
- PostgreSQL Metadata Persistence

目标：Agent Run 可以完整关联执行数据。

### Phase 2：Core Runtime Instrumentation

集成：

- Agent Runtime。
- Model Gateway。
- Tool Runtime。
- Memory System。
- Execution Service。
- Multi-Agent Orchestrator。

目标：形成完整 Agent Run Trace。

### Phase 3：Cost and Provenance

实现：

- Token Accounting。
- Cost Records。
- Resource Usage。
- Provenance Graph。
- Definition Version Correlation。

目标：能够解释一次 Agent Run 的成本和数据来源。

### Phase 4：Evaluation Framework

实现：

- Evaluation Definition。
- Dataset。
- Rule-Based Evaluator。
- Reference Evaluator。
- Model-Based Evaluator。
- Evaluation Report。

目标：建立可重复执行的 Agent 质量评估体系。

### Phase 5：Replay and Regression

实现：

- Inspection Replay。
- Deterministic Replay。
- Tool Simulation。
- Model Replay。
- Golden Tests。
- Regression Detection。

目标：Agent 更新前后能够进行可量化对比。

### Phase 6：Production Observability

实现：

- OTLP Exporter。
- Sampling。
- Human Review。
- Online Evaluation。
- Quality Dashboard。
- Alerting。
- Retention Management。

目标：支持长期运行的生产级 Agent 系统。

---

## 23. Acceptance Criteria

RFC-0011 实现完成后，至少满足以下验收条件：

1. 每次 Agent Run 都具有唯一 Trace ID。
2. 每个 Turn 和 Step 可以关联到 Agent Run。
3. Model Request 和 Response 可以关联到对应 Span。
4. Tool Call 可以关联到 Model Response。
5. Tool Authorization Decision 可以关联到 Tool Call。
6. Execution Session 可以关联到 Tool Invocation。
7. Memory Retrieval 可以关联到最终 Agent Run。
8. Parent Agent 和 Child Agent 可以形成可查询的 Trace 关系。
9. Trace Context 可以跨异步任务传播。
10. Trace 可以记录错误、取消、超时和重试。
11. Model Token Usage 可以按 Run 聚合。
12. Model Cost 可以区分实际和估算。
13. Tool 和 Execution Cost 可以单独统计。
14. Provenance 可以追踪 Definition、Prompt、Memory 和 Tool 来源。
15. Trace 默认不保存完整敏感内容。
16. 用户不能访问未授权的其他 Agent Trace。
17. 可以通过 Trace ID 查询完整执行过程。
18. Inspection Replay 不会执行外部副作用。
19. Deterministic Replay 可以使用历史结果重建执行路径。
20. Model Replay 可以对比模型版本变化。
21. Evaluation Dataset 支持版本管理。
22. Evaluation Definition 支持版本管理。
23. Agent Quality 可以按多个维度分别评估。
24. LLM-as-a-Judge 的版本和评估依据可追踪。
25. 支持 Offline Evaluation。
26. 支持 Online Evaluation Sampling。
27. 支持 Human Feedback。
28. 支持 Golden Test。
29. 支持 Quality Regression Detection。
30. Telemetry Backend 故障不会导致普通 Agent Runtime 整体故障。
31. 安全审计记录不依赖普通 Trace Sampling。
32. 所有 Replay 操作都具有授权检查。
33. Agent Definition 更新前后可以进行 Evaluation Comparison。
34. 所有 Evaluation Result 都能关联到 Dataset 和 Definition Version。
35. 核心 Trace、Evaluation 和 Cost 数据可以通过统一查询接口访问。

---

## 24. Integration with Previous RFCs

| RFC | Integration |
|---|---|
| RFC-0001 | Runtime、Plugin、Event Bus 和基础架构可观测性 |
| RFC-0002 | Model Gateway、Provider、Token Usage 和 Streaming Trace |
| RFC-0003 | Agent Run、Turn、Step、Context、Checkpoint 和 Handoff |
| RFC-0004 | Plugin Lifecycle、Plugin Health 和 Exporter Plugin |
| RFC-0005 | Multi-Agent Trace、Task Coordination 和 Collaboration Quality |
| RFC-0006 | Security Decision、Execution Trace、Capability 和 Audit |
| RFC-0007 | Memory Retrieval、Provenance、Memory Quality |
| RFC-0008 | Observer、Metric、Evaluation 和 Trace Policy DSL |
| RFC-0009 | Event Log、Outbox、Checkpoint、Recovery 和 Replay |
| RFC-0010 | Image Lifecycle、Runtime Lifecycle、Live Update 和 REPL Debugging |

### 24.1 与 RFC-0003 的集成

Agent Runtime MUST 在 Run、Turn 和 Step 生命周期中调用 Observability API。

不应在 Agent Loop 中硬编码某个 Trace Backend。

### 24.2 与 RFC-0006 的集成

Security Manager MUST 输出独立的 Authorization Decision Record。

Observability 负责关联和查询，不负责决定是否允许操作。

### 24.3 与 RFC-0007 的集成

Memory Retrieval MUST 产生可关联的 Retrieval Trace。

Memory Quality Evaluator 应能够使用 Provenance 和 Retrieval Result 进行评估。

### 24.4 与 RFC-0008 的集成

Observer、Metric、Evaluation 和 Trace Policy 均属于 Definition。

必须遵循 Definition Version 和 Activation 机制。

### 24.5 与 RFC-0009 的集成

Trace 是诊断数据，不是业务状态恢复的权威来源。

Replay 必须使用 RFC-0009 的持久化事件、Checkpoint 和状态恢复机制。

### 24.6 与 RFC-0010 的集成

Image Bootstrap、Runtime Lifecycle、Live Update 和 Plugin Reload 都必须产生可观测记录。

REPL SHOULD 提供 Trace Inspection 和 Evaluation 查询接口。

---

## 25. Final Design Decisions

RFC-0011 确定以下架构原则：

1. **统一遥测模型**：Logs、Metrics 和 Traces 共享统一的 Context 和 Correlation Model。
2. **全链路 Agent Trace**：从 Runtime 到 Model、Tool、Memory、Execution 和 Multi-Agent 协作均可追踪。
3. **决策依据可审计**：记录可验证的 Policy Decision、Context Provenance 和执行证据，不伪造模型内部推理透明度。
4. **成本可归属**：Token、Model、Tool、Execution 和 Infrastructure Cost 可以按 Run 和 Agent 聚合。
5. **执行可回放**：区分 Inspection、Deterministic、Simulation、Model 和 Full Re-execution。
6. **质量可量化**：Correctness、Completeness、Groundedness、Safety、Efficiency 等维度独立评估。
7. **评估可重复**：Dataset、Evaluator、Definition 和 Model 均进行版本化。
8. **回归可检测**：通过 Golden Tests、Offline Evaluation 和 Statistical Regression 检测更新造成的质量变化。
9. **安全优先**：Trace、Prompt、Context 和 Evaluation 数据都受到权限、脱敏和保留策略控制。
10. **后端可替换**：内部 Observability API 与具体 Telemetry Backend 解耦。
11. **模块化起步**：初期采用 SBCL 内部 Collector、PostgreSQL 和可选 OTLP Exporter，不提前引入复杂的分布式遥测平台。
12. **运行时与评估分离**：Agent Runtime 负责执行，Evaluation Engine 负责质量测量，Regression Engine 负责版本比较。

最终目标：

**AILisp Harness 不仅能够运行 Agent，还能够解释其可观察的执行过程、追踪决策依据、核算真实成本、复现历史行为、量化输出质量，并通过持续评估推动 Agent 系统迭代。**
