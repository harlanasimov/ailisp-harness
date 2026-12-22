(asdf:defsystem "lisp-harness/platform"
  :description "Injectable platform runtime primitives: clocks, deadlines, sleepers, locks, atomics, cancellation tokens, workers/schedulers, and bounded OS operations."
  :version "0.1.0"
  :pathname "src/platform"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "protocol")
               (:file "clock")
               (:file "native")
               (:file "fake")
               (:file "scheduler")
               (:file "cancellation")
               (:file "platform")))

(asdf:defsystem "lisp-harness"
  :description "A Lisp-native AI agent harness built around a minimal plugin kernel."
  :version "0.1.0"
  :depends-on ("lisp-harness/platform")
  :serial t
  :pathname "src"
  :components ((:module "kernel"
                :serial t
                :components ((:file "package")
                             (:file "version")
                             (:file "protocol")
                             (:file "conditions")
                             (:file "context")
                             (:file "diagnostics")
                             (:file "effects")
                             (:file "scopes")
                             (:file "events")
                             (:file "config")
                             (:file "layered-config")
                             (:file "services")
                             (:file "typed-events")
                             (:file "versions")
                             (:file "plugin")
                             (:file "kernel")
                             (:file "kernel-events")
                             (:file "dynamic")
                             (:file "introspection")
                             (:file "loader"))))
  :in-order-to ((test-op (test-op "lisp-harness-tests"))))


(asdf:defsystem "lisp-harness/config"
  :description "Declarative configuration schema registry, validation, normalizers, and effective-value dumps."
  :version "0.1.0"
  :depends-on ("lisp-harness")
  :pathname "src/config"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "schema")
               (:file "domains")))

(asdf:defsystem "lisp-harness/event-registry"
  :description "Declarative event type descriptors, versioning/upcasting, and consumer handler registry."
  :version "0.1.0"
  :depends-on ("lisp-harness")
  :pathname "src/event-registry"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "registry")))

(asdf:defsystem "lisp-harness/json"
  :description "Shared JSON codec, value conversion, and JSON Schema subset validation."
  :version "0.1.0"
  :depends-on ("lisp-harness")
  :pathname "src/json"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "codec")
               (:file "conversion")))

(asdf:defsystem "lisp-harness/ir"
  :description "Shared provider-independent model/tool intermediate representation."
  :version "0.1.0"
  :depends-on ("lisp-harness")
  :pathname "src/ir"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "tool-schema")))


(asdf:defsystem "lisp-harness/transport"
  :description "Shared JSON-RPC codec, line/Content-Length framing, process runner, and curl HTTP transport primitives."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/json")
  :pathname "src/transport"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "json-rpc")
               (:file "process")
               (:file "http")))

(asdf:defsystem "lisp-harness/security"
  :description "Explicit Security Manager, policy decisions, capabilities, obligations, and context injection."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/platform")
  :pathname "src/security"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "model")
               (:file "capability")))

(asdf:defsystem "lisp-harness/execution-core"
  :description "Execution core: unified backend protocol, profiles, request/result model, execution service, usage ledger, isolation/quota planning, container/remote boundaries, and fail-closed authorization enforcement."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/platform" "lisp-harness/security")
  :pathname "src/execution-core"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "profile")
               (:file "model")
               (:file "ledger")
               (:file "backend")
               (:file "isolation")
               (:file "container")
               (:file "remote")
               (:file "service")))

(asdf:defsystem "lisp-harness/tools"
  :description "Tool calls, definitions, permissions, sandbox policy, and centralized guarded execution pipeline."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/ir" "lisp-harness/telemetry"
               "lisp-harness/security" "lisp-harness/execution-core")
  :pathname "src/tools"
  :serial t
  :components ((:file "package")
               (:file "protocol")
               (:file "conditions")
               (:file "definition")
               (:file "registry")
               (:file "permissions")
               (:file "approval")
               (:file "question")
               (:file "execution-context")
               (:file "sandbox")
               (:file "boundaries")
               (:file "executor")
               (:file "pipeline")))

(asdf:defsystem "lisp-harness/telemetry"
  :description "Internal telemetry model: correlation context, spans, metrics, structured logs, bounded collector, and optional exporter protocol."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/platform")
  :pathname "src/telemetry"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "context")
               (:file "records")
               (:file "collector")))

(asdf:defsystem "lisp-harness/llm"
  :description "LLM provider abstraction: messages, completion/streaming protocols, provider registry, model capability/routing policy, gateway middleware/accounting, retries, timeouts, error mapping, and deterministic fake/recorded providers."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/config" "lisp-harness/ir" "lisp-harness/telemetry")
  :pathname "src/llm"
  :serial t
  :components ((:file "package")
               (:file "protocol")
               (:file "conditions")
               (:file "blocks")
               (:file "model")
               (:file "stream-events")
               (:file "errors")
               (:file "provider")
               (:file "model-capability")
               (:file "routing")
               (:file "stream")
               (:file "retry")
               (:file "gateway-cost")
               (:file "gateway-context")
               (:file "gateway-middleware")
               (:file "client-support")
               (:file "gateway")
               (:file "fake")
               (:file "client")
               (:file "recorded")))


(asdf:defsystem "lisp-harness/execution-adapters"
  :description "Advanced execution adapters: persistent terminal/PTY sessions, sandboxed run_code languages, browser/computer-use adapters, and workspace worktrees."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/config" "lisp-harness/tools"
               "lisp-harness/telemetry" "lisp-harness/security"
               "lisp-harness/execution-core")
  :pathname "src/execution-adapters"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "telemetry")
               (:file "config")
               (:file "adapters")
               (:file "terminal")
               (:file "worktree")
               (:file "execution")))

(asdf:defsystem "lisp-harness/attachments"
  :description "Bounded local multimodal attachment storage, base64/media helpers, and content-block adapters."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/config" "lisp-harness/llm")
  :pathname "src/attachments"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "base64")
               (:file "media")
               (:file "store")))

(asdf:defsystem "lisp-harness/providers"
  :description "Concrete DeepSeek Messages and OpenAI-compatible HTTP/SSE providers, credential-reference resolution, and provider configuration."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/config" "lisp-harness/ir"
               "lisp-harness/json" "lisp-harness/transport"
               "lisp-harness/llm")
  :pathname "src/providers"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "credentials")
               (:file "transport")
               (:file "provider-base")
               (:file "adapter-util")
               (:file "sse-stream")
               (:file "deepseek")
               (:file "openai-compatible")
               (:file "config")))

(asdf:defsystem "lisp-harness/agent"
  :description "Agent runtime: event-sourced conversation/trace, explicit turn/step state machine, hooks, controls, and bounded model/tool loop."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/event-registry" "lisp-harness/tools" "lisp-harness/llm"
               "lisp-harness/telemetry" "lisp-harness/transport")
  :pathname "src/agent"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "event")
               (:file "log")
               (:file "conversation")
               (:file "trace")
               (:file "controls")
               (:file "hooks")
               (:file "context-controller")
               (:file "agent")
               (:file "state")
               (:file "loop-steps")
               (:file "loop")))

(asdf:defsystem "lisp-harness/session"
  :description "Session snapshots, pluggable stores, S-expression persistence, inspection, and replay."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/event-registry" "lisp-harness/tools" "lisp-harness/llm" "lisp-harness/agent")
  :pathname "src/session"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "model")
               (:file "checksum")
               (:file "serialization")
               (:file "event-serialization")
               (:file "replay")
               (:file "store")
               (:file "migration")
               (:file "persistence")
               (:file "projections")
               (:file "query")
               (:file "export")
               (:file "memory-backend")
               (:file "file-backend")
               (:file "fixture")))

(asdf:defsystem "lisp-harness/persistence"
  :description "Persistence protocol: state/event/checkpoint/definition stores, outbox/inbox, idempotency, reconciliation, runtime leases, and startup recovery."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/platform" "lisp-harness/agent" "lisp-harness/session")
  :pathname "src/persistence"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "util")
               (:file "model")
               (:file "event-store")
               (:file "snapshot")
               (:file "delivery")
               (:file "idempotency")
               (:file "reconciliation")
               (:file "service")
               (:file "recovery")))

(asdf:defsystem "lisp-harness/agent-lifecycle"
  :description "Agent definition, instance, and run lifecycle: registries, managers, middleware ordering, scheduling seams, pause/resume, checkpoints, and persistence recovery."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/platform" "lisp-harness/ir" "lisp-harness/llm"
               "lisp-harness/agent" "lisp-harness/session" "lisp-harness/persistence")
  :pathname "src/agent-lifecycle"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "middleware")
               (:file "scheduler")
               (:file "definition")
               (:file "registry")
               (:file "manager")
               (:file "run")))

(asdf:defsystem "lisp-harness/context"
  :description "Context governance: prompt assembly, workspace instructions, token budgets, compaction, and artifacts."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/tools" "lisp-harness/llm" "lisp-harness/agent")
  :pathname "src/context"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "util")
               (:file "prompt")
               (:file "instructions")
               (:file "token-meter")
               (:file "artifacts")
               (:file "compaction")
               (:file "governor")))

(asdf:defsystem "lisp-harness/orchestration"
  :description "Skill loading/selection, agent descriptors, task graphs, scheduling, handoffs, supervisors, versioned workflow graphs, and isolated budgeted subagent orchestration."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/platform" "lisp-harness/security"
               "lisp-harness/execution-core"
               "lisp-harness/tools" "lisp-harness/llm" "lisp-harness/agent"
               "lisp-harness/session")
  :pathname "src/orchestration"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "util")
               (:file "budget")
               (:file "agent-registry")
               (:file "message")
               (:file "skill")
               (:file "skill-catalog")
               (:file "task")
               (:file "planning")
               (:file "scheduler")
               (:file "handoff")
               (:file "supervisor")
               (:file "workflow-definition")
               (:file "workflow-run")
               (:file "workflow-version-definition")
               (:file "workflow-version-events")
               (:file "workflow-version-activity")
               (:file "workflow-version-run")
               (:file "result-aggregation")
               (:file "blackboard")
               (:file "selection")
               (:file "coordination-run")
               (:file "coordinator")
               (:file "coordination-strategy")
               (:file "coordination-strategies")
               (:file "group")
               (:file "subagent")
               (:file "subagent-runtime")
               (:file "projection")
               (:file "product-runtime")
               (:file "product-planning-tools")
               (:file "product-subagent-tools")
               (:file "product-workflow-tools")
               (:file "product-job-task-tools")
               (:file "product-tools")))

(asdf:defsystem "lisp-harness/control"
  :description "SLY/SLIME-friendly control plane and read-only inspection for kernels, plugins, sessions, and agent traces."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/event-registry"
               "lisp-harness/tools" "lisp-harness/llm"
               "lisp-harness/agent" "lisp-harness/session"
               "lisp-harness/orchestration")
  :pathname "src/control"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "protocol")
               (:file "errors")
               (:file "plane")
               (:file "inspect")
               (:file "human-command")
               (:file "host")
               (:module "services"
                :serial t
                :components ((:file "session")
                             (:file "approval")
                             (:file "agent")
                             (:file "orchestration")
                             (:file "management")
                             (:file "diagnostics")
                             (:file "protocol")))
               (:file "event-handlers")
               (:file "transport")
               (:file "client")))

(asdf:defsystem "lisp-harness/protocols"
  :description "External protocol adapters: ACP and SDK JSON-RPC stdio endpoints over the control host or application service facade."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/control" "lisp-harness/services"
               "lisp-harness/json" "lisp-harness/transport")
  :pathname "src/protocols"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "wire")
               (:file "json-rpc")
               (:file "adapter")
               (:file "sdk")
               (:file "acp")))

(asdf:defsystem "lisp-harness/services"
  :description "Application service layer: headless profile composition and a single facade over control, runtime, management, observability, and export services."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/config" "lisp-harness/llm" "lisp-harness/providers"
               "lisp-harness/session" "lisp-harness/context" "lisp-harness/attachments"
               "lisp-harness/observability" "lisp-harness/management" "lisp-harness/runtime" "lisp-harness/orchestration"
               "lisp-harness/persistence" "lisp-harness/control")
  :pathname "src/services"
  :serial t
  :components ((:file "package")
               (:file "profile")
               (:file "attachments")
               (:file "application")))

(asdf:defsystem "lisp-harness/integrations"
  :description "External integrations: MCP stdio/HTTP clients and manager plus LSP code-navigation tools over the guarded tool pipeline."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/config" "lisp-harness/tools" "lisp-harness/context"
               "lisp-harness/providers" "lisp-harness/json"
               "lisp-harness/telemetry" "lisp-harness/transport")
  :pathname "src/integrations"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "util")
               (:file "process")
               (:file "mcp-auth")
               (:file "mcp-config")
               (:file "mcp-client")
               (:file "mcp-features")
               (:file "mcp-manager")
               (:file "lsp-config")
               (:file "lsp-features")
               (:file "lsp-edit")
               (:file "lsp-manager")))


(asdf:defsystem "lisp-harness/builtins"
  :description "Built-in filesystem, shell, web, interaction, and artifact tools over the guarded tool pipeline."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/config" "lisp-harness/tools" "lisp-harness/context"
               "lisp-harness/telemetry" "lisp-harness/providers" "lisp-harness/attachments"
               "lisp-harness/execution-adapters" "lisp-harness/json"
               "lisp-harness/transport")
  :pathname "src/builtins"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "util")
               (:file "web-config")
               (:file "filesystem")
               (:file "image")
               (:file "process")
               (:file "advanced")
               (:file "web")
               (:file "interaction")
               (:file "catalog")))

(asdf:defsystem "lisp-harness/runtime"
  :description "Default runtime assembly: profile v2 configuration, tool/context governance wiring, MCP/LSP managers, and agent factory."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/config" "lisp-harness/tools"
               "lisp-harness/llm" "lisp-harness/agent" "lisp-harness/session"
               "lisp-harness/context" "lisp-harness/orchestration"
               "lisp-harness/integrations" "lisp-harness/providers"
               "lisp-harness/attachments" "lisp-harness/security"
               "lisp-harness/execution-core"
               "lisp-harness/execution-adapters" "lisp-harness/builtins"
               "lisp-harness/agent-lifecycle")
  :pathname "src/runtime"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "config")
               (:file "capabilities")
               (:file "runtime")))

(asdf:defsystem "lisp-harness/management"
  :description "Layered profile composition, local plugin store/CLI management, bundles, health diagnostics, and reload UX."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/config" "lisp-harness/runtime"
               "lisp-harness/providers")
  :pathname "src/management"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "profile")
               (:file "plugins")
               (:file "health")))

(asdf:defsystem "lisp-harness/cli"
  :description "Headless CLI: explicit context/session state, thin command handlers, streaming renderers, and control transports over the application service layer."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/event-registry" "lisp-harness/control"
               "lisp-harness/services" "lisp-harness/protocols" "lisp-harness/json")
  :pathname "src/cli"
  :serial t
  :components ((:file "package")
               (:file "context")
               (:file "parser")
               (:file "json")
               (:file "interactive")
               (:file "commands")
               (:file "render")
               (:file "session-handlers")
               (:file "agent-handlers")
               (:file "management-handlers")
               (:file "transport-handlers")
               (:file "cli")))

(asdf:defsystem "lisp-harness/observability"
  :description "Optional OTLP/HTTP log/event exporter over session logs plus telemetry collector bridge."
  :version "0.1.0"
  :depends-on ("lisp-harness" "lisp-harness/event-registry"
               "lisp-harness/session" "lisp-harness/json"
               "lisp-harness/telemetry" "lisp-harness/transport")
  :pathname "src/observability"
  :serial t
  :components ((:file "package")
               (:file "conditions")
               (:file "otlp")
               (:file "telemetry")
               (:file "telemetry-bridge")))

(asdf:defsystem "lisp-harness/plugin-example"
  :description "Minimal example plugin demonstrating the lisp-harness plugin protocol."
  :version "0.1.0"
  :depends-on ("lisp-harness")
  :pathname "plugins/example"
  :serial t
  :components ((:file "package")
               (:file "example")))
