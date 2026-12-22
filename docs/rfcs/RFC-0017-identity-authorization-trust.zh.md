# RFC-0017：Agent Identity, Authorization and Trust Management

**Agent 身份、授权与信任管理规范**

| 属性 | 内容 |
|---|---|
| RFC 编号 | RFC-0017 |
| 标题 | Agent Identity, Authorization and Trust Management |
| 状态 | Draft |
| 版本 | 0.1.0 |
| 创建日期 | 2026-12-22 |
| 适用范围 | Common Lisp-native Agent Harness |
| 依赖规范 | RFC-0001 ～ RFC-0016 |
| 核心模块 | Identity、Authorization、Trust、Tenant、Delegation、Governance |

---

# 1. Abstract

本 RFC 定义 Agent Harness 的统一身份、授权和信任管理体系，解决多 Agent、多租户、跨插件、跨 Runtime、跨执行环境以及跨组织协作场景中的主体识别、权限控制和责任追踪问题。

随着 Agent 系统从单 Agent 工具调用发展为多 Agent 协作、动态任务委派、Skill 组合和外部能力接入，传统以用户身份或 API Key 为中心的授权模型已经不足以描述复杂的 Agent 执行关系。

系统必须能够回答以下问题：

1. 当前执行操作的主体究竟是谁？
2. Agent 代表哪个用户、租户或上级 Agent 执行任务？
3. Agent 获得的权限来自哪里？
4. Agent 是否可以将权限委派给其他 Agent？
5. 子 Agent 的权限是否受到父 Agent 和原始用户授权的约束？
6. 一个 Agent 能否访问另一个 Agent 的 Memory、Tool、Skill 和 Artifact？
7. 不同租户之间如何实现身份和资源隔离？
8. 外部 Agent、Plugin、Tool Provider 和 Marketplace Publisher 应如何建立信任关系？
9. Agent 身份被撤销、租户被停用或权限发生变化时，如何处理正在执行的任务？
10. 如何对每一次授权、委派和跨 Agent 访问进行审计？

本 RFC 建立以下统一模型：

- **Identity**：识别用户、Agent、Runtime、Plugin、Tool Provider 和外部服务等主体。
- **Principal**：参与授权决策的安全主体。
- **Tenant**：定义数据和资源隔离边界。
- **Authorization**：决定主体是否能够执行特定操作。
- **Capability**：表达经过授权的有限操作能力。
- **Delegation**：允许主体在受限范围内将部分权限委派给其他主体。
- **Trust**：评估主体、发行者、软件包、服务和执行环境的可信程度。
- **Governance**：管理身份生命周期、授权策略、信任策略和跨 Agent 协作规则。

核心原则：

> 身份证明主体是谁，授权决定主体能做什么，信任决定系统在什么条件下接受主体及其行为，委派决定权限如何在主体之间受限传递。

Agent 不能自行声明身份、创建权限、提升信任等级或扩大委派范围。

---

# 2. Motivation

## 2.1 现有 Agent 架构面临的问题

RFC-0001 ～ RFC-0016 已经建立了 Agent Runtime、Tool、Plugin、Memory、Workflow、Execution、Skill 和 Marketplace 等基础设施。

但这些模块需要一个统一的安全主体体系。

例如：

```text
Human User
    |
    v
Tenant
    |
    v
Agent A
    |
    +---- Skill: Research
    |
    +---- Tool: Web Search
    |
    +---- Delegate Task
              |
              v
           Agent B
              |
              +---- Skill: Data Analysis
              |
              +---- Tool: Python Execution
```

这里存在多个不同的安全主体：

- 人类用户
- Tenant
- Agent A
- Agent B
- Tool Provider
- Execution Backend
- Plugin
- 外部 MCP Server

如果没有统一身份和授权体系，就容易出现以下问题：

| 问题 | 风险 |
|---|---|
| Agent 使用共享 API Key | 无法准确识别实际调用主体 |
| 子 Agent 继承父 Agent 全部权限 | 权限扩散和越权 |
| Agent 仅凭名称识别其他 Agent | 身份冒充 |
| 多租户共享 Registry | 租户间信息泄漏 |
| Skill 声明自己需要某权限便自动获得权限 | 权限自授 |
| 外部 MCP Server 未验证身份 | 恶意服务冒充 |
| Agent 之间共享 Memory | 数据越权访问 |
| 权限撤销后已有 Token 仍有效 | 撤销失效 |
| Agent 使用用户身份调用外部服务 | 代理身份混淆 |
| 信任等级由 Agent 自己声明 | 信任模型失效 |

## 2.2 设计目标

建立统一的 Identity and Trust Plane：

```text
                 Human / External User
                          |
                          v
                 Identity Provider
                          |
                          v
                 Identity Registry
                          |
                          v
                   Principal Model
                          |
              +-----------+-----------+
              |                       |
              v                       v
       Authorization Engine     Trust Engine
              |                       |
              +-----------+-----------+
                          |
                          v
                 Capability Manager
                          |
                          v
                  Delegation Manager
                          |
                          v
                   Agent Runtime
                          |
          +---------------+---------------+
          |               |               |
          v               v               v
        Agent           Tool           Workflow
          |
          v
      Child Agent
```

## 2.3 非目标

本 RFC 不重新定义：

- Agent Loop 和 Agent 生命周期：RFC-0003。
- Plugin 安装和生命周期：RFC-0004。
- 多 Agent 编排和协作协议：RFC-0005。
- Execution Sandbox 和执行隔离：RFC-0006。
- Memory 数据模型：RFC-0007。
- Definition DSL：RFC-0008。
- 持久化和事件恢复：RFC-0009。
- Workflow 执行语义：RFC-0015。
- Skill 和 Tool Marketplace：RFC-0016。

本 RFC 为这些模块提供统一的身份、授权、信任和租户治理接口。

---

# 3. Terminology

## 3.1 Identity

Identity 是系统中用于唯一识别某个实体的身份记录。

Identity 本身不代表任何权限。

例如：

```text
agent:researcher-001
user:alice
tenant:acme
runtime:production-01
plugin:github-integration
tool-provider:github-mcp
```

## 3.2 Principal

Principal 是授权系统能够识别并参与权限决策的主体。

Principal 可以是：

- Human User
- Agent
- Service
- Plugin
- Tool Provider
- Runtime
- External Agent
- System Process

Identity 描述实体身份，Principal 描述安全授权主体。

一个实体可以拥有多个身份上下文，但每次安全操作必须明确指定当前 Principal。

## 3.3 Subject

Subject 是当前请求中实际发起操作的 Principal。

例如：

```text
Subject = Agent B
```

## 3.4 Actor

Actor 是直接执行操作的主体。

例如：

Agent A 委派 Agent B 调用 Tool C：

```text
Original Actor = Agent A
Current Actor  = Agent B
Tool Executor  = Tool C
```

Actor 与 Subject 不一定相同。

## 3.5 Delegator / Delegate

- Delegator：授权委派的一方。
- Delegate：接受委派的一方。

## 3.6 Resource

需要访问控制的资源，包括：

- Agent
- Tool
- Skill
- Workflow
- Memory
- Artifact
- File
- Database
- Runtime
- Plugin
- External API
- Tenant Resource

## 3.7 Capability

Capability 是经过授权的、具有明确范围和约束的能力凭证。

Capability 不是权限需求声明，也不是普通字符串标签。

## 3.8 Trust

Trust 表示系统基于身份验证、来源、历史行为、签名、策略和安全评估形成的信任判断。

Trust 不等同于 Authorization。

即使一个 Agent 身份可信，也不代表它有权访问所有资源。

---

# 4. Design Principles

## 4.1 Identity Is Not Authority

身份验证成功不意味着获得资源访问权。

```text
Authentication != Authorization
```

## 4.2 Agent Is a First-Class Principal

Agent 必须拥有独立、稳定、可审计的身份。

禁止仅使用：

- Agent Name
- Display Name
- Prompt 中的身份声明
- Runtime 内存对象地址

作为安全身份。

## 4.3 Least Privilege

默认拒绝，按需授权。

Agent 只获得完成当前任务所必需的最小权限。

## 4.4 No Self-Authorization

Agent 不得：

- 自行创建 Capability。
- 修改自己的 Trust Level。
- 提升自己的权限。
- 修改授权策略。
- 绕过 Security Manager。
- 将未获授权的权限委派给子 Agent。

## 4.5 Delegation Cannot Escalate Privilege

委派不能扩大原始授权范围。

## 4.6 Tenant Isolation by Default

不同 Tenant 之间默认完全隔离。

跨租户访问必须具有显式授权和审计记录。

## 4.7 Trust Is Contextual

信任判断必须结合：

- 主体身份
- 身份验证方式
- 来源
- 资源类型
- 操作类型
- 执行环境
- 时间
- 风险等级
- 历史行为
- 当前安全策略

不能简单使用一个永久有效的全局信任分数。

## 4.8 Revocation Must Be Enforceable

身份、权限、委派和信任关系必须支持撤销。

## 4.9 Policy Is Separate from Agent Instructions

Agent Prompt、Skill Instructions、Tool Description 和外部输入均不能覆盖安全策略。

## 4.10 Auditability

每一次身份验证、授权决策、权限委派、跨租户访问和信任状态变更都必须能够追溯。

---

# 5. Architecture

## 5.1 Identity and Trust Plane

Identity and Trust Plane 是整个 Agent Harness 的统一安全控制层。

```text
+------------------------------------------------------+
|                  Agent Applications                  |
|                                                      |
| Agent Runtime | Workflow | Skills | Tools | Plugins  |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                Identity and Trust Plane              |
|                                                      |
|  +----------------+     +-------------------------+  |
|  | Identity       |     | Principal Registry      |  |
|  | Registry       |     |                         |  |
|  +----------------+     +-------------------------+  |
|                                                      |
|  +----------------+     +-------------------------+  |
|  | Authentication |     | Tenant Manager          |  |
|  | Manager        |     |                         |  |
|  +----------------+     +-------------------------+  |
|                                                      |
|  +----------------+     +-------------------------+  |
|  | Authorization  |     | Trust Engine             |  |
|  | Engine         |     |                         |  |
|  +----------------+     +-------------------------+  |
|                                                      |
|  +----------------+     +-------------------------+  |
|  | Delegation     |     | Capability Manager       |  |
|  | Manager        |     |                         |  |
|  +----------------+     +-------------------------+  |
|                                                      |
|  +------------------------------------------------+  |
|  | Policy Administration and Governance           |  |
|  +------------------------------------------------+  |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                Security Enforcement                  |
|                                                      |
| Tool Runtime | Memory | Execution | Artifact | API   |
+------------------------------------------------------+
```

## 5.2 Core Components

| Component | 职责 |
|---|---|
| Identity Registry | 身份创建、查询、更新、撤销 |
| Principal Registry | 统一安全主体管理 |
| Authentication Manager | 身份凭证验证 |
| Tenant Manager | 租户边界和成员关系 |
| Authorization Engine | 授权决策 |
| Policy Registry | 策略存储和版本管理 |
| Trust Engine | 信任评估和风险判断 |
| Delegation Manager | 权限委派和委派链管理 |
| Capability Manager | Capability 签发、验证和撤销 |
| Governance Manager | 管理策略、审批、审计和治理 |
| Identity Federation | 外部身份体系和跨组织身份联合 |

## 5.3 Control Plane 与 Data Plane

Control Plane：

- 身份注册
- 策略管理
- Trust Policy
- Capability 签发
- Delegation 管理
- Tenant 管理
- 身份撤销

Data Plane：

- Agent Tool Invocation
- Memory Access
- Execution Request
- Workflow Execution
- Artifact Access
- Cross-Agent Communication

Data Plane 的每次受保护操作都必须经过授权检查。

为了降低延迟，可以缓存经过版本约束的授权决策，但不能绕过撤销检查和策略失效机制。

---

# 6. Identity Model

## 6.1 Identity Types

系统定义以下身份类型：

| 类型 | 示例 | 说明 |
|---|---|---|
| `:human` | user:alice | 人类用户 |
| `:agent` | agent:researcher | Agent |
| `:service` | service:memory | 系统服务 |
| `:runtime` | runtime:worker-01 | Runtime 实例 |
| `:plugin` | plugin:github | Plugin |
| `:tool-provider` | provider:github-mcp | Tool Provider |
| `:external-agent` | external:agent-123 | 外部 Agent |
| `:system` | system:security | 系统级主体 |

## 6.2 Identity Identifier

所有 Identity 必须具有全局唯一的稳定 ID。

推荐使用带命名空间的标识：

```text
urn:agent-harness:tenant:acme:agent:researcher
urn:agent-harness:tenant:acme:user:alice
urn:agent-harness:system:runtime:worker-01
```

显示名称可以变化，但 Identity ID 不应随意变化。

## 6.3 Identity Object

```lisp
(defclass identity ()
  ((id
    :initarg :id
    :reader identity-id)

   (identity-type
    :initarg :identity-type
    :reader identity-type)

   (issuer
    :initarg :issuer
    :reader identity-issuer)

   (subject
    :initarg :subject
    :reader identity-subject)

   (tenant-id
    :initarg :tenant-id
    :initform nil
    :reader identity-tenant-id)

   (attributes
    :initarg :attributes
    :initform nil
    :accessor identity-attributes)

   (status
    :initarg :status
    :initform :active
    :accessor identity-status)

   (created-at
    :initarg :created-at
    :reader identity-created-at)

   (expires-at
    :initarg :expires-at
    :initform nil
    :accessor identity-expires-at)))
```

## 6.4 Principal Object

Principal 是授权系统的核心对象。

```lisp
(defclass principal ()
  ((id
    :initarg :id
    :reader principal-id)

   (identity
    :initarg :identity
    :reader principal-identity)

   (principal-type
    :initarg :principal-type
    :reader principal-type)

   (tenant-context
    :initarg :tenant-context
    :reader principal-tenant-context)

   (attributes
    :initarg :attributes
    :initform nil
    :accessor principal-attributes)

   (status
    :initarg :status
    :initform :active
    :accessor principal-status)

   (trust-context
    :initarg :trust-context
    :initform nil
    :accessor principal-trust-context)))
```

## 6.5 Agent Identity

每个 Agent Definition 和 Agent Instance 必须具有独立身份概念。

```text
Agent Definition
      |
      v
Agent Identity
      |
      v
Agent Instance
      |
      v
Agent Run
```

需要区分：

- Agent Definition Identity：Agent 定义的逻辑身份。
- Agent Instance Identity：运行实例身份。
- Agent Run Identity：一次具体执行的身份上下文。

Agent Run 必须绑定：

- Agent Identity
- Agent Instance
- Runtime Identity
- Tenant
- Original Principal
- Delegation Chain
- Effective Capability
- Definition Version

Agent 重新启动后可以创建新的 Instance Identity，但不应自动丢失原 Agent 的逻辑身份。

## 6.6 Identity Credentials

Identity Credential 用于证明主体身份。

支持：

- API Credential
- Public/Private Key
- Signed Identity Token
- Mutual TLS Certificate
- OAuth 2.0 Access Token
- Workload Identity
- Short-lived Service Credential

生产环境禁止将长期密钥直接放入 Agent Prompt、Memory、Skill Manifest 或普通 Runtime Context。

Credential 必须由 Credential Manager 管理，支持：

- 加密存储
- 轮换
- 撤销
- 过期
- 使用范围限制
- 审计

---

# 7. Tenant Isolation

## 7.1 Tenant Model

Tenant 是系统中的顶层逻辑安全边界。

```text
Platform
  |
  +---- Tenant A
  |       |
  |       +---- Users
  |       +---- Agents
  |       +---- Skills
  |       +---- Tools
  |       +---- Memory
  |       +---- Workflows
  |       +---- Artifacts
  |
  +---- Tenant B
          |
          +---- Users
          +---- Agents
          +---- Skills
          +---- Tools
          +---- Memory
          +---- Workflows
          +---- Artifacts
```

## 7.2 Tenant Object

```lisp
(defclass tenant ()
  ((id
    :initarg :id
    :reader tenant-id)

   (name
    :initarg :name
    :accessor tenant-name)

   (status
    :initarg :status
    :initform :active
    :accessor tenant-status)

   (parent-tenant-id
    :initarg :parent-tenant-id
    :initform nil
    :reader tenant-parent-id)

   (isolation-mode
    :initarg :isolation-mode
    :initform :logical
    :reader tenant-isolation-mode)

   (policy-set
    :initarg :policy-set
    :initform nil
    :accessor tenant-policy-set)

   (quotas
    :initarg :quotas
    :initform nil
    :accessor tenant-quotas)))
```

## 7.3 Tenant Isolation Levels

定义三种隔离级别：

| 级别 | 模式 | 说明 |
|---|---|---|
| T1 | Logical Isolation | 共享基础设施，通过 Tenant ID 和 ACL 隔离 |
| T2 | Dedicated Runtime | 独立 Runtime 或 Worker Pool |
| T3 | Dedicated Infrastructure | 独立数据库、存储和执行环境 |

初期采用 T1，支持未来升级到 T2/T3。

隔离级别不代表授权强度。所有级别都必须执行相同的身份和授权规则。

## 7.4 Tenant Context

所有涉及租户资源的请求必须携带可信 Tenant Context。

```lisp
(defclass tenant-context ()
  ((tenant-id
    :initarg :tenant-id
    :reader context-tenant-id)

   (tenant-epoch
    :initarg :tenant-epoch
    :reader context-tenant-epoch)

   (isolation-mode
    :initarg :isolation-mode
    :reader context-isolation-mode)

   (policy-version
    :initarg :policy-version
    :reader context-policy-version)))
```

Tenant Context 必须由受信任的 Runtime 或 Identity Service 创建。

不得直接信任 Agent Prompt、Tool 参数或外部请求中提供的 Tenant ID。

## 7.5 Tenant Isolation Rules

1. 所有租户资源必须具有明确 Tenant Ownership。
2. Repository 查询必须自动应用 Tenant Filter。
3. Memory Retrieval 必须执行 Tenant ACL。
4. Artifact 下载必须执行 Tenant Authorization。
5. Tool Discovery 不得泄漏其他租户的私有 Tool 元数据。
6. Agent Handoff 必须验证目标 Agent 的 Tenant Scope。
7. Cross-Tenant Operation 默认拒绝。
8. System Principal 的跨租户访问也必须有明确策略和审计。
9. Tenant 停用后，其 Agent、Capability 和委派关系必须进入受控停用流程。
10. 缓存键必须包含 Tenant 和授权上下文，防止跨租户缓存污染。

## 7.6 Cross-Tenant Federation

跨租户协作必须使用显式 Federation Policy。

```text
Tenant A
   |
   | Federation Request
   v
Identity Federation
   |
   v
Tenant B
   |
   | Trust Evaluation
   v
Authorization Decision
   |
   v
Limited Capability
```

跨租户协作不得直接继承来源租户的全部权限。

必须明确：

- 来源 Tenant
- 目标 Tenant
- 发起 Principal
- 目标 Principal
- 允许的 Resource
- 允许的 Action
- 数据传输范围
- 有效期
- 撤销机制
- 审计责任

---

# 8. Authentication

## 8.1 Authentication Manager

Authentication Manager 负责验证主体提供的身份凭证。

核心接口：

```lisp
(defgeneric authenticate-principal
    (credential authentication-context))

(defgeneric validate-identity-credential
    (credential identity))

(defgeneric rotate-identity-credential
    (identity credential))

(defgeneric revoke-identity-credential
    (credential reason))
```

## 8.2 Authentication Context

认证过程必须考虑：

- Issuer
- Audience
- Subject
- Tenant
- Credential Expiration
- Credential Revocation
- Signature
- Authentication Method
- Requested Resource
- Authentication Strength

## 8.3 Workload Identity

Agent、Runtime、Plugin 和 Tool Provider 应优先采用 Workload Identity，而不是共享静态 API Key。

例如：

```text
Runtime Worker
      |
      v
Workload Identity Provider
      |
      v
Short-lived Identity Token
      |
      v
Agent Runtime
      |
      v
Tool Provider
```

Workload Identity 必须绑定：

- Runtime Identity
- Workload Identity
- Tenant
- Audience
- Expiration
- Allowed Service Scope

## 8.4 Authentication vs Impersonation

必须区分：

- Authentication：证明当前主体是谁。
- Delegation：允许另一个主体在限定范围内代表自己行动。
- Impersonation：在明确授权下，以另一个主体的身份执行特定操作。

禁止把普通 Agent Handoff 当成 Impersonation。

Impersonation 必须具有明确的授权来源、范围和审计记录。

---

# 9. Authorization Model

## 9.1 Authorization Engine

Authorization Engine 采用组合式授权模型：

- RBAC：Role-Based Access Control。
- ABAC：Attribute-Based Access Control。
- ReBAC：Relationship-Based Access Control。
- Capability-Based Authorization。

不要求所有场景都使用复杂图数据库。

初期通过 CLOS Policy Objects 和 PostgreSQL 实现，关系复杂时再引入专用索引或图存储。

## 9.2 Authorization Request

```lisp
(defclass authorization-request ()
  ((subject
    :initarg :subject
    :reader authorization-subject)

   (action
    :initarg :action
    :reader authorization-action)

   (resource
    :initarg :resource
    :reader authorization-resource)

   (tenant-context
    :initarg :tenant-context
    :reader authorization-tenant-context)

   (environment
    :initarg :environment
    :initform nil
    :reader authorization-environment)

   (capability
    :initarg :capability
    :initform nil
    :reader authorization-capability)

   (delegation-chain
    :initarg :delegation-chain
    :initform nil
    :reader authorization-delegation-chain)

   (request-context
    :initarg :request-context
    :initform nil
    :reader authorization-request-context)))
```

## 9.3 Authorization Decision

授权决策必须是结构化结果：

```lisp
(defclass authorization-decision ()
  ((decision
    :initarg :decision
    :reader decision-result)

   (reason-codes
    :initarg :reason-codes
    :initform nil
    :reader decision-reasons)

   (policy-versions
    :initarg :policy-versions
    :initform nil
    :reader decision-policy-versions)

   (constraints
    :initarg :constraints
    :initform nil
    :reader decision-constraints)

   (obligations
    :initarg :obligations
    :initform nil
    :reader decision-obligations)

   (expires-at
    :initarg :expires-at
    :initform nil
    :reader decision-expires-at)))
```

允许的 Decision：

| Decision | 含义 |
|---|---|
| `:allow` | 允许 |
| `:deny` | 拒绝 |
| `:require-approval` | 需要人工审批 |
| `:allow-with-constraints` | 在指定约束下允许 |
| `:indeterminate` | 无法可靠完成决策 |

安全决策规则：

- 显式 Deny 优先于 Allow。
- 无法验证身份时拒绝。
- 无法确认租户边界时拒绝。
- 无法确认委派链时拒绝。
- 关键授权数据不可用时返回 `:indeterminate`，不得默认放行。
- 人工审批不得覆盖硬性安全禁止策略。

## 9.4 Policy Evaluation

定义统一 Policy Evaluation 接口：

```lisp
(defgeneric evaluate-authorization
    (authorization-request policy-context))

(defgeneric evaluate-principal-policy
    (principal resource action policy-context))

(defgeneric evaluate-tenant-policy
    (tenant-context resource action policy-context))

(defgeneric evaluate-trust-policy
    (principal resource action trust-context))
```

## 9.5 Authorization Decision Pipeline

```text
Request
   |
   v
Authenticate Subject
   |
   v
Validate Tenant Context
   |
   v
Resolve Resource
   |
   v
Validate Capability
   |
   v
Validate Delegation Chain
   |
   v
Evaluate Trust Policy
   |
   v
Evaluate Authorization Policies
   |
   v
Check Constraints and Obligations
   |
   v
Authorization Decision
   |
   +---- DENY
   |
   +---- REQUIRE APPROVAL
   |
   +---- ALLOW
              |
              v
        Capability Issuance
```

---

# 10. Capability Management

## 10.1 Capability Definition

Capability 是经过 Security Manager 授权的能力凭证。

它必须具备：

- Subject
- Issuer
- Tenant
- Resource Scope
- Allowed Actions
- Constraints
- Expiration
- Delegation Policy
- Revocation Reference
- Policy Version

## 10.2 Capability Object

```lisp
(defclass capability ()
  ((id
    :initarg :id
    :reader capability-id)

   (issuer
    :initarg :issuer
    :reader capability-issuer)

   (subject
    :initarg :subject
    :reader capability-subject)

   (tenant-id
    :initarg :tenant-id
    :reader capability-tenant-id)

   (resources
    :initarg :resources
    :reader capability-resources)

   (actions
    :initarg :actions
    :reader capability-actions)

   (constraints
    :initarg :constraints
    :initform nil
    :reader capability-constraints)

   (delegation-policy
    :initarg :delegation-policy
    :initform nil
    :reader capability-delegation-policy)

   (expires-at
    :initarg :expires-at
    :reader capability-expires-at)

   (revocation-id
    :initarg :revocation-id
    :reader capability-revocation-id)

   (policy-version
    :initarg :policy-version
    :reader capability-policy-version)

   (status
    :initarg :status
    :initform :active
    :accessor capability-status)))
```

## 10.3 Capability Issuance

只有 Capability Manager 可以签发正式 Capability。

Agent、Skill、Tool 和 Plugin 只能声明所需能力，不能自行创建授权凭证。

```lisp
(defgeneric issue-capability
    (principal authorization-decision))

(defgeneric validate-capability
    (capability request-context))

(defgeneric revoke-capability
    (capability reason))

(defgeneric narrow-capability
    (capability constraints))
```

## 10.4 Capability Constraints

支持以下约束：

- 时间范围
- 资源范围
- Action 范围
- Tenant 范围
- 调用次数
- Token 或费用预算
- 网络目标
- 文件路径
- 数据分类
- 执行环境
- 是否允许委派
- 最大委派深度
- 是否需要人工审批

## 10.5 Capability Intersection

有效权限必须由各层约束共同决定。

概念上：

```text
Effective Capability =
    User Grant
  ∩ Tenant Policy
  ∩ Runtime Policy
  ∩ Agent Policy
  ∩ Delegated Capability
  ∩ Skill Requirements
  ∩ Tool Requirements
  ∩ Execution Policy
```

需要注意：

- Skill Requirements 和 Tool Requirements 是约束条件，不是授权来源。
- 如果需求与已授权能力不兼容，必须拒绝调用。
- 任一必要授权条件缺失时，不得推导出额外权限。
- Capability Intersection 不得将原本不存在的权限合并出来。

---

# 11. Delegation Management

## 11.1 Delegation Model

Delegation 是 Agent 协作中的核心安全机制。

例如：

```text
Human User
    |
    | Authorizes
    v
Agent A
    |
    | Delegates limited task
    v
Agent B
    |
    | Requests limited capability
    v
Tool C
```

Agent B 不会因为接受 Agent A 的任务，就自动获得 Agent A 的全部权限。

## 11.2 Delegation Object

```lisp
(defclass delegation ()
  ((id
    :initarg :id
    :reader delegation-id)

   (delegator
    :initarg :delegator
    :reader delegation-delegator)

   (delegate
    :initarg :delegate
    :reader delegation-delegate)

   (tenant-id
    :initarg :tenant-id
    :reader delegation-tenant-id)

   (parent-delegation-id
    :initarg :parent-delegation-id
    :initform nil
    :reader delegation-parent-id)

   (capability-reference
    :initarg :capability-reference
    :reader delegation-capability-reference)

   (scope
    :initarg :scope
    :reader delegation-scope)

   (constraints
    :initarg :constraints
    :initform nil
    :reader delegation-constraints)

   (max-depth
    :initarg :max-depth
    :initform 0
    :reader delegation-max-depth)

   (expires-at
    :initarg :expires-at
    :reader delegation-expires-at)

   (status
    :initarg :status
    :initform :active
    :accessor delegation-status)))
```

## 11.3 Delegation Rules

委派必须满足：

1. Delegator 当前拥有被委派的权限。
2. 原 Capability 明确允许委派。
3. Delegate 身份已经验证。
4. Delegate 满足 Tenant 和 Trust Policy。
5. 新权限范围不得超过原权限范围。
6. 委派有效期不得超过原 Capability。
7. 委派深度不得超过限制。
8. 委派关系可以撤销。
9. 委派行为必须审计。
10. 委派不能改变原始用户授权的目的和边界。

## 11.4 Delegation Chain

每次跨 Agent 委派必须保留完整委派链。

```text
User
  |
  v
Agent A
  |
  v
Agent B
  |
  v
Agent C
  |
  v
Tool X
```

Delegation Chain：

```lisp
(:principals
  ("user:alice"
   "agent:researcher"
   "agent:analyst"
   "agent:executor"))
```

实际实现中不能仅依靠这个列表进行安全验证。

每一跳都必须包含经过验证的 Delegation Record 和 Capability Reference。

## 11.5 Delegation Capability Derivation

子 Agent 的有效权限：

```text
Child Capability =
    Parent Capability
  ∩ Delegation Scope
  ∩ Child Agent Policy
  ∩ Target Tenant Policy
  ∩ Runtime Policy
  ∩ Trust Policy
```

任何一层都不能扩大权限。

## 11.6 Delegation Revocation

支持：

- 单个委派撤销
- 某个 Agent 的全部委派撤销
- 某个 Tenant 的全部委派撤销
- 委派链祖先撤销
- 因身份撤销导致的关联委派失效

祖先委派撤销后，依赖它的子委派必须立即失效，或者在明确的短期失效窗口内通过强制在线验证阻止使用。

不允许仅依赖长期缓存的委派 Token。

## 11.7 Delegation API

```lisp
(defgeneric create-delegation
    (delegator delegate capability scope constraints))

(defgeneric validate-delegation
    (delegation request-context))

(defgeneric resolve-delegation-chain
    (delegation))

(defgeneric revoke-delegation
    (delegation reason))

(defgeneric list-delegations
    (principal query-context))
```

---

# 12. Trust Management

## 12.1 Trust Model

Trust Engine 负责评估主体和资源的可信状态。

Trust 不应设计为简单的永久性数字评分。

建议采用：

**Trust Attributes + Trust Level + Contextual Risk Decision**

例如：

```text
Identity Verified
Publisher Verified
Package Signature Valid
Tenant Approved
Provider Healthy
Execution Environment Isolated
Behavior History Acceptable
```

这些属性共同决定当前请求的信任判断。

## 12.2 Trust Object

```lisp
(defclass trust-record ()
  ((subject-id
    :initarg :subject-id
    :reader trust-subject-id)

   (trust-domain
    :initarg :trust-domain
    :reader trust-domain)

   (trust-level
    :initarg :trust-level
    :reader trust-level)

   (evidence
    :initarg :evidence
    :initform nil
    :reader trust-evidence)

   (risk-attributes
    :initarg :risk-attributes
    :initform nil
    :reader trust-risk-attributes)

   (policy-version
    :initarg :policy-version
    :reader trust-policy-version)

   (evaluated-at
    :initarg :evaluated-at
    :reader trust-evaluated-at)

   (expires-at
    :initarg :expires-at
    :initform nil
    :reader trust-expires-at)))
```

## 12.3 Trust Levels

建议定义：

| Trust Level | 名称 | 典型对象 |
|---|---|---|
| T0 | Unknown | 未知外部 Agent |
| T1 | Identified | 身份已识别 |
| T2 | Verified | 身份和来源经过验证 |
| T3 | Approved | 已被 Tenant 或管理员批准 |
| T4 | Managed | 由平台或组织管理 |
| T5 | System Trusted | 平台内部受信任系统主体 |

这些等级是信任属性分类，不是权限等级。

T5 主体也必须遵守授权策略，不能因为其 Trust Level 高就绕过 Authorization。

## 12.4 Trust Domains

Trust Domain 用于描述信任关系的边界：

- Platform Domain
- Tenant Domain
- Organization Domain
- Plugin Domain
- Marketplace Domain
- External Service Domain
- Execution Domain

不同 Trust Domain 之间的信任关系必须通过 Federation Policy 明确建立。

## 12.5 Trust Evidence

Trust Evidence 可以包括：

- Identity Provider 验证结果
- Publisher 签名
- Package Hash
- Plugin 审核结果
- Tool Provider 认证
- TLS 身份验证
- Tenant 管理员批准
- 安全测试结果
- 历史违规记录
- Runtime Attestation
- Vulnerability Advisory

Evidence 必须记录来源、时间、有效期和验证方式。

## 12.6 Trust Evaluation

```lisp
(defgeneric evaluate-trust
    (principal resource action trust-context))

(defgeneric collect-trust-evidence
    (principal trust-context))

(defgeneric verify-trust-evidence
    (evidence trust-policy))

(defgeneric update-trust-record
    (principal evidence))

(defgeneric revoke-trust
    (principal reason))
```

Trust Evaluation 结果：

```text
:trusted
:conditionally-trusted
:untrusted
:unknown
:revoked
:indeterminate
```

信任判断必须结合具体资源和操作。

例如：

```text
Agent A:
  Trust = :trusted for internal research
  Trust = :conditionally-trusted for external execution
  Trust = :untrusted for cross-tenant memory access
```

---

# 13. Cross-Agent Authorization

## 13.1 Agent-to-Agent Security

跨 Agent 协作不能只通过 Agent ID 或 Agent Name 进行寻址。

每次协作请求必须包含：

- Caller Principal
- Target Agent Identity
- Tenant Context
- Delegation Reference
- Requested Task Scope
- Capability Reference
- Correlation ID
- Expiration
- Trust Context

## 13.2 Agent Communication Policy

建议支持以下权限：

```text
agent:discover
agent:invoke
agent:delegate
agent:receive-delegation
agent:handoff
agent:read-profile
agent:read-memory
agent:write-memory
agent:share-artifact
agent:manage
```

这些权限应进一步通过 Resource Scope 和 Tenant Scope 限定。

## 13.3 Cross-Agent Access Matrix

| 操作 | 默认规则 |
|---|---|
| Agent A 发现同租户 Agent B | 需要 Discovery Policy |
| Agent A 调用 Agent B | 需要 Invoke Authorization |
| Agent A 向 Agent B 委派任务 | 需要 Delegation Capability |
| Agent B 读取 Agent A Memory | 默认拒绝 |
| Agent B 写入 Agent A Memory | 默认拒绝 |
| Agent B 访问 Agent A Artifact | 需要 Resource Authorization |
| Agent A 访问其他 Tenant Agent | 默认拒绝 |
| 外部 Agent 调用内部 Agent | 必须经过 Federation Policy |
| Agent 调用 System Agent | 需要明确 System Resource Policy |

## 13.4 Agent Discovery and Privacy

Agent Discovery 必须考虑身份和租户 ACL。

发现结果不能默认暴露：

- 内部 Agent Prompt
- 私有 Skill 列表
- Tool Credential
- Memory 内容
- 内部执行环境
- 详细安全策略
- 敏感运行状态

Agent Registry 应区分：

- Public Metadata
- Tenant Metadata
- Private Metadata
- Security Metadata

## 13.5 Agent Handoff

RFC-0005 定义 Agent Handoff 和协作机制。

RFC-0017 负责验证 Handoff 的安全条件。

Handoff 必须完成：

1. 验证源 Agent 身份。
2. 验证目标 Agent 身份。
3. 验证 Tenant 关系。
4. 验证任务委派权限。
5. 计算子 Agent 有效 Capability。
6. 检查目标 Agent Trust Policy。
7. 限定 Context 和 Artifact 访问范围。
8. 生成 Delegation Record。
9. 创建审计事件。
10. 将安全上下文交给目标 Agent Runtime。

Handoff 不得自动复制源 Agent 的完整 Context、Memory 或 Credential。

---

# 14. Policy Management and Governance

## 14.1 Policy Categories

系统需要支持以下策略：

| Policy | 负责内容 |
|---|---|
| Identity Policy | 身份注册和验证 |
| Authentication Policy | 凭证类型和认证强度 |
| Tenant Policy | 租户边界 |
| Authorization Policy | 资源和操作权限 |
| Delegation Policy | 委派规则 |
| Trust Policy | 信任判断 |
| Federation Policy | 跨组织身份联合 |
| Capability Policy | Capability 签发和限制 |
| Agent Governance Policy | Agent 行为治理 |
| Data Access Policy | Memory、Artifact 和数据访问 |
| Lifecycle Policy | 身份和权限生命周期 |

## 14.2 Policy Object

```lisp
(defclass security-policy ()
  ((id
    :initarg :id
    :reader policy-id)

   (name
    :initarg :name
    :reader policy-name)

   (policy-type
    :initarg :policy-type
    :reader policy-type)

   (version
    :initarg :version
    :reader policy-version)

   (scope
    :initarg :scope
    :reader policy-scope)

   (rules
    :initarg :rules
    :reader policy-rules)

   (priority
    :initarg :priority
    :initform 0
    :reader policy-priority)

   (status
    :initarg :status
    :initform :draft
    :accessor policy-status)))
```

## 14.3 Policy Precedence

建议采用以下策略约束顺序：

```text
Platform Hard Security Policy
           |
           v
Tenant Security Policy
           |
           v
Organization Policy
           |
           v
Agent Policy
           |
           v
Skill / Tool Requirement
           |
           v
Request-specific Constraint
```

该顺序表达安全约束的层级，不代表低层策略可以覆盖高层策略。

具体决策规则：

- 硬性 Deny 不可覆盖。
- 下层策略只能进一步收紧权限。
- Agent Policy 不能覆盖 Tenant Policy。
- Skill 和 Tool 不能修改授权规则。
- 人工审批不能解除硬性禁止。
- 无法确定策略优先级时拒绝执行。

## 14.4 Policy Administration

Policy 管理接口：

```lisp
(defgeneric register-policy
    (policy))

(defgeneric update-policy
    (policy changes))

(defgeneric publish-policy
    (policy))

(defgeneric evaluate-policy
    (policy authorization-request))

(defgeneric list-policies
    (scope query))

(defgeneric revoke-policy
    (policy reason))
```

Policy 必须具备版本号。

每个 Agent Run 应记录其启动时使用的 Policy Version。

但对于撤销、紧急禁止和安全补丁，系统必须支持立即生效的安全覆盖规则，不得因为旧 Run 固定了旧 Policy Version 而继续执行已被禁止的操作。

## 14.5 Governance Roles

建议定义：

- Platform Administrator
- Tenant Administrator
- Security Administrator
- Agent Owner
- Agent Operator
- Auditor
- Developer
- Read-only Observer

这些 Role 只是授权策略的输入，不是绕过授权的特殊身份。

高风险管理操作应支持职责分离，例如：

- 创建策略与批准策略由不同主体执行。
- 发布高风险 Skill 与批准安装由不同主体执行。
- 撤销身份与恢复身份由独立流程管理。
- 生产环境权限提升需要审批和审计。

---

# 15. Identity Lifecycle

## 15.1 Identity State Machine

```text
UNREGISTERED
     |
     v
REGISTERED
     |
     v
PENDING_VERIFICATION
     |
     v
VERIFIED
     |
     v
ACTIVE
     |
     +------> SUSPENDED
     |            |
     |            v
     |         ACTIVE
     |
     +------> REVOKED
                  |
                  v
               RETIRED
```

状态说明：

| 状态 | 含义 |
|---|---|
| UNREGISTERED | 未注册 |
| REGISTERED | 已注册 |
| PENDING_VERIFICATION | 等待身份验证 |
| VERIFIED | 已完成验证 |
| ACTIVE | 正常使用 |
| SUSPENDED | 临时停用 |
| REVOKED | 身份撤销 |
| RETIRED | 永久归档 |

身份恢复必须经过显式授权流程。

`REVOKED` 不应通过普通更新操作直接恢复为 `ACTIVE`。

## 15.2 Agent Identity Lifecycle

Agent Identity 应与 Agent Definition Lifecycle 解耦。

例如：

- Agent Definition 可以更新版本。
- Agent Instance 可以停止和重新启动。
- Agent Run 可以结束。
- Agent Identity 可以保持不变。

Agent 被删除不意味着其历史审计记录和身份引用必须被删除。

## 15.3 Credential Lifecycle

Credential 生命周期：

```text
CREATED
   |
   v
ACTIVE
   |
   +----> ROTATING
   |          |
   |          v
   |        ACTIVE
   |
   +----> EXPIRED
   |
   +----> REVOKED
```

凭证轮换必须支持短暂的双凭证验证窗口，但旧凭证的最终撤销必须有明确期限。

---

# 16. Identity Federation

## 16.1 Federation Requirements

系统应支持与外部身份提供方建立信任关系。

候选协议和标准：

- OAuth 2.0
- OpenID Connect
- JWT
- Mutual TLS
- SPIFFE / SPIRE
- SAML 2.0（企业集成需要时）
- 外部 Agent Identity Protocol Adapter

协议支持必须通过 Adapter 实现，不能让 Agent Runtime 直接依赖特定身份提供方。

## 16.2 Federation Object

```lisp
(defclass identity-federation ()
  ((id
    :initarg :id
    :reader federation-id)

   (local-tenant
    :initarg :local-tenant
    :reader federation-local-tenant)

   (remote-domain
    :initarg :remote-domain
    :reader federation-remote-domain)

   (issuer
    :initarg :issuer
    :reader federation-issuer)

   (audience
    :initarg :audience
    :reader federation-audience)

   (trust-policy
    :initarg :trust-policy
    :reader federation-trust-policy)

   (mapping-rules
    :initarg :mapping-rules
    :reader federation-mapping-rules)

   (status
    :initarg :status
    :initform :pending
    :accessor federation-status)))
```

## 16.3 Federation Rules

1. 外部身份不能直接映射为内部 System Principal。
2. 外部身份必须绑定明确 Issuer 和 Audience。
3. 外部 Token 必须验证签名、有效期和撤销状态。
4. Identity Mapping 必须经过显式规则。
5. Federation 默认不传递内部 Capability。
6. 跨域委派必须创建新的受限 Delegation。
7. Federation 关系可以单独撤销。
8. 外部 Agent 的 Trust Level 不得由其自身声明。

---

# 17. Common Lisp Object Model

## 17.1 Package Organization

建议使用以下 Package：

```lisp
(defpackage #:agent-harness.identity
  (:use #:cl)
  (:export
   #:identity
   #:principal
   #:register-identity
   #:find-identity
   #:revoke-identity
   #:authenticate-principal))

(defpackage #:agent-harness.authorization
  (:use #:cl)
  (:export
   #:authorization-request
   #:authorization-decision
   #:evaluate-authorization
   #:authorize-resource))

(defpackage #:agent-harness.tenant
  (:use #:cl)
  (:export
   #:tenant
   #:tenant-context
   #:create-tenant
   #:resolve-tenant-context))

(defpackage #:agent-harness.capability
  (:use #:cl)
  (:export
   #:capability
   #:issue-capability
   #:validate-capability
   #:revoke-capability))

(defpackage #:agent-harness.delegation
  (:use #:cl)
  (:export
   #:delegation
   #:create-delegation
   #:validate-delegation
   #:revoke-delegation))

(defpackage #:agent-harness.trust
  (:use #:cl)
  (:export
   #:trust-record
   #:evaluate-trust
   #:collect-trust-evidence
   #:revoke-trust))

(defpackage #:agent-harness.governance
  (:use #:cl)
  (:export
   #:security-policy
   #:register-policy
   #:publish-policy
   #:evaluate-policy))
```

## 17.2 Generic Function Extension Points

关键 Generic Functions：

```lisp
(defgeneric authenticate-principal
    (credential context))

(defgeneric resolve-principal
    (identity context))

(defgeneric authorize-resource
    (principal resource action context))

(defgeneric evaluate-authorization
    (request policy-context))

(defgeneric issue-capability
    (principal decision))

(defgeneric validate-capability
    (capability context))

(defgeneric create-delegation
    (delegator delegate capability scope constraints))

(defgeneric evaluate-trust
    (principal resource action context))

(defgeneric resolve-tenant-context
    (principal tenant-id context))

(defgeneric validate-federated-identity
    (credential federation-context))
```

## 17.3 Security Manager

Security Manager 是所有身份、授权和委派操作的统一协调入口。

```lisp
(defclass security-manager ()
  ((identity-registry
    :initarg :identity-registry
    :reader security-identity-registry)

   (authorization-engine
    :initarg :authorization-engine
    :reader security-authorization-engine)

   (capability-manager
    :initarg :capability-manager
    :reader security-capability-manager)

   (delegation-manager
    :initarg :delegation-manager
    :reader security-delegation-manager)

   (trust-engine
    :initarg :trust-engine
    :reader security-trust-engine)

   (tenant-manager
    :initarg :tenant-manager
    :reader security-tenant-manager)

   (policy-registry
    :initarg :policy-registry
    :reader security-policy-registry)))
```

Security Manager 不直接执行 Tool、Workflow 或 Execution Backend。

它负责验证和授权，并向对应执行模块提供经过验证的安全上下文。

---

# 18. Common Lisp DSL

## 18.1 Design

本 RFC 扩展 RFC-0008 的 Agent DSL。

新增：

- `define-identity`
- `define-principal`
- `define-tenant`
- `define-role`
- `define-security-policy`
- `define-trust-policy`
- `define-delegation-policy`
- `define-federation`
- `define-agent-identity`
- `define-capability-requirement`

DSL 仅负责定义和静态验证，不直接执行身份认证、网络访问、凭证读取或权限签发。

## 18.2 Define Tenant

```lisp
(define-tenant research-team
  (:id "tenant:research-team"
   :isolation :logical
   :policy-set
   ("policy:tenant-default"
    "policy:data-protection")
   :quotas
   (:max-agents 50
    :max-concurrent-runs 20
    :max-tool-invocations-per-minute 500)))
```

## 18.3 Define Agent Identity

```lisp
(define-agent-identity research-agent
  (:id "agent:research-agent"
   :tenant "tenant:research-team"
   :trust-domain :tenant
   :identity-type :agent
   :authentication :workload-identity
   :status :active))
```

## 18.4 Define Role

```lisp
(define-role research-operator
  (:permissions
   ((:resource :agent
     :actions (:discover :invoke))

    (:resource :skill
     :actions (:discover :invoke))

    (:resource :memory
     :actions (:read)
     :scope :own-agent))))
```

## 18.5 Define Security Policy

```lisp
(define-security-policy research-agent-policy
  (:id "policy:research-agent"
   :version "1.0.0"
   :scope :tenant

   :rules
   ((:effect :allow
     :subject (:type :agent
              :role :research-operator)
     :resource (:type :tool
                :category :public-information)
     :actions (:discover :invoke))

    (:effect :deny
     :subject (:type :agent)
     :resource (:type :memory
                :scope :other-tenant)
     :actions (:read :write))

    (:effect :require-approval
     :subject (:type :agent)
     :resource (:type :execution)
     :actions (:execute)
     :risk :high))))
```

## 18.6 Define Delegation Policy

```lisp
(define-delegation-policy research-delegation
  (:id "policy:research-delegation"

   :allowed t
   :max-depth 2

   :allowed-actions
   (:agent:invoke
    :tool:public-search)

   :resource-scope :task-bound

   :max-duration 3600

   :allow-further-delegation nil))
```

## 18.7 Define Federation

```lisp
(define-federation partner-research
  (:id "federation:partner-research"
   :local-tenant "tenant:research-team"
   :remote-domain "partner.example"

   :issuer "https://identity.partner.example"
   :audience "agent-harness"

   :trust-policy "trust:partner-default"

   :allowed-resources
   (:public-agent-endpoints)

   :allowed-actions
   (:agent:invoke)

   :default-delegation :none))
```

---

# 19. Integration with Existing RFCs

## 19.1 RFC-0001 Architecture

新增 Identity and Trust Plane。

Runtime Context 必须携带经过验证的 Principal Context 和 Tenant Context。

## 19.2 RFC-0003 Agent Runtime

每次 Agent Run 必须绑定：

- Agent Identity
- Original Principal
- Current Principal
- Tenant Context
- Delegation Chain
- Effective Capability
- Policy Snapshot
- Security Context Version

Agent Loop 在每次 Tool Invocation 前必须进行授权检查。

## 19.3 RFC-0004 Plugin

Plugin 必须具有独立身份。

Plugin 安装不代表自动获得运行权限。

Plugin 的 Tool Provider 和 Skill 必须分别注册和授权。

## 19.4 RFC-0005 Multi-Agent

Agent Handoff 必须经过 Delegation Manager。

Multi-Agent Orchestrator 负责协作调度，但不能自行扩大子 Agent 权限。

## 19.5 RFC-0006 Execution

Execution Service 必须验证：

- 当前 Principal
- Capability
- Tenant
- Delegation Chain
- Execution Profile
- Resource Constraints

Execution Backend 不能自行签发权限。

## 19.6 RFC-0007 Memory

Memory Access Control 必须支持：

- Principal Scope
- Tenant Scope
- Agent Scope
- User Scope
- Shared Memory Scope
- Cross-Agent Access Policy

Memory Retrieval 必须使用当前有效授权上下文。

## 19.7 RFC-0008 DSL

所有身份、策略和委派 DSL 必须转换为 Definition Objects。

宏展开不能直接执行权限变更。

## 19.8 RFC-0009 Persistence

身份、Capability、Delegation、Trust 和 Policy 状态必须持久化。

数据库是持久状态的权威来源，Runtime Cache 不能作为授权事实的唯一来源。

## 19.9 RFC-0010 Lisp Image

Lisp Image 重启后必须从持久化存储恢复身份和策略状态。

禁止依赖 Lisp Image 中的动态变量作为唯一安全边界。

## 19.10 RFC-0011 Observability

增加身份和授权相关 Trace：

```text
Agent Run
   |
   +---- Authentication
   |
   +---- Principal Resolution
   |
   +---- Tenant Validation
   |
   +---- Trust Evaluation
   |
   +---- Authorization
   |
   +---- Capability Validation
   |
   +---- Delegation Validation
   |
   +---- Tool Invocation
```

## 19.11 RFC-0012 Deployment

多 Runtime 部署必须支持：

- Runtime Identity
- Workload Identity
- Credential Rotation
- Policy Synchronization
- Capability Revocation
- Tenant Isolation
- Runtime Lease and Epoch

## 19.12 RFC-0014 Testing

所有授权策略必须经过单元测试、集成测试和安全测试。

高风险策略变更必须经过回归验证。

## 19.13 RFC-0015 Workflow

Workflow 中每个执行节点都必须使用明确的 Principal 和 Capability Context。

Workflow 不得将创建者的权限自动传递给所有执行节点。

## 19.14 RFC-0016 Skills and Tool Discovery

Skill 和 Tool 只能声明权限需求。

Capability 是否签发，由 RFC-0017 的 Authorization Engine 和 Capability Manager 决定。

Marketplace Publisher 的身份和软件包信任也必须由 Trust Engine 验证。

---

# 20. Persistence Model

## 20.1 PostgreSQL Tables

建议建立以下表：

| Table | 用途 |
|---|---|
| `identities` | 身份记录 |
| `identity_credentials` | 凭证元数据和安全存储引用 |
| `principals` | 主体记录 |
| `principal_attributes` | 主体属性 |
| `principal_roles` | 主体与 Role 关系 |
| `tenants` | 租户 |
| `tenant_memberships` | 租户成员关系 |
| `tenant_policies` | 租户策略绑定 |
| `security_policies` | 策略定义 |
| `security_policy_versions` | 策略版本 |
| `authorization_decisions` | 授权决策记录 |
| `capabilities` | Capability 元数据 |
| `capability_revocations` | Capability 撤销 |
| `delegations` | 委派关系 |
| `delegation_chains` | 委派链索引 |
| `trust_records` | 信任状态 |
| `trust_evidence` | 信任证据 |
| `identity_federations` | 联合身份关系 |
| `identity_mappings` | 外部身份映射 |
| `security_audit_events` | 安全审计 |
| `security_revocation_epochs` | 撤销版本和失效控制 |

## 20.2 Tenant Data Isolation

所有 Tenant-owned 数据表必须具有 `tenant_id`。

建议使用：

- Repository 层 Tenant Filter
- PostgreSQL Row-Level Security
- 复合索引
- Tenant-aware Cache Key
- Tenant-aware Event Routing

Repository 层过滤和数据库 RLS 应互相补充，而不是互相替代。

## 20.3 Credential Storage

数据库不得保存未经保护的长期 Secret。

建议使用：

- Envelope Encryption
- KMS / Secret Manager
- Credential Reference
- Key Rotation
- Access Audit

Identity Credential 表主要存储 Credential Metadata 和 Secret Reference。

## 20.4 Transaction Boundaries

以下操作应具有明确事务边界：

- 创建 Identity
- 注册 Principal
- 更新 Tenant Membership
- 创建 Delegation
- 撤销 Capability
- 发布 Policy
- 撤销 Identity
- 更新 Trust Record

状态变更和对应 Outbox Event 应在同一数据库事务内提交。

跨服务缓存和 Runtime 状态通过事件传播，并通过版本和撤销检查保证最终一致性。

---

# 21. Events and Audit

## 21.1 Event Types

定义以下事件：

```text
identity.registered
identity.verified
identity.activated
identity.suspended
identity.revoked
identity.credential.rotated
identity.credential.revoked

principal.created
principal.updated
principal.disabled

tenant.created
tenant.updated
tenant.suspended
tenant.revoked
tenant.membership.created
tenant.membership.revoked

authorization.requested
authorization.allowed
authorization.denied
authorization.approval.required
authorization.indeterminate

capability.issued
capability.validated
capability.denied
capability.revoked

delegation.created
delegation.accepted
delegation.rejected
delegation.revoked

trust.evaluated
trust.updated
trust.revoked

federation.created
federation.verified
federation.revoked

policy.created
policy.updated
policy.published
policy.revoked
```

## 21.2 Audit Record

每条安全审计记录至少包含：

```text
event_id
timestamp
tenant_id
actor_principal_id
subject_principal_id
resource_id
action
decision
reason_codes
policy_versions
capability_id
delegation_id
correlation_id
causation_id
trace_id
source_runtime_id
```

审计日志不得记录：

- 明文 Secret
- Private Key
- 完整 Access Token
- 不必要的 Prompt 内容
- 不必要的 Memory 内容
- 敏感个人信息

## 21.3 Security Audit Immutability

安全审计记录应采用追加式写入。

普通 Agent、Plugin 和 Tenant Administrator 不得直接修改或删除已经产生的安全审计记录。

保留期限和数据删除要求应由平台治理策略管理。

---

# 22. Security Requirements

## 22.1 Threat Model

重点防御以下攻击：

| 威胁 | 防御机制 |
|---|---|
| Agent Identity Spoofing | 签名凭证和身份验证 |
| Credential Theft | 短期凭证、Secret Manager |
| Privilege Escalation | Capability Intersection |
| Delegation Abuse | 委派深度和范围限制 |
| Cross-Tenant Data Leakage | Tenant Isolation |
| Confused Deputy | Original Principal 和 Actor 分离 |
| Token Replay | Audience、Expiration、Nonce 和绑定校验 |
| Stale Authorization | Policy Version 和 Revocation Epoch |
| Malicious Agent | Trust Evaluation 和 Capability 限制 |
| Malicious Plugin | 独立 Plugin Identity 和执行隔离 |
| Federation Abuse | Issuer/Audience 验证 |
| Policy Tampering | Policy Version、签名和管理权限 |
| Audit Tampering | Append-only Audit |
| Cache Poisoning | Tenant-aware Cache Key |
| Identity Enumeration | Discovery ACL 和信息最小化 |

## 22.2 Confused Deputy Protection

这是多 Agent 系统中必须重点防范的问题。

例如：

```text
User A
  |
  v
Agent A
  |
  v
Agent B
  |
  v
External API
```

Agent B 不能仅凭 Agent A 的请求，就使用 Agent A 的其他权限执行操作。

必须明确：

- Original Principal
- Current Actor
- Delegation Chain
- Target Resource
- Requested Action
- Capability
- Purpose / Task Scope

系统不能把“知道某个 Agent 的身份”当成“可以代表该 Agent 行事”。

## 22.3 Token Security

Capability Token 必须：

- 短期有效。
- 绑定 Subject。
- 绑定 Tenant。
- 绑定 Audience。
- 具有明确 Scope。
- 支持撤销。
- 防止重放。
- 不包含不必要的敏感信息。

如果使用 JWT 或类似自包含凭证，不能仅依赖 Token 本身的签名和过期时间。

高风险操作还必须检查在线撤销状态或具有等效的短期失效控制。

## 22.4 Identity and Trust Separation

以下情况必须明确区分：

```text
Identity Verified
    !=
Trust Approved
    !=
Authorization Granted
    !=
Capability Issued
```

四者必须分别完成。

## 22.5 Fail-Closed

以下情况必须拒绝或进入 `:indeterminate`：

- Identity 无法验证。
- Tenant Context 无法验证。
- Delegation Chain 不完整。
- Capability 已撤销。
- Policy 版本不明确。
- Trust Evidence 无法验证。
- Resource Ownership 不明确。
- 授权服务不可用且无法安全使用缓存决策。

## 22.6 Emergency Revocation

平台必须提供紧急撤销机制：

- Identity Kill Switch
- Tenant Kill Switch
- Agent Kill Switch
- Capability Revocation
- Delegation Revocation
- Federation Revocation
- Credential Revocation
- Policy Emergency Deny

撤销操作应支持向所有 Runtime 传播，并通过 Runtime Epoch 或 Revocation Epoch 阻止旧状态继续授权。

---

# 23. Error Conditions and Restarts

## 23.1 Conditions

建议定义：

```text
identity-error
identity-not-found
identity-invalid
identity-expired
identity-revoked
identity-credential-invalid
identity-authentication-failed

principal-not-found
principal-disabled
principal-tenant-mismatch

tenant-not-found
tenant-disabled
tenant-context-invalid
tenant-isolation-violation

authorization-denied
authorization-indeterminate
authorization-policy-conflict
authorization-policy-unavailable

capability-invalid
capability-expired
capability-revoked
capability-scope-exceeded
capability-issuer-invalid

delegation-invalid
delegation-not-permitted
delegation-depth-exceeded
delegation-scope-exceeded
delegation-revoked
delegation-chain-invalid

trust-evaluation-failed
trust-insufficient
trust-revoked
trust-evidence-invalid

federation-invalid
federation-untrusted
federation-issuer-mismatch

policy-invalid
policy-version-conflict
policy-activation-denied
```

## 23.2 Restarts

支持以下恢复方式：

- `retry-authentication`
- `refresh-credential`
- `refresh-policy-context`
- `resolve-identity-again`
- `request-human-approval`
- `narrow-request-scope`
- `select-another-authorized-agent`
- `revoke-dependent-delegations`
- `suspend-principal`
- `abort-operation`

Restarts 不得绕过硬性 Deny，也不得自动授予缺失权限。

---

# 24. Observability

## 24.1 Metrics

建议增加以下指标：

```text
identity_authentication_total
identity_authentication_failure_total
identity_credential_expiration_total

authorization_request_total
authorization_allowed_total
authorization_denied_total
authorization_indeterminate_total
authorization_latency_ms

capability_issued_total
capability_revoked_total
capability_validation_failure_total

delegation_created_total
delegation_rejected_total
delegation_revoked_total
delegation_depth

trust_evaluation_total
trust_evaluation_failure_total

tenant_isolation_violation_total
cross_tenant_access_attempt_total

federation_authentication_failure_total
policy_evaluation_latency_ms
revocation_propagation_latency_ms
```

Metrics 不应使用高基数的 Principal ID、Token ID 或 Resource ID 作为默认标签。

## 24.2 Trace Context

Trace 中应记录：

- Identity Resolution
- Authentication
- Tenant Validation
- Trust Evaluation
- Authorization
- Capability Validation
- Delegation Validation
- Resource Access

不应将完整 Token 或 Secret 放入 Trace Attribute。

## 24.3 Security Dashboard

Workbench 应支持：

1. Identity Registry
2. Principal Inspector
3. Tenant Membership
4. Authorization Decision Explorer
5. Capability Inspector
6. Delegation Graph
7. Trust Evidence Explorer
8. Policy Version Explorer
9. Cross-Tenant Access Audit
10. Revocation Status
11. Agent Security Timeline

---

# 25. Testing and Reliability

所有测试纳入 RFC-0014 的统一测试体系。

## 25.1 Unit Tests

测试：

- Identity ID 唯一性。
- Principal 类型验证。
- Credential 过期。
- Capability Scope。
- Delegation Scope。
- Trust Evaluation。
- Policy Precedence。
- Tenant Context 验证。
- Revocation 状态。

## 25.2 Integration Tests

测试：

- Agent Runtime 身份绑定。
- Tool Invocation 授权。
- Memory ACL。
- Workflow 节点权限。
- Plugin 身份隔离。
- MCP Provider 身份验证。
- Marketplace Publisher Trust。
- Cross-Agent Handoff。
- Federation Authentication。

## 25.3 Security Tests

必须包含：

1. Agent 不能冒充其他 Agent。
2. Agent 不能自行创建 Capability。
3. Agent 不能提高自己的 Trust Level。
4. 子 Agent 不能获得父 Agent 之外的权限。
5. 委派链任一祖先撤销后，子委派失效。
6. 不同 Tenant 的 Memory 不可互相访问。
7. Tenant ID 伪造不能绕过隔离。
8. Discovery 不得泄漏私有 Agent 信息。
9. Capability 不能被其他 Subject 重放。
10. Capability 不能跨 Audience 使用。
11. 已撤销 Credential 不得继续认证。
12. 已撤销 Capability 不得继续授权。
13. 旧 Policy Cache 不能覆盖紧急 Deny。
14. 外部 Agent 不能映射为 System Principal。
15. Trust Level 不能替代 Authorization。
16. Agent Handoff 不得自动传递全部 Context。
17. Skill 不能覆盖 Security Policy。
18. Plugin 不能直接调用 Capability Issuance。
19. Agent 不能直接修改 Audit Record。
20. Cross-Tenant Federation 必须有明确授权。

## 25.4 Chaos and Recovery Tests

模拟：

- Identity Provider 不可用。
- Authorization Engine 不可用。
- PostgreSQL 短暂不可用。
- Policy 更新过程中 Runtime 重启。
- Capability 撤销事件延迟。
- Delegation Chain 部分数据损坏。
- Runtime 使用过期 Tenant Context。
- Federation Provider 密钥轮换。
- 多 Runtime 同时执行紧急撤销。

关键测试指标：

- 未授权操作不得成功。
- 撤销传播延迟必须可观测。
- Runtime 恢复后不能继续使用失效安全状态。
- 授权结果必须可审计。

---

# 26. ASDF Module Structure

建议新增：

```text
ailisp-harness/
  src/
    identity/
      package.lisp
      identity.lisp
      principal.lisp
      credential.lisp
      authentication.lisp

    tenant/
      package.lisp
      tenant.lisp
      membership.lisp
      isolation.lisp

    authorization/
      package.lisp
      authorization-request.lisp
      authorization-decision.lisp
      authorization-engine.lisp
      policy-evaluation.lisp

    capability/
      package.lisp
      capability.lisp
      issuance.lisp
      validation.lisp
      revocation.lisp

    delegation/
      package.lisp
      delegation.lisp
      delegation-chain.lisp
      delegation-manager.lisp

    trust/
      package.lisp
      trust-record.lisp
      trust-evidence.lisp
      trust-engine.lisp

    federation/
      package.lisp
      federation.lisp
      identity-mapping.lisp
      federation-adapter.lisp

    governance/
      package.lisp
      policy-registry.lisp
      policy-administration.lisp
      audit.lisp

    security/
      package.lisp
      security-manager.lisp
      security-context.lisp

    dsl/
      identity-dsl.lisp
      tenant-dsl.lisp
      policy-dsl.lisp
      delegation-dsl.lisp

  tests/
    identity-tests.lisp
    tenant-tests.lisp
    authorization-tests.lisp
    capability-tests.lisp
    delegation-tests.lisp
    trust-tests.lisp
    federation-tests.lisp
    security-integration-tests.lisp
```

ASDF Systems：

```text
ailisp-harness-identity
ailisp-harness-tenant
ailisp-harness-authentication
ailisp-harness-authorization
ailisp-harness-capability
ailisp-harness-delegation
ailisp-harness-trust
ailisp-harness-federation
ailisp-harness-governance
ailisp-harness-security
ailisp-harness-security-dsl
ailisp-harness-security-tests
```

依赖原则：

- Identity 不依赖 Agent Runtime。
- Authorization 不依赖 Tool 实现。
- Capability 不依赖 Marketplace。
- Trust 不依赖具体 Agent 类型。
- Tenant 是基础设施层模块。
- Agent Runtime 通过 Security Manager 使用安全能力。
- Execution Backend 不直接依赖 Policy Administration。
- Marketplace 不具有身份和权限签发能力。

---

# 27. Implementation Roadmap

采用渐进式实现，不在初期引入复杂的企业 IAM 基础设施。

## Phase 1：Identity and Principal Foundation

实现：

- Identity
- Principal
- Agent Identity
- Tenant
- Tenant Context
- Identity Registry
- PostgreSQL Persistence

目标：所有 Agent 和 Runtime 都拥有明确的身份。

## Phase 2：Authorization and Capability

实现：

- Authorization Request
- Authorization Decision
- Policy Registry
- Capability Manager
- Capability Validation
- Revocation

目标：所有 Tool、Memory、Execution 操作具有统一授权入口。

## Phase 3：Delegation and Cross-Agent Security

实现：

- Delegation Object
- Delegation Chain
- Capability Narrowing
- Agent Handoff Authorization
- Cross-Agent Access Control

目标：子 Agent 不能扩大父 Agent 权限。

## Phase 4：Trust Management

实现：

- Trust Record
- Trust Evidence
- Trust Policy
- Publisher Trust
- Tool Provider Trust
- External Agent Trust

目标：身份、来源和行为信任能够独立评估。

## Phase 5：Tenant Governance and Federation

实现：

- Tenant Administration
- Tenant Isolation
- Federation
- Identity Mapping
- Cross-Tenant Authorization
- Emergency Revocation

目标：支持多租户和跨组织协作。

## Phase 6：Workbench and Advanced Governance

实现：

- Principal Inspector
- Delegation Graph
- Policy Explorer
- Trust Dashboard
- Security Audit Explorer
- Policy Simulation
- Authorization Explainability

目标：安全策略可以观察、测试、调试和审计。

---

# 28. Acceptance Criteria

RFC-0017 的第一版实现必须至少通过以下验收条件：

| # | 验收条件 |
|---:|---|
| 1 | 所有 Agent 都有稳定 Identity |
| 2 | Agent Instance 和 Agent Definition 身份分离 |
| 3 | Agent Run 绑定 Principal Context |
| 4 | Runtime 拥有独立 Workload Identity |
| 5 | Identity 与 Principal 分离 |
| 6 | Authentication 与 Authorization 分离 |
| 7 | Tenant Context 由可信系统创建 |
| 8 | 所有租户资源具有 Tenant Ownership |
| 9 | Repository 自动应用 Tenant Filter |
| 10 | 跨租户访问默认拒绝 |
| 11 | Authorization Decision 结构化 |
| 12 | 支持 Allow、Deny、Approval 和 Indeterminate |
| 13 | 支持 RBAC、ABAC 和基本 ReBAC |
| 14 | Capability 只能由 Capability Manager 签发 |
| 15 | Capability 具有明确 Subject 和 Audience |
| 16 | Capability 支持有效期和撤销 |
| 17 | Capability 支持 Resource 和 Action Scope |
| 18 | Capability 支持约束条件 |
| 19 | Delegation 具有明确的委派双方 |
| 20 | Delegation 不得扩大原始权限 |
| 21 | 支持 Delegation Chain |
| 22 | 支持最大委派深度 |
| 23 | 祖先委派撤销能够使后代委派失效 |
| 24 | Agent Handoff 必须执行授权检查 |
| 25 | Agent Discovery 遵守 Tenant ACL |
| 26 | Agent 不能读取其他 Agent 的 Memory，除非获得授权 |
| 27 | Trust Level 不等同于权限等级 |
| 28 | Trust Evidence 具有来源和有效期 |
| 29 | 支持外部 Identity Federation |
| 30 | 外部身份不能直接映射为 System Principal |
| 31 | Policy 具有版本管理 |
| 32 | 支持紧急 Deny 和撤销 |
| 33 | Runtime Cache 不能绕过撤销 |
| 34 | Credential 不进入 Prompt 和普通日志 |
| 35 | Security Audit 采用追加式记录 |
| 36 | 支持 Identity Kill Switch |
| 37 | 支持 Tenant Kill Switch |
| 38 | 支持 Capability Kill Switch |
| 39 | 支持 Delegation Kill Switch |
| 40 | 安全策略变更具有审计记录 |
| 41 | 所有授权决策具有 Trace |
| 42 | 支持跨 Agent 权限继承测试 |
| 43 | 支持 Tenant Isolation 安全测试 |
| 44 | 支持 Credential Rotation |
| 45 | 支持 Runtime 重启后的安全状态恢复 |
| 46 | 支持 Policy Simulation |
| 47 | 支持 Delegation Graph 可视化 |
| 48 | 支持模块化单体部署 |
| 49 | 授权失败不会自动降级为无权限检查执行 |
| 50 | 未通过安全测试的策略不得进入生产激活状态 |

---

# 29. Performance and Scalability

身份和授权检查会进入 Agent 的高频执行路径，因此必须兼顾安全性与性能。

建议采用：

## 29.1 Authorization Cache

缓存键至少包含：

```text
principal_id
tenant_id
resource_id
action
capability_id
delegation_chain_hash
policy_version
revocation_epoch
```

缓存结果必须有明确 TTL。

策略版本、身份状态或撤销版本变化时，相关缓存必须失效。

## 29.2 Local Verification

对具有有效签名的短期凭证，可以在 Runtime 本地进行密码学验证。

但以下操作仍可能需要在线验证：

- 高风险资源访问
- Capability 撤销检查
- Delegation 祖先撤销检查
- Tenant 状态变更
- 紧急安全策略
- 跨租户访问

## 29.3 Authorization Batching

对于明确无副作用且权限条件一致的批量读取，可以批量完成授权评估。

不得为了减少延迟而跳过不同 Resource 的权限检查。

## 29.4 Initial Performance Targets

以下为第一版工程目标，需通过基准测试验证，而非预设性能承诺：

| 指标 | 目标 |
|---|---:|
| 本地缓存授权检查 P95 | 5 ms 以内 |
| 单次本地身份解析 P95 | 10 ms 以内 |
| 普通数据库授权查询 P95 | 30 ms 以内 |
| 本地 Capability 签名验证 P95 | 5 ms 以内 |
| 紧急撤销传播 | 目标 5 秒以内 |
| 授权审计写入 | 不阻塞无副作用的低风险读取路径 |

高风险操作必须优先满足安全一致性，而不是为了达到延迟指标牺牲撤销有效性。

---

# 30. Architectural Decisions

## AD-001：Principal Is the Unified Security Subject

所有授权判断以 Principal 为主体，而不是直接以 Agent Name、Plugin Name 或 Runtime Object 为主体。

## AD-002：Agent Has Independent Identity

Agent 是独立安全主体，不是 User 的简单扩展。

## AD-003：Tenant Is a First-Class Security Boundary

Tenant 不只是业务分类字段，而是授权和数据隔离的基础边界。

## AD-004：Capability Is the Runtime Authorization Artifact

Agent 和 Tool 的实际执行权限由 Capability 表达。

## AD-005：Delegation Uses Capability Narrowing

委派通过收紧权限实现，不允许权限扩张。

## AD-006：Trust Is Independent from Authorization

信任是授权决策的输入，不是授权本身。

## AD-007：Security Manager Is the Sole Coordination Entry Point

所有身份、授权、Capability 和 Delegation 的关键操作必须经过 Security Manager。

## AD-008：Authorization Is Fail-Closed

无法确认安全状态时，不能默认允许执行。

## AD-009：Policy Is Versioned and Auditable

策略必须有版本，所有重要变更必须审计。

## AD-010：Federation Is Explicit

外部身份不自动成为内部可信身份。

## AD-011：Lisp Image Is Not a Security Boundary

Common Lisp Package、CLOS 对象、动态变量和 Runtime Context 均不能作为安全隔离边界。

## AD-012：Start with a Modular Monolith

第一版采用 SBCL + CLOS + PostgreSQL 实现模块化单体，不引入独立 IAM 微服务、专用图数据库或复杂分布式策略系统。

---

# 31. Final Architecture

RFC-0017 完成后，Agent Harness 的安全架构将形成以下结构：

```text
                       Human Users
                            |
                            v
                    Identity Providers
                            |
                            v
+------------------------------------------------------+
|                 Identity and Trust Plane             |
|                                                      |
|  Identity Registry     Principal Registry            |
|  Authentication        Tenant Manager                |
|  Authorization         Policy Registry               |
|  Capability Manager    Delegation Manager            |
|  Trust Engine          Federation Manager            |
|  Governance Manager    Security Audit                |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                    Agent Harness                     |
|                                                      |
|  Runtime                                               |
|    |                                                 |
|    +---- Agent A                                     |
|    |       |                                         |
|    |       +---- Skill                               |
|    |       +---- Tool                                |
|    |       +---- Workflow                            |
|    |       +---- Memory                              |
|    |       +---- Agent B                             |
|    |                                                 |
|    +---- Agent C                                     |
|    +---- Plugin                                      |
|    +---- Marketplace                                 |
+----------------------------+-------------------------+
                             |
                             v
+------------------------------------------------------+
|                 Execution and Data Plane             |
|                                                      |
|  Tool Runtime                                        |
|  Execution Backend                                   |
|  Memory Storage                                      |
|  Artifact Storage                                    |
|  External Services                                   |
+------------------------------------------------------+
                             |
                             v
                     Audit and Observability
```

最终需要形成的安全闭环：

```text
Identity
   |
   v
Authentication
   |
   v
Principal Resolution
   |
   v
Tenant Isolation
   |
   v
Trust Evaluation
   |
   v
Authorization
   |
   v
Capability Issuance
   |
   v
Delegation
   |
   v
Execution
   |
   v
Audit
   |
   v
Revocation / Governance
```

**RFC-0017 的核心成果不是增加一个 IAM 模块，而是让整个 Agent Harness 中的每一个主体、每一次权限传递、每一次跨 Agent 调用和每一次资源访问，都具有明确的身份、授权来源、信任依据和可审计的责任链。**

后续可以制定 **RFC-0018：Agent Governance, Human Oversight and Policy Lifecycle Management**，进一步统一人工审批、策略变更、风险分级、Agent 行为边界和生产环境治理。
