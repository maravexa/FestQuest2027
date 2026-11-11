#!/usr/bin/env python3
"""Prepare a clean-import contract snapshot without unavailable 3D source assets."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
from prepare_tcg_release_source import EXCLUDED_IMPORT_ROOTS, digest, strip_card_model  # noqa: E402
from s25_artifact_payload import copy_release_payload, source_contract  # noqa: E402


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=ROOT)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--native-linux", action="store_true",
                        help="Include the already-built Linux Elements extension")
    args = parser.parse_args()
    source = args.source.resolve()
    output = args.output.resolve()
    if output.exists() or output == source or source in output.parents:
        parser.error("output must be a new directory outside the source tree")
    names = subprocess.check_output(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"], cwd=source,
    ).decode().split("\0")
    manifest: dict[str, str] = {}
    stripped: list[str] = []
    output.mkdir(parents=True)
    for name in sorted(set(names)):
        if not name or any(name == root or name.startswith(root + "/") for root in EXCLUDED_IMPORT_ROOTS):
            continue
        path = source / name
        if not path.is_file():
            continue
        if path.is_symlink():
            raise ValueError(f"Review source symlink before staging: {name}")
        data = path.read_bytes()
        prepared = strip_card_model(data) if name.endswith(".tres") else data
        destination = output / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_bytes(prepared)
        shutil.copymode(path, destination)
        manifest[name] = digest(prepared)
        if data != prepared:
            stripped.append(name)
    if args.native_linux:
        for filename in ("iconic_elements.gdextension", "iconic_elements_native.linux.x86_64.so"):
            path = source / "mods/iconic_elements/native/bin" / filename
            if not path.is_file() or path.stat().st_size == 0:
                parser.error(f"missing built Linux Elements prerequisite: {path}")
            destination = output / "mods/iconic_elements/native/bin" / filename
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, destination)
            manifest[destination.relative_to(output).as_posix()] = digest(destination.read_bytes())
    if args.native_linux:
        manifest.update(copy_release_payload(source, output, ["linux"], required=True, expected_current=source_contract(source)))
    report = {
        "source": str(source), "output": str(output),
        "omitted_asset_roots": list(EXCLUDED_IMPORT_ROOTS),
        "stripped_card_models": stripped, "native_linux": args.native_linux,
        "sha256": manifest,
    }
    (output / "build").mkdir(exist_ok=True)
    (output / "build/.gdignore").touch()
    (output / "build/ci-preparation.json").write_text(json.dumps(report, indent=2) + "\n")
    print(f"Contract staging: {len(manifest)} files; {len(stripped)} model references stripped; {output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
