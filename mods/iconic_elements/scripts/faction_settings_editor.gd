extends "res://icons_tcg/ui/faction_settings_editor.gd"
## Original-elements catalogue adapter for the shared faction editor.

const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")

func _init() -> void:
	ThemeData = preload("res://mods/iconic_elements/scripts/faction_theme.gd")

func _ids() -> Array:
	return range(1, 13)

func _configs() -> Dictionary:
	return _document.elements

func _default_config(element: int) -> Dictionary:
	return ThemeData.default_element(element)

func _display_name(element: int) -> String:
	return Catalog.ELEMENTS[element]

func _fallback(element: int) -> Texture2D:
	return load(Adapter.pip_path(element)) as Texture2D

func _accent(element: int) -> Color:
	return Adapter.element_text_color(element)

func _game_context() -> int:
	return DevCheats.Game.ICONIC_ELEMENTS

func _list_title() -> String:
	return "ELEMENTS"

func _editor_title() -> String:
	return "ICONIC ELEMENTS · FACTION EDITOR"

func _sigil_directory() -> String:
	return "mods/iconic_elements/sigils"


func _list_texture(element: int) -> Texture2D:
	return Adapter.element_icon(element)

func _sigil_hint() -> String:
	return "Quick colors tint an uploaded transparent sigil; the bundled fallback keeps its original colors."
