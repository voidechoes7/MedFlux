import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
spec=importlib.util.spec_from_file_location('guard',Path(__file__).resolve().parents[1]/'tools/check_pwa_deploy_config.py');guard=importlib.util.module_from_spec(spec);spec.loader.exec_module(guard)
class DeployConfigTests(unittest.TestCase):
 def test_frontend_only_target(self):
  self.assertEqual(guard.check(Path(__file__).resolve().parents[1]/'deploy/pwa/wrangler.jsonc'),[])
  self.assertEqual(guard.check(Path(__file__).resolve().parents[1]/'deploy/pwa/wrangler.medflux.jsonc'),[])
 def test_backend_and_privileged_capabilities_rejected(self):
  original={'name':'qynx-pwa-web','compatibility_date':'2026-11-11','assets':{'directory':'../../build/web','not_found_handling':'single-page-application'}}
  variants=[{**original,'name':'qynx-medical-qbank'},{**original,'r2_buckets':[]},{**original,'main':'../../worker/src/index.mjs'},{**original,'vars':{}},{**original,'assets':{'directory':'../..'}}]
  with tempfile.TemporaryDirectory() as temp:
   file=Path(temp)/'config.json'
   for config in variants:
    file.write_text(json.dumps(config));self.assertTrue(guard.check(file))
if __name__=='__main__':unittest.main()
