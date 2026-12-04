#!/usr/bin/env python3
"""Cook exact GIS-grade chains for the South/Broad pilot. No GIS refresh or package install."""
import argparse
import collections
import gzip
import hashlib
import heapq
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PACK = ROOT / "ff27/data/rochester/rochester.gis.gz"
TARGET = ROOT / "ff27/data/rochester/rochester-south-broad-pilot.json"
BROAD = "S-31"
SOUTH = "South Avenue"
FREEWAY = "I-490"
ONRAMP = "South Avenue to Interstate 490 Eastbound"
# Anchor XYZ tuple means X,Z, source grade. Second value is absolute gameplay
# deck height, or null to tie to the imported height exactly.
SPECS = [
    ("broad_aqueduct", BROAD, [
        ((104.60,-184.00,0),None),((195.60,-186.72,0),159.88),((207.81,-187.01,1),160.09),
        ((256.00,-188.52,1),160.30),((322.05,-191.12,1),160.40),((364.61,-193.46,0.48),160.32),
        ((404.04,-200.01,0),None)]),
    ("south_avenue", SOUTH, [
        ((432.40,109.69,0),None),((433.71,148.53,0),155.47),((439.64,185.62,0),153.30),
        ((446.00,208.61,0),152.51),((453.75,231.86,0),152.34),
        ((455.18,240.69,0),152.52),((457.22,253.65,0),153.23),
        ((458.57,262.36,0),153.58),((462.73,283.17,0),154.82),((469.94,299.85,0),156.05),
        ((502.64,347.55,0),158.00),((511.19,368.27,0),None),
        ((512.68,380.66,0),159.21),((515.18,397.19,1),159.31),((518.60,420.75,0),158.94),
        ((530.16,478.14,0),None)]),
    ("south_to_490_east", ONRAMP, [
        ((427.22,142.66,0),None),((435.86,197.29,0),152.69),((437.73,207.80,0),152.37),
        ((441.11,227.36,0),152.31),((445.76,253.18,0),153.30),
        ((456.52,307.43,0),154.44),((462.62,328.52,0),155.27),((480.63,361.88,0),154.05),((496.63,381.05,0),153.47),
        ((515.18,397.19,0),153.30),((536.61,412.09,0),153.16),((559.74,422.14,0),153.29),
        ((661.06,433.42,0),None)]),
    ("490_east", FREEWAY, [
        ((-36.55,145.21,0),None),((0.0,156.51,0),157.38),((20.20,162.76,0),158.28),
        ((99.26,182.91,0.65),160.87),((142.63,191.04,1),161.94),((156.73,193.15,1),162.20),
        ((211.53,200.08,1),162.80),((243.74,203.53,1),162.76),((279.21,206.75,1),162.48),
        # The shared frontage port already agrees within ~0.4 m; it stays tied.
        ((360.46,213.84,1),None),
        ((384.15,216.36,1),160.23),((427.73,223.05,1),159.31),
        ((453.75,231.86,1),158.75),((478.14,243.18,0),158.15),
        ((498.77,256.00,0),157.64),((521.65,270.22,0),157.22),((532.62,278.67,0),None)]),
    ("490_west_structure", FREEWAY, [
        ((8.19,140.71,0),None),((40.94,153.07,0.25),158.56),((90.58,166.18,0.61),160.08),
        ((100.38,167.93,0.68),160.36),((144.50,175.53,1),161.52),((190.27,182.41,1),162.26),
        ((203.81,184.05,1),162.39),((245.42,188.91,1),162.58),((280.13,192.88,1),162.40),
        ((315.74,196.55,1),161.90),((359.33,200.57,1),160.91),((398.93,204.36,1),160.12),
        ((417.03,206.04,1),159.69),((427.01,206.91,1),159.35),((446.00,208.61,1),158.69),
        ((454.85,209.55,0),158.38),
        ((476.14,213.33,0),None)]),
    ("490_west_monroe_join", "Monroe Avenue to Interstate 490 Westbound", [
        ((315.74,196.55,1),161.90),((346.96,195.08,1),161.17),((359.84,194.48,1),160.79),
        ((400.68,195.30,1),160.05),((427.65,196.81,1),None)]),
]
STRUCTURES = [
    {"id":"erie_aqueduct", "kind":"masonry_arch", "bin":"2256078",
     "path":"broad_aqueduct","from":[207.81,-187.01],"to":[340.9,-192.22],"half_width_m":6.4,
     "arches":7,"historical_lower_bin":"2256077","over":"Genesee River"},
    {"id":"south_ramp_overpass", "kind":"plate_girder","path":"south_avenue",
     "from":[512.68,380.66],"to":[518.60,420.75],"half_width_m":4.7,
     "over":"south_to_490_east"},
    {"id":"downtown_490_east", "kind":"plate_girder","bin":"1050121",
     "path":"490_east","from":[431,224],"to":[470,239],"half_width_m":5.55,
     "over":"south_avenue"},
    {"id":"downtown_490_west", "kind":"plate_girder","bin":"1050122",
     "path":"490_west_structure","from":[432,207.3],"to":[462,210.7],"half_width_m":5.55,
     "over":"south_avenue"},
]
PROBES = {
    "aqueduct_deck":[244,-188.13,1,BROAD,"aqueduct_deck"],
    "aqueduct_valley":[244,-188.13,0,BROAD,"river_valley"],
    "aqueduct_tile_line":[256,-188.52,1,BROAD,"tile_boundary"],
    "south_ramp_upper":[515.18,397.19,1,SOUTH,"ramp_upper"],
    "south_ramp_lower":[515.18,397.19,0,ONRAMP,"ramp_lower"],
    "south_490_east_upper":[453.75,231.86,1,FREEWAY,"freeway_upper"],
    "south_490_east_lower":[453.75,231.86,0,SOUTH,"freeway_lower"],
    "south_490_west_upper":[446.0,208.61,1,FREEWAY,"freeway_upper"],
    "south_490_west_lower":[446.0,208.61,0,SOUTH,"freeway_lower"],
    "south_grade":[497.5,338.3,0,SOUTH,"at_grade"],
}
def record_key(row):
    return tuple(row[:6])+(row[7],row[9])

def make_graph(rows, route):
    graph=collections.defaultdict(list)
    for row in rows:
        if row[7]!=route:
            continue
        a=tuple(row[:2])+(row[4],)
        b=tuple(row[2:4])+(row[5],)
        if math.dist(a[:2],b[:2])<.01:
            continue
        graph[a].append((b,row))
        graph[b].append((a,row))
    return graph

def route_subpath(graph, start, stop):
    queue=[(0,start)]
    seen={start:(0,None,None)}
    while queue:
        dist,here=heapq.heappop(queue)
        if here==stop:
            out=[]
            while here!=start:
                _,previous,row=seen[here]
                out.append((previous,here,row))
                here=previous
            return out[::-1]
        for other,row in graph.get(here,()):
            nd=dist+math.dist(here[:2],other[:2])
            if other not in seen or nd<seen[other][0]:
                seen[other]=(nd,here,row)
                heapq.heappush(queue,(nd,other))
    raise ValueError(f"No exact grade-tag path {start} → {stop}")

def compile_asset(gis):
    roads=json.loads(gzip.decompress(gis))["roads"]
    rows=[row for values in roads.values() for row in values]
    ports=collections.defaultdict(list)
    for r in rows:
        for i in (0,2):
            ports[tuple(r[i:i+2])+(r[4+i//2],)].append(r)
    profiles=[]
    all_bound=set()
    for pid,route,anchors in SPECS:
        g=make_graph(rows,route)
        cursor=0.0
        result=[]
        nodes={}
        for (begin,_),(end,_) in zip(anchors,anchors[1:]):
            nodes[begin]=cursor
            for a,b,r in route_subpath(g,begin,end):
                end_s=cursor+math.dist(a[:2],b[:2])
                result.append([*a[:2],*b[:2],a[2],b[2],r[6],r[9],round(cursor,4),round(end_s,4)])
                nodes[b]=end_s
                cursor=end_s
                all_bound.add(record_key(r))
        explicit=dict(anchors)
        profiles.append({'id':pid,'route':route,'segments':result,'_nodes':nodes,'_explicit':explicit})
    for path in profiles:
        nodes=path.pop('_nodes')
        explicit=path.pop('_explicit')
        for node,s in nodes.items():
            # Untouched merges and alleys remain at their original heights.
            peers=[r for r in ports[node] if record_key(r) not in all_bound]
            if peers:
                explicit[node]=None
        path['knots']=[[round(nodes[p],4),*p,y] for p,y in sorted(explicit.items(),key=lambda a:nodes[a[0]])]
    validate_profiles(profiles)
    return {'format':1,'id':'south-broad-v1','geometry_epoch':1,'base_sha256':hashlib.sha256(gis).hexdigest(),
             'profiles_are_game_geometry':True,
            'elevation_control':{'platform':'USGS 3DEP NY_FEMAR2_Central_3_2018',
                'url':'https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/ept.json',
                'datum':'NAVD88 vertical metres; source EPT horizontal coordinate transformed to local game X/Z',
                'classes':[2,17],'measurement':'Rounded nearby laser-return medians; under-deck ramp tie interpolated',
                'controller':'Absolute gameplay controls fit the released terrain; legacy endpoint ties remain pinned'},'frontage_bindings':['437631564','437631914','437631563','800009975','438237671'],'paths':profiles,'structures':STRUCTURES,'probes':PROBES}

def validate_profiles(profiles):
    """Reject topology/station errors and courtyard grade mixups before publishing."""
    ids=set()
    peers=collections.defaultdict(list)
    for fit in profiles:
        for knot in fit['knots']:
            peers[tuple(knot[1:4])].append((fit['id'],knot[4]))
    for path in profiles:
        if path['id'] in ids:
            raise ValueError(f"duplicate profile {path['id']}")
        ids.add(path['id'])
        seg=path['segments']
        knots=path['knots']
        if not seg or len(knots)<2:
            raise ValueError(f"{path['id']} has an unbound entry or exit")
        for port in (knots[0],knots[-1]):
            matches=[y for name,y in peers[tuple(port[1:4])] if name!=path['id']]
            if port[4] is not None and (not matches or any(y!=port[4] for y in matches)):
                raise ValueError(f"{path['id']} has an unattached fixed endpoint {port[1:4]}")
        if knots[0][0]!=0.0 or knots[-1][0]!=seg[-1][9]:
            raise ValueError(f"{path['id']} controls don't span its full path")
        node_station={(r[0],r[1],r[4]):r[8] for r in seg}
        node_station[tuple(seg[-1][2:4])+(seg[-1][5],)]=seg[-1][9]
        if any(node_station[tuple(k[1:4])]!=k[0] for k in knots):
            raise ValueError(f"{path['id']} control no longer on a source centerline port")
        for previous,current in zip(seg,seg[1:]):
            if (previous[2:4],previous[5],previous[9])!=(current[:2],current[4],current[8]):
                raise ValueError(f"{path['id']} contains an open grade-aware or station seam")
        if any(r[8]>=r[9] or not r[7] for r in seg):
            raise ValueError(f"{path['id']} contains a zero-length or unidentified source row")
    upper=next(p for p in profiles if p['id']=='south_avenue')
    lower=next(p for p in profiles if p['id']=='south_to_490_east')
    def crossing(path,grade):
        return next(k[4] for k in path['knots'] if k[1:4]==[515.18,397.19,grade])
    if not crossing(upper,1)-crossing(lower,0)>=5.05:
        raise ValueError('South Avenue lost its separately controlled lower ramp')

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--check',action='store_true')
    options=p.parse_args()
    data=compile_asset(PACK.read_bytes())
    output=json.dumps(data,indent=2,sort_keys=True)+'\n'
    if options.check:
        if TARGET.read_text()!=output:
            raise SystemExit('Cooked corridor is stale')
    else:
        TARGET.write_text(output)
    for route in data['paths']:
        print(route['id'],len(route['segments']),f"{route['segments'][-1][-1]:.1f}m", [(k[1],k[2],k[4]) for k in route['knots']])
if __name__=="__main__":
    main()
