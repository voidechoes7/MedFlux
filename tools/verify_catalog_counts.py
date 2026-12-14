#!/usr/bin/env python3
"""Compare aggregate question counts between MedFlux collections and an authorized reference summary.

Operates strictly on aggregate counts and step metadata; never reads or prints question content.
"""
import argparse
from collections import Counter
import json
from pathlib import Path
import sys
import urllib.request


def fetch_json(url, token):
    req = urllib.request.Request(
        url,
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/json",
            "User-Agent": "MedFluxCountVerifier/1.0",
        },
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        return json.loads(resp.read().decode("utf-8"))


def summarize_medflux(api_base, token):
    base = api_base.rstrip("/")
    main_catalog = fetch_json(f"{base}/v1/catalog", token)
    personal = fetch_json(f"{base}/v1/collections", token)
    by_exam = Counter()
    by_collection = {}
    step1_base = sum(int(s.get("questionCount", 0)) for s in main_catalog.get("subjects", []))
    by_exam["step1"] += step1_base
    by_collection["step1-main"] = {"exam": "step1", "count": step1_base}
    for col in personal.get("collections", []):
        exam = col.get("exam", "unknown")
        count = int(col.get("questionCount", 0))
        by_exam[exam] += count
        by_collection[col.get("id", "unknown")] = {
            "exam": exam,
            "title": col.get("title", ""),
            "count": count,
        }
    return {
        "total": sum(by_exam.values()),
        "byExam": dict(by_exam),
        "collections": by_collection,
    }


def compare_counts(actual_by_exam, expected_by_exam):
    keys = sorted(set(actual_by_exam) | set(expected_by_exam))
    diffs = {}
    for key in keys:
        actual = int(actual_by_exam.get(key, 0))
        expected = int(expected_by_exam.get(key, 0))
        diffs[key] = {"actual": actual, "expected": expected, "delta": actual - expected}
    return diffs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--api", default="https://qynx-medical-qbank.voidrunner-812.workers.dev")
    parser.add_argument("--token-env", default="MEDFLUX_OWNER_TOKEN",
                        help="Environment variable holding a short-lived owner Bearer token")
    parser.add_argument("--expected-json", type=Path,
                        help="Optional JSON mapping exam keys (step1, step2ck, step3) to expected counts")
    args = parser.parse_args()
    import os
    token = os.environ.get(args.token_env, "").strip()
    if not token:
        print(f"Set {args.token_env} in the environment (never pass tokens on the command line).", file=sys.stderr)
        return 2
    summary = summarize_medflux(args.api, token)
    output = {"medflux": summary}
    if args.expected_json:
        expected = json.loads(args.expected_json.read_text(encoding="utf-8"))
        output["comparison"] = compare_counts(summary["byExam"], expected)
    print(json.dumps(output, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
