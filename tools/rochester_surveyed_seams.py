"""Join a legacy DEM-tied approach to the next bridge's positively observed
deck. Preserve its first actual known knot and derivative, and all downstream
controls. Full runout, not just the last split GIS row. No runtime fitting.
"""
import json,re,numpy as np
from collections import defaultdict
from pathlib import Path
def retie(base,bins,obs):
    profiles={};ports=defaultdict(list)
    for k,r in base.items():
        for j in (0,1):ports[(*k[j*2:j*2+2],k[4+j])].append((k,j))
    near=defaultdict(list)
    for b,edges in bins.items():
        pts=np.array(obs.get(b,[]))
        if len(pts)<4 or np.ptp(pts[:,0])<10:continue
        g,h=np.polyfit(pts[:,0],pts[:,4],1)
        if abs(g)>.09 or np.median(abs(pts[:,4]-g*pts[:,0]-h))>.18:continue
        for k,(s0,s1,lo,hi) in edges.items():
            for j,s in enumerate((s0,s1)):
                # Small projection beyond the last classified station is OK
                # only within a few metres of both physical and sampled deck.
                if lo-2<=s<=hi+2 and pts[:,0].min()-7<=s<=pts[:,0].max()+7:
                    near[(*k[j*2:j*2+2],k[4+j],k[6])].append((s*g+h,b))
    src=Path(__file__).resolve().parents[1]/'ff27/data/rochester/rochester_deck_repair_records.gd'
    blob=src.read_text().split('const PATHS := ')[1].split('const MEASURED_DECK_BANDS')[0].strip()
    original=json.loads(re.sub(r',\s*]',']',blob))
    for name,road,limit,knots,edges in original:
        if not name.endswith('_fitted'):continue
        for j,direction in ((0,1),(-1,-1)):
            knot=knots[j];next_knot=knots[j+direction]
            if knot[4] is not None or next_knot[4] is None:continue
            ep=(*knot[1:4],road)
            if ep not in near:continue
            hh=float(np.median([v[0] for v in near[ep]]))
            if max(abs(v[0]-hh) for v in near[ep])>.25:continue
            plus=next_knot[0];start=knot[0];run=abs(plus-start)
            if run<50:continue
            for e in edges:
                el,eh=e[-2:];k=(*e[:6],road,e[6]);flip=False
                if k not in base:
                    k=(e[2],e[3],e[0],e[1],e[5],e[4],road,e[6]);flip=True
                if k not in base:continue
                span=eh-el
                if eh<=min(start,plus)+.01 or el>=max(start,plus)-.01:continue
                q,_,yy,_=base[k];yy=yy.copy()
                # Determine baseline endpoint from its exact source, same
                # native function as other tiers and the legacy fit.
                key=(*knot[1:4],)
                if key not in ports:continue
                bb,idx=ports[key][0];delta=hh-base[bb][2][-idx]
                if abs(delta)<.25 or abs(delta)>8:continue
                station=np.linspace(eh,el,len(yy)) if flip else np.linspace(el,eh,len(yy))
                u=np.clip(abs(station-start)/run,0,1)
                correction=delta*(1-u*u*(3-2*u))
                target=yy+correction
                profiles[k]=(name,target)
    return profiles
