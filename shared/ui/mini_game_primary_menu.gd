extends Node
var _column: VBoxContainer
var _buttons: Array[Button] = []
## Shared primary actions. Hosts retain playable routes and profile ownership.
static func populate(column: VBoxContainer, context: StringName, campaign: Callable,
        quickplay: Callable, multiplayer: Callable, mods: Callable) -> Array[Button]:
	var buttons: Array[Button] = []
	for spec: Array in [["CAMPAIGN", campaign, MenuStyle.COIN_GOLD],
		["QUICKPLAY", quickplay, MenuStyle.QUICK_PLAY_SILVER],
		["MULTIPLAYER", multiplayer, MenuStyle.DECK_PURPLE],
		["MODS", mods, MenuStyle.MOD_ORANGE]]:
		if not (spec[1] as Callable).is_valid(): continue
		var button := MenuActionButton.make(spec[0], spec[1], {"context": context,
			"accent": spec[2], "font_size": 48, "min_height": 64, "max_label_width": 400, "alignment": HORIZONTAL_ALIGNMENT_LEFT})
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		column.add_child(button)
		buttons.append(button)
	var helper: Node = load("res://shared/ui/mini_game_primary_menu.gd").new()
	column.add_child(helper)
	helper._column = column
	helper._buttons = buttons
	column.get_viewport().size_changed.connect(helper._fit)
	column.resized.connect(helper._fit)
	helper._fit.call_deferred()
	return buttons

func _fit() -> void:
	var column := _column
	var buttons := _buttons
	if not is_instance_valid(column) or not column.is_inside_tree(): return
	var viewport := column.get_viewport().get_visible_rect().size
	var title := column.get_child(0) as HBoxContainer
	var points := mini(108, roundi(viewport.y * 0.14))
	var titles := title.get_children()
	for candidate in range(points, 23, -1):
		var required := 16.0 * maxi(0, titles.size() - 1)
		for label: Label in titles:
			required += label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, candidate).x + label.get_theme_stylebox("normal").get_minimum_size().x
		if required <= minf(column.size.x, viewport.x - 64):
			points = candidate
			break
	for label: Label in titles:
		label.add_theme_font_size_override("font_size", points)
	var height := maxf(64, (viewport.y - ProfileBar.BAR_BOTTOM - 40 - title.get_combined_minimum_size().y - 16 * buttons.size() - 16) / buttons.size())
	for button: MenuActionButton in buttons:
		var size := clampi(roundi(height * 0.42), 24, 96)
		if button.base_font_size != size: button.configure({"font_size": size})
