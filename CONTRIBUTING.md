# Contributing to AILisp Harness

Thanks for contributing to AILisp Harness. Please read
[README.md](README.md), [docs/developer-guide.md](docs/developer-guide.md),
and [RFC-0000](docs/rfcs/RFC-0000.md) before making
changes.

## Development setup

- Primary implementation: SBCL (tested with 2.6.11), ASDF, and Qlot-managed
  project dependencies (Clingon and FiveAM). Run `qlot install` before building,
  testing, or running the CLI.
- Load systems from the repository root with `asdf:load-asd`; do not install or
  modify global Quicklisp, SBCL, or Emacs configuration for project work.
- Keep changes focused on one bounded feature or fix and read existing modules,
  tests, and docs first.

## Code and test conventions

- Follow RFC-0000: lowercase kebab-case file/system/package names, explicit
  package exports, CLOS/generic functions for extension points, structured
  conditions, and docstrings on public APIs.
- New modules keep the documented `protocol.lisp`, `model.lisp`,
  `conditions.lisp`, `validation.lisp`, `runtime.lisp`, `adapters.lisp`,
  `tests/`, and `docs/` structure demonstrated by `src/example/`
  (`ailh-example`) and the
  [Core Plugin Template](docs/core-plugin-template.md). The package boundary
  must be declared in `package.lisp`, assigned to a target layer in
  `t/architecture/package-graph-tests.lisp`, and documented in
  `docs/architecture.md`, `docs/developer-guide.md`, and
  `docs/package-dependencies.md`; compliance tests in
  `t/architecture/compliance-tests.lisp` enforce the boundaries.
- Tests live under module directories in `t/`, with shared helpers in
  `t/support/` and deterministic fixtures in `t/fixtures/`. Register test files
  in the matching `:module` in `ailh-tests.asd` and suites in `t/suite.lisp`.
  Keep tests deterministic, offline by default, independent, and clean up
  temporary files, processes, and dynamic state. Property, portability, and
  stress suites live in `t/property/`, `t/portability/`, and `t/stress/`.
- Add focused tests for behavior changes, including error, policy, and edge
  cases. Do not chase coverage with trivial assertions.
- Never commit credentials, tokens, or secrets. Profiles contain credential
  references only.
- Update documentation when public interfaces, CLI behavior, profile formats,
  protocols, session formats, or user workflows change. Keep `README.md`
  synchronized with the detailed docs and run `./scripts/check-docs.sh`.

## Validation

Run the smallest relevant check while iterating, then the full quality gate
before submitting:

```sh
qlot install
./scripts/run-tests.sh
./scripts/check-docs.sh
./scripts/check.sh
```

`./scripts/check.sh` must pass with zero compiler warnings and no failing
tests. Optional live-provider, network, or credential-dependent checks must
stay opt-in and must not be enabled by default.

## Submitting changes

- Use clear commit messages describing the change and its validation.
- Include tests and documentation updates in the same change.
- Report known limitations, skipped opt-in checks, and unresolved issues in the
  pull request or commit description.
- By contributing, you agree that your contributions are licensed under the
  GNU Affero General Public License v3.0 only; see [LICENSE](LICENSE).
