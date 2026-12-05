"""Bounded correction for a structure whose approaches/other decks prohibit a full survey fit.
All same-grade junctions, protected crossings, occupied collars and established right-of-way
remain hard constraints. Never pass off an interior-only improvement as a surveyed deck.
"""
import math
import numpy as np

def solve(geom,base,ports,floors,reserved,bin_,obs):
    # Use the actual exact edges from the bridge binding, expanded only inside their own
    # continuous lengths. Never include occupied portions of a previously baked fit.
    geom=sorted(geom)
    if any(abs(b-c)>.08 for (_,b,_,_),(c,_,_,_) in zip(geom,geom[1:])):return None
    lo0=geom[0][0];hi0=geom[-1][1]
    if hi0-lo0<8:return None
    s=np.linspace(lo0,hi0,max(9,math.ceil((hi0-lo0)/.8))+1);dx=s[1]-s[0]
    raw=np.zeros_like(s);gr=np.zeros_like(s);level=np.zeros_like(s);fixed=[(lo0,0),(hi0,0)]
    hard=[]
    for lo,hi,k,f in geom:
        r,keep,raw0,gnd=base[k]
        mask=(s>=lo-.08)&(s<=hi+.08)
        t=np.clip((s[mask]-lo)/(hi-lo),0,1);t=t if f else 1-t;unit=np.linspace(0,1,len(raw0))
        raw[mask]=np.interp(t,unit,raw0);gr[mask]=np.interp(t,unit,gnd);level[mask]=r[4]+(r[5]-r[4])*t
        if keep:fixed.append((lo,hi-lo))
        for a,b in reserved[k]:
            l=lo+(a if f else 1-b)*(hi-lo);h=lo+(b if f else 1-a)*(hi-lo);fixed.append((l,h-l))
        for j,ss in ((0,lo if f else hi),(1,hi if f else lo)):
            pp=(*r[2*j:2*j+2],r[4+j])
            if len(ports[pp])>2:fixed.append((ss,0))
            for lev,y in floors[pp[:2]]:
                if abs(lev-pp[2])>.5:hard.append((ss,lev-pp[2],y))
    # Affine body guidance from real returns, or locally detrended native
    # cross-section when none exist. Fair corrections over 8-24 m length;
    # retain true grade rather than blindly flattening the entire route.
    o=np.asarray(obs)
    if len(o)>=3 and np.ptp(o[:,0])>5:
        slope,bias=np.polyfit(o[:,0],o[:,4],1);res=abs(o[:,4]-(slope*o[:,0]+bias));ok=res<.65
        if ok.sum()>=3 and np.ptp(o[ok,0])>5:slope,bias=np.polyfit(o[ok,0],o[ok,4],1)
        source='bounded-class17'
    else:
        slope,bias=np.polyfit(s,raw,1);source='bounded-inferred'
    slope=np.clip(slope,-.09,.09);goal=slope*s+bias
    # Solve one weighted bending-energy problem, so an impossible survey
    # tie is relaxed locally rather than moving an entire ramp/gore or
    # creating abrupt rectangular "do-not-touch" patches.
    A=np.zeros((len(s),len(s)));b=np.zeros(len(s))
    w=.25;diag=np.arange(len(s))
    A[diag,diag]+=1+w;b+=raw+w*goal
    bend=(12/dx)**4
    for j,c in enumerate([1,-2,1]):
        ix=np.arange(len(s)-2)+j
        for l,q in enumerate([1,-2,1]):A[ix,ix+l-j]+=bend*c*q
    for v,span in fixed:
        ix=(s>=v-dx*1.5)&(s<=v+span+dx*1.5)
        A[diag[ix],diag[ix]]+=1e6;b[ix]+=1e6*raw[ix]
    sm=np.linalg.solve(A,b)
    # Smooth limiter taper spans frozen portions of the road. Bounds protect
    # real crossing clearances; when a whole road appears on the lower DEM
    # don't pierce the crossing in the name of a smoother upper deck.
    weight=np.ones_like(s)
    for v,span in fixed:
        dist=np.maximum(np.maximum(v-s,s-v-span),0)
        u=np.clip(dist/9.,0,1);weight=np.minimum(weight,u*u*(3-2*u))
    for ss,other,y in hard:
        baseline=np.interp(ss,s,raw)
        delta=np.interp(ss,s,sm-raw)
        if other<0:allowed=max(0,baseline-y-4.9)
        else:allowed=max(0,y-baseline-4.9)
        if (other<0 and delta<0 or other>0 and delta>0) and abs(delta)>allowed:
            u=np.clip(np.abs(s-ss)/16.,0,1);w0=allowed/abs(delta);weight=np.minimum(weight,w0+(1-w0)*u*u*(3-2*u))
    # Bound approach earthworks, not elevated deck clearance.
    residual=np.maximum(np.minimum(sm-raw,1.9),-1.9)
    residual=np.where(level<.15,np.clip(residual,np.minimum(0,gr-raw-.84),np.maximum(0,gr-raw+.8)),residual)*weight
    arm=max(1,round(4/dx))
    def risk(x):return (max(abs(x[arm:]-x[:-arm]))/(arm*dx),np.sum((x[2*arm:]+x[:-2*arm]-2*x[arm:-arm])**2))
    oldgrade,oldbend=risk(raw)
    for amp in [1.,.8,.6,.4,.2]:
        new=raw+residual*amp;ng,nb=risk(new)
        if max(abs(new-raw))<.035:continue
        if ng<=oldgrade+.0005 and nb<.985*oldbend:break
    else:return None
    out=[]
    for lo,hi,k,f in geom:
        # Publish only unowned subintervals; a previous binding has precedence.
        segs=[(0,1)]
        for a,b in reserved[k]:
            segs=[frag for l,h in segs for frag in [(l,min(h,a)),(max(l,b),h)] if frag[1]>frag[0]+.0001]
        for a,b in segs:
            aa=lo+(a if f else 1-b)*(hi-lo);bb=lo+(b if f else 1-a)*(hi-lo)
            v=np.linspace(aa,bb,max(1,math.ceil((bb-aa)/.8))+1)
            delta=np.interp(v,s,new-raw)
            if max(abs(delta))<.009:continue
            unit=np.linspace(0,1,len(base[k][2]));t=(v-lo)/(hi-lo);t=t if f else 1-t
            yy=np.interp(t,unit,base[k][2])+delta
            hh=np.rint(1000*yy).astype(int)
            out.append([list(k),round(a,7),round(b,7),(hh if f else hh[::-1]).tolist(),[]])
    if not out:return None
    return source,out,dict(status='bounded structural fairing',source=source,max_4m_before=round(oldgrade*100,2),max_4m_after=round(ng*100,2),bend_energy_drop_pc=round(100*(1-nb/oldbend),2))
