# RFC-0014: Agent DSL and Lisp-Native Programming Model

| Field | Value |
| --- | --- |
| RFC | 0014 |
| Title | Agent DSL and Lisp-Native Programming Model |
| Status | Draft |
| Implementation | Refactored |
| Category | DSL / Programming Model |
| Version | 0.1.0 |
| Depends On | RFC-0003, RFC-0004, RFC-0005, RFC-0006, RFC-0007, RFC-0008, RFC-0009, RFC-0012, RFC-0015, RFC-0023 |
| Related RFCs | RFC-0001, RFC-0010, RFC-0011, RFC-0013, RFC-0016, RFC-0019, RFC-0021, RFC-0022, RFC-0024, RFC-0025 |
| Target Runtime | Common Lisp / SBCL |
| Object Model | CLOS |
| Created | 2026-12-22 |
| Target | AILisp Harness |
| Macro System | Common Lisp Macros |
| Module System | ASDF |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition |

---

## 1. Abstract

This document defines the Agent DSL (Domain-Specific Language) and Lisp-Native Programming Model for AILisp Harness.

The goal is to use the native capabilities of Common Lisp to unify the core components of an Agent Harness into a single declarative, composable, extensible, compilable, and dynamically modifiable programming model.

The system must support:

1. Agent Definition DSL.
2. Tool Definition DSL.
3. Workflow Definition DSL.
4. Policy Definition DSL.
5. Plugin Definition DSL.
6. Memory Definition DSL.
7. Execution Profile DSL.
8. Model Provider Configuration DSL.
9. Multi-Agent Coordination DSL.
10. Profile and Plugin-Tree Composition DSL.
11. Macro expansion, compilation, registration, and runtime lifecycle management.
12. REPL-driven interactive development.
13. CLOS, MOP, and Generic Function extension mechanisms.
14. Conditions, Restarts, and composable error recovery mechanisms.
15. Definition validation/metadata consumed by RFC-0025 Live Programming and safe dynamic Definition update contracts.
16. Static validation, version management, and auditing for DSLs.

This RFC does not aim to reinvent a separate language on top of Common Lisp.

Instead, AILisp Harness should preserve Common Lisp's language features to the greatest extent possible:

- S-Expression.
- Homoiconicity.
- Macro System.
- CLOS.
- Generic Functions.
- Method Combination.
- MOP.
- Lexical Closures.
- Dynamic Binding.
- Conditions and Restarts.
- Packages.
- ASDF.
- REPL.
- Compile-Time Programming.

The DSL should be a natural extension of Common Lisp, not another syntax system existing in parallel with Common Lisp.

### 1.1 Core Philosophy

**The Harness Is a Lisp Program.**

Agents, Tools, Workflows, Policies, and Memory are all first-class objects in Lisp programs.

**Macros Define Structure, CLOS Defines Behavior.**

Macros are responsible for declaring and generating structure, while CLOS is responsible for the object model and runtime behavior.

**Generic Functions Define Extension Points.**

The system core exposes extension capabilities through Generic Functions rather than relying on many hard-coded conditional branches.

**The REPL Is a First-Class Development Interface.**

Developers should be able to create, inspect, modify, test, and reload Agents in the REPL.

**Dynamic Does Not Mean Uncontrolled.**

Dynamic modification must pass through validation, authorization, versioning, and lifecycle management.

**Code and Data Must Have Explicit Boundaries.**

DSL declaration data, executable code, and runtime state must be clearly distinguished.

---

## 2. Goals and Non-Goals

### 2.1 Goals

This RFC defines:

- Unified DSL design principles.
- The DSL Definition Object Model.
- The Macro Expansion Architecture.
- Agent, Tool, Workflow, Policy, and Memory DSLs.
- Plugin, Execution, and Multi-Agent DSLs.
- Compile-Time Validation.
- Runtime Registration.
- Definition Versioning.
- Live Programming.
- CLOS/MOP extension protocols.
- Conditions/Restarts integration.
- ASDF Package Organization.
- DSL Testing and security boundaries.

### 2.2 Non-Goals

This RFC is not responsible for:

- Redefining the Agent Runtime.
- Redefining the Tool Execution Protocol.
- Redefining the Model Gateway.
- Redefining the Plugin Lifecycle.
- Redefining the Memory Architecture.
- Implementing a complete Lisp IDE.
- Turning Common Lisp into a statically typed language.
- Requiring all users to use macro DSLs.
- Prohibiting developers from using CLOS and Generic Functions directly.
- Compiling all DSL declarations into immutable static code.

Users can still build Agents directly using Common Lisp APIs.

The DSL is an interface that improves expressiveness and development efficiency; it is not the system's only programming entry point.

---

## 3. Architectural Foundation

DSL definitions are compile-time syntax and definition objects over the
All-Plugin Architecture (RFC-0008): they describe agents, tools,
workflows, policies, plugins, and profiles, but runtime capabilities are still
composed as built-in core plugins or extension plugins in the service-driven
plugin tree booted by the bootstrap host. Definitions reference versioned
service contracts rather than hardwiring concrete capability modules.

### 3.1 Lisp-Native Architecture

The DSL Architecture consists of six core layers:

1. Language Layer.
2. Macro Expansion Layer.
3. Definition Model Layer.
4. Compilation and Validation Layer.
5. Runtime Registration Layer.
6. Runtime Execution Layer.

```text
              Common Lisp Source
                      |
                      v
               Lisp Macro DSL
                      |
                      v
               Macro Expansion
                      |
                      v
              Definition Objects
                      |
                      v
           Validation / Compilation
                      |
                      v
             Definition Registry
                      |
                      v
               Runtime Objects
                      |
        +-------------+-------------+
        |             |             |
      Agents         Tools       Workflows
        |             |             |
        +-------------+-------------+
                      |
               Runtime Services
                      |
     +----------------+----------------+
     |                |                |
   Models           Memory          Execution
     |                |                |
     +----------------+----------------+
                      |
                  PostgreSQL
```

### 3.2 Responsibilities

| Component | Responsibility |
|---|---|
| Common Lisp | Base language |
| Macro DSL | Declarative syntax |
| Macro Expander | Macro expansion |
| Definition Model | Unified definition objects |
| Validator | Static and structural validation |
| Compiler | Definition compilation |
| Registry | Definition registration and version management |
| CLOS Runtime | Runtime objects and behavior |
| Generic Functions | Extension protocols |
| Runtime Context | Runtime resources and services |
| REPL | Interactive development and debugging |

### 3.3 Fundamental Rule

The DSL must be expandable into ordinary Common Lisp code.

For example:

```lisp
(define-agent research-agent
  (:model :default)
  (:tools web-search read-file)
  (:memory :project))
```

After macro expansion, the result should be understandable, debuggable Common Lisp expressions.

It is forbidden to hide the entire DSL inside an opaque internal interpreter that cannot be inspected.

---

## 4. Core Design Principles

### 4.1 Syntax Should Be Declarative

The DSL should describe what a component is, rather than forcing the description of all low-level execution steps.

For example:

```lisp
(define-agent research-agent
  (:model :default)
  (:tools web-search read-file)
  (:memory :project))
```

This declares the Agent's model, tools, and memory scope.

The concrete Agent Loop is still implemented by RFC-0009.

### 4.2 Runtime Should Be Object-Oriented

Each DSL Definition should ultimately correspond to a Definition Object or Runtime Object.

For example:

```lisp
(class-of
  (find-agent-definition 'research-agent))
```

This should yield a definite CLOS Class.

### 4.3 Composition Over Inheritance

Prefer compositional definitions.

For example, an Agent is composed of the following components:

- Model Configuration.
- Tool Set.
- Memory Configuration.
- Policy.
- Context Builder.
- Workflow.
- Runtime Services.

Do not create large numbers of specialized subclasses for every Agent type.

Use CLOS inheritance and Method Combination only when object behavior actually needs to change.

### 4.4 Explicit Dependencies

Dependencies in the DSL must be declared explicitly against service contracts,
not concrete plugin IDs.

```lisp
(define-agent analyst
  (:requires
    (:service market-data)
    (:service memory-storage)
    (:model default-model)))
```

The bootstrap host and kernel service catalog resolve plugin/service
availability at boot. Plugin composition is selected by canonical RFC-0005
profile `:configuration`/`:bundles`/`:plugins` sections; agent definitions
reference capability contracts, not concrete plugin composition.

The DSL must not perform network requests or start external services during macro expansion.

### 4.5 Inspectability

All Definitions must be inspectable:

```lisp
(describe-definition 'research-agent)

(inspect-definition 'research-agent)

(show-definition-source 'research-agent)

(show-definition-expansion 'research-agent)
```

Developers should be able to trace the relationship between DSL declarations and runtime objects.

---

## 5. Definition Object Model

### 5.1 definition

The base class for all DSL definition objects.

```lisp
(defclass definition ()
  ((id
    :initarg :id
    :reader definition-id)

   (name
    :initarg :name
    :reader definition-name)

   (kind
    :initarg :kind
    :reader definition-kind)

   (version
    :initarg :version
    :reader definition-version)

   (status
    :initarg :status
    :accessor definition-status)

   (source
    :initarg :source
    :reader definition-source)

   (metadata
    :initarg :metadata
    :accessor definition-metadata)

   (created-at
    :initarg :created-at
    :reader definition-created-at)

   (updated-at
    :initarg :updated-at
    :accessor definition-updated-at)))
```

### 5.2 Specialized Definitions

Definition object types:

```text
definition
  |
  +-- agent-definition
  |
  +-- tool-definition
  |
  +-- workflow-definition
  |
  +-- policy-definition
  |
  +-- plugin-definition
  |
  +-- memory-definition
  |
  +-- execution-profile-definition
  |
  +-- model-definition
  |
  +-- team-definition
  |
  +-- runtime-definition
```

Each Definition can contain:

- Name.
- Version.
- Dependencies.
- Configuration.
- Metadata.
- Source Location.
- Validation Results.
- Lifecycle Status.

### 5.3 Definition Status

```text
DRAFT
  |
  v
EXPANDED
  |
  v
VALIDATED
  |
  v
COMPILED
  |
  v
REGISTERED
  |
  v
ACTIVE
  |
  +----> DEPRECATED
  |
  +----> DISABLED
  |
  +----> RETIRED
```

Error states:

- `:expansion-failed`
- `:validation-failed`
- `:compilation-failed`
- `:registration-failed`

A Definition's ACTIVE status does not mean it can be executed by any Agent.

Actual use of Tools, Workflows, and Execution Profiles still requires meeting authorization requirements.

### 5.4 Definition Registry

The Registry manages all registered definitions.

```lisp
(defclass definition-registry ()
  ((definitions
    :initform (make-hash-table :test #'equal)
    :reader registry-definitions)

   (versions
    :initform (make-hash-table :test #'equal)
    :reader registry-versions)

   (lock
    :initform (bt:make-lock "definition-registry")
    :reader registry-lock)

   (generation
    :initform 0
    :accessor registry-generation)))
```

Registry API:

```lisp
(register-definition registry definition)
(unregister-definition registry definition-id)
(find-definition registry name)
(find-definition-version registry name version)
(list-definitions registry)
(validate-definition registry definition)
(activate-definition registry definition)
(deactivate-definition registry definition)
```

### 5.5 Versioning

Every Definition must support version management.

Version numbers use SemVer style:

```text
MAJOR.MINOR.PATCH
```

For example:

```lisp
(define-agent research-agent
  (:version "1.2.0")
  ...)
```

Default version:

```text
0.1.0
```

Rules:

- MAJOR: incompatible interface changes.
- MINOR: backward-compatible feature additions.
- PATCH: backward-compatible fixes.
- Definition updates must produce new version records.
- Active Runs must bind to a definite Definition Version.
- Modifying the Definition Snapshot used by an executing Run is not allowed.
- Activating a new version must not automatically change the execution semantics of existing Runs.

---

## 6. Macro System Architecture

### 6.1 Macro Responsibilities

Macros are responsible for:

1. Parsing DSL syntax.
2. Normalizing declarations.
3. Checking structural errors that can be determined statically.
4. Generating Definition Objects.
5. Generating registration code.
6. Generating optional helper functions.
7. Recording Source Information.

Macros are not responsible for:

- Connecting to databases.
- Calling remote models.
- Executing Tools.
- Creating external processes.
- Starting the Runtime.
- Accessing Secrets.
- Accessing external networks.

These responsibilities belong to the Runtime Lifecycle.

### 6.2 Macro Expansion Pipeline

```text
DSL Source
    |
Macro Expansion
    |
Syntax Normalization
    |
Structural Validation
    |
Definition Construction
    |
Compile-Time Compilation
    |
Runtime Registration
    |
Activation
```

### 6.3 Macro Expansion Rules

Macros must follow the engineering requirements of Common Lisp Macro Hygiene:

- Use `gensym` to generate temporary symbols.
- Avoid accidental variable capture.
- Do not overwrite symbols in user Packages.
- Use explicit Package Namespaces.
- Preserve Source Information.
- Generate expansion code that is easy to read where possible.
- Do not produce irreversible side effects during macro expansion.

Common Lisp does not provide automatic hygienic macros, so the DSL implementation must actively manage symbol capture and Package boundaries.

### 6.4 Macro Helper Functions

Macro expansion logic should be implemented by ordinary functions wherever possible.

```lisp
(parse-agent-form form)
(normalize-agent-options options)
(validate-agent-form form)
(compile-agent-definition form)
(emit-agent-registration definition)
```

The macro itself stays concise:

```lisp
(defmacro define-agent (name &body body)
  (let ((definition
          (compile-agent-definition
            `(,name ,@body))))
    `(register-definition
       *definition-registry*
       ,definition)))
```

The code above illustrates the design direction. The formal implementation must ensure that Definition Construction does not execute in an unsuitable compile environment and correctly handles the boundaries between macro expansion time and runtime.

### 6.5 Compile-Time and Runtime Separation

The following phases must be distinguished:

**Macro Expansion Time**

Responsible for expanding syntax.

**Compile Time**

Responsible for compiling definition code, checking structure, and generating helper code.

**Load Time**

Responsible for creating or registering usable Definitions.

**Runtime**

Responsible for instantiating and executing objects.

Binding external service initialization to macro expansion is forbidden.

### 6.6 Macro Debugging

The following are provided:

```lisp
(macroexpand-definition form)
(show-definition-expansion form)
(validate-definition-form form)
(explain-definition-error condition)
```

`macroexpand-definition` should return an inspectable Common Lisp expansion result.

---

## 7. Agent DSL

### 7.1 define-agent

`define-agent` is the system's most important DSL.

Basic syntax:

```lisp
(define-agent <name>
  (:version <version>)
  (:description <string>)
  (:model <model>)
  (:system-prompt <prompt>)
  (:tools <tool-list>)
  (:memory <memory-config>)
  (:policy <policy>)
  (:workflow <workflow>)
  (:context <context-config>)
  (:limits <resource-limits>)
  (:requires <dependencies>)
  (:metadata <metadata>)
  ...)
```

Example:

```lisp
(define-agent research-agent
  (:version "1.0.0")

  (:description
    "A research agent for technical documentation.")

  (:model default-model)

  (:system-prompt
    "You are a technical research assistant.")

  (:tools
    web-search
    read-file
    summarize-document)

  (:memory
    :scope :project
    :types (:semantic :episodic)
    :retrieval :hybrid
    :token-budget 4000)

  (:policy research-policy)

  (:limits
    :max-turns 20
    :max-tool-calls 50
    :max-runtime-seconds 900)

  (:requires
    (:service memory-storage)
    (:service model-gateway)))
```

### 7.2 Agent Definition Semantics

An Agent Definition should contain:

- Model Reference.
- System Prompt.
- Tool References.
- Memory Configuration.
- Policy Reference.
- Workflow Reference.
- Context Configuration.
- Execution Limits.
- Dependency References.

An Agent Definition does not directly store runtime state.

Immutable Agent Definitions and their versioned registry are owned by RFC-0009
(`:agent-registry`); bounded Agent Runs and Run lifecycle state are owned by
RFC-0007 (`:run-manager`) and executed through the replaceable `:agent-loop`
service. No separate mutable per-agent runtime state machine is introduced.

### 7.3 Agent Composition

Support composing new Agents from base Agents.

```lisp
(define-agent security-researcher
  (:extends research-agent)

  (:tools
    web-search
    read-file
    vulnerability-database)

  (:policy security-research-policy)

  (:metadata
    (:domain :security)))
```

`:extends` should be a declarative composition or explicit Definition Inheritance.

By default, configuration merging is used:

- Child definitions override fields in the parent definition that are allowed to be overridden.
- Tool Lists are handled according to explicit merge rules.
- Policies must not relax parent security restrictions through child definitions.
- Dependencies must be resolved again.
- Definition Versions are managed independently.

For complex behavior reuse, prefer CLOS Composition and Generic Functions over deeply nested DSL Inheritance.

### 7.4 Agent Definition Registry and Run Creation

Agent Definitions are registered and looked up through the RFC-0009
`:agent-registry` service contract:

```lisp
(register-agent-definition registry definition context)
(find-agent-definition registry 'research-agent :context context)
```

Starting execution creates a bounded Run through the RFC-0007 `:run-manager`;
the Run request references the immutable Agent Definition id/version:

```lisp
(run-manager-create-run
 run-manager
 (make-run-request
   :agent-id 'research-agent
   :agent-version "1.0.0"
   :input "Research Lisp Machine architecture.")
 context)
```

Run Manager owns Run state, transitions, cancellation, limits, and result
finalization; `:agent-loop` executes model/tool steps through its stable
contract. RFC-0014 does not define a separate mutable per-agent object or
state machine.

---

## 8. Tool DSL

### 8.1 define-tool

Tool DSL defines capabilities callable by Agents.

Basic syntax:

```lisp
(define-tool <name>
  (:version <version>)
  (:description <string>)
  (:input-schema <schema>)
  (:output-schema <schema>)
  (:capabilities <capabilities>)
  (:execution-profile <profile>)
  (:timeout <duration>)
  (:idempotency <policy>)
  (:handler <function>)
  (:metadata <metadata>))
```

Example:

```lisp
(define-tool read-project-file
  (:version "1.0.0")

  (:description
    "Read a file from the authorized project workspace.")

  (:input-schema
    (:object
      (:properties
        (:path (:string :required t)))))

  (:output-schema
    (:object
      (:properties
        (:content :string))))

  (:capabilities
    (:filesystem-read
     :workspace-only))

  (:execution-profile filesystem-readonly)

  (:timeout 10)

  (:idempotency :safe)

  (:handler
    (lambda (arguments context)
      (read-workspace-file
        context
        (getf arguments :path)))))
```

### 8.2 Tool Definition Semantics

A Tool Definition must contain:

- Name.
- Description.
- Input Schema.
- Output Schema.
- Capability Requirements.
- Execution Profile.
- Timeout.
- Idempotency Policy.
- Handler.
- Metadata.

### 8.3 Tool Handler

A Tool Handler can be an ordinary Common Lisp Function.

However, the following must be distinguished:

- Trusted In-Process Tool.
- Restricted Process Tool.
- Sandboxed Tool.
- Remote Tool.

Only Tools that are explicitly trusted and do not execute untrusted code can run inside the Lisp Image.

Operations involving Shell, filesystem, browser, container, and external code execution must follow RFC-0012.

Tool Handlers must not bypass the Tool Runtime to call Backends directly.

### 8.4 Tool API

```lisp
(find-tool-definition name)
(register-tool definition)
(invoke-tool tool arguments context)
(validate-tool-input tool arguments)
```

Actual invocation must pass authorization checks by the RFC-0023 Security Manager; execution isolation follows RFC-0012.

---

## 9. Workflow DSL

### 9.1 define-workflow

Workflows describe orchestration relationships among multiple Agents, Tasks, or Tools.

Basic syntax:

```lisp
(define-workflow <name>
  (:version <version>)
  (:description <string>)
  (:steps <steps>)
  (:dependencies <dependencies>)
  (:policy <policy>)
  (:limits <limits>)
  (:failure-policy <policy>)
  (:metadata <metadata>))
```

### 9.2 Sequential Workflow

```lisp
(define-workflow document-research
  (:version "1.0.0")

  (:steps
    (step search
      (:tool web-search)
      (:input query))

    (step collect
      (:tool read-file)
      (:depends-on search))

    (step summarize
      (:agent research-agent)
      (:depends-on collect))

    (step review
      (:agent reviewer-agent)
      (:depends-on summarize))))
```

### 9.3 Parallel Workflow

```lisp
(define-workflow parallel-research
  (:steps
    (parallel
      (step research-a
        (:agent agent-a))

      (step research-b
        (:agent agent-b))

      (step research-c
        (:agent agent-c)))

    (step merge-results
      (:agent synthesis-agent)
      (:depends-on
        research-a
        research-b
        research-c))))
```

Parallel Execution must be declared explicitly.

Multiple Steps must not execute in parallel by default merely because they have no dependencies.

### 9.4 Conditional Workflow

```lisp
(define-workflow conditional-analysis
  (:steps
    (step analyze
      (:agent analyst-agent))

    (branch
      (:condition
        (result-satisfies-quality-threshold analyze))

      (:then
        (step publish
          (:tool publish-report)))

      (:else
        (step revise
          (:agent reviewer-agent))))))
```

Conditions should use controlled expressions.

For Conditions that may execute arbitrary code, their trust level must be made explicit during compilation and runtime.

### 9.5 Workflow Object Model

```lisp
(defclass workflow-definition (definition)
  ((steps
    :initarg :steps
    :reader workflow-steps)

   (dependencies
    :initarg :dependencies
    :reader workflow-dependencies)

   (failure-policy
    :initarg :failure-policy
    :reader workflow-failure-policy)

   (limits
    :initarg :limits
    :reader workflow-limits)))
```

### 9.6 Workflow Runtime

Workflow Definitions are executed by the RFC-0021 Workflow Engine; RFC-0011 consumes Tasks/Runs for multi-agent coordination.

RFC-0014 only defines the declaration syntax and compilation interface.

The Workflow Runtime must support:

- Step State.
- Dependency Resolution.
- Retry Policy.
- Timeout.
- Cancellation.
- Checkpoint.
- Failure Handling.
- Result Mapping.
- Idempotency.

---

## 10. Policy DSL

### 10.1 define-policy

Policy DSL defines access constraints for Agents, Tools, Memory, and Execution.

Basic syntax:

```lisp
(define-policy <name>
  (:version <version>)
  (:rules <rules>)
  (:default <decision>)
  (:metadata <metadata>))
```

### 10.2 Example

```lisp
(define-policy research-policy
  (:default :deny)

  (:rules
    (allow
      :action :tool-invoke
      :resource :web-search)

    (allow
      :action :memory-read
      :scope :project
      :requires-capability t)

    (deny
      :action :execution
      :operation :shell
      :unless
      :explicit-approval)

    (deny
      :action :memory-read
      :scope :global)))
```

### 10.3 Policy Semantics

Policy supports at least:

- Allow.
- Deny.
- Require Approval.
- Allow With Constraints.

Rules must have explicit priority and composition semantics.

Security restrictions follow:

1. Mandatory deny takes precedence.
2. Parent policies cannot be relaxed by child policies.
3. Agent Policy cannot override Runtime Policy.
4. Tool Policy cannot expand Capability.
5. Execution Profile cannot expand Security Manager authorization.
6. On policy conflict, deny by default.

Policy DSL is only a declarative expression of policy.

Final authorization is enforced by the RFC-0023 Security Manager.

### 10.4 Policy Compilation

Policies must be compiled into executable Policy Definition Objects.

Implementing Policy Evaluation by directly executing arbitrary string expressions is forbidden.

All Policy Evaluation must have auditable results.

---

## 11. Plugin DSL

### 11.1 define-plugin

Plugin DSL follows RFC-0008.

```lisp
(define-plugin postgres-memory
  (:version "1.0.0")

  (:type :memory-provider)

  (:description
    "PostgreSQL-backed memory provider.")

  (:requires
    (:system "postmodern")
    (:system "ailisp-harness-memory-core"))

  (:provides
    :memory-storage
    :episodic-memory
    :semantic-memory)

  (:initialize
    #'initialize-postgres-memory)

  (:start
    #'start-postgres-memory)

  (:stop
    #'stop-postgres-memory)

  (:dispose
    #'dispose-postgres-memory))
```

### 11.2 Plugin Semantics

A Plugin Definition must contain:

- Plugin Name.
- Version.
- Plugin Type.
- Dependencies.
- Provided Capabilities.
- Lifecycle Hooks.
- Configuration Schema.
- Metadata.

Plugin lifecycle semantics are managed by RFC-0003; plugin packaging/manifest/Plugin Manager implementation is owned by RFC-0008.

The DSL must not initialize plugins during macro expansion.

### 11.3 Plugin Extension

Plugins can extend core behavior by registering Generic Function Methods.

However, plugin uninstallation must handle:

- Plugin Methods.
- Registry Entries.
- Runtime Resources.
- Event Subscriptions.
- Background Workers.
- Lifecycle Effects.

Simply deleting the Plugin Registry Entry cannot be treated as the plugin having been uninstalled.

---

## 12. Memory DSL

### 12.1 define-memory-scope

```lisp
(define-memory-scope project-memory
  (:type :project)
  (:owner "ailisp-harness")
  (:sharing-policy :explicit)
  (:retention :long-term))
```

### 12.2 define-memory-policy

```lisp
(define-memory-policy default-memory-policy
  (:default-scope :agent)

  (:allow :memory-read
          :scope :agent)

  (:allow :memory-write
          :scope :agent)

  (:allow :memory-read
          :scope :project
          :requires-capability t)

  (:deny :memory-delete
         :scope :global))
```

### 12.3 define-memory-processor

```lisp
(define-memory-processor episode-to-semantic
  (:input :episodic)
  (:output :semantic)
  (:strategy :extract-facts)
  (:verification :required)
  (:preserve-provenance t))
```

### 12.4 define-memory-retrieval

```lisp
(define-memory-retrieval project-knowledge-search
  (:mode :hybrid)
  (:memory-types (:semantic :procedural))
  (:scope :project)
  (:max-results 20)
  (:rerank t)
  (:respect-acl t))
```

### 12.5 define-memory-consolidation

```lisp
(define-memory-consolidation daily-project-consolidation
  (:scope :project)
  (:memory-types (:episodic :semantic))
  (:strategy :conservative)
  (:preserve-source t)
  (:detect-conflicts t))
```

All Memory DSLs must remain consistent with the Memory Object Model and Memory API of RFC-0013 (related capability integration).

---

## 13. Execution Profile DSL

### 13.1 define-execution-profile

Execution Profile describes the external execution environment.

```lisp
(define-execution-profile python-sandbox
  (:backend :container)

  (:isolation-level :container)

  (:filesystem
    :workspace-only
    :read-only-root t)

  (:network
    :default-deny t)

  (:process
    :allow-shell t
    :max-processes 8)

  (:resources
    :cpu-seconds 30
    :memory-mb 512
    :disk-mb 1024)

  (:timeout 60))
```

### 13.2 Security Semantics

Execution Profile cannot directly grant execution permission.

It only describes execution environment constraints available for evaluation by the Security Manager.

Final authorization must comply with RFC-0023 (and governance with RFC-0024).

Modifying an Execution Profile to bypass Capability, Approval, or Runtime Policy is forbidden.

---

## 14. Model DSL

### 14.1 define-model

```lisp
(define-model default-model
  (:provider openai-compatible)
  (:model "model-name")
  (:temperature 0.2)
  (:max-output-tokens 8192)
  (:timeout 120)
  (:streaming t))
```

### 14.2 Provider Separation

Model DSL only declares model configuration and Provider References.

Provider API, Message IR, Request Normalization, and Stream Event Protocol must follow RFC-0006.

A Model Definition should not directly contain Provider HTTP Client implementations.

### 14.3 Model Configuration

Allowed:

- Model Reference.
- Generation Parameters.
- Timeout.
- Retry Policy.
- Streaming Preference.
- Metadata.

Secrets and API Keys must be injected through Secret Manager References and must not be written into DSL source files or Definition Metadata.

---

## 15. Multi-Agent Team DSL

### 15.1 define-team

```lisp
(define-team research-team
  (:version "1.0.0")

  (:agents
    researcher-agent
    analyst-agent
    reviewer-agent)

  (:coordinator coordinator-agent)

  (:memory
    :scope :project
    :sharing-policy :explicit)

  (:workflow research-workflow)

  (:policy team-policy))
```

### 15.2 Coordination Strategy

Supports:

- `:sequential`
- `:parallel`
- `:hierarchical`
- `:delegation`
- `:consensus`
- `:pipeline`

These strategies are declaration-level orchestration choices; concrete execution is still the responsibility of RFC-0011.

### 15.3 Memory Isolation

Team DSL does not automatically grant all Agents access to each other's private memory.

Shared memory must be authorized through RFC-0013 Scopes and RFC-0023 auth-capabilities.

### 15.4 Team Definition Object

```lisp
(defclass team-definition (definition)
  ((agents
    :initarg :agents
    :reader team-agents)

   (coordinator
    :initarg :coordinator
    :reader team-coordinator)

   (workflow
    :initarg :workflow
    :reader team-workflow)

   (coordination-strategy
    :initarg :coordination-strategy
    :reader team-coordination-strategy)

   (memory-config
    :initarg :memory-config
    :reader team-memory-config)))
```

---

## 16. Profile and Runtime Composition DSL

### 16.1 define-runtime-profile

The runtime composition DSL declares layered profiles that select plugin
bundles and plugin rows. It does not wire concrete capability modules.

```lisp
(define-runtime-profile development-runtime
  (:configuration
    (:start-plugins t))

  (:bundles
    (:core-base :core-model :core-orchestration))

  (:plugins
    ((:id :core/agent-loop
      :plugin :core/agent-loop
      :config (:default-max-turns 20))
     (:id :provider/deepseek
      :plugin :provider/deepseek
      :config (:provider-id :deepseek
               :model "deepseek-chat"
               :credential-env "DEEPSEEK_API_KEY")))))
```

Agent definitions, policies, scheduler settings, and observability options are
supplied through the selected plugin rows' `:config` or runtime-derived defaults
rather than flat profile fields.

### 16.2 Runtime Semantics

A Profile/Runtime Definition cannot directly replace the RFC-0001 Runtime
Context; it is a declarative profile composition.

The bootstrap host resolves layered profiles/bundles/patches, creates the
kernel/context/catalog, boots and starts the plugin tree, resolves host
services, and shuts the tree down. Capabilities are resolved through kernel
service contracts and scoped lookups; there is no fixed `make-runtime-context`
assembly path.

### 16.3 Environment Profiles

Recommended support for:

- `:development`
- `:testing`
- `:staging`
- `:production`

Different environments can override non-sensitive configuration.

Sensitive configuration must be injected through the Secret Manager and controlled configuration.

---

## 17. DSL Composition

### 17.1 Definition References

DSLs compose through Definition References.

For example:

```lisp
(define-agent research-agent
  (:model default-model)
  (:tools web-search read-file)
  (:memory project-memory)
  (:policy research-policy)
  (:workflow research-workflow))
```

All references must be resolved during the Definition Validation phase.

### 17.2 Dependency Graph

The Registry should build a Definition Dependency Graph.

```text
research-agent
    |
    +-- default-model
    |
    +-- web-search
    |
    +-- read-file
    |
    +-- project-memory
    |
    +-- research-policy
    |
    +-- research-workflow
```

Dependency resolution should support:

- Missing Dependency Detection.
- Version Constraint.
- Circular Dependency Detection.
- Dependency Ordering.
- Optional Dependency.
- Capability Requirement.

### 17.3 Cyclic Dependencies

Cyclic dependencies in the Definition Dependency Graph are forbidden by default.

If two Definitions need to reference each other, a third shared interface or deferred reference should be introduced.

Deferred references must be resolved before Runtime Activation.

### 17.4 Namespace

Definition Names should use Package Namespaces.

For example:

```lisp
(ailisp-harness.agents:research-agent)
(ailisp-harness.tools:web-search)
(ailisp-harness.workflows:research-workflow)
```

Definitions with the same name in different Packages must not be inadvertently overwritten.

---

## 18. CLOS Extension Model

### 18.1 CLOS as Runtime Object System

All core objects are represented using CLOS.

Including:

- Runtime Context.
- Agent Definition.
- Agent Run.
- Tool Definition.
- Workflow Definition.
- Policy Definition.
- Plugin.
- Memory Record.
- Execution Backend.
- Model Provider.

CLOS is the primary runtime object model.

The DSL should not build a separate parallel object system outside CLOS.

### 18.2 Generic Functions

Core behavior is exposed through Generic Functions.

For example:

```lisp
(defgeneric context-controller-for-run
    (controller run &key model budget context))
(defgeneric agent-loop-execute-step
    (agent-loop run step context))
(defgeneric run-manager-finalize-run
    (manager run-id outcome result &key reason context))

(defgeneric validate-tool-input (tool input))
(defgeneric invoke-tool (tool input context))

(defgeneric execute-workflow (workflow context))
(defgeneric evaluate-policy (policy request))

(defgeneric remember (provider record))
(defgeneric recall (provider memory-id))
(defgeneric search-memory (provider query options))
```

The detailed responsibilities of these Generic Functions remain governed by the corresponding RFCs.

### 18.3 Method Specialization

Plugins can extend behavior by specializing Methods.

For example:

```lisp
(defmethod context-controller-for-run
    :before ((controller research-context-controller) run
             &key model budget context)
  (verify-research-capabilities run context))
```

However, uncontrolled Method accumulation should be avoided.

Production environments must make explicit:

- Method Owner.
- Plugin Origin.
- Load Order.
- Method Combination.
- Unload Behavior.

### 18.4 Method Combination

When multiple plugins need to participate in the same extension point, standard Method Combination or custom combinations can be used.

For example:

- `:before`: pre-check.
- Primary Method: core implementation.
- `:after`: post-processing.

When security checks are involved, safety cannot rely on the load order of ordinary `:before` Methods.

Security decisions must be centralized in the Security Manager.

### 18.5 MOP Integration

MOP can be used for:

- Definition Class Introspection.
- Dynamic Class Creation.
- Runtime Schema Inspection.
- Plugin Extension.
- Definition Metadata.
- Custom Method Combination.

MOP is not a mandatory dependency of the initial version.

The initial version should first use standard CLOS and a small number of portable Generic Functions.

When access to SBCL or specific MOP implementation features is needed, they must be placed in an isolated Compatibility Layer.

---

## 19. Conditions and Restarts

Common Lisp Conditions/Restarts are an important control-flow mechanism of the Harness.

### 19.1 Conditions

Recommended definitions:

```lisp
dsl-error
dsl-syntax-error
dsl-expansion-error
dsl-validation-error
dsl-compilation-error
dsl-registration-error

definition-not-found
definition-version-conflict
definition-dependency-missing
definition-dependency-cycle
definition-incompatible

agent-definition-invalid
tool-definition-invalid
workflow-definition-invalid
policy-definition-invalid
memory-definition-invalid

runtime-activation-failed
live-update-conflict
live-update-rejected
```

### 19.2 Restarts

Recommended support for:

- `retry-expansion`
- `retry-compilation`
- `use-compatible-version`
- `skip-optional-dependency`
- `abort-definition`
- `restore-previous-version`
- `defer-activation`

### 19.3 Example

```lisp
(handler-bind
    ((definition-dependency-missing
       (lambda (condition)
         (declare (ignore condition))
         (invoke-restart 'abort-definition))))

  (activate-definition
    registry
    definition))
```

Restarts allow callers to participate in recovery, but they cannot bypass mandatory security policies.

---

## 20. Live Programming and Dynamic Definition Updates (RFC-0025 Boundary)

Live Programming, Definition change protocols, atomic activation, quiescence, rollback, and runtime change lifecycles are owned exclusively by RFC-0025. RFC-0014 MUST NOT define a parallel transactional update algorithm, change lifecycle, or live-update policy.

RFC-0014 provides only the DSL side:

- Macros expand declaratively into Definition Model objects and validation metadata without executing external side effects.
- Definition identity, versioning, dependency references, and immutable snapshots follow RFC-0014's Definition Model and RFC-0015 Definition Snapshot storage.
- Runtime updates, activation, redefinition, and rollback MUST call RFC-0025 public change/introspection APIs; existing Runs keep their pinned Definition Snapshot and are not silently rebound.

A Definition change that affects running executions is handled by RFC-0025 plus RFC-0007 Run cancellation/limits and RFC-0024 governance; the DSL MUST NOT bypass those contracts.

## 21. Definition Persistence Boundary (RFC-0015)

Definition persistence is owned by RFC-0015 persistence protocols and Definition Snapshot storage. RFC-0014 owns the Definition Model, validation, expansion, and registry-facing definition metadata; it MUST NOT define a second persistence schema, database table layout, or storage lifecycle.

- Source-controlled Definitions remain in version control and are loaded through ASDF/Definition Registry contracts.
- Runtime-managed Definitions are persisted through RFC-0015 repositories/Definition Snapshot storage as immutable versioned records.
- Definition identity/version/hash references are recorded so Runs (RFC-0007) can pin immutable snapshots and RFC-0025 can manage controlled change activation.
- Persistence provider selection, migrations, transactions, and provider-specific schemas belong to RFC-0015; PostgreSQL is the initial default provider, not a DSL dependency.

## 22. DSL Validation and Type Checking

### 22.1 Validation Layers

Divided into four layers:

1. Syntax Validation.
2. Structural Validation.
3. Dependency Validation.
4. Semantic Validation.

### 22.2 Syntax Validation

Checks:

- DSL syntax structure.
- Whether Keywords are valid.
- Whether required fields are present.
- Duplicate declarations.
- Illegal arguments.
- Incorrect nested structures.

### 22.3 Structural Validation

Checks:

- Whether the Definition Class is correct.
- Whether the Schema is valid.
- Whether references match the expected types.
- Whether argument types satisfy constraints.
- Whether Workflow Steps are complete.

### 22.4 Dependency Validation

Checks:

- Whether the Definition exists.
- Whether the Plugin is installed.
- Whether version constraints are satisfied.
- Whether cyclic dependencies exist.
- Whether required Capabilities are declared.

### 22.5 Semantic Validation

Checks:

- Whether the Agent has the required Model.
- Whether the Tool has Input/Output Schemas.
- Whether the Workflow has invalid dependencies.
- Whether the Policy has conflicts.
- Whether the Memory Scope is valid.
- Whether the Execution Profile satisfies policy requirements.

### 22.6 Optional Type System

Common Lisp itself supports type declarations.

The Harness can add optional Schema Validation at the DSL layer.

For example:

```lisp
(define-tool calculate
  (:input-schema
    (:object
      (:properties
        (:x (:integer :required t))
        (:y (:integer :required t)))))
  ...)
```

This does not mean a complete static type system must be developed.

In the initial phase, Runtime Schema Validation is sufficient.

---

## 23. Security Model

### 23.1 Trust Boundaries

The following must be distinguished:

- Trusted Source Code.
- Trusted Plugin.
- Trusted Runtime Definition.
- Untrusted User Input.
- Untrusted External Data.
- Untrusted Generated Code.

Macros and Common Lisp code themselves have arbitrary execution capability.

Therefore, DSL Syntax Validation cannot be treated as an execution sandbox.

### 23.2 Definition Authorization

The following operations require authorization:

- Definition Create.
- Definition Update.
- Definition Activate.
- Definition Disable.
- Definition Delete.
- Plugin Install.
- Policy Change.
- Execution Profile Change.
- Live Code Evaluation.

### 23.3 Code Loading

Production environments should:

- Use controlled ASDF Systems.
- Pin dependency versions.
- Verify Plugin Sources.
- Record Definition Hashes.
- Restrict remote Code Loading.
- Prohibit untrusted users from directly calling `eval`.
- Prohibit Agents from directly modifying core Runtime Packages.

### 23.4 Agent-Generated Code

Agents can generate:

- DSL Source.
- Common Lisp Source.
- Tool Handler.
- Workflow Definition.
- Policy Proposal.

However, generated code is Untrusted Code by default.

Before execution, it must pass through:

1. Source Validation.
2. Static Review.
3. Authorization.
4. Compilation in an approved environment.
5. Runtime Activation Approval.

Actual execution of untrusted code must follow the external isolation principles of RFC-0012.

---

## 24. Development Experience

### 24.1 REPL Commands

Recommended commands:

```lisp
(list-definitions)
(find-definition 'research-agent)
(describe-definition 'research-agent)

(inspect-definition 'research-agent)
(show-definition-source 'research-agent)
(show-definition-expansion 'research-agent)

(validate-definition 'research-agent)
(compile-definition 'research-agent)
(activate-definition 'research-agent)

(run-manager-list-runs)
(list-active-runs)

(reload-definition 'research-agent)
(rollback-definition 'research-agent)
```

### 24.2 Interactive Workflow

Typical development process:

```text
1. Start Lisp Image
2. Load ASDF System
3. Start Development Runtime
4. Define Agent
5. Validate Agent
6. Instantiate Agent
7. Execute Test Run
8. Inspect Context
9. Inspect Tool Calls
10. Modify Definition
11. Reload Definition
12. Execute Regression Tests
```

### 24.3 Introspection

Developers must be able to query:

- The Definition Version currently used by the Agent.
- Tools available to the Agent.
- The Agent's Memory Scope.
- The Agent's Policy.
- Workflow Dependency Graph.
- Plugin Dependency Graph.
- Runtime Services.
- The Source of the current Definition.
- The Macro Expansion of the current Definition.

### 24.4 Documentation Generation

The Definition Registry can generate:

- Agent Catalog.
- Tool Catalog.
- Workflow Graph.
- Policy Reference.
- Plugin Dependency Report.
- Memory Scope Report.
- Runtime Configuration Reference.

This content can be used for subsequent development of a Web UI or management interface.

---

## 25. Testing Strategy

### 25.1 Macro Tests

Must test:

- Macro Expansion.
- Symbol Hygiene.
- Package Isolation.
- Invalid Syntax.
- Duplicate Definition.
- Nested DSL.
- Compile-Time Behavior.
- Load-Time Behavior.

### 25.2 Definition Tests

Must test:

- Definition Construction.
- Versioning.
- Registry.
- Dependency Resolution.
- Circular Dependency.
- Validation Failure.
- Atomic Activation.
- Rollback.

### 25.3 Runtime Integration Tests

Must test:

- Agent DSL to Agent Definition/Registry and Run creation (RFC-0007/RFC-0009).
- Tool DSL to Tool Runtime.
- Workflow DSL to Orchestration Runtime.
- Policy DSL to Security Manager.
- Memory DSL to Memory System.
- Plugin DSL to Plugin Manager.
- Execution Profile DSL to Execution Service.

### 25.4 Live Programming Tests

Must test:

- Definition Reload.
- Active Run Snapshot.
- New Version Activation.
- Existing Run Stability.
- Failed Update Rollback.
- Concurrent Definition Update.
- Registry Locking.
- Plugin Unload.

### 25.5 Security Tests

Must test:

- Untrusted DSL Injection.
- Unauthorized Definition Activation.
- Agent-Generated Code Execution.
- Policy Weakening.
- Execution Profile Escalation.
- Unauthorized REPL Access.
- Package Namespace Collision.
- Malicious Plugin Loading.

### 25.6 Acceptance Criteria

The initial implementation of RFC-0014 must at least satisfy:

1. Can use `define-agent` to create an Agent Definition.
2. Can use `define-tool` to create a Tool Definition.
3. Can use `define-workflow` to create a Workflow Definition.
4. Can use `define-policy` to create a Policy Definition.
5. Can use `define-plugin` to create a Plugin Definition.
6. Can use `define-memory-*` to create a Memory Definition.
7. Can use `define-execution-profile` to create an Execution Profile.
8. All Definitions can be queried through the unified Registry.
9. All Definitions have definite versions.
10. Macro expansion results are inspectable.
11. The DSL supports Compile-Time Validation.
12. Definitions support Dependency Resolution.
13. Definitions support Runtime Activation.
14. Definition updates support atomic switching.
15. Active Runs use immutable Definition Snapshots.
16. Definitions can be inspected and debugged through the REPL.
17. The DSL can integrate with the direct contract RFCs declared in its dependency header.
18. Untrusted code cannot bypass RFC-0012 execution isolation or RFC-0023 authorization through the DSL.
19. Security Policies and Capabilities are not allowed to bypass authorization through ordinary DSL updates.
20. Failed Definition updates can be rolled back.

---

## 26. Common Lisp Implementation Strategy

### 26.1 Language Features

Prefer standard Common Lisp:

| Feature | Purpose |
|---|---|
| DEFCLASS | Definition / Runtime Objects |
| DEFMETHOD | Runtime Behavior |
| DEFGENERIC | Extension Protocol |
| DEFMACRO | DSL |
| EVAL-WHEN | Compile-Time Integration |
| COMPILE-FILE | Source Compilation |
| LOAD | Runtime Loading |
| DEFSTRUCT | Lightweight DTO |
| CONDITIONS | Error Model |
| RESTARTS | Recovery |
| PACKAGES | Namespace |
| CLOS | Object Model |
| ASDF | System Management |
| REPL | Interactive Development |

### 26.2 SBCL-Specific Layer

SBCL features can be used to enhance:

- Threading.
- Compiler Diagnostics.
- Disassembler.
- Profiling.
- Debugger.
- Foreign Function Interface.
- Image Save/Restore.

However, the core DSL should use standard Common Lisp as much as possible.

### 26.3 MOP Strategy

The initial version should not treat MOP as a core implementation prerequisite.

Recommended order:

1. Standard CLOS.
2. Generic Functions.
3. Macros.
4. Definition Registry.
5. Runtime Introspection.
6. Optional MOP Extensions.

This avoids prematurely binding to a particular MOP implementation.

---

## 27. ASDF System Organization

These systems are implementation substrate for DSL parsing, expansion,
validation, compilation, and definition registration. Runtime capabilities
described by expanded definitions are still provided by built-in core plugins
or extension plugins through the All-Plugin tree; DSL systems MUST NOT become a
second composition root that constructs concrete capabilities directly.

Recommended system decomposition:

```text
ailisp-harness-dsl
ailisp-harness-dsl-core
ailisp-harness-dsl-parser
ailisp-harness-dsl-expander
ailisp-harness-dsl-validator
ailisp-harness-dsl-compiler
ailisp-harness-dsl-registry

ailisp-harness-dsl-agent
ailisp-harness-dsl-tool
ailisp-harness-dsl-workflow
ailisp-harness-dsl-policy
ailisp-harness-dsl-plugin
ailisp-harness-dsl-memory
ailisp-harness-dsl-execution
ailisp-harness-dsl-model
ailisp-harness-dsl-team
ailisp-harness-dsl-runtime

ailisp-harness-dsl-repl
ailisp-harness-dsl-introspection
ailisp-harness-dsl-documentation
ailisp-harness-dsl-tests
```

### 27.1 Dependency Direction

```text
ailisp-harness-dsl-core
       |
       +-- expander
       |
       +-- validator
       |
       +-- compiler
       |
       +-- registry
              |
              +-- agent DSL
              +-- tool DSL
              +-- workflow DSL
              +-- policy DSL
              +-- plugin DSL
              +-- memory DSL
              +-- execution DSL
              +-- model DSL
              +-- team DSL
              +-- runtime DSL
```

DSL Core must not depend in reverse on all Runtime implementations.

Concrete DSL Packages may depend on the corresponding Definition Protocol.

---

## 28. Recommended Initial API Surface

The initial version should avoid implementing all macros at once.

It is recommended to provide first:

### Core Definition API

```lisp
make-definition
register-definition
find-definition
validate-definition
compile-definition
activate-definition
deactivate-definition
rollback-definition
list-definitions
```

### Core DSL

```lisp
define-agent
define-tool
define-workflow
define-policy
define-plugin
```

### Memory DSL

```lisp
define-memory-scope
define-memory-policy
define-memory-processor
define-memory-retrieval
define-memory-consolidation
```

### Execution DSL

```lisp
define-execution-profile
```

### Model and Team DSL

```lisp
define-model
define-team
```

### Developer APIs

```lisp
macroexpand-definition
show-definition-expansion
inspect-definition
describe-definition
show-definition-source
```

---

## 29. Implementation Roadmap

### Phase 1: Definition Core

Implementation:

- Definition Class.
- Definition Registry.
- Definition Versioning.
- Definition Validation.
- Definition Lifecycle.
- Dependency Resolution.

Goal: Establish a unified definition object model.

### Phase 2: Basic Macro DSL

Implementation:

- `define-agent`
- `define-tool`
- `define-policy`
- `define-plugin`

Goal: Core Harness components can be declared through the Lisp DSL.

### Phase 3: Workflow and Memory DSL

Implementation:

- `define-workflow`
- `define-memory-scope`
- `define-memory-policy`
- `define-memory-processor`
- `define-memory-retrieval`
- `define-memory-consolidation`

Goal: Unify the declaration approach for Agent orchestration and knowledge management.

### Phase 4: Execution and Model DSL

Implementation:

- `define-execution-profile`
- `define-model`
- Schema Validation.
- Dependency Constraints.

Goal: Unify model and external execution configuration.

### Phase 5: Multi-Agent and Profile/Runtime Composition DSL

Implementation:

- `define-team`
- `define-runtime-profile`
- Coordination Strategy.
- Profile/plugin-tree composition.
- Cross-Definition Validation.

Goal: Declare a complete multi-Agent runtime composition through layered
profiles selecting plugin bundles and plugin rows.

### Phase 6: Live Programming Integration (RFC-0025 Boundary)

Implementation (DSL-side only; activation/rollback lifecycle is owned by RFC-0025):

- Definition validation support for RFC-0025 change APIs.
- Definition introspection/source-mapping metadata hooks consumed by RFC-0025.
- DSL fixtures for RFC-0025 activation/rollback and development tooling.

Goal: Provide Lisp-native Definition metadata to RFC-0025 without duplicating Live Programming lifecycle or update algorithms.

### Phase 7: Advanced MOP Integration

Implementation:

- Dynamic Class Generation.
- Advanced Introspection.
- Optional Method Combination.
- Runtime Extension Protocol.
- Plugin Method Management.

Goal: Further enhance the system's extensibility.

---

## 30. Final Design Principles

RFC-0014 ultimately establishes:

1. Common Lisp is the primary programming language of AILisp Harness, not a peripheral language used only for writing Agent Prompts.
2. Agents, Tools, Workflows, Policies, Plugins, Memory, and Execution Profiles are all first-class Lisp definition objects.
3. Macro DSL is responsible for declaration and structure generation.
4. CLOS is responsible for the runtime object model.
5. Generic Functions are responsible for extension protocols.
6. Conditions and Restarts are responsible for error handling and recovery.
7. ASDF is responsible for system dependencies and module loading.
8. Definition Registry is responsible for definition registration, versioning, and lifecycle.
9. The DSL must be expandable into ordinary Common Lisp code.
10. Macro Expansion, Compile Time, Load Time, and Runtime must be clearly separated.
11. Definitions must support version management and dependency validation.
12. Agent Runs must bind immutable Definition Snapshots.
13. Live Programming validation, atomic activation, and rollback are owned by RFC-0025; the DSL only produces/validates Definition objects consumed by RFC-0025 change APIs.
14. MOP is an optional enhancement capability and should not become a mandatory dependency of the initial version.
15. The DSL cannot bypass the RFC-0023 Security Manager or RFC-0012 execution isolation.
16. Untrusted code cannot obtain default execution permission in the Lisp Image.
17. The concrete behavior of Runtime, Agent, Memory, and Execution is still defined by their respective RFCs.
18. Developers must be able to inspect, debug, and modify the Harness through the REPL.

**Final architectural positioning: AILisp Harness is not merely an Agent Framework written in Common Lisp, but a Lisp-native Agent Runtime with Common Lisp as its native control language, CLOS as its runtime object system, macros as its declarative programming interface, and the REPL as its interactive development environment.**

---

## 30.1 Implementation status (M41, Refactored)

**M41 implementation status:** RFC-0014 is **Refactored** in the L3 `ailh-dsl`
module (`src/dsl/`, `ailh-dsl.asd`). The module provides declarative
`define-agent`, `define-tool`, `define-workflow`, `define-policy`,
`define-plugin`, `define-memory-scope`, `define-memory-policy`,
`define-memory-processor`, `define-memory-retrieval`,
`define-memory-consolidation`, `define-execution-profile`, `define-model`,
`define-team`, `define-runtime-profile`, and `define-definition` macros that
expand to public `make-definition`/CLOS/registry APIs without evaluating user
code or creating a parallel object model/store.

Implemented acceptance scope:

- immutable CLOS definitions with definite versions, validation, conditions,
  and safe-data/secret checks;
- compile-time syntax/structural validation, macro expansion inspection
  (`macroexpand-definition`, `show-definition-expansion`, `inspect-definition`,
  `describe-definition`, `show-definition-source`, `explain-definition-error`);
- unified versioned registry facade delegating identity/version descriptors to
  `ailh-definition-registry`, with namespace isolation, dependency resolution
  (version constraints, missing/cycle/incompatible errors), and dependency
  graph reporting;
- atomic activation/switching, deactivation, rollback, audit trail, immutable
  definition snapshots via `ailh-persistence`, and structured restarts
  (`retry-expansion`, `retry-compilation`, `abort-definition`,
  `restore-previous-version`, `defer-activation`);
- owning-domain adapters for agent/tool/workflow/policy/memory/execution
  profiles, plus declarative payloads for plugins/models/teams/runtime
  profiles; policy definitions compile to RFC-0023 Security Manager policy
  callbacks and never bypass authorization or RFC-0012 execution isolation;
- boundary guards forbid capability modules from importing `ailh-dsl`, and
  RFC-0025 live-programming activation/rollback lifecycle remains owned by
  RFC-0025 change APIs.

Acceptance coverage lives in `t/dsl/rfc0014-tests.lisp` (`:ailh-dsl`), with
synchronized architecture, developer, system-inventory, package-dependency,
and roadmap documentation.

---

## 31. Future RFC Candidates

After RFC-0014 is completed, the following subsequent designs are recommended:

### RFC-0015: Persistence and Event Sourcing Substrate

Defines:

- Persistence Service (PostgreSQL default provider).
- Event Log.
- Event Sourcing.
- Transactional Outbox.
- Checkpoint Storage Primitives.
- Runtime Lease and Recovery Support Queries.
- Definition Snapshot Persistence.
- Idempotency.
- Reconciliation Storage.

Execution checkpoint/undo/recovery semantics are owned by RFC-0028.

### RFC-0016: Development Environment and REPL Integration

Defines:

- REPL-first development environment.
- Development/Staging/Production modes.
- Development sessions and bounded evaluation.
- Compile/load workflow boundaries.
- Remote REPL and development console integration.

Image lifecycle, Live Programming, and Runtime Introspection are owned by RFC-0025.

### RFC-0017: Agent Observability and Evaluation

Defines:

- Agent Trace.
- Model / Tool / Workflow Trace.
- Evaluation Framework.
- Regression Testing.
- Agent Quality Metrics.
- Memory Retrieval Evaluation.
- Cost and Latency Analysis.
- Runtime Diagnostics.

These RFCs should continue to follow the Definition Model and Lisp-native Programming Model of this document.
