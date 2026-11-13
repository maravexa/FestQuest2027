"""Preparation/isolation/provenance boundaries; no engine, builds or player profiles."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import verify_empire_product_export as harness


class HarnessTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.project = self.root / "plain-project"
        self.project.mkdir()
        for path in ("empire_icon/assets", "ff27/assets/characters", "ff27/assets/terrain", "tools"):
            (self.project / path).mkdir(parents=True)
        self.original = 'config_version=5\n[application]\nrun/main_scene="res://ff27/scenes/main_menu.tscn"\nrun/main_scene.icons_mini="res://icons_mini/scenes/mini_main.tscn"\nrun/main_scene.tcg_only="res://icons_tcg/scenes/tcg_main.tscn"\n'
        (self.project / "project.godot").write_text(self.original)
        (self.project / "export_presets.cfg").write_text('[preset.9]\nname="Icons Mini 3D — Linux"\nplatform="Linux"\ncustom_features="icons_mini,season_s25"\nscript_export_mode=2\n[preset.9.options]\ncustom_template/release=""\n')
        (self.project / "owner.gd").write_text("extends RefCounted\n")
        for name in harness.FIXTURES:
            (self.project / "tools" / (name + ".gd")).write_text('extends "res://tools/fixture_parent.gd"\n')
            (self.project / "tools" / (name + ".tscn")).write_text('[gd_scene]\n')
        self.output = self.root / "plan"

    def prepare(self):
        args = argparse.Namespace(project=self.project, output=self.output, godot=Path("/deliberately/not/executed/godot"))
        with patch.object(harness.subprocess, "run", side_effect=AssertionError("prepare cannot run engines/exports")):
            self.assertEqual(harness.prepare(args), 0)
        return self.output / "plan.json"

    def test_prepare_changes_only_diagnostic_root_and_two_boot_settings(self):
        before = harness.script_sources(self.project)
        presets = (self.project / "export_presets.cfg").read_bytes()
        plan_path = self.prepare()
        plan, project = harness.check_plan(plan_path)
        self.assertEqual(before, harness.script_sources(project))
        self.assertEqual(presets, (project / "export_presets.cfg").read_bytes())
        self.assertIn('run/main_scene.tcg_only="res://icons_tcg/scenes/tcg_main.tscn"', (project / "project.godot").read_text())
        self.assertEqual(self.original.encode(), (self.output / "project.godot.original").read_bytes())
        self.assertEqual(len(plan["fixtures"]), 13)
        self.assertNotIn("res://tools/", (project / harness.FIXTURE_ROOT / "verify_empire_restart.gd").read_text())
        self.assertTrue(all(not argument.startswith("HOME=") for command in plan["commands"].values() for argument in command))

    def test_refuses_git_worktree_before_mutating(self):
        (self.project / ".git").write_text("gitdir: elsewhere\n")
        with self.assertRaisesRegex(ValueError, "Git checkout"):
            self.prepare()
        self.assertFalse(self.output.exists())
        self.assertEqual(self.original, (self.project / "project.godot").read_text())

    def test_refuses_existing_fixture_instead_of_overwriting(self):
        fixture = self.project / harness.FIXTURE_ROOT
        fixture.mkdir()
        (fixture / "retained.txt").write_text("preserve")
        with self.assertRaisesRegex(ValueError, "preserved"):
            self.prepare()
        self.assertEqual("preserve", (fixture / "retained.txt").read_text())

    def test_rejects_mini2d_preset_before_mutating(self):
        path = self.project / "export_presets.cfg"
        path.write_text(path.read_text().replace("icons_mini,season_s25", "icons_mini,mini_2d,season_s25"))
        with self.assertRaisesRegex(ValueError, "without Mini2D"):
            self.prepare()
        self.assertFalse(self.output.exists())

    def test_plan_detects_changed_production_source(self):
        path = self.prepare()
        (self.project / "owner.gd").write_text("extends Node\n")
        with self.assertRaisesRegex(ValueError, "Production source changed"):
            harness.check_plan(path)

    def test_plan_detects_changed_fixture(self):
        path = self.prepare()
        (self.project / harness.FIXTURE_ROOT / "empire_product_export_probe.gd").write_text("changed")
        with self.assertRaisesRegex(ValueError, "Diagnostic fixture changed"):
            harness.check_plan(path)

    def test_isolation_preserves_home_and_creates_distinct_xdg_roots(self):
        home, codex_home = os.environ.get("HOME"), os.environ.get("CODEX_HOME")
        env = harness.environment(self.root / "profile")
        self.assertEqual(env.get("HOME"), home)
        self.assertEqual(env.get("CODEX_HOME"), codex_home)
        self.assertTrue(Path(env["XDG_DATA_HOME"]).is_dir())
        self.assertEqual(env["TCG_CONTRACT_USER_ROOT"], env["XDG_DATA_HOME"])
        with self.assertRaises(FileExistsError): harness.environment(self.root / "profile")

    def test_provenance_rejects_damaged_schema_checksum_and_paths(self):
        record = {"schema": 1, "sources": {"res://owner.gd": "a" * 64}, "native": {}}
        checksum = hashlib.sha256(json.dumps(record, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
        self.assertEqual(harness._provenance({"record": record, "checksum": checksum}), record)
        with self.assertRaisesRegex(ValueError, "checksum"):
            harness._provenance({"record": record, "checksum": "b" * 64})
        with self.assertRaisesRegex(ValueError, "schema"):
            harness._provenance({"record": record, "checksum": checksum, "extra": True})
        record["sources"] = {"res://../outside.gd": "a" * 64}
        with self.assertRaisesRegex(ValueError, "source entry"):
            harness._provenance({"record": record, "checksum": checksum})

    def test_advertised_import_requires_actual_remapped_payload(self):
        class FakePack:
            entries = {"image.png.import": object()}
            def read_bytes(self, _path): return b'[remap]\npath="res://.godot/imported/image.ctex"\n\0'
        pack = FakePack()
        self.assertFalse(harness._resolve(pack, "res://image.png"))
        pack.entries[".godot/imported/image.ctex"] = object()
        self.assertTrue(harness._resolve(pack, "res://image.png"))

    def test_normal_artifact_cannot_also_be_diagnostic_artifact(self):
        path = self.root / "artifact"
        with self.assertRaisesRegex(ValueError, "separate files"):
            harness.inspect_pair(path, path, self.project)

    def test_save_performance_is_an_explicit_default_profile_case(self):
        self.assertIn("verify_empire_save_performance", harness.FIXTURES)
        self.assertEqual(harness.CASES["save-performance"], [
            ("--ei-save-performance=profile", r"^EMPIRE SAVE PERFORMANCE: PASS \[profile\] \(0 failures\)$")])
        path = self.prepare()
        plan, project = harness.check_plan(path)
        self.assertIn("verify_empire_save_performance.gd", plan["fixtures"])
        self.assertIn("verify_empire_save_performance.tscn", plan["fixtures"])
        self.assertTrue((project / harness.FIXTURE_ROOT / "verify_empire_save_performance.tscn").is_file())

    def test_save_case_requires_fixture_owned_packet_path_proof(self):
        class RecordingRun:
            output = self.root / "case-evidence"
            calls = []
            def stage(self, label, command, _env, markers):
                self.calls.append((label, command, markers))
                return True
        run = RecordingRun()
        self.assertTrue(harness.run_cases(run, Path("/not/executed/product"), None, ["save-performance"]))
        label, command, markers = run.calls[0]
        self.assertEqual(label, "save-performance-1")
        self.assertIn("--ei-save-performance=profile", command)
        self.assertIn(r"^PASS production autosave selects guarded packet fast path$", markers)
        self.assertIn(r"^PASS frame-loop autosave retains guarded packet fast path$", markers)


if __name__ == "__main__": unittest.main()
