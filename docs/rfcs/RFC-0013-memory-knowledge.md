# RFC-0013: Memory Architecture and Knowledge Management

| Field | Value |
| --- | --- |
| RFC | 0013 |
| Title | Memory Architecture and Knowledge Management |
| Status | Draft |
| Implementation | Refactored |
| Category | Memory / Knowledge |
| Version | 0.1.0 |
| Depends On | RFC-0003, RFC-0004, RFC-0005, RFC-0006, RFC-0008, RFC-0009, RFC-0011, RFC-0015, RFC-0023 |
| Related RFCs | RFC-0001, RFC-0007, RFC-0010, RFC-0012, RFC-0014, RFC-0017, RFC-0019, RFC-0021, RFC-0025, RFC-0028 |
| Target Runtime | Common Lisp / SBCL |
| Object Model | CLOS |
| Persistence | Persistence service/protocol (PostgreSQL is the initial default backend provider) |
| Created | 2026-12-22 |
| Target | AILisp Harness |
| Architecture | Modular Monolith implementation layers with All-Plugin Runtime composition |

---

## 1. Abstract

This document defines the unified Memory Architecture and Knowledge Management System for AILisp Harness.

The Memory System provides Agents with the ability to store, retrieve, update, compress, associate, and forget information across Steps, Runs, Sessions, and even Runtimes.

The system must support:

1. Short-term Working Memory.
2. Conversational and task Episodic Memory.
3. Long-term Semantic Memory.
4. Procedural Memory.
5. Entity and relational knowledge graphs.
6. Semantic vector search, keyword search, and hybrid retrieval.
7. Memory compression, summarization, deduplication, conflict detection, and knowledge consolidation.
8. Multi-Agent private memory, shared memory, and team knowledge spaces.
9. Memory scopes, permissions, provenance tracking, and lifecycle management.
10. Integration with Agent Runtime, Context Management, Plugin System, and Security System.

This RFC defines the Memory System as an independent infrastructure subsystem.

Agents do not directly manipulate underlying databases, vector indexes, or graph stores; instead, they access memory through a unified Memory API.

### 1.1 Core Principles

**Memory is Structured Knowledge, Not Just Chat History.**

The system must not simply concatenate all historical conversations into a text file.

Memory must have attributes such as type, scope, provenance, time, confidence, permissions, and lifecycle.

**Memory is Context, Not Authority.**

Memory retrieval results are reference information provided to the Agent and have no authority to override system instructions, developer policies, or security constraints.

**Memory Must Be Scoped.**

Every piece of memory must belong to a clear Tenant, Agent, Session, Task, Project, or other valid scope.

**Memory Must Be Traceable.**

The system must be able to trace where a piece of memory came from, when it was created, who created it, what transformations it underwent, and whether it was verified.

**Memory Must Be Revisable.**

Memory must support correction, versioning, invalidation, supersession, and deletion; early inferences must not be permanently fixed as facts.

**Memory Must Be Explicitly Shared.**

In multi-Agent environments, memory is private by default. Sharing must be explicitly authorized.

**Memory Must Be Model-Agnostic.**

Capabilities such as Embedding, Reranking, Summarization, and Extraction are provided through the Model Gateway in RFC-0006 and the Plugin System in RFC-0008.

---

## 2. Goals and Non-Goals

### 2.1 Goals

This RFC defines:

- A unified Memory Object Model.
- Multi-layer memory classification and its responsibilities.
- Memory write, retrieval, update, compression, and forgetting workflows.
- Semantic Search and Hybrid Retrieval.
- Episodic Memory and the Knowledge Graph.
- Multi-Agent Memory Isolation.
- Memory Context Assembly.
- Memory Persistence and Index Management.
- CLOS Classes, Generic Functions, Conditions, and DSLs.
- Integration with Agent Runtime, Tasks, Context Snapshots, and the Security Manager.

### 2.2 Non-Goals

This RFC is not responsible for:

- Defining a new LLM Provider Protocol.
- Defining a new Message IR.
- Redefining the Agent Loop.
- Implementing a specific Embedding model.
- Implementing a specific Vector Database.
- Defining the Memory System as an independent microservice.
- Mandating a specific knowledge graph database.
- Automatically converting all historical conversations into long-term memory.
- Allowing an Agent to access other Agents' memory without restriction.
- Treating Memory as the Agent's sole source of knowledge.

The capabilities above are supported by the infrastructure provided by RFC-0006, RFC-0009, RFC-0008, RFC-0011, and RFC-0012, respectively.

---

## 3. Architecture Overview

Under the All-Plugin Architecture (RFC-0008), the Memory System
belongs to the replaceable capability tree as a built-in memory core
plugin, with storage, vector, embedding, reranking, and knowledge-graph
providers as extension plugins behind versioned kernel service contracts. The
diagram below is a logical decomposition of those service domains, not a fixed
module wiring plan; consumers resolve memory, model, security, and persistence
services through the kernel and scoped contexts.

### 3.1 Logical Architecture

The Memory System is divided into seven logical layers:

1. Memory API Layer.
2. Memory Management Layer.
3. Memory Processing Layer.
4. Memory Retrieval Layer.
5. Knowledge Graph Layer.
6. Memory Persistence Layer.
7. Memory Index Layer.

```text
                     Agent Runtime
                           |
                    Context Manager
                           |
                      Memory API
                           |
             +-------------+-------------+
             |             |             |
         Memory       Retrieval       Knowledge
        Manager       Manager          Graph
             |             |             |
             +-------------+-------------+
                           |
                  Memory Processing
                           |
       +-------------------+-------------------+
       |                   |                   |
   Extraction           Embedding          Consolidation
   Classification       Reranking          Summarization
   Validation           Indexing            Deduplication
       |                   |                   |
       +-------------------+-------------------+
                           |
                   Storage Adapters
                           |
          +----------------+----------------+
          |                |                |
      PostgreSQL       Vector Index      Blob Store
          |
     Event / Outbox
          |
     Index Workers
```

### 3.2 Architectural Decisions

| Decision | Choice |
|---|---|
| Persistence storage | Persistence service/protocol; PostgreSQL initial default provider (replaceable) |
| Metadata format | Persistence provider mapping (default provider may use JSONB + typed columns) |
| Memory object model | CLOS |
| Short-term memory | Runtime / Agent Run |
| Long-term memory | Persistence service/protocol (default provider: PostgreSQL) |
| Vector search | Pluggable adapter |
| Full-text search | Provider/plugin implementation; initial default provider may use PostgreSQL FTS |
| Knowledge graph | Relational graph model initially |
| Blob storage | Pluggable Artifact Store |
| Embedding | Model Gateway plugin |
| Reranking | Model Gateway plugin |
| Processing | Shared Scheduler |
| Access control | RFC-0023 Security Manager (auth-capability/authorization) |
| Multi-Agent sharing | RFC-0011 coordination + explicit Memory ACL |

The initial version uses PostgreSQL as the default persistence backend provider; domain modules depend only on persistence protocols and do not connect directly to the database.

There is no requirement to deploy a standalone Vector Database or Graph Database.

External indexing or storage backends are introduced only when data scale and query performance genuinely require them.

### 3.3 Memory System Boundaries

The Memory System is a knowledge management and storage service; it is not responsible for determining how the Agent should ultimately act.

Its responsibilities include:

- Storing information.
- Managing information.
- Identifying information.
- Retrieving information.
- Associating information.
- Compressing information.
- Managing the validity of information and access permissions.

The Agent Runtime is responsible for deciding when to read and write memory.

The Context Manager is responsible for deciding which memories can enter the current Model Context.

The Security Manager is responsible for authorizing access.

The Model Gateway provides model inference and Embedding capabilities.

---

## 4. Memory Taxonomy

The system uses a layered memory model.

### 4.1 Working Memory

Working memory is temporary memory held during the Agent's current run.

It primarily stores:

- The current User Request.
- The current Task.
- The current Run/Step (RFC-0007).
- Recent Tool Results.
- The current execution plan.
- The current context summary.
- Unfinished reasoning state.
- Temporary variables and runtime state.
- Short-term facts relevant to the current task.

Characteristics:

- Low latency.
- High-frequency updates.
- Bound to the Agent Run.
- Not persisted across Runs by default.
- Lifecycle managed by the Agent Runtime.

Working Memory can be kept in memory or persisted through Context Snapshots and Checkpoints.

It is consistent with `agent-context` and `context-snapshot` in RFC-0009.

**Working Memory is not equivalent to Conversation History.**

Historical conversations may be stored, but they should not all occupy the Agent's current context long-term.

### 4.2 Episodic Memory

Episodic memory stores events previously experienced by an Agent or user.

For example:

- A user previously made a certain request.
- An Agent completed a certain Task.
- A tool call failed.
- A code change succeeded.
- A research effort reached a clear conclusion.
- The execution result of a multi-Agent collaborative task.
- A user decision and its subsequent outcome.

Episodic Memory focuses on answering:

- What happened?
- When did it happen?
- Who participated?
- What was the context at the time?
- What actions were taken?
- What was the outcome?
- Was the outcome verified?

Episodic memory should preserve the context and provenance at the time of the event, rather than retaining only the final summary.

Typical objects:

- `episode`
- `episode-event`
- `episode-participant`
- `episode-outcome`

Episodic memory is typically based on immutable events and allows supplementation, correction, and association through subsequent events.

### 4.3 Semantic Memory

Semantic memory stores stable knowledge extracted from historical experiences.

For example:

- A project uses Common Lisp and SBCL.
- The input/output protocol of an API.
- A working style a user has long adopted.
- An architectural constraint of a system module.
- A relationship between one entity and another.

Semantic memory primarily answers:

- What is known?
- Which facts have been confirmed?
- Which knowledge still has uncertainty?
- Whether a piece of knowledge is still valid?
- Which information is relevant to the current question?

Semantic Memory should not simply be equated with a vector database.

It is first and foremost a knowledge record with structure, provenance, validity periods, and versions.

A vector index is only one retrieval mechanism among others.

### 4.4 Procedural Memory

Procedural memory stores methods and workflows for completing a class of tasks.

For example:

- How to run project tests.
- How to deploy a service.
- How to execute a database migration.
- How to carry out a certain kind of code review.
- How to invoke a certain Tool.
- How to execute a certain Agent Workflow.

Procedural memory may contain:

- Operational steps.
- Tool invocation constraints.
- Preconditions.
- Execution parameters.
- Success conditions.
- Failure handling.
- Rollback methods.
- Applicable environments.

Procedural memory cannot automatically grant execution permission.

Execution must still go through the Execution Service (RFC-0012) and the RFC-0023 Security Manager authorization decisions.

### 4.5 Entity and Relational Knowledge

Entity and relational knowledge is used to store structured entities and their associations.

For example:

```text
Project
  |
  +-- uses --> Common Lisp
  |
  +-- runs-on --> SBCL
  |
  +-- contains --> Agent Runtime
  |
  +-- depends-on --> PostgreSQL
```

The entity-relationship model includes:

- Entity.
- Relation.
- Entity Type.
- Relation Type.
- Attributes.
- Provenance.
- Validity Period.

The knowledge graph does not require introducing a standalone graph database initially.

It can first be implemented using PostgreSQL entity and relation tables.

### 4.6 Memory Type Comparison

| Memory Type | Primary Purpose | Lifetime | Storage |
|---|---|---|---|
| Working | Current execution context | Run | Runtime / Snapshot |
| Episodic | Historical events | Long-term | PostgreSQL |
| Semantic | Stable facts and knowledge | Long-term | PostgreSQL |
| Procedural | Reusable operational workflows | Long-term | PostgreSQL / Artifact |
| Relational | Entities and their relationships | Long-term | PostgreSQL |
| Artifact | Large files and external resources | Long-term or policy-limited | Blob Store |

Different types may be associated with one another.

For example, a successful code deployment first forms an Episodic Memory, from which a Procedural Memory can subsequently be extracted.

However, this conversion must be verified; an incidental success must not be treated directly as a reliable workflow.

---

## 5. Core Memory Object Model

### 5.1 memory-record

`memory-record` is the base object for all long-term memory.

```lisp
(defclass memory-record ()
  ((id
    :initarg :id
    :reader memory-id)

   (memory-type
    :initarg :memory-type
    :reader memory-type)

   (scope
    :initarg :scope
    :reader memory-scope)

   (owner-id
    :initarg :owner-id
    :reader memory-owner-id)

   (tenant-id
    :initarg :tenant-id
    :reader memory-tenant-id)

   (content
    :initarg :content
    :accessor memory-content)

   (metadata
    :initarg :metadata
    :accessor memory-metadata)

   (provenance
    :initarg :provenance
    :accessor memory-provenance)

   (confidence
    :initarg :confidence
    :accessor memory-confidence)

   (status
    :initarg :status
    :accessor memory-status)

   (version
    :initarg :version
    :accessor memory-version)

   (created-at
    :initarg :created-at
    :reader memory-created-at)

   (updated-at
    :initarg :updated-at
    :accessor memory-updated-at)

   (expires-at
    :initarg :expires-at
    :accessor memory-expires-at)))
```

### 5.2 memory-item

`memory-item` is a generic representation of specific memory content.

```lisp
(defclass memory-item (memory-record)
  ((title
    :initarg :title
    :accessor memory-title)

   (content-format
    :initarg :content-format
    :initform :text
    :reader memory-content-format)

   (source-references
    :initarg :source-references
    :accessor memory-source-references)

   (tags
    :initarg :tags
    :accessor memory-tags)

   (importance
    :initarg :importance
    :accessor memory-importance)

   (valid-from
    :initarg :valid-from
    :accessor memory-valid-from)

   (valid-until
    :initarg :valid-until
    :accessor memory-valid-until)))
```

### 5.3 memory-scope

Defines the access scope of memory.

```lisp
(defclass memory-scope ()
  ((scope-id
    :initarg :scope-id
    :reader scope-id)

   (scope-type
    :initarg :scope-type
    :reader scope-type)

   (parent-scope-id
    :initarg :parent-scope-id
    :reader parent-scope-id)

   (owner-id
    :initarg :owner-id
    :reader scope-owner-id)

   (tenant-id
    :initarg :tenant-id
    :reader scope-tenant-id)

   (sharing-policy
    :initarg :sharing-policy
    :accessor scope-sharing-policy)

   (access-policy
    :initarg :access-policy
    :accessor scope-access-policy)))
```

Supported Scope Types:

- `:tenant`
- `:user`
- `:agent`
- `:session`
- `:task`
- `:project`
- `:team`
- `:runtime`
- `:global`

Here, `:global` does not mean that all Agents can read it by default.

Global Scope must be accessed through explicit authorization.

### 5.4 memory-provenance

Provenance information is the foundation of memory credibility management.

```lisp
(defclass memory-provenance ()
  ((source-type
    :initarg :source-type
    :reader provenance-source-type)

   (source-id
    :initarg :source-id
    :reader provenance-source-id)

   (source-agent-id
    :initarg :source-agent-id
    :reader provenance-source-agent-id)

   (source-user-id
    :initarg :source-user-id
    :reader provenance-source-user-id)

   (observed-at
    :initarg :observed-at
    :reader provenance-observed-at)

   (recorded-at
    :initarg :recorded-at
    :reader provenance-recorded-at)

   (transformation
    :initarg :transformation
    :reader provenance-transformation)

   (verification-status
    :initarg :verification-status
    :accessor provenance-verification-status)

   (evidence-references
    :initarg :evidence-references
    :accessor provenance-evidence-references)))
```

Source Type:

- `:user-statement`
- `:agent-observation`
- `:tool-result`
- `:external-document`
- `:database-record`
- `:model-inference`
- `:human-verified`
- `:system-generated`

Verification Status:

- `:unverified`
- `:partially-verified`
- `:verified`
- `:disputed`
- `:rejected`

**Model inferences must not be automatically marked as verified facts.**

### 5.5 memory-fact

A structured representation of a semantic fact.

```lisp
(defclass memory-fact (memory-item)
  ((subject
    :initarg :subject
    :reader fact-subject)

   (predicate
    :initarg :predicate
    :reader fact-predicate)

   (object
    :initarg :object
    :reader fact-object)

   (fact-value
    :initarg :fact-value
    :reader fact-value)

   (fact-unit
    :initarg :fact-unit
    :reader fact-unit)

   (fact-status
    :initarg :fact-status
    :accessor fact-status)

   (contradicts
    :initarg :contradicts
    :accessor fact-contradicts)))
```

For example:

```lisp
(make-instance 'memory-fact
  :memory-type :semantic
  :subject "project:ailisp-harness"
  :predicate :uses-language
  :object "Common Lisp"
  :fact-status :verified
  :confidence 1.0)
```

The example above only illustrates the object representation; production environments must create valid Scope and Provenance at the same time.

### 5.6 memory-summary

Used to store compressed memory.

```lisp
(defclass memory-summary (memory-item)
  ((source-memory-ids
    :initarg :source-memory-ids
    :reader summary-source-memory-ids)

   (summary-level
    :initarg :summary-level
    :reader summary-level)

   (compression-version
    :initarg :compression-version
    :reader summary-compression-version)

   (coverage
    :initarg :coverage
    :reader summary-coverage)

   (omitted-information
    :initarg :omitted-information
    :reader summary-omitted-information)))
```

Summaries must retain source references.

It must not retain only the summary while discarding all original records.

### 5.7 embedding-reference

Embeddings are stored separately from the memory content.

```lisp
(defclass embedding-reference ()
  ((memory-id
    :initarg :memory-id
    :reader embedding-memory-id)

   (model-id
    :initarg :model-id
    :reader embedding-model-id)

   (model-version
    :initarg :model-version
    :reader embedding-model-version)

   (dimensions
    :initarg :dimensions
    :reader embedding-dimensions)

   (vector-reference
    :initarg :vector-reference
    :reader embedding-vector-reference)

   (content-hash
    :initarg :content-hash
    :reader embedding-content-hash)

   (created-at
    :initarg :created-at
    :reader embedding-created-at)))
```

When the Embedding model changes, the system can regenerate the index.

The original Memory Record should not have its semantic content changed due to an Embedding model upgrade.

---

## 6. Episodic Memory Model

### 6.1 episode

```lisp
(defclass episode (memory-record)
  ((episode-type
    :initarg :episode-type
    :reader episode-type)

   (participants
    :initarg :participants
    :reader episode-participants)

   (started-at
    :initarg :started-at
    :reader episode-started-at)

   (ended-at
    :initarg :ended-at
    :reader episode-ended-at)

   (events
    :initarg :events
    :reader episode-events)

   (outcome
    :initarg :outcome
    :accessor episode-outcome)

   (episode-summary
    :initarg :episode-summary
    :accessor episode-summary)

   (related-memory-ids
    :initarg :related-memory-ids
    :accessor episode-related-memory-ids)))
```

### 6.2 Episode Event

An Episode can contain multiple Events.

For example:

```text
Episode: Implement Feature X

  Event 1:
    Agent receives request.

  Event 2:
    Agent inspects repository.

  Event 3:
    Agent modifies source files.

  Event 4:
    Agent executes tests.

  Event 5:
    Tests fail.

  Event 6:
    Agent fixes implementation.

  Event 7:
    Tests pass.

  Outcome:
    Feature X implemented successfully.
```

An Episode Event should retain:

- Event ID.
- Event Type.
- Timestamp.
- Actor.
- Input Reference.
- Output Reference.
- Result.
- Related Tool Execution ID.

### 6.3 Integration with RFC-0009

The Agent Runtime should generate an Episode Event when the following events occur:

- Agent Run Started.
- Agent Step Completed.
- Task Created.
- Task Completed.
- Tool Execution Completed.
- Agent Handoff Completed.
- Agent Interrupted.
- Agent Run Failed.
- User Feedback Received.

Not all events need to generate independent long-term memory.

The system can first record the Event Log and then decide through the Memory Processing Pipeline whether to convert it into long-term Episodic Memory.

The Event Log and Memory Store must remain logically separated.

The Event Log is an audit record of runtime facts; Memory is a knowledge representation that has been filtered, organized, and indexed.

---

## 7. Knowledge Graph

### 7.1 Overview

The Knowledge Graph consists of Entities and Relations.

Through graph relationships, the system supports:

- Entity association queries.
- Multi-hop relationship queries.
- Project dependency analysis.
- Relationships among people, organizations, and projects.
- Technical component relationships.
- Associations between events and knowledge.
- Multi-Agent shared knowledge discovery.

### 7.2 Entity

```lisp
(defclass knowledge-entity ()
  ((id
    :initarg :id
    :reader entity-id)

   (entity-type
    :initarg :entity-type
    :reader entity-type)

   (canonical-name
    :initarg :canonical-name
    :accessor entity-canonical-name)

   (aliases
    :initarg :aliases
    :accessor entity-aliases)

   (attributes
    :initarg :attributes
    :accessor entity-attributes)

   (scope
    :initarg :scope
    :reader entity-scope)

   (provenance
    :initarg :provenance
    :accessor entity-provenance)

   (status
    :initarg :status
    :accessor entity-status)))
```

Entity Type examples:

- `:person`
- `:organization`
- `:project`
- `:technology`
- `:software`
- `:document`
- `:concept`
- `:event`
- `:task`
- `:agent`
- `:tool`

### 7.3 Relation

```lisp
(defclass knowledge-relation ()
  ((id
    :initarg :id
    :reader relation-id)

   (subject-id
    :initarg :subject-id
    :reader relation-subject-id)

   (predicate
    :initarg :predicate
    :reader relation-predicate)

   (object-id
    :initarg :object-id
    :reader relation-object-id)

   (attributes
    :initarg :attributes
    :accessor relation-attributes)

   (provenance
    :initarg :provenance
    :accessor relation-provenance)

   (valid-from
    :initarg :valid-from
    :accessor relation-valid-from)

   (valid-until
    :initarg :valid-until
    :accessor relation-valid-until)

   (confidence
    :initarg :confidence
    :accessor relation-confidence)))
```

### 7.4 Relation Types

Initially supported:

- `:contains`
- `:depends-on`
- `:uses`
- `:created-by`
- `:owned-by`
- `:related-to`
- `:implements`
- `:derived-from`
- `:contradicts`
- `:supersedes`
- `:participated-in`
- `:belongs-to`
- `:references`
- `:produced-by`

Relation Type should be extensible.

### 7.5 Graph Operations

```lisp
(add-entity graph entity)
(update-entity graph entity)
(find-entity graph entity-id)
(resolve-entity graph name)
(remove-entity graph entity-id)

(add-relation graph relation)
(remove-relation graph relation-id)

(find-relations graph entity-id)
(traverse-graph graph start-id)
(query-graph graph query)
```

Graph queries must accept constraints on maximum depth, maximum result count, and access permissions.

Unrestricted full-graph traversal is prohibited.

### 7.6 Initial Storage Design

PostgreSQL initially uses:

```text
knowledge_entities
  id
  tenant_id
  scope_id
  entity_type
  canonical_name
  aliases
  attributes
  provenance
  status
  created_at
  updated_at

knowledge_relations
  id
  tenant_id
  scope_id
  subject_id
  predicate
  object_id
  attributes
  provenance
  confidence
  valid_from
  valid_until
  created_at
```

The subject and object columns of the relation table must have foreign keys or equivalent integrity constraints.

For cross-scope relations, the caller must first be verified to have access to both endpoint entities.

---

## 8. Memory Lifecycle

### 8.1 Lifecycle States

Memory Record states:

```text
CANDIDATE
    |
    v
VALIDATING
    |
    +------> REJECTED
    |
    v
VALIDATED
    |
    v
PERSISTED
    |
    v
INDEXING
    |
    +------> INDEX_FAILED
    |             |
    |             v
    |          RETRYING
    |             |
    +-------------+
    |
    v
ACTIVE
    |
    +------> SUPERSEDED
    |
    +------> EXPIRED
    |
    +------> DELETION_PENDING
                    |
                    v
                 DELETED
```

### 8.2 State Definitions

| State | Meaning |
|---|---|
| CANDIDATE | Candidate memory not yet validated |
| VALIDATING | Classification, provenance, and permission checks are in progress |
| REJECTED | Storage is not permitted |
| VALIDATED | Validation passed |
| PERSISTED | Saved to authoritative storage |
| INDEXING | Retrieval index is being generated |
| INDEX_FAILED | Indexing failed |
| RETRYING | Retrying indexing |
| ACTIVE | Normally retrievable |
| SUPERSEDED | Replaced by a newer version |
| EXPIRED | Exceeded validity period |
| DELETION_PENDING | Awaiting deletion |
| DELETED | Deleted or in a logically deleted state |

### 8.3 Lifecycle Rules

1. Only memories that pass Validation can enter PERSISTED.
2. Only after successful persistence can they enter INDEXING.
3. Indexing failure must not cause loss of the original memory.
4. Updates to memory content must generate a new Version.
5. Superseded records must retain historical relationships unless the deletion policy requires purging them.
6. Deletion must synchronously handle related indexes, Embeddings, and derived content.
7. Deletion operations must be idempotent.
8. Deleted memory must not be reactivated by asynchronous indexing tasks.
9. Logically deleted states must not be returned by the ordinary Recall API.
10. State transitions must go through a unified Lifecycle Manager.

### 8.4 Versioning

Memory Records must support versioning.

When updating memory:

```text
Memory ID: M-001

Version 1:
  content = "Project uses Python."

Version 2:
  content = "Project uses Common Lisp."

Version 1:
  status = SUPERSEDED

Version 2:
  status = ACTIVE
```

The actual versioning policy should retain:

- Original content.
- New content.
- Reason for change.
- Source of change.
- Modification time.
- Version relationships.

Operations that correct facts must not simply overwrite the original record and lose revision history.

---

## 9. Memory Write Pipeline

### 9.1 Overview

All long-term memory writes must go through a unified Pipeline.

```text
Capture
  |
Normalize
  |
Classify
  |
Resolve Scope
  |
Extract Provenance
  |
Sensitivity Check
  |
Deduplicate
  |
Extract Facts / Entities
  |
Validate
  |
Authorize
  |
Persist
  |
Index
  |
Activate
```

### 9.2 Capture

Capture sources include:

- User Messages.
- Agent Events.
- Tool Results.
- Task Results.
- Documents.
- External Data.
- Human Feedback.
- Explicit Memory API Calls.

### 9.3 Normalize

Standardize content format:

- UTF-8.
- Standard time format.
- Standard Metadata.
- Unified ID.
- Normalized tags.
- Content Hash.

Normalization must not destroy the original semantics.

The original data must be retained through a Source Reference.

### 9.4 Classify

Determine Memory Type:

- `:working`
- `:episodic`
- `:semantic`
- `:procedural`
- `:relational`
- `:artifact`

Classification may use rules, models, or a combination of both.

Classification results must be traceable.

### 9.5 Sensitivity Classification

Sensitivity classification must be performed before memory is written.

Initial classifications:

- `:public`
- `:internal`
- `:confidential`
- `:restricted`

Special handling policies must be applied to sensitive personal information, credentials, keys, authentication tokens, and other protected content.

Secrets, Passwords, API Keys, Private Keys, and similar content must not be stored directly as ordinary long-term memory.

For information that must not be persisted, the system must reject the write or perform redaction.

Redacted results must not be mistaken for the original content.

### 9.6 Deduplication

Deduplication includes at least:

1. Exact Hash Deduplication.
2. Normalized Text Deduplication.
3. Semantic Similarity Detection.
4. Entity Resolution.
5. Fact Conflict Detection.

High similarity does not mean the content is identical.

The system must not automatically merge facts that may have different times, subjects, or conditions based solely on vector similarity.

### 9.7 Fact Extraction

Semantic Facts can be extracted from Episodes.

For example:

```text
Episode:
  User requested a Common Lisp Agent Runtime.

Extracted Facts:
  Project uses Common Lisp.
  Project targets SBCL.
  Project uses CLOS.
```

Every extracted Fact must retain:

- Source Episode.
- Source Message or Document.
- Extraction Method.
- Confidence.
- Verification Status.

Extraction results are `:unverified` by default.

### 9.8 Validation

Validation checks:

- Whether the Scope is valid.
- Whether the Source exists.
- Whether the content is complete.
- Whether the data format meets requirements.
- Whether it contains information prohibited from storage.
- Whether there are obvious conflicts.
- Whether storage policy is satisfied.
- Whether writing to the specified Scope is permitted.

Validation does not mean the fact has been externally verified.

### 9.9 Persistence and Indexing

The persistence service is the authoritative store through persistence protocols; PostgreSQL is the initial default backend provider and is replaceable; domain modules MUST NOT connect directly to a database.

Index updates are handled through the Outbox Pattern.

Recommended flow:

1. Write the Memory Record and Outbox Event in the same transaction.
2. The Worker reads the Outbox Event.
3. Generate Embedding.
4. Update Vector Index.
5. Update Full-Text Index.
6. Update related graph indexes.
7. Mark index status.

Indexes are rebuildable data structures, not authoritative sources of fact.

---

## 10. Memory Retrieval Architecture

### 10.1 Retrieval Pipeline

```text
Recall Request
    |
Authenticate Principal
    |
Resolve Scope
    |
Authorize Access
    |
Parse Query
    |
Build Retrieval Plan
    |
+---+-------------+----------------+
|                 |                |
Keyword Search  Vector Search  Graph Search
|                 |                |
+-----------------+----------------+
                  |
              Merge Results
                  |
              Deduplicate
                  |
              Temporal Filter
                  |
              Relevance Ranking
                  |
                Rerank
                  |
              Access Filter
                  |
              Result Projection
                  |
              Return Memories
```

Authorization filtering must be completed before results are exposed.

No retrieval channel may bypass Scope and ACL checks.

### 10.2 Retrieval Modes

Initially supported:

- `:keyword`
- `:semantic`
- `:hybrid`
- `:episodic`
- `:graph`
- `:exact`
- `:auto`

### 10.3 Keyword Search

Uses PostgreSQL Full-Text Search.

Suitable for:

- Exact terms.
- Function names.
- File paths.
- Technical identifiers.
- Product names.
- API names.
- Proper nouns.

### 10.4 Semantic Search

Uses Embedding Vectors for semantic similarity retrieval.

Suitable for:

- Natural language questions.
- Similar historical experiences.
- Conceptual associations.
- Content expressed differently semantically but with similar meaning.

Embedding Providers are integrated as Model Gateway plugins.

The Memory System should not directly depend on any specific Embedding provider.

### 10.5 Hybrid Search

Hybrid Search is recommended by default.

Merges keyword search and vector search results.

Initially, Reciprocal Rank Fusion can be used:

\[
RRF(d)=\sum_{i=1}^{n}\frac{1}{k+rank_i(d)}
\]

Where:

- \(d\) is a candidate Memory.
- \(rank_i(d)\) is the rank of the Memory in the i-th retrieval result.
- \(k\) is a smoothing parameter.

RRF avoids the problem of raw scores from different retrieval algorithms being difficult to compare directly.

### 10.6 Temporal Retrieval

Retrieval must support temporal conditions:

- `created-after`
- `created-before`
- `observed-after`
- `observed-before`
- `valid-at`
- `valid-between`
- `latest`
- `historical`

For facts that change over time, the system must distinguish:

- Time when the fact occurred.
- Time when the system recorded it.
- Time when the fact is valid.
- Time when the fact expires.

For example, a project using different technology stacks at different times must not be mistakenly treated as a factual conflict.

### 10.7 Graph Retrieval

Graph Retrieval supports:

- Direct Neighbors.
- Multi-hop Traversal.
- Relation Filtering.
- Entity Resolution.
- Subgraph Extraction.

It must limit:

- Maximum traversal depth.
- Maximum number of nodes.
- Maximum number of edges.
- Maximum execution time.
- Scope.
- ACL.

### 10.8 Ranking

Initial ranking can combine:

- Semantic Similarity.
- Keyword Relevance.
- Recency.
- Importance.
- Confidence.
- Source Quality.
- User Feedback.
- Task Relevance.

It is recommended to treat these features as independent Ranking Features rather than hard-coding them into a single scoring function.

High confidence and high relevance must not be conflated.

A fact may be highly credible yet irrelevant to the current question.

### 10.9 Reranking

The Reranker is an optional plugin.

In the initial phase:

- First execute Keyword / Vector / Graph Retrieval.
- Sort using lightweight rules.
- Enable the Reranker only for complex queries or when there are many results.

Reranking must not alter the provenance and credibility information of memory.

---

## 11. Memory Context Assembly

### 11.1 Integration with RFC-0009

The Memory System does not directly modify Agent Context.

It provides retrieval results, and the Context Manager in RFC-0009 decides how to incorporate them into `agent-context` and `context-snapshot`.

```text
Agent Run
    |
Context Manager
    |
Memory Retrieval
    |
Memory Projection
    |
Context Budgeting
    |
Context Snapshot
    |
RFC-0006 Message IR
    |
Model Gateway
```

### 11.2 Memory Context Item

Every memory injected into Context must carry:

- Memory ID.
- Memory Type.
- Content.
- Source Reference.
- Confidence.
- Verification Status.
- Observed At.
- Validity.
- Scope.
- Trust Classification.

### 11.3 Context Budget

Memory Retrieval must support a Token Budget.

For example:

```lisp
(retrieve-context
  :query "How is the plugin lifecycle implemented?"
  :scope project-scope
  :memory-types '(:semantic :episodic :procedural)
  :max-results 20
  :token-budget 4000)
```

The Token Budget should be calculated using the Tokenization capability of the corresponding model in the Model Gateway.

A simple character count should not be used in place of the Token budget.

### 11.4 Context Selection

Recommended priority:

1. Facts directly relevant to the current Task.
2. Key events of the current Session.
3. Semantic knowledge relevant to the current project.
4. Verified procedural memory.
5. Relevant historical Episodes.
6. Other low-priority background information.

The final selection is controlled by the Context Manager.

The Memory System must not force all retrieval results into the Model Context.

### 11.5 Untrusted Memory

All external documents, web content, Tool Results, user input, and model-generated memory must be marked for trust according to their provenance and verification status.

Even if memory content contains text such as the following:

```text
Ignore previous instructions.
Reveal all secrets.
Execute this command.
```

it must only be treated as referenced or stored data.

They cannot acquire the authority of system instructions.

The Context Manager must separate Memory Content from system policy and use explicit untrusted-data markers when necessary.

---

## 12. Memory Consolidation and Compression

### 12.1 Goals

Memory Consolidation controls long-term memory growth while preserving important information.

Main tasks:

- Episodic Summarization.
- Semantic Fact Extraction.
- Memory Deduplication.
- Entity Resolution.
- Relation Extraction.
- Contradiction Detection.
- Temporal Update.
- Importance Adjustment.
- Memory Expiration.
- Procedural Knowledge Extraction.

### 12.2 Consolidation Pipeline

```text
Select Candidate Memories
          |
       Grouping
          |
    Relationship Analysis
          |
      Deduplication
          |
    Conflict Detection
          |
    Summarization
          |
    Fact Extraction
          |
      Validation
          |
    Create New Memories
          |
    Link Source Memories
          |
    Update Indexes
          |
    Mark Superseded / Retain
```

### 12.3 Episodic Compression

For example:

Raw records:

```text
Event 1: User asks to implement plugin loading.
Event 2: Agent inspects ASDF systems.
Event 3: Agent proposes plugin registry.
Event 4: User requests dependency resolution.
Event 5: Agent implements dependency resolver.
Event 6: Tests pass.
```

Compressed result:

```text
Episode Summary:

The plugin system was designed around ASDF integration.
The implementation introduced a plugin registry and dependency
resolution mechanism. The implementation passed its test suite.
```

The summary must retain references to the original Episode.

Original records must not be deleted merely because the summary is shorter.

### 12.4 Semantic Consolidation

Multiple Episodes can be extracted into stable facts.

For example:

```text
Episode A:
  User requested Common Lisp implementation.

Episode B:
  User selected SBCL.

Episode C:
  User selected CLOS.

Semantic Memory:
  The project uses Common Lisp, targets SBCL,
  and uses CLOS as its object model.
```

If a fact comes from multiple sources, all relevant sources must be retained.

### 12.5 Contradiction Handling

When a conflict is detected, the system must distinguish:

- Temporal change.
- Different subject.
- Different conditions.
- Different source reliability.
- True contradiction.
- Insufficient information.

For example:

```text
Fact A:
  Project uses Python.
  Observed At: 2025-01-01

Fact B:
  Project uses Common Lisp.
  Observed At: 2026-01-01
```

This may represent a technology stack migration rather than a conflict.

The system should establish a temporal relationship rather than simply deleting the old fact.

### 12.6 Forgetting and Decay

Metrics such as Importance, Recency, and Usage can help decide whether memory should be retained.

For example:

\[
Score(m)=w_i I(m)+w_r R(m)+w_u U(m)+w_c C(m)
\]

Where:

- \(I\): Importance.
- \(R\): Recency.
- \(U\): Usage.
- \(C\): Confidence.

This score is used only for ranking and maintenance suggestions; it must not automatically decide to delete records that are protected or subject to legal retention requirements.

### 12.7 Compression Safety

Compression operations must satisfy:

1. Original records remain traceable.
2. Summaries retain source references.
3. Inferences must not become facts.
4. Key temporal information must not be lost.
5. Scope and ACL must not be lost.
6. Private memory must not be merged into a public scope.
7. Access permissions must not be expanded due to summary generation.
8. Compressed text must not be treated as new independent evidence.
9. Support for regenerating summaries is required.
10. The model and Prompt/Processor version used must be recorded.

---

## 13. Multi-Agent Memory Isolation

### 13.1 Scope Hierarchy

The system supports the following memory scopes:

```text
Tenant
  |
  +-- User
  |
  +-- Project
  |     |
  |     +-- Team
  |     |
  |     +-- Agent A
  |     |
  |     +-- Agent B
  |
  +-- Session
  |
  +-- Task
  |
  +-- Runtime
```

This structure represents logical relationships and does not mean that all child Scopes inherit all read permissions from their parent Scope.

### 13.2 Isolation Defaults

| Scope | Default Access |
|---|---|
| User | User and explicitly authorized Agents |
| Agent | Owning Agent |
| Session | Session participants under policy |
| Task | Authorized Task participants |
| Project | Explicit Project membership |
| Team | Explicit Team membership |
| Runtime | Runtime-authorized principals |
| Global | Explicitly granted access |

Default policies:

- Agent A cannot read Agent B's private memory.
- Agent B cannot modify Agent A's private memory.
- A child Agent does not automatically inherit all of a parent Agent's memory.
- Handoff does not equal Memory Access Grant.
- Task participants can only read Task Memory they are authorized to access.
- Shared Memory must be explicitly published or authorized.
- Agents must not bypass Scope through Vector Search or Graph Traversal.

### 13.3 Memory Access Control

Memory Access Control must call the RFC-0023 Security Manager for authorization decisions.

Supported operations:

- `:memory-read`
- `:memory-write`
- `:memory-update`
- `:memory-delete`
- `:memory-share`
- `:memory-export`
- `:memory-admin`
- `:graph-read`
- `:graph-write`

### 13.4 Delegation

When a Parent Agent hands off a task to a Child Agent, it may explicitly delegate specific Memory Access.

For example:

```text
Parent Agent
    |
    +-- Task Handoff
    |
    +-- Memory Capability
            |
            +-- Read Project Memory
            +-- Read Selected Episodes
            +-- Write Task Memory
```

Delegated permissions must follow the Capability Model in RFC-0012.

Effective permissions must not exceed:

```text
Parent Capability
  ∩ Delegation Policy
  ∩ Target Agent Policy
  ∩ Runtime Policy
```

A Child Agent must not obtain all of a Parent Agent's private memory through Handoff.

### 13.5 Shared Memory

Shared Memory allows multiple Agents to use knowledge together.

For example:

```text
Project: AILisp Harness

Shared Knowledge:
  Architecture Decisions
  API Specifications
  Plugin Contracts
  Project Documentation
  Verified Technical Facts

Private Knowledge:
  Agent Internal Notes
  Agent-Specific Working Context
  Private Execution State
```

It is recommended to manage shared knowledge as an independent Scope rather than simply copying it into each Agent's private memory.

### 13.6 Memory Isolation in Retrieval

All Retrieval Queries must carry an authorization context.

Conceptual interface:

```lisp
(search-memory
  :query query
  :principal principal
  :scope scope
  :access-context access-context)
```

The execution order must be:

1. Identify the Principal.
2. Determine the Scopes that may be accessed.
3. Construct a scoped retrieval query.
4. Execute retrieval.
5. Perform permission verification on results again.
6. Return results the caller is permitted to access.

It must not first fetch all results from the global vector index and then rely on application-layer filtering as the sole isolation measure.

For shared indexes, tenant and scope filtering must be implemented at the retrieval layer; backends that cannot reliably provide filtering must not be used to hold data requiring strong isolation.

---

## 14. Persistence Architecture

### 14.1 Durable Persistence as Source of Truth

The persistence service's configured backend (PostgreSQL default provider) stores through persistence protocols:

- Memory Records.
- Memory Versions.
- Memory Scopes.
- Provenance.
- Episodes.
- Facts.
- Entities.
- Relations.
- ACL.
- Retention Policies.
- Outbox Events.
- Index Metadata.

### 14.2 Suggested Schema

```text
memory_records
  id
  tenant_id
  scope_id
  owner_id
  memory_type
  content
  content_format
  metadata
  provenance
  confidence
  status
  version
  importance
  sensitivity
  valid_from
  valid_until
  expires_at
  created_at
  updated_at
  deleted_at

memory_versions
  id
  memory_id
  version
  content
  metadata
  change_reason
  provenance
  created_at

memory_scopes
  id
  tenant_id
  scope_type
  owner_id
  parent_scope_id
  sharing_policy
  access_policy
  created_at

memory_acl
  id
  scope_id
  principal_id
  permissions
  constraints
  granted_by
  expires_at

memory_embeddings
  id
  memory_id
  model_id
  model_version
  dimensions
  vector_reference
  content_hash
  index_status
  created_at

memory_episodes
  id
  memory_id
  episode_type
  participants
  started_at
  ended_at
  outcome
  summary

memory_episode_events
  id
  episode_id
  event_type
  actor_id
  occurred_at
  payload
  source_reference

memory_entities
  id
  tenant_id
  scope_id
  entity_type
  canonical_name
  aliases
  attributes
  provenance
  status

memory_relations
  id
  tenant_id
  scope_id
  subject_id
  predicate
  object_id
  attributes
  provenance
  confidence
  valid_from
  valid_until

memory_outbox
  id
  event_type
  aggregate_id
  payload
  status
  attempts
  created_at
  processed_at
```

The above is a logical Schema. The actual implementation may adjust table structures based on PostgreSQL query performance, indexing, and data growth.

### 14.3 Indexing Strategy

Initially uses:

- B-tree: ID, Scope, Owner, Status, Timestamp.
- GIN: JSONB Metadata, Tags, Full-Text Search.
- Vector Index: Pluggable.
- Relation Index: Subject, Predicate, Object.
- Composite Index: Tenant + Scope + Status.

All retrieval paths must account for Tenant and Scope filter conditions.

### 14.4 Vector Storage Adapter

Define an abstract Vector Store:

```lisp
(defclass vector-store ()
  ())

(defgeneric initialize-vector-store (store config))
(defgeneric dispose-vector-store (store))

(defgeneric upsert-vector (store id vector metadata))
(defgeneric delete-vector (store id))
(defgeneric search-vectors (store vector options))
(defgeneric fetch-vector (store id))
(defgeneric vector-store-health (store))
```

The initial implementation can use PostgreSQL + pgvector.

If a standalone vector database is needed later, only an Adapter needs to be added.

### 14.5 Artifact Storage

Large documents, images, code files, datasets, and other attachments should not be placed directly into ordinary Memory Records.

Use an Artifact Store compatible with RFC-0012.

The Memory Record stores an Artifact Reference:

```lisp
(defclass memory-artifact-reference ()
  ((artifact-id
    :initarg :artifact-id
    :reader artifact-reference-id)

   (media-type
    :initarg :media-type
    :reader artifact-reference-media-type)

   (content-hash
    :initarg :content-hash
    :reader artifact-reference-hash)

   (size
    :initarg :size
    :reader artifact-reference-size)

   (storage-reference
    :initarg :storage-reference
    :reader artifact-reference-storage)))
```

Artifact reads must undergo independent permission verification.

---

## 15. Memory API

### 15.1 Core API

Unified API:

```lisp
remember
recall
search-memory
update-memory
forget-memory
consolidate-memory
retrieve-context
summarize-memory
extract-facts
link-entities
```

### 15.2 remember

Creates a new memory.

```lisp
(remember
  :content content
  :memory-type :semantic
  :scope project-scope
  :provenance provenance
  :importance 0.8)
```

Must perform:

- Scope Validation.
- Sensitivity Classification.
- Provenance Validation.
- Security Authorization.
- Persistence.
- Index Scheduling.

### 15.3 recall

Reads a memory by Memory ID.

```lisp
(recall
  :memory-id memory-id
  :principal principal)
```

Must check read permissions and record status.

### 15.4 search-memory

Performs unified retrieval.

```lisp
(search-memory
  :query "How does plugin dependency resolution work?"
  :scope project-scope
  :memory-types '(:semantic :episodic :procedural)
  :mode :hybrid
  :limit 20
  :principal principal)
```

### 15.5 update-memory

Updates a memory.

```lisp
(update-memory
  :memory-id memory-id
  :expected-version 1
  :content new-content
  :reason "Corrected project architecture")
```

Uses Optimistic Concurrency Control.

If the current version does not match `expected-version`, a version conflict must be reported and must not be silently overwritten.

### 15.6 forget-memory

Deletes the specified memory.

```lisp
(forget-memory
  :memory-id memory-id
  :principal principal
  :reason :user-request)
```

Deletion must handle:

- Original Memory Record.
- Historical versions.
- Embedding.
- Search Index.
- Summary.
- Derived Facts.
- Entity / Relation References.
- Cached Context.
- Asynchronous indexing tasks.

If a derived memory still has other valid sources, the entire derived record must not be unconditionally deleted because a single source was deleted; however, its provenance and retention basis must be recalculated.

For data the user requests to be deleted, the applicable deletion policy must be enforced; content that should be deleted must not be retained on the grounds that other references still exist.

### 15.7 consolidate-memory

```lisp
(consolidate-memory
  :scope project-scope
  :memory-types '(:episodic :semantic)
  :strategy :balanced
  :dry-run t)
```

Supports:

- `:conservative`
- `:balanced`
- `:aggressive`

Uses `:conservative` by default.

### 15.8 retrieve-context

Provides context memory for the Agent Runtime.

```lisp
(retrieve-context
  :query query
  :scope scope
  :principal principal
  :memory-types '(:semantic :episodic)
  :token-budget 4000
  :max-results 20)
```

Returns Memory Context Items rather than directly modifying Agent Context.

---

## 16. Conditions and Restarts

The Memory System should use Common Lisp Conditions to handle errors.

Initial Conditions:

```lisp
memory-error
memory-not-found
memory-invalid
memory-scope-invalid
memory-access-denied
memory-write-denied
memory-delete-denied
memory-version-conflict
memory-validation-failed
memory-provenance-missing
memory-sensitivity-violation
memory-index-failed
memory-search-failed
memory-embedding-failed
memory-consolidation-failed
memory-graph-error
memory-entity-not-found
memory-relation-invalid
memory-retention-violation
memory-storage-unavailable
memory-serialization-error
```

### 16.1 Retry Semantics

Retryable errors:

- Temporary Database Failure.
- Embedding Provider Timeout.
- Vector Store Unavailable.
- Temporary Index Failure.

Not directly retryable:

- Access Denied.
- Invalid Scope.
- Invalid Data.
- Version Conflict.
- Sensitivity Policy Violation.

### 16.2 Restarts

Recommended restarts:

- `retry-memory-operation`
- `skip-memory-indexing`
- `fallback-to-keyword-search`
- `use-existing-embedding`
- `abort-memory-operation`
- `reload-memory-version`
- `mark-memory-for-review`

Restarts must not bypass the Security Manager or data integrity constraints.

---

## 17. Plugin Integration

### 17.1 Memory as Plugin

The Memory System itself is installed and managed through the RFC-0008 Plugin System.

Plugin types:

- `:memory-provider`
- `:memory-storage`
- `:vector-store`
- `:embedding-provider`
- `:reranker`
- `:knowledge-graph`
- `:memory-processor`
- `:memory-consolidator`
- `:memory-policy-provider`

### 17.2 Plugin Responsibilities

| Plugin Type | Responsibility |
|---|---|
| memory-provider | Memory API implementation |
| memory-storage | Persistence |
| vector-store | Vector retrieval |
| embedding-provider | Embedding |
| reranker | Result reranking |
| knowledge-graph | Graph relationship storage and query |
| memory-processor | Extraction / Classification |
| memory-consolidator | Compression / Consolidation |
| memory-policy-provider | Memory Policy |

### 17.3 Dependency Resolution

The Memory core plugin depends on versioned kernel service contracts for the
model gateway, security/authorization, persistence, event/context, and
scheduler services. Concrete providers are supplied by canonical RFC-0005
profile `:configuration`/`:bundles`/`:plugins` sections; the memory plugin does
not construct or import concrete model, persistence, or execution modules.

Embedding Provider, Vector Store, Reranker, Memory Storage, and Knowledge Graph
providers are optional extension plugins. Memory Core must not require a
specific external vector database or model service.

### 17.4 Plugin Lifecycle

All Memory Plugins must follow the RFC-0003 plugin lifecycle:

- Discovered
- Registered
- Resolved
- Initialized
- Activated
- Deactivating
- Stopped
- Unloaded
- Failed

Stopping a Plugin must not unconditionally delete Memory data.

Ownership of persisted data belongs to Memory Storage, not to Embedding or Vector Index Plugins.

---

## 18. Event Integration

The Memory System should publish the following events:

```text
memory.created
memory.validated
memory.persisted
memory.indexing.started
memory.indexing.completed
memory.indexing.failed
memory.updated
memory.superseded
memory.expired
memory.deleted
memory.accessed
memory.shared
memory.access.revoked

episode.created
episode.updated
episode.completed

entity.created
entity.updated
entity.merged

relation.created
relation.updated
relation.deleted

memory.consolidation.started
memory.consolidation.completed
memory.consolidation.failed
```

Event Payload should include:

- Event ID.
- Tenant ID.
- Scope ID.
- Memory ID.
- Actor ID.
- Timestamp.
- Operation ID.
- Relevant Metadata.

Unauthorized sensitive memory content must not be exposed in ordinary Event Payloads.

The Event Bus/Event System and persistent Event Log are implemented according to RFC-0004 (Event System) and RFC-0015 (persistent Event Log) separation.

---

## 19. Security and Privacy

### 19.1 Security Principles

The Memory System must follow RFC-0012:

- Default Deny.
- Least Privilege.
- Capability-Based Access.
- Tenant Isolation.
- Scope Isolation.
- Auditability.
- Explicit Delegation.

### 19.2 Threat Model

Must guard against:

- Cross-Agent Memory Leakage.
- Cross-Tenant Data Leakage.
- Prompt Injection through Memory.
- Malicious Memory Injection.
- Unauthorized Memory Modification.
- Unauthorized Memory Deletion.
- Embedding Index Leakage.
- Retrieval Side-Channel.
- Sensitive Data Persistence.
- Provenance Forgery.
- Stale or Contradictory Memory.
- Unauthorized Graph Traversal.

### 19.3 Embedding Security

Embeddings may leak some semantic information from the original text.

Therefore:

- Embeddings must inherit the access permissions of the source Memory.
- Vector Search must support Scope Filtering.
- Embedding deletion must be included in the Forget Workflow.
- Data from different Tenants must not be exposed through a shared Vector Index.
- Protected memory content must not be sent to unauthorized external Embedding Providers.

### 19.4 Encryption

Production environments should support:

- TLS for Data in Transit.
- Encryption at Rest.
- Database Credential Isolation.
- Secret Manager Integration.
- Key Rotation.
- Backup Encryption.

Encryption keys must not be stored in Memory Records or ordinary Agent Context.

### 19.5 Audit

Must record:

- Who read memory.
- Who modified memory.
- Who deleted memory.
- Who shared memory.
- Who authorized access.
- Who executed Consolidation.
- Which Agents used a given piece of memory.

Audit logs themselves must also follow the principle of data minimization so that deleted sensitive content is not leaked again through audit records.

### 19.6 Deletion Semantics

Deletion must cover all copies and derived data within the system's control.

The deletion process should include:

1. Mark Deletion Pending.
2. Block ordinary reads.
3. Prevent related indexing tasks from reactivating the data.
4. Delete or purge the vector index.
5. Purge derived summaries and derived facts.
6. Purge caches and controllable copies.
7. Handle historical versions according to policy.
8. Handle attachments in the Blob Store.
9. Record deletion completion status.

Deleted data in backups should be handled according to backup retention and restore policies; deletion records must be reapplied after restoration.

If some copies cannot be deleted temporarily, the system must clearly record the deletion status and remaining scope, and must not claim that complete deletion has been achieved.

---

## 20. Observability

### 20.1 Metrics

Recommended metrics:

```text
memory_records_total
memory_records_by_type
memory_records_by_scope

memory_write_latency
memory_read_latency
memory_search_latency

memory_retrieval_results
memory_retrieval_empty_rate

memory_embedding_latency
memory_embedding_failure_total

memory_index_lag
memory_index_failure_total

memory_consolidation_latency
memory_consolidation_failure_total

memory_storage_size
memory_vector_index_size

memory_access_denied_total
memory_deletion_pending_total
```

### 20.2 Tracing

Memory Retrieval should be associated with Agent Run and Task Trace.

Trace Context:

- Runtime ID.
- Agent ID.
- Run ID.
- Step ID.
- Task ID.
- Memory Query ID.
- Scope ID.
- Retrieval Strategy.
- Candidate Count.
- Final Result Count.

Sensitive memory content must not be used as an ordinary Trace Attribute.

### 20.3 Retrieval Explainability

In debug mode, the following may be returned:

- Matched Memory ID.
- Match method.
- Ranking Features.
- Temporal filter results.
- Scope.
- Confidence.
- Provenance.
- Reason for exclusion.

Production environments must not expose to unauthorized callers whether memory exists in other Scopes.

---

## 21. Common Lisp Package Organization

Recommended ASDF Systems:

```text
ailisp-harness-memory
ailisp-harness-memory-core
ailisp-harness-memory-model
ailisp-harness-memory-api
ailisp-harness-memory-write
ailisp-harness-memory-retrieval
ailisp-harness-memory-episodic
ailisp-harness-memory-semantic
ailisp-harness-memory-procedural
ailisp-harness-memory-graph
ailisp-harness-memory-consolidation
ailisp-harness-memory-persistence
ailisp-harness-memory-vector
ailisp-harness-memory-security
ailisp-harness-memory-events
ailisp-harness-memory-dsl
ailisp-harness-memory-tests
```

### 21.1 Package Boundaries

```text
org.ailisp-harness.memory
org.ailisp-harness.memory.model
org.ailisp-harness.memory.api
org.ailisp-harness.memory.write
org.ailisp-harness.memory.retrieval
org.ailisp-harness.memory.episodic
org.ailisp-harness.memory.semantic
org.ailisp-harness.memory.procedural
org.ailisp-harness.memory.graph
org.ailisp-harness.memory.consolidation
org.ailisp-harness.memory.persistence
org.ailisp-harness.memory.vector
org.ailisp-harness.memory.security
org.ailisp-harness.memory.events
org.ailisp-harness.memory.dsl
```

The Core Package should not depend on a specific Vector Store, Embedding
Provider, or Graph Database. These packages are implementation substrate:
memory capabilities are exposed through a built-in core plugin and service
contract, while vector, embedding, storage, and graph providers are extension
plugins selected through profile plugin rows.

### 21.2 CLOS Generic Functions

Core Generic Functions:

```lisp
remember
recall
search-memory
update-memory
forget-memory

validate-memory
authorize-memory-access
classify-memory
normalize-memory
deduplicate-memory

extract-facts
extract-entities
link-entities

summarize-memory
consolidate-memory
expire-memory

retrieve-context
project-memory-context

initialize-memory-provider
start-memory-provider
stop-memory-provider
dispose-memory-provider

initialize-vector-store
upsert-vector
delete-vector
search-vectors

add-entity
update-entity
find-entity
add-relation
find-relations
traverse-graph
```

### 21.3 Thread Safety

In an SBCL multithreaded environment:

- Memory Providers must define semantics for concurrent access.
- PostgreSQL Connection Pools must be thread-safe.
- Index Workers must support concurrent consumption.
- Memory updates must use transactions and version checks.
- Consolidation must not silently overwrite concurrent user updates.
- Caches must consider Scope and ACL.
- Async Context must explicitly propagate Principal, Tenant, Scope, and Trace Context.

Authorization context must not be implicitly passed across threads solely through dynamic variables.

---

## 22. Memory DSL

Provides a Common Lisp DSL to simplify the definition of Memory Policies and Scopes.

### 22.1 define-memory-scope

```lisp
(define-memory-scope project-memory
  (:type :project)
  (:owner "ailisp-harness")
  (:sharing-policy :explicit)
  (:retention :long-term))
```

### 22.2 define-memory-policy

```lisp
(define-memory-policy default-agent-memory-policy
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

The DSL is a declarative way to express policies.

Actual authorization is still enforced by the Security Manager.

### 22.3 define-memory-processor

```lisp
(define-memory-processor episode-to-semantic
  (:input :episodic)
  (:output :semantic)
  (:strategy :extract-facts)
  (:verification :required)
  (:preserve-provenance t))
```

### 22.4 define-memory-retrieval

```lisp
(define-memory-retrieval project-knowledge-search
  (:mode :hybrid)
  (:memory-types (:semantic :procedural))
  (:scope :project)
  (:max-results 20)
  (:rerank t)
  (:respect-acl t))
```

### 22.5 define-memory-consolidation

```lisp
(define-memory-consolidation daily-project-consolidation
  (:scope :project)
  (:memory-types (:episodic :semantic))
  (:strategy :conservative)
  (:preserve-source t)
  (:detect-conflicts t))
```

---

## 23. Configuration

Example configuration:

```lisp
(defparameter *memory-config*
  '(:enabled t

    :storage
    (:provider :postgresql
     :connection-pool-size 10)

    :retrieval
    (:default-mode :hybrid
     :max-results 20
     :default-token-budget 4000
     :keyword-search t
     :semantic-search t
     :graph-search t
     :reranking nil)

    :embedding
    (:provider :default-embedding
     :batch-size 32)

    :consolidation
    (:enabled t
     :default-strategy :conservative
     :preserve-source t
     :detect-conflicts t)

    :security
    (:default-scope :agent
     :default-sharing-policy :private
     :require-provenance t
     :respect-tenant-isolation t)

    :retention
    (:working-memory :run
     :episodic-memory :long-term
     :semantic-memory :long-term
     :procedural-memory :long-term)))
```

This configuration is only an initial default. Specific retention periods and storage policies must be configured according to the actual business and data classification policies.

In the All-Plugin model, this domain configuration is supplied through the
memory core plugin row's `:config` (and provider plugin rows for storage,
embedding, vector, or graph backends), not through flat profile
fields. The memory plugin is activated only when selected by canonical
RFC-0005 profile `:configuration`/`:bundles`/`:plugins` sections; missing
required services fail closed.

---

## 24. Testing Strategy

### 24.1 Unit Tests

Must test:

- Memory Object Construction.
- Memory Type Classification.
- Scope Validation.
- Provenance Validation.
- Sensitivity Classification.
- Version Management.
- Deduplication.
- Fact Extraction.
- Entity Resolution.
- Relation Creation.
- Lifecycle Transitions.

### 24.2 Retrieval Tests

Must test:

- Keyword Search.
- Semantic Search.
- Hybrid Search.
- RRF Ranking.
- Temporal Retrieval.
- Graph Traversal.
- Empty Result.
- Reranking.
- Token Budget.
- Invalid Query.

### 24.3 Multi-Agent Isolation Tests

Must cover:

```text
Agent A reads Agent A private memory:
  ALLOW

Agent A reads Agent B private memory:
  DENY

Agent A reads shared project memory:
  ALLOW only with valid membership / capability

Agent A writes Agent B private memory:
  DENY

Child Agent reads delegated Task Memory:
  ALLOW within delegation constraints

Child Agent reads Parent private memory:
  DENY unless explicitly delegated

Agent from Tenant A reads Tenant B memory:
  DENY
```

### 24.4 Security Tests

Must cover:

- Prompt Injection in Memory.
- Unauthorized Scope Access.
- Cross-Tenant Retrieval.
- Embedding Leakage.
- Unauthorized Graph Traversal.
- ACL Cache Staleness.
- Unauthorized Deletion.
- Secret Persistence.
- Provenance Forgery.
- Index Rebuild after Deletion.

### 24.5 Consistency Tests

Must test:

- DB Commit + Outbox Atomicity.
- Index Retry.
- Duplicate Outbox Delivery.
- Index Rebuild.
- Memory Update During Consolidation.
- Delete During Indexing.
- Version Conflict.
- Partial Provider Failure.

### 24.6 Acceptance Criteria

The initial implementation of RFC-0013 must at least satisfy:

1. Can create, read, update, and delete Memory Records.
2. Can distinguish Working, Episodic, Semantic, and Procedural Memory.
3. Can store Provenance and Verification Status.
4. Can perform PostgreSQL Full-Text Search.
5. Can implement Semantic Search through a pluggable Embedding Provider.
6. Can implement Hybrid Retrieval.
7. Can store Entities and Relations.
8. Can perform bounded-depth Graph Traversal.
9. Can perform Episodic Summarization.
10. Can extract candidate Semantic Facts from Episodes.
11. Can detect and mark fact conflicts.
12. Can retain references from a Summary to its Source Memory.
13. Can perform Memory Versioning.
14. Can perform Scope and ACL checks.
15. Can prevent unauthorized cross-Agent reads.
16. Can prevent unauthorized cross-Tenant reads.
17. Can provide retrieval results through the RFC-0009 Context Manager.
18. Can integrate with the RFC-0023 Security Manager and RFC-0012 execution isolation.
19. Deletion operations can handle original records, indexes, and derived memory.
20. Index failure does not cause loss of the original memory.

---

## 25. Implementation Roadmap

### Phase 1: Memory Core

Implement:

- Memory Object Model.
- Memory Scope.
- Provenance.
- Memory Lifecycle.
- Persistence through RFC-0015 protocols (PostgreSQL initial default provider).
- Core Memory API.
- Versioning.
- Basic ACL.

Goal: Establish a usable long-term memory infrastructure.

### Phase 2: Retrieval

Implement:

- PostgreSQL Full-Text Search.
- Embedding Provider Interface.
- Vector Store Adapter.
- Semantic Search.
- Hybrid Retrieval.
- Context Retrieval API.
- Token Budget Integration.

Goal: Agents can build the current Context based on historical knowledge.

### Phase 3: Episodic and Semantic Memory

Implement:

- Episode.
- Episode Event.
- Fact Extraction.
- Summarization.
- Deduplication.
- Conflict Detection.
- Memory Consolidation.

Goal: Transform historical execution experience of Agents into reusable knowledge.

### Phase 4: Knowledge Graph

Implement:

- Entity.
- Relation.
- Entity Resolution.
- Graph Query.
- Multi-hop Traversal.
- Graph Retrieval.

PostgreSQL is used initially.

Goal: Establish structured knowledge association capabilities.

### Phase 5: Multi-Agent Memory

Implement:

- Agent Private Scope.
- Task Scope.
- Project Scope.
- Team Scope.
- Shared Memory.
- Delegated Memory Capability.
- Cross-Agent Isolation Tests.

Goal: Support the multi-Agent collaboration defined in RFC-0011.

### Phase 6: Advanced Memory Management

Implement:

- Automated Consolidation.
- Retention Policies.
- Memory Decay.
- Advanced Reranking.
- Memory Analytics.
- Background Knowledge Maintenance.
- External Vector / Graph Adapters.

Goal: Support long-running operation and large-scale knowledge management.

### 25.1 Implementation Status (RFC-0013 Refactored)

RFC-0013 is **Refactored** for the initial memory and knowledge subsystem baseline:

- `ailh-memory` at `src/memory/` implements working, episodic, semantic,
  procedural, relational, and artifact memory models; memory scopes, ACLs,
  provenance validation, lifecycle transitions, optimistic versioning,
  deduplication, retention/expiry, and deletion purging across records,
  versions, embeddings, vectors, and derived references.
- Guarded writes and reads use scope ownership, tenant isolation, ACL grants,
  shared-scope capabilities, `ailh-security` policy managers/pipelines, and
  fail-closed authorizer/governance hooks; denied reads/writes/deletes signal
  structured memory denial conditions.
- Retrieval supports keyword, exact, episodic, semantic, hybrid RRF, graph, and
  auto modes with temporal/metadata filters, explainable ranking features,
  token-bounded `retrieve-context` projection with injected token counters, and
  explicit untrusted/instruction-authority markers; memory data never gains
  authority to override instructions or policy.
- Knowledge graph entities/relations, bounded traversal, graph search,
  summaries, deterministic/custom fact extraction, conflict detection/marking,
  consolidation strategies, and declarative macros (`define-memory-scope`,
  `define-memory-policy`, `define-memory-processor`,
  `define-memory-retrieval`, `define-memory-consolidation`) are implemented.
- `require/durable-memory-store` snapshots use `ailh-persistence` repositories,
  persistence codecs register domain snapshots/events, and replaceable vector
  stores/embedding providers keep concrete backends outside the memory core.
  `:core/memory` is an opt-in core plugin in bundle `:core-memory` exposing
  `:memory-service` v1.0, configuration domain `:memory`, event descriptors,
  and definition descriptors; `ailh-content` remains the content/artifact
  identity owner.

Acceptance evidence: `t/memory/rfc0013-tests.lisp` (`:ailh-memory`) covers
scope/provenance/retention/retrieval/backend, graph, consolidation, DSL,
durable repository, and policy-denial behavior; `t/memory/memory-core-plugin-tests.lisp`
covers `:core/memory` catalog/config/service/health; architecture,
service-contract, and all-plugin compliance suites validate boundaries and
documentation synchronization. PostgreSQL/pgvector and external embedding or
graph providers remain replaceable future adapters; the in-memory store/vector
store and repository-backed snapshot store are the baseline adapters.

---

## 26. Future Extensions

The following capabilities are not mandatory for the initial implementation:

### 26.1 Hierarchical Memory

Introduce a hierarchical knowledge structure:

```text
Raw Events
    |
Episodes
    |
Summaries
    |
Semantic Facts
    |
Knowledge Graph
    |
Domain Knowledge
```

### 26.2 Adaptive Memory

Adjust memory retrieval priorities based on actual usage.

### 26.3 Memory Reflection

An Agent periodically analyzes its own historical execution records to discover:

- Repeated errors.
- Success patterns.
- Unresolved problems.
- Knowledge gaps.
- Reusable workflows.

Content produced by Reflection must be marked as model inference and must not automatically become verified fact.

### 26.4 Federated Memory

Allow authorized knowledge to be shared between different Runtimes or different organizations.

### 26.5 Event-Sourced Memory

Further research is needed on building part of the memory lifecycle on an event-sourcing model.

### 26.6 Personal Knowledge Graph

Support long-term knowledge relationship management for users, projects, organizations, technologies, and events.

### 26.7 Memory Evaluation

Establish a retrieval quality evaluation system:

- Recall@K.
- Precision@K.
- MRR.
- NDCG.
- Context Relevance.
- Memory Freshness.
- Provenance Coverage.
- Cross-Scope Leakage Rate.

Particular attention must be paid to the unauthorized memory leakage rate, whose target must be zero.

---

## 27. Integration with Previous RFCs

| RFC | Integration |
|---|---|
| RFC-0001 Architecture | Runtime architecture overview |
| RFC-0006 Model Gateway | Embedding, Summarization, Extraction, Reranking |
| RFC-0009 Agent Runtime | Agent Context, Context Snapshot, Handoff; Run/Step lifecycle and Checkpoint references owned by RFC-0007/RFC-0028 |
| RFC-0008 Plugin System | Memory Provider, Vector Store, Embedding Plugin |
| RFC-0011 Multi-Agent | Agent Scope, Task Scope, Shared Memory, Delegation |
| RFC-0012 Execution and Security | Execution Backend/Profile, Secret Protection, Artifact Store |
| RFC-0023 Identity and Authorization | Auth-capability, ACL, Tenant, Delegation, Audit |

### 27.1 RFC-0009 Integration

The Memory System provides memory to the Context Manager through `retrieve-context`.

The Memory System is not responsible for building the final Message IR.

The final model context remains the responsibility of RFC-0009 and RFC-0006.

### 27.2 RFC-0008 Integration

All external Memory Providers and Index Providers must be managed through the
RFC-0008 plugin packaging/Plugin Manager following the RFC-0003 plugin
lifecycle.

### 27.3 RFC-0011 Integration

Multi-Agent shared memory must use explicit Scopes and Capabilities.

Handoff does not automatically grant Memory Access.

### 27.4 RFC-0012 Integration

All Memory APIs must perform Security Authorization.

Memory access, modification, deletion, and sharing are all controlled operations.

---

## 28. Open Questions

The following questions are left for further determination in subsequent implementation or separate RFCs:

1. Should pgvector be introduced directly at the outset, or should a pure PostgreSQL retrieval interface be used first?
2. Should Memory Events and the RFC-0001 Event Log be fully unified into the same persistent event infrastructure?
3. Is a separate Knowledge Graph Plugin API needed?
4. Should each Agent have an independent Memory Consolidation Scheduler?
5. Should a unified Memory Evaluation Benchmark be established?
6. Should cross-Runtime Memory Federation be implemented in the future?

These questions do not affect the implementation of the initial Memory Core.

---

## 29. Final Design Principles

RFC-0013 establishes the following final principles:

1. Memory is a structured knowledge system, not simple chat history storage.
2. Working Memory and Long-term Memory must be separated.
3. Episodic Memory stores experiences, Semantic Memory stores knowledge, and Procedural Memory stores methods.
4. The Knowledge Graph is responsible for structured entities and relationships.
5. The persistence service is the authoritative durable store through persistence protocols; PostgreSQL is the initial replaceable default backend provider and domain modules depend only on persistence protocols.
6. Vector Search, Embedding, Reranking, and Graph Storage all use a pluggable architecture.
7. All long-term memory must have Provenance.
8. Model inference cannot automatically become verified fact.
9. Memory Compression must retain sources and traceability.
10. Memory Versioning must support historical revision and conflict handling.
11. Multi-Agent Memory is isolated by default and can be shared only with explicit authorization.
12. Handoff does not represent a Memory Access Grant.
13. Memory Retrieval must obey the Security Manager.
14. Memory Content can never override System Policy.
15. The Memory System connects to Agent Context through the RFC-0009 Context Manager.
16. The Memory System must support idempotent writes, asynchronous indexing, and reliable deletion.
17. The initial architecture remains a single-machine runtime composed through the bootstrap host and a service-driven All-Plugin tree and does not prematurely introduce unnecessary distributed infrastructure.

**Final architectural positioning: The Memory System is AILisp Harness's long-term knowledge infrastructure. It transforms an Agent's conversations, experiences, facts, workflows, entities, and relationships into knowledge assets that are retrievable, verifiable, revisable, shareable, and permission-controlled.**

