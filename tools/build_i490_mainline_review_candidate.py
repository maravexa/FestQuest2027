#!/usr/bin/env python3
"""Build/verify an isolated WB I-490 reviewer payload. Never writes a live map."""
from __future__ import annotations

import argparse
from collections import Counter
import gzip
import hashlib
import json
import math
from pathlib import Path

from fit_road_horizontal_chain import Settings, fit_chain, lerp, mul, sub, write_output
from probe_rochester_i490_horizontal_chain import (BASE_PACK, MAINLINE, ROOT, chain_input,
                                                  ordered_chain, regularized_knots, survey_anchors)

SCHEMA = "rochester-i490-mainline-review-v1"
AUDIT_SCHEMA = "rochester-i490-effective-audit-v1"
START, STOP = ((3410.22, 1119.33), 0.), ((986.25, 788.80), 0.)
FIT = Settings(max_source_error_m=1.25, min_radius_m=180.)
DRIFT_M = .55
SEAM_M = .025
EPSG = 26918
ORIGIN = (287550., 4781100.)
AUDIT_SOURCES = (
    "ff27/data/rochester/rochester_motorway_fork_sites.gd",
    "ff27/data/rochester/rochester_i490_clinton_fork.gd",
    "ff27/data/rochester/rochester_i490_corridor_forks.gd",
)


def read_json(p: Path) -> dict:
    blob = p.read_bytes()
    return json.loads(gzip.decompress(blob) if blob[:2] == b"\x1f\x8b" else blob)


def sha(blob: bytes) -> str:
    return hashlib.sha256(blob).hexdigest()


def canonical(v) -> bytes:
    return json.dumps(v, sort_keys=True, separators=(",", ":"), allow_nan=False).encode()


def source(pack_blob: bytes):
    indexed = json.loads(gzip.decompress(pack_blob))["roads"]
    raw = [r for rows in indexed.values() for r in rows]
    route = ordered_chain(raw, MAINLINE, START, STOP)
    if len(route) != 54:
        raise ValueError("inventoried Exit 19→16 route no longer has 54 native rows")
    # Godot audit need only consume the immutable native columns.
    return raw, [r[:10] for r in route]


def xy(p):
    return p[0], p[2]


def eligibility(entry: dict) -> str:
    if entry["fork"]:
        return "protected-fork:"+entry["fork"]
    if any(p["tier"] != 0. or p["tiers"] != [0.] for p in entry["ports"]):
        return "grade-ambiguous-or-deck"
    if any(p["cut"] or p["degree"] > 2 or p["kind"] in ("junction","ambiguous")
           for p in entry["ports"]):
        return "protected-junction-mouth"
    sections = entry["sections"]
    if len(sections) < 2:
        return "missing-physical-section"
    # XY transverse widths only; never infer width from a 3-D canted crown.
    for side in ("left", "right"):
        widths = [math.dist(xy(p[side]), xy(p["mid"])) for p in sections]
        if max(widths)-min(widths) > .55:
            return "nonuniform-pavement-width"
    return ""


def continuous_ranges(reasons: list[str]):
    pos = 0
    while pos < len(reasons):
        if reasons[pos]:
            pos += 1
            continue
        end = pos+1
        while end < len(reasons) and not reasons[end]:
            end += 1
        yield pos,end
        pos = end


def effective_entries(audit: dict, rows) -> list[dict]:
    if audit.get("schema") != AUDIT_SCHEMA:
        raise ValueError("unexpected effective geometry audit")
    records = audit["rows"]
    index = {tuple(r["binding"]): r for r in records}
    if len(index) != len(rows) or len(records) != len(rows):
        raise ValueError("missing or duplicate effective row")
    ordered = []
    for r in rows:
        e = index.get(tuple(r.binding))
        if not e:
            raise ValueError("source binding absent from effective geometry")
        if len(e["ports"]) != 2:
            raise ValueError("expected exactly two effective ports for each row")
        for i, port in enumerate(e["ports"]):
            # Vector2 in the game uses float32; check positions to 1 mm.
            expected = (r.a,r.za) if i == 0 else (r.b,r.zb)
            if math.dist(expected[0],port["point"]) > .001 or expected[1] != port["tier"]:
                raise ValueError("runtime port disagrees with source binding")
        ordered.append(e)
    return ordered


def section_at(sections: list[dict], source_row, t: float) -> dict:
    # Derive physical station brackets in native direction using existing
    # source chord. The actual production geometry is only a comparison.
    a,b = source_row.a,source_row.b
    d = sub(b,a)
    projected = lambda q: sum(x*y for x,y in zip(sub(xy(q["mid"]),a),d))/math.dist(a,b)**2
    seen = [(projected(s),s) for s in sections]
    if any(z[0] < u[0]-1e-5 for u,z in zip(seen,seen[1:])):
        raise ValueError("baseline cross-sections not monotone")
    for (lo,u),(hi,z) in zip(seen,seen[1:]):
        if t <= hi:
            ratio = 0. if hi <= lo else max(0.,min(1.,(t-lo)/(hi-lo)))
            return {side:lerp(xy(u[side]),xy(z[side]),ratio) for side in ("left","mid","right")}
    return {side:xy(seen[-1][1][side]) for side in ("left","mid","right")}


def candidate_frames(result: dict, rows, records: list[dict]) -> list:
    out = []
    for entry,row,rec in zip(result["rows"],rows,records):
        sign = -1. if row.reversed else 1.
        frames = []
        for _,t,x,z,tx,tz in entry["samples"]:
            old = section_at(rec["sections"],row,t)
            transverse = (-tz*sign,tx*sign)
            new = dict(mid=(x,z))
            for key,k in (("left",1.),("right",-1.)):
                width = math.dist(old[key],old["mid"])
                new[key] = (x+k*transverse[0]*width,z+k*transverse[1]*width)
            frames.append({"before":old,"candidate":new})
        out.append(frames)
    return out


def trial(part: tuple[int,int], rows, records: list[dict], anchors: set[int]):
    i,j = part
    if j-i < 2:
        raise ValueError("one-row island cannot improve a curve chain")
    rs = rows[i:j]
    original = [rs[0].ends[0][0]]+[r.ends[1][0] for r in rs]
    left_native = 1 if rs[0].reversed else 0
    right_native = 0 if rs[-1].reversed else 1
    start = mul(tuple(records[i]["ports"][left_native]["native_tangent"]), -1. if rs[0].reversed else 1.)
    end = mul(tuple(records[j-1]["ports"][right_native]["native_tangent"]), -1. if rs[-1].reversed else 1.)
    pinned = {0,j-i}|{k-i for k in anchors if i <= k <= j}
    reason = ""
    for lam in (2500.,6000.,10000.,15000.,20000.,22000.,24000.,30000.,50000.,180000.,800000.):
        controls=regularized_knots(original,pinned,lam)
        shifts = [math.dist(a,b) for a,b in zip(original,controls)]
        if max(shifts)>DRIFT_M:
            reason = "degree-two drift cap"
            continue
        try:
            result = fit_chain(f"i490-wb19-16-{i:02}-{j:02}",rs,start,end,FIT,
                               _experiment_adjusted=controls)
        except ValueError as exc:
            reason = str(exc)
            continue
        frames = candidate_frames(result,rs,records[i:j])
        left, right = frames[0][0], frames[-1][-1]
        exterior = [
            (left,records[i-1], rows[i-1].reversed, False) if i else None,
            (right,records[j],rows[j].reversed,True) if j < len(rows) else None]
        seam = max(math.dist(side["before"][k],side["candidate"][k])
                   for side in (left,right) for k in ("left","mid","right"))
        for item in exterior:
            if not item:
                continue
            side,other,reverse,start_next = item
            # Compare ends in native frame; opposite native orientation swaps sides.
            outward = other["sections"][0 if start_next != reverse else -1]
            row_here = rs[-1] if start_next else rs[0]
            for key in ("left","mid","right"):
                comp = ({"left":"right","right":"left"}.get(key,key)
                        if reverse != row_here.reversed else key)
                seam = max(seam,math.dist(side["candidate"][key],xy(outward[comp])))
        if seam > SEAM_M:
            reason = f"new/exterior physical edge mismatch {seam:.3f} m"
            continue
        if max(shifts)<.01:
            reason = "no meaningful degree-two control adjustment"
            continue
        result["original_row_range"]=[i,j]
        result["control_policy"]=[
            {"source_port":[*orig,rs[max(0,k-1)].ends[bool(k)][1]],
             "fitted_xz":fit,"delta_xz":sub(fit,orig),"delta_m":delta,
             "locked":k in pinned,
             "incident_native_rows":[rs[n].binding for n in (k-1,k) if 0 <= n < len(rs)],
             "authorization":"same-grade reciprocal through pair" if k not in pinned else "fixed protected/partition port"}
            for k,(orig,fit,delta) in enumerate(zip(original,controls,shifts))
        ]
        result["audit"]["regularization_m4"] = lam
        result["audit"]["exterior_edge_gap_max_m"] = seam
        result["audit"]["baseline_edge_shift_max_m"] = max(
            math.dist(f["before"][k],f["candidate"][k])
            for row_frames in frames for f in row_frames for k in ("left","right"))
        return result,frames
    raise ValueError(reason or "could not certify partition")


def compile_review(pack_blob: bytes, audit: dict):
    all_rows,native = source(pack_blob)
    _,rows = chain_input("wb19-16",native)
    entries = effective_entries(audit,rows)
    fixed = survey_anchors(all_rows,rows)
    for i,(r,entry) in enumerate(zip(rows,entries)):
        before,after = list(reversed(entry["ports"])) if r.reversed else entry["ports"]
        for k,p in ((i,before),(i+1,after)):
            if k in (0,len(rows)):
                fixed.add(k)
                continue
            expected = {tuple(rows[k-1].binding),tuple(rows[k].binding)}
            if (p["degree"] != 2 or p["kind"] != "through" or p["tiers"] != [0.]
                    or p["cut"] or {tuple(e) for e in p["incident"]} != expected):
                fixed.add(k)

    reasons = [eligibility(entry) for entry in entries]
    chains, frames = [], []
    # Start/end hard pins on every validated safe island. An unsafe baseline
    # region is not "filled in" by moving adjacent branch ports.
    for i,j in continuous_ranges(reasons.copy()):
        try:
            payload,proof = trial((i,j),rows,entries,fixed)
        except ValueError as e:
            for k in range(i,j):
                reasons[k]="partition-deferred:"+str(e)
        else:
            chains.append(payload)
            frames.extend(proof)
    coverage=[{"binding":r.binding,"reason":reason or "candidate","original_row":i}
              for i,(r,reason) in enumerate(zip(rows,reasons))]
    return dict(schema=SCHEMA, axes="projected_xz_m", runtime_eligible=False,
                source_pack_sha256=sha(pack_blob), effective_audit_sha256=sha(canonical(audit)),
                gates={"position_drift_m":DRIFT_M,"seam_m":SEAM_M,**FIT.__dict__},
                chains=chains,coverage=coverage,
                road_compare={"fork_source_sha256":{p:sha((ROOT/p).read_bytes()) for p in AUDIT_SOURCES},
                              "existing_cross_sections":sum(len(r["sections"]) for r in entries)}),frames


def render_ortho(image: Path, metadata: Path, output: Path | None, audit: dict,
                 candidate: dict, frames: list) -> dict:
    from PIL import Image, ImageDraw
    meta = read_json(metadata)
    extent = meta["extent"]
    if extent["spatialReference"]["wkid"]!=EPSG:
        raise ValueError("ortho must already be registered EPSG:26918")
    img=Image.open(image).convert("RGB")
    if list(img.size)!=[meta["width"],meta["height"]]:
        raise ValueError("ortho dimensions do not match registered export")
    xmin,ymin,xmax,ymax=[extent[n] for n in ("xmin","ymin","xmax","ymax")]
    if not (xmax>xmin and ymax>ymin):
        raise ValueError("bad registered extent")
    width,height=img.size
    pix_x,pix_z=(xmax-xmin)/width,(ymax-ymin)/height
    if max(pix_x,pix_z)>.80:
        raise ValueError("imagery resolution insufficient for corridor coverage")
    def uv(p):
        return ((p[0]+ORIGIN[0]-xmin)/pix_x,(p[1]+ymax-ORIGIN[1])/pix_z)
    # Colors intentionally distinct over asphalt and grass. Do not draw a
    # candidate where it was not emitted, and do not turn pixel coverage into
    # a claim that an obscured surface is verified.
    draw=ImageDraw.Draw(img)
    for row in audit["rows"]:
        if not row["fork"] or len(row["sections"])<2:
            continue
        for side in ("left","right"):
            draw.line([uv(xy(s[side])) for s in row["sections"]],fill="#fb9151",width=2)
    for row in frames:
        for side in ("left","right"):
            draw.line([uv(s["before"][side]) for s in row],fill="#f7e37b",width=3)
            draw.line([uv(s["candidate"][side]) for s in row],fill="#61ffff",width=1)
    for chain in candidate["chains"]:
        if any(not (0<=a<width and 0<=b<height)
               for q in chain["control_policy"] for a,b in [uv(q["fitted_xz"])]):
            raise ValueError("registered aerial does not cover candidate controls")
        for row in chain["rows"]:
            draw.line([uv(s[2:4]) for s in row["samples"]],fill="#49ffff",width=2)
    draw.rectangle((8,8,562,54),fill="#132430")
    draw.text((18,14),"WB 19–16 | orange: protected forks; yellow: existing edges",fill="#fff2bc")
    draw.text((18,32),"cyan: review geometry | NYS spring 2023 ortho | north up",fill="#6affff")
    if output:
        with output.open("xb") as stream:
            img.save(stream,"PNG")
    return dict(image_sha256=sha(image.read_bytes()),metadata_sha256=sha(metadata.read_bytes()),
                pixel_x_m=pix_x,pixel_z_m=pix_z,extent=extent,
                interpretation="Registered overlay for human comparison, not an automatically inferred shoulder survey.")


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pack",type=Path,default=BASE_PACK)
    parser.add_argument("--prepare",type=Path,help="write only immutable route inputs for headless audit")
    parser.add_argument("--effective-audit",type=Path)
    parser.add_argument("--output",type=Path)
    parser.add_argument("--verify",type=Path,help="rebuild and compare candidate, without modifying it")
    parser.add_argument("--ortho",type=Path)
    parser.add_argument("--ortho-metadata",type=Path)
    parser.add_argument("--overlay",type=Path)
    args=parser.parse_args()
    blob=args.pack.read_bytes()
    if args.prepare:
        with args.prepare.open("xb") as stream:
            stream.write(canonical(source(blob)[1]))
        return
    if not args.effective_audit or (not args.output and not args.verify):
        parser.error("supply effective audit and --output / --verify")
    audit=read_json(args.effective_audit)
    candidate,frames=compile_review(blob,audit)
    if args.ortho or args.ortho_metadata or args.overlay:
        if not (args.ortho and args.ortho_metadata):
            parser.error("provide both the registered ortho and its metadata; overlay output is optional")
        candidate["registered_comparison"]=render_ortho(args.ortho,args.ortho_metadata,args.overlay,audit,candidate,frames)
    if args.output:
        write_output(args.output,candidate)
    if args.verify and canonical(read_json(args.verify))!=canonical(candidate):
        raise SystemExit("candidate does not reproduce from source and coverage audit")
    print(json.dumps(dict(
        accepted=[dict(id=c["id"],row_range=c["original_row_range"],metres=c["total_m"],**c["audit"])
                  for c in candidate["chains"]],
        coverage=Counter(r["reason"] for r in candidate["coverage"])),indent=2))
    if not candidate["chains"]:
        raise SystemExit("no supported safe spans; exclusion report written without eligible chains")


if __name__=="__main__":
    main()
