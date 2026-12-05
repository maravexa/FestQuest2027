#!/usr/bin/env python3
"""Bake public NYS Streets/USGS data north of the frozen Rochester base pack."""
from concurrent.futures import ThreadPoolExecutor
from collections import defaultdict
from pathlib import Path
from io import BytesIO
import base64, gzip, hashlib, json, math, struct
from urllib.parse import urlparse
from zipfile import ZipFile

from PIL import Image
from build_rochester_slice import api, geometry_query, request, ROADS, ELEVATION, FIELDS, E0, N0, DX, DZ, STEP, WIDTH, TILE

NORTH = 13312
WATER_LAYER = "https://hydro.nationalmap.gov/arcgis/rest/services/NHDPlus_HR/MapServer"
CENSUS_LAKE = "https://www2.census.gov/geo/tiger/TIGER2025/AREAWATER/tl_2025_36055_areawater.zip"
HEIGHT = (NORTH-DZ)//STEP+1
# Bounds in world X/Z (east/south). North is tile-aligned; source raster
# shares the old pack edge exactly rather than rebuilding/hash-invalidating it.
RECT = (-DX, -NORTH, DX, -DZ)
BBOX = (E0-DX, N0+DZ, E0+DX, N0+NORTH)

def clip(poly, rect):
    for axis, edge, sign in [(0,rect[0],1),(0,rect[2],-1),(1,rect[1],1),(1,rect[3],-1)]:
        out = []
        for a,b in zip(poly[-1:] + poly[:-1],poly):
            da,db = (a[axis]-edge)*sign,(b[axis]-edge)*sign
            if (da>=0) != (db>=0):
                t=da/(da-db)
                out.append([a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t])
            if db>=0: out.append(b)
        poly=out
        if not poly: break
    return poly

def fetch_water(i, where):
    # Full shoreline geometry is requested in the common UTM grid and clipped
    # to the game's data bounds. Never turn a lake's reporting bbox into a coast.
    zsouth = -8705
    box=(BBOX[0],N0-zsouth,BBOX[2],BBOX[3])
    features = geometry_query(f"{WATER_LAYER}/{i}",box,where,"gnis_name,permanent_identifier")
    out=[]
    for f in features:
        name = f["attributes"]["gnis_name"] or "Genesee River"
        for ring in f.get("geometry",{}).get("rings",[]):
            pts=clip([[x-E0,N0-y] for x,y,*_ in ring[:-1]],(-DX,-NORTH,DX,zsouth))
            rounded=[]
            for x,z in pts:
                p=[round(x,2),round(z,2)]
                if not rounded or rounded[-1]!=p: rounded.append(p)
            if len(rounded)>2 and rounded[0]==rounded[-1]: rounded.pop()
            if len(rounded)<3: continue
            # Esri outer rings are clockwise in easting/northing; world Z flip
            # makes these positive. Fail on holes instead of silently filling land.
            area2=sum(a[0]*b[1]-a[1]*b[0] for a,b in zip(rounded,rounded[1:]+rounded[:1]))
            if abs(area2)<2: continue
            if area2<0: raise ValueError(f"Hole in clipped {name}; bake with hole-aware triangulation")
            out.append([name,rounded])
    return out

def project(lon,lat):
    # NAD83 / UTM zone 18N, GRS80 ellipsoid; game X/Z has south positive.
    a=6378137.0; es=0.00669438002290; k=0.9996
    p=math.radians(lat)
    t=math.tan(p)**2; ep=es/(1-es); c=ep*math.cos(p)**2
    A=math.cos(p)*math.radians(lon+75)
    n=a/math.sqrt(1-es*math.sin(p)**2)
    m=a*((1-es/4-3*es**2/64-5*es**3/256)*p
        -(3*es/8+3*es**2/32+45*es**3/1024)*math.sin(2*p)
        +(15*es**2/256+45*es**3/1024)*math.sin(4*p)
        -35*es**3/3072*math.sin(6*p))
    x=500000+k*n*(A+(1-t+c)*A**3/6+(5-18*t+t*t+72*c-58*ep)*A**5/120)
    y=k*(m+n*math.tan(p)*(A*A/2+(5-t+9*c+4*c*c)*A**4/24
        +(61-58*t+t*t+600*c-330*ep)*A**6/720))
    return [x-E0,N0-y]

def census_lake():
    # DBF names select exactly one public record. Read only polygon records;
    # use the documented variable-length Shapefile format (no GIS runtime dependency).
    with ZipFile(BytesIO(request(CENSUS_LAKE))) as z:
        db=z.read("tl_2025_36055_areawater.dbf")
        shp=z.read("tl_2025_36055_areawater.shp")
    count,head,record=struct.unpack_from("<IHH",db,4)
    selected=[idx for idx in range(count) if db[head+idx*record+31:head+idx*record+131].strip()==b"Lk Ontario"]
    if len(selected)!=1:
        raise ValueError("Expected exactly one Monroe County Lake Ontario record")
    off=100
    for idx in range(selected[0]+1):
        _,words=struct.unpack_from(">ii",shp,off)
        cursor=off+8
        off=cursor+words*2
    kind,=struct.unpack_from("<i",shp,cursor)
    if kind!=5: raise ValueError(f"Expected an XY polygon, not {kind}")
    parts,points=struct.unpack_from("<ii",shp,cursor+36)
    starts=struct.unpack_from(f"<{parts}i",shp,cursor+44)+(points,)
    at=cursor+44+4*parts
    xy=[project(*struct.unpack_from("<dd",shp,at+16*i)) for i in range(points)]
    out=[]
    for first,last in zip(starts,starts[1:]):
        clipped=clip(xy[first:last-1],RECT)
        ring=[]
        for x,z in clipped:
            p=[round(x,2),round(z,2)]
            if not ring or ring[-1]!=p: ring.append(p)
        if len(ring)>2 and ring[0]==ring[-1]:ring.pop()
        if len(ring)<3:continue
        area2=sum(a[0]*b[1]-a[1]*b[0] for a,b in zip(ring,ring[1:]+ring[:1]))
        if abs(area2)<2: continue
        if area2<0: raise ValueError("Clipped lakeshore contains holes; handle before baking")
        out.append(["Lake Ontario",ring])
    return out

def heightmap(base):
    half=STEP/2
    bbox=tuple(x + (-half if i<2 else half) for i,x in enumerate(BBOX))
    info=api(ELEVATION+"/exportImage",bbox=",".join(map(str,bbox)),bboxSR=26918,
             imageSR=26918,size=f"{WIDTH},{HEIGHT}",format="tiff",pixelType="F32",
             interpolation="RSP_BilinearInterpolation",adjustAspectRatio="false")
    ext=info["extent"]; href=urlparse(info["href"])
    assert ext["spatialReference"]["wkid"]==26918
    assert max(abs(ext[k]-v) for k,v in zip(("xmin","ymin","xmax","ymax"),bbox))<.02
    assert href.scheme=="https" and href.hostname=="elevation.nationalmap.gov"
    im=Image.open(BytesIO(request(info["href"])))
    assert im.size==(WIDTH,HEIGHT) and im.mode=="F"
    values=list(im.get_flattened_data() if hasattr(im,"get_flattened_data") else im.getdata())
    assert all(math.isfinite(v) and -20<v<500 for v in values)
    new=[round(v*10) for v in values]
    old=struct.unpack_from(f"<{WIDTH}h",base64.b64decode(base["heights"]))
    for col in range(WIDTH):
        change=old[col]-new[(HEIGHT-1)*WIDTH+col]
        for row in range(9):
            new[(HEIGHT-1-row)*WIDTH+col]+=round(change*(1-row/8))
    assert tuple(new[-WIDTH:])==old
    return base64.b64encode(struct.pack(f"<{len(new)}h",*new)).decode()

def cut_water(heights, water):
    # 3DEP is bare earth; at the coast the DEM and vector shoreline are
    # separate surveys/resolutions. Put only confirmed wet grid samples under
    # the render water surface. Leave all dry samples, its metered shore ramp,
    # source road profiles and the frozen old-world seam intact.
    dm=list(struct.unpack(f"<{WIDTH*HEIGHT}h",base64.b64decode(heights)))
    for _,ring in water:
        low=max(0,math.ceil((min(z for x,z in ring)+NORTH)/STEP))
        high=min(HEIGHT-2,math.floor((max(z for x,z in ring)+NORTH)/STEP))
        edges=list(zip(ring,ring[1:]+ring[:1]))
        for row in range(low,high+1):
            z=-NORTH+row*STEP
            crossings=sorted(a[0]+(z-a[1])*(b[0]-a[0])/(b[1]-a[1])
                             for a,b in edges if (a[1]>z)!=(b[1]>z))
            if len(crossings)%2: raise ValueError("Uneven hydrographic crossings")
            for lft,rgt in zip(crossings[::2],crossings[1::2]):
                for col in range(max(0,math.ceil((lft+DX)/STEP)),
                                 min(WIDTH-1,math.floor((rgt+DX)/STEP))+1):
                    idx=row*WIDTH+col
                    dm[idx]=min(dm[idx],738) # 73.8 m; visual lake mesh at 75.18 m
    return base64.b64encode(struct.pack(f"<{len(dm)}h",*dm)).decode()


def get_roads(base):
    base_rows=base["roads"]
    old_crossings=defaultdict(list)
    old_ids=set()
    for rows in base_rows.values():
        for r in rows:
            old_ids.add(str(r[9]))
            for i in (0,2):
                if r[i+1]==-DZ: old_crossings[str(r[9])].append((r[i],r[4+i//2]))
    boxes=[]
    # Include all local streets in the river-to-lake corridor and numbered
    # network farther east/west; keep response sizes below service limits.
    for e in range(BBOX[0],BBOX[2],3000):
        for n in range(BBOX[1],BBOX[3],3000):
            where="1=1" if E0-4400 <= e+1500 <= E0+4800 else "SHIELD IN ('I','US','S','NY') OR FCC LIKE 'A6%'"
            boxes.append(((e,n,min(e+3000,BBOX[2]),min(n+3000,BBOX[3])),where))
    # Fill gaps on the previously coarse City-to-Lake approach. Existing
    # source IDs south of the seam are never replaced or duplicated.
    for n in range(N0+1536,BBOX[1],1250):
        boxes.append(((E0-2000,n,E0+3200,min(n+1250,BBOX[1])),"1=1"))
    with ThreadPoolExecutor(4) as ex:
        parts=list(ex.map(lambda task:geometry_query(ROADS,*task,FIELDS),boxes))
    unique={str(f["attributes"]["NYSStreetID"]):f for p in parts for f in p if f.get("geometry")}
    out=defaultdict(list)
    for key,f in sorted(unique.items()):
        a=f["attributes"]
        shield,hwy,fcc=[a.get(i) or "" for i in ("SHIELD","HighwayNumber","FCC")]
        # NYS class A78 is a planned road with no known construction start,
        # even if Status=Active. A separate verified built source may
        # supply it later; do not emit pavement from the plan centerline.
        if fcc == "A78":
            continue
        ft,tt=a.get("FromZlev") or 0,a.get("ToZlev") or 0
        width=5.1 if shield=="I" else 3.5 if fcc.startswith("A6") else 4.2
        name=f"{shield}-{hwy}" if shield and hwy else a.get("CompleteStreetName") or "Ramp"
        for path in f["geometry"]["paths"]:
            sizes=[math.dist(u,v) for u,v in zip(path,path[1:])]
            total=sum(sizes); c=0
            if total<.05: continue
            for A,B,length in zip(path,path[1:],sizes):
                if length<.05: continue
                z0,z1=ft+(tt-ft)*c/total,ft+(tt-ft)*(c+length)/total
                c+=length
                x0,y0,x1,y1=A[0]-E0,N0-A[1],B[0]-E0,N0-B[1]
                # Do not duplicate a road drawn atop a shared tile/world boundary.
                if min(y0,y1)>=-1536 or max(y0,y1)<=-NORTH: continue
                vals={0.0,1.0}
                for p,q in [(x0,x1),(y0,y1)]:
                    if abs(q-p)<1e-6: continue
                    vals.update((k*TILE-p)/(q-p) for k in range(math.floor(min(p,q)/TILE)+1,math.ceil(max(p,q)/TILE)))
                vals=sorted(vals)
                for t,u in zip(vals,vals[1:]):
                    m=(t+u)/2; x=x0+(x1-x0)*m; y=y0+(y1-y0)*m
                    if not(-DX<=x<DX and -NORTH<=y<-1536): continue
                    if y>=-DZ and (key in old_ids or not -2000<=x<=3200): continue
                    xy=[]
                    for s in [t,u]:
                        xx,yy,zz=round(x0+(x1-x0)*s,2),round(y0+(y1-y0)*s,2),round(z0+(z1-z0)*s,2)
                        if yy==-DZ and old_crossings[key]:
                            candidate=min(old_crossings[key],key=lambda val:abs(val[0]-xx))
                            if abs(candidate[0]-xx)<1: xx,zz=candidate
                        xy.append((xx,yy,zz))
                    if xy[0][:2]==xy[1][:2]: continue
                    out[f"{math.floor(x/TILE)},{math.floor(y/TILE)}"].append([*xy[0][:2],*xy[1][:2],xy[0][2],xy[1][2],width,name,a.get("OneWay") or "",key])
    return dict(out)

def main(base_path,out):
    packed=base_path.read_bytes(); base=json.loads(gzip.decompress(packed))
    with ThreadPoolExecutor(4) as ex:
        h=ex.submit(heightmap,base); r=ex.submit(get_roads,base)
        lake=ex.submit(census_lake)
        river=ex.submit(fetch_water,8,"permanent_identifier = '120006542'")
        water=lake.result()+river.result()
        roads=r.result()
        source_heights=h.result()
        payload=dict(format=1,epsg=26918,base_sha256=hashlib.sha256(packed).hexdigest(),north=NORTH,
                     heights=cut_water(source_heights,water),road_heights=source_heights,roads=roads,water=water,sources=[ROADS,ELEVATION,WATER_LAYER,CENSUS_LAKE])
    assert any(n=="Lake Ontario" for n,_ in water) and any(n=="Genesee River" for n,_ in water)
    assert len(roads)>100
    out.write_bytes(gzip.compress(json.dumps(payload,sort_keys=True,separators=(",",":")).encode(),mtime=0))
    print(out, len(roads), sum(map(len,roads.values())), [(n,len(p)) for n,p in water])
if __name__=="__main__":
    import sys
    main(Path(sys.argv[1]),Path(sys.argv[2]))

