# RFC-0016: Lisp Image Lifecycle, Live Programming and Development Environment

- **RFC:** 0016
- **Title:** Lisp Image Lifecycle, Live Programming and Development Environment
- **Status:** Draft
- **Version:** 0.1.0
- **Created:** 2026-12-22
- **Target Implementation:** Common Lisp / SBCL / CLOS
- **Architecture:** Modular Monolith implementation layers with All-Plugin Runtime composition
- **Dependencies:** RFC-0001, RFC-0002, RFC-0003, RFC-0004, RFC-0005, RFC-0008, RFC-0009, RFC-0012, RFC-0014, RFC-0015

---

## 1. Abstract

This document defines the long-running Lisp Image lifecycle, Live Programming, REPL, dynamic code loading, hot updates, Runtime state migration, and development environment of AILisp Harness.

A major advantage of Common Lisp is that programs can be inspected, modified, extended, and recompiled while running. CLOS, Generic Functions, Conditions/Restarts, Macros, the Package System, ASDF, and SBCL Image provide the foundation for building dynamic software systems.

AILisp Harness will fully leverage these capabilities so that it is not merely an Agent Framework implemented in Common Lisp, but a dynamic Agent Operating Environment that can be developed, extended, debugged, updated, and managed through Common Lisp itself.

However, dynamic capabilities must be constrained by explicit lifecycle, dependency, security boundary, and state migration rules.

This RFC defines:

1. The creation, startup, operation, update, shutdown, and recovery of a Lisp Image.
2. The separation of Runtime and Lisp Image lifecycles.
3. REPL First-Class Development Environment.
4. Dynamic loading and unloading of ASDF Systems and Packages.
5. Hot updates to CLOS, Generic Functions, and Methods.
6. Live Programming of Agent Definitions, Tools, Workflows, and Policies.
7. Runtime State Migration.
8. Plugin Hot Reload.
9. Lifecycle management of Threads, Resources, Connections, and Background Tasks.
10. The three runtime modes: Development, Staging, and Production.
11. Code Provenance, Versioning, and Rollback.
12. Secure remote REPL and management control interfaces.
13. Integration of Crash Recovery with RFC-0015.

Core principle:

> A Lisp Image is a dynamic computing environment, a Runtime is a manageable service instance, PostgreSQL is the persistent source of truth, a Definition Snapshot is the basis for execution versions, and the REPL is a controlled system programming interface.

---

## 2. Goals

### 2.1 Goals

The system MUST support:

- Long-running SBCL Lisp Images.
- Independent lifecycles for Images and Runtimes.
- Interactive development and management via the REPL.
- Dynamic loading of ASDF Systems.
- Package and Symbol management.
- Dynamic extension of CLOS Classes and Generic Functions.
- Method Addition, Replacement, and Removal.
- Dynamic loading and controlled unloading of Plugins.
- Immediate creation, validation, and activation of Agent Definitions.
- Dynamic programming of Workflow, Tool, Policy, and Memory DSLs.
- Controlled Runtime Hot Updates.
- Runtime State Migration.
- Update Failure Detection.
- Rollback and Recovery.
- Lifecycle management of Background Threads, Connections, Timers, and Resources.
- Security isolation between development and production environments.
- Audit, traceability, and version management for update operations.

### 2.2 Non-Goals

This RFC is not responsible for:

- Redefining the Agent DSL (RFC-0014).
- Redefining Definition Snapshots (RFC-0015).
- Redefining Plugin Manifests and Plugin Lifecycle (RFC-0008).
- Redefining the Agent Run State Machine (RFC-0009).
- Redefining the Execution Sandbox (RFC-0012).
- Providing a secure sandbox for arbitrary Common Lisp code.
- Guaranteeing lossless hot updates for arbitrary CLOS Class changes.
- Guaranteeing that arbitrary running threads can be safely migrated.
- Guaranteeing that SBCL Images can be ported across CPU architectures or arbitrary SBCL versions.

---

## 3. Design Principles

### 3.1 Lisp Image Is Not Runtime

The following must be distinguished:

- Lisp Image
- Runtime Instance
- Runtime Context
- Agent Instance
- Agent Run
- Plugin Instance
- Development Session

A single Lisp Image can host multiple Runtime Contexts and can continue running REPL, testing, and maintenance tasks after a Runtime stops.

A Runtime Context can also be recreated after a Lisp Image restarts.

```text
                 Lisp Image
                      |
         +------------+------------+
         |            |            |
      Runtime A   Runtime B    REPL Session
         |            |
      Agents       Agents
         |
     PostgreSQL
```

A Lisp Image must not be the sole container of business state.

### 3.2 Live Programming Is Not Unrestricted Mutation

Live Programming allows developers to modify the system dynamically, but production environments must adhere to:

- Explicit Authorization.
- Definition Validation.
- Dependency Validation.
- Compatibility Validation.
- Controlled Activation.
- Version Tracking.
- Audit Logging.
- Rollback Strategy.

### 3.3 Code and Data Separation

The system must distinguish:

| Category | Examples |
|---|---|
| Source Code | `.lisp` files |
| Compiled Code | FASL |
| Definition Data | Agent / Tool / Workflow DSL |
| Runtime State | Agent Run / Task |
| Persistent State | PostgreSQL Records |
| Image State | Loaded Packages / Classes / Methods |
| External Resources | Processes / Files / Connections |

Not everything can be treated uniformly as a Lisp expression that can be directly `EVAL`ed.

### 3.4 Explicit Lifecycle

All resources that can exist for a long time must have an explicit lifecycle:

- Create
- Initialize
- Activate
- Suspend
- Update
- Deactivate
- Dispose

Do not rely on implicit cleanup when the Lisp Image exits.

---

## 4. Core Architecture

Under the All-Plugin Architecture (RFC-0008), the Lisp Image hosts the
capability-free bootstrap host and kernel, which resolve a profile plugin tree.
Agent, workflow, scheduler, observability, persistence, and resource-management
capabilities are provided by built-in core plugins behind kernel service
contracts; web/admin/REPL interfaces are host-launched modes. No component in
the runtime-management layer directly constructs replaceable capabilities;
capabilities are resolved through kernel service contracts.

### 4.1 Architecture Layers

```text
+---------------------------------------------------+
|               Development Interface               |
|                                                   |
| REPL | CLI | Web Console | Remote Admin Interface |
+---------------------------------------------------+
                        |
+---------------------------------------------------+
|              Live Programming Layer               |
|                                                   |
| Source Manager | Loader | Compiler | Evaluator    |
| Definition DSL | Code Registry | Update Manager   |
+---------------------------------------------------+
                        |
+---------------------------------------------------+
|      Bootstrap Host + Kernel + Service Contracts  |
|                                                   |
| Profile/bundle/patch composition | Plugin Manager |
| Runtime Context | Service Registry | Scopes       |
+---------------------------------------------------+
                        |
+---------------------------------------------------+
|          Built-in Core Plugin Tree + Extensions   |
|                                                   |
| Agent | Workflow | Scheduler | Resources          |
| Persistence | Observability | Control | Providers |
+---------------------------------------------------+
                        |
+---------------------------------------------------+
|                Language Runtime                   |
|                                                   |
| SBCL | CLOS | Generic Functions | Packages         |
| Conditions/Restarts | Threads | ASDF               |
+---------------------------------------------------+
                        |
+---------------------------------------------------+
|                Persistence Layer                  |
|                                                   |
| PostgreSQL | Event Log | Checkpoints | Snapshots   |
+---------------------------------------------------+
```

### 4.2 Major Components

| Component | Responsibility | All-Plugin Role |
|---|---|---|
| Image Manager | Lisp Image Lifecycle | Host/image runtime component |
| Runtime Manager | Runtime Context Lifecycle | Host composition and kernel lifecycle |
| Development Manager | REPL and Development Sessions | Host-launched mode |
| Code Loader | ASDF System and Source Loading | Non-plugin infrastructure (ASDF) |
| Compiler Service | Compilation and FASL Management | Non-plugin infrastructure |
| Package Manager | Package and Symbol Management | Non-plugin infrastructure |
| Live Update Manager | Runtime Hot Update | Coordinates plugin-tree replacement and image updates |
| Class Migration Manager | CLOS Class Evolution | Non-plugin implementation support |
| Plugin Manager | Plugin Lifecycle | Kernel plugin runtime, host-owned |
| Resource Manager | Thread and Resource Cleanup | Kernel scopes/effects plus core plugin services |
| State Migration Manager | Runtime State Migration | Persistence/recovery core plugin service |
| Compatibility Manager | Version Compatibility | Kernel/plugin contract validation |
| Audit Manager | Change History and Provenance | Observability/security core plugin service |

---

## 5. Lisp Image Lifecycle

### 5.1 Image Lifecycle

Define the Image lifecycle:

```text
CREATED
   |
BOOTSTRAPPING
   |
INITIALIZING
   |
READY
   |
RUNNING
   |
MAINTENANCE
   |
SHUTTING_DOWN
   |
STOPPED
```

Exceptional states:

- `BOOTSTRAP_FAILED`
- `INITIALIZATION_FAILED`
- `UPDATE_FAILED`
- `SHUTDOWN_FAILED`

The Image Manager is responsible for:

- Bootstrap.
- ASDF Initialization.
- Package Initialization.
- Runtime Initialization.
- Resource Registration.
- Health Checks.
- Graceful Shutdown.

### 5.2 Image Manager

```lisp
(defclass image-manager ()
  ((image-id
    :initarg :image-id
    :reader image-id)
   (image-version
    :initarg :image-version
    :accessor image-version)
   (runtime-version
    :initarg :runtime-version
    :accessor image-runtime-version)
   (status
    :initarg :status
    :accessor image-status)
   (runtime-manager
    :initarg :runtime-manager
    :reader image-runtime-manager)
   (resource-manager
    :initarg :resource-manager
    :reader image-resource-manager)
   (started-at
    :initarg :started-at
    :accessor image-started-at)))
```

### 5.3 Image Lifecycle API

```lisp
(defgeneric bootstrap-image (manager))

(defgeneric initialize-image (manager))

(defgeneric start-image (manager))

(defgeneric image-health (manager))

(defgeneric enter-maintenance-mode (manager))

(defgeneric leave-maintenance-mode (manager))

(defgeneric shutdown-image (manager))

(defgeneric image-status (manager))
```

### 5.4 Image Bootstrap

Startup flow:

```text
SBCL Process Starts
       |
Load Bootstrap Image
       |
Initialize ASDF / kernel / platform / foundation
       |
Resolve layered profile/bundles/patches
       |
Create kernel/context/plugin catalog
       |
Boot/start plugin tree (core plugins provide persistence,
security, scheduler, agent, workflow, resource, observability,
control, and recovery services)
       |
Resolve host services
       |
Connect PostgreSQL via persistence service
       |
Verify Schema Compatibility
       |
Run RFC-0015 Recovery
       |
Start Scheduler and Event Consumers
       |
Mark Image READY
```

Bootstrap must remain as deterministic as possible. Profile resolution and
plugin-tree activation are owned by the bootstrap host; capabilities are
resolved through kernel service contracts.

External business operations must not be executed automatically while loading base Packages.

### 5.5 Image Identity

Generate a new Image Instance ID each time the SBCL Process starts.

The following must be distinguished:

- `image-id`: The current Image Instance ID.
- `image-build-id`: The build version.
- `runtime-id`: The logical Runtime ID.
- `runtime-epoch`: The Runtime startup Epoch.
- `process-id`: The operating system process ID.

Restarting an Image does not mean that the Runtime's business identity changes.

---

## 6. Runtime Context Lifecycle

### 6.1 Runtime and Image Separation

Runtime Context is defined by RFC-0001.

This RFC adds:

- A Runtime Context can be stopped and recreated.
- A Runtime Context can be updated within the same Image.
- A Runtime Context does not depend on a fixed Image Instance.
- Runtime State is persisted by RFC-0015.
- Runtime Resources are managed by the Resource Manager.

### 6.2 Runtime Manager

```lisp
(defclass runtime-manager ()
  ((runtimes
    :initform (make-hash-table :test 'equal)
    :reader runtime-manager-runtimes)
   (image-manager
    :initarg :image-manager
    :reader runtime-manager-image-manager)))
```

API:

```lisp
(defgeneric create-runtime (manager config))

(defgeneric initialize-runtime (manager runtime))

(defgeneric start-runtime (manager runtime))

(defgeneric stop-runtime (manager runtime))

(defgeneric dispose-runtime (manager runtime))

(defgeneric restart-runtime (manager runtime))

(defgeneric find-runtime (manager runtime-id))

(defgeneric list-runtimes (manager))
```

Runtime-manager supervision is a future deployment/operations abstraction.
Current runtime lifecycle uses the bootstrap host, `kernel-start`/`kernel-stop`,
and `runtime-close`, with `:host/runtime` resolved through host services.

### 6.3 Runtime Shutdown

Runtime Shutdown must not directly shut down the entire Lisp Image.

When a Runtime shuts down:

1. Stop accepting new tasks.
2. Stop scheduling new tasks.
3. Stop or suspend Agent Runs.
4. Save necessary Checkpoints.
5. Stop Event Consumers.
6. Stop Plugins.
7. Clean up Runtime Resources.
8. Release the Runtime Lease.
9. Mark the Runtime as STOPPED.

The REPL and other Runtimes can continue running.

---

## 7. REPL as First-Class Interface

### 7.1 REPL Philosophy

The REPL is a first-class development and management interface for AILisp Harness.

It is used not only to evaluate Lisp expressions, but should also support:

- Runtime Inspection.
- Agent Inspection.
- Tool Inspection.
- Workflow Inspection.
- Definition Modification.
- Plugin Management.
- Live Update.
- Event Inspection.
- Memory Inspection.
- Recovery Operations.
- Debugging.
- Performance Profiling.

### 7.2 Development Session

Definition:

```lisp
(defclass development-session ()
  ((id
    :initarg :id
    :reader development-session-id)
   (principal
    :initarg :principal
    :reader development-session-principal)
   (mode
    :initarg :mode
    :reader development-session-mode)
   (runtime-id
    :initarg :runtime-id
    :accessor development-session-runtime-id)
   (package
    :initarg :package
    :accessor development-session-package)
   (permissions
    :initarg :permissions
    :reader development-session-permissions)
   (created-at
    :initarg :created-at
    :reader development-session-created-at)))
```

Session Mode:

- `:development`
- `:staging`
- `:production-admin`
- `:read-only`

### 7.3 REPL Package Isolation

It is recommended to provide a separate development Package:

```lisp
(defpackage #:ailisp-harness-user
  (:use #:cl)
  (:import-from #:ailisp-harness
                #:find-runtime
                #:list-runtimes
                #:run-agent
                #:find-definition
                #:activate-definition))
```

Different Development Sessions can use independent Package Namespaces.

However, Package isolation does not constitute security isolation.

When different Sessions share the same Lisp Image, they may still access global functions, Special Variables, and shared objects.

Therefore:

- Development Mode may allow broad Lisp operations.
- Production Admin Mode should operate through controlled APIs.
- Untrusted user code must execute in an external isolated environment per RFC-0012.

### 7.4 REPL Commands

It is recommended to provide a unified command layer:

```lisp
(image-status)

(runtime-list)

(runtime-status "default")

(agent-list :runtime "default")

(agent-inspect agent-id)

(run-inspect run-id)

(task-list :status :running)

(plugin-list)

(plugin-inspect plugin-name)

(definition-list :kind :agent)

(definition-inspect 'research-agent)

(event-tail :run-id run-id :limit 50)

(checkpoint-list :run-id run-id)

(recovery-status)

(memory-search "query")
```

These commands are ordinary Common Lisp functions or Macros and do not require creating a proprietary Shell language.

### 7.5 REPL Evaluation Context

It is recommended:

```lisp
(defvar *development-session* nil)

(defmacro with-development-session
    ((session) &body body)
  `(let ((*development-session* ,session))
     ,@body))
```

Cross-thread operations, asynchronous Tasks, and Agent Execution must not rely on automatic propagation of `*development-session*`.

Session Context must be passed explicitly or use controlled Context Propagation.

---

## 8. Code Loading and Compilation

### 8.1 Source of Truth

Code sources should be divided into:

1. Git Repository.
2. Installed Plugin Source.
3. Runtime Definition Store.
4. Development Workspace.

Code sources in production environments must have explicit versions and Hashes.

Automatically loading an unreviewed working directory into a production Image is prohibited.

### 8.2 ASDF Integration

ASDF is the primary System Loader.

Recommended:

```text
ailisp-harness.asd
ailisp-harness-core.asd
ailisp-harness-runtime.asd
ailisp-harness-agents.asd
ailisp-harness-tools.asd
ailisp-harness-memory.asd
ailisp-harness-dsl.asd
ailisp-harness-persistence.asd
ailisp-harness-development.asd
```

Manage the following through ASDF:

- System Dependency.
- Component Ordering.
- Source Compilation.
- FASL Loading.
- System Version.

### 8.3 Code Loader

```lisp
(defclass code-loader ()
  ((source-registry
    :initarg :source-registry
    :reader code-loader-source-registry)
   (system-registry
    :initarg :system-registry
    :reader code-loader-system-registry)
   (compatibility-manager
    :initarg :compatibility-manager
    :reader code-loader-compatibility-manager)))
```

API:

```lisp
(defgeneric resolve-code-source (loader source))

(defgeneric validate-code-source (loader source))

(defgeneric compile-code-source (loader source))

(defgeneric load-code-source (loader source))

(defgeneric unload-code-source (loader source))

(defgeneric code-source-status (loader source))
```

### 8.4 Compile and Load Pipeline

```text
Resolve Source
      |
Verify Provenance
      |
Verify Hash
      |
Validate Dependencies
      |
Compile
      |
Run Static Checks
      |
Load Into Staging Namespace
      |
Run Tests
      |
Check Compatibility
      |
Activate
```

Development mode may simplify the flow, but production mode must retain provenance verification, compatibility checks, and activation authorization.

### 8.5 FASL Management

FASLs are implementation-dependent compilation artifacts.

The following must be considered:

- SBCL Version.
- CPU Architecture.
- Operating System.
- External Library ABI.
- Compiler Features.
- Source Hash.
- Build Configuration.

The FASL Cache Key must contain at least:

```text
System Name
System Version
Source Hash
SBCL Version
Architecture
Operating System
Build Features
```

Do not assume that FASLs are compatible across different SBCL versions or CPU architectures.

### 8.6 Loading Side Effects

Loading code may change:

- Package.
- Symbol.
- Function Definition.
- Method Combination.
- Class Definition.
- Global Variables.
- Compiler Macro.
- Reader Macro.
- Hooks.

Therefore, loading in production environments must use a controlled procedure.

Do not treat `LOAD` or `COMPILE-FILE` itself as a transactional update.

If an error occurs during loading, Update Failure Handling must be entered.

---

## 9. Package and Symbol Management

### 9.1 Package Namespace

Recommended Package naming:

```text
ailisp-harness
ailisp-harness.core
ailisp-harness.runtime
ailisp-harness.agents
ailisp-harness.tools
ailisp-harness.memory
ailisp-harness.persistence
ailisp-harness.execution
ailisp-harness.dsl
ailisp-harness.development

ailisp-harness.plugins.<plugin-name>
ailisp-harness.user.<session-id>
```

### 9.2 Package Ownership

Each Plugin and Module should declare Package Ownership.

Plugins must not arbitrarily modify the Internal Symbols of other Modules.

External APIs should be exposed through explicitly exported Symbols.

### 9.3 Symbol Lifecycle

Symbols must explicitly specify:

- Owner Package.
- Public/Internal.
- Definition Version.
- Source Location.
- Load Version.
- Deprecation Status.

Deleting and recreating Packages must not be used as a regular hot update method.

In particular, when other Packages, Classes, or Closures already reference these Symbols, directly deleting a Package may cause a state that is difficult to recover from.

### 9.4 Naming Conflicts

Definition DSLs should use explicit Package Namespaces.

Recommended:

```lisp
(ailisp-harness.dsl:define-agent ...)
(ailisp-harness.dsl:define-tool ...)
(ailisp-harness.dsl:define-workflow ...)
```

Different Plugins must not use unqualified public Macro names.

---

## 10. CLOS and Generic Function Hot Update

### 10.1 CLOS Dynamic Capability

Common Lisp supports runtime modification of:

- Class Definition.
- Generic Function.
- Method.
- Method Combination.
- Slot Definition.

However, these operations do not mean the entire application can automatically migrate seamlessly.

In particular, Class Redefinition involves Slot Migration for existing Instances.

### 10.2 Class Evolution

Recommended Class Migration Pipeline:

```text
New Class Definition
       |
Compatibility Check
       |
Migration Plan
       |
Test Existing Instances
       |
Enter Update Boundary
       |
Redefine Class
       |
Migrate Instances
       |
Validate New Instances
       |
Activate New Version
```

For standard CLOS Class Redefinition, `update-instance-for-redefined-class` can be used for instance migration.

However, note the following:

- Slot Removal.
- Slot Renaming.
- Slot Type Changes.
- Initform Changes.
- Shared Slot Changes.
- Class Precedence Changes.

These changes may affect existing objects.

### 10.3 Class Migration API

```lisp
(defgeneric inspect-class-change
    (old-definition new-definition))

(defgeneric plan-class-migration
    (old-class new-class))

(defgeneric validate-class-migration
    (migration-plan))

(defgeneric migrate-class-instances
    (migration-plan))

(defgeneric verify-class-migration
    (migration-plan))
```

The migration plan must describe:

- Added Slots.
- Removed Slots.
- Renamed Slots.
- Changed Slot Types.
- Default Values.
- Data Conversion.
- Rollback Strategy.

### 10.4 Generic Function Updates

Generic Function updates can be accomplished through Method Addition, Removal, and Redefinition.

However, the following must be managed:

- Method Owner.
- Method Source.
- Method Version.
- Method Qualifiers.
- Method Combination.
- Load Order.
- Dependencies.

`REMOVE-METHOD` must not be used as a generic solution for uninstalling arbitrary Plugins.

Before unloading a Method, it must be verified that no other Module depends on its behavior.

### 10.5 Extension Points

The core system prioritizes Generic Functions:

```lisp
(defgeneric initialize-agent (agent))

(defgeneric build-context (agent run))

(defgeneric execute-agent-step (agent step))

(defgeneric validate-tool-input (tool input))

(defgeneric invoke-tool (tool input context))

(defgeneric evaluate-policy (policy request))

(defgeneric remember (memory-store item))

(defgeneric recall (memory-store query))
```

Plugins extend behavior by adding Methods.

Security-critical logic must not depend on Method execution order.

The Security Manager in RFC-0012 must enforce independently.

### 10.6 MOP Policy

MOP can be used for:

- Runtime Introspection.
- Definition Inspection.
- Class Metadata.
- Dynamic Schema.
- Development Tools.

The initial version prioritizes standard CLOS.

SBCL MOP extensions should be encapsulated in a Compatibility Layer.

Core business protocols must not depend on unencapsulated SBCL-internal MOP implementation details.

---

## 11. Live Programming

### 11.1 Live Programming Model

Live Programming is divided into three levels:

| Level | Scope | Examples |
|---|---|---|
| L1 | Data-level | Agent / Tool / Workflow Definition |
| L2 | Behavior-level | CLOS Method / Plugin Implementation |
| L3 | Runtime-level | Runtime Configuration / Scheduler / Service |

L1 is most suitable for routine dynamic modifications.

L2 requires Code Validation and controlled loading.

L3 requires the Runtime Update Protocol.

### 11.2 Definition Live Update

Dynamic modification of Definitions follows RFC-0014.

```text
Create Definition
       |
Expand DSL
       |
Validate Definition
       |
Resolve Dependencies
       |
Compile / Normalize
       |
Create Snapshot
       |
Activate Definition
       |
New Runs Use New Version
```

Existing Agent Runs do not automatically switch to a new Definition Snapshot.

### 11.3 Code Live Update

Code updates use an independent Update Manager.

```lisp
(defclass live-update-manager ()
  ((code-loader
    :initarg :code-loader
    :reader update-code-loader)
   (runtime-manager
    :initarg :runtime-manager
    :reader update-runtime-manager)
   (resource-manager
    :initarg :resource-manager
    :reader update-resource-manager)
   (compatibility-manager
    :initarg :compatibility-manager
    :reader update-compatibility-manager)))
```

### 11.4 Update Object

```lisp
(defclass live-update ()
  ((id :initarg :id :reader update-id)
   (source-version :initarg :source-version
                   :reader update-source-version)
   (target-version :initarg :target-version
                   :reader update-target-version)
   (status :initarg :status :accessor update-status)
   (change-set :initarg :change-set
               :reader update-change-set)
   (migration-plan :initarg :migration-plan
                   :reader update-migration-plan)
   (created-at :initarg :created-at
               :reader update-created-at)))
```

### 11.5 Update Lifecycle

```text
CREATED
   |
VALIDATING
   |
PREPARING
   |
TESTING
   |
WAITING_FOR_APPROVAL
   |
QUIESCING
   |
APPLYING
   |
MIGRATING
   |
VERIFYING
   |
ACTIVATING
   |
COMPLETED
```

Exceptional states:

- `REJECTED`
- `FAILED`
- `ROLLING_BACK`
- `ROLLED_BACK`
- `MANUAL_INTERVENTION_REQUIRED`

For development modes that do not require manual approval, `WAITING_FOR_APPROVAL` may be skipped.

Code and security policy updates in production environments should require explicit authorization.

### 11.6 Update API

```lisp
(defgeneric create-live-update (manager change-set))

(defgeneric validate-live-update (manager update))

(defgeneric prepare-live-update (manager update))

(defgeneric test-live-update (manager update))

(defgeneric approve-live-update (manager update approval))

(defgeneric apply-live-update (manager update))

(defgeneric verify-live-update (manager update))

(defgeneric rollback-live-update (manager update))

(defgeneric live-update-status (manager update))
```

### 11.7 Quiescence

For code updates that may affect active execution, a Quiescence Boundary should be established.

Allowed:

- Stop claiming new tasks.
- Wait for the current safety boundary.
- Save Checkpoints.
- Pause specific Workers.
- Migrate eligible Instances.

Not allowed:

- Arbitrarily terminating external side effects that are currently executing.
- Replacing a Class currently in use without inspection.
- Modifying related Repository implementations while a database transaction is executing.
- Assuming that a Closure running old code will automatically switch to the new implementation.

### 11.8 Atomic Activation

Code modifications within a Lisp Image are generally not database-style atomic transactions.

Therefore, Logical Activation is recommended:

1. Compile and validate the new implementation in a Staging Namespace.
2. Prepare the new Definition and resources.
3. Establish compatibility checks.
4. Pause the relevant entry points.
5. Update switchable Function Bindings or the Service Registry.
6. Activate the new version.
7. Restore service entry points.
8. Record an Activation Event.

For code updates that cannot be safely completed within the same Image, start a new Image and switch the Runtime instead of forcing in-place hot updates.

---

## 12. Runtime State Migration

### 12.1 Migration Categories

The following must be distinguished:

1. Database Schema Migration.
2. Definition Migration.
3. CLOS Instance Migration.
4. Runtime Configuration Migration.
5. Agent Run State Migration.
6. Plugin State Migration.

These migrations cannot be handled uniformly by a single generic Serializer.

### 12.2 Database Migration

Follows RFC-0015.

Schema Migration must be executed through versioned Migration files.

### 12.3 Definition Migration

Follows RFC-0014 and RFC-0015.

Definition Snapshots must retain historical versions.

### 12.4 Agent Run Migration

The persisted state of Agent Runs is managed by RFC-0015.

A new Runtime can read old Checkpoints, but must verify:

- Runtime Compatibility.
- Definition Snapshot.
- Message Schema.
- Tool Schema.
- Execution State.
- Memory Context.
- Security Context.

When incompatible, recovery should be paused rather than forcing conversion.

### 12.5 Plugin State Migration

Plugins must declare:

- State Schema Version.
- Migration Function.
- Backward Compatibility.
- Rollback Capability.
- External Resource Requirements.

Plugin Migration must not be executed implicitly during Plugin initialization.

### 12.6 Migration Interface

```lisp
(defclass state-migration ()
  ((migration-id :initarg :migration-id
                 :reader migration-id)
   (source-version :initarg :source-version
                   :reader migration-source-version)
   (target-version :initarg :target-version
                   :reader migration-target-version)
   (migration-kind :initarg :migration-kind
                   :reader migration-kind)
   (status :initarg :status
           :accessor migration-status)
   (metadata :initarg :metadata
             :reader migration-metadata)))
```

```lisp
(defgeneric plan-state-migration (migration))

(defgeneric validate-state-migration (migration))

(defgeneric apply-state-migration (migration))

(defgeneric verify-state-migration (migration))

(defgeneric rollback-state-migration (migration))
```

---

## 13. Resource Lifecycle Management

### 13.1 Resource Ownership

All long-lived resources must belong to an explicit Owner:

- Image.
- Runtime.
- Plugin.
- Agent.
- Task.
- Development Session.

Resources must be registered through a unified Resource Manager.

### 13.2 Managed Resources

This includes:

- Threads.
- Database Connections.
- Network Connections.
- File Handles.
- Timers.
- Background Workers.
- Event Consumers.
- Process Handles.
- Browser Sessions.
- Temporary Directories.

### 13.3 Resource Manager

```lisp
(defclass managed-resource ()
  ((id :initarg :id :reader resource-id)
   (owner-id :initarg :owner-id :reader resource-owner-id)
   (resource-type :initarg :resource-type
                  :reader resource-type)
   (status :initarg :status :accessor resource-status)
   (cleanup-function :initarg :cleanup-function
                     :reader resource-cleanup-function)))
```

API:

```lisp
(defgeneric register-resource (manager resource))

(defgeneric find-resource (manager resource-id))

(defgeneric list-resources (manager &key owner-id))

(defgeneric release-resource (manager resource-id))

(defgeneric cleanup-owner-resources (manager owner-id))

(defgeneric cleanup-all-resources (manager))
```

### 13.4 Cleanup Order

Resource cleanup should follow dependency relationships.

For example:

```text
Stop New Requests
      |
Stop Scheduler
      |
Stop Agent Workers
      |
Stop Event Consumers
      |
Stop Plugins
      |
Close Database Connections
      |
Release Runtime Lease
```

Cleanup must be idempotent.

If a Resource Cleanup fails, the error must be recorded and processing must continue for other independent resources.

### 13.5 Thread Management

Arbitrarily using `SB-THREAD:TERMINATE-THREAD` as a regular shutdown mechanism is not allowed.

Recommended:

- Cooperative Cancellation.
- Explicit Shutdown Channel.
- Bounded Join.
- Resource Cleanup.
- Failure Logging.

When a thread cannot exit normally, an explicit fault-handling procedure should be entered.

---

## 14. Plugin Hot Reload

### 14.1 Plugin Lifecycle Integration

Plugin lifecycle follows RFC-0008; hot update applies to plugin rows in the
effective profile-composed plugin tree through bootstrap-host/kernel
transactional replacement, not global registry mutation.

This RFC specifies its hot update flow:

```text
Discover New Version
       |
Resolve Dependencies
       |
Load New Code
       |
Initialize New Instance
       |
Validate Health
       |
Prepare State Migration
       |
Stop Old Instance
       |
Activate New Instance
       |
Verify
       |
Dispose Old Instance
```

### 14.2 Safe Reload

Use New Instance Replacement by default.

Do not assume that executing `ASDF:LOAD-SYSTEM` in the same Lisp Image can completely unload an old Plugin.

Old Methods, Packages, Global Variables, and Closures may still exist.

### 14.3 Plugin Compatibility

The following must be checked:

- Plugin API Version.
- Dependency Version.
- Definition Compatibility.
- Persistence Schema.
- Event Schema.
- Resource Ownership.
- Runtime Interface.

### 14.4 Plugin Rollback

If the new Plugin fails to initialize:

1. Stop the new instance.
2. Clean up the new instance's resources.
3. Retain the old instance and its kernel-owned scoped effects/service
   bindings.
4. Revert the active profile plugin-row composition through bootstrap host and
   kernel transactional replacement.
5. Record the failure event.

If the old instance can no longer be recovered, Manual Intervention should be entered.

---

## 15. Development, Staging and Production Modes

### 15.1 Development Mode

Allowed:

- Interactive REPL.
- Direct Evaluation.
- Live Definition Update.
- Live Method Update.
- Runtime Inspection.
- Debugging.
- Profiling.
- Test Execution.

Development environments should allow rapid iteration.

### 15.2 Staging Mode

Required:

- Git Version.
- Code Provenance.
- Automated Tests.
- Compatibility Validation.
- Definition Snapshot Validation.
- Migration Dry Run.
- Update Audit.

### 15.3 Production Mode

Prohibited by default:

- Unauthorized arbitrary `EVAL`.
- Unreviewed Source Loading.
- Unauthorized Package modification.
- Arbitrary modification of the Security Manager.
- Arbitrary modification of the Execution Policy.
- Uncontrolled Runtime Hot Updates.
- Unauditable Definition Activation.

Production environments may expose a read-only REPL and controlled management interfaces.

Code execution must follow the trust boundaries in RFC-0012.

### 15.4 Mode Configuration

```lisp
(define-runtime-mode production
  (:repl :restricted)
  (:direct-eval nil)
  (:source-load :approved-only)
  (:plugin-reload :controlled)
  (:definition-update :approved)
  (:security-policy-update :restricted)
  (:audit :required))
```

This DSL is an extension of RFC-0014.

---

## 16. Remote REPL and Management Interface

### 16.1 Remote REPL

A Remote REPL can be used to manage a Lisp Image remotely.

However, an unauthenticated TCP Listener should not be exposed directly to the public internet.

Recommended:

- SSH Tunnel.
- Private Network.
- mTLS.
- Authenticated Management Gateway.
- Role-based Authorization.

### 16.2 Management API

Expose controlled APIs:

```text
GET    /admin/image/status
GET    /admin/runtime
GET    /admin/runtime/{id}
GET    /admin/plugins
GET    /admin/definitions
GET    /admin/updates/{id}

POST   /admin/runtime/{id}/start
POST   /admin/runtime/{id}/stop
POST   /admin/updates
POST   /admin/updates/{id}/approve
POST   /admin/updates/{id}/rollback
POST   /admin/recovery/run
```

Management interfaces must not provide an arbitrary Lisp Source Evaluation Endpoint.

### 16.3 Authorization

Management operations must distinguish:

- Read-only Inspection.
- Runtime Management.
- Plugin Management.
- Definition Management.
- Code Deployment.
- Security Policy Management.
- Database Migration.

High-risk operations must undergo Policy Evaluation per RFC-0012.

---

## 17. Error Handling

Define Conditions:

```lisp
(define-condition image-error (error) ())

(define-condition image-bootstrap-failed (image-error) ())

(define-condition runtime-lifecycle-error (image-error) ())

(define-condition code-load-failed (image-error) ())

(define-condition code-source-invalid (image-error) ())

(define-condition package-conflict (image-error) ())

(define-condition class-migration-failed (image-error) ())

(define-condition live-update-failed (image-error) ())

(define-condition live-update-incompatible (image-error) ())

(define-condition plugin-reload-failed (image-error) ())

(define-condition resource-cleanup-failed (image-error) ())

(define-condition runtime-state-incompatible (image-error) ())

(define-condition development-session-denied (image-error) ())
```

Recommended Restarts:

- `retry-code-load`
- `abort-live-update`
- `rollback-live-update`
- `use-compatible-version`
- `defer-runtime-migration`
- `restart-runtime`
- `request-manual-intervention`

Conditions/Restarts must not become a means to bypass Authorization.

---

## 18. Persistence and Audit Integration

The lifecycle management data in this RFC must be persisted using RFC-0015.

The following data tables are recommended:

### 18.1 image_instances

```sql
CREATE TABLE image_instances (
    id UUID PRIMARY KEY,
    image_build_id TEXT NOT NULL,
    sbcl_version TEXT NOT NULL,
    architecture TEXT NOT NULL,
    operating_system TEXT NOT NULL,
    status TEXT NOT NULL,
    started_at TIMESTAMPTZ,
    stopped_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
```

### 18.2 code_versions

```sql
CREATE TABLE code_versions (
    id UUID PRIMARY KEY,
    module_name TEXT NOT NULL,
    version TEXT NOT NULL,
    source_hash TEXT NOT NULL,
    source_ref TEXT NOT NULL,
    build_id TEXT,
    compatibility_metadata JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE(module_name, version)
);
```

### 18.3 live_updates

```sql
CREATE TABLE live_updates (
    id UUID PRIMARY KEY,
    source_version TEXT NOT NULL,
    target_version TEXT NOT NULL,
    status TEXT NOT NULL,
    change_set JSONB NOT NULL,
    migration_plan JSONB,
    approved_by UUID,
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
```

### 18.4 resource_registry

```sql
CREATE TABLE resource_registry (
    id UUID PRIMARY KEY,
    owner_type TEXT NOT NULL,
    owner_id UUID NOT NULL,
    resource_type TEXT NOT NULL,
    status TEXT NOT NULL,
    metadata JSONB NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    released_at TIMESTAMPTZ
);
```

The Resource Registry records only resources that require auditing or recovery; it does not mean that all operating system resources can be recovered after an Image restart.

### 18.5 Lifecycle Events

Recommended events:

- `image.started`
- `image.ready`
- `image.maintenance_started`
- `image.shutdown_started`
- `image.stopped`
- `runtime.created`
- `runtime.started`
- `runtime.stopped`
- `code.loaded`
- `code.activated`
- `class.migrated`
- `plugin.reloaded`
- `live_update.started`
- `live_update.completed`
- `live_update.failed`
- `live_update.rolled_back`
- `resource.registered`
- `resource.released`

These events are managed through the Event Log and Transactional Outbox of RFC-0015.

---

## 19. Observability

Recommended:

### Metrics

- `image_uptime_seconds`
- `image_restart_total`
- `image_bootstrap_duration_seconds`
- `runtime_active_count`
- `runtime_restart_total`
- `repl_session_active_count`
- `code_load_total`
- `code_load_failure_total`
- `live_update_total`
- `live_update_failure_total`
- `live_update_rollback_total`
- `class_migration_total`
- `plugin_reload_total`
- `resource_active_count`
- `resource_cleanup_failure_total`

### Diagnostics

The REPL should provide:

```lisp
(image-inspect)

(image-thread-list)

(image-resource-list)

(runtime-inspect runtime-id)

(runtime-resource-list runtime-id)

(code-version-list)

(package-inspect package-name)

(class-inspect class-name)

(generic-function-inspect generic-function)

(plugin-health-report)

(live-update-history)

(runtime-compatibility-report)
```

These operations should support permission checks and filter sensitive information in production environments.

---

## 20. ASDF System Layout

Recommended:

```text
ailisp-harness-development/
    package.lisp

    image/
        image-manager.lisp
        bootstrap.lisp
        lifecycle.lisp

    runtime/
        runtime-manager.lisp
        runtime-lifecycle.lisp

    repl/
        repl-session.lisp
        repl-commands.lisp
        development-package.lisp

    loading/
        code-loader.lisp
        source-registry.lisp
        compiler.lisp
        fasl-cache.lisp

    packages/
        package-manager.lisp
        symbol-registry.lisp

    clos/
        class-inspector.lisp
        class-migration.lisp
        method-registry.lisp

    updates/
        update-manager.lisp
        update-pipeline.lisp
        activation.lisp
        rollback.lisp

    resources/
        resource-manager.lisp
        thread-manager.lisp
        cleanup.lisp

    plugins/
        plugin-reloader.lisp

    migration/
        state-migration.lisp
        compatibility.lisp

    remote/
        management-api.lisp
        authorization.lisp

    observability/
        diagnostics.lisp
        metrics.lisp

    tests/
        image-tests.lisp
        repl-tests.lisp
        loading-tests.lisp
        class-migration-tests.lisp
        live-update-tests.lisp
        resource-tests.lisp
```

Recommended ASDF Systems:

```text
ailisp-harness-development
ailisp-harness-image
ailisp-harness-repl
ailisp-harness-code-loader
ailisp-harness-live-update
ailisp-harness-class-migration
ailisp-harness-resource-manager
ailisp-harness-remote-admin
ailisp-harness-development-tests
```

---

## 21. Testing Strategy

### 21.1 Image Lifecycle Tests

Verify:

- Image Bootstrap.
- Runtime Initialization.
- Graceful Shutdown.
- Runtime Stop Without Image Shutdown.
- Image Restart.
- Recovery Integration.

### 21.2 REPL Tests

Verify:

- Development Session Creation.
- Package Namespace.
- Runtime Inspection.
- Definition Creation.
- Permission Enforcement.
- Read-only Production REPL.

### 21.3 Code Loading Tests

Verify:

- ASDF Dependency Resolution.
- FASL Compatibility.
- Source Hash Verification.
- Package Conflict.
- Load Failure.
- Partial Loading Failure.

### 21.4 CLOS Migration Tests

Verify:

- Add Slot.
- Remove Slot.
- Rename Slot.
- Change Initform.
- Existing Instance Migration.
- Method Replacement.
- Method Removal.
- Migration Failure.

### 21.5 Live Update Tests

Verify:

- Definition Update.
- Code Update.
- Plugin Reload.
- Update Approval.
- Quiescence.
- Activation.
- Rollback.
- Concurrent Run Compatibility.

### 21.6 Crash Tests

The following must be simulated:

**Scenario A: Image Startup Failure**

```text
SBCL Starts
ASDF Loads
Database Initialization Fails
Image Bootstrap Aborts
```

Expected: The Image does not enter the READY state.

**Scenario B: Mid-Update Live Update Failure**

```text
Old Version Active
New Code Loaded
Migration Starts
Migration Fails
```

Expected: The system keeps the old version available or enters an explicit Manual Intervention state.

**Scenario C: Plugin Reload Failure**

Expected: The old Plugin remains available, or the system enters an explicit unavailable state; the update must not be incorrectly reported as successful.

**Scenario D: Image Restart**

Expected: The Runtime can be rebuilt through RFC-0015, and Agent Runs do not depend on in-memory objects from the old Image.

**Scenario E: Code Update Encountered by an Active Agent Run**

Expected: Existing Runs continue to use compatible existing execution semantics; new Runs use the new version.

**Scenario F: CLOS Class Migration Failure**

Expected: Incompatible Instances must not continue to be used silently, and migration failures must be auditable.

---

## 22. Implementation Roadmap

### Phase 1: Image and Runtime Lifecycle

Implementation:

- Image Manager.
- Runtime Manager.
- Bootstrap.
- Graceful Shutdown.
- Resource Manager.

Acceptance:

- Lisp Image and Runtime lifecycles are separated.
- Runtimes can be stopped and started independently.
- All critical resources have explicit Owners.

### Phase 2: REPL and Development Environment

Implementation:

- Development Session.
- REPL Commands.
- Package Namespace.
- Runtime Inspection.
- Read-only Production Management.

Acceptance:

- Runtimes can be managed through the REPL.
- No separate proprietary Lisp-specific command language needs to be designed.

### Phase 3: Code Loader

Implementation:

- ASDF Integration.
- Source Registry.
- FASL Cache.
- Source Hash.
- Compatibility Checks.

Acceptance:

- Systems can be loaded according to dependencies.
- Code provenance and versions are traceable.

### Phase 4: Definition Live Programming

Implementation:

- RFC-0014 DSL Integration.
- Definition Validation.
- Snapshot Creation.
- Runtime Activation.

Acceptance:

- Agents, Tools, Workflows, and Policies can be dynamically created and activated in the REPL.
- Running Agent Runs are not silently modified by a new Definition.

### Phase 5: CLOS and Plugin Hot Update

Implementation:

- Class Inspection.
- Method Registry.
- Class Migration.
- Plugin Reload.
- Resource Migration.

Acceptance:

- Compatible Classes and Plugins can be updated in a controlled manner.
- Migration failures can be identified and handled.

### Phase 6: Production Live Update

Implementation:

- Update Manager.
- Approval Workflow.
- Quiescence.
- Logical Activation.
- Rollback.
- Audit.

Acceptance:

- Production code updates have an auditable process.
- Update failures are not incorrectly reported as successes.
- Versions that cannot be safely updated in place can switch to a new Image.

---

## 23. Operational Deployment Model

The initial stage recommends using a single SBCL Image and PostgreSQL.

When core code or the SBCL runtime environment needs to be updated, gradually introducing Blue-Green Image Deployment is recommended.

### 23.1 Blue-Green Model

```text
              PostgreSQL
                   |
          +--------+--------+
          |                 |
      Blue Image        Green Image
      Old Version       New Version
          |                 |
      Runtime A         Runtime B
          |                 |
          +--------+--------+
                   |
             Traffic Switch
```

Update flow:

1. Build the new Image.
2. Start the Green Image in an isolated environment.
3. Check Schema Compatibility.
4. Boot the Bootstrap Host and profile-composed plugin tree.
5. Perform Health Checks.
6. Perform Recovery Compatibility Checks.
7. Verify resolved plugin composition, services, and capability contracts.
8. Stop Blue from accepting new tasks.
9. Complete or migrate tasks at the safety boundary.
10. Switch the task entry point.
11. Confirm that Green is running normally.
12. Retain Blue as a short-term fallback instance.
13. Shut down Blue.

### 23.2 Shared Runtime Ownership

Blue and Green must not own the same Runtime Lease simultaneously.

Switching must use the Runtime Lease and Epoch from RFC-0015.

Before Blue releases or loses its valid Lease, Green must not commit authoritative state changes for the same Runtime.

### 23.3 Database Migration Compatibility

Use Expand-and-Contract Migration:

1. Add compatible fields and tables.
2. Ensure both old and new Runtimes can use them.
3. Complete data migration.
4. Switch the Runtime.
5. Confirm that the old version no longer accesses them.
6. Finally, remove the old fields.

Do not directly execute a Schema Migration that would break the old Image before the new Image starts.

---

## 24. Acceptance Criteria

Completion of RFC-0016 implementation must satisfy:

1. Lisp Image and Runtime Context lifecycles are separated.
2. Runtimes can be stopped, started, and rebuilt independently.
3. Lisp Image startup has explicit stages and failure states.
4. The REPL is a formal development and management interface.
5. Development Sessions have independent identities and permissions.
6. ASDF Systems can be dynamically loaded through a controlled process.
7. Code Sources, FASLs, and Build Versions are traceable.
8. Packages and Symbols have explicit ownership constraints.
9. CLOS Class Migration has explicit compatibility checks.
10. Generic Function extensions have Method Ownership and Version Tracking.
11. Definition Live Updates follow RFC-0014 and RFC-0015.
12. Plugin Hot Reload follows RFC-0008.
13. Runtime State Migration follows RFC-0015.
14. The Resource Manager can manage threads, connections, and background tasks.
15. Production Mode does not allow unauthorized arbitrary code execution.
16. Live Update failures can be identified, audited, and handled.
17. Core versions unsuitable for in-place updates can adopt Blue-Green Image Deployment.
18. After an Image restart, Runtimes can be rebuilt from persisted data.
19. An old Image that has lost its Runtime Lease cannot continue committing authoritative state changes.
20. Critical operations have observability and audit records.

---

## 25. Final Design Decisions

This RFC establishes the following architectural decisions:

1. SBCL is the initial primary Lisp Runtime.
2. Lisp Image and Runtime Context are separated.
3. An Image can run for a long time but cannot serve as the persistent source of truth.
4. PostgreSQL and RFC-0015 are the authoritative source of runtime state.
5. The REPL is a first-class development and management interface.
6. ASDF is the primary System Loader for implementation substrate; runtime composition is the bootstrap host plus the service-driven All-Plugin tree.
7. Package Namespace is used for module organization and does not constitute a security boundary.
8. CLOS and Generic Functions define service contracts and extension protocols inside core/extension plugins; runtime extension uses the kernel plugin lifecycle.
9. MOP is initially an optional capability.
10. Definition Live Updates follow RFC-0014.
11. Definition Snapshots and Runtime Recovery follow RFC-0015.
12. Plugin Hot Reload follows RFC-0008.
13. CLOS Class Migration must have an explicit Migration Plan.
14. No commitment is made that arbitrary Lisp Code can be atomically hot-updated.
15. Production Code Updates must undergo authorization, validation, and auditing.
16. The Resource Manager is responsible for explicitly managing long-lived resources.
17. Runtime Updates should prioritize safety boundaries and Logical Activation.
18. When the core runtime environment is incompatible, prioritize Blue-Green Image Deployment.
19. Untrusted code can run only in the isolated execution environment defined by RFC-0012.

The final architecture is:

```text
                 Lisp Image
                      |
          Bootstrap Host + Kernel / Service Contracts
                      |
        +-------------+-------------+
        |                           |
   Core Plugin Tree            Extension Plugins
   (agent, workflow,           (providers, storage,
    scheduler, resources,       integrations, MCP/LSP,
    observability, control)     custom capabilities)
        |                           |
        +-------------+-------------+
                      |
              Live Update / Code Loader (ASDF)
                      |
             Compatibility Check
                      |
             Controlled Activation
                      |
             Runtime State Migration
                      |
                  PostgreSQL
                      |
                RFC-0015 Recovery
```

**Final Principle: Keep the Lisp Image dynamic, keep the Runtime manageable, keep persistent state independent, keep code updates auditable, and ensure that the system can re-establish a consistent runtime environment after any Image restart.**

---

## 26. Future RFCs

It is recommended to form the following in the next stage:

- **RFC-0017: Observability, Tracing, Evaluation and Agent Quality**: Unify Metrics, Tracing, Logging, Agent Evaluation, Replay-based Testing, Benchmarking, and quality assessment.
- **RFC-0018: Runtime Deployment, Operations and High Availability**: Define multi-Image deployment, Worker Pools, Blue-Green Deployment, database high availability, backup and recovery, and operations.
- **RFC-0019: AILisp Harness Developer Experience and Interactive Debugging**: Define in depth the REPL workflow, condition system debugging, Agent Trace, interactive debugger, Inspector, and visual development tools.