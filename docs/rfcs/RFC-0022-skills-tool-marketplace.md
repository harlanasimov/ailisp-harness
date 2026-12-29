# RFC-0022: Agent Skills, Tool Discovery and Capability Marketplace

| Field | Value |
| --- | --- |
| RFC | 0022 |
| Title | Agent Skills, Tool Discovery and Capability Marketplace |
| Status | Draft |
| Implementation | Refactored |
| Category | Skills / Tools / Marketplace |
| Version | 0.2.0 |
| Depends On | RFC-0003, RFC-0004, RFC-0005, RFC-0008, RFC-0009, RFC-0012, RFC-0014, RFC-0015, RFC-0021, RFC-0023, RFC-0029 |
| Related RFCs | RFC-0001, RFC-0006, RFC-0011, RFC-0013, RFC-0016, RFC-0017, RFC-0018, RFC-0019, RFC-0020, RFC-0025, RFC-0028 |
| Target Runtime | Common Lisp / SBCL |
| Object Model | CLOS |
| Persistence | Persistence service/protocol (PostgreSQL is the initial default backend provider) |
| Created | 2026-12-22 |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition |

---

# 1. Abstract

This document defines the architecture for Agent Skills, Tool Discovery, and Capability Marketplace in AILisp Harness.

With the establishment of Agent Runtime, Multi-Agent Orchestration, and Durable Workflow, the system requires a standardized mechanism that enables Agents to discover, understand, select, compose, and use reusable capabilities.

These capabilities include:

- Tools: executable operation interfaces.
- Skills: reusable knowledge and operational specifications describing how to complete a class of tasks.
- Capability (`auth-capability`): the authorized scope of operations a Principal is permitted to perform (RFC-0023; execution constraints RFC-0012); distinct from Runtime Capability metadata (RFC-0029).
- Skill Packages: installable, versionable, distributable software packages of Skills.
- Tool Providers: local modules, plugins, or remote services that provide Tool implementations.
- Capability Bundles: composed and validated collections of capabilities.
- Marketplace: the mechanism for discovering, publishing, installing, updating, and distributing capabilities.

**Ownership boundary:** RFC-0022 owns the Agent-facing Skills, Tools, Tool Providers, Skill Packages, Capability Bundles, and Marketplace domain model. Generic runtime capability metadata, catalog queries, and provider candidate resolution are owned by RFC-0029. RFC-0004 is the sole Service Registry and Event System; RFC-0005 is the sole Profile/Bundle/Composition Manager, Composition Plan, Composition Lock Manifest, and activation authority; RFC-0008 owns plugin packaging, manifests, and Plugin Manager implementation; RFC-0003 owns plugin lifecycle semantics and the Effect pipeline/Scope/Context contracts; RFC-0023 owns authorization, identity, and trust; RFC-0024 owns governance; RFC-0012 owns execution isolation. RFC-0022 MUST NOT create a second generic capability registry, service registry, plugin lifecycle, runtime composition manager, or execution authorization path. Runtime composition and provider activation use RFC-0005, RFC-0008 packaging/Plugin Manager, and RFC-0003 lifecycle semantics; invocation uses RFC-0003 Effects and the RFC-0023 authorization path; RFC-0012 enforces execution isolation.

Numbering note: RFC-0022 consumes RFC-0029's generic capability contract even though RFC-0029 has a higher number; no cycle is introduced because RFC-0029 does not depend on RFC-0022.

This RFC establishes a unified capability management system that addresses the following questions:

1. How are Agent Skills defined and organized?
2. How are local, plugin, and remote Tools discovered uniformly?
3. How can an Agent dynamically select appropriate Skills and Tools based on task context?
4. How can multiple Skills, Tools, and Workflows be composed into reusable capabilities?
5. How are versions, dependencies, and compatibility of Skills and Tools managed?
6. How are Skills, Tools, and Capabilities prevented from being mis-authorized or used beyond their granted scope?
7. How are capability packages distributed, installed, updated, and revoked?
8. How are the quality, security, and trustworthiness of third-party Skills and Tools verified?
9. How is capability management integrated into Agent Runtime, Workflow Engine, and Developer Workbench?

The core design principles of this RFC:

> Skill describes how to complete a task, Tool provides callable operations, Capability determines what is permitted to execute, Workflow is responsible for organizing the execution process, and Marketplace is responsible for capability discovery and distribution.

These five concepts must maintain clear boundaries.

This RFC does not equate Skill with Tool, does not equate Tool Availability with Execution Authorization, and does not equate capability publication in the Marketplace with the system's security endorsement of that capability.

---

# 2. Motivation

## 2.1 Problems with Current Agent Capability Management

Common Agent systems typically organize capabilities as:

```text
Agent
  |
  +-- System Prompt
  |
  +-- Tool Definitions
  |
  +-- Function Calling
  |
  +-- External APIs
```

This pattern is suitable for simple Agents, but as the number of capabilities increases, several problems arise.

### Problem 1: Strong Coupling Between Capabilities and Agents

Different Agents may repeatedly implement similar capabilities:

- Web Research.
- Code Review.
- Document Analysis.
- Database Query.
- Financial Analysis.
- Software Development.

If each Agent independently maintains its own Prompts and Tool configurations, capabilities are difficult to reuse and upgrade uniformly.

### Problem 2: Confusion Between Tools and Skills

A Tool only provides an operation interface and typically cannot fully describe:

- When it should be used.
- How it should be used.
- What context is required before use.
- How to determine whether the execution result is correct.
- How to recover after failure.
- Whether human approval is required.

This information belongs to Skills or Workflows, not to the Tool itself.

### Problem 3: Tool Discovery Lacks a Unified Mechanism

Tools may come from:

- Local Lisp functions.
- Plugins.
- MCP Servers.
- Remote Workers.
- HTTP APIs.
- Browser Automation.
- User-installed extension packages.

Agents need to discover these tools uniformly, but discovering a tool must not directly grant execution permission.

### Problem 4: Capability Composition Lacks a Standard Model

A complete capability is typically composed of multiple parts:

```text
Technology Research Skill
    |
    +-- Web Search Tool
    |
    +-- Document Retrieval Tool
    |
    +-- Source Verification Tool
    |
    +-- Analysis Workflow
    |
    +-- Memory Retrieval
    |
    +-- Report Generation Skill
```

Unified management of composition, dependencies, versions, and compatibility is required.

### Problem 5: Capability Distribution Lacks Lifecycle Management

Third-party capability packages require:

- Manifest.
- Version.
- Dependency.
- Signature.
- Integrity Verification.
- Permission Declaration.
- Installation.
- Update.
- Uninstall.
- Revocation.

These capabilities cannot be accomplished solely by relying on ASDF or manually copying Lisp files.

---

# 3. Goals and Non-goals

## 3.1 Goals

RFC-0022 must implement:

1. A unified Skill Definition Model.
2. A unified Tool Definition Model.
3. A unified Tool Discovery Protocol.
4. Unified Capability Model Integration.
5. Version management for Skills and Tools.
6. Skill Dependency Resolution.
7. Tool Provider Discovery.
8. Dynamic Capability Selection.
9. Skill Composition.
10. Capability Bundle.
11. Marketplace Package Format.
12. Package Installation and Update.
13. Signature and Integrity Verification.
14. Permission Declaration and Validation.
15. Capability Revocation.
16. Skill Evaluation and Quality Metadata.
17. Agent Runtime Integration.
18. Workflow Integration.
19. Developer Workbench Integration.
20. Common Lisp-native DSL.

## 3.2 Non-goals

This RFC is not responsible for:

- Replacing the RFC-0023 Security Manager/authorization path or RFC-0012 execution isolation.
- Replacing the Effect pipeline, Scope, or governance contracts of RFC-0003/RFC-0024.
- Replacing the Service Registry or Event System of RFC-0004.
- Replacing the Profile/Bundle/Composition Manager, Composition Plan, or Composition Lock Manifest of RFC-0005.
- Replacing RFC-0003 Plugin Lifecycle semantics or RFC-0008 plugin packaging/Plugin Manager.
- Replacing the generic Capability Catalog/Query/Resolution of RFC-0029.
- Replacing the Definition Registry of RFC-0014.
- Replacing the Workflow Engine of RFC-0021.
- Replacing the Agent Runtime of RFC-0009.
- Providing a complete code sandbox.
- Guaranteeing that the content of third-party Skills is absolutely trustworthy.
- Guaranteeing that Tool Providers are always online.
- Implementing all Skills as executable Lisp Code.
- Forcing all Skills to be published through the public Marketplace.
- Treating Marketplace Ratings as security certification.
- Automatically granting all permissions declared by an installed package.

---

# 4. Core Concepts

## 4.1 Skill

A Skill is reusable task execution knowledge and behavioral specification.

A Skill describes how an Agent completes a certain class of tasks.

Typical content:

- Skill Name.
- Description.
- Instructions.
- Task Preconditions.
- Required Context.
- Recommended Tools.
- Workflow References.
- Input Schema.
- Output Schema.
- Examples.
- Constraints.
- Quality Criteria.
- Failure Handling.
- Security Requirements.

For example:

```text
Skill: Web Research

Purpose:
  Research a technical topic using reliable sources.

Instructions:
  1. Understand the research question.
  2. Search authoritative sources.
  3. Collect relevant documents.
  4. Verify important claims.
  5. Identify conflicting evidence.
  6. Produce a structured report.

Tools:
  - web-search
  - document-fetch
  - source-verification

Output:
  - research-report
  - source-list
  - confidence-assessment
```

A Skill itself does not necessarily have executable code.

It may be just structured instructions and knowledge, and it may also reference Tools, Workflows, or other Skills.

## 4.2 Tool

A Tool is an operation unit that can be called through a standard interface.

For example:

- `web-search`
- `read-file`
- `execute-python`
- `query-database`
- `send-email`
- `create-issue`
- `browser-navigate`

A Tool must have explicit:

- Name.
- Input Schema.
- Output Schema.
- Provider.
- Execution Contract.
- Side-effect Classification.
- Authorization Requirements.
- Timeout.
- Idempotency Semantics.
- Error Model.

A Tool is an operation interface; it is not responsible for describing the complete task strategy.

## 4.3 Authorization Capability (auth-capability)

An Authorization Capability (`auth-capability`) represents the scope of operations that a certain Principal is permitted to perform.

For example:

```text
Capability:
  Resource: workspace/project-a
  Actions:
    - read
    - write
  Constraints:
    - path-prefix: /reports
    - expires-at: ...
```

Authorization Capability (`auth-capability`) must follow RFC-0023; execution constraints follow RFC-0012. This is distinct from a Runtime Capability contract or catalog entry owned by RFC-0029. Skills and Tools may declare required permissions, but must not grant permissions themselves or create runtime capability metadata.

## 4.4 Tool Provider

A Tool Provider is the entity that actually provides the Tool implementation.

For example:

- Native Lisp Provider.
- Plugin Provider.
- MCP Provider.
- HTTP Provider.
- Remote Worker Provider.
- Browser Provider.

Tool Definition and Tool Provider must be separated.

The same Tool Contract may have multiple Provider implementations.

## 4.5 Skill Package

A Skill Package is a capability package that can be independently installed, upgraded, and distributed.

A Skill Package may contain:

- One or more Skills.
- Tool Definitions.
- Workflow Definitions.
- Policy Declarations.
- Resource Requirements.
- Documentation.
- Examples.
- Test Suites.
- Evaluation Datasets.
- Optional Code Artifacts.

A Skill Package is not equivalent to a Plugin Package.

A Skill Package is a capability distribution unit; a Plugin Package is a runtime extension and component lifecycle management unit.

A Skill Package may depend on one or more Plugin Packages.

## 4.6 Capability Bundle

A Capability Bundle is a declared and validated combination of capabilities.

For example:

```text
Software Engineering Bundle
    |
    +-- Code Research Skill
    |
    +-- Repository Analysis Skill
    |
    +-- Code Review Skill
    |
    +-- Git Tools
    |
    +-- Test Execution Tools
    |
    +-- Software Development Workflow
```

A Capability Bundle can serve as:

- Agent Capability Profile.
- Team Capability Profile.
- Workflow Capability Profile.
- Marketplace Distribution Unit.

A Capability Bundle is an Agent-facing Skill Capability Bundle (`skill-bundle`) distribution/selection unit: it declares Skills, Tools, Workflows, and permission requirements. It is not a Runtime Composition Bundle or Composition Plan/Lock owned by RFC-0005, and it is not a generic Capability Catalog or Service Registry. Runtime plugin/provider composition and activation MUST use the RFC-0005 Composition Manager; generic capability metadata and provider candidate resolution MUST use RFC-0029. A Capability Bundle never grants execution permission or authorization.

## 4.7 Marketplace

The Marketplace is a discovery and distribution service for Skills, Tool Packages, and Capability Bundles.

The Marketplace is responsible for:

- Catalog.
- Search.
- Metadata.
- Version.
- Dependency Information.
- Publisher Identity.
- Signature Information.
- Compatibility Information.
- Quality Metadata.
- Package Distribution.
- Revocation Information.

The Marketplace is not responsible for:

- Replacing the RFC-0023 Security Manager/authorization or RFC-0012 execution isolation.
- Replacing the RFC-0004 Service Registry/Event System, RFC-0029 Capability Catalog, or RFC-0005 Composition Manager.
- Registering runtime services or plugin lifecycle entries.
- Guaranteeing that all publishers are trustworthy.
- Directly executing Skills.
- Automatically granting authorization Capability or runtime permissions.

---

# 5. Architecture

Under the All-Plugin Architecture (RFC-0008), skill registry, tool
registry/executor, built-in tools, and MCP/LSP integrations are built-in core
plugin services (`:core/skills`, `:core/tool-registry`, `:core/tool-executor`,
`:core/builtin-tools`, `:core/mcp`, `:core/lsp`). The Marketplace, remote
providers, and installed skill/tool packages are extension plugins or
distribution packages composing through the same kernel lifecycle.

RFC-0022 owns only the Agent-facing Skill Registry, Tool Registry, Tool
Provider Registry, Skill Package catalog, and Marketplace catalog as domain
registries. The generic Capability Catalog, capability queries, and provider
candidate resolution are owned by RFC-0029 and derived from RFC-0004 Service
Registry, RFC-0008 plugin manifest/packaging metadata, RFC-0003 lifecycle state, and domain definition registries;
RFC-0022 MUST NOT define a second generic Capability Registry, Service Registry,
or provider resolver. Runtime plugin/provider composition uses RFC-0005
Composition Manager; authorization remains RFC-0023 and execution isolation remains RFC-0012, while
invocation passes through the RFC-0003 Effect pipeline/governance.

## 5.1 Architecture Overview

```text
+-------------------------------------------------------------+
|                 Capability Marketplace                      |
|                                                             |
|  Catalog      Search       Package Registry                 |
|  Publisher    Versioning   Signature Verification           |
|  Ratings      Provenance   Revocation Registry              |
+-------------------------------------------------------------+
|                 Package Management                          |
|                                                             |
|  Installer    Dependency Resolver    Update Manager         |
|  Validator    Integrity Checker      Uninstaller            |
+-------------------------------------------------------------+
|                 Capability Management                       |
|                                                             |
|  Skill Registry       Tool Registry                         |
|  Capability Catalog (RFC-0029)  Bundle Registry             |
|  Provider Registry    Discovery Index                        |
+-------------------------------------------------------------+
|                 Discovery and Selection                     |
|                                                             |
|  Skill Discovery      Tool Discovery                         |
|  Semantic Search      Contextual Ranking                     |
|  Compatibility Check  Capability Filtering                   |
+-------------------------------------------------------------+
|                 Composition Layer                           |
|                                                             |
|  Skill Composer       Tool Binding                           |
|  Workflow Binding     Capability Bundle Builder             |
+-------------------------------------------------------------+
|                 Agent Integration                            |
|                                                             |
|  Agent Runtime        Workflow Engine                       |
|  Multi-Agent          Model Gateway                          |
|  Memory               Tool Runtime                           |
+-------------------------------------------------------------+
|                 Security and Execution                       |
|                                                             |
|  Security Manager     Execution Service                     |
|  Capability Validation  Audit                               |
+-------------------------------------------------------------+
```

## 5.2 Architectural Layers

| Layer | Responsibility |
|---|---|
| Marketplace | Remote capability catalog and distribution |
| Package Manager | Installation, upgrade, uninstallation, and dependency resolution |
| Definition Registry | Skill/Tool/Bundle Definition management |
| Discovery Engine | Agent-facing discovery over Skill/Tool/Provider/Marketplace domain registries; generic runtime capability queries/resolution via RFC-0029 |
| Selection Engine | Rank, filter, and select Agent-facing Skills/Tools for the task context |
| Capability Bundle Builder | Compose Skills, Tools, and Workflows into Agent-facing bundles; runtime plugin/provider composition remains RFC-0005 |
| Permission Requirement Manager | Declare, bind, and validate authorization requirements (no authorization grant) |
| Agent Adapter | Expose capabilities to Agents |
| Security Manager | Final authorization |
| Execution Service | Concrete operation execution |

## 5.3 Local-first

The initial implementation should adopt a Local-first architecture:

- Skill Registry is provided by the local `:core/skills` core plugin service.
- Tool Registry and Tool Executor are provided by the local
  `:core/tool-registry` and `:core/tool-executor` core plugin services.
- Authorization Capability handling is provided through
  `:core/security-manager` service contracts and core plugin scopes (RFC-0023 authorization; RFC-0012 execution isolation).
- Generic runtime capability metadata/catalog queries and provider candidate
  resolution are provided through RFC-0029 over RFC-0004/RFC-0008 metadata;
  runtime provider composition/activation is provided by the RFC-0005
  Composition Manager and RFC-0008 Plugin Manager.
- Marketplace uses an optional remote service or extension plugin.
- Installed Skills do not depend on the Marketplace being online to be used.
- Local capabilities may be withheld from publication to the Marketplace.

The Marketplace is a capability distribution entry point, not a necessary dependency for every execution.

---

# 6. Skill Definition Model

## 6.1 Skill Definition

```lisp
(defclass skill-definition ()
  ((id
    :initarg :id
    :reader skill-id)

   (name
    :initarg :name
    :reader skill-name)

   (version
    :initarg :version
    :reader skill-version)

   (description
    :initarg :description
    :reader skill-description)

   (instructions
    :initarg :instructions
    :reader skill-instructions)

   (input-schema
    :initarg :input-schema
    :reader skill-input-schema)

   (output-schema
    :initarg :output-schema
    :reader skill-output-schema)

   (tool-references
    :initarg :tool-references
    :reader skill-tool-references)

   (workflow-references
    :initarg :workflow-references
    :reader skill-workflow-references)

   (dependencies
    :initarg :dependencies
    :reader skill-dependencies)

   (requirements
    :initarg :requirements
    :reader skill-requirements)

   (constraints
    :initarg :constraints
    :reader skill-constraints)

   (quality-criteria
    :initarg :quality-criteria
    :reader skill-quality-criteria)

   (metadata
    :initarg :metadata
    :reader skill-metadata)))
```

Skill Definition should follow the Definition Model and Versioning of RFC-0014.

## 6.2 Skill Metadata

Every Skill SHOULD declare:

```yaml
name: web-research
version: 1.2.0
description: Research topics using verifiable sources

category:
  - research
  - information-retrieval

tags:
  - web
  - source-verification
  - technical-research

inputs:
  topic:
    type: string
    required: true

outputs:
  report:
    type: artifact-reference

tools:
  - web-search
  - document-fetch

workflows:
  - research-and-verify

requirements:
  runtime: ">=0.1.0"

security:
  network-access: required
  filesystem-access: none

quality:
  test-suite: web-research-tests
```

This YAML only represents the logical structure. The formal Package Manifest must use the normalized data model defined by RFC-0022.

## 6.3 Skill Categories

A multi-level classification is recommended:

| Category | Examples |
|---|---|
| Research | Web Research, Technical Research |
| Software Engineering | Coding, Debugging, Code Review |
| Data | Data Analysis, ETL, Visualization |
| Knowledge | Summarization, Knowledge Extraction |
| Productivity | Document, Email, Task Management |
| Finance | Market Research, Financial Analysis |
| Security | Security Review, Threat Analysis |
| Operations | Deployment, Monitoring, Incident Response |
| Communication | Translation, Writing, Presentation |
| Workflow | Planning, Coordination, Project Management |

Category is used for retrieval and organization; it does not constitute a permission classification.

## 6.4 Skill Types

The following should be supported:

### Instruction Skill

Primarily consists of structured instructions and knowledge.

Does not require independent executable code.

### Tool-assisted Skill

Performs concrete operations through Tools.

### Workflow-backed Skill

References one or more RFC-0021 Workflows.

### Composite Skill

Composes other Skills, Tools, and Workflows.

### Executable Skill

Contains executable code or external programs.

Executable Skills must follow the isolation and execution requirements of RFC-0012.

### Adaptive Skill

Allows adjusting the execution strategy based on task results within a controlled range.

An Adaptive Skill must not modify its own security boundary, and must not bypass Definition Versioning.

---

# 7. Skill Lifecycle

## 7.1 Skill Definition Lifecycle

```text
DRAFT
  |
  v
VALIDATING
  |
  v
VALIDATED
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
  +----> REVOKED
  |
  +----> RETIRED
```

Exceptional states:

- `VALIDATION_FAILED`
- `REGISTRATION_FAILED`

## 7.2 Lifecycle Rules

- `DRAFT`: not yet validated.
- `VALIDATING`: performing Schema, Dependency, and Policy Validation.
- `VALIDATED`: structure and dependency validation passed.
- `REGISTERED`: registered in the local Registry.
- `ACTIVE`: permitted to be selected by the Discovery Engine.
- `DEPRECATED`: not recommended for new tasks.
- `DISABLED`: actively disabled by an administrator.
- `REVOKED`: revoked due to security or trust reasons.
- `RETIRED`: no longer maintained and no longer used.

`REVOKED` must have an explicit reason and an audit record.

Whether an already started Workflow continues execution must be determined based on the revocation reason and security policy.

A security revocation may require immediately stopping related execution.

## 7.3 Skill Versioning

Skills use Semantic Versioning:

```text
MAJOR.MINOR.PATCH
```

Rules:

- MAJOR: incompatible interface, behavior, or permission changes.
- MINOR: backward-compatible feature extensions.
- PATCH: backward-compatible bug fixes or content corrections.

Every published version must be immutable.

A Skill Definition update must generate a new version.

Running Agent Runs and Workflows must bind to a definite Skill Version and must not automatically change execution semantics due to local updates.

---

# 8. Tool Definition Model

## 8.1 Tool Definition

```lisp
(defclass tool-definition ()
  ((id
    :initarg :id
    :reader tool-id)

   (name
    :initarg :name
    :reader tool-name)

   (version
    :initarg :version
    :reader tool-version)

   (description
    :initarg :description
    :reader tool-description)

   (input-schema
    :initarg :input-schema
    :reader tool-input-schema)

   (output-schema
    :initarg :output-schema
    :reader tool-output-schema)

   (provider-id
    :initarg :provider-id
    :reader tool-provider-id)

   (operation
    :initarg :operation
    :reader tool-operation)

   (side-effect-class
    :initarg :side-effect-class
    :reader tool-side-effect-class)

   (idempotency
    :initarg :idempotency
    :reader tool-idempotency)

   (timeout
    :initarg :timeout
    :reader tool-timeout)

   (required-capabilities
    :initarg :required-capabilities
    :reader tool-required-capabilities)

   (security-profile
    :initarg :security-profile
    :reader tool-security-profile)

   (metadata
    :initarg :metadata
    :reader tool-metadata)))
```

## 8.2 Tool Contract

Every Tool must define:

- Stable Tool ID.
- Version.
- Input Schema.
- Output Schema.
- Provider Reference.
- Operation Contract.
- Error Contract.
- Timeout.
- Side-effect Classification.
- Idempotency Semantics.
- Authorization Requirements.

## 8.3 Side-effect Classification

Recommended:

| Classification | Description |
|---|---|
| `:read-only` | Does not modify external state |
| `:local-write` | Modifies the local workspace |
| `:external-write` | Modifies external systems |
| `:financial` | Has financial or monetary impact |
| `:destructive` | May cause irreversible data loss |
| `:administrative` | Modifies system or account administrative state |

Classification is risk metadata and does not replace the Policy Evaluation of RFC-0012.

## 8.4 Idempotency Classification

Supported:

- `:idempotent`
- `:idempotency-key-supported`
- `:non-idempotent`
- `:unknown`

A Tool marked `:unknown` must not be treated by the Workflow Engine as safely retryable.

## 8.5 Tool Provider Model

```lisp
(defclass tool-provider ()
  ((id
    :initarg :id
    :reader provider-id)

   (name
    :initarg :name
    :reader provider-name)

   (provider-type
    :initarg :provider-type
    :reader provider-type)

   (status
    :initarg :status
    :accessor provider-status)

   (capabilities
    :initarg :capabilities
    :reader provider-capabilities)

   (configuration
    :initarg :configuration
    :reader provider-configuration)

   (metadata
    :initarg :metadata
    :reader provider-metadata)))
```

Provider Types:

- `:native`
- `:plugin`
- `:mcp`
- `:http`
- `:remote-worker`
- `:browser`
- `:external-service`

---

# 9. Tool Discovery Architecture

**Ownership boundary:** Tool Discovery in RFC-0022 is Agent-facing domain discovery over Skill/Tool/Tool Provider registries and Marketplace metadata. Generic runtime capability contracts, catalog queries, and provider candidate resolution belong to RFC-0029; service availability comes from RFC-0004, plugin packaging comes from RFC-0008, and plugin lifecycle semantics come from RFC-0003; runtime plugin/provider composition and activation belong to RFC-0005. Discovery returns candidate domain definitions and feasibility metadata only; it never grants authorization or bypasses RFC-0003 Effect/governance.

## 9.1 Discovery Goals

Tool Discovery needs to answer:

1. Which Tools are currently available?
2. Which Tools can complete the current task?
3. What are the inputs and outputs of a Tool?
4. Which Provider does the Tool come from?
5. Is the Tool healthy?
6. Is the Tool compatible with the current Runtime?
7. What Capability does the Tool require?
8. Does the current Agent have permission to call it?
9. Is there a more suitable alternative Tool?

## 9.2 Discovery Sources

Multiple discovery sources should be supported:

| Source | Description |
|---|---|
| Native Registry | Local Lisp Tools |
| Plugin Providers | RFC-0008 packaging/Plugin Manager, RFC-0003 lifecycle, and RFC-0004 service availability |
| MCP Registry | MCP Server Tools |
| Remote Worker Registry | RFC-0018 Workers |
| HTTP Catalog | External API Catalogs |
| Marketplace | Published Tool Packages |
| User Workspace | User-private Tools |
| Runtime Built-ins | System built-in Tools |

All sources must ultimately be normalized into a unified Tool Definition.

## 9.3 Discovery Pipeline

```text
Discovery Request
      |
      v
Collect Candidate Tools
      |
      v
Normalize Tool Definitions
      |
      v
Filter by Task Compatibility
      |
      v
Filter by Runtime Compatibility
      |
      v
Filter by Availability
      |
      v
Filter by Authorization Requirement Feasibility
      |
      v
Rank Candidates
      |
      v
Return Domain Discovery Results
      |
      v
RFC-0003 Effect Pipeline + RFC-0023 Authorization at Invocation
```

Important rule:

**Discovery only means candidate capabilities have been found; it does not mean execution authorization has been obtained.**

## 9.4 Discovery Request

```lisp
(defclass tool-discovery-request ()
  ((query
    :initarg :query
    :reader discovery-query)

   (task-context
    :initarg :task-context
    :reader discovery-task-context)

   (required-input-schema
    :initarg :required-input-schema
    :reader discovery-input-schema)

   (required-output-schema
    :initarg :required-output-schema
    :reader discovery-output-schema)

   (constraints
    :initarg :constraints
    :reader discovery-constraints)

   (provider-filter
    :initarg :provider-filter
    :reader discovery-provider-filter)

   (limit
    :initarg :limit
    :reader discovery-limit)))
```

## 9.5 Discovery Result

```lisp
(defclass tool-discovery-result ()
  ((tool-definition
    :initarg :tool-definition
    :reader discovered-tool)

   (provider
    :initarg :provider
    :reader discovered-provider)

   (relevance-score
    :initarg :relevance-score
    :reader discovery-relevance)

   (compatibility
    :initarg :compatibility
    :reader discovery-compatibility)

   (availability
    :initarg :availability
    :reader discovery-availability)

   (permission-requirements
    :initarg :permission-requirements
    :reader discovery-permission-requirements)

   (warnings
    :initarg :warnings
    :reader discovery-warnings)))
```

A Discovery Result must not interpret `permission-requirements` as an already granted Capability.

## 9.6 Discovery APIs

These APIs are Agent-facing domain discovery APIs. Generic runtime capability queries/provider resolution APIs are defined by RFC-0029; runtime composition APIs belong to RFC-0005.

```lisp
(defgeneric discover-tools
    (registry request))

(defgeneric discover-skills
    (registry request))

(defgeneric discover-providers
    (registry request))

(defgeneric normalize-tool-definition
    (provider external-definition))

(defgeneric inspect-tool-provider
    (provider))

(defgeneric check-tool-availability
    (provider tool))

(defgeneric rank-discovery-results
    (engine request candidates))
```

---

# 10. Skill Discovery and Selection

## 10.1 Skill Discovery

Skill Discovery finds candidate Skills based on task goals, context, and constraints.

For example:

```text
Task:
  Analyze a technical architecture and produce a report.

Candidate Skills:
  - technical-research
  - architecture-analysis
  - source-verification
  - technical-writing
```

## 10.2 Discovery Methods

Supported:

### Metadata Search

Search based on name, description, category, tags, and dependencies.

### Lexical Search

Based on full-text retrieval, keywords, and inverted indexes.

### Semantic Search

Uses Embeddings to retrieve semantically related Skills.

### Hybrid Search

Combines Metadata, Lexical, and Semantic Retrieval.

### Contextual Search

Filters candidate Skills based on Agent Role, Workflow Step, Task Context, and historical execution outcomes.

Semantic retrieval and hybrid retrieval may use the Memory Retrieval infrastructure of RFC-0013, but the Skill Registry must maintain an independent authoritative data model.

## 10.3 Skill Selection

Skill Selection should not rely solely on the model's subjective judgment.

The following dimensions are recommended:

| Dimension | Description |
|---|---|
| Task Relevance | Degree of relevance to the current task |
| Functional Coverage | Whether it covers the target task |
| Runtime Compatibility | Compatibility with the current Runtime |
| Dependency Availability | Whether dependencies are satisfied |
| Tool Availability | Whether required Tools are available |
| Quality Evidence | Test and evaluation results |
| Trust Level | Trust status of Publisher and Package |
| Cost | Execution cost |
| Latency | Expected latency |
| Capability Fit | Whether required permissions are within the allowed range |

## 10.4 Selection Policy

The Selection Engine may generate a ranking of candidate capabilities.

However, the final selection must satisfy:

- Skill is Active.
- Definition Version is valid.
- Dependencies Resolved.
- Runtime Compatible.
- Required Tool is available.
- Capability Requirements can be satisfied.
- Security Policy does not reject it.

If no capability meets the conditions, an explicit `:no-compatible-capability` should be returned; a substitute Tool with broader permissions must not be automatically selected in order to complete the task.

## 10.5 Selection API

```lisp
(defgeneric select-skills
    (selector task-context candidates))

(defgeneric evaluate-skill-fit
    (selector skill task-context))

(defgeneric validate-skill-compatibility
    (validator skill runtime-context))

(defgeneric resolve-skill-requirements
    (resolver skill context))
```

---

# 11. Skill Composition and Capability Graph

**Ownership boundary:** Skill composition and Capability Graph are Agent-facing domain composition over Skills, Tools, Workflows, and Capability Bundles. They are not runtime plugin composition: RFC-0005 Composition Manager remains the sole owner of Profiles, Bundles, Composition Plan, Composition Lock Manifest, activation order, and profile switching. Generic provider capability resolution delegates to RFC-0029; composition output here is a domain bundle/dependency lock/tool-binding plan, not a runtime Composition Plan/Lock.

## 11.1 Composition Model

A complex capability may be composed of multiple Skills, Tools, Workflows, and Capability References.

```text
Software Research Capability
    |
    +-- Research Skill
    |      |
    |      +-- Web Search Tool
    |      +-- Document Fetch Tool
    |
    +-- Verification Skill
    |      |
    |      +-- Source Verification Tool
    |
    +-- Analysis Workflow
    |
    +-- Reporting Skill
```

The Agent-facing Capability Bundle Builder is responsible for:

- Resolving Skill/Tool/Workflow domain dependencies.
- Checking version constraints.
- Checking circular references.
- Checking interface compatibility.
- Checking authorization requirement declarations (without granting them).
- Building the domain capability dependency graph.
- Generating an Agent-facing Capability Bundle/Profile declaration.

Runtime plugin/provider composition and activation MUST be handed to RFC-0005; provider candidate resolution uses RFC-0029 and RFC-0003/RFC-0008 lifecycle state.

## 11.2 Capability Bundle

This is an Agent-facing Skill Capability Bundle (`skill-bundle`), not an RFC-0005 Runtime Composition Bundle, Composition Plan, or Composition Lock Manifest.

```lisp
(defclass capability-bundle ()
  ((id
    :initarg :id
    :reader bundle-id)

   (name
    :initarg :name
    :reader bundle-name)

   (version
    :initarg :version
    :reader bundle-version)

   (skills
    :initarg :skills
    :reader bundle-skills)

   (tools
    :initarg :tools
    :reader bundle-tools)

   (workflows
    :initarg :workflows
    :reader bundle-workflows)

   (dependencies
    :initarg :dependencies
    :reader bundle-dependencies)

   (capability-requirements
    :initarg :capability-requirements
    :reader bundle-capability-requirements)

   (constraints
    :initarg :constraints
    :reader bundle-constraints)

   (metadata
    :initarg :metadata
    :reader bundle-metadata)))
```

## 11.3 Composition Rules

Composition must validate:

1. Whether Skill Dependencies are satisfied.
2. Whether Tool Contracts are compatible.
3. Whether Workflow Input/Output match.
4. Whether Definition Versions are pinned.
5. Whether circular dependencies exist.
6. Whether duplicate or conflicting Tools exist.
7. Whether Capability Requirements can be satisfied.
8. Whether permission expansion exists.
9. Whether incompatible Runtime requirements exist.
10. Whether unacceptable security risks exist.

## 11.4 Capability Graph

A directed graph is recommended to represent capability dependency relationships.

Nodes:

- Skill.
- Tool.
- Workflow.
- Plugin.
- Provider.
- Capability Requirement.
- External Service.

Edges:

- `:depends-on`
- `:uses-tool`
- `:invokes-workflow`
- `:provided-by`
- `:requires-capability`
- `:compatible-with`
- `:replaces`
- `:conflicts-with`

Example:

```text
technical-research
       |
       +---- uses-tool ----> web-search
       |
       +---- uses-tool ----> document-fetch
       |
       +---- depends-on ---> source-verification
       |
       +---- invokes ------> research-workflow
```

The Capability Graph is a dependency and relationship model and should not replace the general Knowledge Graph of RFC-0013.

## 11.5 Composition Output

The Capability Bundle Builder outputs:

- Resolved Agent-facing Bundle.
- Immutable Domain Dependency Lock (Skill/Tool/Bundle versions).
- Tool Binding Plan.
- Workflow References.
- Authorization Requirement Set.
- Security Assessment.
- Compatibility Report.

Composition results must preserve the version and content Hash. They are domain composition artifacts; runtime Composition Plan/Composition Lock Manifest and activation remain RFC-0005 Composition Manager outputs.

---

# 12. Capability and Permission Integration

## 12.1 Core Principles

This RFC does not create a second authorization system or a second runtime capability registry.

RFC-0023 owns the authorization authority; RFC-0012 owns execution isolation; RFC-0003 defines the guarded Effect pipeline and Scope/governance boundaries. RFC-0004 is the sole Service Registry; RFC-0005 is the sole runtime composition authority; RFC-0003 owns plugin lifecycle semantics; RFC-0008 owns plugin packaging/Plugin Manager; RFC-0029 owns generic capability metadata/catalog/query/resolution.

Skills, Tools, and Bundles may only declare permission requirements; they cannot create authorization, runtime permissions, or service registrations on their own. Execution always routes through RFC-0003 Effects, RFC-0023 authorization, and RFC-0012 execution isolation.

## 12.2 Permission Declaration

Every Tool must declare the required scope of operations.

For example:

```lisp
(define-tool read-project-file
  (:input read-file-schema)

  (:capabilities
   (:resource workspace/project-a)
   (:actions :read)
   (:constraints
    (:path-prefix "/src"))))
```

This declaration only represents the Tool's minimum permission requirements; it does not mean the Runtime has granted these permissions.

## 12.3 Capability Requirement

```lisp
(defclass capability-requirement ()
  ((resource
    :initarg :resource
    :reader requirement-resource)

   (actions
    :initarg :actions
    :reader requirement-actions)

   (constraints
    :initarg :constraints
    :reader requirement-constraints)

   (risk-level
    :initarg :risk-level
    :reader requirement-risk-level)

   (required
    :initarg :required
    :reader requirement-required)))
```

## 12.4 Authorization Feasibility Analysis

Authorization Feasibility Analysis compares:

- The current Principal's authorization Capability (`auth-capability`).
- Skill Requirements.
- Tool Requirements.
- Workflow Requirements.
- Execution Profile.
- Runtime Policy.

It only provides feasibility analysis and is distinct from RFC-0029 generic capability/provider resolution. Final authorization is determined by the RFC-0023 Security Manager.

## 12.5 Least Privilege

Capability composition must not simply merge all permissions.

For example:

```text
Skill A:
  Read /workspace/project-a

Skill B:
  Write /workspace/project-a/reports

Bundle:
  Allowed Scope = Explicitly Delegated Scope
```

A Bundle must not automatically merge the permissions of all its members into a broader Capability.

At execution time, the minimum permission should be determined again based on the specific Step and Activity.

## 12.6 Capability Delegation

When an Agent delegates a Skill or Tool to a child Agent, permissions follow RFC-0012:

```text
Child Capability
    <= Parent Capability
    ∩ Delegation Policy
    ∩ Target Policy
    ∩ Runtime Policy
```

Referencing and propagating a Skill is not equivalent to propagating Capability.

## 12.7 Dynamic Tool Authorization

Tool Invocation must go through:

```text
Agent Requests Tool
        |
        v
Tool Registry Lookup
        |
        v
Input Validation
        |
        v
Authorization Feasibility Analysis
        |
        v
Security Manager
        |
        v
Policy Evaluation
        |
        v
Authorization Decision
        |
        v
Tool Runtime
        |
        v
Execution Service (if required)
```

Agents are prohibited from directly calling the underlying implementation of a Tool Provider to bypass the above process.

## 12.8 Revocation

When a Capability is revoked:

- New Tool Invocations must re-check permissions.
- Queued operations that have not yet executed must be re-authorized.
- Operations currently executing are handled according to the cancellation and recovery rules of RFC-0012.
- Completed operations retain audit records.
- Long-running Workflows must re-check permissions.
- Relying solely on the permission snapshot taken at startup is not allowed.

---

# 13. Skill Execution Model

## 13.1 Skill Is Not an Execution Engine

A Skill mainly provides task guidance.

Skill execution must be handled by the Agent Runtime or Workflow Engine.

```text
Task
  |
  v
Skill Discovery
  |
  v
Skill Selection
  |
  v
Skill Loading
  |
  v
Context Assembly
  |
  v
Agent Runtime
  |
  +----> Tool Invocation
  |
  +----> Workflow Execution
  |
  +----> Memory Retrieval
  |
  v
Result Validation
```

## 13.2 Skill Loading

Skill Loading requires:

1. Retrieve the Skill Definition.
2. Validate the version and status.
3. Validate Package Integrity.
4. Check Dependencies.
5. Check Runtime Compatibility.
6. Retrieve Instructions.
7. Resolve Tool References.
8. Check Capability Requirements.
9. Build the Skill Context.
10. Add Skill Metadata to the Agent Context.

## 13.3 Context Injection

Skill Instructions should not be added to the Agent Prompt without limit.

The Context Builder should decide what content to load based on the following:

- Task Relevance.
- Skill Priority.
- Token Budget.
- Instruction Length.
- Required Constraints.
- Tool Availability.

Based on these factors, the Context Builder decides what content to load.

Skill content should be treated as reference instructions with an explicit source marker and should not override Runtime System Policy.

## 13.4 Skill Context Object

```lisp
(defclass skill-context ()
  ((skill-id
    :initarg :skill-id
    :reader skill-context-id)

   (skill-version
    :initarg :skill-version
    :reader skill-context-version)

   (instructions
    :initarg :instructions
    :reader skill-context-instructions)

   (available-tools
    :initarg :available-tools
    :reader skill-context-tools)

   (workflow-references
    :initarg :workflow-references
    :reader skill-context-workflows)

   (constraints
    :initarg :constraints
    :reader skill-context-constraints)

   (source-reference
    :initarg :source-reference
    :reader skill-context-source)

   (metadata
    :initarg :metadata
    :reader skill-context-metadata)))
```

## 13.5 Skill Execution Result

Skill execution results should record:

- Skill ID.
- Skill Version.
- Agent Run ID.
- Workflow ID (if applicable).
- Tool References.
- Input Reference.
- Output Reference.
- Execution Duration.
- Token Usage.
- Error.
- Evaluation Reference.

These records are used for subsequent quality analysis and capability selection optimization.

---

# 14. Tool Binding and Runtime Integration

## 14.1 Tool Binding

Tool Binding associates a logical Tool Definition with an actual Provider implementation.

For example:

```text
Logical Tool:
  web-search

Provider Candidates:
  - native-web-provider
  - mcp-search-provider
  - remote-search-worker
```

Binding must consider:

- Contract Compatibility.
- Provider Availability.
- Runtime Compatibility.
- Security Requirements.
- Cost.
- Latency.
- Reliability.
- Data Residency.
- Network Restrictions.

## 14.2 Tool Binding Object

```lisp
(defclass tool-binding ()
  ((tool-id
    :initarg :tool-id
    :reader binding-tool-id)

   (tool-version
    :initarg :tool-version
    :reader binding-tool-version)

   (provider-id
    :initarg :provider-id
    :reader binding-provider-id)

   (provider-version
    :initarg :provider-version
    :reader binding-provider-version)

   (contract-hash
    :initarg :contract-hash
    :reader binding-contract-hash)

   (status
    :initarg :status
    :accessor binding-status)

   (configuration-reference
    :initarg :configuration-reference
    :reader binding-configuration-reference)))
```

## 14.3 Provider Selection

When multiple Tool Providers exist for the same Tool, the following domain binding policies may be used. Generic provider capability candidate resolution belongs to RFC-0029; runtime plugin/provider composition and activation belong to RFC-0005/RFC-0008; Tool invocation still requires RFC-0003 Effect handling, RFC-0023 authorization, and RFC-0012 execution isolation.

- Static Binding.
- Preferred Provider.
- Priority-based Selection.
- Health-aware Selection.
- Cost-aware Selection.
- Policy-constrained Selection.

A Provider must not have its data security, permission, and isolation requirements ignored merely because it is cheaper or faster.

## 14.4 Provider Health

A Provider should provide:

```lisp
(defgeneric provider-health
    (provider))

(defgeneric provider-capabilities
    (provider))

(defgeneric provider-tool-catalog
    (provider))

(defgeneric bind-tool-provider
    (registry tool provider))

(defgeneric unbind-tool-provider
    (registry tool provider))
```

When a Provider is unhealthy, the Discovery Engine may lower its ranking or exclude it, but must not modify the security requirements of the Tool.

---

# 15. Skill Package Format

## 15.1 Package Structure

Recommended directory structure:

```text
web-research/
  |
  +-- skill.yaml
  |
  +-- README.md
  |
  +-- CHANGELOG.md
  |
  +-- LICENSE
  |
  +-- skills/
  |     |
  |     +-- web-research.yaml
  |     +-- source-verification.yaml
  |
  +-- tools/
  |     |
  |     +-- web-search.yaml
  |     +-- document-fetch.yaml
  |
  +-- workflows/
  |     |
  |     +-- research-workflow.yaml
  |
  +-- schemas/
  |     |
  |     +-- research-input.json
  |     +-- research-output.json
  |
  +-- policies/
  |     |
  |     +-- capability-requirements.yaml
  |
  +-- tests/
  |     |
  |     +-- skill-tests.yaml
  |
  +-- evaluations/
  |     |
  |     +-- evaluation-dataset.jsonl
  |
  +-- examples/
  |
  +-- assets/
```

The above is a logical directory structure. The actual Package may use ZIP, TAR, or a content-addressed Artifact Store.

## 15.2 Manifest

`skill.yaml` example:

```yaml
manifest_version: "1"

package:
  id: "org.example.web-research"
  name: "Web Research"
  version: "1.2.0"
  type: "skill-package"

publisher:
  id: "org.example"
  name: "Example Publisher"

compatibility:
  harness: ">=0.1.0"
  runtime: ">=0.1.0"

contents:
  skills:
    - skills/web-research.yaml
    - skills/source-verification.yaml

  tools:
    - tools/web-search.yaml
    - tools/document-fetch.yaml

  workflows:
    - workflows/research-workflow.yaml

dependencies:
  plugins:
    - id: "ailisp-harness.web-provider"
      version: "^1.0.0"

  skills: []

security:
  execution:
    requires-external-execution: false

  network:
    required: true

  filesystem:
    required: false

  secrets:
    required: false

tests:
  required: true
  suite: tests/skill-tests.yaml
```

The Manifest must pass Schema Validation.

## 15.3 Package Identity

Every Package must have:

- Stable Package ID.
- Version.
- Publisher ID.
- Manifest Hash.
- Content Hash.
- Signature Reference.
- Compatibility Range.

Package IDs should use reverse domain names or other stable namespaces.

For example:

```text
org.example.web-research
com.acme.code-review
io.company.data-analysis
```

## 15.4 Package Integrity

Before installation, the following must be verified:

1. Manifest Schema.
2. Package Hash.
3. Signature.
4. Publisher Identity.
5. Dependency Constraints.
6. File Path Safety.
7. Archive Extraction Limits.
8. Content Integrity.

Package extraction must prevent:

- Path Traversal.
- Symbolic Link Escape.
- Archive Bomb.
- File Overwrite.
- Unexpected File Writes.

---

# 16. Package Dependency Management

## 16.1 Dependency Types

Supported:

- Skill Dependency.
- Tool Dependency.
- Workflow Dependency.
- Plugin Dependency.
- Runtime Dependency.
- Model Provider Dependency.
- External Service Dependency.

## 16.2 Version Constraints

SemVer Ranges are supported:

```text
1.2.3
^1.2.0
~1.2.0
>=1.0.0 <2.0.0
```

Dependency resolution must generate a complete Dependency Lock.

## 16.3 Dependency Resolver

```lisp
(defgeneric resolve-package-dependencies
    (resolver package constraints))

(defgeneric validate-package-dependencies
    (resolver package lock))

(defgeneric build-dependency-lock
    (resolver package))

(defgeneric detect-dependency-conflicts
    (resolver packages))
```

## 16.4 Dependency Conflict

Conflicts include:

- Version Conflict.
- Package ID Conflict.
- Tool Contract Conflict.
- Runtime Compatibility Conflict.
- Security Requirement Conflict.
- Circular Dependency.
- Conflicting Capability Requirements.

The Resolver must report the source of the conflict and the dependency path.

Conflicts must not be resolved through silent upgrading, downgrading, or replacing critical dependencies.

## 16.5 Dependency Lock

After installation completes, an immutable Lock File should be generated.

Example:

```yaml
lock_version: "1"

root:
  id: "org.example.web-research"
  version: "1.2.0"
  hash: "sha256:..."

dependencies:
  - id: "ailisp-harness.web-provider"
    version: "1.1.0"
    hash: "sha256:..."

resolved_at: "2026-12-22T00:00:00Z"
```

Production environments should use the Lock File to reconstruct a consistent capability environment.

---

# 17. Marketplace Architecture

## 17.1 Marketplace Components

The Marketplace may consist of the following components:

```text
Marketplace
    |
    +-- Catalog Service
    |
    +-- Search Service
    |
    +-- Package Registry
    |
    +-- Publisher Registry
    |
    +-- Version Registry
    |
    +-- Signature Service
    |
    +-- Revocation Registry
    |
    +-- Quality Metadata
    |
    +-- Download Service
```

## 17.2 Marketplace Types

Three types of Marketplaces are supported:

### Public Marketplace

A public capability catalog; any Publisher that complies with the publishing rules may apply to publish.

### Private Marketplace

A private capability catalog for internal use by an enterprise, organization, or team.

### Local Marketplace

A capability repository on the local filesystem or a local area network.

The initial version must support Local Marketplace and Private Registry.

Public Marketplace may be implemented later.

## 17.3 Marketplace Catalog

The Catalog contains at least:

- Package ID.
- Name.
- Description.
- Version.
- Publisher.
- Category.
- Tags.
- Compatibility.
- Dependencies.
- Required Capabilities.
- Signature Status.
- Test Status.
- Quality Metadata.
- Release Date.
- Revocation Status.

## 17.4 Marketplace Search

Supported:

- Name Search.
- Category Search.
- Tag Search.
- Publisher Search.
- Version Search.
- Compatibility Search.
- Capability Requirement Search.
- Semantic Search.
- Quality Filter.

## 17.5 Marketplace Trust

The following information in the Marketplace must be clearly distinguished:

- Publisher Identity.
- Package Signature.
- Package Integrity.
- Security Review.
- Test Evidence.
- Community Rating.
- Runtime Compatibility.

Package signing only proves the integrity and identity association between the published content and the signing subject; it does not prove code safety or behavioral correctness.

Community ratings cannot replace security verification.

## 17.6 Marketplace APIs

Recommended interfaces:

```lisp
(defgeneric search-marketplace
    (marketplace query))

(defgeneric find-marketplace-package
    (marketplace package-id version))

(defgeneric download-package
    (marketplace package-reference))

(defgeneric verify-package-signature
    (verifier package))

(defgeneric verify-package-integrity
    (verifier package))

(defgeneric publish-package
    (publisher package))

(defgeneric revoke-package
    (marketplace package-reference reason))
```

The Marketplace network protocol may use an HTTP API; the specific protocol is defined by a subsequent Marketplace API Specification.

---

# 18. Installation, Update and Uninstallation

## 18.1 Installation Pipeline

```text
Package Discovery
       |
       v
Download Package
       |
       v
Verify Signature
       |
       v
Verify Integrity
       |
       v
Validate Manifest
       |
       v
Resolve Dependencies
       |
       v
Validate Compatibility
       |
       v
Security Assessment
       |
       v
Request Approval (if required)
       |
       v
Install Package
       |
       v
Register Definitions
       |
       v
Run Tests
       |
       v
Activate Package
```

## 18.2 Installation Rules

The installation process must distinguish between:

- Downloaded.
- Verified.
- Installed.
- Registered.
- Activated.

Download does not mean installation.

Installation does not mean activation.

Activation does not mean granting all declared permissions.

## 18.3 Package Installation Object

```lisp
(defclass package-installation ()
  ((id
    :initarg :id
    :reader installation-id)

   (package-id
    :initarg :package-id
    :reader installation-package-id)

   (version
    :initarg :version
    :reader installation-version)

   (content-hash
    :initarg :content-hash
    :reader installation-content-hash)

   (status
    :initarg :status
    :accessor installation-status)

   (dependency-lock
    :initarg :dependency-lock
    :reader installation-dependency-lock)

   (installed-at
    :initarg :installed-at
    :reader installation-installed-at)

   (activated-at
    :initarg :activated-at
    :accessor installation-activated-at)

   (metadata
    :initarg :metadata
    :reader installation-metadata)))
```

## 18.4 Update Strategy

Supported:

- Patch Update.
- Minor Update.
- Major Update.
- Security Update.
- Manual Update.
- Policy-controlled Automatic Update.

By default, production environments do not automatically install unverified Major Updates.

## 18.5 Update Pipeline

```text
Check New Version
      |
      v
Compare Manifest
      |
      v
Resolve Dependencies
      |
      v
Check Breaking Changes
      |
      v
Run Compatibility Tests
      |
      v
Security Assessment
      |
      v
Create New Installation
      |
      v
Validate New Definitions
      |
      v
Activate New Version
      |
      v
Retain Previous Version
```

Updates should preferentially adopt New Version Installation + Controlled Activation.

A version currently in use by an Active Agent Run or Workflow must not be directly overwritten.

## 18.6 Uninstallation

Uninstallation must check:

- Whether other Packages depend on it.
- Whether any Active Workflow references it.
- Whether any Agent Definition references it.
- Whether any Tool Binding references it.
- Whether any Activity is currently executing.
- Whether any pending recovery tasks exist.

During uninstallation, the package should first be deactivated, then unregistered, and finally its resources cleaned up.

Historical execution records and audit records must not be deleted due to Package uninstallation.

---

# 19. Security and Supply Chain

## 19.1 Threat Model

Must defend against:

- Malicious Skill Instructions.
- Prompt Injection.
- Malicious Tool Provider.
- Package Tampering.
- Dependency Confusion.
- Typosquatting.
- Publisher Key Compromise.
- Credential Exfiltration.
- Data Exfiltration.
- Supply Chain Attack.
- Unauthorized Capability Escalation.
- Tool Schema Manipulation.
- Malicious Update.
- Runtime Code Injection.

## 19.2 Trust Levels

The following trust levels are recommended:

| Level | Meaning |
|---|---|
| `:unverified` | Source not yet verified |
| `:integrity-verified` | Integrity verified |
| `:publisher-verified` | Publisher identity verified |
| `:reviewed` | Passed a designated review process |
| `:organization-approved` | Approved by organization administrators |
| `:revoked` | Revoked |

These levels are trust metadata and do not automatically constitute execution permission.

## 19.3 Package Signing

Recommended:

- Ed25519 or an equally secure signing mechanism.
- SHA-256 or a stronger content Hash.
- Publisher Key Registry.
- Key Rotation.
- Key Revocation.
- Signature Timestamp.
- Manifest Hash Binding.

The signature should bind the Package Content Hash and the Manifest.

## 19.4 Executable Skill Security

Executable Skills must follow RFC-0012.

Arbitrary Lisp Code in a third-party Skill is prohibited from being loaded directly into the production Lisp Image.

If a Package contains:

- Common Lisp Code.
- Python.
- Shell.
- Native Binary.
- Browser Script.

It must enter a controlled execution environment according to the execution type.

Plain-text Skill Instructions are also untrusted input and must resist Prompt Injection and instruction override.

## 19.5 Skill Instruction Security

Skill Instructions must be treated as externally provided task guidance content, not as system security policy.

The following must be followed:

1. A Skill must not override System Policy.
2. A Skill must not grant Capability.
3. A Skill must not bypass Tool Authorization.
4. A Skill must not request the disclosure of Secrets.
5. A Skill must not modify the security constraints of the Agent Runtime.
6. A Skill must not elevate external content into trusted instructions.
7. A Skill must not evade Human Approval through hidden instructions.
8. Skill content and execution provenance must be auditable.

## 19.6 Tool Provider Security

A Tool Provider must:

- Use an explicit identity.
- Have explicit capability declarations.
- Undergo Runtime Compatibility Validation.
- Have an independent health status.
- Use least privilege.
- Pass through the Security Manager.
- Support auditing.
- Not arbitrarily expand its execution scope.

## 19.7 Dependency Security

The Package Dependency Resolver should support:

- Dependency Lock.
- Hash Pinning.
- Publisher Verification.
- Revocation Check.
- Known Vulnerability Metadata.
- Dependency Conflict Detection.
- Transitive Dependency Inspection.

Because a Package has been signed, its transitive dependencies must not be assumed trustworthy.

## 19.8 Runtime Revocation

When a Package or Provider is revoked:

- Block new Discovery.
- Block new Binding.
- Block new Invocation.
- Check Active Workflows.
- Stop or isolate related execution according to risk.
- Record audit events.
- Notify affected Agents and Runtimes.

---

# 20. Quality, Evaluation and Trust Evidence

## 20.1 Quality Model

Skills and Tools should provide verifiable quality evidence.

Recommended metrics:

- Contract Test Pass Rate.
- Unit Test Pass Rate.
- Integration Test Pass Rate.
- Behavior Evaluation.
- Reliability.
- Error Rate.
- Latency.
- Cost.
- Security Test Results.
- Compatibility Coverage.
- Maintenance Status.

## 20.2 Quality Metadata

```lisp
(defclass capability-quality-report ()
  ((package-id
    :initarg :package-id
    :reader quality-package-id)

   (package-version
    :initarg :package-version
    :reader quality-package-version)

   (test-suite-reference
    :initarg :test-suite-reference
    :reader quality-test-suite)

   (evaluation-reference
    :initarg :evaluation-reference
    :reader quality-evaluation)

   (security-report-reference
    :initarg :security-report-reference
    :reader quality-security-report)

   (compatibility-report
    :initarg :compatibility-report
    :reader quality-compatibility-report)

   (generated-at
    :initarg :generated-at
    :reader quality-generated-at)))
```

## 20.3 Evaluation Integration

RFC-0017 is responsible for the Evaluation Framework.

RFC-0020 is responsible for testing and reliability verification.

RFC-0022 is responsible for associating these results with Skill/Tool/Package Versions.

Every quality report must be bound to a specific version and content Hash.

## 20.4 Trust and Ranking

Discovery Ranking may consider quality evidence and Publisher trust information.

However:

- A high rating does not imply high security.
- A high download count does not imply high reliability.
- A signature does not imply code safety.
- Passing tests does not imply the absence of malicious behavior.
- Organization approval does not imply that future versions are automatically trustworthy.

Quality, identity, integrity, and security review must be presented as independent dimensions.

---

# 21. Common Lisp DSL

## 21.1 Design Principles

The Skill and Tool DSLs must follow RFC-0014:

- Macro Expansion only builds Definitions.
- Does not perform external operations.
- Does not access Secrets.
- Does not connect to the network.
- Does not execute Tools.
- Does not automatically install Packages.
- Does not automatically grant authorization Capability or runtime permission.

## 21.2 define-skill

```lisp
(define-skill web-research
  (:version "1.2.0")

  (:description
   "Research topics using reliable and verifiable sources")

  (:category
   :research
   :information-retrieval)

  (:inputs
   ((topic :type string :required t)
    (depth :type keyword :default :normal)))

  (:outputs
   ((report :type artifact-reference)
    (sources :type list)))

  (:instructions
   "Identify authoritative sources."
   "Verify important claims."
   "Compare conflicting evidence."
   "Produce a structured report.")

  (:tools
   (web-search
    document-fetch
    source-verification))

  (:workflow
   research-and-verify)

  (:constraints
   (:require-source-verification t)
   (:no-unsupported-claims t)))
```

## 21.3 define-tool

```lisp
(define-tool web-search
  (:version "1.0.0")

  (:description
   "Search public web resources")

  (:provider
   :mcp
   :server web-search-server)

  (:input-schema web-search-input)

  (:output-schema web-search-output)

  (:side-effects
   :read-only)

  (:idempotency
   :idempotent)

  (:timeout "30s")

  (:capabilities
   (:network :public-web)))
```

## 21.4 define-capability-bundle

```lisp
(define-capability-bundle software-research
  (:version "1.0.0")

  (:skills
   web-research
   source-verification
   technical-analysis)

  (:tools
   web-search
   document-fetch)

  (:workflows
   research-and-verify)

  (:constraints
   (:max-concurrency 3)

   (:require-human-review
    :before-publication)))
```

## 21.5 define-tool-provider

```lisp
(define-tool-provider native-web-provider
  (:type :native)

  (:tools
   web-search
   document-fetch)

  (:health-check
   native-web-provider-health)

  (:compatibility
   :runtime ">=0.1.0"))
```

## 21.6 define-skill-package

```lisp
(define-skill-package web-research-package
  (:id "org.example.web-research")

  (:version "1.2.0")

  (:publisher "org.example")

  (:skills
   web-research
   source-verification)

  (:dependencies
   (:plugins
    ("ailisp-harness.web-provider" "^1.0.0")))

  (:tests
   web-research-test-suite))
```

## 21.7 define-discovery-policy

```lisp
(define-discovery-policy default-tool-discovery
  (:sources
   :native
   :plugin
   :mcp
   :remote-worker)

  (:ranking
   :relevance
   :compatibility
   :availability
   :quality)

  (:exclude
   :revoked
   :disabled
   :incompatible)

  (:max-results 20))
```

---

# 22. Common Lisp Runtime APIs

## 22.1 Skill Registry

Skill Registry is an RFC-0022 Agent-facing domain registry; it is not the RFC-0004 Service Registry or RFC-0029 generic Capability Catalog.

```lisp
(defgeneric register-skill
    (registry skill))

(defgeneric unregister-skill
    (registry skill-id version))

(defgeneric find-skill
    (registry skill-id version))

(defgeneric list-skills
    (registry filters))

(defgeneric activate-skill
    (registry skill))

(defgeneric deactivate-skill
    (registry skill))
```

## 22.2 Tool Registry

Tool Registry is an RFC-0022 Agent-facing domain registry; generic runtime capability metadata/catalog queries belong to RFC-0029.

```lisp
(defgeneric register-tool
    (registry tool))

(defgeneric unregister-tool
    (registry tool-id version))

(defgeneric find-tool
    (registry tool-id version))

(defgeneric list-tools
    (registry filters))

(defgeneric bind-tool
    (registry tool provider))

(defgeneric unbind-tool
    (registry tool provider))
```

## 22.3 Discovery Engine

Discovery Engine performs Agent-facing registry search/ranking. Generic capability contracts, queries, and provider candidate resolution are delegated to RFC-0029; runtime composition is delegated to RFC-0005.

```lisp
(defgeneric discover-skills
    (engine request))

(defgeneric discover-tools
    (engine request))

(defgeneric discover-capability-bundles
    (engine request))

(defgeneric select-skill
    (engine task-context candidates))

(defgeneric select-tool
    (engine task-context candidates))
```

## 22.4 Capability Bundle Builder

This is the Agent-facing domain bundle builder. It does not replace the RFC-0005 Composition Manager or produce RFC-0005 Composition Plans/Lock Manifests.

```lisp
(defgeneric compose-capabilities
    (engine components))

(defgeneric validate-capability-composition
    (engine composition))

(defgeneric resolve-capability-dependencies
    (engine composition))

(defgeneric build-capability-bundle
    (engine composition))
```

## 22.5 Package Manager

```lisp
(defgeneric discover-package
    (manager package-reference))

(defgeneric download-package
    (manager package-reference))

(defgeneric verify-package
    (manager package))

(defgeneric install-package
    (manager package))

(defgeneric activate-package
    (manager installation))

(defgeneric update-package
    (manager installation target-version))

(defgeneric uninstall-package
    (manager installation))

(defgeneric package-status
    (manager package-id))
```

---

# 23. Conditions and Restarts

## 23.1 Conditions

Recommended definitions:

```lisp
(define-condition capability-error (error) ())

(define-condition skill-definition-invalid
    (capability-error) ())

(define-condition skill-not-found
    (capability-error) ())

(define-condition skill-version-conflict
    (capability-error) ())

(define-condition skill-dependency-unresolved
    (capability-error) ())

(define-condition tool-definition-invalid
    (capability-error) ())

(define-condition tool-not-found
    (capability-error) ())

(define-condition tool-provider-unavailable
    (capability-error) ())

(define-condition tool-contract-mismatch
    (capability-error) ())

(define-condition capability-requirement-unsatisfied
    (capability-error) ())

(define-condition capability-authorization-denied
    (capability-error) ())

(define-condition package-integrity-failed
    (capability-error) ())

(define-condition package-signature-invalid
    (capability-error) ())

(define-condition package-dependency-conflict
    (capability-error) ())

(define-condition package-incompatible
    (capability-error) ())

(define-condition package-revoked
    (capability-error) ())

(define-condition capability-composition-invalid
    (capability-error) ())

(define-condition capability-discovery-failed
    (capability-error) ())

(define-condition capability-version-unavailable
    (capability-error) ())
```

## 23.2 Restarts

Recommended support:

- `use-compatible-version`
- `select-alternative-provider`
- `retry-discovery`
- `disable-optional-skill`
- `skip-optional-dependency`
- `defer-package-installation`
- `abort-package-installation`
- `request-authorization`
- `request-human-review`
- `rebuild-capability-bundle`

Restarts must not:

- Bypass Package Signature Verification.
- Ignore mandatory dependencies.
- Bypass Capability Authorization.
- Automatically approve high-risk operations.
- Activate revoked Packages.
- Use unverified Tool Providers.

---

# 24. Persistence Model

## 24.1 Default Provider Schema Example (PostgreSQL)

Recommended:

```text
skill_definitions
skill_definition_versions
skill_dependencies
skill_activations

tool_definitions
tool_definition_versions
tool_providers
tool_bindings
tool_provider_health

capability_bundles
capability_bundle_versions
capability_graph_edges
capability_requirements

package_manifests
package_versions
package_installations
package_dependencies
package_dependency_locks
package_signatures
package_revocations

marketplace_publishers
marketplace_catalog_entries
marketplace_artifacts

discovery_queries
discovery_results
capability_selection_records

capability_quality_reports
capability_evaluation_references
```

## 24.2 Persistence Principles

- The Definition Registry is the authoritative source for Skill and Tool Definitions.
- Skill/Tool/Bundle registries are RFC-0022 Agent-facing domain registries; they do not replace RFC-0004 Service Registry or the RFC-0029 generic Capability Catalog.
- The Package Registry stores Package metadata and versions.
- The Artifact Store stores Package content.
- The persistence service stores relationships, states, and references through its configured backend (PostgreSQL default provider).
- Large Packages and binary files should not be stored directly in ordinary relational tables.
- Published versions must not be overwritten in place.
- Installation records must include the Content Hash.
- Discovery results may be cached, but must not become authoritative definitions.
- Capability Authorization must not bypass the Security Manager through caching.

## 24.3 Event Integration

Published through the RFC-0015 Event Log and Outbox:

```text
skill.registered
skill.activated
skill.deactivated
skill.revoked

tool.registered
tool.provider-bound
tool.provider-unbound

capability-bundle.created
capability-bundle.activated

package.discovered
package.downloaded
package.verified
package.installed
package.activated
package.updated
package.uninstalled
package.revoked

tool.discovery-completed
skill.discovery-completed
capability.selection-completed
```

Events should include:

- Event ID.
- Package ID.
- Definition ID.
- Version.
- Content Hash.
- Principal.
- Correlation ID.
- Timestamp.
- Reason.

Sensitive configuration and Secrets must not enter event Payloads.

---

# 25. Agent Runtime Integration

## 25.1 Agent Definition

The Agent Definition of RFC-0009 may declare:

- Required Skills.
- Optional Skills.
- Preferred Tool Categories.
- Capability Bundle.
- Discovery Policy.
- Skill Selection Policy.

Example:

```lisp
(define-agent research-agent
  (:skills
   (:required
    web-research
    source-verification)

   (:optional
    technical-writing))

  (:capability-bundles
   software-research)

  (:tool-discovery
   default-tool-discovery))
```

## 25.2 Agent Initialization

Agent initialization stage:

1. Load the Agent Definition.
2. Resolve Required Skills.
3. Validate Skill Versions.
4. Check dependencies.
5. Validate Tool Contracts.
6. Check Capability Requirements.
7. Build the Agent Capability View.
8. Prepare the Skill Discovery Index.

## 25.3 Per-task Discovery

For open-ended tasks, the Agent may initiate a new Discovery Request at runtime.

However, dynamic discovery must follow:

- Current Agent Policy.
- Current Runtime Mode.
- Capability Constraints.
- Tool Discovery Policy.
- Budget.
- Approval Requirements.

Agents must not install or activate arbitrary third-party Packages on their own.

## 25.4 Tool Exposure

Agents should only see Tools that are needed for the current task and comply with Policy.

All registered Tools in the system should not be exposed to the model all at once.

Tool Exposure should be generated based on the following:

- Task Context.
- Skill Requirements.
- Tool Relevance.
- Capability Constraints.
- Token Budget.

It is generated dynamically.

---

# 26. Workflow Integration

## 26.1 Workflow Step References

An RFC-0021 Workflow Step may reference Skills, Tools, or Capability Bundles.

For example:

```lisp
(define-workflow software-review
  (:steps
   (step inspect
     :type :agent
     :agent code-review-agent
     :skills
     (code-analysis
      security-review))

   (step run-tests
     :type :tool
     :tool test-runner)

   (step approve
     :type :approval)))
```

## 26.2 Workflow Version Binding

When a Workflow Instance is created, the following must be pinned:

- Skill Versions.
- Tool Contract Versions.
- Tool Provider Compatibility Information.
- Capability Bundle Version.
- Relevant Package Hashes.

Provider instances may fail over due to faults, but must satisfy the original Contract and Security Constraints, and the actual Provider must be recorded.

## 26.3 Dynamic Discovery in Workflow

A Workflow may declare:

```lisp
(step discover-tool
  :type :tool-discovery
  :query "Analyze source code security")
```

A Discovery Step may only return candidate Tools.

Subsequently, the following must be executed:

- Candidate Validation.
- Contract Validation.
- Capability Validation.
- Security Authorization.
- Tool Binding.

Dynamic discovery must not directly turn candidate Tools into authorized execution.

## 26.4 Plan Integration

The RFC-0021 Planner may recommend Skills and Tools according to task needs.

The Planner's output must include:

- Selected Skill IDs.
- Skill Versions.
- Required Tool IDs.
- Required Capability Requirements.
- Workflow References.
- Dependency Constraints.

The Plan Validator must validate these references.

---

# 27. Developer Workbench Integration

The RFC-0019 Workbench should provide a unified capability management interface.

## 27.1 Skill Explorer

Supported:

- Skill Search.
- Skill Categories.
- Skill Details.
- Instructions Preview.
- Version History.
- Dependencies.
- Tool References.
- Workflow References.
- Quality Reports.
- Trust Information.

## 27.2 Tool Explorer

Supported:

- Tool Catalog.
- Input Schema.
- Output Schema.
- Provider.
- Availability.
- Side-effect Classification.
- Capability Requirements.
- Contract Version.
- Invocation History.

## 27.3 Capability Graph Viewer

Displays interactively:

- Skill.
- Tool.
- Workflow.
- Plugin.
- Provider.
- Dependencies.
- Capability Requirements.

Supports locating dependency conflicts and version incompatibilities.

## 27.4 Marketplace Browser

Supported:

- Search.
- Filter.
- Package Detail.
- Publisher Identity.
- Signature Status.
- Dependency Tree.
- Quality Evidence.
- Install.
- Update.
- Uninstall.

## 27.5 Capability Security Inspector

Displays:

- Declared Capability Requirements.
- Current Authorization Status.
- Policy Decision.
- Capability Expiration.
- Revocation Status.
- Required Approval.
- Effective Execution Scope.

Modifying authorization results by bypassing the Security Manager through the Workbench UI is not allowed.

## 27.6 Package Manager Console

Supported:

```text
skill list
skill inspect
skill search
skill install
skill update
skill disable
skill enable
skill remove

tool list
tool inspect
tool discover
tool provider list
tool provider health

capability list
capability inspect
capability graph

package list
package verify
package install
package update
package uninstall
package audit
```

CLI commands must call the same Package Manager and Security APIs and must not directly manipulate internal database tables.

---

# 28. Testing and Quality Assurance

The test system of RFC-0022 must integrate with RFC-0020.

## 28.1 Skill Tests

Coverage:

- Definition Validation.
- Input Schema.
- Output Schema.
- Instruction Loading.
- Context Injection.
- Required Tool Availability.
- Dependency Resolution.
- Version Compatibility.
- Behavior Evaluation.
- Prompt Injection Resistance.

## 28.2 Tool Contract Tests

Coverage:

- Input Validation.
- Output Validation.
- Error Contract.
- Timeout.
- Idempotency.
- Provider Lifecycle.
- Health Check.
- Authorization.
- Audit.
- Side-effect Classification.

## 28.3 Package Tests

Coverage:

- Manifest Validation.
- Signature Verification.
- Hash Verification.
- Archive Extraction Safety.
- Dependency Resolution.
- Version Conflict.
- Package Installation.
- Update.
- Rollback.
- Uninstallation.
- Revocation.

## 28.4 Capability Security Tests

Must test:

1. Unauthorized Tool Invocation is rejected.
2. A Skill must not grant Capability.
3. A Bundle must not expand permissions.
4. A child Agent must not inherit permissions beyond the delegation scope.
5. Provider switching must not bypass Security Policy.
6. Package Revocation blocks new calls.
7. Capability Expiration is enforced correctly.
8. Dynamic Discovery does not directly produce authorization.
9. Tool Input must not bypass Schema Validation.
10. Workflow Recovery re-validates permissions.

## 28.5 Discovery Evaluation

Test:

- Retrieval Precision.
- Retrieval Recall.
- Ranking Quality.
- Compatibility Accuracy.
- Provider Availability Accuracy.
- Permission Filtering Accuracy.
- Discovery Latency.
- Discovery Cost.

Incorrectly recommending a high-privilege Tool should be treated as a security defect, not merely an ordinary ranking issue.

## 28.6 Regression

When Skills, Tools, and Packages are updated, the following must be checked:

- Contract Regression.
- Behavior Regression.
- Security Regression.
- Performance Regression.
- Dependency Regression.
- Runtime Compatibility Regression.

Updates to critical Packages in production environments should pass the RFC-0020 Quality Gate.

---

# 29. Implementation Roadmap

Recommended to be divided into eight phases.

## Phase 1: Skill and Tool Core

Implement:

- Skill Definition.
- Tool Definition.
- Skill Registry.
- Tool Registry.
- Version Management.
- Basic DSL.
- Definition Validation.

Goal: establish the local capability model.

## Phase 2: Tool Provider and Discovery

Implement:

- Native Provider.
- Plugin Provider.
- MCP Provider.
- Provider Registry.
- Tool Discovery.
- Provider Health.
- Tool Binding.

Goal: unify the discovery mechanism for local and remote Tools.

## Phase 3: Skill Discovery and Selection

Implement:

- Metadata Search.
- Lexical Search.
- Semantic Search Adapter.
- Skill Ranking.
- Skill Context Builder.
- Agent Runtime Integration.

Goal: enable Agents to select Skills based on the task.

## Phase 4: Capability Composition

Implement:

- Capability Graph.
- Dependency Resolver.
- Bundle Definition.
- Tool Contract Compatibility.
- Capability Requirement Validation.
- Immutable Dependency Lock.

Goal: support reusable capability composition.

## Phase 5: Package Management

Implement:

- Package Manifest.
- Package Artifact.
- Hash Verification.
- Signature Verification.
- Installation.
- Update.
- Uninstallation.
- Dependency Management.

Goal: support local and private capability package management.

## Phase 6: Security and Marketplace

Implement:

- Publisher Registry.
- Trust Metadata.
- Revocation Registry.
- Security Assessment.
- Local Marketplace.
- Private Marketplace.
- Package Audit.

Goal: establish a secure capability distribution system.

## Phase 7: Workbench and Evaluation

Implement:

- Skill Explorer.
- Tool Explorer.
- Capability Graph Viewer.
- Marketplace Browser.
- Package Manager UI.
- Discovery Evaluation.
- RFC-0020 Quality Gate.

Goal: deliver visual capability management and quality verification.

## Phase 8: Production Ecosystem

Implement:

- Public Marketplace API.
- Publisher Portal.
- Package Signing Infrastructure.
- Automated Security Scanning.
- Compatibility Certification.
- Organization Policy.
- Multi-tenant Capability Distribution.

Goal: form a scalable Agent Capability Ecosystem.

---

# 30. Acceptance Criteria

Once RFC-0022 is implemented, at least the following must be satisfied:

1. Provide a unified Skill Definition Model.
2. Provide a unified Tool Definition Model.
3. Skills and Tools have independent versions.
4. Definitions follow RFC-0014.
5. Support Skill Registry.
6. Support Tool Registry.
7. Support Native Tool Provider.
8. Support Plugin Tool Provider.
9. Support MCP Tool Provider.
10. Support Remote Tool Provider.
11. Support Provider Health Check.
12. Support Tool Contract Validation.
13. Support Skill Discovery.
14. Support Tool Discovery.
15. Support Metadata Search.
16. Support Lexical Search.
17. Support Semantic Search Adapter.
18. Support Discovery Ranking.
19. Discovery and Authorization are clearly separated.
20. Support Skill Selection.
21. Support Skill Context Injection.
22. Support Skill Dependencies.
23. Support Tool Dependencies.
24. Support Capability Bundle.
25. Support Capability Graph.
26. Support Dependency Resolution.
27. Support Dependency Conflict Detection.
28. Support Immutable Dependency Lock.
29. Support Capability Requirement Declaration.
30. Skills must not grant Capability on their own.
31. Bundles must not expand permissions.
32. Tool Invocation must pass through the Security Manager.
33. Support Tool Provider Binding.
34. Support Tool Provider Failover.
35. Support Skill Package Manifest.
36. Support Package Hash Verification.
37. Support Package Signature Verification.
38. Support Publisher Identity.
39. Support Package Installation.
40. Support Package Update.
41. Support Package Uninstallation.
42. Support Package Revocation.
43. Support Local Marketplace.
44. Support Private Marketplace.
45. Support Quality Metadata.
46. Support RFC-0017 Evaluation Integration.
47. Support RFC-0020 Testing Integration.
48. Support Agent Runtime Integration.
49. Support Workflow Integration.
50. Support Workbench Capability Management.
51. Support Package Dependency Audit.
52. Support Capability Revocation.
53. Support installed package version pinning.
54. Support execution history tracing.
55. Support isolated execution of third-party Executable Skills.
56. Skill/Tool discovery delegates generic runtime capability metadata/provider candidate resolution to RFC-0029; runtime plugin/provider composition uses RFC-0005; no second Service/Capability Registry exists.
57. Tool and Skill invocation routes through the RFC-0003 Effect pipeline, RFC-0023 authorization, and RFC-0012 execution isolation; discovery never grants authorization.

---

# 31. Integration with Previous RFCs

| RFC | Integration |
|---|---|
| RFC-0001 | Runtime, Plugin, Service Architecture |
| RFC-0003 | Context, Scope, Effect Pipeline, and governance boundaries |
| RFC-0004 | Service Registry and Event System (sole service availability source) |
| RFC-0005 | Profiles, Bundles, Composition Manager, Composition Plan/Lock, activation |
| RFC-0029 | Generic capability metadata, Capability Catalog, queries, candidate resolution |
| RFC-0006 | Model Gateway, Tool Calling Protocol |
| RFC-0009 | Agent Runtime, Context Assembly, Tool Invocation |
| RFC-0008 | Plugin Packaging and Plugin Manager; RFC-0003 Provider Lifecycle Semantics |
| RFC-0011 | Multi-Agent Capability Sharing and Delegation |
| RFC-0012 | Execution Backend, Execution Isolation, Trust Boundaries |
| RFC-0023 | Identity, Authorization, auth-capability, Trust |
| RFC-0013 | Skill Semantic Retrieval, Knowledge, Memory |
| RFC-0014 | Skill/Tool/Bundle Definition, DSL, Versioning |
| RFC-0015 | Package State, Installation Events, Audit, and Package persistence; recovery semantics are RFC-0028 |
| RFC-0016 | Development Environment, REPL, ASDF Loading Workflows |
| RFC-0025 | Live Programming, Definition/Image Runtime Change |
| RFC-0017 | Skill/Tool Evaluation, Quality Metrics |
| RFC-0018 | Provider Deployment, Worker Discovery, Operations |
| RFC-0019 | Skill Explorer, Tool Explorer, Marketplace Workbench |
| RFC-0020 | Package Tests, Contract Tests, Security Tests |
| RFC-0021 | Workflow References, Dynamic Planning, Activity Binding |
| RFC-0028 | Execution checkpoint/undo/recovery integration (Related) |

---

# 32. Final Architectural Decisions

RFC-0022 finalizes the following architectural decisions:

1. **Skill First-class Object**: A Skill is independent, versionable, reusable task knowledge and execution specification.
2. **Tool First-class Object**: A Tool is an independent operation interface with an explicit Contract.
3. **Capability Separation**: Capability is an authorization boundary, not an attached property of a Skill or Tool.
4. **Provider Abstraction**: Tool Definition is separated from the actual Provider implementation.
5. **Unified Discovery**: Local, Plugin, MCP, Remote Worker, and Marketplace sources all enter the Discovery Engine uniformly.
6. **Discovery Is Not Authorization**: Discovering a capability does not mean obtaining permission to call it.
7. **Skill Composition**: Skills may reference other Skills, Tools, and Workflows.
8. **Capability Bundle**: Multiple capabilities can form a versionable, distributable capability combination.
9. **Dependency Lock**: Production execution must pin dependency versions and content Hashes.
10. **Immutable Release**: Published Packages and Definition Versions must not be overwritten in place.
11. **Local-first**: The local Registry is the foundation of runtime capability management; the Marketplace is an optional distribution service.
12. **Marketplace Separation**: The Marketplace does not assume runtime authorization responsibilities.
13. **Supply-chain Security**: Packages must undergo integrity, signature, dependency, and compatibility verification.
14. **Untrusted Skill Instructions**: Skill instructions must not override system security policy.
15. **Executable Isolation**: Third-party executable code must follow RFC-0012.
16. **Dynamic Discovery**: Agents may dynamically discover capabilities based on the task, but must not automatically install or authorize arbitrary capabilities.
17. **Version-bound Execution**: Agent Runs and Workflows must bind explicit Skill, Tool Contract, and Bundle versions.
18. **Quality Evidence**: Capability quality provides traceable evidence through RFC-0017 and RFC-0020.
19. **Workbench Integration**: Capability discovery, composition, installation, debugging, and auditing all enter RFC-0019 uniformly.
20. **Built-in Core Plugin First**: The initial implementation is provided as built-in skills/tools core plugins in the service-driven All-Plugin tree; the Marketplace and remote Providers are extension plugins deployed independently on demand.
21. **All-Plugin Composition**: Skills, tools, providers, MCP/LSP integrations, and Marketplace components compose through the bootstrap host, kernel plugin lifecycle, and versioned service contracts; profiles select active rows and missing required services fail closed.
22. **Capability Ownership Split**: RFC-0022 owns Agent-facing Skills, Tools, Tool Providers, Skill Packages, Capability Bundles, and Marketplace domain models; RFC-0029 owns generic runtime capability metadata, Capability Catalog/Query/Resolution. Both reuse RFC-0004 Service Registry, RFC-0005 Composition Manager, RFC-0008 packaging/Plugin Manager, RFC-0003 plugin lifecycle and Effect/governance boundaries; no second execution authorization or runtime registry is allowed.

---

# 33. Conclusion

RFC-0022 establishes a unified Agent Capability Management System for AILisp Harness.

The overall capability system forms the following structure:

```text
                 Capability Marketplace
                           |
                           v
                    Skill Packages
                           |
                           v
                    Package Manager
                           |
                           v
                    Skill Registry
                           |
                           v
                    Tool Registry
                           |
                           v
                    Capability Graph
                           |
                           v
                    Discovery Engine
                           |
                           v
                    Selection Engine
                           |
                           v
                    Capability Bundle Builder
                           |
                           v
                    Agent Runtime
                           |
              +------------+------------+
              |            |            |
              v            v            v
           Skills        Tools       Workflows
              |            |            |
              |            v            |
              |       Security Manager |
              |            |            |
              |            v            |
              |      Execution Service  |
              |                         |
              +------------+------------+
                           |
                           v
                    Durable Results
```

This forms a clear responsibility system:

- **Skill**: Tells the Agent how to complete a class of tasks.
- **Tool**: Provides concrete callable operations.
- **Provider**: Provides the actual implementation of a Tool.
- **Capability**: Limits the scope of operations a subject may perform.
- **Bundle**: Composes multiple reusable capabilities.
- **Discovery Engine**: Discovers and filters Agent-facing Skills/Tools/Providers; generic runtime capability resolution uses RFC-0029.
- **Capability Bundle Builder**: Resolves domain dependencies and builds Agent-facing Capability Bundles; runtime composition uses RFC-0005 Composition Manager.
- **Package Manager**: Installs, upgrades, and manages capability packages.
- **Marketplace**: Distributes, shares, and discovers capabilities.
- **Security Manager**: Determines whether an operation is permitted.
- **Workflow Engine**: Organizes these capabilities into complex tasks with durable execution.

Ultimately, AILisp Harness will evolve from a system with an Agent Runtime and a Workflow Engine into a Lisp-native Agent Platform with an open capability ecosystem.

Its core loop is:

**Discover → Select → Compose → Validate → Authorize → Execute → Evaluate → Publish → Reuse.**

Capabilities can be independently developed, independently tested, independently versioned, and independently distributed, and reused across different Agents, Workflows, and Runtimes, while maintaining explicit permission boundaries and execution auditing.
