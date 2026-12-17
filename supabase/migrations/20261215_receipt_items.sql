-- =============================================================================
-- Migration: Receipt scan item tables (mirrors local schema v27)
-- =============================================================================
-- Local counterpart: AppDatabase.schemaVersion 26 -> 27, which adds
-- item_names, transaction_items, item_aliases, item_comparisons and
-- transactions.receipt_photo_path / store_name.
--
-- Run order: after 20260915_investment_snapshot_wallet_link.sql.
-- Idempotent: IF NOT EXISTS / pg_policies guards throughout.
--
-- IMPORTANT - run this BEFORE shipping any app build that syncs these tables
-- or sends receipt_photo_path / store_name in the transactions upsert.
--
-- ASSUMPTION: profiles/transactions use UUID primary keys (see
-- 20260824_debt_transaction_link.sql). RLS scopes through profiles.user_id.
-- =============================================================================

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. item_names
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS item_names (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id      UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  name            TEXT NOT NULL CHECK (char_length(name) BETWEEN 1 AND 150),
  normalized_name TEXT NOT NULL,
  default_unit    TEXT,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_item_names_profile ON item_names(profile_id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_item_names_profile_norm
  ON item_names(profile_id, normalized_name);

CREATE OR REPLACE TRIGGER item_names_updated_at
  BEFORE UPDATE ON item_names
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

-- ---------------------------------------------------------------------------
-- 2. transaction_items
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS transaction_items (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id     UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  transaction_id UUID NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
  item_name_id   UUID NOT NULL REFERENCES item_names(id) ON DELETE CASCADE,
  raw_text       TEXT NOT NULL,
  quantity       DOUBLE PRECISION NOT NULL,
  unit           TEXT,
  unit_price     DOUBLE PRECISION NOT NULL,
  line_total     DOUBLE PRECISION NOT NULL,
  sort_order     INTEGER NOT NULL DEFAULT 0,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_transaction_items_profile ON transaction_items(profile_id);
CREATE INDEX IF NOT EXISTS idx_transaction_items_transaction ON transaction_items(transaction_id);
CREATE INDEX IF NOT EXISTS idx_transaction_items_item_name ON transaction_items(item_name_id);

CREATE OR REPLACE TRIGGER transaction_items_updated_at
  BEFORE UPDATE ON transaction_items
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

-- ---------------------------------------------------------------------------
-- 3. item_aliases
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS item_aliases (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id   UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  store_key    TEXT NOT NULL,
  raw_key      TEXT NOT NULL,
  item_name_id UUID NOT NULL REFERENCES item_names(id) ON DELETE CASCADE,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_item_aliases_profile ON item_aliases(profile_id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_item_aliases_profile_store_raw
  ON item_aliases(profile_id, store_key, raw_key);

CREATE OR REPLACE TRIGGER item_aliases_updated_at
  BEFORE UPDATE ON item_aliases
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

-- ---------------------------------------------------------------------------
-- 4. item_comparisons
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS item_comparisons (
  id                    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  profile_id            UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  anchor_item_name_id   UUID NOT NULL REFERENCES item_names(id) ON DELETE CASCADE,
  compared_item_name_id UUID NOT NULL REFERENCES item_names(id) ON DELETE CASCADE,
  sort_order            INTEGER NOT NULL DEFAULT 0,
  created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at            TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_item_comparisons_profile ON item_comparisons(profile_id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_item_comparisons_pair
  ON item_comparisons(anchor_item_name_id, compared_item_name_id);

CREATE OR REPLACE TRIGGER item_comparisons_updated_at
  BEFORE UPDATE ON item_comparisons
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

-- ---------------------------------------------------------------------------
-- 5. transactions columns
-- ---------------------------------------------------------------------------
ALTER TABLE transactions
  ADD COLUMN IF NOT EXISTS receipt_photo_path TEXT,
  ADD COLUMN IF NOT EXISTS store_name TEXT;

-- ---------------------------------------------------------------------------
-- 6. RLS (profile-scoped, same pattern as debts_own_profile)
-- ---------------------------------------------------------------------------
ALTER TABLE item_names        ENABLE ROW LEVEL SECURITY;
ALTER TABLE transaction_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE item_aliases      ENABLE ROW LEVEL SECURITY;
ALTER TABLE item_comparisons  ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE
  t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['item_names','transaction_items','item_aliases','item_comparisons']
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_policies WHERE tablename = t AND policyname = t || '_own_profile'
    ) THEN
      EXECUTE format(
        'CREATE POLICY %I ON %I FOR ALL TO authenticated '
        'USING (profile_id IN (SELECT id FROM profiles WHERE user_id = auth.uid())) '
        'WITH CHECK (profile_id IN (SELECT id FROM profiles WHERE user_id = auth.uid()))',
        t || '_own_profile', t);
    END IF;
  END LOOP;
END $$;

COMMIT;
