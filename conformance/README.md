# Conformance fixtures

Language-neutral JSON fixtures that every SDK in this repo replays against a local mock HTTP server. A fixture pairs a request with the response the mock returns and the outcome the SDK must produce (a typed result, or a typed error with its code).

The fixture format and the list of required cases are defined in [`docs/specs/common.md`](../docs/specs/common.md#conformance-fixtures). A fixture that fails in one SDK is a bug in that SDK or in the fixture, and is never skipped quietly.

## Layout

- `fixture.schema.json`: the JSON Schema for a fixture.
- `<resource>/<case>.json`: one fixture per case. Runners load `*/*.json`, which leaves the schema out.

Transactions are covered. Payouts, products, prices, subscriptions, payment links, customers, banks, virtual accounts and webhooks follow in milestones C2 to C6. C6 also extends the schema, because webhook fixtures have no HTTP exchanges.

## Adding a fixture

1. Copy the closest existing case. Take response bodies from `spec/examples.json` where there is a recording.
2. Use placeholders only: the key `sk_test_conformance`, `example.com` emails and `203.0.113.x` IP addresses.
3. For a new resource, add its operations to `OPERATIONS` in `scripts/check-conformance.py`.
4. Run the check that CI runs:

   ```sh
   python3 -m venv /tmp/conformance && /tmp/conformance/bin/pip install -r scripts/requirements-conformance.txt
   /tmp/conformance/bin/python scripts/check-conformance.py
   ```

The check compares each fixture with the schema and the pinned spec, and makes sure the expected outcome follows from the recorded exchanges.
