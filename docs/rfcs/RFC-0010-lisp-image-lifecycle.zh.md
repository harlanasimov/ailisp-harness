# RFC-0010: Lisp Image Lifecycle, Live Programming and Development Environment

- **RFC:** 0010
- **Title:** Lisp Image Lifecycle, Live Programming and Development Environment
- **Status:** Draft
- **Version:** 0.1.0
- **Created:** 2026-12-22
- **Target Implementation:** Common Lisp / SBCL / CLOS
- **Architecture:** Modular Monolith
- **Dependencies:** RFC-0001 through RFC-0009

---

## 1. Abstract

本文定义 AILisp Harness 的长期运行 Lisp Image 生命周期、Live Programming、REPL、动态代码加载、热更新、Runtime 状态迁移和开发环境。

Common Lisp 的一个重要优势是程序可以在运行过程中被检查、修改、扩展和重新编译。CLOS、Generic Functions、Conditions/Restarts、Macros、Package System、ASDF 和 SBCL Image 提供了构建动态软件系统的基础。

AILisp Harness 将充分利用这些能力，使其不仅是一个使用 Common Lisp 实现的 Agent Framework，而是一个能够通过 Common Lisp 自身进行开发、扩展、调试、更新和管理的动态 Agent Operating Environment。

但是，动态能力必须受到明确的生命周期、依赖关系、安全边界和状态迁移规则约束。

本 RFC 定义：

1. Lisp Image 的创建、启动、运行、更新、关闭和恢复。
2. Runtime 与 Lisp Image 的生命周期分离。
3. REPL First-Class Development Environment。
4. ASDF System 和 Package 的动态加载与卸载。
5. CLOS、Generic Function 和 Method 的热更新。
6. Agent Definition、Tool、Workflow 和 Policy 的 Live Programming。
7. Runtime State Migration。
8. Plugin Hot Reload。
9. Thread、Resource、Connection 和 Background Task 的生命周期管理。
10. Development、Staging 和 Production 三种运行模式。
11. Code Provenance、Versioning 和 Rollback。
12. 安全的远程 REPL 和管理控制接口。
13. Crash Recovery 与 RFC-0009 的集成。

核心原则：

> Lisp Image 是动态计算环境，Runtime 是可管理的服务实例，PostgreSQL 是持久化事实来源，Definition Snapshot 是执行版本依据，REPL 是受控的系统编程接口。

---

## 2. Goals

### 2.1 Goals

系统 MUST 支持：

- 长期运行的 SBCL Lisp Image。
- Image 和 Runtime 的独立生命周期。
- REPL 交互式开发和管理。
- 动态加载 ASDF Systems。
- Package 和 Symbol 管理。
- CLOS Class 和 Generic Function 动态扩展。
- Method Addition、Replacement 和 Removal。
- Plugin 动态加载与受控卸载。
- Agent Definition 的即时创建、验证和激活。
- Workflow、Tool、Policy 和 Memory DSL 的动态编程。
- 受控 Runtime Hot Update。
- Runtime State Migration。
- Update Failure Detection。
- Rollback 和 Recovery。
- Background Thread、Connection、Timer 和 Resource 的生命周期管理。
- 开发环境与生产环境的安全隔离。
- 更新操作的审计、追踪和版本管理。

### 2.2 Non-Goals

本 RFC 不负责：

- 重新定义 Agent DSL（RFC-0008）。
- 重新定义 Definition Snapshot（RFC-0009）。
- 重新定义 Plugin Manifest 和 Plugin Lifecycle（RFC-0004）。
- 重新定义 Agent Run State Machine（RFC-0003）。
- 重新定义 Execution Sandbox（RFC-0006）。
- 提供任意 Common Lisp 代码的安全沙箱。
- 保证任意 CLOS Class 变更都能无损热更新。
- 保证任意正在运行的线程都能安全迁移。
- 保证 SBCL Image 可以跨 CPU 架构或任意 SBCL 版本移植。

---

## 3. Design Principles

### 3.1 Lisp Image Is Not Runtime

必须区分：

- Lisp Image
- Runtime Instance
- Runtime Context
- Agent Instance
- Agent Run
- Plugin Instance
- Development Session

一个 Lisp Image 可以承载多个 Runtime Context，也可以在 Runtime 停止后继续运行 REPL、测试和维护任务。

一个 Runtime Context 也可以在 Lisp Image 重启后重新创建。

```text
                 Lisp Image
                      |
         +------------+------------+
         |            |            |
      Runtime A   Runtime B    REPL Session
         |            |
      Agents       Agents
         |
     PostgreSQL
```

Lisp Image 不应成为业务状态的唯一容器。

### 3.2 Live Programming Is Not Unrestricted Mutation

Live Programming 允许开发者动态修改系统，但生产环境必须遵守：

- Explicit Authorization。
- Definition Validation。
- Dependency Validation。
- Compatibility Validation。
- Controlled Activation。
- Version Tracking。
- Audit Logging。
- Rollback Strategy。

### 3.3 Code and Data Separation

系统必须区分：

| Category | Examples |
|---|---|
| Source Code | `.lisp` files |
| Compiled Code | FASL |
| Definition Data | Agent / Tool / Workflow DSL |
| Runtime State | Agent Run / Task |
| Persistent State | PostgreSQL Records |
| Image State | Loaded Packages / Classes / Methods |
| External Resources | Processes / Files / Connections |

不能把所有内容统一视为可直接 `EVAL` 的 Lisp 表达式。

### 3.4 Explicit Lifecycle

所有可长期存在的资源必须具有明确生命周期：

- Create
- Initialize
- Activate
- Suspend
- Update
- Deactivate
- Dispose

不能依赖 Lisp Image 退出时的隐式清理。

---

## 4. Core Architecture

### 4.1 Architecture Layers

```text
+---------------------------------------------------+
|               Development Interface               |
|                                                   |
| REPL | CLI | Web Console | Remote Admin Interface |
+---------------------------------------------------+
                        |
+---------------------------------------------------+
|              Live Programming Layer               |
|                                                   |
| Source Manager | Loader | Compiler | Evaluator    |
| Definition DSL | Code Registry | Update Manager   |
+---------------------------------------------------+
                        |
+---------------------------------------------------+
|               Runtime Management                  |
|                                                   |
| Runtime Context | Plugin Manager | Resource Scope |
| Scheduler | Agent Runtime | Workflow Runtime      |
+---------------------------------------------------+
                        |
+---------------------------------------------------+
|                Language Runtime                   |
|                                                   |
| SBCL | CLOS | Generic Functions | Packages         |
| Conditions/Restarts | Threads | ASDF               |
+---------------------------------------------------+
                        |
+---------------------------------------------------+
|                Persistence Layer                  |
|                                                   |
| PostgreSQL | Event Log | Checkpoints | Snapshots   |
+---------------------------------------------------+
```

### 4.2 Major Components

| Component | Responsibility |
|---|---|
| Image Manager | Lisp Image Lifecycle |
| Runtime Manager | Runtime Context Lifecycle |
| Development Manager | REPL and Development Sessions |
| Code Loader | ASDF System and Source Loading |
| Compiler Service | Compilation and FASL Management |
| Package Manager | Package and Symbol Management |
| Live Update Manager | Runtime Hot Update |
| Class Migration Manager | CLOS Class Evolution |
| Plugin Manager | Plugin Lifecycle |
| Resource Manager | Thread and Resource Cleanup |
| State Migration Manager | Runtime State Migration |
| Compatibility Manager | Version Compatibility |
| Audit Manager | Change History and Provenance |

---

## 5. Lisp Image Lifecycle

### 5.1 Image Lifecycle

定义 Image 生命周期：

```text
CREATED
   |
BOOTSTRAPPING
   |
INITIALIZING
   |
READY
   |
RUNNING
   |
MAINTENANCE
   |
SHUTTING_DOWN
   |
STOPPED
```

异常状态：

- `BOOTSTRAP_FAILED`
- `INITIALIZATION_FAILED`
- `UPDATE_FAILED`
- `SHUTDOWN_FAILED`

Image Manager 负责：

- Bootstrap。
- ASDF Initialization。
- Package Initialization。
- Runtime Initialization。
- Resource Registration。
- Health Checks。
- Graceful Shutdown。

### 5.2 Image Manager

```lisp
(defclass image-manager ()
  ((image-id
    :initarg :image-id
    :reader image-id)
   (image-version
    :initarg :image-version
    :accessor image-version)
   (runtime-version
    :initarg :runtime-version
    :accessor image-runtime-version)
   (status
    :initarg :status
    :accessor image-status)
   (runtime-manager
    :initarg :runtime-manager
    :reader image-runtime-manager)
   (resource-manager
    :initarg :resource-manager
    :reader image-resource-manager)
   (started-at
    :initarg :started-at
    :accessor image-started-at)))
```

### 5.3 Image Lifecycle API

```lisp
(defgeneric bootstrap-image (manager))

(defgeneric initialize-image (manager))

(defgeneric start-image (manager))

(defgeneric image-health (manager))

(defgeneric enter-maintenance-mode (manager))

(defgeneric leave-maintenance-mode (manager))

(defgeneric shutdown-image (manager))

(defgeneric image-status (manager))
```

### 5.4 Image Bootstrap

启动流程：

```text
SBCL Process Starts
       |
Load Bootstrap Image
       |
Initialize ASDF
       |
Load Core Packages
       |
Initialize Configuration
       |
Connect PostgreSQL
       |
Verify Schema Compatibility
       |
Initialize Persistence
       |
Initialize Resource Manager
       |
Initialize Plugin Manager
       |
Initialize Runtime Manager
       |
Run RFC-0009 Recovery
       |
Start Scheduler and Event Consumers
       |
Mark Image READY
```

Bootstrap 必须尽可能保持确定性。

不能在加载基础 Package 时自动执行外部业务操作。

### 5.5 Image Identity

每次 SBCL Process 启动时生成新的 Image Instance ID。

需要区分：

- `image-id`：当前 Image 实例 ID。
- `image-build-id`：构建版本。
- `runtime-id`：逻辑 Runtime ID。
- `runtime-epoch`：Runtime 启动 Epoch。
- `process-id`：操作系统进程 ID。

Image 重启不意味着 Runtime 业务身份改变。

---

## 6. Runtime Context Lifecycle

### 6.1 Runtime and Image Separation

Runtime Context 由 RFC-0001 定义。

本 RFC 增加：

- Runtime Context 可以停止和重新创建。
- Runtime Context 可以在同一 Image 内更新。
- Runtime Context 不依赖固定 Image Instance。
- Runtime State 由 RFC-0009 持久化。
- Runtime Resource 由 Resource Manager 管理。

### 6.2 Runtime Manager

```lisp
(defclass runtime-manager ()
  ((runtimes
    :initform (make-hash-table :test 'equal)
    :reader runtime-manager-runtimes)
   (image-manager
    :initarg :image-manager
    :reader runtime-manager-image-manager)))
```

API：

```lisp
(defgeneric create-runtime (manager config))

(defgeneric initialize-runtime (manager runtime))

(defgeneric start-runtime (manager runtime))

(defgeneric stop-runtime (manager runtime))

(defgeneric dispose-runtime (manager runtime))

(defgeneric restart-runtime (manager runtime))

(defgeneric find-runtime (manager runtime-id))

(defgeneric list-runtimes (manager))
```

### 6.3 Runtime Shutdown

Runtime Shutdown 不得直接关闭整个 Lisp Image。

Runtime 关闭时：

1. 停止接收新任务。
2. 停止调度新任务。
3. 停止或暂停 Agent Run。
4. 保存必要 Checkpoint。
5. 停止 Event Consumer。
6. 停止 Plugin。
7. 清理 Runtime Resource。
8. 释放 Runtime Lease。
9. 将 Runtime 标记为 STOPPED。

REPL 和其他 Runtime 可以继续运行。

---

## 7. REPL as First-Class Interface

### 7.1 REPL Philosophy

REPL 是 AILisp Harness 的一等开发和管理接口。

它不仅用于执行 Lisp 表达式，还应支持：

- Runtime Inspection。
- Agent Inspection。
- Tool Inspection。
- Workflow Inspection。
- Definition Modification。
- Plugin Management。
- Live Update。
- Event Inspection。
- Memory Inspection。
- Recovery Operations。
- Debugging。
- Performance Profiling。

### 7.2 Development Session

定义：

```lisp
(defclass development-session ()
  ((id
    :initarg :id
    :reader development-session-id)
   (principal
    :initarg :principal
    :reader development-session-principal)
   (mode
    :initarg :mode
    :reader development-session-mode)
   (runtime-id
    :initarg :runtime-id
    :accessor development-session-runtime-id)
   (package
    :initarg :package
    :accessor development-session-package)
   (permissions
    :initarg :permissions
    :reader development-session-permissions)
   (created-at
    :initarg :created-at
    :reader development-session-created-at)))
```

Session Mode：

- `:development`
- `:staging`
- `:production-admin`
- `:read-only`

### 7.3 REPL Package Isolation

建议提供独立开发 Package：

```lisp
(defpackage #:ailisp-harness-user
  (:use #:cl)
  (:import-from #:ailisp-harness
                #:find-runtime
                #:list-runtimes
                #:run-agent
                #:find-definition
                #:activate-definition))
```

不同 Development Session 可以使用独立 Package Namespace。

但是 Package 隔离不构成安全隔离。

不同 Session 共享同一个 Lisp Image 时，依然可能访问全局函数、Special Variables 和共享对象。

因此：

- Development Mode 可以允许广泛的 Lisp 操作。
- Production Admin Mode 应通过受控 API。
- 不可信用户代码必须在 RFC-0006 的外部隔离环境中执行。

### 7.4 REPL Commands

建议提供统一命令层：

```lisp
(image-status)

(runtime-list)

(runtime-status "default")

(agent-list :runtime "default")

(agent-inspect agent-id)

(run-inspect run-id)

(task-list :status :running)

(plugin-list)

(plugin-inspect plugin-name)

(definition-list :kind :agent)

(definition-inspect 'research-agent)

(event-tail :run-id run-id :limit 50)

(checkpoint-list :run-id run-id)

(recovery-status)

(memory-search "query")
```

这些命令是普通 Common Lisp 函数或 Macro，不需要创建专有 Shell 语言。

### 7.5 REPL Evaluation Context

建议：

```lisp
(defvar *development-session* nil)

(defmacro with-development-session
    ((session) &body body)
  `(let ((*development-session* ,session))
     ,@body))
```

跨线程、异步 Task 和 Agent Execution 不得依赖 `*development-session*` 自动传播。

需要显式传递 Session Context 或使用受控的 Context Propagation。

---

## 8. Code Loading and Compilation

### 8.1 Source of Truth

代码来源应分为：

1. Git Repository。
2. Installed Plugin Source。
3. Runtime Definition Store。
4. Development Workspace。

生产环境的代码来源必须具有明确版本和 Hash。

禁止将未经审核的工作目录自动加载到生产 Image。

### 8.2 ASDF Integration

ASDF 是主要 System Loader。

推荐：

```text
ailisp-harness.asd
ailisp-harness-core.asd
ailisp-harness-runtime.asd
ailisp-harness-agents.asd
ailisp-harness-tools.asd
ailisp-harness-memory.asd
ailisp-harness-dsl.asd
ailisp-harness-persistence.asd
ailisp-harness-development.asd
```

通过 ASDF 管理：

- System Dependency。
- Component Ordering。
- Source Compilation。
- FASL Loading。
- System Version。

### 8.3 Code Loader

```lisp
(defclass code-loader ()
  ((source-registry
    :initarg :source-registry
    :reader code-loader-source-registry)
   (system-registry
    :initarg :system-registry
    :reader code-loader-system-registry)
   (compatibility-manager
    :initarg :compatibility-manager
    :reader code-loader-compatibility-manager)))
```

API：

```lisp
(defgeneric resolve-code-source (loader source))

(defgeneric validate-code-source (loader source))

(defgeneric compile-code-source (loader source))

(defgeneric load-code-source (loader source))

(defgeneric unload-code-source (loader source))

(defgeneric code-source-status (loader source))
```

### 8.4 Compile and Load Pipeline

```text
Resolve Source
      |
Verify Provenance
      |
Verify Hash
      |
Validate Dependencies
      |
Compile
      |
Run Static Checks
      |
Load Into Staging Namespace
      |
Run Tests
      |
Check Compatibility
      |
Activate
```

开发模式可以简化流程，但生产模式必须保留来源验证、兼容性检查和激活授权。

### 8.5 FASL Management

FASL 是实现相关的编译产物。

必须考虑：

- SBCL Version。
- CPU Architecture。
- Operating System。
- External Library ABI。
- Compiler Features。
- Source Hash。
- Build Configuration。

FASL Cache Key 至少包含：

```text
System Name
System Version
Source Hash
SBCL Version
Architecture
Operating System
Build Features
```

不能假设 FASL 在不同 SBCL 版本或不同 CPU 架构间兼容。

### 8.6 Loading Side Effects

加载代码可能改变：

- Package。
- Symbol。
- Function Definition。
- Method Combination。
- Class Definition。
- Global Variables。
- Compiler Macro。
- Reader Macro。
- Hooks。

因此生产环境加载必须采用受控流程。

禁止将 `LOAD` 或 `COMPILE-FILE` 本身视为事务性更新。

如果加载过程中发生错误，必须进入 Update Failure Handling。

---

## 9. Package and Symbol Management

### 9.1 Package Namespace

推荐 Package 命名：

```text
ailisp-harness
ailisp-harness.core
ailisp-harness.runtime
ailisp-harness.agents
ailisp-harness.tools
ailisp-harness.memory
ailisp-harness.persistence
ailisp-harness.execution
ailisp-harness.dsl
ailisp-harness.development

ailisp-harness.plugins.<plugin-name>
ailisp-harness.user.<session-id>
```

### 9.2 Package Ownership

每个 Plugin 和 Module 应声明 Package Ownership。

Plugin 不得随意修改其他 Module 的 Internal Symbols。

External API 应通过明确导出的 Symbol 暴露。

### 9.3 Symbol Lifecycle

Symbol 需要明确：

- Owner Package。
- Public/Internal。
- Definition Version。
- Source Location。
- Load Version。
- Deprecation Status。

Package 删除和重建不能作为常规热更新方式。

特别是当其他 Package、Class 或 Closure 已经引用这些 Symbol 时，直接删除 Package 可能造成难以恢复的状态。

### 9.4 Naming Conflicts

Definition DSL 应使用明确 Package Namespace。

推荐：

```lisp
(ailisp-harness.dsl:define-agent ...)
(ailisp-harness.dsl:define-tool ...)
(ailisp-harness.dsl:define-workflow ...)
```

不同 Plugin 不应使用未经限定的公共 Macro 名称。

---

## 10. CLOS and Generic Function Hot Update

### 10.1 CLOS Dynamic Capability

Common Lisp 支持运行时修改：

- Class Definition。
- Generic Function。
- Method。
- Method Combination。
- Slot Definition。

但这些操作不等于整个应用能够自动无缝迁移。

尤其是 Class Redefinition 涉及已有 Instance 的 Slot Migration。

### 10.2 Class Evolution

推荐 Class Migration Pipeline：

```text
New Class Definition
       |
Compatibility Check
       |
Migration Plan
       |
Test Existing Instances
       |
Enter Update Boundary
       |
Redefine Class
       |
Migrate Instances
       |
Validate New Instances
       |
Activate New Version
```

对于标准 CLOS Class Redefinition，可使用 `update-instance-for-redefined-class` 进行实例迁移。

但必须注意：

- Slot Removal。
- Slot Renaming。
- Slot Type Changes。
- Initform Changes。
- Shared Slot Changes。
- Class Precedence Changes。

这些修改可能影响现有对象。

### 10.3 Class Migration API

```lisp
(defgeneric inspect-class-change
    (old-definition new-definition))

(defgeneric plan-class-migration
    (old-class new-class))

(defgeneric validate-class-migration
    (migration-plan))

(defgeneric migrate-class-instances
    (migration-plan))

(defgeneric verify-class-migration
    (migration-plan))
```

迁移计划必须描述：

- Added Slots。
- Removed Slots。
- Renamed Slots。
- Changed Slot Types。
- Default Values。
- Data Conversion。
- Rollback Strategy。

### 10.4 Generic Function Updates

Generic Function 更新可以通过 Method Addition、Removal 和 Redefinition 完成。

但必须管理：

- Method Owner。
- Method Source。
- Method Version。
- Method Qualifiers。
- Method Combination。
- Load Order。
- Dependencies。

不能把 `REMOVE-METHOD` 作为任意 Plugin 卸载的通用解决方案。

卸载 Method 前必须验证没有其他 Module 依赖其行为。

### 10.5 Extension Points

核心系统优先使用 Generic Functions：

```lisp
(defgeneric initialize-agent (agent))

(defgeneric build-context (agent run))

(defgeneric execute-agent-step (agent step))

(defgeneric validate-tool-input (tool input))

(defgeneric invoke-tool (tool input context))

(defgeneric evaluate-policy (policy request))

(defgeneric remember (memory-store item))

(defgeneric recall (memory-store query))
```

Plugin 通过添加 Method 扩展行为。

安全关键逻辑不得依赖 Method 执行顺序。

RFC-0006 的 Security Manager 必须独立强制执行。

### 10.6 MOP Policy

MOP 可以用于：

- Runtime Introspection。
- Definition Inspection。
- Class Metadata。
- Dynamic Schema。
- Development Tools。

初始版本优先使用标准 CLOS。

SBCL MOP 扩展应封装在 Compatibility Layer 中。

不允许核心业务协议依赖未经封装的 SBCL 内部 MOP 实现细节。

---

## 11. Live Programming

### 11.1 Live Programming Model

Live Programming 分为三个层次：

| Level | Scope | Examples |
|---|---|---|
| L1 | Data-level | Agent / Tool / Workflow Definition |
| L2 | Behavior-level | CLOS Method / Plugin Implementation |
| L3 | Runtime-level | Runtime Configuration / Scheduler / Service |

L1 最适合日常动态修改。

L2 需要 Code Validation 和受控加载。

L3 需要 Runtime Update Protocol。

### 11.2 Definition Live Update

Definition 的动态修改遵循 RFC-0008。

```text
Create Definition
       |
Expand DSL
       |
Validate Definition
       |
Resolve Dependencies
       |
Compile / Normalize
       |
Create Snapshot
       |
Activate Definition
       |
New Runs Use New Version
```

现有 Agent Run 不自动切换到新 Definition Snapshot。

### 11.3 Code Live Update

代码更新使用独立 Update Manager。

```lisp
(defclass live-update-manager ()
  ((code-loader
    :initarg :code-loader
    :reader update-code-loader)
   (runtime-manager
    :initarg :runtime-manager
    :reader update-runtime-manager)
   (resource-manager
    :initarg :resource-manager
    :reader update-resource-manager)
   (compatibility-manager
    :initarg :compatibility-manager
    :reader update-compatibility-manager)))
```

### 11.4 Update Object

```lisp
(defclass live-update ()
  ((id :initarg :id :reader update-id)
   (source-version :initarg :source-version
                   :reader update-source-version)
   (target-version :initarg :target-version
                   :reader update-target-version)
   (status :initarg :status :accessor update-status)
   (change-set :initarg :change-set
               :reader update-change-set)
   (migration-plan :initarg :migration-plan
                   :reader update-migration-plan)
   (created-at :initarg :created-at
               :reader update-created-at)))
```

### 11.5 Update Lifecycle

```text
CREATED
   |
VALIDATING
   |
PREPARING
   |
TESTING
   |
WAITING_FOR_APPROVAL
   |
QUIESCING
   |
APPLYING
   |
MIGRATING
   |
VERIFYING
   |
ACTIVATING
   |
COMPLETED
```

异常状态：

- `REJECTED`
- `FAILED`
- `ROLLING_BACK`
- `ROLLED_BACK`
- `MANUAL_INTERVENTION_REQUIRED`

对于不需要人工审批的开发模式，可以跳过 `WAITING_FOR_APPROVAL`。

生产环境的代码和安全策略更新应要求明确授权。

### 11.6 Update API

```lisp
(defgeneric create-live-update (manager change-set))

(defgeneric validate-live-update (manager update))

(defgeneric prepare-live-update (manager update))

(defgeneric test-live-update (manager update))

(defgeneric approve-live-update (manager update approval))

(defgeneric apply-live-update (manager update))

(defgeneric verify-live-update (manager update))

(defgeneric rollback-live-update (manager update))

(defgeneric live-update-status (manager update))
```

### 11.7 Quiescence

对于可能影响活动执行的代码更新，应建立 Quiescence Boundary。

允许：

- 停止领取新任务。
- 等待当前安全边界。
- 保存 Checkpoint。
- 暂停特定 Worker。
- 迁移符合条件的 Instance。

不允许：

- 任意终止正在执行的外部副作用。
- 未经检查直接替换正在被使用的 Class。
- 在数据库事务执行期间修改相关 Repository 实现。
- 对仍在运行的旧代码 Closure 作出其会自动切换到新实现的假设。

### 11.8 Atomic Activation

Lisp Image 内部的代码修改通常不是数据库式原子事务。

因此建议采用 Logical Activation：

1. 在 Staging Namespace 编译和验证新实现。
2. 准备新 Definition 和资源。
3. 建立兼容性检查。
4. 暂停相关入口。
5. 更新可切换的 Function Binding 或 Service Registry。
6. 激活新版本。
7. 恢复服务入口。
8. 记录 Activation Event。

对于无法安全地在同一 Image 内完成的代码更新，采用新 Image 启动和 Runtime 切换，而不是强行实现原地热更新。

---

## 12. Runtime State Migration

### 12.1 Migration Categories

必须区分：

1. Database Schema Migration。
2. Definition Migration。
3. CLOS Instance Migration。
4. Runtime Configuration Migration。
5. Agent Run State Migration。
6. Plugin State Migration。

这些迁移不能统一使用一个通用 Serializer 处理。

### 12.2 Database Migration

遵循 RFC-0009。

Schema Migration 必须通过版本化 Migration 文件执行。

### 12.3 Definition Migration

遵循 RFC-0008 和 RFC-0009。

Definition Snapshot 必须保留历史版本。

### 12.4 Agent Run Migration

Agent Run 的持久化状态由 RFC-0009 管理。

新 Runtime 可以读取旧 Checkpoint，但必须验证：

- Runtime Compatibility。
- Definition Snapshot。
- Message Schema。
- Tool Schema。
- Execution State。
- Memory Context。
- Security Context。

不兼容时应暂停恢复，而不是强制转换。

### 12.5 Plugin State Migration

Plugin 必须声明：

- State Schema Version。
- Migration Function。
- Backward Compatibility。
- Rollback Capability。
- External Resource Requirements。

Plugin Migration 不应在 Plugin 初始化过程中隐式执行。

### 12.6 Migration Interface

```lisp
(defclass state-migration ()
  ((migration-id :initarg :migration-id
                 :reader migration-id)
   (source-version :initarg :source-version
                   :reader migration-source-version)
   (target-version :initarg :target-version
                   :reader migration-target-version)
   (migration-kind :initarg :migration-kind
                   :reader migration-kind)
   (status :initarg :status
           :accessor migration-status)
   (metadata :initarg :metadata
             :reader migration-metadata)))
```

```lisp
(defgeneric plan-state-migration (migration))

(defgeneric validate-state-migration (migration))

(defgeneric apply-state-migration (migration))

(defgeneric verify-state-migration (migration))

(defgeneric rollback-state-migration (migration))
```

---

## 13. Resource Lifecycle Management

### 13.1 Resource Ownership

所有长期资源必须归属明确的 Owner：

- Image。
- Runtime。
- Plugin。
- Agent。
- Task。
- Development Session。

Resource 必须通过统一 Resource Manager 注册。

### 13.2 Managed Resources

包括：

- Threads。
- Database Connections。
- Network Connections。
- File Handles。
- Timers。
- Background Workers。
- Event Consumers。
- Process Handles。
- Browser Sessions。
- Temporary Directories。

### 13.3 Resource Manager

```lisp
(defclass managed-resource ()
  ((id :initarg :id :reader resource-id)
   (owner-id :initarg :owner-id :reader resource-owner-id)
   (resource-type :initarg :resource-type
                  :reader resource-type)
   (status :initarg :status :accessor resource-status)
   (cleanup-function :initarg :cleanup-function
                     :reader resource-cleanup-function)))
```

API：

```lisp
(defgeneric register-resource (manager resource))

(defgeneric find-resource (manager resource-id))

(defgeneric list-resources (manager &key owner-id))

(defgeneric release-resource (manager resource-id))

(defgeneric cleanup-owner-resources (manager owner-id))

(defgeneric cleanup-all-resources (manager))
```

### 13.4 Cleanup Order

资源清理应遵循依赖关系。

例如：

```text
Stop New Requests
      |
Stop Scheduler
      |
Stop Agent Workers
      |
Stop Event Consumers
      |
Stop Plugins
      |
Close Database Connections
      |
Release Runtime Lease
```

清理必须幂等。

如果某个 Resource Cleanup 失败，必须记录错误并继续处理其他独立资源。

### 13.5 Thread Management

不允许任意使用 `SB-THREAD:TERMINATE-THREAD` 作为常规关闭手段。

推荐：

- Cooperative Cancellation。
- Explicit Shutdown Channel。
- Bounded Join。
- Resource Cleanup。
- Failure Logging。

线程无法正常退出时，应进入明确的故障处理流程。

---

## 14. Plugin Hot Reload

### 14.1 Plugin Lifecycle Integration

Plugin 生命周期遵循 RFC-0004。

本 RFC 规定其热更新流程：

```text
Discover New Version
       |
Resolve Dependencies
       |
Load New Code
       |
Initialize New Instance
       |
Validate Health
       |
Prepare State Migration
       |
Stop Old Instance
       |
Activate New Instance
       |
Verify
       |
Dispose Old Instance
```

### 14.2 Safe Reload

默认采用 New Instance Replacement。

不要假设在同一个 Lisp Image 中执行 `ASDF:LOAD-SYSTEM` 就能完整卸载旧 Plugin。

旧 Method、Package、Global Variable 和 Closure 可能仍然存在。

### 14.3 Plugin Compatibility

必须检查：

- Plugin API Version。
- Dependency Version。
- Definition Compatibility。
- Persistence Schema。
- Event Schema。
- Resource Ownership。
- Runtime Interface。

### 14.4 Plugin Rollback

如果新 Plugin 初始化失败：

1. 停止新实例。
2. 清理新实例资源。
3. 保留旧实例。
4. 恢复旧 Plugin Registry Binding。
5. 记录失败事件。

如果旧实例已经无法恢复，应进入 Manual Intervention。

---

## 15. Development, Staging and Production Modes

### 15.1 Development Mode

允许：

- Interactive REPL。
- Direct Evaluation。
- Live Definition Update。
- Live Method Update。
- Runtime Inspection。
- Debugging。
- Profiling。
- Test Execution。

开发环境应允许快速迭代。

### 15.2 Staging Mode

要求：

- Git Version。
- Code Provenance。
- Automated Tests。
- Compatibility Validation。
- Definition Snapshot Validation。
- Migration Dry Run。
- Update Audit。

### 15.3 Production Mode

默认禁止：

- 未授权的任意 `EVAL`。
- 未审核的 Source Loading。
- 未授权的 Package 修改。
- 任意修改 Security Manager。
- 任意修改 Execution Policy。
- 不受控的 Runtime Hot Update。
- 不可审计的 Definition Activation。

生产环境可以开放只读 REPL 和受控管理接口。

代码执行必须遵循 RFC-0006 的信任边界。

### 15.4 Mode Configuration

```lisp
(define-runtime-mode production
  (:repl :restricted)
  (:direct-eval nil)
  (:source-load :approved-only)
  (:plugin-reload :controlled)
  (:definition-update :approved)
  (:security-policy-update :restricted)
  (:audit :required))
```

该 DSL 是 RFC-0008 的扩展。

---

## 16. Remote REPL and Management Interface

### 16.1 Remote REPL

Remote REPL 可以用于远程管理 Lisp Image。

但不应直接将未经认证的 TCP Listener 暴露到公网。

建议采用：

- SSH Tunnel。
- Private Network。
- mTLS。
- Authenticated Management Gateway。
- Role-based Authorization。

### 16.2 Management API

对外暴露受控 API：

```text
GET    /admin/image/status
GET    /admin/runtime
GET    /admin/runtime/{id}
GET    /admin/plugins
GET    /admin/definitions
GET    /admin/updates/{id}

POST   /admin/runtime/{id}/start
POST   /admin/runtime/{id}/stop
POST   /admin/updates
POST   /admin/updates/{id}/approve
POST   /admin/updates/{id}/rollback
POST   /admin/recovery/run
```

管理接口不应提供任意 Lisp Source Evaluation Endpoint。

### 16.3 Authorization

管理操作必须区分：

- Read-only Inspection。
- Runtime Management。
- Plugin Management。
- Definition Management。
- Code Deployment。
- Security Policy Management。
- Database Migration。

高风险操作必须经过 RFC-0006 的 Policy Evaluation。

---

## 17. Error Handling

定义 Conditions：

```lisp
(define-condition image-error (error) ())

(define-condition image-bootstrap-failed (image-error) ())

(define-condition runtime-lifecycle-error (image-error) ())

(define-condition code-load-failed (image-error) ())

(define-condition code-source-invalid (image-error) ())

(define-condition package-conflict (image-error) ())

(define-condition class-migration-failed (image-error) ())

(define-condition live-update-failed (image-error) ())

(define-condition live-update-incompatible (image-error) ())

(define-condition plugin-reload-failed (image-error) ())

(define-condition resource-cleanup-failed (image-error) ())

(define-condition runtime-state-incompatible (image-error) ())

(define-condition development-session-denied (image-error) ())
```

建议 Restarts：

- `retry-code-load`
- `abort-live-update`
- `rollback-live-update`
- `use-compatible-version`
- `defer-runtime-migration`
- `restart-runtime`
- `request-manual-intervention`

Conditions/Restarts 不得成为绕过 Authorization 的手段。

---

## 18. Persistence and Audit Integration

本 RFC 的生命周期管理数据必须使用 RFC-0009 持久化。

建议增加以下数据表：

### 18.1 image_instances

```sql
CREATE TABLE image_instances (
    id UUID PRIMARY KEY,
    image_build_id TEXT NOT NULL,
    sbcl_version TEXT NOT NULL,
    architecture TEXT NOT NULL,
    operating_system TEXT NOT NULL,
    status TEXT NOT NULL,
    started_at TIMESTAMPTZ,
    stopped_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
```

### 18.2 code_versions

```sql
CREATE TABLE code_versions (
    id UUID PRIMARY KEY,
    module_name TEXT NOT NULL,
    version TEXT NOT NULL,
    source_hash TEXT NOT NULL,
    source_ref TEXT NOT NULL,
    build_id TEXT,
    compatibility_metadata JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE(module_name, version)
);
```

### 18.3 live_updates

```sql
CREATE TABLE live_updates (
    id UUID PRIMARY KEY,
    source_version TEXT NOT NULL,
    target_version TEXT NOT NULL,
    status TEXT NOT NULL,
    change_set JSONB NOT NULL,
    migration_plan JSONB,
    approved_by UUID,
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
```

### 18.4 resource_registry

```sql
CREATE TABLE resource_registry (
    id UUID PRIMARY KEY,
    owner_type TEXT NOT NULL,
    owner_id UUID NOT NULL,
    resource_type TEXT NOT NULL,
    status TEXT NOT NULL,
    metadata JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    released_at TIMESTAMPTZ
);
```

Resource Registry 只记录需要审计或恢复的资源，不意味着所有操作系统资源都能在 Image 重启后恢复。

### 18.5 Lifecycle Events

建议事件：

- `image.started`
- `image.ready`
- `image.maintenance_started`
- `image.shutdown_started`
- `image.stopped`
- `runtime.created`
- `runtime.started`
- `runtime.stopped`
- `code.loaded`
- `code.activated`
- `class.migrated`
- `plugin.reloaded`
- `live_update.started`
- `live_update.completed`
- `live_update.failed`
- `live_update.rolled_back`
- `resource.registered`
- `resource.released`

这些事件通过 RFC-0009 的 Event Log 和 Transactional Outbox 管理。

---

## 19. Observability

建议提供：

### Metrics

- `image_uptime_seconds`
- `image_restart_total`
- `image_bootstrap_duration_seconds`
- `runtime_active_count`
- `runtime_restart_total`
- `repl_session_active_count`
- `code_load_total`
- `code_load_failure_total`
- `live_update_total`
- `live_update_failure_total`
- `live_update_rollback_total`
- `class_migration_total`
- `plugin_reload_total`
- `resource_active_count`
- `resource_cleanup_failure_total`

### Diagnostics

REPL 应提供：

```lisp
(image-inspect)

(image-thread-list)

(image-resource-list)

(runtime-inspect runtime-id)

(runtime-resource-list runtime-id)

(code-version-list)

(package-inspect package-name)

(class-inspect class-name)

(generic-function-inspect generic-function)

(plugin-health-report)

(live-update-history)

(runtime-compatibility-report)
```

这些操作应支持权限检查，并对生产环境中的敏感信息进行过滤。

---

## 20. ASDF System Layout

建议：

```text
ailisp-harness-development/
    package.lisp

    image/
        image-manager.lisp
        bootstrap.lisp
        lifecycle.lisp

    runtime/
        runtime-manager.lisp
        runtime-lifecycle.lisp

    repl/
        repl-session.lisp
        repl-commands.lisp
        development-package.lisp

    loading/
        code-loader.lisp
        source-registry.lisp
        compiler.lisp
        fasl-cache.lisp

    packages/
        package-manager.lisp
        symbol-registry.lisp

    clos/
        class-inspector.lisp
        class-migration.lisp
        method-registry.lisp

    updates/
        update-manager.lisp
        update-pipeline.lisp
        activation.lisp
        rollback.lisp

    resources/
        resource-manager.lisp
        thread-manager.lisp
        cleanup.lisp

    plugins/
        plugin-reloader.lisp

    migration/
        state-migration.lisp
        compatibility.lisp

    remote/
        management-api.lisp
        authorization.lisp

    observability/
        diagnostics.lisp
        metrics.lisp

    tests/
        image-tests.lisp
        repl-tests.lisp
        loading-tests.lisp
        class-migration-tests.lisp
        live-update-tests.lisp
        resource-tests.lisp
```

建议 ASDF Systems：

```text
ailisp-harness-development
ailisp-harness-image
ailisp-harness-repl
ailisp-harness-code-loader
ailisp-harness-live-update
ailisp-harness-class-migration
ailisp-harness-resource-manager
ailisp-harness-remote-admin
ailisp-harness-development-tests
```

---

## 21. Testing Strategy

### 21.1 Image Lifecycle Tests

验证：

- Image Bootstrap。
- Runtime Initialization。
- Graceful Shutdown。
- Runtime Stop Without Image Shutdown。
- Image Restart。
- Recovery Integration。

### 21.2 REPL Tests

验证：

- Development Session Creation。
- Package Namespace。
- Runtime Inspection。
- Definition Creation。
- Permission Enforcement。
- Read-only Production REPL。

### 21.3 Code Loading Tests

验证：

- ASDF Dependency Resolution。
- FASL Compatibility。
- Source Hash Verification。
- Package Conflict。
- Load Failure。
- Partial Loading Failure。

### 21.4 CLOS Migration Tests

验证：

- Add Slot。
- Remove Slot。
- Rename Slot。
- Change Initform。
- Existing Instance Migration。
- Method Replacement。
- Method Removal。
- Migration Failure。

### 21.5 Live Update Tests

验证：

- Definition Update。
- Code Update。
- Plugin Reload。
- Update Approval。
- Quiescence。
- Activation。
- Rollback。
- Concurrent Run Compatibility。

### 21.6 Crash Tests

必须模拟：

**Scenario A：Image 启动失败**

```text
SBCL Starts
ASDF Loads
Database Initialization Fails
Image Bootstrap Aborts
```

预期：Image 不进入 READY 状态。

**Scenario B：Live Update 中途失败**

```text
Old Version Active
New Code Loaded
Migration Starts
Migration Fails
```

预期：系统保持旧版本可用，或进入明确的 Manual Intervention 状态。

**Scenario C：Plugin Reload 失败**

预期：旧 Plugin 保持可用，或者系统进入明确的不可用状态，不得错误报告更新成功。

**Scenario D：Image 重启**

预期：Runtime 可以通过 RFC-0009 重建，Agent Run 不依赖旧 Image 的内存对象。

**Scenario E：活动 Agent Run 遇到代码更新**

预期：旧 Run 继续使用兼容的既有执行语义；新 Run 使用新版本。

**Scenario F：CLOS Class Migration 失败**

预期：不兼容 Instance 不得被静默继续使用，迁移失败必须可审计。

---

## 22. Implementation Roadmap

### Phase 1: Image and Runtime Lifecycle

实现：

- Image Manager。
- Runtime Manager。
- Bootstrap。
- Graceful Shutdown。
- Resource Manager。

验收：

- Image 与 Runtime 生命周期分离。
- Runtime 可以独立停止和启动。
- 所有关键资源都有明确 Owner。

### Phase 2: REPL and Development Environment

实现：

- Development Session。
- REPL Commands。
- Package Namespace。
- Runtime Inspection。
- Read-only Production Management。

验收：

- 可以通过 REPL 管理 Runtime。
- 不需要额外设计一套 Lisp 专用命令语言。

### Phase 3: Code Loader

实现：

- ASDF Integration。
- Source Registry。
- FASL Cache。
- Source Hash。
- Compatibility Checks。

验收：

- System 可以按依赖关系加载。
- 代码来源和版本可追踪。

### Phase 4: Definition Live Programming

实现：

- RFC-0008 DSL Integration。
- Definition Validation。
- Snapshot Creation。
- Runtime Activation。

验收：

- 可以在 REPL 中动态创建和激活 Agent、Tool、Workflow 和 Policy。
- 已运行 Agent Run 不被新 Definition 静默修改。

### Phase 5: CLOS and Plugin Hot Update

实现：

- Class Inspection。
- Method Registry。
- Class Migration。
- Plugin Reload。
- Resource Migration。

验收：

- 能够对兼容的 Class 和 Plugin 进行受控更新。
- 迁移失败可以被识别和处理。

### Phase 6: Production Live Update

实现：

- Update Manager。
- Approval Workflow。
- Quiescence。
- Logical Activation。
- Rollback。
- Audit。

验收：

- 生产代码更新具有可审计流程。
- 更新失败不会被错误报告为成功。
- 无法安全原地更新的版本可以切换到新 Image。

---

## 23. Operational Deployment Model

初始阶段建议采用单个 SBCL Image 和 PostgreSQL。

当需要更新核心代码或 SBCL 运行环境时，推荐逐步引入 Blue-Green Image Deployment。

### 23.1 Blue-Green Model

```text
              PostgreSQL
                   |
          +--------+--------+
          |                 |
      Blue Image        Green Image
      Old Version       New Version
          |                 |
      Runtime A         Runtime B
          |                 |
          +--------+--------+
                   |
             Traffic Switch
```

更新流程：

1. 构建新 Image。
2. 在隔离环境启动 Green Image。
3. 检查 Schema Compatibility。
4. 加载 Plugins。
5. 执行 Health Check。
6. 执行 Recovery Compatibility Check。
7. 验证 Runtime 能力。
8. 停止 Blue 接收新任务。
9. 完成或迁移安全边界上的任务。
10. 切换任务入口。
11. 确认 Green 正常运行。
12. 保留 Blue 作为短期回退实例。
13. 结束 Blue。

### 23.2 Shared Runtime Ownership

Blue 和 Green 不得同时拥有同一个 Runtime Lease。

切换必须使用 RFC-0009 的 Runtime Lease 和 Epoch。

在 Blue 尚未释放或失去有效 Lease 之前，Green 不得提交同一 Runtime 的权威状态变更。

### 23.3 Database Migration Compatibility

采用 Expand-and-Contract Migration：

1. 新增兼容字段和表。
2. 新旧 Runtime 均能使用。
3. 完成数据迁移。
4. 切换 Runtime。
5. 确认旧版本不再访问。
6. 最后删除旧字段。

不能在新 Image 启动前直接执行会破坏旧 Image 的 Schema Migration。

---

## 24. Acceptance Criteria

RFC-0010 完成实施必须满足：

1. Lisp Image 与 Runtime Context 生命周期分离。
2. Runtime 可以独立停止、启动和重建。
3. Lisp Image 启动过程具有明确阶段和失败状态。
4. REPL 是正式开发和管理接口。
5. Development Session 具有独立身份和权限。
6. ASDF System 可以通过受控流程动态加载。
7. Code Source、FASL 和 Build Version 可以追踪。
8. Package 和 Symbol 有明确的所有权约束。
9. CLOS Class Migration 有明确兼容性检查。
10. Generic Function 扩展有 Method Ownership 和 Version Tracking。
11. Definition Live Update 遵循 RFC-0008 和 RFC-0009。
12. Plugin Hot Reload 遵循 RFC-0004。
13. Runtime State Migration 遵循 RFC-0009。
14. Resource Manager 能够管理线程、连接和后台任务。
15. Production Mode 不允许未经授权的任意代码执行。
16. Live Update 失败可以被识别、审计和处理。
17. 不适合原地更新的核心版本可以采用 Blue-Green Image Deployment。
18. Image 重启后能够通过持久化数据重建 Runtime。
19. 失去 Runtime Lease 的旧 Image 不能继续提交权威状态变更。
20. 关键操作具有可观测性和审计记录。

---

## 25. Final Design Decisions

本 RFC 确立以下架构决定：

1. SBCL 是初始主要 Lisp Runtime。
2. Lisp Image 与 Runtime Context 分离。
3. Image 可以长期运行，但不能作为持久化事实来源。
4. PostgreSQL 和 RFC-0009 是运行状态的权威来源。
5. REPL 是第一类开发与管理接口。
6. ASDF 是主要 System Loader。
7. Package Namespace 用于模块组织，不构成安全边界。
8. CLOS 和 Generic Functions 是主要扩展机制。
9. MOP 初始作为可选能力。
10. Definition Live Update 遵循 RFC-0008。
11. Definition Snapshot 和 Runtime Recovery 遵循 RFC-0009。
12. Plugin Hot Reload 遵循 RFC-0004。
13. CLOS Class Migration 必须具有显式 Migration Plan。
14. 不承诺任意 Lisp Code 可以原子热更新。
15. Production Code Update 必须经过授权、验证和审计。
16. Resource Manager 负责显式管理长期资源。
17. Runtime Update 应优先使用安全边界和 Logical Activation。
18. 核心运行环境不兼容时，优先采用 Blue-Green Image Deployment。
19. 不可信代码只能在 RFC-0006 定义的隔离执行环境中运行。

最终形成：

```text
                 Lisp Image
                      |
          +-----------+-----------+
          |           |           |
        REPL      Runtime      Code Loader
          |       Manager          |
          |           |            |
          |       Runtime A    ASDF Systems
          |       Runtime B    Plugins
          |           |        CLOS Methods
          |           |        Definitions
          +-----------+------------+
                      |
                Live Update
                      |
             Compatibility Check
                      |
             Controlled Activation
                      |
             Runtime State Migration
                      |
                  PostgreSQL
                      |
                RFC-0009 Recovery
```

**最终原则：让 Lisp Image 保持动态，让 Runtime 保持可管理，让持久化状态保持独立，让代码更新保持可审计，让系统在任何一次 Image 重启之后都能重新建立一致的运行环境。**

---

## 26. Future RFCs

建议下一阶段形成：

- **RFC-0011: Observability, Tracing, Evaluation and Agent Quality**：统一 Metrics、Tracing、Logging、Agent Evaluation、Replay-based Testing、Benchmark 和质量评估。
- **RFC-0012: Runtime Deployment, Operations and High Availability**：定义多 Image 部署、Worker Pool、Blue-Green Deployment、数据库高可用、备份恢复和运维。
- **RFC-0013: AILisp Harness Developer Experience and Interactive Debugging**：深入定义 REPL 工作流、条件系统调试、Agent Trace、交互式调试器、Inspector 和可视化开发工具。