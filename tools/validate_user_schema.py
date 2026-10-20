#!/usr/bin/env python3
"""Exercise the NEO-QBANK user schema without reading QBank content."""

from __future__ import annotations

import json
import sqlite3
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


def main() -> None:
    with tempfile.NamedTemporaryFile(suffix=".db") as handle:
        connection = sqlite3.connect(handle.name)
        connection.execute("PRAGMA foreign_keys = ON")
        for migration in sorted((ROOT / "database" / "local").glob("[0-9][0-9][0-9]_*.sql")):
            connection.executescript(migration.read_text(encoding="utf-8"))
            version = connection.execute("PRAGMA user_version").fetchone()[0]
            connection.execute(
                "INSERT OR REPLACE INTO schema_migrations VALUES (?, ?, ?)",
                (version, 0, migration.name),
            )

        connection.execute(
            "INSERT INTO devices VALUES (?, ?, ?, ?, ?, NULL)",
            ("device-a", "test", "other", 1, 1),
        )
        connection.execute(
            "INSERT INTO devices VALUES (?, ?, ?, ?, ?, NULL)",
            ("device-ios", "iPhone", "ios", 1, 1),
        )
        connection.execute(
            "INSERT INTO content_packages VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            ("package-a", "step1", "test-v1", "a", "b", "/test", 2, 1, 1, "{}"),
        )
        connection.execute(
            "INSERT INTO sessions VALUES (?, ?, ?, ?, ?, ?, NULL, ?, ?, ?, ?, ?)",
            ("session-a", "tutor", "active", "{}", "package-a", 1, 0, 0, "device-a", 1, 1),
        )
        connection.executemany(
            "INSERT INTO session_questions(session_id, position, question_id) VALUES (?, ?, ?)",
            [("session-a", 0, 101), ("session-a", 1, 205)],
        )
        connection.execute(
            "INSERT INTO attempts VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            ("attempt-a", 101, "session-a", 2, 2, "correct", 2, 42, "device-a", 1, "test-v1"),
        )
        connection.execute(
            """
            INSERT INTO question_state(
              question_id, attempts, correct_count, last_answer_id, last_result,
              last_answered_at_ms, time_spent_seconds, updated_at_ms
            ) VALUES (?, 1, 1, ?, 'correct', ?, ?, ?)
            """,
            (101, 2, 2, 42, 2),
        )
        connection.execute(
            "UPDATE session_questions SET selected_answer_id = 2, result = 'correct', submitted_at_ms = 2 WHERE session_id = 'session-a' AND position = 0"
        )
        connection.execute(
            "INSERT INTO notes VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL)",
            ("note-a", 101, "Review mechanism", 1, 1, "device-a", 2, 2),
        )
        connection.execute(
            "INSERT INTO sync_outbox(event_id, entity_type, entity_id, operation, logical_clock, payload_json, created_at_ms) VALUES (?, ?, ?, ?, ?, ?, ?)",
            ("event-a", "attempt", "attempt-a", "append", 1, json.dumps({"question_id": 101}), 2),
        )
        connection.commit()

        assert connection.execute("PRAGMA integrity_check").fetchone()[0] == "ok"
        assert connection.execute("PRAGMA foreign_key_check").fetchall() == []
        assert connection.execute("SELECT COUNT(*) FROM attempts").fetchone()[0] == 1
        assert connection.execute("SELECT correct_count FROM question_state WHERE question_id = 101").fetchone()[0] == 1
        assert connection.execute("SELECT COUNT(*) FROM sync_outbox").fetchone()[0] == 1
        assert connection.execute("PRAGMA user_version").fetchone()[0] == 6
        assert connection.execute(
            "SELECT platform FROM devices WHERE id = 'device-ios'"
        ).fetchone() == ("ios",)
        print("NEO-QBANK user schema lifecycle: ok")


if __name__ == "__main__":
    main()
