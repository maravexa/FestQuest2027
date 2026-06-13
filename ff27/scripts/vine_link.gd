class_name VineLink
extends Interactable

## One creeping vine STRAND draped through the foliage (VineSystem / ChunkManager decide where
## vines grow and how hosts chain together; VineBuilder shapes the path; this is the strand
## itself). A strand is a chain of short, drooping SEGMENTS rendered as ONE MultiMesh of stalk
## cylinders — "many creeping segments" for a single draw call — and only a FRACTION of those
## segments bear a grape cluster (a second MultiMesh). The strand's growth level (1–10) makes
## the bearing clusters lusher and IS the [E] harvest yield; the fruit regrows after a cooldown,
## like a berry bush.
##
## Geometry is built in LOCAL space with the root parked at the path centroid, so the instance
## coordinates stay small even on the far reaches of the infinite map. Callers set the strand
## AFTER add_child (the MultiMesh nodes are @onready), then set_level() to fill in the grapes.

## Growth level runs 1..MAX, mirroring the vegetation growth units.
const LEVEL_MAX: int = 10
## Stalk and grape sizes (radius baked into the shared meshes; small decorations per the
## scene-efficiency tessellation budget — cylinder 6 radial, sphere 8/4).
const STALK_RADIUS: float = 0.055
const GRAPE_RADIUS: float = 0.12
## Grapes per bearing segment, ramping with the growth level between these bounds.
const GRAPES_PER_BEARER_MIN: int = 2
const GRAPES_PER_BEARER_MAX: int = 5
## The harvest sphere is at least this, growing to cover a longer strand but clamped so it
## never balloons.
const REACH_MIN: float = 6.0
const REACH_MAX: float = 12.0

## Seconds before the fruit grows back after a harvest.
@export var respawn_seconds: float = 90.0

## The strand's growth level (1–10): the grape lushness, the harvest yield, both.
var level: int = 1

## The grape item this strand bears — set by the builder from the biome owning the strand's
## midpoint (BiomeData.grape_item). Wild grapes when nobody says otherwise.
var grape_item: StringName = BiomeData.DEFAULT_GRAPE

var _has_fruit: bool = true
## The strand's segments in LOCAL space: each {a: Vector3, b: Vector3, bears: bool}.
var _segments: Array[Dictionary] = []
var _bearer_count: int = 0

# Cached low-poly meshes shared by every strand (a selector, never a per-instance allocation —
# same pattern as HarvestMeshLibrary). Radii baked in so instances only orient and stretch.
static var _stalk_mesh: CylinderMesh = null
static var _grape_mesh: SphereMesh = null

@onready var stalk: MultiMeshInstance3D = $Stalk
@onready var grapes: MultiMeshInstance3D = $Grapes
@onready var collision_shape: CollisionShape3D = $InteractionArea/CollisionShape3D
@onready var message_label: Label3D = $MessageLabel


func _ready() -> void:
	super._ready()
	refresh_harvest_prompt()
	message_label.visible = false
	_apply_fruit_visibility()


## Track proximity even while the fruit is regrowing (interaction disabled), so the prompt
## reappears the instant it's ready — same pattern as HarvestableBush.
func _on_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		is_player_nearby = true
		if interaction_enabled:
			refresh_harvest_prompt()
			prompt_label.visible = true


## Lays the strand out along `world_path` (≥ 3 points → ≥ 2 segments, from VineBuilder.build_path)
## with `bearing` (from VineBuilder.bearing_flags) marking which segments carry grapes. The root
## moves to the path centroid and all geometry is built relative to it; the harvest sphere is
## sized to cover the strand. set_level() then fills in the grape clusters. Re-callable when the
## hosts rescale (the strand re-stretches onto the new anchor points).
func set_strand(world_path: PackedVector3Array, bearing: PackedInt32Array) -> void:
	_segments.clear()
	_bearer_count = 0
	if world_path.size() < 2:
		return
	# Centroid → root origin; every segment is stored relative to it (small local coordinates).
	var centroid: Vector3 = Vector3.ZERO
	for p: Vector3 in world_path:
		centroid += p
	centroid /= float(world_path.size())
	global_position = centroid
	var reach: float = REACH_MIN
	var top: float = 0.6
	for i: int in range(world_path.size() - 1):
		var a: Vector3 = world_path[i] - centroid
		var b: Vector3 = world_path[i + 1] - centroid
		var bears: bool = i < bearing.size() and bearing[i] == 1
		if bears:
			_bearer_count += 1
		_segments.push_back({"a": a, "b": b, "bears": bears})
		reach = maxf(reach, maxf(a.length(), b.length()))
		top = maxf(top, maxf(a.y, b.y))
	_build_stalk()
	_rebuild_grapes()
	# A fresh, per-instance sphere covers the whole strand (never mutate the scene's shared one).
	var shape: SphereShape3D = SphereShape3D.new()
	shape.radius = clampf(reach + 1.5, REACH_MIN, REACH_MAX)
	collision_shape.shape = shape
	# Prompt + flash sit just above the highest part of the strand.
	prompt_label.position = Vector3(0.0, top + 0.4, 0.0)
	message_label.position = Vector3(0.0, top + 0.8, 0.0)


## Sets the strand's level: lusher grape clusters on the bearing segments, bigger harvest.
func set_level(new_level: int) -> void:
	level = clampi(new_level, 1, LEVEL_MAX)
	_rebuild_grapes()
	refresh_harvest_prompt()


## Builds the stalk MultiMesh — one oriented, stretched cylinder per segment (the whole creeping
## strand for one draw call).
func _build_stalk() -> void:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _stalk()
	mm.instance_count = _segments.size()
	for i: int in range(_segments.size()):
		mm.set_instance_transform(i, _segment_xform(_segments[i].a as Vector3, _segments[i].b as Vector3))
	stalk.multimesh = mm


## Builds the grape MultiMesh — a small hanging cluster under each BEARING segment, the cluster
## size ramping with the growth level. One draw call for every grape on the strand. Hidden while
## the fruit is harvested (regrowing) or when no segment bears grapes.
func _rebuild_grapes() -> void:
	if _bearer_count <= 0 or not _has_fruit:
		grapes.visible = false
		return
	var per: int = clampi(GRAPES_PER_BEARER_MIN + int(round(float(level) * 0.3)), GRAPES_PER_BEARER_MIN, GRAPES_PER_BEARER_MAX)
	var xforms: Array[Transform3D] = []
	for seg: Dictionary in _segments:
		if not bool(seg.bears):
			continue
		var base: Vector3 = ((seg.a as Vector3) + (seg.b as Vector3)) * 0.5 + Vector3.DOWN * (GRAPE_RADIUS * 1.2)
		for g: int in range(per):
			# A little hanging bunch: two abreast, descending rows, a touch of depth.
			var off: Vector3 = Vector3(
				(float(g % 2) - 0.5) * GRAPE_RADIUS * 1.4,
				-float(g / 2) * GRAPE_RADIUS * 1.5,
				(float(g % 3) - 1.0) * GRAPE_RADIUS * 0.6)
			xforms.push_back(Transform3D(Basis(), base + off))
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _grape()
	mm.instance_count = xforms.size()
	for i: int in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	grapes.multimesh = mm
	grapes.visible = true


## The transform placing a unit-radius, unit-height Y-axis cylinder so it spans local `a`→`b`:
## the basis maps local Y onto the segment direction and stretches it to the segment length.
static func _segment_xform(a: Vector3, b: Vector3) -> Transform3D:
	var dir: Vector3 = b - a
	var length: float = dir.length()
	var mid: Vector3 = (a + b) * 0.5
	if length < 0.001:
		return Transform3D(Basis().scaled(Vector3(1.0, 0.001, 1.0)), mid)
	var y_axis: Vector3 = dir / length
	var up: Vector3 = Vector3.UP if absf(y_axis.y) < 0.99 else Vector3.RIGHT
	var x_axis: Vector3 = up.cross(y_axis).normalized()
	var z_axis: Vector3 = x_axis.cross(y_axis).normalized()
	return Transform3D(Basis(x_axis, y_axis * length, z_axis), mid)


func _on_interact() -> void:
	if not _has_fruit:
		return
	_has_fruit = false
	interaction_enabled = false
	_apply_fruit_visibility()
	prompt_label.visible = false

	# The yield IS the strand's level — exactly what the prompt previewed.
	InventoryManager.add_item(String(grape_item), level)
	_flash_message("+%d %s" % [level, _item_name()])

	interaction_started.emit(self)
	_complete_interaction()
	get_tree().create_timer(respawn_seconds).timeout.connect(_regrow)


func _regrow() -> void:
	_has_fruit = true
	interaction_enabled = true
	_rebuild_grapes()
	refresh_harvest_prompt()
	if is_player_nearby:
		prompt_label.visible = true


## Shows the grape clusters only when the strand is fruiting and actually bears grapes.
func _apply_fruit_visibility() -> void:
	if grapes == null:
		return
	grapes.visible = _has_fruit and _bearer_count > 0 and grapes.multimesh != null


## Rebuilds the prompt so it previews the exact yield ("[E] Pick Wild Grapes (+3)").
func refresh_harvest_prompt() -> void:
	prompt_text = "[E] Pick %s (+%d)" % [_item_name(), level]
	if prompt_label:
		prompt_label.text = prompt_text


func _item_name() -> String:
	var item: Dictionary = ItemDatabase.get_item(String(grape_item))
	return item.get("name", "Grapes")


func _flash_message(text: String) -> void:
	message_label.text = text
	message_label.visible = true
	message_label.modulate.a = 1.0
	var tween: Tween = create_tween()
	tween.tween_interval(1.5)
	tween.tween_property(message_label, "modulate:a", 0.0, 0.8)
	tween.tween_callback(func() -> void: message_label.visible = false)


## The shared low-poly stalk cylinder (radius baked in; instances stretch it along Y).
static func _stalk() -> CylinderMesh:
	if _stalk_mesh == null:
		_stalk_mesh = CylinderMesh.new()
		_stalk_mesh.radial_segments = 6
		_stalk_mesh.rings = 0
		_stalk_mesh.top_radius = STALK_RADIUS
		_stalk_mesh.bottom_radius = STALK_RADIUS
		_stalk_mesh.height = 1.0
	return _stalk_mesh


## The shared low-poly grape sphere.
static func _grape() -> SphereMesh:
	if _grape_mesh == null:
		_grape_mesh = SphereMesh.new()
		_grape_mesh.radial_segments = 8
		_grape_mesh.rings = 4
		_grape_mesh.radius = GRAPE_RADIUS
		_grape_mesh.height = GRAPE_RADIUS * 2.0
	return _grape_mesh
