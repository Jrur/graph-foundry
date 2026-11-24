# ADR-0005: Scoped Agent Tool Surface and Subgraph Context Slicing

- **Status:** Proposed
- **Date:** 2026-11-21

## Context

If agents are given raw SQL access to the Dual-Graph or dumped the entire graph into their prompt, two failure modes occur immediately:
1. **Context bloat:** Large codebases and warehouses produce thousands of Asset and Exploration nodes, overwhelming worker context windows.
2. **Inconsistent writes:** Agents invent ad-hoc node types or bypass `dedup_key` conventions.

## Decision

Agents interact with Graph Foundry exclusively through a **narrow, role-scoped tool surface** (exposed as both CLI commands and an MCP server):

### Worker Tools
- `query_neighborhood(asset_id | bead_id, hops=2, max_tokens=4000)`: Returns a compact, token-budgeted subgraph slice (adjacent Assets, active/recent Explorations, and known negative knowledge).
- `claim_bead(bead_id, worker_id, worktree_id, lease_seconds=300)`: Resolves `worktree_id` to `overlays.id`, atomically claims an `OPEN` Bead via `FOR UPDATE SKIP LOCKED`, and sets `status = 'IN_PROGRESS'`, `overlay_id`, and `lease_expires_at`.
- `heartbeat_bead(bead_id, worker_id, lease_seconds=300)`: Extends the worker's active lease.
- `log_exploration(bead_id, outcome, summary, evidence, trace_id, supersedes_id?)`: Records an Exploration outcome (mandatory on completion or failure).
- `search_peer_traces(query, asset_id)`: Full-text search against the PostgreSQL `worker_traces` table (`tsvector` GIN index) to retrieve relevant snippets from peer execution logs.
- `propose_asset_delta(worktree_id, delta)`: Writes new/modified Asset nodes or edges to the worker's isolated overlay.

### Mayor Tools
- `create_bead(...)`, `list_ready_beads()`, `inspect_blast_radius(asset_id, depth=3)`, `reconcile_overlay(worktree_id)`.

## Alternatives Considered

- **Direct Postgres/SQL access for agents:** High risk of schema drift, unindexed full-table scans, and context explosion.

## Consequences

- **Positive:** Protects worker context budgets; enforces `dedup_key` and Exploration logging invariants; makes the backend swappable without changing agent prompts.
- **Negative:** Requires maintaining the MCP/CLI tool layer and tuning the subgraph serializer's token-budgeting heuristics.
