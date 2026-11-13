#!/usr/bin/env python3
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
import recovery_build_manifest as manifest

class RecoveryManifestTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        files = {
            str(manifest.CODEC): 'const RULES_SOURCES := ["res://rules.gd"]\n',
            str(manifest.HELPER): 'const ELEMENTS_SOURCES := ["adapter.gd"]\n',
            'rules.gd': 'extends RefCounted\n',
            'mods/iconic_elements/scripts/adapter.gd': 'extends RefCounted\n',
            'autoloads/constants/constants.gd': 'const BUILD_VERSION: String = "test-1"\n',
        }
        for name, contents in files.items():
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(contents)
        self.binary = self.root / manifest.ELEMENTS / 'native/bin' / manifest.NATIVE_LIBRARIES['linux']
        self.binary.parent.mkdir(parents=True)
        self.binary.write_bytes(b'reviewed-native-fixture')
        self.info = self.binary.parent / 'build-info.json'
        self.info.write_text(json.dumps({'artifacts': {self.binary.name: {'sha256': manifest.sha(self.binary), 'rules_revision': 'test-1'}}}))
    def tearDown(self):
        self.tmp.cleanup()
    def test_exact_hashes_and_reproducibility(self):
        first = manifest.generate(self.root, ['linux'])
        self.assertEqual(first, manifest.generate(self.root, ['linux']))
        self.assertEqual(first['checksum'], hashlib.sha256(manifest.canonical(first['record'])).hexdigest())
        self.assertEqual(first['record']['sources']['res://rules.gd'], manifest.sha(self.root / 'rules.gd'))
        self.assertEqual(first['record']['native'][self.binary.name]['sha256'], manifest.sha(self.binary))
    def test_optional_empire_sources_preserve_existing_hashes(self):
        before = manifest.generate(self.root, [])['record']['sources']
        codec = self.root / manifest.EMPIRE_CODEC
        codec.parent.mkdir(parents=True)
        codec.write_text('const RULES_SOURCES := ["res://empire_rules.gd"]\n')
        rules = self.root / 'empire_rules.gd'
        rules.write_text('extends RefCounted\n')
        after = manifest.generate(self.root, [])['record']['sources']
        self.assertEqual({path: after[path] for path in before}, before)
        self.assertEqual(after['res://empire_rules.gd'], manifest.sha(rules))
        rules.unlink()
        with self.assertRaisesRegex(ValueError, 'regular file'):
            manifest.generate(self.root, [])
    def test_present_empire_codec_requires_declared_sources(self):
        codec = self.root / manifest.EMPIRE_CODEC
        codec.parent.mkdir(parents=True)
        codec.write_text('extends RefCounted\n')
        with self.assertRaisesRegex(ValueError, 'RULES_SOURCES'):
            manifest.generate(self.root, [])
    def test_development_native_artifact_cannot_be_packaged(self):
        for value in [True, "false", 0, None]:
            info = json.loads(self.info.read_text())
            info['artifacts'][self.binary.name]['s25_development'] = value
            self.info.write_text(json.dumps(info))
            with self.assertRaisesRegex(ValueError, 'Development S25'):
                manifest.generate(self.root, ['linux'])
        info['artifacts'][self.binary.name]['s25_development'] = False
        self.info.write_text(json.dumps(info))
        self.assertIn(self.binary.name, manifest.generate(self.root, ['linux'])['record']['native'])
    def test_sealed_s25_adapter_cannot_replace_the_original_slot(self):
        for value in [True, "false", 0, None]:
            info = json.loads(self.info.read_text())
            info['artifacts'][self.binary.name]['s25_runtime'] = value
            self.info.write_text(json.dumps(info))
            with self.assertRaisesRegex(ValueError, 'Sealed S25'):
                manifest.generate(self.root, ['linux'])
        info['artifacts'][self.binary.name]['s25_runtime'] = False
        self.info.write_text(json.dumps(info))
        self.assertIn(self.binary.name, manifest.generate(self.root, ['linux'])['record']['native'])
    def test_source_change_replaces_stale_manifest(self):
        path = manifest.write(self.root, ['linux'])
        before = path.read_text()
        (self.root / 'rules.gd').write_text('extends Node\n')
        manifest.write(self.root, ['linux'])
        self.assertNotEqual(before, path.read_text())
    def test_native_tampering_rejected(self):
        self.binary.write_bytes(b'changed-library')
        with self.assertRaisesRegex(ValueError, 'metadata'):
            manifest.generate(self.root, ['linux'])
    def test_stale_rules_revision_rejected(self):
        info = json.loads(self.info.read_text())
        info['artifacts'][self.binary.name]['rules_revision'] = 'previous-build'
        self.info.write_text(json.dumps(info))
        with self.assertRaisesRegex(ValueError, 'metadata'):
            manifest.generate(self.root, ['linux'])
    def test_missing_source_rejected(self):
        (self.root / 'rules.gd').unlink()
        with self.assertRaisesRegex(ValueError, 'regular file'):
            manifest.generate(self.root, ['linux'])
    def test_traversal_rejected(self):
        (self.root / manifest.CODEC).write_text('const RULES_SOURCES := ["res://../rules.gd"]\n')
        with self.assertRaisesRegex(ValueError, 'source path'):
            manifest.generate(self.root, [])
    def test_symlink_rejected(self):
        (self.root / 'alias.gd').write_text('extends Node\n')
        (self.root / 'rules.gd').unlink()
        (self.root / 'rules.gd').symlink_to(self.root / 'alias.gd')
        with self.assertRaisesRegex(ValueError, 'regular file'):
            manifest.generate(self.root, [])

if __name__ == '__main__':
    unittest.main()
