# FINDINGS_placeholder_glb.md
## Phase 1F Step 0 — Placeholder Primitive GLB Convention Discovery (READ-ONLY)

**Date:** 2026-06-28
**Scope:** Read-only audit of the single_blade component pipeline to author placeholder primitive GLBs.
**Verdict:** ⛔ **BLOCKED — the premise does not match the repo.** The 21 component ids in the prompt's
parameter tables **do not exist**, and the components that *do* exist (`sb_*`) **already have real GLBs**.
There are **zero** components that need a placeholder GLB. Details in §7. Steps 1–2 must not run as written.

---

## 1 — Assembly axis + origin

Measured by importing each component GLB back into Blender (`/tmp/inspect_glb.py`, read-only). Blender's
glTF **importer** converts the file's Y-up back to Blender Z-up, so **Blender-Z ↔ glTF/Godot-Y**. Bounds
below are Blender-space; the Godot column is the same numbers with Z→Y.

| GLB | Blender dims (X, Y, Z) | Long axis (Blender Z = Godot **+Y**) | tris | mats |
|-----|----|----|----|----|
| sword_blade | 0.367, 0.029, **1.963** | Z[+0.443 .. +2.407] | 224 | Steel, LightSteel |
| dagger_blade | 0.229, 0.024, **0.916** | Z[−0.166 .. +0.750] (point-DOWN authoring) | 308 | Steel, LightSteel |
| knife_blade | 0.336, 0.054, **1.716** | Z[+1.016 .. +2.733] | 332 | Steel, LightSteel |
| guard_basic | 0.686 (X span), 0.375, 1.458 | X = cross span; Z[−0.699 .. +0.759] | 122 | Material.002 |
| guard_cutlas | 0.975, 0.414, 1.443 | asymmetric (knuckle) | 191 | Material.002 |
| guard_wide | **1.049** (X span), 0.375, 1.458 | widest cross | 122 | Material.002 |
| handle_single_blade | 0.257, 0.251, 1.255 | Z[−0.626 .. +0.629] | 32 | Material.002 |

**Concrete origin/axis convention (Godot space):**
- **Long ("blade") axis = +Y.** Width = X. Thickness = Z (Godot).
- **Blade:** base sits at a *large positive Y* in the raw GLB (sword +0.443, knife +1.016) and extends
  further +Y. It is **NOT base-at-origin.** It is reseated by a per-blade `socket` Y translation **plus**
  `fit_scale 0.8`. e.g. sword: +0.443 × 0.8 = +0.354, socket −0.054 → base lands ~**+0.30**; knife:
  +1.016 × 0.8 = +0.813, socket −0.513 → ~**+0.30**. Dagger is authored point-DOWN, so its socket is a
  180° X-flip basis `(1,0,0, 0,−1,0, 0,0,−1)` + origin `(0, +0.90, 0)`.
- **Guard:** roughly centred on origin, cross-bar spanning **X**. Source Y-extent ~[−0.70 .. +0.76];
  `fit_scale 0.5` → tops out at ~**+0.38** (the blade-base clip target).
- **Handle:** ~cubic source, `fit_scale 0.5` → ~[−0.31 .. +0.31] Y, hanging below the guard.

> ⚠️ **The prompt's CRITICAL CONSTRAINT is the SPLIT-WEAPON convention, not the single_blade one.**
> The prompt assumes "placement lives in baked geometry, `socket = IDENTITY`." That is true for the
> *split* parts (sword_handle/guard/blade, axe, etc. — `split_weapons.py` keeps source coords). The
> **single_blade** parts (`sb_*`) are the opposite: authored centred on their own origins and seated by a
> **non-identity `socket` + `fit_scale 0.5/0.8`** baked into the `.tres` by `register_weapon_components.py`
> (lines 155–183). Any placeholder for this family must replicate the per-part socket/fit_scale, or be
> authored to bake placement so `socket = IDENTITY` and `fit_scale = 1.0`. The two cannot be mixed.

## 2 — Unit scale

glTF/Godot meters. The **source art is ~2× oversized** on purpose (register comment, line 134: "the source
art is ~2× too big") — raw blades are ~1.7–2.4 units long, brought to assembly scale by `fit_scale`
(0.5 handle/guard, 0.8 blade). The assembled `single_blade` `model_height` is **0.8** m.
**Mismatch:** the prompt's blade-length table (0.60–0.85) is *final* assembly meters; the existing GLBs are
in ~2.4-unit source space. A placeholder built at the prompt's lengths would need `fit_scale = 1.0`, not
the 0.8 the existing `.tres` rows carry.

## 3 — glTF export settings (must match `split_weapons.py:68`)

```python
export_format="GLB", export_apply=False, export_yup=True, export_animations=False,
export_cameras=False, export_lights=False, export_extras=False, use_selection=True,
```
`export_yup=True` is what makes Blender-Z become the Godot-Y long axis. **Caveat:** `split_weapons.py`
uses `export_apply=False` because it preserves *imported* source coords; a *primitive-generator* that
positions objects via object transforms would need `export_apply=True` to bake those transforms into the
mesh (otherwise the placement is lost on import, since the assembler ignores node transforms). This is a
necessary deviation from "identical" and must be called out in the generator.

## 4 — GLB-backed vs procedural classes

- `blade`, `guard`, `handle` → **GLB-backed** (`mesh_path` set, `procedural = &""`). Confirmed.
- `grip` → **procedural** (`procedural = &"grip_sleeve"`, `mesh_path = ""`), built by
  `WeaponAssembler._build_grip_sleeve`. Confirmed.
- The single_blade handle entries (`sb_handle_*`) are `component_class = &"handle"` (GLB
  `handle_single_blade.glb`), **not** `&"grip"`. Confirmed (register lines 156–159).

## 5 — Material naming (dye-key convention)

`material_maps` keys on the **lower-cased, dedup-stripped** imported material name (`"Material.002"` →
`"material"`; `"Steel"` → `"steel"`).

| Class | Mesh materials | Dye keys used by `sb_*` `.tres` |
|-------|----------------|----------------------------------|
| blade | `Steel`, `LightSteel` | `steel`, `lightsteel` |
| guard | `Material.002` | `material` |
| handle | `Material.002` | `material` |

A placeholder **blade** must carry materials named `Steel` (+ optionally `LightSteel`); a placeholder
**guard/handle** must carry a single material named `Material`. Otherwise the four-tint dye presets
(`SB_FINISHES`: wood/iron/gold/obsidian) resolve to nothing and the part renders untinted (not magenta —
ClothingDyer no-ops on an unmatched key — but it would ignore the tint).

## 6 — res:// path + filename convention

`res://ff27/assets/gear/components/<basename>.glb`. `mesh_path` is written as `GLB % mesh` by the register
script (line 268) and is **already populated** for every existing `sb_*` component (verified: all point at
real, committed GLBs with valid `.import` + import cache).

## 7 — Roster delta  ⛔ THE BLOCKER

**The prompt's 21 ids do not exist as components.** `register_weapon_components.py` (Phase 1B) authored
**7 geometries** for `single_blade`, each in 4 tints, and **mapped** the spec's rich archetype table onto
them *as stat presets and code comments* (lines 73–104) — it never created distinct `blade_cutlass`,
`guard_cross`, `handle_wire`, … components.

| Prompt table id (does NOT exist) | Mapped onto existing geometry (register lines 73–84) |
|---|---|
| blade_cutlass / blade_falchion / blade_hanger | `sb_blade_sword` / `sb_blade_dagger` / `sb_blade_knife` |
| blade_saber/backsword/broadsword/rapier/smallsword/estoc | **no geometry** — only stat archetypes in the spec |
| guard_cross / guard_knuckle / guard_shell | `sb_guard_basic` / `sb_guard_cutlass` / `sb_guard_wide` |
| guard_swept/cup/basket/naval_bowl | **no geometry** |
| handle_leather (+ wire/rayskin/iron_pommel/brass_bone) | single `sb_handle` geometry |

**Actual authored single_blade roster (all 28 `.tres`, every one already mesh-backed by a real GLB):**
- Blades (12): `sb_blade_{sword,dagger,knife}_{wood,iron,gold,obsidian}` → `sword_blade.glb`,
  `dagger_blade.glb`, `knife_blade.glb`
- Guards (12): `sb_guard_{basic,cutlass,wide}_{…}` → `guard_basic.glb`, `guard_cutlas.glb`, `guard_wide.glb`
- Handles (4): `sb_handle_{…}` → `handle_single_blade.glb`

**Roster delta result: 0 components need a placeholder GLB.** Every existing single_blade component already
(a) loads, (b) is selectable, and (c) assembles — verified in the prior task (the parts were only
"missing" because the editor defaulted to the now-retired `Sword` type; `single_blade` is now index 0).

---

## Recommendation (fork for the user)

Phase 1F as written has no targets. Two coherent interpretations:

- **A. The `sb_*` set is the intended geometry (likely).** Then Phase 1F is **already satisfied** — no
  placeholders needed. Nothing to do; close the phase.
- **B. You actually want the 21 visually-distinct archetypes** (rapier ≠ cutlass ≠ estoc as real shapes).
  Then this is **larger than Phase 1F**: it requires *authoring 21 new component entries* in
  `register_weapon_components.py` (with `single_blade` family, the §5 material names, and per-part
  socket/fit_scale per §1) **and then** generating the placeholder GLBs — not merely "setting `mesh_path`"
  on existing rows. The dimension tables in the prompt are well-suited to that and could drive it directly.

**STOP — no edits made beyond writing this findings file.** Awaiting direction on A vs B.
