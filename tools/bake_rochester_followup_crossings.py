#!/usr/bin/env python3
"""Restore three source-identified crossings without sampling the obstruction as a deck.

The source cache contains only local station observations and the four missing
NYS Streets features. Deck and lower road are deliberately independent at
the same airport XY; the NYS Z levels are navigation identities, not metres.
Pass locally exported exact native road rows/end elevations as the baseline.
"""
import argparse
from bisect import bisect_left
from collections import defaultdict
import gzip
import hashlib
import json
import math
from pathlib import Path
from build_rochester_slice import E0, N0, tile_segment

ROOT = Path(__file__).resolve().parents[1]
DIR = ROOT / "ff27/data/rochester"
CACHE = ROOT / "tools/data/rochester-followup-crossings-source.json.gz"
ROADS = DIR / "rochester-airport-public-roads.json.gz"
PROFILES = DIR / "rochester-followup-crossings.json.gz"
STREETS_IDS = ("437638595", "437638494", "437638551", "442397607")
BIN_URL = "https://gis.dot.ny.gov/hostingny/rest/services/Asset/NYSDOT_Structures/FeatureServer/0"
EPT_URL = "https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/ept.json"


def pack(doc):
    return gzip.compress(json.dumps(doc, separators=(",", ":"), sort_keys=True).encode(), mtime=0)


def airport_roads(cache):
    tiles = defaultdict(list)
    metadata = {}
    for fid in STREETS_IDS:
        a, paths = cache["streets"][fid]
        assert a["FCC"] == "A30" and a["OneWay"] == "TF"
        metadata[fid] = [a["FCC"], a["JURISDICTION"], "collector", 1]
        for line in paths:
            dist = [math.dist(a, b) for a, b in zip(line, line[1:])]
            u = 0.0
            f, t = a["FromZlev"] or 0, a["ToZlev"] or 0
            for a_, b_, length in zip(line, line[1:], dist):
                ft = f+(t-f)*u/sum(dist)
                u += length
                tt = f+(t-f)*u/sum(dist)
                for tile, row in tile_segment(a_[0]-E0, N0-a_[1], b_[0]-E0, N0-b_[1],
                                               (ft, tt, 4.2, a["CompleteStreetName"], a["OneWay"], fid)):
                    tiles[tile].append(row)
    parents = {k:hashlib.sha256((DIR/k).read_bytes()).hexdigest()
               for k in ("rochester.gis.gz", "rochester-waterfront.gis.gz")}
    return {"version":1, "crs":26918, "parents":parents, "roads":dict(tiles),
            "new_rows":sum(map(len,tiles.values())), "profiles":metadata}


def lerp(a, b, t):
    return a+(b-a)*t


def center(r, t):
    return tuple(lerp(r[i], r[i+2], t) for i in (0, 1))


def station(r, xy):
    d = (r[2]-r[0], r[3]-r[1])
    t = min(1, max(0, sum((p-q)*dx for p,q,dx in zip(xy,r,d))/sum(dx*dx for dx in d)))
    return t, math.dist(center(r,t),xy)


def smoothstep(u):
    u = max(0.,min(1.,u))
    return u*u*(3.-2.*u)


def port(r, flip):
    return tuple(r[2:4] if flip else r[:2]) + (r[5 if flip else 4],)


def curve(samples):
    """Interpolate real accepted elevations; combine co-located returns once."""
    grouped=defaultdict(list)
    for d,y in samples:
        grouped[round(d,3)].append(y)
    xy=sorted((d,sum(ys)/len(ys)) for d,ys in grouped.items())
    xs=[d for d,_ in xy]
    if len(xs)<2:
        raise ValueError("not enough survey.")
    def at(d):
        j=max(1,min(bisect_left(xs,d),len(xs)-1))
        x,y=xy[j-1]
        xx,yy=xy[j]
        return lerp(y,yy,(d-x)/(xx-x))
    return at


def profiles(base, cache, extension):
    """Bake independent one-metre-ish stations tied to verified neighbouring ports."""
    result=[];meta={}
    def route_rows(bin_, name, begin, end):
        return [(r,ys) for r,ys in base[bin_] if r[7]==name and begin<=min(r[0],r[2])<=max(r[0],r[2])<=end]
    def native(bin_, point):
        matches=[ys[e] for r,ys in base[bin_] for e in (0,-1) if port(r,e==-1)==point]
        if not matches or max(matches)-min(matches)>1:
            raise ValueError((bin_,"missing/unequal existing port",point,matches))
        return matches[0]*.001
    def tied(raw, ties):
        def at(d):
            return raw(d)+sum((y-raw(s))*(1-smoothstep(abs(d-s)/run)) for s,y,run in ties)
        return at
    def emit(id_, label, rows, chain, at, lifted, n_deck, source):
        edges=[]
        peak=0.
        for r,(s0,s1) in zip(rows,chain):
            count=max(1,math.ceil(math.dist(r[:2],r[2:4])/1.25))
            ys=[round(at(lerp(s0,s1,i/count))*1000) for i in range(count+1)]
            peak=max(peak,max(abs(b-a) for a,b in zip(ys,ys[1:]))*.1*count/math.dist(r[:2],r[2:4]))
            limits=[]
            for lo,hi in ((-math.inf,lifted[0]),(lifted[1],math.inf)) if lifted else ((-math.inf,math.inf),):
                lo=max(lo,min(s0,s1));hi=min(hi,max(s0,s1))
                if hi>lo:
                    limits.append(sorted(((lo-s0)/(s1-s0),(hi-s0)/(s1-s0))))
            edges.append([[*r[:6],r[7],r[9]],0,1,ys,limits])
        if peak>7.2:
            raise ValueError((id_,"unsupported abrupt grade",peak))
        result.append([id_,label,edges])
        meta[id_]={"status":label,"deck_stations":n_deck,"source":source,
                   "row_count":len(edges),"max_section_grade_percent":round(peak,3),
                   "start_end_station_m":[round(min(min(t) for t in chain),2),round(max(max(t) for t in chain),2)]}

    for id_,name,lo,hi,span,controls in (
        ("2211250","Court Street",148.29,434.01,(218.2,374.),(66,34)),
        ("4443340","S-33A",-4399.12,-4314.63,(-4378.5,-4328.),(18,11)),
    ):
        native_rows=route_rows(id_,name,lo,hi)
        rs=[r for r,_ in native_rows]
        deck_hi=374. if id_=="2211250" else -4329.
        deck=[m for m in cache["site_deck"][id_] if lo-3<=m[1]<=deck_hi and min(station(r,m[1:3])[1] for r in rs)<.55]
        deck_lo=min(m[1] for m in deck)
        deck_hi=max(m[1] for m in deck)
        ground=[m for m in cache["site_ground"][id_] if lo-1<=m[1]<=hi+1 and (m[1]<deck_lo or m[1]>deck_hi)
                and min(station(r,m[1:3])[1] for r in rs)<1.05
                and not (id_=="2211250" and 255.<m[1]<deck_lo)]
        raw=curve([(m[1],m[4]) for m in ground+deck])
        ties=[]
        for x,run in zip((lo,hi),controls):
            point=next(port(r,e) for r in rs for e in (False,True) if port(r,e)[0]==x)
            ties.append((x,native(id_,point),run))
        emit(id_,"class17",rs,[(r[0],r[2]) for r in rs],tied(raw,ties),span,len(deck),"NYSDOT BIN + USGS 3DEP")
    
    bid="3368180"
    north=[r for ar in extension["roads"].values() for r in ar]
    original=[r for r,_ in base[bid] if r[7]=="East Entrance Road" and max(r[1],r[3])<=2355.78]
    # Traverse the exact same-level ports. Walk south -> east, the reverse of
    # one-way traffic on this connector. This is stationing, not lane direction.
    start=(-4970.89,2355.78,0.);end=(-4627.42,2311.17,0.)
    p=start;rs=[];chain=[];dist=0.
    edges={port(r,r[8]=="FT") : r for r in original+north}
    seen=set()
    while p!=end:
        if p in seen or p not in edges:
            raise ValueError(("Airport feeder is not one continuous one-way chain",p))
        seen.add(p);r=edges[p];rs.append(r)
        step=math.dist(r[:2],r[2:4]);flip=r[8]=="FT";p=port(r,not flip)
        chain.append((dist+step,dist) if flip else (dist,dist+step));dist+=step
    def locate(m):
        _,x,z,*_=m
        err,s=min((error,lerp(s0,s1,t)) for r,(s0,s1) in zip(rs,chain) for t,error in (station(r,(x,z)),))
        return s if err<.9 else math.nan
    deck=[(s,m[4]) for m in cache["airport_deck"]["upper"] if math.isfinite(s:=locate(m))]
    deck_start=min(s for s,y in deck);deck_end=max(s for s,y in deck)
    ground=[(s,m[4]) for m in cache["airport_ground"]["upper"] if math.isfinite(s:=locate(m))
            and not deck_start<=s<=deck_end]
    raw=curve(ground+deck)
    upper=tied(raw,[(0.,native(bid,start),18.),(dist,native(bid,end),27.)])
    emit(bid,"class17",rs,chain,upper,(deck_start-1.,deck_end+1.),len({round(s,2) for s,_ in deck}),
         "Monroe County airport access over Brooks Avenue; NYSDOT BIN and USGS 3DEP")

    # Class-2 from above the neighbouring railroad surfaces reaches 172 m
    # even at lower-road XY. Reject those returns based on the measured
    # lower-road portal elevations; interpolate the under-track blind span.
    low_start,low_end=-5120.,-4887.5
    low=[r for r,_ in route_rows(bid,"S-204",low_start,low_end)]
    west=next(port(r,j) for r in low for j in (False,True) if port(r,j)[0]==low_start)
    east=next(port(r,j) for r in low for j in (False,True) if port(r,j)[0]==low_end)
    lower=[(x,y) for _,x,z,n,y,w in cache["airport_ground"]["lower"]
           if low_start-4<=x<=low_end+6 and (not -5013.<=x<=-4976. or y<165.8)
           and (not -4965.<=x<=-4948. or y<166.5)]
    fitted=tied(curve(lower),[(low_start,native(bid,west),150.),(low_end,native(bid,east),116.)])
    emit(bid+":brooks","class2_lower_road",low,[(r[0],r[2]) for r in low],fitted,None,0,
         "USGS 3DEP class 2 independent lower pavement; rail tunnel gaps interpolated")
    return {"schema":1,"profiles":result,"inventory":meta}


def freeze_from(directory):
    def source(name):
        return json.loads(gzip.decompress((directory/name).read_bytes()))["observations"]
    official=json.loads((directory/"structures.json").read_text())
    doc=dict(structures=official["features"],
             street_source="https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5",
             structure_source=BIN_URL,lidar_source=EPT_URL,
             streets={k:v for k,v in json.loads((directory/"airport-streets.json").read_text()).items() if k in STREETS_IDS},
             site_deck={k:v for k,v in source("class17.json.gz").items() if k!="3368180"},
             site_ground={k:v for k,v in source("class2.json.gz").items() if k!="3368180"},
             airport_deck=source("airport17.json.gz"),airport_ground=source("airport2.json.gz"))
    CACHE.write_bytes(pack(doc))


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("baseline",type=Path)
    p.add_argument("--freeze-from",type=Path)
    p.add_argument("--check",action="store_true")
    a=p.parse_args()
    if a.freeze_from:freeze_from(a.freeze_from)
    cache=json.loads(gzip.decompress(CACHE.read_bytes()))
    extension=airport_roads(cache)
    doc=profiles(json.loads(a.baseline.read_text()),cache,extension)
    for path,payload in ((ROADS,extension),(PROFILES,doc)):
        raw=pack(payload)
        if a.check:
            if path.read_bytes()!=raw:raise SystemExit(f"bake differs: {path}")
        else:path.write_bytes(raw)
    print(json.dumps(doc["inventory"],indent=2))
    print("supplemental exact NYS rows:",extension["new_rows"])

if __name__=="__main__":
    main()
