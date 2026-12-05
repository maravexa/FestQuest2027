#!/usr/bin/env python3
"""Offline NYSDOT structure evidence -> exact, grade-aware shipped road bindings."""
from argparse import ArgumentParser
from collections import Counter, defaultdict
import gzip
import hashlib
import json
import math
from pathlib import Path
import re
from urllib.parse import urlencode
from urllib.request import urlopen

DATA = Path(__file__).resolve().parents[1]/"ff27"/"data"/"rochester"
OUT = DATA/"rochester_bridge_frame_records.gd"
URL = "https://gis.dot.ny.gov/hostingny/rest/services/Asset/NYSDOT_Structures/FeatureServer/0"
FIELDS = "BIN,Carried,Crossed,GTMSStructure,GTMSMaterial,NumberOfSpans,BridgeLengthft,DeckAreaSqFt"
KNOWN = {"2256078", "2256077", "2256080", "1014830", "1022112", "1022111", "2211370"}
# Existing survey-fitted Broad/Veterans/Fairport/Lake implementations win.
FAMILIES = {"01":0, "02":1, "03":1, "05":2, "06":2, "07":0, "08":0, "21":2}
TILE = 256.0
M = .3048
ALIASES = {"AV":"AVENUE","AVE":"AVENUE","ST":"STREET","BLVD":"BOULEVARD",
           "RD":"ROAD","DR":"DRIVE","PKWY":"PARKWAY","HWY":"HIGHWAY","CT":"COURT",
           "N":"NORTH","E":"EAST","W":"WEST","S":"SOUTH","PL":"PLACE","EXPWY":"EXPRESSWAY"}
CARD = {"NB":(0,-1),"SB":(0,1),"WB":(-1,0),"EB":(1,0),
        "NORTHBOUND":(0,-1),"SOUTHBOUND":(0,1),"WESTBOUND":(-1,0),"EASTBOUND":(1,0)}
EXCLUDE = re.compile(r"\b(?:CSX|RGRTA|RIT|RAILROAD|SUBWAY|RAILWAY|RAIL|PLAZA|PEDESTRIAN|PED|BIKE|WALKWAY|TRAIL|TUNNEL|LOAD DOCK)\b")
ROUTE = re.compile(r"\b(I|NY|US|S|SH|P|U|STATE ROUTE|INTERSTATE)\s*[- ]?\s*(\d{1,3}[A-Z]?|9\d\d[A-Z])\b")
# Hand-checked NYS Streets IDs at the official BIN points (same carried
# centerline/tier). The frozen game uses route shields instead of actual
# street names here. Never guess from the nearest *crossed* road. Bind the
# seed to an exact source ID; continuation still follows exact grade ports.
CITY_CARRIER_SEEDS = {
    "1026060":{"437627840","437627846"}, # Tryon Park over 590
    "1050119":{"442396153","442396200"}, # Inner Loop EB over State
    "1052191":{"437621004","437621029"}, # NY104 WB over Carter
    "1052221":{"448344452","448372311"}, # NY104 WB over Culver
    "1064009":{"437659149","437659164"}, # Inner Loop EB over Plymouth
    "1095610":{"510092431","510092444"}, # Latta / SH-941A, not the lake parkway
    "4318000":{"437642060","511163638"}, # Hawthorn Drive over Red Creek
    "4443110":{"437626203","437626126"}, # Lee Road / C-154 over Erie Canal
}
CENTER = (287550,4781100)


def fetch(target):
    p = urlencode(dict(f="json",where="1=1",geometry="278300,4774800,296880,4794625",
        geometryType="esriGeometryEnvelope",inSR=26918,outSR=26918,spatialRel="esriSpatialRelIntersects",
        resultRecordCount=1000,outFields=FIELDS,returnGeometry="true"))
    with urlopen(URL+"/query?"+p,timeout=35) as res:
        raw=res.read(2_000_001)
    if len(raw)>2_000_000: raise ValueError("unexpected source size")
    target.write_bytes(raw)


def code_route(words):
    found=ROUTE.search(words)
    if not found: return ""
    p,n=found.groups()
    return {"I":"I","INTERSTATE":"I","NY":"S","STATE ROUTE":"S","S":"S","US":"U","U":"U","P":"P","SH":"SH"}[p]+"-"+n


def words(label):
    tags=re.findall(r"[A-Z0-9]+",label.upper())
    return tuple(sorted(ALIASES.get(w,w) for w in tags if w not in CARD and w not in {"THE","OVER","BRIDGE"}))


def signatures(label):
    s=label.upper().strip()
    if EXCLUDE.search(s) or re.search(r"\b(?:RR|R R|WATER LINE|ABANDONED)\b|ROCH\W+&\s*SOUTHERN",s): return (),()
    direction=next((value for name,value in CARD.items() if re.search(r"\b"+name+r"\b",s)),())
    # Complex ramp inventory label points can land at unnamed merge geometry.
    # They can be modeled from the runtime grade/crossing gate instead.
    if "RAMP" in s or " TO " in s: return (),direction
    route=code_route(s)
    e=set()
    if route: e.add(("R",route))
    for internal in re.findall(r"\b9[0-9]{2}[A-Z]\b",s):
        e.add(("R","SH-"+internal))
        e.add(("R","P-"+internal))
    phrase=re.sub(r"^(9\d\d[A-Z]|(?:NY|US|I)\s*\d{1,3})\s*[-/]+\s*","",s)
    if "INNER LOOP" in phrase and not route:
        e.add(("R","SH-940T"))
    elif len(words(phrase))>1:
        e.add(("N",words(phrase)))
    return tuple(e),direction


def row_sig(r):
    title=r[7].upper()
    if " TO " in title or title.startswith("EXIT ") or " RAMP" in title or EXCLUDE.search(title):
        return ()
    route=code_route(title)
    if route: return (("R",route),)
    return (("N",words(title)),)


def port(row,at_a):
    i=0 if at_a else 2
    return (round(row[i]*100),round(row[i+1]*100),round(row[4 if at_a else 5]*100))


def dot(a,b): return a[0]*b[0]+a[1]*b[1]
def sub(a,b): return a[0]-b[0],a[1]-b[1]
def xy(row,a): return tuple(row[0:2] if a else row[2:4])


def vector(row):
    return sub(xy(row,False),xy(row,True))


def length(row):return math.hypot(*vector(row))


def closest(p,row):
    delta=vector(row)
    d=length(row)
    raw=dot(sub(p,xy(row,True)),delta)/(d*d)
    t=max(0.0,min(1.0,raw))
    q=xy(row,True)
    point=q[0]+t*delta[0],q[1]+t*delta[1]
    return math.dist(p,point),t


def align(rows,source):
    grid=defaultdict(list); ends=defaultdict(list); used=Counter(); intervals=defaultdict(list); options={}
    for r in rows:
        if length(r)<.07 or r[8] not in ("","FT","TF"):continue
        s=row_sig(r)
        if not s:continue
        a,b=xy(r,True),xy(r,False)
        for i in range(math.floor(min(a[0],b[0])/TILE),math.floor(max(a[0],b[0])/TILE)+1):
            for j in range(math.floor(min(a[1],b[1])/TILE),math.floor(max(a[1],b[1])/TILE)+1):
                grid[i,j].append((r,s))
        for head in [True,False]: ends[port(r,head)].append((r,head))
    for f in source["features"]:
        a=f["attributes"]; p=f["geometry"]; bin_=a["BIN"]
        point=(p["x"]-CENTER[0],CENTER[1]-p["y"])
        prefix=str(a.get("GTMSStructure") or "").split(" ")[0]
        if bin_ in KNOWN: used["bespoke"]+=1;continue
        if prefix not in FAMILIES: used["special or nonbridge"]+=1;continue
        tags,heading=signatures(a["Carried"] or "")
        if not tags: used["nonroad or ambiguous ramp"]+=1; continue
        span=float(a.get("BridgeLengthft") or 0)*M
        count=int(a.get("NumberOfSpans") or 0)
        if not (7.5 <= span <= 340.0 and 1 <= count <= 12): used["bounded dimensions"]+=1; continue
        candidates={}; gx,gz=(math.floor(c/TILE) for c in point)
        for i in range(gx-1,gx+2):
            for j in range(gz-1,gz+2):
                for r,rs in grid[i,j]:
                    if bin_ in CITY_CARRIER_SEEDS:
                        if str(r[9]) not in CITY_CARRIER_SEEDS[bin_]:continue
                    elif not any(s in rs for s in tags):continue
                    distance,t=closest(point,r)
                    if distance>min(27.0,max(14.0,span*.29)):continue
                    if heading and r[8] in ("FT","TF"):
                        v=vector(r)
                        sign=1 if r[8]=="FT" else -1
                        if sign*dot(v,heading)/length(r)<.48:continue
                    candidates[tuple(r[:10])]=(distance,t,r)
        if not candidates:used["unmatched road"]+=1;continue
        distance,t,r=min(candidates.values(),key=lambda value:(value[0],str(value[2][9]),value[2][:4]))
        metal=str(a.get("GTMSMaterial") or "")[:1] in {"3","4","A","B"}
        options[bin_]=[a["Carried"].strip(),(a["Crossed"] or "").strip(),FAMILIES[prefix],count,round(span,2),int(metal)]
        seen=set()
        seen.add(tuple(r[:10]))
        size=length(r)
        lo=max(0.0,t-span/(2*size))
        hi=min(1.0,t+span/(2*size))
        def publish(edge,lo,hi,ma,mb):
            if abs(ma-mb)>.09:
                intervals[tuple(edge[:10])].append([round(lo,6),round(hi,6),round(ma,3),round(mb,3),bin_,round(distance,2)])
        publish(r,lo,hi,(lo-t)*size,(hi-t)*size)
        for sign in (-1,1):
            first=sign<0
            travelled=(t if first else 1-t)*size
            last=r; head=first
            for step in range(30):
                remain=span*.5-travelled
                if remain<.1:break
                prev=xy(last,not head); here=xy(last,head)
                d=sub(here,prev); n=math.hypot(*d)
                possible=[]
                for edge,ea in ends[port(last,head)]:
                    key=tuple(edge[:10])
                    if key in seen or edge[7]!=r[7] or (r[8]=="" and edge[8]!=""):continue
                    far=xy(edge,not ea); v=sub(far,here); ln=length(edge)
                    turn=dot(d,v)/(ln*n)
                    if turn<.80:continue
                    # Do not cross to a neighboring direction at a gore node.
                    if last[8] in ("FT","TF") and edge[8] in ("FT","TF"):
                        last_forward=(last[8]=="FT") != head
                        edge_forward=(edge[8]=="FT")==ea
                        if last_forward != edge_forward:continue
                    possible.append((turn,edge,ea,key))
                if len(possible)!=1:break
                _,edge,ea,key=possible[0]; seen.add(key)
                ln=length(edge); part=min(1.0,remain/ln)
                begin=sign*travelled; end=sign*(travelled+ln*part)
                if ea: publish(edge,0,part,begin,end)
                else: publish(edge,1-part,1,end,begin)
                travelled+=ln; last=edge; head=not ea
    # Select a deterministic owning record when two inventory points on
    # one deck yield overlapping uncertain offsets. Never duplicate beams.
    atlas=defaultdict(list); inventory=set()
    for r, spans in sorted(intervals.items()):
        boundaries=sorted({s for band in spans for s in band[:2]})
        for lo,hi in zip(boundaries,boundaries[1:]):
            mid=(lo+hi)*.5
            candidates=[b for b in spans if b[0]<=mid<=b[1]]
            if not candidates:continue
            head=min(candidates,key=lambda b:(abs((b[2]+b[3])*.5)+b[5]*2,b[4]))
            a,b,ma,mb,bin_,error=head
            x=ma+(mb-ma)*(lo-a)/(b-a)
            y=ma+(mb-ma)*(hi-a)/(b-a)
            atlas[r].append([lo,hi,round(x,3),round(y,3),bin_])
            inventory.add(bin_)
    return atlas,{k:options[k] for k in sorted(inventory)},used


def main():
    p=ArgumentParser()
    p.add_argument("--inventory",type=Path,required=True);p.add_argument("--fetch",action="store_true");p.add_argument("--check",action="store_true")
    args=p.parse_args()
    if args.fetch:fetch(args.inventory)
    data=json.loads(args.inventory.read_bytes())
    if data["spatialReference"]["wkid"]!=26918 or data.get("exceededTransferLimit") or len(data["features"])<200:
        raise SystemExit("expected a complete EPSG:26918 official structures export")
    raw=[]
    for f in data["features"]:
        a=f["attributes"];g=f["geometry"]
        raw.append([[a.get(k) for k in FIELDS.split(",")],g['x'],g['y']])
    raw.sort(key=lambda f:f[0][0])
    digest=hashlib.sha256(json.dumps(raw,separators=(",",":")).encode()).hexdigest()
    rows=[]
    for path in [DATA/"rochester.gis.gz",DATA/"rochester-waterfront.gis.gz",DATA/"rochester-municipal-roads.json.gz"]:
        with gzip.open(path,"rt") as source:
            rows.extend(r for group in json.load(source)["roads"].values() for r in group)
    spans,meta,summary=align(rows,data)
    record_index=defaultdict(list)
    for row,bands in spans.items():
        record_index[row[9]].append([*row[:6],row[7],row[8],bands])
    out=("## Generated NYSDOT bridge facts matched to the existing exact grade-aware road ports.\n"
         "## The reported span count does not fix actual support positions.\nextends RefCounted\n\n"
         f'const SOURCE_SHA256 := "{digest}"\n'
         f'const SOURCE_RECORDS := {len(raw)}\n'
         "# BIN: [feature carried, crossed, family, reported spans, length m, steel flag]\nconst STRUCTURES := {\n")
    out+="".join(f'\t"{k}": '+json.dumps(v,ensure_ascii=True,separators=(",",":"))+",\n" for k,v in meta.items())+"}\n"
    out+="# Road-epoch source ID: [exact rows with intervals and local BIN stations]\nconst ROWS := {\n"
    out+="".join(f"\t{json.dumps(k)}: "+json.dumps(v,ensure_ascii=True,separators=(",",":"))+",\n" for k,v in sorted(record_index.items()))+"}\n"
    if args.check and OUT.read_text()!=out:raise SystemExit("bridge frame facts do not match pinned source")
    if not args.check:OUT.write_text(out)
    print(f"Source rows {len(raw)}; {len(meta)} BINs; {len(spans)} exact rows; {dict(summary)}")


if __name__=="__main__":main()
