# `plugin_api/character/` — the Character System contract (Phase 0)

This directory is the **stable interface layer** for FestQuest's character system. Everything here is part
of the public contract that all future body / face / clothing / tattoo / animation work binds to. It is
**additive-only, deprecate-don't-delete** — exactly like the rest of `plugin_api/`. Implementation details
(the Character Creator UI, the sculpted body mesh, the avatar pipeline) live **outside** this folder.

Read `docs/systems/character/README.md` for the full narrative. This README is the quick map.

## Frozen invariants (Phase 0 — never break these)

1. **Skeleton contract = `SkeletonProfileHumanoid`**, version `skeleton_v1` (`character_standard.gd`). Every
   body / outfit / animation binds via a `BoneMap`. Vendor rigs (MakeHuman, Mixamo, UE, Quaternius) are
   *sources* that retarget **onto** this profile — never the contract.
2. **Base topology + UV = the MakeHuman-derived `body_v1`**. Its UV is **paint-grade** (the tattoo layer
   depends on a clean, stable unwrap — see `CharacterStandard.BODY_V1_UV_ASSUMPTION`). A re-unwrap is a
   **new** body version, never an edit to `body_v1`.
3. **Morph channels** (`morph_registry.gd`) are namespaced (`body.*` / `face.*`) and **additive-only**. IDs
   may be deprecated, never renamed/renumbered/removed.
4. **Slots + hide masks** (`slot_registry.gd`) — the Skyrim biped-slot + hide-bitmask model; slot `bit`
   numbers are frozen. Hide masks reuse the existing `BodyRegion` vocabulary.

`registry_validation.gd` enforces #3 and #4 against the checked-in JSON snapshots in `snapshots/`.

## Bones do ONE thing now

After the morph migration, **bones are retained only for skeletal scale (height / limb length)**. *All*
surface shape — gender silhouette, weight, muscle, chest, hips, and all face shape — is **morph targets**.
The interim bone-scaling "gender slider" (`shared/3d/humanoid_body_shape.gd`) now routes its old
`body_shoulders` / `body_chest` / `body_hips` cosmetics keys through `body_shape_compat.gd` to morph
channels, and the old keys still **round-trip** losslessly.

## Files

| File | Role |
|------|------|
| `character_standard.gd` | `CharacterStandard` — frozen versions, the 56-bone `skeleton_v1` list, the body_v1 UV assumption. |
| `morph_registry.gd` | `MorphRegistry` — additive-only `body.*` / `face.*` channels (id → blendshape), 0–1/0.5. |
| `morph_composer.gd` | `MorphComposer` — pure, order-independent channel values → signed blendshape weights. |
| `slot_registry.gd` | `SlotRegistry` — equipment slots, layer order, per-slot hide masks. |
| `body_region_map.gd` | `BodyRegionMap` — decodes body_v1's per-vertex region tags (drives hide masks). |
| `outfit_item.gd` | `OutfitItem` — garment schema: slots, `hide_mask`, `fit_mode`, `skin_offset`, `driven_channels`. |
| `i_clothing_autofit.gd` | `IClothingAutofit` — auto-fit contract/validator (the wrap is import-time, not runtime). |
| `neck_seam.gd` | `NeckSeam` — neck_seam_v1 contract: rig-derived seam plane + ring weldability comparator. |
| `portrait_renderer.gd` | `PortraitRenderer` — head-only portrait → ViewportTexture for card/inventory UI. |
| `i_face_portrait.gd` | `IFacePortrait` — portrait contract (implemented by PortraitRenderer). |
| `tattoo_design.gd` | `TattooDesign` — the canonical UV stroke list (source of truth; bake is derived). |
| `tattoo_baker.gd` | `TattooBaker` — stroke list → RGBA texture (stamp + blend + seam dilation), cached, per-profile res. |
| `tattoo_painter.gd` | `TattooPainter` — raycast→UV brush painter (occlusion + symmetry + undo). |
| `skin_tattoo.gdshader` | skin shader compositing the tattoo layer (+ raised-ink normal / sheen). |
| `i_tattoo_painter.gd` | `ITattooPainter` — tattoo contract (implemented by TattooPainter / TattooBaker). |
| `registry_validation.gd` | `validate_registries()` — additive-only guard vs `snapshots/`. |
| `character_bone_map.gd` | `CharacterBoneMap` + `validate_bonemap()` — MakeHuman → profile, walks every bone. |
| `character_definition.gd` | `CharacterDefinition` — body / face / skin / tattoo / equipment; portrait = face + skin. |
| `morph_set.gd` | `MorphSet` — versioned morph-delta bag. |
| `outfit_item.gd` | `OutfitItem` — slots, hide mask, `fit_mode { SHIPS_MORPHS, AUTOFIT }`, rigid bones. |
| `tattoo_design.gd` | `TattooDesign` — UV-space **stroke list** (canonical; bake is later). |
| `character_assembler.gd` | `CharacterAssembler` — def → renderable model; taps the `cosmetics_changed` flow. |
| `render_profile.gd` + `retro_*.gdshader` | `RenderProfile` — `native` / `retro` render **path** (not geometry reduction). |
| `geometry_decimation.gd` | Build-step decimation hook (stub; post-morph, never live). |
| `i_clothing_autofit.gd` | **Phase 2 stub** — clothing auto-fit seam. |
| `i_face_portrait.gd` | **Phase 3 stub** — head/face split + portrait viewport seam. |
| `i_tattoo_painter.gd` | **Phase 4 stub** — tattoo paint + bake seam. |
| `demo/` | Phase-0 acceptance demo (`.tscn` + `.gd` + `.tres`). |

## Body asset

The sculpted `body_v1.glb` is produced by `tools/blender/export_body_v1.py` (Blender 4.2 LTS + MPFB2):
shape keys named to the `MorphRegistry` blend_shape fields, the paint-grade UV preserved, the profile-
mappable game rig, and per-vertex body-region tags. No Blender in CI/dev — run it on a workstation and
commit the glb. `--print-contract` lists the blendshape names to diff against the registry.

Outfits are produced by `tools/blender/autofit_outfit.py` (Blender 4.2): it wraps a plain cloth mesh onto
`body_v1`, bakes cloth blendshapes named to the same morph ids, transfers skin weights, and emits the cloth
GLB + an `OutfitItem.tres`. At runtime `HumanoidOutfit` (shared/3d) reskins the garment and
`HumanoidBodyShape` drives body + cloth from one weight set. See `docs/modding/making_an_outfit.md`.

The head is split from the body by `tools/blender/split_head.py` (Blender 4.2): it carves the base into a
neck-down `body_v1.glb` + a head `face_v1.glb` sharing the frozen `neck_seam_v1` ring (so the weld is
seamless with no runtime cut), keeping body.* shapes on the body and face.* on the head. At runtime
`HumanoidHead` (shared/3d) welds the head and tags meshes so morphs route per namespace; `PortraitRenderer`
renders head-only portraits. See `docs/modding/making_a_head.md`.

Tattoos are painted in the creator (TATTOO paint mode) as a `TattooDesign` stroke list, baked to a texture by
`TattooBaker` and composited over skin by `skin_tattoo.gdshader` via `HumanoidSkin` (shared/3d) — texture-
space, so they ride morphs + animation and span the neck seam (one shared UV atlas). See
`docs/modding/making_a_tattoo.md`.

## Validate

Headless: `godot --headless -s res://tools/character_standard_check.gd` (exit 0 = pass). Runs
`validate_registries()`, `validate_bonemap()`, the profile cross-check, and the compat round-trip.
`godot --headless -s res://tools/character_phase1_test.gd` runs the morph-composition unit tests
(order-independence, master/granular/comp rules, clamping), the cosmetics↔CharacterDefinition round-trip,
and the v1→v2 skeletal migration. `godot --headless -s res://tools/character_phase2_test.gd` runs the
auto-fit tests (region clip + blendshape preservation + inward skin offset, outfit metadata, baked-channel
detection). `godot --headless -s res://tools/character_phase3_test.gd` runs the head/face tests (face_v1 /
neck_seam_v1 contracts, namespace helpers, per-mesh morph routing head↔body, seam-ring comparator, seam plane).
`godot --headless -s res://tools/character_phase4_test.gd` runs the tattoo tests (bake stamp/blend/dilation/
cache, per-profile resolution, raycast UV + occlusion, symmetry mirror, undo, `.tres` round-trip).

Visual: open `plugin_api/character/demo/character_phase0_demo.tscn` — assembles the demo character, applies a
`body.*` + a `face.*` morph, and switches `native`/`retro` at runtime (keys `1` / `2`, `M` for PSX geometry).

## What is deliberately NOT here yet

No morph sculpting, clothing auto-fit, tattoo painting, portrait viewport, or creator UI. Phases 2–4 exist
only as the `i_*.gd` interface stubs above.
