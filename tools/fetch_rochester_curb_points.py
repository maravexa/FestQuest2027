#!/usr/bin/env python3
"""Fetch public City pole location/side fields and optionally official names."""
import argparse
import json
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import urlopen

SOURCE = "https://maps.cityofrochester.gov/server/rest/services/Open_Data/Street_Lighting_Open_Data/FeatureServer/0"
NAMES = "https://maps.cityofrochester.gov/server/rest/services/Hosted/Official_City_Street_Names/FeatureServer/0"
N = 1500
MAX = 36000

def features(source, values):
    for offset in range(0,MAX,N):
        query=dict(values, resultRecordCount=N, resultOffset=offset, f="json")
        with urlopen(source+"/query?"+urlencode(query),timeout=25) as response:
            data=json.loads(response.read(3_000_000))
        if "error" in data or not isinstance(data.get("features"),list):
            raise ValueError(data.get("error","missing source data"))
        if values.get("outSR") and data.get("spatialReference",{}).get("wkid") != values["outSR"]:
            raise ValueError("unknown source result/projection")
        yield from data["features"]
        if not data.get("exceededTransferLimit",False):
            return
    raise ValueError("query exceeded bounded maximum")

def fetch():
    payload=[]
    fields="OBJECTID,StructureType,StreetPreDir,StreetName,StreetType,StreetPostDir,StreetSide"
    query=dict(where="LightID IS NOT NULL",outFields=fields,orderByFields="OBJECTID ASC",
               returnGeometry="true",outSR=26918)
    for entry in features(SOURCE,query):
        p=entry.get("geometry") or {}
        a=entry["attributes"]
        if "x" not in p or "y" not in p:
            continue
        street=" ".join(a.get(key) or "" for key in
                        ("StreetPreDir","StreetName","StreetType","StreetPostDir"))
        payload.append([a["OBJECTID"],round(p["x"]-287550,3),round(4781100-p["y"],3),
                        " ".join(street.split()),a.get("StructureType"),a.get("StreetSide")])
    if len(payload)!=len({p[0] for p in payload}):
        raise ValueError("unstable paging")
    return payload

def official_names():
    values=dict(where="1=1",outFields="objectid,completestreetname,legal_street_name",orderByFields="objectid ASC",
                returnGeometry="false")
    records=[]
    for feature in features(NAMES,values):
        a=feature["attributes"]
        if a.get("completestreetname"):
            records.append([a["objectid"],a["completestreetname"].strip(),(a.get("legal_street_name") or "").strip()])
    if len(records)!=len({r[0] for r in records}) or len(records)<100:
        raise ValueError("incomplete or duplicate official street table")
    return records

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output",type=Path)
    parser.add_argument("--names",type=Path)
    args=parser.parse_args()
    points=fetch()
    args.output.write_text(json.dumps(points,separators=(",",":"))+"\n")
    print(len(points),"City public linked structures; types retained for bake")
    if args.names:
        records=official_names()
        args.names.write_text(json.dumps(records,separators=(",",":"))+"\n")
        print(len(records),"City street name rows")
