#!/usr/bin/env python3
"""Offline city-completeness layer; retain the two release GIS packs as immutable parents.

Fetch an ID inventory first; never silently publish a truncated ArcGIS response.
Select whole public motor-road source objects crossing the municipal interior or
sharing a municipal address-side (including border streets); keep their natural
junctions rather than creating dead ends at the city boundary. Do not invent
lane counts or treat NYS travel speed as a surveyed speed limit.
"""
import argparse
import gzip
import hashlib
import json
import math
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from bake_rochester_city_markings import category as paint_class
from build_rochester_slice import E0, N0, DX, DZ, FIELDS, ROADS, TILE, api
DATA = Path(__file__).resolve().parents[1]/'ff27/data/rochester'
BOUNDARY = 'https://maps.cityofrochester.gov/server/rest/services/Hosted/City_Boundary/FeatureServer/0'
NORTH = 13312
ADDITIONAL = 'OBJECTID,Status,ACC,JURISDICTION,LeftCityTownName,RightCityTownName'
PARENTS = ('rochester.gis.gz','rochester-waterfront.gis.gz')
OUT = 'rochester-municipal-roads.json.gz'
PROOF = 'rochester-municipal-inventory.json'
PUBLIC_JURISDICTIONS = {'01','02','03','06','12','13'}
def encode(obj):
    return json.dumps(obj,sort_keys=True,separators=(',',':'),ensure_ascii=False,allow_nan=False).encode()
def sha(blob): return hashlib.sha256(blob).hexdigest()
def chunks(a,n): return (a[i:i+n] for i in range(0,len(a),n))
def fetch():
    boundary=api(BOUNDARY+'/query',where="swiscode='261400'",outFields='swiscode',outSR=26918)
    if not boundary['features'] or boundary.get('exceededTransferLimit') or boundary['spatialReference']['wkid']!=26918:
        raise ValueError('Invalid municipal boundaries')
    pts=[p for f in boundary['features'] for r in f['geometry']['rings'] for p in r]
    ext=','.join(str(fn(p[i] for p in pts)) for fn,i in ((min,0),(min,1),(max,0),(max,1)))
    ids=sorted(api(ROADS+'/query',where='1=1',geometry=ext,inSR=26918,geometryType='esriGeometryEnvelope',
                   spatialRel='esriSpatialRelIntersects',returnIdsOnly='true')['objectIds'])
    def page(group):
        d=api(ROADS+'/query',objectIds=','.join(map(str,group)),outFields=FIELDS+','+ADDITIONAL,
              outSR=26918,returnGeometry='true')
        if (d.get('exceededTransferLimit') or d['spatialReference']['wkid']!=26918
            or sorted(f['attributes']['OBJECTID'] for f in d['features'])!=group):
            raise ValueError('Incomplete municipal street source page')
        return d['features']
    with ThreadPoolExecutor(5) as pool: roads=[f for pg in pool.map(page,chunks(ids,180)) for f in pg]
    return boundary,roads
class City:
    """Even-odd across each multipart feature, union between features; spatially indexed."""
    def __init__(self,boundary):
        self.features=[]
        for f in boundary['features']:
            bands=defaultdict(list)
            for ring in f['geometry']['rings']:
                for a,b in zip(ring,ring[1:]+ring[:1]):
                    if a==b: continue
                    for j in range(math.floor(min(a[1],b[1])/128),math.floor(max(a[1],b[1])/128)+1):
                        bands[j].append((a,b))
            self.features.append(bands)
    def contains(self,p):
        x,y=p
        for bands in self.features:
            crossings=sum(1 for a,b in bands.get(math.floor(y/128),())
                if (a[1]>y)!=(b[1]>y) and x < a[0]+(y-a[1])*(b[0]-a[0])/(b[1]-a[1]))
            if crossings%2: return True
        return False
    def intersects(self,lines):
        for line in lines:
            if any(self.contains(p) for p in line): return True
            for a,b in zip(line,line[1:]):
                # Endpoints can both be outside a narrow/inset piece.
                ts={0.0,1.0}; dx,dy=b[0]-a[0],b[1]-a[1]
                for bands in self.features:
                    for j in range(math.floor(min(a[1],b[1])/128),math.floor(max(a[1],b[1])/128)+1):
                        for u,v in bands.get(j,()):
                            vx,vy=v[0]-u[0],v[1]-u[1]; det=dx*vy-dy*vx
                            if abs(det)<1e-12: continue
                            ux,uy=u[0]-a[0],u[1]-a[1]
                            t=(ux*vy-uy*vx)/det; s=(ux*dy-uy*dx)/det
                            if 0<t<1 and 0<=s<=1: ts.add(t)
                if len(ts)>2:
                    vs=sorted(ts)
                    if any(self.contains((a[0]+dx*(s+t)/2,a[1]+dy*(s+t)/2)) for s,t in zip(vs,vs[1:])): return True
        return False
def excluded(attrs):
    fc=attrs['FCC'] or ''
    if attrs['Status']!='Active': return 'inactive'
    if attrs['JURISDICTION'] not in PUBLIC_JURISDICTIONS: return 'non-public/unknown jurisdiction '+str(attrs['JURISDICTION'])
    if fc[:2] not in {'A1','A2','A3','A4'} and fc not in {'A60','A61','A62','A63','A64','A73'}:
        return 'non-road/restricted/unclassified FCC '+fc
    return ''
def interpolate(a,b,t): return a+(b-a)*t
def fragments(feature):
    a=feature['attributes']; ft,tt=a['FromZlev'] or 0,a['ToZlev'] or 0
    fc=a['FCC']; shield,hwy=a['SHIELD'],a['HighwayNumber']
    name=f'{shield}-{hwy}' if shield and hwy else (a['CompleteStreetName'] or 'Unnamed road')
    width=5.1 if shield=='I' else 3.5 if fc in {'A60','A63'} else 4.2
    for path in feature['geometry']['paths']:
        lengths=[math.dist(v,w) for v,w in zip(path,path[1:])]; total=sum(lengths); station=0.0
        for v,w,length in zip(path,path[1:],lengths):
            l0=interpolate(ft,tt,station/total) if total else ft
            station+=length
            if length<.005: continue
            l1=interpolate(ft,tt,station/total)
            ax,az,bx,bz=v[0]-E0,N0-v[1],w[0]-E0,N0-w[1]
            ts={0.,1.}
            for s,t in ((ax,bx),(az,bz)):
                if abs(t-s)<1e-8: continue
                for i in range(math.floor(min(s,t)/TILE)+1,math.ceil(max(s,t)/TILE)):
                    ts.add((i*TILE-s)/(t-s))
            cuts=sorted(ts)
            for s,t in zip(cuts,cuts[1:]):
                x,z=interpolate(ax,bx,(s+t)/2),interpolate(az,bz,(s+t)/2)
                if not(-DX<=x<DX and -NORTH<=z<DZ): continue
                xy=[round(interpolate(v,w,d),2) for d in [s,t] for v,w in [(ax,bx),(az,bz)]]
                if xy[:2]==xy[2:]: continue
                yield (f'{math.floor(x/TILE)},{math.floor(z/TILE)}',
                       [*xy,round(interpolate(l0,l1,s),2),round(interpolate(l0,l1,t),2),width,name,a['OneWay'] or '',str(a['NYSStreetID'])])
def baked_parts(candidate,old):
    """Subtract only co-linear overlap of the SAME NYS ID in the same tile.
    Include partial boundary rows instead of dropping the entire ID. Reuse
    the old actual endpoints at the data vintage seam to keep it weldable."""
    ax,az,bx,bz=candidate[:4]; dx,dz=bx-ax,bz-az; d=math.hypot(dx,dz)
    covered=[]; snaps={}
    for r in old:
        if candidate[:4]==r[:4] or candidate[:4]==r[2:4]+r[:2]: return []
        # Closely parallel lines of the same ID are a valid overlap only when
        # perpendicular residual at both old ends is at most 10 centimetres.
        if max(abs((x-ax)*dz-(z-az)*dx)/d for x,z in (r[:2],r[2:4]))>.10: continue
        ends=sorted((((r[i]-ax)*dx+(r[i+1]-az)*dz)/(d*d),i) for i in (0,2))
        lo=max(0.,ends[0][0]); hi=min(1.,ends[1][0])
        if (hi-lo)*d<=.01:continue
        for t,i in ends:
            if 0<t<1:snaps[t]=(r[i],r[i+1],r[4+i//2])
        covered.append((lo,hi))
    intervals=[];start=0.
    for lo,hi in sorted(covered)+[(1.,1.)]:
        if (lo-start)*d>.02: intervals.append((start,lo))
        start=max(start,hi)
    out=[]
    for s,t in intervals:
        v,w=[snaps.get(i,(round(ax+i*dx,2),round(az+i*dz,2),round(interpolate(*candidate[4:6],i),2))) for i in (s,t)]
        if v[:2]!=w[:2]:out.append([*v[:2],*w[:2],v[2],w[2],*candidate[6:]])
    return out
def build(boundary,features):
    old=defaultdict(list);parents={}
    for path in PARENTS:
        raw=(DATA/path).read_bytes();parents[path]=sha(raw)
        for k,rows in json.loads(gzip.decompress(raw))['roads'].items():
            for r in rows:old[(k,str(r[9]))].append(r)
    city=City(boundary);out=defaultdict(list); stats=Counter(); reasons=Counter(); classifications=Counter(); added_ids=[]; inventory=[]
    profiles={}; examples=defaultdict(list); new_m=0.; expected_m=0.; checked_rows=0; remaining_uncovered_m=0; remaining_ids=set(); inventory_seen=set()
    for f in sorted(features,key=lambda f:str(f['attributes']['NYSStreetID'])):
        a=f['attributes']; id_=str(a['NYSStreetID']); lines=f['geometry']['paths']
        municipal='Rochester' in (a['LeftCityTownName'],a['RightCityTownName'])
        if not municipal and not city.intersects(lines): continue
        stats['municipal_or_intersecting_source_ids']+=1
        why=excluded(a)
        if why: reasons[why]+=1;continue
        if id_ in inventory_seen: raise ValueError('Repeated NYSStreetID '+id_)
        inventory.append(id_); inventory_seen.add(id_); classifications[a['FCC']]+=1
        source_rows=list(fragments(f))
        if not source_rows: raise ValueError('Source row completely outside playable bounds: '+id_)
        additions=0.; before_len=0.
        for key,r in source_rows:
            length=math.dist(r[:2],r[2:4]); expected_m+=length;before_len+=length
            existing=old.get((key,id_),[])
            extra=baked_parts(r,existing)
            for rr in extra:
                out[key].append(rr);additions+=math.dist(rr[:2],rr[2:4])
            # A fresh subtraction over the candidate plus both frozen layers
            # checks source coverage including IDs that cross the waterfront seam.
            if length>.06:
                checked_rows+=1
                for rem in baked_parts(r,[*existing,*extra]):
                    left=math.dist(rem[:2],rem[2:4])
                    if left>.06:
                        remaining_uncovered_m+=left; remaining_ids.add(id_)
        new_m+=additions
        outcome='complete_before' if additions==0 else ('absent_before' if abs(before_len-additions)<.05 else 'partial_before')
        stats[outcome]+=1
        if additions:
            added_ids.append(id_)
            fc=a['FCC']; kind=('ramp' if fc in ('A60','A63') else 'service' if fc in ('A64','A73') else
                          'freeway' if fc.startswith('A1') else 'arterial' if fc.startswith('A2') or a['ACC']=='2' else
                          'collector' if fc.startswith('A3') or a['ACC']=='3' else 'local')
            profiles[id_]=[fc,a['JURISDICTION'],kind,paint_class(a)]
        if len(examples[outcome])<10: examples[outcome].append([id_,a['CompleteStreetName']])
    if remaining_ids: raise ValueError(f'Uncovered drivable source IDs: {sorted(remaining_ids)}')
    if len(inventory)<5000 or not added_ids: raise ValueError('Unexpected city street coverage')
    pack={'version':1,'crs':26918,'parents':parents,'roads':out,'profiles':profiles,'new_rows':sum(map(len,out.values()))}
    proof={'sources':[ROADS,BOUNDARY],'selection':'Active motor roads (FCC A1–A4, A60–64 and A73) in public jurisdictions. Entire source segments with either Rochester municipal address side or positive geometric intersection with the municipal polygon. Private roads, driveways, parking aisles, footpaths, gated/unknown uses are not newly routed. Lengths include short continuations to natural intersections at borders and count each mapped carriageway separately.',
        'envelope_objects':len(features),'accepted_ids':len(inventory),'remaining_uncovered_ids':len(remaining_ids),'remaining_uncovered_m':remaining_uncovered_m,'source_fragments_checked_above_6cm':checked_rows,
        'stats':dict(stats),'excluded_by_reason':dict(reasons),'fcc_accepted':dict(classifications),'examples':dict(examples),
        'addition_rows':pack['new_rows'],'tiles_receiving_additions':len(out),'accepted_centreline_m':round(expected_m,2),'added_centreline_m':round(new_m,2),
        'accepted_id_sha256':sha(encode(sorted(inventory))),'added_ids_sha256':sha(encode(sorted(added_ids))),'parents':parents}
    return pack,proof
def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check',action='store_true',help='compare regenerated outputs with the published versions without writing them')
    parser.add_argument('--cache',nargs=2,metavar=('BOUNDARY_JSON','STREETS_JSON_GZ'),help='use a complete cached fetch instead of accessing public services')
    args=parser.parse_args()
    if args.cache: boundary=json.loads(Path(args.cache[0]).read_bytes());features=json.load(gzip.open(args.cache[1]))
    else: boundary,features=fetch()
    pack,proof=build(boundary,features)
    payload=gzip.compress(encode(pack),compresslevel=9,mtime=0)
    proof['supplement_sha256']=sha(payload)
    report=json.dumps(proof,indent=2,sort_keys=True)+'\n'
    if args.check:
        if payload!=(DATA/OUT).read_bytes() or report!=(DATA/PROOF).read_text():
            raise SystemExit('Municipal network or coverage manifest differs; review source changes before publishing.')
    else:
        (DATA/OUT).write_bytes(payload)
        (DATA/PROOF).write_text(report)
    print(json.dumps({k:v for k,v in proof.items() if k not in ('examples','sources','parents','selection')},indent=2))
if __name__=='__main__': main()
