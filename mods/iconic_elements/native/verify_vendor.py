#!/usr/bin/env python3
"""Verify every pinned upstream file, reversing only the reviewed local patches in memory."""
from __future__ import annotations
import hashlib
import json
from pathlib import Path
import re

VENDOR = Path(__file__).resolve().parent.parent / "third_party/openetg"


def original_bytes(path: str, current: bytes, patches: list[str]) -> bytes:
    lines = current.decode().splitlines(keepends=True)
    for patch_name in reversed(patches):
        patch = (VENDOR / patch_name).read_text().splitlines(keepends=True)
        if patch[0].strip() != "--- a/" + path or patch[1].strip() != "+++ b/" + path:
            raise ValueError(f"Unexpected file header in {patch_name}")
        hunks = []
        for line in patch[2:]:
            if line.startswith("@@"):
                match = re.match(r"@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@", line)
                if not match:
                    raise ValueError(f"Invalid hunk in {patch_name}")
                hunks.append((int(match[2]) - 1, [], []))
            elif line.startswith((" ", "+", "-")):
                _, old, new = hunks[-1]
                if line[0] in " -":
                    old.append(line[1:])
                if line[0] in " +":
                    new.append(line[1:])
            else:
                raise ValueError(f"Unsupported patch record in {patch_name}: {line!r}")
        for offset, old, new in reversed(hunks):
            if lines[offset:offset + len(new)] != new:
                raise ValueError(f"Local patch no longer matches {path}: {patch_name}")
            lines[offset:offset + len(new)] = old
    return "".join(lines).encode()


def main() -> int:
    manifest = json.loads((VENDOR / "UPSTREAM.json").read_text())
    patches = manifest["local_patches"]
    for path, expected in manifest["files_sha256"].items():
        current = (VENDOR / path).read_bytes()
        if path in patches:
            current = original_bytes(path, current, patches[path])
        actual = hashlib.sha256(current).hexdigest()
        if actual != expected:
            raise ValueError(f"Pinned source differs unexpectedly: {path}\n{actual} != {expected}")
    print(f"UPSTREAM_SOURCE PASS: {len(manifest['files_sha256'])} pinned files, {sum(map(len, patches.values()))} reviewed patches; {manifest['revision']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
