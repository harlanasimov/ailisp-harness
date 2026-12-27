# RFC-0010: Session, Workspace, Task and Artifact Domain Model

| Field | Value |
| --- | --- |
| RFC | 0010 |
| Title | Session, Workspace, Task and Artifact Domain Model |
| Status | Accepted |
| Implementation | Refactored |
| Category | Agent Runtime |
| Version | 1.0.0 |
| Depends On | RFC-0002, RFC-0003, RFC-0004, RFC-0005, RFC-0007 |
| Related RFCs | RFC-0009, RFC-0013, RFC-0014, RFC-0022, RFC-0023, RFC-0024 |

---

## 1. Abstract

This RFC defines the core domain models for Session, Workspace, Task, and Artifact in AILisp Harness.

These entities provide the organizational and persistence foundations for Agent interactions and execution.

The architecture establishes clear boundaries between conversational context, execution environments, units of work, and generated outputs.

It also defines their relationships, ownership, lifecycle, and integration with the Agent Execution Runtime.

## 2. Design Principles

The implementation MUST follow these principles:

1. **Clear Domain Boundaries:** Session, Workspace, Task, and Artifact MUST remain distinct entities.
2. **Independent Lifecycles:** Each entity MUST have its own lifecycle and identity.
3. **Explicit Relationships:** Relationships between entities MUST be explicitly represented.
4. **Persistent Identity:** Entity identifiers MUST remain stable across runtime restarts.
5. **Execution Independence:** A Session or Task MAY contain multiple Runs.
6. **Artifact Traceability:** Artifacts MUST be traceable to their originating execution.
7. **Storage Independence:** Domain models MUST remain independent of storage implementations.
8. **Plugin Extensibility:** Persistence and domain-specific capabilities SHOULD be implemented through plugins.

## 3. Core Domain Model

### 3.1 Entity Definitions

| Entity | Responsibility |
|---|---|
| Session | Represents a continuous interaction context between users and Agents |
| Workspace | Represents an isolated environment containing resources and working data |
| Task | Represents a bounded unit of work with explicit objectives and outcomes |
| Artifact | Represents a persistent output or resource produced, referenced, or consumed during execution |
| Run | Represents one execution instance of an Agent, as defined in RFC-0007 |

### 3.2 Entity Relationships

```text
User
 |
 +---- Session
 |       |
 |       +---- Task
 |       |      |
 |       |      +---- Run
 |       |      |     |
 |       |      |     +---- Artifact
 |       |      |
 |       |      +---- Artifact
 |       |
 |       +---- Message History
 |
 +---- Workspace
         |
         +---- Resources
         +---- Artifacts
         +---- Tasks
```

The diagram illustrates common relationships, not mandatory ownership constraints.

A Run MUST belong to an explicitly defined execution context. A Run MAY reference a Session, Task, and Workspace.

An Artifact MAY be associated with multiple Tasks, Runs, or Workspaces through explicit references.

## 4. Session

### 4.1 Definition

A Session represents a continuous interaction context between a user or external client and one or more Agents.

A Session organizes conversation history, execution references, and interaction metadata.

A Session MUST NOT be treated as a single Agent Run.

### 4.2 Session Responsibilities

A Session MUST support:

- Stable Session identity.
- Participant and Agent references.
- Conversation history references.
- Run association.
- Task association.
- Session metadata.
- Lifecycle management.
- Persistence and retrieval.

### 4.3 Session Lifecycle

```text
Created -> Active -> Idle -> Closed
```

A Session MAY be archived after closure.

Closing a Session MUST NOT automatically delete its associated Runs, Tasks, or Artifacts.

### 4.4 Session Rules

- A Session MAY contain multiple Runs.
- A Session MAY involve multiple Agents.
- A Session MAY contain multiple Tasks.
- Session history MUST preserve execution references.
- Session state MUST remain independent of individual Run state.
- Session persistence MUST NOT depend on an active Agent process.

Conversation message schemas and Memory architecture SHOULD be specified separately.

## 5. Workspace

### 5.1 Definition

A Workspace represents an isolated working environment in which Agents and Tasks access resources, files, and execution-related data.

A Workspace provides organizational and resource boundaries rather than a specific filesystem implementation.

### 5.2 Workspace Responsibilities

A Workspace SHOULD support:

- Stable Workspace identity.
- Ownership and access control.
- Resource references.
- Artifact organization.
- Task association.
- Configuration and environment metadata.
- Lifecycle management.

### 5.3 Workspace Lifecycle

```text
Created -> Active -> Suspended -> Archived
```

A Workspace MAY also enter a Deleted state according to retention and deletion policies.

### 5.4 Workspace Rules

- A Workspace MAY be shared by multiple Sessions, Tasks, and Runs.
- Workspace access MUST be governed by authorization policies.
- Workspace resources MUST have explicit ownership and access rules.
- Workspace isolation MUST NOT rely solely on Lisp Package boundaries.
- Filesystem and process isolation MUST be provided by appropriate execution plugins or operating-system mechanisms.
- Workspace deletion MUST respect artifact retention and external resource cleanup policies.

## 6. Task

### 6.1 Definition

A Task represents a bounded unit of work with an explicit objective, execution requirements, and completion criteria.

A Task MAY be executed by one or more Agent Runs.

Tasks provide a higher-level abstraction for work coordination beyond individual Agent executions.

### 6.2 Task Responsibilities

A Task MUST support:

- Stable Task identity.
- Objective and description.
- Ownership and assignment.
- Execution requirements.
- Dependencies.
- Status tracking.
- Associated Runs.
- Completion criteria.
- Result and Artifact references.

### 6.3 Task Lifecycle

```text
Created
   |
Pending
   |
Ready
   |
Running
   |
+-----------------------------+
|          |         |        |
Completed Failed Cancelled Blocked
```

A Task MAY return to `Ready` when an explicit retry or continuation policy permits it.

### 6.4 Task Rules

- A Task MAY contain multiple Runs.
- A Task MAY be assigned to one or more Agents.
- Task dependencies MUST be explicitly represented.
- Dependency cycles MUST be rejected.
- Task completion MUST be evaluated against defined completion criteria.
- A Run failure MUST NOT automatically imply Task failure.
- Task state MUST remain independent of Run state.

Task scheduling, delegation, and workflow orchestration SHOULD be implemented by higher-level plugins.

## 7. Artifact

### 7.1 Definition

An Artifact represents a persistent output, resource, or reference generated or consumed during Agent execution.

Examples include:

- Documents and reports.
- Source code and patches.
- Images and generated media.
- Structured data.
- Execution results.
- Logs and analysis outputs.
- External resource references.

### 7.2 Artifact Metadata

Every Artifact SHOULD contain:

- Unique Artifact identifier.
- Artifact type.
- Name and description.
- Content reference or storage location.
- Media type.
- Version.
- Creation timestamp.
- Originating Run or Task reference.
- Ownership and access metadata.
- Integrity information, such as a content hash.

Large Artifact content SHOULD be stored separately from domain metadata.

### 7.3 Artifact Lifecycle

```text
Created -> Available -> Superseded -> Archived
```

An Artifact MAY also be marked as Deleted according to retention policies.

### 7.4 Artifact Rules

- Artifacts MUST have stable identities.
- Artifact metadata MUST be separate from Artifact content.
- Artifact provenance MUST be traceable.
- Artifact updates SHOULD create new versions rather than silently overwrite existing content.
- Artifact access MUST respect ownership and authorization policies.
- Artifact deletion MUST respect retention requirements.
- External Artifact references MUST NOT be assumed to remain permanently available.

Artifact storage and versioning mechanisms MAY be provided by dedicated plugins.

## 8. Domain Relationships and Ownership

The domain model MUST distinguish entity ownership from entity association.

| Relationship | Rule |
|---|---|
| Session → Run | A Session MAY reference multiple Runs |
| Session → Task | A Session MAY organize multiple Tasks |
| Workspace → Task | A Workspace MAY contain multiple Tasks |
| Workspace → Artifact | A Workspace MAY organize multiple Artifacts |
| Task → Run | A Task MAY be executed through multiple Runs |
| Run → Artifact | A Run MAY produce or reference multiple Artifacts |
| Artifact → Artifact | Artifacts MAY reference derived or related Artifacts |

Cross-entity relationships MUST use stable identifiers rather than embedding entire entity objects.

Deleting or closing one entity MUST NOT implicitly delete other associated entities unless an explicit retention or cascading deletion policy permits it.

## 9. Persistence and Storage

The domain model MUST remain independent of persistence technology.

The implementation SHOULD provide storage interfaces for:

- Session metadata and history references.
- Workspace metadata and resource references.
- Task state and execution relationships.
- Artifact metadata and content references.

The persistence layer MUST support:

- Stable identifiers.
- Entity retrieval and updates.
- Relationship queries.
- Version and timestamp tracking.
- Consistent state transitions.
- Retention and deletion policies.

Storage implementations MAY use relational databases, object storage, filesystems, or other suitable backends.

The Kernel MUST NOT depend on a specific persistence engine.

## 10. Security and Governance

All domain entities MUST integrate with the Identity and Governance systems.

The implementation MUST support:

- Entity ownership.
- Access control.
- Workspace isolation.
- Artifact permissions.
- Cross-Session access restrictions.
- Data retention policies.
- Auditable entity modifications.

Agent access MUST NOT automatically imply user-level or Workspace-level permissions.

Sensitive data MUST be protected according to the applicable security policies.

## 11. Common Lisp API Requirements

The implementation SHOULD expose stable interfaces with the following conceptual APIs:

```lisp
(create-session ...)
(get-session ...)
(close-session ...)

(create-workspace ...)
(get-workspace ...)
(archive-workspace ...)

(create-task ...)
(get-task ...)
(update-task ...)
(complete-task ...)
(cancel-task ...)

(create-artifact ...)
(get-artifact ...)
(list-artifacts ...)
(version-artifact ...)
```

These names define conceptual interfaces, not mandatory function signatures.

The implementation SHOULD support declarative domain definitions through the Lisp-native DSL while keeping domain models independent of storage implementations.

## 12. Acceptance Criteria

The implementation is compliant when:

1. Session, Workspace, Task, and Artifact have independent identities.
2. Each entity has a defined lifecycle.
3. Sessions can reference multiple Runs and Tasks.
4. Workspaces can organize Tasks and Artifacts.
5. Tasks can coordinate multiple Runs.
6. Artifacts maintain provenance and version information.
7. Entity relationships use stable references.
8. Entity deletion respects ownership and retention policies.
9. Persistence implementations are replaceable.
10. Domain access is subject to authorization and governance controls.

## 13. Relationship to Other RFCs

| RFC | Relationship |
|---|---|
| RFC-0009 | Defines Agent Runtime, Agent Definition/Registry, Context, and Handoff; consumes Task/Session/Workspace/Artifact IDs from this RFC |
| RFC-0013 | Defines Memory Architecture and Knowledge Management |
| RFC-0014 | Defines Lisp-native domain and Agent DSL |
| RFC-0022 | Defines Skills, Tools, and Capability Discovery |
| RFC-0023 | Defines Identity, Authorization, and Trust Management |
| RFC-0024 | Defines Governance and Policy Lifecycle |
| RFC-0002 | Defines the Minimal Kernel and Runtime Architecture |
| RFC-0003 | Defines Plugin Lifecycle, Context, Scope, and Effects |
| RFC-0004 | Defines Service Registry and Event System |
| RFC-0005 | Defines Plugin Composition, Profiles, and Bundles |
| RFC-0007 | Defines Agent Execution Runtime and Run Lifecycle |

This RFC defines domain entities and their relationships. Conversation message schemas, workflow orchestration, Memory implementation, and Artifact storage backends SHOULD be specified separately.

## 14. Final Principles

AILisp Harness MUST preserve the following domain boundaries:

- Sessions organize interactions.
- Workspaces organize resources.
- Tasks organize units of work.
- Runs execute Agent behavior.
- Artifacts preserve outputs and execution products.

Each entity MUST have an independent lifecycle, stable identity, explicit relationships, and appropriate access controls.

**Sessions organize conversations. Workspaces organize resources. Tasks organize work. Runs execute work. Artifacts preserve results.**
