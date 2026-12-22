(in-package #:lisp-harness.tests)

(def-suite :lisp-harness
  :description "Root test suite for lisp-harness.")

(def-suite :lisp-harness.context
  :in :lisp-harness
  :description "Context dependency-injection container tests.")

(def-suite :lisp-harness.context.governance
  :in :lisp-harness.context
  :description "Prompt assembly, workspace instructions, token budgets, compaction, and artifacts tests.")

(def-suite :lisp-harness.kernel
  :in :lisp-harness
  :description "Plugin kernel registry and lifecycle tests.")

(def-suite :lisp-harness.kernel.v2
  :in :lisp-harness.kernel
  :description "Plugin kernel 2.0 scopes, effects, services, typed events, layered config, and transactions tests.")

(def-suite :lisp-harness.config
  :in :lisp-harness
  :description "Plugin configuration contract tests.")

(def-suite :lisp-harness.events
  :in :lisp-harness
  :description "Structured lifecycle event and observer tests.")

(def-suite :lisp-harness.diagnostics
  :in :lisp-harness
  :description "Context-injected diagnostics tests.")

(def-suite :lisp-harness.dynamic
  :in :lisp-harness
  :description "Dynamic plugin start, stop, unload, and replace tests.")

(def-suite :lisp-harness.introspection
  :in :lisp-harness
  :description "Kernel and plugin introspection tests.")

(def-suite :lisp-harness.loader
  :in :lisp-harness
  :description "Plugin descriptor, catalog, and loader tests.")

(def-suite :lisp-harness.llm
  :in :lisp-harness
  :description "LLM provider abstraction tests.")

(def-suite :lisp-harness.llm.providers
  :in :lisp-harness
  :description "Concrete provider adapters, HTTP transport, credentials, and configuration tests.")

(def-suite :lisp-harness.llm.model
  :in :lisp-harness.llm
  :description "LLM message, request, response, and stream model tests.")

(def-suite :lisp-harness.llm.provider
  :in :lisp-harness.llm
  :description "Provider registry, context resolution, and fake provider tests.")

(def-suite :lisp-harness.llm.retry
  :in :lisp-harness.llm
  :description "Retry policy, timeout, error mapping, and client helper tests.")

(def-suite :lisp-harness.llm.stream
  :in :lisp-harness.llm
  :description "Streaming protocol v2, blocks, accumulators, cancellation, fault, and replay tests.")

(def-suite :lisp-harness.tools
  :in :lisp-harness
  :description "Tool call, definition, registry, and execution tests.")

(def-suite :lisp-harness.tools.security
  :in :lisp-harness.tools
  :description "Tool permissions, approval hooks, and filesystem/process boundary tests.")

(def-suite :lisp-harness.tools.pipeline
  :in :lisp-harness.tools
  :description "Centralized tool pipeline, sandbox backend, and concurrency tests.")

(def-suite :lisp-harness.agent
  :in :lisp-harness
  :description "Agent conversation, trace, and bounded turn loop tests.")

(def-suite :lisp-harness.agent.events
  :in :lisp-harness.agent
  :description "Event-sourced runtime, state machine, hooks, controls, and recovery tests.")

(def-suite :lisp-harness.session
  :in :lisp-harness
  :description "Session snapshots, stores, serialization, and replay tests.")

(def-suite :lisp-harness.session.m9
  :in :lisp-harness.session
  :description "Durable session handles, recovery, migrations, queries, forks, and fixtures tests.")

(def-suite :lisp-harness.orchestration
  :in :lisp-harness
  :description "Skills, workflows, and subagent orchestration tests.")

(def-suite :lisp-harness.orchestration.m15
  :in :lisp-harness.orchestration
  :description "M15 layered skill catalog, durable tasks, planning, background jobs, managed subagents, and durable workflows.")

(def-suite :lisp-harness.control
  :in :lisp-harness
  :description "Emacs/SLY control plane and inspection tests.")

(def-suite :lisp-harness.control.m16
  :in :lisp-harness.control
  :description "M16 versioned control protocol, host, approvals, and local transports tests.")

(def-suite :lisp-harness.cli
  :in :lisp-harness
  :description "M16 headless CLI and profile launcher tests.")

(def-suite :lisp-harness.integrations
  :in :lisp-harness
  :description "MCP and LSP external integration client, manager, and tool pipeline tests.")

(def-suite :lisp-harness.hardening
  :in :lisp-harness
  :description "M18 observability, replay/fault fixtures, error codes, OTLP export, and hardening tests.")

(def-suite :lisp-harness.runtime.m19
  :in :lisp-harness
  :description "M19 default runtime assembly, profile v2, MCP/LSP wiring, and context governance tests.")

(def-suite :lisp-harness.builtins.m20
  :in :lisp-harness
  :description "M20 built-in filesystem, shell, web, interaction, artifact, and quant reference tests.")

(def-suite :lisp-harness.cli.m21
  :in :lisp-harness
  :description "M21 interactive CLI/TUI, live events, cancellation, approvals, and human commands tests.")

(def-suite :lisp-harness.cli.m22
  :in :lisp-harness
  :description "M22 headless NDJSON, session lifecycle UX, context/model visibility, and attachments tests.")

(def-suite :lisp-harness.orchestration.m23
  :in :lisp-harness.orchestration
  :description "M23 orchestration productization tools, CLI, control projections, and TUI visibility tests.")

(def-suite :lisp-harness.management.m24
  :in :lisp-harness
  :description "M24 layered profiles/patches, bundles, local plugin management, health, reload, and distribution tests.")

(def-suite :lisp-harness.protocols.m25
  :in :lisp-harness
  :description "M25 ACP/SDK JSON-RPC stdio adapters, codec, cancellation, and control bridge tests.")

(def-suite :lisp-harness.multimodal.m25
  :in :lisp-harness
  :description "M25.2 multimodal attachments, bounded store, read_image, and provider payload tests.")

(def-suite :lisp-harness.execution.adapters.m25
  :in :lisp-harness
  :description "M25.3 persistent terminal/PTY, sandboxed run_code, browser/computer adapters, and worktree tests.")

(def-suite :lisp-harness.integrations.m25
  :in :lisp-harness.integrations
  :description "M25.4 advanced LSP editing/document sync and MCP prompts, elicitation, subscriptions, sampling, auth, and roots tests.")

(def-suite :lisp-harness.ecosystem.m25
  :in :lisp-harness
  :description "M25.5 provider capability catalog, model routing/fallback, remote control client, and OTLP traces/metrics tests.")

(def-suite :lisp-harness.acceptance
  :in :lisp-harness
  :description "End-to-end product acceptance workflows for CLI, providers, tools, sessions, MCP, and observability.")

(def-suite :lisp-harness.live-acceptance
  :in :lisp-harness
  :description "Optional live acceptance template gates, dry-run cost warnings, templates, and local mock orchestration tests.")

(def-suite :lisp-harness.market-mcp
  :in :lisp-harness
  :description "Optional market-data MCP health/diagnostics command, example profile/wrapper, filtering, and guarded tool calls.")

(def-suite :lisp-harness.docs
  :in :lisp-harness
  :description "Bilingual README documentation consistency checker tests.")

(def-suite :lisp-harness.services
  :in :lisp-harness
  :description "M29 application service facade, explicit CLI state, and module split tests.")

(def-suite :lisp-harness.json
  :in :lisp-harness
  :description "Shared JSON codec, conversion, and JSON Schema validation tests.")

(def-suite :lisp-harness.transport
  :in :lisp-harness
  :description "Shared JSON-RPC, framing, process, and HTTP transport tests.")

(def-suite :lisp-harness.configuration
  :in :lisp-harness
  :description "Declarative configuration schema registry, validation, and effective dump tests.")

(def-suite :lisp-harness.platform
  :in :lisp-harness
  :description "M30 injectable platform runtime primitives and deterministic fixtures tests.")

(def-suite :lisp-harness.event.registry
  :in :lisp-harness
  :description "M30 event descriptors, versioning/upcasting, and registered handler dispatch tests.")

(def-suite :lisp-harness.architecture
  :in :lisp-harness
  :description "Architecture dependency boundary and shared IR compatibility tests.")

(def-suite :lisp-harness.m31
  :in :lisp-harness
  :description "M31 model gateway, telemetry instrumentation, correlation, pricing, and OTLP bridge tests.")

(def-suite :lisp-harness.m32
  :in :lisp-harness
  :description "M32 unified execution backends, security manager policies, and runtime integration tests.")

(def-suite :lisp-harness.m33
  :in :lisp-harness
  :description "M33 persistence stores, transactions, leases, idempotency, reconciliation, and startup recovery tests.")

(def-suite :lisp-harness.m34
  :in :lisp-harness
  :description "M34 agent definitions/instances/runs, middleware ordering, pause/resume/recovery, plugin lifecycle completion, and runtime capability provider registration tests.")

(def-suite :lisp-harness.m35
  :in :lisp-harness
  :description "M35 orchestration decomposition, hierarchical budgets, handoffs, supervisors, schedulers, and versioned workflow graphs.")

(def-suite :lisp-harness.example-plugin
  :in :lisp-harness
  :description "Example plugin tests.")

(defun same-elements-p (expected actual)
  "Return true when EXPECTED and ACTUAL contain the same elements."
  (and (null (set-difference expected actual))
       (null (set-difference actual expected))))

(defun run-tests (&optional (suite :lisp-harness))
  "Run SUITE, explain failures, and signal an error if any test fails.

Return true when all tests pass."
  (let ((result-list (fiveam:run suite)))
    (unless (fiveam:explain! result-list)
      (error "FiveAM suite ~S failed." suite))
    t))
