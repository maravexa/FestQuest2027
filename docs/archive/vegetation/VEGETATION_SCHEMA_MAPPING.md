# Vegetation Schema Mapping & Audit (Phase 1 — READ-ONLY)

> Proves the inert `VegetationSpecies` / `VegetationProfile` schema (Phase 1) can represent today's
> hardcoded vegetation data, and surfaces every gap — **without editing the source data**. The
> authoritative source is `SceneAssetRegistry.ASSETS` (`ff27/scripts/scene_asset_registry.gd`) and
> `ZoneProfiles` (`ff27/scripts/zone_profiles.gd`); the exhaustive per-id list should be regenerated
> directly from those at Phase-2 migration time. Counts here are from the Phase-0 read
> (`docs/VEGETATION_DISCOVERY_FINDINGS.md`): **~86 vegetation entries** of **~219 total** `ASSETS`.

**Serialization ownership (boundary that must hold):** `VegetationSpecies` and `VegetationProfile`
are **content/asset data** — authored to `.tres`, persisted indefinitely, and **NEVER save data**.
`FF27SaveManager` must never touch them. This is the same boundary as `shared/art/art_focus.gd:1-4`
("It is NOT save data — SaveManager never touches it"). The save chain (decision 3: world seed +
in-game day + sparse touched-instance diff) is a **separate** Phase-2+ concern.

**File placement (Phase 1):** schemas in `ff27/types/` (with `biome_profile.gd`, `terrain_gen_profile.gd`);
data `.tres` in `ff27/data/vegetation/` (with `build_layout.tres`); smoke test in `ff27/dev/`.

---

## 1. Coverage table (vegetation `ASSETS` → proposed `VegetationSpecies`)

Variant families are collapsed to one species (members listed in `source_asset_ids`). Archetype per
the §5 layer defaults (species may override).

### Harvestable / plant species

| Layer | Proposed species | Archetype | Source `ASSETS` ids (count) | Notes |
|---|---|---|---|---|
| 0 TALL_TREES | `tree_oak` | TREE | tree_oak, _verdant, _shade, _amber (4) | collapse → 1 GLB + tint; **example authored** |
| 0 | `tree_pine` | TREE | tree_pine, _verdant, _shade, _amber (4) | collapse |
| 0 | `tree_willow` | TREE | tree_willow, _verdant, _shade, _amber (4) | collapse |
| 0 | `palm_tree` | TREE | palm_tree (1) | island; `keep_overlay` coconuts |
| 1 FRUIT_TREES | 10 fruit species | SHRUB | fruit_tree_apple, _frostplum, _bogfig, _cactus, _plum, _peach, _pear, _cherry, _orange, _mango (10) | `keep_overlay` fruit; many reuse tree/bush GLBs (GLB gap, see registry) |
| 2 BUSHES | `bush_plain` | SHRUB | bush_plain, _verdant, _shade, _amber (4) | collapse |
| 2 | `bush_thorn` | SHRUB | bush_thorn, _verdant, _shade, _amber (4) | collapse |
| 2 | 4 berry species | SHRUB | bush_blueberry, bush_blackberry, bush_redberry, bush_purpleberry (4) | `keep_overlay` Berries; `bush_redberry` **example authored** |
| 3 HERBS | 9 herb species | CLUMP | herb_wintermint, _sagebrush, _marshroot, _mint, _thyme, _rosemary, _onion, _leeks, _basil (9) | gathered |
| 3 | desert flora | CLUMP | desert_aloe, desert_bromeliad (2) | decorative (no harvest) |
| 4 FLOWERS | 10 flower species | CLUMP | flower_frostbloom, _imperial_poppy, _marsh_orchid, _highland_marigold, _crackweed_bloom, _goldcup, _violet_bell, _coral_aster, _azure_star, _crimson_rose (10) | no harvest |
| 4 | desert blooms | CLUMP | desert_lily, desert_marigold (2) | no harvest |
| 5 VINES | `vine` | VINE | vine (`VINE_SPECIES`) (1) | **out of scope this phase** — existing `vine_link` MultiMesh system; no example authored |
| 6 GRASS | 2 grass species | CLUMP | grass_tuft_meadow, grass_tuft_marsh (2) | `grass_tuft_meadow` **example authored** |
| 7 FUNGUS | 5 mushroom species | CLUMP | mushroom_frostcap, _imperial_toadstool, _bog_glowshroom, _scrapcap, _concrete_morel (5) | gathered |
| 8 MINERALS | rock + 5 ore + 8 gem | **N/A (special)** | rock, rock_ore_{iron,copper,tin,silver,gold}, rock_gem_{quartz,amethyst,onyx,emerald,ruby,sapphire,opal,diamond} (14) | non-plant; mined (`HARVEST_STONE`), procedurally meshed (RockMeshBuilder); does not fit the 4 plant archetypes — see §2 / open question |
| 9 AQUATIC | reed, cattail | CLUMP | reed, cattail (2) | procedurally meshed (AquaticMeshBuilder), not GLB |

**Representability:** every plant/natural entry maps cleanly to a `VegetationSpecies` **except**
minerals (layer 8), which are non-plant and special — see the field-mapping `NO HOME` rows in §2.

### Decorative / non-plant scatter — EXCLUDED this phase (not `VegetationSpecies`)

| Group | Example ids | Why excluded |
|---|---|---|
| Deco/dead trees | deco_tree_birch, _maple, _pine_cluster, _pine_tall, _cluster, _dead (×5), _dead_cluster (×2) | cosmetic silhouettes, not harvestable species |
| Deco rocks | rock_cluster, rock_medium_2, rock_medium_3 | cosmetic; non-plant |
| Ground-cover deco | deco_clover, deco_plant_big (×2), deco_grass_wispy (×2) | candidate **CLUMP-decorative** later; no harvest, omitted from the example set |
| Path stones / pebbles | deco_path_* (6), deco_pebble_* (11) | non-plant hardscape; use `model_size`, not a plant archetype |

---

## 2. Field-mapping table (`ASSETS` field → `VegetationSpecies` home)

| `ASSETS` field | `VegetationSpecies` home | Note |
|---|---|---|
| `id` | `id` | |
| `name` | `display_name` | |
| `scale` | `base_scale` | |
| `harvest` | `harvest_kind` | e.g. `&"wood"`, `&"stone"` |
| `subtype` | `subtype` | e.g. `&"vegetation"` |
| `model` | `stage_meshes` (mature entry) | TREE adds a stage-0 sapling (see §4) |
| `model_height` | `model_height` | |
| `model_keep_overlay` (bool) | `keep_overlay` (Array) | bool `true` ⇒ the standard kept containers, e.g. `[&"Berries"]` (ModelMeshBuilder.KEEP_CONTAINERS) |
| `yield_item` | `yield_item` | minerals only today |
| `mineral_color` | `tint_palette` (single colour) | minerals only |
| **`scene`** | **NO HOME** | the active-tier harvest `.tscn` (StaticBody3D + harvest script). In the target arch this is instantiated by the **Phase-2 promotion** step, not stored on the dormant species. **Open question:** add an `active_scene: String` field, or resolve by convention (`id` → `res://ff27/scenes/props/<id>.tscn`)? |
| **`rock_mesh`** | **NO HOME** | RockMeshBuilder flag (minerals/special) — outside the 4 plant archetypes |
| **`gem_cut`** | **NO HOME** | RockMeshBuilder gem flag (minerals/special) |
| **`aquatic_mesh`** | **NO HOME** | AquaticMeshBuilder flag (reed/cattail are built procedurally, not GLB) |
| **`aquatic_kind`** | **NO HOME** | AquaticMeshBuilder reed/cattail discriminator |
| **`model_size`** | **NO HOME** | only on flat decorative props (path stones, pebbles) — all excluded non-veg |
| **`pin_offset`** | **NO HOME** | only on portals — non-veg, N/A |

**Verdict:** all *plant* fields have a home. The `NO HOME` rows are (a) `scene` — a genuine Phase-2
design decision (active-scene resolution), and (b) the procedural-builder flags for the **non-plant /
special** layers (minerals, aquatic) and excluded decorative props. The schema models the four
**plant** archetypes; minerals/aquatic procedural meshing is intentionally not a `VegetationSpecies`
concern this phase.

---

## 3. GLB-variant collapse (decision 1: one GLB + per-instance tint)

| Family | Variant entries | → species | Entries eliminated | Distinct GLBs today |
|---|---|---|---|---|
| Oak | tree_oak (+verdant, shade, amber) | `tree_oak` | 3 | 4 (Tree.glb, Tree-QVOop92WmG.glb, Tree-aVOxaHRPWe.glb, Tree-qZtx0AHhcy.glb) → 1 |
| Pine | tree_pine (+3) | `tree_pine` | 3 | 4 (Pine.glb + 3) → 1 |
| Willow | tree_willow (+3) | `tree_willow` | 3 | 4 (Twisted Tree.glb + 3) → 1 |
| Bush (plain) | bush_plain (+3) | `bush_plain` | 3 | **degenerate** — 4 entries share only Bush.glb / Bushes.glb |
| Bush (thorn) | bush_thorn (+3) | `bush_thorn` | 3 | **degenerate** — same 2 GLBs |

**Totals:** 20 variant entries → **5 species** = **15 registry entries eliminated**. Tree GLB files
removable: **~9** (3 per oak/pine/willow). Bush variants are degenerate (8 entries already share just
`Bush.glb` + `Bushes.glb`), so collapsing them removes redundant **entries**, not GLB files.

> **Caveat (flagged):** the per-variant difference is baked into GLB **art** — there is **no colour
> field in the registry**. So the `tint_palette` colours that replace the variants must be
> **art-directed**; the placeholders in `tree_oak.tres` are illustrative, not extracted. Whether one
> GLB + tint reproduces the authored verdant/shade/amber looks is an open art question (§ open
> questions).

---

## 4. Sapling-mesh gap (decision 1: TREE = [sapling, mature])

No sapling / young-tree GLB exists anywhere in `ff27/assets/terrain/` (84 GLBs scanned, Phase 0).
TREE-archetype **canopy** species therefore need a stage-0 mesh authored:

| TREE species | Stage-0 (sapling) | Stage-1 (mature) |
|---|---|---|
| `tree_oak` | **MISSING — to author** | Tree.glb |
| `tree_pine` | **MISSING — to author** | Pine.glb |
| `tree_willow` | **MISSING — to author** | Twisted Tree.glb |
| `palm_tree` | **MISSING — to author** | (palm GLB / overlay) |

**Sapling GLBs to author: 4.** Example `tree_oak.tres` ships **single-stage** (mature only) with
`growth_stage_thresholds` empty until the sapling exists. Fruit trees are mapped to **SHRUB** (§5),
so they are **excluded** from this gap (no structural stages).

---

## 5. Layer → default archetype

| Layer (`ZoneProfiles.LAYER_*`) | Default `Archetype` | Note |
|---|---|---|
| 0 TALL_TREES | **TREE** | fell + 2 structural stages |
| 1 FRUIT_TREES | **SHRUB** | "short fruit trees, harvested like bushes" — trim, no fell. *Structurally small trees → tension noted* |
| 2 BUSHES | **SHRUB** | |
| 3 HERBS | **CLUMP** | |
| 4 FLOWERS | **CLUMP** | |
| 5 VINES | **VINE** | existing `vine_link` MultiMesh system |
| 6 GRASS | **CLUMP** | |
| 7 FUNGUS | **CLUMP** | |
| 8 MINERALS | **N/A (special)** | non-plant; mined; doesn't map to the 4 plant archetypes — flagged |
| 9 AQUATIC | **CLUMP** | reeds/cattails built procedurally (AquaticMeshBuilder) |

**7-vs-10 layer mismatch (OPEN ITEM — not reconciled here):** the design's "7 permaculture layers"
do not line up 1:1 with the 10 code `LAYER_*` consts. The code splits out `FLOWERS` (4) separately,
adds `MINERALS` (8, non-biological), and treats `VINES` (5) as attach-on rather than ground-rooted.
The CLUMP definition ("grass, herbs, flowers, fungi") cleanly absorbs layers 3/4/6/7; aquatic (9) is
assigned CLUMP by analogy. Reconciliation is a Phase-2 design decision, deliberately deferred.

---

## 6. GL-Compatibility MultiMesh per-instance colour — smoke test

**Scene:** `ff27/dev/veg_mm_color_smoketest.tscn` (+ `veg_mm_color_smoketest.gd`). Throwaway, inert,
no autoload deps.

**How to run**
1. Open `ff27/dev/veg_mm_color_smoketest.tscn` in the Godot 4.6 editor (Compatibility renderer / OpenGL 3.3).
2. Run the current scene (**F6**).
3. Three labelled 8×8 grids (A, B, C) appear side by side — 64 boxes each, coloured by a hue ramp.

**Pass / fail** (the developer confirms — the script asserts nothing)
- **PASS** for a block: its 64 boxes show 64 **distinct** colours (a smooth rainbow ramp).
- **FAIL** for a block: every box the same colour, all-white, or all-black.

| Block | Strategy | MultiMesh flag | Per-instance call |
|---|---|---|---|
| **A** | `StandardMaterial3D`, `vertex_color_use_as_albedo=true` (unshaded) | `use_colors=true` | `set_instance_color()` |
| **B** | `ShaderMaterial`, `ALBEDO = COLOR.rgb` (unshaded) | `use_colors=true` | `set_instance_color()` |
| **C** | `ShaderMaterial`, `ALBEDO = INSTANCE_CUSTOM.rgb` (via varying) | `use_custom_data=true` | `set_instance_custom_data()` |

**Static prediction (PREDICTION — to be confirmed by running; not a verified result):**
- **A — likely PASS.** `StandardMaterial3D` vertex-colour-as-albedo + `use_colors` is the documented
  per-instance colour path and is generally supported on the Compatibility backend.
- **B — likely PASS.** With `use_colors=true`, the per-instance colour flows into `COLOR`, so
  `ALBEDO = COLOR.rgb` should read it.
- **C — UNCERTAIN; the one to watch.** `INSTANCE_CUSTOM` + `use_custom_data` under the GL-Compatibility
  backend is the unproven bit (Compatibility historically lags the Forward+ renderer on instance
  custom data). If any block fails, expect it to be C.

**Decision for Phase 2:** use whichever of A/B passes as the tint strategy (A is the least-code path);
rely on C's `INSTANCE_CUSTOM` channel only if it passes (it would otherwise be a free extra vec4 for
per-instance growth/wind params).

---

## 7. Constraints carried to Phase 2

1. **`.tres` export safety.** In exported builds, `.tres` ship as binary with `.tres.remap` stubs, and
   raw `DirAccess` directory scans of `.tres` break unless handled. Precedent + warning:
   `docs/games/festquest-overworld/script-forge.md:101-103` — `SnippetDatabase` directory-scans and "handles
   `.tres.remap`; add a path manifest if a packed build ever ships." So when Phase-2 consumers start
   **loading** `VegetationSpecies`/`VegetationProfile` from `ff27/data/vegetation/`, they must either
   `load()` by known/manifested path or replicate a `.remap`-aware scan, branching on
   `OS.has_feature("editor")`. (Phase 1 ships zero loaders, so this is inert today.)
2. **Migration insertion point.** The live seam is `WorldBuilder._spawn_vegetation()` →
   `ModelMeshBuilder.dress(inst, entry)` (`world_builder.gd` ~:883). That `dress()` call is exactly
   where a species-driven mesh/tint pipeline replaces the per-variant GLB lookup.
3. **Active tier = existing harvest nodes.** The `harvesting/` family (`HarvestableStructure` base +
   `tree_harvestable`, `bush_harvestable`, `rock_harvestable`, `ore_vein_harvestable`) is the
   "active-intact" tier to promote *into* from the dormant MultiMesh buffer — extend, do not replace.
4. **Renderer budget.** Per CLAUDE.md, route mass spawns through `WorldBuilder.apply_distance_culling()`,
   tag with `ProfilerGroups.VEGETATION`, keep primitive tessellation explicit/low, and record
   Measure-Scene-Costs numbers on any PR that changes scene content. `VegetationProfile` centralises
   the LOD/density/shadow knobs for this.

---

## Open questions for Phase 2

1. **`active_scene` on the species?** `scene` has no schema home — decide whether promotion resolves
   the harvest scene by convention (`id` → `res://ff27/scenes/props/<id>.tscn`) or via a new field.
2. **Minerals & aquatic** don't fit the four plant archetypes (procedural builders; "N/A"). Give them
   a separate schema/path, or leave them on the legacy registry path?
3. **Tint palettes are unauthored** (no colour data in the registry today). Who art-directs each
   species' `tint_palette`, and does one GLB + tint reproduce the authored verdant/shade/amber looks?
