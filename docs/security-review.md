# Security Review and Threat Model

This document is the security review and threat model for AILisp Harness,
covering the All-Plugin architecture surfaces: protected services, external
plugin trust, manifest parsing safety, secret redaction, profile overrides,
and tool/execution boundaries. It describes assets, trust
boundaries, mitigations, verification, residual risks, and review rules. The
implementation and tests remain the source of truth; update this document with
any security-relevant behavior change.

Related documents: [Architecture](architecture.md),
[Developer guide](developer-guide.md), [Configuration](configuration.md),
[User guide](user-guide.md), [Error codes](error-codes.md),
[All-Plugin Compatibility Matrix](all-plugin-compatibility-matrix.md),
[All-Plugin System Inventory](all-plugin-system-inventory.md), and
[Service Contract Inventory](service-contract-inventory.md).

## 1. Scope, assets, and trust boundaries

### Assets

- Host process integrity and local filesystem access (workspace roots,
  session files, profile files, content/artifact stores).
- Provider, search, market-data, and control credentials (API keys, tokens,
  authorization headers, MCP/LSP environment values).
- Protected capability contracts: security manager/policy/approval/capability/
  audit, execution service/usage ledger/backend providers, optional
  browser/computer-use adapter providers, session persistence/backend
  providers, and the model gateway/routing/accounting contract (22 protected
  contracts out of 60 service contracts).
- Durable sessions, audit/security decisions, capability tokens, usage ledger,
  and plugin composition metadata.
- Tool execution boundaries: permissions, approvals, sandbox policy, process
  execution, network access, and output/argument bounds.

### Trusted inputs and principals

The following are trusted operator-controlled inputs, not untrusted data:

- The operator, the host OS account, and the OS-level filesystem/process
  permissions protecting profile, patch, plugin, and credential files.
- Local profile and patch files, and the explicit plugin code installed and
  loaded through ASDF. An in-process Common Lisp plugin executes with host Lisp
  privileges once loaded; `:trusted-plugins` and plugin manifests govern
  *contract-level* service provisioning, not arbitrary Lisp sandboxing.
- Built-in core plugins and the built-in core catalog (trusted by construction;
  protected contracts still require declared manifest permissions).

### Untrusted inputs

Treat these as untrusted data and validate at the boundary:

- Model output, prompts, tool-call names/arguments, and tool results.
- Web search/fetch responses and MCP/LSP server messages, resources, tools,
  prompts, and notifications.
- External plugin manifests (`plugin.sexp`) discovered from configured plugin
  directories or the plugin store; an external manifest cannot declare itself
  built-in or trusted through manifest keys.
- Uploaded files, attachment payloads, URLs, and environment input not
  explicitly provided as trusted configuration.
- Any plugin code that is misconfigured or hostile in its use of public APIs:
  it must not bypass protected contracts, approval, permissions, or sandbox
  boundaries through supported extension surfaces.

### Boundaries

1. **Manifest and profile parsing boundary:** safe S-expression readers parse
   files without evaluation; profile/patch/manifest data is validated before
   composition or activation.
2. **Profile composition boundary:** layered profiles, patches, bundles, and
   plugin rows are validated for safe values, row identity/replacement,
   conflicts, trust, and permissions before kernel activation.
3. **Kernel service boundary:** protected service contracts require trusted
   plugin identity, required manifest permissions, and compatible contract
   version at every registration path, including scope overlays and direct
   registry calls.
4. **Tool execution boundary:** all tool calls route through the centralized
   guarded pipeline (authorization, permission audit, governance guards,
   sandbox governance, approval, frozen arguments, timeout/retry/cancellation,
   output validation). Definitions are separate from handlers.
5. **Execution boundary:** execution backend providers are protected;
   unavailable, disabled, or untrusted providers fail closed rather than
   silently falling back. OS sandboxing wraps child processes where available.
6. **Diagnostics/output boundary:** profile/composition/config dumps and
   control/CLI inspect surfaces redact secrets while runtime execution retains
   real values.

## 2. Threat model and mitigations

### 2.1 Protected services

**Threats**

- An untrusted or misconfigured external plugin provides or replaces a
  protected service (security manager, approval/policy, model gateway,
  execution service or backend, session persistence).
- A plugin uses a child scope overlay or a direct `service-registry-register`
  call outside its lifecycle to bypass protection.
- A built-in/external plugin lacks the required manifest permission or uses an
  incompatible protected contract version.

**Mitigations**

- `src/boot/service-protection.lisp` defines 22 protected contracts across
  security, execution, approval, policy, and session-persistence categories and
  the required plugin permission set; `:model-gateway` is protected under the
  `:policy` permission so external replacements require explicit trust.
- `src/kernel/protected-services.lisp` enforces trusted plugin identity,
  declared permission, and compatible contract version in
  `%enforce-protected-service-provision`. `plugin-provide-service` enforces it
  during plugin lifecycle.
- `src/kernel/services.lisp` stores the owning kernel on the root service
  registry and inherits it into scope overlay registries. Every
  `service-registry-register` call enforcing a kernel registry checks protected
  contracts using the current kernel lifecycle plugin identity; direct
  registration and plugin scope overrides fail closed for protected contracts
  (including spoofed `:owner` values) because the plugin identity comes from the
  kernel binding, not caller metadata. Framework-internal scope overlays (for
  example scoped model gateway wiring) are allowed only with no active plugin
  identity and only when an ancestor registry already exposes the protected
  service from a trusted plugin with the required permission.
- Profile rows and plugin-tree activation validate protected service contracts
  against explicit profile `:governance (:trusted-plugins ...)` and manifest permissions in
  `src/boot/plugin-tree.lisp` / `src/boot/bootstrap.lisp`; built-in plugins are
  trusted by construction but must still declare permissions.

**Evidence:** `t/plugins/security-review-tests.lisp` (direct registry/out-of-
lifecycle protected attempts fail, untrusted lifecycle scope override fails),
`t/kernel/loader-tests.lisp` (trusted/permission/built-in/scope cases),
`t/boot/bootstrap-tests.lisp` (profile trust, activation, plugin-tree startup), and
`t/plugins/security-execution-plugin-tests.lisp` (protected security/execution
plugins and untrusted backend provider rejection).

### 2.2 External plugin trust

**Threats**

- An external plugin declares protected service contracts in an untrusted
  manifest, or relies on a trust list that authorizes a different plugin id.
- A manifest tries to spoof built-in trust/source type or hides required
  permissions.
- A profile/patch replaces a protected row with another plugin without
  `:replace t`, or clears/changes trust between layers.

**Mitigations**

- External descriptors default to source type `:external`; manifest parsing
  rejects unknown keys, including `:source-type` and any trust-related fields.
  Only the built-in core catalog produces built-in descriptors.
- Protected rows require the external plugin id in effective profile
  `:trusted-plugins` (declared under `:governance`) and the manifest to declare
  the contract permission.
  Trust is validated for type, non-empty entries, and duplicates; later layers
  replace the list rather than silently adding trust. Clearing trust in a patch
  fails closed for protected replacement rows.
- Changing an existing row's `:plugin` requires `:replace t`; duplicate active
  plugin ids and duplicate active service bindings are rejected with
  layer/source/key attribution.
- In-process plugin code is trusted code: loading an external plugin loads its
  ASDF system and factory. Operators must only install code they trust; plugin
  signing/marketplace verification is not implemented.

**Evidence:** `t/plugins/security-review-tests.lisp` (wrong trust id, cleared
trust, unauthorized row identity change, external manifest source-type spoof),
`t/boot/bootstrap-tests.lisp` (trust validation, profile rows, activation
authorization), and `t/kernel/loader-tests.lisp` (manifest permission
normalization; built-in missing-permission rejection).

### 2.3 Manifest parsing safety

**Threats**

- Reader evaluation (`#.`) or macros execute code while parsing a manifest.
- Cyclic/shared reader structures, excessive nesting, huge files, or huge
  strings cause hangs, deep recursion, or denial of service.
- Duplicate/unknown keys or trailing forms hide policy fields or create
  ambiguous descriptors.

**Mitigations**

- `load-plugin-descriptor` in `src/kernel/loader.lisp` reads with
  `*read-eval* nil`, standard IO syntax/readtable, UTF-8, and exactly one form
  (trailing data rejected). It caps manifest file size (default 1 MiB,
  configurable `:max-bytes`), nesting depth (32), node count (16384), and
  string/symbol-name length (1 MiB), and rejects cyclic/shared/unsafe values
  before descriptor validation. Errors signal `invalid-plugin-descriptor`.
- Descriptor keys are allowlisted with duplicate detection; values are
  normalized/validated by `make-plugin-descriptor` and permission/dependency/
  contract validators. External manifests cannot declare trusted/built-in
  source types.
- Version/dependency/service-contract/required-injection fields are validated
  before the descriptor can enter a catalog.

**Evidence:** `t/plugins/security-review-tests.lisp` (`#.` rejection, cyclic
form, deep nesting, default 1 MiB oversize, max-bytes bound, source-type
spoof), `t/kernel/loader-tests.lisp` (invalid/duplicate/unknown/trailing
descriptor files), and `t/foundation/config-schema-tests.lisp`/`t/boot` safe
reader tests for profiles.

### 2.4 Secret redaction

**Threats**

- Profile/composition/config dumps, `--dump-config`, control/CLI inspect, or
  diagnostics expose provider/control auth tokens or literal MCP/LSP
  environment/header values.
- Error messages or logs echo raw credentials.

**Mitigations**

- `bootstrap-redact-profile-values` in `src/boot/profile.lisp` deep-copies
  values for safe output and replaces: schema fields marked `:secret-p` (for
  example `:auth-token`), secret-like keys (`:token`, `:secret`, `:password`,
  `:api-key`, `*-token`, `*-secret`, `*-password`, `*-api-key`) while preserving
  credential references such as `*-env`, `*-name`, `*-ref`, `*-path` and
  directory keys, and literal values inside `:headers`/`:environment`
  collections. Keys and collection entry names are preserved; values become
  `"[REDACTED]"`.
- Redaction is applied at output boundaries: `bootstrap-profile-dump`,
  `profile-composition-dump`, `application-service-dump-config-data`, and
  host/control environment inspect data (`%host-environment-inspect-data`).
  Real runtime/effective accessors (for example `bootstrap-profile-effective`,
  `bootstrap-host-effective-profile`, `profile-composition-effective`,
  `load-headless-profile`) retain actual values needed to start providers/MCP/
  LSP; only dumps/diagnostics are redacted.
- Provider credential resolution accepts credential environment/name
  references and rejects raw provider secret fields; HTTP transport error
  redaction helpers (`redact-secret`/`redact-secrets`) remain in place.
  Runtime effective config already exposes MCP/LSP environment/header *names*
  rather than values.

**Evidence:** `t/plugins/security-review-tests.lisp` (bootstrap/composition/
application-service/CLI dump and inspect surfaces contain no token/header/env
secrets while effective values remain real; direct redaction preserves env/
credential reference names), existing provider credential/transport tests, and
control/services inspect tests.

### 2.5 Profile overrides

**Threats**

- Malicious/incorrect profile or patch values bypass schema validation, use
  unsafe reader syntax, inherit cycles or excessive depth, or inject unknown
  values.
- A patch changes plugin implementation/trust/protected bindings without
  authorization or creates duplicate active providers.

**Mitigations**

- Profile/patch reading uses `read-safe-config-sexp-file` (`*read-eval* nil`,
  trailing data rejection, bounded input, safe value checks with cycle/depth/
  length bounds). Bootstrap profile composition bounds `:extends` nesting (16)
  and rejects cycles; profile validation enforces keyword-keyed safe plists,
  known/duplicate keys, schema types/choices/defaults, and secret-field
  metadata.
- Layered merge rules are explicit: `:context`/`:web`/`:time-context` deep
  merge; other keys replace by layer; control keys are stripped from runtime
  effective values; plugin rows merge by row id with `:replace t` required for
  plugin identity changes; conflicts fail with attributed errors.
- Trusted plugin lists are replaced per layer, validated, and checked alongside
  protected row bindings during composition and activation.
- Profile loading remains trusted operator input: profiles can contain literal
  non-credential values and the config parser does not encrypt profile files.
  Credential references are preferred; operators must protect profile/patch
  file permissions.

**Evidence:** `t/plugins/security-review-tests.lisp` (safe reader rejection,
trust/override failures, row replacement authorization), `t/boot/bootstrap-
tests.lisp` (layers, patches, cycles/depth, plugin rows, trust), and
`t/management` profile composition tests.

### 2.6 Tool and execution boundaries

**Threats**

- A plugin-contributed tool definition bypasses handlers, permissions,
  approval, sandbox, or output validation.
- A tool argument, model output, or MCP/LSP instruction causes unauthorized
  filesystem, process, network, or side-effecting action.
- A disabled, unavailable, or untrusted execution backend provider silently
  falls back or runs unsandboxed; plugin lifecycle failure leaks processes/
  threads/scopes.

**Mitigations**

- All tool execution goes through `execute-tool-call` /
  `execute-tool-pipeline` (`src/tools/pipeline.lisp`): handler lookup (unknown
  handler fails closed), argument validation before pre-hooks, pre-execute
  waterfall, unified security decision pipeline (authorization, permission
  audit, deny-only governance guards, fail-closed sandbox governance, approval),
  frozen argument intent, timeout/retry/cancellation wrappers, and output
  validation/content projection. Tool registry definitions are separated from
  executor handlers/permissions; a plugin `:tool` contribution alone cannot
  execute, and high-risk tools fail closed under `:never` approval policy
  without an approval hook.
- `tool-executor` config validates approval policy (`:ask`/`:never`), sandbox
  policy/backend, timeout, and max attempts; sandbox policy denies paths
  outside workspace/additional roots, and unavailable sandbox backends fail
  closed. Filesystem/process boundary helpers reject relative/outside paths and
  unapproved process programs/directories.
- Execution backend providers are protected contracts; untrusted external
  providers are rejected, disabled providers leave their backend unavailable
  (no silent fallback), and provider stop/restart/disposal cleans up scopes,
  context bindings, and processed resources. OS sandbox backends wrap child
  processes with platform-specific fail-closed behavior.
- Plugin lifecycle failures dispose owned scopes/effects/resources;
  `run_code`/advanced adapters require explicit execution policy/approval and
  stay behind external process boundaries rather than executing model code in
  the main Lisp process.

**Evidence:** `t/plugins/security-review-tests.lisp` (plugin-contributed tool
requires handler/permission/approval and executes through guarded pipeline),
`t/tools/tools-pipeline-tests.lisp`, `t/tools/tools-security-tests.lisp`,
`t/tools` permission/approval/sandbox tests, `t/execution/m32-isolation-tests.lisp`,
`t/execution/security-execution-conformance-tests.lisp`,
`t/plugins/security-execution-plugin-tests.lisp`,
`t/plugins/tools-integration-plugin-tests.lisp`,
`t/kernel/lifecycle-fault-injection-tests.lisp`, and provider/transport
credential/redaction tests.

## 3. Verification matrix

| Surface | Focused tests / suites |
| --- | --- |
| Protected services | `:ailh-security-review`, `:ailh-loader`, `:ailh-boot`, `:ailh-security-execution-plugins` |
| External plugin trust | `:ailh-security-review`, `:ailh-boot`, `:ailh-loader`, `:ailh-security-execution-plugins` |
| Manifest parsing safety | `:ailh-security-review`, `:ailh-loader` |
| Secret redaction | `:ailh-security-review`, control/services/CLI dump tests, provider credential/transport tests |
| Profile overrides | `:ailh-security-review`, `:ailh-boot`, management profile composition tests |
| Tool/execution boundaries | `:ailh-security-review`, `:ailh-tools`, `:ailh-tools-integration-plugins`, `:ailh-security-execution-conformance`, `:ailh-lifecycle-faults` |

All security tests are deterministic and offline; live provider/MCP checks
remain opt-in and are not part of the default quality gate. The full quality
gate (`./scripts/check.sh`) must pass with zero compiler warnings before a
security-relevant change is complete.

## 4. Residual risks and out of scope

- **In-process plugin code is trusted code.** Loading an external plugin loads
  an ASDF system and Lisp factory in the host process; it can call internal
  functions or mutate Lisp state with host privileges. `:trusted-plugins`,
  manifest permissions, and protected contracts protect contract-level
  provisioning, not arbitrary malicious Lisp. Do not load untrusted plugins
  without OS/container-level isolation and code review.
- **No plugin store signatures, marketplace verification, or supply-chain
  attestation.** Plugin management is local copy/manifest based; operators are
  responsible for plugin provenance and file permissions.
- **Profile composition is explicit plugin rows only.** Flat composition
  keys are rejected by schema; canonical `:configuration`/`:bundles`/`:plugins`
  sections and profile `:governance (:trusted-plugins ...)` are authoritative. Loading any explicit external
  plugin still executes trusted ASDF plugin code; review plugin provenance
  before installation.
- **Redaction is schema/heuristic based at known output boundaries.** Known
  schema secrets and `:headers`/`:environment` collections are redacted, but a
  custom plugin config containing an undocumented secret key value or an
  arbitrary string inside a non-secret field may not be detected. Plugins
  should mark secrets in config schemas and avoid placing secrets in arbitrary
  diagnostics. Profiles should use credential references and protected files.
- **OS/network sandboxing is best effort.** Child-process sandbox backends vary
  by platform and may be unavailable (fail closed); in-process tool handlers
  retain host Lisp privileges; network isolation is policy-based and not a
  kernel-enforced firewall.
- **MCP/LSP servers and external tools are separate processes with their own
  trust and credential handling.** Environment values/headers are redacted in
  dumps, but MCP/LSP servers can access their own configured commands,
  network, and credentials; run only trusted server commands and wrappers.
- **Control/ACP/SDK local auth is local-trust oriented.** Control HTTP/TCP is
  loopback/local-token oriented; remote multi-user TLS/authorization and
  signatures/remote capabilities remain out of scope (RFC-0012 future work).
- **Future production isolation (RFC-0030) is not implemented yet.** RFC-0030
  plans explicit isolation levels (logical Context/Scope through OS processes,
  sandboxes/containers, and VMs/microVMs) and trust boundaries; the current
  implementation remains an in-process trusted-plugin runtime with best-effort
  child-process sandboxing, so untrusted code requires external OS isolation
  until `ailh-isolation` lands.

## 5. Security review checklist for changes

1. Identify affected trust boundary (manifest/profile reading, composition,
   protected service provisioning, tool pipeline, execution provider,
   diagnostics/dump).
2. Keep untrusted data out of evaluation, shell interpolation, and raw error
   echoes; bind `*read-eval* nil` for S-expression parsing and bound input.
3. Preserve protected-service checks on all registration paths; do not add a
   bypass helper, scope overlay, or direct registry path that skips trusted/
   permission/contract validation.
4. Require explicit profile `:governance (:trusted-plugins ...)` and manifest permission for new
   protected contracts; update the canonical source catalog
   `src/boot/service-contract-catalog*.lisp`, regenerate `service-contracts.sexp`
   with `./scripts/contract-matrix.sh --write`, and update inventory/boot
   validation consistently.
5. Redact any new secret field/collection at every dump/inspect/diagnostic
   surface, while keeping runtime config usable; never log raw credentials.
6. Route tool/execution work through the guarded pipeline and execution
   service; fail closed on uncertain policy, unavailable sandbox/backend, or
   missing handler/permission/approval.
7. Add focused offline tests (including adversarial/misconfigured cases) and
   update this document plus affected architecture/configuration/user/roadmap
   documentation.
