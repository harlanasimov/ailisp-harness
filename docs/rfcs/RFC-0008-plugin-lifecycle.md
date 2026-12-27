# RFC-0008: Plugin Packaging and Plugin Manager

| Field | Value |
| --- | --- |
| RFC | 0008 |
| Title | Plugin Packaging and Plugin Manager |
| Status | Accepted |
| Implementation | Refactored |
| Category | Plugin Packaging / Plugin Manager |
| Version | 0.1.0 |
| Depends On | RFC-0001, RFC-0002, RFC-0003, RFC-0004, RFC-0005 |
| Related RFCs | RFC-0006, RFC-0007, RFC-0009, RFC-0010, RFC-0012, RFC-0015, RFC-0021, RFC-0022, RFC-0028, RFC-0030 |
| Target Runtime | Common Lisp / SBCL |
| Object Model | CLOS |
| Persistence | Persistence service/backend plugins (RFC-0015/RFC-0028) |
| Architecture | Modular monolith with composed plugin tree (RFC-0002–RFC-0005) |
| Package Management | ASDF + manifest v2 plugin packages |

---

## 1. Abstract

This RFC defines Plugin Packaging and Plugin Manager implementation for AILisp
Harness under the kernel, plugin, service/event, and composition architecture of
RFC-0002–RFC-0005. The canonical Plugin Lifecycle state machine and operational
semantics are owned by RFC-0003; this RFC defines manifest v2, package layout,
Plugin Manager APIs/resolution implementation, and the lifecycle entry points
that implement the RFC-0003 lifecycle.

Product capabilities are built-in core plugins (`:core/*`) or extension/
provider plugins composed through the same RFC-0003 plugin lifecycle. The
bootstrap host, kernel, platform, foundation, protocol/service-definition
libraries, and host modes are non-plugin infrastructure.

The plugin system is responsible for:

1. Safe plugin manifests (`plugin.sexp`, manifest version 2) and package
   metadata.
2. Discovery, registration, dependency/version resolution, and compatibility.
3. Plugin Manager operations implementing the RFC-0003 lifecycle entry points:
   discover, register, resolve, initialize, activate, deactivate, stop, unload.
4. Plugin packaging metadata for Context/Scope ownership and deterministic
   resource cleanup under RFC-0003 semantics.
5. Service/event registration through RFC-0004 contracts.
6. Configuration schema and component configuration resolution under RFC-0005.
7. Capability/permission declaration, trust, and governance integration.
8. Failure isolation, bounded shutdown, recovery, replacement, and health.
9. Lifecycle event publication and durable lifecycle records.

### 1.1 Non-plugin boundaries

- The bootstrap host (`ailh-boot`) creates the kernel/Context/catalog, resolves
  canonical RFC-0005 Profiles/Bundles through the Composition Manager
  (Composition Plan and Lock Manifest), boots/shuts down the plugin tree, and
  launches modes; it is not a plugin and carries no capability business logic.
- Kernel, platform, foundation, safe config, and protocol/service-definition
  libraries are shared non-plugin infrastructure.
- Built-in core plugins package product capabilities such as security,
  execution, model gateway, tools, context, agent runtime, session/domain,
  workflow, orchestration, observability, and control-facing services.
- Extension/provider plugins supply concrete model, storage, execution,
  integration, and tool providers through the same RFC-0003 plugin lifecycle.
- A plugin is a runtime composition/lifecycle unit, not every ASDF system or
  function. Core modules remain layered ASDF implementation substrate wrapped
  by plugin descriptors.
- Profile composition uses only canonical RFC-0005 `:configuration`, `:bundles`,
  `:plugins`, and optional `:extends`, `:patches`, `:governance` sections.
  Legacy flat composition keys, profile plugin-directory fields, and context-key
  dependency injection are not part of this specification.

## 2. Design Principles

### 2.1 Plugin as a First-class Runtime Component

A plugin has unique identity, explicit version, dependency declarations,
configuration schema, provided/consumed services and events, lifecycle entry
points, resource ownership Scope, health contract, and optional migration/
replacement metadata. Plugins MUST NOT manage lifecycle outside the Plugin
Manager.

### 2.2 Explicit Lifecycle

All plugins follow the explicit, kernel-managed lifecycle owned by RFC-0003.
This RFC specifies packaging and Plugin Manager behavior around that lifecycle.
Prohibited: external connections during ASDF load/`defclass`, background tasks
started during class or method initialization, irreversible side effects during
loading, unmanaged long-lived threads, or retaining resources after unload.
ASDF loads code; the Plugin Manager invokes RFC-0003 lifecycle operations.

### 2.3 Dependency Inversion

Business modules depend on stable versioned service contracts, not concrete
plugins. Provider plugins implement or extend contracts; capability modules
never import provider/integration implementations.

### 2.4 Explicit Resource Ownership

Every activated plugin owns a kernel Scope. Services, event subscriptions,
tools, timers, connections, file/process handles, and cleanup handlers are
registered with that Scope. Closure rejects new acquisition, cancels related
work, runs cleanup in reverse registration order, isolates/reports failures, and
is idempotent. `effect-fiber` denotes Scope-owned resource ownership, not
execution semantics.

### 2.5 Runtime State Is Not Persistent State

Plugin definition, plugin instance, in-memory runtime state, and durable plugin
state (records/configuration/migrations) are distinct. CLOS object identity is
never persisted; durable state uses versioned records through persistence
services.

## 3. Scope

### 3.1 In Scope

Plugin manifest/package format, definition/instance model, discovery,
registration, dependency/version resolution, Plugin Manager lifecycle
operations implementing RFC-0003, Plugin Scope/resource ownership, service/event
registration integration, configuration, compatibility, failure isolation,
entries for recovery/replacement, health, security/trust boundaries, and
manager APIs.

### 3.2 Out of Scope

| Subsystem | Specification |
|---|---|
| Kernel runtime primitives and Context/Scope/Fiber/Effect contracts | RFC-0002, RFC-0003 |
| Service Registry and Event System semantics | RFC-0004 |
| Profiles, Bundles, Composition Manager, configuration precedence | RFC-0005 |
| Model Gateway and provider protocol | RFC-0006 |
| Agent Runtime and context management | RFC-0007, RFC-0009 |
| Session/Workspace/Task/Artifact domains | RFC-0010 |
| Execution isolation and providers | RFC-0012, RFC-0030 |
| Persistence and recovery | RFC-0015 storage substrate; RFC-0028 execution recovery semantics |
| Tool/skill/workflow business contracts | RFC-0021, RFC-0022 |

This RFC defines how capabilities are packaged and managed by the Plugin
Manager under RFC-0003 lifecycle semantics; it does not redefine plugin
lifecycle semantics or capability business protocols.

## 4. Terminology

| Name | Definition |
|---|---|
| Plugin | RFC-0003 lifecycle-managed runtime extension component |
| Plugin Manifest | Safe S-expression descriptor (`plugin.sexp`, version 2) |
| Plugin Definition | Static immutable descriptor/definition record |
| Plugin Instance | Runtime object owned by a Plugin Manager and Scope |
| Plugin Manager | Service implementing discovery, registration, resolution, health, replacement, and RFC-0003 lifecycle transitions |
| Plugin Resolver | Deterministic dependency/version/compatibility resolver |
| Plugin Scope | Kernel Scope owning a plugin's resources |
| Service Contract | Versioned interface defined by a protocol/service-definition library |
| Service Definition | Registry record with id, contract, implementation, version, owner, state, deps, metadata |
| Plugin Package | Built-in or external distribution unit containing descriptor/ASDF/source/tests |
| Bundle | RFC-0005 reusable composition collection of plugin references; not a runtime instance |
| Profile | RFC-0005 runtime composition and configuration definition |
| Composition Plan/Lock | Deterministic resolved composition and reproducible lock manifest |
| Plugin Capability | Capability declared by a plugin (permission request only) |
| Scope Resource | Resource/cleanup handler owned by a Plugin Scope |

## 5. Plugin Architecture

### 5.1 Components

```text
Bootstrap Host + Composition Manager (non-plugin)
        |  Profile/Bundle -> Composition Plan/Lock
        v
Kernel Context + Plugin Manager
        |
        +-- Plugin Registry / Descriptor Catalog
        +-- Plugin Resolver (dependencies, compatibility, cycles)
        +-- Loader (ASDF + safe manifest discovery)
        +-- Lifecycle Entry Points (RFC-0003 transitions; Resolve/Initialize/Activate/Deactivate/Stop/Unload)
        +-- Health/Recovery/Replacement Coordinator
        |
        v
Plugin Instances (each owns Context binding + Scope + services/events)
        |
        +-- Core Plugins (:core/*)
        +-- Provider/Extension Plugins (:provider/*, integrations, custom tools)
        |
Kernel Services: Context | Scope | Fibers | Effects | Services | Events
```

### 5.2 Responsibility Layers

1. **Packaging:** manifest, version, dependencies, configuration schema,
   provided/consumed services/events, capabilities/permissions.
2. **Discovery:** built-in catalog descriptors plus explicit plugin-store/
   descriptor locations referenced by the composition; discovery never starts
   code or executes side effects.
3. **Resolution:** dependency graph, version constraints, kernel compatibility,
   cycle/conflict detection, deterministic order.
4. **Lifecycle integration:** Invoke RFC-0003 lifecycle operations with
   bounded timeout and failure isolation; this RFC does not define a parallel
   state model.
5. **Services/Events:** registration through RFC-0004 Service Registry and
   Event Dispatcher; scoped cleanup on deactivation.
6. **Resource Management:** kernel Scope resource registration, cancellation,
   reverse-order deterministic cleanup.

The Plugin Manager runs inside the kernel runtime; host composition selects
which plugins exist, while the Plugin Manager implements RFC-0003 lifecycle
transitions without redefining lifecycle semantics.

## 6. Plugin Manifest v2

The manifest is a safe S-expression descriptor named `plugin.sexp`. The reader
binds `*read-eval*` NIL, bounds size/depth/cycles/strings, rejects duplicate or
unknown keys and trailing forms, and evaluates no code during parsing.

External descriptors default to source type `:external`; compiled-in built-in
descriptors use the same shape with source type `:built-in` and may not be
impersonated by external files. Only canonical manifest version 2 fields are
accepted; legacy manifest fields are rejected.

Example:

```lisp
(:id :provider/example
 :system "ailh-provider-example"
 :factory "AILH-PROVIDER-EXAMPLE:MAKE-EXAMPLE-PROVIDER-PLUGIN"
 :description "Example model provider plugin"
 :version "1.0.0"
 :kernel-compatibility (:min-version "0.3.1" :max-version "0.4.0")
 :manifest-version 2
 :dependencies (:required (:core/model-gateway) :optional nil)
 :lifecycle (:resolve "AILH-KERNEL:PLUGIN-RESOLVE"
             :initialize "AILH-KERNEL:PLUGIN-INITIALIZE"
             :activate "AILH-KERNEL:PLUGIN-ACTIVATE"
             :deactivate "AILH-KERNEL:PLUGIN-DEACTIVATE"
             :stop "AILH-KERNEL:PLUGIN-STOP"
             :unload "AILH-KERNEL:PLUGIN-UNLOAD"
             :health "AILH-KERNEL:PLUGIN-HEALTH")
 :provides (:services ((:id :example/model-provider :version "1.0"))
            :events ((:type :example/provider-ready)))
 :consumes (:services ((:id :model-gateway :contract-version "1.0" :required t))
            :events nil)
 :configuration (:optional (:timeout))
 :capabilities (:model-provider)
 :permissions (:network.outbound)
 :metadata nil)
```

### 6.1 Descriptor Fields

| Field | Description |
|---|---|
| `:id` | Stable unique plugin id symbol (required; must not embed a version) |
| `:system` | ASDF system loading the implementation (required) |
| `:factory` | Function/symbol/string designator creating the plugin instance (required) |
| `:description` | Human-readable description |
| `:version` | Plugin semantic version (defaults to Harness version when omitted) |
| `:kernel-compatibility` | `:min-version`/`:max-version` kernel compatibility range |
| `:manifest-version` | Descriptor schema version; canonical value `2` |
| `:dependencies` | `:required`/`:optional` plugin or service dependency declarations |
| `:lifecycle` | Entry points for resolve/initialize/activate/deactivate/stop/unload/health |
| `:provides` | `:services` (id + version/contract-version) and `:events` (`:type`) |
| `:consumes` | `:services` (id + contract-version + required flag) and `:events` |
| `:configuration` | Configuration requirements/schema metadata; secrets stay references |
| `:capabilities` | Declared capability keywords (permission request) |
| `:permissions` | Declared permission keywords (request only; Security Manager grants) |
| `:metadata` | Bounded declarative metadata (for example validated `:runtime-config` bindings) |

Dependency entries are plugin ids or plists with `:id`, `:min-version`,
`:max-version`; duplicate/self/conflicting/malformed entries are rejected.
Service contracts are versioned independently from plugin versions. Versioning
follows Semantic Versioning `MAJOR.MINOR.PATCH`; kernel/service contracts carry
independent versions.

## 7. Plugin Package Format and ASDF Integration

Recommended package layout:

```text
plugins/model-provider-example/
  plugin.sexp
  model-provider-example.asd
  README.md
  LICENSE
  src/package.lisp
  src/plugin.lisp
  src/provider.lisp
  resources/        ; optional
  migrations/       ; optional
  tests/package.lisp
  tests/plugin-tests.lisp
```

ASDF systems are the code-loading unit; they handle system location, Lisp
dependencies, compilation, and FASL loading. The Plugin Manager handles
registration, configuration validation, runtime dependency resolution,
lifecycle, service/event registration, resource ownership, and unloading. ASDF
dependencies and plugin dependency graphs are distinct and must remain
consistent.

Distribution sources include built-in descriptors, local plugin packages, and
future verified repository/Git/signed packages. External packages must be
source/version/integrity verified before activation; unverified packages must
not be automatically loaded into a production runtime. `ailh-boot`/Plugin
Manager never silently download plugins at startup.

## 8. Plugin Object Model

### 8.1 Plugin Definition

`plugin-definition` is immutable static metadata: id, version, manifest,
factory/implementation reference, lifecycle entry points, dependencies,
provided/consumed services and events, configuration requirements, capabilities,
permissions, and source type.

### 8.2 Plugin Instance

`plugin-instance` is runtime state owned by the Plugin Manager: id, definition,
manifest/schema version, kernel/Context binding, configuration, lifecycle state,
Scope, published services/subscriptions, resolved dependencies, health,
activation/deactivation timestamps, and metadata. State transitions go through
the kernel transition interface; consumers never mutate instance state directly.

### 8.3 Plugin Base and Scope

Plugins implement the kernel lifecycle protocol (`plugin-resolve`,
`plugin-initialize`, `plugin-activate`, `plugin-deactivate`, `plugin-stop`,
`plugin-unload`, `plugin-health`) and access Context, Scope, configuration,
and services explicitly. Lifecycle generic default methods are no-ops returning
success (`plugin-health` defaults to `:healthy`).

Each plugin owns a kernel Scope (RFC-0003) with resources registered via
`plugin-register-resource` or automatically attached by context/service/event/
tool/permission registration. Closing a Scope is idempotent and rejects new
resources; cleanup runs in reverse order even when individual handlers fail.
Registering resources after Scope closure is prohibited.

## 9. Plugin Lifecycle Integration

Plugin lifecycle states, legal transitions, lifecycle operation semantics,
dependency-ordered activation/deactivation, failure isolation/recovery, and
lifecycle event semantics are owned exclusively by RFC-0003 (§3). This RFC
MUST NOT define a parallel plugin state model, transition table, or competing
lifecycle state machine.

RFC-0008 defines only the packaging, manifest v2, and Plugin Manager
implementation details around that lifecycle:

- Manifest v2 supplies identity, version, kernel compatibility, dependencies,
  lifecycle entry points, provided/consumed services, published/subscribed
  events, configuration, capabilities/permissions, and metadata.
- Discover/Register normalize and validate manifest metadata without code
  side effects; Resolve implements deterministic dependency/version/kernel
  compatibility ordering, cycle/conflict detection, and failure reporting.
- Initialize, Activate, Deactivate, Stop, and Unload invoke the canonical
  RFC-0003 lifecycle operations, create/release kernel Context/Scope resources,
  and register/unregister RFC-0004 services, events, and health state.
- The Plugin Manager serializes operations per plugin instance, enforces
  bounded shutdown/failure isolation, and fails closed on illegal transitions
  with `invalid-plugin-state-transition`.

The canonical state set and recovery rules are exactly those defined by
RFC-0003; this RFC's tests verify their implementation but do not redefine
them.

## 10. Dependency Management

### 10.1 Dependency Types

- **Plugin dependency:** explicit plugin id/range.
- **Service dependency:** required/optional service contract with contract
  version constraints.
- **Runtime/kernel dependency:** kernel compatibility range.
- **Capability/permission dependency:** declared capability requirement
  validated by governance.
- **Optional dependency:** failure/absence may allow degraded operation only
  when the plugin explicitly supports it; required dependency failure blocks
  activation.

### 10.2 Resolution

The Resolver MUST:

1. Collect target plugins/bundles/profiles.
2. Parse and validate manifests.
3. Validate kernel compatibility and source type.
4. Resolve plugin versions and required/optional service dependencies.
5. Detect missing/conflicting/incompatible dependencies and cycles.
6. Build a DAG and topologically sort for deterministic initialization/
   activation order.
7. Reject circular dependencies by default; shared contracts must be extracted
   rather than hidden by arbitrary cycle breaking.
8. Produce the deterministic Composition Plan/order and lock data (RFC-0005).

Policy defaults: one active provider per service unless explicit profile/
`:replace`/binding selects another; no silent dependency upgrades; no network
auto-install at startup; one active instance per plugin id per runtime by
default. Provider pools/multi-instance isolation are future extensions.

### 10.3 Service Resolution Instead of Context Injection

Plugins receive dependencies by resolving versioned services through the
Context-bound Service Registry (RFC-0004) during initialization/activation;
arbitrary context-key dependency injection is prohibited.

```lisp
(defmethod plugin-initialize ((plugin provider-plugin) context)
  (let ((gateway (context-resolve-service context :model-gateway)))
    ...))
```

Plugins MUST NOT search global variables or access another plugin's internal
instance. Runtime/config values are explicit arguments or registered services,
not hidden dynamic pointers.

## 11. Service Registry Integration

Service registration, resolution, lifecycle, and replacement semantics are
defined by RFC-0004. Every service definition includes unique id,
contract/interface, implementation reference, version, owner plugin, lifecycle
state, dependency declarations, and configuration/metadata. Service lifecycle
is:

```text
Registered -> Initialized -> Available -> Unavailable -> Unregistered
```

with `Failed` reachable on unsafe initialization/execution; only `Available`
services resolve for normal work. Registration validates identifier/contract,
rejects conflicting registrations unless explicitly authorized, binds owner
plugin/Scope, and validates required dependencies before activation.

The RFC-0003 plugin lifecycle owns service transitions: activation publishes services;
deactivation marks them unavailable and stops new dispatch; drain completes
before registration removal; stop/unload cleans up Scope/service resources. The
registry MUST NOT report an available service after its plugin stopped. Service
replacement validates compatibility, preserves ownership, analyzes active
consumers, and fails safely. Context resolution uses only the Context-bound
registry; protected contracts enforce contract version, permissions, and
profile governance/trust on every registration path including scoped overlays.

## 12. Extension Points and Provider Selection

Extensions are versioned service contracts, registered event types, plugin rows/
configuration, and scoped contributions; there is no global mutable extension
point registry. Representative contracts include model gateway/provider
registry, agent/run/loop/context, tool registry/executor, execution service/
backends, session/persistence, content/artifact, observability, skills,
workflow, orchestration/subagent, security/approval, and domain services.

Provider selection uses canonical RFC-0005 profile rows and explicit
`:replace`/`:service-binding`/governance rules, not runtime globals:

```lisp
(:id "provider-profile"
 :version "1.0.0"
 :configuration (:provider-id :openai :model "gpt-4.1")
 :bundles (:core-base :core-model :core-providers)
 :plugins
 ((:id :provider/openai-compatible
   :plugin :provider/openai-compatible
   :service-binding :provider-registry
   :config (:provider-id :openai
            :base-url "https://api.openai.com/v1"
            :credential-env "OPENAI_API_KEY")))
 :governance (:trusted-plugins ()))
```

Future routing modes (primary/fallback, weighted, capability/cost/latency
routing) remain inside RFC-0006 model routing contracts. Provider plugins MUST
NOT redefine contracts or silently replace protected contracts; replacement
requires explicit profile/policy/trust authorization and compatibility checks.

## 13. Plugin Configuration

Configuration follows RFC-0005's fixed precedence:

```text
Plugin Defaults
  -> Bundle Configuration
  -> Profile Configuration
  -> Environment Configuration
  -> Explicit Runtime Overrides
```

Plugin configuration schemas declare keys/types/defaults/required fields and
secret-reference formats. Configuration flow: load layered configuration ->
validate schema -> resolve secret references -> normalize values -> configure/
initialize plugin. Secrets are references (environment/secret provider), never
literal manifest/profile values or unredacted logs/events. Config updates are
explicit: hot-apply, reconfigure, or restart-required behavior is declared by
the plugin; running instances are not mutated implicitly by default.

## 14. Plugin Security and Governance

Trust levels (built-in, verified, local, untrusted) inform policy but never
substitute for permission authorization. Manifest `:capabilities`/`:permissions`
are requests; the Security Manager grants/denies based on validated policy,
principal, and governance. Plugins cannot expand their own permissions.

Protected services (security, execution, approval, policy, session/persistence,
and execution/storage backends) require explicit manifest permission plus
profile `:governance (:trusted-plugins ...)` authorization for external
providers; protected contracts reject unauthorized/incompatible registration on
every path, including scoped overlays. Built-in plugins must also follow
capability policy.

Native Lisp plugins share the trusted Lisp image and are not a sandbox; CLOS/
package namespaces do not provide security isolation. Untrusted plugins and
generated code MUST NOT load directly into the main Lisp image and must use
process/container/execution isolation (RFC-0012/RFC-0030). Source/integrity
verification and least-privilege permissions apply before activation.

## 15. Failure Handling and Recovery

| Failure | Handling |
|---|---|
| Invalid manifest / duplicate id | Reject discovery/registration |
| Missing/conflicting dependency, cycle, incompatible kernel | Reject resolution |
| Initialization failure | Roll back partial resources, mark Failed, report |
| Activation failure | Deactivate/stop already activated resources in reverse order, mark Failed |
| Health check failure | Mark degraded/unhealthy; report; policy may restart/replace |
| Service failure | Mark unavailable, reject new work, apply recovery policy |
| Stop timeout | Bounded exceptional cleanup, report unresolved resources |
| Cleanup failure | Aggregate/report; continue remaining cleanup |
| Dependency failure | Stop/degrade consumers according to dependency policy |
| Unload failure | Keep instance observable in Failed/cleanup-needed state; do not claim unloaded |

A single optional plugin failure should not crash the runtime; required/critical
plugin failure follows composition policy (fail startup or enter defined
degraded state). Rollback proceeds in reverse order of successful operations.
Controlled restart/replacement/reinitialization must re-run dependency and
governance validation and report observable lifecycle events. Normal Stop/Unload
must not run on a plugin that did not successfully initialize unless explicitly
supported.

## 16. Upgrade, Replacement, and Migration

Controlled plugin replacement stops/deactivates the old instance, validates new
version/kernel/service compatibility, loads/initializes/activates the new
instance, verifies health, and either commits the switch or rolls back to the
old version with configuration/service restoration. The default strategy is
stop-and-replace; blue-green/rolling upgrades are future extensions for multiple
workers/remote backends. Plugin data migrations are versioned and scoped to the
plugin's own records; plugins must not mutate another domain's data. Code,
configuration, database, and runtime-state migrations are distinguishable;
irreversible migrations are declared before upgrade and coordinated with
persistence/backup/rollback contracts.

## 17. Plugin Manager API

Conceptual public interface (names are conceptual, not fixed signatures):

```lisp
(discover-plugins manager source)
(register-plugin manager descriptor)
(resolve-plugin manager plugin-id)
(initialize-plugin manager plugin-id &key configuration context)
(activate-plugin manager plugin-id context)
(deactivate-plugin manager plugin-id &key reason timeout context)
(stop-plugin manager plugin-id &key reason timeout context)
(unload-plugin manager plugin-id context)
(restart-plugin manager plugin-id &key context)
(replace-plugin manager plugin-id new-descriptor &key context)
(find-plugin manager plugin-id)
(list-plugins manager &key state)
(plugin-status manager plugin-id)
(check-plugin-health manager plugin-id context)
```

Batch operations initialize/activate in dependency order and deactivate/stop/
unload in reverse dependency order. Lifecycle operations on the same plugin
instance are serialized. Requests pass only configuration values/secret
references, validated before activation; lifecycle APIs return explicit results
or typed conditions.

## 18. Plugin DSL

Declarative macros expand into manifest v2 metadata, lifecycle entry points, and
factory/class bindings without executing lifecycle code or side effects at
expansion time:

```lisp
(define-plugin deepseek-provider
  (:id :provider/deepseek)
  (:version "1.0.0")
  (:kernel-compatibility (:min-version "0.3.1"))
  (:dependencies (:required (:core/model-gateway)))
  (:provides (:services ((:id :deepseek/provider :version "1.0"))
                        :events ((:type :deepseek/ready))))
  (:consumes (:services ((:id :model-gateway :contract-version "1.0"))))
  (:configuration (:optional (:credential-env :timeout)))
  (:capabilities (:model-provider))
  (:permissions (:network.outbound))
  (:lifecycle (:resolve ... :initialize ... :activate ...
              :deactivate ... :stop ... :unload ... :health ...))
  (:implementation deepseek-provider-plugin))
```

Expansion produces registration metadata; validation, resolution, activation,
service publication, and Scope ownership occur through Plugin Manager
operations.

## 19. Example: Model Provider Plugin

```lisp
(defclass example-provider-plugin (harness-plugin)
  ((provider :initform nil :accessor example-provider)))

(defmethod plugin-initialize ((plugin example-provider-plugin) context)
  (let ((config (plugin-configuration plugin)))
    (setf (example-provider plugin)
          (make-example-provider
           :credential-env (getf config :credential-env)
           :base-url (getf config :base-url)
           :timeout (or (getf config :timeout) 30)))))

(defmethod plugin-activate ((plugin example-provider-plugin) context)
  (let ((provider (example-provider plugin))
        (registry (context-resolve-service context :provider-registry)))
    (plugin-register-resource
     plugin
     (lambda ()
       (provider-registry-remove registry (provider-id provider))))
    (plugin-provide-service
     plugin context :provider-registry provider
     :contract-version "1.0")))

(defmethod plugin-deactivate ((plugin example-provider-plugin) context)
  (declare (ignore context))
  (mark-not-accepting-new-requests (example-provider plugin)))

(defmethod plugin-stop ((plugin example-provider-plugin) context)
  (declare (ignore context))
  (close-example-provider (example-provider plugin)))

(defmethod plugin-unload ((plugin example-provider-plugin) context)
  (declare (ignore context))
  (setf (example-provider plugin) nil))

(defmethod plugin-health ((plugin example-provider-plugin) context)
  (if (example-provider plugin) :healthy :degraded))
```

The example illustrates lifecycle structure; actual Provider Interface follows
RFC-0006. Consumers (for example Agent Runtime) resolve `:model-gateway` from
Context and never know that this plugin exists.

## 20. Built-in Plugin Catalog

The bootstrap host, kernel, platform, foundation, event catalog/definition
registries, protocol libraries, and host modes are non-plugin infrastructure.
Built-in core/provider plugin descriptors are compiled-in manifests using the
same manifest v2 shape and selected by canonical RFC-0005 profile `:bundles` and
`:plugins` rows (with optional `:governance`).

Representative domains/rows:

| Domain | Representative built-in core/provider rows |
|---|---|
| Context | `:core/prompt-registry`, `:core/workspace-instructions`, `:core/context-budgets`, `:core/context-compaction`, `:core/context`, `:core/context-artifacts` |
| Storage/domains | `:core/content-store`, `:core/attachment-store`, `:core/session`, `:core/persistence`; providers `:provider/content-*`, `:provider/attachment-*`, `:provider/session-*`, `:provider/persistence-*`; future domain rows `:core/workspace`, `:core/task` |
| Security/execution | `:core/security-manager`, `:core/execution-usage-ledger`, `:core/execution-service`, `:core/execution`; providers `:provider/execution-*` |
| Tools/integrations | `:core/tool-registry`, `:core/tool-executor`, `:core/builtin-tools`, `:core/mcp`, `:core/lsp` |
| Model | `:core/model-gateway`; providers `:provider/deepseek`, `:provider/openai-compatible` |
| Agent | `:core/agent-registry`, `:core/agent-loop`, `:core/run-manager` (Phase 2 target; replaces `:agent-manager`) |
| Workflow/orchestration/skills | `:core/workflow`, `:core/skills`, `:core/orchestration-scheduler`, `:core/subagent-manager`, `:core/orchestration` |
| Observability | `:core/observability` |

Profiles merge bundle rows with explicit `:plugins` rows by row `:id`; active
rows are authoritative and missing required services fail closed. Complete
catalog and contract versions are implementation-defined within these domains
and tracked by the generated service-contract inventory.

Core plugins package product capabilities; provider/extension plugins implement
or extend contracts through the same RFC-0003 lifecycle. Provider plugins MUST NOT
redefine contract interfaces or silently replace protected contracts.

## 21. Event Model and Observability

Plugin lifecycle and service/event changes publish typed events through the
RFC-0004 Event Dispatcher and registered event catalog. Event envelope contains
id, type, version, source, timestamp, correlation id, optional causation id,
and validated payload. Representative event types:

```text
:plugin/discovered :plugin/registered :plugin/resolved :plugin/initialized
:plugin/activated :plugin/deactivating :plugin/stopped :plugin/unloaded
:plugin/failed :plugin/health-changed :plugin/replaced
:service/registered :service/available :service/unavailable :service/unregistered
```

Delivery is the kernel in-memory semantics: process-local, best-effort,
non-persistent, possibly duplicated under async/retry, no global ordering.
Publication must not block critical cleanup; failures are reported/isolated.
Durable lifecycle audit/state records use persistence/event-store/outbox
(RFC-0015), separate from Event Dispatcher responsibilities.

Observability records plugin id/version/instance id/runtime id, operation, state
transition, failure condition, dependencies, cleanup result, service
registrations, health (`:healthy :degraded :unhealthy :unknown`), and timing
metrics. Health checks verify live resources/services, not merely object
existence.

## 22. Concurrency and Lifecycle Safety

Lifecycle operations on the same instance are serialized and thread-safe;
concurrent starts/stops must not duplicate resource creation. Plugin Manager
tables, Scope resource registries, and Service Registry registration/
unregistration are synchronized. Startup is dependency-ordered; shutdown is
reverse dependency-ordered with bounded stop timeouts:

```text
compute active dependency graph -> deactivate/stop dependents first
  -> unregister services/subs -> close Scopes -> unload instances
```

Runtime/config/service values are explicit arguments or resolved services, not
hidden global dynamic pointers. Asynchronous tasks/Fibers explicitly hold their
Context and resource Scope and are supervised/canceled with the owning plugin.
Dependency-aware shutdown must not stop a dependency while consumers may still
call it.

## 23. Persistence

Plugin durable state uses persistence services/backends (RFC-0015), not a
hardcoded database in plugin infrastructure. Logical records include plugin
descriptors/packages/versions, instances/state metadata, configurations
(redacted), dependencies, service registrations, lifecycle events/audit,
upgrade/replacement history, and migrations. Records use stable ids, versions,
and codecs; CLOS objects and live object references are never persisted. In-memory
runtime state is distinct from durable records, which support recovery,
auditing, and diagnostics without violating domain record ownership.

## 24. Conditions and Restarts

Typed conditions derived from a plugin error hierarchy include plugin not found,
invalid/unsafe manifest, duplicate id, dependency missing/conflict/cycle,
kernel/service incompatibility, initialization/activation/stop/unload failure,
stop timeout, service conflict, permission/governance denied, protected-service
violation, and invalid state transition. Each carries plugin id, operation,
state, dependency/contract context, and reason.

Restarts (conceptual) include retry-plugin-start, skip-optional-plugin,
disable-plugin, rollback-plugin-replacement, abort-runtime-startup, and
retry-cleanup. Restarts apply only when safety semantics are defined; retries
are bounded and must not bypass authorization, dependency validation, or
governance; irreversible side effects require explicit recovery policy.

## 25. ASDF System Organization

Kernel plugin primitives live in `ailh-kernel`; host composition lives in
`ailh-boot`; runtime configuration/profile-file/health facades live in
`ailh-services` (with `ailh-runtime` deleted and `ailh-management` narrowed to
plugin-store management). System roles:

```text
ailh-kernel       Context, Scope, Fiber, Effect, Service/Event, plugin
                  descriptors/lifecycle, introspection, protections
ailh-platform     OS/runtime adaptation, default Fiber/supervisor execution
ailh-foundation   safe config/schema/serialization/shared primitives
ailh-config       layered configuration/schema/precedence engine
ailh-boot         capability-free bootstrap host, built-in catalog,
                  Composition Manager (Profile/Bundle/Plan/Lock), plugin tree
ailh-services     canonical profile-file/runtime-config/host facades
ailh-* capability built-in core plugin substrate publishing :core/* contracts
provider/extension systems (ailh-llm-providers, ailh-plugin-hello, examples)
ailh-tests        lifecycle, architecture/compliance, contract, profile/tree tests
```

Dependency direction:

```text
kernel / platform / foundation (non-plugin)
    |
    +-- protocol/service-definition libraries
    |       |
    |       +-- built-in core capability modules (:core/*)
    |       |       |
    |       |       +-- extension/provider plugins (:provider/*, MCP/LSP)
    |       |
    |       +-- bootstrap host (ailh-boot) -> composition -> modes
    |
    +-- host/application facades (ailh-services/application/protocols/control)
```

Concrete ASDF dependencies avoid cycles and are enforced by architecture guards.
Kernel/host MUST NOT depend in reverse on Model Gateway, Agent Runtime,
provider implementations, or capability internals; capability modules must not
import host/control/CLI packages.

## 26. Testing Requirements

Unit/lifecycle tests cover manifest v2 safe parsing/rejection of legacy fields,
id uniqueness, semantic versions, kernel compatibility, dependency/version/cycle
resolution, deterministic order, every lifecycle state/transition, illegal
transition rejection, Scope resource cleanup/reverse order/idempotency, service
registration/unregistration/conflict, event subscription cleanup, configuration
validation/secret references, capability/governance checks, health, replacement/
rollback, and failure at each stage.

Integration tests cover built-in core plugin activation, provider registration/
replacement, runtime boot/shutdown dependency order, Service Registry/Event
Dispatcher integration, profile/bundle composition rows, protected-service
authorization, and plugin store discovery. Failure-injection tests cover
initialization/activation failures, stop timeouts, dependency failure, cleanup
failure, duplicate/concurrent starts/stops, interrupted replacement, crash
recovery, and repeated start/stop. Tests are deterministic/offline, clean up
resources, and use bounded timeouts.

## 27. Acceptance Criteria

1. Plugins are described by canonical manifest v2 and discovered/built-in
   descriptors without code evaluation.
2. Plugin code loads via ASDF and plugin dependencies resolve independently
   with version constraints, kernel compatibility, cycle/conflict rejection,
   and deterministic order.
3. Plugin Manager implements the RFC-0003 lifecycle state machine and rejects
   illegal transitions; this RFC does not restate or redefine the canonical
   states or transition table.
4. Plugin Manager exposes discover/register/resolve/initialize/activate/
   deactivate/stop/unload/restart/replace/health operations and enforces
   serialization, bounded shutdown, failure isolation, and dependency-aware
   reverse shutdown.
5. Each plugin owns a kernel Scope; resources/services/subscriptions clean up
   in reverse order and cleanup failures are isolated/reported.
6. Services use RFC-0004 lifecycle/ownership/replacement semantics; only
   available services resolve; events use RFC-0004 envelope/contracts/delivery
   semantics and are cleaned up on deactivation.
7. Configuration follows RFC-0005 fixed precedence and schema validation;
   secrets remain references; profile composition uses canonical fields only.
8. Capabilities/permissions are authorized by Security Manager; protected
   services require declared permission and profile governance trust; untrusted
   plugins use external isolation.
9. Failures, health, recovery, replacement, and migrations are observable and
   auditable; unsupported/uncertain operations fail closed.
10. Plugin package/external distribution verification, lifecycle events, durable
    records, and non-plugin/host boundaries are enforced by architecture guards
    and tests.

## 28. Implementation Roadmap

Implementation status and task ordering are tracked in
[docs/roadmap.md](../roadmap.md). The plugin architecture follows RFC-0002–RFC-0005:
kernel/plugin primitives, manifest v2 and Plugin Manager, Service Registry/
Event Dispatcher, Composition Manager/Profiles/Bundles, host convergence, then
Phase 2 capability plugins and provider ecosystem. Future distribution features
(registry, signed packages, Git/remote installation, blue-green/rolling
upgrades) follow after core lifecycle/composition contracts are stable. Each step
completes only when its RFC acceptance criteria and architecture/test guards
pass.

## 29. Design Decisions

| Decision | Choice |
|---|---|
| Plugin runtime | CLOS + generic lifecycle protocol |
| Code loading | ASDF |
| Plugin metadata | Safe S-expression `plugin.sexp`, manifest v2; same shape for built-ins |
| Lifecycle | Owned by RFC-0003; RFC-0008 implements manifest/Plugin Manager integration and lifecycle entry points |
| Dependency management | Dedicated deterministic Resolver with cycle/version checks |
| Service discovery | Context-bound Service Registry (RFC-0004); no context-key DI |
| Resource ownership | Kernel Scope + reverse-order cleanup resources |
| Configuration | Schema-based layered config with RFC-0005 five-tier precedence |
| Secrets | Credential/secret references only |
| Event delivery | RFC-0004 in-memory best-effort Event Dispatcher; durable via persistence |
| Security | Capability/permission authorization by Security Manager + profile governance trust |
| Composition | RFC-0005 Profile/Bundle/Composition Manager, deterministic Plan/Lock |
| Initial deployment | In-process modular monolith with composed plugin tree |
| External isolation | Process/container/execution backend (RFC-0012/RFC-0030) |
| Persistence | Persistence service/backend plugins (RFC-0015) |
| Replacement | Stop-and-replace default; future blue-green/rolling |

## 30. Relationship to Other RFCs

| RFC | Relationship |
|---|---|
| RFC-0001 | Overall architecture; this RFC implements its plugin extension infrastructure |
| RFC-0002 | Kernel boundaries and Context/Scope/Fiber/Effect primitives |
| RFC-0003 | Sole normative owner of plugin lifecycle semantics, plus Context/Scope/Effect contracts consumed here |
| RFC-0004 | Service Registry and Event System contracts used by plugins |
| RFC-0005 | Profiles, Bundles, Composition Manager and configuration precedence |
| RFC-0006 | Model Gateway/provider contract implemented by model provider plugins |
| RFC-0009 | Agent Runtime/Context contracts implemented by agent core plugins |
| RFC-0007 | Run lifecycle owned by `:run-manager` core plugin |
| RFC-0010 | Session/Workspace/Task/Artifact domain ownership |
| RFC-0012, RFC-0030 | Execution backend and isolation provider boundaries |
| RFC-0015, RFC-0028 | Persistence substrate (RFC-0015) and execution recovery semantics (RFC-0028) boundaries |
| RFC-0021, RFC-0022 | Workflow, tools, and skills capabilities packaged as plugins |

This RFC is the unified extension infrastructure; other RFCs own their business
protocols and this RFC turns those contracts into manageable plugin services.

## 31. Final Architectural Principle

The plugin system is the unified component management mechanism of AILisp
Harness, not a dynamic code loader:

- ASDF manages code loading.
- Manifest v2 describes static metadata, dependencies, lifecycle entry points,
  configuration, capabilities, and service/event contracts.
- The Plugin Manager implements RFC-0003 lifecycle transitions, entry points, and recovery integration without redefining lifecycle semantics.
- The Resolver manages deterministic dependency/version ordering.
- The Composition Manager manages Profile/Bundle compositions and lock manifests.
- The Service Registry and Event Dispatcher manage capability discovery and
  communication under RFC-0004 semantics.
- Kernel Scope manages resource ownership, cancellation, and deterministic cleanup.
- Security Manager and profile governance manage permissions and protected
  service trust.
- Persistence services manage durable plugin state and lifecycle audit.
