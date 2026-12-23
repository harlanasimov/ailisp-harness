# Examples

This directory contains user-facing, runnable or copyable examples and safe
configuration templates, grouped by purpose:

- `profiles/` — secret-free `.sexp.example` profile templates. Start with the
  generic `profile.sexp.example` (copy it to
  `$XDG_CONFIG_HOME/ailisp-harness/profile.sexp` or
  `$HOME/.ailisp-harness/profile.sexp` for opt-in default profile discovery),
  or use the live-acceptance and market-data MCP templates. Copy
  templates to a private location before editing; never store credentials in
  profiles.
- `plugins/example/` — loadable example plugin system
  (`ailh-plugin-example`), used by documentation and tests to demonstrate the
  plugin protocol.
- `market-data-mcp/` — local credential wrapper example for a market-data MCP
  server.

Contributor scaffolding templates (for creating new production modules) live
under [`templates/`](../templates/new-module/). They are copied into a new
module and are not runtime examples.
