# Spec gaps

Places where `spec/openapi.json` is silent, unclear or wrong, and what the SDKs do about each. SDKs never invent behaviour to fill a gap: they either leave the feature out, keep it behind a switch that is off until the gap closes, or follow a documented decision below.

Status values: **open** (no decision; ask Azeem), **decided** (the SDK side is settled; the API or its spec still has to change), **workaround** (SDKs follow the decision noted), **blocked** (waiting on Phase 0 work in `alaje-api`), **closed** (fixed in the pinned spec).

Where a gap mentions what `alaje-api` code does, that is a note for the API team, not licence for the SDKs to rely on it: until the spec says it, it isn't contract.

The current pin describes staging. A gap closed on 2026-12-19 is fixed there, but not in production yet, so no SDK that relies on the fix may be released until production is updated.

## Phase 0 tracker (HANDOVER.md section 2.1)

| # | Phase 0 item | Status | What the pinned spec shows | SDK switch |
|---|---|---|---|---|
| P0-1 | Spec complete: every endpoint, body, response and error | blocked (partial) | Errors (G-01), response schemas (G-03) and webhooks (G-08) are described. Response amounts are still typed `number` (G-02). | none; gaps listed below |
| P0-2 | Same pagination and error envelope everywhere | done on staging | Every error uses `ErrorResponse`. Every list is paginated the same way, except `GET /banks`, which returns the whole list. | none |
| P0-3 | Dated API version header | deferred | v1 in the URL is the version. No dated header is planned yet (G-07). | none |
| P0-4 | `Idempotency-Key` on POST, `Retry-After` on 429/503 | done on staging | `Retry-After` is declared on 409, 429, 502 and 503. `Idempotency-Key` is declared on every POST except the lookup `POST /banks/resolve` (G-05). | POSTs that declare the header are retried |
| P0-5 | Webhooks signed with a timestamp | done on staging | Five events, their payloads and the signature are under `webhooks` (G-08). | none; release waits for production |
| P0-6 | Test merchant for CI | blocked | n/a | live smoke tests stay disabled; conformance runs on mocks only |
| P0-7 | Restricted (scoped) API keys | blocked | One `secretKey` bearer scheme; no scopes. | MCP restricted-key support stays off |

## Gaps

### G-01: Error envelope is not described (closed 2026-12-18)

Every error response now uses the shared `ErrorResponse` schema, and operations reference 400, 401, 403, 404, 409, 422, 429, 500 and 503 where they apply.

- `MethodNotAllowedException` (405) and `ExternalServiceException` (502) are defined, but no operation references them. SDKs still handle both.
- `param`, `details` and the top-level `errors` are optional.
- Some hosts have sent `error.debug`, with an exception class and a server file path. It is not in the spec or the current recordings. SDKs must not expose it.

**Decision:** SDKs parse `ErrorResponse`. The parser stays tolerant: it reads `error.code`, falls back to `error_code` lower-cased, then to a bare `{message, errors}` body, then to the HTTP status alone. Only 404 and 422 are recorded in `examples.json`; fixtures for other statuses use the examples in `openapi.json`.

### G-02: Amount types are wrong (decided, waiting on the API)

Response amounts are `["number", "null"]` on `TransactionResource.amount/fee/net_amount`, `PriceResource.amount`, `PaymentLinkResource.amount/total_collected`, `SubscriptionResource.amount` and `SubscriptionInvoiceResource.amount`. With an API key they are always integer kobo. The spec says `number` because dashboard sessions get naira from the same endpoints.

`UpdatePriceRequest` no longer lists `amount`, `currency`, `interval` and `type` (fixed 2026-12-19). The API rejects all four: a price's terms can't change, but it can be disabled with `is_active`.

**Ask:** type the response amounts as `integer`. Only the spec is wrong: the API already sends whole kobo to API keys and naira to dashboard sessions, and that stays as it is.

**Decision:** SDKs model amounts as integer kobo and fail decoding if the API ever sends a fractional value. `prices.update` accepts only `nickname`, `is_active` and `metadata`.

### G-03: Missing response schemas (closed 2026-12-18)

The product, subscription and payout batch operations now return `ProductResource`, `SubscriptionResource` and `PayoutBatchResource`, and the loose fields inside resources are typed.

### G-04: Pagination is incomplete (closed 2026-12-19)

- `GET /transactions` documents the filters `status`, `type`, `channel`, `customer_id`, `from` and `to`. `from` and `to` are dates (`YYYY-MM-DD`), both inclusive.
- `GET /subscriptions/{id}/invoices` is paginated like every other list.
- `per_page` is at most 100. The API lowers a larger value to 100 without an error.

**Decision:** auto-pagination walks `meta.current_page` up to `meta.last_page`. SDKs expose the transaction filters and treat invoices as a normal paginated list. They pass `per_page` on as given and read the size actually used from `meta.per_page`.

### G-05: `Idempotency-Key` only on three endpoints (closed 2026-12-19)

Every POST now declares the header, except `POST /banks/resolve`, which is a lookup. A key is 1 to 255 visible characters. The first successful response is kept for 24 hours and replayed for the same key and body, marked with `X-Idempotency-Replay: true`. Reusing a key with a different body returns 422 `idempotency_key_reused`. Failed requests are not kept, so a corrected request can use the same key.

**Decision:** SDKs generate a UUIDv4 key and send it on the POSTs that declare the header, and only those POSTs are retried. `409 idempotency_request_in_progress` is retried like a 429. Each SDK keeps the list of operations in one place.

An API without this change ignores the header on the newer endpoints, so a retry there could create a duplicate. This is the main reason a release has to wait for production.

### G-06: Rate limits and `Retry-After` are undocumented (closed 2026-12-18)

`Retry-After` is declared in seconds on 409 (with `idempotency_request_in_progress`), 429, 502 and 503. 429 also declares `X-RateLimit-Limit`, `X-RateLimit-Remaining` and `X-RateLimit-Reset`.

**Decision:** retry on network errors and on the retryable codes in `errors.json`. Honour `Retry-After` when present, otherwise use backoff. The policy is in `docs/specs/common.md`.

### G-07: No API version header (closed 2026-12-18: deferred)

**Decision (Azeem):** v1 in the URL is the API version. SDKs have no `apiVersion` option and send no version header. This differs from HANDOVER.md sections 2.1 and 8, which list the header. If the API adds a dated version, adding the option is not a breaking change.

### G-08: Webhooks are not in the spec (closed 2026-12-19)

The spec documents five events under `webhooks`:

| Event | `data` |
|---|---|
| `payment.successful`, `payment.failed` | `PaymentWebhookData` |
| `payout.successful`, `payout.failed` | `PayoutResource` |
| `webhook.test` | `TestWebhookData` |

Each delivery carries these headers:

| Header | Value |
|---|---|
| `X-Alaje-Timestamp` | Unix time in seconds when this attempt was sent |
| `X-Alaje-Signature` | `sha256=` + hex HMAC-SHA256 of `<timestamp>.<raw body>`, keyed with the webhook secret |
| `X-Alaje-Event` | Event name, the same as `event` in the body |

The spec asks receivers to reject a timestamp more than 5 minutes old. A delivery that doesn't get a 2xx answer is retried up to four more times, each signed with its own time.

**Decision (Azeem):** SDKs verify only this signature. They never fall back to the older one, over the body alone, because a fallback would bypass replay protection. Production still sends the older signature until it is updated.

### G-09: Legacy plan fields leak into current requests (closed: SDKs ignore them)

`InitializeTransactionRequest.plan` and `CreateSubscribeRequest.plan_id` are deprecated aliases for price IDs; `LegacyPlanResource` and `SubscriptionResource.plan` exist.

**Decision:** SDKs never expose `plan`, `plan_id` or legacy plan models (HANDOVER.md 2: do not wrap plans). The fields are ignored if they ever appear in responses.

### G-10: Base URL (closed 2026-12-18)

**Decision (confirmed by Azeem):** production is `https://api.alajepay.com/api/v1`, and SDKs default to it. `PRE_ALPHA_ALJPAY_BASE_URL` overrides it. There is one server for both modes; the mode comes from the key.

The staging docs build names `https://api.stg.alajepay.com/api/v1`, so the pinned copy sets the production host by hand.

### G-11: `live_mode_not_approved` and sibling 403 codes (closed: decision below)

Shown as an example on the 403 response in the spec, and present in `errors.json` along with `live_key_not_allowed`, `live_payouts_not_enabled`, `test_mode_only`, `merchant_suspended` and others.

**Decision:** `live_mode_not_approved` gets its own typed error (HANDOVER.md 2). The other 403 codes map to a general permission error that carries the code.

### G-12: Resources outside the handover list (closed 2026-12-18)

The spec also has customers, banks (list, resolve) and virtual accounts (including the test-only `simulate-payment`), which HANDOVER.md doesn't list.

**Decision (Azeem):** SDKs wrap all three. They have their own milestone in each language spec, after payment links.

### G-13: `DELETE /products/{id}` archives (closed: decision below)

The operation is `archiveProduct`: it stops sales and existing subscriptions keep renewing. SDK method names say `archive`, not `delete`, to match.

### G-14: Request ID header (closed 2026-12-19)

Every response declares `X-Request-ID`, the same value as `meta.request_id`. In a replayed idempotent response the body keeps the original request's ID, so the two differ. A client may send its own ID of 1 to 128 letters, digits, `.`, `_`, `:` or `-`; any other value is replaced.

**Decision:** SDKs read the request ID from `error.request_id` or `meta.request_id`, then from the `X-Request-ID` header when the body is unreadable, such as a proxy's HTML error. They never send one.

### G-15: Recorded responses differ from the schemas (closed 2026-12-19)

The examples were recorded again against staging, and every recorded response for an operation in the spec validates against its schema.

- The successful transaction responses (initialize, verify, list, retrieve) are still the 2026-12-18 recordings. The staging account has no balance account, so it couldn't create a transaction. They match the current schema.
- The `listSubscriptionInvoices` recording is an empty page, because the subscription is in a free trial. Fixtures that need an invoice build it from `SubscriptionInvoiceResource`.
- Recordings still include legacy plan operations (`createPlan`, `listPlans`, …); these are ignored (G-09).

### G-16: `GET /banks` needs a key (closed 2026-12-19)

The endpoint used to be public. Azeem decided that it needs an API key like every other endpoint, and the spec now says so. SDKs always send the key.

### G-17: A POST without a body is blocked before it reaches the API (workaround)

On staging, a POST with an empty body gets an HTML `403 Forbidden` page from the web server or its firewall, not an API error. This was seen on 2026-12-19 on `POST /customers` and `POST /banks/resolve`; the same requests with a JSON body reached the API. Production was not checked. It matters for `POST /subscriptions/{id}/cancel`, where every body field is optional.

**Ask:** let empty POST bodies through to the API.

**Decision:** SDKs send at least `{}` on every POST.
