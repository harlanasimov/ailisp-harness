#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
helper="$root/scripts/market-mcp-health.lisp"
sbcl_bin="${SBCL:-sbcl}"

usage() {
  cat <<'USAGE'
Usage: ./scripts/check-market-mcp.sh --profile FILE [--server ID]
                                        [--call-tool NAME] [--arguments JSON]

Optional health/diagnostic check for a user-configured market-data MCP server.
It starts only the :MCP-SERVERS configured in the safe profile, verifies that
each selected server initializes, and prints discovered/allowed/filtered tools.
It never calls an LLM provider and needs no provider API key.

Without --call-tool no MCP tool is invoked. With --call-tool NAME the tool is
executed once through the existing guarded tool pipeline (permissions,
approval policy, sandbox, audit, and output bounds). Use read-only tools and a
profile with :AUTO-APPROVE-READ-ONLY-P T; write tools remain subject to the
profile approval policy and fail closed when approval is unavailable.

Options:
  --profile FILE       Safe profile with :MCP-SERVERS (or set
                       AILISP_HARNESS_MARKET_MCP_PROFILE).
  --server ID          Check only this MCP server id (required for --call-tool
                       when multiple servers are configured; or set
                       AILISP_HARNESS_MARKET_MCP_SERVER).
  --call-tool NAME     Optional remote tool name (for example quote) or full
                       tool id (for example MCP__MARKET_DATA__QUOTE).
  --arguments JSON     JSON object of tool arguments (default {}).
  --help, -h           Show this help.

Environment:
  AILISP_HARNESS_MARKET_MCP_PROFILE           Default --profile value.
  AILISP_HARNESS_MARKET_MCP_SERVER            Default --server value.
  AILISP_HARNESS_MARKET_MCP_TOOL              Default --call-tool value.
  AILISP_HARNESS_MARKET_MCP_TOOL_ARGUMENTS    Default --arguments value.
  SBCL=path/to/sbcl                         SBCL executable override.

Security: never put API keys or market-data secrets in the profile. Use your
MCP server's environment variables or a local wrapper (see
examples/market-data-mcp/market-data-mcp-wrapper.sh.example) that loads secrets
from the OS keychain/environment. The health script does not print secrets.

Exit codes: 0 healthy, 1 unhealthy/failed check or profile error, 2 usage.
USAGE
}

profile="${AILISP_HARNESS_MARKET_MCP_PROFILE:-}"
server="${AILISP_HARNESS_MARKET_MCP_SERVER:-}"
call_tool="${AILISP_HARNESS_MARKET_MCP_TOOL:-}"
arguments="${AILISP_HARNESS_MARKET_MCP_TOOL_ARGUMENTS:-{\}}"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --help|-h)
      usage
      exit 0
      ;;
    --profile)
      [ "$#" -ge 2 ] || { printf 'ERROR: --profile requires a file\n' >&2; exit 2; }
      profile="$2"
      shift 2
      ;;
    --server)
      [ "$#" -ge 2 ] || { printf 'ERROR: --server requires an id\n' >&2; exit 2; }
      server="$2"
      shift 2
      ;;
    --call-tool)
      [ "$#" -ge 2 ] || { printf 'ERROR: --call-tool requires a tool name\n' >&2; exit 2; }
      call_tool="$2"
      shift 2
      ;;
    --arguments)
      [ "$#" -ge 2 ] || { printf 'ERROR: --arguments requires a JSON object\n' >&2; exit 2; }
      arguments="$2"
      shift 2
      ;;
    *)
      printf 'ERROR: unknown argument: %s (use --help)\n' "$1" >&2
      exit 2
      ;;
  esac
done

if [ -z "$profile" ]; then
  printf 'ERROR: --profile FILE or AILISP_HARNESS_MARKET_MCP_PROFILE is required.\n' >&2
  usage >&2
  exit 2
fi
if [ -z "$call_tool" ] && [ "$arguments" != "{}" ]; then
  printf 'ERROR: --arguments requires --call-tool.\n' >&2
  exit 2
fi

case "$profile" in
  /*) ;;
  *) profile="$PWD/$profile" ;;
esac
if [ ! -f "$profile" ]; then
  printf 'ERROR: profile not found: %s\n' "$profile" >&2
  exit 1
fi

if [ -n "$call_tool" ]; then
  printf 'NOTE: executing one MCP tool through the guarded tool pipeline; your MCP server may use network/API quota.\n' >&2
fi

exec qlot exec "$sbcl_bin" --noinform --script "$helper" \
  "$profile" "$server" "$call_tool" "$arguments"
