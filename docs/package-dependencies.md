# Package Dependency Graph

English | [中文](package-dependencies.zh.md)

This document records the package-level dependency baseline established by
R0-02 in the [Refactoring Roadmap (R0–R6)](refactoring-roadmap.md). The check
reads production `src/**/package.lisp` files, extracts `defpackage` `:use` and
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

## R0-02 baseline

Initial baseline captured from the current production packages: 30 packages,
158 edges, no cycles.

```text
Package dependency graph: 30 packages, 158 edges
  ailh-agent -> ailh-event-registry, ailh-kernel, ailh-llm, ailh-platform, ailh-telemetry, ailh-tools, ailh-transport
  ailh-agent-lifecycle -> ailh-agent, ailh-ir, ailh-kernel, ailh-llm, ailh-persistence, ailh-platform
  ailh-attachments -> ailh-config, ailh-kernel, ailh-llm, ailh-platform
  ailh-builtins -> ailh-attachments, ailh-config, ailh-context, ailh-execution-adapters, ailh-json, ailh-kernel, ailh-platform, ailh-telemetry, ailh-tools, ailh-transport
  ailh-cli -> ailh-control, ailh-event-registry, ailh-json, ailh-kernel, ailh-platform, ailh-protocols, ailh-services
  ailh-config -> ailh-kernel
  ailh-context -> ailh-agent, ailh-kernel, ailh-llm, ailh-tools
  ailh-control -> ailh-agent, ailh-event-registry, ailh-kernel, ailh-llm, ailh-orchestration, ailh-platform, ailh-session, ailh-tools
  ailh-event-registry -> ailh-kernel
  ailh-execution-adapters -> ailh-config, ailh-execution-core, ailh-kernel, ailh-platform, ailh-security, ailh-telemetry, ailh-tools
  ailh-execution-core -> ailh-kernel, ailh-platform, ailh-security
  ailh-integrations -> ailh-config, ailh-context, ailh-json, ailh-kernel, ailh-llm-providers, ailh-platform, ailh-telemetry, ailh-tools, ailh-transport
  ailh-ir -> ailh-kernel
  ailh-json -> ailh-kernel
  ailh-kernel -> ailh-platform
  ailh-llm -> ailh-config, ailh-ir, ailh-kernel, ailh-platform, ailh-telemetry
  ailh-llm-providers -> ailh-config, ailh-ir, ailh-json, ailh-kernel, ailh-llm, ailh-platform, ailh-transport
  ailh-management -> ailh-config, ailh-kernel, ailh-runtime
  ailh-observability -> ailh-event-registry, ailh-json, ailh-kernel, ailh-session, ailh-telemetry, ailh-transport
  ailh-orchestration -> ailh-agent, ailh-execution-core, ailh-kernel, ailh-llm, ailh-platform, ailh-security, ailh-session, ailh-tools
  ailh-persistence -> ailh-agent, ailh-kernel, ailh-platform, ailh-session
  ailh-platform -> (none)
  ailh-protocols -> ailh-control, ailh-json, ailh-kernel, ailh-platform, ailh-services, ailh-transport
  ailh-runtime -> ailh-agent, ailh-agent-lifecycle, ailh-attachments, ailh-builtins, ailh-config, ailh-context, ailh-execution-adapters, ailh-execution-core, ailh-integrations, ailh-kernel, ailh-llm, ailh-llm-providers, ailh-orchestration, ailh-platform, ailh-security, ailh-session, ailh-tools
  ailh-security -> ailh-kernel, ailh-platform
  ailh-services -> ailh-attachments, ailh-config, ailh-context, ailh-control, ailh-kernel, ailh-llm, ailh-llm-providers, ailh-management, ailh-observability, ailh-orchestration, ailh-persistence, ailh-runtime, ailh-session
  ailh-session -> ailh-agent, ailh-event-registry, ailh-kernel, ailh-llm, ailh-platform, ailh-tools
  ailh-telemetry -> ailh-kernel, ailh-platform
  ailh-tools -> ailh-execution-core, ailh-ir, ailh-kernel, ailh-platform, ailh-security, ailh-telemetry
  ailh-transport -> ailh-json, ailh-kernel, ailh-platform
Cycles: none
```

The baseline includes the known legacy edges that later roadmap tasks remove
(for example `ailh-persistence` to `ailh-agent`/`ailh-session` and
`ailh-tools` to `ailh-execution-adapters`); those are architecture findings,
not approved target edges. The architecture tests enforce the **no-cycle**
guard on every run and use a seeded cycle fixture to prove that the guard fails
when a cycle is introduced.

## Related documents

- [Architecture](architecture.md) and [target ownership/dependency matrix](architecture.md#target-module-ownership-and-dependency-matrix-r0)
- [Refactoring Roadmap (R0–R6)](refactoring-roadmap.md)
- [RFC-0000 Lisp engineering standard](rfcs/RFC-0000-lisp-engineering-standard.md)
