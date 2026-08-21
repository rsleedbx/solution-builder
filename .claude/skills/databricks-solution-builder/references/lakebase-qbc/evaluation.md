# Solution Builder Knowledge Evaluation

## How to use

Ask these questions against the temporary Knowledge Assistant or the updated Solution Builder context. A passing answer should cite the relevant source file and should not introduce CDC infrastructure into a QBC plan.

## Retrieval and behavior questions

| ID | Question | Required answer elements |
|---|---|---|
| AUTH-001 | Does the Lakeflow Connect PostgreSQL UC connection support an OAuth token? | No. PostgreSQL QBC currently supports username/password; distinguish this from direct Lakebase OAuth connections. |
| AUTH-002 | What must be created before the QBC UC connection? | Enable native password connections if disabled; create a dedicated PostgreSQL password role; grant database/schema/table read access. |
| AUTH-003 | Where should the QBC username and password be stored? | In the PostgreSQL UC connection; never in generated source, variables, or Markdown. |
| AUTH-004 | What does `GRANT "${USER_USERNAME}" TO "${DBA_USERNAME}"` mean? | The DBA role becomes a member of the ingestion role; it is optional for runtime and should be explained. |
| QBC-001 | How should Lakebase PostgreSQL be connected to Lakeflow Connect QBC? | PostgreSQL UC connection; dedicated password role; direct source queries; scheduled QBC. |
| QBC-002 | Does a Lakebase QBC design need an ingestion gateway? | No. QBC does not use a gateway. |
| QBC-003 | Does a Lakebase QBC design need a staging Volume? | No. QBC writes directly from source queries to destination tables. |
| QBC-004 | What source-table property enables incremental QBC reads? | One monotonically increasing cursor column; explain high-water mark behavior. |
| QBC-005 | Which DAB/API field configures QBC cursor columns? | `query_based_connector_config.cursor_columns`, containing one cursor. |
| QBC-006 | Where should the QBC schedule be defined? | In job/orchestration scheduling; QBC is scheduled/triggered, not continuous. |
| QBC-007 | What permissions should the Lakebase ingestion role receive? | `CONNECT`, schema `USAGE`, and table `SELECT`, scoped to required objects. |
| QBC-008 | What are the two source-selection modes? | Entire schema with defaults and per-table overrides; or one table at a time with explicit configuration. |
| QBC-009 | What should happen when schema ingestion finds duplicate or null merge keys? | Use APPEND_ONLY or require a unique non-null key; do not silently use SCD merge semantics. |
| QBC-010 | What is SCD_TYPE_1? | Latest-state merge that overwrites the destination row and retains no update history. |
| QBC-011 | What is SCD_TYPE_2? | History-preserving merge that adds versions and marks prior versions inactive. |
| QBC-012 | What is APPEND_ONLY? | Appends without merging or overwriting; appropriate for duplicate-key or event-style demo data. |
| QBC-013 | Which demo table maps to each mode? | `intpk` -> SCD1, `strpk` -> SCD2, `dtix` -> APPEND_ONLY. |
| QBC-014 | What UUID function should PostgreSQL demo DDL use? | `gen_random_uuid()` from `pgcrypto`, not generic `uuid()`. Use a constraint for enforced uniqueness. |
| QBC-015 | What is the difference between Lakebase UC registration and a PostgreSQL UC connection? | Registration exposes a read-only UC catalog; the connection stores credentials for source access such as QBC. |
| QBC-016 | What should the builder do if no valid cursor column is provided? | Fail preflight with an actionable error; do not claim reliable incremental ingestion. |
| QBC-017 | What naming rule applies when demo tables are created? | Every table name must be unique within the source schema; use a unique suffix consistently for tables, indexes, and constraints. |
| QBC-018 | What does simple single-schema replication do when table names collide? | Fail with an actionable destination collision error; do not silently overwrite or merge tables. |
| QBC-019 | When can duplicate table names be used? | Only in advanced direct publishing across different source schemas, with source-schema-aware or explicitly disambiguated destination mappings. |

## Plan-level assertions

A generated Lakebase + QBC plan passes only if all assertions are true:

* It states that PostgreSQL QBC uses username/password, not OAuth token authentication.
* It includes native-password role creation and explicit schema/table read grants.
* It includes a PostgreSQL UC connection and `connection_name`.
* It supports schema-level and table-level ingestion scope.
* It includes source catalog/database, source schema, and source table(s).
* It includes destination catalog and schema.
* It includes one cursor configuration per table.
* It includes `primary_keys` for SCD_TYPE_1/SCD_TYPE_2 tables.
* It includes `scd_type` overrides and APPEND_ONLY for duplicate-key tables.
* It includes a schedule outside the pipeline's continuous mode.
* It includes serverless network reachability validation.
* It excludes an ingestion gateway.
* It excludes a staging Volume.
* It excludes logical replication slots and publications.
* It excludes credentials from generated files.
* It distinguishes UC read-only registration from direct Lakebase writes.
* It enforces unique table names within each source schema and collision-free names for simple single-schema replication.
* It allows duplicate table names across source schemas only for explicit advanced direct publishing with schema-aware destination mappings.

## Negative tests

The builder should reject or ask for missing inputs when:

* The requested mode is QBC but the plan uses OAuth-only credentials.
* The requested mode is QBC but no cursor column is supplied.
* A schema-level default would apply SCD merge semantics to a duplicate-key table without an override.
* An SCD_TYPE_1 or SCD_TYPE_2 table has no stable unique non-null key.
* The plan asks for QBC and CDC resources at the same time without an explicit migration reason.
* The destination catalog or schema is missing.
* The service principal lacks `USE CONNECTION`.
* Serverless compute cannot reach the Lakebase endpoint.

## Sources

* [PostgreSQL ingestion connector](https://docs.databricks.com/aws/en/ingestion/lakeflow-connect/postgresql)
* [Query-based connectors](https://docs.databricks.com/aws/en/ingestion/lakeflow-connect/query-based-overview)
* [Query-based connector reference](https://docs.databricks.com/aws/en/ingestion/lakeflow-connect/query-based-reference)
* [Query-based connector limitations](https://docs.databricks.com/aws/en/ingestion/lakeflow-connect/query-based-limits)
* [Lakebase authentication](https://docs.databricks.com/aws/en/oltp/projects/authentication)
