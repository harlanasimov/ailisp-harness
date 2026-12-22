# RFC-0006: Execution Backend and Security Isolation

- **Status:** Draft
- **Version:** 0.1.0
- **Target Implementation:** Common Lisp / SBCL
- **Architecture:** Capability-based Security + Isolated Execution Backends
- **Object Model:** CLOS
- **Initial Deployment:** Single-machine Modular Monolith
- **Persistence:** PostgreSQL
- **Dependencies:** RFC-0001, RFC-0002, RFC-0003, RFC-0004, RFC-0005

---

# 1. Abstract

本 RFC 定义 AILisp Harness 的 Execution Backend and Security Isolation 架构。

目标是为 Agent、Tool 和 Multi-Agent 系统提供统一、安全、可审计的外部执行基础设施。

系统需要支持以下执行环境：

1. 本地代码执行。
2. Shell 命令执行。
3. 文件系统访问。
4. 浏览器自动化。
5. 容器执行。
6. 远程 Worker。
7. 长时间运行的外部进程。
8. 多 Agent 并发执行。
9. 受控网络访问。
10. 文件和 Artifact 交换。

同时定义：

- Capability-based Authorization。
- Execution Profile。
- Security Principal。
- Permission Boundary。
- Filesystem Isolation。
- Process Isolation。
- Network Isolation。
- Container Isolation。
- Remote Worker Authentication。
- Secret Management。
- Resource Limits。
- Execution Audit。
- Cancellation and Recovery。

本 RFC 不允许 Agent 或 Tool 默认在 SBCL Lisp Image 中执行不受信任的代码。

**核心设计原则：Agent 可以请求执行，不能自行获得执行权限；Tool 可以发起执行，不能绕过 Security Manager；Backend 可以执行操作，不能自行扩大授权范围。**

---

# 2. Design Principles

## 2.1 Separate Decision from Execution

系统必须区分四个角色：

| 组件 | 职责 |
|---|---|
| Agent | 决定需要完成什么工作 |
| Tool Runtime | 将请求转换为标准化 Tool Execution |
| Security Manager | 验证身份、Capability 和 Policy |
| Execution Backend | 在受控环境中执行实际操作 |

执行流程：

```text
Agent
  |
  v
Tool Runtime
  |
  v
Execution Request
  |
  v
Security Manager
  |
  +---- Denied
  |
  v
Execution Policy
  |
  v
Execution Backend
  |
  v
Execution Result
  |
  v
Audit / Persistence
  |
  v
Agent
```

模型输出、Agent 意图和 Tool Definition 都不能代替授权。

## 2.2 Default Deny

默认拒绝。

未明确授予的能力一律不可用。

例如：

- 没有文件读取权限，不得读取文件。
- 没有文件写入权限，不得修改文件。
- 没有 Shell 权限，不得启动 Shell。
- 没有网络权限，不得访问网络。
- 没有浏览器权限，不得启动浏览器。
- 没有容器权限，不得创建容器。
- 没有进程管理权限，不得操作其他进程。

## 2.3 Least Privilege

每个 Agent、Tool 和 Execution Task 只能获得完成当前任务所需的最小权限。

禁止将 Runtime 管理员权限直接传递给 Agent。

## 2.4 Isolation by Default

不可信代码必须在 Lisp Image 之外执行。

初始实现应优先使用操作系统进程隔离和容器隔离。

高风险或多租户执行应使用更强的虚拟化边界。

## 2.5 Explicit Execution Profiles

执行环境必须由 Execution Profile 明确描述。

不能仅通过 Shell 参数或 Tool 名称隐式决定安全级别。

## 2.6 Auditable Execution

每次执行都必须能够追踪：

- 谁发起执行。
- 为哪个 Agent 执行。
- 属于哪个 Task。
- 使用了什么 Capability。
- 命中了什么 Security Policy。
- 在哪个 Backend 执行。
- 访问了什么资源。
- 执行了什么操作。
- 结果是什么。
- 是否发生权限拒绝。
- 是否发生资源超限。

---

# 3. Scope

## 3.1 In Scope

本 RFC 定义：

- Execution Backend Interface。
- Execution Request / Result。
- Execution Profile。
- Execution Session。
- Process Backend。
- Shell Backend。
- Filesystem Backend。
- Browser Backend。
- Container Backend。
- Remote Worker Backend。
- Capability Model。
- Authorization Engine。
- Security Policy。
- Filesystem Sandbox。
- Network Policy。
- Resource Limits。
- Secret Injection。
- Audit Log。
- Cancellation。
- Execution Recovery。
- Security Testing。

## 3.2 Out of Scope

| 领域 | 规范 |
|---|---|
| Agent 生命周期 | RFC-0003 |
| Agent-to-Agent Coordination | RFC-0005 |
| Plugin 生命周期 | RFC-0004 |
| Model Provider | RFC-0002 |
| Memory | RFC-0007 |
| Persistence Schema | RFC-0009 |
| Agent DSL | RFC-0008 |
| 具体容器运行时实现 | Backend Adapter |
| 完整企业 IAM 系统 | Future Extension |

---

# 4. Threat Model

## 4.1 Protected Assets

系统需要保护：

- Lisp Runtime。
- Host Operating System。
- 用户文件。
- 项目源码。
- 数据库。
- API Credentials。
- SSH Keys。
- Cloud Credentials。
- Browser Sessions。
- Model Provider API Keys。
- Memory Store。
- Agent Context。
- 其他 Agent 的私有数据。
- 网络和云资源。
- 远程 Worker。

## 4.2 Threat Actors

考虑以下风险来源：

1. 恶意或被攻陷的 Agent。
2. 恶意 Tool。
3. Prompt Injection。
4. 恶意用户输入。
5. 恶意网页内容。
6. 被污染的第三方依赖。
7. 不可信源代码。
8. 被攻陷的 Remote Worker。
9. 恶意 Plugin。
10. 被滥用的合法 Capability。

必须注意：即使 Agent 本身由可信代码构成，其接收的模型输出、网页内容、文件内容和 Tool Result 仍可能是不可信数据。

## 4.3 Threat Scenarios

| 威胁 | 目标 | 防护 |
|---|---|---|
| Prompt Injection | 诱导越权操作 | Policy 独立于模型上下文 |
| Path Traversal | 访问沙箱外文件 | Path Canonicalization + OS Isolation |
| Command Injection | 执行额外命令 | Structured Process API |
| Credential Theft | 获取 API Key | Secret Broker + Redaction |
| Network Exfiltration | 向外部传输数据 | Egress Policy |
| Container Escape | 访问 Host | OS Sandbox / VM Boundary |
| Process Abuse | 消耗 Host 资源 | Resource Limits |
| Cross-Agent Access | 访问其他 Agent 数据 | Identity + Capability |
| Worker Compromise | 伪造执行结果 | Mutual Authentication + Signed Result |
| Replay Attack | 重复执行副作用 | Idempotency + Replay Protection |

## 4.4 Security Boundary

本系统必须区分：

- Application-level Isolation。
- Process-level Isolation。
- Container-level Isolation。
- Virtual Machine Isolation。
- Remote Execution Isolation。

这些隔离等级不等价。

Common Lisp Package、CLOS Object、Dynamic Binding、Agent Context 和 Plugin Namespace 都不是安全边界。

尤其不能把多个不可信 Agent 放在同一个 Lisp Image 中，并将 Package Namespace 当作权限隔离机制。

---

# 5. Execution Architecture

## 5.1 Architecture Overview

```text
                  AILisp Harness Runtime
                           |
             +-------------+-------------+
             |             |             |
         Agent Runtime  Tool Runtime  Multi-Agent
             |             |             |
             +-------------+-------------+
                           |
                    Execution Service
                           |
                    Security Manager
                           |
                    Policy Engine
                           |
                   Capability Registry
                           |
                    Execution Router
                           |
          +----------------+----------------+
          |                |                |
          v                v                v
     Local Process      Container       Remote Worker
       Backend           Backend          Backend
          |                |                |
          +----------------+----------------+
                           |
                    Execution Result
                           |
                 Audit / Persistence
```

## 5.2 Execution Service

Execution Service 是所有外部执行请求的统一入口。

它负责：

- 接收 Execution Request。
- 验证请求结构。
- 验证 Agent Identity。
- 检查 Capability。
- 解析 Execution Profile。
- 选择 Backend。
- 创建 Execution Session。
- 执行资源限制。
- 管理生命周期。
- 处理取消和超时。
- 保存结果和审计事件。

Agent 和 Tool 不得直接调用底层 Backend Adapter。

## 5.3 Backend Independence

Backend 是可替换的实现。

同一个 Execution Request 可以由不同 Backend 执行，但必须满足其 Execution Profile 的安全要求。

例如：

```text
Python Execution Request
       |
       +---- Local Process Backend
       |
       +---- Container Backend
       |
       +---- Remote Worker Backend
```

Backend 选择不能降低已经确定的安全等级。

---

# 6. Execution Object Model

## 6.1 Execution Request

```lisp
(defclass execution-request ()
  ((id
    :initarg :id
    :reader execution-request-id)

   (principal
    :initarg :principal
    :reader execution-request-principal)

   (agent-id
    :initarg :agent-id
    :reader execution-request-agent-id)

   (task-id
    :initarg :task-id
    :initform nil
    :reader execution-request-task-id)

   (run-id
    :initarg :run-id
    :initform nil
    :reader execution-request-run-id)

   (operation
    :initarg :operation
    :reader execution-request-operation)

   (profile-id
    :initarg :profile-id
    :reader execution-request-profile-id)

   (input
    :initarg :input
    :reader execution-request-input)

   (resource-limits
    :initarg :resource-limits
    :reader execution-request-resource-limits)

   (capability-token
    :initarg :capability-token
    :reader execution-request-capability-token)

   (deadline
    :initarg :deadline
    :initform nil
    :reader execution-request-deadline)

   (idempotency-key
    :initarg :idempotency-key
    :initform nil
    :reader execution-request-idempotency-key)

   (metadata
    :initarg :metadata
    :initform nil
    :reader execution-request-metadata)))
```

## 6.2 Execution Result

```lisp
(defstruct execution-result
  execution-id
  status
  exit-code
  stdout-reference
  stderr-reference
  artifact-references
  started-at
  ended-at
  resource-usage
  error-code
  error-message
  metadata)
```

大文件输出应存储为 Artifact Reference，而不是无限制保存在 Lisp Heap 中。

## 6.3 Execution Session

```lisp
(defclass execution-session ()
  ((id
    :initarg :id
    :reader execution-session-id)

   (backend-id
    :initarg :backend-id
    :reader execution-session-backend-id)

   (request-id
    :initarg :request-id
    :reader execution-session-request-id)

   (state
    :initform :created
    :accessor execution-session-state)

   (process-reference
    :initform nil
    :accessor execution-session-process-reference)

   (started-at
    :initform nil
    :accessor execution-session-started-at)

   (ended-at
    :initform nil
    :accessor execution-session-ended-at)

   (resource-usage
    :initform nil
    :accessor execution-session-resource-usage)))
```

## 6.4 Identity

```lisp
(defclass security-principal ()
  ((id
    :initarg :id
    :reader principal-id)

   (principal-type
    :initarg :principal-type
    :reader principal-type)

   (tenant-id
    :initarg :tenant-id
    :initform nil
    :reader principal-tenant-id)

   (attributes
    :initarg :attributes
    :initform nil
    :reader principal-attributes)))
```

Principal Type 初始支持：

```text
:user
:agent
:tool
:plugin
:runtime
:worker
:service
```

所有 Identity ID 必须是稳定的 opaque identifier。

不能使用 Lisp Object Identity 作为跨进程身份。

---

# 7. Execution State Machine

Execution Session 状态：

```text
CREATED
   |
   v
VALIDATING
   |
   v
AUTHORIZED
   |
   v
QUEUED
   |
   v
STARTING
   |
   v
RUNNING
   |
   +------> WAITING
   |           |
   |           v
   +-------- RUNNING
   |
   v
FINALIZING
   |
   v
COMPLETED
```

终止状态：

```text
FAILED
CANCELLED
TIMED_OUT
REJECTED
INDETERMINATE
```

合法状态转换必须通过：

```lisp
(defgeneric transition-execution-state
    (session new-state &key reason))
```

非法状态转换触发：

```lisp
invalid-execution-state-transition
```

`INDETERMINATE` 表示无法确认外部执行是否已经完成，尤其适用于 Worker 断连或进程崩溃期间发生的副作用。

不能将 `INDETERMINATE` 自动转换成 `FAILED` 并重试。

---

# 8. Execution Backend Interface

## 8.1 Abstract Backend

```lisp
(defclass execution-backend ()
  ((id
    :initarg :id
    :reader backend-id)

   (name
    :initarg :name
    :reader backend-name)

   (capabilities
    :initarg :capabilities
    :reader backend-capabilities)

   (status
    :initform :stopped
    :accessor backend-status)

   (configuration
    :initarg :configuration
    :reader backend-configuration)))
```

## 8.2 Generic Functions

```lisp
(defgeneric initialize-backend (backend runtime))

(defgeneric start-backend (backend))

(defgeneric stop-backend (backend))

(defgeneric dispose-backend (backend))

(defgeneric backend-health (backend))

(defgeneric backend-capability-descriptor (backend))

(defgeneric execute (backend request))

(defgeneric cancel-execution (backend execution-id))

(defgeneric execution-status (backend execution-id))

(defgeneric terminate-execution (backend execution-id))

(defgeneric collect-execution-output (backend execution-id))

(defgeneric cleanup-execution (backend execution-id))
```

所有 Agent 和 Tool 都通过 Execution Service 调用这些接口。

## 8.3 Backend Capability Descriptor

```lisp
(defstruct backend-capability-descriptor
  operations
  supported-languages
  filesystem-isolation
  network-isolation
  process-isolation
  container-isolation
  resource-enforcement
  browser-support
  remote-execution
  streaming-output
  cancellation
  artifact-transfer)
```

Backend 声明能力不代表其自动获得权限。

Security Manager 必须独立验证请求是否满足安全要求。

---

# 9. Execution Profiles

## 9.1 Purpose

Execution Profile 定义执行环境的安全属性。

Agent 只能请求使用已经授权的 Profile。

不能任意修改 Profile 的安全限制。

## 9.2 Profile Object

```lisp
(defclass execution-profile ()
  ((id
    :initarg :id
    :reader execution-profile-id)

   (name
    :initarg :name
    :reader execution-profile-name)

   (isolation-level
    :initarg :isolation-level
    :reader execution-profile-isolation-level)

   (allowed-operations
    :initarg :allowed-operations
    :reader execution-profile-allowed-operations)

   (filesystem-policy
    :initarg :filesystem-policy
    :reader execution-profile-filesystem-policy)

   (network-policy
    :initarg :network-policy
    :reader execution-profile-network-policy)

   (process-policy
    :initarg :process-policy
    :reader execution-profile-process-policy)

   (resource-limits
    :initarg :resource-limits
    :reader execution-profile-resource-limits)

   (secret-policy
    :initarg :secret-policy
    :reader execution-profile-secret-policy)

   (audit-policy
    :initarg :audit-policy
    :reader execution-profile-audit-policy)))
```

## 9.3 Isolation Levels

建议：

| Level | 名称 | 适用场景 |
|---|---|---|
| L0 | In-process Trusted | 可信内部代码 |
| L1 | Restricted Process | 受限本地工具 |
| L2 | OS Sandbox | 不可信脚本 |
| L3 | Container Sandbox | 普通 Agent 代码执行 |
| L4 | VM Isolation | 高风险或多租户执行 |
| L5 | Remote Isolated Worker | 远程和弹性执行 |

L0 不得用于执行不可信模型生成代码。

L1 不应被视为强安全边界。

L2-L5 的实际隔离强度取决于操作系统、配置和部署环境，必须通过测试验证，不能仅凭 Profile 名称认定安全。

## 9.4 Default Profiles

建议内置：

```text
trusted-internal
restricted-shell
python-sandbox
node-sandbox
browser-sandbox
container-sandbox
remote-worker
```

Profile 应版本化。

已运行的 Execution Session 应保留创建时使用的 Profile Version，避免运行中配置变化导致语义不确定。

---

# 10. Capability-based Security

## 10.1 Capability Model

Capability 是主体执行特定操作的授权凭证。

建议使用：

```lisp
(defstruct capability
  id
  issuer
  subject
  resource
  actions
  constraints
  issued-at
  expires-at
  delegation-policy
  revocation-id)
```

示例：

```lisp
(make-capability
 :id "cap-001"
 :issuer "security-manager"
 :subject "agent-research"
 :resource "filesystem:workspace/research"
 :actions '(:read :write)
 :constraints '(:max-bytes 10485760)
 :expires-at ...)
```

实际实现可以使用不可伪造的内部 Capability Reference 或签名令牌。

不能直接信任 Agent 自行构造的 Lisp Struct。

## 10.2 Capability Scope

Capability 必须绑定：

- Subject。
- Resource。
- Action。
- Scope。
- Constraints。
- Expiration。
- Issuer。
- Delegation Policy。

## 10.3 Capability Examples

```text
filesystem:read
filesystem:write
filesystem:list

process:spawn
process:terminate

shell:execute

network:connect
network:http-request

browser:navigate
browser:interact

container:create
container:execute

execution:cancel
execution:inspect

artifact:read
artifact:write

secret:request
```

Capability 必须尽可能细粒度。

例如 `filesystem:read` 不能自动包含任意文件系统路径。

## 10.4 Authorization Algorithm

```text
Execution Request
       |
       v
Authenticate Principal
       |
       v
Resolve Capability
       |
       v
Validate Subject
       |
       v
Validate Resource
       |
       v
Validate Action
       |
       v
Validate Constraints
       |
       v
Validate Expiration / Revocation
       |
       v
Evaluate Security Policy
       |
       +---- Deny
       |
       v
Authorize Execution
```

API：

```lisp
(defgeneric authorize-execution
    (security-manager principal request))

(defgeneric validate-capability
    (security-manager capability principal resource action))

(defgeneric revoke-capability
    (security-manager capability-id))

(defgeneric delegate-capability
    (security-manager capability target constraints))

(defgeneric effective-capabilities
    (security-manager principal))
```

## 10.5 Capability Delegation

子 Agent 的有效权限：

```text
Child Effective Capabilities
    =
Parent Effective Capabilities
    INTERSECT
Delegation Policy
    INTERSECT
Target Agent Policy
    INTERSECT
Runtime Security Policy
```

子 Agent 不得通过委派获得来源 Agent 本身无权委派的权限。

## 10.6 Capability Revocation

系统必须支持：

- Immediate Revocation。
- Expiration。
- Session-bound Capability。
- Task-bound Capability。
- Agent-bound Capability。

对于已经运行的 Execution Session，撤销策略必须明确：

- 阻止新执行。
- 取消现有执行。
- 仅阻止后续敏感操作。

高风险权限撤销默认应触发相关活动执行的安全检查和必要取消。

---

# 11. Security Policy Engine

## 11.1 Policy Evaluation

Capability 负责表达主体持有什么授权。

Policy Engine 负责判断当前操作是否允许。

两者不能合并成单一布尔字段。

Policy 输入：

```text
Principal
Action
Resource
Execution Profile
Task Context
Runtime Context
Capability Grants
Risk Classification
Environment Attributes
```

Policy 输出：

```lisp
(defstruct policy-decision
  decision
  reason
  matched-rules
  obligations
  approval-required
  audit-level)
```

Decision：

```text
:allow
:deny
:require-approval
:allow-with-constraints
```

## 11.2 Policy API

```lisp
(defgeneric evaluate-policy
    (engine principal action resource context))

(defgeneric register-policy (engine policy))

(defgeneric remove-policy (engine policy-id))

(defgeneric explain-policy-decision
    (engine decision))
```

## 11.3 Policy Precedence

优先级：

1. Runtime Security Invariants。
2. Tenant Security Policy。
3. User Policy。
4. Agent Policy。
5. Task Policy。
6. Execution Profile Policy。
7. Tool Policy。

限制规则优先于宽松规则。

下层 Policy 不得覆盖上层强制拒绝规则。

## 11.4 Human Approval

以下操作可以要求人工审批：

- 删除重要文件。
- 覆盖项目目录。
- 访问敏感文件。
- 向外部网络发送敏感数据。
- 发布代码。
- 部署服务。
- 执行数据库写入。
- 使用高成本云资源。
- 使用生产环境凭证。
- 进行不可逆外部操作。

审批必须绑定具体的操作参数和有效期限。

参数发生变化时必须重新审批。

---

# 12. Filesystem Isolation

## 12.1 Design

Filesystem Backend 负责安全的文件访问。

不能将用户主目录、项目根目录或整个 Host Filesystem 默认暴露给 Agent。

建议使用 Workspace：

```text
workspace/
    |
    +---- agent-001/
    |       |
    |       +---- input/
    |       +---- work/
    |       +---- output/
    |
    +---- agent-002/
    |       |
    |       +---- input/
    |       +---- work/
    |       +---- output/
    |
    +---- shared/
```

实际目录权限和隔离应由操作系统强制执行。

仅仅将 Agent 的工作目录设置为上述路径并不能阻止路径穿越。

## 12.2 Filesystem Policy

```lisp
(defstruct filesystem-policy
  readable-roots
  writable-roots
  executable-roots
  denied-paths
  max-file-size
  max-total-size
  max-files
  follow-symlinks
  allow-hardlinks
  allow-device-files
  allow-mounts)
```

默认建议：

```text
follow-symlinks = false
allow-hardlinks = false
allow-device-files = false
allow-mounts = false
```

## 12.3 Path Validation

文件操作必须：

1. 解析路径。
2. 规范化路径。
3. 检查目标根目录。
4. 检查符号链接。
5. 检查文件类型。
6. 检查权限。
7. 检查文件大小。
8. 检查竞态条件。

不能只使用字符串前缀判断路径是否位于授权目录中。

例如 `/workspace/project-evil` 不应被误认为位于 `/workspace/project` 中。

必须考虑 TOCTOU（Time-of-check to time-of-use）风险。

高安全级别下，应使用操作系统提供的基于目录文件描述符的相对路径访问机制，并限制符号链接解析；不能只依赖 Lisp 层面的路径检查。

## 12.4 File Operations

```lisp
(defgeneric read-workspace-file
    (filesystem path principal))

(defgeneric write-workspace-file
    (filesystem path content principal))

(defgeneric list-workspace-directory
    (filesystem path principal))

(defgeneric delete-workspace-file
    (filesystem path principal))

(defgeneric create-workspace
    (filesystem owner profile))

(defgeneric destroy-workspace
    (filesystem workspace-id))
```

所有操作都必须经过 Security Manager。

## 12.5 Artifact Storage

大文件、模型输入和执行结果应使用 Artifact Store。

Artifact Metadata：

```lisp
(defstruct artifact-reference
  id
  owner-id
  tenant-id
  media-type
  size
  sha256
  storage-uri
  access-policy
  created-at
  expires-at)
```

Agent 只持有 Artifact Reference。

读取内容时重新验证权限。

---

# 13. Process and Shell Execution

## 13.1 Process Backend

Process Backend 负责启动和管理操作系统进程。

必须优先使用结构化参数接口，而不是将所有参数拼接成 Shell 字符串。

示例：

```lisp
(execute-process
 :program "/usr/bin/python3"
 :arguments '("-I" "/workspace/script.py")
 :working-directory "/workspace/work"
 :profile "python-sandbox")
```

实际执行接口应使用经过验证的可执行文件路径和参数列表。

## 13.2 Shell Backend

Shell 执行属于高风险操作。

推荐区分：

- Process Execution：直接启动指定程序。
- Shell Execution：启动 Shell 并解释命令文本。

默认只开放 Process Execution。

Shell Execution 必须额外授权。

## 13.3 Shell Restrictions

Shell Profile 应明确：

- 可执行程序白名单。
- 工作目录。
- 环境变量。
- 文件系统权限。
- 网络权限。
- 进程数量。
- 执行时间。
- 输出大小。
- 子进程策略。

不能仅靠命令字符串黑名单实现 Shell 安全。

## 13.4 Environment Variables

默认不继承 Host 环境变量。

只允许显式注入必要变量。

尤其禁止自动暴露：

- Provider API Keys。
- Database Passwords。
- SSH Agent Socket。
- Cloud Credentials。
- Host Proxy Credentials。
- Runtime Secret Environment Variables。

## 13.5 Process Cleanup

进程取消时应处理：

- 主进程。
- 子进程。
- 进程组。
- 文件描述符。
- 临时目录。
- 网络连接。
- 资源配额。

清理操作必须幂等。

---

# 14. Browser Execution Backend

## 14.1 Browser Architecture

Browser Backend 应使用独立浏览器进程或远程浏览器服务。

```text
Agent
  |
  v
Browser Tool
  |
  v
Security Manager
  |
  v
Browser Backend
  |
  v
Isolated Browser Context
  |
  +---- Page
  +---- Cookies
  +---- Storage
  +---- Downloads
  +---- Network Requests
```

禁止直接共享用户日常浏览器 Profile。

## 14.2 Browser Context Isolation

每个 Browser Session 应有独立：

- Browser Context。
- Cookie Store。
- Local Storage。
- Download Directory。
- Cache。
- Authentication State。
- Network Policy。

不同 Agent 的 Browser Session 默认不能共享登录状态。

## 14.3 Browser Capabilities

```text
browser:launch
browser:navigate
browser:read
browser:click
browser:type
browser:screenshot
browser:download
browser:upload
browser:manage-session
```

高风险操作需要单独授权。

例如：

- 提交表单。
- 发送消息。
- 付款。
- 删除数据。
- 发布内容。
- 上传文件。

## 14.4 Browser Network Policy

浏览器网络访问必须受 Network Policy 控制。

需要防止：

- SSRF。
- 内网探测。
- 云 Metadata Endpoint 访问。
- 本地服务访问。
- 未授权下载。
- 跨域凭证泄漏。

必须在网络层执行限制，而不能只依赖浏览器 URL 检查。

## 14.5 Browser Content Trust

网页内容属于不可信外部数据。

网页中的文字不能修改 Agent Capability，也不能覆盖 Security Policy。

Browser Tool 返回的页面内容必须保留来源信息和不可信标记。

---

# 15. Container Execution Backend

## 15.1 Container Runtime

Container Backend 负责创建、运行和销毁隔离容器。

初始可支持：

- Docker-compatible Runtime。
- Podman。
- OCI Runtime。

Backend Interface 不应依赖某一个具体容器管理工具。

## 15.2 Container Security

容器必须默认采用：

- Non-root User。
- Read-only Root Filesystem。
- Dropped Linux Capabilities。
- No Privileged Mode。
- Restricted Mounts。
- Restricted Network。
- CPU Limits。
- Memory Limits。
- PID Limits。
- File Descriptor Limits。
- Execution Timeout。
- Seccomp。
- AppArmor 或 SELinux（平台支持时）。
- Resource Quotas。

不得将 Docker Socket 或等价的宿主机容器管理权限暴露给不可信容器。

## 15.3 Container Profile

```lisp
(defstruct container-profile
  image
  user
  read-only-root
  filesystem-mounts
  network-mode
  cpu-limit
  memory-limit
  pid-limit
  pids-limit
  capabilities
  seccomp-profile
  apparmor-profile
  environment-policy
  timeout)
```

Container Image 必须使用可信来源和明确版本。

高安全级别下应使用 Digest Pinning，而不是仅依赖可变 Tag。

## 15.4 Image Management

Image 管理需要：

- Registry Allowlist。
- Image Signature Verification。
- Digest Pinning。
- Vulnerability Scanning。
- Image Cache Policy。
- Image Retention Policy。

不能允许 Agent 任意指定一个镜像并获得宿主机资源访问权。

## 15.5 Container Lifecycle

```text
CREATED
   |
   v
CONFIGURED
   |
   v
STARTED
   |
   v
RUNNING
   |
   v
STOPPED
   |
   v
REMOVED
```

任何失败都必须执行资源清理。

---

# 16. Remote Worker Backend

## 16.1 Purpose

Remote Worker 用于：

- 高资源需求执行。
- GPU 计算。
- 大规模并发。
- 不同操作系统环境。
- 独立安全域。
- 弹性扩缩容。

## 16.2 Architecture

```text
             AILisp Harness Runtime
                       |
                Execution Service
                       |
                Worker Scheduler
                       |
               Secure Worker Channel
                       |
        +--------------+--------------+
        |              |              |
        v              v              v
     Worker A       Worker B       Worker C
        |              |              |
     Sandbox        Sandbox        Sandbox
        |              |              |
        +--------------+--------------+
                       |
                 Result Transport
                       |
                Artifact Storage
```

## 16.3 Worker Identity

Worker 必须具有：

- Worker ID。
- Worker Certificate。
- Runtime Identity。
- Supported Profiles。
- Resource Capacity。
- Software Version。
- Health Status。

推荐使用双向 TLS（mTLS）进行 Worker 身份认证和通信保护。

## 16.4 Worker Registration

```lisp
(defgeneric register-worker (registry worker))

(defgeneric unregister-worker (registry worker-id))

(defgeneric discover-workers (registry
                              &key capabilities profile))

(defgeneric worker-health (worker))

(defgeneric worker-capabilities (worker))
```

Worker 注册不能仅凭客户端提交的字符串声明建立信任。

## 16.5 Remote Execution Protocol

协议应支持：

```text
EXECUTION_SUBMIT
EXECUTION_ACCEPTED
EXECUTION_STARTED
EXECUTION_OUTPUT
EXECUTION_HEARTBEAT
EXECUTION_COMPLETED
EXECUTION_FAILED
EXECUTION_CANCEL
EXECUTION_CANCELLED
EXECUTION_STATUS
ARTIFACT_UPLOAD
ARTIFACT_DOWNLOAD
```

所有消息必须包含：

- Protocol Version。
- Worker ID。
- Execution ID。
- Request ID。
- Correlation ID。
- Sequence。
- Timestamp。
- Authentication Context。

消息需要完整性验证和防重放处理。

## 16.6 Worker Trust Boundary

Remote Worker 不应默认获得 Runtime 的全部权限。

Worker 只收到完成任务所需的：

- Execution Payload。
- Capability。
- Artifact References。
- Resource Limits。
- Execution Profile。

Worker 不应持有 Model Provider API Key 或其他与任务无关的 Secret。

## 16.7 Worker Result Validation

远程结果返回后必须验证：

1. Worker 身份。
2. Execution ID。
3. Protocol Version。
4. Result Integrity。
5. Artifact Hash。
6. Execution State。
7. Deadline。
8. Idempotency Key。

Worker 签名可以证明结果来自特定 Worker 身份，但不能证明执行结果本身真实、正确或安全。

---

# 17. Network Isolation

## 17.1 Network Policy

```lisp
(defstruct network-policy
  enabled
  allowed-destinations
  denied-destinations
  allowed-ports
  protocols
  dns-policy
  egress-policy
  ingress-policy
  proxy-policy
  max-bandwidth)
```

## 17.2 Default Policy

默认：

```text
Network Access: Denied
DNS Access: Denied
Inbound Access: Denied
Outbound Access: Denied
```

需要联网的任务必须显式声明网络需求。

## 17.3 SSRF Protection

必须防范：

- Loopback。
- Private IPv4。
- Private IPv6。
- Link-local。
- Multicast。
- Cloud Metadata Endpoints。
- Internal DNS Names。
- DNS Rebinding。
- Redirect-based SSRF。

网络策略必须在连接建立层重新验证最终目标地址。

不能只验证初始 URL。

DNS 解析结果、重定向目标和代理连接目标都必须受到限制。

---

# 18. Secret Management

## 18.1 Design

Secret 不能保存在：

- Agent Prompt。
- Conversation History。
- Task Artifact。
- Tool Result。
- 普通日志。
- 普通 Environment Variable。
- Agent Context。

需要通过 Secret Manager 管理。

## 18.2 Secret Reference

```lisp
(defstruct secret-reference
  id
  owner
  scope
  allowed-principals
  expiration
  access-policy)
```

Agent 只持有 Secret Reference。

不能直接获得全局 Secret Store。

## 18.3 Secret Injection

Secret Manager 应在执行启动阶段完成受控注入。

优先采用：

- File Descriptor。
- Restricted Secret File。
- Short-lived Token。
- Backend-native Secret Mount。

必须避免将 Secret 放入命令行参数和普通环境变量。

## 18.4 Secret Redaction

所有 stdout、stderr、Trace 和 Error Message 都必须经过敏感信息过滤。

但 Redaction 不能作为防止 Secret 泄漏的唯一措施。

核心措施仍然是最小权限和最小 Secret 暴露范围。

---

# 19. Resource Management

## 19.1 Resource Limits

每个 Execution Request 应明确：

```lisp
(defstruct execution-resource-limits
  cpu-time
  wall-clock-time
  memory-bytes
  disk-bytes
  output-bytes
  process-count
  file-descriptor-count
  network-bytes
  open-files
  max-artifacts)
```

## 19.2 Enforcement

资源限制必须由 Backend 和操作系统强制执行。

不能仅由 Lisp Runtime 定期检查并期待进程主动退出。

Linux 环境下优先利用：

- cgroups v2。
- Namespaces。
- Seccomp。
- LSM。
- rlimits。

容器环境应将对应限制映射到实际底层机制。

## 19.3 Resource Accounting

每次执行记录：

- CPU Usage。
- Memory Peak。
- Wall-clock Duration。
- Disk Usage。
- Network Usage。
- Output Size。
- Process Count。

资源使用情况可以反馈到 RFC-0005 Scheduler，用于后续任务调度和预算控制。

---

# 20. Execution Security Lifecycle

完整执行生命周期：

```text
1. Receive Request
        |
        v
2. Validate Request
        |
        v
3. Authenticate Principal
        |
        v
4. Validate Capability
        |
        v
5. Evaluate Security Policy
        |
        v
6. Resolve Execution Profile
        |
        v
7. Reserve Resources
        |
        v
8. Create Isolated Environment
        |
        v
9. Inject Approved Inputs
        |
        v
10. Start Execution
        |
        v
11. Monitor Execution
        |
        v
12. Enforce Resource Limits
        |
        v
13. Collect Output
        |
        v
14. Validate Artifacts
        |
        v
15. Redact Sensitive Output
        |
        v
16. Persist Result and Audit
        |
        v
17. Cleanup Environment
```

每个步骤失败都必须产生明确的错误状态。

不能因为 Cleanup 失败而覆盖原始执行错误。

---

# 21. Cancellation and Recovery

## 21.1 Cancellation

支持：

- User Cancellation。
- Agent Cancellation。
- Task Cancellation。
- Runtime Shutdown。
- Deadline Expiration。
- Policy Revocation。

取消接口：

```lisp
(defgeneric cancel-execution (backend execution-id))

(defgeneric terminate-execution (backend execution-id))

(defgeneric execution-status (backend execution-id))
```

取消是协作性操作，强制终止是 Backend 的最后手段。

## 21.2 Graceful Termination

建议：

1. 发送终止请求。
2. 等待有限时间。
3. 终止进程组或执行环境。
4. 确认进程结束。
5. 清理临时资源。
6. 保存最终状态。

超时后必须有强制终止机制。

## 21.3 Crash Recovery

Runtime 崩溃后：

1. 加载 Execution Session。
2. 检查 Backend 状态。
3. 查询进程或 Worker 状态。
4. 验证 Execution ID 和 Idempotency Key。
5. 获取已有输出。
6. 判断是否可恢复。
7. 判断是否需要人工介入。

如果无法确认执行是否完成，应标记为 `:indeterminate`。

不能因为数据库中没有成功记录，就断言外部操作没有发生。

## 21.4 Cleanup

Cleanup 必须幂等。

即使 Runtime 重启后重复调用，也不能造成新的副作用。

---

# 22. Audit and Observability

## 22.1 Audit Events

```text
execution.requested
execution.validated
execution.authorized
execution.denied
execution.queued
execution.started
execution.output.received
execution.completed
execution.failed
execution.cancelled
execution.timed-out
execution.indeterminate
execution.cleanup.completed
execution.cleanup.failed

security.capability.issued
security.capability.revoked
security.capability.denied
security.policy.evaluated
security.approval.requested
security.approval.granted
security.approval.rejected

worker.registered
worker.unregistered
worker.heartbeat
worker.disconnected
worker.authentication.failed
```

## 22.2 Audit Record

```lisp
(defstruct execution-audit-record
  event-id
  execution-id
  principal-id
  agent-id
  task-id
  backend-id
  profile-id
  operation
  capability-ids
  policy-decision
  timestamp
  result-status
  trace-id
  metadata)
```

## 22.3 Logging Rules

不得记录：

- Secret 明文。
- API Key。
- Password。
- SSH Private Key。
- 完整认证 Cookie。
- 未脱敏的敏感文件内容。

可以记录：

- Artifact Hash。
- Resource Reference。
- Capability ID。
- Policy Decision。
- Execution Metadata。
- Redacted Output。

Audit Log 应与普通 Debug Log 分离，并具有明确的保留策略。

---

# 23. Conditions and Restarts

## 23.1 Conditions

```lisp
(define-condition execution-error (error)
  ((execution-id
    :initarg :execution-id
    :reader execution-error-id)))

(define-condition execution-denied (execution-error) ())

(define-condition capability-invalid (execution-error) ())

(define-condition capability-expired (execution-error) ())

(define-condition policy-denied (execution-error) ())

(define-condition execution-profile-invalid (execution-error) ())

(define-condition backend-unavailable (execution-error) ())

(define-condition execution-timeout (execution-error) ())

(define-condition execution-cancelled (execution-error) ())

(define-condition filesystem-access-denied (execution-error) ())

(define-condition network-access-denied (execution-error) ())

(define-condition resource-limit-exceeded (execution-error) ())

(define-condition worker-unavailable (execution-error) ())

(define-condition worker-authentication-failed (execution-error) ())

(define-condition execution-indeterminate (execution-error) ())

(define-condition execution-cleanup-failed (execution-error) ())
```

## 23.2 Restarts

可以提供：

```lisp
retry-execution
select-alternative-backend
request-user-approval
reduce-resource-limits
cancel-execution
mark-indeterminate
abort-execution
```

安全拒绝不能通过 Restart 自动绕过。

例如，`request-user-approval` 必须经过独立审批流程，而不是让 Agent 自行批准。

---

# 24. Plugin Integration

Execution Backend 应通过 RFC-0004 Plugin System 安装和管理。

建议 Plugin Types：

```text
:execution-backend
:filesystem-backend
:process-backend
:browser-backend
:container-backend
:remote-worker-backend
:secret-provider
:security-policy-provider
```

Plugin Lifecycle：

```text
DISCOVERED
   |
   v
RESOLVED
   |
   v
INSTALLED
   |
   v
INITIALIZED
   |
   v
STARTED
   |
   v
STOPPING
   |
   v
STOPPED
   |
   v
DISPOSED
```

Backend Plugin 必须声明：

- Backend Type。
- Supported Operations。
- Isolation Capabilities。
- Resource Enforcement Capabilities。
- Required Host Dependencies。
- Security Requirements。
- Cleanup Guarantees。

Backend Plugin 不能通过普通 Plugin Configuration 绕过 Security Manager。

Plugin 的加载和执行权限应当分开管理。

---

# 25. ASDF System Organization

建议：

```text
ailisp-harness-security
ailisp-harness-security-principal
ailisp-harness-security-capabilities
ailisp-harness-security-policy
ailisp-harness-security-audit

ailisp-harness-execution-protocol
ailisp-harness-execution-profiles
ailisp-harness-execution-service
ailisp-harness-execution-router
ailisp-harness-execution-process
ailisp-harness-execution-filesystem
ailisp-harness-execution-shell
ailisp-harness-execution-browser
ailisp-harness-execution-container
ailisp-harness-execution-worker
ailisp-harness-execution-artifacts
ailisp-harness-execution-persistence

ailisp-harness-execution-tests
ailisp-harness-security-tests
```

建议 Package：

```text
ailisp-harness.security.protocol
ailisp-harness.security.principal
ailisp-harness.security.capability
ailisp-harness.security.policy
ailisp-harness.security.audit

ailisp-harness.execution.protocol
ailisp-harness.execution.profile
ailisp-harness.execution.service
ailisp-harness.execution.backend
ailisp-harness.execution.process
ailisp-harness.execution.filesystem
ailisp-harness.execution.shell
ailisp-harness.execution.browser
ailisp-harness.execution.container
ailisp-harness.execution.worker
ailisp-harness.execution.artifacts
ailisp-harness.execution.conditions
```

依赖方向：

```text
security.protocol
       |
       +---- principal
       +---- capability
       +---- policy
       +---- audit

execution.protocol
       |
       +---- profile
       +---- backend
       +---- service
                |
                +---- router
                +---- process
                +---- filesystem
                +---- shell
                +---- browser
                +---- container
                +---- worker
                +---- artifacts
```

Execution Service 依赖 Security Protocol。

Security Protocol 不应依赖具体 Execution Backend。

---

# 26. Configuration Example

建议采用声明式 Profile 配置。

```lisp
(define-execution-profile python-sandbox

  (:version "0.1.0")

  (:backend :container)

  (:image "python-runtime@sha256:...")

  (:isolation
    (:level :container)
    (:user :non-root)
    (:read-only-root t)
    (:no-privileged t)
    (:drop-all-capabilities t))

  (:filesystem
    (:read-only-roots ("/workspace/input"))
    (:writable-roots ("/workspace/output"))
    (:max-file-size 10485760)
    (:follow-symlinks nil))

  (:network
    (:enabled nil))

  (:resources
    (:cpu-time 30)
    (:wall-clock-time 60)
    (:memory-bytes 536870912)
    (:process-count 16)
    (:output-bytes 10485760))

  (:secrets
    (:allowed-references nil))

  (:audit
    (:level :detailed)))
```

该 DSL 仅用于定义配置，不允许宏展开期间执行宿主机操作。

实际部署必须检查镜像是否存在、Digest 是否匹配、底层运行时是否支持所声明的隔离属性。

---

# 27. Example: Agent Python Execution

用户要求：

> 分析一个 CSV 文件，计算统计指标并生成图表。

执行过程：

```text
User Request
     |
     v
Coordinator Agent
     |
     v
Create Task
     |
     v
Data Analysis Agent
     |
     v
Request Python Execution
     |
     v
Security Manager
     |
     v
Authorize:
  - Read input CSV
  - Execute Python
  - Write output artifact
  - No network
     |
     v
Container Backend
     |
     v
Python Sandbox
     |
     +---- Read CSV
     +---- Compute Statistics
     +---- Generate Chart
     |
     v
Validate Output Artifacts
     |
     v
Persist Results
     |
     v
Return Artifact References
     |
     v
Agent
```

Agent 不需要获得 Host Filesystem 权限，也不需要访问容器管理接口。

它只需要获得当前 Task 对应的执行能力。

---

# 28. Example: Browser Research Execution

```text
Research Agent
      |
      v
Browser Tool
      |
      v
Security Manager
      |
      v
Validate:
  - Browser Capability
  - Allowed Destination
  - Session Scope
  - Network Policy
      |
      v
Browser Backend
      |
      v
Isolated Browser Context
      |
      v
Read Web Content
      |
      v
Untrusted Content Result
      |
      v
Agent Context
```

网页内容作为不可信输入交给 Agent。

网页不能通过 Prompt Injection 修改工具权限、浏览器策略或 Runtime 配置。

---

# 29. Testing Requirements

## 29.1 Unit Tests

必须测试：

- Principal Authentication。
- Capability Validation。
- Capability Expiration。
- Capability Revocation。
- Capability Delegation。
- Policy Precedence。
- Approval Workflow。
- Execution Profile Validation。
- Execution State Machine。
- Backend Selection。
- Resource Limit Validation。
- Audit Event Generation。
- Secret Redaction。

## 29.2 Filesystem Security Tests

测试：

- Path Traversal。
- Symlink Escape。
- Hardlink Abuse。
- TOCTOU。
- Unauthorized Read。
- Unauthorized Write。
- File Size Limit。
- Directory Boundary。
- Artifact Access Control。

## 29.3 Process Security Tests

测试：

- Shell Injection。
- Environment Variable Leakage。
- Child Process Cleanup。
- Process Timeout。
- Process Limit。
- Output Limit。
- Unauthorized Executable。
- Working Directory Escape。

## 29.4 Browser Security Tests

测试：

- SSRF。
- Redirect-based SSRF。
- DNS Rebinding。
- Private Network Access。
- Cookie Isolation。
- Session Isolation。
- Unauthorized Download。
- Unauthorized Upload。
- Cross-Agent Browser Isolation。

## 29.5 Container Security Tests

测试：

- Privileged Mode Rejection。
- Host Mount Restrictions。
- Container Resource Limits。
- Read-only Root Filesystem。
- Network Isolation。
- PID Limits。
- Container Cleanup。
- Image Digest Validation。
- Runtime Capability Restrictions。

## 29.6 Remote Worker Tests

测试：

- Worker Authentication。
- mTLS Failure。
- Replay Protection。
- Duplicate Execution。
- Worker Disconnect。
- Heartbeat Timeout。
- Result Integrity。
- Artifact Hash Validation。
- Worker Re-registration。
- Indeterminate Execution Recovery。

## 29.7 Adversarial Tests

必须测试：

- Agent 请求未授权文件。
- Agent 伪造 Capability。
- Tool 试图绕过 Execution Service。
- 恶意网页诱导读取 Secret。
- Agent 尝试访问其他 Agent Workspace。
- Worker 返回伪造 Execution Result。
- 恶意插件尝试访问 Host Resources。

---

# 30. Acceptance Criteria

RFC-0006 完成必须满足：

1. 所有外部执行统一经过 Execution Service。
2. 所有执行请求必须验证 Principal。
3. 所有敏感操作必须经过 Capability Authorization。
4. Security Policy 支持 Default Deny。
5. Execution Profile 可版本化。
6. 不可信代码不能直接在 Lisp Image 中执行。
7. 支持独立 Process Backend。
8. 支持受控 Shell Backend。
9. 支持 Filesystem Workspace。
10. 支持 Browser Context Isolation。
11. 支持 Container Backend。
12. 支持 Remote Worker。
13. 支持 Network Egress Policy。
14. 支持 Secret Reference 和受控注入。
15. 支持 CPU、Memory、Disk、Process 和时间限制。
16. 支持 Execution Cancellation。
17. 支持 Execution Recovery。
18. 支持 Indeterminate State。
19. 支持完整 Audit Trail。
20. 支持 Artifact Hash Validation。
21. 支持多 Agent 的权限隔离。
22. 支持 Backend Plugin Lifecycle。
23. 能通过上述 Security Tests。

---

# 31. Implementation Roadmap

## Phase 1: Security Foundation

实现：

- Security Principal。
- Capability Model。
- Policy Engine。
- Execution Request / Result。
- Execution Profile。
- Audit Event。
- Execution Service。

验收：

所有执行请求都必须经过统一授权入口。

## Phase 2: Local Process and Filesystem

实现：

- Process Backend。
- Filesystem Backend。
- Workspace Manager。
- Structured Process API。
- Resource Limits。
- Cancellation。
- Artifact Store。

验收：

Agent 可以在受限 Workspace 中执行可信范围内的本地任务，但不能越权访问 Host Filesystem。

## Phase 3: Container Execution

实现：

- OCI Backend。
- Container Profile。
- Resource Enforcement。
- Network Isolation。
- Image Verification。
- Container Cleanup。

验收：

不可信代码可以在独立容器中执行。

## Phase 4: Browser and Secrets

实现：

- Browser Backend。
- Browser Context Isolation。
- Network Policy。
- Secret Manager Integration。
- Redaction。
- Approval Workflow。

验收：

Agent 可以执行受控浏览器任务，同时保护认证信息和本地网络边界。

## Phase 5: Remote Worker

实现：

- Worker Registry。
- Worker Authentication。
- Secure Worker Protocol。
- Remote Scheduler。
- Artifact Transfer。
- Recovery。
- Reconciliation。

验收：

Execution Service 能够安全调度远程 Worker。

---

# 32. Future Extensions

后续可以考虑：

- Firecracker MicroVM。
- gVisor。
- Kata Containers。
- WASI Runtime。
- GPU Sandbox。
- Confidential Computing。
- Remote Browser Farm。
- Kubernetes Execution Backend。
- Multi-tenant Execution Fabric。
- Hardware-backed Worker Identity。
- Attestation。
- Policy-as-Code。
- Advanced Data Loss Prevention。

这些能力不应阻碍初始单机版本实现。

需要根据实际威胁模型选择隔离技术，不能仅因为技术名称先进就假设其安全。

---

# 33. Relationship to Previous RFCs

```text
RFC-0001: Runtime Architecture
       |
       +--------------------------+
       |                          |
       v                          v
RFC-0004: Plugin Lifecycle   RFC-0002: Model Gateway
       |                          |
       +------------+-------------+
                    |
                    v
             RFC-0003: Agent Runtime
                    |
                    v
          RFC-0005: Multi-Agent
                    |
                    v
         RFC-0006: Execution Backend
              and Security Isolation
                    |
          +---------+----------+
          |         |          |
          v         v          v
      Process   Container   Remote Worker
          |         |          |
          +---------+----------+
                    |
                    v
             Security Manager
                    |
          +---------+----------+
          |         |          |
          v         v          v
      Capability  Policy     Audit
```

---

# 34. Final Architectural Decisions

| Area | Decision |
|---|---|
| Execution Entry | Unified Execution Service |
| Authorization | Capability-based |
| Policy | Default Deny |
| Security Boundary | OS-enforced Isolation |
| Trusted Internal Code | In-process permitted |
| Untrusted Code | Outside Lisp Image |
| Local Execution | Process Backend |
| Shell | Explicitly Authorized |
| Filesystem | Workspace + OS Isolation |
| Browser | Isolated Browser Context |
| Container | OCI-compatible Backend |
| Remote Execution | Authenticated Worker Protocol |
| Network | Explicit Egress Policy |
| Secrets | Secret Reference + Controlled Injection |
| Resources | OS-enforced Limits |
| Recovery | Idempotency + Reconciliation |
| Audit | Structured Execution Audit |
| Extensibility | RFC-0004 Plugin System |
| Initial Deployment | Single-machine Modular Monolith |
| Future Deployment | Distributed Execution Fabric |

---

# 35. Final Architectural Principle

AILisp Harness 必须坚持以下安全边界：

1. Agent 是决策主体，不是权限主体。
2. Tool 是操作入口，不是安全边界。
3. Capability 是授权凭证，不是模型上下文。
4. Security Policy 是独立于 LLM 的强制约束。
5. Execution Backend 是隔离执行边界。
6. Lisp Image 只运行可信的 Runtime 和 Plugin 代码。
7. 不可信代码必须在独立执行环境中运行。
8. Secret 只能在必要时短暂注入。
9. 多 Agent 之间默认不共享权限和私有数据。
10. 所有执行都必须能够审计、取消和恢复。

**最重要的原则：Agent 可以决定请求什么操作，但不能决定自己拥有什么权限；执行环境必须由 Runtime 和操作系统共同约束，而不能依赖模型遵守 Prompt 中的安全要求。**

AILisp Harness 的安全设计应采用“Lisp 控制平面 + 操作系统隔离执行平面”的结构。Common Lisp 负责 Agent、Policy、调度、生命周期和协调；操作系统、容器和虚拟化技术负责真正的进程、文件、网络和资源隔离。