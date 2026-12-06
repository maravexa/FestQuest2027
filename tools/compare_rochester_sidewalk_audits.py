#!/usr/bin/env python3
"""Summarize changes to exact sidewalk joins; preserve cases needing review."""
import argparse
from collections import Counter
import json
from pathlib import Path


def key(row):
    return tuple(sorted((row["id"],row["peer"]))),round(row["x"],2),round(row["z"],2)


def classify(rows):
    out=Counter()
    for row in rows:
        categories=set()
        s0,s1=row["facing"]
        for side,first,second,delta,*_ in row["sides"]:
            if delta is not None:
                categories.add("emitted_width_disagreement")
                continue
            for i,found in enumerate((first,second)):
                if found:
                    continue
                local_side = -side if i==1 and s0==s1 else side
                c=row["clearance"][i].get(str(local_side),[0,0])
                if sum(c)>0 and (row["native_lengths"][i]-sum(c)<.30 or c[0 if row["facing"][i] else 1]>0):
                    categories.add("protected_opening_needs_junction_layout")
                elif row["rejected"][i]:
                    categories.add("offset_shape_rejected")
                else:
                    categories.add("other_missing")
        for name in categories:
            out[name]+=1
    return dict(sorted(out.items()))


def main():
    p=argparse.ArgumentParser(description=__doc__)
    for k in ("before","after","output"):
        p.add_argument(k,type=Path)
    args=p.parse_args()
    before,after=(json.loads(s.read_bytes()) for s in (args.before,args.after))
    for k in ("tiles","eligible_rows","base_native_walk_pairs","cross_tile_pairs"):
        if before[k]!=after[k]:
            raise ValueError("citywide audit coverage changed: "+k)
    old={key(x):x for x in before["mismatched"]}
    new={key(x):x for x in after["mismatched"]}
    resolved=sorted(set(old)-set(new))
    regressions=sorted(set(new)-set(old))
    worse=sorted(k for k in set(new)&set(old) if new[k]["sides_missing"]>old[k]["sides_missing"])
    report={"input_coverage":{k:after[k] for k in ("tiles","eligible_rows","base_native_walk_pairs","cross_tile_pairs")},
            "before":{"flagged":len(old),"rejected_slices":before["rejected_offset_slices"],
                      "classification":classify(old.values())},
            "after":{"flagged":len(new),"rejected_slices":after["rejected_offset_slices"],
                     "classification":classify(new.values())},
            "resolved":[old[k] for k in resolved],"new":[new[k] for k in regressions],
            "worsened":[new[k] for k in worse]}
    args.output.write_text(json.dumps(report,indent=2)+"\n")
    print(json.dumps({**{k:report[k] for k in ("input_coverage","before","after")},
                      **{k:len(report[k]) for k in ("resolved","new","worsened")}},sort_keys=True))


if __name__=="__main__":
    main()
