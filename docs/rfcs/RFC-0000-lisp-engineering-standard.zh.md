# RFC-0000: Common Lisp 工程标准

**文档：** `COMMON-LISP-ENGINEERING-STANDARD.md`
**项目：** Lisp Harness
**RFC：** 0000
**状态：** 已接受 —— 项目基础标准
**版本：** 1.0.0
**类别：** 工程标准
**语言：** Common Lisp
**主要实现：** SBCL
**构建系统：** ASDF
**最后更新：** 2026-12-23

---

## 摘要

本文档定义 Lisp Harness 项目的工程标准、编码约定、项目组织、命名约定、包架构、构建系统、测试方法、文档要求和代码审查规则。

其目的是建立一致、可维护、模块化、可移植且可用于生产的 Common Lisp 开发环境。

除非存在已批准的例外并有文档记录，否则所有 Lisp Harness 核心模块、官方扩展、基础设施组件和第一方开发工具都必须遵循本规范。

本 RFC 是所有后续 Lisp Harness RFC 的基础工程标准。

## 1. 状态与规范性语言

### 1.1 状态

本 RFC 为 Lisp Harness 确立强制性工程约定。

后续 RFC 必须遵循本文档。如果后续 RFC 需要偏离，必须明确指出受影响的章节并提供理由。

### 1.2 规范性术语

以下关键词表示要求级别：

| 关键词 | 含义 |
|---|---|
| MUST | 绝对要求 |
| MUST NOT | 绝对禁止 |
| REQUIRED | 强制要求 |
| SHOULD | 推荐做法 |
| SHOULD NOT | 不推荐做法 |
| MAY | 可选做法 |

这些术语应作为规范性要求解释，而不是建议。

### 1.3 范围

本 RFC 涵盖：

1. Common Lisp 实现标准。
2. 仓库与目录结构。
3. 源文件命名。
4. ASDF 系统命名与组织。
5. 包命名与组织。
6. 符号命名约定。
7. 代码格式与风格。
8. CLOS 与面向对象设计。
9. 宏与 DSL 开发。
10. 条件与重启点处理。
11. 依赖管理。
12. 测试与质量保证。
13. 文档。
14. CI/CD 与发布管理。
15. 代码审查与合规性。

---

## 2. 工程原则

Lisp Harness 必须遵循以下工程原则。

### 2.1 显式性

依赖、接口、公共 API、模块边界和执行上下文应该显式表达。

应避免隐式全局依赖和隐藏耦合。

### 2.2 模块化

系统必须组织为逻辑独立的模块。

每个模块应该具备：

- 清晰定义的职责。
- 定义明确的公共 API。
- 显式依赖。
- 独立测试。
- 与其他模块的最小耦合。

### 2.3 关注点分离

以下关注点必须保持逻辑分离：

- 领域逻辑。
- 运行时基础设施。
- 应用服务。
- 外部集成。
- 持久化。
- 配置。
- 可观测性。
- 安全与策略执行。

### 2.4 可移植性

项目应该优先考虑 ANSI Common Lisp 兼容性。

实现特定功能必须隔离在明确定义的适配器或兼容层之后。

### 2.5 可复现性

构建和发布应该可复现。

生产发布必须记录依赖版本、源码修订、编译器版本和构建配置。

### 2.6 交互式开发

REPL 驱动开发是一等工程实践。

开发者应该使用交互式编译、增量加载、检查、调试和运行时实验。

交互式开发不得替代自动化测试和可复现构建。

### 2.7 简洁性

项目应该优先选择直接明了的 Common Lisp 解决方案，而不是不必要的抽象。

CLOS、宏、动态绑定和元编程应该只在能带来明确架构收益时使用。

---

## 3. Common Lisp 实现标准

### 3.1 主要实现

SBCL 是主要的 Common Lisp 实现。

原因：

- 原生编译。
- 成熟运行时。
- 多线程。
- 强大的调试设施。
- 面向生产的性能。
- 广泛的社区采用。

### 3.2 支持的实现

以下实现可以支持：

| 实现 | 预期用途 |
|---|---|
| SBCL | 主要开发与生产 |
| CCL | 兼容性验证 |
| ECL | C/C++ 集成与嵌入 |
| ABCL | JVM 互操作 |
| LispWorks | 商业部署 |
| Allegro CL | 商业部署 |

### 3.3 可移植性要求

核心业务逻辑应该避免实现特定 API。

实现特定功能必须隔离在：

- 平台适配器。
- 运行时适配器。
- FFI 模块。
- 兼容模块。

实现特定依赖必须有文档记录。

### 3.4 编译器警告

项目必须将非预期的编译器警告视为工程缺陷。

新的编译器警告必须在合并前调查并解决。

有意保留的警告必须有文档化的理由。

---

## 4. 仓库结构

### 4.1 标准仓库布局

所有中型和大型 Lisp Harness 模块应该遵循以下结构：

```text
lisp-harness-module/
│
├── lisp-harness-module.asd
│
├── README.md
├── LICENSE
├── CHANGELOG.md
├── CONTRIBUTING.md
├── CODE_OF_CONDUCT.md
├── .gitignore
├── .editorconfig
│
├── src/
│   ├── package.lisp
│   ├── conditions.lisp
│   ├── config.lisp
│   │
│   ├── core/
│   │   ├── package.lisp
│   │   ├── runtime.lisp
│   │   └── lifecycle.lisp
│   │
│   ├── services/
│   │   ├── package.lisp
│   │   └── service.lisp
│   │
│   ├── adapters/
│   │   ├── package.lisp
│   │   └── adapter.lisp
│   │
│   └── utilities/
│       ├── package.lisp
│       └── utilities.lisp
│
├── t/
│   ├── package.lisp
│   ├── core-tests.lisp
│   ├── service-tests.lisp
│   └── final.lisp
│
├── docs/
│   ├── architecture.md
│   ├── development.md
│   └── api.md
│
├── examples/
│   ├── basic.lisp
│   └── advanced.lisp
│
├── scripts/
│   ├── build.lisp
│   └── test.lisp
│
└── resources/
    ├── schemas/
    └── templates/
```

### 4.2 目录职责

| 目录 | 职责 |
|---|---|
| `src/` | 生产源代码 |
| `t/` | 自动化测试 |
| `docs/` | 技术文档 |
| `examples/` | 可执行示例 |
| `scripts/` | 开发与构建脚本 |
| `resources/` | 静态资源与 schema |

### 4.3 目录规则

1. 生产源代码必须位于 `src/`。
2. 自动化测试必须位于生产源码目录之外。
3. 示例不得作为生产组件自动加载。
4. 除非明确要求，否则不得提交生成文件。
5. 目录结构必须反映逻辑职责。
6. 应避免过深的目录嵌套。
7. 不得仅为假设的未来功能创建空目录。

### 4.4 小型项目

小型项目可以使用简化结构：

```text
my-project/
├── my-project.asd
├── README.md
├── src/
│   ├── package.lisp
│   └── main.lisp
└── t/
    └── tests.lisp
```

---

## 5. 源文件命名

### 5.1 命名约定

所有 Common Lisp 源文件必须使用 lowercase kebab-case。

文件扩展名必须为 `.lisp`。

示例：

```text
package.lisp
conditions.lisp
agent-runtime.lisp
tool-registry.lisp
memory-store.lisp
workflow-engine.lisp
http-client.lisp
database-adapter.lisp
```

新源文件不得使用以下命名风格：

```text
AgentRuntime.lisp
agent_runtime.lisp
agentRuntime.lisp
AGENT_RUNTIME.lisp
```

### 5.2 文件职责

每个源文件应该表示一个连贯的实现职责。

一个源文件可以包含：

- 类定义。
- 泛型函数定义。
- 方法实现。
- 相关工具函数。
- 相关宏。

一个文件不应包含无关实现。

### 5.3 包定义文件

每个独立维护的包应该有一个对应的 `package.lisp` 文件。

包含同一包内多个紧密相关文件的模块可以共享一个包定义文件。

Lisp Harness 的默认约定是一个包对应一个包定义文件。

---

## 6. ASDF 系统标准

### 6.1 构建系统

ASDF 必须是标准构建和系统定义机制。

项目不得完全依赖手工排序的 `load` 操作。

### 6.2 系统命名

ASDF 系统名称必须使用 lowercase kebab-case。

示例：

```text
lisp-harness
lisp-harness-core
lisp-harness-runtime
lisp-harness-agent
lisp-harness-memory
lisp-harness-workflow
lisp-harness-tools
```

### 6.3 主系统与次级系统

主系统应该使用仓库名称。

次级系统可以使用斜杠分隔名称：

```text
lisp-harness
lisp-harness/tests
lisp-harness/examples
```

可独立分发的组件应该使用独立的连字符系统名：

```text
lisp-harness-core
lisp-harness-memory
lisp-harness-runtime
```

### 6.4 ASDF 文件命名

主 `.asd` 文件必须与主系统名称一致。

示例：

```text
lisp-harness.asd
```

一个项目可以在一个 `.asd` 文件中定义多个系统。

### 6.5 系统定义

示例：

```lisp
(asdf:defsystem "lisp-harness"
  :description "Common Lisp Native Agent Harness"
  :version "0.1.0"
  :license "MIT"

  :depends-on
  ("alexandria"
   "bordeaux-threads"
   "yason")

  :pathname "src/"

  :serial t

  :components
  ((:file "package")
   (:file "conditions")
   (:file "config")

   (:module "core"
    :components
    ((:file "package")
     (:file "runtime")
     (:file "lifecycle")))))
```

### 6.6 依赖管理

系统依赖必须显式声明。

项目不得依赖恰好已在当前 Lisp 映像中加载的未声明依赖。

必须避免系统之间的循环依赖。

`:serial t` 可用于简单的有序组件。

对于更复杂的项目，应该优先使用显式依赖声明。

### 6.7 Package-Inferred-System

对于具有清晰包边界和文件级依赖的模块，可以使用 ASDF Package-Inferred-System。

不得仅为消除显式架构决策而采用它。

项目必须文档化所用的系统组织策略。

### 6.8 系统操作

项目应该提供标准操作：

```lisp
(asdf:load-system "lisp-harness")

(asdf:compile-system "lisp-harness")

(asdf:test-system "lisp-harness")
```

---

## 7. 包架构与命名

### 7.1 包命名

所有 Lisp Harness 包必须：

- 使用小写名称。
- 使用项目命名空间前缀。
- 使用 kebab-case。
- 具有清晰定义的职责。
- 避免泛化的全局名称。

推荐：

```text
lisp-harness
lisp-harness-core
lisp-harness-runtime
lisp-harness-agent
lisp-harness-memory
lisp-harness-workflow
lisp-harness-tool
```

### 7.2 包层级

包名称可以使用点分隔的逻辑命名空间。

然而，为了与社区风格约定保持一致并增强互操作性，Lisp Harness 应该优先使用连字符包名。

点不得被解释为实际嵌套的包边界。

### 7.3 包定义

所有生产包必须使用 `defpackage` 显式声明。

示例：

```lisp
(defpackage #:lisp-harness-agent
  (:use #:cl)

  (:import-from #:lisp-harness-core
                #:runtime
                #:runtime-state)

  (:export
   #:agent
   #:make-agent
   #:agent-id
   #:agent-state
   #:start-agent
   #:stop-agent))
```

### 7.4 包使用

`:use` 应主要保留给 Common Lisp 标准包。

第三方和内部依赖应该使用：

- `:import-from`
- `:shadowing-import-from`
- `:local-nicknames`

必须避免不必要的包导入。

### 7.5 公共 API

公共符号必须显式导出。

除非有文档化的扩展接口要求，否则不得导出内部实现符号。

### 7.6 内部符号

在适当情况下，应使用 `%` 前缀标识内部实现函数。

示例：

```lisp
(defun %validate-agent-config (config)
  ...)
```

`%` 前缀是命名约定，不是安全或访问控制机制。

### 7.7 包昵称

没有充分理由时，不应引入全局短包昵称。

局部简写应优先使用 `:local-nicknames`。

### 7.8 内部符号访问

生产代码中的外部模块不得使用 `::` 访问另一个包的内部符号。

例外情况需要文档化理由和代码审查批准。

### 7.9 包独立性

包不得依赖另一个包的私有实现细节。

跨包通信必须使用公共接口。

---

## 8. 符号命名约定

### 8.1 通用规则

源代码中所有 Lisp 符号必须使用 lowercase kebab-case。

示例：

```lisp
make-agent
start-agent
stop-agent
register-tool
execute-workflow
memory-store
agent-state
```

### 8.2 函数

推荐前缀：

| 前缀 | 用途 |
|---|---|
| `make-` | 构造对象 |
| `build-` | 组装复杂对象 |
| `create-` | 执行更高层创建操作 |
| `initialize-` | 初始化 |
| `start-` | 启动 |
| `stop-` | 停止 |
| `register-` | 注册 |
| `unregister-` | 注销 |
| `find-` | 查找 |
| `get-` | 获取 |
| `set-` | 设置 |
| `remove-` | 移除 |
| `validate-` | 校验 |
| `execute-` | 执行 |
| `serialize-` | 序列化 |

函数名称必须反映其实际语义。

### 8.3 谓词

谓词函数必须使用 `-p` 后缀。

示例：

```lisp
(agent-running-p agent)

(valid-config-p config)

(tool-registered-p registry name)
```

### 8.4 变量

词法变量应该使用描述性的小写名称。

示例：

```lisp
agent
runtime
request
response
memory-store
```

### 8.5 特殊变量

动态变量必须使用两侧星号。

示例：

```lisp
*current-runtime*
*current-agent*
*request-context*
```

### 8.6 常量

常量应该使用两侧加号。

示例：

```lisp
+default-port+
+max-retry-count+
+default-timeout+
```

### 8.7 类

类名应该使用单数名词。

示例：

```lisp
agent
tool
workflow
runtime
memory-store
```

### 8.8 条件

条件名应该表达错误所属领域。

示例：

```lisp
agent-error
agent-not-found
tool-execution-error
workflow-timeout
configuration-error
```

### 8.9 泛型函数

泛型函数名应该描述行为而不是实现细节。

示例：

```lisp
execute
initialize
shutdown
validate
serialize
```

### 8.10 宏

宏名称应该遵循以下约定：

| 前缀 | 用法 |
|---|---|
| `define-` | 定义声明或 DSL 构造 |
| `with-` | 建立作用域执行上下文 |
| `do-` | 执行迭代操作 |
| `when-` | 条件执行 |

示例：

```lisp
define-agent
define-tool
define-workflow
with-agent-context
with-transaction
```

---

## 9. 代码格式与风格

### 9.1 缩进

标准缩进宽度必须为两个空格。

Lisp 源码缩进不得使用制表符。

### 9.2 括号

开发者应该使用编辑器感知的结构化缩进。

手动对齐不得降低可读性。

### 9.3 函数文档

公共函数必须有有意义的文档字符串。

示例：

```lisp
(defun start-agent (agent)
  "Start AGENT and transition it to the running state."
  ...)
```

### 9.4 源码组织

源文件应该按以下顺序组织声明：

1. 包声明。
2. 常量与特殊变量。
3. 条件。
4. 类与结构。
5. 泛型函数。
6. 方法。
7. 公共函数。
8. 宏。
9. 内部函数。

在依赖关系需要时，可以调整该顺序。

### 9.5 全局状态

应该避免全局可变状态。

状态应该封装在显式对象中，并通过定义明确的接口传递。

动态变量可用于作用域内的执行上下文。

### 9.6 代码复杂度

函数应该具有单一且清晰可识别的职责。

应该避免深层嵌套和不必要的复杂控制流。

### 9.7 注释

注释应该解释设计决策、非显然行为和约束。

注释不得仅重复代码已经表达的内容。

---

## 10. CLOS 与面向对象设计

### 10.1 通用策略

CLOS 是领域对象和可扩展运行时行为的首选面向对象机制。

### 10.2 DEFCLASS

在需要继承、多态、封装或可扩展性时，应该使用类。

示例：

```lisp
(defclass agent ()
  ((id
    :initarg :id
    :reader agent-id)

   (state
    :initarg :state
    :accessor agent-state)))
```

### 10.3 DEFSTRUCT

结构可用于简单数据记录和轻量级数据容器。

### 10.4 泛型函数

当行为需要随对象类型变化时，应该使用泛型函数。

### 10.5 方法特化

应该优先使用方法特化，而不是不必要的类型分派条件。

### 10.6 对象构造

对象构造应该使用有文档的构造函数。

不得直接操作实现特定的对象内部结构。

### 10.7 封装

槽应该只暴露公共 API 所需的访问器。

不应不必要地导出内部状态。

---

## 11. 宏与 DSL 开发

### 11.1 通用原则

宏必须提供明确的语义价值。

当普通函数能够提供同样清晰的解决方案时，不应使用宏。

### 11.2 宏卫生

宏实现必须避免意外的变量捕获。

在必要时应使用 `gensym` 生成符号。

### 11.3 宏文档

公共宏必须文档化：

- 用途。
- 语法。
- 参数。
- 求值行为。
- 作用域。
- 副作用。
- 返回行为。

### 11.4 DSL 设计

声明式 DSL 应该围绕显式语法和可预测展开进行设计。

宏展开应该可测试。

### 11.5 宏展开

复杂公共宏应该有覆盖代表性展开和运行时行为的测试。

---

## 12. 条件与重启点处理

### 12.1 错误处理

应该使用 Common Lisp 条件系统进行结构化错误处理。

### 12.2 条件定义

应用错误必须使用有意义的条件类型。

示例：

```lisp
(define-condition agent-error (error)
  ((agent-id
    :initarg :agent-id
    :reader agent-error-id)))
```

### 12.3 错误处理

应该根据预期语义使用 `handler-case` 和 `handler-bind`。

### 12.4 重启点

在恢复或替代执行有意义的地方，应该提供重启点。

### 12.5 错误传播

不得静默吞掉错误。

每个错误处理边界都应该提供足够的诊断上下文。

### 12.6 条件层次

项目应该建立一致的条件层次。

示例：

```text
application-error
├── configuration-error
├── runtime-error
├── agent-error
│   ├── agent-not-found
│   └── agent-execution-error
├── tool-error
└── workflow-error
```

---

## 13. 依赖管理

### 13.1 依赖工具

ASDF 必须定义构建依赖。

Quicklisp 可用于库安装与分发。

ocicl 可用于依赖管理和可复现环境。

### 13.2 依赖选择

应该根据以下方面评估依赖：

- 维护活跃度。
- 许可证兼容性。
- 实现兼容性。
- 安全历史。
- 文档质量。
- API 稳定性。
- 运行时性能。
- 传递依赖。

### 13.3 依赖隔离

外部库应该通过适当的模块接口访问。

第三方实现细节不得无必要地泄漏到公共 API。

### 13.4 版本管理

生产构建必须记录依赖版本和源码修订。

发布构建不得使用不受控的浮动依赖。

### 13.5 Vendoring

在可复现性、安全性或部署要求支持时，可以使用 vendoring。

Vendored 依赖必须保留其许可证信息。

---

## 14. 测试标准

### 14.1 测试框架

FiveAM 是首选的默认测试框架。

在适当情况下可以使用 Prove 和 Parachute。

### 14.2 测试目录

标准测试目录为：

```text
t/
```

### 14.3 测试组织

测试应该按逻辑模块组织。

示例：

```text
t/
├── package.lisp
├── core-tests.lisp
├── agent-tests.lisp
├── tool-tests.lisp
├── memory-tests.lisp
└── final.lisp
```

### 14.4 ASDF 测试系统

每个生产模块必须提供 ASDF 测试操作。

示例：

```lisp
(asdf:defsystem "lisp-harness/tests"
  :depends-on
  ("lisp-harness"
   "fiveam")

  :pathname "t/"

  :serial t

  :components
  ((:file "package")
   (:file "core-tests")
   (:file "agent-tests")
   (:file "final"))

  :perform
  (asdf:test-op (operation component)
    (declare (ignore operation component))
    (uiop:symbol-call
     :lisp-harness.tests
     :run-tests)))
```

### 14.5 测试类别

项目应该支持：

| 类别 | 用途 |
|---|---|
| 单元测试 | 单个函数和类 |
| 组件测试 | 模块级行为 |
| 集成测试 | 外部系统集成 |
| 回归测试 | 先前发现的缺陷 |
| 属性测试 | 不变量和属性 |
| 压力测试 | 性能与并发 |
| 兼容性测试 | 实现可移植性 |

### 14.6 覆盖率要求

新的公共功能必须包含适当测试。

关键运行时、安全、授权和持久化功能必须具有明确的失败路径测试。

测试覆盖率百分比可以用作质量指标，但不得替代有意义的测试设计。

### 14.7 测试隔离

测试应该确定且独立。

在可行的情况下，外部服务应该被 mock 或隔离。

除非测试明确设计用于验证顺序，否则测试不得依赖执行顺序。

---

## 15. 文档标准

### 15.1 必需的文档

每个仓库必须提供：

- `README.md`
- `LICENSE`
- `CHANGELOG.md`

README 必须说明安装、依赖、基本用法和开发说明。

### 15.2 架构文档

中型和大型模块应该提供：

```text
docs/
├── architecture.md
├── development.md
├── api.md
└── deployment.md
```

### 15.3 API 文档

公共函数、类、宏和重要泛型函数必须有文档字符串。

### 15.4 示例

示例应该可执行，并应该展示受支持的公共 API。

示例不得依赖未文档化的内部实现细节。

### 15.5 RFC 文档

影响公共接口、模块边界、持久化、安全或运行时行为的架构变更必须通过项目 RFC 流程文档化。

---

## 16. 开发环境

### 16.1 推荐工具

| 工具 | 用途 |
|---|---|
| SBCL | Common Lisp 实现 |
| ASDF | 构建与系统管理 |
| Quicklisp | 库分发 |
| ocicl | 依赖管理选项 |
| Emacs | 主要开发编辑器 |
| SLY / SLIME | 交互式开发 |
| FiveAM | 测试 |
| Git | 版本控制 |
| GitHub Actions | CI/CD |

### 16.2 REPL 工作流

开发者应该使用以下工作流：

1. 启动 Lisp 实现。
2. 加载相关系统。
3. 修改源代码。
4. 编译变更后的定义。
5. 检查运行时行为。
6. 运行相关测试。
7. 运行完整测试套件。
8. 提交变更。

### 16.3 编辑器独立性

项目必须保持可从命令行构建和测试。

任何生产构建都不得要求交互式编辑器会话。

---

## 17. CI/CD 与构建标准

### 17.1 持续集成

所有官方仓库必须实现自动化 CI。

### 17.2 CI 流水线

最小流水线应该包括：

1. 检出代码。
2. 安装受支持的 Lisp 实现。
3. 解析依赖。
4. 编译生产系统。
5. 检查编译器警告。
6. 运行单元测试。
7. 在适用时运行集成测试。
8. 生成构建产物。
9. 发布报告。

### 17.3 构建可复现性

发布构建必须记录：

- Git 提交。
- Lisp 实现。
- Lisp 实现版本。
- ASDF 版本。
- 依赖版本。
- 构建配置。
- 目标平台。

### 17.4 部署

生产部署可以使用：

- SBCL 可执行映像。
- 保存的 Lisp 映像。
- 容器。
- ECL 嵌入。
- 商业实现部署机制。

部署产物必须记录其运行时需求。

### 17.5 生成产物

编译后的 FASL 文件和临时构建产物不得提交到源码仓库，除非存在有文档记录的发布需求。

---

## 18. 版本管理与发布管理

### 18.1 语义化版本

公共 Lisp Harness 模块应该遵循语义化版本：

```text
MAJOR.MINOR.PATCH
```

### 18.2 版本变更

- MAJOR：破坏性公共 API 变更。
- MINOR：向后兼容的功能。
- PATCH：向后兼容的修复。

### 18.3 公共 API 稳定性

除非另有明确文档说明，否则导出符号构成公共 API。

破坏性变更必须有文档记录。

### 18.4 发布说明

每个发布都必须提供变更日志条目。

安全修复和兼容性变更应该被清楚标识。

---

## 19. 安全与可靠性

### 19.1 输入校验

外部输入必须在系统边界处校验。

### 19.2 资源管理

文件句柄、数据库连接、锁和其他资源必须有清晰定义的生命周期。

### 19.3 并发

并发代码必须文档化同步假设。

共享可变状态必须得到适当保护。

### 19.4 动态变量

动态变量不得被用作显式授权或安全边界的替代品。

### 19.5 错误披露

不得通过错误消息或日志暴露敏感信息。

### 19.6 依赖安全

应该定期审查依赖中的已知漏洞和维护风险。

---

## 20. 代码审查标准

### 20.1 通用要求

所有变更在合并到受保护分支之前必须经过代码审查。

### 20.2 审查检查清单

审查者必须验证以下内容：

**架构**

- [ ] 职责定义清晰。
- [ ] 模块边界得到遵守。
- [ ] 依赖是显式的。
- [ ] 避免了循环依赖。
- [ ] 公共接口有文档记录。

**命名**

- [ ] 文件名使用 kebab-case。
- [ ] 系统名遵循项目约定。
- [ ] 包名遵循项目命名空间。
- [ ] 公共符号命名恰当。
- [ ] 动态变量和常量遵循命名约定。

**包**

- [ ] 包定义使用 `defpackage`。
- [ ] 公共导出是有意为之。
- [ ] 内部符号不被不必要地暴露。
- [ ] 跨包依赖是显式的。
- [ ] 不存在无正当理由的 `::` 访问。

**代码质量**

- [ ] 格式一致。
- [ ] 函数职责清晰。
- [ ] CLOS 使用恰当。
- [ ] 宏避免意外变量捕获。
- [ ] 条件得到正确处理。
- [ ] 不存在未解释的编译器警告。

**测试**

- [ ] 新功能有测试。
- [ ] 失败路径已覆盖。
- [ ] 现有测试通过。
- [ ] 在需要时验证了集成行为。

**文档**

- [ ] 公共 API 有文档字符串。
- [ ] 架构变更已文档化。
- [ ] 必要时更新示例。
- [ ] 在适当情况下更新变更日志。

### 20.3 合并要求

存在以下情况时不得合并变更：

- 所需测试失败。
- 存在未解决的编译器错误。
- 存在新的未解释编译器警告。
- 违反安全要求。
- 公共 API 变更未文档化。
- 缺少所需的架构批准。

---

## 21. 例外与治理

### 21.1 例外

当技术约束证明偏离合理时，可以授予例外。

每个例外必须包括：

- 受影响的规则。
- 技术理由。
- 范围。
- 风险。
- 考虑过的替代方案。
- 批准记录。

### 21.2 批准

影响基础工程约定的变更必须由项目维护者审查。

### 21.3 修订

本 RFC 可以通过后续 RFC 修订。

修订必须说明对现有模块的兼容性影响。

### 21.4 优先级

本 RFC 确立通用工程要求。

更具体的 RFC 可以为特定子系统引入更严格的要求，但不得静默与本文件冲突。

---

## 22. 参考标准与资源

以下资源作为本 RFC 的参考。

### 语言与语义

- ANSI Common Lisp。
- Common Lisp HyperSpec: https://www.lispworks.com/documentation/HyperSpec/Front/

### 工程风格

- Google Common Lisp Style Guide: https://google.github.io/styleguide/lispguide.html
- Lisp-lang Style Guide: https://lisp-lang.org/style-guide/

### 构建与依赖

- ASDF Manual: https://asdf.common-lisp.dev/asdf.html
- Quicklisp: https://www.quicklisp.org/
- ocicl: https://github.com/ocicl/ocicl

### 开发工具

- SBCL: https://www.sbcl.org/
- SLY: https://github.com/joaotavora/sly
- SLIME: https://slime.common-lisp.dev/

### 测试

- FiveAM: https://github.com/lispci/fiveam
- Prove: https://github.com/fukamachi/prove
- Parachute: https://github.com/Shinmera/parachute

### 社区资源

- Awesome Common Lisp: https://github.com/CodyReichert/awesome-cl
- Quickdocs: https://quickdocs.org/

---

## 23. 最终工程标准

下表汇总了强制性基线和推荐默认值。

| 领域 | 标准 |
|---|---|
| 语言 | ANSI Common Lisp |
| 主要实现 | SBCL |
| 构建系统 | ASDF |
| 依赖分发 | Quicklisp / ocicl |
| 源码扩展名 | `.lisp` |
| 文件命名 | lowercase kebab-case |
| 系统命名 | lowercase kebab-case |
| 包命名 | 带项目前缀的小写名称 |
| 包声明 | `defpackage` |
| 公共 API | 显式导出 |
| 内部访问 | 无正当理由不得使用 `::` |
| 变量 | lowercase kebab-case |
| 特殊变量 | `*name*` |
| 常量 | `+name+` |
| 谓词 | `-p` |
| 类 | 单数名词 |
| 宏 | `define-` / `with-` |
| 对象模型 | CLOS |
| 错误处理 | 条件与重启点 |
| 源码组织 | 面向职责 |
| 测试目录 | `t/` |
| 测试框架 | FiveAM |
| 文档 | Markdown + 文档字符串 |
| 编辑器 | Emacs + SLY/SLIME |
| CI/CD | 自动化 |
| 版本管理 | 语义化版本 |
| 代码审查 | 必需 |

### 合规声明

所有官方 Lisp Harness 组件必须遵循 RFC-0000。

新模块在被视为可用于生产之前，必须确立其：

1. 仓库结构。
2. ASDF 系统定义。
3. 包边界。
4. 公共 API。
5. 依赖声明。
6. 测试策略。
7. 文档。
8. CI 配置。

**RFC-0000 确立了 Lisp Harness 生态系统的基础工程契约。**

所有后续 RFC 应该引用本标准，而不是独立重新定义通用工程约定。

---

**RFC-0000 结束**

**文档：** `COMMON-LISP-ENGINEERING-STANDARD.md`
**项目：** Lisp Harness
**RFC：** 0000
**状态：** 已接受 —— 项目基础标准
**版本：** 1.0.0
