# Lakebase as Lakeflow Connect QBC — skill knowledge

Canonical product facts for **any** Solution Builder demo that uses Lakebase PostgreSQL as the source and Lakeflow Connect query-based connectors as the mover.

| File | Role |
|------|------|
| `knowledge.md` | Facts, YAML shape, variables, anti-patterns |
| `context-instructions.md` | Builder decision rules |
| `evaluation.md` | Retrieval questions and plan assertions |

Stage 0/1/2 **must** read these when Lakebase is the ingest source and QBC is the mover. Pattern summary: `references/blocks/patterns/lakebase-as-qbc-source.md`.

The gallery seed `initial_templates/lakebase-as-qbc-source/` is one forkable example (`intpk`/`strpk`/`dtix`). Other demos reuse this contract with their own schemas.
