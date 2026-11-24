# Unified Domain Model (SWE + Data Analytics)

Graph Foundry models Software Engineering and Data Analytics in a single connected **Dual-Graph** so code changes and data/metric impacts can be reasoned about uniformly.

---

## 1. Asset Graph (*What Exists*)

### Node Types

| Category | `node_type` | Examples | Key Metadata (`properties` JSONB) |
| :--- | :--- | :--- | :--- |
| **SWE** | `service` | `checkout-api`, `auth-worker` | `repo_path`, `language`, `owner` |
| **SWE** | `module` | `src/billing/stripe.py` | `file_path`, `exports`, `commit_sha` |
| **SWE** | `contract` | `POST /v1/orders`, `OrderCreatedEvent` | `schema_hash`, `version`, `format` |
| **SWE** | `db_table` | `postgres.app.orders` | `columns`, `primary_key`, `migrations` |
| **Data** | `warehouse_table` | `analytics.fct_orders` | `engine`, `partition_key`, `freshness_sla` |
| **Data** | `column_profile` | `analytics.fct_orders.user_id` | `null_rate`, `distinct_count`, `sample_quirks`, `profiled_at` |
| **Data** | `pipeline_model` | `dbt.models.marts.fct_orders` | `materialization`, `sql_path`, `tests` |
| **Data** | `metric` | `net_revenue_daily`, `checkout_conversion` | `definition_sql`, `grain`, `owner` |

Every Asset is split into two tables so worktree overlay cleanup never invalidates historical anchors or negative knowledge:
1. **Asset Identity (`assets`):** Permanent canonical record (`id` UUID, `dedup_key` UNIQUE, `node_type`).
2. **Asset State (`asset_states`):** Overlay-scoped state (`asset_id`, `overlay_id`, `name`, `status`, `updated_by_source`, `properties`), with uniqueness enforced via PostgreSQL 15+ `UNIQUE NULLS NOT DISTINCT (asset_id, overlay_id)` (`overlay_id IS NULL` for `main` base truth; `<overlay_uuid>` for speculative branch mutations).
   - **Ownership boundary:** Structural nodes and edges (`updated_by_source = 'INDEXER'`) are written exclusively by deterministic code/SQL indexers; LLM workers only write empirical observations (`updated_by_source = 'EMPIRICAL_PROFILER'`, such as `column_profile` stats or runtime quirks).
   - **Tombstones:** Setting `status = 'DELETED'` in an overlay masks the base node during merged reads.

### Edge Types

All dataflow and dependency edges reference permanent `assets.id` endpoints (`source_asset_id <> target_asset_id`) and point **upstream $\rightarrow$ downstream** (or container $\rightarrow$ member) so cycle-safe recursive blast-radius queries (`WITH RECURSIVE ... CYCLE`) can traverse outgoing edges uniformly:

| `edge_type` | From $\rightarrow$ To | Meaning |
| :--- | :--- | :--- |
| `CONTAINS` | `service` $\rightarrow$ `module`; `db_table` / `warehouse_table` $\rightarrow$ `column_profile` | Structural or schema column ownership |
| `CALLS` | `module` $\rightarrow$ `contract` / `module` | Runtime or static call dependency (may contain cycles) |
| `EMITS_EVENT` | `module` $\rightarrow$ `contract` | Telemetry / event emission |
| `WRITES_TABLE` | `module` $\rightarrow$ `db_table` | Application persistence |
| `FEEDS_INTO` | `db_table` / `contract` $\rightarrow$ `warehouse_table` | CDC, ETL, or event ingestion lineage |
| `TRANSFORMS_TO` | `warehouse_table` / `pipeline_model` $\rightarrow$ `pipeline_model` / `warehouse_table` | SQL / dbt / Spark transformation lineage |
| `DEFINES_METRIC` | `pipeline_model` / `warehouse_table` $\rightarrow$ `metric` | Business metric dependency |

---

## 2. Exploration Graph (*What Has Been Tried & Proven*)

### Anchored Beads (`beads`)
A **Bead** is the atomic unit of work, supporting **coarse-to-fine anchoring** (`0+` Asset Graph nodes via `bead_anchors`: `1+` concrete nodes for implementation/verification Beads, or `0`/coarse-root anchors for open-ended `INVESTIGATION` and greenfield `FEATURE` Beads).

- `id` (UUID)
- `title`, `description`
- `domain` (`SWE`, `ANALYTICS`, `CROSS_DOMAIN`)
- `kind` (`FEATURE`, `BUGFIX`, `INVESTIGATION`, `VERIFICATION`, `REFACTOR`)
- `status` (`OPEN`, `BLOCKED`, `IN_PROGRESS`, `IN_REVIEW`, `DONE`, `FAILED`)
- `anchored_asset_ids` (list of Asset node IDs via `bead_anchors`)
- `preconditions` (JSONB array of typed predicates; see below)
- `assigned_worker_id`, `overlay_id` (FK $\rightarrow$ `overlays.id`, mapping to the worker's `worktree_id`)
- `lease_expires_at`, `heartbeat_at` (required non-null whenever `status = 'IN_PROGRESS'`, enabling crash recovery and Mayor reaper re-queueing)
- `parent_bead_id` (optional hierarchy for Mayor decomposition)

#### Precondition Predicate Schema
`preconditions` uses a closed set of typed JSON predicates evaluated by the Mayor:
- `{"type": "bead_done", "bead_id": "<uuid>"}` — target Bead has `status = 'DONE'`
- `{"type": "asset_status", "dedup_key": "<key>", "status": "ACTIVE"}` — base Asset exists with matching status
- `{"type": "exploration_verified", "dedup_key": "<key>", "exploration_type": "VERIFICATION_GATE"}` — an active (non-superseded) `VERIFIED` Exploration exists on that Asset

### Exploration Records (`explorations`)
Every hypothesis, test, query, or implementation attempt writes an Exploration node linked to a Bead and 1+ Asset nodes.

- `id` (UUID)
- `bead_id` (FK $\rightarrow$ `beads`)
- `worker_id`
- `exploration_type` (`HYPOTHESIS`, `QUERY_RESULT`, `IMPLEMENTATION_ATTEMPT`, `DATA_ANOMALY`, `VERIFICATION_GATE`)
- `outcome` (`VERIFIED`, `DISPROVEN`, `FAILED`, `INCONCLUSIVE`, `INTERRUPTED`)
- `summary` (concise, high-signal takeaway for peer agents)
- `evidence` (JSONB: SQL query + row counts, test output, stack trace, benchmark delta)
- `base_commit_sha` (commit SHA or data snapshot timestamp at observation time)
- `superseded_by_id` (nullable FK $\rightarrow$ `explorations.id` when a newer finding invalidates this record)
- `trace_id` (nullable FK $\rightarrow$ `worker_traces.id` for `search_peer_traces` full-text interrogation)
- `created_at`

---

## 3. Negative Knowledge, Epistemic Trust & Staleness Rule

> **Invariant 1 (No Silent Deletion):** A failed Bead or disproven hypothesis MUST NOT be deleted or overwritten. Recording `outcome = DISPROVEN | FAILED | INTERRUPTED` with a concise `summary` is how the swarm avoids repeating dead ends across restarts and parallel workers.
>
> **Invariant 2 (Preventing Well-Poisoning):** Workers and context-slicing formatters MUST separate execution failures from empirical falsifications:
> - `exploration_type = 'IMPLEMENTATION_ATTEMPT'` + `outcome = 'FAILED'` means *a specific worker attempt failed checks* (inspect `trace_id` to avoid its mistake, do not assume the approach is impossible).
> - `outcome = 'DISPROVEN'` is reserved for verified falsifications and is enforced at the database level to carry a non-empty `evidence` payload (SQL query output, minimal repro failure, or verification gate log).
>
> **Invariant 3 (Superseding Stale Findings):** When code or data changes later invalidate an old finding, set `superseded_by_id` so `query_neighborhood` prioritizes active knowledge and marks older records as superseded.
