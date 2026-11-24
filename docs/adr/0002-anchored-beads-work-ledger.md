# ADR-0002: Anchored Beads as the Durable Work Ledger

- **Status:** Proposed
- **Date:** 2026-11-21

## Context

Steve Yegge’s *Gas Town* introduced **Beads** as a lightweight, agent-native work ledger that gives autonomous workers durable identity and resumable tasks across restarts. However, flat or purely ticket-linked Beads do not capture *where in the system* the work applies or *what empirical preconditions* must hold before a worker should start.

## Decision

Every unit of work in Graph Foundry is an **Anchored Bead** that:
1. **Anchors to 1+ Asset Graph nodes** (`bead_anchors`), binding the task directly to specific modules, contracts, tables, or metrics.
2. **Declares Graph Preconditions:** Beads with unmet preconditions stay `BLOCKED`; the Mayor transitions a Bead to `OPEN` only when its precondition predicates over the Asset/Exploration graphs are satisfied (e.g., an upstream schema node has a `VERIFIED` Exploration).
3. **Accumulates Exploration Records:** Every attempt to execute the Bead appends an Exploration node linked to both the Bead and its anchored Asset nodes.

## Alternatives Considered

- **Standard Git/Jira issues:** Too heavyweight for high-frequency agent coordination and lacks machine-readable graph anchoring.
- **Unanchored Beads (JSONL only):** Works well for pure Git ticket tracking, but forces agents to manually map ticket text back to code/data topology and lacks structured negative-knowledge attachment.

## Consequences

- **Positive:** Workers receive exact structural context when claiming a Bead; the Mayor can schedule parallel work safely using graph preconditions rather than manual sequencing.
- **Negative:** Adds a coupling requirement between work creation and Asset Graph indexing (new targets must exist or be stubbed as Asset nodes when Beads are created).
