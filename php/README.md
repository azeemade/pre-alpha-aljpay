# pre-alpha-aljpay-php

**Unofficial** PHP client for the Alajepay payments API. Not made, endorsed or supported by Alajepay.

> Pre-alpha: not released yet. The design is in [`docs/specs/php.md`](../docs/specs/php.md).

This folder is developed in the [`azeemade/pre-alpha-aljpay`](https://github.com/azeemade/pre-alpha-aljpay) monorepo and published to Packagist from the read-only split repo `azeemade/pre-alpha-aljpay-php`. Open issues and pull requests on the monorepo.

## Requirements

PHP 8.2 or later and any PSR-18 HTTP client (Guzzle, Symfony HttpClient, …).

## Development

```sh
composer install
composer lint      # Pint (PSR-12)
composer analyse   # PHPStan level 8
composer test      # PHPUnit
```

## Licence

MIT
