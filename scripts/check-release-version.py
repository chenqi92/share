#!/usr/bin/env python3
"""Check release tags against the versions embedded in distributed clients."""
import json
import re
import sys
import tomllib
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def _gradle_fields(source: str, label: str) -> tuple[str, int]:
    name_match = re.search(r'versionName\s*=\s*"([^"]+)"', source)
    code_match = re.search(r'versionCode\s*=\s*([0-9]+)', source)
    if not name_match or not code_match:
        raise ValueError(f'{label}: missing versionName or versionCode')
    return name_match[1], int(code_match[1])


def validate(tag: str, root: Path = ROOT) -> str:
    match = re.fullmatch(r"v((?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*))(?:-(?:alpha|beta|rc)\.[1-9][0-9]*)?", tag)
    if not match:
        raise ValueError("Use vMAJOR.MINOR.PATCH, optionally followed by -alpha.N, -beta.N or -rc.N")
    version = match[1]
    if any(int(part) > 65535 for part in version.split('.')) or version.startswith('0.'):
        raise ValueError("Release version must fit MSIX version fields and have major >= 1")
    android_ver, android_code = _gradle_fields((root / 'android/app/build.gradle.kts').read_text(), 'Android')
    wear_ver, wear_code = _gradle_fields((root / 'wearos/app/build.gradle.kts').read_text(), 'WearOS')
    cargo_data = tomllib.loads((root / 'linux/Cargo.toml').read_text())
    web_data = json.loads((root / 'web/package.json').read_text())
    actual = {
        'VERSION': (root / 'VERSION').read_text().strip(),
        'Windows': ET.parse(root / 'windows/MeshDrop/MeshDrop.csproj').findtext('./PropertyGroup/Version'),
        'Windows manifest': ET.parse(root / 'windows/MeshDrop/app.manifest').find('{*}assemblyIdentity').get('version'),
        'Windows Store': json.loads((root / 'windows/store-listing.json').read_text())['version'],
        'MSIX': ET.parse(root / 'windows/MeshDrop/Package.appxmanifest').find('{*}Identity').get('Version'),
        'Android': android_ver,
        'WearOS': wear_ver,
        'Linux': cargo_data.get('workspace', {}).get('package', {}).get('version'),
        'Web': web_data.get('version'),
    }
    for app in ['MeshDropMac', 'MeshDropiOS']:
        source = (root / f'apple/{app}/project.yml').read_text()
        actual[app] = re.search(r'MARKETING_VERSION:\s*"([^"]+)"', source)[1]
    for name, value in actual.items():
        expected = version + '.0' if name in ('MSIX', 'Windows manifest') else version
        if value != expected:
            raise ValueError(f'{name}: expected {expected}, found {value}')
    if android_code < 5 or wear_code < 6 or android_code == wear_code:
        raise ValueError(f'Android/WearOS versionCode must advance beyond 3/4 and stay distinct (found {android_code}/{wear_code})')
    return version


if __name__ == '__main__':
    try:
        print(validate(sys.argv[1]))
    except (ValueError, IndexError) as error:
        sys.exit(str(error))
