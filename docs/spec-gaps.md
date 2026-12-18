# Spec gaps

Places where `spec/openapi.json` is silent, unclear or wrong, and what the SDKs do about each. SDKs never invent behaviour to fill a gap: they either leave the feature out, keep it behind a switch that is off until the gap closes, or follow a documented decision below.

Status values: **open** (no decision; ask Azeem), **workaround** (SDKs follow the decision noted), **blocked** (waiting on Phase 0 work in `alaje-api`), **closed** (fixed in the pinned spec).

Where a gap mentions what `alaje-api` code does, that is a note for the API team, not licence for the SDKs to rely on it: until the spec says it, it isn't contract.

## Phase 0 tracker (HANDOVER.md section 2.1)

| # | Phase 0 item | Status | What the pinned spec shows | SDK switch |
|---|---|---|---|---|
| P0-1 | Spec complete: every endpoint, body, response and error | blocked (partial) | Errors (G-01) and response schemas (G-03) are now described. Amount types (G-02) and webhooks (G-08) are not settled. | none; gaps listed below |
| P0-2 | Same pagination and error envelope everywhere | blocked (partial) | Every error uses `ErrorResponse`. Paginated lists share one `meta` shape, but `GET /subscriptions/{id}/invoices` is not paginated (G-04). | none |
| P0-3 | Dated API version header | blocked | No version header anywhere. | `apiVersion` config option exists but sends nothing until set (G-07) |
| P0-4 | `Idempotency-Key` on POST, `Retry-After` on 429/503 | blocked (partial) | `Retry-After` is declared on 409, 429 and 503. `Idempotency-Key` is declared on 3 of 12 POSTs. | retries of POST limited to endpoints that declare the header (G-05) |
| P0-5 | Webhooks signed with a timestamp | blocked | Webhooks are not in the spec at all (G-08). | webhook verification ships without replay protection only if Azeem agrees (G-08) |
| P0-6 | Test merchant for CI | blocked | n/a | live smoke tests stay disabled; conformance runs on mocks only |
| P0-7 | Restricted (scoped) API keys | blocked | One `secretKey` bearer scheme; no scopes. | MCP restricted-key support stays off |

## Gaps

### G-01: Error envelope is not described (closed 2026-12-18)

Every error response now uses the shared `ErrorResponse` schema, and operations reference 400, 401, 403, 404, 409, 422, 429, 500 and 503 where they apply.

- `MethodNotAllowedException` (405) and `ExternalServiceException` (502) are defined, but no operation references them. SDKs still handle both.
- `param`, `details` and the top-level `errors` are optional.
- Some hosts have sent `error.debug`, with an exception class and a server file path. It is not in the spec or the current recordings. SDKs must not expose it.

**Decision:** SDKs parse `ErrorResponse`. The parser stays tolerant: it reads `error.code`, falls back to `error_code` lower-cased, then to a bare `{message, errors}` body, then to the HTTP status alone. Only 404 and 422 are recorded in `examples.json`; fixtures for other statuses use the examples in `openapi.json`.

### G-02: Response amounts are typed `number` (open)

Request amounts are `integer` (kobo). Response amounts are `["number", "null"]` on `TransactionResource.amount/fee/net_amount`, `PriceResource.amount`, `PaymentLinkResource.amount/total_collected`, `SubscriptionResource.amount` and `SubscriptionInvoiceResource.amount`. Descriptions say "in kobo (dashboard sessions get naira)", and every recorded example is a whole number. `UpdatePriceRequest.amount` is typed `string`.

**Ask:** type every API-key amount as `integer` and `UpdatePriceRequest.amount` as `integer`.

**Until then:** SDKs model these as integer kobo (money is never a float) and fail decoding with a clear error if the API ever sends a fractional value. `UpdatePriceRequest.amount` is sent as an integer.

### G-03: Missing response schemas (closed 2026-12-18)

The product, subscription and payout batch operations now return `ProductResource`, `SubscriptionResource` and `PayoutBatchResource`, and the loose fields inside resources are typed.

### G-04: Pagination is incomplete (open)

- `GET /transactions` has only `page`/`per_page`; no filters (status, date range, customer) and no documented ordering beyond "newest first".
- `GET /subscriptions/{id}/invoices` takes no `page`/`per_page` and returns no `meta`.
- No maximum `per_page` is documented.

**Until then:** auto-pagination walks `meta.current_page` up to `meta.last_page`. The invoices list is exposed as a single non-paginated call.

### G-05: `Idempotency-Key` only on three endpoints (blocked on P0-4)

Declared on `POST /transactions/initialize`, `POST /payouts` and `POST /payouts/batch` only. The other POSTs (customers, virtual accounts, payment links, prices, products, subscriptions, cancel, bank resolve, simulate payment) don't accept it. The spec does not say how long keys are kept or what a replayed response looks like. `errors.json` has `invalid_idempotency_key` (400), `idempotency_key_reused` (422) and `idempotency_request_in_progress` (409, retryable).

**Decision (workaround):** SDKs generate a UUIDv4 key and send it only on POSTs that declare the header, and only those POSTs are retried. Other POSTs are never retried automatically. `409 idempotency_request_in_progress` is retried like a 429.

### G-06: Rate limits and `Retry-After` are undocumented (closed 2026-12-18)

`Retry-After` is declared in seconds on 409 (with `idempotency_request_in_progress`), 429, 502 and 503. 429 also declares `X-RateLimit-Limit`, `X-RateLimit-Remaining` and `X-RateLimit-Reset`.

**Decision:** retry on network errors and on the retryable codes in `errors.json`. Honour `Retry-After` when present, otherwise use backoff. The policy is in `docs/specs/common.md`.

### G-07: No API version header (blocked on P0-3)

**Decision:** every SDK has an `apiVersion` option, unset by default. When it is unset no header is sent. The header name will be fixed when the API defines it; until then the option is documented as reserved.

### G-08: Webhooks are not in the spec (open, blocked on P0-5)

There are no `webhooks` entries, no event names, no payload schemas and no signature scheme in the spec. Operation descriptions mention events by name (`payout.successful`, `payout.failed`).

(For the API team: `MerchantWebhookSender` sends `X-Alaje-Signature: sha256=<hex HMAC-SHA256 of the raw body>` and a body of `{event, data, timestamp}`. The timestamp is inside the signed body, but it's not a separate signed header, so receivers can't reject a replay without parsing the body first.)

**Ask:** document the webhook events and payloads under `webhooks`, and sign `timestamp + "." + body` with the timestamp in its own header (P0-5).

**Until then:** webhook verification (resource 6) is **open**: the conformance cases "valid", "tampered" and "too old" can't be written against a documented scheme. Azeem to decide whether SDKs wait for P0-5, or ship body-HMAC verification now with the timestamp check reading `timestamp` from the signed body.

### G-09: Legacy plan fields leak into current requests (workaround)

`InitializeTransactionRequest.plan` and `CreateSubscribeRequest.plan_id` are deprecated aliases for price IDs; `LegacyPlanResource` and `SubscriptionResource.plan` exist.

**Decision:** SDKs never expose `plan`, `plan_id` or legacy plan models (HANDOVER.md 2: do not wrap plans). The fields are ignored if they ever appear in responses.

### G-10: Base URL (closed 2026-12-18)

**Decision (confirmed by Azeem):** production is `https://api.alajepay.com/api/v1`, and SDKs default to it. `PRE_ALPHA_ALJPAY_BASE_URL` overrides it. There is one server for both modes; the mode comes from the key.

The staging docs build names `https://api.stg.alajepay.com/api/v1`, so the pinned copy sets the production host by hand.

### G-11: `live_mode_not_approved` and sibling 403 codes (workaround)

Shown as an example on the 403 response in the spec, and present in `errors.json` along with `live_key_not_allowed`, `live_payouts_not_enabled`, `test_mode_only`, `merchant_suspended` and others.

**Decision:** `live_mode_not_approved` gets its own typed error (HANDOVER.md 2). The other 403 codes map to a general permission error that carries the code.

### G-12: Resources outside the handover list (workaround)

The spec also has customers, banks (list, resolve) and virtual accounts (including a test-only `simulate-payment`). The handover's priority list doesn't mention them.

**Decision:** not wrapped in the first milestones. Customers and banks are likely needed (payouts need bank codes and account resolution) and are proposed as optional milestones in each package spec, for Azeem to confirm.

### G-13: `DELETE /products/{id}` archives (note)

The operation is `archiveProduct`: it stops sales and existing subscriptions keep renewing. SDK method names say `archive`, not `delete`, to match.

### G-14: Request ID header (open)

Responses carry `meta.request_id`, but the spec doesn't say whether an `X-Request-ID` response header exists or whether clients may send their own.

**Until then:** SDKs read the request ID from `meta.request_id` (or `error.request_id`) and never send one.

### G-15: Recorded responses differ from the schemas (closed 2026-12-18)

Every recorded response for an operation in the spec now validates against its schema. `meta.links` is declared, `metadata` is an object or `null`, and a transaction's customer `email` and `name` are nullable. Recordings still include legacy plan operations (`createPlan`, `listPlans`, …); these are ignored (G-09).

### G-16: `GET /banks` is public but not marked so (workaround)

Azeem confirmed that the endpoint is public, and it answers without a key in production. The source spec still applies the global `secretKey` security to it. The pinned copy sets `security: []` by hand.

**Ask:** set `security: []` on `listBanks` in `alaje-api`.

**Decision:** SDKs may send the key as usual, because a client always has one.
