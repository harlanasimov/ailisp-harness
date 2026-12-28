# Core Plugin Template

This document is the reusable template for built-in AILisp Harness core
plugins under the All-Plugin architecture. It describes the plugin structure,
service publication rules, lifecycle cleanup, and boundaries enforced by the
kernel, bootstrap host, service contract guard, and tests.

A minimal complete worked example of this template is
[`ailh-example`](../src/example/) (`:core/example`, opt-in `:core-example`
bundle, service `:example/service`, contract catalog entry, and core plugin
contract tests in `t/plugins/example-core-plugin-tests.lisp`).

Related documents:

- [Architecture](architecture.md)
- [All-Plugin Service Contract Inventory](service-contract-inventory.md) and
  [`service-contracts.sexp`](service-contracts.sexp)
- [Developer Guide](developer-guide.md)
- [Configuration](configuration.md)
- [Security Review](security-review.md)

## 1. Core plugin patterns

Built-in core plugins live in the domain system that owns their service
contract and are registered in the bootstrap host's compiled-in core catalog.
Their descriptor IDs use the `:core/*` namespace (provider plugins use
`:provider/*`), and profiles select them through bundles and plugin rows.

### 1.1 Replaceable storage and execution backend providers

Storage core plugins declare a public domain service (`:content-store`,
`:attachment-store`, `:session-persistence`/`:session-backend`,
`:persistence-service`) and require a backend provider contract
(`:content-store-backend`, `:attachment-store-backend`,
`:session-backend-provider`, `:persistence-backend-provider`). Provider
plugins declare that backend contract and publish the concrete store/backend
service from `plugin-activate`; exactly one active provider plugin per backend
contract is selected by the plugin tree.

Execution uses protected backend contracts (one per backend: local-process,
terminal, browser, computer, worktree) because multiple backends can be active
simultaneously. Each backend provider plugin requires the protected
`:execution-service`, registers or replaces its backend in that service,
publishes its own backend service, and restores or unregisters the backend on
stop/rollback. The advanced `:core/execution` plugin constructs the
terminal/browser/worktree facade over the shared execution service with backend
auto-registration disabled, so disabling a backend provider makes its
operations fail closed with `execution-backend-unavailable` instead of
silently falling back.

The security core plugin publishes the canonical `:security-manager`,
`:security-policy`, `:capability-service`, `:approval-service`,
`:audit-service`, and `:security-pipeline` contracts from one protected
descriptor with `:security`, `:policy`, and `:approval` permissions; deprecated
alias IDs are not published. External providers of any protected contract
require explicit profile `:governance (:trusted-plugins ...)` authorization.

### 1.2 Context and system-prompt plugins

Context primitives remain in `ailh-context`; agent-side governor behavior stays
in `ailh-context-bridge`. The prompt registry plugin attaches the kernel root
scope to its registry so scoped `:prompt` contributions apply and unwind.
Workspace instructions, token budgets, compaction/spill policies, and context
artifacts publish kernel services; the artifact service wraps
`:content-store` and `:context-spill` services and creates protocol artifact
events. `:core/context` composes the budget registry, policies, and content
store into a `context-governor` and publishes `:context-controller`.
The service acts as a per-run factory through `context-controller-for-run`;
the runtime calls it for each agent model and effective budget and fails closed
when the service is absent.
Agent-scoped prompt registries copy only local sections so root and agent scope
contributions remain dynamic; the capability owns this via
`prompt-registry-for-scope`.

### 1.3 Tools, built-ins, and MCP/LSP plugins

`ailh-tools` owns the tool registry and guarded executor plugins:
`:core/tool-registry` attaches the kernel root scope to its registry;
`:core/tool-executor` requires the registry, protected security manager, and
execution service, validates approval/sandbox/workspace bounds through config
specs, and builds the guarded pipeline. Agent-scoped tool registries copy only
local definitions so root and agent `:TOOL` contributions apply and unwind;
the capability owns this via `tool-registry-for-scope`.

`ailh-builtins` owns `:core/builtin-tools` (`:builtin-tools` service): start
requires `:tool-registry`, `:tool-executor`, `:content-store`, and
`:attachment-store` services, optionally resolves `:execution`, contributes
missing built-in definitions as scoped `:TOOL` entries, registers handlers and
permissions in the guarded executor, preserves existing host registrations to
avoid boot-order duplicates, and cleans up only entries owned by the plugin
when stopped. Missing store services fail closed instead of creating fallback
in-memory stores.

`ailh-integrations` owns `:core/mcp`/`:core/lsp` (`:mcp-manager`/
`:lsp-manager` services): plugins require tool registry/executor services,
start configured servers with root-scoped tools and MCP prompt instructions,
keep per-server failures isolated in diagnostics and degraded health, preserve
MCP allow/deny filtering and LSP edit approval/workspace guards, and close
managers on stop/rollback to remove tools, handlers, permissions, and
instructions.

### 1.4 Agent runtime, registry, loop, and lifecycle plugins

`ailh-agent` owns `:core/agent-loop` (`:agent-loop` service): the plugin reuses
a supplied/context `agent-loop` or creates a `default-agent-loop`, publishes
the service with scope-owned cleanup, and validates
`:default-max-turns`. `agent-loop-build-runtime` and `agent-loop-run` are
stable CLOS generics; the default implementation builds through `make-agent`
and delegates run entry to the unchanged `ailh-agent-protocol` generic
`agent-runtime-run`. Alternate loop plugins can subclass `agent-loop`, return
protocol-only runtimes, and participate in the manager lifecycle without
changing protocol consumers.

`ailh-agent-lifecycle` owns the agent registry and legacy manager plugins; `ailh-agent-runtime` owns the RFC-0007/0009 Run Manager and registry API/DSL:

`:core/agent-registry` publishes the shared `:agent-registry` service;
`:core/agent-manager` requires `:agent-registry`, `:agent-loop`, and
`:model-gateway`, optionally resolves `:persistence-service`, constructs or
reuses `agent-manager` with injected registry/loop, and publishes
`:agent-manager` (legacy compatibility surface retained while consumers migrate
to `:run-manager`). Definitions/instances/runs, pause/resume, checkpoint
creation, and recovery use the lifecycle services; the lifecycle build and run
paths always use the manager's injected `AGENT-LOOP` and fail closed when it
is missing instead of calling `make-agent`/`run-agent` directly.
`:core/run-manager` requires `:agent-registry` and `:agent-loop`, optionally
resolves `:persistence-service`, constructs or reuses a canonical RFC-0007
`run-manager`, and publishes `:run-manager` with validated `:runtime-id`,
`:persist-p`, and `:max-concurrent-runs` config. It owns Run lifecycle
transitions (`created → queued → starting → running ↔ waiting → finalizing` plus
`completed`/`failed`/`cancelled`/`timed-out`), limits/timeout/cancellation/
finalization cleanup, Run events/persistence, and `run-manager-health`.
`ailh-agent-runtime` also provides the RFC-0009 immutable Agent Definition
registry API (`define-agent`, `define-agent-policy`, `get-agent-definition`,
`validate-agent-definition`, `register-agent-definition-version`) and handoff
orchestration over `:run-manager`; `ailh-context` owns immutable Context
Snapshot models and `ailh-context-bridge` provides the run-level
`:context-controller` methods.
`runtime-create-agent` resolves the required `:agent-loop` service and invokes
`agent-loop-build-runtime`, failing closed when the service is absent.
Service publication is the only resolution path: the service registry
associated with a context is authoritative, and arbitrary context-key
dependency injection is removed. Contracts have no `:context-key` field;
consumers use `context-resolve-service` or domain helpers, and the boundary
guard rejects reintroduced service-contract context-key fields and all legacy
context-key operations (`context-get`/`context-has-p`/`context-set`/
`context-remove`). Use structured Context fields and
`context-diagnostics-sink` instead; hooks and adapters inject through plugin
construction/config or services.

### 1.5 Session, workspace, task, and artifact domain plugins

`ailh-session` owns `:core/session`, which publishes the protected
`:session-persistence` and `:session-backend` services, resolves
`:session-backend-provider`, and owns the RFC-0010 Session aggregate
lifecycle/relationships plus projections, replay, fork, and export.
`ailh-workspace` owns `:core/workspace` (`:workspace-service`): the plugin
constructs or reuses a workspace service over a replaceable `workspace-store`
and event sink, publishes `:workspace-service`, and supports Workspace
identity, ownership/tenant metadata, resource references, retention, access
policy, and `:workspace/*` events. `ailh-task` owns `:core/task`
(`:task-service`): the plugin constructs or reuses a task service over a
replaceable `task-store` and event sink, publishes `:task-service`, and
supports Task identity, dependency DAG/cycle validation, completion criteria,
retry, Run/Artifact references, and `:task/*` events. `ailh-content` owns
`:core/content-store`, which publishes both `:content-store` and
`:artifact-service` (artifact metadata/version/provenance/retention over the
content store, emitting `:artifact/*` events) and resolves the
`:content-store-backend` provider. These domain modules link to each other,
Session, and Run through opaque stable identifiers and never construct agents,
Runs, or other domain internals.

### 1.6 Workflow, orchestration, scheduler, and subagent plugins

`ailh-workflow` owns `:core/workflow`: the plugin reuses or creates a
`workflow-registry`, safely loads configured `workflow.sexp` descriptor
directories under `*read-eval* nil` with bounded size and trailing-data
rejection, publishes `:workflow-registry` with context
`:ailh-workflow/registry`, and reports workflow ids/count in diagnostics.
`ailh-orchestration` owns `:core/orchestration-scheduler` (validated
`:max-concurrent`/`:policy`, context `:ailh-orchestration/scheduler`) and
`:core/subagent-manager` (validated `:max-active-subagents`/`:max-depth`,
optional session-service backend, context `:ailh-orchestration/subagent-manager`,
quiescing active children on stop). Isolated subagent contexts derive a fresh
provider registry and model gateway from the parent context through
`provider-registry-for-scope` and `model-gateway-for-context`, leaving the
child gateway-less when the parent has none so model calls fail closed.
`ailh-orchestration-runtime` owns
`:core/orchestration`: it resolves required tool/skill/workflow/subagent
services, reuses or builds `orchestration-runtime`, contributes only missing
orchestration product tools/handlers/permissions with rollback effects,
publishes `:orchestration-runtime`. Runtime assembly resolves the plugin
skill catalog (`:skill-catalog`), workflow registry, subagent
manager, and orchestration runtime through their service contracts; disabling
`:core/orchestration` makes orchestration unavailable in a profile-composed
runtime.

### 1.7 Scoped component construction

Agent creation requires isolated prompt, provider, skill, tool, and model
gateway instances for each child scope. Each owning capability exposes a
scoped construction generic: `prompt-registry-for-scope`,
`provider-registry-for-scope`, `skill-catalog-for-scope`,
`tool-registry-for-scope`, and `model-gateway-for-context`. The runtime resolves
the base service instance and calls the generic; it must not construct
capability classes directly. A custom capability can specialize the generic to
preserve its implementation subtype and behavior. Default `*-for-scope` methods
must use the kernel `scope-copy-view-entries` rule: copy local state, keep
inherited scoped entries live when the target scope's lookup chain sees them,
and materialize only entries outside that chain (including strict isolated
scopes). The model gateway is a
required runtime service and has no default-controller fallback. Context
convenience helpers resolve the installed gateway and fail closed with
`model-gateway-missing`; standalone callers must install a gateway explicitly
with `install-default-model-gateway` or `install-model-gateway`.

Security-sensitive constructors (`make-security-decision-pipeline`,
`make-tool-executor`, `make-execution-service`, and `make-advanced-execution`)
do not create a default security manager. Runtime/core plugins inject the
`:security-manager` and `:security-pipeline` services; workflow, execution,
tool boundary, and tool executor consumers build decision pipelines through
`security-pipeline-service-for-context` / `security-decision-pipeline-for-context`
or `security-pipeline-service-make-pipeline` so the service injects the event
bus, audit sink, and governance/approval defaults. `make-security-decision-pipeline`
is the explicit standalone embedding helper inside `ailh-security`; the
All-Plugin direct-constructor compliance allowlist permits it only in the
security package. Standalone callers use `default-security-manager` /
`install-default-security-manager` explicitly. Per-agent tool approval and
question overrides must be published through a scoped service-registry overlay;
runtime/plugin paths must not call `tool-executor-set-approval-hook` or
`tool-executor-set-question-hook`, which are standalone/embedding helpers
checked by the All-Plugin compliance guard. `make-control-host` requires
explicit `:plane`, `:session-backend`, and `:context` collaborators.

## 2. Implementation checklist

1. **Domain package and system ownership.** Put the plugin class and factory in
   the domain system that owns the service contract. Import the kernel's public
   lifecycle symbols (`plugin`, `plugin-id`, `plugin-config-spec`,
   `plugin-resolve`, `plugin-initialize`, `plugin-activate`,
   `plugin-deactivate`, `plugin-stop`, `plugin-unload`, `plugin-health`,
   `plugin-provide-service`, `plugin-register-resource`, `make-config-spec`,
   context accessors, and diagnostics). Missing imports
   silently create package-local generics that the kernel never calls.
2. **Shared config specs.** Implement `plugin-config-spec` with
   `make-config-spec` for every user-configurable key, using explicit defaults
   and strict types. Factories accept matching `&key` parameters and pass
   supplied values as plugin `:config`; validation happens through the kernel
   config protocol. Never accept raw secrets: provider/credential plugins use
   environment variable names or credential-provider references only.
3. **Descriptor and bundle.** Add a compiled-in manifest v2 in
   `src/boot/core-catalog.lisp` with `:id`, `:system`, `:factory`, `:version`,
   `:kernel-compatibility`, `:dependencies` (`:required`/`:optional`),
   `:lifecycle`, `:provides`/`:consumes` services and events,
   `:configuration`, `:capabilities`, and `:permissions` where applicable.
   Legacy manifest fields are rejected. Register the plugin in an appropriate core
   bundle. When runtime/profile values must become row `:config` defaults,
   declare descriptor metadata (`:runtime-config` bindings for runtime
   projection keys/constants and optional `:variant` provider replacement) in
   the manifest instead of adding capability-specific mapping to host
   composition; external `plugin.sexp` manifests support the same validated
   `:metadata` shape; static defaults belong in `plugin-config-spec`.
4. **Service publication and resource ownership.** In `plugin-activate`, publish
   services via `plugin-provide-service` with explicit contract versions.
   Register owned cleanup resources with `plugin-register-resource` (or rely on
   resources attached automatically by context/service/event/tool/permission
   registration) so scope disposal and rollback are deterministic; the service
   publication helper registers its own cleanup resource. Do not close gateways
   or other resource-managed objects again in `plugin-stop`/`plugin-unload`;
   `plugin-stop` should emit diagnostics and clear plugin slots only.
5. **Health and diagnostics.** Implement `plugin-health` to verify the live
   resources and published services (`:healthy` otherwise `:degraded`).
   Emit structured start/stop diagnostics with plugin/service/provider
   identity, never credentials or raw provider payloads.
6. **Service contracts and boundaries.** Update the canonical service contract
   catalog in `src/boot/service-contract-catalog*.lisp` (and
   [Service Contract Inventory](service-contract-inventory.md)) when activating
   or changing a contract, then regenerate with
   `./scripts/contract-matrix.sh --write`. Do not hand-edit the generated
   [`docs/service-contracts.sexp`](service-contracts.sexp). Consumers must depend
   on interface systems only and must not import concrete implementation
   systems; run `./scripts/check-all-plugin-boundaries.sh`.
7. **Tests.** Add focused tests in `t/plugins/` (and register them in
   `ailh-tests.asd`/`t/suite.lisp`) covering config validation, service
   publication, context bindings, health/diagnostics, shutdown cleanup, profile
   disable/replace, and rollback. Bootstrap, plugin, provider, and architecture
   suites must stay green.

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
                 :kernel-min-version +ailisp-harness-version+
                 :manifest-version 2
                 :provided-services '((:id :example-service :version "1.0"))
                 :configuration-requirements '(:optional (:enabled))
                 :capabilities '(:example-service)
                 :config (when enabled-supplied-p (list :enabled enabled))))

(defmethod plugin-initialize ((plugin example-plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-activate ((plugin example-plugin) context)
  (let ((service (make-example-service :enabled (plugin-config-value plugin :enabled))))
    (setf (example-plugin-service plugin) service)
    (plugin-provide-service :example-service :value service :contract-version "1.0")
    (diagnostics-emit context :info
                      (format nil "Example plugin ~S activated." (plugin-id plugin))
                      :data (list :plugin-id (plugin-id plugin)
                                  :service-id :example-service)))
  plugin)

(defmethod plugin-deactivate ((plugin example-plugin) context)
  (declare (ignore context))
  plugin)

(defmethod plugin-stop ((plugin example-plugin) context)
  (declare (ignore context))
  (setf (example-plugin-service plugin) nil)
  plugin)

(defmethod plugin-unload ((plugin example-plugin) context)
  (declare (ignore context))
  (setf (example-plugin-service plugin) nil)
  plugin)

(defmethod plugin-health ((plugin example-plugin) context)
  (declare (ignore context))
  (if (example-plugin-service plugin)
      :healthy
      :degraded))
```

The descriptor/factory pairing then goes into the core catalog and an opt-in
bundle; profile rows pass `:config` initargs and can disable or replace the
row without editing consumers.

## 4. Composition and lifecycle rules

- Preserve existing service IDs, contract versions, and error/diagnostic
  fields; publish versioned kernel service contracts rather than adding
  reverse dependencies. Publish services through `plugin-provide-service`;
  do not use context-key dependency injection. Service contracts must not
  declare a `:context-key` field.
- `:core-base` is the default bundle. Opt-in bundles remain additive and can
  be selected alongside `:core-base` without duplicate rows; rows can be
  disabled with `:disabled t` or replaced with `:replace t` using standard
  profile/patch rules. Replace a memory provider row with its file provider row
  and an absolute `:directory` to select file storage.
- External replacement of a built-in row requires `:replace t`; protected
  contracts additionally require manifest permissions and explicit profile
  `:governance (:trusted-plugins ...)` authorization.
- Plugin stop/shutdown/rollback must remove or restore services, provider
  registry entries, and owned resources.
- Runtime agents resolve scoped `:tool`, `:prompt`, `:skill`, and `:provider`
  contributions through the active plugin services and kernel scopes; plugin
  contributions should target the kernel root scope for global visibility or an
  agent scope for isolated overrides, and stop/restart updates are expected to
  propagate without manual context injection.
