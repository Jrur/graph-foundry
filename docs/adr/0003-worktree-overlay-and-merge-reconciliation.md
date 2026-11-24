# ADR-0003: Worktree Overlays, Warehouse Schema Isolation, and Merge Reconciliation

- **Status:** Accepted
- **Date:** 2026-11-24

## Context

ARTEX’s dual-graph was designed for probing an external target environment that is mostly read-discovered. In a software engineering and analytics factory (*Gas Town* model), dozens of workers concurrently **mutate** both application code and SQL/dbt data pipelines.

Two isolation hazards arise immediately:
1. **Graph Pollution:** If workers write speculative changes directly into a single global Asset Graph, uncommitted or broken work from Worker A corrupts the shared truth seen by Worker B.
2. **Warehouse Collision:** Git worktrees isolate `.sql` and `.py` files on disk, *not* tables in a shared dev warehouse. Two Analytics workers running `dbt run` against a shared dev schema will overwrite each other's tables.

## Decision

Graph Foundry adopts an **Identity + Deterministic Worktree Overlay + Isolated Warehouse Schema** model:
1. **Permanent Asset Identities (`assets`):** Canonical `(id, dedup_key, node_type)` rows are immutable and shared globally. All `asset_edges`, `bead_anchors`, and `exploration_assets` reference `assets.id`, ensuring that deleting or reconciling an overlay never cascades away historical Bead anchors or negative knowledge.
2. **Base Graph (`overlay_id IS NULL` in `asset_states` / `asset_edges`):** Represents the verified state of `main`. Only the Merge Queue reconciler (and empirical data profilers for non-structural profiles) may update Base rows.
3. **Deterministic Worktree Overlays (`overlay_id = <overlay_uuid>`):** Each active worker receives an isolated overlay tied to its Git `worktree_id`. Structural deltas in the overlay are computed **deterministically by indexers diffing the Git worktree** (see ADR-0007), never hand-authored by LLM agents. Reads for that worker merge `Base + its own Overlay` via `DISTINCT ON (asset_id)` precedence, with `status = 'DELETED'` acting as a tombstone over Base.
4. **Isolated Analytics Sandbox (`overlays.warehouse_schema`):** Every Analytics/dbt overlay provisions an isolated target schema or zero-copy warehouse clone (e.g., `foundry_<worktree_id>`) so pipeline executions are just as isolated in the warehouse as code edits are in Git worktrees.
5. **Semantic Merge Reconciliation:** When a branch passes CI/verification gates and reaches the Merge Queue, the Deterministic Supervisor reconciler:
   - Re-indexes the worktree diff to guarantee the overlay matches Git HEAD of the branch.
   - Checks for **semantic collisions** (e.g., two overlays modifying the same `contract` or `warehouse_table` incompatibly, even if `git merge` has no textual conflict).
   - Evaluates **downstream blast radius** on the Asset Graph and auto-spawns `VERIFICATION` Beads if required.
   - Atomically promotes the overlay into the Base Graph and drops the ephemeral `warehouse_schema` upon merge.

## Alternatives Considered

- **Single shared mutable Asset Graph:** Causes race conditions and speculative pollution across parallel branches.
- **Re-index from scratch on every merge:** Too slow at scale and loses unmerged in-flight contract visibility for the Mayor.

## Consequences

- **Positive:** Safe parallel execution across Git worktrees; catches semantic/contract conflicts before they hit `main`; keeps `main` graph truth strictly consistent with Git `main`.
- **Negative:** Graph queries must be overlay-aware (`WHERE overlay_id IS NULL OR overlay_id = $1` with overlay precedence), adding moderate query complexity.
