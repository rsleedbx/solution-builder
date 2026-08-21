#!/usr/bin/env bash
# Configure the shared native-password QBC role and seed intpk/strpk/dtix
# in THIS RUN's source catalog. No CDC (no slots, publications, WAL grants).
#
# Usage:
#   ./scripts/postgres_configure.sh --id <8-hex> [--whoami <slug>] [--project-id <id>]
#
# Requires: psql, QBC_PG_PASSWORD (or generated once and printed — put it in
# scripts/.env and the shared UC connection only).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/_common.sh"
qbc_load_env
qbc_profile_flag

NINE_CHAR_ID_ARG=""
PROJECT_ID="${LAKEBASE_PROJECT_ID:-$SHARED_PROJECT_DEFAULT}"
BRANCH_ID="${LAKEBASE_BRANCH:-$LAKEBASE_BRANCH_DEFAULT}"
WHOAMI_ARG="${WHOAMI:-}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --id)         NINE_CHAR_ID_ARG="$2"; shift 2 ;;
        --project-id) PROJECT_ID="$2"; shift 2 ;;
        --branch-id)  BRANCH_ID="$2"; shift 2 ;;
        --whoami)     WHOAMI_ARG="$2"; shift 2 ;;
        -h|--help)
            sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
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
QBC_USER="${QBC_PG_USER:-$SHARED_QBC_USER}"
SCHEMA_NAME="${LAKEBASE_SOURCE_SCHEMA:-$SOURCE_SCHEMA_DEFAULT}"
BRANCH_PATH="projects/${PROJECT_ID}/branches/${BRANCH_ID}"
ENDPOINT_PATH="${BRANCH_PATH}/endpoints/primary"

if ! command -v psql >/dev/null 2>&1; then
    echo "[pg-config] ERROR: psql is required" >&2
    exit 1
fi

if [[ -z "${QBC_PG_PASSWORD:-}" ]]; then
    QBC_PG_PASSWORD="$(openssl rand -base64 24 | tr -d '/+=' | cut -c1-24)"
    echo "[pg-config] generated QBC_PG_PASSWORD (store in scripts/.env and the shared UC connection; never Git):"
    echo "  QBC_PG_PASSWORD=$QBC_PG_PASSWORD"
fi
QBC_PW_SQL="${QBC_PG_PASSWORD//\'/\'\'}"

PG_HOST="$(
    databricks postgres get-endpoint "$ENDPOINT_PATH" "${PROFILE_FLAG[@]}" -o json \
    | python3 -c "import sys,json; print(json.load(sys.stdin)['status']['hosts']['host'])"
)"

cred_json="$(databricks postgres generate-database-credential "$ENDPOINT_PATH" "${PROFILE_FLAG[@]}" -o json)"
DBA_TOKEN="$(python3 -c "import json,sys; print(json.load(sys.stdin).get('token') or '')" <<<"$cred_json")"
[[ -n "$DBA_TOKEN" ]] || { echo "[pg-config] ERROR: generate-database-credential returned no token" >&2; exit 1; }

DBA_USER="$(
    databricks current-user me "${PROFILE_FLAG[@]}" -o json \
    | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('userName') or d.get('user_name') or '')"
)"
[[ -n "$DBA_USER" ]] || { echo "[pg-config] ERROR: could not resolve current user for DBA OAuth" >&2; exit 1; }

psql_dba() {
    local db="$1"
    shift
    PGPASSWORD="$DBA_TOKEN" psql "host=${PG_HOST} port=5432 dbname=${db} user=${DBA_USER} sslmode=require" "$@"
}

echo "[pg-config] ensuring shared role ${QBC_USER} and GRANTs on ${DB_NAME}"

# Roles are cluster-wide. Connect to the platform default DB, not the run catalog.
psql_dba databricks_postgres -v ON_ERROR_STOP=1 <<EOF
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '${QBC_USER}') THEN
    CREATE USER ${QBC_USER} PASSWORD '${QBC_PW_SQL}';
  ELSE
    ALTER USER ${QBC_USER} PASSWORD '${QBC_PW_SQL}';
  END IF;
END
\$\$;
GRANT CONNECT ON DATABASE ${DB_NAME} TO ${QBC_USER};
GRANT ALL PRIVILEGES ON DATABASE ${DB_NAME} TO ${QBC_USER};
EOF

psql_dba "$DB_NAME" -v ON_ERROR_STOP=1 <<EOF
GRANT USAGE ON SCHEMA ${SCHEMA_NAME} TO ${QBC_USER};
GRANT SELECT ON ALL TABLES IN SCHEMA ${SCHEMA_NAME} TO ${QBC_USER};
ALTER DEFAULT PRIVILEGES IN SCHEMA ${SCHEMA_NAME}
  GRANT SELECT ON TABLES TO ${QBC_USER};
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE TABLE IF NOT EXISTS ${SCHEMA_NAME}.intpk (
  pk serial PRIMARY KEY,
  dt timestamp NOT NULL
);
CREATE TABLE IF NOT EXISTS ${SCHEMA_NAME}.strpk (
  pk text PRIMARY KEY DEFAULT gen_random_uuid()::text,
  dt timestamp NOT NULL
);
CREATE TABLE IF NOT EXISTS ${SCHEMA_NAME}.dtix (
  pk text NOT NULL DEFAULT gen_random_uuid()::text,
  dt timestamp NOT NULL
);
CREATE INDEX IF NOT EXISTS intpk_dt_idx ON ${SCHEMA_NAME}.intpk (dt);
CREATE INDEX IF NOT EXISTS strpk_dt_idx ON ${SCHEMA_NAME}.strpk (dt);
CREATE INDEX IF NOT EXISTS dtix_dt_idx ON ${SCHEMA_NAME}.dtix (dt);
INSERT INTO ${SCHEMA_NAME}.intpk (dt)
  SELECT v FROM (VALUES (now()), (now() + interval '1 second')) AS t(v)
  WHERE NOT EXISTS (SELECT 1 FROM ${SCHEMA_NAME}.intpk);
INSERT INTO ${SCHEMA_NAME}.strpk (dt)
  SELECT v FROM (VALUES (now()), (now() + interval '1 second')) AS t(v)
  WHERE NOT EXISTS (SELECT 1 FROM ${SCHEMA_NAME}.strpk);
INSERT INTO ${SCHEMA_NAME}.dtix (dt)
  SELECT v FROM (VALUES (now()), (now() + interval '1 second')) AS t(v)
  WHERE NOT EXISTS (SELECT 1 FROM ${SCHEMA_NAME}.dtix);
EOF

echo "[pg-config] done. Tables intpk/strpk/dtix in ${DB_NAME}.${SCHEMA_NAME}"
echo "[pg-config] UC connection uses user=${QBC_USER} password=QBC_PG_PASSWORD (not the DBA OAuth token)."
