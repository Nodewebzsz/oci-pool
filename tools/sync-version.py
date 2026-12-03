#!/usr/bin/env python3
"""Synchronize tracked platform version defaults from the repository VERSION file."""
import argparse
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='fail on drift without modifying files')
    args = parser.parse_args()
    version = (ROOT / 'VERSION').read_text().strip()
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version):
        raise ValueError('VERSION must contain x.y.z')
    rules = {
        'oci-server/src/main/resources/application.yml': [
            (r'(^oci:\n  version: )[^\n]+(\n  ssh-version: )[^\n]+', lambda m: m[1] + version + m[2] + 'v-' + version)],
        'oci-pool-mac/project.yml': [
            (r'((?:MARKETING_VERSION|CFBundleShortVersionString): ")[^"]+(\")', lambda m: m[1] + version + m[2])],
        'oci-pool-mac/OciPool/Info.plist': [
            (r'(<key>CFBundleShortVersionString</key>\s*<string>)[^<]+(</string>)', lambda m: m[1] + version + m[2])],
        'oci-pool-mac/OciPool.xcodeproj/project.pbxproj': [
            (r'(MARKETING_VERSION = )[^;]+(;)', lambda m: m[1] + version + m[2])],
        'oci-pool-ios/OciPoolIOS.xcodeproj/project.pbxproj': [
            (r'(MARKETING_VERSION = )[^;]+(;)', lambda m: m[1] + version + m[2])],
    }
    changes = []
    # Validate every target before writing any file.
    for name, replacements in rules.items():
        path = ROOT / name
        before = after = path.read_text()
        for pattern, replacement in replacements:
            after, count = re.subn(pattern, replacement, after, flags=re.MULTILINE)
            if not count:
                raise ValueError('missing version field: ' + name)
        if after != before:
            changes.append((path, after))
    if args.check:
        for path, _ in changes:
            print('version drift: ' + str(path.relative_to(ROOT)), file=sys.stderr)
        return int(bool(changes))
    for path, after in changes:
        path.write_text(after)
    return 0


if __name__ == '__main__':
    sys.exit(main())
