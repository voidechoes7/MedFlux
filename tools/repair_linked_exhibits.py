"""Repair all private exhibit links with immutable backups and ETag guards."""
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import tempfile
import sys
import uuid
from concurrent.futures import ThreadPoolExecutor
import boto3
from audit_qynx_media import ImageSources, canonical_name
from media_links import rewrite_media_links
from media_roles import roles

s3 = boto3.client('s3', endpoint_url='https://' + os.environ['R2_ACCOUNT_ID'] + '.r2.cloudflarestorage.com',
    aws_access_key_id=os.environ['R2_ACCESS_KEY_ID'], aws_secret_access_key=os.environ['R2_SECRET_ACCESS_KEY'], region_name='auto')
bucket = 'qynx-content-dev'
manifest = json.loads(Path('tools/manifest.private.json').read_text())
ns = uuid.UUID(manifest['idNamespace'])
mime = {'.jpg':'image/jpeg','.jpeg':'image/jpeg','.png':'image/png','.gif':'image/gif','.mp4':'video/mp4','.mp3':'audio/mpeg'}
inventory = {}
for page in s3.get_paginator('list_objects_v2').paginate(Bucket=bucket, Prefix='private/v1/media/'):
    for obj in page.get('Contents', []):
        path = Path(obj['Key'])
        inventory[path.stem] = {'id':path.stem,'key':obj['Key'],'mime':mime[path.suffix]}

with tempfile.TemporaryDirectory() as temporary:
    path = Path(temporary)/'source.db'
    s3.download_file(bucket, 'Incoming/db.db', str(path))
    assert hashlib.sha256(path.read_bytes()).hexdigest() == manifest['sourceSha256']
    db = sqlite3.connect('file:' + str(path) + '?mode=ro', uri=True)
    db.row_factory = sqlite3.Row
    entries = []
    for row in db.execute('select id,question,explanation,mediaName,otherMedias from Questions'):
        choices = [a[0] for a in db.execute('select answerText from Answers where qId=?',(row['id'],))]
        names = set()
        for markup in [row['question'],row['explanation'],*choices]:
            parser = ImageSources(); parser.feed(markup or '')
            names.update(canonical_name(raw) for raw in parser.sources)
        names.update(canonical_name(raw.strip()) for raw in (row['otherMedias'] or '').split(',') if raw.strip())
        if (row['mediaName'] or '').strip(): names.add(canonical_name(row['mediaName']))
        assert None not in names
        ids = {name:str(uuid.uuid5(ns,'media:'+name)) for name in names}
        assert set(ids.values()) <= set(inventory), 'A source exhibit is absent from private media'
        metadata = roles(row['mediaName'],row['otherMedias'],row['question'],choices,ids)
        entries.append((str(uuid.uuid5(ns,'question:'+str(row['id']))),ids,metadata))
    assert len(entries) == manifest['questions']
    if '--check' in sys.argv:
        print(json.dumps({'checkedQuestions':len(entries),'allReferencedMediaPresent':True,'mutations':0}))
        raise SystemExit(0)

    def repair(entry):
        identifier, ids, metadata = entry
        key = f'private/v1/questions/{identifier}.json'
        response = s3.get_object(Bucket=bucket,Key=key)
        original = response['Body'].read(); before = json.loads(original)
        assert before['id'] == identifier
        data = json.loads(original)
        data['stemHtml'] = rewrite_media_links(data['stemHtml'],ids)
        data['explanationHtml'] = rewrite_media_links(data['explanationHtml'],ids)
        data['choices'] = [{**choice,'html':rewrite_media_links(choice['html'],ids)} for choice in data['choices']]
        data.update(metadata)
        known = {media['id'] for media in data['media']}
        for media_id in ids.values():
            if media_id not in known: data['media'].append(inventory[media_id])
        assert data['correctAnswerId'] == before['correctAnswerId']
        assert [choice['id'] for choice in data['choices']] == [choice['id'] for choice in before['choices']]
        if data == before: return 0
        digest = hashlib.sha256(original).hexdigest()
        s3.put_object(Bucket=bucket,Key=f'private/exhibit-backups/v1/{identifier}/{digest}.json',Body=original,ContentType='application/json')
        body = json.dumps(data,ensure_ascii=False,separators=(',',':')).encode()
        s3.put_object(Bucket=bucket,Key=key,Body=body,ContentType='application/json',IfMatch=response['ETag'])
        assert json.loads(s3.get_object(Bucket=bucket,Key=key)['Body'].read()) == data
        return 1

    with ThreadPoolExecutor(max_workers=8) as pool: changed = sum(pool.map(repair,entries))
    print(json.dumps({'verifiedQuestions':len(entries),'updatedQuestions':changed,'privateBackups':True,'answerIdsPreserved':True}))
