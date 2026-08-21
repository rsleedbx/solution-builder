```json
[
  {
    "name": "Lakebase as Lakeflow Connect QBC source",
    "story": "Lakebase Autoscaling Postgres holds three SCD-shaped operational tables. A dedicated native-password role is stored only in a Unity Catalog PostgreSQL connection. Lakeflow Connect query-based connectors (QBC) query those tables on a job schedule using cursor column dt and land collision-free streaming tables in Unity Catalog. No CDC gateway, slot, publication, or staging Volume.",
    "columns": ["sources", "pipeline", "compute", "work", "entry"],
    "nodes": [
      { "id": "src-lakebase", "type": "source", "col": "sources", "row": 1, "label": "Lakebase Postgres", "icon": "lakebase", "desc": "Autoscaling OLTP — intpk / strpk / dtix with cursor dt" },

      { "id": "lakeflow-genie-block", "type": "lakeflow-genie-block", "col": "pipeline", "desc": "Scheduled QBC: native-password UC POSTGRESQL connection, one cursor column, SCD1 / SCD2 / APPEND_ONLY. Not CDC." },

      { "id": "sql-lakehouse", "type": "sql-lakehouse", "col": "compute", "row": 1, "desc": "Unity Catalog streaming / Delta tables — destination catalog and schema supplied at deploy time." },

      { "id": "db-platform", "type": "db-platform", "pin": { "at": "top-left", "to": "platform-box" } },
      { "id": "governance-block", "type": "governance-block", "pin": { "at": "top-right", "to": "platform-box" }, "desc": "UC connection credentials stay out of Git; pipeline principal needs USE CONNECTION." },

      { "id": "platform-box", "type": "box", "z": -1, "pad": 40,
        "wraps": ["src-lakebase", "lakeflow-genie-block", "sql-lakehouse"] }
    ],
    "edges": [
      { "id": "e1", "from": "src-lakebase", "to": "lakeflow-genie-block@in-lakeflow-connect", "flow": true },
      { "id": "e2", "from": "lakeflow-genie-block", "to": "sql-lakehouse", "flow": true }
    ]
  }
]
```
