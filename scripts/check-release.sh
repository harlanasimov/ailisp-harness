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
unpacked="$tmp/unpack/ailisp-harness-$version"
manifest="$unpacked/BUILD-MANIFEST.sexp"
[ -f "$unpacked/VERSION" ]
[ -f "$manifest" ]
[ -f "$unpacked/scripts/ailisp-harness" ]
for field in ':name' ':version' ':license' ':git-commit' ':git-describe' ':git-dirty' \
             ':lisp-implementation' ':lisp-version' ':asdf-version' ':dependencies' \
             ':build-configuration' ':target-platform' ':files'; do
  if ! grep -Fq "$field" "$manifest"; then
    echo "ERROR: BUILD-MANIFEST.sexp is missing $field." >&2
    exit 1
  fi
done
grep -Fq ':name "ailisp-harness"' "$manifest" || { echo "ERROR: unexpected manifest name." >&2; exit 1; }
grep -Fq ":version \"$version\"" "$manifest" || { echo "ERROR: manifest version does not match VERSION." >&2; exit 1; }
grep -Fq ':license "AGPL-3.0-only"' "$manifest" || { echo "ERROR: manifest license mismatch." >&2; exit 1; }
if grep -Fq ':git-commit "unknown"' "$manifest"; then
  echo "ERROR: manifest is missing a real git commit." >&2
  exit 1
fi
expected_describe="$(git describe --tags --always --dirty)"
grep -Fq ":git-describe \"$expected_describe\"" "$manifest" || {
  echo "ERROR: manifest git-describe does not match git describe." >&2
  exit 1
}
if ! grep -Eq ':git-dirty (t|nil)$' "$manifest"; then
  echo "ERROR: manifest git-dirty must be t or nil." >&2
  exit 1
fi
if ! grep -Eq ':target-platform "[^"]+"' "$manifest"; then
  echo "ERROR: manifest is missing target platform." >&2
  exit 1
fi
executable="$(./scripts/build-executable.sh "$tmp/bin/ailisp-harness")"
[ -x "$executable" ]
version_output="$("$executable" version)"
printf '%s\n' "$version_output" | grep -q "ailisp-harness $version"
printf '%s\n' "$version_output" | grep -q "commit $expected_describe"
if printf '%s\n' "$version_output" | grep -q 'release M'; then
  echo "ERROR: executable version output still reports a milestone release." >&2
  exit 1
fi
help_output="$("$executable" help)"
printf '%s\n' "$help_output" | grep -q "Usage:"
errors_output="$("$executable" errors)"
printf '%s\n' "$errors_output" | grep -q "INVALID-REQUEST"
capabilities_output="$("$executable" capabilities)"
printf '%s\n' "$capabilities_output" | grep -q "PROTOCOL-VERSION"
session_create_output="$("$executable" sessions create release-smoke \
  --session-dir "$tmp/sessions")"
printf '%s\n' "$session_create_output" | grep -q "release-smoke"
session_list_output="$("$executable" sessions list --session-dir "$tmp/sessions")"
printf '%s\n' "$session_list_output" | grep -q "release-smoke"
echo "Release checks passed: reproducible archive digest $digest_a; executable smoke tests passed."
