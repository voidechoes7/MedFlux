"""Fail a public web release on known private artifacts or privileged key formats.
This is a release guard, not a complete secret scanner or an authorization audit.
"""
from pathlib import Path
import base64
import json
import re
import sys

SECRET = re.compile(rb'sb_secret_[A-Za-z0-9_-]{20,}|-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----')
JWT = re.compile(rb'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+')
PRIVATE_SUFFIX = {'.db', '.sqlite', '.sqlite3', '.sql', '.pem', '.key', '.p12', '.pfx', '.map', '.mp4', '.mkv', '.mp3', '.apk', '.exe', '.zip', '.tar', '.gz'}
PRIVATE_NAMES = {'questions.json', 'qbank.json', 'full_bank.json', 'backup.json', 'service-account.json'}

def inspect(root):
    root = Path(root)
    if not root.is_dir():
        return ['web output directory missing']
    problems = []
    if not (root / 'index.html').is_file():
        problems.append('index.html missing')
    for file in root.rglob('*'):
        name = file.relative_to(root).as_posix()
        if file.is_symlink():
            problems.append(f'{name}: symlink is not allowed'); continue
        if not file.is_file():
            continue
        if file.suffix.lower() in PRIVATE_SUFFIX or file.name.lower() in PRIVATE_NAMES or file.name.startswith('.env') or any(p in {'.git', 'node_modules', 'supabase'} for p in file.relative_to(root).parts):
            problems.append(f'{name}: private artifact is not allowed'); continue
        data = file.read_bytes()
        if SECRET.search(data):
            problems.append(f'{name}: privileged key material detected')
        for token in JWT.findall(data):
            try:
                payload = token.split(b'.')[1]
                claims = json.loads(base64.urlsafe_b64decode(payload + b'=' * (-len(payload) % 4)))
                if claims.get('role') == 'service_role':
                    problems.append(f'{name}: service-role JWT detected')
            except (ValueError, UnicodeError, TypeError, AttributeError):
                continue
    try:
        revision = json.loads((root / 'qynx-release.json').read_text())['revision']
        assert re.fullmatch('[a-f0-9]{16}', revision)
        assert f'qynx-builds/{revision}/' in (root / 'index.html').read_text()
        assert (root / f'qynx-builds/{revision}/main.dart.js').read_bytes() == (root / 'main.dart.js').read_bytes()
    except (OSError, ValueError, KeyError, AssertionError, TypeError):
        problems.append('release stamp or immutable app bundle is invalid')
    headers_file = root / '_headers'
    if headers_file.is_file():
        headers_text = headers_file.read_text(encoding='utf-8', errors='replace')
        for required in (
            'Strict-Transport-Security:',
            'Content-Security-Policy:',
            'X-Frame-Options:',
            'X-Content-Type-Options:',
        ):
            if required not in headers_text:
                problems.append(f'_headers: missing required security header {required}')
    return problems

if __name__ == '__main__':
    issues = inspect(sys.argv[1] if len(sys.argv) > 1 else 'build/web')
    for issue in issues:
        print(issue)  # Never print token values or file contents.
    print('Public release guard: ' + ('FAILED' if issues else 'passed'))
    raise SystemExit(bool(issues))

