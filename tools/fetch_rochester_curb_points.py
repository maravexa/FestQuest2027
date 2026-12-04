#!/usr/bin/env python3
"""Fetch the necessary public City location/name fields, no service detail."""
import argparse
import json
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import urlopen

SOURCE = "https://maps.cityofrochester.gov/server/rest/services/Open_Data/Street_Lighting_Open_Data/FeatureServer/0"
N = 2000
MAX = 32000

def fetch():
    payload=[]
    for offset in range(0,MAX,N):
        values=dict(where="LightID IS NOT NULL",outFields="OBJECTID,StreetName,StreetType",
                    resultRecordCount=N,resultOffset=offset,orderByFields="OBJECTID ASC",
                    returnGeometry="true",outSR=26918,f="json")
        with urlopen(SOURCE+"/query?"+urlencode(values),timeout=20) as response:
            data=json.loads(response.read(2_000_000))
        if data.get("spatialReference",{}).get("wkid")!=26918:
            raise ValueError("unknown source result/projection")
        for entry in data["features"]:
            p=entry.get("geometry") or {}
            a=entry["attributes"]
            if "x" in p and "y" in p:
                payload.append([a["OBJECTID"],round(p["x"]-287550,3),round(4781100-p["y"],3),
                                (" ".join((a.get("StreetName") or "",a.get("StreetType") or ""))).strip()])
        if not data.get("exceededTransferLimit",False):
            break
    else:
        raise ValueError("query exceeded bounded maximum")
    if len(payload)!=len({p[0] for p in payload}):
        raise ValueError("unstable paging")
    return payload

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output",type=Path)
    args=parser.parse_args()
    points=fetch()
    args.output.write_text(json.dumps(points,separators=(",",":"))+"\n")
    print(len(points),"City public linked curb points")
