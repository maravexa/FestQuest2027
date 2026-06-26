# Character System — the versioned canonical standard (Phase 0)

The character system is the data + interface layer that every body, face, outfit, tattoo, and animation
binds to. It lives in the stable `plugin_api/character/` interface directory (additive-only,
deprecate-don't-delete) so it can be a hard contract that the Character Creator, the avatar pipeline, mods,
and the three combat engines all depend on without depending on each other.

**Phase 0** froze the standard + data scaffolding; **Phase 1** (§10) makes the body shape *real* (morph
channels, composition, export, skeletal scale, creator BUILD tab); **Phase 2** (§11) is the auto-fit
clothing pipeline; **Phase 3** (§12) splits the head into `face_v1` and renders portraits; **Phase 4** (§13)
is the tattoo painting layer — the final phase. The character system is now feature-complete; the `i_*.gd`
interfaces are all implemented (clothing auto-fit, portraits, tattoo).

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

- **Bones/skeleton = stature scale only** — overall size, vertical height, and limb length.
  `HumanoidBodyShape` reads `body_scale` (uniform pelvis pose-scale), `body_arm` / `body_leg` (upper-arm /
  upper-leg pose-scale, the split limb axes), all re-asserted each frame so animation scale tracks can't wipe
  them, plus `body_height` as a **vertical-only Y scale on the Skeleton3D node** (taller, not wider). The
  Phase-0 multiplier keys (`height`/`arm_length`/`leg_length`) and the pre-split `body_limb` are still read.
- **All surface shape = morph targets** — gender, weight (girth/width), muscle, chest, hips, and all face
  shape. (So "taller" is bones; "wider/heavier" is the `weight` morph.)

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
- **`OutfitItem`** (schema v3) — `target_body_version`, `occupied_slots`, `hide_mask`, `fit_mode
  {SHIPS_MORPHS, AUTOFIT}`, `rigid_attach_bones`, `fit_scale`, and `material_maps` (the per-surface
  dye / finish map consumed by `ClothingDyer` — see Phase 2 "Dye variants").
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

## 10. Phase 1 — base body + morph channels (the shape made real)

### Normalization convention (unified)
Every body-shape **channel value** is now **0–1 with 0.5 = neutral**, matching the interim slider
convention so old four-slider saves migrate as IDENTITY (no rescaling). This is what the UI sliders and
`MorphSet` store. The signed **blendshape weight** actually applied to the mesh ([-1,1], 0 = base) is
derived by `MorphComposer`. `BodyShapeCompat` is therefore an identity key-rename now (`body_shoulders` →
`body.shoulder_width`), and the Phase-0 signed `[-1,1]` step moved into the composer. `MorphRegistry`
channel domains were updated to `[0,1]/0.5` (ids + blend_shape names unchanged → the snapshot guard is
unaffected; the additive-only invariant holds).

### The morph channels (`MorphRegistry`)
- **`body.gender`** — the master Feminine(0) ⟷ Masculine(1) macro (0.5 androgynous). This is the channel
  the prompt calls *body.masc*; it kept its Phase-0 id per the additive-only invariant.
- Granular regions — **`body.shoulder_width`** (prompt *body.shoulders*), **`body.chest`**, **`body.hips`**,
  plus `body.waist`, `body.bust`.
- Composition — **`body.weight`**, **`body.muscle`**, plus `body.belly`.
- `face.*` registered (head shape) but not wired to a separate mesh this phase — the head stays part of the
  single body mesh.

### Composition rules (`MorphComposer`, pure + order-independent)
With `signed(v) = (v-0.5)*2`:
1. master `g = signed(body.gender)`.
2. region blendshape `w[r] = clamp(GENDER_BIAS[r]*g + signed(channel[r]), -1, 1)` — the **master sets the
   region default**, the granular channel is an **offset** on top (0.5 → no offset).
3. composition channel `w[c] = clamp(signed(channel[c]), -1, 1)` — additive, gender-independent.
4. holistic `w["gender"] = clamp(g, -1, 1)` — carries face/hands/overall; **authored region-exclusive** so
   gender does not double-apply on the regions (the Blender export enforces the split).
Missing channels fall back to the registry default (0.5 → neutral). Unit tests:
`tools/character_phase1_test.gd` (neutral, order-independence, master-default, offset, clamp,
comp-independence, face passthrough, bridge round-trip, migration).

### Skeletal scale (the retained bone role)
Four NORMALIZED axes (0–1, 0.5 neutral) live in `CharacterDefinition.skeletal` (`SKELETAL_KEYS`):
`body_scale` (uniform overall size), `body_height` (VERTICAL-only — a Y scale on the Skeleton3D node, so the
body grows taller without getting wider; width/girth is the `weight` morph), and `body_arm` / `body_leg`
(the split limb-length axes). `HumanoidBodyShape` converts the bone axes to pose-scale multipliers (±15%
range) and re-asserts them each frame (the glTF baked-scale-track guard); the node Y scale is set once and
re-asserted defensively. They apply AFTER morphs. The Phase-0 multiplier keys
(`height`/`arm_length`/`leg_length`) and the pre-split `body_limb` are still read for back-compat;
`CharacterDefinition` migrates v1→v2 (multiplier → normalized, arm+leg → the single limb axis) then v2→v3
(uniform `body_height` → `body_scale`; `body_limb` → `body_arm` + `body_leg`).

### Blender export (`tools/blender/export_body_v1.py`)
A reproducible headless `bpy` recipe (Blender 4.2 LTS + MPFB2 2.0+) that bakes the MakeHuman base + a
chosen target set into `shared/3d/bodies/body_v1.glb`: shape keys **named to the MorphRegistry blend_shape
fields**, sorted for determinism, the paint-grade UV preserved, the game rig that `CharacterBoneMap`s onto
the profile, and **body-region tags** (§ below). Fixed export flags (`export_apply=False`,
`export_morph=True`, …) keep it byte-stable. `--print-contract` lists the blendshape names to diff against
`MorphRegistry` (no Blender needed). There is no Blender in CI/dev (CLAUDE.md) — this is the recipe; run it
on a workstation and commit the glb. **The full re-export contract — non-empty registry-named shape keys
(else the BUILD sliders are silent no-ops), a skin-hinted material (else white skin that ignores the skin
colour), and a `Head`-bearing rig matching the cosmetic/animation rig (else attached hair drops to the
pelvis) — plus a headless pre-commit verifier, is in `docs/BODY_V1_EXPORT.md`.** The current
`body_v1.glb` in the repo violates all three and must be regenerated.

### Region addressability (Phase 2 prep — tag only, no hiding)
The export assigns each vertex a body region from its dominant deform bone and bakes the region index into
a `region` vertex-colour attribute (+ `region.<name>` vertex groups). `BodyRegionMap`
(`plugin_api/character/body_region_map.gd`) decodes it and maps each region index onto the existing
`BodyRegion` bitflags. **No hide behaviour is implemented** — that is Phase 2; this only lays the data down.

### Creator BUILD tab + CharacterDefinition bridge
The interim four sliders are replaced: the master drives `body.gender` (it reshapes the regions via
composition rather than dragging their sliders), granular region sliders fine-tune, new Weight/Muscle
sliders drive the comp channels, and a PROPORTIONS group drives the skeletal axes (Overall Scale, Height,
Arm Length, Leg Length). All flow through the existing
cosmetics → `PlayerAvatar.apply_cosmetics` → `HumanoidBodyShape` → `MorphComposer` path, so the live
preview, overworld player, inventory preview, and card models all reshape. `CharacterDefinitionBridge`
(`ff27/scripts/`) converts the cosmetics dict ↔ `CharacterDefinition` losslessly (body morphs / skeletal /
skin split), so the BUILD-tab values read/write a `CharacterDefinition` and round-trip.

## 11. Phase 2 — auto-fit clothing pipeline (the linchpin)

Resolves the morph-vs-modding tension: a modder ships a plain static mesh; clothing then fits any body and
follows the morphs **without runtime wrapping and without cloth sim**.

### The trick: import-time bake, runtime name-match
A garment ships blendshapes **named to the same `MorphRegistry` ids as the body** (`weight`, `gender`,
`hips`, …). `HumanoidBodyShape` already drives *every* mesh's blendshapes by name, so the body and the worn
cloth reshape from **one weight set**, in lockstep, at near-zero cost. The fitting therefore happens **once,
at import time**; the runtime is pure name-matched blendshape driving.

### Authoring/import tool — `tools/blender/autofit_outfit.py`
Headless `bpy` (Blender 4.2). For an **AUTOFIT** garment it: binds the cloth to `body_v1` with a **Surface
Deform** modifier (**Mesh Deform** cage fallback for loose/floating geometry); drives the body to **each**
morph channel and bakes the wrapped cloth deformation as a matching cloth blendshape; transfers skin weights
body → cloth (**Data Transfer**, interpolated nearest-face — smooth across joints); and emits the cloth GLB
+ an `OutfitItem` `.tres` (`fit_mode = AUTOFIT`, `occupied_slots`, `hide_mask`, `target_body_version`,
`driven_channels`). Deterministic. **SHIPS_MORPHS** garments skip the wrap (they already carry the morph-id
blendshapes). Only the body silhouette channels are baked (cloth doesn't follow face shape).

### Runtime equip — `HumanoidOutfit` + `CharacterAssembler.equip()`
`CharacterAssembler.equip(item)` / `unequip_slot()` / `unequip_all()` manage the worn set (keyed by
`SlotRegistry` slot, evicting conflicts). `HumanoidOutfit` (shared/3d) reskins each garment onto the
character skeleton by bone name (reusing `HumanoidCosmetics`, which preserves the cloth blendshapes), then
re-applies `HumanoidBodyShape` so the new cloth picks up the body's morph weights. `SHIPS_MORPHS` and
`AUTOFIT` are identical at runtime. `assemble()` auto-equips `CharacterDefinition.equipment` via a registered
outfit resolver. Items are attached inner→outer by slot layer.

### Body-region hiding — `SkinnedMeshUtil.clip_by_region`
Independent insurance against poke-through: the combined `OutfitItem.hide_mask` is tested against the Phase-1
per-vertex region tag (`BodyRegionMap`), and the body's covered-region triangles are dropped (a triangle is
dropped only when all three vertices are hidden, so boundary triangles survive — no holes). All vertices are
kept and blendshapes preserved (index-buffer filter), cached per (mesh, mask, offset), restored on unequip.

### Inward skin offset
At the cloth boundary the surviving hidden-region vertices are pushed inward along their normal by a tunable
`skin_offset` (default ≈5 mm; `OutfitItem.skin_offset` override), applied to the base AND every blendshape
array so morph deltas stay valid — so tight cloth wins the z-fight without a visible pinch.

### Dye variants — `ClothingDyer` + `OutfitItem.material_maps` (the Clothing Editor)
One base garment GLB serves many palettes. `OutfitItem.material_maps` (schema v3) is a per-surface dye /
finish map the equip path applies after attach, so a recoloured variant ships as a tiny `.tres` reusing the
base mesh — no re-export. `ClothingDyer` (shared/3d, the clothing analogue of `EIFactionPainter`) walks the
worn garment's MeshInstance3D surfaces and, for any surface the map names (keyed by `surface_key()` — the
imported material's base name, else `surface_<i>`), overrides it with an albedo-tinted **duplicate** of the
imported material (textures/normals preserved), optionally setting metallic / roughness / emission. An empty
map is a no-op, so every pre-dye outfit renders unchanged. `material_maps.surfaces` is all the runtime reads;
an optional `material_maps.dye` block records the editor's MAIN/ALT/ACCENT role assignment so a saved variant
is re-editable. `OutfitItem.fit_scale` (also v3) is a uniform worn-cloth scale nudge applied at attach.

The **Clothing Editor** (`ff27/scripts/clothing_editor.gd`, title-screen Editors column) is the authoring
front-end: pick a base `OutfitItem`, assign each surface to a colour role, tune colour / finish / scale /
skin-offset, preview live on a mannequin (any created character) or floating, then **Save to Core** (writes
an `OutfitItem` + `OutfitDefinition` `.tres` pair) or **Save to Mod** (a conforming `outfits.json` entry in
the per-profile custom mod). Because the editor preview and the in-game equip share `ClothingDyer`, what you
see is what renders.

#### Hair dye variants (same machinery)
The editor's **Target: Garment ⇄ Hair** toggle runs the identical `ClothingDyer` pipeline over hairstyles.
`CosmeticItem` (schema v2) gained the same `material_maps` + `fit_scale` fields; `PlayerAvatar.apply_cosmetics`
calls `ClothingDyer` on the worn `Cosmetic_Hair` meshes (after the flat colour tint, so a dyed variant wins
over the single hair-colour picker). Hair mode lists hair `CosmeticItem`s, previews on a mannequin (worn) or
floating, and saves a new `CosmeticItem` to core (`res://shared/data/cosmetics/`) or to the custom mod's
`cosmetics.json` (loaded by `ModLoader._load_mod_cosmetics`).

Separately, the **live hair/brow colour picker was made robust**: `PlayerAvatar._tint_cosmetics` now tints
**every** surface of an attached `Cosmetic_Hair*` / `Cosmetic_Brows*` node by NODE namespace rather than a
brittle `material name contains "hair"` substring. (MakeHuman hairs are named `Human.<asset>` — only some
contain "hair" — so the old match silently skipped half of them and any non-"hair" surface of a multi-part
hairstyle.) Body-embedded surfaces keep material-name matching, so nothing regresses.

#### Colourways — `ClothingPalette` (base + tint code, instead of N×M variants)
Saving a full `OutfitItem` per colour explodes (7 element colours × {tunic, hood, leggings, boots} = 28
near-identical `.tres`). The **palette** system factors the colours OUT of the garment: a base garment keeps
its geometry + dye-role map, and a reusable `ClothingPalette` ("tint code") supplies the Main/Alt/Accent
colours + finish. The worn item is **(base_id + palette_id)**, so 7 palettes + 4 bases = 11 resources cover
all 28 looks, and any new base instantly gets every colour.

- **`ClothingPalette`** (`plugin_api/character/`, mod-loadable via `palettes.json`) — `main`/`alt`/`accent`
  colours + optional per-role `finish`. `ClothingPaletteRegistry` scans `res://shared/data/clothing_palettes/`;
  8 element presets ship (Fire / Ice / Storm / Earth / Hex / Shadow / Water / Sanguine).
- **Equip resolution** — the worn palette rides a parallel dict (`CharacterDef.loadout_palettes` /
  `EquipmentMgr` palette-per-slot), NOT a compound id. `HumanoidOutfit.apply(palette_by_item)` recolours each
  garment at its existing seam: `ClothingDyer.palette_material_maps(meshes, palette.colours, palette.finish,
  base_roles)` builds the surfaces from the base's role map (explicit, or auto by material name), so no
  per-colour `.tres`. Empty = the garment's own default look (fully backward-compatible).
- **Authoring** — the Character Creator's clothing tab gets a `◀ colourway ▶` scroller per dyeable slot
  (mirrors the card art-theme scroller); the Clothing Editor's **Save Palette** button exports the current
  Main/Alt/Accent + finish as a new `ClothingPalette`. (Existing baked colour variants still work as-is; load
  one in the editor and hit Save Palette to convert it into a reusable colourway.)

#### Multi-region texture tint — `garment_tint.gdshader`
A flat dye MULTIPLIES one colour over the texture, so a black trim stays black and stripes can't be driven
independently. The **`garment_tint`** shader (`shared/3d/`, toon-lit) instead recolours texture REGIONS by
the palette's Main/Alt/Accent, keeping the folds/weave as shading. A garment opts in via a per-surface tint
recipe stored in `material_maps.dye.tint` ({ mode + params }); `ClothingDyer._styled` then builds a
`ShaderMaterial` (carrying the base albedo + normal) instead of the flat duplicate. Three modes:
- **luminance** (zero authoring) — split the texture by brightness: light → Main, dark → Alt, mid → Accent.
  A white-cloth + black-trim texture recolours cloth and trim independently with no new art.
- **mask** — an authored `<garment>__tintmask.png` (R/G/B = Main/Alt/Accent weight) for precise zones
  (stripes, logos); the editor auto-detects the sibling file or takes an explicit path.
- **stripes** — procedural stripes (count / axis / width / 2–3 roles), no texture needed.
The recipe lives on the BASE garment, so every palette automatically drives the multi-region recolour; the
Clothing Editor's **Texture Tint** section authors the mode + params with live preview.

### Modder docs
`docs/modding/making_an_outfit.md` is the third-party guide (base-pose alignment, slot/hide declaration,
AUTOFIT vs SHIPS_MORPHS, running the tool, dye variants, troubleshooting). Tests: `tools/character_phase2_test.gd`
(region clip, blendshape preservation, inward offset, outfit metadata, baked-channel detection).

### Sourcing CC0 MakeHuman wardrobe assets (bulk content for the creator)
The auto-fit pipeline above takes any cloth/hair GLB; this is the **acquisition front-end** that fills it
from the **CC0 MakeHuman community asset packs** (hair, eyebrows, clothes). Three author-time tools under
`tools/blender/`, chained by `import_makehuman_assets.sh` (run from the repo root; `BLENDER` env override):

1. **`fetch_makehuman_assets.py`** (pure Python) — downloads each pack's CC0-only zip
   (`https://files.makehumancommunity.org/asset_packs/<pack>/<pack>_cc0.zip`) into the **gitignored**
   `tools/blender/mh_assets_staging/`, re-asserts `license == CC0` per asset (skips any CC-BY/other that
   slip in), and writes `manifest.json` (id, pack, asset_type, slot/hide hint, author, source). `--list`
   shows the known packs; `--packs a,b` restricts the set.
2. **`mhclo_to_glb.py`** (headless Blender + MPFB) — for each staged `.mhclo`: `HumanService.create_human()`
   → `HumanService.add_mhclo_asset(path, basemesh, asset_type=…)` to fit the garment on a neutral human,
   then applies the **same human→body transform** `build_body_v1_base.fit_mesh_to_donor` uses (uniform
   scale to `body_v1`'s height ×`body_v1_morph_scale`, then centre/feet align) so the exported plain GLB
   overlaps `body_v1` exactly. Weights/rig are dropped (autofit re-transfers). Per-asset try/except;
   writes `_converted/convert_report.json`.
3. **`wardrobe_register.py`** (Python; subprocess-launches Blender for `autofit_outfit.py` per asset) —
   runs the §11 auto-fit, then emits the **registration resources** under an `mh_` id namespace:
   - **hair / eyebrows** → conformed glb in `shared/3d/bodies/hair_fitted/mh_<id>.glb` + a **`CosmeticItem`**
     `.tres` in `shared/data/cosmetics/` (`category` = `hair`/`brow`).
   - **clothes** → `OutfitItem` glb+`.tres` in `shared/data/outfits/items/` (by autofit) + an
     **`OutfitDefinition`** `.tres` in `shared/data/outfits/` so the Clothing tab lists it.
   - provenance → committed `shared/data/CREDITS_makehuman.json` (every asset's CC0 license + source).

Registration is **data-driven**: `CosmeticsCatalog._static_init()` (`ff27/scripts/cosmetics_catalog.gd`)
folds every `CosmeticItem` under `shared/data/cosmetics/` into its `HAIR`/`BROWS` lists on top of the
built-in seed (stable ids win), and `OutfitRegistry._scan_core()` already picks up the new
`OutfitDefinition`s — so a new asset needs **no code edit**, only a re-run of Godot's import. Only the
conformed GLBs + `.tres` are committed; the raw `.mhclo`/zip staging stays gitignored. See the
`makehuman-asset-acquisition` project note for the MPFB API + scale details.

## 12. Phase 3 — head/face split + portraits

Isolates the head so faces can be authored, swapped, and morphed independently of the body, and renders
portraits for the card / inventory UI — cashing in the Phase-0 PORTRAIT INVARIANT (`face` + `skin` alone).

### face_v1 + neck_seam_v1 (frozen contracts)
`CharacterStandard` adds `FACE_VERSION = "face_v1"` (the head topology) and `NECK_SEAM_VERSION =
"neck_seam_v1"` (the weld). The seam sits at the top of the `Neck` bone (rig-derived, scale-correct); the
head's neck-bottom ring and the body's neck-top ring share identical positions + UVs + normals + one skin-
texture region. `split_head.py` carves BOTH meshes from one source so the shared ring is bit-identical →
seam continuity is **baked**, the runtime just attaches (no per-frame cost). A head and a body mix freely
when both target body_v1 / face_v1 / skeleton_v1 / neck_seam_v1.

### Split tool — `tools/blender/split_head.py`
Headless `bpy` + `bmesh`. Splits the base along the `region.head` / body boundary (majority-vote per
triangle) into `body_v1.glb` (neck-down, keeps body.* shape keys + region tags) and `face_v1.glb` (head,
keeps face.* shape keys), sharing the seam ring. Emits `snapshots/neck_seam_v1.json` (ordered ring positions
+ UVs) — the contract `NeckSeam` validates a modded head against. Deterministic.

### Morph routing — `HumanoidBodyShape` + `MORPH_NS_META`
The head mesh is tagged `morph_ns = "face"` and the body mesh `"body"`; `HumanoidBodyShape` then applies only
face.* blendshapes to the head and only body.* to the body (untagged meshes take everything — back-compat).
`MorphRegistry.namespace_of_blend_shape()` maps a blendshape name → its channel namespace. This enforces the
hard constraint: face.* move only the head, body.* only the body. (Facial gender currently comes from face.*
channels only; coupling the body.gender macro onto the head is a documented future option.)

### Weld — `HumanoidHead` + `CharacterAssembler`
`HumanoidHead.attach()` reskins face_v1 onto the body skeleton by bone name (reusing `HumanoidCosmetics`,
preserving the head's blendshapes), tags head + body meshes, and returns whether it welded. `assemble()`
welds the head before the morph pass; when welded it folds `BodyRegion.HEAD` into the hide mask
(`_base_hide()`) so a non-split/full body's built-in head is clipped (a no-op on the shipped neck-down body).
`NeckSeam.seam_y()` derives the seam plane from the rig; `NeckSeam.rings_match()` / `validate_against_contract()`
are the modder-interop weldability checks.

### Portraits — `PortraitRenderer` (implements `IFacePortrait`)
A `Node` owning its own `SubViewport` + `World3D`, so overworld animation can't bleed in. It builds a face_v1
head in a fixed neutral pose, applies `face` morphs (head tagged "face") + `skin` (hair/tint), frames a
portrait camera (fov 24, soft upper-front-left key + grey ambient, transparent bg, shadows off), and renders
ONCE to a `ViewportTexture` for a card/inventory `TextureRect`. It takes `CharacterDefinition.portrait_inputs()`
(`face` + `skin`) ALONE — never the body/equipment. `set_retro()` lowers the render to `RETRO_PORTRAIT_HEIGHT`
(128, a higher floor than the full-screen body) and the consumer applies `retro_post` to the displaying rect.

### Modder docs + tests
`docs/modding/making_a_head.md` (head authoring + seam contract). Tests: `tools/character_phase3_test.gd`
(version contracts, namespace helpers, morph routing head↔body, seam-ring comparator, rig-derived seam plane).

## 13. Phase 4 — tattoo painting layer (final phase)

A paint-anywhere tattoo system composited in the skin shader, with the resolution-independent stroke list as
the canonical form. Texture-space (not Godot `Decal` nodes), so tattoos ride morphs + animation for free.

### Canonical form + shader composite
`TattooDesign` (the Phase-0 stroke list: brush / uv_path / size / colour / layer / blend_mode +
target_body_version) is the source of truth; the baked texture is always derived. `skin_tattoo.gdshader`
(toon, matching the body) composites `mix(skin, ink.rgb, ink.a)` over skin albedo, with optional raised-ink
NORMAL_MAP (gated by ink alpha) and an ink-sheen specular lobe. `HumanoidSkin` (shared/3d) swaps the body +
head skin surfaces to this material, carrying the current skin tint + imported texture, and restores on clear.

### Brush painter — `TattooPainter`
Raycasts camera → skin mesh (Möller–Trumbore on the rest mesh, painted in the neutral pose), resolves the UV
at the **nearest** hit (so you can't paint through to the far side — occlusion), and appends a stroke. The
three hard parts: **seam bleed** is handled by the baker's dilation; **occlusion** by nearest-hit; **symmetry**
by mirroring the UV path across u=0.5 (or v) into a twin stroke, toggleable. `undo()` pops the last commit
(1 stroke, or 2 with symmetry).

### Baker — `TattooBaker`
Stamps each ordered stroke's brush footprint along its UV path (pen/marker/spray/stamp), composites per blend
mode (normal/multiply/add/overlay/erase), then **DILATES** painted pixels past UV-island edges so seams show
no gap. Resolution-independent: `resolution_for_profile()` → 2048 native / 256 retro from the SAME stroke
list. `bake()` is cached by (design, resolution) so a repaint or profile switch re-bakes once, never per frame.

**Performance / threading.** The raster works on the Image's **raw RGBA8 byte buffer** (`PackedByteArray`
indexing), not per-pixel `get_pixel`/`set_pixel` — the per-call overhead of the latter is what used to make a
paint stroke freeze the game for seconds. The byte raster is **pure** (no scene tree / GPU): `bake_strokes()`
/ `bake_bytes()` / `stamp_stroke_bytes()` return a `PackedByteArray` and so run on a **`JobSystem` worker
thread**; `bytes_to_texture()` / `bytes_into_texture()` turn the result into an `ImageTexture` and MUST run on
the main thread. The Character Creator paints with this split: a **live low-res preview** (512²) is stamped
on the main thread each drag motion (the in-progress stroke over the committed base, via `stamp_stroke_bytes`
+ in-place `ImageTexture.update`), and the **full-res 2048 bake** runs in the background on stroke-commit,
swapping in when ready (a generation token drops a stale bake superseded by a newer stroke). A GPU bake is a
future optimisation that doesn't change the stroke-list contract.

### Cross-seam continuity
One tattoo texture covers BOTH body_v1 and face_v1 (shared UV atlas; the Phase-3 neck_seam_v1 ring has shared
UVs), so a stroke crossing the seam lands on contiguous UV and `HumanoidSkin` composites the same texture on
both meshes — continuous by construction.

### Integration
`CharacterAssembler` bakes + composites the def's tattoo after the morph pass (`_apply_tattoo`, re-run on
`reapply_skin` and `repaint_tattoo()`), at `set_tattoo_resolution()`. `PortraitRenderer` bakes the FACE tattoo
onto the head (portrait_inputs now carries `tattoo`), so face tattoos appear in portraits. The creator's
**TATTOO** paint-mode section (brush / ink / size / symmetry / undo / clear) drives a `TattooPainter` on the
live preview and re-bakes via `_repaint_tattoo`; the design persists into `CharacterDefinition.tattoo` via
`CharacterDefinitionBridge` and exports as a shareable `.tres`.

### Modder docs + tests
`docs/modding/making_a_tattoo.md`. Tests: `tools/character_phase4_test.gd` (bake stamp/blend/dilation/cache,
per-profile resolution, raycast UV + occlusion, symmetry mirror, undo, `.tres` round-trip pixel-identical).
