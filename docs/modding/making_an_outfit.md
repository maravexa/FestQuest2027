# Making a FestQuest Outfit

This guide is for **modders**: how to take a plain piece of clothing and turn it into a FestQuest outfit
that fits any character and follows the body as it morphs (skinny↔heavy, feminine⟷masculine) — without
clipping, and without you hand-rigging anything.

You do **not** need to understand the engine internals. You need Blender and a cloth mesh.

> **The one idea that makes this work.** A FestQuest body reshapes through *morph targets* (blendshapes)
> named like `weight`, `gender`, `hips`, …. An outfit ships the **same-named** blendshapes. At runtime the
> game drives the body and your outfit from one set of sliders, so they reshape together for free. The
> import tool *bakes* those outfit blendshapes for you by wrapping your cloth onto the body and recording
> how it deforms at each morph. There is no cloth physics — it's all baked, fast, and deterministic.

---

## 0. What you need

- **Blender 4.2 LTS.**
- A **cloth mesh** (`.glb`, `.obj`, or `.fbx`). CC0 / your own. It should be a clean, manifold-ish surface.
- The **`body_v1` Blender file** (`body_v1.blend`) — the FestQuest base body with its morph shape keys.
  (Shipped with the modding kit, or rebuild it with `tools/blender/export_body_v1.py`.)

## 1. Align your cloth to the NEUTRAL body

Open `body_v1.blend`. Make sure every morph slider is at its **neutral** value (the base body — all shape
key values 0). Import your cloth and move/scale it so it sits naturally **on** the neutral body:

- The cloth should rest just *outside* the skin, lightly — like real clothing, not shrink-wrapped and not
  floating centimetres away. Surface Deform binds best when the cloth hugs the surface.
- Cover the body parts you intend to cover. Where the cloth ends (a sleeve hem, a neckline), the skin will
  show — that's fine and expected.
- **Do not** pose the body. Alignment is done in the rest pose.

> Loose/flowing geometry (a skirt, a cape, a baggy sleeve) that floats well off the body is fine — the tool
> falls back to a *Mesh Deform* cage for parts Surface Deform can't bind. But the closer it sits, the better
> it follows.

## 2. Decide your slots and what the outfit hides

**Slots** (which equipment slot(s) the outfit occupies — two outfits in the same slot can't be worn at
once). Pick from `SlotRegistry`: `head, hair, face, neck, body, arms, hands, waist, legs, feet, back,
ring_l, ring_r, ears, eyes`. A jacket is usually `body,arms`; trousers `legs`; gloves `hands`.

**Hide mask** (which body regions to *delete* under the cloth so skin can't poke through). Pick from
`BodyRegion`: `head, torso, arms, hands, legs, feet` (or `below_neck` for a full-body suit). A T-shirt
hides `torso,arms`; shorts hide `legs` partially — declare what your cloth actually covers. The engine also
applies a small **inward skin offset** at the cloth edge so tight cloth wins the z-fight; you rarely need to
touch it, but `--skin-offset` is there (metres; `-1` = engine default ≈ 5 mm).

## 3. AUTOFIT vs SHIPS_MORPHS

| | What it means | When |
|---|---|---|
| **AUTOFIT** | You ship a plain static mesh; the import tool wraps + bakes the morph blendshapes for you. | The normal modder path. |
| **SHIPS_MORPHS** | Your mesh already carries blendshapes named `weight`/`gender`/`hips`/… that you authored by hand. | Hero/bespoke outfits where you want exact control. |

If in doubt, use **AUTOFIT**.

## 4. Run the import tool (AUTOFIT)

```
blender --background --python tools/blender/autofit_outfit.py -- \
    --body  body_v1.blend \
    --cloth my_tshirt.glb \
    --id    my_tshirt --name "My T-Shirt" \
    --slots body,arms --hide torso,arms \
    --fit-mode autofit \
    --out-glb  mods/my_mod/outfits/my_tshirt.glb \
    --out-tres mods/my_mod/outfits/my_tshirt.tres
```

What it does, in order: binds your cloth to the body (Surface Deform; Mesh Deform fallback), drives the body
through each morph and **bakes a matching cloth blendshape**, transfers the body's skin weights onto the
cloth (so it animates), then writes the cloth **GLB** and an **OutfitItem `.tres`**. Output is deterministic
— same inputs, same files.

**Multi-part outfits** (a body + arms + legs + boots sharing one texture set): pass them all to `--parts`
(comma-separated) instead of `--cloth`. They are MERGED into one cloth and baked to a single `--out-glb`, so
the shared textures embed **once** rather than once per part (the difference between a ~40 MB and a ~180 MB
outfit):

```
    --parts "parts/Body.gltf,parts/Arms.gltf,parts/Legs.gltf,parts/Boots.gltf" \
    --out-glb mods/my_mod/outfits/my_outfit.glb  --out-tres mods/my_mod/outfits/my_outfit.tres
```

Core (developer) outfits go under `res://shared/data/outfits/items/`, with the OutfitItem `id` matching the
`OutfitDefinition` id (e.g. `outfit_ranger_m`). `OutfitItemRegistry` resolves them, and the live renderer
(`PlayerAvatar.apply_loadout` / `CharacterAssembler`) prefers the conforming baked version over the raw
parts, falling back to raw parts when no baked OutfitItem exists. `--body` is the morph-carrying `.blend`
from `export_body_v1.py --out-blend`.

`blender --background --python tools/blender/autofit_outfit.py -- --print-contract` lists the exact
blendshape names and region bits (handy for SHIPS_MORPHS).

## 5. SHIPS_MORPHS authoring (advanced)

If you author your own morphs: add shape keys to your cloth named **exactly** to the morph blendshape names
from `--print-contract` (`weight`, `gender`, `shoulder_width`, `chest`, `bust`, `hips`, `waist`, `muscle`,
`belly`). Sculpt each so the cloth matches the body at that morph's extreme. Skin the cloth to the FestQuest
rig (bone names matter — bind by name). Then either run the tool with `--fit-mode ships_morphs` (it skips the
wrap, still writes the `.tres` and transfers weights if needed) or write the `.tres` by hand with
`fit_mode = 0`. You don't have to cover every channel — a rigid boot can carry only `weight`, or none.

## 6. Drop it in your mod

There are two ways to ship it, depending on whether the outfit is **core/dev** content or a **runtime mod**:

**Core / shipped (developer):** put the `.glb` + `.tres` under `res://shared/data/outfits/items/`, with the
OutfitItem `id` matching the `OutfitDefinition` id (e.g. `outfit_ranger_m`). `OutfitItemRegistry` scans that
folder and the game resolves the outfit by `id`.

**Runtime mod (hot-loadable):** the conform bake itself needs Blender, so it must be done **offline** — but
once you've baked the `.glb`, the game can load it at runtime with **no Blender and no import step**. Ship the
baked `.glb` in your mod folder and declare it in `outfits.json` with `"conforming": true`:

```json
[
  {
    "id": "my_robe",
    "display_name": "My Robe",
    "conforming": true,
    "parts": ["my_robe.glb"],
    "slots": ["body", "arms", "legs"],
    "hides": ["below_neck"]
  }
]
```

`ModLoader` registers it as both an `OutfitDefinition` (so it lists + equips in-game) **and** a conforming
`OutfitItem` (so it renders through the morph-following Phase-2 path). Enabling/disabling the mod adds/removes
it live. Omit `"conforming"` (or ship raw parts) and you get the old rebind-by-name path — cheaper, but it
won't conform to the body or follow the BUILD sliders.

> The `.tres` from §4 is for the **core** path (it carries `res://` mesh paths). For a **mod**, reference the
> baked `.glb` by filename in `outfits.json` (paths resolve relative to the mod folder) — you don't ship the
> `.tres`.

## 7. Dye variants (no Blender)

Once a base garment exists you can spin off recoloured **variants** without re-baking anything — the variant
reuses the base mesh and only overrides its materials. The easiest path is the in-game **Clothing Editor**
(title screen → Editors → Clothing Editor): pick a base garment, assign each surface to a colour role
(**Main / Alt / Accent**), tune colour, finish (metallic / roughness / glow) and scale, preview on a mannequin
or floating, then **Save to Mod** (joins your per-profile custom mod) or **Save to Core**.

Under the hood a variant is just an `OutfitItem` with a `material_maps` block. To hand-author one in a mod's
`outfits.json`, add `material_maps` (and optional `fit_scale`) to a `"conforming": true` entry that reuses the
base garment's `res://` mesh path:

```json
{
  "id": "my_robe_crimson",
  "display_name": "My Robe (Crimson)",
  "conforming": true,
  "parts": ["res://shared/data/outfits/items/my_robe.glb"],
  "slots": ["body", "arms", "legs"],
  "hides": ["below_neck"],
  "fit_scale": 1.0,
  "material_maps": {
    "surfaces": {
      "main": { "albedo": "#8a1f2bff", "roughness": 0.8 },
      "trim": { "albedo": "#d8c270ff", "metallic": 0.4 }
    }
  }
}
```

Surface keys are the imported material's base name (lower-cased, Blender `.NNN` suffix stripped), or
`surface_<index>` when a surface has no named material. Only `material_maps.surfaces` is read at runtime;
`albedo` tints (multiplies) the imported albedo, so textures survive. An empty/absent map renders the garment
untouched.

## Troubleshooting

- **Cloth clips through at heavy/extreme morphs.** Your cloth sat too tight against the neutral body, so it
  has no room to expand. Give it a touch more breathing space at neutral and re-run. Surface Deform follows
  the surface; if the neutral fit is skin-tight, an outward morph can still pass through at the extreme.
- **Pinching/candy-wrapper at the shoulders or hips.** Weight transfer artifact. The tool uses *interpolated
  nearest-face* transfer (smooth across joints) specifically to avoid this; if it persists, make sure your
  cloth has enough edge loops across the joint, or add a corrective smooth in your source mesh.
- **Skin pokes through at the hem.** Your `--hide` mask doesn't cover that region, or the region is coarser
  than your hem. The body is segmented into `head/torso/arms/hands/legs/feet`; a sleeve that ends mid-forearm
  still lives in the `arms` region, so hiding `arms` removes the whole arm. Either cover the area with cloth
  or accept the hem line; finer sub-regions are a future addition.
- **Outfit ignores morphs entirely.** Its blendshapes aren't named to the morph ids. Check `--print-contract`
  and re-bake (AUTOFIT) or rename your shape keys (SHIPS_MORPHS).
