-- Graph Foundry: Starter PostgreSQL 15+ Schema
-- Implements Dual-Graph Shared State Memory (Asset Graph + Exploration Graph),
-- Worktree Overlays, Anchored Beads with leases, and full-text Worker Traces.

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 1. Worktree Overlays (NULL overlay_id = main base truth)
CREATE TABLE overlays (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    worktree_id     TEXT NOT NULL UNIQUE,
    branch_name     TEXT NOT NULL,
    base_commit_sha TEXT NOT NULL,
    status          TEXT NOT NULL DEFAULT 'ACTIVE'
                    CHECK (status IN ('ACTIVE', 'MERGED', 'ABANDONED')),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 2. Asset Graph: Nodes (What Exists)
CREATE TABLE assets (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    dedup_key   TEXT NOT NULL,
    overlay_id  UUID REFERENCES overlays(id) ON DELETE CASCADE,
    node_type   TEXT NOT NULL CHECK (node_type IN (
                    'service', 'module', 'contract', 'db_table',
                    'warehouse_table', 'column_profile', 'pipeline_model', 'metric'
                )),
    name        TEXT NOT NULL,
    status      TEXT NOT NULL DEFAULT 'ACTIVE'
                CHECK (status IN ('ACTIVE', 'DEPRECATED', 'DELETED')),
    properties  JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- Requires PostgreSQL 15+ so NULL overlay_id rows conflict on base-graph upserts
    CONSTRAINT uq_assets_dedup_overlay UNIQUE NULLS NOT DISTINCT (dedup_key, overlay_id)
);

CREATE INDEX idx_assets_overlay_type ON assets (overlay_id, node_type);
CREATE INDEX idx_assets_properties_gin ON assets USING GIN (properties);

-- 3. Asset Graph: Directed Edges (Upstream -> Downstream)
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
    CONSTRAINT uq_asset_edges_unique UNIQUE NULLS NOT DISTINCT (
        overlay_id, source_asset_id, target_asset_id, edge_type
    )
);

CREATE INDEX idx_asset_edges_source ON asset_edges (source_asset_id) WHERE status = 'ACTIVE';
CREATE INDEX idx_asset_edges_target ON asset_edges (target_asset_id) WHERE status = 'ACTIVE';

-- 4. Exploration Graph: Anchored Beads (Durable Work Ledger)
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
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_beads_ready_claim ON beads (status, lease_expires_at)
    WHERE status IN ('OPEN', 'IN_PROGRESS');

CREATE TABLE bead_anchors (
    bead_id     UUID NOT NULL REFERENCES beads(id) ON DELETE CASCADE,
    asset_id    UUID NOT NULL REFERENCES assets(id) ON DELETE CASCADE,
    PRIMARY KEY (bead_id, asset_id)
);

CREATE INDEX idx_bead_anchors_asset ON bead_anchors (asset_id);

-- 5. Worker Execution Traces (Full-Text Searchable for search_peer_traces)
CREATE TABLE worker_traces (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    worker_id   TEXT NOT NULL,
    bead_id     UUID REFERENCES beads(id) ON DELETE SET NULL,
    content     TEXT NOT NULL,
    search_vec  TSVECTOR GENERATED ALWAYS AS (to_tsvector('english', content)) STORED,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_worker_traces_search ON worker_traces USING GIN (search_vec);

-- 6. Exploration Graph: Outcomes & Negative Knowledge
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
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_explorations_bead ON explorations (bead_id, created_at DESC);
CREATE INDEX idx_explorations_active ON explorations (superseded_by_id)
    WHERE superseded_by_id IS NULL;

CREATE TABLE exploration_assets (
    exploration_id  UUID NOT NULL REFERENCES explorations(id) ON DELETE CASCADE,
    asset_id        UUID NOT NULL REFERENCES assets(id) ON DELETE CASCADE,
    PRIMARY KEY (exploration_id, asset_id)
);

CREATE INDEX idx_exploration_assets_asset ON exploration_assets (asset_id);
