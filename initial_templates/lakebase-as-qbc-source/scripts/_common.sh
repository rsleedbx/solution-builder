#!/usr/bin/env bash
# Shared helpers for QBC seed scripts. Source this file; do not execute it.
# Isolation: shared Lakebase host + shared UC connection; unique Postgres
# source catalog and unique UC dest schema per run, paired by NINE_CHAR_ID.

_qbc_scripts_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_qbc_seed_dir="$(cd "${_qbc_scripts_dir}/.." && pwd)"

SHARED_PROJECT_DEFAULT="${SHARED_PROJECT_DEFAULT:-dbdemos-asset-generator}"
SHARED_QBC_USER="${SHARED_QBC_USER:-qbc_ingest}"
SHARED_CONNECTION_DEFAULT="${SHARED_CONNECTION_DEFAULT:-lakebase-qbc-shared}"
LAKEBASE_BRANCH_DEFAULT="${LAKEBASE_BRANCH_DEFAULT:-production}"
SOURCE_SCHEMA_DEFAULT="${SOURCE_SCHEMA_DEFAULT:-public}"

qbc_load_env() {
    local env_file="${QBC_ENV_FILE:-${_qbc_seed_dir}/scripts/.env}"
    if [[ -f "$env_file" ]]; then
        # shellcheck disable=SC1090
        set -a
        # shellcheck disable=SC1090
        source "$env_file"
        set +a
    fi
}

qbc_profile_flag() {
    PROFILE_FLAG=()
    if [[ -n "${DATABRICKS_CONFIG_PROFILE:-}" ]]; then
        PROFILE_FLAG=(--profile "$DATABRICKS_CONFIG_PROFILE")
    fi
}

qbc_sanitize() {
    echo "$1" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]/_/g; s/__*/_/g; s/^_//; s/_$//' | cut -c1-32
}

qbc_whoami() {
    local raw="${WHOAMI:-}"
    if [[ -z "$raw" ]]; then
        raw="$(
            databricks current-user me "${PROFILE_FLAG[@]}" -o json 2>/dev/null \
            | python3 -c "import sys,json
try:
    d=json.load(sys.stdin)
    print((d.get('userName') or d.get('user_name') or '').split('@')[0])
except Exception:
    print('')"
        )"
    fi
    [[ -z "$raw" ]] && raw="${USER:-user}"
    qbc_sanitize "$raw"
}

qbc_nine_char_id() {
    if [[ -n "${NINE_CHAR_ID:-}" ]]; then
        echo "$NINE_CHAR_ID"
        return
    fi
    date +%s | xargs printf "%08x\n"
}

qbc_source_catalog() {
    local who="$1" nid="$2"
    local name="qbc_${who}_${nid}"
    echo "${name:0:63}"
}

qbc_dest_schema() {
    local who="$1" nid="$2"
    echo "${who}_${nid}"
}

qbc_db_id() {
    local db_name="$1"
    echo "db-${db_name//_/-}"
}

qbc_validate_id() {
    local nid="$1"
    if [[ ! "$nid" =~ ^[0-9a-f]{8}$ ]]; then
        echo "Error: NINE_CHAR_ID must be 8 lowercase hex digits (got: ${nid})" >&2
        return 1
    fi
}
