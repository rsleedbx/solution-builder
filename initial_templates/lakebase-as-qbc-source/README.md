# Lakebase as Lakeflow Connect QBC source

Forkable official template: **Lakebase Autoscaling PostgreSQL** is the operational source; **Lakeflow Connect query-based connectors (QBC)** land three SCD-shaped tables into Unity Catalog.

This seed **uses** the reusable skill knowledge in `.claude/skills/databricks-solution-builder/references/lakebase-qbc/`. Other demos should request pattern `lakebase-as-qbc-source` and keep their own table names. `intpk` / `strpk` / `dtix` are **this seed only**.

## Isolation

Shared Lakebase **host** and one UC connection. Each user/run gets a unique Postgres **source catalog** (database) and a unique UC **destination schema**, paired by `NINE_CHAR_ID`. The destination UC catalog is shared. See `scripts/` and `dab_instructions.md`.

## What you get

| Piece | Role |
|-------|------|
| `scripts/lakebase_setup_db.sh` | Shared project/endpoint + per-run `create-database` + `enable_pg_native_login` |
| `scripts/postgres_configure.sh` | Shared native-password role, GRANTs, `intpk`/`strpk`/`dtix` (no suffix) |
| `scripts/teardown.sh` | Drop matching source catalog + dest schema + pipeline by `--id` |
| `sql/lakebase-qbc-demo-setup.sql` | Parameterized contract (keep `${…}` unsubstituted in Git) |
| `databricks.yml` | Foreign-connection QBC (`continuous: false`) + scheduled job; names include `nine_char_id` |
| `specifications/01-lakeflow.md` | What to ingest (auth, cursor, SCD map) — not CDC |

## Product rules (do not weaken)

- Lakebase **OAuth tokens are not valid** for Lakeflow Connect PostgreSQL QBC. Enable native password login, create a dedicated password role, store username/password **only** in the UC `POSTGRESQL` connection.
- Never emit passwords in Git. Substitute `${USER_PASSWORD}` only in a secure admin session.
- Do **not** add a gateway, replication slot, publication, WAL/CDC grants, staging Volume, or `continuous: true` unless you explicitly switch to CDC.
- One cursor column per table. DAB/API field: `table_configuration.query_based_connector_config.cursor_columns` (one item). User-facing name: `cursor_column`.
- Demo tables (this seed: no suffix; uniqueness is the source catalog):
  - `intpk` — PK `pk`, cursor `dt`, `SCD_TYPE_1`
  - `strpk` — PK `pk`, cursor `dt`, `SCD_TYPE_2`
  - `dtix` — cursor `dt`, `APPEND_ONLY`
- UUID: `gen_random_uuid()` from `pgcrypto`, not `uuid()`. Insert/update with strictly increasing `dt`.

## Deploy

See `dab_instructions.md`. Create the UC connection in the workspace UI **once per host** before bundle deploy; do not put credentials in this repo.

## Architecture

Lakebase host → native-password QBC role → shared UC POSTGRESQL connection → scheduled QBC pipeline (`source_catalog` = per-run database) → shared UC catalog / per-run schema.
