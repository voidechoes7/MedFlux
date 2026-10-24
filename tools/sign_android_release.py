"""Sign locally with the retained identity. Private credentials never enter CI."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile


def run(*args):
    return subprocess.check_output([str(x) for x in args], text=True, stderr=subprocess.STDOUT)


def package_info(aapt, apk):
    badging = run(aapt, 'dump', 'badging', apk)
    match = re.search(r"package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'", badging)
    if not match or 'application-debuggable' in badging:
        raise ValueError('Expected a non-debuggable Android release APK')
    return match[1], int(match[2]), match[3]


def certificate(jar, apk):
    result = run('java', '-jar', jar, 'verify', '--verbose', '--print-certs', apk)
    digests = {value.lower() for value in re.findall(
        r'(?m)^(?:Signer #\d+|V[\d.]+ Signer):? certificate SHA-256 digest: ([0-9a-fA-F]+)', result)}
    if not re.search(r'(?m)^Number of signers: 1$', result) or len(digests) != 1:
        raise ValueError('Expected exactly one verified release signer')
    return next(iter(digests))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for field in ('apk', 'keystore', 'password-file', 'tools', 'output'):
        parser.add_argument('--' + field, type=Path, required=True)
    parser.add_argument('--previous-apk', type=Path)
    parser.add_argument('--initial-migration', action='store_true')
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    identity = json.loads((root / 'android-release.json').read_text())
    aapt = args.tools / 'aapt'
    align = args.tools / 'zipalign'
    jar = args.tools / 'apksigner.jar'
    info = package_info(aapt, args.apk)
    version = re.search(r'^version:\s*(\S+)\+(\d+)\s*$', (root / 'pubspec.yaml').read_text(), re.M)
    if info != (identity['applicationId'], int(version[2]), version[1]):
        raise ValueError('APK package/version differs from the checked-in release identity')
    if args.initial_migration:
        if args.previous_apk or info[1] != identity['firstVersionCode']:
            raise ValueError('Initial migration is permitted only for the first permanent release')
    else:
        if not args.previous_apk:
            raise ValueError('Supply the preceding signed APK to validate update compatibility')
        old = package_info(aapt, args.previous_apk)
        if old[0] != info[0] or old[1] >= info[1]:
            raise ValueError('Update must keep its application ID and increase versionCode')
        if certificate(jar, args.previous_apk) != identity['certificateSha256']:
            raise ValueError('Previous APK uses a different signing certificate')
    if args.output.exists():
        raise ValueError('Refusing to overwrite an existing signed APK')
    with zipfile.ZipFile(args.apk) as archive:
        for name in archive.namelist():
            if re.search(r'(^|/)(db\.db|media/.*|database/local/.*|content\.db|.*\.sqlite|.*\.p12|.*\.jks)$', name, re.I):
                raise ValueError('Private content or signing material found inside APK')
    run(align, '-c', '-P', '16', '4', args.apk)
    with tempfile.TemporaryDirectory(prefix='qynx-sign-') as temporary:
        signed = Path(temporary) / 'signed.apk'
        run('java', '-jar', jar, 'sign', '--ks', args.keystore,
            '--ks-key-alias', identity['keyAlias'], '--ks-pass', 'file:' + str(args.password_file.resolve()),
            '--v4-signing-enabled', 'false', '--out', signed, args.apk)
        if certificate(jar, signed) != identity['certificateSha256']:
            raise ValueError('Signing certificate is not the retained QYNX identity')
        run(align, '-c', '-P', '16', '4', signed)
        args.output.write_bytes(signed.read_bytes())
    report = dict(applicationId=info[0], versionCode=info[1], versionName=info[2],
                  certificateSha256=identity['certificateSha256'],
                  apkSha256=hashlib.sha256(args.output.read_bytes()).hexdigest(),
                  sizeBytes=args.output.stat().st_size,
                  previousVersionCode=None if args.initial_migration else old[1])
    args.output.with_suffix('.release.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report))


if __name__ == '__main__':
    main()
