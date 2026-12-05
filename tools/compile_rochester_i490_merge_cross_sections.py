#!/usr/bin/env python3
"""Build a non-default directional merge cross-section candidate before any tile cuts."""

import argparse
import bisect
import gzip
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

from compile_rochester_i490_ledger import canonical, sha
from render_rochester_i490_witness_strips import E0, N0, render, road_frame

SCHEMA = "fq-i490-merge-cross-sections-review-1"
STEP_M = .625


def sample_c1(knots, s, close_smoothly=False):
    # Shape-preserving Hermite interpolation. Same-sign secants share a
    # weighted harmonic slope. An extremum cannot overshoot a measured span,
    # and the shrinking painted gap becomes tangent to the through edge.
    i = max(0, min(bisect.bisect_right(knots, (s, math.inf))-1, len(knots)-2))
    a, va = knots[i]
    b, vb = knots[i+1]
    h = b-a
    f = min(1., max(0., (s-a)/h))

    def slope(j):
        if j == 0:
            return (knots[1][1]-knots[0][1])/(knots[1][0]-knots[0][0])
        if j == len(knots)-1:
            return 0. if close_smoothly else (knots[-1][1]-knots[-2][1])/(knots[-1][0]-knots[-2][0])
        xp, yp = knots[j-1]
        x, y = knots[j]
        xn, yn = knots[j+1]
        hp, hn = x-xp, xn-x
        dp, dn = (y-yp)/hp, (yn-y)/hn
        if dp*dn <= 0:
            return 0.
        p, n = 2*hn+hp, hn+2*hp
        return (p+n)/(p/dp+n/dn)

    return ((2*f**3-3*f**2+1)*va + (f**3-2*f**2+f)*h*slope(i)
            + (-2*f**3+3*f**2)*vb + (f**3-f**2)*h*slope(i+1))


def normalized_controls(knots, lo, hi):
    knots = sorted(map(tuple, knots))
    if (len(knots) < 3 or knots[0][0] != lo or knots[-1][0] != hi
            or any(not math.isfinite(s) or not math.isfinite(x) for s,x in knots)
            or any(b-a < 1 for (a,_),(b,_) in zip(knots,knots[1:]))):
        raise ValueError("invalid or insufficient station controls")
    return knots


def sections(case, registered_nominal, stations=()):
    count, width_m = registered_nominal
    lo, hi = case["window_relative_m"]
    lo_contact, hi_contact = case["paint_contact_bracket_relative_m"]
    touch = case["proposed_contact_relative_m"]
    side = case["side"]
    if (side not in ("left", "right") or not 1 <= count <= 8 or not 2.5 <= width_m <= 5
            or not -260 <= lo < lo_contact < touch < hi_contact < hi <= 260
            or hi_contact-lo_contact > 24):
        raise ValueError("invalid merge topology or witness extent")
    if abs(case["through_lane_width_m"]-width_m) > .001 or case["through_lane_count"] != count:
        raise ValueError("through width or count differs from registered inventory")
    ramp_m = case["candidate_entering_lane_width_m"]
    if not 2.5 <= ramp_m <= 5:
        raise ValueError("invalid entering width")
    anchor = normalized_controls(case["through_left_edge_controls"],lo,hi)
    gaps = normalized_controls(case["entering_lane_gap_controls"],lo,touch)
    if (not 0 < gaps[0][1] < 24 or gaps[-1][1] != 0
            or any(b >= a for (_,a),(_,b) in zip(gaps,gaps[1:]))):
        raise ValueError("entering strip must approach from one side to a unique contact")
    samples = {round(lo+i*STEP_M,7) for i in range(math.ceil((hi-lo)/STEP_M))}
    samples.update([hi, touch, *stations, *(s for s,_ in anchor), *(s for s,_ in gaps)])
    out = []
    for s in sorted(samples):
        if not lo <= s <= hi:
            raise ValueError("cross section requested outside reviewed window")
        left = sample_c1(anchor,s)
        lane_edges = [left + width_m*i for i in range(count+1)]
        gap = sample_c1(gaps,s,close_smoothly=True)
        if side == "right":
            ramp = (lane_edges[-1]+gap, lane_edges[-1]+gap+ramp_m)
        else:
            ramp = (lane_edges[0]-gap-ramp_m, lane_edges[0]-gap)
        out.append({"relative_station_m":s, "through_lane_edges_right_m": lane_edges,
                    "entering_lane_edges_right_m": list(ramp),
                    "connection_state": "parallel" if s < touch else "shared_apron",
                    "gap_between_painted_lanes_m":gap})
    return out


def audit_width_and_witnesses(case, rows, nominal):
    _, width = nominal
    for row in rows:
        edges = row["through_lane_edges_right_m"]
        if any(abs(b-a-width) > .005 for a,b in zip(edges,edges[1:])):
            raise ValueError("through lane squeezed")
        ramp = row["entering_lane_edges_right_m"]
        gap = ramp[0]-edges[-1] if case["side"]=="right" else edges[0]-ramp[1]
        if gap < -1e-8 or abs(gap-row["gap_between_painted_lanes_m"]) > 1e-8:
            raise ValueError("ramp overlaps continuing lanes or is on the wrong side")
    indexed = {row["relative_station_m"]:row for row in rows}
    for claim in case["held_out_paint_marks"]:
        s,key,edge,obs,tolerance=claim
        if not .75 <= tolerance <= 1.5 or key not in ("through","entering"):
            raise ValueError("invalid independent measurement")
        pred = indexed[s][key+"_lane_edges_right_m"][edge]
        if abs(pred-obs) > tolerance:
            raise ValueError("candidate does not match held-out paint")


def adjacent_inventory(intents, request):
    if intents["default_authority"] or intents["schema"] != "fq-i490-width-intent-review-1":
        raise ValueError("wrong width intent schema")
    candidates = intents["mainline_chains"][request["chain"]]["unverified_transitions"]
    exact = [t for t in candidates if t["directed_source_arc"]==request["arc"]
             and t["station_m"]==request["station_m"]]
    if len(exact)!=1:
        raise ValueError("native width changes no longer match witness anchors")
    left,right=exact[0]["left_section"],exact[0]["right_section"]
    if left[0]!=request["before"] or right[0]!=request["after"] or right[0]<=left[0]:
        raise ValueError("this candidate supports merge-in only, not a lane drop")
    return left[:2]


def bind_port(ledger, case, request):
    arc=ledger["arcs"][case["ramp_source_arc"]]
    downstream=ledger["arcs"][request["arc"]]
    if (ledger["chains"][arc["owner"]]["class"]!="branch"
            or request["arc"] not in arc["road_successors"]
            or arc["b"]!=downstream["a"]):
        raise ValueError("no identical grade-aware ramp-to-mainline port")
    return arc["b"]


def xz_frame_rows(ledger,request,rows):
    cols, _, flat, valid = road_frame(ledger,request)
    mid=flat.shape[0]//2
    center=flat[mid]
    right=(flat[mid+1]-center)/.3125
    for row in rows:
        s=request["station_m"]+row["relative_station_m"]
        j=bisect.bisect_right(cols,s)-1
        if not 0<=j<len(cols)-1 or not (valid[j] and valid[j+1]):
            raise ValueError("station outside directed chain")
        alpha=(s-cols[j])/(cols[j+1]-cols[j])
        axis=(1-alpha)*center[j]+alpha*center[j+1]
        unit=(1-alpha)*right[j]+alpha*right[j+1]
        unit/=np.linalg.norm(unit)
        for name in ("through","entering"):
            offsets=np.array(row[name+"_lane_edges_right_m"])
            points=axis+offsets[:,None]*unit
            row[name+"_lane_edges_xz_m"]=np.around((points-[E0,N0])*[1,-1],5).tolist()
    return rows


def verify_world_strips(rows):
    # Real XZ screen catches wrong longitudinal ordering or folds of a
    # mathematically valid lateral width. No elevations are inferred here.
    for key in ("through","entering"):
        samples=[r[key+"_lane_edges_xz_m"] for r in rows]
        for prev,nxt in zip(samples,samples[1:]):
            for i in range(len(prev)-1):
                a,b,c,d=prev[i],prev[i+1],nxt[i],nxt[i+1]
                def signed(p,q,r):
                    return (q[0]-p[0])*(r[1]-p[1])-(q[1]-p[1])*(r[0]-p[0])
                if signed(a,c,b)<=1e-8 or signed(b,c,d)<=1e-8:
                    raise ValueError("cross section folds in world plane")


def verify_photo_features(case, meta, img):
    pix=np.asarray(img)
    for s,_,_,offset,_ in case["held_out_paint_marks"]:
        col=round((case["anchor_station_m"]+s-meta["column_zero_station_m"])/meta["step_m"])
        row=round((offset-meta["row_zero_right_offset_m"])/meta["step_m"])
        if not (4<=row<img.height-4 and 2<=col<img.width-2):
            raise ValueError("measured point outside the photo")
        patch=pix[row-4:row+5,col-2:col+3]
        y=patch[:,:,:3].mean(axis=2)
        if not np.all(patch[:,:,3]==255) or y[3:6].max()-np.median(y[[0,1,7,8]])<10:
            raise ValueError("reviewed mark unsupported by image")


def draw_review(img, meta, case, rows, path):
    def pixel(s,o):
        return ((case["anchor_station_m"]+s-meta["column_zero_station_m"])/meta["step_m"],
                (o-meta["row_zero_right_offset_m"])/meta["step_m"])
    xmin,ymin=pixel(case["window_relative_m"][0]-5,-8)
    xmax,ymax=pixel(case["window_relative_m"][1]+5,18)
    box=tuple(map(round,(xmin,ymin,xmax,ymax)))
    photo=img.crop(box).resize(((box[2]-box[0])*4,(box[3]-box[1])*4))
    width,height=photo.size
    out=Image.new("RGB",(width,height*2+40),(20,24,28))
    out.paste(photo,(0,20),photo)
    out.paste(photo,(0,height+40),photo)
    draw=ImageDraw.Draw(out)
    draw.text((6,3),"Registered aerial image: source paint",fill="white")
    draw.text((6,height+23),"Through (cyan) / entering (amber) / held-out paint (white)",fill="white")
    def view(s,o):
        x,y=pixel(s,o)
        return 4*(x-box[0]),height+40+4*(y-box[1])
    for name,col in (("through","cyan"),("entering","orange")):
        key=name+"_lane_edges_right_m"
        for i in range(len(rows[0][key])):
            draw.line([view(row["relative_station_m"],row[key][i]) for row in rows],fill=col,width=2)
    for s,_,_,offset,_ in case["held_out_paint_marks"]:
        x,y=view(s,offset)
        draw.ellipse((x-3,y-3,x+3,y+3),outline="white",width=2)
    out.save(path)


def main():
    cli=argparse.ArgumentParser(description=__doc__)
    for key in ("ledger","intents","requests","imagery_cache","case","output"):
        cli.add_argument(key,type=Path)
    cli.add_argument("--overlay",type=Path,help="scratch comparison, not a game asset")
    args=cli.parse_args()
    ledger=json.loads(gzip.decompress(args.ledger.read_bytes()))
    intents=json.loads(gzip.decompress(args.intents.read_bytes()))
    requests=json.loads(args.requests.read_bytes())
    case=json.loads(args.case.read_bytes())
    if any(d["default_authority"] for d in (ledger,intents,requests,case)):
        raise ValueError("expected non-default evidence and case")
    if sha(canonical(ledger))!=intents["inputs"]["review_ledger_sha256"] or sha(canonical(intents))!=requests["width_intent_sha256"]:
        raise ValueError("review inputs have mismatched revisions")
    w=case["witness_id"]
    r=next(q for q in requests["witness_requests"] if q["witness_id"]==w)
    if r["station_m"]!=case["anchor_station_m"]:
        raise ValueError("stale measure station")
    image=args.imagery_cache/"orthos"/(w+".png")
    info=json.loads((args.imagery_cache/"ortho-metadata"/(w+".json")).read_bytes())
    if sha(image.read_bytes())!=case["image_sha256"] or sha(canonical(info))!=case["registration_sha256"]:
        raise ValueError("stale photograph or registration")
    with Image.open(image) as src:
        frame,meta=render(ledger,r,info,src)
    verify_photo_features(case,meta,frame)
    port=bind_port(ledger,case,r)
    nominal=adjacent_inventory(intents,r)
    observations=[s for s,*_ in case["held_out_paint_marks"]]
    rows=sections(case,nominal,observations)
    audit_width_and_witnesses(case,rows,nominal)
    xz_frame_rows(ledger,r,rows)
    verify_world_strips(rows)
    result={"schema":SCHEMA,"default_authority":False,"source_witness":w,
            "through_lane_width_m":nominal[1],"through_lane_count":nominal[0],
            "source_port":port,"ramp_source_arc":case["ramp_source_arc"],
            "mainline_source_arc":r["arc"],"station_sections":rows,
            "source_hashes":{"ledger":sha(canonical(ledger)),"case":sha(canonical(case))},
            "limits":["Horizontal paint/traffic-lane envelope only; no elevation, shoulder, collider or runtime route proof.",
                      "Not a certified lane-change permission or complete road inventory reconciliation."]}
    args.output.write_bytes(canonical(result))
    if args.overlay is not None:
        draw_review(frame,meta,case,rows,args.overlay)
    print(f"{len(rows)} continuous sections; fixed {nominal[0]} × {nominal[1]} m through lanes; review only")


if __name__=="__main__":
    main()
