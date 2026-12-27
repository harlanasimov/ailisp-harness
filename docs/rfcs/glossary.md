# AILisp Harness RFC Glossary

This glossary is the canonical terminology reference for the RFC-0001–RFC-0030
series in this directory. It is maintained alongside the
[RFC index](./README.md). Use these terms consistently across RFCs,
architecture notes, implementation comments, and review discussions.

## 1. Usage Rules

- **Code and identifiers stay verbatim.** Do not translate API names, DSL forms,
  condition names, JSON fields, file names, protocol method names, CLI flags,
  or code spans.
- **Use the canonical term.** When a concept has multiple synonyms, use the
  English term listed in the tables below.
- **Keep established acronyms and product names.** AILisp Harness, Common Lisp,
  SBCL, CLOS, MOP, ASDF, REPL, FASL, MCP, ACP, JSON-RPC, OTLP, HTTP, SSE,
  PostgreSQL, and RFC numbers remain unchanged.
- **RFC normative keywords** retain their conventional strength: `MUST`,
  `MUST NOT`, `SHOULD`, `SHOULD NOT`, `MAY`, `RECOMMENDED`, and `OPTIONAL` are
  not weakened to ordinary suggestions.
- **Do not conflate related but distinct concepts.** In particular: Identity ≠
  Authorization; Authentication ≠ Authorization; Permission ≠ Capability;
  Authorization Capability ≠ Runtime Capability; Skill ≠ Tool ≠ Capability;
  Plugin ≠ Skill Package; Skill Capability Bundle ≠ Runtime Composition Bundle;
  Runtime State ≠ Persistent State; Trace ≠ Log ≠ Metric; Replay ≠
  Re-execution; Approval ≠ permanent Permission; Session ≠ Run; Task ≠ Run;
  Checkpoint ≠ Undo ≠ Recovery; Validation ≠ Authorization; Composition ≠
  Plugin. In code and cross-module prose, use qualified names `auth-capability`
  (authorization grant), `runtime-capability` (RFC-0029 runtime unit), and
  `skill-bundle` (RFC-0022 package); `cleanup`/`scope-resource` is not
  `effect`, and an execution `fiber` is not a cleanup `resource-owner`.

## 2. Normative Keywords

| Keyword | Meaning |
| --- | --- |
| MUST | Mandatory requirement. |
| MUST NOT | Mandatory prohibition. |
| SHOULD | Recommended unless a valid reason justifies otherwise. |
| SHOULD NOT | Discouraged unless justified. |
| MAY | Permitted but optional. |
| RECOMMENDED | Recommended practice. |
| OPTIONAL | Not required. |

## 3. Core Terminology

### 3.1 Platform, Runtime, and Lisp-Native Foundations

Primary sources: RFC-0001, RFC-0008, RFC-0014, RFC-0016.

| English | Definition | RFC |
| --- | --- | --- |
| **AILisp Harness** | The Lisp-native AI Agent Harness specified by this RFC series; keep the project name untranslated. | RFC-0001 |
| **Common Lisp** | Primary implementation language; standard language features are treated as architectural primitives. | RFC-0001 |
| **SBCL** | Primary target Common Lisp implementation. | RFC-0001 |
| **Lisp-native** | Using Common Lisp capabilities (CLOS, generic functions, macros, conditions/restarts, MOP, REPL) as first-class architectural building blocks. | RFC-0001 |
| **Runtime (Runtime Instance)** | One host-orchestrated execution of a composition inside a Lisp Image/process: runtime ID, composition/plan reference, one Kernel instance, one active plugin tree, host-owned services, Scope resources, health, and lifecycle state. Runtime instance lifecycle is owned by bootstrap/application host (`ailh-boot`/`ailh-services`, future `ailh-operations`), not Kernel; not synonymous with Image or Kernel. | RFC-0001, RFC-0018 |
| **Runtime Kernel** | The minimal, capability-free core providing contexts, the service registry, DI, events, effects, introspection, lifecycle, and loading; it does not know agents, model providers, tools, sessions, or workflows. | RFC-0001, RFC-0002 |
| **Kernel** | Shorthand for Runtime Kernel. | RFC-0001, RFC-0002 |
| **Bootstrap / Application Host** | Non-plugin host (`ailh-boot` plus `ailh-services` host facades, future `ailh-operations` orchestration) that orchestrates Runtime instance lifecycle, creates the kernel/context/plugin catalog, resolves profiles/bundles/patches, boots and shuts down the plugin tree, and launches UI/protocol modes. | RFC-0001, RFC-0005, RFC-0008, RFC-0018 |
| **All-Plugin Architecture** | Runtime composition model in which every replaceable product capability is provided by a built-in core plugin or extension plugin in a service-driven plugin tree, while only the bootstrap host, kernel/platform/foundation, and protocol libraries remain non-plugin. | RFC-0001, RFC-0008 |
| **Runtime Context** | A scoped dependency-injection context owned by the kernel or a plugin/agent scope, bound to the authoritative service registry or a scoped registry overlay; it does not store services as context keys. | RFC-0001 |
| **Context** | An explicit scoped container for execution data or dependency injection; qualify it when needed, e.g. Runtime Context, Agent Execution Context, Shared Context. Service resolution uses the bound service registry. | RFC-0001, RFC-0006, RFC-0009, RFC-0003 |
| **Service Registry** | Authoritative registry of versioned service definitions with dependency injection, scoped parent/child overlays, and protected-contract enforcement; contexts bind to it rather than storing services under context keys. | RFC-0001, RFC-0008, RFC-0004 |
| **Dependency Injection (DI)** | Explicitly supplying dependencies through plugins, injected constructors, and scoped contexts/service registries instead of global mutable state. | RFC-0001 |
| **Effect** | A declared controlled operation submitted through an Effect Handler/Pipeline with explicit owner, Context, Scope, authorization/policy checks, and audit/trace; use `Side Effect` for external mutations. Reversible cleanup resources are `cleanup`/`scope-resource`, not Effect. | RFC-0001, RFC-0003 |
| **Cleanup / Scope Resource** | A reversible resource released in reverse order when its owning Scope disposes; kernel-managed cleanup objects are `cleanup`/`scope-resource` and are never called Effect or Effect Fiber. | RFC-0003 |
| **Resource Owner** | The Scope/plugin ownership object responsible for cleanup ordering; replaces the legacy `effect-fiber` name and is not an execution Fiber. | RFC-0003 |
| **Scope** | An ownership or access boundary for resources, memory, plugins, capabilities, or execution; use "range" only for a general range or extent. | RFC-0001, RFC-0008, RFC-0013, RFC-0023, RFC-0003 |
| **Lifecycle** | An explicit set of states, transitions, hooks, and cleanup rules for a runtime-managed component; plugin lifecycle semantics are owned by RFC-0003. | RFC-0001, RFC-0003, RFC-0008, RFC-0016, RFC-0018 |
| **Event Bus** | Process-local, best-effort runtime publish/subscribe transport for structured events owned by the RFC-0004 Event System; it is not a durable event source, while durable events use RFC-0015 event-store/outbox plugins. | RFC-0004, RFC-0015 |
| **Generic Function** | CLOS polymorphic dispatch point used as a stable extension interface. | RFC-0001 |
| **CLOS / MOP** | Common Lisp Object System and Metaobject Protocol; primary object model and controlled introspection mechanism. | RFC-0001 |
| **Macro** | Compile-time Lisp transformation used to build declarative DSLs. | RFC-0001, RFC-0014 |
| **Condition / Restart** | Common Lisp mechanism for structured error signaling and recoverable execution. | RFC-0001 |
| **REPL** | Interactive read-eval-print loop; a first-class development and inspection interface. | RFC-0016, RFC-0019 |
| **ASDF** | Common Lisp system definition and build facility; loads code but does not manage runtime lifecycle. | RFC-0001, RFC-0008, RFC-0016 |
| **Lisp Image** | A materialized Lisp environment/build artifact started as a process; it may host one primary Runtime instance, while a Runtime instance is one host-orchestrated composition execution (one Kernel + one plugin tree). Image lifecycle belongs to RFC-0025; it is reproducible deployment state, not durable business state. | RFC-0025 |
| **Modular Monolith** | A single-process deployment with explicit internal module boundaries; the layered ASDF implementation substrate beneath All-Plugin Runtime composition. | RFC-0001, RFC-0008, RFC-0018 |
| **Execution Fabric** | The service-contract layer providing execution services, backends, workers, tools, and isolated execution environments through core and extension plugins. | RFC-0001, RFC-0008 |
| **Plugin** | A runtime-managed composition component (built-in core plugin or extension plugin) with manifest, explicit lifecycle, owned resources, optional services, and scoped contributions; RFC-0008 owns packaging/manifest/Plugin Manager implementation and RFC-0003 owns lifecycle semantics. | RFC-0001, RFC-0008, RFC-0003 |
| **Built-in Core Plugin / Core Plugin** | A built-in plugin that packages a product capability and publishes or consumes versioned kernel service contracts; it can be disabled or replaced through profile plugin rows and bundles. | RFC-0001, RFC-0008 |
| **Extension Plugin** | A plugin that provides an optional capability or an alternate provider implementation through the same RFC-0003 plugin lifecycle, including provider and integration plugins. | RFC-0003, RFC-0008 |
| **Service-Driven Plugin Tree** | The effective active plugins resolved from profile plugin bundles/rows and activated by the bootstrap host and kernel in service-dependency order inside one Runtime instance; it is not a Runtime definition. | RFC-0001, RFC-0005, RFC-0008 |
| **Plugin Row** | A profile or patch entry declaring a plugin with `:id`, `:plugin`, `:config`, `:disabled`, `:replace`, and optional `:service-binding`; rows merge by `:id`. | RFC-0008 |
| **Plugin Definition / Plugin Instance** | Static CLOS definition of a plugin versus the object actually running in a specific runtime. | RFC-0008 |
| **Plugin Scope** | The resource ownership and cleanup scope belonging to a plugin instance. | RFC-0008, RFC-0003 |
| **Plugin Manager / Plugin Resolver** | Kernel/host component implementing RFC-0003 lifecycle transitions/operations vs component resolving manifest v2 dependencies and version constraints (RFC-0008). | RFC-0003, RFC-0008 |
| **Plugin Manifest** | Metadata, version, dependency, configuration, and lifecycle declaration for a plugin package; canonical manifest v2 (`:manifest-version 2`) is stored in safe S-expression `plugin.sexp` files or compiled-in core catalog descriptors, and legacy manifest fields are rejected. | RFC-0008 |
| **Plugin Bundle** | A distributable package containing a plugin and its related resources; a **Core Plugin Bundle** is a named built-in selection of core plugin rows (`:core-base`, `:core-tools`, and so on) selected through the canonical profile `:bundles` section. | RFC-0001, RFC-0008, RFC-0005 |
| **Protocol / Service-Definition Library** | Non-plugin shared infrastructure that defines generic functions, versioned service contracts, event names, value objects, conditions, and interfaces. | RFC-0001, RFC-0008 |
| **Extension Point / Service Contract** | Stable interface through which a plugin extends the system vs the versioned interface defined by a protocol/service-definition library and published by a plugin through the kernel service registry. | RFC-0001, RFC-0008 |
| **Definition** | A declarative, inspectable, versioned object produced by the DSL and registered in the runtime. | RFC-0014 |
| **Definition Registry** | Registry of named definitions and their versions. | RFC-0014, RFC-0025 |
| **DSL** | Declarative Lisp-native language for agents, tools, workflows, tests, or other definitions. | RFC-0014 |
| **Macro Expansion** | Compile-time transformation of DSL forms into canonical forms or runtime objects. | RFC-0014 |
| **Hot Update / Live Programming** | Controlled runtime replacement under explicit lifecycle rules; RFC-0025 is the sole normative owner and neither live programming nor REPL-based development permits unrestricted mutation. | RFC-0025 |
| **FASL** | Compiled Common Lisp file managed by the compile/load pipeline. | RFC-0016 |
| **Package / Symbol** | Common Lisp namespace and symbol constructs; these are not security boundaries. | RFC-0012, RFC-0016 |

### 3.2 Model Gateway and Provider Protocol

Primary sources: RFC-0006.

| English | Definition | RFC |
| --- | --- | --- |
| **Model Gateway** | Provider-independent interface through which all model interactions pass; it owns Message IR, streaming, routing, and provider adapters. | RFC-0006 |
| **Provider** | A model or API implementation behind a Provider Adapter; use Provider consistently in RFC prose. | RFC-0006 |
| **Model Provider** | A provider of an LLM or inference endpoint. | RFC-0006 |
| **Provider Adapter** | Component translating between canonical Message IR and a provider-specific wire protocol. | RFC-0006 |
| **Provider Registry** | Registry of provider instances and selection metadata provided through the `:provider-registry` service contract, with scoped overlays. | RFC-0006 |
| **Model Capability / Provider Capability** | Normalized model features and limits vs adapter/provider-level feature support. | RFC-0006 |
| **Model Router** | Component selecting a provider/model using routing policy and capability requirements. | RFC-0006 |
| **Routing Policy** | Rules governing model selection, capability matching, and fallback. | RFC-0006 |
| **Fallback** | Controlled switch to another provider or model after an eligible failure. | RFC-0006 |
| **Retry / Timeout / Cancellation** | Re-attempting an eligible failure, bounding wait time, and cooperatively aborting an operation. | RFC-0006, RFC-0009 |
| **Message IR** | Normalized, provider-independent message representation; the common input/output contract for the gateway. | RFC-0006 |
| **Message** | A role-tagged conversation item composed of one or more content blocks. | RFC-0006 |
| **Content Block** | A structured part of a message: text, image, audio, video, document, structured JSON, refusal, or untrusted content. | RFC-0006 |
| **Multimodal Content** | Text and non-text content represented through the same Message IR and request pipeline. | RFC-0006 |
| **Tool Calling Protocol** | Normalized representation of tool definitions, calls, results, and tool choice. | RFC-0006 |
| **Model Request / Model Response** | Normalized request parameters/messages vs normalized output and metadata. | RFC-0006 |
| **Sampling Parameters** | Model request controls such as temperature, top-p, and token limits. | RFC-0006 |
| **Token / Token Usage** | Unit of model text accounting and the reported or estimated input/output token consumption. | RFC-0006 |
| **Streaming Event Protocol** | Normalized ordered sequence of incremental model events, including text deltas, tool events, and usage updates. | RFC-0006 |
| **Normalization** | Converting provider-specific messages, events, and capabilities into canonical forms. | RFC-0006 |
| **Capability Discovery** | Discovering and normalizing provider/model capabilities and limits. | RFC-0006 |
| **Refusal / Untrusted Content** | A model refusal response vs external/model content treated as data rather than trusted instructions. | RFC-0006, RFC-0012 |
| **Cost Accounting** | Recording, computing, and attributing model cost from token usage and prices. | RFC-0006, RFC-0017 |

### 3.3 Agent Runtime, Context, and Orchestration

Primary sources: RFC-0009, RFC-0011, RFC-0014, RFC-0021.

| English | Definition | RFC |
| --- | --- | --- |
| **Agent** | Product concept configured by an immutable Agent Definition (RFC-0009) and executed as a bounded Run (RFC-0007); an Agent is who performs work, while a Task (RFC-0010) is what work is done. | RFC-0007, RFC-0009, RFC-0010, RFC-0011 |
| **Agent Definition** | Immutable versioned declaration of agent identity, configuration, capabilities, and policies; changes happen through Definition change/live-programming protocols, never by mutating running Agent state. | RFC-0009, RFC-0014, RFC-0025 |
| **Agent Session** | A persistent conversation and execution context spanning multiple Runs/Steps; distinct from the Session domain entity (RFC-0010). | RFC-0009, RFC-0010 |
| **Agent Execution Context** | The per-run context containing messages, tools, budget, execution state, and correlation identifiers. | RFC-0009, RFC-0003 |
| **Agent Runtime** | Runtime that executes bounded Agent Runs with explicit lifecycle, context management, cancellation, checkpoints, and recovery; Agent Definitions come from RFC-0009 `:agent-registry` and Run lifecycle from RFC-0007 `:run-manager`. | RFC-0007, RFC-0009 |
| **Agent Loop** | Bounded loop of model steps, tool steps, and observations with stop conditions and budget enforcement. | RFC-0007, RFC-0009 |
| **Run State Machine / Task State Machine** | Explicit state and transition models for a Run (RFC-0007) vs a Task (RFC-0010); keep Run and Task states separate. Agent Definitions are immutable registry records (RFC-0009), not a mutable Agent state machine. | RFC-0007, RFC-0010 |
| **Execution Step / Step** | One model step or tool step inside a Run with explicit lifecycle/state; owned by RFC-0007. The legacy separate Turn entity is not part of the target model. | RFC-0007, RFC-0009 |
| **Agent Run** | A single bounded execution of an immutable Agent Definition for a Task, composed of Execution Steps, model/tool calls, and recovery points; lifecycle owned by RFC-0007. | RFC-0007, RFC-0009, RFC-0017 |
| **Conversation / Final Response** | Ordered message sequence maintained by the agent vs the result returned when the loop terminates. | RFC-0009 |
| **Context Management** | Assembling, budgeting, compressing, and selecting context for model calls. | RFC-0009 |
| **Context Window** | The usable context/token budget for a model call. | RFC-0009, RFC-0013 |
| **Context Assembly** | Building model input from instructions, messages, tools, memory, and task state. | RFC-0009, RFC-0013 |
| **Prompt** | Instructions and data presented to the model; prompts are not a security or governance boundary. | RFC-0009, RFC-0024 |
| **Compaction** | Summarizing, pruning, or spilling context to fit budget while preserving essential state. | RFC-0009 |
| **Budget** | Explicit limits on steps, tokens, time, cost, or execution resources. | RFC-0007, RFC-0009, RFC-0012, RFC-0027 |
| **Hook / Middleware** | Extension callback at defined execution points vs composable wrapper around execution operations. | RFC-0009, RFC-0014 |
| **Handoff** | Explicit transfer of control and sufficient context between agents; distinct from Delegation. | RFC-0009, RFC-0011 |
| **Delegation** | Entrusting a scoped task or subset of authority to another agent or subject; use Delegation consistently. | RFC-0011, RFC-0023 |
| **Agent Registry / Agent Factory** | Immutable Agent Definition registry (RFC-0009 `:agent-registry`) vs component that resolves definitions and creates Runs through RFC-0007 `:run-manager`; no separate mutable instance identity exists. | RFC-0009, RFC-0007 |
| **Agent Descriptor / Agent Group** | Metadata describing an agent's role and constraints vs a group of agents with an explicit collaboration relationship. | RFC-0011 |
| **Agent Supervisor** | Component supervising active Runs/Run health and coordination recovery; Run lifecycle belongs to RFC-0007 and Task ownership to RFC-0010. | RFC-0007, RFC-0011 |
| **Orchestrator** | Control component coordinating multiple agents and tasks. | RFC-0011 |
| **Coordinator** | Role responsible for coordinating a specific collaborative task. | RFC-0011 |
| **Multi-Agent Orchestration** | Coordination of multiple agents and tasks using explicit messages, tasks, groups, and control flow. | RFC-0011 |
| **Coordination Strategy** | Implemented policy for how multi-agent work is decomposed, assigned, and synchronized. | RFC-0011 |
| **Task** | A work unit with an explicit objective, inputs, state, and result; the RFC-0010 Task entity is owned by `ailh-task` and consumed by orchestration and workflow. | RFC-0011, RFC-0021, RFC-0010 |
| **Task Coordinator / Task Scheduler** | Component decomposing and assigning tasks vs component scheduling ready tasks under limits and policy. | RFC-0011 |
| **Task Graph / Task DAG** | A dependency graph among tasks vs a directed acyclic task dependency graph. | RFC-0011 |
| **Task Assignment** | The binding of a task to the agent responsible for it. | RFC-0011 |
| **Message Router** | Component routing structured agent-to-agent messages to explicit targets. | RFC-0011 |
| **Join / Aggregation** | Waiting for parallel task results vs merging multiple results into one result. | RFC-0011 |
| **Shared Context** | Controlled information explicitly shared among multiple agents. | RFC-0011 |
| **Bounded Autonomy** | Agent autonomy bounded by tasks, budgets, permissions, and explicit control flow. | RFC-0011, RFC-0024 |
| **Workflow** | An executable structure describing how tasks and steps are organized and executed. | RFC-0021 |
| **Workflow Definition / Workflow Instance** | Static, versioned workflow specification vs a running or persisted instance of it. | RFC-0021 |
| **Workflow Step / Workflow Engine** | A step within a workflow instance vs the runtime component that advances durable instances. | RFC-0021 |
| **workflow-checkpoint** | Persisted workflow state at a safe recovery boundary. | RFC-0021 |
| **Plan / Planner** | Structured execution plan vs component that creates and revises plans. | RFC-0021 |
| **Durable Execution** | Execution that survives crashes through durable state, checkpoints, and recovery. | RFC-0021 |
| **Activity** | A concrete recoverable execution unit invoked by a workflow. | RFC-0021 |
| **Compensation** | A corrective action for a previously committed business side effect. | RFC-0021 |
| **Human-in-the-loop** | An explicit human decision or approval step in an automated flow. | RFC-0021, RFC-0024 |

### 3.4 Tools, Execution, Security, and Isolation

Primary sources: RFC-0009, RFC-0012, RFC-0022.

| English | Definition | RFC |
| --- | --- | --- |
| **Tool** | A callable operation unit exposed through a standard interface; Tool describes the operation, not the full task strategy. | RFC-0022 |
| **Tool Runtime** | Runtime layer that executes and governs tools independently of specific execution backends. | RFC-0001, RFC-0009 |
| **Tool Definition / Tool Call / Tool Result** | Schema and metadata vs structured invocation vs structured output or error. | RFC-0006, RFC-0009, RFC-0022 |
| **Tool Choice** | Model request policy controlling whether and how tools may be called. | RFC-0006 |
| **Tool Registry** | RFC-0022 Agent-facing domain registry of available tool definitions; distinct from the RFC-0004 Service Registry and RFC-0029 generic Capability Catalog. | RFC-0009, RFC-0022 |
| **Tool Execution Pipeline** | The runtime pipeline applying validation, authorization, approval, sandbox, retry, and output handling to tool execution. | RFC-0001, RFC-0012 |
| **Tool Permission** | Declarative authorization requirements attached to a tool; enforced through RFC-0023 authorization and RFC-0003 Effect governance, with RFC-0012 execution isolation. | RFC-0023, RFC-0003, RFC-0012 |
| **Permission** | An allowed operation or access granted by RFC-0023 authorization and policy. | RFC-0023 |
| **Approval** | An explicit authorization decision by a principal with authority for a specific request; it does not create a permanent permission. | RFC-0024 |
| **Approval Policy** | Rules deciding when an action requires approval and what happens when no approval is available. | RFC-0024 |
| **Risk Level** | Classification used to gate autonomy, approval, and execution controls. | RFC-0024 |
| **Side Effect** | A mutation of external state caused by an operation. | RFC-0012, RFC-0015 |
| **Security Manager** | Sole RFC-0023 coordination entry point for identity, authorization, `auth-capability` issuance/validation/delegation/revocation, Trust, Tenant, and security policy decisions; RFC-0012/RFC-0030 enforce execution isolation decisions. | RFC-0023 |
| **Threat Model** | Structured description of protected assets, threat actors, scenarios, and security boundaries. | RFC-0012 |
| **Security Boundary** | A boundary enforced by OS, process, or isolation mechanisms rather than Lisp packages or dynamic bindings. | RFC-0012, RFC-0030 |
| **Default Deny / Least Privilege** | Deny unless explicitly authorized vs grant only what the current task requires. | RFC-0023 |
| **Fail Closed** | Deny or stop safely when security, authorization, or policy state cannot be verified. | RFC-0024 |
| **Capability** | An authorized, scoped, non-forgeable credential or grant expressing allowed operations, owned by RFC-0023; use the qualified identifier `auth-capability` in code/cross-module prose and distinguish from Permission, Skill/Tool, and `runtime-capability` metadata (RFC-0029). | RFC-0023, RFC-0022, RFC-0029 |
| **Capability Scope** | The resource, action, time, and tenant limits bound to a capability. | RFC-0012 |
| **Capability-based Security** | Security model in which possession of a valid scoped capability authorizes an operation. | RFC-0012 |
| **Execution Service** | Control interface that validates and dispatches execution requests. | RFC-0012 |
| **Execution Backend** | Concrete isolation and execution implementation, such as a local process, container, or worker. | RFC-0012 |
| **Execution Request / Execution Result** | Structured request to execute an operation vs its structured outcome and side-effect metadata. | RFC-0012 |
| **Execution Session** | Persistent handle and state for an execution environment. | RFC-0012 |
| **Execution Profile** | Declarative statement of the security and isolation attributes of an execution environment. | RFC-0012 |
| **Isolation Level** | The degree of isolation provided by an execution profile or backend; RFC-0030 defines levels 0–4 from logical Context/Scope isolation through OS processes, sandboxes/containers, and VMs/microVMs. Owned by `ailh-isolation`; execution backends in `ailh-execution-core` consume isolation contracts. | RFC-0012, RFC-0030 |
| **Indeterminate Execution** | An execution whose external side effect cannot be confirmed; it requires reconciliation rather than blind retry. | RFC-0012, RFC-0015 |
| **Idempotency** | The property that repeating an operation does not create additional side effects. | RFC-0015 |
| **Workspace / Host Filesystem** | The configured tool and execution root (`workspace-root`/`workspace-directory`) vs filesystem outside the isolated execution boundary; RFC-0010 defines the Workspace domain entity owned by `ailh-workspace` for resources, artifacts, and tasks. | RFC-0012, RFC-0010 |
| **Secret** | Sensitive credential or value that must not be exposed to models, logs, or diagnostics. | RFC-0012, RFC-0017 |

### 3.5 Memory, Persistence, Image Lifecycle, and Recovery

Primary sources: RFC-0013, RFC-0015, RFC-0016.

| English | Definition | RFC |
| --- | --- | --- |
| **Memory System** | Subsystem that stores, retrieves, updates, compresses, and governs agent memory. | RFC-0013 |
| **Memory Record / Memory Item** | Base durable memory object with type, scope, provenance, and permissions vs an individual retrievable memory item. | RFC-0013 |
| **Memory Scope** | The ownership and access boundary of memory, such as Tenant, Agent, Session, Task, or Project. | RFC-0013 |
| **Memory Provenance** | Origin, transformations, validation, and trust history of a memory item. | RFC-0013 |
| **memory-fact / memory-summary / Embedding Reference** | Structured proposition with confidence and validity vs condensed summary vs reference to a stored embedding vector. | RFC-0013 |
| **Working Memory** | Short-term memory used within an active task or session. | RFC-0013 |
| **Episodic Memory** | Memory of interaction or task episodes and their sequence of events. | RFC-0013 |
| **Semantic Memory** | Long-term generalized facts and knowledge. | RFC-0013 |
| **Procedural Memory** | Knowledge of how to perform procedures, tools, or workflows. | RFC-0013 |
| **Episode / Episode Event** | A recorded task or interaction episode vs a structured event within it. | RFC-0013 |
| **Knowledge Graph** | A graph of entities and typed relations representing structured knowledge. | RFC-0013 |
| **Entity / Relation** | A node in the knowledge graph vs a typed edge between entities or resources. | RFC-0013 |
| **Retrieval / Reranking** | Querying memory for relevant items via vector, keyword, or hybrid methods vs re-scoring retrieved candidates. | RFC-0013 |
| **Consolidation / Forgetting** | Combining and updating memories into consistent knowledge vs controlled expiry or removal of memory. | RFC-0013 |
| **Persistence** | Durable storage of state that survives a process or Lisp Image restart, accessed through RFC-0015 persistence protocols; PostgreSQL is the initial default backend provider (replaceable, not a Kernel dependency), and domain modules do not connect directly to databases. | RFC-0015 |
| **Persistent Entity / Source of Truth** | An entity with stable identity and durable state vs the authoritative store for a given state. | RFC-0015 |
| **Consistency Model** | Guarantees about ordering, visibility, and durability of state changes. | RFC-0015 |
| **Event Sourcing** | Deriving state from an ordered event history; RFC-0015 uses a hybrid model rather than full event sourcing for every entity. | RFC-0015 |
| **Event Log** | An append-only ordered record of committed facts, distinct from the Event Bus. | RFC-0015 |
| **Event Payload Versioning / Upcaster** | Versioned event payload schemas vs a component that transforms old payloads on read or projection. | RFC-0015 |
| **Transactional Outbox / Inbox** | Reliable event publication via transactionally written outbox rows vs durable consumer records for deduplication. | RFC-0015 |
| **Optimistic Concurrency** | Concurrency control using version checks instead of long-held locks. | RFC-0015 |
| **Idempotency Key** | A scoped key that makes repeated requests or deliveries safe. | RFC-0015 |
| **Snapshot / Projection / Replay** | Persisted state copy vs read model derived from events or state vs re-processing recorded events to reproduce results. | RFC-0015 |
| **Checkpoint** | A durable snapshot at a recovery boundary containing execution state and provenance; storage primitives are owned by `ailh-persistence` (RFC-0015), while execution checkpoint policy/Recovery Plan/Recovery Operation semantics are owned by `ailh-recovery` (RFC-0028); RFC-0028 distinguishes checkpointing from undo and recovery. | RFC-0015, RFC-0028 |
| **Recovery Manager** | Component in `ailh-recovery` (RFC-0028) that scans, decides, and executes execution recovery for unfinished work after restart; durable stores belong to `ailh-persistence` (RFC-0015), and code/runtime-change recovery uses the distinct Change Recovery Manager in `ailh-change` (RFC-0026). | RFC-0028 |
| **Reconciliation** | Determining the real status of uncertain external side effects; required for indeterminate execution. | RFC-0015 |
| **Image Manager / Image Bootstrap** | Component managing Lisp Image lifecycle vs controlled runtime initialization after image start; RFC-0025 is the sole normative owner of image/live-programming/introspection contracts implemented by `ailh-image`, distinct from deployment `image-artifact` in `ailh-operations` and from RFC-0016 development/REPL workflows. | RFC-0025 |
| **Development Session** | A REPL or workbench session bound to an image, project, and workspace context. | RFC-0016, RFC-0019 |

### 3.6 Observability, Testing, Deployment, and Workbench

Primary sources: RFC-0017, RFC-0018, RFC-0019, RFC-0020.

| English | Definition | RFC |
| --- | --- | --- |
| **Observability** | The capability to understand agent and runtime behavior through traces, metrics, logs, evidence, and cost accounting. | RFC-0017 |
| **Observability Context** | Telemetry context correlating a trace, spans, agent run, and runtime. | RFC-0017 |
| **Trace** | An end-to-end logical execution record composed of spans; use "tracing" for the activity and keep `Trace` for the data object when precision matters. | RFC-0017 |
| **Span** | One timed operation or interval within a trace. | RFC-0017 |
| **Trace Context** | Propagated trace, span, correlation, and causation identifiers connecting operations. | RFC-0017 |
| **Metrics / Logs** | Aggregated numeric measurements vs timestamped structured diagnostic records. | RFC-0017 |
| **Telemetry** | Collected traces, metrics, logs, events, and evidence from runtime execution. | RFC-0017 |
| **Instrumentation** | The set of instrumentation points and APIs that emit telemetry from components. | RFC-0017 |
| **Decision Evidence / Execution Provenance** | Auditable records explaining why a decision was made and how an execution result was produced. | RFC-0017 |
| **Provenance Record / Evidence Graph** | A structured provenance record vs a directed dependency graph connecting evidence. | RFC-0017 |
| **Evaluation / Agent Quality** | Quality evaluation process vs measurable quality attributes of agent behavior and outputs. | RFC-0017, RFC-0020 |
| **Quality Gate** | Automated rule set that blocks or allows promotion based on test, evaluation, and reliability results. | RFC-0020 |
| **Regression Detection** | Detecting quality or behavior degradation after a definition, prompt, tool, or model change. | RFC-0017, RFC-0020 |
| **Cardinality Control** | Bounding label combinations on metrics to keep telemetry manageable. | RFC-0017 |
| **Cost Model / Cost Record / Cost Attribution** | The calculation model vs a recorded cost entry vs assigning cost to a run, agent, or resource. | RFC-0017 |
| **Deployment / Operations / High Availability** | Production deployment, operation, and fault-tolerant availability concerns. | RFC-0018 |
| **Control Plane / Execution Plane** | Decision, authorization, scheduling, and lifecycle layer vs controlled execution layer. | RFC-0018 |
| **Failure Domain** | A bounded region whose failure should be isolated and independently monitored. | RFC-0018 |
| **Topology** | A defined deployment arrangement of runtime, workers, and infrastructure components, such as Topology A-D. | RFC-0018 |
| **Build Pipeline / Build Manifest / Image Artifact** | Reproducible build process, its metadata, and the resulting deployable image artifact. | RFC-0018 |
| **Artifact Integrity / Process Supervision** | Verification that an artifact is intact vs supervision and restart policy for runtime processes. | RFC-0018 |
| **Runtime Lease / Fencing Token** | Exclusive Runtime instance ownership lease with an epoch token used to reject stale owners and writes; durable records belong to `ailh-persistence` (RFC-0015) and coordination to future `ailh-operations` (RFC-0018), never Kernel primitives. | RFC-0015, RFC-0018 |
| **Readiness / Liveness / Graceful Shutdown** | Health states and controlled shutdown that drains and releases resources safely. | RFC-0018 |
| **Rollback** | Restoring a previous image, definition, or policy while accounting for already-committed side effects. | RFC-0018, RFC-0025, RFC-0026, RFC-0028 |
| **Workbench / Development Workbench** | Unified development console providing REPL, inspection, debugging, replay, and evaluation tools. | RFC-0019 |
| **Agent Inspector / Trace Explorer** | Structured inspection of agent objects and state vs browsing complete execution traces. | RFC-0019 |
| **Replay Is Not Re-execution** | Replay reuses recorded data; it does not automatically repeat external side effects. | RFC-0019 |
| **Test Case / Test Suite / Test Run / Test Result** | Core testing objects with explicit lifecycle, status, and structured results. | RFC-0020 |
| **Fixture / Contract / Simulation** | Test setup data/environment vs interface contract tests vs controlled simulated environments. | RFC-0020 |
| **Fault Injection / Fault Scenario** | Deliberately introducing faults vs a defined scenario describing the injected fault and expected recovery. | RFC-0020 |
| **Reliability Engineering / Reproducibility** | Engineering discipline for validating recovery and reliability vs ability to repeat a test or run with recorded inputs. | RFC-0020 |

### 3.7 Identity, Trust, and Governance

Primary sources: RFC-0022, RFC-0023, RFC-0024.

| English | Definition | RFC |
| --- | --- | --- |
| **Skill** | Reusable task knowledge and behavior guidance describing how to accomplish a class of tasks; not the same as a Tool. | RFC-0022 |
| **Skill Package / Capability Bundle** | RFC-0022 Agent-facing installable skill distribution unit vs composed skill capability set (qualified identifier `skill-bundle`); owned domain model distinct from the RFC-0005 Runtime Composition Bundle/Composition Plan/Lock, RFC-0029 generic Capability Catalog, and `auth-capability`. | RFC-0022, RFC-0005, RFC-0029 |
| **Tool Provider** | A local module, plugin, or remote service that implements Tool definitions. | RFC-0022 |
| **Marketplace** | Discovery, publication, installation, update, and distribution mechanism for capabilities. | RFC-0022 |
| **Tool Discovery / Capability Selection** | RFC-0022 Agent-facing discovery of available domain tools vs selecting suitable skills/tools for a task context; generic runtime capability discovery/provider resolution belongs to RFC-0029. | RFC-0022, RFC-0029 |
| **Identity** | A record uniquely identifying an entity; identity alone grants no permission. | RFC-0023 |
| **Principal** | A security subject recognized by the authorization system and participating in decisions. | RFC-0023 |
| **Subject / Actor** | The Principal on whose behalf a request is made vs the Principal directly performing an operation; they may differ. | RFC-0023 |
| **Delegator / Delegate** | The party granting delegated authority vs the party receiving it. | RFC-0023 |
| **Resource** | An object or data item protected by identity, authorization, and tenant policies. | RFC-0023 |
| **Tenant / Tenant Isolation** | A top-level logical security boundary vs default separation between tenants; RFC-0030 extends tenant separation to persistent storage and external integrations. | RFC-0023, RFC-0030 |
| **Identity Provider / Identity Registry** | External or local issuer of identity credentials vs registry of known identities. | RFC-0023 |
| **Authentication** | Verifying a principal's credential or identity; distinct from Authorization. | RFC-0023 |
| **Authorization** | Deciding whether a principal may perform a specific operation. | RFC-0023 |
| **Authorization Engine / Trust Engine** | Component making authorization decisions vs component evaluating identity, provenance, history, and risk trust. | RFC-0023 |
| **Trust / Trust Level** | A contextual judgment about a subject, issuer, package, service, or environment vs its scoped trust rating. | RFC-0023 |
| **Capability Manager / Delegation Manager** | Components issuing, verifying, and revoking capabilities vs managing scoped delegation relationships. | RFC-0023 |
| **Impersonation / Federation** | Acting as another principal with explicit authority vs cross-domain trust and identity federation. | RFC-0023 |
| **Revocation** | Invalidating an identity, capability, trust relationship, or delegation; must be enforceable. | RFC-0023 |
| **Governance** | Unified management of behavior boundaries, authorization rules, risk tolerance, approval requirements, and production operation. | RFC-0024 |
| **Governance Plane** | The layer above Identity and Trust Plane that manages policy, risk, oversight, approvals, and emergency control. | RFC-0024 |
| **Policy** | A verifiable, versioned, auditable set of allow, deny, or constrained rules. | RFC-0024 |
| **Policy Lifecycle** | Creation, validation, testing, approval, rollout, monitoring, rollback, and retirement of policies. | RFC-0024 |
| **Risk / Risk Classification** | Potential harm and likelihood in context vs classifying operations by risk dimensions and levels. | RFC-0024 |
| **Behavior Boundary / Autonomy Profile** | The explicit range of autonomous action vs a reusable configuration of risk and oversight requirements. | RFC-0024 |
| **Human Oversight** | Human ability to supervise, approve, restrict, pause, and intervene in agent behavior. | RFC-0024 |
| **Approval Workflow** | Structured flow for single, multi-person, or separation-of-duties approval decisions. | RFC-0024 |
| **Immutable Approval Context** | The exact request, parameters, resources, risk assessment, and policy version bound to an approval. | RFC-0024 |
| **Separation of Duties** | Requiring different principals for policy creation, approval, publication, and audit. | RFC-0024 |
| **Emergency Control** | Pause, revoke, freeze, or enable emergency deny policy for affected agents, workflows, or systems. | RFC-0024 |
| **Governance Audit** | Auditable record of governance decisions, approvals, policy changes, and accountability chains. | RFC-0024 |
| **Production Governance** | Continuous governance of agents, policies, tools, workflows, and execution in production. | RFC-0024 |

### 3.8 Minimal Kernel, Plugin Lifecycle, and Composition

Primary sources: RFC-0002, RFC-0003, RFC-0004, RFC-0005, RFC-0029.

| English | Definition | RFC |
| --- | --- | --- |
| **Kernel Mechanism** | A foundational runtime mechanism provided by the Kernel (context, services, events, fibers, effects, scopes, lifecycle); business capabilities belong to plugins. | RFC-0002 |
| **Fiber / Fiber Management** | Execution abstraction for concurrent runtime operations with parent-child relationships, cancellation, supervision, and associated Context/Scope; implementation specifics stay behind stable runtime interfaces. A Fiber is distinct from a cleanup `resource-owner`. | RFC-0002, RFC-0003 |
| **Effect Handler** | Registered handler executing a declared Effect type within an appropriate Context and Scope after applicable authorization and policy checks. | RFC-0003 |
| **Effect Pipeline** | Controlled sequence from Effect construction through Context resolution, policy/authorization checks, handler resolution, execution, and audit/tracing. | RFC-0003 |
| **Plugin Lifecycle State** | Explicit plugin states Discovered → Registered → Resolved → Initialized → Activated → Deactivating → Stopped → Unloaded, with Failed reachable when a lifecycle operation cannot complete; RFC-0003 is the sole semantic authority and RFC-0008 only implements packaging/Plugin Manager integration. | RFC-0003 |
| **Plugin Dependency Resolution** | Deterministic resolution of required and optional plugin dependencies with cycle detection, dependency-ordered initialization, and reverse-order deactivation. | RFC-0003 |
| **Service Lifecycle** | Service states Registered → Initialized → Available → Unavailable → Unregistered, with Failed possible; only Available services resolve for normal execution. | RFC-0004 |
| **Event Dispatcher** | Component publishing events and dispatching them to eligible subscribers in synchronous or asynchronous mode with isolated handler failures. | RFC-0004 |
| **Event Delivery Semantics** | Explicit guarantees for in-memory events: process-local, best-effort delivery, no survival across process termination, possible duplicates with async execution or retry, and no global ordering; durable delivery belongs to dedicated plugins. | RFC-0004 |
| **Profile** | Declarative complete runtime composition for an application or environment using canonical `:configuration` (runtime selection/safety keys), `:bundles`, and `:plugins` sections plus optional `:extends`/`:patches`/`:governance`; all Profiles share one Kernel implementation. | RFC-0005 |
| **Bundle (Runtime Composition)** | Versioned reusable collection of plugins and composition metadata; a distribution and reuse mechanism, not a separate Kernel or Skill Capability Bundle. | RFC-0005 |
| **Composition / Composition Manager** | Process of assembling plugins, Bundles, Profiles, capabilities, and configuration into a functional runtime vs the RFC-0005 component that resolves and validates it; RFC-0029 only supplies capability query/resolution candidates. | RFC-0005 |
| **Composition Plan** | Deterministic, explainable plan identifying selected capability providers, versions, dependencies, configuration, resource constraints, and activation order; owned by RFC-0005 Composition Manager. | RFC-0005 |
| **Composition Lock Manifest** | Resolved Profile/Bundle/plugin versions, dependencies, configuration fingerprints, and compatibility information enabling reproducible deployments and diagnostics. | RFC-0005 |
| **Configuration Precedence** | Ordered resolution: Plugin Defaults → Bundle Configuration → Profile Configuration → Environment Configuration → Explicit Runtime Overrides; higher priority may override unless restricted or immutable, and secrets are never exposed. | RFC-0005 |
| **Runtime Capability** | A declared, discoverable unit of runtime functionality with a Capability Contract, independent of provider identity; distinct from an authorization Capability (RFC-0023). | RFC-0029 |
| **Capability Contract** | Machine-readable interface, version, schemas, required dependencies, permissions, provider identity, and lifecycle/availability information for a Runtime Capability. | RFC-0029 |
| **Capability Provider / Capability Catalog** | A plugin/service/definition implementing a Capability Contract vs the RFC-0029 generic plugin-layer derived query index over RFC-0004 service state, RFC-0008 plugin metadata, and domain definition registries; it is not a second lower Service Registry, composition authority, or replacement for RFC-0022 Skill/Tool/Marketplace domain registries. | RFC-0029, RFC-0022 |
| **Capability Discovery / Capability Resolution** | Structured queries distinguishing declared, available, compatible, and authorized capabilities vs selection of a compatible provider for a consumer query; discovery never grants invocation permission. | RFC-0029 |

### 3.9 Agent Runs, Domain Entities, Recursive Inference, and Recovery

Primary sources: RFC-0007, RFC-0010, RFC-0027, RFC-0028.

| English | Definition | RFC |
| --- | --- | --- |
| **Run / Run Manager** | One bounded Agent execution with explicit lifecycle, Context, Scope, limits, and outcome vs the component creating, scheduling, tracking, cancelling, and finalizing Runs. | RFC-0007 |
| **Run Lifecycle State** | Created → Queued → Starting → Running ↔ Waiting → Finalizing → Completed, Failed, Cancelled, or TimedOut; terminal Runs never transition back to active states. | RFC-0007 |
| **Execution Step / Model Invocation / Tool Invocation** | One logical step within a Run vs one interaction with a model provider vs one requested tool operation; each has independent identity and traceability. | RFC-0007 |
| **Session (Domain Entity)** | Continuous interaction context between users/clients and Agents organizing conversation history, execution references, metadata, and lifecycle; may contain multiple Runs and Tasks and is not a single Run. | RFC-0010 |
| **Workspace (Domain Entity)** | Isolated working environment organizing resources, artifacts, tasks, configuration, and access boundaries; owned by `ailh-workspace`; may be shared across Sessions/Tasks/Runs and is not a specific filesystem implementation. | RFC-0010 |
| **Task (Domain Entity)** | Bounded unit of work with objective, dependencies, completion criteria, status lifecycle, and associated Runs and Artifacts; owned by `ailh-task`; a Run failure does not automatically imply Task failure. | RFC-0010 |
| **Artifact** | Persistent output, resource, or reference produced or consumed during execution with stable identity, type, version, provenance, access metadata, and metadata/content separation. | RFC-0010 |
| **Inference / Inference Node / Child Inference** | One logical recursive inference operation vs one node in a recursive execution tree vs a nested inference delegated by a parent node. | RFC-0027 |
| **Context Environment** | Programmable RLM interface for inspecting, searching, transforming, storing, and referencing large inputs without placing the entire input in every model call; distinct from Memory and Artifact Management. | RFC-0027 |
| **Inference Budget** | Inherited limits on recursion depth, nodes, model calls, tokens, time, concurrency, context operations, and tool execution across an inference hierarchy. | RFC-0027 |
| **Inference Trace** | Recorded inference hierarchy and execution history with parent-child relationships, context operations, model metadata, budgets, and results. | RFC-0027 |
| **Recursive Language Model (RLM) / Recursive Inference Runtime (RIR)** | Model capability and runtime pattern treating context as a programmable environment with bounded recursive decomposition vs the AILisp Harness runtime implementing it. | RFC-0027 |
| **Execution Snapshot** | Captured runtime state associated with a Checkpoint that explicitly distinguishes captured, referenced external, reconstructible, and non-recoverable state. | RFC-0028 |
| **Undo Record / Compensation** | Recorded reversal strategy and preconditions for an operation vs a new operation that offsets an effect which cannot be directly reversed. | RFC-0028 |
| **Recovery Point / Recovery Plan / Recovery Operation** | Valid execution point from which resumption is possible vs planned restoration procedure vs an individual restoration or compensation action. | RFC-0028 |
| **Execution Journal** | Ordered record of execution transitions, checkpoints, undo/compensation records, external operation references, and recovery decisions; not necessarily full event sourcing. | RFC-0028 |
| **Reversible / Compensatable / Irreversible Operation** | Operation that can be directly reversed vs one requiring a compensating operation vs one that cannot be reliably reversed or compensated. | RFC-0028 |

### 3.10 Live Programming, Self-Modification, and Runtime Isolation

Primary sources: RFC-0025, RFC-0026, RFC-0030.

| English | Definition | RFC |
| --- | --- | --- |
| **Runtime Introspection** | Structured APIs exposing Kernel, plugin, service, event, fiber, scope, effect, agent, run, and image metadata without direct internal access; sensitive data is filtered by authorization. | RFC-0025 |
| **Runtime Change** | Managed modification of definitions, configuration, plugins, services, or images through a controlled lifecycle with validation, rollback, and audit. | RFC-0025, RFC-0026 |
| **Image Metadata / Image Compatibility** | Version, implementation, Kernel/plugin, configuration, timestamp, format, and integrity information recorded for a managed image vs validation required before restoration. | RFC-0025 |
| **Change / ChangeSet** | Traceable proposed runtime modification vs a group of related changes with explicit dependencies and application boundaries. | RFC-0026 |
| **Change Lifecycle** | Proposed → Analyzed → Authorized → Validated → Prepared → Applied → Verified → Committed, with Rejected, Failed, Cancelled, Rolled Back, and Recovery Required outcomes. | RFC-0026 |
| **Change Validation** | Independent pre-deployment validation (syntax, compilation, structural, contract, static, unit/integration/security/runtime/regression) required by risk; passing validation does not authorize deployment. | RFC-0026 |
| **Deployment (Change)** | Controlled application of an approved Change through the Deployment Manager with declared scope, dependency-aware ordering, verification, and recovery readiness. | RFC-0026 |
| **Recovery Plan (Change)** | Predefined strategy for definition, plugin, or image recovery before a production Change is applied; rollback does not reverse external side effects. | RFC-0026 |
| **Trusted Kernel / Trusted Plugin / Untrusted Execution** | Security domains with explicit access boundaries: privileged Kernel infrastructure, reviewed authorized plugins, and isolated user/experimental/untrusted code. | RFC-0030 |
| **Isolation Profile / Isolation Provider** | Declarative isolation, trust, and permission profile vs implementation providing process, sandbox/container, or VM/microVM enforcement outside the Lisp runtime; owned by `ailh-isolation`. | RFC-0030 |
| **Trust Policy** | Rules determining plugin trust from publisher identity, signature/integrity verification, review status, declared permissions, behavior history, and environment policy. | RFC-0030 |
| **Tenant Environment** | Tenant-specific identity, configuration, resources, storage, and external integrations isolated from other tenants. | RFC-0030 |
| **Incident Containment** | Restricting or terminating affected execution, revoking capabilities/credentials, isolating affected plugins or processes, preserving evidence, and validating recovery. | RFC-0030 |

## 4. Maintenance

- New RFC terms should be added here first when they recur across more than one RFC or affect cross-RFC interfaces.
- When an RFC changes a term, update the RFC and this glossary in the same change.
- Preserve the `RFC-NNNN` references in glossary rows; they identify the primary defining specification, not every mention.

