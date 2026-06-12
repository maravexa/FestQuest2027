# FestQuest 2027 — 3D Overworld Architecture Reference

## Overview

Minimal 3D scene. Player walks around, interacts with terminals to open CyberGIRL. All game content is accessed THROUGH CyberGIRL (card game, RPG, deck builder, card editor). The 3D world is the hub.

## Scene Structure — Persistent Shell + Swappable Maps

The overworld is split into a **persistent shell** (player, camera, HUD, managers) and a
**swappable map** (ground plane + asset locations). Multiple overworld-style maps reuse the
same shell, so the UI and character controller stay identical and synced across every map;
only the map content under `MapContainer` is replaced at runtime.

```
overworld.tscn  (= run/main_scene — the shell)
├── MapContext        (singleton seam: resolves the active map's nodes + definition)
├── Environment       (shell-default WorldEnvironment + DirectionalLight3D)
├── MapContainer      (swap target)
│   └── Map_Festival  (OverworldMap instance — ground + assets for one map)
│       ├── TerrainGenerator
│       ├── WorldBuilder
│       └── SpawnPoints/DefaultSpawn (Marker3D)
├── Player            (CharacterBody3D + camera + PlayerController) — persistent
├── ZoneManager, DayNightCycle, MapManager — persistent
├── OverworldHUD      (ZoneHUD + CompassBar + LootPopup + key prompts) — persistent
├── MapRouter         (load_map(map_id) — swaps the MapContainer child)
├── OverworldController
└── BuildModeController
```

Key scripts: `overworld_map.gd` (`OverworldMap`, a map scene's root + spawn points),
`map_context.gd` (`MapContext`, the shell→map seam), `map_router.gd` (`MapRouter`, runtime
swap), `overworld_hud.gd` (`OverworldHUD`, the reusable HUD), and `types/map_definition.gd`
(`MapDefinition`, per-map layout data). The full migration record lives in
`docs/OVERWORLD_UI_REFACTOR.md`.

### MapContext — the shell→map seam

Shell systems never reach into the map with hardcoded paths. They query
`MapContext.instance` for the active `player` / `terrain` / `world_builder` / `map_root` /
`active_map` / `active_map_def` (lazily resolved by group, overridable by explicit
registration). On a swap, only this registry is re-pointed; the shell systems are untouched
and refresh themselves off the `MapContext.map_changed` signal.

### MapDefinition — per-map layout

`ZoneData` is a façade: the per-map cell grid / connectivity / spawn cell are read through
`ZoneData.cells()` / `connections()` / `spawn_cell()`, which return the active map's
`MapDefinition` (via `MapContext.active_map_def`), falling back to `ZoneData`'s built-in
default layout (the festival grounds) when a map supplies none. The global vocabulary
(`Territory` / `Guild` enums, name + colour tables) and the world-grid scale stay shared
`ZoneData` constants. Author a new map's layout as a `MapDefinition` `.tres` (or clone
`ZoneData.build_default_definition()`) and assign it to the map's `OverworldMap.definition`.

### MapRouter — runtime swap

`MapRouter.load_map(map_id, spawn_name)` tears down the current map, instances the requested
one under `MapContainer`, reseats the player at the map's spawn, and calls
`MapContext.notify_map_changed()`. Shell systems resync: the compass rebuilds its POIs, the
zone manager resets to the new spawn cell and refreshes the HUD, build mode rebinds and
replays the new map's (per-map) layout, and the day/night cycle re-resolves its environment
(a map may ship its own `WorldEnvironment` / `DirectionalLight3D` for a per-map sky/lighting
override, else the shell default is used). Build layouts and the saved game are keyed by
`map_id`, so a load returns to the correct map before player/world state is restored.
Triggering is API-only — call `load_map()` from a portal, gate, or scripted event.

### Portal (test harness for the swap)

`scenes/portal.tscn` / `portal.gd` (`class_name Portal`) is a circular walk-through gateway: a
vertical glowing torus ring + spinning membrane over an `Area3D` trigger (`collision_mask = 1`,
catching the player). On entry it defers `MapRouter.load_map(target_map_id, target_spawn)`
(deferred so it doesn't free its own map mid-signal); an `arm_delay` stops a freshly-arrived
player bouncing straight back. A round trip ships in-game: the festival map holds a portal to
`plaza`, and `scenes/maps/map_plaza.tscn` (`plaza_map.gd`, `class_name PlazaMap`) is a second
map that reuses the same terrain/world-builder but supplies a **code-built recoloured
`MapDefinition`** (teal ground) so the swap is unmistakable, with a portal back to `festival`.
Walk through a ring to swap; the HUD, compass, day/night, and player controller stay synced.

A **red variant** (`scenes/portal_red.tscn`, registry id `portal_red`) sets `Portal.intra_map`:
instead of routing to another map it **teleports the player to `target_spawn` on the current
map** (`OverworldMap.get_spawn`, so it accepts authored SpawnPoints children and hand-placed
SpawnMarkers; empty = the default spawn) — no reload, no map swap. In build mode the red
portal's destination chooser lists only this map's spawn points.

### Legacy script layout

```
ff27/
├── scenes/
│   ├── overworld.tscn          (the shell)
│   └── maps/map_festival.tscn  (a swappable map)
├── scripts/
│   ├── overworld_controller.gd
│   ├── player_controller.gd
│   ├── map_context.gd / map_router.gd / overworld_map.gd / overworld_hud.gd
│   └── terminal.gd
├── types/map_definition.gd
└── assets/
```

## Player Controller

CharacterBody3D. Third-person camera (CameraPivot → Camera3D). WASD movement relative to camera yaw. Mouse look with pitch clamping. move_speed=5.0, mouse_sensitivity=0.003. Direction indicator (green cone at feet). Input disable/enable via set_input_enabled().

### Camera Modes (V hotkey)

Three camera modes form a playlist cycled with **V** (`toggle_camera_mode` input action): **Orbit → RTS → Birds-eye → Orbit**.

- **Orbit** (default): the third-person hybrid camera described above — free mouse-look with pitch clamping, scroll-zoom, and auto-center after sustained steady movement.
- **RTS / isometric**: a fixed overhead angle (`RTS_PITCH = -45°`) pulled wide (`RTS_DISTANCE = 24m` on entry), like a standard real-time-strategy view. Mouse-look (yaw + pitch) is suspended so the camera stays level and pans with the player; scroll-zoom still works, multiplicatively (`RTS_ZOOM_FACTOR`) against its own wide clamps (`RTS_DISTANCE_MIN = 1m` … `RTS_DISTANCE_MAX = 600m`) so the view reaches both a tight close-up and a most-of-the-map survey. Auto-center is disabled.
- **Birds-eye (full map)**: a map-locked, straight-down (`BIRDS_EYE_PITCH = -90°`) **orthographic** camera for large-scale terraforming. Unlike the two follow-cam modes it does **not** follow the player — `_apply_birds_eye_camera` (run each physics frame) parks it `BIRDS_EYE_ALTITUDE` (1000m) above the centre of the world and sets the orthographic span so the entire terrain is framed at once (`BIRDS_EYE_SIZE_FULL = TerrainGenerator.WORLD_SIZE × 1.15`). The straight-down ortho projection makes the build cursor's downward ray map 1:1 onto world X/Z, so build-mode sculpting reaches anywhere on the map without flying around. Scroll-zoom tightens/widens the span multiplicatively (`BIRDS_EYE_ZOOM_FACTOR`, clamped `BIRDS_EYE_SIZE_MIN = 10`..`BIRDS_EYE_SIZE_FULL`) — close enough to inspect single props; mouse-look is suspended. The player can still walk/fly underneath the locked view.

The **camera_rotate_left** / **camera_rotate_right** actions orbit the camera left / right around the player at a steady rate while held (`_apply_keyboard_camera_rotation`, `CAMERA_KEY_ROTATE_SPEED` rad/sec) — a keyboard alternative to mouse-look that works in the orbit and RTS views (it is the only way to turn the otherwise mouse-look-suppressed RTS camera; the map-locked birds-eye view ignores it). They **ship unbound**: the old hard-wired **Q/E** collided with Interact (E) and the CyberGIRL tab keys (Q/E), so the player opts in by binding them in the pause menu's Controls panel (see below). A left-rotate matches a left-drag (increasing gimbal yaw), a right-rotate a right-drag; a keyboard turn defers auto-center just as mouse-look does. Build mode is excluded (it runs its own MIDDLE-drag look and reserves keys for fly controls).

Cycling snaps to the next mode. ORBIT⇄RTS share the follow-cam rig and their pitch/zoom transitions are smoothed by the lerps in `_physics_process`; entering BIRDS_EYE switches the camera to orthographic, and leaving it (back to ORBIT) restores perspective and reseats the camera on the rig at the exact orbit angle and zoom the player last had (saved when ORBIT was left). The active mode (and `_birds_eye_size`) persists through save/load via `get_camera_state()` / `set_camera_state()` (`"mode"` / `"birds_eye_size"` keys), which also restores the matching projection.

## Pause Menu & Controls (Esc)

**Escape** opens the overworld pause menu (`OverworldPauseMenu`, hosted on the `OverworldController`'s `PauseLayer` CanvasLayer at `PROCESS_MODE_ALWAYS` so it runs while the tree is paused). It is the shared gold-framed MenuStyle popup over a dimmed catcher, offering **Resume**, **Controls**, **Performance**, and **Quit to Desktop**. Resume (button or Esc) unpauses and restores the captured cursor; Quit raises the `StyledConfirmDialog` confirmation (`OverworldController._on_pause_quit_requested`) before `get_tree().quit()`, auto-saving first. While that confirmation is up the pause menu's `input_blocked` flag stops it from also acting on Esc, so the key dismisses only the dialog. (CyberGIRL and build mode swallow Esc themselves, so the controller's `_input` only opens the pause menu when neither owns input and the game isn't already paused.)

### Remappable key bindings

The overworld's player-facing input actions are seeded and made rebindable by the **`KeybindManager`** autoload (`autoloads/keybind_manager.gd`), registered right after `Constants` so every action exists before the overworld scene's `_ready`. `KeybindManager.ACTIONS` is the authored list (id, label, category, default keycode); on startup it seeds the defaults into the `InputMap`, then overlays per-user overrides loaded from `user://settings/keybinds.json` (`{ "<action>": <keycode> }`, `0` = Unbound). Bindings are stored **globally** (a device preference), not per profile, so they survive profile switches and a fresh first-run.

The managed actions are **Movement** (`move_forward` W, `move_backward` S, `move_left` A, `move_right` D, `sprint` Shift), **Camera** (`toggle_camera_mode` V, `camera_rotate_left` / `camera_rotate_right` — both **Unbound** by default), **World** (`interact` E, `open_inventory` I), and **Build Mode** (`build_fly_toggle` Space, `fly_up` R, `fly_down` F). The `PlayerController` reads every one of these through `Input.is_action_pressed(...)` (the old hard-coded `KEY_W`/`KEY_SHIFT`/`KEY_Q`/`KEY_E`/… checks were removed so a rebind actually takes effect); arrow-key movement remains wired as a fixed secondary via Godot's built-in `ui_*` actions.

The **Controls** sub-screen (`OverworldControlsPanel`) lists every action grouped by category with a button showing its current key. Clicking a button enters "listening" mode and the next key press commits the rebind (Esc cancels). One key per action: if the chosen key already belongs to another managed action, `KeybindManager.rebind` **unbinds that other action first** (no double-assignment; the displaced row updates to "Unbound" via the `binding_changed` signal and a status note appears). "Reset to Defaults" restores the whole list. All edits go through `KeybindManager`, which re-applies the `InputMap` and re-saves on every change.

### Performance panel

The **Performance** sub-screen (`OverworldPerformancePanel` + `SceneCostProfiler`,
`ff27/scripts/`) is the in-game profiler — the tool scene-content PRs are measured with
(see CLAUDE.md "Scene Efficiency Standards"). The game keeps **rendering** while the tree
is paused, so every number is live for the scene behind the menu. Three sections:

- **Live stats** (refreshed at 4 Hz): FPS, frame time, the viewport's **measured GPU and
  CPU render time** (`RenderingServer.viewport_set_measure_render_time` — switched on
  while the panel is open, off again on close), process/physics time, draw calls,
  primitives, objects drawn, video/texture/buffer memory, and scene-tree node count. On
  GL drivers without GPU timer queries the GPU time reads 0 and shows "n/a".
- **Measure Scene Costs** — Godot has no per-object GPU breakdown at runtime, so
  `SceneCostProfiler` attributes cost **by experiment**: it hides one content category at
  a time (the `ProfilerGroups` node groups — vegetation / props / buildings / NPCs /
  terrain, tagged at spawn by `WorldBuilder`, `NPCSpawner`, `TerrainGenerator` — plus
  fog, glow, and sky toggled on the `Environment`), samples the average GPU time over 24
  frames (after 8 warm-up frames), restores the category from an exact snapshot, and
  lists each category's GPU-ms delta against the untouched baseline, ranked with percent
  bars (plus an "Unattributed" remainder). Sampling is paced by
  `RenderingServer.frame_post_draw`, which fires per rendered frame even while the tree
  is paused — and the paused tree is what makes the experiment clean (`DayNightCycle`
  can't fight the fog/glow toggles, physics can't observe hidden colliders). The
  **ranking** is the contract; absolute ms wander with iGPU clocks. Back/Esc are locked
  during a run; results are also dumped to stdout via `DebugLog.perf` (`[PERF]`) for
  pasting into PRs. If the GPU timer reads 0, the run falls back to wall-clock frame time
  (labelled "frame ms" — only meaningful when GPU-bound, since vsync flattens it).
- **Debug draw** (Normal / Overdraw / Wireframe): `Viewport.debug_draw` switches for
  visual diagnosis. These are only partially supported on the Compatibility renderer — an
  unsupported mode is a harmless no-op — and wireframe generation is enabled on panel
  open, so meshes created earlier may need a scene reload to show. Closing the panel
  always resets the mode.

## Build Mode (B hotkey)

`BuildModeController` is a lightweight in-world editor toggled with **B**. The mouse is freed; **Tab** opens/closes the asset palette, left-click acts on the world. (Tab replaced the old right-click palette toggle so the sculpt tool's right-click can lower terrain — see below.) A translucent ghost previews placement. Placements are persisted by "Save to Core": in the editor it authors the committable `res://ff27/data/build_layout.tres` (`BuildLayout` resource); at runtime it writes `user://build_mode_layout.json`. The user layout overrides the authored baseline on startup.

### Placement scale ( [ / ] )

While a placeable asset (prop or NPC) is selected, **[** shrinks and **]** grows the object about to be placed, so the same prop can be dropped in bigger or smaller variations. The scale is a uniform multiplier on the asset's catalogue base size (`SceneAssetRegistry` `scale`), held in `_place_scale` and clamped to 0.25×–4× with multiplicative steps. The ghost rescales live and the multiplier is stamped on each placement (`SCALE_META`), so it round-trips through "Save to Core" — `BuildPlacement.scale_mult` in the `.tres`, a `"scale"` field in the user JSON.

### Camera look & fly mode (build-mode movement)

Build mode no longer locks the view to a fixed angle. Because the cursor is freed for placement, the normal raw-motion free-look is suppressed and instead the camera is orbited by **dragging with the MIDDLE mouse button** (left/right stay free for the build tools). **Space** toggles a gravity-free **fly mode** (`PlayerController._fly_mode`): the body stops obeying gravity and floor-snap, and movement becomes full 3D — WASD follows the camera's full forward (so looking up/down flies up/down), **R** rises, **F** descends, Shift sprints (R/F are used rather than the usual E/Q so flight never collides with E = "interact"). Leaving build mode always drops fly mode and restores ground physics. (Both are handled in `PlayerController._handle_build_input`.)

### Ground-pinning on slopes & after terrain edits

Placed objects are seated by `_anchor_to_ground`, which samples the terrain height across the object's whole footprint (a `FOOTPRINT_SAMPLES`² grid, via `TerrainGenerator.get_height_at`) and rests the object's bottom on the **highest** sampled height. This models a body settling under **gravity** that is also **buoyed** out of the ground: the highest point under the footprint is the first surface a falling object contacts (so a floating object is pulled down onto the ground) and is the point that must clear the surface for nothing to stay buried (so a submerged object is lifted back to the surface). Seating at the *lowest* point instead — the previous behaviour — let raised terrain bulge up through the object so it read as submerged, and left it floating over dug-out hollows; the highest-point rule fixes both. `get_height_at` bilinearly samples the *deformed* vertex grid (base elevation + live sculpt offsets), i.e. the exact surface that is drawn. After any sculpt/flatten edit the controller calls `_reanchor_all_placements(center, radius)` so every object over the edited patch re-settles onto the reshaped ground instead of clipping into it or floating. This covers **both** hand-placed build-mode objects (children of `_spawn_root`, stamped `ASSET_ID_META`) **and** the procedurally built default scenery (children of `WorldBuilder`, stamped `WORLD_OBJECT_ID_META` — trees, rocks, buildings, NPCs, terminals, …), so the default world reacts to terrain edits exactly like hand-placed props. Re-anchoring is culled to objects whose footprint overlaps the brush (an axis-aligned `center ± (radius + footprint half-extent)` test, exact for the flatten square and generous for the sculpt circle), so untouched parts of the map never shift and the cost stays bounded regardless of object count.

### Palette tabs (Objects / Terrain / NPCs)

The Tab-toggled palette is a `TabContainer` with three tabs. Every cell still binds a single global index into `BuildModeController.ASSETS`, so selection, placement and serialisation are unchanged — the only thing the `category` field decides is which tab a cell lives under (a missing category defaults to **Objects**). Palette controls are focus-less so the **Tab** key is never swallowed by UI focus navigation and always toggles the palette.

- **Objects** — the props (barrel, trees, rock, bench, etc.).
- **Terrain** — the Terrain Sculpt, Plane Normalizer, and Delete tools (`"category": &"terrain"`), plus dedicated **Ground Paint**, **Vegetation**, and **Paths** sections (see below). The tab content is a single scroll holding four labelled sections — *Sculpt Tools*, *Ground Paint*, *Vegetation*, and *Paths* — separated by dividers (`BuildModeController._wrap_terrain_scroll`); a cell files under Vegetation when `_is_vegetation`, Paths when `_is_path`, Ground Paint when `_is_paint`, otherwise under Sculpt Tools.
- **NPCs** — one spawnable villager per guild (entries tagged `"category": &"npc"`), all sharing `npc.tscn` and differing only by guild colour and bark lines.

### NPC spawning

NPCs are placed exactly like props — translucent blue ghost at the cursor, left-click to commit, Delete tool removes them with the same red highlight — with one difference: instead of stripping the script to decor, a placed NPC **keeps its `NPCInteractable` script**. `_configure_npc()` assigns `npc_id` / `npc_name` / `guild` / `barks` *before* the node enters the tree, so `NPCInteractable._ready()` tints it to its guild and wires up its cycling barks; the result is a real, talk-to-able villager. Palette thumbnails are guild-tinted manually (`_tint_npc_thumbnail`) since the colouring script is stripped for the preview viewport. NPCs are serialised through the same `build_asset_id` layout pipeline as props and re-configured from their catalogue entry on restore.

### Terrain Sculpt tool

The palette's **Terrain** tab includes a **Terrain Sculpt** tool (shown as a plain sphere icon). It carries no scene — instead of spawning a prop it deforms the terrain mesh under the cursor (Valheim-style):

- **Hold Left** raises the ground; **Hold Right** carves it down. Sculpting runs continuously from `_process` while the button is held.
- **Scroll wheel** scales the brush radius (`_brush_radius`, world units); a translucent dome ghost previews the footprint.
- `TerrainGenerator.sculpt(center, radius, delta)` applies a smoothstep falloff to per-vertex `_height_offsets`, then `_rebuild_surface()` re-commits the `SurfaceTool` mesh **and** its trimesh collision from the same data, so collision never drifts.
- Deformation persists through the same build-layout pipeline: `BuildLayout.terrain_offsets` / `terrain_resolution` in the `.tres`, or a `"terrain"` block (`resolution` + flat `offsets`) in the user JSON. Restored via `TerrainGenerator.apply_height_offsets()`, which rejects data that doesn't match the current grid resolution.

### Plane Normalizer tool

The **Terrain** tab also includes a **Plane Normalizer** (shown as a flat green square slab icon) — a leveling brush that flattens the terrain across a flat *square* footprint rather than a round dome:

- **Hold Left** eases every terrain vertex inside the square toward the surface height under the cursor, converging the patch to a flat pad (held over ~0.5s). Driven continuously from `_process`.
- **Scroll wheel** scales the square's half-width (shares `_brush_radius` with the sculpt brush); a thin flat slab ghost previews the square footprint.
- `TerrainGenerator.flatten(center, half_extent, target_y, strength)` lerps each in-square vertex's `_height_offsets` toward the offset that lands it on `target_y` (hard square, no falloff), then rebuilds mesh + collision. It shares the same `SCULPT_OFFSET_LIMIT` clamp and persists through the same `terrain_offsets` pipeline as the sculpt tool.

### Ground Paint tool

The **Terrain** tab's **Ground Paint** section holds one swatch per ground colour. Like the brush tools they carry no scene — instead of spawning a prop they recolour the terrain's per-vertex colours under the cursor (the toon terrain material draws `use_vertex_color`):

- Five starter swatches ship in `SceneAssetRegistry` (`"tool": TOOL_PAINT`, each with a `paint_color`): **Sand** (tan), **Grass** (green), **Dirt** (brown), **Stone** (grey), **Snow** (white). Adding a colour is one new `ASSETS` entry.
- **Hold Left** paints; the brush eases every vertex in range toward the swatch colour, converging the patch to it as the button is held. Driven continuously from `_process`.
- **Scroll wheel** scales the brush radius (shares `_brush_radius` with the sculpt/flatten brushes); the dome ghost previews the footprint and is tinted with the active swatch colour so the ground colour about to be applied is obvious. Palette thumbnails are flat tiles in the swatch colour.
- `TerrainGenerator.paint(center, radius, color, strength)` applies a smoothstep falloff (full at centre, easing to the rim) times a 0–1 per-call blend weight, lerping each in-range vertex colour toward `color`, then rebuilds the surface. It touches colour only — heights (and therefore placement anchoring) are untouched.
- Painting persists through the same build-layout pipeline, stored independently of the sculpt height offsets: `BuildLayout.terrain_paint_colors` / `terrain_paint_resolution` in the `.tres`, or a `"terrain_paint"` block (`resolution` + a flat r,g,b triple per vertex) in the user JSON. Restored via `TerrainGenerator.apply_vertex_colors()`, which rejects data that doesn't match the current grid resolution.

### Vegetation painter & procedural vegetation

Trees, bushes, berry bushes, flowers and rocks are **not hand-placed** — they are procedurally
scattered by `WorldBuilder._build_vegetation()` wherever a per-vertex **vegetation mask** on
the terrain says they may grow, with each spawn's species chosen from the owning zone's
**vegetation table**. This makes biomes composable: the painted mask defines *where*
vegetation grows; the zone table (`ZoneData.VEGETATION_TABLES`, keyed by `Territory`, optionally
overridden per-map via `MapDefinition.vegetation_tables`) defines *what*.

- **Flowers.** Each territory has one uniquely-coloured signature flower in its vegetation table
  (Frostbloom / Imperial Poppy / Marsh Orchid / Highland Marigold / Crackweed Bloom). Like berry
  bushes they are also registered in `SceneAssetRegistry` so they're hand-placeable, and a
  scattered flower is **harvestable**: its `HarvestableFlower` script grants the matching flower
  material to the inventory on an `[E]` pick, then regrows the blossom after a cooldown (exactly
  as `HarvestableBush` does for berries). Flowers carry no harvest kind, so the axe/pickaxe ignore
  them — they're picked, not chopped.

- **The mask.** `TerrainGenerator` holds a per-vertex vegetation mask (0–1) parallel to its
  vertex-colour paint layer. It is **seeded from the zones**: each vertex starts at 1.0 where
  its territory has a non-empty vegetation table and 0.0 otherwise, so the world is vegetated out
  of the box. Every territory now carries at least its signature flower, so all zones seed at 1.0
  — the natural biomes (Pinefrost Mountain, Trashfighter Highlands, Murkwater Marsh) scatter their
  full mix of trees/bushes/flowers, while the built-up zones (Capitol, Parking Lot) grow **only**
  their one flower (their tables hold no trees or bushes). The painter edits this baseline.
- **The painter.** The **Terrain** tab's **Vegetation** section holds two brushes —
  *Vegetation* (paints coverage → 1) and *Clear Vegetation* (→ 0). Like the other terrain
  brushes they carry no scene; **Hold Left** eases the mask under the cursor toward the brush
  value with a smoothstep falloff, and the scroll wheel sizes the brush. While a Vegetation
  brush is selected a translucent green **overlay** (`TerrainGenerator`'s `VegetationOverlay`,
  alpha = mask) shows the painted layer. The scattered vegetation is **regenerated once per
  brush stroke** (on mouse-release / tool-switch / build-mode exit), not every frame.
- **The scatter.** `_build_vegetation()` tries candidates on a dense jittered grid
  (`VEG_SPACING = 1.4` world units × `WORLD_SCALE` — retuned from the 0.7 experiment after GPU
  profiling; `VEG_DENSITY` is a second, finer knob that scales the spawn probability without
  moving candidate positions); each survives only where the mask permits (the mask value acts
  as a spawn probability so painted edges thin out) and off the path corridors, then picks a
  species from the local zone's table. Every spawn gets a **random whole growth-unit size**
  (`SceneAssetRegistry`: 1 unit = 50% scale … 5 units = 250%, so the size disparity reads at a
  glance and IS the harvest yield), is stamped with its harvest kind so the axe/pickaxe and the
  Delete tool treat it like any scenery, and gets **distance culling**
  (`WorldBuilder.apply_distance_culling`: `visibility_range_end` on every mesh and label,
  `VEG_VISIBILITY_RANGE` = 200 world units) so the renderer skips far plants entirely — the
  pop is hidden inside the depth fog, whose day-phase density floor is tuned against the cull
  radius (see `DayNightCycle.PHASES`). `VegetationGrowth` advances every plant one unit — and
  sprouts fresh 1-unit plants — twice per day/night cycle, integrating
  `DayNightCycle.time_changed` so the time controls (speed / skips / pause) drive growth too
  (culling ranges are camera-distance based, so growth rescales never need them reapplied). It
  is deterministic for a given mask (dedicated `_veg_rng`), scattered **last** so its
  build-order ids occupy the tail of the range — a regeneration only reshuffles that tail,
  leaving every other object's id (and thus persisted deletions) stable. (Changing
  `VEG_SPACING` reshuffles that tail too, so persisted deletions of scattered plants
  re-resolve — the same accepted behavior as repainting the mask.)
- **Persistence.** The mask round-trips through the same build-layout pipeline as the sculpt
  offsets and ground paint: `BuildLayout.vegetation_mask` / `vegetation_resolution` in the
  `.tres`, or a `"vegetation"` block (`resolution` + a flat per-vertex value array) in the user
  JSON; restored via `TerrainGenerator.apply_vegetation_mask()`. The world reads the restored
  mask on its initial build (or is regenerated if it had already built).

### Printable paths (Path painter & procedural path NPCs)

"Printable paths" reuse the vegetation pipeline wholesale, swapping the scattered *object* for a
scattered *NPC*: paint a path and villagers appear on it. The painter brushes a second per-vertex
**path mask** on the terrain (parallel to the vegetation mask), and `WorldBuilder._build_path_npcs()`
scatters NPCs wherever that mask is set — but, crucially, it draws each spawn from **one global
table** rather than a per-zone one, so any villager can appear on **any** painted path regardless of
the zone beneath it.

- **The path table.** `NPCData.path_table()` returns a single flat list of NPC definitions — **one
  of each guild** — sourced from `SceneAssetRegistry`'s NPC catalogue entries (so "one of each of
  the NPCs" is defined in exactly one place). Unlike `NPCData.spawn_tables()` (which groups
  villagers *by* zone) the path table is zone-agnostic: WorldBuilder picks from it **uniformly** at
  each painted scatter point.
- **The mask.** `TerrainGenerator` holds a per-vertex path mask (0–1) parallel to the vegetation
  mask, but with **no zone-inherited default** — it starts all-zero, because paths are wholly
  painter-driven (nothing spawns until you paint). `paint_path` / `sample_path` / `apply_path_mask`
  mirror their vegetation counterparts.
- **The painter.** The **Terrain** tab's **Paths** section holds two brushes — *Path* (paints
  coverage → 1) and *Clear Path* (→ 0). **Hold Left** eases the mask under the cursor toward the
  brush value with a smoothstep falloff; the scroll wheel sizes the brush. While a Path brush is
  selected a translucent **tan** overlay (`TerrainGenerator`'s `PathOverlay`, alpha = mask) shows
  the painted layer. The scattered NPCs are **regenerated once per brush stroke** (on
  mouse-release / tool-switch / build-mode exit), not every frame.
- **The scatter.** `_build_path_npcs()` tries candidates on a jittered grid; each survives only
  where the mask permits (the mask value acts as a spawn probability, scaled down by
  `PATH_NPC_DENSITY` so a painted path is *sparsely peopled* rather than crowded), then draws an
  identity from the global path table and configures a real, talk-to-able villager exactly like
  `NPCSpawner`. Unlike vegetation it **keeps** candidates on path corridors — the painted path is
  where these NPCs belong. It is deterministic for a given mask (dedicated `_path_rng`).
- **Stable ids.** Path NPCs are scattered **last** (after vegetation), and both painters route
  their regeneration through `WorldBuilder._regenerate_scatter()`, which always rebuilds *both*
  scatter layers in the same fixed order (vegetation → path NPCs) at the tail of the build-order id
  range — so every non-scatter object's id (and thus persisted deletions) stays stable no matter
  which mask changed.
- **Persistence.** The path mask round-trips through the build-layout pipeline alongside the
  vegetation mask: `BuildLayout.path_mask` / `path_resolution` in the `.tres`, or a `"path"` block
  (`resolution` + a flat per-vertex value array) in the user JSON; restored via
  `TerrainGenerator.apply_path_mask()`.

### Delete tool

The **Terrain** tab also includes a **Delete** tool (shown as a red X icon) for removing objects from the overworld. Like the brush tools it carries no scene — it acts on existing objects instead of spawning one. It removes **two kinds** of object: hand-placed build-mode props *and* the procedural scenery `WorldBuilder` scatters (trees, rocks, buildings, gates, …):

- It has no ghost. Each frame `_update_object_hover()` (shared with the harvest tools) raycasts under the cursor (terrain mask, so it hits the solid props/scenery) and walks up from the collider via `_deletable_root()` to the removable root — either a direct child of `BuildModeObjects` (`_spawn_root`) stamped `build_asset_id`, or a direct child of `WorldBuilder` stamped `world_object_id`. Bare terrain and the boundary walls (whose ancestor is the unstamped `TerrainGenerator`) are ignored, so neither highlights or deletes.
- The hovered object is tinted with a **translucent red** highlight: every `MeshInstance3D` under it has its `material_override` stashed and swapped for `_delete_material` (unshaded, alpha `Color(1, 0.2, 0.2, 0.5)`); the originals are restored when the cursor moves off, the tool is deselected, or build mode exits.
- **Left-click** removes the highlighted object (`queue_free`). Removing build-mode placements just drops them from `_spawn_root`. Removing `WorldBuilder` scenery additionally records the object's `world_object_id` in `_deleted_world_ids`. (The removal step is shared with the harvest tools via `_remove_target()`.)
- **Persistence of scenery deletions.** `WorldBuilder` generates the world deterministically (fixed seed, fixed order) and, once finished, stamps every spawned object with its build-order index (`world_object_id`) and emits `world_built`. "Save to Core" writes the deleted-id set into the layout (`BuildLayout.deleted_world_ids` in the `.tres`, or a `"deleted_world_objects"` array in the user JSON). On the next launch the layout reloads the set and `BuildModeController._on_world_built()` re-removes the matching objects after `WorldBuilder` rebuilds — so deleted scenery stays gone. (Because the ids are positional build-order indices, they are only stable while the `WorldBuilder` content/order is unchanged.)

### Harvest tools (axe / pickaxe)

The **Terrain** tab also includes two **harvest** tools — **Harvest Wood** (an axe icon) and **Harvest Stone** (a pickaxe icon). They behave like the Delete tool — no scene, no ghost, hover-highlight-then-click on the object under the cursor — but instead of merely removing the object they *gather a resource* from it, and they only act on a matching kind of object.

- **Harvestable kinds.** Every harvestable object carries a `harvest_kind` meta (`SceneAssetRegistry.HARVEST_KIND_META`) recording whether it yields **wood** or **stone**. `WorldBuilder` stamps it on the scenery it scatters (trees + bushes → wood, rocks → stone) and `BuildModeController._stamp_harvest_kind()` stamps it on hand-placed props from the catalogue entry's `harvest` field, so both classify uniformly. Trees, bushes (plain, thorn and berry) chop as **wood**; rocks mine as **stone**. Other props carry no `harvest_kind` and can't be harvested.
- **Matching only.** Each harvest tool entry carries its own `harvest` kind plus a `yield_item`. `_harvest_target_under_cursor(kind)` resolves the deletable object under the cursor (reusing `_deletable_root()`) but returns it only when its `harvest_kind` matches the tool's — so the axe ignores rocks and the pickaxe ignores trees/bushes. A non-matching object isn't highlighted, which doubles as a "wrong tool" affordance.
- **Highlight + preview.** Matching objects are tinted with a **translucent green** highlight (`_harvest_material`, alpha `Color(0.3, 1, 0.4, 0.5)`) rather than the delete tool's red, so harvesting reads distinctly from deletion. `_active_highlight_material()` picks the colour by tool. While hovering, the build status line **previews the exact yield** ("Left-click harvests +N Wood").
- **Left-click** removes the object (via the shared `_remove_target()`, so scenery removals persist exactly like Delete's) **and** grants the object's **growth-unit count** of `yield_item` to the inventory (`InventoryManager.add_item`) — 50% scale = 1 unit … 250% = 5, exactly the previewed amount. A green **"+N Item" toast** (`_flash_harvest`) flashes on the build HUD on each successful harvest.
- Because harvesting routes removal through the same `_deleted_world_ids` bookkeeping as Delete, harvesting a piece of `WorldBuilder` scenery persists through "Save to Core" the same way a deletion does.

## Procedural NPC Spawning

The overworld's resident NPCs (villagers, quest givers) are **placed procedurally**, the same way
vegetation and terrain objects are scattered — not at hand-authored offsets. The reusable
`NPCSpawner` component (`ff27/scripts/npc_spawner.gd`, `class_name NPCSpawner`) owns the algorithm,
and `WorldBuilder._build_npcs()` simply delegates to it. This makes population composable: a
per-zone **spawn table** defines *which* villagers belong to a zone, and the spawner decides
*where* inside the zone each one stands.

- **The spawn table.** `NPCData.spawn_tables()` groups every entry in `NPCData.NPCS` by its `cell`
  field, yielding `cell_id → Array` of NPC definitions — each villager is "added to the spawn table
  for the zone it is in". A map may override the whole grouping via
  `MapDefinition.npc_spawn_tables` (same shape), exactly as `MapDefinition.vegetation_tables`
  overrides the vegetation tables, so different overworld maps can populate their zones with
  different villagers. The legacy `position_offset` field is now ignored.
- **One copy of each instance.** Unlike vegetation — which scatters many copies from a probability
  mask — the spawner places every NPC *exactly once*. It tracks spawned `npc_id`s and skips
  duplicates, so the spawn table is a set of unique villagers.
- **Anywhere in the zone.** For each NPC the spawner picks a random spot inside its zone's cell (a
  square `ZONE_HALF_EXTENT` half-width, matching `WorldBuilder`'s prop-scatter bound), retrying up
  to `PLACEMENT_ATTEMPTS` times to dodge path corridors before falling back to the zone centre. The
  villager is then turned to face the zone centre so a randomly-placed NPC still reads as "placed".
- **Reusable & decoupled.** The component never hard-codes map data — it reads per-map zone
  geometry through the `ZoneData` façade — and never reaches into the builder: `populate(host,
  anchor_to_ground, is_blocked)` takes the host's ground-anchoring and path-corridor primitives as
  **Callables**, so the same component populates any overworld map and any builder that exposes
  those two operations. Spawned NPCs are parented under the `host` (`WorldBuilder`), so they are
  stamped with `world_object_id`, deletable, and saved exactly like every other world object; the
  spawner node itself never enters the tree and is freed once placement finishes.
- **Deterministic.** A dedicated RNG (`NPC_SEED`) and a sorted zone-iteration order make the layout
  reproducible across launches, keeping `WorldBuilder`'s build-order ids — and therefore persisted
  scenery deletions — stable.

## Mushrooms (one-per-zone harvestables)

Each territory has one uniquely-coloured signature mushroom (Frostcap / Imperial Toadstool / Bog
Glowshroom / Scrapcap / Concrete Morel) that is **placed one-per-zone**, using the same model as NPC
spawning rather than the en-masse vegetation scatter the flowers use.

- **The spawn table.** `ZoneData.MUSHROOM_SPAWN_TABLES` maps each `Territory` to its mushroom asset
  id (a one-entry list, mirroring `VEGETATION_TABLES`' shape). `ZoneData.mushroom_spawn_tables()`
  returns it, honouring a per-map override (`MapDefinition.mushroom_spawn_tables`) exactly as the
  vegetation and NPC tables do. Asset ids must exist in `SceneAssetRegistry.ASSETS`.
- **The placement.** `WorldBuilder._build_mushrooms()` drops **one mushroom into each cell**,
  choosing the species from the cell's territory table and a random in-zone spot (path-corridor-
  dodging, falling back to the cell centre) — the same approach as `NPCSpawner`. A dedicated RNG
  (`MUSHROOM_SEED`) and sorted cell iteration keep the layout deterministic. Mushrooms are placed
  with the fixed-count objects (before the regenerated vegetation/path-NPC tail), so their build-
  order ids stay stable and persisted deletions survive a vegetation re-scatter.
- **Harvesting.** A placed mushroom keeps its `HarvestableMushroom` script (`harvestable_mushroom.gd`):
  press **[E]** to gather the cluster — the mushroom item is added to the inventory, the caps vanish
  (leaving the soil patch), and they regrow after a cooldown. This mirrors `HarvestableBush` (berries)
  and `HarvestableFlower` (blooms). Mushrooms carry **no** `harvest_kind`, so the axe/pickaxe ignore
  them; they're gathered, not chopped. They're also registered in `SceneAssetRegistry`, so they're
  hand-placeable in build mode (where, like every placed prop, the gameplay script is stripped — the
  gatherable behaviour lives on the `WorldBuilder`-placed copies).

## Terminal Interaction

StaticBody3D with Area3D proximity trigger. When player enters range: Label3D prompt "Press E to open CyberGIRL" + UI prompt. E key emits interaction_requested signal.

## CyberGIRL Integration

Opening: pause tree (get_tree().paused = true), show mouse, instance CyberGIRL menu into UILayer/CyberGIRLContainer. UILayer has process_mode = PROCESS_MODE_ALWAYS so menus work while tree is paused.

Closing: CyberGIRL emits close_requested → overworld controller removes CyberGIRL instance, unpauses tree, re-enables player input, captures mouse.

## Layer Transition Flow

3D World → E on terminal → CyberGIRL menu → Icons & Minions → Quickplay → Guild Select → Match → Post-game → Back chain → CyberGIRL menu → Back → 3D World resumes.

## Renderer

Compatibility (OpenGL 3.3). No advanced 3D features required for the current shell.

### Overworld performance budget

The Compatibility renderer does **no 3D batching** — every visible MeshInstance3D surface
is its own draw call — so the overworld's cost is dominated by *instance count ×
per-instance mesh count × tessellation*. The budgets and rules live in CLAUDE.md ("Scene
Efficiency Standards"); the enforcement points here are:

- **Primitive tessellation is always explicit.** Every SphereMesh / CylinderMesh /
  CapsuleMesh in the prop and NPC scenes sets `radial_segments` (and `rings`) — Godot's
  defaults (sphere 64×32 ≈ 4k tris) are ~25× what the flat-shaded toon look needs. Caps:
  spheres ≤ 12/6 (8/4 for small decorations like berries/petals), cylinders ≤ 10 (6 for
  thorn cones), capsules ≤ 10/4.
- **Scattered content is distance-culled at spawn.** `WorldBuilder.apply_distance_culling`
  sets `visibility_range_end` on every `GeometryInstance3D` under a scattered root
  (`VEG_VISIBILITY_RANGE` = 200 world units for vegetation/mushrooms,
  `NPC_VISIBILITY_RANGE` = 300 for path NPCs). Fade modes are disabled (the toon
  ShaderMaterial doesn't dither), so the pop is hidden by the depth fog —
  `DayNightCycle`'s day fog-density floor (0.0025) and the `ZONE_FOG_DENSITY_SCALE`
  minimum (0.5) are tuned against the cull radius; retune them together.
- **Scatter density knobs.** `VEG_SPACING` (candidate grid pitch, 1.4) and `VEG_DENSITY`
  (spawn-probability multiplier, 1.0). Sun **shadows stay disabled**
  (`DayNightCycle._resolve_environment`), fog stays exponential depth fog (never
  volumetric), and the static `Environment` properties (tonemap, adjustments, glow
  constants) are applied once per environment resolve (`_apply_static_environment`), not
  per frame.
- **Measure, don't guess:** Pause → Performance → "Measure Scene Costs" (see the
  Performance panel section) before and after any change that adds scene content.

Future performance work (documented, not yet built): MultiMesh impostors for vegetation
beyond the cull range (the far field currently just culls away); fewer decoration meshes
per bush (8 berries / 6 thorns could halve vegetation draw calls); merging each prop's
static meshes into a single ArrayMesh with a vertex-color toon path (the biggest
draw-call win, but it conflicts with per-part material overrides); and replacing the
per-plant `Area3D` interaction spheres with a single player-side proximity query if CPU
physics ever shows up in the panel (thousands of static bodies sit in the broadphase).

## Current State

Procedural festival overworld (terrain, guild HQs, NPCs, gates, chests, props) with a
day/night cycle and zone HUD. Vegetation (trees, bushes, rocks) is procedurally scattered
from a paintable per-zone vegetation mask rather than hand-placed. The overworld is now a **persistent shell over a swappable
map**: the player, camera, HUD, and managers are reused across maps while `MapRouter` hot-
swaps the ground plane + asset layout under `MapContainer`, with the current map persisted in
the save. To add an area, author a new `OverworldMap` scene (+ optional `MapDefinition`) and
register it in `MapRouter.map_scenes`. Future: portals/gates that call `load_map()`, and
generalising the zone grid beyond the fixed 3×3 layout.
