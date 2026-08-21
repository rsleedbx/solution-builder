# Deploy — Lakebase as Lakeflow Connect QBC source

Do **not** commit substituted passwords, workspace IDs, or personal emails.

## Isolation

| Shared | Unique per user/run (`NINE_CHAR_ID`) |
|---|---|
| Lakebase project/endpoint (Postgres **host**) | Source catalog = Postgres database `qbc_<whoami>_<id>` |
| Native-password role + **one** UC `POSTGRESQL` connection to that host | Destination **schema** `<whoami>_<id>` in a **shared** UC catalog |
| Destination UC catalog | Pipeline/job names include the same id |

`NINE_CHAR_ID` is 8 hex digits of epoch seconds. Teardown with `--id` drops the matching Postgres database, dest schema, and pipeline/job. It does **not** drop the host, the UC connection, or the dest catalog. No auto-delete.

Do not use `databricks_postgres` as the ingest catalog (platform default DB). Table names stay `intpk` / `strpk` / `dtix` (no suffix).

## 1. Shared host + this run's source catalog

```bash
cp scripts/env.example scripts/.env   # fill profile, CONNECTION_NAME, QBC_PG_PASSWORD, DESTINATION_CATALOG
./scripts/lakebase_setup_db.sh        # prints WHOAMI, NINE_CHAR_ID, LAKEBASE_SOURCE_CATALOG, DESTINATION_SCHEMA
./scripts/postgres_configure.sh --id <NINE_CHAR_ID>
```

`lakebase_setup_db.sh` enables `spec.enable_pg_native_login`, waits until the endpoint is ACTIVE, and `create-database` for this run. Admin OAuth from `generate-database-credential` is **only** for `psql` as DBA — never put it in the UC connection.

Replay a known run: `./scripts/lakebase_setup_db.sh --id <8-hex>`.

## 2. Unity Catalog PostgreSQL connection (once per host)

Create **one** UC connection of type `POSTGRESQL` against the Lakebase **host** (username + `QBC_PG_PASSWORD` only). Grant the pipeline principal `USE CONNECTION`. Do **not** create a connection per run. QBC objects set `source_catalog` to the per-run Postgres database.

## 3. Bundle

```bash
databricks bundle deploy \
  --var whoami=<whoami> \
  --var nine_char_id=<8-hex> \
  --var destination_catalog=<shared-uc-catalog> \
  --var destination_schema=<whoami>_<8-hex> \
  --var lakebase_uc_connection=<shared-uc-connection-name> \
  --var lakebase_source_catalog=qbc_<whoami>_<8-hex> \
  --var qbc_schedule="0 0/15 * * * ?"
```

Then trigger the QBC pipeline (or let the scheduled job run).

## Teardown (this run only)

```bash
./scripts/teardown.sh --id <8-hex>
```

Equivalent pieces: `databricks bundle destroy` for this id, drop dest schema, `databricks postgres delete-database` for `qbc_<whoami>_<id>`. Never `--purge` a shared project.
