#!/usr/bin/env python3
"""Check explicitly reviewed, image-registered paint marks; emit constraints, never lane authority."""
import argparse
import gzip
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image

from compile_rochester_i490_ledger import canonical, sha
from render_rochester_i490_witness_strips import render

# Measured bounds are not proposed DOT tolerances. Include imagery GSD,
# interpretation, and cross-section angle uncertainty in review.
MIN_UNCERTAINTY_M = .75
MAX_OFFSET_M = 25
MIN_MARK_CONTRAST = 10


def finite(value):
    return type(value) in (int, float) and math.isfinite(value)


def check(review, source):
    request, index, pixels = source
    for key in ["image_sha256", "registration_sha256"]:
        if review[key] != index[key]:
            raise ValueError("stale orthophoto or registration")
    if review["witness_id"] != request["witness_id"]:
        raise ValueError("wrong witness id")
    if not review["remaining_unknowns"] or not all(isinstance(x, str) and x.strip() for x in review["remaining_unknowns"]):
        raise ValueError("partial case must document unknowns")
    bracket = review["visible_marking_change_relative_m"]
    if len(bracket) != 2 or not all(finite(x) for x in bracket) or not -260 <= bracket[0] < bracket[1] <= 260:
        raise ValueError("invalid marking-change bracket")
    image = np.asarray(pixels)
    rgb = image[:, :, :3].mean(axis=2)
    out = []
    for probe in review["cross_sections"]:
        s = probe["relative_station_m"]
        unc = probe["uncertainty_m"]
        offsets = probe["ordered_paint_offsets_right_m"]
        if (not finite(s) or not finite(unc) or not MIN_UNCERTAINTY_M <= unc <= 2
                or len(offsets) < 2 or not all(finite(x) and abs(x) <= MAX_OFFSET_M-2 for x in offsets)
                or any(a >= b for a,b in zip(offsets, offsets[1:]))):
            raise ValueError("invalid paint cross section")
        station = request["station_m"] + s
        col = round((station - index["column_zero_station_m"]) / index["step_m"])
        if not 2 <= col < pixels.width - 2:
            raise ValueError("out-of-frame station")
        for off in offsets:
            row = round((off - index["row_zero_right_offset_m"]) / index["step_m"])
            if not 4 <= row < pixels.height - 4 or not np.all(image[row-4:row+5, col-2:col+3, 3] == 255):
                raise ValueError("paint mark referenced outside observed coverage")
            middle = rgb[row-1:row+2, col-2:col+3].max()
            background = np.median([rgb[row+d, c] for d in [-4,-3,3,4] for c in range(col-2,col+3)])
            if middle - background < MIN_MARK_CONTRAST:
                raise ValueError("insufficient brightness contrast at reviewed paint mark")
        out.append({"station_m": round(station, 3), "paint_offsets_right_m": offsets,
                    "outer_edge_span_m": round(offsets[-1] - offsets[0], 3),
                    "span_uncertainty_m": unc})
    if len(out) < 2 or len({p["station_m"] for p in out}) != len(out):
        raise ValueError("need two or more distinct cross sections")
    return {"witness_id": request["witness_id"], "chain": request["chain"], "direction": request["direction"],
            "cross_sections": out,
            "visible_marking_change_station_bracket_m": [round(request["station_m"]+s, 3) for s in bracket],
            "marking_description": review["marking_description"], "remaining_unknowns": review["remaining_unknowns"],
            "status": "partial_paint_only", "default_authority": False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ledger", type=Path)
    parser.add_argument("requests", type=Path)
    parser.add_argument("evidence_folder", type=Path)
    parser.add_argument("reviews", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    ledger = json.loads(gzip.decompress(args.ledger.read_bytes()))
    req = json.loads(args.requests.read_bytes())
    if ledger["default_authority"] or req["default_authority"]:
        raise ValueError("expected non-default evidence")
    by_id = {q["witness_id"]: q for q in req["witness_requests"]}
    reviews = json.loads(args.reviews.read_bytes())
    if reviews["schema"] != "fq-i490-manual-mark-review-1" or reviews["default_authority"]:
        raise ValueError("invalid manual review schema")
    result = []
    for review in reviews["cases"]:
        w = review["witness_id"]
        path = args.evidence_folder / "orthos" / (w + ".png")
        info = json.loads((args.evidence_folder / "ortho-metadata" / (w + ".json")).read_bytes())
        with Image.open(path) as src:
            img, idx = render(ledger, by_id[w], info, src)
        idx.update(image_sha256=sha(path.read_bytes()), registration_sha256=sha(canonical(info)))
        result.append(check(review, (by_id[w], idx, img)))
    if len({x["witness_id"] for x in result}) != len(result):
        raise ValueError("duplicate reviewed witness")
    args.output.write_bytes(canonical({"default_authority": False, "constraints": result}))
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
