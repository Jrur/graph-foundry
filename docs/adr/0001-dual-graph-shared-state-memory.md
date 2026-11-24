# ADR-0001: Dual-Graph Shared State Memory (Asset vs. Exploration)

- **Status:** Accepted
- **Date:** 2026-11-24

## Context

In multi-agent swarms for software engineering and data analytics, agents typically share context through one of two mechanisms:
1. **Linear message boards / town mail:** Good for coordination signals, but terrible for structured querying. Important discoveries (schema quirks, failing invariants, edge cases) get buried in chat history.
2. **Ephemeral per-agent context windows:** Each worker rediscovers the codebase and data warehouse from scratch, wasting tokens and repeating dead-end hypotheses.

ARTEX demonstrated that separating operational memory into a **Dual-Graph**—what exists vs. what has been tested—lets parallel workers pick up each other's discoveries without re-exploring the terrain.

## Decision

Graph Foundry will store swarm memory as two interconnected graphs in a shared database:
1. **The Asset Graph (*What Exists*):** Canonical, deduplicated nodes representing code modules, API/event contracts, database tables, warehouse lineage, and empirical data profiles.
2. **The Exploration Graph (*What Has Been Tried*):** Immutable-by-default records of hypotheses, SQL/test results, implementation attempts, negative knowledge, and pointers to full worker execution traces.

Workers MUST write Exploration records back to the graph on both success and failure. To prevent **poisoning the well** when a worker merely botches an implementation (e.g., a syntax error or bad import), the Exploration Graph enforces epistemic separation:
- **`IMPLEMENTATION_ATTEMPT` (`FAILED`):** Signals *"Worker X attempted this and could not pass checks—inspect trace before repeating,"* NOT that the approach is impossible.
- **`HYPOTHESIS` (`DISPROVEN`):** Signals a verified empirical falsification and MUST attach a non-empty deterministic `evidence` payload (failing minimal reproduction, SQL query result, or verification gate output).

## Alternatives Considered

- **Single unified knowledge graph:** Mixing structural facts with ephemeral trial-and-error makes it hard to distinguish verified system topology from speculative or failed attempts.
- **Vector RAG over agent logs:** Good for fuzzy recall, poor for deterministic dependency traversal, deduplication, and precondition gating.

## Consequences

- **Positive:** Eliminates redundant exploration across parallel SWE and Analytics workers; preserves negative knowledge across restarts; enables deterministic dependency and blast-radius queries.
- **Negative:** Requires discipline in indexing and tool design so workers log structured Explorations rather than dumping raw prose.
