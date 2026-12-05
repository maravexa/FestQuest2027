#!/usr/bin/env python3
"""Obtain independent centre-lane elevation anchors from locally cropped public LAS points."""
import argparse
import gzip
import json
from pathlib import Path

import numpy as np

from render_rochester_i490_witness_strips import road_frame


def place_points(points, ledger, witness):
    cols, rows, grid, valid = road_frame(ledger, witness)
    mask = valid & (np.abs(cols - witness["station_m"]) <= 200)
    mid = np.argmin(np.abs(rows))
    center = grid[mid, mask, :]
    lateral = (grid[-1, mask, :] - center) / rows[-1]
    stations = cols[mask] - witness["station_m"]
    result = []
    for i in range(0, len(points), 1500):
        p = points[i:i+1500]
        dist = np.square(p[:, None, :2] - center[None, :, :]).sum(axis=-1)
        at = dist.argmin(axis=1)
        side = ((p[:, :2] - center[at]) * lateral[at]).sum(axis=1)
        result.append(np.column_stack((stations[at], side, p[:, 2:])))
    return np.concatenate(result)


def robust_stats(a):
    if len(a)<7:
        return {"count":len(a)}
    p = np.percentile(a, [10,50,90])
    return {"count":len(a), "p10":round(float(p[0]),4),
            "median":round(float(p[1]),4), "p90":round(float(p[2]),4)}


def profiles(points):
    out = []
    # Separate returns classified as bridge deck (ASPRS 17) and ground (2);
    # never collapse them to one height inside a bridge footprint.
    for station in range(-104,165,2):
        local = points[(abs(points[:,0]-station)<=1.0) & (abs(points[:,1])<=2.0)]
        bridge = robust_stats(local[local[:,3]==17,2])
        ground = robust_stats(local[local[:,3]==2,2])
        all_ = robust_stats(local[:,2])
        out.append({"station_m":station,"bridge":bridge,"ground":ground,"all":all_})
    return out


def main():
    p=argparse.ArgumentParser(description=__doc__)
    for k in ("ledger","requests","points","provenance","structure","output"):
        p.add_argument(k,type=Path)
    a=p.parse_args()
    ledger=json.loads(gzip.decompress(a.ledger.read_bytes()))
    source=json.loads(a.provenance.read_bytes())
    case=json.loads(a.structure.read_bytes())
    if source.get("horizontal_epsg")!=6347 or source.get("vertical_epsg")!=5703:
        raise ValueError("wrong horizontal/vertical datum for this preliminary overlay")
    # Two NAD83 realizations are being overlaid; this is not survey control.
    # Compare broad lane-interior bands, not the pixel widths of the stripes.
    req=next(r for r in json.loads(a.requests.read_bytes())["witness_requests"] if r["witness_id"]==case["witness_id"])
    with np.load(a.points, allow_pickle=False) as npz:
        points=npz["points"]
    case={"default_authority":False,"schema":"fq-i490-lidar-deck-review-1",
          "source":source,"section_column_uncertainty_m":1.0,
          "records":profiles(place_points(points,ledger,req))}
    a.output.write_text(json.dumps(case,sort_keys=True,indent=2)+"\n")
    print("Produced",len(case["records"]),"aligned 2 m lidar bins with ground/deck labels")


if __name__=="__main__":
    main()
