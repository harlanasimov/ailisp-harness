# Examples

This directory contains user-facing, runnable or copyable examples and safe
configuration templates, grouped by purpose:

- `profiles/` — secret-free `.sexp.example` profile templates. Start with the
  generic `profile.sexp.example` (copy it to
  `$XDG_CONFIG_HOME/ailisp-harness/profile.sexp` or
  `$HOME/.ailisp-harness/profile.sexp` for opt-in default profile discovery),
  use `equity-research.sexp.example` for LLM + web search/fetch + read-only
  market-data MCP research, or use the live-acceptance and market-data MCP
  templates. Copy templates to a private location before editing; never store
  credentials in profiles.
- `skills/` — copyable skill directories using the `skill.sexp` descriptor
  format. `skills/equity-research/` provides the structured equity-research
  workflow (fundamentals, capital flows/market action, news/catalysts, dated
  citations, facts/inferences/risks, and not-investment-advice boundaries); copy
  it to `$XDG_CONFIG_HOME/ailisp-harness/skills/equity-research/` or point a
  profile's `:skill-directories` at `examples/skills/`.
- `plugins/example/` — loadable example plugin system
  (`ailh-plugin-example`), used by documentation and tests to demonstrate the
  plugin protocol.
- `market-data-mcp/` — local credential wrapper example for a market-data MCP
  server.

Contributor scaffolding templates (for creating new production modules) live
under [`templates/`](../templates/new-module/). They are copied into a new
module and are not runtime examples.
