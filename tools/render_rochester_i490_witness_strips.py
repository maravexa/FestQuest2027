#!/usr/bin/env python3
"""Reproject independent orthophotos into directed road stations for human/algorithm review.

Neither the pixels nor nearby road centerlines establish ownership or deck elevation.
Missing coverage is marked, not extrapolated. Nothing in this output is runtime input.
"""
import argparse
import gzip
import json
from pathlib import Path

import numpy as np
from PIL import Image

from compile_rochester_i490_ledger import canonical, sha, xy
from plan_rochester_i490_width_witnesses import E0, N0, EPSG, SIZE_PX

STEP = 0.3125
LONG = 260
SIDE = 25
FRAME_HALF = 6


def check_registration(request, info):
    extent = info["extent"]
    if (extent["spatialReference"].get("wkid") != EPSG
            or [info["width"], info["height"]] != [SIZE_PX, SIZE_PX]
            or not np.allclose([extent[k] for k in ("xmin", "ymin", "xmax", "ymax")],
                               request["request_extent_utm_m"], rtol=0, atol=1e-5)):
        raise ValueError("different imagery projection, extent or pixel dimensions")


def road_frame(ledger, request):
    chain = ledger["chains"][request["chain"]]
    if chain["class"] != "mainline" or chain["direction"] != request["direction"]:
        raise ValueError("wrong travel direction or non-mainline chain")
    arcs = [ledger["arcs"][key] for key in chain["arcs"]]
    points = [arcs[0]["a"]] + [a["b"] for a in arcs]
    if any(a["a"] != p for a, p in zip(arcs, points)):
        raise ValueError("station chain not continuous")
    station = np.array([arcs[0]["s0_m"]] + [a["s1_m"] for a in arcs])
    if np.any(np.diff(station) <= 0):
        raise ValueError("non-increasing station chain")
    anchor = request["station_m"]
    begin, end = station[0], station[-1]
    if not begin <= anchor <= end or request["arc"] not in chain["arcs"]:
        raise ValueError("wrong source station or arc")
    source = ledger["arcs"][request["arc"]]
    if not source["s0_m"] - .001 <= anchor <= source["s1_m"] + .001:
        raise ValueError("reference station is not on its named arc")
    xz = np.array([xy(p) for p in points])
    utm = xz * [1, -1] + [E0, N0]

    def at(s):
        return np.stack([np.interp(s, station, utm[:, i]) for i in range(2)], axis=-1)

    if np.linalg.norm(at(anchor) - request["utm_anchor_m"]) > .01:
        raise ValueError("road station and image registration anchor disagree")
    n_cols, n_rows = round(LONG / STEP), round(SIDE / STEP)
    cols = anchor + np.arange(-n_cols, n_cols + 1) * STEP
    rows = np.arange(-n_rows, n_rows + 1) * STEP
    chord = at(cols + FRAME_HALF) - at(cols - FRAME_HALF)
    norms = np.linalg.norm(chord, axis=1)
    unit = chord / np.maximum(norms[:, None], 1e-6)
    right = np.stack([unit[:, 1], -unit[:, 0]], axis=-1)
    center = at(cols)
    flat = center[None, :, :] + rows[:, None, None] * right[None, :, :]
    valid = (cols >= begin) & (cols <= end) & (norms > .10)
    return cols, rows, flat, valid


def render(ledger, request, info, src):
    check_registration(request, info)
    cols, rows, flat, column_ok = road_frame(ledger, request)
    west, south, east, north = (info["extent"][k] for k in ("xmin", "ymin", "xmax", "ymax"))
    if src.size != (SIZE_PX, SIZE_PX):
        raise ValueError("source raster dimensions differ from registration")
    px = (flat[:, :, 0] - west) / ((east - west) / src.width) - .5
    py = (north - flat[:, :, 1]) / ((north - south) / src.height) - .5
    ok = column_ok[None, :] & (px >= 0) & (py >= 0) & (px < src.width - 1) & (py < src.height - 1)
    ix, iy = np.clip(px.astype(int), 0, src.width - 2), np.clip(py.astype(int), 0, src.height - 2)
    dx, dy = (px - ix)[:, :, None], (py - iy)[:, :, None]
    rgba = np.asarray(src.convert("RGBA"))
    valid_input = rgba[:, :, 3] == 255
    ok &= valid_input[iy, ix] & valid_input[iy+1, ix] & valid_input[iy, ix+1] & valid_input[iy+1, ix+1]
    image = rgba[:, :, :3]
    out = (image[iy, ix] * (1-dx) + image[iy, ix+1] * dx) * (1-dy) + (
        image[iy+1, ix] * (1-dx) + image[iy+1, ix+1] * dx) * dy
    rgb = np.concatenate([np.clip(out, 0, 255).round().astype(np.uint8), ok[:, :, None] * np.uint8(255)], axis=-1)
    return Image.fromarray(rgb), {
        "column_zero_station_m": round(float(cols[0]), 7), "row_zero_right_offset_m": float(rows[0]),
        "step_m": STEP, "axis": "travel forward left to right, driver right is down",
        "valid_fraction": round(float(ok.mean()), 6), "default_authority": False,
        "status": "rendered_for_review_not_measured",
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ledger", type=Path)
    parser.add_argument("requests", type=Path)
    parser.add_argument("evidence_folder", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    ledger = json.loads(gzip.decompress(args.ledger.read_bytes()))
    requests = json.loads(args.requests.read_bytes())
    if (ledger["schema"] != "fq-i490-review-1" or ledger["default_authority"]
            or requests["schema"] != "fq-i490-lane-width-witness-requests-1"
            or requests["default_authority"] or requests["coordinate_reference"] != EPSG):
        raise ValueError("expected non-default review materials")
    base = args.evidence_folder
    manifest = json.loads((base / "orthos" / "image-provenance.json").read_bytes())
    items = requests["witness_requests"]
    if len({r["witness_id"] for r in items}) != len(items):
        raise ValueError("duplicate image witness")
    args.output.mkdir(exist_ok=True)
    audit = {}
    for r in items:
        w = r["witness_id"]
        image_path = base / "orthos" / (w + ".png")
        info = json.loads((base / "ortho-metadata" / (w + ".json")).read_bytes())
        digest = sha(image_path.read_bytes())
        if manifest[w]["sha256"] != digest:
            raise ValueError("image hash differs: " + w)
        with Image.open(image_path) as src:
            img, record = render(ledger, r, info, src)
        img.save(args.output / (w + ".png"))
        audit[w] = {**record, "request": r, "image_sha256": digest, "registration_sha256": sha(canonical(info))}
    (args.output / "strip-index.json").write_bytes(canonical({
        "default_authority": False, "ledger_sha256": sha(canonical(ledger)),
        "requests_sha256": sha(canonical(requests)), "schema": "fq-i490-station-strip-review-1", "strips": audit,
    }))
    print("Rendered", len(audit), "non-authoritative strips; ready for measurement review only")


if __name__ == "__main__":
    main()
