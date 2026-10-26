import datetime as dt
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

spec=importlib.util.spec_from_file_location('helper',Path(__file__).with_name('qynx_backup.py'));helper=importlib.util.module_from_spec(spec);spec.loader.exec_module(helper)

class HelperTests(unittest.TestCase):
 def test_weekly_not_hourly(self):
  now=dt.datetime(2070,1,8,tzinfo=dt.timezone.utc)
  self.assertTrue(helper.due({},now))
  self.assertFalse(helper.due({'lastSuccess':(now-dt.timedelta(days=6)).isoformat()},now))
  self.assertTrue(helper.due({'lastSuccess':(now-dt.timedelta(days=7)).isoformat()},now))
 def test_plaintext_or_foreign_recipient_is_rejected(self):
  fp='A'*40
  for data in [{},{'fingerprint':fp,'format':'qynx-general-encrypted','version':1,'ciphertext':'{"private":"data"}'}]:
   with self.assertRaises(ValueError):helper.validate_archive(data,fp)
 def test_real_postgres_archive(self):
  import os
  fixture=os.environ.get('QYNX_SYNTHETIC_ARCHIVE')
  if not fixture:self.skipTest('PostgreSQL integration creates this synthetic encrypted fixture')
  data=json.loads(Path(fixture).read_text());content,name=helper.validate_archive(data,data['fingerprint'])
  self.assertTrue(content.startswith(b'-----BEGIN PGP MESSAGE-----'));self.assertTrue(name.endswith('.asc'))
  with tempfile.TemporaryDirectory() as folder:
   path,_=helper.write_encrypted(data,folder,data['fingerprint']);self.assertEqual(path.read_bytes(),content)
   with self.assertRaises(RuntimeError):helper.write_encrypted(data,folder,data['fingerprint'])
  with self.assertRaises(ValueError):helper.validate_archive({**data,'filename':'../../secret.asc'},data['fingerprint'])
 def test_recovery_private_material_is_not_in_helper(self):
  recipient=json.loads(Path(__file__).with_name('recipient.json').read_text())
  self.assertNotIn('PRIVATE',recipient['publicKey']);self.assertNotIn('passphrase',recipient)

if __name__=='__main__':unittest.main()
