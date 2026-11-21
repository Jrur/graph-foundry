# ADR-0004: Storage and Query Engine (PostgreSQL Primary, Local SQLite/DuckDB Option)

- **Status:** Proposed
- **Date:** 2026-11-21

## Context

Graph Foundry requires:
- Transactional, multi-writer concurrency as dozens of workers log Explorations, claim Beads, and update worktree Overlays simultaneously.
- Relational joins between Assets, Edges, Beads, and Explorations, plus recursive graph traversals (1–2 hop neighborhoods and downstream blast-radius queries).
- Flexible semi-structured metadata (`properties` for schemas, column profiles, evidence payloads).

## Decision

1. **PostgreSQL** is the primary storage engine for the Dual-Graph store, using relational tables, `JSONB` columns with GIN indexes for metadata, and recursive CTEs for graph traversal (mirroring ARTEX's proven Postgres-backed dual-graph pattern).
2. The store MUST sit behind a clean repository interface so a lightweight **local dev/test mode** (SQLite for the Dual-Graph + DuckDB for local analytics profiling) can run on a single developer machine with zero external services.

## Alternatives Considered

- **Dedicated graph database (Neo4j, Memgraph):** Adds operational complexity and splits transactional state between Bead/worktree locking and graph storage.
- **Git-tracked JSONL files only:** Works well for Yegge's single-ledger Beads, but breaks down under concurrent multi-worker Exploration writes, overlay merging, and fast blast-radius queries.

## Consequences

- **Positive:** ACID transactions for Bead claiming and overlay reconciliation; mature tooling; zero-dependency local dev path via SQLite/DuckDB.
- **Negative:** Recursive CTEs require careful depth bounds and indexing to stay fast as the graph grows.
