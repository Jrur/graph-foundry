# ADR-0004: Storage and Query Engine (PostgreSQL)

- **Status:** Accepted
- **Date:** 2026-11-21

## Context

Graph Foundry requires:
- High-concurrency, transactional multi-writer support as dozens of SWE and Analytics workers simultaneously claim Beads, log Explorations, and mutate Worktree Overlays.
- Atomic work-item claiming (`FOR UPDATE SKIP LOCKED`) so parallel workers never double-claim the same Bead.
- Relational joins between Assets, Edges, Beads, and Explorations, plus recursive graph traversals (1–2 hop neighborhoods and downstream blast-radius queries).
- Flexible semi-structured metadata (`JSONB` with GIN indexing for schemas, column profiles, and evidence payloads).

## Decision

**PostgreSQL** is the sole storage engine for the Dual-Graph Shared State Store, using:
- Standard relational tables with `UUID` primary keys and `TIMESTAMPTZ` timestamps.
- `JSONB` columns with GIN indexes for Asset properties, Bead preconditions, and Exploration evidence.
- `INSERT ... ON CONFLICT (dedup_key, overlay_id)` upserts using PostgreSQL 15+ `UNIQUE NULLS NOT DISTINCT (dedup_key, overlay_id)` so `NULL` base-graph rows conflict properly without creating duplicates.
- `SELECT ... FOR UPDATE SKIP LOCKED` with `lease_expires_at` / `heartbeat_at` for contention-free atomic Bead claiming (`claim_bead`) and crash recovery.
- `worker_traces` table with a PostgreSQL `tsvector` GIN index backing `search_peer_traces`.
- Recursive CTEs (`WITH RECURSIVE`) with depth bounds for neighborhood slicing and blast-radius traversal.

## Alternatives Considered

- **Dual SQLite + PostgreSQL support:** Forces lowest-common-denominator SQL, drops `FOR UPDATE SKIP LOCKED` and `JSONB` GIN indexes, and adds test/migration overhead for no real gain in a multi-agent system.
- **Dedicated graph database (Neo4j, Memgraph):** Adds operational complexity and splits transactional state between Bead/worktree locking and graph storage.
- **Git-tracked JSONL files only:** Works well for single-ledger ticket tracking, but breaks down under concurrent multi-worker Exploration writes and fast blast-radius queries.

## Consequences

- **Positive:** True concurrent multi-writer safety; atomic Bead locking (`SKIP LOCKED`); single schema and migration path without multi-engine abstraction tax.
- **Negative:** Requires a running PostgreSQL instance (e.g., local Docker/Postgres.app for development) rather than an embedded file.
