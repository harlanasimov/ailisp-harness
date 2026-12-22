# AILisp Harness — Engineering Agent Guide

## Mission

Build and maintain a production-oriented, Lisp-native AI Agent Harness with
Common Lisp and SBCL: a small plugin kernel, provider-independent model
gateway, guarded tool execution, durable sessions, and an extensible runtime —
not a thin wrapper around an LLM API.

The system provides:

- Plugin-based runtime architecture
- LLM provider abstraction
- Agent execution loop
- Tool calling and execution
- Session persistence and replay
- Skills and workflow support
- Subagent orchestration
- Runtime introspection and dynamic extension
- Emacs-native development and control interface

## Read Before Changing

- Architecture and layering: `docs/architecture.md`
- Decisions and tradeoffs: `docs/architecture-decisions.md`
- Bilingual RFCs and terminology: `docs/rfcs/README.md`,
  `docs/rfcs/glossary.md`
- User-facing contracts and workflows: `README.md`, `README.zh.md`,
  `docs/user-guide.md`, `docs/acceptance.md`
- Scope and release status: `docs/roadmap.md`, `docs/release-notes.md`,
  `VERSION`
- Existing implementation and tests in the target module

Inspect the existing code, tests, and documentation before editing. Prefer the
code as the source of truth when documentation has drifted, and fix the
documentation as part of the change.

## Architecture and Design Rules

- Keep the Kernel small and capability-free: it must not know about agents,
  LLM providers, tools, sessions, or workflows.
- Implement capabilities as plugins or layered modules built on kernel
  interfaces.
- Separate interfaces from implementations; separate agent logic from LLM
  providers; separate tool definitions from tool execution; separate session
  state from agent state.
- Prefer explicit dependency injection through contexts over global registries
  and mutable global state.
- Use CLOS classes, conditions, and Generic Functions as stable, inspectable
  extension points.
- Preserve one-way dependency flow between ASDF systems; do not build a
  monolithic application or introduce circular dependencies.
- Preserve existing behavior unless the task explicitly changes it. Keep
  changes focused and avoid rewriting unrelated modules.
- Treat CLI flags, profile formats, control protocols, ACP/SDK JSON-RPC
  schemas, session files, and event schemas as compatibility surfaces.
  Breaking changes require versioning/migration and documented rationale.

## Common Lisp, ASDF, and Code Style

- Common Lisp is the primary implementation language; SBCL is the primary
  target runtime. Keep public interfaces portable where practical and avoid
  unnecessary SBCL-specific shortcuts.
- Use ASDF for systems and components. Add new files explicitly to the correct
  `.asd` system, keep test-only dependencies in `ailh-tests`, and
  justify any new dependency.
- Avoid Python and Node.js as core runtime dependencies. External programs may
  be used as isolated tools when justified and must have bounded input/output,
  timeouts, and error handling.
- Use one explicit package per module (`defpackage` with `#:` uninterned
  symbols), export only the public API, and qualify cross-module symbols
  instead of relying on accidental exports.
- Follow existing naming conventions: lowercase kebab-case singular class nouns, `make-...`, `...-p`,
  `*special*`, `+constant+`, and `with-...`; prefer descriptive names over
  abbreviations.
- Use Generic Functions for extensible behavior; document public package,
  class, condition, function, and generic-function contracts with docstrings
  and `:documentation`.
- Signal structured conditions (normally derived from the module or
  `harness-error` hierarchy) with useful `:report` output and context. Do not
  silently swallow errors; use `handler-case`/`handler-bind` only at explicit
  boundaries, and provide restarts where callers can reasonably recover.
- Use `unwind-protect` to close streams, files, processes, locks, and other
  resources. Avoid hidden side effects and leaked subprocesses.
- Use special variables only for intentional dynamic binding, restore them
  correctly, and never use them as hidden global state. Protect shared mutable
  state with explicit synchronization.
- Keep functions small, readable, and testable. Use macros only for meaningful
  syntax abstractions; avoid custom reader macros and excessive abstraction.
- Use safe parsers and explicit serialization. For S-expression files, bind
  `*read-eval* nil`, reject trailing data, and bound input size; never call
  `eval` or execute arbitrary code on untrusted data. Use UIOP for pathnames
  and subprocesses, use explicit `:external-format :utf-8` for text I/O, and
  never build shell commands by concatenating untrusted strings.
- Prefer readability over premature optimization. Add type declarations or
  implementation-specific optimizations only when justified by measurements.

## Harness Runtime Invariants

- **Agent loop:** Keep model/tool loops explicit, evented, and bounded by turn,
  token, time, and output limits. Honor cancellation, approval, and policy
  checks at defined boundaries; preserve deterministic replay and recovery
  semantics.
- **Model gateway:** Keep messages, content blocks, stream events, and provider
  errors provider-neutral in core layers. Keep provider payloads, credential
  resolution, capability catalogs, routing, and fallback in provider modules.
  Streaming must be incremental, bounded, cancelable, and normalize timeouts,
  retries, and errors.
- **Tool execution:** Definitions are separate from execution. All tool calls
  must pass through the centralized guarded pipeline enforcing permissions,
  approvals, sandbox policy, audit, and output bounds. Validate and coerce
  arguments before execution, fail closed when policy is uncertain, and never
  bypass the pipeline from built-ins or integrations.
- **Sessions:** Keep durable session state separate from agent state. Persist
  through store/journal APIs, preserve projection/search/export/fork/replay
  behavior, and add serialization versions and migrations when formats change.
- **Plugins and integrations:** Respect explicit plugin lifecycle transitions,
  dependency/version checks, and transactional start/stop cleanup. MCP, LSP,
  PTY, browser/computer-use, worktree, and `run_code` boundaries must supervise
  external processes, bound I/O, enforce timeouts, and clean up on failure.
- **Configuration:** Validate profiles and layered configuration explicitly;
  document precedence and defaults. Configuration must not contain secrets or
  silently change behavior across layers.
- **Observability:** Emit structured events, diagnostics, and error codes
  through injected interfaces. Do not add ad hoc global logging or mutate
  observability state outside the existing context/event boundaries.

## Security and Untrusted Input

- Never hardcode or commit API keys, credentials, tokens, or secrets. Profiles
  contain credential references only; logs, diagnostics, errors, and session
  artifacts must redact sensitive values.
- Treat model output, tool arguments/results, MCP/LSP messages, uploaded files,
  URLs, profiles, and environment input as untrusted data. Validate schemas,
  types, sizes, and paths.
- Do not execute arbitrary LLM-generated code in the main Lisp process.
  `run_code` and similar features must stay behind sandboxed execution
  boundaries with explicit policy and approval.
- Require explicit tool permissions and approval for high-risk actions. Enforce
  filesystem, network, and process-execution boundaries; fail closed on
  uncertain or invalid policy.
- Do not modify user-global Emacs, SBCL, or Quicklisp configuration. Use
  repository-local scripts, profiles, and environment variables.

## Testing and Quality Gates

- Every behavior change must include focused tests that would fail without the
  change and cover relevant edge, error, policy, and security cases. Prefer
  extending existing test files and suites.
- Register new test files in their module directory in `t/`, the matching
  `:module` in `ailh-tests.asd`, and new suites in `t/suite.lisp`. Shared test
  helpers belong in `t/support/`. Keep tests deterministic and offline by
  default: use local mocks, loopback servers, and fixtures rather than external
  network or real credentials.
- Keep tests independent and order-free. Restore dynamic/global state, remove
  temporary directories/files, terminate spawned processes, and use timeouts to
  avoid hangs.
- Optional live-provider, network, market-data, or credential-dependent checks
  must remain opt-in, print clear cost/scope warnings, and skip cleanly when
  gates are absent. Never put live checks in the default quality gate.
- Never claim tests passed without executing them. Report compiler warnings,
  failures, skips, and unresolved TODOs honestly. Zero compiler warnings is the
  baseline.
- Use the smallest command covering the change while iterating; run
  `./scripts/check.sh` before considering code/runtime changes complete.

Useful commands:

- `./scripts/run-tests.sh` — full FiveAM suite
- `./scripts/check-acceptance.sh` — focused end-to-end acceptance suite
- `./scripts/check-docs.sh` — README.md/README.zh.md structure, code-block, and
  relative-link consistency; required after changing either README
- `./scripts/check-emacs.sh`, `./scripts/bench.sh`,
  `./scripts/check-coverage.sh`, `./scripts/check-release.sh` — focused gates
- `./scripts/check-live-acceptance.sh --dry-run` and
  `./scripts/check-market-mcp.sh --help` — optional diagnostics; do not run
  live calls unless explicitly requested and configured with user credentials
- `./scripts/check.sh` — full quality gate: clean compilation, FiveAM tests,
  Emacs checks, CLI smoke checks, documentation consistency, benchmark,
  coverage, and reproducible release smoke

The coverage threshold is a floor, not a target. Add tests for meaningful
behavior rather than trivial accessors or constants.

## Documentation and Compatibility

- Update documentation in the same change when public interfaces, CLI behavior,
  profile formats, protocols, session formats, or user workflows change.
- Record durable architecture/layering/lifecycle decisions in
  `docs/architecture.md` and, for significant tradeoffs, an ADR in
  `docs/architecture-decisions.md`.
- Design proposals and cross-cutting protocol/semantic changes belong in
  `docs/rfcs/` as paired English `.md` and Chinese `.zh.md` documents; use
  `docs/rfcs/glossary.md` for canonical terminology and update
  `docs/rfcs/README.md` when adding an RFC.
- Keep `README.md` and `README.zh.md` concise, aligned, and in sync whenever
  user-facing CLI, profile, script, workflow, or documentation behavior
  changes. Run `./scripts/check-docs.sh` after editing either file.
- Put detailed user, acceptance, error-code, observability, performance,
  roadmap, and release information in the corresponding `docs/*.md` files
  rather than duplicating it in the READMEs.
- Preserve compatibility of CLI options, profiles, control/ACP/SDK protocols,
  MCP/LSP integrations, session files, and event schemas. Add migrations or
  versioned negotiation for intentional breaking changes and document them.
- Do not leave stale claims or unverified counts in documentation. Update
  limitations and known issues when behavior or validation changes.

## Workflow

- Implement one bounded feature per task. Inspect existing code, tests, and
  docs first; do not rewrite unrelated modules.
- Prefer root-cause fixes and focused diffs over speculative abstractions or
  broad refactors.
- Do not introduce new dependencies without justification. Install or restore
  dependencies only after manifest changes or missing-dependency failures, and
  keep the core runtime free of unnecessary external dependencies.
- Review `git status` and `git diff` before finishing. Remove temporary files
  and avoid committing build/coverage/session artifacts, secrets, or unrelated
  changes. Never revert user work.
- If requirements are ambiguous in a way that affects public behavior,
  security, or data compatibility, ask before proceeding; otherwise make a
  reasonable local decision and report the rationale.

## Completion Criteria

A task is complete only when:

1. Implementation is finished.
2. Code compiles cleanly with no new warnings.
3. Automated tests have been executed and pass (or exact failures/skips are
   reported).
4. Documentation is updated if required, including synchronized
   `README.md`/`README.zh.md` when user-facing behavior changes.
5. `git diff` has been reviewed and the change set is focused.
6. Limitations and known issues are reported.

## Final Report

For each task, report:

- What was implemented
- Files changed
- Architecture decisions
- Tests executed
- Test results (including warnings, skips, and failures)
- Known limitations and unresolved TODOs
- Suggested next task
