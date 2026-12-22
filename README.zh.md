# AILisp Harness

[English](README.md) | 简体中文

一套使用 Common Lisp 和 SBCL 构建的 Lisp 原生 AI Agent Harness。它提供小巧的插件化运行时内核、与模型提供方无关的模型网关、受保护的工具执行、持久化会话以及可扩展的智能体运行时，而非对 LLM API 的薄封装。

## 当前状态

版本 `0.2.0`。M0–M25.5 里程碑已完成，并完成了首轮产品化收尾（端到端验收、性能/稳定性基线、用户文档）、可选真实环境验收、行情数据 MCP 健康检查、双语 RFC 文档，以及架构现代化基础（M26–M35：共享 IR、JSON/传输原语、声明式配置 schema、事件注册表/平台原语、应用服务层与拆分后的控制/CLI 传输层、模型网关与遥测/关联上下文插桩、统一执行后端与显式安全管理器、持久化/检查点/恢复与 runtime lease、智能体运行时与插件生命周期完善及能力提供者注册，以及显式编排模块、层级预算、持久化监督、handoff、任务调度、版本化 DAG 工作流、RFC-0002 多模态内容块、RFC-0003 完整任务生命周期、RFC-0005 agent group/协作策略、结果聚合、版本化共享 blackboard、Security Manager/预算反馈感知的 agent 选择与 group/blackboard/协作运行的持久化投影及崩溃恢复，以及 RFC-0006 能力生命周期、执行后端用量账本/backend 级预算、隔离/配额计划与容器/远程 worker 适配边界）。详情参见 [路线图](docs/roadmap.md) 和 [发布说明](docs/release-notes.md)。

## 产品定位

当前是早期版本的个人 Agent 平台，定位为会话级别的聊天系统。Context 是独立的运行时能力，Session 是唯一的持久化业务核心：持久化消息、轮次、工具调用、Trace/历史、恢复、投影、fork/导出/回放以及 fixture。跨会话记忆、长期项目管理和个人知识库暂不实现，后续通过 RFC（例如 RFC-0007 / M36）逐步引入。

RFC-0001 至 RFC-0006 的核心能力已经实现，并明确记录了部分实现与暂缓项；详见 [RFC-0001–RFC-0006 核心状态核查](docs/rfc-0001-0006-core-status.md)。

## 核心能力

- **Lisp 原生运行时：** CLOS、泛型函数、条件/重启、宏、MOP、ASDF 和 REPL 都是一等架构原语。
- **小巧的插件内核：** 显式插件清单与生命周期、依赖解析、作用域/Effect/服务、类型化事件、分层配置，以及事务化 start/stop/unload/replace。
- **与提供方无关的模型网关：** DeepSeek Messages 与 OpenAI 兼容 HTTP/SSE 适配器、流式协议 v2、重试/超时/取消、模型能力目录、有序模型路由/回退、中间件、token/费用核算，以及带关联上下文的遥测。
- **智能体运行时：** 事件溯源的对话/Trace、有界模型/工具循环、上下文治理与压缩、子智能体、技能、任务/计划、后台作业、持久化顺序工作流，以及支持分支、受限并行波次、重试、审批、定时器、信号与补偿的版本化 DAG 工作流。
- **受保护的工具与执行：** 内置文件系统/搜索/shell/web 工具、权限、审批、失败关闭沙箱策略、MCP/LSP 集成、可选多模态附件、持久化终端/PTY、沙箱化 `run_code`、浏览器/计算机使用适配器协议、git worktree，以及带显式 fail-closed 安全管理器策略层的统一执行后端协议。
- **持久化会话与可观测性：** 文件后端会话代际与日志、投影、搜索、回放、fork/导出、控制协议、无头 NDJSON 事件、诊断，以及 OTLP/HTTP 日志、Trace 和指标。
- **交互接口：** 无头 CLI、交互式 TUI/REPL、Emacs 接口、stdio/回环 TCP 控制服务、ACP 与 SDK JSON-RPC stdio 适配器，以及单用户远程控制客户端。

## 环境要求

- [SBCL](https://www.sbcl.org/)（已用 2.6.11 测试）
- ASDF（SBCL 自带；已用 3.3.1 测试）
- [Quicklisp](https://www.quicklisp.org/beta/)（用于 FiveAM，已用 1.4.3 测试）
- Git、`curl`（默认 `/usr/bin/curl`）、`shasum` 或 `sha256sum`
- 可选：GNU `tar`（`gtar`）、Emacs（字节编译/ERT 检查），以及 macOS `security`（行情数据包装示例使用的 Keychain 助手）

系统直接从本仓库的 `.asd` 文件加载，不会安装到 Quicklisp 的本地项目中。

## 快速开始

加载核心内核系统：

```sh
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "ailh.asd"))' \
  --eval '(asdf:load-system "ailh")'
```

运行 CLI 包装脚本：

```sh
./scripts/ailisp-harness help
./scripts/ailisp-harness version
```

创建 `profile-deepseek.sexp`（切勿在配置档案中写入 API 密钥）：

```lisp
(:id "local"
 :session-directory "/tmp/ailisp-harness-sessions/"
 :providers
 ((:kind :deepseek
   :id :deepseek
   :model "deepseek-chat"
   :credential-env "DEEPSEEK_API_KEY"))
 :provider-id :deepseek
 :model "deepseek-chat"
 :system-prompt "You are a concise assistant."
 :max-turns 8)
```

运行单次提示或交互式聊天：

```sh
export DEEPSEEK_API_KEY="sk-..."
./scripts/ailisp-harness --profile profile-deepseek.sexp run "Introduce yourself."
./scripts/ailisp-harness --profile profile-deepseek.sexp chat --session chat-1
```

若要使用 OpenAI 兼容端点，请使用 `:kind :openai-compatible`，配置 `:base-url`/`:endpoint`，并设置 `OPENAI_API_KEY`。完整 CLI 和配置档案参考请参见 [用户指南](docs/user-guide.md)。构建独立可执行文件：

```sh
./scripts/build-executable.sh /tmp/ailisp-harness
/tmp/ailisp-harness version
```

## 端到端使用流程

### 1. 会话生命周期

```sh
# Create, run, inspect, export, fork, replay, and delete a durable session.
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions create demo \
  --title "AAPL analysis" --metadata owner=me
./scripts/ailisp-harness --profile profile-deepseek.sexp run --session-id demo \
  --json --stream "Summarize AAPL fundamentals."
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions list
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions projection demo \
  --with-messages --with-trace
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions export demo \
  --format markdown --output demo.md
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions fork demo demo-fork \
  --title "What-if"
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions replay demo
./scripts/ailisp-harness --profile profile-deepseek.sexp chat --session demo
./scripts/ailisp-harness --profile profile-deepseek.sexp sessions delete demo-fork
```

### 2. 受保护工具、权限与审批

```sh
./scripts/ailisp-harness --profile profile-deepseek.sexp \
  --permission-mode workspace-write --approval-policy ask --add-dir /data \
  run "Inspect the workspace and summarize risks."
```

使用 `--permission-mode read-only|workspace-write|danger-full-access` 和 `--approval-policy ask|never`。高风险工具（例如 `bash`）在交互式终端中会提示审批；非交互运行会自动拒绝并失败关闭。可使用 `--attach`、`--image` 或 `--file` 附加有界文本/图片/文件。

### 3. 行情数据 MCP 健康检查（不调用 LLM）

从无密钥模板开始，将 `:COMMAND` 指向你安装的 MCP 服务器或本地包装脚本：

```sh
cp profiles/market-mcp.sexp.example ~/.config/ailisp-harness/market-mcp.sexp
# Edit /path/to/... placeholders and :COMMAND; never put secrets in the profile.

./scripts/check-market-mcp.sh --profile ~/.config/ailisp-harness/market-mcp.sexp

# Optional one-shot read-only tool probe through the guarded tool pipeline:
./scripts/check-market-mcp.sh \
  --profile ~/.config/ailisp-harness/market-mcp.sexp \
  --server market-data --call-tool quote --arguments '{"symbol":"AAPL"}'
```

该命令只启动配置档案中已配置的 MCP 服务器，不需要提供方 API 密钥，并报告服务器就绪状态及发现/过滤后的工具。退出码：`0` 健康、`1` 不健康或配置错误、`2` 用法错误。包装脚本示例位于 `examples/market-data-mcp/market-data-mcp-wrapper.sh.example`（复制到私有位置、赋予可执行权限，并设置 `LISP_HARNESS_MARKET_MCP_COMMAND`）。在真实模型调用前先验证 MCP；输出字段与跳过/失败规则参见 [验收指南](docs/acceptance.md)。

### 4. 可选真实环境验收（需主动启用，可能产生 API 费用）

```sh
cp profiles/live-acceptance-deepseek.sexp.example ~/live-acceptance.sexp
# Edit workspace/session/MCP paths; never add API keys to the profile.

export DEEPSEEK_API_KEY="sk-..."
export LISP_HARNESS_LIVE_E2E=1
export LISP_HARNESS_LIVE_PROVIDER=deepseek
export LISP_HARNESS_LIVE_PROFILE="$HOME/live-acceptance.sexp"

# Validate profile/MCP setup and print the cost warning only:
./scripts/check-live-acceptance.sh --dry-run

# After reviewing the warning and provider pricing, make the live call:
LISP_HARNESS_LIVE_OUTPUT_DIR="$HOME/live-acceptance-results" \
  ./scripts/check-live-acceptance.sh \
  --price-input-per-million 0.27 \
  --price-output-per-million 1.10 \
  --price-currency USD
```

使用 OpenAI 模板时设置 `LISP_HARNESS_LIVE_PROVIDER=openai`。缺少启用门控条件时会打印 `SKIP:` 并以 0 退出，不发起网络调用。脚本会打印令牌/费用警告、限制轮次/输出令牌、可选根据用户输入价格计算本地费用估算（非提供方账单），并验证最终回答、NDJSON 事件、持久化会话和 MCP 工具结果。该脚本不会纳入 `scripts/check.sh`；完整跳过条件、选项和输出参见 [验收指南](docs/acceptance.md)。

### 5. Emacs 与协议接口

- Emacs 接口：`emacs/ailisp-harness.el` 提供协议驱动的内省和审批缓冲区；参见 [用户指南](docs/user-guide.md)。
- 控制服务：`serve`（stdio 控制）、`serve socket`、`serve acp`、`serve sdk`；需要时通过 `remote ...` 经回环连接。
- 细节与限制：[架构](docs/architecture.md)、[配置](docs/configuration.md) 和 [可观测性](docs/observability.md)。

## 开发与质量门禁

```sh
./scripts/run-tests.sh          # FiveAM suite (includes acceptance/live/market-MCP suites)
./scripts/check-acceptance.sh   # Focused E2E acceptance suite
./scripts/check-emacs.sh        # Emacs byte-compile + ERT
./scripts/bench.sh              # Deterministic benchmark/stability gate
./scripts/check-coverage.sh     # SBCL sb-cover LCOV gate (default minimum 40%)
./scripts/check-release.sh      # Reproducible release + executable smoke
./scripts/check-docs.sh         # Bilingual README structure/code/link consistency
./scripts/check.sh              # Full quality gate
```

当前基线：`./scripts/check.sh` 通过，零编译器警告，10791 项 FiveAM 检查（10789 项通过，2 项需主动启用的真实提供方跳过项）、6 项 Emacs ERT 测试、覆盖率门禁（67.2%）和可复现发布检查。测试套件包含验收、真实环境验收、行情 MCP 健康检查、文档一致性、仓库合规、property、portability、stress 以及 M32–M35 检查。测试报告写入 `build/reports/`，覆盖率报告写入 `coverage/`；CI 将其分别上传为 `test-reports` 与 `coverage-report` artifact。详情参见 [性能与稳定性](docs/performance.md) 和 [发布说明](docs/release-notes.md)。

当面向用户的 CLI、配置档案、脚本、工作流或文档行为发生变化时，请同步更新 `README.md` 与 `README.zh.md`。

## 项目结构

```text
ailisp-harness/
├── src/                 # Capability modules organized by ASDF system
├── t/                   # Module-organized FiveAM suites, support, fixtures, property/portability/stress
├── docs/                # Detailed guides, architecture, acceptance, performance, RFCs
│   └── rfcs/            # RFC-0001–RFC-0018 in English/中文 + glossary
├── scripts/             # CLI wrapper, quality gates, live/MCP helpers
├── profiles/            # Safe profile templates (live acceptance, market MCP)
├── examples/            # Local wrapper examples
├── emacs/               # Emacs interface and ERT tests
├── plugins/             # Example plugin
├── ailh.asd             # Product entry point + sibling system loader
├── ailh-*.asd           # Capability and product ASDF systems
├── ailh-plugin-example.asd
├── ailh-tests.asd
├── CHANGELOG.md         # Release history (Keep a Changelog)
├── CONTRIBUTING.md      # Contribution workflow and validation gates
├── CODE_OF_CONDUCT.md   # Community conduct policy
├── LICENSE              # GNU Affero General Public License v3.0 only
└── .editorconfig        # Shared editor defaults
```

## 文档

| 文档 | 内容 |
| --- | --- |
| [开发指南](docs/developer-guide.md) | 仓库结构、架构边界、开发流程、测试与提交检查清单 |
| [命名例外](docs/naming-exceptions.md) | 已记录的 RFC-0000 命名例外：线协议标识符、生成访问器与内部前缀 |
| [贡献指南](CONTRIBUTING.md) | 贡献流程、编码规范、验证门禁与许可条款 |
| [变更日志](CHANGELOG.md) | 重要项目变更与发布历史 |
| [用户指南](docs/user-guide.md) | CLI、配置档案参考、Lisp API、工作流、限制 |
| [架构](docs/architecture.md) | 已实现架构与子系统细节 |
| [RFC-0001–RFC-0006 核心状态](docs/rfc-0001-0006-core-status.md) | 当前代码核查：已实现核心、部分实现与暂缓项 |
| [持久化后端计划](docs/persistence-backends.md) | 可选 SQLite/PostgreSQL 存储计划 |
| [架构决策](docs/architecture-decisions.md) | 设计依据与权衡 |
| [验收指南](docs/acceptance.md) | 自动化/手动验收、MCP 健康检查、真实环境验收 |
| [性能与稳定性](docs/performance.md) | 基准工作负载、不变量与基线 |
| [错误码](docs/error-codes.md) | 控制/CLI/提供方错误与退出码参考 |
| [可观测性](docs/observability.md) | 投影、诊断、OTLP 导出 |
| [JSON 事件](docs/json-events.md) | 无头 NDJSON 事件 schema |
| [发布说明](docs/release-notes.md) | 发布历史与已知变更 |
| [路线图](docs/roadmap.md) | 已完成里程碑与后续工作 |
| [RFC 索引](docs/rfcs/README.md) | RFC-0001–RFC-0018（English + 中文） |
| [RFC 术语表](docs/rfcs/glossary.md) | 规范双语 RFC 术语 |
| [开发规则](AGENTS.md) | 编码智能体开发规则 |

## 主要限制

- 具体提供方的 HTTP/SSE 传输依赖外部 `curl`；仅实现 DeepSeek Messages 与 OpenAI 兼容聊天补全适配器。
- 进程内工具处理器保留宿主 Lisp 权限；OS 沙箱仅作用于被包装的子进程，按平台尽力而为/失败关闭。浏览器/计算机使用适配器默认禁用且需要受信任适配器；PTY/终端支持依赖 SBCL/POSIX；`run_code` 使用配置的本地语言可执行文件，不提供实时工具桥。
- MCP HTTP 服务端发起回调不受支持并采用失败关闭；通知只能通过读取响应或 ping 轮询获取；OAuth 仅支持配置令牌/环境变量；LSP 仅支持 stdio/UTF-16，无推送式诊断或工作区文件 create/rename/delete。
- 旧的单工厂工作流 API 仍为顺序执行；M35 新增版本化 DAG 工作流（分支、受限并行波次、重试、定时器、信号、审批、补偿），RFC-0005 新增进程内 agent group、统一协作策略、结果聚合/冲突解决与版本化共享 blackboard。agent/coordinator 选择已接入 Security Manager 策略与执行预算反馈（含执行用量账本），group/blackboard/协作运行可通过 session 扩展事件持久化投影、恢复并识别崩溃中断；能力具备签发/校验/委派/撤销/过期生命周期、backend 级用量预算与隔离/配额计划；容器/远程 worker 已提供安全配置校验、驱动/通道抽象、worker 注册与协议校验等适配边界，但具体 Docker/Podman/OCI 运行时、网络传输/mTLS、镜像签名与远程签名能力仍暂缓。分布式/多进程协作与 blackboard、共享/远程账本及 OS 级配额强制仍暂缓。后台作业/计划/目标状态有内存态或建议性限制；受管子代理支持异步等待，但依赖配置的会话后端。
- 当前早期版本聚焦会话级别聊天：跨会话记忆、长期项目管理和个人知识库尚未实现（计划由 RFC-0007 / M36 引入）。RFC-0001–RFC-0006 核心路径已实现，但逐请求 tool-choice 控制、Anthropic/Gemini 适配器、分布式/多进程协作、共享执行账本、签名远程能力、具体容器/远程 worker 运行时、网络传输/mTLS 以及关系型持久化等仍为部分实现或暂缓项；详见 [RFC 核心状态核查](docs/rfc-0001-0006-core-status.md)。
- 本地认证为单用户 bearer 令牌；无 TLS、多用户授权或 Web Remote API（ACP/SDK 适配器仅支持本地 stdio）。
- 真实环境验收需主动启用，需要用户凭据和用户配置的行情数据 MCP；不捆绑厂商行情数据适配器，价格估算为本地估算而非提供方账单。切勿在配置档案中写入密钥。

完整限制和配置参考请参见 [架构](docs/architecture.md) 与 [用户指南](docs/user-guide.md)。

## 许可证

Copyright (C) 2026 AILisp Harness contributors.

AILisp Harness 仅采用 GNU Affero General Public License v3.0 许可。
完整许可文本见 [LICENSE](LICENSE)。
