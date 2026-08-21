# Lakebase, Unity Catalog, and Lakeflow Connect QBC

## Scope

Use this pattern when a Solution Builder request requires a Databricks Lakebase PostgreSQL database as the operational source and Lakeflow Connect Query-Based Connectors (QBC) to land source tables into Unity Catalog Delta targets.

## Critical authentication distinction

Lakebase PostgreSQL itself supports two database-authentication paths:

* OAuth token authentication for Databricks identities. The token is used as the PostgreSQL password and must be refreshed because it expires after one hour.
* Native PostgreSQL password authentication using a PostgreSQL role and password.

The Lakeflow Connect PostgreSQL connector is a different integration surface. Its current authentication matrix supports basic authentication with username/password, but does not support OAuth U2M, OAuth M2M, or a manually supplied OAuth refresh token. Therefore, a Lakebase-to-QBC demo must use a native PostgreSQL password role in the PostgreSQL Unity Catalog connection.

Do not confuse OAuth support for direct Lakebase application connections with authentication supported by the Lakeflow Connect PostgreSQL connector.

For new Lakebase Autoscaling projects, password connections may be disabled by default. Enable native PostgreSQL password connections at the project or compute endpoint before creating the QBC password role.

## Architecture

```text
Lakebase Autoscaling PostgreSQL
        |
        | PostgreSQL UC connection
        | dedicated native-password role
        v
Lakeflow Connect QBC
        |
        | scheduled source queries
        | high-water mark on one cursor column
        v
Unity Catalog streaming tables / Delta targets
```

A registered Lakebase catalog and a PostgreSQL UC connection solve different problems:

* Lakebase registration exposes a read-only catalog for governed queries through Unity Catalog.
* The PostgreSQL UC connection stores the endpoint and username/password that QBC uses to query the source database directly.
* QBC writes the results to Unity Catalog streaming tables.

Use both only when the solution needs both governed read/query access and managed ingestion. Do not substitute a registered read-only catalog for the QBC connection unless using foreign-catalog ingestion deliberately.

## Lakebase setup requirements

Create or select an Autoscaling Lakebase project, branch, compute endpoint, and PostgreSQL database. Record the endpoint hostname, port, database name, source schema, and source tables as deployment inputs rather than hardcoding them.

For every table selected for QBC:

* Define a stable, unique, non-null key for SCD_TYPE_1 or SCD_TYPE_2.
* Define exactly one cursor column that increases monotonically. A non-null timestamp or numeric column such as `dt`, `updated_at`, or an increasing sequence is preferred.
* Ensure application writes update the cursor whenever a row changes.
* Index the cursor column for efficient incremental reads.
* Decide whether the destination should use SCD_TYPE_1, SCD_TYPE_2, or APPEND_ONLY.

QBC tracks a high-water mark. It reads rows whose cursor value is greater than the prior high-water mark and stores the new high-water mark after a successful run. It does not capture every intermediate row state between scheduled runs. Rows with cursor values at or below the stored high-water mark are not re-ingested.

## Native PostgreSQL password role for QBC

Create a dedicated ingestion role. Do not use the Lakebase owner, administrator, or a human identity in the UC connection.

The following is the requested demo bootstrap. Run it as a database administrator over a secure SQL connection, after substituting and safely quoting identifier and password values:

```sql
CREATE USER ${USER_USERNAME} PASSWORD '${USER_PASSWORD}';
GRANT CONNECT ON DATABASE ${DB_CATALOG} TO ${USER_USERNAME};
GRANT ALL PRIVILEGES ON DATABASE ${DB_CATALOG} TO ${USER_USERNAME};
GRANT "${USER_USERNAME}" TO "${DBA_USERNAME}";
```

Interpretation of the final statement: it makes `${DBA_USERNAME}` a member of the `${USER_USERNAME}` role. Keep it only when the administrator needs to assume that role for demo setup. It is not required for QBC runtime access.

For a QBC runtime role, the safer production permissions are narrower:

```sql
GRANT CONNECT ON DATABASE ${DB_CATALOG} TO "${USER_USERNAME}";
GRANT USAGE ON SCHEMA ${_schema} TO "${USER_USERNAME}";
GRANT SELECT ON ALL TABLES IN SCHEMA ${_schema} TO "${USER_USERNAME}";
ALTER DEFAULT PRIVILEGES IN SCHEMA ${_schema}
  GRANT SELECT ON TABLES TO "${USER_USERNAME}";
```

`GRANT ALL PRIVILEGES ON DATABASE` does not by itself grant `SELECT` on every table in a schema. For the demo, either grant schema/table privileges explicitly or use the SQL bootstrap file included with this package.

Store the username and password in the PostgreSQL UC connection. Never put credentials in bundle variables, Markdown, notebooks, Git history, or application source code.

## Unity Catalog PostgreSQL connection

Create a Unity Catalog connection with type `POSTGRESQL` for the Lakebase endpoint.

Required connection inputs:

* Host: Lakebase PostgreSQL endpoint hostname.
* Port: normally `5432`.
* Database: the source PostgreSQL database name.
* Username: the dedicated native-password ingestion role.
* Password: the native PostgreSQL password stored in the UC connection.
* TLS/SSL: required by Lakebase; use the platform-supported secure connection settings.

For API- or DAB-authored Lakeflow Connect pipelines, create the PostgreSQL connection before creating the pipeline. Grant the pipeline creator or deployment principal `USE CONNECTION` on the connection. Grant `CREATE CONNECTION` only to the principal responsible for creating the connection.

## Source schema and table selection

Expose two ingestion scopes in the builder:

### Entire schema

Use this when the demo should ingest all eligible tables in a source schema and optionally pick up new tables added to that schema. Generate one table configuration per discovered table, applying a schema-level default of `SCD_TYPE_1` unless the user supplies an override.

For each table, infer or require:

* primary key or unique key for merge-based SCD modes;
* one cursor column;
* an optional per-table `scd_type` override;
* destination naming.

If a table has duplicate or null merge keys, do not silently generate SCD_TYPE_1 or SCD_TYPE_2. Override that table to `APPEND_ONLY`, or add a truly unique, non-null key such as a UUID primary key. Duplicate or null keys can cause data loss during merges; APPEND_ONLY does not perform a merge.

### One table at a time

Use this when the demo needs precise control over source table, cursor, primary keys, destination, and SCD mode. Require the user or discovery step to provide the table configuration explicitly.

The builder must support table-level overrides even when the selection scope is an entire schema. A schema-level default must never overwrite an explicit table-level mode.

## Table naming and replication topology

Table names are unique within a PostgreSQL schema, but the builder must also protect the destination naming contract. Apply a unique demo suffix to every table name created in a source schema, and use the same suffix consistently for related indexes and constraints. Never reuse a suffix for a different demo in the same source schema without an explicit cleanup or mapping decision.

For the simple single-schema replication configuration:

* Treat the source table name as the destination table-name key.
* Require all replicated source tables to map to one destination schema without collisions.
* Fail preflight if two source objects would resolve to the same destination table name; never silently overwrite, merge, or pick an arbitrary source.
* If a source table is renamed, require an explicit source-to-destination mapping rather than inferring that it is the same table.

For the advanced direct-publishing configuration, duplicate table names may be supported across different source schemas because the source identity is the pair `(source_schema, source_table)`. Preserve the source schema in the destination mapping, or require an explicit disambiguating destination name or prefix. This exception does not relax uniqueness within an individual source schema and must not be applied to the simple single-schema configuration.

The builder should expose the topology explicitly: `single_schema_simple` versus `direct_publish_multi_schema`. Do not silently upgrade a simple configuration when a duplicate table name is discovered; stop with an actionable collision error and recommend direct publishing or an explicit destination mapping.

## QBC modes for the demo

QBC supports these history-tracking modes:

* `SCD_TYPE_1`: overwrites the existing destination row with the latest source row; no update history is retained.
* `SCD_TYPE_2`: preserves row history by adding a new version and marking the prior version inactive with version metadata.
* `APPEND_ONLY`: appends each ingested row without merging or overwriting; use it for duplicate-key or event-style demo data.

For incremental QBC, configure one cursor column even for APPEND_ONLY. For SCD_TYPE_1 and SCD_TYPE_2, configure the primary key or unique key used for merges. APPEND_ONLY is the safe mode for fully duplicate source rows because it does not merge on a key.

The user-facing concept is `cursor_column` (one column). In the DAB/API configuration shape, the field is represented as `query_based_connector_config.cursor_columns` containing one item. Do not generate a composite cursor.

## Demo table mapping

Use the demo DDL in the gallery seed `initial_templates/lakebase-as-qbc-source/sql/lakebase-qbc-demo-setup.sql` (same parameterized contract) to create three source tables. Other demos keep their own table names but reuse this QBC contract.

| Source table | Key shape | Cursor | Demo mode | Purpose |
|---|---|---|---|---|
| `intpk${_sfx}` | `serial` primary key | `dt` | `SCD_TYPE_1` | Latest-state merge |
| `strpk${_sfx}` | text UUID primary key | `dt` | `SCD_TYPE_2` | History-preserving merge |
| `dtix${_sfx}` | generated UUID value; use append-only for duplicate-key safety | `dt` | `APPEND_ONLY` | Append/event-style ingestion |

PostgreSQL uses `gen_random_uuid()` rather than a generic `uuid()` function. The SQL file enables `pgcrypto`. A generated UUID is not a mathematical guarantee by itself; use a `PRIMARY KEY` or `UNIQUE` constraint when the demo requires database-enforced uniqueness. For APPEND_ONLY duplicate-row demonstrations, keep the table append-only and use the generated UUID as a row-distinguishing demo value.

Insert or update demo rows with strictly increasing `dt` values. A row whose cursor is equal to or below the QBC high-water mark will not be re-ingested.

## QBC pipeline contract

For PostgreSQL foreign-connection ingestion, identify:

* `connection_name`
* `source_catalog` — the PostgreSQL database name exposed to the connector. For the gallery seed this is a **per-run** database (`qbc_<whoami>_<nine_char_id>`), not the platform default `databricks_postgres`. A shared UC connection points at the host; QBC objects set `source_catalog` per ingest. Other demos may still use `_sfx` inside one database.
* `source_schema`
* `source_table`
* one cursor column;
* `primary_keys` for SCD_TYPE_1 and SCD_TYPE_2;
* `scd_type` when the default is not appropriate;
* destination catalog and schema.

A conceptual DAB/API-shaped table configuration is:

```yaml
resources:
  pipelines:
    lakebase_qbc:
      name: ${var.solution_name}-lakebase-qbc
      continuous: false
      ingestion_definition:
        connection_name: ${var.lakebase_uc_connection}
        objects:
          - table:
              source_catalog: ${var.lakebase_source_catalog}
              source_schema: ${var.lakebase_source_schema}
              source_table: intpk${var.table_suffix}
              destination_catalog: ${var.destination_catalog}
              destination_schema: ${var.destination_schema}
              table_configuration:
                primary_keys:
                  - pk
                query_based_connector_config:
                  cursor_columns:
                    - dt
                scd_type: SCD_TYPE_1
```

For `strpk${var.table_suffix}`, use `primary_keys: [pk]` and `scd_type: SCD_TYPE_2`. For `dtix${var.table_suffix}`, use `scd_type: APPEND_ONLY` and still configure `dt` as the cursor for incremental QBC.

Treat the YAML above as a structural template and validate exact fields against the repository's pinned Databricks CLI or SDK version before shipping. QBC is triggered/scheduled rather than continuous; put the actual interval or cron schedule in the surrounding job/orchestration configuration.

## What not to generate for QBC

Do not generate any of the following unless the user explicitly selects CDC:

* ingestion gateway;
* logical replication slot;
* PostgreSQL publication or WAL/CDC configuration;
* CDC-specific replication role grants;
* staging Volume for extracted change logs;
* continuous pipeline mode.

CDC and QBC are separate patterns. CDC captures changes from a change feed and requires CDC infrastructure. QBC periodically queries the source and trades lower infrastructure complexity for scheduled freshness and additional source-table load.

## Preflight checks

Fail the build with an actionable error when any check fails:

* native PostgreSQL password connections are enabled for the Lakebase project or endpoint;
* Lakebase project, branch, compute endpoint, and database are specified;
* endpoint hostname and port are present;
* UC connection exists and is PostgreSQL type;
* the connection uses username/password, not an OAuth token field;
* connection credentials are not embedded in source files;
* source schema and selected tables exist;
* source tables have a stable key for SCD_TYPE_1/SCD_TYPE_2;
* APPEND_ONLY is selected for duplicate-key or no-merge tables;
* exactly one cursor column exists and is non-null and monotonically increasing;
* cursor indexes are present or explicitly waived for the demo;
* destination catalog and schema exist;
* pipeline identity has `USE CONNECTION` and destination write privileges;
* serverless compute can reach Lakebase;
* the pipeline is scheduled and not continuous;
* no CDC gateway or staging volume is present in a QBC plan.

## Sources

* [PostgreSQL ingestion connector](https://docs.databricks.com/aws/en/ingestion/lakeflow-connect/postgresql)
* [Query-based connectors](https://docs.databricks.com/aws/en/ingestion/lakeflow-connect/query-based-overview)
* [Query-based connector reference](https://docs.databricks.com/aws/en/ingestion/lakeflow-connect/query-based-reference)
* [Query-based connector limitations](https://docs.databricks.com/aws/en/ingestion/lakeflow-connect/query-based-limits)
* [Enable history tracking](https://docs.databricks.com/aws/en/ingestion/lakeflow-connect/scd)
* [Lakebase authentication](https://docs.databricks.com/aws/en/oltp/projects/authentication)
* [Create Postgres roles](https://docs.databricks.com/aws/en/oltp/projects/postgres-roles)
* [Register a Lakebase database in Unity Catalog](https://docs.databricks.com/aws/en/oltp/projects/register-uc)
