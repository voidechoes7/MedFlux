import base64
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
spec = importlib.util.spec_from_file_location('guard', Path(__file__).resolve().parents[1] / 'tools/check_pwa_public_release.py')
guard = importlib.util.module_from_spec(spec); spec.loader.exec_module(guard)

class PublicReleaseTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(); self.root = Path(self.temp.name)
        self.addCleanup(self.temp.cleanup)
        revision = 'a' * 16
        (self.root / 'index.html').write_text(f'qynx-builds/{revision}/main.dart.js')
        (self.root / 'qynx-release.json').write_text(json.dumps({'revision': revision}))
        (self.root / 'main.dart.js').write_text('public client code')
        folder = self.root / 'qynx-builds' / revision; folder.mkdir(parents=True)
        (folder / 'main.dart.js').write_text('public client code')
    def test_public_publishable_config_allowed(self):
        (self.root / 'config.js').write_text('sb_publishable_example_public')
        self.assertEqual(guard.inspect(self.root), [])
    def test_private_files_and_source_maps_rejected(self):
        for name in ['DB.db', 'questions.json', 'video.mp4', '.env.production', 'main.dart.js.map']:
            file = self.root / name; file.write_text('synthetic')
            self.assertTrue(guard.inspect(self.root)); file.unlink()
    def test_privileged_key_rejected_without_echoing_it(self):
        value = 'sb_secret_' + 'synthetic' * 4
        (self.root / 'leak.js').write_text(value)
        issues = guard.inspect(self.root)
        self.assertTrue(issues); self.assertNotIn(value, '\n'.join(issues))
    def test_service_role_jwt_rejected(self):
        enc = lambda v: base64.urlsafe_b64encode(json.dumps(v).encode()).decode().rstrip('=')
        value = enc({'alg': 'HS256'}) + '.' + enc({'role': 'service_role'}) + '.synthetic'
        (self.root / 'leak.js').write_text(value)
        self.assertTrue(any('service-role' in issue for issue in guard.inspect(self.root)))
    def test_mixed_bundle_rejected(self):
        (self.root / 'main.dart.js').write_text('different release')
        self.assertTrue(guard.inspect(self.root))
    def test_security_headers_enforced_when_present(self):
        (self.root / '_headers').write_text('/*\n  X-Frame-Options: DENY\n')
        issues = guard.inspect(self.root)
        self.assertTrue(any('Strict-Transport-Security' in i for i in issues))
        self.assertTrue(any('Content-Security-Policy' in i for i in issues))
        (self.root / '_headers').write_text((Path(__file__).resolve().parents[1] / 'tools/web-shell/_headers').read_text())
        self.assertEqual(guard.inspect(self.root), [])

if __name__ == '__main__': unittest.main()

