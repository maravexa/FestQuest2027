## TDBattleController — hosts one IconsTD match: the TDField play surface plus the HUD
## (Essence / Base HP / wave readout, the tower palette of the player's roster, Start-Wave,
## fast-forward, and forfeit), and the end-of-match overlay. Drives nothing itself — TDField
## ticks the TDEngine; this controller only wires the engine's signals to the HUD and routes
## the player's roster into the field's placement.
##
## Reports the result to its host (TDMainController) via match_finished(level_id, won, stars).
class_name TDBattleController
extends PanelContainer

signal match_finished(level_id: StringName, won: bool, stars: int)

var _level: Dictionary = {}
var _deck: Array[CardDefinition] = []
var _engine: TDEngine = null
var _field: TDField = null

var _essence_label: Label = null
var _base_label: Label = null
var _wave_label: Label = null
var _message_label: Label = null
var _start_btn: Button = null
var _speed_btn: Button = null
var _palette: HBoxContainer = null
var _palette_buttons: Array[Button] = []
var _selected_index: int = -1
var _overlay: Control = null

func setup(level: Dictionary, deck: Array[CardDefinition]) -> void:
	_level = level
	_deck = deck
	# Re-entrant (used by Retry): tear down any prior run first.
	for child: Node in get_children():
		child.queue_free()
	_palette_buttons.clear()
	_selected_index = -1
	_overlay = null

	_engine = TDEngine.new()
	_engine.setup(level)

	_field = TDField.new()
	_field.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_field)
	_field.attach(_engine)
	_field.tower_placed.connect(_on_board_changed)

	_build_hud()
	_connect_engine()
	_refresh_labels()

# ---------------------------------------------------------------------------
# HUD
# ---------------------------------------------------------------------------

func _build_hud() -> void:
	var hud: Control = Control.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE  # middle passes clicks to the field
	add_child(hud)

	# --- Top status strip (explicit height: parent hud is a plain Control, not a container) ---
	var top: PanelContainer = PanelContainer.new()
	top.anchor_right = 1.0
	top.offset_top = 0.0
	top.offset_bottom = 76.0
	top.mouse_filter = Control.MOUSE_FILTER_STOP
	top.add_theme_stylebox_override("panel", _strip_style())
	hud.add_child(top)

	var top_row: HBoxContainer = HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 36)
	top.add_child(top_row)

	_essence_label = _stat_label("⬡ 0", Color("#9CE0FF"))
	top_row.add_child(_essence_label)
	_base_label = _stat_label("♥ 0", Color("#FF8080"))
	top_row.add_child(_base_label)
	_wave_label = _stat_label("Wave -", Color.WHITE)
	top_row.add_child(_wave_label)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(spacer)

	_message_label = _stat_label("Build, then Start Wave", Color("#FFE08A"))
	top_row.add_child(_message_label)

	# --- Bottom: tower palette + controls ---
	var bottom: PanelContainer = PanelContainer.new()
	bottom.anchor_top = 1.0
	bottom.anchor_right = 1.0
	bottom.anchor_bottom = 1.0
	bottom.offset_top = -132.0
	bottom.mouse_filter = Control.MOUSE_FILTER_STOP
	bottom.add_theme_stylebox_override("panel", _strip_style())
	hud.add_child(bottom)

	var bottom_row: HBoxContainer = HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 12)
	bottom.add_child(bottom_row)

	var palette_scroll: ScrollContainer = ScrollContainer.new()
	palette_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	palette_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bottom_row.add_child(palette_scroll)

	_palette = HBoxContainer.new()
	_palette.add_theme_constant_override("separation", 10)
	palette_scroll.add_child(_palette)
	_build_palette()

	var controls: VBoxContainer = VBoxContainer.new()
	controls.add_theme_constant_override("separation", 6)
	bottom_row.add_child(controls)

	_start_btn = Button.new()
	_start_btn.text = "START WAVE"
	MenuStyle.style_menu_button(_start_btn, 22, 200, 52)
	MenuStyle.style_start_button(_start_btn)
	_start_btn.pressed.connect(_on_start_wave)
	controls.add_child(_start_btn)

	var row2: HBoxContainer = HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	controls.add_child(row2)

	_speed_btn = Button.new()
	_speed_btn.text = "1x"
	MenuStyle.style_menu_button(_speed_btn, 20, 96, 44)
	_speed_btn.pressed.connect(_on_toggle_speed)
	row2.add_child(_speed_btn)

	var forfeit_btn: Button = Button.new()
	forfeit_btn.text = "FORFEIT"
	MenuStyle.style_menu_button(forfeit_btn, 20, 120, 44)
	MenuStyle.style_back_button(forfeit_btn)
	forfeit_btn.pressed.connect(_on_forfeit)
	row2.add_child(forfeit_btn)

func _build_palette() -> void:
	_palette_buttons.clear()
	var seen: Dictionary = {}
	for card: CardDefinition in _deck:
		if card == null or seen.has(card.id):
			continue
		seen[card.id] = true
		var idx: int = _palette_buttons.size()
		var btn: Button = Button.new()
		btn.toggle_mode = true
		btn.custom_minimum_size = Vector2(130, 110)
		btn.clip_text = true
		btn.text = "%s\n%s · %d⬡" % [card.card_name, _range_text(card), TDTower.cost_for(card)]
		btn.add_theme_font_size_override("font_size", 15)
		var accent: Color = Constants.ELEMENT_COLORS.get(card.get_attack_element(), Color(0.6, 0.6, 0.7))
		btn.add_theme_color_override("font_color", Color.WHITE)
		btn.add_theme_color_override("font_pressed_color", accent)
		btn.pressed.connect(func() -> void: _on_palette_pressed(idx, card))
		_palette.add_child(btn)
		_palette_buttons.append(btn)

func _on_palette_pressed(idx: int, card: CardDefinition) -> void:
	# Toggle selection; pressing the armed card again disarms it.
	if _selected_index == idx:
		_selected_index = -1
		_field.set_selected_card(null)
	else:
		_selected_index = idx
		_field.set_selected_card(card)
	for i: int in range(_palette_buttons.size()):
		_palette_buttons[i].button_pressed = (i == _selected_index)

# ---------------------------------------------------------------------------
# Engine wiring
# ---------------------------------------------------------------------------

func _connect_engine() -> void:
	_engine.essence_changed.connect(func(_v: int) -> void: _refresh_labels())
	_engine.base_hp_changed.connect(func(_v: int) -> void: _refresh_labels())
	_engine.wave_changed.connect(func(_i: int, _t: int) -> void: _refresh_labels())
	_engine.towers_changed.connect(_refresh_labels)
	_engine.status_message.connect(_on_status)
	_engine.level_won.connect(_on_level_won)
	_engine.level_lost.connect(_on_level_lost)

func _process(_delta: float) -> void:
	if _engine == null or _start_btn == null:
		return
	_start_btn.disabled = not _engine.can_start_wave()

func _refresh_labels() -> void:
	if _engine == null:
		return
	_essence_label.text = "⬡ %d" % _engine.essence
	_base_label.text = "♥ %d" % _engine.base_hp
	var total: int = _engine.total_waves()
	var shown: int = clampi(_engine.wave_index + 1, 0, total)
	_wave_label.text = "Wave %d / %d" % [shown, total]
	_update_palette_affordability()

func _update_palette_affordability() -> void:
	var i: int = 0
	var seen: Dictionary = {}
	for card: CardDefinition in _deck:
		if card == null or seen.has(card.id):
			continue
		seen[card.id] = true
		if i < _palette_buttons.size():
			_palette_buttons[i].modulate = Color.WHITE if _engine.essence >= TDTower.cost_for(card) else Color(0.55, 0.55, 0.55)
		i += 1

func _on_status(text: String) -> void:
	if _message_label != null:
		_message_label.text = text

func _on_board_changed() -> void:
	_refresh_labels()

func _on_start_wave() -> void:
	_engine.start_next_wave()

func _on_toggle_speed() -> void:
	if _field.time_scale >= 2.0:
		_field.time_scale = 1.0
		_speed_btn.text = "1x"
	else:
		_field.time_scale = 2.0
		_speed_btn.text = "2x"

func _on_forfeit() -> void:
	match_finished.emit(_level["id"], false, 0)

# ---------------------------------------------------------------------------
# End of match
# ---------------------------------------------------------------------------

func _on_level_won() -> void:
	_show_overlay(true, _engine.compute_stars())

func _on_level_lost() -> void:
	_show_overlay(false, 0)

func _show_overlay(won: bool, stars: int) -> void:
	if _overlay != null:
		return
	if _field != null:
		_field.set_selected_card(null)
	var overlay: Control = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	_overlay = overlay

	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0, 0, 0, 0.75)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(bg)

	var box: VBoxContainer = VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.add_theme_constant_override("separation", 24)
	overlay.add_child(box)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "VICTORY" if won else "DEFEAT", 96)
	title.add_theme_color_override("font_color", Color("#5CE65C") if won else Color("#FF6B6B"))
	box.add_child(title)

	if won:
		var stars_label: Label = Label.new()
		var s: String = ""
		for i: int in range(3):
			s += "★" if i < stars else "☆"
		stars_label.text = s
		stars_label.add_theme_font_size_override("font_size", 64)
		stars_label.add_theme_color_override("font_color", Color("#FFD24A"))
		stars_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(stars_label)

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	box.add_child(row)

	var retry: Button = Button.new()
	retry.text = "RETRY"
	MenuStyle.style_menu_button(retry, 28, 220, 64)
	retry.pressed.connect(_on_retry)
	row.add_child(retry)

	var cont: Button = Button.new()
	cont.text = "CONTINUE"
	MenuStyle.style_menu_button(cont, 28, 220, 64)
	MenuStyle.style_start_button(cont)
	cont.pressed.connect(func() -> void: match_finished.emit(_level["id"], won, stars))
	row.add_child(cont)

func _on_retry() -> void:
	# Persist a win before retrying so progress isn't lost, then rebuild the match.
	if _engine != null and _engine.won:
		match_finished.emit(_level["id"], true, _engine.compute_stars())
		return
	setup(_level, _deck)

# ---------------------------------------------------------------------------
# Styling helpers
# ---------------------------------------------------------------------------

func _strip_style() -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(0.04, 0.05, 0.08, 0.85)
	s.border_color = Color(0.3, 0.3, 0.4)
	s.set_border_width_all(1)
	s.content_margin_left = 18
	s.content_margin_right = 18
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	return s

func _stat_label(text: String, color: Color) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 30)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l

func _range_text(card: CardDefinition) -> String:
	var ab: CardAbility = card.attack_ability
	var t: int = ab.attack_type if ab != null else Constants.AttackType.MELEE
	match t:
		Constants.AttackType.RANGED:
			return "Ranged"
		Constants.AttackType.SPELL:
			return "Spell"
		_:
			return "Melee"
