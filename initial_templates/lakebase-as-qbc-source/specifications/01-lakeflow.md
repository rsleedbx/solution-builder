# Lakeflow — Lakebase PostgreSQL via Lakeflow Connect QBC

## Shared context

**Demo:** Operational tables live in **Lakebase Autoscaling PostgreSQL**. Movement into Unity Catalog is **Lakeflow Connect query-based connectors (QBC)** — not a Salesforce-shaped fake, not CDC.

**Must follow:** skill package `DEMO_SKILL_DIR/references/lakebase-qbc/` (knowledge + context-instructions). Pattern: `lakebase-as-qbc-source`.

**Target:** shared `${destination_catalog}` + per-run `${destination_schema}` (`<whoami>_<nine_char_id>`). Source catalog for QBC is the **PostgreSQL database name** (`lakebase_source_catalog` = `qbc_<whoami>_<nine_char_id>`), not a registered Lakebase UC catalog and not the platform default `databricks_postgres`.

This spec is **what**, not **how**. No SDP unless `sdp` is selected (it is not). No notebooks as the ingest path.

## Auth (required)

- Direct Lakebase apps may use OAuth tokens as Postgres passwords. **Those tokens are not valid for Lakeflow Connect PostgreSQL QBC.**
- Enable native password login (`spec.enable_pg_native_login`).
- Create a dedicated native-password role. Grant `CONNECT`, schema `USAGE`, and table `SELECT` (see `sql/lakebase-qbc-demo-setup.sql`).
- Store username/password **only** in a Unity Catalog connection of type `POSTGRESQL`. Never in Git, DAB variables, or Markdown.
- Pipeline identity needs `USE CONNECTION` on that connection.

## Ingest scope

- `ingest_scope`: `schema` (default `SCD_TYPE_1` + per-table overrides) or `table` (explicit objects — this seed).
- Duplicate or null merge keys → `APPEND_ONLY` or require a unique non-null key. Never silent SCD merge.
- Simple topology: unique source catalog per run (this seed) **or** unique table names via `_sfx`; destination schema unique per run — **fail**, do not overwrite.
- Multi-schema duplicate names only for explicit direct-publishing.

## Source tables (this seed)

This seed uses **empty** `table_suffix` because uniqueness is the Postgres database. Cursor user-facing name: `cursor_column`. DAB/API: `table_configuration.query_based_connector_config.cursor_columns` with **one** item.

| Source table | Key | Cursor | SCD | Purpose |
|--------------|-----|--------|-----|---------|
| `intpk` | `pk` (serial PK) | `dt` | `SCD_TYPE_1` | Latest-state merge |
| `strpk` | `pk` (text UUID PK) | `dt` | `SCD_TYPE_2` | History-preserving merge |
| `dtix` | generated UUID value; no merge key | `dt` | `APPEND_ONLY` | Duplicate-key / event ingest |

PostgreSQL UUID: `gen_random_uuid()` from `pgcrypto`, not `uuid()`. Insert/update with **strictly increasing** `dt`. Index `dt` on each table.

## Pipeline shape

- Foreign-connection ingestion: `connection_name` = `lakebase_uc_connection`.
- `continuous: false`. Schedule lives on the **job** (`qbc_schedule`), not continuous mode.
- One cursor column per table. Fail preflight if missing.
- `source_catalog`, `source_schema`, `source_table` per object; destination catalog/schema as inputs.

## Not in this solution (unless the user explicitly switches to CDC)

Do not generate: ingestion gateway, replication slot, publication, WAL/CDC grants, staging Volume, `continuous: true`.

## Named variables (placeholders only)

`whoami`, `nine_char_id`, `lakebase_project`, `lakebase_branch`, `lakebase_compute_endpoint`, `lakebase_database`, `lakebase_host`, `lakebase_port`, `lakebase_uc_connection` (shared), `lakebase_source_catalog` (per run), `lakebase_source_schema`, `ingest_scope`, `source_tables`, `destination_catalog` (shared), `destination_schema` (per run), `qbc_schedule`, `cursor_columns_by_table`, `primary_keys_by_table`, `scd_type_by_table`.
