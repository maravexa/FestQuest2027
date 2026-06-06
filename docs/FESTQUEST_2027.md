# FestQuest 2027 — 3D Overworld Architecture Reference

## Overview

Minimal 3D scene. Player walks around, interacts with terminals to open CyberGIRL. All game content is accessed THROUGH CyberGIRL (card game, RPG, deck builder, card editor). The 3D world is the hub.

## Scene Structure

```
ff27/
├── scenes/
│   └── overworld.tscn
├── scripts/
│   ├── overworld_controller.gd
│   ├── player_controller.gd
│   └── terminal.gd
└── assets/
```

## Player Controller

CharacterBody3D. Third-person camera (CameraPivot → Camera3D). WASD movement relative to camera yaw. Mouse look with pitch clamping. move_speed=5.0, mouse_sensitivity=0.003. Direction indicator (green cone at feet). Input disable/enable via set_input_enabled().

### Camera Modes (V hotkey)

Two camera modes toggled with **V** (`toggle_camera_mode` input action):

- **Orbit** (default): the third-person hybrid camera described above — free mouse-look with pitch clamping, scroll-zoom, and auto-center after sustained steady movement.
- **RTS / isometric**: a fixed steep overhead angle (`RTS_PITCH = -55°`) pulled wide (`RTS_DISTANCE = 16m`), like a standard real-time-strategy view. Mouse-look (yaw + pitch) is suspended so the camera stays level and pans with the player; scroll-zoom still works. Auto-center is disabled.

**Q** / **E** orbit the camera left / right around the player at a steady rate while held (`_apply_keyboard_camera_rotation`, `CAMERA_KEY_ROTATE_SPEED` rad/sec) — a keyboard alternative to mouse-look that works in **both** views (it is the only way to turn the otherwise mouse-look-suppressed RTS camera). Q matches a left-drag (increasing gimbal yaw), E a right-drag; a keyboard turn defers auto-center just as mouse-look does. Build mode is excluded (it runs its own MIDDLE-drag look and reserves keys for fly controls).

Toggling snaps to the new mode while the pitch/zoom lerps in `_physics_process` smooth the transition. Leaving RTS restores the exact orbit angle and zoom the player last had (saved on entry). The active mode persists through save/load via `get_camera_state()` / `set_camera_state()` (`"mode"` key).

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
- **Terrain** — the Terrain Sculpt, Plane Normalizer, and Delete tools (`"category": &"terrain"`), plus a dedicated **Ground Paint** section of colour swatches (see below). The tab content is a single scroll holding two labelled sections — *Sculpt Tools* and *Ground Paint* — separated by a divider (`BuildModeController._wrap_terrain_scroll`); a cell files under Ground Paint when its entry is a paint tool (`_is_paint`), otherwise under Sculpt Tools.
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

### Delete tool

The **Terrain** tab also includes a **Delete** tool (shown as a red X icon) for removing objects from the overworld. Like the brush tools it carries no scene — it acts on existing objects instead of spawning one. It removes **two kinds** of object: hand-placed build-mode props *and* the procedural scenery `WorldBuilder` scatters (trees, rocks, buildings, gates, …):

- It has no ghost. Each frame `_update_delete_hover()` raycasts under the cursor (terrain mask, so it hits the solid props/scenery) and walks up from the collider via `_deletable_root()` to the removable root — either a direct child of `BuildModeObjects` (`_spawn_root`) stamped `build_asset_id`, or a direct child of `WorldBuilder` stamped `world_object_id`. Bare terrain and the boundary walls (whose ancestor is the unstamped `TerrainGenerator`) are ignored, so neither highlights or deletes.
- The hovered object is tinted with a **translucent red** highlight: every `MeshInstance3D` under it has its `material_override` stashed and swapped for `_delete_material` (unshaded, alpha `Color(1, 0.2, 0.2, 0.5)`); the originals are restored when the cursor moves off, the tool is deselected, or build mode exits.
- **Left-click** removes the highlighted object (`queue_free`). Removing build-mode placements just drops them from `_spawn_root`. Removing `WorldBuilder` scenery additionally records the object's `world_object_id` in `_deleted_world_ids`.
- **Persistence of scenery deletions.** `WorldBuilder` generates the world deterministically (fixed seed, fixed order) and, once finished, stamps every spawned object with its build-order index (`world_object_id`) and emits `world_built`. "Save to Core" writes the deleted-id set into the layout (`BuildLayout.deleted_world_ids` in the `.tres`, or a `"deleted_world_objects"` array in the user JSON). On the next launch the layout reloads the set and `BuildModeController._on_world_built()` re-removes the matching objects after `WorldBuilder` rebuilds — so deleted scenery stays gone. (Because the ids are positional build-order indices, they are only stable while the `WorldBuilder` content/order is unchanged.)

## Terminal Interaction

StaticBody3D with Area3D proximity trigger. When player enters range: Label3D prompt "Press E to open CyberGIRL" + UI prompt. E key emits interaction_requested signal.

## CyberGIRL Integration

Opening: pause tree (get_tree().paused = true), show mouse, instance CyberGIRL menu into UILayer/CyberGIRLContainer. UILayer has process_mode = PROCESS_MODE_ALWAYS so menus work while tree is paused.

Closing: CyberGIRL emits close_requested → overworld controller removes CyberGIRL instance, unpauses tree, re-enables player input, captures mouse.

## Layer Transition Flow

3D World → E on terminal → CyberGIRL menu → Icons & Minions → Quickplay → Guild Select → Match → Post-game → Back chain → CyberGIRL menu → Back → 3D World resumes.

## Renderer

Compatibility (OpenGL 3.3). No advanced 3D features required for the current shell.

## Current State

Flat dark ground plane, blue capsule player, glowing terminal box. Functional vertical loop through all game layers. Future: multiple areas, NPCs, resource pickups, datashard drops.
