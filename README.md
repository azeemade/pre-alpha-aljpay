# pre-alpha-aljpay

**Unofficial**, handwritten client libraries and an MCP server for the Alajepay payments API. This project is not made, endorsed or supported by Alajepay. Alajepay's official SDKs, where they exist, are published by Alajepay under the `alajepay` package names.

> Pre-alpha: nothing here is released yet, and every API may change.

## Packages

| Folder | Package | Registry | Status |
|---|---|---|---|
| [`php/`](php/) | `azeemade/pre-alpha-aljpay-php` | Packagist (from the split repo `azeemade/pre-alpha-aljpay-php`) | Planned (phase 1) |
| [`go/`](go/) | `github.com/azeemade/pre-alpha-aljpay/go` | pkg.go.dev | Planned (phase 2) |
| [`mcp/`](mcp/) | `github.com/azeemade/pre-alpha-aljpay/mcp` (binary `pre-alpha-aljpay-mcp`) | GitHub releases | Planned (phase 3) |
| [`rust/`](rust/) | `pre-alpha-aljpay` | crates.io | Planned (phase 4) |

Every package is built against the pinned API description in [`spec/openapi.json`](spec/openapi.json) and tested against the shared fixtures in [`conformance/`](conformance/).

## Basics that hold in every language

- **Money is an integer number of kobo.** ₦2,500.00 is `250000`. No floats, ever.
- **Use a test key** (`sk_test_…`) while developing. Live keys work only once your merchant account is approved; until then the API answers `403 live_mode_not_approved`.
- **Keys come from the environment**: `PRE_ALPHA_ALJPAY_SECRET_KEY`, and optionally `PRE_ALPHA_ALJPAY_BASE_URL`.

## Contributing

Read [`HANDOVER.md`](HANDOVER.md) and [`CLAUDE.md`](CLAUDE.md) first. In short:

1. Install the git hooks once: `brew install lefthook && lefthook install`.
2. Work on a branch named `<type>/<scope>-<description>`, e.g. `feat/php-payouts`. Never commit to `main`.
3. Write commits as `<type>(<scope>): <summary>`, e.g. `feat(php): add payouts resource`.
4. Open a pull request; it is squash-merged, so its title must follow the commit rule too.

`scripts/test-guardrails.sh` shows every naming rule with passing and failing examples.

## Licence

[MIT](LICENSE) © Azeem Adenuga
