"""Regression checks for remap lookup, sparse integrity and unsigned repacking."""
from pathlib import Path
import hashlib
import struct
import tempfile
import unittest
import zipfile
from verify_mini3d_android import resolved, verify_sparse
from repack_android_textures import repack


def sparse(path, payload, *, md5=None):
    name = path.encode(); name += b'\0' * (-len(name) % 4)
    header = struct.pack('<4sIIIIIQQ', b'GDPC', 4, 4, 7, 2, 6, 0, 104).ljust(104, b'\0')
    return header + struct.pack('<II', 1, len(name)) + name + struct.pack('<QQ16sI', 0, len(payload), md5 or hashlib.md5(payload, usedforsecurity=False).digest(), 0)


class AndroidTexturePackagingTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(); self.root = Path(self.temp.name)
    def tearDown(self):
        self.temp.cleanup()
    def archive(self, entries):
        path = self.root / ('input' + str(len(list(self.root.iterdir()))) + '.apk')
        with zipfile.ZipFile(path, 'x') as z:
            for n, data in entries.items(): z.writestr(n, data)
        return path
    def test_import_remap_precedes_optional_raw_source(self):
        path = self.archive({'assets/a.png': b'raw-source', 'assets/a.png.import': b'[remap]\npath="res://shared.ctex"\n', 'assets/shared.ctex': b'imported'})
        with zipfile.ZipFile(path) as z: self.assertEqual(resolved(z, 'res://a.png'), 'assets/shared.ctex')
    def test_internal_alias_chain_and_cycle(self):
        path = self.archive({'assets/a.ctex.remap': b'[remap]\npath="res://b.ctex"\n', 'assets/b.ctex.remap': b'[remap]\npath="res://a.ctex"\n'})
        with zipfile.ZipFile(path) as z:
            with self.assertRaisesRegex(ValueError, 'cycle'): resolved(z, 'res://a.ctex')
    def test_missing_remap_target(self):
        path = self.archive({'assets/a.png.import': b'[remap]\npath="res://missing.ctex"\n'})
        with zipfile.ZipFile(path) as z:
            with self.assertRaisesRegex(ValueError, 'Absent'): resolved(z, 'res://a.png')
    def test_sparse_integrity(self):
        path = self.archive({'assets/a.bin': b'payload', 'assets/assets.sparsepck': sparse('a.bin', b'payload')})
        with zipfile.ZipFile(path) as z: self.assertEqual(verify_sparse(z), 1)
    def test_sparse_rejects_wrong_hash_and_traversal(self):
        for name, md5 in [('a.bin', b'0' * 16), ('../a.bin', None)]:
            path = self.archive({'assets/a.bin': b'payload', 'assets/assets.sparsepck': sparse(name, b'payload', md5=md5)})
            with zipfile.ZipFile(path) as z:
                with self.assertRaises(ValueError): verify_sparse(z)
    def test_sparse_rejects_truncated_directory(self):
        path = self.archive({'assets/assets.sparsepck': sparse('a.bin', b'payload')[:-1]})
        with zipfile.ZipFile(path) as z:
            with self.assertRaises(ValueError): verify_sparse(z)
    def test_repack_preserves_every_payload_and_excludes_non_etc2(self):
        texture = b'GST2' + b'\0' * 4096
        path = self.archive({'assets/project.binary': b'texture_dedup', 'assets/shared/data/texture_dedup.json': b'{}', 'assets/.godot/imported/a.etc2.ctex': texture, 'assets/.godot/imported/ui.ctex': texture, 'lib/arm64-v8a/test.so': b'native-unchanged'})
        result = repack(path, self.root / 'new.apk')
        self.assertEqual(len(result['changed_texture_entries']), 1)
        self.assertTrue(result['all_resource_bytes_identical'])
        with zipfile.ZipFile(result['output']) as z:
            self.assertEqual(z.getinfo('assets/.godot/imported/ui.ctex').compress_type, zipfile.ZIP_STORED)
            self.assertEqual(z.read('lib/arm64-v8a/test.so'), b'native-unchanged')
    def test_repack_rejects_signed_and_existing_outputs(self):
        path = self.archive({'META-INF/KEY.RSA': b'signature'})
        with self.assertRaisesRegex(ValueError, 'unsigned'): repack(path, self.root / 'new.apk')
        with self.assertRaisesRegex(ValueError, 'new output'): repack(path, path)

if __name__ == '__main__': unittest.main()
