#!/usr/bin/env python3
"""compare_experiments.py — per-variant delta report for a run_experiment.py session.

For each variant vs the baseline:
  • attribution: how many cells (ordered pairs) moved at all — with shared seeds an unmoved
    cell is bit-identical, so this is exact, not statistical;
  • per-deck seat-combined win-rate deltas with a two-proportion z-test (variants at n=400/pair
    move ~±1.5 pts on real single-card changes — the z column is what separates that from noise);
  • guild rollups, band/spread/SD/in-band headline numbers;
  • the biggest single-cell swings, named.

Usage:
  python3 tools/tcg_sim/compare_experiments.py tools/tcg_sim/out/<experiment_name>
  python3 tools/tcg_sim/compare_experiments.py tools/tcg_sim/out/<exp> --json out.json
"""

import glob
import gzip
import json
import math
import os
import subprocess
import sys

GUILDS = [
    "bards_college", "gourmet_guild", "imperial_legion",
    "mages_guild", "shadow_legion", "trashfighters",
]
COORDINATOR = os.path.join(os.path.dirname(__file__), "tcg_sweep.py")


def guild_of(deck_file: str) -> str:
    for g in GUILDS:
        if deck_file.startswith(g):
            return g
    return deck_file.split("_")[0]


def load_run(run_dir: str) -> dict:
    """{(player_file, opponent_file): pair_row} plus deck_files; merged across shards."""
    manifest = None
    manifest_path = os.path.join(run_dir, "manifest.json")
    if os.path.isfile(manifest_path):
        checked = subprocess.run(
            [sys.executable, COORDINATOR, "verify", run_dir],
            text=True, capture_output=True,
        )
        if checked.returncode:
            raise SystemExit(
                f"experiment artifact verification failed for {run_dir}: "
                f"{checked.stderr.strip() or checked.stdout.strip()}"
            )
        with open(manifest_path, encoding="utf-8") as handle:
            manifest = json.load(handle)
    cells: dict = {}
    deck_files: list = []
    paths = sorted(glob.glob(os.path.join(run_dir, "results", "shard-*.json.gz")))
    if not paths:
        paths = sorted(glob.glob(os.path.join(run_dir, "results_*.json")))
    for path in paths:
        opener = gzip.open if path.endswith(".gz") else open
        with opener(path, "rt", encoding="utf-8") as f:
            data = json.load(f)
        current_decks = data["meta"]["deck_files"]
        if deck_files and current_decks != deck_files:
            raise SystemExit(f"experiment shards disagree on deck order in {run_dir}")
        deck_files = current_decks
        for row in data["pairs"]:
            key = (deck_files[row["player_index"]], deck_files[row["opponent_index"]])
            if key in cells:
                raise SystemExit(f"duplicate experiment cell {key} in {run_dir}")
            cells[key] = row
    if not cells:
        raise SystemExit(f"no experiment result cells found in {run_dir}")
    return {"cells": cells, "deck_files": deck_files, "manifest": manifest}


def deck_rates(cells: dict, deck_files: list, restrict_to: set | None = None) -> dict:
    """Seat-combined wins/decided per deck over the given cells."""
    out = {d: [0, 0] for d in deck_files}  # wins, decided
    for (pf, of), row in cells.items():
        if restrict_to is not None and (pf, of) not in restrict_to:
            continue
        decided = row["player_wins"] + row["opponent_wins"]
        if pf == of:
            continue  # mirrors say nothing about deck strength
        out[pf][0] += row["player_wins"]
        out[pf][1] += decided
        out[of][0] += row["opponent_wins"]
        out[of][1] += decided
    return out


def wilson(wins: int, n: int) -> tuple:
    if n == 0:
        return (0.0, 1.0)
    z = 1.959964
    p = wins / n
    den = 1 + z * z / n
    c = (p + z * z / (2 * n)) / den
    m = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den
    return (max(0.0, c - m), min(1.0, c + m))


def two_prop_z(w1: int, n1: int, w2: int, n2: int) -> float:
    if n1 == 0 or n2 == 0:
        return 0.0
    p1, p2 = w1 / n1, w2 / n2
    p = (w1 + w2) / (n1 + n2)
    se = math.sqrt(p * (1 - p) * (1 / n1 + 1 / n2))
    return (p2 - p1) / se if se > 0 else 0.0


def headline(rates: dict) -> dict:
    pts = {d: w / n for d, (w, n) in rates.items() if n > 0}
    if not pts:
        return {}
    vals = sorted(pts.values())
    mean = sum(vals) / len(vals)
    sd = math.sqrt(sum((v - mean) ** 2 for v in vals) / len(vals))
    in_band = sum(1 for v in vals if 0.45 <= v <= 0.55)
    return {
        "spread": vals[-1] - vals[0],
        "sd": sd,
        "in_band_45_55": f"{in_band}/{len(vals)}",
        "min_deck": min(pts, key=pts.get),
        "max_deck": max(pts, key=pts.get),
    }


def report_variant(name: str, base: dict, var: dict) -> dict:
    if base.get("manifest") and var.get("manifest"):
        ignored = {"filter_decks"}
        base_sim = {key: value for key, value in base["manifest"]["simulation"].items()
                    if key not in ignored}
        variant_sim = {key: value for key, value in var["manifest"]["simulation"].items()
                       if key not in ignored}
        if base_sim != variant_sim:
            raise SystemExit(f"variant {name} does not share the baseline simulation settings")
    bcells, vcells = base["cells"], var["cells"]
    shared = set(bcells) & set(vcells)
    moved = [k for k in shared if
             (bcells[k]["player_wins"], bcells[k]["opponent_wins"], bcells[k]["timeouts"])
             != (vcells[k]["player_wins"], vcells[k]["opponent_wins"], vcells[k]["timeouts"])]

    print(f"\n=== variant: {name} ===")
    print(f"cells compared: {len(shared)}   moved: {len(moved)} "
          f"({100.0 * len(moved) / max(1, len(shared)):.0f}%) — unmoved cells are bit-identical")

    brates = deck_rates(bcells, base["deck_files"], shared)
    vrates = deck_rates(vcells, var["deck_files"], shared)

    rows = []
    for d in base["deck_files"]:
        bw, bn = brates[d]
        vw, vn = vrates[d]
        if bn == 0 or vn == 0:
            continue
        delta = vw / vn - bw / bn
        rows.append((d, bw / bn, vw / vn, delta, two_prop_z(bw, bn, vw, vn)))
    rows.sort(key=lambda r: -abs(r[3]))

    print(f"{'deck':34} {'base':>6} {'var':>6} {'delta':>7} {'z':>6}")
    for d, b, v, delta, z in rows:
        flag = " *" if abs(z) >= 1.96 else ""
        print(f"{d:34} {b:6.3f} {v:6.3f} {delta:+7.3f} {z:+6.2f}{flag}")

    gb = {}
    for d, b, v, delta, z in rows:
        gb.setdefault(guild_of(d), []).append(delta)
    print("guild deltas: " + "  ".join(
        f"{g}:{sum(ds)/len(ds):+.3f}" for g, ds in sorted(gb.items())))

    hb, hv = headline(brates), headline(vrates)
    if hb and hv:
        print(f"spread {hb['spread']:.3f} -> {hv['spread']:.3f}   "
              f"sd {hb['sd']:.3f} -> {hv['sd']:.3f}   "
              f"in-band {hb['in_band_45_55']} -> {hv['in_band_45_55']}")

    swings = sorted(
        ((k, vcells[k]["player_win_rate"] - bcells[k]["player_win_rate"]) for k in moved),
        key=lambda kv: -abs(kv[1]))
    if swings:
        print("largest cell swings:")
        for (pf, of), s in swings[:6]:
            print(f"  {pf} vs {of}: {s:+.3f}")

    return {
        "variant": name,
        "cells_compared": len(shared),
        "cells_moved": len(moved),
        "deck_deltas": [
            {"deck": d, "base": b, "variant": v, "delta": delta, "z": z}
            for d, b, v, delta, z in rows
        ],
        "headline_base": hb,
        "headline_variant": hv,
    }


def main() -> None:
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    exp_dir = sys.argv[1]
    json_out = None
    if "--json" in sys.argv:
        json_out = sys.argv[sys.argv.index("--json") + 1]

    baseline_dir = os.path.join(exp_dir, "baseline")
    if not os.path.isdir(baseline_dir):
        print(f"no baseline/ under {exp_dir}", file=sys.stderr)
        sys.exit(1)
    base = load_run(baseline_dir)
    print(f"baseline: {len(base['cells'])} cells, {len(base['deck_files'])} decks")
    hb = headline(deck_rates(base["cells"], base["deck_files"]))
    if hb:
        print(f"baseline headline: spread {hb['spread']:.3f}  sd {hb['sd']:.3f}  "
              f"in-band {hb['in_band_45_55']}  min {hb['min_deck']}  max {hb['max_deck']}")

    results = []
    for vdir in sorted(os.listdir(exp_dir)):
        full = os.path.join(exp_dir, vdir)
        if vdir in ("baseline",) or not os.path.isdir(full):
            continue
        has_results = (glob.glob(os.path.join(full, "results", "shard-*.json.gz"))
                       or glob.glob(os.path.join(full, "results_*.json")))
        if not has_results:
            continue
        results.append(report_variant(vdir, base, load_run(full)))

    if json_out:
        with open(json_out, "w", encoding="utf-8") as f:
            json.dump(results, f, indent=2)
        print(f"\nwrote {json_out}")


if __name__ == "__main__":
    main()
