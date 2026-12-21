# Lisp Harness 功能列表与使用指南

本文面向普通用户和首次接入的开发者，基于当前代码（`0.1.0`，M0–M19 已完成）整理可用功能、CLI/Emacs 用法、配置方式、Lisp API 入口和已知限制。

> 运行环境：SBCL（当前验证 2.6.11）、ASDF、`curl`。测试需要 Quicklisp + FiveAM；Emacs 接口可选。项目不修改全局 Emacs/SBCL 配置。

## 1. 快速开始

### 1.1 查看 CLI 帮助和版本

```sh
./scripts/lisp-harness help
./scripts/lisp-harness version
```

输出示例：`lisp-harness 0.1.0 (control protocol v1, release M19)`。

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
```

`chat` 中输入 `:quit`、`:exit` 或 `quit` 退出。OpenAI 兼容服务可用 `:kind :openai-compatible`，并设置 `:base-url`/`:endpoint`（默认凭据环境变量为 `OPENAI_API_KEY`）。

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
| 会话与回放 | 持久化 session backend（内存/文件）、事件日志 generation+journal、校验和、截断恢复、session handle、投影、查询、搜索、fixture 录制/回放/刷新、快照和 replay |
| 上下文治理 | Prompt section 注册表、工作区指令链、token 预算/计量、上下文压力、日志压缩/裁剪、溢出恢复、内容寻址 artifact、工具输出 spill 和持久化引用 |
| 编排 | Skill 分层目录和懒加载、任务 DAG、todo/plan 模式/goal、后台 job/schedule、顺序 workflow、workflow 结构化输出/取消/审批/恢复、同步/持久化/fork subagent、managed subagent provider、团队消息和取消 |
| 控制协议与 CLI | 版本化控制协议 v1、能力发现、游标事件流/重连/resync、session/agent 生命周期、异步运行、审批/问答往返、stdio/loopback TCP 传输、本地 token 认证、安全 headless profile、完整 CLI 命令和导出码 |
| Emacs | 只读检查 buffer、snapshot/events/approval buffer、审批提示、legacy SLY/SLIME 兼容命令、可注入 transport |
| 外部集成 | MCP stdio/HTTP 客户端与管理器（工具/资源/指令/过滤/懒加载）、LSP stdio 导航工具（定义/引用/文档符号/工作区符号/诊断），统一走权限/审批/审计/spill 管线 |
| 观测与运维 | session projection/search、结构化错误码参考、diagnostics report、OTLP/HTTP JSON 日志导出、版本/运行时元数据 |
| 质量与发布 | 确定性 replay/fault 套件、合成 benchmark、SBCL `sb-cover` 覆盖率门禁、可复现源码包、独立 SBCL 可执行文件、一键 `scripts/check.sh` |

## 3. CLI 使用指南

入口：`./scripts/lisp-harness [options] COMMAND ...`，独立可执行文件用法相同。

### 3.1 常用选项

| 选项 | 说明 |
| --- | --- |
| `--profile FILE` | 加载安全 S-expression profile |
| `--session-dir DIR` | 覆盖持久化 session 目录（file backend） |
| `--auth-token TOKEN` | 控制协议本地 token（也可用 `LISP_HARNESS_CONTROL_TOKEN`） |
| `--session ID` | `run`/`chat` 使用的会话 ID，缺省自动生成 |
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
| `--endpoint URL` | OTLP/HTTP 日志端点 |
| `--header K=V` | OTLP HTTP header，可重复 |
| `--max-records N` | 每次 OTLP 导出的最大事件数 |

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
lisp-harness --profile profile.sexp sessions create [ID] [--metadata k=v]
lisp-harness --profile profile.sexp sessions resume ID
lisp-harness --profile profile.sexp sessions query [--id ID] [--metadata k=v] [--limit N]
lisp-harness --profile profile.sexp sessions projection ID [--with-messages] [--with-trace]
lisp-harness --profile profile.sexp sessions search ID TEXT [--case-sensitive] [--limit N]
lisp-harness --profile profile.sexp sessions delete ID

# 配置/诊断
lisp-harness --profile profile.sexp config dump
lisp-harness --profile profile.sexp schema dump
lisp-harness --profile profile.sexp diagnostics
lisp-harness --profile profile.sexp diagnostics report

# 运行
lisp-harness --profile profile.sexp run [--session ID] PROMPT...
lisp-harness --profile profile.sexp chat [--session ID]

# 长期控制服务（stdio，需要 token）
lisp-harness --profile profile.sexp --auth-token "$TOKEN" serve

# 导出会话日志到 OTLP/HTTP（JSON）
lisp-harness --profile profile.sexp export otlp SESSION-ID \
  --endpoint http://127.0.0.1:4318/v1/logs \
  --header "Authorization=Bearer $TOKEN" \
  --max-records 100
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

## 4. Profile 配置参考（Profile v2）

Profile 是安全的 S-expression 属性列表（不会执行代码，拒绝未知/重复键；嵌套 `:context` 也会检查未知/重复键，禁止 raw provider secret）。

### 4.1 基础与会话键

`:id`、`:session-directory`、`:plugin-directory`、`:start-plugins`、`:providers`、`:provider-id`、`:model`、`:system-prompt`、`:max-turns`、`:auth-token`。

- `:providers` 是 provider 配置 plist 列表，支持 `:kind`（`:deepseek` 或 `:openai-compatible`）、`:id`、`:model`、`:base-url`、`:endpoint`、`:credential-env`/`:credential-name`、`:timeout`、`:headers`、`:app-name`/`:app-url`、`:auth-header-name`/`:auth-prefix`、`:default-max-tokens`、`:api-version`（DeepSeek）、`:include-stream-usage`（OpenAI-compatible）等。
- 不接受 raw API key；`credential-reference`/`credential-provider`/`transport`/`diagnostics` 对象需在 Lisp 中直接传构造器。
- 相对路径（会话/插件/工作区/指令/技能/MCP/LSP 路径）相对于 profile 文件所在目录解析。
- `:start-plugins t` 在 runtime 创建并安装 context keys 之后调用 `kernel-start`，插件可通过 runtime context keys 贡献工具。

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
| `:skill-directories` | `skill.sexp` 所在目录列表 |
| `:enabled-tools` / `:disabled-tools` | 运行时工具白名单/黑名单（名字不区分大小写） |
| `:context` | 上下文预算/压缩/spill/artifact 配置 plist |

`:context` 键：

`:context-window`（默认 8192）、`:output-reserve`（0）、`:pressure-threshold`（0.75）、`:critical-threshold`（0.9）、`:keep-recent-turns`（1）、`:keep-recent-events`（4）、`:prune-tool-results`（`t`）、`:keep-recent-tool-results`（2）、`:max-summary-chars`（4000）、`:spill-max-inline-bytes`（2048）、`:spill-preview-bytes`（256）、`:spill-enabled`（`t`）、`:artifact-directory`（`nil`；指定时用文件 artifact store，否则内存 store）。

### 4.3 MCP/LSP 配置示例

```lisp
(:id "quant-local"
 :session-directory "/tmp/lisp-harness-sessions/"
 :workspace-root "/Users/me/quant-workspace"
 :sandbox-mode :workspace-write
 :approval-policy :ask
 :instruction-files ("AGENTS.md")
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

MCP server 键：`:id`、`:transport`（`:stdio`/`:http`）、`:command`、`:arguments`、`:environment`（`((:KEY . "VALUE"))`）、`:working-directory`、`:url`、`:headers`（`(("Name" . "value"))`）、`:timeout`、`:allow-tools`（支持尾部 `*`）、`:deny-tools`、`:tool-loading-policy`（`:eager`/`:lazy`）、`:auto-approve-read-only-p`、`:require-approval-for-writes-p`。LSP server 键：`:id`、`:command`、`:arguments`、`:environment`、`:working-directory`、`:language-id`、`:workspace-roots`、`:timeout`。

安全性：`config dump`/诊断中的 effective config 只展示环境变量名和 header 名，不显示值；但 profile 中的字面环境/header 值仍可能包含敏感信息，请自行谨慎管理文件权限。MCP/LSP 启动失败会按 server 隔离记录到 diagnostics，不会中止其他 server。

## 5. 通过 Lisp API 使用

加载 ASDF 系统（从仓库加载 `.asd`）：

```lisp
(require :asdf)
(asdf:load-asd (truename "/Users/wyg/projects/lisp-harness/lisp-harness.asd"))
(asdf:load-system "lisp-harness/agent")
```

### 5.0 默认运行时装配 API

```lisp
(asdf:load-system "lisp-harness/runtime")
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

- `make-runtime` 创建并安装 prompt registry、工作区指令 loader、token 预算/压缩/spill 策略、artifact store、skill registry、工具 registry/executor（含 sandbox/approval policy）；自动启动配置的 MCP/LSP manager 并安装工具。
- `runtime-make-agent-factory` / `runtime-create-agent` 创建带上下文治理、工作区指令同步、`<context-governor>` 和 runtime 工具的 Agent；控制 host 的 `:agent-factory` 会收到 host 准备好的 `:event-log`/`:session-handle`/`:hooks`。
- Runtime context keys 可让插件贡献工具：`context-runtime`、`context-runtime-tool-registry`、`context-runtime-tool-executor`。
- `runtime-effective-config`/`runtime-diagnostics` 输出安全有效的配置和 MCP/LSP 状态；`runtime-close` 幂等关闭 manager。
- CLI `config dump`/`schema dump`/`diagnostics` 分别追加 `:runtime`、`:runtime-schema`、`:runtime`（report 为 `:runtime-assembly`）数据。

### 5.1 Provider 与补全

```lisp
(asdf:load-system "lisp-harness/providers")
(let ((context (lisp-harness.kernel:make-context)))
  (lisp-harness.providers:install-provider-from-config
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

### 5.3 会话持久化、回放与投影

```lisp
(asdf:load-system "lisp-harness/session")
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

可用的会话能力包括：`session-handle-append-event(s)`、`session-handle-flush`、`session-handle-checkpoint`、`session-handle-materialize`、`session-handle-read-events`、`session-handle-fork`、`session-handle-search`、`session-handle-projection`、`session-log-recover`、`session-log-model-messages`、`session-log-project-trace`、session fixtures 录制/回放。M9 文件 backend 使用不可变 generation + journal、校验和、torn-tail 恢复和 v1→v2 迁移。

### 5.4 Skill、任务、Workflow、Subagent

```lisp
(asdf:load-system "lisp-harness/orchestration")
```

- **Skills**：`make-skill`、`make-skill-registry`、`select-skill(s)`、`render-skill-prompt`、`load-skill-file`、`load-skill-registry`；M15 增加 `make-skill-layer`/`make-skill-catalog` 分层目录、作用域和懒加载 `:skill` 工具。`skill.sexp` 使用属性列表（如 `:id :name :description :instructions`/`:instructions-file :keywords :metadata`），并能发现目录中的 `skill.sexp`。
- **任务/计划**：`task-store-create`/`task-store-update`/`task-store-query`、`task-projection`、task 工具（`:task_create`、`:task_update`、`:task_query`）；`:todo_write`、plan mode、goal；job 管理器和 `:job_list`/`:job_status`/`:job_run`。
- **Workflow**：`make-workflow-step`、`make-workflow`、`make-workflow-registry`、`run-workflow`；步骤模板支持 `{{input}}`、`{{previous}}`、`{{step:ID}}`；可传入 `:event-log` 持久化运行，支持 `:cancellation-token`、`:approval-hook`、`:output-parser` 和 `resume-workflow`（按持久化投影从下一个未完成步骤恢复）。
- **Subagent**：`make-subagent`、`run-subagent`、`run-subagent-tasks`（独立子 context、turn/tool 预算、fork 历史）；M15 增加 managed subagent provider、异步句柄、消息/中断/等待/取消和持久化子会话。

### 5.5 插件

插件是 CLOS `<plugin>` 子类，通过 `plugin.sexp` 描述加载：

```lisp
(:id :example
 :system "lisp-harness/plugin-example"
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

### 5.6 MCP 与 LSP

```lisp
(asdf:load-system "lisp-harness/integrations")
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

- MCP：支持 stdio 和 Streamable HTTP（JSON/SSE）；`make-mcp-server-config` 可配置 allow/deny 过滤、`:tool-loading-policy :eager/:lazy`、只读自动审批/写入需审批；工具 id 形如 `MCP__<SERVER>__<TOOL>`；资源工具 `list_resources`/`read_resource`；服务端 instructions 可作为 prompt sections。
- LSP：`make-lsp-server-config`（绝对可执行文件、工作目录、`:workspace-roots`、语言 id、超时）+ `make-lsp-manager` + `lsp-manager-start :registry ... :executor ...`，安装五个只读工具：`:lsp_definition`、`:lsp_references`、`:lsp_document_symbols`、`:lsp_workspace_symbols`、`:lsp_diagnostics`。路径必须位于工作区内并经过权限检查。
- MCP/LSP 工具都是普通管线工具，经过权限/审批/guard/取消/审计，输出可被 M10 spill 成 artifact。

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
(asdf:load-system "lisp-harness/control")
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
./scripts/run-tests.sh         # FiveAM 测试
./scripts/check-emacs.sh       # Emacs byte-compile + ERT
./scripts/bench.sh             # 确定性合成 benchmark
./scripts/check-coverage.sh    # SBCL sb-cover LCOV 覆盖率（默认最低 40%）
./scripts/check-release.sh     # 可复现源码包 + 可执行文件 smoke
./scripts/build-release.sh     # 生成发布包、BUILD-MANIFEST.sexp 和 .sha256
./scripts/build-executable.sh  # 生成独立 SBCL 可执行文件
```

当前基线（M19 完成时）：`check.sh` 通过，零编译警告，4385 FiveAM checks（4383 pass，2 个 opt-in live provider skip，0 fail；M19 新增 `:lisp-harness.runtime.m19` 97 checks），6 个 Emacs ERT 测试，覆盖率 22822/35825 行（63.7%，阈值 40%），benchmark 与可复现 release smoke 通过。Benchmark 接受可选位置参数 `TURNS` 和 `ITERATIONS`（默认 40 和 2），例如 `./scripts/bench.sh 80 3`；输出 digest 用于确定性校验。

## 9. 已知限制与注意事项

1. **CLI 默认 Agent 仍没有内置文件/shell/web 工具**：M19 已将 runtime 装配、profile 配置的 MCP/LSP 工具、工作区指令和上下文治理接入 `run`/`chat`/`serve`，但 `read`/`write`/`edit`/`glob`/`grep`、`bash`、`web_search`/`web_fetch` 等内置工具属于 M20，目前尚未提供。
2. **MCP/LSP 现可通过 profile 配置自动启动**，但 MCP/LSP manager 是每个 CLI 进程独立启动并在退出时关闭；MCP 资源/工具会受 allow/deny 与全局 enabled/disabled 过滤。MCP 高级能力（prompt templates、elicitation、资源订阅、sampling、OAuth、roots）和 LSP 编辑能力仍不提供。
3. **Provider 范围**：仅实现 DeepSeek Messages 与 OpenAI-compatible chat completions；HTTP 依赖外部 `curl`，无原生 TLS/HTTP 栈；请求为单次尝试，重试发生在 agent 步边界；不支持用户侧图片/文件请求块和 DeepSeek reasoning block 回放。
4. **Profile 安全限制**：禁止 raw secret、只读安全 S-expression；插件加载仍会通过 ASDF 执行受信任的 Lisp 代码；没有通用设置文件/环境变量覆盖解析器或配置迁移。
5. **会话并发限制**：文件 backend 有 generation/journal/校验和/恢复，但 writer 所有权仅限单 Lisp 进程内，没有跨进程文件锁、压缩或 SQLite/FTS；搜索是线性扫描、无索引、不支持跨会话搜索。
6. **控制协议限制**：事件、运行、审批、问题状态在 host 进程内存中，host 重启后不恢复；事件环溢出需要 snapshot/resync；本地 token 认证，无 TLS/多用户授权；TCP 仅 loopback；Emacs buffer 无实时推送。
7. **工具与沙箱限制**：in-process handler 拥有宿主 Lisp 权限，边界辅助函数需显式使用；OS 沙箱只包裹子进程且为 best-effort（macOS seatbelt/Linux bwrap/Landlock，Windows 后端不可用则 fail-closed）；无 CPU/内存/fd 资源限制；超时/取消为协作式。
8. **编排限制**：Workflow 顺序执行、不分支/不并行；approval hook 同步；计划/goal 为同会话建议性状态；job 调度为内存态、由调用方 tick 执行，重启不自动恢复；skills 是 `skill.sexp` 属性列表，不支持 Markdown front-matter/参数 schema。
9. **MCP/LSP 限制**：MCP 不实现 prompt templates、elicitation、资源订阅、sampling、OAuth、MCP roots；LSP 仅 stdio 且只读导航/拉取诊断，不实现 didOpen/didChange、rename/completion/formatting/code action 或 push 诊断。
10. **观测/发布限制**：OTLP 仅同步 HTTP JSON 日志（无 trace spans/metrics/protobuf/gRPC/重试队列）；覆盖率是 `sb-cover` 聚合行覆盖率；可复现归档优先依赖 GNU tar（`bsdtar` 为尽力回退）；独立可执行文件平台相关且未签名；无 CI workflow 文件，门禁由 `scripts/check.sh` 提供。

## 10. 相关文档

- [README.md](../README.md)
- [架构说明](./architecture.md)
- [架构决策（ADR）](./architecture-decisions.md)
- [错误码与退出码](./error-codes.md)
- [可观测性](./observability.md)
- [发布说明](./release-notes.md)
- [路线图](./roadmap.md)
11. **M19 运行时限制**：runtime 内多个 Agent 共享同一 tool executor/registry 及 approval hook；CLI 目前仍只输出最终回答，没有流式 token/工具进度、交互式审批、Ctrl-C 取消、slash commands 或权限 preset（M21）。`:enabled-tools`/`:disabled-tools` 主要过滤初始安装工具，懒加载 MCP 工具请在 server 配置中使用 `:allow-tools`/`:deny-tools`。runtime 默认工作区为当前目录，profile 可显式指定。
