import datetime
import pathlib
import plistlib
import unittest
import json
import re
import subprocess

from prepare_ios_signing import BUNDLE_ID, configure, validate


class SigningTests(unittest.TestCase):
    def setUp(self):
        self.profile = {
            'UUID': '12345678-1234-1234-1234-123456789ABC',
            'TeamIdentifier': ['ABCDEFGHIJ'],
            'ApplicationIdentifierPrefix': ['ABCDEFGHIJ'],
            'ExpirationDate': datetime.datetime.now() + datetime.timedelta(days=30),
            'Entitlements': {
                'application-identifier': f'ABCDEFGHIJ.{BUNDLE_ID}',
                'com.apple.developer.healthkit': True,
                'get-task-allow': False,
            },
        }

    def test_valid_app_store_profile_and_reject_bad_inputs(self):
        validate(self.profile, 'ABCDEFGHIJ', '1.0.1', '42')
        for team, version, build in [('WRONG', '1.0.1', '42'),
                                     ('ABCDEFGHIJ', '1.0.1; echo bad', '42'),
                                     ('ABCDEFGHIJ', '1.0.1', '0')]:
            with self.assertRaises(ValueError):
                validate(self.profile, team, version, build)
        for key, value in [('ProvisionedDevices', ['device']),
                           ('ExpirationDate', datetime.datetime(2000, 1, 1))]:
            with self.assertRaises(ValueError):
                validate({**self.profile, key: value}, 'ABCDEFGHIJ', '1.0.1', '42')
        self.profile['Entitlements']['com.apple.developer.healthkit'] = False
        with self.assertRaises(ValueError):
            validate(self.profile, 'ABCDEFGHIJ', '1.0.1', '42')

    def test_signing_changes_only_runner_configurations(self):
        project = pathlib.Path('ios/Runner.xcodeproj/project.pbxproj').read_text()
        configured = configure(project, 'ABCDEFGHIJ', self.profile['UUID'])
        self.assertEqual(configured.count('CODE_SIGN_STYLE = Manual;'), 3)
        self.assertEqual(configured.count('CODE_SIGN_STYLE = Automatic;'), 3)
        self.assertEqual(configured.count('PROVISIONING_PROFILE_SPECIFIER ='), 3)
        self.assertEqual(configured.count('DEVELOPMENT_TEAM = ABCDEFGHIJ;'), 3)
        self.assertNotIn('DEVELOPMENT_TEAM = "";', configured)
        self.assertEqual(configured.count('ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;'), 3)

    def test_flutter_frameworks_are_built_before_swift(self):
        project = pathlib.Path('ios/Runner.xcodeproj/project.pbxproj').read_text()
        phases = re.search(r'buildPhases = \((.*?)\);', project, re.S).group(1)
        self.assertLess(phases.index('Flutter Build'), phases.index('Sources'))
        self.assertGreater(phases.index('Thin Binary'), phases.index('Resources'))
        for command in re.findall(r'shellScript = (".*");', project):
            subprocess.run(['/bin/sh', '-n'], input=json.loads(command), text=True, check=True)

    def test_release_metadata_matches_health_dependency(self):
        info = plistlib.loads(pathlib.Path('ios/Runner/Info.plist').read_bytes())
        self.assertEqual(info['CFBundleDisplayName'], 'Lift Cycle')
        self.assertEqual(info['CFBundleVersion'], '$(FLUTTER_BUILD_NUMBER)')
        framework = plistlib.loads(pathlib.Path('ios/Flutter/AppFrameworkInfo.plist').read_bytes())
        self.assertEqual(framework['MinimumOSVersion'], '14.0')
        self.assertIn("platform :ios, '14.0'", pathlib.Path('ios/Podfile').read_text())


if __name__ == '__main__':
    unittest.main()
