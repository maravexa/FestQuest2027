#!/usr/bin/env python3
"""Exact, bounded street supplement and survey fit for Dewitt Road over NY-104.

Uses public NYS Streets Z-levels for legal connectivity and 3DEP NAVD88 as the
physical vertical control. The lower 104 roads are untouched. The former city
pilot source files are never modified.
"""
import argparse
import base64
from collections import defaultdict
import gzip
import hashlib
import json
import math
from pathlib import Path
import struct

from bake_rochester_municipal_network import DATA, PARENTS, excluded, fragments, paint_class
from bake_rochester_followup_crossings import curve, pack, smoothstep

ROOT=Path(__file__).resolve().parents[1]
CACHE=ROOT/"tools/data/rochester-dewitt-source.json.gz"
OUTPUT=DATA/"rochester-dewitt-public-roads.json.gz"
FIT=DATA/"rochester-dewitt-bridge.json.gz"
FRAME=DATA/"rochester_dewitt_frame.gd"
BIN="1052080"
# Both legal approaches continue to exact game ports, with no junction at the
# identical lower-highway XY. Rows are NYS Streets IDs, not authored connector XY.
APPROACH_IDS=("442394325","442394290","437615336","437615277","437615459")
CONNECTORS=("442394348","442394394","437615079","437614356","437614341","442394129",
            "437614335","437614434","437614606","437615010","437615221")
PORTS=((7506.39,-6435.83,0.),(7587.97,-6631.01,0.))
# Aerial deck seams bound the nominal 169 ft physical span, not the shorter
# level-1 roadway fragment. Project that length on the published route axis.
SPAN_M=169*.3048
MID_Z=6551.45
AXIS_METRES=math.hypot(7559.05-7552.88,6559.07-6543.25)
AXIS_Z=(6559.07-6543.25)/AXIS_METRES
DECK=(MID_Z-SPAN_M*AXIS_Z/2,MID_Z+SPAN_M*AXIS_Z/2)


def unpack(path):
    return json.loads(gzip.decompress(path.read_bytes()))


def pinned_source(directory):
    def surveyed(name):
        return unpack(directory/name)["observations"]
    selected=set(APPROACH_IDS+CONNECTORS)
    fs=[f for f in json.loads((directory/"region.json").read_text()) if str(f["attributes"]["NYSStreetID"]) in selected]
    assert len(fs)==len(selected)
    record=next(f for f in json.loads((directory/"bins.json").read_text()) if f["attributes"]["BIN"]==BIN)
    assert record["attributes"]["BridgeLengthft"]==169. and record["attributes"]["NumberOfSpans"]==1
    sample=dict(source=[ "https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5",
                    "https://gis.dot.ny.gov/hostingny/rest/services/Asset/NYSDOT_Structures/FeatureServer/0",
                    "https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/ept.json",
                    "https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer"],
                source_ids=APPROACH_IDS+CONNECTORS,streets=fs,bridge=record,
                measurements={k:surveyed(f"class{k}.json.gz") for k in (17,2)})
    CACHE.write_bytes(pack(sample))


def bake_road_rows(geo):
    tiles=defaultdict(list)
    profiles={}
    for f in sorted(geo["streets"],key=lambda f:str(f["attributes"]["NYSStreetID"])):
        a=f["attributes"]
        fid=str(a["NYSStreetID"])
        if reason:=excluded(a):
            raise ValueError((fid,reason))
        fc=a["FCC"];cl="arterial" if fc.startswith("A2") or a["ACC"]=="2" else "collector" if fc.startswith("A3") or a["ACC"]=="3" else "local"
        profiles[fid]=[fc,a["JURISDICTION"],cl,paint_class(a)]
        for tile,r in fragments(f):
            tiles[tile].append(r)
    return {"version":1,"crs":26918,"parents":{p:hashlib.sha256((DATA/p).read_bytes()).hexdigest() for p in PARENTS},
            "roads":dict(tiles),"profiles":profiles,"new_rows":sum(map(len,tiles.values()))}


def imported_roads_at(x,z,dem):
    X=(x+9216.)/16.;Z=(z+13312.)/16.
    i,j=math.floor(X),math.floor(Z)
    ind=(j*1153+i)*2
    a,b=struct.unpack_from("<hh",dem,ind)
    c,d=struct.unpack_from("<hh",dem,ind+1153*2)
    return .1*((a+(b-a)*(X-i))*(1-(Z-j))+(c+(d-c)*(X-i))*(Z-j))+.25


def deck_and_framing(geo,roads):
    measured=sorted(((-z,y) for _,x,z,_,y,_ in geo["measurements"]["17"]["upper"]))
    raw_start,raw_end=measured[0][0],measured[-1][0]
    centerlines=[r for bunch in roads["roads"].values() for r in bunch if r[9] in APPROACH_IDS]
    def offset(x,z,r):
        dx,dz=r[2]-r[0],r[3]-r[1]
        t=max(0.,min(1.,((x-r[0])*dx+(z-r[1])*dz)/(dx*dx+dz*dz)))
        return math.hypot(x-r[0]-t*dx,z-r[1]-t*dz)
    ground=[(-z,y) for _,x,z,_,y,_ in geo["measurements"]["2"]["upper"]
            if not raw_start<=-z<=raw_end and -PORTS[0][1]-2<=-z<=-PORTS[1][1]+3
            and min(offset(x,z,r) for r in centerlines)<.65]
    raw=curve(measured+ground)
    dem=base64.b64decode(unpack(DATA/"rochester-waterfront.gis.gz")["road_heights"])
    ports=[(-z,imported_roads_at(x,z,dem)) for x,z,l in PORTS]
    def height(s):
        return raw(s)+sum((y-raw(k))*(1-smoothstep(abs(s-k)/38.)) for k,y in ports)
    peak=0.
    bindings=defaultdict(list)
    edges=[]
    seen_ports=set()
    for rr in roads["roads"].values():
        for r in rr:
            if r[9] not in APPROACH_IDS:continue
            s0,s1=-r[1],-r[3]
            seen_ports.update((tuple(r[0:2])+tuple(r[4:5]),tuple(r[2:4])+tuple(r[5:6])))
            l=math.dist(r[:2],r[2:4])
            n=max(1,math.ceil(l/1.25))
            hh=[round(height(s0+(s1-s0)*i/n)*1000) for i in range(n+1)]
            peak=max(peak,max(abs(b-a)*.1*n/l for a,b in zip(hh,hh[1:])))
            bands=[]
            for low,hi in ((-math.inf,DECK[0]-2),(DECK[1]+2,math.inf)):
                sa=max(low,min(s0,s1));sb=min(hi,max(s0,s1))
                if sb>sa:bands.append(sorted(((sa-s0)/(s1-s0),(sb-s0)/(s1-s0))))
            edges.append([[*r[:6],r[7],r[9]],0,1,hh,bands])
            lo=max(min(s0,s1),DECK[0]);hi=min(max(s0,s1),DECK[1])
            if hi<=lo:continue
            a,b=(lo,hi) if s1>s0 else (hi,lo)
            bounds=[(a-s0)/(s1-s0),(b-s0)/(s1-s0),(a-MID_Z)/AXIS_Z,(b-MID_Z)/AXIS_Z,BIN,0.]
            bindings[r[9]].append([*r[:6],r[7],r[8],[bounds]])
    assert set(PORTS)<=seen_ports and len(edges)>=9 and measured
    if peak>7:raise ValueError(("native-port transition needs investigation",peak))
    manifest={"schema":1,"profiles":[[BIN,"class17",edges]],"inventory":{
        BIN:{"status":"class17","source":"2018 USGS 3DEP and NYSDOT Structures","deck_stations":len(measured),
             "row_count":len(edges),"span_m":round(SPAN_M,3),"native_port_elevations_m":ports}}}
    decal=["DEWITT RD","104 104 43035227",1,1,round(SPAN_M,3),1]
    frame='''## Exact NYS Streets approaches + bridge footprint, generated by tools/bake_rochester_dewitt.py.
extends RefCounted
const STRUCTURES := '''+json.dumps({BIN:decal})+'\nconst ROWS := '+json.dumps(dict(bindings),indent=1)+'\n'
    return pack(manifest),frame.encode(),round(peak,3)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--freeze-from",type=Path)
    p.add_argument("--check",action="store_true")
    args=p.parse_args()
    if args.freeze_from:pinned_source(args.freeze_from)
    geo=unpack(CACHE)
    roads=bake_road_rows(geo)
    fit,frame,peak=deck_and_framing(geo,roads)
    for target,data in [(OUTPUT,pack(roads)),(FIT,fit),(FRAME,frame)]:
        if args.check:
            if target.read_bytes()!=data:raise SystemExit(f"{target} differs")
        else:target.write_bytes(data)
    print("Dewitt",roads["new_rows"],"exact road rows across",len(roads["profiles"]),"source IDs; peak longitudinal grade",peak)

if __name__=="__main__":main()
