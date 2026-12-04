#!/usr/bin/env python3
"""Verify collection/source alignment and fully decode the staged exhibits."""

import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
import gzip
import hashlib
from html import unescape
import json
from pathlib import Path
import re
import subprocess
import uuid
from zipfile import ZipFile

from PIL import Image

from prepare_arena_personal import NAMESPACE, ROOT, STEPS


def load_source(apk):
    with ZipFile(apk) as archive:
        for step_index, (step, exam) in enumerate(STEPS):
            prefix = ROOT + step + "/"
            meta = archive.read(prefix + "index.html").decode()
            cfg = json.loads(re.search(r'<script id="cfg" type="application/json">([\s\S]*?)</script>', meta)[1])
            ids = set()
            for path in archive.namelist():
                if re.fullmatch(re.escape(prefix) + r'data/d[^/]+\.bin', path):
                    with archive.open(path) as stream, gzip.GzipFile(fileobj=stream) as chunk:
                        ids.update(json.load(chunk))
            if ids != set(map(str, cfg["q"]["id"])):
                raise ValueError("Source question index is inconsistent.")
            yield step_index, exam, cfg


def content_fingerprint(obj):
    def normalize(value):
        text = re.sub(r"<[^>]+>", " ", value)
        return " ".join(unescape(text).casefold().split())
    # Include the complete option set and any inline/attached stem exhibit.
    stem = normalize(obj["stemHtml"])
    if len(stem) < 30 or obj.get("parentQuestionId"):
        return None
    options = sorted(normalize(x["html"]) for x in obj["choices"])
    media = sorted(set(re.findall(r"qynx-media:([a-f0-9-]{36})", obj["stemHtml"]))
                   | set(obj["attachedMediaIds"]))
    return hashlib.sha256(json.dumps([stem, options, media]).encode()).hexdigest()


def verify_media(entry):
    path, mime = entry
    if mime == "image/webp":
        with Image.open(path) as image:
            if image.format != "WEBP" or min(image.size) <= 0:
                raise ValueError("Invalid WebP exhibit.")
            image.load()
    elif mime in ("audio/mpeg", "video/mp4"):
        output = subprocess.run(
            ["ffprobe", "-v", "error", "-show_entries", "stream=codec_type,codec_name",
             "-of", "json", str(path)], check=True, capture_output=True, text=True)
        streams = json.loads(output.stdout)["streams"]
        expected = "video" if mime == "video/mp4" else "audio"
        if not any(s["codec_type"] == expected for s in streams):
            raise ValueError("Media stream type mismatch.")
        subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-i", str(path), "-f", "null", "-"],
                       check=True, capture_output=True)
    else:
        raise ValueError("Unsupported media type.")
    return mime


def audit(apk, staging, duplicates_output=None):
    manifest = json.loads((staging / "catalog.json").read_text())
    with apk.open("rb") as file:
        if hashlib.file_digest(file, "sha256").hexdigest() != manifest["sourceSha256"]:
            raise ValueError("The staged catalog references a different APK.")
    sources = {exam: (step_index, cfg) for step_index, exam, cfg in load_source(apk)}
    collections = {entry["id"]: entry for entry in manifest["collections"]}
    ordinals = {}
    for exam, (_, cfg) in sources.items():
        counts = Counter()
        for index, bank in enumerate(cfg["q"]["bank"]):
            ordinals[exam, index] = counts[bank]
            counts[bank] += 1
    matched = Counter()
    records = {}
    media = {}
    fingerprints = defaultdict(list)
    with (staging / "questions.ndjson").open() as file:
        for line in file:
            row = json.loads(line)
            collection = collections[row["collection_id"]]
            exam = collection["exam"]
            step_index, cfg = sources[exam]
            q = cfg["q"]
            index = row["source_id"] - (500_000 + 50_000 * step_index)
            if not 0 <= index < len(q["id"]):
                raise ValueError("Question belongs to a different exam.")
            bank = q["bank"][index]
            prefix = f"arena-{exam}-{bank:02}-"
            if not row["collection_id"].startswith(prefix) or row["collection_position"] != ordinals[exam,index]:
                raise ValueError("Question bank or source order mismatch.")
            if row["id"] != str(uuid.uuid5(NAMESPACE, f"{exam}:{q['id'][index]}")) or row["id"] in records:
                raise ValueError("Question UUID mismatch or duplication.")
            taxon = 10000 + 1000 * step_index
            if (row["subject_id"], row["system_id"]) != (taxon+q["subj"][index], taxon+q["sys"][index]):
                raise ValueError("Question taxonomy mismatch.")
            obj = json.loads((staging / "r2" / row["r2_object_key"]).read_text())
            if obj["id"] != row["id"] or obj["correctAnswerId"] != q["cor"][index] + 1:
                raise ValueError("A question or its correct option changed during conversion.")
            if obj["correctAnswerId"] not in {choice["id"] for choice in obj["choices"]}:
                raise ValueError("The correct answer is not an available option.")
            records[row["id"]] = (collection["id"],obj.get("parentQuestionId"))
            matched[row["collection_id"]] += 1
            fingerprint = content_fingerprint(obj)
            if fingerprint:
                fingerprints[fingerprint].append((exam, row["id"]))
            present = {m["id"] for m in obj["media"]}
            all_html = " ".join([obj["stemHtml"], obj["explanationHtml"], *[x["html"] for x in obj["choices"]]])
            refs = set(re.findall(r"qynx-media:([a-f0-9-]{36})", all_html))
            if not (refs | set(obj["attachedMediaIds"]) | set(obj["explanationMediaIds"])) <= present:
                raise ValueError("A question links to an unregistered exhibit.")
            for m in obj["media"]:
                entry = (staging / "r2" / m["key"], m["mime"])
                if m["id"] in media and media[m["id"]] != entry:
                    raise ValueError("An exhibit ID maps to inconsistent objects.")
                media[m["id"]] = entry
    if matched != Counter(manifest["counts"]):
        raise ValueError("Published counts would not match the manifest.")
    for collection, parent in records.values():
        if parent and records.get(parent, (None,None))[0] != collection:
            raise ValueError("A clinical case crosses bank or exam boundaries.")
    overlaps = [group for group in fingerprints.values()
                if len({exam for exam, _ in group}) > 1]
    if duplicates_output:
        with duplicates_output.open("x", encoding="utf-8") as output:
            for group in overlaps:
                for exam, identifier in group:
                    output.write(f"{exam} {identifier}\n")
    with ThreadPoolExecutor(max_workers=12) as pool:
        passed = Counter(pool.map(verify_media, media.values()))
    return {"questions":len(records), "collections":len(matched), "mediaDecoded":dict(passed),
            "crossExamExactFingerprints":len(overlaps),
            "crossExamRows":dict(Counter(exam for group in overlaps for exam,_ in group)),
            "overlapExamPairs":{" + ".join(key):count for key,count in
                Counter(tuple(sorted({exam for exam,_ in group})) for group in overlaps).items()},
            "quarantined":sum(manifest["rejectedCounts"].values())}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk", type=Path)
    parser.add_argument("staging", type=Path)
    parser.add_argument("--overlaps-out", type=Path)
    args = parser.parse_args()
    print(json.dumps(audit(args.apk,args.staging,args.overlaps_out)))
