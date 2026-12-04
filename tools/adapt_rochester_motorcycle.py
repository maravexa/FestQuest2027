#!/usr/bin/env python3
"""Batch the pinned Innerscene CC0 bike for Rochester without changing its geometry."""
import argparse
from collections import defaultdict
from copy import deepcopy
import hashlib
import json
from pathlib import Path
import struct

SOURCE_SHA256 = "99a43f29580c3ec2c797131b372f67b9be877010d383e2baf5358106e1913ed9"
GROUND = -0.18
PIVOTS = {"BikeBody": (0, 0, 0), "FrontWheel": (0, 0.33 + GROUND, -0.74),
          "RearWheel": (0, 0.33 + GROUND, 0.71), "FrontLens": (0, 0, 0), "TailLens": (0, 0, 0)}
WHEEL_PARTS = ("tire", "rim", "hub", "spoke", "brake disc")
COMPONENTS = {5121: "B", 5123: "H", 5125: "I", 5126: "f"}


def group_of(name):
    if name == "Headlight lens":
        return "FrontLens"
    if name == "Rear light":
        return "TailLens"
    for flank in ("Front", "Rear"):
        if any(name == f"{flank} {part}" or name.startswith(f"{flank} {part}.")
               for part in WHEEL_PARTS):
            return flank + "Wheel"
    return "BikeBody"


def adapt(source):
    if hashlib.sha256(source).hexdigest() != SOURCE_SHA256:
        raise ValueError("Unexpected publisher file. Review provenance and coordinate fit before repinning.")
    size, chunk = struct.unpack_from("<I4s", source, 12)
    if source[:4] != b"glTF" or chunk != b"JSON" or source[24 + size:28 + size] != b"BIN\0":
        raise ValueError("Expected GLB JSON and BIN chunks")
    root = json.loads(source[20:20 + size])
    bin_data = source[28 + size:]
    grouped = defaultdict(lambda: defaultdict(lambda: ([], [], [])))

    def unpack(index, width):
        access = root["accessors"][index]
        view = root["bufferViews"][access["bufferView"]]
        fmt = "<" + COMPONENTS[access["componentType"]] * width
        start = view.get("byteOffset", 0) + access.get("byteOffset", 0)
        stride = view.get("byteStride", struct.calcsize(fmt))
        return [struct.unpack_from(fmt, bin_data, start + i * stride) for i in range(access["count"])]

    def world_vectors(node, vectors, pivot, is_point):
        x, y, z, w = node.get("rotation", (0, 0, 0, 1))
        sx, sy, sz = node.get("scale", (1, 1, 1))
        tx, ty, tz = node.get("translation", (0, 0, 0)) if is_point else (0, 0, 0)
        # Bake exporter node transforms, turn the publisher's +Z nose to -Z,
        # and move tire contact to the existing physics hull's -0.18 m plane.
        for vx, vy, vz in vectors:
            a, b, c = (vx * sx, vy * sy, vz * sz) if is_point else (vx / sx, vy / sy, vz / sz)
            px = (1 - 2*(y*y + z*z))*a + 2*(x*y - w*z)*b + 2*(x*z + w*y)*c + tx
            py = 2*(x*y + w*z)*a + (1 - 2*(x*x + z*z))*b + 2*(y*z - w*x)*c + ty
            pz = 2*(x*z - w*y)*a + 2*(y*z + w*x)*b + (1 - 2*(x*x + y*y))*c + tz
            if is_point:
                yield (-px - pivot[0], py + GROUND - pivot[1], -pz - pivot[2])
            else:
                norm = (px*px + py*py + pz*pz)**0.5
                yield (-px/norm, py/norm, -pz/norm)

    for idx in root["scenes"][root.get("scene", 0)]["nodes"]:
        node = root["nodes"][idx]
        if "matrix" in node or node.get("children"):
            raise ValueError("Expected independently transformed source meshes")
        name = group_of(node["name"])
        for part in root["meshes"][node["mesh"]]["primitives"]:
            if part.get("mode", 4) != 4:
                raise ValueError("Expected indexed triangles")
            xyz, normals, triangles = grouped[name][part["material"]]
            start = len(xyz)
            xyz.extend(world_vectors(node, unpack(part["attributes"]["POSITION"], 3), PIVOTS[name], True))
            normals.extend(world_vectors(node, unpack(part["attributes"]["NORMAL"], 3), PIVOTS[name], False))
            triangles.extend(start + i for i, in unpack(part["indices"], 1))

    materials = deepcopy(root["materials"])
    for material in materials:
        if material["name"] == "lamp":
            material["emissiveFactor"] = [0.91, 0.95, 1.0]
        elif material["name"] == "tail":
            material["emissiveFactor"] = [1.0, 0.05, 0.02]
    asset = deepcopy(root["asset"])
    asset["generator"] = "FestQuest Rochester asset adapter (source: Innerscene Road Motorcycle)"
    out = dict(asset=asset, scene=0, scenes=[dict(nodes=[])], nodes=[], meshes=[],
               materials=materials, bufferViews=[], accessors=[])
    final = bytearray()

    def append(values, fmt, count, type_, component, bounds=False):
        final.extend(b"\0"*((-len(final)) % 4))
        offset = len(final)
        final.extend(struct.pack("<"+fmt*len(values), *values))
        view = len(out["bufferViews"])
        out["bufferViews"].append(dict(buffer=0, byteOffset=offset, byteLength=len(final)-offset))
        access = dict(bufferView=view, componentType=component, count=count, type=type_)
        if bounds:
            access["min"] = [min(values[i::3]) for i in range(3)]
            access["max"] = [max(values[i::3]) for i in range(3)]
        index = len(out["accessors"])
        out["accessors"].append(access)
        return index

    tri_count = 0
    for name, pivot in PIVOTS.items():
        parts = []
        for mat, (xyz, normals, triangles) in sorted(grouped[name].items()):
            positions = append([x for p in xyz for x in p], "f", len(xyz), "VEC3", 5126, True)
            normal_ = append([x for p in normals for x in p], "f", len(normals), "VEC3", 5126)
            indices = append(triangles, "H", len(triangles), "SCALAR", 5123)
            parts.append(dict(attributes=dict(POSITION=positions, NORMAL=normal_), indices=indices, material=mat))
            tri_count += len(triangles)//3
        if not parts:
            raise ValueError(f"No geometry in named group {name}")
        out["scenes"][0]["nodes"].append(len(out["nodes"]))
        out["nodes"].append(dict(name=name, mesh=len(out["meshes"]), translation=list(pivot)))
        out["meshes"].append(dict(name=name, primitives=parts))
    if tri_count != 17724:
        raise ValueError(f"Unexpected triangle count {tri_count}")
    final.extend(b"\0"*((-len(final)) % 4))
    out["buffers"] = [dict(byteLength=len(final))]
    encoded = json.dumps(out, separators=(",", ":"), sort_keys=True).encode()
    encoded += b" "*((-len(encoded)) % 4)
    return (struct.pack("<4sII", b"glTF", 2, 28+len(encoded)+len(final))
            + struct.pack("<I4s", len(encoded), b"JSON") + encoded
            + struct.pack("<I4s", len(final), b"BIN\0") + final)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    args.destination.write_bytes(adapt(args.source.read_bytes()))
