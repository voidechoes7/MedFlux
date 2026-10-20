ALTER TABLE activation_cache ADD COLUMN license_id TEXT;

CREATE TABLE IF NOT EXISTS cloud_sync_state (
  key TEXT PRIMARY KEY,
  value_json TEXT NOT NULL,
  updated_at_ms INTEGER NOT NULL
);

PRAGMA user_version = 4;
