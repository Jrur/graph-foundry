# ADR-0005: Scoped Agent Tool Surface and Subgraph Context Slicing

- **Status:** Accepted
- **Date:** 2026-11-24

## Context

If agents are given raw SQL access to the Dual-Graph, dumped the entire graph into their prompt, or asked to manually maintain structural graph edges, three failure modes occur:
1. **Context bloat:** Large codebases and warehouses produce thousands of Asset and Exploration nodes, overwhelming worker context windows.
2. **Inconsistent writes:** Agents invent ad-hoc node types or bypass `dedup_key` conventions.
3. **Graph-to-Git drift:** Agents editing files forget to mirror structural changes in the graph.

## Decision

Agents interact with Graph Foundry exclusively through a **narrow, role-scoped tool surface** (exposed as both CLI commands and an MCP server), while structural graph deltas are computed deterministically from Git worktrees (ADR-0007):

### Worker Tools
- `query_neighborhood(asset_id | bead_id, hops=2, max_tokens=4000)`: Returns a compact, token-budgeted subgraph slice (adjacent Assets merged with the worker's overlay, active Explorations, and verified negative knowledge).
- `claim_bead(bead_id, worker_id, worktree_id, lease_seconds=300)`: Resolves `worktree_id` to `overlays.id`, atomically claims an `OPEN` Bead via `FOR UPDATE SKIP LOCKED`, and sets `status = 'IN_PROGRESS'`, `overlay_id`, and `lease_expires_at`.
- `heartbeat_bead(bead_id, worker_id, lease_seconds=300)`: Extends the worker's active lease.
- `attach_bead_anchors(bead_id, dedup_keys[])`: Allows `INVESTIGATION` or greenfield Beads to refine coarse/empty anchors as targets are discovered.
- `record_empirical_profile(dedup_key, profile_properties)`: Writes empirical data/runtime observations (null rates, skew, freshness, quirks) that static indexers cannot infer.
- `sync_worktree_overlay(worktree_id)`: Triggers the deterministic indexer to parse changed files in the worker's Git worktree and refresh its structural overlay.
- `log_exploration(bead_id, exploration_type, outcome, summary, evidence, trace_id, supersedes_id?)`: Records an Exploration outcome (`DISPROVEN` requires non-empty `evidence`).
- `search_peer_traces(query, asset_id?)`: Full-text search against the PostgreSQL `worker_traces` table (`tsvector` GIN index) to retrieve relevant snippets from peer execution logs.

### LLM Mayor Tools (Cognitive Planning & Escalation Only)
- `create_bead(...)`, `decompose_bead(parent_bead_id, child_beads[])`, `inspect_blast_radius(asset_id, depth=3)`, `resolve_escalation(bead_id, resolution)`.
*(Routine precondition transitions, lease reaping, and merge-queue reconciliation run inside the Deterministic Supervisor Daemon rather than as LLM tool calls.)*

## Alternatives Considered

- **Direct Postgres/SQL access for agents:** High risk of schema drift, unindexed full-table scans, and context explosion.

## Consequences

- **Positive:** Protects worker context budgets; enforces `dedup_key` and Exploration logging invariants; makes the backend swappable without changing agent prompts.
- **Negative:** Requires maintaining the MCP/CLI tool layer and tuning the subgraph serializer's token-budgeting heuristics.
