# Vegetation Phase 4c — Promotion / Demotion Lifecycle (notes)

> Additive lifecycle machinery + a headless logic test + a (deferred-visual) harness wire-up.
> **No live-pipeline wiring, no cutover, no save persistence.** The manager is driven by the harness/test
> only; nothing live calls it (4d wires it). Builds on the 4a cell-pool and the 4b adapter (`active_scene`),
> which this branch merges.

## Files

| File | Role |
|---|---|
| `ff27/scripts/vegetation_promotion_manager.gd` | `VegetationPromotionManager` (Node, inert) |
| `ff27/dev/veg_promotion_test.gd` | headless logic test (the correctness carrier this sprint) |
| `ff27/dev/veg_test_harvestable.gd` / `.tscn` | dev test-double prop (the common `interaction_started` signal) |
| `ff27/dev/veg_dormant_buffer_harness.gd` | `[P]` drives `update_active_set` (deferred-visual) |
| `docs/VEGETATION_PHASE4C_NOTES.md` | this doc |

## Task-0 confirmations

- **Pool ops composed** (Phase 4a): `append`/`remove`/`get_transform`/`get_tint`/`update_transform`,
  `cell_size`, cell-keyed handles. The manager never reimplements them.
- **Species + prop**: `adapter.resolve(asset_id).active_scene` is the `Harvestable*` scene to instance on
  promotion (4b).
- **Modified-detection** is uniform: every vegetation Harvestable emits **`interaction_started`** (on the
  `Interactable` base) the moment it is felled/harvested/picked. The manager connects it on promote and
  flips a `modified` flag — no per-type state polling, no private-field access.
- **`promotion_radius`** (Quality `35`, Performance `20`) `<<` `spatial_cell_size` (`96`), so promotion
  queries touch only the observer's cell + immediate neighbours.

## The unifying structure (Task 1)

`instance_meta: Dictionary[handle → { species_id, layer, growth_units, cell, clump_id }]` is the **single**
per-instance registry the growth ticker AND promotion both read (the Phase-3 §4 "parallel growable
registry"). `register_dormant`/`unregister` maintain it plus a `cell → [handles]` index so promotion scans
only near cells. (At 4d the cutover populates it at append time; here the harness/test do.)

## Promote / demote (Task 2)

- **`promote(handle)`** = read `get_transform`+`get_tint`+meta → **`pool.remove(handle)`** (Phase-4a
  swap-remove self-heals; other handles stay valid) → `unregister` → instance the `active_scene` prop
  (pooled, Task 3) at the world transform → add a `PromotedRecord` keyed by the **node**
  (`{ species_id, world_xform, tint, growth_units, stage, lod, cell, active_scene, modified }`) → connect
  `interaction_started`. Decorative species (no `active_scene`) return null and stay dormant.
- **`demote(node)`**: if **`modified`** → do NOT re-append (the pristine buffer never re-absorbs a
  player-touched plant); the save hook already fired; the node is left live. Else → `pool.append` routes
  back to the **same cell-bucket by world position** → re-size to `growth_units` → `register_dormant` →
  return the node to its pool.
- **`update_active_set(observer_pos)`**: promote dormant instances within `promotion_radius` (scanning only
  cells within `ceil(promotion_radius / cell_size) + 1` of the observer — **never the whole field**);
  demote promoted nodes outside it (a small set). Cost = O(near instances + promoted count).

## Growth routing (Task 2)

`apply_growth_event()` (event-driven; the future ticker calls it — harness/test drive it here):
- **dormant single** → advance one unit, recompute absolute scale (`base_scale × growth_scale_by_level |
  legacy 0.5*level`, rotation preserved), `pool.update_transform`.
- **CLUMP** → advance the clump's unit, set target member count `= clump_count_by_level[level] | 1`,
  **append/remove** members to match (the count-and-scale archetype landing), rescale all members.
- **promoted** → advance the unit, rescale the live node, and write `growth_units`/`world_xform` back into
  the record so a later demote re-appends at the new size. **Stage-threshold crossed while promoted** →
  update `record.stage` (so demote routes to the `(species, new-stage, lod)` bucket); `_swap_node_stage` is
  a documented stub (the live mesh swap is a 4d refinement — the record-stage routing is what matters).
  Single-stage species: scale-lerp only, no swap.

## Active-prop pooling (Task 3)

Per-`active_scene` free-lists: `promote` pulls a recycled node (or instances if empty); `demote` resets
(hidden, processing off, signal disconnected) and returns it, trimming beyond `POOL_TRIM`. Only **pristine**
nodes are ever repooled, so the free-list never holds a modified node. Avoids instance/free churn as the
observer moves.

## Save-diff hook (Task 5 — interface only)

`signal instance_modified(species_id: StringName, world_xform: Transform3D, kind: StringName)` fires once,
when a promoted node first emits `interaction_started`. **Phase 4d consumes it** to persist the touched
instance into the sparse diff. No persistence is implemented and **`FF27SaveManager` is untouched**.

## What the developer runs / confirms

- **Required (headless):** `godot --headless --script res://ff27/dev/veg_promotion_test.gd` → exit `0` /
  "PASS". Asserts: promote/demote membership matches `promotion_radius`; pool bijection intact after
  promotions + unrelated handles resolve; pristine demote re-appends to the same cell; a **modified**
  promoted instance does **not** re-absorb; `apply_growth_event` rescales dormant + grows CLUMP count +
  updates promoted; stage-change-while-promoted updates `record.stage` and routes the demote; the near-cell
  scan bound holds.
- **Deferred (editor unavailable this sprint):** `veg_dormant_buffer_harness.tscn` `[P]` — fly the observer
  and watch near instances become live `Harvestable*` nodes (promoted vs dormant readout). The headless
  test carries correctness; the **visual** promote/demote confirmation is the outstanding item.

## Prerequisites for 4d (the live cutover) + open questions
1. **Frame-loop hook** — where `update_active_set(player_pos)` is called and at what cadence (every frame
   vs throttled; one observer = the player).
2. **`_spawn_vegetation` cutover order** — per-layer `VEG_USE_DORMANT_BUFFER` flag (aquatic first), routing
   the build/offspring spawns into `append_dormant` + the manager registry instead of instancing nodes.
3. **Save-diff implementation** — consume the `instance_modified` hook into a sparse diff, and move the
   world seed (`1337`/`42`) into the save so the regenerated buffer + replayed diff reproduce the world.
