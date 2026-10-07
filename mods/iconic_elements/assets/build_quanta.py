#!/usr/bin/env python3
"""Verify the supplied CC0 Mark symbols and the retained Chroma orb."""
from pathlib import Path
import argparse
import hashlib
import json

ASSETS = Path(__file__).resolve().parent
MARKS = ASSETS / "marks"
SOURCES = ASSETS / "import" / "marks"
MANIFEST = MARKS / "manifest.json"
CHROMA = ASSETS / "original_quanta" / "e0.png"
CHROMA_SHA256 = "42a00d2bfaab0ebd852fbce5822feed1423ae020f6b97e21eee3d03b17c23810"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Retained compatibility flag")
    parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    assert list(manifest["elements"]) == [str(i) for i in range(1, 13)]
    for record in manifest["elements"].values():
        source = SOURCES / record["source"]
        output = MARKS / record["file"]
        assert source.is_file(), f"Missing supplied Mark source: {source}"
        assert output.is_file(), f"Missing runtime Mark art: {output}"
        assert hashlib.sha256(source.read_bytes()).hexdigest() == record["source_sha256"], f"Mark source hash mismatch: {source}"
        assert hashlib.sha256(output.read_bytes()).hexdigest() == record["sha256"], f"Runtime Mark hash mismatch: {output}"
    assert hashlib.sha256(CHROMA.read_bytes()).hexdigest() == CHROMA_SHA256, "Chroma hash mismatch"
    print("Quanta symbols: PASS (12 supplied CC0 Marks + Chroma)")


if __name__ == "__main__":
    main()
