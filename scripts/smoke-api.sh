#!/usr/bin/env bash
#
# Smoke-test the public API entry point (Compose, port-forward, or ingress).
# Usage: ./scripts/smoke-api.sh [base-url]
# Default: http://localhost:8080/api

set -euo pipefail

BASE_URL="${1:-http://localhost:8080/api}"
BASE_URL="${BASE_URL%/}"

TMP_DIR="$(mktemp -d)"
TASK_ID=""

cleanup() {
    if [[ -n "$TASK_ID" ]]; then
        curl -sS -o /dev/null -X DELETE "$BASE_URL/tasks/$TASK_ID" || true
    fi
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

status_of() {
    local output_file="$1"
    shift
    curl -sS -o "$output_file" -w '%{http_code}' "$@"
}

expect_status() {
    local expected="$1"
    local output_file="$2"
    local label="$3"
    shift 3

    local status
    status="$(status_of "$output_file" "$@")"
    if [[ "$status" != "$expected" ]]; then
        echo "--- response body ---" >&2
        cat "$output_file" >&2 || true
        echo >&2
        fail "$label: expected HTTP $expected, got $status"
    fi
    echo "ok  $label (HTTP $status)"
}

json_check() {
    local file="$1"
    local expression="$2"
    local label="$3"

    python3 - "$file" "$expression" <<'PY'
import json
import sys

path, expression = sys.argv[1:3]
with open(path, encoding="utf-8") as handle:
    data = json.load(handle)

safe_builtins = {
    "all": all,
    "any": any,
    "bool": bool,
    "dict": dict,
    "int": int,
    "isinstance": isinstance,
    "len": len,
    "list": list,
    "set": set,
    "str": str,
    "tuple": tuple,
}
if not eval(expression, {"__builtins__": safe_builtins}, {"data": data}):
    raise SystemExit(f"FAIL: JSON check failed for {path}: {expression}")
PY
    echo "ok  $label"
}

HEALTH="$TMP_DIR/health.json"
expect_status 200 "$HEALTH" "health endpoint" "$BASE_URL/health"
json_check "$HEALTH" 'data["status"] == "ok"' "health status is ok"
json_check "$HEALTH" 'any(c["name"] == "database" and c["status"] == "ok" for c in data["checks"])' "database dependency is ok"

READY="$TMP_DIR/ready.json"
expect_status 200 "$READY" "readiness endpoint" "$BASE_URL/health/ready"
json_check "$READY" 'data["status"] == "ok"' "readiness status is ok"

LIST="$TMP_DIR/list.json"
expect_status 200 "$LIST" "list tasks" "$BASE_URL/tasks"
json_check "$LIST" 'isinstance(data, list)' "task list is an array"

CREATE="$TMP_DIR/create.json"
expect_status 201 "$CREATE" "create task" \
    -H 'Content-Type: application/json' \
    -d '{"title":"Smoke test task","description":"created by scripts/smoke-api.sh","status":"todo"}' \
    "$BASE_URL/tasks"
json_check "$CREATE" 'data["title"] == "Smoke test task" and data["status"] == "todo"' "created task fields"
json_check "$CREATE" 'bool(data.get("createdAt")) and bool(data.get("updatedAt"))' "camelCase timestamps"
TASK_ID="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["id"])' "$CREATE")"
[[ -n "$TASK_ID" ]] || fail "create task: missing id"
echo "ok  task id $TASK_ID"

FETCH="$TMP_DIR/fetch.json"
expect_status 200 "$FETCH" "fetch created task" "$BASE_URL/tasks/$TASK_ID"
json_check "$FETCH" "data['id'] == '$TASK_ID'" "fetch returned the created task"

UPDATE="$TMP_DIR/update.json"
expect_status 200 "$UPDATE" "update task status" \
    -X PATCH \
    -H 'Content-Type: application/json' \
    -d '{"status":"done"}' \
    "$BASE_URL/tasks/$TASK_ID"
json_check "$UPDATE" 'data["status"] == "done"' "task status updated to done"

LISTED="$TMP_DIR/listed.json"
expect_status 200 "$LISTED" "list tasks after create" "$BASE_URL/tasks"
json_check "$LISTED" "any(item['id'] == '$TASK_ID' for item in data)" "created task appears in list"

DELETED_ID="$TASK_ID"
expect_status 204 "$TMP_DIR/delete.json" "delete task" -X DELETE "$BASE_URL/tasks/$DELETED_ID"
TASK_ID=""

GONE="$TMP_DIR/gone.json"
expect_status 404 "$GONE" "deleted task is gone" "$BASE_URL/tasks/$DELETED_ID"
json_check "$GONE" 'data["detail"] == "Task not found"' "not-found error shape"

echo "PASS: API smoke test succeeded against $BASE_URL"
