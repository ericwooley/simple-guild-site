ALTER TABLE guilds
  ADD COLUMN IF NOT EXISTS recap_prefix text,
  ADD COLUMN IF NOT EXISTS recap_postfix text;
