#!/usr/bin/env python3
"""Compile a review-only pavement ribbon from stable lane slots before tiling.

A taper can close an outer slot, but cannot squeeze two continuing lanes. Paint
is allowed to leave an active lane boundary without inventing a routing edge.
Physical bands replace independent overlapping road and ramp strips.
"""
import argparse
import gzip
import json
import math
from pathlib import Path

from compile_rochester_i490_ledger import canonical, sha
from compile_rochester_i490_merge_cross_sections import sample_c1, xz_frame_rows
from review_rochester_i490_merge_deck import section_sample
from rochester_i490_aux_curve import at as aux_at, fit as fit_aux

SCHEMA = "fq-i490-tiled-pavement-review-1"
WIDTH = 3.6576
TILE = 256
EPS = 1e-8


def compile_sections(case, reference, witnesses, aux_evidence=None, report_out=None):
    if case["witness_id"]!=reference["witness_id"] or case["witness_id"]!=witnesses["witness_id"]:
        raise ValueError("mixed station references")
    if case["through_lane_width_m"]!=WIDTH or case["side"]!="right":
        raise ValueError("wrong source lane inventory")
    c=reference["controls"]
    lo,hi=reference["relative_m"]
    touch=case["proposed_contact_relative_m"]
    left_on=reference["left_dash_m"]
    right_end=reference["right_dot_end_m"]
    if not witnesses["left_boundary"]["first_visible_new_dash_leading_edge_relative_m"][0]<=left_on<=witnesses["left_boundary"]["first_visible_new_dash_leading_edge_relative_m"][1]:
        raise ValueError("left paint is not in registered onset bracket")
    if not witnesses["right_boundary"]["joins_right_edge_band_relative_m"][0]<=right_end<=witnesses["right_boundary"]["joins_right_edge_band_relative_m"][1]:
        raise ValueError("right paint is not in registered termination bracket")
    def at(key,s):
        return sample_c1([tuple(x) for x in c[key]],s)
    aux_fit=None
    if aux_evidence is not None:
        if aux_evidence.get("default_authority") is not False or aux_evidence.get("witness_id")!=case["witness_id"]:
            raise ValueError("unexpected auxiliary stripe registration")
        aux_fit=fit_aux(aux_evidence,lo,at("ramp_gap",lo),lambda s:at("through_left",s)+3*WIDTH)
        if report_out is not None:
            report_out.update(aux_fit)
    stations={lo,hi,touch,left_on,right_end}
    if aux_fit is not None:
        stations.add(aux_fit["tangent_m"])
    stations.update(round(lo+i*.625,6) for i in range(math.ceil((hi-lo)/.625)))
    stations.update(r[0] for r in witnesses["holdout_2020"]["observations"])
    for series in c.values():
        stations.update(s for s,_ in series if lo<=s<=hi)
    rows=[]
    for s in sorted(stations):
        datum=at("through_left",s)
        through=[datum+i*WIDTH for i in range(3)]
        outer_l=at("left_paved",s)
        add_width=WIDTH*at("left_fraction",s)
        new_l=datum-add_width
        if outer_l>new_l-.35:
            raise ValueError("left asphalt does not contain the assigned lane and shoulder")
        at_r=through[-1]+(aux_at(aux_fit,s) if aux_fit is not None else at("ramp_gap",s))
        aux_w=WIDTH*at("aux_fraction",s)
        outer_r=at("right_paved",s)
        if outer_r<at_r+aux_w+.30:
            raise ValueError("right asphalt does not contain the assigned lane and shoulder")
        # Slot boundaries, not extrapolated road-polyline widths:
        # shoulder, added lane, two continuing lanes, nontravel wedge, aux, shoulder.
        reset=at("main_shoulder_before_gore",s)
        main_right=min(at_r,through[-1]+reset)
        ramp_left=max(main_right,at_r-at("ramp_inner_shoulder",s))
        solid=bool(s>=reference["pavement_weld_m"])
        if solid:
            # The chevron apron is deliberately non-travel; it is one band,
            # not a second copy of the main or ramp pavement.
            main_right=ramp_left=at_r
        bounds=[outer_l,new_l,through[0],through[1],through[2],main_right,
                ramp_left,at_r,at_r+aux_w,outer_r]
        if any(b<a-EPS for a,b in zip(bounds,bounds[1:])):
            raise ValueError("inverted lateral order")
        dot=at("right_dot",s)
        rows.append({"s":s,"bounds":bounds,"apron_closed":solid,"left_dash":datum if s>=left_on else None,
                     "right_dot":dot if touch<=s<=right_end else None})
    indexed={r["s"]:r for r in rows}
    err=[]
    for s,feature,x,tol in witnesses["holdout_2020"]["observations"]:
        r=indexed[s]
        y=r["left_dash"] if feature.startswith("left_") else r["right_dot"]
        if y is None or abs(x-y)>tol:
            raise ValueError(f"held-out paint {feature} at {s} rejects model")
        err.append(abs(x-y))
    return rows,max(err)


BANDS = ("left-shoulder","left-added","through-0","through-1","main-apron",
         "open-gap","ramp-inner-shoulder","right-aux","right-shoulder")


def sections_xyz(ledger, request, rows, native, bindings):
    bands={k:{r["row"] for r in bindings[k]} for k in ("main","ramp")}
    main,ramp=([n for n in native["all_records"] if n["source_row"] in bands[k]]
               for k in ("main","ramp"))
    xz=[{"relative_station_m":r["s"],"through_lane_edges_right_m":r["bounds"],
         "entering_lane_edges_right_m":[]} for r in rows]
    xz_frame_rows(ledger,request,xz)
    out=[]
    for p,r in zip(xz,rows,strict=True):
        pts=p["through_lane_edges_xz_m"]
        frame=[]
        for i, (x,z) in enumerate(pts):
            # Do not reuse one XY-matched height across decks; the two
            # sources are bound by exact port/tier. Once the apron touches,
            # both surfaces explicitly use this one shared edge.
            source=main if i<=5 or (i<=7 and abs(r["bounds"][i]-r["bounds"][5])<EPS) else ramp
            y,_=section_sample((x,z),source)
            if i>=8:
                if r["s"]>=-55:
                    y_main,_=section_sample((x,z),main)
                    mix=1. if r["s"]>=0 else max(0.,min(1.,(r["s"]+55)/55))
                    mix=mix*mix*(3-2*mix)
                    y+=(y_main-y)*mix
            frame.append([x,y,z])
        out.append(frame)
    return out


def area2(tri):
    a,b,c=tri
    return (b[0]-a[0])*(c[2]-a[2])-(b[2]-a[2])*(c[0]-a[0])


def subdivide(poly, axis, boundary, lower):
    if not poly:
        return []
    inside=lambda p: p[axis]>=boundary if lower else p[axis]<=boundary
    out=[]
    a=poly[-1]
    for b in poly:
        if inside(a)!=inside(b):
            u=(boundary-a[axis])/(b[axis]-a[axis])
            p=[v+(w-v)*u for v,w in zip(a,b)]
            p[axis]=boundary
            out.append(p)
        if inside(b):
            out.append(b)
        a=b
    return out


def tile_faces(tri, tile=TILE):
    if area2(tri)<=EPS:
        raise ValueError("source triangle folded or empty")
    for i in range(math.floor(min(p[0] for p in tri)/tile),math.floor(max(p[0] for p in tri)/tile)+1):
        x0=i*tile
        for j in range(math.floor(min(p[2] for p in tri)/tile),math.floor(max(p[2] for p in tri)/tile)+1):
            z0=j*tile
            p=tri
            for axis,cut,direction in ((0,x0,True),(0,x0+tile,False),(2,z0,True),(2,z0+tile,False)):
                p=subdivide(p,axis,cut,direction)
            for a,b in zip(p[1:],p[2:]):
                fragment=[p[0],a,b]
                signed=area2(fragment)
                if signed < -EPS:
                    raise ValueError("tile subdivision flipped triangle")
                if signed>EPS:
                    yield (i,j),fragment


def bake(rows,xyz):
    out={}
    source_area=tile_area=0.
    unsplit=0
    cross=0
    for k in range(len(xyz)-1):
        a,b=xyz[k:k+2]
        for i,band in enumerate(BANDS):
            if band=="open-gap":
                continue
            width=max(rows[k]["bounds"][i+1]-rows[k]["bounds"][i],
                      rows[k+1]["bounds"][i+1]-rows[k+1]["bounds"][i])
            if width<=EPS:
                continue
            for tri in ([a[i],b[i],a[i+1]],[a[i+1],b[i],b[i+1]]):
                area=area2(tri)
                if area < -EPS:
                    raise ValueError(f"{band} folds at {rows[k]['s']}")
                if area<=EPS:
                    continue
                fragments=list(tile_faces(tri))
                keys={key for key,_ in fragments}
                cross+=len(keys)>1
                for (x,z),f in fragments:
                    out.setdefault(f"{x},{z}",[]).append([band,k,f])
                    tile_area+=area2(f)*.5
                source_area+=area*.5
                unsplit+=1
    if abs(source_area-tile_area)>1e-5:
        raise ValueError("tile clipping loses or duplicates pavement area")
    return out,{"unsplit_triangles":unsplit,"tile_triangles":sum(map(len,out.values())),
                "triangles_crossing_tiles":cross,"paved_m2":round(source_area,5),
                "area_difference_m2":round(abs(source_area-tile_area),9)}


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    for k in ("merge","reference","witnesses","ledger","requests","native","bindings","output"):
        cli.add_argument(k,type=Path)
    cli.add_argument("--aux-witness",type=Path)
    args=cli.parse_args()
    data=[json.loads(gzip.decompress(p.read_bytes()) if p.suffix==".gz" else p.read_bytes())
          for p in (args.merge,args.reference,args.witnesses,args.ledger,args.requests,args.native,args.bindings)]
    merge,ref,witnesses,ledger,requests,native,bindings=data
    if any(q.get("default_authority") is not False for q in data[:5]):
        raise ValueError("release input forbidden; this compiler is review only")
    req=next(q for q in requests["witness_requests"] if q["witness_id"]==merge["witness_id"])
    if req["station_m"]!=merge["anchor_station_m"] or ref["signed_station_reference_m"]!=req["station_m"]:
        raise ValueError("stale station reference")
    curve={}
    aux=json.loads(args.aux_witness.read_text()) if args.aux_witness else None
    rows,error=compile_sections(merge,ref,witnesses,aux,curve)
    xyz=sections_xyz(ledger,req,rows,native,bindings)
    tiles,audit=bake(rows,xyz)
    audit.update(stations=len(rows),holdout_max_offset_m=round(error,6),tiles=len(tiles))
    out={"schema":SCHEMA,"default_authority":False,"audit":audit,
         "source_hashes":{k:sha(canonical(q)) for k,q in zip(
            ("merge","trial","witness","ledger","requests","native","bindings"),data)},
         "bands":BANDS,"rows":rows,"xyz":xyz,"tiles":tiles,
         "limits":["Observed paint is not legal lane connectivity. No runtime data published.",
                   "Outside legacy paved extents, crossfall uses the exact assigned carriageway edge.",
                   "No supports or new terrain seating; do not ship with existing terrain pack."]}
    if aux is not None:
        out["aux_curve_review"]={**curve,"witness_sha256":sha(canonical(aux))}
    args.output.write_bytes(canonical(out))
    print(json.dumps(audit,sort_keys=True))


if __name__=="__main__":
    main()
