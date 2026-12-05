#!/usr/bin/env python3
"""Export a portable, exact 2 m Park/Oxford provider input; not a physical road surface."""
import argparse
import base64
import gzip
import hashlib
import json
import struct
from pathlib import Path

import numpy as np

def main():
    command=argparse.ArgumentParser(description=__doc__)
    command.add_argument('output',type=Path,help='new raw float32 little-endian output file')
    args=command.parse_args()
    source=Path(__file__).resolve().parents[1]/'ff27/data/rochester'
    gis=(source/'rochester.gis.gz').read_bytes()
    base=json.loads(gzip.decompress(gis))
    grid=np.frombuffer(base64.b64decode(base['heights']),dtype='<i2')
    grid=grid.reshape(base['height'],base['width']).astype(np.float32)*0.1
    packed=gzip.decompress((source/'rochester-terrain-detail.bin.gz').read_bytes())
    magic,regions,_,base_sha=struct.unpack_from('<4sHH32s',packed,0)
    if magic!=b'FQTD' or hashlib.sha256(gis).digest()!=base_sha:
        raise SystemExit('The measured terrain does not match the base GIS.')
    x=np.arange(1792,2304,2); z=np.arange(256,768,2)
    gx=(x+9216)/16; gz=(z+6144)/16
    ix,iz=gx.astype(int),gz.astype(int); fx,fz=(gx-ix)[None,:],(gz-iz)[:,None]
    top=grid[np.ix_(iz,ix)]*(1-fx)+grid[np.ix_(iz,ix+1)]*fx
    bottom=grid[np.ix_(iz+1,ix)]*(1-fx)+grid[np.ix_(iz+1,ix+1)]*fx
    ground=top*(1-fz)+bottom*fz
    offset=40
    for _ in range(regions):
        x0,z0,nx,nz=struct.unpack_from('<iiHH',packed,offset); offset+=12
        if x0<=x[0]<=x[-1]<=x0+2*(nx-1) and z0<=z[0]<=z[-1]<=z0+2*(nz-1):
            residual=np.frombuffer(packed,dtype='<i2',offset=offset,count=nx*nz).reshape(nz,nx)
            ground+=residual[np.ix_((z-z0)//2,(x-x0)//2)]*.05
            break
        offset+=nx*nz*2
    else:
        raise SystemExit('Park/Oxford is not covered by the measured source data.')
    with args.output.open('xb') as dest:
        dest.write(ground.astype('<f4').tobytes())
    print(f"Park/Oxford: {ground.shape[0]} x {ground.shape[1]} samples, {ground.min():.3f}–{ground.max():.3f} m NAVD88")

if __name__=='__main__':
    main()
