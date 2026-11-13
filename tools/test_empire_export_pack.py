#!/usr/bin/env python3
"""Synthetic format-4 pack tests; no Godot processes, exports, or imports required."""

import hashlib
from pathlib import Path
import struct
import tempfile
import unittest
from unittest.mock import patch

from empire_export_pack import CHUNK_SIZE, HEADER_SIZE, Pack, PackError


def make_pack(items=None, *, prefix=b"", file_base=160, flags=2, padding=0):
    """Build format 4 with nontrivial base/data offsets and a tail directory."""
    if items is None:
        items = [("empire_icon/test.gdc", b"GDSC\x00payload"), ("empty", b"")]
    data = bytearray(b"\0" * file_base)
    records = []
    for name, payload in items:
        data.extend(b"\0" * 13)
        offset = len(data) - file_base
        data.extend(payload)
        raw = name.encode() if isinstance(name, str) else name
        raw += b"\0" * (-len(raw) % 4)
        record = struct.pack("<I", len(raw)) + raw
        record += struct.pack("<QQ16sI", offset, len(payload), hashlib.md5(payload).digest(), 0)
        records.append(record)
    directory = len(data)
    data += struct.pack("<I", len(records)) + b"".join(records)
    data += b"\0" * padding
    data[:40] = struct.pack("<4sIIIIIQQ", b"GDPC", 4, 4, 7, 2, flags, file_base, directory)
    artifact = prefix + data
    if prefix:
        artifact += struct.pack("<Q4s", len(data), b"GDPC")
    return bytearray(artifact), len(prefix), directory


class PackTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / "export"

    def write(self, artifact):
        self.path.write_bytes(artifact)
        return self.path

    def assert_bad(self, artifact, message):
        with self.assertRaisesRegex(PackError, message):
            Pack(self.write(artifact))

    def test_standalone_and_embedded_relative_offsets(self):
        for prefix in (b"", b"ELF executable bytes" * 7):
            with self.subTest(embedded=bool(prefix)):
                artifact, start, directory = make_pack(prefix=prefix, padding=4 if prefix else 0)
                with Pack(self.write(artifact)) as pack:
                    self.assertEqual(pack.pack_start, start)
                    self.assertEqual(pack.pack_end, len(artifact) - (12 if prefix else 0))
                    self.assertEqual(pack.engine_version, (4, 7, 2))
                    self.assertEqual(pack.file_base, start + 160)
                    self.assertEqual(pack.directory_offset, start + directory)
                    self.assertEqual(pack.entries["empire_icon/test.gdc"].offset, start + 173)
                    self.assertEqual(pack.read_bytes("res://empire_icon/test.gdc"), b"GDSC\0payload")
                    self.assertEqual(pack.sha256("empire_icon/test.gdc"), hashlib.sha256(b"GDSC\0payload").hexdigest())
                    self.assertEqual(pack.read_bytes("empty"), b"")
                    with self.assertRaises(TypeError):
                        pack.entries["new"] = None
                self.assertTrue(pack._file.closed)

    def test_format4_filebase_is_relative_without_flag(self):
        artifact, _, _ = make_pack(prefix=b"ELF", flags=0)
        with Pack(self.write(artifact)) as pack:
            self.assertEqual(pack.read_bytes("empire_icon/test.gdc"), b"GDSC\0payload")

    def test_sha256_streams_large_payload(self):
        payload = b"x" * (CHUNK_SIZE * 2 + 19)
        artifact, _, _ = make_pack([("large", payload)])
        with Pack(self.write(artifact)) as pack:
            original = pack._read_exact
            reads = []

            def observed(size, limit):
                reads.append(size)
                return original(size, limit)

            with patch.object(pack, "_read_exact", observed):
                self.assertEqual(pack.sha256("large"), hashlib.sha256(payload).hexdigest())
            self.assertEqual(reads, [CHUNK_SIZE, CHUNK_SIZE, 19])

    def test_md5_mismatch_is_rejected_for_read_and_hash(self):
        artifact, _, _ = make_pack()
        artifact[173] ^= 1
        with Pack(self.write(artifact)) as pack:
            for operation in (pack.read_bytes, pack.sha256):
                with self.assertRaisesRegex(PackError, "MD5 mismatch"):
                    operation("empire_icon/test.gdc")
            self.assertIsInstance(pack.sha256("empire_icon/test.gdc", verify_md5=False), str)

    def test_duplicates_include_resource_prefix_alias(self):
        for second in ("same", "res://same"):
            artifact, _, _ = make_pack([("same", b"a"), (second, b"b")])
            self.assert_bad(artifact, "duplicate")

    def test_invalid_paths_and_utf8(self):
        for name in ("", "/absolute", "a//b", "../escape", "a/./b", "a/../b", "a\\b", "user://x", "a\0b", "a\nb", b"bad\xff"):
            with self.subTest(name=name):
                artifact, _, _ = make_pack([(name, b"data")])
                self.assert_bad(artifact, "path|UTF-8|file count")

    def test_rejects_encryption_sparse_unknown_and_patch_flags(self):
        for flags, message in ((1, "encrypted"), (6, "sparse"), (8, "flags")):
            artifact, _, _ = make_pack(flags=flags)
            self.assert_bad(artifact, message)
        for flags in (1, 2, 4, 8):
            artifact, _, directory = make_pack([("one", b"a")])
            struct.pack_into("<I", artifact, directory + 4 + 4 + 4 + 32, flags)
            self.assert_bad(artifact, "entry flags")

    def test_rejects_header_and_footer_corruption(self):
        artifact, _, _ = make_pack()
        for position, value, message in ((4, 3, "format"), (24, HEADER_SIZE - 1, "file base"), (32, 16, "directory"), (32, len(artifact), "directory")):
            bad = bytearray(artifact)
            struct.pack_into("<I" if position == 4 else "<Q", bad, position, value)
            self.assert_bad(bad, message)
        for bad in (b"", b"GDPC", b"not a pack", b"not a pack" + struct.pack("<Q4s", 999, b"GDPC")):
            self.assert_bad(bad, "pack|bounds")
        artifact, _, _ = make_pack(prefix=b"ELF")
        artifact[3] = 0
        self.assert_bad(artifact, "header")

    def test_rejects_directory_and_payload_bounds(self):
        artifact, _, directory = make_pack([("one", b"data")])
        for position, fmt, value, message in (
            (directory, "I", 0xFFFFFFFF, "count"),
            (directory + 4, "I", 3, "path length"),
            (directory + 4, "I", 0xFFFFFFFC, "path length"),
            (directory + 12, "Q", directory, "payload"),
            (directory + 20, "Q", 0xFFFFFFFFFFFFFFFF, "payload"),
        ):
            with self.subTest(position=position, value=value):
                bad = bytearray(artifact)
                struct.pack_into("<" + fmt, bad, position, value)
                self.assert_bad(bad, message)
        self.assert_bad(artifact[:-1], "count|bounds|truncated")
        self.assert_bad(artifact + b"garbage", "after pack directory")
        self.assert_bad(artifact + b"\0" * 8, "after pack directory")

    def test_truncation_after_open_is_detected(self):
        artifact, _, _ = make_pack()
        with Pack(self.write(artifact)) as pack:
            # Replace the open file with an unbuffered view so truncation is visible.
            pack._file.close()
            pack._file = self.path.open("rb", buffering=0)
            self.path.write_bytes(artifact[:174])
            with self.assertRaisesRegex(PackError, "truncated"):
                pack.sha256("empire_icon/test.gdc")


if __name__ == "__main__":
    unittest.main()
