"""Content-stamp the public web shell after every successful Flutter build."""
from pathlib import Path
import hashlib, json, re, sys, shutil

TOKEN = '__QYNX_RELEASE__'
SHELL = ['index.html', 'flutter_bootstrap.js', 'qynx-sw.js', 'qynx-startup.js',
         'qynx-updates.js', 'qynx-passkeys.js', 'qynx-media-bridge.js', 'qynx-media-worker.js', '_headers']

def normalize(text):
    text = re.sub(r'qynx-builds/[a-f0-9]{16}/', 'qynx-builds/' + TOKEN + '/', text)
    text = re.sub(r'\?v=[A-Za-z0-9_-]+', '?v=' + TOKEN, text)
    text = re.sub(r"qynx-shell-[A-Za-z0-9_-]+", 'qynx-shell-' + TOKEN, text)
    return re.sub(r'(<meta name="qynx-release" content=")[^"]*(">)', r'\g<1>' + TOKEN + r'\g<2>', text)

def stamp(directory):
    directory = Path(directory)
    digest = hashlib.sha256()
    digest.update((directory / 'main.dart.js').read_bytes())
    for asset in sorted((directory / 'assets').rglob('*')):
        if asset.is_file():
            digest.update(asset.relative_to(directory).as_posix().encode())
            digest.update(asset.read_bytes())
    normalized = {name: normalize((directory / name).read_text()) for name in SHELL}
    for name, text in normalized.items():
        digest.update(name.encode()); digest.update(text.encode())
    revision = digest.hexdigest()[:16]
    for name, text in normalized.items():
        (directory / name).write_text(text.replace(TOKEN, revision))
    # Keep previous immutable release paths available to already-open clients.
    release = directory / 'qynx-builds' / revision
    release.mkdir(parents=True, exist_ok=True)
    for name in ['main.dart.js', 'flutter_bootstrap.js', 'qynx-startup.js',
                 'qynx-updates.js', 'qynx-passkeys.js', 'qynx-media-bridge.js']:
        shutil.copyfile(directory / name, release / name)
    shutil.copytree(directory / 'assets', release / 'assets', dirs_exist_ok=True)
    (directory / 'qynx-release.json').write_text(json.dumps({'revision': revision}) + '\n')
    return revision

if __name__ == '__main__':
    print(stamp(sys.argv[1]))
