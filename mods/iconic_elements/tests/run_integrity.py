#!/usr/bin/env python3
"""Run the Original rules, observer-neutral replays, and isolated Godot contracts."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[3]
NATIVE = ROOT / "mods/iconic_elements/native"
CHECKS = [
    "iconic_elements_catalogue", "iconic_elements", "iconic_elements_ui",
    "iconic_elements_privacy", "iconic_elements_interactions", "iconic_elements_symbols",
    "iconic_elements_editing", "iconic_elements_rewards", "iconic_elements_collection",
    "iconic_elements_flow", "iconic_elements_onboarding", "iconic_elements_oracle",
    "mod_presentation_api",
]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--native-only", action="store_true", help="Skip Godot UI/profile contracts")
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--output", type=Path, help="New evidence directory; defaults to /tmp")
    parser.add_argument("--timeout", type=int, default=1200, help="Maximum seconds per stage")
    args = parser.parse_args()
    if args.timeout <= 0:
        parser.error("--timeout must be positive")
    if args.output:
        output = args.output.resolve()
        output.mkdir(parents=True, exist_ok=False)
    else:
        output = Path(tempfile.mkdtemp(prefix="iconic-elements-integrity-"))
    builder = runpy.run_path(str(NATIVE / "build_native.py"))
    build_env = builder["build_environment"]()
    build_env["ICONIC_ELEMENTS_RULES_REVISION"] = builder["build_version"]()
    stages = [
        ("native", [sys.executable, str(NATIVE / "build_native.py"), "--test"]),
        ("replays", ["cargo", "run", "--release", "--locked", "--manifest-path",
                     str(NATIVE / "Cargo.toml"), "--example", "validate_decks", "--",
                     str(output / "deck-replays.json")]),
    ]
    if not args.native_only:
        stages.extend([
            ("extension", [sys.executable, str(NATIVE / "run_godot_smoke.py"), "--godot", args.godot]),
            ("contracts", [sys.executable, str(ROOT / "tools/run_tcg_contract_checks.py"),
                           "--godot", args.godot, "--output", str(output / "contracts"),
                           "--checks", *CHECKS]),
        ])
    report = {"pass": False, "scope": "native" if args.native_only else "native-and-godot", "stages": []}
    print(f"Evidence: {output}", flush=True)
    for name, command in stages:
        started = time.monotonic()
        timed_out = False
        with (output / f"{name}.log").open("w") as stream:
            try:
                result = subprocess.run(command, cwd=ROOT, stdout=stream,
                                        stderr=subprocess.STDOUT, timeout=args.timeout, check=False,
                                        env=build_env)
                returncode = result.returncode
            except subprocess.TimeoutExpired:
                returncode = None
                timed_out = True
        passed = returncode == 0 and not timed_out
        report["stages"].append({"name": name, "command": command, "pass": passed,
                                 "returncode": returncode, "timed_out": timed_out,
                                 "seconds": round(time.monotonic() - started, 2)})
        (output / "results.json").write_text(json.dumps(report, indent=2) + "\n")
        print(f"{'PASS' if passed else 'FAIL'} {name}: {output / (name + '.log')}", flush=True)
        if not passed:
            return 1
    report["pass"] = True
    (output / "results.json").write_text(json.dumps(report, indent=2) + "\n")
    print("ICONIC ELEMENTS INTEGRITY: PASS", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
