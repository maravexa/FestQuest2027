# Example mod hook — a no-op IModHook shipped to exercise the hook stage of the mod pipeline.
extends IModHook


func get_mod_id() -> StringName:
	return &"example_ei"


func get_hook_names() -> Array[StringName]:
	return [&"card_loaded"]


func on_hook(_hook_name: StringName, payload: Dictionary) -> Dictionary:
	return payload
