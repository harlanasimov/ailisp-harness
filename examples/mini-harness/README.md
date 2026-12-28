# Mini Harness — Programmatic Host on `ailh-boot` and Core Plugins

`mini-harness` is a minimal custom harness that reuses the AILisp Harness core
capabilities without adopting the Harness product entry points (`ailh-cli`,
`ailh-control`, `ailh-protocols`, `ailh-services` profiles). It implements the
programmatic-host approach:

1. create a capability-free bootstrap host (`ailh-boot:make-bootstrap-host`);
2. load selected built-in core plugin bundles
   (`bootstrap-load-core-plugin-bundles`);
3. start the Kernel and plugin tree (`bootstrap-start`);
4. register and launch a custom host mode (`bootstrap-register-mode` /
   `bootstrap-launch-mode`);
5. resolve core services from the Kernel context and drive an agent through
   them (agent loop, model gateway, provider registry, tool registry, guarded
   tool executor, ...);
6. exercise real core services end to end: durable session persistence,
   context controller snapshot assembly, workflow registry registration, and a
   safe MCP server configuration;
7. demonstrate protected-service governance: an external plugin providing the
   protected `:approval-service` contract fails closed without
   `:governance (:trusted-plugins ...)` and activates after explicit trust.

The example registers one custom tool and one deterministic offline provider to
show how to extend the composed core capabilities without editing core plugin
code.

## Files

- `mini-harness.asd` — ASDF system `mini-harness`.
- `src/package.lisp` — package `mini-harness` and public exports.
- `src/conditions.lisp` — `mini-harness-error` structured condition.
- `src/harness.lisp` — `mini-harness` class, bootstrap host lifecycle
  (`make-mini-harness`, `start-mini-harness`, `shutdown-mini-harness`), service
  resolution, and `mini-harness-run-agent` through the resolved `:agent-loop`.
- `src/extensions.lisp` — `install-demo-tool` (IR tool definition + guarded
  executor handler + permission) and `install-offline-provider` (scripted
  `ailh-llm` fake provider in the core provider registry).
- `src/scenarios.lisp` — real core-service scenarios through resolved services:
  `mini-harness-session-demo` (durable session open/append/flush/query/
  project/export via `:session-persistence`), `mini-harness-context-demo`
  (per-run controller and snapshot via `:context-controller`),
  `mini-harness-workflow-demo` (`:workflow-registry`), and
  `mini-harness-mcp-config-demo` (register-only MCP server configuration in
  `:mcp-manager`; no external process runs).
- `src/governance.lisp` — protected-service governance demo: external
  descriptor with `:permissions (:approval)`, untrusted fail-closed attempt
  (`invalid-bootstrap-profile`), and trusted activation via profile
  `:governance (:trusted-plugins (:mini-harness/protected-demo))`.
- `src/main.lisp` — custom `:mini` host mode registration and `run-app`.
- `run.lisp` — runnable SBCL script.

## Run

From the repository root:

```sh
sbcl --noinform --non-interactive --load examples/mini-harness/run.lisp
```

Expected output:

```text
mini-harness started: 47 plugins
available core services: :AGENT-LOOP, :AGENT-MANAGER, :RUN-MANAGER, :MODEL-GATEWAY, :PROVIDER-REGISTRY, :TOOL-REGISTRY, :TOOL-EXECUTOR, :BUILTIN-TOOLS, :SESSION-PERSISTENCE, :CONTEXT-CONTROLLER, :SECURITY-MANAGER, :EXECUTION-SERVICE, :WORKSPACE-SERVICE, :SKILL-CATALOG, :WORKFLOW-REGISTRY, :ORCHESTRATION-RUNTIME, :MCP-MANAGER, :LSP-MANAGER
mode: :MINI
prompt: "hello mini harness"
agent stop: :COMPLETED
agent turns: 2
agent final: "Mini-harness final answer."
session persistence: backend=:MEMORY messages=2 events=4
context controller: snapshot-produced=T messages=1 model="mini-harness-model"
workflow registry: :MINI-HARNESS/DEMO
mcp config: server="mini-harness-demo" transport=:STDIO command="/bin/sh"
protected service governance:
  untrusted external plugin: FAIL-CLOSED (:COMPOSITION-VALIDATION, AILH-BOOT:INVALID-BOOTSTRAP-PROFILE)
  trusted-p: NIL, reason: Plugin row :PROTECTED-ROW: External plugin :MINI-HARNESS/PROTECTED-DEMO requires explicit profile :TRUSTED-PLUGINS authorization to provide or replace protected service :APPROVAL-SERVICE.
  trusted external plugin: AUTHORIZED (:ACTIVATED)
  protected service: :APPROVAL-SERVICE (MINI-HARNESS:MINI-HARNESS-APPROVAL-SERVICE)
host diagnostics ok: T
host state after shutdown: :SHUTDOWN
```

## How it works

1. **Bootstrap host.** `make-mini-harness` creates a bootstrap host and keeps
   its Kernel, Context, and bundle selection. No Harness product system is
   loaded by `run.lisp`; it only registers ASDF system definitions with
   `asdf:load-asd`.
2. **Core bundles.** `start-mini-harness` calls
   `bootstrap-load-core-plugin-bundles` with
   `+mini-harness-default-bundles+` (all built-in bundles: `:core-base`,
   `:core-context`, `:core-storage`, `:core-tools`, `:core-integrations`,
   `:core-execution`, `:core-model`, `:core-observability`, `:core-skills`,
   `:core-orchestration`, `:core-providers`), which loads 47 built-in
   descriptors and then `bootstrap-start` starts the Kernel plugin tree.
3. **Custom host mode.** `mini-harness-register-mode` registers the `:mini`
   launcher on the bootstrap host and `bootstrap-launch-mode` invokes it with
   arguments (`:prompt`), exercising bootstrap-host mode lifecycle and service
   binding without `ailh-cli`.
4. **Core services.** `mini-harness-service` resolves services from the Kernel
   context via `ailh-kernel:context-resolve-service`. The example verifies the
   presence of agent loop/manager/run-manager, model gateway, provider
   registry, tool registry/executor, builtin tools, session persistence,
   context controller, security manager, execution service, workspace service,
   skill catalog, workflow registry, orchestration runtime, MCP manager, and LSP
   manager.
5. **Extension without core changes.** `install-demo-tool` adds the
   `:mini-harness/echo` AILH-IR tool definition to the resolved tool registry,
   registers its handler and a low-risk permission in the resolved guarded tool
   executor, and `install-offline-provider` registers an `ailh-llm` fake
   provider in the resolved provider registry.
6. **Agent run.** `mini-harness-run-agent` resolves `:agent-loop`,
   `:tool-registry`, and `:tool-executor`, builds an agent with
   `agent-loop-build-runtime`, and runs it with `agent-loop-run`. The offline
   provider first requests a `:mini-harness/echo` tool call and then returns the
   final answer, so the run exercises the core agent loop, model gateway,
   provider registry, and guarded tool pipeline.
7. **Core-service scenarios.** `run-app` then exercises the composed services:
   it writes, flushes, queries, projects, and exports a durable session through
   `:session-persistence`; builds a per-run context controller with
   `context-controller-for-run` and assembles a context snapshot with
   `prepare-run-context`; registers and finds a workflow in
   `:workflow-registry`; and registers a safe MCP server configuration in
   `:mcp-manager` without starting an external process.
8. **Protected-service governance.** `mini-harness-protected-service-demo`
   creates an external descriptor for a plugin providing the protected
   `:approval-service` contract with `:permissions (:approval)`. Without
   `:governance (:trusted-plugins ...)`, composition validation fails closed
   (`invalid-bootstrap-profile`); with trusted governance, the plugin activates
   and publishes the protected service.
9. **Shutdown.** `shutdown-mini-harness` calls `bootstrap-shutdown`, stopping
   the plugin tree and Kernel.

## Customizing

- **Smaller harness.** Pass a subset of bundles:
  ```lisp
  (let ((harness (make-mini-harness
                  :bundles '(:core-base :core-tools :core-model))))
    (unwind-protect
         (progn
           (start-mini-harness harness)
           (install-demo-tool harness)
           (install-offline-provider harness)
           (mini-harness-run-agent harness "hello"))
      (shutdown-mini-harness harness)))
  ```
  Missing required services fail closed during plugin activation; use
  `bootstrap-host-diagnostics` and plugin health to inspect waiting/degraded
  plugins.
- **Different model provider.** Register your own `ailh-llm` provider in the
  resolved `:provider-registry` (or load a provider plugin and configure it);
  then call `mini-harness-run-agent` with the matching `:provider-id` and
  `:model`.
- **Custom tools.** Register additional `ailh-ir` tool definitions and guarded
  handlers/permissions in the resolved `:tool-registry` and `:tool-executor`, or
  contribute them through plugins.
- **Replace agent logic.** The `:agent-loop` service is replaceable through
  composition; alternatively resolve the `:agent-registry` and `:run-manager`
  services and build your own control loop around them.
- **Profile/control protocols.** This example intentionally bypasses
  `ailh-services`/`ailh-control`; for profile-driven composition on the same
  bootstrap host, see [`../mini-harness-profile/`](../mini-harness-profile/README.md).
  If you need profile files, runtime-config assembly, session/agent
  orchestration facades, or control/ACP/SDK protocols, reuse
  `ailh-services`/`ailh-application`/`ailh-control` or write thin equivalents.
