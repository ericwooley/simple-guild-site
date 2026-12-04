-- Track when each bank item was first discovered so items without a donation log
-- start aging from the day/time they were discovered instead of resetting on every sync.
ALTER TABLE guild_bank_items
  ADD COLUMN IF NOT EXISTS first_seen_at TIMESTAMPTZ NOT NULL DEFAULT now();
