#!/usr/bin/env python3
"""Conservatively join county three-color signal names to the bundled roads.

Input is local text from the County's official PDF (pdftotext -layout).
Refuse ambiguities, unsupported multi-name/odd shapes and grade crossings.
The generated GDScript ships without an export glob or runtime network access.
"""
import argparse
from collections import defaultdict
import gzip
import hashlib
import json
import math
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
PACK = ROOT / "ff27/data/rochester/rochester.gis.gz"
OUT = ROOT / "ff27/scripts/roads/rochester_signal_catalog.gd"
SOURCE = "https://www.monroecounty.gov/files/dot/pdfs/2026-09-19%20Signals%20List%20for%20MCDOT%20Website-Sorted%20by%20Municipality.pdf"
REVISION = "2026-09-18"
DIRS = {"NORTH":"N","SOUTH":"S","EAST":"E","WEST":"W","N":"N","S":"S","E":"E","W":"W"}
ABBR = {"AV":"AVENUE","AVE":"AVENUE","ST":"STREET","RD":"ROAD","BLVD":"BOULEVARD","DR":"DRIVE","PKWY":"PARKWAY","PL":"PLACE","TER":"TERRACE","CT":"COURT","LN":"LANE","HY":"HIGHWAY"}

def normalize(name):
    tokens = re.sub(r"[^A-Z0-9 ]","",name.upper()).split()
    tokens = [ABBR.get(t,t) for t in tokens]
    d = ""
    if len(tokens)>2 and tokens[-1] in DIRS:
        d=DIRS[tokens.pop()]
    elif len(tokens)>2 and tokens[0] in DIRS:
        d=DIRS[tokens.pop(0)]
    return " ".join(tokens)+(" "+d if d else "")

def compile_sites(pack, county_text):
    ends=defaultdict(list)
    blocked=set()
    for tile,rows in pack["roads"].items():
        for row in rows:
            if (row[4] or row[5] or not row[9] or len(row[7])<4 or row[8]
                    or any(t in row[7] for t in ("Unnamed","Parking","Driveway","Walkway"," to "))):
                blocked.update((tuple(row[:2]),tuple(row[2:4])))
                continue
            for j,k in ((0,2),(2,0)):
                here,there=tuple(row[j:j+2]),tuple(row[k:k+2])
                distance=math.dist(here,there)
                if distance>0.2:
                    d=[(there[a]-here[a])/distance for a in (0,1)]
                    ends[here].append((normalize(row[7]),row[9],tile,d,row[7]))
    options=defaultdict(list)
    for center,arms in ends.items():
        if center in blocked or len(arms) not in (3,4) or len({a[1] for a in arms})!=len(arms):
            continue
        groups=defaultdict(list)
        for arm in arms:
            groups[arm[0]].append(arm)
        if len(groups)!=2 or sorted(map(len,groups.values()))!=[len(arms)-2,2]:
            continue
        if any(len(items)==2 and dot(items[0][3],items[1][3])>-.86 for items in groups.values()):
            continue
        names=tuple(sorted(groups))
        if any(abs(dot(a[3],b[3]))>0.64 for a in groups[names[0]] for b in groups[names[1]]):
            continue
        axes={a[1]:i for i,n in enumerate(names) for a in sorted(groups[n])}
        options[names].append([center,axes,[groups[n][0][-1] for n in names]])
    mapped={}
    stats=defaultdict(int)
    for line in county_text.splitlines():
        matched=re.fullmatch(r"\s*(\d+)\s+(.+?)\s+City of Rochester\s+3-Color Signal\s*",line)
        if not matched:
            continue
        source_id,name=matched.groups()
        stats["city_three_color"]+=1
        if "/" in name or "(" in name or name.count(" AND ")!=1:
            stats["multiple_or_midblock"]+=1
            continue
        pair=tuple(sorted(map(normalize,name.split(" AND "))))
        found=options.get(pair,[])
        if len(found)!=1:
            stats["unmatched_or_ambiguous"]+=1
            continue
        center,axes,display=found[0]
        if math.dist(center,(-88.06,-285.06))<1.0:
            stats["existing_manual_pilot"]+=1
            continue
        if center in mapped:
            stats["duplicate_source"]+=1
            continue
        mapped[center]={"county_id":source_id,"world":list(center),"axes":axes,"streets":display}
    stats["graph_candidates"]=len(mapped)
    stats["four_arm_candidates"]=sum(len(record["axes"])==4 for record in mapped.values())
    stats["three_arm_candidates"]=sum(len(record["axes"])==3 for record in mapped.values())
    return sorted(mapped.values(),key=lambda x:int(x["county_id"])),dict(stats)

def dot(a,b):
    return a[0]*b[0]+a[1]*b[1]

def render(raw,text):
    sites,stats=compile_sites(json.loads(gzip.decompress(raw)),text)
    stats=dict(sorted(stats.items()))
    rows="\n".join("\t"+json.dumps(x,separators=(",",":"))+"," for x in sites)
    return f'''## Generated from the County listing by tools/bake_rochester_signal_catalog.py.
extends RefCounted

const SOURCE_URL := "{SOURCE}"
const SOURCE_REVISION := "{REVISION}"
const PACK_SHA256 := "{hashlib.sha256(raw).hexdigest()}"
const COUNTS := {json.dumps(stats,separators=(",",":"))}
const SIGNALS := [
{rows}
]
''',stats

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("county_text",type=Path)
    parser.add_argument("--check",action="store_true")
    args=parser.parse_args()
    output,counts=render(PACK.read_bytes(),args.county_text.read_text())
    if args.check:
        if OUT.read_text()!=output:
            raise SystemExit("stale signal catalog")
    else:
        OUT.write_text(output)
    print(counts)
