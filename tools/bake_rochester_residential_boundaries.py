#!/usr/bin/env python3
"""Bake sparse shared residential lot lines, not property records, for Rochester."""
import argparse
import gzip
import hashlib
import json
import math
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from bake_rochester_municipal_network import DATA, DX, DZ, E0, N0, NORTH, TILE, api, chunks, encode


LAYER = "https://maps.monroecounty.gov/server/rest/services/Hosted/Parcels_Public/FeatureServer/0"
INVENTORY = "rochester-residential-boundary-inventory.json"
PACK = "rochester-residential-boundaries.json.gz"
BOUNDS = (E0-DX, N0-DZ, E0+DX, N0+NORTH)
# Class 200 is residential. Limit this pass to separable dwelling lots, not
# manufactured-home sites (270), grouped residences (281), or vacant land.
CLASSES = {210, 215, 220, 230, 240, 250, 260, 280, 283}
WHERE = "propertyclass IN (" + ",".join(map(str, sorted(CLASSES))) + ")"
PILOTS = {
    "park-oxford": (289620, 4780590, 290120, 4780900),
    "orchard-creek": (281790, 4790850, 282350, 4791510),
    "southland": (285450, 4776150, 286060, 4776650),
}
MAX_RAW = 14*1024*1024
DENSITY = 37
MIN_SHARED_M = 2.40


def get_source(bbox):
    result = api(LAYER+"/query", where=WHERE, geometry=",".join(map(str,bbox)), inSR=26918,
                 geometryType="esriGeometryEnvelope", spatialRel="esriSpatialRelIntersects",
                 returnIdsOnly="true")
    ids = sorted(result["objectIds"] or [])
    if result.get("exceededTransferLimit") or result.get("objectIdFieldName","").lower()!="objectid" or not ids:
        raise ValueError(f"Truncated/empty Monroe County parcel inventory for {bbox}")

    def page(group):
        parsed=api(LAYER+"/query", objectIds=",".join(map(str,group)), outFields="objectid,propertyclass",
                   outSR=26918, returnGeometry="true", returnTrueCurves="false", geometryPrecision=4)
        if parsed.get("exceededTransferLimit") or parsed["spatialReference"]["wkid"]!=26918:
            raise ValueError("Unexpected projection or truncated parcel page")
        features=parsed["features"]
        if sorted(f["attributes"]["objectid"] for f in features)!=group:
            raise ValueError(f"Incomplete geometry page starting at OBJECTID {group[0]}")
        for f in features:
            a=f["attributes"]
            if set(a)!={"objectid","propertyclass"} or a["propertyclass"] not in CLASSES:
                raise ValueError("County returned unrequested properties or changed residential class")
        return [[f["attributes"]["objectid"],f["attributes"]["propertyclass"],
                 f.get("geometry",{}).get("rings",[])] for f in sorted(features,key=lambda f:f["attributes"]["objectid"])]

    with ThreadPoolExecutor(max_workers=7) as pool:
        rows=[f for pg in pool.map(page,chunks(ids,350)) for f in pg]
    return rows


def fetch(mode):
    areas = PILOTS if mode=="pilot" else {"map": BOUNDS}
    found={}
    for area,bbox in areas.items():
        for row in get_source(bbox):
            if row[0] in found and found[row[0]]!=row:
                raise ValueError("Duplicate tax parcel in snapshots does not match")
            found[row[0]]=row
        print(f"Checked {area} source inventory; {len(found):,} unique residential parcels so far",flush=True)
    return {"schema":1,"epsg":26918,"coverage":mode,"bounds":areas,"residential":list(found.values())}


def source_edges(doc):
    edges=defaultdict(list)
    stats=Counter()
    for oid,cls,rings in doc["residential"]:
        if cls not in CLASSES:
            raise ValueError(f"Unknown residential class in cached snapshot: {cls}")
        for ring in rings:
            xy=[(round((e-E0)*100),round((N0-n)*100)) for e,n,*rest in ring]
            if len(xy)<4 or xy[0]!=xy[-1]:
                stats["invalid_or_open_rings"]+=1
                continue
            area_2=sum(a[0]*b[1]-a[1]*b[0] for a,b in zip(xy,xy[1:]))
            if area_2<=2*65*10000:
                # Esri outer rings are clockwise in E/N, then counterclockwise
                # in x/z; holes and slivers do not supply fence boundaries.
                stats["holes_or_slivers"]+=1
                continue
            stats["outer_rings"]+=1
            for a,b in zip(xy,xy[1:]):
                if a==b: continue
                combo=(a,b) if a<b else (b,a)
                edges[combo].append((oid,1 if a<b else -1))
    return edges,stats


def chosen_lines(edges,stats):
    by_pair=defaultdict(list)
    for e,owners in edges.items():
        own=sorted(set(owners))
        if len(own)!=2 or own[0][0]==own[1][0] or own[0][1]==own[1][1]:
            stats["unshared_or_ambiguous_segments"]+=1
            continue
        by_pair[(own[0][0],own[1][0])].append(e)
    for rows in by_pair.values():
        rows.sort()
        points=bytes(str(rows), "ascii")
        seed=int.from_bytes(hashlib.blake2s(points,digest_size=8,person=b"fqfence").digest(),"big")
        stats["shared_residential_boundaries"]+=1
        if seed%100>=DENSITY:
            continue
        stats["selected_boundaries"]+=1
        roll=(seed//100)%100
        style=0 if roll<52 else 1 if roll<87 else 2
        group=(seed>>18)&0x7fffffff
        # Groups stay stable across tile seams and different portions of a
        # boundary. Chainage is per geometric edge, with split points kept
        # so adjacent tiles use exactly the same position at the seam.
        for a,b in rows:
            if math.dist(a,b)<MIN_SHARED_M*100:
                stats["short_segments_skipped"]+=1
                continue
            yield (*[v/100 for v in (*a,*b)],style,group)


def tile_pieces(edge):
    ax,az,bx,bz,style,g= edge
    cuts={0.0,1.0}
    for a,b in ((ax,bx),(az,bz)):
        if a==b: continue
        for i in range(math.floor(min(a,b)/TILE)+1,math.ceil(max(a,b)/TILE)):
            cuts.add((i*TILE-a)/(b-a))
    ordered=sorted(cuts)
    length=math.hypot(bx-ax,bz-az)
    for s,t in zip(ordered,ordered[1:]):
        x,z=ax+(bx-ax)*(s+t)*.5,az+(bz-az)*(s+t)*.5
        if not -DX<=x<DX or not -NORTH<=z<DZ:
            continue
        if length*(t-s)<.005:
            continue
        xy=[round(a+(b-a)*k,2) for k in (s,t) for a,b in ((ax,bx),(az,bz))]
        if xy[:2]!=xy[2:]:
            yield f"{math.floor(x/TILE)},{math.floor(z/TILE)}", [*xy,style,g,round(length*s,2)]


def build(doc):
    if doc.get("schema")!=1 or doc.get("epsg")!=26918 or doc.get("coverage") not in ("pilot","map"):
        raise ValueError("Invalid parcel source")
    ids=[r[0] for r in doc["residential"]]
    if not ids or len(set(ids))!=len(ids):
        raise ValueError("Duplicate or empty parcel source")
    edges,stats=source_edges(doc)
    tiles=defaultdict(list)
    metres=0.0
    styles=Counter()
    for edge in chosen_lines(edges,stats):
        for tile,row in tile_pieces(edge):
            tiles[tile].append(row)
            metres+=math.dist(row[0:2],row[2:4])
            styles[row[4]]+=1
    for rows in tiles.values():
        rows.sort()
        if len(rows)!=len({tuple(r[:4]) for r in rows}):
            raise ValueError("Duplicate fence fragment in a tile")
    data={"schema":1,"epsg":26918,"origin":[E0,N0],"tiles":dict(tiles)}
    raw=encode(data)
    if not tiles or len(raw)>MAX_RAW:
        raise ValueError(f"Invalid fence payload: {len(tiles)} tiles, {len(raw)} bytes")
    packed=gzip.compress(raw,compresslevel=9,mtime=0)
    evidence={"source":LAYER,"source_scope":doc["coverage"],"source_residential_rows":len(ids),
              "source_fields_only":["objectid","propertyclass","geometry"],"source_sha256":hashlib.sha256(encode(doc)).hexdigest(),
              "geometry_only":True,"density_percent":DENSITY,"classification":sorted(CLASSES),
              "tile_count":len(tiles),"tile_fragments":sum(styles.values()),"style_counts":[styles[i] for i in range(3)],
              "metres":round(metres,2),"pack_sha256":hashlib.sha256(packed).hexdigest(),**stats}
    return packed,evidence


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--cache",required=True,type=Path)
    p.add_argument("--refresh",choices=["pilot","map"],help="Fetch verified public geometry only")
    p.add_argument("--out-dir",default=DATA,type=Path)
    p.add_argument("--check",action="store_true")
    args=p.parse_args()
    if args.refresh:
        src=fetch(args.refresh)
        args.cache.parent.mkdir(parents=True,exist_ok=True)
        tmp=args.cache.with_suffix(".part")
        tmp.write_bytes(gzip.compress(encode(src),mtime=0))
        tmp.replace(args.cache)
    else:
        src=json.loads(gzip.decompress(args.cache.read_bytes()))
    packed,stats=build(src)
    said=json.dumps(stats,indent=2,sort_keys=True)+"\n"
    if args.check:
        if (args.out_dir/PACK).read_bytes()!=packed or (args.out_dir/INVENTORY).read_text()!=said:
            raise SystemExit("Fence pack/source changed; review before publication")
    else:
        args.out_dir.mkdir(parents=True,exist_ok=True)
        for path,data in [(args.out_dir/PACK,packed),(args.out_dir/INVENTORY,said.encode())]:
            tmp=path.with_suffix(path.suffix+".part")
            tmp.write_bytes(data)
            tmp.replace(path)
    print(said,end="")


if __name__=="__main__":
    main()
