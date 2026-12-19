# PHP SDK: `azeemade/pre-alpha-aljpay-php`

Status: draft for review · Phase 1 (about 1–2 weeks) · Implements [`common.md`](common.md)

## 1. Goal and non-goals

**Goals**

- An unofficial, PSR-based PHP client that works with any PSR-18 HTTP client (Guzzle, Symfony HttpClient, …), found automatically through `php-http/discovery`.
- Readonly DTOs, backed enums and typed exceptions that PHPStan level 8 can check end to end.
- An optional Laravel bridge that is auto-discovered and costs nothing for non-Laravel users.
- Readable, modern PHP (8.2+) that explains the features it uses: readonly classes, enums, named arguments, first-class callables, generators.

**Non-goals**

- Async/promise APIs. Calls are synchronous; concurrency belongs to the caller's HTTP client.
- Bundling an HTTP client. Users bring one; discovery finds it.
- Supporting PHP below 8.2 or 32-bit PHP (kobo amounts need 64-bit `int`; the client refuses to construct when `PHP_INT_SIZE < 8`).

## 2. Public API surface

### 2.1 Namespace

`Azeemade\PreAlphaAljpay\` (proposed; see question 1). HANDOVER.md suggests `Alajepay\Unofficial\`; this spec prefers a namespace that sits outside Alajepay's own vendor namespace, so the unofficial package can never collide with, or be mistaken for, the official one.

### 2.2 Client

```php
use Azeemade\PreAlphaAljpay\Client;
use Azeemade\PreAlphaAljpay\ClientOptions;

$client = new Client('sk_test_xxx');

$client = new Client(
    secretKey: getenv('PRE_ALPHA_ALJPAY_SECRET_KEY'),
    options: new ClientOptions(
        baseUrl: 'http://127.0.0.1:8080',
        timeout: 10.0,            // seconds, per attempt
        maxRetries: 2,
        appInfo: 'my-shop/1.4.0',
        debugHook: fn (DebugEvent $e) => error_log((string) $e),
        httpClient: null,         // ?Psr\Http\Client\ClientInterface; discovered when null
        requestFactory: null,     // ?RequestFactoryInterface
        streamFactory: null,      // ?StreamFactoryInterface
    ),
);

$client = Client::fromEnvironment();

$client->mode();              // Mode::Test or Mode::Live
```

Resource services are public readonly properties:

```php
$client->transactions;   // TransactionsService
$client->payouts;        // PayoutsService
$client->payoutBatches;  // PayoutBatchesService
$client->products;       // ProductsService
$client->prices;         // PricesService
$client->subscriptions;  // SubscriptionsService
$client->paymentLinks;   // PaymentLinksService
```

The services are named after the API's resources (`transactions`, not `payments`; see question 2).

### 2.3 Methods

Params are readonly classes built with **named arguments**, which reads much like the array style in HANDOVER.md but gives PHPStan and IDEs the field names and types.

```php
use Azeemade\PreAlphaAljpay\Params\InitializeTransaction;
use Azeemade\PreAlphaAljpay\RequestOptions;

$init = $client->transactions->initialize(
    new InitializeTransaction(email: 'ada@example.com', amount: 250_000, callbackUrl: 'https://example.com/paid'),
    new RequestOptions(idempotencyKey: 'order_1042'),
);
$init->checkoutUrl;
$init->idempotencyKey;   // the key used, generated if not supplied
```

| Service | Method | Returns |
|---|---|---|
| `transactions` | `initialize(InitializeTransaction $p, ?RequestOptions $o = null)` | `InitializedTransaction` |
| | `verify(string $reference, ?RequestOptions $o = null)` | `TransactionVerification` |
| | `list(?ListTransactions $p = null, ?RequestOptions $o = null)` | `Page<Transaction>` |
| | `all(?ListTransactions $p = null, ?RequestOptions $o = null)` | `\Generator<int, Transaction>` |
| | `retrieve(string $id, ?RequestOptions $o = null)` | `Transaction` |
| `payouts` | `create(CreatePayout $p, …)`, `retrieve(string $reference, …)`, `list(?ListPayouts $p, …)`, `all(…)` | `Payout`, `Page<Payout>` |
| `payoutBatches` | `create(CreatePayoutBatch $p, …)`, `retrieve(string $reference, …)` | `PayoutBatch` |
| `products` | `create`, `retrieve`, `update(string $id, UpdateProduct $p, …)`, `list`, `all`, `archive(string $id, …): void` | `Product` |
| `prices` | `create`, `retrieve`, `update`, `list`, `all` | `Price` |
| `subscriptions` | `create`, `retrieve`, `update`, `list`, `all`, `cancel(string $id, ?CancelSubscription $p = null, …)`, `listInvoices(string $id, …)`, `allInvoices(string $id, …)` | `Subscription`, `SubscriptionInvoice` |
| `paymentLinks` | `create`, `retrieve`, `update(string $id, CreatePaymentLink $p, …)`, `list`, `all` | `PaymentLink` |
| `customers` | `create`, `retrieve`, `update`, `list`, `all` | `Customer` |
| `banks` | `list(BankListType $type, …)`, `resolve(ResolveBankAccount $p, …)` | `list<Bank>`, `ResolvedBankAccount` |
| `virtualAccounts` | `create`, `retrieve`, `list`, `all`, `simulatePayment(SimulatePayment $p, …)` | `VirtualAccount`, `SimulatedPayment` |
| `Webhook` (static) | `Webhook::verify(string $payload, array $headers, string $secret, int $tolerance = 300): WebhookEvent` | `WebhookEvent` |

Every public method has PHPDoc that states the HTTP call, the behaviour notes from common.md 2.2, and the exceptions it can throw.

## 3. Types

- **DTOs:** `final readonly class` per resource (`Transaction`, `Payout`, `PayoutBatch`, `Product`, `Price`, `Subscription`, `SubscriptionInvoice`, `PaymentLink`), each with a `static fromArray(array $data): self` named constructor that validates types and a `toArray(): array` that returns wire names (used by the conformance runner). Constructor property promotion keeps them short.
- **Params:** `final readonly class` per request (`Params\InitializeTransaction`, `Params\CreatePayout`, …). Optional fields default to `null` and are left out of the JSON when `null`.
- **Money:** `int` kobo. Property names keep the API's (`amount`, `fee`, `netAmount`), and the PHPDoc says "in kobo" on each. A tiny `Money` helper (`Money::format(250000, 'NGN')` → `₦2,500.00`) uses `intdiv` and `%` only. `fromArray` rejects floats with a fractional part (G-02).
- **Enums:** backed string enums (`TransactionStatus`, `PayoutStatus`, `PriceType`, `SubscriptionStatus`, `SubscriptionInterval`, `PaymentChannel`, `PaymentLinkType`, `PaymentLinkStatus`, …), each with an `Unknown` case. DTOs hold both the enum (`TransactionStatus::tryFrom($raw) ?? TransactionStatus::Unknown`) and the raw string (`statusRaw`), so a new API value never throws.
- **IDs:** `string`.
- **Timestamps:** `?\DateTimeImmutable`, parsed with `DateTimeImmutable::createFromFormat(DATE_ATOM, …)`, falling back to the constructor for fractional seconds.
- **Metadata:** `array<string, mixed>`.
- **Page:** `Page<T>` (generic in PHPDoc via `@template T`) with `data`, `currentPage`, `lastPage`, `perPage`, `total`, `hasMore()`, `requestId`, `nextPage(): ?Page<T>`.

## 4. Errors

Every SDK exception implements the marker interface `Exception\AlajepayExceptionInterface`, so `catch (AlajepayExceptionInterface $e)` catches all of them, while each still extends the most fitting SPL exception:

```
\RuntimeException
├── Exception\ApiException                 httpStatus, type, errorCode, param, fieldErrors, requestId, docUrl, idempotencyKey
│   ├── ValidationException                fieldErrors: list<FieldError>
│   ├── InvalidRequestException
│   ├── AuthenticationException
│   ├── PermissionException
│   │   └── LiveModeNotApprovedException
│   ├── NotFoundException
│   ├── ConflictException
│   ├── IdempotencyException
│   ├── RateLimitException                 retryAfter: ?int (seconds)
│   └── ServerException
├── Exception\ConnectionException          mayHaveReachedServer: bool
├── Exception\DecodeException
└── Exception\WebhookSignatureException    reason: WebhookFailure enum
\InvalidArgumentException
└── Exception\ConfigurationException
```

- `getCode()` on PHP exceptions is an `int`, so the API's string code is `$e->errorCode`, documented loudly.
- An `ErrorMapper` class turns `(status, headers, body)` into the right exception, per common.md 4.2. It's a pure function, unit-tested on its own.
- `LiveModeNotApprovedException::getMessage()` uses the common.md wording.
- `ApiException::__toString()` includes status, code, message and request ID, never the body.

## 5. Transport

- `Http\Transport` builds PSR-7 requests with the discovered PSR-17 factories, sends them through the PSR-18 client, and applies the retry policy from common.md 5.2.
- **Timeouts:** PSR-18 has no per-request timeout. The SDK passes `timeout` to clients it constructs itself through discovery where the client supports it, and documents that an injected client must have its own timeout set. (Question 4.)
- **Sleeping:** through a `Sleeper` interface (`usleep` in production, a recording fake in tests).
- **Idempotency keys:** generated with `random_bytes(16)` formatted as UUIDv4, no dependency needed.
- **User agent:** `pre-alpha-aljpay-php/<Client::VERSION> PHP/<PHP_VERSION>`.
- **Debug hook:** a `callable(DebugEvent): void`. No PSR-3 logger dependency; Laravel users get a bridge to `Log::debug` (section 2 of the bridge).

## 6. Pagination

`list()` returns `Page<T>`. `all()` is a generator (`yield from $page->data` in a loop), so `foreach ($client->transactions->all() as $txn)` fetches pages lazily. The PHPDoc on `all()` explains generators for readers new to them.

## 7. Webhook verification

`Webhook::verify()` per common.md 7, using `hash_hmac('sha256', …)` and `hash_equals()` for the constant-time comparison. Headers are matched case-insensitively.

## 8. Testing

- **Runner:** PHPUnit 11 (already in `composer.json`). Pest is not used, to keep one runner.
- **Unit tests:** `tests/Unit/…` for the error mapper, retry policy, DTO decoding (including fractional amounts and unknown enum values), key redaction and pagination.
- **Conformance:** `tests/Conformance/ConformanceTest.php` uses a data provider that loads every `conformance/**/*.json`. Each case starts PHP's built-in server (`php -S 127.0.0.1:0 tests/Conformance/router.php`) once per test class; the router replays the fixture's exchanges and records the requests, and the test asserts them. A real PSR-18 client talks to it, so the full HTTP stack is exercised.
- **Smoke:** `tests/Smoke/SmokeTest.php`, skipped unless `PRE_ALPHA_ALJPAY_SMOKE=1` and a `sk_test_` key is set.
- **Static analysis:** PHPStan level 8 on `src` and `tests`; Pint (PSR-12) for format.
- **Matrix:** PHP 8.2, 8.3, 8.4 in CI.

## 9. Packaging and release

1. Development happens in `php/` in the monorepo. `composer.json` has no `version` field.
2. Dependencies (needs approval where marked):
   - `require`: `php ^8.2`, `psr/http-client`, `psr/http-factory`, `psr/http-message`, `php-http/discovery` (baseline).
   - `require-dev`: `laravel/pint`, `phpstan/phpstan`, `phpunit/phpunit` (baseline); `symfony/http-client` and `nyholm/psr7` as the concrete PSR-18/17 implementation for tests (**ask**); `illuminate/support` and `orchestra/testbench` for the Laravel bridge's tests and analysis (**ask**).
   - `suggest`: `guzzlehttp/guzzle` or `symfony/http-client`.
3. Release: Azeem asks for a release → update `CHANGELOG.md` and `Client::VERSION` in a PR → merge → annotated tag `php/vX.Y.Z` on `main` → `release-php.yml` splits `php/` to `azeemade/pre-alpha-aljpay-php` and tags `vX.Y.Z` there → Packagist updates from that repo's webhook.

### Laravel bridge

- `src/Laravel/PreAlphaAljpayServiceProvider.php`, `config/pre-alpha-aljpay.php` (publishable, reads `PRE_ALPHA_ALJPAY_SECRET_KEY`, `PRE_ALPHA_ALJPAY_BASE_URL`), and a facade `Azeemade\PreAlphaAljpay\Laravel\Facades\PreAlphaAljpay`.
- Registered through `composer.json` `extra.laravel.providers` and `aliases`, so Laravel auto-discovers it.
- No Laravel package in `require`. The bridge classes reference Illuminate classes only inside `src/Laravel/`, which is never autoloaded unless Laravel calls the provider.
- The provider binds `Client` as a singleton built from config and wires the debug hook to Laravel's logger when `app.debug` is on.

## 10. Milestones

| # | Pull request | Branch |
|---|---|---|
| P1 | Runtime and dev dependencies, `Client`, `ClientOptions`, key/mode checks, `Transport` with headers and user agent, `ErrorMapper` and exception tree, unit tests | `feat/php-client-core` |
| P2 | Retry policy, `Sleeper`, idempotency keys, debug hook with redaction | `feat/php-retries` |
| P3 | Conformance runner (built-in server router) against C1 fixtures | `test/php-conformance-runner` |
| P4 | Transactions: DTOs, enums, `Page`, `list`/`all`, all four methods | `feat/php-transactions` |
| P5 | Payouts and payout batches | `feat/php-payouts` |
| P6 | Products and prices | `feat/php-products-prices` |
| P7 | Subscriptions and invoices | `feat/php-subscriptions` |
| P8 | Payment links | `feat/php-payment-links` |
| P9 | Customers, banks and virtual accounts | `feat/php-customers-banks-accounts` |
| P10 | Webhook verification | `feat/php-webhooks` |
| P11 | Laravel bridge | `feat/php-laravel-bridge` |
| P12 | README usage guide, examples, smoke test; ready for `php/v0.1.0` | `docs/php-usage-guide` |

## 11. Open questions

1. **Namespace:** `Azeemade\PreAlphaAljpay` (proposed) or `Alajepay\Unofficial` (HANDOVER.md example)?
2. **Service name:** `$client->transactions` (matches the API) or `$client->payments` (HANDOVER.md example)?
3. **Params style:** typed param objects with named arguments (proposed), arrays with PHPDoc array shapes, or both?
4. **Timeouts with injected clients:** acceptable to document that injected PSR-18 clients bring their own timeout?
5. **Dev dependencies:** approve `symfony/http-client`, `nyholm/psr7`, `illuminate/support` and `orchestra/testbench` (dev only)?
6. Shared questions: [`common.md` section 11](common.md#11-open-questions) and [`spec-gaps.md`](../spec-gaps.md).
