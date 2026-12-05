"""Offline station-graph fairing for the approaches to the mapped NYSDOT bridges.

Ground and deck survey fits seed the surface. A station belongs to a physical
road (XY + topology tier at intersections), not a raster pixel. Only connected
approaches with a measured, severe short-wave grade or slope reversal may move.
Keep the actual bridge body, exterior junctions, other authored courses and
crossing separation. No solver, lookup or data download at run time.
"""
from collections import defaultdict
from heapq import heappush, heappop
import math
import numpy as np


def fair_approaches(base, bins, profiles, soft=()):
    # Reconstruct the existing shipping evaluator at offline stations, including
    # the sparse delta collars which end within (not only at the end of) a row.
    curves=defaultdict(list); binds=defaultdict(list)
    for _,_,rows in profiles:
        for k,a,b,h,s in rows:curves[tuple(k)].append((a,b,np.array(h)*.001,s))
    for bands in bins.values():
        for k,(s0,s1,lo,hi) in bands.items():
            binds[k].append(sorted(((lo-s0)/(s1-s0),(hi-s0)/(s1-s0))))
    idx={};coords=[];hz=[];links=[];rowidx={};sa=[];sb=[];dl=[];caps=[];pin=set()
    seed=set(); nearby_seeds=set(); bodies=set();levels=defaultdict(set);ports=defaultdict(list)
    for k,(r,protected,raw,_) in base.items():
        L=math.dist(r[:2],r[2:4])
        if L<.01:continue
        n=max(1,math.ceil(L/2))
        t=np.linspace(0,1,n+1);y=np.interp(t,np.linspace(0,1,len(raw)),raw)
        for lo,hi,h,_ in curves[k]:
            take=(t>=lo-1e-8)&(t<=hi+1e-8)
            y[take]=np.interp(t[take],np.linspace(lo,hi,len(h)),h)
        ri=[];ids=[]
        for j,v in enumerate(y):
            end=j==0 or j==n
            u=t[j];pt=(*r[:2],r[4]) if j==0 else ((*r[2:4],r[5]) if j==n else (k,j))
            i=idx.get(pt)
            if i is None:
                i=len(hz);idx[pt]=i;hz.append(v);links.append([])
                coords.append((r[0]+u*(r[2]-r[0]),r[1]+u*(r[3]-r[1])))
            if end:ports[i].append(k);levels[pt[:2]].add((pt[2],i))
            # A BIN interval is an elevation control. Adjacent points just
            # outside its ends remain adjustable as an approach, not the body.
            if any(lo-1e-7<=u<=hi+1e-7 for lo,hi in binds[k]):pin.add(i); bodies.add(i)
            if protected and k not in soft and not curves[k]:pin.add(i)
            ri.append(i)
            if j:
                a=ri[-2];d=L/n
                limit=.075 if r[7].startswith('I-') else .09
                ids.append(len(sa));sa.append(a);sb.append(i);dl.append(d);caps.append(limit)
                links[a].append((i,d));links[i].append((a,d))
                if abs(y[j]-y[j-1])>.115*d:
                    (seed if curves[k] else nearby_seeds).update((a,i))
        rowidx[k]=(ri,ids)
    # A rise on the next raw approach row is still a bridge approach: don't
    # stop surveying at the boundary of last generation's sparse cache.
    within={i:0. for i in bodies};h=[(0.,i) for i in sorted(bodies)]
    while h:
        x,i=heappop(h)
        if x!=within[i]:continue
        for j,l in links[i]:
            w=x+l
            if w<within.get(j,181.) and w<=180:within[j]=w;heappush(h,(w,j))
    seed.update(j for j in nearby_seeds if j in within)
    if not seed:return {}
    dist=np.full(len(hz),np.inf);heap=[]
    for i in seed:dist[i]=0;heappush(heap,(0,i))
    # If a collar reaches a long source row, include its own slope
    # defects to the next exterior tie rather than simply copying the far
    # end of a steep ramp untouched into the new profile.
    propagated=set()
    row_seeds={k: set(rows)&nearby_seeds for k,(rows,_) in rowidx.items()}
    vertex_rows=defaultdict(list)
    for k,(rr,_) in rowidx.items():
        for i in rr:vertex_rows[i].append(k)
    while heap:
        v,i=heappop(heap)
        if v!=dist[i]:continue
        if v<130:
            for k in vertex_rows[i]:
                if k in propagated or not row_seeds[k]:continue
                propagated.add(k)
                for j in row_seeds[k]:
                    if dist[j]>0:dist[j]=0;heappush(heap,(0,j))
        for j,l in links[i]:
            w=v+l
            if w<dist[j] and w<=150:dist[j]=w;heappush(heap,(w,j))
    hz=np.array(hz);sa=np.array(sa);sb=np.array(sb);dl=np.array(dl)
    active=(dist[sa]<150)|(dist[sb]<150)
    fixed=dist>=145;fixed[list(pin)]=True
    for i,keys in ports.items():
        if len(keys)==1:fixed[i]=True # missing exterior continuation/dead end
    # Constraints for unlike tiers are inequalities, NEVER equal-height ties.
    # Only the weakly observed parts move. Preserve the old clearance up to
    # the existing 4.8m fitting floor; preserving a bad 2m gap mustn't be
    # described as certifying a real-world underpass.
    pairs=[]
    for p,values in levels.items():
        for lo,i in values:
            for hi,j in values:
                if hi>=lo+.4 and min(dist[i],dist[j])<=150 and hz[j]>hz[i]:
                    pairs.append((i,j,min(4.8,hz[j]-hz[i])))
    orig=hz.copy()
    # Weighted station graph: the 12cm tile sliver gets no more vote in a
    # vertical profile than 12cm of its neighboring ten-metre road section.
    mass=np.bincount(np.r_[sa,sb],np.r_[dl,dl],minlength=len(hz))
    aa=sa[active];bb=sb[active];c=dl[active]*np.array(caps)[active]
    # Immutable surveyed points can be steeper than the gameplay target.
    # Don't relax or disguise those; only solve adjustable edges.
    adjustable=~(fixed[aa]&fixed[bb]);aa=aa[adjustable];bb=bb[adjustable];c=c[adjustable]
    # Greedy edge coloring -> exact disjoint projections, deterministic even
    # when a five-arm junction / tiny GIS sliver meets a tile boundary.
    a=list(aa);b=list(bb);lim=list(c);bi=[True]*len(a)
    for i,j,gap in pairs:
        if fixed[i] and fixed[j]:continue
        a.append(j);b.append(i);lim.append(-gap);bi.append(False)
    a=np.array(a);b=np.array(b);lim=np.array(lim);bi=np.array(bi)
    colors=[];assigned=defaultdict(set)
    for e,(i,j) in enumerate(zip(a,b)):
        color=0
        while color in assigned[i] or color in assigned[j]:color+=1
        if color==len(colors):colors.append([])
        colors[color].append(e);assigned[i].add(color);assigned[j].add(color)
    passes=[]
    for ee in colors:
        i=a[ee];j=b[ee];wi=(~fixed[i])/mass[i];wj=(~fixed[j])/mass[j];w=wi+wj
        passes.append((i,j,lim[ee],bi[ee],wi/w,wj/w))
    # Smooth sharp grade reversals only in affected connected collars. Freeze
    # at verified control stations; smoothing doesn't alter topology or hide
    # genuine level separation. Distance-aware neighbors avoid micro-edges
    # becoming artificial control points.
    left=[];mid=[];right=[];alpha=[];gain=[]
    for i in np.flatnonzero(~fixed):
        if len(links[i])!=2:continue
        (u,du),(v,dv)=links[i];left.append(u);mid.append(i);right.append(v);alpha.append(du/(du+dv));gain.append(.3*max(0,min(1,(145-dist[i])/45)))
    left=np.array(left,int);mid=np.array(mid,int);right=np.array(right,int);alpha=np.array(alpha);gain=np.array(gain)
    for it in range(4500):
        if it<450 and it%3==0:
            hz[mid]+=gain*(hz[left]*(1-alpha)+hz[right]*alpha-hz[mid])
        peak=0.
        for i,j,cap,two,wi,wj in passes:
            delta=hz[j]-hz[i];err=np.where(two,delta-np.clip(delta,-cap,np.maximum(cap,0)),np.maximum(0,delta-cap))
            peak=max(peak,float(np.max(abs(err))));hz[i]+=wi*err;hz[j]-=wj*err
        if it>450 and peak<.0002:break
    # Road access and underpass clearance take precedence over a target
    # grade. End the iterations on the actual crossing inequalities.
    for _ in range(16):
        for i,j,g in pairs:
            miss=g-(hz[j]-hz[i])
            if miss<=0:continue
            v=(not fixed[i])/mass[i];w=(not fixed[j])/mass[j]
            if v+w>0:hz[i]-=miss*v/(v+w);hz[j]+=miss*w/(v+w)
    changed={};max_shift=0
    for k,(ids,_) in rowidx.items():
        ix=np.array(ids);shift=np.max(abs(hz[ix]-orig[ix]))
        if shift<.00051:continue
        # Reuse original measured seat intervals, independent of changes
        # in render sampling density.
        seat=[list(p) for lo,hi,old,seats in curves[k] for p in seats]
        changed[k]=[list(k),0.,1.,np.rint(1000*hz[ix]).astype(int).tolist(),seat]
        max_shift=max(max_shift,shift)
    for _,_,rows in profiles:rows[:]=[r for r in rows if tuple(r[0]) not in changed]
    bytile=defaultdict(list)
    for k,row in sorted(changed.items()):bytile[(math.floor(k[0]/256),math.floor(k[1]/256))].append(row)
    for (x,z),rows in bytile.items():profiles.append([f'approach:{x},{z}','tied-approach',rows])
    return dict(affected_rows=len(changed),seeds=len(seed),station_count=int((dist<150).sum()),
                max_shift_m=round(max_shift,3),max_projection_residual_m=round(peak,4),
                max_clearance_loss_m=round(max([0]+[g-(hz[j]-hz[i]) for i,j,g in pairs]),4))
