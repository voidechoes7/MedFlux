"""Read-only diagnosis of the transfusion-reaction item reported by the owner.

No question text, media, URL, account data or credentials leave the runner.
Only identifiers, sizes, hashes and decoder metadata are reported.
"""
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import uuid

import boto3
from botocore.exceptions import ClientError
from audit_qynx_media import ImageSources, canonical_name


def run():
    manifest = json.loads(Path('tools/manifest.private.json').read_text())
    namespace = uuid.UUID(manifest['idNamespace'])
    prefix = manifest['r2Prefix'].rstrip('/')
    bucket = 'qynx-content-dev'
    client = boto3.client('s3', endpoint_url='https://' + os.environ['R2_ACCOUNT_ID'] + '.r2.cloudflarestorage.com',
        aws_access_key_id=os.environ['R2_ACCESS_KEY_ID'], aws_secret_access_key=os.environ['R2_SECRET_ACCESS_KEY'], region_name='auto')
    report = {'mutations': 0, 'matchedQuestions': [], 'scope': 'Uploaded source and converted private media; no external media retrieval.'}
    with tempfile.TemporaryDirectory() as temporary:
        root = Path(temporary)
        db_path = root / 'source.db'
        client.download_file(bucket, 'Incoming/db.db', str(db_path))
        assert hashlib.sha256(db_path.read_bytes()).hexdigest() == manifest['sourceSha256']
        db = sqlite3.connect('file:' + str(db_path) + '?mode=ro', uri=True)
        db.row_factory = sqlite3.Row
        candidates = list(db.execute("SELECT id,question,explanation,mediaName,otherMedias FROM Questions WHERE lower(explanation) LIKE '%vascular deposition%' AND lower(explanation) LIKE '%transfusion%'"))
        assert 1 <= len(candidates) <= 8, 'Reported item match is missing or ambiguous'
        for row in candidates:
            question_id = str(uuid.uuid5(namespace, 'question:' + str(row['id'])))
            content = json.loads(client.get_object(Bucket=bucket, Key=f'{prefix}/questions/{question_id}.json')['Body'].read())
            names = set()
            markup = [row['question'], row['explanation']]
            markup += [entry[0] for entry in db.execute('SELECT answerText FROM Answers WHERE qId=?', (row['id'],))]
            for html in markup:
                parser = ImageSources(); parser.feed(html or '')
                names.update(canonical_name(raw) for raw in parser.sources)
            if row['mediaName']: names.add(canonical_name(row['mediaName']))
            names.update(canonical_name(raw.strip()) for raw in (row['otherMedias'] or '').split(',') if raw.strip())
            expected = {str(uuid.uuid5(namespace, 'media:' + name)) for name in names if name and Path(name).suffix.lower() in {'.mp4', '.mp3'}}
            actual = {entry['id']: entry for entry in content.get('media', [])}
            item = {'sourceId': row['id'], 'questionId': question_id, 'sourceVideoAudioReferences': len(expected), 'media': []}
            for identifier in sorted(expected):
                entry = actual.get(identifier)
                result = {'mediaId': identifier, 'convertedReferencePresent': entry is not None}
                if not entry:
                    result['status'] = 'missingConvertedReference'; item['media'].append(result); continue
                try:
                    response = client.get_object(Bucket=bucket, Key=entry['key'])
                except ClientError as error:
                    if error.response['Error']['Code'] not in {'NoSuchKey', '404', 'NotFound'}: raise
                    result['status'] = 'missingObject'; item['media'].append(result); continue
                size = response['ContentLength']
                result.update(bytes=size, mime=entry.get('mime'))
                assert size <= 50 * 1024 * 1024, 'Reported media exceeds bounded diagnostic download'
                data = response['Body'].read()
                assert len(data) == size
                path = root / (identifier + Path(entry['key']).suffix)
                path.write_bytes(data)
                result['sha256'] = hashlib.sha256(data).hexdigest()
                probe = subprocess.run(['ffprobe', '-protocol_whitelist', 'file,pipe', '-v', 'error', '-show_entries', 'format=format_name,duration:stream=codec_type,codec_name,profile,pix_fmt,width,height,duration,nb_frames', '-of', 'json', str(path)], capture_output=True, text=True, timeout=30)
                if probe.returncode:
                    result['status'] = 'invalidContainerOrIncompleteFile'
                else:
                    metadata = json.loads(probe.stdout)
                    result['streams'] = metadata.get('streams', [])
                    result['duration'] = metadata.get('format', {}).get('duration')
                    decode = subprocess.run(['ffmpeg', '-nostdin', '-protocol_whitelist', 'file,pipe', '-v', 'error', '-xerror', '-i', str(path), '-map', '0:v:0?', '-map', '0:a:0?', '-f', 'null', '-'], capture_output=True, timeout=60)
                    result['status'] = ('imagePlaceholder' if not str(entry.get('mime', '')).startswith(('video/', 'audio/')) else 'decodes') if decode.returncode == 0 and result['streams'] else 'decodeFailure'
                item['media'].append(result)
            report['matchedQuestions'].append(item)
        db.close()
    Path('build').mkdir(exist_ok=True)
    Path('build/reported-video-082.json').write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    run()
