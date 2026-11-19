#!/usr/bin/env python3
"""Advance the shared build version and every owned platform release field.

With no VERSION, increment the final numeric component and preserve the suffix:
    python3 tools/increment_build.py
    0.6.11-Alpha -> 0.6.12-Alpha

Pass an explicit VERSION to select a different release:
    python3 tools/increment_build.py 0.7.0-Beta
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import re
import sys
import subprocess


ROOT = Path(__file__).resolve().parents[1]
VERSION_RE = re.compile(r"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z][0-9A-Za-z.-]*)?$")
CONSTANT_RE = re.compile(r'^(const BUILD_VERSION: String = ")([^"]+)(")$', re.M)


def replace_exact(text: str, pattern: re.Pattern[str], replacement, label: str, expected: int) -> str:
    updated, count = pattern.subn(replacement, text)
    if count != expected:
        raise ValueError(f"Expected {expected} {label} field(s), found {count}")
    return updated


def current_version(root: Path) -> str:
    text = (root / "autoloads/constants/constants.gd").read_text()
    match = CONSTANT_RE.search(text)
    if match is None or VERSION_RE.fullmatch(match[2]) is None:
        raise ValueError("Constants.BUILD_VERSION is missing or is not a supported release version")
    return match[2]


def next_version(version: str) -> str:
    match = VERSION_RE.fullmatch(version)
    if match is None:
        raise ValueError(f"Unsupported release version: {version!r}")
    return f"{match[1]}.{match[2]}.{int(match[3]) + 1}{match[4] or ''}"


def updated_files(root: Path, target: str) -> tuple[str, int, dict[Path, str]]:
    old = current_version(root)
    if VERSION_RE.fullmatch(target) is None:
        raise ValueError(f"VERSION must use X.Y.Z with an optional suffix: {target!r}")
    if target == old:
        raise ValueError(f"Build is already {target}")

    old_numeric = old.split("-", 1)[0]
    new_numeric = target.split("-", 1)[0]
    files: dict[Path, str] = {}

    constants = root / "autoloads/constants/constants.gd"
    files[constants] = replace_exact(
        constants.read_text(), CONSTANT_RE, rf"\g<1>{target}\g<3>", "BUILD_VERSION", 1
    )

    manifest = root / "mods/iconic_elements/mod.json"
    manifest_text = manifest.read_text()
    files[manifest] = replace_exact(
        manifest_text,
        re.compile(r'^(\s*"version"\s*:\s*")' + re.escape(old) + r'(",?\s*)$', re.M),
        rf"\g<1>{target}\g<2>",
        "Iconic Elements manifest version",
        1,
    )
    # Parse the result as well as preserving the repository's existing formatting.
    json.loads(files[manifest])

    presets = root / "export_presets.cfg"
    preset_text = presets.read_text()
    export_path_count = len(re.findall(r'^export_path="[^"]*' + re.escape(old) + r'[^"]*"$', preset_text, re.M))
    if export_path_count == 0:
        raise ValueError(f"No export paths contain current build {old}")
    preset_text = re.sub(
        r'^(export_path="[^"]*)' + re.escape(old) + r'([^"]*"$)', rf"\g<1>{target}\g<2>", preset_text, flags=re.M
    )
    preset_text = replace_exact(
        preset_text,
        re.compile(r'^(application/(?:file|product)_version=")' + re.escape(old_numeric) + r'\.0("$)', re.M),
        rf"\g<1>{new_numeric}.0\g<2>",
        "Windows file/product version",
        10,
    )
    preset_text = replace_exact(
        preset_text,
        re.compile(r'^(application/(?:short_version|version)=")[0-9]+(?:\.[0-9]+){2}("$)', re.M),
        rf"\g<1>{new_numeric}\g<2>",
        "macOS version",
        2,
    )
    preset_text = replace_exact(
        preset_text,
        re.compile(r'^(version/name=")' + re.escape(old) + r'("$)', re.M),
        rf"\g<1>{target}\g<2>",
        "Android version name",
        4,
    )
    android_codes = [int(value) for value in re.findall(r'^version/code=([0-9]+)$', preset_text, re.M)]
    if len(android_codes) != 4:
        raise ValueError(f"Expected four Android version codes, found {android_codes}")
    # A unified build and its legacy packages can start at different counters.
    android_code = max(android_codes) + 1
    preset_text, code_count = re.subn(
        r'^version/code=[0-9]+$', f"version/code={android_code}", preset_text, flags=re.M
    )
    if code_count != 4:
        raise ValueError(f"Expected four Android version codes, found {code_count}")
    if old in preset_text:
        raise ValueError(f"An owned export field still contains {old}")
    files[presets] = preset_text

    changelog = root / "CHANGELOG.md"
    changelog_text = changelog.read_text()
    marker = "## Unreleased\n"
    if marker not in changelog_text:
        raise ValueError("CHANGELOG.md has no Unreleased section")
    if re.search(r'^## ' + re.escape(target) + r'(?:\s|$)', changelog_text, re.M) is None:
        changelog_text = changelog_text.replace(marker, marker + f"\n## {target}\n", 1)
    files[changelog] = changelog_text

    return old, android_code, files


def validate(root: Path, version: str, android_code: int) -> None:
    if current_version(root) != version:
        raise ValueError("BUILD_VERSION did not update")
    manifest_version = json.loads((root / "mods/iconic_elements/mod.json").read_text())["version"]
    if manifest_version != version:
        raise ValueError("Iconic Elements manifest does not match BUILD_VERSION")
    presets = (root / "export_presets.cfg").read_text()
    if len(re.findall(r'^version/name="' + re.escape(version) + r'"$', presets, re.M)) != 4:
        raise ValueError("Android version names are not synchronized")
    if re.findall(r'^version/code=([0-9]+)$', presets, re.M) != [str(android_code)] * 4:
        raise ValueError("Android version codes are not synchronized")


def native_build_commands(root: Path) -> list[list[str]]:
    builder = root / "mods/iconic_elements/native/build_native.py"
    metadata_path = builder.parent / "bin/build-info.json"
    artifacts = json.loads(metadata_path.read_text()).get("artifacts", {}) if metadata_path.exists() else {}
    if not isinstance(artifacts, dict):
        raise ValueError("Native build metadata artifacts must be an object")
    commands = []
    for name, artifact in sorted(artifacts.items()):
        target = artifact.get("target")
        profile = artifact.get("profile")
        if not isinstance(target, str) or not target or profile not in ("debug", "release"):
            raise ValueError(f"Invalid native target/profile metadata for {name}")
        command = [sys.executable, str(builder), "--target", target]
        if profile == "debug":
            command.append("--debug")
        if command not in commands:
            commands.append(command)
    return commands or [[sys.executable, str(builder)]]


def rebuild_native(root: Path, commands: list[list[str]]) -> None:
    for command in commands:
        print("Rebuilding native engine: " + " ".join(command), flush=True)
        subprocess.run(command, check=True, cwd=root)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("version", nargs="?", help="explicit X.Y.Z[-suffix] release; default increments Z")
    parser.add_argument("--dry-run", action="store_true", help="validate and report changes without writing")
    parser.add_argument("--sync-native", action="store_true", help="rebuild installed native targets for the current version without bumping it")
    args = parser.parse_args()
    if args.sync_native and args.version:
        parser.error("--sync-native cannot be combined with a new version")
    try:
        commands = native_build_commands(ROOT)
        if args.sync_native:
            if args.dry_run:
                for command in commands:
                    print("Would rebuild: " + " ".join(command))
            else:
                rebuild_native(ROOT, commands)
            return 0
        old = current_version(ROOT)
        target = args.version or next_version(old)
        old, android_code, files = updated_files(ROOT, target)
        if not args.dry_run:
            for path, text in files.items():
                path.write_text(text)
            validate(ROOT, target, android_code)
        print(f"Build version: {old} -> {target}")
        print(f"Android version code: {android_code}")
        for path in files:
            print(path.relative_to(ROOT))
        if args.dry_run:
            for command in commands:
                print("Would rebuild: " + " ".join(command))
        else:
            rebuild_native(ROOT, commands)
        return 0
    except (OSError, ValueError, json.JSONDecodeError, subprocess.CalledProcessError) as error:
        print(f"increment_build: {error}. After fixing the toolchain, retry with --sync-native.", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
