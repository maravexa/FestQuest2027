# Version 1 own-card hook; preserve shipped authored stats.
# See docs/modding/extension-contracts.md for an opt-in numeric transform example.
extends IModHook


func get_mod_id() -> StringName:
	return &"example_td"


func get_hook_names() -> Array[StringName]:
	return [&"card_loaded"]


func on_hook(_hook_name: StringName, payload: Dictionary) -> Dictionary:
	return payload
