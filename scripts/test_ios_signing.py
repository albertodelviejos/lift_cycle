import datetime
import pathlib
import plistlib
import unittest
import json
import re
import subprocess

from prepare_ios_signing import BUNDLE_ID, WATCH_BUNDLE_ID, configure, validate, validate_watch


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

    def test_signing_changes_only_runner_and_watch_configurations(self):
        project = pathlib.Path('ios/Runner.xcodeproj/project.pbxproj').read_text()
        watch_uuid = '87654321-4321-4321-4321-CBA987654321'
        configured = configure(project, 'ABCDEFGHIJ', self.profile['UUID'], watch_uuid)
        self.assertEqual(configured.count('CODE_SIGN_STYLE = Manual;'), 6)
        # RunnerTests keeps automatic signing.
        self.assertEqual(configured.count('CODE_SIGN_STYLE = Automatic;'), 3)
        self.assertEqual(configured.count(f'PROVISIONING_PROFILE_SPECIFIER = "{self.profile["UUID"]}";'), 3)
        self.assertEqual(configured.count(f'PROVISIONING_PROFILE_SPECIFIER = "{watch_uuid}";'), 3)
        self.assertEqual(configured.count('DEVELOPMENT_TEAM = ABCDEFGHIJ;'), 6)
        self.assertNotIn('DEVELOPMENT_TEAM = "";', configured)
        # iPhone (3) and watch (3) both ship an app icon.
        self.assertEqual(configured.count('ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;'), 6)

    def test_watch_profile_must_match_the_watch_bundle(self):
        watch = {**self.profile, 'Entitlements': {
            'application-identifier': f'ABCDEFGHIJ.{WATCH_BUNDLE_ID}', 'get-task-allow': False}}
        validate_watch(watch, 'ABCDEFGHIJ')
        with self.assertRaises(ValueError):
            validate_watch(self.profile, 'ABCDEFGHIJ')

    def test_flutter_frameworks_are_built_before_swift(self):
        project = pathlib.Path('ios/Runner.xcodeproj/project.pbxproj').read_text()
        runner = re.search(r'/\* Runner \*/ = \{\s*isa = PBXNativeTarget;.*?buildPhases = \((.*?)\);',
                           project, re.S).group(1)
        self.assertLess(runner.index('Flutter Build'), runner.index('Sources'))
        self.assertGreater(runner.index('Embed Flutter Frameworks'), runner.index('Resources'))
        # Embedding the watch app after Flutter's embed_and_thin creates a build cycle.
        self.assertLess(runner.index('Embed Watch Content'), runner.index('Embed Flutter Frameworks'))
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
