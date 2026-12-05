"""Fit interacting raised and lower roads together. Shared XY+tier ports are a
single unknown; vertically separated ports never share an unknown. Absolute
class-17 deck controls and class-2 exposed approach/underpass controls are
separate. The solution touches only a short collar of physically selected
structures, with frozen exterior and old surveyed rows. Matrix-free CPU solve.
"""
from collections import defaultdict
from pathlib import Path
import gzip,json,math
import numpy as np

def apply(base,bins,obs,report,profiles,groundfile,soft,anchors):
    ret=[]
    if not Path(groundfile).exists():return ret
    groundobs=json.load(gzip.open(groundfile))['observations']['ground'];spatial=defaultdict(list)
    for _,x,z,n,h,p in groundobs:spatial[math.floor(x/8),math.floor(z/8)].append((x,z,h))
    def ground(x,z):
        bx,bz=math.floor(x/8),math.floor(z/8);vals=[]
        for i in range(bx-1,bx+2):
            for j in range(bz-1,bz+2):
                for a,b,h in spatial[i,j]:
                    d=(x-a)**2+(z-b)**2
                    if d<25:vals.append((d,h))
        if not vals:return None
        d,v=min(vals);return v
    active={bid for bid,_,_ in profiles}
    # Include cases where only part of a historic path is protected, but
    # leave those defended exact rows completely unchanged.
    wanted={b for b,r in report.items() if r.get('status')!='already aligned' and r.get('status')!='missing native edge'
            and (r.get('status')!='fitted' or r.get('max_after',0)>10)}
    tracks=defaultdict(list);cells=defaultdict(list); by_id={}
    prior=defaultdict(list)
    for bid,kind,rows in profiles:
        for k,lo,hi,yy,seat in rows:prior[tuple(k)].append((lo,hi,np.array(yy)*.001))
    def prev(k,t,raw):
        out=raw.copy()
        for a,b,h in prior[k]:
            m=(t>=a-1e-8)&(t<=b+1e-8);out[m]=np.interp(t[m],np.linspace(a,b,len(h)),h)
        return out
    verified_ports=set()
    for b,initial in bins.items():
        points=obs.get(b,[]);measured=len(points)>=3 and np.ptp(np.array(points)[:,0])>5
        if not measured:
            if not len(points):continue
            # A single positively classified deck return establishes the
            # height, NOT the longitudinal gradient. Use a level prior, marked
            # separately in provenance, instead of pulling the gap to the DEM.
            g=0.;h=float(np.median(np.array(points)[:,4]))
        else:
            o=np.array(points);g,h=np.polyfit(o[:,0],o[:,4],1);mask=abs(o[:,4]-(g*o[:,0]+h))<.6
            if mask.sum()<3 or np.ptp(o[mask,0])<5:continue
            g,h=np.polyfit(o[mask,0],o[mask,4],1)
            if abs(g)>.095:continue
            by_id[b]=[g,h]
        for k,(s0,s1,lo,hi) in initial.items():
            if k not in base:continue
            tracks[k].append((b,s0,s1,lo,hi,g,h))
            if b not in wanted:continue
            r=base[k][0]
            # A historical ordinary-road *inferred* smoothing patch can lie
            # within metres of a measured abutment and lock a false drop.
            # Yield only its immediately joined edges, not entire routes or
            # any separately surveyed alignment.
            for j,st in enumerate((s0,s1)):
                if lo-5<=st<=hi+5:
                    verified_ports.add((*r[j*2:j*2+2],r[4+j]))
            for st in np.linspace(lo,hi,max(1,math.ceil((hi-lo)/14))+1):
                t=(st-s0)/(s1-s0);x=r[0]+(r[2]-r[0])*t;z=r[1]+(r[3]-r[1])*t
                cells[math.floor(x/128),math.floor(z/128)].append((x,z))
    def near(p):
        x,z=p;i,j=math.floor(x/128),math.floor(z/128);v=145**2
        for ii in range(i-2,i+3):
            for jj in range(j-2,j+3):
                for a,b in cells[ii,jj]:v=min(v,(a-x)**2+(b-z)**2)
        return math.sqrt(v)
    ports=defaultdict(list);nodes={};edge_ix={};p0=[];pr=[];usew=[];useh=[];fixed=[];locks=set();xygroup=defaultdict(set);rawgrade=[]
    curve_terms=[]
    def add(point,h,dist,new):
        if new in nodes:return nodes[new]
        ix=len(pr);nodes[new]=ix;p0.append(point);pr.append(h);usew.append(.15);useh.append(.15*h);fixed.append(dist>128);return ix
    def anchor(i,v,w):
        usew[i]+=w;useh[i]+=w*v
    # Assemble 3 m road sections. Mark unselected attached arms as hard ties,
    # including branches outside the exported neighborhood and authored rows.
    for k,(r,protected,src,gr) in base.items():
        a=np.array(r[:2]);d=np.array(r[2:4])-a;L=math.hypot(*d)
        if L<.05:continue
        j0=(*r[:2],r[4]);j1=(*r[2:4],r[5]);ports[j0].append(k);ports[j1].append(k)
        if (protected and not (k in soft and (j0 in verified_ports or j1 in verified_ports))) or not cells:continue
        if near((a+d*.5))>=140 and near(a)>=140 and near(a+d)>=140 and not tracks[k]:continue
        n=max(1,math.ceil(L/3))
        t=np.linspace(0,1,n+1);xx=a[0]+d[0]*t;zz=a[1]+d[1]*t
        ds=np.array([near((x,z)) for x,z in zip(xx,zz)])
        if min(ds)>127:continue
        heights=prev(k,t,np.interp(t,np.linspace(0,1,len(src)),src));eids=[]
        for j,(u,x,z,h,dist) in enumerate(zip(t,xx,zz,heights,ds)):
            key=j0 if j==0 else j1 if j==n else (k,j)
            i=add((x,z),anchors.get(key,h),dist,key);eids.append(i);fz=r[4]+(r[5]-r[4])*u
            if j in (0,n):xygroup[(round(x,2),round(z,2))].add((round(fz,3),i))
            if dist>=128:continue
            w=min(1.,max(0,(128-dist)/32.))
            controls=[]
            for bid,s0,s1,lo,hi,g,c in tracks[k]:
                st=s0+(s1-s0)*u
                if lo-.12<=st<=hi+.12:controls.append(st*g+c)
            if controls:
                anchor(i,np.median(controls),360*w)
            else:
                gh=ground(x,z)
                # A topology tier is not height. Do not drag another upper
                # ramp into a class-2 return from the different deck below.
                if gh is not None and (abs(fz)<.12 or abs(gh-h)<1.5):
                    if abs(gh-h)<8:anchor(i,gh,9*w)
                else:anchor(i,h,1.5*w)
            if ds[j]>=95:
                anchor(i,h,1+12*(1-w))
        edge_ix[k]=eids
        for aa,b,c in zip(eids,eids[1:],eids[2:]):
            curve_terms.append((aa,b,c,1.,-2.,1.,max(.6,(13.0/max(1.6,L/n))**4)))
    # No steps at ordinary source splits, and no free end pitched off bank.
    for pt,keys in ports.items():
        if pt not in nodes:continue
        i=nodes[pt]
        if any(k not in edge_ix for k in keys):fixed[i]=True
        adj=[]
        for k in keys:
            if k not in edge_ix:continue
            edge=edge_ix[k];idx=edge[1] if edge[0]==i else edge[-2];v=np.array(p0[idx])-p0[i];ln=np.linalg.norm(v)
            if ln>.12:adj.append((idx,v/ln,ln))
        for j,(ia,va,la) in enumerate(adj):
            for ib,vb,lb in adj[j+1:]:
                if np.dot(va,vb)>-.73:continue
                ln=(la+lb)/2
                curve_terms.append((ia,i,ib,ln/la,-ln*(1/la+1/lb),ln/lb,max(.6,(13/max(ln,1.6))**4)))
    if not curve_terms:return ret
    pr=np.array(pr);fixed=np.array(fixed);usew=np.array(usew);useh=np.array(useh)
    # Work with deltas in metres and eliminate hard-fixed unknowns. Numpy
    # bincount implements A-transpose times a vector without scipy at runtime.
    ij=np.array([t[:3] for t in curve_terms],dtype=int).T;c=np.array([t[3:6] for t in curve_terms]).T;sw=np.array([t[-1] for t in curve_terms])
    nr=len(pr);face=np.array([np.bincount(ij[k],sw*c[k]**2,minlength=nr) for k in range(3)]).sum(0)
    def bend(y):
        g=sw*(c*y[ij]).sum(axis=0)
        return sum(np.bincount(ij[k],c[k]*g,minlength=nr) for k in range(3))
    pairs=[];pairs_l=[]
    for key,legs in xygroup.items():
        for tier,i in legs:
            for lt,j in legs:
                if tier>=lt+.5:
                    # Never degrade an already low underpass; otherwise retain
                    # at least 4.8m deck-to-deck, not an official clearance.
                    pairs.append((i,j));pairs_l.append(min(4.8,max(0,pr[i]-pr[j])))
    final=None
    for run in range(5):
        rhs=useh-usew*pr-bend(pr);rhs[fixed]=0
        def apply(v):
            v=v.copy();v[fixed]=0
            out=usew*v+bend(v);out[fixed]=0;return out
        diag=usew+face;x=np.zeros(nr);res=rhs.copy();z=res/diag;d=z.copy();rz=np.dot(res,z)
        for _ in range(2800):
            ad=apply(d); den=np.dot(d,ad)
            if den<=0:break
            alpha=rz/den;x+=alpha*d;res-=alpha*ad
            zz=res/diag;t=np.dot(res,zz)
            if t<1e-7:break
            d=zz+(t/rz)*d;rz=t
        final=pr+x
        violations=0
        for (i,j),d in zip(pairs,pairs_l):
            loss=d-(final[i]-final[j])
            if loss<.06:continue
            # Which surface is better constrained determines which moves.
            fi=0 if fixed[i] else 1/usew[i];fj=0 if fixed[j] else 1/usew[j]
            if fi+fj<1e-12:continue
            w=3000.
            for k,sgn,f in [(i,1,fi),(j,-1,fj)]:
                if f:
                    tgt=final[k]+sgn*loss*f/(fi+fj);usew[k]+=w;useh[k]+=w*tgt
            violations+=1
        if not violations:break
    # Keep only rows whose actual model changes. Do not replace an older
    # rich survey or the ordinary-road geotechnical fixtures. Preserve
    # non-deck approach support only when class-2 pavement confirms it.
    oldrows=defaultdict(list);newrows=[];changed=set()
    for k,ii in edge_ix.items():
        if max(abs(final[ii]-pr[ii]))<.012:continue
        r=base[k][0];t=np.linspace(0,1,len(ii));dt=1/(len(ii)-1);seat=[]
        for j,i in enumerate(ii):
            x,z=p0[i];gh=ground(x,z)
            if gh is None or abs(gh-final[i])>.60: continue
            if any(lo-.2<=s0+(s1-s0)*t[j]<=hi+.2 for _,s0,s1,lo,hi,*_ in tracks[k]):continue
            if r[4]+(r[5]-r[4])*t[j]>.15:continue
            lo=max(0,t[j]-dt/2);hi=min(1,t[j]+dt/2)
            if seat and abs(seat[-1][1]-lo)<.00001:seat[-1][1]=hi
            else:seat.append([lo,hi])
        # Even if one end meets an earlier authored fit, equal-tier
        # hard-boundary stations are held to that exact prior evaluator.
        hh=np.rint(final[ii]*1000).astype(int).tolist()
        newrows.append([list(k),0.,1.,hh,seat]);changed.add(k)
    if not newrows:return ret
    for bid,kind,ee in profiles:
        ee[:]=[e for e in ee if tuple(e[0]) not in changed]
    # One physical patch per source row; validate against its observed
    # neighbors without disabling the whole metropolitan area on mod maps.
    by_tile=defaultdict(list)
    for e in newrows:
        key=e[0];by_tile[(math.floor(key[0]/256),math.floor(key[1]/256))].append(e)
    for idx,ee in sorted(by_tile.items()):profiles.append([f'network:{idx[0]},{idx[1]}','coupled-network',ee])
    for b in wanted:
        if not any(k in changed for k in bins[b]):continue
        report[b]['prior_status']=report[b]['status'];report[b]['status']='coupled road/deck survey'
        report[b]['source']='class17-deck+class2-approach' if b in by_id else 'single-class17-elevation/inferred longitudinal gradient' if b in obs else 'nearby survey only'
    return dict(solved_vertices=nr,changed_edges=len(newrows),constraint_pairs=len(pairs),retained_joint_ties=int(fixed.sum()),max_crossing_gap_loss=round(max((max(0,d-(final[i]-final[j])) for (i,j),d in zip(pairs,pairs_l)),default=0),3))
