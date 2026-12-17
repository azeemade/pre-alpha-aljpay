# pre-alpha-aljpay-mcp

**Unofficial** MCP server for the Alajepay payments API, built on the unofficial Go SDK in this repo. Not made, endorsed or supported by Alajepay.

> Pre-alpha: not released yet. The design, including install steps for Claude Desktop and Claude Code, is in [`docs/specs/mcp.md`](../docs/specs/mcp.md).

The server runs locally over stdio, starts in test mode, and refuses live keys unless started with `--allow-live`.

## Development

```sh
go build ./cmd/pre-alpha-aljpay-mcp
gofmt -l . && go vet ./... && staticcheck ./...
go test -race ./...
```

## Licence

MIT
