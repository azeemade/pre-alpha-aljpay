# Conformance fixtures

Language-neutral JSON fixtures that every SDK in this repo replays against a local mock HTTP server. A fixture pairs a request with the response the mock returns and the outcome the SDK must produce (a typed result, or a typed error with its code).

The fixture format and the list of required cases are defined in [`docs/specs/common.md`](../docs/specs/common.md#conformance-fixtures). A fixture that fails in one SDK is a bug in that SDK or in the fixture, and is never skipped quietly.

No fixtures exist yet; they arrive with the first SDK milestones.
