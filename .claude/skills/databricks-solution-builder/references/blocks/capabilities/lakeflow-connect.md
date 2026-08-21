---
name: Lakeflow Connect
category: lakeflow
disabled: false
buildable: false
---

# Lakeflow Connect

Fully managed **connectors + pipelines** from SaaS apps, DBs and files into governed lakehouse tables.

## Pain

New source = new bespoke pipeline, custom scripts, separate tool, manual monitoring. Engineering time vanishes into plumbing. Business users wait weeks for "just get me Salesforce into the warehouse."

## Key Features

- **200+ connectors** — Salesforce, Workday, SAP, ServiceNow, databases, files
- **Incremental sync** — CDC, change tracking, efficient updates
- **Schema inference** — auto-detect and evolve schemas
- **Error recovery** — automatic retries, dead-letter handling

## Position

Any "can you pull from Salesforce / Workday / SQL Server / GA4 / ServiceNow?" moment. Great Day 0 opener: click-to-ingest -> data in UC -> pipeline auto-runs.

## Demo Tips

- **Typically the first step** — easy data ingestion before any transformation
- Day 0 narrative: click-to-ingest -> data in UC -> pipeline auto-runs
- Mention sources relevant to customer's industry (Salesforce for sales, Workday for HR, ServiceNow for IT)
- In demo story, Lakeflow Connect brings raw data that later reveals the anomaly
- **Implementation note**: For typical SaaS talking-track demos, generate synthetic data that "looks like" it came from these sources — don't connect to live Salesforce/Workday. **Exception — Lakebase as PostgreSQL QBC source:** when the user asks for Lakebase as the QBC source (pattern `lakebase-as-qbc-source`), **do connect**: native PostgreSQL password role in a UC `POSTGRESQL` connection, one cursor column, no gateway. OAuth tokens used as Lakebase app passwords are **not** valid for QBC. Read `DEMO_SKILL_DIR/references/lakebase-qbc/` before writing `01-lakeflow.md`.

## How It Works

- **Pick source, configure credentials**: Select Salesforce/Workday/SQL Server/etc, enter connection details, choose what to sync
- **Data lands in UC tables**: Creates managed Delta tables in Unity Catalog — governed, queryable immediately
- **Incremental by default**: First run pulls everything, subsequent runs pull only changes (CDC for DBs, cursor for SaaS)
- **Runs on serverless**: No clusters to manage — schedules create Lakeflow Jobs automatically
- **Self-healing**: Retries on failure, remembers position if credentials expire

## Available Sources

**SaaS (GA):** Salesforce, Workday, SQL Server
**SaaS (Preview):** ServiceNow, SharePoint, Google Analytics, NetSuite, Dynamics 365, Google Ads

**Databases:** MySQL, PostgreSQL, SQL Server (CDC via gateway, or **query-based** with a cursor and no gateway). **Lakebase Autoscaling** is PostgreSQL-compatible: use QBC + native password, not Lakebase OAuth, and not CDC slots/publications unless the user explicitly switches to CDC.

**Standard Connectors:** Cloud object storage (S3, ADLS, GCS), message buses (Kafka, Kinesis, Pub/Sub, EventHub, Pulsar)

## URL

https://www.databricks.com/product/data-engineering/lakeflow-connect
