import base64
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

AUDIT=Path(__file__).with_name('audit_windows_release.py')
class ReleaseAudit(unittest.TestCase):
 def run_audit(self,name=None,data=b''):
  with tempfile.TemporaryDirectory() as folder:
   root=Path(folder)
   (root/'QYNXQBank.exe').write_bytes(b'synthetic executable')
   (root/'flutter_windows.dll').write_bytes(b'synthetic runtime')
   if name:(root/name).write_bytes(data)
   return subprocess.run([sys.executable,str(AUDIT),str(root)],capture_output=True,text=True)
 def test_public_configuration_is_allowed(self):
  self.assertEqual(self.run_audit('app.so',b'sb_publishable_public_configuration').returncode,0)
 def test_private_content_formats_are_rejected(self):
  for name in ['content.sqlite3','questions.json','.env','bank.sql','debug.map','lesson.mp4']:
   with self.subTest(name=name):self.assertNotEqual(self.run_audit(name,b'private fixture').returncode,0)
 def test_privileged_credentials_are_rejected_without_echoing_them(self):
  payload=base64.urlsafe_b64encode(json.dumps({'role':'service_role'}).encode()).rstrip(b'=')
  for secret in [b'sb_secret_ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789',b'eyJhbGciOiJIUzI1NiJ9.'+payload+b'.signature']:
   with self.subTest():
    r=self.run_audit('app.so',secret)
    self.assertNotEqual(r.returncode,0)
    self.assertNotIn(secret.decode(),r.stdout+r.stderr)
if __name__=='__main__':unittest.main()
