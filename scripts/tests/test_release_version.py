import importlib.util
import re
import shutil
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('release_version', ROOT / 'scripts/check-release-version.py')
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

VERSION_PATHS = [
    'VERSION',
    'windows/MeshDrop/MeshDrop.csproj',
    'windows/MeshDrop/Package.appxmanifest',
    'windows/MeshDrop/app.manifest',
    'windows/store-listing.json',
    'apple/MeshDropMac/project.yml',
    'apple/MeshDropiOS/project.yml',
    'android/app/build.gradle.kts',
    'wearos/app/build.gradle.kts',
    'linux/Cargo.toml',
    'web/package.json',
]


class ReleaseVersionTests(unittest.TestCase):
    def _copy_fixture(self, root: Path) -> None:
        for path in VERSION_PATHS:
            target = root / path
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / path, target)

    def test_valid_release_and_prerelease(self):
        version = (ROOT / 'VERSION').read_text().strip()
        self.assertEqual(module.validate('v' + version), version)
        self.assertEqual(module.validate('v' + version + '-rc.1'), version)

    def test_rejects_invalid_tags(self):
        for tag in ['main', 'v1.2', 'v01.1.2', 'v1.1.2-rc.0', 'v1.1.2\n', 'v1.1.2; echo nope', 'v65536.1.1']:
            with self.subTest(tag=tag), self.assertRaises(ValueError):
                module.validate(tag)

    def test_rejects_mismatched_package_version(self):
        current = (ROOT / 'VERSION').read_text().strip()
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            self._copy_fixture(root)
            manifest = root / 'windows/MeshDrop/Package.appxmanifest'
            manifest.write_text(manifest.read_text().replace(current + '.0', '1.0.0.0'))
            with self.assertRaisesRegex(ValueError, 'MSIX'):
                module.validate('v' + current, root)

    def test_rejects_stale_windows_versions(self):
        current = (ROOT / 'VERSION').read_text().strip()
        for path in ['windows/MeshDrop/MeshDrop.csproj', 'windows/MeshDrop/app.manifest', 'windows/store-listing.json']:
            with self.subTest(path=path), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                self._copy_fixture(root)
                file = root / path
                file.write_text(file.read_text().replace(current, '0.1.0'))
                with self.assertRaisesRegex(ValueError, 'Windows'):
                    module.validate('v' + current, root)

    def test_rejects_stale_android_version_or_code(self):
        current = (ROOT / 'VERSION').read_text().strip()
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            self._copy_fixture(root)
            gradle = root / 'android/app/build.gradle.kts'
            original = gradle.read_text()
            gradle.write_text(original.replace(f'versionName = "{current}"', 'versionName = "0.1.0"'))
            with self.assertRaisesRegex(ValueError, 'Android'):
                module.validate('v' + current, root)
            gradle.write_text(re.sub(r'versionCode = [0-9]+', 'versionCode = 3', original))
            with self.assertRaisesRegex(ValueError, 'versionCode'):
                module.validate('v' + current, root)


if __name__ == '__main__':
    unittest.main()
