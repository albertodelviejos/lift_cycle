"""Validate a decoded App Store profile and configure this checkout for signing."""
import datetime
import os
import pathlib
import plistlib
import re
import sys

BUNDLE_ID = 'com.flutterlab.liftcycle'


def validate(profile, team, version, build):
    if not re.fullmatch(r'[A-Z0-9]{10}', team):
        raise ValueError('APPLE_TEAM_ID must be a 10-character Apple team ID')
    if not re.fullmatch(r'\d+\.\d+\.\d+', version):
        raise ValueError('Version must be MAJOR.MINOR.PATCH')
    if not re.fullmatch(r'[1-9]\d{0,3}', build):
        raise ValueError('Build number must be an integer between 1 and 9999')
    entitlements = profile.get('Entitlements', {})
    prefixes = profile.get('ApplicationIdentifierPrefix', [])
    if (profile.get('TeamIdentifier') != [team] or
            entitlements.get('application-identifier') not in
            [f'{prefix}.{BUNDLE_ID}' for prefix in prefixes]):
        raise ValueError('Provisioning profile does not match the team and bundle ID')
    if (profile.get('ProvisionedDevices') or profile.get('ProvisionsAllDevices') or
            entitlements.get('get-task-allow', False)):
        raise ValueError('Use an App Store distribution profile, not development/ad hoc/enterprise')
    if not entitlements.get('com.apple.developer.healthkit'):
        raise ValueError('Enable HealthKit in the App ID and regenerate the profile')
    if profile['ExpirationDate'] <= datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None):
        raise ValueError('Provisioning profile has expired')
    if not re.fullmatch(r'[0-9A-Fa-f-]{36}', profile.get('UUID', '')):
        raise ValueError('Invalid provisioning profile UUID')


def configure(project_text, team, profile_id):
    # Scope replacements to Runner configurations, leaving RunnerTests and Pods alone.
    pattern = r'buildSettings = \{.*?\n\s*\};'
    count = 0

    def replace(match):
        nonlocal count
        block = match.group()
        if f'PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};' not in block:
            return block
        count += 1
        block = re.sub(r'DEVELOPMENT_TEAM = [^;]*;', f'DEVELOPMENT_TEAM = {team};', block)
        block = block.replace('CODE_SIGN_STYLE = Automatic;', 'CODE_SIGN_STYLE = Manual;')
        return block.replace('buildSettings = {', 'buildSettings = {\n'
            f'                PROVISIONING_PROFILE_SPECIFIER = "{profile_id}";\n'
            '                CODE_SIGN_IDENTITY = "Apple Distribution";')

    configured = re.sub(pattern, replace, project_text, flags=re.S)
    if count != 3:
        raise ValueError('Expected exactly three Runner configurations; review signing setup')
    return configured


if __name__ == '__main__':
    profile_path, export_path = map(pathlib.Path, sys.argv[1:])
    profile = plistlib.loads(profile_path.read_bytes())
    team = os.environ['APPLE_TEAM_ID']
    validate(profile, team, os.environ['APP_VERSION'], os.environ['BUILD_NUMBER'])
    project = pathlib.Path('ios/Runner.xcodeproj/project.pbxproj')
    project.write_text(configure(project.read_text(), team, profile['UUID']))
    export_path.write_bytes(plistlib.dumps({
        'method': 'app-store-connect', 'destination': 'export',
        'teamID': team, 'signingStyle': 'manual',
        'signingCertificate': 'Apple Distribution',
        'provisioningProfiles': {BUNDLE_ID: profile['UUID']},
        'manageAppVersionAndBuildNumber': False, 'uploadSymbols': True,
    }))
    print(profile['UUID'])
