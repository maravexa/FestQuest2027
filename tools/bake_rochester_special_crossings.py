#!/usr/bin/env python3
"""Source-bound deck/road fits for transport families absent from the girder atlas.
A structure inventory point is not necessarily a bridge midpoint: for example
both Smith and Driving Park have LiDAR deck returns beyond the nominal half span.
No terrain cells are elevated underneath a measured span.
"""
import argparse, bisect, gzip, json, math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT/"ff27/data/rochester/rochester-special-crossings.json.gz"
SURVEY = ROOT/"tools/data/rochester-special-crossing-lidar.json.gz"
# Exact terminal ports, road names and local control points for a fallback when
# a point-cloud station lies just beyond the accepted local coverage.
SPECS = {
    "2211310": (-1268.55, -1010.57, ("Driving Park Avenue","Avenue E"), 14.0),
    "2211300": (-687.56, -363.29, ("Smith Street",), 17.0),
    "4443380": (-5161.87, -4952.69, ("S-31",), 22.0),
    "1095710": (6805.9, 6935.44, ("S-441",), 20.0),
}

def unpack(path): return json.loads(gzip.decompress(path.read_bytes()))

def pack(doc): return gzip.compress(json.dumps(doc, separators=(",",":"),sort_keys=True).encode(),mtime=0)

def refresh():
    # Select the same ground/deck stations from the native centerline inventory;
    # reuse the standard EPT radius, minimum sample count and dispersion gate.
    import tempfile
    import sample_rochester_bridge_lidar as lidar
    from bake_rochester_bridge_framing import DATA
    centers={"2211310":(-1109.96,-3172.97,275),"2211300":(-572.36,-1448.46,307),
             "4443380":(-5125.13,-1482.47,175),"1095710":(6929.98,2839.85,90)}
    coords=set()
    for f in ("rochester.gis.gz","rochester-waterfront.gis.gz","rochester-municipal-roads.json.gz"):
        for chunk in unpack(DATA/f)["roads"].values():
            for r in chunk:
                if len(r)<10:continue
                for bid,(x,z,extent) in centers.items():
                    if r[7] not in SPECS[bid][2]:continue
                    steps=max(1,math.ceil(math.dist(r[:2],r[2:4])/5))
                    for i in range(steps+1):
                        t=i/steps
                        pt=(round(r[0]+(r[2]-r[0])*t,2),round(r[1]+(r[3]-r[1])*t,2))
                        if math.dist(pt,(x,z))<=extent:coords.add((bid,*pt))
    pts=[((b,i),(x,z)) for i,(b,x,z) in enumerate(sorted(coords))]
    doc={"source":lidar.SOURCE+"ept.json","columns":["station_id","x","z","count","median_NAVD88_m","p90_minus_p10_m"],"radius_projected_3857_m":3.4}
    with tempfile.TemporaryDirectory() as tmp:
        for cl in (17,2):
            p=Path(tmp)/f"class{cl}.json.gz"
            lidar.main(sample_points=pts,classification=cl,output_path=p)
            doc[str(cl)]=unpack(p)["observations"]
    SURVEY.write_bytes(pack(doc))

def build(base, survey):
    result=[];meta={}
    for bid,(west,east,names,blend) in SPECS.items():
        rows=sorted((r,ys) for r,ys in base[bid] if r[7] in names and
                    west<=min(r[0],r[2]) and max(r[0],r[2])<=east)
        deck=survey["17"].get(bid,[])
        ground=survey["2"][bid]
        deck_min,deck_max=(min(r[1] for r in deck),max(r[1] for r in deck)) if deck else (math.inf,-math.inf)
        # Only approach returns *outside* the surveyed deck may constrain
        # road height. Driving Park has valid channel-ground returns 55m below.
        measures=sorted((r[1],r[4]) for r in ground if
                        (r[1]<deck_min or r[1]>deck_max) and west-5<=r[1]<=east+.01)
        measures+= [(r[1],r[4]) for r in deck]
        measures.sort()
        if not measures:raise ValueError(bid+" has no surface measurements")
        pts=[x for x,y in measures]
        def surface(x):
            idx=max(1,min(len(pts)-1,bisect.bisect_left(pts,x)))
            (a,y),(b,h)=measures[idx-1:idx+1]
            return y+(h-y)*(x-a)/(b-a)
        def smooth(f):
            f=max(0,min(1,f));return f*f*(3-2*f)
        ties={}
        for r,ys in rows:
            for x,y in ((r[0],ys[0]),(r[2],ys[-1])):
                if x in (west,east):ties[x]=y*.001
        if set(ties)!={west,east}:raise ValueError("Missing exact terminal port: "+bid)
        corrections={x:ties[x]-surface(x) for x in (west,east)}
        edges=[]
        for r,_ in rows:
            start,end=r[0],r[2]
            n=max(1,math.ceil(math.dist(r[:2],r[2:4])/1.5))
            ys=[]
            for i in range(n+1):
                x=start+(end-start)*i/n
                y=surface(x)+corrections[west]*(1-smooth((x-west)/blend))+corrections[east]*(1-smooth((east-x)/blend))
                ys.append(round(y*1000))
            # Banks may receive ordinary cut/fill. Stop seating outside the
            # outermost deck returns; retain an extra 5m conservative buffer.
            # Linden is a short, earth-covered concrete arch, not a raised deck.
            bands=[]
            bounds=([(-math.inf,deck_min-5),(deck_max+5,math.inf)] if deck else
                    [(-math.inf,6923.0),(6937.0,math.inf)])
            for lo,hi in bounds:
                low=max(lo,min(start,end));high=min(hi,max(start,end))
                if high>low:
                    bands.append(sorted(((low-start)/(end-start),(high-start)/(end-start))))
            edges.append([[*r[:6],r[7],r[9]],0,1,ys,bands])
        status="class17" if deck else "class2_exposed_surface"
        result.append([bid,status,edges]);meta[bid]={"status":status,"deck_stations":len(deck),
            "surface_note":"2018 classified deck and bank returns" if deck else "class 2 on near-level roadway over covered arch; no classified deck",
            "west_port_m":ties[west],"east_port_m":ties[east],"source":"USGS 3DEP NY FEMA R2 Central 3 2018; NYSDOT Structures BIN"}
    return {"schema":1,"profiles":result,"inventory":meta}

if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("baseline",type=Path,help="native exact rows, baseline sampled with existing fit excluded")
    p.add_argument("--check",action="store_true");p.add_argument("--refresh-survey",action="store_true");a=p.parse_args()
    if a.refresh_survey:refresh()
    out=pack(build(json.loads(a.baseline.read_text()),unpack(SURVEY)))
    if a.check and out!=OUT.read_bytes():raise SystemExit("special-crossing bake differs")
    if not a.check:OUT.write_bytes(out)
