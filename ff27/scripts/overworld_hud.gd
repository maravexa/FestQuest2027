## OverworldHUD — the reusable heads-up display for overworld-style scenes.
## Bundles the zone HUD, compass strip, loot toasts, and the persistent key-prompt
## labels into one component, so any overworld map can drop in a single node and get
## the full HUD. This is the persistent shell's UI: it is intended to survive map
## swaps unchanged while the map content underneath it is replaced.
##
## Self-wiring sub-HUDs (compass, loot) find their data via groups and autoloads and
## need no binding. The zone HUD is bound explicitly through bind_zone_manager() once
## the owning controller has the active ZoneManager.
class_name OverworldHUD
extends Node

@onready var zone_hud: ZoneHUD = $ZoneHUD
@onready var compass_bar: CanvasLayer = $CompassBar
@onready var loot_popup: LootPopup = $LootPopup
@onready var _interaction_prompt: Label = $PromptLayer/InteractionPrompt
@onready var _build_prompt: Label = $PromptLayer/BuildPrompt

# Player vitals readout (Skyrim-style health / stamina / magic bars + active food/herb effects),
# built in code in the top-left. Fed by the PlayerVitals autoload.
const HEALTH_COLOR: Color = Color(0.85, 0.15, 0.15)   # red
const STAMINA_COLOR: Color = Color(0.2, 0.75, 0.25)   # green
const MAGIC_COLOR: Color = Color(0.2, 0.45, 0.95)     # blue
const BAR_SIZE: Vector2 = Vector2(240, 16)

# Underwater screen tint — a full-screen translucent overlay whose alpha tracks how deep the
# player's head sits below the water surface (faint at the surface, stronger as you dive). The
# colour follows the biome's water tint so the swamp reads green and the open sea reads blue.
const UNDERWATER_FULL_DEPTH: float = 4.0       # head-depth (m) at which the tint hits max alpha
const UNDERWATER_MAX_ALPHA: float = 0.55       # strongest tint
const UNDERWATER_FADE_SPEED: float = 2.5       # alpha units/sec the overlay eases toward its target
const UNDERWATER_FALLBACK_COLOR: Color = Color(0.1, 0.3, 0.55)  # used if the biome has no water tint

var _health_bar: ProgressBar = null
var _health_label: Label = null
var _stamina_bar: ProgressBar = null
var _stamina_label: Label = null
var _magic_bar: ProgressBar = null
var _magic_label: Label = null
var _effects_label: Label = null

var _underwater_rect: ColorRect = null
var _underwater_alpha: float = 0.0
var _player_ref: CharacterBody3D = null


func _ready() -> void:
	_build_vitals_hud()
	_build_underwater_tint()
	PlayerVitals.health_changed.connect(_on_health_changed)
	PlayerVitals.stamina_changed.connect(_on_stamina_changed)
	PlayerVitals.magic_changed.connect(_on_magic_changed)
	PlayerVitals.effects_changed.connect(_on_effects_changed)
	_on_health_changed(PlayerVitals.current_health, PlayerVitals.max_health)
	_on_stamina_changed(PlayerVitals.current_stamina, PlayerVitals.max_stamina)
	_on_magic_changed(PlayerVitals.current_magic, PlayerVitals.max_magic)
	_on_effects_changed()


func _build_vitals_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "VitalsLayer"
	add_child(layer)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.position = Vector2(24, 20)
	box.custom_minimum_size = Vector2(BAR_SIZE.x, 0)
	layer.add_child(box)

	# Health (red), stamina (green), magic (blue) — each a small label over a colour-styled bar.
	_health_label = _add_vital_label(box, HEALTH_COLOR)
	_health_bar = _add_vital_bar(box, HEALTH_COLOR)
	_stamina_label = _add_vital_label(box, STAMINA_COLOR)
	_stamina_bar = _add_vital_bar(box, STAMINA_COLOR)
	_magic_label = _add_vital_label(box, MAGIC_COLOR)
	_magic_bar = _add_vital_bar(box, MAGIC_COLOR)

	_effects_label = Label.new()
	_effects_label.add_theme_font_size_override("font_size", 14)
	_effects_label.add_theme_color_override("font_color", Color(0.6, 0.85, 0.6))
	box.add_child(_effects_label)


## A small caption label tinted toward its bar's colour.
func _add_vital_label(box: VBoxContainer, color: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", color.lerp(Color.WHITE, 0.5))
	box.add_child(label)
	return label


## A ProgressBar styled with a coloured fill over a dark, semi-transparent track (so the three
## pools read at a glance like Skyrim's bars).
func _add_vital_bar(box: VBoxContainer, fill: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = BAR_SIZE

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.05, 0.07, 0.7)
	bg.set_corner_radius_all(3)
	bg.set_border_width_all(1)
	bg.border_color = Color(0, 0, 0, 0.6)
	bar.add_theme_stylebox_override("background", bg)

	var fg := StyleBoxFlat.new()
	fg.bg_color = fill
	fg.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("fill", fg)

	box.add_child(bar)
	return bar


func _on_health_changed(current_health: int, max_health: int) -> void:
	if _health_bar == null:
		return
	_health_bar.max_value = max_health
	_health_bar.value = current_health
	_health_label.text = "HP  %d / %d" % [current_health, max_health]


func _on_stamina_changed(current_stamina: int, max_stamina: int) -> void:
	if _stamina_bar == null:
		return
	_stamina_bar.max_value = max_stamina
	_stamina_bar.value = current_stamina
	_stamina_label.text = "STA  %d / %d" % [current_stamina, max_stamina]


func _on_magic_changed(current_magic: int, max_magic: int) -> void:
	if _magic_bar == null:
		return
	_magic_bar.max_value = max_magic
	_magic_bar.value = current_magic
	_magic_label.text = "MAG  %d / %d" % [current_magic, max_magic]


func _on_effects_changed() -> void:
	if _effects_label == null:
		return
	var labels: Array[String] = []
	for effect: Dictionary in PlayerVitals.get_active_effects():
		labels.append(String(effect.get("label", "")))
	_effects_label.text = "  ".join(labels)
	_effects_label.visible = not labels.is_empty()


## Wire the zone HUD to a ZoneManager. Called by the overworld controller once both
## the HUD and the zone manager are in the tree; re-callable after a map swap to
## re-point the zone HUD at the new map's zone manager.
func bind_zone_manager(zone_mgr: ZoneManager) -> void:
	zone_hud.connect_to_zone_manager(zone_mgr)


## Persistent bottom-center "Press I — CyberGIRL" style hint. Pass "" to hide.
func set_interaction_prompt(text: String) -> void:
	_interaction_prompt.text = text
	_interaction_prompt.visible = text != ""


## Persistent bottom-center "Press B — Build Mode" style hint. Pass "" to hide.
func set_build_prompt(text: String) -> void:
	_build_prompt.text = text
	_build_prompt.visible = text != ""


## Full-screen underwater tint overlay, built in code on its own CanvasLayer BELOW the vitals /
## prompt layers (so HUD text stays readable) and the pause menu, but over the 3D world.
func _build_underwater_tint() -> void:
	var layer := CanvasLayer.new()
	layer.name = "UnderwaterTint"
	layer.layer = 0
	add_child(layer)
	_underwater_rect = ColorRect.new()
	_underwater_rect.name = "Tint"
	_underwater_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_underwater_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_underwater_rect.color = Color(UNDERWATER_FALLBACK_COLOR.r, UNDERWATER_FALLBACK_COLOR.g, UNDERWATER_FALLBACK_COLOR.b, 0.0)
	_underwater_rect.visible = false
	layer.add_child(_underwater_rect)


func _process(delta: float) -> void:
	_update_underwater_tint(delta)


## Eases the underwater overlay toward the player's current dive depth each frame (player resolved
## through MapContext, so it survives map swaps). Tint colour follows the biome's water.
func _update_underwater_tint(delta: float) -> void:
	if _underwater_rect == null:
		return
	var target_alpha: float = 0.0
	var tint: Color = UNDERWATER_FALLBACK_COLOR
	var p: CharacterBody3D = _resolve_player()
	if p != null and p.has_method("underwater_depth"):
		var depth: float = p.underwater_depth()
		if depth > 0.0:
			target_alpha = clampf(depth / UNDERWATER_FULL_DEPTH, 0.0, 1.0) * UNDERWATER_MAX_ALPHA
			tint = _water_tint_at(p.global_position)
	_underwater_alpha = move_toward(_underwater_alpha, target_alpha, UNDERWATER_FADE_SPEED * delta)
	_underwater_rect.visible = _underwater_alpha > 0.001
	if _underwater_rect.visible:
		_underwater_rect.color = Color(tint.r, tint.g, tint.b, _underwater_alpha)


## The biome water colour (rgb) at a world position, or the fallback blue when it has none.
func _water_tint_at(pos: Vector3) -> Color:
	var biome: int = ZoneData.territory_at(pos)
	if biome >= 0 and BiomeData.has_water(biome):
		var c: Color = BiomeData.water_color(biome)
		return Color(c.r, c.g, c.b)
	return UNDERWATER_FALLBACK_COLOR


## Resolves (and caches) the active player via MapContext; re-resolves if it was freed.
func _resolve_player() -> CharacterBody3D:
	if _player_ref != null and is_instance_valid(_player_ref):
		return _player_ref
	if MapContext.instance != null:
		_player_ref = MapContext.instance.player
	return _player_ref
