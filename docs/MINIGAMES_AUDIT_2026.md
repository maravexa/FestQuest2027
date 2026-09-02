# Minigames Audit — Cleanup & Performance (June 2026)

Scope: the three nested minigame layers only — **Icons TCG** (`icons_tcg/`, ~37k LOC),
**Icons TD** (`icons_td/`, ~4.5k LOC), **Empire Icon** (`empire_icon/`, ~15k LOC).
Read-only analysis against the CLAUDE.md standards (Compatibility renderer, draw-call/triangle
budgets, no `print()`, HealEffMatrix invariant, season filtering). No code was changed.

## TL;DR — where the leverage actually is

The two card/2D layers (TCG, TD) are **clean on the cleanup axis** — no `print()`, no
`HackDefinition` left over, no HealEffMatrix duplication, no broken load paths. Their value is a
small amount of dead code (TCG) and per-frame redraw waste (TD). **Empire Icon is where the real
performance risk lives**: it is a 3D RTS under the Compatibility renderer (every MeshInstance3D
surface = 1 draw call) and it currently has *no working distance culling, no MultiMesh batching, and
O(n²) per-frame unit logic*. That is the single highest-leverage area in all three games.

Top 5 tasks, in priority order:

1. **Empire Icon: fix tree/resource distance culling + MultiMesh the forest** (draw-call budget blown before units even spawn).
2. **Empire Icon: spatial-hash unit queries + throttle separation/target-acquisition** (kills the O(n²) sim cost).
3. **Empire Icon: distance-cull + LOD units and pool projectiles/FX** (scales with battle size).
4. **Icons TD: stop the unconditional per-frame full-board redraw / sim tick** (constant CPU+GPU even when paused).
5. **Icons TCG: delete the dead engine triplet + resolve dead post-game signal wiring** (clarity / possible regressed feature).

---

## 1. Empire Icon (`empire_icon/`) — HIGH leverage

> Verified directly: `CULL_DISTANCE`/`TREE_CULL_DISTANCE` are both `0.0`; there is **zero** `MultiMesh`
> usage and **zero** `apply_distance_culling()` calls anywhere in the minigame; `units_near` and
> `acquire_target` are linear `_units` scans called per-unit per-frame.

### A. Draw calls & mesh construction

| # | Sev | Location | Issue | Fix |
|---|-----|----------|-------|-----|
| A1 | **High** | `scripts/sim/ei_resource_node.gd:23,26` | `CULL_DISTANCE = 0.0` / `TREE_CULL_DISTANCE = 0.0` — `0.0` is Godot's "no end-range" sentinel, so the culling passes (`:99-104,242-250`) are no-ops. Maps spawn 1,500–1,750 trees (`ei_library.gd:1125-1158`), each a multi-surface GLB → **3,000+ draw calls from trees alone**, over the entire 2,000 budget before units/buildings. | Convert forest to `MultiMeshInstance3D` per (mesh,material) — the code comment at `:24-25` already anticipates this. As a stopgap, restore a non-zero cull (~80–120) and lean on `DayNightCycle` fog. Fix the contradictory docstring at `:97-98`. |
| A2 | **High** | `scripts/sim/ei_unit.gd:171-191`, `shared/util/unit_model_factory.gd:108-120,200` | Units are **never** distance-culled (`EIWorld.spawn_unit` never sets `visibility_range_end`; `WorldBuilder.apply_distance_culling` is never called in the layer). Primitive unit = Body+Outline = 2 draw calls; humanoid = 4 MeshInstance3D + Skeleton. The inverted-hull outline doubles every unit. 200 humanoids ≈ 800+ calls. | Set `visibility_range_end` per unit at spawn; drop/LOD the outline at distance ("LOD-to-primitive" is the documented mitigation, `docs/games/empire-icon/README.md:80-82`). |
| A3 | Med | layer-wide; `unit_model_factory.gd:108-120` | No MultiMesh anywhere → identical villagers/trees/rocks each render as separate nodes (no batching under Compatibility). Primitive cache keyed by `card_id`, so identical units get distinct mesh+material. | Per-faction/per-role MultiMesh for units; key primitive cache by (shape,fill,edge) not card_id. |
| A4 | Med | `scripts/sim/ei_projectile.gd:28-42`, `ei_world.gd:731` | Projectiles `new()`/`queue_free()` every shot, each building a fresh SphereMesh + StandardMaterial3D. Ranged units/ships/outposts fire on ~1.2s cooldowns → constant churn. | Pool `EIProjectile`; share one cached SphereMesh + per-faction materials. |
| A5 | Med | `scripts/world/ei_world.gd:741-763,882-900` | `spawn_hit_spark` (every damaging hit, `ei_unit.gd:541`/`ei_building.gd:347`) and `_spawn_blast_fx` build a new mesh+material+Tween per event. | Pool/cache spark mesh+material. |
| A6 | Med | `scripts/sim/ei_building.gd:119-178,201-211` | A finished building keeps Body + Outline + a 3rd body-copy damage overlay + select ring + perimeter ring + radial progress + rally flag + the GLB skin; primitives are **hidden, not freed**, when the skin loads → exceeds the ≤8-MeshInstance3D/prop guideline. Not culled. | Free (not hide) primitives on skin apply; distance-cull buildings. |
| A7 | Low | `ei_unit.gd:195-208`, `ei_building.gd:455-473` | Per-instance select/perimeter rings each build their own TorusMesh+material (100 selected units = 100 extra rings). Tessellation itself is within budget. | Statically share the ring mesh + materials. |

### B. Per-frame CPU

| # | Sev | Location | Issue | Fix |
|---|-----|----------|-------|-----|
| B1 | **High** | `ei_unit.gd:885,909` → `ei_world.gd:689-699` | Unit separation runs every physics frame for every unit and calls `units_near`, a **full linear `_units` scan that allocates a fresh array each call**. N×N = O(N²)/frame — the single largest sim cost. | Add a `_unit_grid` spatial hash mirroring the existing `_node_grid` (`ei_world.gd` `nodes_near`); throttle/stagger separation below 60 Hz. |
| B2 | **High** | `ei_unit.gd:947` → `ei_world.gd:703-713` | Every idle fighter/hero runs `acquire_target` (linear scan, `distance_to` sqrt per candidate) every physics frame → another O(N²). | Throttle to ~5 Hz with per-unit cooldown; route through the spatial hash; use `distance_squared_to`. |
| B3 | Med | `ei_match_controller.gd:654,794` → `ei_world.gd:784-789` | Hover pick rebuilds candidate arrays via two full `get_units` scans per mouse-motion event; `_ground_at` ray-marches terrain several times per click path. | Compute `ground` once per input event and thread it through; throttle hover to the existing 5 Hz `_process`; reuse spatial hash. |
| B4 | Med | `ei_fog_of_war.gd:56-68`, `ei_world.gd:1013-1030` | Fog allocates a fresh 102,400-byte `PackedByteArray` and fills it per-cell in GDScript each update; `_apply_fog_visibility` iterates all ~12,000 resource nodes 5×/sec. | Keep a persistent buffer; bucket resource nodes by fog cell and only revisit newly-explored cells. |
| B5 | Low | `ei_building.gd:769,801` | `_refresh_world_progress` re-does `world.faction_state()` dict lookups multiple times per building per frame. | Cache per frame. |

### C. Cleanup — essentially clean

No `print()`, no TODO/FIXME/HACK/DEPRECATED, no `HackDefinition`, no orphan files (all 44 reachable),
no broken paths, no dead signals, no HealEffMatrix duplication.

- **C1 [Low]** Misleading naming/docs: `ei_library.gd:495` `gear_research_cost()` keeps the deprecated
  "gear" name for the current research-node cost API (cf. stale comments at `ei_research_item.gd:10`,
  `ei_faction_def.gd:42`); the `ei_resource_node.gd:97-98` docstring claims it culls trees while the
  constant makes it a no-op (fix with A1).

---

## 2. Icons TD (`icons_td/`) — MED leverage

This layer is 2D Control-drawn (no MeshInstance3D), so the 3D tessellation/culling rules don't apply;
the perf surface is per-frame `_process`/`_draw` work. **Confirmed clean:** no `print()` (only
`push_warning`), no `HackDefinition`, no TODO/FIXME, no orphan files, no broken paths, no combat-pipeline
duplication (correctly reuses shared `EffectElements`/`TCGCardInstance`/`CardStatProfile`).

| # | Sev | Location | Issue | Fix |
|---|-----|----------|-------|-----|
| TD1 | **High** | `scripts/render/td_field.gd:155-160` | `_process` calls `engine.update()` + `queue_redraw()` **unconditionally every frame** — even when paused (`time_scale == 0`) or idle between waves. | Skip when `time_scale == 0.0`; redraw only on actual state change (`_dirty` flag). |
| TD2 | **High** | `td_field.gd:250-274` | The static grid+path is re-rasterized every `_draw`: double-loop over all `rows×cols` cells, 2 `draw_rect` each (~96+ ops on a 12×8 board) plus every path cell — but it only changes on resize. | Render grid+path once to a cached layer; split static board from dynamic (towers/creeps/preview) so only the dynamic layer repaints. |
| TD3 | Med | `td_field.gd:396` | `TDTower.new()` allocated every frame inside `_draw_placement_preview` just to read `get_range_px()`. | Add `TDTower.range_px_for(card_def, cell_size)` or cache a preview tower on `set_selected_card`. |
| TD4 | Med | `scripts/sim/td_engine.gd:382-387` | `_cleanup_enemies` rebuilds a new `keep` array and copies survivors every frame, even when nothing died. | Only rebuild when a removal occurred (set a `_needs_cleanup` flag on kill/leak). |
| TD5 | Med | `td_engine.gd:354` | `hit.duplicate()` per hit (and per splash target) in `_emit_hit`. | Mutate the freshly-built result dict in place, or pass extra fields as signal args. |
| TD6 | Low | `scripts/ui/td_battle_controller.gd:245-253` | `_process` polls `_start_btn.disabled`, label dim, and `_apply_time_scale()` every frame though signals already exist. | Drive from `wave_changed`/`towers_changed`/`level_won/lost`; set `time_scale` on overlay show/hide. |
| TD7 | Low | `scripts/input/td_preview_controller.gd:43-93` | `refresh()`/`entity_at()` (O(n) enemy scan) run both in `_process` and on every mouse-motion → twice/frame on a moving mouse. | Drop the motion-triggered `refresh`. |
| TD8 | Low (docs) | `docs/games/icons-td/README.md:46-49,198,219` | Docs reference a `td_deck_builder.tscn`/`TDDeckBuilderController` "shop" that doesn't exist; the roster picker actually lives in `TDMainController`. | Update the doc. |

---

## 3. Icons TCG (`icons_tcg/`) — LOW/MED leverage

2D card game — no 3D primitives (the card preview uses authored GLBs), so the draw-call/tessellation
rules don't apply. **Confirmed clean:** no `print()`, no `HackDefinition`, HealEffMatrix read from
`Constants` (no duplication, `ai_evaluator.gd:87`), all load/`ext_resource` paths resolve, all 7
`_process` overrides are lightweight/guarded (no per-frame allocation hot spots). Value here is dead
code, not perf.

| # | Sev | Location | Issue | Fix |
|---|-----|----------|-------|-----|
| TCG1 | **High** | `scripts/tcg_engine.gd`, `scripts/tcg_ai_controller.gd`, `scripts/tcg_player_controller.gd` | Superseded engine triplet (~141 LOC), **0 references** anywhere — self-described "legacy wrapper"s replaced by `TCGMatchManager`/`AIController`. `TCGEngine` also declares a never-emitted `round_ended` signal. | Delete all three (verified no `.gd`/`.tscn`/`project.godot` reference them). |
| TCG2 | **High** | `scripts/post_game_controller.gd:6,7,11` + `scripts/card_battle_controller.gd:296-299,2310-2320` | 3 signals (`play_again_requested`, `change_guild_requested`, `proceed_requested`) are connected and have handlers, but the post-game screen **never emits them** (it only emits `back_requested`). Dead UX wiring — possibly a regressed "play again / change guild / proceed" feature. | Product decision: re-wire the post-game buttons to emit these, *or* delete the 3 signals + 3 connects + 3 handlers. |
| TCG3 | Med | `scenes/test_stance_toggle.gd`, `scenes/tcg_test_match.*`, `ui/board_test.*` | Orphaned dev/test harness scenes shipped in the layer, referenced by nothing. | Move to an excluded `dev/`/`tests/` folder or delete. |
| TCG4 | Low | `card_battle_controller.gd:514` | `_update_timer_label()` pushes into `set_turn_timer()` every frame (LAN-timer path). | Gate on integer-second change if `set_turn_timer` re-layouts. |
| TCG5 | Low | `player_profile_controller.gd:725`, `ui/slot_machine_controller.gd:377` | Iterate the full card DB + `has_card()` to enumerate *owned* cards (cold UI/reward paths). | Iterate the owned collection instead. |
| TCG6 | Low/Med | `match/combat_event_recorder.gd` | 29 `.connect()` / 0 `.disconnect()`. Fine if recorder is freed with the match tree; leaks across matches if it connects to a longer-lived autoload. | Confirm owner/target lifetimes match. |

---

## Suggested execution order

1. **EI draw-call pass** (A1, A2, A3) — biggest budget win; one MultiMesh + culling effort.
2. **EI sim pass** (B1, B2) — one shared `_unit_grid` spatial hash fixes both O(n²) loops.
3. **EI churn pass** (A4, A5, A6) — pool projectiles/FX, free building primitives.
4. **TD redraw pass** (TD1, TD2, TD3) — gate redraw + cache static board.
5. **TCG cleanup** (TCG1, TCG2, TCG3) — delete dead code; resolve the post-game wiring (needs a call).
6. Remaining Low items as opportunistic cleanup.

Per CLAUDE.md, any PR changing EI scene content/scatter must record fresh Pause → Performance →
"Measure Scene Costs" draw-call / triangle / GPU-ms numbers — the A-series fixes should be measured
before/after on the densest map.
