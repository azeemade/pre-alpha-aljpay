# Common behaviour for every SDK

Status: draft for review · Applies to: `php/`, `go/`, `rust/` (and `mcp/` through the Go SDK)

This spec is the contract the language specs implement. When a language spec disagrees with this one, this one wins, unless the language spec names the deviation and gives its reason. Gaps in the API description are tracked in [`../spec-gaps.md`](../spec-gaps.md) and referenced here as G-nn.

## 1. Goal and non-goals

**Goals**

- Give PHP, Go and Rust developers an idiomatic, typed client for the Alajepay API that behaves the same in every language: same configuration, same retry rules, same error codes, same pagination, same webhook checks.
- Prove that sameness with one set of language-neutral conformance fixtures.
- Be safe by default: test mode, no floats for money, no retried payments without an idempotency key, no keys in logs.

**Non-goals**

- Being official, or competing with the generated official SDKs.
- Dashboard-only endpoints, naira amounts, OAuth or session auth. SDKs use secret API keys only.
- Legacy plan endpoints and fields (G-09).
- Blocking/synchronous Rust, or a hosted MCP server.

## 2. Public API surface

Names below are language-neutral; each language spec spells them idiomatically (`list_all` in Rust, `ListAll` in Go, `all` in PHP).

### 2.1 Client construction and configuration

| Option | Default | Notes |
|---|---|---|
| `secret_key` | required | `sk_test_…` or `sk_live_…`. Empty, or with any other prefix, is a configuration error raised at construction (restricted keys revisited when P0-7 lands). |
| `base_url` | `servers[0].url` from `spec/openapi.json` | Override for mocks and staging. Must be `https`, except `http://localhost`, `http://127.0.0.1` and `http://[::1]` for tests. Trailing slash optional. See G-10. |
| `timeout` | 30 s | Per attempt, covering connect + response. |
| `max_retries` | 2 | Retries after the first attempt, so at most 3 attempts. `0` turns retries off. |
| `app_info` | unset | Optional `name/version` appended to the user agent, so merchants can identify their integration. |
| `debug_hook` | unset | See section 5.6. |
| HTTP client | language default | Injectable for proxies and tests. |

A `from_environment()` constructor reads `PRE_ALPHA_ALJPAY_SECRET_KEY` and, if set, `PRE_ALPHA_ALJPAY_BASE_URL`. No other environment variables are read.

The client exposes its **mode** (`test` or `live`), derived from the key prefix, so callers and the MCP server can refuse live mode without a request.

### 2.2 Resources and operations

Priority order follows HANDOVER.md section 2. Paths are relative to the base URL. "Idem." marks operations whose spec declares `Idempotency-Key` (G-05); "create" means only the row's `create`.

| Resource | Operation | HTTP | Idem. | Returns |
|---|---|---|---|---|
| transactions | `initialize(params)` | `POST /transactions/initialize` | yes | `{reference, checkout_url}` |
| | `verify(reference)` | `GET /transactions/verify/{reference}` | | verification result |
| | `list(params)` / `list_all(params)` | `GET /transactions` (`status`, `type`, `channel`, `customer_id`, `from`, `to`) | | page / iterator of Transaction |
| | `retrieve(id)` | `GET /transactions/{id}` | | Transaction |
| payouts | `create(params)` | `POST /payouts` | yes | Payout |
| | `list(params)` / `list_all(params)` | `GET /payouts` (`status`) | | page / iterator of Payout |
| | `retrieve(reference)` | `GET /payouts/{reference}` | | Payout |
| payout batches | `create(params)` | `POST /payouts/batch` | yes | PayoutBatch (G-03) |
| | `retrieve(reference)` | `GET /payouts/batch/{reference}` | | PayoutBatch (G-03) |
| products | `create`, `retrieve`, `update`, `list`, `list_all` | `/products` (`is_active`, `search`) | create | Product (G-03) |
| | `archive(id)` | `DELETE /products/{id}` | | nothing (G-13) |
| prices | `create`, `retrieve`, `update` (`nickname`, `is_active`, `metadata` only), `list`, `list_all` | `/prices` (`product`, `type`, `is_active`) | create | Price |
| subscriptions | `create`, `retrieve`, `update`, `list`, `list_all` | `/subscriptions` (`status`, `customer_id`, `price_id`, `product_id`) | create | Subscription (G-03) |
| | `cancel(id, params)` | `POST /subscriptions/{id}/cancel` | yes | Subscription |
| | `list_invoices(id, params)` / `list_all_invoices(id, params)` | `GET /subscriptions/{id}/invoices` | | page / iterator of SubscriptionInvoice |
| payment links | `create`, `retrieve`, `update`, `list`, `list_all` | `/payment-links` | create | PaymentLink |
| customers | `create`, `retrieve`, `update`, `list`, `list_all` | `/customers` | create | Customer |
| banks | `list(type)` | `GET /banks` (`type`: `payout` or `ussd`) | | list of Bank, not paginated |
| | `resolve(params)` | `POST /banks/resolve` | | `{account_name, account_number, bank_code}` |
| virtual accounts | `create`, `retrieve`, `list`, `list_all` | `/virtual-accounts` | create | VirtualAccount |
| | `simulate_payment(params)` | `POST /virtual-accounts/simulate-payment` | yes | `{reference, status, amount}` |
| webhooks | `verify(payload, headers, secret, options)` | none (local) | | Event, or a signature error |

Behaviour notes that every SDK documents on the method:

- `subscriptions.update`: price and quantity changes take effect at the next renewal and are never charged mid-period; `card_token` takes effect now.
- `subscriptions.cancel`: immediately by default, or at the end of the period with `at_period_end: true`. The customer is not charged again either way.
- `payment_links.update` is a `PUT` that takes the full create body, so it replaces the link (G-03 notes the loose fields).
- `prices.update`: the amount, currency, interval and type can't change. Create a new price and deactivate the old one (G-02).
- `customers.update`: only the fields sent are changed, and the email can't be changed.
- `banks.list`: some payout banks have an empty `code`. SDKs return them as sent; a payout needs a non-empty code.
- `virtual_accounts.simulate_payment`: test mode only. It moves no money.
- `transactions.initialize`: `amount` is optional when `price` is given (amount = price × quantity).

### 2.3 Per-request options

Every operation accepts optional per-request options:

- `idempotency_key`: overrides the generated key (idempotent operations only).
- `timeout`, `max_retries`: override the client defaults for this call.

## 3. Types

### 3.1 Wire format

- JSON, UTF-8, `snake_case` field names exactly as in `spec/openapi.json`. Language models map to idiomatic names (camelCase in PHP and Go) but serialise back to the wire names.
- **Success envelope:** `{status: true, message, data, meta}`. SDKs unwrap `data` and keep `meta.request_id` on the result (section 3.6). `message` is not exposed as data; it is human text.
- **Unknown fields are ignored.** New API fields must never break decoding (forward compatibility). `meta.links` is declared but not exposed, because pagination uses page numbers.
- **Optional versus null:** request fields that are optional are left out of the JSON when the caller doesn't set them. SDKs never send `null` unless the caller explicitly asks to clear a nullable field (only where the spec types the field as nullable).

### 3.2 Money

- Every amount is an integer number of **kobo** in a signed 64-bit type. ₦2,500.00 is `250000`. There is no float anywhere on the money path: not in models, not in helpers, not in tests.
- Response amounts are decoded as integers. A fractional value is a decode error that names the field (G-02).
- Currency is a separate ISO 4217 string; the API defaults to `NGN`. SDKs don't validate currency codes beyond "three uppercase letters" (the API is the authority).
- Formatting helpers (e.g. `₦2,500.00`) are optional and, if present, use integer arithmetic only.

### 3.3 IDs and references

- IDs are opaque strings (`txn_…`, `po_…`, `cus_…`). SDKs never parse or validate prefixes.
- Rust uses newtypes per resource; PHP and Go use plain strings (documented per language).
- Path parameters are URL-encoded by the SDK.

### 3.4 Timestamps

- The API sends ISO 8601 strings with an offset (`2026-11-08T21:00:42+00:00`), or `null`.
- SDKs expose them as the language's timestamp type (PHP `DateTimeImmutable`, Go `time.Time`, Rust: see rust.md open questions), nullable where the spec allows null.
- Date-time request fields (e.g. payment link `expiry_date`) are sent as RFC 3339 in UTC.

### 3.5 Enums

Enums in the spec (statuses, types, intervals, channels) are modelled as enums, but **an unknown value from the API must decode**, not fail. Each language keeps the raw string for unknown values (PHP: an `Unknown` case plus the raw string; Go: a string type with constants; Rust: `#[non_exhaustive]` with an `Unknown(String)` variant).

### 3.6 Response metadata

Every result carries the `request_id` from `meta` (or from the error body), so callers can quote it to support. List results also carry the pagination fields (section 6).

### 3.7 Metadata

`metadata` is a JSON object of string keys to arbitrary JSON values, passed through unchanged.

## 4. Errors

### 4.1 Shape

One base error type, `AlajepayError` in spirit (each language names it idiomatically), carrying:

| Field | Source |
|---|---|
| `http_status` | HTTP status, or none for errors that never reached the API |
| `type` | `error.type` (see `spec/errors.json` `types`) |
| `code` | `error.code`, else `error_code` lower-cased, else derived from status (G-01) |
| `message` | `error.message`, else top-level `message` |
| `param` | `error.param` when present |
| `field_errors` | `error.details[]` as `{field, code, message}`; or the legacy `{errors: {field: [message]}}` shape with `code` empty |
| `request_id` | `error.request_id`, else `meta.request_id`, else the `X-Request-ID` header (G-14) |
| `doc_url` | `error.doc_url` when present |
| `retry_after` | parsed `Retry-After`, on retryable errors |

The original response body is kept for debugging but is never included in the error's string form (it may contain customer data).

### 4.2 Hierarchy and mapping

Map on `type` first, then on `code` for the special cases, then on HTTP status when the body is unreadable.

| Error class | `type` | Status fallback | Notes |
|---|---|---|---|
| `ValidationError` | `invalid_request_error` with code `validation_failed` | 422 | has `field_errors` |
| `InvalidRequestError` | `invalid_request_error` (other codes) | 400, 405, 413, other 422 | |
| `AuthenticationError` | `authentication_error` | 401 | |
| `PermissionError` | `permission_error` | 403 | |
| ↳ `LiveModeNotApprovedError` | code `live_mode_not_approved` | | message: "This live key belongs to an account that isn't approved for live mode yet. Finish onboarding in the dashboard, and use your test key (sk_test_…) until you're approved." |
| `NotFoundError` | `not_found_error` | 404 | |
| `ConflictError` | `conflict_error` | 409 | |
| `IdempotencyError` | `idempotency_error` | | `idempotency_key_reused`, `invalid_idempotency_key`, `idempotency_request_in_progress` |
| `RateLimitError` | `rate_limit_error` | 429 | has `retry_after` |
| `ServerError` | `api_error`, `provider_error` | 5xx | |
| `ApiError` (base) | anything else | | unknown types still produce a typed error |

Errors that never got a response:

| Error class | When |
|---|---|
| `ConnectionError` | DNS, TLS, connection refused or reset, timeout. Says whether the request may have reached the server. |
| `DecodeError` | 2xx body that doesn't match the model, including a fractional amount. |
| `ConfigurationError` | Bad key or base URL at construction. |
| `WebhookSignatureError` | Section 7. Not a subclass of the API error. |

Each language lets callers branch on the class (`instanceof`, `errors.As`/`errors.Is`, `match`) and on the `code` string. Codes not in `errors.json` still produce the right class by `type`.

## 5. Transport

### 5.1 Request headers

| Header | Value |
|---|---|
| `Authorization` | `Bearer <secret_key>` |
| `Accept` | `application/json` |
| `Content-Type` | `application/json` (requests with a body only). A POST always has a body, at least `{}` (G-17). |
| `User-Agent` | `pre-alpha-aljpay-<lang>/<version>` plus ` <runtime>/<version>` (e.g. `PHP/8.4.1`, `go1.27.4`, `rustc/1.85`), plus ` <app_info>` when set |
| `Idempotency-Key` | idempotent operations only (5.3) |

### 5.2 Retries

An attempt is retried when **all** of these hold:

1. Attempts so far ≤ `max_retries`.
2. The request is safe to repeat: the method is `GET`, or it is a `POST` that carries an `Idempotency-Key`. `PUT` and `DELETE` are not retried automatically (G-05).
3. The failure is retryable:
   - a connection error or timeout;
   - HTTP 429, 500, 502, 503 or 504;
   - HTTP 409 with code `idempotency_request_in_progress`.

The delay before retry *n* (n = 1, 2, …):

- If the response has `Retry-After` (seconds, or an HTTP date), wait that long. If it exceeds 60 s, do not retry: return the error with `retry_after` set, so the caller decides.
- Otherwise use exponential backoff with full jitter: `random(0, min(8 s, 0.5 s × 2^(n-1)))`.

Sleeping goes through an injectable clock/sleeper so tests run instantly and can assert the delays. Cancelling the call (context, future drop, or timeout) stops retrying at once.

### 5.3 Idempotency keys

- Only the operations marked "Idem." in section 2.2 send the header: every POST except `banks.resolve` (G-05).
- If the caller doesn't supply a key, the SDK generates a random **UUIDv4** once per call and reuses it on every retry of that call.
- The key in use is exposed on the result and on the error, so a caller can retry later with the same key.
- A caller-supplied key on an operation that doesn't accept one is a usage error. It is never silently dropped.

### 5.4 Timeouts

`timeout` applies to each attempt. The language's own cancellation (context deadline, future cancellation) bounds the whole call, retries included.

### 5.5 Responses

- 2xx: decode the envelope, unwrap `data`. `DELETE /products/{id}` returns no data; the SDK returns nothing (or `void`/`()`).
- Non-2xx: build the error (section 4). A non-JSON error body (e.g. a proxy's HTML 502) still produces the status-based error class with a generic message.

### 5.6 Debug hook

An optional callback (or `slog.Logger` in Go) receives one event per attempt:

`{method, url, attempt, status | error, duration_ms, request_id, idempotency_key, retry_in_ms}`

- The URL never contains secrets (keys travel in headers only).
- Headers are not passed, except `Authorization` as `Bearer sk_test_…[REDACTED]` (prefix only), so the mode is visible but the key isn't.
- Request and response bodies are **not** included; they can hold customer data.
- A test asserts that the full key never appears in any hook output.

## 6. Pagination

Paginated lists use `page` and `per_page` query parameters and return a `meta` with `current_page`, `last_page`, `per_page`, `total`, `from`, `to`.

- **Single page:** `list(params)` returns a `Page<T>` with `data`, `current_page`, `last_page`, `per_page`, `total`, `has_more` (`current_page < last_page`), `request_id`, and a way to fetch the next page.
- **Auto-pagination:** `list_all(params)` returns a lazy iterator (PHP generator, Go `iter.Seq2[T, error]`, Rust `Stream<Item = Result<T>>`). It fetches page 1, yields each item, and fetches `current_page + 1` until `current_page >= last_page`. Errors are yielded and stop iteration. Only one page is held in memory.
- Filters in `params` are repeated on every page request.
- `per_page` defaults to the API default (20) unless the caller sets it. The API lowers anything above 100 to 100 (G-04), so `per_page` on the page reports the size actually used.

## 7. Webhook verification

Status: **ready to build (G-08).** The pinned spec documents the events and the signature. Production still signs the old way, so no SDK is released with this until production is updated.

Intended API:

```
verify(payload: raw bytes, headers: map, secret: string, tolerance = 300 s, now = clock) -> Event
```

Steps, each failing with `WebhookSignatureError{reason}`:

1. Use the **raw** request body exactly as received. Never re-encode parsed JSON. (`reason: missing_payload`)
2. Read `X-Alaje-Signature` (`sha256=<hex>`) and `X-Alaje-Timestamp` (Unix seconds); reject if either is missing or malformed. (`missing_signature`, `malformed_signature`, `missing_timestamp`, `malformed_timestamp`)
3. Compute HMAC-SHA256 with the endpoint secret over `<timestamp>.<raw body>`, using the timestamp exactly as received, and compare in **constant time**. (`signature_mismatch`)
4. Reject if `|now − timestamp| > tolerance`. (`timestamp_outside_tolerance`) The tolerance defaults to 300 s and can be set per call; it may not be turned off.
5. Parse the JSON into an `Event {event, data, timestamp}`, with `data` decoded by event name into the type listed in G-08. An event the SDK doesn't know keeps `data` as raw JSON and is not an error. (`invalid_payload`)

The older signature, over the body alone, is never accepted: falling back to it would bypass the replay check.

## 8. Testing

Every SDK has three layers:

1. **Unit tests** for pure logic: error mapping, retry decisions and delays, idempotency key handling, pagination, money decoding, enum fallback, key redaction, configuration validation.
2. **Conformance runner** that replays every fixture in `conformance/` against a local mock HTTP server (section 8.1). It runs in CI for every SDK on every change to `spec/**` or `conformance/**`.
3. **Live smoke test** (optional): runs only when `PRE_ALPHA_ALJPAY_SMOKE=1` and `PRE_ALPHA_ALJPAY_SECRET_KEY` starts with `sk_test_`. It **refuses to run with a live key**. It initialises a transaction, lists transactions and verifies the reference. It is not part of CI until a CI test merchant exists (P0-6).

### 8.1 Conformance fixtures

One JSON file per case, at `conformance/<resource>/<case>.json`. The format is defined by the JSON Schema at `conformance/fixture.schema.json`. `scripts/check-conformance.py` checks every fixture against that schema and the pinned spec, in CI.

Runners load `conformance/*/*.json`. The schema sits one level up, so it is never loaded as a fixture.

```json
{
  "id": "payouts.create-503-then-201",
  "description": "A 503 with Retry-After is retried after that delay with the same idempotency key.",
  "status": "stable",
  "operation": "payouts.create",
  "config": { "max_retries": 2 },
  "input": {
    "params": { "amount": 10000, "bank_code": "901", "account_number": "0000000000" },
    "options": { "idempotency_key": "fixture-key-1" }
  },
  "exchanges": [
    {
      "request": {
        "method": "POST",
        "path": "/payouts",
        "headers": { "Idempotency-Key": "fixture-key-1", "Content-Type": "application/json" },
        "headers_present": ["Authorization", "User-Agent"],
        "body": { "amount": 10000, "bank_code": "901", "account_number": "0000000000" }
      },
      "response": { "status": 503, "headers": { "Retry-After": "2" }, "body": { "…": "error envelope" } }
    },
    {
      "request": {
        "method": "POST",
        "path": "/payouts",
        "headers": { "Idempotency-Key": "fixture-key-1" },
        "body": { "amount": 10000, "bank_code": "901", "account_number": "0000000000" }
      },
      "response": { "status": 201, "body": { "…": "success envelope" } }
    }
  ],
  "expect": {
    "result": { "reference": "inv-2041", "amount": 10000, "status": "successful" },
    "sleeps_ms": [2000]
  }
}
```

Rules:

- `id` is the file path without `.json`, with `.` for `/`.
- `operation` is a language-neutral name (`<resource>.<method>`); each runner keeps a table mapping it to its own method.
- `input.path` holds arguments that go in the URL path, such as `{"reference": "ALJ_CONF001_ABC"}`. `input.params` uses wire (snake_case) names; each SDK builds its typed params from it.
- The mock asserts each request in order: method, path, query, the listed `headers` (exact), `headers_present` (exist), `headers_absent` (not sent), and `body` (JSON equality). A `query` or `body` left out means the request must not have one. An unexpected extra request fails the case.
- `expect.result` is a **subset** match against the SDK result serialised back to wire names; arrays must have the same length. For a page it covers `data` and the pagination fields; for `list_all` it is the array of every item yielded, and each request sends `page`, including the first. `expect.error` instead gives `{class, code, http_status, param?, request_id?, field_errors?}`, with `class` from the table in section 4.2. `expect.request_id` and `expect.idempotency_key` check what the SDK exposes next to the result or error.
- `expect.sleeps_ms` lists exact delays for `Retry-After`; `expect.sleeps_ms_range` gives `[min, max]` pairs for jittered backoff. Runners replace the SDK's sleep with a recorder, so no test waits. With neither field, the SDK must not sleep.
- `status: "provisional"` marks fixtures built on an open gap rather than the spec or a recording. They still run and must pass; the flag only tells reviewers why the shape may change.
- Webhook fixtures use `"operation": "webhooks.verify"` with `input: {payload, headers, secret, now, tolerance?}` and no `exchanges`.
- Seed bodies from `spec/examples.json` where a recording exists. Fixtures contain test-mode data only, with `example.com` emails and no real keys (the key used is `sk_test_conformance`, or `sk_live_conformance` through `config.secret_key` where a live key is the point of the case).

Required cases (HANDOVER.md 4.3):

| Case | Fixture |
|---|---|
| Success | one per operation in section 2.2 |
| Validation error (422) | `transactions/initialize-422.json`, `payouts/create-422.json` |
| Auth failure (401) | `transactions/list-401.json` |
| `live_mode_not_approved` (403) | `transactions/initialize-403-live-mode-not-approved.json` |
| 404 | `transactions/retrieve-404.json` |
| 429 with `Retry-After` | `transactions/list-429-retry-after.json` |
| 5xx then retry | `payouts/create-503-then-201.json`; plus `banks/resolve-500-not-retried.json` (POST without idempotency: no retry) |
| Pagination over three pages | `transactions/list-all-three-pages.json` |
| Webhooks: valid, tampered, too old | `webhooks/valid.json`, `webhooks/tampered.json`, `webhooks/too-old.json` |
| POST with no parameters sends `{}` | `subscriptions/cancel-empty-body.json` |

## 9. Packaging and release

- Each package has its own SemVer version starting at `0.1.0`, below 1.0 while pre-alpha, and its own `CHANGELOG.md` (Keep a Changelog).
- The SDK's own version (used in the user agent) is a constant in source, and a test checks it against the changelog's latest released heading. For Rust, it comes from `CARGO_PKG_VERSION`.
- Releases are annotated tags on `main` (HANDOVER.md 5.3), made only when Azeem asks, checked by `scripts/check-tag.sh --strict`.
- Every package description and README starts with "Unofficial".

## 10. Milestones

Cross-cutting pull requests that the language milestones depend on:

| # | PR | Branch |
|---|---|---|
| C1 | Fixture JSON Schema, CI validation, fixtures for transactions (success, 401, 403, 404, 422, 429, pagination) | `test/conformance-transactions` |
| C2 | Fixtures for payouts and payout batches, including retries | `test/conformance-payouts` |
| C3 | Fixtures for products, prices and subscriptions | `test/conformance-catalog-subscriptions` |
| C4 | Fixtures for payment links | `test/conformance-payment-links` |
| C5 | Fixtures for customers, banks and virtual accounts, including the no-retry case | `test/conformance-customers-banks-accounts` |
| C6 | Webhook fixtures | `test/conformance-webhooks` |

## 11. Open questions

1. **Unknown key prefixes:** rejecting anything other than `sk_test_`/`sk_live_` is strict. Is that right until restricted keys exist (P0-7)?
2. **Retry-After cap:** is 60 s the right ceiling before handing the error back to the caller?
3. **"fetch" versus "retrieve":** HANDOVER.md says "fetch"; the spec's operation IDs say `retrieve…`. This spec uses `retrieve` to match the API. Confirm.
