# Package Dependency Graph

This document records the production package-level dependency graph. The check
reads `src/**/package.lisp` files, extracts `defpackage` `:use` and
`:import-from`/`:shadowing-import-from` edges, reports the graph, and fails if
any package-level cycle exists.

## How to run

```sh
./scripts/check-package-dependencies.sh
./scripts/check-package-dependencies.sh /path/to/project-root
```

The script is offline and deterministic. It scans `src/` only; test packages
and the isolated example plugin are outside the production graph. An optional
project root can be supplied for fixture and seeded-cycle tests.

## Diagram

The layered production package dependency graph is stored in
[docs/images/package-dependency-graph.svg](images/package-dependency-graph.svg).
Packages are arranged bottom-up from L0 (no dependencies) to L13, with arrows
from the dependent package to the package it depends on.

![Production package dependency graph](images/package-dependency-graph.svg)

## Current baseline

```text
<!-- generated-package-dependencies:start -->
Package dependency graph: 48 packages, 264 edges
  ailh-agent-codec -> ailh-agent-runtime, ailh-event-catalog, ailh-ir, ailh-kernel, ailh-llm
  ailh-agent-protocol -> ailh-kernel
  ailh-agent-runtime -> ailh-agent-protocol, ailh-definition-registry, ailh-event-catalog, ailh-ir, ailh-kernel, ailh-llm, ailh-persistence, ailh-platform, ailh-security, ailh-telemetry, ailh-tools, ailh-transport
  ailh-application -> ailh-content, ailh-context, ailh-llm, ailh-observability, ailh-orchestration, ailh-orchestration-runtime-protocol, ailh-recovery, ailh-session
  ailh-boot -> ailh-config, ailh-definition-registry, ailh-event-catalog, ailh-kernel, ailh-platform
  ailh-builtins -> ailh-config, ailh-content, ailh-execution-core, ailh-ir, ailh-json, ailh-kernel, ailh-platform, ailh-tools, ailh-transport
  ailh-cli -> ailh-protocols, ailh-services
  ailh-config -> ailh-kernel
  ailh-content -> ailh-config, ailh-kernel, ailh-llm, ailh-persistence, ailh-platform
  ailh-context -> ailh-agent-protocol, ailh-content, ailh-ir, ailh-kernel, ailh-llm, ailh-platform
  ailh-context-bridge -> ailh-agent-protocol, ailh-agent-runtime, ailh-content, ailh-context, ailh-kernel, ailh-llm
  ailh-control -> ailh-agent-protocol, ailh-agent-runtime, ailh-event-catalog, ailh-ir, ailh-kernel, ailh-llm, ailh-orchestration-runtime-protocol, ailh-platform, ailh-session, ailh-tools
  ailh-definition-registry -> ailh-kernel, ailh-platform
  ailh-dsl -> ailh-agent-runtime, ailh-definition-registry, ailh-execution-core, ailh-ir, ailh-kernel, ailh-memory, ailh-persistence, ailh-platform, ailh-security, ailh-workflow
  ailh-event-catalog -> ailh-kernel
  ailh-example -> ailh-kernel
  ailh-execution-adapters -> ailh-config, ailh-execution-core, ailh-kernel, ailh-platform, ailh-security, ailh-telemetry
  ailh-execution-core -> ailh-event-catalog, ailh-kernel, ailh-platform, ailh-security
  ailh-identity -> ailh-event-catalog, ailh-kernel, ailh-persistence, ailh-platform, ailh-security
  ailh-integrations -> ailh-config, ailh-context, ailh-ir, ailh-json, ailh-kernel, ailh-platform, ailh-telemetry, ailh-tools, ailh-transport
  ailh-ir -> ailh-definition-registry, ailh-kernel
  ailh-json -> ailh-kernel
  ailh-kernel -> ailh-platform
  ailh-llm -> ailh-config, ailh-ir, ailh-kernel, ailh-platform, ailh-telemetry
  ailh-llm-providers -> ailh-config, ailh-ir, ailh-json, ailh-kernel, ailh-llm, ailh-platform, ailh-transport
  ailh-management -> ailh-boot, ailh-config, ailh-kernel, ailh-platform
  ailh-memory -> ailh-config, ailh-content, ailh-definition-registry, ailh-event-catalog, ailh-kernel, ailh-persistence, ailh-platform, ailh-security
  ailh-observability -> ailh-event-catalog, ailh-json, ailh-kernel, ailh-platform, ailh-session, ailh-telemetry, ailh-transport
  ailh-orchestration -> ailh-agent-runtime, ailh-definition-registry, ailh-execution-core, ailh-ir, ailh-kernel, ailh-llm, ailh-persistence, ailh-platform, ailh-security, ailh-session, ailh-task, ailh-tools
  ailh-orchestration-runtime -> ailh-agent-runtime, ailh-ir, ailh-kernel, ailh-orchestration, ailh-orchestration-runtime-protocol, ailh-platform, ailh-session, ailh-skills, ailh-tools, ailh-workflow
  ailh-orchestration-runtime-protocol -> (none)
  ailh-persistence -> ailh-kernel, ailh-platform
  ailh-persistence-postgres -> ailh-kernel, ailh-persistence, ailh-persistence-sql
  ailh-persistence-sql -> ailh-kernel, ailh-persistence, ailh-platform
  ailh-persistence-sqlite -> ailh-kernel, ailh-persistence, ailh-persistence-sql
  ailh-platform -> (none)
  ailh-protocols -> ailh-event-catalog, ailh-json, ailh-kernel, ailh-platform, ailh-services, ailh-transport
  ailh-recovery -> ailh-persistence, ailh-platform
  ailh-security -> ailh-definition-registry, ailh-event-catalog, ailh-kernel, ailh-persistence, ailh-platform
  ailh-services -> ailh-agent-protocol, ailh-agent-runtime, ailh-application, ailh-boot, ailh-builtins, ailh-config, ailh-content, ailh-context, ailh-control, ailh-execution-adapters, ailh-execution-core, ailh-integrations, ailh-ir, ailh-kernel, ailh-llm, ailh-management, ailh-orchestration, ailh-orchestration-runtime-protocol, ailh-platform, ailh-security, ailh-session, ailh-skills, ailh-tools, ailh-workflow
  ailh-session -> ailh-agent-codec, ailh-agent-runtime, ailh-event-catalog, ailh-ir, ailh-kernel, ailh-llm, ailh-persistence, ailh-platform
  ailh-skills -> ailh-agent-runtime, ailh-content, ailh-definition-registry, ailh-event-catalog, ailh-ir, ailh-kernel, ailh-llm, ailh-persistence, ailh-platform, ailh-security, ailh-session, ailh-tools
  ailh-task -> ailh-kernel, ailh-persistence, ailh-platform
  ailh-telemetry -> ailh-kernel, ailh-platform
  ailh-tools -> ailh-event-catalog, ailh-execution-core, ailh-ir, ailh-kernel, ailh-platform, ailh-security, ailh-telemetry
  ailh-transport -> ailh-json, ailh-kernel, ailh-platform
  ailh-workflow -> ailh-agent-runtime, ailh-definition-registry, ailh-event-catalog, ailh-json, ailh-kernel, ailh-llm, ailh-orchestration, ailh-persistence, ailh-platform, ailh-security, ailh-session, ailh-skills, ailh-task
  ailh-workspace -> ailh-kernel, ailh-persistence, ailh-platform
Cycles: none
<!-- generated-package-dependencies:end -->
```

The architecture tests enforce the no-cycle guard on every run and use seeded
cycle fixtures to prove that the guard fails when a cycle is introduced. The
current graph has 48 packages, 264 edges, and zero cycles.

## Dependency rules

The architecture tests enforce four rule families:

1. **Capability/application boundary:** capability packages cannot import
   `ailh-application`, `ailh-control`, `ailh-services`,
   `ailh-protocols`, `ailh-management`, `ailh-cli`, `ailh-boot`, or
   `ailh-product`.
2. **Core/concrete-adapter boundary:** kernel, foundation, and capability
   modules outside the concrete adapter packages cannot import
   `ailh-llm-providers`, `ailh-execution-adapters`,
   `ailh-persistence-postgres`, or `ailh-persistence-sqlite`. Native database
   driver connectors stay behind the persistence provider plugins; capability
   modules depend only on persistence protocols.
3. **UI/internal-state boundary:** `ailh-cli` cannot import capability
   packages or `ailh-management`.
4. **UI/public-facade boundary:** UI packages (currently `ailh-cli`) may
   import only `ailh-services` and `ailh-protocols`, plus the reviewed external
   `clingon` dependency for command-line parsing; direct edges to
   `ailh-control`, kernel/foundation, capability, management, or product
   packages are rejected.

There are no temporary dependency exceptions. Seeded tests prove that each
rule family rejects forbidden edges.

Host/application packages are plugin-free. The built-in `:core/orchestration`
plugin is owned by the core `ailh-orchestration-runtime` package and consumed
through the `ailh-orchestration-runtime-protocol` interface. Any host-package
core-plugin factory fails the All-Plugin boundary check.

## Target dependency directions (R0)

The R0 target module map in [Architecture](architecture.md#target-refactor-module-map-r0) fixes the dependency directions the refactor must satisfy. Current guards enforce the active graph; after each refactor phase the corresponding target rule becomes a hard guard, and no target exception is allowed.

- **L0/L1 baseline:** `ailh-platform` depends on nothing; `ailh-kernel` depends only on `ailh-platform`; `ailh-foundation` packages depend only on kernel/platform. Kernel/foundation remain capability-free.
- **Domain base independence:** `ailh-session`, `ailh-workspace`, `ailh-task`, `ailh-content`, and `ailh-persistence` must not depend on `ailh-agent` (retired; merged into `ailh-agent-runtime`), `ailh-agent-runtime`, `ailh-tools`, `ailh-orchestration`, or `ailh-workflow`; session/content domain internals stay decoupled from agent/LLM internals. Domain modules may depend on `ailh-persistence` protocols to register owning-domain codecs/snapshots and never import database drivers or relational provider packages.
- **Task below scheduling and workflow:** `ailh-orchestration` and `ailh-workflow` both consume `ailh-task`; neither depends on the other, and `ailh-task` depends only on domain/kernel/foundation boundaries plus `ailh-persistence` protocols.
- **Isolation below execution:** `ailh-isolation` sits below `ailh-execution-core`; `ailh-execution-core` and `ailh-execution-adapters` consume isolation contracts, and execution adapters must not depend on `ailh-tools`.
- **Security/identity/governance layering:** `ailh-security` never depends on `ailh-identity` or `ailh-governance`; it may depend on `ailh-persistence` protocols to register redacted audit/event codecs. `ailh-identity` and `ailh-governance` may depend on `ailh-security` public authorization/policy protocols and persistence. `ailh-governance` may consume public workflow contracts; security remains independent.
- **Capability discovery:** `ailh-capability` depends on kernel/platform/foundation plus event catalog, RFC-0004/RFC-0008 and security public protocols; it builds a derived capability catalog/query/resolution layer, must not replace the Service Registry, domain registries, or RFC-0005 composition authority, and must not grant authorization or depend on host/application/UI packages.
- **Runtime lifecycle/operations boundary:** Runtime instance lifecycle orchestration belongs to `ailh-boot`/`ailh-services` (future `ailh-operations`), never `ailh-kernel`; runtime lease/fencing storage belongs to `ailh-persistence`, and lease/worker-registry/scheduler-recovery coordination belongs to future `ailh-operations` plugin services. `ailh-kernel` exposes only kernel start/stop and mechanisms and must not add Runtime Manager, lease, scheduler, or worker-registry APIs.
- **Recovery boundary:** `ailh-persistence` owns storage/lease/query primitives only; `ailh-recovery` depends on `ailh-persistence`, domain public protocols, and `ailh-security` public protocols, owns checkpoint/undo/recovery semantics, and must not depend on `ailh-image`, `ailh-operations`, or `ailh-change`.
- **L2/L3 direction:** capability modules (L2) must not import L3 modules (`ailh-image`, `ailh-change`, `ailh-dsl`, `ailh-operations`, `ailh-evaluation`) or host/application/UI modules.
- **Host/application and UI:** `ailh-boot` depends only on `ailh-kernel`/`ailh-platform`/`ailh-foundation` and composes plugins through public contracts; `ailh-management`, `ailh-application`, `ailh-services`, `ailh-protocols`, and `ailh-control` are plugin-free and depend on public capability protocols. `ailh-runtime` is deleted; its runtime-configuration, profile-file, health, and host-facade responsibilities live in `ailh-services`. `ailh-management` is narrowed to plugin management. `ailh-cli`, `ailh-devtools`, and `ailh-testing` are L4 consumers of public services/protocols only.
- **Agent runtime merge:** `ailh-agent-runtime` owns agent definitions, the replaceable Agent Loop, RFC-0007 Run Manager, and handoff orchestration; legacy `ailh-agent` and `ailh-agent-lifecycle` systems and the `:agent-manager` service contract were removed, and host/application modules consume `ailh-agent-protocol` or `ailh-agent-runtime` public APIs rather than legacy agent internals.
- **No cycles and no security-by-namespace:** every target dependency graph is acyclic; Common Lisp packages, symbols, lexical scopes, and dynamic bindings are never treated as security or isolation boundaries (RFC-0030).

## ASDF system-to-package dependency contract

Production module `.asd` files declare the owning systems of their packages'
`defpackage` imports plus qualified `package:` references (qualified
references are not edges in the package-import script above, so the system
check scans source text for them as well). The
`t/architecture/system-boundary-tests.lisp` test
(`system-vs-package-dependency-boundaries`) derives package ownership from
ASDF `:components`, checks every direct `:depends-on` set in both directions,
rejects system cycles, enforces one package per system except for the
multi-package foundation bundle, and preserves the one-way host/plugin
composition dependency direction.

## Related documents

- [Architecture](architecture.md) and [module ownership and dependency boundaries](architecture.md#3-module-ownership-and-dependency-boundaries)
- [Developer Guide](developer-guide.md)
- [Service Contract Inventory](service-contract-inventory.md)
- [RFC-0000 Lisp engineering standard](rfcs/RFC-0000.md)
