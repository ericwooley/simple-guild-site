ALTER TABLE guild_banks
  ADD COLUMN IF NOT EXISTS money_copper bigint;

CREATE TABLE IF NOT EXISTS guild_bank_value_snapshots (
  id text PRIMARY KEY,
  guild_id text NOT NULL REFERENCES guilds(id) ON DELETE CASCADE,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  cash_copper bigint NOT NULL DEFAULT 0,
  item_value_copper bigint NOT NULL DEFAULT 0,
  item_count integer NOT NULL DEFAULT 0,
  unique_item_count integer NOT NULL DEFAULT 0
);

CREATE INDEX IF NOT EXISTS idx_gb_value_snapshots_guild_time
  ON guild_bank_value_snapshots (guild_id, recorded_at ASC);
