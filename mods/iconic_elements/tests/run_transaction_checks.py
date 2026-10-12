#!/usr/bin/env python3
"""Exercise every profile transaction replacement boundary across real processes."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", default="godot")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[3]
    evidence = Path(tempfile.mkdtemp(prefix="festquest-transactions-"))
    print(f"Evidence: {evidence}", flush=True)
    for operation, targets in (("purchase", 2), ("sale", 2), ("reward", 4), ("spin", 3), ("entry", 1)):
        for cut in range(targets + 1):
            case = evidence / f"{operation}-{cut}"
            case.mkdir()
            env = dict(os.environ)
            for variable, folder in (("XDG_DATA_HOME", "data"), ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache")):
                env[variable] = str(case / folder)
            env["TCG_CONTRACT_USER_ROOT"] = str(case / "data")
            for phase in ("prepare", "recover"):
                command = [args.godot, "--headless", "--path", str(root), "res://mods/iconic_elements/tests/verify_transactions.tscn", "--", f"--transaction-phase={phase}", f"--transaction-operation={operation}", f"--transaction-cut={cut}"]
                result = subprocess.run(command, env=env, capture_output=True, text=True, timeout=120)
                output = result.stdout + result.stderr
                (case / f"{phase}.log").write_text(output)
                marker = f"PROFILE TRANSACTIONS {phase.upper()}: PASS"
                if result.returncode or marker not in output or re.search(r"(?:SCRIPT ERROR|ERROR:)", output):
                    raise SystemExit(f"FAIL {operation}/{cut}/{phase}: see {case / (phase + '.log')}")
            print(f"PASS {operation} interruption after {cut}/{targets} replacements", flush=True)
    print("PROFILE TRANSACTION RESTARTS: PASS (17 crash boundaries)")


if __name__ == "__main__":
    main()
