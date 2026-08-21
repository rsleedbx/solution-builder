"""Static assertions from references/lakebase-qbc/evaluation.md.

These lock the product contract: OAuth is forbidden for PG QBC, cursor field
name, demo SCD map, and QBC DAB must not mix in CDC infrastructure.
"""

from __future__ import annotations

import json
import re
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SKILL = REPO / ".claude" / "skills" / "databricks-solution-builder"
SEED = REPO / "initial_templates" / "lakebase-as-qbc-source"
KNOWLEDGE = SKILL / "references" / "lakebase-qbc" / "knowledge.md"
CONTEXT = SKILL / "references" / "lakebase-qbc" / "context-instructions.md"
EVAL = SKILL / "references" / "lakebase-qbc" / "evaluation.md"
PATTERN = SKILL / "references" / "blocks" / "patterns" / "lakebase-as-qbc-source.md"
DAB = SEED / "databricks.yml"
SQL = SEED / "sql" / "lakebase-qbc-demo-setup.sql"
SPEC = SEED / "specifications" / "01-lakeflow.md"


def _read(path: Path) -> str:
    assert path.is_file(), f"missing {path}"
    return path.read_text()


def test_oauth_forbidden_for_postgresql_qbc() -> None:
    knowledge = _read(KNOWLEDGE)
    spec = _read(SPEC)
    eval_md = _read(EVAL)
    ctx = _read(CONTEXT)
    for blob in (knowledge, spec, ctx):
        assert "OAuth" in blob
        assert re.search(
            r"does not support OAuth|not valid for.{0,80}QBC|not an OAuth|do not use an OAuth",
            blob,
            re.I,
        )
    assert "OAuth token" in eval_md
    assert "username/password" in knowledge


def test_cursor_field_is_query_based_connector_config_cursor_columns() -> None:
    dab = _read(DAB)
    knowledge = _read(KNOWLEDGE)
    spec = _read(SPEC)
    for blob in (dab, knowledge, spec):
        assert "query_based_connector_config" in blob
        assert "cursor_columns" in blob
    assert dab.count("cursor_columns") >= 3
    assert re.search(r"cursor_columns:\s*\n\s*- dt", dab)
    assert 'default: ""' in dab or "table_suffix" in dab


def test_demo_scd_map_intpk_strpk_dtix() -> None:
    dab = _read(DAB)
    sql = _read(SQL)
    knowledge = _read(KNOWLEDGE)
    eval_md = _read(EVAL)
    assert "intpk" in dab and "strpk" in dab and "dtix" in dab
    assert "SCD_TYPE_1" in dab and "SCD_TYPE_2" in dab and "APPEND_ONLY" in dab
    assert "intpk" in sql and "strpk" in sql and "dtix" in sql
    assert "SCD_TYPE_1" in knowledge and "intpk" in knowledge
    assert "intpk" in eval_md and "SCD1" in eval_md or "SCD_TYPE_1" in eval_md
    # Order of mapping in DAB objects: intpk → SCD1, strpk → SCD2, dtix → APPEND_ONLY
    intpk_block = dab.split("source_table: intpk")[1].split("source_table:")[0]
    strpk_block = dab.split("source_table: strpk")[1].split("source_table:")[0]
    dtix_block = dab.split("source_table: dtix")[1]
    assert "SCD_TYPE_1" in intpk_block
    assert "SCD_TYPE_2" in strpk_block
    assert "APPEND_ONLY" in dtix_block
    assert "primary_keys" in intpk_block and "pk" in intpk_block
    assert "primary_keys" in strpk_block
    assert "primary_keys" not in dtix_block.split("scd_type:")[0] or "APPEND_ONLY" in dtix_block


def test_qbc_dab_excludes_cdc_anti_patterns() -> None:
    dab = _read(DAB)
    dab_lower = dab.lower()
    forbidden = (
        "gateway",
        "replication slot",
        "publication",
        "staging volume",
        "staging_volume",
    )
    for token in forbidden:
        assert token not in dab_lower, f"QBC DAB must not contain {token!r}"
    assert re.search(r"(?m)^\s*continuous:\s*false\s*$", dab)
    assert not re.search(r"(?m)^\s*continuous:\s*true\s*$", dab)
    assert "quartz_cron_expression" in dab
    assert "connection_name" in dab


def test_sql_keeps_placeholders_and_pgcrypto() -> None:
    sql = _read(SQL)
    assert "${USER_PASSWORD}" in sql
    assert "${USER_USERNAME}" in sql
    assert "gen_random_uuid()" in sql
    assert "pgcrypto" in sql
    assert "uuid()" not in sql.replace("gen_random_uuid()", "")
    # No substituted password-looking literals
    assert not re.search(r"PASSWORD\s+'[^$']", sql)


def test_seed_resources_put_lakeflow_connect_on_buildable() -> None:
    resources = json.loads((SEED / "resources.json").read_text())
    buildable = resources["capabilities"]["buildable"]
    assert "lakebase" in buildable
    assert "lakeflow-connect" in buildable
    global_lfc = (SKILL / "references" / "blocks" / "capabilities" / "lakeflow-connect.md").read_text()
    assert "buildable: false" in global_lfc.split("---", 2)[1]


def test_pattern_and_stage_wiring() -> None:
    pattern = _read(PATTERN)
    assert "suggested_capabilities: [lakebase, lakeflow-connect, synthetic-data-gen]" in pattern
    assert "slug: lakebase-as-qbc-source" in pattern
    skill_md = _read(SKILL / "SKILL.md")
    design = _read(SKILL / "stages" / "01-design-story.md")
    specs = _read(SKILL / "stages" / "02-write-specs.md")
    for blob in (skill_md, design, specs):
        assert "references/lakebase-qbc" in blob
    lakebase_cap = _read(SKILL / "references" / "blocks" / "capabilities" / "lakebase.md")
    assert "OLTP source for QBC" in lakebase_cap or "PostgreSQL source for Lakeflow Connect" in lakebase_cap


def test_claude_inventory_includes_eighth_seed() -> None:
    claude = _read(REPO / "CLAUDE.md")
    assert "Current set (8)" in claude
    assert "lakebase-as-qbc-source" in claude


def test_manifest_id_matches_directory() -> None:
    manifest = json.loads((SEED / "manifest.json").read_text())
    assert manifest["id"] == "lakebase-as-qbc-source"
    assert manifest["industry"] == "Manufacturing"
    edges = _read(SEED / "architecture.md")
    assert "@in-lakeflow-connect" in edges


def test_context_instructions_exist() -> None:
    ctx = _read(CONTEXT)
    assert "do not use an OAuth token" in ctx.lower() or "OAuth" in ctx
    assert "gateway" in ctx.lower()


def test_setup_scripts_exist_qbc_only() -> None:
    scripts = SEED / "scripts"
    setup = _read(scripts / "lakebase_setup_db.sh")
    configure = _read(scripts / "postgres_configure.sh")
    teardown = _read(scripts / "teardown.sh")
    env = _read(scripts / "env.example")
    dab = _read(DAB)
    docs = _read(SEED / "dab_instructions.md")
    for blob in (setup, configure, teardown, env, dab, docs):
        assert "enable_pg_native_login" in setup
        assert "NINE_CHAR_ID" in blob or "nine_char_id" in blob
    assert "CONNECTION_NAME=lakebase-qbc-shared" in env
    assert "QBC_PG_PASSWORD" in env
    assert "${var.whoami}_${var.nine_char_id}" in dab
    assert "lakebase-qbc-shared" in env
    assert not (scripts / "lakebase_grant_app_credential.sh").exists()
    for token in (
        "create-publication",
        "pg_create_logical_replication_slot",
        "DELETE_DB_AFTER_SLEEP",
        "pwgen",
    ):
        assert token not in setup
        assert token not in configure
        assert token not in teardown
    assert "continuous: true" not in dab
    assert "OAuth" in configure and "never" in configure.lower() or "not the DBA OAuth" in configure


def test_isolation_shared_host_unique_source_catalog() -> None:
    docs = _read(SEED / "dab_instructions.md")
    setup = _read(SEED / "scripts" / "lakebase_setup_db.sh")
    dab = _read(DAB)
    assert "qbc_${whoami}_${nid}" in setup or "qbc_" in setup
    assert "source catalog" in docs.lower()
    assert "schema" in docs.lower() and "destination" in docs.lower()
    assert "shared" in docs.lower()
    assert "--id" in docs
    assert "lakebase_uc_connection" in dab
    assert "Not unique per run" in dab or "SHARED" in dab
    assert "databricks_postgres" in docs
    assert "Do not use `databricks_postgres` as the ingest catalog" in docs
    assert "${var.destination_catalog}" in dab
    assert "${var.destination_schema}" in dab
    assert "whoami}_${var.nine_char_id}_qbc" in dab
    knowledge = _read(KNOWLEDGE)
    assert "qbc_<whoami>_<nine_char_id>" in knowledge

