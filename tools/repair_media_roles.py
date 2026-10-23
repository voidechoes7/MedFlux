"""Repair only role metadata in private R2; preserve IDs, text and binaries.

Runs once on push to main. Each prior object is backed up in the same private
bucket before replacement. Re-runs verify/skip already-correct objects.
"""
import boto3, os, json, hashlib, sqlite3, tempfile, uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from media_roles import roles, inline_names
from audit_qynx_media import canonical_name
s3=boto3.client('s3',endpoint_url='https://'+os.environ['R2_ACCOUNT_ID']+'.r2.cloudflarestorage.com',aws_access_key_id=os.environ['R2_ACCESS_KEY_ID'],aws_secret_access_key=os.environ['R2_SECRET_ACCESS_KEY'],region_name='auto')
bucket='qynx-content-dev'; manifest=json.loads(Path('tools/manifest.private.json').read_text()); ns=uuid.UUID(manifest['idNamespace'])
with tempfile.TemporaryDirectory() as directory:
    path=Path(directory)/'source.db';s3.download_file(bucket,'Incoming/db.db',str(path))
    assert hashlib.sha256(path.read_bytes()).hexdigest()==manifest['sourceSha256']
    connection=sqlite3.connect('file:'+str(path)+'?mode=ro',uri=True);connection.row_factory=sqlite3.Row
    changes=[]
    for row in connection.execute('select id,question,mediaName,otherMedias from Questions'):
        choices=[a[0] for a in connection.execute('select answerText from Answers where qId=?',(row['id'],))]
        names=inline_names(row['question'])
        for html in choices: names|=inline_names(html)
        names|={canonical_name(v.strip()) for v in (row['otherMedias'] or '').split(',') if v.strip()}
        if (row['mediaName'] or '').strip(): names.add(canonical_name(row['mediaName']))
        assert None not in names
        ids={name:str(uuid.uuid5(ns,'media:'+name)) for name in names}
        changes.append((str(uuid.uuid5(ns,'question:'+str(row['id']))),roles(row['mediaName'],row['otherMedias'],row['question'],choices,ids)))
    assert len(changes)==manifest['questions']
    def repair(entry):
        identifier, metadata=entry; key=f'private/v1/questions/{identifier}.json'
        response=s3.get_object(Bucket=bucket,Key=key); original=response['Body'].read(); data=json.loads(original)
        assert data['id']==identifier
        assert set(metadata['attachedMediaIds']+metadata['explanationMediaIds']) <= {m['id'] for m in data['media']}
        if all(data.get(k)==v for k,v in metadata.items()): return 0
        # Immutable, content-addressed backup; no content leaves private storage.
        digest=hashlib.sha256(original).hexdigest()
        backup=f'private/role-backups/v2/{identifier}/{digest}.json'
        s3.put_object(Bucket=bucket,Key=backup,Body=original,ContentType='application/json')
        data.update(metadata)
        body=json.dumps(data,ensure_ascii=False,separators=(',',':')).encode()
        s3.put_object(Bucket=bucket,Key=key,Body=body,ContentType='application/json',IfMatch=response['ETag'])
        check=json.loads(s3.get_object(Bucket=bucket,Key=key)['Body'].read())
        assert check==data
        return 1
    with ThreadPoolExecutor(max_workers=8) as pool: count=sum(pool.map(repair,changes))
    print(json.dumps({'verified':len(changes),'updated':count,'roleVersion':2,'privateBackups':True}))
