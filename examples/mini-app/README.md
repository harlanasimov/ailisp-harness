# Mini App — Standalone Application on the Minimal Kernel

`mini-app` is a minimal standalone application built directly on the
capability-free Kernel system (`ailh-kernel`, which depends only on
`ailh-platform`). It demonstrates that another application can run on the
Kernel without loading the AILisp Harness product

- no `ailh-boot` bootstrap host,
- no profile/bundle composition,
- no built-in core plugin catalog,
- no Harness capability modules (LLM, agent, tools, session, ...).

The application creates a Kernel, registers one minimal plugin, starts the
Kernel, resolves the plugin's service through the kernel service registry, and
stops the Kernel.

## Files

- `mini-app.asd` — ASDF system `mini-app` (`:depends-on ("ailh-kernel")`).
- `src/package.lisp` — package `mini-app` and its public exports.
- `src/plugin.lisp` — `echo-plugin` and `echo-service`:
  declarative configuration, lifecycle hooks, service publication, health.
- `src/main.lisp` — `run-app` kernel start/use/stop entrypoint.
- `run.lisp` — runnable SBCL script that loads only the Kernel systems.

## Run

From the repository root:

```sh
sbcl --noinform --non-interactive --load examples/mini-app/run.lisp
```

Expected output:

```text
running: T
plugins: (:DEMO/ECHO)
plugin state: :ACTIVATED
service: "hello: kernel-only app"
health: :HEALTHY
after stop: :STOPPED
running: NIL
```

## How it works

1. **Load only the Kernel.** `run.lisp` registers the repository ASDF system
   definitions with `asdf:load-asd` and loads the `mini-app` system, which
   depends only on `ailh-kernel`. The only AILisp systems actually loaded are
   `ailh-platform` and `ailh-kernel`.
   The repository `ailh` system definition must be findable by ASDF because
   `ailh-kernel` reads the shared `VERSION` file through
   `(asdf:system-source-directory "ailh")`; loading `ailh.asd` only registers
   definitions and does not load the Harness application.
2. **Minimal plugin.** A plugin is a subclass of `ailh-kernel:plugin` with a
   unique `:id`. The smallest possible plugin only implements
   `plugin-activate`; `echo-plugin` adds `plugin-config-spec` (validated
   `:prefix` configuration), `plugin-initialize`, `plugin-provide-service`,
   diagnostics, `plugin-stop`, and `plugin-health`.
3. **Kernel lifecycle.** `run-app` registers the plugin with
   `kernel-register-plugin`, starts the Kernel with `kernel-start` (which
   initializes and activates registered plugins), resolves the published
   `:demo/echo` service from the context with `context-resolve-service`, and
   stops the Kernel with `kernel-stop` inside `unwind-protect`.
4. **Cleanup.** Stopping the Kernel stops the plugin, removes the published
   service, and disposes plugin-scoped resources; `plugin-health` reports
   `:degraded` once the service is gone.

## Kernel vs application responsibilities

- **Provided by `ailh-kernel`**: Context, Service Registry, Event Dispatcher,
  Scope/Effect resources, plugin lifecycle/manager, plugin configuration
  protocol, diagnostics, and introspection (`kernel-snapshot`,
  `describe-kernel`, `kernel-health-check`).
- **Provided by the application**: everything else. Agents, LLM providers,
  tools, sessions, workflows, and UI/CLI are application plugins built on
  Kernel contracts (or omitted entirely, as in this minimal example).

## Using this as a starting point

Copy this directory to your own project, rename the system and package, and
keep `:depends-on ("ailh-kernel")`. Add your own plugins by subclassing
`ailh-kernel:plugin`, publishing services with `plugin-provide-service`, and
resolving them with `context-resolve-service`. Profiles and manifests are
Harness-host features, not Kernel requirements: a direct
`kernel-register-plugin` is enough for an application that owns its own plugin
set.
