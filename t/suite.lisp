(in-package #:ailh-tests)

(def-suite :ailh
  :description "Root test suite for ailh.")

(def-suite :ailh-boot
  :in :ailh
  :description "Bootstrap host profile composition, plugin-tree lifecycle, and host-mode launch tests.")

(def-suite :ailh-composition
  :in :ailh-boot
  :description "R4 Bundle, Profile, Composition Manager, composition lock manifest, governance, and profile switching tests.")

(def-suite :ailh-context
  :in :ailh
  :description "Context dependency-injection container tests.")

(def-suite :ailh-composition
  :in :ailh-boot
  :description "R4 Bundle, Profile, Composition Manager, composition lock manifest, governance, and profile switching tests.")

(def-suite :ailh-context-governance
  :in :ailh-context
  :description "Prompt assembly, workspace instructions, token budgets, compaction, and artifacts tests.")

(def-suite :ailh-content
  :in :ailh
  :description "Shared content identity, locator, digest, artifact, spill, and attachment contract tests.")

(def-suite :ailh-security
  :in :ailh
  :description "Security principal, request, policy, decision, audit-level, and capability contract tests.")

(def-suite :ailh-identity
  :in :ailh
  :description "RFC-0023 identity, principal, credential-reference authentication, tenant, delegation, trust, and federation contract tests.")

(def-suite :ailh-kernel
  :in :ailh
  :description "Plugin kernel registry and lifecycle tests.")

(def-suite :ailh-lifecycle-faults
  :in :ailh
  :description "Lifecycle fault-injection tests for startup, stop/replace, services, resources, rollback, and health.")

(def-suite :ailh-plugin-manager
  :in :ailh
  :description "Plugin manager discovery, registration, lifecycle transitions, dependency ordering, shutdown bounds, and recovery tests.")

(def-suite :ailh-security-review
  :in :ailh
  :description "Security review: manifest parsing, protected services, trust, redaction, overrides, and tool boundaries.")

(def-suite :ailh-performance-caching
  :in :ailh
  :description "Performance caching: scoped service resolution invalidation and prompt assembly hot paths.")

(def-suite :ailh-kernel-v2
  :in :ailh-kernel
  :description "Plugin kernel 2.0 scopes, effects, services, typed events, layered config, and transactions tests.")

(def-suite :ailh-service-event
  :in :ailh-kernel
  :description "R3 service lifecycle, definition, replacement, governance, and event delivery semantics tests.")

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

(def-suite :ailh-llm-contract
  :in :ailh-llm
  :description "RFC-0006 provider-neutral message, stream, response, error, and capability contract tests.")

(def-suite :ailh-llm-provider-contract
  :in :ailh-llm
  :description "Offline provider adapter contract tests, recorded HTTP/SSE fixtures, and provider plugin lifecycle tests.")

(def-suite :ailh-llm-provider
  :in :ailh-llm
  :description "Provider registry, context resolution, and fake provider tests.")

(def-suite :ailh-llm-retry
  :in :ailh-llm
  :description "Retry policy, timeout, error mapping, and client helper tests.")

(def-suite :ailh-llm-stream
  :in :ailh-llm
  :description "Block streaming protocol, accumulators, cancellation, fault, and replay tests.")

(def-suite :ailh-llm-resilience
  :in :ailh-llm
  :description "Request context, middleware, routing, circuit breaker, retry, access policy, and accounting tests.")

(def-suite :ailh-llm-effect
  :in :ailh-llm
  :description "Model Effect handler lifecycle, policy, authorization, cancellation, deadline, budget, and audit tests.")

(def-suite :ailh-llm-events
  :in :ailh-llm
  :description "Model lifecycle event order, accounting, redaction, and aggregation tests.")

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

(def-suite :ailh-agent-protocol
  :in :ailh-agent
  :description "Agent runtime protocol, fake runtime conformance, transitions, event query, context hooks, tool dispatch, and lifecycle observation tests.")

(def-suite :ailh-agent-effect
  :in :ailh-agent
  :description "Agent Loop Model Effect routing, policy/authorization fail-closed, timeout/cancellation, and no-bypass boundary tests.")

(def-suite :ailh-agent-model-event-persistence
  :in :ailh-agent
  :description "Model event persistence codecs, redaction, replay, and outbox tests.")

(def-suite :ailh-session
  :in :ailh
  :description "Session snapshots, stores, serialization, and replay tests.")

(def-suite :ailh-task
  :in :ailh
  :description "RFC-0010 Task domain, lifecycle, dependency DAG, completion criteria, and authorization tests.")

(def-suite :ailh-memory
  :in :ailh
  :description "RFC-0013 Memory and knowledge model, policy, retrieval, graph, consolidation, and plugin tests.")

(def-suite :ailh-workspace
  :in :ailh
  :description "RFC-0010 Workspace domain, lifecycle, resource references, retention, and authorization tests.")

(def-suite :ailh-session-m9
  :in :ailh-session
  :description "Durable session handles, recovery, migrations, queries, forks, and fixtures tests.")

(def-suite :ailh-workflow
  :in :ailh
  :description "RFC-0021 workflow definitions, planning, durable execution, approvals, waits, and recovery tests.")

(def-suite :ailh-orchestration
  :in :ailh
  :description "Skills, workflows, and subagent orchestration tests.")

(def-suite :ailh-orchestration-m15
  :in :ailh-orchestration
  :description "Layered skill catalog, durable tasks, planning, background jobs, managed subagents, and durable workflows.")

(def-suite :ailh-observability
  :in :ailh
  :description "Observability event bridge, OTLP export, provenance/cost hooks, and extension-seam tests.")

(def-suite :ailh-control
  :in :ailh
  :description "Emacs/SLY control plane and inspection tests.")

(def-suite :ailh-control-m16
  :in :ailh-control
  :description "Versioned control protocol, host, approvals, and local transports tests.")

(def-suite :ailh-cli
  :in :ailh
  :description "Headless CLI and profile launcher tests.")

(def-suite :ailh-integrations
  :in :ailh
  :description "MCP and LSP external integration client, manager, and tool pipeline tests.")

(def-suite :ailh-hardening
  :in :ailh
  :description "Observability, replay/fault fixtures, error codes, OTLP export, and hardening tests.")

(def-suite :ailh-runtime
  :in :ailh
  :description "Runtime composition root, profile/config normalization, capability registration, and report tests.")

(def-suite :ailh-runtime-m19
  :in :ailh-runtime
  :description "Default runtime assembly, profile composition, MCP/LSP wiring, and context governance tests.")

(def-suite :ailh-builtins-m20
  :in :ailh
  :description "Built-in filesystem, shell, web, interaction, artifact, and research-flow tests.")

(def-suite :ailh-cli-m21
  :in :ailh
  :description "Interactive CLI/TUI, live events, cancellation, approvals, and human commands tests.")

(def-suite :ailh-cli-m22
  :in :ailh
  :description "Headless NDJSON, session lifecycle UX, context/model visibility, and attachments tests.")

(def-suite :ailh-orchestration-m23
  :in :ailh-orchestration
  :description "Orchestration tools, CLI, control projections, and TUI visibility tests.")

(def-suite :ailh-management
  :in :ailh
  :description "Management plane: layered profiles, bundles, plugin store/management, health, and reload tests.")

(def-suite :ailh-management-m24
  :in :ailh-management
  :description "Layered profiles/patches, bundles, local plugin management, health, reload, and distribution tests.")

(def-suite :ailh-protocols
  :in :ailh
  :description "Protocol adapters: control wire, JSON-RPC 2.0, SDK, and ACP stdio translation tests.")

(def-suite :ailh-protocols-m25
  :in :ailh-protocols
  :description "ACP/SDK JSON-RPC stdio adapters, codec, cancellation, and control bridge tests.")

(def-suite :ailh-multimodal-m25
  :in :ailh
  :description "Multimodal attachments, bounded store, read_image, and provider payload tests.")

(def-suite :ailh-execution-adapters-m25
  :in :ailh
  :description "Persistent terminal/PTY, sandboxed run_code, browser/computer adapters, and worktree tests.")

(def-suite :ailh-integrations-m25
  :in :ailh-integrations
  :description "Advanced LSP editing/document sync and MCP prompts, elicitation, subscriptions, sampling, auth, and roots tests.")

(def-suite :ailh-ecosystem-m25
  :in :ailh
  :description "Provider capability catalog, model routing/fallback, remote control client, and OTLP traces/metrics tests.")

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
  :description "README documentation consistency checker tests.")

(def-suite :ailh-services
  :in :ailh
  :description "Application service facade, explicit CLI state, and module boundary tests.")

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
  :description "Injectable platform runtime primitives and deterministic fixtures tests.")

(def-suite :ailh-event-catalog
  :in :ailh
  :description "Event descriptors, versioning/upcasting, and registered handler dispatch tests.")

(def-suite :ailh-definition-registry
  :in :ailh
  :description "Shared definition descriptor, lifecycle/versioning, and domain adaptation tests.")

(def-suite :ailh-architecture
  :in :ailh
  :description "Architecture dependency boundary and compatibility-shim removal tests.")

(def-suite :ailh-compliance
  :in :ailh
  :description "Repository, license, ASDF metadata, and layout compliance tests.")

(def-suite :ailh-all-plugin-compliance
  :in :ailh
  :description "Consolidated dependency guards, host allowlist, no-direct-constructor checks, core plugin contract matrix, and tree boot matrix.")

(def-suite :ailh-m31
  :in :ailh
  :description "Model gateway, telemetry instrumentation, correlation, pricing, and OTLP bridge tests.")

(def-suite :ailh-m32
  :in :ailh
  :description "Unified execution backends, security manager policies, and runtime integration tests.")

(def-suite :ailh-m33
  :in :ailh
  :description "Persistence stores, transactions, leases, idempotency, reconciliation, and startup recovery tests.")

(def-suite :ailh-persistence-conformance
  :in :ailh
  :description "Reusable memory/file persistence backend contracts, recovery, session replay, export, and fork tests.")

(def-suite :ailh-persistence-relational
  :in :ailh
  :description "SQL persistence substrate, SQLite/PostgreSQL provider plugins, and provider conformance tests.")

(def-suite :ailh-persistence-domain-wiring
  :in :ailh
  :description "Domain persistence codec/snapshot registrations and durable outbox delivery tests.")

(def-suite :ailh-m34
  :in :ailh
  :description "Agent definitions/instances/runs, middleware ordering, pause/resume/recovery, plugin lifecycle completion, and runtime capability provider registration tests.")

(def-suite :ailh-m35
  :in :ailh
  :description "Orchestration decomposition, hierarchical budgets, handoffs, supervisors, schedulers, and versioned workflow graphs.")

(def-suite :ailh-rfc0011
  :in :ailh
  :description "RFC-0011 target orchestration message delivery, task plans, coordination API, run manager, capability delegation, and restart policies.")

(def-suite :ailh-hello-plugin
  :in :ailh
  :description "Reference HELLO plugin tests.")

(def-suite :ailh-core-plugins
  :in :ailh
  :description "Pilot core plugins for observability, skills, model gateway, and providers.")

(def-suite :ailh-example-core-plugin
  :in :ailh
  :description "Minimal example core plugin module following the core plugin template.")

(def-suite :ailh-plugin-contributions
  :in :ailh
  :description "End-to-end scoped plugin contributions resolved by runtime agents.")

(def-suite :ailh-plugin-replacement
  :in :ailh
  :description "Pilot plugin replacement, disable/re-enable, and rollback tests.")

(def-suite :ailh-storage-plugins
  :in :ailh
  :description "Session, persistence, content, and attachment core plugins with replaceable storage providers.")

(def-suite :ailh-property
  :in :ailh
  :description "Deterministic property-style invariants for JSON, session serialization, and version comparison.")

(def-suite :ailh-portability
  :in :ailh
  :description "Implementation-portability contracts using injectable adapters and encoding-independent serialization.")

(def-suite :ailh-stress
  :in :ailh
  :description "Bounded stress workloads for JSON payloads, session logs, locks, atomics, threads, and schedulers.")

(def-suite :ailh-protocol-conformance
  :in :ailh
  :description "Protocol conformance fixtures for event codecs, definition registries, runtime protocol, and the end-to-end sample module.")

(def-suite :ailh-orchestration-conformance
  :in :ailh
  :description "Deterministic orchestration scheduling, DAG validation, durable recovery, approvals, and skill selection conformance tests.")

(def-suite :ailh-m45a
  :in :ailh
  :description "RFC-0012 M45A execution backend/service split, isolation sessions, and :execution/submit Effect tests.")

(def-suite :ailh-security-execution-conformance
  :in :ailh
  :description "Security and execution conformance tests for fail-closed policy, timeout/cancel, sandbox/quota, audit correlation, and portability boundaries.")

(def-suite :ailh-application-control-observability-contract
  :in :ailh
  :description "Application, control, and observability contract tests for profile precedence, control lifecycle, query/command separation, and span/event correlation.")

(defun same-elements-p (expected actual)
  "Return true when EXPECTED and ACTUAL contain the same elements."
  (and (null (set-difference expected actual))
       (null (set-difference actual expected))))

(defun %xml-escape (value)
  (with-output-to-string (stream)
    (loop for character across (princ-to-string value)
          do (case character
               (#\& (write-string "&amp;" stream))
               (#\< (write-string "&lt;" stream))
               (#\> (write-string "&gt;" stream))
               (#\" (write-string "&quot;" stream))
               (#\' (write-string "&apos;" stream))
               (t (write-char character stream))))))

(defun %test-report-directory ()
  (let ((configured (uiop:getenv "AILH_TEST_REPORT_DIR")))
    (if (and configured (plusp (length configured)))
        (uiop:ensure-directory-pathname configured)
        (merge-pathnames "build/reports/" (asdf:system-source-directory "ailh")))))

(defun %fiveam-case-label (test-case)
  (let ((name (fiveam::name test-case)))
    (if name (princ-to-string name) "unnamed-test")))

(defun %fiveam-suite-label (test-case)
  (let* ((suite (fiveam::test-suite test-case))
         (name (and suite (fiveam::name suite))))
    (if name (princ-to-string name) "unassigned")))

(defun %write-junit-report (results suite pathname)
  (let ((cases (make-hash-table :test #'eq))
        (order '())
        (failure-count 0)
        (skipped-count 0))
    (dolist (result results)
      (let ((case (fiveam::test-case result)))
        (multiple-value-bind (existing present-p) (gethash case cases)
          (declare (ignore existing))
          (unless present-p
            (setf (gethash case cases) nil)
            (push case order)))
        (push result (gethash case cases))))
    (let ((entries '()))
      (dolist (case (nreverse order))
        (let* ((case-results (reverse (gethash case cases)))
               (failures (remove-if-not #'fiveam::test-failure-p case-results))
               (skips (remove-if-not #'fiveam::test-skipped-p case-results))
               (classname (%fiveam-suite-label case))
               (name (%fiveam-case-label case)))
          (cond
            (failures
             (incf failure-count)
             (push (list classname name :failure
                         (mapcar #'fiveam::reason failures))
                   entries))
            (skips
             (incf skipped-count)
             (push (list classname name :skipped
                         (mapcar #'fiveam::reason skips))
                   entries))
            (t (push (list classname name :passed nil) entries)))))
      (with-open-file (stream pathname
                              :direction :output
                              :if-exists :supersede
                              :if-does-not-exist :create
                              :external-format :utf-8)
        (format stream "<?xml version=\"1.0\" encoding=\"UTF-8\"?>~%")
        (format stream "<testsuites tests=\"~D\" failures=\"~D\" skipped=\"~D\">~%"
                (length entries) failure-count skipped-count)
        (format stream "  <testsuite name=\"~A\" tests=\"~D\" failures=\"~D\" errors=\"0\" skipped=\"~D\" time=\"0\">~%"
                (%xml-escape suite) (length entries) failure-count skipped-count)
        (dolist (entry (nreverse entries))
          (destructuring-bind (classname name status messages) entry
            (format stream "    <testcase classname=\"~A\" name=\"~A\">~%"
                    (%xml-escape classname) (%xml-escape name))
            (ecase status
              (:passed nil)
              (:skipped
               (format stream "      <skipped message=\"~A\"/>~%"
                       (%xml-escape (or (first messages) "skipped"))))
              (:failure
               (format stream "      <failure message=\"~A\">~A</failure>~%"
                       (%xml-escape (or (first messages) "failed"))
                       (%xml-escape (format nil "~{~A~%~^~}" messages)))))
            (format stream "    </testcase>~%")))
        (format stream "  </testsuite>~%")
        (format stream "</testsuites>~%")))))

(defun %write-test-summary (results suite pathname)
  (multiple-value-bind (num-checks passed-list passed-count passed-pct
                        skipped-list skipped-count skipped-pct
                        failed-list failed-count failed-pct)
      (fiveam::partition-results results)
    (declare (ignore passed-list passed-pct skipped-pct failed-pct))
    (with-open-file (stream pathname
                            :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
      (format stream "Suite: ~A~%Checks: ~D~%Passed: ~D~%Skipped: ~D~%Failed: ~D~%"
              suite num-checks passed-count skipped-count failed-count)
      (when failed-list
        (format stream "~%Failures:~%")
        (dolist (result failed-list)
          (format stream "- ~A/~A: ~A~%"
                  (%fiveam-suite-label (fiveam::test-case result))
                  (%fiveam-case-label (fiveam::test-case result))
                  (fiveam::reason result))))
      (when skipped-list
        (format stream "~%Skips:~%")
        (dolist (result skipped-list)
          (format stream "- ~A/~A: ~A~%"
                  (%fiveam-suite-label (fiveam::test-case result))
                  (%fiveam-case-label (fiveam::test-case result))
                  (fiveam::reason result)))))))

(defun write-test-reports (results suite)
  "Write JUnit XML and summary reports for RESULTS of SUITE.

Reports are written under AILH_TEST_REPORT_DIR or build/reports/."
  (let* ((directory (%test-report-directory))
         (junit-path (merge-pathnames "fiveam-junit.xml" directory))
         (summary-path (merge-pathnames "fiveam-summary.txt" directory)))
    (ensure-directories-exist directory)
    (%write-junit-report results suite junit-path)
    (%write-test-summary results suite summary-path)
    (values junit-path summary-path)))

(defun run-tests (&optional (suite :ailh))
  "Run SUITE, explain failures, write reports, and signal an error on failure.

Return true when all tests pass."
  (let* ((result-list (fiveam:run suite))
         (success (fiveam:explain! result-list)))
    (write-test-reports result-list suite)
    (unless success
      (error "FiveAM suite ~S failed." suite))
    t))


(def-suite :ailh-security-execution-plugins
  :in :ailh
  :description "Protected security and execution core plugin tests.")

(def-suite :ailh-composition
  :in :ailh-boot
  :description "R4 Bundle, Profile, Composition Manager, composition lock manifest, governance, and profile switching tests.")

(def-suite :ailh-context-plugins
  :in :ailh
  :description "Context/system-prompt core plugin tests.")

(def-suite :ailh-tools-integration-plugins
  :in :ailh
  :description "Tools, guarded executor, built-in tools, and MCP/LSP integration plugin tests.")

(def-suite :ailh-agent-plugins
  :in :ailh
  :description "Agent registry, loop, and lifecycle core plugin tests.")

(def-suite :ailh-orchestration-plugins
  :in :ailh
  :description "Workflow, orchestration, scheduler, and subagent core plugin tests.")

(def-suite :ailh-agent-scope-isolation
  :in :ailh
  :description "Per-agent context/scope isolation, preset overrides, and disposal tests.")

(def-suite :ailh-runtime-host-composition
  :in :ailh
  :description "Host composition, service resolution, and runtime composition tests.")

(def-suite :ailh-dsl
  :in :ailh
  :description "RFC-0014 Lisp-native definition DSL, unified versioned registry, dependency resolution, activation, snapshots, and introspection tests.")
