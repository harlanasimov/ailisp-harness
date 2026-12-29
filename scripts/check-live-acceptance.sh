#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cli="$root/scripts/ailisp-harness"
verify_script="$root/scripts/live-acceptance-verify.lisp"
sbcl_bin="${SBCL:-sbcl}"

usage() {
  cat <<'USAGE'
Usage: ./scripts/check-live-acceptance.sh [--profile FILE] [--dry-run]
                                           [--prompt TEXT] [--model MODEL]
                                           [--max-turns N] [--skip-mcp-check]
                                           [--price-input-per-million N]
                                           [--price-output-per-million N]
                                           [--price-currency NAME]

Optional LIVE acceptance against a real DeepSeek/OpenAI-compatible provider and
a user-configured market-data MCP server. It is NOT part of ./scripts/check.sh
and makes no network calls unless explicitly opted in. To validate only the
configured market-data MCP server without any LLM request, use
./scripts/check-market-mcp.sh --profile FILE first.

Required opt-in gates (missing any gate -> SKIP with exit 0):
  AILISP_HARNESS_LIVE_E2E=1             explicit opt-in to real API calls/costs
  AILISP_HARNESS_LIVE_PROVIDER          deepseek or openai
  DEEPSEEK_API_KEY / OPENAI_API_KEY   non-empty credential for that provider
  AILISP_HARNESS_LIVE_PROFILE or --profile FILE
                                      edited copy of examples/profiles/live-acceptance-*.sexp.example
                                      with a working market-data :core/mcp plugin row :servers entry

Environment options:
  AILISP_HARNESS_LIVE_MODEL=MODEL       override the profile model
  AILISP_HARNESS_LIVE_PROMPT=TEXT       override the default concise quant prompt
  AILISP_HARNESS_LIVE_MAX_TURNS=4       hard turn cap passed to the CLI
  AILISP_HARNESS_LIVE_REQUIRE_MCP=1     1 requires a successful MCP tool result;
                                      0 allows a provider-only smoke test
  AILISP_HARNESS_LIVE_OUTPUT_DIR=DIR    keep NDJSON events and Markdown transcript
  AILISP_HARNESS_LIVE_DRY_RUN=1         validate + print cost warning, no live call
  AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION=N
  AILISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION=N
  AILISP_HARNESS_LIVE_PRICE_CURRENCY=USD
                                      optional user-configured token prices;
                                      set both N values to print a post-run
                                      estimated cost summary (not a provider
                                      invoice; check your current pricing)
  SBCL=path/to/sbcl                   SBCL executable override

COST NOTICE: live runs send a short prompt to the real provider and may incur
API charges. The templates cap provider output tokens (:DEFAULT-MAX-TOKENS 512)
and this script caps turns (default 4), but actual token usage/cost depends on
provider pricing and the MCP tool schemas/results returned by your server.
Optional price parameters only produce a local estimate from session token
usage; they do not query billing APIs or guarantee the provider invoice.
Never place API secrets in the profile file; use environment variables or a
credential-managing wrapper for your MCP server.
USAGE
}

warn() {
  printf '%s\n' "$*" >&2
}

profile="${AILISP_HARNESS_LIVE_PROFILE:-}"
dry_run="${AILISP_HARNESS_LIVE_DRY_RUN:-0}"
prompt_override="${AILISP_HARNESS_LIVE_PROMPT:-}"
model_override="${AILISP_HARNESS_LIVE_MODEL:-}"
max_turns="${AILISP_HARNESS_LIVE_MAX_TURNS:-4}"
require_mcp="${AILISP_HARNESS_LIVE_REQUIRE_MCP:-1}"
output_dir="${AILISP_HARNESS_LIVE_OUTPUT_DIR:-}"
price_input="${AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION:-}"
price_output="${AILISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION:-}"
price_currency="${AILISP_HARNESS_LIVE_PRICE_CURRENCY:-USD}"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --help|-h)
      usage
      exit 0
      ;;
    --profile)
      [ "$#" -ge 2 ] || { warn "ERROR: --profile requires a file"; exit 2; }
      profile="$2"
      shift 2
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    --prompt)
      [ "$#" -ge 2 ] || { warn "ERROR: --prompt requires text"; exit 2; }
      prompt_override="$2"
      shift 2
      ;;
    --model)
      [ "$#" -ge 2 ] || { warn "ERROR: --model requires a model name"; exit 2; }
      model_override="$2"
      shift 2
      ;;
    --max-turns)
      [ "$#" -ge 2 ] || { warn "ERROR: --max-turns requires a positive integer"; exit 2; }
      max_turns="$2"
      shift 2
      ;;
    --skip-mcp-check)
      require_mcp=0
      shift
      ;;
    --price-input-per-million)
      [ "$#" -ge 2 ] || { warn "ERROR: --price-input-per-million requires a number"; exit 2; }
      price_input="$2"
      shift 2
      ;;
    --price-output-per-million)
      [ "$#" -ge 2 ] || { warn "ERROR: --price-output-per-million requires a number"; exit 2; }
      price_output="$2"
      shift 2
      ;;
    --price-currency)
      [ "$#" -ge 2 ] || { warn "ERROR: --price-currency requires a label"; exit 2; }
      price_currency="$2"
      shift 2
      ;;
    *)
      warn "ERROR: unknown argument: $1 (use --help)"
      exit 2
      ;;
  esac
done

case "$max_turns" in
  ''|*[!0-9]*|0)
    warn "ERROR: --max-turns/AILISP_HARNESS_LIVE_MAX_TURNS must be a positive integer, got '$max_turns'."
    exit 2
    ;;
esac

case "$require_mcp" in
  0|1) ;;
  *)
    warn "ERROR: AILISP_HARNESS_LIVE_REQUIRE_MCP must be 0 or 1, got '$require_mcp'."
    exit 2
    ;;
esac

case "$dry_run" in
  0|1|true|false|yes|no) ;;
  *)
    warn "ERROR: AILISP_HARNESS_LIVE_DRY_RUN must be 1/0, got '$dry_run'."
    exit 2
    ;;
esac
case "$dry_run" in
  1|true|yes) dry_run=1 ;;
  *) dry_run=0 ;;
esac

if [ "${AILISP_HARNESS_LIVE_E2E:-}" != "1" ]; then
  warn "SKIP: live acceptance disabled. Set AILISP_HARNESS_LIVE_E2E=1 to opt in to real provider API calls/costs."
  exit 0
fi

provider="${AILISP_HARNESS_LIVE_PROVIDER:-}"
case "$provider" in
  deepseek|openai) ;;
  "")
    warn "SKIP: AILISP_HARNESS_LIVE_PROVIDER is not set (use deepseek or openai)."
    exit 0
    ;;
  *)
    warn "ERROR: AILISP_HARNESS_LIVE_PROVIDER must be deepseek or openai, got '$provider'."
    exit 2
    ;;
esac

if [ "$provider" = "deepseek" ]; then
  key_env="DEEPSEEK_API_KEY"
  key_value="${DEEPSEEK_API_KEY:-}"
else
  key_env="OPENAI_API_KEY"
  key_value="${OPENAI_API_KEY:-}"
fi
if [ -z "$key_value" ]; then
  warn "SKIP: $key_env is not set (required for real $provider provider calls)."
  exit 0
fi

if [ -z "$profile" ]; then
  warn "SKIP: no live profile. Set AILISP_HARNESS_LIVE_PROFILE or pass --profile FILE after copying examples/profiles/live-acceptance-${provider}.sexp.example."
  exit 0
fi
case "$profile" in
  /*) ;;
  *) profile="$PWD/$profile" ;;
esac
if [ ! -f "$profile" ]; then
  warn "ERROR: live acceptance profile not found: $profile"
  exit 1
fi

tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/ailisp-harness-live.XXXXXX")"
cleanup() {
  rm -rf "$tmp_dir"
}
trap cleanup EXIT

export AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION="$price_input"
export AILISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION="$price_output"
export AILISP_HARNESS_LIVE_PRICE_CURRENCY="$price_currency"

preflight_file="$tmp_dir/preflight.txt"
if ! qlot exec "$sbcl_bin" --noinform --script "$verify_script" inspect \
    "$profile" "$provider" "$require_mcp" >"$preflight_file"; then
  warn "ERROR: live acceptance preflight failed (fix the profile/credentials above)."
  exit 1
fi

field() {
  sed -n "s/^$1=//p" "$preflight_file" | head -n 1
}

profile_id="$(field PROFILE_ID)"
effective_provider="$(field PROVIDER_KIND)"
profile_model="$(field MODEL)"
profile_max_turns="$(field MAX_TURNS)"
default_max_tokens="$(field DEFAULT_MAX_TOKENS)"
mcp_count="$(field MCP_COUNT)"
mcp_ids="$(field MCP_IDS)"
session_directory="$(field SESSION_DIRECTORY)"
price_in_field="$(field PRICE_INPUT_PER_MILLION)"
price_out_field="$(field PRICE_OUTPUT_PER_MILLION)"
price_currency_field="$(field PRICE_CURRENCY)"
model_display="${model_override:-$profile_model}"

if [ "$price_in_field" = "unset" ] && [ "$price_out_field" = "unset" ]; then
  pricing_summary="not configured (set AILISP_HARNESS_LIVE_PRICE_INPUT_PER_MILLION and AILISP_HARNESS_LIVE_PRICE_OUTPUT_PER_MILLION for a post-run estimate; check provider pricing)"
else
  pricing_summary="input=${price_in_field}/M output=${price_out_field}/M ${price_currency_field} (user-configured estimate after run; not billing)"
fi

if [ "$require_mcp" = "1" ] && [ "$mcp_count" = "0" ]; then
  warn "ERROR: AILISP_HARNESS_LIVE_REQUIRE_MCP=1 but profile has no active :core/mcp :servers configuration."
  exit 1
fi

cat >&2 <<EOF
====================================================================
WARNING: LIVE ACCEPTANCE — REAL PROVIDER CALL / POSSIBLE API CHARGES
--------------------------------------------------------------------
Profile:        ${profile} (${profile_id})
Provider:       ${effective_provider} (gate: AILISP_HARNESS_LIVE_PROVIDER=${provider})
Model:          ${model_display}${model_override:+ (overridden)}
Credential env: ${key_env} (present; value is never printed)
Market MCP:     count=${mcp_count} ids=${mcp_ids:-none}
Max turns:      ${max_turns} (profile default: ${profile_max_turns})
Output cap:     profile :DEFAULT-MAX-TOKENS=${default_max_tokens}
               (unset means the provider default may be larger; set ~512 in
                your profile for a strict cost cap)
Token pricing:  ${pricing_summary}
Session dir:    ${session_directory}
Scope:          one short prompt plus a few model steps. A market-data MCP
                tool schema/result can add prompt tokens. Actual token usage
                and billing depend on your provider pricing and MCP server;
                check current pricing before running. This is a live smoke
                test, not a benchmark or model-quality evaluation.
Opt-in:         only AILISP_HARNESS_LIVE_E2E=1 reaches this notice; missing
                opt-in, provider, key, or profile prints SKIP and exits 0.
====================================================================
EOF

default_prompt='Live acceptance smoke test. Use one configured read-only market-data MCP tool (for example quote) to fetch a current AAPL quote. If no market-data MCP tool is available, say so explicitly and do not invent prices. Then give a brief two-sentence quant summary including the data source and timestamp. Keep the final answer under 120 words.'
prompt="${prompt_override:-$default_prompt}"

if [ "$dry_run" = "1" ]; then
  printf 'DRY_RUN: preflight passed; no provider/MCP request made.\n'
  printf 'DRY_RUN_PROFILE=%s\n' "$profile"
  printf 'DRY_RUN_PROVIDER=%s\n' "$effective_provider"
  printf 'DRY_RUN_MODEL=%s\n' "$model_display"
  printf 'DRY_RUN_MCP_IDS=%s\n' "$mcp_ids"
  printf 'DRY_RUN_MAX_TURNS=%s\n' "$max_turns"
  printf 'DRY_RUN_DEFAULT_MAX_TOKENS=%s\n' "$default_max_tokens"
  printf 'DRY_RUN_PRICE_INPUT_PER_MILLION=%s\n' "$price_in_field"
  printf 'DRY_RUN_PRICE_OUTPUT_PER_MILLION=%s\n' "$price_out_field"
  printf 'DRY_RUN_PRICE_CURRENCY=%s\n' "$price_currency_field"
  printf 'DRY_RUN_PROMPT_CHARS=%s\n' "${#prompt}"
  exit 0
fi

session_id="live-accept-$(date +%Y%m%d-%H%M%S)-$$"
events_file="$tmp_dir/${session_id}.ndjson"
markdown_out=""
if [ -n "$output_dir" ]; then
  mkdir -p "$output_dir" || { warn "ERROR: cannot create output directory: $output_dir"; exit 1; }
  events_file="$output_dir/${session_id}.ndjson"
  markdown_out="$output_dir/${session_id}.md"
fi

set -- --profile "$profile" run --json --stream --session "$session_id" --max-turns "$max_turns"
if [ -n "$model_override" ]; then
  set -- "$@" --model "$model_override"
fi
set -- "$@" "$prompt"

warn "Running live acceptance (session ${session_id})..."
set +e
"$cli" "$@" >"$events_file"
cli_status=$?
set -e
if [ "$cli_status" -ne 0 ]; then
  warn "ERROR: live CLI run failed with exit code ${cli_status}."
  if [ -s "$events_file" ]; then
    warn "Events saved at: $events_file"
    if [ -z "$output_dir" ]; then
      cp "$events_file" "${TMPDIR:-/tmp}/${session_id}.ndjson" 2>/dev/null || true
      warn "Copied events to: ${TMPDIR:-/tmp}/${session_id}.ndjson"
    fi
  fi
  exit "$cli_status"
fi

verify_status=0
if [ -n "$markdown_out" ]; then
  set +e
  qlot exec "$sbcl_bin" --noinform --script "$verify_script" verify \
    "$profile" "$session_id" "$events_file" "$require_mcp" "$markdown_out"
  verify_status=$?
  set -e
else
  set +e
  qlot exec "$sbcl_bin" --noinform --script "$verify_script" verify \
    "$profile" "$session_id" "$events_file" "$require_mcp"
  verify_status=$?
  set -e
fi
if [ "$verify_status" -ne 0 ]; then
  warn "ERROR: live acceptance verification failed (exit ${verify_status})."
  warn "Session ${session_id} remains under ${session_directory}; NDJSON events: ${events_file}"
  exit "$verify_status"
fi

if [ -n "$output_dir" ]; then
  printf 'LIVE_ACCEPTANCE_ARTIFACTS=%s\n' "$output_dir"
  printf 'EVENTS_FILE=%s\n' "$events_file"
  printf 'MARKDOWN_EXPORT=%s\n' "$markdown_out"
fi
printf 'LIVE_ACCEPTANCE_PASSED=1\n'
printf 'SESSION_ID=%s\n' "$session_id"
