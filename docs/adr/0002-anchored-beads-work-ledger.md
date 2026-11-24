# ADR-0002: Anchored Beads as the Durable Work Ledger

- **Status:** Accepted
- **Date:** 2026-11-24

## Context

Steve Yegge’s *Gas Town* introduced **Beads** as a lightweight, agent-native work ledger that gives autonomous workers durable identity and resumable tasks across restarts. However, flat or purely ticket-linked Beads do not capture *where in the system* the work applies or *what empirical preconditions* must hold before a worker should start. At the same time, open-ended bug triage and greenfield features do not always know their exact target modules upfront.

## Decision

Every unit of work in Graph Foundry is an **Anchored Bead** that:
1. **Supports Coarse-to-Fine Anchoring** (`bead_anchors`): Implementation, refactor, and verification Beads anchor to 1+ specific Asset Graph nodes (`module`, `contract`, `warehouse_table`, `metric`). Exploratory `INVESTIGATION` or greenfield `FEATURE` Beads may start anchored to a coarse root (`service` or top-level `metric`)—or unanchored (`0` anchors)—with their explicit deliverable being to attach fine-grained anchors or spawn anchored child Beads.
2. **Declares Graph Preconditions:** Beads with unmet preconditions stay `BLOCKED`; the Deterministic Supervisor transitions a Bead to `OPEN` once its precondition predicates over the Asset/Exploration graphs are satisfied (e.g., an upstream schema node has a `VERIFIED` Exploration).
3. **Accumulates Exploration Records:** Every attempt to execute the Bead appends an Exploration node linked to both the Bead and any discovered/anchored Asset nodes.

## Alternatives Considered

- **Standard Git/Jira issues:** Too heavyweight for high-frequency agent coordination and lacks machine-readable graph anchoring.
- **Unanchored Beads (JSONL only):** Works well for pure Git ticket tracking, but forces agents to manually map ticket text back to code/data topology and lacks structured negative-knowledge attachment.

## Consequences

- **Positive:** Workers receive exact structural context when claiming a Bead; the Mayor can schedule parallel work safely using graph preconditions rather than manual sequencing.
- **Negative:** Adds a coupling requirement between work creation and Asset Graph indexing (new targets must exist or be stubbed as Asset nodes when Beads are created).
