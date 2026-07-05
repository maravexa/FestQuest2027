class_name HarvestableBush
extends Interactable

## A thorn bush that grows berries. Press E to harvest the berries into the
## inventory; the berry meshes vanish and regrow after a cooldown. The visible
## geometry (thorn base + berry spheres) lives in the scene — this script only
## toggles the Berries node and runs the regrow timer.

## Item granted on harvest. Must exist in ItemDatabase.
@export var berry_item_id: String = "red_berries"
## Legacy yield bounds — the yield is now the plant's growth-unit count (see
## _harvest_units), which the prompt previews exactly. Kept only so existing scenes
## that override them still load cleanly.
@export var harvest_min: int = 1
@export var harvest_max: int = 3
## Seconds before the berries grow back after a harvest.
@export var respawn_seconds: float = 60.0

## Per-coconut chance to drop on a single palm shake / attack hit. A palm needs a few shakes (or hits) to
## shed all its coconuts, matching the "shake it a few times" feel.
const COCONUT_DROP_CHANCE: float = 0.33
## Weighted distribution of how many coconuts a palm carries (index = count 0..3): mostly a full three,
## sometimes two, occasionally one, rarely none. Seeded per-palm so it's stable across reloads.
const COCONUT_COUNT_WEIGHTS: Array[float] = [0.10, 0.15, 0.30, 0.45]

var _has_berries: bool = true
## The single live fade tween for the floating "+N" message, reused per harvest so rapid
## gathering never accumulates one tween per gather.
var _msg_tween: Tween = null
## For a palm: the coconut mesh nodes this particular tree actually carries (0..3 of the Berries children,
## seeded per-palm). The rest are hidden permanently. `_palm_coconuts` is the fixed set this tree ever
## grows; `_active_coconuts` is the subset still hanging (shaking/attacking sheds these one at a time at
## 33% each; they regrow together after the cooldown).
var _palm_coconuts: Array[Node3D] = []
var _active_coconuts: Array[Node3D] = []

@onready var berries_node: Node3D = $Berries
@onready var message_label: Label3D = $MessageLabel


func _ready() -> void:
	super._ready()
	if has_meta(PalmMeshBuilder.PALM_MESH_META):
		_init_palm_coconuts()
	refresh_harvest_prompt()
	message_label.visible = false


## Picks this palm's coconut count (0..3, seeded per-position so it's stable) and hides the surplus Berries
## children permanently, leaving `_active_coconuts` as the ones that shed + regrow. A palm that rolls zero
## coconuts has its shake interaction disabled (nothing to shake) but stays choppable.
func _init_palm_coconuts() -> void:
	var children: Array[Node] = berries_node.get_children()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = absi(int(round(global_position.x * 41.0 + global_position.z * 13.0))) + 1
	var count: int = _weighted_coconut_count(rng.randf())
	count = mini(count, children.size())
	_palm_coconuts.clear()
	for i: int in range(children.size()):
		var nut: Node3D = children[i] as Node3D
		if nut == null:
			continue
		if i < count:
			nut.visible = true
			_palm_coconuts.append(nut)
		else:
			nut.visible = false
	_active_coconuts = _palm_coconuts.duplicate()
	if _active_coconuts.is_empty():
		_has_berries = false
		interaction_enabled = false


## Maps a 0..1 roll to a coconut count via COCONUT_COUNT_WEIGHTS.
func _weighted_coconut_count(roll: float) -> int:
	var acc: float = 0.0
	for c: int in range(COCONUT_COUNT_WEIGHTS.size()):
		acc += COCONUT_COUNT_WEIGHTS[c]
		if roll <= acc:
			return c
	return COCONUT_COUNT_WEIGHTS.size() - 1


## Track proximity even while the berries are regrowing (interaction disabled), so
## the prompt reappears the instant they're ready without the player stepping out
## and back in. The base class only flags proximity when interaction is enabled.
func _on_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		is_player_nearby = true
		if interaction_enabled:
			refresh_harvest_prompt()
			prompt_label.visible = true


func _on_interact() -> void:
	if not _has_berries:
		return
	# A palm drops its coconuts by SHAKING (they fall from the canopy) rather than vanishing off a tall
	# tree; ordinary bushes harvest in place.
	if has_meta(PalmMeshBuilder.PALM_MESH_META):
		_shake()
	else:
		_harvest()


func _harvest() -> void:
	_has_berries = false
	interaction_enabled = false
	berries_node.visible = false
	prompt_label.visible = false

	# The yield IS the plant's growth-unit count — exactly what the prompt previewed.
	var amount: int = _harvest_units()
	InventoryManager.add_item(berry_item_id, amount)
	_flash_message("+%d %s" % [amount, _item_name()])

	interaction_started.emit(self)
	_complete_interaction()
	_start_regrow_timer()


## Shakes a palm: each still-hanging coconut has a COCONUT_DROP_CHANCE to fall this shake (so it takes a few
## shakes to clear a full canopy). Dropped coconuts fall as RigidBody fallers that bonk the player or land as
## pickups. When the last coconut is shed the canopy regrows after the cooldown.
func _shake() -> void:
	if _active_coconuts.is_empty():
		return
	var dropped: int = _drop_coconuts(Vector3.ZERO)
	if dropped > 0:
		_flash_message("Shaken! (%d)" % dropped)
	else:
		_flash_message("Shaken…")
	interaction_started.emit(self)
	_complete_interaction()
	if _active_coconuts.is_empty():
		_has_berries = false
		interaction_enabled = false
		prompt_label.visible = false
		_start_regrow_timer()


## Public: a palm ATTACKED (chopped) sheds coconuts exactly like a shake — each hanging coconut has a
## COCONUT_DROP_CHANCE to fall this hit, biased to scatter toward `toward` (the attacker) so a dropped
## coconut is likely to bonk them. Called by WorldHarvest.chop on every hit to a standing palm. Starts the
## regrow timer once the canopy is emptied. No-op for a palm with no coconuts.
func attack_shake(toward: Vector3) -> void:
	if _active_coconuts.is_empty():
		return
	var bias: Vector3 = toward - global_position
	bias.y = 0.0
	_drop_coconuts(bias)
	if _active_coconuts.is_empty():
		_has_berries = false
		interaction_enabled = false
		prompt_label.visible = false
		_start_regrow_timer()


## Rolls each active coconut at COCONUT_DROP_CHANCE; every one that passes spawns a RigidBody faller at its
## canopy position (scattered toward `impulse_bias`) and is removed from the active set. Returns how many
## fell.
func _drop_coconuts(impulse_bias: Vector3) -> int:
	var world: Node = get_parent()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.randomize()
	var remaining: Array[Node3D] = []
	var dropped: int = 0
	for nut: Node3D in _active_coconuts:
		if nut == null or not is_instance_valid(nut):
			continue
		if rng.randf() <= COCONUT_DROP_CHANCE:
			if world != null:
				var faller: PalmFallingCoconut = PalmFallingCoconut.new()
				world.add_child(faller)
				faller.setup(nut.global_position, self, berry_item_id, impulse_bias)
			nut.visible = false
			dropped += 1
		else:
			remaining.append(nut)
	_active_coconuts = remaining
	return dropped


## Called by WorldHarvest when this palm topples: its canopy coconuts were shed to the ground as
## pickups, so clear the shake state and disable the [E] interaction for the felled log's lifetime.
func notify_felled() -> void:
	_active_coconuts.clear()
	_has_berries = false
	interaction_enabled = false
	if prompt_label != null:
		prompt_label.visible = false


func _start_regrow_timer() -> void:
	get_tree().create_timer(respawn_seconds).timeout.connect(_regrow)


func _regrow() -> void:
	# A palm that never had coconuts stays inert, and a felled/downed palm never regrows its canopy
	# (a pre-fell shake could have armed this timer).
	if has_meta(PalmMeshBuilder.PALM_MESH_META) \
			and (_palm_coconuts.is_empty() or WorldHarvest.is_felled_or_felling(self)):
		return
	_has_berries = true
	interaction_enabled = true
	berries_node.visible = true
	# Restore the palm's canopy: re-show exactly the coconuts this tree grows (never the permanently-hidden
	# surplus), and rebuild the active set so it can be shaken again.
	if has_meta(PalmMeshBuilder.PALM_MESH_META):
		for nut: Node3D in _palm_coconuts:
			if nut != null and is_instance_valid(nut):
				nut.visible = true
		_active_coconuts = _palm_coconuts.duplicate()
	refresh_harvest_prompt()
	if is_player_nearby:
		prompt_label.visible = true


## Rebuilds the prompt so it previews the exact yield ("[E] Harvest Berries (+3)") — a
## promise, not an estimate, since the yield is the unit count. Public so VegetationGrowth
## can refresh the readout when a growth pass resizes this plant.
func refresh_harvest_prompt() -> void:
	if has_meta(PalmMeshBuilder.PALM_MESH_META):
		prompt_text = "[E] Shake Palm"
	else:
		prompt_text = "[E] Harvest %s (+%d)" % [_item_name(), _harvest_units()]
	if prompt_label:
		prompt_label.text = prompt_text


## Yield in whole units, read straight from the plant's size: 50% scale = 1 unit … 500% = 10.
func _harvest_units() -> int:
	return SceneAssetRegistry.growth_units_for(_growth_mult())


## This plant's size multiplier for yield scaling: growth meta (scattered spawns), else
## build-placement scale, else 1.0 (authored default size).
func _growth_mult() -> float:
	if has_meta(SceneAssetRegistry.GROWTH_MULT_META):
		return float(get_meta(SceneAssetRegistry.GROWTH_MULT_META))
	return float(get_meta(&"build_scale_mult", 1.0))


func _item_name() -> String:
	var item: Dictionary = ItemDatabase.get_item(berry_item_id)
	return item.get("name", "Berries")


func _flash_message(text: String) -> void:
	message_label.text = text
	message_label.visible = true
	message_label.modulate.a = 1.0
	if _msg_tween != null and _msg_tween.is_valid():
		_msg_tween.kill()
	_msg_tween = create_tween()
	_msg_tween.tween_interval(1.5)
	_msg_tween.tween_property(message_label, "modulate:a", 0.0, 0.8)
	_msg_tween.tween_callback(func() -> void: message_label.visible = false)
