#!/usr/bin/env python3
"""Run real IconicElements ENet peers in separate processes and disposable XDG profiles."""
from __future__ import annotations
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[3]
SCENE = "res://mods/iconic_elements/tests/s25_network_peer.tscn"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--case", choices=["duel", "disconnect", "host_disconnect", "mismatch", "wrong_version", "reverse_mismatch", "spectator", "forbidden_payload", "forbidden_snapshot", "presentation", "ui_flow"], action="append")
    args = parser.parse_args()
    output = Path(tempfile.mkdtemp(prefix="iconic-elements-network-"))
    print(f"Evidence: {output}", flush=True)
    results = []
    for scenario in args.case or ["duel", "disconnect", "host_disconnect", "mismatch", "wrong_version", "reverse_mismatch", "spectator", "forbidden_payload", "forbidden_snapshot", "presentation", "ui_flow"]:
        processes = []
        handles = []
        case_result = {"case": scenario, "peers": []}
        try:
            for role in (["host", "client", "spectator"] if scenario == "spectator" else ["host", "client"]):
                if role == "spectator":
                    # Join after the seated guest has started, exercising the live-join path.
                    deadline = time.monotonic() + 15
                    client_log = output / scenario / "client" / "output.log"
                    while time.monotonic() < deadline:
                        if "ICONIC_ELEMENTS_SPECTATOR_HISTORY_READY" in client_log.read_text():
                            break
                        time.sleep(0.03)
                    else:
                        raise RuntimeError("seated peers did not prepare spectator history")
                directory = output / scenario / role
                directory.mkdir(parents=True)
                env = os.environ.copy()
                for variable, child in [("XDG_DATA_HOME", "data"), ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache")]:
                    env[variable] = str(directory / child)
                env["TCG_CONTRACT_USER_ROOT"] = str(directory / "data")
                scene = "res://mods/iconic_elements/tests/s25_network_ui_peer.tscn" if scenario == "ui_flow" else SCENE
                command = [args.godot, "--headless", "--path", str(ROOT), scene, "--", "--no-mods", f"--ie-role={role}", f"--ie-case={scenario}"]
                handle = (directory / "output.log").open("w")
                handles.append(handle)
                process = subprocess.Popen(command, cwd=ROOT, env=env, stdout=handle, stderr=subprocess.STDOUT)
                processes.append((role, process, directory))
                (directory / "command.json").write_text(json.dumps(command, indent=2) + "\n")
                if role == "host":
                    deadline = time.monotonic() + 20
                    while time.monotonic() < deadline:
                        if "ICONIC_ELEMENTS_HOST_READY" in (directory / "output.log").read_text():
                            break
                        if process.poll() is not None:
                            raise RuntimeError("host exited before becoming ready")
                        time.sleep(0.03)
                    else:
                        raise RuntimeError("host startup timed out")
            for role, process, directory in processes:
                code = process.wait(timeout=90 if scenario == "ui_flow" else 30)
                log = (directory / "output.log").read_text()
                passed = code == 0 and f"ICONIC_ELEMENTS_NETWORK {scenario} {role}: PASS" in log and not any(s in log for s in ["SCRIPT ERROR:", "ERROR:", "FAIL:"])
                case_result["peers"].append({"role": role, "exit": code, "passed": passed})
        except (RuntimeError, subprocess.TimeoutExpired) as error:
            case_result["error"] = str(error)
        finally:
            for _, process, _ in processes:
                if process.poll() is None:
                    process.kill()
                    process.wait()
            for handle in handles:
                handle.close()
        case_result["passed"] = not case_result.get("error") and len(case_result["peers"]) == (3 if scenario == "spectator" else 2) and all(peer["passed"] for peer in case_result["peers"])
        results.append(case_result)
        print(f"{'PASS' if case_result['passed'] else 'FAIL'} {scenario}", flush=True)
    (output / "results.json").write_text(json.dumps(results, indent=2) + "\n")
    return 0 if all(result["passed"] for result in results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
