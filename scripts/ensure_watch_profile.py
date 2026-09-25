"""Get an App Store provisioning profile for the Apple Watch app.

Uses the pipeline's App Store Connect API key to register the watch bundle ID
if needed and to reuse (or create) an App Store profile signed with the same
distribution certificate as the iPhone app. Writes the .mobileprovision file.

    python3 scripts/ensure_watch_profile.py <distribution.p12> <out.mobileprovision>

Needs APPLE_API_KEY, APPLE_API_ISSUER, APPLE_API_KEY_P8 and APPLE_CERT_PASSWORD in the environment
and the PyJWT + cryptography packages. The key must be allowed to manage
certificates, identifiers and profiles (Admin, or App Manager with that access).
"""
import base64
import json
import os
import sys
import time
import urllib.error
import urllib.request

WATCH_BUNDLE_ID = 'com.flutterlab.liftcycle.watchkitapp'
PROFILE_NAME = 'Lift Cycle Watch App Store'
API = 'https://api.appstoreconnect.apple.com/v1'


def token():
    import jwt  # PyJWT
    now = int(time.time())
    return jwt.encode(
        {'iss': os.environ['APPLE_API_ISSUER'], 'iat': now, 'exp': now + 1100,
         'aud': 'appstoreconnect-v1'},
        os.environ['APPLE_API_KEY_P8'], algorithm='ES256',
        headers={'kid': os.environ['APPLE_API_KEY'], 'typ': 'JWT'})


def call(method, path, body=None, auth=None):
    request = urllib.request.Request(
        API + path, method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={'Authorization': f'Bearer {auth}', 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            return json.loads(response.read() or b'{}')
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors='replace')[:600]
        if error.code in (401, 403):
            raise SystemExit(
                f'App Store Connect refused {method} {path} ({error.code}). The API key '
                'needs access to Certificates, Identifiers & Profiles. Alternatively create '
                f'an App Store profile for {WATCH_BUNDLE_ID} and store it (base64) in the '
                f'APPLE_WATCH_PROVISIONING_PROFILE secret.\n{detail}')
        raise SystemExit(f'{method} {path} failed with {error.code}: {detail}')


def normalize_serial(serial):
    return serial.upper().lstrip('0')


def certificate_serial(p12_path):
    # macOS LibreSSL cannot open modern .p12 files; cryptography can.
    from cryptography.hazmat.primitives.serialization import pkcs12
    with open(p12_path, 'rb') as file:
        _, cert, _ = pkcs12.load_key_and_certificates(
            file.read(), os.environ['APPLE_CERT_PASSWORD'].encode())
    return format(cert.serial_number, 'X')


def main(p12_path, out_path):
    serial = certificate_serial(p12_path)
    auth = token()
    found = call('GET', f'/bundleIds?filter[identifier]={WATCH_BUNDLE_ID}&limit=5', auth=auth)
    bundle = next((b for b in found['data']
                   if b['attributes']['identifier'] == WATCH_BUNDLE_ID), None)
    if bundle is None:
        bundle = call('POST', '/bundleIds', {'data': {'type': 'bundleIds', 'attributes': {
            'identifier': WATCH_BUNDLE_ID, 'name': 'Lift Cycle Watch', 'platform': 'IOS'}}},
            auth=auth)['data']
        print(f'Registered bundle ID {WATCH_BUNDLE_ID}', file=sys.stderr)

    certificates = call('GET', '/certificates?limit=200', auth=auth)['data']
    certificate = next((c for c in certificates
                        if normalize_serial(c['attributes']['serialNumber']) == normalize_serial(serial)),
                       None)
    if certificate is None:
        raise SystemExit('The distribution certificate of the pipeline is not in this team')

    profiles = call('GET', f'/bundleIds/{bundle["id"]}/profiles?limit=50', auth=auth)['data']
    for profile in profiles:
        attributes = profile['attributes']
        if (attributes['profileType'] == 'IOS_APP_STORE' and attributes['profileState'] == 'ACTIVE'
                and attributes['name'].startswith(PROFILE_NAME)):
            linked = call('GET', f'/profiles/{profile["id"]}/certificates?limit=50', auth=auth)['data']
            if any(c['id'] == certificate['id'] for c in linked):
                content = attributes['profileContent']
                break
    else:
        created = call('POST', '/profiles', {'data': {
            'type': 'profiles',
            'attributes': {'name': f'{PROFILE_NAME} {time.strftime("%Y-%m-%d")}',
                           'profileType': 'IOS_APP_STORE'},
            'relationships': {
                'bundleId': {'data': {'type': 'bundleIds', 'id': bundle['id']}},
                'certificates': {'data': [{'type': 'certificates', 'id': certificate['id']}]},
            }}}, auth=auth)['data']
        content = created['attributes']['profileContent']
        print('Created a new watch App Store profile', file=sys.stderr)

    with open(out_path, 'wb') as out:
        out.write(base64.b64decode(content))


if __name__ == '__main__':
    main(*sys.argv[1:3])
