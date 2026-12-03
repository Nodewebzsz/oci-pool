"""Run the real release orchestrator in a disposable repository, without network or signing."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[2]


class ReleaseLocalTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.repo = self.root / 'repo'
        self.repo.mkdir()
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        self.log = self.root / 'gh.jsonl'
        for name in ['scripts/release_local.sh', 'scripts/package_ios.py']:
            target = self.repo / name
            target.parent.mkdir(exist_ok=True)
            shutil.copyfile(SOURCE / name, target)
        (self.repo / 'VERSION').write_text('1.2.3\n')
        (self.repo / 'oci-pool-mac').mkdir()
        (self.repo / 'oci-pool-mac/build-dmg.sh').write_text('''#!/bin/bash
set -eu
mkdir -p ../oci-server/target .build
printf jar > ../oci-server/target/oci-pool-release.jar
printf dmg > ".build/OciPool-$VERSION.dmg"
''')
        self.tool('gh', '''#!/usr/bin/env python3
import json,os,sys
with open(os.environ['TEST_GH_LOG'],'a') as f: f.write(json.dumps(sys.argv[1:])+'\\n')
if sys.argv[1:3] == ['release','view']: sys.exit(1)
if sys.argv[1:3] == ['run','list']: print('completed success')
''')
        self.tool('xcodebuild', '''#!/usr/bin/env python3
import os,pathlib,plistlib,sys
if os.environ.get('TEST_XCODE_FAIL'): sys.exit(65)
a=sys.argv
out=pathlib.Path(a[a.index('-derivedDataPath')+1])/'Build/Products/Release-iphoneos/OciPoolIOS.app'
out.mkdir(parents=True)
settings=dict(x.split('=',1) for x in a if '=' in x and not x.startswith('generic/'))
with (out/'Info.plist').open('wb') as f:
 plistlib.dump({'CFBundleExecutable':'OciPoolIOS','CFBundleIdentifier':'test.app','CFBundleSupportedPlatforms':['iPhoneOS'],'CFBundleShortVersionString':settings['MARKETING_VERSION'],'CFBundleVersion':settings['CURRENT_PROJECT_VERSION']},f)
(out/'OciPoolIOS').write_text('device fixture')
(out/'OciPoolIOS').chmod(0o755)
''')
        self.tool('xcrun', '#!/bin/sh\nprintf "platform IOS\\n"\n')
        self.tool('mvn', '#!/bin/sh\nexit 0\n')
        for args in [['init', '-q', '-b', 'master'], ['config', 'user.name', 'Test'], ['config', 'user.email', 'test@example.invalid'], ['add', '.'], ['commit', '-qm', 'fixture']]:
            self.git(*args)
        remote = self.root / 'remote.git'
        subprocess.run(['git', 'init', '-q', '--bare', str(remote)], check=True)
        self.git('remote', 'add', 'origin', str(remote))
        self.git('push', '-q', 'origin', 'master')
        self.env = {**os.environ, 'PATH': str(self.bin)+os.pathsep+os.environ['PATH'],
                    'TEST_GH_LOG': str(self.log), 'RELEASE_REPO': 'test/fixture',
                    'OCI_POOL_RELEASE_ENV': str(self.root/'absent.env'),
                    'MAXMIND_LICENSE_KEY': 'test-only', 'RELEASE_OUT_DIR': str(self.repo/'dist')}

    def tool(self, name, content):
        path = self.bin / name
        path.write_text(content)
        path.chmod(0o755)

    def git(self, *args):
        subprocess.run(['git', *args], cwd=self.repo, check=True, capture_output=True)

    def run_release(self, **extra):
        return subprocess.run(['bash', 'scripts/release_local.sh'], cwd=self.repo,
                              env={**self.env, **extra}, capture_output=True, text=True)

    def test_release_uploads_ipa_and_checksums_and_keeps_current_package(self):
        result = self.run_release()
        self.assertEqual(result.returncode, 0, result.stdout+result.stderr)
        calls = [json.loads(line) for line in self.log.read_text().splitlines()]
        uploads = [Path(c[3]).name for c in calls if c[:2] == ['release', 'upload']]
        self.assertEqual(uploads, ['oci-pool-release.jar', 'OciPool-1.2.3.dmg', 'OciPool-iOS-1.2.3-unsigned.ipa', 'SHA256SUMS.txt'])
        dist = self.repo/'dist'
        self.assertEqual(set(p.name for p in dist.iterdir()), set(uploads))
        self.assertIn('OciPool-iOS-1.2.3-unsigned.ipa', (dist/'SHA256SUMS.txt').read_text())
        subprocess.run(['shasum', '-a', '256', '-c', 'SHA256SUMS.txt'], cwd=dist, check=True, capture_output=True)
        self.assertTrue(any(c[:2] == ['release', 'edit'] and '--draft=false' in c for c in calls))

    def test_device_build_failure_never_creates_or_publishes_release(self):
        result = self.run_release(TEST_XCODE_FAIL='1')
        self.assertNotEqual(result.returncode, 0)
        calls = [json.loads(line) for line in self.log.read_text().splitlines()]
        self.assertFalse(any(c[:2] in [['release', 'create'], ['release', 'upload'], ['release', 'edit']] for c in calls))


if __name__ == '__main__':
    unittest.main()
