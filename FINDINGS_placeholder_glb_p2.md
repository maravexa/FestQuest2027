# FINDINGS_placeholder_glb_p2 — Phase 1L Step 0 (read-only)

## 1. The 1F convention (verbatim, from `gen_placeholder_components.py`)

- **Axis:** authored in **Blender +Z = up**; `export_yup=True` maps Blender-Z → Godot **+Y** (long axis),
  Blender-X → Godot-X (width), Blender-Y → Godot-Z (thickness).
- **Origin / stations:** blade base at Z=0 extending +Z; handle top at Z=0 extending −Z; guard centred on
  origin (cross-bar spans X). **All placement baked into geometry** → `.tres` carry `socket = IDENTITY`,
  `fit_scale = 1.0`; the assembler stacks parts at the origin as-is.
- **Scale:** final assembly metres (`UNIT_SCALE = 1.0`).
- **Exporter:** `export_format="GLB", export_apply=True, export_yup=True, export_animations/cameras/
  lights/extras=False, use_selection=True`. (`export_apply=True` bakes the primitive coords — the one
  intentional deviation from `split_weapons.py`.)
- **Material naming:** one named material per part, lower-cased to the dye key: blade → `"Steel"`
  (key `steel`), guard/handle → `"Material"` (key `material`). New heads/ends will use `"Steel"`,
  hafts/poles `"Material"`, matching the empty `material_maps` the 1J `.tres` already carry (no dye = the
  authored grey shows; **no magenta**, since every primitive gets a real material).

## 2. Roster delta — every 1J component lacks a GLB (29 total)

`mesh_path` on all 29 already points at `res://ff27/assets/gear/components/<id>.glb` (1J set it), but the
files don't exist yet. By class:
- **blade** (double_blade, 5): greatcutlass, zweihander, warsaber2h, greatestoc, executioner
- **guard** (double_blade, 3): 2h_cross, 2h_sidering, 2h_parierhaken
- **handle** (double_blade, 3): 2h_leather, 2h_ricasso, 2h_heavy_pommel
- **head** (shared, 6): hatchet, boarding_axe, war_pick, mace, maul, morningstar
- **haft** (single_hafted, 2) + **long_haft** (double_hafted, 2): short_ash, short_iron_core, long_ash, long_oak
- **pole** (polearm, 2): ash, oak
- **end** (polearm, 6): spearhead, glaive, scythe, poleaxe_blade, polehammer, spike_buttcap

## 3. Mount station + orientation per class (Blender space; baked, identity socket)

| Class | Station | Orientation |
|---|---|---|
| double_blade **blade** | base at Z=0, +Z to `length` | inline, like single_blade scaled up (width X, thick Y) |
| double_blade **guard** | centred origin | cross-bar spans X, drop −Z |
| double_blade **handle** | top Z=0, −Z to `length` | grip + pommel below |
| **haft** / **long_haft** | top at Z=0, −Z to `length` | thin cylinder; head station = its top (Z=0) |
| **head** (side1) | at Z=0 (haft tip) | **perpendicular**: bit mass along +X, slim in Z, thin Y |
| **pole** | top Z=0, −Z to length | thin cylinder; end1 = top (Z=0), end2 = bottom (−length) |
| **end** (end1) | at Z=0 (pole tip) | **inline**: point/blade extends +Z (up) |

These cover every **single-ended** assembly with generator-only, baked geometry + identity socket.

## 4. ⛔ BLOCKER — the second head/end (side2 / end2) cannot be placed by the generator

**How the assembler seats parts:** `WeaponAssembler.assemble()` iterates `bp.ordered_component_ids()`
(component **ids**, not slots) and builds each at `holder.transform = comp.socket` (`weapon_assembler.gd:
27,64–65`). It has **no per-slot awareness.** Both the socket and the baked geometry are **per-component**.

Because 1J made heads/ends a **shared pool** (one record fills `side1` *and* `side2` via `SLOT_CLASS_
ALIAS`), the same head GLB — baked at the single top station — is used in both slots, so:
- A pollaxe `{side1: boarding_axe, side2: mace}` builds both heads at the **same baked top station →
  they overlap.** No socket value helps (the component, hence its socket, is identical regardless of slot).
- A spear `{end1: spearhead, end2: spike_buttcap}` builds both at the top → the buttcap is at the point,
  not the butt.

⇒ **Neither "baked geometry" nor "component socket" can differentiate side1 from side2 / end1 from end2.**
The placement difference is intrinsically **per-slot**, which only the assembler can apply. This is the
direct analogue of 1J's editor-alias gap, and it means the gate's pollaxe ("both heads, not overlapping")
and spear-buttcap ("spike at bottom") **cannot be satisfied by extending the generator alone.**

### Recommended fix (small, scoped assembler enhancement)
Make `assemble()` slot-aware: iterate `bp.components` (slot → id) and, for the second-end slots, compose a
**station transform** onto the holder:
- `side2` → rotate **180° about Godot-Y** at the same head station (back-to-back; no translation).
- `end2` → rotate **180° about Godot-X** (point down) **+ translate to the far end** of the pole (measure
  the `pole`/`long_haft` part's AABB, reusing the existing `_merged_aabb`, so it's length-robust).
`side1`/`end1` and all other slots stay identity → every current single_blade/axe/etc. assembly is
byte-identical. This adds `weapon_assembler.gd` to the diff (beyond the prompt's generator-only file list).

## DECISION NEEDED before Step 1
- **A (recommended):** extend `weapon_assembler.gd` (slot-aware station transforms) so double-ended
  weapons assemble coherently — generator bakes heads/ends at the single top station; the assembler
  mirrors side2/end2. Delivers the full gate.
- **B:** generator-only this phase — single-ended assemblies coherent; side2/end2 ship **knowingly
  overlapping** (they load + select + assemble, but the gate's pollaxe/buttcap look wrong). Defer the
  assembler fix to a follow-up.

## STOP — awaiting the A/B decision before Step 1.
