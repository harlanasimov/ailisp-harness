# RFC-0008: Agent DSL and Lisp-Native Programming Model

- **Status:** Draft
- **Version:** 0.1.0
- **Created:** 2026-12-22
- **Target:** AILisp Harness
- **Language:** Common Lisp
- **Primary Implementation:** SBCL
- **Object System:** CLOS
- **Macro System:** Common Lisp Macros
- **Module System:** ASDF
- **Architecture:** Modular Monolith
- **Dependencies:** RFC-0001 through RFC-0007

---

## 1. Abstract

本文定义 AILisp Harness 的 Agent DSL（Domain-Specific Language）与 Lisp-Native Programming Model。

目标是利用 Common Lisp 原生语言能力，将 Agent Harness 的核心组件统一为一套可声明、可组合、可扩展、可编译、可动态修改的编程模型。

系统需要支持：

1. Agent Definition DSL。
2. Tool Definition DSL。
3. Workflow Definition DSL。
4. Policy Definition DSL。
5. Plugin Definition DSL。
6. Memory Definition DSL。
7. Execution Profile DSL。
8. Model Provider Configuration DSL。
9. Multi-Agent Coordination DSL。
10. Runtime Configuration DSL。
11. 宏展开、编译、注册和运行时生命周期管理。
12. REPL 驱动的交互式开发。
13. CLOS、MOP 和 Generic Functions 扩展机制。
14. Conditions、Restarts 和可组合错误恢复机制。
15. Live Programming 和安全的动态定义更新。
16. DSL 的静态验证、版本管理和审计。

本 RFC 不希望在 Common Lisp 之上重新发明一种独立语言。

相反，AILisp Harness 应该最大限度地保留 Common Lisp 的语言特性：

- S-Expression。
- Homoiconicity。
- Macro System。
- CLOS。
- Generic Functions。
- Method Combination。
- MOP。
- Lexical Closures。
- Dynamic Binding。
- Conditions and Restarts。
- Packages。
- ASDF。
- REPL。
- Compile-Time Programming。

DSL 应当是 Common Lisp 的自然扩展，而不是与 Common Lisp 平行存在的另一套语法体系。

### 1.1 Core Philosophy

**The Harness Is a Lisp Program.**

Agent、Tool、Workflow、Policy 和 Memory 都是 Lisp 程序中的一等对象。

**Macros Define Structure, CLOS Defines Behavior.**

宏负责声明和生成结构，CLOS 负责对象模型和运行时行为。

**Generic Functions Define Extension Points.**

系统核心通过 Generic Functions 暴露扩展能力，而不是依赖大量硬编码条件分支。

**The REPL Is a First-Class Development Interface.**

开发者应当能够在 REPL 中创建、检查、修改、测试和重新加载 Agent。

**Dynamic Does Not Mean Uncontrolled.**

动态修改必须经过验证、授权、版本化和生命周期管理。

**Code and Data Must Have Explicit Boundaries.**

DSL 的声明数据、可执行代码和运行时状态必须明确区分。

---

## 2. Goals and Non-Goals

### 2.1 Goals

本 RFC 定义：

- 统一 DSL 设计原则。
- DSL Definition Object Model。
- Macro Expansion Architecture。
- Agent、Tool、Workflow、Policy 和 Memory DSL。
- Plugin、Execution 和 Multi-Agent DSL。
- Compile-Time Validation。
- Runtime Registration。
- Definition Versioning。
- Live Programming。
- CLOS/MOP 扩展协议。
- Conditions/Restarts 集成。
- ASDF Package Organization。
- DSL Testing 和安全边界。

### 2.2 Non-Goals

本 RFC 不负责：

- 重新定义 Agent Runtime。
- 重新定义 Tool Execution Protocol。
- 重新定义 Model Gateway。
- 重新定义 Plugin Lifecycle。
- 重新定义 Memory Architecture。
- 实现完整的 Lisp IDE。
- 将 Common Lisp 改造成静态类型语言。
- 强制所有用户使用宏 DSL。
- 禁止开发者直接使用 CLOS 和 Generic Functions。
- 将所有 DSL 声明编译成不可修改的静态代码。

用户仍然可以直接使用 Common Lisp API 构建 Agent。

DSL 是提高表达能力和开发效率的接口，不是系统唯一的编程入口。

---

## 3. Architectural Foundation

### 3.1 Lisp-Native Architecture

DSL Architecture 由六个核心层构成：

1. Language Layer。
2. Macro Expansion Layer。
3. Definition Model Layer。
4. Compilation and Validation Layer。
5. Runtime Registration Layer。
6. Runtime Execution Layer。

```text
              Common Lisp Source
                      |
                      v
               Lisp Macro DSL
                      |
                      v
               Macro Expansion
                      |
                      v
              Definition Objects
                      |
                      v
           Validation / Compilation
                      |
                      v
             Definition Registry
                      |
                      v
               Runtime Objects
                      |
        +-------------+-------------+
        |             |             |
      Agents         Tools       Workflows
        |             |             |
        +-------------+-------------+
                      |
               Runtime Services
                      |
     +----------------+----------------+
     |                |                |
   Models           Memory          Execution
     |                |                |
     +----------------+----------------+
                      |
                  PostgreSQL
```

### 3.2 Responsibilities

| Component | Responsibility |
|---|---|
| Common Lisp | 基础语言 |
| Macro DSL | 声明式语法 |
| Macro Expander | 宏展开 |
| Definition Model | 统一定义对象 |
| Validator | 静态和结构验证 |
| Compiler | 定义编译 |
| Registry | 定义注册与版本管理 |
| CLOS Runtime | 运行时对象与行为 |
| Generic Functions | 扩展协议 |
| Runtime Context | 运行时资源与服务 |
| REPL | 交互式开发与调试 |

### 3.3 Fundamental Rule

DSL 必须能够被展开为普通 Common Lisp 代码。

例如：

```lisp
(define-agent research-agent
  (:model :default)
  (:tools web-search read-file)
  (:memory :project))
```

宏展开后应该得到可理解、可调试的 Common Lisp 表达式。

禁止把整个 DSL 隐藏在一个不可检查的内部解释器中。

---

## 4. Core Design Principles

### 4.1 Syntax Should Be Declarative

DSL 应描述组件是什么，而不是强制描述所有底层执行步骤。

例如：

```lisp
(define-agent research-agent
  (:model :default)
  (:tools web-search read-file)
  (:memory :project))
```

声明 Agent 的模型、工具和记忆作用域。

具体的 Agent Loop 仍由 RFC-0003 实现。

### 4.2 Runtime Should Be Object-Oriented

每个 DSL Definition 最终应该对应一个 Definition Object 或 Runtime Object。

例如：

```lisp
(class-of
  (find-agent-definition 'research-agent))
```

应该能够得到明确的 CLOS Class。

### 4.3 Composition Over Inheritance

优先使用组合式定义。

例如 Agent 由以下组件组合：

- Model Configuration。
- Tool Set。
- Memory Configuration。
- Policy。
- Context Builder。
- Workflow。
- Runtime Services。

不要为了每一种 Agent 类型创建大量专用子类。

当确实需要改变对象行为时，再使用 CLOS 继承和 Method Combination。

### 4.4 Explicit Dependencies

DSL 中的依赖必须显式声明。

```lisp
(define-agent analyst
  (:requires
    (:plugin market-data)
    (:plugin memory-postgres)
    (:model default-model)))
```

Registry 和 Plugin System 负责解析依赖。

DSL 不应在宏展开阶段执行网络请求或启动外部服务。

### 4.5 Inspectability

所有 Definition 都必须能够被检查：

```lisp
(describe-definition 'research-agent)

(inspect-definition 'research-agent)

(show-definition-source 'research-agent)

(show-definition-expansion 'research-agent)
```

开发者应能够追踪 DSL 声明到运行时对象的关系。

---

## 5. Definition Object Model

### 5.1 definition

所有 DSL 定义对象的基础类。

```lisp
(defclass definition ()
  ((id
    :initarg :id
    :reader definition-id)

   (name
    :initarg :name
    :reader definition-name)

   (kind
    :initarg :kind
    :reader definition-kind)

   (version
    :initarg :version
    :reader definition-version)

   (status
    :initarg :status
    :accessor definition-status)

   (source
    :initarg :source
    :reader definition-source)

   (metadata
    :initarg :metadata
    :accessor definition-metadata)

   (created-at
    :initarg :created-at
    :reader definition-created-at)

   (updated-at
    :initarg :updated-at
    :accessor definition-updated-at)))
```

### 5.2 Specialized Definitions

定义对象类型：

```text
definition
  |
  +-- agent-definition
  |
  +-- tool-definition
  |
  +-- workflow-definition
  |
  +-- policy-definition
  |
  +-- plugin-definition
  |
  +-- memory-definition
  |
  +-- execution-profile-definition
  |
  +-- model-definition
  |
  +-- team-definition
  |
  +-- runtime-definition
```

每一种 Definition 都可以包含：

- Name。
- Version。
- Dependencies。
- Configuration。
- Metadata。
- Source Location。
- Validation Results。
- Lifecycle Status。

### 5.3 Definition Status

```text
DRAFT
  |
  v
EXPANDED
  |
  v
VALIDATED
  |
  v
COMPILED
  |
  v
REGISTERED
  |
  v
ACTIVE
  |
  +----> DEPRECATED
  |
  +----> DISABLED
  |
  +----> RETIRED
```

错误状态：

- `:expansion-failed`
- `:validation-failed`
- `:compilation-failed`
- `:registration-failed`

Definition 的 ACTIVE 状态不意味着它可以被任何 Agent 执行。

Tool、Workflow 和 Execution Profile 的实际使用仍然需要满足授权要求。

### 5.4 Definition Registry

Registry 管理所有已注册定义。

```lisp
(defclass definition-registry ()
  ((definitions
    :initform (make-hash-table :test #'equal)
    :reader registry-definitions)

   (versions
    :initform (make-hash-table :test #'equal)
    :reader registry-versions)

   (lock
    :initform (bt:make-lock "definition-registry")
    :reader registry-lock)

   (generation
    :initform 0
    :accessor registry-generation)))
```

Registry API：

```lisp
(register-definition registry definition)
(unregister-definition registry definition-id)
(find-definition registry name)
(find-definition-version registry name version)
(list-definitions registry)
(validate-definition registry definition)
(activate-definition registry definition)
(deactivate-definition registry definition)
```

### 5.5 Versioning

每个 Definition 必须支持版本管理。

版本号采用 SemVer 风格：

```text
MAJOR.MINOR.PATCH
```

例如：

```lisp
(define-agent research-agent
  (:version "1.2.0")
  ...)
```

默认版本：

```text
0.1.0
```

规则：

- MAJOR：不兼容接口变更。
- MINOR：向后兼容功能增加。
- PATCH：向后兼容修复。
- Definition 更新必须生成新的版本记录。
- 活跃 Run 必须绑定确定的 Definition Version。
- 不允许修改正在执行的 Run 所使用的 Definition Snapshot。
- 新版本激活不应自动改变现有 Run 的执行语义。

---

## 6. Macro System Architecture

### 6.1 Macro Responsibilities

宏负责：

1. 解析 DSL 语法。
2. 规范化声明。
3. 检查可静态确定的结构错误。
4. 生成 Definition Object。
5. 生成注册代码。
6. 生成可选辅助函数。
7. 记录 Source Information。

宏不负责：

- 连接数据库。
- 调用远程模型。
- 执行 Tool。
- 创建外部进程。
- 启动 Runtime。
- 访问 Secret。
- 访问外部网络。

这些工作属于 Runtime Lifecycle。

### 6.2 Macro Expansion Pipeline

```text
DSL Source
    |
Macro Expansion
    |
Syntax Normalization
    |
Structural Validation
    |
Definition Construction
    |
Compile-Time Compilation
    |
Runtime Registration
    |
Activation
```

### 6.3 Macro Expansion Rules

宏必须遵守 Common Lisp Macro Hygiene 的工程要求：

- 使用 `gensym` 生成临时符号。
- 避免意外变量捕获。
- 不覆盖用户 Package 中的符号。
- 使用显式 Package Namespace。
- 保留 Source Information。
- 尽量生成易于阅读的展开代码。
- 不在宏展开时产生不可逆副作用。

Common Lisp 并不提供自动 Hygiene Macro，因此 DSL 实现必须主动管理符号捕获和 Package 边界。

### 6.4 Macro Helper Functions

宏展开逻辑应尽可能由普通函数实现。

```lisp
(parse-agent-form form)
(normalize-agent-options options)
(validate-agent-form form)
(compile-agent-definition form)
(emit-agent-registration definition)
```

宏本身保持简洁：

```lisp
(defmacro define-agent (name &body body)
  (let ((definition
          (compile-agent-definition
            `(,name ,@body))))
    `(register-definition
       *definition-registry*
       ,definition)))
```

以上代码展示设计方向。正式实现必须确保 Definition Construction 不在不合适的编译环境中执行，并正确处理宏展开期和运行期的边界。

### 6.5 Compile-Time and Runtime Separation

必须区分：

**Macro Expansion Time**

负责展开语法。

**Compile Time**

负责编译定义代码、检查结构和生成辅助代码。

**Load Time**

负责创建或注册可用 Definition。

**Runtime**

负责实例化和执行对象。

禁止将外部服务初始化绑定到宏展开过程。

### 6.6 Macro Debugging

提供：

```lisp
(macroexpand-definition form)
(show-definition-expansion form)
(validate-definition-form form)
(explain-definition-error condition)
```

`macroexpand-definition` 应返回可检查的 Common Lisp 展开结果。

---

## 7. Agent DSL

### 7.1 define-agent

`define-agent` 是系统最重要的 DSL。

基本语法：

```lisp
(define-agent <name>
  (:version <version>)
  (:description <string>)
  (:model <model>)
  (:system-prompt <prompt>)
  (:tools <tool-list>)
  (:memory <memory-config>)
  (:policy <policy>)
  (:workflow <workflow>)
  (:context <context-config>)
  (:limits <resource-limits>)
  (:requires <dependencies>)
  (:metadata <metadata>)
  ...)
```

示例：

```lisp
(define-agent research-agent
  (:version "1.0.0")

  (:description
    "A research agent for technical documentation.")

  (:model default-model)

  (:system-prompt
    "You are a technical research assistant.")

  (:tools
    web-search
    read-file
    summarize-document)

  (:memory
    :scope :project
    :types (:semantic :episodic)
    :retrieval :hybrid
    :token-budget 4000)

  (:policy research-policy)

  (:limits
    :max-turns 20
    :max-tool-calls 50
    :max-runtime-seconds 900)

  (:requires
    (:plugin memory-postgres)
    (:plugin default-model-provider)))
```

### 7.2 Agent Definition Semantics

Agent Definition 应包含：

- Model Reference。
- System Prompt。
- Tool References。
- Memory Configuration。
- Policy Reference。
- Workflow Reference。
- Context Configuration。
- Execution Limits。
- Dependency References。

Agent Definition 不直接保存运行时状态。

Agent Instance 和 Agent Run 由 RFC-0003 管理。

### 7.3 Agent Composition

支持从基础 Agent 组合出新 Agent。

```lisp
(define-agent security-researcher
  (:extends research-agent)

  (:tools
    web-search
    read-file
    vulnerability-database)

  (:policy security-research-policy)

  (:metadata
    (:domain :security)))
```

`:extends` 应当是声明组合或明确的 Definition Inheritance。

默认采用配置合并：

- 子定义覆盖父定义中允许覆盖的字段。
- Tool List 按明确的合并规则处理。
- Policy 不允许通过子定义放宽父级安全限制。
- Dependencies 必须重新解析。
- Definition Version 独立管理。

对于复杂行为复用，优先使用 CLOS Composition 和 Generic Functions，而不是层层嵌套 DSL Inheritance。

### 7.4 Agent Factory

API：

```lisp
(make-agent-instance definition
  :runtime runtime
  :principal principal
  :configuration configuration)
```

查找：

```lisp
(find-agent-definition 'research-agent)
```

运行：

```lisp
(run-agent agent-instance
  :input "Research Lisp Machine architecture.")
```

运行接口的详细语义遵循 RFC-0003。

---

## 8. Tool DSL

### 8.1 define-tool

Tool DSL 定义 Agent 可调用的能力。

基本语法：

```lisp
(define-tool <name>
  (:version <version>)
  (:description <string>)
  (:input-schema <schema>)
  (:output-schema <schema>)
  (:capabilities <capabilities>)
  (:execution-profile <profile>)
  (:timeout <duration>)
  (:idempotency <policy>)
  (:handler <function>)
  (:metadata <metadata>))
```

示例：

```lisp
(define-tool read-project-file
  (:version "1.0.0")

  (:description
    "Read a file from the authorized project workspace.")

  (:input-schema
    (:object
      (:properties
        (:path (:string :required t)))))

  (:output-schema
    (:object
      (:properties
        (:content :string))))

  (:capabilities
    (:filesystem-read
     :workspace-only))

  (:execution-profile filesystem-readonly)

  (:timeout 10)

  (:idempotency :safe)

  (:handler
    (lambda (arguments context)
      (read-workspace-file
        context
        (getf arguments :path)))))
```

### 8.2 Tool Definition Semantics

Tool Definition 必须包含：

- Name。
- Description。
- Input Schema。
- Output Schema。
- Capability Requirements。
- Execution Profile。
- Timeout。
- Idempotency Policy。
- Handler。
- Metadata。

### 8.3 Tool Handler

Tool Handler 可以是普通 Common Lisp Function。

但需要区分：

- Trusted In-Process Tool。
- Restricted Process Tool。
- Sandboxed Tool。
- Remote Tool。

只有明确可信且不执行不可信代码的 Tool 才能运行在 Lisp Image 内。

涉及 Shell、文件系统、浏览器、容器和外部代码执行的操作必须遵循 RFC-0006。

Tool Handler 不得绕过 Tool Runtime 直接调用 Backend。

### 8.4 Tool API

```lisp
(find-tool-definition name)
(register-tool definition)
(invoke-tool tool arguments context)
(validate-tool-input tool arguments)
```

实际调用必须经过 RFC-0006 Security Manager 的授权检查。

---

## 9. Workflow DSL

### 9.1 define-workflow

Workflow 描述多个 Agent、Task 或 Tool 之间的编排关系。

基本语法：

```lisp
(define-workflow <name>
  (:version <version>)
  (:description <string>)
  (:steps <steps>)
  (:dependencies <dependencies>)
  (:policy <policy>)
  (:limits <limits>)
  (:failure-policy <policy>)
  (:metadata <metadata>))
```

### 9.2 Sequential Workflow

```lisp
(define-workflow document-research
  (:version "1.0.0")

  (:steps
    (step search
      (:tool web-search)
      (:input query))

    (step collect
      (:tool read-file)
      (:depends-on search))

    (step summarize
      (:agent research-agent)
      (:depends-on collect))

    (step review
      (:agent reviewer-agent)
      (:depends-on summarize))))
```

### 9.3 Parallel Workflow

```lisp
(define-workflow parallel-research
  (:steps
    (parallel
      (step research-a
        (:agent agent-a))

      (step research-b
        (:agent agent-b))

      (step research-c
        (:agent agent-c)))

    (step merge-results
      (:agent synthesis-agent)
      (:depends-on
        research-a
        research-b
        research-c))))
```

Parallel Execution 必须显式声明。

不能因为多个 Step 没有依赖关系就默认并行执行。

### 9.4 Conditional Workflow

```lisp
(define-workflow conditional-analysis
  (:steps
    (step analyze
      (:agent analyst-agent))

    (branch
      (:condition
        (result-satisfies-quality-threshold analyze))

      (:then
        (step publish
          (:tool publish-report)))

      (:else
        (step revise
          (:agent reviewer-agent))))))
```

Condition 应采用受控表达式。

对于可能执行任意代码的 Condition，必须在编译和运行阶段明确其信任级别。

### 9.5 Workflow Object Model

```lisp
(defclass workflow-definition (definition)
  ((steps
    :initarg :steps
    :reader workflow-steps)

   (dependencies
    :initarg :dependencies
    :reader workflow-dependencies)

   (failure-policy
    :initarg :failure-policy
    :reader workflow-failure-policy)

   (limits
    :initarg :limits
    :reader workflow-limits)))
```

### 9.6 Workflow Runtime

Workflow Definition 由 RFC-0005 的 Orchestration Runtime 执行。

RFC-0008 只定义声明语法和编译接口。

Workflow Runtime 必须支持：

- Step State。
- Dependency Resolution。
- Retry Policy。
- Timeout。
- Cancellation。
- Checkpoint。
- Failure Handling。
- Result Mapping。
- Idempotency。

---

## 10. Policy DSL

### 10.1 define-policy

Policy DSL 定义 Agent、Tool、Memory 和 Execution 的访问约束。

基本语法：

```lisp
(define-policy <name>
  (:version <version>)
  (:rules <rules>)
  (:default <decision>)
  (:metadata <metadata>))
```

### 10.2 Example

```lisp
(define-policy research-policy
  (:default :deny)

  (:rules
    (allow
      :action :tool-invoke
      :resource :web-search)

    (allow
      :action :memory-read
      :scope :project
      :requires-capability t)

    (deny
      :action :execution
      :operation :shell
      :unless
      :explicit-approval)

    (deny
      :action :memory-read
      :scope :global)))
```

### 10.3 Policy Semantics

Policy 至少支持：

- Allow。
- Deny。
- Require Approval。
- Allow With Constraints。

规则必须有明确的优先级和组合语义。

安全限制遵循：

1. 强制拒绝优先。
2. 上级策略不能被下级策略放宽。
3. Agent Policy 不能覆盖 Runtime Policy。
4. Tool Policy 不能扩大 Capability。
5. Execution Profile 不能扩大 Security Manager 授权。
6. 发生策略冲突时默认拒绝。

Policy DSL 只是策略的声明表达。

最终授权由 RFC-0006 Security Manager 执行。

### 10.4 Policy Compilation

Policy 必须编译为可执行的 Policy Definition Object。

禁止通过直接执行任意字符串表达式来实现 Policy Evaluation。

所有 Policy Evaluation 必须具备可审计结果。

---

## 11. Plugin DSL

### 11.1 define-plugin

Plugin DSL 遵循 RFC-0004。

```lisp
(define-plugin postgres-memory
  (:version "1.0.0")

  (:type :memory-provider)

  (:description
    "PostgreSQL-backed memory provider.")

  (:requires
    (:system "postmodern")
    (:system "ailisp-harness-memory-core"))

  (:provides
    :memory-storage
    :episodic-memory
    :semantic-memory)

  (:initialize
    #'initialize-postgres-memory)

  (:start
    #'start-postgres-memory)

  (:stop
    #'stop-postgres-memory)

  (:dispose
    #'dispose-postgres-memory))
```

### 11.2 Plugin Semantics

Plugin Definition 必须包含：

- Plugin Name。
- Version。
- Plugin Type。
- Dependencies。
- Provided Capabilities。
- Lifecycle Hooks。
- Configuration Schema。
- Metadata。

Plugin Lifecycle 仍由 RFC-0004 管理。

DSL 不应在宏展开阶段初始化插件。

### 11.3 Plugin Extension

Plugin 可以通过注册 Generic Function Methods 扩展核心行为。

但插件卸载时必须处理：

- Plugin Methods。
- Registry Entries。
- Runtime Resources。
- Event Subscriptions。
- Background Workers。
- Lifecycle Effects。

不能简单地删除 Plugin Registry Entry 就认为插件已经卸载。

---

## 12. Memory DSL

### 12.1 define-memory-scope

```lisp
(define-memory-scope project-memory
  (:type :project)
  (:owner "ailisp-harness")
  (:sharing-policy :explicit)
  (:retention :long-term))
```

### 12.2 define-memory-policy

```lisp
(define-memory-policy default-memory-policy
  (:default-scope :agent)

  (:allow :memory-read
          :scope :agent)

  (:allow :memory-write
          :scope :agent)

  (:allow :memory-read
          :scope :project
          :requires-capability t)

  (:deny :memory-delete
         :scope :global))
```

### 12.3 define-memory-processor

```lisp
(define-memory-processor episode-to-semantic
  (:input :episodic)
  (:output :semantic)
  (:strategy :extract-facts)
  (:verification :required)
  (:preserve-provenance t))
```

### 12.4 define-memory-retrieval

```lisp
(define-memory-retrieval project-knowledge-search
  (:mode :hybrid)
  (:memory-types (:semantic :procedural))
  (:scope :project)
  (:max-results 20)
  (:rerank t)
  (:respect-acl t))
```

### 12.5 define-memory-consolidation

```lisp
(define-memory-consolidation daily-project-consolidation
  (:scope :project)
  (:memory-types (:episodic :semantic))
  (:strategy :conservative)
  (:preserve-source t)
  (:detect-conflicts t))
```

所有 Memory DSL 必须与 RFC-0007 的 Memory Object Model 和 Memory API 保持一致。

---

## 13. Execution Profile DSL

### 13.1 define-execution-profile

Execution Profile 描述外部执行环境。

```lisp
(define-execution-profile python-sandbox
  (:backend :container)

  (:isolation-level :container)

  (:filesystem
    :workspace-only
    :read-only-root t)

  (:network
    :default-deny t)

  (:process
    :allow-shell t
    :max-processes 8)

  (:resources
    :cpu-seconds 30
    :memory-mb 512
    :disk-mb 1024)

  (:timeout 60))
```

### 13.2 Security Semantics

Execution Profile 不能直接授予执行权限。

它只是描述可供 Security Manager 评估的执行环境约束。

最终授权必须符合 RFC-0006。

禁止通过修改 Execution Profile 绕过 Capability、Approval 或 Runtime Policy。

---

## 14. Model DSL

### 14.1 define-model

```lisp
(define-model default-model
  (:provider openai-compatible)
  (:model "model-name")
  (:temperature 0.2)
  (:max-output-tokens 8192)
  (:timeout 120)
  (:streaming t))
```

### 14.2 Provider Separation

Model DSL 只声明模型配置和 Provider Reference。

Provider API、Message IR、Request Normalization 和 Stream Event Protocol 必须遵循 RFC-0002。

Model Definition 不应直接包含 Provider HTTP Client 实现。

### 14.3 Model Configuration

允许：

- Model Reference。
- Generation Parameters。
- Timeout。
- Retry Policy。
- Streaming Preference。
- Metadata。

Secret 和 API Key 必须通过 Secret Manager Reference 注入，不得写入 DSL 源文件或 Definition Metadata。

---

## 15. Multi-Agent Team DSL

### 15.1 define-team

```lisp
(define-team research-team
  (:version "1.0.0")

  (:agents
    researcher-agent
    analyst-agent
    reviewer-agent)

  (:coordinator coordinator-agent)

  (:memory
    :scope :project
    :sharing-policy :explicit)

  (:workflow research-workflow)

  (:policy team-policy))
```

### 15.2 Coordination Strategy

支持：

- `:sequential`
- `:parallel`
- `:hierarchical`
- `:delegation`
- `:consensus`
- `:pipeline`

这些策略是声明层面的编排选择，具体执行仍由 RFC-0005 负责。

### 15.3 Memory Isolation

Team DSL 不自动授予所有 Agent 对彼此私有记忆的访问权。

共享记忆必须通过 RFC-0007 的 Scope 和 RFC-0006 的 Capability 进行授权。

### 15.4 Team Definition Object

```lisp
(defclass team-definition (definition)
  ((agents
    :initarg :agents
    :reader team-agents)

   (coordinator
    :initarg :coordinator
    :reader team-coordinator)

   (workflow
    :initarg :workflow
    :reader team-workflow)

   (coordination-strategy
    :initarg :coordination-strategy
    :reader team-coordination-strategy)

   (memory-config
    :initarg :memory-config
    :reader team-memory-config)))
```

---

## 16. Runtime DSL

### 16.1 define-runtime

Runtime DSL 用于声明 Runtime 配置。

```lisp
(define-runtime development-runtime
  (:environment :development)

  (:plugins
    default-model-provider
    postgres-memory
    local-execution-backend)

  (:agents
    research-agent
    coding-agent)

  (:policies
    default-security-policy
    default-memory-policy)

  (:scheduler
    :workers 4)

  (:observability
    :logging t
    :metrics t
    :tracing t))
```

### 16.2 Runtime Semantics

Runtime Definition 不能直接替代 RFC-0001 的 Runtime Context。

它只是 Runtime Context 的声明式配置。

真正的创建和生命周期管理仍然使用：

```lisp
(make-runtime-context ...)
(start-runtime ...)
(stop-runtime ...)
(dispose-runtime ...)
```

### 16.3 Environment Profiles

建议支持：

- `:development`
- `:testing`
- `:staging`
- `:production`

不同环境可以覆盖非敏感配置。

敏感配置必须通过 Secret Manager 和受控配置注入。

---

## 17. DSL Composition

### 17.1 Definition References

DSL 之间通过 Definition Reference 组合。

例如：

```lisp
(define-agent research-agent
  (:model default-model)
  (:tools web-search read-file)
  (:memory project-memory)
  (:policy research-policy)
  (:workflow research-workflow))
```

所有引用必须在 Definition Validation 阶段解析。

### 17.2 Dependency Graph

Registry 应构建 Definition Dependency Graph。

```text
research-agent
    |
    +-- default-model
    |
    +-- web-search
    |
    +-- read-file
    |
    +-- project-memory
    |
    +-- research-policy
    |
    +-- research-workflow
```

依赖解析应支持：

- Missing Dependency Detection。
- Version Constraint。
- Circular Dependency Detection。
- Dependency Ordering。
- Optional Dependency。
- Capability Requirement。

### 17.3 Cyclic Dependencies

默认禁止 Definition Dependency Graph 中的循环依赖。

如果两个 Definition 需要相互引用，应引入第三个共享接口或延迟引用。

延迟引用必须在 Runtime Activation 前完成解析。

### 17.4 Namespace

Definition Name 应采用 Package Namespace。

例如：

```lisp
(ailisp-harness.agents:research-agent)
(ailisp-harness.tools:web-search)
(ailisp-harness.workflows:research-workflow)
```

禁止不同 Package 中的同名 Definition 被无意覆盖。

---

## 18. CLOS Extension Model

### 18.1 CLOS as Runtime Object System

所有核心对象使用 CLOS 表示。

包括：

- Runtime Context。
- Agent Definition。
- Agent Instance。
- Agent Run。
- Tool Definition。
- Workflow Definition。
- Policy Definition。
- Plugin。
- Memory Record。
- Execution Backend。
- Model Provider。

CLOS 是主要运行时对象模型。

DSL 不应在 CLOS 之外另建一套平行对象系统。

### 18.2 Generic Functions

核心行为通过 Generic Functions 暴露。

例如：

```lisp
(defgeneric initialize-agent (agent runtime))
(defgeneric build-context (agent run))
(defgeneric execute-agent-step (agent run step))
(defgeneric handle-agent-error (agent condition))

(defgeneric validate-tool-input (tool input))
(defgeneric invoke-tool (tool input context))

(defgeneric execute-workflow (workflow context))
(defgeneric evaluate-policy (policy request))

(defgeneric remember (provider record))
(defgeneric recall (provider memory-id))
(defgeneric search-memory (provider query options))
```

这些 Generic Functions 的详细职责仍以对应 RFC 为准。

### 18.3 Method Specialization

插件可以通过 Specialize Methods 扩展行为。

例如：

```lisp
(defmethod initialize-agent
    :before ((agent research-agent-instance) runtime)
  (verify-research-capabilities agent runtime))
```

但应避免不受控制的 Method 叠加。

生产环境必须明确：

- Method Owner。
- Plugin Origin。
- Load Order。
- Method Combination。
- Unload Behavior。

### 18.4 Method Combination

对于多个插件需要参与同一个扩展点的情况，可以使用标准 Method Combination 或自定义组合。

例如：

- `:before`：预检查。
- Primary Method：核心实现。
- `:after`：后处理。

涉及安全检查时，不能依赖普通 `:before` Method 的加载顺序来保证安全。

安全决策必须集中在 Security Manager 中。

### 18.5 MOP Integration

MOP 可以用于：

- Definition Class Introspection。
- Dynamic Class Creation。
- Runtime Schema Inspection。
- Plugin Extension。
- Definition Metadata。
- Custom Method Combination。

MOP 不是初始版本的强制依赖。

初始版本应先使用标准 CLOS 和少量可移植的 Generic Functions。

需要访问 SBCL 或特定 MOP 实现功能时，必须放入隔离的 Compatibility Layer。

---

## 19. Conditions and Restarts

Common Lisp Conditions/Restarts 是 Harness 的重要控制流机制。

### 19.1 Conditions

建议定义：

```lisp
dsl-error
dsl-syntax-error
dsl-expansion-error
dsl-validation-error
dsl-compilation-error
dsl-registration-error

definition-not-found
definition-version-conflict
definition-dependency-missing
definition-dependency-cycle
definition-incompatible

agent-definition-invalid
tool-definition-invalid
workflow-definition-invalid
policy-definition-invalid
memory-definition-invalid

runtime-activation-failed
live-update-conflict
live-update-rejected
```

### 19.2 Restarts

建议支持：

- `retry-expansion`
- `retry-compilation`
- `use-compatible-version`
- `skip-optional-dependency`
- `abort-definition`
- `restore-previous-version`
- `defer-activation`

### 19.3 Example

```lisp
(handler-bind
    ((definition-dependency-missing
       (lambda (condition)
         (declare (ignore condition))
         (invoke-restart 'abort-definition))))

  (activate-definition
    registry
    definition))
```

Restarts 允许调用方参与恢复，但不能绕过强制安全策略。

---

## 20. Live Programming and Dynamic Definition Updates

### 20.1 Goals

AILisp Harness 必须充分利用 Common Lisp 的动态编程能力。

开发者应能够：

- 在 REPL 中创建 Agent。
- 修改 Tool Handler。
- 更新 Workflow。
- 修改 Policy。
- 重新加载 Plugin。
- 查看 Definition。
- 执行单元测试。
- 创建新的 Agent Instance。
- 在不重启整个 Runtime 的情况下更新可更新组件。

### 20.2 Dynamic Definition API

```lisp
(define-agent research-agent
  ...)

(update-definition
  'research-agent
  new-definition)

(validate-definition
  'research-agent)

(activate-definition
  'research-agent)

(rollback-definition
  'research-agent
  :version "1.0.0")
```

### 20.3 Transactional Update

动态更新必须采用以下流程：

```text
Create New Definition
        |
Validate Syntax
        |
Compile New Version
        |
Resolve Dependencies
        |
Validate Security
        |
Prepare Runtime Resources
        |
Atomic Activation
        |
Retain Previous Version
        |
Rollback if Necessary
```

激活前不得破坏当前可用版本。

### 20.4 Run Snapshot

每个 Agent Run 必须绑定：

- Agent Definition ID。
- Agent Definition Version。
- Tool Definition Versions。
- Workflow Definition Version。
- Policy Version。
- Model Configuration Version。
- Memory Configuration Version。

Run 开始后，不得静默替换这些定义。

如果某项定义需要撤销使用权限，应通过 Runtime Cancellation、Security Revocation 或相应控制流程处理，而不是假设旧 Definition Snapshot 可以继续执行。

### 20.5 Safe Live Update

允许更新：

- 未运行的 Agent Definition。
- 未执行的 Workflow。
- 非安全敏感的 Prompt。
- Tool Description。
- 可兼容的 Model Configuration。
- 非安全敏感的 Memory Retrieval Configuration。

需要额外审批或禁止热更新的内容：

- Security Policy。
- Execution Profile。
- Capability Definition。
- Secret Provider。
- 运行中的外部执行环境。
- 不兼容的 Tool Schema。

### 20.6 Live Programming Isolation

REPL 本身具有执行任意 Common Lisp 代码的能力。

因此：

- 受信任的开发 REPL 可以具有较高权限。
- 生产 Runtime 不应默认开放不受限 REPL。
- 远程 REPL 必须经过身份验证和授权。
- 不可信用户代码不得在生产 Lisp Image 中执行。
- 不得将 Package Namespace 视为安全沙箱。

---

## 21. Definition Persistence

### 21.1 Source of Truth

Definition 的权威来源分为两类：

**Source-Controlled Definitions**

保存在 Git 仓库中的 Common Lisp 源文件。

**Runtime-Managed Definitions**

通过管理 API、REPL 或受控界面动态创建的 Definition。

两者都必须进入统一 Definition Registry。

### 21.2 Persistence Model

建议 PostgreSQL 保存：

```text
definitions
  id
  name
  kind
  package_name
  current_version
  status
  source_hash
  source_reference
  metadata
  created_at
  updated_at

definition_versions
  id
  definition_id
  version
  normalized_form
  compiled_artifact_reference
  source_hash
  dependencies
  validation_result
  created_at

definition_dependencies
  definition_id
  dependency_id
  version_constraint
  dependency_type

definition_activations
  id
  definition_id
  version
  runtime_id
  activated_at
  activated_by
  status
```

### 21.3 Source Persistence

系统可以保存：

- 原始 DSL Source。
- Normalized Definition。
- Source Hash。
- Compiled Artifact Reference。
- Definition Metadata。

不应仅依赖序列化 CLOS 对象作为长期持久化格式。

CLOS Instance Layout 可能随代码版本变化。

长期持久化应使用稳定的 Schema 和 DTO。

### 21.4 Reproducibility

Definition 应支持：

- Git Commit Reference。
- Source Hash。
- ASDF System Version。
- Plugin Version。
- Dependency Lock。
- Compiler Version。
- Definition Version。

目标是能够重建某次 Agent Run 使用的 Definition Environment。

---

## 22. DSL Validation and Type Checking

### 22.1 Validation Layers

分为四个层次：

1. Syntax Validation。
2. Structural Validation。
3. Dependency Validation。
4. Semantic Validation。

### 22.2 Syntax Validation

检查：

- DSL 语法结构。
- Keyword 是否合法。
- 必需字段是否存在。
- 重复声明。
- 非法参数。
- 错误的嵌套结构。

### 22.3 Structural Validation

检查：

- Definition Class 是否正确。
- Schema 是否有效。
- 引用是否符合预期类型。
- 参数类型是否满足约束。
- Workflow Step 是否完整。

### 22.4 Dependency Validation

检查：

- Definition 是否存在。
- Plugin 是否安装。
- 版本约束是否满足。
- 是否存在循环依赖。
- 所需 Capability 是否声明。

### 22.5 Semantic Validation

检查：

- Agent 是否具有所需 Model。
- Tool 是否具有 Input/Output Schema。
- Workflow 是否存在无效依赖。
- Policy 是否存在冲突。
- Memory Scope 是否有效。
- Execution Profile 是否满足策略要求。

### 22.6 Optional Type System

Common Lisp 本身支持类型声明。

Harness 可以在 DSL 层增加可选的 Schema Validation。

例如：

```lisp
(define-tool calculate
  (:input-schema
    (:object
      (:properties
        (:x (:integer :required t))
        (:y (:integer :required t)))))
  ...)
```

这不意味着必须开发一套完整静态类型系统。

初期采用 Runtime Schema Validation 即可。

---

## 23. Security Model

### 23.1 Trust Boundaries

必须区分：

- Trusted Source Code。
- Trusted Plugin。
- Trusted Runtime Definition。
- Untrusted User Input。
- Untrusted External Data。
- Untrusted Generated Code。

宏和 Common Lisp 代码本身具有任意执行能力。

因此，不能把 DSL Syntax Validation 当成执行沙箱。

### 23.2 Definition Authorization

以下操作需要授权：

- Definition Create。
- Definition Update。
- Definition Activate。
- Definition Disable。
- Definition Delete。
- Plugin Install。
- Policy Change。
- Execution Profile Change。
- Live Code Evaluation。

### 23.3 Code Loading

生产环境应：

- 使用受控 ASDF Systems。
- 固定依赖版本。
- 验证 Plugin Source。
- 记录 Definition Hash。
- 限制远程 Code Loading。
- 禁止不可信用户直接调用 `eval`。
- 禁止 Agent 直接修改核心 Runtime Package。

### 23.4 Agent-Generated Code

Agent 可以生成：

- DSL Source。
- Common Lisp Source。
- Tool Handler。
- Workflow Definition。
- Policy Proposal。

但生成的代码默认属于 Untrusted Code。

执行前必须经过：

1. Source Validation。
2. Static Review。
3. Authorization。
4. Compilation in an approved environment。
5. Runtime Activation Approval。

不可信代码的实际执行必须遵循 RFC-0006 的外部隔离原则。

---

## 24. Development Experience

### 24.1 REPL Commands

建议提供：

```lisp
(list-definitions)
(find-definition 'research-agent)
(describe-definition 'research-agent)

(inspect-definition 'research-agent)
(show-definition-source 'research-agent)
(show-definition-expansion 'research-agent)

(validate-definition 'research-agent)
(compile-definition 'research-agent)
(activate-definition 'research-agent)

(list-agent-instances)
(list-active-runs)

(reload-definition 'research-agent)
(rollback-definition 'research-agent)
```

### 24.2 Interactive Workflow

典型开发流程：

```text
1. Start Lisp Image
2. Load ASDF System
3. Start Development Runtime
4. Define Agent
5. Validate Agent
6. Instantiate Agent
7. Execute Test Run
8. Inspect Context
9. Inspect Tool Calls
10. Modify Definition
11. Reload Definition
12. Execute Regression Tests
```

### 24.3 Introspection

开发者必须能够查询：

- Agent 当前使用的 Definition Version。
- Agent 可用的 Tools。
- Agent 的 Memory Scope。
- Agent 的 Policy。
- Workflow Dependency Graph。
- Plugin Dependency Graph。
- Runtime Services。
- 当前 Definition 的 Source。
- 当前 Definition 的 Macro Expansion。

### 24.4 Documentation Generation

Definition Registry 可以生成：

- Agent Catalog。
- Tool Catalog。
- Workflow Graph。
- Policy Reference。
- Plugin Dependency Report。
- Memory Scope Report。
- Runtime Configuration Reference。

这些内容可以用于后续开发 Web UI 或管理界面。

---

## 25. Testing Strategy

### 25.1 Macro Tests

必须测试：

- Macro Expansion。
- Symbol Hygiene。
- Package Isolation。
- Invalid Syntax。
- Duplicate Definition。
- Nested DSL。
- Compile-Time Behavior。
- Load-Time Behavior。

### 25.2 Definition Tests

必须测试：

- Definition Construction。
- Versioning。
- Registry。
- Dependency Resolution。
- Circular Dependency。
- Validation Failure。
- Atomic Activation。
- Rollback。

### 25.3 Runtime Integration Tests

必须测试：

- Agent DSL 到 Agent Instance。
- Tool DSL 到 Tool Runtime。
- Workflow DSL 到 Orchestration Runtime。
- Policy DSL 到 Security Manager。
- Memory DSL 到 Memory System。
- Plugin DSL 到 Plugin Manager。
- Execution Profile DSL 到 Execution Service。

### 25.4 Live Programming Tests

必须测试：

- Definition Reload。
- Active Run Snapshot。
- New Version Activation。
- Existing Run Stability。
- Failed Update Rollback。
- Concurrent Definition Update。
- Registry Locking。
- Plugin Unload。

### 25.5 Security Tests

必须测试：

- Untrusted DSL Injection。
- Unauthorized Definition Activation。
- Agent-Generated Code Execution。
- Policy Weakening。
- Execution Profile Escalation。
- Unauthorized REPL Access。
- Package Namespace Collision。
- Malicious Plugin Loading。

### 25.6 Acceptance Criteria

RFC-0008 初始实现至少满足：

1. 可以使用 `define-agent` 创建 Agent Definition。
2. 可以使用 `define-tool` 创建 Tool Definition。
3. 可以使用 `define-workflow` 创建 Workflow Definition。
4. 可以使用 `define-policy` 创建 Policy Definition。
5. 可以使用 `define-plugin` 创建 Plugin Definition。
6. 可以使用 `define-memory-*` 创建 Memory Definition。
7. 可以使用 `define-execution-profile` 创建 Execution Profile。
8. 所有 Definition 都可以通过统一 Registry 查询。
9. 所有 Definition 都具有明确版本。
10. 宏展开结果可检查。
11. DSL 支持 Compile-Time Validation。
12. Definition 支持 Dependency Resolution。
13. Definition 支持 Runtime Activation。
14. Definition 更新支持原子切换。
15. Active Run 使用不可变 Definition Snapshot。
16. Definition 可以通过 REPL 检查和调试。
17. DSL 可以与 RFC-0001 至 RFC-0007 集成。
18. 不可信代码不能通过 DSL 绕过 RFC-0006。
19. Security Policy 和 Capability 不允许通过普通 DSL 更新绕过授权。
20. 可以回滚失败的 Definition 更新。

---

## 26. Common Lisp Implementation Strategy

### 26.1 Language Features

优先使用标准 Common Lisp：

| Feature | Purpose |
|---|---|
| DEFCLASS | Definition / Runtime Objects |
| DEFMETHOD | Runtime Behavior |
| DEFGENERIC | Extension Protocol |
| DEFMACRO | DSL |
| EVAL-WHEN | Compile-Time Integration |
| COMPILE-FILE | Source Compilation |
| LOAD | Runtime Loading |
| DEFSTRUCT | Lightweight DTO |
| CONDITIONS | Error Model |
| RESTARTS | Recovery |
| PACKAGES | Namespace |
| CLOS | Object Model |
| ASDF | System Management |
| REPL | Interactive Development |

### 26.2 SBCL-Specific Layer

可以使用 SBCL 特性增强：

- Threading。
- Compiler Diagnostics。
- Disassembler。
- Profiling。
- Debugger。
- Foreign Function Interface。
- Image Save/Restore。

但核心 DSL 应尽量使用标准 Common Lisp。

### 26.3 MOP Strategy

初始版本不应将 MOP 作为核心实现前提。

建议顺序：

1. Standard CLOS。
2. Generic Functions。
3. Macros。
4. Definition Registry。
5. Runtime Introspection。
6. Optional MOP Extensions。

这样可以避免过早绑定某一种 MOP 实现。

---

## 27. ASDF System Organization

建议系统拆分：

```text
ailisp-harness-dsl
ailisp-harness-dsl-core
ailisp-harness-dsl-parser
ailisp-harness-dsl-expander
ailisp-harness-dsl-validator
ailisp-harness-dsl-compiler
ailisp-harness-dsl-registry

ailisp-harness-dsl-agent
ailisp-harness-dsl-tool
ailisp-harness-dsl-workflow
ailisp-harness-dsl-policy
ailisp-harness-dsl-plugin
ailisp-harness-dsl-memory
ailisp-harness-dsl-execution
ailisp-harness-dsl-model
ailisp-harness-dsl-team
ailisp-harness-dsl-runtime

ailisp-harness-dsl-repl
ailisp-harness-dsl-introspection
ailisp-harness-dsl-documentation
ailisp-harness-dsl-tests
```

### 27.1 Dependency Direction

```text
ailisp-harness-dsl-core
       |
       +-- expander
       |
       +-- validator
       |
       +-- compiler
       |
       +-- registry
              |
              +-- agent DSL
              +-- tool DSL
              +-- workflow DSL
              +-- policy DSL
              +-- plugin DSL
              +-- memory DSL
              +-- execution DSL
              +-- model DSL
              +-- team DSL
              +-- runtime DSL
```

DSL Core 不得反向依赖所有 Runtime 实现。

具体 DSL Package 可以依赖对应的 Definition Protocol。

---

## 28. Recommended Initial API Surface

初始版本应避免一次实现全部宏。

建议先提供：

### Core Definition API

```lisp
make-definition
register-definition
find-definition
validate-definition
compile-definition
activate-definition
deactivate-definition
rollback-definition
list-definitions
```

### Core DSL

```lisp
define-agent
define-tool
define-workflow
define-policy
define-plugin
```

### Memory DSL

```lisp
define-memory-scope
define-memory-policy
define-memory-processor
define-memory-retrieval
define-memory-consolidation
```

### Execution DSL

```lisp
define-execution-profile
```

### Model and Team DSL

```lisp
define-model
define-team
```

### Developer APIs

```lisp
macroexpand-definition
show-definition-expansion
inspect-definition
describe-definition
show-definition-source
```

---

## 29. Implementation Roadmap

### Phase 1: Definition Core

实现：

- Definition Class。
- Definition Registry。
- Definition Versioning。
- Definition Validation。
- Definition Lifecycle。
- Dependency Resolution。

目标：建立统一定义对象模型。

### Phase 2: Basic Macro DSL

实现：

- `define-agent`
- `define-tool`
- `define-policy`
- `define-plugin`

目标：核心 Harness 组件能够通过 Lisp DSL 声明。

### Phase 3: Workflow and Memory DSL

实现：

- `define-workflow`
- `define-memory-scope`
- `define-memory-policy`
- `define-memory-processor`
- `define-memory-retrieval`
- `define-memory-consolidation`

目标：统一 Agent 编排和知识管理声明方式。

### Phase 4: Execution and Model DSL

实现：

- `define-execution-profile`
- `define-model`
- Schema Validation。
- Dependency Constraints。

目标：统一模型和外部执行配置。

### Phase 5: Multi-Agent and Runtime DSL

实现：

- `define-team`
- `define-runtime`
- Coordination Strategy。
- Runtime Configuration。
- Cross-Definition Validation。

目标：声明完整的多 Agent Runtime。

### Phase 6: Live Programming

实现：

- REPL Commands。
- Definition Introspection。
- Dynamic Reload。
- Atomic Activation。
- Rollback。
- Source Mapping。
- Development Tooling。

目标：形成 Lisp-native Interactive Agent Development Environment。

### Phase 7: Advanced MOP Integration

实现：

- Dynamic Class Generation。
- Advanced Introspection。
- Optional Method Combination。
- Runtime Extension Protocol。
- Plugin Method Management。

目标：进一步增强系统的可扩展性。

---

## 30. Final Design Principles

RFC-0008 最终确定：

1. Common Lisp 是 AILisp Harness 的主要编程语言，不是仅用于编写 Agent Prompt 的外围语言。
2. Agent、Tool、Workflow、Policy、Plugin、Memory 和 Execution Profile 都是 Lisp 一等定义对象。
3. Macro DSL 负责声明和生成结构。
4. CLOS 负责运行时对象模型。
5. Generic Functions 负责扩展协议。
6. Conditions 和 Restarts 负责错误处理与恢复。
7. ASDF 负责系统依赖和模块加载。
8. Definition Registry 负责定义注册、版本和生命周期。
9. DSL 必须可以展开为普通 Common Lisp 代码。
10. Macro Expansion、Compile Time、Load Time 和 Runtime 必须明确分离。
11. Definition 必须支持版本管理和依赖验证。
12. Agent Run 必须绑定不可变 Definition Snapshot。
13. Live Programming 必须支持验证、原子激活和回滚。
14. MOP 是可选增强能力，不应成为初始版本的强制依赖。
15. DSL 不能绕过 RFC-0006 Security Manager。
16. 不可信代码不能在 Lisp Image 中获得默认执行权限。
17. Runtime、Agent、Memory 和 Execution 的具体行为仍由各自 RFC 定义。
18. 开发者必须能够通过 REPL 检查、调试和修改 Harness。

**最终架构定位：AILisp Harness 不只是一个使用 Common Lisp 编写的 Agent Framework，而是一个以 Common Lisp 为原生控制语言、以 CLOS 为运行时对象系统、以宏为声明式编程接口、以 REPL 为交互式开发环境的 Lisp-native Agent Runtime。**

---

## 31. Future RFC Candidates

RFC-0008 完成后，建议后续设计：

### RFC-0009: Persistence, Event Sourcing and Runtime Recovery

定义：

- PostgreSQL Persistence。
- Event Log。
- Event Sourcing。
- Transactional Outbox。
- Agent Run Recovery。
- Checkpoint。
- Runtime Crash Recovery。
- Definition Snapshot Persistence。
- Idempotency。
- Distributed State Reconciliation。

### RFC-0010: Lisp Image, Live Programming and Development Environment

定义：

- Long-running Lisp Image。
- Runtime Introspection。
- Hot Reload。
- Live Object Migration。
- Interactive Debugging。
- Remote REPL。
- Image Snapshot。
- Development Console。
- Production Image Management。

### RFC-0011: Agent Observability and Evaluation

定义：

- Agent Trace。
- Model / Tool / Workflow Trace。
- Evaluation Framework。
- Regression Testing。
- Agent Quality Metrics。
- Memory Retrieval Evaluation。
- Cost and Latency Analysis。
- Runtime Diagnostics。

这些 RFC 应继续沿用本文的 Definition Model 和 Lisp-native Programming Model。