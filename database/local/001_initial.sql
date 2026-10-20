PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS schema_migrations (
  version INTEGER PRIMARY KEY,
  applied_at_ms INTEGER NOT NULL,
  checksum TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS local_profile (
  id TEXT PRIMARY KEY,
  display_name TEXT,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS devices (
  id TEXT PRIMARY KEY,
  label TEXT NOT NULL,
  platform TEXT NOT NULL CHECK (platform IN ('android', 'windows', 'ios', 'other')),
  created_at_ms INTEGER NOT NULL,
  last_seen_at_ms INTEGER NOT NULL,
  revoked_at_ms INTEGER
);

CREATE TABLE IF NOT EXISTS content_packages (
  package_id TEXT PRIMARY KEY,
  content_kind TEXT NOT NULL,
  content_version TEXT NOT NULL,
  source_sha256 TEXT NOT NULL,
  manifest_sha256 TEXT NOT NULL,
  installed_path TEXT NOT NULL,
  question_count INTEGER NOT NULL CHECK (question_count >= 0),
  installed_at_ms INTEGER NOT NULL,
  active INTEGER NOT NULL DEFAULT 0 CHECK (active IN (0, 1)),
  validation_report_json TEXT NOT NULL
);

CREATE UNIQUE INDEX IF NOT EXISTS one_active_content_kind
  ON content_packages(content_kind) WHERE active = 1;

CREATE TABLE IF NOT EXISTS sessions (
  id TEXT PRIMARY KEY,
  mode TEXT NOT NULL CHECK (mode IN ('tutor', 'test')),
  status TEXT NOT NULL CHECK (status IN ('active', 'paused', 'completed', 'abandoned')),
  filter_json TEXT NOT NULL,
  content_package_id TEXT NOT NULL,
  started_at_ms INTEGER NOT NULL,
  ended_at_ms INTEGER,
  elapsed_seconds INTEGER NOT NULL DEFAULT 0 CHECK (elapsed_seconds >= 0),
  current_position INTEGER NOT NULL DEFAULT 0 CHECK (current_position >= 0),
  device_id TEXT NOT NULL,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  FOREIGN KEY (content_package_id) REFERENCES content_packages(package_id),
  FOREIGN KEY (device_id) REFERENCES devices(id)
);

CREATE TABLE IF NOT EXISTS session_questions (
  session_id TEXT NOT NULL,
  position INTEGER NOT NULL CHECK (position >= 0),
  question_id INTEGER NOT NULL,
  selected_answer_id INTEGER,
  result TEXT CHECK (result IS NULL OR result IN ('correct', 'incorrect', 'omitted')),
  time_spent_seconds INTEGER NOT NULL DEFAULT 0 CHECK (time_spent_seconds >= 0),
  marked_snapshot INTEGER NOT NULL DEFAULT 0 CHECK (marked_snapshot IN (0, 1)),
  submitted_at_ms INTEGER,
  PRIMARY KEY (session_id, position),
  UNIQUE (session_id, question_id),
  FOREIGN KEY (session_id) REFERENCES sessions(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS attempts (
  id TEXT PRIMARY KEY,
  question_id INTEGER NOT NULL,
  session_id TEXT,
  selected_answer_id INTEGER,
  correct_answer_id INTEGER NOT NULL,
  result TEXT NOT NULL CHECK (result IN ('correct', 'incorrect', 'omitted')),
  answered_at_ms INTEGER NOT NULL,
  time_spent_seconds INTEGER NOT NULL DEFAULT 0 CHECK (time_spent_seconds >= 0),
  origin_device_id TEXT NOT NULL,
  origin_sequence INTEGER NOT NULL CHECK (origin_sequence > 0),
  content_version TEXT NOT NULL,
  UNIQUE (origin_device_id, origin_sequence),
  FOREIGN KEY (session_id) REFERENCES sessions(id),
  FOREIGN KEY (origin_device_id) REFERENCES devices(id)
);

CREATE INDEX IF NOT EXISTS attempts_question_time
  ON attempts(question_id, answered_at_ms DESC);
CREATE INDEX IF NOT EXISTS attempts_session
  ON attempts(session_id, answered_at_ms);

CREATE TABLE IF NOT EXISTS question_state (
  question_id INTEGER PRIMARY KEY,
  attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  correct_count INTEGER NOT NULL DEFAULT 0 CHECK (correct_count >= 0),
  incorrect_count INTEGER NOT NULL DEFAULT 0 CHECK (incorrect_count >= 0),
  omitted_count INTEGER NOT NULL DEFAULT 0 CHECK (omitted_count >= 0),
  last_answer_id INTEGER,
  last_result TEXT CHECK (last_result IS NULL OR last_result IN ('correct', 'incorrect', 'omitted')),
  last_answered_at_ms INTEGER,
  time_spent_seconds INTEGER NOT NULL DEFAULT 0 CHECK (time_spent_seconds >= 0),
  marked INTEGER NOT NULL DEFAULT 0 CHECK (marked IN (0, 1)),
  marked_clock INTEGER NOT NULL DEFAULT 0,
  marked_device_id TEXT,
  updated_at_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS notes (
  id TEXT PRIMARY KEY,
  question_id INTEGER NOT NULL,
  body TEXT NOT NULL,
  revision INTEGER NOT NULL DEFAULT 1 CHECK (revision > 0),
  logical_clock INTEGER NOT NULL,
  device_id TEXT NOT NULL,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  UNIQUE (question_id),
  FOREIGN KEY (device_id) REFERENCES devices(id)
);

CREATE TABLE IF NOT EXISTS highlights (
  id TEXT PRIMARY KEY,
  question_id INTEGER NOT NULL,
  field TEXT NOT NULL CHECK (field IN ('question', 'explanation')),
  start_offset INTEGER NOT NULL CHECK (start_offset >= 0),
  end_offset INTEGER NOT NULL CHECK (end_offset > start_offset),
  selected_text_hash TEXT NOT NULL,
  color_argb INTEGER NOT NULL,
  logical_clock INTEGER NOT NULL,
  device_id TEXT NOT NULL,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER,
  FOREIGN KEY (device_id) REFERENCES devices(id)
);

CREATE INDEX IF NOT EXISTS highlights_question
  ON highlights(question_id, field) WHERE deleted_at_ms IS NULL;

CREATE TABLE IF NOT EXISTS settings (
  key TEXT PRIMARY KEY,
  value_json TEXT NOT NULL,
  logical_clock INTEGER NOT NULL,
  device_id TEXT NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  FOREIGN KEY (device_id) REFERENCES devices(id)
);

CREATE TABLE IF NOT EXISTS sync_outbox (
  event_id TEXT PRIMARY KEY,
  entity_type TEXT NOT NULL,
  entity_id TEXT NOT NULL,
  operation TEXT NOT NULL CHECK (operation IN ('upsert', 'delete', 'append')),
  logical_clock INTEGER NOT NULL,
  payload_json TEXT NOT NULL,
  created_at_ms INTEGER NOT NULL,
  attempt_count INTEGER NOT NULL DEFAULT 0,
  next_attempt_at_ms INTEGER NOT NULL DEFAULT 0,
  uploaded_at_ms INTEGER
);

CREATE INDEX IF NOT EXISTS sync_outbox_pending
  ON sync_outbox(uploaded_at_ms, next_attempt_at_ms, created_at_ms);

CREATE TABLE IF NOT EXISTS sync_checkpoint (
  remote_event_id TEXT PRIMARY KEY,
  applied_at_ms INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS app_counters (
  key TEXT PRIMARY KEY,
  value INTEGER NOT NULL CHECK (value >= 0)
);

PRAGMA user_version = 1;
