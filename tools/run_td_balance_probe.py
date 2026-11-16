#!/usr/bin/env python3
"""Measure authored TD loadouts through the campaign with disposable profiles.

This records tactical outcomes; it does not require every roster or seed to win.
Other arguments, including --output and --timeout, go to the strict contract runner.
"""

import argparse
import sys

import run_tcg_contract_checks as runner


def main() -> int:
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--maps", help="Comma-separated built-in map numbers, 1–5")
    parser.add_argument("--seeds", help="Comma-separated integer match seeds")
    parser.add_argument("--cohorts", help="Comma-separated starter guild names, mixed_rare or prior_optimal")
    parser.add_argument("--opponents", help="Comma-separated S25 Icon IDs; omitted uses the map's ordinary faction pool")
    parser.add_argument("--policies", help="Comma-separated attack, defense, wave, tactical")
    parser.add_argument("--seasons", help="Comma-separated 25,26")
    parser.add_argument("--early-dispatch", action="store_true", help="Dispatch when the spawn queue permits overlap")
    options, remaining = parser.parse_known_args()
    arguments = ["tools/probe_td_campaign_balance.tscn", "--"]
    for name in ("maps", "seeds", "cohorts", "opponents", "policies", "seasons"):
        value = getattr(options, name)
        if value is not None:
            arguments.append(f"--{name}={value}")
    if options.early_dispatch:
        arguments.append("--early-dispatch")
    runner.CHECKS = {"balance": (arguments, r"^TD BALANCE PROBE COMPLETE ")}
    sys.argv = [sys.argv[0], *remaining]
    return runner.main()


if __name__ == "__main__":
    raise SystemExit(main())
