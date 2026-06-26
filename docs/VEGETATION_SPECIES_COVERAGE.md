# Vegetation Species Coverage (Phase 4b)

> Output of `VegetationSpeciesAdapter` over the in-scope vegetation assets. **Authored `.tres` wins**;
> otherwise the species is synthesized from the `SceneAssetRegistry` entry, with **layer** inferred from
> the `ZoneProfiles` default tables and **archetype** from the layer→archetype map. Source of truth =
> `SceneAssetRegistry.ASSETS` + `ZoneProfiles._build_default_profiles()` (read-only — never edited).

## Stats

| | Count |
|---|---|
| **In-scope** (scattered in a bufferable vegetation layer) | **66** |
| — Authored (`.tres` override) | 3 (`tree_oak`, `bush_redberry`, `grass_tuft_meadow`) |
| — Synthesized from registry | 63 |
| TREE-archetype single-stage (**sapling-mesh gap**) | 25 (layers 0+1) |
| **Excluded — minerals** (layer 8) | 14 |
| **Excluded — vines** (layer 5) | 1 (`vine`, no registry entry) |
| **Excluded — build-only deco** (not scattered) | ~35 |
| Multi-layer data smells | 0 (no asset appears under two layers) |

Layer→archetype (the 4b mapping; **FRUIT_TREES→TREE**, updating Phase-1's tentative SHRUB — fruit trees
carry a tree GLB, so TREE; they remain single-stage like canopy trees): `0,1→TREE`, `2→SHRUB`,
`3,4,6,7,9→CLUMP`. Layers `5` (vines) / `8` (minerals) absent ⇒ out of scope. No `subtype`-based override
is needed (every in-scope asset is `subtype = vegetation`).

## In-scope coverage (by layer)

`[A]` = authored override · all single-stage · `active_scene` = the registry `scene` (the `Harvestable*`
prop instantiated on promotion) · `keep_overlay = [Berries]` where the registry sets `model_keep_overlay`.

### Layer 0 — TALL_TREES → TREE (15)
`tree_oak`[A], `tree_oak_verdant`, `tree_oak_shade`, `tree_oak_amber`, `tree_pine`, `tree_pine_shade`,
`tree_pine_verdant`, `tree_willow`, `tree_willow_shade`, `tree_willow_verdant`, `tree_willow_amber`,
`palm_tree` (overlay), `deco_tree_birch`, `deco_tree_maple`, `deco_tree_dead` — *decorative trees, but
scattered in layer 0 → resolved as TREE (anomaly noted below).*

### Layer 1 — FRUIT_TREES → TREE (10)
`fruit_tree_apple`, `fruit_tree_frostplum`, `fruit_tree_bogfig`, `fruit_tree_cactus`, `fruit_tree_plum`,
`fruit_tree_peach`, `fruit_tree_pear`, `fruit_tree_cherry`, `fruit_tree_orange`, `fruit_tree_mango` — all
carry `model_keep_overlay` → `keep_overlay = [Berries]`.

### Layer 2 — BUSHES → SHRUB (11)
`bush_redberry`[A] (overlay), `bush_plain`, `bush_plain_shade`, `bush_plain_verdant`, `bush_plain_amber`,
`bush_thorn`, `bush_thorn_shade`, `bush_thorn_verdant`, `bush_thorn_amber`, `bush_blackberry` (overlay),
`bush_purpleberry` (overlay).

### Layer 3 — HERBS → CLUMP (11)
`herb_wintermint`, `herb_sagebrush`, `herb_rosemary`, `herb_thyme`, `herb_marshroot`, `herb_leeks`,
`herb_onion`, `herb_mint`, `herb_basil`, `desert_aloe`, `desert_bromeliad`.

### Layer 4 — FLOWERS → CLUMP (12)
`flower_frostbloom`, `flower_highland_marigold`, `flower_goldcup`, `flower_marsh_orchid`,
`flower_violet_bell`, `flower_imperial_poppy`, `flower_crimson_rose`, `flower_crackweed_bloom`,
`flower_azure_star`, `flower_coral_aster`, `desert_marigold`, `desert_lily`.

### Layer 6 — GRASS → CLUMP (2)
`grass_tuft_meadow`[A], `grass_tuft_marsh`.

### Layer 7 — FUNGUS → CLUMP (3)
`mushroom_frostcap`, `mushroom_scrapcap`, `mushroom_bog_glowshroom`.

### Layer 9 — AQUATIC → CLUMP (2)
`reed`, `cattail` — **`stage_meshes` is EMPTY** (no GLB; built procedurally by `AquaticMeshBuilder`).
`active_scene` = `reed.tscn`/`cattail.tscn` (decorative — no `Harvestable*` script). See anomaly below.

## Lists

- **Sapling-mesh gap (25):** every TREE-archetype species (layers 0 + 1) is single-stage — no stage-0
  sapling GLB exists. They ship `stage_meshes = [mature]`; a future sapling stage is additive.
- **Variant groups (consolidation candidates, kept 1:1 for now):** `tree_oak{,_verdant,_shade,_amber}`,
  `tree_pine{,_shade,_verdant}`, `tree_willow{,_shade,_verdant,_amber}`, `bush_plain{,_shade,_verdant,_amber}`,
  `bush_thorn{,_shade,_verdant,_amber}` — ~19 entries that one-GLB-plus-tint could collapse to 5 species.
  **Not consolidated blind:** consolidation trades draw-call/variety and needs authored tint palettes
  (no per-variant colour data exists in the registry) — defer to a deliberate art pass.
- **Fields with no registry source (left null-safe):** `tint_palette` (empty — no variant colour data),
  `hsv_jitter`/`scale_jitter`/`tilt_max_deg` (defaults), all `growth_*` arrays (empty ⇒ legacy `0.5*level`,
  single instance). `rotation_y_random` defaults `true`.
- **Anomalies:**
  - **Decorative trees scattered as vegetation** — `deco_tree_birch`/`_maple`/`_dead` appear in layer 0's
    tables, so they resolve as TREE despite being `deco_` art. Correct for buffering (they *are* scattered);
    flagged for awareness.
  - **Aquatic has no GLB** — `reed`/`cattail` synthesize with empty `stage_meshes`; the baker (Phase 2)
    returns null → fallback. 4d's aquatic path must source the mesh from `AquaticMeshBuilder.mesh_for()`
    (Phase-3 §3), not the GLB baker.
- **Unresolved in-scope assets:** none — every asset in a bufferable ZoneProfiles layer has a registry
  entry and resolves.

## Excluded (resolve → null, with a one-time warning)

- **Minerals (layer 8, 14):** `rock`, `rock_ore_{iron,copper,tin,silver,gold}`,
  `rock_gem_{quartz,amethyst,onyx,emerald,ruby,sapphire,opal,diamond}` — non-plant, `subtype = stone`, mined.
- **Vines (layer 5, 1):** `vine` (`VINE_SPECIES`) — no `SceneAssetRegistry` entry; built by `VineSystem`.
- **Build-only deco (~35):** `deco_pebble_*`, `deco_path_*`, `deco_clover`, `deco_plant_big*`,
  `deco_grass_wispy*`, `deco_tree_pine_cluster`/`_tall`/`_cluster`/`_dead_2..5`/`_dead_cluster*`,
  `deco_bush_flowering`/`_flower_cluster`, `deco_rock_*` — present in `ASSETS` but in **no** ZoneProfiles
  table → not scattered → `layer_of() = -1` → out of scope (hand-placed in build mode only).
