#!/usr/bin/env python3
"""Build a device Release IPA for users to re-sign; no Apple credentials required."""
import argparse
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent


def normalize_version(value):
    version = value.removeprefix('v')
    if not re.fullmatch(r'(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)', version):
        raise ValueError('version must be X.Y.Z (optionally prefixed with v)')
    return version


def package_app(app, output, version, build_number):
    """Validate and package a copy, leaving the build and existing IPA intact on failure."""
    with (app / 'Info.plist').open('rb') as handle:
        info = plistlib.load(handle)
    if info.get('CFBundleSupportedPlatforms') != ['iPhoneOS']:
        raise ValueError('expected an iPhoneOS device app, not a simulator build')
    if (info.get('CFBundleShortVersionString'), info.get('CFBundleVersion')) != (version, build_number):
        raise ValueError('built app version does not match requested release/build version')
    executable = info.get('CFBundleExecutable', '')
    if not executable or Path(executable).name != executable or not (app / executable).is_file():
        raise ValueError('missing app executable')
    if any(app.rglob('*.appex')):
        raise ValueError('app extension detected: review signing capabilities before distributing')
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.ios-package-', dir=output.parent) as temp:
        staging = Path(temp)
        copied = staging / 'Payload' / app.name
        shutil.copytree(app, copied, symlinks=True)
        for path in sorted(copied.rglob('*'), reverse=True):
            if path.name == '_CodeSignature' and path.is_dir() and not path.is_symlink():
                shutil.rmtree(path)
            elif path.name.endswith('.mobileprovision') or path.name == '.DS_Store' or path.name.startswith('._'):
                if path.is_file() or path.is_symlink():
                    path.unlink()
        archive = staging / 'unsigned.ipa'
        subprocess.run(['/usr/bin/zip', '-q', '-r', '-y', '-X', str(archive), 'Payload'], cwd=staging, check=True)
        import zipfile
        with zipfile.ZipFile(archive) as zipped:
            if zipped.testzip() is not None:
                raise ValueError('IPA ZIP integrity check failed')
        os.replace(archive, output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('version', nargs='?', help='default: repository VERSION')
    parser.add_argument('--build-number', help='positive integer; default: git commit count')
    parser.add_argument('--output-dir', type=Path, default=ROOT / 'dist')
    args = parser.parse_args()
    version = normalize_version(args.version if args.version is not None else (ROOT / 'VERSION').read_text().strip())
    build_number = args.build_number or subprocess.check_output(
        ['git', 'rev-list', '--count', 'HEAD'], cwd=ROOT, text=True).strip()
    if not re.fullmatch(r'[1-9][0-9]*', build_number):
        raise ValueError('build number must be a positive integer')
    derived = ROOT / 'oci-pool-ios/.build/ipa/DerivedData'
    output = args.output_dir.expanduser().resolve() / f'OciPool-iOS-{version}-unsigned.ipa'
    print(f'==> Building iOS device Release {version} (build {build_number}), signing disabled', flush=True)
    subprocess.run([
        'xcodebuild', '-project', str(ROOT / 'oci-pool-ios/OciPoolIOS.xcodeproj'),
        '-scheme', 'OciPoolIOS', '-configuration', 'Release',
        '-destination', 'generic/platform=iOS', '-derivedDataPath', str(derived),
        'CODE_SIGNING_ALLOWED=NO', 'CODE_SIGNING_REQUIRED=NO', 'CODE_SIGN_IDENTITY=',
        f'MARKETING_VERSION={version}', f'CURRENT_PROJECT_VERSION={build_number}', 'build', '-quiet',
    ], cwd=ROOT, check=True)
    app = derived / 'Build/Products/Release-iphoneos/OciPoolIOS.app'
    # Validate the actual Mach-O platform as well as the bundle metadata.
    platforms = subprocess.check_output(['xcrun', 'vtool', '-show-build', str(app / 'OciPoolIOS')], text=True)
    if not re.search(r'platform\s+IOS\b', platforms) or 'IOSSIMULATOR' in platforms:
        raise ValueError('executable is not built for the iOS device platform')
    package_app(app, output, version, build_number)
    digest = hashlib.file_digest if hasattr(hashlib, 'file_digest') else None
    with output.open('rb') as handle:
        if digest:
            checksum = digest(handle, 'sha256').hexdigest()
        else:
            hasher = hashlib.sha256()
            for chunk in iter(lambda: handle.read(1024 * 1024), b''):
                hasher.update(chunk)
            checksum = hasher.hexdigest()
    print(f'==> {output}\nSHA-256: {checksum}\nUnsigned IPA: re-sign before installing on a device.')


if __name__ == '__main__':
    main()
