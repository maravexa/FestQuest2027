#!/usr/bin/env python3
from __future__ import annotations

import importlib.util
from pathlib import Path
import tempfile
import unittest


SCRIPT = Path(__file__).with_name("increment_build.py")
SPEC = importlib.util.spec_from_file_location("increment_build", SCRIPT)
assert SPEC is not None and SPEC.loader is not None
increment_build = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(increment_build)


class IncrementBuildTest(unittest.TestCase):
    def fixture(self, root: Path) -> None:
        (root / "autoloads/constants").mkdir(parents=True)
        (root / "mods/iconic_elements").mkdir(parents=True)
        (root / "autoloads/constants/constants.gd").write_text('const BUILD_VERSION: String = "0.6.11-Alpha"\n')
        (root / "mods/iconic_elements/mod.json").write_text('{\n  "version": "0.6.11-Alpha"\n}\n')
        desktop = '\n'.join([
            'export_path="build/FestQuest_0.6.11-Alpha.exe"',
            'application/file_version="0.6.11.0"',
            'application/product_version="0.6.11.0"',
        ])
        mac = '\n'.join(['application/short_version="0.6.11"', 'application/version="0.6.11"'])
        android = '\n'.join([
            'export_path="build/App-0.6.11-Alpha.apk"',
            'version/code=8',
            'version/name="0.6.11-Alpha"',
        ])
        # Production has four Windows pairs, one macOS pair and three Android presets.
        (root / "export_presets.cfg").write_text('\n'.join([desktop] * 4 + [mac] + [android] * 3) + '\n')
        (root / "CHANGELOG.md").write_text("# Changelog\n\n## Unreleased\n\n## 0.6.11-Alpha — prior\n")

    def test_default_increment_updates_every_owned_field(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            self.fixture(root)
            old, code, files = increment_build.updated_files(root, increment_build.next_version(increment_build.current_version(root)))
            self.assertEqual((old, code), ("0.6.11-Alpha", 9))
            for path, text in files.items():
                path.write_text(text)
            increment_build.validate(root, "0.6.12-Alpha", 9)
            presets = (root / "export_presets.cfg").read_text()
            self.assertNotIn("0.6.11", presets)
            self.assertEqual(presets.count('application/file_version="0.6.12.0"'), 4)
            self.assertIn("## 0.6.12-Alpha\n", (root / "CHANGELOG.md").read_text())

    def test_explicit_release_and_inconsistent_android_codes(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            self.fixture(root)
            old, code, files = increment_build.updated_files(root, "0.7.0-Beta")
            self.assertEqual((old, code), ("0.6.11-Alpha", 9))
            self.assertIn('version/name="0.7.0-Beta"', files[root / "export_presets.cfg"])
            path = root / "export_presets.cfg"
            path.write_text(path.read_text().replace("version/code=8", "version/code=7", 1))
            with self.assertRaisesRegex(ValueError, "three identical Android version codes"):
                increment_build.updated_files(root, "0.7.0-Beta")


if __name__ == "__main__":
    unittest.main()
