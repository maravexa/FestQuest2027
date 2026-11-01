extends ThemedDropdown
## Shared choice surface; the owning game supplies IDs, labels and allowed assets.
func _init() -> void:
	theme_context = &"tcg_menu"
	fit_to_longest_item = false
	clip_text = true
	custom_minimum_size.y = 48
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
