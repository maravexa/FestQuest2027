# Making a FestQuest Head

This guide is for **modders** shipping a custom HEAD (face) that drops onto any stock body — and vice
versa: any stock head onto your custom body. Heads and bodies are separate meshes in FestQuest, welded at a
frozen neck seam, so they mix freely.

> **The one rule that makes heads interchangeable.** A head (`face_v1`) and a body (`body_v1`) meet at the
> **neck_seam_v1** ring: the loop of vertices where they join. As long as your head's seam ring matches the
> contract (same vertex positions + UVs as the stock seam), it welds onto any body with no visible join.

---

## 0. What you need

- **Blender 4.2 LTS.**
- The FestQuest base body file (`body_v1_base.blend`) with its shape keys + `region.*` vertex groups.
- `tools/blender/split_head.py` (the split tool) and `plugin_api/character/snapshots/neck_seam_v1.json`
  (the seam contract the tool emits / your head must match).

## 1. The seam contract (neck_seam_v1)

The seam is the ring of vertices at the **top of the Neck bone** — the head/neck boundary. `split_head.py`
records that ring (ordered positions + UVs) into `neck_seam_v1.json`. Your head must have an identical ring:
same vertex count, same positions, same UVs, same winding. The easiest way to guarantee that is to **carve
your head from the same base** (run `split_head.py` on a base you've sculpted), so the ring is bit-identical
by construction.

Continuity (no visible seam) is solved at bake time, not runtime: because the head and body share the exact
ring vertices (position, UV, **and** normal) plus one continuous skin-texture region across the join, the
lighting and colour are continuous with zero runtime cost. Do **not** move or re-UV the ring vertices.

## 2. Authoring a head

1. Start from the base in `body_v1_base.blend`. Sculpt the head only; leave the neck/seam ring untouched.
2. Give the head its `face.*` shape keys (the face morph channels). Run
   `split_head.py --print-contract` for the exact names (`nose_length`, `jaw_width`, `eye_size`, …). Do
   **not** add `body.*` shapes to the head — those belong to the body and are routed away from it.
3. Keep the head skinned to the FestQuest rig (bone names matter — the head animates with the `Head`/`Neck`
   bones).

## 3. Run the split tool

```
blender --background --python tools/blender/split_head.py -- \
    --base  my_head_base.blend \
    --out-head shared/3d/bodies/face_v1.glb \
    --out-body shared/3d/bodies/body_v1.glb \
    --out-seam plugin_api/character/snapshots/neck_seam_v1.json
```

It carves the base into the neck-down body and the head along the `region.head` boundary, keeps `face.*` on
the head and `body.*` on the body, and writes the seam ring contract. Output is deterministic.

If you are shipping ONLY a head (to drop onto the stock body), keep the stock `neck_seam_v1.json` and verify
your head's ring matches it — the engine's `NeckSeam.validate_against_contract()` will reject a head whose
ring drifts past tolerance (≈1 mm position, ≈0.002 UV).

## 4. Faces vs the body

- `face.*` morphs move **only** the head; `body.*` morphs move **only** the body. This is enforced at
  runtime by per-mesh routing, so a body slider never distorts the face and vice versa.
- Facial gender today is driven by the `face.*` shape sliders (the body's gender macro does not cross to the
  head). Sculpt your `face.*` shapes to cover the look you want.

## 5. Portraits

Portraits are rendered from your head + skin **alone** (`PortraitRenderer`) in a separate viewport with a
neutral pose, so the card/roster portrait is unaffected by what the character is doing in the overworld. No
extra authoring needed — a correctly-made head portrays automatically.

## Troubleshooting

- **Visible seam line / lighting break at the neck.** Your head's ring drifted from the contract (moved
  verts, re-UV'd, or different normals). Re-carve from the base so the ring is identical, and don't edit the
  ring.
- **Head ignores the face sliders.** Its shape keys aren't named to the `face.*` blendshape names — check
  `--print-contract`.
- **Body slider warps the face (or vice versa).** A shape key is in the wrong namespace on the wrong mesh —
  keep `face.*` on the head and `body.*` on the body only.
