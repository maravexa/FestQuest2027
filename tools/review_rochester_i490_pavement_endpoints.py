#!/usr/bin/env python3
"""Measure exact end-collar conflicts to actual retained I-490 triangles."""
import argparse
import json
import math
from pathlib import Path

LIMIT = 1e-8


def mix(a, b, t):
    return [x+(y-x)*t for x,y in zip(a,b,strict=True)]


def _dot_xz(a, b):
    return a[0]*b[0]+a[2]*b[2]


def _delta(a,b):
    return [x-y for x,y in zip(a,b,strict=True)]


def mouth_intersection(face, origin, normal, axis):
    """Signed perpendicular-plane intersection as [lateral,y] rail points."""
    dots=[_dot_xz(_delta(v,origin),normal) for v in face]
    hits=[]
    for i in range(3):
        j=(i+1)%3
        d,e=dots[i],dots[j]
        if abs(d)<=LIMIT:
            hits.append(face[i])
        # Exact coplanar edges keep both ends via the vertex case.
        if d*e < -LIMIT*LIMIT:
            hits.append(mix(face[i],face[j],d/(d-e)))
    coords=[(_dot_xz(_delta(p,origin),axis),p[1]) for p in hits]
    if len(coords)<2:
        return None
    a,b=min(coords),max(coords)
    return (a,b) if b[0]-a[0]>.0001 else None


def native_faces(record):
    a,b=(record[f"frame_{at}_xyz"] for at in ("start","end"))
    for left,right in (("left","mid"),("mid","right")):
        yield [a[left],b[left],a[right]]
        yield [a[right],b[left],b[right]]


def intervals(segments):
    out=[]
    for lo,hi in sorted((a[0],b[0]) for a,b in segments):
        if out and lo <= out[-1][1]+.002:
            out[-1][1]=max(out[-1][1],hi)
        else:
            out.append([lo,hi])
    return out


def delta_spans(a, b):
    """Measure first interval union minus second interval union, in metres."""
    return sum(max(0.,hi-lo)-sum(max(0.,min(hi,bb)-max(lo,aa)) for aa,bb in b)
               for lo,hi in a)


def audit_end(report, i, records, arms):
    frame=report["xyz"][i]
    row=report["rows"][i]
    ax=_delta(frame[-1],frame[0])
    scale=math.hypot(ax[0],ax[2])
    axis=[ax[0]/scale,0.,ax[2]/scale]
    normal=[-axis[2],0.,axis[0]]
    center=frame[3]
    allowed={name:{r["row"] for r in arms[name]} for name in ("main","ramp")}
    active=[]
    hits=[]
    for owner,keys in allowed.items():
        owner_segments=[]
        for record in records:
            if record["source_row"] not in keys:
                continue
            for face in native_faces(record):
                pair=mouth_intersection(face,center,normal,axis)
                if pair:
                    owner_segments.append(pair)
                    active.append(pair)
        hits.append({"owner":owner,"intervals":intervals(owner_segments)})
    candidate=[]
    for k,band in enumerate(report["bands"]):
        a,b=(tuple(_dot_xz(_delta(frame[j],center),axis) for j in (k,k+1)))
        if band!="open-gap" and b-a>.0001:
            candidate.append(((a,frame[k][1]),(b,frame[k+1][1])))
    a,b=intervals(candidate),intervals(active)
    comparisons=[]
    for slot in (2,3,7):
        if row["bounds"][slot+1]-row["bounds"][slot]<.005:
            continue
        for u in (.1,.5,.9):
            target=mix(frame[slot],frame[slot+1],u)
            x=_dot_xz(_delta(target,center),axis)
            y=[lo[1]+(x-lo[0])*(hi[1]-lo[1])/(hi[0]-lo[0])
               for lo,hi in active if lo[0]-.0001<=x<=hi[0]+.0001]
            comparisons.append({"slot":slot,"offset_fraction":u,"capped_minus_native_m":sorted({round(target[1]-p,6) for p in y})})
    return {"station_m":row["s"],"candidate_pavement_intervals_m":a,
            "retained_pavement_intervals_m":b,"retained_owner_intervals":hits,
            "unmatched_new_width_m":round(delta_spans(a,b),5),
            "unmatched_retained_width_m":round(delta_spans(b,a),5),
            "through_and_aux_grade_probes":comparisons}


def main():
    p=argparse.ArgumentParser(description=__doc__)
    for name in ("review","shipped","fit","arms","output"):
        p.add_argument(name,type=Path)
    a=p.parse_args()
    source,native,preview,arms=(json.loads(f.read_text()) for f in (a.review,a.shipped,a.fit,a.arms))
    if source.get("default_authority") is not False:
        raise ValueError("expected candidate, not shipped road")
    result={"schema":"fq-i490-collar-review-1","default_authority":False}
    for key,census in (("shipped",native),("grade_candidate",preview)):
        result[key]=[audit_end(source,k,census["all_records"],arms) for k in (0,-1)]
    a.output.write_text(json.dumps(result,sort_keys=True,indent=2)+"\n")
    print(json.dumps({k:[{r:n[r] for r in ("station_m","unmatched_new_width_m","unmatched_retained_width_m")}
                        for n in result[k]] for k in ("shipped","grade_candidate")},sort_keys=True))


if __name__=="__main__":
    main()
