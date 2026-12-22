# Configuration Schema and Precedence

English | [中文概览](configuration.zh.md)

AILisp Harness validates application configuration through the declarative
schema registry in `ailh-config` (`src/config/`). The registry is the
single source of truth for known domains, keys, types, defaults, normalizers,
secret-reference markers, and safe schema dumps.

## Schema registry

- `make-config-schema-registry` creates an isolated registry.
- `register-config-domain` registers a named domain with fields and optional
  parent domains (`:extends`). Duplicate keys, unknown fields, invalid defaults,
  and missing parent domains fail closed.
- `default-config-schema-registry` returns the canonical registry containing
  these domains:
  `:profile`, `:profile-management`, `:profile-control`, `:runtime`,
  `:runtime-context`, `:provider`, `:model-capability`, `:model-route`,
  `:model-route-target`, `:web`, `:terminal`, `:run-code`,
  `:run-code-language`, `:worktree`, `:attachment`, `:mcp-server`,
  `:mcp-authorization`, and `:lsp-server`.
- `validate-config-plist` / `validate-config-keys` validate shape, keyword and
  duplicate keys, unknown keys, control-key policy, required fields, type
  bounds, enum choices, and field normalizers. Subsystems pass their own error
  function, preserving existing condition classes (`invalid-runtime-config`,
  `invalid-provider-config`, `builtin-tool-error`,
  `invalid-execution-config`, `invalid-integration-config`,
  `invalid-attachment`, `invalid-management-profile`, and
  `invalid-headless-profile`).
- `normalize-config-plist` and `config-effective-values` return normalized
  supplied values and schema-ordered effective values with defaults.
- `config-schema-dump`, `config-domain-dump`, and
  `config-domain-schema-plists` produce safe printable schema data used by
  `runtime-config-schema`, `profile-config-schema`, and
  `ailisp-harness --dump-config-schema`. Fields marked `:secret-p` or
  `:secret-reference-p` are metadata only; raw secret values are rejected or
  omitted by existing component validators.

## Configuration precedence

Layered profile composition resolves configuration from lowest to highest
priority:

1. **Schema defaults** in the configuration schema registry.
2. **Shipped composition layer** selected by `:composition` (`:headless`,
   `:tui`, or `:serve`). Shipped defaults are documented by
   `shipped-profile-compositions`; the default is `:headless`.
3. **Parent profile chain** from `:extends`, with ancestors applied before the
   profile that references them. Cycles and nesting deeper than 16 layers fail
   closed.
4. **Current profile layer**.
5. **Profile-local `:patches`** in listed order.
6. **CLI `--patch` overlays** in command-line order.

Merge behavior: `:context` and `:web` merge by key so a patch can override one
nested setting without discarding siblings; other top-level keys are replaced
wholesale. Control keys (`:composition`, `:extends`, `:patches`) are removed
from the effective profile before runtime assembly. Relative paths resolve
against the directory of the profile or patch that references them, except
explicit CLI patch paths which resolve against the current working directory.

`--dump-config` prints the layer order, each layer's priority/source/values,
and the effective profile plus runtime effective configuration.
`--dump-default-config` prints the shipped composition without a profile file.
`--dump-config-schema` prints the profile/runtime schema derived from the
shared registry (including schema version and domain names).

## Runtime capability bundles

`:bundles` selects pluggable runtime capability bundles and defaults to
`(:builtin-tools :workspace-instructions :orchestration :mcp :lsp)`.
`:disabled-bundles` subtracts bundles from that list; a bundle listed in both
is disabled (disabled wins). Unknown bundle names fail validation.
Bundle gating affects runtime assembly only (tool registration, workspace
instruction loader, orchestration, MCP/LSP managers); it does not rewrite the
effective profile plist.

## Environment overrides and credential resolution

There is no implicit environment-variable override layer for arbitrary profile
scalar keys: configuration is explicit in the profile/patch layers or CLI
options. Environment variables affect behavior through declared references and
explicit CLI/runtime options:

1. **CLI overrides** (for example `--provider-id`, `--model`,
   `--system-prompt`, `--max-turns`, permission/sandbox flags, `--attach`,
   `--image`, `--file`) override profile values for that invocation.
2. **Secret references** resolve from environment variables at operation time:
   provider `:credential-env` / environment credential references,
   MCP `:authorization :token-env` / `:client-secret-env` /
   `:refresh-token-env`, and web `:search-api-key-env`. A configured
   `:credential-name` or missing environment reference may be served by the
   injected/context `<credential-provider>`.
3. **Credential provider precedence** for providers is explicit keyword
   argument, config `:credential-provider`, context credential provider, then
   the default environment credential provider. Diagnostics sink precedence is
   explicit keyword argument, config `:diagnostics`, context diagnostics sink,
   then none.
4. **Explicit transport/config injections** (for example `:transport`,
   `:http-transport`) take precedence over default curl transports.

Raw secret values in configuration are invalid: provider configuration rejects
raw `:credential-reference` strings and requires a credential reference object,
environment variable name, or named reference; MCP/HTTP authorization uses
environment variable names or explicit credential providers; sensitive HTTP
headers are rejected in favor of credential references. Effective dumps and
schema reports include only key names, references, and redacted summaries,
never resolved secret values.
