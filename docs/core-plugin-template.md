# Core Plugin Template (AP3-02)

This document is the reusable template for built-in AILisp Harness core
plugins. It codifies the structure introduced by the AP3-02 pilot plugins and
the boundaries enforced by the kernel, bootstrap host, service contract guard,
and tests.

Related documents:

- [All-Plugin Architecture Roadmap](all-plugin-architecture-roadmap.md)
- [All-Plugin Service Contract Inventory](service-contract-inventory.md) and
  [`service-contracts.sexp`](service-contracts.sexp)
- [Configuration](configuration.md) and [Architecture](architecture.md)
- [Architecture decisions](architecture-decisions.md), ADR-0164

## 1. Pilot implementations

| Capability | System / package | Plugin class / factory | Core descriptor | Bundle(s) | Services | Context keys | Config spec keys |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Observability | `ailh-observability` | `observability-plugin` / `make-observability-core-plugin` | `:core/observability` | `:core-observability` | `:observability-hooks` | `:ailh-observability/service` | `:service-name`, `:provenance-enabled`, `:cost-enabled`, `:otlp-endpoint` |
| Skills | `ailh-skills` | internal `skills-plugin` / internal `make-skills-core-plugin` (AP4-06 adds two catalog exports, total 58) | `:core/skills` | `:core-skills`, `:core-orchestration` | `:skill-registry` | `:ailh-orchestration/skill-registry`, `:ailh-skills/catalog` | `:skill-directories`, `:layer-name`, `:priority` |
| Model gateway | `ailh-llm` | `model-gateway-core-plugin` / `make-model-gateway-core-plugin` | `:core/model-gateway` | `:core-base`, `:core-model`, `:core-providers` | `:model-gateway`, `:provider-registry` | `:ailh-llm/model-gateway`, `:ailh-llm/provider-registry` (plus legacy runtime `:model-gateway` bridge) | `:name`, `:max-prompt-tokens`, `:max-total-tokens`, `:default-timeout`, `:request-validation`, `:budget-middleware`, `:telemetry-middleware` |
| Provider | `ailh-llm-providers` | `deepseek-provider-plugin` / `make-deepseek-provider-plugin`; `openai-compatible-provider-plugin` / `make-openai-compatible-provider-plugin` | `:provider/deepseek`, `:provider/openai-compatible` | `:core-providers` | registers in `:provider-registry` (required injection) | — | `:provider-id`, `:base-url`, `:endpoint`, `:model`, `:timeout`, `:idle-timeout`, `:credential-env`, `:default-max-tokens`, `:replace-provider`, `:model-capabilities`, plus API-specific keys |
| Prompt registry | `ailh-context` | `prompt-registry-core-plugin` / `make-prompt-registry-core-plugin` | `:core/prompt-registry` | `:core-base`, `:core-context` | `:prompt-registry` | `:prompt-registry` (plus runtime `:prompt-registry` bridge) | — (attaches kernel root scope for scoped `:prompt` contributions) |
| Workspace instructions | `ailh-context` | `workspace-instructions-core-plugin` / `make-workspace-instructions-core-plugin` | `:core/workspace-instructions` | `:core-base`, `:core-context` | `:workspace-instructions` | `:ailh-context/workspace-instructions` | `:root`, `:directory`, `:filenames`, `:max-file-bytes`, `:max-total-bytes`, `:role` |
| Context budgets | `ailh-context` | `context-budgets-core-plugin` / `make-context-budgets-core-plugin` | `:core/context-budgets` | `:core-base`, `:core-context` | `:context-budgets` | `:ailh-context/context-budgets` | `:context-window`, `:output-reserve`, `:pressure-threshold`, `:critical-threshold` |
| Context compaction/spill | `ailh-context` | `context-compaction-core-plugin` / `make-context-compaction-core-plugin` | `:core/context-compaction` | `:core-base`, `:core-context` | `:context-compaction`, `:context-spill` | `:ailh-context/context-compaction`, `:ailh-context/context-spill` | `:keep-recent-turns`, `:keep-recent-events`, `:prune-tool-results-p`, `:keep-recent-tool-results`, `:max-summary-chars`, `:summary-prefix`, `:spill-max-inline-bytes`, `:spill-preview-bytes`, `:spill-enabled-p` |
| Context artifacts | `ailh-context` | `context-artifacts-core-plugin` / `make-context-artifacts-core-plugin` | `:core/context-artifacts` | `:core-base`, `:core-context` | `:context-artifacts` | `:ailh-context/context-artifacts` | — (resolves `:content-store` and `:context-spill`) |
| Context controller | `ailh-context-bridge` | `context-core-plugin` / `make-context-core-plugin` | `:core/context` | `:core-base`, `:core-context` | `:context-controller` | `:ailh-context/context-controller` | `:model` (requires `:context-budgets`, `:context-compaction`, `:context-spill`, `:content-store`) |
| Content store | `ailh-content` | `content-store-core-plugin` / `make-content-store-core-plugin` | `:core/content-store` | `:core-base`, `:core-context`, `:core-storage` | `:content-store` | `:ailh-content/content-store` (plus runtime `:content-store` bridge) | — |
| Content backend provider | `ailh-content` | `content-memory-backend-plugin` / `make-content-memory-backend-plugin`; `content-file-backend-plugin` / `make-content-file-backend-plugin` | `:provider/content-memory`, `:provider/content-file` | `:core-base`, `:core-context`, `:core-storage` | `:content-store-backend` | — | `:directory` (file provider) |
| Attachment store | `ailh-content` | `attachment-store-core-plugin` / `make-attachment-store-core-plugin` | `:core/attachment-store` | `:core-base`, `:core-context`, `:core-storage` | `:attachment-store` | `:ailh-content/attachment-store` (plus runtime `:attachment-store` bridge) | — |
| Attachment backend provider | `ailh-content` | `attachment-memory-backend-plugin` / `make-attachment-memory-backend-plugin`; `attachment-file-backend-plugin` / `make-attachment-file-backend-plugin` | `:provider/attachment-memory`, `:provider/attachment-file` | `:core-base`, `:core-context`, `:core-storage` | `:attachment-store-backend` | — | `:directory` (file provider) |
| Session service | `ailh-session` | `session-core-plugin` / `make-session-core-plugin` | `:core/session` | `:core-base`, `:core-storage` | `:session-persistence`, `:session-backend` | `:ailh-session/service`, `:ailh-session/backend` | — |
| Session backend provider | `ailh-session` | `session-memory-backend-plugin` / `make-session-memory-backend-plugin`; `session-file-backend-plugin` / `make-session-file-backend-plugin` | `:provider/session-memory`, `:provider/session-file` | `:core-base`, `:core-storage` | `:session-backend-provider` (protected) | — | `:directory`, `:checksum-p` (file provider) |
| Persistence service | `ailh-persistence` | `persistence-core-plugin` / `make-persistence-core-plugin` | `:core/persistence` | `:core-base`, `:core-storage` | `:persistence-service` | `:ailh-persistence/service` | — |
| Persistence backend provider | `ailh-persistence` | `persistence-memory-backend-plugin` / `make-persistence-memory-backend-plugin`; `persistence-file-backend-plugin` / `make-persistence-file-backend-plugin` | `:provider/persistence-memory`, `:provider/persistence-file` | `:core-base`, `:core-storage` | `:persistence-backend-provider` (protected) | — | `:directory` (file provider) |
| Security core | `ailh-security` | `security-core-plugin` / `make-security-core-plugin` | `:core/security-manager` | `:core-base`, `:core-tools`, `:core-execution` | `:security-manager`, `:security-policy`, `:policy-service`, `:policy`, `:capability-service`, `:capability-token`, `:approval-service`, `:approval`, `:audit-service`, `:security-audit` (protected) | `:ailh-security/manager` (plus runtime `:security-manager` bridge) | `:manager-name`, `:audit-max-records`, `:approval-policy`, `:approval-timeout` |
| Execution usage ledger | `ailh-execution-core` | `execution-usage-ledger-core-plugin` / `make-execution-usage-ledger-core-plugin` | `:core/execution-usage-ledger` | `:core-base`, `:core-tools`, `:core-execution` | `:execution-usage-ledger` (protected) | `:ailh-execution-core/usage-ledger` | `:limits`, `:default-limits`, `:max-records` |
| Execution service | `ailh-execution-core` | `execution-service-core-plugin` / `make-execution-service-core-plugin` | `:core/execution-service` | `:core-base`, `:core-tools`, `:core-execution` | `:execution-service` (protected) | `:ailh-execution-core/service` (plus runtime `:execution-service` bridge) | `:name`, `:approval-policy`, `:approval-timeout` |
| Execution backend providers | `ailh-execution-adapters` | `execution-backend-provider-plugin` subclasses / `make-execution-local-process-backend-plugin`, `make-execution-terminal-backend-plugin`, `make-execution-browser-backend-plugin`, `make-execution-computer-backend-plugin`, `make-execution-worktree-backend-plugin` | `:provider/execution-local-process`, `:provider/execution-terminal`, `:provider/execution-browser`, `:provider/execution-computer`, `:provider/execution-worktree` | `:core-base`, `:core-tools`, `:core-execution` | corresponding protected `:execution-backend-*` service | — | — |
| Advanced execution | `ailh-execution-adapters` | `execution-core-plugin` / `make-execution-core-plugin` | `:core/execution` | `:core-base`, `:core-tools`, `:core-execution` | `:execution` (protected) | runtime `:execution` bridge | `:workspace-root`, `:workspace-directory` |
| Tool registry | `ailh-tools` | `tool-registry-core-plugin` / `make-tool-registry-core-plugin` | `:core/tool-registry` | `:core-base`, `:core-tools` | `:tool-registry` | `:ailh-runtime/tool-registry` (plus runtime `:tool-registry` bridge); kernel root-scope `:TOOL` attachment | — |
| Tool executor | `ailh-tools` | `tool-executor-core-plugin` / `make-tool-executor-core-plugin` | `:core/tool-executor` | `:core-base`, `:core-tools` | `:tool-executor` | `:ailh-runtime/tool-executor` (plus runtime `:tool-executor` bridge) | `:approval-policy`, `:sandbox-mode`, `:workspace-root`, `:additional-roots`, `:allow-network-p`, `:timeout`, `:max-attempts` |
| Built-in tools | `ailh-builtins` | `builtin-tools-core-plugin` / `make-builtin-tools-core-plugin` | `:core/builtin-tools` | `:core-tools` | `:builtin-tools` | `:ailh-builtins/builtin-tools`; scoped `:TOOL` contributions | `:workspace-root`, `:workspace-directory`, `:additional-roots`, `:shell-executable`, `:auto-register-p`, `:web-config` |
| MCP integration | `ailh-integrations` | `mcp-core-plugin` / `make-mcp-core-plugin` | `:core/mcp` | `:core-integrations` | `:mcp-manager` | `:ailh-integrations/mcp-manager`; root-scoped MCP tools/prompt instructions | `:servers`, `:start-p` |
| LSP integration | `ailh-integrations` | `lsp-core-plugin` / `make-lsp-core-plugin` | `:core/lsp` | `:core-integrations` | `:lsp-manager` | `:ailh-integrations/lsp-manager`; root-scoped LSP tools | `:servers`, `:start-p` |
| Agent registry | `ailh-agent-lifecycle` | `agent-registry-core-plugin` / `make-agent-registry-core-plugin` | `:core/agent-registry` | `:core-base` | `:agent-registry` | `:ailh-agent-lifecycle/agent-registry` | — |
| Agent loop | `ailh-agent` | `agent-loop-core-plugin` / `make-agent-loop-core-plugin` | `:core/agent-loop` | `:core-base` | `:agent-loop` | `:ailh-agent/agent-loop` | `:default-max-turns` |
| Agent lifecycle manager | `ailh-agent-lifecycle` | `agent-manager-core-plugin` / `make-agent-manager-core-plugin` | `:core/agent-manager` | `:core-base` | `:agent-manager` | `:ailh-runtime/agent-manager` (plus runtime `:agent-manager` bridge) | `:runtime-id`, `:persist-p` (requires `:agent-registry`, `:agent-loop`, `:model-gateway`; optional `:persistence-service`) |
| Workflow registry | `ailh-workflow` | `workflow-registry-core-plugin` / `make-workflow-registry-core-plugin` | `:core/workflow` | `:core-orchestration` | `:workflow-registry` | `:ailh-workflow/registry` | `:workflow-directories` |
| Orchestration scheduler | `ailh-orchestration` | `orchestration-scheduler-core-plugin` / `make-orchestration-scheduler-core-plugin` | `:core/orchestration-scheduler` | `:core-orchestration` | `:orchestration-scheduler` | `:ailh-orchestration/scheduler` | `:max-concurrent`, `:policy` |
| Subagent manager | `ailh-orchestration` | `subagent-manager-core-plugin` / `make-subagent-manager-core-plugin` | `:core/subagent-manager` | `:core-orchestration` | `:subagent-manager` | `:ailh-orchestration/subagent-manager` | `:max-active-subagents`, `:max-depth` (optional `:session-persistence`) |
| Orchestration runtime | `ailh-product-adapter` | `orchestration-runtime-core-plugin` / `make-orchestration-runtime-core-plugin` | `:core/orchestration` | `:core-orchestration` | `:orchestration-runtime` | `:ailh-orchestration/runtime` | `:register-tools-p` (requires `:tool-registry`, `:tool-executor`, `:skill-registry`, `:workflow-registry`, `:subagent-manager`; optional `:session-persistence`) |

AP3-02 preserved the original ten `:core-base` rows at delivery. AP4-01 extends
`:core-base` to sixteen rows by replacing the content/attachment descriptors
with domain plugins and adding session/persistence core plugins and memory
backend providers. AP4-02 extends `:core-base` to twenty-two rows with the
protected security, execution usage-ledger, execution-service, and execution
backend provider plugins. AP4-03 extends `:core-base` to twenty-seven rows and
`:core-context` to ten rows with the prompt registry, workspace instructions,
context budgets, compaction/spill, context artifacts, and context controller
plugins. AP4-04 keeps `:core-base` at twenty-seven rows, expands `:core-tools`
to eleven rows with `:core/builtin-tools`, adds the opt-in `:core-integrations`
bundle (`:core/mcp`, `:core/lsp`). AP4-05 expands `:core-base` to twenty-nine
rows with `:core/agent-registry` and `:core/agent-loop`, moving
`:core/agent-manager` to the real lifecycle plugin, and growing the catalog to
40 descriptors. AP4-06 keeps `:core-base` at twenty-nine rows, adds the opt-in
`:core-orchestration` bundle (ten rows), and grows the catalog to 44
descriptors.
Shipped profile examples use `:plugin-bundles` plus `:plugins` rows with
profile-row support for `:core/builtin-tools` `:web-config` and provider
`:model-capabilities`; explicit-tree profiles discover external descriptors
from the per-user plugin store only. Legacy flat profile fields and profile
plugin-directory discovery were removed (ADR-0184) and are rejected by schema.

Pilot and orchestration bundles remain opt-in (`:core-observability`,
`:core-skills`, `:core-orchestration`, `:core-providers`), and storage-only
composition is available through `:core-storage`. Rows can be disabled (`:disabled t`) or replaced (`:replace t`)
using normal profile/patch rules; replace a memory provider row with its file
provider row and an absolute `:directory` to select file storage.

### 1.1 Replaceable storage and execution backend provider pattern (AP4-01/AP4-02)

Storage core plugins declare the public domain service (`:content-store`,
`:attachment-store`, `:session-persistence`/`:session-backend`,
`:persistence-service`) and require an internal `*-backend` provider contract
(`:content-store-backend`, `:attachment-store-backend`,
`:session-backend-provider`, `:persistence-backend-provider`). Provider plugins
declare that backend contract and publish the concrete store/backend/service
from `plugin-start`; exactly one active provider plugin per backend contract is
selected by the plugin tree. Backend provider plugins verify file directories
through config specs and fail closed when a required directory is absent;
session/persistence backend provider contracts are protected with the
`:session-persistence` permission. Core plugin scope effects restore context
keys and unregister runtime capability bridges on stop/rollback.

AP4-02 applies the same provider pattern to execution with multiple protected
backend contracts (one per backend: local-process, terminal, browser, computer,
worktree) because every backend is active simultaneously. Each backend provider
plugin requires the protected `:execution-service`, registers/replaces its
backend in that service, publishes its own backend service, and restores or
unregisters the backend on stop/rollback. The advanced `:core/execution` plugin
constructs the terminal/browser/worktree facade over the shared execution
service with backend auto-registration disabled, so disabling a backend provider
makes its operations fail closed with `execution-backend-unavailable` instead of
silently falling back. The security core plugin publishes policy, approval,
capability-token, and audit contracts from one protected descriptor with
`:security`, `:policy`, and `:approval` permissions; external providers of any
new protected contract require explicit `:trusted-plugins` authorization.

### 1.2 Context/system-prompt plugin pattern (AP4-03)

Context primitives remain in `ailh-context`; agent-side governor behavior stays
in `ailh-context-bridge`. The prompt registry plugin attaches the kernel root
scope to its registry so scoped `:prompt` contributions apply and unwind, and
bridges the legacy runtime `:prompt-registry` capability. Workspace
instructions, token budgets, compaction/spill policies, and context artifacts
publish kernel services and compatibility context keys; the artifact service
wraps `content-store` and `spill-policy` services and creates protocol artifact
events. `:core/context` composes the budget registry, policies, and content
store into a `context-governor` and publishes `:context-controller`.
Runtime `make-runtime` prefers matching plugin service objects for workspace,
budgets, compaction, and spill while retaining direct construction fallback;
agent-scoped prompt registries copy only local sections so root and agent scope
contributions remain dynamic.

### 1.3 Tools, built-ins, and MCP/LSP plugin pattern (AP4-04)

`ailh-tools` owns the tool registry and guarded executor plugins:
`:core/tool-registry` reuses or creates a `tool-registry`, attaches the kernel
root scope, installs the `:ailh-runtime/tool-registry` compatibility binding,
and bridges the runtime capability; `:core/tool-executor` requires the
registry, protected security manager, and execution service, validates
approval/sandbox/workspace bounds through config specs, reuses a host-installed
executor or builds the guarded pipeline, installs the compatibility context
key, and bridges `:tool-executor`. Agent-scoped tool registries copy only local
definitions so root and agent `:TOOL` contributions apply and unwind.

`ailh-builtins` owns `:core/builtin-tools` (`:builtin-tools` service): start
resolves `:tool-registry`/`:tool-executor` and optional content/attachment/
execution services, contributes missing built-in definitions as scoped
`:TOOL` entries, registers handlers and permissions in the guarded executor,
preserves existing runtime registrations to avoid boot-order duplicates, and
cleans up only entries owned by the plugin when stopped. Disabling the plugin
preserves runtime `:builtin-tools` bundle gating.

`ailh-integrations` owns `:core/mcp`/`:core/lsp` (`:mcp-manager`/
`:lsp-manager` services): plugins require tool registry/executor services,
start configured servers with root-scoped tools and MCP prompt instructions,
keep per-server failures isolated in diagnostics and degraded health, preserve
MCP allow/deny filtering and LSP edit approval/workspace guards, and close
managers on stop/rollback to remove tools, handlers, permissions, and
instructions. Matching plugin managers are reused by runtime when the `:mcp` or
`:lsp` bundle is enabled; direct fallback/reload remains a reviewed compatibility path (AP6-05 allowlist) while production boot resolves plugin services.

### 1.4 Agent registry, loop, and lifecycle plugin pattern (AP4-05)

`ailh-agent` owns `:core/agent-loop` (`:agent-loop` service): the plugin
reuses a supplied/context `agent-loop` or creates a `default-agent-loop`,
publishes the service and context binding with scope-owned cleanup, and validates
`:default-max-turns`. `agent-loop-build-runtime` and `agent-loop-run` are stable
CLOS generics; the default implementation builds through `make-agent` and
delegates run entry to the unchanged `ailh-agent-protocol` generic
`agent-runtime-run`. Alternate loop plugins can subclass `agent-loop`, return
protocol-only runtimes, and participate in the manager lifecycle without
changing protocol consumers.

`ailh-agent-lifecycle` owns the agent registry and manager plugins:
`:core/agent-registry` publishes the shared `:agent-registry` service;
`:core/agent-manager` requires `:agent-registry`, `:agent-loop`, and
`:model-gateway`, optionally resolves `:persistence-service`, constructs or
reuses `agent-manager` with injected registry/loop, publishes `:agent-manager`,
installs `:ailh-runtime/agent-manager`, and bridges the runtime capability.
Definitions/instances/runs, pause/resume, checkpoint creation, and recovery
continue to use existing lifecycle functions; direct `make-agent`/`run-agent`
fallbacks remain only when no plugin loop is injected. `runtime-create-agent`
prefers the active `:agent-loop` service and runtime capability resolution
prefers the plugin manager.

### 1.5 Workflow, orchestration, scheduler, and subagent plugin pattern (AP4-06)

`ailh-workflow` owns `:core/workflow`: the plugin reuses or creates a
`workflow-registry`, safely loads configured `workflow.sexp` descriptor
directories under `*read-eval* nil` with bounded size and trailing-data
rejection, publishes `:workflow-registry` with context
`:ailh-workflow/registry`, and reports workflow ids/count in diagnostics.
`ailh-orchestration` owns `:core/orchestration-scheduler` (validated
`:max-concurrent`/`:policy`, context `:ailh-orchestration/scheduler`) and
`:core/subagent-manager` (validated `:max-active-subagents`/`:max-depth`,
optional session-service backend, context `:ailh-orchestration/subagent-manager`,
quiescing active children on stop). `ailh-product-adapter` owns
`:core/orchestration`: it resolves required tool/skill/workflow/subagent
services, reuses or builds `orchestration-runtime`, contributes only missing
orchestration product tools/handlers/permissions with rollback effects,
publishes `:orchestration-runtime`, and installs the
`:ailh-orchestration/runtime` context binding. Runtime assembly prefers the
plugin skill catalog (`:ailh-skills/catalog`), workflow registry, subagent
manager, and orchestration runtime through their service contracts;
disabling `:core/orchestration` makes orchestration unavailable in a
profile-composed runtime. Durable workflow/task/orchestration events, projections, and codecs
remain unchanged.

## 2. Implementation checklist

1. **Domain package and system ownership.** Put the plugin class and factory in
   the domain system that owns the service contract. Import the kernel's public
   lifecycle symbols (`plugin`, `plugin-id`, `plugin-config-spec`,
   `plugin-initialize`, `plugin-start`, `plugin-stop`, `plugin-dispose`,
   `plugin-health`, `plugin-provide-service`, `plugin-register-effect`,
   `make-config-spec`, context accessors, and diagnostics). Missing imports
   silently create package-local generics that the kernel never calls.
2. **Shared config specs.** Implement `plugin-config-spec` with
   `make-config-spec` for every user-configurable key, using explicit defaults
   and strict types. Factories accept matching `&key` parameters and pass
   supplied values as plugin `:config`; validation happens through the kernel
   config protocol. Never accept raw secrets: provider/credential plugins use
   environment variable names or credential-provider references only.
3. **Descriptor and bundle.** Add a compiled-in manifest in
   `src/boot/core-catalog.lisp` with `:system`, `:factory`,
   `:service-contracts`, `:depends-on`, and required/optional service
   injections where applicable. Register the plugin in an appropriate core
   bundle. Keep existing default bundle rows unchanged unless a versioned
   migration is intended.
4. **Service publication and effects.** In `plugin-start`, publish services via
   `plugin-provide-service` with explicit contract versions. Use
   `plugin-register-effect` for context bindings, provider registrations, and
   other resources so scope disposal and rollback are deterministic; restore
   prior values where compatibility keys may already exist. Close gateways or
   other owned resources in `plugin-stop`/`plugin-dispose`.
5. **Health and diagnostics.** Implement `plugin-health` to verify the live
   resources and context/service bindings (`:healthy` otherwise `:degraded`).
   Emit structured start/stop diagnostics with plugin/service/provider
   identity, never credentials or raw provider payloads.
6. **Service contracts and boundaries.** Update
   [`docs/service-contracts.sexp`](service-contracts.sexp) and
   [Service Contract Inventory](service-contract-inventory.md) when activating
   or changing a contract. Consumers must depend on interface systems only and
   must not import concrete implementation systems; run
   `./scripts/check-all-plugin-boundaries.sh`.
7. **Tests.** Add focused tests in `t/plugins/` (and register them in
   `ailh-tests.asd`/`t/suite.lisp`) covering config validation, service
   publication, context bindings, health/diagnostics, shutdown cleanup, profile
   disable/replace, and rollback. Existing bootstrap, M24, provider, and
   architecture suites must stay green.

## 3. Minimal skeleton

```lisp
(in-package #:ailh-example)

(defclass example-plugin (plugin)
  ((service :initform nil :accessor example-plugin-service))
  (:documentation "Built-in example core plugin."))

(defmethod plugin-config-spec ((plugin example-plugin))
  (declare (ignore plugin))
  (list (make-config-spec :enabled :type '(member t nil) :default t)))

(defun make-example-core-plugin (&key (id :core/example)
                                     (version +ailisp-harness-version+)
                                     (enabled nil enabled-supplied-p))
  (make-instance 'example-plugin
                 :id id
                 :name "Example core plugin"
                 :version version
                 :runtime-min-version +ailisp-harness-version+
                 :manifest-version 1
                 :service-contracts '((:id :example-service :version "1.0"))
                 :config (when enabled-supplied-p (list :enabled enabled))))

(defmethod plugin-initialize ((plugin example-plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-start ((plugin example-plugin) context)
  (let ((service (make-example-service :enabled (plugin-config-value plugin :enabled))))
    (setf (example-plugin-service plugin) service)
    (plugin-provide-service :example-service :value service :contract-version "1.0")
    (plugin-register-effect
     (lambda () (context-remove context :ailh-example/service))
     :description "remove example service context binding")
    (context-set context :ailh-example/service service)
    (diagnostics-emit context :info
                      (format nil "Example plugin ~S started." (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :example-service)))
  plugin)

(defmethod plugin-stop ((plugin example-plugin) context)
  (declare (ignore context))
  (setf (example-plugin-service plugin) nil)
  plugin)

(defmethod plugin-dispose ((plugin example-plugin) context)
  (declare (ignore context))
  (setf (example-plugin-service plugin) nil)
  plugin)

(defmethod plugin-health ((plugin example-plugin) context)
  (if (and (example-plugin-service plugin)
           (context-has-p context :ailh-example/service))
      :healthy
      :degraded))
```

The descriptor/factory pairing then goes into the core catalog and an opt-in
bundle; profile rows pass `:config` initargs and can disable or replace the
row without editing consumers.

## 4. Compatibility rules

- Preserve existing service IDs, contract versions, context keys, and
  error/diagnostic fields; publish versioned kernel service contracts rather
  than adding reverse dependencies. Do not create compatibility adapters
  (legacy profile fields or runtime capability plugins were removed).
- `:core-base` is the default bundle; AP3-02 kept its original ten rows, AP4-01
  expanded it with the storage core/provider rows (sixteen rows), AP4-02
  expanded it with protected security/execution core and backend provider rows
  (twenty-two rows), AP4-03 expanded it with context/system-prompt rows
  (twenty-seven rows), AP4-04 kept `:core-base` unchanged while adding
  `:core/builtin-tools` to `:core-tools` and optional `:core-integrations`, and
  AP4-05 expanded it to twenty-nine rows with `:core/agent-registry` and
  `:core/agent-loop` (moving `:core/agent-manager` to the lifecycle plugin).
  Opt-in bundles remain additive and can be selected alongside `:core-base`
  without duplicate rows.
- External replacement of a built-in row requires `:replace t`; protected
  contracts additionally require manifest permissions and explicit profile
  `:trusted-plugins` authorization (ADR-0161).
- Plugin stop/shutdown/rollback must remove or restore context bindings,
  services, provider registry entries, runtime capability bridges, and owned
  resources.
- Runtime agents resolve scoped `:tool`, `:prompt`, `:skill`, and `:provider`
  contributions through `make-runtime :scope` / `runtime-create-agent :scope`;
  plugin contributions should target the kernel root scope for global
  visibility or an agent scope for isolated overrides, and stop/restart
  updates are expected to propagate without manual context injection.
