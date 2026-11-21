# ADR-0001: Dual-Graph Shared State Memory (Asset vs. Exploration)

- **Status:** Proposed
- **Date:** 2026-11-21

## Context

In multi-agent swarms for software engineering and data analytics, agents typically share context through one of two mechanisms:
1. **Linear message boards / town mail:** Good for coordination signals, but terrible for structured querying. Important discoveries (schema quirks, failing invariants, edge cases) get buried in chat history.
2. **Ephemeral per-agent context windows:** Each worker rediscovers the codebase and data warehouse from scratch, wasting tokens and repeating dead-end hypotheses.

ARTEX demonstrated that separating operational memory into a **Dual-Graph**—what exists vs. what has been tested—lets parallel workers pick up each other's discoveries without re-exploring the terrain.

## Decision

Graph Foundry will store swarm memory as two interconnected graphs in a shared database:
1. **The Asset Graph (*What Exists*):** Canonical, deduplicated nodes representing code modules, API/event contracts, database tables, warehouse lineage, and empirical data profiles.
2. **The Exploration Graph (*What Has Been Tried*):** Immutable-by-default records of hypotheses, SQL/test results, implementation attempts, negative knowledge (`DISPROVEN` / `FAILED`), and pointers to full worker execution traces.

Workers MUST write Exploration records back to the graph on both success and failure.

## Alternatives Considered

- **Single unified knowledge graph:** Mixing structural facts with ephemeral trial-and-error makes it hard to distinguish verified system topology from speculative or failed attempts.
- **Vector RAG over agent logs:** Good for fuzzy recall, poor for deterministic dependency traversal, deduplication, and precondition gating.

## Consequences

- **Positive:** Eliminates redundant exploration across parallel SWE and Analytics workers; preserves negative knowledge across restarts; enables deterministic dependency and blast-radius queries.
- **Negative:** Requires discipline in indexing and tool design so workers log structured Explorations rather than dumping raw prose.
