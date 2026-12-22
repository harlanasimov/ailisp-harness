# Changelog

All notable changes to AILisp Harness are documented in this file.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and the project uses Semantic Versioning. Detailed release notes live in
[docs/release-notes.md](docs/release-notes.md).

## [Unreleased]

### Added

- Added the GNU Affero General Public License v3.0 (`LICENSE`) and aligned all
  ASDF systems on the `AGPL-3.0-only` license identifier.
- Added repository contribution, code-of-conduct, and editor configuration
  files (`CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `.editorconfig`).
- Added Git commit, Lisp implementation/version, ASDF version, dependency
  version, build configuration, and target platform metadata to the
  reproducible release manifest.
- Added documentation strings for all exported hand-written functions, classes,
  conditions, and non-accessor generic functions; generated slot accessors are
  covered by the documented exception.
- Documented RFC-0000 naming exceptions in `docs/naming-exceptions.md`.
- Added an exported-symbol naming compliance test.
- Added CLOS host runtime and TCP socket adapter protocols with native SBCL
  implementations, recording mock adapters, native compatibility tests, and
  mock implementation tests.

### Changed

- Renamed the standard test directory from `tests/` to RFC-0000's `t/` and
  updated `ailh-tests`, test fixtures, scripts, and documentation.
- Every production ASDF system now exposes an ASDF `test-op` that delegates to
  the `ailh-tests` suite.
- Unified public symbol naming on RFC-0000: removed angle brackets from CLOS
  classes/structures, renamed conversion helpers from `->` to `-to-`, renamed
  internal status keywords to kebab-case, and renamed `%`-prefixed defstruct
  names to kebab-case.
- Centralized `sb-ext`, `sb-sys`, `sb-posix`, `sb-thread`, `sb-unix`, and
  `sb-bsd-sockets` usage in `src/kernel/platform/native-runtime.lisp` and
  `src/foundation/transport/native-socket.lisp`; core modules, control
  transports, tools, CLI, and scripts now use portable adapters/facades.
- Resolved symbol collisions by renaming `plugin-info` to `make-plugin-info`,
  `kernel-snapshot` to `make-kernel-snapshot`, `task-result` to
  `task-result-of`, `inbox-record` to `find-inbox-record`,
  `side-effect-record` to `find-side-effect-record`, `native-platform` to
  `default-native-platform`, `agent-group-member` to `find-agent-group-member`,
  `orchestration-session-state` to `orchestration-session-state-for`, and the
  runtime capability accessor to `runtime-capability-registry-of`; renamed
  colliding classes to `agent-inbox-queue`, `agent-trace-log`, `agent-hook-set`,
  `context-controller`, and `runtime-configuration` (keeping the
  `runtime-config` accessor and profile keyword).

## [0.2.0] - 2026-12-23

- Release `M35` orchestration and workflow core decomposition.
- See [docs/release-notes.md](docs/release-notes.md) for the complete release
  history and verification baseline.
