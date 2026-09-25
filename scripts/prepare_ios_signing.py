"""Validate a decoded App Store profile and configure this checkout for signing."""
import datetime
import os
import pathlib
import plistlib
import re
import sys

BUNDLE_ID = 'com.flutterlab.liftcycle'
WATCH_BUNDLE_ID = 'com.flutterlab.liftcycle.watchkitapp'


def validate_watch(profile, team):
    """The Apple Watch app needs its own App Store profile (no HealthKit)."""
    entitlements = profile.get('Entitlements', {})
    prefixes = profile.get('ApplicationIdentifierPrefix', [])
    if (profile.get('TeamIdentifier') != [team] or
            entitlements.get('application-identifier') not in
            [f'{prefix}.{WATCH_BUNDLE_ID}' for prefix in prefixes]):
        raise ValueError('Watch profile does not match the team and watch bundle ID')
    if (profile.get('ProvisionedDevices') or profile.get('ProvisionsAllDevices') or
            entitlements.get('get-task-allow', False)):
        raise ValueError('Use an App Store distribution profile for the watch app')
    if profile['ExpirationDate'] <= datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None):
        raise ValueError('Watch provisioning profile has expired')
    if not re.fullmatch(r'[0-9A-Fa-f-]{36}', profile.get('UUID', '')):
        raise ValueError('Invalid watch provisioning profile UUID')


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


def configure(project_text, team, profile_id, watch_profile_id=None):
    # Scope replacements to Runner (and watch) configurations, leaving RunnerTests and Pods alone.
    pattern = r'buildSettings = \{.*?\n\s*\};'
    count = 0
    watch_count = 0

    def replace(match):
        nonlocal count, watch_count
        block = match.group()
        if watch_profile_id and f'PRODUCT_BUNDLE_IDENTIFIER = {WATCH_BUNDLE_ID};' in block:
            watch_count += 1
            profile = watch_profile_id
        elif f'PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};' in block:
            count += 1
            profile = profile_id
        else:
            return block
        block = re.sub(r'DEVELOPMENT_TEAM = [^;]*;', f'DEVELOPMENT_TEAM = {team};', block)
        block = block.replace('CODE_SIGN_STYLE = Automatic;', 'CODE_SIGN_STYLE = Manual;')
        return block.replace('buildSettings = {', 'buildSettings = {\n'
            f'                PROVISIONING_PROFILE_SPECIFIER = "{profile}";\n'
            '                CODE_SIGN_IDENTITY = "Apple Distribution";')

    configured = re.sub(pattern, replace, project_text, flags=re.S)
    if count != 3:
        raise ValueError('Expected exactly three Runner configurations; review signing setup')
    if watch_profile_id and watch_count != 3:
        raise ValueError('Expected exactly three watch configurations; review signing setup')
    return configured


if __name__ == '__main__':
    profile_path, export_path = map(pathlib.Path, sys.argv[1:])
    profile = plistlib.loads(profile_path.read_bytes())
    team = os.environ['APPLE_TEAM_ID']
    validate(profile, team, os.environ['APP_VERSION'], os.environ['BUILD_NUMBER'])
    project = pathlib.Path('ios/Runner.xcodeproj/project.pbxproj')
    text = project.read_text()
    watch = None
    if f'PRODUCT_BUNDLE_IDENTIFIER = {WATCH_BUNDLE_ID};' in text:
        watch_path = os.environ.get('WATCH_PROFILE_PLIST')
        if not watch_path:
            raise ValueError('The project embeds the watch app: a watch profile is required')
        watch = plistlib.loads(pathlib.Path(watch_path).read_bytes())
        validate_watch(watch, team)
    project.write_text(configure(text, team, profile['UUID'], watch and watch['UUID']))
    export_path.write_bytes(plistlib.dumps({
        'method': 'app-store-connect', 'destination': 'export',
        'teamID': team, 'signingStyle': 'manual',
        'signingCertificate': 'Apple Distribution',
        'provisioningProfiles': {BUNDLE_ID: profile['UUID'],
                                 **({WATCH_BUNDLE_ID: watch['UUID']} if watch else {})},
        'manageAppVersionAndBuildNumber': False, 'uploadSymbols': True,
    }))
    print(profile['UUID'])
