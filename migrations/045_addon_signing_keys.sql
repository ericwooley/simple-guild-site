CREATE TABLE IF NOT EXISTS addon_signing_keys (
  id text PRIMARY KEY,
  public_modulus_b64url text NOT NULL,
  public_exponent integer NOT NULL DEFAULT 65537,
  private_key_pem text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  active boolean NOT NULL DEFAULT true
);

CREATE TABLE IF NOT EXISTS guild_addon_snapshots (
  guild_id text PRIMARY KEY REFERENCES guilds(id) ON DELETE CASCADE,
  content_hash text NOT NULL,
  updated_at bigint NOT NULL,
  key_id text NOT NULL,
  manifest text NOT NULL,
  signature text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
