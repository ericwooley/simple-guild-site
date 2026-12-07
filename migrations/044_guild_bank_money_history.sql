-- Support tab_id = 0 for the Guild Bank Money Log (gold deposits & withdrawals)
ALTER TABLE guild_bank_history_captures
  DROP CONSTRAINT IF EXISTS guild_bank_history_captures_tab_id_check;
ALTER TABLE guild_bank_history_captures
  ADD CONSTRAINT guild_bank_history_captures_tab_id_check CHECK (tab_id BETWEEN 0 AND 8);

ALTER TABLE guild_bank_history_entries
  DROP CONSTRAINT IF EXISTS guild_bank_history_entries_type_check;
ALTER TABLE guild_bank_history_entries
  ADD CONSTRAINT guild_bank_history_entries_type_check CHECK (type IN ('deposit','withdraw','move','money-deposit','money-withdraw','repair','buyTab'));

ALTER TABLE guild_bank_history_entries
  ALTER COLUMN item_id DROP NOT NULL,
  ALTER COLUMN item_name DROP NOT NULL;

ALTER TABLE guild_bank_history_entries
  DROP CONSTRAINT IF EXISTS guild_bank_history_entries_count_check;
ALTER TABLE guild_bank_history_entries
  ADD CONSTRAINT guild_bank_history_entries_count_check CHECK (count >= 0);

ALTER TABLE guild_bank_history_entries
  ADD COLUMN IF NOT EXISTS money_copper bigint NOT NULL DEFAULT 0;
