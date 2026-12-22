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

### Changed

- Renamed the standard test directory from `tests/` to RFC-0000's `t/` and
  updated `ailh-tests`, test fixtures, scripts, and documentation.
- Every production ASDF system now exposes an ASDF `test-op` that delegates to
  the `ailh-tests` suite.

## [0.2.0] - 2026-12-23

- Release `M35` orchestration and workflow core decomposition.
- See [docs/release-notes.md](docs/release-notes.md) for the complete release
  history and verification baseline.
