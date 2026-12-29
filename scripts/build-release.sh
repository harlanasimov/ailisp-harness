#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$(pwd)"
version="$(tr -d '[:space:]' < VERSION)"
license="AGPL-3.0-only"
command -v git >/dev/null 2>&1 || { echo "ERROR: git is required for release metadata." >&2; exit 1; }
git_commit="$(git rev-parse --verify HEAD 2>/dev/null || true)"
if [ -z "$git_commit" ]; then
  echo "ERROR: git commit is required for release metadata." >&2
  exit 1
fi
git_describe="$(git describe --tags --always --dirty 2>/dev/null || true)"
if [ -z "$git_describe" ]; then
  echo "ERROR: git describe is required for release metadata." >&2
  exit 1
fi
if [ -z "$(git status --porcelain --untracked-files=normal)" ]; then
  git_dirty="nil"
else
  git_dirty="t"
fi
command -v sbcl >/dev/null 2>&1 || { echo "ERROR: sbcl is required for release metadata." >&2; exit 1; }
command -v qlot >/dev/null 2>&1 || { echo "ERROR: qlot is required for release metadata." >&2; exit 1; }
if ! lisp_info="$(qlot exec sbcl --noinform --non-interactive \
  --eval '(require :asdf)' \
  --eval '(let ((fiveam (asdf:find-system "fiveam" nil))
                (clingon (asdf:find-system "clingon" nil)))
            (format t "~A~C~A~C~A~C~A~C~A~%"
                    (lisp-implementation-type) #\Tab
                    (lisp-implementation-version) #\Tab
                    (asdf:asdf-version) #\Tab
                    (if fiveam (or (asdf:component-version fiveam) "unknown") "missing") #\Tab
                    (if clingon (or (asdf:component-version clingon) "unknown") "missing")))' 2>/dev/null | tail -n 1)"; then
  echo "ERROR: failed to query SBCL/ASDF release metadata." >&2
  exit 1
fi
IFS=$'\t' read -r lisp_implementation lisp_version asdf_version fiveam_version clingon_version <<<"$lisp_info"
if [ -z "$lisp_implementation" ] || [ -z "$lisp_version" ] || [ -z "$asdf_version" ]; then
  echo "ERROR: incomplete SBCL/ASDF release metadata." >&2
  exit 1
fi
if [ -z "$fiveam_version" ] || [ "$fiveam_version" = "missing" ]; then
  echo "ERROR: FiveAM dependency version is required for release metadata (run qlot install)." >&2
  exit 1
fi
if [ -z "$clingon_version" ] || [ "$clingon_version" = "missing" ]; then
  echo "ERROR: Clingon dependency version is required for release metadata (run qlot install)." >&2
  exit 1
fi
target_platform="$(uname -s 2>/dev/null | tr '[:upper:]' '[:lower:]')-$(uname -m 2>/dev/null)"
target_platform="${target_platform:-unknown}"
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
  printf '(:name "ailisp-harness"\n'
  printf ' :version "%s"\n' "$version"
  printf ' :license "%s"\n' "$license"
  printf ' :git-commit "%s"\n' "$git_commit"
  printf ' :git-describe "%s"\n' "$git_describe"
  printf ' :git-dirty %s\n' "$git_dirty"
  printf ' :lisp-implementation "%s"\n' "$lisp_implementation"
  printf ' :lisp-version "%s"\n' "$lisp_version"
  printf ' :asdf-version "%s"\n' "$asdf_version"
  printf ' :dependencies (("fiveam" "%s") ("clingon" "%s"))\n' "$fiveam_version" "$clingon_version"
  printf ' :build-configuration (:mode "source-archive" :script "scripts/build-release.sh" :entry-system "ailh" :exclude (".vscode/" "build/" "coverage/"))\n'
  printf ' :target-platform "%s"\n' "$target_platform"
  printf ' :files ('
  while IFS= read -r file; do
    [ -z "$file" ] && continue
    printf '"%s" ' "$file"
  done <<<"$files"
  printf '))\n'
} > "$dest/BUILD-MANIFEST.sexp"
# Make every staged file byte/time deterministic before archiving.
find "$dest" -exec touch -t 197001010000.00 {} +
archive="$output_dir/$name.tar.gz"
tar_bin="tar"
if command -v gtar >/dev/null 2>&1; then
  tar_bin="gtar"
fi
case "$("$tar_bin" --version 2>/dev/null || true)" in
  *GNU*)
    LC_ALL=C TZ=UTC "$tar_bin" --sort=name --mtime='UTC 1970-01-01' \
      --owner=0 --group=0 --numeric-owner --format=gnu \
      -C "$stage" -cf - "$name" | gzip -n > "$archive"
    ;;
  *)
    (cd "$stage" && find "$name" -print | LC_ALL=C sort | \
      TZ=UTC "$tar_bin" --format ustar --uid 0 --gid 0 --uname root --gname root \
          -cf - -T -) | gzip -n > "$archive"
    ;;
esac
if command -v sha256sum >/dev/null 2>&1; then
  digest="$(sha256sum "$archive" | awk '{print $1}')"
else
  digest="$(shasum -a 256 "$archive" | awk '{print $1}')"
fi
printf '%s  %s\n' "$digest" "$(basename "$archive")" > "$archive.sha256"
printf '%s\t%s\n' "$digest" "$archive"
