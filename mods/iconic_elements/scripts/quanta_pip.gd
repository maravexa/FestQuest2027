extends TextureRect
## Shared diagonal element palette, reused by field counters and inline costs.
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
var element := 0

func configure(value: int) -> void:
	element = clampi(value, 0, 12)
	texture = Adapter.pip_texture(element)
	tooltip_text = Catalog.ELEMENTS[element]
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mouse_filter = Control.MOUSE_FILTER_PASS
