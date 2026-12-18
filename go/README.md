# pre-alpha-aljpay Go SDK

**Unofficial** Go client for the Alajepay payments API. Not made, endorsed or supported by Alajepay.

> Pre-alpha: not released yet. The design is in [`docs/specs/go.md`](../docs/specs/go.md).

```sh
go get github.com/azeemade/pre-alpha-aljpay/go
```

```go
import aljpay "github.com/azeemade/pre-alpha-aljpay/go"
```

The SDK uses the standard library only.

## Development

```sh
gofmt -l . && go vet ./... && staticcheck ./...
go test -race ./...
```

## Licence

MIT
