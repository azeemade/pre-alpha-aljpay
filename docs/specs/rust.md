# Rust SDK: `pre-alpha-aljpay` crate

Status: draft for review · Phase 4 (about 3–4 weeks) · Implements [`common.md`](common.md)

## 1. Goal and non-goals

**Goals**

- An unofficial, async-only Rust client on tokio and reqwest (rustls), with strong types: newtype IDs, `Kobo(i64)`, `#[non_exhaustive]` enums and a `thiserror` error enum.
- Builders for requests, so optional fields read clearly and new fields aren't breaking changes.
- Rustdoc that explains the language features used: newtypes, builders, `Stream`, `#[non_exhaustive]`, `?` and error conversion.

**Non-goals**

- A blocking client, or runtimes other than tokio.
- native-tls/OpenSSL.
- `unsafe` code (`unsafe_code = "forbid"` is already in `Cargo.toml`).

## 2. Public API surface

### 2.1 Client

```rust
use pre_alpha_aljpay::{Client, Kobo};

let client = Client::new("sk_test_xxx")?;

let client = Client::builder()
    .secret_key("sk_test_xxx")
    .base_url("http://127.0.0.1:8080")?
    .timeout(std::time::Duration::from_secs(10))
    .max_retries(2)
    .app_info("my-shop", "1.4.0")
    .debug_hook(|event| eprintln!("{event}"))
    .http_client(reqwest::Client::new())
    .build()?;

let client = Client::from_env()?;
client.mode(); // Mode::Test or Mode::Live
```

`Client` is `Clone` (an `Arc` inside) and `Send + Sync`, so it can be shared across tasks.

### 2.2 Resources and methods

Resource handles are cheap borrowing accessors:

```rust
use pre_alpha_aljpay::transactions::InitializeTransaction;

let init = client
    .transactions()
    .initialize(
        InitializeTransaction::builder("ada@example.com")
            .amount(Kobo(250_000))
            .callback_url("https://example.com/paid")
            .build(),
    )
    .idempotency_key("order_1042")   // per-request options chain on the call
    .await?;
```

Each method returns a request value that implements `IntoFuture`, so per-request options (`.idempotency_key()`, `.timeout()`, `.max_retries()`) chain before `.await`. Rustdoc explains `IntoFuture`.

| Handle | Methods |
|---|---|
| `transactions()` | `initialize(params)`, `verify(&Reference)`, `list(params)`, `list_all(params) -> impl Stream`, `retrieve(&TransactionId)` |
| `payouts()` | `create`, `retrieve(&PayoutReference)`, `list`, `list_all` |
| `payout_batches()` | `create`, `retrieve(&BatchReference)` |
| `products()` | `create`, `retrieve`, `update`, `list`, `list_all`, `archive(&ProductId) -> ()` |
| `prices()` | `create`, `retrieve`, `update`, `list`, `list_all` |
| `subscriptions()` | `create`, `retrieve`, `update`, `list`, `list_all`, `cancel(&SubscriptionId, CancelSubscription)`, `list_invoices(&SubscriptionId, ListInvoices)`, `list_all_invoices(&SubscriptionId, ListInvoices)` |
| `payment_links()` | `create`, `retrieve`, `update`, `list`, `list_all` |
| `customers()` | `create`, `retrieve`, `update`, `list`, `list_all` |
| `banks()` | `list(BankListType) -> Vec<Bank>`, `resolve(params) -> ResolvedBankAccount` |
| `virtual_accounts()` | `create`, `retrieve`, `list`, `list_all`, `simulate_payment(params) -> SimulatedPayment` |
| `webhook::verify(payload: &[u8], headers: &http::HeaderMap, secret: &str, options)` | returns `webhook::Event` |

Builders: `Params::builder(required...)` takes the required fields as arguments, then optional setters, then `build()` (infallible, because required fields can't be missing). Params structs are `#[non_exhaustive]` so new optional fields are additive.

## 3. Types

- **Money:** `#[derive(Copy, Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize)] pub struct Kobo(pub i64);` with `Display` as `₦2,500.00` (integer maths) and a custom `Deserialize` that accepts `30000` and `30000.0` but rejects fractions (G-02). Checked arithmetic helpers (`checked_add`, `checked_mul(u32)`); no `From<f64>`.
- **IDs:** newtypes per resource (`TransactionId`, `PayoutReference`, `ProductId`, `PriceId`, `SubscriptionId`, `PaymentLinkId`, `CustomerId`), `#[serde(transparent)]`, with `AsRef<str>` and `Display`. They stop a `PriceId` being passed where a `ProductId` is expected.
- **Enums:** `#[non_exhaustive]` with `#[serde(rename_all = "snake_case")]` and a catch-all `#[serde(other)] Unknown` variant, so new API values decode. (`serde(other)` can't keep the raw string; question 3.)
- **Timestamps:** see question 2. The baseline crates have no date type.
- **Metadata:** `serde_json::Map<String, serde_json::Value>`.
- **Untyped fields** (G-03): `serde_json::Value`.
- **Response structs:** `#[non_exhaustive]`, public fields, `Deserialize` plus `Serialize` (the conformance runner serialises results back to wire names).
- **Page:** `Page<T> { data: Vec<T>, current_page, last_page, per_page, total, request_id }` with `has_more()`.

## 4. Errors

```rust
#[derive(Debug, thiserror::Error)]
#[non_exhaustive]
pub enum Error {
    #[error("validation failed: {0}")]
    Validation(ApiError),
    #[error("invalid request: {0}")]
    InvalidRequest(ApiError),
    #[error("authentication failed: {0}")]
    Authentication(ApiError),
    #[error("live mode not approved: finish onboarding and use your sk_test_ key until approved ({0})")]
    LiveModeNotApproved(ApiError),
    #[error("permission denied: {0}")]
    Permission(ApiError),
    #[error("not found: {0}")]
    NotFound(ApiError),
    #[error("conflict: {0}")]
    Conflict(ApiError),
    #[error("idempotency error: {0}")]
    Idempotency(ApiError),
    #[error("rate limited: {0}")]
    RateLimited(ApiError),
    #[error("server error: {0}")]
    Server(ApiError),
    #[error("API error: {0}")]
    Api(ApiError),
    #[error("connection failed")]
    Connection { #[source] source: reqwest::Error, may_have_reached_server: bool },
    #[error("could not decode response: {0}")]
    Decode(#[source] serde_json::Error),
    #[error("invalid configuration: {0}")]
    Config(String),
}
```

- `ApiError` holds the common.md 4.1 fields (`http_status`, `kind`, `code`, `message`, `param`, `field_errors`, `request_id`, `doc_url`, `retry_after: Option<Duration>`, `idempotency_key`) and implements `Display` as `"{code}: {message} (request {request_id})"`.
- `Error::api(&self) -> Option<&ApiError>` and `Error::code(&self) -> Option<&str>` make branching on codes easy.
- `webhook::Error` is separate, with a `reason` enum.

## 5. Transport

- `reqwest` with default features off, plus the JSON and rustls features (exact feature names pinned in the first PR, because they differ between reqwest versions).
- Per-attempt timeout via `reqwest::RequestBuilder::timeout`; the whole call is bounded by the caller dropping the future or wrapping it in `tokio::time::timeout`.
- Retry policy from common.md 5.2; sleeping through `tokio::time::sleep`, made instant in tests with `tokio::time::pause()`.
- Idempotency keys: UUIDv4. Needs a random source (question 1).
- User agent: `pre-alpha-aljpay-rust/{CARGO_PKG_VERSION}` plus app info.
- Debug hook: `Arc<dyn Fn(&DebugEvent) + Send + Sync>`. The secret key is stored in a `SecretKey` newtype whose `Debug` and `Display` print `sk_test_…[REDACTED]`.

## 6. Pagination

`list_all(params) -> impl Stream<Item = Result<T, Error>> + Send + '_`, built with `futures::stream::try_unfold` over pages and flattened. Usage with `futures::TryStreamExt`:

```rust
use futures::TryStreamExt;

let mut txns = std::pin::pin!(client.transactions().list_all(Default::default()));
while let Some(txn) = txns.try_next().await? {
    println!("{} {}", txn.reference, txn.amount);
}
```

Rustdoc explains pinning in two sentences, since `Stream` users hit it immediately.

## 7. Webhook verification

`webhook::verify` per common.md 7, with HMAC-SHA256 and a constant-time comparison. Needs crypto crates (question 1).

## 8. Testing

- `cargo test` with `#[tokio::test]`; `tokio::time::pause()` for retry timing.
- Unit tests for `Kobo` decoding, enum fallback, error mapping, redaction (`format!("{:?}", client)` never contains the key), builders.
- **Conformance:** `tests/conformance.rs` loads every `../conformance/**/*.json` and, per case, mounts the exchanges as ordered `wiremock` mocks (`Mock::given(method(..)).and(path(..)).and(header(..)).and(body_json(..))` with `.up_to_n_times(1)` and `.expect(1)`), then calls the operation and checks the result.
- **Smoke:** `tests/smoke.rs`, `#[ignore]` by default, run with `PRE_ALPHA_ALJPAY_SMOKE=1 cargo test -- --ignored`, refusing `sk_live_` keys.
- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, and the MSRV job (`rust-version = "1.85"`, raised in the PR that adds dependencies if they need it).

## 9. Packaging and release

1. Dependencies:
   - Baseline: `reqwest` (rustls, json), `tokio` (`time`; dev: `macros`, `rt-multi-thread`, `test-util`), `serde` (`derive`), `serde_json`, `thiserror`, `futures` (named in HANDOVER.md 8; `futures-util` may be enough), `wiremock` (dev).
   - **Ask:** a random source for UUIDv4 (`uuid` with `v4`, or `getrandom` with hand formatting); `hmac` + `sha2` for webhooks; a date-time crate (question 2); `http` for `HeaderMap` (already a reqwest dependency, re-exported by reqwest as `reqwest::header::HeaderMap`, so likely not needed).
2. `Cargo.lock` is not committed (library crate); CI uses the latest compatible versions, and the MSRV job catches drift.
3. Release: Azeem asks → PR bumps `version` in `Cargo.toml` and `CHANGELOG.md` → merge → annotated tag `rust/vX.Y.Z` (checked against `Cargo.toml` by `check-tag.sh --strict`) → `cargo publish` from `rust/` (by hand at first; a `release-rust.yml` with a `CARGO_REGISTRY_TOKEN` secret later) → docs.rs builds the docs.

## 10. Milestones

| # | Pull request | Branch |
|---|---|---|
| R1 | Dependencies, `Client`/builder, `SecretKey`, mode, request plumbing, `Error`/`ApiError` and mapping | `feat/rust-client-core` |
| R2 | Retries with paused tokio time, idempotency keys, debug hook | `feat/rust-retries` |
| R3 | Conformance runner on wiremock against C1 fixtures | `test/rust-conformance-runner` |
| R4 | `Kobo`, ID newtypes, transactions, `Page`, `list_all` stream | `feat/rust-transactions` |
| R5 | Payouts and payout batches | `feat/rust-payouts` |
| R6 | Products and prices | `feat/rust-products-prices` |
| R7 | Subscriptions and invoices | `feat/rust-subscriptions` |
| R8 | Payment links | `feat/rust-payment-links` |
| R9 | Customers, banks and virtual accounts | `feat/rust-customers-banks-accounts` |
| R10 | `webhook` module | `feat/rust-webhooks` |
| R11 | Crate docs, examples, smoke test; ready for `rust/v0.1.0` | `docs/rust-usage-guide` |

## 11. Open questions

1. **Extra crates:** approve `uuid` (v4) or `getrandom`, plus `hmac` and `sha2`? All are outside the 4.1 baseline.
2. **Timestamps:** add `time` or `jiff` (for typed `OffsetDateTime`/`Timestamp`), or expose timestamps as a `Timestamp(String)` newtype with no parsing?
3. **Unknown enum values:** `#[serde(other)] Unknown` drops the raw string. Keeping it needs a hand-written `Deserialize` per enum (or a small macro). Worth it?
4. **`IntoFuture` request values** versus a separate `RequestOptions` argument: the former reads nicer but is a newer Rust pattern. Keep it?
5. Shared questions: [`common.md` section 11](common.md#11-open-questions) and [`spec-gaps.md`](../spec-gaps.md).
