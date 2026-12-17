# Spec gaps

Places where `spec/openapi.json` is silent, unclear or wrong, and what the SDKs do about each. SDKs never invent behaviour to fill a gap: they either leave the feature out, keep it behind a switch that is off until the gap closes, or follow a documented decision below.

Status values: **open** (no decision; ask Azeem), **workaround** (SDKs follow the decision noted), **blocked** (waiting on Phase 0 work in `alaje-api`), **closed** (fixed in the pinned spec).

Where a gap mentions what `alaje-api` code does, that is a note for the API team, not licence for the SDKs to rely on it: until the spec says it, it isn't contract.

## Phase 0 tracker (HANDOVER.md section 2.1)

| # | Phase 0 item | Status | What the pinned spec shows | SDK switch |
|---|---|---|---|---|
| P0-1 | Spec complete: every endpoint, body, response and error | blocked | Only `422` is documented as an error. Several 2xx responses have no `data` schema (see G-03). | none; gaps listed below |
| P0-2 | Same pagination and error envelope everywhere | blocked | Paginated lists share one `meta` shape. `GET /subscriptions/{id}/invoices` has no `meta` and no `page`. The error envelope is not in the spec (G-01). | none |
| P0-3 | Dated API version header | blocked | No version header anywhere. | `apiVersion` config option exists but sends nothing until set (G-07) |
| P0-4 | `Idempotency-Key` on POST, `Retry-After` on 429/503 | blocked (partial) | `Idempotency-Key` is declared on 3 of 12 POSTs. No `429`/`503` responses and no `Retry-After` header are declared. | retries of POST limited to endpoints that declare the header (G-05, G-06) |
| P0-5 | Webhooks signed with a timestamp | blocked | Webhooks are not in the spec at all (G-08). | webhook verification ships without replay protection only if Azeem agrees (G-08) |
| P0-6 | Test merchant for CI | blocked | n/a | live smoke tests stay disabled; conformance runs on mocks only |
| P0-7 | Restricted (scoped) API keys | blocked | One `secretKey` bearer scheme; no scopes. | MCP restricted-key support stays off |

## Gaps

### G-01: Error envelope is not described (workaround)

The spec documents only `422` (`ValidationException`: `{message, errors: {field: [string]}}`). No `400`, `401`, `403`, `404`, `409`, `429` or `5xx` responses are declared, and the envelope those use is not in the spec.

`spec/errors.json` lists the codes, types, statuses and retryability. The pinned recordings in `spec/examples.json` (422 on `createCustomer`, `initializeTransaction`, `createPayout`; 404 on `retrieveCustomer`) all use one envelope that contradicts the declared 422 schema:

```json
{"status": false, "message": "…", "error_code": "VALIDATION_FAILED",
 "error": {"type": "invalid_request_error", "code": "validation_failed", "message": "…",
           "param": "email", "details": [{"field": "email", "code": "required", "message": "…"}],
           "doc_url": "…", "request_id": "…"},
 "data": null, "meta": {"timestamp": "…", "request_id": "…"}}
```

**Ask:** add a shared `ErrorResponse` component and reference it from every operation for each status it can return; make 422 use the same envelope.

**Decision (workaround):** SDKs parse the recorded envelope above, because it is what the pinned recordings show. The parser is tolerant: it reads `error.code`, falls back to `error_code` lower-cased, then to the declared `{message, errors}` 422 shape, then to the HTTP status alone. Conformance fixtures for statuses with no recording (401, 403, 409, 429, 5xx) are marked `provisional` until this closes.

### G-02: Response amounts are typed `number` (open)

Request amounts are `integer` (kobo). Response amounts are `["number", "null"]` on `TransactionResource.amount/fee/net_amount`, `PriceResource.amount`, `PaymentLinkResource.amount/total_collected`, `SubscriptionResource.amount` and `SubscriptionInvoiceResource.amount`. Descriptions say "in kobo (dashboard sessions get naira)", and every recorded example is a whole number. `UpdatePriceRequest.amount` is typed `string`.

**Ask:** type every API-key amount as `integer` and `UpdatePriceRequest.amount` as `integer`.

**Until then:** SDKs model these as integer kobo (money is never a float) and fail decoding with a clear error if the API ever sends a fractional value. `UpdatePriceRequest.amount` is sent as an integer.

### G-03: Missing response schemas (open)

`data` has no schema on: `POST /products`, `GET /products/{id}`, `PUT /products/{id}`, `POST /subscriptions`, `GET /subscriptions/{id}`, `PUT /subscriptions/{id}`, `POST /subscriptions/{id}/cancel`, `POST /payouts/batch`, `GET /payouts/batch/{reference}`. Some fields inside resources also have no type: `TransactionResource.channel/gateway/ip_address/bank_name/timeline[]`, `PaymentLinkResource.price/tenant_code`, `SubscriptionResource.price/plan`, `CreatePriceRequest.interval`, `CreatePaymentLinkRequest.status/payment_methods`.

**Ask:** reference `ProductResource`, `SubscriptionResource` and `PayoutBatchResource` (which already exist), and type the loose fields.

**Until then:** SDKs return the matching existing resource model where the recorded example in `spec/examples.json` confirms the shape; untyped fields are exposed as raw JSON values, not guessed types.

### G-04: Pagination is incomplete (open)

- `GET /transactions` has only `page`/`per_page`; no filters (status, date range, customer) and no documented ordering beyond "newest first".
- `GET /subscriptions/{id}/invoices` takes no `page`/`per_page` and returns no `meta`.
- No maximum `per_page` is documented.

**Until then:** auto-pagination walks `meta.current_page` up to `meta.last_page`. The invoices list is exposed as a single non-paginated call.

### G-05: `Idempotency-Key` only on three endpoints (blocked on P0-4)

Declared on `POST /transactions/initialize`, `POST /payouts` and `POST /payouts/batch` only. The other POSTs (customers, virtual accounts, payment links, prices, products, subscriptions, cancel, bank resolve, simulate payment) don't accept it. The spec does not say how long keys are kept or what a replayed response looks like. `errors.json` has `invalid_idempotency_key` (400), `idempotency_key_reused` (422) and `idempotency_request_in_progress` (409, retryable).

**Decision (workaround):** SDKs generate a UUIDv4 key and send it only on POSTs that declare the header, and only those POSTs are retried. Other POSTs are never retried automatically. `409 idempotency_request_in_progress` is retried like a 429.

### G-06: Rate limits and `Retry-After` are undocumented (blocked on P0-4)

No `429` or `503` responses, no `Retry-After` header and no rate-limit headers are declared. `errors.json` marks `rate_limit_exceeded` (429), `payment_service_unavailable` (503), `external_service_error` (502), `idempotency_request_in_progress` (409) and `internal_error` (500) as retryable.

**Decision (workaround):** retry on network errors and on the statuses above. Honour `Retry-After` (seconds or HTTP date) when present, otherwise use backoff. The policy is in `docs/specs/common.md`.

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

### G-10: Base URL (open)

`servers[0].url` is `https://api.alaje.clocksurewise.com/api/v1`, while other material mentions `api.alajepay.com`. There is one server for both modes; the mode comes from the key.

**Ask:** which host is the long-term production base URL? SDKs default to the spec's `servers[0].url` and allow an override (`PRE_ALPHA_ALJPAY_BASE_URL`).

### G-11: `live_mode_not_approved` and sibling 403 codes (workaround)

Not in the spec; present in `errors.json` along with `live_key_not_allowed`, `live_payouts_not_enabled`, `test_mode_only`, `merchant_suspended` and others.

**Decision:** `live_mode_not_approved` gets its own typed error (HANDOVER.md 2). The other 403 codes map to a general permission error that carries the code.

### G-12: Resources outside the handover list (workaround)

The spec also has customers, banks (list, resolve) and virtual accounts (including a test-only `simulate-payment`). The handover's priority list doesn't mention them.

**Decision:** not wrapped in the first milestones. Customers and banks are likely needed (payouts need bank codes and account resolution) and are proposed as optional milestones in each package spec, for Azeem to confirm.

### G-13: `DELETE /products/{id}` archives (note)

The operation is `archiveProduct`: it stops sales and existing subscriptions keep renewing. SDK method names say `archive`, not `delete`, to match.

### G-14: Request ID header (open)

Responses carry `meta.request_id`, but the spec doesn't say whether an `X-Request-ID` response header exists or whether clients may send their own.

**Until then:** SDKs read the request ID from `meta.request_id` (or `error.request_id`) and never send one.

### G-15: Recorded responses differ from the schemas (open)

`spec/examples.json` shows fields and types the schemas don't:

- Paginated `meta` also carries `links` (Laravel paginator links), which the schema omits.
- `TransactionResource.metadata` is a JSON object in recordings but typed `array | null`; `PaymentLinkResource.metadata` likewise.
- `TransactionResource.customer.email` is `null` on payout debits, but the schema implies a string.
- Recordings include legacy plan operations (`createPlan`, `listPlans`, …); these are ignored (G-09).

**Until then:** SDKs ignore unknown fields (`links`), model `metadata` as a JSON object map, and make the nested customer `email` and `name` nullable.
