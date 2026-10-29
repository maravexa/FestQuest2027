#!/usr/bin/env python3
"""Run the Original rules, observer-neutral replays, and isolated Godot contracts."""
from __future__ import annotations

import argparse
import json
import os
import re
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
    "mod_presentation_api", "iconic_elements_av",
]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--native-only", action="store_true", help="Skip Godot UI/profile contracts")
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN") or "godot",
                        help="Godot executable; defaults to GODOT_BIN, then godot on PATH")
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
        ("private-audio-boundary", [sys.executable, str(ROOT / "tools/check_private_elements_audio.py")]),
        ("native", [sys.executable, str(NATIVE / "build_native.py"), "--test"]),
        ("replays", ["cargo", "run", "--release", "--locked", "--manifest-path",
                     str(NATIVE / "Cargo.toml"), "--example", "validate_decks", "--",
                     str(output / "deck-replays.json")]),
    ]
    if not args.native_only:
        probe = output / "profile-probe"
        probe.mkdir()
        (probe / "project.godot").write_text('config_version=5\n[application]\nconfig/name="ElementsIsolationProbe"\n')
        (probe / "probe.gd").write_text(
            'extends SceneTree\nfunc _initialize():\n'
            '    var expected = OS.get_environment("TCG_CONTRACT_USER_ROOT")\n'
            '    var actual = OS.get_user_data_dir()\n'
            '    if expected.is_empty() or not actual.begins_with(expected + "/"):\n'
            '        push_error("Godot launcher did not preserve disposable user-data isolation: " + actual)\n'
            '        quit(2)\n        return\n'
            '    print("ELEMENTS PROFILE ISOLATION PASS")\n    quit(0)\n')
        stages.insert(0, ("profile", [args.godot, "--headless", "--path", str(probe),
                                     "--script", str(probe / "probe.gd")]))
        snapshot = output / "contract-project"
        stages.extend([
            ("extension", [sys.executable, str(NATIVE / "run_godot_smoke.py"), "--godot", args.godot]),
            ("prepare", [sys.executable, str(ROOT / "tools/ci/prepare_contract_project.py"),
                         "--source", str(ROOT), "--output", str(snapshot), "--native-linux"]),
            ("import", [args.godot, "--headless", "--editor", "--path", str(snapshot), "--quit"]),
            ("contracts", [sys.executable, str(snapshot / "tools/run_tcg_contract_checks.py"),
                           "--godot", args.godot, "--output", str(output / "contracts"),
                           "--checks", *CHECKS]),
        ])
    report = {"pass": False, "scope": "native" if args.native_only else "native-and-godot", "stages": []}
    print(f"Evidence: {output}", flush=True)
    for name, command in stages:
        started = time.monotonic()
        timed_out = False
        stage_env = build_env.copy()
        if name in ("profile", "import"):
            for key, folder in (("XDG_DATA_HOME", "data"), ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache")):
                directory = output / f"{name}-profile" / folder
                directory.mkdir(parents=True, exist_ok=True)
                stage_env[key] = str(directory)
            stage_env["TCG_CONTRACT_USER_ROOT"] = str(output / f"{name}-profile" / "data")
        with (output / f"{name}.log").open("w") as stream:
            try:
                result = subprocess.run(command, cwd=ROOT, stdout=stream,
                                        stderr=subprocess.STDOUT, timeout=min(args.timeout, 60 if name == "profile" else 300) if name in ("profile", "import") else args.timeout, check=False,
                                        env=stage_env)
                returncode = result.returncode
            except subprocess.TimeoutExpired:
                returncode = None
                timed_out = True
        import_errors = name == "import" and re.search(
            r"SCRIPT ERROR:|(?:^|\s)ERROR:|^\s*FAIL(?:\s|$)|^RESULT: FAIL",
            (output / f"{name}.log").read_text(errors="replace"), re.M) is not None
        profile_errors = name == "profile" and (
            "ELEMENTS PROFILE ISOLATION PASS" not in (output / "profile.log").read_text(errors="replace")
            or re.search(r"SCRIPT ERROR:|(?:^|\s)ERROR:", (output / "profile.log").read_text(errors="replace"), re.M) is not None)
        passed = returncode == 0 and not timed_out and not import_errors and not profile_errors
        report["stages"].append({"name": name, "command": command, "pass": passed,
                                 "returncode": returncode, "timed_out": timed_out, "import_errors": import_errors, "profile_errors": profile_errors,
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
