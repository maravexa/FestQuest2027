#!/usr/bin/env python3
"""Recover the verified Commodore–Penfield public road chain from frozen NYS data.

No global height or street rule changes. The abandoned mapped loop is removed
only by a full frozen-row match; the public stem/termination is kept. The
disjoint I-490 crossing is fit to surveyed deck stations, not an assumed lift.
"""
import argparse
import gzip
import hashlib
import json
import math
import statistics
from collections import defaultdict
from pathlib import Path

from bake_rochester_municipal_network import DATA, PARENTS, excluded, fragments, paint_class
from bake_rochester_followup_crossings import curve, pack, smoothstep

SOURCE = Path(__file__).with_name("data") / "rochester-commodore-source.json.gz"
ROAD_PACK = DATA / "rochester-commodore-public-roads.json.gz"
SURVEY_PACK = DATA / "rochester-penfield-deck.json.gz"
FRAME = DATA / "rochester_penfield_frame.gd"
FALSE_ID = "481561441"
WEST_EXIT = "437636893"
RAMP_FAR = (6097.38, 1833.03)
BRIDGE = "1048519"
# East along Penfield from the exact S-96 T, across I-490 and under CSX.
PENFIELD = (
    "437636932", "437636911", "437636894", "437636896", "437636897",
    "437636899", "437636900", "437636902", "437636903",
    "443371300", "443371301", "443371294", "437636851", "437636850",
)
NEIGHBORHOOD = (
    "437636849", "437636517", "437636519", "437636518", "437635833",
    "437635832", "481561442", "437635670", "437635669", "481561445",
)
INCLUDED = set(PENFIELD + NEIGHBORHOOD)
BOOT_PORTS = (
    (5918.11, 1884.62), (6099.24, 1879.21), (6148.37, 1877.81),
    (6263.21, 1881.29), (7693.77, 1479.70),
)
# Actual upper crossings fall at 6196.60 and 6225.47. The orthophoto locates
# the centre bearing between them. Inventory 262 ft is measured along the
# roadway; observed class-17 returns also include abutment pavement.
MID_X = (6196.60 + 6225.47) * 0.5
BRIDGE_LENGTH = 262 * .3048
AXIS_X = (6225.47 - 6196.60) / math.hypot(6225.47 - 6196.60, 1880.15 - 1879.27)
BRIDGE_X = (MID_X - BRIDGE_LENGTH * AXIS_X * .5, MID_X + BRIDGE_LENGTH * AXIS_X * .5)


def unpack(path):
    return json.loads(gzip.decompress(path.read_bytes()))


def freeze(directory):
    source_rows = json.loads((directory / "streets.json").read_bytes())
    survey = {str(k): unpack(directory / f"class{k}.json.gz")["observations"] for k in (2, 17)}
    anchors = [json.loads(line.removeprefix("FQ_PORT ")) for line in (directory / "ports.txt").read_text().splitlines()
               if line.startswith("FQ_PORT ")]
    assert len(anchors) == 10 and len(source_rows) == 28
    survey["2"].update(unpack(directory / "ramp-samples.json.gz")["observations"])
    source_rows.append(json.loads((directory / "ramp.json").read_bytes()))
    bridge = [b for b in json.loads((directory / "bin.json").read_bytes())
              if b["attributes"]["BIN"] in (BRIDGE, "7048520")]
    SOURCE.write_bytes(pack({
        "survey_date": "2018",
        "sources": [
            "https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5",
            "https://gis.dot.ny.gov/hostingny/rest/services/Asset/NYSDOT_Structures/FeatureServer/0",
            "https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/ept.json",
            "https://orthos.its.ny.gov/arcgis/rest/services/wms/Latest/MapServer",
        ],
        "roads": source_rows, "bridge_inventory": bridge, "observations": survey, "native_anchors": anchors,
    }))


def local_xy(xy):
    return xy[0] - 287550, 4781100 - xy[1]


def distance_from_start(p, line):
    """Project a game XY onto the exact official source polyline, in metres."""
    best = math.inf
    result = total = 0.
    for a, b in zip(line, line[1:]):
        dx, dz = b[0] - a[0], b[1] - a[1]
        length = math.hypot(dx, dz)
        if length < .001:
            continue
        u = max(0., min(1., ((p[0] - a[0]) * dx + (p[1] - a[1]) * dz) / length ** 2))
        error = math.dist(p, (a[0] + u * dx, a[1] + u * dz))
        if error < best:
            result, best = total + u * length, error
        total += length
    if best > .025:
        raise ValueError(("Non-source station", p, best))
    return result


def road_and_profile(source):
    native = dict(((round(x,2),round(z,2)), float(y)) for x,z,_,y in source["native_anchors"])
    ground, upper = (source["observations"][str(k)] for k in (2,17))
    bridge_obs = [o for v in upper.values() for o in v]
    assert len(bridge_obs) >= 35 and set(BOOT_PORTS) <= native.keys()
    nearest_west = min(o[1] for o in bridge_obs)
    nearest_east = max(o[1] for o in bridge_obs)
    # Deck readings win in the crossing; the covered railroad roadway
    # interpolates between its measured road shoulders/entrances instead.
    center = [(o[1],o[4]) for id in PENFIELD for o in ground.get(id,[])
              if not nearest_west <= o[1] <= nearest_east]
    center += [(o[1],o[4]) for o in bridge_obs]
    raw = curve(center)
    # The west exit mouth's previous DEM profile puts the actual ramp a
    # metre below the adjoining survey deck in eight metres. Move only
    # this exact 69m exit branch to its observed surface, pinning the fork.
    mouth = BOOT_PORTS[2]
    ramp_rows = ground[WEST_EXIT]
    mouth_y = float(ramp_rows[0][4])
    if math.dist(ramp_rows[0][1:3],mouth) > .02:
        raise ValueError("West exit survey reversed or does not match the NYS mouth")
    knots = [((x,z),mouth_y if (x,z)==mouth else native[(x,z)]) for x,z in BOOT_PORTS[:-1]]
    tag = lambda x: min(42., max(9., min(abs(x-other[0]) for other,_ in knots if other[0] != x)*.5))
    tied = [(xy[0], y - raw(xy[0]), tag(xy[0])) for xy,y in knots]
    def penfield(x):
        return raw(x) + sum(delta*(1-smoothstep(abs(x-q)/run)) for q,delta,run in tied)
    stations = defaultdict(list)
    for identifier in INCLUDED:
        for _,x,z,_,y,_ in ground.get(identifier,[]):
            stations[(round(x,2),round(z,2))].append(y)
    ports = {xy:statistics.median(vals) for xy,vals in stations.items()}
    shared_inwood = (7065.17, 1890.96)
    ports[shared_inwood] = penfield(shared_inwood[0])
    ports[BOOT_PORTS[-1]] = native[BOOT_PORTS[-1]]
    tiles, by_id, boundaries = defaultdict(list), defaultdict(list), defaultdict(list)
    attributes = {}
    peak = 0.
    edges = []
    control_y = {}
    for feature in sorted(source["roads"], key=lambda f:str(f["attributes"]["NYSStreetID"])):
        attrs = feature["attributes"]
        id = str(attrs["NYSStreetID"])
        if id not in INCLUDED:
            continue
        if reason := excluded(attrs):
            raise ValueError((id, reason))
        [path] = feature["geometry"]["paths"]
        line = [local_xy(p) for p in path]
        ts = math.fsum(math.dist(a,b) for a,b in zip(line,line[1:]))
        xy0,xy1 = [tuple(round(v,2) for v in p) for p in (line[0],line[-1])]
        fc = attrs["FCC"]
        attributes[id] = [fc,attrs["JURISDICTION"],"collector" if id in PENFIELD else "local",paint_class(attrs)]
        if id not in PENFIELD:
            readings = [(d,y) for d,x,z,_,y,_ in ground[id] if .02 < d < ts-.02]
            for d,xy in ((0.,xy0),(ts,xy1)):
                readings.append((d,ports[xy]))
            expected = curve(readings)
        for tile,row in fragments(feature):
            xa,za,xb,zb,_,_ = row[:6]
            is_p = id in PENFIELD
            if is_p:
                # Physical bridge width is constrained by 19,912 sqft / 262 ft
                # (~23.16 m overall). Reserve the outer space for barriers and
                # decks; lane dimensions/turn arrows are not claimed surveyed.
                x = (xa+xb)*.5
                spread = smoothstep((x-5930)/208) * (1-smoothstep((x-6265)/182))
                row[6] = round(4.2 + 5.2*spread,2)
                # Widen only the bridge corridor; long links taper through the
                # existing common per-port road meshes rather than a new renderer.
                h0,h1 = xa,xb
                at = penfield
            else:
                h0,h1 = (distance_from_start(p,line) for p in ((xa,za),(xb,zb)))
                # Preserve the exact shared port rather than a projection error
                # from centimetre-rounded row endpoints.
                if (xa,za)==xy0:h0=0.
                if (xb,zb)==xy1:h1=ts
                at = expected
            length = math.hypot(xa-xb,za-zb)
            n = max(1,math.ceil(length/1.6))
            mm = [round(at(h0+(h1-h0)*i/n)*1000) for i in range(n+1)]
            peak = max(peak,max(abs(b-a)*.1*n/length for a,b in zip(mm,mm[1:])))
            bands = [[0.,1.]]
            if is_p:
                bands = fraction_bands(h0,h1,(-math.inf,nearest_west),(nearest_east,math.inf))
                for f0,f1 in fraction_bands(h0,h1,BRIDGE_X):
                    x0,x1 = h0+(h1-h0)*f0,h0+(h1-h0)*f1
                    boundaries[id].append([*row[:6],row[7],row[8],
                        [[f0,f1,(x0-MID_X)/AXIS_X,(x1-MID_X)/AXIS_X,BRIDGE,0.]]])
            for key,value in [((xa,za,row[4]),mm[0]),((xb,zb,row[5]),mm[-1])]:
                if key in control_y and abs(control_y[key]-value)>1:
                    raise ValueError(("Broken shared port",key,control_y[key],value))
                control_y[key]=value
            edges.append([[*row[:6],row[7],id],0,1,mm,bands])
            by_id[id].append(row)
            tiles[tile].append(row)
    assert set(by_id) == INCLUDED and len(edges) == 64
    if peak > 12.:
        raise ValueError(("Unsupported grade requires review",peak))
    frozen = unpack(DATA / PARENTS[0])
    old_ramp = [r[:10] for rr in frozen["roads"].values() for r in rr if r[9]==WEST_EXIT]
    assert len(old_ramp)==2 and any(tuple(r[:2])==mouth for r in old_ramp) and any(tuple(r[2:4])==RAMP_FAR for r in old_ramp)
    line = [mouth,RAMP_FAR]
    ramp_length = math.dist(*line)
    raw_ramp = curve([(distance_from_start((x,z),line),y) for _,x,z,_,y,_ in ramp_rows])
    far_y = native[RAMP_FAR]
    def ramp_at(station):
        return raw_ramp(station) + (far_y-raw_ramp(ramp_length))*smoothstep((station-ramp_length+27.)/27.)
    for r in old_ramp:
        a,b = (distance_from_start(p,line) for p in (r[:2],r[2:4]))
        length = math.dist(r[:2],r[2:4])
        n = max(1,math.ceil(length/1.6))
        mm = [round(ramp_at(a+(b-a)*i/n)*1000) for i in range(n+1)]
        peak = max(peak,max(abs(y0-y1)*.1*n/length for y0,y1 in zip(mm,mm[1:])))
        edges.append([[*r[:6],r[7],r[9]],0,1,mm,[[0.,1.]]])
    if peak>12.:
        raise ValueError(("Existing exit transition requires review",peak))

    removals = {tile:[r[:10] for r in rr if r[9]==FALSE_ID] for tile,rr in frozen["roads"].items()
                if any(r[9]==FALSE_ID for r in rr)}
    assert sum(map(len,removals.values())) == 20
    road = {"version":1,"crs":26918,"parents":{f:hashlib.sha256((DATA/f).read_bytes()).hexdigest() for f in PARENTS},
            "roads":dict(tiles),"profiles":attributes,"new_rows":sum(map(len,tiles.values())),"retired_rows":removals}
    profile = {"schema":1,"profiles":[[BRIDGE,"class17_and_ground",edges]],
               "inventory":{BRIDGE:{"status":"class17_and_ground","source":"2018 USGS 3DEP and NYSDOT Structures",
                                    "deck_stations":len(bridge_obs),"row_count":len(edges),
                                    "max_grade_pct":round(peak,3),"span_m":round(BRIDGE_LENGTH,3)}}}
    bridges={x["attributes"]["BIN"]:x["attributes"] for x in source["bridge_inventory"]}
    assert bridges[BRIDGE]["NumberOfSpans"]==2 and bridges[BRIDGE]["BridgeLengthft"]==262 and "CSX" in bridges["7048520"]["Carried"]
    frame = """## Generated by tools/bake_rochester_commodore.py; visible span only.
extends RefCounted
const STRUCTURES := """+json.dumps({BRIDGE:["PENFIELD RD","490I490I43023006",1,2,round(BRIDGE_LENGTH,3),1]})+"\nconst ROWS := "+json.dumps(boundaries,indent=1)+"\n"
    return road, profile, frame


def fraction_bands(a,b,*wanted):
    bands=[]
    for w,z in wanted:
        lo,hi=max(min(a,b),w),min(max(a,b),z)
        if hi-lo>.0001:
            bands.append(sorted(((lo-a)/(b-a),(hi-a)/(b-a))))
    return bands


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--freeze-from",type=Path)
    p.add_argument("--check",action="store_true")
    args=p.parse_args()
    if args.freeze_from:
        freeze(args.freeze_from)
    road,survey,frame=road_and_profile(unpack(SOURCE))
    for file,data in [(ROAD_PACK,pack(road)),(SURVEY_PACK,pack(survey)),(FRAME,frame.encode())]:
        if args.check:
            if file.read_bytes()!=data:
                raise SystemExit(f"stale {file}")
        else:
            file.write_bytes(data)
    print("Bounded Commodore:",road["new_rows"],"rows,",len(road["profiles"]),"public IDs; peak grade",
          survey["inventory"][BRIDGE]["max_grade_pct"],"%")


if __name__=="__main__":
    main()
