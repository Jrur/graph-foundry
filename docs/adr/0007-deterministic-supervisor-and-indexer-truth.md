# ADR-0007: Deterministic Supervisor Control Plane and Indexer-Owned Topology

- **Status:** Accepted
- **Date:** 2026-11-24

## Context

Early multi-agent factory designs suffer from two failure modes when LLM agents are placed in mechanical bookkeeping loops:
1. **The LLM-as-Bookkeeper Trap:** Asking worker agents to manually update structural Asset Graph nodes and edges (`propose_asset_delta`) as they edit code or SQL produces drifted, incomplete, or hallucinated overlays whenever an agent forgets a file or misstates an edge.
2. **The LLM Mayor Bottleneck:** Routing mechanical scheduling—evaluating precondition JSON, reaping expired worker leases, computing blast radius, spawning `VERIFICATION` Beads, and running merge-queue checks—through an LLM planner saturates its context window and throttles parallel throughput.

## Decision

Graph Foundry enforces a strict boundary between **deterministic infrastructure** and **LLM reasoning**:

1. **Indexer-Owned Structural Topology:**
   - Structural Asset Graph state (modules, API/event contracts, database tables, SQL/dbt lineage edges) MUST be computed deterministically by static indexers parsing `main` and diffing active Git worktrees (`sync_worktree_overlay`).
   - LLM workers do **not** hand-author structural topology deltas. Workers may only write **empirical observations** (`record_empirical_profile`) that static parsers cannot extract (e.g., warehouse null rates, cardinality skew, runtime quirks).
2. **Deterministic Supervisor Daemon vs. LLM Mayor:**
   - A **Deterministic Supervisor Daemon** (standard Go/Python service) owns all mechanical loops: precondition predicate evaluation (`BLOCKED` $\rightarrow$ `OPEN`), lease expiration reaping, worktree/schema provisioning, blast-radius traversal, automatic `VERIFICATION` Bead creation, and semantic merge-queue reconciliation.
   - The **LLM Mayor** is invoked *only* for cognitive planning tasks: decomposing ambiguous human goals into initial Bead DAGs, triaging root-cause investigations, and adjudicating semantic merge conflicts escalated by the Supervisor.

## Alternatives Considered

- **Agent-authored `propose_asset_delta` tools:** Flexible on paper, but guarantees graph-to-Git drift in practice.
- **Continuous LLM Mayor polling loop:** Simple to prototype for 2–3 workers, but collapses under token cost, latency, and context rot at 15+ concurrent workers.

## Consequences

- **Positive:** Structural overlays are 100% faithful to Git worktree state; scheduling and merge-queue latency drop from seconds (LLM turn) to milliseconds (PostgreSQL query); LLM tokens are spent purely on reasoning, coding, and data investigation.
- **Negative:** Requires building deterministic AST/contract/dbt indexers before full semantic overlay conflict detection comes online.
