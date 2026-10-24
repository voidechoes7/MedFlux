#!/usr/bin/env python3
"""Read-only local media audit. Never exports question or answer text."""

import argparse
from collections import Counter
from html.parser import HTMLParser
import json
from pathlib import Path
import sqlite3
from urllib.parse import unquote, urlsplit

SUPPORTED = {".jpg", ".jpeg", ".png", ".gif", ".mp4", ".mp3"}


class ImageSources(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.sources = []

    def handle_starttag(self, tag, attrs):
        if tag.lower() == 'a':
            raw = dict(attrs).get('href', '')
            name = canonical_name(raw)
            if name is not None and Path(name).suffix in SUPPORTED:
                self.sources.append(raw)
            return
        if tag.lower() not in {"img", "source", "audio", "video"}:
            return
        attributes = dict(attrs)
        source = attributes.get("src") or attributes.get("data-src")
        if source:
            self.sources.append(source)


def canonical_name(raw):
    # NEO's existing import index matches case-insensitive basenames.
    parsed = urlsplit(raw.strip())
    if parsed.scheme or parsed.netloc or raw.lstrip().startswith("//"):
        return None
    name = Path(unquote(parsed.path).replace("\\", "/")).name
    if name in ("", ".", "..") or any(ord(char) < 32 for char in name):
        return None
    return name.casefold()


def referenced_names(connection):
    refs = Counter()
    unsafe = 0
    for stem, explanation, main, others in connection.execute(
        "SELECT question, explanation, mediaName, otherMedias FROM Questions"
    ):
        candidates = []
        for markup in (stem or "", explanation or ""):
            parser = ImageSources()
            parser.feed(markup)
            candidates.extend(parser.sources)
        if main:
            candidates.append(main)
        if others:
            candidates.extend(others.split(","))
        for raw in candidates:
            if not raw.strip():
                continue
            name = canonical_name(raw)
            if name is None:
                unsafe += 1
            else:
                refs[name] += 1
    for (html,) in connection.execute("SELECT answerText FROM Answers"):
        parser = ImageSources()
        parser.feed(html or "")
        for raw in parser.sources:
            name = canonical_name(raw)
            if name is None:
                unsafe += 1
            else:
                refs[name] += 1
    return refs, unsafe


def audit(db_path, media_path):
    if not db_path.is_file() or not media_path.is_dir():
        raise ValueError("Provide a readable db.db and extracted media directory.")
    database = sqlite3.connect(f"file:{db_path.resolve()}?mode=ro", uri=True)
    try:
        integrity = database.execute("PRAGMA quick_check").fetchone()[0]
        if integrity != "ok":
            raise ValueError("The source database failed SQLite quick_check.")
        questions = database.execute("SELECT count(*) FROM Questions").fetchone()[0]
        refs, unsafe = referenced_names(database)
    finally:
        database.close()

    files = Counter()
    extensions = Counter()
    bytes_total = 0
    for path in media_path.rglob("*"):
        if not path.is_file():
            continue
        files[path.name.casefold()] += 1
        extensions[path.suffix.lower()] += 1
        bytes_total += path.stat().st_size

    missing = {name for name in refs if name not in files}
    duplicated = {name for name, count in files.items() if count > 1}
    # Only counts are exported. File names, questions and answer text stay local.
    return {
        "sqlite_quick_check": integrity,
        "questions": questions,
        "media_files": sum(files.values()),
        "media_bytes": bytes_total,
        "media_extensions": dict(sorted(extensions.items())),
        "unsupported_media_files": sum(count for ext, count in extensions.items()
                                       if ext not in SUPPORTED),
        "unique_media_references": len(refs),
        "media_reference_occurrences": sum(refs.values()),
        "missing_unique_references": len(missing),
        "missing_reference_occurrences": sum(refs[name] for name in missing),
        "duplicate_casefolded_basenames": len(duplicated),
        "unsafe_or_remote_references": unsafe,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", type=Path, required=True)
    parser.add_argument("--media", type=Path, required=True)
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    report = json.dumps(audit(args.db, args.media), indent=2)
    if args.report:
        args.report.write_text(report + "\n", encoding="utf-8")
        print(f"Aggregate report written to {args.report}")
    else:
        print(report)


if __name__ == "__main__":
    main()

