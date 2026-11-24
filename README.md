# Graph Foundry

**Graph Foundry** is a dual-graph, terrain-aware multi-agent factory architecture for **Software Engineering** and **Data Analytics**.

It synthesizes two complementary paradigms:
1. **Agent Factory Execution (inspired by Steve Yegge's *Gas Town*, *Beads* & *Gas City*):** A **Deterministic Supervisor Daemon** handling mechanical scheduling, leases, Git worktrees, isolated Analytics warehouse schemas, and merge-queue reconciliation—paired with an on-demand **LLM Mayor** for cognitive planning and conflict escalation.
2. **Dual-Graph Shared State Memory (inspired by *ARTEX*):** A persistent PostgreSQL dual-graph separating **indexer-owned structural topology + empirical profiles** (*Asset Graph*) from **epistemically tiered attempts, hypotheses, and negative knowledge** (*Exploration Graph*).

---

## Why This Exists

Standard coding and analytics agent swarms suffer from **expensive rediscovery** and **isolated context**:
- Every newly spawned worker re-parses the codebase or re-runs exploratory SQL queries to learn the same schema quirks, invariants, and dead ends.
- SWE agents and Data Analytics agents operate in disconnected loops—code changes silently break downstream metrics, and data anomalies lack direct, evidence-backed handoffs back to application code.

Graph Foundry turns the swarm's environment into a **shared, queryable, precondition-gated knowledge structure** backed by isolated Git worktrees.

---

## Repository Contents

| Path | Purpose |
| :--- | :--- |
| [`docs/architecture.md`](docs/architecture.md) | End-to-end system architecture, control loops, and component boundaries |
| [`docs/domain-model.md`](docs/domain-model.md) | Unified node, edge, and Bead schema across Software Engineering and Data Analytics |
| [`docs/schema.sql`](docs/schema.sql) | Starter PostgreSQL 15+ DDL for Dual-Graph, Overlays, Leases, and Worker Traces |
| [`docs/implementation-plan.md`](docs/implementation-plan.md) | Phased build roadmap (Phases 0–4) with concrete deliverables and acceptance criteria |
| [`docs/adr/`](docs/adr/README.md) | Architecture Decision Records (ADRs) documenting core design choices and tradeoffs |

---

## Handoff Guide for the Builder System

If you are an engineering team or autonomous build system picking up this repository:
1. **Start with the ADRs** in [`docs/adr/README.md`](docs/adr/README.md) to understand the non-negotiable architectural invariants (especially ADR-0001 through ADR-0003 and ADR-0007 on keeping structural topology and mechanical scheduling deterministic).
2. **Review the Domain Model & DDL** in [`docs/domain-model.md`](docs/domain-model.md) and [`docs/schema.sql`](docs/schema.sql) to implement the PostgreSQL 15+ storage schema and cycle-safe graph queries.
3. **Follow the Phased Plan** in [`docs/implementation-plan.md`](docs/implementation-plan.md), starting with **Phase 0 (Core Graph Store)** and **Phase 1 (Deterministic Indexers & Empirical Profilers)** before wiring up parallel worktree/warehouse overlays and Mayor orchestration.
