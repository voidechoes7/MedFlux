CREATE TABLE IF NOT EXISTS medical_answer_review (
  question_id INTEGER PRIMARY KEY,
  status TEXT NOT NULL DEFAULT 'unreviewed'
    CHECK (status IN ('unreviewed', 'verified', 'flagged')),
  rationale TEXT,
  sources_json TEXT NOT NULL DEFAULT '[]',
  reviewer TEXT,
  reviewed_at_ms INTEGER,
  updated_at_ms INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS medical_answer_review_status
  ON medical_answer_review(status, updated_at_ms DESC);

CREATE TABLE IF NOT EXISTS content_validation_events (
  id TEXT PRIMARY KEY,
  package_id TEXT NOT NULL,
  validation_kind TEXT NOT NULL,
  result TEXT NOT NULL CHECK (result IN ('passed', 'warning', 'failed')),
  report_json TEXT NOT NULL,
  created_at_ms INTEGER NOT NULL,
  FOREIGN KEY (package_id) REFERENCES content_packages(package_id)
);

PRAGMA user_version = 2;
