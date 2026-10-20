#!/usr/bin/env python3
"""One-time PRIVATE identity creation. NEVER run to update an existing app.

For updates restore the existing encrypted .p12 and password instead. Generated
secrets live outside source control and are not printed to the console.
"""
import argparse
import os
from pathlib import Path
import secrets
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--new-identity', action='store_true', required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    parser.add_argument('--properties', type=Path, required=True)
    args = parser.parse_args()
    output = args.output_dir.resolve()
    output.mkdir(mode=0o700, parents=True, exist_ok=True)
    key = output / 'NEO_QBANK_Android_signing_key.p12'
    password_file = output / 'NEO_QBANK_Android_signing_password.txt'
    if key.exists() or password_file.exists() or args.properties.exists():
        raise SystemExit('Refusing to overwrite an existing signing identity or configuration.')
    password = secrets.token_urlsafe(36)
    env = dict(os.environ, NEO_PRIVATE_KEY_PASSWORD=password)
    subprocess.run([
        'keytool', '-genkeypair', '-keystore', str(key), '-storetype', 'PKCS12',
        '-storepass:env', 'NEO_PRIVATE_KEY_PASSWORD', '-keypass:env', 'NEO_PRIVATE_KEY_PASSWORD',
        '-alias', 'neo-qbank', '-keyalg', 'RSA', '-keysize', '3072', '-validity', '10000',
        '-dname', 'CN=NEO-QBANK Private Study, O=Personal Offline Project',
    ], check=True, env=env)
    key.chmod(0o600)
    # Generated random secret artifacts, not source code. Store separately from
    # the encrypted key in a password manager; never put either into GitHub.
    with password_file.open('x') as handle:
        handle.write('NEO-QBANK permanent Android signing password\n\n' + password +
                     '\n\nAlias: neo-qbank\nKeep this in your password manager. Do not upload to GitHub.\n')
    password_file.chmod(0o600)
    args.properties.parent.mkdir(parents=True, exist_ok=True)
    with args.properties.open('x') as handle:
        handle.write(f'storeFile={key.as_posix()}\nstorePassword={password}\n'
                     f'keyAlias=neo-qbank\nkeyPassword={password}\n')
    args.properties.chmod(0o600)
    print('Created encrypted signing key and separate password file. Back up both privately.')


if __name__ == '__main__':
    main()
