# plugin_api/i_mini_game.gd
class_name IMiniGame
extends Node

## Base interface for all pluggable mini-games.
## Input:  GameContext from core/plugin_loader
## Output: extract_save() -> Dictionary consumed by core/save_orchestrator
## Deps:   plugin_api/ only — never import from core/ or other addons/

## Unique identifier for this mini-game (e.g. &"icons_and_minions").
## Must be stable across versions — used as save file key.
func get_game_id() -> StringName:
	return &""

## Data-only metadata consumed by shared launchers and pause/settings surfaces. Trusted plugin
## entries may override this method; PluginLoader validates and supplies defaults for every field.
## Scene paths here are capabilities of reviewed executable plugins, not ordinary data mods.
func get_ui_descriptor() -> Dictionary:
	return {}

## Live launcher copy remains a method so progress text can refresh without changing structural
## capabilities or making pause-menu discovery query card/save systems.
func get_display_name() -> String:
	return str(get_game_id()).replace("_", " ").capitalize()

func get_description() -> String:
	return ""

func get_icon_hint() -> String:
	return "?"

## Increment when the save format returned by extract_save() changes.
## SaveOrchestrator uses this to trigger migration on load.
func get_save_version() -> int:
	return 0

## Restore state from a previously extracted save dictionary.
## Called before start() when a save exists for this game_id.
func load_save(_data: Dictionary) -> void:
	pass

## Return the current save-worthy state as a flat dictionary.
## Called by SaveOrchestrator during save_game().
func extract_save() -> Dictionary:
	return {}

## Called when this mini-game becomes the active top layer.
## context carries season_filter, launch_mode, and extras.
func start(_context: GameContext) -> void:
	pass

## Called when a child layer is pushed on top (pause without freeing).
## The mini-game should pause timers, AI, animations, etc.
func suspend() -> void:
	pass

## Called when the child layer is popped and this becomes active again.
func resume() -> void:
	pass
