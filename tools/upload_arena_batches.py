#!/usr/bin/env python3
"""Upload a staged corpus to a temporary, write-only QYNX R2 gateway."""

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import hashlib
import json
from pathlib import Path
import time
import urllib.error
import urllib.request

from upload_arena_personal import catalog_keys

MAX_BATCH = 20
MAX_BODY = 2 * 1024 * 1024


def groups(root, keys):
    batch = []
    size = 0
    for key in sorted(keys, key=lambda key: ('/media/' in key, key)):
        path = root / "r2" / key
        length = path.stat().st_size
        if length > 14 * 1024 * 1024:
            raise ValueError("Individual object exceeds the batch gateway limit.")
        if batch and (len(batch) == MAX_BATCH or size + length > MAX_BODY):
            yield batch
            batch, size = [], 0
        batch.append((key, path))
        size += length
    if batch:
        yield batch


def send(url, token, batch):
    data = [path.read_bytes() for _, path in batch]
    rows = [{"key": key, "size": len(payload),
             "sha256": hashlib.sha256(payload).hexdigest()}
            for (key, _), payload in zip(batch, data, strict=True)]
    body = json.dumps(rows, separators=(",", ":")).encode() + b"\n" + b"".join(data)
    request = urllib.request.Request(url, body, {
        "Authorization": "Bearer " + token,
        "Content-Type": "application/octet-stream",
        "User-Agent": "QYNX-Private-Importer/1.0",
    }, method="POST")
    for retry in range(7):
        try:
            with urllib.request.urlopen(request, timeout=90) as reply:
                result = json.load(reply)
            if result != {"verified": len(batch)}:
                raise ValueError("Unexpected verification receipt.")
            return len(batch)
        except urllib.error.HTTPError as err:
            if err.code not in (429, 500, 502, 503, 504) or retry == 6:
                reason = err.read(160)
                if reason in (b'{"error":"temporary"}', b'{"error":"integrity"}'):
                    detail = reason.decode()
                else:
                    detail = 'upstream'
                raise RuntimeError(f"Private gateway responded HTTP {err.code} ({detail}).") from None
        except (OSError, TimeoutError):
            if retry == 6:
                raise RuntimeError("Private gateway could not be reached.") from None
        time.sleep(1 << retry)
    raise RuntimeError("Upload retries exhausted.")


def run(root, credentials, workers, limit):
    d = json.loads(credentials.read_text())
    url = f"https://{d['name']}.voidrunner-812.workers.dev/ingest"
    keys = catalog_keys(root)
    if limit:
        keys = set(sorted(keys)[:limit])
    batches = list(groups(root, keys))
    if not batches:
        raise ValueError("No objects to upload.")
    completed = send(url, d["token"], batches.pop(0))
    print(f"Private gateway verified the first {completed} objects.", flush=True)
    next_report = 2000
    with ThreadPoolExecutor(max_workers=workers) as pool:
        iterator = iter(batches)
        live = {pool.submit(send, url, d["token"], batch)
                for batch in (next(iterator, None) for _ in range(workers)) if batch}
        while live:
            finished = next(as_completed(live))
            live.remove(finished)
            completed += finished.result()
            if completed >= next_report:
                print(f"Verified {completed}/{len(keys)} private objects.", flush=True)
                next_report += 2000
            batch = next(iterator, None)
            if batch:
                live.add(pool.submit(send, url, d["token"], batch))
    assert completed == len(keys)
    print(f"Verified {completed} private objects. Catalog visibility is unchanged.", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("staging", type=Path)
    parser.add_argument("credentials", type=Path)
    parser.add_argument("--workers", type=int, default=12, choices=range(1, 25))
    parser.add_argument("--limit", type=int, default=0)
    args = parser.parse_args()
    run(args.staging, args.credentials, args.workers, args.limit)
