# pre-alpha-aljpay (Rust)

**Unofficial** async Rust client for the Alajepay payments API. Not made, endorsed or supported by Alajepay.

> Pre-alpha: not released yet. The design is in [`docs/specs/rust.md`](https://github.com/azeemade/pre-alpha-aljpay/blob/main/docs/specs/rust.md).

The crate is async only, built on tokio and reqwest (rustls).

## Development

```sh
cargo fmt --all --check
cargo clippy --all-targets --all-features -- -D warnings
cargo test
```

## Licence

MIT
