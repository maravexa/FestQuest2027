#!/usr/bin/env python3
"""Plan pinned, registered image requests; never turn requested imagery into inferred lane evidence."""
import argparse
import gzip
import json
import math
from pathlib import Path
from urllib.parse import urlencode

from build_rochester_slice import E0, N0
from compile_rochester_i490_ledger import canonical, sha

SERVICE = "https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer"
SIZE_PX = 2048
HALF_SPAN_M = 320
EPSG = 26918


def build(plan):
    if plan["schema"] != "fq-i490-width-intent-review-1" or plan["default_authority"]:
        raise ValueError("expected review-only width intent")
    witnesses = []
    for chain_id, chain in sorted(plan["mainline_chains"].items()):
        for item in chain["unverified_transitions"]:
            if item["status"] != "unverified_lane_transition":
                continue
            x, z = item["source_xz_m"]
            if not math.isfinite(x) or not math.isfinite(z):
                raise ValueError("nonfinite source coordinate")
            e, n = x + E0, N0 - z
            mid_e, mid_n = round(e), round(n)
            bbox = [mid_e-HALF_SPAN_M, mid_n-HALF_SPAN_M, mid_e+HALF_SPAN_M, mid_n+HALF_SPAN_M]
            view = {"bbox": ",".join(map(str, bbox)), "bboxSR": EPSG, "imageSR": EPSG,
                    "size": f"{SIZE_PX},{SIZE_PX}", "format": "png32", "f": "json"}
            change = {"arc": item["directed_source_arc"], "station_m": item["station_m"],
                      "before": item["left_section"][0], "after": item["right_section"][0], "chain": chain_id}
            witnesses.append({"witness_id": sha(canonical(change))[:16], **change, "direction": chain["direction"],
                              "utm_anchor_m": [round(e,4), round(n,4)], "request_extent_utm_m": bbox,
                              "request_metadata_url": SERVICE + "/export?" + urlencode(view),
                              "evidence_status": "unreviewed"})
    return {"schema":"fq-i490-lane-width-witness-requests-1","default_authority":False,
            "observation_vintage":"spring 2023", "coordinate_reference":EPSG,
            "requested_pixel_m":2*HALF_SPAN_M/SIZE_PX,
            "width_intent_sha256":sha(canonical(plan)), "witness_requests":witnesses}


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("width_intent", type=Path)
    cli.add_argument("output", type=Path)
    args=cli.parse_args()
    plan=json.loads(gzip.decompress(args.width_intent.read_bytes()))
    result=build(plan)
    args.output.write_text(json.dumps(result,sort_keys=True,indent=2)+"\n")
    print(f"{len(result['witness_requests'])} requests; all unreviewed")


if __name__ == "__main__":
    main()
