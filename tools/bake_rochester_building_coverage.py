#!/usr/bin/env python3
"""Clip CDLA Microsoft GeoJSONL footprint tiles into a compact Rochester game kit."""
import argparse
import collections
import gzip
import hashlib
import json
import math
from pathlib import Path

TILE = 256
BIN = 64
LIMIT = 60
ROAD_BUFFER = 4.65
E0, N0 = 287550, 4781100
# Bounds are X west/east and Z north/south in the actual GIS pack.
BOUNDS = (-9216, -13312, 9216, 6144)
GAME_AREAS = (
    ("Center City", (-440,-1200,1100,120), 2),
    ("Neighborhood of the Arts", (1750,-1170,2990,-250), 1),
    ("Railroad service pocket", (1930,-1205,2075,-995), 3),
    ("Public Market / frontage", (1200,-1530,2250,-675), 1),
    ("Lyell / industrial corridor", (-3220,-1520,-2590,-440), 3),
    ("Charlotte port", (-180,-11650,1500,-10600), 1),
    ("Lake Avenue mixed corridor", (-420,-10530,330,-4750), 1),
    ("Park / Oxford", (1820,175,3020,850), 0),
    ("Corn Hill", (-625,-50,170,1050), 0),
    ("South Wedge mixed frontage", (950,700,2050,1950), 1),
    ("Clifford / north neighborhoods", (500,-4450,2750,-2550), 0),
)


def project(lon, lat):
    """Snyder transverse Mercator on GRS80, UTM 18N, no epoch adjustment."""
    a = 6378137.0
    f = 1.0 / 298.257222101
    e2 = f * (2-f)
    ep2 = e2 / (1-e2)
    phi = math.radians(lat)
    sf, cf = math.sin(phi), math.cos(phi)
    n = a/math.sqrt(1-e2*sf*sf)
    t, c, u = math.tan(phi)**2, ep2*cf*cf, cf*math.radians(lon+75)
    e4, e6 = e2*e2, e2**3
    m = a*((1-e2/4-3*e4/64-5*e6/256)*phi
           -(3*e2/8+3*e4/32+45*e6/1024)*math.sin(2*phi)
           +(15*e4/256+45*e6/1024)*math.sin(4*phi)-35*e6/3072*math.sin(6*phi))
    e = 500000+0.9996*n*(u+(1-t+c)*u**3/6+(5-18*t+t*t+72*c-58*ep2)*u**5/120)
    north=0.9996*(m+n*math.tan(phi)*(u*u/2+(5-t+9*c+4*c*c)*u**4/24
                        +(61-58*t+t*t+600*c-330*ep2)*u**6/720))
    return e-E0,N0-north


def polygon_area(p):
    return abs(sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(p,p[1:]+p[:1])))*0.5


def minimum_box(poly):
    best=None
    for a,b in zip(poly,poly[1:]+poly[:1]):
        length=math.dist(a,b)
        if length<0.10:
            continue
        u=((b[0]-a[0])/length,(b[1]-a[1])/length)
        v=(-u[1],u[0])
        xx=[p[0]*u[0]+p[1]*u[1] for p in poly]
        zz=[p[0]*v[0]+p[1]*v[1] for p in poly]
        w,d=max(xx)-min(xx),max(zz)-min(zz)
        score=w*d
        if best is None or score<best[0]-1e-7:
            mid=(max(xx)+min(xx))*0.5
            side=(max(zz)+min(zz))*0.5
            cx,cz=mid*u[0]+side*v[0],mid*u[1]+side*v[1]
            if d>w:
                w,d=d,w
                u=v
            best=(score,cx,cz,w,d,math.atan2(-u[1],u[0])%math.pi)
    return best


def box_points(x,z,w,d,yaw):
    c,s=math.cos(yaw),math.sin(yaw)
    return tuple((x+c*i+s*j,z-s*i+c*j) for i,j in
                 ((-w/2,-d/2),(w/2,-d/2),(w/2,d/2),(-w/2,d/2)))


def bounds(pts):
    return min(p[0] for p in pts),min(p[1] for p in pts),max(p[0] for p in pts),max(p[1] for p in pts)


def bins(b):
    x0,z0,x1,z1=b
    for x in range(math.floor(x0/BIN),math.floor(x1/BIN)+1):
        for z in range(math.floor(z0/BIN),math.floor(z1/BIN)+1):
            yield x,z


def inside(p,b):
    return b[0]<=p[0]<b[2] and b[1]<=p[1]<b[3]


def abuts(a,b):
    return a[0]<b[2] and a[1]<b[3] and a[2]>b[0] and a[3]>b[1]


def dot(p,q):
    return p[0]*q[0]+p[1]*q[1]


def polys_touch(a,b):
    for p in (a,b):
        for i in range(len(p)):
            x,z=p[i]
            px,pz=p[(i+1)%len(p)]
            axis=(z-pz,px-x)
            da,db=[dot(k,axis) for k in a],[dot(k,axis) for k in b]
            if max(da)<min(db) or max(db)<min(da):
                return False
    return True


def water_contains(p,poly):
    x,y=p
    inside_area=False
    for (x0,y0),(x1,y1) in zip(poly,poly[1:]+poly[:1]):
        if (y0>y)!=(y1>y) and x < (x1-x0)*(y-y0)/(y1-y0)+x0:
            inside_area=not inside_area
    return inside_area


def cut_rect(a,b,x,z,w,d,yaw,r):
    """Conservative oriented-road capsule rejection via a radius-expanded OBB."""
    l0,l1=-w*0.5-r,w*0.5+r
    k0,k1=-d*0.5-r,d*0.5+r
    co,si=math.cos(yaw),math.sin(yaw)
    def local(p):
        u,v=p[0]-x,p[1]-z
        return co*u-si*v,si*u+co*v
    p,q=local(a),local(b)
    low,high=0.0,1.0
    for aa,bb,mn,mx in [(p[0],q[0],l0,l1),(p[1],q[1],k0,k1)]:
        if abs(bb-aa)<1e-8:
            if aa<mn or aa>mx:return False
        else:
            t0,t1=sorted(((mn-aa)/(bb-aa),(mx-aa)/(bb-aa)))
            low,high=max(low,t0),min(high,t1)
            if low>high:return False
    return True


def load_streets(base,north):
    rd=collections.defaultdict(list);wa=[]
    for path in (base,north):
        document=json.loads(gzip.decompress(path.read_bytes()))
        for rows in document["roads"].values():
            for row in rows:
                a,b=(float(row[0]),float(row[1])),(float(row[2]),float(row[3]))
                r=float(row[6])+ROAD_BUFFER
                box=(min(a[0],b[0])-r,min(a[1],b[1])-r,max(a[0],b[0])+r,max(a[1],b[1])+r)
                datum=(a,b,r,box,max(float(row[4]),float(row[5]))>0.0)
                for key in bins(box):rd[key].append(datum)
        for _,poly in document.get("water",[]):
            wa.append((bounds(poly),poly))
    return rd,wa


def bake(paths,roads,water):
    digest={}
    outcome=collections.Counter()
    records=[]
    zone_source=collections.Counter()
    for path in sorted(paths):
        digest[path.name]=hashlib.sha256(path.read_bytes()).hexdigest()
        with gzip.open(path,'rt') as f:
            for l in f:
                try:
                    item=json.loads(l)
                    geom=item["geometry"]
                    if geom["type"] not in ("Polygon","MultiPolygon"):
                        continue
                    polys=geom["coordinates"] if geom["type"]=="MultiPolygon" else [geom["coordinates"]]
                    prop=item.get("properties",{})
                    for rings in polys:
                        geo=rings[0]
                        lon,lat=geo[0][:2]
                        if not(-77.80<=lon<=-77.45 and 43.02<=lat<=43.34):
                            continue
                        if len(geo)<4 or len(geo)>220:
                            outcome["invalid"]+=1
                            continue
                        poly=[project(*pt[:2]) for pt in geo]
                        if not inside(poly[0],BOUNDS):
                            continue
                        area=polygon_area(poly)
                        outcome["source_footprints"]+=1
                        fit=minimum_box(poly)
                        if not fit or area<26 or area>22000:
                            outcome["outlier_or_accessory"]+=1
                            continue
                        box_area,x,z,w,d,yaw=fit
                        if not inside((x,z),BOUNDS) or d<4.0 or w>85 or d>65 or area/box_area<0.58:
                            outcome["non_buildable_shell"]+=1
                            continue
                        # Marginal ML extents and datum differences must not expand hulls over streets.
                        factor=0.93 if area/box_area>0.86 else 0.83
                        w,d=max(3.8,w*factor),max(3.8,d*factor)
                        p=box_points(x,z,w,d,yaw)
                        b=bounds(p)
                        zone,style=next(((n,s) for n,b_,s in GAME_AREAS if inside((x,z),b_)),("Other mapped neighborhoods",0))
                        zone_source[zone]+=1
                        seed=int.from_bytes(hashlib.blake2s(f"{x:.1f},{z:.1f},{w:.1f},{d:.1f}".encode(),digest_size=4).digest(),'little')%65521
                        touched=False
                        for k in bins(b):
                            for r in roads.get(k,()):
                                if abuts(b,r[3]) and cut_rect(r[0],r[1],x,z,w,d,yaw,r[2]):
                                    outcome["bridge_clearance" if r[4] else "street_or_walk_clearance"]+=1
                                    touched=True
                                    break
                            if touched:break
                        if touched:continue
                        if any(abuts(b,wb) and any(water_contains(pt,poly_) for pt in ((x,z),*p)) for wb,poly_ in water):
                            outcome["water"]+=1
                            continue
                        if style==0 and area>590:style=1
                        elif style==1 and area<165:style=0
                        elif style==2 and area<160:style=0
                        elif style==3 and area<200:style=0
                        min_h,maximum,fallback=[(4.6,10.8,7.3),(5.8,20,9.5),(7.5,46,15.4),(5.5,18,8.3)][style]
                        # Dataset heights are estimates. Keep a believable game-scale range.
                        h=prop.get("height")
                        if not isinstance(h,(int,float)) or not math.isfinite(h) or h<1 or h>130:
                            h=fallback+(seed%101/100-0.5)*2.6
                            outcome["missing_height_estimates"]+=1
                        h=max(min_h,min(maximum,h))
                        row=[round(x,2),round(z,2),round(w,2),round(d,2),round(yaw,5),round(h,2),style,seed]
                        tile=math.floor(x/TILE),math.floor(z/TILE)
                        micro=math.floor(x/BIN),math.floor(z/BIN)
                        records.append((tile,micro,row,b,p,zone))
                except (ValueError,TypeError,IndexError,KeyError,ZeroDivisionError):
                    outcome["malformed"]+=1
    accepted=collections.defaultdict(list)
    occupancy=collections.defaultdict(list)
    spread=collections.Counter()
    by_zone=collections.Counter()
    # Respect overlapping source polygons. Spread the per-tile cap spatially
    # using round-robin occupancy among the sixteen 64m subblocks.
    candidates=collections.defaultdict(list)
    for item in records:
        candidates[item[1]].append(item)
    ordered=[]
    for micro,items in sorted(candidates.items()):
        items.sort(key=lambda i:(-round(i[2][2]*i[2][3],1),i[2][-1],i[2][:2]))
        ordered.extend((i,item) for i,item in enumerate(items))
    for rank,(tile,micro,row,b,p,zone) in sorted(ordered,key=lambda x:(x[0],x[1][0],x[1][1],x[1][2][-1])):
        if len(accepted[tile])>=LIMIT:
            outcome["tile_limited"]+=1
            continue
        keys=list(bins(b))
        if any(abuts(b,ob) and polys_touch(p,op) for k in keys for ob,op in occupancy[k]):
            outcome["duplicate_or_touching"]+=1
            continue
        for k in keys:occupancy[k].append((b,p))
        accepted[tile].append(row);by_zone[zone]+=1;spread[row[6]]+=1
    return {"format":1,"epsg":26918,"origin":[E0,N0],"bounds":BOUNDS,"tile_limit":LIMIT,
        "source_sha256":digest,"tiles":{f"{u},{v}":sorted(rows,key=lambda r:r[-1]) for (u,v),rows in sorted(accepted.items()) if rows},
        "report":{"bake_outcomes":outcome,"source_shapes_by_area":zone_source,"accepted_by_area":by_zone,
                  "accepted_by_style":spread,"accepted_shells":sum(map(len,accepted.values()))}}


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("tiles",type=Path,nargs="+")
    p.add_argument("--out",required=True,type=Path)
    p.add_argument("--roads",type=Path,default=Path("ff27/data/rochester/rochester.gis.gz"))
    p.add_argument("--waterfront",type=Path,default=Path("ff27/data/rochester/rochester-waterfront.gis.gz"))
    p.add_argument("--license",type=Path,default=Path("ff27/data/rochester/ROCHESTER_BUILDING_DATA_LICENSE.txt"))
    args=p.parse_args()
    d=bake(args.tiles,*load_streets(args.roads,args.waterfront))
    d["license"]={"id":"CDLA-Permissive-2.0","provider":"Microsoft Global ML Building Footprints 2026-11-12","text":args.license.read_text()}
    args.out.write_bytes(gzip.compress(json.dumps(d,separators=(",",":"),sort_keys=True).encode(),compresslevel=8,mtime=0))
    print(json.dumps(d["report"],indent=2))
    print(len(d["tiles"]),"occupied 256m tiles; asset bytes",args.out.stat().st_size)
    print("SHA-256",hashlib.sha256(args.out.read_bytes()).hexdigest())


if __name__=="__main__":
    main()
