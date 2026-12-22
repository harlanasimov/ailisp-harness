# Lisp Harness 功能列表与使用指南

本文面向普通用户和首次接入的开发者，基于当前代码（`0.1.0`，M0–M25.5 及架构现代化 M26–M35 已完成）整理可用功能、CLI/Emacs 用法、配置方式、Lisp API 入口和已知限制。

> 运行环境：SBCL（当前验证 2.6.11）、ASDF、`curl`。测试需要 Quicklisp + FiveAM；Emacs 接口可选。项目不修改全局 Emacs/SBCL 配置。

## 产品定位与当前范围

当前早期版本是**面向会话级别聊天的个人 Agent 平台**：

- **Session 是唯一的持久化业务核心**：消息、轮次、工具调用/结果、Trace/状态、token 用量、压缩事件、历史投影、恢复、fork/导出/回放以及 fixture 都以事件溯源方式存放在 `lisp-harness-session` 的持久化会话中（默认内存/文件 backend）。
- **Context 是独立的运行时能力**：Prompt 组装、工作区指令、token 预算、上下文治理/压缩、artifact/内容存储以及 context controller/governor 接缝位于 `lisp-harness-context` 与 agent runtime，它消费会话历史，但不是第二套持久化业务模型。
- **当前重点**：先把会话、消息、恢复和历史管理做好。
- **后续版本再引入**：跨会话记忆、长期项目管理和个人知识库暂不实现，计划由 RFC-0007 / M36 的 Memory & Knowledge 能力逐步引入；M33 的持久化基础设施（状态仓库、检查点、outbox/inbox、幂等、对账、lease、恢复）是可选运行时支撑，不是新的业务持久化核心。

RFC-0001 至 RFC-0006 的核心能力核查结论（已实现 / 部分实现 / 暂缓）：

| RFC | 核心状态 | 当前已实现核心 | 部分或暂缓项 |
| --- | --- | --- | --- |
| RFC-0001 架构 | 核心已实现 | 小内核/Context/服务/类型化事件/配置/内省、插件、模型网关、Agent/工具、会话持久化与回放、安全/执行、可观测性、CLI/控制/Emacs | Memory/Knowledge（M36/RFC-0007）、DSL（M37）、身份治理（M39）、镜像生命周期/部署/HA（M40）、可选关系型持久化（仅设计计划） |
| RFC-0002 网关/Provider | 核心已实现，接口面部分完成 | 与 Provider 无关的消息/请求/流式 v2 协议，text/reasoning/image/file/audio/video/document/JSON/refusal/untrusted-text/tool-result/tool-call 内容块，工具调用、重试/超时/取消、路由/回退、能力目录（含 audio/video/documents）、中间件、用量/费用与遥测，DeepSeek Messages + OpenAI-compatible 适配器与不支持内容块的 fail-closed 处理 | 逐请求 tool-choice 控制、Anthropic/Gemini 适配器、模型别名、独立熔断器；DeepSeek 原生音频/视频输出不支持；暂无增量多模态流式 delta |
| RFC-0003 运行时/Context | 核心已实现，选择/持久化部分完成 | Agent 定义/实例/运行、事件溯源循环/Trace、工具、上下文治理/压缩、预算、暂停/恢复、检查点/恢复、完整 RFC 任务生命周期/转换表/结果/结构化错误、调度器/恢复集成、handoff/委派、中间件/调度器 | 按负载/安全策略/预算的高级任务选择、PostgreSQL 持久化 |
| RFC-0004 插件生命周期 | 核心已实现，生态部分完成 | 清单/schema/兼容性/依赖、显式 resolve/install/dispose/health/migrate/upgrade、事务替换、服务/Effect/Scope/事件/配置/secret 引用、本地插件仓库与管理 | 外部插件协议/信任/签名/市场、插件 DSL（M37）、持久化关系型插件注册表 |
| RFC-0005 编排 | 核心、协作策略、本地安全/预算选择与持久化协作已实现 | 版本化 Agent descriptor/注册表、任务 DAG/存储、调度器、消息 router、handoff、supervisor/恢复、层级预算、coordinator/递归取消、顺序与版本化 DAG 工作流、持久化投影、static/dynamic/hierarchical/peer agent group 与生命周期/注册表/审计、统一协作策略接口（sequential/parallel/hierarchical/supervisor-worker/debate-review/blackboard/dynamic）、结果聚合/冲突解决、版本化共享 blackboard、接入 Security Manager 策略与执行预算反馈的 agent 选择、group/blackboard/协作运行的扩展事件投影恢复与崩溃中断识别 | 分布式/多进程调度与共享 blackboard、共享/远程执行账本与 OS 级配额强制 |
| RFC-0006 执行/安全 | 本地核心、能力生命周期与执行后端用量账本已实现，高级后端暂缓 | 安全管理器/主体/策略/决策/审批、`<capability>` 能力签发/校验/委派/撤销/过期/有效能力查询、执行 profile/请求/结果/服务协议、capability token 校验、执行用量账本与 backend 级预算、function/local-process 后端及 terminal/browser/computer/worktree 门面、文件系统/进程/网络/secret 边界、OS 沙箱后端、审计/遥测 | 签名/远程能力、容器/远程 worker/GPU 后端、远程协议/mTLS、镜像供应链/签名、OS 级配额强制、共享/远程账本、通用子进程网络隔离（尽力而为） |

完整逐项核查、代码位置和已知限制见 [RFC-0001–RFC-0006 核心状态](rfc-0001-0006-core-status.md)。该结论是对当前早期版本代码的核查，不代表每份 RFC 的全部条款均已完成。

## 1. 快速开始

### 1.1 查看 CLI 帮助和版本

```sh
./scripts/lisp-harness help
./scripts/lisp-harness version
```

输出示例：`lisp-harness 0.1.0 (control protocol v1, release M25)`。

### 1.2 最小 profile

Profile 是安全的 S-expression 属性列表（不会执行代码，拒绝未知/重复键，禁止 raw secret）：

```lisp
;; profile.sexp
(:id "local"
 :session-directory "/tmp/lisp-harness-sessions/"
 :plugin-directory "/Users/wyg/projects/lisp-harness/plugins/"
 :start-plugins t
 :max-turns 8)
```

使用持久化会话目录（也可以不写 profile，直接用 `--session-dir DIR`）：

```sh
./scripts/lisp-harness --profile profile.sexp sessions create demo --metadata owner=me
./scripts/lisp-harness --profile profile.sexp sessions list
./scripts/lisp-harness --profile profile.sexp sessions projection demo --with-messages --with-trace
./scripts/lisp-harness --profile profile.sexp sessions update demo --title "量化分析"
./scripts/lisp-harness --profile profile.sexp sessions fork demo demo-fork --title "分支"
./scripts/lisp-harness --profile profile.sexp sessions export demo --format markdown --output demo.md
./scripts/lisp-harness --profile profile.sexp sessions export demo --format json
./scripts/lisp-harness --profile profile.sexp sessions replay demo
./scripts/lisp-harness --profile profile.sexp sessions pick
```

### 1.3 配置 LLM provider 并运行

Provider 凭据只能通过环境变量或命名引用提供，不能写进 profile：

```lisp
;; profile-deepseek.sexp
(:id "local"
 :session-directory "/tmp/lisp-harness-sessions/"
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

```sh
export DEEPSEEK_API_KEY="sk-..."
./scripts/lisp-harness --profile profile-deepseek.sexp run "你好，介绍一下你自己"
./scripts/lisp-harness --profile profile-deepseek.sexp chat --session chat-1
./scripts/lisp-harness --profile profile-deepseek.sexp run --json --stream --session-id chat-1 "继续分析"
./scripts/lisp-harness --profile profile-deepseek.sexp run --json - < task.txt
./scripts/lisp-harness --profile profile-deepseek.sexp run --attach notes.txt "分析 @notes.txt"
./scripts/lisp-harness --profile profile-deepseek.sexp context chat-1 --with-instructions
./scripts/lisp-harness --profile profile-deepseek.sexp model
./scripts/lisp-harness --profile profile-deepseek.sexp orchestration chat-1
./scripts/lisp-harness --profile profile-deepseek.sexp skills list
./scripts/lisp-harness --profile profile-deepseek.sexp skills reload
./scripts/lisp-harness --profile profile-deepseek.sexp workflows list
./scripts/lisp-harness --profile profile-deepseek.sexp workflows run flow --input "AAPL" --session chat-1 --run-id r1
./scripts/lisp-harness --profile profile-deepseek.sexp workflows resume flow r1 --session chat-1
./scripts/lisp-harness --profile profile-deepseek.sexp workflows status chat-1 --run-id r1
```

`chat` 中输入 `/quit`、`:quit`、`:exit` 或 `quit` 退出。OpenAI 兼容服务可用 `:kind :openai-compatible`，并设置 `:base-url`/`:endpoint`（默认凭据环境变量为 `OPENAI_API_KEY`）。

终端中 `run`/`chat` 默认流式显示助手增量文本、工具进度/结果、状态/token 用量与错误；非 TTY 或 `--no-stream` 时回退为只输出最终回答。`chat` 在 TTY 上默认使用全屏 TUI 外壳，`--plain` 切换为行式流式 REPL。交互模式下审批/问题会提示终端输入；非交互运行会自动拒绝审批、自动回答并给出说明，不会挂起。

### 1.4 构建独立可执行文件

```sh
./scripts/build-executable.sh /tmp/lisp-harness
/tmp/lisp-harness version
/tmp/lisp-harness help
```

独立可执行文件是平台相关、未签名的；测试/Quicklisp 依赖不会被打包进去。

## 2. 功能总览

| 领域 | 可用功能 |
| --- | --- |
| 插件内核 | 插件生命周期（注册/初始化/启动/停止/卸载/替换）、依赖和版本约束、配置校验、生命周期事件和观察者、诊断、快照/内省、`plugin.sexp` 发现和 ASDF 加载、服务注册表、效果/disposer、层级 scope、分层配置、事务性替换 |
| LLM Provider | Provider 抽象、消息/工具调用/用量模型、同步补全和流式协议 v2、内容块、取消、重试/超时/错误分类、脚本 fake provider、录制/回放 provider、DeepSeek Messages 和 OpenAI-compatible HTTP/SSE 适配器、环境/内存凭据解析和脱敏 |
| Agent Runtime | 事件日志源真、显式 turn/step 状态机、hook、steer/followup 收件箱、协作取消、步级重试、模型/工具步骤 trace、会话投影 |
| 工具与安全 | 工具定义/注册表/执行器、参数 schema 校验、权限声明、审批 hook/策略、预执行 hook、guard、失败关闭沙箱协议和平台后端、路径/进程边界、超时/取消、并行安全工具批次、审计事件和指标 |
| 内置工具（M20/M25.2） | `read`/`write`/`edit`/`apply_patch`/`glob`/`grep`/`read_image` 文件系统与图片检查工具、`bash` 一次性受控 shell、`web_fetch`/`web_search` 网页与搜索（域名/沙箱/重定向/大小限制、curl 回退与可注入 transport）、`ask_user_question` 控制 host 问答、`read_artifact` 大输出 artifact 读取；统一经过权限/审批/沙箱/审计/指标管线 |
| 会话与回放 | 持久化 session backend（内存/文件）、事件日志 generation+journal、校验和、截断恢复、session handle、投影、查询、搜索、fixture 录制/回放/刷新、快照和 replay |
| 上下文治理 | Prompt section 注册表、工作区指令链、token 预算/计量、上下文压力、日志压缩/裁剪、溢出恢复、内容寻址 artifact、工具输出 spill 和持久化引用 |
| 编排（M23 产品化） | Skill 分层目录和懒加载（runtime 默认注入 catalog、`/skill`/`skills` CLI 重载）、任务 DAG（`task_*` 工具 + CAS/依赖）、todo/plan 模式/goal、后台 job 模板与 `job_run_due`、顺序 workflow（`workflow.sexp` 文件/工具/CLI/取消恢复）、managed subagent（spawn/fork/wait/message/cancel/interrupt、容量/深度限制、持久化子会话）、持久化投影与 TUI/控制协议展示 |
| 编排内核与工作流（M35） | 线程安全层级预算（turn/tool-call/token + deadline 继承）、不可变版本化 agent descriptor/注册表、类型化编排消息与发布订阅 router、handoff/委派深度链与持久化投影、优先级/FIFO 有界并发调度器、durable supervisor/restore/递归取消、coordinator 统一编排；版本化 DAG 工作流（`:agent`/`:handler`/`:timer`/`:signal`/`:approval` 活动、分支/跳过传播、可选并行波次、重试/超时、定时器/信号/审批、逆序补偿、版本/hash 校验与恢复）；agent group（成员角色/能力/通信与任务分配策略、生命周期、动态成员、注册表、持久化快照/恢复）与统一协作策略（顺序/并行/层级/supervisor-worker/debate-review/blackboard/dynamic）、结果聚合与冲突解决、版本化共享 blackboard（持久化投影/恢复）、Security Manager 策略与预算反馈感知的 agent 选择、协作运行持久化与崩溃中断恢复 |
| 高级执行（M25.3） | 持久 PTY/pipe terminal（`terminal_open/send/read/close/list`，运行时级会话、有界缓冲/输出、超时/取消、审批/沙箱/审计、runtime-close 清理）；外部 `run_code` 语言边界（默认发现 shell/lisp/python3/node 或 profile 配置语言，临时脚本写到 workspace 后清理、exec 外部进程、绝不在主 Lisp 镜像 eval、源/输出/超时边界、显式 argv）；`browser`/`computer` adapter 协议（默认 disabled/fail-closed，可注入 function adapter；HTTP(S) URL/网络策略校验、审批/审计）；git worktree `worktree_create/enter/exit/list/remove`（per-agent 活跃 worktree，后续文件/搜索/bash/terminal/run_code 自动切换 workspace，symlink/越界拒绝，高风险管理审批） |
| 高级 MCP/LSP（M25.4） | MCP prompt templates（`prompts/list`/`prompts/get` + `LIST_PROMPTS`/`GET_PROMPT` 工具）、资源订阅与通知（`SUBSCRIBE_RESOURCE`/`UNSUBSCRIBE_RESOURCE`/`POLL_NOTIFICATIONS`，有界通知队列/ping poll）、elicitation（stdio 服务端请求，经标准 question hook 或处理器接受，扁平基础 schema，否则 decline）、sampling（显式 opt-in 的 provider/处理器，有界文本请求，绝不让服务端调用 harness 工具）、MCP roots（配置根目录 + `roots/list`/变更通知）、HTTP OAuth/bearer 授权（仅环境变量引用，client-credentials/refresh-token，缓存 token/401 重试/脱敏）；LSP 文档同步（didOpen/didChange/didClose）与 9 个编辑工具（`lsp_open_document`/`lsp_change_document`/`lsp_close_document`/`lsp_format`/`lsp_apply_format`/`lsp_rename`/`lsp_apply_rename`/`lsp_code_actions`/`lsp_apply_code_action`），UTF-16 位置/版本/重叠校验、拒绝文件创建/重命名/删除操作、写入路径授权和审批；服务端 `workspace/applyEdit` 默认拒绝。 |
| 生态扩展（M25.5） | Provider 能力目录增强（新增 streaming-v2/system-prompt/temperature/max-tokens/tool-choice/parallel-tool-calls 能力标志、feature 查询、`provider-capability-catalog`，runtime report/CLI `model` 展示）；模型路由/回退（`<model-route-target>`/`<routing-provider>`、profile `:model-routes`、有序目标/模型覆盖/`:requires` 能力筛选/`:fallback-on`、complete/stream/stream-v2 建流回退、尝试记录与脱敏诊断）；单用户远程控制客户端（stream/socket `<control-client>`、typed remote/transport error、CLI `serve socket` 与 `remote` 命令）；OTLP traces/metrics 与 `session-telemetry-summary`（`export otlp --signal logs|traces|metrics`）。 |
| 多模态附件（M25.2） | 有界图片/文件附件模型与 `attachment://` locator、内存/文件后端附件仓库（默认 8 文件/2 MiB 图片/1 MiB 文件/4 MiB 总量，可配置）、PNG/JPEG/GIF/WebP 嗅探、base64 `:data` 内容块与 session 往返、DeepSeek/OpenAI-compatible 用户多模态载荷转换、`read_image` 内置工具、CLI `--image`/`--file` 与控制协议 `:content-blocks` |
| 外部协议适配器（M25.1） | JSON-RPC 2.0 编解码/错误映射/最小 stdio client；ACP stdio server（`initialize`、`session/new`、`session/load` 回放、`session/prompt` 流式 `session/update`、`session/cancel`、`session/request_permission` 审批桥）；SDK JSON-RPC stdio 端点（`initialize`/`ping`/`shutdown`/`control/call`/直接 control 方法）；CLI `serve [control|acp|sdk]` |
| Profile/Bundle/插件管理（M24） | 分层安全 profile（默认层、`headless`/`tui`/`serve` composition、`:extends`、`:patches`、CLI `--patch`）、`--dump-config`/`--dump-default-config`/`--dump-config-schema`、runtime capability bundles（`:bundles`/`:disabled-bundles`）、本地插件仓库（列表/安装/删除/why/doctor/reload/restart）、`health [--json]`、`reload [all|skills|mcp|lsp]`、CI workflow 与发布清单 release 元数据 |
| 控制协议与 CLI | 版本化控制协议 v1、能力发现、游标事件流/重连/resync、实时助手/工具/步骤事件桥、session/agent 生命周期、异步运行、审批/问答往返、stdio/loopback TCP 传输、本地 token 认证、安全 headless profile、流式 CLI/TUI、交互式审批/问题、权限 preset、slash/human 命令、NDJSON `run --json`、会话标题/fork/导出/回放/选择器、context/model 可见性、`@file`/`--attach` 文本附件、`--image`/`--file` 多模态附件、完整 CLI 命令和导出码 |
| Emacs | 只读检查 buffer、snapshot/events/approval buffer、审批提示、legacy SLY/SLIME 兼容命令、可注入 transport |
| 外部集成 | MCP stdio/HTTP 客户端与管理器（工具/资源/指令/过滤/懒加载）、LSP stdio 导航工具（定义/引用/文档符号/工作区符号/诊断），统一走权限/审批/审计/spill 管线 |
| 观测与运维 | session projection/search、结构化错误码参考、diagnostics report、OTLP/HTTP JSON 日志导出、版本/运行时元数据 |
| 质量与发布 | 确定性 replay/fault 套件、合成 benchmark、SBCL `sb-cover` 覆盖率门禁、可复现源码包、独立 SBCL 可执行文件、一键 `scripts/check.sh` |

## 3. CLI 使用指南

入口：`./scripts/lisp-harness [options] COMMAND ...`，独立可执行文件用法相同。

### 3.1 常用选项

| 选项 | 说明 |
| --- | --- |
| `--profile FILE` | 加载安全 S-expression profile（可省略以使用默认/composition/patch） |
| `--patch FILE` | 追加安全 profile patch 覆盖层，可重复（按 cwd 解析相对路径，最后应用） |
| `--composition NAME` | 选择内置 profile composition：`headless`、`tui`、`serve` |
| `--plugin-dir DIR` | `plugin`/`health` 命令使用的本地插件仓库目录 |
| `--dump-config` | 输出组合后的 profile 层、有效配置和 runtime 配置 |
| `--dump-default-config` | 输出内置默认 profile composition 的完整 dump |
| `--dump-config-schema` | 输出 profile/runtime/bundle 配置 schema |
| `--force` | `plugin add` 覆盖已有插件目录 |
| `--system SYSTEM` / `--id ID` / `--factory FACTORY` / `--description TEXT` | `plugin add --system` 创建 ASDF 系统插件清单 |
| `--session-dir DIR` | 覆盖持久化 session 目录（file backend） |
| `--auth-token TOKEN` | 控制协议本地 token（也可用 `LISP_HARNESS_CONTROL_TOKEN`） |
| `--session ID` / `--session-id ID` | `run`/`chat` 使用的会话 ID，缺省自动生成 |
| `--json` | 以版本化 NDJSON（`lisp-harness.run.event` v1）输出 `run` 事件；错误为 `cli.error` |
| `--compact` | `run`/`chat` 首条消息前压缩当前上下文并发出 `agent.compacted` 事件 |
| `--attach FILE` | 追加有界 UTF-8 文本附件，可重复（最多 4 文件/64 KiB 每文件/128 KiB 总大小） |
| `--image FILE` | 追加有界图片附件（PNG/JPEG/GIF/WebP，workspace 根目录内），可重复（M25.2） |
| `--file FILE` | 追加有界普通文件附件（workspace 根目录内），可重复（M25.2） |
| `--pick-session` | `chat` 启动时以编号列表交互选择已有会话 |
| `--title TITLE` | 创建/更新/fork 会话的标题 |
| `--format json\|markdown` | `sessions export` 导出格式（默认 json） |
| `--cut-sequence N` | `sessions export`/`fork` 按事件序列截断 |
| `--output FILE` | 将导出的 transcript 写入文件 |
| `--with-prompt` / `--with-instructions` | `context` 输出包含完整 prompt 文本/工作区指令内容 |
| `--input TEXT` | `workflows run` 的输入文本 |
| `--run-id ID` | `workflows run/resume/status` 的持久化 run id |
| `--metadata KEY=VALUE` | 会话元数据/过滤条件，可重复 |
| `--limit N` | 限制查询/follow/search 结果数量 |
| `--after N` | `follow` 的事件游标 |
| `--pending-only` | 只显示待处理审批/问题 |
| `--with-messages` | projection 输出包含消息 |
| `--with-trace` | projection 输出包含 trace 步骤 |
| `--case-sensitive` | session 搜索区分大小写 |
| `--provider-id ID` | 覆盖 profile 的 provider id |
| `--model MODEL` | 覆盖 profile 的模型 |
| `--system-prompt TEXT` | 覆盖系统提示 |
| `--max-turns N` | 覆盖最大 turn 数 |
| `--stream` / `--no-stream` | 强制开启/关闭流式事件输出（非 TTY 默认关闭） |
| `--tui` / `--plain` | `chat` 使用全屏 TUI 外壳或行式流式 REPL（仅 TTY 可用） |
| `--permission-mode MODE` | 权限 preset：`read-only`、`workspace-write`、`danger-full-access` |
| `--approval-policy POLICY` | 审批策略：`ask`、`never`（`never` 失败关闭不询问） |
| `--add-dir DIR` | 追加只读根目录，可重复 |
| `--endpoint URL` | OTLP/HTTP 日志端点 |
| `--header K=V` | OTLP HTTP header，可重复 |
| `--max-records N` | 每次 OTLP 导出的最大事件数 |
| `--signal SIGNAL` | `export otlp` 信号：`logs`（默认）、`traces`、`metrics`（M25.5） |
| `--port N` | `serve socket` 的 loopback 端口（0 表示自动分配） |
| `--remote-host HOST` | `remote` 连接的 loopback 主机（默认 `127.0.0.1`，也接受 `localhost`） |
| `--remote-port PORT` | `remote` 控制 socket 端口（必填） |
| `--params-file FILE` | `remote request METHOD` 的安全 S-expression 参数 plist 文件 |

### 3.2 命令列表

```sh
# 帮助/版本/错误码/能力
lisp-harness help
lisp-harness version
lisp-harness errors
lisp-harness --profile profile.sexp capabilities

# 当前控制 host 状态
lisp-harness --profile profile.sexp snapshot
lisp-harness --profile profile.sexp follow [--after N] [--limit N]
lisp-harness --profile profile.sexp approvals [--pending-only]
lisp-harness --profile profile.sexp questions [--pending-only]

# 会话（有 profile/session-dir 时持久化；否则为内存 backend，进程退出即丢）
lisp-harness --profile profile.sexp sessions list [--metadata k=v] [--limit N]
lisp-harness --profile profile.sexp sessions create [ID] [--title TITLE] [--metadata k=v]
lisp-harness --profile profile.sexp sessions update ID [--title TITLE] [--metadata k=v]
lisp-harness --profile profile.sexp sessions fork SOURCE-ID NEW-ID [--title TITLE] [--cut-sequence N]
lisp-harness --profile profile.sexp sessions export ID [--format json|markdown] [--cut-sequence N] [--output FILE]
lisp-harness --profile profile.sexp sessions replay ID
lisp-harness --profile profile.sexp sessions pick
lisp-harness --profile profile.sexp sessions resume ID
lisp-harness --profile profile.sexp sessions query [--id ID] [--metadata k=v] [--limit N]
lisp-harness --profile profile.sexp sessions projection ID [--with-messages] [--with-trace]
lisp-harness --profile profile.sexp sessions search ID TEXT [--case-sensitive] [--limit N]
lisp-harness --profile profile.sexp sessions delete ID

# 编排（M23）
lisp-harness --profile profile.sexp orchestration [SESSION-ID] [--json]
lisp-harness --profile profile.sexp skills list [--json]
lisp-harness --profile profile.sexp skills reload [--json]
lisp-harness --profile profile.sexp workflows list [--json]
lisp-harness --profile profile.sexp workflows run WORKFLOW-ID [--input TEXT] [--session ID] [--run-id ID] [--json]
lisp-harness --profile profile.sexp workflows resume WORKFLOW-ID RUN-ID --session ID [--json]
lisp-harness --profile profile.sexp workflows status SESSION-ID [RUN-ID] [--json]

# 配置/诊断/上下文/模型
lisp-harness --profile profile.sexp context [SESSION-ID] [--with-prompt] [--with-instructions]
lisp-harness --profile profile.sexp model [PROVIDER-ID]
lisp-harness --profile profile.sexp config dump
lisp-harness --profile profile.sexp schema dump
lisp-harness --profile profile.sexp diagnostics
lisp-harness --profile profile.sexp diagnostics report

# Profile 组合/配置导出（M24）
lisp-harness --composition headless --dump-default-config
lisp-harness --profile profile.sexp --composition tui --patch override.sexp --dump-config
lisp-harness --profile profile.sexp --dump-config-schema

# 本地插件管理与健康/重载（M24）
lisp-harness --plugin-dir ~/.lisp-harness/plugins plugin list
lisp-harness --plugin-dir ~/.lisp-harness/plugins plugin add ./plugins/example
lisp-harness --plugin-dir ~/.lisp-harness/plugins plugin add --system lisp-harness-plugin-example \
  --id example --factory LISP-HARNESS.PLUGIN.EXAMPLE:MAKE-EXAMPLE-PLUGIN
lisp-harness --plugin-dir ~/.lisp-harness/plugins plugin why example
lisp-harness --plugin-dir ~/.lisp-harness/plugins plugin doctor [ID]
lisp-harness --plugin-dir ~/.lisp-harness/plugins plugin reload example
lisp-harness --profile profile.sexp plugin restart example
lisp-harness --profile profile.sexp --plugin-dir ~/.lisp-harness/plugins health [--json]
lisp-harness --profile profile.sexp reload [all|skills|mcp|lsp]

# 运行（流式终端输出/审批/权限/slash 命令）
lisp-harness --profile profile.sexp run [--session ID|--session-id ID] [--json] [--compact] [--attach FILE]... [--image FILE]... [--file FILE]... [--stream|--no-stream] PROMPT...|-
lisp-harness --profile profile.sexp chat [--session ID|--session-id ID] [--pick-session] [--compact] [--attach FILE]... [--image FILE]... [--file FILE]... [--tui|--plain] [--stream|--no-stream]
lisp-harness --profile profile.sexp --permission-mode read-only --approval-policy never --add-dir /data run "检查文件"
lisp-harness --profile profile.sexp --stream run "hello"

# 长期控制服务（stdio，需要 token）
lisp-harness --profile profile.sexp --auth-token "$TOKEN" serve
# 单用户 loopback socket 控制服务与远程客户端（M25.5）
lisp-harness --profile profile.sexp --auth-token "$TOKEN" serve socket --port 0
lisp-harness --auth-token "$TOKEN" remote --remote-port 12345 ping
lisp-harness --auth-token "$TOKEN" remote --remote-port 12345 snapshot
lisp-harness --auth-token "$TOKEN" remote --remote-port 12345 follow --after 0 --limit 20
lisp-harness --auth-token "$TOKEN" remote --remote-port 12345 request session/create --params-file params.sexp

# 外部协议适配器（M25.1；使用 profile 的 provider/model/system-prompt/max-turns）
lisp-harness --profile profile.sexp serve acp
lisp-harness --profile profile.sexp serve sdk
# ACP 示例：逐行 JSON-RPC 2.0（stdout 返回响应/通知）
# {"jsonrpc":"2.0","id":"1","method":"initialize","params":{}}
# {"jsonrpc":"2.0","id":"2","method":"session/new","params":{"cwd":"/tmp","mcpServers":[]}}
# {"jsonrpc":"2.0","id":"3","method":"session/prompt","params":{"sessionId":"acp-session-1","prompt":[{"type":"text","text":"hello"}]}}

# 导出会话日志/轨迹/指标到 OTLP/HTTP（JSON）
lisp-harness --profile profile.sexp export otlp SESSION-ID \
  --endpoint http://127.0.0.1:4318/v1/logs \
  --header "Authorization=Bearer $TOKEN" \
  --max-records 100
lisp-harness --profile profile.sexp export otlp SESSION-ID \
  --signal traces --endpoint http://127.0.0.1:4318/v1/logs
lisp-harness --profile profile.sexp export otlp SESSION-ID \
  --signal metrics --endpoint http://127.0.0.1:4318/v1/logs
```

退出码：

| 码 | 含义 |
| --- | --- |
| `0` | 成功 |
| `1` | 运行时错误（包括 OTLP 导出失败） |
| `2` | 用法错误/参数错误 |
| `3` | 未找到（session/agent/store/审批等） |
| `4` | profile/配置错误 |

注意：
- `run`/`chat` 需要 profile 或命令行提供 provider id 和 model；provider 需要可用凭据环境变量。
- `direct`（未加载 profile）默认没有 kernel/控制平面，`diagnostics report`、`config/schema dump` 等建议始终带 `--profile`。
- CLI 每次调用是独立进程；`snapshot/follow/approvals/questions` 只能看到该进程当前 host 状态。要长期交互请使用 `serve`（或 Emacs/SLY 桥）并保持同一进程。

### 3.3 流式终端、审批、快捷键与 slash 命令

- 流式输出：TTY 上 `run`/`chat` 默认开启流式；事件包含助手文本增量、工具
  `requested/started/finished/denied/failed` 进度、结果预览、usage、step/turn
  状态与错误。`--stream` 可在非 TTY 强制流式，`--no-stream` 关闭；关闭时只输出最终回答。
- 审批与问题：高风险 `bash` 等调用会显示 `[approval] tool=... arguments=...`
  并提示 `Approve tool call? [y/N]:`；`ask_user_question` 显示问题/选项并提示
  `Answer:`。非交互运行自动拒绝审批（`auto-denied`）并以说明文本自动回答问题，
  host 审批超时（默认 300s，可配置）失败关闭，不会挂起。
- Ctrl-C：交互流式运行中按 Ctrl-C 会协作取消当前 run，保留会话；取消后 `chat`
  可继续输入下一条消息。
- 权限控制：`--permission-mode` 对应 `:sandbox-mode`，`--approval-policy` 对应
  `:approval-policy`，`--add-dir` 追加 `:additional-roots`；这些 CLI 覆盖会重新
  构建经过校验的 runtime config。（`--approval-policy never` 对需要审批的调用直接失败关闭。）
- slash/human 命令（不进入模型消息，生命周期写入会话 `:human-command` extension 事件）：
  | 命令 | 作用 |
  | --- | --- |
  | `/help` | 列出可用命令 |
  | `/session` | 查看当前会话/模型/agent 摘要 |
  | `/resume ID` | 切换到已有持久化会话 |
  | `/model [MODEL]` | 查看模型/provider 诊断（无参数）或切换后续提示词模型 |
  | `/context` | 查看估算 token、上下文压力、压缩状态、prompt sections 与指令来源 |
  | `/permissions` | 查看当前 sandbox/审批/网络/工作区/附加根目录 |
  | `/skills` | 列出 runtime 发现的 skills |
  | `/skill [ID|reload]` | 查看 skill id、懒加载完整指令或重载分层 skill catalog（M23） |
  | `/orchestration` | 显示当前会话 plan/goal/todos/tasks/jobs/workflows/subagents 与 skill catalog（M23） |
  | `/plan [enter|exit|show]` | 查看/切换软 plan 模式（M23） |
  | `/todos [add TEXT]` | 查看或追加持久化 todo（M23） |
  | `/goal [TEXT|complete|continue|cancel|show]` | 查看/设置/推进/完成/取消会话 goal（M23） |
  | `/tasks` | 查看持久化任务 DAG（M23） |
  | `/jobs [run ID]` | 列出后台 job 或同步运行一个 job（M23） |
  | `/subagents [cancel ID|interrupt ID]` | 列出/取消/中断 managed subagent（M23） |
  | `/workflow [list|run ID [INPUT]|resume ID RUN-ID|status [RUN-ID]]` | 列出/运行/恢复/查看 workflow（M23） |
  | `/compact` | 立即请求上下文压缩（调用 `agent-compact-context`） |
  | `/quit` | 退出 chat |
- TUI：`chat --tui`（TTY 默认）使用 ANSI 备用屏幕、滚动历史、状态栏、工具卡片；
  `--plain` 使用行式流式 REPL。TUI 输入为按行读取（提供历史/slash/`@` 文件补全辅助 API，
  不提供 raw-mode 方向键编辑）。CTRL-C 取消由 SBCL 信号处理器协作完成。
- NDJSON headless：`run --json` 每行输出一个版本化事件信封
  `{"schema":"lisp-harness.run.event","version":1,"type":...,"sequence":...,"run_id":...,"data":{...}}`；
  覆盖 assistant 增量/usage、turn/step/tool 生命周期、usage、`attachment.ingested`、
  `agent.compacted`、`run.finished`（含 final_message/usage）；错误输出 `cli.error`
  并保持退出码一致。`--json` 模式强制非交互（审批自动拒绝、问题占位回答）。完整 schema
  见 [json-events.md](./json-events.md)。`run -` 从 stdin 读取任务（上限 1 MiB）。
- 会话生命周期：`sessions list/detail` 摘要包含标题与 fork lineage；`sessions update`
  合并元数据/标题并保留事件；`sessions fork` 支持 `--cut-sequence` 与标题；`sessions
  export` 输出 `lisp-harness.session.transcript` v1 JSON 或带事件日志 provenance 的
  Markdown；`sessions replay` 重放校验；`sessions pick` 与 `chat --pick-session`
  提供编号选择器（可按编号或 id）。
- 上下文/模型可见性：`context [SESSION-ID]` 和 `/context` 展示 provider/model 摘要、
  凭据可用性（不显示密钥）、context 预算/压力、估算 token、历史 token 用量、压缩策略/
  状态/次数、prompt sections/digest、工作区指令链来源；`--with-prompt`/
  `--with-instructions` 可包含完整文本/指令内容。`model [PROVIDER-ID]` 与 `/model`
  展示能力目录/上下文上限/reasoning effort 等。
- 文本附件（M22，保持不变）：`--attach FILE`（可重复）与提示词中的 `@path` 会读取工作区允许根目录内
  的有界 UTF-8 文本（4 文件、64 KiB/文件、128 KiB 总量；拒绝目录/二进制/NUL/非法
  UTF-8/越界/超限），去重后以 `--- file: ... ---` 块追加到 prompt，并发出
  `attachment.ingested` 事件。
- 多模态附件（M25.2）：`--image FILE`/`--file FILE`（均可重复）会把工作区允许根目录内
  的有界图片/文件写入 runtime attachment store，作为用户 image/file content block
  连同 prompt 文本发送给 provider（图片限制默认 2 MiB、文件 1 MiB、总数 8、总量 4 MiB；
  图片只接受 PNG/JPEG/GIF/WebP；去重按内容 digest），并在 NDJSON/控制事件流中发出带
  `kind`/`media_type`/`attachment_id`/`locator` 的 `attachment.ingested` 事件。
  `chat` 的 `--image`/`--file` 只作用于下一条用户 prompt，提交后清空。

## 4. Profile 配置参考（Profile v2）

Profile 是安全的 S-expression 属性列表（不会执行代码，拒绝未知/重复键；嵌套 `:context` 也会检查未知/重复键，禁止 raw provider secret）。

### 4.1 基础与会话键

`:id`、`:session-directory`、`:plugin-directory`、`:start-plugins`、`:providers`、`:model-routes`（M25.5）、`:provider-id`、`:model`、`:system-prompt`、`:max-turns`、`:auth-token`。

- `:model-routes`（M25.5）是模型路由配置 plist 列表：每项 `:id`（非 nil symbol）、`:targets`（1–16 个 `:provider-id` + 可选 `:model`/`:requires` 目标）、可选 `:fallback-on`（默认 `(:timeout :rate-limit :transient :response :unexpected :authentication :unknown-provider)`；设为 `nil` 禁用回退）。路由在 `:providers` 之后安装，目标必须指向已安装的具体 provider（不允许自引用或嵌套路由）；`provider-id` 可指向路由 id，若未设置 `:model` 则从首个目标的显式或 provider 配置 model 推导。
- `:providers` 是 provider 配置 plist 列表，支持 `:kind`（`:deepseek` 或 `:openai-compatible`）、`:id`、`:model`、`:base-url`、`:endpoint`、`:credential-env`/`:credential-name`、`:timeout`、`:headers`、`:app-name`/`:app-url`、`:auth-header-name`/`:auth-prefix`、`:default-max-tokens`、`:api-version`（DeepSeek）、`:include-stream-usage`（OpenAI-compatible）、`:reasoning-effort`（仅 OpenAI-compatible：`:low`/`:medium`/`:high`）以及 `:model-capabilities`（`<model-capability>` 或 plist/模型字符串列表，用于诊断/上下文上限）等。
- 不接受 raw API key；`credential-reference`/`credential-provider`/`transport`/`diagnostics` 对象需在 Lisp 中直接传构造器。
- 相对路径（会话/插件/工作区/指令/技能/MCP/LSP 路径）相对于 profile 文件所在目录解析。
- `:start-plugins t` 在 runtime 创建并安装 context keys 之后调用 `kernel-start`，插件可通过 runtime context keys 贡献工具。
- 配置 schema 与优先级（M28）：schema registry、校验/归一化/effective dump、profile/patch/bundle/环境/secret reference 优先级见 [configuration.md](./configuration.md)。
- 分层组合（M24）：profile 可包含控制键 `:composition`、`:extends`（父 profile 路径或名称链）和 `:patches`（patch 文件路径列表）；CLI 可追加 `--composition` 与可重复 `--patch`。层顺序为内置默认 → composition → 父 profile 链 → 当前 profile → profile 内部 patch → CLI patch，每层记录优先级/来源。除 `:context`/`:web` 按 key 深度合并外，其余键后者覆盖前者；控制键从有效配置移除。相对路径按引用它的 profile 或 patch 文件所在目录解析（CLI `--patch` 相对 cwd）。检测循环继承、过深层级、未知/重复键、非法类型和 raw secret。`--dump-config` 查看层来源与有效配置，`--dump-default-config`/`--dump-config-schema` 查看默认与 schema。

### 4.2 Runtime 键

| 键 | 说明 |
| --- | --- |
| `:workspace-root` | 工作区根目录，默认当前工作目录 |
| `:workspace-directory` | 指令/工作目录，必须在 workspace root 下 |
| `:additional-roots` | 额外的只读目录列表 |
| `:sandbox-mode` | `:read-only`、`:workspace-write`（默认）、`:danger-full-access` |
| `:approval-policy` | `:ask`（默认）或 `:never` |
| `:allow-network-p` | 沙箱子进程是否允许网络，默认 `nil` |
| `:instruction-files` | 工作区指令文件名列表，默认 `("AGENTS.md" "AGENTS.txt" "AGENTS.lisp")`；设为 `nil` 可禁用 |
| `:instruction-max-file-bytes` / `:instruction-max-total-bytes` | 指令文件/总大小限制（默认 16384 / 65536） |
| `:mcp-servers` | MCP server 配置 plist 列表（见下） |
| `:lsp-servers` | LSP server 配置 plist 列表（见下） |
| `:skill-directories` | 额外的 profile skill 层目录列表（叠加 user/workspace/project 层） |
| `:workflow-directories` | 额外的 `workflows/<id>/workflow.sexp` 目录列表（后加载覆盖先加载） |
| `:subagent-max-active` | managed subagent 最大活跃数（默认 4） |
| `:subagent-max-depth` | managed subagent 最大嵌套深度（默认 2） |
| `:subagent-session-directory` | 子会话文件存储目录；省略时子会话使用内存 backend |
| `:attachment-directory` | 文件后端附件仓库目录；省略/`nil` 时附件只存内存（M25.2） |
| `:attachment-max-files` | attachment store 最大附件数量，默认 8（M25.2） |
| `:attachment-max-image-bytes` | 单张图片最大字节数，默认 2 MiB（M25.2） |
| `:attachment-max-file-bytes` | 单个普通文件最大字节数，默认 1 MiB（M25.2） |
| `:attachment-max-total-bytes` | attachment store 总字节上限，默认 4 MiB（M25.2） |
| `:terminal` | 持久终端配置 plist（M25.3）：`:enabled`、`:max-sessions`（默认 4）、`:max-buffer-bytes`（默认 256 KiB）、`:max-output-bytes`（默认 64 KiB）、`:default-timeout`（默认 2.0）、`:default-mode`（`:auto`/`:pty`/`:pipe`）、`:shell`（可选绝对 shell 路径） |
| `:run-code` | 外部代码执行配置 plist（M25.3）：`:enabled`、`:max-source-bytes`（默认 65536）、`:timeout`（默认 30）、`:max-output-bytes`（默认 65536）、`:default-language`（默认 `:shell`）、`:languages`（可选语言 plist 列表，每项 `:name`/`:executable`/`:arguments`（必须含 `{script}`）/`:extension`；按名称合并/覆盖默认发现语言） |
| `:worktrees` | git worktree 配置 plist（M25.3）：`:enabled`、`:directory`（安全的 workspace 相对路径，默认 `.lisp-harness/worktrees`）、`:max-worktrees`（默认 8）、`:git-executable`（可选绝对 git 路径） |
| `:bundles` / `:disabled-bundles` | runtime capability bundle 白名单/禁用列表（M24），默认 `(:builtin-tools :workspace-instructions :orchestration :mcp :lsp)`；未知名称报错 |
| `:enabled-tools` / `:disabled-tools` | 运行时工具白名单/黑名单（名字不区分大小写） |
| `:web` | Web 工具策略与搜索后端配置 plist（见下） |
| `:context` | 上下文预算/压缩/spill/artifact 配置 plist |

`:context` 键：

`:context-window`（默认 8192）、`:output-reserve`（0）、`:pressure-threshold`（0.75）、`:critical-threshold`（0.9）、`:keep-recent-turns`（1）、`:keep-recent-events`（4）、`:prune-tool-results`（`t`）、`:keep-recent-tool-results`（2）、`:max-summary-chars`（4000）、`:spill-max-inline-bytes`（2048）、`:spill-preview-bytes`（256）、`:spill-enabled`（`t`）、`:artifact-directory`（`nil`；指定时用文件 artifact store，否则内存 store）。

`:web` 键：

| 键 | 说明 |
| --- | --- |
| `:enabled` | 是否启用 `web_fetch`/`web_search`，默认 `t` |
| `:allowed-domains` | 允许访问的域名列表（匹配域名及子域，默认空表示不限） |
| `:denied-domains` | 拒绝访问的域名列表（优先于允许列表） |
| `:max-redirects` | 最大重定向次数，0–10，默认 3 |
| `:max-bytes` | 单次响应体上限，1–10485760，默认 65536 |
| `:timeout` | 请求超时秒数，0–300，默认 15 |
| `:search-backend` | `:none`（默认）或 `:tavily` |
| `:search-endpoint` | 搜索后端 HTTP(S) 端点；`:tavily` 必填 |
| `:search-api-key-env` | 搜索凭据的环境变量名（只保存名字，不保存 key）；`:tavily` 必填 |
| `:allow-private-network-p` | 是否允许访问 localhost/私网地址，默认 `nil`（拒绝） |

Web 工具还需要 sandbox 网络许可：profile 设置 `:allow-network-p t`（或 `:sandbox-mode :danger-full-access`）才允许出站网络；否则返回 `sandbox-denied`。

### 4.3 MCP/LSP 配置示例

```lisp
(:id "quant-local"
 :session-directory "/tmp/lisp-harness-sessions/"
 :workspace-root "/Users/me/quant-workspace"
 :sandbox-mode :workspace-write
 :approval-policy :ask
 :allow-network-p t
 :instruction-files ("AGENTS.md")
 :web (:enabled t
       :allowed-domains ("research.example.com")
       :denied-domains ("internal.example.com")
       :max-redirects 3
       :max-bytes 65536
       :timeout 15
       :search-backend :tavily
       :search-endpoint "https://api.tavily.com/search"
       :search-api-key-env "TAVILY_API_KEY")
 :mcp-servers
 ((:id "market-data"
   :transport :stdio
   :command "/usr/local/bin/market-mcp"
   :arguments ("--stdio")
   :environment ((:API_MODE . "readonly"))
   :working-directory "/Users/me/quant-workspace"
   :timeout 10
   :allow-tools ("quote" "fundamentals")
   :deny-tools ("trade")
   :tool-loading-policy :eager
   :auto-approve-read-only-p t
   :require-approval-for-writes-p t))
 :lsp-servers
 ((:id "python"
   :command "/usr/local/bin/pyright-langserver"
   :arguments ("--stdio")
   :working-directory "/Users/me/quant-workspace"
   :workspace-roots ("/Users/me/quant-workspace")
   :language-id "python"
   :timeout 10))
 :context (:context-window 32768
           :output-reserve 2048
           :pressure-threshold 0.75
           :critical-threshold 0.9
           :spill-max-inline-bytes 4096)
 :max-turns 8)
```

MCP server 键（M25.4 新增见后）：`:id`、`:transport`（`:stdio`/`:http`）、`:command`、`:arguments`、`:environment`（`((:KEY . "VALUE"))`）、`:working-directory`、`:url`、`:headers`（`(("Name" . "value"))`）、`:timeout`、`:allow-tools`（支持尾部 `*`）、`:deny-tools`、`:tool-loading-policy`（`:eager`/`:lazy`）、`:auto-approve-read-only-p`、`:require-approval-for-writes-p`。M25.4 新增：`:authorization`（仅 HTTP；plist `:type` 为 `:bearer`/`:oauth-client-credentials`/`:oauth-refresh`，`bearer` 用 `:token-env`，OAuth 用 `:token-url`/`:client-id`/`:client-secret-env`/`:refresh-token-env`（refresh）/`:scope`/`:audience`/`:client-auth-method`（`:body`/`:basic`）/`:timeout`；只允许环境变量名，禁止与 raw `Authorization` header 同时使用）、`:roots`（配置的根目录或 `file://` URI 列表，规范化后向服务端暴露）、`:sampling-policy`（`:disabled` 默认 / `:allow`）、`:sampling-max-tokens`（1–32768，默认 1024）、`:elicitation-policy`（`:disabled` 默认 / `:ask`）。LSP server 键：`:id`、`:command`、`:arguments`、`:environment`、`:working-directory`、`:language-id`、`:workspace-roots`、`:timeout`。

安全性：`config dump`/诊断中的 effective config 只展示环境变量名、header 名和授权类型/URL/client-id/env 名，不显示值；但 profile 中的字面环境/header 值仍可能包含敏感信息，请自行谨慎管理文件权限。M25.4 授权令牌只从环境变量或注入的凭据处理器读取，不写入配置/有效配置/诊断/错误消息。MCP/LSP 启动失败会按 server 隔离记录到 diagnostics，不会中止其他 server。

## 5. 通过 Lisp API 使用

加载 ASDF 系统（从仓库加载 `.asd`）：

```lisp
(require :asdf)
(asdf:load-asd (truename "/Users/wyg/projects/lisp-harness/lisp-harness.asd"))
(asdf:load-system "lisp-harness-agent")
```

### 5.0 默认运行时装配 API

```lisp
(asdf:load-system "lisp-harness-runtime")
(let* ((context (lisp-harness.kernel:make-context))
       (config (lisp-harness.runtime:runtime-config-from-profile-plist
                '(:workspace-root "/tmp/workspace"
                  :mcp-servers ((:id "mock"
                                 :transport :stdio
                                 :command "/usr/bin/sbcl"
                                 :arguments ("--script" "/path/to/mock.lisp"))))
                :id "demo"))
       (runtime (lisp-harness.runtime:make-runtime
                 :context context :config config)))
  (unwind-protect
       (lisp-harness.runtime:runtime-diagnostics runtime)
    (lisp-harness.runtime:runtime-close runtime)))
```

- `make-runtime` 创建并安装 prompt registry、工作区指令 loader、token 预算/压缩/spill 策略、artifact store、skill registry、工具 registry/executor（含 sandbox/approval policy）；注册 M20 内置工具、自动启动配置的 MCP/LSP manager 并安装工具。可注入 `:approval-hook`、`:question-hook`、`:web-transport`、`:web-search-function`（测试/嵌入时使用）。
- `runtime-make-agent-factory` / `runtime-create-agent` 创建带上下文治理、工作区指令同步、`<context-governor>` 和 runtime 内置/MCP/LSP 工具的 Agent；控制 host 的 `:agent-factory` 会收到 host 准备好的 `:event-log`/`:session-handle`/`:hooks`。
- Runtime context keys 可让插件贡献工具：`context-runtime`、`context-runtime-tool-registry`、`context-runtime-tool-executor`。
- M23 runtime 额外提供：`runtime-skill-catalog`、`runtime-workflow-registry`、`runtime-subagent-manager`、`runtime-orchestration`、`runtime-orchestration-report`、`runtime-reload-skill-catalog`、`runtime-register-job`、`runtime-orchestration-state`、`runtime-skill-text`、`runtime-register-workflow`。`make-runtime` 默认构建分层 skill catalog（`~/.lisp-harness/skills`、workspace/project skills、`:skill-directories`）、加载 workflow 目录、创建 managed subagent manager 并注册 28 个编排工具（可用 `:enabled-tools`/`:disabled-tools` 过滤）。
- M24 runtime 额外提供：`runtime-bundle-definitions`、`runtime-config-enabled-bundles`、`runtime-config-bundle-enabled-p`、`runtime-bundle-report`、`runtime-reload-mcp`、`runtime-reload-lsp`、`runtime-reload-skills`、`runtime-reload-all`；profile 键 `:bundles`/`:disabled-bundles` 可关闭内置工具、工作区指令、编排工具/技能/workflow/subagent 或 MCP/LSP manager（禁用后相关 manager 为 nil、诊断报告仍可读）。重载会移除旧工具、关闭并重建 manager、重新应用过滤，失败时回滚旧配置。
- `lisp-harness-management` 提供分层 profile 与本地插件管理：`compose-profile`、`profile-composition-effective`/`profile-composition-layers`/`profile-composition-dump`、`default-profile-config-dump`、`profile-config-schema`、`read-safe-profile-file`、`validate-profile-plist`、`make-plugin-store`、`plugin-install`、`plugin-install-system`、`plugin-remove`、`plugin-why`、`plugin-doctor`、`plugin-reload`、`plugin-restart`、`management-health-report`、`runtime-health-report`、`format-health-report`、`format-plugin-report`。
- `runtime-effective-config`/`runtime-diagnostics` 输出安全有效的配置、内置工具、MCP/LSP、`:web` 和 `:bundles` 状态；`runtime-close` 幂等关闭 manager。
- CLI `config dump`/`schema dump`/`diagnostics` 分别追加 `:runtime`、`:runtime-schema`、`:runtime`（report 为 `:runtime-assembly`）数据。

### 5.1 Provider 与补全

```lisp
(asdf:load-system "lisp-harness-providers")
(let ((context (lisp-harness.kernel:make-context)))
  (lisp-harness.llm.providers:install-provider-from-config
   context
   (list :kind :deepseek
         :id :deepseek
         :model "deepseek-chat"
         :credential-env "DEEPSEEK_API_KEY"))
  (lisp-harness.llm:complete-with-context
   context :deepseek
   (lisp-harness.llm:make-completion-request
    :model "deepseek-chat"
    :messages (list (lisp-harness.llm:make-user-message "Hello")))))
```

离线开发/测试可用确定性 fake provider：

```lisp
(lisp-harness.llm:make-fake-provider
 :id :fake
 :responses (list "hello from fake"))
```

流式调用支持 `provider-stream-v2`、v2 chunk/内容块/accumulator、`llm-stream-cancel` 协作取消；流式适配器通过 `curl` 发起 HTTP/1.1 请求。

### 5.2 Agent、工具、权限与审批

Agent 由 provider、model、conversation/event log、tool registry/executor 和可选 hooks 组成。工具定义和执行器分离；所有工具执行都经过 M11 统一管线（参数校验 → 权限绑定 → 审批 → guard/sandbox → 执行 → 审计）。

```lisp
(lisp-harness.agent:make-agent
 :context context
 :provider-id :deepseek
 :model "deepseek-chat"
 :system-prompt "You are helpful."
 :tool-registry registry
 :tool-executor executor
 :max-turns 8)
```

- 工具定义：`make-tool-definition`、`make-tool-parameter`、`make-tool-registry`、`tool-registry-register`。
- 执行器：`make-tool-executor`、`tool-executor-register`、`tool-executor-register-permission`、`tool-executor-set-approval-hook`、`tool-executor-set-guards`、`tool-executor-set-sandbox`、`tool-executor-metrics`。
- 权限：`make-tool-permission`（读/写根目录、可执行程序、工作目录、风险级别、是否需要审批）。
- 审批：`make-approval-request`、allow-all/deny-all/函数审批 hook，或控制 host 的 `<control-approval-hook>`。
- 边界辅助：`authorize-tool-path`、`read-tool-file`、`write-tool-file`、`run-tool-process`（路径包含、symlink 检查、无 shell、显式参数和环境变量）。
- 沙箱策略：`make-sandbox-policy`、`make-platform-sandbox-backend`（macOS seatbelt、Linux bwrap/Landlock、不可用则 fail-closed）。

### 5.2.1 内置工具（M20）

运行时装配（`make-runtime`）默认注册以下工具；其定义与执行分离，并统一经过权限/审批/guard/sandbox/超时/取消/审计事件/指标与 M10 spill 管线：

| 工具 | 参数（常用） | 说明与权限 |
| --- | --- | --- |
| `read` | `:path`、`:start-line`、`:max-lines`、`:max-bytes` | 读取工作区/额外只读根内 UTF-8 文件；行/字节上限（默认 2000 行、200000 字节，最大 1MiB）；低风险无需审批 |
| `write` | `:path`、`:content`、`:create-directories`（默认 `t`） | 写入 workspace 根内文件；可在授权根内创建父目录；symlink 逃逸被拒绝；medium 风险 |
| `edit` | `:path`、`:old-text`、`:new-text`、`:replace-all` | 精确文本替换；歧义/未找到失败；medium 风险 |
| `apply_patch` | `:path`、`:edits`（`(:old-text ... :new-text ... :replace-all ...)` 列表） | 校验全部替换后一次写回；medium 风险 |
| `glob` | `:pattern`、`:path`、`:max-results` | `*`/`?`/`**` 匹配普通文件；不跟随/不返回 symlink；结果相对搜索基点；低风险 |
| `grep` | `:pattern`、`:path`、`:include`、`:fixed-strings`（默认 `t`）、`:ignore-case`、`:max-matches`、`:max-line-chars` | 默认字面子串；`:fixed-strings nil` 启用小型正则（`.` `*` `+` `?` `^` `$`、转义、字符类/范围）；`include` 无 `/` 时按文件名匹配；跳过 symlink/二进制文件；低风险 |
| `bash` | `:command`、`:working-directory`、`:timeout`、`:environment`、`:max-output-bytes` | `/bin/sh -c` 一次性命令；工作目录必须位于 workspace 根内；干净显式环境变量（默认仅 `LANG=C`）；超时/协作取消/进程树清理/沙箱包装；输出按流截断；高风险，默认需要审批 |
| `web_fetch` | `:url`、`:timeout`、`:max-bytes` | 受 `:web` 域名/私网/重定向/字节/超时与 sandbox 网络策略约束；输出包裹为不可信外部内容；可注入 `<web-transport>`，默认 curl 回退；低风险 |
| `web_search` | `:query`、`:limit` | 需配置搜索后端（`:tavily` + 环境变量凭据）或 `:web-search-function`；结果标记为不可信；低风险 |
| `ask_user_question` | `:prompt`、`:options`、`:context` | 通过控制 host 的问题往返阻塞等待回答；支持超时/运行取消；未配置 question hook 时失败关闭；低风险 |
| `read_artifact` | `:locator`、`:offset`、`:max-bytes` | 读取 M10 spill 到 content store 的 artifact（如大型工具输出），有偏移/字节上限；低风险 |

说明：
- 高风险 `bash` 默认 `requires-approval-p t`。程序化运行可通过 `make-runtime :approval-hook` 注入审批 hook；通过控制 host 或 CLI 终端运行时由控制客户端/终端提示审批（非交互运行自动拒绝并说明）。`approval-policy :never` 会直接拒绝需要审批的调用。
- `ask_user_question` 依赖控制 host 安装的 question hook；直接 `runtime-create-agent` 无 hook 时会返回错误。控制 host 创建/注册 agent 时自动安装。
- 测试/嵌入场景可用 `lisp-harness.builtins:make-function-web-transport` 注入 HTTP transport，`make-runtime :web-search-function` 注入搜索函数，`<allow-all-approver>` 等审批 hook 注入策略。
- 大型文件/工具输出超过 `:context` 的 `:spill-max-inline-bytes` 时由上下文治理 spill 成 artifact，模型可用 `read_artifact` 取回。

### 5.3 会话持久化、回放与投影

```lisp
(asdf:load-system "lisp-harness-session")
(let* ((backend (lisp-harness.session:make-file-session-backend
                 :directory #P"/tmp/lisp-harness-sessions/"))
       (handle (lisp-harness.session:open-session-handle
                backend "demo" :mode :write)))
  (unwind-protect
       (progn
         (lisp-harness.session:session-handle-append-event handle event)
         (lisp-harness.session:session-handle-flush handle)
         (lisp-harness.session:session-handle-projection handle))
    (lisp-harness.session:session-handle-close handle)))
```

可用的会话能力包括：`session-handle-append-event(s)`、`session-handle-flush`、`session-handle-checkpoint`、`session-handle-materialize`、`session-handle-read-events`、`session-handle-fork`、`session-handle-search`、`session-handle-projection`、`session-log-recover`、`session-log-model-messages`、`session-log-project-trace`、session fixtures 录制/回放。M9 文件 backend 使用不可变 generation + journal、校验和、torn-tail 恢复和 v1→v2 迁移。会话是当前唯一的持久化业务核心；Context 作为独立运行时能力通过会话事件投影获取历史，而不是另建持久化业务数据模型。

### 5.4 Skill、任务、Workflow、Subagent

```lisp
(asdf:load-system "lisp-harness-orchestration")
```

- **Skills**：`make-skill`、`make-skill-registry`、`select-skill(s)`、`render-skill-prompt`、`load-skill-file`、`load-skill-registry`；M15 增加 `make-skill-layer`/`make-skill-catalog` 分层目录、作用域和懒加载 `:skill` 工具。`skill.sexp` 使用属性列表（如 `:id :name :description :instructions`/`:instructions-file :keywords :metadata`），并能发现目录中的 `skill.sexp`。
- **任务/计划**：`task-store-create`/`task-store-update`/`task-store-query`、`task-projection`、task 工具（`:task_create`、`:task_update`、`:task_query`）；RFC-0003 完整任务生命周期：状态 `:created`/`:queued`/`:assigned`/`:running`/`:waiting`/`:paused`/`:completed`/`:failed`/`:cancelled`/`:blocked`（保留旧 `:pending`/`:in_progress`），`valid-task-transition-p`/`task-terminal-status-p`、`<task-result>` 与结构化 error，以及 `task-store-transition`/`task-store-queue`/`task-store-assign`/`task-store-start`/`task-store-wait`/`task-store-pause`/`task-store-resume`/`task-store-block`/`task-store-requeue`/`task-store-complete`/`task-store-fail`/`task-store-cancel`；`:todo_write`、plan mode、goal；job 管理器和 `:job_list`/`:job_status`/`:job_run`。
- **Workflow**：`make-workflow-step`、`make-workflow`、`make-workflow-registry`、`run-workflow`；步骤模板支持 `{{input}}`、`{{previous}}`、`{{step:ID}}`；可传入 `:event-log` 持久化运行，支持 `:cancellation-token`、`:approval-hook`、`:output-parser` 和 `resume-workflow`（按持久化投影从下一个未完成步骤恢复）。M35 新增版本化 DAG 工作流：`make-workflow-activity`、`make-workflow-version`、`make-workflow-version-registry`、`run-workflow-version`、`resume-workflow-version`、`workflow-version-decide`、`workflow-version-signal`，支持分支/并行波次/重试/超时/审批/定时器/信号/补偿。细节见 [architecture.md](./architecture.md) 的 M35 章节与 [RFC 核心状态](rfc-0001-0006-core-status.md)。
- **Subagent**：`make-subagent`、`run-subagent`、`run-subagent-tasks`（独立子 context、turn/tool 预算、fork 历史）；M15 增加 managed subagent provider、异步句柄、消息/中断/等待/取消和持久化子会话。
- **RFC-0005 协作与选择**：`make-agent-group`/`start-agent-group`/`add-agent-to-group`/`coordinate-agent-group`、`make-coordination-strategy`（sequential/parallel/hierarchical/supervisor-worker/debate-review/blackboard/dynamic）、`run-coordination-strategy`、`make-blackboard`/`blackboard-publish`/`blackboard-update`、`aggregate-results`；`make-security-manager`/`make-security-policy`/`make-security-principal` 配合 `:security-manager`/`:principal` 上下文进行选择授权，`make-coordination-budget-feedback`/`coordination-budget-feedback-snapshot` 记录逐 agent 用量与负载，`coordination-budget-feedback-sync-execution-ledger`/`coordinator-sync-execution-ledger`/`coordinator-record-agent-usage` 同步执行后端账本或更新反馈；持久化使用 `project-agent-groups`/`restore-agent-group`、`project-blackboards`/`restore-blackboard`、`project-coordination-runs`/`restore-coordination-run`，非 finalized 运行恢复为 `:interrupted`/`:recoverable-p`。
- **RFC-0006 能力与执行账本**：`make-security-manager` 上使用 `issue-capability`/`register-capability`/`find-capability`/`list-capabilities`/`validate-capability`/`effective-capabilities`/`delegate-capability`/`revoke-capability`（支持 action/constraint/expiry 收窄与 `:max-depth` 委派策略、级联撤销、祖先撤销/过期检测、`:session-id`/`:task-id`/`:agent-id` 便捷约束、`capability-constraint`）；委派会评估策略 `:capability-delegate`/`:capability-grant` 并在拒绝时通过 `capability-delegation-denied` 携带决策；能力带撤销策略 `:prevent-new`（默认）/`:cancel-active`/`:terminate-active`，可通过 `register-capability-revocation-listener`/`unregister-capability-revocation-listener` 监听撤销，`execute-with-service` 会对活跃执行按策略调用后端取消/终止钩子。`make-execution-request` 支持 `:capability-token`（capability 对象或 id）与非负实数的 `:resource-limits`（如 `:max-output-bytes`/`:max-tokens`），`execute-with-service` 在策略评估前校验能力并读取 `execution-service-usage-ledger`，跟踪 `execution-service-active-executions`、执行 `execution-service-cancel-capability`，并在提交用量后按 profile/请求限制信号 `resource-limit-exceeded`；`make-execution-usage-ledger`/`execution-usage-ledger-record`/`execution-usage-ledger-check`/`execution-usage-ledger-reserve`/`execution-usage-ledger-commit`/`execution-usage-ledger-release`/`execution-usage-ledger-reserved-usage`/`execution-usage-ledger-reservations`/`execution-usage-ledger-backend-usage`/`execution-usage-ledger-agent-usage`/`execution-usage-ledger-principal-usage`/`execution-usage-ledger-snapshot`/`execution-usage-ledger-data`/`execution-usage-ledger-from-data` 管理 backend 级预算、待提交预留与用量记录；`execution-result-usage` 提取 `:executions`/`:turns`/`:tool-calls`/`:tokens` 及 CPU/墙钟/内存/磁盘/输出/网络等指标，函数后端与本地进程后端会自动上报耗时/进程数/输出字节。策略结果通过 `:execution-usage` 元数据或显式账本同步进入选择反馈与根预算。隔离与配额边界：`prepare-execution-isolation`/`validate-execution-isolation`/`execution-request-isolation-plan` 生成并校验 `<execution-isolation-plan>`（`backend-enforces-resource-p`、`backend-declared-isolation-level`、`backend-declared-resource-enforcement`），请求元数据 `:require-backend-quota-enforcement`/`:require-backend-isolation-p`/`:require-isolation-level` 可强制后端原生配额与隔离级别，失败信号 `execution-quota-unsupported`/`execution-isolation-unsupported`；容器适配器提供 `make-container-sandbox-execution-profile`、`make-container-profile`/`validate-container-profile`（拒绝 privileged/root/可写根/宿主挂载/host 网络/危险 capability/缺失 digest 或 seccomp）、`make-function-container-driver`/`make-unavailable-container-driver` 与 `make-container-execution-backend`；远程 Worker 适配器提供 `make-remote-worker-execution-profile`、`make-worker-registry`/`register-worker`/`discover-workers`/`validate-remote-execution-message`/`remote-execution-payload-digest`、`make-function-remote-channel` 与 `make-remote-worker-execution-backend`。
- **M23 产品化入口**：`<orchestration-runtime>`/`make-orchestration-runtime` 将 catalog、workflow registry、subagent manager 和 runtime tool registry/executor 绑定到会话；`orchestration-tool-definitions`/`orchestration-register-tools` 注册模型工具；`orchestration-session-state` 创建持久化任务/任务管理器；`load-workflow-file`/`load-workflow-registry`/`workflow-from-descriptor` 安全读取 `workflow.sexp`（键 `:id :description :steps :metadata :max-turns`，step 键 `:id :description :prompt :skill-id :max-turns :metadata`）；`run-orchestration-workflow`/`resume-orchestration-workflow`/`orchestration-workflow-result-summary` 执行/恢复并输出结构化摘要；`project-orchestration-state` 汇总 todos/plan/goal/tasks/jobs/workflow-runs/subagents/skill-catalog/agent-groups/blackboards/coordination-runs。

### 5.5 插件

插件是 CLOS `<plugin>` 子类，通过 `plugin.sexp` 描述加载：

```lisp
(:id :example
 :system "lisp-harness-plugin-example"
 :factory "LISP-HARNESS.PLUGIN.EXAMPLE:MAKE-EXAMPLE-PLUGIN"
 :description "Example plugin that publishes a greeting service while started.")
```

```lisp
(let* ((catalog (lisp-harness.kernel:make-plugin-catalog
                 :descriptors
                 (lisp-harness.kernel:discover-plugin-descriptors #P"plugins/")))
       (kernel (lisp-harness.kernel:make-kernel)))
  (lisp-harness.kernel:catalog-load-plugin catalog :example :kernel kernel)
  (lisp-harness.kernel:kernel-start kernel)
  (lisp-harness.kernel:context-get
   (lisp-harness.kernel:kernel-context kernel)
   lisp-harness.plugin.example:+greeting-service-key+))
```

插件可声明配置 schema、依赖/版本约束、服务、分层 scope 资源（tool/provider/skill/prompt 等）、效果 disposer，并支持事务性 start/stop/unload/replace。

本地插件仓库（M24，默认 `~/.lisp-harness/plugins/`）：

```lisp
(asdf:load-system "lisp-harness-management")
(let* ((store (lisp-harness.management:make-plugin-store
               :directory #P"~/.lisp-harness/plugins/"))
       (kernel (lisp-harness.kernel:make-kernel)))
  (lisp-harness.management:plugin-install store #P"plugins/example" :force t)
  (lisp-harness.management:plugin-why store :example :kernel kernel)
  (lisp-harness.management:plugin-doctor store :kernel kernel)
  (lisp-harness.management:plugin-reload store :example :kernel kernel)
  (lisp-harness.management:management-health-report
   runtime :kernel kernel :plugin-store store))
```

`plugin-install` 将包含 `plugin.sexp` 的本地目录事务性复制到仓库（`plugin-install-system` 为已有 ASDF 系统写清单）；`plugin-reload` 对已注册 kernel 插件使用事务性替换，否则注册插件；`plugin-restart` 仅启动已停止的 kernel 插件。`plugin why/doctor` 报告 manifest/ASDF/factory/依赖/加载/注册/状态和问题，ASDF/factory 检查依赖当前 Lisp image。

### 5.6 MCP 与 LSP

```lisp
(asdf:load-system "lisp-harness-integrations")
(let* ((config (lisp-harness.integrations:make-mcp-server-config
                :id "filesystem"
                :transport :stdio
                :command "/usr/local/bin/mcp-server-fs"
                :arguments '("/workspace")
                :working-directory "/workspace"
                :timeout 10))
       (manager (lisp-harness.integrations:make-mcp-manager
                 :servers (list config)))
       (registry (lisp-harness.tools:make-tool-registry))
       (executor (lisp-harness.tools:make-tool-executor)))
  (unwind-protect
       (lisp-harness.integrations:mcp-manager-start
        manager :registry registry :executor executor)
    (lisp-harness.integrations:mcp-manager-close manager)))
```

- MCP：支持 stdio 和 Streamable HTTP（JSON/SSE）；`make-mcp-server-config` 可配置 allow/deny 过滤、`:tool-loading-policy :eager/:lazy`、只读自动审批/写入需审批，以及 M25.4 的 `:authorization`/`:roots`/`:sampling-policy`/`:sampling-max-tokens`/`:elicitation-policy`；工具 id 形如 `MCP__<SERVER>__<TOOL>`；资源工具 `list_resources`/`read_resource`；服务端 instructions 可作为 prompt sections。M25.4 还提供 prompt 工具（`LIST_PROMPTS`/`GET_PROMPT`）、订阅工具（`SUBSCRIBE_RESOURCE`/`UNSUBSCRIBE_RESOURCE`/`POLL_NOTIFICATIONS`）、stdio 服务端 elicitation/sampling/roots 回调与 HTTP OAuth/bearer 授权（细节见 5.10）。
- LSP：`make-lsp-server-config`（绝对可执行文件、工作目录、`:workspace-roots`、语言 id、超时）+ `make-lsp-manager` + `lsp-manager-start :registry ... :executor ...`，安装五个只读导航工具（`:lsp_definition`、`:lsp_references`、`:lsp_document_symbols`、`:lsp_workspace_symbols`、`:lsp_diagnostics`）以及 M25.4 的 9 个文档同步/编辑工具（见 5.10，共 14 个）。路径必须位于工作区内并经过权限检查；应用类编辑工具需审批与读写根目录。
- MCP/LSP 工具都是普通管线工具，经过权限/审批/guard/取消/审计，输出可被 M10 spill 成 artifact。

### 5.7 外部协议适配器（M25.1）

```lisp
(asdf:load-system "lisp-harness-protocols")
;; ACP stdio server over a control host (provider/model defaults required)
(let* ((host *control-host*)
       (acp (lisp-harness.protocols:make-acp-server
             :host host :provider-id :fake :model "fake-model" :max-turns 8)))
  ;; Usually called from CLI `serve acp` with streams:
  (lisp-harness.protocols:acp-serve-stream
   acp :input *standard-input* :output *standard-output*))
;; SDK JSON-RPC stdio endpoint
(let ((sdk (lisp-harness.protocols:make-sdk-server :host *control-host*)))
  (lisp-harness.protocols:sdk-serve-stream
   sdk :input *standard-input* :output *standard-output*))
```

- 适配器通过 `make-control-adapter` 使用控制 host 的本地 token 调用 `control-host-request`，不绕过 M16 会话/agent/审批/问题/事件状态，也不会修改 kernel、runtime 或默认 TUI 路径。
- JSON-RPC 2.0 行协议：标准错误码 `-32700`/`-32600`/`-32601`/`-32602`/`-32603`；control 错误映射为 `-32602`（invalid-request）、`-32601`（unknown-method）、`-32004`（not-found）、`-32001`（unauthorized）、其他 `-32000`，并在 error `data` 中带 `control_code`/`details`。
- ACP：`initialize` 声明 protocolVersion 1、`agentInfo`、`loadSession`、prompt/mcp capabilities；`session/new` 创建持久化 control session + streaming agent（agent/model/max-turns 来自 adapter/profile）；`session/load` 恢复 session 并以 `user_message_chunk`/`agent_message_chunk` 回放已有文本；`session/prompt` 仅接受 text content block，启动异步 control run 并将 `:assistant.delta`/工具事件转换为 `session/update` 的 `agent_message_chunk`、`agent_thought_chunk`、`tool_call`、`tool_call_update`，最终返回 `stopReason`（`end_turn`/`cancelled`/`max_turn_requests`）；`session/cancel`（通知或请求）映射到 control `:agent/cancel`；工具审批通过 server→client 的 `session/request_permission` 与 control `:approval/decide` 往返（allow_once/reject_once）。非空 ACP `mcpServers` 会被拒绝（MCP 请在 profile 配置）；交互问题自动回答“不支持”提示。
- SDK JSON-RPC：`initialize`、`ping`、`shutdown`、`control/call`（params 为 `{"method":"session/create","params":{...}}`）以及直接方法派发（如 `session/create`、`session/list`、`snapshot`）；JSON params 转 control plist，control 结果转 snake_case JSON。最小 client：`make-json-rpc-client`、`json-rpc-client-request`、`json-rpc-client-call`、`json-rpc-client-notifications`。
- Control `:agent/create` 新增可选参数 `:streaming-p`（默认 nil），供适配器启用流式事件；不改变既有调用者。

### 5.8 多模态附件（M25.2）

```lisp
(asdf:load-system "lisp-harness-attachments")
;; 直接创建有界附件仓库并转换为用户内容块
(let* ((store (make-attachment-store :max-image-bytes (* 2 1024 1024)))
       (attachment (attachment-store-ingest-file store "chart.png" :kind :image))
       (block (attachment->image-block attachment :alt-text "AAPL chart")))
  (list (attachment-id attachment)          ; att-<digest>
        (attachment-locator attachment)     ; attachment://att-...
        (image-block-data block)))          ; base64（默认 include-data t）
;; 从 runtime 获取共享附件仓库
(let ((store (runtime-attachment-store runtime)))
  (attachment-store-summary store))
;; 用户消息/请求可携带有序 text/image/file content blocks
(make-user-message "请分析这张图"
                   :content-blocks (list (attachment->image-block attachment)))
```

- 新增 `lisp-harness-attachments` 系统（`src/attachments/`）：base64 编解码、FNV-1a digest、PNG/JPEG/GIF/WebP 嗅探、`<attachment>` 与内存/文件后端 `<attachment-store>`（默认 8 文件/2 MiB 图片/1 MiB 文件/4 MiB 总量，按 digest 去重并持久化 `.bytes`/`.meta` 安全 S-expression 文件）、`attachment->image-block`/`attachment->file-block`。
- `<image-block>`/`<file-block>` 新增可选非空 base64 `:data`；用户消息可携带有序 text/image/file 块；system/developer/tool 仍拒绝内容块。session snapshot、recorded/fake provider 与 request digest 在存在时保留 `:data`（为 nil 时省略以兼容既有 fixture/digest）。
- Provider 转换：新增 `make-audio-block`、`make-video-block`/`make-video-frame`、`make-document-block`、`make-json-block`、`make-refusal-block`、`make-untrusted-text-block`、`make-tool-result-block`，支持 session/serialization、recorded fixture、stream block 与 message digest；角色校验拒绝 system/developer 内容块、user 消息中的 reasoning/tool-call/tool-result。能力目录新增 `supports-audio-p`/`supports-video-p`/`supports-documents-p` 与 `:audio`/`:video`/`:documents` feature，网关会按块校验能力。Provider 转换：DeepSeek 输出 `text`/`image`/`document`（`file`/`document`），`json`/`refusal`/`untrusted-text` 以文本载荷显式转换，audio/video fail-closed；OpenAI-compatible 输出 `text`/`image_url`/`file`（`file`/`document`）/`input_audio`（音频需内联 data 与格式），`json`/`refusal`/`untrusted-text` 显式转换为文本，video 或无内联数据的音频 fail-closed；响应中的 refusal 字段解析为 refusal block。无内容块的普通文本消息保持原有字符串载荷。
- Runtime/profile：`make-runtime` 支持注入 `:attachment-store`，未注入时按 `:attachment-*` 配置构建；`runtime-attachment-store` 暴露共享 store，built-in 工具注册与 `read_image` 共用；有效配置/schema/diagnostics 包含 `:attachments` 信息。
- `read_image` 内置工具：低风险、仅读根目录、无需审批；通过统一执行器的权限/沙箱/审计管线校验工作区路径与图片格式，写入共享 store，并返回 JSON 描述（`attachment_id`/`locator`/`kind`/`media_type`/`name`/`size`/`digest`/`alt_text`）。注意它返回元数据/locator，不直接把图片作为模型可见的 image block，也不做 OCR。
- 控制 host：`:agent/prompt` 支持可选 `:content-blocks` 安全 wire plist（`:type` 为 `:text`/`:image`/`:file`，附带 `:uri`/`:media-type`/`:alt-text`/`:name`/`:size`/`:digest`/`:data` 等）；`control-host-start-agent-prompt`/`control-host-prompt` 支持 `:content-blocks` 内容块对象，存在内容块时允许空 prompt 字符串。控制 wire 的内联 base64 数据仍受控制协议字符串长度上限约束；进程内 CLI 路径不经过该限制。
- 已知边界：附件是有界本地 base64/文件载荷（无 OCR/视觉分析/SVG/自动淘汰）；内联 `:data` 会同时出现在内容块与 session snapshot 中（约 4/3 膨胀并与文件 store 重复）；OpenAI 文件块无内联数据时降级为文本占位符；ACP prompt 仍仅支持文本。

### 5.9 高级执行（M25.3）

```lisp
;; Profile/plist 示例（安全 S-expression，可放在 profile 中）
;; (:terminal (:max-sessions 4 :max-buffer-bytes 262144 :max-output-bytes 65536
;;             :default-mode :auto)
;;  :run-code (:enabled t :timeout 30 :max-source-bytes 65536
;;             :languages ((:name :python3 :executable "/usr/bin/python3"
;;                          :arguments ("-I" "{script}") :extension "py")))
;;  :worktrees (:directory ".lisp-harness/worktrees" :max-worktrees 8))

;; 程序化注入 browser / computer-use adapter（默认 disabled fail-closed）
(let* ((browser (lisp-harness.execution.adapters:make-function-browser-adapter
                 :name :my-browser
                 :functions
                 (list :open (lambda (args) "session-1")
                       :navigate (lambda (args) (list :url (getf args :url)))
                       :snapshot (lambda (args) "snapshot")
                       :click (lambda (args) "clicked")
                       :type (lambda (args) "typed")
                       :screenshot (lambda (args) (list :format "png"))
                       :close (lambda (args) "closed"))))
       (computer (lisp-harness.execution.adapters:make-function-computer-use-adapter
                  :name :my-computer
                  :functions (list :screenshot (lambda (args) "screen"))))
       (runtime (lisp-harness.runtime:make-runtime
                 :context context
                 :config config
                 :browser-adapter browser
                 :computer-use-adapter computer)))
  (lisp-harness.runtime:runtime-execution runtime))
```

- 新 `lisp-harness-execution-adapters` 系统（`src/execution-adapters/`）：`<terminal-config>`/`<terminal-manager>`、`<run-code-config>`、`<worktree-config>`/`<worktree-manager>`、`<browser-adapter>`/`<computer-use-adapter>` 协议与 function adapter、`<advanced-execution>` facade/report。
- 新内置工具（`src/builtins/advanced.lisp`，均走统一权限/审批/沙箱/审计/超时取消/输出 spill 管线）：`terminal_open`、`terminal_send`、`terminal_read`、`terminal_close`、`terminal_list`、`run_code`、`browser`、`computer`、`worktree_create`、`worktree_enter`、`worktree_exit`、`worktree_list`、`worktree_remove`。
- 终端：SBCL POSIX 支持时默认 `:auto` 使用 PTY，否则 pipe；每个 session 有后台 reader 线程和有界 pending buffer（满时丢弃最旧字符并标记 truncated），`terminal_send` 在可取消的分片等待后交付输出，`terminal_close`/`runtime-close` 清理进程树；输出超限可触发 M10 spill/artifact。
- `run_code`：语言必须是配置中的绝对可执行文件 + `{script}` 参数模板；默认发现 `:shell`、外部 SBCL `:lisp`（显式 `--core` 以适配 clean env）、以及存在时的 `:python3`/`:node`。脚本临时写入活跃 workspace 的 `.lisp-harness-run-code-*` 文件并用 `unwind-protect` 删除；通过 `run-tool-process` 以干净 `LANG=C` 环境、权限 executable allowlist、fail-closed 沙箱、超时/取消执行，输出带 `language`/`exit_code`/stdout/stderr 边界标记。代码绝不在宿主 Lisp 镜像中 eval，也没有直接把工具回调桥接进子进程（避免绕过审批）。
- Browser/computer：`browser` 工具通过 `:action` 执行 `open/navigate/snapshot/click/type/screenshot/close`（`:url`/`:selector`/`:text`/`:session-id`）；`computer` 执行 `screenshot/click/type/key`（`:x`/`:y`/`:button`/`:text`/`:key`）。默认 disabled adapter fail-closed；browser `open/navigate` 仅接受 HTTP(S) URL，并受 sandbox `:allow-network-p` 约束；两者高 risk 且需要审批；返回 JSON 结果。可通过 `make-function-browser-adapter` / `make-function-computer-use-adapter` 注入可信后端。
- Worktree：`worktree_create`（可选 `:branch`）在安全 workspace 相对目录创建真实 git worktree；`worktree_enter`/`worktree_exit` 切换当前 agent 的活跃 workspace，之后文件/搜索/图片/bash/terminal/run_code 均按活跃 worktree 解析；`worktree_list`/`worktree_remove` 查看/删除；`worktree_create`/`remove` 高 risk 需审批；拒绝非 git 仓库、重复/非法名称、数量超限和 symlink 逃逸。
- Runtime 配置：`:terminal`/`:run-code`/`:worktrees` 进入有效配置、schema 与 diagnostics（`:execution`）；`make-runtime` 支持 `:execution`/`:browser-adapter`/`:computer-use-adapter` 注入；`runtime-close` 关闭终端和活跃 browser session。macOS Seatbelt profile 额外允许 `/dev/null` 写入（git 运行需要）。

### 5.10 MCP 高级能力与 LSP 文档编辑（M25.4）

```lisp
;; MCP 高级配置示例（仅 HTTP 支持 :authorization；stdio 禁止）
(let ((config (lisp-harness.integrations:make-mcp-server-config
               :id "quant-mcp"
               :transport :http
               :url "https://mcp.example.com/rpc"
               :authorization (list :type :oauth-client-credentials
                                    :token-url "https://auth.example.com/token"
                                    :client-id "lisp-harness"
                                    :client-secret-env "QUANT_CLIENT_SECRET"
                                    :scope "mcp.read")
               :roots (list "/Users/me/quant-workspace")
               :sampling-policy :allow
               :sampling-max-tokens 1024
               :elicitation-policy :ask)))
  ;; 运行时可用 :mcp-sampling-provider/:mcp-sampling-model 构建 provider 处理器
  (lisp-harness.integrations:mcp-server-config-authorization config))

;; MCP client 高级 API（manager 也提供对应工具）
(lisp-harness.integrations:mcp-client-list-prompts client)
(lisp-harness.integrations:mcp-client-get-prompt client "analyze" '(("symbol" . "AAPL")))
(lisp-harness.integrations:mcp-client-subscribe-resource client "market://quotes/AAPL")
(lisp-harness.integrations:mcp-client-poll-notifications client :timeout 1.0)
(lisp-harness.integrations:mcp-client-clear-notifications client)
(lisp-harness.integrations:mcp-client-set-roots client '("/Users/me/quant-workspace"))

;; MCP manager 注入 elicitation/sampling 处理器（也可由 runtime provider 处理器提供）
(lisp-harness.integrations:make-mcp-manager
 :servers (list config)
 :elicitation-handler (lambda (request) (list :action :accept :content (list :confirm t)))
 :sampling-handler (lambda (request) (list :role :assistant
                                         :content "sampled text"
                                         :model "fake-model")))

;; LSP 文档同步与编辑工具（需客户端支持对应能力；apply 工具需审批）
;; 工具：lsp_open_document、lsp_change_document、lsp_close_document、
;; lsp_format、lsp_apply_format、lsp_rename、lsp_apply_rename、
;; lsp_code_actions、lsp_apply_code_action
(let ((manager (lisp-harness.integrations:make-lsp-manager
                :servers (list lsp-config))))
  (lisp-harness.integrations:lsp-tool-definitions manager)) ; 14 个工具定义
```

- **MCP prompts：** `prompts/list` 分页/描述校验（参数元数据）与 `prompts/get`（字符串参数校验，将 text/resource/resource_link/image/audio 内容投影为有界文本）；manager 在服务端声明 `prompts` 能力时安装 `LIST_PROMPTS`/`GET_PROMPT` 工具。
- **MCP 资源订阅/通知：** `resources/subscribe`/`unsubscribe`、有界 100 条通知队列；`notifications/resources/updated` 等通知在处理响应时记录，`mcp-client-poll-notifications` 可带 timeout 在 stdio 上发送 ping 以刷新输入后取走通知（无后台 reader 线程推送）；manager 在服务端支持订阅时安装 `SUBSCRIBE_RESOURCE`/`UNSUBSCRIBE_RESOURCE`/`POLL_NOTIFICATIONS` 工具。
- **MCP elicitation：** 仅处理 stdio 服务端发起的 `elicitation/create`；校验扁平基础类型 JSON schema（最多 32 属性）；默认处理器通过当前工具执行上下文的 question hook 询问用户输入 JSON 对象，合法且符合 schema 为 `accept`，取消/非法/无 hook 为 decline；关闭能力时返回 `-32601`，非法 schema 返回 `-32602`，处理器错误返回 `-32603`。
- **MCP sampling：** 仅当 `:sampling-policy :allow` 且配置了处理器/provider 时声明采样能力；校验 1–64 条文本消息、systemPrompt 上限 64 KiB、temperature [0,2]、stopSequences ≤16，并将 maxTokens 限制到服务器配置上限；handler 返回 assistant 文本/model/stopReason；服务端不会获得 harness 工具。Runtime 可通过 `make-runtime :mcp-sampling-handler`、`:mcp-sampling-provider`/`:mcp-sampling-model` 构建 provider 处理器（CLI profile 传递 profile provider/model），并可通过 `runtime-mcp-sampling-handler` 读取；重载 MCP 时保留该处理器。
- **MCP roots/授权：** `:roots` 规范化为 `file://` 条目并响应 `roots/list`；`mcp-client-set-roots`/`mcp-manager-set-roots` 更新后发送 `notifications/roots/list_changed`。HTTP `:authorization` 支持 `:bearer`（`token-env`）、`:oauth-client-credentials`、`:oauth-refresh`（refresh-token）；令牌缓存到期、401 时失效重试一次，密钥仅来自环境变量/注入处理器且不会出现在诊断/错误中；HTTP 服务端发起的回调仍 fail-closed 不支持。
- **LSP 文档同步/编辑：** 客户端跟踪打开的文档（`didOpen`/`didChange`/`didClose`/sync，单调版本、拒绝无变化重复同步）；新增 `lsp-client-format-edits`/`format-document`、`rename-edit`/`rename`、`code-actions-data`/`code-actions`、`execute-command`；`WorkspaceEdit` 同时解析 `changes`/`documentChanges`（含版本文本编辑和资源操作元数据）；UTF-16 位置（含代理对）转换、越界/逆序/重叠拒绝、结果大小上限；apply 工具先对每个目标执行 `authorize-tool-path :write` 与所选 server 的 workspace-root 包含检查，校验打开文档版本，通过受保护边界读写并重新同步文档；拒绝文件 create/rename/delete 操作。服务端 `workspace/applyEdit` 默认返回 `applied:false`，仅 code-action command 路径提供经授权的 handler。
- **LSP 新工具与权限：** `lsp_open_document`/`lsp_change_document`/`lsp_close_document`/`lsp_format`/`lsp_rename`/`lsp_code_actions` 为低风险只读/同步/预览（无需审批，读根目录）；`lsp_apply_format`/`lsp_apply_rename`/`lsp_apply_code_action` 为中等风险（需审批，读写根目录）；能力不满足返回 `lsp-capability-error`。`runtime-reload-lsp` 会移除全部 14 个 LSP 工具；LSP 诊断包含打开的文档摘要。

### 5.11 Provider 能力目录、模型路由、远程控制与遥测（M25.5）

```lisp
;; Provider 能力目录（<model-capability> 新标志与 provider 级 catalog）
(let* ((capability (lisp-harness.llm.providers:make-model-capability
                    :model "my-model"
                    :context-window 64000
                    :supports-tools-p t
                    :supports-tool-choice-p t))
       (provider (lisp-harness.llm.providers:make-provider-from-config
                  (list :kind :openai-compatible
                        :id :my-provider
                        :model "my-model"
                        :credential-env "MY_API_KEY"
                        :model-capabilities (list capability)))))
  (lisp-harness.llm.providers:model-capability-feature-p capability :tool-choice)
  (lisp-harness.llm.providers:model-capability-plist capability)
  (lisp-harness.llm.providers:provider-capability-catalog provider))

;; Profile 中的模型路由示例
;; (:providers ((:kind :deepseek :id :deepseek :model "deepseek-chat" :credential-env "DEEPSEEK_API_KEY")
;;              (:kind :openai-compatible :id :backup :model "gpt-4o-mini" :credential-env "OPENAI_API_KEY"))
;;  :model-routes ((:id :auto
;;                  :targets ((:provider-id :deepseek :requires (:tools))
;;                            (:provider-id :backup :model "gpt-4o-mini"))
;;                  :fallback-on (:timeout :rate-limit :transient)))
;;  :provider-id :auto)
;; 程序化路由（目标 provider 必须已在 registry 中）
(let* ((registry (lisp-harness.llm:make-provider-registry :providers (list provider)))
       (route (lisp-harness.llm.providers:make-routing-provider
               :id :auto
               :targets '((:provider-id :my-provider :model "my-model"))
               :fallback-on '(:timeout :transient)
               :registry registry)))
  (lisp-harness.llm:provider-registry-register registry route)
  (lisp-harness.llm.providers:routing-provider-last-attempts route))

;; 单用户 loopback 控制客户端
#+sbcl
(let ((client (lisp-harness.control:connect-control-socket-client
               :host "127.0.0.1" :port 12345 :token "secret" :timeout 5)))
  (unwind-protect
       (progn
         (lisp-harness.control:control-client-ping client)
         (lisp-harness.control:control-client-call
          client :session/create :params '(:id "remote-s1"))
         (lisp-harness.control:control-client-follow client :after 0 :limit 20))
    (lisp-harness.control:control-client-close client)))

;; OTLP traces/metrics（会话日志事件 -> payload 或直接导出）
(let* ((exporter (lisp-harness.observability:make-otlp-exporter
                  :endpoint "http://127.0.0.1:4318/v1/logs"))
       (events (lisp-harness.session:session-log-events log)))
  (lisp-harness.observability:session-telemetry-summary events)
  (lisp-harness.observability:otlp-trace-payload exporter events :session-id "s1")
  (lisp-harness.observability:otlp-metrics-payload exporter events :session-id "s1")
  (lisp-harness.observability:otlp-export-traces exporter events :session-id "s1")
  (lisp-harness.observability:otlp-export-metrics exporter events :session-id "s1"))
```

- **能力目录：** 新增能力标志 `:supports-streaming-v2-p`、`:supports-system-prompt-p`、`:supports-temperature-p`、`:supports-max-tokens-p`、`:supports-tool-choice-p`、`:supports-parallel-tool-calls-p`；`model-capability-feature-p`/`model-capability-features`/`model-capability-plist`、`provider-adapter-features`、`provider-capability-catalog`。runtime `runtime-model-report` 增加 `:provider-catalog`；CLI `model` 展示新标志/provider features/路由目标与 fallback 策略。能力仍是 advisory 元数据，不是协议保证。
- **模型路由：** 路由是普通 provider（`<routing-provider>`），可用 `provider-id` 直接选择。按顺序尝试目标，支持目标 `:model` 覆盖、`:requires` 能力筛选（能力目录缺少对应模型或缺少特性则跳过该目标；全部不合格返回 `provider-invalid-request-error` code `:no-eligible-target`）、`:fallback-on` 指定可回退错误 kind（默认 timeout/rate-limit/transient/response/unexpected/authentication/unknown-provider，`nil` 禁用）。`complete`、`stream`、`stream-v2` 的**建流阶段**支持回退；流已建立后的中途错误仍原样传播。`routing-provider-last-attempts` 返回最近一次尝试记录（target/provider/model/status/reason），回退诊断写入 context diagnostics（仅安全元数据）。
- **远程控制客户端：** `<control-client>` 支持已有 stream（`make-control-stream-client`）或 loopback socket（`connect-control-socket-client`，仅 `127.0.0.1`/`localhost`，可选 timeout）。`control-client-request` 返回校验后的响应 envelope（校验协议版本、响应 id 关联），`control-client-call` 返回 result 或抛 `control-remote-error`（含服务端 code/details/response）；传输/EOF/超时错误为 `control-client-transport-error`。便捷函数 `control-client-ping/capabilities/snapshot/follow`（follow 维护 `control-client-last-cursor`）。CLI `serve socket [--port N]` 绑定 127.0.0.1、打印实际端口并要求 token；`remote` 子命令支持 `ping/capabilities/snapshot/follow/approvals/questions/request METHOD [--params-file FILE]`，未知/无效/未找到等远程错误映射到 CLI 退出码（2/3/1）。仅单用户本地/SSH 端口转发场景，无 TLS/多用户授权。
- **遥测：** `otlp-trace-payload` 从会话事件构造确定性 `resourceSpans`（turn span + model/tool step 子 span，trace/span/parent id、状态、token 属性、`:timestamp-function` 或序列时间回退；仅 step-start/step-end/assistant-attempt-end 产生 step span）；`otlp-metrics-payload` 生成累计 sum metrics（事件数、完成 turn、model step、tool call/error、prompt/completion/total tokens，aggregation temporality 2、monotonic）；`session-telemetry-summary` 返回本地摘要。exporter 新增 `:traces-endpoint`/`:metrics-endpoint`（未提供时从 `/v1/logs` 推导为 `/v1/traces`/`/v1/metrics` 或追加 `/v1/<signal>`）；`otlp-export-traces`/`otlp-export-metrics` 及 session-handle 版本各同步 POST 一次；CLI `export otlp --signal logs|traces|metrics` 默认 logs。仍是同步 JSON over HTTP，无 protobuf/gRPC、重试队列、逐 tool-call span 或分布式 trace context。

## 6. 控制协议与 Emacs

### 6.1 控制协议 v1

请求和响应使用可安全序列化的属性列表，推荐通过 `help`/`capabilities` 查看完整方法列表。示例请求：

```lisp
(:lisp-harness-control t
 :version 1
 :id "req-1"
 :token "local-secret"
 :method :snapshot
 :params nil)
```

`serve` 以每行一个 S-expression 请求、每行一个响应的方式读写 stdio。主要方法：

- `:ping`、`:capabilities`、`:snapshot`、`:follow`、`:diagnostics`、`:diagnostics/report`、`:errors`、`:inspect/error-codes`
- `:session/create/list/get/resume/query/delete/projection/search`
- `:agent/create/list/get/remove/prompt/steer/followup/cancel`
- `:approval/list/decide`、`:question/ask/list/answer`
- `:inspect/kernel`、`:inspect/plugins`、`:inspect/kernel-config`、`:inspect/kernel-config-schema`、`:inspect/kernel-services`、`:inspect/kernel-transactions`、`:inspect/store-sessions`、`:inspect/store-session`、`:inspect/agents`、`:inspect/agent-trace`

协议特性：本地 bearer token、事件环形缓冲和游标重连（落后会返回 `resync-required`，需重新取 snapshot）、异步运行、审批/问答等待、stdio 和仅绑定 `127.0.0.1` 的 TCP 传输。Lisp 中可直接使用：

```lisp
(asdf:load-system "lisp-harness-control")
(let* ((host (lisp-harness.control:make-control-host
              :auth-token "local-secret"))
       (response (lisp-harness.control:control-host-call host :snapshot)))
  (getf response :ok))
```

### 6.2 Emacs

加载项目内 Elisp（不修改全局配置）：

```elisp
(add-to-list 'load-path "/Users/wyg/projects/lisp-harness/emacs/")
(require 'lisp-harness)
```

常用命令：

- `M-x lisp-harness-kernel`、`lisp-harness-plugins`、`lisp-harness-sessions`、`lisp-harness-session`、`lisp-harness-agents`、`lisp-harness-agent-trace`
- `M-x lisp-harness-snapshot`（显示 snapshot 并记录游标）
- `M-x lisp-harness-events` / `lisp-harness-follow-events`（事件 buffer，`g` 刷新）
- `M-x lisp-harness-approvals`（审批 buffer，`a` 批准、`d` 拒绝、`g` 刷新、`q` 退出）
- `M-x lisp-harness-prompt-pending-approvals`（逐个弹出 `y-or-n-p` 审批）
- `M-x lisp-harness-prompt`（向指定 agent 发送 prompt）

默认通过 SLY/SLIME 调用 `lisp-harness.control:control-default-call`；也可设置 `lisp-harness-protocol-transport-function` 注入自定义协议 transport，或 `lisp-harness-eval-function` 注入自定义求值器。连接前需在 Lisp 镜像中安装默认 control host。Buffer 为只读文本，刷新由命令触发（无实时推送）。

## 7. 观测、诊断与导出

- **Projection**：查看会话元数据、generation、事件/消息/trace 计数、工具/token 用量、压缩状态；消息和 trace 默认不包含，需显式 `--with-messages`/`--with-trace`。
- **Search**：在单会话事件中线性搜索文本，默认大小写不敏感，可用 `--case-sensitive` 与 `--limit`。
- **错误码**：`lisp-harness errors` 或控制方法 `:errors` / `:inspect/error-codes` 返回 control/provider/CLI 退出码的结构化参考；完整说明见 [error-codes.md](./error-codes.md)。
- **Diagnostics report**：`lisp-harness --profile ... diagnostics report` 汇总运行时/实现版本、协议版本、健康状态、capabilities、诊断摘要和错误码。
- **OTLP 导出**：`export otlp` 或 `otlp-export-session-handle` 把事件日志分批发送到 OTLP/HTTP JSON 端点（resource/scope/logRecords，事件体为规范 S-expression，附带事件类型/序号/session/turn/step 属性）；2xx 视为成功，失败抛 `otlp-export-error`。默认使用 curl，可注入 `<http-transport>`。
- 详细说明见 [observability.md](./observability.md)。

## 8. 测试、质量门禁与发布

```sh
./scripts/check.sh             # 一键全门禁
./scripts/run-tests.sh         # FiveAM 全量测试（已包含验收测试）
./scripts/check-acceptance.sh  # 端到端产品验收套件（66 checks）
./scripts/check-market-mcp.sh --help # 可选行情 MCP 健康检查/诊断（不需要 LLM API key）
./scripts/check-emacs.sh       # Emacs byte-compile + ERT
./scripts/bench.sh             # 确定性性能/稳定性 benchmark
./scripts/check-coverage.sh    # SBCL sb-cover LCOV 覆盖率（默认最低 40%）
./scripts/check-release.sh     # 可复现源码包 + 可执行文件 smoke
./scripts/check-docs.sh        # 校验 README.md 与 README.zh.md 的标题/代码块/相对链接一致性
./scripts/build-release.sh     # 生成发布包、BUILD-MANIFEST.sexp 和 .sha256
./scripts/build-executable.sh  # 生成独立 SBCL 可执行文件
```

当前基线（M25.5 + 产品化收尾 + 可选 live 验收模板 + 行情 MCP 健康检查 + 文档一致性检查 + 架构现代化 M26–M35 + RFC-0002 多模态内容块、RFC-0003 任务生命周期与 RFC-0005 协作层/高级选择与持久化补齐）：`check.sh` 通过，零编译警告，9760 FiveAM checks（9758 pass，2 个 opt-in live provider skip，0 fail；`:lisp-harness.acceptance` 66 checks、`:lisp-harness.live-acceptance` 95 checks、`:lisp-harness.market-mcp` 88 checks、`:lisp-harness.docs` 23 checks、`:lisp-harness.services` 16 checks、`:lisp-harness.json` 30 checks、`:lisp-harness.transport` 27 checks、`:lisp-harness.configuration` 94 checks、`:lisp-harness.platform` 64 checks、`:lisp-harness.event.registry` 136 checks、`:lisp-harness.multimodal.m25` 213 checks、`:lisp-harness.llm.stream` 279 checks、`:lisp-harness.m31` 278 checks、`:lisp-harness.m32` 682 checks、`:lisp-harness.m33` 342 checks、`:lisp-harness.m34` 203 checks、`:lisp-harness.m35` 782 checks、`:lisp-harness.architecture` 623 checks），6 个 Emacs ERT 测试，文档一致性检查（16 headings、11 code blocks、62 relative links），benchmark、覆盖率门禁（66.9%）与可复现 release smoke 通过。仓库还提供 `.github/workflows/check.yml` 镜像同一门禁（需要联网安装 Quicklisp/FiveAM）。

### 应用服务层与控制/CLI 拆分（M29）

- 新的 `lisp-harness-services` 系统提供 `<application-service>` 门面，统一包装 session、agent、approval/question、orchestration、management、diagnostics、event、transport 与 export 服务，并容纳 safe headless profile 加载与 CLI 附件策略；CLI 包继续 re-export 原有 profile/attachment 符号以保持兼容。
- `src/control/host.lisp` 只保留 control host 核心模型/事件/能力，领域逻辑拆分到 `src/control/services/`；`src/cli/` 拆分为 context/parser/render/session/agent/management/transport handlers 与 dispatcher，且所有 `*cli-*` 全局动态变量替换为显式 `<cli-context>`/`<cli-session>`。
- 协议适配器（control adapter/ACP/SDK）同时接受 `:host` 与 `:service`，`ensure-application-service` 也兼容 host/profile/service；大型集成与编排文件（MCP/LSP/workflow/product/agent loop）按领域拆分但保持包 API 不变。架构细节见 [architecture.md](./architecture.md) 与 ADR-0083。

### 平台原语与事件注册表（M30）

- 运行时时钟、deadline、sleep、锁、原子单元、取消令牌、worker/scheduler、进程与文件系统边界由 `lisp-harness-platform` 提供；默认使用 native 实现，测试可注入 `<fake-platform>` 与 deterministic clock/manual scheduler。
- 会话事件通过 `lisp-harness-event-registry` 注册类型、版本、编码/解码和 upcaster；序列化、投影、telemetry、control hook 映射和 NDJSON envelope 通过已注册 handler 分发，旧版 v1 会话日志保持可读。
- 架构细节见 [architecture.md](./architecture.md) 与 ADR-0082。

### 模型网关与可观测性插桩（M31）

- 新的 `lisp-harness-telemetry` 提供 trace/span/correlation 上下文、span/metric/log 记录、有界线程安全 collector 和可选 exporter 协议；`lisp-harness-llm` 负责 `<model-gateway>`、`<model-request-context>`、中间件（deadline/token budget/telemetry metadata）、能力校验、重试/路由回退、token/费用估算、流式指标与模型 span/metric。Provider 适配器保持薄层，原有 `complete-*`/`stream-*` helper 和路由 API 兼容。
- agent run/turn/model-step/tool-step、tool.execute、MCP/LSP 请求、browser/computer/terminal/worktree/run_code 执行都会记录 span/metric，trace/span/correlation 通过动态上下文传播到 session event 的可选关联字段（未设置时编码保持 v1 兼容）；runtime 会安装 model gateway 并报告其健康状态。
- OTLP 仍为可选组件：原有 session-log OTLP API 不变，新增 `<otlp-telemetry-exporter>` 可通过共享 HTTP 传输导出 collector span/metric/log。架构细节见 [architecture.md](./architecture.md) 与 ADR-0084。

### 统一执行后端与安全管理器（M32）

- 新增 `lisp-harness-security` 系统（仅依赖主系统与 platform），提供 `<security-principal>`、`<security-request>`、`<policy-decision>`（`:allow`/`:deny`/`:require-approval`/`:allow-with-constraints`，含原因、命中规则、obligations、审批标志、审计级别）、`<security-policy>` 和线程安全 `<security-manager>`；`evaluate-policy` 将基线限制与优先级策略按 `deny > require-approval > allow-with-constraints > allow` 合并，保留匹配规则与 obligations，支持 `combine-policy-decisions`、`explain-policy-decision`、策略注册/移除/查询和 context 注入。
- 新增 `lisp-harness-execution-core`（依赖主系统、platform、security），提供 `<execution-profile>`（`:L0`–`:L5` 隔离级别、允许操作及文件系统/网络/进程/资源/secret/audit 策略与默认/可信/受限 shell/浏览器沙箱 profile）、`<execution-request>`（含 `:capability-token`）、`<execution-result>`（含 `:resource-usage`）、统一 backend 生命周期/执行/取消/状态/终止/收集/清理/健康泛型函数以及 `<function-execution-backend>` 适配器；`execute :around` 对缺失/拒绝决策、profile 限制、不支持操作及未运行/不可用/已释放 backend 一律 fail-closed；`<execution-service>` 提供 backend 注册/选择/自动启动、服务级安全管理、能力校验、执行用量账本/backend 级预算、健康报告、关闭释放与 context 注入。该补齐阶段还新增 `src/security/capability.lisp` 能力生命周期模块与 `src/execution-core/ledger.lisp` 用量账本模块（自动附加 `:execution-backend-id`/`:execution-usage`/`:execution-usage-sequence` 结果元数据供 orchestration selection/budget feedback 同步）。
- `lisp-harness-tools` 管线接入 Security Manager：executor/execution-context 显式携带 security-manager/decision/execution-service（不使用全局状态），`security-policy-denied` 继承 `tool-permission-denied` 并附带决策，`:tool-call` 决策在 pre-execute hooks 之后、guards/sandbox/approval 之前评估且保持原有 observer 事件顺序；`authorize-tool-operation` 覆盖文件系统/进程/web 网络边界，process 决策的 `:timeout`/`:max-output-bytes` obligations 会约束实际调用；`run-tool-process` 通过 `:local-process` function backend/service 执行（无 runtime service 时自动创建本地服务），保持原有结果/错误条件兼容。
- `lisp-harness-execution-adapters` 将 terminal、browser/computer-use、worktree 与本地进程注册到共享执行服务，保留 M31 telemetry span/metric，先评估安全决策再路由 backend 并解包结果；builtins 将执行上下文传入 browser/computer/terminal，web/browser 网络检查走 Security Manager；`run_code` 继续通过已准备的沙箱化子进程/backend 路径。runtime 创建或接收 manager/service，注入 advanced execution、tool executor 与 context，在 diagnostics/effective config 中暴露 `:security` 与 `:execution-service` 健康，并在关闭时释放服务。架构细节见 [architecture.md](./architecture.md) 与 ADR-0085。

### 持久化、检查点、恢复与租约（M33）

- 新增 `lisp-harness-persistence`（仅依赖主系统、platform、agent、session），提供乐观并发的状态仓库（内存/文件 S-expression）、事务接口、事件存储（内存以及适配现有 session backend 的 `:persistence-event` 扩展事件存储，保持会话格式与回放兼容）、检查点存储（payload hash、schema/runtime 元数据、definition snapshot 引用、校验/恢复/失效/最新有效选择）、不可变 definition snapshot 存储（内容 hash、依赖解析、冲突检测）、事务性 outbox/inbox、幂等记录、外部副作用对账、runtime lease（owner/epoch/过期/fencing）和恢复管理器。
- `commit-state-transition` 在同一事务边界内写状态、追加事件、写入 outbox，失败时回滚状态；恢复管理器会扫描会话日志、事件存储和状态仓库中的未完成 agent run/task/workflow/approval，按保守策略分类为 resume/replay/retry/reconcile/manual，选择有效检查点并记录恢复事件与尝试；对未决工具副作用只追加 unknown 结果/关闭事件并纳入对账，不自动重放外部副作用。`application-service-recovery` 在应用服务层暴露启动恢复入口（可通过 control host 的 session backend 运行）。
- 可选 SQLite/PostgreSQL 关系型后端仅提供设计/接入计划（见 [persistence-backends.md](./persistence-backends.md)），默认本地运行和 CI 不需要任何数据库驱动。架构细节见 [architecture.md](./architecture.md) 与 ADR-0086。


### 智能体运行时与插件生命周期完善（M34）

- 新增 `lisp-harness-agent-lifecycle`（仅依赖主系统、platform、IR、LLM、agent、session、persistence）：不可变/版本化的 `<agent-definition>`（规范化数据、内容 hash、snapshot ID 与校验）、`<agent-registry>`（最新定义查找与按 capability/task 发现）、`<agent-instance>`/`<agent-run>`（显式状态转换表、历史与数据往返）、有序中间件链、调度器协议与同步参考实现，以及 `<agent-manager>`（注册表、持久化服务、调度器、中间件、agent builder 与 runtime id；持久化 definition snapshot、状态记录与运行事件，提供运行/暂停/恢复/检查点/恢复）。
- agent loop 支持暂停检查、`:paused`、run-state turn limit 与 `:initial-turn` 续跑；`pause-agent-run` 保存检查点并进入 paused，`resume-agent-run` 从检查点消息/next-turn/remaining-turns 重建会话继续执行；`checkpoint-agent-run` 与 `recover-managed-agent-run` 通过 M33 持久化及 definition snapshot 恢复运行。
- 插件 manifest 增加 schema/运行时版本范围/依赖版本要求/版本化服务契约校验，提供 compatibility/bundle 报告并在 catalog 加载前检查；新增显式 `plugin-resolve`/`plugin-install-resources`/`plugin-dispose`/`plugin-health`/`plugin-migrate`/`plugin-upgrade-instance` 与 kernel 对应操作；升级要求版本严格递增，先执行迁移再做事务化替换，迁移失败保留旧插件。管理插件库支持新字段序列化、why/doctor 兼容性信息和 `plugin-store-upgrade`。
- runtime 引入版本化 capability registry 与 `<runtime-capability-plugin>`（启动注册/停止注销/健康报告）；`make-runtime` 通过能力提供者解析 prompt/content/attachment/security/execution/tool/model gateway/agent manager，支持自定义 registry/manager/persistence-service 覆盖默认实现，并在 effective config 与 diagnostics 暴露 capability 与 agent-manager 状态。架构细节见 [architecture.md](./architecture.md) 与 ADR-0087。


### 编排与工作流核心拆分（M35）

- 编排层拆分为显式模块：`budget.lisp`（线程安全层级预算、超时/截止时间继承、祖先用量传播、扣费检查与快照）、`agent-registry.lisp`（版本化不可变 agent descriptor、能力/任务发现与数据往返）、`message.lisp`（类型化消息与有界历史发布/订阅 router、模式匹配与 handler 错误隔离）、`handoff.lisp`（委托深度上下文、handoff 状态机与持久化投影）、`scheduler.lisp`（FIFO/优先级就绪任务调度、有界并发与任务图执行）、`supervisor.lisp`（持久化子任务/深度限制/预算/取消传播与恢复）、`coordinator.lisp`（任务、descriptor、handoff、调度器、supervisor、预算与消息协调，及任务/根取消传播）、`projection.lisp`（持久化投影），以及聚焦的 `product-*-tools.lisp` 模块（`product-tools.lisp` 缩减为组合注册/动作辅助函数）。
- 新增版本化工作流活动图：`<workflow-activity>` 支持 `:agent`/`:handler`/`:timer`/`:signal`/`:approval`、DAG 依赖、分支条件、输出解析器、重试/延迟/重试谓词、超时、补偿、技能与 turn 上限；`<workflow-version>` 校验重复/缺失依赖/环、计算内容 hash，并提供多版本注册表、`workflow-version-pin` 与不可变版本 pinning。
- 新增 RFC-0005 协作层模块：`result-aggregation.lisp`（`<agent-result>` 校验/序列化、聚合器与冲突解决）、`blackboard.lisp`（不可变版本化共享 artifact、乐观并发、访问策略、provenance/trust level、快照、`:blackboard` 事件投影/恢复）、`selection.lisp`（Security Manager 策略评估、`<coordination-budget-feedback>`、预算扣费与结果 usage 元数据反馈）、`coordination-run.lisp`（`:coordination-run` 计划/派发/完成事件、投影、恢复与崩溃中断识别）、`coordination-strategy.lisp` + `coordination-strategies.lisp`（统一策略泛型阶段、顺序/并行/层级/supervisor-worker/debate-review/blackboard/dynamic 内置策略和可审计动态调整）、`group.lisp`（static/dynamic/hierarchical/peer agent group、成员策略、生命周期、注册表、`:agent-group` 快照审计与投影/恢复）。协作执行器/动态规划器/reviewer/人工审批回调均为受信任进程内 Lisp callable；group/blackboard/策略运行是进程内对象，快照按需通过 session log/handle 扩展事件持久化，支持序列化往返和恢复后继续追加事件；分布式/多进程共享仍暂缓。
- `run-workflow-version` 支持跳过分支传播（或 `run-after-skip-p`）、有界并行波次、重试/超时、结构化输出、失败/取消/审批拒绝/预算超限时按完成逆序执行补偿、预算检查与取消；`:workflow-version` 扩展事件持久化 run/activity/retry/waiting/approval/signal/compensation 生命周期；`project-workflow-version-runs`/`project-workflow-version-run` 重建状态；`workflow-version-decide`/`workflow-version-signal` 提供持久化审批/信号；`resume-workflow-version` 从等待/失败/取消状态恢复并强制 version/content-hash 一致（不匹配触发 `workflow-version-mismatch`）。既有顺序 `<workflow>` API 与行为保持不变。架构细节见 [architecture.md](./architecture.md) 与 ADR-0088。

### 8.1 端到端验收与性能/稳定性基线

- **离线端到端验收**：`./scripts/check-acceptance.sh` 运行 `:lisp-harness.acceptance`，通过真实 `scripts/lisp-harness` 子进程、本地 HTTP OpenAI-compatible 模拟 provider（真实 curl/SSE）、内置 `write`/`read` 工具、文件会话持久化/恢复/导出/投影、交互式审批/`bash` 沙箱、MCP stdio profile 接线，以及真实 OTLP HTTP traces/metrics 导出，验证完整用户链路。无需外部 API key 或网络；真实模型/行情验收的检查清单见 [acceptance.md](./acceptance.md)。
- **性能/稳定性基线**：`./scripts/bench.sh`（可选 `TURNS` 和 `ITERATIONS`，默认 40 和 2）除合成会话 projection/search/fixture 外，还执行 agent loop（真实内置工具执行）、runtime 组装/幂等关闭、文件会话持久化/重开、OTLP trace/metric 推导等 10 轮工作负载。门禁只断言确定性 digest 与结构不变量（不比较实际耗时），避免机器速度导致的 flaky；测量方法与当前机器基线见 [performance.md](./performance.md)。
- **用户验收清单**：普通用户可先按 [acceptance.md](./acceptance.md) 的 manual checklist 验证 CLI/profile/provider、量化分析提示词、会话生命周期、MCP/LSP、交互审批、远程 loopback 控制与 OTLP 导出。

### 8.2 可选 Live 验收模板（真实 DeepSeek/OpenAI + 用户行情 MCP）

普通离线验收使用模拟 provider/MCP，不产生费用。若要用真实模型和用户自己的行情 MCP 做小规模 live 验收：

- **模板文件**：`profiles/live-acceptance-deepseek.sexp.example`（`DEEPSEEK_API_KEY`）和 `profiles/live-acceptance-openai.sexp.example`（`OPENAI_API_KEY`，OpenAI-compatible 网关可改 `:base-url`/`:model`）。复制到私有位置后替换 `/path/to/...` 占位符和行情 MCP 的 `:command`/`:arguments`；` :allow-tools` 只保留只读行情工具。**不要把 API key 或行情密钥写进 profile**：provider 通过环境变量读取凭据；MCP 如需密钥，请使用从系统环境/钥匙串取值的本地 wrapper 命令。
- **显式 opt-in 与 skip 条件**：只有同时提供 `LISP_HARNESS_LIVE_E2E=1`、`LISP_HARNESS_LIVE_PROVIDER=deepseek|openai`、对应 provider 的 key 环境变量、以及 `LISP_HARNESS_LIVE_PROFILE` 或 `--profile` 才会真正发起请求。缺少任一 gate 时脚本打印清晰的 `SKIP:` 并以 0 退出，不产生网络调用。opt-in 后如果 profile 不存在、占位符未替换、provider kind 不匹配、credential 不可用、没有 `:session-directory`，或缺少 `:mcp-servers` 且要求 MCP 验收，则在任何模型调用前以退出码 1 报错。
- **token/费用提示与上限**：脚本在任何真实调用前打印显著的 `WARNING: LIVE ACCEPTANCE — POSSIBLE API CHARGES`，列出 profile/provider/model/MCP/会话目录、`--max-turns`（默认 4）和 profile 的 `:DEFAULT-MAX-TOKENS`（模板为 512）。默认 prompt 约为 338 字符，要求简洁回答；实际 token 用量和费用仍取决于 provider 定价以及行情 MCP 返回的 tool schema/结果。`--dry-run` 只做 preflight 和费用提示，不调用网络。`LISP_HARNESS_LIVE_MODEL`、`LISP_HARNESS_LIVE_PROMPT`、`LISP_HARNESS_LIVE_MAX_TURNS`、`LISP_HARNESS_LIVE_REQUIRE_MCP`（默认 1，要求至少一次成功 `MCP__*` 工具结果；设为 0 或 `--skip-mcp-check` 可仅测 provider）、`LISP_HARNESS_LIVE_OUTPUT_DIR` 可选。
- **可选 token 费用估算（用户配置价格）**：可额外传入 `--price-input-per-million N`、`--price-output-per-million N`、`--price-currency NAME`（默认 `USD`），或对应环境变量 `LISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION`、`LISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION`、`LISP_HARNESS_LIVE_PRICE_CURRENCY`。两个价格必须同时提供或同时省略，价格为非负小数；非法或不完整价格会在调用模型前报错。价格会显示在调用前的 `Token pricing:` 警告行和 dry-run 输出中；真实运行后会按会话累计的 prompt/completion token 计算 `ESTIMATED_INPUT_COST`、`ESTIMATED_OUTPUT_COST`、`ESTIMATED_COST`，并打印 `COST_ESTIMATE_NOTE=user-configured prices; not a provider invoice`（若有成功响应未返回 usage，还会打印 `COST_ESTIMATE_WARNING`）。未配置价格时输出 `ESTIMATED_COST=unavailable`，不会伪造费用。该估算只在本地按用户输入价格计算，不查询 provider 账单，也不是实际发票金额，请以 provider 定价页/账单为准。
- **运行示例**：

```sh
cp profiles/live-acceptance-deepseek.sexp.example ~/live-acceptance.sexp
# 编辑 workspace/session/MCP 路径（不要写入任何密钥）

export DEEPSEEK_API_KEY="..."
export LISP_HARNESS_LIVE_E2E=1
export LISP_HARNESS_LIVE_PROVIDER=deepseek
export LISP_HARNESS_LIVE_PROFILE="$HOME/live-acceptance.sexp"

./scripts/check-live-acceptance.sh --dry-run   # 只校验 + 显示费用提示
# 按你当前的 provider 定价填写下列价格；确认费用后再真实调用
LISP_HARNESS_LIVE_OUTPUT_DIR="$HOME/live-acceptance-results" \
  ./scripts/check-live-acceptance.sh \
  --price-input-per-million 0.27 --price-output-per-million 1.10 --price-currency USD
```

- **验证结果**：成功时输出 `VERIFY_OK=1`、MCP 调用/成功次数与工具名、`FINAL_RESPONSE_TOTAL_TOKENS`（`run.finished` 中最后一次模型响应的 token 数）、会话累计 token 统计（`PROMPT_TOKENS`、`COMPLETION_TOKENS`、`TOTAL_TOKENS`、`RESPONSES_WITH_USAGE`、`RESPONSES_WITHOUT_USAGE`）、价格与费用估算字段（或 `PRICE_*_PER_MILLION=unset`、`ESTIMATED_COST=unavailable`）、最终回答和 `LIVE_ACCEPTANCE_PASSED=1`；会话保留在 profile 的 session 目录，设置 `LISP_HARNESS_LIVE_OUTPUT_DIR` 时额外保存 NDJSON 事件和 Markdown transcript。该脚本不在 `./scripts/check.sh` 中运行；确定性测试套件 `:lisp-harness.live-acceptance`（95 checks）覆盖 skip gate、费用提示/dry-run、模板 preflight、provider mismatch、价格校验/估算、无价格时 unavailable 行为，以及本地 mock provider+MCP 的完整编排，不会调用外部网络。

### 8.3 可选行情 MCP 适配示例与健康检查（不需要 LLM API Key）

普通用户可以不调用模型，只验证自己配置的真实行情 MCP 服务：

- **模板与 wrapper 示例**：
  - `profiles/market-mcp.sexp.example`：最小安全 profile，包含 `:mcp-servers` 的 `market-data` stdio 配置、只读 `:allow-tools` 和 `:deny-tools`；复制到私有位置后替换 `/path/to/...` 占位符和 `:command`。
  - `examples/market-data-mcp/market-data-mcp-wrapper.sh.example`：本地 wrapper 示例。复制到版本控制外（例如 `~/.local/bin/market-data-mcp-wrapper`），`chmod +x`，通过环境变量 `LISP_HARNESS_MARKET_MCP_COMMAND` 指定你安装的真实行情 MCP server 可执行文件；可选从进程环境 `MARKET_DATA_API_KEY` 或 macOS Keychain 读取凭据（按你的 MCP server 文档调整变量名/keychain service）。**不要把任何 API key 写入 profile 或 wrapper 文件**。
- **健康检查命令**：`./scripts/check-market-mcp.sh --profile ~/.config/lisp-harness/market-mcp.sexp` 只启动 profile 中配置的 MCP server，验证初始化状态并打印 `MCP_SERVER_ID`、`MCP_STATUS`、`MCP_READY`、`MCP_DISCOVERED_TOOLS`、`MCP_FILTERED_TOOLS`、`MCP_TOOLS`、`MCP_TOOL_COUNT`、`MCP_LAST_ERROR` 等字段；不会调用任何 LLM provider，也不需要 provider API key。
- **可选单次只读工具探测**：默认不执行任何 MCP 工具；传入 `--call-tool NAME` 时才通过现有权限/审批/沙箱/审计/输出容量管线执行一次工具调用：

```sh
./scripts/check-market-mcp.sh \
  --profile ~/.config/lisp-harness/market-mcp.sexp \
  --server market-data --call-tool quote --arguments '{"symbol":"AAPL"}'
```

  输出包含 `TOOL_CALL_ID`、`TOOL_CALL_OK`、`TOOL_RESULT_LENGTH` 和截断到 500 字符单行的 `TOOL_RESULT_PREVIEW`，失败时输出 `TOOL_CALL_ERROR`；最终 `MARKET_MCP_HEALTH_OK=true|false`。退出码 0 表示所选 server ready 且有可用工具（如调用工具则调用成功），1 表示不健康或配置/profile 失败，2 表示用法错误。`--profile`/`--server`/`--call-tool`/`--arguments` 也可分别用 `LISP_HARNESS_MARKET_MCP_PROFILE`/`LISP_HARNESS_MARKET_MCP_SERVER`/`LISP_HARNESS_MARKET_MCP_TOOL`/`LISP_HARNESS_MARKET_MCP_TOOL_ARGUMENTS` 提供。若 profile 使用 `:approval-policy :never`，写工具会 fail-closed；只读工具需要 `:auto-approve-read-only-p t`（或相应审批配置）。在真实 live 验收前建议先跑该健康检查，以免把 MCP 配置问题误判为模型问题。
- **离线测试**：确定性套件 `:lisp-harness.market-mcp`（88 checks）覆盖命令用法/校验、healthy server 的 allow/deny 过滤、受控只读工具调用、被拒绝/非法工具调用、degraded server 诊断、环境变量默认值，以及示例 profile/wrapper 的语法与行为；不会访问外部行情网络。

## 9. 已知限制与注意事项

1. **内置工具已可用但仍有边界**：`read`/`write`/`edit`/`apply_patch`/`glob`/`grep`/`read_image`、`bash`、`web_fetch`/`web_search`、`ask_user_question`、`read_artifact` 已随 runtime 默认注册；但 `glob`/`grep` 跳过 symlink，`grep` 正则仅支持小型子集，shell 为一次性 `/bin/sh -c`（无持久 PTY/job control，不限制 shell 内部再启动的子命令，仅靠沙箱/权限），curl web 响应下载后再按字节上限截断，内置搜索仅支持 Tavily（环境变量凭据）或注入函数；`bash` 默认高风险需审批，终端交互下会提示审批，非交互运行自动拒绝。
2. **MCP/LSP 现可通过 profile 配置自动启动**，但 MCP/LSP manager 是每个 CLI 进程独立启动并在退出时关闭；MCP 资源/工具/prompt/订阅工具会受 allow/deny 与全局 enabled/disabled 过滤。M25.4 已提供 MCP prompt templates、elicitation、资源订阅、sampling、OAuth/bearer 授权、roots 和 LSP 文档同步/编辑能力（边界见第 9、18 条）。
3. **Provider 范围**：仅实现 DeepSeek Messages 与 OpenAI-compatible chat completions；HTTP 依赖外部 `curl`，无原生 TLS/HTTP 栈；底层 model gateway 支持可配置重试/超时，agent loop 默认仍按步边界进行单次模型调用重试；M25.2 已支持用户侧图片/文件请求块（DeepSeek 使用 base64/URL source，OpenAI-compatible 使用 data URI/文件 part 或文本占位符；无内联数据的 OpenAI 文件块降级为文本），仍不支持 DeepSeek reasoning block 回放。
4. **Profile 安全限制**：禁止 raw secret、只读安全 S-expression；插件加载仍会通过 ASDF 执行受信任的 Lisp 代码；没有通用设置文件/环境变量覆盖解析器或配置迁移。
5. **会话并发限制**：文件 backend 有 generation/journal/校验和/恢复，但 writer 所有权仅限单 Lisp 进程内，没有跨进程文件锁、压缩或 SQLite/FTS；搜索是线性扫描、无索引、不支持跨会话搜索。
6. **控制协议限制**：事件、运行、审批、问题状态在 host 进程内存中，host 重启后不恢复；事件环溢出需要 snapshot/resync；本地 token 认证，无 TLS/多用户授权；TCP 仅 loopback；Emacs buffer 无实时推送。
7. **工具与沙箱限制**：in-process handler 拥有宿主 Lisp 权限，边界辅助函数需显式使用；OS 沙箱只包裹子进程且为 best-effort（macOS seatbelt/Linux bwrap/Landlock，Windows 后端不可用则 fail-closed）；无 CPU/内存/fd 资源限制；超时/取消为协作式。
8. **编排限制**：旧的单工厂 `<workflow>` 顺序执行；M35 已提供版本化 DAG 工作流（分支、受限并行波次、重试/超时、定时器/信号/审批、补偿与持久化恢复），并实现 RFC-0005 agent group、统一协作策略（含 debate/review、blackboard/dynamic）、结果聚合与冲突解决、Security Manager/预算反馈感知的 agent 选择；执行后端账本用量可通过结果元数据或显式同步进入选择反馈/根预算；group/blackboard/协作运行可通过 session 扩展事件持久化投影、恢复并识别崩溃中断，但仍为进程内对象，没有分布式/多进程共享 blackboard、跨进程调度或远程共享账本；approval hook 与协作回调同步执行；计划/goal 为同会话建议性状态；job 调度为内存态、由调用方 tick 执行，重启不自动恢复；skills 是 `skill.sexp` 属性列表，不支持 Markdown front-matter/参数 schema。
9. **MCP/LSP 限制**：MCP 的 HTTP 服务端发起回调（elicitation/sampling/roots）不支持并 fail-closed；通知只在处理响应或显式 ping-poll 时捕获（无后台推送）；OAuth 仅支持配置的 token endpoint + 环境变量密钥（无浏览器 authorization-code/PKCE、metadata discovery 或持久 token 存储）；sampling 需显式处理器/provider 且仅文本；elicitation 仅扁平基础 schema 且无 question hook/处理器时 decline。LSP 仍仅 stdio/UTF-16，不实现 push 诊断/completion 或 workspace 文件 create/rename/delete 操作；服务端 `workspace/applyEdit` 需要显式授权 handler；高 risk apply 工具 handler 校验失败表现为 `tool-outcome-unknown`。
10. **观测/发布限制**：OTLP 仅同步 HTTP JSON（日志/traces/metrics，无 protobuf/gRPC/重试队列；session-log traces/metrics 为会话事件确定性推导；M31 的 collector span/metric/log 通过可选 `<otlp-telemetry-exporter>` 同步导出，collector 缓冲有界且 flush 不清空）；覆盖率是 `sb-cover` 聚合行覆盖率；可复现归档优先依赖 GNU tar（`bsdtar` 为尽力回退）；独立可执行文件平台相关且未签名；已提供 `.github/workflows/check.yml` 镜像 `scripts/check.sh`（需联网安装 Quicklisp/FiveAM，尚未在托管 runner 验证）。
11. **产品化验收与基准限制**：默认验收套件是离线确定性检查，使用本地模拟 HTTP provider/MCP server，不调用真实 LLM 或行情服务；真实量化分析的数据正确性取决于用户配置的 MCP/搜索工具与凭据，仓库不内置行情源或浏览器引擎。`scripts/check-live-acceptance.sh` 提供显式 opt-in（`LISP_HARNESS_LIVE_E2E=1`）的真实 provider + 用户行情 MCP 模板，会打印 token/费用警告且缺少 gate 时 skip；`scripts/check-market-mcp.sh` 只做本地 MCP 健康检查和可选单次受控工具探测，启动的 MCP server 可能自行访问网络/消耗配额，仓库不捆绑真实行情服务或 vendor API 适配实现，wrapper 示例需用户自行安装并配置真实 MCP server；模板的 `:DEFAULT-MAX-TOKENS 512` 和 `--max-turns 4` 只是成本上限，不等于实际账单；可选的价格参数只按用户输入价格和会话 token 在本地估算费用，不查询账单、不保证与实际发票一致；MCP 凭据不能写入 profile，需要用户自己的环境/钥匙串 wrapper。`scripts/bench.sh` 只记录 informational 耗时并断言 digest/结构不变量，没有历史基线数据库、内存/分配基准或延迟 SLO；Benchmark 的 agent loop 使用进程内 fake provider，测量的是 harness 开销而不是网络/provider 延迟。
12. **M22 自动化/附件限制**：`--json` 仅为 stdout 单行 NDJSON 输出（不是双向协议），流式 chunk 仍取决于 streaming 开关；`--attach`/`@path` 仍只支持有界 UTF-8 文本（多模态图片/二进制由 M25.2 的 `--image`/`--file` 提供），`@path` 按空白分词，附件相对路径按 workspace directory 解析（绝对路径可用且必须位于允许根目录内），不做 PDF 文本抽取或 Markdown 链接解析；`--compact` 仅作用于 `run`/`chat` 首条消息前（`context` 命令不支持压缩）；活动 agent 持有会话写句柄时 `sessions update` 会因写锁失败；`reasoning_effort` 仅 OpenAI-compatible 适配器支持；TUI 的 `@` 补全是辅助 API，尚未接入 raw-mode 按键补全。
13. **M19–M21 运行时/交互限制**：runtime 内多个 Agent 共享同一 tool executor/registry、approval hook 和 question hook；`:enabled-tools`/`:disabled-tools` 过滤所有已安装的内置/MCP/LSP 工具（内置工具名为 `READ`、`WRITE`、`EDIT`、`APPLY_PATCH`、`GLOB`、`GREP`、`BASH`、`WEB_FETCH`、`WEB_SEARCH`、`ASK_USER_QUESTION`、`READ_ARTIFACT`），懒加载 MCP 工具请在 server 配置中使用 `:allow-tools`/`:deny-tools`。runtime 默认工作区为当前目录，profile 可显式指定；默认 `:allow-network-p nil` 会阻止 web 出站，需要 profile 显式开启。M21 的 TUI 是文本外壳：全屏 ANSI 重绘但输入按行读取，无 raw-mode 方向键历史/编辑；历史与 slash 补全辅助 API 可用但不驱动实时按键；Ctrl-C 取消为 SBCL 特定且协作式；非交互问题自动回答占位文本；实时事件仍是有界内存游标轮询，落后需 snapshot resync；终端渲染为纯文本，不支持 markdown/图片。
14. **M23 编排限制**：编排工具默认注册且多数为 medium risk，但本身不触发额外审批（底层文件/shell/web 工具仍走各自权限/审批/沙箱）；M23 单工厂 workflow 顺序执行，M35 另有版本化 DAG 工作流支持分支/并行/补偿等，但 `workflow.sexp` 描述文件仍不能携带自定义 Lisp output parser（需 `runtime-register-workflow` 或版本化工作流 API 程序化注册）；descriptor/CLI 运行需显式 provider/model（工具/CLI 从当前 agent/profile 继承）；job schedule 为内存态、需 `job_run_due` 或调用方 tick，重启不恢复；plan 模式/goal 为同会话建议性状态；subagent 子会话默认内存 backend，需 `:subagent-session-directory` 才落盘；团队/角色协作支持 parent-child subagent + task DAG + M35 进程内 message router/coordinator + agent group/协作策略/版本化 blackboard + 父会话事件，但没有分布式 broker 或持久化共享 blackboard；skill catalog 为空时不会注入提示。
15. **M24 Profile/插件限制**：本地插件仓库为复制/清单模式，无包管理器、marketplace、下载签名校验或自动 watched reload；`plugin why/doctor` 的 ASDF/factory 检查依赖当前 Lisp image 已加载的系统和包；事务性 reload/restart 不能撤销任意插件副作用；profile 仅 `:context`/`:web` 深度合并，其余键覆盖，patch 不允许控制键；MCP/LSP reload 会整体重建 manager，未实现旧 prompt instruction section 退役；`--patch` 的相对路径相对 cwd，profile 内 `:extends`/`:patches` 相对 profile 文件目录；CI workflow 依赖网络 Quicklisp 且未在本次本地会话用托管 runner 实际运行。
16. **M25.1 外部协议限制**：`serve acp`/`serve sdk` 仅为本地 stdio 适配器并信任启动进程边界（内部使用 host token 调控制协议）；可选 Web Remote API（HTTP/WebSocket/SSE）尚未实现。ACP 仅支持文本 prompt 和工具审批权限桥：拒绝非空 `mcpServers`（MCP 走 profile/runtime 配置），不映射交互问题（自动返回不支持提示），`session/new` 的 `cwd` 仅记录不改变 profile workspace；不支持图片/resource link 内容块。SDK 端点无 HTTP/TLS 与额外外部鉴权。ACP prompt 在 SBCL 下使用线程异步执行并串行化 stdout 写入；非线程实现退化为同步。
17. **M25.2 多模态附件限制**：附件是有界本地 base64/文件载荷：默认 8 文件/2 MiB 图片/1 MiB 文件/4 MiB 总量（profile 可配），图片仅嗅探 PNG/JPEG/GIF/WebP（不支持 SVG/OCR/视觉分析），除 `attachment-store-clear` 外无淘汰机制；附件字节还会以 base64 `:data` 写入内容块与 session snapshot（约 4/3 膨胀并与文件 store 重复）；`read_image` 返回元数据/locator 而非模型可见 image block；CLI `--image`/`--file` 作用于 `run` 或 `chat` 的下一条 prompt（`--attach` 仍为纯文本且限制不变），chat 中途没有单独添加图片的 slash 命令；ACP prompt 仍仅支持文本；控制协议 `:agent/prompt :content-blocks` 的内联 base64 受 wire 字符串长度上限约束。
18. **M25.3 高级执行限制**：terminal 工具捕获的是文本流（无完整终端仿真/屏幕模型/光标控制），session 在单个 runtime 内按 id 共享，PTY 仅支持 SBCL/POSIX（否则 pipe，需要 POSIX shell），等待/关闭为有界 sleep + 协作取消；`run_code` 只执行配置的外部语言可执行文件（默认发现依赖宿主是否存在 shell/SBCL/Python/Node），临时脚本位于 workspace 并在结束时清理，使用干净 `LANG=C` 环境，不提供回调 harness 工具的 live bridge（防止绕过审批）；browser/computer-use adapter 默认 disabled/fail-closed，仓库不捆绑浏览器引擎或真实桌面输入/显示驱动，需通过程序化注入可信 adapter，且 adapter 内部行为在沙箱之外；worktree 要求存在 `.git`，仅管理 workspace 相对目录下的当前 runtime 创建项（runtime 重启不恢复列表），enter/exit 不迁移 git hooks/config 或重载 workspace instructions，create/remove 需要高风险审批和 git 权限；高 risk side-effect 工具在 handler 内部校验失败时统一表现为 `tool-outcome-unknown`（cause 为具体 builtin 错误），权限/审批/沙箱拒绝/超时/取消保留各自条件。
19. **M25.4 高级 MCP/LSP 限制**：MCP elicitation/sampling/roots 服务端请求仅 stdio 同步处理，HTTP 回调 fail-closed；MCP 通知无后台 reader 推送，只能在读取响应或 `poll_notifications`（带 timeout 时发送 ping）时获取，且队列上限 100；MCP sampling 默认 disabled，仅在显式配置处理器/provider 后声明，文本内容上限/64 消息/64 KiB systemPrompt，maxTokens 受限于 `:sampling-max-tokens`（最大 32768）；elicitation 仅支持扁平基础类型属性（最多 32）且需 question hook/处理器才能 accept；MCP roots 需显式配置/更新；OAuth bearer/OAuth 令牌只来自环境变量或注入凭据处理器，令牌仅进程内存缓存、不落盘，不提供交互式授权码/PKCE、动态客户端注册或受保护资源元数据发现，HTTP 401 仅自动重试一次。LSP 文档同步/编辑仅支持 UTF-16 位置与 stdio，apply 工具需审批及读写根目录，版本不匹配/重叠编辑/越界/超过 4 MiB/文件 create/rename/delete 均拒绝；服务端 `workspace/applyEdit` 默认拒绝，仅 authorized code-action command 路径可按授权应用；push 诊断/completion/非 stdio 传输未实现；高 risk side-effect apply 工具在 handler 内部校验失败时表现为 `tool-outcome-unknown`（cause 为 `lsp-edit-error`/`lsp-capability-error` 等），权限/审批/沙箱/超时/取消保留原条件。
20. **M25.5 生态扩展限制**：模型路由按顺序执行且不允许嵌套（目标不能是另一 routing provider、不能自引用）；`:requires` 依赖 advisory 能力目录，目录缺少目标模型条目时判定为不合格（fail closed），不会自动探测真实模型能力；流式回退只覆盖建流阶段，已建立流的中途失败原样传播；路由尝试记录与回退诊断仅在内存，不持久化。远程控制客户端为单用户 loopback 行协议（`127.0.0.1`/`localhost`），无 TLS/多用户授权/连接池；`serve socket` 仅绑定 loopback，跨主机请用 SSH/本地端口转发；`--params-file` 仅接受安全 S-expression 属性列表。OTLP traces/metrics 由会话事件确定性推导：trace/span id 为合成值而非实时追踪，span 仅覆盖 turn 与 model/tool step（无逐 tool-call span 或 W3C trace context 传播），metrics 为对整段事件列表的累计 sum；导出为同步 JSON over HTTP，无 protobuf/gRPC、异步队列/重试、跨会话批量；traces/metrics 请求不按 `--max-records` 分批。

21. **M32 执行后端与安全管理器限制**：Security Manager 策略是进程内同步 Lisp 回调，无持久化策略存储、远程策略服务或决策密码学来源证明（请求/决策由受信任代码构造）；内置 backend 为进程内 function adapter 加本地子进程 backend，容器/远程 worker/真实浏览器引擎 backend 仍是未来实现；obligations 只在已实现处强制执行（process timeout/max-output），其余记录在决策中由调用方/后端自行遵守；现有 OS 沙箱、权限根目录与审批流程仍是独立防御层，Security Manager 拒绝是额外的 fail-closed 关卡而非替代；未提供 runtime service 时会创建临时本地进程服务。

22. **M33 持久化/恢复/租约限制**：内存 outbox/inbox/幂等/对账/runtime lease 仅进程内有效；文件存储覆盖状态仓库、检查点和 definition snapshot，不覆盖 lease/outbox；session event adapter 仍以 session 文件/内存日志持久化 `:persistence-event` 扩展事件，未提供跨进程文件锁或分布式事务；lease fencing 是 runtime 内协作式，假设节点时钟大致同步；checkpoint 恢复的是调用方传入的 payload plist/引用，不是完整 runtime/OS 镜像；恢复管理器的扫描/结果不会自动推进 task/workflow/approval 状态；对不确定外部副作用只记录并按策略标记 reconcile/retry，不会自动重放；SQLite/PostgreSQL 后端目前只有设计计划（`docs/persistence-backends.md`），没有默认数据库依赖或已实现 SQL backend。


23. **M34 智能体运行时与插件生命周期限制**：agent instance/run、registry、中间件链、调度器与 capability registry 默认是进程内状态（仅通过 manager 持久化服务显式落盘 definition snapshot、状态记录、运行事件与检查点）；参考 scheduler 为同步执行，中间件在进程内按序运行；暂停只在 agent loop 的 turn 边界协作式生效，checkpoint 保存消息/turn 与 definition snapshot，不是完整 Lisp/OS 镜像，恢复不会自动重放未决外部副作用；definition snapshot/hash 只校验规范化数据内容，不是密码学签名，也不沙箱化任意 Lisp 定义；插件 bundle/兼容性检查基于 manifest/ASDF 元数据，不提供远程仓库/签名校验，迁移回调是受信任的进程内 Lisp 代码；capability 提供者是进程内版本兼容注册表，没有远程发现、跨进程注册表或分布式调度。


24. **M35 编排/工作流限制**：编排 runtime 注册表、历史、消息 router、活跃调度工作线程、agent group/blackboard/协作运行及内存任务/事件状态默认是进程内状态（持久化依赖调用方提供的 session log/handle 扩展事件：`:agent-group`/`:blackboard`/`:coordination-run`，可在序列化往返后投影/恢复，未 finalized 的协作运行恢复为 `:interrupted`/`:recoverable-p`），没有分布式调度、编排级跨进程 lease、多进程共享 blackboard 或外部消息 broker；agent 选择会评估 Security Manager 策略并消费结果 usage 元数据或显式同步的执行后端账本反馈，但不会直接访问远程/shared 账本；并行调度/工作流波次/并行 proposals 在平台支持线程时使用进程内线程，否则顺序执行，结果按定义/就绪顺序收集，但并行回调的完成/事件顺序不做全局同步；预算只统计显式扣除的编排资源（`:turns`/`:tool-calls`/`:tokens`），不是实际 provider token 账单；workflow version/activity hash 覆盖规范化结构定义及 callable 是否存在，不覆盖函数体；补偿、条件、handler、重试谓词、审批 hook、agent executor、动态规划器、reviewer 与人工审批回调均为受信任进程内 Lisp 回调；handoff/supervisor 状态仅在提供 log/handle 时持久化，restore 时之前 running 的子任务会视为 cancelled，审批/信号事件采用 append-only 且以最新决策/载荷为准；结果聚合的 `:vote` 明确标记不适用于事实性结论，冲突默认以显式报告/错误呈现而非简单多数决定。

25. **早期产品范围与 RFC 核心缺口**：当前定位为会话级别的个人 Agent 平台，Session 是唯一持久化业务核心，Context 是独立运行时能力；跨会话记忆、长期项目管理、个人知识库未实现（计划由 RFC-0007 / M36 引入）。RFC-0001–RFC-0006 的核心路径已实现，但完整核查中列出的部分实现/暂缓项（逐请求 tool-choice、Anthropic/Gemini 适配器、外部插件协议/签名/市场、Security Manager/执行后端感知的高级 agent 选择与持久化/分布式协作、能力授予/委派/撤销、容器/远程 worker/GPU 后端、可选 SQLite/PostgreSQL 持久化）仍不可用。完整逐项状态见 [RFC-0001–RFC-0006 核心状态](rfc-0001-0006-core-status.md)。

## 10. 相关文档

- [README.md](../README.md)
- [RFC-0001–RFC-0006 核心状态核查](./rfc-0001-0006-core-status.md)
- [用户验收指南（E2E 清单与场景矩阵）](./acceptance.md)
- [性能与稳定性基线](./performance.md)
- [架构说明](./architecture.md)
- [持久化后端计划](./persistence-backends.md)
- [架构决策（ADR）](./architecture-decisions.md)
- [错误码与退出码](./error-codes.md)
- [可观测性](./observability.md)
- [发布说明](./release-notes.md)
- [路线图](./roadmap.md)
