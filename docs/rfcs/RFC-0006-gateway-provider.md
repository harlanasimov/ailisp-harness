# RFC-0006: Model Gateway and Provider Protocol

| Field | Value |
| --- | --- |
| RFC | 0006 |
| Title | Model Gateway and Provider Protocol |
| Status | Accepted |
| Implementation | Refactored |
| Category | Model Gateway / Provider Protocol |
| Version | 0.1.0 |
| Depends On | RFC-0001, RFC-0002, RFC-0003, RFC-0004, RFC-0005, RFC-0008 |
| Related RFCs | RFC-0007, RFC-0009, RFC-0016, RFC-0025 |
| Target Runtime | Common Lisp / SBCL |
| Persistence | Persistence service/protocol; PostgreSQL is the initial default backend provider (configuration and operational metadata; not required for every request) |
| Created | 2026-12-22 |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition |
| Primary Runtime Model | CLOS + ASDF |
| Initial Providers | OpenAI-compatible APIs, Anthropic, Google Gemini |
| Initial Transport | HTTP / SSE |

---

## 1. Abstract

This RFC specifies the Model Gateway subsystem of AILisp Harness.

The Model Gateway provides a provider-independent interface for interacting with Large Language Models (LLMs), including:

1. Unified message Intermediate Representation (Message IR).
2. Text, image, audio, video, and structured multimodal content.
3. Tool definitions, tool calls, and tool results.
4. Streaming response event protocol.
5. Provider Adapter abstraction.
6. Model capability discovery and normalization.
7. Model Router and routing policies.
8. Retry, timeout, cancellation, and fallback semantics.
9. Token usage, cost accounting, and request observability.
10. Provider-specific extensions without leaking provider details into Agent Runtime.

The primary architectural objective is to prevent Agent Runtime, Tool Runtime, and Workflow Runtime from depending on any specific model provider or API protocol.

All provider interactions MUST pass through the Model Gateway.

The Model Gateway MUST preserve the semantic information required by downstream Agent Runtime while allowing provider-specific protocol differences to be handled inside Provider Adapters.

---

## 2. Goals

The implementation MUST provide:

- A stable provider-independent request and response model.
- A consistent representation of system, developer, user, assistant, and tool messages.
- Explicit multimodal content representation.
- A unified tool-calling protocol.
- A unified streaming event model.
- Support for synchronous and asynchronous model requests.
- Provider capability discovery.
- Model selection through configurable routing policies.
- Provider fallback and controlled retries.
- Request cancellation and timeout propagation.
- Token usage and cost reporting.
- Structured error classification.
- Extensible provider-specific features.
- Testable Provider Adapters with mock transports.

The implementation SHOULD support:

- OpenAI-compatible APIs.
- Anthropic Messages API.
- Google Gemini API.
- Local inference servers.
- OpenAI-compatible local endpoints such as llama.cpp server and vLLM.
- Future integration with model-serving systems and custom inference backends.

---

## 3. Non-Goals

The Model Gateway is not responsible for:

- Agent planning and reasoning loops.
- Tool execution.
- Multi-Agent scheduling.
- Long-term memory management.
- Prompt engineering policies.
- Automatic conversation summarization.
- Training or fine-tuning models.
- GPU scheduling.
- Model weight management.
- Provider account billing management.

These responsibilities belong to other subsystems.

The Model Gateway MUST NOT execute tool calls itself. It only normalizes tool-call requests and returns them to Agent Runtime.

---

## 4. Architectural Overview

In the All-Plugin Architecture (RFC-0008), the model gateway and
router are provided by the built-in `:core/model-gateway` core plugin, which
publishes the `:model-gateway` and `:provider-registry` kernel services.
Concrete provider adapters are extension plugins (for example
`:provider/deepseek` and `:provider/openai-compatible`) selected through
canonical RFC-0005 profile sections (`:configuration`, `:bundles`, `:plugins`,
and optional `:extends`/`:patches`/`:governance`). The components below are
service-provider domains rather than hardwired modules in the runtime.

### 4.1 High-Level Architecture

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

### 4.2 Internal Processing Pipeline

Every model request MUST follow this logical pipeline:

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

The pipeline MAY include middleware for:

- Request logging.
- Tracing.
- Token estimation.
- Cost estimation.
- Rate limiting.
- Caching.
- Request transformation.
- Policy enforcement.

Middleware MUST NOT silently change the semantic meaning of the request.

### 4.3 Package Organization

The initial ASDF system SHOULD use the following organization:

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

The exact directory layout MAY evolve, but the package boundaries and dependency rules defined by this RFC MUST be preserved. This tree is
implementation substrate: the gateway and routing packages are wrapped by the
`:core/model-gateway` core plugin, while provider implementations ship as
provider plugins selected through profile rows and resolving only the
`:model-gateway`/`:provider-registry` service contracts.

---

## 5. Core Design Principles

### 5.1 Provider Independence

Agent Runtime MUST depend on Message IR and Model Gateway interfaces only.

It MUST NOT depend on:

- OpenAI-specific message structures.
- Anthropic-specific content blocks.
- Gemini-specific request objects.
- Provider-specific HTTP response formats.
- Provider-specific streaming event names.

### 5.2 Loss-Aware Normalization

Provider APIs are not semantically identical.

Normalization MUST NOT pretend that every provider feature has an equivalent representation.

The Gateway MUST:

1. Normalize common capabilities.
2. Preserve supported provider-specific information in extension fields.
3. Report unsupported features explicitly.
4. Reject requests when required semantics cannot be preserved.
5. Avoid silently dropping tool-call, multimodal, or response-format information.

### 5.3 Separation of Concerns

The following responsibilities MUST remain separate:

| Component | Responsibility |
|---|---|
| Message IR | Canonical internal message representation |
| Provider Adapter | Provider protocol conversion |
| Transport | HTTP, SSE, connection management |
| Model Gateway | Request execution and normalization |
| Model Router | Provider/model selection |
| Agent Runtime | Conversation loop and reasoning |
| Tool Runtime | Actual tool execution |
| Observability | Metrics, traces, usage, cost |

### 5.4 Explicit Capabilities

A model's capabilities MUST be represented explicitly.

The Gateway MUST NOT infer support for image input, audio generation, tool calling, or structured output solely from a model name.

---

# 6. Message Intermediate Representation

## 6.1 Design

Message IR is the canonical internal representation of model conversations.

It MUST support:

- Multiple message roles.
- Multiple content blocks in a message.
- Text and multimodal content.
- Tool calls and tool results.
- Metadata.
- Provider extensions.
- Stable message identifiers.

Message IR MUST be independent of provider-specific serialization.

## 6.2 Message Class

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

Supported roles:

```lisp
(:system
 :developer
 :user
 :assistant
 :tool)
```

The role MUST be validated when a message is created.

Unknown roles MUST be rejected unless an explicit extension mechanism is used.

`message-content` MUST return a sequence of content blocks, not an arbitrary provider-specific JSON object.

## 6.3 Message Metadata

Metadata MAY contain:

- Conversation ID.
- Parent message ID.
- Correlation ID.
- Creation timestamp.
- Source component.
- Tool execution ID.
- Agent ID.
- Task ID.
- Internal annotations.

Provider-specific metadata MUST be stored under a namespaced extension key.

Example:

```lisp
(make-instance 'message
  :id "msg-001"
  :role :user
  :content
  (list
   (make-text-part "Explain this architecture.")))
```

## 6.4 Content Block Protocol

All content blocks MUST inherit from `content-part`.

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

The following content-part types MUST be supported:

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

Not every provider supports every content type.

## 6.5 Text Content

```lisp
(defclass text-part (content-part)
  ((text
    :initarg :text
    :reader text-part-text)))
```

Constructor:

```lisp
(defun make-text-part (text &key metadata extensions)
  ...)
```

Text content MUST be represented as Unicode strings.

The Gateway MUST NOT assume that text content is ASCII.

## 6.6 Image Content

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

Image source types:

```lisp
(:url
 :base64
 :file-reference
 :binary-reference)
```

The source representation SHOULD be implemented as a separate class hierarchy:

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

The Gateway SHOULD avoid embedding large binary payloads in ordinary message metadata.

Binary data SHOULD be stored in a Blob Store or external object storage, with Message IR holding references.

## 6.7 Audio Content

Audio input and output MUST be represented explicitly.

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

Supported modes:

```lisp
(:input
 :output
 :transcription
 :perception
 :speech-generation
 :text-audio)
```

Audio formats MAY include:

- WAV.
- MP3.
- PCM.
- Opus.
- FLAC.
- Provider-specific encoded formats.

The adapter MUST distinguish between raw audio, audio transcription, and generated speech.

## 6.8 Video Content

Video MUST be represented as a sequence of timestamped frames.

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

Each frame MUST contain:

- Timestamp.
- Image content or image reference.
- Optional metadata.

```lisp
(defclass video-frame ()
  ((timestamp
    :initarg :timestamp
    :reader video-frame-timestamp)

   (image
    :initarg :image
    :reader video-frame-image)))
```

The Gateway MAY support video input through frame extraction when a provider does not support native video.

Such transformation MUST be explicit and observable.

## 6.9 Document Content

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

The Gateway MUST distinguish between:

1. Original document bytes.
2. Document references.
3. Extracted document text.

A provider adapter MUST NOT claim native document support when it is actually using text extraction.

## 6.10 Structured JSON Content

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

JSON values MUST be serializable using the configured JSON library.

JSON schema validation SHOULD happen before provider request serialization and after structured response parsing.

## 6.11 Refusal and Untrusted Content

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

The distinction between trusted instructions and untrusted external content MUST be preserved.

The Gateway MUST NOT automatically promote untrusted content to system or developer instructions.

---

# 7. Tool Calling Protocol

## 7.1 Tool Definition

Tool definitions describe callable capabilities.

They do not execute tools.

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

Tool definitions MUST use a provider-independent JSON Schema representation.

The initial implementation SHOULD support a documented JSON Schema subset and explicitly reject unsupported schema features when strict validation is required.

## 7.2 Tool Call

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

Arguments MUST be represented as parsed structured data.

The Gateway MUST distinguish between:

- Raw partial JSON during streaming.
- Completed JSON arguments.
- Validated tool arguments.

A tool call MUST NOT be considered executable until its arguments have been fully assembled and validated.

## 7.3 Tool Result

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

Tool results MUST reference the corresponding tool-call ID.

The Agent Runtime is responsible for executing the tool and inserting the result into the conversation.

## 7.4 Tool Choice

The request MUST support:

```lisp
(:auto
 :none
 :required
 (:tool "tool-name"))
```

Semantics:

- `:auto`: The model may or may not call tools.
- `:none`: The model MUST NOT call tools.
- `:required`: The model MUST produce a tool call when supported by the provider.
- `(:tool name)`: The model MUST select the specified tool when the provider supports forced tool selection.

If the provider cannot preserve the requested tool-choice semantics, the adapter MUST return an unsupported-capability error.

## 7.5 Tool Calling Lifecycle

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

The Gateway MUST NOT automatically execute a returned tool call.

---

# 8. Model Request and Response

## 8.1 Model Request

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

## 8.2 Sampling Parameters

Sampling parameters MUST be represented independently of provider request formats.

Supported parameters:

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

The adapter MUST validate parameter compatibility.

For example, if a provider does not support `top-k`, the adapter MUST NOT silently discard it.

The configured policy MAY permit explicitly declared lossy transformations, but these MUST be observable.

## 8.3 Request Limits

```lisp
(defstruct request-limits
  max-output-tokens
  max-input-tokens
  timeout
  max-retries
  max-cost
  max-tool-calls)
```

The Gateway MUST distinguish input token limits from output token limits.

Provider-specific token parameter names MUST be handled by adapters.

## 8.4 Response Format

Supported response formats:

```lisp
(:text
 :json
 (:json-schema schema))
```

The Gateway MUST distinguish between:

- JSON mode.
- JSON Schema constrained output.
- Plain text output that happens to contain JSON.

## 8.5 Model Response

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

Supported finish reasons:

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

The original provider finish reason SHOULD be preserved in response extensions.

## 8.6 Usage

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

Token usage MUST distinguish actual provider-reported usage from locally estimated usage.

The `estimated-p` field MUST be true when the usage values are estimates.

Missing values MUST remain NIL rather than being represented as zero.

---

# 9. Streaming Event Protocol

## 9.1 Design

Streaming MUST be modeled as a sequence of normalized events.

The Gateway MUST NOT expose provider-specific SSE event names to Agent Runtime.

The event protocol MUST support:

- Text generation.
- Reasoning or auxiliary content when explicitly supported.
- Tool-call generation.
- Tool argument deltas.
- Multimodal output.
- Usage information.
- Completion.
- Error.
- Cancellation.

## 9.2 Stream Event Base Class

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

Each event MUST contain a monotonically increasing sequence number within its stream.

## 9.3 Event Types

The following event types MUST be defined:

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

## 9.4 Event Semantics

| Event | Meaning |
|---|---|
| stream-start | Provider stream has been established |
| message-start | A message has started |
| content-start | A content block has started |
| text-delta | Incremental text output |
| reasoning-delta | Optional reasoning-related output |
| tool-call-start | A tool call has started |
| tool-call-delta | Partial tool-call arguments |
| tool-call-complete | Complete tool call is available |
| audio-delta | Audio output chunk |
| audio-transcript-delta | Incremental transcription |
| video-frame | Video frame received |
| content-end | Current content block completed |
| message-end | Current message completed |
| usage-update | Usage information updated |
| stream-end | Stream completed successfully |
| stream-error | Stream failed |
| stream-cancelled | Stream cancelled |

`reasoning-delta` MUST only be emitted when the provider explicitly exposes such content and the relevant policy permits its use.

The Gateway MUST NOT fabricate reasoning content.

## 9.5 Event Class Definitions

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

Other event classes SHOULD follow the same structure.

## 9.6 Stream Interface

The Gateway MUST expose a provider-independent stream interface.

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

Public API:

```lisp
(defgeneric stream-next (stream))

(defgeneric cancel-stream (stream &key reason))

(defgeneric close-stream (stream))
```

`stream-next` MUST return:

```lisp
(values event present-p)
```

When the stream has completed, `present-p` MUST be NIL.

When the stream fails, `stream-next` MUST signal a typed Gateway condition.

The stream MUST be closed after normal completion, cancellation, or failure.

## 9.7 Streaming Invariants

The following invariants MUST hold:

1. `stream-start` MUST occur before content events.
2. Event sequence numbers MUST be monotonic.
3. `stream-end`, `stream-error`, and `stream-cancelled` are terminal events.
4. Exactly one terminal event MUST be emitted.
5. No content events may be emitted after a terminal event.
6. Tool argument deltas MUST preserve their original order.
7. Tool calls MUST NOT be exposed as complete until parsing and assembly are finished.
8. Stream cancellation MUST propagate to the underlying transport where possible.
9. A transport failure MUST terminate the normalized stream.
10. Resource cleanup MUST happen even when consumers stop reading the stream.

## 9.8 Backpressure

The initial implementation SHOULD use bounded stream buffers.

When the consumer cannot keep up:

- The producer SHOULD block when safe.
- The producer MUST NOT silently drop tool-call argument events.
- The producer MUST NOT silently reorder text or audio chunks.
- A configured overflow policy MAY terminate the stream with a backpressure error.

The Gateway SHOULD avoid creating an unbounded in-memory event queue.

---

# 10. Multimodal Protocol

## 10.1 General Principles

Multimodal content MUST be represented through the same Message IR.

The Gateway MUST distinguish:

- Input modalities.
- Output modalities.
- Bidirectional modalities.
- Provider-native modality support.
- Gateway-transformed modality support.

## 10.2 Modality Enumeration

```lisp
(:text
 :image
 :audio
 :video
 :document
 :spatial
 :structured-json)
```

The request's `modalities` field describes requested output modalities.

Input modalities are derived from message content.

## 10.3 Spatial and Structured Data

The initial implementation MAY define an extension protocol for spatial data:

```text
vector3
rotation3
pose3
joint-state
trajectory
actor-state
```

These MUST NOT be encoded as ordinary text when structured representation is required.

## 10.4 Multimodal Capability Negotiation

Before serialization, the Gateway MUST validate that the selected model supports the requested input and output modalities.

A provider adapter MUST report whether support is:

```lisp
(:native
 :transformed
 :unsupported
 :unknown)
```

` :transformed` means the Gateway or adapter performs an explicit conversion.

A conversion MUST be recorded in response or request metadata.

## 10.5 Media Size and Security

The Gateway MUST enforce configurable limits for:

- Maximum image size.
- Maximum audio size.
- Maximum document size.
- Maximum video duration.
- Maximum number of frames.
- Maximum total multimodal payload.

External media URLs MUST be treated as untrusted input.

Adapters MUST NOT automatically retrieve arbitrary URLs without passing through the configured media-fetch security policy.

---

# 11. Provider Adapter Architecture

## 11.1 Provider Adapter Base Class

Every provider implementation MUST inherit from `provider-adapter`.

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

## 11.2 Required Generic Functions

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

The Gateway MUST invoke these methods through the common adapter protocol.

## 11.3 Optional Generic Functions

```lisp
(defgeneric adapter-estimate-tokens (adapter request model-info))

(defgeneric adapter-estimate-cost (adapter request model-info))

(defgeneric adapter-cancel-request (adapter request-context))

(defgeneric adapter-refresh-models (adapter))

(defgeneric adapter-provider-metadata (adapter))
```

Optional methods MUST have documented default behavior.

## 11.4 Adapter Responsibilities

A Provider Adapter MUST:

1. Convert Message IR into provider request format.
2. Validate provider-specific parameter constraints.
3. Convert provider response into Model Response.
4. Convert provider stream events into normalized events.
5. Expose model capabilities.
6. Normalize provider errors.
7. Preserve relevant provider metadata.
8. Handle authentication through configured credentials.
9. Respect request timeout and cancellation.
10. Avoid exposing provider-specific objects to Agent Runtime.

An adapter MUST NOT:

- Execute Agent logic.
- Execute tools.
- Perform routing.
- Store long-term conversation state.
- Modify global Runtime state.

## 11.5 Provider Registration

```lisp
(defclass provider-registry ()
  ((adapters
    :initform (make-hash-table :test #'equal)
    :reader registry-adapters)))
```

Public API:

```lisp
(defgeneric register-provider (registry adapter))

(defgeneric unregister-provider (registry provider-id))

(defgeneric find-provider (registry provider-id))

(defgeneric list-providers (registry))
```

Provider IDs MUST be unique within a Runtime Context.

The registry SHOULD be scoped to Runtime Context rather than global process state.

## 11.6 OpenAI-Compatible Adapter

The initial implementation SHOULD provide an OpenAI-compatible adapter.

It SHOULD support configurable:

- Base URL.
- API key.
- API key header.
- Chat Completions endpoint.
- Responses endpoint, where available.
- Model identifier.
- Request timeout.
- HTTP proxy.
- Additional headers.

OpenAI-compatible MUST be treated as a protocol compatibility category, not as proof that every server implements identical semantics.

The adapter MUST use an explicit protocol profile.

Example:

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

Unsupported features MUST be reported rather than assumed.

---

# 12. Model Specification and Capabilities

## 12.1 Model Specification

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

## 12.2 Model Capabilities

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

Capabilities MUST be explicit.

Unknown capabilities MUST be represented as unknown rather than false or true.

## 12.3 Capability Validation

```lisp
(defgeneric validate-model-request (model-info request))
```

The method MUST return a validation result or signal a typed condition.

It MUST validate:

- Input modality compatibility.
- Output modality compatibility.
- Tool support.
- Tool-choice compatibility.
- Structured output support.
- Context window limits.
- Output token limits.
- Sampling parameter compatibility.

---

# 13. Model Gateway

## 13.1 Gateway Class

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

## 13.2 Public API

```lisp
(defgeneric complete (gateway request &key policy))

(defgeneric stream-complete (gateway request &key policy))

(defgeneric resolve-model (gateway model-reference))

(defgeneric gateway-health (gateway))

(defgeneric gateway-close (gateway))
```

The `complete` method MUST return a `model-response`.

The `stream-complete` method MUST return a `model-stream`.

## 13.3 Request Context

Every request MUST have an associated request context.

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

Request context MUST propagate:

- Correlation ID.
- Trace ID.
- Cancellation token.
- Deadline.
- Agent ID.
- Task ID.
- Runtime ID.

## 13.4 Request Middleware

Middleware SHOULD use a chain-of-responsibility design.

```lisp
(defgeneric process-model-request
    (middleware gateway request context next))
```

Middleware MAY:

- Validate requests.
- Enforce budgets.
- Add tracing metadata.
- Estimate token counts.
- Apply request transformations.
- Enforce model access policy.
- Collect metrics.

Middleware MUST NOT execute tools.

Middleware ordering MUST be deterministic and configurable.

---

# 14. Model Router

## 14.1 Purpose

The Model Router selects a model and provider for each request.

The Router MUST separate:

1. Model requirement evaluation.
2. Candidate filtering.
3. Candidate ranking.
4. Provider selection.
5. Retry and fallback decisions.

The Router MUST NOT be coupled to a particular provider.

## 14.2 Router Class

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

## 14.3 Routing Policy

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

## 14.4 Routing Strategies

The initial implementation MUST support:

```lisp
(:explicit
 :priority
 :capability
 :cost
 :latency
 :round-robin)
```

Definitions:

| Strategy | Behavior |
|---|---|
| explicit | Use the explicitly selected model |
| priority | Choose the first eligible candidate by configured priority |
| capability | Choose a model satisfying capability requirements |
| cost | Prefer the lowest estimated cost among eligible candidates |
| latency | Prefer the lowest observed latency among eligible candidates |
| round-robin | Distribute requests across eligible candidates |

The initial implementation MAY provide composite policies.

Example:

```text
1. Filter by required capabilities.
2. Filter by context-window requirements.
3. Exclude unhealthy providers.
4. Prefer configured primary models.
5. Apply cost constraint.
6. Apply priority ordering.
7. Select the first eligible candidate.
```

## 14.5 Routing Constraints

Constraints MUST be evaluated before ranking.

Supported constraints SHOULD include:

- Required input modalities.
- Required output modalities.
- Required tool calling.
- Required structured output.
- Minimum context window.
- Minimum output token limit.
- Maximum estimated cost.
- Maximum latency target.
- Allowed providers.
- Denied providers.
- Data residency requirements.
- Security classification.
- Availability requirements.

A candidate that violates a hard constraint MUST NOT be selected.

## 14.6 Routing Result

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

The Router SHOULD preserve the reason for model selection.

## 14.7 Routing API

```lisp
(defgeneric route-request (router request &key policy))

(defgeneric rank-candidates (router candidates request policy))

(defgeneric filter-candidates (router candidates request policy))

(defgeneric select-candidate (router candidates request policy))
```

The router MUST return a `routing-result` or signal a typed routing condition.

## 14.8 Model Aliases

The Gateway SHOULD support logical model aliases.

Example:

```lisp
:fast
:balanced
:reasoning
:coding
:vision
:local
:cheap
```

Aliases MUST resolve through configuration or a routing policy.

An alias MUST NOT be treated as a real provider model ID.

---

# 15. Retry, Fallback, and Resilience

## 15.1 Error Classification

The Gateway MUST classify errors into the following categories:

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

## 15.2 Condition Hierarchy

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

Specific conditions SHOULD include:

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

## 15.3 Retry Policy

Retry MUST be explicit and bounded.

A retry policy SHOULD support:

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

Retry SHOULD use exponential backoff with jitter.

The Gateway MUST respect provider-provided retry-after instructions when applicable.

## 15.4 Retry Safety

The Gateway MUST distinguish between:

- Request rejected before provider execution.
- Request possibly accepted by provider.
- Request completed but response lost.
- Request cancelled by caller.

A request MUST NOT be blindly retried if doing so may duplicate a billable or stateful operation.

Adapters SHOULD use provider idempotency keys when available.

If the provider does not support idempotency, the Gateway MUST expose uncertain execution status in request metadata.

## 15.5 Fallback Policy

Fallback is a new model attempt, not a transparent continuation of the original provider request.

Fallback MUST preserve:

- Original Message IR.
- Required capabilities.
- Tool definitions.
- Response format.
- Security policy.
- Budget constraints.

Fallback MUST NOT silently downgrade required capabilities.

Fallback MUST be disabled when the caller explicitly requires a fixed provider or model.

## 15.6 Circuit Breaker

The Router SHOULD support provider health states:

```lisp
(:healthy
 :degraded
 :open
 :half-open
 :disabled)
```

A circuit breaker SHOULD use:

- Failure threshold.
- Observation window.
- Open duration.
- Half-open probe count.
- Recovery threshold.

Health state MUST be scoped to provider and, where appropriate, endpoint/model.

---

# 16. Transport Layer

## 16.1 Responsibilities

The transport layer owns:

- HTTP requests.
- HTTP response handling.
- SSE parsing.
- Connection lifecycle.
- Request timeout.
- Cancellation.
- Authentication header injection.
- TLS configuration.
- Connection pooling.

Provider adapters MUST use the transport abstraction instead of directly creating HTTP connections.

## 16.2 HTTP Interface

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

The concrete HTTP client library is an implementation choice.

The transport API MUST remain independent of the selected HTTP library.

## 16.3 SSE Parser

The SSE parser MUST support:

- `event`.
- `data`.
- `id`.
- `retry`.
- Multi-line data fields.
- Comment lines.
- Empty-line event boundaries.
- Stream termination.

Provider adapters MUST consume parsed SSE records rather than raw network chunks.

The parser MUST correctly handle UTF-8 characters split across network boundaries.

## 16.4 Cancellation

Cancellation MUST be represented by a cancellation token.

The token SHOULD support:

```lisp
(defgeneric cancelled-p (token))

(defgeneric cancel-token (token &key reason))

(defgeneric check-cancellation (token))
```

Cancellation MUST propagate through:

```text
Agent Runtime
    |
Model Gateway
    |
Provider Adapter
    |
Transport
```

The Gateway MUST clean up transport resources after cancellation.

---

# 17. Security

## 17.1 Credentials

Provider credentials MUST be stored in the Runtime's secure configuration mechanism.

Credentials MUST NOT be:

- Embedded in source code.
- Logged in plaintext.
- Included in error messages.
- Exposed through model response metadata.
- Returned through Agent-facing APIs.

## 17.2 Provider Access Policy

Provider access MUST be controlled by Runtime security policy.

Policies SHOULD support:

- Allowed providers.
- Allowed model IDs.
- Denied model IDs.
- Maximum request cost.
- Maximum token budget.
- Allowed modalities.
- Data classification restrictions.
- External network restrictions.

## 17.3 Sensitive Data

The Gateway MUST support request metadata indicating data classification.

Suggested classifications:

```lisp
(:public
 :internal
 :confidential
 :restricted)
```

Routing policies MUST be able to exclude providers that do not satisfy the required data-handling policy.

## 17.4 Logging

Logs MUST NOT contain raw credentials.

Raw prompts, user messages, images, audio, and documents MUST NOT be logged by default.

Prompt logging MAY be enabled through an explicit development or debugging policy.

---

# 18. Observability and Cost Accounting

## 18.1 Metrics

The Gateway SHOULD expose:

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

Metrics SHOULD be labeled by provider, model, and request type.

High-cardinality labels such as raw prompt text MUST NOT be used.

## 18.2 Request Trace

Each request SHOULD emit trace spans:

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

## 18.3 Cost Model

Pricing MUST be represented as configurable model metadata.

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

Pricing SHOULD be stored as a rate per million tokens, with explicit currency and effective date.

The Gateway MUST distinguish actual provider-reported cost from estimated cost.

---

# 19. Configuration

## 19.1 Configuration Example

Model gateway and provider capabilities are configured through canonical
RFC-0005 profile sections (`:configuration`, `:bundles`, `:plugins`, and
optional `:extends`/`:patches`/`:governance`). Provider connection values live
in plugin-row `:config`; credentials are referenced through environment or
secret references, never embedded as literals. The following conceptual
S-expression illustrates the mapping:

```lisp
(:id "gateway-provider-example"
 :version "1.0.0"
 :configuration
 (:provider-id :deepseek
  :model "deepseek-chat")
 :bundles (:core-base :core-model :core-providers)
 :plugins
 ((:id :core/model-gateway
   :plugin :core/model-gateway
   :config (:default-policy :balanced
            :middleware (:logging t :tracing t :cost t)))
  (:id :provider/openai-compatible
   :plugin :provider/openai-compatible
   :config (:provider-id :openai
            :base-url "https://api.openai.com/v1"
            :credential-env "OPENAI_API_KEY"))
  (:id :provider/deepseek
   :plugin :provider/deepseek
   :config (:provider-id :deepseek
            :model "deepseek-chat"
            :credential-env "DEEPSEEK_API_KEY"))))
```

`:core/model-gateway` publishes the `:model-gateway` and `:provider-registry`
services; provider plugins register their adapters through that contract.
Routing policies, model aliases, and fallback chains are resolved by the
gateway from effective plugin-row/runtime configuration and provider
capabilities. This example is illustrative. Real model IDs and pricing MUST
come from deployment configuration or provider discovery, not from assumptions
embedded in the implementation.

## 19.2 Configuration Validation

Configuration MUST be validated during Runtime initialization.

Invalid credentials, missing endpoints, invalid routing references, and incompatible model capabilities MUST produce actionable configuration errors.

Secrets MUST be referenced rather than embedded in the configuration file.

---

# 20. Lisp API Usage Examples

## 20.1 Basic Completion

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

## 20.2 Explicit Model Selection

```lisp
(let ((request
        (make-instance 'model-request
          :model "provider/model-id"
          :messages messages)))

  (complete gateway request))
```

An explicit model selection MUST bypass automatic model ranking.

The Gateway MUST still validate capabilities and security policy.

## 20.3 Streaming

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

The actual implementation SHOULD provide a higher-level `with-model-stream` macro to guarantee cleanup.

## 20.4 Tool Calling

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

`handle-agent-tool-calls` belongs to Agent Runtime, not Model Gateway.

## 20.5 Multimodal Input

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

The example URL is illustrative.

Production code MUST validate external media access according to security policy.

---

# 21. Error Handling with Conditions and Restarts

Common Lisp Conditions and Restarts SHOULD be used to provide recoverable failure behavior.

The Gateway SHOULD expose restart options where appropriate:

```text
retry-request
use-fallback-model
select-alternative-provider
abort-request
```

Example:

```lisp
(handler-bind
    ((provider-unavailable-error
       (lambda (condition)
         (declare (ignore condition))
         (invoke-restart
          'use-fallback-model))))

  (complete gateway request))
```

Restarts MUST NOT bypass security policy, request budgets, or required capabilities.

A restart MUST NOT silently turn a failed request into a semantically different operation.

The default behavior when no restart is invoked MUST be to propagate the typed condition to the caller.

---

# 22. Concurrency and Resource Management

## 22.1 Thread Safety

The following components MUST be thread-safe:

- Provider Registry.
- Model Registry.
- Model Router.
- Gateway request execution.
- Stream lifecycle management.
- Provider health registry.

Mutable request-specific state MUST NOT be shared across concurrent requests.

## 22.2 Resource Ownership

Each request owns its:

- Request context.
- Transport response.
- Stream buffer.
- Cancellation token.
- Temporary media resources.
- Temporary provider-specific parsing state.

Resources MUST be released after completion, cancellation, or failure.

## 22.3 Thread Context

The Gateway MUST NOT rely on dynamically bound variables automatically propagating across threads.

Runtime Context, tracing context, and cancellation tokens MUST be passed explicitly or propagated through a defined task-context mechanism.

## 22.4 Shutdown

When Runtime shuts down:

1. New requests MUST be rejected.
2. Active requests SHOULD be drained within a configured timeout.
3. Remaining requests MUST be cancelled.
4. Active streams MUST be closed.
5. Provider adapters MUST be stopped.
6. Transport resources MUST be released.

---

# 23. Testing Requirements

## 23.1 Message IR Tests

Tests MUST cover:

- Every supported message role.
- Every content-part type.
- Metadata and extensions.
- JSON serialization.
- Invalid message construction.
- Unicode content.
- Tool-call/result relationships.

## 23.2 Provider Adapter Tests

Each adapter MUST provide:

- Request serialization tests.
- Response parsing tests.
- Streaming event parsing tests.
- Error normalization tests.
- Capability validation tests.
- Authentication tests.
- Cancellation tests.

Tests MUST use recorded fixtures or mock HTTP transports.

## 23.3 Streaming Tests

Tests MUST verify:

- Event ordering.
- Sequence numbers.
- Partial UTF-8 boundaries.
- Partial JSON tool arguments.
- Stream completion.
- Stream failure.
- Stream cancellation.
- Backpressure.
- Resource cleanup.

## 23.4 Router Tests

Tests MUST verify:

- Capability filtering.
- Explicit model selection.
- Priority routing.
- Cost routing.
- Latency routing.
- Provider health filtering.
- Fallback behavior.
- Hard constraint enforcement.
- Security policy enforcement.

## 23.5 Integration Tests

The initial release MUST include integration tests for:

1. One OpenAI-compatible remote provider.
2. One local OpenAI-compatible inference endpoint.
3. One provider with a distinct protocol adapter.

Integration tests SHOULD be configurable so they can run without production credentials.

---

# 24. Acceptance Criteria

RFC-0006 is considered implemented when:

- [ ] Message IR is independent of provider APIs.
- [ ] All core message roles are supported.
- [ ] Text, image, audio, video, document, and JSON content have defined representations.
- [ ] Tool definitions and tool calls are normalized.
- [ ] Tool execution remains outside the Gateway.
- [ ] Model Response is provider-independent.
- [ ] Streaming events are normalized.
- [ ] Stream cancellation and cleanup work.
- [ ] Provider Adapter protocol is implemented.
- [ ] Provider Registry is scoped to Runtime Context.
- [ ] Model capability discovery is implemented.
- [ ] Model Router supports explicit and policy-based routing.
- [ ] Retry and fallback are bounded and observable.
- [ ] Provider errors are normalized.
- [ ] Request usage is tracked.
- [ ] Model cost estimation is supported.
- [ ] Credentials are protected.
- [ ] Unit and integration tests pass.

---

# 25. Implementation Roadmap

The implementation SHOULD proceed incrementally.

## Phase 1 — Core IR

Implement:

- Message.
- Content Part.
- Text Part.
- Image Part.
- Tool Definition.
- Tool Call.
- Tool Result.
- Model Request.
- Model Response.
- Token Usage.

Deliverable: Provider-independent conversation data model.

## Phase 2 — Basic Provider Adapter

Implement:

- Provider Adapter base class.
- Provider Registry.
- HTTP Transport.
- OpenAI-compatible adapter.
- Basic completion.
- Error normalization.

Deliverable: One working provider integration.

## Phase 3 — Streaming

Implement:

- SSE parser.
- Stream Event hierarchy.
- Model Stream.
- Streaming response normalization.
- Cancellation.
- Backpressure.

Deliverable: Stable streaming API.

## Phase 4 — Tool Calling

Implement:

- Tool Definition serialization.
- Tool Call parsing.
- Tool argument assembly.
- Tool Result representation.
- Tool-call completion events.

Deliverable: Agent Runtime can execute tools through the unified protocol.

## Phase 5 — Model Router

Implement:

- Model Registry.
- Model Capabilities.
- Explicit routing.
- Priority routing.
- Capability filtering.
- Provider health.
- Fallback.

Deliverable: Multi-provider model selection.

## Phase 6 — Multimodal

Implement:

- Image input.
- Document input.
- Audio input/output.
- Video frames.
- Multimodal capability negotiation.

Deliverable: Provider-independent multimodal request model.

## Phase 7 — Production Hardening

Implement:

- Cost accounting.
- Request tracing.
- Rate-limit handling.
- Circuit breaker.
- Request budgets.
- Security policies.
- Integration testing.

Deliverable: Production-ready Model Gateway.

---

# 26. Architectural Decision Records

The following decisions are normative for the initial implementation.

### ADR-001: Canonical Message IR

Decision: Use CLOS classes for Message IR.

Reason:

- Extensibility.
- Type-specific behavior.
- Integration with CLOS generic functions.
- Explicit separation from provider protocols.

### ADR-002: Provider Adapter Isolation

Decision: Every provider MUST be implemented through a Provider Adapter
provided by a provider plugin.

Reason:

- Avoid provider lock-in.
- Keep Agent Runtime stable.
- Make protocol conversion independently testable.
- Allow providers to be installed, disabled, replaced, and rolled back through
  the same kernel plugin lifecycle and service contract.

Provider plugins implement the model-provider contract defined by the
protocol/service-definition libraries; they MUST NOT replace the Model Gateway
contract or depend on concrete Agent Runtime classes.

### ADR-003: Normalized Streaming Events

Decision: Use a normalized event protocol rather than exposing provider SSE events.

Reason:

- Unified Agent Runtime interface.
- Easier event processing.
- Easier testing.
- Provider independence.

### ADR-004: Tool Execution Separation

Decision: Model Gateway only returns tool calls; Tool Runtime executes them.

Reason:

- Security boundary.
- Capability authorization.
- Agent-controlled execution lifecycle.
- Clear separation of model generation and external side effects.

### ADR-005: Policy-Based Routing

Decision: Model Router selects models using explicit capabilities and configurable policies.

Reason:

- Multiple model providers.
- Different model capabilities.
- Cost and latency optimization.
- Resilience and fallback.

### ADR-006: Preserve Provider Extensions

Decision: Provider-specific features MUST be preserved through namespaced extensions when they cannot be normalized.

Reason:

- Avoid loss of functionality.
- Allow incremental support for new provider features.
- Prevent premature abstraction.

### ADR-007: External Media References

Decision: Large media payloads SHOULD use external references rather than being copied into every in-memory message.

Reason:

- Memory efficiency.
- Better persistence.
- Better streaming behavior.
- Easier integration with Blob Storage.

---

# 27. Future RFCs

The following RFCs SHOULD build on this specification:

- **RFC-0009:** Agent Runtime and Context Management.
- **RFC-0008:** Plugin Packaging and Plugin Manager; lifecycle semantics are owned by RFC-0003.
- **RFC-0011:** Multi-Agent Orchestration.
- **RFC-0012:** Execution Backend and Security.
- **RFC-0013:** Memory and Retrieval Architecture.
- **RFC-0014:** Lisp-native DSL.
- **RFC-0015:** Persistence substrate; execution checkpoint/undo/recovery semantics are owned by RFC-0028.
- **RFC-0016:** Development Environment and REPL Integration.
- **RFC-0025:** Lisp Image, Live Programming and Runtime Introspection.
- **RFC-0017:** Observability, Tracing, Evaluation and Agent Quality.
- **RFC-0019:** Developer Experience, Interactive Debugging and Agent Development Workbench.
- **RFC-0027:** RLM and Recursive Inference Runtime.

---

# 28. Final Design Principle

The Model Gateway is the protocol boundary between Agent Runtime and the rapidly changing model ecosystem.

Its long-term stability depends on five rules:

1. Message IR is the canonical internal representation.
2. Provider Adapters own all provider-specific protocol conversion.
3. Streaming is an event protocol, not a provider-specific callback.
4. Tool calls are model outputs, not tool executions.
5. Model Router selects models according to explicit capabilities, policies, and constraints.

The Gateway MUST remain a relatively small, well-defined infrastructure subsystem
provided by the built-in `:core/model-gateway` core plugin; concrete provider
adapters are replaceable provider plugins composed through profile rows.

It SHOULD provide a stable foundation for future Agent Runtime, Multi-Agent Orchestration, multimodal interaction, local inference, and distributed execution without becoming a monolithic AI framework.

## Implementation status (0.5.0)

RFC-0006 is **Accepted** and **Refactored** in the 0.5.0 release. The
provider-neutral contracts, gateway middleware/routing/resilience/accounting,
Model Effect boundary, model lifecycle events and persistence, and
DeepSeek/OpenAI-compatible/Anthropic/Gemini provider plugins with offline
recorded contract tests are implemented and accepted by `./scripts/check.sh`.
Non-blocking hardening follow-ups (multimodal conversion/media limits,
standalone `model-spec`, tri-state capability flags, per-call provider context
keywords, and provider-specific stream buffering limits) are tracked in the
[RFC-0006 gap matrix](../rfc-0006-gap-matrix.md).
