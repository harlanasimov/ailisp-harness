# RFC-0004: Plugin Packaging and Lifecycle

- **Status:** Draft
- **Version:** 0.1.0
- **Target Implementation:** Common Lisp / SBCL
- **Architecture:** Modular Monolith, Plugin-oriented Runtime
- **Persistence:** PostgreSQL
- **Primary Object Model:** CLOS
- **Package Management:** ASDF + AILisp Harness Plugin Registry
- **Dependencies:** RFC-0001, RFC-0002, RFC-0003

---

## 1. Abstract

本 RFC 定义 AILisp Harness 的统一 Plugin Packaging and Lifecycle 规范。

AILisp Harness 采用插件化架构，将 Model Gateway、Agent Runtime、Tool Runtime、Memory、Execution Backend、Observability、MCP、ACP 等能力作为可安装、可配置、可组合的插件提供。

插件系统负责：

1. 插件元数据与包格式。
2. 插件发现和注册。
3. 插件版本管理。
4. 插件依赖声明与依赖解析。
5. 插件安装、初始化、启动、停止和卸载。
6. 插件生命周期钩子。
7. 插件资源注册与自动清理。
8. 插件配置与 Secret 引用。
9. 插件能力与服务注册。
10. 插件健康检查与故障隔离。
11. 插件升级、回滚和兼容性检查。
12. 插件之间的依赖约束和冲突处理。

本 RFC 的目标是建立一个统一的 Plugin Runtime，使系统中的核心子系统都可以通过相同的机制扩展，而不需要为每一种插件单独实现生命周期管理。

## 2. Design Principles

### 2.1 Plugin as a First-class Runtime Component

插件不是简单的代码加载单元，而是 Runtime 管理的完整组件。

一个 Plugin 必须具有：

- 唯一身份。
- 明确版本。
- 依赖声明。
- 配置 Schema。
- 提供的服务或能力。
- 生命周期实现。
- 资源所有权范围。
- 健康检查接口。
- 可选的升级和迁移逻辑。

插件不能在 Runtime 之外自行管理其生命周期。

### 2.2 Explicit Lifecycle

所有插件必须经过明确的生命周期阶段。

禁止：

- 在包加载时自动连接外部服务。
- 在 `defclass` 或 `defmethod` 初始化期间启动后台任务。
- 在 ASDF 加载期间执行不可逆的外部副作用。
- 在没有 Runtime 管理的情况下创建长期存活的线程。
- 在插件卸载后继续持有 Runtime 资源。

ASDF 负责加载代码，Plugin Manager 负责管理插件生命周期。

### 2.3 Dependency Inversion

业务模块依赖稳定的接口，而不是具体插件。

例如：

- Agent Runtime 依赖 Model Gateway Protocol。
- Model Gateway Provider 插件实现 Provider Adapter。
- Tool Runtime 依赖 Tool Provider Protocol。
- MCP 插件提供远程 Tool Provider。
- Memory Runtime 依赖 Memory Backend Protocol。
- PostgreSQL Memory 插件实现持久化后端。

业务模块不应直接依赖某个特定提供方的插件包。

### 2.4 Explicit Resource Ownership

每个插件拥有独立的 Plugin Scope。

插件启动期间注册的资源必须归属于该 Scope：

- Event Subscriptions。
- Service Registrations。
- Tool Registrations。
- Background Tasks。
- Scheduler Jobs。
- Network Connections。
- Database Connections。
- File Handles。
- Execution Workers。
- Timers。
- Health Check Providers。

插件停止时，Runtime 必须按逆序释放这些资源。

清理必须幂等，并尽可能执行完所有清理动作。多个清理错误应聚合报告，而不能因第一个错误而跳过剩余资源。

### 2.5 Runtime State Is Not Plugin State

必须区分：

- Plugin Definition：静态插件定义。
- Plugin Instance：某个 Runtime 中的插件实例。
- Plugin Runtime State：当前进程中的运行状态。
- Plugin Persistent State：数据库中需要保留的状态。

Lisp Image 中的 CLOS 对象不是持久化数据源。

持久化数据必须使用版本化 DTO 或数据库记录。

---

## 3. Scope

### 3.1 In Scope

本 RFC 定义：

- Plugin Manifest。
- Plugin Definition。
- Plugin Instance。
- Plugin Registry。
- Plugin Manager。
- Plugin Resolver。
- Plugin Scope。
- Plugin Lifecycle。
- Service Registration。
- Extension Points。
- Plugin Configuration。
- Plugin Dependency Graph。
- Plugin Compatibility。
- Plugin Upgrade and Rollback。
- Plugin Health。
- Plugin Failure Handling。
- Plugin Security Boundary。

### 3.2 Out of Scope

以下内容由其他 RFC 定义：

| 子系统 | 规范 |
|---|---|
| Runtime Context 和整体生命周期 | RFC-0001 |
| Model Gateway 和 Provider Protocol | RFC-0002 |
| Agent Runtime 和 Context Management | RFC-0003 |
| Tool Runtime 的详细执行协议 | 后续 Tool Runtime 规范 |
| Memory 数据模型和检索策略 | RFC-0007 |
| DSL 和宏系统 | RFC-0008 |
| Persistence 和 Crash Recovery | RFC-0009 |
| Live Programming 和 Image Management | RFC-0010 |
| Execution Backend 安全隔离 | RFC-0006 |

本 RFC 负责定义这些子系统如何以插件形式安装和运行，不重新定义其内部业务协议。

---

## 4. Terminology

| 名称 | 定义 |
|---|---|
| Plugin | 可被 Plugin Manager 管理的扩展组件 |
| Plugin Manifest | 插件元数据与依赖声明 |
| Plugin Definition | 插件的静态 CLOS 定义 |
| Plugin Instance | 某个 Runtime 中实际运行的插件对象 |
| Plugin Registry | 插件元数据注册表 |
| Plugin Manager | 管理插件生命周期的组件 |
| Plugin Resolver | 解析插件依赖和版本约束的组件 |
| Plugin Scope | 插件拥有的资源生命周期范围 |
| Plugin Provider | 实现某种服务接口的插件 |
| Extension Point | 允许插件扩展的稳定接口 |
| Service Contract | 插件向 Runtime 提供的服务接口 |
| Plugin Bundle | 可分发的插件包 |
| Plugin Capability | 插件声明提供的能力 |
| Plugin Dependency | 插件对其他插件或服务的依赖 |
| Plugin Effect | 插件生命周期中产生的资源和副作用 |

---

# 5. Plugin Architecture

## 5.1 High-level Architecture

插件系统由以下组件构成：

```text
                    AILisp Harness Runtime
                             |
                     Plugin Manager
                             |
              +--------------+--------------+
              |              |              |
         Plugin Registry  Plugin Resolver  Plugin Loader
              |              |              |
              +--------------+--------------+
                             |
                      Plugin Lifecycle
                             |
              +--------------+--------------+
              |              |              |
          Plugin Scope   Service Registry  Event Bus
              |              |              |
              +--------------+--------------+
                             |
                     Plugin Instances
                             |
        +--------------------+--------------------+
        |                    |                    |
    Core Plugins        Provider Plugins     Extension Plugins
        |                    |                    |
    Agent Runtime        OpenAI Adapter        MCP Server
    Tool Runtime         Anthropic Adapter     ACP Adapter
    Memory Runtime       Local Model Adapter   Custom Tools
    Execution Runtime    PostgreSQL Backend    Observability
```

### 5.2 Architectural Layers

**Layer 1: Plugin Packaging**

负责插件描述、版本、依赖、配置 Schema 和分发。

**Layer 2: Plugin Discovery**

负责发现本地、内置和外部插件。

**Layer 3: Plugin Resolution**

负责版本约束、依赖图、冲突检测和启动顺序。

**Layer 4: Plugin Lifecycle**

负责安装、初始化、启动、停止、卸载和销毁。

**Layer 5: Plugin Services**

负责向 Runtime 注册 Service、Tool、Model Provider、Memory Backend 等能力。

**Layer 6: Plugin Resource Management**

负责 Plugin Scope、Effects 和资源释放。

---

# 6. Plugin Manifest

Plugin Manifest 是插件分发和依赖解析的基础。

推荐使用 JSON Manifest，文件名：

`plugin.json`

示例：

```json
{
  "schema_version": "1.0",
  "id": "com.ailisp-harness.model.openai",
  "name": "OpenAI Model Provider",
  "version": "1.0.0",
  "description": "OpenAI-compatible model provider plugin",
  "authors": ["AILisp Harness Community"],
  "license": "MIT",
  "homepage": "https://example.org",
  "runtime": {
    "name": "ailisp-harness",
    "version": ">=0.1.0"
  },
  "implementation": {
    "language": "common-lisp",
    "asdf_system": "ailisp-harness-plugin-openai",
    "entry_package": "ailisp-harness.plugin.openai",
    "entry_class": "openai-provider-plugin"
  },
  "dependencies": {
    "plugins": [
      {
        "id": "com.ailisp-harness.models",
        "version": ">=0.1.0 <1.0.0"
      }
    ],
    "services": [
      {
        "interface": "model-gateway",
        "version": "1.0"
      }
    ]
  },
  "provides": [
    {
      "service": "model-provider",
      "name": "openai",
      "version": "1.0"
    }
  ],
  "configuration": {
    "schema": "config.schema.json",
    "required": ["api_key"],
    "secret_fields": ["api_key"]
  },
  "lifecycle": {
    "auto_start": false,
    "restart_policy": "on-failure"
  },
  "security": {
    "capabilities": [
      "network.outbound"
    ]
  }
}
```

上述 Manifest 是规范示例。实现时可以逐步扩展字段，但不能改变已经发布字段的语义。

## 6.1 Required Fields

每个 Plugin Manifest 必须提供：

| 字段 | 说明 |
|---|---|
| `schema_version` | Manifest Schema 版本 |
| `id` | 全局唯一插件 ID |
| `name` | 显示名称 |
| `version` | 插件版本 |
| `runtime` | 兼容的 Harness Runtime 版本 |
| `implementation` | 实现入口 |
| `dependencies` | 插件和服务依赖 |
| `provides` | 提供的服务 |
| `configuration` | 配置描述 |

## 6.2 Plugin ID

插件 ID 必须稳定、全局唯一。

推荐使用反向域名形式：

```text
com.ailisp-harness.models
com.ailisp-harness.agents
com.ailisp-harness.tools
com.ailisp-harness.memory
com.ailisp-harness.execution
com.ailisp-harness.model.openai
com.ailisp-harness.model.anthropic
com.ailisp-harness.model.ollama
com.ailisp-harness.memory.postgresql
com.ailisp-harness.execution.local
com.ailisp-harness.execution.docker
```

Plugin ID 不应包含版本号。

## 6.3 Semantic Versioning

插件版本使用 Semantic Versioning：

`MAJOR.MINOR.PATCH`

规则：

- MAJOR：不兼容的 API 或行为变化。
- MINOR：向后兼容的功能增加。
- PATCH：向后兼容的错误修复。

Runtime API 和 Service Contract 也必须具有独立版本。

不能仅根据插件版本判断两个 Service Contract 是否兼容。

---

# 7. Plugin Bundle

## 7.1 Bundle Structure

推荐插件目录：

```text
plugins/
  model-openai/
    plugin.json
    config.schema.json
    README.md
    LICENSE
    src/
      package.lisp
      plugin.lisp
      provider.lisp
    tests/
      package.lisp
      plugin-tests.lisp
```

对于需要外部资源的插件，还可以包括：

```text
  execution-docker/
    plugin.json
    config.schema.json
    src/
    resources/
    migrations/
    tests/
```

## 7.2 ASDF Integration

Common Lisp 插件以 ASDF System 作为代码加载单元。

例如：

```lisp
(asdf:defsystem "ailisp-harness-plugin-openai"
  :description "OpenAI Model Provider Plugin"
  :version "1.0.0"
  :depends-on ("ailisp-harness-models"
               "ailisp-harness-plugin-api")
  :serial t
  :components
  ((:file "src/package")
   (:file "src/provider")
   (:file "src/plugin")))
```

ASDF 只负责：

- 查找 System。
- 解析 Lisp System 依赖。
- 加载 Lisp 源码或 FASL。
- 提供编译与加载机制。

Plugin Manager 负责：

- 插件注册。
- 配置验证。
- 插件依赖解析。
- 生命周期。
- Service Registration。
- Resource Ownership。
- 插件卸载和停止。

**ASDF Dependency Graph 与 Plugin Dependency Graph 是两个不同的图。**

ASDF 依赖表示代码加载依赖。

Plugin 依赖表示运行时能力依赖。

两者必须保持一致，但不能混为一谈。

## 7.3 Plugin Distribution

初始版本支持三种来源：

1. Built-in Plugins：随 Harness 安装。
2. Local Plugins：本地文件系统中的插件。
3. Git Plugins：从 Git Repository 安装的插件。

后续可以增加：

- Plugin Registry。
- OCI Artifact。
- Signed Plugin Bundle。
- Remote Plugin Repository。

外部插件安装必须验证来源、版本和完整性。

不得将未验证的插件包自动加载到生产 Runtime。

---

# 8. Plugin Object Model

## 8.1 Plugin Definition

Plugin Definition 表示插件的静态定义。

```lisp
(defclass plugin-definition ()
  ((id
    :initarg :id
    :reader plugin-definition-id)

   (name
    :initarg :name
    :reader plugin-definition-name)

   (version
    :initarg :version
    :reader plugin-definition-version)

   (manifest
    :initarg :manifest
    :reader plugin-definition-manifest)

   (implementation-class
    :initarg :implementation-class
    :reader plugin-definition-class)

   (dependencies
    :initarg :dependencies
    :reader plugin-definition-dependencies)

   (provides
    :initarg :provides
    :reader plugin-definition-provides)

   (configuration-schema
    :initarg :configuration-schema
    :reader plugin-definition-configuration-schema)))
```

## 8.2 Plugin Instance

Plugin Instance 表示插件在特定 Runtime 中的运行实例。

```lisp
(defclass plugin-instance ()
  ((id
    :initarg :id
    :reader plugin-instance-id)

   (definition
    :initarg :definition
    :reader plugin-instance-definition)

   (runtime-context
    :initarg :runtime-context
    :reader plugin-runtime-context)

   (state
    :initform :discovered
    :accessor plugin-state)

   (configuration
    :initarg :configuration
    :accessor plugin-configuration)

   (scope
    :initform nil
    :accessor plugin-scope)

   (services
    :initform nil
    :accessor plugin-services)

   (dependencies
    :initform nil
    :accessor plugin-resolved-dependencies)

   (health
    :initform :unknown
    :accessor plugin-health-status)

   (started-at
    :initform nil
    :accessor plugin-started-at)

   (stopped-at
    :initform nil
    :accessor plugin-stopped-at)))
```

## 8.3 Plugin Scope

每个插件拥有一个独立的资源 Scope。

```lisp
(defclass plugin-scope ()
  ((plugin-id
    :initarg :plugin-id
    :reader plugin-scope-plugin-id)

   (runtime-context
    :initarg :runtime-context
    :reader plugin-scope-runtime-context)

   (effects
    :initform nil
    :accessor plugin-scope-effects)

   (state
    :initform :active
    :accessor plugin-scope-state)

   (lock
    :initform (bt:make-lock "plugin-scope")
    :reader plugin-scope-lock)))
```

Effect 表示插件注册的可清理资源。

```lisp
(defstruct plugin-effect
  id
  kind
  cleanup-function
  metadata
  active-p)
```

注册资源时，必须同步注册清理动作。

```lisp
(defun register-plugin-effect (scope kind cleanup-function
                               &key metadata)
  ...)
```

清理顺序必须与注册顺序相反。

Scope 的关闭必须幂等。

关闭 Scope 后禁止继续注册新 Effect。

---

# 9. Plugin Lifecycle

## 9.1 Lifecycle States

插件生命周期：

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

失败状态：

```text
FAILED
```

状态说明：

| State | 说明 |
|---|---|
| DISCOVERED | 已发现 Manifest |
| RESOLVED | 依赖已解析 |
| INSTALLED | 插件代码和配置已安装 |
| INITIALIZED | 插件初始化成功 |
| STARTED | 插件已运行并提供服务 |
| STOPPING | 正在关闭 |
| STOPPED | 已停止，仍可重新启动 |
| DISPOSED | 插件实例已销毁 |
| FAILED | 生命周期操作失败 |

### 9.2 Lifecycle Transition Rules

合法状态转换：

| From | To | Operation |
|---|---|---|
| DISCOVERED | RESOLVED | resolve |
| RESOLVED | INSTALLED | install |
| INSTALLED | INITIALIZED | initialize |
| INITIALIZED | STARTED | start |
| STARTED | STOPPING | stop |
| STOPPING | STOPPED | finish-stop |
| STOPPED | INITIALIZED | initialize-again |
| STOPPED | DISPOSED | dispose |
| FAILED | STOPPED | recover |
| FAILED | DISPOSED | dispose |

禁止直接从 `DISCOVERED` 跳转到 `STARTED`。

所有状态变化必须经过统一的状态转换接口。

```lisp
(defgeneric transition-plugin-state (plugin new-state
                                     &key reason))
```

非法转换必须触发：

```lisp
invalid-plugin-state-transition
```

### 9.3 Plugin Lifecycle Contract

插件基类：

```lisp
(defclass harness-plugin ()
  ((context
    :initarg :context
    :accessor plugin-context)

   (scope
    :initform nil
    :accessor plugin-scope)

   (configuration
    :initarg :configuration
    :accessor plugin-configuration)))
```

生命周期 Generic Functions：

```lisp
(defgeneric plugin-resolve (plugin resolver))

(defgeneric plugin-install (plugin context))

(defgeneric plugin-initialize (plugin context))

(defgeneric plugin-start (plugin context))

(defgeneric plugin-stop (plugin context))

(defgeneric plugin-dispose (plugin context))

(defgeneric plugin-health (plugin context))

(defgeneric plugin-configure (plugin configuration))
```

默认实现：

```lisp
(defmethod plugin-resolve ((plugin harness-plugin) resolver)
  t)

(defmethod plugin-install ((plugin harness-plugin) context)
  t)

(defmethod plugin-initialize ((plugin harness-plugin) context)
  t)

(defmethod plugin-start ((plugin harness-plugin) context)
  t)

(defmethod plugin-stop ((plugin harness-plugin) context)
  t)

(defmethod plugin-dispose ((plugin harness-plugin) context)
  t)

(defmethod plugin-health ((plugin harness-plugin) context)
  :healthy)
```

默认方法仅适用于无额外生命周期行为的插件。

### 9.4 Lifecycle Semantics

**Resolve**

- 检查依赖。
- 检查版本约束。
- 检查冲突。
- 生成依赖图。
- 确定初始化顺序。

**Install**

- 检查代码包和资源。
- 验证 Manifest。
- 验证配置 Schema。
- 准备插件需要的持久化资源。
- 不应默认启动外部服务。

**Initialize**

- 创建 Plugin Scope。
- 注入 Runtime Context。
- 注入依赖服务。
- 验证配置。
- 注册内部组件。
- 准备启动所需资源。

**Start**

- 建立连接。
- 注册 Service。
- 注册 Event Subscription。
- 启动后台任务。
- 启动 Health Check。
- 对外提供能力。

**Stop**

- 停止接收新请求。
- 标记插件进入 Draining。
- 等待活动操作结束或达到超时。
- 取消后台任务。
- 注销对外 Service。
- 清理 Plugin Scope。

**Dispose**

- 清理实例级资源。
- 释放不再需要的对象引用。
- 移除 Runtime 中的插件实例记录。

Dispose 不等同于删除磁盘上的插件包。

---

# 10. Dependency Management

## 10.1 Dependency Types

插件依赖分为：

1. Plugin Dependency。
2. Service Dependency。
3. Runtime Dependency。
4. Capability Dependency。
5. Optional Dependency。

### Plugin Dependency

依赖另一个明确的插件 ID。

例如：

```text
model-openai
    -> models-core
```

### Service Dependency

依赖某个抽象服务，而不是特定实现。

例如：

```text
agent-runtime
    -> model-gateway
```

### Runtime Dependency

要求特定版本的 AILisp Harness Runtime。

### Capability Dependency

要求 Runtime 提供特定能力。

例如：

```text
scheduler
event-bus
secret-store
persistence
```

### Optional Dependency

插件可以在缺少该依赖时继续运行，但相关功能不可用。

## 10.2 Dependency Graph

插件依赖构成有向图：

```text
runtime-core
    |
    +---- plugin-api
    |
    +---- models-core
    |        |
    |        +---- model-openai
    |        +---- model-anthropic
    |        +---- model-ollama
    |
    +---- agents-core
    |        |
    |        +---- agent-planner
    |
    +---- tools-core
    |        |
    |        +---- tools-mcp
    |        +---- tools-filesystem
    |
    +---- memory-core
    |        |
    |        +---- memory-postgresql
    |
    +---- execution-core
             |
             +---- execution-local
             +---- execution-docker
```

## 10.3 Resolution Algorithm

Resolver 必须：

1. 收集所有目标插件。
2. 读取 Manifest。
3. 验证 Runtime 兼容性。
4. 解析插件版本约束。
5. 解析 Service Dependency。
6. 检查缺失依赖。
7. 检查版本冲突。
8. 检查循环依赖。
9. 构建有向无环图。
10. 执行拓扑排序。
11. 输出安装和启动计划。

如果发现循环依赖，默认拒绝启动。

不能通过任意打破依赖顺序来掩盖循环依赖。

对于需要双向协作的模块，应将共同协议抽取到独立 Core Package。

## 10.4 Dependency Resolution Policy

初始版本采用保守策略：

- 每个 Service 默认只有一个 Active Provider。
- 多个 Provider 必须通过显式配置选择。
- Optional Provider 不参与强制依赖。
- 版本约束必须明确。
- 不允许静默升级依赖。
- 不允许在 Runtime 启动时自动从网络安装插件。
- 同一个 Plugin ID 在同一个 Runtime 中默认只有一个 Active Instance。

后续可以支持 Provider Pool、负载均衡和多实例隔离。

## 10.5 Dependency Injection

插件依赖通过 Runtime Service Container 注入。

例如：

```lisp
(defmethod plugin-initialize ((plugin agent-runtime-plugin)
                              context)
  (let ((gateway
          (resolve-service context :model-gateway))
        (tool-runtime
          (resolve-service context :tool-runtime))
        (memory
          (resolve-service context :memory)))
    ...))
```

插件不能自行搜索全局变量或访问其他插件的内部实例。

---

# 11. Service Registry

## 11.1 Purpose

Service Registry 负责注册和发现插件提供的服务。

服务注册必须包括：

- Service ID。
- Contract Version。
- Provider Plugin ID。
- Provider Instance ID。
- Service Object。
- Lifecycle State。
- Metadata。

## 11.2 Service Registration

```lisp
(defstruct service-registration
  service-id
  contract-version
  provider-plugin-id
  provider-instance-id
  service-object
  metadata)
```

Generic Functions：

```lisp
(defgeneric register-service (registry service-id service
                              &key provider version metadata))

(defgeneric unregister-service (registry service-id
                                &key provider))

(defgeneric resolve-service (registry service-id
                             &key version provider))

(defgeneric list-services (registry))
```

### 11.3 Service Ownership

Service 必须绑定到 Provider Plugin Scope。

插件停止时：

1. Service 状态变为 unavailable。
2. Runtime 停止向其分发新请求。
3. 活动调用进入 Drain。
4. Drain 完成后移除注册。
5. 清理服务资源。

禁止插件停止后 Service Registry 仍将其标记为可用。

### 11.4 Service Contract

每种 Service 必须拥有稳定的接口协议。

例如：

| Service | Contract |
|---|---|
| Model Gateway | RFC-0002 |
| Agent Runtime | RFC-0003 |
| Tool Runtime | Tool Runtime Protocol |
| Memory | RFC-0007 |
| Execution Backend | RFC-0006 |
| Event Bus | RFC-0001 |
| Persistence | RFC-0009 |

Service Contract 与插件实现分离。

---

# 12. Extension Points

AILisp Harness 必须提供统一的 Extension Point 机制。

初始需要支持：

| Extension Point | 作用 |
|---|---|
| `:model-provider` | 注册模型 Provider |
| `:model-router` | 注册模型路由策略 |
| `:agent-runtime` | 注册 Agent Runtime |
| `:agent-strategy` | 注册 Agent 执行策略 |
| `:tool-provider` | 注册 Tool Provider |
| `:memory-backend` | 注册 Memory Backend |
| `:memory-retriever` | 注册 Memory Retrieval Strategy |
| `:execution-backend` | 注册执行后端 |
| `:event-handler` | 注册事件处理器 |
| `:scheduler` | 注册调度器 |
| `:persistence-backend` | 注册持久化后端 |
| `:observability-exporter` | 注册可观测性输出 |

Extension Point 必须有明确的 Protocol Definition。

不能仅仅依赖 Lisp Package 中是否存在某个 Symbol 来判断插件兼容性。

## 12.1 Provider Selection

一个 Service 可以存在多个 Provider，但默认只允许一个 Active Provider。

例如：

```lisp
(configure-service-provider
 :model-gateway
 :provider :default)

(configure-model-provider
 :default
 :provider :openai)
```

未来可以扩展为：

- Primary / Fallback。
- Round Robin。
- Weighted Routing。
- Capability-based Routing。
- Cost-based Routing。
- Latency-based Routing。

具体模型选路仍由 RFC-0002 定义。

---

# 13. Plugin Configuration

## 13.1 Configuration Sources

插件配置来源：

1. Runtime Defaults。
2. Plugin Defaults。
3. Runtime Configuration File。
4. Environment Variables。
5. Secret Store。
6. Explicit Runtime API。

优先级由 Runtime Configuration Policy 定义，必须保持可预测。

推荐：

```text
Runtime Defaults
      |
Plugin Defaults
      |
Runtime Config
      |
Environment Overrides
      |
Secret References
```

Secret 不应该以普通字符串形式写入 Manifest。

## 13.2 Configuration Schema

每个插件应提供配置 Schema。

示例：

```json
{
  "type": "object",
  "properties": {
    "base_url": {
      "type": "string"
    },
    "api_key": {
      "type": "string",
      "format": "secret-reference"
    },
    "timeout": {
      "type": "integer",
      "default": 30
    }
  },
  "required": ["api_key"]
}
```

配置流程：

```text
Load Configuration
        |
Validate Schema
        |
Resolve Secret References
        |
Normalize Values
        |
Plugin Configure
        |
Initialize
```

配置更新不得默认直接修改正在运行的插件实例。

应根据插件声明选择：

- Hot Apply。
- Reconfigure。
- Restart Required。

## 13.3 Configuration API

```lisp
(defgeneric validate-plugin-configuration
    (plugin configuration))

(defgeneric load-plugin-configuration
    (plugin source))

(defgeneric update-plugin-configuration
    (plugin configuration
     &key restart-policy))
```

---

# 14. Plugin Security

## 14.1 Trust Levels

插件按信任等级管理：

| Level | 说明 |
|---|---|
| Built-in | Harness 内置插件 |
| Verified | 经过签名或审核的插件 |
| Local | 用户自行安装的本地插件 |
| Untrusted | 未验证来源的插件 |

信任等级不能代替权限授权。

即使 Built-in Plugin 也必须遵循 Runtime 的 Capability Policy。

## 14.2 Capability Declaration

插件必须声明所需能力。

例如：

```json
{
  "security": {
    "capabilities": [
      "network.outbound",
      "filesystem.read:/workspace",
      "secrets.read:openai-api-key"
    ]
  }
}
```

Manifest 中的声明只是权限请求，不是权限授予。

最终授权由 Runtime Security Manager 决定。

插件不能自行扩大权限。

## 14.3 In-process Plugin Limitation

Common Lisp 插件运行在同一个 Lisp Image 中时，CLOS 和 Package Namespace 不构成安全隔离。

因此：

- 不可信插件不得直接加载到主 Lisp Image。
- 不可信代码执行必须使用独立进程或 Execution Backend。
- 插件 Capability 不能被视为对恶意 Lisp 代码的沙箱。
- 插件安装前必须进行来源和完整性验证。
- 插件运行权限必须遵循最小权限原则。

真正的隔离需要进程、容器或其他受控执行边界。

---

# 15. Plugin Failure Handling

## 15.1 Failure Categories

| Failure | 处理 |
|---|---|
| Manifest Invalid | 拒绝发现或安装 |
| Dependency Missing | 拒绝解析 |
| Version Conflict | 拒绝解析 |
| Initialization Failure | 回滚初始化资源 |
| Startup Failure | 清理已启动资源 |
| Health Check Failure | 标记 Degraded |
| Service Failure | 禁止新请求并触发恢复策略 |
| Stop Timeout | 进入异常清理流程 |
| Dispose Failure | 聚合错误并记录 |
| Dependency Failure | 按依赖策略停止或降级消费者 |

## 15.2 Failure Isolation

一个插件启动失败不应该默认导致整个 Runtime 崩溃。

但必须区分：

- Required Plugin。
- Optional Plugin。
- Critical Plugin。

Required Plugin 失败时 Runtime 启动应失败。

Optional Plugin 失败时 Runtime 可以继续启动。

Critical Plugin 失败时由 Runtime Failure Policy 决定是否进入 Degraded 或停止状态。

## 15.3 Lifecycle Rollback

启动过程：

```text
Resolve
  |
Install
  |
Initialize A
  |
Start A
  |
Initialize B
  |
Start B
  |
Initialize C
  |
Start C
  |
Runtime Ready
```

如果 C 启动失败：

```text
C Startup Failed
       |
       v
Cleanup C
       |
       v
Stop B
       |
       v
Stop A
       |
       v
Runtime Startup Failed
```

回滚必须按实际成功启动的顺序逆序执行。

不能调用一个尚未成功初始化的插件的正常 Stop 流程，除非其实现明确支持这种情况。

---

# 16. Plugin Upgrade and Rollback

## 16.1 Upgrade Model

插件升级分为：

1. Download。
2. Verify。
3. Resolve New Version。
4. Compatibility Check。
5. Prepare Migration。
6. Stop Old Instance。
7. Install New Version。
8. Initialize New Instance。
9. Start New Instance。
10. Health Check。
11. Commit Upgrade。

升级失败时：

- 恢复旧插件版本。
- 回滚可逆的资源变更。
- 恢复旧配置。
- 重新注册旧 Service。
- 发布 Upgrade Failed Event。

## 16.2 Upgrade Strategies

初始支持：

**Stop-and-Replace**

先停止旧版本，再启动新版本。

适用于单机 Modular Monolith。

未来支持：

**Blue-Green**

新旧插件同时运行，验证后切换 Service Registration。

**Rolling Upgrade**

适用于多个独立 Worker 或远程 Backend。

## 16.3 Data Migration

插件数据迁移必须版本化。

插件不得自行随意修改其他插件拥有的数据表。

建议使用插件命名空间：

```text
plugin_openai_*
plugin_memory_postgresql_*
plugin_execution_docker_*
```

共享数据结构由对应 Core Service 管理。

升级必须区分：

- Code Migration。
- Configuration Migration。
- Database Migration。
- Runtime State Migration。

不能保证可逆的数据库迁移必须在升级前明确声明。

---

# 17. Plugin Manager API

Plugin Manager 是插件系统的主要入口。

```lisp
(defclass plugin-manager ()
  ((runtime-context
    :initarg :runtime-context
    :reader plugin-manager-runtime-context)

   (registry
    :initarg :registry
    :reader plugin-manager-registry)

   (resolver
    :initarg :resolver
    :reader plugin-manager-resolver)

   (instances
    :initform (make-hash-table :test #'equal)
    :reader plugin-manager-instances)

   (lock
    :initform (bt:make-lock "plugin-manager")
    :reader plugin-manager-lock)))
```

## 17.1 Public API

```lisp
(defgeneric discover-plugin (manager source))

(defgeneric register-plugin (manager definition))

(defgeneric install-plugin (manager plugin-id
                            &key configuration))

(defgeneric initialize-plugin (manager plugin-id))

(defgeneric start-plugin (manager plugin-id))

(defgeneric stop-plugin (manager plugin-id
                         &key timeout))

(defgeneric dispose-plugin (manager plugin-id))

(defgeneric uninstall-plugin (manager plugin-id))

(defgeneric enable-plugin (manager plugin-id))

(defgeneric disable-plugin (manager plugin-id))

(defgeneric resolve-plugin-dependencies (manager plugin-ids))

(defgeneric list-plugins (manager
                          &key state category))

(defgeneric find-plugin (manager plugin-id))

(defgeneric plugin-status (manager plugin-id))

(defgeneric check-plugin-health (manager plugin-id))

(defgeneric upgrade-plugin (manager plugin-id version))

(defgeneric rollback-plugin (manager plugin-id))
```

## 17.2 Batch Operations

```lisp
(defgeneric install-plugins (manager plugin-specs))

(defgeneric start-plugins (manager plugin-ids))

(defgeneric stop-plugins (manager plugin-ids))

(defgeneric dispose-plugins (manager plugin-ids))
```

批量操作必须考虑依赖顺序。

启动按拓扑排序。

停止按拓扑排序的逆序。

## 17.3 Plugin Specification

安装请求可以使用：

```lisp
(install-plugin manager
                "com.ailisp-harness.model.openai"
                :configuration
                '(:api-key-secret "secret://openai/api-key"
                  :timeout 30))
```

配置中只传递 Secret Reference，不传递明文凭据。

---

# 18. Plugin DSL

Common Lisp 宏提供声明式插件定义。

```lisp
(define-plugin openai-provider
  (:id "com.ailisp-harness.model.openai")
  (:version "1.0.0")
  (:name "OpenAI Model Provider")

  (:depends-on
    ("com.ailisp-harness.models" ">=0.1.0"))

  (:provides
    (:model-provider :version "1.0"))

  (:capabilities
    (:network-outbound))

  (:configuration
    (:api-key :secret :required t)
    (:base-url :string)
    (:timeout :integer :default 30))

  (:implementation
    openai-provider-plugin))
```

宏应展开为：

1. Plugin Definition。
2. Manifest Metadata。
3. Configuration Schema。
4. Dependency Declarations。
5. Implementation Class Registration。

宏不能在展开阶段启动插件或产生外部副作用。

配置解析和运行时验证必须发生在明确的 Lifecycle 阶段。

---

# 19. Example: OpenAI Model Provider Plugin

## 19.1 Implementation

```lisp
(defclass openai-provider-plugin (harness-plugin)
  ((provider
    :initform nil
    :accessor openai-provider)))

(defmethod plugin-initialize
    ((plugin openai-provider-plugin) context)

  (let ((configuration
          (plugin-configuration plugin)))

    (setf (openai-provider plugin)
          (make-openai-provider
           :api-key
           (resolve-secret
            context
            (getf configuration :api-key-secret))
           :base-url
           (getf configuration :base-url)
           :timeout
           (getf configuration :timeout)))))

(defmethod plugin-start
    ((plugin openai-provider-plugin) context)

  (let ((provider (openai-provider plugin))
        (scope (plugin-scope plugin)))

    (register-model-provider
     context
     :openai
     provider)

    (register-plugin-effect
     scope
     :model-provider
     (lambda ()
       (unregister-model-provider
        context
        :openai)))))

(defmethod plugin-stop
    ((plugin openai-provider-plugin) context)

  (close-openai-provider
   (openai-provider plugin)))
```

示例展示生命周期结构。实际 Provider Interface 必须遵循 RFC-0002。

## 19.2 Agent Runtime Consumption

Agent Runtime 不应该知道 OpenAI 插件的存在。

它只消费：

```lisp
(resolve-service runtime-context :model-gateway)
```

之后通过 RFC-0002 定义的 Gateway Protocol 发起模型请求。

---

# 20. Built-in Plugin Catalog

建议第一阶段提供以下插件。

| Plugin ID | Category | Responsibility |
|---|---|---|
| `com.ailisp-harness.runtime` | Core | Runtime 基础设施 |
| `com.ailisp-harness.models` | Core | Model Gateway |
| `com.ailisp-harness.agents` | Core | Agent Runtime |
| `com.ailisp-harness.tools` | Core | Tool Runtime |
| `com.ailisp-harness.memory` | Core | Memory Service |
| `com.ailisp-harness.execution` | Core | Execution Runtime |
| `com.ailisp-harness.events` | Core | Event Bus |
| `com.ailisp-harness.persistence` | Core | Persistence |
| `com.ailisp-harness.security` | Core | Security |
| `com.ailisp-harness.model.openai` | Provider | OpenAI |
| `com.ailisp-harness.model.anthropic` | Provider | Anthropic |
| `com.ailisp-harness.model.ollama` | Provider | Ollama |
| `com.ailisp-harness.memory.postgresql` | Backend | PostgreSQL |
| `com.ailisp-harness.execution.local` | Backend | Local Execution |
| `com.ailisp-harness.execution.docker` | Backend | Docker Execution |
| `com.ailisp-harness.tools.mcp` | Integration | MCP |
| `com.ailisp-harness.protocol.acp` | Integration | ACP |
| `com.ailisp-harness.observability.otel` | Observability | OpenTelemetry |

### 20.1 Core Plugin vs Provider Plugin

需要明确区分：

**Core Plugin**

提供系统级抽象服务和运行时能力。

**Provider Plugin**

实现某个 Core Plugin 定义的 Service Contract。

例如：

```text
models-core
    |
    +---- OpenAI Provider
    +---- Anthropic Provider
    +---- Ollama Provider

memory-core
    |
    +---- PostgreSQL Backend
    +---- In-memory Backend

execution-core
    |
    +---- Local Backend
    +---- Docker Backend
```

Provider 插件不能取代 Core Plugin 定义的协议。

---

# 21. Event Model

Plugin Manager 必须通过 RFC-0001 Event Bus 发布生命周期事件。

事件名称：

```text
plugin.discovered
plugin.registered
plugin.resolved
plugin.installed
plugin.initialized
plugin.started
plugin.stopping
plugin.stopped
plugin.disposed
plugin.uninstalled
plugin.failed
plugin.health.changed
plugin.upgraded
plugin.upgrade.failed
plugin.rollback.completed
plugin.service.registered
plugin.service.unregistered
```

事件必须包含：

```lisp
(defstruct plugin-event
  event-id
  event-type
  plugin-id
  plugin-instance-id
  runtime-id
  timestamp
  sequence
  correlation-id
  trace-id
  payload)
```

事件发布不能阻塞关键清理流程。

对于需要可靠记录的生命周期事件，应使用 RFC-0009 定义的持久化机制。

Event Bus 和 Durable Event Log 必须保持职责分离。

---

# 22. Observability

Plugin Manager 必须提供：

### Metrics

```text
plugin_instances_total
plugin_instances_started
plugin_instances_failed
plugin_start_duration_seconds
plugin_stop_duration_seconds
plugin_health_status
plugin_service_registrations
plugin_active_effects
plugin_dependency_resolution_duration_seconds
```

### Logs

至少记录：

- Plugin ID。
- Plugin Version。
- Plugin Instance ID。
- Runtime ID。
- Lifecycle Operation。
- State Transition。
- Failure Condition。
- Dependency Information。
- Cleanup Result。

### Health Check

```lisp
(plugin-health plugin context)
```

返回标准化状态：

```text
:healthy
:degraded
:unhealthy
:unknown
```

健康检查不能只判断插件对象是否存在。

应尽可能检查插件真正提供的服务。

---

# 23. Concurrency and Lifecycle Safety

## 23.1 Plugin Manager Locking

同一个 Plugin Instance 的生命周期操作必须串行化。

禁止同时执行：

```text
start-plugin
stop-plugin
upgrade-plugin
dispose-plugin
```

## 23.2 Dependency-aware Shutdown

停止 Runtime 时：

1. 停止接收新的插件管理请求。
2. 计算活动插件依赖图。
3. 按依赖逆序停止插件。
4. 注销 Service。
5. 清理 Scope。
6. Dispose 插件实例。

依赖关系：

```text
Agent Runtime -> Model Gateway
```

关闭时：

```text
Agent Runtime
      |
      v
Model Gateway
```

不能在 Agent Runtime 仍可能调用 Gateway 时先关闭 Gateway。

## 23.3 Thread Safety

必须明确：

- Plugin Manager 的实例表线程安全。
- Plugin Scope 的 Effect Registry 线程安全。
- Service Registry 的注册和注销线程安全。
- Lifecycle 操作具有原子性语义。
- 同一实例的并发启动或停止不能导致重复资源创建。

`current-runtime` 等动态变量不能被视为跨线程自动传播的上下文机制。

插件异步任务必须显式持有 Runtime Context、Plugin Instance 和必要的 Agent Context。

---

# 24. Persistence

插件持久化状态由 PostgreSQL 管理。

建议数据表：

```text
plugins
plugin_versions
plugin_instances
plugin_configurations
plugin_dependencies
plugin_service_registrations
plugin_lifecycle_events
plugin_upgrade_history
plugin_migrations
```

建议字段：

### plugins

```text
id
name
current_version
manifest
source
trust_level
created_at
updated_at
```

### plugin_instances

```text
id
plugin_id
runtime_id
state
configuration_version
started_at
stopped_at
last_health_status
created_at
updated_at
```

### plugin_dependencies

```text
plugin_id
dependency_id
dependency_type
version_constraint
optional
```

### plugin_lifecycle_events

```text
event_id
plugin_instance_id
event_type
previous_state
new_state
timestamp
payload
```

插件实例的内存状态与数据库状态必须明确区分。

数据库记录用于恢复、审计和状态追踪。

不能直接持久化 CLOS Object 或 Lisp Image 内部对象引用。

---

# 25. Conditions and Restarts

插件系统必须使用 Common Lisp Conditions 处理错误。

建议 Conditions：

```lisp
(define-condition plugin-error (error)
  ((plugin-id
    :initarg :plugin-id
    :reader plugin-error-id)))

(define-condition plugin-not-found (plugin-error) ())

(define-condition plugin-invalid-manifest (plugin-error) ())

(define-condition plugin-dependency-error (plugin-error) ())

(define-condition plugin-version-conflict (plugin-error) ())

(define-condition plugin-initialization-failed (plugin-error) ())

(define-condition plugin-start-failed (plugin-error) ())

(define-condition plugin-stop-timeout (plugin-error) ())

(define-condition plugin-service-conflict (plugin-error) ())

(define-condition plugin-permission-denied (plugin-error) ())

(define-condition invalid-plugin-state-transition (plugin-error) ())
```

建议提供 Restarts：

```lisp
retry-plugin-start
skip-optional-plugin
disable-plugin
rollback-plugin-upgrade
abort-runtime-startup
```

Restart 只能在操作具有明确安全语义时使用。

例如，不能因为插件连接超时就无限次重试启动。

不可逆副作用必须先判断是否可安全重试。

---

# 26. ASDF System Organization

建议初始系统结构：

```text
ailisp-harness-plugin-api
ailisp-harness-plugin-manifest
ailisp-harness-plugin-registry
ailisp-harness-plugin-resolver
ailisp-harness-plugin-manager
ailisp-harness-plugin-lifecycle
ailisp-harness-plugin-scope
ailisp-harness-plugin-services
ailisp-harness-plugin-security
ailisp-harness-plugin-persistence
ailisp-harness-plugin-dsl
ailisp-harness-plugin-tests
```

推荐 Package：

```text
ailisp-harness.plugin.protocol
ailisp-harness.plugin.manifest
ailisp-harness.plugin.registry
ailisp-harness.plugin.resolver
ailisp-harness.plugin.manager
ailisp-harness.plugin.lifecycle
ailisp-harness.plugin.scope
ailisp-harness.plugin.services
ailisp-harness.plugin.security
ailisp-harness.plugin.persistence
ailisp-harness.plugin.dsl
ailisp-harness.plugin.conditions
```

依赖方向：

```text
plugin-api
   |
   +---- manifest
   |
   +---- registry
   |
   +---- resolver
   |
   +---- scope
   |
   +---- services
   |
   +---- lifecycle
             |
             v
         manager
             |
             v
         persistence
```

具体 ASDF 依赖应避免循环依赖。

Plugin API 不能反向依赖 Model Gateway、Agent Runtime 或具体 Provider。

---

# 27. Testing Requirements

## 27.1 Unit Tests

必须测试：

- Manifest Schema Validation。
- Plugin ID Uniqueness。
- Semantic Version Parsing。
- Dependency Resolution。
- Version Conflict Detection。
- Circular Dependency Detection。
- Topological Ordering。
- Plugin Lifecycle Transition。
- Plugin Scope Cleanup。
- Effect Cleanup Ordering。
- Idempotent Stop。
- Idempotent Dispose。
- Service Registration。
- Service Conflict Detection。
- Configuration Validation。
- Secret Reference Resolution。
- Capability Validation。
- Health Check。
- Upgrade Rollback。

## 27.2 Integration Tests

至少实现以下测试：

1. 安装 Model Gateway Core Plugin。
2. 安装 OpenAI Provider Plugin。
3. 启动 Plugin Manager。
4. 验证 OpenAI Provider 注册成功。
5. 通过 Model Gateway 调用 Provider。
6. 停止 Provider。
7. 验证 Service 已注销。
8. 验证资源已清理。
9. 重新启动 Provider。
10. 验证服务恢复。

其他集成测试：

- Agent Runtime + Model Gateway。
- Tool Runtime + MCP。
- Memory Core + PostgreSQL Backend。
- Execution Core + Local Backend。
- Runtime Shutdown + Dependency-aware Cleanup。

## 27.3 Failure Injection Tests

必须覆盖：

- 初始化阶段失败。
- 启动阶段失败。
- 停止阶段超时。
- 依赖插件故障。
- Service Provider 故障。
- 插件升级中断。
- 清理动作失败。
- Runtime 崩溃后插件实例恢复。
- 同一个插件重复启动。
- 并发 Start/Stop。

---

# 28. Acceptance Criteria

RFC-0004 实现完成必须满足：

1. 能通过 Manifest 描述插件。
2. 能发现内置和本地插件。
3. 能通过 ASDF 加载插件代码。
4. 能独立解析 Plugin Dependency Graph。
5. 能检测版本冲突和循环依赖。
6. 能按照拓扑顺序初始化和启动插件。
7. 能按照逆序停止插件。
8. 插件能够向 Service Registry 注册服务。
9. 业务模块能够通过抽象接口发现和使用服务。
10. 每个插件拥有独立 Plugin Scope。
11. 插件停止时能够自动清理其 Effects。
12. 插件清理具备幂等性。
13. 插件失败不会默认导致整个 Runtime 崩溃。
14. 插件配置支持 Schema Validation。
15. Secret 不以明文写入 Manifest。
16. 插件 Capability 由 Runtime 授权。
17. 能够停止、卸载和重新启动插件。
18. 能够执行基础升级和回滚。
19. 插件生命周期事件可以被 Event Bus 观察。
20. 插件实例和生命周期状态可以持久化。
21. 插件管理操作具备线程安全性。
22. Provider 插件不依赖具体 Agent Runtime 实现。
23. 不可信代码不会被误认为具有进程内安全隔离。

---

# 29. Implementation Roadmap

不建议一次实现完整的插件市场、签名体系、远程安装和动态升级。

推荐分四个阶段。

## Phase 1: Core Plugin Lifecycle

目标：建立最小可运行的插件系统。

实现：

- Plugin Manifest。
- Plugin Definition。
- Plugin Instance。
- Plugin Manager。
- Plugin Lifecycle。
- Plugin Scope。
- Plugin Dependency。
- Service Registry。
- ASDF Integration。
- Lifecycle Events。

验收：

可以安装、初始化、启动、停止和销毁一个插件。

## Phase 2: Core Subsystem Plugins

目标：将现有核心模块统一插件化。

实现：

- Model Gateway Plugin。
- Agent Runtime Plugin。
- Tool Runtime Plugin。
- Memory Plugin。
- Execution Backend Plugin。
- Persistence Plugin。

验收：

系统能够通过 Plugin Manager 启动全部核心服务。

## Phase 3: Provider Ecosystem

目标：支持多种外部 Provider。

实现：

- OpenAI Plugin。
- Anthropic Plugin。
- Ollama Plugin。
- PostgreSQL Memory Plugin。
- Local Execution Plugin。
- Docker Execution Plugin。
- MCP Plugin。

验收：

可以独立安装、切换、停止和替换 Provider。

## Phase 4: Plugin Distribution

目标：形成可扩展的插件生态。

实现：

- Plugin Registry。
- Git Installation。
- Signed Bundles。
- Plugin Upgrade。
- Rollback。
- Configuration Migration。
- Plugin Compatibility Validation。
- Plugin CLI。

验收：

插件能够通过统一的分发机制安装和管理。

---

# 30. Design Decisions

本 RFC 最终确定以下架构决策：

| Decision | Choice |
|---|---|
| Plugin Runtime | CLOS |
| Code Loading | ASDF |
| Plugin Metadata | JSON Manifest |
| Plugin Lifecycle | Explicit Lifecycle |
| Dependency Management | Dedicated Dependency Resolver |
| Dependency Ordering | Topological Sort |
| Service Discovery | Service Registry |
| Resource Ownership | Plugin Scope |
| Cleanup | Reverse-order Effects |
| Configuration | Schema-based |
| Secret Management | Secret References |
| Persistence | PostgreSQL |
| Event Delivery | RFC-0001 Event Bus |
| Security | Capability-based Authorization |
| Initial Deployment | Modular Monolith |
| External Isolation | Process / Container Backend |
| Plugin Upgrade | Stop-and-Replace |
| Plugin Distribution | Local + Git |

## 31. Relationship to Other RFCs

```text
RFC-0001 Runtime Architecture
          |
          v
RFC-0004 Plugin Packaging & Lifecycle
          |
          +-------------------------------+
          |               |               |
          v               v               v
RFC-0002              RFC-0003        Tool Runtime
Model Gateway         Agent Runtime    Protocol
          |               |               |
          +---------------+---------------+
                          |
             +------------+------------+
             |            |            |
             v            v            v
          RFC-0006      RFC-0007      RFC-0009
          Execution     Memory        Persistence
          Backend       System        & Recovery
```

RFC-0004 是系统扩展基础设施，不拥有其他业务模块的核心协议。

其他 RFC 定义各自的业务接口，RFC-0004 负责将这些接口转化为可管理的 Plugin Service。

## 32. Final Architectural Principle

AILisp Harness 的插件系统不应退化为一个简单的动态代码加载器。

它应该成为整个系统的统一组件管理机制：

- ASDF 管理代码。
- Plugin Manager 管理组件生命周期。
- Plugin Resolver 管理依赖。
- Service Registry 管理能力发现。
- Plugin Scope 管理资源所有权。
- Runtime Security Manager 管理权限。
- Event Bus 管理生命周期事件。
- PostgreSQL 管理持久化状态。

**最终目标：任何核心子系统和外部扩展，只要实现稳定的 Service Contract，就可以作为一个独立插件被安装、组合、替换、启动、停止和升级，而不需要改变 Agent Runtime 或其他业务模块的核心代码。**