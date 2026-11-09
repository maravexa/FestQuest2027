#!/usr/bin/env python3
"""Malformed Android packages must fail the portable recovery gate."""
import copy
import json
from pathlib import Path
import struct
import tempfile
import unittest
from unittest.mock import patch
import zipfile
import verify_recovery_platforms as platform

class AndroidPackageTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.native = bytearray(120)
        self.native[:6] = b'\x7fELF\x02\x01'
        struct.pack_into('<HH', self.native, 16, 3, 183)
        struct.pack_into('<Q', self.native, 32, 64)
        struct.pack_into('<HH', self.native, 54, 56, 1)
        struct.pack_into('<I', self.native, 64, 1)
        struct.pack_into('<Q', self.native, 112, 16384)
        self.library = platform.NATIVE_LIBRARIES['android']
        self.record = {'schema': 1, 'sources': {'res://rules.gd': 'a'*64}, 'native': {self.library: {'sha256': platform.sha(self.native), 'rules_revision': 'fixture'}}}
        self.manifest = {'record': self.record, 'checksum': platform.sha(platform.canonical(self.record))}
        self.entries = {
            'assets/shared/persistence/recovery-build.json': json.dumps(self.manifest).encode(),
            'assets/icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gdc': b'compiled',
            'assets/icons_tcg/scripts/persistence/tcg_session_coordinator.gdc': b'compiled',
            'assets/mods/iconic_elements/scripts/match_recovery.gdc': b'compiled',
            'assets/mods/iconic_elements/native/bin/iconic_elements.gdextension': b'descriptor',
            'lib/arm64-v8a/'+self.library: self.native,
            'lib/arm64-v8a/libgodot_android.so': bytes(self.native),
        }
    def tearDown(self):
        self.tmp.cleanup()
    def validate(self):
        apk = self.root/'fixture.apk'
        with zipfile.ZipFile(apk, 'w') as archive:
            for name, value in self.entries.items(): archive.writestr(name, value)
        with patch.object(platform, 'generate', return_value=self.manifest):
            return platform.validate_apk(apk, self.root)
    def test_valid_is_static_only(self):
        self.assertFalse(self.validate()['runtime_tested'])
    def test_missing_recovery_codec(self):
        del self.entries['assets/icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gdc']
        with self.assertRaisesRegex(ValueError, 'Missing'): self.validate()
    def test_changed_native_bytes(self):
        self.entries['lib/arm64-v8a/'+self.library] = bytes(self.native)+b'changed'
        with self.assertRaisesRegex(ValueError, 'digest'): self.validate()
    def test_wrong_abi(self):
        struct.pack_into('<H', self.native, 18, 62)
        with self.assertRaisesRegex(ValueError, 'ABI'): self.validate()
    def test_changed_manifest(self):
        changed = copy.deepcopy(self.manifest)
        changed['record']['sources']['res://rules.gd'] = 'b'*64
        self.entries['assets/shared/persistence/recovery-build.json'] = json.dumps(changed).encode()
        with self.assertRaisesRegex(ValueError, 'provenance'): self.validate()
    def test_unstripped_source(self):
        self.entries['assets/icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd'] = b'raw source'
        with self.assertRaisesRegex(ValueError, 'stripped'): self.validate()
    def test_unaligned_engine(self):
        engine = bytearray(self.native)
        struct.pack_into('<Q', engine, 112, 4096)
        self.entries['lib/arm64-v8a/libgodot_android.so'] = engine
        with self.assertRaisesRegex(ValueError, '16KiB'): self.validate()
    def test_extra_abi(self):
        self.entries['lib/x86_64/libgodot_android.so'] = b'wrong abi'
        with self.assertRaisesRegex(ValueError, 'ABI set'): self.validate()

if __name__ == '__main__': unittest.main()
