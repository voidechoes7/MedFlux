"""Read-only inventory and bounded full decode of all private video/audio objects."""
import os,json,tempfile,subprocess
from pathlib import Path
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import boto3
s3=boto3.client('s3',endpoint_url='https://'+os.environ['R2_ACCOUNT_ID']+'.r2.cloudflarestorage.com',aws_access_key_id=os.environ['R2_ACCESS_KEY_ID'],aws_secret_access_key=os.environ['R2_SECRET_ACCESS_KEY'],region_name='auto')
bucket='qynx-content-dev';inventory=[]
for page in s3.get_paginator('list_objects_v2').paginate(Bucket=bucket,Prefix='private/v1/media/'):
 inventory.extend(page.get('Contents',[]))
counts=Counter(Path(o['Key']).suffix for o in inventory)
av=[o for o in inventory if Path(o['Key']).suffix in {'.mp4','.mp3'}]
print(json.dumps({'objects':len(inventory),'byExtension':dict(counts),'audioVideoObjects':len(av),'maximumAudioVideoBytes':max((o['Size'] for o in av),default=0)}),flush=True)
def check(o):
 report={'id':Path(o['Key']).stem,'bytes':o['Size']}
 if o['Size']>80_000_000 or o['Size']<=0:return {**report,'status':'outsidePlaybackSizeBound'}
 with tempfile.TemporaryDirectory() as tmp:
  p=Path(tmp)/('media'+Path(o['Key']).suffix);s3.download_file(bucket,o['Key'],str(p))
  assert p.stat().st_size==o['Size']
  probe=subprocess.run(['ffprobe','-protocol_whitelist','file,pipe','-v','error','-show_entries','format=duration:stream=codec_type,codec_name,pix_fmt','-of','json',str(p)],capture_output=True,text=True,timeout=40)
  if probe.returncode:return {**report,'status':'invalidContainer'}
  data=json.loads(probe.stdout);report.update(duration=data.get('format',{}).get('duration'),streams=data.get('streams',[]))
  try:
   decode=subprocess.run(['ffmpeg','-nostdin','-protocol_whitelist','file,pipe','-v','error','-xerror','-threads','1','-i',str(p),'-map','0:v:0?','-map','0:a:0?','-vsync','0','-f','null','-'],capture_output=True,timeout=120)
   result={**report,'status':'decodes' if decode.returncode==0 and report['streams'] else 'decodeFailure'}
  except subprocess.TimeoutExpired:
   result={**report,'status':'decodeBudgetExceeded'}
  print(json.dumps(result),flush=True)
  return result
with ThreadPoolExecutor(max_workers=2) as pool:results=list(pool.map(check,av))
report={'mutations':0,'objects':len(inventory),'byExtension':dict(counts),'audioVideoObjects':len(av),'audioVideoBytes':sum(o['Size'] for o in av),'maximumAudioVideoBytes':max((o['Size'] for o in av),default=0),'results':results}
Path('build').mkdir(exist_ok=True);Path('build/all-av-082.json').write_text(json.dumps(report,indent=2));print(json.dumps(report,indent=2))
