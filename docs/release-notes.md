# Release Notes

## Unreleased

### Breaking changes

- Security service contracts now use one canonical ID per capability:
  `:security-manager`, `:security-policy`, `:capability-service`,
  `:approval-service`, `:audit-service`, and `:security-pipeline`. The
  compatibility aliases `:policy-service`, `:policy`, `:capability-token`,
  `:approval`, and `:security-audit` are removed from `:core/security-manager`.
  External plugins and profile service bindings must use the canonical IDs.
- `ailh-event-catalog` no longer exports `check-event-dispatch-mode`;
  `dispatch-event` validates descriptor contracts automatically. The
  `:dispatch-mode` and `:payload-schema` keys in the `:metadata` argument to
  `register-event-type` are rejected with `invalid-event-catalog-entry`; pass
  them as explicit keyword arguments instead.
- Public compatibility aliases are removed: `runtime-reload-skills`,
  `token-meter-request-estimate`, `session-handle-projection`,
  `save-session-fixture`, and `task-state`. Use
  `runtime-reload-skill-catalog`, `estimate-request-tokens`,
  `project-session-handle`, `write-session-fixture`, and `task-status`.
- The CLI `--session-id` alias is removed; use `--session`.
- Historical-data compatibility paths are removed: session v1 snapshot
  serialization/migration and flat legacy session-file fallback,
  `:legacy-unrecorded` composition migration and the composition report
  `:migration` field, task `:pending`/`:in-progress` status aliases, and legacy
  content/path digest fallbacks. Use the current session generation format,
  recorded composition schema, RFC-0003 task states, and canonical digests.
- Legacy LLM profile and stream compatibility values are removed: provider
  `:kind` aliases `:deepseek-messages`, `:openai`, and `:openai-chat`, plus the
  stream finish-reason `:length` alias. Use `:deepseek`, `:openai-compatible`,
  and `:max-tokens`.
- LLM streaming uses one native block protocol: `provider-stream` emits
  block/delta/usage/finish events directly from every provider. The
  `stream-v2-adapter`, `provider-stream-v2`, `gateway-stream-v2`,
  `stream-v2-once-with-context`, `:stream-v2` gateway operation, and
  `:streaming-v2` capability flags are removed; use `provider-stream`,
  `gateway-stream`, `stream-once-with-context`, and `:streaming`.
- Generic event payloads no longer pass through unchecked: persistent event
  encoding/decoding requires a registered event codec and fails with
  `invalid-persistence-codec` when none is registered. Standalone
  conversations now create an internal session log instead of keeping a local
  message cache.

## 0.3.1 — All-Plugin architecture

AILisp Harness is an internal prototype release centered on the All-Plugin
runtime architecture.

### Highlights

- **Capability-free bootstrap host.** `ailh-boot` composes built-in core plugins
  and extension plugins from layered profiles, exposes plugin tree/service
  provider/waiting-reason/effective-config/health diagnostics, and launches
  host modes through resolved services.
- **Core plugin catalog and bundles.** Context, content/attachment stores,
  session/persistence, security, execution, tools, built-ins, model gateway
  providers, MCP/LSP, agent lifecycle, workflow, skills, orchestration, and
  observability are provided by built-in core plugins selected through
  `:plugin-bundles`, `:disabled-plugin-bundles`, `:trusted-plugins`, and
  `:plugins` rows.
- **Protected service contracts.** Versioned service contracts and 25 protected
  contracts enforce trusted plugin identity, manifest permissions, compatible
  versions, and explicit profile `:trusted-plugins` authorization across
  registration paths.
- **Session composition and replay.** Sessions record plugin composition
  (plugin IDs, versions, service providers, contract versions); replay, fork,
  export, and import validate composition metadata.
- **Lifecycle resilience and diagnostics.** Transactional startup/stop/rollback
  cleanup, fault-injection coverage, failed-plugin health reporting, safe
  manifest parsing, output redaction, and structured diagnostics.
- **Research-ready composition.** Profiles support provider/model/tool setup,
  bounded CLI execution, network-controlled web search/fetch, MCP tool
  filtering, skills (`skill.sexp`), and the equity-research example skill and
  profile.
- **Verification gates.** Architecture compliance suites enforce dependency
  guards, host allowlists, constructor allowlists, service contract coverage,
  boot matrices, session composition, and documentation consistency alongside
  FiveAM, Emacs ERT, acceptance, benchmark/coverage, and release smoke checks.

### Compatibility

- CLI flags/commands and exit codes, control/ACP/SDK JSON-RPC schemas, session
  files and event schemas, MCP/LSP protocols, plugin manifest/service-contract
  shapes, and public Lisp service APIs remain compatibility surfaces.
- Profile configuration uses the current plugin-row schema; flat composition
  keys are not part of the schema.
- User data paths support XDG base directories with fallback to the
  `$HOME/.ailisp-harness/` directory for existing local user data.

### Known limitations

- The project is an internal prototype; external plugin code executes as
  trusted in-process Lisp code and plugin signing/marketplace verification is
  not implemented.
- SQLite/PostgreSQL persistence, distributed coordination/HA, and future
  RFC-0007–RFC-0018 domains remain future work.
- Optional live-provider/market checks are opt-in and require user credentials;
  default quality gates are deterministic and offline.
