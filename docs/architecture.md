# System Architecture

Graph Foundry is organized into five architectural layers: **Shared State Memory (Dual-Graph)**, **Cognitive Planning (LLM Mayor)**, **Mechanical Control Plane (Deterministic Supervisor & Indexers)**, **Execution Isolation (Git Worktrees + Warehouse Schemas)**, and **Verification & Merge Reconciliation**.

---

## High-Level Topology

```
                   +-----------------------------------------+
                   |            Human / Operator             |
                   +--------------------+--------------------+
                                        | Ambiguous goals & directives
                                        v
                   +-----------------------------------------+
                   |          LLM Mayor (Cognitive)          |
                   |  - Decomposes goals into Bead DAGs      |
                   |  - Triages root-cause investigations    |
                   |  - Resolves escalated semantic conflicts|
                   +--------------------+--------------------+
                                        | Creates Beads / Resolves escalations
                                        v
+------------------------------------------------------------------------+
|               Deterministic Supervisor Daemon (Control Plane)          |
|  - Evaluates precondition JSON (BLOCKED -> OPEN) & reaps expired leases|
|  - Runs static AST/SQL/dbt indexers on main & active Git worktrees     |
|  - Provisions Git worktrees + isolated Analytics warehouse schemas     |
|  - Computes blast radius, spawns VERIFICATION Beads, runs Merge Queue  |
+------------------+----------------------------------+------------------+
                   | Dispatches OPEN Beads            | Dispatches OPEN Beads
                   v                                  v
     +---------------------------+      +---------------------------+
     |        SWE Worker         |      |     Analytics Worker      |
     |     (Git Worktree A)      |      |  (Git Worktree B +        |
     |                           |      |   Schema foundry_wt_b)    |
     +-------------+-------------+      +-------------+-------------+
                   | Scoped MCP/CLI                   | Scoped MCP/CLI
                   v                                  v
+------------------------------------------------------------------------+
|               Dual-Graph Shared State Store (PostgreSQL)               |
|                                                                        |
|  +-------------------------------+  +-------------------------------+  |
|  |          Asset Graph          |  |       Exploration Graph       |  |
|  |  - Permanent Asset Identities |  |  - Coarse-to-fine Beads       |  |
|  |  - Indexer-owned Base/Overlay |  |  - Empirical & Attempt logs   |  |
|  |  - Empirical column profiles  |  |  - Evidence-gated DISPROVEN   |  |
|  |  - Cycle-safe lineage edges   |  |  - FTS worker trace index     |  |
|  +-------------------------------+  +-------------------------------+  |
+------------------------------------------------------------------------+
```

---

## Core Control Loops

### 1. Deterministic Topology Indexing vs. Empirical Profiling
- **Structural Topology (Indexer-Owned):** Static indexers (AST/LSP parsers, SQL/dbt manifest parsers, OpenAPI/Protobuf extractors) seed and update structural nodes and edges from `main` and active Git worktree diffs. LLM workers *never* hand-edit structural topology, eliminating graph-to-Git drift.
- **Empirical Metadata (Worker-Owned):** Analytics and SWE workers enrich existing assets via `record_empirical_profile` with facts static parsers cannot see (null rates, cardinality skew, partition freshness, undocumented runtime quirks).

### 2. Cognitive Planning vs. Precondition-Gated Dispatch
- **LLM Mayor:** Invoked only when cognitive reasoning is required—turning a human request into an initial Bead DAG (using coarse or 0-anchor `INVESTIGATION` Beads when targets are not yet known) or resolving semantic merge escalations.
- **Deterministic Supervisor:** Continuously evaluates typed precondition predicates in PostgreSQL (`BLOCKED` $\rightarrow$ `OPEN`) and dispatches ready Beads without burning LLM tokens.
- **Lease & Crash Reaper:** Each `IN_PROGRESS` Bead holds a `lease_expires_at` refreshed by worker heartbeats. If a worker crashes or times out, the Supervisor re-queues the Bead to `OPEN` and logs an `INTERRUPTED` Exploration record.

### 3. The Stigmergic Worker Loop (SWE & Analytics)
1. **Claim:** Worker atomically claims an `OPEN` Bead (`FOR UPDATE SKIP LOCKED`).
2. **Orient (Scoped Slice):** Worker receives a token-budgeted **1–2 hop subgraph slice** around the Bead's anchored nodes, distinguishing failed `IMPLEMENTATION_ATTEMPT` warnings from evidence-backed `DISPROVEN` hypotheses.
3. **Execute in Dual Isolation:**
   - **Code/SQL files:** Isolated in a dedicated Git worktree. Calling `sync_worktree_overlay` runs the deterministic indexer on changed files to refresh the worker's `asset_states` / `asset_edges` overlay.
   - **Data Warehouse:** Analytics/dbt runs target an ephemeral per-overlay schema or zero-copy clone (`overlays.warehouse_schema`, e.g., `foundry_<worktree_id>`) so concurrent pipeline runs never clobber shared dev tables.
4. **Refine & Log Exploration:** Triage workers attach discovered target anchors via `attach_bead_anchors`; all workers log an **Exploration** record on completion or failure.

### 4. Blast-Radius & Semantic Merge Reconciliation
When a worker marks a Bead `IN_REVIEW` for the Merge Queue, the Deterministic Supervisor:
1. Re-indexes the Git worktree diff so the overlay strictly reflects branch `HEAD`.
2. Checks for **semantic collisions** across concurrent overlays (e.g., incompatible changes to a shared `contract` or `warehouse_table`) and escalates to the LLM Mayor only if a conflict exists.
3. Traverses downstream lineage (`WITH RECURSIVE ... CYCLE`) to compute **blast radius**, automatically spawning blocking Analytics or SWE `VERIFICATION` Beads when upstream contracts or schemas change.
4. Once all verification gates pass, merges the Git branch, atomically promotes the overlay into Base (`overlay_id IS NULL`), and drops the ephemeral `warehouse_schema`.
