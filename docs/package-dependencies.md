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

## Current baseline

```text
<!-- generated-package-dependencies:start -->
Package dependency graph: 40 packages, 220 edges
  ailh-agent -> ailh-agent-protocol, ailh-event-registry, ailh-ir, ailh-kernel, ailh-llm, ailh-platform, ailh-telemetry, ailh-tools, ailh-transport
  ailh-agent-codec -> ailh-agent, ailh-event-registry, ailh-ir, ailh-kernel, ailh-llm
  ailh-agent-lifecycle -> ailh-agent, ailh-definition-registry, ailh-ir, ailh-kernel, ailh-llm, ailh-persistence, ailh-platform
  ailh-agent-protocol -> ailh-kernel
  ailh-application -> ailh-content, ailh-context, ailh-llm, ailh-observability, ailh-orchestration, ailh-orchestration-runtime-protocol, ailh-persistence, ailh-session
  ailh-boot -> ailh-config, ailh-event-registry, ailh-kernel, ailh-platform
  ailh-builtins -> ailh-config, ailh-content, ailh-execution-core, ailh-ir, ailh-json, ailh-kernel, ailh-platform, ailh-tools, ailh-transport
  ailh-cli -> ailh-protocols, ailh-services
  ailh-config -> ailh-kernel
  ailh-content -> ailh-config, ailh-kernel, ailh-llm, ailh-platform
  ailh-context -> ailh-agent-protocol, ailh-content, ailh-ir, ailh-kernel, ailh-llm
  ailh-context-bridge -> ailh-agent, ailh-agent-protocol, ailh-content, ailh-context, ailh-kernel, ailh-llm
  ailh-control -> ailh-agent, ailh-agent-protocol, ailh-event-registry, ailh-ir, ailh-kernel, ailh-llm, ailh-orchestration-runtime-protocol, ailh-platform, ailh-session, ailh-tools
  ailh-definition-registry -> ailh-kernel, ailh-platform
  ailh-event-registry -> ailh-kernel
  ailh-execution-adapters -> ailh-config, ailh-execution-core, ailh-ir, ailh-kernel, ailh-platform, ailh-security, ailh-telemetry, ailh-tools
  ailh-execution-core -> ailh-kernel, ailh-platform, ailh-security
  ailh-integrations -> ailh-config, ailh-context, ailh-ir, ailh-json, ailh-kernel, ailh-platform, ailh-telemetry, ailh-tools, ailh-transport
  ailh-ir -> ailh-definition-registry, ailh-kernel
  ailh-json -> ailh-kernel
  ailh-kernel -> ailh-platform
  ailh-llm -> ailh-config, ailh-ir, ailh-kernel, ailh-platform, ailh-telemetry
  ailh-llm-providers -> ailh-config, ailh-ir, ailh-json, ailh-kernel, ailh-llm, ailh-platform, ailh-transport
  ailh-management -> ailh-boot, ailh-config, ailh-kernel, ailh-platform, ailh-runtime
  ailh-observability -> ailh-event-registry, ailh-json, ailh-kernel, ailh-platform, ailh-session, ailh-telemetry, ailh-transport
  ailh-orchestration -> ailh-agent, ailh-definition-registry, ailh-execution-core, ailh-ir, ailh-kernel, ailh-llm, ailh-persistence, ailh-platform, ailh-security, ailh-session, ailh-tools
  ailh-orchestration-runtime -> ailh-agent, ailh-ir, ailh-kernel, ailh-orchestration, ailh-orchestration-runtime-protocol, ailh-platform, ailh-session, ailh-skills, ailh-tools, ailh-workflow
  ailh-orchestration-runtime-protocol -> (none)
  ailh-persistence -> ailh-kernel, ailh-platform
  ailh-platform -> (none)
  ailh-protocols -> ailh-event-registry, ailh-json, ailh-kernel, ailh-platform, ailh-services, ailh-transport
  ailh-runtime -> ailh-agent, ailh-agent-lifecycle, ailh-agent-protocol, ailh-builtins, ailh-config, ailh-content, ailh-context, ailh-execution-adapters, ailh-execution-core, ailh-integrations, ailh-ir, ailh-kernel, ailh-llm, ailh-orchestration, ailh-orchestration-runtime-protocol, ailh-platform, ailh-security, ailh-session, ailh-skills, ailh-tools, ailh-workflow
  ailh-security -> ailh-definition-registry, ailh-event-registry, ailh-kernel, ailh-platform
  ailh-services -> ailh-application, ailh-boot, ailh-control, ailh-kernel, ailh-management, ailh-platform, ailh-runtime
  ailh-session -> ailh-agent, ailh-agent-codec, ailh-event-registry, ailh-ir, ailh-kernel, ailh-llm, ailh-persistence, ailh-platform
  ailh-skills -> ailh-agent, ailh-definition-registry, ailh-ir, ailh-kernel, ailh-llm, ailh-session, ailh-tools
  ailh-telemetry -> ailh-kernel, ailh-platform
  ailh-tools -> ailh-event-registry, ailh-execution-core, ailh-ir, ailh-kernel, ailh-platform, ailh-security, ailh-telemetry
  ailh-transport -> ailh-json, ailh-kernel, ailh-platform
  ailh-workflow -> ailh-agent, ailh-definition-registry, ailh-kernel, ailh-llm, ailh-orchestration, ailh-persistence, ailh-platform, ailh-security, ailh-session, ailh-skills
Cycles: none
<!-- generated-package-dependencies:end -->
```

The architecture tests enforce the no-cycle guard on every run and use seeded
cycle fixtures to prove that the guard fails when a cycle is introduced. The
current graph has 40 packages, 217 edges, and zero cycles.

## Dependency rules

The architecture tests enforce four rule families:

1. **Capability/application boundary:** capability packages cannot import
   `ailh-application`, `ailh-control`, `ailh-runtime`, `ailh-services`,
   `ailh-protocols`, `ailh-management`, `ailh-cli`, `ailh-boot`, or
   `ailh-product`.
2. **Core/concrete-adapter boundary:** kernel, foundation, and capability
   modules outside the concrete adapter packages cannot import
   `ailh-llm-providers` or `ailh-execution-adapters`.
3. **UI/internal-state boundary:** `ailh-cli` cannot import capability
   packages, `ailh-runtime`, or `ailh-management`.
4. **UI/public-facade boundary:** UI packages (currently `ailh-cli`) may
   import only `ailh-services` and `ailh-protocols`; direct edges to
   `ailh-control`, kernel/foundation, capability, runtime/management, or
   product packages are rejected.

There are no temporary dependency exceptions. Seeded tests prove that each
rule family rejects forbidden edges.

Host/application packages are plugin-free. The built-in `:core/orchestration`
plugin is owned by the core `ailh-orchestration-runtime` package and consumed
through the `ailh-orchestration-runtime-protocol` interface. Any host-package
core-plugin factory fails the All-Plugin boundary check.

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
- [RFC-0000 Lisp engineering standard](rfcs/RFC-0000-lisp-engineering-standard.md)
