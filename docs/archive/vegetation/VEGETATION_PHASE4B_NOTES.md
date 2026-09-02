# Vegetation Phase 4b — Registry→Species Adapter (notes)

> Additive resolver + a backward-compatible schema field + a headless test + a coverage report.
> **No live-pipeline edits; inert** (only the test/coverage reference it; 4d wires it). Builds on the
> Phase-1 schema. Closes the long-standing `active_scene` gap that 4c (promotion) depends on.

## Files

| File | Role |
|---|---|
| `ff27/scripts/vegetation_species_adapter.gd` | `VegetationSpeciesAdapter` — override-aware resolver |
| `ff27/types/vegetation_species.gd` | `+ active_scene: String = ""` (the promotion prop scene) |
| `ff27/data/vegetation/{tree_oak,bush_redberry,grass_tuft_meadow}.tres` | set `active_scene` from source scene |
| `ff27/dev/veg_species_adapter_test.gd` | headless coverage/override/cache test |
| `docs/VEGETATION_SPECIES_COVERAGE.md` | per-asset coverage + stats |
| `docs/VEGETATION_PHASE4B_NOTES.md` | this doc |

## Resolver design — authored-then-synthesize

`resolve(asset_id) -> VegetationSpecies` (cached, **including nulls**):
1. **Authored override wins** — `ResourceLoader.exists("res://ff27/data/vegetation/<id>.tres")` → `load()` and
   return. (The 3 hand-authored species take precedence over synthesis.)
2. **Else synthesize** from `SceneAssetRegistry.get_entry(id)`:
   - Direct copies: `id`, `display_name`(←`name`), `subtype`, `base_scale`(←`scale`), `model_height`,
     `harvest_kind`(←`harvest`), `yield_item`.
   - `stage_meshes = [entry.model]` (single stage; aquatic has no `model` → empty).
   - `keep_overlay = [Berries]` when the registry's `model_keep_overlay` bool is `true`, else `[]`.
   - **`active_scene = entry.scene`** (the `Harvestable*` prop for promotion — the closed gap).
   - `layer` ← `ZoneProfiles` scan; `growth_archetype` ← `LAYER_ARCHETYPE[layer]`.
   - `source_asset_ids = [id]`; variety/growth fields left at null-safe defaults (empty growth ⇒ legacy
     `0.5*level`, single instance; empty `tint_palette` — no registry variant colour data).
3. **Out of scope → null + one-time warning** — no registry entry (e.g. `vine`), or a non-bufferable layer
   (5 vines / 8 minerals / -1 not-scattered). Never fabricated.

`resolve_all()` / `in_scope_ids()` enumerate the in-scope set; `layer_of()` exposes the inferred layer.

## Inference sources

- **Layer** — a one-time reverse index built from `ZoneProfiles.defaults()` (the base tables, **not**
  build-mode edits): `asset_id → layer`. Warns on the (none-found) smell of an asset under two layers.
- **Archetype** — `LAYER_ARCHETYPE` (`0,1→TREE`, `2→SHRUB`, `3,4,6,7,9→CLUMP`); layers 5/8 absent ⇒ out
  of scope. This is the 4b mapping; it **revises Phase-1's tentative FRUIT_TREES→SHRUB to FRUIT_TREES→TREE**
  (fruit trees carry a tree GLB). The change is recorded in `VEGETATION_SCHEMA_MAPPING.md`'s spirit and the
  coverage doc.

## `active_scene` closure

Phase-1 audit (`VEGETATION_SCHEMA_MAPPING.md` §2) flagged the registry `scene` field as having **no schema
home**. `VegetationSpecies.active_scene: String = ""` is that home: the interactive `Harvestable*` prop the
4c promotion step instantiates when the player nears a dormant instance (`""` = none/decorative). The field
defaults to `""`, so existing `.tres` keep loading unchanged (backward-compatible).

## Coverage (see `VEGETATION_SPECIES_COVERAGE.md`)

In-scope **66** (3 authored + 63 synthesized); excluded minerals 14, vine 1, build-only deco ~35; 0
multi-layer smells; **25** single-stage TREE species (sapling gap); 5 variant groups (~19 entries) flagged
as consolidation candidates (not consolidated blind — needs authored tint palettes).

## Autoload candidacy

The adapter is a `RefCounted` with per-instance caches (`_cache`, `_layer_of`). For 4d it is an **autoload
candidate** so the layer index + species cache build once per session and the cutover seam can resolve in
O(1). **Not registered as an autoload here** (inert phase) — 4d does that.

## Headless test

`godot --headless --script res://ff27/dev/veg_species_adapter_test.gd` → exit `0` / "PASS": full in-scope
coverage (non-null, bufferable layer, archetype matches, `active_scene` set, growth empty-but-valid),
authored-override precedence (`tree_oak` keeps its 4-colour palette), synthesized shape (single-stage, empty
palette), out-of-scope nulls (`rock`/`rock_ore_iron`/`vine`), and cache identity. Pure data — no rendering.

## Prerequisites for 4c (promotion)
1. **Dormant↔active registry** — a map from each cell-bucket handle (Phase 4a) to a promoted `Harvestable*`
   node, instantiated from `active_scene`; promotion removes the dormant instance and demotion re-appends to
   the **same** cell-bucket, without disturbing the swap-remove bijection.
2. **Aquatic mesh path** — `reed`/`cattail` synthesize with empty `stage_meshes`; 4d must source their mesh
   from `AquaticMeshBuilder.mesh_for()` rather than the GLB baker.
3. **Adapter as autoload** — register it (or an equivalent singleton) so resolution is shared across the
   spawn seam and the promotion loop.

## Open questions for 4c
1. Where the dormant↔active (handle→promoted-node) registry lives, and the pooling strategy for promoted
   `active_scene` props.
2. How promotion removes/re-appends within the **same** cell-bucket without breaking the Phase-4a
   swap-remove bijection (it relies on stable handles; promotion must coordinate with `remove`/`append`).
3. How the growth ticker routes events to **promoted** (live node) vs **dormant** (buffer + `update_transform`)
   instances of the same species.
