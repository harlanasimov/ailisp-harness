# 开发指南

[English](developer-guide.md) | 中文

本文面向需要阅读、调试或修改 AILisp Harness 源码的开发者。用户侧 CLI、
配置和工作流请先阅读 [用户指南](user-guide.zh.md)；系统分层、模块职责和 RFC
对应关系请结合 [架构文档](architecture.zh.md) 与
[架构决策](architecture-decisions.zh.md) 阅读。

## 1. 开发环境与最小启动

主要依赖：

- SBCL（仓库当前验证环境为 2.6.11）；
- ASDF（通常随 SBCL 提供）；
- Quicklisp + FiveAM，用于测试；
- Git、`curl`；文档、Emacs、发布与覆盖率检查可能使用各自的附加工具。

在仓库根目录加载主系统：

```sh
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "ailh.asd"))' \
  --eval '(asdf:load-asd (truename "ailh-tests.asd"))' \
  --eval '(asdf:load-system "ailh")'
```

`ailh.asd` 是产品入口（`ailh`），并负责加载仓库中的兄弟系统定义。
能力系统定义在根目录的 `ailh-*.asd`，与包命名保持统一的 lowercase kebab-case 前缀。
不要假设直接加载一个源码子目录即可加载完整依赖，应通过对应的 ASDF 系统加载。

常用仓库入口：

```sh
./scripts/run-tests.sh
./scripts/ailisp-harness help
./scripts/ailisp-harness version
./scripts/check-acceptance.sh
./scripts/check-emacs.sh
./scripts/check-docs.sh
./scripts/check.sh
```

除非只在迭代某个小范围功能，否则不要把优化后的局部验证当作完成标准；代码、
运行时或兼容性改动应最终执行 `./scripts/check.sh`。

## 2. 仓库地图

主要目录如下：

- `src/<component>/`：Common Lisp 实现，按 kernel、LLM、agent、session、
  tools、persistence、orchestration 等能力拆分；
- `t/`：按模块组织的 FiveAM 测试（`support/`、各模块目录、`property/`、`portability/`、`stress/`）及确定性 fixtures；
- 根目录文档：`README.md`/`README.zh.md`、`LICENSE`、`CHANGELOG.md`、`CONTRIBUTING.md`、`CODE_OF_CONDUCT.md`、`.editorconfig`；
- `scripts/`：CLI 包装、测试、验收、文档、Emacs、benchmark、覆盖率与发布门禁；
- `emacs/`：Emacs Lisp 接口与 ERT 测试；
- `profiles/`：配置模板；
- `examples/` 与 `plugins/`：集成及插件示例；
- `docs/`：架构、指南、验收、观测和发布文档；
- 根目录 `ailh*.asd`：ASDF 系统定义；
- `AGENTS.md`：编码智能体和贡献者应遵循的工程约束。

修改代码前先定位：

1. 公开入口或包名；
2. 对应 ASDF system 的依赖和 `:components` 顺序；
3. 现有实现及相邻模块；
4. 已覆盖该行为的测试文件和 FiveAM suite；
5. 会受影响的用户文档、协议或兼容性说明。

可先用文件名和符号搜索建立调用链，例如从 CLI 命令、control
service、runtime/service 入口向下追踪到具体实现，而不是只修改一个孤立文件。

## 3. 分层与依赖方向

仓库的核心原则是保持 Kernel 小而无能力依赖，能力通过分层模块、插件或应用
服务提供。常见依赖方向可概括为：

```text
ailh-kernel
  -> ailh-foundation
  -> ailh-llm / ailh-execution
  -> ailh-tools
  -> ailh-agent
  -> ailh-session / ailh-agent-lifecycle
  -> ailh-orchestration / ailh-integrations
  -> ailh-control
  -> ailh-cli
  -> ailh-product
```

具体模块的依赖可能更窄，应以对应 `.asd` 文件为准。重要约束：

- Kernel 不应依赖 agent、LLM、tool、session 或 workflow 能力；
- interface 与 implementation 分开，公共协议优先使用 CLOS、Generic Function
  和条件；
- agent 逻辑、具体 provider、tool 定义、tool execution 和 session state 不应
  相互隐式耦合；
- 不新增反向依赖或 ASDF 循环依赖；
- 应按上下文显式注入依赖，不把隐藏的可变全局状态作为模块间契约；
- 能力模块通常应能在独立 ASDF system 中加载和测试。

公共依赖和初始化入口应优先通过包、context、registry、service 或协议暴露；
不要仅为方便跨模块调用而依赖随意导出的符号或包 nickname。

## 3.1 重构冻结规则（R0–R6）

架构重构按 [重构路线图](refactoring-roadmap.zh.md) 中的 R0–R6 工作流推进。
在此期间：

- 不得向当前单体目录 `src/control/`、`src/orchestration/`、`src/session/`
  加入新的领域逻辑；只有迁移任务可以把已有代码移出这些目录。
- 新代码应放入 [目标所有权矩阵](architecture.zh.md) 与 ADR-0101 描述的
  目标模块或协议模块。
- 遗留依赖只能作为架构测试中的显式临时例外，必须包含所有者和移除里程碑；
  不得在其上构建新功能。
- 基线保存在 [架构基线指标](architecture-baseline.zh.md)；迁移任务后运行
  `./scripts/architecture-metrics.sh`，并在任务报告中记录有意的指标变化。

## 4. 代码组织与命名

Common Lisp 模块一般遵循：

- 一个显式包对应一个模块；
- 使用 `defpackage`，用 `#:...` 管理不导出的内部符号；
- 只导出稳定公共 API；
- 跨模块调用使用限定符号；
- 类名采用 lowercase kebab-case 单数名词（例如 `agent`、`tool`），并遵循 `make-...`、`...-p`、`*special*`、`+constant+`、
  `with-...` 等现有惯例命名；
- 可扩展行为使用 Generic Function；公共类、条件、函数和 Generic Function
  应补充文档或 `:documentation`；
- structured condition 通常放在模块或 harness error 层次中，并提供有用的
  `:report` 上下文；
- 资源使用 `unwind-protect` 清理流、文件、进程、锁等；
- special variable 只用于有意的动态绑定，离开作用域前恢复；
- shared mutable state 使用明确同步机制，不使用隐式全局状态。

新文件必须加入正确的 `.asd` 的 `:components`，而且应保持 ASDF `:serial`
或模块现有依赖顺序。测试专用依赖应保留在 `ailh-tests` 中，不应悄悄成为运行时
核心依赖。

安全、文件、进程、网络和配置相关代码需要额外注意：

- S-expression 文件读取应禁用 `*read-eval*`、拒绝尾随数据并限制输入；
- 不对 untrusted 数据调用 `eval`；
- 使用 UIOP 做 pathname/subprocess 操作；
- 文本 I/O 明确使用 UTF-8；
- 不拼接 untrusted 字符串构造 shell 命令；
- 模型输出、工具参数、MCP/LSP 消息、附件、URL、profile 和环境输入都应视为
  untrusted；
- tool call 应走统一 guarded pipeline，不绕过权限、审批、sandbox、审计和
  输出边界；
- `run_code` 等外部执行不能直接在主 Lisp image 中执行任意模型生成代码。

### 4.1 主机平台与传输适配器

SBCL 专属 API 只允许出现在两个适配器实现文件中：

- `src/kernel/platform/native-runtime.lisp` 通过 `runtime-adapter` 协议和
  `ailh-platform` 公共门面封装 `sb-ext`、`sb-sys`、`sb-posix`、`sb-thread`
  与 `sb-unix`（`with-runtime-adapter`、`run-host-program`、`host-process-*`、
  UTF-8 转换、有限数检查、环境变量/命令行/路径、超时、中断与镜像保存）。
- `src/foundation/transport/native-socket.lisp` 通过 `socket-adapter` 协议与
  `ailh-transport` TCP 门面封装 `sb-bsd-sockets`（`with-socket-adapter`、
  `open-tcp-listener`、`open-tcp-connection` 以及 listener/connection 操作）。

其他模块必须调用公共门面或通用协议，不能直接引用 SBCL 包或写
`#+sbcl`/`#-sbcl` 分支。`fake-runtime-adapter` 与 `fake-socket-adapter`
记录操作并支持按操作覆盖，用于确定性测试；`t/kernel/platform-tests.lisp` 与
`t/foundation/transport-tests.lisp` 覆盖原生兼容性和 mock 行为，
`t/architecture/architecture-tests.lisp` 校验源码边界。测试 fixture 与原生兼容性测试可以
直接使用实现专属辅助。

### 4.2 API 导出、错误策略与模块拆分

- package 只导出经过审计的公共 API；新增导出前应检查源码、测试、脚本、文档和
  动态符号查找中的实际使用。内部辅助保持未导出，跨系统调用使用限定符号。
- 生产代码禁止使用 `ignore-errors`。最佳努力清理使用
  `ailh-kernel:with-cleanup-errors-ignored`（restart `:ignore-cleanup-error`），
  最佳努力探测使用 `ailh-kernel:with-best-effort-value`（restart
  `:use-best-effort-value`）；其他错误边界使用显式
  `handler-case`/`handler-bind`。调用方需要无超时重跑
  `call-with-runtime-timeout` 时使用 `:continue-without-timeout` restart。
- 动态 special variable 默认属于内部实现；仅经过评审的白名单允许导出
  （`*control-host*`、`*control-plane*`、`*current-platform*`、
  `*runtime-adapter*`、`*socket-adapter*`）。事件注册表和遥测原始特殊变量
  应通过对应 `with-...` 宏绑定。
- 领域拥有的 event/payload codec 通过 `ailh-event-registry` 注册 descriptor；
  session 错误/序列化包装层与持久化适配器不得导入或按具体 agent 事件类分支。
- Agent 运行时消费者通过 `ailh-agent-protocol` 泛型函数处理 run 状态/转换、
  context hook、事件查询、工具分发、生命周期观测和运行入口。
  `ailh-agent-protocol` 只导入 kernel，不得依赖具体 provider、session、tool
  或 control package；`ailh-agent` 在 `runtime-protocol.lisp` 中实现该协议。
- 源码文件保持在 1000 行以内，package 定义保持在 600 行以内；拆出的同 package
  伴随文件按依赖顺序登记到所属 `.asd`。
- 测试与 benchmark package 使用 `(:use #:cl)` 加显式 `:import-from`，不要再把
  项目 package 加入 `:use`。`t/architecture/compliance-tests.lisp` 强制检查无
  `ignore-errors`、特殊变量白名单、显式导入、文件大小上限、模块化测试目录和
  CI 报告上传配置。

## 5. 常见修改入口

修改前先判断应落在哪一层：

| 修改目标 | 通常涉及的位置 |
| --- | --- |
| Kernel/platform 原语、插件生命周期 | `src/kernel/`（`ailh-kernel`） |
| 配置、事件注册表、JSON、IR、transport、遥测 | `src/foundation/`（`ailh-foundation`） |
| LLM 网关、流式、路由和 provider | `src/llm/`（`ailh-llm`） |
| Security、policy、capability、execution core | `src/execution/`（`ailh-execution`） |
| 工具定义、受保护执行管线和执行适配器 | `src/tools/`（`ailh-tools`） |
| Agent 运行时协议、run 状态/转换、context hook、事件查询、工具分发、生命周期观测 | `src/agent/protocol/`（`ailh-agent-protocol`） |
| Agent loop、事件、事件 codec、上下文治理与协议实现 | `src/agent/`（`ailh-agent`、`ailh-agent-codec`） |
| Session、附件和持久化/恢复 | `src/session/`（`ailh-session`） |
| Agent 定义、生命周期和调度 | `src/agent-lifecycle/`（`ailh-agent-lifecycle`） |
| 编排、任务、workflow 和 subagent | `src/orchestration/`（`ailh-orchestration`） |
| MCP/LSP 和外部集成 | `src/integrations/`（`ailh-integrations`） |
| 内置工具、runtime、管理、control、services、protocols、可观测性 | `src/control/`（`ailh-control`） |
| CLI 和交互接口 | `src/cli/`（`ailh-cli`） |
| 完整产品聚合 | `ailh-product` |
| Emacs 接口 | `emacs/` |

该表是定位起点，不是强制分层。若改动跨越多个模块，先检查依赖方向和兼容性；
可以提取共享接口，但不要为了一次修改建立反向依赖或主干式全局 registry。

## 6. 测试与新增测试

仓库默认测试入口是：

```sh
./scripts/run-tests.sh
```

它加载 `ailh.asd` 与 `ailh-tests.asd`，运行 `ailh-tests` 的 FiveAM 测试。所有生产 ASDF system 的 `test-op` 也都委托到 `ailh-tests`。

测试按模块组织在 `t/` 下：

```text
t/
├── package.lisp, suite.lisp   # 测试 package 与 FiveAM suite 结构
├── support/                   # 共享辅助函数、测试插件、mock server
├── fixtures/                  # 确定性测试数据
├── kernel/, foundation/, llm/, execution/, tools/, agent/, session/,
│   agent-lifecycle/, orchestration/, integrations/, control/, cli/,
│   plugins/, acceptance/, architecture/
├── property/                  # 属性不变量测试（:ailh-property）
├── portability/               # 适配器/编码可移植性测试（:ailh-portability）
└── stress/                    # 有界压力测试（:ailh-stress）
```

模块测试只允许依赖 `t/support/` 中的共享辅助定义（由 `ailh-tests.asd` 的
`support` 模块加载），不要让一个测试文件依赖另一个测试文件中的定义。
`property`、`portability` 与 `stress` 套件属于 `:ailh` 根套件；可用
`AILH_STRESS_SCALE` 放大压力测试工作量（默认 `1`）。

`run-tests` 会写出 `build/reports/fiveam-junit.xml` 与
`build/reports/fiveam-summary.txt`（可用 `AILH_TEST_REPORT_DIR` 覆盖目录）。
`./scripts/check-coverage.sh` 会写出 `coverage/lcov.info` 与
`coverage/summary.txt`。GitHub Actions 将它们分别上传为 `test-reports` 与
`coverage-report` artifact；生成的报告不纳入版本控制。

行为改动应增加聚焦测试，覆盖：

- 正常路径；
- 边界、错误和异常恢复；
- 权限、审批、policy 和数据校验；
- 序列化、版本或迁移兼容性；
- 并发、取消、超时和 cleanup（若该行为涉及）；
- 相应的 property/portability/stress 影响。

新增测试文件应：

1. 将文件放入所属模块目录；
2. 在 `ailh-tests.asd` 对应 `:module` 中登记；
3. 在 `t/suite.lisp` 注册或复用合适的 FiveAM suite；
4. 在测试 package 中导入所需实现符号；
5. 保持测试确定性、离线和相互独立；
6. 清理临时目录、恢复动态状态、终止外部进程。

优先扩展与目标模块相邻的现有测试文件。不要把普通 accessor、常量或仅对实现
细节的断言写成测试；测试应能在相应行为缺失或错误时失败。

默认门禁不应依赖真实 provider、凭据或付费网络调用。live、market-data 和
凭据相关检查必须 opt-in，并提供清晰 skip/warning。

## 7. 调试与迭代

推荐先用最小 ASDF/脚本复现，再逐步扩大到完整门禁：

```sh
# 加载并编译目标系统（示例）
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "ailh-tools.asd"))' \
  --eval '(asdf:load-system "ailh-tools")'

# 编译并运行完整 FiveAM 测试
./scripts/run-tests.sh

# 聚焦文档、Emacs、验收或其他门禁
./scripts/check-docs.sh
./scripts/check-emacs.sh
./scripts/check-acceptance.sh
```

若要在 SBCL REPL 调试，可加载对应 `.asd` 后加载需要的 system，再在包的
qualified symbol 或包 nickname 下调用现有公开入口。不要在仓库文档或代码里
加入临时的全局读表、秘密、网络地址或机器专属路径。

遇到失败时先区分：

- ASDF/system 或包加载失败；
- 编译器警告/错误；
- FiveAM assertion/failure/skip；
- CLI 或协议的集成失败；
- 文档一致性失败；
- benchmark、覆盖率或 release 环境失败。

不要用成功形态的 fallback 或广泛 `handler-case` 隐藏根因。模块边界应信号
结构化 condition，并保留足够上下文供上层日志、diagnostics 和测试判断。

## 8. 文档与兼容性

改动公共接口、CLI、profile、control/ACP/SDK、session、event 或用户工作流时，
应同步更新直接相关文档：

- [架构](architecture.zh.md)：已实现架构与模块边界；
- [架构决策](architecture-decisions.zh.md)：显著权衡与 ADR；
- [用户指南](user-guide.zh.md)：CLI、profile、Lisp API 与限制；
- [验收指南](acceptance.md)：自动化与手动验收；
- [观测与错误文档](observability.md)、[错误码](error-codes.md)、
  [JSON events](json-events.md)：协议、诊断与错误码；
- [路线图](roadmap.md)、[发布说明](release-notes.md)：范围与发布状态；
- 跨模块协议或语义提案：仅在 `docs/rfcs/` 下维护配套中英文 RFC，
  不在普通开发指南中代替 RFC。

修改 `README.md` 或 `README.zh.md` 后运行 `./scripts/check-docs.sh`。
不要留下未经验证的测试数量、基线、版本或平台支持声明；行为、门禁和已知
限制变化时同步更新。

兼容性表面包括 CLI flags、profile 格式、control/ACP/SDK schemas、session 文件、
event schema 和 MCP/LSP 集成。故意 breaking 时应提供版本/迁移或协商机制，
并在架构决策和用户文档中说明。

## 9. 完成前检查清单

提交前至少确认：

- 已阅读目标模块、相邻实现、测试和直接相关文档；
- ASDF system、包和依赖方向正确，没有新增循环；
- 新/修改行为有聚焦测试且不依赖实时凭据；
- clean compilation 无新增 warning；
- 已运行最小覆盖变更的门禁；
- runtime 代码改动已运行 `./scripts/check.sh`（或明确报告无法运行的环境项）；
- README 若变化已运行 `./scripts/check-docs.sh`；
- `git diff --check` 和 `git --no-pager diff` 已审查；
- 临时文件、coverage/release/session artifacts、secret 和无关改动已清理；
- 已说明测试、skip、失败、已知限制和后续工作。

完整工程约束与最终报告格式见仓库根目录 [AGENTS.md](../AGENTS.md)。
