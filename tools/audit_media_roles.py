"""Read-only media role audit; prints identifiers/counts, never question content."""
import boto3, os, json, hashlib, sqlite3, tempfile, re, uuid
from collections import Counter
from pathlib import Path
from audit_qynx_media import ImageSources, canonical_name
s3=boto3.client('s3',endpoint_url='https://'+os.environ['R2_ACCOUNT_ID']+'.r2.cloudflarestorage.com',aws_access_key_id=os.environ['R2_ACCESS_KEY_ID'],aws_secret_access_key=os.environ['R2_SECRET_ACCESS_KEY'],region_name='auto')
m=json.loads(Path('tools/manifest.private.json').read_text())
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'source.db';s3.download_file('qynx-content-dev','Incoming/db.db',str(p))
 assert hashlib.sha256(p.read_bytes()).hexdigest()==m['sourceSha256']
 c=sqlite3.connect('file:'+str(p)+'?mode=ro',uri=True);c.row_factory=sqlite3.Row
 def refs(html):
  p=ImageSources();p.feed(html or '');return {canonical_name(x) for x in p.sources}
 counts=Counter()
 for r in c.execute('select id,question,explanation,mediaName,otherMedias from Questions'):
  stem=refs(r['question']); choice=set()
  for a in c.execute('select answerText from Answers where qId=?',(r['id'],)):choice|=refs(a[0])
  explanation=refs(r['explanation']);main=canonical_name(r['mediaName'] or '')
  others={canonical_name(v.strip()) for v in (r['otherMedias'] or '').split(',') if v.strip()}
  counts['questions']+=1;counts['with_main']+=bool(main);counts['main_in_stem']+=bool(main and main in stem)
  counts['main_in_explanation_only']+=bool(main and main in explanation and main not in stem|choice)
  counts['main_unreferenced']+=bool(main and main not in stem|choice|explanation)
  counts['others_total']+=len(others);counts['others_in_stem_choice']+=len(others&(stem|choice));counts['others_explanation_only']+=len((others&explanation)-(stem|choice));counts['others_unreferenced']+=len(others-(stem|choice|explanation))
  if r['id']==7661:
   row=c.execute('select parentQId,questionType,questionFormatType from Questions where id=7661').fetchone()
   print(json.dumps({'item':7661,'parent':row[0],'type':row[1],'format':row[2]}))
   for a in c.execute('select answerId,answerText from Answers where qId=7661'):
    markup=a[1] or ''
    shape=re.sub(r'>[^<]+', '>TEXT',markup)
    print(json.dumps({'answerId':a[0],'length':len(markup),'shape':shape[:1200]}))
  if r['id'] in (7214,7215,15425):
   from html.parser import HTMLParser
   class Links(HTMLParser):
    def handle_starttag(self,tag,attrs):
     if tag=='a': print(json.dumps({'item':r['id'],'anchorAttrs':dict(attrs)}))
   Links().feed(r['question'] or '')
   row=c.execute('select parentQId,questionType,questionFormatType from Questions where id=?',(r['id'],)).fetchone()
   qid=str(uuid.uuid5(uuid.UUID(m['idNamespace']),f'question:{r["id"]}'))
   # Use the same deterministic UUID rule as the import, then inspect its source.
   print(json.dumps({'item':r['id'],'parent':row[0],'type':row[1],'format':row[2],
     'main':r['mediaName'],'othersCount':len(others),'stemLength':len(r['question'] or ''),
     'explanationLength':len(r['explanation'] or ''),'choices':c.execute('select count(*) from Answers where qId=?',(r['id'],)).fetchone()[0]}))
 if r['id']==13911:
   print(json.dumps({'item':13911,'stem_images':len(stem),'choice_images':len(choice),'explanation_images':len(explanation),'main_in_stem':main in stem,'main_in_explanation':main in explanation,'others':len(others),'others_in_explanation':len(others&explanation),'others_unreferenced':len(others-(stem|choice|explanation))}))
 print(json.dumps(dict(counts),sort_keys=True))
 print(json.dumps({'selfParents':[r[0] for r in c.execute('select id from Questions where parentQId=id')]}))
 for item,qid in [(7214,'f710bf2c-893d-52b4-bbd2-8ec468345e66'),(7215,'bbb717f5-2685-5c3a-a0c1-36a8d09fdce1'),(15425,'900e4092-061a-57a4-a563-23752485a053')]:
  obj=s3.get_object(Bucket='qynx-content-dev',Key=f'private/v1/questions/{qid}.json')
  content=json.loads(obj['Body'].read())
  print(json.dumps({'item':item,'objectBytes':obj['ContentLength'],'parentQuestionId':content.get('parentQuestionId'),
    'mediaRoleVersion':content.get('mediaRoleVersion'),'attached':content.get('attachedMediaIds'),
    'explanationMediaCount':len(content.get('explanationMediaIds',[])),'mediaCount':len(content.get('media',[]))}))
 large=[]
 for page in s3.get_paginator('list_objects_v2').paginate(Bucket='qynx-content-dev',Prefix='private/v1/questions/'):
  large.extend({'id':Path(o['Key']).stem,'bytes':o['Size']} for o in page.get('Contents',[]) if o['Size']>200000)
 print(json.dumps({'oversizedQuestionObjects':large}))
