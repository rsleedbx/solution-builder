#!/usr/bin/env bash
# Drop THIS RUN's source catalog (Postgres database), dest UC schema, and
# DAB pipeline/job. Keeps the shared Lakebase host, shared UC connection,
# and shared destination catalog. No auto-delete; no project --purge.
#
# Usage:
#   ./scripts/teardown.sh --id <8-hex> [--whoami <slug>] [--project-id <id>]
#                         [--destination-catalog <uc-catalog>]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SEED_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/_common.sh"
qbc_load_env
qbc_profile_flag

NINE_CHAR_ID_ARG=""
PROJECT_ID="${LAKEBASE_PROJECT_ID:-$SHARED_PROJECT_DEFAULT}"
BRANCH_ID="${LAKEBASE_BRANCH:-$LAKEBASE_BRANCH_DEFAULT}"
WHOAMI_ARG="${WHOAMI:-}"
DEST_CATALOG="${DESTINATION_CATALOG:-main}"
CONNECTION_NAME="${CONNECTION_NAME:-$SHARED_CONNECTION_DEFAULT}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --id)                   NINE_CHAR_ID_ARG="$2"; shift 2 ;;
        --project-id)           PROJECT_ID="$2"; shift 2 ;;
        --branch-id)            BRANCH_ID="$2"; shift 2 ;;
        --whoami)               WHOAMI_ARG="$2"; shift 2 ;;
        --destination-catalog)  DEST_CATALOG="$2"; shift 2 ;;
        -h|--help)
            sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "Unknown arg: $1" >&2
            exit 1
            ;;
    esac
done

[[ -z "$NINE_CHAR_ID_ARG" ]] && { echo "Error: --id <8-hex> is required" >&2; exit 1; }
NINE_CHAR_ID="$NINE_CHAR_ID_ARG"
qbc_validate_id "$NINE_CHAR_ID"

if [[ -n "$WHOAMI_ARG" ]]; then
    WHOAMI="$(qbc_sanitize "$WHOAMI_ARG")"
else
    WHOAMI="$(qbc_whoami)"
fi

DB_NAME="$(qbc_source_catalog "$WHOAMI" "$NINE_CHAR_ID")"
DEST_SCHEMA="$(qbc_dest_schema "$WHOAMI" "$NINE_CHAR_ID")"
DB_ID="$(qbc_db_id "$DB_NAME")"
BRANCH_PATH="projects/${PROJECT_ID}/branches/${BRANCH_ID}"

echo "[teardown] id=$NINE_CHAR_ID whoami=$WHOAMI"
echo "[teardown] source catalog=$DB_NAME dest=${DEST_CATALOG}.${DEST_SCHEMA}"
echo "[teardown] keeping host=$PROJECT_ID connection=$CONNECTION_NAME dest catalog=$DEST_CATALOG"

(
    cd "$SEED_DIR"
    databricks bundle destroy --auto-approve "${PROFILE_FLAG[@]}" \
        --var "whoami=${WHOAMI}" \
        --var "nine_char_id=${NINE_CHAR_ID}" \
        --var "lakebase_uc_connection=${CONNECTION_NAME}" \
        --var "lakebase_source_catalog=${DB_NAME}" \
        --var "destination_catalog=${DEST_CATALOG}" \
        --var "destination_schema=${DEST_SCHEMA}" \
        || echo "[teardown] bundle destroy skipped or failed (pipeline may not exist)"
)

databricks schemas delete "${DEST_CATALOG}.${DEST_SCHEMA}" "${PROFILE_FLAG[@]}" \
    || echo "[teardown] dest schema already gone"

databricks postgres delete-database "${BRANCH_PATH}/databases/${DB_ID}" "${PROFILE_FLAG[@]}" \
    || echo "[teardown] source catalog already gone"

echo "[teardown] done for --id ${NINE_CHAR_ID}. Host and UC connection were not deleted."
