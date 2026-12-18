#!/usr/bin/env bash
# Runs the checks for one package folder. Used by lefthook and handy by hand.
#
# Usage:
#   scripts/check-folder.sh <php|go|mcp|rust> lint   # format check, lint, static analysis
#   scripts/check-folder.sh <php|go|mcp|rust> test   # tests
#
# The CI workflows run the same commands, so a green hook means a green build
# (apart from the PHP version matrix).
set -euo pipefail

folder=${1:?usage: $0 <php|go|mcp|rust> <lint|test>}
stage=${2:?usage: $0 <php|go|mcp|rust> <lint|test>}
root=$(git rev-parse --show-toplevel)
cd "$root/$folder"

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "✖ '$1' is not installed. $2" >&2
    exit 1
  }
}

staticcheck_bin() {
  if command -v staticcheck >/dev/null 2>&1; then
    command -v staticcheck
  elif [[ -x "$(go env GOPATH)/bin/staticcheck" ]]; then
    echo "$(go env GOPATH)/bin/staticcheck"
  else
    echo "✖ staticcheck is not installed. Run: go install honnef.co/go/tools/cmd/staticcheck@latest" >&2
    exit 1
  fi
}

case "$folder:$stage" in
  php:lint)
    need composer "Install Composer from https://getcomposer.org."
    composer validate --strict --no-check-publish --quiet
    [[ -d vendor ]] || composer install --no-interaction --no-progress --quiet
    composer lint
    # PHPStan refuses to run on an empty tree; skip it until there is code.
    if [[ -n "$(find src tests -name '*.php' -print -quit)" ]]; then
      composer analyse
    else
      echo "• Skipping PHPStan: no PHP files in src/ or tests/ yet."
    fi
    ;;
  php:test)
    [[ -d vendor ]] || composer install --no-interaction --no-progress --quiet
    composer test
    ;;
  go:lint | mcp:lint)
    need go "Install Go from https://go.dev/dl/."
    unformatted=$(gofmt -l .)
    if [[ -n "$unformatted" ]]; then
      echo "✖ These files need gofmt -w:" >&2
      echo "$unformatted" >&2
      exit 1
    fi
    go vet ./...
    "$(staticcheck_bin)" ./...
    ;;
  go:test | mcp:test)
    go test -race ./...
    ;;
  rust:lint)
    need cargo "Install Rust from https://rustup.rs."
    cargo fmt --all --check
    cargo clippy --all-targets --all-features -- -D warnings
    ;;
  rust:test)
    cargo test --all-features
    ;;
  *)
    echo "usage: $0 <php|go|mcp|rust> <lint|test>" >&2
    exit 2
    ;;
esac

echo "✔ $folder $stage passed."
