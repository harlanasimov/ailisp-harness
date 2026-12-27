# Examples

This directory contains user-facing, runnable or copyable examples and safe
configuration templates, grouped by purpose:

- `profiles/` — secret-free `.sexp.example` profile templates, all using the
  `:configuration` + `:bundles` + `:plugins` composition model. Start with
  [`profiles/README.md`](profiles/README.md) to choose a template and follow
  the copy/replace/run steps: `profile.sexp.example` is the basic starter,
  `market-mcp.sexp.example` checks a market-data MCP server without an LLM,
  `equity-research.sexp.example` combines LLM + web search/fetch + read-only
  market-data MCP research, and the live-acceptance templates are opt-in
  real-provider checks. Always copy templates to a private location before
  editing; never store credentials in profiles.
- `skills/` — copyable skill directories using the `skill.sexp` descriptor
  format. `skills/equity-research/` provides the structured equity-research
  workflow (fundamentals, capital flows/market action, news/catalysts, dated
  citations, facts/inferences/risks, and not-investment-advice boundaries); copy
  it to `$HOME/.ailisp-harness/skills/equity-research/` (or
  `$XDG_CONFIG_HOME/ailisp-harness/skills/equity-research/` when
  `XDG_CONFIG_HOME` is set) or point a `:core/skills` plugin row's
  `:skill-directories` at `examples/skills/`.
- `plugins/hello/` — loadable reference plugin system (`ailh-plugin-hello`).
  The `:hello` plugin demonstrates declarative configuration (`:greeting`,
  `:recipient`, `:punctuation`), lifecycle hooks, context and service
  registration (`:hello/greeting`), scoped contributions, typed event handling
  (`:hello/greet`), health reporting, and reversible cleanup. Add future plugin
  examples as sibling directories under `examples/plugins/<name>/` with their
  own ASDF system and `plugin.sexp` manifest; see
  `plugins/hello/README.md` for loading, configuration, and copying guidance.
- `mini-app/` — standalone application built directly on `ailh-kernel`
  (`mini-app` ASDF system). It demonstrates loading only `ailh-platform` and
  `ailh-kernel`, starting/stopping a Kernel, and attaching one minimal
  service-publishing plugin without the Harness bootstrap host, profiles, or
  core plugin catalog. Run it with
  `sbcl --noinform --non-interactive --load examples/mini-app/run.lisp`; see
  `mini-app/README.md`.
- `mini-agent/` — standalone custom-agent example (`mini-agent` ASDF system).
  It defines its own agent class, tool-calling loop, AILH-LLM provider, and
  AILH-IR tool definition, reusing only `ailh-kernel`, `ailh-foundation`, and
  `ailh-llm` without the Harness bootstrap host, profiles, or core plugin
  catalog. Run it with
  `sbcl --noinform --non-interactive --load examples/mini-agent/run.lisp`; see
  `mini-agent/README.md`.
- `mini-harness/` — programmatic-host example (`mini-harness` ASDF system).
  It builds a custom host directly on `ailh-boot`: creates a bootstrap host,
  loads selected core plugin bundles, starts the Kernel plugin tree, registers
  a custom `:mini` host mode, resolves core services, registers a custom tool
  and offline provider, and runs an agent through the core agent loop and
  guarded tool pipeline. Run it with
  `sbcl --noinform --non-interactive --load examples/mini-harness/run.lisp`; see
  `mini-harness/README.md`.
- `market-data-mcp/` — local credential wrapper example for a market-data MCP
  server.

Contributor scaffolding templates (for creating new production modules) live
under [`templates/`](../templates/new-module/). They are copied into a new
module and are not runtime examples.
