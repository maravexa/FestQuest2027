#!/usr/bin/env python3
"""Split the normalized CC0 Spectral GT RS into hinged, frameless doors.

Pass the closed, pre-door normalized project GLB as the input; this deliberately
does not use the original creator's scale/axis, or add meshes at game startup.
Only the side aperture of the painted shell and specified side trim take part.
Materials, normals, interior, wheels, and the original closed outline stay put.
"""
import argparse
import json
import math
import struct
from pathlib import Path


def glb_read(path):
    with path.open("rb") as handle:
        magic, version, _ = struct.unpack("<4sII", handle.read(12))
        assert magic == b"glTF" and version == 2
        n, kind = struct.unpack("<I4s", handle.read(8))
        assert kind == b"JSON"
        model = json.loads(handle.read(n))
        n, kind = struct.unpack("<I4s", handle.read(8))
        assert kind == b"BIN\0"
        return model, handle.read(n)


def glb_write(path, model, binary):
    model["buffers"] = [{"byteLength": len(binary)}]
    metadata = json.dumps(model, separators=(",", ":"), ensure_ascii=False).encode()
    metadata += b" " * (-len(metadata) % 4)
    binary += b"\0" * (-len(binary) % 4)
    path.write_bytes(struct.pack("<4sII", b"glTF", 2, 28 + len(metadata) + len(binary))
                     + struct.pack("<I4s", len(metadata), b"JSON") + metadata
                     + struct.pack("<I4s", len(binary), b"BIN\0") + binary)


def values(model, binary, index):
    acc = model["accessors"][index]
    view = model["bufferViews"][acc["bufferView"]]
    fmt = {"SCALAR": {5123: "H", 5125: "I"}, "VEC3": {5126: "fff"}}[acc["type"]][acc["componentType"]]
    offset = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    size = struct.calcsize("<" + fmt)
    stride = view.get("byteStride", size)
    return [struct.unpack_from("<" + fmt, binary, offset + i * stride) for i in range(acc["count"])]


def triangle_data(model, binary, primitive):
    assert set(primitive["attributes"]) == {"POSITION", "NORMAL"}
    xyz = values(model, binary, primitive["attributes"]["POSITION"])
    normals = values(model, binary, primitive["attributes"]["NORMAL"])
    points = [p + n for p, n in zip(xyz, normals)]
    idx = [i[0] for i in values(model, binary, primitive["indices"])]
    return [[points[i] for i in idx[k:k + 3]] for k in range(0, len(idx), 3)]


def normal_unit(p):
    size = math.sqrt(sum(q * q for q in p[3:]))
    return p[:3] + tuple(q / max(size, 1e-12) for q in p[3:])


def split_polygon(poly, plane):
    left, right = [], []
    previous, pd = poly[-1], plane(poly[-1])
    for point in poly:
        d = plane(point)
        if (pd < 0) != (d < 0):
            t = pd / (pd - d)
            seam = normal_unit(tuple(a + (b - a) * t for a, b in zip(previous, point)))
            left.append(seam)
            right.append(seam)
        (left if d < 0 else right).append(point)
        previous, pd = point, d
    return left, right


def crop(poly, side, body):
    # +Y up; -Z forward; X negative on the driver side. Uncut roof frame and
    # glass keep the repaired cockpit sightline. The cut follows the sill and
    # the upper belt with a narrow matching closed seam and no extra shell.
    planes = (
        lambda p: side * p[0] - (0.44 if body else 0.534),
        lambda p: p[1] - 0.14,
        lambda p: 0.665 - p[1],
        lambda p: p[2] + 0.525,
        lambda p: 0.556 - p[2],
        lambda p: p[2] + 0.54 - max(0.0, 0.30 - p[1]) * 0.33,
    )
    # Fast-path intact geometry; the clipped pieces are a conservative partition.
    if any(all(plane(vertex) < 0 for vertex in poly) for plane in planes):
        return [poly], []
    outside = []
    for plane in planes:
        discard, poly = split_polygon(poly, plane)
        if len(discard) >= 3:
            outside.append(discard)
        if len(poly) < 3:
            return outside, []
    return outside, [poly]


def triangle_fans(polys):
    for poly in polys:
        for i in range(1, len(poly) - 1):
            a, b, c = poly[0], poly[i], poly[i + 1]
            if b[:3] != c[:3] and a[:3] not in (b[:3], c[:3]):
                yield a, b, c


def write_prim(model, binary, polys, material, offset=(0, 0, 0), inset=0.0):
    dedup, rows, indices = {}, [], []
    for tri in triangle_fans(polys):
        for p in tri:
            if p not in dedup:
                dedup[p] = len(rows)
                pos = tuple(p[i] - offset[i] - p[i + 3] * inset for i in range(3))
                rows.append(pos + p[3:])
            indices.append(dedup[p])
    if not indices:
        return None

    def add_access(data, target, kind, comp, count, bounds=None):
        binary.extend(b"\0" * (-len(binary) % 4))
        views = model["bufferViews"]
        reads = model["accessors"]
        views.append(dict(buffer=0, byteOffset=len(binary), byteLength=len(data), target=target))
        binary.extend(data)
        reads.append(dict(bufferView=len(views)-1, componentType=comp, count=count, type=kind))
        if bounds is not None:
            reads[-1].update(min=bounds[0], max=bounds[1])
        return len(reads)-1

    bounds = [[stat(p[i] for p in rows) for i in range(3)] for stat in (min, max)]
    xyz = add_access(b"".join(struct.pack("<fff", *p[:3]) for p in rows), 34962, "VEC3", 5126, len(rows), bounds)
    nrm = add_access(b"".join(struct.pack("<fff", *p[3:]) for p in rows), 34962, "VEC3", 5126, len(rows))
    use_short = len(rows) < 65536
    idx = add_access(struct.pack("<" + ("H" if use_short else "I") * len(indices), *indices),
                     34963, "SCALAR", 5123 if use_short else 5125, len(indices))
    return dict(attributes=dict(POSITION=xyz, NORMAL=nrm), indices=idx, material=material)


def main(src, dst):
    model, original = glb_read(src)
    old_meshes = model["meshes"]
    reads = dict(accessors=model["accessors"], bufferViews=model["bufferViews"])
    model["meshes"], model["accessors"], model["bufferViews"] = [], [], []
    binary = bytearray()
    doors = {side: [] for side in (-1, 1)}
    offsets = {side: (side * 0.57, 0.39, -0.538) for side in doors}
    for i, old in enumerate(old_meshes):
        name = model["nodes"][i]["name"]
        is_body, is_cabin = name == "Bodywork", name == "Cabin"
        prims = []
        for primitive in old["primitives"]:
            material = primitive["material"]
            surface = model["materials"][material]["name"]
            stationary = triangle_data(reads, original, primitive)
            if ((is_body and surface in ("Spectral Blue — Clearcoat", "Machined Chrome",
                                          "Midnight Blue — Shadow Panels", "Soft Touch Black"))
                or (is_cabin and surface in ("Carbon Leather", "Cockpit Cyan Accent",
                                             "Carbon Fiber — Directional Weave"))):
                for side in doors:
                    fixed, rotating = [], []
                    for tri in stationary:
                        remain, flap = crop(tri, side, is_body)
                        fixed.extend(remain)
                        rotating.extend(flap)
                    stationary = fixed
                    door = write_prim(model, binary, rotating, material, offsets[side], 0.0015)
                    if door:
                        doors[side].append(door)
            rendered = write_prim(model, binary, stationary, material)
            if rendered:
                prims.append(rendered)
        model["meshes"].append(dict(primitives=prims))
    for side, door_name in [(-1, "DoorLeft"), (1, "DoorRight")]:
        assert len(doors[side]) >= 3, "expected real painted shell and inner door surfaces"
        model["scenes"][model["scene"]]["nodes"].append(len(model["nodes"]))
        model["nodes"].append(dict(name=door_name, mesh=len(model["meshes"]), translation=offsets[side]))
        model["meshes"].append(dict(primitives=doors[side]))
    glb_write(dst, model, binary)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("source", type=Path)
    ap.add_argument("output", type=Path)
    args = ap.parse_args()
    main(args.source, args.output)
