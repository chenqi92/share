import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

spec = importlib.util.spec_from_file_location('assets', Path(__file__).parents[1] / 'release-assets.py')
assets = importlib.util.module_from_spec(spec)
spec.loader.exec_module(assets)


class ReleaseAssetsTests(unittest.TestCase):
    def test_published_binary_collision_stops_before_upload(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            name = 'MeshDrop-v1.1.2-android.apk'
            (root / name).write_bytes(b'different build')
            remote = {'assets': [{'name': name, 'digest': 'sha256:old'}]}
            with patch.object(assets, 'validate_assets'), patch.object(assets, 'existing_release', return_value=remote), patch.object(assets.subprocess, 'run') as command:
                with self.assertRaisesRegex(ValueError, 'immutable'):
                    assets.publish('owner/repo', 'v1.1.2', root)
                command.assert_not_called()

    def test_windows_only_cannot_publish(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / 'MeshDrop-v1.1.2-windows-x64.zip').write_bytes(b'zip')
            with self.assertRaisesRegex(ValueError, 'Incomplete release'):
                assets.validate_assets('v1.1.2', root)

    def test_complete_manifest_checksums_every_platform(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            for name in assets.required_assets('v1.1.2'):
                path = root / name
                if path.suffix in ('.zip', '.apk', '.aab', '.msix'):
                    with zipfile.ZipFile(path, 'w') as archive:
                        archive.writestr('payload', 'test')
                else:
                    path.write_bytes(b'test')
            result = assets.manifest('v1.1.2', root, 'source', 'recipe')
            self.assertEqual(len(result['assets']), 16)
            self.assertTrue(all(len(item['sha256']) == 64 for item in result['assets']))
            (root / 'MeshDrop-v1.1.2-android.apk').write_bytes(b'broken')
            with self.assertRaises(zipfile.BadZipFile):
                assets.validate_assets('v1.1.2', root)

    def test_existing_release_falls_back_to_draft_list_on_tag_404(self):
        not_found = unittest.mock.Mock(returncode=1, stdout='', stderr='gh: Not Found (HTTP 404)')
        draft_list = unittest.mock.Mock(
            returncode=0,
            stdout='[{"tag_name": "v1.1.2", "draft": true, "assets": []}, {"tag_name": "v1.3.1", "draft": true, "assets": [{"name": "a"}]}]',
            stderr='',
        )
        with patch.object(assets.subprocess, 'run', side_effect=[not_found, draft_list]) as command:
            found = assets.existing_release('owner/repo', 'v1.3.1')
            self.assertEqual(found['tag_name'], 'v1.3.1')
            self.assertTrue(found['draft'])
            self.assertEqual(command.call_count, 2)


if __name__ == '__main__':
    unittest.main()
