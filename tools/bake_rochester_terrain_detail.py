#!/usr/bin/env python3
"""Bake bounded native USGS 1 m lidar residuals against the frozen Rochester grid.

Rebuild: python3 tools/bake_rochester_terrain_detail.py --cache /tmp/rochester-1m
Requires NumPy and Pillow. Only reads official USGS HTTP byte ranges; never
downloads an entire 0.3–0.4 GB tile. Every byte range and source ETag is checked.
"""
from __future__ import annotations

import argparse
import base64
from concurrent.futures import ThreadPoolExecutor
import gzip
import hashlib
from io import BytesIO
import json
from pathlib import Path
import struct
import time
from urllib.parse import urlparse
from urllib.request import Request, urlopen
import warnings

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "ff27/data/rochester"
E0, N0 = 287550, 4781100
DX, DZ, COARSE = 9216, 6144, 16
TILE, STEP, UNITS = 256, 2, 20
PROJECT = "NY_FEMAR2_Central_2018_D19"
HOST = "prd-tnm.s3.amazonaws.com"
BASE = f"https://{HOST}/StagedProducts/Elevation/1m/Projects/{PROJECT}/TIFF"
# Extents align to game cells. Nothing is rescaled geographically.
PATCHES = (
    ("Genesee gorge and east rim", -1792, -3584, 768, -256),
    ("Cobbs Hill and Washington Grove", 1536, 0, 4096, 1792),
    ("Genesee Valley Park and Erie Canal", -3584, 2816, -1536, 4864),
)
# Calibrated hard-cap: one 128-grid per 2x2 ownership block; at most eight
# field-proved cells. Balanced 64-grid relies on actual residual magnitude.
FINE_LIMIT = 8
BALANCED_LIMIT = 28
HEADER = struct.Struct("<4sHH32s")
PATCH = struct.Struct("<iiHH")
DENSITY = struct.Struct("<hhB")
warnings.filterwarnings("ignore", category=Image.DecompressionBombWarning)


def sha(blob):
    return hashlib.sha256(blob).hexdigest()


def remote(url, lo, hi, etag=None):
    headers = {"Range": f"bytes={lo}-{hi}", "User-Agent": "FestQuest terrain data bake"}
    if etag:
        headers["If-Match"] = etag
    for attempt in range(4):
        try:
            with urlopen(Request(url, headers=headers), timeout=28) as res:
                expected = f"bytes {lo}-{hi}/"
                if (res.status != 206 or not res.headers["Content-Range"].startswith(expected)
                        or urlparse(res.url).hostname != HOST
                        or (etag and res.headers["ETag"] != etag)):
                    raise ValueError("USGS range response/source revision changed")
                blob = res.read(hi-lo+2)
                if len(blob) != hi-lo+1:
                    raise ValueError("Truncated USGS tile range")
                return blob, res.headers["ETag"]
        except OSError:
            if attempt == 3:
                raise
            time.sleep(0.75 * (attempt + 1))


class Source:
    """Strict reader for the native tiled float32 LZW GeoTIFFs in this project."""
    def __init__(self, name, cache, refresh):
        self.name = name
        self.url = f"{BASE}/USGS_1M_18_{name}_{PROJECT}.tif"
        self.cache = cache / name
        self.cache.mkdir(parents=True, exist_ok=True)
        header_path = self.cache / "header.bin"
        etag_path = self.cache / "etag"
        if refresh or not header_path.exists() or not etag_path.exists():
            header, self.etag = remote(self.url, 0, 65535)
            header_path.write_bytes(header)
            etag_path.write_text(self.etag)
        else:
            header, self.etag = header_path.read_bytes(), etag_path.read_text()
        self.header_sha = sha(header)
        with Image.open(BytesIO(header)) as img:
            tag = img.tag_v2
            geo = dict(zip(tag[34735][4::4], zip(tag[34735][5::4], tag[34735][6::4], tag[34735][7::4])))
            if (img.size != (10012, 10012) or img.mode != "F" or tag[33550][:2] != (1.0, 1.0)
                    or tag[322] != 512 or tag[323] != 512 or tag[259] != 5 or tag[317] != 3
                    or geo.get(3072) != (0, 1, 26918) or geo.get(1025) != (0, 1, 1)):
                raise ValueError(f"Unsupported source layout or spatial reference for {name}")
            east, north = tag[33922][3:5]
            self.east, self.north = round(east), round(north)
            if max(abs(east-self.east), abs(north-self.north)) > 0.005:
                raise ValueError("Unexpected subpixel translation")
            self.offset, self.length = list(tag[324]), list(tag[325])

    def read_tile(self, index):
        file = self.cache / f"{self.header_sha[:12]}-{index}.bin"
        offset, count = self.offset[index], self.length[index]
        if file.is_file() and file.stat().st_size == count:
            blob = file.read_bytes()
        else:
            blob, _ = remote(self.url, offset, offset+count-1, self.etag)
            file.write_bytes(blob)
        # Use Pillow/libtiff to decode the selected float/predictor tile with a
        # small one-tile TIFF envelope; no home-grown LZW or byte-order guessing.
        tags = {256:(4,512),257:(4,512),258:(3,32),259:(3,5),262:(3,1),277:(3,1),
                284:(3,1),317:(3,3),322:(4,512),323:(4,512),324:(4,4096),
                325:(4,count),339:(3,3)}
        hdr = b"II" + struct.pack("<HIH", 42, 8, len(tags)) + b"".join(
            struct.pack("<HHII", key, kind, 1, val) for key,(kind,val) in sorted(tags.items()))
        with Image.open(BytesIO(hdr.ljust(4096,b"\0")+blob)) as tile:
            return np.array(tile, dtype=np.float32)

    def inclusive_nodes(self, east, north):
        # Integer-meter game vertices are between source pixel centers. Use
        # four enclosing centers; handles exact data-quadrant lines too.
        ax, az = east-self.east, self.north-north
        ys, xs = np.meshgrid(az, ax, indexing="ij")
        out = np.zeros(ys.shape, dtype=np.float32)
        for i, j in ((-1,-1),(-1,0),(0,-1),(0,0)):
            yy, xx = ys+i, xs+j
            if np.any((yy<0)|(yy>=10012)|(xx<0)|(xx>=10012)):
                raise ValueError("Pixel center request outside USGS buffered tile")
            indices = (yy//512)*20 + xx//512
            with ThreadPoolExecutor(max_workers=8) as pool:
                regions = np.unique(indices)
                for which, image in zip(regions, pool.map(self.read_tile, map(int,regions))):
                    m = indices==which
                    step = image[yy[m]%512,xx[m]%512]
                    if np.any(~np.isfinite(step) | (step<-20) | (step>500)):
                        raise ValueError(f"USGS NoData/invalid elevation in {self.name}/{which}")
                    out[m] += step * 0.25
        return out


def coarse_patch(raw, xs, zs):
    old = (np.frombuffer(base64.b64decode(raw["heights"]), dtype="<i2")
           .reshape(raw["height"],raw["width"]).astype(np.float32) * 0.1)
    gx, gz = (xs+DX)/COARSE,(zs+DZ)/COARSE
    ix, iz = gx.astype(int),gz.astype(int)
    ax,az = (gx-ix)[None,:],(gz-iz)[:,None]
    upper = old[np.ix_(iz,ix)]*(1-ax)+old[np.ix_(iz,ix+1)]*ax
    lower = old[np.ix_(iz+1,ix)]*(1-ax)+old[np.ix_(iz+1,ix+1)]*ax
    return upper*(1-az)+lower*az


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, required=True)
    parser.add_argument("--output", type=Path, default=DATA/"rochester-terrain-detail.bin.gz")
    parser.add_argument("--report", type=Path, default=None)
    parser.add_argument("--refresh", action="store_true")
    args = parser.parse_args()
    base = (DATA/"rochester.gis.gz").read_bytes()
    base_raw = json.loads(gzip.decompress(base))
    source = {}
    regions, scores, reports = [],[],[]
    for name,xmin,zmin,xmax,zmax in PATCHES:
        xs,zs = np.arange(xmin,xmax+1,STEP),np.arange(zmin,zmax+1,STEP)
        east,north = E0+xs,N0-zs
        values = np.zeros((len(zs),len(xs)),dtype=np.float32)
        for ex in np.unique(east//10000):
            for nz in np.unique(north//10000):
                key=f"x{ex}y{nz+1}"
                if key not in source:
                    source[key] = Source(key,args.cache,args.refresh)
                mx,mz=east//10000==ex,north//10000==nz
                values[np.ix_(mz,mx)] = source[key].inclusive_nodes(east[mx],north[mz])
        old = coarse_patch(base_raw,xs,zs)
        residual = values-old
        # Fixed-size signed deltas permit allocation-free random access in-game;
        # no GDScript decompression loop and no decoded per-node Dictionary.
        scaled = np.round(residual*UNITS).astype("<i2")
        regions.append(PATCH.pack(xmin,zmin,len(xs),len(zs))+scaled.tobytes())
        reports.append({"region":name,"rect_m":[xmin,zmin,xmax,zmax],"nodes":int(residual.size),
                        "area_km2":(xmax-xmin)*(zmax-zmin)/1.0e6,
                        "residual_rmse_m":round(float(np.sqrt(np.mean(residual**2))),3),
                        "residual_absolute_p95_m":round(float(np.percentile(np.abs(residual),95)),3),
                        "residual_absolute_max_m":round(float(np.max(np.abs(residual))),3)})
        # Prefer terrain with persistent actual relief. Percentile and rate
        # prevent a bridge/NoData pixel from promoting an otherwise flat cell.
        pitch=TILE//STEP
        for z in range(zmin//TILE,zmax//TILE):
            for x in range(xmin//TILE,xmax//TILE):
                iz,ix=(z*TILE-zmin)//STEP,(x*TILE-xmin)//STEP
                sl = residual[iz+8:iz+pitch-8,ix+8:ix+pitch-8]
                p95,frac=float(np.percentile(np.abs(sl),95)),float(np.mean(np.abs(sl)>0.7))
                if p95>=0.60 and frac>=0.03:
                    scores.append((p95*frac**0.55,p95,frac,x,z,name))
    selected,blocks={},set()
    # Pre-qualify a constrained 2m tier only when 4m is not just tessellation.
    for score,p95,frac,x,z,region in sorted(scores,reverse=True):
        block=(x//2,z//2)
        if p95>=1.9 and frac>=0.15 and block not in blocks and len(blocks)<FINE_LIMIT:
            selected[x,z]=2
            blocks.add(block)
    for score,p95,frac,x,z,region in sorted(scores,reverse=True):
        if len(selected)>=BALANCED_LIMIT:
            break
        selected.setdefault((x,z),1)
    detail = b"".join(DENSITY.pack(*key,value) for key,value in sorted(selected.items()))
    packed=HEADER.pack(b"FQTD",len(regions),len(selected),hashlib.sha256(base).digest())+b"".join(regions)+detail
    blob=gzip.compress(packed,compresslevel=9,mtime=0)
    args.output.write_bytes(blob)
    report={"source":"USGS Native 1m 3DEP bare earth, public domain", "source_project":PROJECT,
            "references":[{"file":v.url,"etag":v.etag,"header_sha256":v.header_sha}
                          for _,v in sorted(source.items())],"base_sha256":sha(base),"sha256":sha(blob),
            "quantization_m":1/UNITS,"grid_step_m":STEP,"bytes":len(blob),"raw_bytes":len(packed),
            "regions":reports,"fine_tiles":[[x,z,v] for (x,z),v in sorted(selected.items())]}
    if args.report:
        args.report.write_text(json.dumps(report,indent=2)+"\n")
    print(json.dumps(report,indent=2))


if __name__ == "__main__":
    main()
