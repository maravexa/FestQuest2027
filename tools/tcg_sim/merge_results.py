#!/usr/bin/env python3
"""
merge_results.py — folds the sharded sim_matches.gd outputs into one result set and derives the
aggregates the balance report is written from.

Usage:
    python3 tools/tcg_sim/merge_results.py [--out tools/tcg_sim/out/merged.json]
                                           [--glob 'tools/tcg_sim/out/results_*.json']
                                           [--stats tools/tcg_sim/out/deck_stats.json]

Every pair in the sweep is ORDERED (deck i in the player seat vs deck j in the opponent seat), and
both orders are played. A matchup's true win rate therefore combines two rows: i's wins as player
in (i, j) plus i's wins as opponent in (j, i). Doing it that way cancels any first-player or seat
asymmetry rather than assuming there is none.

Win rates are computed over DECIDED games only. The engine ends a match that passes
TCG_MAX_TURNS as "defeat" — an automatic loss for the player seat — so folding timeouts into the
numerator would quietly credit them to the opponent seat. They are reported separately instead.
"""

import argparse
import copy
import glob
import gzip
import json
import math
import sys
from collections import defaultdict
from pathlib import Path

Z = 1.959964  # 95%
ARTIFACT_SCHEMA_VERSION = 1


def wilson(successes: int, n: int) -> tuple:
    """95% Wilson score interval — behaves sensibly at small n and near 0/1, where the normal
    approximation does not."""
    if n <= 0:
        return (0.0, 1.0)
    p = successes / n
    denom = 1.0 + Z * Z / n
    centre = (p + Z * Z / (2 * n)) / denom
    margin = Z * math.sqrt(p * (1 - p) / n + Z * Z / (4 * n * n)) / denom
    return (max(0.0, centre - margin), min(1.0, centre + margin))


CONFIG_KEYS = (
    "schema_version", "run_id", "manifest_id", "config_id", "source_revision", "content_fingerprint",
    "deck_dir", "deck_count", "games_per_pair", "base_seed", "difficulty_tier",
    "tier_p1", "tier_p2", "features_p1", "features_p2", "rules_path", "match_rules",
    "mirror_only", "deck_files", "filter_decks", "telemetry_profile", "shards",
)
ORCHESTRATED_KEYS = (
    "run_id", "manifest_id", "config_id", "task_id", "worker_id", "source_revision",
    "content_fingerprint",
)


def _read_json(path: str) -> dict:
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rt", encoding="utf-8") as handle:
        return json.load(handle)


def _config_projection(meta: dict) -> dict:
    return {key: meta.get(key) for key in CONFIG_KEYS if key in meta}


def _normalized_meta(blob: dict) -> dict:
    """Flatten v1 artifact envelopes for comparison while preserving old bare-meta inputs."""
    meta = copy.deepcopy(blob.get("meta", {}))
    run = blob.get("run")
    task = blob.get("task")
    if isinstance(run, dict) and isinstance(task, dict):
        meta.update({
            "schema_version": blob.get("schema_version"),
            "run_id": run.get("id"),
            "manifest_id": run.get("manifest_id"),
            "config_id": run.get("config_id"),
            "source_revision": run.get("source_revision"),
            "content_fingerprint": run.get("content_fingerprint"),
            "task_id": task.get("id"),
            "task_attempt": task.get("attempt"),
            "worker_id": task.get("host"),
            "shard": task.get("shard"),
            "shards": task.get("shards"),
        })
    return meta


def _validate_shards(shards: list[tuple[str, dict]], allow_legacy: bool) -> None:
    orchestrated = [all(meta.get(key) for key in ORCHESTRATED_KEYS) for _, meta in shards]
    if any(orchestrated) and not all(orchestrated):
        raise SystemExit("merge_results: cannot mix orchestrated and legacy shard artifacts")
    if not all(orchestrated):
        if not allow_legacy:
            raise SystemExit(
                "merge_results: legacy shards have no run/config provenance; "
                "pass --allow-legacy to merge them explicitly"
            )
        print(
            "merge_results: WARNING: legacy compatibility mode cannot verify source/content identity",
            file=sys.stderr,
        )
    else:
        unsupported = [path for path, meta in shards
                       if meta.get("schema_version") != ARTIFACT_SCHEMA_VERSION]
        if unsupported:
            raise SystemExit(
                f"merge_results: unsupported artifact schema in {unsupported[0]} "
                f"(expected {ARTIFACT_SCHEMA_VERSION})"
            )

    first_path, first_meta = shards[0]
    expected = _config_projection(first_meta)
    for path, meta in shards[1:]:
        actual = _config_projection(meta)
        if actual != expected:
            different = sorted(set(expected) | set(actual))
            different = [key for key in different if expected.get(key) != actual.get(key)]
            raise SystemExit(
                f"merge_results: shard metadata mismatch in {path} versus {first_path}: "
                f"{', '.join(different)}"
            )

    declared = first_meta.get("shards")
    indices = [meta.get("shard") for _, meta in shards]
    if not isinstance(declared, int) or declared < 1:
        raise SystemExit("merge_results: invalid or missing meta.shards")
    if any(not isinstance(index, int) for index in indices):
        raise SystemExit("merge_results: invalid or missing meta.shard")
    if len(set(indices)) != len(indices):
        raise SystemExit("merge_results: duplicate shard index across artifacts")
    if all(orchestrated):
        task_ids = [meta["task_id"] for _, meta in shards]
        if len(set(task_ids)) != len(task_ids):
            raise SystemExit("merge_results: duplicate task id across artifacts")
    expected_indices = set(range(declared))
    actual_indices = set(indices)
    if actual_indices != expected_indices:
        missing = sorted(expected_indices - actual_indices)
        extra = sorted(actual_indices - expected_indices)
        raise SystemExit(
            f"merge_results: incomplete shard set (missing={missing[:10]}, extra={extra[:10]})"
        )


def load_shards(pattern: str, allow_legacy: bool = False, *,
                include_turn_telemetry: bool = True) -> tuple:
    """Load validated pairs, optionally omitting turn trees unused by summary merging.

    The default remains lossless for the matchup observatory. Omitting these trees bounds
    XL summary memory without modifying artifacts or discarding stats, flow, or outcomes.
    """
    files = sorted(glob.glob(pattern))
    if not files:
        raise SystemExit(f"merge_results: no shard files matched {pattern}")
    loaded, rows = [], []
    for path in files:
        try:
            blob = _read_json(path)
            meta = _normalized_meta(blob)
            pairs = blob["pairs"]
        except (OSError, json.JSONDecodeError, KeyError, TypeError) as exc:
            raise SystemExit(f"merge_results: invalid shard {path}: {exc}") from exc
        if not isinstance(meta, dict) or not isinstance(pairs, list):
            raise SystemExit(f"merge_results: invalid shard shape in {path}")
        loaded.append((path, meta))
        if not include_turn_telemetry:
            for pair in pairs:
                pair.pop("pair_turn_telemetry", None)
                pair.pop("turn_telemetry", None)
        rows.extend(pairs)
        # Release shard-level distributions before decoding the next artifact.
        del blob, pairs
    _validate_shards(loaded, allow_legacy)
    meta = copy.deepcopy(loaded[0][1])
    # Per-task identity and placement are not properties of the merged result.
    for key in ("task_id", "task_attempt", "worker_id", "shard"):
        meta.pop(key, None)
    seen = {r["pair_index"] for r in rows}
    if len(seen) != len(rows):
        raise SystemExit("merge_results: duplicate pair_index across shards — shards overlap")
    meta["shard_files"] = files
    meta["pairs_total"] = len(rows)
    return meta, rows


def accumulate(dst: dict, src: dict) -> None:
    """Recursively sums the numeric leaves of src into dst (mirrors the GDScript accumulator)."""
    for key, value in src.items():
        if isinstance(value, dict):
            accumulate(dst.setdefault(key, {}), value)
        elif isinstance(value, (int, float)):
            dst[key] = dst.get(key, 0) + value


def deck_identities(rows: list[dict], stats_blob: dict) -> tuple[dict, dict]:
    """Simulation indices follow folder-union order, not static-stat display order."""
    names = {}
    faction_of = {deck["deck_name"]: deck["faction_name"]
                  for deck in stats_blob.get("decks", [])}
    for row in rows:
        index, name = row["player_index"], row["player_deck"]
        if index in names and names[index] != name:
            raise SystemExit(f"merge_results: inconsistent deck identity for index {index}")
        names[index] = name
    return names, faction_of


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--glob", default="tools/tcg_sim/out/results_*.json")
    ap.add_argument("--out", default="tools/tcg_sim/out/merged.json")
    ap.add_argument("--stats", default="tools/tcg_sim/out/deck_stats.json")
    ap.add_argument(
        "--allow-legacy", action="store_true",
        help="explicitly accept pre-provenance shard files (source identity cannot be verified)",
    )
    args = ap.parse_args()

    meta, rows = load_shards(args.glob, allow_legacy=args.allow_legacy,
                             include_turn_telemetry=False)

    stats_blob = {}
    if Path(args.stats).exists():
        stats_blob = json.load(open(args.stats))
    names, faction_of = deck_identities(rows, stats_blob)

    n_decks = max(names) + 1
    by_pair = {(r["player_index"], r["opponent_index"]): r for r in rows}
    missing = [(i, j) for i in range(n_decks) for j in range(n_decks) if (i, j) not in by_pair]
    if missing:
        raise SystemExit(f"merge_results: {len(missing)} ordered pairs missing, e.g. {missing[:5]}")

    # --- Seat-combined matchups -------------------------------------------------------------
    # i's wins = its wins in the player seat of (i, j) + its wins in the opponent seat of (j, i).
    matchups = {}
    for i in range(n_decks):
        for j in range(n_decks):
            if i == j:
                a = by_pair[(i, i)]
                wins, decided = a["player_wins"], a["player_wins"] + a["opponent_wins"]
                timeouts, games, turns = a["timeouts"], a["games"], a["mean_turns"] * a["games"]
                deck_hp = opponent_hp = (
                    float(a.get("mean_player_hp", 0)) + float(a.get("mean_opponent_hp", 0))) / 2
            else:
                a, b = by_pair[(i, j)], by_pair[(j, i)]
                wins = a["player_wins"] + b["opponent_wins"]
                decided = (a["player_wins"] + a["opponent_wins"]
                           + b["player_wins"] + b["opponent_wins"])
                timeouts = a["timeouts"] + b["timeouts"]
                games = a["games"] + b["games"]
                turns = a["mean_turns"] * a["games"] + b["mean_turns"] * b["games"]
                deck_hp = (float(a.get("mean_player_hp", 0)) * a["games"]
                           + float(b.get("mean_opponent_hp", 0)) * b["games"]) / games
                opponent_hp = (float(a.get("mean_opponent_hp", 0)) * a["games"]
                               + float(b.get("mean_player_hp", 0)) * b["games"]) / games
            lo, hi = wilson(wins, decided)
            matchups[f"{i}:{j}"] = {
                "deck": names[i], "opponent": names[j],
                "wins": wins, "decided": decided, "games": games, "timeouts": timeouts,
                "win_rate": (wins / decided) if decided else 0.0,
                "ci_low": lo, "ci_high": hi,
                "mean_turns": turns / games if games else 0.0,
                "mean_deck_hp": deck_hp,
                "mean_opponent_hp": opponent_hp,
                "mean_hp_margin": deck_hp - opponent_hp,
                # A matchup is only called polarized when the whole interval sits off 50%.
                "polarized": decided > 0 and (lo > 0.5 or hi < 0.5),
            }

    # --- Seat bias --------------------------------------------------------------------------
    # Across every ordered pair, how often does the player seat win? Should be ~50%; a drift means
    # going first (or the seat plumbing) matters and every other number needs that caveat.
    seat_wins = sum(r["player_wins"] for r in rows)
    seat_decided = sum(r["player_wins"] + r["opponent_wins"] for r in rows)
    seat_lo, seat_hi = wilson(seat_wins, seat_decided)

    # --- Per-deck ---------------------------------------------------------------------------
    decks_out = []
    for i in range(n_decks):
        wins = sum(matchups[f"{i}:{j}"]["wins"] for j in range(n_decks) if j != i)
        decided = sum(matchups[f"{i}:{j}"]["decided"] for j in range(n_decks) if j != i)
        lo, hi = wilson(wins, decided)
        totals: dict = {}
        for j in range(n_decks):
            # The outcomes telemetry profile intentionally omits all observation aggregates.
            accumulate(totals, by_pair[(i, j)].get("stats_totals", {}))
        decks_out.append({
            "index": i, "deck": names[i], "faction": faction_of.get(names[i], "?"),
            "wins": wins, "decided": decided,
            "win_rate": wins / decided if decided else 0.0,
            "ci_low": lo, "ci_high": hi,
            "mirror_win_rate": matchups[f"{i}:{i}"]["win_rate"],
            "mean_turns": sum(matchups[f"{i}:{j}"]["mean_turns"] for j in range(n_decks)) / n_decks,
            "best": max(((matchups[f"{i}:{j}"]["win_rate"], names[j])
                         for j in range(n_decks) if j != i), default=(0, "")),
            "worst": min(((matchups[f"{i}:{j}"]["win_rate"], names[j])
                          for j in range(n_decks) if j != i), default=(0, "")),
            "player_seat_stats": totals,
        })
    decks_out.sort(key=lambda d: -d["win_rate"])

    # --- Per-faction ------------------------------------------------------------------------
    fac_wins, fac_decided = defaultdict(int), defaultdict(int)
    cross_faction = defaultdict(lambda: [0, 0])  # (attacker faction, defender faction) -> [w, n]
    for i in range(n_decks):
        fi = faction_of.get(names[i], "?")
        for j in range(n_decks):
            if i == j:
                continue
            m = matchups[f"{i}:{j}"]
            fj = faction_of.get(names[j], "?")
            if fi != fj:
                fac_wins[fi] += m["wins"]
                fac_decided[fi] += m["decided"]
            cell = cross_faction[f"{fi}|{fj}"]
            cell[0] += m["wins"]
            cell[1] += m["decided"]

    factions_out = []
    for fac in sorted(fac_decided):
        lo, hi = wilson(fac_wins[fac], fac_decided[fac])
        factions_out.append({
            "faction": fac, "wins": fac_wins[fac], "decided": fac_decided[fac],
            "win_rate": fac_wins[fac] / fac_decided[fac] if fac_decided[fac] else 0.0,
            "ci_low": lo, "ci_high": hi,
        })
    factions_out.sort(key=lambda f: -f["win_rate"])

    fac_matrix = {}
    for key, (w, n) in cross_faction.items():
        lo, hi = wilson(w, n)
        fac_matrix[key] = {"wins": w, "decided": n,
                           "win_rate": w / n if n else 0.0, "ci_low": lo, "ci_high": hi}

    total_games = sum(r["games"] for r in rows)
    total_timeouts = sum(r["timeouts"] for r in rows)
    ai_mode_pairs: dict = {}
    for row in rows:
        accumulate(ai_mode_pairs, row.get("mode_pairs", {}))
    for mode in ai_mode_pairs.values():
        decided = int(mode.get("decided", 0))
        mode["player_win_rate"] = mode.get("player_wins", 0) / decided if decided else 0.0
    merged = {
        "meta": {**meta, "total_games": total_games, "total_timeouts": total_timeouts,
                 "timeout_rate": total_timeouts / total_games if total_games else 0.0,
                 "player_seat_win_rate": seat_wins / seat_decided if seat_decided else 0.0,
                 "player_seat_ci": [seat_lo, seat_hi]},
        "deck_names": names,
        "decks": decks_out,
        "factions": factions_out,
        "faction_matrix": fac_matrix,
        "matchups": matchups,
        "ai_mode_pairs": ai_mode_pairs,
    }
    Path(args.out).parent.mkdir(parents=True, exist_ok=True)
    json.dump(merged, open(args.out, "w"), indent=2)

    print(f"merged {len(rows)} ordered pairs / {total_games} matches -> {args.out}")
    print(f"timeout rate {merged['meta']['timeout_rate']:.4f}  "
          f"player-seat win rate {merged['meta']['player_seat_win_rate']:.4f} "
          f"[{seat_lo:.3f}, {seat_hi:.3f}]")
    print(f"\n{'deck':<34}{'faction':<17}{'win%':>7}{'95% CI':>18}{'best':>8}{'worst':>8}")
    for d in decks_out:
        print(f'{d["deck"][9:]:<34}{d["faction"]:<17}{d["win_rate"]*100:>6.1f}%'
              f'  [{d["ci_low"]*100:5.1f}, {d["ci_high"]*100:5.1f}]'
              f'{d["best"][0]*100:>8.0f}{d["worst"][0]*100:>8.0f}')
    print(f"\n{'faction':<20}{'win%':>7}{'95% CI':>18}")
    for f in factions_out:
        print(f'{f["faction"]:<20}{f["win_rate"]*100:>6.1f}%  [{f["ci_low"]*100:5.1f}, {f["ci_high"]*100:5.1f}]')


if __name__ == "__main__":
    main()
