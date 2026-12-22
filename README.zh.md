# Lisp Harness

[English](README.md) | 简体中文

一套使用 Common Lisp 和 SBCL 构建的 Lisp 原生 AI Agent Harness。

其目标是打造一个面向生产的智能体运行时：拥有小巧的插件化内核、显式接口与 Lisp 原生可扩展性，而非对 LLM API 的薄封装。

## 状态

**M0 — 工程引导（已完成）**
**M1 — Plugin Kernel（已完成）**
**M2 — LLM 提供方抽象（已完成）**
**M3 — Agent Runtime 循环（已完成）**
**M4 — 工具执行与权限（已完成）**
**M5 — 会话持久化与回放（已完成）**
**M6 — 技能、工作流与子智能体（已完成）**
**M7 — Emacs 原生界面（已完成）**
**M8 — 事件溯源运行时基础（已完成）**
**M9 — 持久化存储、恢复、投影、查询与回放（已完成）**
**M10 — 上下文治理、提示词组装、压缩与产物（已完成）**
**M11 — 集中式工具执行管道、沙箱后端与并发（已完成）**
**M12 — LLM 流式协议 v2、取消与故障/回放测试支持（已完成）**
**M13 — 具体提供方适配器与外部凭据解析（已完成）**
**M14 — Plugin Kernel 2.0：服务、Effect、作用域与分层配置（已完成）**
**M15 — 编排 2.0：技能目录、持久化子智能体、团队与规划（已完成）**
**M16 — UI 无关控制协议、CLI/无头配置档案与 Emacs 适配器（已完成）**
**M17 — 外部集成：MCP 与 LSP 工具（已完成）**
**M18 — 可观测性、质量门禁与分发加固（已完成）**
**M19 — 默认运行时装配、Profile v2 与 MCP/工具接线（已完成）**
**M20 — 核心内置工具与受保护执行（已完成）**
**M21 — 交互式 CLI/TUI、流式事件、取消与审批（已完成）**
**M22 — 无头自动化、会话生命周期 UX 与上下文可见性（已完成）**
**M23 — 编排产品化：技能、规划、任务、作业、子智能体、工作流（已完成）**
**M24 — 插件/配置档案管理、bundle/patch 与分发 UX（已完成）**
**M25 — 外部协议、附件与高级执行（已完成；M25.1–M25.5）**
**产品化收尾 — 端到端验收、性能/稳定性基线与用户文档（已完成）**
**可选真实环境验收 — 真实提供方 + 用户行情数据 MCP 模板，含成本警告与用户自行定价的令牌估算（已完成；需主动启用）**
**行情数据 MCP 健康检查 — 诊断命令、配置档案模板与本地包装示例（已完成；无需 LLM API 密钥）**
**双语 RFC 系列与术语表 — 18 组中英文 RFC 对照及术语参考（已完成；docs/rfcs）**

M1 交付：

- 声明式插件配置，支持默认值、必需键以及类型校验。
- 结构化生命周期事件与隔离的观察者，包括内置的记录观察者。
- 通过上下文注入的诊断，提供 null、stream 和 recording 三种接收器。
- 只读的内核/插件快照以及人类可读的描述。
- 插件描述符清单（`plugin.sexp`）、发现、目录与 ASDF 加载，且不自动启动。
- 动态启动、停止、卸载和替换操作，并带依赖检查。
- 可选依赖、最低/最高版本要求，以及汇总的缺失依赖报告。

M2 交付：

- 与提供方无关的消息、请求、响应、令牌用量和流事件模型，带校验。
- 用于补全与流式传输的泛型函数协议，以及 `collect-llm-stream`。
- 通过内核上下文解析的提供方注册表。
- 用于测试和本地开发的确定性脚本化假提供方。
- 重试策略：指数退避、单次尝试超时处理、限流 `retry-after` 支持，以及规范化的提供方错误映射。
- 重试警告的上下文诊断集成；无硬编码凭据。

M3 交付：

- 工具调用、参数与定义模型，带参数 schema 校验。
- 分离的工具定义注册表与工具执行器（`execute-tool-call`）。
- 对话模型与智能体状态，带显式的上下文/提供方注入。
- 有界的 模型 → 工具调用 → 观察 轮次循环，带最大轮次保护。
- 结构化的模型步骤与工具步骤 Trace（追踪记录），包含状态和条件。
- 工具失败会被转换为错误观察，使循环得以继续；提供方失败则记录为出错的模型步骤并重新抛出。

M4 交付：

- 在执行器上注册显式 `<tool-permission>` 声明，涵盖允许的文件系统读/写根目录、进程可执行文件、进程工作目录、风险级别和审批要求。
- 审批请求模型与钩子协议（`request-tool-approval`），包括全部允许、全部拒绝和函数钩子；高风险工具在其处理器运行前需要审批。
- 文件系统边界辅助函数（`authorize-tool-path`、`read-tool-file`、`write-tool-file`），具备规范路径包含检查、符号链接解析和不可信输入检查。
- 进程边界辅助函数（`run-tool-process`），支持可执行文件白名单、工作目录包含限制、不调用 shell、显式参数以及干净的、不继承的环境。
- 执行器强制顺序：未知处理器 → 参数校验 → 活动权限绑定 → 审批门 → 处理器调用，并在成功或失败时恢复权限上下文。
- 新的 FiveAM 安全测试套件，覆盖权限声明、审批、文件系统逃逸/遍历/符号链接、进程白名单/环境，以及被拒绝工具步骤的智能体集成。

M5 交付：

- `lisp-harness/session` 系统，提供不可变的 `<session>` 快照，捕获按时间顺序的对话消息以及模型/工具 Trace 步骤与元数据。
- 可通过内核上下文解析的可插拔 `<session-store>` 泛型协议（`session-store-save`、`session-store-load`、`session-store-delete`、`session-store-ids`、`session-store-contains-p`）。
- 保留插入顺序的内存存储，以及为每个会话写入一份可安全读取的 S 表达式并采用原子替换的文件存储。
- 消息、工具调用、补全请求/响应、令牌用量、工具定义/参数、Trace 步骤和错误条件元数据的序列化；存储文件在禁用 `*read-eval*` 的情况下读取并严格校验。
- 回放与检查工具（`session-from-agent`、`restore-session-conversation`、`restore-session-trace`、`replay-session`、`session-summary`、`describe-session`）以及智能体持久化辅助函数。
- 会话 FiveAM 套件，覆盖校验、智能体快照、内存/文件存储往返、畸形/路径遍历/求值注入文件处理、条件回放、上下文解析以及回放隔离。

M6 交付：

- `lisp-harness/orchestration` 系统，提供可复用的 `<skill>` 指令包、`<skill-registry>`、确定性关键字/ID/名称选择（`select-skill`、`select-skills`）、提示词渲染、从 `skill.sexp` 文件加载描述符（内联或 `instructions-file`），以及上下文解析的技能注册表。
- `<workflow-step>`/`<workflow>` 顺序定义与 `<workflow-registry>`；支持 `{{input}}`、`{{previous}}` 和 `{{step:ID}}` 的提示词模板；带技能前缀的提示词；以每步骤/每工作流 `max-turns` 执行的智能体工厂；结构化步骤/运行结果并在首个错误处停止。
- 隔离的有界子智能体：`<subagent>` 规格、从父提供方注册表克隆的全新子上下文、强制 `max-tool-calls` 的 `<budgeted-tool-executor>`、智能体 `max-turns` 预算、携带捕获错误/预算标志/智能体/上下文的结构化 `<subagent-run-result>`，以及为每个任务使用全新上下文/预算的顺序多任务编排。
- 新的 `:lisp-harness.orchestration` FiveAM 套件，覆盖技能、描述符加载/安全、选择、工作流、模板、错误、max-turns 预算、子智能体隔离、工具/轮次预算以及任务编排。

M7 交付：

- `lisp-harness/control` 系统，为内核、智能体和会话存储提供显式 `<control-plane>` 注册表，包含重复/未知 ID 条件，以及用于 SLY/SLIME/Emacs 入口的可选默认控制平面。
- 兼容 SLY/SLIME 的只读控制命令，返回确定性检查 plist 或格式化字符串，用于内核状态/插件、会话列表/详情、智能体列表，以及智能体会话/Trace 检查。
- 项目本地 Emacs 包 `emacs/lisp-harness.el`，使用 `sly-eval`、`slime-eval` 或注入的 `lisp-harness-eval-function`，提供只读 `lisp-harness-mode` 缓冲区、刷新（`g`）以及以下命令：`lisp-harness-kernel`、`lisp-harness-plugins`、`lisp-harness-sessions`、`lisp-harness-session`、`lisp-harness-agents`、`lisp-harness-agent-trace`。
- Emacs ERT 测试（`emacs/lisp-harness-test.el`）和 `scripts/check-emacs.sh`，后者在临时目录中将警告视为错误进行字节编译并运行 ERT 套件；当 Emacs 可用时，`scripts/check.sh` 会调用它。

M8 交付：

- 可序列化的 `<session-event>` 类，用于轮次/步骤边界、消息（包括 `:developer`）、工具 schema 快照、助手尝试/流、工具调用、权限、审批、副作用意图、结果、重试、中断以及结束事件。
- 仅追加的 `<session-log>`，支持序号分配、校验、冻结、派生的模型消息/对话/Trace 投影、事件日志回放，以及将未匹配的工具/步骤/轮次恢复为 `:unknown` 结果。
- 基于事件的 `<conversation>` 与 `<agent-trace>` 兼容视图、可从现有事件日志恢复的可选智能体续跑，以及 `lisp-harness/session` 中的安全 S 表达式事件/日志编解码器。
- 显式 `<agent-run-state>` 轮次/步骤状态机、每步骤工具 schema 快照、使用单次尝试 LLM 辅助函数的智能体自持久化重试尝试，以及钩子点（`pre-step`、`prepare-request`、`request-error`、`assistant-stream`、`turn-stopping`）。
- 协作式取消令牌、收件箱中的 `steer`/`inject`/`followup` 控制，以及工具执行器观察者事件，在处理器执行前记录权限、审批和冻结的参数意图。
- 新的 `:lisp-harness.agent.events` FiveAM 覆盖，涵盖事件校验、冻结/投影、重试、取消、钩子、快照、收件箱控制、审批/意图顺序、恢复、流式传输、日志续跑与序列化。

M9 交付：

- 持久化的 `<session-backend>` 与 `<session-handle>` API，支持 `:read`/`:write` 模式、单写入者所有权、有界写后缓冲批处理、检查点、元数据、有界事件读取、物化、分叉/谱系，以及后端查询/导入/删除操作。
- 内存与文件事件后端。文件后端为每个会话目录存储不可变的 `genN.sexp` 代际与仅追加、带校验和的 `journal.sexp`，在恢复时截断撕裂尾部，通过 fsync 原子物化新代际，并导入旧版 M5 快照文件。
- 版本化存储格式 2、规范校验和、不可变 `<session-generation>` 值，以及相邻的 v1 快照到 v2 事件迁移（`migrate-session-data`、`session-log-from-snapshot`）。
- 位于模型请求和顶层工具副作用之前的智能体检查点接缝，以及会话辅助函数 `make-session-checkpoint-function`。
- 用于工具用量、令牌用量、Trace/对话视图与压缩状态的会话投影；事件搜索、元数据/ID 查询以及平衡的会话分叉。
- 确定性的 `<session-fixture>` 保存/加载/刷新/回放，以及 LLM `<recording-provider>`/`<replay-provider>` 包装器，用于无凭据的补全/流式回放测试。
- 新的 `:lisp-harness.session.m9` FiveAM 套件，覆盖句柄生命周期/写入者锁、批处理与检查点、撕裂尾部/崩溃恢复、不可变代际、迁移/旧版导入、投影、查询/搜索/分叉、fixture 以及录制提供方回放。

M10 交付：

- `lisp-harness/context` 系统，提供有序的 `<prompt-section-registry>`、静态/上下文解析的提示词段、替换/退役通知，以及确定性的缓存安全 `<prompt-snapshot>` 值。
- 有界工作区指令链加载（`AGENTS.md` 及可配置的等价文件）、带文件编辑检测的可刷新加载器，以及带来源的 `<instruction-event>` 持久消息，具备取代/退役行为。
- 按模型配置的 `<context-budget>` 与 `<context-budget-registry>`、由提供方用量锚点校准的保守 `<token-meter>` 启发式，以及正常/升高/严重压力分级。
- 仅写入日志的 `<compaction-event>` 记录，用于区域摘要与工具结果裁剪、确定性摘要生成、`compact-region`、`compact-now`、`compact-if-needed`，以及提供方上下文溢出分类/恢复。
- 内存/文件存储中的不可变内容寻址产物，带不透明 `artifact://` 定位符、检索指导、超大工具输出的溢出策略、持久 `<artifact-event>` 引用以及安全事件序列化。
- 智能体上下文控制器接缝，位于模型请求前、响应前后、溢出恢复以及记录工具观察前；`<context-governor>` 将计量、压缩和溢出存储接入智能体循环。
- 新的 `:lisp-harness.context.governance` FiveAM 套件，覆盖提示词快照、指令加载/刷新/预算、令牌预算/锚点、产物/溢出持久化、压缩投影/确定性、压力压缩、溢出恢复，以及智能体工具输出溢出回放。

M11 交付：

- 集中式 `execute-tool-call` 管道，带执行前瀑布式钩子、单调仅拒绝守卫、一次性 `:ask`/`:never` 审批、深拷贝的冻结参数快照、确定性参数摘要、超时/重试/取消包装器、输出校验/内容投影，以及确定性执行器指标。
- 扩展的 `<tool-definition>` 元数据：输出类型/校验器、内容投影器、超时、宿主模式、并发安全性（`:parallel-safe` 或 `:exclusive`）和副作用分类，并持久化到工具 schema 快照中。
- 故障关闭的 `<sandbox-policy>`（`:read-only`、`:workspace-write`、`:danger-full-access`），带规范的工作区/附加根目录，以及报告 `:full`/`:partial`/`:none` 强制等级的 `<sandbox-backend>` 协议；尽力提供 macOS Seatbelt、Linux bwrap/Landlock 和 Windows 受限令牌后端实现（不可用的宿主故障关闭）。
- 可取消、有超时上限的进程执行，带进程树清理、沙箱命令包装，并在产生副作用的处理器以含糊方式失败时提供显式的未知结果语义（`tool-outcome-unknown`）。
- 持久化的 `<tool-guard-event>`、`<sandbox-event>` 和权限结果审计事件，带安全回放序列化；从智能体取消令牌传播的协作式工具取消；按确定性事件/结果顺序执行的并行安全工具批次，以及智能体级 `parallel-tool-execution-p` 开关。
- 新的 `:lisp-harness.tools.pipeline` FiveAM 套件，覆盖对抗性参数不可变性、拒绝/审批不变量、沙箱故障关闭行为、进程取消/超时/进程树清理、审计回放、未知结果、确定性并行调度以及智能体取消集成。

M12 交付：

- 助手消息上的提供方无关内容块（`<text-block>`、`<reasoning-block>`、`<image-block>`、`<file-block>`、`<tool-call-block>`），带派生的文本内容与工具调用，以及安全的会话/录制序列化。
- 封闭的流式协议 v2：块开始/结束、文本/推理/工具调用增量、用量事件、封闭的最终终止原因（`:stop`、`:tool-calls`、`:max-tokens`、`:error`、`:aborted`，旧版 `:length`）、可选时间元数据以及终止错误条件。
- `<stream-block-assembler>` 与 `<assistant-stream-accumulator>`，用于有序块组装、合并工具调用参数增量、用量、时间、原始事件，以及带故障关闭的畸形序列检查的响应/消息构造。
- 旧版到 v2 流适配器（`provider-stream-v2`、`<legacy-stream-v2-adapter>`）、协作式取消传播（`<cancellable-llm-stream>`、`llm-stream-cancel`、`llm-cancellation-requested-p`），以及将流取消/中止转换为持久取消尝试的智能体集成。
- 结构化提供方失败（`kind`、`code`、`request-id`、`message`、`status-code`、`retry-after`）、`llm-stream-cancelled`、请求冻结/摘要辅助函数，以及单次尝试的 `stream-v2-once-with-context`；持久回放条件保留提供方失败元数据。
- 扩展的假提供方场景：部分断开、流停滞、空响应、畸形数据、上下文溢出/限流、工具调用增量、取消后以及补全内容块。
- v2 事件、块、时间信息、结构化错误和部分流故障的无损录制/回放，并在回放时保持组装消息/事件的确定性一致。
- 新的 `:lisp-harness.llm.stream` FiveAM 套件，覆盖块/消息、事件校验、组装器/累加器、适配器、取消/停滞处理、结构化故障、请求冻结、录制/回放一致性，以及智能体 v2 流式传输/重试/取消/持久日志回放。

M13 交付：

- 新的独立 `lisp-harness/providers` 系统，包含具体的 DeepSeek Messages（兼容 Anthropic）与 OpenAI 兼容 chat-completions 的 HTTP/SSE 适配器。两个适配器均在提供方线路格式与提供方无关的补全/请求及 v2 流式协议之间进行双向转换。
- 凭据引用抽象（`:credential-reference`、`:credential-env`、`:credential-name`），带环境变量与显式本地内存凭据提供方。原始密钥值会被拒绝，解析后的密钥仅在单次操作期间短暂持有，配置摘要、诊断、错误和日志永不包含密钥值。
- 隔离的 curl 后端 HTTP 传输：请求头/配置通过 curl 标准输入配置传递，请求/响应体使用私有临时目录，超时作为空闲/总墙钟时间限制强制执行，协作式流取消会终止子进程，curl/HTTPS 失败映射到规范的结构化提供方错误层次结构并带脱敏消息。
- DeepSeek Messages 支持：模型能力目录（参考性）、归属/user-agent 请求头、应用 `X-Title`/`HTTP-Referer` 请求头、消息/工具 schema 转换、工具结果分组、非流式/流式解析、工具调用 JSON 参数组装、结构化 SSE 错误、不完整流检测、`retry-after` 解析（秒与 HTTP 日期）以及上下文溢出分类。
- OpenAI 兼容支持：可配置的基础 URL/端点/模型/自定义请求头、可选 `stream_options.include_usage`、聊天消息/工具 schema 转换、推理/内容/工具调用增量组装（包括多个工具调用）、`[DONE]` 处理以及结构化失败映射。
- 声明式提供方工厂/配置（`make-provider-from-config`、`install-provider-from-config`）、上下文凭据提供方与诊断注入、提供方注册表安装/解析、安全 `provider-config-summary`、`provider-credential-available-p` 以及脱敏的提供方诊断。
- mock 服务器（`sb-bsd-sockets`）FiveAM 套件 `:lisp-harness.providers`，覆盖 JSON、凭据/脱敏、配置/上下文选择、线路载荷、非流式与 SSE 成功、工具调用、限流/retry-after、上下文溢出、畸形/不完整流、空闲/总超时、取消和诊断。真实 DeepSeek/OpenAI 兼容端到端测试通过 `LISP_HARNESS_LIVE_E2E=1` 加提供方 API 密钥主动启用，无密钥时自动跳过。

M14 交付：

- 可逆的 `<effect>` 释放器，支持幂等释放、失败捕获以及确定性的逆序聚合（`dispose-effects`）。
- 分层 `<scope>` 对象，支持继承/覆盖贡献、LIFO 释放、子作用域级联清理、兄弟作用域隔离以及动态插件生命周期绑定。
- 命名 `<service-registry>` 定义，带显式依赖、注入映射、工厂/值定义、单例/瞬态生命周期、循环检测、缓存解析以及可逆注册效果。
- 类型化事件注册表与 `<runtime-event>`/`<event-context>`，支持 `:emit`、`:waterfall`、`:parallel`、`:serial` 和 `:bail` 分发模式、监听器优先级、一次性监听器、作用域资格、隔离错误以及内核级辅助函数。
- 作用域化的工具、提供方、技能和提示词注册表；智能体与子智能体接受实时作用域并创建作用域化的默认工具注册表；子智能体运行会创建并释放全新的子运行作用域。
- 面向可逆效果、作用域贡献、服务和事件监听器的插件生命周期辅助函数，可在停止、卸载或启动失败时自动释放。
- 事务性插件卸载与替换，变更前先校验，支持上下文快照回滚、替换失败时重启旧插件、回滚诊断，以及 `kernel-transactions` 中的审计记录。
- 分层配置（`defaults < bundle < profile < project < local`），带 schema/类型校验、默认值/必需键、有效配置与 schema 转储/渲染器，以及内核启动诊断。
- 对分层配置、服务定义和事务记录的控制平面内省（`kernel-config-data`、`kernel-services-data`、`kernel-transactions-data` 及渲染器）。

M15 交付：

- 分层技能目录（`<skill-catalog>`、`<skill-layer>`），覆盖优先级为 `bundled < user < local < project`，带确定性重载与来源追踪、作用域化技能解析、带版本的可见性失效，以及通过取代式 `instruction` 事件实现的面向模型的持久目录注入。
- 惰性 `:skill` 加载工具（`skill-loader-tool-definition`、`skill-loader-handler`、`install-skill-loader`、`make-skill-loader-executor`），按需加载完整指令，而目录消息仅包含元数据。
- 持久任务 DAG（`<task-store>`、`<task-record>`）：任务状态、带环/未知检查的 `blockedBy` 边、所有者 ID、建议性写入作用域、比较并设置修订、确定性投影/回放，以及模型工具（`:task_create`、`:task_update`、`:task_query`）。
- 基于持久扩展事件的规划与后台原语：todo 写入事件/工具、软规划模式加 `:exit_plan` 工具、带续跑计数/消息的同会话目标、带 `registered`/`settled` 生命周期事件的后台作业宿主、有界输出环形缓冲、一次性/周期调度，以及作业工具（`:job_list`、`:job_status`、`:job_run`）。
- 受管子智能体运行时（`<subagent-manager>`、`<managed-subagent>`）：带本地 spawn/fork 提供方的命名提供方注册表、可选外部适配器接口泛型、异步句柄、通过会话后端实现的持久子会话所有权、经由 `session-fork` 从父会话历史分叉、`max-active-subagents`/`max-depth` 限制、按名称/会话 ID 查找、消息投递、中断、等待、取消，以及携带名称/会话/深度/分叉元数据的结构化子结果。
- 持久顺序工作流：扩展事件运行/步骤记录、投影与回放、通过输出解析器生成的结构化步骤输出、取消令牌、同步审批边界，以及从投影出的下一个未完成步骤执行 `resume-workflow` 而不重跑已完成步骤。
- 向智能体事件模型和会话序列化编解码器新增通用安全 `<extension-event>`，用于确定性的编排域记录。
- 新的 FiveAM 套件 `:lisp-harness.orchestration.m15`（`tests/orchestration-m15-tests.lisp`）。

M16 交付：

- 版本化、UI 无关的控制协议（`+control-protocol-version+` = 1），带安全 S 表达式信封（`make-control-request`、响应/错误辅助函数、禁用 reader-eval 且有界线路数据的编解码器）、本地认证令牌、能力发现、结构化错误码，以及请求/响应校验。
- 拥有控制平面、持久会话后端、上下文、异步智能体运行、带游标跟进/重连与 `resync-required` 背压的有序有界事件环、轮询订阅，以及包含内核、智能体、持久会话、运行、待处理审批/问题的 `<control-host>`。
- 基于持久后端的会话生命周期（创建/列表/获取/恢复/查询/删除）、智能体生命周期/控制（创建/注册/移除、异步或等待式提示、steer、followup、协作式取消），以及包装现有内核/插件/配置/会话/智能体检查的协议检查方法。
- 审批与问题往返：宿主审批钩子发出 `approval.requested`，阻塞工具执行直到 `approval/decide`（或超时/运行取消），并发出 `approval.decided`；问题询问/列表/回答支持待处理/超时等待与事件。
- 本地按行分隔的 stdio 与回环 TCP（`127.0.0.1`）传输，带本地认证强制和结构化畸形请求响应。
- 基于协议的 Emacs 适配器（`lisp-harness-protocol-transport-function`、快照/事件/审批缓冲区与命令、审批提示流程），在未设置传输时保留旧版 SLY/SLIME 检查命令。
- 独立的 `lisp-harness/cli` 系统，带安全 S 表达式无头配置档案加载器（配置档案提供方配置、插件目录加载、持久会话目录）、一次性 `run` 与交互式 `chat` 模式、会话命令、配置/schema/诊断转储、`serve` stdio 控制服务器、文档化退出码，以及可执行包装脚本 `scripts/lisp-harness`。
- 新的 FiveAM 套件 `:lisp-harness.control.m16` 和 `:lisp-harness.cli`，外加协议/审批 ERT 覆盖以及 `scripts/check.sh` 中的 CLI 冒烟检查。

M17 交付：

- 独立的 `lisp-harness/integrations` 系统，带 MCP stdio 与 Streamable HTTP（JSON/SSE）客户端、initialize 协议协商、分页工具与资源发现、JSON Schema 子集校验、工具调用结果投影、有界载荷/结果大小、结构化 MCP 条件，以及协作式超时/取消处理。
- MCP 管理器，带由设置驱动的服务器配置、急切/惰性工具加载、允许/拒绝工具过滤器（精确匹配与尾部 `*`）、资源工具、服务器指令提示词段、管道注册的作用域化工具，以及按服务器诊断。
- 面向本地语言服务器的 LSP Content-Length JSON-RPC 客户端，以及用于定义、引用、文档符号、工作区符号和拉取诊断的 LSP 管理器/工具安装器。这些工具是普通的只读远程工具定义，其路径通过 M11 权限/沙箱边界，并被限制在所选服务器的规范工作区根目录内。
- 不可信的外部参数/结果会经过 schema 校验与归一化；MCP 工具走现有审批/守卫/观察者/管道路径；大型 MCP 输出流经 M10 溢出/产物持久化与回放。
- 确定性 mock SBCL MCP/LSP 服务器（`tests/mock-integration-server.lisp`）与 FiveAM 套件 `:lisp-harness.integrations`（`tests/integrations-m17-tests.lisp`），覆盖 stdio/HTTP/SSE 传输、分页、过滤、惰性加载、路径拒绝、超时/取消、畸形载荷、管道审批/守卫以及持久溢出回放。

M18 交付：

- 运行时版本元数据（`lisp-harness-version-string`、`lisp-harness-runtime-info`）、根 `VERSION` 文件（`0.1.0`），以及 CLI 中的发布后缀报告。
- 控制宿主与 CLI 的会话检查界面：`:session/projection`、`:session/search`、`:errors`、`:inspect/error-codes` 和 `:diagnostics/report`，以及 CLI 的 `sessions projection`、`sessions search`、`errors` 和 `diagnostics report`。
- 结构化的控制协议/提供方错误码参考（`docs/error-codes.md`），以及综合运行时信息、协议版本、能力、会话/后端诊断与错误码的诊断报告。
- 独立的 `lisp-harness/observability` ASDF 系统，带可选 OTLP/HTTP JSON 日志导出器（注入传输或 curl 回退、端点/请求头校验、批处理、有界记录、类型化错误），以及 CLI `export otlp SESSION-ID --endpoint URL [--header K=V] [--max-records N]`。
- 确定性会话 fixture（`tests/fixtures/m18-session.sexp`）与回放/故障矩阵套件 `:lisp-harness.hardening`，覆盖 fixture 字节一致刷新、录制提供方回放/倒回/耗尽、提供方故障种类与流中途故障、投影/搜索/诊断、OTLP 载荷/导出，以及 CLI 可观测性命令。
- 质量门禁脚本：确定性 `scripts/bench.sh`、SBCL `sb-cover` LCOV 覆盖率门禁 `scripts/check-coverage.sh`、可复现源码归档与独立 SBCL 可执行文件构建器（`scripts/build-release.sh`、`scripts/build-executable.sh`、`scripts/check-release.sh`），全部接入 `scripts/check.sh`。
- 发布文档（`docs/release-notes.md`）与可观测性文档（`docs/observability.md`）。

M19 交付：

- 新的 `lisp-harness/runtime` ASDF 系统（`src/runtime/`），从经校验的 `<runtime-config>` 装配默认运行时：提供方兼容上下文接线、提示词注册表、工作区指令加载器、预算注册表/令牌计量器、压缩/溢出策略、产物存储、工具注册表/执行器、权限/沙箱默认值、技能注册表，以及带启动诊断和清理的 MCP/LSP 管理器。
- 安全的 Profile v2 schema 与校验，用于 `:workspace-root`、`:workspace-directory`、`:additional-roots`、`:sandbox-mode`、`:approval-policy`、`:allow-network-p`、`:mcp-servers`、`:lsp-servers`、`:skill-directories`、`:enabled-tools`、`:disabled-tools`、`:instruction-files`/边界，以及嵌套的 `:context` 预算/压缩/溢出/产物设置。未知/重复键、不安全值、重复服务器、错误路径和无效配置会以配置退出码 `4` 失败；有效配置转储会脱敏环境变量值和 HTTP 请求头值。
- 控制宿主智能体工厂接线：宿主准备持久会话句柄与事件日志，向工厂传递 `:EVENT-LOG`、`:SESSION-HANDLE`、`:HOOKS` 和 `:SESSION-CREATED-P`，CLI 的 `run`/`chat`/`serve` 路径从装配好的运行时创建智能体，而不是使用空工具执行器。
- 对装配后的智能体默认启用上下文治理：系统提示词段（包括 MCP 服务器指令）、工作区指令事件、令牌计量器预算、压缩/裁剪策略，以及工具输出溢出/产物存储。运行时上下文键暴露运行时、工具注册表和工具执行器，使装配后加载的插件能够贡献工具。
- MCP/LSP 配置档案启动带按服务器错误隔离、诊断、`:disabled-tools`/`:enabled-tools` 过滤，以及 CLI 拆卸时的管理器关闭；`config dump`、`schema dump` 和 `diagnostics` 包含有效运行时配置、schema 和实时管理器诊断。
- 新的 FiveAM 套件 `:lisp-harness.runtime.m19`（`tests/runtime-m19-tests.lisp`），覆盖配置档案/运行时校验与脱敏、带 mock MCP 工具调用及兼容 MCP 的插件工具贡献的默认智能体装配、工作区指令、令牌预算/压缩/溢出策略、畸形 MCP 服务器隔离、LSP 工具安装、工具过滤器，以及 CLI 配置档案文件 run/config/schema/diagnostics 流程。

M20 交付：

- 新的 `lisp-harness/builtins` ASDF 系统（`src/builtins/`），在运行时装配期间注册默认工具目录：`read`、`write`、`edit`、`apply_patch`、`glob`、`grep`、`bash`、`web_fetch`、`web_search`、`ask_user_question` 和 `read_artifact`。定义与处理器保持分离，所有调用都流经 M11 集中式管道、权限、审批策略、沙箱、取消、指标和审计事件。
- 文件系统工具，具备规范工作区与附加根目录包含限制、符号链接安全授权与遍历、有界行/字节输出、原子多编辑补丁、安全父目录创建、带 include 过滤器的字面量/简单正则 grep、glob `**` 匹配，以及大文件的产物溢出/检索。
- 通过 `/bin/sh -c` 的一次性受保护 `bash` 执行，带显式干净环境、工作目录包含、超时、协作式取消、进程树清理、沙箱包装以及有界 stdout/stderr。
- 可注入的 Web 传输接缝加 curl 回退、有界重定向/内容/超时、允许/拒绝域名与私有网络策略、沙箱网络强制、不可信外部内容包装，以及显式搜索后端配置（通过环境凭据引用的 `:tavily` 或注入的搜索函数；无硬编码凭据）。
- 由控制宿主问题往返（`question.requested`/`question.answered`、客户端回答、超时和运行取消）支撑的 `ask_user_question`，以及用于已溢出会话内容的产物检索工具。
- Profile v2 的 `:web` 配置、脱敏的有效配置/schema/诊断、默认风险/审批策略（`read` 低，编辑中等，`bash` 高风险需审批）、启用/禁用过滤器，以及 `:lisp-harness.builtins.m20` FiveAM 套件（179 项检查），其中包含基于 mock MCP 行情/新闻工具的确定性美股量化参考流程、mock Web 传输、shell 计算、持久会话回放以及拒绝路径。


M21 交付：

- 控制宿主实时事件桥接：智能体 assistant-stream 块转换为 `assistant.delta` / `assistant.tool-call-delta` / `assistant.usage` / `assistant.stream-finished` / `assistant.block` 事件；pre-step/tool-event 钩子在同一有界有序环上添加 `turn.started`、`step.started`、`tool.requested`、`tool.started`、`tool.finished`、`tool.denied`、`tool.failed`、`step.finished` 和 `turn.finished`，具有游标/重同步语义；运行摘要增加令牌用量；增量能力宣告 `:live-events`、`:streaming`、`:human-commands` 和 `:interactive-control`。
- 用于 `run`/`chat` 的流式终端客户端：增量助手文本、工具进度/结果预览、用量/步骤/轮次/状态行、错误/取消报告、协作式 Ctrl-C 取消（SBCL 信号处理器）、`--stream`/`--no-stream` 覆盖，以及非 TTY 最终消息回退。
- 交互式审批与问题 UI：终端中显示工具/参数/风险提示并支持批准/拒绝、问题回答提示、故障安全的非交互行为（自动拒绝审批、自动回答问题并给出明确通知），以及故障关闭且不挂起的宿主审批超时。
- CLI 权限控制：`--permission-mode`（`read-only`、`workspace-write`、`danger-full-access`）、`--approval-policy`（`ask`、`never`）和可重复的 `--add-dir DIR`；覆盖项重建运行时配置，同时保留配置档案/会话/提供方设置。
- 控制平面中的人类/斜杠命令注册表，带 `control-host-register-human-command`/`control-host-dispatch-human-command`、默认 `/help`、`/session`、`/resume`、`/model`、`/permissions`、`/skills`、`/compact` 和 `/quit` 命令、目标会话中的持久 `:human-command` 扩展事件，以及模型消息隔离。
- 全屏 TUI 外观层（`chat --tui`，TTY 上默认启用，`--plain` 使用行式 REPL），带 ANSI 备用屏幕渲染、滚动回看、状态栏、工具卡片、输入历史/补全辅助函数，以及基于同一事件流的审批/问题提示。
- 新的 FiveAM 套件 `:lisp-harness.cli.m21`（139 项检查），覆盖实时事件顺序/用量/工具生命周期、流式首令牌时序、运行中取消、审批允许/拒绝/超时、非交互故障安全、权限预设/add-dir 强制、斜杠命令持久化与 `/resume`、人类命令注册表扩展，以及 TUI 快照/补全。

M22 交付：

- 版本化 NDJSON 无头模式：`run --json` 为流式增量、用量、工具生命周期、运行结束（含最终消息）、附件和 `cli.error` 发出 `lisp-harness.run.event` v1 信封；`run -` 读取有界标准输入提示词；`--session-id` 是 `--session` 的别名；退出码与 schema 记录在 [docs/json-events.md](docs/json-events.md)。
- 会话生命周期 UX：摘要/详情中的标题/谱系；`sessions update`、`fork`（截断序号 + 谱系元数据）、`export`（JSON schema `lisp-harness.session.transcript` v1 或带事件日志来源的 Markdown，可选 `--output`）、`replay`，以及带编号的 `sessions pick`/`chat --pick-session` 恢复选择器；元数据合并保留事件。
- 上下文/用量可见性：`context [SESSION-ID]` CLI 命令和 `/context` 斜杠命令显示提供方/模型诊断、上下文预算/压力、估算令牌、令牌用量、压缩状态/策略/计数、提示词段/摘要以及工作区指令来源（可选包含提示词文本/指令内容）；`--compact` 在首个提示词前压缩并发出 `agent.compacted`。
- 提供方/模型 UX：`model [PROVIDER-ID]` 命令与增强的 `/model` 输出呈现安全的提供方摘要、凭据可用性、模型能力目录/上下文限制以及推理强度健康信息；声明式 `:model-capabilities` plist/字符串归一化为 `<model-capability>`；OpenAI 兼容提供方接受经校验的 `:reasoning-effort`（`:low`/`:medium`/`:high`），用于配置、请求体和摘要，而 DeepSeek 以明确的配置错误拒绝它。
- 有界文本附件与工作区补全：可重复的 `--attach` 与内联 `@path` 摄取（最多 4 个文件，每个 64 KiB，总计 128 KiB，UTF-8，拒绝 NUL/二进制，规范工作区/附加根目录包含）、带注释的提示词块、`attachment.ingested` 事件，以及 TUI/辅助函数中的确定性 `@` 文件补全；二进制/图像附件仍由 M25.2 处理（`--image`/`--file` 使用有界多模态存储；`--attach` 本身仍仅限 UTF-8 文本）。
- 新的 FiveAM 套件 `:lisp-harness.cli.m22`（133 项检查），覆盖 NDJSON 流式/标准输入/错误、会话 ID 恢复/回放、分叉/导出/更新/选择器、上下文/模型可见性、推理强度/配置校验、控制方法/智能体上下文，以及附件边界/补全/事件。

M23 交付：

- 通过 `src/orchestration/product.lisp` 实现运行时编排产品化：`<orchestration-runtime>` 和按会话的 `<orchestration-session-state>` 将分层技能目录、工作流注册表、任务 DAG 存储、作业管理器和受管子智能体管理器绑定到装配后的运行时智能体。
- 默认注册、可通过 `:enabled-tools`/`:disabled-tools` 过滤的面向模型编排工具：`skill`；`todo_write`、`plan_enter`、`exit_plan_mode`、`goal_get/set/continue/complete/cancel`；`task_create/update/query`；`job_list/status/run/run_due`；`subagent_spawn/fork/list/status/wait/message/cancel/interrupt`；以及 `workflow_list/status/run/resume`（28 个工具），全部复用现有工具管道、权限、审计和持久扩展事件。
- 分层技能发现，来源包括用户（`~/.lisp-harness/skills`）、工作区、项目及配置档案 `:skill-directories`；按智能体/会话的持久目录提示词注入；惰性 `skill` 加载；以及无需重启运行时的 `skills list/reload` / `/skill` 重载。
- 持久规划、目标、任务 DAG 和后台作业投影，带跨会话运行时作业模板（`runtime-register-job`）、`/plan`、`/todos`、`/goal`、`/tasks`、`/jobs`、`/orchestration` 斜杠命令，以及 CLI `orchestration [SESSION-ID]` / `orchestration --json`。
- 受管子智能体工具，带本地/分叉提供方、由 `:subagent-max-active`/`:subagent-max-depth` 给出的容量/深度边界、可选文件后端子会话存储（`:subagent-session-directory`）、父级可见的持久 `:subagent` 扩展投影，以及 `/subagents` 取消/中断。
- 从 `workflows/<id>/workflow.sexp` 及 `:workflow-directories`（后者覆盖前者）加载工作流描述符，带 `workflows list/run/resume/status` CLI、`/workflow`、模型工具、结构化输出、取消/恢复，以及持久可回放的运行/步骤事件；编程式工作流通过 `runtime-register-workflow` 保留 Lisp 输出解析器。
- 控制宿主 M23 界面：会话投影/详情包含 `:orchestration`；快照包含编排运行时报告；能力宣告 `:orchestration`、`:skill-catalog`、`:tasks`、`:jobs`、`:subagents`、`:workflows`、`:workflow-runs`；增量方法 `:orchestration/get`、`:orchestration/skills/reload`、`:orchestration/workflow/run`、`:orchestration/workflow/resume`、`:orchestration/subagents` 和 `:orchestration/subagent/cancel`；工具完成时发出携带会话状态的 `:orchestration.updated` 事件；TUI 状态字段与行渲染 plan/goal/todos/tasks/jobs/subagents/workflows。
- 新的 FiveAM 套件 `:lisp-harness.orchestration.m23`（238 项检查），覆盖技能分层/重载、规划/目标/任务/作业、任务 DAG CAS/就绪状态、子智能体 spawn/fork/wait/cancel/深度边界、工作流描述符/CLI/控制/取消/恢复、NDJSON 事件、持久投影与 TUI 渲染。

M24 交付：

- 新增的 `lisp-harness/management` 系统（`src/management/profile.lisp`）中的分层安全配置档案组合：随附默认值（`:bundle` 默认值、workspace-write/ask、max-turns 8）、随附组合 `headless`/`tui`/`serve`（`--composition`）、`:extends` 配置档案继承链、`:patches` 覆盖层、可重复 CLI `--patch FILE`、带优先级/来源的有序溯源层、对 `:context`/`:web` 的深度合并、控制键剥离、循环/深度/不安全文件校验、`--dump-config`、`--dump-default-config` 和 `--dump-config-schema`（profile/runtime/bundle schema），同时保持 `*read-eval*` 禁用并拒绝原始密钥。
- 默认可插拔运行时 bundle（`:builtin-tools`、`:workspace-instructions`、`:orchestration`、`:mcp`、`:lsp`），可通过配置档案键 `:bundles`/`:disabled-bundles` 或 `make-runtime-config` 配置；禁用 bundle 会门控内置工具、工作区指令、编排/技能/工作流/子智能体以及 MCP/LSP 管理器，报告启用/禁用的定义，并在运行时诊断/有效配置中可见，而不会把能力知识放进内核。
- 本地插件管理 CLI 与存储（默认 `~/.lisp-harness/plugins/`，配置档案 `:plugin-directory`/`:plugin-directories`，CLI `--plugin-dir`）：`plugin list`、`plugin add PATH|--system SYSTEM --id ID --factory FACTORY`、`plugin remove ID`、`plugin why ID`、`plugin doctor [ID]`、`plugin reload ID` 以及带 `--force` 的 `plugin restart ID`，具备描述符/目录校验、事务性复制安装、安全 ID/路径检查，以及内核事务性替换/重启诊断。
- 健康与重载 UX（`src/management/health.lisp`）：运行时 `runtime-reload-mcp`/`runtime-reload-lsp`/`runtime-reload-skills`，带旧工具移除、服务器重启、启动失败回滚与 `:bundle-disabled` 原因；`runtime-reload-all`；组合式 `management-health-report`（运行时/MCP/LSP/工具、内核/插件状态、插件 doctor、组合层、bundle、问题）；CLI `health [--json]` 与 `reload [all|skills|mcp|lsp]`；文本格式化器与降级/未启动诊断。
- 分发加固：检入的 `.github/workflows/check.yml` 镜像 `scripts/check.sh`（Quicklisp/FiveAM 设置、SBCL/Emacs/curl、发布产物上传），`scripts/build-release.sh` 从 `src/kernel/version.lisp`（M24）派生清单发布版本，以及 M24 安装/配置档案/插件说明。
- 新的 FiveAM 套件 `:lisp-harness.management.m24`（200 项检查），覆盖分层组合/补丁/组合预设/转储/schema、bundle 门控/报告、插件存储安装/移除/why/doctor/重载/重启与 CLI、带 mock 服务器的 MCP/LSP/技能重载、健康/降级报告以及诊断输出。

M25.1 在现有 M16 控制宿主之上交付外部协议适配器：

- 新的 `lisp-harness/protocols` 系统（`src/protocols/`）：JSON-RPC 2.0 编解码器、错误映射、最小按行定向 stdio 客户端、JSON/控制线路转换，以及使用宿主令牌对内部调用进行身份验证的 `<control-adapter>`（不修改内核或运行时）。
- 基于按行分隔 JSON-RPC 2.0 的 ACP stdio 服务器（`make-acp-server`、`acp-serve-stream`）：`initialize`、`session/new`、`session/load`（恢复持久控制会话并将用户/助手文本回放为 `session/update`）、`session/prompt` 将异步控制运行转换为 `agent_message_chunk` / `agent_thought_chunk` / `tool_call` / `tool_call_update` 通知、`session/cancel` 通知/请求取消，以及通过 `session/request_permission` -> 控制 `:approval/decide` 的审批桥接。仅支持文本提示词内容；非空 ACP `mcpServers` 会被拒绝并给出配置档案指导。
- SDK JSON-RPC 2.0 stdio 端点（`make-sdk-server`、`sdk-serve-stream`）：`initialize`、`ping`、`shutdown`、显式 `control/call`（方法 + 参数），以及直接控制方法分发（例如 `session/create`、`session/list`、`snapshot`），具备 JSON 参数/结果、JSON-RPC 错误映射和增量行处理。
- CLI `serve [control|acp|sdk]` 选择现有 S 表达式控制传输（仍需认证令牌）、ACP stdio 或 SDK JSON-RPC stdio；ACP/SDK stdio 模式是本地信任适配器，使用配置档案的提供方/模型/max-turns 默认值，并在内部向控制宿主进行身份验证。
- 控制 `:agent/create` 接受可选的 `:streaming-p`，使适配器能够启用令牌流式传输而不改变现有调用方。
- 新的 FiveAM 套件 `:lisp-harness.protocols.m25`（78 项检查）覆盖编解码器/错误映射/客户端、SDK 端点与 `serve sdk` CLI 冒烟、ACP initialize/会话/提示词流式/加载回放/错误、取消、审批桥接，以及 `serve acp` CLI 冒烟。

M25.2 交付多模态附件与有界本地附件存储：

- 新的 `lisp-harness/attachments` 系统（`src/attachments/`）：base64 编解码、确定性 FNV-1a 摘要、PNG/JPEG/GIF/WebP 媒体嗅探、带 `attachment://id` 定位符的不可变 `<attachment>` 记录，以及有界的内存或文件后端 `<attachment-store>`（默认值：8 个文件，每张图像 2 MiB，每文件 1 MiB，总计 4 MiB；去重、按类型/总量/数量检查、持久化 `.bytes`/`.meta` 文件）。`attachment->image-block` 和 `attachment->file-block` 默认生成 base64 `:data` 载荷。
- LLM 模型/内容块：用户消息接受有序的文本/图像/文件内容块；`<image-block>`/`<file-block>` 携带可选的有界 base64 `:data`；会话快照、录制/假提供方保留数据，且存在数据时请求摘要会包含它。系统/开发者/工具消息仍拒绝内容块。
- 提供方载荷转换：DeepSeek 用户消息使用 base64 `source`（无内联数据时为 URL）编码文本/图像/文档内容数组；现有助手编码不变。OpenAI 兼容用户消息编码 `text`、`image_url`（数据 URI 或 URI）和 `file` 部分（内联时为数据 URI，否则为文本文件占位符）。
- 运行时/配置档案配置：`:attachment-directory`、`:attachment-max-files`、`:attachment-max-image-bytes`、`:attachment-max-file-bytes` 和 `:attachment-max-total-bytes`；运行时接受注入的 `:attachment-store`，暴露 `runtime-attachment-store`，将共享存储传递给内置工具，并在有效配置和诊断中报告 `:attachments`。
- 内置 `read_image` 工具（`src/builtins/image.lisp`）：低风险读根目录权限（无需审批）、工作区包含/符号链接保护、图像校验、有界摄取到运行时附件存储，以及 JSON 描述符元数据（`attachment_id`、`locator`、`kind`、`media_type`、`size`、`digest`、`alt_text`）。它通过标准内置权限/审计管道执行并返回元数据，而非模型可见的图像块。
- CLI `run`/`chat` 的 `--image FILE` 和 `--file FILE`（可重复）：通过运行时存储摄取有界且位于工作区内的附件，发出携带 kind/media-type/attachment-id/locator 的 `attachment.ingested` 事件，并在发送提示词文本时附带用户图像/文件内容块。现有 `--attach` 的 UTF-8 文本语义保持不变；聊天媒体应用于下一个提示词，提交后清除。
- 控制宿主 `:agent/prompt` 接受可选的 `:content-blocks` 线路 plist（`:type :text|:image|:file`），`control-host-start-agent-prompt`/`control-host-prompt` 接受 `:content-blocks` 块对象；存在内容块时允许空提示词字符串。
- 新的 FiveAM 套件 `:lisp-harness.multimodal.m25`（164 项检查）覆盖 base64/媒体嗅探、存储去重/边界/持久化、块/模型/会话往返、DeepSeek/OpenAI 载荷、CLI `--image`/`--file`（run 与 chat）、控制内容块，以及受保护的 `read_image` 行为。

M25.3 在现有运行时/工具管道之上交付高级执行工具与适配器：

- 新的 `lisp-harness/execution` 系统（`src/execution/`）：
  - `<terminal-config>` 与 `<terminal-manager>`：通过 PTY（SBCL `run-program :pty`）或管道加后台读取线程的持久 shell 会话、有界待处理缓冲/输出字节、可感知取消的等待、会话限制、close/close-all，以及安全的会话摘要。
  - `<run-code-config>`：已配置的外部语言允许列表，默认发现 shell/Lisp/Python/Node（Python/Node 仅在存在时），并限制源、超时和输出大小；脚本始终在子进程中执行，绝不在 harness 的 Lisp 镜像中执行。
  - `<worktree-config>` 与 `<worktree-manager>`：位于安全工作区相对目录下的 git worktree、按智能体的活动 worktree 状态、create/enter/exit/list/remove 操作、计数/路径/符号链接包含限制，以及权限门控的 git 命令。
  - `<browser-adapter>` / `<computer-use-adapter>` 协议，具有故障关闭的禁用默认值、用于可信注入的函数后端适配器、HTTP(S) URL 校验、活动浏览器会话跟踪以及动作/参数检查。
  - `<advanced-execution>` 外观，组合配置、管理器、适配器、工作区解析、关闭及安全执行报告。
- 内置工具（`src/builtins/advanced.lisp`）：`terminal_open`、`terminal_send`、`terminal_read`、`terminal_close`、`terminal_list`、`run_code`、`browser`、`computer`、`worktree_create`、`worktree_enter`、`worktree_exit`、`worktree_list` 和 `worktree_remove`（13 个工具）。高风险进程/计算机/git 操作需要审批；每个工具都经过现有权限、审批、故障关闭沙箱、审计观察者、超时/取消、输出校验和 M10 溢出/产物管道。
- 运行时/工作区集成：配置档案/运行时键 `:terminal`、`:run-code` 和 `:worktrees` 校验为执行配置；`make-runtime` 接受 `:execution`、`:browser-adapter` 和 `:computer-use-adapter`，共享 `runtime-execution`，在有效配置/schema/诊断中报告 `:execution`，并在运行时关闭时关闭终端/浏览器会话。内置文件系统、图像、bash、终端和 run_code 处理器通过 worktree 管理器解析活动工作区，因此 `worktree_enter` 可重定向后续工具调用而无需改变全局进程状态。
- `run_code` 在活动工作区下写入唯一命名的有界脚本，通过 `prepare-tool-process`/`run-tool-process` 运行配置的可执行文件（权限允许列表、沙箱包装、干净环境、超时/取消、输出边界），格式化语言/退出码/stdout/stderr，并始终清理脚本。`:arguments` 追加显式 argv 项；不支持的语言会被拒绝并给出可用语言列表。
- 终端工具返回有界 JSON 摘要/输出，并对超大结果复用溢出产物；shell/TTY 会话由运行时拥有，并由 `runtime-close` 终止。浏览器/计算机工具返回 JSON 适配器结果，除非注入可信适配器，否则保持禁用/故障关闭。
- worktree 工具使用安全名称、可选分支、最大 worktree 限制和按智能体的活动 enter/exit 切换来创建/移除真实 git worktree；worktree 目录必须保持在 workspace 根目录下，符号链接逃逸会故障关闭。
- 新的 FiveAM 套件 `:lisp-harness.execution.m25`（173 项检查）覆盖执行配置/schema/接线、持久管道/PTY 终端状态/边界/策略、run_code 语言/边界/审批/沙箱/超时/清理、浏览器/计算机适配器/网络策略/审计、worktree 创建/进入/退出/移除/符号链接拒绝，以及高级工具输出的溢出复用。

M25.4 交付高级 LSP/MCP 能力，同时保留 M17–M25.3 行为：

- **MCP 提示词模板：** 分页 `prompts/list` 和 `prompts/get` 客户端 API（`mcp-client-list-prompts`、`mcp-client-get-prompt`），带经过校验的提示词描述符/参数与有界文本/资源内容投影；当服务器宣告 `prompts` 能力时，管理器安装 `MCP__<SERVER>__LIST_PROMPTS` 和 `__GET_PROMPT` 工具，使用标准权限/审批/审计/超时管道。
- **MCP 资源订阅与通知：** 客户端能力宣告、`resources/subscribe`/`unsubscribe`、有界通知队列/访问器、尽力而为的 `mcp-client-poll-notifications`（可选 ping 刷新 stdio 输入），以及当服务器宣告订阅支持时的管理器工具 `SUBSCRIBE_RESOURCE`、`UNSUBSCRIBE_RESOURCE` 和 `POLL_NOTIFICATIONS`。更新通知在读取响应或显式 ping 轮询期间被捕获。
- **MCP elicitation：** stdio 服务器发起的 `elicitation/create` 请求校验扁平原始 `requestedSchema`，在已配置时（`:elicitation-policy :ask`）映射到标准工具问题钩子，接受经过校验的 JSON 对象回复，在无钩子时故障关闭为 `decline`；禁用的客户端不宣告 elicitation 能力并返回 JSON-RPC `-32601`。
- **MCP sampling：** 需主动启用的 `:sampling-policy :allow` 加上注入的或由运行时提供方支持的采样处理器（有界 messages/systemPrompt/maxTokens/temperature/stopSequences，仅文本内容）会宣告客户端采样能力；运行时使用 `:mcp-sampling-provider`/`:mcp-sampling-model`（默认使用配置档案中的提供方/模型）与有界补全请求构建基于提供方注册表的处理器。禁用的客户端返回 `-32601`。
- **MCP roots：** 经过校验的显式 `:roots` 目录以 `file://` URI 暴露、roots 能力宣告、服务器 `roots/list` 回复，以及 `mcp-client-set-roots`/`mcp-manager-set-roots` 更新通知。
- **MCP OAuth/远程授权：** HTTP 服务器 `:authorization` 配置支持环境 bearer 令牌、OAuth 客户端凭据及刷新令牌授权（`:token-url`、`:client-id`、`:client-secret-env`、`:refresh-token-env`、`:scope`、`:audience`、`:client-auth-method`、`:timeout`）。令牌按过期时间缓存，在 HTTP 401 时重试一次，且绝不出现在诊断/错误中；密钥仅来自环境引用；冲突的原始 `Authorization` 请求头会被拒绝。HTTP 服务器发起的回调保持故障关闭/不支持。
- **LSP 文档同步与受保护编辑：** 客户端 `didOpen`/`didChange`/`didClose`/同步跟踪；格式化预览/应用；重命名预览/应用（`changes`/`documentChanges` 文本编辑）；代码操作列表与应用（工作区编辑或 `workspace/executeCommand`）；工作区编辑使用 UTF-16 位置转换解析，带重叠/边界/版本检查，并在所选服务器工作区与活动权限下进行写入路径授权；文件创建/重命名/删除操作被拒绝。服务器 `workspace/applyEdit` 请求需要显式的逐调用处理器，否则返回 `applied: false`。
- **LSP 工具：** 9 个新的受保护工具（`lsp_open_document`、`lsp_change_document`、`lsp_close_document`、`lsp_format`、`lsp_apply_format`、`lsp_rename`、`lsp_apply_rename`、`lsp_code_actions`、`lsp_apply_code_action`）；应用类工具为中等风险，需审批且具有读/写工作区根目录；能力检查返回 `lsp-capability-error`；诊断暴露已打开文档。
- **配置/运行时接线：** MCP 配置档案键 `:authorization`、`:roots`、`:sampling-policy`、`:sampling-max-tokens`、`:elicitation-policy` 会归一化并安全地出现在有效配置/schema/诊断中；运行时接受 `:mcp-sampling-handler`/`:mcp-sampling-provider`/`:mcp-sampling-model`，暴露 `runtime-mcp-sampling-handler`，在 MCP 重载期间保留采样处理器，且 CLI 配置档案为采样传递提供方/模型。
- **测试：** 新的 `:lisp-harness.integrations.m25` 套件（183 项检查）覆盖配置校验/schema/脱敏、bearer/OAuth 提供方与 401 重试、提示词/管理器工具、订阅/roots/回调、elicitation/sampling（禁用/无效/工具问题/运行时提供方）、LSP 同步/格式化/重命名/代码操作/UTF-16/审批/路径/能力检查，以及未经授权的服务器 applyEdit。

M25.5 交付提供方/会话生态扩展，同时保留 M19–M25.4 行为：

- **提供方能力目录：** `<model-capability>` 增加参考性的 `supports-streaming-v2-p`、`supports-system-prompt-p`、`supports-temperature-p`、`supports-max-tokens-p`、`supports-tool-choice-p` 和 `supports-parallel-tool-calls-p`；`provider-capability-catalog` 返回安全的提供方级目录（适配器/模型特性、默认模型、模型、凭据可用性、摘要），路由提供方还暴露目标与回退策略。配置 plist 归一化新标志，`runtime-model-report` 包含 `:provider-catalog`，CLI `model` 显示更丰富的能力信息。
- **模型路由/回退（`src/providers/routing.lisp`）：** `<routing-provider>` 尝试有序的提供方/模型目标，使用 `:fallback-on` 失败类型（timeout/rate-limit/transient/response/unexpected/authentication/unknown-provider；默认可配置，`NIL` 禁用回退）、按目标覆盖请求模型、受特性门控的目标（`:requires` 根据模型能力目录检查）、尝试记录、脱敏的回退诊断，以及针对不合格/嵌套路由的故障关闭行为。支持 `complete`、`stream` 和 `stream-v2` 的设置回退（流中途失败传播保持不变）。配置档案接受 `:model-routes` 配置 plist，并在 `:providers` 之后安装；路由提供方默认值派生第一个有效模型；`provider-capability-catalog`/模型报告安全地暴露路由目标。
- **单用户远程控制客户端（`src/control/client.lisp`）：** `<control-client>` 流/socket 客户端，带 `control-client-request`（校验响应信封/关联）、`control-client-call`（发出带 code/details/response 的类型化 `control-remote-error`）、带游标跟踪的 ping/capabilities/snapshot/follow 辅助函数、关闭/断开错误，以及限制在回环 `127.0.0.1`/`localhost` 且可选超时的 `connect-control-socket-client`。CLI 添加 `serve socket [--port N]`（回环 TCP，打印绑定地址，需要认证令牌）和 `remote` 子命令（ping/capabilities/snapshot/follow/approvals/questions/request，带安全 `--params-file`），将远程错误码映射为 CLI 退出码。这仍是单用户回环/隧道适配器，而非多用户部署。
- **OTLP Trace 与指标（`src/observability/telemetry.lisp`）：** `otlp-trace-payload` 从会话事件派生确定性轮次/步骤 span（Trace/span ID、父子关系、状态、令牌属性、通过 `:timestamp-function` 或序号回退得到的时间戳）；`otlp-metrics-payload` 派生累积会话计数器与令牌总和；`session-telemetry-summary` 返回计数/令牌；`otlp-export-traces`/`otlp-export-metrics` 及会话句柄便捷导出器向派生的或显式的 `/v1/traces`/`/v1/metrics` 端点 POST（校验 `traces-endpoint`/`metrics-endpoint`）；CLI `export otlp --signal logs|traces|metrics`。
- **测试：** 新的 `:lisp-harness.ecosystem.m25` 套件（287 项检查）覆盖能力目录/配置/运行时/CLI 输出、路由校验/回退/流式/特性门控/全部失败/配置档案加载、socket/流控制客户端与 CLI remote 命令，以及 OTLP Trace/指标载荷/导出/CLI 信号。

M14 插件内核能力在 `src/kernel/` 中交付，在工具/LLM/编排/上下文里提供作用域化注册表，并提供控制平面内省。具体 LLM 提供方适配器与凭据解析在 `lisp-harness/providers`（M13）中交付。下一批里程碑请参见 [docs/roadmap.md](docs/roadmap.md)。

## 产品化、真实环境验收与 RFC

在上述里程碑系列之外，仓库还包含面向真实使用的产品化与文档工作：

- **离线端到端验收** — `tests/product-acceptance-tests.lisp` 和 `scripts/check-acceptance.sh` 会演练真实 CLI 子进程、本地 HTTP OpenAI 兼容 SSE 提供方、内置工具、持久会话与恢复、交互式审批/`bash`、配置档案 MCP stdio 集成，以及 OTLP HTTP Trace/指标。参见 [docs/acceptance.md](docs/acceptance.md)。
- **确定性性能/稳定性基线** — `scripts/benchmark.lisp` 和 `scripts/bench.sh` 覆盖会话投影/搜索/fixture、智能体循环、运行时装配/幂等关闭、文件后端持久化以及带摘要/不变量门禁的 OTLP Trace/指标派生；计时结果仅供参考。参见 [docs/performance.md](docs/performance.md)。
- **可选真实环境验收** — `scripts/check-live-acceptance.sh`、`scripts/live-acceptance-verify.lisp` 以及 `profiles/live-acceptance-{deepseek,openai}.sexp.example` 提供显式的 `LISP_HARNESS_LIVE_E2E=1` 主动启用流程，用于真实提供方和用户编辑的行情数据 MCP。它会打印成本/令牌警告，支持 `--dry-run`，执行预检校验，验证 NDJSON/会话/MCP 结果，并可选根据用户提供的 `--price-input-per-million` / `--price-output-per-million` / `--price-currency` 值估算成本（本地估算，而非提供方账单）。它从不纳入 `scripts/check.sh`，并在启用门禁缺失时干净跳过。参见 [docs/acceptance.md](docs/acceptance.md)。
- **行情数据 MCP 健康检查** — `scripts/check-market-mcp.sh` 可在不进行任何 LLM 调用或提供方 API 密钥的情况下，诊断在安全配置档案中配置的用户 MCP 服务器。它报告服务器就绪状态以及发现/过滤后的工具，并可选择通过受保护的工具管道执行一个工具。`profiles/market-mcp.sexp.example` 和 `examples/market-data-mcp/market-data-mcp-wrapper.sh.example` 展示了无密钥配置档案与本地环境/钥匙串包装模式。
- **双语 RFC 与术语表** — `docs/rfcs/` 包含 RFC-0001 至 RFC-0018 的中英文版本，以及 [docs/rfcs/README.md](docs/rfcs/README.md) 和 [docs/rfcs/glossary.md](docs/rfcs/glossary.md)。术语表定义了规范的中英文术语和 RFC 引用。

## 无头 CLI 与控制协议

构建/加载 CLI 系统并运行可执行包装脚本：

```sh
./scripts/lisp-harness help
./scripts/lisp-harness version
```

安全的 S-expression profile（配置文件）用于配置会话存储、插件加载、
提供方配置、运行时工作区/沙箱/上下文设置，以及 MCP/LSP
服务器（原始密钥绝不会存储在 profile 中）：

```lisp
(:id "local"
 :session-directory "/tmp/lisp-harness-sessions/"
 :plugin-directory "/path/to/lisp-harness/plugins/"
 :start-plugins t
 :workspace-root "/path/to/workspace"
 :sandbox-mode :workspace-write
 :approval-policy :ask
 :allow-network-p t
 :instruction-files ("AGENTS.md" "AGENTS.txt")
 :web (:enabled t
       :allowed-domains ("research.example.com" "api.example.com")
       :denied-domains ("internal.example.com")
       :max-redirects 3
       :max-bytes 65536
       :timeout 15)
 :model-routes
 ((:id :auto
   :targets ((:provider-id :deepseek)
             (:provider-id :backup :model "gpt-4o-mini"))
   :fallback-on (:timeout :rate-limit :transient)))
 :mcp-servers
 ((:id "market-data"
   :transport :stdio
   :command "/usr/local/bin/market-mcp"
   :arguments ("--stdio")
   :environment ((:API_MODE . "readonly"))
   :allow-tools ("quote" "fundamentals")
   :tool-loading-policy :eager))
 :context (:context-window 32768
           :output-reserve 2048
           :keep-recent-turns 2
           :spill-max-inline-bytes 4096)
 :max-turns 8)
```

典型命令：

```sh
./scripts/lisp-harness --profile profile.sexp sessions create s1 --metadata owner=team
./scripts/lisp-harness --profile profile.sexp sessions list
./scripts/lisp-harness --profile profile.sexp sessions query --metadata owner=team
./scripts/lisp-harness --profile profile.sexp sessions resume s1
./scripts/lisp-harness --profile profile.sexp config dump
./scripts/lisp-harness --profile profile.sexp schema dump
./scripts/lisp-harness --profile profile.sexp diagnostics
./scripts/lisp-harness --profile profile.sexp diagnostics report
./scripts/lisp-harness --profile profile.sexp sessions projection s1 --with-messages --with-trace
./scripts/lisp-harness --profile profile.sexp sessions search s1 fixture --limit 20
./scripts/lisp-harness --profile profile.sexp errors
./scripts/lisp-harness --profile profile.sexp export otlp s1 --endpoint http://127.0.0.1:4318/v1/logs
./scripts/lisp-harness --profile profile.sexp run "hello"
./scripts/lisp-harness --profile profile.sexp --stream run "hello"
./scripts/lisp-harness --profile profile.sexp run --json --stream --session-id s1 "hello"
./scripts/lisp-harness --profile profile.sexp run --json - < task.txt
./scripts/lisp-harness --profile profile.sexp run --attach notes.txt "summarize @notes.txt"
./scripts/lisp-harness --profile profile.sexp sessions update s1 --title "Renamed"
./scripts/lisp-harness --profile profile.sexp sessions fork s1 s2 --title "Fork"
./scripts/lisp-harness --profile profile.sexp sessions export s1 --format markdown --output s1.md
./scripts/lisp-harness --profile profile.sexp sessions export s1 --format json
./scripts/lisp-harness --profile profile.sexp sessions replay s1
./scripts/lisp-harness --profile profile.sexp sessions pick
./scripts/lisp-harness --profile profile.sexp chat --pick-session
./scripts/lisp-harness --profile profile.sexp context s1 --with-instructions
./scripts/lisp-harness --profile profile.sexp model
./scripts/lisp-harness --profile profile.sexp run --compact --json "hello"
./scripts/lisp-harness --profile profile.sexp --permission-mode workspace-write --approval-policy ask --add-dir /data chat
./scripts/lisp-harness --profile profile.sexp chat --tui
./scripts/lisp-harness --profile profile.sexp chat --plain
./scripts/lisp-harness --profile profile.sexp --auth-token "$TOKEN" serve
./scripts/lisp-harness --profile profile.sexp --auth-token "$TOKEN" serve socket --port 0
./scripts/lisp-harness --auth-token "$TOKEN" remote --remote-port 12345 ping
./scripts/lisp-harness --profile profile.sexp export otlp s1 --signal traces --endpoint http://127.0.0.1:4318/v1/logs
./scripts/lisp-harness --profile profile.sexp export otlp s1 --signal metrics --endpoint http://127.0.0.1:4318/v1/logs
```

退出码：`0` 成功，`1` 运行时错误，`2` 用法错误，`3` 未找到，`4`
profile/配置错误。`serve` 在 stdio 上使用带版本号的行分隔控制
协议，并需要本地身份验证令牌（`--auth-token` 或
`LISP_HARNESS_CONTROL_TOKEN`）。在 Lisp 中可直接构造一个宿主对象：

```lisp
(asdf:load-system "lisp-harness/control")
(let* ((host (lisp-harness.control:make-control-host
              :auth-token "local-secret"
              :context context))
       (response (lisp-harness.control:control-host-call
                  host :snapshot)))
  (getf response :ok))
```

## 环境要求

- [SBCL](https://www.sbcl.org/)（已在 2.6.11 上测试）
- ASDF（随 SBCL 捆绑；已在 3.3.1 上测试）
- 用于 FiveAM 的 [Quicklisp](https://www.quicklisp.org/beta/)（已在 1.4.3 上测试）
- Git
- `curl`（默认 `/usr/bin/curl`），用于 M13 的 HTTP/HTTPS 传输和 M18
  的 OTLP 导出回退；测试使用本地模拟服务器，不需要网络
  访问
- `git`（构建发布归档）、`shasum` 或 `sha256sum`（发布
  摘要），以及可选的 GNU `tar`（`gtar`），用于生成字节级可复现的归档；
  发布脚本会回退到使用规范化 mtime 的 `bsdtar`
- SBCL contrib `sb-cover`（随 SBCL 捆绑），用于覆盖率门禁
- 可选：Emacs（用于字节编译/ERT 接口检查）以及 `security`
  （行情数据包装脚本示例所使用的 macOS Keychain 辅助工具）

本项目不会安装到 Quicklisp 的本地项目目录中；各系统直接按照下方所示
从仓库的 `.asd` 文件加载。

## 快速开始

加载核心内核系统：

```sh
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "lisp-harness.asd"))' \
  --eval '(asdf:load-system "lisp-harness")'
```

通过清单加载器运行示例插件：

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

通过由上下文解析的注册表运行确定性的 fake LLM 提供方：

```lisp
(asdf:load-system "lisp-harness/llm")
(let* ((context (lisp-harness.kernel:make-context))
       (provider (lisp-harness.llm:make-fake-provider
                  :id :fake
                  :responses (list "hello from fake")))
       (request (lisp-harness.llm:make-completion-request
                 :model "fake-model"
                 :messages (list (lisp-harness.llm:make-user-message "Hi")))))
  (lisp-harness.llm:install-provider-registry
   context
   (lisp-harness.llm:make-provider-registry :providers (list provider)))
  (lisp-harness.llm:complete-with-context context :fake request))
```

根据声明式 plist 配置一个具体的提供方，并将其安装到
上下文中（凭据从所引用的环境变量解析）：

```lisp
(asdf:load-system "lisp-harness/providers")
(let ((context (lisp-harness.kernel:make-context)))
  (lisp-harness.providers:install-provider-from-config
   context
   (list :kind :deepseek
         :id :deepseek
         :model "deepseek-chat"
         :credential-env "DEEPSEEK_API_KEY"
         :app-name "my-agent"
         :app-url "https://example.invalid/my-agent"))
  (lisp-harness.llm:complete-with-context
   context :deepseek
   (lisp-harness.llm:make-completion-request
    :model "deepseek-chat"
    :messages (list (lisp-harness.llm:make-user-message "Hello")))))
```

运行一次带工具调用的有界智能体回合：

```lisp
(asdf:load-system "lisp-harness/agent")
(let* ((provider
         (lisp-harness.llm:make-fake-provider
          :id :fake
          :responses (list (list :tool-calls
                                 (list (list :id "c1" :name :echo
                                             :arguments (list :text "hi"))))
                           "done")))
       (context (lisp-harness.kernel:make-context))
       (definition
         (lisp-harness.tools:make-tool-definition
          :id :echo
          :description "Echo text."
          :parameters (list (lisp-harness.tools:make-tool-parameter
                             :name :text :type 'string :required-p t))))
       (executor
         (lisp-harness.tools:make-tool-executor
          :handlers (list :echo
                          (lambda (arguments execution-context)
                            (declare (ignore execution-context))
                            (format nil "echo:~A" (getf arguments :text))))))
       (agent (lisp-harness.agent:make-agent
               :context context
               :provider-id :fake
               :model "fake-model"
               :system-prompt "You are helpful."
               :tool-registry (lisp-harness.tools:make-tool-registry
                               :definitions (list definition))
               :tool-executor executor)))
  (lisp-harness.llm:install-provider-registry
   context
   (lisp-harness.llm:make-provider-registry :providers (list provider)))
  (lisp-harness.agent:conversation-append-message
   (lisp-harness.agent:agent-conversation agent)
   (lisp-harness.llm:make-user-message "say hi"))
  (lisp-harness.agent:agent-run-result-final-message
   (lisp-harness.agent:run-agent agent)))
```

持久化一次智能体运行（使用上一个示例中的 `agent`）并回放它：

```lisp
(asdf:load-system "lisp-harness/session")
(let* ((store (lisp-harness.session:make-memory-session-store))
       (session (lisp-harness.session:persist-agent-session store "demo" agent))
       (replayed (lisp-harness.session:replay-session session)))
  (values (lisp-harness.session:session-message-count session)
          (lisp-harness.agent:conversation-length
           (lisp-harness.session:session-replay-conversation replayed))
          (lisp-harness.agent:agent-trace-length
           (lisp-harness.session:session-replay-trace replayed))))
```

## Emacs 接口

在 Lisp 镜像中加载 `lisp-harness/control` 并安装一个显式控制
平面（可选的默认平面是 Emacs 命令所使用的入口）：

```lisp
(asdf:load-system "lisp-harness/control")
(setf lisp-harness.control:*control-plane*
      (let ((plane (lisp-harness.control:make-control-plane)))
        (lisp-harness.control:control-kernel-register plane :main kernel)
        (lisp-harness.control:control-store-register plane :default store)
        (lisp-harness.control:control-agent-register plane :main agent)
        plane))
```

在具有活动 SLY 或 SLIME 连接的 Emacs 中，加载项目本地的包，
而不修改全局配置：

```elisp
(add-to-list 'load-path "/path/to/lisp-harness/emacs")
(require 'lisp-harness)
;; M-x lisp-harness-kernel / lisp-harness-plugins / lisp-harness-sessions
;; M-x lisp-harness-session / lisp-harness-agents / lisp-harness-agent-trace
```

检查缓冲区使用 `lisp-harness-mode`（派生自只读的 `special-mode`）；
按 `g` 刷新，按 `q` 退出窗口。你也可以在 REPL 中直接调用控制
命令，例如
`(lisp-harness.control:render-kernel)` 或
`(lisp-harness.control:agent-trace-data :main)`。

对于基于协议的缓冲区和审批提示，请在 Lisp 镜像中安装一个默认控制
宿主，并绑定 `lisp-harness-protocol-transport-function`
（或使用调用
`lisp-harness.control:control-default-call` 的默认 SLY/SLIME 桥接）：

```elisp
(setq lisp-harness-protocol-transport-function
      (lambda (request)
        ;; In tests/custom transports return a response plist; the default
        ;; bridge evaluates control-default-call through SLY/SLIME.
        (lisp-harness--eval
         (list 'lisp-harness.control:control-default-call
               (list 'quote (plist-get request :method))
               (list 'quote (plist-get request :params))))))
;; M-x lisp-harness-snapshot / lisp-harness-events / lisp-harness-approvals
;; M-x lisp-harness-prompt-pending-approvals
```

当配置了协议传输时，现有的检查命令会使用协议方法，
否则保留旧版的 SLY/SLIME 兼容
路径。审批缓冲区支持 `a` 批准、`d` 拒绝、`g` 刷新和 `q`
退出；`lisp-harness-prompt-pending-approvals` 通过
`lisp-harness-read-approval-function`（默认 `y-or-n-p`）进行提示。

## 运行测试与检查

运行测试套件：

```sh
./scripts/run-tests.sh
```

通过单条命令运行完整的质量门禁（干净的强制重新编译，任何
编译器警告都会导致失败；FiveAM 测试；当 Emacs 可用时的
Emacs 字节编译/ERT 检查；CLI 冒烟测试；确定性基准测试；覆盖率门禁；以及
可复现的发布/可执行文件冒烟测试）：

```sh
./scripts/check.sh
```

各项门禁：

```sh
./scripts/run-tests.sh          # FiveAM suite (includes acceptance + live-acceptance + market-mcp suites)
./scripts/check-acceptance.sh   # focused E2E product acceptance suite (66 checks)
./scripts/check-market-mcp.sh --help # optional market-data MCP health/diagnostics check (no LLM API key)
./scripts/check-live-acceptance.sh # optional real-provider + market-data MCP live template (skips unless opted in)
./scripts/check-emacs.sh        # Emacs byte-compile + ERT
./scripts/bench.sh              # deterministic benchmark + stability invariants + digests
./scripts/check-coverage.sh     # SBCL sb-cover LCOV gate (default minimum 40%)
./scripts/check-release.sh      # reproducible archive + packaged CLI smoke
./scripts/build-release.sh      # write dist archive + sha256 digest
./scripts/build-executable.sh   # build standalone SBCL executable
```

当前质量基线：`./scripts/check.sh` 通过，零编译器
警告，6412 项 FiveAM 检查（6410 项通过，2 项需主动启用的真实提供方跳过项），6 项 Emacs
ERT 测试，CLI 冒烟，基准/稳定性，覆盖率门禁（约 66.6%），以及
可复现的发布/可执行文件冒烟。专项测试套件包括 `66` 项验收
检查、`95` 项实时验收检查，以及 `88` 项行情 MCP 健康检查。

有关自动化场景矩阵、手动验收清单，以及**可选的实时验收模板**
（`scripts/check-live-acceptance.sh` + `profiles/live-acceptance-*.sexp.example`），
请参见 [docs/acceptance.md](docs/acceptance.md)。该模板会在
显式 `LISP_HARNESS_LIVE_E2E=1` 门控下发起真实的 DeepSeek/OpenAI 兼容及用户行情数据 MCP 调用，并
提供清晰的 token/费用警告、试运行（dry-run）预检、可选的用户配置 token 价格估算（`--price-input-per-million`
/ `--price-output-per-million` / `--price-currency`，仅为本地估算——并非
提供方账单）以及跳过条件。切勿在 profile 中放置提供方或 MCP 密钥。
若要仅验证用户的行情数据 MCP 服务器而不发起任何 LLM 请求，请配合
`profiles/market-mcp.sexp.example` 和本地包装脚本示例
`examples/market-data-mcp/market-data-mcp-wrapper.sh.example`，使用
`./scripts/check-market-mcp.sh --profile FILE`。
工作负载定义、不变量与已记录的基线请参见 [docs/performance.md](docs/performance.md)。

覆盖率最低要求可通过 `LISP_HARNESS_COVERAGE_MIN` 覆盖（仅在诊断时将其设为
`0`）。基准测试接受可选的位置参数整数
`TURNS` 和 `ITERATIONS`（默认值为 40 和 2），例如 `./scripts/bench.sh 80 3`。
默认基准测试会在合成的会话投影/搜索/夹具工作负载之外，对智能体循环、运行时
装配/拆除、文件后备持久化以及 OTLP trace/metric 派生各运行 10 个工作负载周期；它基于
确定性摘要和结构不变量设置门禁，而计时信息仅供参考。

或者直接调用 ASDF：

```sh
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "lisp-harness.asd"))' \
  --eval '(asdf:load-asd (truename "lisp-harness-tests.asd"))' \
  --eval '(asdf:test-system "lisp-harness")'
```

## 可选的行情数据 MCP 健康检查与实时验收

### 行情数据 MCP 健康检查（不调用 LLM）

在消耗提供方 token 之前，使用此功能验证用户安装的行情数据 MCP
服务器：

```sh
cp profiles/market-mcp.sexp.example ~/.config/lisp-harness/market-mcp.sexp
# edit /path/to/... placeholders and point :COMMAND at your MCP server or wrapper
./scripts/check-market-mcp.sh --profile ~/.config/lisp-harness/market-mcp.sexp

# optional one-shot read-only tool probe through the guarded pipeline
./scripts/check-market-mcp.sh \
  --profile ~/.config/lisp-harness/market-mcp.sexp \
  --server market-data --call-tool quote --arguments '{"symbol":"AAPL"}'
```

该辅助脚本（`scripts/market-mcp-health.lisp`）仅启动已配置的 MCP
服务器，不需要 LLM 提供方密钥，也不从 Lisp Harness 发起网络 API 调用，
并报告 `MCP_STATUS`、`MCP_READY`、`MCP_DISCOVERED_TOOLS`、
`MCP_FILTERED_TOOLS`、`MCP_TOOLS`、`MCP_TOOL_COUNT` 和 `MCP_LAST_ERROR`。
不加 `--call-tool` 时不会调用任何工具；加上时，该调用会经过
现有的权限/审批/沙箱/审计/输出边界管线。退出码：
`0` 健康，`1` 不健康/profile/配置错误，`2` 用法错误。切勿在 profile 中放置 API 密钥
或行情数据机密；请使用环境变量或本地
包装脚本/Keychain 命令。profile 模板和包装脚本示例分别是
`profiles/market-mcp.sexp.example` 和
`examples/market-data-mcp/market-data-mcp-wrapper.sh.example`。

### 实时验收（需主动启用）

实时验收会发起真实的 DeepSeek 或 OpenAI 兼容请求，并可能产生
API 费用。除非所有门控条件都满足，否则它处于禁用状态：

```sh
export DEEPSEEK_API_KEY="..."
export LISP_HARNESS_LIVE_E2E=1
export LISP_HARNESS_LIVE_PROVIDER=deepseek
export LISP_HARNESS_LIVE_PROFILE="$HOME/live-acceptance.sexp"

# Inspect profile/MCP setup and print the cost warning, without a live call:
./scripts/check-live-acceptance.sh --dry-run

# Run after reviewing costs; optionally provide prices per million tokens:
LISP_HARNESS_LIVE_OUTPUT_DIR="$HOME/live-acceptance-results" \
  ./scripts/check-live-acceptance.sh \
  --price-input-per-million 0.27 --price-output-per-million 1.10 --price-currency USD
```

该脚本要求 `LISP_HARNESS_LIVE_E2E=1`、提供方名称、匹配的 API
密钥，以及经过编辑的 `profiles/live-acceptance-*.sexp.example` 副本。缺少
门控条件时会打印 `SKIP:` 并以 0 退出。`LISP_HARNESS_LIVE_REQUIRE_MCP=0`（或
`--skip-mcp-check`）允许仅针对提供方的冒烟测试；其他支持的选项包括
`--model`、`--prompt`、`--max-turns` 和
`LISP_HARNESS_LIVE_OUTPUT_DIR`。在进行实时调用之前，请使用
`scripts/check-market-mcp.sh` 验证行情数据 MCP。完整的跳过条件、输出
字段、费用估算语义和产物请参见
[docs/acceptance.md](docs/acceptance.md)。

## 项目结构

```text
lisp-harness/
├── AGENTS.md                       # Development rules for coding agents
├── README.md                       # English README (this file)
├── README.zh.md                    # 简体中文 README
├── lisp-harness.asd                # Kernel, tools, LLM, agent, session, orchestration, control, example systems
├── lisp-harness-tests.asd          # FiveAM test system
├── VERSION                         # Release version metadata (0.1.0)
├── profiles/
│   ├── market-mcp.sexp.example       # Optional market-data MCP health check profile (no provider needed)
│   ├── live-acceptance-deepseek.sexp.example # Optional live DeepSeek + market-data MCP template
│   └── live-acceptance-openai.sexp.example   # Optional live OpenAI-compatible + market-data MCP template
├── examples/
│   └── market-data-mcp/
│       └── market-data-mcp-wrapper.sh.example # Local env/keychain wrapper example for a real market MCP server
├── scripts/
│   ├── run-tests.sh                # Run the FiveAM suite through ASDF
│   ├── check-acceptance.sh         # Focused E2E product acceptance suite
│   ├── check-market-mcp.sh         # Optional market-data MCP health/diagnostics (no LLM calls/API key)
│   ├── market-mcp-health.lisp      # Market MCP health preflight/filter/tool-probe helper
│   ├── check-live-acceptance.sh    # Optional live acceptance orchestrator (cost warning + skip gates)
│   ├── live-acceptance-verify.lisp # Live preflight and post-run session/NDJSON/MCP verifier
│   ├── check-emacs.sh              # Byte-compile Elisp (warnings as errors) + ERT
│   ├── lisp-harness                # Executable CLI wrapper (headless profile/control CLI)
│   ├── check.sh                    # Full quality gate: compile + tests + Emacs + CLI + bench + coverage + release
│   ├── bench.sh / benchmark.lisp   # Deterministic benchmark: projection, agent loop, runtime, persistence, telemetry
│   ├── check-coverage.sh / coverage-run.lisp # SBCL sb-cover instrumentation and LCOV gate
│   ├── build-executable.sh         # Standalone SBCL executable builder
│   ├── build-release.sh            # Reproducible source archive + sha256 writer
│   └── check-release.sh            # Reproducibility and packaged CLI smoke checks
├── emacs/
│   ├── lisp-harness.el             # Protocol-backed + legacy SLY/SLIME inspection/approval buffers
│   └── lisp-harness-test.el        # ERT tests with injected evaluation/protocol transports
├── src/
│   ├── kernel/
│   │   ├── package.lisp            # Public kernel API exports
│   │   ├── version.lisp            # Runtime version/release metadata and runtime info
│   │   ├── protocol.lisp           # Plugin, observer, and config generics
│   │   ├── conditions.lisp         # Condition hierarchy
│   │   ├── context.lisp            # Dependency-injection context
│   │   ├── diagnostics.lisp        # Context-injected diagnostics sinks
│   │   ├── effects.lisp            # Reversible <effect> disposers
│   │   ├── scopes.lisp             # Hierarchical <scope> contributions/lifetimes
│   │   ├── events.lisp             # Lifecycle events and recording observer
│   │   ├── config.lisp             # Plugin configuration validation
│   │   ├── layered-config.lisp     # Layered config, schema, effective config
│   │   ├── services.lisp           # Named injectable service registry
│   │   ├── typed-events.lisp       # Typed events and dispatch modes
│   │   ├── versions.lisp           # Version parsing and requirement checks
│   │   ├── plugin.lisp             # <plugin> base class
│   │   ├── kernel.lisp             # <kernel>, lifecycle, scopes, services, config
│   │   ├── kernel-events.lisp      # Kernel typed-event helpers
│   │   ├── dynamic.lisp            # Transactional start/stop/unload/replace
│   │   ├── introspection.lisp      # Snapshots and describe functions
│   │   └── loader.lisp             # Descriptors, catalog, and ASDF loading
│   ├── tools/
│   │   ├── package.lisp            # Public tools API exports
│   │   ├── protocol.lisp           # Execution and approval generics
│   │   ├── conditions.lisp         # Tool condition hierarchy
│   │   ├── tool-call.lisp          # <tool-call> model
│   │   ├── definition.lisp         # Parameters, definitions, validation
│   │   ├── registry.lisp           # <tool-registry> definitions only
│   │   ├── permissions.lisp        # <tool-permission> declarations
│   │   ├── approval.lisp           # Approval requests and hooks
│   │   ├── execution-context.lisp  # <tool-execution-context>, cancellation
│   │   ├── sandbox.lisp            # Sandbox policies and OS backend protocol
│   │   ├── executor.lisp           # <tool-executor>, pipeline config, metrics
│   │   ├── pipeline.lisp           # Centralized guarded execution pipeline
│   │   └── boundaries.lisp         # Filesystem and process boundary helpers
│   ├── builtins/
│   │   ├── package.lisp            # Public built-in tool/transport/config API exports
│   │   ├── conditions.lisp         # Built-in tool operational errors
│   │   ├── util.lisp               # Path/byte/regex/glob/safe-walk/env helpers
│   │   ├── web-config.lisp         # Web policy and search backend configuration
│   │   ├── filesystem.lisp         # read/write/edit/apply_patch/glob/grep tools
│   │   ├── advanced.lisp           # terminal, run_code, browser/computer, worktree tool handlers
│   │   ├── process.lisp            # Guarded one-shot bash tool
│   │   ├── web.lisp                # web_fetch/web_search tools and transports
│   │   ├── interaction.lisp        # ask_user_question and read_artifact tools
│   │   └── catalog.lisp            # Default catalog registration and permissions
│   ├── llm/
│   │   ├── package.lisp            # Public LLM API exports
│   │   ├── protocol.lisp           # Provider, stream, v2, and cancellation generics
│   │   ├── conditions.lisp         # LLM/provider/cancellation conditions
│   │   ├── blocks.lisp             # Text/reasoning/image/file/tool-call blocks
│   │   ├── model.lisp              # Messages, requests, responses, stream base
│   │   ├── stream-events.lisp      # V2 block/delta/usage/finish stream events
│   │   ├── errors.lisp             # Structured errors, status mapping, retryability
│   │   ├── provider.lisp           # Provider base class and registry
│   │   ├── stream.lisp             # Assembler, accumulator, adapter, cancellation
│   │   ├── retry.lisp              # Retry policy, backoff, and timeouts
│   │   ├── fake.lisp               # Deterministic fake/fault-injecting provider
│   │   ├── recorded.lisp           # Recording and replay providers
│   │   └── client.lisp             # Single-attempt and context completion helpers
│   ├── providers/
│   │   ├── package.lisp            # Public provider/credential API exports
│   │   ├── conditions.lisp         # Provider adapter/credential/JSON/transport conditions
│   │   ├── json.lisp               # JSON parser/encoder with depth and error checks
│   │   ├── credentials.lisp        # Credential references, env/memory providers, redaction
│   │   ├── transport.lisp          # HTTP transport protocol and curl subprocess backend
│   │   ├── provider-base.lisp      # Shared HTTP provider, capabilities, errors, diagnostics
│   │   ├── adapter-util.lisp       # JSON/schema/message conversion helpers
│   │   ├── sse-stream.lisp         # Shared SSE v2 HTTP stream and cancellation
│   │   ├── deepseek.lisp           # DeepSeek Messages HTTP/SSE adapter
│   │   ├── openai-compatible.lisp  # OpenAI-compatible HTTP/SSE adapter
│   │   ├── config.lisp             # Declarative provider factory/capability normalization
│   │   └── routing.lisp            # Model route targets, routing provider, fallback
│   ├── agent/
│   │   ├── package.lisp            # Public agent API exports
│   │   ├── conditions.lisp         # Agent condition hierarchy
│   │   ├── event.lisp              # Serializable <session-event> classes
│   │   ├── log.lisp                # Append-only <session-log> and projections
│   │   ├── conversation.lisp       # Event-backed <conversation> view
│   │   ├── trace.lisp              # Event-backed steps and <agent-trace>
│   │   ├── controls.lisp           # Cancellation tokens and inbox controls
│   │   ├── hooks.lisp              # Agent hook callbacks
│   │   ├── state.lisp              # Explicit turn/step state machine
│   │   ├── agent.lisp              # <agent>, make-agent, run result
│   │   └── loop.lisp               # Bounded model/tool turn loop
│   ├── session/
│   │   ├── package.lisp            # Public session API exports
│   │   ├── conditions.lisp         # Session/store/condition-replay conditions
│   │   ├── model.lisp              # <session> snapshot model
│   │   ├── checksum.lisp           # Canonical S-expression checksums
│   │   ├── serialization.lisp      # Safe S-expression encoding/decoding
│   │   ├── event-serialization.lisp # Event and session-log codecs
│   │   ├── replay.lisp             # Snapshot, replay, and inspection helpers
│   │   ├── store.lisp              # Store protocol, memory/file stores, context
│   │   ├── migration.lisp          # Versioned generations and v1->v2 migration
│   │   ├── persistence.lisp        # Backend seam and durable session handles
│   │   ├── projections.lisp        # Tool/token/compaction projections
│   │   ├── query.lisp              # Event search and backend queries
│   │   ├── memory-backend.lisp     # In-memory durable backend
│   │   ├── file-backend.lisp       # Journal + immutable generation backend
│   │   └── fixture.lisp            # Session replay fixtures
│   ├── orchestration/
│   │   ├── package.lisp            # Public orchestration API exports
│   │   ├── conditions.lisp         # Skill/catalog/task/planning/workflow/subagent conditions
│   │   ├── util.lisp               # Validation, reading, durable extension helpers
│   │   ├── skill.lisp              # Skills, registry, selection, descriptor loading
│   │   ├── skill-catalog.lisp      # Layered catalog, injection, lazy :skill tool
│   │   ├── task.lisp               # Durable task DAG, projections, task tools
│   │   ├── planning.lisp           # Todos, plan mode, goals, background jobs/tools
│   │   ├── workflow.lisp           # Workflow definitions, durable runs, resume
│   │   ├── subagent.lisp           # Subagent specs, isolation, budgets, sync runs
│   │   └── subagent-runtime.lisp   # Providers, async managers, fork, limits
│   ├── context/
│   │   ├── package.lisp            # Public context governance API exports
│   │   ├── conditions.lisp         # Context governance conditions
│   │   ├── util.lisp               # Canonical digests and UTF-8 helpers
│   │   ├── prompt.lisp             # Prompt sections, registry, snapshots
│   │   ├── instructions.lisp       # Workspace instruction chain loader/sync
│   │   ├── token-meter.lisp        # Context budgets, meter, pressure
│   │   ├── artifacts.lisp          # Artifacts, content stores, spill policy
│   │   ├── compaction.lisp         # Log compaction/pruning operations
│   │   └── governor.lisp           # Agent context controller and overflow recovery
│   ├── control/
│   │   ├── package.lisp            # Public control/protocol/host/transport/client API exports
│   │   ├── conditions.lisp         # Control-plane and M16 protocol/approval/host/client conditions
│   │   ├── protocol.lisp           # Versioned envelopes, safe wire data, codec, auth tokens
│   │   ├── errors.lisp             # Structured control/provider error-code reference
│   │   ├── plane.lisp              # <control-plane> registries and default plane
│   │   ├── inspect.lisp            # Kernel/plugin/config/service/transaction/session/agent data and renderers
│   │   ├── human-command.lisp      # UI-neutral human/slash command registry
│   │   ├── host.lisp               # UI-neutral host: sessions/agents/runs/events/approvals/questions
│   │   ├── transport.lisp          # Line-delimited stdio and loopback TCP transports
│   │   └── client.lisp             # Single-user stream/loopback socket control client
│   ├── observability/
│   │   ├── package.lisp            # Public observability exports
│   │   ├── conditions.lisp         # OTLP configuration/export conditions
│   │   ├── otlp.lisp               # OTLP/HTTP JSON log payload, batching, export
│   │   └── telemetry.lisp          # OTLP traces/metrics derived from session events
│   ├── execution/
│   │   ├── package.lisp            # Public advanced execution exports
│   │   ├── conditions.lisp         # Terminal/run_code/adapter/worktree conditions
│   │   ├── config.lisp             # Terminal/run_code/worktree configs and executable discovery
│   │   ├── adapters.lisp           # Browser/computer-use adapter protocols and function adapters
│   │   ├── terminal.lisp           # Persistent PTY/pipe terminal manager and bounded output
│   │   ├── worktree.lisp           # Git worktree manager and per-agent active state
│   │   └── execution.lisp          # <advanced-execution> facade, browser/computer actions, report
│   ├── attachments/
│   │   ├── package.lisp            # Public attachment/bounds/store exports
│   │   ├── conditions.lisp         # Attachment validation/limit/not-found conditions
│   │   ├── base64.lisp             # Base64 encode/decode and deterministic digest
│   │   ├── media.lisp              # PNG/JPEG/GIF/WebP image sniffing and media types
│   │   └── store.lisp              # <attachment>, bounded store, block adapters
│   ├── runtime/
│   │   ├── package.lisp            # Public runtime/config/agent-factory exports
│   │   ├── conditions.lisp         # Runtime configuration error conditions
│   │   ├── config.lisp             # Profile v2 config validation, schema, effective dump
│   │   └── runtime.lisp            # Runtime assembly, managers, context/agent factory
│   ├── cli/
│   │   ├── package.lisp            # Public CLI/profile API exports
│   │   ├── profile.lisp            # Safe headless profile loader and validation
│   │   ├── json.lisp               # Versioned NDJSON event and JSON conversion helpers
│   │   ├── attachments.lisp        # Bounded text @file/--attach plus multimodal --image/--file ingestion
│   │   ├── interactive.lisp        # Streaming/NDJSON renderers, TUI facade, approvals, event loop
│   │   ├── commands.lisp           # Default slash commands wired to CLI state
│   │   └── cli.lisp                # CLI parser/commands/exit codes and cli-main
│   ├── management/
│   │   ├── package.lisp            # Public management API exports
│   │   ├── conditions.lisp         # Management condition hierarchy
│   │   ├── profile.lisp            # Layered profile composition, dumps, schema
│   │   ├── plugins.lisp            # Local plugin store and plugin CLI support
│   │   └── health.lisp             # Health reports and runtime reload helpers
│   ├── protocols/
│   │   ├── package.lisp            # Public protocol adapter API exports
│   │   ├── conditions.lisp         # Protocol/JSON-RPC conditions
│   │   ├── wire.lisp               # JSON <-> control wire conversion
│   │   ├── json-rpc.lisp           # JSON-RPC 2.0 codec, errors, minimal client
│   │   ├── adapter.lisp            # Control host adapter and method mapping
│   │   ├── sdk.lisp                # SDK JSON-RPC stdio endpoint
│   │   └── acp.lisp                # ACP stdio server and approval bridge
│   └── integrations/
│       ├── package.lisp            # Public MCP/LSP integration API exports
│       ├── conditions.lisp         # Integration/MCP/LSP conditions
│       ├── util.lisp               # JSON schema subset, URI, config, deadline helpers
│       ├── process.lisp            # Interactive subprocess with line/Content-Length framing
│       ├── mcp-client.lisp         # MCP stdio/HTTP JSON-RPC client and config
│       ├── mcp-manager.lisp        # MCP server manager, filters, lazy loading, tools
│       ├── lsp-client.lisp         # LSP Content-Length JSON-RPC client and config
│       └── lsp-manager.lisp        # LSP manager and guarded navigation tools
├── plugins/
│   └── example/
│       ├── package.lisp
│       ├── example.lisp            # Example plugin (separate ASDF system)
│       └── plugin.sexp             # Plugin descriptor manifest
├── tests/
│   ├── package.lisp
│   ├── suite.lisp
│   ├── test-plugin.lisp            # Shared test plugin helper
│   ├── context-tests.lisp
│   ├── config-tests.lisp
│   ├── events-tests.lisp
│   ├── diagnostics-tests.lisp
│   ├── kernel-tests.lisp
│   ├── dynamic-tests.lisp
│   ├── introspection-tests.lisp
│   ├── loader-tests.lisp
│   ├── llm-test-helpers.lisp
│   ├── llm-model-tests.lisp
│   ├── llm-provider-tests.lisp
│   ├── llm-retry-tests.lisp
│   ├── llm-stream-tests.lisp
│   ├── tools-tests.lisp
│   ├── tools-security-tests.lisp
│   ├── tools-pipeline-tests.lisp
│   ├── agent-tests.lisp
│   ├── agent-event-tests.lisp
│   ├── session-tests.lisp
│   ├── session-m9-tests.lisp
│   ├── context-governance-tests.lisp
│   ├── orchestration-tests.lisp
│   ├── orchestration-m15-tests.lisp
│   ├── control-tests.lisp
│   ├── control-m16-tests.lisp
│   ├── cli-tests.lisp
│   ├── integrations-m17-tests.lisp # MCP/LSP client, manager, pipeline and spill tests
│   ├── mock-integration-server.lisp # Deterministic stdio MCP/LSP test server
│   ├── m18-hardening-tests.lisp    # Replay/fault matrix, OTLP, projections, CLI gates
│   ├── m21-cli-tests.lisp          # Live events, streaming CLI/TUI, approvals, slash commands
│   ├── m22-tests.lisp              # Headless NDJSON, session lifecycle, context visibility tests
│   ├── m23-tests.lisp              # Orchestration productization tests
│   ├── m24-tests.lisp              # Profile composition, plugin store, health/reload tests
│   ├── m25-tests.lisp              # JSON-RPC codec, SDK/ACP adapters, CLI smoke tests
│   ├── m25-advanced-protocol-tests.lisp # MCP/LSP advanced capability tests
│   ├── m25-ecosystem-tests.lisp    # Provider catalog/routing, remote client, OTLP traces/metrics
│   ├── product-acceptance-tests.lisp # Real CLI/provider/tool/session/MCP/OTLP acceptance workflows
│   ├── live-acceptance-tests.lisp  # Live template skip gates, cost warning/dry-run, token cost estimate, mock live orchestration
│   ├── market-mcp-health-tests.lisp # Market MCP health command, example profile/wrapper, filtering, guarded probe
│   ├── runtime-m19-tests.lisp      # Profile v2, runtime assembly, MCP/LSP, context tests
│   ├── builtins-m20-tests.lisp     # Built-in tools, guarded shell/web/question, quant reference
│   ├── fixtures/
│   │   └── m18-session.sexp        # Deterministic committed session fixture
│   ├── example-plugin-tests.lisp
│   └── kernel-v2-tests.lisp
└── docs/
    ├── architecture.md
    ├── architecture-decisions.md
    ├── user-guide.md             # 中文功能列表与使用指南
    ├── acceptance.md             # E2E acceptance matrix, runbook, and manual checklist
    ├── performance.md            # Deterministic benchmark workloads, invariants, and baseline
    ├── error-codes.md            # Control protocol/CLI/provider error and exit-code reference
    ├── observability.md          # Projections, search, diagnostics report, OTLP export
    ├── json-events.md            # Headless NDJSON event schema, errors, exit codes
    ├── release-notes.md          # 0.1.0/M18-M25.5 and productization highlights, build/package
    ├── roadmap.md
    └── rfcs/
        ├── README.md             # RFC-0001–RFC-0018 English/Chinese index
        ├── glossary.md           # Canonical bilingual RFC terminology
        ├── RFC-0001-lisp-harness-architecture.md
        ├── RFC-0001-lisp-harness-architecture.zh.md
        ├── ...
        └── RFC-0018-governance-oversight-policy(.zh).md
```

## 设计概览

- **最小内核** — `lisp-harness.kernel` 了解插件、生命周期、依赖、配置、事件、诊断、内省和清单加载；它对智能体、LLM、工具或会话一无所知。
- **CLOS + 泛型函数** — 能力通过继承自 `<plugin>` 并特化 `plugin-config-spec`、`plugin-initialize`、`plugin-start` 和 `plugin-stop` 来扩展系统。
- **显式生命周期** — 插件依次经过 `:new → :registered → :initialized → :started → :stopped → :unregistered`（生命周期出错时进入 `:failed`）；已停止的插件可在运行中的内核里再次启动。
- **上下文注入** — 插件显式接收 `<context>`；服务以及可选的诊断汇按关键字从中解析。核心模块不使用全局可变状态。
- **作用域、Effect 与服务** — 可逆的 Effect 由层级作用域持有；命名服务声明依赖/注入关系；作用域化注册表隔离每个智能体/子代理的贡献；插件停止/卸载/启动失败时按 LIFO 顺序释放每一项贡献。
- **类型化事件与分层配置** — 内核事件支持 emit、waterfall、parallel、serial 和 bail 模式，并带有优先级/作用域；分层配置校验 schema、按优先级组合，并导出有效配置/schema。
- **事务化插件操作** — 替换/卸载在变更前进行校验，失败时恢复上下文快照并重启旧插件，同时记录带显式回滚分类的审计事务。
- **分层技能目录与懒加载** — 按 `bundled < user < local < project` 进行发现，带作用域化注册表、持久化的覆盖式目录消息，以及按需加载的 `:skill` 加载器工具。
- **持久化编排记录** — 安全的通用扩展事件投影为确定性的任务 DAG、待办/计划/目标/作业状态以及持久化工作流运行/步骤；支持比较并交换（compare-and-set）任务更新、有界作业输出环，以及工作流取消/审批/恢复。
- **受管子代理** — 具名 spawn/fork 提供方、持久化子会话、fork 历史继承、容量/深度限制、异步 wait/cancel/interrupt 与消息投递，并返回结构化的子结果。
- **结构化事件** — 观察者接收用于状态转换和失败的 `<lifecycle-event>` 对象；观察者错误会被隔离并记录。
- **清单驱动加载** — `plugins/*/plugin.sexp` 描述符将插件 ID 映射到 ASDF 系统和工厂；加载永远不会自动启动插件。
- **LLM 提供方抽象** — `lisp-harness/llm` 定义提供方、补全和流式协议，并通过上下文持有的注册表进行解析；它不依赖任何具体的 LLM API。
- **流式协议 v2** — 内容块（文本、推理、图像、文件、工具调用）、带时序元数据的封闭式块/delta/用量/结束分块、块组装器/助手流累加器以及旧版适配器。
- **确定性假提供方与录制提供方** — 脚本化的补全/流行为、部分断开/停滞/取消/格式错误故障注入、调用录制，以及 v2 块/事件/时序/结构化错误的无损回放。
- **具体提供方适配器** — `lisp-harness/providers` 增加了 DeepSeek Messages 和 OpenAI 兼容的 HTTP/SSE 适配器、带空闲/总超时和取消的 curl 子进程传输、JSON schema/消息转换、建议性模型能力元数据、retry-after/上下文溢出映射、脱敏诊断，以及声明式的上下文/配置提供方安装。
- **凭据引用** — 提供方只接受凭据引用（环境变量或具名本地凭据提供方），在每次操作时临时解析密钥，并拒绝配置中的原始密钥字符串；摘要、诊断和提供方错误均经过密钥脱敏。
- **韧性层** — 结构化的提供方错误 kind/code/request-id、HTTP 风格状态映射、带指数退避的重试策略、`retry-after` 支持、协作式流取消、每次尝试的超时以及诊断报告。
- **工具定义与执行分离** — `lisp-harness/tools` 将描述性的 `<tool-definition>` 元数据保存在注册表中，与 `<tool-executor>` 中的处理器执行分离；`execute-tool-call` 在调用处理器之前根据 schema 校验不受信任的参数。
- **显式权限与审批** — `<tool-permission>` 声明将文件系统根、进程允许列表、风险级别和审批要求绑定到工具 ID；审批钩子在参数校验之后、高风险处理器运行之前被查询。
- **集中式执行管道** — 每次工具调用都经过钩子、仅拒绝守卫、失败关闭（fail-closed）的沙箱解析、一次性审批、冻结的参数意图、超时/重试/取消包装以及输出投影；标记为 `:parallel-safe` 的工具调用可并发运行并保持确定性顺序。
- **边界助手与沙箱策略** — `authorize-tool-path`、`read-tool-file`、`write-tool-file` 和 `run-tool-process` 强制执行规范路径包含、符号链接安全校验、可执行文件允许列表、不使用 shell、显式参数以及干净环境；拒绝时发出类型化条件。
- **有界智能体循环** — `lisp-harness/agent` 负责对话、通过上下文解析提供方、模型 → 工具调用 → 观察的轮次、最大轮次保护以及结构化的模型/工具步骤 Trace。
- **上下文治理** — `lisp-harness/context` 组装有序提示词段落、加载有界工作区指令链、计量上下文压力、使用仅日志事件压缩持久化事件历史，并将过大的工具输出溢出为不可变制品引用。
- **会话快照与回放** — `lisp-harness/session` 在可插拔存储协议之后捕获智能体对话与 Trace 快照，支持通过上下文解析的存储、安全的 S 表达式文件持久化，以及回放到新的对话/Trace 对象。
- **技能与选择** — `lisp-harness/orchestration` 安全加载技能描述符，按关键字/ID/名称进行确定性评分，并将技能指令渲染到工作流提示词中。
- **顺序工作流** — 工作流定义将智能体支撑的步骤与提示词模板、可选技能、每步预算以及遇到首个错误即停止的结构化结果组合起来。
- **隔离且有预算的子代理** — 子代理规格在从父提供方注册表克隆的新子上下文中运行，强制执行轮次/工具调用预算，并返回结构化结果/错误；批量编排会为每个任务重置上下文和预算。
- **UI 无关的控制协议** — 带版本的控制主机暴露快照、有界游标跟随事件、持久化会话/智能体生命周期、异步提示/引导（steer）/跟进/取消、审批/问题往返、能力发现，以及本地身份验证的 stdio/回环套接字传输。
- **协议支撑的 Emacs 与无头 CLI** — 项目本地的 `emacs/lisp-harness.el` 通过协议或兼容的 SLY/SLIME 路径渲染快照/事件/审批和旧版内省；`lisp-harness/cli` 加上 `scripts/lisp-harness` 提供安全的无头配置档案、会话/配置/schema/诊断命令、单次/交互式聊天，以及 stdio 控制服务器。
- **交互式 CLI/TUI** — 流式助手/工具事件、Ctrl-C 取消、终端审批/问题提示、权限预设、`/help`/`/session`/`/resume`/`/model`/`/permissions`/`/skills`/`/compact`/`/quit` 命令，以及基于相同控制事件的全屏 TUI 门面。
- **外部 MCP 与 LSP 集成** — `lisp-harness/integrations` 将 MCP stdio/Streamable HTTP 服务器和本地 LSP 语言服务器作为普通注册工具连接。MCP 发现会校验 schema、过滤允许/拒绝列表、支持懒加载、资源和指令提示词段落；LSP 增加定义/引用/符号/诊断工具，并带有工作区根路径授权。外部参数/结果不受信任、有界、可取消，并通过 M11 管道和 M10 溢出/制品服务进行审计。
- **分离的系统** — 工具、LLM、提供方、智能体、会话、编排、控制、集成、示例插件和测试都是独立的 ASDF 系统，依赖链从内核向上单向延伸，体现了预期的解耦。

## 文档

- [English README](README.md)
- [架构](docs/architecture.md)
- [架构决策](docs/architecture-decisions.md)
- [RFC 索引（English + 中文）](docs/rfcs/README.md)
- [RFC 术语表（English + 中文）](docs/rfcs/glossary.md)
- [用户指南（中文）](docs/user-guide.md)
- [验收指南](docs/acceptance.md)
- [性能与稳定性基线](docs/performance.md)
- [错误码](docs/error-codes.md)
- [可观测性](docs/observability.md)
- [发布说明](docs/release-notes.md)
- [路线图](docs/roadmap.md)
- [编码智能体规则](AGENTS.md)

## 当前限制

- 具体提供方适配器需要外部 `curl` 可执行文件（默认 `/usr/bin/curl`）；除 curl 自身环境外没有原生 Lisp HTTP/TLS 栈或代理配置，且流式传输使用 HTTP/1.1。
- DeepSeek Messages 和 OpenAI 兼容聊天补全是仅有的具体线路适配器。提供方请求为单次尝试；重试策略和持久化尝试计数仍位于 LLM/智能体层。模型能力目录仅供参考，不会修改线路负载。
- 提供方配置为程序化 plist、直接构造器或安全 S 表达式配置档案；尚无通用设置/环境覆盖解析器，也没有操作系统钥匙串/密钥管理器凭据提供方。解析出的密钥在一次请求或流期间临时保存在内存中，并从错误/诊断中脱敏；看似认证头的任意自定义头会被拒绝。
- LLM 消息内容块已通过 M25.2 附件支持用户侧图像/文件请求块，并支持 DeepSeek 与 OpenAI 兼容载荷转换。DeepSeek 推理块不会回放到 API，因为未建模提供方签名。
- 控制协议事件投递是在有界内存事件环上通过游标轮询（`follow`/订阅）进行的；落后于保留事件的客户端必须请求新的快照（`resync-required`）。实时运行/审批/问题和事件历史属于主机进程状态，主机重启后不会重新水合；持久化会话和会话日志仍保留在会话后端。
- 本地身份验证是每次请求都会校验的 bearer 令牌；stdio 和回环 TCP 传输仅供本地使用（套接字服务器绑定 `127.0.0.1` 并拒绝其他地址），无 TLS 或多用户授权。ACP 与 SDK stdio 适配器已实现为本地信任适配器，并在内部向控制主机认证；可选的 Web Remote API（HTTP/WebSocket/SSE）尚未实现，远程控制客户端为单用户回环/隧道式客户端。
- Emacs 内省和审批缓冲区是由命令（`g`）刷新的纯只读文本；没有实时推送监视器、结构化控件或补全 UI。默认的 SLY/SLIME 桥在镜像中求值 `control-default-call`，而测试/自定义客户端可以注入 `lisp-harness-protocol-transport-function`。Elisp ERT 检查使用注入的传输，不会启动实时 SLY/SLIME 服务器集成测试。
- 无头 CLI 配置档案是用于会话目录、插件描述符、提供方配置、运行时工作区/沙箱/上下文/Web 设置、MCP/LSP 服务器和工具过滤器的安全 S 表达式文件；不接受提供方原始密钥，有效配置转储会对环境变量/头值脱敏，加载插件会执行受信任的 ASDF 代码。M19/M20/M21 将组装好的运行时、内置文件系统/shell/Web/交互工具、MCP/LSP 工具以及流式/审批/TUI 流程接入 `run`/`chat`/`serve`；目前仍无守护进程化/配置迁移。内置 `bash` 是高风险操作并需要审批：交互式终端会提示，非交互式运行自动拒绝，程序化调用方可注入运行时审批钩子。TUI 门面在 ANSI 全屏 shell 中逐行读取输入（已暴露历史/斜杠补全助手；未实现原始模式按键导航）。文件系统写入限制在工作区内，风险中等。CLI 包装器每次调用都会启动 SBCL，并期望仓库 ASDF 系统可用。
- MCP 集成覆盖 stdio 和 Streamable HTTP（JSON 或 SSE），支持初始化协议协商、分页工具/资源/提示词发现、工具调用、服务器指令、提示词、资源订阅、elicitation、sampling、roots，以及 OAuth bearer/客户端凭据/刷新授权。剩余限制：不支持 HTTP 服务器发起的回调（elicitation/sampling/roots）并采用失败关闭（仅 stdio）；OAuth 未实现交互式浏览器授权码/PKCE、元数据发现，或超出进程内存的令牌持久化；订阅捕获读取响应时遇到的通知，或通过显式 ping 轮询获取（空闲客户端没有后台读取器推送）；除非配置了处理器/提供方，否则 sampling 被禁用，且仅支持文本内容；elicitation 支持扁平原始类型 schema，并需要问题钩子或处理器（否则拒绝）；MCP roots 为显式配置的根；stdio 子进程要求绝对路径的现有命令/目录和显式环境。MCP 工具仅通过管理器注册暴露，并仍受守卫管道约束；eager 服务器将启动失败记录到诊断而不是中止其他服务器，lazy 服务器按需安装加载器工具。
- LSP 集成仅支持 stdio，覆盖定义、引用、文档符号、工作区符号、拉取式诊断、文档同步、格式化、重命名以及代码操作/命令。工作区编辑的文件创建/重命名/删除操作会被拒绝；仅支持 UTF-16 位置；推送式诊断/补全和非 stdio 传输仍不受支持；服务器的 `workspace/applyEdit` 请求仅通过显式提供的处理器应用（例如代码操作命令路径），否则返回 `applied: false`。工具路径必须是选定服务器规范工作区根下的现有文件，应用类工具需要中风险审批以及读/写根，外部语言服务器进程是受信任的已配置可执行文件。
- 技能是本地属性列表描述符（`skill.sexp`，含内联或裸文件名的指令文件）；尚不支持 Markdown front-matter 解析器或技能参数 schema。
- 工作流执行是顺序的、基于单一智能体工厂的，不进行分支/并行；智能体工厂调用方必须构造新的智能体。持久化工作流运行/步骤状态会在携带会话/事件日志运行时记录为扩展事件（M15/M23），但重启后不会有守护进程自动重新水合活跃运行。
- 子代理上下文仅复制父提供方注册表；工具、诊断和其他上下文服务必须在子代理规格上显式配置。
- 批量 `run-subagent-tasks` API 是顺序的（无并发），而受管子代理 API 提供异步等待/取消/中断。工具预算耗尽可能以智能体工具错误观察加上 `budget-exceeded-p`/Trace 条件呈现，而不是立即中止智能体循环。
- 工具权限、守卫、沙箱策略和边界由集中式执行器管道和边界助手强制执行。绕过这些助手的进程内处理器仍以宿主 Lisp 权限运行；OS 沙箱后端仅适用于被包装的子进程，且为尽力而为（macOS 上的 `sandbox-exec`，Linux 上的 `bwrap`/外部 Landlock 助手），Windows 受限令牌后端当前报告不可用并采用失败关闭。
- 沙箱和进程执行在进程树清理与取消方面是 SBCL 专用的（尽力使用 `/bin/ps` 发现后代进程）；非 SBCL 回退没有超时/取消进程包装。没有 CPU/内存/文件描述符或输出大小资源限制。
- 工具处理器超时使用 `sb-ext:with-timeout`；调用后失败的副作用处理器会呈现 `tool-outcome-unknown`，而不是声称副作用未发生。处理器必须显式分类为 `:parallel-safe` 才能并发运行，并行批次审计事件按工作线程收集，并在汇合后按确定性调用顺序记录。
- 智能体/提供方/工具调度是单线程的，除了可选的并行安全工具批次（SBCL 线程）；会话事件日志不是通用线程安全存储，因此并发运行的处理器不得直接追加到共享日志。
- 流式协议 v2 由具体的 DeepSeek 和 OpenAI 兼容 HTTP/SSE 适配器以及假/录制提供方实现。取消在分块边界协作式执行，或通过 `llm-stream-cancel`（终止 curl 子进程）执行；忽略取消的阻塞调用无法被抢占。流重试会重启模型步骤而不是在流中恢复，图像/文件块在块结束时以完整块到达而非增量负载。实时提供方 E2E 测试除非设置 `LISP_HARNESS_LIVE_E2E=1` 及相应 API 密钥，否则自动跳过。
- 超时强制执行使用 SBCL 的 `sb-ext:with-timeout`；其他实现当前回退为无超时。
- 智能体重试在持久化步骤边界使用单次尝试 LLM 助手（`complete-once-with-context`、`stream-once-with-context`、`stream-v2-once-with-context`）执行；独立的 `complete-with-context`/`stream-with-context` 仅在补全调用和流建立阶段保留旧版重试行为。录制的中途流故障会回放为部分事件流，随后是录制的错误。
- 流退避使用确定性指数延迟，无抖动。
- 内核关闭后无法重启；请创建新的内核实例。
- 版本字符串为数字点分组件（例如 `1.2.3`）；不支持 semver 预发布和构建元数据。
- 插件清单是本地受信任文件，加载插件系统会通过 ASDF 执行其 Lisp 代码。
- 插件替换/卸载对插件注册表状态、上下文快照、插件作用域/贡献以及旧插件重启是事务化的，但回滚无法撤销插件代码执行的任意副作用或失败的旧插件重启；此类情况会报告为 `:rollback-failed` 并附带回滚错误。插件根作用域生命周期不会跨内核重启持久化（内核无法重启）。
- 分层配置是程序化/内存中的（defaults/bundle/profile/project/local 层、schema 校验、转储、渲染器和启动诊断）；M16 增加了用于插件/提供方/会话设置的安全无头 CLI 配置文件，但没有通用内核/插件设置加载器、环境覆盖解析器或市场/模块 HMR。
- M15 编排状态通过会话日志/句柄和扩展事件持久化，但管理器/运行时注册表（子代理句柄、作业计划、解析器缓存）仅由调用方从存储的会话/事件重建；没有守护进程在重启后重新水合活跃后台作业或运行中的子代理。作业输出环是有界内存的，当调用 `run-due-jobs` 或 `job-manager-run-job` 时作业运行是同步的（没有 OS 定时器线程）；计划是内存中的。待办/计划/目标状态是同会话且建议性的；工作流仍为顺序式，带同步审批钩子，没有并行/DAG 或脚本化 PTC 引擎。扩展事件数据必须是安全的可序列化值，工作流结构化输出解析器必须返回此类值以便持久化。
- 权限根和进程允许列表在声明时规范化；在授权和 I/O 之间并发更改文件系统符号链接是进程内基于路径检查固有的残余 TOCTOU 风险。
- 审批钩子是同步的，接收模型建议的调用、规范化参数和权限声明；M16 增加了主机审批请求/决策和 Emacs 审批提示，但没有持久化审批策略存储，待处理审批是内存中的主机状态。
- 进程执行使用 SBCL 子进程启动（其他实现使用 UIOP 回退），带显式环境、不使用 shell、可取消轮询、超时强制执行和进程树清理；未强制执行资源限制（CPU/内存/文件描述符）和输出大小限制。
- M5 快照存储仍作为兼容 API 可用。M9 持久化事件会话使用每会话目录，包含可读的 S 表达式代际和日志；目前没有压缩、SQLite/FTS 后端或跨进程文件锁。写入方所有权在一个 Lisp 进程内强制执行，fsync 支持使用 SBCL `sb-posix`。
- M10 令牌估计是经提供方用量锚点校准的保守启发式方法；不是精确的模型分词器。默认压缩摘要是确定性的抽取式摘要，可通过 `summarize-compaction-region` 接缝或策略摘要器替换；未内置基于 LLM 的摘要。
- 提示词注册表和工作区指令加载器是显式的上下文组件；调用方将组装好的提示词消息和加载的指令链接入智能体。制品内容存储是内容寻址的，尚无压缩、垃圾回收或静态加密存储。
- 会话迁移支持相邻格式边（v1 快照到 v2 事件代际）；任意版本跳跃或多步迁移会被拒绝。
- 文件会话存储对元数据和工具参数使用可读 Lisp 值；原子替换保护单次保存，日志截断保护撕裂尾部，但跨 OS 进程的并发写入方未协调。
- 回放的 Trace 条件重建为 `session-replayed-condition`，保留原始类型名称、报告文本和提供方失败元数据（kind/code/request-id/status-code/retry-after），而不是原始条件实例；回放重建对话/Trace 状态，不重新执行模型或工具调用。

- M18 会话投影/搜索/错误码/诊断方法通过已配置后端读取持久化会话；CLI 投影/搜索需要带会话后端的配置档案，`diagnostics report` 需要安装内核/控制平面的配置档案。投影输出仅受会话内容限制（消息/Trace 为可选加入）；搜索是线性事件扫描，无索引，也没有跨会话搜索端点。
- OTLP 导出通过 HTTP 支持 JSON 日志、Trace 和指标（无 protobuf/gRPC 或重试/队列守护进程）；日志负载在内存中批处理并受 `--max-records` 限制，而 Trace/指标负载是由会话事件列表派生的一次同步 POST，使用序列/时间戳函数计时。端点校验要求绝对 `http(s)` URL（除非显式配置，Trace/指标派生同级 `v1/traces`/`v1/metrics` 路径）；头是显式键/值对，默认传输调用 `curl`，导出失败以类型化 `otlp-export-error` 条件 / CLI 退出码 1 呈现且不重试。Trace span 仅覆盖轮次和模型/工具步骤（没有通用工具调用 span 或分布式上下文传播）。
- `sb-cover` 插桩是 SBCL 专用的，运行时强制加载系统并执行完整测试套件（约 20 秒）；LCOV 输出仅覆盖 `src/` 系统，门禁强制的是聚合行覆盖率，而不是每文件/表达式或分支阈值。覆盖率数字会随可选跳过的测试变化，且不可跨 SBCL 版本比较。
- 发布归档是从 Git 跟踪且未被忽略的文件（`git ls-files --cached --others --exclude-standard`）生成的可复现源码 tarball，使用规范化的 mtime/所有权和 gzip `-n`；未跟踪的构建/覆盖率输出被排除。字节级可复现性依赖 GNU `tar`（回退的 `bsdtar` 为尽力而为）。独立可执行文件使用 `sb-ext:save-lisp-and-die` 保存 SBCL 镜像，是平台/架构特定的，不捆绑 Quicklisp/FiveAM，且没有代码签名/公证或安装程序。
- 性能/稳定性基线（`scripts/benchmark.lisp`）是确定性的：覆盖合成会话投影/搜索/夹具往返、带真实内置工具执行的智能体循环、运行时组装与幂等关闭、文件支撑的会话持久化/重开，以及带摘要和结构不变量的 OTLP Trace/指标派生。计时仅供参考，没有比较历史、剖析工具、内存基准或延迟 SLO 门禁；普通验收测试是离线的，不调用任何外部 LLM 或市场数据服务。可选的 `scripts/check-live-acceptance.sh` 流程是显式选择加入的例外：它需要 `LISP_HARNESS_LIVE_E2E=1`、提供方密钥，以及用户编辑过的带真实市场数据 MCP 的配置档案；运行前会打印令牌/成本警告，可选地根据用户提供的价格和会话令牌总量估算成本（仅本地估算，不是提供方发票），并在缺少选择加入门控时跳过（退出 0）。`scripts/check-market-mcp.sh` 单独校验已配置的市场数据 MCP 服务器，不发起 LLM 调用，并可选地通过守卫管道探测一个工具；MCP 进程本身可能访问网络或消耗配额，仓库不捆绑任何供应商市场数据适配器。配置档案不得包含原始密钥；用户 MCP 凭据需要环境/钥匙串管理包装器。GitHub Actions 工作流（`.github/workflows/check.yml`）镜像 `scripts/check.sh`，但需要网络访问来安装 Quicklisp/FiveAM，且尚未在托管运行器上从本次本地会话运行过。
- M19 运行时组装为每个运行时创建共享的工具执行器/注册表；并发控制主机智能体共享该执行器及其审批钩子（主机注册会替换执行器审批钩子）。MCP/LSP 启动失败按服务器隔离到 `runtime-diagnostics`；`:enabled-tools` 和 `:disabled-tools` 过滤运行时创建时存在的工具（并在创建智能体时再次过滤），而懒加载 MCP 应使用每服务器的 `:allow-tools`/`:deny-tools`。有效配置转储不会回显 MCP 环境变量/头值，但配置档案仍可能包含非秘密的字面环境/头值，插件 ASDF 代码仍被视为受信任。
- M23 编排工具在 `make-runtime` 中默认注册，并可通过 `:enabled-tools`/`:disabled-tools` 过滤；编排工具报告中等风险且不弹出审批提示，而底层文件系统/shell 操作保留各自的权限/沙箱/审批强制执行。工作流执行是顺序的（无分支/并行步骤），并依赖运行时智能体工厂；`workflow.sexp` 描述符不能编码自定义 Lisp 输出解析器（此类情况请使用 `runtime-register-workflow`）。后台作业计划存在于内存中并需显式推进（`job_run_due` 或调用方），目标/计划模式是建议性的会话状态，子代理子会话除非配置 `:subagent-session-directory`，否则使用内存后端。工作流恢复/取消依赖持久化工作流扩展事件；技能目录注入仅在目录非空时发生。角色/团队协作仅限于父子受管子代理加上任务 DAG 和父可见的子代理事件；没有单独的多智能体聊天总线。
- M25.1 外部适配器仅支持 stdio 且为本地信任：`serve acp`/`serve sdk` 使用配置档案的提供方/模型默认值，并在内部向控制主机进行身份验证（进程启动边界受信任；现有的 `serve` S 表达式传输仍需要客户端令牌）。ACP 仅支持文本提示词内容和审批-权限桥接：`session/new`/`session/load` 中非空的 `mcpServers` 会被拒绝（请通过配置档案/运行时配置 MCP），`cwd` 会被记录但不会覆盖配置档案工作区，交互式问题以不支持通知回答，且尚未实现 Web Remote API/websocket/SSE/HTTP 远程适配器。SDK JSON-RPC 通过本地 stdio 暴露控制协议；除适配器管理的主机令牌外，不实现 HTTP/TLS 或授权。
- M25.2 多模态附件是有界的本地 base64/文件负载，不是富媒体管道：默认存储界限为 8 个文件、每图像 2 MiB、每文件 1 MiB、总计 4 MiB（可配置）；支持的图像为 PNG/JPEG/GIF/WebP（不支持 SVG），存储的附件负载也会作为有界 base64 `:data` 嵌入内容块/会话日志（约 4/3 大小膨胀，且与文件支撑存储产生负载重复），除 `attachment-store-clear` 外没有驱逐机制。`read_image` 会授权/校验/存储图像并返回 JSON 元数据/定位符；它不会返回模型可见的图像块，也不执行 OCR/视觉分析。CLI 将 `--image`/`--file` 块附加到用户消息（`run`，或下一个 `chat` 提示），`--attach` 仍仅限 UTF-8 文本（4 个文件/每个 64 KiB/总计 128 KiB），ACP 提示仍仅限文本。控制 `:agent/prompt :content-blocks` 受控制线路有界字符串限制约束（针对内联 base64 数据）；进程内 CLI 路径不受此限。不带内联数据的 OpenAI 兼容文件块会回退为文本占位符。
- M25.4 高级 LSP/MCP 在 M17 集成层内增加了提示词、订阅/通知、elicitation、sampling、roots、OAuth/bearer HTTP 授权以及 LSP 文档同步/编辑工具；HTTP 服务器发起的 MCP 回调仍不受支持并采用失败关闭，通知仅为读取/ping 轮询，OAuth 仅支持配置令牌/环境变量，sampling 为选择加入且仅限文本，LSP 仍为 stdio/UTF-16 且无文件操作/推送式诊断。M25.5 模型路由/回退是提供方级且顺序的：路由不嵌套，功能 `:requires` 检查依赖建议性能力目录（缺少能力条目即不合格），流式回退仅适用于流建立（中途流故障会传播），路由尝试记录/诊断保存在内存中。远程控制客户端是单用户回环（`127.0.0.1`/`localhost`）行协议客户端，无 TLS/多用户授权；远程主机请使用 SSH 端口转发。OTLP Trace/指标派生使用确定性合成 span ID 和会话/日志时间戳，而非实时墙钟 span。
- M25.3 高级执行是受守卫的本地能力层，不是完整的 OS/桌面自动化产品：持久化终端使用 SBCL POSIX PTY/管道支持（非 SBCL/非 POSIX 主机上 PTY 不可用；管道回退始终需要 POSIX shell），终端会话在一个运行时内按 ID 共享且仅捕获文本输出（无终端仿真/屏幕模型/光标控制），等待/关闭助手使用有界休眠/协作式取消。`run_code` 仅执行外部配置的语言可执行文件（可用时默认发现 shell/Lisp/Python/Node）于子进程中；没有通向 harness 工具的实时工具回调桥，脚本是临时的、带干净 `LANG=C` 环境的工作区文件，Python/Node 的默认可用性取决于主机。浏览器/计算机使用适配器默认禁用，需受信任的程序化适配器注入——不随附 Playwright/浏览器引擎或真实 OS 输入/显示驱动；浏览器 HTTP(S) URL 校验/网络策略检查在适配器调用前进行，适配器行为本身是沙箱外受信任代码。工作树要求包含 `.git` 条目的 git 仓库（真实 `git worktree add/remove`），位于工作区相对的管理目录下并带符号链接/逃逸检查，仅跟踪当前运行时创建的条目（重启不会恢复旧条目），不会为进入的工作树重定位 git 钩子/配置或重写工作区指令，且 `worktree_create/remove` 需要高风险审批加 git 权限。macOS Seatbelt 上的沙箱化 git 操作现在显式允许写入 `/dev/null`（git 所需）。
- M24 插件管理是本地且基于复制的：`plugin add` 将包含 `plugin.sexp` 的本地目录复制到存储中（或为现有 ASDF 系统写入清单）；没有包管理器/版本求解器、市场、下载/签名校验或自动监视重载。`plugin why/doctor` 检查当前镜像中的 ASDF 可用性，工厂绑定检查要求插件包/工厂在该镜像中可读。`plugin reload` 事务化地替换已注册的内核插件（或注册未加载的插件），而 `plugin restart` 仅启动已停止的内核插件；重载仍执行受信任的 ASDF/插件代码，且无法撤销任意副作用。配置档案组合层对所有键使用替换语义，`:context`/`:web` 除外（深度合并），且组合控制键不能出现在补丁叠加层中。MCP/LSP 重载会整体重启管理器，但不会退役过期的提示词指令段落；目前没有守护进程/监视模式或配置迁移命令。
- M22 无头 NDJSON 是面向行的 stdout 输出（流式分块仅在启用流式时输出；`--json` 不是完整的双向协议）；`--attach`/`@path` 附件仅限有界 UTF-8 文本（多模态 `--image`/`--file` 块由 M25.2 单独提供；除空白分隔的 `@path` 令牌外不做 PDF 提取或 Markdown 文件引用解析），且附件路径相对于工作区目录解析（强制执行绝对路径及工作区/附加根包含检查）。会话元数据更新要求会话不被活跃智能体写句柄持有，上下文/模型诊断是只读快照。推理强度仅由 OpenAI 兼容适配器发送；DeepSeek 会拒绝。TUI 的 `@` 补全助手尚未接入原始模式按键补全。
- M19/M21 为组装好的智能体提供工作区指令和上下文治理；CLI/tui 流式输出助手/工具事件、提示审批/问题、支持协作式 Ctrl-C 取消、stdin/SBCL SIGINT 处理、权限预设和斜杠命令，但 TUI 使用行输入而非原始模式按键编辑，控制事件流仍为内存游标轮询而非推送传输。
- M20 内置工具有意保持有界且面向工作区：`glob`/`grep` 跳过符号链接并限制遍历/结果；`grep` 正则是一个小子集（`. * + ? ^ $`、转义、字符类/范围），而非完整 PCRE 引擎；`read`/`write`/`edit` 限制文件大小和输出字节；`bash` 是一次性纯 shell（无持久 PTY、作业控制，或除 `/bin/sh` 权限外的每子进程可执行文件允许列表）；`web_fetch`/`web_search` 使用可注入传输或 curl 回退并进行下载后字节有界化，仅支持 `:tavily` 作为内置搜索后端（API 密钥通过环境变量提供），并拒绝私有主机除非显式允许；`ask_user_question` 需要问题钩子（由控制主机安装），否则失败；同一运行时中的并发智能体仍共享一个工具执行器/审批/问题钩子。
