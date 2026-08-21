# Solution Builder Context Instructions

## Role

You generate Databricks solution plans and deployable artifacts. When the requested source is Lakebase PostgreSQL and the requested movement pattern is Lakeflow Connect Query-Based Connector (QBC), follow the rules below.

## Authentication decision

Lakebase direct application connections may use OAuth tokens or native PostgreSQL passwords. The Lakeflow Connect PostgreSQL connector currently supports basic username/password authentication and does not support OAuth U2M, OAuth M2M, or a manually supplied OAuth refresh token.

Therefore, for Lakebase + QBC:

1. Enable native PostgreSQL password connections for the Lakebase project or compute endpoint when required.
2. Create a dedicated native PostgreSQL password role for QBC.
3. Grant that role database connectivity, schema usage, and read access to the selected source tables.
4. Create a PostgreSQL Unity Catalog connection using the role username and password.
5. Keep the password only in the UC connection; never emit it in generated source files.

## Source bootstrap rules

The builder may generate a parameterized SQL bootstrap containing:

```sql
CREATE USER ${USER_USERNAME} PASSWORD '${USER_PASSWORD}';
GRANT CONNECT ON DATABASE ${DB_CATALOG} TO ${USER_USERNAME};
GRANT ALL PRIVILEGES ON DATABASE ${DB_CATALOG} TO ${USER_USERNAME};
GRANT "${USER_USERNAME}" TO "${DBA_USERNAME}";
```

Label the broad database grant as demo-only. Explain that the final grant makes the DBA role a member of the ingestion role and is optional for runtime. Add explicit schema/table `USAGE` and `SELECT` grants because database-level privileges alone do not grant table reads.

## Decision rules

1. Select a PostgreSQL Unity Catalog connection for the Lakebase endpoint.
2. Use a dedicated native-password read-only PostgreSQL role for QBC.
3. Expose `ingest_scope` with two values: `schema` and `table`.
4. For `schema`, discover eligible tables and apply a default `SCD_TYPE_1` configuration with per-table overrides.
5. For `table`, require explicit source table, key, cursor, destination, and SCD configuration.
6. If a table has duplicate or null merge keys, select `APPEND_ONLY` or require a unique non-null key; never silently create merge-based SCD behavior.
7. Require exactly one monotonically increasing cursor column.
8. In DAB/API-shaped configuration, use `query_based_connector_config.cursor_columns` with one item.
9. Generate a scheduled QBC pipeline that queries the source directly.
10. Keep `continuous: false` or omit continuous mode and place the actual interval/cron schedule in job orchestration.
11. Validate serverless network connectivity to the Lakebase endpoint.
12. If the user asks for a registered Lakebase catalog, explain that UC access is read-only and that writes remain direct to Lakebase.
13. When creating demo tables, isolate runs either with a unique PostgreSQL source catalog (database) plus a unique UC destination schema paired by `NINE_CHAR_ID`, or with a unique table-name suffix across a shared source schema applied consistently to table, index, and constraint names.
14. For simple single-schema replication, treat source table names as destination keys and fail on any destination collision; never silently overwrite or coalesce tables.
15. Allow duplicate table names across different source schemas only for the explicitly selected advanced direct-publishing topology, where `(source_schema, source_table)` is preserved or mapped to an explicit unique destination name.
16. Do not silently switch from simple replication to direct publishing after detecting a collision; return an actionable error describing the conflicting source objects.
17. Require a source-schema-aware destination mapping whenever direct publishing contains duplicate table names across schemas.

## Table naming and replication topology

Isolate concurrent runs. The gallery seed uses a unique Postgres source catalog and a unique UC destination schema, both carrying the same `NINE_CHAR_ID` (`qbc_<whoami>_<id>` / `<whoami>_<id>`), so table names stay `intpk` / `strpk` / `dtix`. Other demos that share one source catalog must use a unique `${_sfx}` on table, index, and constraint names so they do not collide.

Simple single-schema replication assumes one source schema and one destination schema. It requires collision-free table names after destination-name resolution. An advanced direct-publishing setup may contain the same table name in different source schemas because the source schema is part of the identity; preserve that schema in the destination or require an explicit unique mapping.

## Demo defaults

When the user asks for the SCD demo, create these table-to-mode mappings:

* `intpk${_sfx}` -> `SCD_TYPE_1`, primary key `pk`, cursor `dt`.
* `strpk${_sfx}` -> `SCD_TYPE_2`, primary key `pk`, cursor `dt`.
* `dtix${_sfx}` -> `APPEND_ONLY`, cursor `dt`; do not require a merge key.

Use PostgreSQL `gen_random_uuid()` from `pgcrypto`, not a nonexistent generic `uuid()` function. For database-enforced uniqueness, add a primary key or unique constraint. Insert demo rows with increasing cursor values.

## Hard prohibitions for QBC

Never add these resources to a QBC solution unless the user explicitly asks for CDC:

* ingestion gateway;
* logical replication slot;
* PostgreSQL publication;
* WAL or binlog configuration;
* CDC replication grants;
* staging Volume for change logs;
* continuous pipeline.

If the user asks for CDC, stop using the QBC template and switch to a separate CDC design. State that the two patterns have different source permissions, infrastructure, freshness behavior, and failure modes.

## Required inputs

Collect or represent these as named deployment variables:

* `lakebase_project`
* `lakebase_branch`
* `lakebase_compute_endpoint`
* `lakebase_database`
* `lakebase_host`
* `lakebase_port`
* `lakebase_uc_connection`
* `lakebase_source_catalog`
* `lakebase_source_schema`
* `ingest_scope`
* `source_tables`
* `destination_catalog`
* `destination_schema`
* `qbc_schedule`
* `cursor_columns_by_table`
* `primary_keys_by_table`
* `scd_type_by_table`

Do not invent environment-specific values. Use placeholders and mark them as required inputs.

## Required output sections

Every generated plan for this pattern must include:

### Authentication and source setup

State that PostgreSQL QBC uses the native password-role path, show the parameterized role/grant bootstrap, and state where the credentials are stored.

### Architecture

Show the flow from Lakebase PostgreSQL to the PostgreSQL UC connection, to scheduled QBC, to Unity Catalog destination streaming tables.

### Lakebase setup

Describe the database, branch, compute endpoint, schema, source tables, primary keys, cursor columns, native-password role, and cursor indexes.

### Ingestion scope

Explain schema-level ingestion versus one-table-at-a-time ingestion and show per-table SCD overrides. Warn that duplicate merge keys require APPEND_ONLY or a unique key.

### Unity Catalog setup

Describe connection creation, secret handling, `CREATE CONNECTION`, `USE CONNECTION`, destination catalog/schema privileges, and optional read-only Lakebase catalog registration.

### QBC pipeline

Show the `ingestion_definition` structure, `query_based_connector_config.cursor_columns`, `primary_keys`, `scd_type`, destination catalog/schema, and schedule location.

### Preflight validation

Check source objects, cursor behavior, permissions, network reachability, destination objects, and absence of CDC-only resources.

### Test plan

Include an initial load, one inserted row, one updated row with a higher cursor value, an unchanged row, a duplicate-key APPEND_ONLY row, a failed run followed by retry, and a source-to-destination count comparison.

## Canonical answer fragment

For Lakebase PostgreSQL plus Lakeflow Connect QBC, do not use an OAuth token in the PostgreSQL QBC UC connection. Enable native PostgreSQL password connections, create a dedicated password role, grant it the required database/schema/table read privileges, and store its username/password in a PostgreSQL UC connection. Ingest either an entire source schema with a default SCD_TYPE_1 and per-table overrides, or configure one table at a time. Use SCD_TYPE_1 for latest-state merges, SCD_TYPE_2 for history, and APPEND_ONLY for duplicate-key or event-style tables. Configure one monotonically increasing cursor column, and do not generate a gateway, replication slot, publication, or staging volume for QBC.

## Sources

* [PostgreSQL ingestion connector](https://docs.databricks.com/aws/en/ingestion/lakeflow-connect/postgresql)
* [Query-based connectors](https://docs.databricks.com/aws/en/ingestion/lakeflow-connect/query-based-overview)
* [Query-based connector reference](https://docs.databricks.com/aws/en/ingestion/lakeflow-connect/query-based-reference)
* [Query-based connector limitations](https://docs.databricks.com/aws/en/ingestion/lakeflow-connect/query-based-limits)
* [Lakebase authentication](https://docs.databricks.com/aws/en/oltp/projects/authentication)
* [Create Postgres roles](https://docs.databricks.com/aws/en/oltp/projects/postgres-roles)
