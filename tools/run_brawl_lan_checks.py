#!/usr/bin/env python3
"""Run Icon Brawl's actual ENet path between local source processes."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile
import time


def run_pair(godot, root, workspace, disconnect):
    peers = {}
    logs = {}
    try:
        for side in ("host", "guest"):
            profile = workspace / side
            environment = os.environ.copy()
            for kind in ("data", "config", "cache"):
                directory = profile / kind
                directory.mkdir(parents=True)
                environment[f"XDG_{kind.upper()}_HOME"] = str(directory)
            environment["TCG_CONTRACT_USER_ROOT"] = str(profile / "data")
            log_path = workspace / f"{side}.log"
            logs[side] = log_path
            command = [godot, "--headless", "--path", str(root), "res://tools/verify_brawl_lan_peer.tscn",
                       "--", "--no-mods", f"--{side}"]
            if disconnect:
                command.append("--disconnect")
            with log_path.open("w") as output:
                peers[side] = subprocess.Popen(command, env=environment, stdout=output, stderr=subprocess.STDOUT)
            if side == "host":
                expires = time.monotonic() + 30
                while "HOST LISTENING" not in log_path.read_text():
                    if peers[side].poll() is not None or time.monotonic() >= expires:
                        raise RuntimeError("Host failed to bind")
                    time.sleep(0.1)
        passed = True
        for side, process in peers.items():
            code = process.wait(timeout=40)
            log = logs[side].read_text()
            passed &= code == 0 and f"BRAWL LAN {side.upper()}: 0 failures" in log and "SCRIPT ERROR:" not in log
            print(f"{side}: exit {code} · {logs[side]}")
        return passed
    finally:
        for process in peers.values():
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=5)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    evidence = Path(tempfile.mkdtemp(prefix="ib-lan-"))
    results = []
    for mode in ("round", "disconnect"):
        try:
            results.append(run_pair(args.godot, root, evidence / mode, mode == "disconnect"))
        except (RuntimeError, subprocess.TimeoutExpired) as error:
            print(f"{mode}: {error} · {evidence / mode}")
            results.append(False)
    return 0 if all(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
