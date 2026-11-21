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

Every Asset node MUST include:
- `id` (UUID)
- `dedup_key` (canonical string, e.g. `warehouse_table:analytics.fct_orders` or `module:src/billing/stripe.py`)
- `overlay_id` (`NULL` for `main` base truth; `<worktree_id>` for speculative branch mutations)
- `status` (`ACTIVE`, `DEPRECATED`, `DELETED`)

### Edge Types

| `edge_type` | From $\rightarrow$ To | Meaning |
| :--- | :--- | :--- |
| `CONTAINS` | `service` $\rightarrow$ `module` | Structural ownership |
| `CALLS` | `module` $\rightarrow$ `contract` / `module` | Runtime or static call dependency |
| `EMITS_EVENT` | `module` $\rightarrow$ `contract` | Telemetry / event emission |
| `WRITES_TABLE` | `module` $\rightarrow$ `db_table` | Application persistence |
| `INGESTS_FROM` | `warehouse_table` $\rightarrow$ `db_table` / `contract` | CDC, ETL, or event ingestion lineage |
| `TRANSFORMS_TO` | `warehouse_table` / `pipeline_model` $\rightarrow$ `warehouse_table` | SQL / dbt / Spark transformation lineage |
| `DEFINES_METRIC` | `pipeline_model` / `warehouse_table` $\rightarrow$ `metric` | Business metric dependency |

---

## 2. Exploration Graph (*What Has Been Tried & Proven*)

### Anchored Beads (`beads`)
A **Bead** is the atomic unit of work, anchored to 1+ Asset Graph nodes.

- `id` (UUID)
- `title`, `description`
- `domain` (`SWE`, `ANALYTICS`, `CROSS_DOMAIN`)
- `kind` (`FEATURE`, `BUGFIX`, `INVESTIGATION`, `VERIFICATION`, `REFACTOR`)
- `status` (`OPEN`, `BLOCKED`, `IN_PROGRESS`, `IN_REVIEW`, `DONE`, `FAILED`)
- `anchored_asset_ids` (list of Asset node IDs)
- `preconditions` (declarative predicates over Asset/Exploration state)
- `assigned_worker_id`, `worktree_id`
- `parent_bead_id` (optional hierarchy for Mayor decomposition)

### Exploration Records (`explorations`)
Every hypothesis, test, query, or implementation attempt writes an Exploration node linked to a Bead and 1+ Asset nodes.

- `id` (UUID)
- `bead_id` (FK $\rightarrow$ `beads`)
- `worker_id`
- `exploration_type` (`HYPOTHESIS`, `QUERY_RESULT`, `IMPLEMENTATION_ATTEMPT`, `DATA_ANOMALY`, `VERIFICATION_GATE`)
- `outcome` (`VERIFIED`, `DISPROVEN`, `FAILED`, `INCONCLUSIVE`)
- `summary` (concise, high-signal takeaway for peer agents)
- `evidence` (JSONB: SQL query + row counts, test output, stack trace, benchmark delta)
- `trace_ref` (pointer to full worker execution log for `get_worker_trace` interrogation)
- `created_at`

---

## 3. Negative Knowledge Rule

> **Invariant:** A failed Bead or disproven hypothesis MUST NOT be deleted or overwritten. Recording `outcome = DISPROVEN | FAILED` with a concise `summary` and `evidence` is how the swarm avoids repeating dead ends across restarts and parallel workers.
