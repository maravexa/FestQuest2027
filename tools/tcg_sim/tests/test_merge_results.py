import importlib.util
import json
import tempfile
import unittest
from pathlib import Path


TOOL_PATH = Path(__file__).parents[1] / "merge_results.py"
SPEC = importlib.util.spec_from_file_location("merge_results", TOOL_PATH)
merge_results = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(merge_results)


def write_shard(path: Path, shard: int, config_id: str = "cfg") -> None:
    path.write_text(json.dumps({
        "schema_version": 1,
        "run": {"id": "run", "manifest_id": "manifest", "config_id": config_id,
                "source_revision": "rev",
                "content_fingerprint": "content"},
        "task": {"id": f"task-{shard}", "attempt": 1, "host": f"worker-{shard}",
                 "shard": shard, "shards": 2},
        "meta": {
            "deck_dir": "res://decks/", "deck_count": 2, "games_per_pair": 1,
            "base_seed": 1, "difficulty_tier": 2, "shard": shard, "shards": 2,
            "telemetry_profile": "audit",
        },
        "pairs": [{"pair_index": shard}],
    }), encoding="utf-8")


class MergeIntegrityTests(unittest.TestCase):
    def test_static_stats_order_cannot_relabel_simulation_indices(self):
        rows = [{"player_index": 0, "player_deck": "Pillar"},
                {"player_index": 1, "player_deck": "Duo"}]
        stats = {"decks": [{"deck_name": "Duo", "faction_name": "B"},
                            {"deck_name": "Pillar", "faction_name": "A"}]}
        names, factions = merge_results.deck_identities(rows, stats)
        self.assertEqual(names, {0: "Pillar", 1: "Duo"})
        self.assertEqual(factions[names[0]], "A")

    def test_inconsistent_simulation_identity_is_rejected(self):
        with self.assertRaisesRegex(SystemExit, "inconsistent deck identity"):
            merge_results.deck_identities([
                {"player_index": 0, "player_deck": "A"},
                {"player_index": 0, "player_deck": "B"}], {})

    def test_summary_projection_preserves_outcomes_and_original_telemetry(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            for shard in range(2):
                path = directory / f"{shard}.json"
                write_shard(path, shard)
                blob = json.loads(path.read_text())
                blob["pairs"][0].update({
                    "player_wins": 7, "stats_totals": {"damage": 19},
                    "flow": {"n": 10}, "mode_pairs": {"test": {"decided": 10}},
                    "pair_turn_telemetry": {"p1": {"1": {"hp": 20}}},
                    "turn_telemetry": {"p2": {"1": {"hp": 30}}},
                })
                path.write_text(json.dumps(blob))
            pattern = str(directory / "*.json")
            full_meta, full_rows = merge_results.load_shards(pattern)
            meta, rows = merge_results.load_shards(pattern, include_turn_telemetry=False)
            self.assertEqual(meta, full_meta)
            self.assertEqual(rows, [{k: v for k, v in row.items()
                                    if k not in ("pair_turn_telemetry", "turn_telemetry")}
                                   for row in full_rows])
            self.assertEqual(merge_results.load_shards(pattern)[1], full_rows)

    def test_v1_envelope_is_strictly_validated(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            write_shard(directory / "a.json", 0)
            write_shard(directory / "b.json", 1)
            meta, rows = merge_results.load_shards(str(directory / "*.json"))
            self.assertEqual(len(rows), 2)
            self.assertEqual(meta["run_id"], "run")
            self.assertNotIn("task_id", meta)

    def test_config_mismatch_is_rejected(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            write_shard(directory / "a.json", 0)
            write_shard(directory / "b.json", 1, config_id="different")
            with self.assertRaisesRegex(SystemExit, "config_id"):
                merge_results.load_shards(str(directory / "*.json"))

    def test_legacy_requires_explicit_opt_in(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "legacy.json"
            path.write_text(json.dumps({
                "meta": {"shard": 0, "shards": 1},
                "pairs": [{"pair_index": 0}],
            }), encoding="utf-8")
            with self.assertRaisesRegex(SystemExit, "--allow-legacy"):
                merge_results.load_shards(str(path))
            _, rows = merge_results.load_shards(str(path), allow_legacy=True)
            self.assertEqual(len(rows), 1)

    def test_manual_v1_shards_may_have_empty_coordinator_fields(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            for shard in range(2):
                (directory / f"{shard}.json").write_text(json.dumps({
                    "schema_version": 1,
                    "run": {"id": "", "manifest_id": "", "config_id": "", "source_revision": "",
                            "content_fingerprint": ""},
                    "task": {"id": "", "attempt": 0, "host": "", "shard": shard,
                             "shards": 2},
                    "meta": {"shard": shard, "shards": 2},
                    "pairs": [{"pair_index": shard}],
                }), encoding="utf-8")
            _, rows = merge_results.load_shards(
                str(directory / "*.json"), allow_legacy=True)
            self.assertEqual(len(rows), 2)


if __name__ == "__main__":
    unittest.main()
