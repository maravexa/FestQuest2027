# Character System — the versioned canonical standard (Phase 0)

The character system is the data + interface layer that every body, face, outfit, tattoo, and animation
binds to. It lives in the stable `plugin_api/character/` interface directory (additive-only,
deprecate-don't-delete) so it can be a hard contract that the Character Creator, the avatar pipeline, mods,
and the three combat engines all depend on without depending on each other.

This doc covers **Phase 0**: freezing the standard and the data scaffolding. The full creator, clothing
auto-fit, the face/portrait split, and tattoo painting are **later phases**, present now only as
clearly-marked interface stubs (`plugin_api/character/i_*.gd`).

> **Diegetic fidelity gap.** The player avatar is high-fidelity (MakeHuman-derived); the world and the
> "in-VR-game" assets are low-poly. This gap is intentional and is realised as a **render path**
> (`RenderProfile`), not as geometry reduction. Do not try to reconcile it by lowering the avatar mesh.

---

## 1. The two frozen anchors

`CharacterStandard` (`plugin_api/character/character_standard.gd`) holds both:

- **`skeleton_v1` = Godot's `SkeletonProfileHumanoid`** (56 bones, listed frozen in `PROFILE_BONES`). Every
  body / outfit / animation binds to this profile through a `BoneMap`. Vendor rigs (MakeHuman, Mixamo,
  UE-Mannequin, Quaternius) are **sources** that retarget *onto* the profile — none of them is the contract.
- **`body_v1` = the MakeHuman-derived base body** (topology + UV). The UV is **paint-grade** (a clean,
  stable, non-overlapping unwrap), recorded explicitly in `BODY_V1_UV_ASSUMPTION` because the tattoo layer
  resolves strokes in this UV space. Re-unwrapping is a **new body version**, never an edit to `body_v1`.

A breaking change to either is a new version (`skeleton_v2` / `body_v2`) shipped **alongside** v1 with a
migration — exactly how the Icons & Minions card-data migration treats its schema.

The sculpted `body_v1.glb` is **not shipped in Phase 0**. `CharacterStandard.BODY_V1_SCENE` points at where
it will land; until then `CharacterAssembler` falls back to a registered builder (the demo supplies one).

## 2. Bones do one thing now: skeletal scale

The interim approach faked a "gender silhouette" by scaling shoulder / chest / hip **bones**
(`shared/3d/humanoid_body_shape.gd`). That is **removed**. Going forward:

- **Bones = skeletal scale only** — height / limb length. `HumanoidBodyShape` reads `height` /
  `arm_length` / `leg_length` and scales the matching bones (re-asserted each frame so animation scale
  tracks can't wipe it).
- **All surface shape = morph targets** — gender, weight, muscle, chest, hips, and all face shape.

### Compat shim (no data loss)

The old cosmetics keys `body_shoulders` / `body_chest` / `body_hips` are **not deleted**. `BodyShapeCompat`
maps them to morph channels (`body.shoulder_width` / `body.chest` / `body.hips`) and back, **losslessly**
(slider `s∈[0,1]`, 0.5 neutral ⇄ morph weight `w∈[-1,1]`, 0 neutral). `HumanoidBodyShape` applies the
resulting weights as **blendshape values** by name; on a mesh without those blendshapes (the Phase-0
placeholder body) it is a clean no-op. The existing `cosmetics_changed → PlayerAvatar.apply_cosmetics`
propagation to the overworld player, the inventory preview, and card-rendered characters is unchanged.

## 3. The registries (additive-only)

- **`MorphRegistry`** — namespaced morph channels (`body.*` / `face.*`), each mapping to a blendshape name
  on `body_v1`. IDs may be deprecated, never renamed/renumbered/removed.
- **`SlotRegistry`** — equipment slots (Skyrim biped-slot model): stable `bit` numbers, draw `layer` order,
  and per-slot default **hide masks** (reusing the existing `BodyRegion` bitflags).

`CharacterRegistryValidation.validate_registries()` diffs both against the checked-in snapshots in
`plugin_api/character/snapshots/*.json` and **fails** on any rename / renumber / removal. Additions are
allowed (and reported as notes). When you intentionally add a channel/slot, append to the registry **and**
re-run `regenerate_snapshots()` to accept the new baseline.

## 4. The schemas

All are versioned `Resource`s (`@export var schema_version` + a `static func migrate(data, from_version)`):

- **`CharacterDefinition`** — `body` (MorphSet) + `skeletal` (height/limb) + `face` (MorphSet) + `skin`
  (tone/colour) + `tattoo` (`TattooDesign`) + `equipment` (slot→outfit). Declares `skeleton_version` /
  `body_version`. **Portrait invariant:** `portrait_inputs()` returns `face` + `skin` only — a portrait is
  reconstructible from those alone (the data split guarantees it).
- **`MorphSet`** — morph deltas keyed to `MorphRegistry` ids.
- **`OutfitItem`** — `target_body_version`, `occupied_slots`, `hide_mask`, `fit_mode {SHIPS_MORPHS,
  AUTOFIT}`, `rigid_attach_bones`, material maps.
- **`TattooDesign`** — a **stroke list** (brush / uv_path / size / colour / layer / blend_mode) +
  `target_body_version`. The stroke list is the canonical, resolution-independent form; baking to a texture
  is Phase 4.

## 5. `BoneMap` — MakeHuman → profile

`CharacterBoneMap.for_body_v1()` maps the MakeHuman "Default" export's bones onto every profile bone, each
tagged `DIRECT` / `RENAMED` / `COLLAPSED` / `UNCERTAIN` with a note. `validate_bonemap()` walks **all 56**
profile bones and asserts a concrete source — it does **not** trust the editor's green-dot UI; it logs
every non-clean mapping and (given a live rig) every source bone with no profile target. The MakeHuman rig
is a *superset* (twist/helper bones, a 5-segment spine, a 3-segment neck, per-toe bones), so the retarget
deliberately **collapses** and **drops** — and those decisions are recorded, not implicit. See
`EXTRA_SOURCE_BONES` for the dropped helper/twist bones.

## 6. `CharacterAssembler`

`assemble(def, parent)`:

1. validates the def targets the current standard,
2. builds `body_v1` (registered builder → canonical GLB → fallback),
3. applies the merged `body.*` + `face.*` morphs as blendshape weights (via `HumanoidBodyShape`),
4. applies skin/cosmetics through the **existing** avatar pipeline (injected as a Callable so this stays
   ff27-free),
5. exposes `reapply_skin()` so the owner can wire `PlayerCharacter.cosmetics_changed` to it — tapping the
   existing flow without breaking the live propagation.

It lives in `plugin_api/` and therefore never hard-references a game layer; the two impure ops (build body,
apply cosmetics) are injected via `register_body_builder()` / `register_cosmetics_applier()`.

## 7. `RenderProfile` — the diegetic high-vs-low-poly path

The **same** high-res character renders through a selectable path:

- **`native`** — full fidelity.
- **`retro`** — a low-resolution `SubViewport` with nearest-neighbour upscale (pixelation) + the
  `retro_post` screen shader (colour-depth cut + ordered dither). The per-material `retro_psx` shader
  (vertex snapping, affine UVs, reduced colour depth) is applied on demand via `set_geometry_psx()`.

This is **orthogonal** to Godot's automatic mesh LOD — keep LOD enabled for performance; the retro
*aesthetic* is the render path, not geometry. Genuinely chunky **silhouettes** (rare) are a **build step**
(`GeometryDecimation`, run after morph resolution) — never live morph-target decimation.

## 8. Validate / demo

- Headless: `godot --headless -s res://tools/character_standard_check.gd` (exit 0 = pass).
- Visual: `plugin_api/character/demo/character_phase0_demo.tscn` — loads a `CharacterDefinition.tres`,
  assembles `body_v1`, applies a `body.*` + a `face.*` morph, and switches `native`/`retro` at runtime.

## 9. Later phases (stubs only)

`i_clothing_autofit.gd` (Phase 2), `i_face_portrait.gd` (Phase 3), `i_tattoo_painter.gd` (Phase 4) are
frozen seams with no implementation — the TODO markers name what each will do and what it binds to.
