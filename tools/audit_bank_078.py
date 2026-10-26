"""Read-only: compare every private question to the verified original, check exhibits.

Reports counts and source IDs only, never question text, credentials or user data.
No put/delete operation exists in this audit.
"""
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import tempfile
import uuid
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from html.parser import HTMLParser

import boto3
from botocore.config import Config
from audit_qynx_media import ImageSources, canonical_name
from prepare_private_content import rewrite_html, detected_type, MIME
from media_roles import roles


class Shapes(HTMLParser):
    def __init__(self, source):
        super().__init__()
        self.counts = Counter()
        self.feed(source or '')

    def handle_starttag(self, tag, attrs):
        if tag in {'table', 'td', 'th', 'img', 'audio', 'video'}:
            self.counts[tag] += 1


def run():
    manifest = json.loads(Path('tools/manifest.private.json').read_text())
    namespace = uuid.UUID(manifest['idNamespace'])
    prefix = manifest['r2Prefix'].rstrip('/')
    bucket = 'qynx-content-dev'
    s3 = boto3.client('s3', endpoint_url='https://' + os.environ['R2_ACCOUNT_ID'] + '.r2.cloudflarestorage.com',
        aws_access_key_id=os.environ['R2_ACCESS_KEY_ID'], aws_secret_access_key=os.environ['R2_SECRET_ACCESS_KEY'],
        region_name='auto', config=Config(max_pool_connections=16, retries={'max_attempts':3}))
    inventory = {}
    for page in s3.get_paginator('list_objects_v2').paginate(Bucket=bucket, Prefix=prefix+'/media/'):
        for obj in page.get('Contents', []):
            inventory[Path(obj['Key']).stem] = obj
    with tempfile.TemporaryDirectory() as temporary:
        path = Path(temporary)/'source.db'
        s3.download_file(bucket, 'Incoming/db.db', str(path))
        assert hashlib.sha256(path.read_bytes()).hexdigest() == manifest['sourceSha256'], 'Source identity mismatch'
        db = sqlite3.connect('file:'+str(path)+'?mode=ro', uri=True)
        db.row_factory = sqlite3.Row
        assert db.execute('pragma quick_check').fetchone()[0] == 'ok'
        entries = []
        for row in db.execute('select id,question,explanation,mediaName,otherMedias,corrAns from Questions order by id'):
            choices = list(db.execute('select answerId,answerText from Answers where qId=? order by id', (row['id'],)))
            names = set()
            markup = [row['question'], row['explanation'], *[answer['answerText'] for answer in choices]]
            for html in markup:
                parser = ImageSources(); parser.feed(html or '')
                names.update(canonical_name(raw) for raw in parser.sources)
            names.update(canonical_name(raw.strip()) for raw in (row['otherMedias'] or '').split(',') if raw.strip())
            if (row['mediaName'] or '').strip(): names.add(canonical_name(row['mediaName']))
            assert None not in names, 'Unsafe source exhibit reference'
            ids = {name:str(uuid.uuid5(namespace, 'media:'+name)) for name in names}
            expected = {'stemHtml':rewrite_html(row['question'], ids), 'explanationHtml':rewrite_html(row['explanation'], ids),
                'choices':[{ 'id':a['answerId'], 'html':rewrite_html(a['answerText'], ids)} for a in choices],
                **roles(row['mediaName'], row['otherMedias'], row['question'], [a['answerText'] for a in choices], ids)}
            counts = Counter()
            for html in markup: counts.update(Shapes(html).counts)
            entries.append((row['id'], str(uuid.uuid5(namespace, 'question:'+str(row['id']))), expected, set(ids.values()), row['corrAns'], counts))
        assert len(entries) == manifest['questions']
        def inspect(entry):
            source_id, identifier, expected, media_ids, answer, counts = entry
            errors = []
            try:
                obj = json.loads(s3.get_object(Bucket=bucket, Key=f'{prefix}/questions/{identifier}.json')['Body'].read())
                if obj.get('id') != identifier: errors.append('identity')
                for field in ('stemHtml','explanationHtml','attachedMediaIds','explanationMediaIds','mediaRoleVersion'):
                    if obj.get(field) != expected[field]: errors.append(field)
                if [{'id':a['id'],'html':a['html']} for a in obj['choices']] != expected['choices']: errors.append('choices')
                if obj.get('correctAnswerId') != answer: errors.append('answerIdentity')
                actual_media = {media['id']:media for media in obj.get('media', [])}
                if set(actual_media) != media_ids: errors.append('exhibitList')
                for identifier in media_ids:
                    file = inventory.get(identifier)
                    if not file or file['Size'] <= 0: errors.append('missingOrEmptyExhibit')
                    elif actual_media.get(identifier, {}).get('key') != file['Key']: errors.append('exhibitKey')
                return source_id, errors, counts, media_ids
            except Exception as error:
                # Exception messages can contain object keys; keep output restricted.
                return source_id, [type(error).__name__], counts, media_ids
        with ThreadPoolExecutor(max_workers=12) as pool: checked = list(pool.map(inspect, entries))
        used = set().union(*(entry[3] for entry in checked))
        def signature(identifier):
            file = inventory.get(identifier)
            if not file: return identifier, 'missing'
            try:
                response=s3.get_object(Bucket=bucket, Key=file['Key'], Range='bytes=0-31')
                kind=detected_type(response['Body'].read())
                if kind is None: return identifier, 'unrecognizedSignature'
                if not file['Key'].endswith(MIME[kind][1]): return identifier, 'extensionMismatch'
                return identifier, None
            except Exception as error: return identifier, type(error).__name__
        with ThreadPoolExecutor(max_workers=12) as pool: signatures = list(pool.map(signature, sorted(used)))
        totals=Counter()
        for entry in checked: totals.update(entry[2])
        problems=[{'sourceId':identifier,'issues':errors} for identifier,errors,_,_ in checked if errors]
        signature_problems=[{'mediaId':identifier,'issue':issue} for identifier,issue in signatures if issue]
        report={'checkedQuestions':len(checked),'uniqueReferencedMedia':len(used),'availableMedia':len(inventory),
            'sourceStructureCounts':dict(totals),'sourceHtmlAndTablesPreserved':not problems,
            'allMediaPresentAndSignaturesValid':not signature_problems,'questionProblems':problems,
            'mediaProblems':signature_problems,'mutations':0,
            'scope':'Reference/content integrity; cannot detect an illustration never present or referenced in the original source.'}
        print(json.dumps(report,indent=2))
        Path('build').mkdir(exist_ok=True)
        Path('build/bank-audit-078.json').write_text(json.dumps(report,indent=2))
        if problems or signature_problems: raise SystemExit(1)


if __name__ == '__main__': run()
