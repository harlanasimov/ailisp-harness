# Contributing to AILisp Harness

Thanks for contributing to AILisp Harness. Please read
[README.md](README.md), [docs/developer-guide.md](docs/developer-guide.md),
and [RFC-0000](docs/rfcs/RFC-0000-lisp-engineering-standard.md) before making
changes.

## Development setup

- Primary implementation: SBCL (tested with 2.6.11), ASDF, and Quicklisp with
  FiveAM for tests.
- Load systems from the repository root with `asdf:load-asd`; do not install or
  modify global Quicklisp, SBCL, or Emacs configuration for project work.
- Keep changes focused on one bounded feature or fix and read existing modules,
  tests, and docs first.

## Code and test conventions

- Follow RFC-0000: lowercase kebab-case file/system/package names, explicit
  package exports, CLOS/generic functions for extension points, structured
  conditions, and docstrings on public APIs.
- Tests live in `t/` and are registered in `ailh-tests.asd` and
  `t/suite.lisp`. Keep tests deterministic, offline by default, independent,
  and clean up temporary files, processes, and dynamic state.
- Add focused tests for behavior changes, including error, policy, and edge
  cases. Do not chase coverage with trivial assertions.
- Never commit credentials, tokens, or secrets. Profiles contain credential
  references only.
- Update documentation when public interfaces, CLI behavior, profile formats,
  protocols, session formats, or user workflows change. Keep `README.md` and
  `README.zh.md` synchronized and run `./scripts/check-docs.sh`.

## Validation

Run the smallest relevant check while iterating, then the full quality gate
before submitting:

```sh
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
