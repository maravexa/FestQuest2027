## BuildModeController — the Dev Menu, a lightweight in-world editor for the FF27
## overworld. (Renamed from "Build Menu" in the UI only — every internal identifier,
## meta key and save path keeps its build_* name, since those are save keys.)
##
## Toggled with the B key. While active the mouse is freed so the player can:
##   • Tab          → open/close the asset palette (a grid of square previews)
##   • Left-click   → spawn the selected asset on the terrain under the cursor
##   • Right-click  → with the sculpt tool, lowers terrain (left-click raises it);
##                    free for other tools
## A translucent "ghost" of the selected asset follows the cursor so the exact
## placement is always visible before committing.
##
## The palette thumbnails are rendered live from each prop scene through a small
## SubViewport, so no pre-baked preview images are required.
class_name BuildModeController
extends Node

## Catalogue of placeable assets. Sourced once from SceneAssetRegistry — the single
## place every buildable scene asset is registered — so the build menu, save/restore
## and (later) the procedural WorldBuilder all read the same list. `scale` matches how
## WorldBuilder sizes the same prop so hand-placed objects read at the same scale as
## the procedurally scattered ones.
const ASSETS: Array[Dictionary] = SceneAssetRegistry.ASSETS

## Terrain sculpt brush. Radius is in world units (terrain vertices sit 25u apart);
## the scroll wheel scales it. Strength is height change per second while held.
const SCULPT_TOOL_ID: StringName = SceneAssetRegistry.TOOL_SCULPT
## Plane Normalizer tool: levels the terrain across a flat square footprint under the
## cursor (Hold Left), easing every vertex in the square toward the cursor's height.
const FLATTEN_TOOL_ID: StringName = SceneAssetRegistry.TOOL_FLATTEN
## Smoothing brush: eases each vertex toward its neighbours' average height (Hold Left),
## melting sharp sculpt edges into rounded slopes.
const SMOOTH_TOOL_ID: StringName = SceneAssetRegistry.TOOL_SMOOTH
## Delete tool: highlights the object under the cursor in translucent red and removes it
## on left-click. Carries no scene — it acts on existing placements and world scenery.
const DELETE_TOOL_ID: StringName = SceneAssetRegistry.TOOL_DELETE
## Eyedropper: left-click samples the painted ground colour under the cursor into the
## custom swatch, then selects the Custom Color paint entry ready to brush it.
const EYEDROPPER_TOOL_ID: StringName = SceneAssetRegistry.TOOL_EYEDROPPER
## Ground-paint tool: brushes a swatch colour onto the terrain's vertex colours (Hold
## Left). Carries no scene; the swatch colour comes from each entry's paint_color.
const PAINT_TOOL_ID: StringName = SceneAssetRegistry.TOOL_PAINT
## Vegetation painter: brushes a 0–1 coverage value onto the terrain's vegetation mask (Hold
## Left). Carries no scene; the value comes from each entry's veg_value. WorldBuilder scatters
## vegetation only where the mask is set, so this tool defines where vegetation may grow.
const VEGETATION_TOOL_ID: StringName = SceneAssetRegistry.TOOL_VEGETATION
## Path painter: brushes a 0–1 coverage value onto the terrain's path mask (Hold Left). Carries no
## scene; the value comes from each entry's path_value. WorldBuilder scatters "path table" NPCs only
## where the mask is set, so this tool defines where path villagers may appear (the global path
## table defines who, regardless of zone).
const PATH_TOOL_ID: StringName = SceneAssetRegistry.TOOL_PATH
## Zone painter: hard-sets the Zone tab's selected territory onto the terrain's territory
## mask (Hold Left), fine-tuning the biome borders that fog and the vegetation scatter
## follow. Carries no scene; the zone_clear entry paints -1 (inherit the cell grid).
const ZONE_TOOL_ID: StringName = SceneAssetRegistry.TOOL_ZONE
## Harvest tool (axe / pickaxe): like Delete, removes the object under the cursor on
## left-click — but only when its harvest kind matches the tool's — and grants the tool's
## yield_item to the inventory. Carries no scene; acts on existing objects.
const HARVEST_TOOL_ID: StringName = SceneAssetRegistry.TOOL_HARVEST
## Meta key recording a harvestable object's kind (wood / stone). Stamped on hand-placed
## props here and on procedural scenery by WorldBuilder, so the harvest tools can classify
## the object under the cursor uniformly.
const HARVEST_KIND_META: StringName = SceneAssetRegistry.HARVEST_KIND_META
## Catalogue entries carrying this category sit under the palette's "NPCs" tab and,
## once placed, keep their NPCInteractable script so they are real, talkable NPCs.
const NPC_CATEGORY: StringName = SceneAssetRegistry.CATEGORY_NPC
## Functional placements (portals, spawn markers) sit under the "Travel" tab, keep their
## scripts, and carry per-placement config in EXTRA_META (persisted as BuildPlacement.extra).
const FUNCTIONAL_CATEGORY: StringName = SceneAssetRegistry.CATEGORY_FUNCTIONAL
## Meta key stamping a functional placement's config (a portal's target, a spawn's name).
const EXTRA_META: StringName = &"build_extra"
## Sculpt + delete tools file under the palette's "Terrain" tab. Everything without a
## category defaults to the "Objects" tab and is stripped to decor on placement.
const TERRAIN_CATEGORY: StringName = SceneAssetRegistry.CATEGORY_TERRAIN
const OBJECT_CATEGORY: StringName = SceneAssetRegistry.CATEGORY_OBJECT
## The harvest tools (axe / pickaxe) file under their own "Harvest" tab.
const HARVEST_CATEGORY: StringName = SceneAssetRegistry.CATEGORY_HARVEST
## Animated creatures (deer/fox/stag/wolf/horses) file under their own "Creatures" tab and, like
## NPCs, KEEP their script on placement so the dressed GLB wanders and animates.
const CREATURE_CATEGORY: StringName = SceneAssetRegistry.CATEGORY_CREATURE
const BRUSH_RADIUS_DEFAULT: float = 80.0
const BRUSH_RADIUS_MIN: float = 25.0
const BRUSH_RADIUS_MAX: float = 320.0
const BRUSH_RADIUS_STEP: float = 20.0     # world units per scroll tick
const BRUSH_STRENGTH: float = 45.0        # world units of height change per second held
## Plane Normalizer convergence rate: a per-second lerp factor toward the target height
## (scaled by frame delta, then clamped to 0–1), so a held flatten settles in ~0.5s.
const FLATTEN_STRENGTH: float = 6.0
## Ground-paint convergence rate: a per-second blend weight toward the swatch colour
## (scaled by frame delta, then clamped to 0–1), so a held brush settles in well under 1s.
const PAINT_STRENGTH: float = 8.0
## Vegetation-mask convergence rate: a per-second blend weight toward the brush's coverage
## value (scaled by frame delta, then clamped to 0–1), so a held brush settles in well under 1s.
const VEG_PAINT_STRENGTH: float = 8.0
## Path-mask convergence rate: a per-second blend weight toward the brush's coverage value (scaled
## by frame delta, then clamped to 0–1), so a held brush settles in well under 1s.
const PATH_PAINT_STRENGTH: float = 8.0
## Smooth-brush convergence rate: a per-second lerp factor toward each vertex's
## neighbour-average height (scaled by frame delta, then clamped to 0–1).
const SMOOTH_STRENGTH: float = 4.0

## Brush strength multiplier (Shift+Scroll with any brush selected): scales every brush's
## per-second strength so heavy reshaping and delicate touch-ups use the same tools.
const STRENGTH_MULT_MIN: float = 0.25
const STRENGTH_MULT_MAX: float = 4.0
const STRENGTH_MULT_STEP: float = 1.25

## Placement yaw step per Z / X press (Shift = fine step), in degrees.
const PLACE_ROTATE_STEP_DEG: float = 15.0
const PLACE_ROTATE_FINE_DEG: float = 5.0

## Terrain (and previously-placed props) live on physics layer 1 — the placement
## ray only cares about that layer.
const TERRAIN_MASK: int = 1
const THUMB_SIZE: int = 96
const PALETTE_COLUMNS: int = 8
## The palette's scrollable asset area is capped to this size: any tab with more cells than
## fit simply scrolls instead of forcing the panel (and its minimum size) to grow to hold
## them all. Sized to claim a good chunk of the 1920×1080 frame (roughly half of it once the
## title / buttons / margins are added) without ever covering the whole screen.
const PALETTE_VIEW_WIDTH: int = 920
const PALETTE_VIEW_HEIGHT: int = 600

## Where hand-placed layouts are persisted, keyed by map id ("%s") so each map keeps its
## own placements. This lives in user:// so it survives game restarts (res:// is read-only
## in an exported build). Restored on startup and after every map swap.
const LAYOUT_PATH_TEMPLATE: String = "user://build_mode_layout_%s.json"
## The authored, committable layout (per map). When running from the Godot editor "Save to
## Core" writes this .tres so placements become shipped content; at runtime it is
## the baseline that loads on startup (overridden by the player's user:// layout).
const LAYOUT_RES_DIR: String = "res://ff27/data/"
const LAYOUT_RES_PATH_TEMPLATE: String = "res://ff27/data/build_layout_%s.tres"
## Meta key stamped on every placed object so the layout can be serialised and so
## the ghost (which carries no such stamp) is never mistaken for a placement.
const ASSET_ID_META: StringName = &"build_asset_id"
## Meta key stamped on every placed object with its scale multiplier (relative to the
## asset's catalogue base scale), so per-placement size variations survive save/restore.
const SCALE_META: StringName = &"build_scale_mult"
## Meta key marking a placed BUILDING PIECE (wall/floor/post/roof). Such pieces are placed FREE (snapped
## to other pieces, never re-anchored to the ground) so floors stay flat over uneven terrain; the
## terrain-edit re-anchor pass skips them.
const BUILD_PIECE_META: StringName = &"build_piece"

## Placement scale ([ shrinks, ] grows): a uniform multiplier on the selected asset's
## catalogue base scale so the same prop can be dropped in bigger or smaller variations.
## Steps are multiplicative so each press changes the size by a constant ratio.
const PLACE_SCALE_MIN: float = 0.25
const PLACE_SCALE_MAX: float = 4.0
const PLACE_SCALE_STEP: float = 1.15

## Ground-pinning footprint sample density (per axis). Placed objects are seated at the
## HIGHEST terrain height sampled across this grid under their footprint — the surface
## point a falling object first contacts (gravity) and the point that must clear the
## ground so nothing stays buried (buoyancy). Seating at the lowest point instead would
## let raised terrain bulge up through the object (submerged) and leave it floating over
## dug-out hollows.
const FOOTPRINT_SAMPLES: int = 5

## Whether build mode is currently engaged. Read by OverworldController so the
## I-key (CyberGIRL) shortcut stands down while building.
var active: bool = false

var _selected_index: int = -1
var _ghost: Node3D = null
## Current placement scale multiplier, adjusted with the [ and ] keys. Applied to the
## ghost preview and stamped on each placement so its size variation is persisted.
var _place_scale: float = 1.0
## Current placement yaw (radians), stepped with Z / X. Applied to the ghost preview and
## stamped on each placement; persists across placements so rows of props line up.
var _place_rotation: float = 0.0
## Snap-to-grid (Valheim-style) for placement: when on, a placed/ghosted object's XZ is rounded to
## the _snap_grid lattice so walls and floors line up. Toggled with K; grid size stepped with , / .
var _snap_enabled: bool = false
var _snap_grid: float = 2.0
const SNAP_GRID_MIN: float = 0.5
const SNAP_GRID_MAX: float = 8.0
## Auto-snap (toggle, L): when placing a building piece next to an existing one, snap it EDGE-TO-EDGE
## and aligned with the piece under the cursor (using each piece's own footprint), so docks / floors
## extend cleanly into a continuous structure. Takes priority over the fixed grid snap when hovering a
## piece. On by default (it only kicks in when you point at an existing piece).
var _autosnap: bool = true
## Current brush strength multiplier (Shift+Scroll), applied to every brush's strength.
var _strength_mult: float = 1.0
## The colour the eyedropper last sampled; brushed by the "Custom Color" paint swatch.
var _custom_paint_color: Color = Color.WHITE
## Mask-overlay cycle driven by the G key: 0 = tool-driven only, 1 = vegetation,
## 2 = path, 3 = both. Lets the painted layers be inspected with any tool selected.
var _overlay_cycle: int = 0
## The destination the next placed portal travels to, chosen from the target dialog that
## opens when the portal asset is selected: {"target_map_id": String, "target_spawn": String}.
var _pending_portal_target: Dictionary = {}

## The work-in-progress generation config edited in the Map Maker sub-panel (Dev Menu → Maps
## → Map Maker). Lazily created; its controls mutate it in place and rebuild the panel. When
## the player commits, it is encoded into an `infinite_<seed>_<token>` map id.
var _map_maker_config: MapGenConfig = null

var _player: CharacterBody3D = null
var _camera: Camera3D = null
var _spawn_root: Node3D = null
var _terrain: TerrainGenerator = null
## The procedural world. The Delete tool can also remove its scenery (trees, rocks,
## buildings, gates); those removals are recorded in `_deleted_world_ids` and replayed
## after WorldBuilder rebuilds on the next launch so they persist through "Save to Core".
var _world_builder: WorldBuilder = null
var _brush_radius: float = BRUSH_RADIUS_DEFAULT
## True while a vegetation brush stroke is in progress (left button held with the Vegetation
## tool). When the stroke ends the world's vegetation is regenerated from the edited mask, so
## the regeneration cost is paid once per stroke rather than every painted frame.
var _veg_stroke_active: bool = false
## True while a path brush stroke is in progress (left button held with the Path tool). When the
## stroke ends the world's path NPCs are regenerated from the edited mask, so the regeneration cost
## is paid once per stroke rather than every painted frame (mirrors _veg_stroke_active).
var _path_stroke_active: bool = false
## True while a zone brush stroke is in progress (left button held with the Zone painter). When
## the stroke ends the vegetation is regenerated (species follow the repainted borders) and the
## local fog refreshes, so both costs are paid once per stroke (mirrors _veg_stroke_active).
var _zone_stroke_active: bool = false
## The territory the Zone painter brushes, chosen from the Dev Menu Zone tab's selector
## (mirrors how _custom_paint_color feeds the Custom Color swatch).
var _zone_paint_territory: int = ZoneData.Territory.PARKING_LOT

var _ui_layer: CanvasLayer = null
var _status_label: Label = null
## Transient "+N Item" readout shown when a harvest tool gathers resources, and the tween
## that fades it (killed before each new flash so rapid harvests don't fight over it).
var _harvest_toast: Label = null
var _harvest_toast_tween: Tween = null
var _palette_layer: CanvasLayer = null
var _palette_panel: Control = null
var _save_button: Button = null
## The "Maps" travel panel: lists authored maps, the current procedural map's dungeons, and
## the "new procedural / blank map" starters. Rebuilt every time it opens. The same panel
## chrome doubles as the portal target chooser (retitled per use).
var _maps_layer: CanvasLayer = null
var _maps_list: VBoxContainer = null
var _maps_title: Label = null

var _thumb_root: Node = null
var _thumb_textures: Array[Texture2D] = []

## The always-on performance HUD overlay, toggled from the Performance tab. Created
## lazily on first toggle and parented to this controller (which lives in the persistent
## shell), so it survives map swaps and stays visible after leaving dev mode.
var _perf_hud: PerfHud = null
## Live FPS readout on the Performance tab, refreshed at 4 Hz while the palette is open.
var _perf_fps_label: Label = null
var _perf_refresh_accum: float = 0.0

var _ghost_material: StandardMaterial3D = null

## Delete-tool hover state. `_delete_hover` is the placement currently under the
## cursor (a direct child of `_spawn_root`); while highlighted its meshes wear
## `_delete_material` and their originals are stashed in `_delete_saved_materials`
## so they can be restored when the cursor moves off (or the tool is deselected).
var _delete_material: StandardMaterial3D = null
var _delete_hover: Node3D = null
var _delete_saved_materials: Dictionary = {}

## The translucent green highlight worn by an object the harvest tool can chop/mine
## (parallels `_delete_material`, but green so harvesting reads distinctly from deletion).
var _harvest_material: StandardMaterial3D = null

## Build-order ids of WorldBuilder scenery the Delete tool has removed (used as a set:
## id -> true). Persisted by "Save to Core" and replayed in `_on_world_built` after the
## world regenerates, so deleted scenery stays gone across restarts.
var _deleted_world_ids: Dictionary = {}

## Undo / redo (Ctrl+Z / Ctrl+Y). Each entry is a Dictionary describing one edit:
##   {"kind": &"heights"|&"colors"|&"veg"|&"path"|&"territory", "before": ..., "after": ...} —
##     a brush stroke, captured as full-array snapshots at stroke start / end;
##   {"kind": &"place", "node": Node3D} — a placement (undo detaches it, redo re-attaches);
##   {"kind": &"remove", "node": Node3D, "world_id": int, "to_world": bool} — a delete /
##     harvest (removed nodes are DETACHED, not freed, so undo can resurrect the exact node;
##     world_id ≥ 0 marks WorldBuilder scenery whose persisted-deletion flag toggles too).
## Capped at UNDO_LIMIT; cleared (and detached nodes freed for real) on a map swap.
const UNDO_LIMIT: int = 40
var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []
## True while a sculpt / flatten / smooth (heights) or ground-paint (colors) stroke is in
## progress, mirroring _veg_stroke_active so each stroke lands one undo entry.
var _height_stroke_active: bool = false
var _paint_stroke_active: bool = false
## The array snapshot taken at the start of the in-progress brush stroke (only one brush
## stroke can be active at a time).
var _stroke_before: Variant = null


func _ready() -> void:
	_build_ghost_material()
	_build_delete_material()
	_build_harvest_material()
	# Defer setup one frame so the player/terrain are present in the tree.
	call_deferred("_setup")


func _setup() -> void:
	# The active map's world nodes are resolved through MapContext (the shell→map seam)
	# rather than fixed sibling paths, so build mode keeps working once maps are nested
	# under a swappable container.
	var ctx: MapContext = MapContext.instance

	_player = ctx.player if ctx else get_tree().get_first_node_in_group("player") as CharacterBody3D
	if _player:
		_camera = _player.get_node_or_null("CameraGimbal/CameraArm/Camera3D") as Camera3D

	# The terrain sculpt tool deforms this node. Resolved here so _restore_layout
	# (below) can replay saved terrain edits onto it.
	_terrain = ctx.terrain if ctx else null

	# The procedural world, so the Delete tool can target its scenery and persisted
	# scenery deletions can be replayed once it finishes generating.
	_world_builder = ctx.world_builder if ctx else null

	# A dedicated container keeps hand-placed objects (and the ghost) tidy and
	# easy to clear or, later, serialise. Parented under the active map's root so a
	# map swap frees the placements along with the rest of the map subtree.
	_spawn_root = Node3D.new()
	_spawn_root.name = "BuildModeObjects"
	var placement_parent: Node = ctx.map_root if ctx and ctx.map_root else get_parent()
	placement_parent.add_child(_spawn_root)

	_build_thumbnails()
	_build_ui()
	_restore_layout()

	# Replay any persisted scenery deletions once WorldBuilder has finished generating.
	# It builds deferred (after this _setup), so connect to its completion signal; if it
	# somehow already finished, apply immediately.
	if _world_builder:
		_world_builder.world_built.connect(_on_world_built)
		if _world_builder.is_world_built():
			_on_world_built()

	# Re-bind to the next map when the router swaps the active map out from under us.
	if MapContext.instance and not MapContext.instance.map_changed.is_connected(_on_map_changed):
		MapContext.instance.map_changed.connect(_on_map_changed)


# ── Map swap ──────────────────────────────────────────────────────────────────

## The active map's id, used to key per-map build layouts. "default" before any map registers.
func _current_map_id() -> StringName:
	var ctx: MapContext = MapContext.instance
	if ctx and ctx.active_map:
		return ctx.active_map.map_id
	return &"default"


func _layout_json_path() -> String:
	return LAYOUT_PATH_TEMPLATE % _current_map_id()


func _layout_res_path() -> String:
	return LAYOUT_RES_PATH_TEMPLATE % _current_map_id()


## A map swap freed the previous map — and with it our _spawn_root and the terrain / world
## builder it pointed at. Rebind to the incoming map and replay its saved layout. (Swaps are
## expected during normal gameplay, i.e. while build mode is inactive.)
func _on_map_changed() -> void:
	var ctx: MapContext = MapContext.instance
	if ctx == null:
		return
	_terrain = ctx.terrain
	_world_builder = ctx.world_builder
	_deleted_world_ids.clear()
	# Zone-profile edits are per map, like the masks — drop them with the outgoing map.
	ZoneProfiles.clear_runtime()
	# History references the outgoing map's nodes and terrain — drop it (freeing any
	# detached nodes it still owns).
	_clear_undo_history()

	# The old _spawn_root went away with the old map; make a fresh one under the new map.
	_spawn_root = Node3D.new()
	_spawn_root.name = "BuildModeObjects"
	if ctx.map_root:
		ctx.map_root.add_child(_spawn_root)

	_restore_layout()

	if _world_builder:
		if not _world_builder.world_built.is_connected(_on_world_built):
			_world_builder.world_built.connect(_on_world_built)
		if _world_builder.is_world_built():
			_on_world_built()


# ── Input ─────────────────────────────────────────────────────────────────────

func _unhandled_input(event: InputEvent) -> void:
	# Paused means CyberGIRL (or another layer) is on top — stay out of the way.
	if get_tree().paused:
		return

	# Remappable toggle (KeybindManager seeds B). is_action_pressed ignores key echo.
	if event.is_action_pressed(&"build_toggle"):
		_toggle_build_mode()
		get_viewport().set_input_as_handled()
		return

	if not active:
		return

	# Tab opens/closes the asset palette. (It replaces the old right-click toggle, which
	# now stays free so the sculpt tool can use right-click to lower terrain.) The palette
	# controls are all focus-less, so Tab is never swallowed by UI focus navigation and
	# reaches us here even while the palette is open.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB:
		_toggle_palette()
		get_viewport().set_input_as_handled()
		return

	# [ shrinks / ] grows the object about to be placed, so the same prop can be dropped
	# in bigger or smaller variations. Only meaningful for placeable assets (props/NPCs) —
	# the brush and delete tools spawn nothing to scale.
	if event is InputEventKey and event.pressed and not event.echo \
			and (event.keycode == KEY_BRACKETLEFT or event.keycode == KEY_BRACKETRIGHT):
		if _is_placeable(_selected_index):
			_adjust_place_scale(PLACE_SCALE_STEP if event.keycode == KEY_BRACKETRIGHT else 1.0 / PLACE_SCALE_STEP)
		get_viewport().set_input_as_handled()
		return

	# Z / X rotate the object about to be placed (Shift = fine steps). Ctrl is excluded so
	# Ctrl+Z stays undo. Remappable via KeybindManager.
	if event is InputEventKey and event.pressed and not event.echo and not event.ctrl_pressed \
			and not _palette_layer.visible \
			and (event.is_action(&"build_rotate_left") or event.is_action(&"build_rotate_right")):
		if _is_placeable(_selected_index):
			var step: float = deg_to_rad(PLACE_ROTATE_FINE_DEG if event.shift_pressed else PLACE_ROTATE_STEP_DEG)
			_adjust_place_rotation(step if event.is_action(&"build_rotate_left") else -step)
		get_viewport().set_input_as_handled()
		return

	# Ctrl+Z undoes the last edit; Ctrl+Y (or Ctrl+Shift+Z) redoes it. (The rotate block
	# above excludes Ctrl-modified keys, so a Ctrl+Z never also rotates.)
	if event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed:
		if event.keycode == KEY_Z and not event.shift_pressed:
			_flush_active_strokes()
			_undo()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_Y or (event.keycode == KEY_Z and event.shift_pressed):
			_redo()
			get_viewport().set_input_as_handled()
			return

	# G cycles the mask overlays (vegetation / path / both / off) regardless of which tool
	# is selected, so the painted layers can be inspected while sculpting or placing.
	if event is InputEventKey and event.pressed and not event.echo and not _palette_layer.visible \
			and event.is_action(&"build_overlay_cycle"):
		_overlay_cycle = (_overlay_cycle + 1) % 4
		_update_veg_overlay()
		_update_path_overlay()
		_update_status()
		get_viewport().set_input_as_handled()
		return

	# Building editor: K toggles snap-to-grid, , / . shrink/grow the grid, M saves the current hand-
	# placed objects as a reusable structure (BuildingDefinition → res://ff27/data/buildings/).
	if event is InputEventKey and event.pressed and not event.echo and not event.ctrl_pressed \
			and not _palette_layer.visible:
		if event.keycode == KEY_K:
			_snap_enabled = not _snap_enabled
			_flash_message("Snap-to-grid: %s  (grid %.1f — , / . to resize)" % ["ON" if _snap_enabled else "OFF", _snap_grid])
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_COMMA or event.keycode == KEY_PERIOD:
			var factor: float = (1.0 / 1.5) if event.keycode == KEY_COMMA else 1.5
			_snap_grid = clampf(_snap_grid * factor, SNAP_GRID_MIN, SNAP_GRID_MAX)
			_flash_message("Snap grid: %.1f" % _snap_grid)
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_L:
			_autosnap = not _autosnap
			_flash_message("Auto-snap (edge align): %s" % ["ON" if _autosnap else "OFF"])
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_M:
			_open_structure_name_dialog()
			get_viewport().set_input_as_handled()
			return

	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				# Clicks on the palette are consumed by the palette controls before
				# reaching here; any left-click we see is an action on the world.
				if not _palette_layer.visible:
					# The brush tools (sculpt / flatten) are driven continuously from
					# _process while the button is held; delete removes the hovered
					# object; the eyedropper samples; props place on press.
					if _is_delete(_selected_index):
						_try_delete()
					elif _is_harvest(_selected_index):
						_try_harvest()
					elif _is_eyedropper(_selected_index):
						_sample_color_under_cursor()
					elif not _is_brush(_selected_index):
						_try_place()
					get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_UP:
				# With a brush tool: grow the brush (Shift: raise its strength instead). With a placeable
				# asset: ROTATE the object to place (Shift = fine step). The third-person/build camera zoom
				# is intentionally NOT on the wheel in build mode. The palette consumes the wheel itself
				# (so its list scrolls) when open.
				if not _palette_layer.visible:
					if _is_brush(_selected_index):
						if event.shift_pressed:
							_adjust_strength_mult(STRENGTH_MULT_STEP)
						else:
							_adjust_brush_radius(BRUSH_RADIUS_STEP)
					elif _is_placeable(_selected_index):
						_adjust_place_rotation(deg_to_rad(PLACE_ROTATE_FINE_DEG if event.shift_pressed else PLACE_ROTATE_STEP_DEG))
					get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_DOWN:
				if not _palette_layer.visible:
					if _is_brush(_selected_index):
						if event.shift_pressed:
							_adjust_strength_mult(1.0 / STRENGTH_MULT_STEP)
						else:
							_adjust_brush_radius(-BRUSH_RADIUS_STEP)
					elif _is_placeable(_selected_index):
						_adjust_place_rotation(-deg_to_rad(PLACE_ROTATE_FINE_DEG if event.shift_pressed else PLACE_ROTATE_STEP_DEG))
					get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not active or get_tree().paused:
		return
	# Free the cursor only while a build menu panel is open; otherwise keep it captured for mouse-look.
	# Synced every frame so all the panel toggles scattered through this file are covered in one place.
	_sync_build_cursor()
	# Keep the Performance tab's live readout fresh while the palette is open.
	if _palette_layer.visible:
		_refresh_perf_tab(delta)
	# The delete and harvest tools highlight the object under the cursor instead of a
	# ghost prop.
	if _is_delete(_selected_index) or _is_harvest(_selected_index):
		_update_object_hover()
		return
	_update_ghost()
	# The brush tools deform the terrain continuously while a mouse button is held.
	if _palette_layer.visible:
		return
	if _is_sculpt(_selected_index):
		# Left raises the ground; right lowers it (Valheim-style raise vs pickaxe).
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_begin_height_stroke()
			_sculpt_at_cursor(delta, 1.0)
		elif Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
			_begin_height_stroke()
			_sculpt_at_cursor(delta, -1.0)
		elif _height_stroke_active:
			_end_height_stroke()
	elif _is_flatten(_selected_index) or _is_smooth(_selected_index):
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_begin_height_stroke()
			if _is_flatten(_selected_index):
				_flatten_at_cursor(delta)
			else:
				_smooth_at_cursor(delta)
		elif _height_stroke_active:
			_end_height_stroke()
	elif _is_paint(_selected_index):
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			if not _paint_stroke_active:
				_paint_stroke_active = true
				_begin_stroke(&"colors")
			_paint_at_cursor(delta)
		elif _paint_stroke_active:
			_paint_stroke_active = false
			_end_stroke(&"colors")
	elif _is_vegetation(_selected_index):
		# Paint the vegetation mask while held; regenerate the scattered vegetation once the
		# stroke ends so the world reflects the edited mask without rebuilding every frame.
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			if not _veg_stroke_active:
				_veg_stroke_active = true
				_begin_stroke(&"veg")
			_paint_vegetation_at_cursor(delta)
		elif _veg_stroke_active:
			_veg_stroke_active = false
			_end_stroke(&"veg")
			_regenerate_vegetation()
	elif _is_path(_selected_index):
		# Paint the path mask while held; regenerate the scattered path NPCs once the stroke ends
		# so the world reflects the edited mask without rebuilding every frame (mirrors vegetation).
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			if not _path_stroke_active:
				_path_stroke_active = true
				_begin_stroke(&"path")
			_paint_path_at_cursor(delta)
		elif _path_stroke_active:
			_path_stroke_active = false
			_end_stroke(&"path")
			_regenerate_path_npcs()
	elif _is_zone(_selected_index):
		# Paint the territory mask while held; once the stroke ends, regenerate the vegetation
		# (species follow the repainted borders) and refresh the fog where the player stands.
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			if not _zone_stroke_active:
				_zone_stroke_active = true
				_begin_stroke(&"territory")
			_paint_zone_at_cursor()
		elif _zone_stroke_active:
			_zone_stroke_active = false
			_end_stroke(&"territory")
			_regenerate_vegetation()
			_refresh_local_fog()


## True when the asset at `index` is the terrain-sculpt tool — it has no scene and
## deforms the world under the cursor instead of spawning a prop.
func _is_sculpt(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("tool", &"") == SCULPT_TOOL_ID


## True when the asset at `index` is the Plane Normalizer tool — flattens the terrain
## across a square footprint under the cursor.
func _is_flatten(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("tool", &"") == FLATTEN_TOOL_ID


## True when the asset at `index` is the smoothing brush — eases vertices toward their
## neighbours' average height instead of spawning a prop.
func _is_smooth(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("tool", &"") == SMOOTH_TOOL_ID


## True when the asset at `index` is the eyedropper — left-click samples the painted
## ground colour under the cursor instead of spawning a prop.
func _is_eyedropper(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("tool", &"") == EYEDROPPER_TOOL_ID


## True when the asset at `index` spawns a prop/NPC on click (i.e. it is not one of the
## tools). Scale ([ / ]) and rotation (Z / X) only apply to these.
func _is_placeable(index: int) -> bool:
	return index >= 0 and not ASSETS[index].has("tool")


## True when the asset at `index` is a ground-paint swatch — it has no scene and brushes
## its paint_color onto the terrain's vertex colours instead of spawning a prop.
func _is_paint(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("tool", &"") == PAINT_TOOL_ID


## True when the asset at `index` is a vegetation brush — it has no scene and brushes a
## coverage value onto the terrain's vegetation mask instead of spawning a prop.
func _is_vegetation(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("tool", &"") == VEGETATION_TOOL_ID


## The coverage value (0 = clear, 1 = plant) a vegetation brush paints. 1.0 when the entry
## carries no veg_value (shouldn't happen for a vegetation tool, but keeps callers total).
func _veg_value_of(index: int) -> float:
	if index < 0:
		return 1.0
	return float(ASSETS[index].get("veg_value", 1.0))


## True when the asset at `index` is a path brush — it has no scene and brushes a coverage value
## onto the terrain's path mask instead of spawning a prop.
func _is_path(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("tool", &"") == PATH_TOOL_ID


## The coverage value (0 = clear, 1 = path) a path brush paints. 1.0 when the entry carries no
## path_value (shouldn't happen for a path tool, but keeps callers total).
func _path_value_of(index: int) -> float:
	if index < 0:
		return 1.0
	return float(ASSETS[index].get("path_value", 1.0))


## True when the asset at `index` is a zone brush — it has no scene and hard-sets a
## territory id onto the terrain's territory mask instead of spawning a prop.
func _is_zone(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("tool", &"") == ZONE_TOOL_ID


## The territory id a zone brush paints: -1 (inherit the cell grid) for the clear entry,
## else the Zone tab's selected territory.
func _zone_value_of(index: int) -> int:
	if index >= 0 and bool(ASSETS[index].get("zone_clear", false)):
		return -1
	return _zone_paint_territory


## True for any terrain brush (sculpt, flatten, smooth, paint, vegetation, path or zone). All
## share the cursor footprint ghost, the scroll-wheel brush sizing / Shift-scroll strength, and
## the "no prop placement on left-click" path.
func _is_brush(index: int) -> bool:
	return _is_sculpt(index) or _is_flatten(index) or _is_smooth(index) or _is_paint(index) \
			or _is_vegetation(index) or _is_path(index) or _is_zone(index)


## The swatch colour a paint tool brushes onto the terrain. The "Custom Color" swatch reads
## the live eyedropper-sampled colour instead of its catalogue placeholder. White when the
## entry carries no paint_color (shouldn't happen for a paint tool, but keeps callers total).
func _paint_color_of(index: int) -> Color:
	if index < 0:
		return Color.WHITE
	if bool(ASSETS[index].get("custom_color", false)):
		return _custom_paint_color
	return ASSETS[index].get("paint_color", Color.WHITE)


## True when the asset at `index` is the delete tool — it has no scene and removes
## the placed object under the cursor instead of spawning a prop.
func _is_delete(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("tool", &"") == DELETE_TOOL_ID


## True when the asset at `index` is a harvest tool (axe / pickaxe) — it has no scene and,
## like delete, acts on the object under the cursor instead of spawning a prop.
func _is_harvest(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("tool", &"") == HARVEST_TOOL_ID


## The harvest kind (wood / stone) a harvest tool acts on. Empty for non-harvest tools.
func _harvest_kind_of(index: int) -> StringName:
	if index < 0:
		return &""
	return StringName(ASSETS[index].get("harvest", &""))


## True when the asset at `index` is an NPC — placed like a prop but keeps its
## NPCInteractable script (configured for its guild) so it spawns a working villager.
func _is_npc(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("category", &"") == NPC_CATEGORY


## True when the asset at `index` is a functional placement (portal / spawn marker) —
## placed like a prop but keeps its script, configured from a per-placement extra dict.
func _is_functional(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("category", &"") == FUNCTIONAL_CATEGORY


## True when the asset at `index` is an animated creature — placed like a prop but keeps its
## Creature / Horse script (and its dressed GLB) so it wanders and animates where it lands.
func _is_creature(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("category", &"") == CREATURE_CATEGORY


## Applies one frame of terrain deformation under the cursor. `direction` is +1 to raise
## the ground (left mouse) or -1 to carve it down (right mouse).
func _sculpt_at_cursor(delta: float, direction: float) -> void:
	if _terrain == null:
		return
	var hit: Dictionary = _raycast_terrain()
	if hit.is_empty():
		return
	_terrain.sculpt(hit.position, _brush_radius, direction * BRUSH_STRENGTH * _strength_mult * delta)
	# Reshaping the ground would otherwise clip objects into it or leave them floating —
	# re-seat every object over the sculpted patch (placements AND default scenery).
	_reanchor_all_placements(hit.position, _brush_radius)


## Applies one frame of the Plane Normalizer under the cursor: eases the terrain inside a
## square (half-width = brush radius) toward the surface height at the cursor, converging
## the patch to a flat pad as the button is held.
func _flatten_at_cursor(delta: float) -> void:
	if _terrain == null:
		return
	var hit: Dictionary = _raycast_terrain()
	if hit.is_empty():
		return
	_terrain.flatten(hit.position, _brush_radius, hit.position.y, FLATTEN_STRENGTH * _strength_mult * delta)
	# Keep every object (placements AND default scenery) seated on the levelled pad
	# rather than clipped or floating.
	_reanchor_all_placements(hit.position, _brush_radius)


## Applies one frame of the smoothing brush under the cursor: eases each in-radius vertex
## toward its neighbours' average height, rounding off sharp sculpt edges.
func _smooth_at_cursor(delta: float) -> void:
	if _terrain == null:
		return
	var hit: Dictionary = _raycast_terrain()
	if hit.is_empty():
		return
	_terrain.smooth(hit.position, _brush_radius, SMOOTH_STRENGTH * _strength_mult * delta)
	# Smoothing reshapes the ground like sculpting — keep everything seated on it.
	_reanchor_all_placements(hit.position, _brush_radius)


## Applies one frame of ground paint under the cursor: eases the terrain's vertex colours
## inside the brush radius toward the selected swatch colour. Colour-only — no re-anchoring
## is needed since heights are untouched.
func _paint_at_cursor(delta: float) -> void:
	if _terrain == null:
		return
	var hit: Dictionary = _raycast_terrain()
	if hit.is_empty():
		return
	_terrain.paint(hit.position, _brush_radius, _paint_color_of(_selected_index), PAINT_STRENGTH * _strength_mult * delta)


## Applies one frame of the Vegetation painter under the cursor: eases the terrain's
## vegetation mask inside the brush radius toward the brush's coverage value. Mask-only — no
## re-anchoring is needed since heights are untouched; the scattered vegetation is rebuilt when
## the stroke ends (see _process).
func _paint_vegetation_at_cursor(delta: float) -> void:
	if _terrain == null:
		return
	var hit: Dictionary = _raycast_terrain()
	if hit.is_empty():
		return
	_terrain.paint_vegetation(hit.position, _brush_radius, _veg_value_of(_selected_index), VEG_PAINT_STRENGTH * _strength_mult * delta)


## Asks the world to re-scatter its vegetation from the (edited) mask. No-op when the world
## isn't built yet — the initial build reads the restored mask directly.
func _regenerate_vegetation() -> void:
	if _world_builder and _world_builder.is_world_built():
		_world_builder.regenerate_vegetation()


## Shows the terrain's vegetation mask overlay while a Vegetation brush is selected (so the
## painted layer is visible) or the G-key overlay cycle requests it, hides it otherwise.
func _update_veg_overlay() -> void:
	if _terrain:
		_terrain.set_vegetation_overlay_visible(
			_is_vegetation(_selected_index) or _overlay_cycle == 1 or _overlay_cycle == 3)


## Applies one frame of the Path painter under the cursor: eases the terrain's path mask inside the
## brush radius toward the brush's coverage value. Mask-only — no re-anchoring is needed since
## heights are untouched; the scattered path NPCs are rebuilt when the stroke ends (see _process).
func _paint_path_at_cursor(delta: float) -> void:
	if _terrain == null:
		return
	var hit: Dictionary = _raycast_terrain()
	if hit.is_empty():
		return
	_terrain.paint_path(hit.position, _brush_radius, _path_value_of(_selected_index), PATH_PAINT_STRENGTH * _strength_mult * delta)


## Asks the world to re-scatter its path NPCs from the (edited) path mask. No-op when the world
## isn't built yet — the initial build reads the restored mask directly.
func _regenerate_path_npcs() -> void:
	if _world_builder and _world_builder.is_world_built():
		_world_builder.regenerate_path_npcs()


## Shows the terrain's path mask overlay while a Path brush is selected (so the painted layer
## is visible) or the G-key overlay cycle requests it, hides it otherwise.
func _update_path_overlay() -> void:
	if _terrain:
		_terrain.set_path_overlay_visible(
			_is_path(_selected_index) or _overlay_cycle >= 2)


## Applies one frame of the Zone painter under the cursor: hard-sets the selected territory
## (or -1 for the clear entry) onto every territory-mask vertex inside the brush radius.
## Categorical — no falloff or strength; the vegetation regenerates when the stroke ends.
func _paint_zone_at_cursor() -> void:
	if _terrain == null:
		return
	var hit: Dictionary = _raycast_terrain()
	if hit.is_empty():
		return
	_terrain.paint_territory(hit.position, _brush_radius, _zone_value_of(_selected_index))


## Shows the terrain's territory overlay while a Zone brush is selected, hides it otherwise.
func _update_zone_overlay() -> void:
	if _terrain:
		_terrain.set_territory_overlay_visible(_is_zone(_selected_index))


## Re-reads the fog for the territory the player is standing in — called after a zone-paint
## stroke (or a Zone tab fog edit) so a repainted border under the player applies live.
func _refresh_local_fog() -> void:
	if _player == null:
		return
	var territory: int = ZoneData.territory_at(_player.global_position)
	if territory < 0:
		return
	var day_night: Node = get_tree().get_first_node_in_group("day_night")
	if day_night and day_night.has_method("refresh_zone_fog"):
		day_night.refresh_zone_fog(territory)


## Selects the Zone painter with `territory` loaded into its brush — the Zone tab's
## "Paint zone borders" button routes here.
func select_zone_paint(territory: int) -> void:
	_zone_paint_territory = territory
	var index: int = _asset_index_by_id(&"zone_paint")
	if index < 0:
		return
	_selected_index = index
	_palette_layer.visible = false
	_rebuild_ghost()
	_update_status()


func _adjust_brush_radius(amount: float) -> void:
	_brush_radius = clampf(_brush_radius + amount, BRUSH_RADIUS_MIN, BRUSH_RADIUS_MAX)
	_scale_brush_ghost()
	_update_status()


## Multiplies the brush strength by `factor` (clamped) and refreshes the status readout.
func _adjust_strength_mult(factor: float) -> void:
	_strength_mult = clampf(_strength_mult * factor, STRENGTH_MULT_MIN, STRENGTH_MULT_MAX)
	_update_status()


## Steps the placement yaw by `delta_rad`, spinning the live ghost to match.
func _adjust_place_rotation(delta_rad: float) -> void:
	_place_rotation = wrapf(_place_rotation + delta_rad, 0.0, TAU)
	if _ghost and _is_placeable(_selected_index):
		_ghost.rotation.y = _place_rotation
	_update_status()


## Eyedropper click: sample the painted ground colour under the cursor into the custom
## swatch, then jump straight to the Custom Color paint entry so it is ready to brush.
func _sample_color_under_cursor() -> void:
	if _terrain == null:
		return
	var hit: Dictionary = _raycast_terrain()
	if hit.is_empty():
		return
	_custom_paint_color = _terrain.sample_color_at(hit.position.x, hit.position.z)
	var custom_index: int = _asset_index_by_id(&"paint_custom")
	if custom_index >= 0:
		_selected_index = custom_index
		_rebuild_ghost()
	_update_status()


## Multiplies the placement scale by `factor` (clamped), rescales the live ghost so the
## preview reflects the new size, and refreshes the status readout.
func _adjust_place_scale(factor: float) -> void:
	_place_scale = clampf(_place_scale * factor, PLACE_SCALE_MIN, PLACE_SCALE_MAX)
	_apply_place_scale_to_ghost()
	_update_status()


## Resizes the prop ghost to the current placement scale. No-op for the brush ghosts
## (whose size tracks the brush radius) and when nothing placeable is selected.
func _apply_place_scale_to_ghost() -> void:
	if _ghost == null or _selected_index < 0 or _is_brush(_selected_index):
		return
	_ghost.scale = Vector3.ONE * float(ASSETS[_selected_index].scale) * _place_scale


## Drives the player camera's zoom from build mode (the player controller suspends its
## own scroll handling while building). `direction` is -1 to zoom in, +1 to zoom out.
func _zoom_camera(direction: int) -> void:
	if _player and _player.has_method("adjust_camera_zoom"):
		_player.adjust_camera_zoom(direction)


# ── Delete tool ─────────────────────────────────────────────────────────────────

## Per-frame hover update for the delete and harvest tools: highlight the object under the
## cursor (red for delete, green for harvest), or clear the highlight when nothing (or the
## palette) is in the way. The harvest tool only highlights objects of its matching kind, so
## the highlight doubles as a "this can be harvested" affordance.
func _update_object_hover() -> void:
	if _palette_layer.visible:
		_set_delete_hover(null)
		return
	_set_delete_hover(_active_target_under_cursor())


## The object the current tool would act on under the cursor: any deletable object for the
## delete tool, or only a matching-kind harvestable for a harvest tool. Null otherwise.
func _active_target_under_cursor() -> Node3D:
	if _is_harvest(_selected_index):
		return _harvest_target_under_cursor(_harvest_kind_of(_selected_index))
	return _delete_target_under_cursor()


## Removes the object under the cursor (if any). WorldBuilder scenery removals are
## recorded so "Save to Core" can keep them gone across restarts; build-mode placements
## just vanish (the next save re-serialises the survivors).
func _try_delete() -> void:
	var target: Node3D = _delete_target_under_cursor()
	if target == null:
		return
	_remove_target(target)


## Harvests the matching-kind object under the cursor (if any): removes it exactly as the
## delete tool would, then grants the tool's yield_item to the inventory and flashes the
## amount gained. A non-matching object (e.g. a rock under the axe) returns no target, so
## nothing is removed and nothing is granted.
func _try_harvest() -> void:
	var kind: StringName = _harvest_kind_of(_selected_index)
	var target: Node3D = _harvest_target_under_cursor(kind)
	if target == null:
		return
	_remove_target(target)

	var entry: Dictionary = ASSETS[_selected_index]
	var item_id: String = String(entry.get("yield_item", ""))
	# A target carrying its own yield item (ore / gem rocks) overrides the tool's default.
	if target.has_meta(SceneAssetRegistry.YIELD_ITEM_META):
		item_id = String(target.get_meta(SceneAssetRegistry.YIELD_ITEM_META))
	# The yield IS the object's growth-unit count (50% scale = 1 unit … 500% = 10) — exactly
	# the amount the hover status previewed.
	var amount: int = SceneAssetRegistry.growth_units_for(_growth_mult_of(target))
	if item_id != "" and amount > 0:
		InventoryManager.add_item(item_id, amount)
		_flash_harvest(amount, item_id)


## Removes `target`, dropping any highlight bookkeeping first so we never touch the removed
## node's materials, and recording the removal when it is WorldBuilder scenery so it stays
## gone across restarts. Shared by the delete and harvest tools. The node is DETACHED rather
## than freed so Ctrl+Z can resurrect it; it is freed for real when the undo history forgets
## it (overflow, a new edit clearing the redo stack, or a map swap).
func _remove_target(target: Node3D) -> void:
	if target == _delete_hover:
		_delete_hover = null
		_delete_saved_materials.clear()
	var world_id: int = -1
	if target.has_meta(WorldBuilder.WORLD_OBJECT_ID_META):
		world_id = int(target.get_meta(WorldBuilder.WORLD_OBJECT_ID_META))
		# Runtime-sprouted vegetation is stamped -1: removable like scenery, but never
		# recorded — its positional id would mean a different object on the next launch.
		if world_id >= 0:
			_deleted_world_ids[world_id] = true
	# Infinite-map chunk scenery has no WorldBuilder id; its removal is persisted per chunk in
	# ChunkStateStore so the streamed chunk skips this row on revisit/reload.
	var chunk_record: Dictionary = _chunk_record_of(target)
	if not chunk_record.is_empty():
		ChunkStateStore.mark_removed(chunk_record.map_id, chunk_record.cx, chunk_record.cz, chunk_record.row)
	var to_world: bool = target.get_parent() == _world_builder
	# WorldBuilder ids are positional (stamped by child index), so an undo must re-insert
	# the node where it came from — record its index before detaching.
	var child_index: int = target.get_index()
	_detach_node(target)
	_push_undo({"kind": &"remove", "node": target, "world_id": world_id, "to_world": to_world,
			"child_index": child_index, "chunk_record": chunk_record})


## The persistence record for a piece of infinite-map chunk scenery (its map id + chunk coords +
## stable row index, stamped at spawn by ChunkManager), or an empty dictionary when `node` isn't
## chunk scenery. Used to record/undo its removal in ChunkStateStore.
func _chunk_record_of(node: Node3D) -> Dictionary:
	if node == null or not node.has_meta(SceneAssetRegistry.CHUNK_ROW_META):
		return {}
	var chunk: Node = node.get_parent()
	var manager: Node = chunk.get_parent() if chunk else null
	if not (manager is ChunkManager):
		return {}
	var coords: Vector2i = node.get_meta(SceneAssetRegistry.CHUNK_COORDS_META, Vector2i.ZERO)
	return {
		"map_id": (manager as ChunkManager).map_id,
		"cx": coords.x,
		"cz": coords.y,
		"row": int(node.get_meta(SceneAssetRegistry.CHUNK_ROW_META)),
	}


## A target's size multiplier for yield scaling: its growth meta (scattered vegetation,
## advanced over time by VegetationGrowth), else its placement scale (hand-placed props),
## else 1.0.
func _growth_mult_of(target: Node3D) -> float:
	if target.has_meta(SceneAssetRegistry.GROWTH_MULT_META):
		return float(target.get_meta(SceneAssetRegistry.GROWTH_MULT_META))
	return float(target.get_meta(SCALE_META, 1.0))


## The deletable object under the cursor, but only when its harvest kind matches `kind`.
## Null over bare terrain, empty space, or an object the tool can't harvest.
func _harvest_target_under_cursor(kind: StringName) -> Node3D:
	var target: Node3D = _delete_target_under_cursor()
	if target == null:
		return null
	if StringName(target.get_meta(HARVEST_KIND_META, &"")) != kind:
		return null
	return target


## Flashes a transient "+N Item" toast on the build HUD after a harvest. Any in-flight fade
## is killed first so repeated harvests each restart cleanly from full opacity.
func _flash_harvest(amount: int, item_id: String) -> void:
	if _harvest_toast == null:
		return
	var item: Dictionary = ItemDatabase.get_item(item_id)
	var item_name: String = item.get("name", item_id)
	_harvest_toast.text = "+%d %s" % [amount, item_name]
	_harvest_toast.visible = true
	_harvest_toast.modulate.a = 1.0
	if _harvest_toast_tween != null and _harvest_toast_tween.is_valid():
		_harvest_toast_tween.kill()
	_harvest_toast_tween = create_tween()
	_harvest_toast_tween.tween_interval(0.8)
	_harvest_toast_tween.tween_property(_harvest_toast, "modulate:a", 0.0, 0.6)
	_harvest_toast_tween.tween_callback(func() -> void: _harvest_toast.visible = false)


## Casts through the cursor and walks up from whatever the ray hits to the deletable
## root that owns it. Returns null over bare terrain or empty space. Areas are included
## so Area3D-rooted placements (portals) can be hovered and removed too.
func _delete_target_under_cursor() -> Node3D:
	var hit: Dictionary = _raycast_terrain(true)
	if hit.is_empty():
		return null
	return _deletable_root(hit.get("collider") as Node)


## Climbs the tree from `node` to the removable object that owns the hit collider, or
## null when the hit isn't deletable (bare terrain or the boundary walls, whose ancestor
## is the unstamped TerrainGenerator). Three kinds of object qualify:
##   • a build-mode placement — a direct child of `_spawn_root` stamped ASSET_ID_META;
##   • WorldBuilder scenery — a direct child of `_world_builder` stamped WORLD_OBJECT_ID_META;
##   • infinite-map chunk scenery — a scattered prop parented under a per-chunk root
##     beneath a ChunkManager (no WorldBuilder exists on that map). See _is_chunk_scenery.
func _deletable_root(node: Node) -> Node3D:
	var current: Node = node
	while current != null:
		if current is Node3D:
			var parent: Node = current.get_parent()
			if parent == _spawn_root and current.has_meta(ASSET_ID_META):
				return current as Node3D
			if parent == _world_builder and current.has_meta(WorldBuilder.WORLD_OBJECT_ID_META):
				return current as Node3D
			if _is_chunk_scenery(current as Node3D):
				return current as Node3D
		current = current.get_parent()
	return null


## True when `node` is a piece of scattered scenery on the infinite chunked biome map: a
## prop (carrying its scatter/harvest metadata) parented directly under a per-chunk root,
## whose own parent is the ChunkManager. That map has no WorldBuilder, so the two checks
## above never match it — without this the delete and harvest tools can't touch trees or
## rocks there. Chunks regenerate on revisit, so these removals are not persisted (mirroring
## the finite map's runtime-sprouted, id -1 scenery).
func _is_chunk_scenery(node: Node3D) -> bool:
	if node == null:
		return false
	if not (node.has_meta(SceneAssetRegistry.HARVEST_KIND_META) or node.has_meta(SceneAssetRegistry.VEG_ASSET_META)):
		return false
	var chunk: Node = node.get_parent()
	return chunk != null and chunk.get_parent() is ChunkManager


## Replays persisted scenery deletions once WorldBuilder finishes (re)generating the
## world, so objects the player removed stay removed across restarts. No-op when nothing
## was deleted.
func _on_world_built() -> void:
	if _world_builder == null or _deleted_world_ids.is_empty():
		return
	for child: Node in _world_builder.get_children():
		if child is Node3D and child.has_meta(WorldBuilder.WORLD_OBJECT_ID_META):
			if _deleted_world_ids.has(int(child.get_meta(WorldBuilder.WORLD_OBJECT_ID_META))):
				child.queue_free()


## Switches the highlighted placement, restoring the old one's materials and tinting
## the new one red. No-op when the target hasn't changed.
func _set_delete_hover(target: Node3D) -> void:
	if target == _delete_hover:
		return
	_clear_delete_hover()
	_delete_hover = target
	if _delete_hover:
		_apply_delete_highlight(_delete_hover)
	# The harvest status line previews the hovered object's exact yield — refresh it as
	# the hover target changes (including to nothing).
	if _is_harvest(_selected_index):
		_update_status()


## Stashes each mesh's current material_override and replaces it with the active tool's
## highlight material (red for delete, green for harvest) so the whole object reads as
## "about to be removed / harvested".
func _apply_delete_highlight(root: Node3D) -> void:
	_delete_saved_materials.clear()
	var highlight: StandardMaterial3D = _active_highlight_material()
	for node: Node in _iter_descendants(root):
		if node is MeshInstance3D:
			var mesh_inst: MeshInstance3D = node as MeshInstance3D
			_delete_saved_materials[mesh_inst] = mesh_inst.material_override
			mesh_inst.material_override = highlight


## The highlight material for the current tool: green for harvest, red for delete.
func _active_highlight_material() -> StandardMaterial3D:
	return _harvest_material if _is_harvest(_selected_index) else _delete_material


## Restores the materials stashed by _apply_delete_highlight and drops the hover.
func _clear_delete_hover() -> void:
	if _delete_hover == null:
		return
	for node: Variant in _delete_saved_materials:
		if is_instance_valid(node):
			(node as MeshInstance3D).material_override = _delete_saved_materials[node]
	_delete_saved_materials.clear()
	_delete_hover = null


func _build_delete_material() -> void:
	_delete_material = StandardMaterial3D.new()
	_delete_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_delete_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_delete_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_delete_material.albedo_color = Color(1.0, 0.2, 0.2, 0.5)


func _build_harvest_material() -> void:
	_harvest_material = StandardMaterial3D.new()
	_harvest_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_harvest_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_harvest_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_harvest_material.albedo_color = Color(0.3, 1.0, 0.4, 0.5)


# ── Undo / redo ───────────────────────────────────────────────────────────────

## Ends any in-progress brush strokes, applying their world updates and landing their undo
## entries. Called when the stroke would otherwise dangle: tool switch, build-mode exit, or
## an undo request mid-stroke.
func _flush_active_strokes() -> void:
	if _veg_stroke_active:
		_veg_stroke_active = false
		_end_stroke(&"veg")
		_regenerate_vegetation()
	if _path_stroke_active:
		_path_stroke_active = false
		_end_stroke(&"path")
		_regenerate_path_npcs()
	if _zone_stroke_active:
		_zone_stroke_active = false
		_end_stroke(&"territory")
		_regenerate_vegetation()
		_refresh_local_fog()
	if _height_stroke_active:
		_end_height_stroke()
	if _paint_stroke_active:
		_paint_stroke_active = false
		_end_stroke(&"colors")


## Starts a heights stroke (sculpt / flatten / smooth share the height-offset array) if one
## isn't already running.
func _begin_height_stroke() -> void:
	if not _height_stroke_active:
		_height_stroke_active = true
		_begin_stroke(&"heights")


func _end_height_stroke() -> void:
	_height_stroke_active = false
	_end_stroke(&"heights")


## Snapshots the array a brush stroke is about to edit, so the stroke's undo entry can
## restore the exact pre-stroke state.
func _begin_stroke(kind: StringName) -> void:
	if _terrain == null:
		return
	_stroke_before = _stroke_snapshot(kind)


## Lands the undo entry for a finished brush stroke. Skipped when the stroke changed
## nothing (e.g. a click that missed the terrain).
func _end_stroke(kind: StringName) -> void:
	if _terrain == null or _stroke_before == null:
		return
	var after: Variant = _stroke_snapshot(kind)
	if after != _stroke_before:
		_push_undo({"kind": kind, "before": _stroke_before, "after": after})
	_stroke_before = null


## A copy of the terrain array `kind` edits (heights / colors / veg / path / territory).
func _stroke_snapshot(kind: StringName) -> Variant:
	match kind:
		&"heights":
			return _terrain.get_height_offsets()
		&"colors":
			return _terrain.get_vertex_colors()
		&"veg":
			return _terrain.get_vegetation_mask()
		&"path":
			return _terrain.get_path_mask()
		&"territory":
			return _terrain.get_territory_mask()
	return null


## Records an edit on the undo stack. Any pending redo entries are dropped (their detached
## nodes freed for real) — a new edit forks history, exactly like a text editor.
func _push_undo(entry: Dictionary) -> void:
	_undo_stack.append(entry)
	if _undo_stack.size() > UNDO_LIMIT:
		_drop_history_entry(_undo_stack.pop_front())
	for stale: Dictionary in _redo_stack:
		_drop_history_entry(stale)
	_redo_stack.clear()


func _undo() -> void:
	while not _undo_stack.is_empty():
		var entry: Dictionary = _undo_stack.pop_back()
		if _apply_history_entry(entry, true):
			_redo_stack.append(entry)
			return


func _redo() -> void:
	while not _redo_stack.is_empty():
		var entry: Dictionary = _redo_stack.pop_back()
		if _apply_history_entry(entry, false):
			_undo_stack.append(entry)
			return


## Applies one history entry in the undo (`undoing` = true) or redo direction. False when
## the entry has gone stale (its node was freed by a scatter regeneration or map teardown),
## letting the caller skip to the next entry.
func _apply_history_entry(entry: Dictionary, undoing: bool) -> bool:
	var kind: StringName = entry.kind
	if kind == &"place" or kind == &"remove":
		var node: Node3D = entry.get("node") as Node3D
		if node == null or not is_instance_valid(node):
			return false
		var removing: bool = (kind == &"place") == undoing
		var chunk_record: Dictionary = entry.get("chunk_record", {}) if kind == &"remove" else {}
		if removing:
			if kind == &"remove" and int(entry.get("world_id", -1)) >= 0:
				_deleted_world_ids[int(entry.world_id)] = true
			if not chunk_record.is_empty():
				ChunkStateStore.mark_removed(chunk_record.map_id, chunk_record.cx, chunk_record.cz, chunk_record.row)
			if node == _delete_hover:
				_delete_hover = null
				_delete_saved_materials.clear()
			_detach_node(node)
		else:
			if kind == &"remove" and int(entry.get("world_id", -1)) >= 0:
				_deleted_world_ids.erase(int(entry.world_id))
			if not chunk_record.is_empty():
				ChunkStateStore.unmark_removed(chunk_record.map_id, chunk_record.cx, chunk_record.cz, chunk_record.row)
			var parent: Node = _world_builder if bool(entry.get("to_world", false)) else _spawn_root
			if parent == null or not is_instance_valid(parent):
				return false
			parent.add_child(node)
			# Re-seat the node at its original child index so WorldBuilder's positional
			# (build-order) ids stay consistent across a later re-stamp.
			var child_index: int = int(entry.get("child_index", -1))
			if child_index >= 0 and child_index < parent.get_child_count():
				parent.move_child(node, child_index)
		return true

	if _terrain == null:
		return false
	var state: Variant = entry.before if undoing else entry.after
	match kind:
		&"heights":
			_terrain.apply_height_offsets(state, _terrain.get_sculpt_resolution())
			_reanchor_whole_map()
		&"colors":
			_terrain.apply_vertex_colors(state, _terrain.get_sculpt_resolution())
		&"veg":
			_terrain.apply_vegetation_mask(state, _terrain.get_sculpt_resolution())
			_regenerate_vegetation()
		&"path":
			_terrain.apply_path_mask(state, _terrain.get_sculpt_resolution())
			_regenerate_path_npcs()
		&"territory":
			_terrain.apply_territory_mask(state, _terrain.get_sculpt_resolution())
			_regenerate_vegetation()
			_refresh_local_fog()
		_:
			return false
	return true


## Detaches a node from the tree without freeing it, so undo history can resurrect it.
func _detach_node(node: Node3D) -> void:
	var parent: Node = node.get_parent()
	if parent:
		parent.remove_child(node)


## Frees the detached node a dropped history entry still owns (if any). A node with no
## parent is reachable only through the history, so dropping the entry would leak it.
func _drop_history_entry(entry: Dictionary) -> void:
	var node: Node3D = entry.get("node") as Node3D
	if node and is_instance_valid(node) and node.get_parent() == null:
		node.queue_free()


## Clears the whole undo history, freeing any detached nodes it still owns. Called on a map
## swap — the entries reference the outgoing map's nodes and terrain.
func _clear_undo_history() -> void:
	for entry: Dictionary in _undo_stack:
		_drop_history_entry(entry)
	for entry: Dictionary in _redo_stack:
		_drop_history_entry(entry)
	_undo_stack.clear()
	_redo_stack.clear()
	_stroke_before = null
	_height_stroke_active = false
	_paint_stroke_active = false


## Re-seats every object on the terrain across the whole map — used after an undo/redo
## restores a height array, where the edit's original brush location is unknown.
func _reanchor_whole_map() -> void:
	var half: float = TerrainGenerator.WORLD_SIZE * 0.5
	_reanchor_all_placements(Vector3(half, 0.0, -half), TerrainGenerator.WORLD_SIZE)


# ── Mode toggle ───────────────────────────────────────────────────────────────

func _toggle_build_mode() -> void:
	active = not active
	if active:
		_enter_build_mode()
	else:
		_exit_build_mode()


func _enter_build_mode() -> void:
	# Start CAPTURED so the cursor drives mouse-look (placement is at screen centre); the cursor is
	# freed only while a menu panel is open — see _sync_build_cursor (run each frame in _process).
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if _player and _player.has_method("set_build_mode_active"):
		_player.set_build_mode_active(true)
	_ui_layer.visible = true
	_rebuild_ghost()
	_update_status()


func _exit_build_mode() -> void:
	_palette_layer.visible = false
	if _maps_layer:
		_maps_layer.visible = false
	_ui_layer.visible = false
	# A stroke in progress when build mode is toggled off still gets its world update
	# (and its undo entry).
	_flush_active_strokes()
	_clear_ghost()
	_clear_delete_hover()
	_overlay_cycle = 0
	if _terrain:
		_terrain.set_vegetation_overlay_visible(false)
		_terrain.set_path_overlay_visible(false)
		_terrain.set_territory_overlay_visible(false)
	if _player and _player.has_method("set_build_mode_active"):
		_player.set_build_mode_active(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _toggle_palette() -> void:
	if _maps_layer:
		_maps_layer.visible = false
	_palette_layer.visible = not _palette_layer.visible
	if _palette_layer.visible and _ghost:
		_ghost.visible = false
	_sync_build_cursor()
	_update_status()


## Frees the cursor only while a build menu panel (palette or maps) is open; otherwise captures it so
## the cursor drives mouse-look. Called each frame from _process (covers every panel toggle) and on the
## palette toggle for immediacy. No-op when the cursor is already in the wanted mode.
func _sync_build_cursor() -> void:
	var menu_open: bool = _palette_layer.visible or (_maps_layer != null and _maps_layer.visible)
	var want: Input.MouseMode = Input.MOUSE_MODE_VISIBLE if menu_open else Input.MOUSE_MODE_CAPTURED
	if Input.mouse_mode != want:
		Input.mouse_mode = want


# ── Ghost preview ─────────────────────────────────────────────────────────────

func _rebuild_ghost() -> void:
	_clear_ghost()
	# Leaving (or re-entering) the delete tool drops any lingering red highlight.
	_clear_delete_hover()
	# Show the vegetation / path / territory mask overlay only while its brush is selected.
	_update_veg_overlay()
	_update_path_overlay()
	_update_zone_overlay()
	if _selected_index < 0:
		return
	# The delete and harvest tools have no ghost — they highlight the live object under
	# the cursor instead. The eyedropper samples on click and needs no preview either.
	if _is_delete(_selected_index) or _is_harvest(_selected_index) or _is_eyedropper(_selected_index):
		return
	# The brush tools preview their footprint instead of a prop: a dome for the sculpt
	# brush, a flat square slab for the Plane Normalizer.
	if _is_brush(_selected_index):
		_ghost = _make_brush_ghost()
		_ghost.visible = false
		_spawn_root.add_child(_ghost)
		return
	var inst: Node3D = _instantiate_asset(_selected_index, _place_scale)
	if inst == null:
		return
	_make_ghostly(inst)
	# The ghost previews the exact final seat, so it carries the asset's pin offset too.
	_stamp_pin_offset(inst, _selected_index)
	inst.rotation.y = _place_rotation
	_ghost = inst
	_ghost.visible = false
	_spawn_root.add_child(_ghost)


## Builds the translucent footprint that previews the active brush, scaled to the current
## brush radius (and re-scaled by _adjust_brush_radius when the scroll wheel resizes it):
## a squashed dome for the sculpt brush, a thin flat slab for the Plane Normalizer's
## square footprint.
func _make_brush_ghost() -> Node3D:
	var inst := MeshInstance3D.new()
	if _is_flatten(_selected_index):
		var box := BoxMesh.new()
		# Unit half-width box (±1 across X/Z); the scale below stretches it to the radius.
		box.size = Vector3(2.0, 1.0, 2.0)
		inst.mesh = box
	else:
		var sphere := SphereMesh.new()
		sphere.radius = 1.0
		sphere.height = 2.0
		sphere.radial_segments = 8
		sphere.rings = 4
		inst.mesh = sphere
	# The paint brush previews its swatch colour so the active ground colour is obvious; the
	# vegetation brush previews green (plant) or red (clear); the sculpt/flatten brushes use
	# the shared cyan ghost material.
	if _is_paint(_selected_index):
		inst.material_override = _make_paint_ghost_material(_paint_color_of(_selected_index))
	elif _is_vegetation(_selected_index):
		inst.material_override = _make_paint_ghost_material(_veg_ghost_color(_selected_index))
	elif _is_path(_selected_index):
		inst.material_override = _make_paint_ghost_material(_path_ghost_color(_selected_index))
	elif _is_zone(_selected_index):
		inst.material_override = _make_paint_ghost_material(_zone_ghost_color(_selected_index))
	else:
		inst.material_override = _ghost_material
	_scale_brush_ghost_node(inst)
	return inst


## The footprint-ghost colour for a vegetation brush: green when planting, red when clearing.
func _veg_ghost_color(index: int) -> Color:
	return Color(0.2, 0.9, 0.3) if _veg_value_of(index) >= 0.5 else Color(0.9, 0.3, 0.2)


## The footprint-ghost colour for a path brush: tan when painting a path, red when clearing.
func _path_ghost_color(index: int) -> Color:
	return Color(0.85, 0.7, 0.4) if _path_value_of(index) >= 0.5 else Color(0.9, 0.3, 0.2)


## The footprint-ghost colour for a zone brush: the painted territory's colour, or red
## for the clear entry.
func _zone_ghost_color(index: int) -> Color:
	var territory: int = _zone_value_of(index)
	if territory < 0:
		return Color(0.9, 0.3, 0.2)
	return ZoneData.TERRITORY_COLORS.get(territory, Color.WHITE)


## Builds a translucent, unshaded material in the paint swatch colour for the paint
## brush's footprint dome, so the player sees which ground colour is about to be applied.
func _make_paint_ghost_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(color.r, color.g, color.b, 0.5)
	return mat


func _scale_brush_ghost() -> void:
	if _ghost and _is_brush(_selected_index):
		_scale_brush_ghost_node(_ghost)


func _scale_brush_ghost_node(node: Node3D) -> void:
	if _is_flatten(_selected_index):
		# Flat slab matching the flatten square: half-width = brush radius, a couple of
		# world units thick so it reads as a level pad straddling the ground.
		node.scale = Vector3(_brush_radius, 2.0, _brush_radius)
	else:
		# Squashed dome: full radius across X/Z, flatter in Y so it reads as a ground footprint.
		node.scale = Vector3(_brush_radius, _brush_radius * 0.4, _brush_radius)


func _clear_ghost() -> void:
	if _ghost:
		_ghost.queue_free()
		_ghost = null


func _update_ghost() -> void:
	if _ghost == null:
		return
	if _palette_layer.visible:
		_ghost.visible = false
		return
	var hit: Dictionary = _raycast_terrain()
	if hit.is_empty():
		_ghost.visible = false
		return
	_ghost.visible = true
	if _is_brush(_selected_index):
		# Centre the brush footprint on the surface point so it straddles the ground.
		_ghost.global_position = hit.position
	elif _is_build_piece(_selected_index):
		# Preview the free, piece-snapped placement (no ground anchor).
		_ghost.global_position = _build_piece_position(hit, _ghost)
	else:
		_anchor_to_ground(_ghost, _snap_xz(hit.position))


## Strips collision and recolours every mesh so the instance reads as a
## semi-transparent placement hint rather than a solid object.
func _make_ghostly(root: Node3D) -> void:
	# A ghost is decoration only — drop any gameplay script (e.g. the chest's
	# terminal logic) so it never registers interactions or save state.
	root.set_script(null)
	for node: Node in _iter_descendants(root):
		if node is CollisionObject3D:
			(node as CollisionObject3D).collision_layer = 0
			(node as CollisionObject3D).collision_mask = 0
		elif node is CollisionShape3D:
			(node as CollisionShape3D).disabled = true
		elif node is MeshInstance3D:
			(node as MeshInstance3D).material_override = _ghost_material


func _build_ghost_material() -> void:
	_ghost_material = StandardMaterial3D.new()
	_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ghost_material.albedo_color = Color(0.3, 0.85, 1.0, 0.45)


# ── Placement ─────────────────────────────────────────────────────────────────

func _try_place() -> void:
	if _selected_index < 0:
		return
	var hit: Dictionary = _raycast_terrain()
	if hit.is_empty():
		return
	var inst: Node3D = _instantiate_asset(_selected_index, _place_scale)
	if inst == null:
		return
	if _is_npc(_selected_index):
		# NPCs keep their NPCInteractable script and are configured for their guild
		# (set before add_child so _ready paints the right colours) — a real villager.
		_configure_npc(inst, ASSETS[_selected_index])
	elif _is_creature(_selected_index):
		# Creatures keep their Creature / Horse script; the GLB was dressed on by
		# _instantiate_asset, so _ready finds it, attaches the animator and starts wandering.
		pass
	elif _is_functional(_selected_index):
		# Functional placements (portal / spawn marker) keep their scripts and are
		# configured from the pending target / an auto-generated spawn name. The config
		# is stamped so "Save to Core" persists it per placement.
		var extra: Dictionary = _functional_extra_for(_selected_index)
		_configure_functional(inst, extra)
		inst.set_meta(EXTRA_META, extra)
	else:
		# Placed assets are decoration: drop any gameplay script (e.g. the chest's
		# terminal/save logic) so build mode never spawns half-configured terminals.
		# Solid collision is kept so the player can't walk through them.
		inst.set_script(null)
	# Stamp the asset id so this placement can be serialised by "Save to Core"
	# and distinguished from the unstamped ghost preview; stamp the scale so its size
	# variation is persisted too.
	inst.set_meta(ASSET_ID_META, ASSETS[_selected_index].id)
	inst.set_meta(SCALE_META, _place_scale)
	_stamp_harvest_kind(inst, _selected_index)
	_stamp_pin_offset(inst, _selected_index)
	inst.rotation.y = _place_rotation
	_spawn_root.add_child(inst)
	if _is_build_piece(_selected_index):
		# Building pieces place FREE — grid-snapped to other pieces, NOT seated on the ground — so a floor
		# stays flat over uneven terrain (ground clipping is fine). Marked so the re-anchor pass skips it.
		inst.set_meta(BUILD_PIECE_META, true)
		inst.global_position = _build_piece_position(hit, inst)
		_ensure_build_collision(inst)
	else:
		_anchor_to_ground(inst, _snap_xz(hit.position))
	_push_undo({"kind": &"place", "node": inst})


## Instantiates the catalogue asset at `index`, scaled to its base size times
## `scale_mult` (the per-placement variation factor, 1.0 = catalogue size).
func _instantiate_asset(index: int, scale_mult: float = 1.0) -> Node3D:
	var entry: Dictionary = ASSETS[index]
	var scene: PackedScene = load(entry.scene) as PackedScene
	if scene == null:
		push_warning("BuildModeController: could not load " + String(entry.scene))
		return null
	var inst: Node3D = scene.instantiate() as Node3D
	if inst == null:
		return null
	inst.scale = Vector3.ONE * float(entry.scale) * scale_mult
	# Rocks (and the ore / gem mineral rocks) get their faceted mesh + blob tint here so
	# placements, restores and ghosts all match the WorldBuilder-scattered look.
	RockMeshBuilder.dress(inst, entry)
	# Aquatic plants get their blade mesh, and GLB-backed assets get their art model, so hand
	# placements / restores / ghosts match the WorldBuilder scatter. Both no-op without their flag.
	AquaticMeshBuilder.dress(inst, entry)
	ModelMeshBuilder.dress(inst, entry)
	# Palms build their curved trunk + frond head and size to an adult (hand placements aren't
	# growth-driven). A no-op without the palm_mesh flag.
	PalmMeshBuilder.dress(inst, entry)
	if bool(entry.get(PalmMeshBuilder.PALM_MESH_FLAG, false)):
		PalmMeshBuilder.apply_growth(inst, SceneAssetRegistry.GROWTH_UNITS_MAX)
	return inst


## Stamps a hand-placed prop with its harvest kind (from the catalogue entry) so the
## harvest tools can classify it the same way they classify WorldBuilder scenery. No-op for
## assets that aren't harvestable (no "harvest" field), matching how those props read with
## no HARVEST_KIND_META set.
func _stamp_harvest_kind(inst: Node3D, index: int) -> void:
	var kind: StringName = StringName(ASSETS[index].get("harvest", &""))
	if kind != &"":
		inst.set_meta(HARVEST_KIND_META, kind)
	# A prop with its own yield_item (the ore / gem rocks) overrides the harvest tool's
	# default grant — stamped alongside the kind so hand-placed minerals mine correctly.
	var yield_override: String = String(ASSETS[index].get("yield_item", ""))
	if yield_override != "":
		inst.set_meta(SceneAssetRegistry.YIELD_ITEM_META, yield_override)


## Stamps an asset's pin_offset (how far it sinks below its computed ground seat — the
## portals bury their ring's lower arc) so _anchor_to_ground applies it now AND on every
## re-anchor after a terrain edit. No-op for assets without one.
func _stamp_pin_offset(inst: Node3D, index: int) -> void:
	var pin: float = float(ASSETS[index].get("pin_offset", 0.0))
	if pin != 0.0:
		inst.set_meta(SceneAssetRegistry.PIN_OFFSET_META, pin)


## The per-placement config for the functional asset about to be placed: the pending
## portal target (with a safe default), or the next free auto spawn name. The red portal's
## map id is recorded for completeness but ignored at runtime (it teleports intra-map).
func _functional_extra_for(index: int) -> Dictionary:
	var id: StringName = StringName(ASSETS[index].id)
	if id == &"portal":
		if _pending_portal_target.is_empty():
			return {"target_map_id": "festival", "target_spawn": ""}
		return _pending_portal_target.duplicate()
	if id == &"portal_red":
		if _pending_portal_target.is_empty():
			return {"target_map_id": String(_current_map_id()), "target_spawn": ""}
		return _pending_portal_target.duplicate()
	if id == &"spawn_marker":
		return {"spawn_name": _next_spawn_name()}
	return {}


## Applies a functional placement's config to its live instance (before it enters the
## tree, so its _ready sees the final values).
func _configure_functional(inst: Node3D, extra: Dictionary) -> void:
	if inst is Portal:
		var portal: Portal = inst as Portal
		portal.target_map_id = StringName(str(extra.get("target_map_id", "festival")))
		portal.target_spawn = StringName(str(extra.get("target_spawn", "")))
	elif inst is SpawnMarker:
		(inst as SpawnMarker).spawn_name = StringName(str(extra.get("spawn_name", "Custom")))


## The next free auto name for a placed spawn marker ("Custom1", "Custom2", …).
func _next_spawn_name() -> String:
	var taken: Dictionary = {}
	for node: Node in get_tree().get_nodes_in_group("spawn_marker"):
		var marker: SpawnMarker = node as SpawnMarker
		if marker:
			taken[String(marker.spawn_name)] = true
	var n: int = 1
	while taken.has("Custom%d" % n):
		n += 1
	return "Custom%d" % n


## Configures a freshly-instantiated NPC from its catalogue entry. Mirrors how
## WorldBuilder sets up the authored NPCs: assign the exported properties BEFORE the
## node enters the tree so NPCInteractable._ready() tints it to its guild and wires
## up its barks. Multiple copies of the same catalogue NPC share an id, which only
## means they share a (cosmetic) saved bark index — harmless.
func _configure_npc(inst: Node3D, entry: Dictionary) -> void:
	inst.npc_id = String(entry.id)
	inst.npc_name = String(entry.name)
	inst.guild = entry.guild
	inst.barks = PackedStringArray(entry.get("barks", []))
	inst.dialogue_tree_id = ""


## Casts from the camera through the cursor onto the terrain. `include_areas` lets the
## delete tool also hit Area3D-rooted placements (portals), which plain body rays pass through.
func _raycast_terrain(include_areas: bool = false) -> Dictionary:
	if _camera == null:
		return {}
	# Aim from the cursor when it's free (a menu panel is open), else from screen centre — so with the
	# cursor captured for mouse-look, placement / brushes act on a centre reticle.
	var screen_pos: Vector2
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		screen_pos = get_viewport().get_visible_rect().size * 0.5
	else:
		screen_pos = get_viewport().get_mouse_position()
	var from: Vector3 = _camera.project_ray_origin(screen_pos)
	var to: Vector3 = from + _camera.project_ray_normal(screen_pos) * 2000.0
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = TERRAIN_MASK
	query.collide_with_areas = include_areas
	if _player:
		var exclude: Array[RID] = [_player.get_rid()]
		query.exclude = exclude
	return _camera.get_world_3d().direct_space_state.intersect_ray(query)


## Plants `node` on the terrain at `ground_pos`'s X/Z so it settles onto the surface like
## a body under gravity that's also buoyed out of the ground. It samples the terrain height
## across the object's whole footprint and seats the bottom at the HIGHEST sampled height:
## that is the first surface a falling object would contact (so a floating object is pulled
## down to rest on the ground) and the point that must clear the surface for nothing to
## remain buried (so a submerged object is buoyed up). Falls back to `ground_pos.y` (the
## ray hit) when there's no terrain reference.
func _anchor_to_ground(node: Node3D, ground_pos: Vector3) -> void:
	var local: AABB = _local_visual_aabb(node)
	var bottom_edge: float = local.position.y * node.scale.y
	var ground_y: float = _highest_ground_under(ground_pos.x, ground_pos.z, local, node.scale, ground_pos.y)
	# Assets stamped with a pin offset (portals) sink that far below their computed seat,
	# burying their visual bottom so nothing can pass underneath.
	var pin: float = float(node.get_meta(SceneAssetRegistry.PIN_OFFSET_META, 0.0)) * node.scale.y
	node.global_position = Vector3(ground_pos.x, ground_y - bottom_edge - pin, ground_pos.z)


## Highest terrain height sampled across an object's footprint, centred on world (cx, cz).
## This is the surface the object rests on: gravity drops it until its bottom meets the
## tallest point beneath it, and buoyancy lifts it until that point clears the ground, so
## the object never sinks below the surface. `local` is the object's pre-scale visual AABB
## and `node_scale` its scale, used to size the footprint and offset it to the mesh centre.
## Returns `fallback_y` when no terrain is available (or the asset has no meshes).
func _highest_ground_under(cx: float, cz: float, local: AABB, node_scale: Vector3, fallback_y: float) -> float:
	if _terrain == null or local.size == Vector3.ZERO:
		return fallback_y
	var half_x: float = local.size.x * 0.5 * node_scale.x
	var half_z: float = local.size.z * 0.5 * node_scale.z
	# The mesh footprint may be offset from the node origin; sample under the actual extent.
	var off_x: float = (local.position.x + local.size.x * 0.5) * node_scale.x
	var off_z: float = (local.position.z + local.size.z * 0.5) * node_scale.z
	var highest: float = -INF
	for ix in range(FOOTPRINT_SAMPLES):
		var u: float = (float(ix) / float(FOOTPRINT_SAMPLES - 1) * 2.0 - 1.0) if FOOTPRINT_SAMPLES > 1 else 0.0
		for iz in range(FOOTPRINT_SAMPLES):
			var v: float = (float(iz) / float(FOOTPRINT_SAMPLES - 1) * 2.0 - 1.0) if FOOTPRINT_SAMPLES > 1 else 0.0
			var h: float = _terrain.get_height_at(cx + off_x + u * half_x, cz + off_z + v * half_z)
			if h > highest:
				highest = h
	return highest if highest != -INF else fallback_y


## Re-pins every world object — both hand-placed build-mode objects and the procedurally
## built default scenery (trees, rocks, buildings, NPCs, terminals, …) — to the freshly
## edited terrain surface beneath it: floating objects are pulled down onto the ground and
## submerged ones are buoyed up, so nothing is left clipped into or hovering over the
## reshaped ground. Only objects whose footprint overlaps the edited patch (`center` ±
## `radius` on each axis) are touched, so untouched parts of the map never shift and the
## per-edit cost stays bounded no matter how many objects the world holds.
func _reanchor_all_placements(center: Vector3, radius: float) -> void:
	_reanchor_marked_children(_spawn_root, ASSET_ID_META, center, radius)
	_reanchor_marked_children(_world_builder, WorldBuilder.WORLD_OBJECT_ID_META, center, radius)


## Re-anchors the Node3D children of `root` stamped with `id_meta` (the marker that tells a
## real placement from scaffolding such as the ghost) whose footprint overlaps the edited
## patch. An object is in range when both axes of the gap from `center` to its origin fall
## within `radius` plus the object's own footprint half-extent — an axis-aligned test that
## exactly covers the flatten tool's square brush and generously covers the sculpt circle,
## so props straddling the rim still settle.
func _reanchor_marked_children(root: Node, id_meta: StringName, center: Vector3, radius: float) -> void:
	if root == null:
		return
	for child: Node in root.get_children():
		if child == _ghost or not (child is Node3D) or not child.has_meta(id_meta):
			continue
		# Building pieces are placed free (snapped to each other, embedded in the ground on purpose) —
		# never drag them back onto the terrain surface when it is sculpted.
		if child.has_meta(BUILD_PIECE_META):
			continue
		var node: Node3D = child as Node3D
		var local: AABB = _local_visual_aabb(node)
		var reach: float = radius + maxf(local.size.x * node.scale.x, local.size.z * node.scale.z) * 0.5
		if absf(node.global_position.x - center.x) > reach or absf(node.global_position.z - center.z) > reach:
			continue
		_anchor_to_ground(node, node.global_position)


# ── Thumbnails ────────────────────────────────────────────────────────────────

## Renders each asset to a small SubViewport once, exposing the live viewport
## texture as the palette icon. UPDATE_WHEN_VISIBLE means they only cost frames
## while the palette is actually on screen.
func _build_thumbnails() -> void:
	_thumb_root = Node.new()
	_thumb_root.name = "BuildThumbnails"
	add_child(_thumb_root)

	for entry: Dictionary in ASSETS:
		var sub: SubViewport = SubViewport.new()
		sub.size = Vector2i(THUMB_SIZE, THUMB_SIZE)
		sub.transparent_bg = true
		sub.own_world_3d = true
		sub.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
		sub.msaa_3d = Viewport.MSAA_2X
		_thumb_root.add_child(sub)

		var env := WorldEnvironment.new()
		var environment := Environment.new()
		environment.background_mode = Environment.BG_CLEAR_COLOR
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		environment.ambient_light_color = Color(0.75, 0.75, 0.8)
		environment.ambient_light_energy = 1.0
		env.environment = environment
		sub.add_child(env)

		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-45.0, -40.0, 0.0)
		sub.add_child(light)

		var inst: Node3D = _make_thumbnail_subject(entry)
		sub.add_child(inst)

		var cam := Camera3D.new()
		sub.add_child(cam)
		_frame_camera(cam, inst, float(entry.scale))

		_thumb_textures.append(sub.get_texture())


## Builds the 3D subject rendered into a palette thumbnail. Props load their scene;
## the terrain-sculpt tool has no scene, so it shows a simple sphere icon.
func _make_thumbnail_subject(entry: Dictionary) -> Node3D:
	if entry.get("tool", &"") == SCULPT_TOOL_ID:
		var icon := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.5
		sphere.height = 1.0
		sphere.radial_segments = 8
		sphere.rings = 4
		icon.mesh = sphere
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.45, 0.78, 1.0)
		icon.material_override = mat
		return icon

	# The Plane Normalizer shows a flat square slab — its leveling footprint.
	if entry.get("tool", &"") == FLATTEN_TOOL_ID:
		var slab := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.0, 0.16, 1.0)
		slab.mesh = box
		var slab_mat := StandardMaterial3D.new()
		slab_mat.albedo_color = Color(0.55, 0.85, 0.6)
		slab.material_override = slab_mat
		return slab

	# The smoothing brush shows a low rounded mound — a softened hill.
	if entry.get("tool", &"") == SMOOTH_TOOL_ID:
		var mound := MeshInstance3D.new()
		var dome := SphereMesh.new()
		dome.radius = 0.6
		dome.height = 0.6
		dome.radial_segments = 8
		dome.rings = 4
		mound.mesh = dome
		var mound_mat := StandardMaterial3D.new()
		mound_mat.albedo_color = Color(0.55, 0.75, 0.85)
		mound.material_override = mound_mat
		return mound

	# The eyedropper shows a tilted pipette: a slim shaft with a darker tip.
	if entry.get("tool", &"") == EYEDROPPER_TOOL_ID:
		var dropper := Node3D.new()
		var shaft := MeshInstance3D.new()
		var shaft_box := BoxMesh.new()
		shaft_box.size = Vector3(0.18, 1.2, 0.18)
		shaft.mesh = shaft_box
		var shaft_mat := StandardMaterial3D.new()
		shaft_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		shaft_mat.albedo_color = Color(0.8, 0.82, 0.88)
		shaft.material_override = shaft_mat
		shaft.rotation_degrees = Vector3(0.0, 0.0, 30.0)
		dropper.add_child(shaft)
		var tip := MeshInstance3D.new()
		var tip_box := BoxMesh.new()
		tip_box.size = Vector3(0.16, 0.3, 0.16)
		tip.mesh = tip_box
		var tip_mat := StandardMaterial3D.new()
		tip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tip_mat.albedo_color = Color(0.25, 0.55, 0.95)
		tip.material_override = tip_mat
		tip.position = Vector3(0.36, -0.62, 0.0)
		tip.rotation_degrees = Vector3(0.0, 0.0, 30.0)
		dropper.add_child(tip)
		return dropper

	# The delete tool shows a red X built from two crossed bars.
	if entry.get("tool", &"") == DELETE_TOOL_ID:
		return _make_x_icon()

	# Harvest tools show a tool icon: an axe for wood, a pickaxe for stone.
	if entry.get("tool", &"") == HARVEST_TOOL_ID:
		return _make_harvest_icon(StringName(entry.get("harvest", &"")))

	# A paint swatch shows a flat tile in its ground colour — an unmistakable colour chip.
	if entry.get("tool", &"") == PAINT_TOOL_ID:
		var swatch := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.0, 0.16, 1.0)
		swatch.mesh = box
		var swatch_mat := StandardMaterial3D.new()
		swatch_mat.albedo_color = entry.get("paint_color", Color.WHITE)
		swatch.material_override = swatch_mat
		return swatch

	# A vegetation brush shows a flat tile: green for planting, red for clearing.
	if entry.get("tool", &"") == VEGETATION_TOOL_ID:
		var veg_tile := MeshInstance3D.new()
		var veg_box := BoxMesh.new()
		veg_box.size = Vector3(1.0, 0.16, 1.0)
		veg_tile.mesh = veg_box
		var veg_mat := StandardMaterial3D.new()
		veg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		veg_mat.albedo_color = Color(0.2, 0.8, 0.3) if float(entry.get("veg_value", 1.0)) >= 0.5 else Color(0.8, 0.3, 0.25)
		veg_tile.material_override = veg_mat
		return veg_tile

	# A zone brush shows a flat tile: violet for painting a territory (the live colour
	# tracks the Zone tab's selection at brush time), red for clearing back to the grid.
	if entry.get("tool", &"") == ZONE_TOOL_ID:
		var zone_tile := MeshInstance3D.new()
		var zone_box := BoxMesh.new()
		zone_box.size = Vector3(1.0, 0.16, 1.0)
		zone_tile.mesh = zone_box
		var zone_mat := StandardMaterial3D.new()
		zone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		zone_mat.albedo_color = Color(0.55, 0.4, 0.85) if not bool(entry.get("zone_clear", false)) else Color(0.8, 0.3, 0.25)
		zone_tile.material_override = zone_mat
		return zone_tile

	# A path brush shows a flat tile: tan for painting a path, red for clearing.
	if entry.get("tool", &"") == PATH_TOOL_ID:
		var path_tile := MeshInstance3D.new()
		var path_box := BoxMesh.new()
		path_box.size = Vector3(1.0, 0.16, 1.0)
		path_tile.mesh = path_box
		var path_mat := StandardMaterial3D.new()
		path_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		path_mat.albedo_color = Color(0.82, 0.66, 0.38) if float(entry.get("path_value", 1.0)) >= 0.5 else Color(0.8, 0.3, 0.25)
		path_tile.material_override = path_mat
		return path_tile

	var inst: Node3D = (load(entry.scene) as PackedScene).instantiate() as Node3D
	# Strip scripts before entering the tree so a scripted asset (the chest, or an
	# NPC) doesn't run its _ready and register itself off-screen in this viewport.
	inst.set_script(null)
	# Rocks preview with their real faceted mesh (and mineral tint), aquatic plants with their
	# blades, and GLB-backed assets with their art model — so thumbnails match the placed look.
	RockMeshBuilder.dress(inst, entry)
	AquaticMeshBuilder.dress(inst, entry)
	ModelMeshBuilder.dress(inst, entry)
	# Palms preview with their procedural trunk + frond head at adult size (no-op without the flag).
	PalmMeshBuilder.dress(inst, entry)
	if bool(entry.get(PalmMeshBuilder.PALM_MESH_FLAG, false)):
		PalmMeshBuilder.apply_growth(inst, SceneAssetRegistry.GROWTH_UNITS_MAX)
	inst.scale = Vector3.ONE * float(entry.scale)
	# NPCs are tinted at runtime by their (now-stripped) script, so paint the
	# thumbnail body in its guild colour here instead, to keep the cells distinct.
	if entry.get("category", &"") == NPC_CATEGORY:
		_tint_npc_thumbnail(inst, entry.guild)
	return inst


## Paints an NPC thumbnail body in its guild colour. The script that would normally
## do this (NPCInteractable._setup_guild_appearance) is stripped for thumbnails, so we
## apply a simple flat material to the body parts and an emissive cap to the indicator.
func _tint_npc_thumbnail(root: Node3D, guild: int) -> void:
	var guild_color: Color = ZoneData.GUILD_COLORS.get(guild, Color.WHITE)
	var mesh_root: Node3D = root.get_node_or_null("MeshRoot")
	if mesh_root:
		var body_mat := StandardMaterial3D.new()
		body_mat.albedo_color = guild_color.lerp(Color(0.5, 0.5, 0.5), 0.4)
		for child_name: String in ["Body", "Head", "NoseIndicator", "LeftArm", "RightArm"]:
			var part: MeshInstance3D = mesh_root.get_node_or_null(child_name)
			if part:
				part.material_override = body_mat
	var indicator: MeshInstance3D = root.get_node_or_null("GuildIndicator")
	if indicator:
		var cap_mat := StandardMaterial3D.new()
		cap_mat.albedo_color = guild_color
		cap_mat.emission_enabled = true
		cap_mat.emission = guild_color
		cap_mat.emission_energy_multiplier = 2.0
		indicator.material_override = cap_mat


## Builds the red "X" thumbnail subject for the delete tool: two crossed bars facing
## the framing camera, so the palette cell reads as an unmistakable delete affordance.
func _make_x_icon() -> Node3D:
	var root := Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.95, 0.25, 0.25)
	for angle: float in [45.0, -45.0]:
		var bar := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.3, 0.28, 0.28)
		bar.mesh = box
		bar.material_override = mat
		bar.rotation_degrees = Vector3(0.0, 0.0, angle)
		root.add_child(bar)
	return root


## Builds a simple tool thumbnail for a harvest tool: a wooden handle plus a grey head —
## a single angled blade for the axe (wood), or a double-pointed pick for the pickaxe
## (stone). Both read clearly enough in the small palette cell to tell them apart.
func _make_harvest_icon(kind: StringName) -> Node3D:
	var root := Node3D.new()

	var wood_mat := StandardMaterial3D.new()
	wood_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wood_mat.albedo_color = Color(0.5, 0.33, 0.18)
	var metal_mat := StandardMaterial3D.new()
	metal_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	metal_mat.albedo_color = Color(0.7, 0.72, 0.75)

	# Shared handle: a slim vertical shaft.
	var handle := MeshInstance3D.new()
	var handle_box := BoxMesh.new()
	handle_box.size = Vector3(0.14, 1.4, 0.14)
	handle.mesh = handle_box
	handle.material_override = wood_mat
	root.add_child(handle)

	if kind == SceneAssetRegistry.HARVEST_STONE:
		# Pickaxe: a long thin head across the top of the handle, tilted like a pick.
		var head := MeshInstance3D.new()
		var head_box := BoxMesh.new()
		head_box.size = Vector3(1.1, 0.16, 0.16)
		head.mesh = head_box
		head.material_override = metal_mat
		head.position = Vector3(0.0, 0.62, 0.0)
		head.rotation_degrees = Vector3(0.0, 0.0, 18.0)
		root.add_child(head)
	else:
		# Axe: a single blade offset to one side of the handle's top.
		var blade := MeshInstance3D.new()
		var blade_box := BoxMesh.new()
		blade_box.size = Vector3(0.5, 0.5, 0.12)
		blade.mesh = blade_box
		blade.material_override = metal_mat
		blade.position = Vector3(0.32, 0.55, 0.0)
		blade.rotation_degrees = Vector3(0.0, 0.0, -12.0)
		root.add_child(blade)

	return root


## Positions an orthographic camera to neatly frame `inst` from a 3/4 angle.
func _frame_camera(cam: Camera3D, inst: Node3D, asset_scale: float) -> void:
	var local: AABB = _local_visual_aabb(inst)
	var aabb := AABB(local.position * asset_scale, local.size * asset_scale)
	var center: Vector3 = aabb.position + aabb.size * 0.5
	var extent: float = maxf(maxf(aabb.size.x, aabb.size.y), aabb.size.z)

	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = extent * 1.5 + 0.5
	cam.near = 0.05
	cam.far = extent * 6.0 + 50.0
	var dir: Vector3 = Vector3(0.7, 0.55, 1.0).normalized()
	cam.position = center + dir * (aabb.size.length() + 5.0)
	cam.look_at(center, Vector3.UP)


# ── UI ────────────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	# Status strip (always visible while building).
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "BuildHUD"
	_ui_layer.visible = false
	add_child(_ui_layer)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 18)
	_status_label.add_theme_color_override("font_color", Color(0.3, 0.95, 1.0))
	_status_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_status_label.add_theme_constant_override("outline_size", 6)
	# Full-width strip across the top; the text centres itself within it.
	_status_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_status_label.offset_top = 16.0
	_status_label.offset_bottom = 44.0
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ui_layer.add_child(_status_label)

	# Harvest toast — a transient "+N Item" readout just below the status strip, shown when
	# a harvest tool gathers resources. Hidden until the first harvest fades it in/out.
	_harvest_toast = Label.new()
	_harvest_toast.add_theme_font_size_override("font_size", 22)
	_harvest_toast.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
	_harvest_toast.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_harvest_toast.add_theme_constant_override("outline_size", 6)
	_harvest_toast.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_harvest_toast.offset_top = 48.0
	_harvest_toast.offset_bottom = 80.0
	_harvest_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_harvest_toast.visible = false
	_ui_layer.add_child(_harvest_toast)

	# Asset palette (toggled with right-click).
	_palette_layer = CanvasLayer.new()
	_palette_layer.name = "BuildPalette"
	_palette_layer.visible = false
	add_child(_palette_layer)

	# A full-rect CenterContainer gives the floating panel a real size and keeps
	# it centred on screen (top-level Controls under a CanvasLayer are not laid
	# out by a parent container otherwise).
	var center_box := CenterContainer.new()
	center_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Let clicks outside the panel fall through to _unhandled_input so right-click
	# can still close the palette from anywhere on screen.
	center_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_palette_layer.add_child(center_box)

	_palette_panel = PanelContainer.new()
	# The buttons (STOP) consume their own clicks; the panel itself passes the rest
	# through so a right-click on its backdrop still toggles the palette closed.
	_palette_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	center_box.add_child(_palette_panel)

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.08, 0.08, 0.12, 0.96)
	panel_style.border_color = Color(0.3, 0.7, 0.85, 0.9)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(10)
	panel_style.set_content_margin_all(18)
	_palette_panel.add_theme_stylebox_override("panel", panel_style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	_palette_panel.add_child(vbox)

	# "Save to Core" sits at the very top of the menu so the player can commit the
	# current placements to disk; restored automatically on the next startup.
	_save_button = Button.new()
	_save_button.text = "💾  Save to Core"
	_save_button.tooltip_text = ("Author build_layout.tres (commit it to ship these placements)" if _is_editor()
		else "Persist all placed objects so they survive a restart")
	_save_button.add_theme_font_size_override("font_size", 18)
	_save_button.focus_mode = Control.FOCUS_NONE
	_save_button.pressed.connect(_on_save_to_core_pressed)
	vbox.add_child(_save_button)

	# "Maps…" opens the travel panel: jump between maps to edit, or start a fresh
	# procedural / blank map without leaving build mode.
	var maps_button := Button.new()
	maps_button.text = "🗺  Maps…"
	maps_button.tooltip_text = "Travel between maps, or start a new procedural / blank map"
	maps_button.add_theme_font_size_override("font_size", 18)
	maps_button.focus_mode = Control.FOCUS_NONE
	maps_button.pressed.connect(_open_maps_panel)
	vbox.add_child(maps_button)

	_build_maps_panel()

	var title := Label.new()
	title.text = "Dev Menu — choose an asset"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# Tabs: "Objects" (props, sectioned by subtype), "Terrain" (sculpt + paint tools),
	# "Harvest" (axe / pickaxe), "NPCs", "Travel" (portals + spawn markers), "Zone" (the
	# zone editor) and "Performance" (debug-draw toggles + perf HUD). Each asset cell still
	# binds its global ASSETS index, so selection, placement and serialisation are
	# unaffected by the grouping — only which tab a cell is filed under depends on its
	# category. Each tab's grid is wrapped in a ScrollContainer so a long asset list
	# scrolls inside a compact panel instead of inflating its size.
	var tabs := TabContainer.new()
	tabs.add_theme_font_size_override("font_size", 16)
	# Focus-less so the Tab key (which now toggles the palette) is never consumed by the
	# tab bar's focus navigation and falls through to _unhandled_input.
	tabs.focus_mode = Control.FOCUS_NONE
	# The Objects tab is split into three labelled sections (Decorations / Vegetation /
	# Stone); the Terrain tab into four (sculpt tools / ground paint / vegetation / paths).
	var deco_grid := _make_palette_grid()
	var veg_objects_grid := _make_palette_grid()
	var stone_grid := _make_palette_grid()
	var terrain_tools_grid := _make_palette_grid()
	var terrain_paint_grid := _make_palette_grid()
	var terrain_veg_grid := _make_palette_grid()
	var terrain_path_grid := _make_palette_grid()
	var terrain_zone_grid := _make_palette_grid()
	var harvest_grid := _make_palette_grid()
	var npc_grid := _make_palette_grid()
	var creature_grid := _make_palette_grid()
	var functional_grid := _make_palette_grid()
	tabs.add_child(_wrap_objects_scroll(deco_grid, veg_objects_grid, stone_grid))
	tabs.add_child(_wrap_terrain_scroll(terrain_tools_grid, terrain_paint_grid, terrain_veg_grid, terrain_path_grid, terrain_zone_grid))
	tabs.add_child(_wrap_palette_scroll(harvest_grid, "Harvest"))
	tabs.add_child(_wrap_palette_scroll(npc_grid, "NPCs"))
	tabs.add_child(_wrap_palette_scroll(creature_grid, "Creatures"))
	tabs.add_child(_wrap_palette_scroll(functional_grid, "Travel"))
	tabs.add_child(_build_zone_tab())
	tabs.add_child(_build_systems_tab())
	tabs.add_child(_build_performance_tab())
	vbox.add_child(tabs)

	for i in range(ASSETS.size()):
		match _category_of(i):
			TERRAIN_CATEGORY:
				if _is_vegetation(i):
					terrain_veg_grid.add_child(_build_palette_cell(i))
				elif _is_path(i):
					terrain_path_grid.add_child(_build_palette_cell(i))
				elif _is_zone(i):
					terrain_zone_grid.add_child(_build_palette_cell(i))
				elif _is_paint(i) or _is_eyedropper(i):
					terrain_paint_grid.add_child(_build_palette_cell(i))
				else:
					terrain_tools_grid.add_child(_build_palette_cell(i))
			HARVEST_CATEGORY:
				harvest_grid.add_child(_build_palette_cell(i))
			NPC_CATEGORY:
				npc_grid.add_child(_build_palette_cell(i))
			CREATURE_CATEGORY:
				creature_grid.add_child(_build_palette_cell(i))
			FUNCTIONAL_CATEGORY:
				functional_grid.add_child(_build_palette_cell(i))
			_:
				match _subtype_of(i):
					SceneAssetRegistry.SUBTYPE_VEGETATION:
						veg_objects_grid.add_child(_build_palette_cell(i))
					SceneAssetRegistry.SUBTYPE_STONE:
						stone_grid.add_child(_build_palette_cell(i))
					_:
						deco_grid.add_child(_build_palette_cell(i))


## The dev-menu tab an asset files under, read straight from its catalogue entry.
## Defaults to Objects for entries that declare no category.
func _category_of(index: int) -> StringName:
	return StringName(ASSETS[index].get("category", OBJECT_CATEGORY))


## The Objects-tab section an asset files under (decoration / vegetation / stone).
## Defaults to decoration for entries that declare no subtype.
func _subtype_of(index: int) -> StringName:
	return StringName(ASSETS[index].get("subtype", SceneAssetRegistry.SUBTYPE_DECORATION))


## One palette page: a grid of asset cells laid out in PALETTE_COLUMNS columns.
func _make_palette_grid() -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = PALETTE_COLUMNS
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	return grid


## Wraps a palette grid in a fixed-size, vertically-scrolling container so a tab with
## more cells than fit scrolls rather than forcing the whole menu to grow. The scroll
## carries the tab's display name (TabContainer titles its tabs from their children).
func _wrap_palette_scroll(grid: GridContainer, tab_name: String) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.name = tab_name
	scroll.custom_minimum_size = Vector2(PALETTE_VIEW_WIDTH, PALETTE_VIEW_HEIGHT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(grid)
	return scroll


## The Terrain tab: a single scroll holding five labelled sections — the sculpt/level/delete
## tools, the "Ground Paint" colour swatches, the "Vegetation" painter brushes, the "Paths"
## painter brushes, and the "Zones" border painter — stacked in a column with dividers. The
## scroll is named "Terrain" so the TabContainer titles the tab from it.
func _wrap_terrain_scroll(tools_grid: GridContainer, paint_grid: GridContainer, veg_grid: GridContainer, path_grid: GridContainer, zone_grid: GridContainer) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.name = "Terrain"
	scroll.custom_minimum_size = Vector2(PALETTE_VIEW_WIDTH, PALETTE_VIEW_HEIGHT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	col.add_child(_make_section_header("Sculpt Tools"))
	col.add_child(tools_grid)
	col.add_child(HSeparator.new())
	col.add_child(_make_section_header("Ground Paint"))
	col.add_child(paint_grid)
	col.add_child(HSeparator.new())
	col.add_child(_make_section_header("Vegetation"))
	col.add_child(veg_grid)
	col.add_child(HSeparator.new())
	col.add_child(_make_section_header("Paths"))
	col.add_child(path_grid)
	col.add_child(HSeparator.new())
	col.add_child(_make_section_header("Zones (territory borders — pick the territory on the Zone tab)"))
	col.add_child(zone_grid)

	scroll.add_child(col)
	return scroll


## The Objects tab: a single scroll holding three labelled sections — "Decorations"
## (props), "Vegetation" (plants) and "Stone" (rocks) — stacked in a column with
## dividers, mirroring the Terrain tab's layout. The scroll is named "Objects" so the
## TabContainer titles the tab from it.
func _wrap_objects_scroll(deco_grid: GridContainer, veg_grid: GridContainer, stone_grid: GridContainer) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.name = "Objects"
	scroll.custom_minimum_size = Vector2(PALETTE_VIEW_WIDTH, PALETTE_VIEW_HEIGHT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	col.add_child(_make_section_header("Decorations"))
	col.add_child(deco_grid)
	col.add_child(HSeparator.new())
	col.add_child(_make_section_header("Vegetation"))
	col.add_child(veg_grid)
	col.add_child(HSeparator.new())
	col.add_child(_make_section_header("Stone"))
	col.add_child(stone_grid)

	scroll.add_child(col)
	return scroll


## The Zone tab: the live zone editor (ZoneTabPanel) — per-territory fog settings, the
## 8-layer vegetation tables with weight / density / cluster controls, the zone border
## painter trigger, and a regenerate button that re-runs the succession scatter.
func _build_zone_tab() -> ScrollContainer:
	var panel := ZoneTabPanel.new()
	panel.custom_minimum_size = Vector2(PALETTE_VIEW_WIDTH, PALETTE_VIEW_HEIGHT)
	panel.setup(self)
	return panel


## Applies the Zone tab's table edits to the world: re-scatters the vegetation from the
## edited profiles (deterministic — also exactly what the next launch builds) and
## refreshes the fog where the player stands.
func apply_zone_profile_edits() -> void:
	_regenerate_vegetation()
	_refresh_local_fog()


## Re-reads the fog for the player's current territory — the Zone tab calls this after a
## fog edit so the change shows live when the player stands in the edited territory.
func refresh_zone_fog_live() -> void:
	_refresh_local_fog()


## The Systems tab: dev shortcuts to open the gameplay station menus (Crafting / Cooking)
## without having to find and walk up to a station in the world. Each button emits the
## same SignalBus request the station terminals do, so the overworld controller shows the
## real menu. This is the development entry point for both systems.
func _build_systems_tab() -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.name = "Systems"
	scroll.custom_minimum_size = Vector2(PALETTE_VIEW_WIDTH, PALETTE_VIEW_HEIGHT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 10)
	scroll.add_child(col)

	col.add_child(_make_section_header("Station Menus"))

	var craft_btn := Button.new()
	craft_btn.text = "Open Crafting Station"
	craft_btn.add_theme_font_size_override("font_size", 16)
	craft_btn.focus_mode = Control.FOCUS_NONE
	craft_btn.pressed.connect(func() -> void: SignalBus.open_crafting_requested.emit())
	col.add_child(craft_btn)

	var cook_btn := Button.new()
	cook_btn.text = "Open Cooking Station"
	cook_btn.add_theme_font_size_override("font_size", 16)
	cook_btn.focus_mode = Control.FOCUS_NONE
	cook_btn.pressed.connect(func() -> void: SignalBus.open_cooking_requested.emit())
	col.add_child(cook_btn)

	var forge_btn := Button.new()
	forge_btn.text = "Open Script Forge"
	forge_btn.add_theme_font_size_override("font_size", 16)
	forge_btn.focus_mode = Control.FOCUS_NONE
	forge_btn.pressed.connect(func() -> void: SignalBus.open_script_forge_requested.emit())
	col.add_child(forge_btn)

	var blacksmith_btn := Button.new()
	blacksmith_btn.text = "Open Blacksmith"
	blacksmith_btn.add_theme_font_size_override("font_size", 16)
	blacksmith_btn.focus_mode = Control.FOCUS_NONE
	blacksmith_btn.pressed.connect(func() -> void: SignalBus.open_blacksmith_requested.emit())
	col.add_child(blacksmith_btn)

	var snippets_btn := Button.new()
	snippets_btn.text = "Grant Sample Code Snippets"
	snippets_btn.add_theme_font_size_override("font_size", 16)
	snippets_btn.focus_mode = Control.FOCUS_NONE
	snippets_btn.pressed.connect(func() -> void: ScriptForge.grant_sample_snippets())
	col.add_child(snippets_btn)

	var weapon_parts_btn := Button.new()
	weapon_parts_btn.text = "Grant Sample Weapon Gear (Blacksmith)"
	weapon_parts_btn.add_theme_font_size_override("font_size", 16)
	weapon_parts_btn.focus_mode = Control.FOCUS_NONE
	weapon_parts_btn.pressed.connect(_grant_sample_weapon_gear)
	col.add_child(weapon_parts_btn)

	var note := Label.new()
	note.text = "Opens the same menu as the in-world Crafting Bench / Cooking Station.\nIn the finished game these are reached by interacting with the stations.\nScript Forge compiles code snippets (datashard loot) into Scripts."
	note.add_theme_font_size_override("font_size", 12)
	note.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65))
	col.add_child(note)

	return scroll


## Dev helper: grants a few loose weapon components so the Blacksmith forge can be tried without a play
## session's worth of looting. (The legacy disassemblable one-piece weapons were removed.)
func _grant_sample_weapon_gear() -> void:
	InventoryManager.add_item("blade_cutlass_gold", 1)
	InventoryManager.add_item("handle_leather", 1)


## The Performance tab: debug-draw toggles (Normal / Overdraw / Wireframe), a live FPS
## readout, and the switch for the always-on PerfHud overlay. Unlike the pause menu's
## Performance panel this rides along during normal editing — and the debug-draw mode is
## deliberately NOT reset when dev mode closes, so overdraw / wireframe can be inspected
## while playing. (Opening and closing Pause → Performance still resets it.)
func _build_performance_tab() -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.name = "Performance"
	scroll.custom_minimum_size = Vector2(PALETTE_VIEW_WIDTH, PALETTE_VIEW_HEIGHT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 10)
	scroll.add_child(col)

	col.add_child(_make_section_header("Render Debug View"))
	var dd_row := HBoxContainer.new()
	dd_row.add_theme_constant_override("separation", 10)
	col.add_child(dd_row)
	_add_perf_debug_draw_button(dd_row, "Normal", Viewport.DEBUG_DRAW_DISABLED)
	_add_perf_debug_draw_button(dd_row, "Overdraw", Viewport.DEBUG_DRAW_OVERDRAW)
	_add_perf_debug_draw_button(dd_row, "Wireframe", Viewport.DEBUG_DRAW_WIREFRAME)
	# Wireframe debug draw only generates wireframes for meshes created after this flag is
	# set — set it as the tab is built so as much of the scene as possible can show it.
	RenderingServer.set_debug_generate_wireframes(true)

	var dd_note := Label.new()
	dd_note.text = "Debug draw modes are limited on the Compatibility renderer — if the view doesn't\nchange, the mode is unsupported here. The chosen mode stays on after leaving dev mode."
	dd_note.add_theme_font_size_override("font_size", 12)
	dd_note.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65))
	col.add_child(dd_note)

	col.add_child(HSeparator.new())
	col.add_child(_make_section_header("Live Stats"))

	_perf_fps_label = Label.new()
	_perf_fps_label.text = "FPS: —"
	_perf_fps_label.add_theme_font_size_override("font_size", 16)
	_perf_fps_label.add_theme_color_override("font_color", Color.WHITE)
	col.add_child(_perf_fps_label)

	var hud_toggle := CheckButton.new()
	hud_toggle.text = "Show performance HUD (FPS, frame time, draw calls…)"
	hud_toggle.add_theme_font_size_override("font_size", 15)
	hud_toggle.focus_mode = Control.FOCUS_NONE
	hud_toggle.toggled.connect(_on_perf_hud_toggled)
	col.add_child(hud_toggle)

	var hud_note := Label.new()
	hud_note.text = "The HUD stays pinned top-right after leaving dev mode. For full attribution\n(per-category GPU costs), use Pause → Performance → Measure Scene Costs."
	hud_note.add_theme_font_size_override("font_size", 12)
	hud_note.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65))
	col.add_child(hud_note)

	return scroll


## One debug-draw mode button on the Performance tab. Mirrors the pause-menu panel's
## buttons, but the chosen mode is left in place when dev mode closes.
func _add_perf_debug_draw_button(row: HBoxContainer, text: String, mode: Viewport.DebugDraw) -> void:
	var btn := Button.new()
	btn.text = text
	btn.add_theme_font_size_override("font_size", 15)
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(_set_debug_draw.bind(mode))
	row.add_child(btn)


func _set_debug_draw(mode: Viewport.DebugDraw) -> void:
	var vp: Viewport = get_viewport()
	if vp:
		vp.debug_draw = mode


## Shows or hides the always-on performance HUD overlay, creating it on first use.
func _on_perf_hud_toggled(pressed: bool) -> void:
	if _perf_hud == null:
		if not pressed:
			return
		_perf_hud = PerfHud.new()
		add_child(_perf_hud)
	_perf_hud.set_hud_visible(pressed)


## Refreshes the Performance tab's FPS readout at 4 Hz while the palette is open.
func _refresh_perf_tab(delta: float) -> void:
	if _perf_fps_label == null:
		return
	_perf_refresh_accum += delta
	if _perf_refresh_accum < 0.25:
		return
	_perf_refresh_accum = 0.0
	var fps: float = Performance.get_monitor(Performance.TIME_FPS)
	_perf_fps_label.text = "FPS: %.0f   •   Frame: %.2f ms   •   Draw calls: %d   •   Primitives: %d" % [
		fps,
		1000.0 / maxf(1.0, fps),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
	]


## A small section heading used inside a palette tab to separate its groups of cells.
func _make_section_header(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color(0.55, 0.8, 0.95))
	return label


## One palette entry: a square preview button with the asset name beneath it.
func _build_palette_cell(index: int) -> Control:
	var entry: Dictionary = ASSETS[index]

	var cell := VBoxContainer.new()
	cell.add_theme_constant_override("separation", 4)

	var button := TextureButton.new()
	button.custom_minimum_size = Vector2(THUMB_SIZE, THUMB_SIZE)
	button.ignore_texture_size = true
	button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	button.texture_normal = _thumb_textures[index]
	button.tooltip_text = entry.name
	# Focus-less so the palette never holds keyboard focus — Tab stays free to toggle it.
	button.focus_mode = Control.FOCUS_NONE

	# A framed background so the transparent thumbnails read as cards.
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(0.16, 0.16, 0.22, 1.0)
	frame.border_color = Color(0.35, 0.35, 0.45, 1.0)
	frame.set_border_width_all(1)
	frame.set_corner_radius_all(6)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", frame)
	panel.add_child(button)
	cell.add_child(panel)

	button.pressed.connect(_on_asset_selected.bind(index))

	var label := Label.new()
	label.text = entry.name
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.9))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.custom_minimum_size = Vector2(THUMB_SIZE, 0)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cell.add_child(label)

	return cell


func _on_asset_selected(index: int) -> void:
	# Flush an in-progress stroke before switching tools so its edit (and undo entry) lands.
	_flush_active_strokes()
	_selected_index = index
	_palette_layer.visible = false
	_rebuild_ghost()
	_update_status()
	# Selecting a portal asset opens its destination chooser before placing: any map (or
	# spawn) for the blue inter-map portal, this map's spawn points for the red intra-map one.
	if _is_functional(index):
		match StringName(ASSETS[index].id):
			&"portal":
				_open_portal_target_panel()
			&"portal_red":
				_open_red_portal_target_panel()


func _update_status() -> void:
	if _status_label == null:
		return
	if _selected_index < 0:
		_status_label.text = "DEV MODE  •  Tab: palette  •  Space: fly  •  MMB-drag: look  •  B: exit"
	elif _is_sculpt(_selected_index):
		_status_label.text = "TERRAIN SCULPT  •  Hold Left: raise  •  Hold Right: lower  •  Scroll: brush size (%d)  •  Tab: palette  •  B: exit" % int(_brush_radius)
	elif _is_flatten(_selected_index):
		_status_label.text = "PLANE NORMALIZER  •  Hold Left: flatten to cursor height  •  Scroll: square size (%d)  •  Tab: palette  •  B: exit" % int(_brush_radius)
	elif _is_smooth(_selected_index):
		_status_label.text = "SMOOTH TERRAIN  •  Hold Left: smooth  •  Scroll: brush size (%d)  •  Shift+Scroll: strength (×%.2f)  •  Tab: palette  •  B: exit" % [int(_brush_radius), _strength_mult]
	elif _is_eyedropper(_selected_index):
		_status_label.text = "EYEDROPPER  •  Left-click: sample ground colour into the Custom swatch  •  Tab: palette  •  B: exit"
	elif _is_paint(_selected_index):
		_status_label.text = "GROUND PAINT — %s  •  Hold Left: paint  •  Scroll: brush size (%d)  •  Shift+Scroll: strength (×%.2f)  •  Tab: palette  •  B: exit" % [String(ASSETS[_selected_index].name), int(_brush_radius), _strength_mult]
	elif _is_vegetation(_selected_index):
		var veg_verb: String = "plant" if _veg_value_of(_selected_index) >= 0.5 else "clear"
		_status_label.text = "VEGETATION — %s  •  Hold Left: %s  •  Scroll: brush size (%d)  •  Tab: palette  •  B: exit" % [String(ASSETS[_selected_index].name), veg_verb, int(_brush_radius)]
	elif _is_path(_selected_index):
		var path_verb: String = "paint path" if _path_value_of(_selected_index) >= 0.5 else "clear path"
		_status_label.text = "PATHS — %s  •  Hold Left: %s  •  Scroll: brush size (%d)  •  Tab: palette  •  B: exit" % [String(ASSETS[_selected_index].name), path_verb, int(_brush_radius)]
	elif _is_zone(_selected_index):
		var zone_territory: int = _zone_value_of(_selected_index)
		var zone_what: String = String(ZoneData.TERRITORY_NAMES.get(zone_territory, "?")) if zone_territory >= 0 else "back to grid"
		_status_label.text = "ZONE PAINTER — %s  •  Hold Left: paint borders  •  Scroll: brush size (%d)  •  Tab: palette  •  B: exit" % [zone_what, int(_brush_radius)]
	elif _is_delete(_selected_index):
		_status_label.text = "DELETE  •  Hover an object (red)  •  Left-click: remove  •  Tab: palette  •  B: exit"
	elif _is_harvest(_selected_index):
		var tool_name: String = String(ASSETS[_selected_index].name).to_upper()
		if _delete_hover and is_instance_valid(_delete_hover):
			# Preview the exact yield of the hovered object: its growth-unit count, of the
			# object's own yield item when it carries one (ore / gem rocks).
			var units: int = SceneAssetRegistry.growth_units_for(_growth_mult_of(_delete_hover))
			var yield_id: String = String(ASSETS[_selected_index].get("yield_item", ""))
			if _delete_hover.has_meta(SceneAssetRegistry.YIELD_ITEM_META):
				yield_id = String(_delete_hover.get_meta(SceneAssetRegistry.YIELD_ITEM_META))
			var item: Dictionary = ItemDatabase.get_item(yield_id)
			_status_label.text = "%s  •  Left-click harvests +%d %s  •  Tab: palette  •  B: exit" % [tool_name, units, String(item.get("name", "items"))]
		else:
			var what: String = "rock" if _harvest_kind_of(_selected_index) == SceneAssetRegistry.HARVEST_STONE else "tree or bush"
			_status_label.text = "%s  •  Hover a %s (green)  •  Left-click: harvest  •  Tab: palette  •  B: exit" % [tool_name, what]
	else:
		var name_text: String = ASSETS[_selected_index].name
		if _is_functional(_selected_index):
			var fid: StringName = StringName(ASSETS[_selected_index].id)
			if fid == &"portal":
				name_text += "  →  %s" % str(_pending_portal_target.get("target_map_id", "festival"))
				var spawn_hint: String = str(_pending_portal_target.get("target_spawn", ""))
				if spawn_hint != "":
					name_text += " / " + spawn_hint
			elif fid == &"portal_red":
				var red_spawn: String = str(_pending_portal_target.get("target_spawn", ""))
				name_text += "  →  this map / %s" % (red_spawn if red_spawn != "" else "default spawn")
		var snap_hint: String = "Autosnap %s (L)" % ("on" if _autosnap else "off")
		if _snap_enabled:
			snap_hint += "  •  Grid %.1f (K)" % _snap_grid
		_status_label.text = "DEV MODE  •  %s  •  Scale %.2f× ([ / ])  •  Rot %d° (wheel)  •  %s  •  Place  •  M: save structure  •  Tab: palette  •  B: exit" % [name_text, _place_scale, int(round(rad_to_deg(_place_rotation))), snap_hint]


# ── Maps panel ────────────────────────────────────────────────────────────────

## Builds the (hidden) travel panel chrome once; its map list is rebuilt on every open.
func _build_maps_panel() -> void:
	_maps_layer = CanvasLayer.new()
	_maps_layer.name = "BuildMapsPanel"
	_maps_layer.visible = false
	add_child(_maps_layer)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_maps_layer.add_child(center)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.08, 0.08, 0.12, 0.96)
	panel_style.border_color = Color(0.3, 0.7, 0.85, 0.9)
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(10)
	panel_style.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	_maps_title = Label.new()
	_maps_title.text = "Maps — travel & create"
	_maps_title.add_theme_font_size_override("font_size", 22)
	_maps_title.add_theme_color_override("font_color", Color.WHITE)
	_maps_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_maps_title)

	_maps_list = VBoxContainer.new()
	_maps_list.add_theme_constant_override("separation", 6)
	vbox.add_child(_maps_list)


## Opens the travel panel, rebuilding its list from the live map registry: the authored
## maps, the current procedural map's dungeons (or its parent overworld from inside a
## dungeon), and the new-map starters.
func _open_maps_panel() -> void:
	if _maps_layer == null:
		return
	_palette_layer.visible = false
	_maps_title.text = "Maps — travel & create"
	for child: Node in _maps_list.get_children():
		child.queue_free()

	var current: StringName = _current_map_id()
	var router: MapRouter = get_tree().get_first_node_in_group("map_router") as MapRouter
	if router:
		for id: Variant in router.map_scenes:
			_add_map_entry(StringName(id), String(id).capitalize(), current)
	if ProceduralMapRegistry.is_procedural_id(current) and not ProceduralMapRegistry.is_dungeon_id(current):
		_add_map_entry(current, "%s (current)" % String(current), current)
		if not ProceduralMapRegistry.is_blank_id(current):
			var def: MapDefinition = ProceduralMapRegistry.definition_for(current)
			var seed_value: int = ProceduralMapRegistry.parse_seed(current)
			var count: int = MapGenerator.portal_points(seed_value, def).size() if def else 0
			for i in range(count):
				_add_map_entry(ProceduralMapRegistry.make_dungeon_id(seed_value, i), "Dungeon %d" % (i + 1), current)
	elif ProceduralMapRegistry.is_dungeon_id(current):
		_add_map_entry(current, "%s (current)" % String(current), current)
		# Region dungeons (idungeon) belong to the infinite overworld, not procgen.
		var parent_id: StringName = ProceduralMapRegistry.make_infinite_id(ProceduralMapRegistry.parse_seed(current)) \
				if ProceduralMapRegistry.is_infinite_dungeon_id(current) \
				else ProceduralMapRegistry.make_overworld_id(ProceduralMapRegistry.parse_seed(current))
		_add_map_entry(parent_id, "Back to %s" % String(parent_id), current)

	_maps_list.add_child(HSeparator.new())
	_add_action_entry("🛠  Map Maker (design a biome world)…", _open_map_maker_panel)
	_add_action_entry("✨  New procedural map (random seed)",
		func() -> void: _travel_to(ProceduralMapRegistry.make_overworld_id(randi() % 1000000000)))
	_add_action_entry("⬜  New blank map (flat canvas)",
		func() -> void: _travel_to(ProceduralMapRegistry.make_blank_id(randi() % 1000000000)))
	_maps_list.add_child(HSeparator.new())
	_add_action_entry("Close", func() -> void: _maps_layer.visible = false)

	_maps_layer.visible = true


## Opens the Map Maker: a config editor for a brand-new infinite biome world. Reuses the
## maps-panel chrome (retitled), rebuilt after every edit so the controls always reflect the
## live config. The player tunes the seed, terrain-height preset, biome size and which biomes
## may appear, then either travels straight there or drops a portal to it in front of them.
func _open_map_maker_panel() -> void:
	if _maps_layer == null:
		return
	if _map_maker_config == null:
		_map_maker_config = MapGenConfig.new(randi() % 1000000000)
	_palette_layer.visible = false
	_maps_title.text = "Map Maker — design a biome world"
	for child: Node in _maps_list.get_children():
		child.queue_free()
	var cfg: MapGenConfig = _map_maker_config

	# Every control is a named method bound per row (no multi-line lambdas / loop-variable
	# captures), so each button does exactly one well-defined thing.
	_add_action_entry("🎲  Seed: %d   (click to reroll)" % cfg.seed_value, _maker_reroll_seed)
	_add_action_entry("⛰  Terrain height: %s" % MapGenConfig.HEIGHT_NAMES[cfg.height_preset], _maker_cycle_height)
	_add_action_entry("🌐  Biome size: %s" % MapGenConfig.SIZE_NAMES[cfg.size_preset], _maker_cycle_size)

	_maps_list.add_child(HSeparator.new())
	_add_maps_info_label("Biomes (click to add / remove):")
	for territory: int in BiomeData.all_biomes():
		var on: bool = cfg.biome_enabled(territory)
		var biome_name: String = String(ZoneData.TERRITORY_NAMES.get(territory, "Biome %d" % territory))
		_add_action_entry("%s  %s" % ["☑" if on else "☐", biome_name], _toggle_maker_biome.bind(territory))

	_maps_list.add_child(HSeparator.new())
	var map_id: StringName = ProceduralMapRegistry.make_infinite_id_for(cfg)
	_add_action_entry("🌀  Spawn a portal to this world in front of me", _maker_spawn_portal.bind(map_id))
	_add_action_entry("➡  Travel to this world now", _travel_to.bind(map_id))
	_maps_list.add_child(HSeparator.new())
	_add_action_entry("‹  Back to Maps", _open_maps_panel)

	_maps_layer.visible = true


## Rerolls the Map Maker's seed and rebuilds the panel.
func _maker_reroll_seed() -> void:
	if _map_maker_config:
		_map_maker_config.seed_value = randi() % 1000000000
		_open_map_maker_panel()


## Cycles the terrain-height preset (Superflat → … → Extreme → wrap) and rebuilds the panel.
func _maker_cycle_height() -> void:
	if _map_maker_config:
		_map_maker_config.height_preset = (_map_maker_config.height_preset + 1) % MapGenConfig.HEIGHT_NAMES.size()
		_open_map_maker_panel()


## Cycles the biome-size preset (Small → … → XXL → wrap) and rebuilds the panel.
func _maker_cycle_size() -> void:
	if _map_maker_config:
		_map_maker_config.size_preset = (_map_maker_config.size_preset + 1) % MapGenConfig.SIZE_NAMES.size()
		_open_map_maker_panel()


## Drops a portal to the designed world in front of the player and closes the panel.
func _maker_spawn_portal(map_id: StringName) -> void:
	_spawn_portal_to(map_id)
	if _maps_layer:
		_maps_layer.visible = false


## Toggles a biome on/off in the Map Maker config and rebuilds the panel (bound per row).
func _toggle_maker_biome(territory: int) -> void:
	if _map_maker_config:
		_map_maker_config.toggle_biome(territory)
		_open_map_maker_panel()


## Adds a plain (non-interactive) caption row to the maps list.
func _add_maps_info_label(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color(0.8, 0.85, 0.9))
	_maps_list.add_child(label)


## Drops a configured inter-map portal to `map_id` a few metres in front of the player,
## seated on the ground. Stamped exactly like a hand-placed portal, so "Save to Core"
## persists it and the delete tool / Ctrl+Z can remove it. This is the Map Maker's commit
## that doesn't whisk the player away — they walk into the portal when ready.
func _spawn_portal_to(map_id: StringName) -> void:
	var index: int = _asset_index_by_id(&"portal")
	if index < 0 or _player == null or _spawn_root == null:
		return
	var inst: Node3D = _instantiate_asset(index, 1.0)
	if inst == null:
		return
	var extra: Dictionary = {"target_map_id": String(map_id), "target_spawn": ""}
	_configure_functional(inst, extra)
	inst.set_meta(EXTRA_META, extra)
	inst.set_meta(ASSET_ID_META, ASSETS[index].id)
	inst.set_meta(SCALE_META, 1.0)
	_stamp_pin_offset(inst, index)
	_spawn_root.add_child(inst)
	var pos: Vector3 = _portal_drop_position()
	_anchor_to_ground(inst, pos)
	_push_undo({"kind": &"place", "node": inst})
	_flash_build_toast("Portal placed → %s" % String(map_id))


## A point ~5m in front of the player (camera-relative, flattened), seated on the ground.
func _portal_drop_position() -> Vector3:
	var p: Vector3 = _player.global_position
	var fwd: Vector3 = Vector3.FORWARD
	if _camera:
		fwd = -_camera.global_basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var x: float = p.x + fwd.x * 5.0
	var z: float = p.z + fwd.z * 5.0
	return Vector3(x, _ground_y_at(x, z, p.y), z)


## Ground height at (x, z) via a straight-down physics ray (works on both the finite terrain
## and the infinite chunked terrain, which share physics layer 1). Falls back to `fallback`.
func _ground_y_at(x: float, z: float, fallback: float) -> float:
	if _player == null:
		return fallback
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(Vector3(x, fallback + 300.0, z), Vector3(x, fallback - 300.0, z))
	query.collision_mask = TERRAIN_MASK
	query.exclude = [_player.get_rid()]
	var hit: Dictionary = space.intersect_ray(query)
	return float(hit.position.y) if not hit.is_empty() else fallback


## Flashes a transient message on the build HUD (reuses the harvest toast label/tween).
func _flash_build_toast(text: String) -> void:
	if _harvest_toast == null:
		return
	_harvest_toast.text = text
	_harvest_toast.visible = true
	_harvest_toast.modulate.a = 1.0
	if _harvest_toast_tween != null and _harvest_toast_tween.is_valid():
		_harvest_toast_tween.kill()
	_harvest_toast_tween = create_tween()
	_harvest_toast_tween.tween_interval(1.4)
	_harvest_toast_tween.tween_property(_harvest_toast, "modulate:a", 0.0, 0.6)
	_harvest_toast_tween.tween_callback(func() -> void: _harvest_toast.visible = false)


## Adds one travel button to the maps list; the current map's entry is shown disabled.
func _add_map_entry(map_id: StringName, label: String, current: StringName) -> void:
	var button := Button.new()
	button.text = label
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 16)
	if map_id == current:
		button.disabled = true
	else:
		button.pressed.connect(func() -> void: _travel_to(map_id))
	_maps_list.add_child(button)


## Adds a non-travel action button (new map / close) to the maps list.
func _add_action_entry(label: String, action: Callable) -> void:
	var button := Button.new()
	button.text = label
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 16)
	button.pressed.connect(action)
	_maps_list.add_child(button)


## Opens the portal target chooser (the maps panel chrome, retitled): pick the destination
## map — or a spawn marker placed on the current map — for the portal about to be placed.
func _open_portal_target_panel() -> void:
	if _maps_layer == null:
		return
	_palette_layer.visible = false
	_maps_title.text = "Portal destination"
	for child: Node in _maps_list.get_children():
		child.queue_free()

	var current: StringName = _current_map_id()
	var router: MapRouter = get_tree().get_first_node_in_group("map_router") as MapRouter
	if router:
		for id: Variant in router.map_scenes:
			var map_id: StringName = StringName(id)
			_add_action_entry("→  %s" % String(id).capitalize(),
				func() -> void: _choose_portal_target(map_id, &""))
	if ProceduralMapRegistry.is_procedural_id(current):
		_add_action_entry("→  %s (this map's spawn)" % String(current),
			func() -> void: _choose_portal_target(current, &""))
	# Spawn markers placed on this map make in-map teleports (or precise arrivals) possible.
	for node: Node in get_tree().get_nodes_in_group("spawn_marker"):
		var marker: SpawnMarker = node as SpawnMarker
		if marker:
			var spawn: StringName = marker.spawn_name
			_add_action_entry("→  This map — spawn point \"%s\"" % String(spawn),
				func() -> void: _choose_portal_target(current, spawn))
	_maps_list.add_child(HSeparator.new())
	_add_action_entry("Cancel", _cancel_portal_target)

	_maps_layer.visible = true


## Opens the red (intra-map) portal's destination chooser: this map's default spawn, plus
## any hand-placed spawn markers. Same panel chrome as the inter-map chooser, but no other
## maps are offered — the red portal teleports within the map it stands on.
func _open_red_portal_target_panel() -> void:
	if _maps_layer == null:
		return
	_palette_layer.visible = false
	# Drop any destination left over from the blue portal — it may point at another map.
	_pending_portal_target = {}
	_maps_title.text = "Red portal destination (this map)"
	for child: Node in _maps_list.get_children():
		child.queue_free()

	var current: StringName = _current_map_id()
	_add_action_entry("→  This map's default spawn",
		func() -> void: _choose_portal_target(current, &""))
	for node: Node in get_tree().get_nodes_in_group("spawn_marker"):
		var marker: SpawnMarker = node as SpawnMarker
		if marker:
			var spawn: StringName = marker.spawn_name
			_add_action_entry("→  Spawn point \"%s\"" % String(spawn),
				func() -> void: _choose_portal_target(current, spawn))
	_maps_list.add_child(HSeparator.new())
	_add_action_entry("Cancel", _cancel_portal_target)

	_maps_layer.visible = true


## Cancel on the portal target chooser: deselect the portal asset entirely.
func _cancel_portal_target() -> void:
	_maps_layer.visible = false
	_selected_index = -1
	_clear_ghost()
	_update_status()


## Locks in the pending portal destination and returns to placing.
func _choose_portal_target(map_id: StringName, spawn_name: StringName) -> void:
	_pending_portal_target = {"target_map_id": String(map_id), "target_spawn": String(spawn_name)}
	_maps_layer.visible = false
	_update_status()


## Swaps to `map_id` through MapRouter, behind the LOADING veil (so the infinite map's spawn-ring
## preload spike is hidden). Build mode stays engaged — freeze_player is false so the veiled
## transition doesn't fight build mode's own input handling; _on_map_changed rebinds the tools to
## the incoming map and restores (or generates) its layout.
func _travel_to(map_id: StringName) -> void:
	_maps_layer.visible = false
	_flush_active_strokes()
	var router: MapRouter = get_tree().get_first_node_in_group("map_router") as MapRouter
	if router == null:
		push_warning("BuildModeController: no MapRouter found — cannot travel.")
		return
	await router.transition_to(map_id, &"", false)
	_update_status()


# ── Persistence (Save to Core) ──────────────────────────────────────────────────

func _on_save_to_core_pressed() -> void:
	var ok: bool = _save_to_core()
	if _save_button == null:
		return
	# Flash a confirmation on the button itself, then restore its label. The editor
	# path writes a committable .tres; the runtime path a user:// snapshot.
	if ok:
		_save_button.text = "✓  Wrote .tres" if _is_editor() else "✓  Saved!"
	else:
		_save_button.text = "✗  Save failed"
	_save_button.disabled = true
	var timer: SceneTreeTimer = get_tree().create_timer(1.2)
	timer.timeout.connect(_reset_save_button)


func _reset_save_button() -> void:
	if _save_button == null:
		return
	_save_button.text = "💾  Save to Core"
	_save_button.disabled = false


## True when running from the Godot editor, where res:// is writable so build mode
## can author a committable .tres. False in an exported build (player).
func _is_editor() -> bool:
	return OS.has_feature("editor")


## Persists the current placements. From the editor this authors the committable
## res://…/build_layout.tres; in an exported build (where res:// is read-only) it
## falls back to a user:// JSON snapshot of the player's own layout.
func _save_to_core() -> bool:
	if _spawn_root == null:
		return false
	var placements: Array = _collect_placements()
	if _is_editor():
		return _save_layout_resource(placements)
	return _save_layout_json(placements)


## Gathers every hand-placed object as {id: StringName, position: Vector3,
## rotation: Vector3}. The ghost preview is skipped (it carries no ASSET_ID_META).
func _collect_placements() -> Array:
	var out: Array = []
	for child: Node in _spawn_root.get_children():
		if child == _ghost:
			continue
		if not (child is Node3D) or not child.has_meta(ASSET_ID_META):
			continue
		var node: Node3D = child as Node3D
		out.append({
			"id": StringName(node.get_meta(ASSET_ID_META)),
			"position": node.global_position,
			"rotation": node.rotation,
			"scale": float(node.get_meta(SCALE_META, 1.0)),
			"extra": node.get_meta(EXTRA_META, {}),
		})
	return out


## Snaps a placement point's XZ to the snap grid (Y untouched — _anchor_to_ground re-seats it), so
## walls / floors line up. A no-op when snap is off.
func _snap_xz(p: Vector3) -> Vector3:
	if not _snap_enabled:
		return p
	return Vector3(roundf(p.x / _snap_grid) * _snap_grid, p.y, roundf(p.z / _snap_grid) * _snap_grid)


## True when the catalogue entry at `index` is a building piece (placed free + grid-snapped to pieces).
func _is_build_piece(index: int) -> bool:
	return index >= 0 and index < ASSETS.size() and bool(ASSETS[index].get("build_piece", false))


## The world position for a building piece under the cursor: when snap is off, the raw ray hit; when on,
## the hit snapped to the grid — RELATIVE to the building piece the ray landed on (so the new piece tiles
## edge-to-edge / coplanar with it, giving flat floors over any terrain), or to the world grid on bare
## ground. Snaps all three axes (no ground anchor — clipping into the terrain is intentional here).
func _build_piece_position(hit: Dictionary, piece: Node3D) -> Vector3:
	var p: Vector3 = hit.get("position", Vector3.ZERO)
	var anchor: Node3D = _build_piece_root(hit.get("collider"))
	# Auto-snap: edge-align to the piece under the cursor using both pieces' real footprints, so docks /
	# floors of any size extend into a continuous, lined-up structure.
	if _autosnap and anchor != null and piece != null:
		return _edge_snap(anchor, piece, p)
	if not _snap_enabled:
		return p
	if anchor != null:
		# Fixed-grid snap relative to the piece under the cursor (coplanar tiling at the grid size).
		var o: Vector3 = anchor.global_position
		return o + ((p - o) / _snap_grid).round() * _snap_grid
	# On bare terrain: snap XZ to the world grid but keep the piece ON the ground (Y = hit) so the first
	# piece doesn't float; extend a flat run by then aiming at THIS piece.
	return Vector3(roundf(p.x / _snap_grid) * _snap_grid, p.y, roundf(p.z / _snap_grid) * _snap_grid)


## Edge-snaps `piece` flush against `anchor` in the cardinal direction the cursor points, aligned (same
## centre on the other axes), using each piece's world footprint — so a new dock/floor lands exactly
## beside the one under the cursor and the run stays straight. Returns the global_position to set.
func _edge_snap(anchor: Node3D, piece: Node3D, hit_point: Vector3) -> Vector3:
	var a: AABB = _world_aabb(anchor)
	var h: AABB = _world_aabb(piece)
	var ac: Vector3 = a.get_center()
	var off: Vector3 = hit_point - ac
	var target: Vector3
	if absf(off.x) >= absf(off.z):
		var d: float = signf(off.x)
		if d == 0.0:
			d = 1.0
		target = Vector3(ac.x + d * (a.size.x + h.size.x) * 0.5, ac.y, ac.z)
	else:
		var d2: float = signf(off.z)
		if d2 == 0.0:
			d2 = 1.0
		target = Vector3(ac.x, ac.y, ac.z + d2 * (a.size.z + h.size.z) * 0.5)
	# Place the piece so its OWN AABB centre lands on `target` (robust to off-centre model pivots).
	return target - (h.get_center() - piece.global_position)


## A node's world-space visual AABB (its local mesh bounds transformed by its global transform).
func _world_aabb(node: Node3D) -> AABB:
	return node.global_transform * ModelMeshBuilder.merged_aabb(node)


## The placed building-piece node the ray hit (walking up from its collider), or null when the ray hit
## terrain / a non-piece. Used to snap a new piece relative to the one under the cursor.
func _build_piece_root(collider: Object) -> Node3D:
	var n: Node = collider as Node
	while n != null:
		if n is Node3D and (n as Node3D).has_meta(BUILD_PIECE_META):
			return n as Node3D
		n = n.get_parent()
	return null


## Gives a placed building piece a simple box collider (from its visual AABB) so the player can stand on
## floors / bump walls while testing AND so the next piece's ray can snap to it. Skips assets that already
## bring their own collision (authored .tscn or a future GLB) — those just work. The merged, saved
## structure builds its own compound collider (BuildingMeshMerger), so this is the live-editing collider.
func _ensure_build_collision(inst: Node3D) -> void:
	for c: Node in inst.get_children():
		if c is CollisionObject3D:
			return
	var local: AABB = ModelMeshBuilder.merged_aabb(inst)
	if local.size.x <= 0.0 and local.size.y <= 0.0 and local.size.z <= 0.0:
		return
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = TERRAIN_MASK   # walkable / ray-hittable like the terrain
	body.collision_mask = 0
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = local.size
	cs.shape = box
	cs.position = local.position + local.size * 0.5
	body.add_child(cs)
	inst.add_child(body)


## Flashes a transient message on the build-mode status bar, reverting to the tool's normal status
## after a moment (mirrors the Save-button flash / harvest flash pattern).
func _flash_message(text: String) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	var timer: SceneTreeTimer = get_tree().create_timer(1.8)
	timer.timeout.connect(_update_status)


## Opens a small popup to NAME the structure, then saves the current hand-placed objects under that name
## (Enter or Save confirms; Esc / X cancels). No placements → a status hint instead of an empty save.
func _open_structure_name_dialog() -> void:
	var placements: Array = _collect_placements()
	if placements.is_empty():
		_flash_message("Place objects first, then press M to save them as a structure")
		return
	var dialog: AcceptDialog = AcceptDialog.new()
	dialog.title = "Save Structure"
	dialog.ok_button_text = "Save"
	dialog.unresizable = false
	var vbox: VBoxContainer = VBoxContainer.new()
	var label: Label = Label.new()
	label.text = "Structure name:"
	var edit: LineEdit = LineEdit.new()
	edit.text = "My Structure"
	edit.custom_minimum_size = Vector2(300, 0)
	vbox.add_child(label)
	vbox.add_child(edit)
	dialog.add_child(vbox)
	dialog.register_text_enter(edit)   # Enter in the field confirms
	add_child(dialog)
	dialog.confirmed.connect(func() -> void: _save_structure_named(edit.text, placements))
	# Free the dialog whenever it closes (Save, Esc or the window X), so nothing lingers.
	dialog.visibility_changed.connect(func() -> void:
		if not dialog.visible:
			dialog.queue_free()
	)
	dialog.popup_centered(Vector2i(360, 150))
	edit.grab_focus()
	edit.select_all()


## Saves `placements` as a reusable BuildingDefinition named `structure_name` (→ BuildingLibrary), so the
## map generator can spawn it as one merged, optimized object. Pieces are stored RELATIVE to the
## structure's low corner. Set the saved .tres's biome_weights (or place it explicitly) to control where
## it spawns. Build on flat ground — the structure is a rigid prefab, re-seated as a block at each spawn.
func _save_structure_named(structure_name: String, placements: Array) -> void:
	if placements.is_empty():
		return
	var id: StringName = _slugify(structure_name)
	if id == &"":
		id = _next_structure_id()
	# Structure origin = the min corner across all pieces (lowest + most -X/-Z), so pieces are local.
	var origin: Vector3 = placements[0].position
	for p: Dictionary in placements:
		var pos: Vector3 = p.position
		origin.x = minf(origin.x, pos.x)
		origin.y = minf(origin.y, pos.y)
		origin.z = minf(origin.z, pos.z)
	var def: BuildingDefinition = BuildingDefinition.new()
	def.building_id = id
	def.display_name = structure_name.strip_edges() if structure_name.strip_edges() != "" else String(id)
	for p: Dictionary in placements:
		var piece: BuildPlacement = BuildPlacement.new()
		piece.asset_id = p.id
		piece.position = (p.position as Vector3) - origin
		piece.rotation = p.rotation
		piece.scale_mult = float(p.get("scale", 1.0))
		piece.extra = p.get("extra", {})
		def.pieces.append(piece)
	def.bounds = BuildingMeshMerger.bounds_of(def)
	var err: int = BuildingLibrary.save_building(def)
	if err == OK:
		BuildingRegistry.reload()
		_flash_message("Saved structure '%s' (%d pieces) → res://ff27/data/buildings/%s.tres" % [def.display_name, def.pieces.size(), String(id)])
	else:
		_flash_message("Structure save failed (err %d) — res:// is read-only in exported builds" % err)


## A filesystem-safe lowercase slug id from a display name ("Pirate Fortress" → &"pirate_fortress").
func _slugify(s: String) -> StringName:
	var out: String = ""
	for ch: String in s.strip_edges().to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif out.length() > 0 and not out.ends_with("_"):
			out += "_"
	return StringName(out.trim_suffix("_"))


## The next free auto structure id ("structure_1", "structure_2", …) — fallback when the name is blank.
func _next_structure_id() -> StringName:
	var taken: Dictionary = {}
	for e: Dictionary in BuildingLibrary.list_buildings():
		taken[String(e["id"])] = true
	var n: int = 1
	while taken.has("structure_%d" % n):
		n += 1
	return StringName("structure_%d" % n)


## The set of removed WorldBuilder-scenery ids as a PackedInt32Array, for the .tres path.
func _deleted_world_ids_array() -> PackedInt32Array:
	var ids := PackedInt32Array()
	for id: int in _deleted_world_ids:
		ids.append(id)
	return ids


## Editor path — builds a BuildLayout resource and saves it as a .tres that can be
## committed so the placements ship with the game.
func _save_layout_resource(placements: Array) -> bool:
	if not DirAccess.dir_exists_absolute(LAYOUT_RES_DIR):
		DirAccess.make_dir_recursive_absolute(LAYOUT_RES_DIR)

	var layout: BuildLayout = BuildLayout.new()
	for p: Dictionary in placements:
		var entry: BuildPlacement = BuildPlacement.new()
		entry.asset_id = p.id
		entry.position = p.position
		entry.rotation = p.rotation
		entry.scale_mult = float(p.get("scale", 1.0))
		entry.extra = p.get("extra", {})
		layout.placements.append(entry)

	# Capture any terrain the sculpt tool has deformed so it ships with the layout.
	if _terrain and _terrain.has_sculpt_edits():
		layout.terrain_offsets = _terrain.get_height_offsets()
		layout.terrain_resolution = _terrain.get_sculpt_resolution()

	# Capture any ground the paint tool has recoloured so it ships with the layout.
	if _terrain and _terrain.has_paint_edits():
		layout.terrain_paint_colors = _terrain.get_vertex_colors()
		layout.terrain_paint_resolution = _terrain.get_sculpt_resolution()

	# Capture any vegetation mask the Vegetation painter has edited so it ships with the layout.
	if _terrain and _terrain.has_vegetation_edits():
		layout.vegetation_mask = _terrain.get_vegetation_mask()
		layout.vegetation_resolution = _terrain.get_sculpt_resolution()

	# Capture any path mask the Path painter has edited so it ships with the layout.
	if _terrain and _terrain.has_path_edits():
		layout.path_mask = _terrain.get_path_mask()
		layout.path_resolution = _terrain.get_sculpt_resolution()

	# Capture any painted territory borders (Zone painter) so they ship with the layout.
	if _terrain and _terrain.has_territory_edits():
		layout.territory_mask = _terrain.get_territory_mask()
		layout.territory_resolution = _terrain.get_sculpt_resolution()

	# Capture any zone-profile edits (Zone tab) so they ship with the layout.
	layout.zone_profiles = ZoneProfiles.get_runtime_if_edited()

	# Capture Delete-tool removals of WorldBuilder scenery so they ship with the layout.
	layout.deleted_world_ids = _deleted_world_ids_array()

	var err: int = ResourceSaver.save(layout, _layout_res_path())
	if err != OK:
		push_warning("BuildModeController: could not save layout resource (%s)" % error_string(err))
		return false
	return true


## Runtime path — writes the player's layout to user:// as JSON.
func _save_layout_json(placements: Array) -> bool:
	var arr: Array = []
	for p: Dictionary in placements:
		var pos: Vector3 = p.position
		var rot: Vector3 = p.rotation
		arr.append({
			"id": String(p.id),
			"position": {"x": pos.x, "y": pos.y, "z": pos.z},
			"rotation": {"x": rot.x, "y": rot.y, "z": rot.z},
			"scale": float(p.get("scale", 1.0)),
			"extra": p.get("extra", {}),
		})

	var data: Dictionary = {"placements": arr}

	# Persist sculpted terrain as a flat array of per-vertex height offsets.
	if _terrain and _terrain.has_sculpt_edits():
		var offsets: PackedFloat32Array = _terrain.get_height_offsets()
		var off_arr: Array = []
		for v: float in offsets:
			off_arr.append(v)
		data["terrain"] = {
			"resolution": _terrain.get_sculpt_resolution(),
			"offsets": off_arr,
		}

	# Persist painted terrain as a flat r,g,b triple per vertex (alpha is always 1).
	if _terrain and _terrain.has_paint_edits():
		var colors: PackedColorArray = _terrain.get_vertex_colors()
		var col_arr: Array = []
		for c: Color in colors:
			col_arr.append(c.r)
			col_arr.append(c.g)
			col_arr.append(c.b)
		data["terrain_paint"] = {
			"resolution": _terrain.get_sculpt_resolution(),
			"colors": col_arr,
		}

	# Persist the vegetation mask as a flat array of per-vertex coverage values.
	if _terrain and _terrain.has_vegetation_edits():
		var mask: PackedFloat32Array = _terrain.get_vegetation_mask()
		var mask_arr: Array = []
		for v: float in mask:
			mask_arr.append(v)
		data["vegetation"] = {
			"resolution": _terrain.get_sculpt_resolution(),
			"mask": mask_arr,
		}

	# Persist the path mask as a flat array of per-vertex coverage values.
	if _terrain and _terrain.has_path_edits():
		var path_mask_data: PackedFloat32Array = _terrain.get_path_mask()
		var path_mask_arr: Array = []
		for v: float in path_mask_data:
			path_mask_arr.append(v)
		data["path"] = {
			"resolution": _terrain.get_sculpt_resolution(),
			"mask": path_mask_arr,
		}

	# Persist the painted territory borders as a flat array of per-vertex territory ids.
	if _terrain and _terrain.has_territory_edits():
		var territory_mask_data: PackedInt32Array = _terrain.get_territory_mask()
		var territory_arr: Array = []
		for v: int in territory_mask_data:
			territory_arr.append(v)
		data["territory"] = {
			"resolution": _terrain.get_sculpt_resolution(),
			"mask": territory_arr,
		}

	# Persist any zone-profile edits (Zone tab) as a JSON-safe block.
	var edited_profiles: Dictionary = ZoneProfiles.get_runtime_if_edited()
	if not edited_profiles.is_empty():
		data["zone_profiles"] = ZoneProfiles.serialize_json(edited_profiles)

	# Persist Delete-tool removals of WorldBuilder scenery (build-order ids).
	if not _deleted_world_ids.is_empty():
		var del_arr: Array = []
		for id: int in _deleted_world_ids:
			del_arr.append(id)
		data["deleted_world_objects"] = del_arr

	var json_path: String = _layout_json_path()
	var file: FileAccess = FileAccess.open(json_path, FileAccess.WRITE)
	if file == null:
		push_warning("BuildModeController: could not write layout to " + json_path)
		return false
	file.store_string(JSON.stringify(data, "  "))
	file.close()
	return true


## Recreates saved objects at startup. From the editor the committed .tres is the
## authoritative source; at runtime the player's user:// layout (if any) overrides
## the authored .tres baseline. A procedural map with no saved layout yet falls back
## to its generated baseline (ProceduralMapRegistry) — saved layouts are complete
## snapshots, so the first "Save to Core" fully supersedes regeneration.
func _restore_layout() -> void:
	var restored: bool = false
	if _is_editor():
		restored = _restore_from_resource()
	elif FileAccess.file_exists(_layout_json_path()):
		restored = _restore_from_json()
	else:
		restored = _restore_from_resource()
	if not restored and ProceduralMapRegistry.is_procedural_id(_current_map_id()):
		var generated: BuildLayout = ProceduralMapRegistry.layout_for(_current_map_id())
		if generated:
			_apply_layout(generated, true)
	# Layouts saved before pin offsets existed stored portals at their old (floating) seat.
	# Saved transforms are otherwise authoritative, but pinned assets re-anchor so the sink
	# applies retroactively — done after the whole restore so the terrain edits (which the
	# JSON path applies after placements) are already in.
	_reanchor_pinned_placements()
	# If the world has already finished building (e.g. a late restore), re-scatter its vegetation
	# and path NPCs from the just-restored masks (regenerate_vegetation rebuilds both scatter
	# layers). Before the initial build this is a no-op — that build reads the restored masks
	# directly.
	_regenerate_vegetation()


## Re-seats every restored placement carrying a pin offset (portals) onto the terrain,
## applying the sink to layouts saved before pin offsets existed.
func _reanchor_pinned_placements() -> void:
	if _spawn_root == null:
		return
	for child: Node in _spawn_root.get_children():
		if child is Node3D and child.has_meta(SceneAssetRegistry.PIN_OFFSET_META):
			var node: Node3D = child as Node3D
			_anchor_to_ground(node, node.global_position)


## Spawns the placements stored in the committed BuildLayout .tres. False when no layout
## file exists (or it fails to load), so the caller can fall back to a generated baseline.
func _restore_from_resource() -> bool:
	var res_path: String = _layout_res_path()
	if not ResourceLoader.exists(res_path):
		return false
	var layout: BuildLayout = load(res_path) as BuildLayout
	if layout == null:
		push_warning("BuildModeController: could not load layout " + res_path)
		return false
	_apply_layout(layout)
	return true


## Applies a BuildLayout to the live world: terrain data first (height offsets, paint,
## vegetation / path masks), then placements — so when `anchor_placements` is set (generated
## layouts, whose positions carry no authored height) every object seats onto the already-
## deformed terrain. Saved layouts store absolute transforms and restore with anchoring off.
func _apply_layout(layout: BuildLayout, anchor_placements: bool = false) -> void:
	if _terrain and layout.terrain_offsets.size() > 0:
		_terrain.apply_height_offsets(layout.terrain_offsets, layout.terrain_resolution)

	if _terrain and layout.terrain_paint_colors.size() > 0:
		_terrain.apply_vertex_colors(layout.terrain_paint_colors, layout.terrain_paint_resolution)

	if _terrain and layout.vegetation_mask.size() > 0:
		_terrain.apply_vegetation_mask(layout.vegetation_mask, layout.vegetation_resolution)

	if _terrain and layout.path_mask.size() > 0:
		_terrain.apply_path_mask(layout.path_mask, layout.path_resolution)

	if _terrain and layout.territory_mask.size() > 0:
		_terrain.apply_territory_mask(layout.territory_mask, layout.territory_resolution)

	if not layout.zone_profiles.is_empty():
		ZoneProfiles.set_runtime(layout.zone_profiles)

	for placement: BuildPlacement in layout.placements:
		if placement == null:
			continue
		_spawn_restored(placement.asset_id, placement.position, placement.rotation, placement.scale_mult, anchor_placements, placement.extra)

	# Queue persisted scenery removals; replayed by _on_world_built once WorldBuilder runs.
	for id: int in layout.deleted_world_ids:
		_deleted_world_ids[id] = true


## Spawns the placements stored in the player's user:// JSON layout. False when the file
## is missing or unreadable, so the caller can fall back to a generated baseline.
func _restore_from_json() -> bool:
	var json_path: String = _layout_json_path()
	var file: FileAccess = FileAccess.open(json_path, FileAccess.READ)
	if file == null:
		return false
	var text: String = file.get_as_text()
	file.close()

	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		push_warning("BuildModeController: could not parse layout " + json_path)
		return false
	var data: Variant = json.data
	if not (data is Dictionary) or not ("placements" in data):
		return false

	for entry: Variant in data.placements:
		if not (entry is Dictionary):
			continue
		var pos: Dictionary = entry.get("position", {})
		var rot: Dictionary = entry.get("rotation", {})
		var extra_v: Variant = entry.get("extra", {})
		_spawn_restored(
			StringName(entry.get("id", "")),
			Vector3(pos.get("x", 0.0), pos.get("y", 0.0), pos.get("z", 0.0)),
			Vector3(rot.get("x", 0.0), rot.get("y", 0.0), rot.get("z", 0.0)),
			float(entry.get("scale", 1.0)),
			false,
			extra_v if extra_v is Dictionary else {},
		)

	if _terrain and ("terrain" in data) and (data.terrain is Dictionary):
		var tdata: Dictionary = data.terrain
		var raw: Array = tdata.get("offsets", [])
		var offsets := PackedFloat32Array()
		offsets.resize(raw.size())
		for i: int in range(raw.size()):
			offsets[i] = float(raw[i])
		_terrain.apply_height_offsets(offsets, int(tdata.get("resolution", 0)))

	if _terrain and ("terrain_paint" in data) and (data.terrain_paint is Dictionary):
		var pdata: Dictionary = data.terrain_paint
		var raw_cols: Array = pdata.get("colors", [])
		var colors := PackedColorArray()
		colors.resize(raw_cols.size() / 3)
		for i: int in range(colors.size()):
			colors[i] = Color(float(raw_cols[i * 3]), float(raw_cols[i * 3 + 1]), float(raw_cols[i * 3 + 2]))
		_terrain.apply_vertex_colors(colors, int(pdata.get("resolution", 0)))

	if _terrain and ("vegetation" in data) and (data.vegetation is Dictionary):
		var vdata: Dictionary = data.vegetation
		var raw_mask: Array = vdata.get("mask", [])
		var mask := PackedFloat32Array()
		mask.resize(raw_mask.size())
		for i: int in range(raw_mask.size()):
			mask[i] = float(raw_mask[i])
		_terrain.apply_vegetation_mask(mask, int(vdata.get("resolution", 0)))

	if _terrain and ("path" in data) and (data.path is Dictionary):
		var pdata2: Dictionary = data.path
		var raw_path_mask: Array = pdata2.get("mask", [])
		var path_mask := PackedFloat32Array()
		path_mask.resize(raw_path_mask.size())
		for i: int in range(raw_path_mask.size()):
			path_mask[i] = float(raw_path_mask[i])
		_terrain.apply_path_mask(path_mask, int(pdata2.get("resolution", 0)))

	if _terrain and ("territory" in data) and (data.territory is Dictionary):
		var tdata2: Dictionary = data.territory
		var raw_territory: Array = tdata2.get("mask", [])
		var territory_mask := PackedInt32Array()
		territory_mask.resize(raw_territory.size())
		for i: int in range(raw_territory.size()):
			territory_mask[i] = int(raw_territory[i])
		_terrain.apply_territory_mask(territory_mask, int(tdata2.get("resolution", 0)))

	if ("zone_profiles" in data) and (data.zone_profiles is Dictionary):
		ZoneProfiles.set_runtime(ZoneProfiles.deserialize_json(data.zone_profiles))

	# Queue persisted scenery removals; replayed by _on_world_built once WorldBuilder runs.
	if ("deleted_world_objects" in data) and (data.deleted_world_objects is Array):
		for id_v: Variant in data.deleted_world_objects:
			_deleted_world_ids[int(id_v)] = true
	return true


## Shared restore step: instantiate `asset_id` and drop it at the saved transform,
## mirroring runtime placement (props stripped to decor, NPCs and functional placements
## kept + reconfigured, id re-stamped for future saves). `anchor` seats the object on the
## terrain surface instead of trusting the stored Y — used for generated placements, whose
## positions carry no authored height.
func _spawn_restored(asset_id: StringName, position: Vector3, rotation: Vector3, scale_mult: float = 1.0, anchor: bool = false, extra: Dictionary = {}) -> void:
	var index: int = _asset_index_by_id(asset_id)
	if index < 0:
		push_warning("BuildModeController: unknown saved asset id '%s'" % String(asset_id))
		return
	var inst: Node3D = _instantiate_asset(index, scale_mult)
	if inst == null:
		return
	# NPCs, creatures and functional placements keep + configure their scripts; everything else is decor.
	if _is_npc(index):
		_configure_npc(inst, ASSETS[index])
	elif _is_creature(index):
		pass  # keep the Creature / Horse script; the dressed GLB animates + wanders on _ready
	elif _is_functional(index):
		_configure_functional(inst, extra)
		inst.set_meta(EXTRA_META, extra)
	else:
		inst.set_script(null)
	inst.set_meta(ASSET_ID_META, ASSETS[index].id)
	inst.set_meta(SCALE_META, scale_mult)
	_stamp_harvest_kind(inst, index)
	_stamp_pin_offset(inst, index)
	_spawn_root.add_child(inst)
	inst.rotation = rotation
	if anchor:
		_anchor_to_ground(inst, position)
	else:
		inst.global_position = position


func _asset_index_by_id(id: Variant) -> int:
	var wanted: String = String(id)
	for i: int in range(ASSETS.size()):
		if String(ASSETS[i].id) == wanted:
			return i
	return -1


# ── Geometry helpers ──────────────────────────────────────────────────────────

## Merged AABB of every MeshInstance3D under `root`, expressed in `root`'s local
## space (excluding `root`'s own transform, so the asset's scale is applied by
## the caller). Empty when the asset has no meshes.
func _local_visual_aabb(root: Node3D) -> AABB:
	var bounds: AABB
	var have_bounds: bool = false
	for node: Node in _iter_descendants(root):
		if node is MeshInstance3D:
			var mesh_inst: MeshInstance3D = node as MeshInstance3D
			if mesh_inst.mesh == null:
				continue
			var mesh_aabb: AABB = _relative_transform(root, mesh_inst) * mesh_inst.get_aabb()
			if have_bounds:
				bounds = bounds.merge(mesh_aabb)
			else:
				bounds = mesh_aabb
				have_bounds = true
	return bounds


## Transform mapping `descendant`'s local space into `root`'s local space.
func _relative_transform(root: Node3D, descendant: Node3D) -> Transform3D:
	var xform: Transform3D = Transform3D.IDENTITY
	var current: Node3D = descendant
	while current != null and current != root:
		xform = current.transform * xform
		current = current.get_parent() as Node3D
	return xform


## Depth-first list of `root` and all of its descendants.
func _iter_descendants(root: Node) -> Array[Node]:
	var nodes: Array[Node] = [root]
	for child: Node in root.get_children():
		nodes.append_array(_iter_descendants(child))
	return nodes
