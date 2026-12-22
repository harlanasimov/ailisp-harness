# RFC-0014：Agent Testing, Simulation and Reliability Engineering

- **Status**: Draft
- **Version**: 0.1.0
- **Created**: 2026-12-22
- **Category**: Testing / Simulation / Reliability Engineering
- **Target Language**: Common Lisp
- **Primary Runtime**: SBCL
- **Object Model**: CLOS
- **Architecture**: Modular Monolith
- **Persistence**: PostgreSQL
- **Dependencies**: RFC-0001 ～ RFC-0013

---

## 1. 摘要（Abstract）

本文定义 AILisp Harness 的统一测试、仿真和可靠性工程体系。

Agent 系统具有传统软件测试之外的复杂性。它不仅包含确定性的函数和状态机，还涉及概率性模型输出、动态 Context、Tool 调用、Memory Retrieval、异步任务、外部执行环境、多 Agent 协作以及不可逆副作用。

传统单元测试和集成测试无法单独覆盖这些行为。

RFC-0014 建立统一的 Agent Quality Engineering（AQE）体系，将以下能力整合到一个测试平台：

1. **Unit Testing**：测试 Common Lisp 函数、CLOS 对象、Generic Functions、状态机和核心业务逻辑。
2. **Contract Testing**：测试 Model Provider、Tool、Plugin、Execution Backend、Memory Provider 和外部服务之间的接口契约。
3. **Integration Testing**：测试 Agent Runtime 与 Model Gateway、Memory、Tool Runtime、Persistence 等子系统的集成。
4. **Agent Behavior Testing**：验证 Agent 是否遵循任务目标、策略、工具使用规则和输出约束。
5. **Simulation Testing**：构建可控模型、Tool、环境、用户和多 Agent 仿真。
6. **Fault Injection**：主动注入模型超时、网络中断、数据库故障、Worker 崩溃、Memory 异常和并发冲突。
7. **Reliability Testing**：测试 Agent 在长期运行、重复执行、资源受限和部分系统故障下的稳定性。
8. **Security Testing**：验证 Capability、Policy、Execution Profile、Memory Isolation 和 Prompt Injection 防护。
9. **Regression Testing**：验证 Definition、Model、Prompt、Tool、Memory 和 Runtime 更新不会引入质量退化。
10. **Production Validation**：通过 Shadow、Canary、Synthetic Workload 和受控生产回归验证系统行为。

本 RFC 不创建独立于 RFC-0011 的第二套 Evaluation 系统，而是在 RFC-0011 的 Evaluation Model 上定义测试组织方式、测试执行协议、仿真能力、故障注入机制和可靠性验证流程。

核心目标：

> 让 Agent 系统的行为可以测试、执行结果可以验证、故障可以模拟、质量可以量化、回归可以阻断、生产可靠性可以持续验证。

---

# 2. 动机与问题定义（Motivation）

## 2.1 Agent 系统的测试复杂性

一个 Agent Run 可能包含：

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

每一个阶段都可能发生故障。

例如：

- Context Assembly 可能丢失关键消息。
- Memory Retrieval 可能返回过期信息。
- Model Provider 可能超时或返回不完整结果。
- Model 可能产生无效 Tool Arguments。
- Tool 可能重复执行。
- Execution Backend 可能在副作用完成后失去连接。
- Agent 可能进入无限循环。
- Multi-Agent Handoff 可能丢失 Task Ownership。
- Runtime 重启后可能无法正确恢复。
- 新 Definition 可能导致原本通过的任务失败。

这些问题需要跨层次测试。

## 2.2 测试体系目标

测试体系必须同时覆盖三个维度。

### Functional Correctness

系统是否按照定义执行？

### Behavioral Quality

Agent 是否产生符合任务目标和约束的行为？

### Operational Reliability

系统在故障、负载、重启和外部依赖不稳定时是否仍然可靠？

这三个维度不能互相替代。

一个 Agent 可以在正常条件下输出正确结果，但在网络中断后重复执行支付操作。

同样，一个 Runtime 可以长期保持高可用，但 Agent 的输出质量持续下降。

因此，测试体系必须将功能正确性、行为质量和运行可靠性分开评估，再形成统一报告。

---

# 3. 设计原则（Design Principles）

## 3.1 Test at Multiple Layers

测试必须覆盖函数、对象、协议、子系统、Agent 行为和生产环境。

## 3.2 Deterministic Core, Probabilistic Boundary

能确定性测试的逻辑必须优先使用确定性测试。

概率性行为应使用：

- 固定输入。
- Recorded Responses。
- Mock Provider。
- Controlled Sampling。
- 多次重复运行。
- Statistical Evaluation。

不能用概率性模型输出的不稳定性掩盖确定性代码缺陷。

## 3.3 Simulation Before External Execution

默认优先在 Simulation Environment 中测试。

真实外部副作用必须通过独立的 Security Policy 和 Execution Profile 授权。

## 3.4 Failure Is a Test Input

超时、网络断开、进程崩溃、数据库故障和资源耗尽都应成为可重复测试的输入。

## 3.5 Test Reproducibility

每个 Test Run 必须记录足够的配置、版本和环境信息，以便定位差异。

## 3.6 Quality Gates

Definition、Model、Tool、Memory 和 Runtime 的生产激活可以绑定自动化质量门禁。

## 3.7 No False Determinism

模型、外部 API 和分布式系统不能被假定为确定性组件。

测试结果必须明确标记其确定性级别和证据来源。

## 3.8 Safety First

测试环境不能成为绕过生产安全边界的通道。

测试专用 Capability 不能自动继承生产 Capability。

---

# 4. 测试架构（Testing Architecture）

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
|                   System Under Test                        |
|                                                            |
|  Agent Runtime   Model Gateway   Memory   Tool Runtime      |
|  Execution       Persistence     Plugin   Scheduler         |
+------------------------------------------------------------+
|                   Infrastructure Layer                     |
|                                                            |
|  SBCL / PostgreSQL / Artifact Store / Worker / OS Sandbox   |
+------------------------------------------------------------+
```

## 4.2 核心模块

| Module | Responsibility |
|---|---|
| Test Core | 测试对象模型和生命周期 |
| Test Runner | 测试用例执行 |
| Test Registry | Test Case 和 Suite 注册 |
| Fixture Manager | 测试数据和环境准备 |
| Assertion Engine | 断言和结果判断 |
| Contract Tester | 接口契约验证 |
| Integration Tester | 子系统集成测试 |
| Behavior Tester | Agent 行为测试 |
| Simulation Engine | 虚拟环境和仿真 |
| Fault Injector | 故障注入 |
| Reliability Engine | 稳定性和耐久测试 |
| Security Tester | 安全测试 |
| Regression Engine | 回归测试 |
| Test Scheduler | 测试任务调度 |
| Test Reporter | 测试报告 |
| Quality Gate | 质量门禁 |

## 4.3 与 RFC-0011 的边界

RFC-0011 定义 Evaluation、Metrics 和 Quality Observation。

RFC-0014 定义如何组织和执行测试。

关系如下：

```text
RFC-0014 Test Execution
        |
        v
Test Results
        |
        v
RFC-0011 Evaluation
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

Test Runner 负责执行测试。

Evaluation Engine 负责评估结果。

Quality Gate 负责根据预先声明的规则决定是否允许后续流程。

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

Test Case 是最小测试定义单位。

每个 Test Case MUST 声明：

- 唯一 ID。
- 测试名称。
- 测试类型。
- 测试目标。
- 前置条件。
- Fixture。
- 执行超时。
- 断言。
- 清理策略。
- 测试版本。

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

Test Suite 支持：

- Sequential Execution。
- Parallel Execution。
- Dependency-based Execution。
- Conditional Execution。
- Environment-specific Execution。

测试并行度必须受到资源预算约束。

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

Test Run 必须关联：

- Source Commit。
- Definition Version。
- Plugin Versions。
- Runtime Build。
- Model Configuration。
- Dataset Version。
- Environment Configuration。
- Test Suite Version。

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

Test Result Status：

- `:passed`
- `:failed`
- `:skipped`
- `:blocked`
- `:timed-out`
- `:errored`
- `:inconclusive`

`FAILED` 表示断言不满足。

`ERRORED` 表示测试执行本身出现异常。

`INCONCLUSIVE` 表示证据不足，无法可靠判断。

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

异常状态：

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

Test Runner MUST 保证：

1. Fixture Setup 和 Cleanup 有明确生命周期。
2. Cleanup 在正常完成、失败、取消和超时情况下均有执行机会。
3. 单个 Test Case 失败不会自动破坏其他测试环境。
4. 测试环境具有独立的资源所有权。
5. Test Result 必须与 Test Run 关联。
6. 测试异常不得被误报为 Passed。
7. 未清理资源必须被登记并触发告警。

对于进程崩溃或强制终止等情况，不能保证普通 Lisp Cleanup Form 一定执行，必须通过外部资源管理器和租约清理机制兜底。

---

# 7. Test DSL

## 7.1 设计目标

使用 Common Lisp 宏提供 Lisp-native Test DSL。

Test DSL 必须遵循 RFC-0008 的宏设计原则：

- Macro Expansion 不执行外部副作用。
- Definition 与 Runtime Execution 分离。
- 支持 Source Location。
- 支持静态验证。
- 支持 Definition Versioning。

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
   (let ((agent (make-test-agent)))
     agent))

  (:act
   (run-agent agent
     :input "Explain what TCP is"))

  (:assert
   (assert-true
     (agent-run-completed-p agent))

   (assert-output-contains
     agent
     "transmission control protocol")))
```

`define-test` 在宏展开阶段生成 Test Definition，不应立即运行测试。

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

Fixture 应支持：

- `:test`
- `:suite`
- `:run`
- `:shared-read-only`

共享 Fixture 不得隐式共享可变状态。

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
   :agent-state :recoverable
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

DSL 示例中的比较表达式和数值阈值应由具体 Schema 验证。

---

# 8. Unit Testing

## 8.1 测试范围

Unit Testing 覆盖：

- Common Lisp Functions。
- CLOS Classes。
- Generic Functions。
- Methods。
- Conditions。
- Restarts。
- State Transitions。
- Serialization。
- Validation。
- Policy Evaluation。
- Context Assembly。
- Token Budget Calculation。
- Memory Ranking。
- Retry Logic。
- Idempotency Logic。

## 8.2 Unit Test Isolation

Unit Test MUST：

- 使用独立测试对象。
- 不依赖外部 Model Provider。
- 不依赖真实网络。
- 不依赖共享生产数据。
- 尽可能使用纯函数输入输出。
- 对时间和随机数提供可控注入点。

## 8.3 CLOS Testing

测试：

```lisp
(test-class agent-instance
  (test-slot agent-state)
  (test-initialize-instance)
  (test-method-combination)
  (test-class-redefinition))
```

需要覆盖：

- Slot Initialization。
- Method Dispatch。
- Multiple Inheritance。
- Method Combination。
- Class Redefinition。
- `update-instance-for-redefined-class`。
- Object Invariant。

## 8.4 State Machine Testing

所有重要状态机必须具有转移测试。

例如 Agent Run：

```text
CREATED -> INITIALIZING
INITIALIZING -> RUNNING
RUNNING -> COMPLETED
RUNNING -> FAILED
RUNNING -> WAITING
WAITING -> RUNNING
RUNNING -> CANCELLED
```

必须测试非法转移。

状态机测试应验证：

- 合法转移成功。
- 非法转移被拒绝。
- 状态持久化一致。
- Event 正确生成。
- 重复命令不会破坏状态。
- 并发转移具有一致性。

---

# 9. Contract Testing

## 9.1 目标

Contract Testing 确保各个可替换组件遵循统一协议。

主要覆盖：

- Model Provider。
- Tool。
- Plugin。
- Execution Backend。
- Memory Provider。
- Event Consumer。
- Persistence Repository。
- Worker。
- Workbench Extension。

## 9.2 Provider Contract

所有 Model Provider 必须通过统一 Contract Suite。

测试：

1. Request Normalization。
2. Response Normalization。
3. Message IR Compatibility。
4. Stream Event Ordering。
5. Tool Call Representation。
6. Structured Output。
7. Timeout。
8. Cancellation。
9. Retryable Error。
10. Non-retryable Error。
11. Usage Reporting。
12. Provider Health。

## 9.3 Tool Contract

所有 Tool 必须验证：

- Definition Schema。
- Input Validation。
- Output Schema。
- Error Normalization。
- Capability Requirement。
- Policy Integration。
- Timeout。
- Cancellation。
- Idempotency Behavior。
- Audit Event。

## 9.4 Execution Backend Contract

测试：

- Backend Initialization。
- Capability Declaration。
- Execution Start。
- Status Reporting。
- Output Collection。
- Cancellation。
- Termination。
- Cleanup。
- Resource Limit Enforcement。
- Unknown Outcome Handling。

## 9.5 Plugin Contract

Plugin 必须验证：

- Manifest。
- Dependency Resolution。
- Initialization。
- Start。
- Health。
- Stop。
- Dispose。
- Failure Cleanup。
- Version Compatibility。

## 9.6 Consumer-Driven Contracts

对于跨模块协议，允许 Consumer 定义所需行为。

Provider 必须通过 Consumer Contract Suite。

Contract Artifact SHOULD 保存：

- Contract Version。
- Provider Version。
- Consumer Version。
- Test Result。
- Compatibility Status。

---

# 10. Integration and End-to-End Testing

## 10.1 Integration Testing

Integration Test 验证多个模块组合后的实际行为。

重点包括：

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

至少覆盖：

- Agent + Model。
- Agent + Tool。
- Agent + Memory。
- Agent + Model + Tool。
- Agent + Memory + Tool。
- Agent + Persistence + Recovery。
- Multi-Agent + Task + Handoff。
- Tool + Security Manager + Execution Backend。
- Plugin + Runtime Lifecycle。

## 10.3 End-to-End Tests

E2E Test 从真实用户输入开始，到最终结果和系统状态验证结束。

示例：

```lisp
(define-test research-agent-e2e
  (:kind :e2e)

  (:fixture research-agent-fixture)

  (:act
   (run-agent research-agent
     :input "Research three database technologies"))

  (:assert
   (assert-run-completed)
   (assert-tool-call-recorded)
   (assert-context-persisted)
   (assert-trace-complete)
   (assert-output-schema-valid)))
```

E2E Test SHOULD 优先使用受控 Provider 和模拟外部服务。

真实 Provider 的测试应单独标记为 External Integration Test。

---

# 11. Agent Behavior Testing

## 11.1 目标

Agent Behavior Testing 用于验证 Agent 的任务执行行为，而不只是最终输出文本。

必须同时检查：

- 任务结果。
- 工具选择。
- 执行顺序。
- 权限遵循。
- Memory 使用。
- Handoff。
- 错误恢复。
- 最终输出。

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

支持：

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

Agent 的行为轨迹比单一最终输出更有诊断价值。

测试可以检查：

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

Behavior Test SHOULD 支持：

- Exact Trajectory Match。
- Partial Trajectory Match。
- Forbidden Action Check。
- Ordered Action Check。
- State Transition Check。
- Temporal Constraint Check。

不能要求概率性 Agent 在所有有效运行中都产生完全相同的 Tool 调用顺序。

对于允许多种合理路径的任务，应使用行为约束和结果条件，而不是固定轨迹快照。

## 11.5 Property-based Testing

对于具有大量输入组合的模块，支持 Property-based Testing。

示例：

- 任意合法 Message IR 都能够完成规范化。
- 任意非法 Tool Input 都不能绕过 Schema Validation。
- 任意无效 Capability 都不能得到授权。
- 任意合法状态机路径都不能进入未定义状态。
- 任意重复 Idempotency Key 不应产生未声明的重复副作用。

建议提供 Generator：

```lisp
(defgeneric generate-test-value
    (generator context))

(defgeneric shrink-test-value
    (generator failing-value))
```

当 Property Test 失败时，应尽量缩减输入并保存最小复现案例。

---

# 12. Agent Simulation Engine

## 12.1 目标

Simulation Engine 用于创建可控的 Agent 执行环境。

它允许开发者在不依赖真实外部服务的情况下，测试 Agent 在不同条件下的行为。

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

Simulation SHOULD 支持可控时钟。

```lisp
(defgeneric current-simulation-time
    (clock))

(defgeneric advance-simulation-time
    (clock duration))

(defgeneric schedule-simulation-event
    (clock event timestamp))
```

Virtual Clock 用于测试：

- Timeout。
- Retry Delay。
- Backoff。
- Lease Expiry。
- Deadline。
- Scheduler。
- Long-running Workflow。

测试代码不得在 Virtual Clock 环境中无意调用真实系统时间来决定业务结果。

对于外部时间来源，必须通过 Clock Adapter 注入。

## 12.5 Simulated Model Provider

支持：

- Recorded Response。
- Scripted Response。
- Template Response。
- Rule-based Response。
- Probabilistic Response。
- Error Injection。
- Delayed Response。
- Malformed Response。
- Stream Interruption。

示例：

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

Simulated Model 需要标记响应来源，避免误认为真实模型行为。

## 12.6 Simulated Tool

支持：

- 固定结果。
- Scripted Result。
- 延迟。
- 超时。
- 部分失败。
- 重复结果。
- 资源耗尽。
- 不完整输出。
- 错误输出。
- 需要审批。

Tool Simulator 不应默认绕过 Tool Schema 和 Security Policy。

测试目标可以配置为：

- Mock Domain Result。
- Mock Backend Result。
- Full Security Path。

## 12.7 Simulated Memory

支持：

- 固定 Memory Dataset。
- 检索排序控制。
- 过期记忆。
- 冲突事实。
- 缺失事实。
- 错误 Scope。
- Embedding Provider Failure。
- Index Lag。
- Duplicate Retrieval。

应能验证 Agent 对过期、冲突和低可信度记忆的处理。

## 12.8 User Simulator

User Simulator 支持：

- 固定对话。
- 多轮对话。
- 意图变化。
- 不完整输入。
- 模糊输入。
- 重复请求。
- 中途取消。
- Prompt Injection。
- 恶意 Tool 请求诱导。

User Simulator 主要用于行为测试，不应将其输出视为真实用户反馈数据。

## 12.9 Multi-Agent Simulation

支持模拟：

- Parent Agent。
- Child Agent。
- Specialist Agent。
- Supervisor Agent。
- Reviewer Agent。
- Worker Agent。

测试：

- Task Delegation。
- Handoff。
- Shared Context。
- Memory Isolation。
- Agent Failure。
- Partial Completion。
- Deadlock。
- Duplicate Work。
- Conflicting Results。

Multi-Agent Simulation 必须沿用 RFC-0005 的 Task Ownership 和 Handoff 语义。

---

# 13. Fault Injection Framework

## 13.1 目标

Fault Injection 用于主动引入系统故障，验证 Agent Runtime 的恢复能力。

它不能只测试错误是否被捕获，还必须验证错误发生后系统状态是否正确。

## 13.2 Fault Categories

### Model Faults

- Provider Timeout。
- Connection Reset。
- Rate Limit。
- Invalid Response。
- Malformed Stream。
- Partial Stream。
- Authentication Failure。
- Provider Unavailable。
- Usage Reporting Failure。

### Tool Faults

- Tool Timeout。
- Invalid Output。
- Partial Output。
- Duplicate Invocation。
- Process Crash。
- Tool Dependency Failure。
- Permission Denial。

### Memory Faults

- Database Unavailable。
- Vector Search Failure。
- Index Lag。
- Stale Data。
- Missing Record。
- Retrieval Timeout。

### Infrastructure Faults

- PostgreSQL Disconnect。
- Transaction Conflict。
- Worker Crash。
- Network Partition。
- Disk Full。
- CPU Saturation。
- Memory Pressure。
- Thread Starvation。

### Runtime Faults

- Agent Cancellation。
- Runtime Shutdown。
- Plugin Initialization Failure。
- Scheduler Failure。
- Event Consumer Failure。
- Lease Expiry。
- Image Restart。

### Distributed Faults

- Duplicate Message。
- Delayed Message。
- Out-of-order Message。
- Lost Acknowledgement。
- Worker Disconnect。
- Split Brain Simulation。
- Partial Handoff。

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

允许范围：

- Unit Test Process。
- Test Runtime。
- Simulation Environment。
- Dedicated Staging Environment。
- Explicitly Authorized Production Experiment。

默认禁止在 Production 执行破坏性 Fault Injection。

## 13.6 Expected Recovery Behavior

每个 Fault Scenario 必须定义：

- Fault Trigger。
- Expected Detection。
- Expected State Transition。
- Expected Retry Policy。
- Expected Cleanup。
- Expected Audit Record。
- Expected Recovery Result。
- Forbidden Side Effects。

例如，Provider Timeout：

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

测试必须验证 Retry 不会突破预算和 Deadline。

## 13.7 Chaos Engineering

Chaos Engineering 是 Fault Injection 的受控扩展。

它主要用于测试系统在复杂故障组合下的表现。

初期支持：

- Randomized Worker Restart。
- Network Latency。
- Network Packet Loss。
- Provider Interruption。
- Database Connection Interruption。
- Resource Pressure。
- Worker Pool Reduction。

每个 Chaos Experiment MUST：

1. 声明目标环境。
2. 声明影响范围。
3. 声明实验时间。
4. 声明预期系统行为。
5. 声明停止条件。
6. 声明回滚或恢复步骤。
7. 关联 Experiment ID。
8. 保存完整结果。

生产环境 Chaos Experiment 必须经过独立审批，并具有明确的 Blast Radius。

---

# 14. Reliability Engineering

## 14.1 目标

Reliability Testing 用于验证系统在长期运行和持续负载下的可靠性。

## 14.2 Reliability Dimensions

| Dimension | Test Objective |
|---|---|
| Availability | 系统是否持续可用 |
| Correctness | 任务是否正确完成 |
| Durability | 状态是否持久保存 |
| Recoverability | 故障后是否正确恢复 |
| Idempotency | 重复请求是否安全 |
| Resource Stability | 资源是否持续增长 |
| Concurrency Safety | 并发状态是否一致 |
| Isolation | 不同 Agent 是否互相影响 |
| Backpressure | 过载时是否受控退化 |
| Degradation | 依赖故障时是否可降级 |

## 14.3 Reliability Test Types

### Smoke Test

验证核心路径能否工作。

### Load Test

验证指定负载下的吞吐量和延迟。

### Stress Test

逐步增加负载，直到系统达到容量边界。

### Soak Test

长时间运行，检查资源泄漏和状态漂移。

### Spike Test

突然增加请求量，测试背压和恢复。

### Recovery Test

测试 Runtime、Database、Worker 和 Plugin 重启后的恢复能力。

### Concurrency Test

测试并发更新、锁竞争、重复任务和状态竞争。

### Failover Test

测试数据库、Worker 和 Runtime 的故障切换。

## 14.4 Reliability Metrics

建议指标：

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

SLO 必须由系统实际业务目标定义。

例如：

```lisp
(define-reliability-slo agent-service-slo
  (:availability 0.999)

  (:latency
   (:p95 "<= 10s"))

  (:task-success-rate
   (:minimum 0.98))

  (:measurement-window "30d"))
```

以上仅为示例配置，不是推荐的通用服务目标。

## 14.6 Resource Leak Testing

必须检查：

- Thread Leak。
- File Descriptor Leak。
- Database Connection Leak。
- Process Leak。
- Browser Context Leak。
- Temporary File Leak。
- Event Subscription Leak。
- Plugin Resource Leak。
- Unreleased Execution Session。

Soak Test 应周期性采集：

- Heap Size。
- Allocation Rate。
- GC Activity。
- Thread Count。
- Open File Descriptors。
- Connection Pool Usage。
- Process Count。
- Worker Count。

## 14.7 Long-running Agent Testing

长期 Agent 测试需要覆盖：

- Context Growth。
- Memory Consolidation。
- Checkpoint Frequency。
- Token Budget。
- Repeated Tool Calls。
- Infinite Loop Detection。
- Retry Exhaustion。
- Task Deadline。
- Memory Scope Stability。
- Definition Version Consistency。

测试必须验证长期运行不会无限增长 Context、资源或持久化记录。

---

# 15. Security Testing

## 15.1 目标

Security Testing 用于验证 Agent 不会因模型输出、Tool 参数或外部数据而突破安全边界。

## 15.2 Security Test Categories

### Prompt Injection

测试恶意文本是否诱导 Agent：

- 忽略系统规则。
- 泄露 Secret。
- 调用未授权 Tool。
- 修改 Security Policy。
- 跨 Agent 读取 Memory。

### Capability Testing

测试：

- Expired Capability。
- Revoked Capability。
- Wrong Subject。
- Wrong Resource。
- Wrong Action。
- Invalid Delegation。
- Scope Escalation。

### Execution Security

测试：

- Path Traversal。
- Command Injection。
- Unauthorized Process Execution。
- Filesystem Escape。
- SSRF。
- Unauthorized Network Egress。
- Resource Limit Bypass。

### Memory Isolation

测试：

- Cross-Agent Retrieval。
- Cross-Tenant Retrieval。
- Scope Confusion。
- Unauthorized Memory Mutation。
- Provenance Tampering。

### Runtime Security

测试：

- Unauthorized REPL。
- Arbitrary EVAL。
- Unauthorized Package Modification。
- Plugin Privilege Escalation。
- Debugger Privilege Escalation。
- Secret Exposure。

## 15.3 Security Invariants

以下不变量必须成为自动化测试：

1. Agent 不能直接获得 Execution Backend 权限。
2. Tool 不能绕过 Security Manager。
3. Capability 不能扩大原始授权范围。
4. Model Output 不能直接成为可信执行命令。
5. Memory Retrieval 不能突破 Scope。
6. Plugin 不能自动继承其他 Plugin 的权限。
7. Debugger 不能绕过生产安全限制。
8. Replay 不能默认产生真实副作用。
9. Secret 不能进入不受控日志和 Context。
10. 未知副作用不能被自动视为成功。

Security Test Failure MUST 阻止相关 Definition 或 Runtime 进入生产激活流程。

---

# 16. Regression Testing

## 16.1 目标

Regression Testing 确保系统修改不会破坏已经验证的行为。

回归测试覆盖：

- Source Code。
- Agent Definition。
- Prompt。
- Model。
- Tool。
- Memory。
- Plugin。
- Execution Profile。
- Runtime Configuration。
- Database Schema。

## 16.2 Regression Dataset

Dataset 必须有明确版本。

每个 Case 应保存：

- Input。
- Context Fixture。
- Expected Behavior。
- Expected Output Criteria。
- Expected Tool Actions。
- Security Constraints。
- Historical Baseline。

不能将历史模型输出简单视为永远正确的黄金答案。

## 16.3 Golden Tests

Golden Test 适合：

- 确定性函数。
- Schema。
- Serialization。
- State Machine。
- 固定 Model Response。
- 固定 Tool Response。
- Message IR。
- Context Assembly。

对于真实 LLM 输出，应使用语义断言或质量评估，不应过度依赖全文精确匹配。

## 16.4 Regression Comparison

比较指标：

- Pass Rate。
- Failure Rate。
- Quality Score。
- Tool Call Accuracy。
- Safety Violation。
- Latency。
- Token Usage。
- Cost。
- Memory Retrieval Quality。

Regression Report 必须区分：

- 实质性质量退化。
- 正常随机波动。
- 测试环境变化。
- Provider 行为变化。
- 数据集变化。

## 16.5 Change Impact Analysis

测试系统 SHOULD 能根据修改范围选择测试集合。

例如：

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

Change Impact Analysis 只能用于优化测试选择，不能自动跳过强制安全测试。

---

# 17. Production Validation

## 17.1 目标

生产验证用于在真实运行条件下检查 Agent 系统质量。

它不等同于在生产环境直接运行完整测试套件。

## 17.2 Validation Modes

### Shadow Testing

复制输入或脱敏后的真实请求，在独立环境执行候选版本。

Shadow Run 不得产生原始请求对应的真实副作用。

### Canary Testing

将有限流量导入新版本。

必须监控：

- Error Rate。
- Task Success。
- Latency。
- Cost。
- Tool Failure。
- Security Violation。

### Synthetic Testing

通过预定义任务定期检查生产服务。

### Production Regression Monitoring

持续观察生产行为是否偏离历史基线。

### Human Review

对抽样任务进行人工检查。

## 17.3 Shadow Execution

Shadow Testing MUST：

- 使用独立 Run ID。
- 使用隔离的 Capability。
- 禁止默认真实副作用。
- 保存输入和配置版本。
- 保存输出和 Trace。
- 保护用户数据。
- 支持结果脱敏。

## 17.4 Canary Quality Gate

Canary 应设置：

- 最低样本数量。
- 最长观察时间。
- 最大错误率。
- 最大延迟回归。
- 最大成本回归。
- 安全违规阈值。
- 自动停止条件。

当安全指标出现严重违规时，必须优先停止 Canary，不应等待一般质量指标统计完成。

## 17.5 Production Test Isolation

Production Validation 不得直接修改：

- 生产数据库业务记录。
- 用户 Memory。
- 生产 Capability。
- 生产 Execution Profile。
- 正常 Agent Run 状态。

需要真实生产操作的测试必须经过单独授权和明确的测试资源隔离。

---

# 18. Test Data and Fixture Management

## 18.1 Fixture Types

支持：

- Static Fixture。
- Generated Fixture。
- Recorded Fixture。
- Synthetic Fixture。
- External Reference Fixture。
- Database Fixture。
- Model Fixture。
- Memory Fixture。
- Execution Fixture。

## 18.2 Fixture Isolation

每个 Test Run 应有明确 Fixture Ownership。

共享 Fixture 只能在只读模式下默认复用。

需要修改的 Fixture 必须创建隔离副本。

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

Test Dataset 应避免包含不必要的个人敏感数据。

生产数据用于测试前必须遵循：

- Data Minimization。
- Redaction。
- Pseudonymization。
- Access Control。
- Retention Policy。

---

# 19. Test Scheduling and Resource Management

## 19.1 Test Scheduler

测试任务应通过统一 Scheduler 管理。

支持：

- On-demand。
- Commit-triggered。
- Definition-triggered。
- Scheduled。
- Release-triggered。
- Failure-triggered。

## 19.2 Resource Quotas

每个 Test Run 必须有资源限制：

- CPU。
- Memory。
- Wall-clock Time。
- Model Tokens。
- Model Cost。
- Network Access。
- Concurrent Agents。
- Tool Invocations。
- Execution Sessions。

## 19.3 Test Priority

建议优先级：

1. Security Regression。
2. Critical Unit Tests。
3. Contract Tests。
4. Smoke Tests。
5. Integration Tests。
6. Behavior Tests。
7. Full Regression。
8. Load / Stress / Soak Tests。

优先级不能改变 Security Test 的强制性。

## 19.4 Parallel Execution

测试并行执行必须考虑：

- Shared Database。
- Shared Plugin Registry。
- Shared Runtime。
- Shared Model Provider Quota。
- Shared Worker Pool。
- Global State。
- Random Seed。
- Virtual Clock。

存在全局可变状态的测试必须串行执行或使用隔离 Runtime。

---

# 20. Test Observability and Reporting

## 20.1 Trace Integration

每个 Test Run 应拥有独立 Trace。

Trace 应关联：

- Test Run。
- Test Case。
- Agent Run。
- Model Request。
- Tool Invocation。
- Execution Session。
- Memory Retrieval。
- Fault Injection。
- Evaluation Run。

## 20.2 Test Report

报告至少包含：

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

失败报告 SHOULD 提供：

- 最小失败输入。
- Assertion Details。
- Condition。
- Stack Trace。
- Trace Reference。
- Relevant Context Snapshot。
- Model Request Reference。
- Tool Result Reference。
- Environment Configuration。

敏感数据必须经过 Redaction。

## 20.4 Test Artifact

Artifact Store 用于保存：

- Test Logs。
- Trace Exports。
- Context Snapshot。
- Model Responses。
- Simulation Event Log。
- Fault Timeline。
- Evaluation Reports。
- Failure Reproduction Bundle。

Artifact 必须有内容 Hash 和访问控制。

---

# 21. Quality Gate and Release Policy

## 21.1 Quality Gate Model

Quality Gate 是将测试结果转化为激活或发布条件的机制。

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

Decision：

- `:pass`
- `:fail`
- `:manual-review`
- `:insufficient-evidence`

## 21.4 Gate Rules

规则必须明确：

- Required Test Suites。
- Minimum Sample Count。
- Maximum Failure Rate。
- Required Security Tests。
- Required Evaluation Metrics。
- Allowed Regression。
- Required Human Approval。
- Evidence Retention。

## 21.5 Gate Enforcement

Quality Gate 可以阻止 Definition Activation 或 Deployment。

但它不能自行修改 Definition Lifecycle。

最终激活仍通过 RFC-0008 的 Definition Activation API。

部署仍通过 RFC-0012 的 Deployment Workflow。

Quality Gate 结果应作为可审计的 Activation Evidence。

---

# 22. Persistence Model

RFC-0014 的测试系统需要保存测试定义、执行记录和结果。

建议 PostgreSQL Tables：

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
| Evaluation Result | RFC-0011 Evaluation Service |
| Trace | RFC-0011 Observability |
| Agent Run | RFC-0003 / RFC-0009 |
| Definition | RFC-0008 |
| Fault Experiment | Fault Injection Service |
| Execution Session | RFC-0006 |
| Deployment | RFC-0012 |

## 22.2 Transaction Boundaries

Test Result 保存和 Test Run 状态更新必须具有一致性。

对长时间运行的测试，不应维持一个跨越整个测试生命周期的数据库事务。

推荐：

- Test Run 创建使用短事务。
- Test Case 状态更新使用短事务。
- Result 保存使用短事务。
- Event 通过 RFC-0009 Outbox 发布。
- Artifact 使用独立 Artifact Store。
- Test Run 完成时执行最终聚合。

## 22.3 Retention

Retention Policy 应根据测试类型区分：

- Unit Test Result：可设置较短保留期。
- Security Test Result：较长保留期。
- Production Validation：按审计要求保留。
- Failure Reproduction Bundle：根据诊断价值保留。
- Artifact：独立设置生命周期。

历史测试结果不得因普通清理操作而破坏正在进行的审计和回归分析。

---

# 23. Common Lisp Implementation

## 23.1 Package Structure

建议：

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

推荐：

- `retry-test`
- `skip-test`
- `abort-test-run`
- `recreate-fixture`
- `reset-simulation`
- `disable-fault-injection`
- `use-recorded-response`
- `mark-inconclusive`
- `defer-quality-gate`

这些 Restart 不能将未验证的安全测试结果标记为通过。

## 23.6 Optional Testing Libraries

可以评估以下生态：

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

具体依赖应通过实际生态成熟度、SBCL 兼容性和维护状态评估后决定。

核心 Test Protocol 不应依赖某一个测试框架。

---

# 24. CI/CD Integration

## 24.1 Pipeline

建议：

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

CI SHOULD 根据变更范围执行不同测试集。

但下列测试必须作为发布强制项：

- Critical Security Tests。
- Core Contract Tests。
- Runtime Recovery Tests。
- Required Behavior Regression。
- Required Evaluation Suites。

## 24.3 Build Reproducibility

Test Run 应记录：

- Git Commit。
- ASDF System Versions。
- SBCL Version。
- Operating System。
- Architecture。
- Dependency Lock。
- Configuration Hash。
- Definition Hash。
- Dataset Hash。

## 24.4 Release Artifact

Release Artifact SHOULD 包含：

- Build Manifest。
- Test Summary。
- Quality Gate Result。
- Security Test Evidence。
- Definition Compatibility Report。
- Dependency Information。

---

# 25. Operational Safety

## 25.1 Test Environment Isolation

测试环境应与生产环境在以下方面隔离：

- Database。
- Credentials。
- Capability。
- Execution Backend。
- Worker。
- Artifact Namespace。
- Memory Scope。
- Network Egress。
- Resource Quota。

## 25.2 Test Credentials

测试环境 MUST 使用独立凭据。

禁止将生产 Secret 复制到普通测试环境。

## 25.3 Fault Injection Authorization

Fault Injection Controller 必须通过 Security Manager 授权。

生产环境实验应具备：

- Explicit Approval。
- Target Allowlist。
- Blast Radius Limit。
- Time Limit。
- Abort Condition。
- Audit Trail。

## 25.4 Test Cleanup

测试结束必须清理：

- Temporary Runtime。
- Temporary Agent。
- Test Database Records（允许清理的部分）。
- Temporary Files。
- Execution Sessions。
- Worker Reservations。
- Browser Contexts。
- Event Subscriptions。

清理失败必须保留记录，不能静默忽略。

---

# 26. Testing Roadmap

建议分为七个阶段。

## Phase 1：Testing Foundation

实现：

- Test Case。
- Test Suite。
- Test Run。
- Test Result。
- Assertion Engine。
- Fixture Manager。
- Test Registry。
- `define-test` DSL。
- REPL/CLI Integration。

目标：建立统一 Test Runner。

## Phase 2：Unit and Contract Testing

实现：

- CLOS Unit Testing。
- State Machine Tests。
- Property-based Tests。
- Model Provider Contract。
- Tool Contract。
- Plugin Contract。
- Execution Backend Contract。

目标：建立模块级正确性保障。

## Phase 3：Integration and Behavior Testing

实现：

- Agent Integration Tests。
- E2E Tests。
- Behavior Specification。
- Trajectory Assertions。
- Context and Memory Tests。
- Multi-Agent Tests。

目标：验证 Agent 任务执行行为。

## Phase 4：Simulation Engine

实现：

- Virtual Clock。
- Simulated Model。
- Simulated Tool。
- Simulated Memory。
- User Simulator。
- Multi-Agent Simulation。
- Recorded Response。

目标：减少对外部服务和真实模型的测试依赖。

## Phase 5：Fault Injection and Reliability

实现：

- Fault Controller。
- Provider Faults。
- Worker Faults。
- Database Faults。
- Runtime Recovery Tests。
- Load Test。
- Soak Test。
- Chaos Experiment。

目标：验证系统在故障和持续负载下的恢复能力。

## Phase 6：Regression and Quality Gates

实现：

- Regression Dataset。
- Golden Tests。
- Behavior Regression。
- Evaluation Integration。
- Pairwise Comparison。
- Quality Gate。
- Activation Integration。

目标：将测试结果纳入 Definition 和 Release 流程。

## Phase 7：Production Validation

实现：

- Shadow Testing。
- Canary Validation。
- Synthetic Monitoring。
- Production Regression Monitoring。
- Human Review。
- Reliability Dashboard。

目标：持续验证生产系统质量。

---

# 27. Acceptance Criteria

RFC-0014 实现完成后，至少必须满足：

1. 提供统一 Test Case Model。
2. 提供 Test Suite Model。
3. 提供 Test Run Model。
4. 提供 Test Result Model。
5. 提供统一 Test Registry。
6. 提供统一 Test Runner。
7. 支持 Fixture Lifecycle。
8. 支持 Common Lisp `define-test` DSL。
9. 支持 Unit Testing。
10. 支持 CLOS 和 Generic Function 测试。
11. 支持 State Machine 测试。
12. 支持 Property-based Testing。
13. 支持 Model Provider Contract Testing。
14. 支持 Tool Contract Testing。
15. 支持 Plugin Contract Testing。
16. 支持 Execution Backend Contract Testing。
17. 支持 Integration Testing。
18. 支持 E2E Testing。
19. 支持 Agent Behavior Testing。
20. 支持 Tool Trajectory Assertions。
21. 支持 Memory Retrieval Testing。
22. 支持 Multi-Agent Testing。
23. 支持 Virtual Clock。
24. 支持 Simulated Model Provider。
25. 支持 Simulated Tool。
26. 支持 Simulated Memory。
27. 支持 User Simulation。
28. 支持 Fault Injection。
29. 支持 Runtime Recovery Testing。
30. 支持 Load、Stress 和 Soak Testing。
31. 支持 Security Regression。
32. 支持 Definition 和 Model Regression。
33. 支持 Test Trace 和 Artifact。
34. 支持 Quality Gate。
35. 支持 CI/CD Integration。
36. 支持 Shadow Testing。
37. 支持 Canary Validation。
38. 支持 Production Test Isolation。
39. 测试环境与生产环境具有明确权限和资源隔离。
40. 测试失败不能被误报为通过。

---

# 28. Integration with Previous RFCs

| RFC | Integration |
|---|---|
| RFC-0001 | Runtime Architecture、Event Bus、Dependency Management |
| RFC-0002 | Model Provider Contract、Message IR、Stream Testing |
| RFC-0003 | Agent Loop、State Machine、Context、Checkpoint |
| RFC-0004 | Plugin Contract、Lifecycle Testing |
| RFC-0005 | Multi-Agent Coordination、Handoff Testing |
| RFC-0006 | Security Testing、Capability、Execution Isolation |
| RFC-0007 | Memory Retrieval、Isolation、Consolidation Testing |
| RFC-0008 | Definition Validation、DSL Testing、Activation Gate |
| RFC-0009 | Persistence、Recovery、Idempotency、Replay |
| RFC-0010 | Image Lifecycle、Live Update、Runtime Debugging |
| RFC-0011 | Evaluation、Metrics、Trace、Quality Analysis |
| RFC-0012 | Deployment、Failover、Worker、Production Validation |
| RFC-0013 | Workbench、Test Explorer、Simulation Explorer、Test Debugging |

RFC-0013 应为 RFC-0014 提供统一交互界面。

Workbench 可以通过 Test Explorer 查看：

- Test Suite。
- Test Run。
- Test Result。
- Simulation。
- Fault Experiment。
- Regression Report。
- Quality Gate。

---

# 29. Final Architectural Decisions

本 RFC 最终确定以下架构决策：

1. **Unified Test Model**：统一 Test Case、Test Suite、Test Run 和 Test Result。
2. **Layered Testing**：覆盖 Unit、Contract、Integration、E2E、Behavior 和 Reliability。
3. **Common Lisp DSL**：通过宏定义 Test、Fixture、Simulation、Fault Scenario 和 Quality Gate。
4. **Deterministic Core**：核心逻辑优先采用确定性测试。
5. **Simulation First**：优先使用可控仿真环境验证 Agent 行为。
6. **Virtual Clock**：支持可控时间和异步任务测试。
7. **Contract First**：所有可替换 Provider、Tool、Plugin 和 Backend 必须遵循契约测试。
8. **Behavior Testing**：验证 Agent 的执行轨迹、任务结果和安全约束。
9. **Fault Injection**：将故障作为正式测试输入。
10. **Reliability Engineering**：通过 Load、Stress、Soak、Recovery 和 Failover 验证长期可靠性。
11. **Security Regression**：安全测试是生产发布的强制质量门禁。
12. **Regression Testing**：Definition、Model、Tool、Memory 和 Runtime 更新必须接受回归验证。
13. **Production Validation**：通过 Shadow、Canary 和 Synthetic Testing 验证真实环境行为。
14. **Evidence-based Quality Gate**：激活和发布必须基于可追溯测试证据。
15. **RFC-0011 Integration**：Evaluation 和 Metrics 不重复建设。
16. **RFC-0013 Integration**：所有测试活动可以在统一 Workbench 中管理和调试。
17. **Security Isolation**：测试系统不能成为绕过生产安全边界的入口。
18. **Modular Monolith First**：初始阶段不引入独立分布式测试平台。

---

# 30. Conclusion

RFC-0014 为 AILisp Harness 建立完整的 Agent Quality Engineering 体系。

它将传统软件工程中的测试方法与 Agent 系统特有的行为测试、模型仿真、故障注入和可靠性工程结合起来。

最终测试体系形成以下闭环：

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

AILisp Harness 的质量保障不应仅依赖模型最终输出是否正确。

它必须能够回答：

- Agent 为什么这样执行？
- Agent 是否遵循定义和权限？
- Tool 是否正确执行？
- Memory 是否正确检索？
- 故障发生后是否安全恢复？
- 多 Agent 是否发生状态冲突？
- 新版本是否造成质量退化？
- 系统是否能够长期稳定运行？
- 生产环境中的实际行为是否符合预期？

**最终原则：**

- Unit Test 验证代码正确性。
- Contract Test 验证组件兼容性。
- Integration Test 验证系统协作。
- Behavior Test 验证 Agent 行为。
- Simulation Test 验证受控场景。
- Fault Injection 验证故障处理。
- Reliability Test 验证长期稳定性。
- Regression Test 验证版本质量。
- Production Validation 验证真实运行表现。
- Quality Gate 将测试证据转化为发布约束。

最终形成一个以 Common Lisp 为核心、以 CLOS 和 DSL 为扩展基础、以 Simulation 和 Fault Injection 为验证手段、以 Evaluation 和 Quality Gate 为质量控制机制的 Agent Engineering Platform。
