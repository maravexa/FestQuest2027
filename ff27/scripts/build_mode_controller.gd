## BuildModeController — a lightweight in-world editor for the FF27 overworld.
##
## Toggled with the B key. While active the mouse is freed so the player can:
##   • Right-click  → open/close the asset palette (a grid of square previews)
##   • Left-click   → spawn the selected asset on the terrain under the cursor
## A translucent "ghost" of the selected asset follows the cursor so the exact
## placement is always visible before committing.
##
## The palette thumbnails are rendered live from each prop scene through a small
## SubViewport, so no pre-baked preview images are required.
class_name BuildModeController
extends Node

## Catalogue of placeable assets. `scale` matches how WorldBuilder sizes the same
## prop so hand-placed objects read at the same scale as the procedurally scattered
## ones.
const ASSETS: Array[Dictionary] = [
	{"id": &"barrel", "name": "Barrel", "scene": "res://ff27/scenes/props/barrel.tscn", "scale": 1.5},
	{"id": &"tree_oak", "name": "Oak Tree", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0},
	{"id": &"tree_pine", "name": "Pine Tree", "scene": "res://ff27/scenes/props/tree_pine.tscn", "scale": 1.0},
	{"id": &"tree_willow", "name": "Willow Tree", "scene": "res://ff27/scenes/props/tree_willow.tscn", "scale": 1.0},
	{"id": &"rock", "name": "Rock", "scene": "res://ff27/scenes/props/rock.tscn", "scale": 1.0},
	{"id": &"bench", "name": "Bench", "scene": "res://ff27/scenes/props/bench.tscn", "scale": 1.0},
	{"id": &"market_stall", "name": "Market Stall", "scene": "res://ff27/scenes/props/market_stall.tscn", "scale": 1.0},
	{"id": &"lantern_post", "name": "Lantern Post", "scene": "res://ff27/scenes/props/lantern_post.tscn", "scale": 1.0},
	{"id": &"sign_post", "name": "Sign Post", "scene": "res://ff27/scenes/props/sign_post.tscn", "scale": 1.0},
	{"id": &"chest", "name": "Treasure Chest", "scene": "res://ff27/scenes/terminals/normal_chest.tscn", "scale": 1.5},
	# A tool rather than a prop: instead of spawning a scene, it deforms the terrain
	# under the cursor. Shows a plain sphere icon in the palette.
	{"id": &"terrain_sculpt", "name": "Terrain Sculpt", "tool": &"sculpt", "scale": 1.0},
	# A tool rather than a prop: instead of spawning a scene, it removes the placed
	# object under the cursor. Shows a red X icon in the palette.
	{"id": &"delete", "name": "Delete", "tool": &"delete", "scale": 1.0},

	# NPCs — placed like props but, unlike props, they KEEP their NPCInteractable
	# script so the spawned character is a real, talk-to-able villager (with cycling
	# barks and guild-tinted looks). They live under the palette's "NPCs" tab via the
	# `category` field; everything without a category defaults to the "Objects" tab.
	# All share the one npc.tscn body and differ only by guild colour and barks.
	{"id": &"npc_imperial", "name": "Legionnaire", "scene": "res://ff27/scenes/npc/npc.tscn", "scale": 1.0, "category": &"npc", "guild": ZoneData.Guild.IMPERIAL_LEGION, "barks": ["The Legion keeps order here.", "Move along, citizen.", "Register with the Capitol if you haven't."]},
	{"id": &"npc_mage", "name": "Mage", "scene": "res://ff27/scenes/npc/npc.tscn", "scale": 1.0, "category": &"npc", "guild": ZoneData.Guild.MAGES_GUILD, "barks": ["Knowledge grows when shared.", "The crystals resonate with something ancient.", "Mind the cold — it sharpens the mind."]},
	{"id": &"npc_trash", "name": "Trashfighter", "scene": "res://ff27/scenes/npc/npc.tscn", "scale": 1.0, "category": &"npc", "guild": ZoneData.Guild.TRASHFIGHTERS, "barks": ["One person's trash is another's treasure.", "Bring me scrap and I'll make something of it.", "Zero waste, maximum chaos."]},
	{"id": &"npc_gourmet", "name": "Gourmet Cook", "scene": "res://ff27/scenes/npc/npc.tscn", "scale": 1.0, "category": &"npc", "guild": ZoneData.Guild.GOURMET_GUILD, "barks": ["Hungry? Everyone looks hungry to me.", "Cooking is alchemy.", "The secret ingredient is always love."]},
	{"id": &"npc_bard", "name": "Bard", "scene": "res://ff27/scenes/npc/npc.tscn", "scale": 1.0, "category": &"npc", "guild": ZoneData.Guild.BARDS_COLLEGE, "barks": ["Every guild has a story.", "I'm composing a ballad — care to hear it?", "The show opens at dusk."]},
	{"id": &"npc_shadow", "name": "Shadow Agent", "scene": "res://ff27/scenes/npc/npc.tscn", "scale": 1.0, "category": &"npc", "guild": ZoneData.Guild.SHADOW_LEGION, "barks": ["The Shadow Legion sees everything.", "You didn't see me.", "..."]},
]

## Terrain sculpt brush. Radius is in world units (terrain vertices sit 25u apart);
## the scroll wheel scales it. Strength is height change per second while held.
const SCULPT_TOOL_ID: StringName = &"sculpt"
## Delete tool: highlights the placed object under the cursor in translucent red and
## removes it on left-click. Carries no scene — it acts on existing placements.
const DELETE_TOOL_ID: StringName = &"delete"
## Catalogue entries carrying this category sit under the palette's "NPCs" tab and,
## once placed, keep their NPCInteractable script so they are real, talkable NPCs.
## Anything without a category defaults to the "Objects" tab and is stripped to decor.
const NPC_CATEGORY: StringName = &"npc"
const BRUSH_RADIUS_DEFAULT: float = 80.0
const BRUSH_RADIUS_MIN: float = 25.0
const BRUSH_RADIUS_MAX: float = 320.0
const BRUSH_RADIUS_STEP: float = 20.0     # world units per scroll tick
const BRUSH_STRENGTH: float = 45.0        # world units of height change per second held

## Terrain (and previously-placed props) live on physics layer 1 — the placement
## ray only cares about that layer.
const TERRAIN_MASK: int = 1
const THUMB_SIZE: int = 112
const PALETTE_COLUMNS: int = 5

## Where hand-placed layouts are persisted. This lives in user:// so it survives
## game restarts (res:// is read-only in an exported build). Restored on startup.
const LAYOUT_PATH: String = "user://build_mode_layout.json"
## The authored, committable layout. When running from the Godot editor "Save to
## Core" writes this .tres so placements become shipped content; at runtime it is
## the baseline that loads on startup (overridden by the player's user:// layout).
const LAYOUT_RES_DIR: String = "res://ff27/data/"
const LAYOUT_RES_PATH: String = "res://ff27/data/build_layout.tres"
## Meta key stamped on every placed object so the layout can be serialised and so
## the ghost (which carries no such stamp) is never mistaken for a placement.
const ASSET_ID_META: StringName = &"build_asset_id"

## Whether build mode is currently engaged. Read by OverworldController so the
## I-key (CyberGIRL) shortcut stands down while building.
var active: bool = false

var _selected_index: int = -1
var _ghost: Node3D = null

var _player: CharacterBody3D = null
var _camera: Camera3D = null
var _spawn_root: Node3D = null
var _terrain: TerrainGenerator = null
var _brush_radius: float = BRUSH_RADIUS_DEFAULT

var _ui_layer: CanvasLayer = null
var _status_label: Label = null
var _palette_layer: CanvasLayer = null
var _palette_panel: Control = null
var _save_button: Button = null

var _thumb_root: Node = null
var _thumb_textures: Array[Texture2D] = []

var _ghost_material: StandardMaterial3D = null

## Delete-tool hover state. `_delete_hover` is the placement currently under the
## cursor (a direct child of `_spawn_root`); while highlighted its meshes wear
## `_delete_material` and their originals are stashed in `_delete_saved_materials`
## so they can be restored when the cursor moves off (or the tool is deselected).
var _delete_material: StandardMaterial3D = null
var _delete_hover: Node3D = null
var _delete_saved_materials: Dictionary = {}


func _ready() -> void:
	_build_ghost_material()
	_build_delete_material()
	# Defer setup one frame so the player/terrain are present in the tree.
	call_deferred("_setup")


func _setup() -> void:
	_player = get_tree().get_first_node_in_group("player") as CharacterBody3D
	if _player:
		_camera = _player.get_node_or_null("CameraGimbal/CameraArm/Camera3D") as Camera3D

	# The terrain sculpt tool deforms this sibling node. Resolved here so _restore_layout
	# (below) can replay saved terrain edits onto it.
	_terrain = get_parent().get_node_or_null("TerrainGenerator") as TerrainGenerator

	# A dedicated container keeps hand-placed objects (and the ghost) tidy and
	# easy to clear or, later, serialise.
	_spawn_root = Node3D.new()
	_spawn_root.name = "BuildModeObjects"
	get_parent().add_child(_spawn_root)

	_build_thumbnails()
	_build_ui()
	_restore_layout()


# ── Input ─────────────────────────────────────────────────────────────────────

func _unhandled_input(event: InputEvent) -> void:
	# Paused means CyberGIRL (or another layer) is on top — stay out of the way.
	if get_tree().paused:
		return

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_B:
		_toggle_build_mode()
		get_viewport().set_input_as_handled()
		return

	if not active:
		return

	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_RIGHT:
				_toggle_palette()
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_LEFT:
				# Clicks on the palette are consumed by the palette controls before
				# reaching here; any left-click we see is an action on the world.
				if not _palette_layer.visible:
					# Sculpting is driven continuously from _process while the button
					# is held; delete removes the hovered object; props place on press.
					if _is_delete(_selected_index):
						_try_delete()
					elif not _is_sculpt(_selected_index):
						_try_place()
					get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_UP:
				# Scroll grows/shrinks the sculpt brush; otherwise left for the camera.
				if _is_sculpt(_selected_index) and not _palette_layer.visible:
					_adjust_brush_radius(BRUSH_RADIUS_STEP)
					get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_DOWN:
				if _is_sculpt(_selected_index) and not _palette_layer.visible:
					_adjust_brush_radius(-BRUSH_RADIUS_STEP)
					get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not active or get_tree().paused:
		return
	# The delete tool highlights the placement under the cursor instead of a ghost prop.
	if _is_delete(_selected_index):
		_update_delete_hover()
		return
	_update_ghost()
	# Hold left mouse with the sculpt tool selected to deform the terrain continuously.
	if _is_sculpt(_selected_index) and not _palette_layer.visible \
			and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_sculpt_at_cursor(delta)


## True when the asset at `index` is the terrain-sculpt tool — it has no scene and
## deforms the world under the cursor instead of spawning a prop.
func _is_sculpt(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("tool", &"") == SCULPT_TOOL_ID


## True when the asset at `index` is the delete tool — it has no scene and removes
## the placed object under the cursor instead of spawning a prop.
func _is_delete(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("tool", &"") == DELETE_TOOL_ID


## True when the asset at `index` is an NPC — placed like a prop but keeps its
## NPCInteractable script (configured for its guild) so it spawns a working villager.
func _is_npc(index: int) -> bool:
	return index >= 0 and ASSETS[index].get("category", &"") == NPC_CATEGORY


## Applies one frame of terrain deformation under the cursor. Hold Shift to carve the
## ground down instead of building it up (Valheim-style pickaxe vs. raise).
func _sculpt_at_cursor(delta: float) -> void:
	if _terrain == null:
		return
	var hit: Dictionary = _raycast_terrain()
	if hit.is_empty():
		return
	var direction: float = -1.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0
	_terrain.sculpt(hit.position, _brush_radius, direction * BRUSH_STRENGTH * delta)


func _adjust_brush_radius(amount: float) -> void:
	_brush_radius = clampf(_brush_radius + amount, BRUSH_RADIUS_MIN, BRUSH_RADIUS_MAX)
	_scale_brush_ghost()
	_update_status()


# ── Delete tool ─────────────────────────────────────────────────────────────────

## Per-frame hover update for the delete tool: highlight the placement under the
## cursor in translucent red, or clear the highlight when nothing (or the palette)
## is in the way.
func _update_delete_hover() -> void:
	if _palette_layer.visible:
		_set_delete_hover(null)
		return
	_set_delete_hover(_delete_target_under_cursor())


## Removes the placed object under the cursor (if any). The highlight bookkeeping is
## dropped first so we never touch the freed node's materials.
func _try_delete() -> void:
	var target: Node3D = _delete_target_under_cursor()
	if target == null:
		return
	if target == _delete_hover:
		_delete_hover = null
		_delete_saved_materials.clear()
	target.queue_free()


## Casts through the cursor and walks up from whatever the ray hits to the placement
## that owns it — a direct child of `_spawn_root` stamped with ASSET_ID_META. Returns
## null over bare terrain or empty space.
func _delete_target_under_cursor() -> Node3D:
	var hit: Dictionary = _raycast_terrain()
	if hit.is_empty():
		return null
	return _placement_ancestor(hit.get("collider") as Node)


## Climbs the tree from `node` to the placement root (a child of `_spawn_root` bearing
## ASSET_ID_META). Returns null if the hit object isn't a build-mode placement.
func _placement_ancestor(node: Node) -> Node3D:
	var current: Node = node
	while current != null:
		if current.get_parent() == _spawn_root and current is Node3D \
				and current.has_meta(ASSET_ID_META):
			return current as Node3D
		current = current.get_parent()
	return null


## Switches the highlighted placement, restoring the old one's materials and tinting
## the new one red. No-op when the target hasn't changed.
func _set_delete_hover(target: Node3D) -> void:
	if target == _delete_hover:
		return
	_clear_delete_hover()
	_delete_hover = target
	if _delete_hover:
		_apply_delete_highlight(_delete_hover)


## Stashes each mesh's current material_override and replaces it with the translucent
## red delete material so the whole object reads as "about to be removed".
func _apply_delete_highlight(root: Node3D) -> void:
	_delete_saved_materials.clear()
	for node: Node in _iter_descendants(root):
		if node is MeshInstance3D:
			var mesh_inst: MeshInstance3D = node as MeshInstance3D
			_delete_saved_materials[mesh_inst] = mesh_inst.material_override
			mesh_inst.material_override = _delete_material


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


# ── Mode toggle ───────────────────────────────────────────────────────────────

func _toggle_build_mode() -> void:
	active = not active
	if active:
		_enter_build_mode()
	else:
		_exit_build_mode()


func _enter_build_mode() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _player and _player.has_method("set_build_mode_active"):
		_player.set_build_mode_active(true)
	_ui_layer.visible = true
	_rebuild_ghost()
	_update_status()


func _exit_build_mode() -> void:
	_palette_layer.visible = false
	_ui_layer.visible = false
	_clear_ghost()
	_clear_delete_hover()
	if _player and _player.has_method("set_build_mode_active"):
		_player.set_build_mode_active(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _toggle_palette() -> void:
	_palette_layer.visible = not _palette_layer.visible
	if _palette_layer.visible and _ghost:
		_ghost.visible = false
	_update_status()


# ── Ghost preview ─────────────────────────────────────────────────────────────

func _rebuild_ghost() -> void:
	_clear_ghost()
	# Leaving (or re-entering) the delete tool drops any lingering red highlight.
	_clear_delete_hover()
	if _selected_index < 0:
		return
	# The delete tool has no ghost — it highlights the live object under the cursor.
	if _is_delete(_selected_index):
		return
	# The sculpt tool previews a brush footprint instead of a prop.
	if _is_sculpt(_selected_index):
		_ghost = _make_brush_ghost()
		_ghost.visible = false
		_spawn_root.add_child(_ghost)
		return
	var inst: Node3D = _instantiate_asset(_selected_index)
	if inst == null:
		return
	_make_ghostly(inst)
	_ghost = inst
	_ghost.visible = false
	_spawn_root.add_child(_ghost)


## Builds the translucent dome that previews the sculpt brush. Scaled to the current
## brush radius (and re-scaled by _adjust_brush_radius when the scroll wheel resizes it).
func _make_brush_ghost() -> Node3D:
	var inst := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	inst.mesh = sphere
	inst.material_override = _ghost_material
	_scale_brush_ghost_node(inst)
	return inst


func _scale_brush_ghost() -> void:
	if _ghost and _is_sculpt(_selected_index):
		_scale_brush_ghost_node(_ghost)


func _scale_brush_ghost_node(node: Node3D) -> void:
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
	if _is_sculpt(_selected_index):
		# Centre the brush dome on the surface point so it straddles the ground.
		_ghost.global_position = hit.position
	else:
		_anchor_to_ground(_ghost, hit.position)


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
	var inst: Node3D = _instantiate_asset(_selected_index)
	if inst == null:
		return
	if _is_npc(_selected_index):
		# NPCs keep their NPCInteractable script and are configured for their guild
		# (set before add_child so _ready paints the right colours) — a real villager.
		_configure_npc(inst, ASSETS[_selected_index])
	else:
		# Placed assets are decoration: drop any gameplay script (e.g. the chest's
		# terminal/save logic) so build mode never spawns half-configured terminals.
		# Solid collision is kept so the player can't walk through them.
		inst.set_script(null)
	# Stamp the asset id so this placement can be serialised by "Save to Core"
	# and distinguished from the unstamped ghost preview.
	inst.set_meta(ASSET_ID_META, ASSETS[_selected_index].id)
	_spawn_root.add_child(inst)
	_anchor_to_ground(inst, hit.position)


func _instantiate_asset(index: int) -> Node3D:
	var entry: Dictionary = ASSETS[index]
	var scene: PackedScene = load(entry.scene) as PackedScene
	if scene == null:
		push_warning("BuildModeController: could not load " + String(entry.scene))
		return null
	var inst: Node3D = scene.instantiate() as Node3D
	if inst == null:
		return null
	inst.scale = Vector3.ONE * float(entry.scale)
	return inst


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


## Casts from the camera through the cursor onto the terrain.
func _raycast_terrain() -> Dictionary:
	if _camera == null:
		return {}
	var mouse_pos: Vector2 = get_viewport().get_mouse_position()
	var from: Vector3 = _camera.project_ray_origin(mouse_pos)
	var to: Vector3 = from + _camera.project_ray_normal(mouse_pos) * 2000.0
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = TERRAIN_MASK
	if _player:
		var exclude: Array[RID] = [_player.get_rid()]
		query.exclude = exclude
	return _camera.get_world_3d().direct_space_state.intersect_ray(query)


## Drops `node` so the bottom of its visual bounds rests on `ground_pos`.
## Mirrors WorldBuilder's anchoring so hand-placed props sit on the ground the
## same way the scattered ones do — but reuses the ray hit we already have.
func _anchor_to_ground(node: Node3D, ground_pos: Vector3) -> void:
	var bottom_edge: float = _local_visual_aabb(node).position.y * node.scale.y
	node.global_position = Vector3(ground_pos.x, ground_pos.y - bottom_edge, ground_pos.z)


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
		icon.mesh = sphere
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.45, 0.78, 1.0)
		icon.material_override = mat
		return icon

	# The delete tool shows a red X built from two crossed bars.
	if entry.get("tool", &"") == DELETE_TOOL_ID:
		return _make_x_icon()

	var inst: Node3D = (load(entry.scene) as PackedScene).instantiate() as Node3D
	# Strip scripts before entering the tree so a scripted asset (the chest, or an
	# NPC) doesn't run its _ready and register itself off-screen in this viewport.
	inst.set_script(null)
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

	var title := Label.new()
	title.text = "Build Menu — choose an asset"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	# Two tabs: "Objects" (props + tools) and "NPCs". Each cell still binds its global
	# ASSETS index, so selection, placement and serialisation are unaffected by the
	# grouping — only which tab a cell is filed under depends on its category.
	var tabs := TabContainer.new()
	tabs.add_theme_font_size_override("font_size", 16)
	var objects_grid := _make_palette_grid()
	objects_grid.name = "Objects"
	var npc_grid := _make_palette_grid()
	npc_grid.name = "NPCs"
	tabs.add_child(objects_grid)
	tabs.add_child(npc_grid)
	vbox.add_child(tabs)

	for i in range(ASSETS.size()):
		if _is_npc(i):
			npc_grid.add_child(_build_palette_cell(i))
		else:
			objects_grid.add_child(_build_palette_cell(i))


## One palette page: a grid of asset cells laid out in PALETTE_COLUMNS columns.
func _make_palette_grid() -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = PALETTE_COLUMNS
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	return grid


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
	_selected_index = index
	_palette_layer.visible = false
	_rebuild_ghost()
	_update_status()


func _update_status() -> void:
	if _status_label == null:
		return
	if _selected_index < 0:
		_status_label.text = "BUILD MODE  •  Right-click: open palette  •  B: exit"
	elif _is_sculpt(_selected_index):
		_status_label.text = "TERRAIN SCULPT  •  Hold Left: raise  •  Shift+Left: lower  •  Scroll: brush size (%d)  •  Right-click: palette  •  B: exit" % int(_brush_radius)
	elif _is_delete(_selected_index):
		_status_label.text = "DELETE  •  Hover an object (red)  •  Left-click: remove  •  Right-click: palette  •  B: exit"
	else:
		var name_text: String = ASSETS[_selected_index].name
		_status_label.text = "BUILD MODE  •  %s  •  Left-click: place  •  Right-click: palette  •  B: exit" % name_text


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
		})
	return out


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
		layout.placements.append(entry)

	# Capture any terrain the sculpt tool has deformed so it ships with the layout.
	if _terrain and _terrain.has_sculpt_edits():
		layout.terrain_offsets = _terrain.get_height_offsets()
		layout.terrain_resolution = _terrain.get_sculpt_resolution()

	var err: int = ResourceSaver.save(layout, LAYOUT_RES_PATH)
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

	var file: FileAccess = FileAccess.open(LAYOUT_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("BuildModeController: could not write layout to " + LAYOUT_PATH)
		return false
	file.store_string(JSON.stringify(data, "  "))
	file.close()
	return true


## Recreates saved objects at startup. From the editor the committed .tres is the
## authoritative source; at runtime the player's user:// layout (if any) overrides
## the authored .tres baseline.
func _restore_layout() -> void:
	if _is_editor():
		_restore_from_resource()
		return
	if FileAccess.file_exists(LAYOUT_PATH):
		_restore_from_json()
	else:
		_restore_from_resource()


## Spawns the placements stored in the committed BuildLayout .tres.
func _restore_from_resource() -> void:
	if not ResourceLoader.exists(LAYOUT_RES_PATH):
		return
	var layout: BuildLayout = load(LAYOUT_RES_PATH) as BuildLayout
	if layout == null:
		push_warning("BuildModeController: could not load layout " + LAYOUT_RES_PATH)
		return
	for placement: BuildPlacement in layout.placements:
		if placement == null:
			continue
		_spawn_restored(placement.asset_id, placement.position, placement.rotation)

	if _terrain and layout.terrain_offsets.size() > 0:
		_terrain.apply_height_offsets(layout.terrain_offsets, layout.terrain_resolution)


## Spawns the placements stored in the player's user:// JSON layout.
func _restore_from_json() -> void:
	var file: FileAccess = FileAccess.open(LAYOUT_PATH, FileAccess.READ)
	if file == null:
		return
	var text: String = file.get_as_text()
	file.close()

	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		push_warning("BuildModeController: could not parse layout " + LAYOUT_PATH)
		return
	var data: Variant = json.data
	if not (data is Dictionary) or not ("placements" in data):
		return

	for entry: Variant in data.placements:
		if not (entry is Dictionary):
			continue
		var pos: Dictionary = entry.get("position", {})
		var rot: Dictionary = entry.get("rotation", {})
		_spawn_restored(
			StringName(entry.get("id", "")),
			Vector3(pos.get("x", 0.0), pos.get("y", 0.0), pos.get("z", 0.0)),
			Vector3(rot.get("x", 0.0), rot.get("y", 0.0), rot.get("z", 0.0)),
		)

	if _terrain and ("terrain" in data) and (data.terrain is Dictionary):
		var tdata: Dictionary = data.terrain
		var raw: Array = tdata.get("offsets", [])
		var offsets := PackedFloat32Array()
		offsets.resize(raw.size())
		for i: int in range(raw.size()):
			offsets[i] = float(raw[i])
		_terrain.apply_height_offsets(offsets, int(tdata.get("resolution", 0)))


## Shared restore step: instantiate `asset_id` and drop it at the saved transform,
## mirroring runtime placement (props stripped to decor, NPCs kept + reconfigured,
## id re-stamped for future saves).
func _spawn_restored(asset_id: StringName, position: Vector3, rotation: Vector3) -> void:
	var index: int = _asset_index_by_id(asset_id)
	if index < 0:
		push_warning("BuildModeController: unknown saved asset id '%s'" % String(asset_id))
		return
	var inst: Node3D = _instantiate_asset(index)
	if inst == null:
		return
	# NPCs keep + configure their script (a working villager); everything else is decor.
	if _is_npc(index):
		_configure_npc(inst, ASSETS[index])
	else:
		inst.set_script(null)
	inst.set_meta(ASSET_ID_META, ASSETS[index].id)
	_spawn_root.add_child(inst)
	inst.global_position = position
	inst.rotation = rotation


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
