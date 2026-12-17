#!/usr/bin/env bash
# Checks that a branch name follows HANDOVER.md section 5.1.
#
# Usage:
#   scripts/check-branch.sh            # checks the current branch
#   scripts/check-branch.sh <name>     # checks the given name (used by CI)
#
# Exits 0 when the name is valid, 1 otherwise.
set -euo pipefail
export LC_ALL=C

readonly TYPES='feat|fix|docs|test|refactor|perf|build|ci|chore|revert'
readonly SCOPES='php|go|mcp|rust|spec|conformance|repo|ci'
readonly PATTERN="^(${TYPES})/(${SCOPES})-[a-z0-9]+(-[a-z0-9]+)*$"

current_branch() {
  local name
  if name=$(git symbolic-ref --quiet --short HEAD 2>/dev/null); then
    printf '%s\n' "$name"
    return 0
  fi
  # A rebase detaches HEAD; the branch being rebased is recorded here.
  local git_dir head_file
  git_dir=$(git rev-parse --git-dir)
  for head_file in "$git_dir/rebase-merge/head-name" "$git_dir/rebase-apply/head-name"; do
    if [[ -f "$head_file" ]]; then
      sed 's|^refs/heads/||' "$head_file"
      return 0
    fi
  done
  return 1
}

fail() {
  cat >&2 <<EOF
✖ Branch check failed: $1

  Rule:    <type>/<scope>-<short-kebab-description>
  Types:   ${TYPES//|/, }
  Scopes:  ${SCOPES//|/, }
  Regex:   ${PATTERN}
  Example: feat/php-payouts, fix/go-retry-after, docs/repo-handover

  Commits never go on main: open a pull request instead.
  Rename the current branch with: git branch -m <new-name>
EOF
  exit 1
}

if [[ $# -ge 1 ]]; then
  branch=$1
elif ! branch=$(current_branch); then
  fail "HEAD is detached, so there is no branch name to check."
fi

if [[ "$branch" == "main" || "$branch" == "master" ]]; then
  fail "'$branch' is protected; work on a feature branch."
fi

if [[ ! "$branch" =~ $PATTERN ]]; then
  fail "'$branch' does not match the naming rule."
fi

echo "✔ Branch name '$branch' is valid."
