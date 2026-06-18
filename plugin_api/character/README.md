# `plugin_api/character/` — the Character System contract (Phase 0)

This directory is the **stable interface layer** for FestQuest's character system. Everything here is part
of the public contract that all future body / face / clothing / tattoo / animation work binds to. It is
**additive-only, deprecate-don't-delete** — exactly like the rest of `plugin_api/`. Implementation details
(the Character Creator UI, the sculpted body mesh, the avatar pipeline) live **outside** this folder.

Read `docs/CHARACTER_SYSTEM.md` for the full narrative. This README is the quick map.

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
| `morph_registry.gd` | `MorphRegistry` — additive-only `body.*` / `face.*` channels (id → blendshape). |
| `slot_registry.gd` | `SlotRegistry` — equipment slots, layer order, per-slot hide masks. |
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

## Validate

Headless: `godot --headless -s res://tools/character_standard_check.gd` (exit 0 = pass). Runs
`validate_registries()`, `validate_bonemap()`, the profile cross-check, and the compat round-trip.

Visual: open `plugin_api/character/demo/character_phase0_demo.tscn` — assembles the demo character, applies a
`body.*` + a `face.*` morph, and switches `native`/`retro` at runtime (keys `1` / `2`, `M` for PSX geometry).

## What is deliberately NOT here yet

No morph sculpting, clothing auto-fit, tattoo painting, portrait viewport, or creator UI. Phases 2–4 exist
only as the `i_*.gd` interface stubs above.
