# Vegetation Phase 4d — Live Cutover + Save (notes)

> The first live-pipeline modification, **gated behind a flag that defaults OFF**, plus save-format
> changes. With the flag empty (the shipped state) the running game is byte-identical to today and the
> save just gains a seed + an empty diff section. No flag flipped, no visual confirmation (deferred to
> the editor). There are no existing saves to preserve → no migration.

## Files

| File | Change | Role |
|---|---|---|
| `ff27/scripts/vegetation_buffer_config.gd` | **NEW** | the per-layer `VEG_USE_DORMANT_BUFFER` flag (default **empty**) + `is_layer_buffered` / `any_buffered` |
| `ff27/scripts/vegetation_diff_store.gd` | **NEW** | sparse, position-quantised diff of modified **buffered** plants (static state; no autoload) |
| `ff27/scripts/world_builder.gd` | **EDIT** | seed statics; gated pool/manager; dual-path `_spawn_vegetation`; ledger replication + decrement |
| `ff27/scripts/ff27_save_manager.gd` | **EDIT** | seed-into-save; diff serialize/deserialize at the `ChunkStateStore` seam; new-game reset |
| `ff27/scripts/vegetation_promotion_manager.gd` | **EDIT** | throttled player `_process` hook + DayNightCycle growth clock (opt-in via `observer_group`) |
| `ff27/scripts/vegetation_mesh_baker.gd` | **EDIT** | aquatic branch → `AquaticMeshBuilder.mesh_for()` |
| `ff27/scripts/vegetation_species_adapter.gd` | **EDIT** | synthesize `aquatic_kind` from the registry entry |
| `ff27/types/vegetation_species.gd` | **EDIT** | additive `aquatic_kind` field |
| `ff27/dev/veg_cutover_test.gd` | **NEW** | headless test (off-path identity, seed, diff, on-path routing) |
| `docs/VEGETATION_PHASE4D_NOTES.md` | **NEW** | this doc |

## Task-0 seam confirmations (read-only, before editing)

- **Spawn seam.** Both the build call (`_build_vegetation`, was :723) and the offspring call
  (`try_spawn_offspring`, was :773) funnel through the single `_spawn_vegetation(asset_id, pos, units,
  rng, ephemeral, layer)` — so editing that one function covers both, as Phase 3 described.
- **Ledger.** `_veg_live_count` ++ at spawn / -- on `tree_exiting`; `_veg_buckets[(layer,bucket)int]` the
  same, via `_veg_bucket_key`. `count_scattered()` and `_layer_saturated()` read them. Buffer instances
  fire no `tree_exiting`, so the buffer path replicates the ++ and decrements on the modified hook.
- **Seeds.** Were the literals `_rng.seed = 42` and `_veg_rng.seed = 1337` + `succession.generate(_terrain,
  1337, …)`. Moved to `pending_world_seed` / `pending_veg_seed` statics (defaults 42 / 1337).
- **Save seam.** `ChunkStateStore.serialize()` is written into `save_data` in `save_game`; `deserialize()`
  is called in `load_game` BEFORE `call_deferred("_apply_scene_state")` so deltas are ready before the map
  swap. The seed + diff mirror that ordering exactly.
- **Growth tick.** `VegetationGrowth` integrates `DayNightCycle.time_changed` twice per cycle, but only
  iterates `world_builder.get_children()` (legacy nodes) — buffered MultiMesh instances are invisible to
  it, so the manager drives its OWN `apply_growth_event` off the same signal. `vegetation_growth.gd` is
  untouched.
- **Player hook.** Player is in group `"player"`. The manager resolves it lazily and self-throttles in
  `_process`, so `player_controller.gd` is untouched.
- **Drift.** `docs/VEGETATION_PHASE3_CUTOVER_PLAN.md` is not on this branch lineage (Phase 3 was a
  separate, unmerged branch); worked from the source files, which are authoritative.

## The flag (Task 1)

`VegetationBufferConfig.USE_DORMANT_BUFFER` is an **empty** `Dictionary` (`layer:int → true`). Every buffer
behaviour hangs off this one gate:
- `is_layer_buffered(layer)` routes a spawn (false for all → legacy).
- `any_buffered()` gates the pool/manager creation (false → never created → zero overhead).
Empty ⇒ no append, no manager, no player hook, no diff entries. Flipping aquatic first is `{ 9: true }`.

## Dual-path spawn + ledger (Task 2)

`_spawn_vegetation` gets ONE additive guard at the top: `if layer >= 0 and is_layer_buffered(layer):
_spawn_vegetation_buffered(...); return`. The legacy body is **verbatim** in the fall-through. The buffered
path: `adapter.resolve(asset_id)` → seat on terrain (`_get_terrain_height`, guarded) → **diff suppression
check** → `promo.append_dormant` (pool.append + size + register) → replicate `_veg_live_count` ++ and
`_veg_buckets` ++ (same key as the node path, x/z only). A promoted plant's harvest fires the 4c
`instance_modified` hook → `_on_buffered_instance_modified` records the diff and **decrements** the ledger
(the tree_exiting the node path would have fired). Promotion/demotion are ledger-neutral internal moves, so
each logical instance is counted once at spawn and uncounted once at harvest.

## Gated manager + throttled hook + growth (Task 3)

`_setup_dormant_buffer` (called from `_build_vegetation`, so a build-mode regen rebuilds the buffer too)
creates the pool + adapter + manager **only when `any_buffered()`**, sets `observer_group = &"player"`, and
connects `instance_modified`. The manager self-drives in `_process` (inert while `observer_group` is empty,
so the headless tests are unaffected): every `update_interval_frames` it calls `update_active_set(player)`
and lazily attaches its growth clock to the `"day_night"` node, integrating `apply_growth_event` twice per
cycle exactly like `VegetationGrowth`.

## Aquatic mesh source (Task 4)

`VegetationSpecies` gains `aquatic_kind`; the adapter sets it from the registry `aquatic_mesh`/`aquatic_kind`
flags; `VegetationMeshBaker.bake` returns `AquaticMeshBuilder.mesh_for(kind)` when it is set (reeds/cattails
carry no GLB). Aquatic needs no tint — the buffered path passes white — making it the cleanest first flip.

## Save: seed (Task 5)

`save_game` writes `world_seed` / `veg_seed` from the `WorldBuilder` statics. `load_game` sets the statics
from the save (default fallback) BEFORE the deferred `_apply_scene_state`, so the regenerated world reads
them. `new_game` resets them to the defaults (and clears the diff), so a new game is identical to a fresh
boot. Seed-into-save changes only **where** the seed is read, never the default value. (A load that stays on
an already-built map does not rebuild its scatter — same as `ChunkStateStore`, which only affects future
chunk builds; the seed takes effect on the next map (re)build.)

## Save: sparse modified-instance diff (Task 6)

`VegetationDiffStore` records modified buffered instances per map by a **position-quantised key**
(`species_id@round(x),round(z)` at 1 cm) rather than a spawn index — robust to a later succession-algorithm
tweak (an index would shift; the world position does not). The key is **X/Z-only**: a promoted prop's Y
drifts (self-anchor / growth re-seat) while X/Z is fixed at spawn, and the world has one ground height per
X/Z, so dropping Y removes the only drift risk without ever colliding two distinct plants. On regen the
buffer path checks `is_modified` and **suppresses** the pristine respawn, so a felled tree never reappears
standing.
Serialized alongside `chunk_state`; deserialized before the map swap. Empty while the flag is empty.
**Scope:** persistence means "this instance is gone/changed," NOT visual reconstruction of felled debris
(logs at rest) — that is the one deferred save follow-up.

## What the developer runs / confirms

- **Required (headless):** `godot --headless --script res://ff27/dev/veg_cutover_test.gd` → exit `0` /
  "PASS". Asserts off-path identity (the flag gate is false for every layer), the seed defaults/round-trip,
  the diff record/round-trip/quantised re-id, and the on-path routing + ledger (+ the aquatic bake).
- **Deferred (editor unavailable this sprint):** flipping any flag, and ALL visual confirmation — the tint
  channel render against real buffered plants, the regional `visibility_range` cull, and the promotion-pop
  as the player moves. The headless test carries logic correctness; rendering is the outstanding item.

## Editor enable checklist (when the flag is first flipped)

1. Flip **aquatic `{9}`** first (decorative, no tint, full-grown) → confirm reeds render, distant cells
   cull, and there is no count/competition regression vs legacy.
2. Save → reload in that session → confirm the world round-trips and a harvested reed stays gone.
3. **Lock the tint channel** against real buffered plants (the GL-Compat smoke test, now with live geometry).
4. Then enable the interactive layers **one flag at a time**, re-running steps 1–3 each time.

## Deferred after this lands
- The flag-flip + visual confirmation / tuning session (incl. buffered-growth model parity vs legacy's
  stochastic `GROWTH_CHANCE`/seed-spread/nut-drop — `apply_growth_event` currently advances deterministically).
- The sapling-mesh decision (shared generic saplings vs scale-lerp, ~25 species).
- Variant-group consolidation (per-colour GLB variants → one species + tint).
- Tint-channel lock; cell-size tune against Measure Scene Costs.
- Felled-debris persistence (the one save follow-up — the diff records "gone," not the resting log).
