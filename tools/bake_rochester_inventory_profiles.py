#!/usr/bin/env python3
"""Fit whole NYSDOT bridge alignments to 3DEP class-17 returns, then tie them into
the existing actual Godot surface at both approaches. No mid-deck DEM samples
are used as alignment controls. Usage: dump_rochester_bridge_base.tscn, then
python3 tools/bake_rochester_inventory_profiles.py /tmp/<work>/base.json.
"""
import collections, gzip, json, math, sys
from pathlib import Path
import numpy as np
from rochester_coupled_bridge_fit import apply as coupled_fit
from rochester_bridge_approach_fairing import fair_approaches
from rochester_surveyed_seams import retie
from rochester_structural_fairing import solve as bounded_fit
from sample_rochester_bridge_lidar import bindings, OUT as LIDAR
from bake_rochester_ordinary_alignment import DATA

TARGET=DATA/'rochester-inventory-profiles.json.gz'
def sig(r):return (*r[:6],str(r[7]),str(r[9]))
def port(r,j):return (*r[2*j:2*j+2],r[4+j])
def fair(h0,h1,g0,g1,s):
    u=np.linspace(0,1,len(s)) if isinstance(s,int) else (s-s[0])/(s[-1]-s[0])
    length=s[-1]-s[0]
    return (1-u)**2*((1+2*u)*h0+u*length*g0)+u*u*((3-2*u)*h1+(u-1)*length*g1)
def normalized(x):
    return tuple(round(float(a),3) for a in x)
def bake(path,output_path=TARGET):
    doc=json.loads(Path(path).read_text()); obs=json.loads(gzip.decompress(LIDAR.read_bytes()))['observations']
    base={}; ports=collections.defaultdict(list); floors=collections.defaultdict(list)
    soft=set(); broad_only=set()
    for r,keep,raw,ground,*flags in doc:
        if flags and flags[0]:soft.add(sig(r))
        if len(flags)>1 and flags[1]:broad_only.add(sig(r))
        k=sig(r); base[k]=(r,keep,np.array(raw)*.001,np.array(ground)*.001)
        for j in (0,1):
            p=port(r,j); ports[p].append((k,j)); floors[p[:2]].append((p[2],raw[-j]*.001))
    bins=collections.defaultdict(dict)
    for fid,rows in bindings().items():
        for r in rows:
            k=(*r[:6],r[6],fid)
            for a,b,sa,sb,bin_ in r[8]:
                if abs(b-a)<.000001:continue
                step=(sb-sa)/(b-a);bins[bin_][k]=(sa-step*a,sa+step*(1-a),min(sa,sb),max(sa,sb))
    report={}; result=[]; reserved=collections.defaultdict(list)
    for bin_,initial in sorted(bins.items(),key=lambda kv:(kv[0] not in obs,kv[0])):
        stat=report[bin_]={}
        def reject(reason):stat['status']=reason
        if any(k not in base for k in initial):reject('missing native edge');continue
        if any(base[k][1] for k in initial):reject('existing authored alignment');continue
        # Sort by the signed longitudinal stations in the inventory binding.
        geom=sorted([(min(sa,sb),max(sa,sb),k,sb>sa) for k,(sa,sb,*_) in initial.items()])
        bot=min(v[2] for v in initial.values());top=max(v[3] for v in initial.values());L=top-bot
        if L<3 or any(abs(b-c)>.08 for (_,b,_,_),(c,_,_,_) in zip(geom,geom[1:])):
            reject('incomplete inventory geometry');continue
        # Never move a shared traffic junction: stop the collar at that
        # endpoint. Inside a deck the upper course may need a joint branch fit.
        inner_branches=[]
        for lo,hi,k,f in geom:
            r=base[k][0]
            for j,s in ((0,lo if f else hi),(1,hi if f else lo)):
                if bot+.1<s<top-.1 and len(ports[port(r,j)])>2:inner_branches.append(s)
        # Grow along the same topological and directional roadway, without
        # crossing a gore or moving an unrelated ramp's live connection.
        for left in (True,False):
            for _ in range(24):
                lo,hi,k,f=geom[0 if left else -1];r=base[k][0]
                far=lo if left else hi;bnd=bot if left else top
                if abs(far-bnd)>=120:break
                j=(0 if f else 1) if left else (1 if f else 0)
                prt=port(r,j); edges=ports[prt]
                same=[t for t in edges if t[0]!=k and t[0][6]==k[6]]
                if len(same)!=1:break
                nk,nj=same[0]
                if nk is None or nk in [g[2] for g in geom] or nk[6]!=k[6] or base[nk][1]:break
                nr=base[nk][0];length=math.dist(nr[:2],nr[2:4]);old=math.dist(r[:2],r[2:4])
                p=port(r,1-j);q=port(nr,1-nj)
                if (prt[0]-p[0])*(q[0]-prt[0])+(prt[1]-p[1])*(q[1]-prt[1])<.6*old*length:break
                if left:geom.insert(0,(far-length,far,nk,nj==1))
                else:geom.append((far,far+length,nk,nj==0))
        # Clip to first same-grade shared nodes on approach (including knots
        # inside an outermost binding row).
        left=max(bot-120,geom[0][0]);right=min(top+120,geom[-1][1])
        for lo,hi,k,f in geom:
            r=base[k][0]
            for j,s in ((0,lo if f else hi),(1,hi if f else lo)):
                if len(ports[port(r,j)])>2:
                    if s<bot-38:left=max(left,s)
                    if s>top+38:right=min(right,s)
        if right<=left:reject('empty approach');continue
        s=np.unique(np.round(np.r_[np.linspace(left,right,max(4,math.ceil((right-left)/1.5))+1),
                    left,right,bot,top,[(v) for g in geom for v in g[:2] if left<v<right]],4))
        raw=np.zeros_like(s);floor=np.zeros_like(s); constraints=[]
        for lo,hi,k,f in geom:
            r,_,raw0,gr=base[k];mask=(s>=lo-.06)&(s<=hi+.06)
            t=np.clip((s[mask]-lo)/(hi-lo),0,1);t=t if f else 1-t
            unit=np.linspace(0,1,len(raw0));raw[mask]=np.interp(t,unit,raw0);floor[mask]=np.interp(t,unit,gr)
            for j,ss in ((0,lo if f else hi),(1,hi if f else lo)):
                if left-.05<=ss<=right+.05:
                    p=port(r,j)
                    for lev,h in floors[p[:2]]:
                        if abs(lev-p[2])>=.5:constraints.append((ss,lev-p[2],h))
        i0=np.argmin(abs(s-bot));i1=np.argmin(abs(s-top));body=(s>=bot-.005)&(s<=top+.005)
        if i1<=i0:reject('too short');continue
        o=np.array(obs.get(bin_,[])); valid=False; confidence='approach-inferred'
        if len(o)>=3 and np.ptp(o[:,0])>=.38*L:
            ind=np.ones(len(o),dtype=bool)
            for _ in range(3):
                if ind.sum()<3:break
                slope,bias=np.polyfit(o[ind,0],o[ind,4],1)
                res=abs(o[:,4]-(slope*o[:,0]+bias));ind=res<.47
            valid=ind.sum()>=3 and np.ptp(o[ind,0])>=.38*L and abs(slope)<=.10
            if valid: confidence='class17';stat['observations']=int(ind.sum())
        # Fallback: keep the legacy centre crossing clearance, but fit one
        # continuous physical course rather than imitating the valley below.
        if not valid:
            slope=np.clip((raw[i1]-raw[i0])/L,-.038,.038)
            bias=np.percentile(raw[body]-slope*s[body],85)
        deck=slope*s+bias
        # Bound midsurface clearance loss for a different level crossing,
        # even if the bridge measurement is plausible and the *underpass* is
        # wrong. Historic surveyed courses are never reclassified  as guesses.
        need=0.
        for ss,diff,h in constraints:
            if bot-.1<=ss<=top+.1 and diff<0:
                before=np.interp(ss,s,raw)-h
                need=max(need,h+min(max(before,0),4.8)-(slope*ss+bias))
        if need>.45 and valid:reject('conflicting lower crossing needs coupled fit');continue
        if need>1.6:reject('inferred clearance ambiguous');continue
        if need>0:bias+=need;deck+=need

        solved=deck.copy(); feasible=True
        for side,ix in ((True,i0),(False,i1)):
            take=(s<=s[ix]) if side else (s>=s[ix])
            v=s[take];h=raw[take];target=deck[ix]
            if len(v)<2 or v[-1]-v[0]<3:
                if abs(raw[ix]-target)>.12:feasible=False
                continue
            if side:
                g=(np.interp(min(v[-1],v[0]+4),v,h)-h[0])/min(4,v[-1]-v[0])
                solved[take]=fair(h[0],target,g,slope,v)
            else:
                g=(h[-1]-np.interp(max(v[0],v[-1]-4),v,h))/min(4,v[-1]-v[0])
                solved[take]=fair(target,h[-1],slope,g,v)
        if not feasible:reject('no safe approach length');continue
        if any(diff<0 and np.interp(ss,s,solved)<min(np.interp(ss,s,raw),h+4.8)-.10
                or diff>0 and np.interp(ss,s,solved)>max(np.interp(ss,s,raw),h-4.8)+.10 for ss,diff,h in constraints):
            reject('crossing conflict on approach');continue
        if max(abs(solved-raw))<.08:reject('already aligned');continue
        pitch=1.; ev=np.linspace(left,right,math.ceil((right-left)/pitch)+1);dx=ev[1]-ev[0]
        oldg=abs(np.diff(np.interp(ev,s,raw)))/dx;newg=abs(np.diff(np.interp(ev,s,solved)))/dx
        if max(newg)>max(.13,max(oldg)+.005):reject('new approach would be too steep');continue
        # A supported deck may stand above open ground. A collar must not
        # bore through rising terrain or float several metres where level=0.
        bad=False
        for lo,hi,k,f in geom:
            r=base[k][0];m=(s>=lo)&(s<=hi)&(~body)
            t=np.clip((s[m]-lo)/(hi-lo),0,1);t=t if f else 1-t
            level=r[4]+(r[5]-r[4])*t
            residual=solved[m]-floor[m];was=raw[m]-floor[m]
            # A physically marked approach may receive local fill/cut. The
            # terrain writer clips fill at genuinely lower pavement and never
            # fills under the inventory deck itself or under another tier.
            if np.any((level<=.12)&((residual<np.minimum(was-.35,-3.7))|(residual>np.maximum(was+2.05,2.45)))):bad=True
        if bad:reject('adjacent ground needs earthwork');continue
        edges=[];clash=False
        for lo,hi,k,f in geom:
            a=max(lo,left);b=min(hi,right)
            if b-a<.10:continue
            t0=(a-lo)/(hi-lo);t1=(b-lo)/(hi-lo)
            if not f:t0,t1=1-t1,1-t0
            t0=max(0,t0);t1=min(1,t1)
            if any(min(t1,h)-max(t0,l)>.001 for l,h in reserved[k]):clash=True;break
            v=np.linspace(a,b,max(1,math.ceil((b-a)/1.5))+1)
            heights=np.rint(1000*np.interp(v,s,solved)).astype(int)
            # Evaluable earthwork is an approach-only interval. Never
            # backfill a reported bridge opening, river, or cross-level port.
            supports=[]
            for va,vb in ((a,min(b,bot)),(max(a,top),b)):
                if vb-va<.15:continue
                qa=(va-lo)/(hi-lo);qb=(vb-lo)/(hi-lo)
                if not f:qa,qb=1-qb,1-qa
                if any(abs(l-port(base[k][0],j)[2])>.5 for j in [0,1] for l,_ in floors[port(base[k][0],j)[:2]]):continue
                supports.append([round(qa,7),round(qb,7)])
            edges.append([list(k),round(t0,7),round(t1,7),(heights if f else heights[::-1]).tolist(),supports])
        # Full height changes extend into EVERY side road sharing a moved
        # junction port, in a bounded collar. This prevents vertical steps to
        # a ramp/side street without moving its next physical junction.
        main_keys={g[2] for g in geom}
        branch_cells={}
        for lo,hi,k,f in geom:
            r=base[k][0]
            for j,ss in ((0,lo if f else hi),(1,hi if f else lo)):
                if not left+.05<ss<right-.05:continue
                prt=port(r,j);h=np.interp(ss,s,solved)
                # Includes a third arm with a different name or traffic
                # direction, not just the two edges chosen for this bridge.
                for nk,nj in ports[prt]:
                    if nk in main_keys:continue
                    if len(ports[prt])<3:continue
                    branch_cells[nk,nj]=h
        extra=0; unsolved=False
        for (nk,nj),h in branch_cells.items():
            nr,keep,raw0,gnd=base[nk];start=raw0[-nj];delta=h-start
            if abs(delta)<.012:continue
            if keep or any(nk in val for bid,val in bins.items() if bid!=bin_):
                unsolved=True;break
            path=[];entry=nj;key=nk;touched=set();length=0.;grade_separated=False
            # Grow through tile and curve splits until a physically useful
            # runout, stopping before a branching/protected connection.
            while length<95 and key not in touched and key not in main_keys:
                touched.add(key);edge,locked,samples,ground=base[key]
                if locked or reserved[key]:break
                ll=math.dist(edge[:2],edge[2:4]);n0=port(edge,entry);n1=port(edge,1-entry)
                if any(abs(l-n0[2])>=.5 for l,_ in floors[n0[:2]]) and length>.1:
                    break
                n=ports[n1];path.append((key,entry,length,ll));length+=ll
                if len(n)!=2 or any(abs(l-n1[2])>=.5 for l,_ in floors[n1[:2]]):break
                others=[p for p in n if p[0]!=key]
                if len(others)!=1:break
                key,entry=others[0]
                if key[6]!=nk[6] or any(key in val for bid,val in bins.items() if bid!=bin_): break
            length=min(length,95)
            if length<max(5,abs(delta)*8):unsolved=True;break
            for key,entry,dist,ll in path:
                if dist>=length:continue
                edge,_,org,grnd=base[key];run=min(ll,length-dist)
                u=np.linspace(0,run/ll,max(1,math.ceil(run/1.5))+1)
                t=u if entry==0 else 1-u;v=(dist+u*ll)/length
                yy=np.interp(t,np.linspace(0,1,len(org)),org)+delta*(1-v*v*(3-2*v))
                t0,t1=min(t),max(t);sg=max(abs(np.diff(yy)))*((len(yy)-1)/run)
                if sg>max(.14,max(abs(np.diff(org)))*(len(org)-1)/ll+.035):unsolved=True;break
                # Fail closed on coincident branches from this or another BIN.
                if any(min(t1,hh)-max(t0,ll_)>.001 for ll_,hh in reserved[key]) or any(tuple(e[0])==key for e in edges):unsolved=True;break
                hh=np.rint(yy*1000).astype(int)
                edges.append([list(key),round(t0,7),round(t1,7),(hh if entry==0 else hh[::-1]).tolist(),[]]);extra+=1
            if unsolved:break
        if unsolved:reject('shared junction or protected branch needs coupled fit');continue
        if clash:reject('overlap neighbouring fit');continue
        for k,t0,t1,_,_seats in edges:reserved[tuple(k)].append((t0,t1))
        stat.update(status='fitted',source=confidence,side_road_edges=extra,body_m=round(L,2),reach_m=round(right-left,2),
                    body_grade_before=round(float(max(abs(np.diff(np.interp(np.linspace(bot,top,max(3,math.ceil(L/2))+1),s,raw))))*(max(3,math.ceil(L/2))/L)*100),2),
                    body_grade_after=round(float(abs(slope)*100),2),max_before=round(float(max(oldg)*100),2),max_after=round(float(max(newg)*100),2))
        result.append([bin_,confidence,edges])
    # A difficult crossing is not discarded. Where measured vertical datum and
    # absolute collision-clearance controls conflict, do a constrained fit
    # on the exact physical structure and keep the reason in the audit.
    for bin_,pr in sorted(report.items()):
        if pr['status'] in ('fitted','existing authored alignment','missing native edge'):continue
        geom=sorted([(min(v[0],v[1]),max(v[0],v[1]),k,v[1]>v[0]) for k,v in bins[bin_].items()])
        solution=bounded_fit(geom,base,ports,floors,reserved,bin_,obs.get(bin_,[]))
        if solution is None:continue
        source,edges,stats=solution
        pr['constraint']=pr['status'];pr.update(stats)
        result.append([bin_,source,edges])
        for k,t0,t1,_,_ in edges:reserved[tuple(k)].append((t0,t1))
    # Authoritative evidence at an older synthetic approach endpoint.
    # Tie every touching upper-tier corner (including a branch) to the
    # same amended height; do not move any underpassing tier.
    amended=retie(base,bins,obs); anchors={};by_fit=collections.defaultdict(list)
    for k,(name,heights) in amended.items():
        r,keep,old,gr=base[k]
        for j in (0,1):
            if abs(heights[-j]-old[-j])>.001:anchors[port(r,j)]=float(heights[-j])
        by_fit[name].append([list(k),0.,1.,np.rint(heights*1000).astype(int).tolist(),[]])
        soft.discard(k)
    for name,rows in sorted(by_fit.items()):result.append(['tie:'+name,'survey-adjacent-approach',rows])
    coupled=coupled_fit(base,bins,obs,report,result,LIDAR.with_name('rochester-bridge-ground-lidar.json.gz'),soft,anchors)
    print('Coupled regional solve',coupled,flush=True)
    approach=fair_approaches(base,bins,result,soft | broad_only)
    print("Tied bridge approaches",approach,flush=True)
    out=dict(schema=1,coupled=coupled,approaches=approach,source='3DEP NY_FEMAR2_Central_3_2018 class 17 + NYSDOT BIN',profiles=result,inventory=report)
    body=json.dumps(out,sort_keys=True,separators=(',',':')).encode()
    output_path.write_bytes(gzip.compress(body,mtime=0))
    print('ALL',len(report),'STATUS',collections.Counter(r['status'] for r in report.values()),'FITS',collections.Counter(r[1] for r in result))
if __name__=='__main__':
    import argparse
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("native_baseline")
    parser.add_argument("--output",type=Path,default=TARGET,help="optional scratch pack for byte-for-byte validation")
    args=parser.parse_args()
    bake(args.native_baseline,args.output)
