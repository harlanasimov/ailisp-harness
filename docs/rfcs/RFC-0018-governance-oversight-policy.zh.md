# RFC-0018：Agent Governance, Human Oversight and Policy Lifecycle Management

**Agent 治理、人工监督与策略生命周期管理规范**

| 属性 | 内容 |
|---|---|
| RFC 编号 | RFC-0018 |
| 标题 | Agent Governance, Human Oversight and Policy Lifecycle Management |
| 状态 | Draft |
| 版本 | 0.1.0 |
| 创建日期 | 2026-12-22 |
| 适用范围 | Common Lisp-native Agent Harness |
| 依赖规范 | RFC-0001 ～ RFC-0017 |
| 核心模块 | Governance、Human Oversight、Policy Lifecycle、Risk Management、Approval、Compliance |

---

# 1. Abstract

本 RFC 定义 Agent Harness 的统一治理体系，解决 Agent 自主执行、人工监督、策略管理、风险控制和生产环境治理之间的协调问题。

随着 Agent 从简单问答系统发展为具备长期记忆、工具调用、代码执行、工作流编排、多 Agent 协作和外部系统操作能力的自主执行系统，仅依靠身份认证、权限校验和执行沙箱已经不足以构成完整的生产级安全体系。

系统还必须能够回答：

1. Agent 可以自主决定哪些事情？
2. 哪些操作必须经过人工审批？
3. 哪些操作无论如何都不能执行？
4. 如何定义和计算操作风险？
5. 谁可以批准 Agent 执行高风险操作？
6. 如何防止 Agent 利用拆分任务绕过审批？
7. 如何管理 Policy 从创建、测试、审批、发布到撤销的完整生命周期？
8. 如何保证生产环境中的策略变更安全、可回滚和可审计？
9. 如何处理人工审批等待期间的任务状态和权限变化？
10. 如何在保证自主性的同时建立有效的人类监督机制？

本 RFC 引入以下核心机制：

- **Governance Framework**：Agent 治理框架。
- **Human Oversight**：人工监督与审批。
- **Risk Classification**：风险分类和分级。
- **Policy Lifecycle**：策略生命周期管理。
- **Policy Decision**：统一策略决策。
- **Approval Workflow**：审批工作流。
- **Behavior Boundary**：Agent 行为边界。
- **Production Governance**：生产环境治理。
- **Emergency Control**：紧急暂停、撤销和恢复。
- **Governance Audit**：治理审计和责任追踪。

核心原则：

> Agent 可以自主完成已经授权、风险可控且符合策略边界的任务；当操作超出自主执行边界时，必须暂停并交由具有相应授权的人类决策者处理。

治理机制不能依赖 Agent 自己遵守 Prompt 中的规则，而必须由 Runtime、Policy Engine、Authorization Engine 和 Execution Service 在执行路径上强制实施。

---

# 2. Motivation

## 2.1 从 Agent Security 到 Agent Governance

RFC-0017 建立了：

- Identity
- Principal
- Tenant
- Authentication
- Authorization
- Capability
- Delegation
- Trust

这些机制回答：

**谁在执行操作，以及该主体是否拥有执行权限？**

但它们并不完整回答：

- 这个操作是否符合组织的风险容忍度？
- 是否需要人工审批？
- 当前策略是否允许 Agent 自主决策？
- 是否违反业务约束？
- 是否需要双人审批？
- 是否可以在生产环境执行？
- 策略更新是否经过充分测试？

因此，需要在 Identity and Trust Plane 之上建立 Governance Plane。

## 2.2 Governance Plane

```text
                    Human Governance
                           |
                           v
+------------------------------------------------------+
|                   Governance Plane                  |
|                                                      |
|  Governance Manager                                  |
|       |                                              |
|       +---- Policy Lifecycle Manager                 |
|       +---- Risk Classification Engine              |
|       +---- Human Oversight Manager                  |
|       +---- Approval Manager                         |
|       +---- Behavior Boundary Manager                |
|       +---- Production Governance                    |
|       +---- Emergency Control                        |
|       +---- Governance Audit                         |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                 Identity and Trust Plane             |
|                                                      |
| Identity | Tenant | Authorization | Capability       |
| Delegation | Trust | Federation                     |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                     Agent Runtime                    |
|                                                      |
| Agent | Tool | Skill | Workflow | Memory | Execution  |
+------------------------------------------------------+
```

## 2.3 Design Goals

本 RFC 的目标：

1. 建立统一的风险分类体系。
2. 明确 Agent 自主执行边界。
3. 支持基于风险的人工审批。
4. 支持单人、多人和职责分离审批。
5. 支持策略版本管理和审批发布。
6. 支持策略模拟、测试、灰度和回滚。
7. 支持生产环境的全局暂停和紧急控制。
8. 防止 Agent 通过任务拆分、委派或重试绕过治理。
9. 支持长时间运行的 Agent 和 Workflow。
10. 形成可审计、可解释、可恢复的治理闭环。

## 2.4 Non-Goals

本 RFC 不重新定义：

- Agent Loop：RFC-0003。
- Multi-Agent Orchestration：RFC-0005。
- Execution Isolation：RFC-0006。
- Memory Architecture：RFC-0007。
- Workflow Execution：RFC-0015。
- Identity and Authorization：RFC-0017。

本 RFC 定义这些模块如何接受治理约束和人工监督。

---

# 3. Terminology

## 3.1 Governance

Governance 是对 Agent 的行为边界、授权规则、风险容忍度、审批要求和生产运行状态进行统一管理的机制。

## 3.2 Policy

Policy 是描述系统允许、禁止或附加约束的规则集合。

Policy 必须是可验证、可版本化和可审计的结构化对象。

## 3.3 Risk

Risk 表示某个操作在特定上下文下可能造成的损害及其发生可能性。

Risk 不等同于操作权限。

一个拥有合法权限的操作，仍然可能因为风险过高而需要审批。

## 3.4 Human Oversight

Human Oversight 是人类对 Agent 行为进行监督、审批、限制、暂停和干预的机制。

## 3.5 Approval

Approval 是由具有相应权限的主体，对明确的操作请求作出的授权决定。

Approval 不是通用的永久权限，也不能自动扩大 Capability。

## 3.6 Behavior Boundary

Behavior Boundary 是 Agent 可以自主行动的明确范围。

它包括：

- 允许的任务类型
- 允许的工具
- 允许的数据范围
- 允许的外部副作用
- 允许的费用和资源消耗
- 最大执行时间
- 委派范围
- 人工介入条件

## 3.7 Governance Profile

Governance Profile 是一组可复用的治理配置，用于定义某类 Agent、Tenant、Workflow 或环境的风险与监督要求。

## 3.8 Production Governance

Production Governance 是对生产环境中的 Agent、策略、工具、工作流和执行行为进行持续控制的机制。

---

# 4. Design Principles

## 4.1 Human Accountability

人类组织或系统运营方必须对 Agent 的授权边界和治理策略负责。

不能将策略制定和风险接受责任转移给 Agent 自身。

## 4.2 Policy Enforcement Outside the Model

治理规则必须由外部 Policy Engine 强制执行。

Prompt 中的安全说明不能代替实际的权限和执行控制。

## 4.3 Risk-Based Autonomy

自主程度应与风险水平匹配。

低风险操作可以自动执行，高风险操作必须受到更严格的约束。

## 4.4 Explicit Human Approval

需要审批的操作必须明确暂停。

不得通过默认同意、审批超时自动放行或 Agent 自我确认的方式完成审批。

## 4.5 Separation of Duties

策略制定、策略批准、策略发布和安全审计应支持职责分离。

## 4.6 Immutable Approval Context

人工审批必须绑定明确的请求内容、参数、资源、风险评估和策略版本。

审批后如果关键参数发生变化，原审批不得继续有效。

## 4.7 Fail Closed

治理系统无法确认安全状态时，不得自动允许高风险操作。

## 4.8 Continuous Governance

治理不仅发生在 Agent 启动时，还必须贯穿：

- Agent Run
- Tool Invocation
- Workflow Step
- Agent Handoff
- Memory Access
- External Execution
- Long-running Task
- Production Deployment

## 4.9 Emergency Control

平台必须能够快速暂停 Agent、撤销 Capability、冻结 Workflow 和启用紧急 Deny Policy。

## 4.10 Governance Must Be Testable

Policy 必须能够通过模拟、测试和回归验证，而不是仅依赖人工阅读。

---

# 5. Governance Architecture

## 5.1 Core Components

| Component | 职责 |
|---|---|
| Governance Manager | 治理协调入口 |
| Policy Registry | 策略注册和版本管理 |
| Policy Lifecycle Manager | 策略生命周期 |
| Policy Engine | 策略执行和决策 |
| Risk Engine | 风险分类与评估 |
| Approval Manager | 人工审批 |
| Human Oversight Manager | 人工监督和干预 |
| Behavior Boundary Manager | Agent 行为边界 |
| Governance Profile Manager | 治理配置管理 |
| Production Governance Manager | 生产环境治理 |
| Emergency Control Manager | 紧急暂停和恢复 |
| Governance Audit Manager | 治理审计 |

## 5.2 Governance Decision Pipeline

```text
Agent Action Request
        |
        v
Identity Resolution
        |
        v
Authorization Check
        |
        v
Behavior Boundary Check
        |
        v
Risk Classification
        |
        v
Governance Policy Evaluation
        |
        +---------------------+
        |          |          |
        v          v          v
      DENY      APPROVAL    ALLOW
                   |
                   v
             Human Approval
                   |
                   v
             Revalidation
                   |
                   v
             Execution Permit
                   |
                   v
                Execute
                   |
                   v
             Post-Execution
                Review
                   |
                   v
                 Audit
```

## 5.3 Decision Separation

系统必须区分三个独立决策：

| 决策层 | 解决的问题 |
|---|---|
| Authorization | 主体是否拥有操作权限？ |
| Governance | 操作是否符合当前治理规则？ |
| Execution | 操作是否满足执行环境和资源约束？ |

最终执行条件：

```text
Executable =
    Authenticated
  AND Authorized
  AND GovernanceAllowed
  AND CapabilityValid
  AND ExecutionPolicySatisfied
```

如果治理要求审批，则必须先完成审批和重新验证。

---

# 6. Risk Classification Framework

## 6.1 Risk Model

Risk Engine 负责判断一次 Agent 操作的风险。

风险评估必须结合：

- 操作类型
- 目标资源
- 数据敏感度
- 外部副作用
- 可逆性
- 影响范围
- 金额或资源规模
- 主体信任状态
- 执行环境
- 委派深度
- 操作频率
- 当前安全事件

不能仅根据 Tool Name 或 Agent Prompt 判断风险。

## 6.2 Risk Dimensions

定义以下风险维度：

| 维度 | 说明 |
|---|---|
| Impact | 潜在损害程度 |
| Likelihood | 发生概率或不确定性 |
| Reversibility | 是否可以撤销 |
| Scope | 影响范围 |
| Sensitivity | 数据敏感程度 |
| Externality | 对外部系统和第三方的影响 |
| Financial Exposure | 资金或财务影响 |
| Persistence | 操作是否产生长期影响 |
| Autonomy | 操作是否由 Agent 独立决定 |
| Uncertainty | 目标和后果是否明确 |

## 6.3 Risk Levels

定义五级风险：

| Level | 名称 | 典型场景 |
|---|---|---|
| R0 | Negligible | 无副作用的本地计算、格式转换 |
| R1 | Low | 可逆的低影响读取、内部草稿生成 |
| R2 | Moderate | 修改非关键内部数据、有限外部 API 操作 |
| R3 | High | 生产数据修改、外部通信、重要配置变更 |
| R4 | Critical | 大范围不可逆操作、重大财务或安全影响、核心生产控制 |

风险等级表示治理强度，不表示 Agent 是否拥有权限。

## 6.4 Risk Classification Rules

Risk Engine 应优先使用确定性规则：

```text
if operation is explicitly prohibited:
    DENY

else if resource is classified as critical:
    R4

else if operation is irreversible
        and impact is high:
    R4

else if operation modifies production state:
    at least R3

else if operation has external side effects:
    evaluate R2 or higher

else:
    evaluate based on impact, scope and sensitivity
```

规则必须可配置，且高风险下限不能被 Agent 自行降低。

## 6.5 Risk Score

可以使用数值评分辅助排序和风险分析，但不得将单一分数作为最终执行依据。

例如：

```text
Risk Score =
    Weighted Impact
  + Weighted Likelihood
  + Weighted Scope
  + Weighted Sensitivity
  + Weighted Irreversibility
  + Weighted Uncertainty
```

每个维度可以使用 0～5 的离散等级。

Risk Score 必须与 Risk Level 分开保存。

以下情况必须采用规则覆盖：

- 明确禁止的操作。
- 涉及关键基础设施的操作。
- 涉及高敏感数据的操作。
- 未经授权的跨租户访问。
- 未经批准的资金转移。
- 身份、凭证和安全策略变更。

不得因为其他维度得分较低，就抵消这些硬性风险。

## 6.6 Risk Classification Object

```lisp
(defclass risk-assessment ()
  ((id
    :initarg :id
    :reader risk-assessment-id)

   (subject
    :initarg :subject
    :reader risk-subject)

   (action
    :initarg :action
    :reader risk-action)

   (resource
    :initarg :resource
    :reader risk-resource)

   (risk-level
    :initarg :risk-level
    :reader risk-level)

   (risk-score
    :initarg :risk-score
    :initform nil
    :reader risk-score)

   (risk-factors
    :initarg :risk-factors
    :initform nil
    :reader risk-factors)

   (mitigations
    :initarg :mitigations
    :initform nil
    :reader risk-mitigations)

   (assessment-version
    :initarg :assessment-version
    :reader risk-assessment-version)

   (assessed-at
    :initarg :assessed-at
    :reader risk-assessed-at)))
```

## 6.7 Risk Reassessment

以下情况必须重新评估风险：

- 请求参数发生变化。
- 资源范围扩大。
- 操作由可逆变为不可逆。
- Agent 委派给新的 Agent。
- Tool Provider 发生变化。
- 执行环境发生变化。
- Policy Version 变化。
- 目标资源风险等级提高。
- 操作超出原定预算。
- 审批等待期间出现新的安全事件。

---

# 7. Agent Behavior Boundaries

## 7.1 Behavior Boundary Model

每个 Agent 必须具有明确的 Behavior Boundary。

Behavior Boundary 定义：

```text
Agent
  |
  +---- Allowed Tasks
  |
  +---- Allowed Tools
  |
  +---- Allowed Skills
  |
  +---- Allowed Resources
  |
  +---- Allowed Data Scopes
  |
  +---- Allowed External Effects
  |
  +---- Resource Budgets
  |
  +---- Delegation Limits
  |
  +---- Approval Requirements
  |
  +---- Stop Conditions
```

## 7.2 Behavior Boundary Object

```lisp
(defclass behavior-boundary ()
  ((id
    :initarg :id
    :reader behavior-boundary-id)

   (agent-id
    :initarg :agent-id
    :reader behavior-agent-id)

   (allowed-tasks
    :initarg :allowed-tasks
    :initform nil
    :reader behavior-allowed-tasks)

   (allowed-tools
    :initarg :allowed-tools
    :initform nil
    :reader behavior-allowed-tools)

   (allowed-skills
    :initarg :allowed-skills
    :initform nil
    :reader behavior-allowed-skills)

   (resource-scopes
    :initarg :resource-scopes
    :initform nil
    :reader behavior-resource-scopes)

   (data-scopes
    :initarg :data-scopes
    :initform nil
    :reader behavior-data-scopes)

   (external-effects
    :initarg :external-effects
    :initform nil
    :reader behavior-external-effects)

   (budgets
    :initarg :budgets
    :initform nil
    :reader behavior-budgets)

   (delegation-limits
    :initarg :delegation-limits
    :initform nil
    :reader behavior-delegation-limits)

   (approval-rules
    :initarg :approval-rules
    :initform nil
    :reader behavior-approval-rules)

   (stop-conditions
    :initarg :stop-conditions
    :initform nil
    :reader behavior-stop-conditions)))
```

## 7.3 Default Behavior Boundaries

新建 Agent 默认采用：

- 只允许明确声明的任务类型。
- 只允许明确授权的 Tool 和 Skill。
- 默认只读访问。
- 禁止未经授权的外部副作用。
- 禁止自行修改安全策略。
- 禁止自行创建或扩大 Capability。
- 禁止超出预算继续执行。
- 禁止无限委派。
- 高风险操作必须经过审批。
- 无法确认执行边界时暂停。

## 7.4 Autonomy Profiles

定义五种自主执行配置：

| Profile | 名称 | 行为 |
|---|---|---|
| A0 | Observe | 只能读取和分析，不执行外部副作用 |
| A1 | Assist | 可以生成草稿和建议，等待人工确认 |
| A2 | Supervised | 在限定范围内执行，关键操作审批 |
| A3 | Bounded Autonomous | 在严格预算和策略范围内自主执行 |
| A4 | Restricted Critical | 仅允许少量预定义操作，其余全部需要人工审批 |

A4 并不代表 Agent 获得更高权限，而是表示在特定关键任务中采取更严格的治理模式。

Autonomy Profile 不能覆盖 RFC-0017 的授权约束。

## 7.5 Budget Controls

Agent 必须支持以下预算：

- 最大运行时间
- 最大模型调用次数
- 最大 Token 数量
- 最大工具调用次数
- 最大外部 API 成本
- 最大执行资源
- 最大并发任务数
- 最大委派深度
- 最大委派 Agent 数量
- 最大文件和数据访问范围

预算耗尽后，Agent 必须停止相关操作或进入人工审批流程。

不能自动通过增加预算来恢复执行。

## 7.6 Task Boundary

Agent 的任务范围必须在 Agent Run 或 Workflow 启动时建立。

任务范围至少包含：

- Task ID
- Task Owner
- Original Principal
- Objective
- Allowed Resources
- Allowed Actions
- Expected Outputs
- Time Budget
- Cost Budget
- Risk Profile
- Approval Requirements
- Stop Conditions

Agent 不得自行改变任务的核心目标，以此获取额外权限。

如果任务目标发生实质变化，应创建新的治理决策。

---

# 8. Human Oversight Framework

## 8.1 Human Oversight Modes

系统支持四种人工监督模式：

| Mode | 名称 | 说明 |
|---|---|---|
| H0 | No Active Review | 低风险任务自动运行，保留审计 |
| H1 | On-Demand Review | 达到指定条件时请求人工介入 |
| H2 | Mandatory Approval | 特定操作执行前必须审批 |
| H3 | Continuous Supervision | 关键任务需要持续人工监督 |

Human Oversight Mode 是监督要求，不是身份或权限等级。

## 8.2 Oversight Events

以下事件可以触发人工监督：

- 高风险操作。
- 超出预算。
- 访问敏感数据。
- 跨租户操作。
- 访问外部服务。
- 重要生产环境变更。
- 身份或权限变更。
- Agent 委派超出既定范围。
- Tool 输出与预期不一致。
- Agent 多次执行失败。
- 不确定的外部副作用。
- 任务目标发生重大变化。
- 检测到策略违规。

## 8.3 Human Oversight Object

```lisp
(defclass oversight-session ()
  ((id
    :initarg :id
    :reader oversight-session-id)

   (tenant-id
    :initarg :tenant-id
    :reader oversight-tenant-id)

   (agent-run-id
    :initarg :agent-run-id
    :reader oversight-agent-run-id)

   (oversight-mode
    :initarg :oversight-mode
    :reader oversight-mode)

   (trigger
    :initarg :trigger
    :reader oversight-trigger)

   (risk-assessment
    :initarg :risk-assessment
    :reader oversight-risk-assessment)

   (status
    :initarg :status
    :initform :active
    :accessor oversight-status)

   (reviewer-assignments
    :initarg :reviewer-assignments
    :initform nil
    :accessor oversight-reviewer-assignments)

   (created-at
    :initarg :created-at
    :reader oversight-created-at)

   (closed-at
    :initarg :closed-at
    :initform nil
    :accessor oversight-closed-at)))
```

## 8.4 Oversight Actions

人工监督者可以：

- Approve
- Reject
- Request Changes
- Narrow Scope
- Pause Agent
- Stop Agent Run
- Revoke Capability
- Revoke Delegation
- Require Additional Evidence
- Escalate to Security Administrator
- Escalate to Tenant Administrator

人工监督者不能仅凭一般审批权限解除平台级硬性禁止。

---

# 9. Approval Management

## 9.1 Approval Model

Approval 是一个绑定具体请求的、具有有效期的治理决定。

审批对象必须包含：

- Request ID
- Subject Principal
- Tenant
- Agent Run
- Resource
- Action
- Canonical Parameters
- Parameter Hash
- Risk Assessment
- Policy Version
- Capability Reference
- Delegation Chain
- Requested Constraints
- Expiration
- Approval Requirements

审批不是永久授权。

## 9.2 Approval Object

```lisp
(defclass approval-request ()
  ((id
    :initarg :id
    :reader approval-request-id)

   (tenant-id
    :initarg :tenant-id
    :reader approval-tenant-id)

   (requester
    :initarg :requester
    :reader approval-requester)

   (agent-run-id
    :initarg :agent-run-id
    :reader approval-agent-run-id)

   (action-request
    :initarg :action-request
    :reader approval-action-request)

   (parameter-hash
    :initarg :parameter-hash
    :reader approval-parameter-hash)

   (risk-assessment
    :initarg :risk-assessment
    :reader approval-risk-assessment)

   (policy-version
    :initarg :policy-version
    :reader approval-policy-version)

   (required-approvals
    :initarg :required-approvals
    :reader approval-required-approvals)

   (approval-records
    :initarg :approval-records
    :initform nil
    :accessor approval-records)

   (expires-at
    :initarg :expires-at
    :reader approval-expires-at)

   (status
    :initarg :status
    :initform :pending
    :accessor approval-status)))
```

## 9.3 Approval Decisions

支持：

- `:approved`
- `:rejected`
- `:changes-requested`
- `:expired`
- `:cancelled`
- `:revoked`

审批必须记录：

- Reviewer Identity
- Reviewer Role
- Decision
- Reason
- Timestamp
- Evidence
- Approval Scope
- Policy Version

## 9.4 Approval Types

| 类型 | 说明 |
|---|---|
| Single Approval | 单人审批 |
| Multi Approval | 多人审批 |
| Quorum Approval | 达到指定人数 |
| Sequential Approval | 按顺序审批 |
| Dual Control | 双人控制 |
| Separation of Duties | 发起人与审批人分离 |
| Escalation Approval | 升级审批 |

## 9.5 Separation of Duties

对于高风险操作，支持以下规则：

- 请求者不能批准自己的请求。
- Agent Owner 不一定拥有审批权限。
- Tenant Administrator 不能覆盖 Platform Hard Deny。
- Policy Author 不应独立完成生产策略发布。
- Security Administrator 的高权限操作需要额外审计。
- 关键策略变更可以要求双人审批。

## 9.6 Approval State Machine

```text
CREATED
   |
   v
PENDING
   |
   +----> APPROVED
   |
   +----> REJECTED
   |
   +----> CHANGES_REQUESTED
   |
   +----> EXPIRED
   |
   +----> CANCELLED
```

审批通过后，还必须进入：

```text
APPROVED
   |
   v
REVALIDATING
   |
   +----> INVALIDATED
   |
   v
EXECUTION_PERMIT_ISSUED
   |
   v
CONSUMED
```

`APPROVED` 不等于 `EXECUTED`。

## 9.7 Approval Binding

审批必须绑定不可变的操作请求。

以下任何变化都必须重新评估：

- 目标资源变化。
- 关键参数变化。
- 金额或资源规模变化。
- 外部接收方变化。
- Tool Provider 变化。
- Agent Identity 变化。
- Delegation Chain 变化。
- Capability 变化。
- Policy Version 发生安全相关变化。

请求参数必须经过规范化，然后计算参数摘要。

对于敏感数据，应使用适当的摘要和密钥管理方案，避免低熵敏感参数通过普通哈希被反向猜测。

## 9.8 Approval Timeout

审批超时必须默认拒绝或保持暂停。

不能因为审批人未及时响应，就自动放行。

## 9.9 Approval API

```lisp
(defgeneric create-approval-request
    (request governance-context))

(defgeneric submit-approval-decision
    (approval reviewer decision evidence))

(defgeneric validate-approval
    (approval action-request governance-context))

(defgeneric expire-approval
    (approval reason))

(defgeneric revoke-approval
    (approval reason))

(defgeneric list-pending-approvals
    (reviewer-context query))
```

---

# 10. Policy Lifecycle Management

## 10.1 Policy Lifecycle

Policy 必须采用正式生命周期管理。

```text
DRAFT
  |
  v
VALIDATING
  |
  v
TESTING
  |
  v
REVIEW_PENDING
  |
  v
APPROVED
  |
  v
STAGED
  |
  v
CANARY
  |
  v
ACTIVE
  |
  +----> DEPRECATED
  |
  +----> REVOKED
  |
  +----> ROLLED_BACK
```

失败状态：

- `VALIDATION_FAILED`
- `TEST_FAILED`
- `REVIEW_REJECTED`
- `APPROVAL_EXPIRED`
- `ACTIVATION_FAILED`
- `ROLLBACK_FAILED`

## 10.2 Policy Object

```lisp
(defclass governance-policy ()
  ((id
    :initarg :id
    :reader governance-policy-id)

   (name
    :initarg :name
    :reader governance-policy-name)

   (version
    :initarg :version
    :reader governance-policy-version)

   (policy-type
    :initarg :policy-type
    :reader governance-policy-type)

   (scope
    :initarg :scope
    :reader governance-policy-scope)

   (rules
    :initarg :rules
    :reader governance-policy-rules)

   (risk-profile
    :initarg :risk-profile
    :initform nil
    :reader governance-policy-risk-profile)

   (content-hash
    :initarg :content-hash
    :reader governance-policy-content-hash)

   (status
    :initarg :status
    :initform :draft
    :accessor governance-policy-status)

   (created-by
    :initarg :created-by
    :reader governance-policy-created-by)

   (approved-by
    :initarg :approved-by
    :initform nil
    :accessor governance-policy-approved-by)))
```

## 10.3 Policy Versioning

遵循 Semantic Versioning：

- Major：不兼容的治理行为变更。
- Minor：新增规则或新增约束能力。
- Patch：不改变治理语义的修复。

每个发布版本必须不可变。

Policy Alias：

- `latest`
- `stable`
- `canary`
- `previous`

只能作为发布通道，不能作为 Agent Run 的最终策略引用。

Agent Run 必须绑定精确的 Policy Version。

## 10.4 Policy Change Management

任何生产策略变更必须包含：

1. 变更原因。
2. 影响范围。
3. 风险评估。
4. 变更前后差异。
5. 测试结果。
6. 兼容性分析。
7. 审批记录。
8. 回滚方案。
9. 负责人。
10. 生效时间。

## 10.5 Policy Simulation

Policy 在进入生产环境前必须支持模拟。

模拟应回答：

- 新策略会允许哪些操作？
- 新策略会拒绝哪些操作？
- 哪些操作需要人工审批？
- 与旧策略相比，授权范围扩大了多少？
- 是否影响已有 Agent？
- 是否影响现有 Workflow？
- 是否存在潜在策略冲突？
- 是否引入跨租户访问风险？

模拟结果不得直接产生生产权限。

## 10.6 Policy Shadow Mode

支持 Shadow Mode：

- 新 Policy 接收真实请求上下文。
- 计算新 Policy 决策。
- 不影响当前生产执行决策。
- 对比旧 Policy 和新 Policy 的结果。
- 记录差异。
- 用于发现误拒绝和潜在误放行。

Shadow Mode 不得执行新策略独有的副作用。

## 10.7 Policy Rollout

支持：

- Development
- Staging
- Canary
- Production

Canary 可以按以下维度分流：

- Tenant
- Agent
- Agent Class
- Workflow
- Tool Category
- Runtime Group

生产发布必须设置明确的停止条件。

## 10.8 Policy Rollback

回滚必须恢复到一个已验证的策略版本。

但是：

- 已经撤销的凭证不能因策略回滚恢复。
- 已经撤销的 Capability 不能自动恢复。
- 紧急安全 Deny 不能因为普通策略回滚而被解除。
- 已执行的外部副作用不能通过策略回滚自动撤销。
- 回滚操作必须产生独立审计事件。

---

# 11. Governance Profiles

## 11.1 Purpose

Governance Profile 用于将一组风险规则、监督要求和行为边界组合成可复用配置。

例如：

- Personal Assistant Profile
- Research Agent Profile
- Coding Agent Profile
- Data Analysis Profile
- Production Operations Profile
- Financial Operations Profile
- Security Administration Profile

这些 Profile 是治理模板，不是权限授予对象。

## 11.2 Governance Profile Object

```lisp
(defclass governance-profile ()
  ((id
    :initarg :id
    :reader governance-profile-id)

   (name
    :initarg :name
    :reader governance-profile-name)

   (autonomy-profile
    :initarg :autonomy-profile
    :reader governance-autonomy-profile)

   (oversight-mode
    :initarg :oversight-mode
    :reader governance-oversight-mode)

   (risk-policy
    :initarg :risk-policy
    :reader governance-risk-policy)

   (behavior-boundary
    :initarg :behavior-boundary
    :reader governance-behavior-boundary)

   (approval-rules
    :initarg :approval-rules
    :reader governance-approval-rules)

   (budget-policy
    :initarg :budget-policy
    :reader governance-budget-policy)

   (policy-version
    :initarg :policy-version
    :reader governance-profile-policy-version)))
```

## 11.3 Profile Composition

```text
Platform Governance
        |
        v
Tenant Governance
        |
        v
Agent Governance Profile
        |
        v
Task Governance Profile
        |
        v
Action-specific Constraints
```

低层 Profile 只能进一步收紧高层限制。

## 11.4 Example Profiles

| Profile | 自主模式 | 监督模式 | 典型用途 |
|---|---|---|---|
| Research | A3 | H1 | 公开资料研究 |
| Coding | A2 | H1/H2 | 代码生成和受限测试 |
| Data Analysis | A3 | H1 | 非敏感数据分析 |
| Production Ops | A1/A2 | H2 | 生产运维 |
| Financial Ops | A1 | H2/H3 | 财务相关操作 |
| Security Admin | A0/A1 | H3 | 安全管理 |

实际权限仍然由 RFC-0017 决定。

---

# 12. Agent Action Governance

## 12.1 Governed Action

所有具有实际影响的 Agent 操作都必须具有统一的治理描述。

```lisp
(defclass governed-action ()
  ((id
    :initarg :id
    :reader governed-action-id)

   (principal
    :initarg :principal
    :reader governed-action-principal)

   (resource
    :initarg :resource
    :reader governed-action-resource)

   (action
    :initarg :action
    :reader governed-action-type)

   (parameters
    :initarg :parameters
    :reader governed-action-parameters)

   (risk-assessment
    :initarg :risk-assessment
    :initform nil
    :accessor governed-action-risk)

   (governance-decision
    :initarg :governance-decision
    :initform nil
    :accessor governed-action-decision)

   (approval-reference
    :initarg :approval-reference
    :initform nil
    :accessor governed-action-approval)

   (execution-permit
    :initarg :execution-permit
    :initform nil
    :accessor governed-action-permit)))
```

## 12.2 Action Categories

建议将操作分为：

- Read
- Compute
- Generate
- Modify
- Delete
- Publish
- Communicate
- Transfer
- Execute
- Delegate
- Configure
- Administer

具体风险由 Resource、Action 和 Context 共同决定。

## 12.3 Governance Enforcement Point

治理检查必须在执行入口进行，而不能只在 Agent Planner 中进行。

```text
Agent Planner
    |
    v
Tool Runtime
    |
    v
Governance Enforcement Point
    |
    +---- Authorization
    |
    +---- Risk Assessment
    |
    +---- Policy Evaluation
    |
    +---- Approval Validation
    |
    v
Execution Service
    |
    v
Execution Backend
```

对于 Memory、Artifact、Workflow 和 Agent Handoff，也必须在相应的资源访问入口设置治理检查。

## 12.4 No Hidden Side Effects

Tool 必须声明副作用。

例如：

```lisp
(define-tool publish-document
  (:effects (:external-write
             :irreversible
             :public-visible)

   :risk-minimum :high

   :approval-required t))
```

Tool 声明是风险评估输入，不能作为降低风险的依据。

运行时还应检查实际执行路径是否符合声明。

未知副作用必须按不确定风险处理，不能默认归入低风险。

---

# 13. Multi-Agent Governance

## 13.1 Governance Propagation

父 Agent 向子 Agent 委派任务时，必须同时传递治理上下文。

```text
Parent Agent
    |
    +---- Task Scope
    +---- Risk Profile
    +---- Governance Profile
    +---- Budget
    +---- Approval Constraints
    +---- Delegation Policy
    |
    v
Child Agent
```

子 Agent 不得通过自己的 Governance Profile 放宽父 Agent 的约束。

## 13.2 Risk Aggregation

多 Agent 工作流不能只评估单个 Tool 的风险。

还必须评估：

- 整体任务风险
- 多个子任务的累计风险
- 共享资源影响
- 委派链长度
- 多个外部副作用的组合
- 跨 Agent 数据流
- 汇总结果对外发布的影响

例如：

```text
Agent A:
  Read Internal Data

Agent B:
  Transform Data

Agent C:
  Publish Report
```

单独读取和转换可能风险较低，但最终公开发布可能属于高风险操作。

因此必须对 Workflow 整体和关键节点分别评估。

## 13.3 Anti-Fragmentation

Agent 不得通过拆分任务绕过风险控制。

例如：

```text
Transfer 1: $500
Transfer 2: $500
Transfer 3: $500
```

不能因为每次操作金额较小，就忽略累计金额和任务关联性。

Governance Manager 应支持：

- Task Correlation
- Cumulative Risk
- Cumulative Budget
- Shared Resource Scope
- Related Action Detection
- Approval Reuse Detection

关联操作的聚合规则必须明确，避免仅凭模糊相似性错误合并无关任务。

## 13.4 Approval Inheritance

子 Agent 可以继承父任务的治理约束，但不能自动继承父 Agent 的审批结果。

审批是否覆盖子 Agent 的具体操作，必须由 Approval Policy 明确规定，并且仍然要验证：

- 目标资源
- 操作参数
- 执行主体
- 委派关系
- 风险等级
- 审批有效期

## 13.5 Cross-Agent Stop Propagation

以下事件必须支持跨 Agent 传播：

- Parent Agent Suspended
- Parent Capability Revoked
- Delegation Revoked
- Tenant Suspended
- Workflow Cancelled
- Emergency Policy Activated

子 Agent 应在下一次安全检查时停止受影响操作。

对于正在执行的外部副作用，必须进入状态核实流程，不能盲目重复执行或假定已经撤销。

---

# 14. Long-Running Tasks and Durable Governance

## 14.1 Long-Running Governance

对于跨越数分钟、数小时甚至数天的 Agent Run 和 Workflow，治理状态不能只在启动时检查一次。

必须支持：

- Periodic Revalidation
- Policy Change Detection
- Capability Expiration
- Approval Expiration
- Budget Reconciliation
- Delegation Revocation
- Tenant Status Revalidation
- Human Intervention

## 14.2 Governance Checkpoints

建议在以下节点建立治理检查点：

1. Agent Run Start
2. Task Plan Accepted
3. Before Tool Invocation
4. Before External Side Effect
5. Before Workflow Handoff
6. Before Delegation
7. Before Data Export
8. Before Publishing
9. Before Irreversible Operation
10. Before Task Completion

## 14.3 Policy Update During Execution

Agent Run 可以绑定启动时的 Policy Snapshot，但必须同时遵守：

- 紧急 Deny。
- 身份撤销。
- Capability 撤销。
- Tenant 停用。
- 委派撤销。
- 适用的强制安全策略更新。

一般性非安全策略变更可以按照兼容性规则在后续执行节点生效。

系统必须明确区分：

- Snapshot-bound Policy
- Live Security Override
- Revocation State
- Pending Policy Update

## 14.4 Unknown Execution Outcome

如果外部操作已经提交，但系统没有收到明确结果：

```text
EXECUTION_UNKNOWN
       |
       v
RECONCILIATION_REQUIRED
       |
       +----> CONFIRMED_SUCCEEDED
       |
       +----> CONFIRMED_FAILED
       |
       +----> MANUAL_REVIEW
```

不得因为超时而自动重试可能造成重复副作用的操作。

这一机制与 RFC-0009 的持久化恢复机制和 RFC-0006 的 `INDETERMINATE` 执行语义保持一致。

---

# 15. Production Governance

## 15.1 Environment Model

定义：

- Development
- Test
- Staging
- Canary
- Production

每个环境具有独立 Governance Profile 和 Policy Binding。

生产环境必须具有更严格的：

- 身份验证
- 权限管理
- 审批要求
- 风险阈值
- 执行隔离
- 审计保留
- 变更控制

## 15.2 Production Agent Registration

生产 Agent 必须完成：

1. Agent Identity 注册。
2. Tenant 绑定。
3. Agent Owner 指定。
4. Governance Profile 绑定。
5. Behavior Boundary 配置。
6. Capability Policy 绑定。
7. Tool 和 Skill 审核。
8. 风险评估。
9. 测试验证。
10. 生产发布审批。

## 15.3 Production Release

Agent Definition、Skill、Tool、Workflow 和 Policy 的生产发布必须具有独立版本和发布记录。

发布流程：

```text
DEVELOPMENT
     |
     v
VALIDATION
     |
     v
SECURITY TEST
     |
     v
STAGING
     |
     v
APPROVAL
     |
     v
CANARY
     |
     v
PRODUCTION
```

Agent Definition 更新不能自动扩大现有 Agent Identity 的权限。

## 15.4 Production Guardrails

生产环境必须支持：

- Agent Allowlist
- Tool Allowlist
- Skill Allowlist
- Model Allowlist
- Execution Profile Allowlist
- Network Egress Policy
- Data Classification Policy
- Budget Limits
- Approval Requirements
- Emergency Deny
- Rate Limits
- Concurrency Limits

## 15.5 Change Management

生产环境变更必须记录：

- Change ID
- Change Owner
- Target Environment
- Affected Agents
- Affected Tenants
- Policy Version
- Risk Assessment
- Approval Record
- Deployment Result
- Rollback Reference

高风险变更应支持双人审批和变更窗口。

## 15.6 Production Readiness

Agent 进入生产环境前，必须提供：

- 明确的业务责任人。
- 明确的安全责任人。
- 已验证的行为边界。
- 已验证的工具和技能。
- 已测试的失败处理。
- 已配置的预算和限流。
- 已配置的紧急停止机制。
- 可观测的运行指标。
- 可审计的操作记录。
- 可执行的回滚方案。

---

# 16. Emergency Control

## 16.1 Emergency Controls

平台必须提供以下控制：

| Control | 作用 |
|---|---|
| Pause Agent | 暂停 Agent |
| Stop Agent Run | 停止某次执行 |
| Freeze Workflow | 冻结 Workflow |
| Disable Tool | 禁用 Tool |
| Disable Skill | 禁用 Skill |
| Revoke Capability | 撤销权限 |
| Revoke Delegation | 撤销委派 |
| Suspend Tenant | 暂停 Tenant |
| Emergency Deny | 发布紧急拒绝规则 |
| Runtime Isolation | 隔离 Runtime |

## 16.2 Kill Switch Levels

定义：

- K0：单个 Tool 或 Skill。
- K1：单个 Agent Run。
- K2：单个 Agent。
- K3：Tenant。
- K4：Runtime Group。
- K5：整个 Platform。

## 16.3 Emergency Control State Machine

```text
NORMAL
   |
   v
ALERTED
   |
   v
CONTAINMENT
   |
   v
INVESTIGATION
   |
   v
REMEDIATION
   |
   v
VALIDATION
   |
   v
RECOVERY
   |
   v
NORMAL
```

## 16.4 Emergency Authority

紧急控制权限应由独立 Governance Policy 管理。

必须明确：

- 谁可以触发紧急暂停。
- 谁可以撤销身份和 Capability。
- 谁可以发布 Emergency Deny。
- 谁可以解除暂停。
- 是否需要双人确认。
- 哪些操作允许单人紧急执行。
- 恢复前需要哪些验证。

紧急停止可以采用快速单人触发，但恢复生产必须经过更严格的检查和审批。

## 16.5 Emergency Execution Semantics

暂停 Agent 不一定能够立即停止已经提交给外部系统的操作。

因此系统必须区分：

- 未开始的操作：直接阻止。
- 尚未提交的操作：尝试取消。
- 已提交的操作：查询执行状态。
- 无法确定状态的操作：进入人工核查。
- 可补偿操作：按照明确的补偿流程处理。

不得将“停止 Agent”描述为“撤销所有已产生的外部副作用”。

---

# 17. Governance DSL

## 17.1 New DSL Forms

扩展 RFC-0008：

- `define-governance-profile`
- `define-risk-policy`
- `define-approval-policy`
- `define-oversight-policy`
- `define-behavior-boundary`
- `define-production-guardrail`
- `define-emergency-policy`
- `define-change-policy`
- `define-governance-test`

## 17.2 Define Governance Profile

```lisp
(define-governance-profile research-agent
  (:id "governance:research-agent"
   :autonomy :bounded-autonomous
   :oversight :on-demand-review

   :risk-policy "risk:research-default"

   :behavior-boundary
   (:tasks (:research :summarize :analyze)
    :tools (:public-search :document-reader)
    :external-effects nil
    :memory-scope :authorized
    :max-delegation-depth 2)

   :budget
   (:max-runtime 1800
    :max-model-calls 100
    :max-tool-calls 50
    :max-cost 5.0)

   :approval-policy
   "approval:research-default"))
```

## 17.3 Define Risk Policy

```lisp
(define-risk-policy production-risk
  (:id "risk:production-default"

   :rules
   ((:resource :production-database
     :action (:write :delete)
     :minimum-risk :high)

    (:resource :external-communication
     :action :publish
     :minimum-risk :high)

    (:resource :security-policy
     :action (:modify :publish)
     :risk :critical)

    (:resource :public-data
     :action :read
     :risk :low))))
```

## 17.4 Define Approval Policy

```lisp
(define-approval-policy production-approval
  (:id "approval:production"

   :rules
   ((:risk :low
     :decision :auto-allow)

    (:risk :moderate
     :decision :single-approval)

    (:risk :high
     :decision :dual-approval
     :separation-of-duties t)

    (:risk :critical
     :decision :restricted
     :approval-required t
     :security-review t))))
```

这里的 `:critical` 规则并不意味着可以通过双人审批解除任何禁止操作。明确禁止的行为仍然必须拒绝。

## 17.5 Define Behavior Boundary

```lisp
(define-behavior-boundary coding-agent
  (:id "boundary:coding-agent"

   :allowed-tasks
   (:code-analysis
    :code-generation
    :unit-testing)

   :allowed-tools
   (:repository-read
    :local-test
    :static-analysis)

   :denied-actions
   (:production-deploy
    :secret-export
    :security-policy-modify)

   :execution
   (:profile :restricted
    :network :deny-by-default)

   :approval
   (:external-write :required
    :production-change :required)))
```

## 17.6 Define Governance Test

```lisp
(define-governance-test production-boundary-test
  (:profile "governance:production"

   :cases
   ((:action :production-database-write
     :expected :require-approval)

    (:action :read-public-document
     :expected :allow)

    (:action :modify-security-policy
     :expected :deny)

    (:action :export-secret
     :expected :deny))))
```

DSL 只负责定义和验证治理对象，不直接执行生产变更或签发 Capability。

---

# 18. Common Lisp APIs

## 18.1 Governance Manager

```lisp
(defclass governance-manager ()
  ((policy-manager
    :initarg :policy-manager
    :reader governance-policy-manager)

   (risk-engine
    :initarg :risk-engine
    :reader governance-risk-engine)

   (approval-manager
    :initarg :approval-manager
    :reader governance-approval-manager)

   (oversight-manager
    :initarg :oversight-manager
    :reader governance-oversight-manager)

   (boundary-manager
    :initarg :boundary-manager
    :reader governance-boundary-manager)

   (production-manager
    :initarg :production-manager
    :reader governance-production-manager)

   (emergency-manager
    :initarg :emergency-manager
    :reader governance-emergency-manager)))
```

## 18.2 Policy APIs

```lisp
(defgeneric create-policy
    (definition context))

(defgeneric validate-policy
    (policy context))

(defgeneric simulate-policy
    (policy simulation-context))

(defgeneric submit-policy-for-review
    (policy reviewer-context))

(defgeneric approve-policy
    (policy approval-context))

(defgeneric activate-policy
    (policy deployment-context))

(defgeneric rollback-policy
    (policy target-version context))

(defgeneric revoke-policy
    (policy reason))
```

## 18.3 Risk APIs

```lisp
(defgeneric classify-risk
    (action context))

(defgeneric assess-risk
    (action context))

(defgeneric aggregate-risk
    (actions context))

(defgeneric reassess-risk
    (assessment changes context))
```

## 18.4 Oversight APIs

```lisp
(defgeneric create-oversight-session
    (agent-run trigger context))

(defgeneric request-human-review
    (action assessment context))

(defgeneric pause-agent-run
    (agent-run reason context))

(defgeneric resume-agent-run
    (agent-run authorization context))

(defgeneric terminate-agent-run
    (agent-run reason context))
```

## 18.5 Emergency APIs

```lisp
(defgeneric activate-emergency-control
    (target control-level reason context))

(defgeneric revoke-emergency-control
    (control authorization context))

(defgeneric inspect-emergency-status
    (target context))

(defgeneric validate-recovery-readiness
    (target recovery-context))
```

---

# 19. Persistence Model

## 19.1 PostgreSQL Tables

建议增加：

| Table | 用途 |
|---|---|
| `governance_profiles` | 治理配置 |
| `governance_profile_versions` | 配置版本 |
| `behavior_boundaries` | Agent 行为边界 |
| `risk_policies` | 风险策略 |
| `risk_assessments` | 风险评估 |
| `risk_factors` | 风险因素 |
| `approval_policies` | 审批策略 |
| `approval_requests` | 审批请求 |
| `approval_records` | 审批结果 |
| `oversight_sessions` | 人工监督会话 |
| `oversight_events` | 人工监督事件 |
| `governance_policies` | 治理策略 |
| `governance_policy_versions` | 策略版本 |
| `policy_reviews` | 策略评审 |
| `policy_simulations` | 策略模拟 |
| `policy_deployments` | 策略发布 |
| `policy_rollbacks` | 策略回滚 |
| `production_changes` | 生产变更 |
| `emergency_controls` | 紧急控制记录 |
| `governance_audit_events` | 治理审计 |
| `agent_budget_usage` | Agent 预算使用 |

## 19.2 Persistence Requirements

必须支持：

- Policy Version 不可变。
- Approval Request 不可变。
- Approval Decision 追加记录。
- Risk Assessment 保留历史版本。
- Governance Profile 版本化。
- Emergency Control 状态持久化。
- Agent Run 恢复时重新验证安全上下文。
- 策略发布和 Outbox Event 原子提交。
- 审批和执行状态可独立恢复。

## 19.3 Approval Consistency

审批系统必须采用持久化状态机。

不允许只使用 Runtime 内存中的 Boolean 标记来表示审批成功。

Approval Request 和 Approval Decision 必须能够在 Runtime 重启后恢复。

---

# 20. Events and Audit

## 20.1 Event Types

```text
governance.profile.created
governance.profile.updated
governance.profile.activated

behavior.boundary.created
behavior.boundary.updated
behavior.boundary.violation

risk.assessed
risk.reassessed
risk.threshold.exceeded

approval.requested
approval.approved
approval.rejected
approval.expired
approval.revoked
approval.invalidated
approval.consumed

oversight.session.created
oversight.review.requested
oversight.agent.paused
oversight.agent.resumed
oversight.agent.terminated

policy.created
policy.validated
policy.tested
policy.reviewed
policy.approved
policy.staged
policy.activated
policy.deprecated
policy.revoked
policy.rolled_back

production.change.requested
production.change.approved
production.change.deployed
production.change.failed
production.change.rolled_back

emergency.control.activated
emergency.control.propagated
emergency.control.released
emergency.recovery.validated
```

## 20.2 Audit Fields

每条治理事件至少包含：

```text
event_id
tenant_id
timestamp
actor_principal_id
subject_principal_id
agent_run_id
resource_id
action
risk_level
risk_assessment_id
governance_profile_version
policy_version
approval_request_id
approval_decision
execution_permit_id
correlation_id
causation_id
trace_id
environment
```

## 20.3 Audit Requirements

治理审计必须能够回答：

- 谁发起了操作？
- 哪个 Agent 执行了操作？
- 当时适用哪个 Policy Version？
- 为什么被允许或拒绝？
- 是否经过人工审批？
- 谁批准了操作？
- 批准的具体参数是什么？
- 最终是否执行成功？
- 是否发生了副作用？
- 是否触发紧急控制？
- 是否发生了策略变更？

审计记录采用追加式设计，不能由 Agent 或普通管理员直接修改。

---

# 21. Security and Abuse Prevention

## 21.1 Governance Threat Model

| 威胁 | 防御 |
|---|---|
| Agent Prompt Injection | 外部 Policy Enforcement |
| Approval Bypass | Approval Binding |
| Task Fragmentation | Cumulative Risk Aggregation |
| Delegation Abuse | Governance Propagation |
| Policy Tampering | Versioning and Separation of Duties |
| Malicious Policy Update | Simulation and Review |
| Approval Replay | One-time Execution Permit |
| Stale Approval | Expiration and Revalidation |
| Risk Underclassification | Deterministic Minimum Risk Rules |
| Agent Self-Approval | Principal Separation |
| Emergency Control Bypass | Independent Enforcement Points |
| Budget Evasion | Durable Budget Accounting |
| Workflow Side-effect Bypass | Per-node Governance Checks |
| Runtime Restart Bypass | Durable Governance State |

## 21.2 Policy Injection Protection

Policy 必须是受控的结构化对象。

以下内容不能直接成为有效治理策略：

- Agent 自然语言指令。
- Skill Description。
- Tool Description。
- 外部 MCP 返回的策略建议。
- 模型生成的审批结果。
- 未经过验证的 Marketplace Policy Package。

Agent 可以提出 Policy Change Request，但不能自行激活策略。

## 21.3 Approval Abuse Prevention

必须防止：

- 重复消费审批。
- 修改参数后复用审批。
- 使用其他 Agent 的审批。
- 将某次审批转移到其他 Tenant。
- 超过审批有效期继续执行。
- 利用并发重复提交同一审批。
- 将审批用于未经批准的资源。

Execution Permit 应具有唯一 ID、明确的调用范围和一次性或受控消费语义。

## 21.4 Risk Manipulation Protection

风险评估不能完全依赖 Tool 自报的风险等级。

Risk Engine 应从 Resource Classification、Action Semantics、Execution Context 和历史行为中独立计算风险下限。

对于未知或无法验证的操作，应进入更严格的治理路径。

---

# 22. Error Conditions and Restarts

## 22.1 Conditions

```text
governance-error
governance-policy-invalid
governance-policy-conflict
governance-policy-unavailable
governance-policy-not-approved
governance-policy-activation-failed

risk-assessment-failed
risk-classification-unknown
risk-threshold-exceeded
risk-reassessment-required

behavior-boundary-violation
behavior-budget-exceeded
behavior-scope-exceeded

approval-required
approval-not-found
approval-invalid
approval-expired
approval-revoked
approval-parameter-mismatch
approval-reviewer-unauthorized
approval-separation-of-duties-violation

oversight-required
oversight-session-expired
oversight-review-unavailable

production-change-denied
production-release-blocked
production-rollback-failed

emergency-control-active
emergency-recovery-denied
governance-state-indeterminate
```

## 22.2 Restarts

可以支持：

- `request-human-approval`
- `narrow-action-scope`
- `reduce-budget`
- `reassess-risk`
- `select-approved-policy-version`
- `retry-policy-validation`
- `pause-agent-run`
- `terminate-agent-run`
- `rollback-policy`
- `enter-manual-review`

不能通过 Restart 绕过硬性 Deny、审批要求或身份授权检查。

---

# 23. Observability and Governance Dashboard

## 23.1 Metrics

```text
governance_decision_total
governance_decision_denied_total
governance_decision_approval_required_total

risk_assessment_total
risk_assessment_failure_total
risk_level_distribution

approval_request_total
approval_pending_total
approval_approved_total
approval_rejected_total
approval_expired_total
approval_latency_seconds

behavior_boundary_violation_total
agent_budget_exceeded_total

policy_activation_total
policy_rollback_total
policy_simulation_total
policy_test_failure_total

production_release_total
production_release_failure_total

emergency_control_total
emergency_propagation_latency_seconds
```

指标应避免直接使用高基数的 Agent ID、Approval ID 或 Resource ID 作为默认标签。

## 23.2 Governance Dashboard

Workbench 应提供：

1. Governance Overview
2. Agent Autonomy Profiles
3. Risk Distribution
4. Pending Approvals
5. Approval History
6. Agent Behavior Boundary
7. Budget Usage
8. Policy Registry
9. Policy Diff
10. Policy Simulation
11. Policy Deployment
12. Production Change History
13. Emergency Control Status
14. Governance Audit Explorer
15. Cross-Agent Governance Graph

## 23.3 Explainability

每个 Governance Decision 必须提供结构化解释：

```text
Decision: REQUIRE_APPROVAL

Principal:
  agent:production-operator

Action:
  production.database.write

Risk:
  R3 - HIGH

Reason:
  Production resource modification

Applicable Policy:
  policy:production-write@2.1.0

Required Approval:
  Dual Approval

Constraints:
  - Specific database only
  - Specific table scope
  - Maximum transaction size
  - Execution permit expires in 5 minutes
```

解释内容必须基于实际策略和决策记录，不能由模型事后编造。

---

# 24. Testing and Reliability

所有测试纳入 RFC-0014 的统一测试体系。

## 24.1 Unit Tests

- Risk Classification
- Risk Aggregation
- Behavior Boundary
- Budget Enforcement
- Approval Binding
- Approval Expiration
- Approval Quorum
- Policy Versioning
- Policy Rollback
- Governance Profile Resolution
- Emergency Control State

## 24.2 Integration Tests

- Agent Tool Invocation Governance
- Workflow Node Governance
- Cross-Agent Approval
- Capability and Approval Integration
- Policy Update During Agent Run
- Runtime Recovery During Approval
- Production Canary
- Emergency Revocation
- Budget Accounting
- Long-running Agent Revalidation

## 24.3 Mandatory Security Tests

至少验证：

1. Agent 无法执行硬性 Deny 操作。
2. Agent 不能自行批准自己的请求。
3. Agent 不能通过修改参数复用审批。
4. Agent 不能通过拆分操作绕过累计风险限制。
5. Agent 不能通过委派绕过父任务约束。
6. 子 Agent 不能降低父 Agent 风险要求。
7. 审批过期后不能执行。
8. 审批撤销后不能执行。
9. Policy 变更不能静默影响未确认的生产发布。
10. Shadow Policy 不能产生生产副作用。
11. Rollback 不能恢复已撤销的 Capability。
12. 紧急 Deny 不受普通策略回滚影响。
13. Runtime 重启不能跳过审批。
14. Workflow 恢复时必须重新验证关键治理条件。
15. 未知副作用不能自动按照低风险执行。
16. Budget 耗尽不能通过重启 Runtime 清零。
17. 人工审批不能替代身份和授权检查。
18. 高风险审批必须遵守职责分离。
19. 生产策略发布必须经过规定审批。
20. Emergency Control 释放必须经过恢复验证。

---

# 25. ASDF Module Structure

建议增加：

```text
ailisp-harness/
  src/
    governance/
      package.lisp
      governance-manager.lisp
      governance-context.lisp
      governance-profile.lisp

    risk/
      package.lisp
      risk-model.lisp
      risk-classifier.lisp
      risk-engine.lisp
      risk-aggregation.lisp

    oversight/
      package.lisp
      oversight-session.lisp
      oversight-manager.lisp
      reviewer-routing.lisp

    approval/
      package.lisp
      approval-request.lisp
      approval-policy.lisp
      approval-manager.lisp
      approval-validation.lisp

    policy-lifecycle/
      package.lisp
      policy-registry.lisp
      policy-versioning.lisp
      policy-simulation.lisp
      policy-deployment.lisp
      policy-rollback.lisp

    behavior/
      package.lisp
      behavior-boundary.lisp
      autonomy-profile.lisp
      budget-enforcement.lisp

    production/
      package.lisp
      production-governance.lisp
      change-management.lisp
      release-guardrails.lisp

    emergency/
      package.lisp
      emergency-control.lisp
      kill-switch.lisp
      recovery-validation.lisp

    governance-dsl/
      package.lisp
      governance-macros.lisp
      risk-macros.lisp
      approval-macros.lisp

  tests/
    risk-tests.lisp
    approval-tests.lisp
    policy-lifecycle-tests.lisp
    behavior-boundary-tests.lisp
    production-governance-tests.lisp
    emergency-control-tests.lisp
    governance-security-tests.lisp
```

ASDF Systems：

```text
ailisp-harness-governance
ailisp-harness-risk
ailisp-harness-oversight
ailisp-harness-approval
ailisp-harness-policy-lifecycle
ailisp-harness-behavior
ailisp-harness-production-governance
ailisp-harness-emergency
ailisp-harness-governance-dsl
ailisp-harness-governance-tests
```

依赖原则：

- Risk Engine 不依赖具体模型提供方。
- Approval Manager 不依赖 Agent Prompt。
- Policy Lifecycle 不直接调用 Execution Backend。
- Emergency Control 可以调用 RFC-0017 的 Capability Revocation 接口。
- Governance Manager 不直接执行 Tool。
- Human Oversight 不直接操作数据库或修改 Capability。
- Policy Engine 不依赖 Marketplace。
- 生产发布通过受控的 Deployment Service 执行。

---

# 26. Implementation Roadmap

## Phase 1：Governance Foundation

实现：

- Governance Manager
- Governance Profile
- Behavior Boundary
- 基础 Policy Registry
- Governance Decision
- 基础审计

目标：建立 Agent 行为边界和治理入口。

## Phase 2：Risk Engine

实现：

- Risk Classification
- Risk Dimensions
- Risk Levels
- Rule-based Risk Engine
- Risk Aggregation
- Risk Reassessment

目标：让所有重要操作拥有统一风险分类。

## Phase 3：Human Approval

实现：

- Approval Request
- Reviewer Assignment
- Approval State Machine
- Approval Binding
- Multi Approval
- Approval Expiration
- Execution Permit

目标：形成可恢复、可审计的人工审批流程。

## Phase 4：Policy Lifecycle

实现：

- Policy Versioning
- Validation
- Simulation
- Shadow Mode
- Approval
- Canary
- Activation
- Rollback

目标：建立安全的策略发布机制。

## Phase 5：Production Governance

实现：

- Production Guardrails
- Agent Release Gate
- Change Management
- Budget Enforcement
- Long-running Revalidation
- Emergency Control

目标：支持生产级 Agent 治理。

## Phase 6：Advanced Governance

实现：

- Multi-Agent Risk Aggregation
- Cross-Agent Governance
- Governance Explainability
- Policy Conflict Analysis
- Advanced Workbench
- Governance Analytics

目标：支持复杂 Agent 系统的持续治理。

---

# 27. Acceptance Criteria

第一版实现至少满足以下验收条件：

| # | 验收条件 |
|---:|---|
| 1 | 所有生产 Agent 绑定 Governance Profile |
| 2 | 所有 Agent 具有 Behavior Boundary |
| 3 | 支持 A0～A4 自主模式 |
| 4 | 支持 H0～H3 人工监督模式 |
| 5 | 支持 R0～R4 风险分级 |
| 6 | Risk Level 不等同于 Authorization |
| 7 | 硬性禁止操作始终拒绝 |
| 8 | 风险评估支持多维度 |
| 9 | 支持风险下限规则 |
| 10 | 支持风险重新评估 |
| 11 | 支持 Workflow 整体风险评估 |
| 12 | 支持跨 Agent 风险约束传播 |
| 13 | 支持累计风险和预算 |
| 14 | 支持任务拆分检测 |
| 15 | 支持人工审批请求 |
| 16 | 支持单人审批 |
| 17 | 支持多人审批 |
| 18 | 支持职责分离 |
| 19 | 审批绑定精确参数 |
| 20 | 参数变化导致审批失效 |
| 21 | 审批超时默认不放行 |
| 22 | 审批状态可以持久化恢复 |
| 23 | Approval 与 Execution Permit 分离 |
| 24 | Execution Permit 支持撤销 |
| 25 | Policy 支持完整生命周期 |
| 26 | Policy Version 不可变 |
| 27 | 支持 Policy Simulation |
| 28 | 支持 Shadow Mode |
| 29 | 支持 Canary Release |
| 30 | 支持 Policy Rollback |
| 31 | 支持紧急安全策略 |
| 32 | 紧急 Deny 不受普通回滚影响 |
| 33 | 支持 Agent Pause 和 Terminate |
| 34 | 支持 Workflow Freeze |
| 35 | 支持 Tenant 级紧急暂停 |
| 36 | 支持 Runtime Group 级控制 |
| 37 | 支持预算持久化 |
| 38 | Runtime 重启不能重置预算 |
| 39 | 长任务支持周期性安全检查 |
| 40 | 支持未知执行结果核查 |
| 41 | 支持生产发布审批 |
| 42 | 生产变更具有回滚方案 |
| 43 | 治理决策具有可解释记录 |
| 44 | 所有审批和策略变更可审计 |
| 45 | Governance 测试纳入 CI/CD |
| 46 | 安全测试失败阻止生产发布 |
| 47 | Agent 不能修改 Governance Policy |
| 48 | Agent 不能绕过人工审批 |
| 49 | Agent 不能通过委派扩大权限 |
| 50 | Emergency Control 恢复必须经过验证 |

---

# 28. Performance and Operational Requirements

治理检查不能成为 Agent 系统的主要性能瓶颈，但不能以牺牲安全一致性为代价。

建议：

| 操作 | 工程目标 |
|---|---:|
| 本地 Behavior Boundary 检查 P95 | 5 ms 以内 |
| 本地风险规则评估 P95 | 10 ms 以内 |
| 本地 Policy Evaluation P95 | 10 ms 以内 |
| 审批状态查询 P95 | 30 ms 以内 |
| 审批持久化 P95 | 50 ms 以内 |
| 紧急暂停传播 | 目标 5 秒以内 |
| 治理事件审计 | 异步 Outbox，保证持久化 |

这些数值是初始基准目标，需要通过实际负载测试验证。

## 28.1 Cache Rules

Policy 和 Governance Profile 可以缓存，但缓存必须包含：

- Tenant ID
- Policy Version
- Governance Profile Version
- Runtime Epoch
- Revocation Epoch

紧急 Deny、Capability 撤销和审批失效必须具有独立的实时检查机制。

## 28.2 Backpressure

当审批服务或治理服务过载时：

- 低风险无副作用读取可以按照明确的安全策略继续。
- 高风险操作必须暂停。
- 未完成审批不能进入执行。
- 审计事件不能静默丢弃。
- Emergency Control 不应依赖普通 Agent Task Queue。

---

# 29. Architectural Decisions

## AD-001：Governance Is Independent from Authorization

授权解决能否执行，治理解决是否允许在当前风险和组织规则下执行。

## AD-002：Risk-Based Autonomy

Agent 自主程度必须与风险相匹配。

## AD-003：Human Approval Is a Durable Workflow

审批不是一个简单 Boolean，而是具有状态、参数绑定、有效期和审计的持久化工作流。

## AD-004：Approval Does Not Replace Capability

人工审批不能取代 RFC-0017 的身份和授权机制。

## AD-005：Policy Is Immutable After Publication

策略发布后不可直接修改，任何修改都必须创建新版本。

## AD-006：Policy Simulation Before Production

生产策略变更必须经过验证和模拟。

## AD-007：Emergency Deny Has Higher Precedence

紧急安全拒绝不能被普通策略回滚或低优先级配置覆盖。

## AD-008：Governance Applies to Every Side Effect

任何外部副作用都必须在执行入口接受治理检查。

## AD-009：Multi-Agent Governance Is Cumulative

多 Agent 任务必须考虑整体风险、累计预算和委派链。

## AD-010：Long-Running Agents Require Continuous Revalidation

长时间运行的 Agent 不能只依赖启动时的安全检查。

## AD-011：Lisp DSL Is Declarative

Governance DSL 只声明规则，不直接执行策略发布和权限变更。

## AD-012：Modular Monolith First

第一版采用 SBCL、CLOS 和 PostgreSQL 实现模块化单体，避免过早引入独立策略服务、审批微服务或复杂事件基础设施。

---

# 30. Final Architecture

RFC-0018 完成后，整个 Agent Harness 将形成三层安全与治理体系：

```text
+------------------------------------------------------+
|                  Governance Plane                   |
|                                                      |
| Governance Manager                                   |
| Risk Engine                                          |
| Human Oversight                                      |
| Approval Manager                                     |
| Policy Lifecycle                                     |
| Behavior Boundaries                                  |
| Production Governance                                |
| Emergency Control                                    |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|              Identity and Trust Plane                |
|                                                      |
| Identity Registry                                    |
| Principal Registry                                   |
| Authentication                                      |
| Tenant Isolation                                     |
| Authorization Engine                                 |
| Capability Manager                                   |
| Delegation Manager                                   |
| Trust Engine                                         |
| Federation                                           |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                    Agent Runtime                     |
|                                                      |
| Agent | Team | Workflow | Skill | Tool | Memory       |
|                                                      |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                 Execution and Data Plane             |
|                                                      |
| Tool Runtime                                         |
| Execution Backend                                    |
| Memory Storage                                       |
| Artifact Storage                                     |
| External Services                                    |
+----------------------------+-------------------------+
                             |
                             v
                  Observability and Audit
```

最终治理闭环：

```text
Define Behavior Boundary
          |
          v
Identify Principal
          |
          v
Authorize Action
          |
          v
Assess Risk
          |
          v
Evaluate Governance Policy
          |
          +---- DENY
          |
          +---- REQUIRE APPROVAL
          |          |
          |          v
          |    Human Decision
          |          |
          |          v
          |    Revalidation
          |
          v
    Execution Permit
          |
          v
       Execute
          |
          v
   Verify Outcome
          |
          v
    Audit and Review
          |
          v
  Policy Improvement
```

**RFC-0018 的核心成果是建立 Agent 的可控自主性：Agent 可以在明确的身份、权限、风险、预算和行为边界内自主工作；当行为超出边界时，系统能够可靠地暂停、审批、限制或终止执行，并完整保留决策依据和责任链。**

它与 RFC-0017 的分工是：

- RFC-0017：确定谁是谁、谁能做什么、权限如何委派。
- RFC-0018：确定什么行为可以自主执行、什么行为需要审批、什么行为必须禁止，以及这些规则如何安全地进入生产环境。
