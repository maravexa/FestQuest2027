#!/usr/bin/env python3
"""Select at-grade cubic windows for short waves in the 16 m source DEM.

Works from the shipped base + waterfront packs. The runtime rechecks source
edge, clearance, height, grade and curvature against the production sampler.
This is fit to the map's terrain, not a statement of surveyed elevation.
"""

import argparse
from array import array
import base64
from collections import Counter, defaultdict
import gzip
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "ff27/data/rochester"
TARGET = DATA / "rochester_ordinary_alignment_records.gd"
WIDTH = 1153
CELL = 64
MARGIN = 17.0
SEPARATION = 21.0
MAX_UP = .30
MAX_DOWN = .72
ACCEPTED_DISPLACEMENT_MARGIN = .036
SKIP_ROUTE = {"Unnamed Street", "Connecting Road", "Driveway", "Parking Lot", "Private Road"}
DX = 9216.0
SOUTH_BASE = 6144.0
NORTH_WATERFRONT = 13312.0


def grid(dem, north):
    data = array("h")
    data.frombytes(base64.b64decode(dem))
    if data.itemsize != 2:
        raise RuntimeError("Expected 16-bit DEM samples")
    if __import__("sys").byteorder != "little":
        data.byteswap()
    height = len(data) // WIDTH
    def sample(p):
        x, y = p
        bx = min(max((x + DX) / 16, 0), WIDTH - 1.001)
        by = min(max((y + north) / 16, 0), height - 1.001)
        ix, iy = math.floor(bx), math.floor(by)
        a, b = data[iy * WIDTH + ix:iy * WIDTH + ix + 2]
        c, d = data[(iy + 1) * WIDTH + ix:(iy + 1) * WIDTH + ix + 2]
        u, v = bx - ix, by - iy
        return ((a + (b - a) * u) * (1 - v) + (c + (d - c) * u) * v) * .1
    return sample


def smooth(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t*t*(3 - 2*t)


def lerp(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


def at_grade(r):
    route = r[7]
    return (abs(r[4]) < .001 and abs(r[5]) < .001 and route and route not in SKIP_ROUTE
            and not route.startswith(("Exit ", "Ramp ", "to "))
            and " to " not in route and "Service Road" not in route and "Trail" not in route)


def highway(route):
    return route.startswith(("I-", "S-", "SH-", "U-", "P-"))


def keep_shape(r, xy0, xy1, indexed):
    lo = [min(a, b) - SEPARATION for a, b in zip(xy0, xy1)]
    hi = [max(a, b) + SEPARATION for a, b in zip(xy0, xy1)]
    seen = set()
    for i in range(math.floor(lo[0]/CELL), math.floor(hi[0]/CELL)+1):
        for j in range(math.floor(lo[1]/CELL), math.floor(hi[1]/CELL)+1):
            for other in indexed.get((i, j), []):
                key = id(other)
                if key in seen or other is r:
                    continue
                seen.add(key)
                if min(other[0], other[2]) > hi[0] or max(other[0], other[2]) < lo[0]:
                    continue
                if min(other[1], other[3]) > hi[1] or max(other[1], other[3]) < lo[1]:
                    continue
                if abs(other[4]) < .001 and abs(other[5]) < .001 and other[7] == r[7]:
                    # Continue at exact equal route endpoints and allow a
                    # parallel carriageway without altering its elevation.
                    if other[:2] in (r[:2], r[2:4]) or other[2:4] in (r[:2],r[2:4]):
                        continue
                    vx,vy=r[2]-r[0],r[3]-r[1]
                    wx,wy=other[2]-other[0],other[3]-other[1]
                    if abs(vx*wy-vy*wx) < .21*math.hypot(vx,vy)*math.hypot(wx,wy):
                        continue
                return False
    return True


def cubic(y0, y1, m0, m1, span, t):
    u=1-t
    return y0*(1+2*t)*u*u+y1*t*t*(3-2*t)+span*t*u*(u*m0-t*m1)


def fit(raw, length, is_highway):
    raw_height = [raw(i) for i in range(math.floor(length)+1)]
    curves = [2*raw_height[i]-raw_height[i-1]-raw_height[i+1]
              for i in range(1,len(raw_height)-1)]
    threshold = .008 if is_highway else .013
    cap = .010 if is_highway else .016
    # Pick one worst short-wave kink per source fragment. Preserve 17 m of
    # unmodified road minimum at its physical ends/junctions/tile cuts.
    rank = sorted(range(1+math.ceil(MARGIN), len(curves)-math.ceil(MARGIN)), key=lambda i: -curves[i-1])
    for center in rank[:6]:
        if curves[center-1] < threshold:
            break
        for radius in (24, 20, 16, 12, 10):
            l, r = center-radius, center+radius
            if l < MARGIN or r > length - MARGIN:
                continue
            a, b = raw_height[l], raw_height[r]
            m0 = (raw(l+.65)-raw(l-.65))/1.30
            m1 = (raw(r+.65)-raw(r-.65))/1.30
            relative = [(raw_height[l-1],raw_height[l-1])]
            for i in range(l,r+1):
                relative.append((raw_height[i],cubic(a,b,m0,m1,r-l,(i-l)/(r-l))))
            relative.append((raw_height[r+1],raw_height[r+1]))
            if max((new-old) for old,new in relative) > MAX_UP - ACCEPTED_DISPLACEMENT_MARGIN:
                continue
            if max((old-new) for old,new in relative) > MAX_DOWN - ACCEPTED_DISPLACEMENT_MARGIN:
                continue
            new, old = (max(max(0.0,2*relative[i][j]-relative[i-1][j]-relative[i+1][j])
                            for i in range(1,len(relative)-1)) for j in (1,0))
            if new > min(cap,old*.73) or max(abs(v[1]-w[1]) for v,w in zip(relative,relative[1:])) > .095:
                continue
            yield l,r,old,new
            break


def compile_rows(base, waterfront):
    near = grid(base["heights"], SOUTH_BASE)
    far = grid(waterfront["road_heights"], NORTH_WATERFRONT)
    all_rows=[row for data in (base,waterfront) for rs in data["roads"].values() for row in rs]
    indexed=defaultdict(list)
    for r in all_rows:
        for i in range(math.floor(min(r[0],r[2])/CELL), math.floor(max(r[0],r[2])/CELL)+1):
            for j in range(math.floor(min(r[1],r[3])/CELL), math.floor(max(r[1],r[3])/CELL)+1):
                indexed[(i,j)].append(r)
    def elevation(xy, route):
        raw=near(xy) if xy[1] >= -SOUTH_BASE else far(xy)
        h=raw+.25
        if highway(route):
            if route=="I-490" and 110<xy[0]<470 and 70<xy[1]<400:
                a=smooth(110,180,xy[0])*(1-smooth(405,470,xy[0]))
                h+=(max(h,155)-h)*a
            return h
        core=1-smooth(1520,1950,math.hypot(*xy))
        east=smooth(1180,1450,xy[0])*(1-smooth(3350,3820,xy[0]))*smooth(-1250,-900,xy[1])*(1-smooth(1400,1750,xy[1]))
        return h-.48*max(core,east)
    result=[]
    for r in all_rows:
        length=math.dist(r[:2],r[2:4])
        if length<2*MARGIN+23 or not at_grade(r):
            continue
        raw=lambda s:elevation(lerp(r[:2],r[2:4],s/length),r[7])
        for l,h,ki,kj in fit(raw,length,highway(r[7])):
            if not keep_shape(r,lerp(r[:2],r[2:4],l/length),lerp(r[:2],r[2:4],h/length),indexed):
                continue
            result.append([*r[:4],r[7],r[9],l,h,round(ki,6),round(kj,6)])
            break
    return sorted(result, key=lambda r: (r[4],r[5],r[0],r[1],r[2],r[3]))


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args=parser.parse_args()
    with gzip.open(DATA/"rochester.gis.gz","rt") as file:
        base=json.load(file)
    with gzip.open(DATA/"rochester-waterfront.gis.gz","rt") as file:
        waterfront=json.load(file)
    fit=compile_rows(base,waterfront)
    metrics=Counter("numbered" if highway(r[4]) else "local" for r in fit)
    print(f"{len(fit)} bounded windows | {dict(metrics)} | {sum(r[7]-r[6] for r in fit):.0f} m")
    if len(fit)<5:
        raise SystemExit("no usable source windows")
    out=("## Generated by tools/bake_rochester_ordinary_alignment.py. Never treat as surveyed.\n"
         "extends RefCounted\n\nconst WINDOWS := [\n")
    out += "".join("\t"+json.dumps(r,separators=(",",":"),ensure_ascii=False)+",\n" for r in fit)+"]\n"
    if args.check and TARGET.read_text()!=out:
        raise SystemExit("ordinary road windows are stale")
    if not args.check:
        TARGET.write_text(out)


if __name__=="__main__":
    main()
