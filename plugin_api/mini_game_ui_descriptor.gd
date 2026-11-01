class_name MiniGameUIDescriptor
extends RefCounted

## Validates the data-only presentation contract exposed by trusted IMiniGame entries.
## The returned Dictionary is detached from the plugin and safe for launchers to retain.

const SCHEMA_VERSION: int = 1
const DEFAULT_SORT_ORDER: int = 1000

const _KNOWN_KEYS: Array[String] = [
	"schema_version", "game_id", "display_name", "description", "icon_hint",
	"dimension_tag", "sort_order", "launcher_visible", "achievement_game_id",
	"settings_game_id", "mod_game_id", "pause_context_ids", "help_scene_path",
	"credits_scene_path", "theme_contexts",
	"dev_game_context", "currency_id", "currency_label", "currency_icon",
]


static func normalize(game_id: StringName, raw: Dictionary) -> Dictionary:
	if game_id == &"":
		return {}
	var display_name: String = str(raw.get("display_name", "")).strip_edges()
	if display_name.is_empty():
		display_name = str(game_id).replace("_", " ").capitalize()
	var descriptor := {
		"schema_version": SCHEMA_VERSION,
		"game_id": game_id,
		"display_name": display_name,
		"description": str(raw.get("description", "")),
		"icon_hint": str(raw.get("icon_hint", "?")).strip_edges(),
		"dimension_tag": str(raw.get("dimension_tag", "2D")).strip_edges(),
		"sort_order": int(raw.get("sort_order", DEFAULT_SORT_ORDER)),
		"launcher_visible": bool(raw.get("launcher_visible", true)),
		"achievement_game_id": StringName(raw.get("achievement_game_id", game_id)),
		"settings_game_id": StringName(raw.get("settings_game_id", &"")),
		"mod_game_id": StringName(raw.get("mod_game_id", game_id)),
		"pause_context_ids": _string_name_array(raw.get("pause_context_ids", [])),
		"help_scene_path": str(raw.get("help_scene_path", "")),
		"credits_scene_path": str(raw.get("credits_scene_path", "")),
		"theme_contexts": _string_name_array(raw.get("theme_contexts", [])),
		"dev_game_context": int(raw.get("dev_game_context", 0)),
		"currency_id": str(raw.get("currency_id", "doubloons")),
		"currency_label": str(raw.get("currency_label", "Doubloons")),
		"currency_icon": str(raw.get("currency_icon", "")),
	}
	if str(descriptor.icon_hint).is_empty():
		descriptor.icon_hint = "?"
	if str(descriptor.dimension_tag).is_empty():
		descriptor.dimension_tag = "2D"
	return descriptor


static func validate(game_id: StringName, raw: Variant) -> PackedStringArray:
	var errors := PackedStringArray()
	if not raw is Dictionary:
		errors.append("descriptor must be a Dictionary")
		return errors
	var value: Dictionary = raw
	for key: Variant in value.keys():
		if str(key) not in _KNOWN_KEYS:
			errors.append("unknown key '%s'" % str(key))
	if value.has("game_id") and StringName(value["game_id"]) != game_id:
		errors.append("game_id must match IMiniGame.get_game_id()")
	for key: String in ["display_name", "description", "icon_hint", "dimension_tag",
			"help_scene_path", "credits_scene_path", "currency_id", "currency_label", "currency_icon"]:
		if value.has(key) and not value[key] is String:
			errors.append("%s must be a String" % key)
	for key: String in ["achievement_game_id", "settings_game_id", "mod_game_id"]:
		if value.has(key) and not (value[key] is String or value[key] is StringName):
			errors.append("%s must be a StringName" % key)
	for key: String in ["pause_context_ids", "theme_contexts"]:
		if value.has(key) and not value[key] is Array:
			errors.append("%s must be an Array" % key)
	if value.has("sort_order") and not (value["sort_order"] is int or value["sort_order"] is float):
		errors.append("sort_order must be numeric")
	if value.has("dev_game_context") and not value["dev_game_context"] is int:
		errors.append("dev_game_context must be an int")
	if value.has("launcher_visible") and not value["launcher_visible"] is bool:
		errors.append("launcher_visible must be a bool")
	return errors


static func _string_name_array(raw: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if not raw is Array:
		return out
	for value: Variant in raw:
		var id := StringName(value)
		if id != &"" and id not in out:
			out.append(id)
	return out
