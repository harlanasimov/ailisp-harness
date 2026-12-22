# Developer Guide

[English](developer-guide.md) | [中文](developer-guide.zh.md)

This guide is for contributors who read, debug, or modify AILisp Harness.
For user-facing CLI/profile workflows, see [User Guide](user-guide.md).
For subsystem boundaries and RFC mappings, see [Architecture](architecture.md)
and [Architecture Decisions](architecture-decisions.md).

## Development environment

- SBCL 2.6.11 and ASDF 3.3.1 in the repository reference environment.
- Quicklisp and FiveAM for tests.
- Git and `curl`; Emacs, release, coverage, and documentation checks may have
  additional optional tools.

Load the repository systems:

```sh
sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(asdf:load-asd (truename "ailh.asd"))' \
  --eval '(asdf:load-asd (truename "ailh-tests.asd"))' \
  --eval '(asdf:load-system "ailh")'
```

## Repository map

- `src/<component>/`: Common Lisp implementation.
- `tests/`: FiveAM suites and deterministic fixtures.
- `scripts/`: CLI wrapper and quality gates.
- `emacs/`: Emacs Lisp interface and ERT tests.
- `profiles/`: profile templates.
- `examples/` and `plugins/`: integration and plugin examples.
- `docs/`: architecture, guides, acceptance, and operations documents.
- Root `ailh*.asd`: ASDF systems.
- `AGENTS.md`: repository engineering constraints.

Before editing, locate the public package/API, ASDF component, neighboring
implementation, existing tests, and affected documentation.

## Layering

Keep the kernel capability-free. Common Lisp modules should flow through explicit
interfaces and contexts rather than hidden mutable globals:

```text
kernel/platform/config/json/transport
  -> provider/LLM/agent/context/tool/security/execution
  -> session/persistence/runtime
  -> services/control/CLI/protocol/integrations
```

Use the component `.asd` files as the source of truth for dependencies. Do not
introduce reverse or circular ASDF dependencies. Separate agent logic, concrete
providers, tool definitions, tool execution, and session state.

## Code conventions

- Use one explicit package per module and export only the public API.
- Qualify cross-module symbols instead of relying on accidental exports.
- Follow existing CLOS, Generic Function, condition, and naming conventions.
- Add new files to the correct ASDF system and test-only dependencies to
  `ailh-tests`.
- Use `unwind-protect` for streams, files, processes, locks, and other
  resources.
- Treat model output, tool arguments/results, MCP/LSP messages, profiles,
  attachments, URLs, and environment input as untrusted.
- Tool calls must use the centralized guarded pipeline.
- Never execute arbitrary model-generated code in the main Lisp process.
- S-expression input should disable `*read-eval*`, reject trailing data, and
  enforce bounded input.

## Common change locations

| Area | Typical location |
| --- | --- |
| Kernel/plugin lifecycle | `src/kernel/`, `ailh.asd` |
| Providers, model protocol, streaming, routing | `src/llm/`, `src/providers/` |
| Agent loop and lifecycle | `src/agent/`, `src/agent-lifecycle/` |
| Tools and built-ins | `src/tools/`, `src/builtins/` |
| Security and execution backends | `src/security/`, `src/execution-core/`, `src/execution-adapters/` |
| Sessions and persistence | `src/session/`, `src/persistence/` |
| Orchestration | `src/orchestration/` |
| CLI/control/protocol/transport | `src/cli/`, `src/control/`, `src/protocols/`, `src/transport/` |
| MCP/LSP/attachments | `src/integrations/`, `src/attachments/` |
| Configuration | `src/config/`, `src/services/`, `profiles/` |
| Telemetry/observability | `src/telemetry/`, `src/observability/` |
| Emacs interface | `emacs/` |

## Tests

Run the FiveAM suite:

```sh
./scripts/run-tests.sh
```

Register new test files in `ailh-tests.asd` and new suites in `tests/suite.lisp`.
Tests should be deterministic and offline, cover normal/error/bounds/security
behavior, restore shared state, clean temporary resources, and terminate
spawned processes.

Live-provider and credential-dependent tests must remain opt-in.

## Iteration and debugging

Useful focused gates:

```sh
./scripts/check-acceptance.sh
./scripts/check-emacs.sh
./scripts/check-docs.sh
./scripts/check-coverage.sh
./scripts/check-release.sh
```

For runtime/code changes, finish with `./scripts/check.sh`. Distinguish ASDF/
package failures, compiler warnings, FiveAM failures/skips, CLI/protocol
integration failures, documentation failures, benchmark/coverage failures, and
release environment failures.

Do not hide root causes with broad `handler-case` or success-shaped fallbacks.
Signal structured conditions with sufficient context.

## Documentation and compatibility

Update directly related docs for public interfaces, CLI flags, profiles,
control/ACP/SDK protocols, session formats, event schemas, or workflows.
Keep `README.md` and `README.zh.md` synchronized and run
`./scripts/check-docs.sh` after README changes.

Compatibility surfaces require versioning/migration or explicit negotiation for
intentional breaking changes. Cross-cutting proposals belong in `docs/rfcs/`.

## Pre-commit checklist

- Target module, neighboring implementation, tests, and docs reviewed.
- ASDF/package/dependency direction correct.
- Focused tests added for meaningful behavior.
- Clean compilation; no new warnings.
- Minimum relevant gate and `./scripts/check.sh` run where applicable.
- `git diff --check` and final diff reviewed.
- Temporary files, artifacts, secrets, and unrelated changes removed.
- Test results, skips, failures, limitations, and follow-up work reported.

Repository-wide engineering constraints are in [AGENTS.md](../AGENTS.md).
The Chinese version is [developer-guide.zh.md](developer-guide.zh.md).
