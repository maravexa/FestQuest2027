#!/usr/bin/env python3
"""Bake island-preserving Genesee spans from three public USGS NHDPlus HR polygons."""
from collections import defaultdict
from pathlib import Path
import argparse, gzip, json, math

from bake_rochester_waterfront import WATER_LAYER, geometry_query, E0, N0, DX, DZ

SOURCE_IDS = ("120006547", "120006542", "42147699")
MIN_Z, MAX_Z, GROUP = -12288, DZ, 64

def simplify(points,tolerance=0.72):
    # Iterative RDP: compact the dense source to sub-metre silhouette error.
    # The closed ring keeps a distant pinned split to avoid a zero-length chord.
    points=points[:-1] if points[0]==points[-1] else points
    if len(points)<4:return points
    n=len(points)
    split=max(range(1,n),key=lambda j:math.dist(points[0],points[j]))
    data=points+points[:1]
    keep={0,split,n}; stack=[(0,split),(split,n)]
    while stack:
        i,j=stack.pop(); a,b=data[i],data[j]
        dx,dy=b[0]-a[0],b[1]-a[1]; size=dx*dx+dy*dy
        best=tolerance*tolerance; at=-1
        for k in range(i+1,j):
            px,py=data[k][0]-a[0],data[k][1]-a[1]
            t=max(0,min(1,(px*dx+py*dy)/size)) if size else 0
            v=(px-t*dx)**2+(py-t*dy)**2
            if v>best: best,at=v,k
        if at>=0:
            keep.add(at);stack.extend([(i,at),(at,j)])
    return [data[k] for k in sorted(keep) if k<n]

def bake(features):
    # Within each band, the active edges are fixed. Evaluate spans at the
    # two boundaries using the same edge identities selected at midpoint.
    edges = []
    for item in features:
        pid = item["attributes"]["permanent_identifier"]
        if pid not in SOURCE_IDS:
            continue
        for ring in item["geometry"]["rings"]:
            pts = simplify([(point[0]-E0,N0-point[1]) for point in ring])
            for a,b in zip(pts,pts[1:]+pts[:1]):
                low,high = (a,b) if a[1] < b[1] else (b,a)
                if high[1]-low[1]<0.0001 or high[1]<=MIN_Z or low[1]>=MAX_Z:
                    continue
                edges.append((low[1],high[1],low[0],(high[0]-low[0])/(high[1]-low[1]),pid))
    cuts={float(z) for z in range(MIN_Z,MAX_Z+1,GROUP)}
    cuts.update(round(z,5) for edge in edges for z in edge[:2] if MIN_Z < z < MAX_Z)
    cuts=sorted(cuts)
    edges.sort()
    idx=0; active=[]; found=defaultdict(list)
    def x(edge,z): return edge[2]+(z-edge[0])*edge[3]
    def cm(v): return round(v,3)
    for a,b in zip(cuts,cuts[1:]):
        if b-a<0.0001:
            continue
        mid=(a+b)*0.5
        while idx<len(edges) and edges[idx][0]<mid:
            active.append(edges[idx]); idx+=1
        active=[e for e in active if e[1]>mid]
        by=defaultdict(list)
        for edge in active:
            by[edge[-1]].append(edge)
        pairs=[]
        for pid in sorted(by):
            seq=sorted(by[pid],key=lambda e:x(e,mid))
            if len(seq)%2:
                raise ValueError(f"USGS polygon parity on {pid}, z={mid}")
            pairs.extend(zip(seq[::2],seq[1::2]))
        merged=[]
        for left,right in sorted(pairs,key=lambda lr:x(lr[0],mid)):
            if merged and x(left,mid)<=x(merged[-1][1],mid)+0.005:
                if x(right,mid)>x(merged[-1][1],mid): merged[-1][1]=right
            else:
                merged.append([left,right])
        for left,right in merged:
            if x(right,mid)<-DX or x(left,mid)>DX:
                continue
            lu,ld=max(-DX,x(left,a)),max(-DX,x(left,b))
            ru,rd=min(DX,x(right,a)),min(DX,x(right,b))
            if max(ru-lu,rd-ld)<0.002 or cm(b)<=cm(a):
                continue
            found[math.floor(mid/GROUP)].append([cm(a),cm(b),cm(lu),cm(max(lu,ru)),cm(ld),cm(max(ld,rd))])
    # Across every cross-section between the city edge and the port, at least
    # one wetted channel must be visible. Tiny source gaps are reported, never filled silently.
    def wide(z):
        for a,b,l,r,L,R in found.get(math.floor(z/GROUP),[]):
            if a<=z<=b and max(r-l,R-L)>10: return True
        return False
    missing=[z for z in range(-11700,6144,20) if not wide(z)]
    doc={"format":1,"epsg":26918,"origin":[E0,N0],"group_m":GROUP,
         "source":WATER_LAYER+"/8","source_ids":SOURCE_IDS,"cells":dict(found)}
    return doc,missing

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("output",type=Path)
    p.add_argument("--sample",type=Path,help="use saved ArcGIS query receipt, otherwise fetch from USGS")
    args=p.parse_args()
    source=json.loads(args.sample.read_text()) if args.sample else geometry_query(
        WATER_LAYER+"/8",(E0-DX,N0-DZ,E0+DX,N0-MIN_Z),
        "permanent_identifier IN ('"+"','".join(SOURCE_IDS)+"')",
        "gnis_name,permanent_identifier,fcode")
    assert {f["attributes"]["permanent_identifier"] for f in source}.issuperset(SOURCE_IDS)
    doc,gaps=bake(source)
    print("river strata",len(doc["cells"]),sum(map(len,doc["cells"].values())),
          "missing 20m stations",gaps)
    args.output.write_bytes(gzip.compress(json.dumps(doc,separators=(",",":"),sort_keys=True).encode(),mtime=0))

