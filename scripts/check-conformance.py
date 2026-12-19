#!/usr/bin/env python3
"""Checks every fixture in conformance/ before any SDK replays it.

Usage:
  pip install -r scripts/requirements-conformance.txt
  scripts/check-conformance.py

A fixture must match conformance/fixture.schema.json and agree with the pinned
spec: real paths and query parameters, request and response bodies that
validate, and error codes from spec/errors.json. What it expects must follow
from its own exchanges. It may hold placeholder keys and example data only.
"""

import json
import re
import sys
from pathlib import Path

from jsonschema import Draft202012Validator

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ROOT / "conformance"


# docs/specs/common.md 2.2. Add a resource here with its first fixtures.
OPERATIONS = {
    "transactions": {"initialize", "verify", "list", "list_all", "retrieve"},
}

# docs/specs/common.md 4.2. These codes have a class of their own; the rest go by type.
CLASS_BY_CODE = {"validation_failed": "ValidationError", "live_mode_not_approved": "LiveModeNotApprovedError"}
CLASS_BY_TYPE = {
    "invalid_request_error": "InvalidRequestError",
    "authentication_error": "AuthenticationError",
    "permission_error": "PermissionError",
    "not_found_error": "NotFoundError",
    "conflict_error": "ConflictError",
    "idempotency_error": "IdempotencyError",
    "rate_limit_error": "RateLimitError",
    "api_error": "ServerError",
    "provider_error": "ServerError",
}


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


SPEC = load(ROOT / "spec/openapi.json")
ERRORS = {error["code"]: error for error in load(ROOT / "spec/errors.json")["codes"]}
FIXTURE_SCHEMA = load(FIXTURES / "fixture.schema.json")


def resolve(node):
    while "$ref" in node:
        target = SPEC
        for part in node["$ref"].removeprefix("#/").split("/"):
            target = target[part]
        node = target
    return node


def schema_errors(schema, value):
    """Validates against a schema from the spec, which may refer to its components."""
    validator = Draft202012Validator({"allOf": [schema], "components": SPEC["components"]})
    return [f"{error.json_path}: {error.message}" for error in validator.iter_errors(value)]


def find_operation(method, path):
    """The spec's operation for a request. Literal paths win over {parameters}."""
    matches = []
    for template, item in SPEC["paths"].items():
        pattern = "/".join("[^/]+" if part.startswith("{") else re.escape(part) for part in template.split("/"))
        if method.lower() in item and re.fullmatch(pattern, path):
            matches.append((template.count("{"), template))
    return SPEC["paths"][min(matches)[1]][method.lower()] if matches else None


def is_subset(expected, actual):
    if isinstance(expected, dict):
        return isinstance(actual, dict) and all(k in actual and is_subset(v, actual[k]) for k, v in expected.items())
    if isinstance(expected, list):
        return isinstance(actual, list) and len(expected) == len(actual) and all(map(is_subset, expected, actual))
    # True == 1 in Python, but not in JSON.
    return type(expected) is type(actual) and expected == actual


def check_exchange(exchange):
    request, response = exchange["request"], exchange["response"]
    status = response["status"]
    operation = find_operation(request["method"], request["path"])
    if operation is None:
        yield f"{request['method']} {request['path']} is not in the spec"
        return

    parameters = [resolve(parameter) for parameter in operation.get("parameters", [])]
    query = {parameter["name"] for parameter in parameters if parameter["in"] == "query"}
    for name in request.get("query", {}).keys() - query:
        yield f"query parameter '{name}' is not in the spec"

    takes_key = any(parameter["name"] == "Idempotency-Key" for parameter in parameters)
    sent = {*request.get("headers", {}), *request.get("headers_present", [])}
    if takes_key != ("Idempotency-Key" in sent):
        yield "Idempotency-Key must be asserted on this operation" if takes_key else "this operation takes no Idempotency-Key"

    # A request the API rejects may break the schema on purpose.
    if "body" in request and status not in (400, 422):
        content = resolve(operation.get("requestBody", {})).get("content")
        if content is None:
            yield "this operation takes no body"
        else:
            yield from (f"request body {e}" for e in schema_errors(content["application/json"]["schema"], request["body"]))

    documented = operation["responses"].get(str(status))
    if documented is None:
        yield f"the spec has no {status} response here"
        return
    schema = resolve(documented)["content"]["application/json"]["schema"]
    yield from (f"{status} response {e}" for e in schema_errors(schema, response["body"]))

    if status >= 400:
        error = response["body"]["error"]
        known = ERRORS.get(error["code"])
        if known is None:
            yield f"error code '{error['code']}' is not in spec/errors.json"
        elif (known["status"], known["type"]) != (status, error["type"]):
            yield f"error code '{error['code']}' is a {known['status']} {known['type']} in spec/errors.json"


def check_expectation(fixture):
    expect = fixture["expect"]
    last = fixture["exchanges"][-1]["response"]
    body = last["body"]
    method = fixture["operation"].split(".")[1]

    if "error" in expect:
        if last["status"] < 400:
            yield "expects an error, but the last response is a success"
            return
        error = body["error"]
        actual = {
            **error,
            "http_status": last["status"],
            "field_errors": [{k: d[k] for k in ("field", "code", "message")} for d in error.get("details", [])],
        }
        actual["class"] = CLASS_BY_CODE.get(error["code"]) or CLASS_BY_TYPE.get(error["type"], "ApiError")
        if not is_subset(expect["error"], actual):
            yield "expect.error doesn't match the last response"
    else:
        if last["status"] >= 400:
            yield "expects a result, but the last response is an error"
            return
        actual = body["data"]
        if method.startswith("list_all"):
            actual = [item for e in fixture["exchanges"] if e["response"]["status"] < 400 for item in e["response"]["body"]["data"]]
        elif "current_page" in body["meta"]:
            meta = body["meta"]
            actual = {"data": actual, "has_more": meta["current_page"] < meta["last_page"], **meta}
        if not is_subset(expect["result"], actual):
            yield "expect.result doesn't match the responses"
        if expect.get("request_id", body["meta"]["request_id"]) != body["meta"]["request_id"]:
            yield "expect.request_id doesn't match the last response"

    retried = [e["response"] for e in fixture["exchanges"][:-1] if e["response"]["status"] >= 400]
    sleeps = expect.get("sleeps_ms", expect.get("sleeps_ms_range", []))
    if len(sleeps) != len(retried):
        yield f"has {len(retried)} retries but expects {len(sleeps)} sleeps"
    for response, sleep in zip(retried, sleeps):
        seconds = response.get("headers", {}).get("Retry-After", "")
        if seconds.isdigit() and sleep != int(seconds) * 1000:
            yield f"expects a sleep of {sleep} ms, but Retry-After is {seconds} s"


def check_private_data(text):
    for key in re.findall(r"\b[sp]k_(?:test|live)_(?!conformance\b)\w+", text):
        yield f"holds a key that isn't a placeholder: {key[:8]}…"
    for domain in re.findall(r"[\w.+-]+@([\w-]+(?:\.[\w-]+)+)", text):
        if domain != "example.com":
            yield f"holds an email address outside example.com ({domain})"
    for address in re.findall(r"\b\d{1,3}(?:\.\d{1,3}){3}\b", text):
        if not address.startswith("203.0.113."):
            yield "holds an IP address outside 203.0.113.0/24, the range reserved for examples"


def check(path):
    text = path.read_text(encoding="utf-8")
    yield from check_private_data(text)
    try:
        fixture = json.loads(text)
    except json.JSONDecodeError as error:
        yield f"is not valid JSON: {error}"
        return

    invalid = [f"{e.json_path}: {e.message}" for e in Draft202012Validator(FIXTURE_SCHEMA).iter_errors(fixture)]
    if invalid:
        yield from invalid
        return

    resource, name = path.parent.name, path.stem
    if fixture["id"] != f"{resource}.{name}":
        yield f"id must be '{resource}.{name}'"
    owner, method = fixture["operation"].split(".")
    if owner != resource.replace("-", "_"):
        yield f"operation '{fixture['operation']}' doesn't belong in {resource}/"
    elif method not in OPERATIONS.get(owner, ()):
        yield f"operation '{fixture['operation']}' is not in OPERATIONS"

    problems = [f"exchange {n}: {p}" for n, e in enumerate(fixture["exchanges"], 1) for p in check_exchange(e)]
    yield from problems
    if not problems:
        yield from check_expectation(fixture)


def main():
    Draft202012Validator.check_schema(FIXTURE_SCHEMA)
    paths = sorted(FIXTURES.glob("*/*.json"))
    if not paths:
        sys.exit("✖ No fixtures found.")

    failed = 0
    for path in paths:
        problems = list(check(path))
        failed += bool(problems)
        for problem in problems:
            print(f"✖ {path.relative_to(ROOT)}: {problem}", file=sys.stderr)

    if failed:
        sys.exit(f"✖ {failed} of {len(paths)} fixtures failed.")
    print(f"✔ {len(paths)} fixtures agree with the schema and the pinned spec.")


if __name__ == "__main__":
    main()
