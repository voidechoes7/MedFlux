"""Version only public runtime assets; do not rewrite or migrate user storage."""
from pathlib import Path
import hashlib,json
root=Path(__file__).resolve().parents[1]
web=root/'build/web'
hash=hashlib.sha256((web/'main.dart.js').read_bytes()).hexdigest()[:16]
p=web/'flutter_bootstrap.js';s=p.read_text();assert '"mainJsPath":"main.dart.js"' in s
p.write_text(s.replace('"mainJsPath":"main.dart.js"',f'"mainJsPath":"main.dart.js?v={hash}"'))
p=web/'index.html';s=p.read_text()
for name in ['flutter_bootstrap.js','qynx-passkeys.js','qynx-media-bridge.js']:
 s=s.replace(f'src="{name}"',f'src="{name}?v={hash}"')
p.write_text(s)
p=web/'qynx-sw.js';s=p.read_text().replace("qynx-shell-083-responsive6'",f"qynx-shell-083-responsive6-{hash}'").replace("importScripts('/qynx-media-worker.js')",f"importScripts('/qynx-media-worker.js?v={hash}')");p.write_text(s)
p=web/'version.json';v=json.loads(p.read_text());v['qynx_web_revision']='responsive6';p.write_text(json.dumps(v))
print('Prepared release-specific public runtime cache:',hash)
