"""Package a fixed source recovery copy, with no credentials or private content."""
from pathlib import Path
import hashlib
import json
import subprocess
import zipfile

root=Path(__file__).resolve().parents[1];out=root/'backup_helper/project-source.zip'
allowed=['lib','assets/branding','worker/src','supabase/migrations','supabase/schema','docs','tools','.github/workflows']
files=[]
for base in allowed:
 files.extend(p for p in (root/base).rglob('*') if p.is_file() and '__pycache__' not in p.parts)
files.extend((root/'backup_helper').glob('*.py'))
files.append(root/'backup_helper/recipient.json')
files.extend(root/n for n in ['README.md','analysis_options.yaml','pubspec.yaml','pubspec.lock','android-release.json','worker/wrangler.jsonc'])
with zipfile.ZipFile(out,'w',zipfile.ZIP_DEFLATED) as archive:
 for p in sorted(set(files)):
  if any(part.endswith(('.p12','.jks','.pem')) for part in p.parts):raise RuntimeError('Private material in source recovery selection')
  archive.write(p,p.relative_to(root))
commit=subprocess.check_output(['git','rev-parse','HEAD'],cwd=root,text=True).strip()
(out.parent/'source-manifest.json').write_text(json.dumps({'commit':commit,'sha256':hashlib.sha256(out.read_bytes()).hexdigest(),'version':'0.7.7'},indent=2))
