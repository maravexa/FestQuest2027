# plugin_api/i_mod_hook.gd
class_name IModHook
extends Resource

## Data-transform callback interface for mods.
## Mods receive and return a payload Dictionary — no scene references, ever.
## Registered with core/mod_registry.gd at mod load time.
## Deps: plugin_api/ only

## Unique identifier for this mod (e.g. &"my_guild_pack").
func get_mod_id() -> StringName:
	return &""

## Return the list of hook names this mod responds to.
## Version 1 supports card_loaded (own-card numeric transform) and mini_game_result (observer).
## See docs/modding/extension-contracts.md for schemas and failure behavior.
func get_hook_names() -> Array[StringName]:
	return []

## Transform the payload for the named hook. Must always return a Dictionary.
## Never return null — return payload unchanged if no transform applies.
func on_hook(_hook_name: StringName, payload: Dictionary) -> Dictionary:
	return payload
