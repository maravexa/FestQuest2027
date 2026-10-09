#!/usr/bin/env python3
"""Verify the twelve supplied CC0 Mark symbols."""
from pathlib import Path
import argparse
import hashlib
import json

ASSETS = Path(__file__).resolve().parent
MARKS = ASSETS / "marks"
SOURCES = ASSETS / "import" / "marks"
MANIFEST = MARKS / "manifest.json"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Retained compatibility flag")
    parser.add_argument("--runtime-only", action="store_true", help="Verify bundled PNGs without requiring the original authoring WebPs")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    assert list(manifest["elements"]) == [str(i) for i in range(1, 13)]
    for record in manifest["elements"].values():
        source = SOURCES / record["source"]
        output = MARKS / record["file"]
        assert output.is_file(), f"Missing runtime Mark art: {output}"
        if not args.runtime_only:
            assert source.is_file(), f"Missing supplied Mark source: {source}"
            assert hashlib.sha256(source.read_bytes()).hexdigest() == record["source_sha256"], f"Mark source hash mismatch: {source}"
        assert hashlib.sha256(output.read_bytes()).hexdigest() == record["sha256"], f"Runtime Mark hash mismatch: {output}"
    print("Quanta symbols: PASS (12 supplied CC0 Marks; " + ("runtime PNGs" if args.runtime_only else "sources and runtime PNGs") + ")")


if __name__ == "__main__":
    main()
