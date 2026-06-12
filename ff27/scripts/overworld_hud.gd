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

# Player vitals readout (health bar + active food/herb effects), built in code in the
# top-left. Fed by the PlayerVitals autoload.
var _health_bar: ProgressBar = null
var _health_label: Label = null
var _effects_label: Label = null


func _ready() -> void:
	_build_vitals_hud()
	PlayerVitals.health_changed.connect(_on_health_changed)
	PlayerVitals.effects_changed.connect(_on_effects_changed)
	_on_health_changed(PlayerVitals.current_health, PlayerVitals.max_health)
	_on_effects_changed()


func _build_vitals_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "VitalsLayer"
	add_child(layer)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.position = Vector2(24, 20)
	box.custom_minimum_size = Vector2(240, 0)
	layer.add_child(box)

	_health_label = Label.new()
	_health_label.add_theme_font_size_override("font_size", 16)
	_health_label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	box.add_child(_health_label)

	_health_bar = ProgressBar.new()
	_health_bar.show_percentage = false
	_health_bar.custom_minimum_size = Vector2(240, 18)
	box.add_child(_health_bar)

	_effects_label = Label.new()
	_effects_label.add_theme_font_size_override("font_size", 14)
	_effects_label.add_theme_color_override("font_color", Color(0.6, 0.85, 0.6))
	box.add_child(_effects_label)


func _on_health_changed(current_health: int, max_health: int) -> void:
	if _health_bar == null:
		return
	_health_bar.max_value = max_health
	_health_bar.value = current_health
	_health_label.text = "HP  %d / %d" % [current_health, max_health]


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
