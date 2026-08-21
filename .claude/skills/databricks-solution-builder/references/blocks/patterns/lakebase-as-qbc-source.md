---
name: Lakebase as Lakeflow Connect QBC source
slug: lakebase-as-qbc-source
category: pattern
tags: [lakebase, lakeflow-connect, postgresql, qbc, ingestion]
description: Treat Lakebase Postgres as the operational source and land tables into Unity Catalog with Lakeflow Connect query-based connectors (native password role, one cursor, no CDC gateway).
related: [lakebase, lakeflow-connect]
suggested_capabilities: [lakebase, lakeflow-connect, synthetic-data-gen]
---

## When to use

The user (or architecture) names **Lakebase PostgreSQL as the ingest source** and **Lakeflow Connect query-based connectors (QBC)** as the mover — including "Lakebase as PG for QBC", "query-based from Lakebase", or both `lakebase` and `lakeflow-connect` on **buildable**.

**Must-read before story or specs:** `DEMO_SKILL_DIR/references/lakebase-qbc/knowledge.md` and `DEMO_SKILL_DIR/references/lakebase-qbc/context-instructions.md`. Plan assertions: `DEMO_SKILL_DIR/references/lakebase-qbc/evaluation.md`.

Other demos keep their own tables (`orders`, `tickets`, …). The seed names `intpk` / `strpk` / `dtix` are **only** for the gallery template `initial_templates/lakebase-as-qbc-source/`.

## Narrative Arc

1. **Operational source** — Data lives in Lakebase Autoscaling Postgres (OLTP), not in Salesforce or a fake Delta dump labeled as a SaaS source.
2. **Auth boundary** — Direct Lakebase apps may use OAuth tokens; **QBC cannot**. Enable native PostgreSQL password login, create a dedicated password role, store username/password only in a Unity Catalog `POSTGRESQL` connection.
3. **Scheduled query ingest** — QBC queries the source on a job schedule using one monotonically increasing cursor column. No gateway, slot, publication, staging Volume, or `continuous: true`.
4. **Governed landing** — Rows land as Unity Catalog streaming / Delta tables. SCD_TYPE_1 (latest state), SCD_TYPE_2 (history), or APPEND_ONLY (duplicate-key / events).
5. **Lakehouse consumers** — Dashboards, Genie, or downstream SDP read the QBC destinations — not Lakebase as the analytics store.

## Data Shape

| Layer | Role |
|-------|------|
| Lakebase source catalog | Per-run Postgres database (or unique table suffix if sharing a database); cursor indexed (`dt` or `updated_at`) |
| Native-password role | `CONNECT` + schema `USAGE` + table `SELECT` (not the owner OAuth identity) |
| UC POSTGRESQL connection | Host/port/database + role credentials; TLS required |
| QBC pipeline | `ingestion_definition` + `query_based_connector_config.cursor_columns` (one item) |
| Destination schema | Collision-free table names for simple single-schema replication |

## Hard rules

- Never put an OAuth token in the QBC UC connection.
- Never generate CDC infrastructure for a QBC plan.
- Exactly one cursor column; fail preflight if missing.
- Duplicate/null merge keys → `APPEND_ONLY` or a unique non-null key — never silent SCD merge.
- A registered Lakebase UC catalog is read-only query access; it does **not** replace the QBC connection.

## Suggested Databricks Components

- **Lakebase** — Autoscaling project, branch, endpoint, database; native password login enabled.
- **Lakeflow Connect QBC** — PostgreSQL foreign-connection ingestion, triggered/scheduled.
- **Synthetic data (optional)** — Seed rows in Lakebase with strictly increasing cursor values.
- **Unity Catalog** — Connection, destination catalog/schema, `USE CONNECTION` for the pipeline principal.
