#!/usr/bin/env python3
"""Pack eight CPU-rendered views in a mip-safe transparent 4×2 WebP atlas."""
import sys
from pathlib import Path

import PIL.Image


def pack(directory, target):
    atlas=PIL.Image.new("RGBA",(1536,768))
    for i in range(8):
        img=PIL.Image.open(directory/f"{i}.png").convert("RGBA")
        if img.size!=(384,384):
            raise ValueError(f"Expected 384×384 in cell {i}: {img.size}")
        atlas.paste(img,((i%4)*384,(i//4)*384))
    atlas.save(target,lossless=True,method=6)


if __name__=="__main__":
    pack(*map(Path,sys.argv[1:]))
