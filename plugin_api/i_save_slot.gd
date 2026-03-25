# plugin_api/i_save_slot.gd
class_name ISaveSlot
extends Resource

## Versioned data envelope for a single mini-game's persisted state.
## Produced by SaveOrchestrator; consumed by IMiniGame.load_save().
## Deps: none (pure data container)

@export var game_id: StringName = &""
@export var save_version: int = 0
## The raw payload produced by IMiniGame.extract_save().
@export var payload: Dictionary = {}

## Returns true when this slot contains usable data.
func is_valid() -> bool:
	return game_id != &"" and not payload.is_empty()
