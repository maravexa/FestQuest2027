#!/usr/bin/env python3
"""Select bounded contract jobs from changed repository paths."""

from __future__ import annotations

import argparse
import json
from pathlib import Path, PurePosixPath
import subprocess


JOBS = ("tcg", "td", "elements", "mini_games")
ALL_JOBS_PATHS = {
    ".godot-version",
    "project.godot",
    "tools/run_tcg_contract_checks.py",
    "tools/prepare_tcg_release_source.py",
    "tools/ci/bootstrap_godot.py",
    "tools/ci/select_contract_jobs.py",
    ".github/workflows/shared-contracts.yml",
}
def select(paths: list[str], *, force_all: bool = False) -> dict[str, bool]:
    selected = {job: force_all for job in JOBS}
    for raw_path in paths:
        path = PurePosixPath(raw_path.strip()).as_posix()
        if path.startswith("./"):
            path = path[2:]
        if not path or path == ".":
            continue
        if path in ALL_JOBS_PATHS or path.startswith(("shared/", "autoloads/", "core/", "tools/ci/")):
            selected = {job: True for job in JOBS}
            continue
        if path.startswith("tools/verify_"):
            selected = {job: True for job in JOBS}
            continue
        if path == "tools/run_td_contract_checks.py" or path.startswith("icons_td/"):
            selected["td"] = True
        if path.startswith(("icons_tcg/", "icons_mini/", "plugin_api/templates/mods/")):
            # TCG controllers, profile/navigation surfaces, and battle presenters are
            # reused by TD and alternate-rules hosts. Stay conservative until those
            # dependencies have a machine-readable owner map.
            selected = {job: True for job in JOBS}
        if path.startswith(("empire_icon/", "icon_arena/", "icon_brawl/", "addons/", "plugin_api/")):
            selected["mini_games"] = True
        if path.startswith(("mods/iconic_elements/", "mods/iconic_elements_s25/")):
            selected["elements"] = True
    return selected


def changed_paths(base: str, head: str) -> list[str]:
    result = subprocess.run(
        ["git", "diff", "--name-only", "--diff-filter=ACMRD", base, head, "--"],
        check=True, capture_output=True, text=True,
    )
    return result.stdout.splitlines()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", help="Base Git revision")
    parser.add_argument("--head", default="HEAD", help="Head Git revision")
    parser.add_argument("--paths-file", type=Path, help="Read changed paths instead of invoking Git")
    parser.add_argument("--all", action="store_true", help="Select every job")
    parser.add_argument("--github-output", type=Path, help="Append boolean outputs for GitHub Actions")
    args = parser.parse_args()
    if args.paths_file and args.base:
        parser.error("use either --paths-file or --base")
    if not args.paths_file and not args.base and not args.all:
        parser.error("--base, --paths-file, or --all is required")
    paths = args.paths_file.read_text().splitlines() if args.paths_file else (
        changed_paths(args.base, args.head) if args.base else []
    )
    result = select(paths, force_all=args.all)
    payload = {"paths": paths, "jobs": result}
    print(json.dumps(payload, indent=2))
    if args.github_output:
        with args.github_output.open("a") as stream:
            for job in JOBS:
                stream.write(f"{job}={'true' if result[job] else 'false'}\n")
            stream.write(f"any={'true' if any(result.values()) else 'false'}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
