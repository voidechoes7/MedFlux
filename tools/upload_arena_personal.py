#!/usr/bin/env python3
"""Stage a verified personal corpus. Publication is a separate database step."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import re

import boto3
from botocore.config import Config
from botocore.exceptions import ClientError

BUCKET = "qynx-content-dev"
VERSION = 20
KEY = re.compile(r"private/v20/(questions/[0-9a-f-]{36}\.json|media/[0-9a-f-]{36}\.(webp|mp3|mp4))")
MIME = {".json": "application/json", ".webp": "image/webp",
        ".mp3": "audio/mpeg", ".mp4": "video/mp4"}


def catalog_keys(root):
    manifest = json.loads((root / "catalog.json").read_text())
    counts = {name: 0 for name in manifest["counts"]}
    expected_keys = set()
    with (root / "questions.ndjson").open(encoding="utf-8") as rows:
        for line in rows:
            row = json.loads(line)
            key = row["r2_object_key"]
            if (row["content_version"] != VERSION or row["published"] is not False
                    or not KEY.fullmatch(key) or key in expected_keys):
                raise ValueError("Invalid staged question.")
            obj = json.loads((root / "r2" / key).read_text())
            if obj["id"] != row["id"]:
                raise ValueError("Question identity does not match its catalog row.")
            counts[row["collection_id"]] += 1
            expected_keys.add(key)
            for media in obj["media"]:
                if not KEY.fullmatch(media["key"]):
                    raise ValueError("Invalid staged media.")
                expected_keys.add(media["key"])
    if counts != manifest["counts"]:
        raise ValueError("Staged catalog counts do not match the manifest.")
    if not all((root / "r2" / key).is_file() for key in expected_keys):
        raise ValueError("Staged catalog is missing content objects.")
    return expected_keys


def put_verified(client, root, key):
    path = root / "r2" / key
    payload = path.read_bytes()
    digest = hashlib.sha256(payload).hexdigest()
    try:
        client.put_object(Bucket=BUCKET, Key=key, Body=payload,
                          ContentType=MIME[path.suffix], CacheControl="no-store",
                          IfNoneMatch="*", Metadata={"sha256": digest})
    except ClientError as notice:
        if notice.response["ResponseMetadata"]["HTTPStatusCode"] != 412:
            raise
    head = client.head_object(Bucket=BUCKET, Key=key)
    if head["ContentLength"] != len(payload) or head["Metadata"].get("sha256") != digest:
        raise ValueError("R2 verification failed. An existing object was never overwritten.")


def upload(root):
    expected = catalog_keys(root)
    account = os.environ.get("R2_ACCOUNT_ID", "")
    required = ("R2_ACCESS_KEY_ID", "R2_SECRET_ACCESS_KEY")
    if not re.fullmatch("[0-9a-f]{32}", account) or not all(os.environ.get(k) for k in required):
        raise ValueError("Missing scoped R2 write credentials.")
    client = boto3.client(
        "s3", endpoint_url=f"https://{account}.r2.cloudflarestorage.com",
        aws_access_key_id=os.environ["R2_ACCESS_KEY_ID"],
        aws_secret_access_key=os.environ["R2_SECRET_ACCESS_KEY"],
        aws_session_token=os.environ.get("R2_SESSION_TOKEN"),
        region_name="auto",
        config=Config(retries={"max_attempts": 6, "mode": "standard"}, max_pool_connections=20),
    )
    with ThreadPoolExecutor(max_workers=16) as executor:
        for count, _ in enumerate(executor.map(lambda key: put_verified(client, root, key),
                                                sorted(expected)), 1):
            if count % 5000 == 0:
                print(f"Verified {count} objects.", flush=True)
    print(f"Verified all {len(expected)} private objects. Catalog publication is pending.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("staging", type=Path)
    args = parser.parse_args()
    upload(args.staging)
