#!/usr/bin/env bash
# Checks that a commit message follows HANDOVER.md section 5.2
# (Conventional Commits with a required scope).
#
# Usage:
#   scripts/check-commit-msg.sh <file>          # the commit-msg hook passes the message file
#   scripts/check-commit-msg.sh --message "<m>" # checks a literal message (used by CI for PR titles)
#
# Exits 0 when the message is valid, 1 otherwise.
set -euo pipefail
export LC_ALL=C

readonly TYPES='feat|fix|docs|test|refactor|perf|build|ci|chore|revert'
readonly SCOPES='php|go|mcp|rust|spec|conformance|repo|ci'
readonly PATTERN="^(${TYPES})\((${SCOPES})\)!?: [a-z].{0,70}[^.]$"
readonly MAX_BODY_LINE=100
# Summaries that say nothing about the change.
readonly VAGUE='^(wip|fix stuff|stuff|misc|changes|update|updates|fixes|tmp|temp)([[:space:]].*)?$'

fail() {
  cat >&2 <<EOF
✖ Commit message check failed: $1

  Rule:    <type>(<scope>): <imperative summary, lowercase, no trailing period, ≤ 72 chars>

           <optional body: what and why, wrapped at ${MAX_BODY_LINE}>

           <optional footer: BREAKING CHANGE: …, Refs: #12>
  Types:   ${TYPES//|/, }
  Scopes:  ${SCOPES//|/, }
  Regex:   ${PATTERN}
  Example: feat(php): add payouts resource
           fix(go)!: honour retry-after on 503
EOF
  exit 1
}

if [[ $# -ge 2 && "$1" == "--message" ]]; then
  raw=$2
elif [[ $# -ge 1 && -f "$1" ]]; then
  raw=$(cat "$1")
else
  echo "usage: $0 <commit-msg-file> | --message <message>" >&2
  exit 2
fi

# Git strips lines starting with '#' and everything below the scissors line;
# do the same so the check sees what will actually be stored.
message=$(printf '%s\n' "$raw" | sed '/^# -\{24\} >8 -\{24\}$/,$d' | grep -v '^#' || true)
header=$(printf '%s\n' "$message" | sed -n '1p')

[[ -n "$header" ]] || fail "the message is empty."

if [[ "$header" =~ ^(Merge|Revert\ \"|fixup!|squash!|amend!) ]]; then
  fail "merge, fixup and git-generated revert messages are not allowed; got '$header'."
fi

if [[ ! "$header" =~ $PATTERN ]]; then
  fail "the header '$header' does not match the rule."
fi

summary=${header#*: }
if [[ "$summary" =~ $VAGUE ]]; then
  fail "the summary '$summary' does not describe the change."
fi

line_count=$(printf '%s\n' "$message" | wc -l | tr -d ' ')
if [[ "$line_count" -gt 1 ]]; then
  second=$(printf '%s\n' "$message" | sed -n '2p')
  [[ -z "$second" ]] || fail "leave a blank line between the header and the body."

  # Long URLs cannot be wrapped, so lines containing one are allowed through.
  long_line=$(printf '%s\n' "$message" | sed -n '3,$p' \
    | awk -v max="$MAX_BODY_LINE" 'length($0) > max && $0 !~ /https?:\/\// { print; exit }')
  [[ -z "$long_line" ]] || fail "body lines must be at most ${MAX_BODY_LINE} characters: '${long_line:0:40}…'"
fi

if [[ "$header" == *")!:"* ]] && ! printf '%s\n' "$message" | sed -n '3,$p' | grep -q '^BREAKING CHANGE: '; then
  fail "a '!' header needs a 'BREAKING CHANGE: …' footer explaining the break."
fi

echo "✔ Commit message '$header' is valid."
