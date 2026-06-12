class_name VineLink
extends Interactable

## One wild vine strung between two host plants (VineSystem decides where vines grow;
## this script is the link itself). The scene holds a unit-length stalk and ten fruit
## spheres; VineSystem stretches the stalk between the hosts' anchor points and the
## link's level (1–10) decides how many fruit show — and how many grapes an [E]
## harvest grants. Fruit regrows after a cooldown, like a berry bush.

## Seconds before the fruit grows back after a harvest.
@export var respawn_seconds: float = 90.0

## The link's growth level (1–10): the fruit count, the harvest yield, both.
var level: int = 1

## The grape item this vine bears — set by VineSystem from the biome owning the link's
## midpoint at creation (BiomeData.grape_item). Wild grapes when nobody says otherwise.
var grape_item: StringName = BiomeData.DEFAULT_GRAPE

var _has_fruit: bool = true

@onready var stalk: MeshInstance3D = $Stalk
@onready var fruit_root: Node3D = $Fruit
@onready var message_label: Label3D = $MessageLabel


func _ready() -> void:
	super._ready()
	refresh_harvest_prompt()
	message_label.visible = false
	_apply_fruit_visibility()


## Track proximity even while the fruit is regrowing (interaction disabled), so the
## prompt reappears the instant it's ready — same pattern as HarvestableBush.
func _on_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		is_player_nearby = true
		if interaction_enabled:
			refresh_harvest_prompt()
			prompt_label.visible = true


## Sets the link's level: more fruit on the stalk, bigger harvest.
func set_level(new_level: int) -> void:
	level = clampi(new_level, 1, 10)
	_apply_fruit_visibility()
	refresh_harvest_prompt()


## Stretches the link between two world-space anchor points. The root sits at the
## midpoint facing `to`; the unit stalk scales to the span along its local length; the
## fruit spread evenly along it with a slight hang. VineSystem re-calls this when a host
## rescales (growth) so the vine stays attached.
func set_endpoints(from: Vector3, to: Vector3) -> void:
	var span: Vector3 = to - from
	var length: float = span.length()
	if length < 0.01:
		return
	var up: Vector3 = Vector3.UP
	if absf(span.normalized().dot(up)) > 0.99:
		up = Vector3.RIGHT
	look_at_from_position((from + to) * 0.5, to, up)
	# The stalk is an unrotated unit cylinder (axis Y); rotate its axis onto the link
	# direction (the root's local Z) and stretch it to the span.
	stalk.basis = Basis.from_euler(Vector3(PI / 2.0, 0.0, 0.0)) * Basis.from_scale(Vector3(1.0, length, 1.0))
	var fruits: Array[Node] = fruit_root.get_children()
	for i in range(fruits.size()):
		var t: float = (float(i) + 1.0) / (float(fruits.size()) + 1.0)
		(fruits[i] as Node3D).position = Vector3(0.0, -0.18, (t - 0.5) * length)


func _on_interact() -> void:
	if not _has_fruit:
		return
	_has_fruit = false
	interaction_enabled = false
	_apply_fruit_visibility()
	prompt_label.visible = false

	# The yield IS the link's level — exactly what the prompt previewed.
	InventoryManager.add_item(String(grape_item), level)
	_flash_message("+%d %s" % [level, _item_name()])

	interaction_started.emit(self)
	_complete_interaction()
	get_tree().create_timer(respawn_seconds).timeout.connect(_regrow)


func _regrow() -> void:
	_has_fruit = true
	interaction_enabled = true
	_apply_fruit_visibility()
	refresh_harvest_prompt()
	if is_player_nearby:
		prompt_label.visible = true


## Shows the first `level` fruit spheres (none while harvested).
func _apply_fruit_visibility() -> void:
	if fruit_root == null:
		return
	var fruits: Array[Node] = fruit_root.get_children()
	for i in range(fruits.size()):
		(fruits[i] as Node3D).visible = _has_fruit and i < level


## Rebuilds the prompt so it previews the exact yield ("[E] Pick Vine Fruit (+3)").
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
