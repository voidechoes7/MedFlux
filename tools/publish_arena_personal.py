#!/usr/bin/env python3
"""Verify the private R2 corpus and atomically register it in QYNX."""

import argparse
import json
import os
from pathlib import Path

import psycopg

from upload_arena_personal import VERSION, upload


def publish(root):
    manifest = json.loads((root / "catalog.json").read_text())
    rows = [json.loads(line) for line in (root / "questions.ndjson").read_text().splitlines()]
    collections = [row for row in manifest["collections"] if manifest["counts"].get(row["id"])]
    for row in collections:
        if row["kind"] == "assessment" and manifest["rejectedCounts"].get(row["id"], 0):
            row["title"] = row["title"][:90] + " (partial)"
    allowed = {row["id"] for row in collections}
    if any(not row["id"].startswith("arena-") or not row["owner_only"] for row in collections):
        raise ValueError("This import is limited to personal collections.")
    if any(row["published"] or row["content_version"] != VERSION
           or row["collection_id"] not in allowed for row in rows):
        raise ValueError("Unexpected question scope.")
    dsn = os.environ.get("QYNX_CATALOG_DSN")
    if not dsn:
        raise ValueError("Missing QYNX catalog database connection.")
    # Every referenced object and checksum must be verified before any catalog
    # row becomes available. The uploader is safe to resume after interruption.
    upload(root)
    with psycopg.connect(dsn) as database, database.cursor() as cursor:
        cursor.execute("select pg_advisory_xact_lock(662833204)")
        for kind in ("subjects", "systems"):
            statement = {
                "subjects": "insert into public.qynx_catalog_subjects values (%(id)s,%(name)s,0) on conflict do nothing",
                "systems": "insert into public.qynx_catalog_systems values (%(id)s,%(name)s,0) on conflict do nothing",
            }[kind]
            cursor.executemany(statement, manifest[kind])
        cursor.executemany("""
            insert into public.qynx_collections (id,exam,title,kind,owner_only,published)
            values (%(id)s,%(exam)s,%(title)s,%(kind)s,true,false)
            on conflict (id) do nothing
        """, collections)
        cursor.executemany("""
            insert into public.qynx_catalog_questions
              (id,subject_id,system_id,r2_object_key,content_version,published,source_id,collection_id,collection_position)
            values (%(id)s,%(subject_id)s,%(system_id)s,%(r2_object_key)s,%(content_version)s,
                    false,%(source_id)s,%(collection_id)s,%(collection_position)s)
            on conflict (id) do nothing
        """, rows)
        cursor.execute("""
            select c.id,c.owner_only,count(q.id)
            from public.qynx_collections c
            join public.qynx_catalog_questions q on q.collection_id=c.id
            where c.id=any(%s) and q.content_version=%s
            group by c.id,c.owner_only
        """, (sorted(allowed), VERSION))
        current = {key: count if personal else -1 for key, personal, count in cursor}
        if current != manifest["counts"]:
            raise ValueError("Database counts or visibility do not match the staged catalog.")
        cursor.execute("""
            update public.qynx_catalog_questions set published=true
            where collection_id=any(%s) and content_version=%s
        """, (sorted(allowed), VERSION))
        cursor.execute("update public.qynx_collections set published=true where id=any(%s) and owner_only",
                       (sorted(allowed),))
    print(f"Published {len(rows)} verified questions in {len(allowed)} owner-only collections.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("staging", type=Path)
    publish(parser.parse_args().staging)
