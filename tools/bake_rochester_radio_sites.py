#!/usr/bin/env python3
"""Bake a small offline fixture from the public HIFLD cellular-tower snapshot."""
import argparse
import json
import math
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
PACK = ROOT / "ff27/data/rochester/rochester-radio-sites.json"
CATALOG = "https://catalog.data.gov/dataset/cellular-towers"
GIS = "https://services.arcgis.com/0ZRg6WRC7mxSLyKX/ArcGIS/rest/services/Cellular_Towers/FeatureServer/0"
ORIGIN = (287550, 4781100)
BBOX = (278334, 4774956, 296766, 4794412)
FIELDS = "FID,UniqSysID,LocNum,LocCity,StrucType,LicStatus,SupStruc,AllStruc,TowReg"


def fetch():
    query = urlencode({
        "f": "json", "where": "1=1", "geometry": ",".join(map(str, BBOX)),
        "geometryType": "esriGeometryEnvelope", "inSR": 26918, "outSR": 26918,
        "spatialRel": "esriSpatialRelIntersects", "outFields": FIELDS,
        "returnGeometry": "true",
    })
    with urlopen(GIS + "/query?" + query, timeout=45) as response:
        return json.load(response)


def positive_height(value):
    try:
        height = float(value)
    except (TypeError, ValueError):
        return None
    return round(height, 1) if math.isfinite(height) and 2 <= height <= 400 else None


def freeze(data):
    if data.get("exceededTransferLimit") or data.get("spatialReference", {}).get("wkid") != 26918:
        raise ValueError("Source query was truncated or returned the wrong projection")
    output = []
    for row in sorted(data["features"], key=lambda r: r["attributes"]["FID"]):
        a, p = row["attributes"], row["geometry"]
        if a["LicStatus"] != "A" or not (BBOX[0] <= p["x"] < BBOX[2] and BBOX[1] < p["y"] <= BBOX[3]):
            continue
        x, z = round(p["x"]-ORIGIN[0], 2), round(ORIGIN[1]-p["y"], 2)
        if any(math.hypot(x-other["x"], z-other["z"]) < 5 for other in output):
            continue
        output.append({
            "id": "hifld-%d" % a["FID"], "system_id": int(a["UniqSysID"]),
            "location_number": int(a["LocNum"]), "locality": a["LocCity"].strip().title(),
            "x": x, "z": z, "structure": a["StrucType"].strip() or None,
            "support_height_m": positive_height(a["SupStruc"]),
            "overall_height_m": positive_height(a["AllStruc"]),
            "registered_asr": int(a["TowReg"] or 0) or None,
            "license_status_at_snapshot": a["LicStatus"],
        })
    if not output or len(output) > 96:
        raise ValueError("Unexpected empty or oversized accepted tower set")
    return {"schema": 1, "epsg": 26918, "source_projected_bounds": BBOX, "origin": ORIGIN,
            "snapshot_metadata_date": "2022-10-24", "dataset": CATALOG,
            "source": GIS, "license": "U.S. government work, per Data.gov catalog", "sites": output}


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--source-json", type=Path, help="replay an existing unmodified ArcGIS query response")
    cli.add_argument("--check", action="store_true", help="compare, do not replace the committed pack")
    args = cli.parse_args()
    data = json.loads(args.source_json.read_text()) if args.source_json else fetch()
    pack = freeze(data)
    output = json.dumps(pack, indent=2, sort_keys=True) + "\n"
    if args.check:
        if PACK.read_text() != output:
            cli.error("snapshot drift; review and reconcile upstream changes before updating pack")
    else:
        PACK.write_text(output)
    print(f"{len(pack['sites'])} documented sites in the playable Rochester terrain.")


if __name__ == "__main__":
    main()
