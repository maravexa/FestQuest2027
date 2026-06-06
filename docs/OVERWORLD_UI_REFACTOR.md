# Overworld UI Refactor — Audit & Migration Plan

Goal: load many different maps (ground plane + asset locations) while keeping the
**UI and character controller synced across every map**. To get there the overworld
splits into a *persistent shell* (player, camera, controllers, HUD, managers) and a
*swappable map child* (terrain, placed assets, spawn points, per-map data).

Scope decisions (locked in):
- **Both** outcomes — reusable HUD/controller components **and** a runtime map router
  that hot-swaps maps in play.
- **Per-map environment override** — each map may supply its own sky/fog/lighting,
  falling back to a shell default.

---

## 1. UI Component Audit (`ff27/scenes/overworld.tscn`)

The overworld is the game's `run/main_scene`. Everything sits as **flat siblings**
under the `Overworld` Node3D root.

| UI element | Source | Type / layer | Wiring | Data source |
|-----------|--------|--------------|--------|-------------|
| **ZoneHUD** — zone banner, territory (top-L), cell (bottom-L) | `zone_hud.tscn` / `zone_hud.gd` | `CanvasLayer` layer 2; UI built in code | `OverworldController.connect_to_zone_manager()` | `ZoneManager` signals + global `ZoneData.CELLS` |
| **CompassBar** — cardinals + guild POIs | `compass_bar.tscn` / `compass_bar.gd` | `CanvasLayer`; `.tscn` + code | finds `MapManager` + `Player` via **groups**; reads `Player/CameraGimbal` by path | `MapManager.hud_mode_changed` + global `ZoneData` POIs |
| **LootPopup** — top-right pickup toasts | `loot_popup.tscn` / `loot_popup.gd` | `CanvasLayer` layer 5; code | self-wires to `InventoryManager.item_added` | `InventoryManager` + `ItemDatabase` autoloads — already decoupled |
| **InteractionPrompt / BuildPrompt** — static hint labels | inline in `overworld.tscn` `UILayer` | `CanvasLayer` (ALWAYS); static `Label`s | none — hardcoded text | none |
| **PauseLayer + StyledConfirmDialog** | runtime in `overworld_controller.gd` | `CanvasLayer` layer 100 (ALWAYS) | built in `_open_pause()` | self-contained |
| **Build palette** — Objects/Terrain/NPC tabs + ghost | runtime in `build_mode_controller.gd` | code-built | `BuildModeController` | `SceneAssetRegistry` |
| **In-world prompts** — `Label3D` per interactable | `Interactable.PromptLabel` | Label3D (not HUD) | `Interactable` base class | per-node |

Feeding managers: `ZoneManager` (→ZoneHUD), `MapManager` (→CompassBar, M-key cycling,
compass/minimap unlocks).

## 2. Coupling Analysis (what blocks multi-map)

1. **Flat sibling tree + relative paths.** `OverworldController` uses `$"../Player"`,
   `$"../ZoneManager"`, `$"../ZoneHUD"`, `$"../BuildModeController"`. `WorldBuilder`
   uses `get_parent().get_node("TerrainGenerator")`. `BuildModeController` uses
   `get_parent().get_node("TerrainGenerator"/"WorldBuilder")` and parents `_spawn_root`
   to `get_parent()`. `ZoneManager` uses `get_parent().get_node("Player")`.
   `DayNightCycle` reaches through `get_tree().current_scene.find_child(...)`. Any
   map-container nesting breaks all of these.
2. **`ZoneData` is a single hardcoded global** (`class_name ZoneData`, not an autoload)
   describing one world's cells/territories/guild-HQ POIs. ZoneHUD, CompassBar,
   ZoneManager read it statically. One map only.
3. **Player spawn is a baked transform** in the `.tscn` (`1000, 162.8, -600`).
4. **Map content is procedural & single-instance.** `WorldBuilder` builds from a fixed
   seed/order; BuildMode `deleted_world_ids` are *positional* indices; layout is one
   `build_layout.tres` / one `user://build_mode_layout.json`. No per-map keying.

Already persistent-ready: `LootPopup`, `MapManager`, the `InventoryManager` /
`FF27SaveManager` / `ItemDatabase` autoloads.

## 3. Target Architecture

```
OverworldShell.tscn  (= main_scene)
├── Player (CharacterBody3D + camera + PlayerController)     ← persistent
├── Managers/ (ZoneManager, MapManager, DayNightCycle,
│              OverworldController, BuildModeController)      ← persistent
├── OverworldHUD.tscn  (one reusable component bundling
│      ZoneHUD + CompassBar + LootPopup + prompts + Pause)   ← persistent
└── MapContainer (Node3D)                                    ← swap target
      └── <Map_Festival.tscn instance>
            ├── TerrainGenerator / baked mesh
            ├── WorldBuilder (per-map config) / placed assets
            ├── SpawnPoints (Marker3D…)
            ├── Environment override (optional)
            └── map_def: MapDefinition (resource)
```

A small **MapContext** seam (node or autoload) holds `player`, `active_terrain`,
`active_world_builder`, `active_map_def`, so shell code asks MapContext instead of
reaching through `get_parent()` / `current_scene`. Swapping a map = free the
`MapContainer` child, instance the new `Map_*.tscn`, move the player to its spawn
marker, rebind MapContext, emit `map_changed`; HUD + managers refresh.

## 4. Phased Plan (each phase independently testable)

- **Phase 1 — Consolidate the HUD into `OverworldHUD.tscn`.** One component owning
  ZoneHUD + CompassBar + LootPopup + the prompt labels, with an explicit API
  (`bind_zone_manager()`, `set_interaction_prompt()`, `set_build_prompt()`). Pure
  regrouping; single overworld behaves identically. *(this commit)*
- **Phase 2 — Decouple node lookups (MapContext seam).** *(done)* Added
  `ff27/scripts/map_context.gd` — a `class_name MapContext` shell node exposing the
  singleton `MapContext.instance` with lazily, group-resolved `player` / `terrain` /
  `world_builder` / `map_root`, a `register_map()` / `register_player()` path for the
  later loader, and a `map_changed` signal. `MapContext` node added as the first child of
  the overworld scene (claims the singleton in `_enter_tree`, before any sibling `_ready`).
  Rewired the shell→map boundary crossings off hardcoded paths:
  - `build_mode_controller` resolves terrain / world_builder / player through MapContext and
    parents its `BuildModeObjects` spawn root under `map_root` (so a swap frees placements
    with the map).
  - `zone_manager` resolves the player via MapContext (group fallback).
  - `zone_gate` finds the ZoneManager by `zone_manager` group instead of walking parents.
  - `day_night_cycle` finds the ZoneManager by group (environment discovery left as the
    shell-default fallback; Phase 5 routes it through the active map for per-map override).
  - `terrain_generator` / `world_builder` join the `terrain` / `world_builder` groups.

  Design note: only **shell→map** links route through MapContext. The
  `world_builder → terrain` link stays a sibling `get_parent().get_node()` lookup — they are
  both map content and travel together inside the map scene, and routing it through MapContext
  would read the registry before the loader has registered the freshly-instanced map.
- **Phase 3 — `MapContainer` + extract `Map_Festival.tscn`.** *(done)* Extracted the map
  content into `ff27/scenes/maps/map_festival.tscn`, rooted by a new
  `class_name OverworldMap` (`ff27/scripts/overworld_map.gd`) carrying `map_id` /
  `display_name` / `default_spawn_path`. The map holds TerrainGenerator + WorldBuilder +
  a `SpawnPoints/DefaultSpawn` `Marker3D`. The overworld scene now has a `MapContainer`
  Node3D with the festival map instanced under it (replacing the root-level Terrain/World
  nodes); Environment/light stay in the shell (per-map env is Phase 5). `OverworldMap`
  registers itself with MapContext in `_enter_tree` (and joins the `overworld_map` group),
  so `MapContext.active_map` / `map_root` resolve to it — build-mode placements now parent
  under the map and free with it. `OverworldController._spawn_player_at_map_start()` places
  the persistent player at the map's `get_default_spawn()` during `_ready` (before the first
  physics frame). The `world_builder → terrain` sibling link is unchanged (both moved
  together). Save/load is unaffected — the save manager finds everything by group.
- **Phase 4 — `MapDefinition` resource for per-map layout.** *(done)* Added
  `ff27/types/map_definition.gd` (`class_name MapDefinition`): a pure-data Resource holding
  the per-map `cells` / `connections` / `blocked_shortcuts` / `spawn_cell`. `ZoneData` became
  a façade: the per-map layout is now read through `ZoneData.cells()` / `connections()` /
  `spawn_cell()` (and `get_cell_center` / `get_max_elevation` internally), which return the
  active map's `MapDefinition` via `MapContext.active_map_def`, falling back to the built-in
  default layout (the festival grounds, still authored as consts) when a map supplies none.
  `MapContext` gained `active_map_def` (derived from the active `OverworldMap.definition`);
  `OverworldMap` gained an `@export definition: MapDefinition`. Rewired all 17 direct
  per-map reads (`ZoneData.CELLS` / `.CONNECTIONS` / `.SPAWN_CELL`) across terrain_generator,
  world_builder, zone_manager, zone_hud, compass_bar, and ff27_save_manager to the accessors.
  ZoneManager now seeds the spawn cell in `_ready` from the active def.

  Design notes: the **global vocabulary** (the `Territory` / `Guild` enums and the
  territory/guild **name + colour tables**) and the **grid scale** (`WORLD_SCALE`,
  `HEIGHT_SCALE`, `BASE_*`) stay shared `ZoneData` constants — the 49 `ZoneData.Guild`, 22
  `ZoneData.Territory`, and 25 `get_cell_center()` references needed no change. The festival
  map intentionally leaves `definition` null and uses the in-code default, so behaviour is
  byte-identical to before; a fragile hand-authored festival `.tres` was deliberately
  avoided. New maps supply a `MapDefinition` (author a `.tres`, or clone
  `ZoneData.build_default_definition()`). Known limitation: `get_cell_from_position()` still
  assumes the standard 3×3 grid, so alternate-layout maps must keep that grid shape (only
  cell *content* varies) until a later pass generalises it.
- **Phase 5 — Map router / `load_map(map_id)`.** *(done)* Added
  `ff27/scripts/map_router.gd` (`class_name MapRouter`) as a shell node with
  `map_container_path` + a `map_scenes` registry (`map_id` → scene path, festival
  pre-registered). `load_map(map_id, spawn_name)` tears down the current map
  (`remove_child` → `queue_free`, so the old subtree leaves its groups immediately), instances
  the new one under `MapContainer` (its `_enter_tree` re-registers MapContext, `_ready` builds
  terrain synchronously), reseats the persistent player at the map's `get_spawn()`, then calls
  `MapContext.notify_map_changed()`. `OverworldMap` gained `get_spawn(name)`.

  Every shell system refreshes off `MapContext.map_changed`:
  - **compass_bar** rebuilds its guild-HQ POI markers for the new layout.
  - **zone_manager** resets to the new map's spawn cell and refreshes the HUD banner/indicator.
  - **build_mode_controller** rebinds terrain / world_builder, recreates its `BuildModeObjects`
    spawn root under the new `map_root`, reconnects `world_built`, and replays the new map's
    layout. Build layouts are now **per-map**: the `.tres` / user-JSON paths are keyed by
    `map_id` (`build_layout_<id>.tres`, `build_mode_layout_<id>.json`).
  - **day_night_cycle** re-resolves its light + environment via `_resolve_environment()`, which
    prefers a `WorldEnvironment` / `DirectionalLight3D` under the active `OverworldMap`
    (per-map sky/lighting override) and falls back to the shell's scene-level environment.

  Triggering is API-only by design — call `MapRouter.load_map()` from a portal, gate, or
  scripted event. Notes/limitations: a map shipping its own `WorldEnvironment` should leave the
  shell without one (a viewport renders a single environment); map swaps are expected while
  build mode is inactive; and a swap currently fires an auto-save that is **not yet map-aware**
  — Phase 6 adds `map_id` to the save so reloads return to the right map.
- **Phase 6 — Save/load + docs.** *(done)* `FF27SaveManager` now persists the active map via
  `_save_map()` (`map_id` + HUD mode). On load, `_apply_scene_state` calls `_ensure_map()`
  **first** — swapping to the saved map through `MapRouter` and awaiting `world_built` so the
  map's saveable objects (chests/gates/NPCs) exist before their state is restored onto them —
  then restores player → zone → day/night → world objects → HUD mode. Auto-save is suppressed
  for the duration of the load so the swap's `map_changed → cell_changed → auto_save` can't
  clobber the slot being loaded. Old saves (no `map_id`) skip the swap and stay on the default
  map. Per-map build layouts already shipped in Phase 5 (keyed by `map_id`). Architecture
  folded into `docs/FESTQUEST_2027.md` (persistent-shell + swappable-map structure, MapContext
  / MapDefinition / MapRouter sections, updated Current State).

## Status

All six phases are complete. The overworld is a persistent shell (player, camera, HUD,
managers) over a swappable map (`MapContainer` → `OverworldMap`), with `MapRouter.load_map()`
hot-swapping maps in play while the UI and character controller stay synced via the
`MapContext` seam and the `map_changed` signal. Remaining follow-ups (out of scope here):
content-side portals/gates that call `load_map()`, generalising `get_cell_from_position()`
beyond the fixed 3×3 grid, and pairing a map's own `WorldEnvironment` with disabling the
shell's (a viewport renders one environment).

## 5. Risks

- BuildMode's positional `deleted_world_ids` and the deterministic `WorldBuilder` seed
  must become per-map.
- The FF27 save format changes (needs a migration path).
- `DayNightCycle`'s `current_scene` lookups assume environment lives at root — with
  per-map overrides it must resolve the active map's environment first, shell default
  otherwise.
