CREATE TABLE IF NOT EXISTS local_security (
  key TEXT PRIMARY KEY,
  value_json TEXT NOT NULL,
  updated_at_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS activation_cache (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  status TEXT NOT NULL CHECK (
    status IN ('not_configured', 'active', 'grace', 'revoked', 'expired')
  ),
  license_label TEXT,
  device_id TEXT,
  last_verified_at_ms INTEGER,
  next_verification_at_ms INTEGER,
  grace_ends_at_ms INTEGER,
  updated_at_ms INTEGER NOT NULL
);

INSERT OR IGNORE INTO activation_cache (id, status, updated_at_ms)
VALUES (1, 'not_configured', 0);

PRAGMA user_version = 3;
