# ADR-0003: Worktree Overlay Graphs and Semantic Merge Reconciliation

- **Status:** Proposed
- **Date:** 2026-11-21

## Context

ARTEX’s dual-graph was designed for probing an external target environment that is mostly read-discovered. In a software engineering and analytics factory (*Gas Town* model), dozens of workers concurrently **mutate** the codebase and SQL/dbt models inside isolated Git worktrees.

If all workers write speculative changes directly into a single global Asset Graph, uncommitted or broken work from Worker A will immediately corrupt the shared truth seen by Worker B.

## Decision

Graph Foundry adopts an **Identity + Base/Overlay State** model for the Asset Graph:
1. **Permanent Asset Identities (`assets`):** Canonical `(id, dedup_key, node_type)` rows are immutable and shared globally. All `asset_edges`, `bead_anchors`, and `exploration_assets` reference `assets.id`, ensuring that deleting or reconciling an overlay never cascades away historical Bead anchors or negative knowledge.
2. **Base Graph (`overlay_id IS NULL` in `asset_states` / `asset_edges`):** Represents the verified state of `main`. Only the Merge Queue reconciler may mutate Base rows.
3. **Worktree Overlays (`overlay_id = <overlay_uuid>` tied to `worktree_id`):** Each active worker receives an isolated overlay tied to its Git worktree. Reads for that worker merge `Base + its own Overlay` via `DISTINCT ON (asset_id)` precedence, with `status = 'DELETED'` acting as a tombstone over Base.
4. **Semantic Merge Reconciliation:** When a branch passes CI/verification gates and reaches the Merge Queue, the reconciler:
   - Checks for **semantic collisions** (e.g., two overlays modifying the same `contract` or `warehouse_table` incompatibly, even if `git merge` has no textual conflict).
   - Evaluates **downstream blast radius** on the Asset Graph and spawns Verification Beads if required.
   - Atomically promotes the overlay into the Base Graph upon merge.

## Alternatives Considered

- **Single shared mutable Asset Graph:** Causes race conditions and speculative pollution across parallel branches.
- **Re-index from scratch on every merge:** Too slow at scale and loses unmerged in-flight contract visibility for the Mayor.

## Consequences

- **Positive:** Safe parallel execution across Git worktrees; catches semantic/contract conflicts before they hit `main`; keeps `main` graph truth strictly consistent with Git `main`.
- **Negative:** Graph queries must be overlay-aware (`WHERE overlay_id IS NULL OR overlay_id = $1` with overlay precedence), adding moderate query complexity.
