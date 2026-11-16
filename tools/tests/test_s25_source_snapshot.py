"""Published Elements provenance must survive core authoring and reject damaged witnesses."""
import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('s25_snapshot_generator', ROOT / 'mods/iconic_elements/native/generate_s25_native.py')
generator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generator)


class SnapshotTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.data = Path(self.temp.name)
        self.body = b'published source bytes\n'
        self.sha = hashlib.sha256(self.body).hexdigest()
        self.identity = {'source_count': 1, 'source_digest': 'a' * 64,
                         'dependencies': {'res://shared/data/card.tres': self.sha}}
        self.manifest = {'version': 1, 'source_revision': 'b' * 40,
                         'source_digest': 'a' * 64, 'source_count': 1}
        self.folder = self.data / 's25_source'
        self.folder.mkdir()
        self.witness = self.folder / (self.sha + '.tres.txt')
        self.witness.write_bytes(self.body)
        self.write_manifest()

    def tearDown(self):
        self.temp.cleanup()

    def write_manifest(self):
        (self.data / 's25_source_snapshot.json').write_text(json.dumps(self.manifest))

    def verify(self):
        return generator.source_dependency_files(self.identity, self.data)

    def test_core_authoring_is_independent(self):
        # No live resource path exists under this root, and changing it has no effect.
        with patch.object(generator, 'ROOT', self.data / 'mutable-core'):
            self.assertEqual(list(self.verify().values()), [self.witness])
            live = generator.ROOT / 'shared/data/card.tres'
            live.parent.mkdir(parents=True)
            live.write_text('new authored balance values')
            self.assertEqual(list(self.verify().values()), [self.witness])

    def test_all_197_published_witnesses_validate(self):
        identity, cards = generator.load()
        self.assertEqual(len(generator.source_dependency_files(identity)), 197)
        self.assertEqual(len(cards['cards']), 197)

    def test_missing_or_corrupt_witness_has_no_fallback(self):
        self.witness.write_text('changed')
        with self.assertRaises(ValueError): self.verify()
        self.witness.unlink()
        with self.assertRaises(ValueError): self.verify()

    def test_witness_symlink_rejected_even_when_bytes_match(self):
        actual = self.data / 'original.txt'
        self.witness.rename(actual)
        self.witness.symlink_to(actual)
        with self.assertRaises(ValueError): self.verify()

    def test_folder_and_manifest_symlinks_rejected(self):
        actual = self.data / 'actual-source'
        self.folder.rename(actual)
        self.folder.symlink_to(actual, target_is_directory=True)
        with self.assertRaises(ValueError): self.verify()
        self.folder.unlink()
        actual.rename(self.folder)
        manifest = self.data / 's25_source_snapshot.json'
        manifest.rename(self.data / 'manifest.json')
        manifest.symlink_to(self.data / 'manifest.json')
        with self.assertRaises(ValueError): self.verify()

    def test_manifest_cannot_change_sealed_identity(self):
        for key, value in [('source_count', True), ('source_count', 2),
                           ('source_digest', 'c' * 64), ('version', 2),
                           ('source_revision', 'not-a-revision')]:
            with self.subTest(key=key, value=value):
                saved = self.manifest[key]
                self.manifest[key] = value
                self.write_manifest()
                with self.assertRaises(ValueError): self.verify()
                self.manifest[key] = saved
        self.write_manifest()

    def test_unsafe_dependency_paths_rejected(self):
        for path in ['../card.tres', 'res://../card.tres', 'res://card\\a.tres', 'res://card.gd']:
            with self.subTest(path=path):
                self.identity['dependencies'] = {path: self.sha}
                with self.assertRaises(ValueError): self.verify()

    def test_missing_or_duplicate_manifest_rejected(self):
        manifest = self.data / 's25_source_snapshot.json'
        manifest.unlink()
        with self.assertRaises(FileNotFoundError): self.verify()
        manifest.write_text('{"version":1,"version":1}')
        with self.assertRaises(ValueError): self.verify()


if __name__ == '__main__':
    unittest.main()
