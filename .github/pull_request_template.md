## Summary

<!-- What changes and why. The PR title becomes the squash commit, so it must read
     like one: <type>(<scope>): <lowercase imperative summary>, e.g. feat(php): add payouts resource -->

## Scope

<!-- Tick exactly one. A change that touches two SDKs is two PRs (or at least two commits). -->

- [ ] php
- [ ] go
- [ ] mcp
- [ ] rust
- [ ] spec
- [ ] conformance
- [ ] repo
- [ ] ci

## Checklist

- [ ] Format, lint, static analysis and tests pass for the touched folder
- [ ] `CHANGELOG.md` updated for user-facing changes
- [ ] Conformance fixtures added or updated where behaviour changed, and they pass in every SDK that implements them
- [ ] `docs/spec-gaps.md` updated if the spec was unclear, wrong or silent
- [ ] No secrets: no real keys in code, fixtures, tests or examples (test-mode placeholders only)
- [ ] "Unofficial" wording intact in every README and package description touched
- [ ] Money stays an integer in kobo; no floats
