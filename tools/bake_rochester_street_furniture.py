#!/usr/bin/env python3
"""Bake *illustrative* curb fixtures using only the game's bundled NYS street pack.

Never infer a light, number, lane direction or speed sign from a route shield.
No network, geocoder, survey inference or runtime full-network scan.
"""
import argparse
import collections
import gzip
import hashlib
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PACK = ROOT / "ff27/data/rochester/rochester.gis.gz"
OUT = ROOT / "ff27/data/rochester/rochester-curb-fixtures.json"
CORRIDORS = frozenset(("East Main Street", "South Avenue", "State Street", "University Avenue",
                       "Park Avenue", "South Clinton Avenue", "Broadway", "South Fitzhugh Street"))
CELL = 64


def cell(x, z):
    return (math.floor(x/CELL), math.floor(z/CELL))


def neighbors(index, point):
    x, z = cell(*point)
    return (value for u in range(x-1, x+2) for v in range(z-1, z+2)
            for value in index.get((u,v), []))


def distance_to_road(p, row):
    x,z,xx,zz = row[:4]
    dx,dz = xx-x, zz-z
    t = max(0,min(1,((p[0]-x)*dx + (p[1]-z)*dz)/max(dx*dx+dz*dz, 1e-8)))
    return math.hypot(x+t*dx-p[0],z+t*dz-p[1])


def bake(raw):
    rows = [row for tile in json.loads(gzip.decompress(raw))["roads"].values() for row in tile]
    segments = collections.defaultdict(list)
    for i,r in enumerate(rows):
        lo,hi = cell(min(r[0],r[2]),min(r[1],r[3])),cell(max(r[0],r[2]),max(r[1],r[3]))
        for x in range(lo[0],hi[0]+1):
            for z in range(lo[1],hi[1]+1):
                segments[x,z].append(i)
    placed = collections.defaultdict(list)
    output = []
    for idx,r in sorted(enumerate(rows),key=lambda pair: tuple(pair[1])):
        x,z,xx,zz,lv0,lv1,w,name = r[:8]
        if name not in CORRIDORS or lv0 or lv1 or not 2.5 <= w <= 9: continue
        dx,dz = xx-x,zz-z
        length = math.hypot(dx,dz)
        if length < 35: continue
        ux,uz = dx/length,dz/length
        # Stable curb, independent of source digitization direction.
        side = 1 if dx > 0 or (dx == 0 and dz > 0) else -1
        nx,nz = -uz*side,ux*side
        count = max(1,int((length-16)//36))
        for j in range(count):
            t = (j+0.5)/count
            cx,cz = x+t*dx,z+t*dz
            base = (cx+nx*(w+1.05),cz+nz*(w+1.05))
            if math.hypot(cx,cz)>3200 or math.dist(base,(-88,-285))<125: continue
            if any(math.dist(base,q)<28 for q in neighbors(placed,base)): continue
            # Exclude junction mouths, ramps and stacked crossings even if another
            # deck is physically above this one. Never place a post in other asphalt.
            if any(i != idx and distance_to_road(base,rows[i]) < rows[i][6]+3.1
                   for i in set(neighbors(segments,base))): continue
            placed[cell(*base)].append(base)
            output.append([round(base[0],2),round(base[1],2),round(nx,5),round(nz,5),name])
    # Street-name signs need a true level-matched node with two opposing pairs,
    # not two polylines crossing in projection (e.g. an overpass). Pick a
    # corner that leaves both full road envelopes plus 1 m unobstructed.
    ends = collections.defaultdict(list)
    for i,r in enumerate(rows):
        for n,m in ((0,2),(2,0)):
            length = math.dist(r[n:n+2],r[m:m+2])
            if length > 0.1:
                ends[tuple(r[n:n+2])].append((i,((r[m]-r[n])/length,(r[m+1]-r[n+1])/length)))
    signs = []
    sign_places = collections.defaultdict(list)
    words = {"Street":"St","Road":"Rd","Avenue":"Ave","Boulevard":"Blvd","Lane":"Ln",
             "North":"N","South":"S","East":"E","West":"W","Drive":"Dr"}
    for (x,z),arms in sorted(ends.items()):
        if len(arms)!=4 or math.hypot(x,z)>3200 or math.dist((x,z),(-88,-285))<120: continue
        routes=collections.defaultdict(list)
        for i,d in arms:
            routes[rows[i][7]].append((i,d))
        if len(routes)!=2 or not (routes.keys() & CORRIDORS): continue
        if not all(len(v)==2 and sum(a*b for a,b in zip(v[0][1],v[1][1])) < -0.91 for v in routes.values()): continue
        if any(not all(w.isalpha() for w in name.split()) or any(k in name for k in ("Unnamed","Walkway","Driveway","Connecting","Parking","Highway","Interstate"," to ")) for name in routes): continue
        if any(rows[i][4] or rows[i][5] for i,d in arms): continue
        pair=[a[0] for a in routes.values()]
        (ia,(ax,az)),(ib,(bx,bz))=pair
        if abs(ax*bx+az*bz)>0.4: continue
        # Solve two offset lines at their intersection; test all four corners.
        for sa,sb in ((1,1),(1,-1),(-1,1),(-1,-1)):
            wa,wb=sa*(rows[ia][6]+1.05),sb*(rows[ib][6]+1.05)
            det=ax*bz-az*bx
            point=(x+(wa*bx-ax*wb)/det, z+(wa*bz-az*wb)/det)
            if min(distance_to_road(point,rows[i])-rows[i][6] for i in set(neighbors(segments,point))) < 0.78: continue
            if any(math.dist(point,q)<2 for q in neighbors(placed,point)): continue
            if any(math.dist(point,q)<60 for q in neighbors(sign_places,point)): continue
            names=[" ".join(w if j==0 and len(n.split())==2 else words.get(w,w)
                            for j,w in enumerate(n.split())) for n in routes]
            if max(map(len,names))>23: continue
            signs.append([round(point[0],2),round(point[1],2),names[0],round(-math.atan2(az,ax),6),
                          names[1],round(-math.atan2(bz,bx),6)])
            sign_places[cell(*point)].append(point)
            break
    return {"source_sha256":hashlib.sha256(raw).hexdigest(),"format":1,
            "placement":"illustrative, not surveyed","fixtures":output,"street_names":signs}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check",action="store_true")
    args = parser.parse_args()
    result = bake(PACK.read_bytes())
    serialized = json.dumps(result, separators=(",",":"),ensure_ascii=False)+"\n"
    if args.check:
        if OUT.read_text() != serialized: raise SystemExit("stale curb fixture manifest")
    else:
        OUT.write_text(serialized)
    print(len(result["street_names"]),"graph-derived name signs;",len(result["fixtures"]),"illustrative fixtures:",dict(collections.Counter(f[-1] for f in result["fixtures"])))
