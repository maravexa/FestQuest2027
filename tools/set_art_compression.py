#!/usr/bin/env python3
"""Sets the texture-import compression mode on the game's ART folders.

WHY THIS EXISTS, and why it is not a source-format change:

Godot does not ship the source image. Every PNG under assets/ is re-encoded at import time into a
.ctex (CompressedTexture2D) and it is the .ctex that lands in the .pck — so converting the sources
to .webp would shrink the git repo but change the build by nothing. What decides build size is the
importer's `compress/mode`:

    0 = Lossless   -> .ctex holds lossless WebP   (the project's original setting)
    1 = Lossy      -> .ctex holds lossy WebP at `compress/lossy_quality`

Measured on this project's own art with Godot's own encoder (tools/../scratch webp_test):

    card art  756x512     lossless 384 KB/img   q=0.90  76 KB (20%)  PSNR 41.1 dB
    concept   768x1075    lossless 514 KB/img   q=0.90 125 KB (24%)  PSNR 39.5 dB

PSNR above ~40 dB is visually indistinguishable on painted art; the high 30s is very hard to spot.

Sources stay PNG deliberately. They are the lossless masters, so quality can be re-tuned later by
re-running this with a different value and reimporting — no generational loss, and no change to the
`<id>.png` convention that CardDatabase, ConceptArtLibrary, the export manifest and mod art all
resolve against.

Run after adding art (Godot reimports on the next editor launch):

    python3 tools/set_art_compression.py            # apply the documented defaults
    python3 tools/set_art_compression.py --check    # report drift without writing
"""

import argparse
import pathlib
import re
import sys

# Folder -> lossy quality. Only ART is listed: UI icons and achievement badges stay lossless, where
# crisp edges matter and the whole set is under 1 MB anyway.
TARGETS = {
    "assets/card_art": 0.90,
    "assets/concept_art": 0.90,
}

MODE_LOSSY = 1


def _patch(text: str, quality: float) -> tuple[str, bool]:
    """Returns (new_text, changed). Rewrites the two params that matter, leaving the rest alone."""
    out, n_mode = re.subn(r"^compress/mode=\d+$", f"compress/mode={MODE_LOSSY}", text, flags=re.M)
    out, n_q = re.subn(
        r"^compress/lossy_quality=[\d.]+$", f"compress/lossy_quality={quality}", out, flags=re.M
    )
    if n_mode == 0 or n_q == 0:
        # A .import without these keys is not a texture import — leave it untouched.
        return text, False
    return out, out != text


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true", help="report what would change; write nothing")
    args = ap.parse_args()

    root = pathlib.Path(__file__).resolve().parent.parent
    total = changed = 0
    for folder, quality in sorted(TARGETS.items()):
        base = root / folder
        if not base.is_dir():
            print(f"  {folder}: missing, skipped")
            continue
        n = c = 0
        for imp in sorted(base.rglob("*.import")):
            text = imp.read_text()
            new, did = _patch(text, quality)
            n += 1
            if did:
                c += 1
                if not args.check:
                    imp.write_text(new)
        total += n
        changed += c
        verb = "would change" if args.check else "updated"
        print(f"  {folder}: {n} imports, {c} {verb} (lossy q={quality})")

    if args.check and changed:
        print(f"\n{changed} of {total} import files are not at the documented setting.")
        return 1
    if not args.check:
        print(f"\n{changed} of {total} import files updated. Reimport with:")
        print("    godot --headless --editor --quit")
    return 0


if __name__ == "__main__":
    sys.exit(main())
