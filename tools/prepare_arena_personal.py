#!/usr/bin/env python3
"""Normalize an authorized local APK into private QYNX objects and catalog rows."""

import argparse
from collections import Counter, defaultdict
from bisect import bisect_left
from contextlib import ExitStack
from concurrent.futures import ThreadPoolExecutor
import gzip
import hashlib
from html import escape, unescape
from html.parser import HTMLParser
import io
import json
from pathlib import Path, PurePosixPath
import re
import uuid
import zipfile

from PIL import Image

ROOT = "assets/www/"
VERSION = 20
PREFIX = f"private/v{VERSION}"
NAMESPACE = uuid.UUID("2d65d405-e785-4d78-8f59-01f76f9ae927")
STEPS = (("step1", "step1"), ("step2", "step2ck"), ("step3", "step3"))
SAFE_TAGS = frozenset(
    "p div span b strong i em u s sub sup br hr table thead tbody tfoot "
    "tr td th ol ul li figure figcaption blockquote h1 h2 h3 h4 h5 h6".split()
)
VOID = {"br", "hr"}

def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, separators=(",", ":")),
                    encoding="utf-8")


class SafeMarkup(HTMLParser):
    """Allow study typography and locally registered media only."""

    def __init__(self, media):
        super().__init__(convert_charrefs=True)
        self.output = []
        self.visible = set()
        self.attached = set()
        self.media = media
        self.stack = []
        self.ignored = []

    def handle_starttag(self, tag, attrs):
        if self.ignored:
            if tag in ("script", "style", "iframe", "object"):
                self.ignored.append(tag)
            return
        if tag in ("script", "style", "iframe", "object"):
            self.ignored.append(tag)
            return
        attrs = dict(attrs)
        if tag in ("img", "audio", "video", "source") and attrs.get("data-i"):
            record = self.media(attrs["data-i"])
            self.visible.add(record["id"])
            if record["mime"].startswith("image/"):
                alt = escape(attrs.get("alt", ""), quote=True)
                self.output.append(f'<img src="qynx-media:{record["id"]}" alt="{alt}">')
            else:
                self.attached.add(record["id"])
        elif tag in SAFE_TAGS:
            extra = ""
            if tag in ("td", "th"):
                for key in ("colspan", "rowspan"):
                    if re.fullmatch(r"[1-9][0-9]?", attrs.get(key, "") or ""):
                        extra += f' {key}="{attrs[key]}"'
            self.output.append(f"<{tag}{extra}>")
            if tag not in VOID:
                self.stack.append(tag)

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)
        self.handle_endtag(tag)

    def handle_endtag(self, tag):
        if self.ignored:
            if self.ignored[-1] == tag:
                self.ignored.pop()
            return
        if tag in self.stack:
            while self.stack:
                current = self.stack.pop()
                self.output.append(f"</{current}>")
                if current == tag:
                    break

    def handle_data(self, data):
        if not self.ignored:
            self.output.append(escape(data))

    def result(self):
        return "".join(self.output + [f"</{tag}>" for tag in reversed(self.stack)])


def normalized_markup(value, media):
    parser = SafeMarkup(media)
    parser.feed(value)
    parser.close()
    return parser.result(), parser.visible, parser.attached


def visible_text(markup):
    return " ".join(unescape(re.sub(r"<[^>]+>", " ", markup)).split())


def exhibit_choices(stem, stem_media, options, correct):
    """Restore the source renderer's letter buttons for exhibit-only options."""
    if not (2 <= len(options) <= 26 and 0 <= correct < len(options)):
        return None
    if not (stem_media or "<table>" in stem):
        return None
    if any(visible_text(markup) or assets for markup, assets, _audio in options):
        return None
    return [{"id": index + 1, "html": f"Option {chr(65 + index)} in the exhibit"}
            for index in range(len(options))]


def prepare(apk, out, only_step1_source=False):
    if out.exists():
        raise ValueError("Choose a new output directory for the staged import.")
    os_paths = [out / "r2" / PREFIX / name for name in ("questions", "media")]
    for path in os_paths:
        path.mkdir(parents=True, mode=0o700)
    out.chmod(0o700)
    used_media = {}
    collections = []
    subjects = []
    systems = []
    topics = []
    expected = Counter()
    imported = Counter()
    rejected = Counter()

    def map_difficulty(raw_label):
        label = (raw_label or "").strip().casefold()
        if label in ("very_easy", "easy"):
            return "easy"
        if label in ("medium", "average"):
            return "medium"
        if label in ("hard", "very_hard"):
            return "hard"
        return "unclassified"

    with ExitStack() as resources:
        archive = resources.enter_context(zipfile.ZipFile(apk))
        catalog = resources.enter_context((out / "questions.ndjson").open("x", encoding="utf-8"))
        media_members = {
            PurePosixPath(name).stem: name for name in archive.namelist()
            if name.startswith(ROOT + "img/") and not name.endswith("/")
        }

        def media(key):
            if key in used_media:
                return used_media[key]
            name = media_members.get(key)
            if name is None or archive.getinfo(name).file_size > 20_000_000:
                raise ValueError("Missing or oversized referenced media.")
            ext = PurePosixPath(name).suffix
            if ext == ".avif":
                ext = ".webp"
            mime = {".webp": "image/webp", ".mp3": "audio/mpeg", ".mp4": "video/mp4"}.get(ext)
            if not mime:
                raise ValueError("Unrecognized referenced media.")
            identifier = str(uuid.uuid5(NAMESPACE, "media:" + key))
            filename = identifier + ext
            result = {"id": identifier, "key": f"{PREFIX}/media/{filename}", "mime": mime}
            used_media[key] = result
            media_by_id[identifier] = result
            return result

        media_by_id = {}
        for step_index, (source_step, exam) in enumerate(STEPS):
            if only_step1_source and exam != "step1":
                continue
            entry = ROOT + source_step + "/"
            page = archive.read(entry + "index.html").decode()
            config = json.loads(re.search(
                r'<script id="cfg" type="application/json">([\s\S]*?)</script>', page)[1])
            del page
            rows = {}
            for member in archive.namelist():
                if re.fullmatch(re.escape(entry) + r'data/d[^/]+\.bin', member):
                    with archive.open(member) as stream, gzip.GzipFile(fileobj=stream) as chunk:
                        payload = json.load(chunk)
                    if rows.keys() & payload.keys():
                        raise ValueError("Duplicate question identifier within an exam.")
                    rows.update(payload)
            q = config["q"]
            if set(map(str, q["id"])) != set(rows) or len(q["id"]) != len(rows):
                raise ValueError("Question index does not match local data.")
            taxon_base = 10000 + 1000 * step_index
            topic_base = 100000 + 10000 * step_index
            for kind, items in (("subjects", subjects), ("systems", systems)):
                items.extend({"id": taxon_base + i, "name": name, "question_count": 0}
                             for i, name in enumerate(config[kind]))
            source_topics = config.get("topics") or []
            topics.extend({"id": topic_base + i, "name": name, "question_count": 0}
                          for i, name in enumerate(source_topics))
            source_diffs = config.get("diffs") or []
            family_by_bank = {}
            for fam in config.get("families") or []:
                for b_idx in fam.get("banks") or []:
                    family_by_bank[b_idx] = fam.get("name")
            items_by_bank = defaultdict(list)
            for index, bank_index in enumerate(q["bank"]):
                items_by_bank[bank_index].append(index)
            for bank_index, bank in enumerate(config["banks"]):
                indices = items_by_bank[bank_index]
                if len(indices) != bank["count"]:
                    raise ValueError("Source collection count mismatch.")
                is_step1_source = exam == "step1" and bank_index == 0
                if is_step1_source != only_step1_source:
                    continue  # The established Step 1 bank and IDs are preserved.
                title = re.sub(r"\s+\(Step [123](?: CK)?\)$", "", bank["name"])
                slug = re.sub(r"[^a-z0-9]+", "-", title.casefold()).strip("-")[:44]
                collection = f"arena-{exam}-{bank_index:02}-{slug}"
                if is_step1_source:
                    title = f"{title} (APK)"
                is_assessment = bank["block"] or title.startswith(("NBME ", "Free 120"))
                collections.append({"id": collection, "exam": exam, "title": title,
                                    "kind": "assessment" if is_assessment else "practice",
                                    "bank_family": family_by_bank.get(bank_index),
                                    "assessment_blocks": bank.get("blocks"),
                                    "owner_only": True, "published": False})
                expected[collection] = bank["count"]
                identifiers = {i: str(uuid.uuid5(NAMESPACE, f"{exam}:{q['id'][i]}")) for i in indices}
                prior_by_group = {}
                source_group_positions = defaultdict(list)
                for index in indices:
                    if q["gpos"][index] > 0:
                        source_group_positions[q["grp"][index]].append(q["gpos"][index])
                for positions in source_group_positions.values():
                    positions.sort()
                # Case steps are one-based, with zero used by stand-alone questions.
                # Build ancestors first while preserving each form's original order.
                indexed = sorted(enumerate(indices), key=lambda row: q["gpos"][row[1]])
                for position, index in indexed:
                    question_id = identifiers[index]
                    item = rows[str(q["id"][index])]
                    stem, stem_media, stem_attachments = normalized_markup(item["s"], media)
                    explanation, explanation_media, _ = normalized_markup(item["e"], media)
                    choices = []
                    normalized_options = []
                    attached = set(stem_attachments)
                    visible = set(stem_media)
                    for answer_index, option in enumerate(item["o"]):
                        markup, assets, audio = normalized_markup(option[0], media)
                        normalized_options.append((markup, assets, audio))
                        if markup.strip() or assets:
                            choices.append({"id": answer_index + 1, "html": markup})
                            visible.update(assets)
                            attached.update(audio)
                    correct = q["cor"][index]
                    if len(choices) < 2 or not any(choice["id"] == correct + 1 for choice in choices):
                        keyed_options = [i for i, option in enumerate(item["o"]) if option[1] == 1]
                        if keyed_options == [correct]:
                            choices = exhibit_choices(stem, stem_media, normalized_options, correct) or choices
                    if (len(choices) < 2 or correct < 0 or not stem.strip()
                            or not any(choice["id"] == correct + 1 for choice in choices)):
                        rejected[collection] += 1
                        continue
                    group = q["grp"][index]
                    group_position = q["gpos"][index]
                    parent = None
                    if group_position > 1:
                        positions = source_group_positions[group]
                        prior_index = bisect_left(positions, group_position) - 1
                        if prior_index >= 0:
                            parent = prior_by_group.get((group, positions[prior_index]))
                    if group_position > 1 and not parent:
                        rejected[collection] += 1
                        continue
                    obj = {
                        "id": question_id, "stemHtml": stem, "choices": choices,
                        "correctAnswerId": correct + 1, "explanationHtml": explanation,
                        "parentQuestionId": parent, "mediaRoleVersion": 2,
                        "attachedMediaIds": sorted(attached),
                        "explanationMediaIds": sorted(explanation_media - visible),
                        "media": [media_by_id[key] for key in sorted(visible | explanation_media)],
                    }
                    target = os_paths[0] / f"{question_id}.json"
                    write_json(target, obj)
                    if target.stat().st_size > 200_000:
                        target.unlink()
                        rejected[collection] += 1
                        continue
                    if group_position > 0:
                        prior_by_group[(group, group_position)] = question_id
                    topic_idx = q["top"][index] if "top" in q and index < len(q["top"]) else None
                    diff_idx = q["diff"][index] if "diff" in q and index < len(q["diff"]) else 0
                    diff_raw = source_diffs[diff_idx] if isinstance(diff_idx, int) and 0 <= diff_idx < len(source_diffs) else ""
                    row = {
                        "id": question_id,
                        "source_id": 500_000 + 50_000 * step_index + index,
                        "subject_id": taxon_base + q["subj"][index],
                        "system_id": taxon_base + q["sys"][index],
                        "topic_id": (topic_base + topic_idx) if isinstance(topic_idx, int) and 0 <= topic_idx < len(source_topics) else None,
                        "editorial_difficulty": map_difficulty(diff_raw),
                        "collection_id": collection, "collection_position": position,
                        "r2_object_key": f"{PREFIX}/questions/{question_id}.json",
                        "content_version": VERSION, "published": False,
                    }
                    if not (0 <= q["subj"][index] < len(config["subjects"])
                            and 0 <= q["sys"][index] < len(config["systems"])):
                        raise ValueError("Unknown subject or system.")
                    catalog.write(json.dumps(row, separators=(",", ":")) + "\n")
                    imported[collection] += 1
            if len(rows) > 50_000:
                raise ValueError("Too many records for the assigned source IDs.")
        def write_asset(pair):
            key, record = pair
            name = media_members[key]
            payload = archive.read(name)
            if name.endswith(".avif"):
                transformed = io.BytesIO()
                with Image.open(io.BytesIO(payload)) as image:
                    image.save(transformed, format="WEBP", lossless=True, method=0)
                payload = transformed.getvalue()
            (out / "r2" / record["key"]).write_bytes(payload)

        with ThreadPoolExecutor(max_workers=8) as executor:
            for _ in executor.map(write_asset, used_media.items()):
                pass
    if expected != imported + rejected:
        raise ValueError("Staged question totals do not match the indexes.")
    with apk.open("rb") as source:
        checksum = hashlib.file_digest(source, "sha256").hexdigest()
    write_json(out / "catalog.json", {"sourceSha256": checksum, "collections": collections,
                                    "subjects": subjects, "systems": systems, "topics": topics,
                                    "counts": dict(imported), "rejectedCounts": dict(rejected)})
    return {"questions": sum(imported.values()), "collections": len(collections),
            "media": len(used_media), "quarantined": sum(rejected.values())}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--only-step1-source", action="store_true",
                        help="Stage the APK's UWorld Step 1 as its own private collection.")
    args = parser.parse_args()
    print(json.dumps(prepare(args.apk, args.output, args.only_step1_source)))

