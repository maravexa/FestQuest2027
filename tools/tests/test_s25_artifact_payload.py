import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from s25_artifact_payload import SLOT, copy_release_payload, release_payload

class PayloadTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.source = self.root / 'source'
        (self.source / SLOT).mkdir(parents=True)
        self.index = {'version': 1, 'current': {}, 'retained': {}}
    def tearDown(self):
        self.temp.cleanup()
    def record(self, platform='linux', profile='release', content='a', current=True):
        data = (platform + profile + content).encode()
        sha = hashlib.sha256(data).hexdigest()
        folder = self.source / SLOT / sha
        folder.mkdir()
        arch = 'arm64' if platform == 'android' else 'x86_64'
        name = ('lib' if platform == 'android' else '') + 'iconic_elements_s25_native.' + (sha+'.' if platform == 'android' else '') + platform + '.' + arch + '.so'
        library = 'res://' + (SLOT / sha / name).as_posix()
        descriptor = 'res://' + (SLOT / sha / 'iconic_elements_s25.gdextension').as_posix()
        desc = ('[libraries]\n'+library).encode()
        row = dict(version=1, catalog_id='iconic_s25_v1', source_count=197, base_only=True, source_digest='b'*64, content_digest=content*64, class_name='IconicElementsS25Native', protocol_version=1, rules_revision='0.7.4-Alpha', target='fixture', platform=platform, arch=arch, profile=profile, library=library, sha256=sha, descriptor=descriptor, descriptor_sha256=hashlib.sha256(desc).hexdigest(), s25_runtime=True, s25_development=False)
        (folder/name).write_bytes(data)
        (folder/'iconic_elements_s25.gdextension').write_bytes(desc)
        (folder/'build-info.json').write_text(json.dumps(row))
        self.index['retained'][sha] = row
        if current:
            self.index['current'][platform+'.'+arch] = sha
        self.write()
        return row
    def write(self):
        (self.source/SLOT/'index.json').write_text(json.dumps(self.index))
    def test_retains_older_rules_excludes_debug_and_foreign(self):
        old = self.record(content='c', current=False)
        new = self.record()
        self.record(profile='debug', current=False)
        self.record(platform='android')
        before = (self.source/SLOT/'index.json').read_bytes()
        packed, files = release_payload(self.source, ['linux'], required=True)
        self.assertEqual(set(packed['retained']), {old['sha256'], new['sha256']})
        hashes = copy_release_payload(self.source, self.root/'output', ['linux'], required=True)
        self.assertEqual(set(hashes), set(files))
        self.assertEqual((self.source/SLOT/'index.json').read_bytes(), before)
    def test_current_debug_is_never_release_fallback(self):
        self.record(profile='debug')
        with self.assertRaisesRegex(ValueError, 'current'):
            release_payload(self.source, ['linux'], required=True)
    def test_changed_library_preserves_source_and_output(self):
        row = self.record()
        file = self.source/row['library'].removeprefix('res://')
        file.write_bytes(b'changed')
        with self.assertRaisesRegex(ValueError, 'bytes differ'):
            copy_release_payload(self.source, self.root/'output', ['linux'], required=True)
        self.assertEqual(file.read_bytes(), b'changed')
        self.assertFalse((self.root/'output').exists())
    def test_stale_current_contract_rejects_without_discarding_retained_bytes(self):
        row = self.record()
        before = (self.source/SLOT/'index.json').read_bytes()
        with self.assertRaisesRegex(ValueError, 'Rebuild current'):
            release_payload(self.source, ['linux'], required=True, expected_current={'content_digest': 'c'*64})
        self.assertEqual((self.source/SLOT/'index.json').read_bytes(), before)
        self.assertTrue((self.source/row['library'].removeprefix('res://')).exists())

    def test_missing_selected_platform_fails(self):
        self.record()
        with self.assertRaisesRegex(ValueError, 'android'):
            release_payload(self.source, ['android'], required=True)
    def test_android_retained_names_are_distinct(self):
        old = self.record(platform='android', content='c', current=False)
        new = self.record(platform='android')
        packed, files = release_payload(self.source, ['android'], required=True)
        self.assertEqual(len(packed['retained']), 2)
        self.assertNotEqual(Path(old['library']).name, Path(new['library']).name)
        self.assertEqual(len(files), 7)
    def test_path_escape_is_rejected(self):
        row = self.record()
        row['library'] = 'res://../../outside.so'
        self.write()
        with self.assertRaisesRegex(ValueError, 'paths'):
            release_payload(self.source, ['linux'], required=True)
    def test_source_cannot_be_staging_destination(self):
        self.record()
        with self.assertRaisesRegex(ValueError, 'outside'):
            copy_release_payload(self.source, self.source/'nested', ['linux'], required=True)
    def test_absent_optional_payload_does_not_change_original(self):
        self.assertEqual(release_payload(self.root/'none', ['linux']), ({}, {}))
        with self.assertRaisesRegex(ValueError, 'Build'):
            release_payload(self.root/'none', ['linux'], required=True)

if __name__ == '__main__': unittest.main()
