# Development Guide

This article is intended for developers who need to read, debug or modify the AILisp Harness source code. User-side CLI,
Please read [User Guide](user-guide.md) for configuration and workflow; system layering, module responsibilities and RFC
For the corresponding relationship, please combine [Architecture Document](architecture.md) with
[Architectural Decisions](architecture-decisions.md) Read.

## 1. Development environment and minimal startup

Main dependencies:

- SBCL (the current verification environment of the warehouse is 2.6.11);
- ASDF (usually provided with SBCL);
- Quicklisp + FiveAM, for testing;
- Git, `curl`; documentation, Emacs, releases, and coverage checking may use their own additional tools.

Load the main system in the warehouse root directory:

```sh
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "ailh.asd"))' \
  --eval '(asdf:load-asd (truename "ailh-tests.asd"))' \
  --eval '(asdf:load-system "ailh")'
```

`ailh.asd` is the product entry point (`ailh`) and loads the sibling system definitions.
Capability systems are defined in `ailh-*.asd` and use the same lowercase kebab-case namespace as their packages.
Load complete dependencies through the corresponding ASDF system; do not load an isolated source directory.

Common warehouse entrances:

```sh
./scripts/run-tests.sh
./scripts/ailisp-harness help
./scripts/ailisp-harness version
./scripts/check-acceptance.sh
./scripts/check-emacs.sh
./scripts/check-docs.sh
./scripts/check.sh
```

Unless you are iterating only on a small scope of functionality, do not treat optimized partial verification as a completion criterion; code,
Runtime or compatibility changes should eventually implement `./scripts/check.sh`.

Version output reports the product version from `VERSION` plus the build-time Git commit ID from
`git describe --tags --always --dirty`. `scripts/ailisp-harness` and `scripts/build-executable.sh` inject it through
`AILISP_HARNESS_GIT_COMMIT` (release archives fall back to `BUILD-MANIFEST.sexp` when no Git metadata is present);
`AILISP_HARNESS_GIT_COMMIT` can also be set explicitly when reproducing a build.

## 2. Warehouse map

The main directories are as follows:

- `src/<component>/`: Common Lisp implementation, according to kernel, LLM, agent, session,
  Splitting of tools, persistence, orchestration and other capabilities;
- `t/`: module-organized FiveAM tests (`support/`, module directories, `conformance/`, `property/`, `portability/`, `stress/`) plus deterministic fixtures;
- Root documents: `README.md`, `LICENSE`, `CHANGELOG.md`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `.editorconfig`;
- `scripts/`: CLI packaging, testing, acceptance, documentation, Emacs, benchmark, coverage and release access control;
- `emacs/`: Emacs Lisp interface and ERT testing;
- `examples/`: runnable/copyable examples grouped by kind (`profiles/` safe profile templates migrated to `:plugin-bundles`/`:plugins` rows, including `profile.sexp.example`, `plugin-tree.sexp.example`, and `equity-research.sexp.example`; `skills/` copyable `skill.sexp` directories; `plugins/hello/` loadable reference plugin (`ailh-plugin-hello`) with bootstrap-host and profile-row loading; `market-data-mcp/` local wrapper example);
- `templates/`: contributor module scaffolding (`new-module/` template);
- `docs/`: Architecture, guidance, acceptance, observation and release documentation;
- Root directory `ailh*.asd`: ASDF system definition;
- `AGENTS.md`: Encoding engineering constraints that agents and contributors should adhere to.

Before modifying the code, locate:

1. Public entry or package name;
2. Corresponding to ASDF system dependencies and `:components` order;
3. Existing implementation and adjacent modules;
4. Test files and FiveAM suite that have covered this behavior;
5. Affected user documentation, protocols or compatibility notes.

You can first use file name and symbol search to establish a call chain, for example from CLI command, control
The service and runtime/service entries are traced down to the specific implementation, rather than just modifying an isolated file.

## 3. Layering and dependency direction

The core principle of the repository is to keep the kernel small and without dependencies on capabilities, which can be layered through modules, plugins or applications.
Services provided. Common dependency directions can be summarized as:

```text
ailh-platform
  -> ailh-kernel
      -> ailh-foundation
          -> ailh-content / ailh-security / ailh-llm / ailh-execution-core
          -> ailh-llm-providers (concrete adapters over ailh-llm)
          -> ailh-tools
              -> ailh-execution-adapters / ailh-builtins
          -> ailh-agent-protocol
              -> ailh-agent
                  -> ailh-agent-codec / ailh-context-bridge
          -> ailh-context (protocol/content/foundation/kernel/LLM/platform)
          -> ailh-persistence
              -> ailh-session / ailh-agent-lifecycle
                  -> ailh-orchestration / ailh-skills / ailh-workflow / ailh-integrations
                      -> ailh-runtime / ailh-product-adapter / ailh-control
                          -> ailh-management / ailh-services / ailh-protocols
                              -> ailh-cli
                                  -> ailh-product
```

The dependencies of specific modules may be narrower, and the corresponding `.asd` file should prevail.

Important constraints:

- Kernel should not rely on agent, LLM, tool, session or workflow capabilities;
- Separate interface and implementation, use CLOS and Generic Function first for public protocols
  and conditions;
- agent logic, concrete providers, tool definitions, tool execution and session state should not
  Implicitly coupled to each other;
- No new reverse dependencies or ASDF circular dependencies are added;
- Dependencies should be injected explicitly by context and hidden mutable global state should not be used as an inter-module contract;
- Capability modules should generally be able to be loaded and tested in a stand-alone ASDF system.

Public dependencies and initialization entries should be exposed first through packages, context, registry, services or protocols;
Don't rely on arbitrary exported symbols or package nicknames just to facilitate cross-module calling.

- `ailh-tools` depends only on the execution core protocol (`ailh-execution-core`); concrete terminal, browser/computer-use, worktree, and run-code adapters live in `ailh-execution-adapters` (`src/execution/adapters/`), which consumes the execution, tools, and security protocols without any reverse import.
- First-party builtins live in standalone `ailh-builtins` (`src/builtins/`); register them through public tool registry/executor APIs and runtime wiring. Builtins consume advanced execution only through the `ailh-execution-core` adapter port (`src/execution/core/advanced.lisp`), never by importing `ailh-execution-adapters`, and must not import `ailh-control`/`ailh-runtime` or mutate control internals.
- Workflow definitions, versioned DAG execution, durable projections, approvals, timers/signals, retry/compensation, and workflow persistence codecs live in standalone `ailh-workflow` (`src/workflow/`). It imports capability/protocol packages, public orchestration budget contracts, and the `ailh-skills` facade; it must not import orchestration internals or `ailh-control`/`ailh-runtime`/`ailh-services`/`ailh-cli`.
- Skill definitions, registries, selection, descriptor loading, layered catalogs, lazy loader tool binding, and the skill definition adapter live in standalone `ailh-skills` (`src/skills/`). It imports kernel/foundation/LLM/tools/agent/session protocols only and must not import orchestration, workflow, or application/control packages.
- `ailh-config` (`src/foundation/config/`) owns the single declarative schema and layer-resolution protocol: `schema.lisp` (domain/field model, registration/inheritance, metadata, bounds, merge policy, dumps), `schema-normalizers.lisp` (built-in keyword/URL/env-variable/domain-list/path normalizers), `schema-validation.lisp` (field type/numeric validation, normalizer/validator application, plist normalization/validation, effective values), `layers.lisp` (`config-layer`, `resolve-config-layers`, safe S-expression reader, generic normalization helpers), and `domains.lisp` (`register-default-config-domain` and cached default registry assembly). Domain modules declare their own schema keys/defaults/validation with `register-default-config-domain`; foundation must not hardcode domain fields. Kernel plugin-local configuration (`src/kernel/config.lisp`) stays separate; the kernel's only application/profile-facing config surface is the opaque minimal protocol in `src/kernel/config-protocol.lisp` (`kernel-configuration-p`, `kernel-configuration-dump`), and kernel code must not implement `config-layer`, schema, or effective resolution (ADR-0139). Errors must preserve domain/key/layer/source attribution.
- `ailh-runtime` (`src/runtime/`, extracted from `ailh-control` in R5-02) is the standalone runtime host assembly coordinator for profile/config normalization, current date/time prompt context, system assembly, service-contract resolution, compatibility capability registration, and runtime reports. The built-in core catalog references domain plugin factories (`ailh-context`, `ailh-tools`, `ailh-builtins`, `ailh-integrations`, `ailh-llm`, `ailh-agent`, etc.); the dead transitional `make-core-*` factories were removed in AP6-06. Domain plugins use the optional `:ailh-plugin/capability-bridge` context hook to preserve runtime capability bridge resolution without a reverse dependency. Runtime composition resolves plugin services through the kernel service registry first and keeps direct construction only as reviewed compatibility fallback for legacy/standalone callers (AP6-05 constructor allowlist). It registers `:runtime-context`/`:time-context`/`:runtime` schema domains, consumes schema defaults and delegates generic normalization to `ailh-config`, and attributes invalid profile/runtime errors with layer/key/source. Capability modules must not import `ailh-runtime`; runtime consumes capability systems plus the standalone `ailh-product-adapter` system and never imports control/services/management/protocols/observability/CLI/product packages.
- `ailh-boot` (`src/boot/`, introduced by AP2-01/ADR-0157) is the capability-free bootstrap host. It depends only on `ailh-kernel`, `ailh-platform`, and `ailh-foundation` (`ailh-config`) and must not import capabilities, runtime, services, management, control, protocols, CLI, or product packages. It owns layered profile/bundle/patch composition (`compose-bootstrap-profile`, `bootstrap-profile`, `bootstrap-profile-names`), context/kernel/plugin-catalog creation (`make-bootstrap-host`), idempotent plugin-tree load/start/shutdown (`bootstrap-load-plugins`, `bootstrap-start`, `bootstrap-shutdown`), inspectable tree/health (`bootstrap-plugin-tree`, `bootstrap-host-health`), and host-mode registration/launch (`bootstrap-register-mode`, `bootstrap-launch-mode`). `src/boot/core-catalog.lisp` (AP2-02/ADR-0158) adds the built-in core plugin catalog (`default-core-plugin-catalog`, built-in descriptor manifests with source type `:built-in`, core bundle definitions/assembly, duplicate/conflict/compatibility diagnostics); `bootstrap-host-core-catalog` and `bootstrap-load-core-plugin-bundles` expose/load built-in bundles without auto-starting them. `src/boot/plugin-tree.lisp` (AP2-03) composes layered profile plugin rows (`:plugins`, `:plugin-bundles`, `:disabled-plugin-bundles`) into an effective traceable tree with service-binding/replacement/conflict validation and `bootstrap-activate-plugin-tree` dependency-driven activation. AP2-04 adds host service registration/resolution over the kernel service registry (`bootstrap-register-service`, `bootstrap-resolve-service`, contract checks, reverse-order disposal on shutdown) and mode service requirements (`bootstrap-register-mode :services`, `bootstrap-host-mode-services`) resolved before mode launch. AP2-05 adds `src/boot/service-protection.lisp` with protected contracts for security/execution/approval/policy/session persistence, descriptor/row validation of required permissions and explicit profile `:trusted-plugins`, `:protected-p`/`:required-permission` bindings, `bootstrap-protected-service-error`, and `bootstrap-host-trusted-plugin-ids`, and registers protected contracts on the host kernel. AP2-06 extracts the host class to `host.lisp` and adds `src/boot/diagnostics.lisp` with `bootstrap-host-diagnostics`, stable diagnostic codes, `bootstrap-fail-fast-error`, rollback cleanup on boot failure, and additive diagnostics in `bootstrap-plugin-tree`/`bootstrap-host-health`; capability modules never depend on the host; `t/architecture/architecture-tests.lisp` (`ap2-bootstrap-host-boundaries`) and the all-plugin boundary guard enforce this direction.
- AP3-01 finalizes the canonical service contract inventory in [Service Contract Inventory](service-contract-inventory.md) / [`service-contracts.sexp`](service-contracts.sexp): every runtime capability, protected/reserved contract, host service, active or planned pilot contract, and reference `:hello/greeting` service records its ID, contract version, owner/interface system, provider plugin/implementation systems, context key, required/optional service dependencies, events, and consumer systems. `./scripts/check-all-plugin-boundaries.sh` validates the inventory against the production package graph: consumers must depend on the interface system and must not import declared concrete implementation packages (`ailh-execution-adapters`, `ailh-llm-providers`, `ailh-context-bridge`), protocol/core packages may not import those implementation packages, host composition exceptions must be host-role systems, and service dependency cycles fail the guard. `t/architecture/service-contract-tests.lisp` cross-checks the inventory against runtime capability registration, built-in core descriptors, protected contracts, host mode service resolution, and the reference plugin; do not add a service ID, provider plugin, or concrete implementation edge without updating the inventory and guard fixtures.
- AP3-02 implements pilot built-in core plugins for observability (`:core/observability`), skills (`:core/skills`), the model gateway (`:core/model-gateway`), and DeepSeek/OpenAI-compatible providers (`:provider/deepseek`, `:provider/openai-compatible`). Follow [Core Plugin Template](core-plugin-template.md) when adding or changing one: import kernel lifecycle generics into the domain package, declare `make-config-spec` validation, publish kernel services with `plugin-provide-service`, clean up context bindings/registrations with `plugin-register-effect`, implement health and structured diagnostics, register the descriptor/bundle in `src/boot/core-catalog.lisp`, and cover disable/replace/rollback in `t/plugins/pilot-core-plugin-tests.lisp`. At AP3-02 delivery `:core-base` kept its original ten rows; opt-in bundles were `:core-observability`, `:core-skills`, and `:core-providers` (AP4-01 later expanded `:core-base` to sixteen rows and added `:core-storage`).
- AP3-03 verifies scoped contributions end to end through `runtime-create-agent` and `make-runtime :scope`: runtime agents automatically receive agent-local scoped tool, prompt, skill, provider, and gateway overlays (inheriting the runtime/kernel root scope when no agent scope is supplied). Plugin start/stop/restart disposes or restores contributions through plugin-scope effects, and sibling agent scopes see only their own local overrides. See `src/runtime/agent-scope.lisp` and `t/plugins/contribution-e2e-tests.lisp`; keep contribution changes compatible with both scoped runtime agents and unscoped callers.
- AP3-04 verifies pilot plugin replacement and rollback paths in `t/plugins/replacement-rollback-tests.lisp` (suite `:ailh-plugin-replacement`): profile patches swap provider, skills, and observability rows and disable/re-enable them; dynamic replacements expose new services and explicit errors; failed replacements roll back old plugins with restored services, context keys, and provider registrations without leaked effects; and startup failures clean started plugins and report `:bootstrap/partial-startup` diagnostics. Preserve `:replace t`, service-binding, and provider replacement/rollback behavior when changing pilot plugins or profile plugin-tree activation.
- AP4-01 wraps session, persistence, projections, and content/attachment stores as built-in domain core plugins and makes storage backends replaceable provider plugins: `:core/content-store`/`:core/attachment-store` (`ailh-content`) resolve `:content-store-backend`/`:attachment-store-backend` memory/file providers and bridge runtime capabilities; `:core/session` (`ailh-session`) resolves `:session-backend-provider`, publishes protected `:session-persistence`/`:session-backend` services and a `session-service` facade for query/projection/replay/import/fork/export; `:core/persistence` (`ailh-persistence`) resolves `:persistence-backend-provider` and publishes protected `:persistence-service`. Provider plugins validate file `:directory` configs, are swappable through profile rows with `:replace t`, and session/persistence provider contracts require `:session-persistence` permission plus explicit external `:trusted-plugins` authorization. `:core-base` added the storage rows (sixteen total at AP4-01; twenty-two after AP4-02), `:core-storage` is an opt-in storage bundle, and `t/plugins/storage-core-plugin-tests.lisp` (suite `:ailh-storage-plugins`) covers catalog/config validation, memory/file storage services, persistence across restarts, session format/replay/fork/export behavior, and disabled-provider fail-fast cleanup. Runtime/host direct storage construction remains a reviewed compatibility fallback (AP6-05 constructor allowlist); production profile boot resolves storage core/provider plugins.
- AP4-02 wraps security and execution as protected domain core plugins: `:core/security-manager` (`ailh-security`) publishes policy, approval pipeline, capability-token, and bounded audit services; `:core/execution-usage-ledger` and `:core/execution-service` (`ailh-execution-core`) publish the protected usage ledger and execution service; `:core/execution` and five `:provider/execution-*` backend providers (`ailh-execution-adapters`) publish advanced execution and register/replace/restore local-process, terminal, browser, computer-use, and worktree backends. At AP4-02 delivery protected contracts totaled 23, the catalog had 30 built-in descriptors, and `:core-base` had 22 rows. `t/plugins/security-execution-plugin-tests.lisp` (suite `:ailh-security-execution-plugins`) verifies service lifecycle, policy/approval/capability/audit fail-closed behavior, execution ledger/runtime resolution, untrusted external backend rejection, provider stop/restart restoration, disabled-provider fail-closed behavior, and clean shutdown. Preserve protected permissions, `:trusted-plugins` authorization, and provider registration rollback when changing security or execution plugins.
- AP4-03 wraps context and system-prompt assembly as core plugins. `ailh-context` provides `:core/prompt-registry` (scope-aware registry attached to the kernel root scope, `:prompt` contribution apply/unwind, runtime bridge), `:core/workspace-instructions`, `:core/context-budgets`, `:core/context-compaction` (`:context-compaction`/`:context-spill`), and `:core/context-artifacts` (`context-artifact-service` over content/spill services); `ailh-context-bridge` provides `:core/context`, which activates `:context-controller` over the budget, compaction/spill, and content services. At AP4-03 delivery the catalog had 35 built-in descriptors; `:core-base` had 27 rows and `:core-context` 10 rows; service contracts totaled 47 (46 active, 0 reserved, 1 planned); protected contracts remained 23. Runtime prefers matching context plugin services and keeps existing prompt/diagnostic/scope behavior compatible. `t/plugins/context-core-plugin-tests.lisp` (suite `:ailh-context-plugins`) covers catalog/config validation, services/context/bridges, root and agent scoped prompt contribution isolation/unwind, workspace instruction sync, artifact spill/event flow, runtime integration, disabled-plugin fallback, and clean shutdown. Preserve prompt scope applicability, diagnostic keys, and context config precedence when changing these plugins.
- AP4-04 wraps tools, guarded executor, built-in tools, and MCP/LSP as core/integration plugins. `ailh-tools` provides `:core/tool-registry` (scope-aware registry attached to the kernel root scope with compatibility context key and runtime bridge) and `:core/tool-executor` (guarded pipeline over `:tool-registry`/`:security-manager`/`:execution-service`, approval/sandbox/workspace/timeout config specs); `ailh-builtins` provides `:core/builtin-tools` (`:builtin-tools`, scoped definitions plus handler/permission registration with owned-entry cleanup and runtime bundle-gating compatibility); `ailh-integrations` provides `:core/mcp`/`:core/lsp` (`:mcp-manager`/`:lsp-manager`, shared server configs, root-scoped tools/instructions, failed-server isolation/degraded health, and manager close cleanup). At AP4-04 delivery the catalog had 38 built-in descriptors, `:core-tools` 11 rows, `:core-integrations` 2 rows, and `:core-base` 27 rows; service contracts totaled 50 (49 active, 0 reserved, 1 planned) with 23 protected contracts (AP4-05 later expanded the catalog/base and contract counts). `t/plugins/tools-integration-plugin-tests.lisp` (suite `:ailh-tools-integration-plugins`) covers catalog/config validation, scoped tool apply/unwind and execution, builtin stop/restart/disable and runtime bundle gating, MCP filtering/failure isolation, LSP guarded tools, runtime manager reuse, and clean shutdown. Preserve tool permissions/approval/sandbox boundaries, MCP allow/deny and failure isolation, LSP edit guards, and manager cleanup when changing these plugins.
- AP4-05 wraps agent registry, loop, lifecycle, pause/resume, checkpoint, and recovery services as core plugins while keeping `ailh-agent-protocol` stable. `ailh-agent` provides `:core/agent-loop` (`:agent-loop`, context `:ailh-agent/agent-loop`) with `agent-loop`/`default-agent-loop` protocol objects and `agent-loop-build-runtime`/`agent-loop-run` generics; the default loop delegates run entry to `agent-runtime-run`. `ailh-agent-lifecycle` provides `:core/agent-registry` (`:agent-registry`) and `:core/agent-manager` (`:agent-manager`, context `:ailh-runtime/agent-manager`, runtime bridge), injecting registry/loop/model-gateway and optional persistence into `agent-manager`; definitions/instances/runs, pause/resume, checkpoints, and recovery run through these services. At AP4-05 delivery the catalog had 40 built-in descriptors, `:core-base` had 29 rows, service contracts totaled 52 (51 active, 0 reserved, 1 planned), and protected contracts remained 23; AP4-06 later expands these to 44 descriptors and 55 active contracts. `t/plugins/agent-core-plugin-tests.lisp` (suite `:ailh-agent-plugins`) covers catalog/config validation, services/context/runtime bridge, managed lifecycle/pause/resume/checkpoint/recovery, disabled-manager fallback, stable protocol delegation, alternate loop mount, and clean shutdown. Preserve `ailh-agent-protocol` generic functions, existing context keys/defaults, and reviewed compatibility loop fallbacks (AP6-05 constructor allowlist).
- AP4-06 wraps workflow, orchestration, skills catalog, scheduler, and managed-subagent coordination services as core plugins while preserving durable events and projections. `ailh-skills` `:core/skills` also installs the layered catalog at `:ailh-skills/catalog` (`context-skill-catalog`); `ailh-workflow` `:core/workflow` publishes `:workflow-registry` (context `:ailh-workflow/registry`) with `:workflow-directories` safe descriptor loading; `ailh-orchestration` `:core/orchestration-scheduler` and `:core/subagent-manager` publish scheduler (`:max-concurrent`/`:policy`) and managed subagent (`:max-active-subagents`/`:max-depth`, optional session backend) services; `ailh-product-adapter` `:core/orchestration` requires tool/skill/workflow/subagent services, publishes `:orchestration-runtime` (context `:ailh-orchestration/runtime`), and contributes missing orchestration product tools with owned-entry cleanup. Catalog has 44 descriptors and the opt-in `:core-orchestration` bundle (10 rows); service contracts total 55 (55 active, 0 reserved, 0 planned), protected contracts remain 23. Runtime assembly prefers plugin skill catalog/workflow registry/subagent manager/orchestration runtime services, with fallback when `:core/orchestration` is disabled; durable workflow/task/orchestration events and projections remain unchanged. `t/plugins/orchestration-core-plugin-tests.lisp` (suite `:ailh-orchestration-plugins`) covers catalog/config validation, services/context/health/diagnostics, durable scheduler/workflow projections, runtime reuse and fallback, optional plugin/bundle disable, tool lifecycle cleanup, restart, and shutdown. Preserve durable event schemas, projections, M15/M23/M35 behavior, and reviewed compatibility runtime fallbacks (AP6-05 constructor allowlist).
- AP4-07 isolates per-agent context/scopes with runtime presets and disposal. `runtime-create-agent` always creates an owned child context/scope per agent and accepts `:preset`/`:preset-overrides` (or plists) plus a runtime default `:agent-preset`; presets provide model/system-prompt defaults and scoped tool/prompt/skill/provider contributions with per-agent `:replace t` overrides. `make-agent-preset` validation/data helpers live in `src/runtime/agent-preset.lisp`. `ailh-agent` adds idempotent `dispose-agent`, `agent-disposed-p`, ownership flags, and `agent-disposed`; `runtime-close` disposes tracked agents (`runtime-agents`, diagnostics `:agents`) and control-host unregister disposes removed agents. `ailh-agent-lifecycle` instances own child scopes/contexts (`ensure-agent-instance-scope`, `agent-instance-scope`) and `dispose-agent-instance` releases them while retaining runs/checkpoints. `t/plugins/agent-scope-isolation-tests.lisp` (suite `:ailh-agent-scope-isolation`) covers concurrent isolation, presets, scoped registries, cleanup, and lifecycle disposal. Direct `make-agent` callers keep supplied scope/context identity and default behavior.
- `ailh-management` (`src/management/`, extracted from `ailh-control` in R5-03) owns layered profiles, bundles/health reports, local plugin store/management, and reload orchestration. It registers `:profile-management`/`:profile-control`/`:profile` schema domains, subclasses `config-layer` for `profile-layer`, keeps layer/key/source error readers on `invalid-management-profile`, and implements the minimal kernel configuration protocol on `profile-composition` for kernel/control introspection. Profile/bundle/patch composition and safe profile reading delegate to the capability-free `ailh-boot` host (AP2-01) while preserving the public management API and error translation; bootstrap errors become `invalid-management-profile`. `plugin-why`/`plugin-doctor` accept an optional `:builtin-catalog` (AP2-02) to resolve built-in core descriptors without user plugin directories, report duplicate id conflicts and compatibility issues, and keep external store-only behavior unchanged when omitted. `:profile-management` also declares `:trusted-plugins`; plugin diagnostics and manifest serialization (AP2-05) expose `:permissions`, `:protected-services`, `:missing-protected-service-permission`, and `:protected-service-authorization-required`. It imports kernel/foundation (including `ailh-platform` for XDG default plugin/profile paths), `ailh-boot`, plus public `ailh-runtime` APIs only; it must not import control/services/protocols, capability internals, or CLI/product packages. Invalid profile/store/reload/health operations signal management conditions (`invalid-management-profile`, `invalid-plugin-store`, `plugin-store-error`, `management-health-error`).
- `ailh-application` (`src/application/`, AP5-02) owns the concrete capability/provider adapter responsibility split out of `ailh-services`: profile provider/routing installation, session backend factories and session-handle context metrics, OTLP session export, multimodal attachment ingestion, orchestration plan/todo/goal/job helpers, and persistence recovery setup. It depends only on capability/provider systems and translates adapter failures through `application-error`; it must not import host/application packages, services, control, runtime, CLI, or product. Keep capability-specific code here rather than reintroducing concrete package imports into `ailh-services`.
- `ailh-services` (`src/services/`, extracted in R5-04) is the host-facing application facade for headless profiles, CLI attachments, and `application-service` delegates over control/runtime/management plus `ailh-application` adapters. It depends one-way on `ailh-control`, `ailh-application`, and host layers and must not import protocols, CLI, product, or concrete capability/provider packages (AP5-02); expose auth-token/protocol-version/data access only through its public service helpers so protocol adapters do not reach into control internals. `src/services/conditions.lisp` owns `service-error`, `service-unknown-session`, the `service-control-*` condition hierarchy, `service-error-kind` UI classification, and control condition translation; `service-read-profile-file`, `service-format-health-report`, and `service-format-plugin-report` are service-owned wrappers. The package must not re-export lower-layer control/management/kernel/session symbols (ADR-0141), and CLI code imports only service-owned or protocol-owned APIs. Headless profiles own a `bootstrap-host` created through `ailh-boot`; `application-service-bootstrap-host` and `application-service-launch-mode` route CLI/headless/TUI/serve modes through the host without importing `ailh-boot` into CLI. `application-service-plugin-list/why/doctor` merge the host/default built-in core catalog with the external plugin store so built-ins are discoverable with additive source-type/bundle/conflict diagnostics. `src/services/host-composition.lisp` (AP2-04) centrally composes control plane, session backend, runtime, and control-host factory and registers the standard `:host/*` services before plugin activation; entrypoints resolve control hosts/mode services through the host rather than direct assembly, and `close-service-hosts` shuts down CLI-owned hosts. Its export surface is frozen at the reviewed ceiling of 190 symbols by `kernel-and-services-export-budgets` in `t/architecture/system-boundary-tests.lisp`.
- `ailh-control` (`src/control/`, extracted in R5-04) owns the control host/plane/client/transport, inspection, human-command registry/parser, event handlers, and host service modules `host-session.lisp`, `host-approval.lisp`, `host-agent.lisp`, `host-human-command.lisp`, `host-orchestration.lisp`, `host-management.lisp`, `host-diagnostics.lisp`, and `host-protocol.lisp`. Those host files live directly under `src/control/` in package `ailh-control` so every source directory has a `package.lisp` boundary (ADR-0142). `ailh-control` must consume orchestration only through `ailh-product-adapter` APIs (`orchestration-cancel-subagent`, `orchestration-interrupt-subagent`, `orchestration-runtime-subagent-list`, etc.) and must not import `ailh-orchestration` directly.
- `ailh-protocols` (`src/protocols/`, extracted in R5-04) owns control wire/JSON-RPC 2.0 codecs, protocol JSON/event-envelope helpers, the control adapter and public default control call, and SDK/ACP stdio servers. It imports kernel/foundation plus `ailh-services` only and must never import `ailh-control`, runtime/management/observability, capability internals, CLI, or product. Control wire adapters (`make-control-adapter`, SDK, ACP) use public `application-service-*` methods, `application-service-auth-token`, and `application-service-control-protocol-version`; `ailh-control` must not depend on services or protocols. AP5-03 adds `:bootstrap-host` entrypoints to the adapter/SDK/ACP constructors and `protocol-install-bootstrap-host`/`protocol-clear-bootstrap-host` for the Emacs/SLY default bridge; default bridge calls go through the host-resolved application service rather than constructing control internals.
- CLI/Emacs integration code is L4 UI code: `ailh-cli` depends only on `ailh-services` and `ailh-protocols`, imports no capability/control/runtime/management/foundation/kernel package, and must not reference `control-host-*` or mutable runtime/control state. CLI reports/query formatting live in `src/cli/reports.lisp`; human-command registration/dispatch wiring lives in `src/cli/human-commands.lisp`; `src/cli/json.lisp` delegates to protocol wire/event-envelope helpers. AP5-03 routes run/chat/serve through `application-service-launch-mode`/bootstrap-host modes, adds `inspect <plugin-tree|service-providers|waiting-reasons|effective-config|health>`, and prints the adopted effective plugin tree in `--dump-config`; keep new user-facing inspect data additive and wire-safe. Emacs (`emacs/ailisp-harness.el`) uses protocol methods through an injected transport or `ailh-protocols:protocol-control-default-call` and never references `ailh-control` internals; install a host-backed bridge with `protocol-install-bootstrap-host` when running Emacs/SLY against a bootstrap host.
- Keep human commands separate from query operations: control protocol methods are classified into disjoint query and command sets (`+control-query-methods+`, `+control-command-methods+`, predicates in `src/control/protocol.lisp`); host human-command registration/dispatch lives in `src/control/host-human-command.lisp`; services expose distinct human-command (`src/services/human-commands.lisp`) and control-client/query-command (`src/services/control-client.lisp`) facades. Slash commands dispatch outside model messages and query/report paths; future workbench code must reuse these public boundaries.
- Keep ASDF systems aligned one-to-one with package boundaries (ADR-0140): `ailh-platform` (`src/kernel/platform/`) is a dependency-free system and `ailh-kernel` depends only on it; `ailh-llm-providers` is a standalone concrete-adapter system over `ailh-llm`; `ailh-agent-protocol` (kernel-only), `ailh-agent-codec` (agent), `ailh-context` (protocol/content/foundation/kernel/LLM/platform), and `ailh-context-bridge` (agent/protocol/content/context/kernel/LLM) are standalone systems; `ailh-foundation` remains the intentional seven-package shared-contract bundle; every other module system owns its same-named package. Every module system's direct `:depends-on` must exactly equal the owning systems of its packages' `defpackage` imports plus qualified `package:` references, and `ailh-product` must depend on all 33 production module systems. `t/architecture/system-boundary-tests.lisp` (`system-vs-package-dependency-boundaries`) derives ownership from ASDF `:components`, verifies exact direct dependencies in both directions, and rejects system cycles; do not reintroduce broad convenience dependencies or package modules hidden inside another system's `.asd`.

## 3.1 Refactoring freeze rule (R0–R6)

The architecture refactoring runs as the R0–R6 workstream in the
[Refactoring Roadmap](refactoring-roadmap.md). During this series:

- New domain logic must not be added to the current monolith directories
  `src/control/`, `src/orchestration/`, or `src/session/`; only migration tasks
  may move existing code out of them.
- New code belongs in the target module or protocol module described in the
  [target ownership matrix](architecture.md) and ADR-0101.
- No temporary dependency exceptions remain after the R6-06 closeout; the
  architecture tests require `*dependency-rule-exceptions*` to stay empty. Do
  not reintroduce legacy monolith or concrete-adapter edges.
- Keep the reproducible baseline in
  [Architecture Baseline Metrics](architecture-baseline.md); run
  `./scripts/architecture-metrics.sh` after a migration task and record
  intentional metric changes in the task report.

## 4. Code organization and naming

Common Lisp modules generally follow:

- An explicit package corresponds to a module;
- Use `defpackage` and `#:...` to manage internal symbols that are not exported;
- Only export stable public APIs;
- Use qualified symbols for cross-module calls;
- Use lowercase singular noun class names (for example `agent`, `tool`), `make-...`, `...-p`, `*special*`, `+constant+`,
  Existing convention naming such as `with-...`;
- Extensible behavior using Generic Function; public classes, conditions, functions, and Generic Function
  Should be supplemented by documentation or `:documentation`;
- structured condition is usually placed at the module or harness error level and provides useful
  `:report` context;
- Resource usage `unwind-protect` cleans up streams, files, processes, locks, etc.;
- special variable is only used for intentional dynamic binding and is restored before leaving the scope;
- shared mutable state uses explicit synchronization mechanism and does not use implicit global state.

New files must add `:components` with the correct `.asd`, and should remain ASDF `:serial`
or the module's existing dependency order. Test-specific dependencies should remain in `ailh-tests` and should not sneak into the runtime
core dependencies.

Security, file, process, network, and configuration related code require additional attention:

- S-expression file reading should disable `*read-eval*`, reject trailing data and limit input;
- Do not call `eval` on untrusted data;
- Use UIOP to perform pathname/subprocess operations;
- Text I/O uses UTF-8 explicitly;
- Construct shell commands without concatenating untrusted strings;
- Model outputs, tool parameters, MCP/LSP messages, attachments, URLs, profiles and environment inputs should be considered
  untrusted;
- Tool calls should go through a unified guarded pipeline without bypassing permissions, approvals, sandboxes, audits and
  output boundary;
- External implementations such as `run_code` cannot execute arbitrary model generation code directly in the main Lisp image.

### 4.1 Host platform and transport adapters

SBCL-specific APIs are confined to two adapter implementation files:

- `src/kernel/platform/native-runtime.lisp` wraps `sb-ext`, `sb-sys`,
  `sb-posix`, `sb-thread`, and `sb-unix` behind the `runtime-adapter` protocol
  and public `ailh-platform` facade (`with-runtime-adapter`, `run-host-program`,
  `host-process-*`, UTF-8 conversion, finite-number checks, environment/command-
  line/path helpers, timeouts, interrupts, and image save).
- `src/foundation/transport/native-socket.lisp` wraps `sb-bsd-sockets` behind
  the `socket-adapter` protocol and public `ailh-transport` TCP facade
  (`with-socket-adapter`, `open-tcp-listener`, `open-tcp-connection`, listener/
  connection operations).
- `src/kernel/platform/xdg.lisp` owns XDG Base Directory resolution over the
  injected runtime environment: `xdg-config-home`, `xdg-data-home`,
  `xdg-state-home`, `xdg-cache-home`, `xdg-runtime-directory`, and the
  application helpers `xdg-config-directory`, `xdg-data-directory`,
  `xdg-state-directory`, and `xdg-cache-directory`. Non-empty absolute
  `XDG_*` values override the standard `$HOME` fallbacks; empty or relative
  values are ignored, and `XDG_RUNTIME_DIR` has no default fallback.
  Per-user defaults support both XDG locations and the legacy
  `$HOME/.ailisp-harness/` directory via `user-config-directory`,
  `user-data-directory`, `user-state-directory`, `user-cache-directory`,
  `user-config-directories`, and `user-data-directories`: a valid absolute
  `XDG_*_HOME` value wins, otherwise an existing `$HOME/.ailisp-harness/`
  directory is used, otherwise the XDG fallback applies (ADR-0148). Runtime
  discovery uses `user-config-directories` for user skills/workflows
  (`$XDG_CONFIG_HOME/ailisp-harness/{skills,workflows}/`, legacy
  `$HOME/.ailisp-harness/{skills,workflows}/`, and the XDG fallback) and
  `default-plugin-directories`/`user-data-directories` for the plugin store.
  Runtime state/cache defaults use `user-state-directory` for `sessions/`,
  `attachments/`, and `subagent-sessions/` and `user-cache-directory` for
  `artifacts/`; explicit `nil` in the corresponding profile/runtime field
  selects memory-only storage (ADR-0149). Test/benchmark scripts isolate
  `XDG_CONFIG_HOME`/`XDG_DATA_HOME`/`XDG_STATE_HOME` and the app portion of
  `XDG_CACHE_HOME` so default persistence does not touch the host user
  directories. `ailh-management:default-profile-path` returns the preferred profile path and
  `default-profile-paths` returns all candidates; `resolve-service-profile`
  in `ailh-services` discovers them only when opt-in is enabled via
  `--discover-profile` or `AILISP_HARNESS_DISCOVER_PROFILE=1`, never overriding
  explicit `--profile` and preserving the no-profile path when the file is
  absent (ADR-0145). Explicit CLI/profile paths always take precedence; do not
  add direct `user-homedir-pathname` or environment lookups for user-scoped
  paths in capability modules (ADR-0144).

Other modules must call the public facade or generic protocol instead of
referencing SBCL packages or `#+sbcl`/`#-sbcl` directly. `fake-runtime-adapter`
and `fake-socket-adapter` record operations and accept per-operation overrides
for deterministic tests; `t/kernel/platform-tests.lisp` and
`t/foundation/transport-tests.lisp` cover both native compatibility and mock
behavior, and `t/architecture/architecture-tests.lisp` enforces the source
boundary. Test fixtures and
native compatibility tests may use implementation-specific helpers directly.

### 4.2 API exports, error policy, and module splits

- Packages export only reviewed public APIs; audit new exports against actual
  source, test, script, documentation, and dynamic lookup use. Keep internal
  helpers unexported and use qualified symbols from other systems. `ailh-services`
  must not re-export lower-layer symbols: UI-facing errors, report formatters,
  and profile readers are service-owned APIs (`service-error-kind`,
  `service-unknown-session`, `service-control-*`, `service-read-profile-file`,
  `service-format-health-report`, `service-format-plugin-report`); its `:export`
  list must be duplicate-free. `services-export-surface-is-service-owned` and
  `kernel-and-services-export-budgets` in
  `t/architecture/system-boundary-tests.lisp` enforce this, including reviewed
  export ceilings of 420 symbols for `ailh-kernel` and 190 for `ailh-services`
  (`ailh-boot` currently exports 146 symbols).
- Keep `package.lisp` definitions duplicate-free and canonically formatted:
  `production-package-definitions-are-duplicate-free-and-well-formed` in
  `t/architecture/compliance-tests.lisp` rejects duplicate imports or exports,
  standalone closing parens, and malformed `(:import-from ...)` lines. Prefer
  canonical import lists with one symbol per line and remove stale imports when
  code moves; a package with no remaining references no longer belongs in the
  `.asd` `:depends-on` list.
- Never use `ignore-errors` in production code. Wrap best-effort cleanup in
  `ailh-kernel:with-cleanup-errors-ignored` (restart `:ignore-cleanup-error`)
  and best-effort probes in `ailh-kernel:with-best-effort-value` (restart
  `:use-best-effort-value`). Use explicit `handler-case`/`handler-bind` for
  other error boundaries, and invoke `:continue-without-timeout` when a caller
  wants to rerun `call-with-runtime-timeout` without a timeout.
- Dynamic special variables are hidden implementation details unless they are on
  the reviewed export allowlist (`*control-host*`, `*control-plane*`,
  `*current-platform*`, `*runtime-adapter*`, `*socket-adapter*`). Bind event
  registry and telemetry raw specials through their `with-...` macros.
- Domain-owned event/payload codecs register descriptors through
  `ailh-event-registry`; session error/serialization wrappers and persistence
  adapters must not import or switch on concrete agent event classes.
- Persistence payload and definition snapshot codecs register by owning domain
  through `ailh-persistence:register-persistence-event-codec` and
  `ailh-persistence:register-persistence-snapshot-codec` (or the generic
  `register-persistence-codec`). Persistence stores the normalized codec data
  without importing domain implementations; owner-domain modules keep the
  encoder/decoder and registration functions in their own persistence-codecs
  file (for example `src/session/persistence-codecs.lisp`).
- Domain definitions adapt to `ailh-definition-registry:definition-descriptor-of`;
  the shared descriptor carries identity/version/schema/source/owner/status/
  lifecycle/content-hash. Domain packages specialize the adapter generic; the
  foundation registry package must not import concrete domain packages.
- Agent runtime consumers use `ailh-agent-protocol` generic functions for run
  state/transitions, context hooks, event query, context log/event operations,
  tool dispatch, lifecycle observations, and run entry. `ailh-agent-protocol`
  imports only the kernel and must not depend on concrete provider, session,
  tool, or control packages; `ailh-agent` implements it in
  `runtime-protocol.lisp`. Service-driven consumers resolve `:agent-loop` and
  `:agent-manager` kernel services (or `:agent-loop` context binding) so mock
  or alternate loops can replace default agent construction/run behavior
  without changing protocol consumers; concrete `make-agent`/`run-agent`
  fallbacks remain for non-plugin and compatibility paths (reviewed by the AP6-05 constructor allowlist).
- Keep security contracts independent of execution backends: principal/request,
  policy decision/audit level, policy manager, capability lifecycle, and the
  unified decision/approval pipeline live in `ailh-security` (`src/security/`).
  It imports only kernel/foundation protocols; execution, tools, agent,
  workflow/orchestration, and control consume the public security protocol and
  must never be imported back into `ailh-security`. Add capability/decision/
  audit tests under `t/security/` against the standalone system.
- Route authorization, governance, approval, and execution constraints through
  `ailh-security:authorize-security-request` with a
  `security-decision-pipeline`: callers provide the security manager, optional
  `security-approval-hook` (or wrap a domain hook in a `security-approval-hook`
  adapter), approval policy (`:ask`, `:never`, or `:defer` for durable waits),
  governance hooks, timeout, and audit sink. Use the returned
  `security-decision-result` (final decision, obligations, approval state,
  correlation id, audit record) instead of calling `evaluate-policy` or running
  a second approval path; map its governance/hook denials to domain conditions
  and apply returned constraints before execution. Domain adapters own only
  request/transport/durable shapes (tool approval requests, control approval
  host records, workflow approval events).
- Keep security/execution conformance guarded by extending
  `t/execution/security-execution-conformance-tests.lisp`
  (`:ailh-security-execution-conformance`) when changing policy fail-closed
  behavior, timeout/cancellation, sandbox/quota enforcement, audit correlation,
  external adapter errors, or platform boundaries. Production security,
  execution, tools, and builtins code must use injectable platform/runtime APIs
  instead of host-specific literals.
- Keep future RFC-0017 identity/tenant/authentication/authorization/capability/
  delegation/trust and RFC-0018 governance/risk/oversight/policy-lifecycle
  extensions outside execution adapters. Future modules import `ailh-security`
  and feed validated `security-principal`, `security-request`, and `capability`
  values through `authorize-security-request`, or implement
  `security-governance-hook`, `security-approval-hook`, and audit sinks. Never
  resolve identity/trust or evaluate governance policy in
  `src/execution/adapters/` (`ailh-execution-adapters`), execution backends,
  tool handlers, or model prompts, and never add reverse dependencies into
  `ailh-security`.
- Keep authorization and governance as separate decisions:
  `security-manager`/`policy-decision` authorization decides permission and
  capability validity, while `security-governance-hook` and approval hooks
  evaluate RFC-0018 risk, oversight, approval, and constraints after
  authorization and may only deny, require approval, or narrow obligations.
  Preserve this ordering, correlation id, fail-closed behavior, and capability
  checks when adding a future governance/oversight module; see the extension
  seam table in [Architecture](architecture.md#future-identity-authorization-trust-and-governanceoversight-extension-seams-r3-06)
  and RFC-0017/RFC-0018.
- Keep `ailh-context` pure: prompt, instruction, token-budget, compaction, and
  artifact-event bridging may use shared contracts and the
  `ailh-agent-protocol` log/event generics, but must not import concrete
  `ailh-agent` classes or accessors. Artifact metadata, content stores, spill
  policy, attachments, and shared identity/locator/media-type/digest contracts
  belong to `ailh-content` (`src/content/`); do not add session or agent
  dependencies to it. Put agent-specific `context-governor` and concrete
  log/event specializations in `ailh-context-bridge`
  (`src/agent/context-bridge/`).
- Keep source files below 1000 lines and package definitions below 600 lines;
  split same-package companions into the owning `.asd` in dependency order.
- Orchestration export ownership and budgets are recorded in the
  [Orchestration Export Split Plan](orchestration-split-plan.md). R4-01 mapped
  exports to protocol, task/registry, coordination, workflow, skills, subagent,
  or product-adapter groups; R4-02 moved product runtime, model-tool wiring,
  and product projections to `src/product-adapter/`
  (`ailh-product-adapter`), leaving orchestration core free of product/control
  glue. Control, runtime, and services depend one-way on the product adapter;
  orchestration core must never import runtime, control, services, or product
  modules. R4-03 extracted the workflow domain into `src/workflow/`
  (`ailh-workflow`) with its approved 102-symbol facade and moved workflow
  conditions and persistence codecs with it; product-adapter and runtime import
  the workflow facade, while orchestration contains no workflow files and does
  not depend on `ailh-workflow`. R4-04 extracted the skills domain into
  `src/skills/` (`ailh-skills`) with its approved 56-symbol facade, moved skill
  conditions and the skill definition adapter with it, and made workflow,
  product-adapter, and runtime consume the skills facade; orchestration
  contains no skill files and does not depend on `ailh-skills`. R4-05 completed
  the orchestration slimming by splitting large files along responsibility
  boundaries (results, tasks, blackboard, selection/budget, strategies, groups,
  and subagent runtime) and reducing the package to its approved 474-symbol
  facade; all orchestration source files stay within 600 lines. R4-06 added
  the `:ailh-orchestration-conformance` suite covering deterministic
  scheduling, DAG validation, durable recovery, approvals, skill selection, and
  cross-module dependency guards. R5-01 extracted observability into
  `src/observability/` (`ailh-observability`); R5-02 extracted the runtime
  composition root into `src/runtime/` (`ailh-runtime`) and extracted
  `ailh-product-adapter` into its own ASDF system so runtime and control consume
  it one-way; R5-03 extracted the management plane into `src/management/`
  (`ailh-management`) with kernel/foundation/runtime dependencies only; R5-04
  split `ailh-services` into `src/services/` and `ailh-protocols` into
  `src/protocols/`, leaving `src/control/` with the control host/plane/client/
  transport/inspect/human-command and moving `ailh-product-adapter` to
  `src/product-adapter/`; R5-05 moved domain schema declarations into their
  owning modules, added foundation `layers.lisp` (`config-layer`,
  `resolve-config-layers`, safe config reader, generic normalization helpers),
  delegated runtime/management services duplicate helpers to foundation, and
  added layer/key/source error attribution; R5-06 adapted CLI and Emacs to
  public application services/protocol clients only, moved CLI JSON/event and
  console helpers behind protocols/services, split CLI reports from human
  commands, classified control query/command methods, and moved host human
  command dispatch into `src/control/host-human-command.lisp`; R5-07 added the
  offline `:ailh-application-control-observability-contract` suite covering
  profile precedence, control lifecycle, query/command separation, and
  span/event correlation; R6-01 split persistence recovery into
  `recovery.lisp` (policy/model/manager state/status), `recovery-scan.lisp`
  (candidate scanners/validation/checkpoint selection), and
  `recovery-handlers.lisp` (recovery application/reconcile/cycle), and split
  the MCP client into `mcp-client.lisp` (state/lifecycle/core helpers),
  `mcp-client-handlers.lisp` (server requests/notifications),
  `mcp-client-transport.lisp` (stdio/HTTP/SSE), and
  `mcp-client-requests.lisp` (request/notification/roots API), preserving
  behavior and tests; R6-02 split remote execution into `remote.lisp`
  (workers/registry), `remote-message.lisp` (messages/integrity),
  `remote-channel.lisp` (channel boundary), and `remote-backend.lisp`
  (execution backend), and split orchestration tasks into
  `task.lisp`/`task-result.lisp`/`task-record.lisp`/
  `task-store.lisp`/`task-store-actions.lisp` and the coordinator into
  `coordinator.lisp`/`coordinator-selection.lisp`/`coordinator-dispatch.lisp`;
  R6-03 split config schema into `schema.lisp`/`schema-normalizers.lisp`/
  `schema-validation.lisp` and the application service into
  `application.lisp` (model/composition only), `application-profile.lisp`,
  `application-control.lisp`, `application-diagnostics.lisp`,
  `application-management.lisp`, `application-orchestration.lisp`, and
  `application-recovery.lisp`; R6-04 adds the new-module template under
  `templates/new-module/` and compliance tests for layer/package/documentation
  boundaries; R6-05 maps future M36–M40 RFC domains to owner modules,
  protocols, and dependencies in the [Future RFC Module Map](future-module-map.md);
  R6-06 adds the `ailh-execution-core` advanced execution adapter port
  (`advanced.lisp`) and adapter method file (`advanced-protocol.lisp`), moves
  shared HTTP secret redaction into `ailh-transport`/`http.lisp`, removes both
  temporary dependency exceptions, and records the final metrics and zero
  residual waivers in the baseline.
  `t/architecture/orchestration-export-budget-tests.lisp` enforces the mapping,
  duplicate-free package exports, and budget consistency. New exports must stay
  within the approved group/package facade and belong to the owning module
  instead of extending the orchestration monolith.
- Test and benchmark packages use `(:use #:cl)` plus explicit `:import-from`;
  do not add project packages to `:use`. `t/architecture/compliance-tests.lisp` enforces the
  no-`ignore-errors` rule, special allowlist, explicit imports, size bounds,
  module test layout, and CI report upload configuration.

### 4.3 New-module checklist and contract registration points

Use this checklist for every new module and for changes that add a cross-domain
contract. The sample fixture `ailh-conformance-sample`
(`t/support/conformance-sample-module.lisp`) and suite
`:ailh-protocol-conformance` (`t/conformance/protocol-conformance-tests.lisp`)
demonstrate the complete path end-to-end offline.

1. **Ownership and package boundary**
   - Place the module in its target directory from the
     [target ownership matrix](architecture.md) and add explicit ASDF
     `:components`.
   - Declare one explicit package with `#:` symbols and only reviewed exports.
     Add it to the layer classification in
     `t/architecture/package-graph-tests.lisp`; preserve one-way dependencies
     and zero package cycles. Every directory containing production `.lisp`
     files (other than `src/` itself) must have its own `package.lisp` boundary;
     put tightly coupled files of the same package directly in its module
     directory (as with `src/control/host-*.lisp`) instead of adding a
     package-less subdirectory exception.
   - Put tests in the module directory under `t/`, register them in
     `ailh-tests.asd` and `t/suite.lisp`, and update the allowed directory list
     in `t/architecture/compliance-tests.lisp` when adding a new test module.
2. **Conditions, validation, and error policy**
   - Signal structured module or kernel conditions with useful `:reason`/
     `:report` context and restarts at recoverable boundaries. Never use
     `ignore-errors`; use `with-cleanup-errors-ignored` or
     `with-best-effort-value` where appropriate.
   - Use `ailh-content` contract predicates/builders for artifact or attachment
     identity, locator, media-type, and digest validation instead of duplicating
     parsing/formatting. Stored content/attachments must fail closed on
     missing or corrupt data (`artifact-not-found`/`artifact-corrupt`,
     `attachment-not-found`/`attachment-corrupt`) and clean temporary write
     files on failure.
3. **Event contract registration**
   - Define the domain event payload/class in the owning domain and register its
     versioned descriptor, encoder, decoder, and upcasters through
     `ailh-event-registry:register-event-type` (for session events, in the
     owner-domain `ailh-agent-codec` module).
   - Register projection, telemetry, control, or extension consumers with
     `ailh-event-registry:register-event-handler`; keep handlers deterministic
     and priority-aware.
   - Serialize via the registered codec/envelope (`encode-event-envelope` /
     `decode-event-envelope` or the session event codec facade). Preserve older
     payload versions with explicit upcasters and add codec compatibility tests.
   - Foundation and persistence layers must not import concrete agent event
     classes; domain registration supplies the codec.
4. **Definition contract registration**
   - Represent the domain definition as a CLOS/struct model and specialize
     `ailh-definition-registry:definition-descriptor-of` in the owning domain
     package to expose identity, kind, version, schema, source, owner, status,
     lifecycle, metadata, and canonical content.
   - Register descriptors through
     `ailh-definition-registry:definition-registry-register`; use
     `definition-descriptor-with-status` or
     `definition-registry-set-status` for lifecycle transitions. Document
     idempotent duplicate registration and same-version conflict behavior.
5. **Persistence codec and snapshot registration**
   - When a domain persists typed event payloads or definition snapshot content,
     register encoder/decoder pairs with
     `ailh-persistence:register-persistence-event-codec` (keyed by event type
     and schema version) or
     `ailh-persistence:register-persistence-snapshot-codec` (keyed by snapshot
     source reference) from the owning domain, usually in a dedicated
     `persistence-codecs.lisp` component loaded by that domain.
   - Persistence code must only resolve registered codecs and must never import
     the owning domain package. Use `persistent-event-data` /
     `persistent-event-from-data` and
     `encode-definition-snapshot-content` /
     `decode-definition-snapshot-content` (or
     `create-definition-snapshot-for-value`) instead of hand-copying domain
     payloads. Test duplicate/version handling and round-trip behavior with a
     temporary `persistence-codec-registry`.
6. **Agent runtime protocol registration**
   - Modules that expose or consume agent execution behavior implement or call
     the `ailh-agent-protocol` generics: run state/transitions, context hooks
     (for example `agent-context-prepare-request`), event query, context
     log/event generics, tool definition lookup/dispatch, lifecycle
     observations, and run entry.
   - Keep pure context logic on protocol generics; place concrete agent event/log
     specializations and `context-governor` in `ailh-context-bridge` (or an
     equivalent owner-domain bridge), never in foundation or pure context.
7. **Conformance fixtures and tests**
   - Add focused offline tests to the module suite and extend
     `:ailh-protocol-conformance` when a shared contract or registration point
     changes. Use `ailh-conformance-sample:run-sample-module` or its fixture
     classes as the reference for definition adapter, event codec/upcaster, and
     runtime protocol conformance.
   - Cover normal path, validation/error conditions, version/upcast
     compatibility, lifecycle/duplicate handling, and isolation from global
     registries.
8. **Documentation and baselines**
   - Update [Architecture](architecture.md),
     [Architectural Decisions](architecture-decisions.md), the
     [Contract Inventory](contract-inventory.md), the
     [Refactoring Roadmap](refactoring-roadmap.md), and user-facing docs when
     behavior or interfaces change.
   - If the production package graph, exports, or source size changes, refresh
     [Architecture Baseline Metrics](architecture-baseline.md) and
     [Package Dependency Graph](package-dependencies.md), then run
     `./scripts/check.sh`.
9. **Identity, authorization, trust, and governance extension seams**
   - Follow the R3-06 extension-seam table in
     [Architecture](architecture.md#future-identity-authorization-trust-and-governanceoversight-extension-seams-r3-06):
     RFC-0017 identity/tenant/authentication/delegation/trust inputs feed
     validated `security-principal`, `security-request`, and `capability`
     values into `authorize-security-request`; RFC-0018 governance, risk,
     oversight, policy lifecycle, and emergency control attach through
     `security-governance-hook`, `security-approval-hook`, and audit sinks.
   - Keep authorization and governance separate and fail closed: governance
     hooks may deny, require approval, or narrow constraints after
     authorization but never expand permission. Do not add identity, trust, or
     policy evaluation to `src/execution/adapters/`, execution backends, tool
     handlers, or prompts; keep `ailh-security` free of concrete identity or
     governance dependencies.
10. **Observability, provenance, cost, and evaluation seams**
   - Keep generic telemetry context/records/collector in
     `src/foundation/telemetry/` (`ailh-telemetry`); keep the session-event
     span/metric bridge, OTLP exporters, and provenance/cost hooks in
     `src/observability/` (`ailh-observability`).
   - Capability domains do not import `ailh-observability` or OTLP exporter
     implementation. Attach provenance/cost hooks explicitly through `:hooks`
     on `collect-provenance-records`/`collect-cost-records` using validated
     `provenance-record`/`cost-record` records and safe-data metadata; do not
     add a mutable global hook registry.
   - Future evaluation and quality work (`future-evaluation`,
     `future-quality`) consumes telemetry/provenance/cost/session records,
     lives outside execution adapters and observability core, and does not add
     evaluator or model-provider dependencies to `ailh-observability`; follow
     the R5-01 extension-seam section in
     [Architecture](architecture.md#future-evaluation-and-quality-extension-seams-r5-01).

### 4.4 New-module structure and template (R6-04)

The canonical new-module template lives in `templates/new-module/` and contains
the minimal `ailh-template-example` fixture plus its ASDF, tests, and module
documentation. Copy it into `src/<module>/` and keep the following
responsibility structure:

- `package.lisp` — one explicit package with `#:` symbols and reviewed public
  exports; this is the only boundary other modules may import.
- `protocol.lisp` — CLOS classes and generic functions that form the
  cross-domain extension surface; concrete implementations stay out.
- `model.lisp` — immutable domain records, constructors, accessors, and
  versioned serialization contracts; no hidden mutable global state.
- `conditions.lisp` — structured module conditions derived from the module or
  `harness-error` hierarchy with useful `:reason`/`:report` context and
  restarts at recoverable boundaries.
- `validation.lisp` — fail-closed validation and constructors that reject
  invalid or unsafe input before runtime use; never use `ignore-errors`.
- `runtime.lisp` — explicit injection/composition, registries, lifecycle, and
  resource cleanup; capability modules must not import application runtime
  composition.
- `adapters.lisp` — concrete adapters/providers implementing protocol generics,
  supervising external resources, bounding I/O, honoring timeouts/cancellation,
  and never evaluating authorization or governance policy.
- `tests/<module>-tests.lisp` — focused offline tests under `t/<module>/`,
  registered in `ailh-tests.asd` and `t/suite.lisp`, with the matching test
  module directory in `t/architecture/compliance-tests.lisp`.
- `docs/<module>.md` — module documentation covering ownership/layer,
  package/dependency boundaries, protocol, model, conditions/validation,
  runtime, adapters, tests, documentation, and limitations, plus updates to
  `docs/architecture.md`, `docs/developer-guide.md`, and
  `docs/package-dependencies.md`.

`t/architecture/compliance-tests.lisp` enforces the template's required files
and readable fixture forms, layer classification, package boundary presence,
and documentation coverage for every production package; package-graph tests
enforce dependency direction and zero cycles.

### 4.5 Adding core and extension plugins (all-plugin composition)

The composition model has three authoring paths. Pick the lightest one that
preserves module boundaries:

1. **Built-in core plugin** (capability owned by a repository ASDF system)
   - Follow [Core Plugin Template](core-plugin-template.md): implement the
     plugin class/factory with a shared kernel config spec, declare service
     contracts (with version, description, and protected permission when the
     service is a safety/storage/execution control), register scoped
     contributions/events, implement `plugin-initialize`/`plugin-start`/
     `plugin-stop`/`plugin-dispose` with reversible effects and cleanup, and
     provide `plugin-health`/diagnostics.
   - Register its descriptor in the owning module's core catalog manifest (the
     plugin is loaded by descriptor id), add it to the appropriate bundle(s) in
     `src/boot/` (or keep it opt-in), and update
     [`service-contracts.sexp`](service-contracts.sexp) and
     [Service Contract Inventory](service-contract-inventory.md). Publish a
     versioned kernel service contract and resolve it via kernel services;
     do not add a new `runtime-capability-plugin` bridge (deprecated).
   - Add focused offline tests for config validation, service publication,
     scoped contributions/cleanup, disabled/replaced rows, health/diagnostics,
     and profile boot. For protected services add fail-closed authorization
     tests. Update `t/architecture/` guards and run `./scripts/check.sh`.
   - Profile authors select it with `:plugin-bundles` and `:plugins` rows;
     row `:config` is validated by the plugin's shared config spec. Keep
     profile-level legacy fields working only through deprecation adapters.
   - Core service pattern examples: replaceable provider contracts for
     storage backends (`:provider/file` rows), execution backends
     (`:provider/execution-*`), and model providers (`:provider/deepseek`).
     Built-in tools own their web policy via `:core/builtin-tools` row
     `:config (:web-config ...)`; provider rows may override
     `:model-capabilities`.
2. **External/extension plugin** (out-of-tree or reference plugin)
   - Start from `examples/plugins/hello/`: depend only on `ailh-kernel` (and
     any declared provider interfaces), write `plugin.sexp` with id, system,
     factory, version/runtime minimum, service contracts, permissions, and
     source metadata, and export only the plugin package API.
   - Install it into the per-user plugin store (`$XDG_DATA_HOME/ailisp-harness/
     plugins/` or legacy `$HOME/.ailisp-harness/plugins/`) with
     `ailisp-harness --plugin-dir DIR plugin add ./path/to/plugin` and verify
     with `plugin why`/`plugin doctor`. Explicit plugin-tree profiles discover
     external descriptors from that default store and profile
     `:plugin-directories` while loading only active rows.
   - Activate it with a profile/patch row:
     `(:id :my-row :plugin :my-plugin :config (...) :service-binding
     :my-service)` (or `(:service ID :contract-version "1.0" :required T)`).
     Protected services require the plugin's manifest permissions plus adding
     its plugin id to profile `:trusted-plugins`; unauthorized replacements
     fail closed. See the [hello README](../examples/plugins/hello/README.md)
     for a complete bootstrap-host programmatic example and profile row.
3. **Profile-only composition or patch**
   - Reuse existing plugins: add/override `:plugins` rows and
     `:plugin-bundles`/`:disabled-plugin-bundles` (or layer `:patches`) rather
     than adding new Lisp code. Use `:disabled t` to remove a default row and
     `:replace t` to swap a plugin implementation by row id. Keep runtime
     selection/safety keys (`:provider-id`, `:model`, `:max-turns`,
     `:sandbox-mode`, `:approval-policy`, `:allow-network-p`, workspace paths)
     at profile top level.

Tooling for verification: CLI `inspect plugin-tree|plugin-composition|
service-providers|waiting-reasons|effective-config|health` and `diagnostics`
show effective rows, effective plugin composition, service providers, waiting
reasons, and deprecation warnings. New profiles should start from
`examples/profiles/plugin-tree.sexp.example` (or
`equity-research.sexp.example` for research). Do not rely on legacy
`:plugin-directory` auto-loading or flat composition keys in new profiles;
they remain compatibility inputs with a documented migration window and
removal conditions; AP6-06 keeps the adapters until those conditions are met.

Plugin/service compatibility note (AP6-01): durable sessions record schema-
version-1 `:plugin-composition` metadata containing plugin IDs, versions,
service providers, and contract versions. Replay/fork/import compare recorded
composition against the current host and fail with
`session-plugin-composition-incompatible` when recorded plugins/services are
missing or contract versions are incompatible; legacy sessions migrate to
`:legacy-unrecorded`. When changing plugin IDs, removing providers, or
changing service contract versions, update the session composition tests and
document any explicit migration path. Use `bootstrap-host-plugin-composition`
or `ailh-session:session-plugin-composition-report` to inspect/validate a
composition in tests.

Lifecycle fault-injection note (AP6-02): `t/kernel/lifecycle-fault-injection-tests.lisp`
(suite `:ailh-lifecycle-faults`) covers initialize/start failures, startup
rollback with failing stop, bulk shutdown stop failure, transactional
unload/replace failures and rollback-failed states, service disappearance and
waiting/degraded recovery, provider stop-failure consumer restore/restart
failure, bootstrap-host startup/shutdown failure, and real worker-thread,
child-process, child-scope, and effect cleanup. Preserve context-snapshot
rollback on failed initialize/start, best-effort plugin-scope disposal when bulk
shutdown or startup rollback encounters a stop failure, and causal
`kernel-health-check`/management `plugin-doctor` reporting: `:failed` plugins
must appear `:unhealthy` with `:error` and a `:plugin-failed` issue even when
the kernel stopped after failed startup.

Security review note (AP6-03): the threat model and control matrix live in
[Security review](security-review.md). Focused adversarial tests are in
`t/plugins/security-review-tests.lisp` (suite `:ailh-security-review`):
manifest reader-eval/cycle/depth/oversize/source-type spoof rejection,
protected-service enforcement on scope and direct registry registration,
profile trust/row-override failures, secret redaction across bootstrap/
composition/application-service/CLI dump and inspect surfaces, and a
plugin-contributed tool forced through the guarded handler/permission/approval
pipeline. Changes touching protected contracts, manifest/profile parsing,
diagnostics/dumps, plugin lifecycle identity, or tool/execution policy must
update that suite (plus the relevant existing security, tool-pipeline,
execution-conformance, or bootstrap suites) and keep runtime values separate
from redacted output dumps.

Performance and caching note (AP6-04): `scripts/bench.sh` / `docs/performance.md`
(and the committed sample `docs/performance-baseline.sexp`) cover plugin-tree
resolution, bootstrap-host startup, scoped service lookup, prompt assembly, and
agent create/run timings with structural/digest invariants. Service registries
cache child-overlay effective definitions with mutation-generation invalidation
and bypass lookup caches for detached overlays; keep replacement, disposal,
scope override, and parent/child cache tests in
`t/kernel/performance-caching-tests.lisp` (suite `:ailh-performance-caching`)
green and rerun the benchmark on the same machine before/after hot-path
changes. Do not add cross-profile/global caches for plugin trees/catalogs or
agent/provider calls; preserve per-agent isolation and dynamic prompt section
re-resolution.

Architecture compliance note (AP6-05): `t/architecture/all-plugin-compliance-tests.lisp`
(suite `:ailh-all-plugin-compliance`) consolidates the dependency/host-allowlist
guards, AST-based direct-constructor allowlist, built-in core plugin contract
test matrix, and core-bundle/shipped-profile tree boot matrix; it runs in the
normal `:ailh` suite and `./scripts/check.sh`. `./scripts/check-all-plugin-boundaries.sh`
prints the reviewed host allowlist and rejects unclassified packages, illegal
role imports, and duplicate role-allowlist entries. When adding a core plugin,
bundle, profile example, or compatibility direct-constructor fallback, update
the contract-test matrix/allowlists and docs in the same change; when changing
host composition or services entrypoints, keep the reviewed host allowlist in
`scripts/all-plugin-boundary-check.lisp` and the package-graph layer lists in
sync. Run the targeted suite below while iterating:

```sh
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "ailh.asd"))' \
  --eval '(asdf:load-asd (truename "ailh-tests.asd"))' \
  --eval '(asdf:load-system "ailh-tests")' \
  --eval '(in-package :ailh-tests)' \
  --eval '(fiveam:run (quote :ailh-all-plugin-compliance))'
```

Architecture closeout note (AP6-06): the All-Plugin roadmap AP0–AP6 is complete.
Dead transitional compatibility factories (`make-core-*`, `make-builtins-core-plugin`,
`make-mcp-integration-core-plugin`, `make-lsp-integration-core-plugin`) were
removed and guarded by architecture tests; compatibility adapters for legacy
profile fields/plugin-directory/`runtime-capability-plugin` remain active under
the AP5-04 deprecation policy until their removal conditions are met. RFC
implementation status lives in `docs/rfc-0001-0006-core-status.md`; keep
roadmap/release/changelog/architecture/user-guide/base metrics synchronized
when changing behavior and run `./scripts/check.sh` for the final gate.

## 5. Common modification entrances

Before modifying, determine which layer it should fall on:

| Modify target | Typically involved locations |
| --- | --- |
| Platform primitives, runtime adapters, clocks, locks, threads, cancellation | `src/kernel/platform/` (`ailh-platform`) |
| Plugin kernel lifecycle, effects/scopes, services, typed events, loader | `src/kernel/` (`ailh-kernel`) |
| Bootstrap host: layered profiles/bundles/patches, kernel/context/catalog creation, plugin-tree boot/shutdown, host-mode launch | `src/boot/` (`ailh-boot`) |
| Config, event registry, definition registry, JSON, IR, transport, telemetry | `src/foundation/` (`ailh-foundation`: `ailh-config`, `ailh-event-registry`, `ailh-definition-registry`, `ailh-ir`, `ailh-json`, `ailh-transport`, `ailh-telemetry`); configuration schema/layers/safe reader in `src/foundation/config/` (`ailh-config`) |
| LLM gateway, streaming, routing, providers | `src/llm/` (`ailh-llm`), `src/llm/providers/` (`ailh-llm-providers`) |
| Security, policy, capabilities, unified decision pipeline | `src/security/` (`ailh-security`) |
| Execution core protocol, profiles, ledger, isolation | `src/execution/core/` (`ailh-execution-core`) |
| Terminal, browser/computer-use, worktree, run-code adapters and configuration | `src/execution/adapters/` (`ailh-execution-adapters`) |
| Tool definitions and guarded pipeline | `src/tools/` (`ailh-tools`) |
| First-party built-in tool definitions/handlers and web configuration | `src/builtins/` (`ailh-builtins`) |
| Agent runtime protocol, run state/transitions, context hooks, event query, tool dispatch, lifecycle observations | `src/agent/protocol/` (`ailh-agent-protocol`) |
| Agent runtime, events, hooks, controls, loop, trace, protocol implementation, `:core/agent-loop` plugin | `src/agent/` (`ailh-agent`) |
| Agent event/payload codecs and descriptor registration | `src/agent/codec/` (`ailh-agent-codec`) |
| Pure prompt, instructions, token budgets, compaction, overflow, artifacts bridge | `src/agent/context/` (`ailh-context`) |
| Agent-side session-log/event specializations and `context-governor` | `src/agent/context-bridge/` (`ailh-context-bridge`) |
| Persistence protocols, stores, recovery, leases, adapters, codec registry | `src/persistence/` (`ailh-persistence`) |
| Shared content identity/locator/media/digest contracts, artifacts, content stores, spill policy, attachments | `src/content/` (`ailh-content`) |
| Sessions, durable memory/file session backends and handles, replay/query/export, session persistence bridge | `src/session/` (`ailh-session`) |
| Agent definitions, lifecycle, per-instance scope/context/disposal, scheduling, `:core/agent-registry` and `:core/agent-manager` plugins | `src/agent/lifecycle/` (`ailh-agent-lifecycle`) |
| Orchestration core, tasks/DAG, coordination, scheduler/subagent manager `:core/orchestration-scheduler` and `:core/subagent-manager` plugins | `src/orchestration/` (`ailh-orchestration`) |
| Skill definitions, registries, selection, catalogs, lazy loading, descriptor adapter, `:core/skills` plugin with registry/catalog contexts | `src/skills/` (`ailh-skills`) |
| Durable sequential/versioned workflows, approvals, timers/signals, retries/compensation, projections, workflow codecs, `:core/workflow` plugin | `src/workflow/` (`ailh-workflow`) |
| Product adapter (orchestration runtime, model tools, projections, workflow loading, `:core/orchestration` plugin) | `src/product-adapter/` (`ailh-product-adapter` standalone system) |
| MCP/LSP and external integrations | `src/integrations/` (`ailh-integrations`) |
| Observability event/span bridge, OTLP exporters, provenance/cost hooks, evaluation/quality seams | `src/observability/` (`ailh-observability`) |
| Runtime composition root, profile/config normalization, schema domains, capability registration, runtime reports | `src/runtime/` (`ailh-runtime`) |
| Management profiles/bundles, profile schema/layering, plugin store, health and reload | `src/management/` (`ailh-management`) |
| Declarative config schema/domain registration, layering, merge policy, safe parsing, effective values | `src/foundation/config/` (`ailh-config`); domain schema declarations live with their owning module (`web-config`, `execution/adapters/config`, `integrations/*-config`, `providers`, `attachment-store`, `runtime/config-normalize`, `management/profile`) |
| Application facade, service-owned conditions/UI error classification/control error translation, headless profiles and service profile reader, CLI attachments, report formatters/export/reload delegates, public human-command/control-client/query-command/console facades | `src/services/` (`ailh-services`) |
| Application service capability/provider adapters (providers, session backends/metrics/OTLP, attachments, orchestration, recovery) | `src/application/` (`ailh-application`) |
| Control wire/JSON-RPC 2.0 adapters, protocol event envelopes, default protocol client call, SDK JSON-RPC, ACP stdio server | `src/protocols/` (`ailh-protocols`) |
| Control host/plane/client/transport/inspect/human-command, query/command method classification, separate human-command host dispatch, `host-*.lisp` service modules (orchestration via `ailh-product-adapter`) | `src/control/` (`ailh-control`) |
| CLI and interactive interfaces; reports vs human commands; public services/protocol clients only | `src/cli/` (`ailh-cli`) |
| Full product umbrella | `ailh-product` |
| Emacs interface; public protocol methods and default protocol client only | `emacs/` |

This table is a starting point for positioning and is not a forced layering. If the change spans multiple modules, first check the dependency direction and compatibility;
It's okay to extract shared interfaces, but don't build reverse dependencies or a backbone global registry for a single modification.

## 6. Testing and new tests

Tests are organized by module under `t/`:

```text
t/
├── package.lisp, suite.lisp   # test package and FiveAM suite hierarchy
├── support/                   # shared helpers, conformance sample module, test plugins, mock servers
├── fixtures/                  # deterministic test data
├── kernel/, foundation/, llm/, content/, security/, execution/, tools/, builtins/, agent/,
│   session/, orchestration/, integrations/, observability/, runtime/,
│   management/, services/, protocols/, control/, cli/, plugins/, acceptance/,
│   conformance/, architecture/
├── property/                  # property-style invariants (:ailh-property)
├── portability/               # adapter/encoding portability (:ailh-portability)
└── stress/                    # bounded stress workloads (:ailh-stress)
```

The default test entry for the repository is:

```sh
./scripts/run-tests.sh
```

It loads `ailh.asd` and `ailh-tests.asd` and runs the FiveAM tests in
`ailh-tests`. Production ASDF systems also provide a `test-op` that delegates to
`ailh-tests`.

Module test files may rely on shared helper definitions only from `t/support/`
(loaded by the `support` module in `ailh-tests.asd`); do not make one test file
depend on another test file's definitions. The `property`, `portability`, and
`stress` suites are included in `:ailh`; set `AILH_STRESS_SCALE` to scale the
stress workloads (default `1`).

Execution adapter and adapter-configuration tests live under `t/execution/`
(`m25-advanced-tests.lisp` and `execution-adapter-tests.lisp`) with the
adapters they cover. The security/execution conformance suite
(`t/execution/security-execution-conformance-tests.lisp`,
`:ailh-security-execution-conformance`) verifies fail-closed allowed/denied/
uncertain policy handling, timeout/cancellation, sandbox/quota/isolation
policy, audit correlation, external adapter errors, and portability
boundaries. `ailh-tools` tests stay under `t/tools/`, and first-party built-in
tool tests live under `t/builtins/`.

Bootstrap host changes must extend `t/boot/bootstrap-tests.lisp`
(`:ailh-boot`), covering bootstrap profile layers/patches/bundles, host and
plugin-tree lifecycle, mode launch, built-in core plugin catalog validation,
bundle assembly, core bundle loading, layered profile plugin rows (merge,
disable/replace authorization, config merge, service-binding/plugin conflicts,
bundle selection, provenance), effective tree dumps, dependency-driven
activation independent of row order, host service registration/resolution
(contract checks, replacement, disposal), mode service resolution/rollback, and
reverse dependency-order shutdown. Loader source-type changes also
extend `t/kernel/loader-tests.lisp` (`:ailh-loader`). Protected-service changes must
cover permission normalization, trusted/permission/contract provision
enforcement, profile `:trusted-plugins` validation, activation/legacy-load
authorization, and management diagnostics. AP2-06 fail-fast changes must cover
missing services, disabled required plugins/providers, provider/runtime
incompatibility, bundle errors, partial startup cleanup, and health/doctor/
config-dump integration in boot, management, and services suites.

Compatibility adapters for legacy profiles, plugin directories, and
`runtime-capability-plugin` must emit structured deprecation diagnostics
through `ailh-boot` (`+bootstrap-deprecation-codes+`,
`bootstrap-deprecation-policy`) or `plugin-deprecation-diagnostics` without
failing boot. Keep field replacements in
`src/boot/deprecation.lisp:+bootstrap-legacy-profile-field-migrations+`, update
the policy/removal conditions and docs in the same change, and add tests
proving legacy inputs still boot with guidance while new plugin-row profiles
emit zero warnings.

Services host composition changes must extend `t/services/m29-tests.lisp`
(`:ailh-services`), covering profile host-service registration and resolution,
control-host factory authority, mode service requirements across all host
modes, mode service overrides/errors, and owned-host cleanup. AP5-03
bootstrap-host entrypoint inspection changes must also cover
`ensure-application-service` on a bootstrap host, environment-provider
inspect/diagnostics fields (`plugin-tree`, `service-providers`,
`waiting-reasons`, `effective-config`, `health`), control inspect methods,
protocol `:bootstrap-host` constructors/default bridge, and CLI effective-tree
`--dump-config`/`inspect` output.

Management changes must extend
`t/management/management-extraction-tests.lisp` (`:ailh-management`) and keep
the existing profile/plugin/health tests in `t/management/m24-tests.lisp`
(`:ailh-management-m24`). Cover layered profile composition/errors, plugin
store operations/errors, runtime bundle/health reports, reload helpers, and
`management-health-error` validation; architecture tests enforce that
management has no control/services/protocols or capability-internal imports.

Runtime composition changes must extend
`t/runtime/runtime-composition-tests.lisp` (`:ailh-runtime`) and keep the
existing assembly/profile tests in `t/runtime/runtime-m19-tests.lisp`
(`:ailh-runtime-m19`). Composition tests should exercise profile/config
normalization, schema defaults, error attribution, capability registration/
plugins, context wiring, and runtime-effective/diagnostic reports without live
providers; architecture tests enforce that capability modules never reference
`ailh-runtime` and that runtime depends one-way on `ailh-product-adapter` and
capability systems.

Configuration schema/layer changes must extend
`t/foundation/config-schema-tests.lisp` (`:ailh-configuration`) and the
management/runtime suites above. Cover schema registration/defaults/validation,
layer priority/merge-policy resolution, safe reader boundaries, and
layer/key/source error attribution; architecture tests verify domain modules
own their `register-default-config-domain` declarations, foundation does not
hardcode domain fields, and duplicate profile/normalization helpers stay
delegated to `ailh-config`.

Observability changes must extend
`t/observability/observability-tests.lisp` (`:ailh-observability`), covering
OTLP payload/batching/errors, the collector-to-OTLP bridge, provenance/cost
record validation and hooks, deterministic cost aggregation, and documented
extension seams. Generic telemetry context/collector tests remain with
foundation/LLM telemetry tests, and architecture tests enforce that capability
domains do not import `ailh-observability` or OTLP exporter implementations.

Services, protocol, and UI-integration changes must extend
`t/services/services-extraction-tests.lisp` (`:ailh-services`) and
`t/protocols/protocols-extraction-tests.lisp` (`:ailh-protocols`) alongside the
existing `t/services/m29-tests.lisp`, `t/protocols/m25-tests.lisp`, and CLI
suite coverage. Verify the application facade delegates, auth-token/
protocol-version helpers, protocol adapters over `:service`/`:host`, SDK/ACP
initialization, service error propagation, disjoint query/command method
classification, human-command/query separation, and the public protocol default
call. Emacs ERT tests (`./scripts/check-emacs.sh`) cover protocol inspection
commands, injected transports, errors, snapshots/events/approvals, and the
public default-call form. Architecture tests enforce that CLI depends only on
`ailh-services`/`ailh-protocols`, CLI/Emacs sources import no control/capability/
runtime internals or mutable state, the UI package-graph rule allows only
services/protocols, protocol sources import no control or capability internals,
and control never imports services or protocols.

Persistence/integration responsibility changes must keep the R6-01 splits:
persistence recovery is split across `src/persistence/recovery.lisp` (policy,
candidate/result models, manager state/lease/status), `recovery-scan.lisp`
(scanners, validation, checkpoint selection/restoration), and
`recovery-handlers.lisp` (recovery handlers, external reconciliation, startup
cycle); MCP client is split across `src/integrations/mcp-client.lisp`
(state/lifecycle/core helpers), `mcp-client-handlers.lisp` (server-request
handlers/notifications), `mcp-client-transport.lisp` (stdio/HTTP/SSE
transport), and `mcp-client-requests.lisp` (requests/notifications/roots).
Keep components in `ailh-persistence.asd`/`ailh-integrations.asd` in that serial
order, update the `r601` architecture guard when responsibilities change, and
run `:ailh-m33`, `:ailh-persistence-conformance`, `:ailh-integrations`, and
`:ailh-integrations-m25` to confirm unchanged behavior.

Execution/orchestration responsibility changes must keep the R6-02 splits:
remote execution is split across `src/execution/core/remote.lisp`
(protocol constants, workers, registry), `remote-message.lisp` (message
envelopes, validation, integrity), `remote-channel.lisp` (channel protocol and
function adapter), and `remote-backend.lisp` (remote execution backend);
orchestration tasks are split across `task.lisp` (statuses/transitions/classes/
validation), `task-result.lisp` (result model/codec), `task-record.lisp`
(record constructor/accessors/codec), `task-store.lisp` (store/CAS/transition),
and `task-store-actions.lisp` (lifecycle actions); the coordinator is split
across `coordinator.lisp` (model/constructor/task submission/usage sync),
`coordinator-selection.lisp` (descriptor authorization/selection), and
`coordinator-dispatch.lisp` (dispatch/run/cancel/report). Keep these components
in the `ailh-execution-core.asd`/`ailh-orchestration.asd` serial order, update the
`r602` architecture guard when responsibilities change, and run `:ailh-m32`,
`:ailh-orchestration`, `:ailh-m35`, `:ailh-orchestration-conformance`, and
`:ailh-security-execution-conformance` to confirm unchanged behavior.

Config/service responsibility changes must keep the R6-03 splits: foundation
config is split across `src/foundation/config/schema.lisp` (field/domain/
registry model, registration/inheritance, metadata, dumps),
`schema-normalizers.lisp` (built-in normalizers), and
`schema-validation.lisp` (validation, plist normalization, effective values);
the services application facade is split across `src/services/application.lisp`
(service model/component composition/construction only),
`application-profile.lisp` (profile resolution/runtime ownership),
`application-control.lisp` (control-host delegates for events/transports,
sessions, agents, approvals, orchestration), `application-diagnostics.lisp`
(diagnostics/reports/dumps/OTLP/reload), `application-management.lisp`
(plugins/health/attachments), `application-orchestration.lisp` (plan-mode/todo/
goal/job/skill helpers), and `application-recovery.lisp` (startup recovery).
AP5-02 keeps concrete capability/provider wiring in `src/application/`
(`ailh-application`: `providers.lisp`, `sessions.lisp`, `attachments.lisp`,
`orchestration.lisp`, `recovery.lisp`) so `ailh-services` remains a host-facing
facade with service-owned conditions and error translation; keep
`ailh-application` out of service APIs and update the `ap5-application-services-
capability-adapter-split` architecture guard when adapter responsibilities move.
Keep components in `ailh-foundation.asd`/`ailh-application.asd`/`ailh-services.asd`
serial order, update the `r603` architecture guard when responsibilities change,
and run
`:ailh-config`, `:ailh-configuration`, `:ailh-services`, `:ailh-protocols`, and
`:ailh-protocols-m25` to confirm unchanged behavior.

Dependency-boundary changes must preserve the R6-06 closeout and the
post-R6 compatibility cleanup (ADR-0138): builtins consume advanced execution
only through `ailh-execution-core` generics (`advanced-terminal-*`,
`advanced-run-code`, `advanced-browser-action`, `advanced-computer-action`,
`advanced-worktree-*`, discovery/workspace helpers, and `advanced-*-error`
conditions) implemented by `src/execution/adapters/advanced-protocol.lisp`;
shared HTTP transport and `redact-secret`/`redact-secrets` stay in
`ailh-transport` and are imported directly by `ailh-llm-providers` and
`ailh-integrations`. Keep `*dependency-rule-exceptions*` empty, do not add
package-level compatibility re-exports or alias packages, update the
architecture/package-graph guards when edges change, and run
`:ailh-builtins-m20`, `:ailh-execution-adapters-m25`, `:ailh-integrations`,
`:ailh-integrations-m25`, `:ailh-architecture`, and `:ailh-compliance` to
confirm unchanged behavior.

Application/control/observability contract changes must extend
`t/conformance/application-control-observability-contract-tests.lisp`
(`:ailh-application-control-observability-contract`) and the module suites
above. The suite runs offline and deterministic, using temporary profile
directories, a fake provider, an in-memory session backend/control plane, and
an in-memory telemetry collector. It covers layered profile precedence and
attribution, control lifecycle and approval/question flows through public
protocol envelopes, disjoint query/command method sets with cursor-stable
queries and event-emitting commands/human commands, and telemetry-context to
span/event/OTLP correlation. See
[Architecture](architecture.md#application-control-and-observability-contract-tests)
for the contract summary.

Orchestration/workflow/skills changes must extend
`t/conformance/orchestration-conformance-tests.lisp`
(`:ailh-orchestration-conformance`). The suite is offline and deterministic and
covers scheduler FIFO/priority ordering and wave execution, task and versioned
workflow DAG validation, durable session-log recovery for task projections and
waiting workflow runs, workflow approval waits/decisions/hooks, deterministic
skill selection and scoped overrides, and cross-module system/source/facade
dependency guards. Do not introduce temporary files or live-provider calls into
this suite.

Persistence backend changes must extend the reusable contract checkers in
`t/session/persistence-conformance-tests.lisp` (`:ailh-persistence-conformance`)
and run them against both memory and file implementations. File backends use
validated absolute directories, portable S-expressions, atomic replacement, and
digest-derived filenames; tests must reopen stores to prove restart durability
and clean temporary directories through `session-with-temp-dir`. Future
PostgreSQL/SQLite adapters must implement the same store protocols and pass the
same checkers instead of duplicating per-backend behavior tests.

`run-tests` writes `build/reports/fiveam-junit.xml` and
`build/reports/fiveam-summary.txt` (override with `AILH_TEST_REPORT_DIR`).
`./scripts/check-coverage.sh` writes `coverage/lcov.info` and
`coverage/summary.txt`. GitHub Actions uploads these as the `test-reports` and
`coverage-report` artifacts; keep generated reports untracked.

Behavior changes should add focused tests to cover:

- normal path;
- boundary, error, and exception recovery;
- permissions, approvals, policies, and data validation;
- serialization, version, or migration compatibility;
- concurrency, cancellation, timeouts, and cleanup (when applicable);
- property/portability/stress implications where relevant.

New test files should:

1. Place the file in the directory for its module.
2. Register it in the matching `:module` in `ailh-tests.asd`.
3. Register or reuse the appropriate FiveAM suite in `t/suite.lisp`.
4. Import the required implementation symbols into the test package.
5. Keep tests deterministic, offline, and independent.
6. Clean up temporary files, restore dynamic state, and terminate processes.

Prioritize expansion of existing test files adjacent to the target module. Do
not use ordinary accessors, constants, or implementation-only assertions;
tests should fail if the corresponding behavior is missing or wrong.

Default gates must not depend on real providers, credentials, or paid network
calls. Live, market-data, and credential-dependent checks must be opt-in and
provide clear skip/warning messages.

## 7. Debugging and Iteration

It is recommended to use the smallest ASDF/script to reproduce first, and then
gradually expand to complete gates:

```sh
# Load and compile the target system (example)
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "ailh-tools.asd"))' \
  --eval '(asdf:load-system "ailh-tools")'

# Compile and run the complete FiveAM test
./scripts/run-tests.sh

# Focus on documentation, Emacs, acceptance or other access control
./scripts/check-docs.sh
./scripts/check-emacs.sh
./scripts/check-acceptance.sh
```

If you want to debug in SBCL REPL, you can load the corresponding `.asd` and then load the required system, and then add the
Call an existing public entry under a qualified symbol or package nickname. Not in warehouse documentation or code
Add temporary global read tables, secrets, network addresses, or machine-specific paths.

When encountering failure, differentiate first:

- ASDF/system or package loading failed;
- Compiler warnings/errors;
- FiveAM assertion/failure/skip;
- Integration of CLI or protocol failed;
- Document consistency failure;
- benchmark, coverage or release environment failed.

Don't hide the root cause with a success pattern fallback or a broad `handler-case`. Module boundaries should be signaled
Structure the condition and retain enough context for upper-layer logs, diagnostics and testing to judge.

## 8. Documentation and Compatibility

When changing the public interface, CLI, profile, control/ACP/SDK, session, event or user workflow,
Directly related documents should be updated simultaneously:

- [Architecture](architecture.md): Architecture and module boundaries have been implemented;
- [Architectural Decision](architecture-decisions.md): significant trade-offs and ADR;
- [User Guide](user-guide.md): CLI, profile, Lisp API and limitations;
- [Acceptance Guide](acceptance.md): Automated and manual acceptance;
- [Observation and Error Document](observability.md), [Error Code](error-codes.md),
  [JSON events](json-events.md): Protocol, diagnostics and error codes;
- [Roadmap](roadmap.md), [Release Notes](release-notes.md): scope and release status;
- [All-Plugin Architecture Roadmap](all-plugin-architecture-roadmap.md) and
  [All-Plugin Compatibility Matrix](all-plugin-compatibility-matrix.md): AP0–AP6
  migration tasks and frozen compatibility classifications for CLI/profile/
  control/session/MCP-LSP/plugin/example surfaces;
- [All-Plugin Service Contract Inventory](service-contract-inventory.md) /
  [`service-contracts.sexp`](service-contracts.sexp): canonical service IDs,
  contract versions, interface ownership, provider/implementation boundaries,
  events, dependencies, and consumer rules enforced by
  `./scripts/check-all-plugin-boundaries.sh`;
- [Core Plugin Template](core-plugin-template.md): reusable built-in core plugin
  structure, scoped contribution resolution, health/diagnostics, and test
  checklist;
- [Future RFC Module Map](future-module-map.md): M36–M40 owner modules, protocols, and dependency boundaries;
- Cross-module protocol or semantic proposal: maintain English RFCs under `docs/rfcs/`,
  Does not replace RFCs in general development guides.

Run `./scripts/check-docs.sh` after modifying `README.md`.
Don't leave unverified test numbers, baselines, versions, or platform support claims; behaviors, gates, and known
Updated when restrictions change.

The compatibility surface includes CLI flags, profile format, control/ACP/SDK schemas, session files,
event schema, MCP/LSP integration, plugin manifests/store, examples, and public Lisp APIs as recorded in the
[All-Plugin Compatibility Matrix](all-plugin-compatibility-matrix.md). A version/migration or negotiation mechanism should be provided when breaking intentionally,
and documented in architectural decisions and user documentation. Every All-Plugin (AP0–AP6) task must check the matrix rows for its touched surface.

## 9. Pre-completion checklist

Before submitting, confirm at least:

- Have read the target module, adjacent implementations, tests and directly related documentation;
- The ASDF system, packages and dependencies are in the correct direction, and there are no new cycles; run `:ailh-architecture` so `system-vs-package-dependency-boundaries` validates exact system/package ownership and `:depends-on` parity;
- New/modified behaviors have focused testing and do not rely on live credentials;
- clean compilation no new warning;
- Doors that have run minimal coverage changes;
- Runtime code changes have been run `./scripts/check.sh` (or environment items that explicitly report being unable to run);
- README if changes have been run `./scripts/check-docs.sh`;
- `git diff --check` and `git --no-pager diff` reviewed;
- Temporary files, coverage/release/session artifacts, secrets and irrelevant changes have been cleaned;
- Tests, skips, failures, known limitations, and follow-up work explained.

The complete engineering constraints and final report format can be found in the warehouse root directory [AGENTS.md](../AGENTS.md).
