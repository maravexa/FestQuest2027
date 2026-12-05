#!/usr/bin/env python3
"""Conservatively join county three-color signal names to the bundled roads.

Input is local text from the County's official PDF (pdftotext -layout).
Refuse ambiguities, unsupported multi-name/odd shapes and grade crossings. A source-backed fifth port
is accepted only for an unambiguous divided pair (one lane approach, one exit).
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

def at_station(center, arm, metres, same_source):
    """Follow the exact same-direction source through its short mouth fragments."""
    here, previous, segment = center, None, arm
    for _ in range(24):
        there = segment[5]
        length = math.dist(here, there)
        if length >= metres:
            return tuple(a+(b-a)*metres/length for a,b in zip(here,there))
        metres -= length
        previous, here = here, there
        onward = [a for a in same_source[(arm[0], arm[1], here)] if a[5] != previous]
        if len(onward) != 1:
            return None
        # Alternating start/end of a source can come from tile splitting. A
        # directed strand must retain the same actual flow away from the node.
        if onward[0][6] != arm[6]:
            return None
        segment = onward[0]
    return None


def divided_site(center, arms, same_source):
    """Only a standard four-way with one inbound and one outbound split port."""
    if len(arms) != 5 or len({a[1] for a in arms}) != 5:
        return None
    groups = defaultdict(list)
    for item in arms:
        groups[item[0]].append(item)
    if sorted(map(len,groups.values())) != [2,3]:
        return None
    directions = {}
    for arm in arms:
        near = at_station(center,arm,12.0,same_source)
        far = at_station(center,arm,24.0,same_source)
        if near is None or far is None or math.dist(near,far) < 9.0:
            return None
        directions[arm[1]] = tuple((b-a)/math.dist(near,far) for a,b in zip(near,far))

    names = tuple(sorted(groups))
    outbound = {}
    axes = {}
    for axis,name in enumerate(names):
        group = groups[name]
        if len(group) == 2:
            if any(a[6] != "both" for a in group):
                return None
            if dot(directions[group[0][1]],directions[group[1][1]]) > -.86:
                return None
        else:
            by_flow = {a[6]:a for a in group}
            if set(by_flow) != {"both","in","out"}:
                return None
            a,b,c = (directions[by_flow[flow][1]] for flow in ("both","in","out"))
            if dot(a,b) > -.86 or dot(a,c) > -.86 or dot(b,c) < .90:
                return None
            outbound[by_flow["out"][1]]=by_flow["in"][1]
        axes.update({a[1]:axis for a in sorted(group) if a[6] != "out"})
    if any(abs(dot(directions[a[1]],directions[b[1]]))>.64 for a in groups[names[0]] for b in groups[names[1]]):
        return None
    return names, (center, axes, [groups[n][0][4] for n in names], outbound)


def compile_sites(pack, county_text, source_ledger=None):
    ends=defaultdict(list)
    divided_ends=defaultdict(list)
    same_source=defaultdict(list)
    blocked=set()
    hard_blocked=set()
    for tile,rows in pack["roads"].items():
        for row in rows:
            if (row[4] or row[5] or not row[9] or len(row[7])<4 or row[8] not in ("","FT","TF")
                    or any(t in row[7] for t in ("Unnamed","Parking","Driveway","Walkway"," to "))):
                hard_blocked.update((tuple(row[:2]),tuple(row[2:4])))
                blocked.update((tuple(row[:2]),tuple(row[2:4])))
                continue
            if row[8]:
                blocked.update((tuple(row[:2]),tuple(row[2:4])))
            for j,k in ((0,2),(2,0)):
                here,there=tuple(row[j:j+2]),tuple(row[k:k+2])
                distance=math.dist(here,there)
                if distance>0.2:
                    d=[(there[a]-here[a])/distance for a in (0,1)]
                    flow = "both" if not row[8] else ("out" if (row[8]=="FT") == (j==0) else "in")
                    arc=(normalize(row[7]),row[9],tile,d,row[7],there,flow)
                    divided_ends[here].append(arc)
                    if not row[8]:
                        ends[here].append(arc[:5])
                    same_source[(arc[0],arc[1],here)].append(arc)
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
        options[names].append((center,axes,[groups[n][0][-1] for n in names],[]))
    for center, arms in divided_ends.items():
        if center in hard_blocked:
            continue
        match = divided_site(center,arms,same_source)
        if match:
            names, record = match
            options[names].append(record)
    mapped={}
    stats=defaultdict(int)
    for line in county_text.splitlines():
        matched=re.fullmatch(r"\s*(\d+)\s+(.+?)\s+City of Rochester\s+3-Color Signal\s*",line)
        if not matched:
            continue
        source_id,name=matched.groups()
        stats["city_three_color"]+=1
        diagnostic={"location":name}
        if source_ledger is not None:
            source_ledger[source_id]=diagnostic
        if "/" in name or "(" in name or name.count(" AND ")!=1:
            stats["multiple_or_midblock"]+=1
            diagnostic["state"]="multiple_or_midblock"
            continue
        pair=tuple(sorted(map(normalize,name.split(" AND "))))
        found=options.get(pair,[])
        if len(found)!=1:
            stats["unmatched_or_ambiguous"]+=1
            diagnostic["state"]="ambiguous_name_pair" if found else "no_safe_graph_match"
            diagnostic["matches"]=len(found)
            continue
        center,axes,display,outbound=found[0]
        if math.dist(center,(-88.06,-285.06))<1.0:
            stats["existing_manual_pilot"]+=1
            diagnostic["state"]="existing_manual_pilot"
            continue
        if center in mapped:
            stats["duplicate_source"]+=1
            diagnostic["state"]="duplicate_physical_site"
            continue
        mapped[center]={"county_id":source_id,"world":list(center),"axes":axes,"streets":display}
        if outbound:
            mapped[center]["exit_only"]=outbound
            stats["divided_candidates"]+=1
        diagnostic["state"]="candidate_divided" if outbound else "candidate_simple"
        diagnostic["world"]=list(center)
    stats["graph_candidates"]=len(mapped)
    stats["four_arm_candidates"]=sum(len(record["axes"])==4 for record in mapped.values())
    stats["three_arm_candidates"]=sum(len(record["axes"])==3 for record in mapped.values())
    return sorted(mapped.values(),key=lambda x:int(x["county_id"])),dict(stats)

def dot(a,b):
    return a[0]*b[0]+a[1]*b[1]

def render(raw,text,source_ledger=None):
    sites,stats=compile_sites(json.loads(gzip.decompress(raw)),text,source_ledger)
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
    parser.add_argument("--report",type=Path,help="write per-source compiler outcomes to a JSON file")
    args=parser.parse_args()
    ledger={}
    output,counts=render(PACK.read_bytes(),args.county_text.read_text(),ledger)
    if args.report:
        args.report.write_text(json.dumps({"source":SOURCE,"source_revision":REVISION,"counts":counts,"entries":ledger},indent=2)+"\n")
    if args.check:
        if OUT.read_text()!=output:
            raise SystemExit("stale signal catalog")
    else:
        OUT.write_text(output)
    print(counts)
