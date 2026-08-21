#!/usr/bin/env bash
# Ensure a shared Lakebase host exists, then create THIS RUN's Postgres
# database (QBC source_catalog). Idempotent for the host; unique catalog
# per NINE_CHAR_ID.
#
# Usage:
#   ./scripts/lakebase_setup_db.sh [--id <8-hex>] [--project-id <id>] [--branch-id <id>] [--whoami <slug>]
#
# Isolation:
#   Shared: Lakebase project/endpoint (Postgres host) + UC connection (not created here).
#   Unique: source catalog qbc_${WHOAMI}_${NINE_CHAR_ID}
#           dest schema   ${WHOAMI}_${NINE_CHAR_ID}
#
# Does not delete the project. Does not mint a UC connection per run.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/_common.sh"
qbc_load_env
qbc_profile_flag

NINE_CHAR_ID_ARG=""
PROJECT_ID="${LAKEBASE_PROJECT_ID:-}"
BRANCH_ID="${LAKEBASE_BRANCH:-$LAKEBASE_BRANCH_DEFAULT}"
WHOAMI_ARG="${WHOAMI:-}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --id)         NINE_CHAR_ID_ARG="$2"; shift 2 ;;
        --project-id) PROJECT_ID="$2"; shift 2 ;;
        --branch-id)  BRANCH_ID="$2"; shift 2 ;;
        --whoami)     WHOAMI_ARG="$2"; shift 2 ;;
        -h|--help)
            sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "Unknown arg: $1" >&2
            echo "Usage: $0 [--id <8-hex>] [--project-id <id>] [--branch-id <id>] [--whoami <slug>]" >&2
            exit 1
            ;;
    esac
done

USE_SHARED_DEFAULT=false
if [[ -z "$PROJECT_ID" ]]; then
    PROJECT_ID="$SHARED_PROJECT_DEFAULT"
    USE_SHARED_DEFAULT=true
fi

if [[ -n "$NINE_CHAR_ID_ARG" ]]; then
    NINE_CHAR_ID="$NINE_CHAR_ID_ARG"
else
    NINE_CHAR_ID="$(qbc_nine_char_id)"
fi
qbc_validate_id "$NINE_CHAR_ID"

if [[ -n "$WHOAMI_ARG" ]]; then
    WHOAMI="$(qbc_sanitize "$WHOAMI_ARG")"
else
    WHOAMI="$(qbc_whoami)"
fi

DB_NAME="$(qbc_source_catalog "$WHOAMI" "$NINE_CHAR_ID")"
DEST_SCHEMA="$(qbc_dest_schema "$WHOAMI" "$NINE_CHAR_ID")"
DB_ID="$(qbc_db_id "$DB_NAME")"
CONNECTION_NAME="${CONNECTION_NAME:-$SHARED_CONNECTION_DEFAULT}"

ensure_project() {
    local p="$1"
    if databricks postgres get-project "projects/$p" "${PROFILE_FLAG[@]}" > /dev/null 2>&1; then
        return 0
    fi
    if databricks postgres create-project "$p" "${PROFILE_FLAG[@]}" \
        --json "{\"spec\":{\"display_name\":\"$p\",\"pg_version\":17}}" > /dev/null 2>&1; then
        return 0
    fi
    return 1
}

ensure_branch_and_endpoint() {
    local proj="$1"
    local branch_path="projects/$proj/branches/$BRANCH_ID"
    if ! databricks postgres get-branch "$branch_path" "${PROFILE_FLAG[@]}" > /dev/null 2>&1; then
        databricks postgres create-branch "projects/$proj" "$BRANCH_ID" "${PROFILE_FLAG[@]}" \
            --json '{"spec":{"no_expiry":true}}' > /dev/null
    fi
    if ! databricks postgres get-endpoint "$branch_path/endpoints/primary" "${PROFILE_FLAG[@]}" > /dev/null 2>&1; then
        databricks postgres create-endpoint "$branch_path" primary "${PROFILE_FLAG[@]}" \
            --json '{"spec":{"endpoint_type":"ENDPOINT_TYPE_READ_WRITE","autoscaling_limit_min_cu":0.5,"autoscaling_limit_max_cu":2}}' > /dev/null
    fi
}

enable_native_login() {
    local proj="$1"
    databricks postgres update-project "projects/$proj" spec.enable_pg_native_login \
        "${PROFILE_FLAG[@]}" \
        --json '{"spec": {"enable_pg_native_login": true}}' > /dev/null
}

wait_endpoint_active() {
    local path="$1"
    local deadline=$((SECONDS + 300))
    local state disabled
    echo "[setup-db] waiting for endpoint ACTIVE ($path)"
    while (( SECONDS < deadline )); do
        local json
        json="$(databricks postgres get-endpoint "$path" "${PROFILE_FLAG[@]}" -o json 2>/dev/null || true)"
        if [[ -n "$json" ]]; then
            state="$(python3 -c "import json,sys; d=json.load(sys.stdin); s=d.get('status') or {}; print(s.get('current_state') or s.get('state') or '')" <<<"$json")"
            disabled="$(python3 -c "import json,sys; d=json.load(sys.stdin); print(str((d.get('status') or {}).get('disabled', False)).lower())" <<<"$json")"
            if [[ "$state" == "ACTIVE" && "$disabled" != "true" ]]; then
                echo "[setup-db] endpoint ACTIVE"
                return 0
            fi
        fi
        sleep 5
    done
    echo "[setup-db] ERROR: timed out waiting for endpoint ACTIVE" >&2
    return 1
}

try_create_database() {
    local proj="$1"
    local branch_path="projects/$proj/branches/$BRANCH_ID"
    if databricks postgres get-database "$branch_path/databases/$DB_ID" "${PROFILE_FLAG[@]}" > /dev/null 2>&1; then
        echo "exists"
        return 0
    fi
    local owner_role
    owner_role="$(
        databricks postgres list-roles "$branch_path" "${PROFILE_FLAG[@]}" -o json 2>/dev/null \
        | python3 -c "import sys,json; rs=json.load(sys.stdin); print(rs[0]['name']) if rs else ''"
    )"
    [[ -z "$owner_role" ]] && return 1
    if databricks postgres create-database "$branch_path" "${PROFILE_FLAG[@]}" \
        --database-id "$DB_ID" \
        --json "{\"spec\":{\"postgres_database\":\"$DB_NAME\",\"role\":\"$owner_role\"}}" > /dev/null 2>&1; then
        echo "created"
        return 0
    fi
    return 1
}

ensure_project "$PROJECT_ID" || {
    echo "[setup-db] ERROR: cannot create or access project '$PROJECT_ID'" >&2
    exit 1
}
echo "[setup-db] project: $PROJECT_ID"
ensure_branch_and_endpoint "$PROJECT_ID"
enable_native_login "$PROJECT_ID"
echo "[setup-db] enable_pg_native_login: true"
BRANCH_PATH="projects/$PROJECT_ID/branches/$BRANCH_ID"
wait_endpoint_active "$BRANCH_PATH/endpoints/primary"

result="$(try_create_database "$PROJECT_ID" || true)"
if [[ -z "$result" ]]; then
    if ! $USE_SHARED_DEFAULT; then
        echo "[setup-db] ERROR: could not create database '$DB_NAME' in project '$PROJECT_ID'." >&2
        echo "[setup-db]   Inspect with: databricks postgres list-databases $BRANCH_PATH" >&2
        exit 1
    fi
    echo "[setup-db] '$PROJECT_ID' rejected the database (likely full). Trying fallbacks…"
    for i in 2 3 4 5 6 7 8 9; do
        FALLBACK="${SHARED_PROJECT_DEFAULT}-${i}"
        echo "[setup-db]   trying $FALLBACK"
        ensure_project "$FALLBACK" || continue
        ensure_branch_and_endpoint "$FALLBACK"
        enable_native_login "$FALLBACK"
        wait_endpoint_active "projects/$FALLBACK/branches/$BRANCH_ID/endpoints/primary" || continue
        result="$(try_create_database "$FALLBACK" || true)"
        if [[ -n "$result" ]]; then
            PROJECT_ID="$FALLBACK"
            BRANCH_PATH="projects/$FALLBACK/branches/$BRANCH_ID"
            break
        fi
    done
    [[ -z "$result" ]] && {
        echo "[setup-db] ERROR: exhausted fallbacks (-2..-9). Free up a project or pass --project-id." >&2
        exit 1
    }
fi
echo "[setup-db] source catalog '$DB_NAME' (id=$DB_ID): $result"

PG_HOST="$(
    databricks postgres get-endpoint "$BRANCH_PATH/endpoints/primary" "${PROFILE_FLAG[@]}" -o json \
    | python3 -c "import sys,json; print(json.load(sys.stdin)['status']['hosts']['host'])"
)"

cat <<EOF

[setup-db] done. Shared host; unique source catalog + dest schema for this run.

  WHOAMI=$WHOAMI
  NINE_CHAR_ID=$NINE_CHAR_ID
  LAKEBASE_PROJECT_ID=$PROJECT_ID
  LAKEBASE_ENDPOINT=$BRANCH_PATH/endpoints/primary
  PGHOST=$PG_HOST
  LAKEBASE_SOURCE_CATALOG=$DB_NAME
  DESTINATION_SCHEMA=$DEST_SCHEMA
  CONNECTION_NAME=$CONNECTION_NAME

  # Shared UC POSTGRESQL connection (create once in the UI; not per run):
  #   host=$PG_HOST  port=5432  user=${QBC_PG_USER:-$SHARED_QBC_USER}
  #   password=QBC_PG_PASSWORD only — never an OAuth token
  #   database=databricks_postgres (maintenance DB; QBC objects set source_catalog)

  Next:
    ./scripts/postgres_configure.sh --id $NINE_CHAR_ID --whoami $WHOAMI
    databricks bundle deploy \\
      --var whoami=$WHOAMI \\
      --var nine_char_id=$NINE_CHAR_ID \\
      --var lakebase_uc_connection=$CONNECTION_NAME \\
      --var lakebase_source_catalog=$DB_NAME \\
      --var destination_catalog=\${DESTINATION_CATALOG:-main} \\
      --var destination_schema=$DEST_SCHEMA

  Teardown this run only:
    ./scripts/teardown.sh --id $NINE_CHAR_ID --whoami $WHOAMI

EOF
