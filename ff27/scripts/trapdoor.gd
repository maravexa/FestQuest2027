## Trapdoor — a hatch set into the ground that drops the player into a procedural dungeon on [E].
##
## A key-driven cousin of Portal: instead of a walk-through trigger it shows the standard interact prompt
## and, on press, runs a veiled MapRouter.transition_to into `target_dungeon_id` (so the descent reads as
## LOADING). The dungeon's return portal sends the player back out — for an island dungeon id carrying a
## template token, back to the SAME island map at its FromDungeon<index> marker (see DungeonMap).
##
## Builds its own visual + Interactable child nodes in code (in _enter_tree, before @onready resolves), so
## it can be `Trapdoor.new()`'d and placed without a dedicated .tscn.
class_name Trapdoor
extends Interactable

## The dungeon map id to descend into (e.g. ProceduralMapRegistry.make_island_dungeon_id(seed, i, &"tutorial")).
@export var target_dungeon_id: StringName = &""

var _descending: bool = false


func _enter_tree() -> void:
	if has_node("InteractionArea"):
		return   # already built (e.g. re-entering the tree)
	# Stand-on collider so the closed hatch is solid underfoot (inherits the StaticBody's world layer).
	var body_col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(2.4, 0.3, 2.4)
	body_col.shape = box
	body_col.position.y = 0.15
	add_child(body_col)
	# Visual hatch — a dark wooden slab flush with the ground, with a faint frame.
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(2.4, 0.3, 2.4)
	mesh.mesh = bm
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(0.26, 0.17, 0.08)
	mesh.material_override = mat
	mesh.position.y = 0.15
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)
	# Interaction trigger (Area3D mask 1 catches the player, like Portal).
	var area: Area3D = Area3D.new()
	area.name = "InteractionArea"
	var acol: CollisionShape3D = CollisionShape3D.new()
	var asphere: SphereShape3D = SphereShape3D.new()
	asphere.radius = 3.0
	acol.shape = asphere
	acol.position.y = 1.0
	area.add_child(acol)
	add_child(area)
	# Floating prompt label.
	var label: Label3D = Label3D.new()
	label.name = "PromptLabel"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position.y = 1.9
	label.outline_modulate = Color(0, 0, 0, 0.9)
	label.outline_size = 12
	add_child(label)


func _ready() -> void:
	super._ready()
	display_name = "Trapdoor"
	prompt_text = "[E] Open Trapdoor"


func _on_interact() -> void:
	if _descending or target_dungeon_id == &"":
		return
	_descending = true
	super._on_interact()
	var routers: Array[Node] = get_tree().get_nodes_in_group("map_router")
	if not routers.is_empty():
		routers[0].call_deferred("transition_to", target_dungeon_id, &"DefaultSpawn", true)
	_complete_interaction()
