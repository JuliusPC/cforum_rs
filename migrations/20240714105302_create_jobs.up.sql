CREATE TABLE jobs (
    id BIGSERIAL PRIMARY KEY,
    job_name CHARACTER VARYING(255) NOT NULL,
    payload JSONB NOT NULL DEFAULT '{}'::JSONB,
    run_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    dedup_key CHARACTER VARYING,
    queue CHARACTER VARYING NOT NULL,
    status CHARACTER VARYING NOT NULL DEFAULT 'pending',
    attempts INTEGER NOT NULL DEFAULT 0,
    max_attempts integer NOT NULL DEFAULT 5,
    errors TEXT[] NOT NULL DEFAULT '{}'::TEXT[],
    started_at TIMESTAMPTZ,
    finished_at TIMESTAMPTZ,
    inserted_at TIMESTAMPTZ NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL
);

CREATE INDEX jobs_pickup_idx ON public.jobs (queue, run_at) WHERE status = 'pending';
CREATE UNIQUE INDEX jobs_dedup_key_idx ON public.jobs (dedup_key) WHERE dedup_key IS NOT NULL;
CREATE INDEX jobs_prune_idx ON public.jobs (status, finished_at) WHERE status IN ('succeeded', 'failed');

ALTER TABLE jobs SET (
    autovacuum_vacuum_scale_factor = 0.02,
    autovacuum_analyze_scale_factor = 0.02
);
