#!/usr/bin/env python3
"""Fails (exit 1) if a body_v1.glb violates the body_v1 contract: empty/missing named
shape keys, no skin material, or a missing case-sensitive `Head` bone. Reads the glTF
JSON chunk directly — no Blender needed, so it gates the asset in CI / a pre-commit hook.

Usage: python3 tools/check_body_v1_glb.py [path/to/body_v1.glb]
       (defaults to shared/3d/bodies/body_v1.glb)

See docs/BODY_V1_EXPORT.md for the full contract and the regeneration recipe.
"""
import json
import struct
import sys

PATH = sys.argv[1] if len(sys.argv) > 1 else "shared/3d/bodies/body_v1.glb"

# The runtime-driven names = MorphRegistry blend_shape fields (body.* + face.*).
REQUIRED = {
    "gender", "shoulder_width", "chest", "bust", "hips", "waist", "weight", "muscle", "belly",
    "brow_height", "brow_width", "eye_size", "eye_spacing", "cheek_fullness", "nose_length",
    "nose_width", "jaw_width", "chin_length", "mouth_width", "lip_fullness",
    "ear_size", "ear_pointiness",
}
SKIN_HINTS = ("skin", "body", "superhero", "face", "head")

with open(PATH, "rb") as f:
    data = f.read()
clen, _ = struct.unpack_from("<I4s", data, 12)
g = json.loads(data[20:20 + clen].decode("utf-8", "replace"))
acc, problems = g["accessors"], []

# (1) every required shape key present AND non-empty
mesh = g["meshes"][0]
names = mesh.get("extras", {}).get("targetNames", [])
targets = mesh["primitives"][0].get("targets", [])
nonempty = set()
for i, t in enumerate(targets):
    nm = names[i] if i < len(names) else ""
    a = acc[t["POSITION"]] if "POSITION" in t else {}
    mn, mx = a.get("min"), a.get("max")
    delta = max((abs(c) for c in (mn or []) + (mx or [])), default=0.0)
    if nm in REQUIRED and delta > 1e-5:
        nonempty.add(nm)
missing = REQUIRED - nonempty
if missing:
    problems.append("empty/missing shape keys: " + ", ".join(sorted(missing)))

# (2) at least one skin-hinted material
mats = [m.get("name", "").lower() for m in g.get("materials", [])]
if not any(any(h in n for h in SKIN_HINTS) for n in mats):
    problems.append("no skin-hinted material (materials=%s)" % mats)

# (3) a `Head` bone (case-sensitive — that is what the hairstyles bind to)
bone_names = {g["nodes"][j].get("name", "") for j in g.get("skins", [{}])[0].get("joints", [])}
if "Head" not in bone_names:
    problems.append("rig has no exact `Head` bone (hair binds to `Head`)")

if problems:
    print("body_v1.glb FAILED contract (%s):" % PATH)
    for p in problems:
        print("  - " + p)
    sys.exit(1)
print("body_v1.glb OK (%s): %d/%d shape keys non-empty, skin material present, Head bone present"
      % (PATH, len(nonempty), len(REQUIRED)))
