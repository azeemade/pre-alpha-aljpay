#!/usr/bin/env bash
# Git pre-push hook body (called by lefthook with the push's refs on stdin).
#
# Git writes one line per ref being pushed:
#   <local ref> <local sha> <remote ref> <remote sha>
#
# For tags it runs check-tag.sh. For branches it works out which package
# folders changed and runs their tests; a change to spec/ or conformance/
# runs every package's tests, because every SDK depends on them.
set -euo pipefail

root=$(git rev-parse --show-toplevel)
readonly ZERO=0000000000000000000000000000000000000000
readonly PACKAGES=(php go mcp rust)

changed=""

while read -r local_ref local_sha remote_ref remote_sha; do
  [[ -n "${local_ref:-}" ]] || continue

  # Deleting a remote ref pushes the zero sha; nothing to check.
  [[ "$local_sha" != "$ZERO" ]] || continue

  case "$remote_ref" in
    refs/tags/*)
      "$root/scripts/check-tag.sh" "$remote_ref"
      continue
      ;;
    refs/heads/main)
      echo "✖ Pushing to main is not allowed; open a pull request." >&2
      exit 1
      ;;
  esac

  if [[ "$remote_sha" == "$ZERO" ]]; then
    # New branch: compare with where it left main.
    base=$(git merge-base "$local_sha" origin/main 2>/dev/null || git rev-list --max-parents=0 "$local_sha" | tail -n 1)
  else
    base=$remote_sha
  fi
  changed+=$'\n'$(git diff --name-only "$base" "$local_sha")
done

[[ -n "${changed//[$'\n ']/}" ]] || exit 0

run_all=false
if grep -qE '^(spec|conformance)/' <<<"$changed"; then
  run_all=true
fi

for pkg in "${PACKAGES[@]}"; do
  if [[ "$run_all" == true ]] || grep -q "^$pkg/" <<<"$changed"; then
    echo "→ Running $pkg tests"
    "$root/scripts/check-folder.sh" "$pkg" test
  fi
done
