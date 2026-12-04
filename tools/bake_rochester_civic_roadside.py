#!/usr/bin/env python3
"""Compile public City curb lamps and real-name/verified-limit roadway blades."""
import argparse
from collections import defaultdict
import gzip
import hashlib
import json
import math
from pathlib import Path

from bake_rochester_street_furniture import cell, distance_to_road, neighbors, bake as fallback
from bake_rochester_signal_catalog import normalize, dot
from fetch_rochester_curb_points import SOURCE

BASE=Path(__file__).resolve().parents[1]
PACK=BASE/"ff27/data/rochester/rochester.gis.gz"
POSTED=BASE/"ff27/data/rochester/rochester-posted-limits.json"
CATALOG=BASE/"ff27/scripts/roads/rochester_civic_roadside_data.gd"
SNAPSHOT="2026-12-04"
KEEP_PILOT=(-88.06,-285.06)
SPACE_M=35.0
END_BUFFER_M=9.0
WORDS={"STREET":"St","ROAD":"Rd","AVENUE":"Ave","BOULEVARD":"Blvd","TERRACE":"Ter","DRIVE":"Dr",
       "PLACE":"Pl","PARKWAY":"Pkwy","COURT":"Ct","NORTH":"N","SOUTH":"S","EAST":"E","WEST":"W"}

def unit(a,b):
    d=math.dist(a,b)
    return ((b[0]-a[0])/d,(b[1]-a[1])/d) if d>0.1 else (0,0)

def point(a,b,t):
    return (a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t)

def relation(p,r):
    a,b=r[:2],r[2:4]; u=unit(a,b)
    return dot((p[0]-a[0],p[1]-a[1]),u),u

def road_good(r):
    return not r[4] and not r[5] and not r[7].startswith(("I-","US-","SH-","S-")) and not any(
        part in r[7] for part in ["Driveway","Parking","Connecting","Unnamed","Exit","Walkway"," to "])

def label(name):
    return " ".join(WORDS.get(w.upper(),w) if i or len(name.split())>2 else w for i,w in enumerate(name.split()))

def build(raw,official,limit):
    pack=json.loads(gzip.decompress(raw))
    routes={}
    index=defaultdict(list)
    rows=[row for tile in pack["roads"].values() for row in tile]
    for i,r in enumerate(rows):
        lo,hi=cell(min(r[0],r[2]),min(r[1],r[3])),cell(max(r[0],r[2]),max(r[1],r[3]))
        for x in range(lo[0],hi[0]+1):
            for z in range(lo[1],hi[1]+1): index[x,z].append(i)
        if road_good(r): routes[i]=normalize(r[7])
    old=fallback(raw)
    occupied=defaultdict(list)
    # Keep the authored West Main scene and legacy signs, but accept no duplicate
    # pole or ambiguous competing road-side placement within a model footprint.
    for x,z,*_ in old["fixtures"]:
        occupied[cell(x,z)].append((x,z))
    lights=[]
    official_matches=[]
    for object_id,x,z,name in official:
        pos=(x,z)
        if math.dist(pos,KEEP_PILOT)<125 or not name:
            continue
        same=normalize(name)
        near=set(neighbors(index,pos))
        possible=sorted((distance_to_road(pos,rows[i]),i) for i in near if routes.get(i)==same)
        for distance,i in possible[:2]:
            r=rows[i]
            d,u=relation(pos,r)
            w=r[6]
            length=math.dist(r[:2],r[2:4])
            if not (distance>w+0.55 and distance<w+3.7 and END_BUFFER_M<d<length-END_BUFFER_M):
                continue
            if any(distance_to_road(pos,rows[k])<rows[k][6]+0.54 for k in near if k!=i):
                continue
            n=(-u[1],u[0])
            toward=1 if dot((x-r[0],z-r[1]),n)>0 else -1
            official_matches.append((object_id,pos,tuple(v*toward for v in n),r[7]))
            break
    # Stable, location-first order. Keep roughly 35m spacing, not the full
    # engineering network; exact fixture presence/type is intentionally not imitated.
    for object_id,pos,n,route in sorted(official_matches,key=lambda p:(p[1][1],p[1][0],p[0])):
        if any(math.dist(pos,q)<SPACE_M for q in neighbors(occupied,pos)): continue
        occupied[cell(*pos)].append(pos)
        lights.append([round(pos[0],2),round(pos[1],2),round(n[0],5),round(n[1],5),route,object_id])
    # New street blades from both real names topology, excluding grade separation
    # and unclear quadrants. They are guide labels, not unverified legal controls.
    ends=defaultdict(list)
    for i,r in enumerate(rows):
        if i in routes:
            for j,k in ((0,2),(2,0)):
                ends[tuple(r[j:j+2])].append((i,unit(r[j:j+2],r[k:k+2])))
    sign_positions=defaultdict(list)
    for x,z,*_ in old["street_names"]:
        sign_positions[cell(x,z)].append((x,z))
    signs=[]
    for center,arms in sorted(ends.items()):
        if len(arms)!=4 or math.dist(center,KEEP_PILOT)<125 or any(math.dist(center,q)<70 for q in neighbors(sign_positions,center)): continue
        groups=defaultdict(list)
        for i,u in arms: groups[routes[i]].append((i,u))
        if len(groups)!=2 or any(len(v)!=2 or dot(v[0][1],v[1][1])>-.86 for v in groups.values()): continue
        (a,da),(b,db)=[group[0] for group in groups.values()]
        x,z=center
        det=da[0]*db[1]-da[1]*db[0]
        if abs(det)<0.86: continue
        for sa,sb in [(1,1),(-1,-1),(1,-1),(-1,1)]:
            wa=sa*(rows[a][6]+1.35)
            wb=sb*(rows[b][6]+1.35)
            p=(x+(wa*db[0]-da[0]*wb)/det,z+(wa*db[1]-da[1]*wb)/det)
            if any(distance_to_road(p,rows[i])<rows[i][6]+0.72 for i in neighbors(index,p)): continue
            if any(math.dist(p,q)<2 for q in neighbors(occupied,p)): continue
            if any(math.dist(p,q)<65 for q in neighbors(sign_positions,p)): continue
            names=[label(rows[k][7]) for k in (a,b)]
            if max(map(len,names))>23: continue
            signs.append([round(p[0],2),round(p[1],2),names[0],round(-math.atan2(da[1],da[0]),6),
                          names[1],round(-math.atan2(db[1],db[0]),6)])
            sign_positions[cell(*p)].append(p)
            break
    # Source-confirmed posted limits only. Never infer a posted speed from a
    # game roadway class, presence of paint or number in the road name.
    speed=[]
    if limit["road_pack_sha256"]==hashlib.sha256(raw).hexdigest():
        verified=limit["event_by_street_id"]
        ids_seen=set()
        for r in sorted(rows,key=lambda r:-math.dist(r[:2],r[2:4])):
            sid=r[9]
            if sid not in verified or sid in ids_seen or r[4]!=r[5] or r[8] not in ("FT","TF"): continue
            if math.dist(r[:2],r[2:4])<31: continue
            toward=unit(r[:2],r[2:4])
            if r[8]=="TF": toward=tuple(-v for v in toward)
            outward=(-toward[1],toward[0])
            x,z=point(r[:2],r[2:4],0.5)
            p=(x+outward[0]*(r[6]-0.20),z+outward[1]*(r[6]-0.20))
            if any(other!=r and distance_to_road(p,other)<other[6]+0.45 for other in (rows[i] for i in neighbors(index,p))): continue
            if any(math.dist(p,q)<2 for q in neighbors(occupied,p)): continue
            mph=int(limit["events"][verified[sid]]["mph"])
            speed.append([round(p[0],2),round(p[1],2),round(math.atan2(-toward[0],-toward[1]),6),mph,str(r[7]),sid,r[4]])
            ids_seen.add(sid)
    return lights,signs,speed

def render(raw,pts,limit):
    a,b,c=build(raw,pts,limit)
    rows=lambda rec:"\n".join("\t"+json.dumps(row,separators=(",",":"))+"," for row in rec)
    head=f'''## City-attributed lamp locations + strict road-name/posted-limit joins.
extends RefCounted
const SOURCE := "{SOURCE}"
const RETRIEVED := "{SNAPSHOT}"
const SOURCE_COUNT := {len(pts)}
const PACK_SHA256 := "{hashlib.sha256(raw).hexdigest()}"
'''
    return head+"const CITY_LIGHTS := [\n"+rows(a)+"\n]\nconst NAME_SIGNS := [\n"+rows(b)+"\n]\nconst POSTED_SIGNS := [\n"+rows(c)+"\n]\n",(len(a),len(b),len(c))

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("city_points",type=Path)
    parser.add_argument("--check",action="store_true")
    args=parser.parse_args()
    s,counts=render(PACK.read_bytes(),json.loads(args.city_points.read_text()),json.loads(POSTED.read_text()))
    if args.check:
        if CATALOG.read_text()!=s: raise SystemExit("stale civic roadside catalog")
    else: CATALOG.write_text(s)
    print("sampled City lamps / graph-derived signs / verified posted signs:",counts)
