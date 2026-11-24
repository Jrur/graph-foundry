# Implementation Plan

This roadmap is structured so a receiving engineering team or autonomous build system can deliver value incrementally, validating the Dual-Graph memory model before introducing full parallel worktree orchestration.

---

## Phase 0: Core Dual-Graph Store & Schema
**Goal:** Establish the persistent PostgreSQL storage layer for the Asset Graph, Exploration Graph, and Anchored Beads with full multi-writer concurrency.

- **Deliverables:**
  - PostgreSQL 15+ migrations based on [`docs/schema.sql`](schema.sql) for `overlays`, `assets` (permanent identity), `asset_states` (overlay-scoped state), `asset_edges`, `beads`, `bead_anchors`, `worker_traces`, and `explorations` (with `JSONB` and `tsvector` GIN indexes).
  - Canonical `UNIQUE (dedup_key)` identity upsert on `assets` paired with `UNIQUE NULLS NOT DISTINCT (asset_id, overlay_id)` state upsert on `asset_states`, and `FOR UPDATE SKIP LOCKED` with enforced lease/heartbeat invariants for atomic Bead claiming.
  - Cycle-safe recursive CTE queries (`WITH RECURSIVE ... CYCLE`) for 1–2 hop neighborhood slicing and downstream blast-radius traversal.
- **Acceptance Criteria:**
  - Can insert SWE + Analytics nodes and edges, anchor a Bead, log an Exploration outcome, and query a token-bounded subgraph slice in `< 50ms` locally.

---

## Phase 1: Agent Tool Surface (CLI + MCP Server)
**Goal:** Give both SWE and Analytics agents a clean, uniform interface to read/write the Dual-Graph without raw SQL.

- **Deliverables:**
  - **Worker tools:** `query_neighborhood`, `claim_bead`, `log_exploration`, `search_peer_traces`, `propose_asset_delta`.
  - **Mayor tools:** `create_bead`, `list_ready_beads`, `inspect_blast_radius`, `reconcile_overlay`.
  - Context-slicing formatter that serializes subgraph slices into compact Markdown/JSON under a configurable token budget.
- **Acceptance Criteria:**
  - Two independent agent sessions can run sequentially or concurrently against a sample repo, share discoveries via `log_exploration`, and avoid repeating a logged dead end.

---

## Phase 2: Indexers & Empirical Data Profilers
**Goal:** Automatically populate and refresh the Asset Graph from real codebases and analytics projects.

- **Deliverables:**
  - **SWE Indexer:** Parses file/module structure, DB migrations, and API/event contracts into `assets` and `asset_edges`.
  - **Analytics Indexer:** Parses dbt `manifest.json` / SQL ASTs into `warehouse_table`, `pipeline_model`, and `metric` lineage.
  - **Data Profiler:** Utility for Analytics Workers to attach column-level empirical profiles (`null_rate`, `distinct_count`, `sample_quirks`) to `column_profile` nodes.
- **Acceptance Criteria:**
  - Pointing the indexer at a sample full-stack + dbt repo populates a connected cross-domain Asset Graph (`module` $\rightarrow$ `contract` $\rightarrow$ `warehouse_table` $\rightarrow$ `metric`).

---

## Phase 3: Worktree Overlays & Semantic Merge Queue
**Goal:** Enable safe parallel mutations across isolated Git worktrees without polluting `main` graph truth.

- **Deliverables:**
  - Worktree lifecycle manager (create worktree + create `overlay_id` in graph store).
  - Overlay-aware read queries (`base` + `worktree_overlay` merged at query time for that worker).
  - Merge Queue reconciler: runs CI/tests + checks for **semantic collisions** (two overlays modifying the same `contract` or `warehouse_table` incompatibly) + triggers downstream **Verification Beads** via blast-radius traversal.
- **Acceptance Criteria:**
  - Two SWE workers edit related modules in parallel worktrees; an incompatible contract change is caught by semantic reconciliation or gated by an auto-spawned Analytics Verification Bead before merge.

---

## Phase 4: Autonomous Mayor & Cross-Domain Workflows
**Goal:** Close the loop with a persistent Mayor/Planner that decomposes high-level goals and routes cross-domain handoffs.

- **Deliverables:**
  - Mayor control loop: goal decomposition $\rightarrow$ Anchored Bead creation $\rightarrow$ precondition evaluation $\rightarrow$ worker dispatch.
  - Automated **Analytics $\rightarrow$ SWE** bug handoff template (data anomaly Exploration attaches directly to a SWE Bugfix Bead).
  - Automated **SWE $\rightarrow$ Analytics** blast-radius gate (schema change auto-spawns Analytics Verification Bead).
- **Acceptance Criteria:**
  - End-to-end demonstration: a high-level feature + telemetry request is decomposed, implemented by SWE workers, verified against downstream analytics models, and merged cleanly with full Exploration Graph auditability.

---

## Open Implementation Choices for the Builder System
- **Implementation Language:** **Go** (aligns with ARTEX & Gas Town, single binary CLI/MCP) or **Python** (strong ecosystem for SQL/AST parsing, DuckDB, and data tooling). The ADRs are language-agnostic; pick the runtime that best fits your agent harness.
- **Worker Runtime:** Can wrap Claude Code, Gemini CLI, Codex, or custom agent loops—as long as each worker is launched in a Git worktree with access to the Phase 1 MCP/CLI tools.
