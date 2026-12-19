# Go SDK: `github.com/azeemade/pre-alpha-aljpay/go`

Status: draft for review · Phase 2 (about 2–3 weeks) · Implements [`common.md`](common.md)

## 1. Goal and non-goals

**Goals**

- An unofficial Go client using **only the standard library**, with `context.Context` first on every call.
- Idiomatic Go: functional options, typed structs, errors that work with `errors.Is` and `errors.As`, range-over-func iterators for pagination.
- The foundation for the MCP server (phase 3), so its types must be easy to expose as JSON Schema.
- Doc comments that teach: why pointers for optional fields, how `iter.Seq2` works, why errors are values.

**Non-goals**

- Third-party dependencies of any kind, including test helpers.
- Code generation. Everything is handwritten.
- Global state (no package-level default client).

## 2. Public API surface

### 2.1 Package name

Import path `github.com/azeemade/pre-alpha-aljpay/go`, package name **`aljpay`** (decided; already in `go/doc.go`). The path ends in `/go` because of the monorepo layout, and `go` can't be a package name, so the name differs from the last path element. The README shows `import aljpay "github.com/azeemade/pre-alpha-aljpay/go"` so readers never have to guess. `alajepay` is avoided because it is the official SDK's name.

### 2.2 Client

```go
client, err := aljpay.NewClient("sk_test_xxx",
    aljpay.WithBaseURL("http://127.0.0.1:8080"),
    aljpay.WithTimeout(10*time.Second),
    aljpay.WithMaxRetries(2),
    aljpay.WithAppInfo("my-shop", "1.4.0"),
    aljpay.WithHTTPClient(&http.Client{}),
    aljpay.WithLogger(slog.Default()),        // debug events at slog.LevelDebug
)

client, err := aljpay.NewClientFromEnv(opts...)

client.Mode() // aljpay.ModeTest or aljpay.ModeLive
```

`NewClient` returns an error (a `*ConfigError`) rather than panicking on a bad key or base URL. `Option` is `func(*config) error`, so options can validate their input.

Resource services are exported fields, as in `net/http`-style clients:

```go
client.Transactions   // *TransactionsService
client.Payouts        // *PayoutsService
client.PayoutBatches  // *PayoutBatchesService
client.Products       // *ProductsService
client.Prices         // *PricesService
client.Subscriptions  // *SubscriptionsService
client.PaymentLinks   // *PaymentLinksService
```

### 2.3 Methods

```go
res, err := client.Transactions.Initialize(ctx, &aljpay.InitializeTransactionParams{
    Email:       "ada@example.com",
    Amount:      new(aljpay.Kobo(250_000)), // Go 1.26+: new(expr) returns a pointer to a copy
    CallbackURL: new("https://example.com/paid"),
}, aljpay.WithIdempotencyKey("order_1042"))
```

| Service | Method |
|---|---|
| `Transactions` | `Initialize(ctx, *InitializeTransactionParams, ...RequestOption) (*InitializedTransaction, error)` |
| | `Verify(ctx, reference string, ...RequestOption) (*TransactionVerification, error)` |
| | `List(ctx, *ListTransactionsParams, ...RequestOption) (*Page[Transaction], error)` |
| | `ListAll(ctx, *ListTransactionsParams, ...RequestOption) iter.Seq2[Transaction, error]` |
| | `Get(ctx, id string, ...RequestOption) (*Transaction, error)` |
| `Payouts` | `Create`, `Get(ctx, reference)`, `List`, `ListAll` |
| `PayoutBatches` | `Create`, `Get(ctx, reference)` |
| `Products` | `Create`, `Get`, `Update(ctx, id, *UpdateProductParams)`, `List`, `ListAll`, `Archive(ctx, id) error` |
| `Prices` | `Create`, `Get`, `Update`, `List`, `ListAll` |
| `Subscriptions` | `Create`, `Get`, `Update`, `List`, `ListAll`, `Cancel(ctx, id, *CancelSubscriptionParams)`, `ListInvoices(ctx, id, *ListInvoicesParams)`, `ListAllInvoices(ctx, id, *ListInvoicesParams)` |
| `PaymentLinks` | `Create`, `Get`, `Update(ctx, id, *CreatePaymentLinkParams)`, `List`, `ListAll` |
| `Customers` | `Create`, `Get`, `Update`, `List`, `ListAll` |
| `Banks` | `List(ctx, BankListType) ([]Bank, error)`, `Resolve(ctx, *ResolveBankAccountParams) (*ResolvedBankAccount, error)` |
| `VirtualAccounts` | `Create`, `Get`, `List`, `ListAll`, `SimulatePayment(ctx, *SimulatePaymentParams) (*SimulatedPayment, error)` |
| package `webhook` | `webhook.Verify(payload []byte, header http.Header, secret string, opts ...webhook.Option) (*webhook.Event, error)` |

Go uses `Get` where other SDKs say `retrieve`, following Go's convention (`Get` reads better in Go and matches the standard library's style). `RequestOption`s: `WithIdempotencyKey`, `WithRequestTimeout`, `WithRequestMaxRetries`.

Responses embed `ResponseMeta{RequestID string; IdempotencyKey string}` so `res.RequestID` works on every result.

## 3. Types

- **Structs** with `json:"snake_case"` tags, one per resource and per params type.
- **Optional request fields** are pointers with `omitempty` (`*string`, `*Kobo`, `*bool`), so "not set" differs from the zero value. Go 1.26's `new(expr)` builds them inline; no `aljpay.String()` helpers are needed. The doc comment on each params type explains this. Required fields are values.
- **Nullable response fields** are pointers too (`PaidAt *time.Time`).
- **Money:** `type Kobo int64`, with a `String()` method that formats `₦2,500.00` using integer maths. `Kobo` has a custom `UnmarshalJSON` that accepts `30000` and `30000.0` but rejects `300.5` (G-02).
- **Enums:** named string types with constants (`type TransactionStatus string`; `TransactionStatusSuccessful TransactionStatus = "successful"`). Unknown values decode as-is, and a `Known() bool` method reports whether a value is one of the constants.
- **IDs:** `string`.
- **Timestamps:** `time.Time` / `*time.Time`; `encoding/json` parses RFC 3339, which covers the API's format.
- **Metadata:** `map[string]any`.
- **Untyped fields** (G-03) are `json.RawMessage`.
- **Page:** `type Page[T any] struct { Data []T; CurrentPage, LastPage, PerPage, Total int; ResponseMeta }` with `HasMore() bool` and `Next(ctx) (*Page[T], error)`.

## 4. Errors

```go
// *Error is returned for every API error response.
type Error struct {
    HTTPStatus     int
    Type           ErrorType   // "invalid_request_error", …
    Code           string      // "live_mode_not_approved", …
    Message        string
    Param          string
    FieldErrors    []FieldError
    RequestID      string
    DocURL         string
    RetryAfter     time.Duration
    IdempotencyKey string
}

func (e *Error) Error() string        // "aljpay: 403 live_mode_not_approved: … (request_id …)"
func (e *Error) Is(target error) bool // matches the sentinel for its class and code
```

Sentinels for `errors.Is`:

```go
var (
    ErrValidation          = errors.New("aljpay: validation failed")
    ErrInvalidRequest      = …
    ErrAuthentication      = …
    ErrPermission          = …
    ErrLiveModeNotApproved = … // also matches ErrPermission
    ErrNotFound            = …
    ErrConflict            = …
    ErrIdempotency         = …
    ErrRateLimited         = …
    ErrServer              = …
)
```

Usage:

```go
var apiErr *aljpay.Error
switch {
case errors.Is(err, aljpay.ErrLiveModeNotApproved):
    // tell the merchant to finish onboarding
case errors.As(err, &apiErr):
    log.Printf("request %s failed: %s", apiErr.RequestID, apiErr.Code)
}
```

Other errors: `*ConnectionError` (wraps the `net`/`url` error, `Unwrap()`; `MayHaveReachedServer bool`), `*DecodeError`, `*ConfigError`, `*webhook.SignatureError{Reason}`. Context cancellation returns `ctx.Err()` wrapped, so `errors.Is(err, context.Canceled)` works.

## 5. Transport

- `net/http` with a default `*http.Client` that has no global timeout; the per-attempt timeout is a `context.WithTimeout` around each attempt, so the caller's context still bounds the whole call.
- Retry policy from common.md 5.2. Sleeping uses a `time.Timer` in a `select` with `ctx.Done()`, through an internal `clock` interface that tests replace.
- Idempotency keys: UUIDv4 from `crypto/rand`, formatted by hand (16 lines, documented).
- User agent: `pre-alpha-aljpay-go/<Version> go1.27.4` (`runtime.Version()`), plus app info.
- Debug events go to the `*slog.Logger` at debug level, with the key redacted by a `slog.LogValuer` on the key type, so it can't leak even if someone logs the config.
- `Version` is an exported constant.

## 6. Pagination

`ListAll` returns `iter.Seq2[T, error]`:

```go
for txn, err := range client.Transactions.ListAll(ctx, nil) {
    if err != nil {
        return err
    }
    fmt.Println(txn.Reference, txn.Amount)
}
```

Breaking out of the loop stops further page fetches (the yield function returns false). The doc comment explains range-over-func for readers new to it.

## 7. Webhook verification

Sub-package `github.com/azeemade/pre-alpha-aljpay/go/webhook`, so HTTP handlers can import it without the client. It uses `crypto/hmac`, `crypto/sha256` and `hmac.Equal` for the constant-time comparison; options `webhook.WithTolerance(d)` and `webhook.WithClock(func() time.Time)`.

## 8. Testing

- `go test -race ./...`, table-driven tests, no assertion libraries.
- Unit tests for the error mapping, retry decisions with a fake clock, `Kobo` decoding, enum fallback, redaction (a test logs through a buffer-backed `slog` handler and checks the key never appears) and `ListAll` early break.
- **Conformance:** `conformance_test.go` walks `../conformance/**/*.json` (path found from the test file), and for each case starts an `httptest.Server` whose handler replays the exchanges and records requests. Each case runs as a subtest (`t.Run(fixture.ID, …)`), in parallel.
- **Smoke:** `smoke_test.go` behind `PRE_ALPHA_ALJPAY_SMOKE=1`, refusing `sk_live_` keys.
- **Examples:** `example_test.go` with `Example…` functions, which double as pkg.go.dev docs.
- Lint: `gofmt`, `go vet`, `staticcheck`.

## 9. Packaging and release

1. Module `github.com/azeemade/pre-alpha-aljpay/go`, Go version as in `go/go.mod`. No `require` lines.
2. Release: Azeem asks → PR updates `CHANGELOG.md` and `Version` → merge → annotated tag `go/vX.Y.Z` on `main` → `GOPROXY=proxy.golang.org go list -m github.com/azeemade/pre-alpha-aljpay/go@vX.Y.Z` to prompt the proxy → pkg.go.dev picks up the docs. The module has its own `LICENSE`, which pkg.go.dev needs to show the docs.
3. The MCP module depends on a **published** tag of this module (section 9 of mcp.md), so an SDK release comes before an MCP release that needs it.

## 10. Milestones

| # | Pull request | Branch |
|---|---|---|
| G1 | `NewClient`, options, mode, request building, user agent, `*Error` and sentinels, error mapping | `feat/go-client-core` |
| G2 | Retries with fake clock, idempotency keys, slog debug events with redaction | `feat/go-retries` |
| G3 | Conformance runner on `httptest` against C1 fixtures | `test/go-conformance-runner` |
| G4 | Transactions, `Page[T]`, `ListAll` iterator | `feat/go-transactions` |
| G5 | Payouts and payout batches | `feat/go-payouts` |
| G6 | Products and prices | `feat/go-products-prices` |
| G7 | Subscriptions and invoices | `feat/go-subscriptions` |
| G8 | Payment links | `feat/go-payment-links` |
| G9 | Customers, banks and virtual accounts | `feat/go-customers-banks-accounts` |
| G10 | `webhook` package | `feat/go-webhooks` |
| G11 | Examples, README guide, smoke test; ready for `go/v0.1.0` | `docs/go-usage-guide` |

## 11. Open questions

1. **`Get` versus `Retrieve`:** this spec uses Go's `Get`. Keep it, or match the other SDKs' `retrieve`?
2. **Service fields versus methods:** exported fields (`client.Transactions`) are simpler; methods (`client.Transactions()`) prevent reassignment. Fields proposed.
3. **`new(expr)`:** needs Go 1.26+. Fine given `go.mod` says 1.27.4, but it raises the minimum Go version for SDK users. Accept, or add helpers and lower the floor?
4. Shared questions: [`common.md` section 11](common.md#11-open-questions) and [`spec-gaps.md`](../spec-gaps.md).
