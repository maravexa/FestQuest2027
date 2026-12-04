#!/usr/bin/env python3
"""Build the offline FestQuest Rochester proof from bounded government GIS queries."""
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from io import BytesIO
from pathlib import Path
from urllib.parse import urlencode, urlparse
from urllib.request import urlopen
import base64
import gzip
import json
import math
import struct
import time

from PIL import Image

ROADS = "https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5"
ELEVATION = "https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer"
DISTRICTS = "https://maps.cityofrochester.gov/arcgis/rest/services/RPD/City_Neighborhoods/MapServer/0"
ITEM_CRS = 26918
E0, N0 = 287550, 4781100
DX, DZ = 9216, 6144
STEP, TILE = 16, 256
WIDTH, HEIGHT = 2 * DX // STEP + 1, 2 * DZ // STEP + 1
MAX_BODY = 32 * 1024 * 1024
FIELDS = "NYSStreetID,CompleteStreetName,SHIELD,HighwayNumber,FCC,OneWay,FromZlev,ToZlev,SPEED"


def request(url, **params):
    url = url + ("?" + urlencode(params) if params else "")
    for attempt in range(3):
        try:
            with urlopen(url, timeout=65) as response:
                blob = response.read(MAX_BODY + 1)
            if len(blob) > MAX_BODY:
                raise ValueError(f"Bounded fetch limit exceeded: {urlparse(url).netloc}")
            return blob
        except (OSError, TimeoutError):
            if attempt == 2:
                raise
            time.sleep(attempt + 1)


def api(url, **params):
    data = json.loads(request(url, **params, f="json"))
    if "error" in data:
        raise ValueError(data["error"])
    return data


def geometry_query(layer, bounds, where, fields):
    params = dict(
        geometry=",".join(map(str, bounds)), geometryType="esriGeometryEnvelope",
        inSR=ITEM_CRS, outSR=ITEM_CRS, spatialRel="esriSpatialRelIntersects",
        where=where, outFields=fields, returnGeometry="true",
    )
    page = api(layer + "/query", **params, resultRecordCount=5000)
    if page.get("exceededTransferLimit") or page.get("spatialReference", {}).get("wkid") != ITEM_CRS:
        raise ValueError(f"Unexpected truncation or projection for {layer}")
    return page["features"]


def elevation():
    half = STEP / 2
    bbox = (E0-DX-half, N0-DZ-half, E0+DX+half, N0+DZ+half)
    response = api(
        ELEVATION + "/exportImage", bbox=",".join(map(str, bbox)), bboxSR=ITEM_CRS,
        imageSR=ITEM_CRS, size=f"{WIDTH},{HEIGHT}", format="tiff", pixelType="F32",
        interpolation="RSP_BilinearInterpolation", adjustAspectRatio="false",
    )
    ext = response["extent"]
    actual = [ext[key] for key in ("xmin", "ymin", "xmax", "ymax")]
    if ext["spatialReference"]["wkid"] != ITEM_CRS or any(abs(a-b) > 0.02 for a,b in zip(actual,bbox)):
        raise ValueError(f"Unexpected elevation grid extent: {actual}")
    href = urlparse(response["href"])
    if href.scheme != "https" or href.hostname != "elevation.nationalmap.gov":
        raise ValueError("Unexpected USGS image destination")
    img = Image.open(BytesIO(request(response["href"])))
    if img.size != (WIDTH, HEIGHT) or img.mode != "F":
        raise ValueError(f"Expected float elevation TIFF; got {img.size} {img.mode}")
    values = list(img.get_flattened_data() if hasattr(img, "get_flattened_data") else img.getdata())
    if not all(math.isfinite(v) and -20 < v < 500 for v in values):
        raise ValueError("NoData or implausible elevation in Rochester extent")
    decimeters = [round(v * 10) for v in values]
    return base64.b64encode(struct.pack(f"<{len(values)}h", *decimeters)).decode(), [min(values), max(values)]


def tile_segment(ax, az, bx, bz, data):
    # Split at projected tile boundaries so road/terrain colliders share ownership.
    ts = {0.0, 1.0}
    for a, b in ((ax,bx), (az,bz)):
        if abs(a-b) < 0.00001:
            continue
        for k in range(math.floor(min(a,b) / TILE) + 1, math.ceil(max(a,b) / TILE)):
            ts.add((k*TILE - a) / (b-a))
    a = sorted(ts)
    for t0,t1 in zip(a,a[1:]):
        mx = ax + (bx-ax)*(t0+t1)/2
        mz = az + (bz-az)*(t0+t1)/2
        if -DX <= mx < DX and -DZ <= mz < DZ:
            yield (
                f"{math.floor(mx / TILE)},{math.floor(mz / TILE)}",
                [round(ax+(bx-ax)*t0,2), round(az+(bz-az)*t0,2),
                 round(ax+(bx-ax)*t1,2), round(az+(bz-az)*t1,2),
                 round(data[0]+(data[1]-data[0])*t0,2),
                 round(data[0]+(data[1]-data[0])*t1,2), *data[2:]],
            )


def roads():
    primary = geometry_query(ROADS, (E0-DX,N0-DZ,E0+DX,N0+DZ),
                             "SHIELD IN ('I','US','S','NY') OR FCC LIKE 'A6%'", FIELDS)
    center = geometry_query(ROADS, (E0-2200,N0-2100,E0+2400,N0+1500), "1=1", FIELDS)
    unique = {f["attributes"]["NYSStreetID"]: f for f in primary + center
              if f.get("geometry") and f["attributes"].get("NYSStreetID")}
    segments = defaultdict(list)
    i490_length = 0.0
    for key, f in sorted(unique.items()):
        attrs = f["attributes"]
        shield, hwy, fcc = (attrs.get(k) or "" for k in ("SHIELD","HighwayNumber","FCC"))
        ft, tt = attrs.get("FromZlev") or 0, attrs.get("ToZlev") or 0
        # Network z-levels are topological, not measurements. Estimate raised roadway offset;
        # a bridge/crossing correction can later supply vertical surveyed deck elevations.
        half_width = 5.1 if shield == "I" else (3.5 if fcc.startswith("A6") else 4.2)
        route = f"{shield}-{hwy}" if shield and hwy else attrs.get("CompleteStreetName") or "Ramp"
        for path in f["geometry"].get("paths", []):
            if len(path) < 2:
                continue
            lens = [math.dist(a,b) for a,b in zip(path,path[1:])]
            length = sum(lens)
            if length < .05:
                continue
            so_far = 0.0
            for a,b,length_step in zip(path,path[1:],lens):
                if length_step < .05:
                    continue
                l0 = ft + (tt-ft)*so_far/length
                so_far += length_step
                l1 = ft + (tt-ft)*so_far/length
                for tile, row in tile_segment(a[0]-E0,N0-a[1],b[0]-E0,N0-b[1],
                                               (l0,l1,half_width,route,attrs.get("OneWay") or "",key)):
                    segments[tile].append(row)
                    if route == "I-490":
                        i490_length += math.hypot(row[2]-row[0],row[3]-row[1])
    if len(segments) < 100 or i490_length < 10000:
        raise ValueError("Road graph proof does not include the expected I-490 corridor")
    return dict(segments), round(i490_length), len(unique)


def build(output):
    with ThreadPoolExecutor(2) as pool:
        terrain_task, road_task = pool.submit(elevation), pool.submit(roads)
        terrain, elevation_range = terrain_task.result()
        tile_roads, i490_total_m, road_id_count = road_task.result()
    # Artwork is authored in-engine; municipal footprint/zone polygons are not redistributed by
    # this pack. Roads are derived from CC0 NYS Streets and terrain from public-domain USGS 3DEP.
    manifest = dict(format=1, epsg=ITEM_CRS, origin=[E0,N0], dx=DX, dz=DZ, step=STEP,
                    width=WIDTH, height=HEIGHT, tile=TILE, heights=terrain, roads=tile_roads,
                    elevation_range_m=elevation_range, road_id_count=road_id_count,
                    i490_carriageway_m=i490_total_m, sources=[ELEVATION, ROADS])
    raw = json.dumps(manifest, sort_keys=True, separators=(",", ":")).encode()
    output.write_bytes(gzip.compress(raw, compresslevel=9, mtime=0))
    print(json.dumps(dict(path=str(output),nbytes=output.stat().st_size,
                          elevation_range_m=elevation_range, bbox_m=[2*DX,2*DZ],
                          tiles=len(tile_roads), road_id_count=road_id_count,
                          i490_carriageway_m=i490_total_m, fetched=datetime.now(timezone.utc).isoformat())))


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    build(parser.parse_args().output)
