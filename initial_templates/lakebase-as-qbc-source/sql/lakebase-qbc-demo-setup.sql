-- Lakebase + Lakeflow Connect QBC demo setup
--
-- This is a parameterized template. Substitute values in a secure admin session.
-- Do not commit a populated copy or expose USER_PASSWORD in source control.
-- Run over TLS. Enable native PostgreSQL password login on the Lakebase
-- project before using this file:
--   databricks postgres update-project "${_LB_PROJECT}" spec.enable_pg_native_login \
--     --json '{"spec": {"enable_pg_native_login": true}}'
--
-- Required placeholders:
--   USER_USERNAME  : dedicated QBC runtime role
--   USER_PASSWORD  : native PostgreSQL password
--   DB_CATALOG     : per-run Postgres database (QBC source_catalog), e.g. qbc_<whoami>_<nine_char_id>
--   DBA_USERNAME   : admin role used only for optional role membership
--   _schema        : source schema (seed uses public)
--   _sfx           : empty when the source catalog is unique per run; otherwise a unique table suffix

-- Requested demo bootstrap.
CREATE USER ${USER_USERNAME} PASSWORD '${USER_PASSWORD}';
GRANT CONNECT ON DATABASE ${DB_CATALOG} TO ${USER_USERNAME};
GRANT ALL PRIVILEGES ON DATABASE ${DB_CATALOG} TO ${USER_USERNAME};
GRANT "${USER_USERNAME}" TO "${DBA_USERNAME}";

-- QBC runtime read access. Database privileges do not grant table SELECT.
GRANT USAGE ON SCHEMA ${_schema} TO "${USER_USERNAME}";
GRANT SELECT ON ALL TABLES IN SCHEMA ${_schema} TO "${USER_USERNAME}";
ALTER DEFAULT PRIVILEGES IN SCHEMA ${_schema}
  GRANT SELECT ON TABLES TO "${USER_USERNAME}";

-- Naming contract for the simple single-schema replication path:
-- * Every table name created in ${_schema} must be unique. Use a unique _sfx
--   for this demo and do not reuse it for another demo in the same schema.
-- * Apply the suffix consistently to table, index, and constraint names.
-- * The simple one-source-schema/one-destination-schema mapping uses table names
--   as destination keys, so destination collisions must fail before replication.
-- * An advanced direct-publishing setup may preserve the same table name in
--   different source schemas, but only when the source schema is part of the
--   identity and the destination mapping is schema-aware or explicitly unique.
--
-- Optional collision inspection before CREATE TABLE: adapt the table list if
-- this suffix is shared with another asset; the query should return no rows for
-- a new demo.
SELECT table_schema, table_name
FROM information_schema.tables
WHERE table_schema = '${_schema}'
  AND table_name IN (
    'intpk${_sfx}',
    'strpk${_sfx}',
    'dtix${_sfx}'
  );

-- PostgreSQL UUID support.
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- SCD_TYPE_1 demo: integer primary key and timestamp cursor.
CREATE TABLE IF NOT EXISTS ${_schema}.intpk${_sfx} (
  pk serial PRIMARY KEY,
  dt timestamp NOT NULL
);

-- SCD_TYPE_2 demo: text UUID primary key and timestamp cursor.
CREATE TABLE IF NOT EXISTS ${_schema}.strpk${_sfx} (
  pk text PRIMARY KEY DEFAULT gen_random_uuid()::text,
  dt timestamp NOT NULL
);

-- APPEND_ONLY demo: generated UUID distinguishes demo rows.
-- Keep this table append-only when demonstrating duplicate-key safety.
CREATE TABLE IF NOT EXISTS ${_schema}.dtix${_sfx} (
  pk text NOT NULL DEFAULT gen_random_uuid()::text,
  dt timestamp NOT NULL
);

-- Index the QBC cursor column for incremental source reads.
CREATE INDEX IF NOT EXISTS intpk${_sfx}_dt_idx
  ON ${_schema}.intpk${_sfx} (dt);
CREATE INDEX IF NOT EXISTS strpk${_sfx}_dt_idx
  ON ${_schema}.strpk${_sfx} (dt);
CREATE INDEX IF NOT EXISTS dtix${_sfx}_dt_idx
  ON ${_schema}.dtix${_sfx} (dt);

-- Optional database-enforced uniqueness for dtix when using merge-based modes.
-- Do not add this constraint if the purpose is to demonstrate append-only rows
-- that have no merge key; configure APPEND_ONLY instead.
-- ALTER TABLE ${_schema}.dtix${_sfx}
--   ADD CONSTRAINT dtix${_sfx}_pk PRIMARY KEY (pk);

-- QBC demo mapping:
--   intpk${_sfx}: primary_keys=[pk], cursor_column=dt, scd_type=SCD_TYPE_1
--   strpk${_sfx}: primary_keys=[pk], cursor_column=dt, scd_type=SCD_TYPE_2
--   dtix${_sfx}: cursor_column=dt, scd_type=APPEND_ONLY
--
-- Insert/update rows with strictly increasing dt values. QBC stores a high-water
-- mark and does not re-ingest rows whose cursor is at or below that value.
