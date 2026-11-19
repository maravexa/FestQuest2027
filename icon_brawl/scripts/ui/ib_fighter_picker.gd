extends "res://icons_tcg/ui/deck_picker_grid.gd"


func _ready() -> void:
	preserve_entry_order = true
	show_group_headings = false
	empty_caption = "Unlock fighters in the Shop."
	super._ready()
