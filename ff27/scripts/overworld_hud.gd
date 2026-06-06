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
