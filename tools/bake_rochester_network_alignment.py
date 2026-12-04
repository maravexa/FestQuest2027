#!/usr/bin/env python3
"""Fit short DEM ripples across *connected* Rochester at-grade road segments.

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
PACKS = ('rochester.gis.gz', 'rochester-waterfront.gis.gz')
EXCLUDE = {'', 'Parking Lot', 'Walkway', 'El Camino Trail', 'Driveway', 'Unnamed Street', 'Private Road'}
def signature(r):
    return tuple(r[:4])+ (r[7],str(r[9]))
def covering(a,b,pad=0.0):
    for x in range(math.floor((min(a[0],b[0])-pad)/CELL),math.floor((max(a[0],b[0])+pad)/CELL)+1):
        for z in range(math.floor((min(a[1],b[1])-pad)/CELL),math.floor((max(a[1],b[1])+pad)/CELL)+1):
            yield x,z

def bake():
    blobs=[(DATA/name).read_bytes() for name in PACKS]
    packs=[json.loads(gzip.decompress(blob)) for blob in blobs]
    rows=[r for pack in packs for tile in pack['roads'].values() for r in tile]
    dem0=grid(packs[0]['heights'],SOUTH_BASE)
    dem1=grid(packs[1]['road_heights'],NORTH_WATERFRONT)
    def height(x,z):
        return (dem0 if z>=-SOUTH_BASE else dem1)((x,z))
    # Protect individual surveyed, river-crossing and checked crest profiles.
    extras=propose(rows,*packs,DATA,compile_paths(rows))
    protected={s[6] for p in compile_paths(rows,SPECS+extras) for s in p[4]}
    for line in (DATA/'rochester_ordinary_alignment_records.gd').read_text().splitlines():
        if line.strip().startswith('['):
            protected.add(json.loads(line.strip().rstrip(','))[5])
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
        if r[7] in EXCLUDE or a==b or math.dist(a,b)<.1:continue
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
    records=[]; length_changed=0
    for chain in chains:
        coords=np.array([r[1][:2] for r in chain]+[chain[-1][2][:2]])
        lengths=np.linalg.norm(np.diff(coords,axis=0),axis=1)
        station=np.r_[0.,np.cumsum(lengths)]
        length=station[-1]
        if length<60:continue
        s=np.linspace(0,length,math.ceil(length/PITCH)+1)
        x=np.interp(s,station,coords[:,0]);z=np.interp(s,station,coords[:,1])
        raw=np.fromiter((height(a,b) for a,b in zip(x,z)),dtype=float,count=len(s))
        # A smooth convolution does not introduce oscillation like an unrestricted
        # cubic. Apply the residual, not absolute DEM heights, to preserve the
        # production street cut/pavement offset and junction height callbacks.
        major=rows[chain[0][0]][7].startswith('I-')
        sigma=14 if major else 8
        k=np.arange(-3*sigma,3*sigma+1);weights=np.exp(-.5*(k/sigma)**2);weights/=weights.sum()
        smooth=np.convolve(np.pad(raw,(3*sigma,3*sigma),mode='edge'),weights,mode='valid')
        residual=smooth-raw
        # Bound elevations smoothly. Above-road max stays below the terrain guard;
        # downward corrections stay within the existing ground-cut envelope.
        cap=np.where(residual>0,.27,.66)
        residual=cap*np.tanh(residual/cap)
        t=np.clip((np.minimum(s,length-s)-10)/19,0,1); residual*=t*t*(3-2*t)
        if np.max(np.abs(residual))<.035:continue
        for idx,(i,a,b,fwd) in enumerate(chain):
            left,right=station[idx:idx+2];n=max(1,math.ceil((right-left)/PITCH))
            y=np.rint(1000*np.interp(np.linspace(left,right,n+1),s,residual)).astype(int)
            # Preserve shared endpoint deltas even if only the adjacent piece moves.
            if not np.any(y):continue
            r=rows[i]; records.append([*r[:4],r[7],str(r[9]),(y if fwd else y[::-1]).tolist()])
            length_changed+=right-left
    records.sort(key=lambda r:(r[4],r[5],*r[:4]))
    body=dict(schema=1,source_sha=[hashlib.sha256(b).hexdigest() for b in blobs],rows=records)
    print(f'{len(records)} conditioned source segments, {length_changed/1000:.2f} km in eligible continuous sections')
    return gzip.compress(json.dumps(body,separators=(',',':')).encode(),mtime=0)

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--check',action='store_true')
    args=parser.parse_args();out=bake()
    if args.check:
        if gzip.decompress(TARGET.read_bytes())!=gzip.decompress(out):raise SystemExit('baked alignment stale')
    else:TARGET.write_bytes(out)
