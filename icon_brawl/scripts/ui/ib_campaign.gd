extends MarginContainer
## Brawl encounters use the shared bounty board; rarity selects AI, not eligible fighters.
signal encounter_selected(player: StringName, opponent: StringName, difficulty: int)

const Visuals = preload("res://shared/ui/bounty_poster_visuals.gd")
const Board = preload("res://shared/ui/campaign_board.gd")
const FighterLoadout = preload("res://icon_brawl/scripts/ui/ib_fighter_loadout.gd")
const Roster = preload("res://icon_brawl/data/ib_fighter_roster.gd")
const CONTEXT := &"brawl_menu"

var _owned: Array
var _picked := &""
var _pool: Array[CardDefinition] = []
var _board: PanelContainer
var _fighter_button: Button
var _popup: Control


func configure(owned: Array, selection: StringName) -> void:
	_picked = selection
	set_fighters(owned)
	_pool = Roster.core_icons()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM + 18))
	for edge: String in ["left", "right", "bottom"]:
		add_theme_constant_override("margin_" + edge, 24)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	add_child(column)
	var title := Label.new()
	MenuStyle.style_heading(title, "CAMPAIGN", 56)
	column.add_child(title)
	_board = Board.new()
	_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_board)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 12)
	column.add_child(actions)
	_fighter_button = _button(actions, "SELECT FIGHTER", _choose_fighter)
	var refresh := _button(actions, "REFRESH OPPONENTS", _fill)
	refresh.disabled = _pool.is_empty()
	_refresh_fighter_button()
	_fill()
	_fighter_button.grab_focus.call_deferred()


func set_fighters(owned: Array) -> void:
	var was_playable := _picked != &""
	_owned = owned
	if not _owned.any(func(entry: Dictionary) -> bool: return StringName(entry.key) == _picked):
		_picked = StringName(_owned[0].key) if not _owned.is_empty() else &""
	if _fighter_button != null:
		_refresh_fighter_button()
		if was_playable != (_picked != &""):
			_fill()


func _button(parent: Container, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	MenuStyle.style_menu_button(button, 22, 220, 54)
	UITextStandard.attach(button, UITextStandard.Role.BODY, {"context": CONTEXT})
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _fill() -> void:
	for child: Node in _board.items.get_children():
		_board.items.remove_child(child)
		child.queue_free()
	var titles := []
	var difficulty := 0
	for rarity: String in Visuals.RARITY_TIERS:
		difficulty += 1
		var opponent: CardDefinition = _pool.pick_random() if not _pool.is_empty() else null
		var shell := Visuals.make_poster(rarity, Visuals.RARITY_TIERS[rarity], _picked != &"" and opponent != null, 64.0, 5)
		var button: Button = shell.button
		titles.append(shell.title)
		if opponent != null:
			button.set_meta("opponent", opponent.id)
			button.set_meta("difficulty", difficulty)
			button.pressed.connect(func() -> void: encounter_selected.emit(_picked, opponent.id, difficulty))
			button.set_meta("portrait_height_ratio", 0.54)
			shell.stack.add_child(Visuals.portrait(opponent.id, Color.WHITE, true, button))
		var note := Label.new()
		note.text = ["Easy AI", "Normal AI", "Hard AI", "Expert AI"][difficulty - 1] if _picked != &"" else "Unlock a fighter in the Shop"
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		Visuals.ignore_mouse(note)
		UITextStandard.attach(note, UITextStandard.Role.BODY, {"context": CONTEXT})
		shell.stack.add_child(note)
		Visuals.fit_content(button, shell.overlay, shell.stack)
		_board.items.add_child(button)
	MenuStyle.normalize_label_fonts(titles, 45, 18)


func _choose_fighter() -> void:
	_popup = FighterLoadout.open(self, _fighter_button, _owned, str(_picked), func(entry: Dictionary) -> void:
		_picked = StringName(entry.key)
		_close_picker()
		_refresh_fighter_button(), _close_picker)


func _refresh_fighter_button() -> void:
	var card := CardDatabase.get_card(_picked) if _picked != &"" else null
	_fighter_button.disabled = card == null
	_fighter_button.text = "FIGHTER · %s" % card.card_name if card != null else "UNLOCK FIGHTERS IN THE SHOP"


func _close_picker() -> void:
	if is_instance_valid(_popup):
		_popup.queue_free()
	_popup = null


func consume_back() -> bool:
	if not is_instance_valid(_popup):
		return false
	_close_picker()
	return true
