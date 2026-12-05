#!/usr/bin/env python3
"""Bake separately ODbL-licensed, direction-checked Rochester stop controls."""
import argparse
from collections import Counter, defaultdict
import gzip
import hashlib
import json
import math
from pathlib import Path
import re

from bake_rochester_signal_catalog import normalize
from bake_rochester_waterfront import project

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "ff27/data/rochester"
PACKS = ("rochester.gis.gz", "rochester-waterfront.gis.gz", "rochester-municipal-roads.json.gz")
OUT = DATA / "rochester_stop_records.gd"
SNAPSHOT = ROOT / "tools/data/rochester-osm-stop-snapshot.json.gz"
ADMITTED = {"primary", "secondary", "tertiary", "unclassified", "residential",
            "living_street", "primary_link", "secondary_link", "tertiary_link"}
CARDINAL = {"N": (0,-1), "E": (1,0), "S": (0,1), "W": (-1,0)}
GRID = 75


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1]


def sub(a, b):
    return a[0]-b[0], a[1]-b[1]


def along(a, d, t):
    return a[0]+d[0]*t, a[1]+d[1]*t


def unit(a, b):
    d=math.dist(a,b)
    return tuple(x/d for x in sub(b,a)) if d>.1 else (0,0)


def cell(p):
    return tuple(math.floor(a/GRID) for a in p)


def cells(lo, hi):
    a,b=cell(lo),cell(hi)
    for i in range(a[0],b[0]+1):
        for k in range(a[1],b[1]+1):
            yield i,k



def compile_snapshot(source, paths, signal_catalog):
    # Build from the same sequence of three packs as production. Keep this
    # database physically separate from app code. Ignore service lots, path
    # classes, expressways and any raised/lowered deck at a potential join.
    stats=Counter()
    index,end_points=defaultdict(list),defaultdict(list)
    rows={}
    for path in paths:
        pack=json.loads(gzip.decompress(path.read_bytes()))
        for tile in pack["roads"].values():
            for row in tile:
                a,b=tuple(row[:2]),tuple(row[2:4])
                if math.dist(a,b)<1.0:
                    continue
                k=tuple(row[:10])
                if k in rows:
                    continue
                label=row[7]
                u=unit(a,b)
                if row[4] or row[5] or not row[9] or float(row[6])<2.5 or label.startswith(("I-","US-")):
                    continue
                if label in ("Driveway","Parking Lot","Walkway") or "trail" in label.lower():
                    continue
                rows[k]=(a,b,u,row)
                for grid in cells((min(a[0],b[0])-11,min(a[1],b[1])-11),
                                  (max(a[0],b[0])+11,max(a[1],b[1])+11)):
                    index[grid].append(k)
                for here,there in [(a,b),(b,a)]:
                    end_points[tuple(round(v,1) for v in here)].append((label,unit(here,there),row[9]))
    sites=defaultdict(list)
    for center, arms in end_points.items():
        # Distinct public road names, at least 3 incident geometries at the
        # same at-grade port, and non-collinear arms.
        if len(arms)<3 or len({a[0] for a in arms})<2 or all(abs(dot(arms[0][1],a[1]))>.76 for a in arms[1:]):
            continue
        sites[cell(center)].append((center,arms))
    blocked=[(-88.06,-285.06)]
    for m in re.finditer(r'"world":\[(-?[\d.]+),(-?[\d.]+)\]', signal_catalog):
        blocked.append(tuple(map(float,m.groups())))
    # Additional upstream OSM signal nodes are only evidence to reject a
    # would-be stop in the same conflict point, not an import of signal plans.
    source_elements=source["elements"]
    signals=[project(n["lon"],n["lat"]) for n in source_elements
             if n["type"]=="node" and n.get("tags",{}).get("highway")=="traffic_signals"]
    known_nodes={n["id"]:n for n in source_elements if n["type"]=="node"
                 and (n.get("tags",{}).get("highway")=="stop" or
                      n.get("tags",{}).get("traffic_sign") in ("stop","US:R1-1"))}
    ways=defaultdict(list)
    for node in source_elements:
        if node["type"]!="way" or node.get("tags",{}).get("highway") not in ADMITTED:
            continue
        way_name=normalize(node["tags"].get("name",""))
        seq=node.get("nodes",[])
        pts=node.get("geometry",[])
        if len(seq)!=len(pts):
            continue
        for i,n in enumerate(seq):
            if n in known_nodes:
                ways[n].append((node["id"],way_name,i,pts,node["tags"]))
    stats["snapshot_stop_nodes"]=len(known_nodes)
    result=[]
    published_directions=defaultdict(list)
    for ident,node in sorted(known_nodes.items()):
        p=project(node["lon"],node["lat"])
        tags=node["tags"]
        direction=tags.get("stop:direction",tags.get("direction",""))
        directions=[]
        for wid,label,i,pts,way_tags in ways[ident]:
            # Prefer the direction of *approach*; at an OSM way endpoint
            # the other incident point still gives the correct orientation.
            before=unit(project(pts[i-1]["lon"],pts[i-1]["lat"]),p) if i>0 else (0,0)
            after=unit(p,project(pts[i+1]["lon"],pts[i+1]["lat"])) if i<len(pts)-1 else (0,0)
            forward=before if before!=(0,0) else after
            backward=tuple(-v for v in (after if after!=(0,0) else before))
            if direction in ("forward","backward"):
                oneway=way_tags.get("oneway","")
                if (oneway=="yes" and direction=="backward") or (oneway=="-1" and direction=="forward"):
                    continue
                directions.append((forward if direction=="forward" else backward,label,wid,[p]))
            elif direction in CARDINAL:
                target=CARDINAL[direction]
                oneway=way_tags.get("oneway","")
                candidates=(forward,) if oneway=="yes" else (backward,) if oneway=="-1" else (forward,backward)
                candidate=max(candidates,key=lambda d:dot(d,target))
                if dot(candidate,target)>.8:
                    directions.append((candidate,label,wid,[p]))
            elif tags.get("stop")=="all" and not direction:
                # A true junction-node all-way marker has 3/4 distinct
                # incoming named arms. Orient and set each sign upstream.
                if way_tags.get("oneway") not in ("yes","-1"):
                    if before!=(0,0): directions.append((before,label,wid,p))
                    if after!=(0,0): directions.append((backward,label,wid,p))
                else:
                    if before!=(0,0) and way_tags.get("oneway")=="yes": directions.append((before,label,wid,p))
                    if after!=(0,0) and way_tags.get("oneway")=="-1": directions.append((backward,label,wid,p))
        all_junction=bool(directions and isinstance(directions[0][3][0],(int,float)))
        if all_junction:
            count=len({(round(d[0],1),round(d[1],1)) for d,*_ in directions})
            if count not in (3,4):
                directions=[]
            else:
                directions=[(heading,name,wid,[along(p,heading,-8.0)]) for heading,name,wid,_ in directions]
        if not directions:
            stats["ambiguous_or_detached_input"]+=1
            continue
        for d,label,wid,point_list in directions:
            pos=point_list[0]
            matches=[]
            for k in index[cell(pos)]:
                a,b,u,row=rows[k]
                align=dot(d,u)
                if abs(align)<.88:
                    continue
                sta=dot(sub(pos,a),u)
                length=math.dist(a,b)
                if not(-2<=sta<=length+2):
                    continue
                cp=along(a,u,min(max(sta,0),length))
                error=math.dist(cp,pos)
                exact=normalize(row[7])==label and bool(label)
                if error>(8.0 if exact else 4.0) or (label and not exact):
                    continue
                if row[8] == "FT" and align<0 or row[8]=="TF" and align>0:
                    continue
                matches.append((error-abs(align)*.7,error,cp,tuple(v if align>=0 else -v for v in u),row))
            if not matches:
                stats["no_directed_road_join"]+=1
                continue
            matches.sort(key=lambda x:(x[0],x[4][9]))
            _,err,cp,h,row=matches[0]
            if any(other[4][7]!=row[7] and other[0]<matches[0][0]+1.35 for other in matches[1:]):
                stats["ambiguous_parallel_join"]+=1
                continue
            guess=along(cp,h,9)
            j=[]
            for grid in cells((cp[0]-26,cp[1]-26),(cp[0]+26,cp[1]+26)):
                for center,arms in sites[grid]:
                    delta=sub(center,cp)
                    axial=dot(delta,h)
                    if 2.6<=axial<=22 and abs(dot(delta,(-h[1],h[0])))<5.5:
                        # Approach names and compatible opposing endpoint
                        # direction, not nearest point alone.
                        if any(a[0]==row[7] and dot(a[1],h)<-.78 for a in arms):
                            j.append((math.dist(center,guess),center))
            if not j:
                stats["no_verified_ground_junction"]+=1
                continue
            _,crossing=min(j)
            if all_junction and math.dist(crossing,p)>8:
                stats["no_verified_ground_junction"]+=1
                continue
            if any(math.dist(crossing,s)<21 for s in blocked+signals):
                stats["signalized_junction_filtered"]+=1
                continue
            offset=float(row[6])+1.6
            sign=along(cp,(-h[1],h[0]),offset)
            if any(dot(h,prior)>.92 for prior in published_directions[crossing]):
                stats["duplicate_approach_filtered"]+=1
                continue
            published_directions[crossing].append(h)
            result.append({"id":str(ident),"way":str(wid),"stop":cp,"post":sign,"heading":h,"junction":crossing,
                           "source":str(row[9]),"road":row[7],"half_width":float(row[6]),
                           "all":tags.get("stop")=="all"})
            stats["published_approaches"]+=1
            stats["all_way_approaches"]+=int(tags.get("stop")=="all")
    stats["unique_recorded_nodes"]=len({r["id"] for r in result})
    return result,dict(sorted(stats.items()))


def write(records, stats, date, path, source_sha):
    def row(r):
        vec=[*r["stop"],*r["post"],*r["heading"],*r["junction"]]
        return [*(round(v,5 if i in (4,5) else 2) for i,v in enumerate(vec)),
                r["source"],r["road"],r["id"],r["way"],r["half_width"],r["all"]]
    data=["## ODbL 1.0 stop-control database © OpenStreetMap contributors; see",
          "## ff27/data/rochester/ROCHESTER_STOP_DATA_LICENSE.txt. Generated data only.",
          "extends RefCounted",
          f'const SOURCE_DATE := "{date}"',
          f'const SNAPSHOT_SHA256 := "{source_sha}"',
          f'const STATS := {json.dumps(stats,separators=(",",":"))}',
          "const RECORDS := ["]
    data.extend("\t"+json.dumps(row(r),separators=(",",":"))+"," for r in records)
    path.write_text("\n".join(data+["]",""]))


if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--snapshot",type=Path,default=SNAPSHOT)
    p.add_argument("--output",type=Path,default=OUT)
    args=p.parse_args()
    raw=args.snapshot.read_bytes()
    src=json.loads(gzip.decompress(raw) if args.snapshot.suffix==".gz" else raw)
    records,stats=compile_snapshot(src,[DATA/p for p in PACKS],
        (ROOT/"ff27/scripts/roads/rochester_signal_catalog.gd").read_text())
    if len(records)<250:
        raise SystemExit(f"Refusing to publish underfilled stop control layer: {stats}")
    write(records,stats,src["osm3s"]["timestamp_osm_base"],args.output,hashlib.sha256(raw).hexdigest())
    print(json.dumps(stats))
