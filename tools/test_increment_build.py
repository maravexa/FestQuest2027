#!/usr/bin/env python3
from __future__ import annotations

import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import subprocess
import json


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
        mac = '\n'.join(['application/short_version="0.6.10"', 'application/version="0.6.10"'])
        android = '\n'.join([
            'export_path="build/App-0.6.11-Alpha.apk"',
            'version/code=8',
            'version/name="0.6.11-Alpha"',
        ])
        # Production has five Windows pairs, one macOS pair and four Android presets.
        (root / "export_presets.cfg").write_text('\n'.join([desktop] * 5 + [mac] + [android] * 4) + '\n')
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
            self.assertIn('application/short_version="0.6.12"', presets)
            self.assertEqual(presets.count('application/file_version="0.6.12.0"'), 5)
            self.assertIn("## 0.6.12-Alpha\n", (root / "CHANGELOG.md").read_text())

    def test_cli_rebuilds_after_bump_and_sync_preserves_source(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            self.fixture(root)
            with patch.object(increment_build, "ROOT", root), patch.object(increment_build.sys, "argv", ["increment_build.py"]), patch.object(increment_build, "rebuild_native") as rebuild:
                self.assertEqual(increment_build.main(), 0)
                rebuild.assert_called_once_with(root, increment_build.native_build_commands(root))
            self.assertEqual(increment_build.current_version(root), "0.6.12-Alpha")
            before = (root / "export_presets.cfg").read_text()
            with patch.object(increment_build, "ROOT", root), patch.object(increment_build.sys, "argv", ["increment_build.py", "--sync-native"]), patch.object(increment_build, "rebuild_native") as rebuild:
                self.assertEqual(increment_build.main(), 0)
                rebuild.assert_called_once()
            self.assertEqual((root / "export_presets.cfg").read_text(), before)
            with patch.object(increment_build, "ROOT", root), patch.object(increment_build.sys, "argv", ["increment_build.py", "--dry-run"]), patch.object(increment_build, "rebuild_native") as rebuild:
                self.assertEqual(increment_build.main(), 0)
                rebuild.assert_not_called()
            self.assertEqual(increment_build.current_version(root), "0.6.12-Alpha")

    def test_native_targets_keep_profiles_and_propagate_failures(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            metadata = root / "mods/iconic_elements/native/bin/build-info.json"
            metadata.parent.mkdir(parents=True)
            self.assertEqual(len(increment_build.native_build_commands(root)), 1)
            metadata.write_text(json.dumps({"artifacts": {
                "linux.so": {"target": "x86_64-unknown-linux-gnu", "profile": "release"},
                "windows.dll": {"target": "x86_64-pc-windows-gnu", "profile": "debug"},
            }}))
            commands = increment_build.native_build_commands(root)
            self.assertEqual([command[3] for command in commands],
                             ["x86_64-unknown-linux-gnu", "x86_64-pc-windows-gnu"])
            self.assertNotIn("--debug", commands[0])
            self.assertIn("--debug", commands[1])
            with patch.object(increment_build.subprocess, "run") as run:
                increment_build.rebuild_native(root, commands)
                self.assertEqual(run.call_count, 2)
                run.assert_called_with(commands[1], check=True, cwd=root)
            with patch.object(increment_build.subprocess, "run", side_effect=subprocess.CalledProcessError(1, commands[0])):
                with self.assertRaises(subprocess.CalledProcessError):
                    increment_build.rebuild_native(root, commands)

    def test_explicit_release_and_different_android_codes(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            self.fixture(root)
            old, code, files = increment_build.updated_files(root, "0.7.0-Beta")
            self.assertEqual((old, code), ("0.6.11-Alpha", 9))
            self.assertIn('version/name="0.7.0-Beta"', files[root / "export_presets.cfg"])
            path = root / "export_presets.cfg"
            path.write_text(path.read_text().replace("version/code=8", "version/code=14", 1))
            _, code, files = increment_build.updated_files(root, "0.7.0-Beta")
            self.assertEqual(code, 15)
            self.assertEqual(files[path].count("version/code=15"), 4)
            path.write_text(path.read_text().replace("version/code=14\n", "", 1))
            with self.assertRaisesRegex(ValueError, "four Android version codes"):
                increment_build.updated_files(root, "0.7.0-Beta")


if __name__ == "__main__":
    unittest.main()
