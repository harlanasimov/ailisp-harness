# RFC-0002：模型网关与提供方协议（Model Gateway and Provider Protocol）

- **Status / 状态:** Draft（草案）
- **Version / 版本:** 0.1
- **Date / 日期:** 2026-12-22
- **Depends on / 依赖:** RFC-0001 — AILisp Harness Architecture（AILisp Harness 架构）
- **Target Implementation / 目标实现:** Common Lisp / SBCL
- **Primary Runtime Model / 主要运行时模型:** CLOS + ASDF
- **Initial Providers / 初始提供方:** OpenAI-compatible APIs（OpenAI 兼容 API）、Anthropic、Google Gemini
- **Initial Transport / 初始传输层:** HTTP / SSE
- **Persistence / 持久化:** PostgreSQL（配置与运维元数据；并非每个请求都需要）

---

## 1. 摘要

本 RFC 规定 AILisp Harness 的模型网关（Model Gateway）子系统。

模型网关提供与提供方无关的接口，用于与大语言模型（Large Language Model，LLM）交互，包括：

1. 统一的消息中间表示（Message Intermediate Representation，Message IR）。
2. 文本、图像、音频、视频和结构化多模态内容。
3. 工具定义、工具调用（Tool Call）和工具结果（Tool Result）。
4. 流式响应事件协议。
5. 提供方适配器（Provider Adapter）抽象。
6. 模型能力发现与归一化（normalization）。
7. 模型路由器（Model Router）与路由策略。
8. 重试、超时、取消和回退（fallback）语义。
9. 令牌（Token）用量、成本核算与请求可观测性。
10. 提供方特定扩展，同时不将提供方细节泄漏到智能体运行时（Agent Runtime）中。

首要架构目标是防止智能体运行时、工具运行时（Tool Runtime）和工作流运行时（Workflow Runtime）依赖任何特定的模型提供方或 API 协议。

所有提供方交互 MUST（必须）经由模型网关。

模型网关 MUST 保留下游智能体运行时所需的语义信息，同时允许提供方特定的协议差异在提供方适配器内部处理。

---

## 2. 目标

实现 MUST 提供：

- 稳定且与提供方无关的请求和响应模型。
- 对 system、developer、user、assistant 和 tool 消息的一致表示。
- 显式的多模态内容表示。
- 统一的工具调用协议。
- 统一的流式事件模型。
- 对同步和异步模型请求的支持。
- 提供方能力发现。
- 通过可配置路由策略进行模型选择。
- 提供方回退与受控重试。
- 请求取消与超时传播。
- 令牌用量与成本报告。
- 结构化错误分类。
- 可扩展的提供方特定功能。
- 可使用 mock 传输层进行测试的提供方适配器。

实现 SHOULD（应当）支持：

- OpenAI 兼容 API。
- Anthropic Messages API。
- Google Gemini API。
- 本地推理服务器。
- OpenAI 兼容的本地端点，例如 llama.cpp server 和 vLLM。
- 未来与模型服务系统及自定义推理后端的集成。

---

## 3. 非目标

模型网关不负责：

- 智能体规划与推理循环。
- 工具执行。
- 多智能体（Multi-Agent）调度。
- 长期记忆管理。
- 提示词工程（Prompt Engineering）策略。
- 自动对话摘要。
- 训练或微调模型。
- GPU 调度。
- 模型权重管理。
- 提供方账户计费管理。

这些职责属于其他子系统。

模型网关 MUST NOT（不得）自行执行工具调用。它仅对工具调用请求进行归一化，并将其返回给智能体运行时。

---

## 4. 架构概览

### 4.1 高层架构

```text
                 Agent Runtime
                       |
                       v
              +------------------+
              |  Model Gateway   |
              +------------------+
                       |
          +------------+------------+
          |                         |
          v                         v
   Request Pipeline           Model Router
          |                         |
          |                  Routing Policy
          |                         |
          +------------+------------+
                       |
                       v
               Provider Adapter
                       |
          +------------+------------+
          |            |            |
          v            v            v
       OpenAI      Anthropic     Gemini
       Adapter      Adapter      Adapter
          |            |            |
          v            v            v
       HTTP/SSE     HTTP/SSE     HTTP/SSE
```

### 4.2 内部处理流水线

每个模型请求 MUST 遵循以下逻辑流水线：

```text
Agent Request
     |
     v
Validate Request
     |
     v
Normalize Message IR
     |
     v
Resolve Model Specification
     |
     v
Resolve Routing Policy
     |
     v
Select Provider Adapter
     |
     v
Validate Capabilities
     |
     v
Serialize Provider Request
     |
     v
Execute HTTP Request
     |
     v
Parse Provider Response
     |
     v
Normalize Response IR
     |
     v
Return Response / Stream Events
```

该流水线 MAY（可以）包含用于以下目的的中间件：

- 请求日志记录。
- 追踪（Tracing）。
- 令牌估算。
- 成本估算。
- 限流（Rate Limiting）。
- 缓存。
- 请求转换。
- 策略强制执行。

中间件 MUST NOT 静默改变请求的语义含义。

### 4.3 包组织

初始 ASDF 系统 SHOULD 采用以下组织方式：

```text
ailisp-harness-models/
├── package.lisp
├── models.asd
│
├── ir/
│   ├── messages.lisp
│   ├── content.lisp
│   ├── multimodal.lisp
│   ├── tools.lisp
│   ├── responses.lisp
│   └── usage.lisp
│
├── protocol/
│   ├── stream-events.lisp
│   ├── errors.lisp
│   ├── capabilities.lisp
│   └── serialization.lisp
│
├── gateway/
│   ├── gateway.lisp
│   ├── middleware.lisp
│   ├── request-context.lisp
│   └── execution.lisp
│
├── providers/
│   ├── adapter.lisp
│   ├── registry.lisp
│   ├── openai/
│   │   ├── adapter.lisp
│   │   ├── request.lisp
│   │   ├── response.lisp
│   │   └── streaming.lisp
│   ├── anthropic/
│   ├── gemini/
│   └── openai-compatible/
│
├── routing/
│   ├── router.lisp
│   ├── policies.lisp
│   ├── selection.lisp
│   ├── fallback.lisp
│   └── health.lisp
│
├── transport/
│   ├── http-client.lisp
│   ├── sse.lisp
│   ├── cancellation.lisp
│   └── timeout.lisp
│
├── observability/
│   ├── metrics.lisp
│   ├── tracing.lisp
│   └── cost.lisp
│
└── tests/
    ├── ir-tests.lisp
    ├── adapter-tests.lisp
    ├── streaming-tests.lisp
    ├── routing-tests.lisp
    └── integration-tests.lisp
```

确切的目录布局 MAY 演进，但本 RFC 定义的包边界与依赖规则 MUST 保持不变。

---

## 5. 核心设计原则

### 5.1 提供方独立性

智能体运行时 MUST 仅依赖 Message IR 和模型网关接口。

它 MUST NOT 依赖：

- OpenAI 特定的消息结构。
- Anthropic 特定的内容块。
- Gemini 特定的请求对象。
- 提供方特定的 HTTP 响应格式。
- 提供方特定的流式事件名称。

### 5.2 有损感知的归一化（Loss-Aware Normalization）

各提供方 API 在语义上并不完全相同。

归一化 MUST NOT 假装每个提供方特性都存在等价表示。

网关 MUST：

1. 归一化通用能力。
2. 在扩展字段中保留受支持的提供方特定信息。
3. 显式报告不支持的特性。
4. 当无法保留必需的语义时拒绝请求。
5. 避免静默丢弃工具调用、多模态或响应格式信息。

### 5.3 关注点分离（Separation of Concerns）

以下职责 MUST 保持相互分离：

| 组件 | 职责 |
|---|---|
| Message IR | 规范化的内部消息表示 |
| Provider Adapter | 提供方协议转换 |
| Transport | HTTP、SSE、连接管理 |
| Model Gateway | 请求执行与归一化 |
| Model Router | 提供方/模型选择 |
| Agent Runtime | 对话循环与推理 |
| Tool Runtime | 实际的工具执行 |
| Observability | 指标、追踪、用量、成本 |

### 5.4 显式能力

模型的能力 MUST 被显式表示。

网关 MUST NOT 仅凭模型名称推断其对图像输入、音频生成、工具调用或结构化输出的支持。

---

# 6. 消息中间表示

## 6.1 设计

Message IR 是模型对话的规范化内部表示。

它 MUST 支持：

- 多种消息角色。
- 一条消息中的多个内容块。
- 文本与多模态内容。
- 工具调用与工具结果。
- 元数据。
- 提供方扩展。
- 稳定的消息标识符。

Message IR MUST 独立于提供方特定的序列化格式。

## 6.2 Message 类

```lisp
(defclass message ()
  ((id
    :initarg :id
    :reader message-id)

   (role
    :initarg :role
    :reader message-role)

   (content
    :initarg :content
    :accessor message-content)

   (name
    :initarg :name
    :initform nil
    :reader message-name)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor message-metadata)

   (extensions
    :initarg :extensions
    :initform nil
    :accessor message-extensions)))
```

支持的角色：

```lisp
(:system
 :developer
 :user
 :assistant
 :tool)
```

创建消息时 MUST 校验角色。

除非使用显式扩展机制，否则 MUST 拒绝未知角色。

`message-content` MUST 返回内容块序列，而不是任意提供方特定的 JSON 对象。

## 6.3 消息元数据

元数据 MAY 包含：

- 会话 ID（Conversation ID）。
- 父消息 ID（Parent message ID）。
- 关联 ID（Correlation ID）。
- 创建时间戳。
- 来源组件。
- 工具执行 ID。
- 智能体 ID。
- 任务 ID。
- 内部注解。

提供方特定的元数据 MUST 存储在带命名空间的扩展键下。

示例：

```lisp
(make-instance 'message
  :id "msg-001"
  :role :user
  :content
  (list
   (make-text-part "Explain this architecture.")))
```

## 6.4 内容块协议

所有内容块 MUST 继承自 `content-part`。

```lisp
(defclass content-part ()
  ((metadata
    :initarg :metadata
    :initform nil
    :reader content-part-metadata)

   (extensions
    :initarg :extensions
    :initform nil
    :reader content-part-extensions)))
```

以下 content-part 类型 MUST 受支持：

```text
text-part
image-part
audio-part
video-part
document-part
json-part
refusal-part
untrusted-text-part
tool-call
tool-result
```

并非每个提供方都支持每一种内容类型。

## 6.5 文本内容

```lisp
(defclass text-part (content-part)
  ((text
    :initarg :text
    :reader text-part-text)))
```

构造函数：

```lisp
(defun make-text-part (text &key metadata extensions)
  ...)
```

文本内容 MUST 表示为 Unicode 字符串。

网关 MUST NOT 假定文本内容为 ASCII。

## 6.6 图像内容

```lisp
(defclass image-part (content-part)
  ((source
    :initarg :source
    :reader image-part-source)

   (mime-type
    :initarg :mime-type
    :initform nil
    :reader image-part-mime-type)

   (detail
    :initarg :detail
    :initform :auto
    :reader image-part-detail)))
```

图像源类型：

```lisp
(:url
 :base64
 :file-reference
 :binary-reference)
```

源表示 SHOULD 实现为独立的类层次结构：

```lisp
(defclass media-source () ())

(defclass url-source (media-source)
  ((uri :initarg :uri :reader source-uri)))

(defclass base64-source (media-source)
  ((data :initarg :data :reader source-data)))

(defclass file-reference-source (media-source)
  ((file-id :initarg :file-id :reader source-file-id)))

(defclass binary-reference-source (media-source)
  ((object-id :initarg :object-id
              :reader source-object-id)))
```

网关 SHOULD 避免在普通消息元数据中嵌入大型二进制载荷。

二进制数据 SHOULD 存储在 Blob Store 或外部对象存储中，由 Message IR 持有引用。

## 6.7 音频内容

音频输入与输出 MUST 被显式表示。

```lisp
(defclass audio-part (content-part)
  ((source
    :initarg :source
    :reader audio-part-source)

   (mode
    :initarg :mode
    :reader audio-part-mode)

   (format
    :initarg :format
    :initform nil
    :reader audio-part-format)

   (transcript
    :initarg :transcript
    :initform nil
    :reader audio-part-transcript)

   (duration
    :initarg :duration
    :initform nil
    :reader audio-part-duration)

   (speaker-id
    :initarg :speaker-id
    :initform nil
    :reader audio-part-speaker-id)))
```

支持的模式：

```lisp
(:input
 :output
 :transcription
 :perception
 :speech-generation
 :text-audio)
```

音频格式 MAY 包括：

- WAV。
- MP3。
- PCM。
- Opus。
- FLAC。
- 提供方特定的编码格式。

适配器 MUST 区分原始音频、音频转写（transcription）与生成的语音。

## 6.8 视频内容

视频 MUST 表示为由带时间戳的帧组成的序列。

```lisp
(defclass video-part (content-part)
  ((frames
    :initarg :frames
    :reader video-part-frames)

   (duration
    :initarg :duration
    :initform nil
    :reader video-part-duration)))
```

每一帧 MUST 包含：

- 时间戳。
- 图像内容或图像引用。
- 可选的元数据。

```lisp
(defclass video-frame ()
  ((timestamp
    :initarg :timestamp
    :reader video-frame-timestamp)

   (image
    :initarg :image
    :reader video-frame-image)))
```

当提供方不支持原生视频时，网关 MAY 通过帧提取来支持视频输入。

此类转换 MUST 是显式且可观测的。

## 6.9 文档内容

```lisp
(defclass document-part (content-part)
  ((source
    :initarg :source
    :reader document-part-source)

   (mime-type
    :initarg :mime-type
    :reader document-part-mime-type)

   (filename
    :initarg :filename
    :initform nil
    :reader document-part-filename)

   (text-extraction
    :initarg :text-extraction
    :initform nil
    :reader document-part-text-extraction)))
```

网关 MUST 区分：

1. 原始文档字节。
2. 文档引用。
3. 提取出的文档文本。

当提供方适配器实际上使用的是文本提取时，它 MUST NOT 声称支持原生文档。

## 6.10 结构化 JSON 内容

```lisp
(defclass json-part (content-part)
  ((value
    :initarg :value
    :reader json-part-value)

   (schema
    :initarg :schema
    :initform nil
    :reader json-part-schema)))
```

JSON 值 MUST 能够使用所配置的 JSON 库进行序列化。

JSON Schema 校验 SHOULD 在提供方请求序列化之前以及结构化响应解析之后进行。

## 6.11 拒答与不受信任内容

```lisp
(defclass refusal-part (content-part)
  ((text
    :initarg :text
    :reader refusal-part-text)))

(defclass untrusted-text-part (content-part)
  ((text
    :initarg :text
    :reader untrusted-text-part-text)

   (source
    :initarg :source
    :initform nil
    :reader untrusted-text-source)))
```

MUST 保留受信任指令与不受信任外部内容之间的区分。

网关 MUST NOT 自动将不受信任内容提升为 system 或 developer 指令。

---

# 7. 工具调用协议

## 7.1 工具定义

工具定义描述可调用的能力。

它们不执行工具。

```lisp
(defclass tool-definition ()
  ((name
    :initarg :name
    :reader tool-definition-name)

   (description
    :initarg :description
    :reader tool-definition-description)

   (input-schema
    :initarg :input-schema
    :reader tool-definition-input-schema)

   (strict
    :initarg :strict
    :initform nil
    :reader tool-definition-strict)

   (metadata
    :initarg :metadata
    :initform nil
    :reader tool-definition-metadata)))
```

工具定义 MUST 使用与提供方无关的 JSON Schema 表示。

初始实现 SHOULD 支持一个有文档说明的 JSON Schema 子集，并在需要严格校验时显式拒绝不支持的 schema 特性。

## 7.2 工具调用

```lisp
(defclass tool-call (content-part)
  ((id
    :initarg :id
    :reader tool-call-id)

   (name
    :initarg :name
    :reader tool-call-name)

   (arguments
    :initarg :arguments
    :reader tool-call-arguments)

   (status
    :initarg :status
    :initform :pending
    :accessor tool-call-status)

   (metadata
    :initarg :metadata
    :initform nil
    :reader tool-call-metadata)))
```

参数 MUST 表示为已解析的结构化数据。

网关 MUST 区分：

- 流式传输期间的原始部分 JSON。
- 已完成的 JSON 参数。
- 已校验的工具参数。

在工具调用的参数被完整组装并校验之前，MUST NOT 认为该工具调用可执行。

## 7.3 工具结果

```lisp
(defclass tool-result (content-part)
  ((tool-call-id
    :initarg :tool-call-id
    :reader tool-result-call-id)

   (name
    :initarg :name
    :initform nil
    :reader tool-result-name)

   (content
    :initarg :content
    :reader tool-result-content)

   (is-error
    :initarg :is-error
    :initform nil
    :reader tool-result-error-p)

   (metadata
    :initarg :metadata
    :initform nil
    :reader tool-result-metadata)))
```

工具结果 MUST 引用对应的工具调用 ID。

智能体运行时负责执行工具并将结果插入对话中。

## 7.4 工具选择（Tool Choice）

请求 MUST 支持：

```lisp
(:auto
 :none
 :required
 (:tool "tool-name"))
```

语义：

- `:auto`：模型可以调用工具，也可以不调用工具。
- `:none`：模型 MUST NOT 调用工具。
- `:required`：在提供方支持时，模型 MUST 产生一次工具调用。
- `(:tool name)`：在提供方支持强制工具选择时，模型 MUST 选择指定的工具。

如果提供方无法保留所请求的工具选择语义，适配器 MUST 返回不支持能力的错误。

## 7.5 工具调用生命周期

```text
Agent Runtime
     |
     v
Model Gateway
     |
     v
Provider Model
     |
     v
Tool Call Response
     |
     v
Normalize Tool Call
     |
     v
Agent Runtime
     |
     v
Tool Runtime Authorization
     |
     v
Tool Execution
     |
     v
Tool Result Message
     |
     v
Model Gateway
```

网关 MUST NOT 自动执行返回的工具调用。

---

# 8. 模型请求与响应

## 8.1 模型请求

```lisp
(defclass model-request ()
  ((messages
    :initarg :messages
    :reader request-messages)

   (model
    :initarg :model
    :initform nil
    :reader request-model)

   (tools
    :initarg :tools
    :initform nil
    :reader request-tools)

   (tool-choice
    :initarg :tool-choice
    :initform :auto
    :reader request-tool-choice)

   (response-format
    :initarg :response-format
    :initform :text
    :reader request-response-format)

   (sampling
    :initarg :sampling
    :initform nil
    :reader request-sampling)

   (limits
    :initarg :limits
    :initform nil
    :reader request-limits)

   (modalities
    :initarg :modalities
    :initform nil
    :reader request-modalities)

   (metadata
    :initarg :metadata
    :initform nil
    :reader request-metadata)

   (extensions
    :initarg :extensions
    :initform nil
    :reader request-extensions)))
```

## 8.2 采样参数

采样参数 MUST 以独立于提供方请求格式的方式表示。

支持的参数：

```lisp
(defstruct sampling-parameters
  temperature
  top-p
  top-k
  frequency-penalty
  presence-penalty
  seed
  stop-sequences
  logprobs
  logit-bias)
```

适配器 MUST 校验参数兼容性。

例如，如果提供方不支持 `top-k`，适配器 MUST NOT 静默丢弃该参数。

所配置的策略 MAY 允许显式声明的有损转换，但这些转换 MUST 可观测。

## 8.3 请求限制

```lisp
(defstruct request-limits
  max-output-tokens
  max-input-tokens
  timeout
  max-retries
  max-cost
  max-tool-calls)
```

网关 MUST 区分输入令牌限制与输出令牌限制。

提供方特定的令牌参数名称 MUST 由适配器处理。

## 8.4 响应格式

支持的响应格式：

```lisp
(:text
 :json
 (:json-schema schema))
```

网关 MUST 区分：

- JSON 模式。
- JSON Schema 约束输出。
- 恰好包含 JSON 的纯文本输出。

## 8.5 模型响应

```lisp
(defclass model-response ()
  ((id
    :initarg :id
    :reader response-id)

   (model
    :initarg :model
    :reader response-model)

   (provider
    :initarg :provider
    :reader response-provider)

   (message
    :initarg :message
    :reader response-message)

   (finish-reason
    :initarg :finish-reason
    :reader response-finish-reason)

   (usage
    :initarg :usage
    :initform nil
    :reader response-usage)

   (latency
    :initarg :latency
    :initform nil
    :reader response-latency)

   (metadata
    :initarg :metadata
    :initform nil
    :reader response-metadata)

   (extensions
    :initarg :extensions
    :initform nil
    :reader response-extensions)))
```

支持的结束原因（finish reasons）：

```lisp
(:stop
 :length
 :tool-calls
 :content-filter
 :refusal
 :cancelled
 :error
 :unknown)
```

原始提供方结束原因 SHOULD 保留在响应扩展中。

## 8.6 用量（Usage）

```lisp
(defstruct token-usage
  input-tokens
  output-tokens
  total-tokens
  cached-input-tokens
  reasoning-tokens
  audio-input-tokens
  audio-output-tokens
  image-input-tokens
  estimated-p)
```

令牌用量 MUST 区分提供方实际报告的用量与本地估算的用量。

当用量值为估算值时，`estimated-p` 字段 MUST 为 true。

缺失值 MUST 保持为 NIL，而不是表示为零。

---

# 9. 流式事件协议

## 9.1 设计

流式传输 MUST 建模为归一化事件的序列。

网关 MUST NOT 向智能体运行时暴露提供方特定的 SSE 事件名称。

事件协议 MUST 支持：

- 文本生成。
- 显式支持时的推理或辅助内容。
- 工具调用生成。
- 工具参数增量（delta）。
- 多模态输出。
- 用量信息。
- 完成。
- 错误。
- 取消。

## 9.2 流事件基类

```lisp
(defclass stream-event ()
  ((request-id
    :initarg :request-id
    :reader event-request-id)

   (sequence
    :initarg :sequence
    :reader event-sequence)

   (timestamp
    :initarg :timestamp
    :reader event-timestamp)

   (metadata
    :initarg :metadata
    :initform nil
    :reader event-metadata)))
```

每个事件 MUST 在其所属流中包含单调递增的序列号。

## 9.3 事件类型

以下事件类型 MUST 被定义：

```text
stream-start
message-start
content-start
text-delta
reasoning-delta
tool-call-start
tool-call-delta
tool-call-complete
audio-delta
audio-transcript-delta
video-frame
content-end
message-end
usage-update
stream-end
stream-error
stream-cancelled
```

## 9.4 事件语义

| 事件 | 含义 |
|---|---|
| stream-start | 提供方流已建立 |
| message-start | 一条消息已开始 |
| content-start | 一个内容块已开始 |
| text-delta | 增量文本输出 |
| reasoning-delta | 可选的推理相关输出 |
| tool-call-start | 一次工具调用已开始 |
| tool-call-delta | 部分工具调用参数 |
| tool-call-complete | 完整的工具调用已可用 |
| audio-delta | 音频输出分块 |
| audio-transcript-delta | 增量转写文本 |
| video-frame | 已接收视频帧 |
| content-end | 当前内容块已完成 |
| message-end | 当前消息已完成 |
| usage-update | 用量信息已更新 |
| stream-end | 流已成功完成 |
| stream-error | 流失败 |
| stream-cancelled | 流已取消 |

仅当提供方显式暴露此类内容且相关策略允许使用时，才 MUST 发出 `reasoning-delta`。

网关 MUST NOT 伪造推理内容。

## 9.5 事件类定义

```lisp
(defclass text-delta-event (stream-event)
  ((text
    :initarg :text
    :reader event-text)

   (content-index
    :initarg :content-index
    :reader event-content-index)))
```

```lisp
(defclass tool-call-delta-event (stream-event)
  ((tool-call-id
    :initarg :tool-call-id
    :reader event-tool-call-id)

   (name
    :initarg :name
    :initform nil
    :reader event-tool-name)

   (arguments-delta
    :initarg :arguments-delta
    :reader event-arguments-delta)))
```

```lisp
(defclass usage-update-event (stream-event)
  ((usage
    :initarg :usage
    :reader event-usage)))
```

```lisp
(defclass stream-error-event (stream-event)
  ((error
    :initarg :error
    :reader event-error)))
```

其他事件类 SHOULD 遵循相同的结构。

## 9.6 流接口

网关 MUST 暴露与提供方无关的流接口。

```lisp
(defclass model-stream ()
  ((request-id
    :initarg :request-id
    :reader stream-request-id)

   (state
    :initarg :state
    :initform :created
    :accessor stream-state)

   (cancel-function
    :initarg :cancel-function
    :initform nil
    :accessor stream-cancel-function)

   (metadata
    :initarg :metadata
    :initform nil
    :reader stream-metadata)))
```

公共 API：

```lisp
(defgeneric stream-next (stream))

(defgeneric cancel-stream (stream &key reason))

(defgeneric close-stream (stream))
```

`stream-next` MUST 返回：

```lisp
(values event present-p)
```

当流已完成时，`present-p` MUST 为 NIL。

当流失败时，`stream-next` MUST 发出类型化的网关条件（condition）。

流 MUST 在正常完成、取消或失败后被关闭。

## 9.7 流式不变量

以下不变量 MUST 成立：

1. `stream-start` MUST 出现在内容事件之前。
2. 事件序列号 MUST 单调递增。
3. `stream-end`、`stream-error` 和 `stream-cancelled` 是终止事件。
4. MUST 恰好发出一个终止事件。
5. 在终止事件之后，不得再发出任何内容事件。
6. 工具参数增量 MUST 保持其原始顺序。
7. 在解析与组装完成之前，MUST NOT 将工具调用作为完整调用暴露。
8. 流取消 MUST 尽可能传播到底层传输层。
9. 传输层故障 MUST 终止归一化后的流。
10. 即使消费者停止读取流，也 MUST 执行资源清理。

## 9.8 背压（Backpressure）

初始实现 SHOULD 使用有界流缓冲区。

当消费者无法跟上时：

- 生产者在安全时 SHOULD 阻塞。
- 生产者 MUST NOT 静默丢弃工具调用参数事件。
- 生产者 MUST NOT 静默重排文本或音频分块。
- 所配置的溢出策略 MAY 以背压错误终止流。

网关 SHOULD 避免创建无界的内存事件队列。

---

# 10. 多模态协议

## 10.1 一般原则

多模态内容 MUST 通过同一个 Message IR 表示。

网关 MUST 区分：

- 输入模态。
- 输出模态。
- 双向模态。
- 提供方原生模态支持。
- 经网关转换的模态支持。

## 10.2 模态枚举

```lisp
(:text
 :image
 :audio
 :video
 :document
 :spatial
 :structured-json)
```

请求的 `modalities` 字段描述所请求的输出模态。

输入模态由消息内容推导而来。

## 10.3 空间与结构化数据

初始实现 MAY 为空间数据定义一种扩展协议：

```text
vector3
rotation3
pose3
joint-state
trajectory
actor-state
```

当需要结构化表示时，这些数据 MUST NOT 被编码为普通文本。

## 10.4 多模态能力协商

在序列化之前，网关 MUST 校验所选模型是否支持所请求的输入与输出模态。

提供方适配器 MUST 报告支持属于以下哪种情况：

```lisp
(:native
 :transformed
 :unsupported
 :unknown)
```

` :transformed` 表示网关或适配器执行显式转换。

转换 MUST 记录在响应或请求元数据中。

## 10.5 媒体大小与安全

网关 MUST 针对以下项目强制执行可配置的限制：

- 最大图像大小。
- 最大音频大小。
- 最大文档大小。
- 最大视频时长。
- 最大帧数。
- 最大多模态载荷总量。

外部媒体 URL MUST 被视为不受信任的输入。

在未经配置的媒体获取安全策略的情况下，适配器 MUST NOT 自动检索任意 URL。

---

# 11. 提供方适配器架构

## 11.1 提供方适配器基类

每个提供方实现 MUST 继承自 `provider-adapter`。

```lisp
(defclass provider-adapter ()
  ((provider-id
    :initarg :provider-id
    :reader adapter-provider-id)

   (configuration
    :initarg :configuration
    :reader adapter-configuration)

   (transport
    :initarg :transport
    :reader adapter-transport)

   (state
    :initarg :state
    :initform :initialized
    :accessor adapter-state)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor adapter-metadata)))
```

## 11.2 必需的泛型函数

```lisp
(defgeneric adapter-initialize (adapter))

(defgeneric adapter-start (adapter))

(defgeneric adapter-stop (adapter))

(defgeneric adapter-health (adapter))

(defgeneric adapter-list-models (adapter))

(defgeneric adapter-model-info (adapter model-id))

(defgeneric adapter-capabilities (adapter model-id))

(defgeneric adapter-normalize-request (adapter request model-info))

(defgeneric adapter-serialize-request (adapter request model-info))

(defgeneric adapter-parse-response (adapter raw-response request-context))

(defgeneric adapter-parse-stream-event (adapter raw-event request-context))

(defgeneric adapter-complete (adapter request model-info))

(defgeneric adapter-stream-complete (adapter request model-info))
```

网关 MUST 通过公共适配器协议调用这些方法。

## 11.3 可选的泛型函数

```lisp
(defgeneric adapter-estimate-tokens (adapter request model-info))

(defgeneric adapter-estimate-cost (adapter request model-info))

(defgeneric adapter-cancel-request (adapter request-context))

(defgeneric adapter-refresh-models (adapter))

(defgeneric adapter-provider-metadata (adapter))
```

可选方法 MUST 具有文档化的默认行为。

## 11.4 适配器职责

提供方适配器 MUST：

1. 将 Message IR 转换为提供方请求格式。
2. 校验提供方特定的参数约束。
3. 将提供方响应转换为模型响应。
4. 将提供方流事件转换为归一化事件。
5. 暴露模型能力。
6. 归一化提供方错误。
7. 保留相关的提供方元数据。
8. 通过配置的凭据处理身份认证。
9. 遵守请求超时与取消。
10. 避免向智能体运行时暴露提供方特定的对象。

适配器 MUST NOT：

- 执行智能体逻辑。
- 执行工具。
- 执行路由。
- 存储长期对话状态。
- 修改全局运行时状态。

## 11.5 提供方注册

```lisp
(defclass provider-registry ()
  ((adapters
    :initform (make-hash-table :test #'equal)
    :reader registry-adapters)))
```

公共 API：

```lisp
(defgeneric register-provider (registry adapter))

(defgeneric unregister-provider (registry provider-id))

(defgeneric find-provider (registry provider-id))

(defgeneric list-providers (registry))
```

提供方 ID MUST 在运行时上下文（Runtime Context）内唯一。

注册表 SHOULD 限定在运行时上下文作用域内，而不是全局进程状态。

## 11.6 OpenAI 兼容适配器

初始实现 SHOULD 提供一个 OpenAI 兼容适配器。

它 SHOULD 支持可配置的：

- 基础 URL（Base URL）。
- API 密钥。
- API 密钥请求头。
- Chat Completions 端点。
- Responses 端点（如果可用）。
- 模型标识符。
- 请求超时。
- HTTP 代理。
- 附加请求头。

“OpenAI 兼容”MUST 被视为一个协议兼容性类别，而不能作为每个服务器都实现相同语义的证明。

适配器 MUST 使用显式的协议配置文件（protocol profile）。

示例：

```lisp
(defstruct openai-compatible-profile
  endpoint-style
  supports-streaming
  supports-tools
  supports-json-schema
  supports-vision
  supports-audio
  supports-reasoning
  supports-usage-streaming)
```

不受支持的特性 MUST 被报告，而不是被假定为支持。

---

# 12. 模型规范与能力

## 12.1 模型规范

```lisp
(defclass model-spec ()
  ((id
    :initarg :id
    :reader model-spec-id)

   (provider-id
    :initarg :provider-id
    :reader model-spec-provider-id)

   (model-id
    :initarg :model-id
    :reader model-spec-model-id)

   (display-name
    :initarg :display-name
    :initform nil
    :reader model-spec-display-name)

   (capabilities
    :initarg :capabilities
    :reader model-spec-capabilities)

   (limits
    :initarg :limits
    :initform nil
    :reader model-spec-limits)

   (pricing
    :initarg :pricing
    :initform nil
    :reader model-spec-pricing)

   (metadata
    :initarg :metadata
    :initform nil
    :reader model-spec-metadata)))
```

## 12.2 模型能力

```lisp
(defclass model-capabilities ()
  ((input-modalities
    :initarg :input-modalities
    :reader capabilities-input-modalities)

   (output-modalities
    :initarg :output-modalities
    :reader capabilities-output-modalities)

   (tool-calling
    :initarg :tool-calling
    :initform nil
    :reader capabilities-tool-calling)

   (structured-output
    :initarg :structured-output
    :initform nil
    :reader capabilities-structured-output)

   (streaming
    :initarg :streaming
    :initform nil
    :reader capabilities-streaming)

   (reasoning-output
    :initarg :reasoning-output
    :initform nil
    :reader capabilities-reasoning-output)

   (context-window
    :initarg :context-window
    :initform nil
    :reader capabilities-context-window)

   (max-output-tokens
    :initarg :max-output-tokens
    :initform nil
    :reader capabilities-max-output-tokens)))
```

能力 MUST 是显式的。

未知能力 MUST 表示为未知，而不是 false 或 true。

## 12.3 能力校验

```lisp
(defgeneric validate-model-request (model-info request))
```

该方法 MUST 返回校验结果或发出类型化的条件。

它 MUST 校验：

- 输入模态兼容性。
- 输出模态兼容性。
- 工具支持。
- 工具选择兼容性。
- 结构化输出支持。
- 上下文窗口限制。
- 输出令牌限制。
- 采样参数兼容性。

---

# 13. 模型网关

## 13.1 网关类

```lisp
(defclass model-gateway ()
  ((provider-registry
    :initarg :provider-registry
    :reader gateway-provider-registry)

   (model-registry
    :initarg :model-registry
    :reader gateway-model-registry)

   (router
    :initarg :router
    :reader gateway-router)

   (middleware
    :initarg :middleware
    :initform nil
    :reader gateway-middleware)

   (configuration
    :initarg :configuration
    :reader gateway-configuration)

   (state
    :initarg :state
    :initform :initialized
    :accessor gateway-state)))
```

## 13.2 公共 API

```lisp
(defgeneric complete (gateway request &key policy))

(defgeneric stream-complete (gateway request &key policy))

(defgeneric resolve-model (gateway model-reference))

(defgeneric gateway-health (gateway))

(defgeneric gateway-close (gateway))
```

`complete` 方法 MUST 返回一个 `model-response`。

`stream-complete` 方法 MUST 返回一个 `model-stream`。

## 13.3 请求上下文

每个请求 MUST 具有关联的请求上下文。

```lisp
(defclass model-request-context ()
  ((request-id
    :initarg :request-id
    :reader request-context-id)

   (started-at
    :initarg :started-at
    :reader request-context-started-at)

   (deadline
    :initarg :deadline
    :initform nil
    :reader request-context-deadline)

   (selected-model
    :initarg :selected-model
    :initform nil
    :accessor request-context-selected-model)

   (selected-provider
    :initarg :selected-provider
    :initform nil
    :accessor request-context-selected-provider)

   (attempts
    :initform nil
    :accessor request-context-attempts)

   (metadata
    :initarg :metadata
    :initform nil
    :accessor request-context-metadata)))
```

请求上下文 MUST 传播：

- 关联 ID。
- 追踪 ID。
- 取消令牌。
- 截止时间（Deadline）。
- 智能体 ID。
- 任务 ID。
- 运行时 ID。

## 13.4 请求中间件

中间件 SHOULD 采用责任链（chain-of-responsibility）设计。

```lisp
(defgeneric process-model-request
    (middleware gateway request context next))
```

中间件 MAY：

- 校验请求。
- 强制执行预算。
- 添加追踪元数据。
- 估算令牌数量。
- 应用请求转换。
- 强制执行模型访问策略。
- 收集指标。

中间件 MUST NOT 执行工具。

中间件顺序 MUST 是确定性的且可配置的。

---

# 14. 模型路由器

## 14.1 目的

模型路由器为每个请求选择模型和提供方。

路由器 MUST 将以下步骤分离：

1. 模型需求评估。
2. 候选过滤。
3. 候选排序。
4. 提供方选择。
5. 重试与回退决策。

路由器 MUST NOT 与特定提供方耦合。

## 14.2 路由器类

```lisp
(defclass model-router ()
  ((model-registry
    :initarg :model-registry
    :reader router-model-registry)

   (policies
    :initarg :policies
    :initform nil
    :accessor router-policies)

   (health-registry
    :initarg :health-registry
    :reader router-health-registry)

   (configuration
    :initarg :configuration
    :reader router-configuration)))
```

## 14.3 路由策略

```lisp
(defclass routing-policy ()
  ((name
    :initarg :name
    :reader policy-name)

   (strategy
    :initarg :strategy
    :reader policy-strategy)

   (constraints
    :initarg :constraints
    :initform nil
    :reader policy-constraints)

   (preferences
    :initarg :preferences
    :initform nil
    :reader policy-preferences)

   (fallbacks
    :initarg :fallbacks
    :initform nil
    :reader policy-fallbacks)

   (limits
    :initarg :limits
    :initform nil
    :reader policy-limits)))
```

## 14.4 路由策略

初始实现 MUST 支持：

```lisp
(:explicit
 :priority
 :capability
 :cost
 :latency
 :round-robin)
```

定义：

| 策略 | 行为 |
|---|---|
| explicit | 使用显式选择的模型 |
| priority | 按配置的优先级选择第一个符合条件的候选者 |
| capability | 选择满足能力要求的模型 |
| cost | 在符合条件的候选者中优先选择预估成本最低者 |
| latency | 在符合条件的候选者中优先选择观测延迟最低者 |
| round-robin | 在符合条件的候选者之间分配请求 |

初始实现 MAY 提供组合策略。

示例：

```text
1. Filter by required capabilities.
2. Filter by context-window requirements.
3. Exclude unhealthy providers.
4. Prefer configured primary models.
5. Apply cost constraint.
6. Apply priority ordering.
7. Select the first eligible candidate.
```

## 14.5 路由约束

约束 MUST 在排序之前进行评估。

支持的约束 SHOULD 包括：

- 必需的输入模态。
- 必需的输出模态。
- 必需的工具调用。
- 必需的结构化输出。
- 最小上下文窗口。
- 最小输出令牌限制。
- 最大预估成本。
- 最大延迟目标。
- 允许的提供方。
- 拒绝的提供方。
- 数据驻留要求。
- 安全分类。
- 可用性要求。

违反硬约束的候选者 MUST NOT 被选中。

## 14.6 路由结果

```lisp
(defclass routing-result ()
  ((model
    :initarg :model
    :reader routing-result-model)

   (provider
    :initarg :provider
    :reader routing-result-provider)

   (policy
    :initarg :policy
    :reader routing-result-policy)

   (reason
    :initarg :reason
    :reader routing-result-reason)

   (alternatives
    :initarg :alternatives
    :initform nil
    :reader routing-result-alternatives)

   (metadata
    :initarg :metadata
    :initform nil
    :reader routing-result-metadata)))
```

路由器 SHOULD 保留模型选择的原因。

## 14.7 路由 API

```lisp
(defgeneric route-request (router request &key policy))

(defgeneric rank-candidates (router candidates request policy))

(defgeneric filter-candidates (router candidates request policy))

(defgeneric select-candidate (router candidates request policy))
```

路由器 MUST 返回一个 `routing-result` 或发出类型化的路由条件。

## 14.8 模型别名

网关 SHOULD 支持逻辑模型别名。

示例：

```lisp
:fast
:balanced
:reasoning
:coding
:vision
:local
:cheap
```

别名 MUST 通过配置或路由策略解析。

别名 MUST NOT 被当作真实的提供方模型 ID。

---

# 15. 重试、回退与韧性

## 15.1 错误分类

网关 MUST 将错误分类为以下类别：

```lisp
(:authentication
 :authorization
 :invalid-request
 :unsupported-capability
 :rate-limit
 :quota-exceeded
 :context-length
 :provider-unavailable
 :provider-timeout
 :transport
 :server-error
 :content-filter
 :cancelled
 :parse-error
 :internal)
```

## 15.2 条件层次结构

```lisp
(define-condition model-gateway-error (error)
  ((request-id
    :initarg :request-id
    :initform nil
    :reader error-request-id)

   (provider
    :initarg :provider
    :initform nil
    :reader error-provider)

   (model
    :initarg :model
    :initform nil
    :reader error-model)

   (retryable-p
    :initarg :retryable-p
    :initform nil
    :reader error-retryable-p)

   (metadata
    :initarg :metadata
    :initform nil
    :reader error-metadata)))
```

特定条件 SHOULD 包括：

```text
authentication-error
authorization-error
invalid-model-request
unsupported-model-capability
rate-limit-error
quota-exceeded-error
context-length-error
provider-unavailable-error
provider-timeout-error
transport-error
provider-server-error
response-parse-error
routing-error
request-cancelled
```

## 15.3 重试策略

重试 MUST 是显式且有界的。

重试策略 SHOULD 支持：

```lisp
(defstruct retry-policy
  max-attempts
  initial-delay
  max-delay
  multiplier
  jitter
  retryable-errors
  retry-after-support)
```

重试 SHOULD 使用带抖动的指数退避（exponential backoff with jitter）。

在适用时，网关 MUST 遵守提供方给出的 retry-after 指示。

## 15.4 重试安全性

网关 MUST 区分：

- 请求在提供方执行之前被拒绝。
- 请求可能已被提供方接受。
- 请求已完成但响应丢失。
- 请求被调用方取消。

如果盲目重试可能重复产生计费操作或有状态操作，则 MUST NOT 盲目重试该请求。

适配器在可用时 SHOULD 使用提供方的幂等键（idempotency key）。

如果提供方不支持幂等性，网关 MUST 在请求元数据中暴露不确定的执行状态。

## 15.5 回退策略

回退（Fallback）是一次新的模型尝试，而不是对原始提供方请求的透明延续。

回退 MUST 保留：

- 原始 Message IR。
- 所需能力。
- 工具定义。
- 响应格式。
- 安全策略。
- 预算约束。

回退 MUST NOT 静默降级所需能力。

当调用方明确要求固定提供方或模型时，MUST 禁用回退。

## 15.6 熔断器（Circuit Breaker）

路由器 SHOULD 支持提供方健康状态：

```lisp
(:healthy
 :degraded
 :open
 :half-open
 :disabled)
```

熔断器 SHOULD 使用：

- 失败阈值。
- 观察窗口。
- 打开持续时间。
- 半开探测次数。
- 恢复阈值。

健康状态 MUST 限定在提供方作用域内，并在适当时限定到端点/模型。

---

# 16. 传输层

## 16.1 职责

传输层负责：

- HTTP 请求。
- HTTP 响应处理。
- SSE 解析。
- 连接生命周期。
- 请求超时。
- 取消。
- 认证请求头注入。
- TLS 配置。
- 连接池。

提供方适配器 MUST 使用传输抽象，而不是直接创建 HTTP 连接。

## 16.2 HTTP 接口

```lisp
(defclass http-request ()
  ((method
    :initarg :method
    :reader http-request-method)

   (url
    :initarg :url
    :reader http-request-url)

   (headers
    :initarg :headers
    :reader http-request-headers)

   (body
    :initarg :body
    :initform nil
    :reader http-request-body)

   (timeout
    :initarg :timeout
    :initform nil
    :reader http-request-timeout)))
```

```lisp
(defgeneric http-send (transport request))

(defgeneric http-send-stream (transport request))

(defgeneric http-cancel (transport request-id))
```

具体使用哪个 HTTP 客户端库属于实现选择。

传输 API MUST 保持独立于所选的 HTTP 库。

## 16.3 SSE 解析器

SSE 解析器 MUST 支持：

- `event`。
- `data`。
- `id`。
- `retry`。
- 多行数据字段。
- 注释行。
- 空行事件边界。
- 流终止。

提供方适配器 MUST 消费已解析的 SSE 记录，而不是原始网络分块。

解析器 MUST 正确处理跨网络边界拆分的 UTF-8 字符。

## 16.4 取消

取消 MUST 由取消令牌表示。

该令牌 SHOULD 支持：

```lisp
(defgeneric cancelled-p (token))

(defgeneric cancel-token (token &key reason))

(defgeneric check-cancellation (token))
```

取消 MUST 传播通过：

```text
Agent Runtime
    |
Model Gateway
    |
Provider Adapter
    |
Transport
```

网关 MUST 在取消后清理传输资源。

---

# 17. 安全

## 17.1 凭据

提供方凭据 MUST 存储在运行时的安全配置机制中。

凭据 MUST NOT：

- 被嵌入源代码。
- 以明文记录到日志。
- 被包含在错误消息中。
- 通过模型响应元数据暴露。
- 通过面向智能体的 API 返回。

## 17.2 提供方访问策略

提供方访问 MUST 由运行时安全策略控制。

策略 SHOULD 支持：

- 允许的提供方。
- 允许的模型 ID。
- 拒绝的模型 ID。
- 最大请求成本。
- 最大令牌预算。
- 允许的模态。
- 数据分类限制。
- 外部网络限制。

## 17.3 敏感数据

网关 MUST 支持用于指示数据分类的请求元数据。

建议的分类：

```lisp
(:public
 :internal
 :confidential
 :restricted)
```

路由策略 MUST 能够排除不满足所需数据处理策略的提供方。

## 17.4 日志记录

日志 MUST NOT 包含原始凭据。

默认情况下，日志 MUST NOT 记录原始提示词、用户消息、图像、音频和文档。

提示词日志记录 MAY 通过显式的开发或调试策略启用。

---

# 18. 可观测性与成本核算

## 18.1 指标

网关 SHOULD 暴露：

```text
model_requests_total
model_requests_success_total
model_requests_failed_total
model_request_duration_seconds
model_stream_duration_seconds
model_first_token_latency_seconds
model_input_tokens_total
model_output_tokens_total
model_estimated_cost_total
model_provider_errors_total
model_provider_fallbacks_total
model_provider_rate_limits_total
model_active_streams
```

指标 SHOULD 按提供方、模型和请求类型进行标注。

MUST NOT 使用原始提示词文本这类高基数（high-cardinality）标签。

## 18.2 请求追踪

每个请求 SHOULD 发出追踪跨度（trace span）：

```text
model.request
  ├── request.validate
  ├── model.route
  ├── provider.select
  ├── provider.serialize
  ├── transport.request
  ├── provider.parse
  └── response.normalize
```

## 18.3 成本模型

定价 MUST 表示为可配置的模型元数据。

```lisp
(defclass model-pricing ()
  ((input-price
    :initarg :input-price
    :reader pricing-input-price)

   (output-price
    :initarg :output-price
    :reader pricing-output-price)

   (cached-input-price
    :initarg :cached-input-price
    :initform nil
    :reader pricing-cached-input-price)

   (currency
    :initarg :currency
    :initform "USD"
    :reader pricing-currency)

   (effective-from
    :initarg :effective-from
    :initform nil
    :reader pricing-effective-from)

   (metadata
    :initarg :metadata
    :initform nil
    :reader pricing-metadata)))
```

定价 SHOULD 按每百万令牌的费率存储，并带有显式货币单位与生效日期。

网关 MUST 区分提供方实际报告的成本与估算成本。

---

# 19. 配置

## 19.1 配置示例

以下是一种概念上的配置格式：

```yaml
model-gateway:
  default-policy: balanced

  providers:
    openai:
      enabled: true
      adapter: openai
      base-url: https://api.openai.com/v1
      credential-ref: OPENAI_API_KEY

    anthropic:
      enabled: true
      adapter: anthropic
      credential-ref: ANTHROPIC_API_KEY

    local:
      enabled: true
      adapter: openai-compatible
      base-url: http://127.0.0.1:8080/v1
      credential-ref: LOCAL_MODEL_KEY

  models:
    fast:
      provider: openai
      model-id: configured-fast-model

    reasoning:
      provider: anthropic
      model-id: configured-reasoning-model

    local:
      provider: local
      model-id: configured-local-model

  policies:
    balanced:
      strategy: priority
      candidates:
        - fast
        - reasoning

    local-first:
      strategy: priority
      candidates:
        - local
      fallback: []
```

此示例仅用于说明。真实的模型 ID 与定价 MUST 来自部署配置或提供方发现，而不是实现中内嵌的假设。

## 19.2 配置校验

配置 MUST 在运行时初始化期间进行校验。

无效凭据、缺失的端点、无效的路由引用以及不兼容的模型能力 MUST 产生可操作的配置错误。

机密信息 MUST 通过引用提供，而不是嵌入到配置文件中。

---

# 20. Lisp API 使用示例

## 20.1 基础补全

```lisp
(let* ((request
         (make-instance 'model-request
           :messages
           (list
            (make-instance 'message
              :id "msg-001"
              :role :user
              :content
              (list
               (make-text-part
                "Explain Common Lisp CLOS."))))))
       (response
         (complete gateway request
                   :policy :balanced)))

  (message-content
   (response-message response)))
```

## 20.2 显式模型选择

```lisp
(let ((request
        (make-instance 'model-request
          :model "provider/model-id"
          :messages messages)))

  (complete gateway request))
```

显式模型选择 MUST 绕过自动模型排序。

网关 MUST 仍然校验能力和安全策略。

## 20.3 流式传输

```lisp
(let ((stream
        (stream-complete gateway request
                         :policy :balanced)))

  (unwind-protect
       (loop
         for (event present-p) =
           (multiple-value-list
            (stream-next stream))

         while present-p
         do
            (typecase event
              (text-delta-event
               (write-string
                (event-text event)))

              (tool-call-delta-event
               (handle-tool-call-delta event))

              (usage-update-event
               (update-usage event))

              (stream-error-event
               (error
                (event-error event)))))

    (close-stream stream)))
```

实际实现 SHOULD 提供一个更高层的 `with-model-stream` 宏以保证清理。

## 20.4 工具调用

```lisp
(let* ((tool
         (make-instance 'tool-definition
           :name "search-documents"
           :description "Search internal documents"
           :input-schema
           search-documents-schema))

       (request
         (make-instance 'model-request
           :messages messages
           :tools (list tool)
           :tool-choice :auto))

       (response
         (complete gateway request)))

  (when (eq (response-finish-reason response)
            :tool-calls)

    (handle-agent-tool-calls
     (message-content
      (response-message response)))))
```

`handle-agent-tool-calls` 属于智能体运行时，而不是模型网关。

## 20.5 多模态输入

```lisp
(make-instance 'message
  :id "msg-image-001"
  :role :user
  :content
  (list
   (make-text-part
    "Describe this image.")

   (make-instance 'image-part
     :source
     (make-instance 'url-source
       :uri "https://example.com/image.png")
     :mime-type "image/png"
     :detail :auto)))
```

示例 URL 仅用于说明。

生产代码 MUST 根据安全策略校验外部媒体访问。

---

# 21. 使用条件与重启的错误处理

SHOULD 使用 Common Lisp 的条件（Condition）与重启（Restart）机制来提供可恢复的失败行为。

网关 SHOULD 在适当处暴露重启选项：

```text
retry-request
use-fallback-model
select-alternative-provider
abort-request
```

示例：

```lisp
(handler-bind
    ((provider-unavailable-error
       (lambda (condition)
         (declare (ignore condition))
         (invoke-restart
          'use-fallback-model))))

  (complete gateway request))
```

重启 MUST NOT 绕过安全策略、请求预算或所需能力。

重启 MUST NOT 静默地将失败的请求变成语义上不同的操作。

当未调用任何重启时，默认行为 MUST 是将类型化条件传播给调用方。

---

# 22. 并发与资源管理

## 22.1 线程安全

以下组件 MUST 是线程安全的：

- 提供方注册表。
- 模型注册表。
- 模型路由器。
- 网关请求执行。
- 流生命周期管理。
- 提供方健康注册表。

可变的请求特定状态 MUST NOT 在并发请求之间共享。

## 22.2 资源所有权

每个请求拥有其：

- 请求上下文。
- 传输响应。
- 流缓冲区。
- 取消令牌。
- 临时媒体资源。
- 临时提供方特定解析状态。

资源 MUST 在完成、取消或失败后被释放。

## 22.3 线程上下文

网关 MUST NOT 依赖动态绑定变量跨线程自动传播。

运行时上下文、追踪上下文和取消令牌 MUST 被显式传递，或通过已定义的任务上下文机制传播。

## 22.4 关闭

当运行时关闭时：

1. MUST 拒绝新请求。
2. SHOULD 在配置的超时内排空活动请求。
3. MUST 取消剩余请求。
4. MUST 关闭活动流。
5. MUST 停止提供方适配器。
6. MUST 释放传输资源。

---

# 23. 测试要求

## 23.1 Message IR 测试

测试 MUST 覆盖：

- 每个受支持的消息角色。
- 每种 content-part 类型。
- 元数据与扩展。
- JSON 序列化。
- 非法消息构造。
- Unicode 内容。
- 工具调用与结果的关系。

## 23.2 提供方适配器测试

每个适配器 MUST 提供：

- 请求序列化测试。
- 响应解析测试。
- 流式事件解析测试。
- 错误归一化测试。
- 能力校验测试。
- 认证测试。
- 取消测试。

测试 MUST 使用录制的夹具（fixture）或 mock HTTP 传输层。

## 23.3 流式传输测试

测试 MUST 验证：

- 事件顺序。
- 序列号。
- 部分 UTF-8 边界。
- 部分 JSON 工具参数。
- 流完成。
- 流失败。
- 流取消。
- 背压。
- 资源清理。

## 23.4 路由器测试

测试 MUST 验证：

- 能力过滤。
- 显式模型选择。
- 优先级路由。
- 成本路由。
- 延迟路由。
- 提供方健康过滤。
- 回退行为。
- 硬约束强制执行。
- 安全策略强制执行。

## 23.5 集成测试

初始版本 MUST 包含针对以下场景的集成测试：

1. 一个 OpenAI 兼容的远程提供方。
2. 一个本地 OpenAI 兼容推理端点。
3. 一个具有不同协议适配器的提供方。

集成测试 SHOULD 可配置，以便在没有生产凭据的情况下运行。

---

# 24. 验收标准

满足以下条件时，视为 RFC-0002 已实现：

- [ ] Message IR 独立于提供方 API。
- [ ] 所有核心消息角色均受支持。
- [ ] 文本、图像、音频、视频、文档和 JSON 内容具有已定义表示。
- [ ] 工具定义与工具调用已归一化。
- [ ] 工具执行保持在网关之外。
- [ ] 模型响应独立于提供方。
- [ ] 流式事件已归一化。
- [ ] 流取消与清理正常工作。
- [ ] 已实现提供方适配器协议。
- [ ] 提供方注册表限定在运行时上下文作用域内。
- [ ] 已实现模型能力发现。
- [ ] 模型路由器支持显式路由和基于策略的路由。
- [ ] 重试与回退是有界的且可观测的。
- [ ] 提供方错误已归一化。
- [ ] 请求用量已被跟踪。
- [ ] 支持模型成本估算。
- [ ] 凭据受到保护。
- [ ] 单元测试与集成测试通过。

---

# 25. 实现路线图

实现 SHOULD 逐步推进。

## 阶段 1 — 核心 IR

实现：

- Message。
- Content Part。
- Text Part。
- Image Part。
- Tool Definition。
- Tool Call。
- Tool Result。
- Model Request。
- Model Response。
- Token Usage。

交付物：与提供方无关的对话数据模型。

## 阶段 2 — 基础提供方适配器

实现：

- Provider Adapter 基类。
- Provider Registry。
- HTTP Transport。
- OpenAI 兼容适配器。
- 基础补全。
- 错误归一化。

交付物：一个可工作的提供方集成。

## 阶段 3 — 流式传输

实现：

- SSE 解析器。
- Stream Event 类层次结构。
- Model Stream。
- 流式响应归一化。
- 取消。
- 背压。

交付物：稳定的流式 API。

## 阶段 4 — 工具调用

实现：

- Tool Definition 序列化。
- Tool Call 解析。
- 工具参数组装。
- Tool Result 表示。
- 工具调用完成事件。

交付物：智能体运行时能够通过统一协议执行工具。

## 阶段 5 — 模型路由器

实现：

- Model Registry。
- Model Capabilities。
- 显式路由。
- 优先级路由。
- 能力过滤。
- 提供方健康。
- 回退。

交付物：多提供方模型选择。

## 阶段 6 — 多模态

实现：

- 图像输入。
- 文档输入。
- 音频输入/输出。
- 视频帧。
- 多模态能力协商。

交付物：与提供方无关的多模态请求模型。

## 阶段 7 — 生产加固

实现：

- 成本核算。
- 请求追踪。
- 速率限制处理。
- 熔断器。
- 请求预算。
- 安全策略。
- 集成测试。

交付物：生产就绪的模型网关。

---

# 26. 架构决策记录（ADR）

以下决策对初始实现具有规范性。

### ADR-001：规范化 Message IR

决策：为 Message IR 使用 CLOS 类。

理由：

- 可扩展性。
- 类型特定行为。
- 与 CLOS 泛型函数的集成。
- 与提供方协议的显式分离。

### ADR-002：提供方适配器隔离

决策：每个提供方 MUST 通过提供方适配器实现。

理由：

- 避免提供方锁定。
- 保持智能体运行时稳定。
- 使协议转换可独立测试。

### ADR-003：归一化的流式事件

决策：使用归一化的事件协议，而不是暴露提供方的 SSE 事件。

理由：

- 统一的智能体运行时接口。
- 更易于事件处理。
- 更易于测试。
- 提供方独立性。

### ADR-004：工具执行分离

决策：模型网关仅返回工具调用；由工具运行时执行它们。

理由：

- 安全边界。
- 能力授权。
- 智能体控制的执行生命周期。
- 清晰分离模型生成与外部副作用。

### ADR-005：基于策略的路由

决策：模型路由器使用显式能力和可配置策略来选择模型。

理由：

- 多个模型提供方。
- 不同的模型能力。
- 成本与延迟优化。
- 韧性与回退。

### ADR-006：保留提供方扩展

决策：当提供方特定功能无法被归一化时，MUST 通过带命名空间的扩展予以保留。

理由：

- 避免功能丧失。
- 允许增量支持新的提供方特性。
- 防止过早抽象。

### ADR-007：外部媒体引用

决策：大型媒体载荷 SHOULD 使用外部引用，而不是被复制到每条内存消息中。

理由：

- 内存效率。
- 更好的持久化。
- 更好的流式行为。
- 更易于与 Blob Storage 集成。

---

# 27. 未来 RFC

以下 RFC SHOULD 在本规范基础上构建：

- **RFC-0003：** 智能体运行时与上下文管理。
- **RFC-0004：** 插件打包与生命周期。
- **RFC-0005：** 多智能体编排。
- **RFC-0006：** 执行后端与安全。
- **RFC-0007：** 记忆与检索架构。
- **RFC-0008：** Lisp 原生 DSL。
- **RFC-0009：** 持久化与恢复。
- **RFC-0010：** 实时编程与 Lisp 镜像管理。
- **RFC-0011：** 模型上下文与提示词组装。
- **RFC-0012：** 模型评估与基准测试。
- **RFC-0013：** 高级多模态与实时交互。

---

# 28. 最终设计原则

模型网关是智能体运行时与快速演进的模型生态之间的协议边界。

其长期稳定性取决于五条规则：

1. Message IR 是规范化的内部表示。
2. 提供方适配器拥有所有提供方特定的协议转换。
3. 流式传输是一种事件协议，而不是提供方特定的回调。
4. 工具调用是模型输出，而不是工具执行。
5. 模型路由器根据显式能力、策略和约束来选择模型。

网关 MUST 保持为一个相对较小、定义良好的基础设施子系统。

它 SHOULD 为未来的智能体运行时、多智能体编排、多模态交互、本地推理和分布式执行提供稳定的基础，而不会演变为一个单体式 AI 框架。
