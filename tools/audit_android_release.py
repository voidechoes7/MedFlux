"""Inspect the distributed APK, without logging potentially sensitive matches."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import zipfile

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--apk',type=Path,required=True)
p.add_argument('--aapt',type=Path,required=True)
a=p.parse_args()
with zipfile.ZipFile(a.apk) as z:
 names=z.namelist()
 forbidden=[n for n in names if re.search(r'(^|/)(?:\.env(?:\..*)?|key\.properties|.*\.(?:db|sqlite|sqlite3|p12|jks|keystore))$|(^|/)(?:questions|media|private-symbols)/',n,re.I)]
 if forbidden: raise SystemExit('FAIL: private content or credentials inventory entry')
 scans=[n for n in names if n.endswith(('.dex','.so','.json','.xml','.txt','.yaml','.properties'))]
 signatures=[rb'sb_secret_[A-Za-z0-9_-]{20,}',rb'-----BEGIN (?:RSA |EC |ENCRYPTED )?PRIVATE KEY-----',rb'"type"\s*:\s*"service_account"']
 for name in scans:
  data=z.read(name)
  if any(re.search(pattern,data) for pattern in signatures):
   raise SystemExit('FAIL: possible server credential in APK; inspect privately')
  for token in re.findall(rb'eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}',data):
   import base64
   try:
    claims=json.loads(base64.urlsafe_b64decode(token.split(b'.')[1]+b'==='))
    if claims.get('role') in ('service_role','supabase_admin'): raise SystemExit('FAIL: privileged bearer token in APK')
   except (ValueError,UnicodeError): pass
 manifest=subprocess.check_output([str(a.aapt),'dump','xmltree',str(a.apk),'AndroidManifest.xml'],text=True)
 for field in ['allowBackup','fullBackupContent','usesCleartextTraffic']:
  if not re.search(r'android:'+field+r'\([^\n]*\)=\(type 0x12\)0x0',manifest):
   raise SystemExit('FAIL: Android '+field+' must be false')
 if re.search(r'android:debuggable\([^\n]*\)=\(type 0x12\)0xffffffff',manifest):
  raise SystemExit('FAIL: debuggable APK')
 print(json.dumps({'apkEntries':len(names),'sensitiveEntriesOrCredentialPatterns':0,'backupDisabled':True,'cleartextDisabled':True,'debuggable':False,'questionOrMediaBankBundled':False}))
