ALTER TABLE activation_cache RENAME TO activation_cache_v4;

CREATE TABLE activation_cache (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  status TEXT NOT NULL CHECK (
    status IN (
      'not_configured', 'active', 'grace', 'suspended', 'revoked', 'expired'
    )
  ),
  license_id TEXT,
  license_label TEXT,
  device_id TEXT,
  last_verified_at_ms INTEGER,
  next_verification_at_ms INTEGER,
  grace_ends_at_ms INTEGER,
  updated_at_ms INTEGER NOT NULL
);

INSERT INTO activation_cache (
  id, status, license_id, license_label, device_id, last_verified_at_ms,
  next_verification_at_ms, grace_ends_at_ms, updated_at_ms
)
SELECT id, status, license_id, license_label, device_id, last_verified_at_ms,
       next_verification_at_ms, grace_ends_at_ms, updated_at_ms
FROM activation_cache_v4;

DROP TABLE activation_cache_v4;

PRAGMA user_version = 5;
