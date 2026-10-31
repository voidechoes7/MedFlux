from pathlib import Path
import json
import shutil
from PIL import Image

root = Path(__file__).resolve().parents[1]
web = root / 'web'
web.mkdir(exist_ok=True)
icons = web / 'icons'
icons.mkdir(exist_ok=True)
im = Image.open(root / 'assets/branding/qynx_logo.jpg').convert('RGB')
for size in [192, 512]:
    im.resize((size, size)).save(icons / f'qynx-{size}.png')
(web / 'manifest.json').write_text(json.dumps({
    'id': '/', 'name': 'QYNX QBank', 'short_name': 'QYNX',
    'start_url': '/', 'scope': '/', 'display': 'standalone',
    'background_color': '#071322', 'theme_color': '#071322',
    'icons': [{'src': f'icons/qynx-{n}.png', 'sizes': f'{n}x{n}', 'type': 'image/png'} for n in [192, 512]]
}))
# Preserve the tested startup/cache optimizations in future Flutter rebuilds.
for source in (root / 'tools/web-shell').iterdir():
    if source.is_file():
        shutil.copyfile(source, web / source.name)
for name in ['qynx-media-bridge.js', 'qynx-media-worker.js', 'qynx-passkeys.js']:
    shutil.copyfile(root / 'tools' / name, web / name)
