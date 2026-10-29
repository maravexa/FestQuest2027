import hashlib
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import check_private_elements_audio as guard

class BoundaryTests(unittest.TestCase):
    def test_renamed_bytes_rejected_and_control_allowed(self):
        blocked={hashlib.sha256(b'fixture-audio').hexdigest()}
        self.assertEqual(guard.inspect(b'fixture-audio','renamed.bin',blocked),['renamed.bin'])
        self.assertEqual(guard.inspect(b'cleared','sound.mp3',blocked),[])
    def test_encoded_bundle_rejected_even_when_renamed(self):
        data=b'{"format":"iconic-elements-private-audio-v1","clips":{"38":"Zml4dHVyZQ=="}}'
        self.assertEqual(guard.inspect(data,'renamed.dat',set()),['renamed.dat'])
        self.assertEqual(guard.inspect(b'const FORMAT := "iconic-elements-private-audio-v1"','script.gd',set()),[])
    def test_source_scan_ignores_name(self):
        with tempfile.TemporaryDirectory() as d, patch.object(guard,'fingerprints',return_value={hashlib.sha256(b'fixture-audio').hexdigest()}):
            root=Path(d);(root/'renamed.dat').write_bytes(b'fixture-audio')
            self.assertEqual(guard.check_source(root),['renamed.dat'])
    def test_private_source_exception_requires_exact_path_and_bytes(self):
        data=b'fixture-audio'; digest=hashlib.sha256(data).hexdigest()
        with patch.object(Path,'read_text',return_value='"15": "'+digest+'"'):
            self.assertTrue(guard.approved_source(data,guard.PRIVATE_SOURCE+'15.mp3'))
            self.assertFalse(guard.approved_source(data,'renamed.mp3'))
            self.assertFalse(guard.approved_source(b'altered',guard.PRIVATE_SOURCE+'15.mp3'))
            self.assertEqual(guard.inspect(data,guard.PRIVATE_SOURCE+'15.mp3',{digest}),[guard.PRIVATE_SOURCE+'15.mp3'])
    def test_index_checks_staged_bytes_not_replaced_working_copy(self):
        with tempfile.TemporaryDirectory() as d, patch.object(guard,'fingerprints',return_value={hashlib.sha256(b'fixture-audio').hexdigest()}):
            root=Path(d);subprocess.run(['git','init','-q',str(root)],check=True)
            (root/'renamed.dat').write_bytes(b'fixture-audio')
            subprocess.run(['git','add','renamed.dat'],cwd=root,check=True)
            (root/'renamed.dat').write_bytes(b'cleared')
            self.assertEqual(guard.check_index(root),['renamed.dat'])
            self.assertEqual(guard.check_source(root),[])
if __name__=='__main__':unittest.main()
