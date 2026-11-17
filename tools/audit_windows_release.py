"""Reject private keys, privileged API keys, question banks and debug files in the Windows release."""
import argparse
import base64
import json
from pathlib import Path
import re
parser=argparse.ArgumentParser();parser.add_argument('directory',type=Path);args=parser.parse_args()
files=[p for p in args.directory.rglob('*') if p.is_file()]
assert (args.directory/'QYNXQBank.exe').exists(),'Missing QYNX executable'
assert (args.directory/'flutter_windows.dll').exists(),'Missing Flutter runtime'
findings=[]
for path in files:
 name=path.relative_to(args.directory).as_posix()
 if re.search(r'\.(?:p12|pfx|jks|pem|db|sqlite|sqlite3|sql|map|pdb|mp4|mp3|zip|tar|gz)$',name,re.I) or re.search(r'(^|/)(?:private|secrets|content|media)/',name,re.I):findings.append(name)
 if path.name.lower() in {'questions.json','qbank.json','full_bank.json','backup.json'} or path.name.startswith('.env'):findings.append(name)
 data=path.read_bytes()
 if re.search(rb'-----BEGIN (?:PGP PRIVATE KEY BLOCK|(?:RSA |ENCRYPTED )?PRIVATE KEY)-----[\r\n]+(?:[^\r\n]{0,100}[\r\n]+){0,3}[A-Za-z0-9+/]{40,}|sb_secret_(?!test\b)[A-Za-z0-9_-]{12,}',data):findings.append(name)
 for token in re.findall(rb'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+',data):
  try:
   payload=token.split(b'.')[1]
   if json.loads(base64.urlsafe_b64decode(payload+b'='*(-len(payload)%4))).get('role')=='service_role':findings.append(name)
  except (ValueError,UnicodeError,TypeError,AttributeError):pass
assert not findings,'Refusing a release containing private content or credentials: '+', '.join(sorted(set(findings)))
print('Windows bundle verified: executable and runtime present; no privileged key, private recovery/signing material, bank or debug symbols.')

