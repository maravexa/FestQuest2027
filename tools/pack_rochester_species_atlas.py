#!/usr/bin/env python3
"""Pack new trees and shrubs as one 4x14 RGBA array-of-views sheet.

Bake each source with tools/bake_rochester_tree_atlas.py at 192x192 into
its named folder. Bake IDs and source hashes are pinned in the atlas manifest.
Usage: python3 tools/pack_rochester_species_atlas.py INPUT_ROOT TARGET.webp
"""
import sys
from pathlib import Path
from PIL import Image

CELL = 192
KINDS = ("maple", "birch", "spruce", "scots", "redmaple", "shrub_01", "shrub_02")


def pack(root, output):
    atlas = Image.new("RGBA", (4 * CELL, 2 * CELL * len(KINDS)))
    for slot, kind in enumerate(KINDS):
        for view in range(8):
            raw = Image.open(root / kind / f"{view}.png").convert("RGBA")
            if raw.size != (CELL, CELL):
                raise ValueError(f"{kind} {view}: unexpected size {raw.size}")
            alpha = raw.getchannel("A")
            bbox = alpha.point(lambda a: 255 if a >= 86 else 0).getbbox()
            if bbox is None:
                raise ValueError(f"{kind} {view}: empty")
            # Keep roots aligned through 360 degrees. Never alter proportions.
            dx = (CELL - bbox[0] - bbox[2]) // 2
            dy = CELL - 5 - bbox[3]
            # Avoid clipping tall source rigs for small vertical adjustments.
            if bbox[1] + dy < 1:
                dy = 0
            x, y = ((view % 4) * CELL, ((slot * 2) + (view // 4)) * CELL)
            fixed = Image.new("RGBA", (CELL, CELL))
            fixed.paste(raw, (dx, dy))
            atlas.paste(fixed, (x, y))
    atlas.save(output, lossless=True, method=6)


if __name__ == "__main__":
    pack(*map(Path, sys.argv[1:]))
