#!/usr/bin/env python3
"""Bind a bounded set of City bicycle and existing-crosswalk facts to the NYS pack.

Inputs: ArcGIS Bike Markings (3) and replacement inventory (1) JSON snapshots
using outSR=26918, or stable fixtures with the same fields. Do not distribute
those snapshots: the output is only original game keys and source record IDs.
"""
from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import math
from pathlib import Path

BIKE_URL = 'https://maps.cityofrochester.gov/server/rest/services/StreetDesign/Bicycle_Facilities/FeatureServer/3'
WALK_URL = 'https://maps.cityofrochester.gov/server/rest/services/Hosted/Public_Web_Map/FeatureServer/1'
# Hand reviewed source cohort. Excludes sharrows, trail/blvd/track, contra-flow,
# unknown one-sided arrangements, and bridges/turn bays. Layout is authored.
PILOTS = {
    2: ('University Avenue', 'University Avenue', 'both'),
    13: ('South Avenue', 'South Avenue', 'both'),
    17: ('Lyell Avenue', 'Lyell Avenue', 'both'),
    23: ('Broadway', 'Broadway', 'one'),
    35: ('Central Avenue', 'Central Avenue', 'both'),
    72: ('Andrews Street', 'Andrews Street', 'both'),
    77: ('North Chestnut Street', 'North Chestnut Street', 'both'),
    79: ('Court Street', 'Court Street', 'both'),
    81: ('South Fitzhugh Street', 'South Fitzhugh Street', 'both'),
    83: ('South Plymouth Avenue', 'South Plymouth Avenue', 'both'),
    85: ('Troup Street', 'Troup Street', 'one'),
    86: ('West Main Street', 'West Main Street', 'both'),
    87: ('Woodbury Boulevard', 'S-31', 'both'),
    472: ('Andrews Street', 'Andrews Street', 'both'),
    492: ('West Main Street', 'West Main Street', 'both'),
    494: ('Woodbury Boulevard', 'S-31', 'both'),
    978: ('Woodbury Boulevard', 'S-31', 'both'),
}
CARDINAL = {'North': (0, -1), 'South': (0, 1), 'West': (-1, 0), 'East': (1, 0)}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def points(feature, origin):
    return [[(a-origin[0], origin[1]-b) for a,b,*_ in path] for path in feature['geometry']['paths']]


def source(path):
    blob = json.loads(path.read_bytes())
    if blob.get('spatialReference',{}).get('latestWkid') != 26918 or blob.get('exceededTransferLimit'):
        raise ValueError(f'{path}: require complete NAD83 UTM 18N source snapshot')
    return blob['features']


def clamp(k,min_=0.0,max_=1.0):
    return max(min_, min(k,max_))


def row_key(row):
    return f'{row[9]}@' + ','.join(str(round(coord*100)) for coord in row[:4])


def bike_spans(feature, roads, origin, expected_route, side):
    for a,b,c,d,h1,h2,width,route,oneway,roadid,*_ in roads:
        if route != expected_route or max(abs(h1),abs(h2)) > 0.001 or width < 4.17:
            continue
        if (side=='one' and oneway not in ('FT','TF')) or (side=='both' and oneway):
            continue
        u,v=c-a,d-b
        length=math.hypot(u,v)
        if length < 0.35:
            continue
        hits=[]
        for path in points(feature,origin):
            for (ax,az),(bx,bz) in zip(path,path[1:]):
                sx,sz=bx-ax,bz-az
                size=math.hypot(sx,sz)
                if size < 0.20 or abs((u*sx+v*sz)/(size*length))<0.91:
                    continue
                ta=((ax-a)*u+(az-b)*v)/(length*length)
                tb=((bx-a)*u+(bz-b)*v)/(length*length)
                first=max(0,min(ta,tb)); last=min(1,max(ta,tb))
                if last-first < 0.001:
                    continue
                t=(first+last)*0.5
                mx,mz=a+t*u,b+t*v
                t_line=clamp(((mx-ax)*sx+(mz-az)*sz)/(size*size))
                if math.hypot(mx-(ax+t_line*sx),mz-(az+t_line*sz))>6.5:
                    continue
                hits.append((first,last))
        if not hits:
            continue
        merged=[]
        for lo,hi in sorted(hits):
            if merged and lo-merged[-1][1]<0.20/length:
                merged[-1][1]=max(hi,merged[-1][1]); continue
            merged.append([lo,hi])
        row=[a,b,c,d,h1,h2,width,route,oneway,roadid]
        for lo,hi in merged:
            if (hi-lo)*length>=0.40:
                yield row_key(row), lo, hi, length


def match_crosswalks(county,roads,features,origin):
    eligible=[]
    for f in features:
        a=f['attributes']; leg=a.get('legdirecti')
        if not str(a.get('includes','')).startswith('X-Walk') or leg not in CARDINAL:
            continue
        v=[p for path in points(f,origin) for p in path]
        if len(v)<2: continue
        p=(sum(x for x,z in v)/len(v),sum(z for x,z in v)/len(v))
        eligible.append((int(a['fid']),str(a['type_']),p,CARDINAL[leg]))
    index={}
    for row in roads:
        index.setdefault(row[9],[]).append(row)
    results={}
    used={}
    for site in county:
        cx,cz=site['world']; potential=[]
        for roadid in site['axes']:
            out=None
            for ax,az,bx,bz,h1,h2,*_ in index.get(roadid,[]):
                if max(abs(h1),abs(h2))>0.001: continue
                if math.hypot(ax-cx,az-cz)<0.03: dx,dz=bx-ax,bz-az
                elif math.hypot(bx-cx,bz-cz)<0.03: dx,dz=ax-bx,az-bz
                else: continue
                length=math.hypot(dx,dz)
                if length>=0.5:
                    out=(dx/length,dz/length); break
            if not out: continue
            ux,uz=out
            for fid,sty,(x,z),(dx,dz) in eligible:
                a,b=x-cx,z-cz
                t=a*ux+b*uz
                cross=abs(a*uz-b*ux)
                dot=ux*dx+uz*dz
                # A reviewed real marking on the matching side of this junction,
                # not a replacement proposal used to synthesize a new location.
                if 1.0<t<24.0 and cross<5.0 and dot>0.64:
                    potential.append((cross+0.05*abs(t-8.5)+(1-dot)*3.0, fid, roadid, sty))
        for score,fid,roadid,sty in sorted(potential):
            key=f'{site["county_id"]}@{roadid}'
            if key in results or fid in used:
                continue
            results[key]=[fid,sty]
            used[fid]=score
    return results


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('bike',type=Path)
    parser.add_argument('walk',type=Path)
    parser.add_argument('gis',type=Path)
    parser.add_argument('county',type=Path)
    parser.add_argument('output',type=Path)
    args=parser.parse_args()
    gis=json.loads(gzip.decompress(args.gis.read_bytes()))
    roads=[r for tile in gis['roads'].values() for r in tile]
    found={int(f['attributes']['OBJECTID']):f for f in source(args.bike)}
    crosses=source(args.walk)
    county=[json.loads(line.strip().rstrip(',')) for line in args.county.read_text().splitlines() if line.lstrip().startswith('{"county_id"')]
    bike={}; selected={}; lengths={}
    for fid, (street,route,side) in PILOTS.items():
        f=found.get(fid)
        if not f or str(f['attributes'].get('Type'))!='Bike Lanes':
            raise ValueError(f'Expected source feature {fid} not found or changed type')
        name=str(f['attributes'].get('Name','')).lower()
        if any(word in name for word in ('sharrow','contraflow','contra-flow','shared use','buffered')):
            raise ValueError(f'Feature {fid} became ambiguous: {name}')
        count=0
        length=0
        for key,a,b,span in bike_spans(f,roads,gis['origin'],route,side):
            count+=1
            length+=(b-a)*span
            bike.setdefault(key,[]).append([fid,round(a,5),round(b,5)])
        if count:
            selected[fid]=[street,f['attributes']['From_'],f['attributes']['To_'],side]
            lengths[fid]=round(length,1)
    crossing=match_crosswalks(county,roads,crosses,gis['origin'])
    def fmt(val): return json.dumps(val,ensure_ascii=False,separators=(',',':'),sort_keys=True)
    lines=['## Generated by tools/bake_rochester_active_transportation.py.',
           '## Modified location/route bindings only; no City source geometry is bundled.',
           'extends RefCounted', '', f'const GIS_SHA := {fmt(digest(args.gis))}',
           f'const BIKE_URL := {fmt(BIKE_URL)}',f'const CROSSWALK_URL := {fmt(WALK_URL)}',
           f'const BIKE_SHA := {fmt(digest(args.bike))}',f'const CROSSWALK_SHA := {fmt(digest(args.walk))}',
           f'const SOURCE_COUNTS := {fmt({"bike":len(found),"crosswalk":len(crosses)})}',
           'const BIKE_FEATURES := {']
    lines += [f'\t{key}: {fmt(value)},' for key,value in sorted(selected.items())]+['}','const BIKE_ROWS := {']
    lines += [f'\t{fmt(key)}: {fmt(value)},' for key,value in sorted(bike.items())]+['}','const CROSSWALKS := {']
    lines += [f'\t{fmt(key)}: {fmt(value)},' for key,value in sorted(crossing.items())]+['}','']
    args.output.write_text('\n'.join(lines))
    print(f'{len(selected)} bicycle features / {len(bike)} row keys / {sum(lengths.values()):.1f}m nominal source overlap')
    print(f'{len(crossing)} crosswalk legs across {len({k.split("@")[0] for k in crossing})} generic recorded signal locations')


if __name__=='__main__':
    main()
