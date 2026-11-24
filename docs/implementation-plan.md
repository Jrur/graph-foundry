# Implementation Plan

This roadmap is sequenced so a receiving engineering team or autonomous build system establishes deterministic storage and indexing foundations before layering on worktree/warehouse isolation and LLM orchestration.

---

## Phase 0: Core Dual-Graph Store & Schema
**Goal:** Establish the persistent PostgreSQL 15+ storage layer for the Asset Graph, Exploration Graph, and Anchored Beads with full multi-writer concurrency and epistemic constraints.

- **Deliverables:**
  - PostgreSQL 15+ migrations based on [`docs/schema.sql`](schema.sql) for `overlays` (including `warehouse_schema`), `assets` (permanent identity), `asset_states` (overlay-scoped state with `updated_by_source`), `asset_edges`, `beads`, `bead_anchors`, `worker_traces`, and `explorations` (with `JSONB` and `tsvector` GIN indexes).
  - Canonical `UNIQUE (dedup_key)` identity upsert on `assets` paired with `UNIQUE NULLS NOT DISTINCT (asset_id, overlay_id)` state upsert on `asset_states`.
  - Atomic Bead claiming via `FOR UPDATE SKIP LOCKED` with enforced lease/heartbeat `CHECK` invariants, plus `chk_disproven_requires_evidence` preventing evidence-free `DISPROVEN` claims.
  - Cycle-safe recursive CTE queries (`WITH RECURSIVE ... CYCLE`) for 1–2 hop neighborhood slicing and downstream blast-radius traversal.
- **Acceptance Criteria:**
  - Can insert SWE + Analytics nodes and edges, create coarse/unanchored and finely anchored Beads, enforce lease & `DISPROVEN` evidence invariants, and query a cycle-safe, token-bounded subgraph slice in `< 50ms` locally.

---

## Phase 1: Deterministic Indexers & Empirical Data Profilers
**Goal:** Populate and refresh structural Asset Graph topology deterministically from Git repositories and dbt/SQL manifests (never via manual LLM bookkeeping).

- **Deliverables:**
  - **SWE Indexer:** Parses file/module structure, DB migrations, and API/event contracts into `assets`, `asset_states` (`updated_by_source = 'INDEXER'`), and `asset_edges`.
  - **Analytics Indexer:** Parses dbt `manifest.json` / SQL ASTs into connected `warehouse_table` $\rightarrow$ `pipeline_model` $\rightarrow$ `warehouse_table` $\rightarrow$ `metric` lineage.
  - **Worktree Diff Indexer (`sync_worktree_overlay`):** Incrementally indexes modified/deleted files in a Git worktree into that worktree's `overlay_id` (writing `status = 'DELETED'` tombstones for removed artifacts).
  - **Empirical Profiler (`record_empirical_profile`):** Utility for Analytics/SWE workers to attach non-structural observations (`null_rate`, `distinct_count`, `sample_quirks`) to `column_profile` and runtime nodes.
- **Acceptance Criteria:**
  - Pointing the indexers at a sample full-stack + dbt repo populates a connected cross-domain Asset Graph (`module` $\rightarrow$ `contract` $\rightarrow$ `warehouse_table` $\rightarrow$ `pipeline_model` $\rightarrow$ `metric`), and modifying a file in a worktree accurately updates only that worktree's overlay.

---

## Phase 2: Scoped Agent Tool Surface (CLI + MCP Server)
**Goal:** Expose narrow, role-scoped tools and epistemic-aware context slicing to SWE and Analytics workers.

- **Deliverables:**
  - **Worker tools:** `query_neighborhood`, `claim_bead`, `heartbeat_bead`, `attach_bead_anchors`, `record_empirical_profile`, `sync_worktree_overlay`, `log_exploration`, `search_peer_traces`.
  - **Mayor tools:** `create_bead`, `decompose_bead`, `inspect_blast_radius`, `resolve_escalation`.
  - Context-slicing formatter that renders 1–2 hop neighborhoods under a strict token budget while clearly separating `FAILED` execution attempts from evidence-backed `DISPROVEN` hypotheses.
- **Acceptance Criteria:**
  - Two independent agent sessions can investigate an issue starting from a coarse `INVESTIGATION` Bead, attach fine-grained anchors, share empirical findings via `log_exploration`, and search peer traces without raw SQL access.

---

## Phase 3: Deterministic Supervisor, Dual Isolation & Merge Queue
**Goal:** Automate mechanical orchestration, Git + Warehouse isolation, and blast-radius-gated merging in a deterministic daemon (zero LLM turns in the scheduling loop).

- **Deliverables:**
  - **Deterministic Supervisor Daemon:** Evaluates precondition predicates (`BLOCKED` $\rightarrow$ `OPEN`), reaps expired worker leases (`IN_PROGRESS` $\rightarrow$ `OPEN` + `INTERRUPTED` Exploration), and manages worktree lifecycles.
  - **Dual Isolation Provisioner:** Pairs each Git worktree with an isolated Analytics `warehouse_schema` (e.g., `foundry_<worktree_id>` or zero-copy clone) for conflict-free concurrent `dbt`/SQL execution.
  - **Semantic Merge Queue Reconciler:** Re-indexes branch `HEAD`, checks for cross-overlay semantic collisions, traverses downstream blast radius to auto-spawn blocking `VERIFICATION` Beads, promotes verified overlays to Base, and drops ephemeral warehouse schemas.
- **Acceptance Criteria:**
  - Two workers run concurrent code and `dbt` changes without warehouse table collisions; an upstream contract modification automatically blocks merge until an auto-spawned Analytics `VERIFICATION` Bead passes.

---

## Phase 4: Cognitive LLM Mayor & Cross-Domain Workflows
**Goal:** Layer the cognitive LLM Mayor on top of the Deterministic Supervisor for high-level decomposition, triage, and conflict escalation.

- **Deliverables:**
  - On-demand **LLM Mayor** workflow triggered by new human directives, completed `INVESTIGATION` Beads needing DAG expansion, or semantic merge conflicts escalated by the Supervisor.
  - Automated **Analytics $\rightarrow$ SWE** evidence handoff (verified `DATA_ANOMALY` Exploration spawns an upstream SWE `BUGFIX` Bead with SQL reproduction evidence attached).
- **Acceptance Criteria:**
  - End-to-end demonstration: a high-level feature + telemetry directive is decomposed by the Mayor, scheduled deterministically by the Supervisor across SWE and Analytics workers, gated by blast-radius verification, and merged cleanly with full Exploration Graph auditability.

---

## Open Implementation Choices for the Builder System
- **Implementation Language:** **Go** (aligns with ARTEX & Gas Town, single binary Supervisor/CLI/MCP) or **Python** (rich SQL/AST/dbt parsing ecosystem). All ADRs and [`docs/schema.sql`](schema.sql) are language-agnostic.
- **Worker Runtime:** Can wrap Claude Code, Gemini CLI, Codex, or custom agent loops—as long as each worker runs inside a provisioned Git worktree (and isolated `warehouse_schema` for analytics) with the Phase 2 MCP/CLI tools.
