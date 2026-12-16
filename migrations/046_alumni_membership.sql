-- Support Graduate / Alumni community membership so members who move their
-- characters to another guild keep Hub community access, primary character binding,
-- and account-wide honor history while losing guild-only and officer privileges.
ALTER TABLE memberships
  ADD COLUMN IF NOT EXISTS membership_status text NOT NULL DEFAULT 'guild'
    CHECK (membership_status IN ('guild', 'alumni'));

ALTER TABLE memberships
  ADD COLUMN IF NOT EXISTS graduated_at timestamptz;
