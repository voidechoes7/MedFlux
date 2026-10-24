#!/usr/bin/env python3
"""Convert a local SQLite QBank package into private per-item R2 objects.

This script runs on the owner's computer. It never uploads content, prints
question text or writes questions to GitHub. The output directory is private.
"""

import argparse
from collections import Counter, defaultdict
import csv
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sqlite3
import uuid
import zipfile

from audit_qynx_media import ImageSources, canonical_name, referenced_names
from media_roles import roles
from media_links import rewrite_media_links

MIME = {
    "jpeg": ("image/jpeg", ".jpg"),
    "png": ("image/png", ".png"),
    "gif": ("image/gif", ".gif"),
    "mp4": ("video/mp4", ".mp4"),
    "mp3": ("audio/mpeg", ".mp3"),
}
MEDIA_TAG = re.compile(
    r'(?is)(<\s*(?:img|source|video|audio)\b[^>]*?\b(?:src|data-src)\s*=\s*)'
    r'(?P<quote>["\x27])(?P<value>.*?)(?P=quote)'
)


def detected_type(head):
    if head.startswith(b"\xff\xd8\xff"):
        return "jpeg"
    if head.startswith(b"\x89PNG\r\n\x1a\n"):
        return "png"
    if head.startswith((b"GIF87a", b"GIF89a")):
        return "gif"
    if len(head) >= 8 and head[4:8] == b"ftyp":
        return "mp4"
    if head.startswith(b"ID3") or (
        len(head) > 1 and head[0] == 0xFF and head[1] & 0xE0 == 0xE0
    ):
        return "mp3"
    return None


def media_index(media_path):
    """Return lowercased basenames -> archive member or local Path."""
    index = {}
    if media_path.is_dir():
        sources = [p for p in media_path.rglob("*") if p.is_file()]
        entries = [(p.name, p) for p in sources]
        archive = None
    else:
        archive = zipfile.ZipFile(media_path)
        entries = [(Path(i.filename).name, i) for i in archive.infolist()
                   if not i.is_dir()]
        for _, info in entries:
            parts = Path(info.filename.replace("\\", "/")).parts
            if info.filename.startswith("/") or ".." in parts or ":" in parts[0]:
                archive.close()
                raise ValueError("Archive contains an unsafe path.")
            if info.flag_bits & 1:
                archive.close()
                raise ValueError("Archive contains an encrypted member.")
    try:
        for name, source in entries:
            key = name.casefold()
            if key in index:
                raise ValueError("Media contains duplicate case-insensitive basenames.")
            index[key] = source
        return archive, index
    except Exception:
        if archive:
            archive.close()
        raise


def copy_media(archive, source, target):
    if archive:
        reader = archive.open(source)
    else:
        reader = source.open("rb")
    with reader, target.open("wb") as writer:
        header = reader.read(16)
        writer.write(header)
        shutil.copyfileobj(reader, writer, length=1024 * 1024)
    return header


def rewrite_html(markup, media_ids):
    def replace(match):
        name = canonical_name(match.group("value"))
        if name is None or name not in media_ids:
            raise ValueError("A question references unavailable or external media.")
        return (match.group(1) + match.group("quote") +
                "qynx-media:" + media_ids[name] + match.group("quote"))
    return rewrite_media_links(MEDIA_TAG.sub(replace, markup or ""), media_ids)


def write_json(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")),
                    encoding="utf-8")


def write_csv(path, fields, rows):
    with path.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)


def prepare(db_path, media_path, target, version, previous_manifest=None):
    if target.exists():
        raise ValueError("Output exists; select a new, private empty destination.")
    if not db_path.is_file() or not media_path.exists():
        raise ValueError("Source database or media is missing.")
    conn = sqlite3.connect(f"file:{db_path.resolve()}?mode=ro", uri=True)
    conn.row_factory = sqlite3.Row
    archive = None
    if previous_manifest:
        prior = json.loads(previous_manifest.read_text(encoding="utf-8"))
        if prior.get("format") != "qynx-private-content-v1":
            raise ValueError("Previous manifest has an unknown format.")
        namespace = uuid.UUID(prior["idNamespace"])
    else:
        namespace = uuid.uuid4()
    temp = target.with_name(target.name + ".staging-" + uuid.uuid4().hex)
    try:
        if conn.execute("PRAGMA quick_check").fetchone()[0] != "ok":
            raise ValueError("Database integrity check failed.")
        refs, unsafe = referenced_names(conn)
        if unsafe:
            raise ValueError("The database contains external or unsafe media references.")
        archive, sources = media_index(media_path)
        if set(refs) != set(sources):
            raise ValueError("The media files and SQLite references do not match exactly.")
        os.mkdir(temp, mode=0o700)
        r2 = temp / "r2" / "private" / f"v{version}"
        (r2 / "media").mkdir(parents=True)
        (r2 / "questions").mkdir(parents=True)
        mismatched_ext = Counter()
        media_ids = {name: str(uuid.uuid5(namespace, "media:" + name))
                     for name in sorted(refs)}
        media_meta = {}
        for name, media_id in media_ids.items():
            source = sources[name]
            # Check the source's magic before choosing the object extension.
            if archive:
                with archive.open(source) as reader:
                    head = reader.read(16)
            else:
                with source.open("rb") as reader:
                    head = reader.read(16)
            media_type = detected_type(head)
            if media_type is None:
                raise ValueError("Unsupported or unrecognized media signature.")
            mime, extension = MIME[media_type]
            if Path(name).suffix.lower() != extension and not (
                Path(name).suffix.lower() == ".jpeg" and extension == ".jpg"
            ):
                mismatched_ext[Path(name).suffix.lower()] += 1
            object_key = f"private/v{version}/media/{media_id}{extension}"
            destination = r2 / "media" / f"{media_id}{extension}"
            copy_media(archive, source, destination)
            media_meta[name] = {"id": media_id, "key": object_key, "mime": mime}

        question_rows = list(conn.execute(
            "SELECT id, question, explanation, corrAns, subId, sysId, title, "
            "questionType, questionFormatType, mediaName, otherMedias, parentQId "
            "FROM Questions ORDER BY id"
        ))
        question_ids = {row["id"]: str(uuid.uuid5(namespace,
                         "question:" + str(row["id"]))) for row in question_rows}
        answers = defaultdict(list)
        for row in conn.execute(
            "SELECT qId, answerId, answerText, correctPercentage "
            "FROM Answers ORDER BY id"
        ):
            answers[row["qId"]].append(row)
        citations = defaultdict(list)
        for row in conn.execute(
            "SELECT qId, refTitle, refLink, refType FROM Refs ORDER BY id"
        ):
            citations[row["qId"]].append({
                "title": row["refTitle"],
                "link": row["refLink"],
                "type": row["refType"],
            })
        question_catalog = []
        subject_count, system_count = Counter(), Counter()
        orphan_parent_links = 0
        for row in question_rows:
            source_id = row["id"]
            question_id = question_ids[source_id]
            used_media = set()
            for html in (row["question"], row["explanation"],
                         *(answer["answerText"] for answer in answers[source_id])):
                parser = ImageSources()
                parser.feed(html or "")
                for raw in parser.sources:
                    name = canonical_name(raw)
                    if name is None or name not in media_ids:
                        raise ValueError("A question references missing media.")
                    used_media.add(name)
            choices = [{
                "id": answer["answerId"],
                "html": rewrite_html(answer["answerText"], media_ids),
                "correctPercentage": answer["correctPercentage"],
            } for answer in answers[source_id]]
            if sum(choice["id"] == row["corrAns"] for choice in choices) != 1:
                raise ValueError("A question has an invalid correct answer.")
            main = (row["mediaName"] or "").strip()
            others = [v.strip() for v in (row["otherMedias"] or "").split(",")
                      if v.strip()]
            attached = [main] if main else []
            attached.extend(others)
            attached_ids = []
            for raw in attached:
                name = canonical_name(raw)
                if name is None or name not in media_ids:
                    raise ValueError("A question has a missing attached media file.")
                attached_ids.append(media_ids[name])
                used_media.add(name)
            parent = row["parentQId"]
            if parent and parent not in question_ids:
                orphan_parent_links += 1
            # This private object includes the solution. Worker responses must
            # strip it until the current mode permits an answer reveal.
            content = {
                "id": question_id,
                "title": row["title"],
                "stemHtml": rewrite_html(row["question"], media_ids),
                "choices": choices,
                "correctAnswerId": row["corrAns"],
                "explanationHtml": rewrite_html(row["explanation"], media_ids),
                "references": citations[source_id],
                "media": [media_meta[name] for name in sorted(used_media)],
                **roles(row["mediaName"], row["otherMedias"], row["question"],
                        [answer["answerText"] for answer in answers[source_id]], media_ids),
                "parentQuestionId": question_ids.get(parent),
                "questionType": row["questionType"],
                "questionFormatType": row["questionFormatType"],
            }
            object_key = f"private/v{version}/questions/{question_id}.json"
            write_json(r2 / "questions" / f"{question_id}.json", content)
            subject_count[row["subId"]] += 1
            system_count[row["sysId"]] += 1
            question_catalog.append({
                "id": question_id,
                "subject_id": row["subId"],
                "system_id": row["sysId"],
                "r2_object_key": object_key,
                "content_version": version,
                "published": "false",
            })
        write_csv(temp / "catalog_questions.private.csv",
                  list(question_catalog[0]), question_catalog)
        write_csv(temp / "catalog_subjects.private.csv",
                  ["id", "name", "question_count"], [{
                      "id": row["id"], "name": row["name"],
                      "question_count": subject_count[row["id"]],
                  } for row in conn.execute("SELECT id, name FROM Subjects ORDER BY id")])
        write_csv(temp / "catalog_systems.private.csv",
                  ["id", "name", "question_count"], [{
                      "id": row["id"], "name": row["name"],
                      "question_count": system_count[row["id"]],
                  } for row in conn.execute("SELECT id, name FROM Systems ORDER BY id")])
        digest = hashlib.sha256()
        with db_path.open("rb") as source:
            for chunk in iter(lambda: source.read(1024 * 1024), b""):
                digest.update(chunk)
        write_json(temp / "manifest.private.json", {
            "format": "qynx-private-content-v1",
            "sourceSha256": digest.hexdigest(),
            "idNamespace": str(namespace),
            "version": version,
            "questions": len(question_catalog),
            "media": len(media_ids),
            "mediaSignatureMismatches": dict(mismatched_ext),
            "orphanParentLinks": orphan_parent_links,
            "r2Prefix": f"private/v{version}/",
        })
        os.replace(temp, target)
        return {
            "questions": len(question_catalog),
            "media": len(media_ids),
            "signature_mismatches": dict(mismatched_ext),
            "orphan_parent_links": orphan_parent_links,
            "r2_objects": len(question_catalog) + len(media_ids),
        }
    finally:
        if archive:
            archive.close()
        conn.close()
        if temp.exists():
            shutil.rmtree(temp)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", type=Path, required=True)
    parser.add_argument("--media", type=Path, required=True,
                        help="Extracted media directory or a complete .zip")
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--version", type=int, default=1)
    parser.add_argument("--previous-manifest", type=Path,
                        help="Use the previous private manifest to preserve progress IDs")
    args = parser.parse_args()
    if args.version < 1:
        parser.error("Version must be a positive integer.")
    print(json.dumps(prepare(args.db, args.media, args.out, args.version,
                             args.previous_manifest), indent=2))


if __name__ == "__main__":
    main()

