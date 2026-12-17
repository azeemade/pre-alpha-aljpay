# Repository settings to apply by hand

These settings back up the local hooks (HANDOVER.md sections 5 and 6). They live on GitHub, not in the repo, so Azeem applies them once. The `gh` commands assume you are logged in as `azeemade` with admin rights on the repo. Each step also says where to find the setting in the web UI.

## 1. Merge options

Squash merge only, with the PR title as the commit header.

*Settings → General → Pull Requests*: tick only **Allow squash merging**, set the default message to **Pull request title and description**, tick **Automatically delete head branches**.

```sh
gh api -X PATCH repos/azeemade/pre-alpha-aljpay \
  -F allow_squash_merge=true -F allow_merge_commit=false -F allow_rebase_merge=false \
  -f squash_merge_commit_title=PR_TITLE -f squash_merge_commit_message=PR_BODY \
  -F delete_branch_on_merge=true
```

## 2. Protect `main` with a ruleset

*Settings → Rules → Rulesets → New branch ruleset*, target the default branch, enforcement **Active**, with these rules:

| Rule | Setting |
|---|---|
| Restrict deletions | on |
| Block force pushes | on |
| Require linear history | on |
| Require a pull request before merging | on; required approvals **0** (see note); allowed merge method **Squash** |
| Require status checks to pass | on; require branches to be up to date; checks listed below |

Required status checks (job names from `.github/workflows/conventions.yml`):

- `branch, title and commits`
- `guardrail self-test`

**About approvals:** with one maintainer, requiring an approval would block every PR, because GitHub doesn't let you approve your own. Raise it to 1 when a second maintainer joins.

**About the folder checks (`php`, `go`, `mcp`, `rust`):** each of those workflows has a `paths:` filter, so it doesn't run on PRs that don't touch its folder. A required check that never runs stays "Expected — waiting" and blocks the merge. Until that's solved, **don't mark the folder checks as required**; they still run and show red on the PRs that touch their folder. The fix is an always-running gate job that works out which folders changed and fails if any of their checks failed. That's proposed as a follow-up (`ci/ci-required-gate`); see the open questions.

Apply the ruleset with `gh` (the same settings as the table above):

```sh
gh api -X POST repos/azeemade/pre-alpha-aljpay/rulesets --input - <<'EOF'
{
  "name": "protect main",
  "target": "branch",
  "enforcement": "active",
  "conditions": { "ref_name": { "include": ["~DEFAULT_BRANCH"], "exclude": [] } },
  "rules": [
    { "type": "deletion" },
    { "type": "non_fast_forward" },
    { "type": "required_linear_history" },
    { "type": "pull_request", "parameters": {
        "required_approving_review_count": 0,
        "dismiss_stale_reviews_on_push": true,
        "require_code_owner_review": false,
        "require_last_push_approval": false,
        "required_review_thread_resolution": true,
        "allowed_merge_methods": ["squash"] } },
    { "type": "required_status_checks", "parameters": {
        "strict_required_status_checks_policy": true,
        "required_status_checks": [
          { "context": "branch, title and commits" },
          { "context": "guardrail self-test" } ] } }
  ]
}
EOF
```

## 3. Protect release tags

Only you should create release tags, and nobody should move or delete them.

*Settings → Rules → Rulesets → New tag ruleset*, target tags matching `php/v*`, `go/v*`, `mcp/v*`, `rust/v*`, with **Restrict updates**, **Restrict deletions** and **Block force pushes**. Add yourself (Repository admin role) to the bypass list so you can create them.

```sh
gh api -X POST repos/azeemade/pre-alpha-aljpay/rulesets --input - <<'EOF'
{
  "name": "protect release tags",
  "target": "tag",
  "enforcement": "active",
  "bypass_actors": [ { "actor_id": 5, "actor_type": "RepositoryRole", "bypass_mode": "always" } ],
  "conditions": { "ref_name": {
    "include": ["refs/tags/php/v*", "refs/tags/go/v*", "refs/tags/mcp/v*", "refs/tags/rust/v*"],
    "exclude": [] } },
  "rules": [ { "type": "update" }, { "type": "deletion" }, { "type": "non_fast_forward" } ]
}
EOF
```

(`actor_id: 5` is GitHub's built-in Repository admin role.)

## 4. Actions settings

*Settings → Actions → General*:

- **Workflow permissions:** "Read repository contents and packages permissions" (read-only by default). Workflows that need more (e.g. the MCP release) ask for it in their own `permissions:` block.
- **Fork pull request workflows:** require approval for first-time contributors.

## 5. PHP: split repo, `SPLIT_TOKEN` and Packagist

The PHP package is published from a read-only mirror of `php/`.

1. **Create the split repo** `azeemade/pre-alpha-aljpay-php`: public, **empty** (no README, licence or .gitignore, so the first push isn't rejected). Set its description to "Unofficial PHP client for the Alajepay payments API (read-only split of azeemade/pre-alpha-aljpay)". Turn off Issues, Projects and Wiki, and point people to the monorepo.
2. **Create `SPLIT_TOKEN`:** *GitHub → Settings → Developer settings → Fine-grained tokens → Generate*:
   - Resource owner: `azeemade`; Repository access: **Only select repositories** → `azeemade/pre-alpha-aljpay-php`.
   - Permissions: **Contents: Read and write** (nothing else).
   - Expiry: one year; put a reminder in your calendar to rotate it.
3. **Store it** in the monorepo: *Settings → Secrets and variables → Actions → New repository secret*, name `SPLIT_TOKEN`. Or: `gh secret set SPLIT_TOKEN -R azeemade/pre-alpha-aljpay`, then paste the token when prompted.
4. **First release:** after the first `php/v0.1.0` tag runs `release-php.yml`, the split repo has `main` and a `v0.1.0` tag.
5. **Packagist:** sign in at packagist.org with GitHub, *Submit* `https://github.com/azeemade/pre-alpha-aljpay-php`, and confirm the package name reads `azeemade/pre-alpha-aljpay-php`. Enable auto-updates through the GitHub integration (*Profile → Settings → Connect GitHub*), so new tags appear without a manual refresh.

## 6. Rust: crates.io

1. Sign in at crates.io with GitHub and verify your email (publishing requires it).
2. The first publish is by hand: `cd rust && cargo publish --dry-run`, then `cargo publish`, after the first `rust/v0.1.0` tag, using an API token from *Account Settings → API Tokens*:
   - scopes **publish-new** and **publish-update**;
   - crate pattern `pre-alpha-aljpay`;
   - short expiry.
3. For later releases, either keep publishing by hand, or set up **Trusted Publishing** on the crate's settings page (GitHub repo `azeemade/pre-alpha-aljpay`, workflow `release-rust.yml`), which needs no long-lived token. The workflow comes in milestone R10.
4. Crate names on crates.io treat `-` and `_` as the same, so `pre-alpha-aljpay` also reserves `pre_alpha_aljpay`.

## 7. Go SDK and MCP

- **Go SDK:** nothing to configure. After a `go/vX.Y.Z` tag, run `GOPROXY=proxy.golang.org go list -m github.com/azeemade/pre-alpha-aljpay/go@vX.Y.Z` once to make the proxy fetch it; pkg.go.dev follows.
- **MCP releases:** `release-mcp.yml` (milestone M6) uses the built-in `GITHUB_TOKEN` with `contents: write` in that workflow only. No extra secret is needed unless GoReleaser Pro is chosen (mcp.md question 2).

## 8. Local setup for every clone

```sh
brew install lefthook   # other installers: https://lefthook.dev
lefthook install
scripts/test-guardrails.sh
```

## Open questions

1. **Required folder checks:** add the always-running gate job (`ci/ci-required-gate`) so `php`/`go`/`mcp`/`rust` can be required, or rely on reviewing red checks by eye?
2. **Approvals:** keep 0 required approvals while you are the only maintainer?
