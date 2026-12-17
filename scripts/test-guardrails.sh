#!/usr/bin/env bash
# Self-test for the check scripts: every "good" case must pass and every
# "bad" case must fail. Run it after changing any check script; CI runs it too.
set -uo pipefail

root=$(git rev-parse --show-toplevel)
scripts="$root/scripts"
failures=0

expect() {
  local want=$1 label=$2
  shift 2
  if "$@" >/dev/null 2>&1; then got=pass; else got=fail; fi
  if [[ "$got" == "$want" ]]; then
    printf '  ok    %-4s %s\n' "$want" "$label"
  else
    printf '  WRONG %-4s %s (got %s)\n' "$want" "$label" "$got"
    failures=$((failures + 1))
  fi
}

msg() { "$scripts/check-commit-msg.sh" --message "$1"; }

echo "Branch names"
for b in feat/php-payouts fix/go-retry-after docs/repo-handover ci/rust-clippy \
  chore/conformance-webhook-fixtures revert/spec-pin-v2 test/mcp-tools-2; do
  expect pass "$b" "$scripts/check-branch.sh" "$b"
done
for b in main master feature/php-payouts feat/php feat/php_payouts feat/PHP-payouts \
  feat/python-sdk feat/php-payouts- feat/php--payouts wip fix-go-retry; do
  expect fail "$b" "$scripts/check-branch.sh" "$b"
done

echo "Commit messages"
expect pass "simple" msg "feat(php): add payouts resource"
expect pass "breaking with footer" msg $'fix(go)!: rename client constructor\n\nBREAKING CHANGE: NewClient now takes options.'
expect pass "body and refs" msg $'docs(repo): explain release tags\n\nTags live on main only.\n\nRefs: #12'
expect pass "comment lines ignored" msg $'chore(ci): cache cargo registry\n# Please enter the commit message'
expect pass "72-char summary" msg "feat(rust): $(printf 'a%.0s' {1..72})"
expect fail "73-char summary" msg "feat(rust): $(printf 'a%.0s' {1..73})"
expect fail "no scope" msg "feat: add payouts"
expect fail "unknown scope" msg "feat(python): add payouts"
expect fail "unknown type" msg "feature(php): add payouts"
expect fail "capitalised" msg "feat(php): Add payouts"
expect fail "trailing period" msg "feat(php): add payouts."
expect fail "wip" msg "chore(repo): wip"
expect fail "fix stuff" msg "fix(go): fix stuff"
expect fail "merge commit" msg "Merge branch 'main' into feat/php-payouts"
expect fail "git revert" msg 'Revert "feat(php): add payouts"'
expect fail "fixup" msg "fixup! feat(php): add payouts"
expect fail "no blank line" msg $'feat(php): add payouts\nbody right away'
expect fail "breaking no footer" msg "feat(go)!: rename client constructor"
expect fail "long body line" msg $'feat(php): add payouts\n\n'"$(printf 'x%.0s' {1..101})"
expect fail "empty" msg ""

echo "Tags"
for t in php/v0.1.0 go/v0.2.3 mcp/v1.0.0 rust/v0.10.0 go/v0.2.0-rc.1 php/v0.1.0-alpha.2; do
  expect pass "$t" "$scripts/check-tag.sh" "$t"
done
for t in v0.1.0 php/0.1.0 php/v0.1 php/v01.0.0 python/v0.1.0 go/v0.1.0-pre.1 \
  go/v0.1.0-rc go/v0.1.0+build rust/v0.1.0.1; do
  expect fail "$t" "$scripts/check-tag.sh" "$t"
done

if [[ $failures -gt 0 ]]; then
  echo "✖ $failures guardrail case(s) behaved wrongly."
  exit 1
fi
echo "✔ All guardrail cases behaved as expected."
