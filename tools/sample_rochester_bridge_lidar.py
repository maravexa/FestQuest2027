#!/usr/bin/env python3
"""Optional survey refresh: sample USGS 3DEP EPT class-17 returns on published BIN alignments.
Run with numpy and laspy[lazrs]. Results, not the raw point cloud, are vendored.
EPSG:26918 game axes (UTM east, minus north) -> EPT EPSG:3857; metres NAVD88.
"""
import argparse, collections, concurrent.futures, gzip, io, json, math, pathlib, time, urllib.request
import numpy as np
from bake_rochester_ordinary_alignment import DATA

SOURCE="https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/"
OUT=pathlib.Path(__file__).parent/"data/rochester-bridge-inventory-lidar.json.gz"

def bindings():
    return json.loads((DATA/"rochester_bridge_frame_records.gd").read_text().split("const ROWS := ")[1].replace(",\n}","\n}"))

def to_merc(x,z):
    # Inverse transverse Mercator series, NAD83 / UTM zone 18N.
    a=6378137.;e2=.00669438002290;k=.9996;ep=e2/(1-e2)
    u=(4781100-z)/k/(a*(1-e2/4-3*e2**2/64-5*e2**3/256))
    e=(1-math.sqrt(1-e2))/(1+math.sqrt(1-e2))
    f=u+(3*e/2-27*e**3/32)*math.sin(2*u)+(21*e**2/16-55*e**4/32)*math.sin(4*u)+(151*e**3/96)*math.sin(6*u)+(1097*e**4/512)*math.sin(8*u)
    c=math.cos(f);t=math.tan(f)**2;n=a/(1-e2*math.sin(f)**2)**.5
    h=ep*c*c;d=(287550+x-500000)/(n*k);r=n*(1-e2)/(1-e2*math.sin(f)**2)
    lat=f-(n*math.tan(f)/r)*(d*d/2-(5+3*t+10*h-4*h*h-9*ep)*d**4/24+(61+90*t+298*h+45*t*t-252*ep-3*h*h)*d**6/720)
    lon=math.radians(-75)+(d-(1+2*t+h)*d**3/6+(5-2*h+28*t-3*h*h+8*ep+24*t*t)*d**5/120)/c
    return (a*lon,a*math.asinh(math.tan(lat)))

def points():
    out={}
    for rows in bindings().values():
        for r in rows:
            for f0,f1,s0,s1,bin_ in r[8]:
                n=max(1,math.ceil(abs(s1-s0)/6))
                for u in np.linspace(0,1,n+1):
                    f=f0+(f1-f0)*u
                    out[bin_,round(s0+(s1-s0)*u,2)]=(round(r[0]+(r[2]-r[0])*f,3),round(r[1]+(r[3]-r[1])*f,3))
    return sorted(out.items())

def fetch(url):
    for attempt in range(4):
        try:
            with urllib.request.urlopen(SOURCE+url,timeout=24) as res:return res.read()
        except OSError:
            if attempt==3:raise
            time.sleep(.4*(attempt+1))

def main(sample_points=None, classification=None, output_path=None):
    import laspy
    import sys
    ground='--ground' in sys.argv
    dest=OUT.with_name('rochester-bridge-ground-lidar.json.gz') if ground else OUT
    kind=classification if classification is not None else (2 if ground else 17)
    if output_path is not None:dest=output_path
    all_pts=sample_points if sample_points is not None else points()
    if ground:
        # The lower roadway and the approach may be on the exposed ground
        # surface while class 17 identifies the upper deck at the same XY.
        # Sample real native centerlines, not arbitrary points on both banks.
        source=pathlib.Path(sys.argv[sys.argv.index('--ground')+1])
        inventory=collections.defaultdict(list)
        for rs in bindings().values():
            for r in rs:
                for f0,f1,s0,s1,ident in r[8]:
                    u0=(f0+f1)/2
                    inventory[ident].append((r[0]+(r[2]-r[0])*u0,r[1]+(r[3]-r[1])*u0))
        grid=collections.defaultdict(list)
        for ident,points_ in inventory.items():
            for x,z in points_:
                grid[math.floor(x/128),math.floor(z/128)].append((x,z))
        accepted=set()
        for r,*_ in json.loads(source.read_text()):
            x,z,xx,zz=r[:4];L=math.hypot(xx-x,zz-z);n=max(1,math.ceil(L/7))
            for u in np.linspace(0,1,n+1):
                px,pz=x+(xx-x)*u,z+(zz-z)*u;cx,cz=math.floor(px/128),math.floor(pz/128)
                if any((a-px)**2+(b-pz)**2<135**2 for i in range(cx-2,cx+3) for j in range(cz-2,cz+3) for a,b in grid[i,j]):
                    accepted.add((round(px,2),round(pz,2)))
        all_pts=[(('ground',i),v) for i,v in enumerate(sorted(accepted))]
    old={}
    if '--extend' in sys.argv and dest.exists():old=json.loads(gzip.decompress(dest.read_bytes()))
    done=set(old.get("queried_bin_ids",[]))
    # Earlier schemas didn't store failed queries by BIN. Re-run those IDs.
    if old and not done:done=set(old['observations'])
    pts=[p for p in all_pts if p[0][0] not in done]
    if not pts:return
    xy=np.array([to_merc(*p) for _,p in pts])
    root=json.loads(fetch('ept.json'))['bounds'];tree=json.loads(fetch('ept-hierarchy/0-0-0-0.json'))
    jobs={};radius=3.4 # web Mercator metres (~2.5 ground metres)
    def walk(l,x,y,z,indices):
        size=(root[3]-root[0])/2**l;lo=[root[i]+size*v for i,v in enumerate((x,y,z))]
        if lo[2]>290 or lo[2]+size<52:return
        mat=xy[indices];indices=indices[np.all((mat>=np.array(lo[:2])-radius)&(mat<=np.array(lo[:2])+size+radius),axis=1)]
        if not len(indices):return
        key=f'{l}-{x}-{y}-{z}'
        if tree.get(key)==-1:tree.update(json.loads(fetch('ept-hierarchy/'+key+'.json')))
        if key not in tree:return
        if tree[key]>0 and l>=6:jobs[key]=indices
        if l>=15:return
        for i in range(8):walk(l+1,2*x+(i&1),2*y+(i>>1&1),2*z+(i>>2&1),indices)
    walk(0,0,0,0,np.arange(len(pts)))
    print('EPT jobs',len(jobs),'stations',len(pts),flush=True)
    def sample(job):
        key,idx=job
        data=laspy.read(io.BytesIO(fetch('ept-data/'+key+'.laz')))
        c=np.asarray(data.classification)==kind
        x=np.asarray(data.x)[c];y=np.asarray(data.y)[c];z=np.asarray(data.z)[c];out=[]
        if len(z):
            for i in idx:
                near=(abs(x-xy[i,0])<=radius)&(abs(y-xy[i,1])<=radius)
                v=z[near][(x[near]-xy[i,0])**2+(y[near]-xy[i,1])**2<=radius**2]
                if v.size:out.append((i,v.tolist()))
        return out
    samples=collections.defaultdict(list)
    with concurrent.futures.ThreadPoolExecutor(10) as pool:
        for k,got in enumerate(pool.map(sample,jobs.items())):
            for i,vs in got:samples[i].extend(vs)
            if k%200==0:print(k,flush=True)
    out=collections.defaultdict(list)
    for i,((bin_,s),(x,z)) in enumerate(pts):
        a=sorted(samples[i])
        if len(a)>=5:
            p10,y,p90=np.percentile(a,[10,50,90])
            if p90-p10<=.65:out[bin_].append([s,x,z,len(a),round(float(y),3),round(float(p90-p10),3)])
    out.update({k:v for k,v in old.get('observations',{}).items() if k in done})
    doc={'queried_bin_ids':sorted({b for (b,_),_ in all_pts}),'source':SOURCE,'classification':kind,'radius_3857_m':radius,'stations_queried':len(all_pts),'bins_queried':len({b for (b,_),_ in all_pts}),'observations':out}
    dest.write_bytes(gzip.compress(json.dumps(doc,sort_keys=True,separators=(',',':')).encode(),mtime=0))
    print('accepted',len(out),'BINs',sum(map(len,out.values())),'observations',flush=True)

if __name__=='__main__':main()
