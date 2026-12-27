# Profile Examples

Each `.sexp.example` file is a safe, secret-free profile template using
`:configuration`, `:bundles`, and `:plugins` sections. Copy a template to a private location,
replace every `/path/to/...` placeholder, and export credentials through
environment variables before running.

For the complete schema, layered composition, and plugin-row reference, see
[Configuration](../../docs/configuration.md). For CLI and workflow usage, see
the [User guide](../../docs/user-guide.md).

## Choose a starting point

| File | Use it for | Provider | Extra setup |
| --- | --- | --- | --- |
| `profile.sexp.example` | Basic one-shot/chat with built-in tools | DeepSeek | `DEEPSEEK_API_KEY` |
| `market-mcp.sexp.example` | Validate a market-data MCP server without an LLM call | None | MCP server or wrapper |
| `equity-research.sexp.example` | Research workflow with web search/fetch, read-only market MCP, and the bundled skill | DeepSeek | `DEEPSEEK_API_KEY`, `TAVILY_API_KEY`, MCP server, skill copy |
| `live-acceptance-deepseek.sexp.example` | Opt-in live acceptance with DeepSeek and a user market MCP | DeepSeek | `DEEPSEEK_API_KEY`, MCP server |
| `live-acceptance-openai.sexp.example` | Opt-in live acceptance with an OpenAI-compatible endpoint and a user market MCP | OpenAI-compatible | `OPENAI_API_KEY`, MCP server |

Add `:core-orchestration` to `:bundles` when you need skills, workflows,
tasks, or subagents beyond the starter profile.

## Quick start: basic profile

```sh
cp examples/profiles/profile.sexp.example /path/to/profile.sexp
# Replace /path/to/workspace and /path/to/sessions/ in the copy.
export DEEPSEEK_API_KEY="..."
./scripts/ailisp-harness --profile /path/to/profile.sexp run "Hello"
```

To use profile discovery, copy the file to
`$HOME/.ailisp-harness/profile.sexp` (or
`$XDG_CONFIG_HOME/ailisp-harness/profile.sexp` when `XDG_CONFIG_HOME` is set)
and pass `--discover-profile` (or set `AILISP_HARNESS_DISCOVER_PROFILE=1`) when
running without an explicit `--profile`.

## Market-data MCP health check

No LLM provider or API key is required. Point `:core/mcp` at your installed
server or a local credential wrapper derived from
[`market-data-mcp-wrapper.sh.example`](../market-data-mcp/market-data-mcp-wrapper.sh.example):

```sh
cp examples/profiles/market-mcp.sexp.example /path/to/market-mcp.sexp
# Replace the workspace, paths, and :COMMAND in the copy.
./scripts/check-market-mcp.sh --profile /path/to/market-mcp.sexp
```

Run a single guarded read-only tool probe with `--call-tool quote --arguments
'{"symbol":"AAPL"}'`; see `./scripts/check-market-mcp.sh --help`.

## Equity research example

The equity-research example combines a tool-capable provider, Tavily web
search/fetch, and a read-only market-data MCP with the bundled skill:

```sh
config_dir="$HOME/.ailisp-harness"
mkdir -p "$config_dir/skills"
cp examples/profiles/equity-research.sexp.example "$config_dir/profile.sexp"
cp -R examples/skills/equity-research "$config_dir/skills/"
# Replace /path/to/... placeholders and the MCP command in the profile.
export DEEPSEEK_API_KEY="..."
export TAVILY_API_KEY="..."
./scripts/check-market-mcp.sh --profile "$config_dir/profile.sexp"
./scripts/ailisp-harness --discover-profile run --stream "Analyze GOOGL fundamentals, news, and risks with sources."
```

Adjust `:ALLOW-TOOLS` and `:DENY-TOOLS` on the MCP server row to match the
read-only tool names reported by `check-market-mcp.sh`. The profile denies
write/tool-execution tools and uses `:approval-policy :never` so any remaining
write-capable tool fails closed.

## Live acceptance templates

Copy the template matching your provider, replace every `/path/to/...`
placeholder (including the MCP command), and dry-run first:

```sh
export DEEPSEEK_API_KEY="..."
export AILISP_HARNESS_LIVE_E2E=1
export AILISP_HARNESS_LIVE_PROVIDER=deepseek
export AILISP_HARNESS_LIVE_PROFILE=/path/to/live-acceptance.sexp
./scripts/check-live-acceptance.sh --dry-run
```

Live runs make real provider requests and may incur API charges. The script
prints a cost warning and skips cleanly when the opt-in gates are missing; see
`./scripts/check-live-acceptance.sh --help`.

## Placeholders and credentials

| Placeholder | Replace with |
| --- | --- |
| `/path/to/workspace` | Your project/workspace directory |
| `/path/to/sessions/` | Directory for durable session files (use `nil` for memory-only) |
| `/path/to/home` | Home directory for the MCP server process |
| `/path/to/market-data-mcp-wrapper.sh` | Your installed market-data MCP server or wrapper |
| `/path/to/your/market-mcp` | Your installed market-data MCP command in live templates |

Credentials are environment references only: `DEEPSEEK_API_KEY`,
`OPENAI_API_KEY`, and `TAVILY_API_KEY`. Never put API keys, tokens, or other
secrets in a profile or committed wrapper. MCP credentials should come from the
server's environment or a local credential wrapper, for example
[`market-data-mcp-wrapper.sh.example`](../market-data-mcp/market-data-mcp-wrapper.sh.example).
