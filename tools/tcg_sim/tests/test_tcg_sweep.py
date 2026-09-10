import concurrent.futures
import gzip
import importlib.util
import json
import tempfile
import threading
import unittest
from pathlib import Path


TOOL_PATH = Path(__file__).parents[1] / "tcg_sweep.py"
SPEC = importlib.util.spec_from_file_location("tcg_sweep", TOOL_PATH)
tcg_sweep = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(tcg_sweep)


def manifest_for(run_dir: Path) -> dict:
    manifest = {
        "schema": tcg_sweep.MANIFEST_SCHEMA,
        "run_id": "test-run",
        "created_at": "2026-01-01T00:00:00Z",
        "source": {
            "source_revision": "abc123",
            "content_fingerprint": "feedface",
            "godot_version": "4.7.test",
        },
        "simulation": {
            "decks": "res://decks/", "games": 3, "seed": 5, "tier": 2,
            "tier_p1": None, "tier_p2": None, "features_p1": "all", "features_p2": "all",
            "rules": "res://rules.tres", "filter_decks": [], "mirror": False,
            "selftest": False, "telemetry_profile": "audit", "match_log": False,
            "events_sample": 0,
        },
        "config_id": "config123",
        "task_count": 1,
        "expected_pairs": 1,
        "deck_count": 1,
        "tasks": [{"task_id": "shard-00000", "shard": 0, "shards": 1}],
    }
    manifest["manifest_id"] = tcg_sweep.digest(manifest)
    tcg_sweep.atomic_json(run_dir / "manifest.json", manifest)
    return manifest


class SweepContractTests(unittest.TestCase):
    def test_atomic_json_allows_concurrent_status_writers(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "status.json"
            writers = 16
            barrier = threading.Barrier(writers)

            def write_status(index: int) -> None:
                barrier.wait()
                tcg_sweep.atomic_json(path, {"writer": index})

            with concurrent.futures.ThreadPoolExecutor(max_workers=writers) as executor:
                list(executor.map(write_status, range(writers)))
            self.assertIn(json.loads(path.read_text(encoding="utf-8"))["writer"], range(writers))

    def test_summary_adds_completed_and_running_match_counts(self):
        manifest = {
            "simulation": {"games": 10}, "expected_pairs": 2,
        }
        status = {
            "tasks": {
                "done": {"state": "complete", "artifact": {"games": 10}, "progress": {}},
                "live": {"state": "running", "artifact": None,
                         "progress": {"matches_completed": 4}},
            },
            "started_epoch": None,
        }
        tcg_sweep.update_summary(status, manifest)
        self.assertEqual(status["summary"]["matches_completed"], 14)

    def test_expected_pairs_honors_prefixed_filters_and_mirror(self):
        with tempfile.TemporaryDirectory() as temporary:
            repo = Path(temporary)
            for folder in ("one", "two"):
                directory = repo / "decks" / folder
                directory.mkdir(parents=True)
                (directory / "same.tres").touch()
            sim = {
                "decks": "res://decks/one/,res://decks/two/", "mirror": True,
                "filter_decks": ["two/same"],
            }
            self.assertEqual(tcg_sweep.expected_pair_count(repo, sim), (1, 2))
            self.assertEqual(tcg_sweep.expected_pair_indices(repo, sim), ([3], 2))

    def test_manifest_tampering_is_rejected(self):
        with tempfile.TemporaryDirectory() as temporary:
            run_dir = Path(temporary)
            manifest = manifest_for(run_dir)
            manifest["task_count"] = 2
            tcg_sweep.atomic_json(run_dir / "manifest.json", manifest)
            with self.assertRaisesRegex(tcg_sweep.SweepError, "manifest_id"):
                tcg_sweep.load_manifest(run_dir)

    def test_nested_result_provenance_and_checksum_are_verified(self):
        with tempfile.TemporaryDirectory() as temporary:
            run_dir = Path(temporary)
            manifest = manifest_for(run_dir)
            task = manifest["tasks"][0]
            result = {
                "schema_version": tcg_sweep.RESULT_SCHEMA_VERSION,
                "run": {
                    "id": "test-run", "manifest_id": manifest["manifest_id"],
                    "config_id": "config123",
                    "source_revision": "abc123", "content_fingerprint": "feedface",
                },
                "task": {"id": "shard-00000", "attempt": 1, "host": "test-worker",
                         "shard": 0, "shards": 1},
                "meta": {
                    "shard": 0, "shards": 1, "telemetry_profile": "audit",
                    "deck_dir": "res://decks/", "games_per_pair": 3, "base_seed": 5,
                    "difficulty_tier": 2, "tier_p1": 2, "tier_p2": 2,
                    "features_p1": "all", "features_p2": "all",
                    "rules_path": "res://rules.tres", "mirror_only": False,
                    "filter_decks": [], "pairs_played": 1,
                },
                "pairs": [{"pair_index": 0, "games": 3}],
            }
            artifact, checksum_path = tcg_sweep.artifact_paths(run_dir, task["task_id"])
            artifact.parent.mkdir()
            with gzip.open(artifact, "wt", encoding="utf-8") as handle:
                json.dump(result, handle)
            checksum = tcg_sweep.sha256_file(artifact)
            checksum_path.write_text(f"{checksum}  {artifact.name}\n", encoding="ascii")
            summary = tcg_sweep.verify_artifact(run_dir, manifest, task)
            self.assertEqual(summary["pairs"], 1)
            self.assertEqual(summary["games"], 3)

    def test_result_rejects_wrong_task_identity(self):
        with tempfile.TemporaryDirectory() as temporary:
            run_dir = Path(temporary)
            manifest = manifest_for(run_dir)
            task = manifest["tasks"][0]
            path = run_dir / "wrong.json"
            path.write_text(json.dumps({
                "schema_version": tcg_sweep.RESULT_SCHEMA_VERSION,
                "run": {"id": "test-run", "manifest_id": manifest["manifest_id"],
                        "config_id": "config123",
                        "source_revision": "abc123", "content_fingerprint": "feedface"},
                "task": {"id": "other", "attempt": 1, "host": "test-worker",
                         "shard": 0, "shards": 1},
                "meta": {
                    "shard": 0, "shards": 1, "telemetry_profile": "audit",
                    "deck_dir": "res://decks/", "games_per_pair": 3, "base_seed": 5,
                    "difficulty_tier": 2, "tier_p1": 2, "tier_p2": 2,
                    "features_p1": "all", "features_p2": "all",
                    "rules_path": "res://rules.tres", "mirror_only": False,
                    "filter_decks": [], "pairs_played": 0,
                },
                "pairs": [],
            }), encoding="utf-8")
            with self.assertRaisesRegex(tcg_sweep.SweepError, "task.id"):
                tcg_sweep.validate_result(path, manifest, task)

    def test_raw_and_prefixed_progress_lines_are_accepted(self):
        event = {"type": "tcg_sim", "event": "progress", "matches_completed": 20}
        raw = json.dumps(event)
        self.assertEqual(tcg_sweep.parse_progress_line(raw), event)
        self.assertEqual(tcg_sweep.parse_progress_line("TCG_PROGRESS " + raw), event)
        self.assertIsNone(tcg_sweep.parse_progress_line("ordinary simulator output"))

    def test_selftest_pair_count_is_mirror_only(self):
        with tempfile.TemporaryDirectory() as temporary:
            repo = Path(temporary)
            directory = repo / "decks"
            directory.mkdir()
            for name in ("one", "two", "three"):
                (directory / f"{name}.tres").touch()
            sim = {"decks": "res://decks/", "mirror": False, "selftest": True,
                   "filter_decks": []}
            self.assertEqual(tcg_sweep.expected_pair_count(repo, sim), (3, 3))

    def test_inventory_keeps_ssh_and_scp_arguments_separate(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "hosts.json"
            path.write_text(json.dumps({"hosts": [{
                "name": "node", "ssh": "node", "ssh_args": ["-p", "2222"],
                "scp_args": ["-P", "2222"],
            }]}), encoding="utf-8")
            host = tcg_sweep.parse_inventory(path)[0]
            self.assertEqual(host["ssh_args"], ["-p", "2222"])
            self.assertEqual(host["scp_args"], ["-P", "2222"])


if __name__ == "__main__":
    unittest.main()
