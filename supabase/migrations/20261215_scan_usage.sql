-- =============================================================================
-- Migration: scan-receipt usage ledger + request log (server-only tables)
-- =============================================================================
-- No local counterpart: these tables are written only by the scan-receipt
-- Edge Function (service role). They are not synced and the app never reads
-- them directly.
--
--   scan_usage    — one row per AI provider call (outcome success | failed);
--                   drives the 60 success / 20 failed per-identity monthly caps
--                   and the global SCAN_GLOBAL_MONTHLY_CAP.
--   scan_requests — one row per premium request; drives the 5/minute rate
--                   limit. Rows older than 1 day are deleted by the function.
--
-- Run order: after 20261215_receipt_items.sql (independent of it).
-- Idempotent: IF NOT EXISTS guards throughout; safe to re-run.
--
-- IMPORTANT — apply BEFORE deploying the scan-receipt function. Without these
-- tables every request fails closed (503 temporarily_unavailable).
--
-- RLS is enabled with NO policies on purpose: anon/authenticated roles get no
-- access; only the service role (which bypasses RLS) reads or writes.
-- =============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. scan_usage
-- ---------------------------------------------------------------------------
-- user_id holds the app's platform id string (google_id / apple_id), not
-- users.id — TEXT, no FK, so usage history survives account changes.
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS scan_usage (
  id                UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id           TEXT        NULL,
  temporary_user_id TEXT        NULL,
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  outcome           TEXT        NOT NULL CHECK (outcome IN ('success', 'failed')),
  provider          TEXT        NOT NULL,
  model             TEXT        NOT NULL,
  input_tokens      INT         NOT NULL DEFAULT 0,
  output_tokens     INT         NOT NULL DEFAULT 0,
  CONSTRAINT scan_usage_has_identity
    CHECK (user_id IS NOT NULL OR temporary_user_id IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS idx_scan_usage_user_created
  ON scan_usage (user_id, created_at);

CREATE INDEX IF NOT EXISTS idx_scan_usage_temp_created
  ON scan_usage (temporary_user_id, created_at);

CREATE INDEX IF NOT EXISTS idx_scan_usage_created
  ON scan_usage (created_at);

ALTER TABLE scan_usage ENABLE ROW LEVEL SECURITY;

-- ---------------------------------------------------------------------------
-- 2. scan_requests
-- ---------------------------------------------------------------------------
-- identity is "u:<user_id>" or "t:<temporary_user_id>".
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS scan_requests (
  id         UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
  identity   TEXT        NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_scan_requests_identity_created
  ON scan_requests (identity, created_at);

ALTER TABLE scan_requests ENABLE ROW LEVEL SECURITY;

COMMIT;
