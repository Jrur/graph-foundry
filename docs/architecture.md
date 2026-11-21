# System Architecture

Graph Foundry is organized into four architectural layers: **Shared State Memory (Dual-Graph)**, **Orchestration (Mayor & Workers)**, **Execution Isolation (Git Worktrees + Overlays)**, and **Verification & Merge Reconciliation**.

---

## High-Level Topology

```
                   +-----------------------------------+
                   |        Human / Operator           |
                   +-----------------+-----------------+
                                     | High-level directives
                                     v
                   +-----------------------------------+
                   |         Mayor (Planner)           |
                   |  - Decomposes goals into Beads    |
                   |  - Evaluates graph preconditions  |
                   |  - Dispatches & monitors Workers  |
                   +--------+-----------------+--------+
                            |                 |
         +------------------+                 +------------------+
         | Claims Bead                        | Claims Bead      |
         v                                    v                  |
+-----------------+                  +-----------------+         |
|   SWE Worker    |                  |Analytics Worker |         |
| (Git Worktree A)|                  | (Git Worktree B)|         |
+--------+--------+                  +--------+--------+         |
         |                                    |                  |
         | Scoped read/write via MCP/CLI      |                  |
         v                                    v                  |
+----------------------------------------------------------------+
|                Dual-Graph Shared State Store                   |
|                                                                |
|  +---------------------------+  +---------------------------+  |
|  |       Asset Graph         |  |     Exploration Graph     |  |
|  |  - Code modules & APIs    |  |  - Anchored Beads         |  |
|  |  - DB tables & lineage    |  |  - Hypotheses & outcomes  |  |
|  |  - Empirical data profiles|  |  - Negative knowledge     |  |
|  |  - Base + Worktree Overlay|  |  - Worker trace index     |  |
|  +---------------------------+  +---------------------------+  |
+----------------------------------------------------------------+
                                     |
                                     v
                   +-----------------------------------+
                   |   Verification & Merge Queue      |
                   |  - CI / Test / dbt / DQ gates     |
                   |  - Blast-radius check on Graph    |
                   |  - Semantic overlay reconciliation|
                   +-----------------------------------+
```

---

## Core Control Loops

### 1. The Discovery & Profiling Loop (Populating the Asset Graph)
- Static indexers (AST/LSP parsers, SQL/dbt manifest parsers, OpenAPI/Protobuf extractors) seed the **Asset Graph** with structural nodes and edges from `main`.
- **Analytics Workers** enrich table and column nodes with **empirical data profiles** (null rates, cardinality, partition freshness, known anomalies) as a side effect of their investigations.
- Every node carries a deterministic `dedup_key` so multiple workers observing the same artifact converge on a single canonical node.

### 2. The Precondition-Gated Dispatch Loop (Mayor)
- The Mayor does not maintain a flat checklist. It creates **Beads** anchored to one or more Asset Graph nodes, each with explicit `preconditions` (e.g., *"upstream schema node `events.checkout_v2` must have status `VERIFIED`"*).
- On each tick, the Mayor queries the graph for Beads whose preconditions are satisfied and whose target nodes are not locked by conflicting exclusive mutations, then dispatches them to specialized Workers.
- **Lease & Crash Reaper:** Each claimed Bead holds a `lease_expires_at` refreshed by worker heartbeats. If a worker crashes or times out, the Mayor re-queues the Bead to `OPEN` and logs an `INTERRUPTED` Exploration record so the next worker knows what happened.

### 3. The Stigmergic Worker Loop (SWE & Analytics)
1. **Claim:** Worker claims a ready Bead.
2. **Orient (Scoped Slice):** Worker receives a **1–2 hop subgraph slice** around the Bead's anchored nodes, including prior Exploration nodes (especially failed attempts and peer traces).
3. **Execute in Isolation:** Worker operates in its own Git worktree (and read-only/sandboxed warehouse view for Analytics). Any proposed Asset Graph changes are written to a **worktree-scoped overlay**, never directly to `main` truth.
4. **Log Exploration:** Whether the attempt succeeds or fails, the Worker writes an **Exploration** record (hypothesis, commands/queries run, outcome, trace reference) anchored to the target Asset nodes.

### 4. The Blast-Radius & Merge Reconciliation Loop
- When a Worker marks an implementation Bead ready for merge:
  1. The **Blast-Radius Evaluator** traverses downstream edges in the Asset Graph (e.g., API contract $\rightarrow$ event emitter $\rightarrow$ warehouse table $\rightarrow$ dbt model $\rightarrow$ KPI metric).
  2. If downstream Analytics or SWE nodes are impacted, the Mayor automatically spawns **Verification Beads** before allowing the merge to finalize.
  3. Once all gates pass, the Merge Queue merges the Git branch and **reconciles the worktree's Asset Graph overlay** into the base graph atomically.
