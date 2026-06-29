# FINDINGS_combat_routing.md
## Phase 1E — Combat Damage Routing Discovery

**Date:** 2026-06-28
**Branch:** island-infinite-ocean
**Scope:** Step 0 read-only classification audit for `_do_hit_scan()` bucket routing.

---

## Three-Bucket Classification

### Bucket 1 — Enemy / combatant (→ `combat_damage`)

**Discriminator:** `col.has_method("apply_damage")` AND `not (col is HarvestableStructure)`

**Evidence:**
- `TargetDummy` (`ff27/scripts/target_dummy.gd:93`) implements `func apply_damage(amount: int, _source: Node = null)` and is a `CharacterBody3D`, NOT a `HarvestableStructure`.
- No other overworld combatant implements `apply_damage` yet; TargetDummy is the current stand-in.
- `HarvestableStructure` (`ff27/scripts/harvesting/harvestable_structure.gd:378`) also implements `apply_damage()`, so `not (col is HarvestableStructure)` is required to exclude scripted harvestables from this bucket.

### Bucket 2 — WOOD harvestable (→ `harvest_amount`, chop_power formula)

Two sub-paths both covered by the same amount:

**Path A — Scattered GLB nodes (plain mesh, WorldHarvest.is_harvestable returns true):**
- `WorldHarvest.is_harvestable(col)` returns true for nodes carrying `SceneAssetRegistry.HARVEST_KIND_META` (`world_harvest.gd:62–65`).
- Wood discriminator: `col.get_meta(SceneAssetRegistry.HARVEST_KIND_META, &"") == SceneAssetRegistry.HARVEST_WOOD` (== `&"wood"`).
- `SceneAssetRegistry.HARVEST_WOOD = &"wood"` (`scene_asset_registry.gd:97`).
- All tree/palm/bush ASSETS entries carry `harvest: HARVEST_WOOD` (`scene_asset_registry.gd:220–277`); all rock entries carry `harvest: HARVEST_STONE`.
- ChunkManager stamps HARVEST_KIND_META at scatter-spawn (`chunk_manager.gd:813`); WorldBuilder at hand-placement (`world_builder.gd:928`).
- These scattered nodes do NOT have `apply_damage()` — they are plain GLB scene instances.

**Path B — Scripted wood nodes (TreeHarvestable, BushHarvestable — extend HarvestableStructure):**
- `TreeHarvestable extends HarvestableStructure` (`tree_harvestable.gd:14–15`).
- `BushHarvestable extends HarvestableStructure` (`bush_harvestable.gd:5–6`).
- Both implement `apply_damage()` via the parent.
- When spawned via ChunkManager or WorldBuilder, HARVEST_KIND_META is stamped with `&"wood"` (same stamping path as Path A — `chunk_manager.gd:813`, `world_builder.gd:928`).
- Discriminator for Path B wood: `col is HarvestableStructure` AND `col.get_meta(SceneAssetRegistry.HARVEST_KIND_META, &"") == SceneAssetRegistry.HARVEST_WOOD`.

### Bucket 3 — Other-material harvestable / stone (→ flat `_damage`, unchanged)

**Discriminator:**
- Path A: `WorldHarvest.is_harvestable(col)` AND kind != `&"wood"`.
- Path B: `col is HarvestableStructure` AND kind != `&"wood"`.

**Evidence:**
- `RockHarvestable extends HarvestableStructure` (`rock_harvestable.gd:7–8`) — carries `HARVEST_STONE` meta when spawned.
- `OreVeinHarvestable extends RockHarvestable` (`ore_vein_harvestable.gd:8–9`) — also carries `HARVEST_STONE`.
- All rock entries in the ASSETS table carry `harvest: HARVEST_STONE` (`scene_asset_registry.gd:241–259`).
- BushHarvestable carries `HARVEST_WOOD` (correctly lands in Bucket 2).

---

## HARD-STOP DECISION: PROCEED

The discriminator is airtight:
1. `col is HarvestableStructure` cleanly separates scripted harvestables from enemies (TargetDummy is a CharacterBody3D, not a HarvestableStructure).
2. `col.get_meta(SceneAssetRegistry.HARVEST_KIND_META, &"") == SceneAssetRegistry.HARVEST_WOOD` cleanly separates wood from stone in BOTH paths.
3. No ambiguity: HARVEST_KIND_META is always `&"wood"` XOR `&"stone"` — no third value exists in the ASSETS table.

---

## Routing Logic (as implemented)

```
for each collider col:
  if col.has_method("apply_damage"):
    if col is HarvestableStructure:
      var kind = col.get_meta(HARVEST_KIND_META, &"")
      if kind == HARVEST_WOOD:   → apply_damage(harvest_amount)   # wood bucket
      else:                      → apply_damage(_damage)          # stone/other bucket
    else:
      → apply_damage(combat_damage)                               # enemy bucket
  elif WorldHarvest.is_harvestable(col):
    var kind = col.get_meta(HARVEST_KIND_META, &"")
    if kind == HARVEST_WOOD:     → WorldHarvest.chop(harvest_amount)  # wood bucket (Path A)
    else:                        → WorldHarvest.chop(_damage)         # stone/other (Path A)
```

---

## File:Line Evidence Summary

| Fact | File:Line |
|------|-----------|
| `SceneAssetRegistry.HARVEST_WOOD = &"wood"` | `ff27/scripts/scene_asset_registry.gd:97` |
| `SceneAssetRegistry.HARVEST_STONE = &"stone"` | `ff27/scripts/scene_asset_registry.gd:98` |
| `SceneAssetRegistry.HARVEST_KIND_META = &"harvest_kind"` | `ff27/scripts/scene_asset_registry.gd:102` |
| All tree/palm entries have `harvest: HARVEST_WOOD` | `ff27/scripts/scene_asset_registry.gd:220–237` |
| All rock entries have `harvest: HARVEST_STONE` | `ff27/scripts/scene_asset_registry.gd:241–259` |
| Bush entries have `harvest: HARVEST_WOOD` | `ff27/scripts/scene_asset_registry.gd:272–277` |
| ChunkManager stamps HARVEST_KIND_META at scatter-spawn | `ff27/scripts/chunk_manager.gd:813` |
| WorldBuilder stamps HARVEST_KIND_META at hand-placement | `ff27/scripts/world_builder.gd:928` |
| `WorldHarvest.is_harvestable` checks for HARVEST_KIND_META presence | `ff27/scripts/harvesting/world_harvest.gd:62–65` |
| `HarvestableStructure.apply_damage()` (path B seam) | `ff27/scripts/harvesting/harvestable_structure.gd:378` |
| `TreeHarvestable extends HarvestableStructure` | `ff27/scripts/harvesting/tree_harvestable.gd:14–15` |
| `BushHarvestable extends HarvestableStructure` | `ff27/scripts/harvesting/bush_harvestable.gd:5–6` |
| `RockHarvestable extends HarvestableStructure` | `ff27/scripts/harvesting/rock_harvestable.gd:7–8` |
| `OreVeinHarvestable extends RockHarvestable` | `ff27/scripts/harvesting/ore_vein_harvestable.gd:8–9` |
| `TargetDummy.apply_damage()` — NOT a HarvestableStructure | `ff27/scripts/target_dummy.gd:93` |
