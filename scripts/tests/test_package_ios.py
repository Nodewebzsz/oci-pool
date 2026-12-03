import importlib.util
import os
from pathlib import Path
import plistlib
import tempfile
import subprocess
from unittest.mock import patch
import unittest
import zipfile

SCRIPT = Path(__file__).resolve().parents[1] / 'package_ios.py'


class PackageIOSTest(unittest.TestCase):
    def setUp(self):
        self.assertTrue(SCRIPT.is_file(), 'missing unsigned IPA packaging script')
        spec = importlib.util.spec_from_file_location('package_ios', SCRIPT)
        self.module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.module)
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.app = self.root / 'OciPoolIOS.app'
        self.app.mkdir()
        self.info = {'CFBundleExecutable': 'OciPoolIOS', 'CFBundleIdentifier': 'com.nodewebzsz.ocipool.ios',
                     'CFBundleShortVersionString': '1.1.67', 'CFBundleVersion': '67',
                     'CFBundleSupportedPlatforms': ['iPhoneOS']}
        self.write_info()
        exe = self.app / 'OciPoolIOS'
        exe.write_bytes(b'test device executable')
        exe.chmod(0o755)
        self.output = self.root / 'test.ipa'

    def write_info(self):
        with (self.app / 'Info.plist').open('wb') as handle:
            plistlib.dump(self.info, handle)

    def test_payload_cleans_signatures_and_profiles_without_mutating_app(self):
        for directory in [self.app, self.app / 'Frameworks/Test.framework']:
            (directory / '_CodeSignature').mkdir(parents=True)
            (directory / '_CodeSignature/CodeResources').write_text('old signature')
            (directory / 'embedded.mobileprovision').write_text('private signing profile')
        (self.app / 'Frameworks/Test.framework/Test').write_text('framework')
        os.symlink('Test', self.app / 'Frameworks/Test.framework/Link')
        self.module.package_app(self.app, self.output, '1.1.67', '67')
        with zipfile.ZipFile(self.output) as archive:
            self.assertIsNone(archive.testzip())
            self.assertIn('Payload/OciPoolIOS.app/Info.plist', archive.namelist())
            self.assertFalse(any('_CodeSignature' in n or n.endswith('.mobileprovision') for n in archive.namelist()))
            self.assertEqual(archive.getinfo('Payload/OciPoolIOS.app/OciPoolIOS').external_attr >> 16 & 0o777, 0o755)
            link = archive.getinfo('Payload/OciPoolIOS.app/Frameworks/Test.framework/Link')
            self.assertEqual(link.external_attr >> 16 & 0o170000, 0o120000)
        self.assertTrue((self.app / '_CodeSignature/CodeResources').exists())
        self.assertTrue((self.app / 'embedded.mobileprovision').exists())

    def test_rejects_simulator_without_overwriting_previous_artifact(self):
        self.output.write_bytes(b'previous good artifact')
        self.info['CFBundleSupportedPlatforms'] = ['iPhoneSimulator']
        self.write_info()
        with self.assertRaisesRegex(ValueError, 'iPhoneOS'):
            self.module.package_app(self.app, self.output, '1.1.67', '67')
        self.assertEqual(self.output.read_bytes(), b'previous good artifact')

    def test_rejects_wrong_release_or_build_version(self):
        for version, build in [('1.1.66', '67'), ('1.1.67', '65')]:
            with self.subTest(version=version, build=build), self.assertRaisesRegex(ValueError, 'version'):
                self.module.package_app(self.app, self.output, version, build)

    def test_rejects_unplanned_extensions(self):
        (self.app / 'PlugIns/Widget.appex').mkdir(parents=True)
        with self.assertRaisesRegex(ValueError, 'extension'):
            self.module.package_app(self.app, self.output, '1.1.67', '67')

    def test_build_failure_preserves_existing_ipa_and_uses_unsigned_release_settings(self):
        target = self.root / 'OciPool-iOS-1.1.67-unsigned.ipa'
        target.write_bytes(b'previous good artifact')
        with patch.object(self.module, 'ROOT', self.root), patch('sys.argv', [str(SCRIPT), '1.1.67', '--build-number', '67', '--output-dir', str(self.root)]), patch.object(self.module.subprocess, 'run', side_effect=subprocess.CalledProcessError(65, 'xcodebuild')) as build:
            with self.assertRaises(subprocess.CalledProcessError):
                self.module.main()
        command = build.call_args.args[0]
        self.assertIn('generic/platform=iOS', command)
        self.assertIn('Release', command)
        self.assertIn('CODE_SIGNING_ALLOWED=NO', command)
        self.assertIn('CODE_SIGNING_REQUIRED=NO', command)
        self.assertIn('MARKETING_VERSION=1.1.67', command)
        self.assertIn('CURRENT_PROJECT_VERSION=67', command)
        self.assertEqual(target.read_bytes(), b'previous good artifact')

    def test_validates_version_before_building(self):
        for invalid in ['1.2', '../1.2.3', '1.2.3;bad', '1.2.3\n']:
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                self.module.normalize_version(invalid)
        self.assertEqual(self.module.normalize_version('v1.1.67'), '1.1.67')


if __name__ == '__main__':
    unittest.main()
