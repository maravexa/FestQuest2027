#!/usr/bin/env python3
"""Freeze reviewed Rochester cellular permit / exact FAA obstacle matches."""
import argparse
import json
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import urlopen

from bake_rochester_radio_sites import BBOX, ORIGIN, positive_height

ROOT = Path(__file__).resolve().parents[1]
PACK = ROOT / "ff27/data/rochester/rochester-cell-tower-permits.json"
FAA = "https://services6.arcgis.com/ssFJjBXIUyZDrSYZ/arcgis/rest/services/Digital_Obstacle_File/FeatureServer/0"
CITY = "https://maps.cityofrochester.gov/arcssl/rest/services/NBD/Building_Blocks_Code_Enforcement/FeatureServer/10"
PERMIT_ID = "PermitNumber"
REVIEWED = (
    ("36-025612", "Ridgeway Avenue", "monopole", ("B-1114854", "B-1185197")),
    ("36-025665", "Lakeshore Boulevard", "tower", ("B-1145035",)),
    ("36-025767", "Clifford Avenue", "monopole", ("B-24-0129",)),
    ("36-029978", "Craig Street", "monopole", ("B-1152001", "B-25-5804")),
    ("36-159521", "Hart Street", "tower", ("B-1204012",)),
    ("36-197680", "Chili Avenue", "monopole", ("B-1193021",)),
    ("36-222010", "Dewey Avenue", "tower", ("B-1171786",)),
    ("36-227107", "Brooks Avenue", "tower", ("B-25-4247",)),
)


def query(layer, field, values, fields):
    quoted = ",".join("'" + value + "'" for value in values)
    params = urlencode({"f": "json", "where": field+" IN ("+quoted+")", "outFields": ",".join(fields),
                        "inSR": 26918, "outSR": 26918, "geometryType": "esriGeometryEnvelope",
                        "spatialRel": "esriSpatialRelIntersects", "geometry": ",".join(map(str, BBOX)),
                        "returnGeometry": "true"})
    with urlopen(layer+"/query?"+params, timeout=50) as response:
        return json.load(response)


def inside(x, y, rings):
    """Esri parcel exterior/hole parity, invariant to ring winding."""
    result = False
    for ring in rings:
        for a, b in zip(ring, ring[1:]+ring[:1]):
            if (a[1]>y) != (b[1]>y) and x<(b[0]-a[0])*(y-a[1])/(b[1]-a[1])+a[0]:
                result = not result
    return result


def index(data, field, requested):
    if data.get("exceededTransferLimit") or data.get("spatialReference", {}).get("wkid") != 26918:
        raise ValueError("Truncated or incomparable source response: "+field)
    result = {}
    for row in data["features"]:
        key = row["attributes"][field].strip()
        if key in result:
            raise ValueError("Ambiguous duplicate source key: "+key)
        result[key] = row
    if set(result) != set(requested):
        raise ValueError("Source keys changed: "+str(set(result)^set(requested)))
    return result


def freeze(faa, city):
    obstacles = index(faa, "OAS_Number", [r[0] for r in REVIEWED])
    permits = index(city, PERMIT_ID, [p for r in REVIEWED for p in r[3]])
    sites = []
    for oas, label, kind, supporting in REVIEWED:
        obstacle = obstacles[oas]
        fields, geometry = obstacle["attributes"], obstacle["geometry"]
        x, y = geometry["x"], geometry["y"]
        if fields["Type_Code"].strip() not in {"TOWER", "POLE", "ANTENNA"} or not 10<=fields["AGL"]<=500:
            raise ValueError("FAA obstacle no longer meets tower/height contract: "+oas)
        if not BBOX[0] <= x < BBOX[2] or not BBOX[1] < y <= BBOX[3]:
            raise ValueError("Obstacle outside playable terrain: "+oas)
        for permit in supporting:
            reviewed = permits[permit]
            a = reviewed["attributes"]
            if a["PermitStatus"].strip()!="Completed" or not inside(x,y,reviewed["geometry"]["rings"]):
                raise ValueError("Completed permit no longer covers exact obstacle: "+permit)
            text = " ".join(a["PermitDesc"].upper().split())
            if not any(term in text for term in ("CELL", "MONOPOLE", "WIRELESS", "TELECOMMUNICATION")):
                raise ValueError("Cellular tower evidence disappeared from permit: "+permit)
        sites.append({"id":"faa-"+oas, "label":label, "x":round(x-ORIGIN[0],2),
                      "z":round(ORIGIN[1]-y,2), "height_m":positive_height(fields["AGL"]*0.3048),
                      "height_ft_agl":fields["AGL"], "kind":kind, "city_permits":list(supporting),
                      "faa_obstacle":oas, "coordinate_source":"FAA obstacle point", "source":"Rochester completed permit + FAA obstacle"})
    return {"schema":1,"epsg":26918,"origin":ORIGIN,"source_projected_bounds":BBOX,
            "reviewed_date":"2026-12-05","city_source":CITY,"faa_source":FAA,
            "purpose":"Public point/height facts and reviewed cellular use; no permit documents or private camera data",
            "sites": sites}


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--faa-json",type=Path,help="replay the unmodified official obstacle query")
    cli.add_argument("--city-json",type=Path,help="replay the unmodified municipal permit query")
    cli.add_argument("--check",action="store_true",help="compare, do not modify pack")
    args=cli.parse_args()
    with ThreadPoolExecutor(2) as pool:
        faa=pool.submit(query,FAA,"OAS_Number",[r[0] for r in REVIEWED],["OAS_Number","AGL","Type_Code"]) if not args.faa_json else None
        city=pool.submit(query,CITY,PERMIT_ID,[p for r in REVIEWED for p in r[3]],
                         [PERMIT_ID,"PermitStatus","PermitDesc"]) if not args.city_json else None
        pack=freeze(faa.result() if faa else json.loads(args.faa_json.read_text()),
                    city.result() if city else json.loads(args.city_json.read_text()))
    output=json.dumps(pack,indent=2,sort_keys=True)+"\n"
    if args.check:
        if PACK.read_text()!=output:
            cli.error("source drift; review changes to the frozen permit/obstacle fact set")
    else:
        PACK.write_text(output)
    print(f"{len(pack['sites'])} reviewed municipal permits verified against FAA tower points.")


if __name__=="__main__":
    main()
