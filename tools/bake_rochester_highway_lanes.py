#!/usr/bin/env python3
"""Bind public RIS directional lane and width facts to exact shipped GIS rows.

Computes an offline, source-keyed atlas with no copied RIS centerline geometry
at runtime. Use --fetch for the bounded public export; keep the source JSON for
a reproducible --check because the upstream inventory can be updated.
"""
import argparse
import collections
import gzip
import hashlib
import json
import math
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "ff27/data/rochester"
TARGET = DATA / "rochester_highway_lane_records.gd"
URL = "https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayData/MapServer/0"
ROUTES = {"I-390","I-490","I-590","S-390","S-590"}
ORIGIN_E, ORIGIN_N = 287550, 4781100
METRES_FOOT = .3048
CELL = 48.0
MAX_MATCH_M = 11.0
OUT_FIELDS = ",".join((
    "OBJECTID","Route_ID","Route_Signing","Route_Number","Direction",
    "Travel_Lanes_Pr_Dir","Travel_Lanes_NonPr_Dir","Travel_Lane_Width_Pr_Dir",
    "Travel_Lane_Width_NonPr_Dir","Shoulder_Width_Rght_Pr_Dir",
    "Shoulder_Width_Rght_NonPr_Dir","Shoulder_Width_Left_Pr_Dir",
    "Shoulder_Width_Left_NonPr_Dir","From_Measure","To_Measure",
))


def fetch(target):
    q = urlencode(dict(
        f="json",where="Route_Number IN ('390','490','590') AND Roadway_Type='Route'",
        geometry="278300,4774800,296880,4794625",geometryType="esriGeometryEnvelope",
        inSR=26918,outSR=26918,spatialRel="esriSpatialRelIntersects",
        resultRecordCount=1500,outFields=OUT_FIELDS,returnGeometry="true",
        returnM="false",returnZ="false",
    ))
    with urlopen(URL+"/query?"+q,timeout=35) as response:
        raw=response.read(9*1024*1024+1)
    if len(raw)>9*1024*1024:
        raise ValueError("unexpectedly large lane inventory")
    d=json.loads(raw)
    if "error" in d or d.get("exceededTransferLimit") or d.get("spatialReference",{}).get("wkid")!=26918:
        raise ValueError("the RIS data snapshot failed viewport or projection validation")
    target.write_bytes(raw)


def dot(a,b):
    return a[0]*b[0]+a[1]*b[1]


def sub(a,b):
    return a[0]-b[0],a[1]-b[1]


def lerp(a,b,t):
    return a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t


def extent(a,b,pad):
    return (math.floor((min(a[0],b[0])-pad)/CELL),math.floor((max(a[0],b[0])+pad)/CELL),
            math.floor((min(a[1],b[1])-pad)/CELL),math.floor((max(a[1],b[1])+pad)/CELL))


def put(index,a,b,value,pad):
    x0,x1,y0,y1=extent(a,b,pad)
    for i in range(x0,x1+1):
        for j in range(y0,y1+1):
            index[i,j].append(value)


def loc(p):
    return math.floor(p[0]/CELL),math.floor(p[1]/CELL)


def course_specs(source, routes=ROUTES):
    index=collections.defaultdict(lambda:collections.defaultdict(list))
    for feature in source["features"]:
        attr=feature["attributes"]
        r="I-" if attr["Route_Signing"]=="I" else "S-" if attr["Route_Signing"]=="NY" else "!"
        route=r+str(attr["Route_Number"])
        direction=str(attr.get("Direction",""))[:1]
        if route not in routes or direction not in "012" or not direction:
            continue
        if direction=="0":
            if route not in ("S-390","S-590","S-104"):
                continue
            # Some state highway records use a common inventory axis, but
            # still carry two separate directional counts. Signed station
            # direction, not a claim of separate surveyed rails, binds them.
            dir_keys=(("1","Pr_Dir"),("2","NonPr_Dir"))
        else:
            dir_keys=((direction,"Pr_Dir" if direction=="1" else "NonPr_Dir"),)
        for dir_,key in dir_keys:
            n=attr.get("Travel_Lanes_"+key)
            if not isinstance(n,int) or not 1<=n<=6:
                continue
            ft=attr.get("Travel_Lane_Width_"+key)
            left=attr.get("Shoulder_Width_Left_"+key)
            right=attr.get("Shoulder_Width_Rght_"+key)
            spec=(
                n, round((ft if isinstance(ft,(int,float)) and 9<=ft<=15 else 12.0)*METRES_FOOT,4),
                round((left if isinstance(left,(int,float)) and 0<=left<=15 else 2.0)*METRES_FOOT,4),
                round((right if isinstance(right,(int,float)) and 0<=right<=18 else 6.0)*METRES_FOOT,4),
                int(attr["OBJECTID"]),
                int(isinstance(ft,(int,float)) and 9<=ft<=15) | (int(direction=="0")<<3)
                | (int(isinstance(left,(int,float)) and 0<=left<=15)<<1)
                | (int(isinstance(right,(int,float)) and 0<=right<=18)<<2),
            )
            for part in feature.get("geometry",{}).get("paths",[]):
                path=[(p[0]-ORIGIN_E,ORIGIN_N-p[1]) for p in part]
                for a,b in zip(path,path[1:]):
                    d=sub(b,a); length=math.hypot(*d)
                    if length<.05:
                        continue
                    direction_vec=(d[0]/length,d[1]/length)
                    if dir_=="2":
                        direction_vec=(-direction_vec[0],-direction_vec[1])
                    put(index[route],a,b,(a,b,d,1/(length*length),direction_vec,spec),16.5 if direction=="0" else MAX_MATCH_M)
    return index


def survey(p, direction, index):
    closest = (16.5*16.5+2.0,None)
    for a,b,d,u,tangent,profile in index.get(loc(p),()):
        if dot(direction,tangent)<.82:
            continue
        t=min(1,max(0,dot(sub(p,a),d)*u))
        q=lerp(a,b,t)
        delta=sub(p,q); ds=dot(delta,delta)
        shared_axis=bool(profile[5]&8)
        limit=16.5 if shared_axis else MAX_MATCH_M
        score=ds+(1-dot(direction,tangent))*3.0+(9.0 if shared_axis else 0.0)
        if ds<=limit*limit and score<closest[0]:
            closest=score,profile
    return closest[1]


def nearest_median(p, direction, grade, row, index):
    # True divided-carriageway median is on the driver's physical left.
    left=(direction[1],-direction[0])
    nearest=38.0
    for other,a,b,d,u,heading,ga,gb in index.get(loc(p),()):
        if row is other or row[7]!=other[7] or dot(direction,heading)>-.88:
            continue
        t=dot(sub(p,a),d)*u
        if t<-.07 or t>1.07:
            continue
        t=max(0,min(1,t)); delta=sub(lerp(a,b,t),p)
        if abs(ga+(gb-ga)*t-grade)>.55:
            continue
        across=dot(left,delta)
        if across>4.8 and abs(dot(direction,delta))<5.0:
            nearest=min(nearest,across)
    # Move the modeled painted center outward rather than letting opposing
    # asphalt overlap. Physical location of the median line is inferred.
    return max(2.15,nearest*.5-.21)


def parallel_ramp_clearance(p,direction,grade,row,index):
    # Interchange ramps are independent author geometry. Avoid painting the
    # widened mainline shoulder on top of a same-level, parallel ramp which
    # hasn't reached its shared merge node yet. Grade-separated approaches
    # and transverse crossings don't trigger this constraint.
    right=(-direction[1],direction[0])
    clear=50.0
    for other,a,b,d,u,heading,ga,gb in index.get(loc(p),()):
        if abs(dot(direction,heading))<.79:
            continue
        # The ramp route name identifies the same numbered highway; unrelated
        # access roads and roads underneath the deck are not snapped.
        number=row[7].split("-")[-1]
        if f"Interstate {number}" not in other[7] and f"State Route {number}" not in other[7]:
            continue
        t=dot(sub(p,a),d)*u
        if not -.035<=t<=1.035:
            continue
        t=min(1,max(0,t))
        if abs(ga+(gb-ga)*t-grade)>.31:
            continue
        delta=sub(lerp(a,b,t),p)
        across=dot(right,delta)
        if across>float(other[6])+1.7 and abs(dot(direction,delta))<3.8:
            clear=min(clear,across-float(other[6])-.18)
    return clear


def compile_profiles(rows, source, routes=ROUTES):
    source_index=course_specs(source, routes)
    lanes=collections.defaultdict(float)
    varying=collections.defaultdict(float)
    coverage=collections.Counter()
    eligible=collections.Counter()
    engine_index=collections.defaultdict(list)
    ramps=collections.defaultdict(list)
    coded=[]
    for r in rows:
        if r[8] not in ("FT","TF"):
            continue
        if r[7] not in routes and "Interstate " not in r[7] and "State Route " not in r[7]:
            continue
        a,b=tuple(r[:2]),tuple(r[2:4])
        d=sub(b,a); length=math.hypot(*d)
        if length<.075:
            continue
        sign=1 if r[8]=="FT" else -1
        heading=(d[0]*sign/length,d[1]*sign/length)
        if r[7] in routes:
            put(engine_index,a,b,(r,a,b,d,1/(length*length),heading,r[4],r[5]),40.0)
            coded.append((r,a,b,heading,length))
        else:
            put(ramps,a,b,(r,a,b,d,1/(length*length),heading,r[4],r[5]),24.0)
    out=[]
    for r,a,b,heading,length in coded:
        route=r[7]
        eligible[route]+=length
        n=min(30,max(1,math.ceil(length/7.5)))
        target=source_index.get(route,{})
        groups=[]
        matches=0
        for i in range(n):
            t=(i+.5)/n
            at=lerp(a,b,t)
            info=survey(at,heading,target)
            if info is None:
                groups.append(None); continue
            matches+=1
            count,width,inner,outer,source_id,quality=info
            half=count*width/2
            left=half+inner
            grade=r[4]+(r[5]-r[4])*t
            clearance=nearest_median(at,heading,grade,r,engine_index)
            shift=max(0,left-clearance)
            if shift>2.4:
                # An overlapping branch geometry is not wide enough to
                # stage the survey here; do not put users onto another deck.
                groups.append(None); continue
            right=parallel_ramp_clearance(at,heading,grade,r,ramps)
            if right<half+shift-.12:
                groups.append(None); continue
            if outer+shift+half>right:
                outer=round(max(0.0,right-shift-half),3)
                quality|=16
            groups.append((count,width,inner,outer,round(shift,2),source_id,quality))
        if not groups or not any(groups) or matches/n<.70:
            continue
        # Never interpolate from the wrong rail through a real coverage gap.
        for i,val in enumerate(groups):
            if val is None and i>0 and i+1<n and groups[i-1] and groups[i+1] and groups[i-1][:4]==groups[i+1][:4]:
                groups[i]=groups[i-1]
        spans=[]
        start=0
        for i in range(1,n+1):
            v=groups[start]
            other=groups[i] if i<n else None
            if i<n and v==other:
                continue
            if v is not None:
                spans.append([round(start/n,6),round(i/n,6),*v])
                lanes[route,v[0]]+=length*(i-start)/n
            start=i
        if not spans:
            continue
        covered=sum(s[1]-s[0] for s in spans)
        coverage[route]+=covered*length
        if len({span[2] for span in spans})>1:
            varying[route]+=length
        out.append([*r[:6],r[7],r[8],r[9],spans])
    for route in sorted(eligible):
        print(f"{route}: {coverage[route]/1000:.2f}/{eligible[route]/1000:.2f} km directional "
              f"| lanes {dict((n,round(m/1000,2)) for (k,n),m in sorted(lanes.items()) if k==route)} "
              f"| {varying[route]:.0f} m with a lane-count transition")
    return sorted(out,key=lambda v:(v[6],v[8],v[0],v[1],v[2],v[3]))


def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--inventory",type=Path,required=True)
    ap.add_argument("--fetch",action="store_true")
    ap.add_argument("--check",action="store_true")
    args=ap.parse_args()
    if args.fetch:
        fetch(args.inventory)
    source=json.loads(args.inventory.read_bytes())
    # Ignore map-server field formatting, unrelated returned routes and
    # object order when identifying the authoritative input snapshot.
    keys=OUT_FIELDS.split(",")
    masked=[]
    for f in source["features"]:
        a=f["attributes"]
        route=("I-" if a["Route_Signing"]=="I" else "S-" if a["Route_Signing"]=="NY" else "!")+str(a["Route_Number"])
        if route in ROUTES:
            masked.append([[a.get(k) for k in keys],f.get("geometry",{}).get("paths",[])])
    masked.sort(key=lambda item:item[0][0])
    source_sha=hashlib.sha256(json.dumps(masked,separators=(",",":")).encode()).hexdigest()
    rows=[]
    for name in ("rochester.gis.gz","rochester-waterfront.gis.gz"):
        with gzip.open(DATA/name,"rt") as raw:
            rows.extend(r for group in json.load(raw)["roads"].values() for r in group)
    profiles=compile_profiles(rows,source)
    if len(profiles)<800:
        raise SystemExit("major expected coverage missing")
    out=("## NYSDOT directional road facts matched to exact NYS Streets source rows.\n"
         "## Generated by tools/bake_rochester_highway_lanes.py.\nextends RefCounted\n\n"
         f'const SOURCE_SHA256 := "{source_sha}"\n'
         "const ROWS := [\n")
    out+="".join("\t"+json.dumps(r,separators=(",",":"))+",\n" for r in profiles)+"]\n"
    if args.check and TARGET.read_text()!=out:
        raise SystemExit("generated highway atlas does not match snapshot")
    if not args.check:
        TARGET.write_text(out)
    print(f"{len(profiles)} exact road rows")


if __name__=="__main__":
    main()
