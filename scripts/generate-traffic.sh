#!/usr/bin/env bash
#
# Generate bounded CRUD traffic against the Task Board API.
# Usage: ./scripts/generate-traffic.sh [BASE_URL] [DURATION_SECONDS] [INTERVAL_SECONDS]
# Defaults: http://localhost:8080/api, 60 seconds, 0.5 seconds.
#
# Every created task is tracked and deleted on exit, including on error or
# interruption. A missing-UUID read exercises the not-found path without
# creating data.

set -euo pipefail

BASE_URL="${1:-http://localhost:8080/api}"
BASE_URL="${BASE_URL%/}"
DURATION="${2:-60}"
INTERVAL="${3:-0.5}"

CURL_CONNECT_TIMEOUT=3
CURL_MAX_TIME=15
MISSING_TASK_ID="00000000-0000-4000-8000-000000000000"
TITLE_PREFIX="traffic"

TMP_DIR=""
CURL_OK=0
CURL_STATUS=""
CURL_ERROR=""

ITERATIONS=0
CREATED_COUNT=0
DELETED_COUNT=0
REQUEST_ERRORS=0
APP_UNAVAILABLE=0
CLEANUP_LEFTOVERS=0

declare -A PENDING_IDS=()

usage() {
    cat <<EOF
Usage: $0 [BASE_URL] [DURATION_SECONDS] [INTERVAL_SECONDS]

Generate bounded CRUD traffic against the Task Board API.

  BASE_URL           API base URL (default: http://localhost:8080/api)
  DURATION_SECONDS   total run time in seconds (default: 60)
  INTERVAL_SECONDS   delay between iterations in seconds (default: 0.5)

Example: $0 http://localhost:8080/api 90 0.5
EOF
}

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

warn() {
    echo "WARN: $*" >&2
}

print_summary() {
    echo "summary: iterations=$ITERATIONS created=$CREATED_COUNT deleted=$DELETED_COUNT request_errors=$REQUEST_ERRORS cleanup_leftovers=$CLEANUP_LEFTOVERS"
}

record_request_error() {
    REQUEST_ERRORS=$((REQUEST_ERRORS + 1))
    warn "$*"
}

# Sets CURL_OK, CURL_STATUS, and CURL_ERROR. Never lets curl abort the script.
do_request() {
    local method="$1"
    local url="$2"
    local output_file="$3"
    shift 3

    local error_file="$TMP_DIR/curl.err"
    : >"$error_file" 2>/dev/null || true

    if CURL_STATUS=$(curl --silent --show-error \
        --connect-timeout "$CURL_CONNECT_TIMEOUT" \
        --max-time "$CURL_MAX_TIME" \
        --request "$method" \
        --output "$output_file" \
        --write-out '%{http_code}' \
        "$@" "$url" 2>"$error_file"); then
        CURL_OK=1
    else
        CURL_OK=0
        CURL_STATUS="000"
        CURL_ERROR="$(<"$error_file")"
        CURL_ERROR="${CURL_ERROR//$'\n'/ }"
        CURL_ERROR="${CURL_ERROR:-unknown curl error}"
    fi
}

json_field() {
    local file="$1"
    local field="$2"

    python3 - "$file" "$field" <<'PY'
import json
import sys

path, field = sys.argv[1], sys.argv[2]
with open(path, encoding="utf-8") as handle:
    data = json.load(handle)
if not isinstance(data, dict):
    raise SystemExit(1)
value = data.get(field)
if value is None:
    raise SystemExit(1)
print(value)
PY
}

json_is_array() {
    python3 - "$1" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    data = json.load(handle)
raise SystemExit(0 if isinstance(data, list) else 1)
PY
}

check_health() {
    local health_file="$TMP_DIR/health.json"

    do_request GET "$BASE_URL/health" "$health_file"
    if (( ! CURL_OK )); then
        fail "cannot reach $BASE_URL/health: ${CURL_ERROR:-curl error}"
    fi
    if [[ "$CURL_STATUS" != "200" ]]; then
        fail "health check returned HTTP $CURL_STATUS from $BASE_URL/health"
    fi
    if ! python3 - "$health_file" <<'PY'
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as handle:
        data = json.load(handle)
except (OSError, json.JSONDecodeError) as exc:
    print(f"health: invalid response: {exc}", file=sys.stderr)
    raise SystemExit(1)
if not isinstance(data, dict) or data.get("status") != "ok":
    print("health: response status is not ok", file=sys.stderr)
    raise SystemExit(1)
PY
    then
        fail "health check response is not ok"
    fi

    echo "health: ok ($BASE_URL)"
}

cleanup() {
    local status=$?
    local pending_before
    local removed=0
    local already_gone=0
    local id
    local -a pending_list=()

    trap - EXIT INT TERM

    pending_before=${#PENDING_IDS[@]}
    if (( pending_before > 0 )); then
        pending_list=("${!PENDING_IDS[@]}")
        echo "cleanup: removing $pending_before task(s) left by this run" >&2
        for id in "${pending_list[@]}"; do
            do_request DELETE "$BASE_URL/tasks/$id" "$TMP_DIR/cleanup.json"
            if (( CURL_OK )) && [[ "$CURL_STATUS" == "204" ]]; then
                DELETED_COUNT=$((DELETED_COUNT + 1))
                removed=$((removed + 1))
                unset 'PENDING_IDS[$id]'
            elif (( CURL_OK )) && [[ "$CURL_STATUS" == "404" ]]; then
                DELETED_COUNT=$((DELETED_COUNT + 1))
                already_gone=$((already_gone + 1))
                unset 'PENDING_IDS[$id]'
            elif (( CURL_OK )); then
                warn "cleanup: DELETE task $id returned HTTP $CURL_STATUS"
            else
                warn "cleanup: DELETE task $id failed: ${CURL_ERROR:-curl error}"
            fi
        done
    fi

    CLEANUP_LEFTOVERS=${#PENDING_IDS[@]}
    if (( CLEANUP_LEFTOVERS > 0 )); then
        pending_list=("${!PENDING_IDS[@]}")
        for id in "${pending_list[@]}"; do
            echo "cleanup: leftover task id $id" >&2
        done
    fi

    echo "cleanup: checked=$pending_before removed=$removed already_gone=$already_gone leftovers=$CLEANUP_LEFTOVERS"

    if [[ -n "$TMP_DIR" && -d "$TMP_DIR" ]]; then
        rm -rf "$TMP_DIR"
    fi

    print_summary

    if (( CLEANUP_LEFTOVERS > 0 )); then
        exit 1
    fi
    exit "$status"
}

trap cleanup EXIT
trap 'echo; echo "interrupted: cleaning up" >&2; exit 130' INT
trap 'echo; echo "terminated: cleaning up" >&2; exit 143' TERM

require_positive_number() {
    local name="$1"
    local value="$2"

    if ! python3 -c 'import math, sys
try:
    value = float(sys.argv[1])
except ValueError:
    raise SystemExit(1)
raise SystemExit(0 if math.isfinite(value) and value > 0 else 1)' "$value" 2>/dev/null; then
        usage >&2
        fail "$name must be a positive number (got: $value)"
    fi
}

# Each iteration creates one task and exercises list, update, read, not-found,
# and delete. Returns 2 when the API is unreachable so the caller can stop.
run_iteration() {
    local iteration="$1"
    local errors_before=$REQUEST_ERRORS
    local title
    local response
    local created_id=""
    local status
    local updated_status
    local fetched_id

    title="${TITLE_PREFIX}-$(date -u +%Y%m%dT%H%M%SZ)-$$-$iteration"
    response="$TMP_DIR/response.json"

    do_request POST "$BASE_URL/tasks" "$response" \
        --header 'Content-Type: application/json' \
        --data "{\"title\":\"$title\",\"description\":\"generated by scripts/generate-traffic.sh\",\"status\":\"todo\"}"
    if (( ! CURL_OK )); then
        record_request_error "POST /tasks transport failure: ${CURL_ERROR:-curl error}"
        return 2
    fi
    if [[ "$CURL_STATUS" != "201" ]]; then
        record_request_error "POST /tasks returned HTTP $CURL_STATUS (expected 201)"
    elif ! created_id="$(json_field "$response" id 2>/dev/null)"; then
        record_request_error "POST /tasks response did not contain a usable id"
    else
        CREATED_COUNT=$((CREATED_COUNT + 1))
        PENDING_IDS["$created_id"]=1
    fi

    if [[ -z "$created_id" ]]; then
        printf '[%03d] finished with %d request error(s)\n' \
            "$iteration" "$((REQUEST_ERRORS - errors_before))"
        return 0
    fi

    do_request GET "$BASE_URL/tasks" "$response"
    if (( ! CURL_OK )); then
        record_request_error "GET /tasks transport failure: ${CURL_ERROR:-curl error}"
        return 2
    fi
    status=$CURL_STATUS
    if [[ "$status" != "200" ]]; then
        record_request_error "GET /tasks returned HTTP $status (expected 200)"
    elif ! json_is_array "$response"; then
        record_request_error "GET /tasks response is not a JSON array"
    fi

    do_request PATCH "$BASE_URL/tasks/$created_id" "$response" \
        --header 'Content-Type: application/json' \
        --data '{"status":"done"}'
    if (( ! CURL_OK )); then
        record_request_error "PATCH /tasks/$created_id transport failure: ${CURL_ERROR:-curl error}"
        return 2
    fi
    status=$CURL_STATUS
    if [[ "$status" != "200" ]]; then
        record_request_error "PATCH /tasks/$created_id returned HTTP $status (expected 200)"
    elif ! updated_status="$(json_field "$response" status 2>/dev/null)"; then
        record_request_error "PATCH /tasks/$created_id response did not contain a status"
    elif [[ "$updated_status" != "done" ]]; then
        record_request_error "PATCH /tasks/$created_id status is '$updated_status' (expected 'done')"
    fi

    do_request GET "$BASE_URL/tasks/$created_id" "$response"
    if (( ! CURL_OK )); then
        record_request_error "GET /tasks/$created_id transport failure: ${CURL_ERROR:-curl error}"
        return 2
    fi
    status=$CURL_STATUS
    if [[ "$status" != "200" ]]; then
        record_request_error "GET /tasks/$created_id returned HTTP $status (expected 200)"
    elif ! fetched_id="$(json_field "$response" id 2>/dev/null)"; then
        record_request_error "GET /tasks/$created_id response did not contain an id"
    elif [[ "$fetched_id" != "$created_id" ]]; then
        record_request_error "GET /tasks/$created_id returned id '$fetched_id'"
    fi

    do_request GET "$BASE_URL/tasks/$MISSING_TASK_ID" "$response"
    if (( ! CURL_OK )); then
        record_request_error "GET missing task transport failure: ${CURL_ERROR:-curl error}"
        return 2
    fi
    status=$CURL_STATUS
    if [[ ! "$status" =~ ^4[0-9][0-9]$ ]]; then
        record_request_error "GET missing task returned HTTP $status (expected 4xx)"
    fi

    do_request DELETE "$BASE_URL/tasks/$created_id" "$response"
    if (( ! CURL_OK )); then
        record_request_error "DELETE /tasks/$created_id transport failure: ${CURL_ERROR:-curl error}"
        return 2
    fi
    status=$CURL_STATUS
    if [[ "$status" == "204" ]]; then
        DELETED_COUNT=$((DELETED_COUNT + 1))
        unset 'PENDING_IDS[$created_id]'
    elif [[ "$status" == "404" ]]; then
        DELETED_COUNT=$((DELETED_COUNT + 1))
        unset 'PENDING_IDS[$created_id]'
    else
        record_request_error "DELETE /tasks/$created_id returned HTTP $status (expected 204)"
    fi

    printf '[%03d] finished with %d request error(s) (task %s)\n' \
        "$iteration" "$((REQUEST_ERRORS - errors_before))" "$created_id"
    return 0
}

for command in curl python3; do
    if ! command -v "$command" >/dev/null 2>&1; then
        fail "required command not found: $command"
    fi
done

require_positive_number "DURATION_SECONDS" "$DURATION"
require_positive_number "INTERVAL_SECONDS" "$INTERVAL"

DURATION_CEIL="$(python3 -c 'import math, sys; print(max(1, math.ceil(float(sys.argv[1]))))' "$DURATION")"

TMP_DIR="$(mktemp -d)" || fail "could not create a temporary directory"

echo "traffic: target=$BASE_URL duration=${DURATION}s interval=${INTERVAL}s"
check_health

START_SECONDS=$SECONDS
while (( SECONDS - START_SECONDS < DURATION_CEIL )); do
    ITERATIONS=$((ITERATIONS + 1))

    iteration_rc=0
    run_iteration "$ITERATIONS" || iteration_rc=$?
    if (( iteration_rc == 2 )); then
        APP_UNAVAILABLE=1
        break
    fi

    remaining=$((DURATION_CEIL - (SECONDS - START_SECONDS)))
    if (( remaining > 0 )); then
        sleep_for="$(python3 -c 'import sys; print(min(float(sys.argv[1]), float(sys.argv[2])))' "$INTERVAL" "$remaining")"
        sleep "$sleep_for"
    fi
done

if (( APP_UNAVAILABLE )); then
    echo "ERROR: API became unavailable during the run; see request errors above." >&2
    exit 1
fi

echo "traffic: completed"
