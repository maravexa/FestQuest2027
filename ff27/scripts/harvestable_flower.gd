class_name HarvestableFlower
extends Interactable

## A wild flower that can be picked. Press E to harvest the blossom into the
## inventory; the blossom mesh vanishes (leaving the bare stem) and regrows after
## a cooldown. Mirrors HarvestableBush — the visible geometry (stem + leaves +
## blossom) lives in the scene and this script only toggles the Blossom node and
## runs the regrow timer.

## Item granted on harvest. Must exist in ItemDatabase.
@export var flower_item_id: String = "imperial_poppy"
## Legacy yield bounds — the yield is now the plant's growth-unit count (see
## _harvest_units), which the prompt previews exactly. Kept only so existing scenes
## that override them still load cleanly.
@export var harvest_min: int = 1
@export var harvest_max: int = 2
## Seconds before the blossom grows back after a harvest.
@export var respawn_seconds: float = 60.0

## When true this plant is pure scenery: no [E] pick, no weapon-cut, no floating prompt — it never
## yields its flower_item_id. Set on decorative ground cover (e.g. the Crimson Cove Tutorial's ferns +
## grass) so a field of them isn't a wheat/marshroot resource node. Must be set BEFORE the node enters
## the tree (before _ready).
@export var decorative: bool = false

## The damageable physics layer (matches OverworldMelee / WorldHarvest) — joining it lets a weapon swing
## or spell CUT the plant down, not just an [E] pick.
const DAMAGEABLE_LAYER: int = 3

var _has_blossom: bool = true

@onready var blossom_node: Node3D = $Blossom
@onready var message_label: Label3D = $MessageLabel


func _ready() -> void:
	super._ready()
	message_label.visible = false
	# Ground cover is always walk-through: drop the world/player-collision layer (layer 1) that the scene's
	# StaticBody3D root ships with, so the player never bumps into grass/flowers. Harvest still works via the
	# InteractionArea ([E]) and, below, the damageable layer (weapon-cut). Done for decorative plants too.
	set_collision_layer_value(1, false)
	# Decorative ground cover: skip the prompt AND the damageable layer so it can't be picked ([E]) or cut
	# (weapon/spell). interaction_enabled = false gates both seams (_unhandled_input + apply_damage).
	if decorative:
		interaction_enabled = false
		return
	refresh_harvest_prompt()
	# Make the plant destructible by a weapon: join the damageable layer so the melee sphere-cast / spell
	# projectile can hit it. Ensure there's a collider for the scan to catch (a small base sphere if the
	# scene shipped none — grass/ferns are walk-through, so the cost of a tiny collider is harmless).
	set_collision_layer_value(DAMAGEABLE_LAYER, true)
	if _find_collision_shape(self) == null:
		var cs: CollisionShape3D = CollisionShape3D.new()
		var sphere: SphereShape3D = SphereShape3D.new()
		sphere.radius = 0.55
		cs.shape = sphere
		cs.position.y = 0.45
		add_child(cs)


## First CollisionShape3D directly under `node` (the plant's own body collider), or null.
func _find_collision_shape(node: Node) -> CollisionShape3D:
	for c: Node in node.get_children():
		if c is CollisionShape3D:
			return c as CollisionShape3D
	return null


## Weapon/spell damage seam — a swing CUTS the plant down (grants its yield, like the [E] pick, then it
## regrows). One hit suffices; the per-swing dedup keeps a single swing from re-cutting it.
func apply_damage(_amount: int, _source: Node = null) -> void:
	if _has_blossom and interaction_enabled:
		_harvest()


## Track proximity even while the blossom is regrowing (interaction disabled), so
## the prompt reappears the instant it's ready without the player stepping out and
## back in. The base class only flags proximity when interaction is enabled.
func _on_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		is_player_nearby = true
		if interaction_enabled:
			refresh_harvest_prompt()
			prompt_label.visible = true


func _on_interact() -> void:
	if not _has_blossom:
		return
	_harvest()


func _harvest() -> void:
	_has_blossom = false
	interaction_enabled = false
	blossom_node.visible = false
	prompt_label.visible = false

	# The yield IS the plant's growth-unit count — exactly what the prompt previewed.
	var amount: int = _harvest_units()
	InventoryManager.add_item(flower_item_id, amount)
	_flash_message("+%d %s" % [amount, _item_name()])

	interaction_started.emit(self)
	_complete_interaction()
	_start_regrow_timer()


func _start_regrow_timer() -> void:
	get_tree().create_timer(respawn_seconds).timeout.connect(_regrow)


func _regrow() -> void:
	_has_blossom = true
	interaction_enabled = true
	blossom_node.visible = true
	refresh_harvest_prompt()
	if is_player_nearby:
		prompt_label.visible = true


## Rebuilds the prompt so it previews the exact yield ("[E] Pick Flower (+2)") — a promise,
## not an estimate, since the yield is the unit count. Public so VegetationGrowth can
## refresh the readout when a growth pass resizes this plant.
func refresh_harvest_prompt() -> void:
	prompt_text = "[E] Pick %s (+%d)" % [_item_name(), _harvest_units()]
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
	var item: Dictionary = ItemDatabase.get_item(flower_item_id)
	return item.get("name", "Flower")


func _flash_message(text: String) -> void:
	message_label.text = text
	message_label.visible = true
	message_label.modulate.a = 1.0
	var tween: Tween = create_tween()
	tween.tween_interval(1.5)
	tween.tween_property(message_label, "modulate:a", 0.0, 0.8)
	tween.tween_callback(func() -> void: message_label.visible = false)
