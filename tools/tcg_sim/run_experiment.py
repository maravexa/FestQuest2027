#!/usr/bin/env python3
"""run_experiment.py — run a baseline plus N hypothesis variants through the balance sim
in one session, and report exactly what each variant moved.

Each variant is a set of GUARDED source patches (exact find/replace with an expected match
count) applied to the working tree, swept, and then ALWAYS restored — the tree is left
byte-identical to how it started, success or failure. Because every variant runs at the same
--seed and the simulator derives every pair's matches from (seed, full-grid pair index), a
variant's unmoved cells are bit-identical to the baseline's: every cell that differs was moved
by the patch, full stop. That is the attribution instrument (docs/0.5_BALANCE_AUDIT.md §3.2)
automated.

Spec file (JSON):
{
  "name": "r1_levers",            # out/<name>/ holds all results
  "seed": 20250,
  "games": 400,
  "shards": 16,
  "workers": 16,
  "telemetry_profile": "outcomes", # fastest profile; use balance/audit/events when needed
  "decks": "res://shared/data/decks/exotic/",
  "run_baseline": true,           # false to reuse an existing out/<name>/baseline/
  "variants": [
    {
      "name": "burn_075",
      "patches": [
        {"file": "autoloads/constants/tcg_constants.gd",
         "find": "const BURN_TICK_DAMAGE: float = 0.5",
         "replace": "const BURN_TICK_DAMAGE: float = 0.75",
         "expect_count": 1}
      ],
      "filter_decks": []          # optional: deck file basenames — only pairs touching
    }                             # them are played (cheap targeted variants; the report
  ]                              # then compares only those cells against the baseline)
}

Usage:
  python3 tools/tcg_sim/run_experiment.py experiments/r1_levers.json
  python3 tools/tcg_sim/compare_experiments.py tools/tcg_sim/out/r1_levers   # report

Variants run sequentially (each saturates the cores with its shards); patches of different
variants never overlap in time, so hypotheses cannot contaminate each other.
"""

import json
import os
import subprocess
import sys

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_ROOT = os.path.join(REPO, "tools", "tcg_sim", "out")
COORDINATOR = os.path.join(REPO, "tools", "tcg_sim", "tcg_sweep.py")


def fail(msg: str) -> None:
    print(f"run_experiment: FATAL: {msg}", file=sys.stderr)
    sys.exit(1)


class PatchSet:
    """Applies a variant's patches with exact-count verification; restore() is unconditional."""

    def __init__(self, patches: list):
        self.patches = patches
        self.backups: dict[str, str] = {}

    def apply(self) -> None:
        for p in self.patches:
            path = os.path.join(REPO, p["file"])
            if not os.path.isfile(path):
                fail(f"patch file not found: {p['file']}")
            with open(path, encoding="utf-8") as f:
                src = f.read()
            if path not in self.backups:
                self.backups[path] = src
            count = src.count(p["find"])
            expect = p.get("expect_count", 1)
            if count != expect:
                self.restore()
                fail(
                    f"patch guard: '{p['find'][:60]}...' matched {count}x in {p['file']}, "
                    f"expected {expect}. Nothing was run; tree restored."
                )
            with open(path, "w", encoding="utf-8") as f:
                f.write(src.replace(p["find"], p["replace"]))

    def restore(self) -> None:
        for path, content in self.backups.items():
            with open(path, "w", encoding="utf-8") as f:
                f.write(content)
        self.backups.clear()


def expected_simulation(spec: dict, filter_decks: list) -> dict:
    decks = ",".join(part if part.endswith("/") else part + "/"
                     for part in spec.get("decks", "res://shared/data/decks/exotic/").split(",")
                     if part)
    return {
        "decks": decks,
        "games": int(spec.get("games", 400)),
        "seed": int(spec.get("seed", 20250)),
        "tier": int(spec.get("tier", 2)),
        "tier_p1": spec.get("tier_p1"),
        "tier_p2": spec.get("tier_p2"),
        "features_p1": spec.get("features_p1", "all"),
        "features_p2": spec.get("features_p2", "all"),
        "deck_mode": spec.get("deck_mode", "standard"),
        "rules": spec.get("rules", "res://icons_tcg/data/match_rules/default.tres"),
        "filter_decks": filter_decks,
        "mirror": False,
        "selftest": False,
        "telemetry_profile": spec.get("telemetry_profile", "outcomes"),
        "progress_interval_ms": int(spec.get("progress_interval_ms", 2000)),
        "match_log": bool(spec.get("match_log", False)),
        "events_sample": int(spec.get("events_sample", 0)),
        "extra_args": [],
    }


def run_sweep(out_dir: str, spec: dict, filter_decks: list, log_prefix: str) -> None:
    shards = int(spec.get("shards", 16))
    if os.path.exists(out_dir):
        fail(f"{log_prefix}: {out_dir} already exists; sweep plans are immutable")
    run_id = f"{spec['name']}.{log_prefix}"
    plan = [
        sys.executable, COORDINATOR, "plan", out_dir,
        "--run-id", run_id,
        "--tasks", str(shards),
        "--decks", spec.get("decks", "res://shared/data/decks/exotic/"),
        "--games", str(spec.get("games", 400)),
        "--seed", str(spec.get("seed", 20250)),
        "--tier", str(spec.get("tier", 2)),
        "--deck-mode", spec.get("deck_mode", "standard"),
        "--rules", spec.get("rules", "res://icons_tcg/data/match_rules/default.tres"),
        "--telemetry-profile", spec.get("telemetry_profile", "outcomes"),
        "--progress-interval-ms", str(spec.get("progress_interval_ms", 2000)),
    ]
    for key in ("tier_p1", "tier_p2", "features_p1", "features_p2"):
        if key in spec:
            plan.extend(["--" + key.replace("_", "-"), str(spec[key])])
    if filter_decks:
        plan.extend(["--filter-decks", ",".join(filter_decks)])
    if spec.get("match_log", False):
        plan.append("--match-log")
    if int(spec.get("events_sample", 0)) > 0:
        plan.extend(["--events-sample", str(spec["events_sample"])])
    try:
        subprocess.run(plan, cwd=REPO, check=True)
        run = [sys.executable, COORDINATOR, "run", out_dir,
               "--workers", str(spec.get("workers", shards)),
               "--retries", str(spec.get("retries", 1))]
        subprocess.run(run, cwd=REPO, check=True)
        subprocess.run([sys.executable, COORDINATOR, "verify", out_dir],
                       cwd=REPO, check=True)
    except (OSError, subprocess.CalledProcessError) as exc:
        fail(f"{log_prefix}: coordinated sweep failed: {exc}")
    print(f"  {log_prefix}: {shards} tasks done -> {os.path.relpath(out_dir, REPO)}")


def main() -> None:
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(2)
    with open(sys.argv[1], encoding="utf-8") as f:
        spec = json.load(f)
    name = spec["name"]
    exp_dir = os.path.join(OUT_ROOT, name)
    os.makedirs(exp_dir, exist_ok=True)
    # The spec is copied next to its results so a report is always self-describing.
    with open(os.path.join(exp_dir, "experiment.json"), "w", encoding="utf-8") as f:
        json.dump(spec, f, indent=2)

    baseline_dir = os.path.join(exp_dir, "baseline")
    if spec.get("run_baseline", True):
        print(f"[{name}] baseline sweep")
        run_sweep(baseline_dir, spec, [], "baseline")
    elif not os.path.isfile(os.path.join(baseline_dir, "manifest.json")):
        fail(f"run_baseline is false but {baseline_dir} does not exist")
    else:
        try:
            subprocess.run([sys.executable, COORDINATOR, "verify", baseline_dir],
                           cwd=REPO, check=True)
        except (OSError, subprocess.CalledProcessError) as exc:
            fail(f"existing baseline did not verify: {exc}")
        with open(os.path.join(baseline_dir, "manifest.json"), encoding="utf-8") as f:
            baseline_manifest = json.load(f)
        expected = expected_simulation(spec, [])
        if baseline_manifest.get("simulation") != expected:
            fail("run_baseline is false but the existing baseline simulation does not match this spec")
        if baseline_manifest.get("task_count") != int(spec.get("shards", 16)):
            fail("run_baseline is false but the existing baseline task count does not match shards")

    dirty = subprocess.run(
        ["git", "diff", "--stat"], cwd=REPO, capture_output=True, text=True
    ).stdout
    for variant in spec.get("variants", []):
        vname = variant["name"]
        print(f"[{name}] variant '{vname}' ({len(variant.get('patches', []))} patches)")
        patch_set = PatchSet(variant.get("patches", []))
        patch_set.apply()
        try:
            run_sweep(
                os.path.join(exp_dir, vname), spec,
                variant.get("filter_decks", []), vname,
            )
        finally:
            patch_set.restore()
    dirty_after = subprocess.run(
        ["git", "diff", "--stat"], cwd=REPO, capture_output=True, text=True
    ).stdout
    if dirty != dirty_after:
        fail("working tree changed across the run — restore failed, CHECK git diff before anything else")

    print(f"[{name}] all sweeps done. Report:")
    print(f"  python3 tools/tcg_sim/compare_experiments.py tools/tcg_sim/out/{name}")


if __name__ == "__main__":
    main()
