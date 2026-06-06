class_name ZoneGate
extends StaticBody3D

@export var required_cell_visited: int = -1
@export var gate_territory: StringName = &""
@export var gate_style: StringName = &"stone"
@export var requires_hack: bool = false
@export var save_id: String = ""

## Set by WorldBuilder during gate creation for Access Point lookup.
var from_cell: int = -1
var to_cell: int = -1

var is_open: bool = false
var _zone_manager: Node

func _ready() -> void:
	add_to_group("saveable_gate")
	# Find zone manager in overworld
	_zone_manager = _find_zone_manager()
	if _zone_manager:
		_zone_manager.cell_changed.connect(_on_cell_changed)
	if requires_hack:
		add_to_group("hackable_gate")
	_apply_style()
	_check_unlock()


func get_save_id() -> String:
	return save_id


func force_closed() -> void:
	## Reset gate to closed/locked state.
	## Used by save/load to reset before applying saved state.
	is_open = false
	var col: CollisionShape3D = get_node_or_null("CollisionShape3D")
	if col:
		col.disabled = false
	var barrier: Node3D = get_node_or_null("GateMesh/Barrier")
	if barrier:
		barrier.position.y = 0.0
	var glow: MeshInstance3D = get_node_or_null("GateMesh/GlowEffect")
	if glow and glow.material_override:
		var mat: ShaderMaterial = glow.material_override.duplicate()
		mat.set_shader_parameter("emission_color", Color(0.8, 0.1, 0.1))
		glow.material_override = mat


func force_open() -> void:
	## Set gate to open state without animation.
	## Used by save/load to restore state.
	is_open = true
	var col: CollisionShape3D = get_node_or_null("CollisionShape3D")
	if col:
		col.disabled = true
	var barrier: Node3D = get_node_or_null("GateMesh/Barrier")
	if barrier:
		barrier.position.y -= 3.0
	var glow: MeshInstance3D = get_node_or_null("GateMesh/GlowEffect")
	if glow and glow.material_override:
		var mat: ShaderMaterial = glow.material_override.duplicate()
		mat.set_shader_parameter("emission_color", Color(0.1, 0.8, 0.2))
		glow.material_override = mat
	var label: Label3D = get_node_or_null("Label3D")
	if label:
		label.text = str(gate_territory)

func _find_zone_manager() -> Node:
	# Gates are map content; the zone manager lives in the persistent shell. Resolve it by
	# group rather than walking the tree, so the link survives the map being nested under a
	# swappable container.
	var zm: Node = get_tree().get_first_node_in_group("zone_manager")
	if not zm:
		push_warning("ZoneGate: could not find ZoneManager")
	return zm

func _on_cell_changed(_old_cell: int, _new_cell: int) -> void:
	_check_unlock()

func _check_unlock() -> void:
	if is_open:
		return
	if requires_hack:
		return  # Only opens when hacked by an AccessPoint
	if required_cell_visited == -1:
		_open_gate()
		return
	if not _zone_manager:
		return
	if required_cell_visited in _zone_manager.visited_cells:
		_open_gate()

func _open_gate() -> void:
	is_open = true
	# Disable collision
	var col: CollisionShape3D = get_node_or_null("CollisionShape3D")
	if col:
		col.set_deferred("disabled", true)
	# Animate barrier down
	var barrier: Node3D = get_node_or_null("GateMesh/Barrier")
	if barrier:
		var tween: Tween = create_tween()
		tween.tween_property(barrier, "position:y", barrier.position.y - 3.0, 1.0).set_ease(Tween.EASE_IN)
	# Change glow color to green
	var glow: MeshInstance3D = get_node_or_null("GateMesh/GlowEffect")
	if glow and glow.material_override:
		var mat: ShaderMaterial = glow.material_override.duplicate()
		mat.set_shader_parameter("emission_color", Color(0.1, 0.8, 0.2))
		glow.material_override = mat
	# Update label
	var label: Label3D = get_node_or_null("Label3D")
	if label:
		label.text = str(gate_territory)

func _apply_style() -> void:
	# Style is applied at scene creation time by world_builder
	pass
