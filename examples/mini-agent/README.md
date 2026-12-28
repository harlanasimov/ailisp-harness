# Mini Agent — Custom Agent Logic on Kernel, Foundation, and LLM

`mini-agent` is a standalone example of secondary development where an
application defines its own agent logic in code and reuses the shared
infrastructure:

- **Kernel (`ailh-kernel`)**: context, service registry, plugin lifecycle,
  diagnostics, health reporting, and start/stop cleanup.
- **Foundation (`ailh-foundation`, `ailh-ir`)**: model-facing tool definitions
  (`make-tool-definition`, `make-tool-parameter`) and tool-call values.
- **LLM (`ailh-llm`)**: a custom `llm-provider` implementation, provider
  registry, model gateway, and `complete-once-with-context` completion calls.

It does not use the AILisp Harness bootstrap host, profiles, core plugin
catalog, or the `ailh-agent-runtime` default runtime. The example owns its agent class,
tool dispatch, and bounded tool-calling loop so developers can grow it into
custom agent behavior.

## Files

- `mini-agent.asd` — ASDF system `mini-agent`
  (`:depends-on ("ailh-kernel" "ailh-foundation" "ailh-llm")`).
- `src/package.lisp` — package `mini-agent` and public exports.
- `src/conditions.lisp` — `mini-agent-error` structured condition.
- `src/provider.lisp` — `mini-provider`, a deterministic offline
  `llm-provider` implementing `provider-complete`.
- `src/tools.lisp` — `mini-agent-tool` (IR tool definition + local handler) and
  the `:mini-agent/echo` tool.
- `src/agent.lisp` — `mini-agent` state, `mini-agent-run` tool-calling loop,
  and `mini-agent-execute-tool` dispatch generic.
- `src/plugin.lisp` — `mini-agent-plugin`: publishes `:provider-registry`,
  `:model-gateway`, and `:mini-agent/service` through the Kernel.
- `src/main.lisp` — `run-app` entrypoint.
- `run.lisp` — runnable SBCL script.

## Run

From the repository root:

```sh
sbcl --noinform --non-interactive --load examples/mini-agent/run.lisp
```

Expected output:

```text
kernel running: T
plugins: (:MINI-AGENT)
plugin state: :ACTIVATED
agent model: mini-agent-demo
turns: 2
stop reason: :STOP
final message: Final answer: ECHO[HELLO MINI AGENT]
plugin state after stop: :STOPPED
kernel running: NIL
```

Only `ailh-platform`, `ailh-kernel`, `ailh-foundation`, and `ailh-llm` are
loaded. As with `mini-app`, the repository `ailh` system definition must be
findable by ASDF because `ailh-kernel` reads the shared `VERSION` file through
`(asdf:system-source-directory "ailh")`; `run.lisp` registers definitions with
`asdf:load-asd` without loading the Harness application.

## How the custom agent runs

1. `mini-agent-plugin` is registered in a Kernel. On `kernel-start`, its
   `plugin-initialize` builds:
   - `mini-provider` (provider id `:mini-agent/demo`),
   - a `provider-registry` holding that provider,
   - a `model-gateway` over that registry,
   - a `mini-agent` with `:model`, `:system-prompt`, `:max-turns`, and the
     `:mini-agent/echo` tool.
2. `plugin-activate` publishes `:provider-registry`, `:model-gateway`, and
   `:mini-agent/service` in the Kernel service registry. All publications are
   plugin-scope owned and removed on `kernel-stop`.
3. `run-app` resolves `:mini-agent/service` from the Kernel context and calls
   `mini-agent-run` with `"hello mini agent"`:
   - **Turn 1:** `complete-once-with-context` sends the system/user messages
     and the `:mini-agent/echo` tool definition to `mini-provider`.
     `provider-complete` requests a `:mini-agent/echo` tool call.
   - `mini-agent-execute-tool` runs the local handler and appends a `:tool`
     result message.
   - **Turn 2:** the provider returns `"Final answer: ECHO[HELLO MINI AGENT]"`
     with finish reason `:stop`; the loop returns a `mini-agent-result`.
4. `kernel-stop` stops the plugin, removing the published services; plugin
   health becomes `:degraded`.

## Customizing for your own agent

- **Different model provider.** Subclass `ailh-llm:llm-provider`, implement
  `provider-complete` (and `provider-stream` for streaming), and register it in
  the provider registry instead of `mini-provider`.
- **Custom tools.** Call `make-mini-agent-tool` with an AILH-IR
  `make-tool-definition` and a handler function; pass the tools to
  `make-mini-agent :tools`. Handlers receive the tool-call argument plist.
- **Custom agent logic.** Subclass `mini-agent` and specialize
  `mini-agent-run` (control flow, planning, retries) or
  `mini-agent-execute-tool` (dispatch, validation, sandboxing). The result is a
  `mini-agent-result` with final message, stop reason, turns, and messages.
- **Configuration.** `make-mini-agent-plugin` accepts `:model`,
  `:system-prompt`, and `:max-turns`, validated by `plugin-config-spec` and
  attached as plugin configuration.
- **Embedding in another app.** Create a Kernel, register a
  `mini-agent-plugin`, start the Kernel, and resolve `:mini-agent/service` from
  `(kernel-context kernel)`; there is no dependency on `ailh-boot` or profiles.
- **Guarded tool execution.** This example uses a local dispatcher to keep the
  dependency set to Kernel, Foundation, and LLM. Production agents can replace
  `mini-agent-execute-tool` with the `ailh-tools` guarded pipeline and
  permissions.

## Relationship to `ailh-agent-runtime`

`ailh-agent-runtime` provides the Harness's built-in bounded tool-calling loop,
hooks, tracing, and `ailh-agent-protocol` run contracts. `mini-agent` shows the
layer below: how to build your own agent class and control flow directly on
Kernel, Foundation, and LLM infrastructure, so custom logic can be developed
and integrated without adopting the full Harness application.
