#!/usr/bin/env python3
"""Design bounded vertical profiles along connected Rochester at-grade corridors.

This build-time process does not conflate nearby or grade-separated ports. It
moves pavement by bounded amounts and leaves collars around branches, grade
separations and individually surveyed profiles untouched. A savegame/mod
cannot accidentally apply the correction to a different frozen source pack.
"""
import argparse
from collections import defaultdict
import gzip
import hashlib
import json
import math
from pathlib import Path

import numpy as np

from bake_rochester_ordinary_alignment import DATA, grid, SOUTH_BASE, NORTH_WATERFRONT
from bake_rochester_deck_repairs import compile_paths, SPECS
from rochester_crossing_profiles import propose
PITCH = 2.0
CELL = 32
TARGET = DATA / 'rochester-network-alignment.json.gz'
PACKS = ('rochester.gis.gz', 'rochester-waterfront.gis.gz', 'rochester-municipal-roads.json.gz')
REGIONAL = 'rochester-regional-public-roads.json.gz'
REGIONAL_TARGET = DATA / 'rochester-regional-alignment.json.gz'
REGIONAL_INPUTS = (*PACKS, 'rochester-airport-public-roads.json.gz', 'rochester-dewitt-public-roads.json.gz',
                   'rochester-commodore-public-roads.json.gz', REGIONAL)
EXCLUDE = {'', 'Parking Lot', 'Walkway', 'El Camino Trail', 'Driveway', 'Unnamed Street', 'Private Road'}
def signature(r):
    return tuple(r[:4])+ (r[7],str(r[9]))
def covering(a,b,pad=0.0):
    for x in range(math.floor((min(a[0],b[0])-pad)/CELL),math.floor((max(a[0],b[0])+pad)/CELL)+1):
        for z in range(math.floor((min(a[1],b[1])-pad)/CELL),math.floor((max(a[1],b[1])+pad)/CELL)+1):
            yield x,z


def fit_profile(raw, station, is_freeway, legacy_freeway):
    """Blend a broad engineered profile into the source at genuine chain ends.

    Do not accept smoother-looking movements that create sharper joins or
    more over-limit grade on the actual 2 m height sequence. The baseline is
    the previous short-wave filter (rather than reverting a failed bid to DEM).
    """
    pitch = station[1]-station[0]
    def filter_(sigma_m):
        sigma = sigma_m/pitch
        radius = math.ceil(sigma*3-1e-7)
        k = np.arange(-radius, radius+1)
        weights = np.exp(-.5*(k/sigma)**2)
        weights /= weights.sum()
        return np.convolve(np.pad(raw, (radius, radius), mode='edge'), weights, mode='valid')
    def taper(lo, span):
        u = np.clip((np.minimum(station, station[-1]-station)-lo)/span, 0, 1)
        return u*u*(3-2*u)
    def bounded(sigma, fill, cut, lo, span):
        shift = filter_(sigma)-raw
        envelope = np.where(shift>0, fill, cut)
        return np.tanh(shift/envelope)*envelope*taper(lo, span)

    # Preserve the exact previous kernel (sample spacing was nominally 2 m).
    old = bounded((14 if legacy_freeway else 8)*pitch,
                  .27, .66, 10, 19)
    proposed = bounded(44 if is_freeway else 27,
                       1.00 if is_freeway else .62,
                       1.80 if is_freeway else 1.15, 13, 31)
    grade_guide = .04 if is_freeway else .12

    def risk(y):
        grade = np.abs(np.diff(y)/pitch)
        # Longitudinal curvature at a practical contact scale rather than
        # just two DEM cells. Also check max grade to catch an isolated ramp.
        arm = max(2, round(8/pitch))
        second = (y[2*arm:] + y[:-2*arm] - 2*y[arm:-arm])/(pitch*arm)**2
        return (float(grade.max()),
                float(np.maximum(0., grade-grade_guide).sum()*pitch),
                float(np.mean(second**2)))
    baseline = risk(raw+old)
    for blend in (1., .75, .50, .25):
        residual = old + blend * (proposed-old)
        candidate = risk(raw+residual)
        if (candidate[0] <= baseline[0]+.0035 and candidate[1] <= baseline[1]+.007
                and candidate[2] <= baseline[2]*.998):
            return residual, True
    return old, False

def bake(regional=False):
    blobs=[(DATA/name).read_bytes() for name in (REGIONAL_INPUTS if regional else PACKS)]
    packs=[json.loads(gzip.decompress(blob)) for blob in blobs]
    if regional:
        rows_by_tile=defaultdict(list)
        for pack in packs[:-1]:
            for tile, signatures in pack.get('retired_rows', {}).items():
                for retired in signatures:
                    rows_by_tile[tile]=[r for r in rows_by_tile[tile] if r[:10]!=retired]
            for tile, fragments in pack['roads'].items():
                rows_by_tile[tile].extend(fragments)
        rows=[r for tile in rows_by_tile.values() for r in tile]
        start_of_regional=len(rows)
        for tile in packs[-1]['roads'].values():
            for r in tile:
                rows.append([*r, {'road_class':packs[-1]['profiles'][r[9]][2]}])
    else:
        rows=[r for pack in packs for tile in pack['roads'].values() for r in tile]
        start_of_regional=0
    dem0=grid(packs[0]['heights'],SOUTH_BASE)
    dem1=grid(packs[1]['road_heights'],NORTH_WATERFRONT)
    def height(x,z):
        return (dem0 if z>=-SOUTH_BASE else dem1)((x,z))
    # Protect individual surveyed, river-crossing and checked crest profiles.
    extras=propose(rows,packs[0],packs[1],DATA,compile_paths(rows))
    protected={s[6] for p in compile_paths(rows,SPECS+extras) for s in p[4]}
    # Previous single-row ordinary fits reserve their exact source spans.
    # They are not elevated structures: buffering an entire feature ID
    # across the divided median incorrectly froze the opposite carriageway.
    ordinary_spans=set()
    for line in (DATA/'rochester_ordinary_alignment_records.gd').read_text().splitlines():
        if line.strip().startswith('['):
            w=json.loads(line.strip().rstrip(','))
            ordinary_spans.add(tuple(w[:6]))
    pilot=json.loads((DATA/'rochester-south-broad-pilot.json').read_text())
    for p in pilot['paths']:
        for e in p['segments']:
            protected.add(str(e[7]))
    barrier=set()
    ports=defaultdict(list)
    candidates={}
    for i,r in enumerate(rows):
        a,b=tuple(r[:2]),tuple(r[2:4])
        n=(a+(r[4],),b+(r[5],))
        ports[n[0]].append(i); ports[n[1]].append(i)
        # Conservative buffers around elevated pieces / specific authored decks.
        if r[4] or r[5] or str(r[9]) in protected:
            barrier.update(covering(a,b,float(r[6])+15))
            continue
        # Treat the old road graph as connectivity constraints, not curves
        # we can refit. The new correction tapers to zero at the old seam.
        if i<start_of_regional or signature(r) in ordinary_spans or r[7] in EXCLUDE or a==b or math.dist(a,b)<.1:continue
        if r[7] in ('I-490','East Main Street') and -100<min(a[0],b[0])<600 and -600<min(a[1],b[1])<500:continue
        if 4900<min(a[0],b[0])<5750 and 940<min(a[1],b[1])<1540:continue
        candidates[i]=n
    candidates={i:n for i,n in candidates.items() if not any(cell in barrier for cell in covering(n[0],n[1]))}
    def onward(i,p):
        ns=ports[p]
        if len(ns)!=2:return None
        j=ns[0] if ns[1]==i else ns[1]
        if j==i or j not in candidates or rows[j][7]!=rows[i][7]:return None
        return j
    remain=set(candidates)
    chains=[]
    def walk(start,entry):
        out=[]; i=start
        while i in remain:
            remain.remove(i)
            a,b=candidates[i]; fwd=(entry==a)
            exit=b if fwd else a
            out.append((i,entry,exit,fwd))
            j=onward(i,exit)
            if j is None:break
            entry,i=exit,j
        return out
    for i,(a,b) in candidates.items():
        if i in remain and (onward(i,a) is None or onward(i,b) is None):
            chains.append(walk(i,a if onward(i,a) is None else b))
    while remain:
        i=min(remain);chains.append(walk(i,candidates[i][0]))
    records=[]; length_changed=0; upgraded=0; upgraded_length=0.0; max_fill=0.0; max_cut=0.0
    for chain in chains:
        coords=np.array([r[1][:2] for r in chain]+[chain[-1][2][:2]])
        lengths=np.linalg.norm(np.diff(coords,axis=0),axis=1)
        station=np.r_[0.,np.cumsum(lengths)]
        length=station[-1]
        if length<60:continue
        s=np.linspace(0,length,math.ceil(length/PITCH)+1)
        x=np.interp(s,station,coords[:,0]);z=np.interp(s,station,coords[:,1])
        raw=np.fromiter((height(a,b) for a,b in zip(x,z)),dtype=float,count=len(s))
        source_row=rows[chain[0][0]]
        tags=source_row[10] if len(source_row)>10 and isinstance(source_row[10],dict) else {}
        major=source_row[7].startswith('I-')
        engineered=major or tags.get("road_class",tags.get("kind")) in ("freeway","highway")
        residual, is_upgrade = fit_profile(raw,s,engineered,major)
        if np.max(np.abs(residual))<.035:continue
        if is_upgrade:
            upgraded+=1
            upgraded_length+=length
        max_fill=max(max_fill,float(np.max(residual)))
        max_cut=max(max_cut,float(-np.min(residual)))
        for idx,(i,a,b,fwd) in enumerate(chain):
            left,right=station[idx:idx+2];n=max(1,math.ceil((right-left)/PITCH))
            y=np.rint(1000*np.interp(np.linspace(left,right,n+1),s,residual)).astype(int)
            # Preserve shared endpoint deltas even if only the adjacent piece moves.
            if not np.any(y):continue
            r=rows[i]; records.append([*r[:4],r[7],str(r[9]),(y if fwd else y[::-1]).tolist()])
            length_changed+=right-left
    records.sort(key=lambda r:(r[4],r[5],*r[:4]))
    body=dict(schema=1,source_sha=[hashlib.sha256(b).hexdigest() for b in blobs],rows=records)
    print(f'{len(records)} conditioned spans, {length_changed/1000:.2f} km; '
          f'{upgraded} stronger corridor fits / {upgraded_length/1000:.2f} km, peak fill/cut {max_fill:.3f}/{max_cut:.3f} m')
    return gzip.compress(json.dumps(body,separators=(',',':')).encode(),mtime=0)

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--check',action='store_true')
    parser.add_argument('--regional',action='store_true',help='bake only fresh regional spans without changing the legacy profiles')
    args=parser.parse_args();out=bake(args.regional)
    target=REGIONAL_TARGET if args.regional else TARGET
    if args.check:
        if gzip.decompress(target.read_bytes())!=gzip.decompress(out):raise SystemExit('baked alignment stale')
    else:target.write_bytes(out)
