import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
NATIVE = ['oci-pool-mac/project.yml', 'oci-pool-mac/OciPool/Info.plist',
          'oci-pool-mac/OciPool.xcodeproj/project.pbxproj', 'oci-pool-ios/OciPoolIOS.xcodeproj/project.pbxproj']


class VersionSyncTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        for name in ['VERSION', 'tools/bump-version.sh', 'oci-server/src/main/resources/application.yml', *NATIVE, 'tools/sync-version.py']:
            source = ROOT / name
            if source.exists():
                target = self.root / name
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(source, target)
        (self.root/'VERSION').write_text('1.2.3\n')

    def bump(self, *args):
        env = dict(os.environ)
        env.pop('VERSION', None)
        return subprocess.run(['bash', 'tools/bump-version.sh', *args], cwd=self.root, env=env, text=True, capture_output=True)

    def assert_versions(self, expected):
        self.assertEqual((self.root/'VERSION').read_text().strip(), expected)
        server = (self.root/'oci-server/src/main/resources/application.yml').read_text()
        self.assertIn('  version: '+expected+'\n', server)
        self.assertIn('  ssh-version: v-'+expected+'\n', server)
        for name in NATIVE:
            text = (self.root/name).read_text()
            if name.endswith('pbxproj'):
                versions = re.findall(r'MARKETING_VERSION = ([^;]+);', text)
            elif name.endswith('.yml'):
                versions = re.findall(r'(?:MARKETING_VERSION|CFBundleShortVersionString): "([^"]+)"', text)
            else:
                versions = re.findall(r'<key>CFBundleShortVersionString</key>\s*<string>([^<]+)</string>', text)
            self.assertTrue(versions, name)
            self.assertTrue(all(v == expected for v in versions), (name, versions))

    def test_patch_bump_updates_server_and_every_native_build_configuration(self):
        result = self.bump()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), '1.2.4')
        self.assert_versions('1.2.4')

    def test_explicit_version_updates_all_platforms(self):
        result = self.bump('v2.3.45')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assert_versions('2.3.45')

    def test_check_detects_drift_without_rewriting_files(self):
        self.assertEqual(self.bump().returncode, 0)
        command = ['python3', 'tools/sync-version.py', '--check']
        self.assertEqual(subprocess.run(command, cwd=self.root, capture_output=True).returncode, 0)
        target = self.root/'oci-pool-mac/project.yml'
        target.write_text(target.read_text().replace('1.2.4', '0.0.1'))
        before = target.read_bytes()
        check = subprocess.run(command, cwd=self.root, capture_output=True, text=True)
        self.assertEqual(check.returncode, 1)
        self.assertIn('oci-pool-mac/project.yml', check.stderr)
        self.assertEqual(target.read_bytes(), before)

    def test_invalid_version_preserves_all_files(self):
        before = {p: p.read_bytes() for p in self.root.rglob('*') if p.is_file()}
        result = self.bump('broken')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(before, {p:p.read_bytes() for p in before})


if __name__ == '__main__':
    unittest.main()
