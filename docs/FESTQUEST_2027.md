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

Toggling snaps to the new mode while the pitch/zoom lerps in `_physics_process` smooth the transition. Leaving RTS restores the exact orbit angle and zoom the player last had (saved on entry). The active mode persists through save/load via `get_camera_state()` / `set_camera_state()` (`"mode"` key).

## Build Mode (B hotkey)

`BuildModeController` is a lightweight in-world editor toggled with **B**. The mouse is freed; right-click opens the asset palette, left-click acts on the world. A translucent ghost previews placement. Placements are persisted by "Save to Core": in the editor it authors the committable `res://ff27/data/build_layout.tres` (`BuildLayout` resource); at runtime it writes `user://build_mode_layout.json`. The user layout overrides the authored baseline on startup.

### Palette tabs (Objects / NPCs)

The right-click palette is a `TabContainer` with two tabs. Every cell still binds a single global index into `BuildModeController.ASSETS`, so selection, placement and serialisation are unchanged — the only thing the `category` field decides is which tab a cell lives under (a missing category defaults to **Objects**).

- **Objects** — the props (barrel, trees, rock, bench, etc.) plus the Terrain Sculpt and Delete tools.
- **NPCs** — one spawnable villager per guild (entries tagged `"category": &"npc"`), all sharing `npc.tscn` and differing only by guild colour and bark lines.

### NPC spawning

NPCs are placed exactly like props — translucent blue ghost at the cursor, left-click to commit, Delete tool removes them with the same red highlight — with one difference: instead of stripping the script to decor, a placed NPC **keeps its `NPCInteractable` script**. `_configure_npc()` assigns `npc_id` / `npc_name` / `guild` / `barks` *before* the node enters the tree, so `NPCInteractable._ready()` tints it to its guild and wires up its cycling barks; the result is a real, talk-to-able villager. Palette thumbnails are guild-tinted manually (`_tint_npc_thumbnail`) since the colouring script is stripped for the preview viewport. NPCs are serialised through the same `build_asset_id` layout pipeline as props and re-configured from their catalogue entry on restore.

### Terrain Sculpt tool

The palette includes a **Terrain Sculpt** tool (shown as a plain sphere icon) alongside the placeable props. It carries no scene — instead of spawning a prop it deforms the terrain mesh under the cursor (Valheim-style):

- **Hold Left** raises the ground; **Shift + Left** carves it down. Sculpting runs continuously from `_process` while the button is held.
- **Scroll wheel** scales the brush radius (`_brush_radius`, world units); a translucent dome ghost previews the footprint.
- `TerrainGenerator.sculpt(center, radius, delta)` applies a smoothstep falloff to per-vertex `_height_offsets`, then `_rebuild_surface()` re-commits the `SurfaceTool` mesh **and** its trimesh collision from the same data, so collision never drifts.
- Deformation persists through the same build-layout pipeline: `BuildLayout.terrain_offsets` / `terrain_resolution` in the `.tres`, or a `"terrain"` block (`resolution` + flat `offsets`) in the user JSON. Restored via `TerrainGenerator.apply_height_offsets()`, which rejects data that doesn't match the current grid resolution.

### Delete tool

The palette also includes a **Delete** tool (shown as a red X icon) for removing placed assets from the overworld. Like the sculpt tool it carries no scene — it acts on existing placements instead of spawning one:

- It has no ghost. Each frame `_update_delete_hover()` raycasts under the cursor (same terrain mask, so it hits the solid props) and walks up from the collider via `_placement_ancestor()` to the placement root — a direct child of `BuildModeObjects` (`_spawn_root`) stamped with `build_asset_id`.
- The hovered placement is tinted with a **translucent red** highlight: every `MeshInstance3D` under it has its `material_override` stashed and swapped for `_delete_material` (unshaded, alpha `Color(1, 0.2, 0.2, 0.5)`); the originals are restored when the cursor moves off, the tool is deselected, or build mode exits.
- **Left-click** removes the highlighted object (`queue_free`). Bare terrain and non-placement geometry are ignored. Since the deletion mutates the live scene, run "Save to Core" afterward to persist the new layout.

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
