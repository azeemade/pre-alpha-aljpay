# CLAUDE.md: rules for agents working in pre-alpha-aljpay

This repo holds **unofficial**, handwritten Alajepay SDKs (PHP, Go, Rust) and an MCP server, maintained by Azeem Adenuga (`azeemade`). It is also a learning project for PHP, Go and Rust. The full brief is [`HANDOVER.md`](HANDOVER.md); these rules come from its section 7 and override your defaults.

## Before you start

- Read `HANDOVER.md`, `docs/spec-gaps.md` and the relevant `docs/specs/*.md` (always `common.md`, plus the package's own) before working on a package.
- Run `lefthook install` once per clone so the hooks are active.

## How to work

- Work on one scope at a time (`php`, `go`, `mcp`, `rust`, `spec`, `conformance`, `repo`, `ci`), on a correctly named branch, never on `main`.
  - Branch: `<type>/<scope>-<kebab-description>`, e.g. `feat/php-payouts`. Checked by `scripts/check-branch.sh`.
  - Commit: `<type>(<scope>): <lowercase imperative summary, no period, ≤ 72 chars>`. Checked by `scripts/check-commit-msg.sh`.
  - Types: `feat fix docs test refactor perf build ci chore revert`.
  - A change that touches two SDKs is two commits. Breaking changes use `!` plus a `BREAKING CHANGE:` footer.
- Before every commit, check that:
  - the branch name passes `scripts/check-branch.sh`;
  - the message passes `scripts/check-commit-msg.sh`;
  - format, lint, static analysis and tests pass for the touched folder: `scripts/check-folder.sh <folder> lint` and `scripts/check-folder.sh <folder> test`;
  - the package's `CHANGELOG.md` (Keep a Changelog) is updated for user-facing changes.

  If any check fails, fix it or stop and report. Never use `--no-verify`. Never amend or force-push shared history. Never commit generated build output, `vendor/` or `target/`.
- After changing anything in `scripts/`, run `scripts/test-guardrails.sh`.

## Releases

- Never create or push a release tag unless Azeem asks for that release in so many words.
- When he does, follow HANDOVER.md section 5.3 exactly: an annotated tag `<pkg>/vX.Y.Z` on `main`, after CI passes, with the package's declared version (e.g. `rust/Cargo.toml`) matching the tag. `scripts/check-tag.sh --strict <tag>` checks this.

## Secrets and modes

- Never commit secrets. Keys come only from the environment: `PRE_ALPHA_ALJPAY_SECRET_KEY`, `PRE_ALPHA_ALJPAY_BASE_URL`.
- Use test-mode keys only. Real keys never go in fixtures, tests or examples; use obvious placeholders such as `sk_test_xxx`.
- Default every example, test and MCP session to test mode.

## API behaviour

- Money is an integer in kobo, always (₦2,500.00 is `250000`). Never use floats for money in any language.
- Take paths, field names, the auth header and the error envelope from `spec/openapi.json` (and `spec/errors.json` for error codes). Never build against the live docs URL.
- Do not invent API behaviour. If the spec is unclear, silent or wrong, record it in `docs/spec-gaps.md` and ask.
- Do not wrap the legacy "plans" endpoints or expose `plan`/`plan_id` fields.
- `403 live_mode_not_approved` gets its own typed error with a helpful message in every SDK.

## Naming and wording

- Keep "Unofficial" in the first line of every README and package description.
- Never use a plain `alajepay` package name; the official SDKs own those. Ours carry the `pre-alpha-aljpay` prefix.

## Dependencies

- Don't add a dependency outside the baseline in HANDOVER.md section 4.1 without asking first.
  - PHP: PSR-18/17 via `php-http/discovery`; dev: Pint, PHPStan, PHPUnit.
  - Go SDK: standard library only.
  - MCP: `github.com/modelcontextprotocol/go-sdk` plus the local Go SDK.
  - Rust: reqwest (rustls), tokio, serde, thiserror, plus `futures` for `Stream` (named in HANDOVER.md section 8); tests: wiremock.

## Code style

- This is a learning project: favour idiomatic, readable code over clever tricks.
- Explain non-obvious language features and design reasons in PHPDoc, GoDoc or rustdoc.
