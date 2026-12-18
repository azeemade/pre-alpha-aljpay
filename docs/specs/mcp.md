# MCP server: `pre-alpha-aljpay-mcp`

Status: draft for review · Phase 3 (about 1–2 weeks) · Built on the Go SDK ([`go.md`](go.md)) · Follows [`common.md`](common.md)

## 1. Goal and non-goals

**Goals**

- A local, unofficial MCP server that lets an assistant (Claude Desktop, Claude Code, any MCP client) read and act on an Alajepay merchant account through the Go SDK.
- Safe by default: test mode, live mode only on explicit opt-in, money-moving tools gated on the user's confirmation, keys never echoed.
- Thin: every tool is a call into the Go SDK. No API logic lives in the server.

**Non-goals**

- Remote/HTTP transports or hosting (stdio only; hosting later, if ever).
- Tools for anything the SDK doesn't wrap.
- Refunds: HANDOVER.md lists refunds as a money-moving example, but the pinned spec has no refund endpoint, so there is no refund tool.
- Holding keys anywhere but the process environment.

## 2. Public surface

### 2.1 Binary and flags

Module `github.com/azeemade/pre-alpha-aljpay/mcp`, command `cmd/pre-alpha-aljpay-mcp`, built on `github.com/modelcontextprotocol/go-sdk` (stdio transport).

```
pre-alpha-aljpay-mcp [--allow-live] [--read-only] [--base-url URL] [--log-level debug|info|warn]
```

| Input | Meaning |
|---|---|
| `PRE_ALPHA_ALJPAY_SECRET_KEY` | Required. Read from the environment only; there is no `--key` flag, so keys never land in shell history or process lists. |
| `PRE_ALPHA_ALJPAY_BASE_URL` | Optional override, same as the SDK. |
| `--allow-live` | Required to start with a `sk_live_` key. Without it, a live key stops the server at startup with an explanation. With a test key, the flag changes nothing. |
| `--read-only` | Registers only tools that don't change state. |
| `--log-level` | Logs go to **stderr** (stdout is the MCP channel), through `slog`, with the key redacted. |

At startup the server writes one stderr line: mode, base URL, tool count. In live mode it adds a warning.

### 2.2 Tools

Names are `snake_case`, each with a description written for the model, and annotations (`readOnlyHint`, `destructiveHint`, `idempotentHint`, `openWorldHint: true`). Input schemas come from Go input structs via the MCP Go SDK's schema inference, using `jsonschema` struct tags for descriptions. The input structs live in the `mcp` module and mirror the SDK params, so the SDK keeps no MCP-specific tags.

| Tool | SDK call | Read-only | Destructive (needs confirmation) |
|---|---|---|---|
| `list_transactions` | `Transactions.List` | ✓ | |
| `get_transaction` | `Transactions.Get` | ✓ | |
| `verify_transaction` | `Transactions.Verify` | ✓ | |
| `initialize_transaction` | `Transactions.Initialize` | | (creates a checkout link; moves no money) |
| `list_payouts` / `get_payout` | `Payouts.List` / `Get` | ✓ | |
| `create_payout` | `Payouts.Create` | | ✓ |
| `create_payout_batch` | `PayoutBatches.Create` | | ✓ |
| `get_payout_batch` | `PayoutBatches.Get` | ✓ | |
| `list_products` / `get_product` | `Products.List` / `Get` | ✓ | |
| `create_product` / `update_product` | `Products.Create` / `Update` | | |
| `archive_product` | `Products.Archive` | | ✓ (stops sales) |
| `list_prices` / `get_price` | `Prices.List` / `Get` | ✓ | |
| `create_price` / `update_price` | `Prices.Create` / `Update` | | |
| `list_subscriptions` / `get_subscription` | `Subscriptions.List` / `Get` | ✓ | |
| `create_subscription` | `Subscriptions.Create` | | ✓ (charges the customer's card) |
| `update_subscription` | `Subscriptions.Update` | | |
| `cancel_subscription` | `Subscriptions.Cancel` | | ✓ |
| `list_subscription_invoices` | `Subscriptions.ListInvoices` | ✓ | |
| `list_payment_links` / `get_payment_link` | `PaymentLinks.List` / `Get` | ✓ | |
| `create_payment_link` / `update_payment_link` | `PaymentLinks.Create` / `Update` | | |
| `get_account_mode` | `client.Mode()` | ✓ | |

List tools return one page (with `page` and `per_page` inputs) rather than auto-paginating, so the model can't pull an entire ledger by accident. `per_page` is capped at 50.

## 3. Types

- Tool inputs and outputs use the wire field names (`snake_case`), so the model sees the same names as the API docs.
- **Amounts** in inputs and outputs are integer kobo, and every amount field's description says "in kobo; 100 = ₦1.00". Outputs also add a `display` string (e.g. `"₦2,500.00"`) next to each amount, so the model doesn't do the conversion in its head.
- Tool results are structured content (JSON) plus a short text summary.

## 4. Errors

- SDK errors become MCP tool errors (`isError: true`) with the code, message, field errors and request ID. They never become protocol errors, so the model can read them and correct its input.
- `live_mode_not_approved` gets a specific message: the account isn't approved for live mode, so restart without `--allow-live` and use a test key.
- Error text never includes headers, keys or raw bodies.

## 5. Transport and safety

### 5.1 Modes

- **Test mode** is the default and needs nothing extra.
- **Live mode** needs both a `sk_live_` key and `--allow-live`. In live mode every tool result carries `"mode": "live"`, and destructive tool descriptions say "LIVE: moves real money".
- **Restricted keys** (P0-7): when the API ships them, the server reads the key's scopes at startup and registers only the tools those scopes allow. Until then, `--read-only` is the way to narrow the surface.

### 5.2 Confirmation for destructive tools

A tool marked destructive doesn't call the API until the user confirms:

1. **Elicitation (preferred):** if the client supports MCP elicitation, the server sends a confirmation request with a plain summary ("Send ₦2,500.00 to Ada Okafor, Access Bank 0000000000, in TEST mode?"). Only an explicit accept proceeds; decline or cancel returns a tool result saying nothing was done.
2. **No elicitation support:** destructive tools are **not registered** unless the server is started with `--confirm-with-client-approval`. That flag means the user relies on their client's own per-call approval prompt (Claude Code and Claude Desktop ask before running a tool unless the user has allowed it). The README explains the trade-off.

The SDK's idempotency key for each money-moving call is derived from the tool call (a UUID generated once per call), so a client retrying the same call can't double-pay.

### 5.3 Secrets

- Keys appear in no tool output, error, log line or startup message. A test runs every tool against a mock with a recognisable key and scans all output (stdout and stderr) for it.
- Nothing is written to disk.

## 6. Pagination

Single pages only (section 2.2). Results include `current_page`, `last_page`, `total` and `has_more`, so the model can ask for the next page.

## 7. Webhook verification

Not exposed. Webhooks are received by the merchant's server, not by a local assistant.

## 8. Testing

- Unit tests for flag and mode handling (live key without `--allow-live` exits non-zero with the message), tool registration under `--read-only`, and confirmation flows (accept, decline, no elicitation support).
- In-memory MCP client/server tests (the Go SDK provides in-memory transports) that call each tool against an `httptest` server replaying conformance fixtures.
- Secret-leak test (section 5.3).
- `go test -race ./...`, `gofmt`, `go vet`, `staticcheck` as for the SDK.

## 9. Packaging and release

### 9.1 Install docs (for the README)

Claude Code:

```sh
claude mcp add pre-alpha-aljpay \
  --env PRE_ALPHA_ALJPAY_SECRET_KEY=sk_test_xxx \
  -- pre-alpha-aljpay-mcp
```

Claude Desktop (`claude_desktop_config.json`):

```json
{
  "mcpServers": {
    "pre-alpha-aljpay": {
      "command": "/usr/local/bin/pre-alpha-aljpay-mcp",
      "env": { "PRE_ALPHA_ALJPAY_SECRET_KEY": "sk_test_xxx" }
    }
  }
}
```

Plus `go install github.com/azeemade/pre-alpha-aljpay/mcp/cmd/pre-alpha-aljpay-mcp@latest` and downloads from GitHub releases. The README shows test keys only, and explains `--allow-live`.

### 9.2 Dependencies

- `github.com/modelcontextprotocol/go-sdk` (baseline) and `github.com/azeemade/pre-alpha-aljpay/go`.
- Development uses the local SDK through `go.work`. **Releases must require a published SDK tag** in `mcp/go.mod`, because `go install` ignores `go.work`. CI adds a job that builds the MCP module with `GOWORK=off` to catch a missing tag.

### 9.3 Release

Azeem asks → PR updates `CHANGELOG.md`, the version constant and the SDK requirement → merge → annotated tag `mcp/vX.Y.Z` → a `release-mcp.yml` workflow builds binaries for macOS (arm64, amd64), Linux (arm64, amd64) and Windows (amd64) with GoReleaser and attaches them to the GitHub release with checksums.

GoReleaser's open-source edition expects plain `vX.Y.Z` tags; prefixed monorepo tags (`mcp/v…`) are a GoReleaser Pro feature. See question 2.

## 10. Milestones

| # | Pull request | Branch |
|---|---|---|
| M1 | Server skeleton: flags, env key, mode checks, stdio transport, `get_account_mode`, stderr logging with redaction | `feat/mcp-server-skeleton` |
| M2 | Read-only tools for transactions, payouts, products, prices, subscriptions, payment links | `feat/mcp-read-tools` |
| M3 | Confirmation flow (elicitation and the client-approval fallback) and the secret-leak test | `feat/mcp-confirmation` |
| M4 | Write tools, with destructive ones behind M3 | `feat/mcp-write-tools` |
| M5 | Install docs for Claude Desktop and Claude Code | `docs/mcp-install-guide` |
| M6 | `release-mcp.yml` with GoReleaser and the `GOWORK=off` build job | `ci/mcp-release` |

## 11. Open questions

1. **Confirmation fallback:** is `--confirm-with-client-approval` acceptable for clients without elicitation, or should destructive tools simply be unavailable there?
2. **GoReleaser and `mcp/v…` tags:** pay for Pro's monorepo support, use a workaround (run with `GORELEASER_CURRENT_TAG` set to the bare version and publish to the prefixed tag), or build with a plain `go build` matrix and `gh release`?
3. **`create_subscription` as destructive:** it charges a saved card. Agree it needs confirmation?
4. **`initialize_transaction` without confirmation:** it only creates a checkout link. Agree?
5. Shared questions: [`common.md` section 11](common.md#11-open-questions) and [`spec-gaps.md`](../spec-gaps.md) (P0-7 restricted keys).
