# ADR-0006: Cross-Domain Software Engineering & Data Analytics Lineage

- **Status:** Proposed
- **Date:** 2026-11-21

## Context

In most organizations, Software Engineering agents and Data Analytics agents operate in separate silos:
- SWE agents modify API payloads, database schemas, or event emitters without knowing which warehouse tables, dbt models, or executive KPIs depend on them.
- Analytics agents discover upstream data bugs (e.g., duplicate events, null bursts, timezone drift) but have no structured way to hand off reproducible evidence to SWE agents.

## Decision

Graph Foundry models **Software Engineering and Data Analytics in one unified Asset Graph** with explicit cross-domain edges:
- `CONTAINS` (`service` $\rightarrow$ `module`; `db_table` | `warehouse_table` $\rightarrow$ `column_profile`)
- `EMITS_EVENT` (`module` $\rightarrow$ `contract`)
- `WRITES_TABLE` (`module` $\rightarrow$ `db_table`)
- `FEEDS_INTO` (`db_table` | `contract` $\rightarrow$ `warehouse_table`)
- `TRANSFORMS_TO` (`warehouse_table` | `pipeline_model` $\rightarrow$ `pipeline_model` | `warehouse_table`)
- `DEFINES_METRIC` (`pipeline_model` | `warehouse_table` $\rightarrow$ `metric`)

This enables two automated cross-domain factory workflows:
1. **SWE $\rightarrow$ Analytics Blast-Radius Gate:** Modifying a `contract` or `db_table` in a worktree triggers a blast-radius traversal that auto-spawns Analytics `VERIFICATION` Beads for impacted downstream models/metrics before merge.
2. **Analytics $\rightarrow$ SWE Evidence Handoff:** An Analytics worker logging a `DATA_ANOMALY` Exploration can anchor a `BUGFIX` Bead directly to the upstream `module` or `contract` with SQL reproduction evidence attached.

## Alternatives Considered

- **Separate SWE and Analytics swarms with webhook notifications:** Loses unified lineage traversal and forces humans to translate between data anomalies and code owners.

## Consequences

- **Positive:** Prevents silent analytics breakage from application deploys; dramatically shortens root-cause-to-fix loops for data quality bugs.
- **Negative:** Requires Phase 2 indexers for both code/contracts and SQL/dbt lineage to keep cross-domain edges accurate.
