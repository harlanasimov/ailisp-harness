# RFC-0004: Plugin Packaging and Lifecycle

- **Status:** Draft
- **Version:** 0.1.0
- **Target Implementation:** Common Lisp / SBCL
- **Architecture:** Modular Monolith implementation layers with All-Plugin Runtime composition
- **Persistence:** PostgreSQL
- **Primary Object Model:** CLOS
- **Package Management:** ASDF + AILisp Harness Plugin Registry
- **Dependencies:** RFC-0001, RFC-0002, RFC-0003

---

## 1. Abstract

This RFC defines the unified Plugin Packaging and Lifecycle specification for AILisp Harness.

AILisp Harness adopts the All-Plugin Architecture, providing capabilities such
as Model Gateway, Agent Runtime, Tool Runtime, Memory, Execution Backend,
Observability, and MCP/LSP integrations as installable, configurable,
composable built-in core plugins or extension plugins. ACP/SDK/control protocol
modes and the bootstrap host remain non-plugin host/protocol infrastructure.

The plugin system is responsible for:

1. Plugin metadata and package format.
2. Plugin discovery and registration.
3. Plugin version management.
4. Plugin dependency declaration and dependency resolution.
5. Plugin installation, initialization, startup, stopping, and uninstallation.
6. Plugin lifecycle hooks.
7. Plugin resource registration and automatic cleanup.
8. Plugin configuration and Secret references.
9. Plugin capability and service registration.
10. Plugin health checks and failure isolation.
11. Plugin upgrades, rollback, and compatibility checks.
12. Dependency constraints and conflict handling between plugins.

The goal of this RFC is to establish a unified Plugin Runtime so that all core subsystems can be extended through the same mechanism without implementing lifecycle management separately for each type of plugin.

### Non-plugin boundaries

Replaceable product capabilities are composed as built-in and provider core
plugins through the bootstrap host and service-driven plugin tree, while
RFC-0001's layered ASDF modules remain the implementation substrate. The
following boundaries apply:

- The **bootstrap host** creates the kernel/context/catalog, resolves
  profiles/bundles/patches, boots the plugin tree, and launches UI/protocol
  modes; it is intentionally not a plugin.
- **Kernel, platform, foundation, and protocol/service-definition libraries**
  are shared infrastructure rather than plugins. A protocol library may define
  a service contract while provider plugins implement it.
- **Built-in core plugins** package product capabilities (for example
  security, execution, model gateway, tools, session/persistence, context,
  agent, workflow, observability, and control) and expose them through kernel
  services, scopes, effects, config, health, and replacement semantics.
- **Extension plugins** provide optional capabilities or alternate provider
  implementations through the same kernel plugin lifecycle.
- A plugin is a runtime composition and lifecycle unit, not every ASDF system,
  function, or macro. Core modules may retain their existing internal
  implementations while adding plugin wrappers and service contracts.
- Security/trust rules protect security, execution, approval, policy, and
  session-persistence contracts; replay/determinism rules require the
  effective plugin composition to be recorded and checked for durable sessions.
- CLI, control/ACP, session/event, MCP/LSP, and plugin surfaces follow their
  respective specification contracts. Profile composition uses
  `:plugin-bundles`/`:plugins` rows and service contracts only; flat profile
  fields are outside this specification.

The layered ASDF boundaries in RFC-0001 remain valid implementation packaging;
the plugin tree does not require each module to implement its own
plugin manager.

## 2. Design Principles

### 2.1 Plugin as a First-class Runtime Component

A plugin is not merely a code-loading unit; it is a complete component managed by the Runtime.

A Plugin must have:

- A unique identity.
- An explicit version.
- Dependency declarations.
- A configuration Schema.
- Services or capabilities it provides.
- A lifecycle implementation.
- A resource ownership scope.
- A health check interface.
- Optional upgrade and migration logic.

Plugins must not manage their own lifecycle outside the Runtime.

### 2.2 Explicit Lifecycle

All plugins must pass through explicit lifecycle stages.

The following are prohibited:

- Automatically connecting to external services during package loading.
- Starting background tasks during `defclass` or `defmethod` initialization.
- Performing irreversible external side effects during ASDF loading.
- Creating long-lived threads without Runtime management.
- Continuing to hold Runtime resources after a plugin is uninstalled.

ASDF is responsible for loading code, and the Plugin Manager is responsible for managing the plugin lifecycle.

### 2.3 Dependency Inversion

Business modules depend on stable interfaces rather than concrete plugins.

For example:

- Agent Runtime depends on the Model Gateway Protocol.
- Model Gateway Provider plugins implement Provider Adapters.
- Tool Runtime depends on the Tool Provider Protocol.
- MCP plugins provide a remote Tool Provider.
- Memory Runtime depends on the Memory Backend Protocol.
- PostgreSQL Memory plugins implement a persistent backend.

Business modules must not directly depend on a specific vendor's plugin package.

### 2.4 Explicit Resource Ownership

Each plugin has its own independent Plugin Scope.

Resources registered while a plugin is starting must belong to that Scope:

- Event Subscriptions.
- Service Registrations.
- Tool Registrations.
- Background Tasks.
- Scheduler Jobs.
- Network Connections.
- Database Connections.
- File Handles.
- Execution Workers.
- Timers.
- Health Check Providers.

When a plugin stops, the Runtime must release these resources in reverse order.

Cleanup must be idempotent and must execute all cleanup actions whenever possible. Multiple cleanup errors should be reported in aggregate rather than skipping remaining resources because of the first error.

### 2.5 Runtime State Is Not Plugin State

A distinction must be made between:

- Plugin Definition: the static plugin definition.
- Plugin Instance: a plugin instance within a particular Runtime.
- Plugin Runtime State: in-process runtime state.
- Plugin Persistent State: state that must be retained in the database.

CLOS objects in a Lisp Image are not a persistent data source.

Persistent data must use versioned DTOs or database records.

---

## 3. Scope

### 3.1 In Scope

This RFC defines:

- Plugin Manifest.
- Plugin Definition.
- Plugin Instance.
- Plugin Registry.
- Plugin Manager.
- Plugin Resolver.
- Plugin Scope.
- Plugin Lifecycle.
- Service Registration.
- Extension Points.
- Plugin Configuration.
- Plugin Dependency Graph.
- Plugin Compatibility.
- Plugin Upgrade and Rollback.
- Plugin Health.
- Plugin Failure Handling.
- Plugin Security Boundary.

### 3.2 Out of Scope

The following are defined by other RFCs:

| Subsystem | Specification |
|---|---|
| Runtime Context and overall lifecycle | RFC-0001 |
| Model Gateway and Provider Protocol | RFC-0002 |
| Agent Runtime and Context Management | RFC-0003 |
| Detailed execution protocol for Tool Runtime | Subsequent Tool Runtime specification |
| Memory data model and retrieval strategy | RFC-0007 |
| DSL and macro system | RFC-0008 |
| Persistence and Crash Recovery | RFC-0009 |
| Live Programming and Image Management | RFC-0010 |
| Execution Backend security isolation | RFC-0006 |

This RFC defines how these subsystems are installed and run as plugins; it does not redefine their internal business protocols.

---

## 4. Terminology

| Name | Definition |
|---|---|
| Plugin | An extension component managed by the Plugin Manager |
| Plugin Manifest | Plugin metadata and dependency declarations |
| Plugin Definition | The static CLOS definition of a plugin |
| Plugin Instance | The plugin object actually running in a particular Runtime |
| Plugin Registry | Registry of plugin metadata |
| Plugin Manager | A component that manages the plugin lifecycle |
| Plugin Resolver | A component that resolves plugin dependencies and version constraints |
| Plugin Scope | The resource lifecycle scope owned by a plugin |
| Plugin Provider | A plugin that implements a service interface |
| Extension Point | A stable interface through which plugins can extend the system |
| Service Contract | A versioned interface defined by a protocol/service-definition library and published by a plugin through the kernel service registry |
| Plugin Bundle | A distributable plugin package |
| Plugin Capability | A capability declared as provided by a plugin |
| Plugin Dependency | A dependency of a plugin on another plugin or service |
| Plugin Effect | Resources and side effects produced during a plugin's lifecycle |

---

# 5. Plugin Architecture

## 5.1 High-level Architecture

The plugin system consists of the following components:

```text
                 Bootstrap Host (non-plugin)
                             |
                  Runtime Kernel / Context
                             |
                     Plugin Manager
                             |
              +--------------+--------------+
              |              |              |
         Plugin Registry  Plugin Resolver  Plugin Loader
              |              |              |
              +--------------+--------------+
                             |
                      Plugin Lifecycle
                             |
              +--------------+--------------+
              |              |              |
          Plugin Scope   Service Registry  Event Bus
              |              |              |
              +--------------+--------------+
                             |
                     Plugin Instances
                             |
        +--------------------+--------------------+
        |                    |                    |
    Core Plugins        Provider Plugins     Extension Plugins
        |                    |                    |
    Agent Runtime        OpenAI Adapter        MCP Server
    Tool Runtime         Anthropic Adapter     LSP Adapter
    Memory Runtime       Local Model Adapter   Custom Tools
    Execution Runtime    PostgreSQL Backend    Observability Exporter
```

### 5.2 Architectural Layers

The target composition places a non-plugin bootstrap host above this plugin
manager; the host creates the kernel and plugin runtime, resolves the profile
plugin tree, and launches application modes. Core plugins and extension plugins
are mounted beside one another in that tree rather than being wired by a
privileged composition root.

**Layer 1: Plugin Packaging**

Responsible for plugin description, versioning, dependencies, configuration Schema, and distribution.

**Layer 2: Plugin Discovery**

Responsible for resolving built-in core descriptors and per-user plugin-store
descriptors referenced by active profile plugin rows. Profile plugin-directory
discovery fields are not part of the profile schema.

**Layer 3: Plugin Resolution**

Responsible for version constraints, dependency graphs, conflict detection, and startup order.

**Layer 4: Plugin Lifecycle**

Responsible for installation, initialization, startup, stopping, uninstallation, and disposal.

**Layer 5: Plugin Services**

Responsible for registering capabilities such as Services, Tools, Model Providers, and Memory Backends with the Runtime.

**Layer 6: Plugin Resource Management**

Responsible for Plugin Scopes, Effects, and resource release.

---

# 6. Plugin Manifest

The Plugin Manifest is the foundation for plugin distribution and dependency resolution.

The manifest is a safe S-expression descriptor named `plugin.sexp`. The reader
binds `*read-eval*` NIL, enforces size, depth, cycle, and string bounds,
validates allowed keys, and evaluates no code during parsing. Compiled-in
built-in core descriptors use the same descriptor shape with source type
`:built-in`; external `plugin.sexp` descriptors default to `:external` and
cannot declare that built-in source type.

Example:

```lisp
(:id :provider/example
 :system "ailh-provider-example"
 :factory "AILH-PROVIDER-EXAMPLE:MAKE-EXAMPLE-PROVIDER-PLUGIN"
 :description "Example model provider plugin"
 :version "1.0.0"
 :runtime-min-version "0.3.1"
 :manifest-version 1
 :service-contracts ((:id :example/model-provider :version "1.0"))
 :required-service-injections
 ((:id :model-gateway :contract-version "1.0"))
 :optional-service-injections ((:id :observability-hooks))
 :permissions (:network.outbound))
```

Plugin descriptors use this single manifest contract; no format compatibility
adapter layer is part of the specification.

## 6.1 Descriptor Fields

Every plugin descriptor must provide `:id`, `:system`, and `:factory`.
Supported fields are:

| Field | Description |
|---|---|
| `:id` | Stable unique plugin or descriptor ID (required keyword symbol) |
| `:system` | ASDF system that loads the implementation (required) |
| `:factory` | Factory designator/string that creates the plugin instance (required) |
| `:description` | Human-readable description |
| `:version` | Plugin version (defaults to the Harness version when omitted) |
| `:runtime-min-version` | Minimum compatible Harness version (optional `:runtime-max-version`) |
| `:manifest-version` | Descriptor schema version (defaults to `1`) |
| `:service-contracts` | Services provided with contract versions |
| `:metadata` | Bounded declarative property list; known `:runtime-config` bindings/variants are validated before composition |

Optional dependency and permission fields include `:depends-on`,
`:optional-dependencies`, `:version-requirements`,
`:required-service-injections`, `:optional-service-injections`, and
`:permissions`. Service injections use a service id symbol or
`(:id SERVICE-ID :contract-version STRING)`; duplicates, conflicts, malformed
keys, and self-injection are rejected. Service contracts are versioned
independently of the plugin version.

## 6.2 Plugin ID

A plugin ID must be stable and unique within a catalog. Current built-in IDs use
keyword namespaces such as:

```text
:core/security-manager
:core/model-gateway
:core/tool-registry
:core/agent-loop
:core/orchestration
:provider/deepseek
:provider/openai-compatible
:provider/execution-local-process
```

External example plugins may use a simple keyword id such as `:hello`.

A plugin ID should not contain a version number.

## 6.3 Semantic Versioning

Plugin versions use Semantic Versioning:

`MAJOR.MINOR.PATCH`

Rules:

- MAJOR: Incompatible API or behavioral changes.
- MINOR: Backward-compatible feature additions.
- PATCH: Backward-compatible bug fixes.

Runtime APIs and Service Contracts must also have independent versions.

Compatibility between two Service Contracts cannot be determined solely from the plugin version.

---

# 7. Plugin Bundle

## 7.1 Bundle Structure

Recommended plugin directory structure:

```text
plugins/
  model-provider-example/
    plugin.sexp
    model-provider-example.asd
    README.md
    LICENSE
    src/
      package.lisp
      plugin.lisp
      provider.lisp
    tests/
      package.lisp
      plugin-tests.lisp
```

Plugins that require external resources may also include:

```text
  execution-docker/
    plugin.sexp
    execution-docker.asd
    src/
    resources/
    migrations/
    tests/
```

## 7.2 ASDF Integration

Common Lisp plugins use an ASDF System as their code-loading unit.

For example:

```lisp
(asdf:defsystem "ailh-provider-example"
  :description "Example Model Provider Plugin"
  :version "1.0.0"
  :depends-on ("ailh-kernel"
               "ailh-llm")
  :serial t
  :components
  ((:file "src/package")
   (:file "src/provider")
   (:file "src/plugin")))
```

ASDF is responsible only for:

- Locating Systems.
- Resolving Lisp System dependencies.
- Loading Lisp source code or FASLs.
- Providing compilation and loading mechanisms.

The Plugin Manager is responsible for:

- Plugin registration.
- Configuration validation.
- Plugin dependency resolution.
- Lifecycle.
- Service Registration.
- Resource Ownership.
- Plugin uninstallation and stopping.

**The ASDF Dependency Graph and the Plugin Dependency Graph are two different graphs.**

ASDF dependencies represent code-loading dependencies.

Plugin dependencies represent runtime capability dependencies.

The two must remain consistent, but must not be conflated.

## 7.3 Plugin Distribution

The initial version supports three sources:

1. Built-in Plugins: Installed with the Harness.
2. Local Plugins: Plugins in the local filesystem.
3. Git Plugins: Plugins installed from a Git Repository.

The following may be added later:

- Plugin Registry.
- OCI Artifact.
- Signed Plugin Bundle.
- Remote Plugin Repository.

External plugin installation must verify source, version, and integrity.

Unverified plugin packages must not be automatically loaded into a production Runtime.

---

# 8. Plugin Object Model

## 8.1 Plugin Definition

A Plugin Definition represents the static definition of a plugin.

```lisp
(defclass plugin-definition ()
  ((id
    :initarg :id
    :reader plugin-definition-id)

   (name
    :initarg :name
    :reader plugin-definition-name)

   (version
    :initarg :version
    :reader plugin-definition-version)

   (manifest
    :initarg :manifest
    :reader plugin-definition-manifest)

   (implementation-class
    :initarg :implementation-class
    :reader plugin-definition-class)

   (dependencies
    :initarg :dependencies
    :reader plugin-definition-dependencies)

   (provides
    :initarg :provides
    :reader plugin-definition-provides)

   (configuration-schema
    :initarg :configuration-schema
    :reader plugin-definition-configuration-schema)))
```

## 8.2 Plugin Instance

A Plugin Instance represents a running instance of a plugin within a particular Runtime.

```lisp
(defclass plugin-instance ()
  ((id
    :initarg :id
    :reader plugin-instance-id)

   (definition
    :initarg :definition
    :reader plugin-instance-definition)

   (runtime-context
    :initarg :runtime-context
    :reader plugin-runtime-context)

   (state
    :initform :discovered
    :accessor plugin-state)

   (configuration
    :initarg :configuration
    :accessor plugin-configuration)

   (scope
    :initform nil
    :accessor plugin-scope)

   (services
    :initform nil
    :accessor plugin-services)

   (dependencies
    :initform nil
    :accessor plugin-resolved-dependencies)

   (health
    :initform :unknown
    :accessor plugin-health-status)

   (started-at
    :initform nil
    :accessor plugin-started-at)

   (stopped-at
    :initform nil
    :accessor plugin-stopped-at)))
```

## 8.3 Plugin Scope

Each plugin has an independent resource Scope.

```lisp
(defclass plugin-scope ()
  ((plugin-id
    :initarg :plugin-id
    :reader plugin-scope-plugin-id)

   (runtime-context
    :initarg :runtime-context
    :reader plugin-scope-runtime-context)

   (effects
    :initform nil
    :accessor plugin-scope-effects)

   (state
    :initform :active
    :accessor plugin-scope-state)

   (lock
    :initform (bt:make-lock "plugin-scope")
    :reader plugin-scope-lock)))
```

An Effect represents a cleanable resource registered by a plugin.

```lisp
(defclass effect ()
  ((description
    :initarg :description
    :reader effect-description)

   (owner
    :initarg :owner
    :reader effect-owner)

   (disposed-p
    :initform nil
    :reader effect-disposed-p)

   (failed-p
    :initform nil
    :reader effect-failed-p)

   (condition
    :initarg :condition
    :initform nil
    :accessor effect-condition)))
```

When registering a resource, a cleanup action must be registered at the same time.

```lisp
(plugin-register-effect cleanup-function &key description)

(scope-add-effect scope effect)
```

Cleanup order must be the reverse of registration order.

Closing a Scope must be idempotent.

Registering new Effects after a Scope has been closed is prohibited.

---

# 9. Plugin Lifecycle

## 9.1 Lifecycle States

Plugin lifecycle:

```text
DISCOVERED
    |
    v
RESOLVED
    |
    v
INSTALLED
    |
    v
INITIALIZED
    |
    v
STARTED
    |
    v
STOPPING
    |
    v
STOPPED
    |
    v
DISPOSED
```

Failure state:

```text
FAILED
```

State descriptions:

| State | Description |
|---|---|
| DISCOVERED | Manifest has been discovered |
| RESOLVED | Dependencies have been resolved |
| INSTALLED | Plugin code and configuration have been installed |
| INITIALIZED | Plugin initialization succeeded |
| STARTED | Plugin is running and providing services |
| STOPPING | Shutting down |
| STOPPED | Stopped, but can still be restarted |
| DISPOSED | Plugin instance has been destroyed |
| FAILED | A lifecycle operation failed |

### 9.2 Lifecycle Transition Rules

Valid state transitions:

| From | To | Operation |
|---|---|---|
| DISCOVERED | RESOLVED | resolve |
| RESOLVED | INSTALLED | install |
| INSTALLED | INITIALIZED | initialize |
| INITIALIZED | STARTED | start |
| STARTED | STOPPING | stop |
| STOPPING | STOPPED | finish-stop |
| STOPPED | INITIALIZED | initialize-again |
| STOPPED | DISPOSED | dispose |
| FAILED | STOPPED | recover |
| FAILED | DISPOSED | dispose |

Jumping directly from `DISCOVERED` to `STARTED` is prohibited.

All state changes must go through a unified state transition interface.

```lisp
(defgeneric transition-plugin-state (plugin new-state
                                     &key reason))
```

An illegal transition must signal:

```lisp
invalid-plugin-state-transition
```

### 9.3 Plugin Lifecycle Contract

Plugin base class:

```lisp
(defclass harness-plugin ()
  ((context
    :initarg :context
    :accessor plugin-context)

   (scope
    :initform nil
    :accessor plugin-scope)

   (configuration
    :initarg :configuration
    :accessor plugin-configuration)))
```

Lifecycle Generic Functions:

```lisp
(defgeneric plugin-resolve (plugin resolver))

(defgeneric plugin-install-resources (plugin context))

(defgeneric plugin-initialize (plugin context))

(defgeneric plugin-start (plugin context))

(defgeneric plugin-stop (plugin context))

(defgeneric plugin-dispose (plugin context))

(defgeneric plugin-health (plugin context))

(defgeneric plugin-configure (plugin configuration))
```

Default implementations:

```lisp
(defmethod plugin-resolve ((plugin harness-plugin) resolver)
  t)

(defmethod plugin-install-resources ((plugin harness-plugin) context)
  t)

(defmethod plugin-initialize ((plugin harness-plugin) context)
  t)

(defmethod plugin-start ((plugin harness-plugin) context)
  t)

(defmethod plugin-stop ((plugin harness-plugin) context)
  t)

(defmethod plugin-dispose ((plugin harness-plugin) context)
  t)

(defmethod plugin-health ((plugin harness-plugin) context)
  :healthy)
```

The default methods apply only to plugins with no additional lifecycle behavior.

### 9.4 Lifecycle Semantics

**Resolve**

- Check dependencies.
- Check version constraints.
- Check conflicts.
- Build the dependency graph.
- Determine initialization order.

**Install**

- Check the code package and resources.
- Validate the Manifest.
- Validate the configuration Schema.
- Prepare persistent resources required by the plugin.
- External services should not be started by default.

**Initialize**

- Create the Plugin Scope.
- Inject the Runtime Context.
- Inject dependent services.
- Validate configuration.
- Register internal components.
- Prepare resources required for startup.

**Start**

- Establish connections.
- Register Services.
- Register Event Subscriptions.
- Start background tasks.
- Start Health Checks.
- Expose capabilities externally.

**Stop**

- Stop accepting new requests.
- Mark the plugin as Draining.
- Wait for active operations to finish or until the timeout expires.
- Cancel background tasks.
- Unregister externally exposed Services.
- Clean up the Plugin Scope.

**Dispose**

- Clean up instance-level resources.
- Release object references that are no longer needed.
- Remove the plugin instance record from the Runtime.

Dispose is not equivalent to deleting the plugin package from disk.

---

# 10. Dependency Management

## 10.1 Dependency Types

Plugin dependencies are divided into:

1. Plugin Dependency.
2. Service Dependency.
3. Runtime Dependency.
4. Capability Dependency.
5. Optional Dependency.

### Plugin Dependency

Depends on another explicit plugin ID.

For example:

```text
model-openai
    -> models-core
```

### Service Dependency

Depends on an abstract service rather than a specific implementation.

For example:

```text
agent-runtime
    -> model-gateway
```

### Runtime Dependency

Requires a specific version of the AILisp Harness Runtime.

### Capability Dependency

Requires the Runtime to provide a specific capability.

For example:

```text
scheduler
event-bus
secret-store
persistence
```

### Optional Dependency

A plugin can continue running without this dependency, but the related functionality is unavailable.

## 10.2 Dependency Graph

Plugin dependencies form a directed graph whose roots are non-plugin
infrastructure and service contracts, not runtime-core/plugin-api plugins:

```text
Bootstrap Host + kernel/platform/foundation/protocol libraries (non-plugin)
    |  (provide kernel service contracts and plugin lifecycle)
    |
    +---- models-core (:core/model-gateway)
    |        |
    |        +---- :provider/deepseek
    |        +---- :provider/openai-compatible
    |
    +---- agents-core (:core/agent-registry, :core/agent-loop, :core/agent-manager)
    |        |
    |        +---- agent extension plugins
    |
    +---- tools-core (:core/tool-registry, :core/tool-executor, :core/builtin-tools)
    |        |
    |        +---- :core/mcp
    |        +---- custom tool plugins
    |
    +---- memory-core (built-in core plugin, RFC-0007)
    |        |
    |        +---- memory provider plugins
    |
    +---- execution-core (:core/security-manager, :core/execution-service, :core/execution)
             |
             +---- :provider/execution-local-process
             +---- :provider/execution-terminal
             +---- :provider/execution-browser
```

Runtimes, kernel primitives, and protocol libraries are not plugin nodes; they
supply the service contracts and lifecycle that plugins depend on.

## 10.3 Resolution Algorithm

The Resolver must:

1. Collect all target plugins.
2. Read the Manifests.
3. Validate Runtime compatibility.
4. Resolve plugin version constraints.
5. Resolve Service Dependencies.
6. Check for missing dependencies.
7. Check for version conflicts.
8. Check for circular dependencies.
9. Build a directed acyclic graph.
10. Perform topological sorting.
11. Output the installation and startup plan.

If a circular dependency is found, startup is rejected by default.

Circular dependencies must not be concealed by arbitrarily breaking dependency order.

For modules that require bidirectional collaboration, the shared protocol should be extracted into an independent Core Package.

## 10.4 Dependency Resolution Policy

The initial version adopts a conservative policy:

- Each Service has only one Active Provider by default.
- Multiple Providers must be selected through explicit configuration.
- Optional Providers do not participate in mandatory dependencies.
- Version constraints must be explicit.
- Silent dependency upgrades are not allowed.
- Automatically installing plugins from the network when the Runtime starts is not allowed.
- The same Plugin ID has only one Active Instance in the same Runtime by default.

Provider Pools, load balancing, and multi-instance isolation may be supported later.

## 10.5 Dependency Injection

Plugin dependencies are injected through the kernel service registry bound to
the Runtime Context.

For example:

```lisp
(defmethod plugin-initialize ((plugin agent-runtime-plugin)
                              context)
  (let ((gateway
          (context-resolve-service context :model-gateway))
        (tool-registry
          (context-resolve-service context :tool-registry))
        (context-controller
          (context-resolve-service context :context-controller)))
    ...))
```

Plugins must not search for global variables on their own or access the internal instances of other plugins.

---

# 11. Service Registry

## 11.1 Purpose

The Service Registry is responsible for registering, resolving, and discovering
versioned services provided by plugins. The service registry bound to a context
is the single authoritative service source; context keys are not used for
service lookup. Service registries may be strict isolated boundaries
(`:isolated t`) or snapshots produced through the kernel `isolate` primitive;
isolated registries keep parent links for ownership/kernel inheritance but do
not fall back to parent definitions.

A service definition includes:

- Service ID.
- Contract Version.
- Owner / provider identity.
- Dependencies and optional injection map.
- Factory or constant value.
- Resolution scope (`:singleton` or `:transient`).

## 11.2 Service Registration

```lisp
(defclass service-definition ()
  ((id
    :initarg :id
    :reader service-definition-id)

   (dependencies
    :initarg :dependencies
    :initform nil
    :reader service-definition-dependencies)

   (inject
    :initarg :inject
    :initform nil
    :reader service-definition-inject)

   (factory
    :initarg :factory
    :reader service-definition-factory)

   (value
    :initarg :value
    :reader service-definition-value)

   (scope
    :initarg :scope
    :initform :singleton
    :reader service-definition-scope)

   (owner
    :initarg :owner
    :reader service-definition-owner)

   (contract-version
    :initarg :contract-version
    :initform "1.0"
    :reader service-definition-contract-version)))
```

Public API:

```lisp
(make-service-registry &key parent)

(service-registry-register registry service-id
                           &key dependencies inject factory value
                                scope owner contract-version)

(service-registry-find registry service-id)

(service-registry-resolve registry service-id &key context)

(service-registry-unregister registry service-id)

(service-registry-ids registry &key include-inherited)
```

Context bindings:

```lisp
(context-bind-service-registry context registry)

(context-service-registry context)

(ensure-context-service-registry context)

(context-install-service context service-id value
                         &key contract-version owner)

(context-resolve-service context service-id)
```

`context-resolve-service` resolves only through the bound service registry and
returns `(values value found-p)`. A registry may have a parent registry; local
definitions shadow parent definitions without mutating the parent, and removing
a local definition restores the parent definition. Protected contracts enforce
contract version, permission, and explicit trust authorization on every
registration path, including scoped overlays.

### 11.3 Service Ownership

A Service must be bound to the Provider Plugin Scope.

When the plugin stops:

1. The Service state becomes unavailable.
2. The Runtime stops dispatching new requests to it.
3. Active calls enter Drain.
4. The registration is removed after Drain completes.
5. Service resources are cleaned up.

The Service Registry must not continue to mark a Service as available after its plugin has stopped.

### 11.4 Service Contract

Each Service must have a stable interface protocol.

For example:

| Service | Contract |
|---|---|
| Model Gateway | RFC-0002 |
| Agent Runtime | RFC-0003 |
| Tool Runtime | Tool Runtime Protocol |
| Memory | RFC-0007 |
| Execution Backend | RFC-0006 |
| Event Bus | RFC-0001 |
| Persistence | RFC-0009 |

Service Contracts are separate from plugin implementations.

---

# 12. Extension Points

AILisp Harness exposes extension points through versioned service contracts,
profile plugin rows, and scoped contributions. There is no global mutable
extension-point registry: plugins publish or consume service contracts, and
scoped overrides are published as contributions in the owning plugin or agent
scope.

Representative service-contract extension points include:

| Service Contract | Purpose |
|---|---|
| `:model-gateway`, `:provider-registry` | Model provider and routing integration |
| `:agent-registry`, `:agent-loop`, `:agent-manager` | Agent runtime and loop strategy |
| `:tool-registry`, `:tool-executor` | Tool definitions and guarded execution |
| `:execution-service`, `:execution` | Execution backends |
| `:persistence-service`, `:session-persistence` | Persistence and session storage |
| `:observability-hooks` | Observability hooks and exporters |
| `:skill-registry`, `:workflow-registry` | Skills and workflow registration |
| `:orchestration-runtime`, `:subagent-manager` | Orchestration and subagent coordination |

Every Service Contract and Extension Point must have an explicit Protocol
Definition.

Plugin compatibility must not be determined solely by whether a Symbol exists in a Lisp Package.

## 12.1 Provider Selection

A Service Contract has one active provider in the effective plugin tree by
default. Alternate or replacement providers are selected through profile
`:plugins` rows and `:replace`/`:service-binding` rules rather than runtime
configuration globals.

For example:

```lisp
(:plugin-bundles (:core-base :core-model :core-providers)
 :plugins
 ((:id :core/model-gateway
   :plugin :core/model-gateway)
  (:id :provider/openai-compatible
   :plugin :provider/openai-compatible
   :service-binding :provider-registry
   :config (:provider-id :openai
            :base-url "https://api.openai.com/v1"
            :credential-env "OPENAI_API_KEY"))))
```

This may be extended in the future to:

- Primary / Fallback.
- Round Robin.
- Weighted Routing.
- Capability-based Routing.
- Cost-based Routing.
- Latency-based Routing.

Specific model routing is still defined by RFC-0002.

---

# 13. Plugin Configuration

## 13.1 Configuration Sources

Plugin configuration sources:

1. Runtime Defaults.
2. Plugin Defaults.
3. Runtime Configuration File.
4. Environment Variables.
5. Secret Store.
6. Explicit Runtime API.

Precedence is defined by the Runtime Configuration Policy and must remain predictable.

Recommended:

```text
Runtime Defaults
      |
Plugin Defaults
      |
Runtime Config
      |
Environment Overrides
      |
Secret References
```

Secrets should not be written into the Manifest as plain strings.

## 13.2 Configuration Schema

Each plugin should provide a configuration Schema.

Example:

```json
{
  "type": "object",
  "properties": {
    "base_url": {
      "type": "string"
    },
    "api_key": {
      "type": "string",
      "format": "secret-reference"
    },
    "timeout": {
      "type": "integer",
      "default": 30
    }
  },
  "required": ["api_key"]
}
```

Configuration flow:

```text
Load Configuration
        |
Validate Schema
        |
Resolve Secret References
        |
Normalize Values
        |
Plugin Configure
        |
Initialize
```

Configuration updates must not modify a running plugin instance directly by default.

The following should be chosen according to the plugin's declaration:

- Hot Apply.
- Reconfigure.
- Restart Required.

## 13.3 Configuration API

```lisp
(defgeneric validate-plugin-configuration
    (plugin configuration))

(defgeneric load-plugin-configuration
    (plugin source))

(defgeneric update-plugin-configuration
    (plugin configuration
     &key restart-policy))
```

---

# 14. Plugin Security

## 14.1 Trust Levels

Plugins are managed according to trust level:

| Level | Description |
|---|---|
| Built-in | Plugins bundled with the Harness |
| Verified | Plugins that have been signed or audited |
| Local | Local plugins installed by the user |
| Untrusted | Plugins from unverified sources |

Trust level cannot substitute for permission authorization.

Even Built-in Plugins must follow the Runtime's Capability Policy.

## 14.2 Capability Declaration

Plugins must declare the capabilities they require.

For example:

```json
{
  "security": {
    "capabilities": [
      "network.outbound",
      "filesystem.read:/workspace",
      "secrets.read:openai-api-key"
    ]
  }
}
```

Declarations in the Manifest are only permission requests, not permission grants.

Final authorization is determined by the Runtime Security Manager.

Plugins must not expand their own permissions.

## 14.3 In-process Plugin Limitation

When Common Lisp plugins run in the same Lisp Image, CLOS and Package Namespaces do not provide security isolation.

Therefore:

- Untrusted plugins must not be loaded directly into the main Lisp Image.
- Execution of untrusted code must use a separate process or Execution Backend.
- Plugin Capabilities must not be regarded as a sandbox for malicious Lisp code.
- Source and integrity verification must be performed before installing a plugin.
- Plugin runtime permissions must follow the principle of least privilege.

True isolation requires a process, container, or other controlled execution boundary.

---

# 15. Plugin Failure Handling

## 15.1 Failure Categories

| Failure | Handling |
|---|---|
| Manifest Invalid | Reject discovery or installation |
| Dependency Missing | Reject resolution |
| Version Conflict | Reject resolution |
| Initialization Failure | Roll back initialization resources |
| Startup Failure | Clean up resources that have already started |
| Health Check Failure | Mark as Degraded |
| Service Failure | Reject new requests and trigger the recovery policy |
| Stop Timeout | Enter the exceptional cleanup flow |
| Dispose Failure | Aggregate errors and record them |
| Dependency Failure | Stop or degrade consumers according to the dependency policy |

## 15.2 Failure Isolation

A single plugin startup failure should not cause the entire Runtime to crash by default.

However, a distinction must be made between:

- Required Plugin.
- Optional Plugin.
- Critical Plugin.

When a Required Plugin fails, Runtime startup should fail.

When an Optional Plugin fails, the Runtime may continue starting.

When a Critical Plugin fails, the Runtime Failure Policy determines whether to enter the Degraded state or stop.

## 15.3 Lifecycle Rollback

Startup process:

```text
Resolve
  |
Install
  |
Initialize A
  |
Start A
  |
Initialize B
  |
Start B
  |
Initialize C
  |
Start C
  |
Runtime Ready
```

If C fails to start:

```text
C Startup Failed
       |
       v
Cleanup C
       |
       v
Stop B
       |
       v
Stop A
       |
       v
Runtime Startup Failed
```

Rollback must proceed in reverse order of actual successful startup.

The normal Stop flow must not be called on a plugin that has not successfully initialized unless its implementation explicitly supports this case.

---

# 16. Plugin Upgrade and Rollback

## 16.1 Upgrade Model

Plugin upgrades are divided into:

1. Download.
2. Verify.
3. Resolve New Version.
4. Compatibility Check.
5. Prepare Migration.
6. Stop Old Instance.
7. Install New Version.
8. Initialize New Instance.
9. Start New Instance.
10. Health Check.
11. Commit Upgrade.

When an upgrade fails:

- Restore the old plugin version.
- Roll back reversible resource changes.
- Restore the old configuration.
- Re-register the old Service.
- Publish an Upgrade Failed Event.

## 16.2 Upgrade Strategies

Initially supported:

**Stop-and-Replace**

Stop the old version first, then start the new version.

Suitable for a single-process Modular Monolith implementation with All-Plugin Runtime composition.

Supported in the future:

**Blue-Green**

Run the old and new plugins simultaneously, then switch Service Registration after validation.

**Rolling Upgrade**

Suitable for multiple independent Workers or remote Backends.

## 16.3 Data Migration

Plugin data migrations must be versioned.

Plugins must not arbitrarily modify data tables owned by other plugins.

Using plugin namespaces is recommended:

```text
plugin_openai_*
plugin_memory_postgresql_*
plugin_execution_docker_*
```

Shared data structures are managed by the corresponding Core Service.

Upgrades must distinguish between:

- Code Migration.
- Configuration Migration.
- Database Migration.
- Runtime State Migration.

Database migrations that cannot be guaranteed to be reversible must be explicitly declared before the upgrade.

---

# 17. Plugin Manager API

The Plugin Manager is the main entry point to the plugin system.

```lisp
(defclass plugin-manager ()
  ((runtime-context
    :initarg :runtime-context
    :reader plugin-manager-runtime-context)

   (registry
    :initarg :registry
    :reader plugin-manager-registry)

   (resolver
    :initarg :resolver
    :reader plugin-manager-resolver)

   (instances
    :initform (make-hash-table :test #'equal)
    :reader plugin-manager-instances)

   (lock
    :initform (bt:make-lock "plugin-manager")
    :reader plugin-manager-lock)))
```

## 17.1 Public API

```lisp
(defgeneric discover-plugin (manager source))

(defgeneric register-plugin (manager definition))

(defgeneric install-plugin (manager plugin-id
                            &key configuration))

(defgeneric initialize-plugin (manager plugin-id))

(defgeneric start-plugin (manager plugin-id))

(defgeneric stop-plugin (manager plugin-id
                         &key timeout))

(defgeneric dispose-plugin (manager plugin-id))

(defgeneric uninstall-plugin (manager plugin-id))

(defgeneric enable-plugin (manager plugin-id))

(defgeneric disable-plugin (manager plugin-id))

(defgeneric resolve-plugin-dependencies (manager plugin-ids))

(defgeneric list-plugins (manager
                          &key state category))

(defgeneric find-plugin (manager plugin-id))

(defgeneric plugin-status (manager plugin-id))

(defgeneric check-plugin-health (manager plugin-id))

(defgeneric upgrade-plugin (manager plugin-id version))

(defgeneric rollback-plugin (manager plugin-id))
```

## 17.2 Batch Operations

```lisp
(defgeneric install-plugins (manager plugin-specs))

(defgeneric start-plugins (manager plugin-ids))

(defgeneric stop-plugins (manager plugin-ids))

(defgeneric dispose-plugins (manager plugin-ids))
```

Batch operations must respect dependency order.

Startup follows topological order.

Stopping follows the reverse of topological order.

## 17.3 Plugin Specification

An installation request may use:

```lisp
(install-plugin manager
                :provider/deepseek
                :configuration
                '(:credential-env "DEEPSEEK_API_KEY"
                  :timeout 30))
```

Only Secret References are passed in configuration, never plaintext credentials.

---

# 18. Plugin DSL

Common Lisp macros provide declarative plugin definitions.

```lisp
(define-plugin deepseek-provider
  (:id :provider/deepseek)
  (:version "1.0.0")
  (:name "DeepSeek Model Provider")

  (:depends-on
    (:service :model-gateway :contract-version "1.0"))

  (:provides
    (:model-provider :version "1.0"))

  (:permissions
    (:network-outbound))

  (:configuration
    (:credential-env :string :required t)
    (:base-url :string)
    (:timeout :integer :default 30))

  (:implementation
    deepseek-provider-plugin))
```

The macro should expand into:

1. Plugin Definition.
2. Manifest Metadata.
3. Configuration Schema.
4. Dependency Declarations.
5. Implementation Class Registration.

A macro must not start plugins or produce external side effects during expansion.

Configuration parsing and runtime validation must occur during explicit Lifecycle stages.

---

# 19. Example: OpenAI Model Provider Plugin

## 19.1 Implementation

```lisp
(defclass openai-provider-plugin (harness-plugin)
  ((provider
    :initform nil
    :accessor openai-provider)))

(defmethod plugin-initialize
    ((plugin openai-provider-plugin) context)

  (let ((configuration
          (plugin-configuration plugin)))

    (setf (openai-provider plugin)
          (make-openai-provider
           :credential-env
           (getf configuration :credential-env)
           :base-url
           (getf configuration :base-url)
           :timeout
           (getf configuration :timeout)))))

(defmethod plugin-start
    ((plugin openai-provider-plugin) context)

  (let* ((provider (openai-provider plugin))
         (registry (context-resolve-service context :provider-registry)))

    (plugin-register-effect
     (lambda ()
       (provider-registry-remove registry (provider-id provider))))

    (provider-registry-register registry provider)))

(defmethod plugin-stop
    ((plugin openai-provider-plugin) context)

  (close-openai-provider
   (openai-provider plugin)))
```

The example illustrates the lifecycle structure. The actual Provider Interface must follow RFC-0002.

## 19.2 Agent Runtime Consumption

Agent Runtime should not know that the OpenAI plugin exists.

It consumes only:

```lisp
(context-resolve-service context :model-gateway)
```

It then issues model requests through the Gateway Protocol defined by RFC-0002.

---

# 20. Built-in Plugin Catalog

The bootstrap host (`ailh-boot`), kernel (`ailh-kernel`), platform, foundation,
Event Bus, protocol/service-definition libraries, and ACP/SDK/control protocol
modes are non-plugin infrastructure and are not listed as capability plugins.

The built-in core catalog supplies descriptors and core bundles selected by
profile rows (`:plugin-bundles`, `:plugins`, `:disabled-plugin-bundles`).
Representative built-in rows:

| Domain | Built-in core / provider plugin rows |
|---|---|
| Context | `:core/prompt-registry`, `:core/workspace-instructions`, `:core/context-budgets`, `:core/context-compaction`, `:core/context-artifacts`, `:core/context` |
| Storage and persistence | `:core/content-store`, `:core/attachment-store`, `:core/session`, `:core/persistence`; providers `:provider/content-memory`, `:provider/content-file`, `:provider/attachment-memory`, `:provider/attachment-file`, `:provider/session-memory`, `:provider/session-file`, `:provider/persistence-memory`, `:provider/persistence-file` |
| Security and execution | `:core/security-manager`, `:core/execution-usage-ledger`, `:core/execution-service`, `:core/execution`; providers `:provider/execution-local-process`, `:provider/execution-terminal`, `:provider/execution-browser`, `:provider/execution-computer`, `:provider/execution-worktree` |
| Tools and integrations | `:core/tool-registry`, `:core/tool-executor`, `:core/builtin-tools`, `:core/mcp`, `:core/lsp` |
| Model | `:core/model-gateway`; providers `:provider/deepseek`, `:provider/openai-compatible` |
| Agent | `:core/agent-registry`, `:core/agent-loop`, `:core/agent-manager` |
| Observability, skills, workflow, orchestration | `:core/observability`, `:core/skills`, `:core/workflow`, `:core/orchestration-scheduler`, `:core/subagent-manager`, `:core/orchestration` |

Built-in core bundles include `:core-base`, `:core-context`, `:core-storage`,
`:core-tools`, `:core-integrations`, `:core-execution`, `:core-model`,
`:core-observability`, `:core-skills`, `:core-orchestration`, and
`:core-providers`. Profiles merge bundle rows with explicit `:plugins` rows by
row ID; active rows are authoritative and missing required services fail closed.
The complete catalog and contract versions are implementation-defined within
these domains.

### 20.1 Core Plugin vs Provider Plugin

**Core Plugin**

Packages a built-in product capability and publishes its service through
versioned kernel service contracts defined by protocol/service-definition
libraries.

**Provider / Extension Plugin**

Implements or extends a service contract through the same kernel plugin
lifecycle and scoped contributions.

For example:

```text
:core/model-gateway
    |
    +---- :provider/deepseek
    +---- :provider/openai-compatible

:core/security-manager + :core/execution-service
    |
    +---- :provider/execution-local-process
    +---- :provider/execution-terminal
    +---- :provider/execution-browser

:core/session / :core/persistence
    |
    +---- :provider/session-memory / :provider/session-file
    +---- :provider/persistence-memory / :provider/persistence-file
```

Provider plugins MUST NOT redefine contract interfaces and MUST NOT silently
replace protected contracts; replacement requires explicit profile/policy/trust
authorization and compatibility validation.

---

# 21. Event Model

The Plugin Manager must publish lifecycle events through the RFC-0001 Event Bus.

Event names:

```text
plugin.discovered
plugin.registered
plugin.resolved
plugin.installed
plugin.initialized
plugin.started
plugin.stopping
plugin.stopped
plugin.disposed
plugin.uninstalled
plugin.failed
plugin.health.changed
plugin.upgraded
plugin.upgrade.failed
plugin.rollback.completed
plugin.service.registered
plugin.service.unregistered
```

Events must include:

```lisp
(defstruct plugin-event
  event-id
  event-type
  plugin-id
  plugin-instance-id
  runtime-id
  timestamp
  sequence
  correlation-id
  trace-id
  payload)
```

Event publication must not block critical cleanup flows.

Lifecycle events that require reliable recording should use the persistence mechanism defined by RFC-0009.

The Event Bus and the Durable Event Log must maintain a separation of responsibilities.

---

# 22. Observability

The Plugin Manager must provide:

### Metrics

```text
plugin_instances_total
plugin_instances_started
plugin_instances_failed
plugin_start_duration_seconds
plugin_stop_duration_seconds
plugin_health_status
plugin_service_registrations
plugin_active_effects
plugin_dependency_resolution_duration_seconds
```

### Logs

At minimum, record:

- Plugin ID.
- Plugin Version.
- Plugin Instance ID.
- Runtime ID.
- Lifecycle Operation.
- State Transition.
- Failure Condition.
- Dependency Information.
- Cleanup Result.

### Health Check

```lisp
(plugin-health plugin context)
```

Returns a standardized status:

```text
:healthy
:degraded
:unhealthy
:unknown
```

A health check must not merely determine whether the plugin object exists.

It should check the services actually provided by the plugin whenever possible.

---

# 23. Concurrency and Lifecycle Safety

## 23.1 Plugin Manager Locking

Lifecycle operations on the same Plugin Instance must be serialized.

The following must not execute concurrently:

```text
start-plugin
stop-plugin
upgrade-plugin
dispose-plugin
```

## 23.2 Dependency-aware Shutdown

When stopping the Runtime:

1. Stop accepting new plugin management requests.
2. Compute the dependency graph of active plugins.
3. Stop plugins in reverse dependency order.
4. Unregister Services.
5. Clean up Scopes.
6. Dispose plugin instances.

Dependency relationship:

```text
Agent Runtime -> Model Gateway
```

On shutdown:

```text
Agent Runtime
      |
      v
Model Gateway
```

The Gateway must not be shut down while the Agent Runtime may still call it.

## 23.3 Thread Safety

The following must be explicit:

- The Plugin Manager's instance table is thread-safe.
- The Plugin Scope's Effect Registry is thread-safe.
- Registration and unregistration in the Service Registry are thread-safe.
- Lifecycle operations have atomic semantics.
- Concurrent starts or stops of the same instance must not result in duplicate resource creation.

Runtime and context values must not be stored as implicit global dynamic
pointers. Host/application code resolves the `:host/runtime` service through
the bootstrap host service registry or receives an explicit runtime value.

Plugin asynchronous tasks must explicitly hold the Runtime Context, Plugin
Instance, and any necessary Agent Context.

---

# 24. Persistence

Plugin persistent state is managed by PostgreSQL.

Recommended tables:

```text
plugins
plugin_versions
plugin_instances
plugin_configurations
plugin_dependencies
plugin_service_registrations
plugin_lifecycle_events
plugin_upgrade_history
plugin_migrations
```

Recommended fields:

### plugins

```text
id
name
current_version
manifest
source
trust_level
created_at
updated_at
```

### plugin_instances

```text
id
plugin_id
runtime_id
state
configuration_version
started_at
stopped_at
last_health_status
created_at
updated_at
```

### plugin_dependencies

```text
plugin_id
dependency_id
dependency_type
version_constraint
optional
```

### plugin_lifecycle_events

```text
event_id
plugin_instance_id
event_type
previous_state
new_state
timestamp
payload
```

The in-memory state of a plugin instance must be clearly distinguished from its database state.

Database records are used for recovery, auditing, and state tracking.

CLOS Objects or internal object references from a Lisp Image must not be persisted directly.

---

# 25. Conditions and Restarts

The plugin system must use Common Lisp Conditions to handle errors.

Recommended Conditions:

```lisp
(define-condition plugin-error (error)
  ((plugin-id
    :initarg :plugin-id
    :reader plugin-error-id)))

(define-condition plugin-not-found (plugin-error) ())

(define-condition plugin-invalid-manifest (plugin-error) ())

(define-condition plugin-dependency-error (plugin-error) ())

(define-condition plugin-version-conflict (plugin-error) ())

(define-condition plugin-initialization-failed (plugin-error) ())

(define-condition plugin-start-failed (plugin-error) ())

(define-condition plugin-stop-timeout (plugin-error) ())

(define-condition plugin-service-conflict (plugin-error) ())

(define-condition plugin-permission-denied (plugin-error) ())

(define-condition invalid-plugin-state-transition (plugin-error) ())
```

Recommended Restarts:

```lisp
retry-plugin-start
skip-optional-plugin
disable-plugin
rollback-plugin-upgrade
abort-runtime-startup
```

A Restart may be used only when the operation has well-defined safety semantics.

For example, startup must not be retried indefinitely merely because a plugin connection times out.

Before retrying irreversible side effects, it must first be determined whether retrying is safe.

---

# 26. ASDF System Organization

The unified plugin runtime is not a separate plugin stack: kernel plugin
primitives live in `ailh-kernel` and host composition lives in `ailh-boot`.
System roles are:

```text
ailh-kernel       plugin descriptors, lifecycle, services, scopes, effects,
                  events, introspection, and kernel protocols
ailh-platform     OS/runtime adaptation
ailh-foundation   safe config parsing, schema, shared primitives
ailh-boot         layered profile/bundle/patch composition, built-in core
                  catalog, plugin tree, protected services, host modes
ailh-* capability built-in core plugin implementation substrate publishing
                  :core/* service contracts
provider/extension systems (for example ailh-llm-providers and
                  examples/plugins/hello) ship plugin.sexp descriptors and
                  implement service contracts
ailh-tests        plugin lifecycle, architecture/compliance, contract, and
                  profile plugin-tree boot tests
```

Dependency direction:

```text
kernel / platform / foundation (non-plugin)
    |
    +---- protocol/service-definition libraries
    |        |
    |        +---- built-in core plugin modules (:core/*)
    |                 |
    |                 +---- extension/provider plugins (:provider/*, MCP/LSP)
    |
    +---- bootstrap host (ailh-boot) -> profile plugin tree -> modes
```

Concrete ASDF dependencies must avoid circular dependencies. The dependency
architecture is enforced by the project boundary guards.

The plugin runtime and host MUST NOT depend in reverse on Model Gateway, Agent
Runtime, or any concrete Provider implementation.

---

# 27. Testing Requirements

## 27.1 Unit Tests

The following must be tested:

- Manifest Schema Validation.
- Plugin ID Uniqueness.
- Semantic Version Parsing.
- Dependency Resolution.
- Version Conflict Detection.
- Circular Dependency Detection.
- Topological Ordering.
- Plugin Lifecycle Transition.
- Plugin Scope Cleanup.
- Effect Cleanup Ordering.
- Idempotent Stop.
- Idempotent Dispose.
- Service Registration.
- Service Conflict Detection.
- Configuration Validation.
- Secret Reference Resolution.
- Capability Validation.
- Health Check.
- Upgrade Rollback.

## 27.2 Integration Tests

At minimum, implement the following tests:

1. Install the Model Gateway Core Plugin.
2. Install the OpenAI Provider Plugin.
3. Start the Plugin Manager.
4. Verify that the OpenAI Provider registers successfully.
5. Invoke the Provider through the Model Gateway.
6. Stop the Provider.
7. Verify that the Service has been unregistered.
8. Verify that resources have been cleaned up.
9. Restart the Provider.
10. Verify that the service is restored.

Other integration tests:

- Agent Runtime + Model Gateway.
- Tool Runtime + MCP.
- Memory Core + PostgreSQL Backend.
- Execution Core + Local Backend.
- Runtime Shutdown + Dependency-aware Cleanup.

## 27.3 Failure Injection Tests

The following must be covered:

- Failure during the initialization stage.
- Failure during the startup stage.
- Timeout during the stop stage.
- Failure of a dependent plugin.
- Failure of a Service Provider.
- Interrupted plugin upgrade.
- Failure of a cleanup action.
- Recovery of plugin instances after a Runtime crash.
- Repeated startup of the same plugin.
- Concurrent Start/Stop.

---

# 28. Acceptance Criteria

Completion of the RFC-0004 implementation must satisfy the following:

1. Plugins can be described through a Manifest.
2. Built-in and local plugins can be discovered.
3. Plugin code can be loaded through ASDF.
4. The Plugin Dependency Graph can be resolved independently.
5. Version conflicts and circular dependencies can be detected.
6. Plugins can be initialized and started in topological order.
7. Plugins can be stopped in reverse order.
8. Plugins can register services with the Service Registry.
9. Business modules can discover and use services through abstract interfaces.
10. Each plugin has an independent Plugin Scope.
11. A plugin's Effects are automatically cleaned up when it stops.
12. Plugin cleanup is idempotent.
13. A plugin failure does not cause the entire Runtime to crash by default.
14. Plugin configuration supports Schema Validation.
15. Secrets are not written into the Manifest in plaintext.
16. Plugin Capabilities are authorized by the Runtime.
17. Plugins can be stopped, uninstalled, and restarted.
18. Basic upgrades and rollbacks can be performed.
19. Plugin lifecycle events can be observed through the Event Bus.
20. Plugin instances and lifecycle states can be persisted.
21. Plugin management operations are thread-safe.
22. Provider plugins do not depend on a concrete Agent Runtime implementation.
23. Untrusted code is not mistakenly treated as having in-process security isolation.

---

# 29. Implementation Roadmap

Implementing the complete plugin marketplace, signing system, remote installation, and dynamic upgrades all at once is not recommended.

A four-phase approach is recommended.

## Phase 1: Core Plugin Lifecycle

Goal: Establish a minimal, runnable plugin system.

Implement:

- Plugin Manifest.
- Plugin Definition.
- Plugin Instance.
- Plugin Manager.
- Plugin Lifecycle.
- Plugin Scope.
- Plugin Dependency.
- Service Registry.
- ASDF Integration.
- Lifecycle Events.

Acceptance:

A plugin can be installed, initialized, started, stopped, and destroyed.

## Phase 2: Core Subsystem Plugins

Goal: Unify core modules under the plugin architecture. Core modules remain
layered ASDF substrate wrapped by `:core/*` plugins; profiles select them
through `:plugin-bundles`/`:plugins` rows, and the bootstrap host boots the
tree. Memory core plugins are specified by RFC-0007.

Implement:

- Model Gateway Plugin (`:core/model-gateway`).
- Agent Runtime Plugins (`:core/agent-registry`, `:core/agent-loop`,
  `:core/agent-manager`).
- Tool Runtime Plugins (`:core/tool-registry`, `:core/tool-executor`).
- Memory Plugin (RFC-0007).
- Execution Backend Plugins (`:core/security-manager`,
  `:core/execution-service`, `:core/execution`, `:provider/execution-*`).
- Persistence Plugins (`:core/session`, `:core/persistence`,
  `:provider/persistence-*`, `:provider/content-*`, `:provider/attachment-*`).

Acceptance:

The system can start all core services through the bootstrap host and
service-driven plugin tree.

## Phase 3: Provider Ecosystem

Goal: Support multiple external Providers.

Implement:

- OpenAI Plugin.
- Anthropic Plugin.
- Ollama Plugin.
- PostgreSQL Memory Plugin.
- Local Execution Plugin.
- Docker Execution Plugin.
- MCP Plugin.

Acceptance:

Providers can be installed, switched, stopped, and replaced independently.

## Phase 4: Plugin Distribution

Goal: Form an extensible plugin ecosystem.

Implement:

- Plugin Registry.
- Git Installation.
- Signed Bundles.
- Plugin Upgrade.
- Rollback.
- Configuration Migration.
- Plugin Compatibility Validation.
- Plugin CLI.

Acceptance:

Plugins can be installed and managed through a unified distribution mechanism.

---

# 30. Design Decisions

This RFC finalizes the following architecture decisions:

| Decision | Choice |
|---|---|
| Plugin Runtime | CLOS |
| Code Loading | ASDF |
| Plugin Metadata | Safe S-expression `plugin.sexp` descriptor; built-in core descriptors use the same shape |
| Plugin Lifecycle | Explicit Lifecycle |
| Dependency Management | Dedicated Dependency Resolver |
| Dependency Ordering | Topological Sort |
| Service Discovery | Service Registry |
| Resource Ownership | Plugin Scope |
| Cleanup | Reverse-order Effects |
| Configuration | Schema-based |
| Secret Management | Secret References |
| Persistence | PostgreSQL |
| Event Delivery | RFC-0001 Event Bus |
| Security | Capability-based Authorization |
| Initial Deployment | In-process Modular Monolith implementation with All-Plugin Runtime composition |
| External Isolation | Process / Container Backend |
| Plugin Upgrade | Stop-and-Replace |
| Plugin Distribution | Local + Git |

## 31. Relationship to Other RFCs

```text
RFC-0001 Runtime Architecture
          |
          v
RFC-0004 Plugin Packaging & Lifecycle
          |
          +-------------------------------+
          |               |               |
          v               v               v
RFC-0002              RFC-0003        Tool Runtime
Model Gateway         Agent Runtime    Protocol
          |               |               |
          +---------------+---------------+
                          |
             +------------+------------+
             |            |            |
             v            v            v
          RFC-0006      RFC-0007      RFC-0009
          Execution     Memory        Persistence
          Backend       System        & Recovery
```

RFC-0004 is the system extension infrastructure and does not own the core protocols of other business modules.

Other RFCs define their own business interfaces, and RFC-0004 is responsible for turning those interfaces into manageable Plugin Services.

## 32. Final Architectural Principle

The AILisp Harness plugin system must not degenerate into a simple dynamic code loader.

It should become the unified component management mechanism for the entire system:

- ASDF manages code.
- Plugin Manager manages component lifecycles.
- Plugin Resolver manages dependencies.
- Service Registry manages capability discovery.
- Plugin Scope manages resource ownership.
- Runtime Security Manager manages permissions.
- Event Bus manages lifecycle events.
- PostgreSQL manages persistent state.

**Final Goal: Any core subsystem or external extension that implements a stable Service Contract can be installed, composed, replaced, started, stopped, and upgraded as an independent plugin without changing the core code of Agent Runtime or other business modules.**