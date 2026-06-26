#!/usr/bin/env python3
"""inflate_baked_glb.py — thicken an ALREADY-BAKED conforming garment GLB by pushing every base vertex
out along its normal, in place. Pure Python (NO Blender) — a fast, low-risk post-process for the AUTOFIT
outfits under shared/data/outfits/items/.

Why this is safe without a Blender round-trip:
  * glTF morph targets store POSITION *deltas* (displacement from the base), so inflating the BASE position
    alone uniformly thickens the garment AND every blendshape together — the morph deltas are unchanged.
  * The garment already carries a per-vertex base NORMAL, so we reuse it (the same smooth normals the bake's
    --inflate used) instead of recomputing.
  * We rewrite ONLY the base POSITION floats (and that accessor's min/max). JOINTS_0 / WEIGHTS_0 (skin),
    the bind matrices, every morph target, the materials and textures are left byte-for-byte untouched — so
    skinning, morph-following and dyeing behave exactly as before, just thicker.

This is the post-bake counterpart of autofit_outfit.py's pre-bake `--inflate` (tools/blender). Use it to
test cloth thickness on a committed item without re-running the full Blender bake. Reversible via git.

Usage:
    python3 tools/blender/inflate_baked_glb.py --dist 0.008 path/to/item.glb [more.glb ...]
    # --dist is METRES of outward normal offset added to whatever the mesh already carries.
"""
import argparse
import json
import math
import struct
import sys

_GLB_MAGIC = 0x46546C67
_JSON_CHUNK = 0x4E4F534A
_BIN_CHUNK = 0x004E4942


def read_glb(path):
    data = open(path, "rb").read()
    magic, _ver, length = struct.unpack_from("<III", data, 0)
    if magic != _GLB_MAGIC:
        raise ValueError("%s is not a GLB" % path)
    off, json_bytes, bin_bytes = 12, None, None
    while off < length:
        clen, ctype = struct.unpack_from("<II", data, off)
        off += 8
        chunk = data[off:off + clen]
        off += clen
        if ctype == _JSON_CHUNK:
            json_bytes = chunk
        elif ctype == _BIN_CHUNK:
            bin_bytes = chunk
    if json_bytes is None or bin_bytes is None:
        raise ValueError("%s missing JSON or BIN chunk" % path)
    return json.loads(json_bytes.decode("utf-8")), bytearray(bin_bytes)


def write_glb(path, gltf, binb):
    jb = json.dumps(gltf, separators=(",", ":")).encode("utf-8")
    jb += b" " * ((4 - len(jb) % 4) % 4)               # JSON chunk pads with spaces
    bb = bytes(binb)
    bb += b"\x00" * ((4 - len(bb) % 4) % 4)            # BIN chunk pads with zeros
    total = 12 + 8 + len(jb) + 8 + len(bb)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", _GLB_MAGIC, 2, total))
        f.write(struct.pack("<II", len(jb), _JSON_CHUNK))
        f.write(jb)
        f.write(struct.pack("<II", len(bb), _BIN_CHUNK))
        f.write(bb)


def _vec3_region(gltf, acc_idx):
    """(base byte offset, stride) of a FLOAT VEC3 accessor in the BIN blob."""
    a = gltf["accessors"][acc_idx]
    if a["type"] != "VEC3" or a["componentType"] != 5126:
        raise ValueError("accessor %d is not a float VEC3" % acc_idx)
    bv = gltf["bufferViews"][a["bufferView"]]
    base = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    stride = bv.get("byteStride") or 12
    return base, stride, a["count"]


def _read_vec3(binb, base, stride, count):
    return [struct.unpack_from("<fff", binb, base + i * stride) for i in range(count)]


def inflate_glb(path, dist):
    gltf, binb = read_glb(path)
    touched = 0
    for mesh in gltf.get("meshes", []):
        for prim in mesh.get("primitives", []):
            attrs = prim.get("attributes", {})
            if "POSITION" not in attrs or "NORMAL" not in attrs:
                continue
            pos_idx = attrs["POSITION"]
            pbase, pstride, count = _vec3_region(gltf, pos_idx)
            nbase, nstride, ncount = _vec3_region(gltf, attrs["NORMAL"])
            if ncount != count:
                raise ValueError("POSITION/NORMAL count mismatch in %s" % path)
            pos = _read_vec3(binb, pbase, pstride, count)
            nrm = _read_vec3(binb, nbase, nstride, count)
            # Write the offset base position (only the 12 POSITION bytes per vertex — interleave-safe).
            for i in range(count):
                px, py, pz = pos[i]
                nx, ny, nz = nrm[i]
                ln = math.sqrt(nx * nx + ny * ny + nz * nz) or 1.0
                struct.pack_into("<fff", binb, pbase + i * pstride,
                                 px + nx / ln * dist, py + ny / ln * dist, pz + nz / ln * dist)
            # Recompute POSITION min/max from the float32-rounded values actually stored (glTF requires them).
            stored = _read_vec3(binb, pbase, pstride, count)
            gltf["accessors"][pos_idx]["min"] = [min(v[k] for v in stored) for k in range(3)]
            gltf["accessors"][pos_idx]["max"] = [max(v[k] for v in stored) for k in range(3)]
            touched += 1
    if touched == 0:
        raise ValueError("%s: no POSITION+NORMAL primitive found" % path)
    write_glb(path, gltf, binb)
    return touched


def main():
    ap = argparse.ArgumentParser(description="Inflate a baked garment GLB along its normals (in place).")
    ap.add_argument("--dist", type=float, required=True, help="metres of outward normal offset to add")
    ap.add_argument("glbs", nargs="+", help="GLB files to thicken in place")
    args = ap.parse_args()
    for path in args.glbs:
        prims = inflate_glb(path, args.dist)
        print("inflated %s by %.1f mm (%d primitive(s))" % (path, args.dist * 1000.0, prims))


if __name__ == "__main__":
    sys.exit(main())
