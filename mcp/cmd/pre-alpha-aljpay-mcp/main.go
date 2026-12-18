// Command pre-alpha-aljpay-mcp is an unofficial MCP server for the Alajepay
// payments API, served over stdio. It is not made, endorsed or supported by
// Alajepay.
//
// It is pre-alpha and does nothing yet; the design lives in docs/specs/mcp.md
// in the github.com/azeemade/pre-alpha-aljpay repository.
package main

import (
	"fmt"
	"os"
)

func main() {
	// MCP clients read stdout as protocol messages, so human-facing text goes
	// to stderr. That rule will matter once the server speaks MCP.
	fmt.Fprintln(os.Stderr, "pre-alpha-aljpay-mcp: not implemented yet")
	os.Exit(1)
}
