"""Fail closed if a frontend release could target the private API Worker."""
import json
from pathlib import Path
import sys

ALLOWED_FRONTEND_TARGETS = {'qynx-pwa-web', 'medflux-pwa-web'}

def check(path):
    path = Path(path)
    try:
        data = json.loads(path.read_text())
    except (OSError, ValueError):
        return ['frontend config must be valid JSON']
    # Restrict the entire shape, not just the Worker name. No secrets, bindings,
    # routes, environments or backend entrypoint can ride with a static release.
    if set(data) != {'name', 'compatibility_date', 'assets'}:
        return ['frontend config contains unexpected deployment capabilities']
    if data['name'] not in ALLOWED_FRONTEND_TARGETS:
        return ['frontend deployment target must be qynx-pwa-web or medflux-pwa-web']
    if data['assets'] != {'directory':'../../build/web', 'not_found_handling':'single-page-application'}:
        return ['frontend deployment must use only build/web static assets']
    return []

if __name__ == '__main__':
    errors = check(sys.argv[1] if len(sys.argv)>1 else 'deploy/pwa/wrangler.jsonc')
    for error in errors: print(error)
    print('Frontend target check: ' + ('FAILED' if errors else 'passed'))
    raise SystemExit(bool(errors))
