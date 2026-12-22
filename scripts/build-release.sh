#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$(pwd)"
version="$(tr -d '[:space:]' < VERSION)"
release="$(sed -n 's/.*+ailisp-harness-release+ "\([^"]*\)".*/\1/p' src/kernel/version.lisp | head -n 1)"
release="${release:-M24}"
output_dir="${1:-$root/build/release}"
mkdir -p "$output_dir"
output_dir="$(cd "$output_dir" && pwd)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
name="ailisp-harness-$version"
dest="$stage/$name"
mkdir -p "$dest"
# Include tracked and untracked non-ignored files, excluding local tool/build files.
files="$(git ls-files --cached --others --exclude-standard | LC_ALL=C sort | grep -Ev '^(\.vscode/|build/|coverage/)' || true)"
while IFS= read -r file; do
  [ -z "$file" ] && continue
  [ -f "$file" ] || continue
  mkdir -p "$dest/$(dirname "$file")"
  cp -p "$file" "$dest/$file"
done <<<"$files"
{
  printf '(:name "ailisp-harness" :version "%s" :release "%s" :files (' "$version" "$release"
  while IFS= read -r file; do
    [ -z "$file" ] && continue
    printf '"%s" ' "$file"
  done <<<"$files"
  printf '))\n'
} > "$dest/BUILD-MANIFEST.sexp"
# Make every staged file byte/time deterministic before archiving.
find "$dest" -exec touch -t 197001010000.00 {} +
archive="$output_dir/$name.tar.gz"
if command -v gtar >/dev/null 2>&1; then
  LC_ALL=C TZ=UTC gtar --sort=name --mtime='UTC 1970-01-01' \
    --owner=0 --group=0 --numeric-owner --format=gnu \
    -C "$stage" -cf - "$name" | gzip -n > "$archive"
else
  (cd "$stage" && find "$name" -print | LC_ALL=C sort | \
    TZ=UTC tar --format ustar --uid 0 --gid 0 --uname root --gname root \
        -cf - -T -) | gzip -n > "$archive"
fi
if command -v sha256sum >/dev/null 2>&1; then
  digest="$(sha256sum "$archive" | awk '{print $1}')"
else
  digest="$(shasum -a 256 "$archive" | awk '{print $1}')"
fi
printf '%s  %s\n' "$digest" "$(basename "$archive")" > "$archive.sha256"
printf '%s\t%s\n' "$digest" "$archive"
