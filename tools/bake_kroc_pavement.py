#!/usr/bin/env python3
"""Bake KROC movement-area polygons from the FAA cycle 2612 airport diagram.

Requires pdftocairo and Shapely 2.1. Input is the published original PDF.
Coordinates are quantized to decimetres relative to the local runway anchor.
"""
import argparse
import gzip
import hashlib
import math
from pathlib import Path
import struct
import subprocess
import tempfile
from xml.etree import ElementTree
from shapely import box, constrained_delaunay_triangles, Polygon, union_all

PDF_SHA = "c09e99209fa88fd9516653ecb7ca72e7b3b3d1748dc65ee26f091d5b3239f13d"


def project(x, y):
    dx, dy = x * 1400 / 594 - 543, y * 1400 / 594 - 681
    return (3.74585*dx-0.11926*dy, 0.11887*dx+3.74691*dy)


def outlines(path):
    tokens = iter(path.split())
    ring = []
    for op in tokens:
        if op == "M" and ring:
            yield Polygon(ring)
            ring = []
        if op in ("M", "L"):
            ring.append(project(float(next(tokens)), float(next(tokens))))
        elif op == "C":
            a = ring[-1]
            b,c,d = [project(float(next(tokens)),float(next(tokens))) for _ in range(3)]
            steps = max(2, math.ceil((math.dist(a,b)+math.dist(b,c)+math.dist(c,d))/3))
            for i in range(1,steps+1):
                t=i/steps
                ring.append(tuple((1-t)**3*a[j]+3*t*(1-t)**2*b[j]+3*t*t*(1-t)*c[j]+t**3*d[j] for j in (0,1)))
        elif op != "Z":
            raise ValueError(op)
    if ring:
        yield Polygon(ring)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pdf",type=Path)
    parser.add_argument("output",type=Path)
    args=parser.parse_args()
    if hashlib.sha256(args.pdf.read_bytes()).hexdigest()!=PDF_SHA:
        parser.error("Expected FAA 00351AD, cycle 2612")
    with tempfile.TemporaryDirectory() as temp:
        svg=Path(temp)/"diagram.svg"
        subprocess.run(["pdftocairo","-svg",args.pdf,svg],check=True)
        paths=[p for p in ElementTree.parse(svg).getroot() if p.get("fill","").startswith("rgb(81.19")]
    if len(paths)!=5:
        raise ValueError("Expected five FAA paved-area paths")
    regions=[]
    for path in paths:
        rings=list(outlines(path.attrib["d"]))
        area=rings[0].buffer(0)
        for ring in rings[1:]:
            area=area.symmetric_difference(ring.buffer(0))
        regions.append(area)
    area=union_all(regions).simplify(0.35,preserve_topology=True)
    # Clip before triangulation to follow terrain across wide aprons while
    # retaining compound-path holes and the FAA curved pavement edges.
    output=bytearray(b"KRP1")
    left,top,right,bottom=area.bounds
    for x in range(math.floor(left/24)*24,math.ceil(right),24):
        for z in range(math.floor(top/24)*24,math.ceil(bottom),24):
            part=area.intersection(box(x,z,x+24,z+24))
            for tri in constrained_delaunay_triangles(part).geoms:
                coords=list(tri.exterior.coords)[:3]
                if tri.area < 0.02:
                    continue
                output.extend(struct.pack("<6h",*(round(v*10) for point in coords for v in point)))
    args.output.write_bytes(gzip.compress(output,mtime=0))
    print(f"{(len(output)-4)//12} triangles, {area.area:.0f} square metres of charted pavement")


if __name__=="__main__":
    main()
