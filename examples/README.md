# Examples

This directory contains user-facing, runnable or copyable examples and safe
configuration templates, grouped by purpose. Together with the in-repository
core plugin module [`ailh-example`](../src/example/) they demonstrate the
secondary-development matrix of AILisp Harness.

## Secondary-development matrix

| Level | Extension surface | Entry point | Example |
| --- | --- | --- | --- |
| Kernel only | Build a standalone application on `ailh-kernel` | `ailh-platform` + `ailh-kernel` | [`mini-app/`](mini-app/README.md) |
| Kernel + foundation/LLM | Custom agent logic and provider | `ailh-kernel`, `ailh-foundation`, `ailh-llm`, `ailh-ir` | [`mini-agent/`](mini-agent/README.md) |
| Programmatic host | Reuse core plugin bundles, extend tools/providers, exercise core services | `ailh-boot` bootstrap host + core bundles | [`mini-harness/`](mini-harness/README.md) |
| Profile-driven host | Compose with a profile (`:bundles`, `:plugins`, `:disabled`, `:replace`, `:service-binding`, `:governance`) | `ailh-boot` Composition Manager + external plugin catalog | [`mini-harness-profile/`](mini-harness-profile/README.md) |
| External plugin distribution | Loadable `plugin.sexp` manifest installed in the per-user plugin store | `examples/plugins/hello/` (`ailh-plugin-hello`) + profile rows | [`plugins/hello/`](plugins/hello/README.md), [`profiles/`](profiles/README.md) |
| In-repository core plugin | Add a built-in module (protocol/model/validation/runtime/adapters + core plugin) with contract catalog and boundary guards | `src/example/` (`ailh-example`, `:core/example`, `:core-example` bundle) | [`../src/example/`](../src/example/), [`../docs/core-plugin-template.md`](../docs/core-plugin-template.md) |
| Configuration only | Profile templates without code | Safe `.sexp.example` profiles | [`profiles/`](profiles/README.md) |

## Configuration templates, skills, and example plugins

- `profiles/` — secret-free `.sexp.example` profile templates, all using the
  `:configuration` + `:bundles` + `:plugins` composition model. Start with
  [`profiles/README.md`](profiles/README.md) to choose a template and follow
  the copy/replace/run steps: the RFC-0005 §5.2 scenario profiles
  (`development`, `agent-runtime`, `coding-agent`, `research-agent`,
  `production`, `minimal`) cover local development, core agent runtime, coding,
  research, governed production, and lightweight runtimes with disabled
  `:third-party/...` placeholder rows for not-yet-built plugins;
  `profile.sexp.example` is the basic starter, `market-mcp.sexp.example`
  checks a market-data MCP server without an LLM,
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
  (`:hello/greet`), health reporting, reversible cleanup, and the external
  `plugin.sexp` distribution path (plugin store, `plugin add`/`plugin why`,
  explicit plugin-tree profile rows with `:service-binding`). Add future plugin
  examples as sibling directories under `examples/plugins/<name>/` with their
  own ASDF system and `plugin.sexp` manifest; see `plugins/hello/README.md`
  for loading, configuration, and copying guidance. Its profile-row loading is
  exercised end to end by `mini-harness-profile/`.

## Runnable examples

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
  guarded tool pipeline. It also exercises real core services: durable session
  persistence (`:session-persistence`), context controller snapshot assembly
  (`:context-controller` + `prepare-run-context`), workflow registry
  registration (`:workflow-registry`), register-only MCP server configuration
  (`:mcp-manager`), and protected-service governance (untrusted external
  plugin fails closed; trusted profile governance activates it). Run it with
  `sbcl --noinform --non-interactive --load examples/mini-harness/run.lisp`; see
  `mini-harness/README.md`.
- `mini-harness-profile/` — profile-driven mini-harness variant
  (`mini-harness-profile` ASDF system). It builds a profile with `make-profile`
  and activates it through `make-composition-manager` /
  `resolve-composition` / `activate-composition`: core bundles, the external
  `:hello` plugin row with `:config` and `:service-binding`, a `:disabled t`
  row, a `:replace t` file content backend row, and `:governance`. It then
  demonstrates protected-service replacement failing closed without
  `:governance (:trusted-plugins ...)` and succeeding after explicit trust.
  Run it with
  `sbcl --noinform --non-interactive --load examples/mini-harness-profile/run.lisp`;
  see `mini-harness-profile/README.md`.
- `market-data-mcp/` — local credential wrapper example for a market-data MCP
  server.

## In-repository core plugin module

[`src/example/`](../src/example/) (`ailh-example` ASDF system) is a minimal
in-repository core plugin module following
[`docs/core-plugin-template.md`](../docs/core-plugin-template.md) and the
[`templates/new-module/`](../templates/new-module/) layout: protocol, model,
conditions, validation, runtime, and adapter files plus an
`example-core-plugin` factory (`AILH-EXAMPLE:MAKE-EXAMPLE-CORE-PLUGIN`). It is
registered as the built-in `:core/example` descriptor in the opt-in
`:core-example` bundle, provides `:example/service` (contract `"1.0"`), has a
service-contract catalog entry, a core plugin contract test
(`t/plugins/example-core-plugin-tests.lisp`), and participates in the
All-Plugin boundary/compliance guards. Use it as the worked starting point for
adding new repository-owned capabilities.

Contributor scaffolding templates (for creating new production modules) live
under [`templates/`](../templates/new-module/). They are copied into a new
module and are not runtime examples.
