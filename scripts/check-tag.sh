#!/usr/bin/env bash
# Checks that a release tag follows HANDOVER.md section 5.3.
#
# Usage:
#   scripts/check-tag.sh <tag>              # format check only
#   scripts/check-tag.sh --strict <tag>     # also: annotated, on main, version matches the package
#
# Exits 0 when the tag is valid, 1 otherwise.
set -euo pipefail
export LC_ALL=C

readonly NUM='(0|[1-9][0-9]*)'
readonly PATTERN="^(php|go|mcp|rust)/v${NUM}\.${NUM}\.${NUM}(-(alpha|beta|rc)\.[0-9]+)?$"

fail() {
  cat >&2 <<EOF
✖ Tag check failed: $1

  Rule:    <package>/vX.Y.Z[-alpha.N|-beta.N|-rc.N], annotated, on main
  Regex:   ${PATTERN}
  Example: git tag -a php/v0.1.0 -m "php v0.1.0"
           git tag -a go/v0.2.0-rc.1 -m "go v0.2.0-rc.1"
EOF
  exit 1
}

strict=false
if [[ "${1:-}" == "--strict" ]]; then
  strict=true
  shift
fi
[[ $# -ge 1 ]] || { echo "usage: $0 [--strict] <tag>" >&2; exit 2; }

tag=${1#refs/tags/}

[[ "$tag" =~ $PATTERN ]] || fail "'$tag' does not match the tag rule."

if [[ "$strict" == true ]]; then
  [[ "$(git cat-file -t "refs/tags/$tag" 2>/dev/null)" == "tag" ]] \
    || fail "'$tag' is a lightweight tag; create it with 'git tag -a'."

  main_ref=refs/remotes/origin/main
  git rev-parse --verify --quiet "$main_ref" >/dev/null || main_ref=refs/heads/main
  git merge-base --is-ancestor "$tag^{commit}" "$main_ref" \
    || fail "'$tag' does not point at a commit on main."

  package=${tag%%/*}
  version=${tag#*/v}
  case "$package" in
    rust)
      declared=$(git show "$tag:rust/Cargo.toml" | sed -n 's/^version *= *"\(.*\)"/\1/p' | head -n 1)
      [[ "$declared" == "$version" ]] \
        || fail "rust/Cargo.toml declares version '$declared' but the tag says '$version'."
      ;;
    php)
      # Packagist reads versions from tags; a "version" field would fight that.
      if git show "$tag:php/composer.json" | grep -q '"version"'; then
        fail "php/composer.json must not declare a \"version\"; Packagist uses the split repo's tag."
      fi
      ;;
  esac
fi

echo "✔ Tag '$tag' is valid."
