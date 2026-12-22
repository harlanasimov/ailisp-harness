#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$(pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/release-a" "$tmp/release-b" "$tmp/unpack" "$tmp/bin"
a="$(./scripts/build-release.sh "$tmp/release-a")"
b="$(./scripts/build-release.sh "$tmp/release-b")"
digest_a="$(printf '%s\n' "$a" | awk -F'\t' '{print $1}')"
digest_b="$(printf '%s\n' "$b" | awk -F'\t' '{print $1}')"
if [ "$digest_a" != "$digest_b" ]; then
  echo "ERROR: source release archive is not reproducible: $digest_a vs $digest_b" >&2
  exit 1
fi
version="$(tr -d '[:space:]' < VERSION)"
archive="$tmp/release-a/ailisp-harness-$version.tar.gz"
tar -xzf "$archive" -C "$tmp/unpack"
[ -f "$tmp/unpack/ailisp-harness-$version/VERSION" ]
[ -f "$tmp/unpack/ailisp-harness-$version/BUILD-MANIFEST.sexp" ]
[ -f "$tmp/unpack/ailisp-harness-$version/scripts/ailisp-harness" ]
executable="$(./scripts/build-executable.sh "$tmp/bin/ailisp-harness")"
[ -x "$executable" ]
"$executable" version | grep -q "ailisp-harness $version"
"$executable" help | grep -q "Usage:"
"$executable" errors | grep -q "INVALID-REQUEST"
"$executable" capabilities | grep -q "PROTOCOL-VERSION"
"$executable" sessions create release-smoke --session-dir "$tmp/sessions" | grep -q "release-smoke"
"$executable" sessions list --session-dir "$tmp/sessions" | grep -q "release-smoke"
echo "Release checks passed: reproducible archive digest $digest_a; executable smoke tests passed."
