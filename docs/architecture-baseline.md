# Architecture Baseline Metrics (R0-05)

This document stores the R0-05 architecture refactoring baseline. The metrics
are reproducible with `./scripts/architecture-metrics.sh` and cover package
export counts, large-file hotspots, and the package dependency/forbidden-edge
baseline. The baseline is a snapshot for comparing R0–R6 progress; it is not a
permanent cap.

Related documents:

- [Refactoring Roadmap (R0–R6)](refactoring-roadmap.md)
- [All-Plugin Architecture Roadmap (AP0–AP6)](all-plugin-architecture-roadmap.md)
- [All-Plugin System and Contract Inventory](all-plugin-system-inventory.md)
- [All-Plugin Service Contract Inventory](service-contract-inventory.md)
- [Architecture](architecture.md) and [Architecture decisions](architecture-decisions.md)
- [Package Dependency Graph](package-dependencies.md)
- [Cross-Domain Contract and Duplication Inventory](contract-inventory.md)
- [Orchestration Export Split Plan](orchestration-split-plan.md)
- [Developer Guide](developer-guide.md)

## 1. Reproduce the report

Run from the repository root:

```sh
./scripts/architecture-metrics.sh
```

The script scans production `src/` source files and package definitions,
reads the package dependency graph with
`./scripts/check-package-dependencies.sh --format sexp`, and prints a
deterministic report. It does not load external services or require
credentials. Use an optional project root argument for a copy of the
repository:

```sh
./scripts/architecture-metrics.sh /path/to/project-root
```

## 2. Baseline summary

Captured for R0-05 and refreshed after R1-01/R1-02/R1-03/R1-04/R1-05/R1-06/R2-01/R2-02/R2-03/R2-04/R2-05/R3-01/R3-02/R3-03/R3-04/R3-06/R4-01/R4-02/R4-03/R4-04/R4-05/R4-06/R5-01/R5-02/R5-03/R5-04/R5-05/R5-06/R5-07/R6-01/R6-02/R6-03/R6-04/R6-05/R6-06 the post-R6 compatibility cleanup (ADR-0138), the configuration-ownership cleanup (ADR-0139), the ASDF granularity split (ADR-0140), the service-owned facade cleanup (ADR-0141), the dependency/package hygiene cleanup (ADR-0142), the XDG Base Directory compliance change (ADR-0144), the opt-in default profile discovery change (ADR-0145), the version/commit metadata change (ADR-0146), the XDG/legacy user-directory compatibility change (ADR-0148), the state/cache user-directory defaults change (ADR-0149), the provider model listing CLI change (ADR-0150), the agent-lifecycle source grouping change (ADR-0151), the execution-core source grouping change (ADR-0152), the execution-core system rename (ADR-0153), and the persistent CLI chat continuation change (ADR-0154), the bootstrap host
introduction (ADR-0157), the built-in core plugin catalog (ADR-0158), the
profile plugin tree (ADR-0159), host mode composition (ADR-0160), the
protected service contracts (ADR-0161), fail-fast boot diagnostics
(ADR-0162), the finalized canonical service contract inventory
(ADR-0163), the pilot core plugins/template (ADR-0164), scoped agent
contribution resolution (ADR-0165), storage core plugins/provider backends
(ADR-0166), protected security/execution core plugins (ADR-0167),
context/system-prompt core plugins (ADR-0168), tools/built-ins/MCP-LSP core
plugins (ADR-0169), agent registry/loop/lifecycle core plugins (ADR-0170), and
workflow/orchestration/skills/scheduler/subagent core plugins (ADR-0171), and
per-agent scope/context isolation, presets, and disposal (ADR-0172), the
host runtime composition/service-resolution cutover (ADR-0173), the
application service facade/adapter split (ADR-0174), the bootstrap-host
entrypoints and public inspect/diagnostics change (ADR-0175), the
compatibility deprecation diagnostics/migration policy change (ADR-0176), the
all-plugin examples/documentation migration (ADR-0177), session plugin
composition recording (ADR-0178), lifecycle fault-injection hardening
(ADR-0179), the security review/manifest bounds/protected-service/dump
redaction change (ADR-0180), the performance baselines/scoped service caching
change (ADR-0181), the consolidated All-Plugin compliance gates change
(ADR-0182), and the AP6-06 architecture closeout/dead-factory cleanup
(ADR-0183) from the current production tree:

| Metric | Baseline |
| --- | --- |
| Production packages | 39 |
| Package dependency edges | 217 |
| Package dependency cycles | 0 |
| Total exported symbols | 5918 |
| Production Lisp source files | 453 |
| Production Lisp source | 126319 |

## 3. Per-package export counts

Export counts come from the production `src/**/package.lisp` `defpackage`
`:export` lists and are sorted by descending count, then package name.

| Package | Exports |
| --- | --- |
| `ailh-orchestration` | 482 |
| `ailh-llm` | 428 |
| `ailh-kernel` | 421 |
| `ailh-persistence` | 390 |
| `ailh-execution-core` | 372 |
| `ailh-agent` | 282 |
| `ailh-tools` | 227 |
| `ailh-control` | 230 |
| `ailh-services` | 190 |
| `ailh-integrations` | 185 |
| `ailh-platform` | 180 |
| `ailh-runtime` | 171 |
| `ailh-security` | 175 |
| `ailh-agent-lifecycle` | 172 |
| `ailh-session` | 184 |
| `ailh-context` | 155 |
| `ailh-transport` | 151 |
| `ailh-execution-adapters` | 149 |
| `ailh-boot` | 149 |
| `ailh-content` | 130 |
| `ailh-workflow` | 106 |
| `ailh-observability` | 105 |
| `ailh-telemetry` | 91 |
| `ailh-config` | 89 |
| `ailh-agent-protocol` | 67 |
| `ailh-cli` | 64 |
| `ailh-event-registry` | 64 |
| `ailh-definition-registry` | 61 |
| `ailh-management` | 62 |
| `ailh-builtins` | 59 |
| `ailh-skills` | 58 |
| `ailh-llm-providers` | 56 |
| `ailh-protocols` | 47 |
| `ailh-json` | 39 |
| `ailh-product-adapter` | 38 |
| `ailh-ir` | 32 |
| `ailh-agent-codec` | 25 |
| `ailh-application` | 23 |
| `ailh-context-bridge` | 9 |

The largest export surfaces are the primary refactoring targets:
`ailh-orchestration` (to split into orchestration/workflow/skills and reduce its
facade), `ailh-llm` (to keep gateway/providers behind protocols), and
`ailh-kernel` (to keep only the small public kernel API). Export counts should
be reviewed at every extraction task; this table is the comparison baseline,
not a requirement to preserve every current export. R4-01 removed two duplicate
`:export` entries in `src/orchestration/package.lisp` without changing the
external symbol set (675/5607 to 673/5605). R4-02 moved the product adapter
into `ailh-product-adapter` (35 exports), moved six model-tool builders
internal to it, and promoted 11 reviewed orchestration read accessors; R4-03
extracted the workflow domain into `ailh-workflow` (approved 102-symbol
facade) and removed its 105 symbols from orchestration; R4-04 extracted the
skills domain into `ailh-skills` (approved 56-symbol
facade) and removed its 62 symbols from orchestration; R4-05 split the large
orchestration modules by responsibility and made the final two excluded
internal helpers non-exported, reducing orchestration to its approved
474-export facade; R5-01 extracted observability into the standalone
`ailh-observability` system (`src/observability/`), preserving its existing 38
exports and adding provenance/cost records, hooks, conditions, and aggregation
(89 exports total); R5-02 moved the runtime composition root to `src/runtime/`
(`ailh-runtime`) and promoted `ailh-product-adapter` to its own ASDF system;
R5-03 moved management to `src/management/` (`ailh-management`) and added the
five-line health-validation helper; R5-04 split services/protocols into
standalone systems, moved product-adapter to `src/product-adapter/`, removed the
protocols -> control package edge, added two application-service helper
exports, and kept 38 packages, 208 edges, 5652 exports, and 371 source files
with 104718 production lines; R5-05 moved domain schema declarations to their
owning modules, added foundation config layers/safe reader helpers, delegated
duplicate profile/normalization helpers, added layer/key/source error
attribution readers, and removed the services -> config edge, giving 38
packages, 207 edges, 5680 exports, and 372 source files with 105100 production
lines; R5-06 adapted CLI and Emacs to public services/protocol clients only,
classified query/command control methods, split CLI reports/human commands,
added protocol JSON/event-envelope helpers and public service facades, and
removed the `ailh-cli` -> `ailh-control`/kernel/foundation/json/event-registry/
platform package edges, giving 38 packages, 204 edges, 5725 exports, and 378
source files with 105347 production lines. The current baseline is 474
orchestration exports, 102 workflow exports, 56 skills exports, 89 observability
exports, and 5725 total exports. R5-07 adds the offline application/control/
observability contract suite under `t/conformance/`; R6-01 splits persistence
recovery into `recovery.lisp`/`recovery-scan.lisp`/`recovery-handlers.lisp`
and the MCP client into `mcp-client.lisp`/`mcp-client-handlers.lisp`/
`mcp-client-transport.lisp`/`mcp-client-requests.lisp` without adding package
edges or exports, giving 38 packages, 204 edges, 5725 exports, 383 source files
with 105352 production lines; R6-02 splits remote execution into
`remote.lisp`/`remote-message.lisp`/`remote-channel.lisp`/`remote-backend.lisp`
and orchestration tasks/coordinator into
`task.lisp`/`task-result.lisp`/`task-record.lisp`,
`task-store.lisp`/`task-store-actions.lisp`, and
`coordinator.lisp`/`coordinator-selection.lisp`/`coordinator-dispatch.lisp`
without changing package edges or exports, giving 38 packages, 204 edges, 5725
exports, 391 source files with 105373 production lines; R6-03 splits foundation
config schema into `schema.lisp`/`schema-normalizers.lisp`/
`schema-validation.lisp` and the application service into
`application.lisp`/`application-profile.lisp`/`application-control.lisp`/
`application-diagnostics.lisp`/`application-management.lisp`/
`application-orchestration.lisp`/`application-recovery.lisp` without adding
package edges or exports, giving 38 packages, 204 edges, 5725 exports, 399
source files with 105390 production lines; R6-04 adds the new-module template
under `templates/new-module/` and compliance tests for layer, package, and
documentation boundaries without changing production source, package edges, or
exports; R6-05 maps future M36–M40 RFC domains to owner modules, protocols, and
dependencies in [Future RFC Module Map](future-module-map.md) with no feature
code or production metric change; R6-06 extracts the advanced execution adapter
port into `ailh-execution-core` (`advanced.lisp`, 24 exports) and its concrete
methods into `ailh-execution-adapters` (`advanced-protocol.lisp`), moves shared
HTTP secret redaction into `ailh-transport` (`http.lisp`, 2 exports), and
removes both temporary dependency exceptions. R6-06 baseline: 38 packages, 202
edges, 0 cycles, 5751 exports, 401 source files, and 105593 production lines. The post-R6 compatibility cleanup (ADR-0138) removes the `ailh-attachments`
package and `src/content/compat/`, the package-level compatibility re-exports
in `ailh-tools`/`ailh-context`/`ailh-agent`/`ailh-llm-providers`/
`ailh-protocols`/`ailh-cli`/`ailh-session`, the M5 `session-store` facade and
snapshot capability generics, and the CLI attachment compatibility helpers
(renamed to service-owned attachment APIs). Callers now import canonical owner
packages directly, producing the final baseline: 37 packages, 211 edges, 0
cycles, 5392 exports, 399 source files, and 104943 production lines. The
configuration-ownership cleanup (ADR-0139) deletes the kernel `layered-config`
implementation and its old condition classes while adding the minimal kernel
configuration protocol (`config-protocol.lisp`): kernel exports drop from 392
to 365 and production source drops to 104631 lines across 399 files, with 5365
total exports, 37 packages, 211 edges, and 0 cycles; residual waivers: none.
The ASDF granularity split (ADR-0140) makes `ailh-platform`, `ailh-llm-providers`,
`ailh-agent-protocol`, `ailh-agent-codec`, `ailh-context`, and
`ailh-context-bridge` standalone systems with exact package-derived direct
dependencies (31 production module systems, 35 canonical ASDF systems
including entry/umbrella/example/tests) and adds the system-vs-package
boundary tests; package graph, exports, and production source metrics were
unchanged by that split (37 packages, 211 edges, 0 cycles, 5365 exports, 399
source files, 104631 production lines). The service-owned facade cleanup
(ADR-0141) replaces the 12 lower-layer re-exports in `ailh-services` with 12
service-owned APIs, removes the two duplicate service export entries, and adds
`src/services/conditions.lisp`, producing a baseline of 37 packages,
211 edges, 0 cycles, 5363 export entries, 400 production source files, and
104794 production lines (the services package external symbol count remains
183; the reported total drops by two because duplicate `:export` entries are
removed). The dependency and package hygiene cleanup (ADR-0142) prunes stale
unused imports, removes duplicate imports/exports, flattens the control host
service files into `src/control/host-*.lisp` so every production source
directory has a `package.lisp` boundary, routes control orchestration through
`ailh-product-adapter`, and removes three unused whole-package edges
(`ailh-control -> ailh-orchestration`,
`ailh-agent-lifecycle -> ailh-agent-protocol`, and
`ailh-builtins -> ailh-telemetry`), producing the current baseline: 37
packages, 208 edges, 0 cycles, 5362 export entries, 400 production source
files, and 103930 production lines. The canonical imports add package edges
even though a package and its compatibility re-exports are removed. The XDG
Base Directory compliance change (ADR-0144) adds dependency-free platform
resolution in `src/kernel/platform/xdg.lisp` (nine `ailh-platform` exports)
and routes the default plugin/skills/workflows directories through it, adding
the `ailh-management -> ailh-platform` package edge and producing 37 packages,
209 edges, 0 cycles, 5371 export entries, 401 production source files, and
104046 production lines. The opt-in default profile discovery change
(ADR-0145) adds `ailh-management:default-profile-path` (one export) and
discovery helpers in `src/services/application-profile.lisp`, producing 37
packages, 209 edges, 0 cycles, 5372 export entries, 401 production source files,
and 104079 production lines. The version/commit metadata change (ADR-0146)
replaces milestone release symbols with commit metadata without changing export
counts or package edges, producing 37 packages, 209 edges, 0 cycles, 5372
export entries, 401 production source files, and 104091 production lines. The
XDG/legacy user-directory compatibility change (ADR-0148) adds six
`ailh-platform` exports (`user-config-directory`, `user-config-directories`,
`user-data-directory`, `user-data-directories`, `user-state-directory`,
`user-cache-directory`) and two `ailh-management` exports
(`default-profile-paths`, `default-plugin-directories`) without changing
package edges, producing 37 packages, 209 edges, 0 cycles, 5380 export entries,
401 production source files, and 104221 production lines. The state/cache
user-directory defaults change (ADR-0149) wires those directories into runtime
session/attachment/artifact defaults without changing exports or package edges,
producing 37 packages, 209 edges, 0 cycles, 5380 export entries, 401 production
source files, and 104277 production lines. The provider model listing CLI
change (ADR-0150) adds one `ailh-llm` export (`provider-list-models`) without
changing package edges, producing the current baseline: 37 packages, 209
edges, 0 cycles, 5381 export entries, 401 production source files, and 104588
production lines. The agent-lifecycle source grouping change (ADR-0151) moves
`src/agent-lifecycle/` to `src/agent/lifecycle/` without changing systems,
packages, edges, exports, source counts, or line counts. The execution-core
source grouping change (ADR-0152) moves `src/execution/execution-core/` to
`src/execution/core/` with the same compatibility and metric guarantees. The
execution-core system rename (ADR-0153) aligns the ASDF system name
`ailh-execution-core` with its package and source directory without changing
package edges, exports, source counts, or line counts. The reviewed mapping and
approved split budgets are in the
[Orchestration Export Split Plan](orchestration-split-plan.md).

### Reviewed export budgets (ADR-0142)

`t/architecture/system-boundary-tests.lisp`
(`kernel-and-services-export-budgets`) freezes the two largest cross-layer
public surfaces at their reviewed ceilings and rejects duplicate exports,
external-symbol drift, or foreign re-exports:

| Package | Current exports | Reviewed ceiling |
| --- | ---: | ---: |
| `ailh-kernel` | 421 | 421 |
| `ailh-services` | 190 | 190 |

The ceilings are upper bounds: a later reduction is allowed, while any new
export requires an explicit budget review and architecture-test update.

## 4. Large-file hotspots

Top 15 production Lisp files by line count (refreshed at AP4-06):

| File | Lines |
| --- | ---: |
| `src/boot/core-catalog.lisp` | 976 |
| `src/kernel/kernel.lisp` | 937 |
| `src/runtime/runtime-report.lisp` | 934 |
| `src/llm/providers/openai-compatible.lisp` | 926 |
| `src/integrations/mcp-manager.lisp` | 879 |
| `src/agent/loop-steps.lisp` | 872 |
| `src/llm/providers/deepseek.lisp` | 851 |
| `src/boot/bootstrap.lisp` | 848 |
| `src/integrations/lsp-manager.lisp` | 848 |
| `src/agent/event.lisp` | 846 |
| `src/builtins/web.lisp` | 828 |
| `src/security/capability.lisp` | 811 |
| `src/llm/providers/provider-base.lisp` | 805 |
| `src/agent/context/plugin.lisp` | 801 |
| `src/cli/interactive.lisp` | 795 |

The compliance limit is 1000 lines per source file and 600 lines per
`package.lisp`. R4-05 split the former orchestration hotspots
(`coordination-strategy.lisp`, `result-aggregation.lisp`, `group.lisp`,
`task.lisp`, `blackboard.lisp`, `coordination-strategies.lisp`, `selection.lisp`,
and `subagent-runtime.lisp`) into responsibility modules; every orchestration
source file is now at most 600 lines, and the R4-05 architecture test enforces
that split bound. R6-01 split persistence recovery (`recovery.lisp` 990->328,
`recovery-scan.lisp` 410, `recovery-handlers.lisp` 256) and MCP client
(`mcp-client.lisp` 962->235, `mcp-client-handlers.lisp` 426,
`mcp-client-transport.lisp` 232, `mcp-client-requests.lisp` 70), removing both
former hotspots. R6-02 split remote execution (`remote.lisp` 997->257,
`remote-message.lisp` 250, `remote-channel.lisp` 110, `remote-backend.lisp` 392)
and orchestration task/coordinator files (`task.lisp` 407->179,
`task-result.lisp` 100, `task-record.lisp` 134, `task-store.lisp` 313->220,
`task-store-actions.lisp` 96, `coordinator.lisp` 521->210,
`coordinator-selection.lisp` 90, `coordinator-dispatch.lisp` 227), removing the
remote hotspot. R6-03 split config schema (`schema.lisp` 974->484,
`schema-normalizers.lisp` 117, `schema-validation.lisp` 375) and the
application service (`application.lisp` 889->111, `application-profile.lisp`
132, `application-control.lisp` 245, `application-diagnostics.lisp` 190,
`application-management.lisp` 120, `application-orchestration.lisp` 73,
`application-recovery.lisp` 36), removing both former hotspots. R6-06 adds the
execution-core advanced adapter port (`advanced.lisp`, 84 lines) and adapter
method file (`advanced-protocol.lisp`, 109 lines), and moves shared HTTP secret
redaction into `src/foundation/transport/http.lisp` (713 lines, now a top-15
hotspot); `execution.lisp` remains at 740 lines. The remaining hotspots were
scheduled for responsibility-based splits in R2–R6; they must not grow further,
and files at the limit should be split before adding new responsibilities.

## 5. Forbidden-edge baseline

The package dependency graph has **39 packages, 217 edges, and 0 cycles**. R0-03
forbidden-dependency rules have **0 unlisted violations** and **0 temporary
exceptions** after the R6-06 closeout and ADR-0138 compatibility cleanup:

- `ailh-builtins` consumes the `ailh-execution-core` advanced execution adapter
  port instead of importing concrete `ailh-execution-adapters` symbols;
- `ailh-integrations` consumes shared HTTP transport and redaction primitives
  from `ailh-transport` instead of `ailh-llm-providers`;
- the compatibility cleanup leaves only direct canonical package imports, with
  no alias package or package-level re-export masks.

The complete edge list and closeout rationale are in
[Package Dependency Graph](package-dependencies.md). The architecture tests
fail on new package cycles, unlisted forbidden edges, stale exceptions, or a new
production package without a target-layer classification. The system-vs-package
test (`t/architecture/system-boundary-tests.lisp`) additionally fails on ASDF
system cycles, package ownership drift, or any module `.asd` direct dependency
that differs from its package dependency set. Residual architecture waivers:
none.

## 6. Refactoring freeze rule (R0–R6)

During the R0–R6 refactoring series:

- Do not add new domain logic to the current monolith directories
  `src/control/`, `src/orchestration/`, or `src/session/`; migration tasks may
  move existing code out of them.
- Put new code in the target module or protocol module first, following the
  [module ownership and dependency boundaries](architecture.md#module-ownership-and-dependency-boundaries)
  and [ADR-0101](architecture-decisions.md#adr-0101-establish-target-module-ownership-and-dependency-direction-for-the-refactoring).
- No temporary dependency exceptions remain after R6-06; a new dependency or
  feature must not reintroduce an old monolith or concrete-adapter boundary.
- Update the relevant docs, contract inventory, and architecture
  tests in the same change. Rerun `./scripts/architecture-metrics.sh` after a
  migration task and record intentional baseline changes in the roadmap/task
  report.

The rule and its milestone gates are also recorded in the
[Refactoring Roadmap](refactoring-roadmap.md) and
[Developer Guide](developer-guide.md).

## 7. All-Plugin Architecture baseline (AP0-03)

AP0-03 adds a reproducible All-Plugin boundary guard:

```sh
./scripts/check-all-plugin-boundaries.sh
```

The guard scans production `src/**/package.lisp`, example plugin
`examples/plugins/**/package.lisp`, and `examples/plugins/**/plugin.sexp`. It
fails when:

- a production package is missing a role classification;
- a protocol package imports a non-protocol package;
- a capability/provider package imports a host/application package or a
  concrete provider package it must not depend on;
- a host/application package imports a plugin package;
- a plugin package imports a host/application or concrete capability/provider
  package, or another plugin package;
- the production/example package graph or plugin-manifest dependency graph
  contains a cycle;
- the service contract inventory (`docs/service-contracts.sexp`) has invalid or
  duplicate contract fields, unknown systems/dependencies, service dependency
  cycles, missing consumer-interface edges, implementation-system edges, or
  non-host composition systems (AP3-01).

Latest baseline (refreshed at AP6-06; originally captured at AP0-03):

| Metric | Baseline |
| --- | --- |
| Production packages | 39 |
| Production package edges | 217 |
| Production package cycles | 0 |
| Protocol packages | 10 |
| Host/application packages | 9 |
| Core capability packages | 18 |
| Protocol/provider packages | 2 |
| Plugin packages | 1 |
| Plugin manifests | 1 |
| Plugin package cycles | 0 |
| Plugin manifest cycles | 0 |
| Forbidden boundary violations | 0 |
| Service contracts | 55 (55 active, 0 reserved, 0 planned) |
| Service contract dependency cycles | 0 |
| Service contract boundary violations | 0 |
| Total exported symbols | 5918 |
| Production Lisp source files | 453 |
| Production Lisp source lines | 126319 |

AP1-01 adds six kernel service-injection reader exports (`plugin`/`plugin-info`/
`plugin-descriptor` required and optional declarations) and the
`src/kernel/service-injection.lisp` normalization helpers. AP1-02 adds eight
kernel exports (`lifecycle-event-data`, `plugin-service-conflict` with readers,
and `plugin-service-cycle` with readers) plus service availability observers and
activation reconciliation in the kernel. AP1-03 adds seven kernel exports
(`plugin-info` waiting/degraded/provider readers and `plugin-service-rebind-error`
with readers) plus `src/kernel/service-diagnostics.lisp`. AP1-04 adds fourteen
kernel exports for hierarchical context/scope APIs, scoped service overlays, and
`context-disposed` with readers; package/edge/role and boundary-violation
baseline counts remain unchanged (37 packages, 209 edges, 0 cycles,
0 violations). AP1-05 adds five kernel exports (`plugin-contribution-validation-error`
and `invalid-plugin-contribution` with readers), `src/kernel/plugin-helpers.lisp`,
and namespace validation methods in the tool/prompt/provider/skill modules:
37 packages, 209 edges, 0 cycles, 5432 exports, 410 production source files,
and 109339 production lines; package edges and boundary violations are
unchanged. AP1-06 adds three kernel snapshot reader exports
(`kernel-snapshot-plugin-states`, `kernel-snapshot-service-graph`,
`kernel-snapshot-scoped-contributions`) and three control inspection exports
(`kernel-plugin-states-data`, `kernel-service-graph-data`,
`kernel-scoped-contributions-data`) plus the service graph/health/diagnostics
implementation: 37 packages, 209 edges, 0 cycles, 5438 exports, 410 production
source files, and 109874 production lines; package edges and boundary
violations are unchanged. AP2-01 introduces the capability-free `ailh-boot`
system/package (`src/boot/{package,conditions,profile,bootstrap}.lisp`, 53
exports), adds the `ailh-boot -> ailh-config/kernel/platform` and
`ailh-services -> ailh-boot` package edges, and adds two `ailh-services`
bootstrap-host exports: 38 packages, 213 edges, 0 cycles, 5494 exports, 414
production source files, and 110681 production lines; boundary violations
remain 0. AP2-02 adds three kernel source-type exports
(`+plugin-source-type-built-in+`, `+plugin-source-type-external+`,
`plugin-descriptor-source-type`) and ten `ailh-runtime` built-in core
capability plugin factories, adds `src/boot/core-catalog.lisp`/the
`ailh-management -> ailh-boot` package edge, and adds built-in core catalog
diagnostics to management/services: 38 packages, 214 edges, 0 cycles, 5530
exports, 415 production source files, and 111638 production lines; boundary
violations remain 0. AP2-03 adds `src/boot/plugin-tree.lisp` with layered
profile plugin-row/bundle composition and effective plugin-tree APIs plus
`bootstrap-activate-plugin-tree` (`ailh-boot` exports grow from 76 to 91;
`ailh-management` grows from 59 to 61 with profile-tree readers) and additive
profile dump/schema integration in management/services: 38 packages, 214 edges,
0 cycles, 5547 exports, 416 production source files, and 112400 production
lines; boundary violations remain 0.

AP2-04 adds host service registration/resolution/mode-service APIs to
`ailh-boot` (exports grow from 91 to 104 across `bootstrap.lisp`,
`conditions.lisp`, and `package.lisp`), adds `src/services/host-composition.lisp`
and four `ailh-services` host-composition APIs (exports grow from 186 to 190,
reviewed ceiling updated to 190), and routes host modes through host service
resolution with owned-host shutdown cleanup: 38 packages, 214 edges, 0 cycles,
5564 exports, 417 production source files, and 112865 production lines;
boundary violations remain 0.

AP2-05 adds protected-service registry/enforcement APIs and plugin permissions
metadata to `ailh-kernel` (exports grow from 411 to 420; reviewed ceiling
updated to 420), adds `src/boot/service-protection.lisp` plus protected-service
contract/trust/diagnostic APIs to `ailh-boot` (exports grow from 104 to 121),
and adds additive management profile `:trusted-plugins` schema and plugin
diagnostics without changing `ailh-services` exports (190): 38 packages, 214
edges, 0 cycles, 5590 exports, 419 production source files, and 113445
production lines; boundary violations remain 0.

AP2-06 extracts the bootstrap host class to `src/boot/host.lisp` and adds
`src/boot/diagnostics.lisp` with fail-fast diagnostic codes/reports,
condition readers, and bootstrap host health/doctor/config-dump integration
(`ailh-boot` exports grow from 121 to 137; kernel/services budgets remain
420/190): 38 packages, 214 edges, 0 cycles, 5606 exports, 421 production
source files, and 114338 production lines; boundary violations remain 0.

AP3-01 adds the canonical machine-readable service contract inventory
(`docs/service-contracts.sexp`, 28 contracts) and extends the All-Plugin
boundary guard to validate contract ownership, service dependency cycles,
consumer-interface edges, implementation-system boundaries, and host
composition exceptions, with cross-check tests in
`t/architecture/service-contract-tests.lisp`. No production source, packages,
exports, or package edges change: 38 packages, 214 edges, 0 cycles, 5606
exports, 421 production source files, and 114338 production lines remain;
boundary and service-contract violations remain 0.

AP3-02 adds the pilot core plugin implementations (`src/observability/plugin.lisp`,
`src/skills/plugin.lisp`, `src/llm/plugin.lisp`,
`src/llm/providers/plugin.lisp`), the runtime capability bridge context hook,
core catalog descriptors/bundles, and cross-domain tests. Production package
graph remains 38 packages, 214 edges, 0 cycles; exports grow to 5636 across 425
production source files and 115417 production lines (`ailh-observability` 89 to
105, `ailh-llm` 421 to 428, `ailh-llm-providers` 49 to 56; `ailh-skills`
remains 56), service contracts remain 28 with 18 active, 8 reserved, and 2
planned, and boundary/service-contract violations remain 0.

AP3-03 adds scoped agent contribution resolution in
`src/runtime/agent-scope.lisp`, runtime/agent `:scope` support, and
`t/plugins/contribution-e2e-tests.lisp`. No production packages, package edges,
or exports change: 38 packages, 214 edges, 0 cycles, 5636 exports, 426
production source files, and 115679 production lines; service contracts remain
28 with 18 active, 8 reserved, and 2 planned; boundary and service-contract
violations remain 0.

AP3-04 adds `t/plugins/replacement-rollback-tests.lisp` covering profile-patch
replacement/disable/re-enable and dynamic replacement/rollback for the pilot
provider, skills, and observability plugins. No production packages, package
edges, or exports change: 38 packages, 214 edges, 0 cycles, 5636 exports, 426
production source files, and 115679 production lines remain; service contracts
remain 28 with 18 active, 8 reserved, and 2 planned; boundary and
service-contract violations remain 0.

AP4-01 adds `src/content/plugin.lisp`, `src/session/plugin.lisp`, and
`src/persistence/plugin.lisp` plus `t/plugins/storage-core-plugin-tests.lisp`
(suite `:ailh-storage-plugins`). Content/store, attachment/store, session, and
persistence services are now published by domain core plugins resolving
replaceable memory/file backend provider services; `:core-base` expands to
sixteen rows, a `:core-storage` bundle is added, and protected contracts add
`:session-backend-provider` and `:persistence-backend-provider` (thirteen
protected contracts). The production graph remains 38 packages, 214 edges, 0
cycles; exports grow to 5683 across 429 production source files and 117083
production lines (`ailh-persistence` 382 to 390, `ailh-session` 144 to 167,
`ailh-content` 114 to 130). Service contracts grow to 32 with 25 active, 5
reserved, and 2 planned; boundary and service-contract violations remain 0.
The file persistence provider uses file-backed state/checkpoint/definition/
outbox/inbox/idempotency/reconciliation stores while its event store remains
memory-backed; runtime/host direct storage construction remained a compatibility fallback at AP4-01 delivery; AP5-01 later routed production profile boot through plugin services and left reviewed fallbacks under the AP6-05 allowlist.

AP4-02 adds `src/security/plugin.lisp`, `src/execution/core/plugin.lisp`,
`src/execution/adapters/plugin.lisp`, and
`t/plugins/security-execution-plugin-tests.lisp` (suite
`:ailh-security-execution-plugins`). The security manager, policy, approval,
capability-token, audit, execution usage ledger, execution service, advanced
execution, and five execution backend providers are now built-in protected
core plugins; protected contracts grow to 23 and service contracts to 42
(40 active, 0 reserved, 2 planned). The production graph grows by one package
edge (38 packages, 215 edges, 0 cycles, execution-adapters now imports the
kernel plugin API) with exports 5725 across 432 production source files and
118533 production lines (`ailh-security` 159 to 175, `ailh-execution-core` 365
to 372, `ailh-execution-adapters` 130 to 149). `:core-base` expands to 22 rows
and the built-in catalog to 30 descriptors; boundary and service-contract
violations remain 0. Fail-closed policy, approval, capability, audit,
execution-ledger, and backend-provider behavior is covered by the new suite;
direct runtime/host construction of security, execution, and backend services remained a compatibility fallback at AP4-02 delivery; AP5-01 later routed production boot through plugin services and left reviewed fallbacks under the AP6-05 allowlist.

AP4-03 adds `src/agent/context/plugin.lisp`,
`src/agent/context-bridge/plugin.lisp`, and
`t/plugins/context-core-plugin-tests.lisp` (suite `:ailh-context-plugins`).
Prompt registry, workspace instructions, context budgets, compaction/spill
policies, context artifacts, and the context controller are now built-in core
plugins; `:core-base` expands to 27 rows, `:core-context` to 10 rows, and the
catalog to 35 descriptors; service contracts grow to 47 (46 active, 0 reserved,
1 planned) with `:context-controller` activated and protected contracts remain
23. The production graph grows by one package edge (38 packages, 216 edges, 0
cycles, `ailh-context-bridge` now imports the kernel plugin API) with exports
5758 across 434 production source files and 119768 production lines
(`ailh-context` 125 to 155, `ailh-context-bridge` 6 to 9). Boundary and
service-contract violations remain 0. Prompt scope apply/unwind, runtime
context service preference with compatibility fallback, effective prompt
diagnostics, plugin lifecycle cleanup, and clean shutdown are covered by the
new suite; runtime direct construction of workspace/budget/policy objects remained a compatibility fallback at AP4-03 delivery; AP5-01 later routed production boot through plugin services and left reviewed fallbacks under the AP6-05 allowlist.

AP4-04 adds `src/tools/plugin.lisp`, `src/builtins/plugin.lisp`, and
`src/integrations/plugin.lisp`. Tool registry/guarded executor, built-in tool
bundle, and MCP/LSP manager capabilities are now built-in core plugins;
`:core-base` remains 27 rows, `:core-tools` expands to 11 rows, the opt-in
`:core-integrations` bundle adds 2 rows, and the catalog grows to 38
descriptors. Service contracts grow to 50 (49 active, 0 reserved, 1 planned)
with `:builtin-tools`, `:mcp-manager`, and `:lsp-manager` active and protected
contracts remaining 23. The production graph remains 38 packages and 216 edges
with 5794 exports across 437 production source files and 121257 production
lines (`ailh-tools` 218 to 227, `ailh-integrations` 175 to 187,
`ailh-builtins` 44 to 59). Boundary and service-contract violations remain 0.
Scoped tool contribution apply/unwind, guarded executor approval/sandbox
configuration, built-in plugin disable/runtime bundle gating, MCP filtering and
failed-server isolation, LSP tool guards, runtime manager reuse, and clean
shutdown are covered by `t/plugins/tools-integration-plugin-tests.lisp` (suite
`:ailh-tools-integration-plugins`); runtime direct tool/built-in/MCP/LSP construction and reload remained compatibility fallbacks at AP4-04 delivery; AP5-01 later routed production boot through plugin services and left reviewed fallbacks under the AP6-05 allowlist.

AP4-05 adds `src/agent/plugin.lisp`, `src/agent/lifecycle/plugin.lisp`, and
`t/plugins/agent-core-plugin-tests.lisp` (suite `:ailh-agent-plugins`). Agent
loop, registry, and manager/lifecycle services are now built-in core plugins:
`:core/agent-loop` publishes `:agent-loop` with stable `agent-runtime-run`
delegation, `:core/agent-registry` publishes `:agent-registry`, and
`:core/agent-manager` publishes `:agent-manager` with injected registry/loop/
model-gateway and optional persistence covering lifecycle runs, pause/resume,
checkpoints, and recovery while `ailh-agent-protocol` remains unchanged.
`:core-base` expands to 29 rows and the catalog grows to 40 descriptors; service
contracts grow to 52 (51 active, 0 reserved, 1 planned) with protected contracts
remaining 23. The production graph remains 38 packages and 216 edges with 5816
exports across 439 production source files and 121945 production lines
(`ailh-agent` 266 to 277, `ailh-agent-lifecycle` 158 to 169). Boundary and
service-contract violations remain 0. Stable protocol delegation, alternate
loop mount with a protocol-only runtime, service/context/runtime bridge
publication, managed lifecycle/pause/resume/checkpoint/recovery,
disabled-manager fallback, and clean shutdown are covered by the new suite;
concrete `make-agent`/`run-agent` and direct manager/registry fallbacks remained compatibility paths at AP4-05 delivery; AP5-01 later routed production boot through plugin services and left reviewed fallbacks under the AP6-05 allowlist.

AP4-06 adds `src/workflow/plugin.lisp`, `src/orchestration/plugin.lisp`,
`src/product-adapter/plugin.lisp`, and `t/plugins/orchestration-core-plugin-tests.lisp`
(suite `:ailh-orchestration-plugins`). Skills, workflow registry,
orchestration scheduler, managed subagent manager, and orchestration runtime
services are now built-in core plugins (`:core/skills` also installs the
`:ailh-skills/catalog` context binding; `:core/workflow` publishes
`:workflow-registry` from safely loaded workflow directories;
`:core/orchestration-scheduler` publishes `:orchestration-scheduler`;
`:core/subagent-manager` publishes `:subagent-manager` with optional session
backend reuse; `:core/orchestration` publishes `:orchestration-runtime` and
contributes missing orchestration product tools with owned-entry cleanup).
Runtime assembly prefers plugin skill catalog/workflow registry/subagent
manager/orchestration runtime services and keeps compatibility fallback when
the orchestration plugin is disabled. The catalog grows to 44 descriptors, adds
the opt-in `:core-orchestration` bundle (10 rows), and service contracts become
55 (55 active, 0 reserved, 0 planned) with 23 protected contracts unchanged.
The production graph remains 38 packages and 216 edges with 5833 exports across
442 production source files and 123082 production lines
(`ailh-orchestration` 474 to 482, `ailh-workflow` 102 to 106, `ailh-skills` 56
to 58, `ailh-product-adapter` 35 to 38). Boundary and service-contract
violations remain 0. Durable workflow/task/orchestration events, projections,
and M15/M23/M35 behavior are preserved; optional orchestration plugin disable,
runtime fallback, service stop/restart, and clean shutdown are covered by the
new suite.

AP4-07 adds `src/runtime/agent-preset.lisp` and
`t/plugins/agent-scope-isolation-tests.lisp` (suite
`:ailh-agent-scope-isolation`). Runtime agents always receive owned child
scopes/contexts with preset-driven scoped tool/prompt/skill/provider
contributions; `dispose-agent`, `runtime-close`, and control-host unregister
release owned resources while preserving history. Lifecycle instances own child
scopes/contexts and gain `dispose-agent-instance`. The graph remains 38
packages, 216 edges, and 0 cycles with 5860 exports across 443 production
source files and 123720 production lines (`ailh-agent` 277 to 282,
`ailh-agent-lifecycle` 169 to 172, `ailh-runtime` 154 to 173); service
contracts remain 55 (55 active, 0 reserved, 0 planned) with 23 protected
contracts and 0 boundary/service-contract violations.

AP5-01 keeps `ailh-runtime` as a host assembly coordinator and moves production
profile composition onto the bootstrap host/plugin tree. `load-headless-profile`
translates runtime configuration into core plugin rows, activates and starts
the effective tree before creating the runtime, and passes the kernel service
registry to `make-runtime`; `make-runtime` resolves plugin services through
contracts with the runtime capability registry retained only as a compatibility
bridge/fallback. Explicit plugin trees, legacy direct `make-runtime` callers,
and compatibility plugin bridges remain supported. Boot/tree adoption adds one
`ailh-boot` export (`137` to `138`) and runtime host helpers add four
`ailh-runtime` exports (`173` to `177`). The graph remains 38 packages, 216
edges, and 0 cycles with 5865 exports across 443 production source files and
124253 production lines; service contracts remain 55 (55 active, 0 reserved, 0
planned) with 23 protected contracts and 0 boundary/service-contract
violations.

AP5-02 splits concrete capability/provider adapter responsibilities out of
`ailh-services` into the new host/application `ailh-application` package
(`src/application/`: providers, sessions, attachments, orchestration, recovery).
`ailh-services` remains the 190-export host-facing facade and keeps service
conditions/error translation, but drops all direct imports/edges to
content/context/llm/llm-providers/observability/orchestration/persistence/
product-adapter/session; `ailh-application` owns those nine adapter edges and
raises internal `application-error` conditions translated at the service
boundary. The graph grows to 39 packages and 217 edges (0 cycles) with 5888
exports across 450 production source files and 124452 production lines;
service contracts remain 55 (55 active, 0 reserved, 0 planned) with 23
protected contracts and 0 boundary/service-contract violations. New focused
tests cover host control-host-factory resolution, adapter session/recovery/
attachment error compatibility, and the adapter split architecture guard.

AP5-03 routes control/ACP/SDK and Emacs bridge entrypoints through bootstrap
hosts and publishes bootstrap inspect/diagnostics. `make-application-service`
and `ensure-application-service` accept `:bootstrap-host` directly, protocol
adapters/servers accept `:bootstrap-host` and `protocol-install-bootstrap-host`/
`protocol-clear-bootstrap-host` install the default Emacs/SLY bridge; services
host composition injects an environment provider into `control-host`, exposing
plugin tree, service providers, waiting reasons, effective config, and health
through additive `:inspect/*` query methods and diagnostics fields. CLI adds
`inspect` targets and prints the adopted effective plugin tree (sanitized) in
`--dump-config`. The graph remains 39 packages, 217 edges, and 0 cycles with
5895 exports (`ailh-control` 224 to 229, `ailh-protocols` 45 to 47) across 450
production source files and 124782 production lines; service contracts remain
55 (55 active, 0 reserved, 0 planned) with 23 protected contracts and 0
boundary/service-contract violations. Focused tests cover bootstrap-host
service resolution, inspect/diagnostics fields, effective-tree dump, CLI
run/chat/serve mode routing, protocol entrypoints/default bridge, and the
entrypoint architecture guard.

AP5-04 adds compatibility deprecation diagnostics and a documented migration
policy for legacy profile fields, plugin directories, and
`runtime-capability-plugin`. `ailh-boot` gains
`src/boot/deprecation.lisp` with stable warning codes, per-field migration
guidance, `bootstrap-deprecation-policy` (migration window through AP6-06 and
removal conditions), profile/host deprecation accessors, and bootstrap
diagnostics `:warnings`/`:deprecations`/`:warning-summary`/
`:deprecation-policy` fields while leaving `:ok`, fatal issues, fail-fast, and
existing keys unchanged. Profile/management dumps include `:deprecations`;
health, plugin doctor, CLI `diagnostics summary`, and `--dump-config` surface
warnings; `runtime-capability-plugin` construction warns through
`runtime-capability-plugin-deprecated` and implements the new kernel
`plugin-deprecation-diagnostics` hook (kernel budget reviewed 420 to 421).
`ailh-boot` grows from 138 to 146 exports, `ailh-runtime` from 177 to 180
(condition + two readers), and `ailh-management` from 61 to 62
(`profile-composition-deprecations`); `ailh-services` remains 190. The graph
remains 39 packages, 217 edges, and 0 cycles with 5908 exports across 451
production source files and 125210 production lines; service contracts remain
55 (55 active, 0 reserved, 0 planned) with 23 protected contracts and 0
boundary/service-contract violations. Focused tests cover policy/removal
conditions, legacy profile/plugin-directory warnings, shipped-example
migration guidance, clean plugin-row profiles, CLI/dump/health diagnostics,
and runtime-capability-plugin host diagnostics.

AP5-05 migrates every shipped profile example (`profile.sexp.example`,
`plugin-tree.sexp.example`, `equity-research.sexp.example`,
`market-mcp.sexp.example`, `live-acceptance-deepseek.sexp.example`,
`live-acceptance-openai.sexp.example`) to `:plugin-bundles`/`:plugins` rows
with zero deprecation warnings and updates user/developer docs and the hello
plugin guide to the composition model. `:core/builtin-tools` row config gains
safe-plist `:web-config` coercion/exposure (runtime resolves it through
`runtime-web-config` for readiness/effective-config/fallback), provider rows
accept `:model-capabilities`, explicit-tree boot discovers external descriptors
from the default per-user plugin store plus profile `:plugin-directories`
through `bootstrap-discover-plugins` without legacy auto-loading, and the
market-MCP/live-acceptance helpers read both legacy and plugin-row provider/MCP
configuration. `ailh-boot` grows from 146 to 147 exports,
`ailh-builtins` from 59 to 60 (`builtin-tools-service-web-config`), and
`ailh-runtime` from 180 to 181 (`runtime-web-config`); `ailh-services` remains
190. The graph remains 39 packages, 217 edges, and 0 cycles with 5911 exports
across 451 production source files and 125327 production lines; service
contracts remain 55 (55 active, 0 reserved, 0 planned) with 23 protected
contracts and 0 boundary/service-contract violations. Focused tests cover the
migrated examples (zero deprecation warnings, composition and boot), row-based
web/provider/MCP behavior, explicit-tree default-store discovery, and script
helpers.

AP6-01 records effective plugin composition in session metadata and validates or
migrates it on replay/fork/export/import. `ailh-boot` adds
`src/boot/composition.lisp` (`bootstrap-host-plugin-composition`) and grows from
147 to 148 exports; `ailh-session` adds `src/session/composition.lisp` plus
schema/validation/migration/report APIs, replay report accessor, and conditions,
growing from 167 to 184 exports; `ailh-control` grows from 229 to 230 exports
(`control-host-plugin-composition`) and adds `:inspect/plugin-composition` plus
`:composition-incompatible` error mapping; `ailh-services` remains 190. Session
storage format version 1/2, event schemas, and service contracts are unchanged.
The graph remains 39 packages, 217 edges, and 0 cycles with 5930 exports across
453 production source files and 126056 production lines; service contracts
remain 55 (55 active, 0 reserved, 0 planned) with 23 protected contracts and 0
boundary/service-contract violations. Focused tests cover composition schema
validation, legacy migration, compatible/incompatible comparisons, import/fork/
export/replay behavior, control error mapping, real profile composition
inspection, and architecture guards.

AP6-02 adds lifecycle fault-injection coverage in
`t/kernel/lifecycle-fault-injection-tests.lisp` (suite `:ailh-lifecycle-faults`)
without changing packages, edges, exported symbols, or service contracts. Failed
plugin initialize/start restores the context snapshot; failed bulk stop and
startup rollback dispose plugin scopes best-effort after stop failure; failed
plugins record their cause and `kernel-health-check` reports `:failed` as
`:unhealthy` with `:error` and `:plugin-failed`, which management doctor/health
surfaces propagate even for a stopped kernel. The graph remains 39 packages,
217 edges, and 0 cycles with 5930 exports across 453 production source files and
126147 production lines; service contracts remain 55 (55 active, 0 reserved, 0
planned) with 23 protected contracts and 0 boundary/service-contract violations.

AP6-03 completes the security review/threat model in `docs/security-review.md`
and adds `t/plugins/security-review-tests.lisp` (suite `:ailh-security-review`).
Manifest parsing is bounded (1 MiB default file, 32 depth, 16384 nodes, 1 MiB
string/symbol length, cycle/shared-structure rejection); protected service
contracts are enforced on scope overlays and direct service-registry
registration via kernel ownership; and profile/composition/application-service/
host-control dump surfaces redact schema-marked secrets and literal MCP/LSP
header/environment values while runtime/effective accessors retain real values.
`ailh-boot` grows from 148 to 149 exports (`bootstrap-redact-profile-values`);
no package edges or service contracts change. The graph remains 39 packages,
217 edges, and 0 cycles with 5931 exports across 453 production source files
and 126371 production lines; service contracts remain 55 (55 active, 0
reserved, 0 planned) with 23 protected contracts and 0 boundary/service-
contract violations.

AP6-04 extends the deterministic benchmark with plugin-tree resolution, warmed
bootstrap-host startup, scoped service lookup, prompt assembly, and split
agent create/run workloads; committed reference output lives in
`docs/performance-baseline.sexp` with documentation in `docs/performance.md`.
Child service-registry overlays cache effective definitions with mutation
generations (invalidated across descendants on register/unregister/dispose;
detached overlays bypass cache), and prompt registry/snapshot building is
linear-time. `t/kernel/performance-caching-tests.lisp` (suite
`:ailh-performance-caching`) covers replacement/disposal/scope/detached cache
behavior. No packages, edges, exports, or service contracts change. The graph
remains 39 packages, 217 edges, and 0 cycles with 5931 exports across 453
production source files and 126420 production lines; service contracts remain
55 (55 active, 0 reserved, 0 planned) with 23 protected contracts and 0
boundary/service-contract violations.

AP6-06 removes dead transitional compatibility factories with no production
callers (ten `make-core-*` runtime exports, `make-builtins-core-plugin`,
`make-mcp-integration-core-plugin`, and `make-lsp-integration-core-plugin`),
updates RFC/roadmap/user/developer/release documentation and the complete
RFC-0001–RFC-0006 audit, and runs the final quality gate. No packages, edges,
or service contracts change. The graph becomes 39 packages, 217 edges, and 0
cycles with 5918 exports (`ailh-runtime` 181 to 171, `ailh-builtins` 60 to 59,
`ailh-integrations` 187 to 185; `ailh-boot` 149) across 453 production source
files and 126319 production lines; service contracts remain 55 (55 active, 0
reserved, 0 planned) with 23 protected contracts and 0 boundary/service-
contract violations.

AP6-05 consolidates architecture compliance in
`t/architecture/all-plugin-compliance-tests.lisp` (suite
`:ailh-all-plugin-compliance`): reviewed host/role allowlist equality and
default-deny fixtures, an AST-based direct-constructor allowlist (33
constructors, 111 canonical/plugin/compatibility sites), the built-in core
plugin contract-test matrix (44 descriptors/20 systems, 23 protected
contracts), and the core-bundle/shipped-profile/alternate-provider tree boot
matrix with start/health/shutdown cleanup assertions. The boundary guard also
prints the reviewed host allowlist and rejects duplicate role-allowlist entries.
No production source, packages, edges, exports, or service contracts change.
The graph remains 39 packages, 217 edges, and 0 cycles with 5931 exports across
453 production source files and 126420 production lines; service contracts
remain 55 (55 active, 0 reserved, 0 planned) with 23 protected contracts and 0
boundary/service-contract violations.

The guard uses the reviewed host/application allowlist (including
`ailh-control` and `ailh-product-adapter`); capability, protocol, and plugin
packages must not import these packages. The role map is updated together with
any intentional system split or target-role change. Direct construction sites
remain mapped in the
[All-Plugin System and Contract Inventory](all-plugin-system-inventory.md) and
enforced by the AP6-05 constructor allowlist;
AP0-03 records the boundary baseline and runtime guard, while construction-site
removal proceeds under AP3–AP5.

The guard is part of `t/architecture/all-plugin-boundary-tests.lisp` (including
seeded forbidden-import and cycle fixtures plus AP3-01 service-contract
implementation-edge/interface-edge/cycle fixtures),
`t/architecture/service-contract-tests.lisp`, and `./scripts/check.sh`. After a
migration task, rerun both `./scripts/check-all-plugin-boundaries.sh` and
`./scripts/architecture-metrics.sh` and record intentional baseline changes in
the roadmap/task report.
