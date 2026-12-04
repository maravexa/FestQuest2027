#!/usr/bin/env python3
"""Bake a bounded batch of aligned FestQuest terrain cells from USGS 3DEP.

This is an offline authoring proof, not an Overworld loader. Cell coordinates
increase east/south and edge samples are inclusive. Adjacent cells in a batch
are cut from one lattice. No writes when --output is omitted.
"""
from __future__ import annotations

import argparse
import base64
from dataclasses import dataclass
import gzip
import hashlib
from io import BytesIO
import json
import math
from pathlib import Path
import struct
import tempfile
import time
from urllib.error import HTTPError
from urllib.parse import urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, build_opener

from PIL import Image

from build_rochester_slice import E0, ELEVATION, ITEM_CRS, N0, STEP, TILE

STRIDE = TILE // STEP
SAMPLES = STRIDE + 1
MAX_BATCH = 16
MAX_RESPONSE = 2 * 1024 * 1024
USGS_HOST = urlsplit(ELEVATION).hostname


@dataclass(frozen=True)
class Window:
    """Inclusive signed world-cell bounds, not geographic coordinates."""

    west: int
    north: int
    east: int
    south: int

    def __post_init__(self):
        if self.west > self.east or self.north > self.south:
            raise ValueError("Expected west,north,east,south cell bounds in ascending order")
        if self.count > MAX_BATCH or max(map(abs, (self.west, self.east, self.north, self.south))) > 512:
            raise ValueError(f"Window must stay within 512 cells of the anchor and span at most {MAX_BATCH} cells")

    @property
    def count(self):
        return (self.east - self.west + 1) * (self.south - self.north + 1)

    @property
    def size(self):
        return ((self.east - self.west + 1) * STRIDE + 1,
                (self.south - self.north + 1) * STRIDE + 1)

    @property
    def raster_bbox(self):
        # ArcGIS bbox refers to the raster's outer bounds. Pad by half a
        # sample to put each center on the game’s exact shared lattice.
        half = STEP / 2
        return (
            E0 + self.west * TILE - half, N0 - (self.south + 1) * TILE - half,
            E0 + (self.east + 1) * TILE + half, N0 - self.north * TILE + half,
        )

    def cells(self):
        for z in range(self.north, self.south + 1):
            for x in range(self.west, self.east + 1):
                yield x, z


def raster_request(window):
    return {
        "bbox": ",".join(map(str, window.raster_bbox)), "bboxSR": ITEM_CRS,
        "imageSR": ITEM_CRS, "size": ",".join(map(str, window.size)), "format": "tiff",
        "pixelType": "F32", "interpolation": "RSP_BilinearInterpolation",
        "adjustAspectRatio": "false", "f": "image",
    }


def check_source_url(url):
    parts = urlsplit(url)
    if (parts.scheme != "https" or parts.hostname != USGS_HOST or parts.username
            or parts.password or parts.port not in (None, 443)):
        raise ValueError("Unexpected elevation file host or protocol")


class SourceRedirects(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        check_source_url(newurl)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def fetch(url):
    check_source_url(url)
    opener = build_opener(SourceRedirects)
    for attempt in range(3):
        try:
            with opener.open(url, timeout=20) as response:
                data = response.read(MAX_RESPONSE + 1)
            break
        except HTTPError as exc:
            if exc.code not in (502, 503, 504) or attempt >= 2:
                raise
            time.sleep(1 + attempt)
    if len(data) > MAX_RESPONSE:
        raise ValueError("Elevation response exceeded the bounded size")
    return data


def verify_geotiff(image, window):
    scale = image.tag_v2.get(33550, ())
    tiepoint = image.tag_v2.get(33922, ())
    keys = image.tag_v2.get(34735, ())
    if len(keys) < 4 or len(keys) != 4 + 4 * keys[3]:
        raise ValueError("Missing or malformed GeoTIFF CRS tags")
    inline = {keys[i]: keys[i+3] for i in range(4, len(keys), 4)
              if keys[i+1] == 0 and keys[i+2] == 1}
    if inline.get(3072) != ITEM_CRS:
        raise ValueError("3DEP image has unexpected horizontal CRS")
    # PixelIsArea applies: (0,0) is the top-left outer corner, not the first center.
    west, _, _, north = window.raster_bbox
    allowed = (
        inline.get(1025) == 1 and len(scale) == 3 and len(tiepoint) == 6
        and tuple(tiepoint[:3]) == (0.0, 0.0, 0.0)
        and all(math.isclose(a, b, abs_tol=0.02, rel_tol=0.0)
                for a, b in zip((*scale[:2], *tiepoint[3:5]), (STEP, STEP, west, north)))
    )
    if not allowed:
        raise ValueError("3DEP image does not align with the requested pixel lattice")


def decode_tiff(data, size, window=None):
    with Image.open(BytesIO(data), formats=["TIFF"]) as image:
        if image.mode != "F" or image.size != size or image.n_frames != 1:
            raise ValueError("Expected one float elevation TIFF band at the requested dimensions")
        if window is not None:
            verify_geotiff(image, window)
        nodata = image.tag_v2.get(42113)  # GDAL_NODATA
        if isinstance(nodata, bytes):
            nodata = nodata.decode("ascii")
        if nodata is not None:
            nodata = float(str(nodata).rstrip("\x00"))
            # GDAL writes decimal text, but the actual sentinel is float32.
            if math.isfinite(nodata) and abs(nodata) <= 3.4028234663852886e38:
                nodata = struct.unpack("<f", struct.pack("<f", nodata))[0]
        pixels = image.get_flattened_data() if hasattr(image, "get_flattened_data") else image.getdata()
        values = tuple(float(value) for value in pixels)
    # Geographic sanity bound specific to the Rochester/Finger Lakes corridor.
    if any(not math.isfinite(value) or not -20 < value < 900 or value == nodata for value in values):
        raise ValueError("NoData or implausible elevation in the regional window")
    return values


def split_cells(window, values):
    width, height = window.size
    if len(values) != width * height:
        raise ValueError("Elevation sample count does not match the window")
    dm = tuple(round(value * 10) for value in values)
    cells = {}
    for x, z in window.cells():
        col0 = (x - window.west) * STRIDE
        row0 = (z - window.north) * STRIDE
        cells[(x, z)] = tuple(
            dm[row * width + col] for row in range(row0, row0 + SAMPLES)
            for col in range(col0, col0 + SAMPLES)
        )
    return cells


def check_seams(cells):
    max_cm = count = 0
    for (x, z), here in cells.items():
        right = cells.get((x + 1, z))
        down = cells.get((x, z + 1))
        for first, second in ((here[SAMPLES - 1::SAMPLES], right[::SAMPLES] if right else ()),
                              (here[-SAMPLES:], down[:SAMPLES] if down else ())):
            if second:
                count += 1
                max_cm = max(max_cm, max(abs(a - b) * 10 for a, b in zip(first, second)))
    return {"neighbor_edges": count, "max_difference_cm": max_cm}


def compare_legacy(cells, legacy_gzip):
    with gzip.GzipFile(fileobj=BytesIO(legacy_gzip)) as source:
        raw = source.read(16 * 1024 * 1024 + 1)
    if len(raw) > 16 * 1024 * 1024:
        raise ValueError("Legacy ground pack is too large")
    legacy = json.loads(raw)
    if ((legacy.get("format"), legacy.get("epsg"), legacy.get("origin"), legacy.get("step"),
         legacy.get("tile")) != (1, ITEM_CRS, [E0, N0], STEP, TILE)):
        raise ValueError("Legacy ground pack uses another grid contract")
    width, height, dx, dz = (legacy[k] for k in ("width", "height", "dx", "dz"))
    if (dx % TILE or dz % TILE or width != 2 * dx // STEP + 1
            or height != 2 * dz // STEP + 1):
        raise ValueError("Legacy ground pack dimensions do not match its grid")
    data = base64.b64decode(legacy["heights"], validate=True)
    if len(data) != width * height * 2:
        raise ValueError("Legacy ground pack has the wrong elevation count")
    counts, deltas, edge_deltas = set(), [], []
    for (x, z), here in cells.items():
        for row in range(SAMPLES):
            for col in range(SAMPLES):
                lx = x * STRIDE + col + dx // STEP
                lz = z * STRIDE + row + dz // STEP
                if 0 <= lx < width and 0 <= lz < height and (lx, lz) not in counts:
                    counts.add((lx, lz))
                    theirs = struct.unpack_from("<h", data, (lz * width + lx) * 2)[0]
                    delta = here[row * SAMPLES + col] - theirs
                    deltas.append(delta)
                    if lx in (0, width - 1) or lz in (0, height - 1):
                        edge_deltas.append(delta)
    if not deltas:
        raise ValueError("No shared positions with the legacy ground pack; request a seam window")
    return {
        "sha256": sha256(legacy_gzip), "shared_vertices": len(deltas),
        "exact_vertices": sum(delta == 0 for delta in deltas),
        "boundary_vertices": len(edge_deltas),
        "boundary_max_difference_cm": max(map(abs, edge_deltas)) * 10 if edge_deltas else None,
        "max_difference_cm": max(map(abs, deltas)) * 10,
        "mean_signed_difference_cm": round(sum(deltas) * 10 / len(deltas), 2),
    }


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def bake(window):
    params = raster_request(window)
    raster = fetch(f"{ELEVATION}/exportImage?{urlencode(params)}")
    values = decode_tiff(raster, window.size, window)
    return split_cells(window, values), {
        "image_server": ELEVATION, "export_parameters": params, "source_tiff_sha256": sha256(raster),
        "source_elevation_range_m": [min(values), max(values)],
        # The GeoTIFF advertises a horizontal CRS only. The source is the
        # CONUS bare-earth mosaic; don't infer a per-contributor vertical CRS.
        "vertical_reference": "CONUS 3DEP NAVD88 expected; not declared in GeoTIFF",
    }


def encode_pack(cells, provenance):
    pack = {
        "format": "festquest-terrain-cells-v1", "epsg": ITEM_CRS,
        "origin_easting_northing_m": [E0, N0], "grid_axes": "east,south",
        "cell_size_m": TILE, "sample_step_m": STEP, "samples_per_axis": SAMPLES,
        "elevation_encoding": "i16le decimeters, row-major north to south; inclusive edge vertices",
        "provenance": provenance,
        "cells": {f"{x},{z}": base64.b64encode(struct.pack(f"<{len(data)}h", *data)).decode()
                  for (x, z), data in cells.items()},
    }
    output = BytesIO()
    with gzip.GzipFile(filename="", mode="wb", fileobj=output, mtime=0) as compressed:
        compressed.write(json.dumps(pack, sort_keys=True, separators=(",", ":")).encode())
    return output.getvalue()


def publish(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix=".terrain-", delete=False) as output:
        temp = Path(output.name)
        try:
            output.write(data)
            output.close()
            temp.replace(path)
        finally:
            temp.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--window", required=True, nargs=4, type=int, metavar=("W", "N", "E", "S"))
    parser.add_argument("--legacy", type=Path, help="compare shared raw elevations against the existing pack")
    parser.add_argument("--verify-independent", action="store_true", help="cross-check raw cells via separate USGS exports (max four cells)")
    parser.add_argument("--output", type=Path, help="optional aligned bake, written atomically after validation")
    args = parser.parse_args()
    try:
        window = Window(*args.window)
        if args.verify_independent and window.count > 4:
            raise ValueError("Independent verification is limited to four cells")
        cells, provenance = bake(window)
        report = {"cells": list(cells), "source": provenance, "seams": check_seams(cells)}
        if args.verify_independent:
            independently = {(x, z): bake(Window(x, z, x, z))[0][(x, z)] for x, z in cells}
            report["independent_seams"] = check_seams(independently)
            report["independent_vs_batch_max_difference_cm"] = max(
                abs(a - b) * 10 for cell, data in independently.items() for a, b in zip(data, cells[cell])
            )
        if args.legacy:
            report["legacy"] = compare_legacy(cells, args.legacy.read_bytes())
        encoded = encode_pack(cells, provenance)
        report["package_sha256"] = sha256(encoded)
        report["package_bytes"] = len(encoded)
        print(json.dumps(report, indent=2, sort_keys=True))
        seam_checks = [report["seams"]["max_difference_cm"]]
        if args.verify_independent:
            seam_checks.append(report["independent_seams"]["max_difference_cm"])
        if args.legacy:
            seam_checks.append(report["legacy"]["max_difference_cm"])
        if any(seam_checks):
            raise ValueError("Nonidentical seam elevations; no output written. Reconcile overlaps before packaging.")
        if args.output:
            publish(args.output, encoded)
    except (OSError, ValueError) as exc:
        parser.exit(1, f"Terrain bake: {exc}\n")


if __name__ == "__main__":
    main()
