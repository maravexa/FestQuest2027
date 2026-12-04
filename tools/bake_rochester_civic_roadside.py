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
from fetch_rochester_curb_points import SOURCE, NAMES

BASE=Path(__file__).resolve().parents[1]
PACK=BASE/"ff27/data/rochester/rochester.gis.gz"
WATERFRONT=BASE/"ff27/data/rochester/rochester-waterfront.gis.gz"
POSTED=BASE/"ff27/data/rochester/rochester-posted-limits.json"
CATALOG=BASE/"ff27/scripts/roads/rochester_civic_roadside_data.gd"
PRIORITY=BASE/"ff27/data/rochester/rochester-city-priority-ids.json"
SNAPSHOT="2026-12-04"
KEEP_PILOT=(-88.06,-285.06)
SPACE_M=28.0
END_BUFFER_M=5.0
# Match the lighting atlas's 64m pages and 26×26 baked footprint. Reserve
# additional atlas slots for separate West Main/bridge fixtures and gutters.
MAX_CITY_PAGES=3050
SHOTS={7644,7699,7756,7851,7881,7898,7991,24368,8188,8243,8267,8288,8347,8393,24427,24424,8463,24915}
SIDES={"E":(1,0),"W":(-1,0),"N":(0,-1),"S":(0,1)}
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

def footprint(pos,n):
    head=(pos[0]-n[0]*3.45,pos[1]-n[1]*3.45)
    # Pad for complete duplicate gutter samples and rounding at tile boundaries.
    radius=17.5+(64/24)+0.03
    a=cell(head[0]-radius,head[1]-radius)
    b=cell(head[0]+radius,head[1]+radius)
    return {(x,z) for x in range(a[0],b[0]+1) for z in range(a[1],b[1]+1)}

def city_name_index(records):
    result=defaultdict(list)
    for oid,full,legal in records:
        canonical=(legal or full).title()
        for key in {normalize(full), normalize(legal)}-{"", "None"}:
            result[key].append((oid,label(canonical)))
    # Do not guess between two official names that collapse to one alias.
    return {key: min(entries) for key,entries in result.items()
            if len({label for _,label in entries})==1}

def terrain_water(pos,polygons):
    x,z=pos
    for box,polygon in polygons:
        if not (box[0]<=x<=box[2] and box[1]<=z<=box[3]): continue
        hit=False
        for a,b in zip(polygon,polygon[1:]+polygon[:1]):
            if (a[1]>z)!=(b[1]>z) and x<(b[0]-a[0])*(z-a[1])/(b[1]-a[1])+a[0]:
                hit=not hit
        if hit:
            return True
    return False

def build(raw,official,limit,official_names=(),waterfront=None,stats=None,preferred=()):
    stats=stats if stats is not None else defaultdict(int)
    pack=json.loads(gzip.decompress(raw))
    digest=hashlib.sha256(raw).hexdigest()
    extra=json.loads(gzip.decompress(waterfront)) if waterfront else {}
    if extra and (extra["base_sha256"]!=digest or extra["epsg"]!=26918 or extra["format"]!=1):
        raise ValueError("waterfront base mismatch")
    polygons=[]
    for name,poly in extra.get("water",[]):
        if name not in ("Lake Ontario","Genesee River") or len(poly)<3:
            continue
        cols=list(zip(*poly))
        polygons.append(((min(cols[0]),min(cols[1]),max(cols[0]),max(cols[1])),poly))
    official_index=city_name_index(official_names)
    routes={}
    index=defaultdict(list)
    rows=[]; north=[]; seen=set()
    for pack_i,source in enumerate([pack,extra]):
        for tile in source.get("roads",{}).values():
            for row in tile:
                if tuple(row[:10]) in seen:
                    continue
                seen.add(tuple(row[:10]))
                rows.append(row)
                north.append(bool(pack_i))
    for i,r in enumerate(rows):
        lo,hi=cell(min(r[0],r[2]),min(r[1],r[3])),cell(max(r[0],r[2]),max(r[1],r[3]))
        for x in range(lo[0],hi[0]+1):
            for z in range(lo[1],hi[1]+1): index[x,z].append(i)
        if road_good(r): routes[i]=normalize(r[7])
    old=fallback(raw)
    occupied=defaultdict(list)
    pages=set()
    # Keep authored West Main and the legacy modeled sites, counted against
    # atlas footprint budget. Existing bridge fixtures fit in reserved pages.
    for x,z,nx,nz,*_ in old["fixtures"]:
        occupied[cell(x,z)].append((x,z))
        pages.update(footprint((x,z),(nx,nz)))
    lights=[]
    official_matches=[]
    for object_id,x,z,name,kind,recorded_side in official:
        if kind not in (None,"","P"):
            stats["non_pole_skipped"]+=1
            continue
        if not kind:
            stats["unknown_support_input"]+=1
        pos=(x,z)
        if math.dist(pos,KEEP_PILOT)<125 or not name or terrain_water(pos,polygons):
            continue
        same=normalize(name)
        near=set(neighbors(index,pos))
        possible=sorted((distance_to_road(pos,rows[i]),i) for i in near if routes.get(i)==same)
        for distance,i in possible[:3]:
            r=rows[i]
            d,u=relation(pos,r)
            w=r[6]
            length=math.dist(r[:2],r[2:4])
            if not (distance>w+0.55 and distance<w+5.2 and END_BUFFER_M<d<length-END_BUFFER_M):
                continue
            if any(distance_to_road(pos,rows[k])<rows[k][6]+0.56 for k in near if k!=i):
                continue
            n=(-u[1],u[0])
            toward=1 if dot((x-r[0],z-r[1]),n)>0 else -1
            n=tuple(v*toward for v in n)
            # Only veto an explicit contradiction. A near diagonal with a
            # cardinal assignment can still be physically on the correct side.
            if recorded_side in SIDES and dot(n,SIDES[recorded_side]) < -0.2:
                stats["side_conflicts"]+=1
                continue
            official_matches.append((object_id,pos,n,r[7],north[i],str(r[9]),kind=="P"))
            break
    stats["geometry_matched"]=len(official_matches)
    # Spread authorized locations across districts rather than exhausting
    # the atlas on the first dense part of the source feed. Retain shot IDs
    # only where they still satisfy all the stronger source/road guards.
    def coarse(p): return (math.floor(p[0]/384),math.floor(p[1]/384))
    districts=defaultdict(list)
    order=[]
    earlier=[]
    earlier_index=set(preferred)
    for m in sorted(official_matches,key=lambda p:(not p[6],p[1][1],p[1][0],p[0])):
        if m[0] in SHOTS:
            order.append(m)
        elif m[0] in earlier_index:
            earlier.append(m)
        else:
            districts[coarse(m[1])].append(m)
    order.extend(earlier)
    district_order=[]
    for i in range(max(map(len,districts.values()),default=0)):
        district_order.extend(bucket[i] for bucket in districts.values() if len(bucket)>i)
    # Give the original-grid boundary crossing meaningful coverage rather
    # than letting near-city competition consume every remaining page.
    far_coast=[m for m in district_order if m[4] and m[1][1]<-6200][:135]
    coastal_ids={m[0] for m in far_coast}
    order.extend(far_coast)
    order.extend(m for m in district_order if m[0] not in coastal_ids)
    for object_id,pos,n,route,from_waterfront,sid,is_pole in order:
        if any(math.dist(pos,q)<SPACE_M for q in neighbors(occupied,pos)):
            stats["spacing_skipped"]+=1
            continue
        needed=footprint(pos,n)
        if len(pages)+len(needed-pages)>MAX_CITY_PAGES:
            stats["page_budget_skipped"]+=1
            continue
        occupied[cell(*pos)].append(pos)
        pages.update(needed)
        lights.append([round(pos[0],2),round(pos[1],2),round(n[0],5),round(n[1],5),route,object_id,int(from_waterfront),sid,int(is_pole)])
    stats["estimated_ground_pages"]=len(pages)
    stats["retained_previous_city_points"]=sum(r[5] in earlier_index for r in lights)
    stats["waterfront_lamps"]=sum(r[6] for r in lights)
    stats["north_of_base_lamps"]=sum(bool(r[6]) and r[1]<-6200 for r in lights)
    stats["selected_pole_type_confirmed"]=sum(r[8] for r in lights)
    # Official names + safe topology yield GUIDE blades, not a survey of
    # sign hardware. Two-way T and cross intersections are explicit cases.
    ends=defaultdict(list)
    malformed=set()
    for i,r in enumerate(rows):
        if i not in routes or r[8] in ("TF","FT"):
            malformed.update((tuple(r[:2]),tuple(r[2:4])))
            continue
        for j,k in ((0,2),(2,0)):
            ends[tuple(r[j:j+2])].append((i,unit(r[j:j+2],r[k:k+2])))
    sign_positions=defaultdict(list)
    for x,z,*_ in old["street_names"]:
        sign_positions[cell(x,z)].append((x,z))
    signs=[]
    for center,arms in sorted(ends.items()):
        if center in malformed or len(arms) not in (3,4) or math.dist(center,KEEP_PILOT)<125:
            continue
        if any(math.dist(center,q)<48 for q in neighbors(sign_positions,center)):
            continue
        groups=defaultdict(list)
        for i,u in arms: groups[routes[i]].append((i,u))
        if len(groups)!=2 or sorted(map(len,groups.values())) not in ([1,2],[2,2]):
            continue
        if any(len(v)==2 and dot(v[0][1],v[1][1])>-.86 for v in groups.values()):
            continue
        if not all(k in official_index for k in groups):
            stats["unverified_name_junctions"]+=1
            continue
        (a,da),(b,db)=[group[0] for group in groups.values()]
        x,z=center
        det=da[0]*db[1]-da[1]*db[0]
        if abs(det)<0.73:
            continue
        for sa,sb in [(1,1),(-1,-1),(1,-1),(-1,1)]:
            wa=sa*(rows[a][6]+1.35)
            wb=sb*(rows[b][6]+1.35)
            p=(x+(wa*db[0]-da[0]*wb)/det,z+(wa*db[1]-da[1]*wb)/det)
            # At a T put the blade on an actual corner, not on the empty side
            # of the through road with no stem/pedestrian approach.
            singleton=next((v[0][1] for v in groups.values() if len(v)==1),None)
            if singleton and dot((p[0]-x,p[1]-z),singleton)<1.0:
                continue
            if any(distance_to_road(p,rows[i])<rows[i][6]+0.70 for i in neighbors(index,p)): continue
            if any(math.dist(p,q)<2 for q in neighbors(occupied,p)): continue
            if any(math.dist(p,q)<47 for q in neighbors(sign_positions,p)) or terrain_water(p,polygons): continue
            ida,na=official_index[routes[a]]
            idb,nb=official_index[routes[b]]
            if max(len(na),len(nb))>24:
                continue
            signs.append([round(p[0],2),round(p[1],2),na,round(-math.atan2(da[1],da[0]),6),
                          nb,round(-math.atan2(db[1],db[0]),6),ida,idb,int(north[a] or north[b])])
            sign_positions[cell(*p)].append(p)
            break
    stats["waterfront_blades"]=sum(r[8] for r in signs)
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

def render(raw,pts,limit,names,waterfront):
    stats=defaultdict(int)
    a,b,c=build(raw,pts,limit,names,waterfront,stats,json.loads(PRIORITY.read_text()))
    rows=lambda rec:"\n".join("\t"+json.dumps(row,separators=(",",":"))+"," for row in rec)
    head=f'''## City-attributed lamp locations + strict road-name/posted-limit joins.
extends RefCounted
const SOURCE := "{SOURCE}"
const NAMES_SOURCE := "{NAMES}"
const WATERFRONT_SHA256 := "{hashlib.sha256(waterfront).hexdigest()}"
const CITY_NAME_ROWS := {len(names)}
const BAKE_STATS := {json.dumps(dict(sorted(stats.items())),separators=(",",":"))}
const RETRIEVED := "{SNAPSHOT}"
const SOURCE_COUNT := {len(pts)}
const PACK_SHA256 := "{hashlib.sha256(raw).hexdigest()}"
'''
    return head+"const CITY_LIGHTS := [\n"+rows(a)+"\n]\nconst NAME_SIGNS := [\n"+rows(b)+"\n]\nconst POSTED_SIGNS := [\n"+rows(c)+"\n]\n",(len(a),len(b),len(c),dict(stats))

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("city_points",type=Path)
    parser.add_argument("--names",required=True,type=Path)
    parser.add_argument("--check",action="store_true")
    args=parser.parse_args()
    s,counts=render(PACK.read_bytes(),json.loads(args.city_points.read_text()),json.loads(POSTED.read_text()),json.loads(args.names.read_text()),WATERFRONT.read_bytes())
    if args.check:
        if CATALOG.read_text()!=s: raise SystemExit("stale civic roadside catalog")
    else: CATALOG.write_text(s)
    print("sampled City lamps / graph-derived signs / verified posted signs:",counts)
