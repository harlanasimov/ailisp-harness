# RFC-0016：Agent Skills, Tool Discovery and Capability Marketplace

- **Status**: Draft
- **Version**: 0.1.0
- **Created**: 2026-12-22
- **Category**: Skills / Tools / Discovery / Capability Management / Marketplace
- **Target Language**: Common Lisp
- **Primary Runtime**: SBCL
- **Object Model**: CLOS
- **Architecture**: Modular Monolith
- **Persistence**: PostgreSQL
- **Dependencies**: RFC-0001 ～ RFC-0015

---

# 1. 摘要（Abstract）

本文定义 AILisp Harness 的 Agent Skills、Tool Discovery 和 Capability Marketplace 架构。

随着 Agent Runtime、Multi-Agent Orchestration 和 Durable Workflow 的建立，系统需要一种标准化机制，使 Agent 能够发现、理解、选择、组合和使用可复用的能力。

这些能力包括：

- Tools：可执行的操作接口。
- Skills：描述如何完成一类任务的可复用知识和操作规范。
- Capability：主体被允许执行的操作范围。
- Skill Packages：可安装、可版本化、可分发的 Skill 软件包。
- Tool Providers：提供 Tool 实现的本地模块、插件或远程服务。
- Capability Bundles：经过组合和验证的能力集合。
- Marketplace：能力的发现、发布、安装、更新和分发机制。

本 RFC 建立统一的能力管理体系，解决以下问题：

1. 如何定义和组织 Agent Skills？
2. 如何统一发现本地、插件和远程 Tools？
3. 如何让 Agent 根据任务上下文动态选择合适的 Skill 和 Tool？
4. 如何组合多个 Skill、Tool 和 Workflow，形成可复用能力？
5. 如何管理 Skill 和 Tool 的版本、依赖与兼容性？
6. 如何防止 Skill、Tool 和 Capability 被错误授权或越权使用？
7. 如何分发、安装、更新和撤销能力包？
8. 如何验证第三方 Skill 和 Tool 的质量、安全性及可信度？
9. 如何将能力管理集成到 Agent Runtime、Workflow Engine 和 Developer Workbench？

本 RFC 的核心设计原则：

> Skill 描述如何完成任务，Tool 提供可调用的操作，Capability 决定允许执行什么，Workflow 负责组织执行过程，Marketplace 负责能力的发现和分发。

这五个概念必须保持明确边界。

本 RFC 不将 Skill 等同于 Tool，不将 Tool Availability 等同于 Execution Authorization，也不将 Marketplace 中的能力发布等同于系统对该能力的安全背书。

---

# 2. 动机与问题定义（Motivation）

## 2.1 当前 Agent 能力管理的问题

常见 Agent 系统通常将能力组织为：

```text
Agent
  |
  +-- System Prompt
  |
  +-- Tool Definitions
  |
  +-- Function Calling
  |
  +-- External APIs
```

这种模式适合简单 Agent，但随着能力数量增加，会出现几个问题。

### 问题一：能力与 Agent 强绑定

不同 Agent 可能重复实现相似能力：

- Web Research。
- Code Review。
- Document Analysis。
- Database Query。
- Financial Analysis。
- Software Development。

如果每个 Agent 都独立维护 Prompt 和 Tool 配置，能力很难复用和统一升级。

### 问题二：Tool 与 Skill 混淆

Tool 只提供操作接口，通常无法完整描述：

- 何时应该使用它。
- 应该如何使用。
- 使用前需要什么上下文。
- 如何判断执行结果是否正确。
- 失败后应该如何恢复。
- 是否需要人工审批。

这些信息属于 Skill 或 Workflow，而不是 Tool 本身。

### 问题三：Tool Discovery 缺少统一机制

工具可能来自：

- Lisp 本地函数。
- Plugin。
- MCP Server。
- Remote Worker。
- HTTP API。
- Browser Automation。
- 用户安装的扩展包。

Agent 需要统一发现这些工具，但不能因为工具被发现就直接获得执行权限。

### 问题四：能力组合缺少标准模型

一个完整能力通常由多个部分组成：

```text
Technology Research Skill
    |
    +-- Web Search Tool
    |
    +-- Document Retrieval Tool
    |
    +-- Source Verification Tool
    |
    +-- Analysis Workflow
    |
    +-- Memory Retrieval
    |
    +-- Report Generation Skill
```

需要统一的组合、依赖、版本和兼容性管理。

### 问题五：能力分发缺少生命周期管理

第三方能力包需要：

- Manifest。
- Version。
- Dependency。
- Signature。
- Integrity Verification。
- Permission Declaration。
- Installation。
- Update。
- Uninstall。
- Revocation。

这些能力不能只依赖 ASDF 或手工复制 Lisp 文件完成。

---

# 3. 设计目标与非目标（Goals and Non-goals）

## 3.1 Goals

RFC-0016 必须实现：

1. 统一 Skill Definition Model。
2. 统一 Tool Definition Model。
3. 统一 Tool Discovery Protocol。
4. 统一 Capability Model Integration。
5. Skill 和 Tool 的版本管理。
6. Skill Dependency Resolution。
7. Tool Provider Discovery。
8. Dynamic Capability Selection。
9. Skill Composition。
10. Capability Bundle。
11. Marketplace Package Format。
12. Package Installation and Update。
13. Signature and Integrity Verification。
14. Permission Declaration and Validation。
15. Capability Revocation。
16. Skill Evaluation and Quality Metadata。
17. Agent Runtime Integration。
18. Workflow Integration。
19. Developer Workbench Integration。
20. Common Lisp-native DSL。

## 3.2 Non-goals

本 RFC 不负责：

- 替代 RFC-0006 的 Security Manager。
- 替代 RFC-0004 的 Plugin Lifecycle。
- 替代 RFC-0008 的 Definition Registry。
- 替代 RFC-0015 的 Workflow Engine。
- 替代 RFC-0003 的 Agent Runtime。
- 提供完整的代码沙箱。
- 保证第三方 Skill 的内容绝对可信。
- 保证 Tool Provider 永远在线。
- 将所有 Skill 都实现为可执行 Lisp Code。
- 强制所有 Skill 通过公共 Marketplace 发布。
- 将 Marketplace Rating 当作安全认证。
- 自动授予安装包声明的全部权限。

---

# 4. 核心概念与职责边界（Core Concepts）

## 4.1 Skill

Skill 是可复用的任务执行知识和行为规范。

Skill 描述 Agent 如何完成某类任务。

典型内容：

- Skill Name。
- Description。
- Instructions。
- Task Preconditions。
- Required Context。
- Recommended Tools。
- Workflow References。
- Input Schema。
- Output Schema。
- Examples。
- Constraints。
- Quality Criteria。
- Failure Handling。
- Security Requirements。

例如：

```text
Skill: Web Research

Purpose:
  Research a technical topic using reliable sources.

Instructions:
  1. Understand the research question.
  2. Search authoritative sources.
  3. Collect relevant documents.
  4. Verify important claims.
  5. Identify conflicting evidence.
  6. Produce a structured report.

Tools:
  - web-search
  - document-fetch
  - source-verification

Output:
  - research-report
  - source-list
  - confidence-assessment
```

Skill 本身不必拥有可执行代码。

它可以只是结构化指令和知识，也可以引用 Tool、Workflow 或其他 Skill。

## 4.2 Tool

Tool 是一个可以通过标准接口调用的操作单元。

例如：

- `web-search`
- `read-file`
- `execute-python`
- `query-database`
- `send-email`
- `create-issue`
- `browser-navigate`

Tool 必须具有明确的：

- Name。
- Input Schema。
- Output Schema。
- Provider。
- Execution Contract。
- Side-effect Classification。
- Authorization Requirements。
- Timeout。
- Idempotency Semantics。
- Error Model。

Tool 是操作接口，不负责描述完整任务策略。

## 4.3 Capability

Capability 表示某个 Principal 被允许执行的操作范围。

例如：

```text
Capability:
  Resource: workspace/project-a
  Actions:
    - read
    - write
  Constraints:
    - path-prefix: /reports
    - expires-at: ...
```

Capability 必须遵循 RFC-0006。

Skill 和 Tool 可以声明所需权限，但不得自行授予权限。

## 4.4 Tool Provider

Tool Provider 是实际提供 Tool 实现的主体。

例如：

- Native Lisp Provider。
- Plugin Provider。
- MCP Provider。
- HTTP Provider。
- Remote Worker Provider。
- Browser Provider。

Tool Definition 与 Tool Provider 必须分离。

同一个 Tool Contract 可以有多个 Provider 实现。

## 4.5 Skill Package

Skill Package 是可以独立安装、升级和分发的能力包。

一个 Skill Package 可以包含：

- 一个或多个 Skill。
- Tool Definitions。
- Workflow Definitions。
- Policy Declarations。
- Resource Requirements。
- Documentation。
- Examples。
- Test Suites。
- Evaluation Datasets。
- Optional Code Artifacts。

Skill Package 不等于 Plugin Package。

Skill Package 是能力分发单元；Plugin Package 是运行时扩展和组件生命周期管理单元。

Skill Package 可以依赖一个或多个 Plugin Package。

## 4.6 Capability Bundle

Capability Bundle 是经过声明和验证的能力组合。

例如：

```text
Software Engineering Bundle
    |
    +-- Code Research Skill
    |
    +-- Repository Analysis Skill
    |
    +-- Code Review Skill
    |
    +-- Git Tools
    |
    +-- Test Execution Tools
    |
    +-- Software Development Workflow
```

Capability Bundle 可以作为：

- Agent Capability Profile。
- Team Capability Profile。
- Workflow Capability Profile。
- Marketplace Distribution Unit。

Capability Bundle 只是能力集合，不代表其中所有能力都自动获得执行权限。

## 4.7 Marketplace

Marketplace 是 Skill、Tool Package 和 Capability Bundle 的发现与分发服务。

Marketplace 负责：

- Catalog。
- Search。
- Metadata。
- Version。
- Dependency Information。
- Publisher Identity。
- Signature Information。
- Compatibility Information。
- Quality Metadata。
- Package Distribution。
- Revocation Information。

Marketplace 不负责：

- 替代 Security Manager。
- 替代 Runtime Authorization。
- 保证所有发布者可信。
- 直接执行 Skill。
- 自动授予 Capability。

---

# 5. 架构总览（Architecture）

## 5.1 Architecture Overview

```text
+-------------------------------------------------------------+
|                 Capability Marketplace                      |
|                                                             |
|  Catalog      Search       Package Registry                 |
|  Publisher    Versioning   Signature Verification           |
|  Ratings      Provenance   Revocation Registry              |
+-------------------------------------------------------------+
|                 Package Management                          |
|                                                             |
|  Installer    Dependency Resolver    Update Manager         |
|  Validator    Integrity Checker      Uninstaller            |
+-------------------------------------------------------------+
|                 Capability Management                       |
|                                                             |
|  Skill Registry       Tool Registry                         |
|  Capability Registry  Bundle Registry                       |
|  Provider Registry    Discovery Index                        |
+-------------------------------------------------------------+
|                 Discovery and Selection                     |
|                                                             |
|  Skill Discovery      Tool Discovery                         |
|  Semantic Search      Contextual Ranking                     |
|  Compatibility Check  Capability Filtering                   |
+-------------------------------------------------------------+
|                 Composition Layer                           |
|                                                             |
|  Skill Composer       Tool Binding                           |
|  Workflow Binding     Capability Bundle Builder             |
+-------------------------------------------------------------+
|                 Agent Integration                            |
|                                                             |
|  Agent Runtime        Workflow Engine                       |
|  Multi-Agent          Model Gateway                          |
|  Memory               Tool Runtime                           |
+-------------------------------------------------------------+
|                 Security and Execution                       |
|                                                             |
|  Security Manager     Execution Service                     |
|  Capability Validation  Audit                               |
+-------------------------------------------------------------+
```

## 5.2 Architectural Layers

| Layer | Responsibility |
|---|---|
| Marketplace | 远程能力目录和分发 |
| Package Manager | 安装、升级、卸载和依赖解析 |
| Definition Registry | Skill/Tool/Bundle Definition 管理 |
| Discovery Engine | 根据任务发现候选能力 |
| Selection Engine | 排序、过滤和选择能力 |
| Composition Engine | 组合 Skill、Tool 和 Workflow |
| Capability Manager | 权限声明、绑定和验证 |
| Agent Adapter | 将能力暴露给 Agent |
| Security Manager | 最终授权 |
| Execution Service | 具体操作执行 |

## 5.3 本地优先

初始实现应采用 Local-first 架构：

- Skill Registry 位于本地 Runtime。
- Tool Registry 位于本地 Runtime。
- Capability Registry 位于本地 Runtime。
- Marketplace 使用可选远程服务。
- 已安装 Skill 不依赖 Marketplace 在线才能使用。
- 本地能力可以不发布到 Marketplace。

Marketplace 是能力分发入口，不是每次执行的必要依赖。

---

# 6. Skill Definition Model

## 6.1 Skill Definition

```lisp
(defclass skill-definition ()
  ((id
    :initarg :id
    :reader skill-id)

   (name
    :initarg :name
    :reader skill-name)

   (version
    :initarg :version
    :reader skill-version)

   (description
    :initarg :description
    :reader skill-description)

   (instructions
    :initarg :instructions
    :reader skill-instructions)

   (input-schema
    :initarg :input-schema
    :reader skill-input-schema)

   (output-schema
    :initarg :output-schema
    :reader skill-output-schema)

   (tool-references
    :initarg :tool-references
    :reader skill-tool-references)

   (workflow-references
    :initarg :workflow-references
    :reader skill-workflow-references)

   (dependencies
    :initarg :dependencies
    :reader skill-dependencies)

   (requirements
    :initarg :requirements
    :reader skill-requirements)

   (constraints
    :initarg :constraints
    :reader skill-constraints)

   (quality-criteria
    :initarg :quality-criteria
    :reader skill-quality-criteria)

   (metadata
    :initarg :metadata
    :reader skill-metadata)))
```

Skill Definition 应遵循 RFC-0008 的 Definition Model 和 Versioning。

## 6.2 Skill Metadata

每个 Skill SHOULD 声明：

```yaml
name: web-research
version: 1.2.0
description: Research topics using verifiable sources

category:
  - research
  - information-retrieval

tags:
  - web
  - source-verification
  - technical-research

inputs:
  topic:
    type: string
    required: true

outputs:
  report:
    type: artifact-reference

tools:
  - web-search
  - document-fetch

workflows:
  - research-and-verify

requirements:
  runtime: ">=0.1.0"

security:
  network-access: required
  filesystem-access: none

quality:
  test-suite: web-research-tests
```

此 YAML 仅表示逻辑结构。正式 Package Manifest 必须使用 RFC-0016 定义的规范化数据模型。

## 6.3 Skill Categories

建议使用多层分类：

| Category | Examples |
|---|---|
| Research | Web Research、Technical Research |
| Software Engineering | Coding、Debugging、Code Review |
| Data | Data Analysis、ETL、Visualization |
| Knowledge | Summarization、Knowledge Extraction |
| Productivity | Document、Email、Task Management |
| Finance | Market Research、Financial Analysis |
| Security | Security Review、Threat Analysis |
| Operations | Deployment、Monitoring、Incident Response |
| Communication | Translation、Writing、Presentation |
| Workflow | Planning、Coordination、Project Management |

Category 用于检索和组织，不构成权限分类。

## 6.4 Skill Types

建议支持：

### Instruction Skill

以结构化指令和知识为主。

不需要独立可执行代码。

### Tool-assisted Skill

通过 Tool 完成具体操作。

### Workflow-backed Skill

引用一个或多个 RFC-0015 Workflow。

### Composite Skill

组合其他 Skill、Tool 和 Workflow。

### Executable Skill

包含可执行代码或外部程序。

Executable Skill 必须遵循 RFC-0006 的隔离和执行要求。

### Adaptive Skill

允许在受控范围内根据任务结果调整执行策略。

Adaptive Skill 不能修改自身的安全边界，也不能绕过 Definition Versioning。

---

# 7. Skill Lifecycle

## 7.1 Skill Definition Lifecycle

```text
DRAFT
  |
  v
VALIDATING
  |
  v
VALIDATED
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
  +----> REVOKED
  |
  +----> RETIRED
```

异常状态：

- `VALIDATION_FAILED`
- `REGISTRATION_FAILED`

## 7.2 Lifecycle Rules

- `DRAFT`：尚未验证。
- `VALIDATING`：执行 Schema、Dependency 和 Policy Validation。
- `VALIDATED`：结构和依赖验证通过。
- `REGISTERED`：已注册到本地 Registry。
- `ACTIVE`：允许被 Discovery Engine 选择。
- `DEPRECATED`：不建议新任务使用。
- `DISABLED`：管理员主动禁用。
- `REVOKED`：因安全或信任原因撤销。
- `RETIRED`：停止维护，不再使用。

`REVOKED` 必须具有明确原因和审计记录。

已启动的 Workflow 是否继续执行，必须根据撤销原因和安全策略决定。

安全撤销可以要求立即停止相关执行。

## 7.3 Skill Versioning

Skill 使用 Semantic Versioning：

```text
MAJOR.MINOR.PATCH
```

规则：

- MAJOR：不兼容接口、行为或权限变化。
- MINOR：向后兼容的功能扩展。
- PATCH：向后兼容的错误修复或内容修正。

每个已发布版本必须不可变。

Skill Definition 更新必须生成新版本。

正在执行的 Agent Run 和 Workflow 必须绑定确定的 Skill Version，不能因为本地更新而自动改变执行语义。

---

# 8. Tool Definition Model

## 8.1 Tool Definition

```lisp
(defclass tool-definition ()
  ((id
    :initarg :id
    :reader tool-id)

   (name
    :initarg :name
    :reader tool-name)

   (version
    :initarg :version
    :reader tool-version)

   (description
    :initarg :description
    :reader tool-description)

   (input-schema
    :initarg :input-schema
    :reader tool-input-schema)

   (output-schema
    :initarg :output-schema
    :reader tool-output-schema)

   (provider-id
    :initarg :provider-id
    :reader tool-provider-id)

   (operation
    :initarg :operation
    :reader tool-operation)

   (side-effect-class
    :initarg :side-effect-class
    :reader tool-side-effect-class)

   (idempotency
    :initarg :idempotency
    :reader tool-idempotency)

   (timeout
    :initarg :timeout
    :reader tool-timeout)

   (required-capabilities
    :initarg :required-capabilities
    :reader tool-required-capabilities)

   (security-profile
    :initarg :security-profile
    :reader tool-security-profile)

   (metadata
    :initarg :metadata
    :reader tool-metadata)))
```

## 8.2 Tool Contract

每个 Tool 必须定义：

- Stable Tool ID。
- Version。
- Input Schema。
- Output Schema。
- Provider Reference。
- Operation Contract。
- Error Contract。
- Timeout。
- Side-effect Classification。
- Idempotency Semantics。
- Authorization Requirements。

## 8.3 Side-effect Classification

建议：

| Classification | Description |
|---|---|
| `:read-only` | 不修改外部状态 |
| `:local-write` | 修改本地工作区 |
| `:external-write` | 修改外部系统 |
| `:financial` | 具有资金或金融影响 |
| `:destructive` | 可能造成不可逆数据损失 |
| `:administrative` | 修改系统或账户管理状态 |

分类是风险元数据，不替代 RFC-0006 的 Policy Evaluation。

## 8.4 Idempotency Classification

支持：

- `:idempotent`
- `:idempotency-key-supported`
- `:non-idempotent`
- `:unknown`

` :unknown` 的 Tool 不得被 Workflow Engine 当作可安全重试的操作。

## 8.5 Tool Provider Model

```lisp
(defclass tool-provider ()
  ((id
    :initarg :id
    :reader provider-id)

   (name
    :initarg :name
    :reader provider-name)

   (provider-type
    :initarg :provider-type
    :reader provider-type)

   (status
    :initarg :status
    :accessor provider-status)

   (capabilities
    :initarg :capabilities
    :reader provider-capabilities)

   (configuration
    :initarg :configuration
    :reader provider-configuration)

   (metadata
    :initarg :metadata
    :reader provider-metadata)))
```

Provider Type：

- `:native`
- `:plugin`
- `:mcp`
- `:http`
- `:remote-worker`
- `:browser`
- `:external-service`

---

# 9. Tool Discovery Architecture

## 9.1 Discovery Goals

Tool Discovery 需要回答：

1. 当前有哪些可用 Tool？
2. 哪些 Tool 可以完成当前任务？
3. Tool 的输入和输出是什么？
4. Tool 来自哪个 Provider？
5. Tool 是否健康？
6. Tool 是否与当前 Runtime 兼容？
7. Tool 需要什么 Capability？
8. 当前 Agent 是否有权调用？
9. 是否存在更合适的替代 Tool？

## 9.2 Discovery Sources

支持多个发现来源：

| Source | Description |
|---|---|
| Native Registry | 本地 Lisp Tool |
| Plugin Registry | RFC-0004 Plugin |
| MCP Registry | MCP Server Tool |
| Remote Worker Registry | RFC-0012 Worker |
| HTTP Catalog | 外部 API Catalog |
| Marketplace | 已发布 Tool Package |
| User Workspace | 用户私有 Tool |
| Runtime Built-ins | 系统内置 Tool |

所有来源最终必须规范化为统一 Tool Definition。

## 9.3 Discovery Pipeline

```text
Discovery Request
      |
      v
Collect Candidate Tools
      |
      v
Normalize Tool Definitions
      |
      v
Filter by Task Compatibility
      |
      v
Filter by Runtime Compatibility
      |
      v
Filter by Availability
      |
      v
Filter by Capability Constraints
      |
      v
Rank Candidates
      |
      v
Return Discovery Results
      |
      v
Security Authorization at Invocation
```

重要规则：

**Discovery 只表示发现候选能力，不表示已经获得执行授权。**

## 9.4 Discovery Request

```lisp
(defclass tool-discovery-request ()
  ((query
    :initarg :query
    :reader discovery-query)

   (task-context
    :initarg :task-context
    :reader discovery-task-context)

   (required-input-schema
    :initarg :required-input-schema
    :reader discovery-input-schema)

   (required-output-schema
    :initarg :required-output-schema
    :reader discovery-output-schema)

   (constraints
    :initarg :constraints
    :reader discovery-constraints)

   (provider-filter
    :initarg :provider-filter
    :reader discovery-provider-filter)

   (limit
    :initarg :limit
    :reader discovery-limit)))
```

## 9.5 Discovery Result

```lisp
(defclass tool-discovery-result ()
  ((tool-definition
    :initarg :tool-definition
    :reader discovered-tool)

   (provider
    :initarg :provider
    :reader discovered-provider)

   (relevance-score
    :initarg :relevance-score
    :reader discovery-relevance)

   (compatibility
    :initarg :compatibility
    :reader discovery-compatibility)

   (availability
    :initarg :availability
    :reader discovery-availability)

   (permission-requirements
    :initarg :permission-requirements
    :reader discovery-permission-requirements)

   (warnings
    :initarg :warnings
    :reader discovery-warnings)))
```

Discovery Result 不得将 `permission-requirements` 解释为已授权 Capability。

## 9.6 Discovery APIs

```lisp
(defgeneric discover-tools
    (registry request))

(defgeneric discover-skills
    (registry request))

(defgeneric discover-providers
    (registry request))

(defgeneric normalize-tool-definition
    (provider external-definition))

(defgeneric inspect-tool-provider
    (provider))

(defgeneric check-tool-availability
    (provider tool))

(defgeneric rank-discovery-results
    (engine request candidates))
```

---

# 10. Skill Discovery and Selection

## 10.1 Skill Discovery

Skill Discovery 根据任务目标、上下文和约束查找候选 Skill。

例如：

```text
Task:
  Analyze a technical architecture and produce a report.

Candidate Skills:
  - technical-research
  - architecture-analysis
  - source-verification
  - technical-writing
```

## 10.2 Discovery Methods

支持：

### Metadata Search

基于名称、描述、分类、标签和依赖搜索。

### Lexical Search

基于全文检索、关键词和倒排索引。

### Semantic Search

使用 Embedding 检索语义相关 Skill。

### Hybrid Search

结合 Metadata、Lexical 和 Semantic Retrieval。

### Contextual Search

根据 Agent Role、Workflow Step、Task Context 和历史执行效果过滤候选 Skill。

语义检索和混合检索可以使用 RFC-0007 的 Memory Retrieval 基础设施，但 Skill Registry 必须保持独立的权威数据模型。

## 10.3 Skill Selection

Skill Selection 不应只依赖模型的主观判断。

建议使用以下维度：

| Dimension | Description |
|---|---|
| Task Relevance | 与当前任务的相关程度 |
| Functional Coverage | 是否覆盖目标任务 |
| Runtime Compatibility | 与当前 Runtime 的兼容性 |
| Dependency Availability | 依赖是否满足 |
| Tool Availability | 所需 Tool 是否可用 |
| Quality Evidence | 测试和评估结果 |
| Trust Level | Publisher 和 Package 信任状态 |
| Cost | 执行成本 |
| Latency | 预计延迟 |
| Capability Fit | 所需权限是否在允许范围内 |

## 10.4 Selection Policy

Selection Engine 可以生成候选能力排序。

但最终选择必须满足：

- Skill Active。
- Definition Version 有效。
- Dependencies Resolved。
- Runtime Compatible。
- Required Tool 可用。
- Capability Requirements 可满足。
- Security Policy 不拒绝。

如果没有符合条件的能力，应返回明确的 `:no-compatible-capability`，不能为了完成任务自动选择权限更宽的替代 Tool。

## 10.5 Selection API

```lisp
(defgeneric select-skills
    (selector task-context candidates))

(defgeneric evaluate-skill-fit
    (selector skill task-context))

(defgeneric validate-skill-compatibility
    (validator skill runtime-context))

(defgeneric resolve-skill-requirements
    (resolver skill context))
```

---

# 11. Skill Composition and Capability Graph

## 11.1 Composition Model

复杂能力可以由多个 Skill、Tool、Workflow 和 Capability Reference 组成。

```text
Software Research Capability
    |
    +-- Research Skill
    |      |
    |      +-- Web Search Tool
    |      +-- Document Fetch Tool
    |
    +-- Verification Skill
    |      |
    |      +-- Source Verification Tool
    |
    +-- Analysis Workflow
    |
    +-- Reporting Skill
```

Composition Engine 负责：

- 解析依赖。
- 检查版本约束。
- 检查循环引用。
- 检查接口兼容性。
- 检查权限需求。
- 构建能力依赖图。
- 生成可执行 Capability Profile。

## 11.2 Capability Bundle

```lisp
(defclass capability-bundle ()
  ((id
    :initarg :id
    :reader bundle-id)

   (name
    :initarg :name
    :reader bundle-name)

   (version
    :initarg :version
    :reader bundle-version)

   (skills
    :initarg :skills
    :reader bundle-skills)

   (tools
    :initarg :tools
    :reader bundle-tools)

   (workflows
    :initarg :workflows
    :reader bundle-workflows)

   (dependencies
    :initarg :dependencies
    :reader bundle-dependencies)

   (capability-requirements
    :initarg :capability-requirements
    :reader bundle-capability-requirements)

   (constraints
    :initarg :constraints
    :reader bundle-constraints)

   (metadata
    :initarg :metadata
    :reader bundle-metadata)))
```

## 11.3 Composition Rules

组合时必须验证：

1. Skill Dependencies 是否满足。
2. Tool Contracts 是否兼容。
3. Workflow Input/Output 是否匹配。
4. Definition Version 是否固定。
5. 是否存在循环依赖。
6. 是否存在重复或冲突 Tool。
7. Capability Requirements 是否可满足。
8. 是否存在权限扩大。
9. 是否存在不兼容的 Runtime 要求。
10. 是否存在不可接受的安全风险。

## 11.4 Capability Graph

建议采用有向图表达能力依赖关系。

节点：

- Skill。
- Tool。
- Workflow。
- Plugin。
- Provider。
- Capability Requirement。
- External Service。

边：

- `:depends-on`
- `:uses-tool`
- `:invokes-workflow`
- `:provided-by`
- `:requires-capability`
- `:compatible-with`
- `:replaces`
- `:conflicts-with`

示例：

```text
technical-research
       |
       +---- uses-tool ----> web-search
       |
       +---- uses-tool ----> document-fetch
       |
       +---- depends-on ---> source-verification
       |
       +---- invokes ------> research-workflow
```

Capability Graph 是依赖和关系模型，不应替代 RFC-0007 的通用 Knowledge Graph。

## 11.5 Composition Output

Composition Engine 输出：

- Resolved Bundle。
- Immutable Dependency Lock。
- Tool Binding Plan。
- Workflow References。
- Capability Requirement Set。
- Security Assessment。
- Compatibility Report。

组合结果必须保存版本和内容 Hash。

---

# 12. Capability and Permission Integration

## 12.1 核心原则

本 RFC 不创建第二套授权系统。

RFC-0006 是唯一安全授权规范。

Skill、Tool 和 Bundle 只能声明权限需求，不能自行创建授权。

## 12.2 Permission Declaration

每个 Tool 必须声明所需的操作范围。

例如：

```lisp
(define-tool read-project-file
  (:input read-file-schema)

  (:capabilities
   (:resource workspace/project-a)
   (:actions :read)
   (:constraints
    (:path-prefix "/src"))))
```

该声明仅表示 Tool 的最低权限需求，不代表 Runtime 已授予这些权限。

## 12.3 Capability Requirement

```lisp
(defclass capability-requirement ()
  ((resource
    :initarg :resource
    :reader requirement-resource)

   (actions
    :initarg :actions
    :reader requirement-actions)

   (constraints
    :initarg :constraints
    :reader requirement-constraints)

   (risk-level
    :initarg :risk-level
    :reader requirement-risk-level)

   (required
    :initarg :required
    :reader requirement-required)))
```

## 12.4 Capability Resolution

Capability Resolution 负责比较：

- 当前 Principal 的 Capability。
- Skill Requirements。
- Tool Requirements。
- Workflow Requirements。
- Execution Profile。
- Runtime Policy。

Resolution 只提供可行性分析。

最终授权仍由 Security Manager 决定。

## 12.5 Least Privilege

能力组合不能简单地合并所有权限。

例如：

```text
Skill A:
  Read /workspace/project-a

Skill B:
  Write /workspace/project-a/reports

Bundle:
  Allowed Scope = Explicitly Delegated Scope
```

Bundle 不得自动将所有成员的权限合并为一个更宽泛的 Capability。

执行时应根据具体 Step 和 Activity 重新确定最小权限。

## 12.6 Capability Delegation

Agent 将 Skill 或 Tool 委派给子 Agent 时，权限遵循 RFC-0006：

```text
Child Capability
    <= Parent Capability
    ∩ Delegation Policy
    ∩ Target Policy
    ∩ Runtime Policy
```

Skill 的引用和传播不等于 Capability 的传播。

## 12.7 Dynamic Tool Authorization

Tool Invocation 必须经过：

```text
Agent Requests Tool
        |
        v
Tool Registry Lookup
        |
        v
Input Validation
        |
        v
Capability Resolution
        |
        v
Security Manager
        |
        v
Policy Evaluation
        |
        v
Authorization Decision
        |
        v
Tool Runtime
        |
        v
Execution Service (if required)
```

禁止 Agent 直接调用 Tool Provider 的底层实现绕过上述流程。

## 12.8 Revocation

当 Capability 被撤销时：

- 新 Tool Invocation 必须重新检查权限。
- 已排队但尚未执行的操作必须重新授权。
- 正在执行的操作根据 RFC-0006 的取消和恢复规则处理。
- 已完成的操作保留审计记录。
- 长时间运行的 Workflow 必须重新检查权限。
- 不允许仅依赖启动时的权限快照。

---

# 13. Skill Execution Model

## 13.1 Skill Is Not an Execution Engine

Skill 主要提供任务指导。

Skill 执行必须由 Agent Runtime 或 Workflow Engine 负责。

```text
Task
  |
  v
Skill Discovery
  |
  v
Skill Selection
  |
  v
Skill Loading
  |
  v
Context Assembly
  |
  v
Agent Runtime
  |
  +----> Tool Invocation
  |
  +----> Workflow Execution
  |
  +----> Memory Retrieval
  |
  v
Result Validation
```

## 13.2 Skill Loading

Skill Loading 需要：

1. 获取 Skill Definition。
2. 验证版本和状态。
3. 验证 Package Integrity。
4. 检查 Dependencies。
5. 检查 Runtime Compatibility。
6. 获取 Instructions。
7. 解析 Tool References。
8. 检查 Capability Requirements。
9. 构建 Skill Context。
10. 将 Skill Metadata 加入 Agent Context。

## 13.3 Context Injection

Skill Instructions 不应无限制地加入 Agent Prompt。

Context Builder 应根据：

- Task Relevance。
- Skill Priority。
- Token Budget。
- Instruction Length。
- Required Constraints。
- Tool Availability。

决定加载内容。

Skill 内容应作为有明确来源标记的参考指令，不应覆盖 Runtime System Policy。

## 13.4 Skill Context Object

```lisp
(defclass skill-context ()
  ((skill-id
    :initarg :skill-id
    :reader skill-context-id)

   (skill-version
    :initarg :skill-version
    :reader skill-context-version)

   (instructions
    :initarg :instructions
    :reader skill-context-instructions)

   (available-tools
    :initarg :available-tools
    :reader skill-context-tools)

   (workflow-references
    :initarg :workflow-references
    :reader skill-context-workflows)

   (constraints
    :initarg :constraints
    :reader skill-context-constraints)

   (source-reference
    :initarg :source-reference
    :reader skill-context-source)

   (metadata
    :initarg :metadata
    :reader skill-context-metadata)))
```

## 13.5 Skill Execution Result

Skill 执行结果应记录：

- Skill ID。
- Skill Version。
- Agent Run ID。
- Workflow ID（如果适用）。
- Tool References。
- Input Reference。
- Output Reference。
- Execution Duration。
- Token Usage。
- Error。
- Evaluation Reference。

这些记录用于后续质量分析和能力选择优化。

---

# 14. Tool Binding and Runtime Integration

## 14.1 Tool Binding

Tool Binding 将逻辑 Tool Definition 与实际 Provider 实现关联。

例如：

```text
Logical Tool:
  web-search

Provider Candidates:
  - native-web-provider
  - mcp-search-provider
  - remote-search-worker
```

Binding 必须考虑：

- Contract Compatibility。
- Provider Availability。
- Runtime Compatibility。
- Security Requirements。
- Cost。
- Latency。
- Reliability。
- Data Residency。
- Network Restrictions。

## 14.2 Tool Binding Object

```lisp
(defclass tool-binding ()
  ((tool-id
    :initarg :tool-id
    :reader binding-tool-id)

   (tool-version
    :initarg :tool-version
    :reader binding-tool-version)

   (provider-id
    :initarg :provider-id
    :reader binding-provider-id)

   (provider-version
    :initarg :provider-version
    :reader binding-provider-version)

   (contract-hash
    :initarg :contract-hash
    :reader binding-contract-hash)

   (status
    :initarg :status
    :accessor binding-status)

   (configuration-reference
    :initarg :configuration-reference
    :reader binding-configuration-reference)))
```

## 14.3 Provider Selection

当同一 Tool 存在多个 Provider 时，可以采用：

- Static Binding。
- Preferred Provider。
- Priority-based Selection。
- Health-aware Selection。
- Cost-aware Selection。
- Policy-constrained Selection。

不能因为某个 Provider 更便宜或更快就忽略其数据安全、权限和隔离要求。

## 14.4 Provider Health

Provider 应提供：

```lisp
(defgeneric provider-health
    (provider))

(defgeneric provider-capabilities
    (provider))

(defgeneric provider-tool-catalog
    (provider))

(defgeneric bind-tool-provider
    (registry tool provider))

(defgeneric unbind-tool-provider
    (registry tool provider))
```

Provider 不健康时，Discovery Engine 可以降低其排序或排除它，但不能修改 Tool 的安全要求。

---

# 15. Skill Package Format

## 15.1 Package Structure

推荐目录：

```text
web-research/
  |
  +-- skill.yaml
  |
  +-- README.md
  |
  +-- CHANGELOG.md
  |
  +-- LICENSE
  |
  +-- skills/
  |     |
  |     +-- web-research.yaml
  |     +-- source-verification.yaml
  |
  +-- tools/
  |     |
  |     +-- web-search.yaml
  |     +-- document-fetch.yaml
  |
  +-- workflows/
  |     |
  |     +-- research-workflow.yaml
  |
  +-- schemas/
  |     |
  |     +-- research-input.json
  |     +-- research-output.json
  |
  +-- policies/
  |     |
  |     +-- capability-requirements.yaml
  |
  +-- tests/
  |     |
  |     +-- skill-tests.yaml
  |
  +-- evaluations/
  |     |
  |     +-- evaluation-dataset.jsonl
  |
  +-- examples/
  |
  +-- assets/
```

以上是逻辑目录结构。实际 Package 可以使用 ZIP、TAR 或内容寻址的 Artifact Store。

## 15.2 Manifest

`skill.yaml` 示例：

```yaml
manifest_version: "1"

package:
  id: "org.example.web-research"
  name: "Web Research"
  version: "1.2.0"
  type: "skill-package"

publisher:
  id: "org.example"
  name: "Example Publisher"

compatibility:
  harness: ">=0.1.0"
  runtime: ">=0.1.0"

contents:
  skills:
    - skills/web-research.yaml
    - skills/source-verification.yaml

  tools:
    - tools/web-search.yaml
    - tools/document-fetch.yaml

  workflows:
    - workflows/research-workflow.yaml

dependencies:
  plugins:
    - id: "ailisp-harness.web-provider"
      version: "^1.0.0"

  skills: []

security:
  execution:
    requires-external-execution: false

  network:
    required: true

  filesystem:
    required: false

  secrets:
    required: false

tests:
  required: true
  suite: tests/skill-tests.yaml
```

Manifest 必须通过 Schema Validation。

## 15.3 Package Identity

每个 Package 必须具有：

- Stable Package ID。
- Version。
- Publisher ID。
- Manifest Hash。
- Content Hash。
- Signature Reference。
- Compatibility Range。

Package ID 应使用反向域名或其他稳定命名空间。

例如：

```text
org.example.web-research
com.acme.code-review
io.company.data-analysis
```

## 15.4 Package Integrity

安装前必须验证：

1. Manifest Schema。
2. Package Hash。
3. Signature。
4. Publisher Identity。
5. Dependency Constraints。
6. File Path Safety。
7. Archive Extraction Limits。
8. Content Integrity。

Package 解压必须防止：

- Path Traversal。
- Symbolic Link Escape。
- Archive Bomb。
- 文件覆盖。
- 非预期文件写入。

---

# 16. Package Dependency Management

## 16.1 Dependency Types

支持：

- Skill Dependency。
- Tool Dependency。
- Workflow Dependency。
- Plugin Dependency。
- Runtime Dependency。
- Model Provider Dependency。
- External Service Dependency。

## 16.2 Version Constraints

支持 SemVer Range：

```text
1.2.3
^1.2.0
~1.2.0
>=1.0.0 <2.0.0
```

依赖解析必须生成完整 Dependency Lock。

## 16.3 Dependency Resolver

```lisp
(defgeneric resolve-package-dependencies
    (resolver package constraints))

(defgeneric validate-package-dependencies
    (resolver package lock))

(defgeneric build-dependency-lock
    (resolver package))

(defgeneric detect-dependency-conflicts
    (resolver packages))
```

## 16.4 Dependency Conflict

冲突包括：

- Version Conflict。
- Package ID Conflict。
- Tool Contract Conflict。
- Runtime Compatibility Conflict。
- Security Requirement Conflict。
- Circular Dependency。
- Conflicting Capability Requirements。

Resolver 必须报告冲突来源和依赖路径。

不得通过静默升级、降级或替换关键依赖来解决冲突。

## 16.5 Dependency Lock

安装完成后应生成不可变 Lock File。

示例：

```yaml
lock_version: "1"

root:
  id: "org.example.web-research"
  version: "1.2.0"
  hash: "sha256:..."

dependencies:
  - id: "ailisp-harness.web-provider"
    version: "1.1.0"
    hash: "sha256:..."

resolved_at: "2026-12-22T00:00:00Z"
```

生产环境应使用 Lock File 重建一致的能力环境。

---

# 17. Marketplace Architecture

## 17.1 Marketplace Components

Marketplace 可以由以下组件组成：

```text
Marketplace
    |
    +-- Catalog Service
    |
    +-- Search Service
    |
    +-- Package Registry
    |
    +-- Publisher Registry
    |
    +-- Version Registry
    |
    +-- Signature Service
    |
    +-- Revocation Registry
    |
    +-- Quality Metadata
    |
    +-- Download Service
```

## 17.2 Marketplace Types

支持三类 Marketplace：

### Public Marketplace

公开能力目录，任何符合发布规则的 Publisher 都可以申请发布。

### Private Marketplace

企业、组织或团队内部使用的私有能力目录。

### Local Marketplace

本地文件系统或局域网内的能力仓库。

初始版本必须支持 Local Marketplace 和 Private Registry。

Public Marketplace 可以后续实现。

## 17.3 Marketplace Catalog

Catalog 至少包含：

- Package ID。
- Name。
- Description。
- Version。
- Publisher。
- Category。
- Tags。
- Compatibility。
- Dependencies。
- Required Capabilities。
- Signature Status。
- Test Status。
- Quality Metadata。
- Release Date。
- Revocation Status。

## 17.4 Marketplace Search

支持：

- Name Search。
- Category Search。
- Tag Search。
- Publisher Search。
- Version Search。
- Compatibility Search。
- Capability Requirement Search。
- Semantic Search。
- Quality Filter。

## 17.5 Marketplace Trust

Marketplace 中的以下信息必须明确区分：

- Publisher Identity。
- Package Signature。
- Package Integrity。
- Security Review。
- Test Evidence。
- Community Rating。
- Runtime Compatibility。

Package 签名只证明发布内容与签名主体之间的完整性和身份关联，不证明代码安全或行为正确。

社区评分不能代替安全验证。

## 17.6 Marketplace APIs

建议接口：

```lisp
(defgeneric search-marketplace
    (marketplace query))

(defgeneric find-marketplace-package
    (marketplace package-id version))

(defgeneric download-package
    (marketplace package-reference))

(defgeneric verify-package-signature
    (verifier package))

(defgeneric verify-package-integrity
    (verifier package))

(defgeneric publish-package
    (publisher package))

(defgeneric revoke-package
    (marketplace package-reference reason))
```

Marketplace 网络协议可以采用 HTTP API，具体协议由后续 Marketplace API Specification 定义。

---

# 18. Installation, Update and Uninstallation

## 18.1 Installation Pipeline

```text
Package Discovery
       |
       v
Download Package
       |
       v
Verify Signature
       |
       v
Verify Integrity
       |
       v
Validate Manifest
       |
       v
Resolve Dependencies
       |
       v
Validate Compatibility
       |
       v
Security Assessment
       |
       v
Request Approval (if required)
       |
       v
Install Package
       |
       v
Register Definitions
       |
       v
Run Tests
       |
       v
Activate Package
```

## 18.2 Installation Rules

安装过程必须区分：

- Downloaded。
- Verified。
- Installed。
- Registered。
- Activated。

下载不代表安装。

安装不代表激活。

激活不代表授予所有声明权限。

## 18.3 Package Installation Object

```lisp
(defclass package-installation ()
  ((id
    :initarg :id
    :reader installation-id)

   (package-id
    :initarg :package-id
    :reader installation-package-id)

   (version
    :initarg :version
    :reader installation-version)

   (content-hash
    :initarg :content-hash
    :reader installation-content-hash)

   (status
    :initarg :status
    :accessor installation-status)

   (dependency-lock
    :initarg :dependency-lock
    :reader installation-dependency-lock)

   (installed-at
    :initarg :installed-at
    :reader installation-installed-at)

   (activated-at
    :initarg :activated-at
    :accessor installation-activated-at)

   (metadata
    :initarg :metadata
    :reader installation-metadata)))
```

## 18.4 Update Strategy

支持：

- Patch Update。
- Minor Update。
- Major Update。
- Security Update。
- Manual Update。
- Policy-controlled Automatic Update。

默认生产环境不自动安装未经验证的 Major Update。

## 18.5 Update Pipeline

```text
Check New Version
      |
      v
Compare Manifest
      |
      v
Resolve Dependencies
      |
      v
Check Breaking Changes
      |
      v
Run Compatibility Tests
      |
      v
Security Assessment
      |
      v
Create New Installation
      |
      v
Validate New Definitions
      |
      v
Activate New Version
      |
      v
Retain Previous Version
```

更新应优先采用 New Version Installation + Controlled Activation。

不应直接覆盖正在被 Active Agent Run 或 Workflow 使用的版本。

## 18.6 Uninstallation

卸载必须检查：

- 是否有其他 Package 依赖。
- 是否有 Active Workflow 引用。
- 是否有 Agent Definition 引用。
- 是否有 Tool Binding 引用。
- 是否有正在执行的 Activity。
- 是否存在待处理的恢复任务。

卸载时应先停用，再解除注册，最后清理资源。

历史执行记录和审计记录不得因为 Package 卸载而被删除。

---

# 19. Security and Supply Chain

## 19.1 Threat Model

需要防范：

- Malicious Skill Instructions。
- Prompt Injection。
- Malicious Tool Provider。
- Package Tampering。
- Dependency Confusion。
- Typosquatting。
- Publisher Key Compromise。
- Credential Exfiltration。
- Data Exfiltration。
- Supply Chain Attack。
- Unauthorized Capability Escalation。
- Tool Schema Manipulation。
- Malicious Update。
- Runtime Code Injection。

## 19.2 Trust Levels

建议定义以下信任等级：

| Level | Meaning |
|---|---|
| `:unverified` | 尚未验证来源 |
| `:integrity-verified` | 完整性已验证 |
| `:publisher-verified` | Publisher 身份已验证 |
| `:reviewed` | 经过指定审查流程 |
| `:organization-approved` | 组织管理员批准 |
| `:revoked` | 已撤销 |

这些等级是信任元数据，不自动构成执行权限。

## 19.3 Package Signing

推荐：

- Ed25519 或同等安全的签名机制。
- SHA-256 或更强的内容 Hash。
- Publisher Key Registry。
- Key Rotation。
- Key Revocation。
- Signature Timestamp。
- Manifest Hash Binding。

签名应绑定 Package Content Hash 和 Manifest。

## 19.4 Executable Skill Security

Executable Skill 必须遵循 RFC-0006。

禁止将第三方 Skill 中的任意 Lisp Code 直接加载到生产 Lisp Image。

如果 Package 包含：

- Common Lisp Code。
- Python。
- Shell。
- Native Binary。
- Browser Script。

必须根据执行类型进入受控执行环境。

纯文本 Skill Instruction 也属于不可信输入，需要抵御 Prompt Injection 和指令覆盖。

## 19.5 Skill Instruction Security

Skill Instructions 必须被视为外部提供的任务指导内容，而不是系统安全策略。

必须遵循：

1. Skill 不得覆盖 System Policy。
2. Skill 不得授予 Capability。
3. Skill 不得绕过 Tool Authorization。
4. Skill 不得要求泄露 Secret。
5. Skill 不得修改 Agent Runtime 的安全约束。
6. Skill 不得将外部内容提升为可信指令。
7. Skill 不得通过隐藏指令规避 Human Approval。
8. Skill 内容和执行来源必须可审计。

## 19.6 Tool Provider Security

Tool Provider 必须：

- 使用明确的身份。
- 具有明确的能力声明。
- 经过 Runtime Compatibility Validation。
- 具有独立健康状态。
- 使用最小权限。
- 通过 Security Manager。
- 支持审计。
- 不得擅自扩大执行范围。

## 19.7 Dependency Security

Package Dependency Resolver 应支持：

- Dependency Lock。
- Hash Pinning。
- Publisher Verification。
- Revocation Check。
- Known Vulnerability Metadata。
- Dependency Conflict Detection。
- Transitive Dependency Inspection。

不能因为一个 Package 已经被签名，就认为它的所有传递依赖都可信。

## 19.8 Runtime Revocation

当 Package 或 Provider 被撤销：

- 阻止新 Discovery。
- 阻止新 Binding。
- 阻止新 Invocation。
- 检查 Active Workflow。
- 根据风险停止或隔离相关执行。
- 记录审计事件。
- 通知受影响的 Agent 和 Runtime。

---

# 20. Quality, Evaluation and Trust Evidence

## 20.1 Quality Model

Skill 和 Tool 应提供可验证的质量证据。

建议指标：

- Contract Test Pass Rate。
- Unit Test Pass Rate。
- Integration Test Pass Rate。
- Behavior Evaluation。
- Reliability。
- Error Rate。
- Latency。
- Cost。
- Security Test Results。
- Compatibility Coverage。
- Maintenance Status。

## 20.2 Quality Metadata

```lisp
(defclass capability-quality-report ()
  ((package-id
    :initarg :package-id
    :reader quality-package-id)

   (package-version
    :initarg :package-version
    :reader quality-package-version)

   (test-suite-reference
    :initarg :test-suite-reference
    :reader quality-test-suite)

   (evaluation-reference
    :initarg :evaluation-reference
    :reader quality-evaluation)

   (security-report-reference
    :initarg :security-report-reference
    :reader quality-security-report)

   (compatibility-report
    :initarg :compatibility-report
    :reader quality-compatibility-report)

   (generated-at
    :initarg :generated-at
    :reader quality-generated-at)))
```

## 20.3 Evaluation Integration

RFC-0011 负责 Evaluation Framework。

RFC-0014 负责测试和可靠性验证。

RFC-0016 负责关联这些结果与 Skill/Tool/Package Version。

每个质量报告必须绑定具体版本和内容 Hash。

## 20.4 Trust and Ranking

Discovery Ranking 可以考虑质量证据和 Publisher 信任信息。

但是：

- 高评分不代表高安全性。
- 高下载量不代表高可靠性。
- 签名不代表代码安全。
- 测试通过不代表不存在恶意行为。
- 组织批准不代表未来版本自动可信。

质量、身份、完整性和安全审查必须作为独立维度展示。

---

# 21. Common Lisp DSL

## 21.1 Design Principles

Skill 和 Tool DSL 必须遵循 RFC-0008：

- Macro Expansion 只构建 Definition。
- 不执行外部操作。
- 不访问 Secret。
- 不连接网络。
- 不执行 Tool。
- 不自动安装 Package。
- 不自动授予 Capability。

## 21.2 define-skill

```lisp
(define-skill web-research
  (:version "1.2.0")

  (:description
   "Research topics using reliable and verifiable sources")

  (:category
   :research
   :information-retrieval)

  (:inputs
   ((topic :type string :required t)
    (depth :type keyword :default :normal)))

  (:outputs
   ((report :type artifact-reference)
    (sources :type list)))

  (:instructions
   "Identify authoritative sources."
   "Verify important claims."
   "Compare conflicting evidence."
   "Produce a structured report.")

  (:tools
   (web-search
    document-fetch
    source-verification))

  (:workflow
   research-and-verify)

  (:constraints
   (:require-source-verification t)
   (:no-unsupported-claims t)))
```

## 21.3 define-tool

```lisp
(define-tool web-search
  (:version "1.0.0")

  (:description
   "Search public web resources")

  (:provider
   :mcp
   :server web-search-server)

  (:input-schema web-search-input)

  (:output-schema web-search-output)

  (:side-effects
   :read-only)

  (:idempotency
   :idempotent)

  (:timeout "30s")

  (:capabilities
   (:network :public-web)))
```

## 21.4 define-capability-bundle

```lisp
(define-capability-bundle software-research
  (:version "1.0.0")

  (:skills
   web-research
   source-verification
   technical-analysis)

  (:tools
   web-search
   document-fetch)

  (:workflows
   research-and-verify)

  (:constraints
   (:max-concurrency 3)

   (:require-human-review
    :before-publication)))
```

## 21.5 define-tool-provider

```lisp
(define-tool-provider native-web-provider
  (:type :native)

  (:tools
   web-search
   document-fetch)

  (:health-check
   native-web-provider-health)

  (:compatibility
   :runtime ">=0.1.0"))
```

## 21.6 define-skill-package

```lisp
(define-skill-package web-research-package
  (:id "org.example.web-research")

  (:version "1.2.0")

  (:publisher "org.example")

  (:skills
   web-research
   source-verification)

  (:dependencies
   (:plugins
    ("ailisp-harness.web-provider" "^1.0.0")))

  (:tests
   web-research-test-suite))
```

## 21.7 define-discovery-policy

```lisp
(define-discovery-policy default-tool-discovery
  (:sources
   :native
   :plugin
   :mcp
   :remote-worker)

  (:ranking
   :relevance
   :compatibility
   :availability
   :quality)

  (:exclude
   :revoked
   :disabled
   :incompatible)

  (:max-results 20))
```

---

# 22. Common Lisp Runtime APIs

## 22.1 Skill Registry

```lisp
(defgeneric register-skill
    (registry skill))

(defgeneric unregister-skill
    (registry skill-id version))

(defgeneric find-skill
    (registry skill-id version))

(defgeneric list-skills
    (registry filters))

(defgeneric activate-skill
    (registry skill))

(defgeneric deactivate-skill
    (registry skill))
```

## 22.2 Tool Registry

```lisp
(defgeneric register-tool
    (registry tool))

(defgeneric unregister-tool
    (registry tool-id version))

(defgeneric find-tool
    (registry tool-id version))

(defgeneric list-tools
    (registry filters))

(defgeneric bind-tool
    (registry tool provider))

(defgeneric unbind-tool
    (registry tool provider))
```

## 22.3 Discovery Engine

```lisp
(defgeneric discover-skills
    (engine request))

(defgeneric discover-tools
    (engine request))

(defgeneric discover-capability-bundles
    (engine request))

(defgeneric select-skill
    (engine task-context candidates))

(defgeneric select-tool
    (engine task-context candidates))
```

## 22.4 Composition Engine

```lisp
(defgeneric compose-capabilities
    (engine components))

(defgeneric validate-capability-composition
    (engine composition))

(defgeneric resolve-capability-dependencies
    (engine composition))

(defgeneric build-capability-bundle
    (engine composition))
```

## 22.5 Package Manager

```lisp
(defgeneric discover-package
    (manager package-reference))

(defgeneric download-package
    (manager package-reference))

(defgeneric verify-package
    (manager package))

(defgeneric install-package
    (manager package))

(defgeneric activate-package
    (manager installation))

(defgeneric update-package
    (manager installation target-version))

(defgeneric uninstall-package
    (manager installation))

(defgeneric package-status
    (manager package-id))
```

---

# 23. Conditions and Restarts

## 23.1 Conditions

建议定义：

```lisp
(define-condition capability-error (error) ())

(define-condition skill-definition-invalid
    (capability-error) ())

(define-condition skill-not-found
    (capability-error) ())

(define-condition skill-version-conflict
    (capability-error) ())

(define-condition skill-dependency-unresolved
    (capability-error) ())

(define-condition tool-definition-invalid
    (capability-error) ())

(define-condition tool-not-found
    (capability-error) ())

(define-condition tool-provider-unavailable
    (capability-error) ())

(define-condition tool-contract-mismatch
    (capability-error) ())

(define-condition capability-requirement-unsatisfied
    (capability-error) ())

(define-condition capability-authorization-denied
    (capability-error) ())

(define-condition package-integrity-failed
    (capability-error) ())

(define-condition package-signature-invalid
    (capability-error) ())

(define-condition package-dependency-conflict
    (capability-error) ())

(define-condition package-incompatible
    (capability-error) ())

(define-condition package-revoked
    (capability-error) ())

(define-condition capability-composition-invalid
    (capability-error) ())

(define-condition capability-discovery-failed
    (capability-error) ())

(define-condition capability-version-unavailable
    (capability-error) ())
```

## 23.2 Restarts

推荐支持：

- `use-compatible-version`
- `select-alternative-provider`
- `retry-discovery`
- `disable-optional-skill`
- `skip-optional-dependency`
- `defer-package-installation`
- `abort-package-installation`
- `request-authorization`
- `request-human-review`
- `rebuild-capability-bundle`

Restarts 不得：

- 绕过 Package Signature Verification。
- 忽略强制依赖。
- 绕过 Capability Authorization。
- 自动批准高风险操作。
- 激活已撤销 Package。
- 使用未经验证的 Tool Provider。

---

# 24. Persistence Model

## 24.1 PostgreSQL Tables

建议：

```text
skill_definitions
skill_definition_versions
skill_dependencies
skill_activations

tool_definitions
tool_definition_versions
tool_providers
tool_bindings
tool_provider_health

capability_bundles
capability_bundle_versions
capability_graph_edges
capability_requirements

package_manifests
package_versions
package_installations
package_dependencies
package_dependency_locks
package_signatures
package_revocations

marketplace_publishers
marketplace_catalog_entries
marketplace_artifacts

discovery_queries
discovery_results
capability_selection_records

capability_quality_reports
capability_evaluation_references
```

## 24.2 Persistence Principles

- Definition Registry 是 Skill 和 Tool Definition 的权威来源。
- Package Registry 保存 Package 元数据和版本。
- Artifact Store 保存 Package 内容。
- PostgreSQL 保存关系、状态和引用。
- 大型 Package 和二进制文件不应直接存入普通关系表。
- 已发布版本不可原地覆盖。
- 安装记录必须包含 Content Hash。
- Discovery 结果可以缓存，但不能成为权威定义。
- Capability Authorization 不得通过缓存绕过 Security Manager。

## 24.3 Event Integration

通过 RFC-0009 Event Log 和 Outbox 发布：

```text
skill.registered
skill.activated
skill.deactivated
skill.revoked

tool.registered
tool.provider-bound
tool.provider-unbound

capability-bundle.created
capability-bundle.activated

package.discovered
package.downloaded
package.verified
package.installed
package.activated
package.updated
package.uninstalled
package.revoked

tool.discovery-completed
skill.discovery-completed
capability.selection-completed
```

事件应包含：

- Event ID。
- Package ID。
- Definition ID。
- Version。
- Content Hash。
- Principal。
- Correlation ID。
- Timestamp。
- Reason。

敏感配置和 Secret 不得进入事件 Payload。

---

# 25. Agent Runtime Integration

## 25.1 Agent Definition

RFC-0003 的 Agent Definition 可以声明：

- Required Skills。
- Optional Skills。
- Preferred Tool Categories。
- Capability Bundle。
- Discovery Policy。
- Skill Selection Policy。

示例：

```lisp
(define-agent research-agent
  (:skills
   (:required
    web-research
    source-verification)

   (:optional
    technical-writing))

  (:capability-bundles
   software-research)

  (:tool-discovery
   default-tool-discovery))
```

## 25.2 Agent Initialization

Agent 初始化阶段：

1. 加载 Agent Definition。
2. 解析 Required Skills。
3. 验证 Skill Versions。
4. 检查依赖。
5. 验证 Tool Contracts。
6. 检查 Capability Requirements。
7. 构建 Agent Capability View。
8. 准备 Skill Discovery Index。

## 25.3 Per-task Discovery

对于开放式任务，Agent 可以在运行时发起新的 Discovery Request。

但动态发现必须遵循：

- 当前 Agent Policy。
- 当前 Runtime Mode。
- Capability Constraints。
- Tool Discovery Policy。
- Budget。
- Approval Requirements。

Agent 不能自行安装或激活任意第三方 Package。

## 25.4 Tool Exposure

Agent 只应看到当前任务需要且符合 Policy 的 Tool。

不应把系统中所有注册 Tool 一次性暴露给模型。

Tool Exposure 应根据：

- Task Context。
- Skill Requirements。
- Tool Relevance。
- Capability Constraints。
- Token Budget。

动态生成。

---

# 26. Workflow Integration

## 26.1 Workflow Step References

RFC-0015 Workflow Step 可以引用 Skill、Tool 或 Capability Bundle。

例如：

```lisp
(define-workflow software-review
  (:steps
   (step inspect
     :type :agent
     :agent code-review-agent
     :skills
     (code-analysis
      security-review))

   (step run-tests
     :type :tool
     :tool test-runner)

   (step approve
     :type :approval)))
```

## 26.2 Workflow Version Binding

Workflow Instance 创建时必须固定：

- Skill Versions。
- Tool Contract Versions。
- Tool Provider Compatibility Information。
- Capability Bundle Version。
- Relevant Package Hashes。

Provider 实例可以因故障切换，但必须满足原始 Contract 和 Security Constraints，并记录实际 Provider。

## 26.3 Dynamic Discovery in Workflow

Workflow 可以声明：

```lisp
(step discover-tool
  :type :tool-discovery
  :query "Analyze source code security")
```

Discovery Step 只能返回候选 Tool。

后续必须执行：

- Candidate Validation。
- Contract Validation。
- Capability Validation。
- Security Authorization。
- Tool Binding。

动态发现不得直接将候选 Tool 转化为已授权执行。

## 26.4 Plan Integration

RFC-0015 Planner 可以根据任务需要推荐 Skill 和 Tool。

Planner 的输出必须包含：

- Selected Skill IDs。
- Skill Versions。
- Required Tool IDs。
- Required Capability Requirements。
- Workflow References。
- Dependency Constraints。

Plan Validator 必须验证这些引用。

---

# 27. Developer Workbench Integration

RFC-0013 Workbench 应提供统一能力管理界面。

## 27.1 Skill Explorer

支持：

- Skill Search。
- Skill Categories。
- Skill Details。
- Instructions Preview。
- Version History。
- Dependencies。
- Tool References。
- Workflow References。
- Quality Reports。
- Trust Information。

## 27.2 Tool Explorer

支持：

- Tool Catalog。
- Input Schema。
- Output Schema。
- Provider。
- Availability。
- Side-effect Classification。
- Capability Requirements。
- Contract Version。
- Invocation History。

## 27.3 Capability Graph Viewer

以交互式图展示：

- Skill。
- Tool。
- Workflow。
- Plugin。
- Provider。
- Dependencies。
- Capability Requirements。

支持定位依赖冲突和版本不兼容。

## 27.4 Marketplace Browser

支持：

- Search。
- Filter。
- Package Detail。
- Publisher Identity。
- Signature Status。
- Dependency Tree。
- Quality Evidence。
- Install。
- Update。
- Uninstall。

## 27.5 Capability Security Inspector

展示：

- Declared Capability Requirements。
- Current Authorization Status。
- Policy Decision。
- Capability Expiration。
- Revocation Status。
- Required Approval。
- Effective Execution Scope。

不允许通过 Workbench UI 绕过 Security Manager 修改授权结果。

## 27.6 Package Manager Console

支持：

```text
skill list
skill inspect
skill search
skill install
skill update
skill disable
skill enable
skill remove

tool list
tool inspect
tool discover
tool provider list
tool provider health

capability list
capability inspect
capability graph

package list
package verify
package install
package update
package uninstall
package audit
```

CLI 命令必须调用相同的 Package Manager 和 Security API，不能直接操作内部数据库表。

---

# 28. Testing and Quality Assurance

RFC-0016 的测试体系必须集成 RFC-0014。

## 28.1 Skill Tests

覆盖：

- Definition Validation。
- Input Schema。
- Output Schema。
- Instruction Loading。
- Context Injection。
- Required Tool Availability。
- Dependency Resolution。
- Version Compatibility。
- Behavior Evaluation。
- Prompt Injection Resistance。

## 28.2 Tool Contract Tests

覆盖：

- Input Validation。
- Output Validation。
- Error Contract。
- Timeout。
- Idempotency。
- Provider Lifecycle。
- Health Check。
- Authorization。
- Audit。
- Side-effect Classification。

## 28.3 Package Tests

覆盖：

- Manifest Validation。
- Signature Verification。
- Hash Verification。
- Archive Extraction Safety。
- Dependency Resolution。
- Version Conflict。
- Package Installation。
- Update。
- Rollback。
- Uninstallation。
- Revocation。

## 28.4 Capability Security Tests

必须测试：

1. 未授权 Tool Invocation 被拒绝。
2. Skill 不得授予 Capability。
3. Bundle 不得扩大权限。
4. 子 Agent 不得继承超出委派范围的权限。
5. Provider 切换不得绕过 Security Policy。
6. Package Revocation 阻止新调用。
7. Capability Expiration 被正确执行。
8. Dynamic Discovery 不直接产生授权。
9. Tool Input 不得绕过 Schema Validation。
10. Workflow Recovery 重新验证权限。

## 28.5 Discovery Evaluation

测试：

- Retrieval Precision。
- Retrieval Recall。
- Ranking Quality。
- Compatibility Accuracy。
- Provider Availability Accuracy。
- Permission Filtering Accuracy。
- Discovery Latency。
- Discovery Cost。

错误推荐高权限 Tool 应作为安全缺陷，而不只是普通排序问题。

## 28.6 Regression

Skill、Tool 和 Package 更新时，必须检查：

- Contract Regression。
- Behavior Regression。
- Security Regression。
- Performance Regression。
- Dependency Regression。
- Runtime Compatibility Regression。

生产环境的关键 Package 更新应经过 RFC-0014 Quality Gate。

---

# 29. Implementation Roadmap

建议分为八个阶段。

## Phase 1：Skill and Tool Core

实现：

- Skill Definition。
- Tool Definition。
- Skill Registry。
- Tool Registry。
- Version Management。
- Basic DSL。
- Definition Validation。

目标：建立本地能力模型。

## Phase 2：Tool Provider and Discovery

实现：

- Native Provider。
- Plugin Provider。
- MCP Provider。
- Provider Registry。
- Tool Discovery。
- Provider Health。
- Tool Binding。

目标：统一本地和远程 Tool 发现机制。

## Phase 3：Skill Discovery and Selection

实现：

- Metadata Search。
- Lexical Search。
- Semantic Search Adapter。
- Skill Ranking。
- Skill Context Builder。
- Agent Runtime Integration。

目标：Agent 能够根据任务选择 Skill。

## Phase 4：Capability Composition

实现：

- Capability Graph。
- Dependency Resolver。
- Bundle Definition。
- Tool Contract Compatibility。
- Capability Requirement Validation。
- Immutable Dependency Lock。

目标：支持可复用能力组合。

## Phase 5：Package Management

实现：

- Package Manifest。
- Package Artifact。
- Hash Verification。
- Signature Verification。
- Installation。
- Update。
- Uninstallation。
- Dependency Management。

目标：支持本地和私有能力包管理。

## Phase 6：Security and Marketplace

实现：

- Publisher Registry。
- Trust Metadata。
- Revocation Registry。
- Security Assessment。
- Local Marketplace。
- Private Marketplace。
- Package Audit。

目标：建立安全的能力分发体系。

## Phase 7：Workbench and Evaluation

实现：

- Skill Explorer。
- Tool Explorer。
- Capability Graph Viewer。
- Marketplace Browser。
- Package Manager UI。
- Discovery Evaluation。
- RFC-0014 Quality Gate。

目标：形成可视化能力管理和质量验证。

## Phase 8：Production Ecosystem

实现：

- Public Marketplace API。
- Publisher Portal。
- Package Signing Infrastructure。
- Automated Security Scanning。
- Compatibility Certification。
- Organization Policy。
- Multi-tenant Capability Distribution。

目标：形成可扩展的 Agent Capability Ecosystem。

---

# 30. Acceptance Criteria

RFC-0016 实现完成后，至少必须满足：

1. 提供统一 Skill Definition Model。
2. 提供统一 Tool Definition Model。
3. Skill 和 Tool 具有独立版本。
4. Definition 遵循 RFC-0008。
5. 支持 Skill Registry。
6. 支持 Tool Registry。
7. 支持 Native Tool Provider。
8. 支持 Plugin Tool Provider。
9. 支持 MCP Tool Provider。
10. 支持 Remote Tool Provider。
11. 支持 Provider Health Check。
12. 支持 Tool Contract Validation。
13. 支持 Skill Discovery。
14. 支持 Tool Discovery。
15. 支持 Metadata Search。
16. 支持 Lexical Search。
17. 支持 Semantic Search Adapter。
18. 支持 Discovery Ranking。
19. Discovery 与 Authorization 明确分离。
20. 支持 Skill Selection。
21. 支持 Skill Context Injection。
22. 支持 Skill Dependencies。
23. 支持 Tool Dependencies。
24. 支持 Capability Bundle。
25. 支持 Capability Graph。
26. 支持 Dependency Resolution。
27. 支持 Dependency Conflict Detection。
28. 支持 Immutable Dependency Lock。
29. 支持 Capability Requirement Declaration。
30. Skill 不得自行授予 Capability。
31. Bundle 不得扩大权限。
32. Tool Invocation 必须经过 Security Manager。
33. 支持 Tool Provider Binding。
34. 支持 Tool Provider Failover。
35. 支持 Skill Package Manifest。
36. 支持 Package Hash Verification。
37. 支持 Package Signature Verification。
38. 支持 Publisher Identity。
39. 支持 Package Installation。
40. 支持 Package Update。
41. 支持 Package Uninstallation。
42. 支持 Package Revocation。
43. 支持 Local Marketplace。
44. 支持 Private Marketplace。
45. 支持 Quality Metadata。
46. 支持 RFC-0011 Evaluation Integration。
47. 支持 RFC-0014 Testing Integration。
48. 支持 Agent Runtime Integration。
49. 支持 Workflow Integration。
50. 支持 Workbench Capability Management。
51. 支持 Package Dependency Audit。
52. 支持 Capability Revocation。
53. 支持安装包版本固定。
54. 支持执行历史追踪。
55. 支持对第三方 Executable Skill 的隔离执行。

---

# 31. Integration with Previous RFCs

| RFC | Integration |
|---|---|
| RFC-0001 | Runtime、Plugin、Service Architecture |
| RFC-0002 | Model Gateway、Tool Calling Protocol |
| RFC-0003 | Agent Runtime、Context Assembly、Tool Invocation |
| RFC-0004 | Plugin Packaging、Provider Lifecycle |
| RFC-0005 | Multi-Agent Capability Sharing and Delegation |
| RFC-0006 | Capability Authorization、Execution Security、Trust Boundaries |
| RFC-0007 | Skill Semantic Retrieval、Knowledge、Memory |
| RFC-0008 | Skill/Tool/Bundle Definition、DSL、Versioning |
| RFC-0009 | Package State、Installation Events、Audit、Recovery |
| RFC-0010 | Live Programming、ASDF Loading、Runtime Update |
| RFC-0011 | Skill/Tool Evaluation、Quality Metrics |
| RFC-0012 | Provider Deployment、Worker Discovery、Operations |
| RFC-0013 | Skill Explorer、Tool Explorer、Marketplace Workbench |
| RFC-0014 | Package Tests、Contract Tests、Security Tests |
| RFC-0015 | Workflow References、Dynamic Planning、Activity Binding |

---

# 32. Final Architectural Decisions

RFC-0016 最终确定以下架构决策：

1. **Skill First-class Object**：Skill 是独立、可版本化、可复用的任务知识和执行规范。
2. **Tool First-class Object**：Tool 是独立的操作接口，具有明确的 Contract。
3. **Capability Separation**：Capability 是授权边界，不是 Skill 或 Tool 的附属属性。
4. **Provider Abstraction**：Tool Definition 与实际 Provider 实现分离。
5. **Unified Discovery**：本地、Plugin、MCP、Remote Worker 和 Marketplace 统一进入 Discovery Engine。
6. **Discovery Is Not Authorization**：发现能力不代表获得调用权限。
7. **Skill Composition**：Skill 可以引用其他 Skill、Tool 和 Workflow。
8. **Capability Bundle**：多个能力可以形成可版本化、可分发的能力组合。
9. **Dependency Lock**：生产执行必须固定依赖版本和内容 Hash。
10. **Immutable Release**：已发布 Package 和 Definition Version 不允许原地覆盖。
11. **Local-first**：本地 Registry 是运行时能力管理基础，Marketplace 是可选分发服务。
12. **Marketplace Separation**：Marketplace 不承担运行时授权职责。
13. **Supply-chain Security**：Package 必须经过完整性、签名、依赖和兼容性验证。
14. **Untrusted Skill Instructions**：Skill 指令不能覆盖系统安全策略。
15. **Executable Isolation**：第三方可执行代码必须遵循 RFC-0006。
16. **Dynamic Discovery**：Agent 可以根据任务动态发现能力，但不能自动安装或授权任意能力。
17. **Version-bound Execution**：Agent Run 和 Workflow 必须绑定明确的 Skill、Tool Contract 和 Bundle 版本。
18. **Quality Evidence**：能力质量通过 RFC-0011 和 RFC-0014 提供可追溯证据。
19. **Workbench Integration**：能力发现、组合、安装、调试和审计统一进入 RFC-0013。
20. **Modular Monolith First**：初期实现为 AILisp Harness 内部模块，Marketplace 和远程 Provider 按需独立部署。

---

# 33. Conclusion

RFC-0016 为 AILisp Harness 建立统一的 Agent Capability Management System。

整个能力体系形成如下结构：

```text
                 Capability Marketplace
                           |
                           v
                    Skill Packages
                           |
                           v
                    Package Manager
                           |
                           v
                    Skill Registry
                           |
                           v
                    Tool Registry
                           |
                           v
                    Capability Graph
                           |
                           v
                    Discovery Engine
                           |
                           v
                    Selection Engine
                           |
                           v
                    Composition Engine
                           |
                           v
                    Agent Runtime
                           |
              +------------+------------+
              |            |            |
              v            v            v
           Skills        Tools       Workflows
              |            |            |
              |            v            |
              |       Security Manager |
              |            |            |
              |            v            |
              |      Execution Service  |
              |                         |
              +------------+------------+
                           |
                           v
                    Durable Results
```

由此形成清晰的职责体系：

- **Skill**：告诉 Agent 如何完成一类任务。
- **Tool**：提供具体可调用的操作。
- **Provider**：提供 Tool 的实际实现。
- **Capability**：限定主体可以执行的操作范围。
- **Bundle**：组合多个可复用能力。
- **Discovery Engine**：发现和筛选合适能力。
- **Composition Engine**：解析依赖并构建能力组合。
- **Package Manager**：安装、升级和管理能力包。
- **Marketplace**：分发、共享和发现能力。
- **Security Manager**：决定操作是否被允许。
- **Workflow Engine**：将这些能力组织成可持久化执行的复杂任务。

最终，AILisp Harness 将从一个拥有 Agent Runtime 和 Workflow Engine 的系统，发展为一个具有开放能力生态的 Lisp-native Agent Platform。

其核心闭环为：

**Discover → Select → Compose → Validate → Authorize → Execute → Evaluate → Publish → Reuse。**

能力可以独立开发、独立测试、独立版本化、独立分发，并在不同 Agent、Workflow 和 Runtime 之间复用，同时保持明确的权限边界和执行审计。
