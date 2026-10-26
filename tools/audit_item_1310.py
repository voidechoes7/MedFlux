"""Read-only comparison of one source item and its private converted exhibits."""
import os,json,uuid,sqlite3,tempfile,hashlib,re
from pathlib import Path
from html.parser import HTMLParser
import boto3
s=boto3.client('s3',endpoint_url='https://'+os.environ['R2_ACCOUNT_ID']+'.r2.cloudflarestorage.com',aws_access_key_id=os.environ['R2_ACCESS_KEY_ID'],aws_secret_access_key=os.environ['R2_SECRET_ACCESS_KEY'],region_name='auto');bucket='qynx-content-dev'
m=json.loads(Path('tools/manifest.private.json').read_text());qid=str(uuid.uuid5(uuid.UUID(m['idNamespace']),'question:1310'))
class Shape(HTMLParser):
 def __init__(self):super().__init__();self.tags=[];self.text=False;self.images=[]
 def handle_starttag(self,t,a):
  d=dict(a)
  if t=='img':self.images.append(d.get('src',''))
  if not self.text:self.tags.append({'tag':t,**{k:v for k,v in a if k in ('height','width','style','class')}})
 def handle_data(self,d):
  if d.strip():self.text=True
 def report(self,h):self.feed(h or '');return {'leadingTags':self.tags,'images':self.images,'htmlBytes':len(h or '')}
with tempfile.TemporaryDirectory() as d:
 p=Path(d)/'source.db';s.download_file(bucket,'Incoming/db.db',str(p));assert hashlib.sha256(p.read_bytes()).hexdigest()==m['sourceSha256']
 c=sqlite3.connect('file:'+str(p)+'?mode=ro',uri=True);row=c.execute('select explanation,mediaName,otherMedias from Questions where id=1310').fetchone();assert row
 obj=json.loads(s.get_object(Bucket=bucket,Key='private/v1/questions/'+qid+'.json')['Body'].read())
 report={'sourceId':1310,'source':Shape().report(row[0]),'converted':Shape().report(obj['explanationHtml']),'tableShape':re.sub(r'>[^<]+<',lambda match:'>Cell<' if match[0][1:-1].strip() else match[0],re.search(r'<table.*?</table>',row[0],re.S).group(0)),'attached':row[1:],'exhibits':[],'mutations':0}
 for media in obj.get('media',[]):
  h=s.head_object(Bucket=bucket,Key=media['key']);report['exhibits'].append({'id':media['id'],'bytes':h['ContentLength'],'mime':h.get('ContentType')})
 print(json.dumps(report,indent=2))
