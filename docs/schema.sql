-- Graph Foundry: Starter PostgreSQL 15+ Schema
-- Implements Dual-Graph Shared State Memory (Asset Graph + Exploration Graph),
-- Identity/State separation for Worktree Overlays, Anchored Beads with leases,
-- and full-text Worker Traces.

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 1. Worktree Overlays (NULL overlay_id in state/edge tables = main base truth)
CREATE TABLE overlays (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    worktree_id      TEXT NOT NULL UNIQUE,
    branch_name      TEXT NOT NULL,
    base_commit_sha  TEXT NOT NULL,
    -- Ephemeral target schema / zero-copy clone for isolated Analytics/dbt runs
    warehouse_schema TEXT UNIQUE,
    status           TEXT NOT NULL DEFAULT 'ACTIVE'
                     CHECK (status IN ('ACTIVE', 'MERGED', 'ABANDONED')),
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 2. Asset Graph: Permanent Node Identities
-- Decoupling identity from overlay state ensures Edges, Bead Anchors, and
-- Exploration Negative Knowledge never cascade away when an overlay is cleaned up.
CREATE TABLE assets (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    dedup_key   TEXT NOT NULL UNIQUE,
    node_type   TEXT NOT NULL CHECK (node_type IN (
                    'service', 'module', 'contract', 'db_table',
                    'warehouse_table', 'column_profile', 'pipeline_model', 'metric'
                )),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_assets_node_type ON assets (node_type);

-- 3. Asset Graph: Overlay-Scoped Node States (What Exists in Base vs. Worktree)
CREATE TABLE asset_states (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    asset_id    UUID NOT NULL REFERENCES assets(id) ON DELETE CASCADE,
    overlay_id  UUID REFERENCES overlays(id) ON DELETE CASCADE,
    name        TEXT NOT NULL,
    -- Setting status = 'DELETED' in an overlay acts as a tombstone masking Base
    status            TEXT NOT NULL DEFAULT 'ACTIVE'
                      CHECK (status IN ('ACTIVE', 'DEPRECATED', 'DELETED')),
    -- Structural topology is written by INDEXER; workers only write EMPIRICAL_PROFILER stats
    updated_by_source TEXT NOT NULL DEFAULT 'INDEXER'
                      CHECK (updated_by_source IN ('INDEXER', 'EMPIRICAL_PROFILER')),
    properties        JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- Requires PostgreSQL 15+ so NULL overlay_id rows conflict on base-graph upserts
    CONSTRAINT uq_asset_states_overlay UNIQUE NULLS NOT DISTINCT (asset_id, overlay_id)
);

CREATE INDEX idx_asset_states_overlay ON asset_states (overlay_id, status);
CREATE INDEX idx_asset_states_properties_gin ON asset_states USING GIN (properties);

-- 4. Asset Graph: Directed Edges (Upstream -> Downstream, referencing permanent assets.id)
CREATE TABLE asset_edges (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    overlay_id      UUID REFERENCES overlays(id) ON DELETE CASCADE,
    source_asset_id UUID NOT NULL REFERENCES assets(id) ON DELETE CASCADE,
    target_asset_id UUID NOT NULL REFERENCES assets(id) ON DELETE CASCADE,
    edge_type       TEXT NOT NULL CHECK (edge_type IN (
                        'CONTAINS', 'CALLS', 'EMITS_EVENT', 'WRITES_TABLE',
                        'FEEDS_INTO', 'TRANSFORMS_TO', 'DEFINES_METRIC'
                    )),
    status          TEXT NOT NULL DEFAULT 'ACTIVE'
                    CHECK (status IN ('ACTIVE', 'DELETED')),
    properties      JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT chk_asset_edges_no_self_loop CHECK (source_asset_id <> target_asset_id),
    CONSTRAINT uq_asset_edges_unique UNIQUE NULLS NOT DISTINCT (
        overlay_id, source_asset_id, target_asset_id, edge_type
    )
);

CREATE INDEX idx_asset_edges_source ON asset_edges (source_asset_id, overlay_id);
CREATE INDEX idx_asset_edges_target ON asset_edges (target_asset_id, overlay_id);

-- 5. Exploration Graph: Anchored Beads (Durable Work Ledger)
CREATE TABLE beads (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    parent_bead_id     UUID REFERENCES beads(id) ON DELETE SET NULL,
    title              TEXT NOT NULL,
    description        TEXT NOT NULL,
    domain             TEXT NOT NULL CHECK (domain IN ('SWE', 'ANALYTICS', 'CROSS_DOMAIN')),
    kind               TEXT NOT NULL CHECK (kind IN (
                           'FEATURE', 'BUGFIX', 'INVESTIGATION', 'VERIFICATION', 'REFACTOR'
                       )),
    status             TEXT NOT NULL DEFAULT 'OPEN' CHECK (status IN (
                           'OPEN', 'BLOCKED', 'IN_PROGRESS', 'IN_REVIEW', 'DONE', 'FAILED'
                       )),
    preconditions      JSONB NOT NULL DEFAULT '[]'::jsonb,
    assigned_worker_id TEXT,
    overlay_id         UUID REFERENCES overlays(id) ON DELETE SET NULL,
    lease_expires_at   TIMESTAMPTZ,
    heartbeat_at       TIMESTAMPTZ,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT chk_beads_in_progress_lease CHECK (
        status <> 'IN_PROGRESS'
        OR (assigned_worker_id IS NOT NULL AND lease_expires_at IS NOT NULL)
    )
);

CREATE INDEX idx_beads_ready_claim ON beads (status, lease_expires_at)
    WHERE status IN ('OPEN', 'IN_PROGRESS');
CREATE INDEX idx_beads_preconditions_gin ON beads USING GIN (preconditions);

CREATE TABLE bead_anchors (
    bead_id     UUID NOT NULL REFERENCES beads(id) ON DELETE CASCADE,
    asset_id    UUID NOT NULL REFERENCES assets(id) ON DELETE RESTRICT,
    PRIMARY KEY (bead_id, asset_id)
);

CREATE INDEX idx_bead_anchors_asset ON bead_anchors (asset_id);

-- 6. Worker Execution Traces (Full-Text Searchable for search_peer_traces)
CREATE TABLE worker_traces (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    worker_id   TEXT NOT NULL,
    bead_id     UUID REFERENCES beads(id) ON DELETE SET NULL,
    content     TEXT NOT NULL,
    search_vec  TSVECTOR GENERATED ALWAYS AS (to_tsvector('english', content)) STORED,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_worker_traces_search ON worker_traces USING GIN (search_vec);

-- 7. Exploration Graph: Outcomes & Negative Knowledge
CREATE TABLE explorations (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    bead_id           UUID NOT NULL REFERENCES beads(id) ON DELETE CASCADE,
    worker_id         TEXT NOT NULL,
    exploration_type  TEXT NOT NULL CHECK (exploration_type IN (
                          'HYPOTHESIS', 'QUERY_RESULT', 'IMPLEMENTATION_ATTEMPT',
                          'DATA_ANOMALY', 'VERIFICATION_GATE'
                      )),
    outcome           TEXT NOT NULL CHECK (outcome IN (
                          'VERIFIED', 'DISPROVEN', 'FAILED', 'INCONCLUSIVE', 'INTERRUPTED'
                      )),
    summary           TEXT NOT NULL,
    evidence          JSONB NOT NULL DEFAULT '{}'::jsonb,
    base_commit_sha   TEXT,
    superseded_by_id  UUID REFERENCES explorations(id) ON DELETE SET NULL,
    trace_id          UUID REFERENCES worker_traces(id) ON DELETE SET NULL,
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- Prevents poisoning the well with unverified DISPROVEN claims
    CONSTRAINT chk_disproven_requires_evidence CHECK (
        outcome <> 'DISPROVEN' OR evidence <> '{}'::jsonb
    )
);

CREATE INDEX idx_explorations_bead ON explorations (bead_id, created_at DESC);
CREATE INDEX idx_explorations_active ON explorations (superseded_by_id)
    WHERE superseded_by_id IS NULL;
CREATE INDEX idx_explorations_evidence_gin ON explorations USING GIN (evidence);

CREATE TABLE exploration_assets (
    exploration_id  UUID NOT NULL REFERENCES explorations(id) ON DELETE CASCADE,
    asset_id        UUID NOT NULL REFERENCES assets(id) ON DELETE RESTRICT,
    PRIMARY KEY (exploration_id, asset_id)
);

CREATE INDEX idx_exploration_assets_asset ON exploration_assets (asset_id);

-- Reference Query Pattern 1: Resolving Merged Nodes for Worker Overlay ($1 = UUID or NULL)
-- SELECT * FROM (
--     SELECT DISTINCT ON (a.id)
--            a.id, a.dedup_key, a.node_type, s.overlay_id, s.name, s.status, s.properties
--     FROM assets a
--     JOIN asset_states s ON s.asset_id = a.id
--     WHERE s.overlay_id IS NULL OR s.overlay_id = $1
--     ORDER BY a.id, (s.overlay_id IS NULL) ASC
-- ) resolved
-- WHERE resolved.status <> 'DELETED';
--
-- Reference Query Pattern 2: Cycle-Safe Downstream Blast Radius (PostgreSQL 14+ CYCLE)
-- WITH RECURSIVE resolved_edges AS (
--     SELECT DISTINCT ON (source_asset_id, target_asset_id, edge_type)
--            source_asset_id, target_asset_id, edge_type, status
--     FROM asset_edges
--     WHERE overlay_id IS NULL OR overlay_id = $1
--     ORDER BY source_asset_id, target_asset_id, edge_type, (overlay_id IS NULL) ASC
-- ),
-- blast AS (
--     SELECT source_asset_id, target_asset_id, edge_type, 1 AS depth
--     FROM resolved_edges
--     WHERE source_asset_id = $2 AND status = 'ACTIVE'
--     UNION ALL
--     SELECT e.source_asset_id, e.target_asset_id, e.edge_type, b.depth + 1
--     FROM resolved_edges e
--     JOIN blast b ON e.source_asset_id = b.target_asset_id
--     WHERE e.status = 'ACTIVE' AND b.depth < $3
-- ) CYCLE target_asset_id SET is_cycle USING path
-- SELECT DISTINCT target_asset_id, edge_type, depth FROM blast WHERE NOT is_cycle;
