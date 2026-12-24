# Package Dependency Graph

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

The R0-02 initial baseline captured 30 packages, 158 edges, and no cycles.
After R1-02 added the owner-domain `ailh-agent-codec` package, R1-03 added
the `ailh-agent-protocol` package, R1-04 added the shared
`ailh-definition-registry` package, R1-05 added the agent-side
`ailh-context-bridge` package, R2-01 extracted persistence into the pure
`ailh-persistence` system with a session-side adapter bridge, R2-02 added
domain-owned persistence codec/snapshot registration (including the
orchestration -> persistence registration edge), R2-03 consolidated the
session snapshot stores onto the durable session backends and shared
persistence adapter contract, and R2-04 extracted shared content contracts,
artifacts, content stores, spill policy, and attachments into `ailh-content`
with the original `ailh-attachments` API temporarily preserved as a compatibility package (removed in ADR-0138);
R2-05 added file-backed persistence store implementations and conformance tests
without changing the package graph; R3-01 extracted the security package into
the standalone `ailh-security` ASDF system under `src/security/` without
changing package edges; R3-02 added the unified security decision/approval
pipeline inside `ailh-security` and routed tool, execution, workflow, and
control adapters through it without adding package edges; R3-03 moved terminal,
browser/computer-use, worktree, run-code adapters, and their configuration to
`src/execution/adapters/` in the separate `ailh-execution-adapters` system
(tools depends only on the execution core protocol) without changing package
edges; R3-04 extracted first-party builtins into standalone `ailh-builtins`
under `src/builtins/` without changing package edges; R4-02 moved the
orchestration product integration layer into a dedicated
`ailh-product-adapter` package under `src/product-adapter/` (the
control, runtime, and services packages now depend one-way on the product
adapter while orchestration has no product/control dependency); R4-03 extracted
durable workflow definitions, execution, projections, conditions, and
persistence codecs into the standalone `ailh-workflow` package/system under
`src/workflow/` (product-adapter and runtime import the workflow facade, and
orchestration no longer contains or depends on workflow modules); R4-04
extracted skill definitions, selection, descriptor loading, layered catalogs,
lazy loader binding, conditions, and the skill descriptor adapter into the
standalone `ailh-skills` package/system under `src/skills/` (workflow,
product-adapter, and runtime import the skills facade; orchestration has no
skill files or skills dependency); R5-01 extracted observability into the
standalone `ailh-observability` system under `src/observability/`, adding a
platform-time import edge for provenance/cost timestamps while keeping
observability dependent only on kernel/foundation/session protocols and removing
the module from control ownership; R5-02 moved the runtime composition root to
`src/runtime/` (`ailh-runtime`) and promoted `ailh-product-adapter` to its own
ASDF system so runtime/control depend on it one-way; R5-03 moved management to
`src/management/` (`ailh-management`) depending only on kernel/foundation and
runtime, without changing package edges; R5-04 split services and protocols
into standalone packages and removed the protocols -> control edge because
protocol adapters now consume public services only; R5-05 moved configuration
schema declarations into owning modules, added foundation config layer/safe
reader helpers, and removed the services -> config edge because services now
delegate profile directory/safe-reader behavior to management, giving 38
packages, 207 edges, and no cycles; R5-06 adapted CLI/Emacs to public
services/protocol clients only, classified control query/command methods,
removed `ailh-cli` package imports of `ailh-control`, kernel/foundation/json/
event-registry/platform, and left only `ailh-services` and `ailh-protocols` as
CLI package edges, giving 38 packages, 204 edges, and no cycles; R5-07 adds
contract tests under `t/conformance/` only (tests are outside the production
package graph) and leaves the graph unchanged; R6-01 splits persistence
recovery and MCP client source files without changing package imports or
edges, keeping 38 packages, 204 edges, and no cycles; R6-02 splits execution
remote and orchestration task/coordinator source files without changing package
imports or edges, keeping 38 packages, 204 edges, and no cycles; R6-03 splits
foundation config schema and application service source files without changing
package imports or edges, keeping 38 packages, 204 edges, and no cycles; R6-04
adds the new-module template and compliance guards without changing production
source packages or edges, keeping 38 packages, 204 edges, and no cycles; R6-05
maps future M36–M40 RFC domains to planned owner modules and dependencies
without adding packages or edges, keeping 38 packages, 204 edges, and no cycles;
R6-06 extracts the advanced execution adapter port into `ailh-execution-core`
(builtins now imports `ailh-execution-core` instead of
`ailh-execution-adapters`), moves shared HTTP secret redaction into
`ailh-transport` so MCP/LSP integrations import transport directly instead of
`ailh-llm-providers`, and removes the now-unused kernel import from
`ailh-execution-adapters` conditions. R6-06 ended with 38 packages, 202 edges,
and no cycles. The post-R6 compatibility cleanup (ADR-0138) removed the
`ailh-attachments` compatibility package and package-level re-exports; moving
callers to canonical owner packages (`ailh-ir`, `ailh-content`,
`ailh-agent-protocol`/`ailh-platform`, `ailh-llm`/`ailh-json`/`ailh-transport`,
`ailh-services`, and `ailh-agent`) produced a graph of 37 packages, 211
edges, and no cycles, with no temporary dependency exceptions. The stale-import
and package-hygiene cleanup (ADR-0142) removed the unused whole-package edges
`ailh-control -> ailh-orchestration` (control now uses `ailh-product-adapter`),
`ailh-agent-lifecycle -> ailh-agent-protocol`, and `ailh-builtins -> ailh-telemetry`, producing the current graph of 37 packages, 208 edges, and no
cycles. The XDG Base Directory compliance change (ADR-0144) adds the `ailh-management -> ailh-platform` package edge for XDG default plugin-store resolution, producing the current graph of 37 packages, 209 edges, and no cycles. AP2-01 adds the capability-free `ailh-boot` package (edges to `ailh-config`, `ailh-kernel`, and `ailh-platform`) and the `ailh-services -> ailh-boot` package import edge, producing 38 packages, 213 edges, and no cycles. AP2-02 adds the `ailh-management -> ailh-boot` package import edge for built-in core catalog diagnostics, producing 38 packages, 214 edges, and no cycles. AP2-03–AP2-06 add no new package edges (38 packages, 214 edges, 0 cycles). AP3–AP5-01 add no package edges (38 packages, 216 edges, 0 cycles after runtime host composition/service resolution). AP5-02 splits concrete capability/provider adapters out of `ailh-services` into the host/application `ailh-application` package: `ailh-services` drops its direct edges to content/context/llm/llm-providers/observability/orchestration/persistence/product-adapter/session, adds one edge to `ailh-application`, and `ailh-application` imports those nine capability/provider systems, producing 39 packages, 217 edges, and no cycles.

```text
Package dependency graph: 39 packages, 217 edges
  ailh-agent -> ailh-agent-protocol, ailh-event-registry, ailh-ir, ailh-kernel, ailh-llm, ailh-platform, ailh-telemetry, ailh-tools, ailh-transport
  ailh-agent-codec -> ailh-agent, ailh-event-registry, ailh-ir, ailh-kernel, ailh-llm
  ailh-agent-lifecycle -> ailh-agent, ailh-definition-registry, ailh-ir, ailh-kernel, ailh-llm, ailh-persistence, ailh-platform
  ailh-agent-protocol -> ailh-kernel
  ailh-application -> ailh-content, ailh-context, ailh-llm, ailh-llm-providers, ailh-observability, ailh-orchestration, ailh-persistence, ailh-product-adapter, ailh-session
  ailh-boot -> ailh-config, ailh-kernel, ailh-platform
  ailh-builtins -> ailh-config, ailh-content, ailh-execution-core, ailh-ir, ailh-json, ailh-kernel, ailh-platform, ailh-tools, ailh-transport
  ailh-cli -> ailh-protocols, ailh-services
  ailh-config -> ailh-kernel
  ailh-content -> ailh-config, ailh-kernel, ailh-llm, ailh-platform
  ailh-context -> ailh-agent-protocol, ailh-content, ailh-ir, ailh-kernel, ailh-llm
  ailh-context-bridge -> ailh-agent, ailh-agent-protocol, ailh-content, ailh-context, ailh-kernel, ailh-llm
  ailh-control -> ailh-agent, ailh-agent-protocol, ailh-event-registry, ailh-ir, ailh-kernel, ailh-llm, ailh-platform, ailh-product-adapter, ailh-session, ailh-tools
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
  ailh-persistence -> ailh-kernel, ailh-platform
  ailh-platform -> (none)
  ailh-product-adapter -> ailh-agent, ailh-ir, ailh-kernel, ailh-orchestration, ailh-platform, ailh-session, ailh-skills, ailh-tools, ailh-workflow
  ailh-protocols -> ailh-event-registry, ailh-json, ailh-kernel, ailh-platform, ailh-services, ailh-transport
  ailh-runtime -> ailh-agent, ailh-agent-lifecycle, ailh-builtins, ailh-config, ailh-content, ailh-context, ailh-context-bridge, ailh-execution-adapters, ailh-execution-core, ailh-integrations, ailh-ir, ailh-kernel, ailh-llm, ailh-orchestration, ailh-platform, ailh-product-adapter, ailh-security, ailh-session, ailh-skills, ailh-tools, ailh-workflow
  ailh-security -> ailh-definition-registry, ailh-kernel, ailh-platform
  ailh-services -> ailh-application, ailh-boot, ailh-control, ailh-kernel, ailh-management, ailh-platform, ailh-runtime
  ailh-session -> ailh-agent, ailh-agent-codec, ailh-event-registry, ailh-ir, ailh-kernel, ailh-llm, ailh-persistence, ailh-platform
  ailh-skills -> ailh-agent, ailh-definition-registry, ailh-ir, ailh-kernel, ailh-llm, ailh-session, ailh-tools
  ailh-telemetry -> ailh-kernel, ailh-platform
  ailh-tools -> ailh-execution-core, ailh-ir, ailh-kernel, ailh-platform, ailh-security, ailh-telemetry
  ailh-transport -> ailh-json, ailh-kernel, ailh-platform
  ailh-workflow -> ailh-agent, ailh-definition-registry, ailh-kernel, ailh-llm, ailh-orchestration, ailh-persistence, ailh-platform, ailh-security, ailh-session, ailh-skills
Cycles: none
```

The R6-06 closeout resolved the remaining legacy edges: `ailh-builtins`
consumes the advanced execution adapter port from `ailh-execution-core`
instead of importing concrete adapters, and `ailh-integrations` consumes
shared HTTP transport and redaction primitives directly from `ailh-transport`
instead of `ailh-providers`. The post-R6 compatibility cleanup (ADR-0138)
removed `ailh-attachments` and replaced compatibility re-export imports with
direct canonical imports; the graph above is the resulting 37-package baseline. The architecture tests enforce the **no-cycle**
guard on every run and use a seeded cycle fixture to prove that the guard fails
when a cycle is introduced.

## Forbidden dependency rules (R0-03)

The architecture tests enforce four rule families:

1. **Capability/application boundary:** capability packages cannot import
   `ailh-application`, `ailh-control`, `ailh-runtime`, `ailh-services`,
   `ailh-protocols`, `ailh-management`, `ailh-cli`, `ailh-boot`, or
   `ailh-product`.
2. **Core/concrete-adapter boundary:** core packages (kernel, foundation, and
   capability modules outside the concrete adapter packages) cannot import
   `ailh-llm-providers` or `ailh-execution-adapters` (and future packages added
   to the concrete-adapter registry).
3. **UI/internal-state boundary:** `ailh-cli` cannot import capability packages,
   `ailh-runtime`, or `ailh-management`.
4. **UI/public-facade boundary (R5-06):** UI packages (currently `ailh-cli`) may
   import only `ailh-services` and `ailh-protocols`; direct edges to
   `ailh-control`, kernel/foundation, capability, runtime/management,
   product-adapter, or product packages are rejected.

Historical R0–R6 exceptions were explicit in the architecture test with an
owner and removal milestone; a violation without an entry fails, and a stale
entry that no longer matches a current violation also fails. Seeded tests prove
that each rule family rejects forbidden edges.

Final closeout (R6-06 + ADR-0138): `*dependency-rule-exceptions*` is empty and
no temporary exceptions remain. The prior `ailh-builtins -> ailh-execution-adapters` edge is replaced by the execution-core advanced
adapter port, the prior `ailh-integrations -> ailh-llm-providers` edge is
removed by shared `ailh-transport` HTTP/redaction ownership, and the
compatibility cleanup adds no alias package or re-export exception.

## ASDF system-to-package dependency contract (ADR-0140)

The package graph above is unchanged by the post-R6 ASDF granularity split:
`ailh-platform`, `ailh-llm-providers`, `ailh-agent-protocol`,
`ailh-agent-codec`, `ailh-context`, and `ailh-context-bridge` became standalone
systems, and all production module `.asd` files now declare exactly the owning
systems of their packages' `defpackage` imports plus qualified `package:`
references (qualified references are not edges in the package-import script
above, so the system check scans source text for them as well). The
`t/architecture/system-boundary-tests.lisp` test
(`system-vs-package-dependency-boundaries`) derives package ownership from ASDF
`:components`, checks every direct `:depends-on` set in both directions, rejects
system cycles, enforces one package per system (except the seven-package
`ailh-foundation` shared bundle), and requires `ailh-product` to depend on all
32 production module systems. The package graph was 37 packages, 211 edges, and
0 cycles at the end of ADR-0141. ADR-0141 replaced 12 lower-layer re-exports in
`ailh-services` with service-owned APIs without changing package edges; ADR-0142
then pruned unused imports and duplicate package definitions, removed the three
stale package edges above, flattened the control host service files into
`src/control/host-*.lisp` to eliminate the package-boundary exception, and
froze the `ailh-kernel` and `ailh-services` export surfaces at 365 and 183
symbols. The graph now is 39 packages, 217 edges, and 0 cycles after ADR-0144 adds the management -> platform edge for XDG path resolution, AP2-01 adds the boot package and services -> boot edge, AP2-02 adds the management -> boot edge, AP4-02 adds the execution-adapters -> kernel edge, AP4-03 adds the context-bridge -> kernel edge, and AP4-04 adds no package edges (tools/builtins/integrations already import the kernel platform/protocol APIs) while growing `ailh-tools` to 227, `ailh-integrations` to 187, and `ailh-builtins` to 59 exports; AP4-05 also adds no package edges (agent/lifecycle already depend on kernel, agent, persistence, and runtime on both) while growing `ailh-agent` to 277 and `ailh-agent-lifecycle` to 169 exports; AP4-06 likewise adds no package edges (kernel/session/tools/skills/workflow/product-adapter imports already existed) while growing `ailh-orchestration` to 482, `ailh-workflow` to 106, `ailh-skills` to 58, and `ailh-product-adapter` to 38 exports. AP4-07 adds no package edges (agent/lifecycle/kernel and runtime/llm/skills/tools imports already existed) while growing `ailh-agent` to 282, `ailh-agent-lifecycle` to 172, and `ailh-runtime` to 173 exports (the kernel/services budget remains 420/190 exports after AP2-05 adds protected-service kernel APIs; `ailh-boot` exports 137 after AP2-06 adds fail-fast diagnostics; `ailh-context` exports 155 and `ailh-context-bridge` exports 9 after AP4-03; total exports are 5860). AP5-01 adds no package edges (runtime already imported kernel service-registry APIs and services already depended on boot/runtime) while growing `ailh-boot` to 138 exports (`bootstrap-adopt-plugin-tree`) and `ailh-runtime` to 177 exports (`runtime-plugin-skill-layers`, `runtime-plugin-workflow-directories`, `runtime-plugin-subagent-session-backend`, `make-runtime-mcp-sampling-handler`); AP5-02 adds the `ailh-application` package/adapters (23 exports) and reroutes `ailh-services` edges through it, reducing `ailh-services` concrete imports while keeping its 190-symbol export surface; total exports are 5888 across 39 packages, 217 edges, and 0 cycles. AP5-03 adds no package edges (control/protocols entrypoints and services host composition use already-present kernel/boot/services imports) while growing `ailh-control` from 224 to 229 exports (five public inspect/health functions plus protocol query methods) and `ailh-protocols` from 45 to 47 exports (`protocol-install-bootstrap-host`, `protocol-clear-bootstrap-host`); `ailh-services` keeps its 190-symbol facade, total exports are 5895 across 39 packages, 217 edges, and 0 cycles, and service contracts remain 55. AP5-04 adds no package edges (boot deprecation support uses existing kernel/config imports, runtime adds a kernel generic method, management/services already depend on boot) while adding `src/boot/deprecation.lisp` and growing `ailh-boot` from 138 to 146 exports, `ailh-kernel` from 420 to 421 (`plugin-deprecation-diagnostics`, reviewed budget increased), `ailh-runtime` from 177 to 180 (`runtime-capability-plugin-deprecated` condition/readers), and `ailh-management` from 61 to 62 (`profile-composition-deprecations`); `ailh-services` keeps 190 exports. AP5-05 adds no package edges (profile rows, builtin web-config coercion, provider model-capabilities, boot descriptor discovery, and docs/tests use existing dependencies) while growing `ailh-boot` from 146 to 147 exports (`bootstrap-discover-plugins`), `ailh-builtins` from 59 to 60 (`builtin-tools-service-web-config`), and `ailh-runtime` from 180 to 181 (`runtime-web-config`); `ailh-services` keeps 190 exports. AP6-01 adds no package edges (session composition validation uses the existing kernel `compare-versions` API, boot composition snapshots use existing kernel service/plugin APIs, and control/services exchanges stay within existing session/control/services edges) while growing `ailh-session` from 167 to 184 exports, `ailh-boot` from 147 to 148 (`bootstrap-host-plugin-composition`), and `ailh-control` from 229 to 230 (`control-host-plugin-composition`); `ailh-services` keeps 190 exports. AP6-02 adds no package edges, packages, exports, or service contracts: lifecycle fault-injection hardening only adds internal kernel failure-condition tracking, context/scope cleanup on failure paths, and failed-plugin health/doctor issue reporting, with focused tests under `t/kernel/`. AP6-03 adds no package edges or packages (manifest bounds and registry protection are internal kernel changes; dump redaction adds `bootstrap-redact-profile-values` to the existing boot export surface and services/management already depend on boot) while growing `ailh-boot` from 148 to 149 exports; `ailh-services` keeps 190 exports and service contracts remain 55. AP6-04 adds no package edges, packages, exports, or service contracts: scoped service lookup caching and linear prompt assembly are internal implementation changes, and benchmark wiring uses existing systems. AP6-05 adds no package edges, packages, exports, or service contracts: the consolidated compliance suite and boundary-script host allowlist/duplicate-role guard are test/script-only enforcement changes. AP6-06 removes dead transitional compatibility factory exports (`ailh-runtime` 181 to 171, `ailh-builtins` 60 to 59, `ailh-integrations` 187 to 185) without changing packages, package edges, or service contracts. The graph remains 39 packages, 217 edges, and 0 cycles with 5918 total exports across 453 production source files and 126319 production lines; service contracts remain 55.

## Related documents

- [Architecture](architecture.md) and [module ownership and dependency boundaries](architecture.md#module-ownership-and-dependency-boundaries)
- [Refactoring Roadmap (R0–R6)](refactoring-roadmap.md)
- [RFC-0000 Lisp engineering standard](rfcs/RFC-0000-lisp-engineering-standard.md)


## Current status (post-AP6 internal prototype cleanup)

ADR-0184 removed all internal-prototype compatibility adapters
(`src/boot/deprecation.lisp`, `src/runtime/capabilities.lisp`,
`src/application/providers.lisp`) and the runtime capability
registry/plugin bridge, plus legacy flat profile field parsing, profile
plugin-directory discovery, and deprecation surfaces. `ailh-application` no
longer depends on `ailh-llm-providers`; its providers adapter module was
removed. The package graph is 39 packages, 216 edges, and 0 cycles with no
forbidden dependency edges; total exports are 5872 across 451 production source
files and 125267 production lines. Direct programmatic runtime defaults live in
`src/runtime/defaults.lisp` and are covered by the AP6-05 constructor
allowlist.
