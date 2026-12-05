#!/usr/bin/env python3
"""Cook surveyed road-course fixes from pinned GIS edges and reviewed lidar medians.

No data downloads are needed. The measured controls are local model metres;
the bake deliberately leaves unowned junctions at their existing height.
Where only abutment ties are available, the straight profile is a game fit, not a survey.
"""
import argparse
import collections
import gzip
import json
import math
from pathlib import Path

from bake_rochester_south_broad_pilot import make_graph, record_key, route_subpath

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "ff27/data/rochester"
TARGET = DATA / "rochester_deck_repair_records.gd"
# Control tuples: source port (world x, world z, relative tier), physical y.
# None retains the existing alignment. Never convert a relative tier to height.
# Surveyed controls outside the Ford group: USGS NY_FEMAR2_Central_3_2018 class 2/17 near named ports.
# Null-only paths are model fits tied to existing land approaches, not surveyed decks.
FAIRPORT = "Exit 25 Interstate 490 Eastbound to Fairport Road"
SPECS = [
    ("veterans_east", "S-104", .075, [
        ((-606.57,-4527.00,0),None),((-581.54,-4510.88,1),126.86),
        ((-557.94,-4495.57,1),126.97),((-520.18,-4470.27,1),127.20),
        ((-474.54,-4439.49,1),127.46),((-396.54,-4387.24,0),127.94),
        ((-364.83,-4366.13,0),128.12),((-341.70,-4352.00,0),None)]),
    ("veterans_west", "S-104", .075, [
        ((-619.55,-4517.96,0),None),((-590.06,-4498.36,1),126.84),
        ((-564.57,-4481.33,1),126.98),((-530.07,-4458.46,1),127.18),
        ((-484.57,-4428.24,1),127.43),((-459.31,-4411.55,1),127.58),
        ((-400.89,-4373.26,0),127.94),((-367.69,-4352.00,0),128.29),
        ((-336.53,-4332.22,0),None)]),
    ("veterans_st_paul_tie", "St Paul Street to State Route 104 Westbound", .08, [
        ((-396.54,-4387.24,0),127.94),((-352.55,-4366.19,0),None)]),
    ("fairport_first_deck", "I-490", .08, [
        ((8493.84,4743.40,0),None),((8478.39,4854.09,.60),139.40),
        ((8472.54,4897.38,.84),139.49),((8468.39,4927.04,1),139.41),
        # Same-grade ramp port. Interpolate between visible highway returns.
        ((8467.14,4936.34,0),139.30),((8458.30,5003.00,0),138.63),
        ((8452.01,5055.50,0),None)]),
    ("fairport_second_deck", "I-490", .08, [
        ((8503.06,4813.48,0),None),((8495.12,4869.49,0),139.35),
        ((8489.09,4910.32,.58),139.45),((8484.77,4940.32,1),139.32),
        ((8480.29,4973.20,.69),138.96),((8475.45,5004.18,.40),138.45),
        ((8469.59,5047.57,0),None)]),
    ("fairport_exit_tie", FAIRPORT, .10, [
        ((8467.14,4936.34,0),139.30),((8453.31,4973.84,0),None)]),
    # Brown Street decks identified separately by NYS graded nodes; the
    # collars meet untouched approaches without moving their shared ports.
    ("brown_south", "I-490", .085, [
        ((-1205.42,-512.00,0),None),((-1183.33,-517.57,0),156.70),
        ((-1053.98,-549.64,1),161.97),((-1024.00,-556.00,0.36),162.64),
        ((-1006.72,-559.38,0),162.95),((-971.19,-563.38,0.54),None)]),
    ("brown_north", "I-490", .085, [
        ((-1267.99,-480.65,0.14),None),((-1148.74,-509.92,0.68),157.94),
        ((-1078.78,-527.07,1),160.83),((-1024.00,-539.80,0.26),162.11),
        ((-1004.29,-543.30,0),None)]),
    # NYSDOT BIN 4443800 spans the Genesee. The bare-earth pack has no Ford
    # deck survey: tie Exchange and the Wilson approach, not the channel DEM.
    ("ford_genesee", "Ford Street", .025, [
        ((-293.21,1117.8,0),None),((-259.79,1147.74,0),161.25),
        ((-131.52,1260.36,0),None)]),
    # The short join is a real shared port; move the same branch, not just Ford.
    ("ford_exchange_tie", "Ford Street to Exchange Boulevard", .055, [
        ((-249.12,1074.6,0),None),((-259.79,1147.74,0),161.25)]),
    # Gates: the GIS explicitly places three distinct decks at the same XY.
    # Keep I-390 on its existing surface. Game fit gives I-490 and Exit 9A
    # separate envelopes above it; these are design controls, not survey Z.
    ("gates_eb", "I-490", .04, [
        ((-5806.80,-613.47,0),None),((-5587.73,-564.20,1),169.35),
        ((-5493.36,-557.84,0),None)]),
    ("gates_wb", "I-490", .04, [
        ((-5924.95,-764.23,0),None),((-5651.24,-794.59,1),168.51),
        ((-5626.42,-794.46,1),168.55),((-5613.96,-794.46,1),168.54),
        ((-5581.45,-795.91,0),168.04),((-5492.93,-789.05,0),None)]),
    ("gates_wb_merge", "Exit 20B 390 Northbound to Interstate 490 Westbound", .05, [
        ((-5508.66,-771.45,0),None),((-5613.96,-794.46,1),168.54)]),
    ("gates_upper", "Exit 9A Interstate 490 Eastbound to State Route 390 Northbound", .065, [
        ((-6001.98,-694.44,0),None),((-5657.81,-772.45,.96),175.05),
        ((-5626.42,-794.46,2),175.18),((-5610.07,-814.50,1),175.04),
        ((-5560.16,-937.64,0),None)]),
    # Twin NYSDOT-recorded Erie Canal bridges (BIN 4443361 and 4443362).
    # The plane spans the channel; grade IDs and the canal bottom are not Z.
    ("eriecanal_wb", "I-490", .04, [
        ((-5017.08,-707.70,0),None),((-4984.17,-705.98,1),164.39),
        ((-4912.87,-703.43,1),164.61),((-4772.44,-697.11,0),None)]),
    ("eriecanal_eb", "I-490", .04, [
        ((-5117.41,-609.07,0),None),((-4969.53,-631.47,1),165.30),
        ((-4898.08,-640.26,1),165.12),((-4773.34,-655.89,0),None)]),
    ("eriecanal_merge", "Exit 20A Interstate 390 Northbound to Interstate 490 Eastbound", .05, [
        ((-5117.05,-594.94,0),None),((-4969.53,-631.47,1),165.30)]),
    ("lake_boxart_rail", "Lake Avenue", .115, [
        ((-861.36,-8200.47,0),None),((-859.07,-8231.86,0),114.25),
        ((-857.09,-8258.59,1),114.60),((-856.06,-8273.23,0),None)]),
]


# Pinned game-world XY and USGS class/count/median observations. Keep input
# offline; rebuilding does not need point-cloud tools or remote data.
SURVEY_INPUT = Path(__file__).parent / "data/rochester-lidar-profiles-20261204.json"
SURVEYED = {course["id"]: course for course in json.loads(SURVEY_INPUT.read_text())["paths"]}
for _label, _course in SURVEYED.items():
    _ends = [_course["nodes"][0], _course["nodes"][-1]]
    SPECS.append((_label, _course["route"], _course["limit"], [(tuple(p), None) for p in _ends]))


# Field Street / NY-31: bare-earth 3DEP omits the diagonally flared bridge
# landing where the state centerline has 0 relative tier. Class-17 deck or
# class-2 pavement medians (NY_FEMAR2_Central_3_2018) anchor the exact ports.
# All incident arms at moved ports participate in the atomic monroefield group.
FIELD_COURSES=[
    ("ny31","S-31",[
        (2053.4,1173.03,0,None),(2097.46,1209.08,0,156.36),(2107.39,1217.17,0,156.54),
        (2118.11,1225.95,0,156.60),(2133.84,1238.33,1,156.61),(2152.55,1252.02,1,156.40),
        (2160.09,1258.37,0,156.26),(2168.26,1265.18,0,156.04),(2174.37,1270.37,0,155.83),
        (2185.55,1279.83,0,None)]),
    ("field","Field Street",[
        (2160.09,1258.37,0,156.26),(2154.87,1271.66,0,155.94),(2149.31,1277.71,0,155.66),
        (2142.46,1280.84,0,155.54),(2127.18,1282.81,0,155.48),(2097.01,1284.32,0,155.76),
        (2090.72,1287.58,0,155.81),(2086.27,1297.44,0,None)]),
    ("wbentry","Monroe Avenue to Interstate 490",[
        (2048.58,1234.14,0,None),(2092.13,1229.04,0,156.07),(2118.11,1225.95,0,156.60)]),
    ("wbexit","Exit 18 Interstate 490 Westbound to Monroe Avenue",[
        (2118.11,1225.95,0,156.60),(2236.55,1212.71,0,None)]),
    ("ebentry","Monroe Avenue to Interstate 490 Eastbound",[
        (2174.37,1270.37,0,155.83),(2192.06,1264.14,0,155.32),(2200.67,1262.29,0,155.00),
        (2304.0,1250.02,0,None)]),
    ("ebexit","Exit 18 Interstate 490 Eastbound to Monroe Avenue",[
        (2086.27,1297.44,0,None),(2110.42,1300.97,0,155.96),(2130.88,1299.93,0,156.00),
        (2146.81,1295.42,0,155.93),(2157.69,1288.53,0,155.82),(2165.52,1280.0,0,155.73),
        (2174.37,1270.37,0,155.83)])]
FIELD_OBSERVATIONS=json.loads((SURVEY_INPUT.parent/"rochester-monroe-field-lidar.json").read_text())["profiles"]
for label,route,controls in FIELD_COURSES:
    samples={(s[1],s[2]):s[5] for s in FIELD_OBSERVATIONS["monroefield_"+label]}
    for x,z,tier,y in controls:
        if y is not None and samples.get((x,z))!=y:
            raise ValueError(f"unsurveyed Field Street control: {label} {(x,z)}")
    SPECS.append(("monroefield_"+label,route,.065,[(tuple(p[:3]),p[3]) for p in controls]))


def measured_knots(label, nodes, controls, spans):
    """Pavement observations only: retain exact existing branch/abutment ties."""
    doc = SURVEYED[label]
    if list(nodes) != list(map(tuple, doc["nodes"])):
        raise ValueError(f"{label}: survey course no longer follows its original grade-separated ports")
    fixed = [nodes[p] for p in controls]
    last = -9999
    result = []
    for station, x, z, cls, count, height in doc["observations"]:
        if min(abs(station-f) for f in fixed)<45 or station-last<23:
            continue
        span = next(s for s in spans if s[7]-.04<=station<=s[8]+.04)
        t = max(0,min(1,(station-span[7])/(span[8]-span[7])))
        level = span[4]+(span[5]-span[4])*t
        result.append([station,x,z,round(level,4),height])
        last = station
    return result


def measured_deck_bands(course):
    """Emit actual class-17 coverage, never infer a pier from a deck point."""
    obs=course["observations"]
    bands=[]
    for i,sample in enumerate(obs):
        if sample[3]!=17: continue
        station=sample[0]
        first=max(station-5, (station+obs[i-1][0])*.5 if i else station)
        last=min(station+5, (station+obs[i+1][0])*.5 if i+1<len(obs) else station)
        if bands and first-bands[-1][1]<.08:
            bands[-1][1]=last
        else:
            bands.append([first,last])
    return [[round(a,3),round(b,3)] for a,b in bands if b-a>.05]


def classified_bands(obs, classification):
    # Use the actual consecutive samples, never extend either end or join a
    # data gap. Rows are ~4.8 m apart; ROI/rejected classes break a series.
    bands=[]
    for pair in zip(obs,obs[1:]):
        a,b=pair
        if a[3]!=classification or b[3]!=classification or b[0]-a[0]>6: continue
        if bands and abs(a[0]-bands[-1][1])<.02: bands[-1][1]=b[0]
        else: bands.append([a[0],b[0]])
    return bands


def compile_paths(rows, specs=None):
    ports = collections.defaultdict(set)
    for row in rows:
        key = record_key(row)
        for i in (0, 2):
            ports[tuple(row[i:i+2]) + (row[4+i//2],)].add(key)
    pending = []
    owned = set()
    for profile_id, route, limit, controls in (SPECS if specs is None else specs):
        graph = make_graph(rows, route)
        station = 0.0
        spans = []
        nodes = {controls[0][0]: 0.0}
        for (begin, _), (end, _) in zip(controls, controls[1:]):
            for a,b,row in route_subpath(graph, begin, end):
                key = record_key(row)
                if key in owned:
                    raise ValueError(f"duplicate repaired row {profile_id} {key}")
                next_s = station+math.dist(a[:2], b[:2])
                spans.append([*a[:2],*b[:2],a[2],b[2],row[9],round(station,4),round(next_s,4)])
                owned.add(key)
                nodes[b]=next_s
                station=next_s
        pending.append((profile_id,route,limit,dict(controls),nodes,spans))

    paths=[]
    for profile_id,route,limit,controls,nodes,spans in pending:
        # Do not move unowned junctions: trim the repaired path or add the
        # verified entry arm to SPECS in the same change, as at Fairport.
        for p in nodes:
            if ports[p]-owned:
                if p in controls and controls[p] is not None:
                    raise ValueError(f"{profile_id} shifts unowned port {p}: {ports[p]-owned}")
                controls[p]=None
        knots=[[round(nodes[p],4),*p,y]for p,y in sorted(controls.items(),key=lambda kv:nodes[kv[0]])]
        if profile_id in SURVEYED:
            knots.extend(measured_knots(profile_id,nodes,controls,spans))
            knots.sort(key=lambda k:k[0])
        if len(knots)<2 or knots[0][0]!=0 or knots[-1][0]!=spans[-1][-1]:
            raise ValueError(f"{profile_id}: anchors miss entry or exit")
        paths.append([profile_id,route,limit,knots,spans])
    return paths


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--check",action="store_true")
    args=ap.parse_args()
    rows=[]
    for name in ("rochester.gis.gz","rochester-waterfront.gis.gz"):
        doc=json.loads(gzip.decompress((DATA/name).read_bytes()))
        rows.extend(r for entries in doc["roads"].values() for r in entries)
    manual=compile_paths(rows)
    from rochester_crossing_profiles import propose
    packs=[json.loads(gzip.decompress((DATA/name).read_bytes())) for name in ("rochester.gis.gz","rochester-waterfront.gis.gz")]
    additional=propose(rows,*packs,DATA,manual)
    paths=compile_paths(rows,SPECS+additional)
    parts=["## Generated with tools/bake_rochester_deck_repairs.py; use --check to verify.",
           "## Each record binds a grade-aware GIS course to surveyed or fitted deck controls.",
           "extends RefCounted","","const PATHS := ["]
    for profile in paths:
        pid,route,limit,knots,spans=profile
        parts.append("\t["+json.dumps(pid)+","+json.dumps(route)+","+str(limit)+",[")
        parts.extend("\t\t"+json.dumps(r,separators=(",",":"))+"," for r in knots)
        parts.append("\t],[")
        parts.extend("\t\t"+json.dumps(r,separators=(",",":"))+"," for r in spans)
        parts.append("\t]],")
        print(pid,len(spans),round(spans[-1][-1],1))
    parts.extend(["]", "", "const MEASURED_DECK_BANDS := {"])
    for label,doc in SURVEYED.items():
        parts.append("\t"+json.dumps(label)+":"+json.dumps(measured_deck_bands(doc),separators=(",",":"))+",")
    for label,obs in FIELD_OBSERVATIONS.items():
        bands=classified_bands(obs,17)
        if bands: parts.append("\t"+json.dumps(label)+":"+json.dumps(bands,separators=(",",":"))+",")
    parts.extend(["}", "", "const MEASURED_GROUND_BANDS := {"])
    for label,obs in FIELD_OBSERVATIONS.items():
        bands=classified_bands(obs,2)
        if bands: parts.append("\t"+json.dumps(label)+":"+json.dumps(bands,separators=(",",":"))+",")
    parts.extend(["}", ""])
    source="\n".join(parts)
    if args.check:
        if TARGET.read_text()!=source:
            raise SystemExit("road deck repair records are stale")
    else:
        TARGET.write_text(source)


if __name__=="__main__":
    main()
