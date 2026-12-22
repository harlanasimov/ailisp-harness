# Acceptance Guide (Chinese Overview)

This article is the Chinese entrance of [acceptance.md](acceptance.md). Authoritative complete acceptance instructions,
The command, gate and field definitions are subject to the English document.

## scope

- Auto-acceptance should be ok, offline by default, and use a local HTTP provider, mock MCP, and local fixtures.
- End-to-end acceptance covers integrations such as CLI, streaming events, built-in tools, persistent sessions, MCP, OTLP, and more.
- Real providers, paid APIs, and market MCP gates must be explicitly opt-in, and when credentials or gates are missing
  Clear skip.

Common entrances:

```sh
./scripts/check-acceptance.sh
./scripts/check-live-acceptance.sh --dry-run
./scripts/check-market-mcp.sh --help
```

The complete steps, exit codes, output fields, and known limitations are found in the original English text.
