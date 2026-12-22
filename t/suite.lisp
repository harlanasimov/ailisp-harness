(in-package #:ailh-tests)

(def-suite :ailh
  :description "Root test suite for ailh.")

(def-suite :ailh-context
  :in :ailh
  :description "Context dependency-injection container tests.")

(def-suite :ailh-context-governance
  :in :ailh-context
  :description "Prompt assembly, workspace instructions, token budgets, compaction, and artifacts tests.")

(def-suite :ailh-kernel
  :in :ailh
  :description "Plugin kernel registry and lifecycle tests.")

(def-suite :ailh-kernel-v2
  :in :ailh-kernel
  :description "Plugin kernel 2.0 scopes, effects, services, typed events, layered config, and transactions tests.")

(def-suite :ailh-config
  :in :ailh
  :description "Plugin configuration contract tests.")

(def-suite :ailh-events
  :in :ailh
  :description "Structured lifecycle event and observer tests.")

(def-suite :ailh-diagnostics
  :in :ailh
  :description "Context-injected diagnostics tests.")

(def-suite :ailh-dynamic
  :in :ailh
  :description "Dynamic plugin start, stop, unload, and replace tests.")

(def-suite :ailh-introspection
  :in :ailh
  :description "Kernel and plugin introspection tests.")

(def-suite :ailh-loader
  :in :ailh
  :description "Plugin descriptor, catalog, and loader tests.")

(def-suite :ailh-llm
  :in :ailh
  :description "LLM provider abstraction tests.")

(def-suite :ailh-llm-providers
  :in :ailh
  :description "Concrete provider adapters, HTTP transport, credentials, and configuration tests.")

(def-suite :ailh-llm-model
  :in :ailh-llm
  :description "LLM message, request, response, and stream model tests.")

(def-suite :ailh-llm-provider
  :in :ailh-llm
  :description "Provider registry, context resolution, and fake provider tests.")

(def-suite :ailh-llm-retry
  :in :ailh-llm
  :description "Retry policy, timeout, error mapping, and client helper tests.")

(def-suite :ailh-llm-stream
  :in :ailh-llm
  :description "Streaming protocol v2, blocks, accumulators, cancellation, fault, and replay tests.")

(def-suite :ailh-tools
  :in :ailh
  :description "Tool call, definition, registry, and execution tests.")

(def-suite :ailh-tools-security
  :in :ailh-tools
  :description "Tool permissions, approval hooks, and filesystem/process boundary tests.")

(def-suite :ailh-tools-pipeline
  :in :ailh-tools
  :description "Centralized tool pipeline, sandbox backend, and concurrency tests.")

(def-suite :ailh-agent
  :in :ailh
  :description "Agent conversation, trace, and bounded turn loop tests.")

(def-suite :ailh-agent-events
  :in :ailh-agent
  :description "Event-sourced runtime, state machine, hooks, controls, and recovery tests.")

(def-suite :ailh-session
  :in :ailh
  :description "Session snapshots, stores, serialization, and replay tests.")

(def-suite :ailh-session-m9
  :in :ailh-session
  :description "Durable session handles, recovery, migrations, queries, forks, and fixtures tests.")

(def-suite :ailh-orchestration
  :in :ailh
  :description "Skills, workflows, and subagent orchestration tests.")

(def-suite :ailh-orchestration-m15
  :in :ailh-orchestration
  :description "M15 layered skill catalog, durable tasks, planning, background jobs, managed subagents, and durable workflows.")

(def-suite :ailh-control
  :in :ailh
  :description "Emacs/SLY control plane and inspection tests.")

(def-suite :ailh-control-m16
  :in :ailh-control
  :description "M16 versioned control protocol, host, approvals, and local transports tests.")

(def-suite :ailh-cli
  :in :ailh
  :description "M16 headless CLI and profile launcher tests.")

(def-suite :ailh-integrations
  :in :ailh
  :description "MCP and LSP external integration client, manager, and tool pipeline tests.")

(def-suite :ailh-hardening
  :in :ailh
  :description "M18 observability, replay/fault fixtures, error codes, OTLP export, and hardening tests.")

(def-suite :ailh-runtime-m19
  :in :ailh
  :description "M19 default runtime assembly, profile v2, MCP/LSP wiring, and context governance tests.")

(def-suite :ailh-builtins-m20
  :in :ailh
  :description "M20 built-in filesystem, shell, web, interaction, artifact, and quant reference tests.")

(def-suite :ailh-cli-m21
  :in :ailh
  :description "M21 interactive CLI/TUI, live events, cancellation, approvals, and human commands tests.")

(def-suite :ailh-cli-m22
  :in :ailh
  :description "M22 headless NDJSON, session lifecycle UX, context/model visibility, and attachments tests.")

(def-suite :ailh-orchestration-m23
  :in :ailh-orchestration
  :description "M23 orchestration productization tools, CLI, control projections, and TUI visibility tests.")

(def-suite :ailh-management-m24
  :in :ailh
  :description "M24 layered profiles/patches, bundles, local plugin management, health, reload, and distribution tests.")

(def-suite :ailh-protocols-m25
  :in :ailh
  :description "M25 ACP/SDK JSON-RPC stdio adapters, codec, cancellation, and control bridge tests.")

(def-suite :ailh-multimodal-m25
  :in :ailh
  :description "M25.2 multimodal attachments, bounded store, read_image, and provider payload tests.")

(def-suite :ailh-execution-adapters-m25
  :in :ailh
  :description "M25.3 persistent terminal/PTY, sandboxed run_code, browser/computer adapters, and worktree tests.")

(def-suite :ailh-integrations-m25
  :in :ailh-integrations
  :description "M25.4 advanced LSP editing/document sync and MCP prompts, elicitation, subscriptions, sampling, auth, and roots tests.")

(def-suite :ailh-ecosystem-m25
  :in :ailh
  :description "M25.5 provider capability catalog, model routing/fallback, remote control client, and OTLP traces/metrics tests.")

(def-suite :ailh-acceptance
  :in :ailh
  :description "End-to-end product acceptance workflows for CLI, providers, tools, sessions, MCP, and observability.")

(def-suite :ailh-live-acceptance
  :in :ailh
  :description "Optional live acceptance template gates, dry-run cost warnings, templates, and local mock orchestration tests.")

(def-suite :ailh-market-mcp
  :in :ailh
  :description "Optional market-data MCP health/diagnostics command, example profile/wrapper, filtering, and guarded tool calls.")

(def-suite :ailh-docs
  :in :ailh
  :description "Bilingual README documentation consistency checker tests.")

(def-suite :ailh-services
  :in :ailh
  :description "M29 application service facade, explicit CLI state, and module split tests.")

(def-suite :ailh-json
  :in :ailh
  :description "Shared JSON codec, conversion, and JSON Schema validation tests.")

(def-suite :ailh-transport
  :in :ailh
  :description "Shared JSON-RPC, framing, process, and HTTP transport tests.")

(def-suite :ailh-configuration
  :in :ailh
  :description "Declarative configuration schema registry, validation, and effective dump tests.")

(def-suite :ailh-platform
  :in :ailh
  :description "M30 injectable platform runtime primitives and deterministic fixtures tests.")

(def-suite :ailh-event-registry
  :in :ailh
  :description "M30 event descriptors, versioning/upcasting, and registered handler dispatch tests.")

(def-suite :ailh-architecture
  :in :ailh
  :description "Architecture dependency boundary and shared IR compatibility tests.")

(def-suite :ailh-compliance
  :in :ailh
  :description "Repository, license, ASDF metadata, and layout compliance tests.")

(def-suite :ailh-m31
  :in :ailh
  :description "M31 model gateway, telemetry instrumentation, correlation, pricing, and OTLP bridge tests.")

(def-suite :ailh-m32
  :in :ailh
  :description "M32 unified execution backends, security manager policies, and runtime integration tests.")

(def-suite :ailh-m33
  :in :ailh
  :description "M33 persistence stores, transactions, leases, idempotency, reconciliation, and startup recovery tests.")

(def-suite :ailh-m34
  :in :ailh
  :description "M34 agent definitions/instances/runs, middleware ordering, pause/resume/recovery, plugin lifecycle completion, and runtime capability provider registration tests.")

(def-suite :ailh-m35
  :in :ailh
  :description "M35 orchestration decomposition, hierarchical budgets, handoffs, supervisors, schedulers, and versioned workflow graphs.")

(def-suite :ailh-example-plugin
  :in :ailh
  :description "Example plugin tests.")

(defun same-elements-p (expected actual)
  "Return true when EXPECTED and ACTUAL contain the same elements."
  (and (null (set-difference expected actual))
       (null (set-difference actual expected))))

(defun run-tests (&optional (suite :ailh))
  "Run SUITE, explain failures, and signal an error if any test fails.

Return true when all tests pass."
  (let ((result-list (fiveam:run suite)))
    (unless (fiveam:explain! result-list)
      (error "FiveAM suite ~S failed." suite))
    t))
