## OverworldBootParams — static mailbox carrying launch parameters from the main menu into the
## overworld scene. change_scene_to_file() can't pass arguments and the request is transient, so
## a static class (no autoload, no node) is enough: MainMenu writes, OverworldController reads
## once in _ready() and clears. Statics live for the process, surviving the scene swap.
class_name OverworldBootParams


## Map to load right after the overworld boots (&"" = keep the scene's shipped map).
static var initial_map_id: StringName = &""

## When true, restore the autosave after boot (main menu "Continue").
static var auto_load_save: bool = false

## One-shot handoff from New Game to the existing character creator.
static var creator_starts_overworld: bool = false


static func has_request() -> bool:
	return initial_map_id != &"" or auto_load_save


static func clear() -> void:
	initial_map_id = &""
	auto_load_save = false
