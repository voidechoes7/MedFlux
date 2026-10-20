#!/usr/bin/env python3
"""Generate a metadata-only integrity report for a legacy QBank package.

The script opens SQLite databases read-only and never emits question text,
answer text, explanations, note bodies, or user identifiers.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sqlite3
from collections import Counter
from dataclasses import asdict, dataclass
from html.parser import HTMLParser
from pathlib import Path
from typing import Iterable


EXPECTED_CONTENT_TABLES = {
    "Questions",
    "Answers",
    "Refs",
    "Subjects",
    "Systems",
    "SubjectsSystems",
}


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def connect_read_only(path: Path) -> sqlite3.Connection:
    return sqlite3.connect(f"file:{path.resolve()}?mode=ro", uri=True)


def scalar(connection: sqlite3.Connection, sql: str) -> int:
    value = connection.execute(sql).fetchone()
    if value is None:
        raise RuntimeError(f"Query produced no result: {sql}")
    return int(value[0])


class LinkCollector(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.references: list[str] = []
        self.active_content_attributes = 0
        self.active_content_tags = 0

    def handle_starttag(
        self, tag: str, attrs: list[tuple[str, str | None]]
    ) -> None:
        lowered_tag = tag.lower()
        if lowered_tag in {"script", "iframe", "object", "embed"}:
            self.active_content_tags += 1
        for key, value in attrs:
            lowered_key = key.lower()
            if lowered_key.startswith("on"):
                self.active_content_attributes += 1
            if lowered_key in {"src", "href", "poster"} and value:
                if "://" not in value and not value.startswith("data:"):
                    self.references.append(Path(value.split("?", 1)[0]).name)


@dataclass(frozen=True)
class ContentReport:
    database_sha256: str
    integrity_check: str
    user_version: int
    tables_present: list[str]
    missing_required_tables: list[str]
    question_count: int
    distinct_question_ids: int
    minimum_question_id: int | None
    maximum_question_id: int | None
    answer_count: int
    orphan_answer_count: int
    missing_correct_answer_count: int
    reference_count: int
    subject_count: int
    system_count: int
    subject_count_sum: int
    system_count_sum: int
    subject_system_count_sum: int
    parent_reference_count: int
    missing_parent_reference_count: int
    html_relative_reference_count: int
    inline_event_attribute_count: int
    active_content_tag_count: int
    media_directory_scanned: bool
    media_file_count: int | None
    media_reference_exact_matches: int | None
    media_reference_casefold_matches: int | None
    media_reference_missing_count: int | None
    unreferenced_media_count: int | None
    media_signature_mismatch_count: int | None
    media_signature_mismatches_by_kind: dict[str, int] | None
    blocking_errors: list[str]
    warnings: list[str]


def iter_html(connection: sqlite3.Connection) -> Iterable[str]:
    yield from (row[0] or "" for row in connection.execute("SELECT question FROM Questions"))
    yield from (
        row[0] or "" for row in connection.execute("SELECT explanation FROM Questions")
    )
    yield from (
        row[0] or "" for row in connection.execute("SELECT answerText FROM Answers")
    )


def inspect_content(content_db: Path, media_dir: Path | None) -> ContentReport:
    connection = connect_read_only(content_db)
    try:
        integrity = str(connection.execute("PRAGMA integrity_check").fetchone()[0])
        user_version = scalar(connection, "PRAGMA user_version")
        tables = sorted(
            row[0]
            for row in connection.execute(
                "SELECT name FROM sqlite_master WHERE type = 'table'"
            )
        )
        missing_tables = sorted(EXPECTED_CONTENT_TABLES.difference(tables))
        if missing_tables:
            return ContentReport(
                database_sha256=sha256_file(content_db),
                integrity_check=integrity,
                user_version=user_version,
                tables_present=tables,
                missing_required_tables=missing_tables,
                question_count=0,
                distinct_question_ids=0,
                minimum_question_id=None,
                maximum_question_id=None,
                answer_count=0,
                orphan_answer_count=0,
                missing_correct_answer_count=0,
                reference_count=0,
                subject_count=0,
                system_count=0,
                subject_count_sum=0,
                system_count_sum=0,
                subject_system_count_sum=0,
                parent_reference_count=0,
                missing_parent_reference_count=0,
                html_relative_reference_count=0,
                inline_event_attribute_count=0,
                active_content_tag_count=0,
                media_directory_scanned=False,
                media_file_count=None,
                media_reference_exact_matches=None,
                media_reference_casefold_matches=None,
                media_reference_missing_count=None,
                unreferenced_media_count=None,
                media_signature_mismatch_count=None,
                media_signature_mismatches_by_kind=None,
                blocking_errors=["Required content tables are missing."],
                warnings=[],
            )

        question_id_stats = connection.execute(
            "SELECT COUNT(*), COUNT(DISTINCT id), MIN(id), MAX(id) FROM Questions"
        ).fetchone()
        assert question_id_stats is not None

        collector = LinkCollector()
        for value in iter_html(connection):
            try:
                collector.feed(value)
            except Exception:
                # A malformed fragment is a warning handled by the renderer;
                # it must not reveal or abort metadata inspection.
                continue

        for media_name, other_media_names in connection.execute(
            "SELECT mediaName, otherMedias FROM Questions"
        ):
            if media_name and media_name.strip():
                collector.references.append(media_name.strip())
            for item in (other_media_names or "").split(","):
                if item.strip():
                    collector.references.append(item.strip())

        media_file_count: int | None = None
        exact_matches: int | None = None
        casefold_matches: int | None = None
        missing_media_count: int | None = None
        unreferenced_media_count: int | None = None
        signature_mismatch_count: int | None = None
        signature_mismatches_by_kind: dict[str, int] | None = None
        media_scanned = media_dir is not None
        if media_dir is not None:
            media_files = [item for item in media_dir.iterdir() if item.is_file()]
            names = [item.name for item in media_files]
            exact = set(names)
            folded = {name.casefold() for name in names}
            referenced_folded = {name.casefold() for name in collector.references}
            media_file_count = len(names)
            exact_matches = sum(name in exact for name in collector.references)
            casefold_matches = sum(
                name.casefold() in folded for name in collector.references
            )
            missing_media_count = sum(
                name.casefold() not in folded for name in collector.references
            )
            unreferenced_media_count = len(folded.difference(referenced_folded))
            mismatch_counter: Counter[str] = Counter()
            expected_mime = {
                ".jpg": "image/jpeg",
                ".jpeg": "image/jpeg",
                ".png": "image/png",
                ".gif": "image/gif",
                ".mp4": "video/mp4",
                ".mp3": "audio/mpeg",
            }
            for media_file in media_files:
                detected = detect_media_mime(media_file)
                expected = expected_mime.get(media_file.suffix.lower())
                if expected is not None and detected != expected:
                    mismatch_counter[f"{media_file.suffix.lower()}->{detected}"] += 1
            signature_mismatch_count = sum(mismatch_counter.values())
            signature_mismatches_by_kind = dict(sorted(mismatch_counter.items()))

        orphan_answers = scalar(
            connection,
            """
            SELECT COUNT(*) FROM Answers a
            LEFT JOIN Questions q ON q.id = a.qId
            WHERE q.id IS NULL
            """,
        )
        missing_correct = scalar(
            connection,
            """
            SELECT COUNT(*) FROM Questions q
            WHERE NOT EXISTS (
              SELECT 1 FROM Answers a
              WHERE a.qId = q.id AND a.answerId = q.corrAns
            )
            """,
        )
        missing_parent = scalar(
            connection,
            """
            SELECT COUNT(*) FROM Questions child
            WHERE child.parentQId <> 0
              AND NOT EXISTS (
                SELECT 1 FROM Questions parent WHERE parent.id = child.parentQId
              )
            """,
        )

        blocking: list[str] = []
        warnings: list[str] = []
        if integrity.lower() != "ok":
            blocking.append("SQLite integrity_check did not return ok.")
        if question_id_stats[0] != question_id_stats[1]:
            blocking.append("Question IDs are not unique.")
        if orphan_answers:
            blocking.append("Orphan answer rows were found.")
        if missing_correct:
            blocking.append("Questions without a matching correct answer were found.")
        if missing_parent:
            warnings.append("Some grouped questions reference an absent parent.")
        if collector.active_content_attributes or collector.active_content_tags:
            warnings.append("Imported HTML requires active-content sanitization.")
        if missing_media_count:
            warnings.append("Some relative HTML/media references do not resolve locally.")

        return ContentReport(
            database_sha256=sha256_file(content_db),
            integrity_check=integrity,
            user_version=user_version,
            tables_present=tables,
            missing_required_tables=missing_tables,
            question_count=int(question_id_stats[0]),
            distinct_question_ids=int(question_id_stats[1]),
            minimum_question_id=int(question_id_stats[2]),
            maximum_question_id=int(question_id_stats[3]),
            answer_count=scalar(connection, "SELECT COUNT(*) FROM Answers"),
            orphan_answer_count=orphan_answers,
            missing_correct_answer_count=missing_correct,
            reference_count=scalar(connection, "SELECT COUNT(*) FROM Refs"),
            subject_count=scalar(connection, "SELECT COUNT(*) FROM Subjects"),
            system_count=scalar(connection, "SELECT COUNT(*) FROM Systems"),
            subject_count_sum=scalar(connection, "SELECT COALESCE(SUM(count), 0) FROM Subjects"),
            system_count_sum=scalar(connection, "SELECT COALESCE(SUM(count), 0) FROM Systems"),
            subject_system_count_sum=scalar(
                connection, "SELECT COALESCE(SUM(count), 0) FROM SubjectsSystems"
            ),
            parent_reference_count=scalar(
                connection, "SELECT COUNT(*) FROM Questions WHERE parentQId <> 0"
            ),
            missing_parent_reference_count=missing_parent,
            html_relative_reference_count=len(collector.references),
            inline_event_attribute_count=collector.active_content_attributes,
            active_content_tag_count=collector.active_content_tags,
            media_directory_scanned=media_scanned,
            media_file_count=media_file_count,
            media_reference_exact_matches=exact_matches,
            media_reference_casefold_matches=casefold_matches,
            media_reference_missing_count=missing_media_count,
            unreferenced_media_count=unreferenced_media_count,
            media_signature_mismatch_count=signature_mismatch_count,
            media_signature_mismatches_by_kind=signature_mismatches_by_kind,
            blocking_errors=blocking,
            warnings=warnings,
        )
    finally:
        connection.close()


def detect_media_mime(path: Path) -> str:
    with path.open("rb") as handle:
        header = handle.read(16)
    if header.startswith(b"\xFF\xD8\xFF"):
        return "image/jpeg"
    if header.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if header.startswith((b"GIF87a", b"GIF89a")):
        return "image/gif"
    if len(header) >= 12 and header[4:8] == b"ftyp":
        return "video/mp4"
    if header.startswith(b"ID3") or (
        len(header) >= 2 and header[0] == 0xFF and header[1] & 0xE0 == 0xE0
    ):
        return "audio/mpeg"
    return "application/octet-stream"


def inspect_progress(progress_db: Path, content_db: Path) -> dict[str, object]:
    progress = connect_read_only(progress_db)
    content = connect_read_only(content_db)
    try:
        progress_ids = [
            int(row[0])
            for row in progress.execute("SELECT questionId FROM question_progress")
        ]
        placeholders = ",".join("?" for _ in progress_ids)
        resolved = 0
        if progress_ids:
            resolved = int(
                content.execute(
                    f"SELECT COUNT(*) FROM Questions WHERE id IN ({placeholders})",
                    progress_ids,
                ).fetchone()[0]
            )
        return {
            "database_sha256": sha256_file(progress_db),
            "integrity_check": progress.execute("PRAGMA integrity_check").fetchone()[0],
            "user_version": scalar(progress, "PRAGMA user_version"),
            "question_progress_rows": scalar(
                progress, "SELECT COUNT(*) FROM question_progress"
            ),
            "resolved_question_ids": resolved,
            "session_rows": scalar(progress, "SELECT COUNT(*) FROM sessions"),
            "note_rows": scalar(progress, "SELECT COUNT(*) FROM notes"),
            "highlight_rows": scalar(progress, "SELECT COUNT(*) FROM highlights"),
        }
    finally:
        progress.close()
        content.close()


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--content-db", type=Path, required=True)
    parser.add_argument("--media-dir", type=Path)
    parser.add_argument("--progress-db", type=Path)
    parser.add_argument("--output", type=Path)
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    report: dict[str, object] = {
        "format_version": 1,
        "content": asdict(inspect_content(args.content_db, args.media_dir)),
    }
    if args.progress_db:
        report["progress"] = inspect_progress(args.progress_db, args.content_db)
    rendered = json.dumps(report, indent=2, sort_keys=True)
    if args.output:
        args.output.write_text(rendered + os.linesep, encoding="utf-8")
    else:
        print(rendered)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
