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
- Decoupled `assets` (`UNIQUE (dedup_key)`) and `asset_states` (`UNIQUE NULLS NOT DISTINCT (asset_id, overlay_id)`) using PostgreSQL 15+ so `NULL` base-graph state upserts conflict properly without minting duplicate asset UUIDs or cascading deletes into Exploration history.
- `SELECT ... FOR UPDATE SKIP LOCKED` with a `CHECK` constraint enforcing `lease_expires_at` and `assigned_worker_id` on `IN_PROGRESS` Beads for contention-free atomic Bead claiming (`claim_bead`) and crash recovery.
- `worker_traces` table with a PostgreSQL `tsvector` GIN index backing `search_peer_traces`.
- Cycle-safe recursive CTEs (`WITH RECURSIVE ... CYCLE`, PostgreSQL 14+) with depth bounds and no-self-loop edge constraints so mutual `CALLS` cycles never hang neighborhood or blast-radius traversals.

## Alternatives Considered

- **Dual SQLite + PostgreSQL support:** Forces lowest-common-denominator SQL, drops `FOR UPDATE SKIP LOCKED` and `JSONB` GIN indexes, and adds test/migration overhead for no real gain in a multi-agent system.
- **Dedicated graph database (Neo4j, Memgraph):** Adds operational complexity and splits transactional state between Bead/worktree locking and graph storage.
- **Git-tracked JSONL files only:** Works well for single-ledger ticket tracking, but breaks down under concurrent multi-worker Exploration writes and fast blast-radius queries.

## Consequences

- **Positive:** True concurrent multi-writer safety; atomic Bead locking (`SKIP LOCKED`); single schema and migration path without multi-engine abstraction tax.
- **Negative:** Requires a running PostgreSQL instance (e.g., local Docker/Postgres.app for development) rather than an embedded file.
