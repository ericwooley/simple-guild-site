ALTER TABLE accounts ADD COLUMN IF NOT EXISTS profile_plug TEXT;
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS last_seen_at TIMESTAMPTZ;
CREATE INDEX IF NOT EXISTS idx_accounts_last_seen_at ON accounts (last_seen_at DESC NULLS LAST);
