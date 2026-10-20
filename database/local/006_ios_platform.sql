-- Rebuild the local devices table so installations created by versions <= 0.5.2
-- accept the native iOS platform value. The migration runner temporarily
-- disables foreign-key enforcement while this table is replaced, then runs
-- foreign_key_check before committing.
CREATE TABLE devices_v6 (
  id TEXT PRIMARY KEY,
  label TEXT NOT NULL,
  platform TEXT NOT NULL CHECK (
    platform IN ('android', 'windows', 'ios', 'other')
  ),
  created_at_ms INTEGER NOT NULL,
  last_seen_at_ms INTEGER NOT NULL,
  revoked_at_ms INTEGER
);

INSERT INTO devices_v6 (
  id, label, platform, created_at_ms, last_seen_at_ms, revoked_at_ms
)
SELECT id, label, platform, created_at_ms, last_seen_at_ms, revoked_at_ms
FROM devices;

DROP TABLE devices;
ALTER TABLE devices_v6 RENAME TO devices;

PRAGMA user_version = 6;
