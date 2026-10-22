#!/usr/bin/env python3
"""Owner-run, one-time import of raw R2 source into private question objects.

Requires boto3 and tools/prepare_private_content.py in the checkout. Never logs
question content or credentials. Intended for an ephemeral GitHub Actions runner.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

import boto3
from botocore.config import Config
from botocore.exceptions import ClientError

BUCKET = 'qynx-content-dev'
PART_SHA = (
    '48c496951e8b7559f492aa7696696393f9f4793ba9451cf0c5b64d2b84fb095a',
    '85283144218daaa8219c3c74b5fe32ec60b8a64a616228a58a3ca485b84b2de9',
    'fd4d55ff1117fd37c935bd697a8c9d7a298d494d77d3d2f88650665157de2a2b',
    'e49ac6146353c273e1e2b61829d0ffc3cbfbe746cb572b075e31c96057841434',
    '096013cc0bddb0d1cad33e2a330c3e80cd854916fed7900646436bf7db80aca5',
    'a75bfe93687ba25ef81ee19f4e70cc93b7b3dacef3be0ed42ff349c241d6a6d4',
    '428b10f14e4e6f280c5b3b086eb40c28fdaff9c8e4aada6721ff87d3529abb98',
)
ZIP_SHA = '793818bc5f7d0c25ab2ee07164d0bc188154c3493631f67b5616a5962763c96b'
DB_SHA = 'de33441cfccd520d856fe6c28f3db7f20f10e541b94f1455a32931896e6447cf'


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open('rb') as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def download(client, key, target, expected, append=False):
    digest = hashlib.sha256()
    try:
        response = client.get_object(Bucket=BUCKET, Key=key)
    except ClientError as error:
        if error.response.get('Error', {}).get('Code') == 'NoSuchKey':
            listing = client.list_objects_v2(Bucket=BUCKET, MaxKeys=30)
            print('First R2 object keys:',
                  [item['Key'] for item in listing.get('Contents', [])])
        raise
    size = 0
    with target.open('ab' if append else 'wb') as output:
        for chunk in response['Body'].iter_chunks(chunk_size=1024 * 1024):
            if not chunk:
                continue
            digest.update(chunk)
            output.write(chunk)
            size += len(chunk)
    response['Body'].close()
    if digest.hexdigest() != expected:
        raise ValueError(f'Integrity mismatch: {key}')
    return size


def upload(client, root, path):
    key = path.relative_to(root).as_posix()
    mime = 'application/json' if path.suffix == '.json' else {
        '.jpg': 'image/jpeg', '.png': 'image/png', '.gif': 'image/gif',
        '.mp4': 'video/mp4', '.mp3': 'audio/mpeg',
    }.get(path.suffix)
    if not mime or not key.startswith('private/v1/'):
        raise ValueError('Unexpected object key or type')
    digest = sha256_file(path)
    with path.open('rb') as source:
        client.put_object(Bucket=BUCKET, Key=key, Body=source,
                          ContentType=mime, CacheControl='no-store',
                          Metadata={'sha256': digest})
    head = client.head_object(Bucket=BUCKET, Key=key)
    if head['ContentLength'] != path.stat().st_size or head['Metadata'].get('sha256') != digest:
        raise ValueError('Upload verification failed')
    return key


def run(repo):
    names = ('R2_ACCOUNT_ID', 'R2_ACCESS_KEY_ID', 'R2_SECRET_ACCESS_KEY')
    if any(not os.environ.get(name) for name in names):
        raise ValueError('Missing scoped R2 credentials in runner secrets')
    client = boto3.client('s3',
        endpoint_url=f"https://{os.environ['R2_ACCOUNT_ID']}.r2.cloudflarestorage.com",
        aws_access_key_id=os.environ['R2_ACCESS_KEY_ID'],
        aws_secret_access_key=os.environ['R2_SECRET_ACCESS_KEY'],
        region_name='auto', config=Config(retries={'max_attempts': 5, 'mode': 'standard'}))
    previous = repo / 'tools' / 'manifest.private.json'
    prior = json.loads(previous.read_text())
    if prior['sourceSha256'] != DB_SHA or prior['questions'] != 3659 or prior['media'] != 4949:
        raise ValueError('Unexpected catalog manifest')
    with tempfile.TemporaryDirectory(prefix='qynx-import-') as temporary:
        base = Path(temporary)
        db = base / 'db.db'
        archive = base / 'media.zip'
        download(client, 'Incoming/db.db', db, DB_SHA)
        for number, digest in enumerate(PART_SHA, 1):
            download(client, f'Incoming/qynx-media-{number:02d}.bin', archive, digest, append=True)
        if sha256_file(archive) != ZIP_SHA:
            raise ValueError('Combined media archive integrity mismatch')
        output = base / 'prepared'
        subprocess.run(['python3', str(repo / 'tools' / 'prepare_private_content.py'),
            '--db', str(db), '--media', str(archive), '--out', str(output),
            '--version', '1', '--previous-manifest', str(previous)],
            check=True, cwd=repo)
        current = json.loads((output / 'manifest.private.json').read_text())
        for field in ('sourceSha256', 'idNamespace', 'questions', 'media', 'r2Prefix'):
            if current[field] != prior[field]:
                raise ValueError(f'Conversion changed manifest field: {field}')
        root = output / 'r2'
        files = [path for path in root.rglob('*') if path.is_file()]
        if len(files) != 8608:
            raise ValueError(f'Unexpected private object count: {len(files)}')
        with ThreadPoolExecutor(max_workers=12) as executor:
            futures = {executor.submit(upload, client, root, path): path for path in files}
            for future in as_completed(futures):
                future.result()
        print('Verified 3659 private questions and 4949 private media objects in R2.')
        print('Supabase catalog remains unpublished until a separate consistency check.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--repo', type=Path, default=Path(__file__).resolve().parent.parent)
    args = parser.parse_args()
    run(args.repo)
