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
| `development.sexp.example` | Local development, debugging, and experimentation with observability and orchestration | DeepSeek | `DEEPSEEK_API_KEY`; optional third-party devtools plugins |
| `agent-runtime.sexp.example` | Core agent execution and guarded tool integration | DeepSeek | `DEEPSEEK_API_KEY`; optional third-party memory/evaluation plugins |
| `coding-agent.sexp.example` | Code analysis, editing, execution, LSP, and read-only code-index MCP | OpenAI-compatible | `OPENAI_API_KEY`, LSP server, code-index MCP server |
| `research-agent.sexp.example` | Research, retrieval, and knowledge workflows with read-only tools and Tavily web search | DeepSeek | `DEEPSEEK_API_KEY`, `TAVILY_API_KEY`, research MCP server |
| `production.sexp.example` | Governed and monitored production execution with fail-closed approval, observability, and file-backed storage | DeepSeek | `DEEPSEEK_API_KEY`, writable storage directories, OTLP endpoint if used |
| `minimal.sexp.example` | Lightweight read-only runtime with base capability, one provider, built-in tools, and small context budgets | DeepSeek | `DEEPSEEK_API_KEY` |
| `market-mcp.sexp.example` | Validate a market-data MCP server without an LLM call | None | MCP server or wrapper |
| `equity-research.sexp.example` | Research workflow with web search/fetch, read-only market MCP, and the bundled skill | DeepSeek | `DEEPSEEK_API_KEY`, `TAVILY_API_KEY`, MCP server, skill copy |
| `live-acceptance-deepseek.sexp.example` | Opt-in live acceptance with DeepSeek and a user market MCP | DeepSeek | `DEEPSEEK_API_KEY`, MCP server |
| `live-acceptance-openai.sexp.example` | Opt-in live acceptance with an OpenAI-compatible endpoint and a user market MCP | OpenAI-compatible | `OPENAI_API_KEY`, MCP server |

The six scenario profiles (`development`, `agent-runtime`, `coding-agent`,
`research-agent`, `production`, and `minimal`) follow the RFC-0005 §5.2
Profile Examples scenarios. They are ordinary declarative profiles over the
same Kernel implementation; they are not separate runtime implementations.

Add `:core-orchestration` to `:bundles` when you need skills, workflows,
tasks, or subagents beyond the starter profile.

## Missing plugins and placeholders

Some scenario capabilities are not built-in yet. Each scenario profile keeps
the intended plugin rows as `:disabled t` placeholder rows with a
`:third-party/...` plugin id and comments explaining it. Because disabled rows
are retained in the plugin tree for provenance but are not resolved, loaded, or
started, the profile composes and boots without those plugins installed.

To supply a missing capability, either install a third-party plugin into the
per-user plugin store (`ailisp-harness --plugin-dir DIR plugin add ...`) or add
the corresponding in-repository core plugin, then update the row's `:plugin`
id and `:config` and set `:disabled nil`. Keep external protected services
(security, execution, approval, policy, session persistence, and execution
backends) behind manifest permissions and explicit
`:governance (:trusted-plugins (...))`.

The coding and research profiles also use `/path/to/your/...` command
placeholders for third-party MCP/LSP servers; replace them with installed
servers or local wrappers before starting those rows.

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
| `/path/to/your/language-server` | Your installed LSP language server command |
| `/path/to/your/code-index-mcp` | Your installed code-index MCP server or wrapper |
| `/path/to/your/research-mcp` | Your installed research/knowledge MCP server or wrapper |
| `/path/to/content/` | File content backend directory (production profile) |
| `/path/to/attachments/` | File attachment backend directory (production profile) |
| `/path/to/persistence/` | File persistence backend directory (production profile) |
| `/path/to/artifacts/` | Artifact directory (production profile) |
| `/path/to/evaluation/` | Evaluation dataset directory for a future third-party plugin |
| `/path/to/logs/` | Operations log directory for a future third-party plugin |

Credentials are environment references only: `DEEPSEEK_API_KEY`,
`OPENAI_API_KEY`, and `TAVILY_API_KEY`. Never put API keys, tokens, or other
secrets in a profile or committed wrapper. MCP credentials should come from the
server's environment or a local credential wrapper, for example
[`market-data-mcp-wrapper.sh.example`](../market-data-mcp/market-data-mcp-wrapper.sh.example).
