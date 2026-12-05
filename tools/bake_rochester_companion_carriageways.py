#!/usr/bin/env python3
"""Compile I-490/Allen Creek mainlines, Linden ramps, Browncroft and NY-104.

All controls bind exact NYS Streets coordinates and layers; they are NOT nearest
road matches. Absolute metres are medians from the vendored 2018 USGS 3DEP
class-2 asphalt and class-17 bridge deck observations. Only on the Browncroft
span, where ground returns are for NY-286 below, borrow the opposite deck's
class-17 median at the same transverse station. Null ends preserve the outer
gameplay approach.
"""
import argparse, gzip, json, math
from bake_rochester_deck_repairs import DATA, compile_paths
from pathlib import Path

GROUND = Path(__file__).parent / 'data/rochester-bridge-ground-lidar.json.gz'
BRIDGES = GROUND.with_name('rochester-bridge-inventory-lidar.json.gz')
BAY = GROUND.with_name('rochester-ny104-bay-lidar.json')
OUT = DATA / 'rochester_companion_carriageways.gd'
# XY/relative level in travel-chain order. 'deck' is the only lateral transfer.
SPECS = [
    ('allen_east', 'I-490', [(6841.75,2515.38,0,None),
       (6943.81,2621.62,.56,'ground'),(6978.13,2657.89,.75,'ground'),
       (7001.58,2687.61,.89,'ground'),(7018.12,2711.56,1,'ground'),
       (7033.38,2737.37,.54,'ground'),(7049.05,2768.52,0,'ground'),
       (7061.09,2798.45,0,None)]),
    ('allen_west', 'I-490', [(6909.51,2563.,0,None),
       (6980.08,2633.72,.56,'ground'),(7023.09,2687.03,.94,'ground'),
       (7028.68,2695.99,1,'ground'),(7036.99,2709.35,0,'ground'),
       (7043.28,2719.55,0,'ground'),(7062.2,2756.13,0,None)]),
    # Linden's eastbound exit changes street name *at* the creek crossing.
    # Preserve the single surveyed vertex on both aliases. Both outer fork
    # noses tie to their unchanged branches or freeway carriageways.
    ('allen_exit', 'Exit 23 Interstate 490 Eastbound to Linden Avenue', [
       (6841.75,2515.38,0,None),(6946.63,2649.60,.63,'ground'),
       (6962.02,2671.08,.72,'ground'),(6997.04,2738.16,1,'ground')]),
    ('allen_exit_tail', 'Exit 23 Interstate 490 Eastbound to Linden', [
       (6997.04,2738.16,1,'ground'),(7010.04,2763.23,0,None)]),
    ('allen_entry', 'Linden Avenue to Interstate 490 Westbound', [
       (6909.51,2563.,0,None),(6972.73,2615.60,.47,'ground'),
       (7037.08,2684.57,1,'ground'),(7061.41,2709.42,.77,'ground'),
       (7140.85,2769.62,.12,'ground'),(7153.63,2783.23,0,None)]),
    ('browncroft_north', 'S-590', [(6024.99,-429.06,0,None),
       (6033.61,-380.67,0,'ground'),(6039.63,-352.22,1,'ground'),
       (6044.79,-328.23,1,'deck'),(6052.61,-293.39,0,'ground'),
       (6060.78,-256.,0,'ground'),(6070.76,-210.35,0,None)]),
]

def compile_asset():
    pack=json.loads(gzip.decompress((DATA/'rochester.gis.gz').read_bytes()))
    north=json.loads(gzip.decompress((DATA/'rochester-waterfront.gis.gz').read_bytes()))
    tiles_by_key={k:pack['roads'].get(k,[])+north['roads'].get(k,[])
                  for k in pack['roads'].keys()|north['roads'].keys()}
    rows=[r for tile in tiles_by_key.values() for r in tile]
    samples=json.loads(gzip.decompress(GROUND.read_bytes()))['observations']['ground']
    ground={(r[1],r[2]):r[4] for r in samples if r[3]>=6 and r[5]<.6}
    span=json.loads(gzip.decompress(BRIDGES.read_bytes()))['observations']['1026059']
    specs=[]
    for label,route,points in SPECS:
        controls=[]
        for x,z,g,method in points:
            h=None
            if method=='ground': h=ground[(x,z)]
            if method=='deck':
                other=min(span,key=lambda r: abs(r[2]-z))
                assert abs(z-other[2])<.1 and math.dist((x,z),other[1:3])<18
                h=other[4]
            controls.append(((x,z,g),h))
        specs.append((label,route,.045,controls))
    bay=json.loads(BAY.read_text())
    surveyed={(x,z,cls):y for x,z,cls,count,y,p80 in bay['observations'] if count>=6 and p80<.6}
    for label,course in bay['courses'].items():
        specs.append((label,'S-104',.045,[((x,z,g),None if cls is None else surveyed[x,z,cls])
                                         for x,z,g,cls in course['nodes']]))
    paths=compile_paths(rows,specs)
    for label,route,limit,knots,edges in paths:
        if label not in bay['courses']:continue
        for x,z,cls,source_id in bay['courses'][label]['interior']:
            matches=[]
            for ax,az,bx,bz,ga,gb,ident,sa,sb in edges:
                if ident!=source_id:continue
                dx,dz=bx-ax,bz-az
                t=((x-ax)*dx+(z-az)*dz)/(dx*dx+dz*dz)
                if 0<t<1 and math.dist((x,z),(ax+dx*t,az+dz*t))<.02:
                    matches.append([round(sa+(sb-sa)*t,4),x,z,ga+(gb-ga)*t,surveyed[x,z,cls]])
            if len(matches)!=1:raise ValueError(f'{label}: ambiguous measured station {x,z,source_id}')
            knots.extend(matches)
        knots.sort(key=lambda k:k[0])
    ids={e[6] for p in paths for e in p[4]}
    tiles=sorted(k for k,v in tiles_by_key.items() if any(r[9] in ids for r in v))
    fmt=lambda obj: json.dumps(obj,separators=(',',':'))
    return ('## Generated by tools/bake_rochester_companion_carriageways.py; --check to verify.\n'
            'extends RefCounted\nconst TILES := '+fmt(tiles)+'\nconst PATHS := [\n'+
            ',\n'.join('\t['+','.join(map(fmt,p[:3]))+',\n\t\t'+fmt(p[3])+',\n\t\t'+fmt(p[4])+']' for p in paths)+'\n]\n')

if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--check',action='store_true')
    text=compile_asset()
    if ap.parse_args().check:
        if OUT.read_text()!=text: raise SystemExit('stale companion-carriageway controls')
    else: OUT.write_text(text)
