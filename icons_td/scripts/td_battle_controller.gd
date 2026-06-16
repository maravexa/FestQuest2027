## TDBattleController — hosts one IconsTD match: the TDField play surface beside a right-side
## column (wave progress, Essence / Base HP, the card-art tower palette, the game-speed button,
## and a double-height Start Wave), under the shared combat-log top bar, plus the end-of-match
## overlay. The right column is laid out so it pushes the field aside rather than overlapping it,
## responsive to the screen size. Drives nothing itself — TDField ticks the TDEngine; this
## controller wires the engine's signals to the HUD, routes the roster into placement, and freezes
## the sim (0x) while the pause menu / quit-confirm / end overlay is up.
##
## Reports the result to its host (TDMainController) via match_finished(level_id, won, stars).
class_name TDBattleController
extends PanelContainer

signal match_finished(level_id: StringName, won: bool, stars: int)

## Height of the shared combat-log top bar; the right column sits below it.
const COMBAT_LOG_BAR_HEIGHT: float = 34.0

## Right-column width: a fraction of the screen width, clamped, so it stays readable but never eats
## the play field. The field fills whatever is left, so the split is responsive to any resolution.
const RIGHT_COL_FRAC: float = 0.24
const RIGHT_COL_MIN: float = 260.0
const RIGHT_COL_MAX: float = 380.0

var _level: Dictionary = {}
var _deck: Array[CardDefinition] = []
var _engine: TDEngine = null
var _field: TDField = null

var _essence_label: Label = null
var _base_label: Label = null
var _wave_label: Label = null
var _start_btn: Button = null
var _speed_btn: Button = null
## The right-side column hosting the wave/essence/health readouts, the tower palette, and the
## speed / start-wave controls — the old top status strip + bottom bar, consolidated.
var _right_column: PanelContainer = null
var _palette: GridContainer = null
var _palette_buttons: Array[Button] = []
var _selected_index: int = -1
## Player-chosen play speed (1x / 2x / 3x). The pause menu freezes the sim to 0x without changing it.
var _selected_speed: float = 1.0
var _overlay: Control = null
## Mouse-transparent full-rect layer hosting the combat log's expandable panel so it floats over the
## field/column instead of being force-fit by this PanelContainer.
var _overlay_layer: Control = null
## Shared in-match top bar + combat log (elapsed-time stamps, exit button, chat + DevCheats console).
var _combat_log: CombatLogController = null
## Confirmation popup shown before the top-bar Exit abandons the level.
var _quit_confirm: StyledConfirmDialog = null
## The shared pause overlay (Resume / Theme / Quit), shown on Escape during a live level. While it
## (or the quit-confirm / end overlay) is up, _apply_time_scale() freezes the sim to 0x.
var _pause_overlay: PauseOverlay = null

func setup(level: Dictionary, deck: Array[CardDefinition]) -> void:
	_level = level
	_deck = deck
	# Re-entrant (used by Retry): tear down any prior run first.
	for child: Node in get_children():
		child.queue_free()
	_palette_buttons.clear()
	_selected_index = -1
	_selected_speed = 1.0
	_overlay = null
	_overlay_layer = null
	_combat_log = null
	_quit_confirm = null
	_pause_overlay = null
	_right_column = null

	MenuStyle.apply_black_background(self)

	_engine = TDEngine.new()
	_engine.setup(level)

	# Build the layout first; it creates the TDField inside the content row (left of the right column).
	_build_hud()
	_field.attach(_engine)
	_field.tower_placed.connect(_on_board_changed)

	_connect_engine()
	_refresh_labels()
	if _combat_log != null:
		_combat_log.add_event("Match started — build your towers, then Start Wave.", "normal", "match")

# ---------------------------------------------------------------------------
# HUD
# ---------------------------------------------------------------------------

func _build_hud() -> void:
	# Root layout: the (untouched) combat-log thin top bar, then a content row that splits the play
	# field (left, fills) from the right column. The HBox pushes the field aside for the column rather
	# than overlapping it, and re-lays-out on resize so the split is responsive at any resolution.
	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", 0)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# --- Shared combat-log thin top bar (kept exactly as-is) across the very top. Stamps lines by
	# elapsed match time, runs the IconsTD-filtered DevCheats console; its Exit (X) confirms first. ---
	_combat_log = CombatLogController.new()
	_combat_log.time_mode = CombatLogController.TimeMode.ELAPSED
	_combat_log.game_context = DevCheats.Game.ICONS_TD
	_combat_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_combat_log.exit_requested.connect(_on_exit_requested)
	_combat_log.command_submitted.connect(_on_combat_log_command)
	root.add_child(_combat_log)

	var content: HBoxContainer = HBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 0)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(content)

	_field = TDField.new()
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_field)

	_right_column = _build_right_column()
	content.add_child(_right_column)

	# --- Overlay layer hosting the combat log's expandable panel so it floats over the field/column
	# instead of being force-fit full-screen by this PanelContainer. ---
	_overlay_layer = Control.new()
	_overlay_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay_layer)
	_combat_log.attach_overlay(_overlay_layer, COMBAT_LOG_BAR_HEIGHT)

	# Keep the column width proportional to the screen, clamped, so it adapts to any resolution.
	if not resized.is_connected(_update_right_column_width):
		resized.connect(_update_right_column_width)
	_update_right_column_width()

## Builds the right column: wave progress, essence + health, the tower palette (card-art buttons),
## the game-speed button, and a double-height Start Wave button — top to bottom.
func _build_right_column() -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.size_flags_vertical = Control.SIZE_FILL
	panel.add_theme_stylebox_override("panel", _strip_style())

	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)

	# 1. Wave progress.
	_wave_label = Label.new()
	_wave_label.text = "WAVE - / -"
	_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wave_label.add_theme_font_size_override("font_size", 26)
	_wave_label.add_theme_color_override("font_color", Color.WHITE)
	_wave_label.add_theme_constant_override("outline_size", 5)
	_wave_label.add_theme_color_override("font_outline_color", Color.BLACK)
	col.add_child(_wave_label)

	# 2. Essence + Health.
	var stats: HBoxContainer = HBoxContainer.new()
	stats.alignment = BoxContainer.ALIGNMENT_CENTER
	stats.add_theme_constant_override("separation", 20)
	col.add_child(stats)
	_essence_label = _stat_label("⬡ 0", Color("#9CE0FF"), 26)
	stats.add_child(_essence_label)
	_base_label = _stat_label("♥ 0", TDField.COLOR_VIBRANT_RED, 26)
	stats.add_child(_base_label)

	# 3. Tower palette — card-art buttons in a scrollable 2-wide grid so any roster size fits and the
	# column stays responsive.
	var palette_scroll: ScrollContainer = ScrollContainer.new()
	palette_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	palette_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	palette_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(palette_scroll)

	_palette = GridContainer.new()
	_palette.columns = 2
	_palette.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_palette.add_theme_constant_override("h_separation", 8)
	_palette.add_theme_constant_override("v_separation", 8)
	palette_scroll.add_child(_palette)
	_build_palette()

	# 4. Game speed.
	_speed_btn = Button.new()
	_speed_btn.text = "1x"
	MenuStyle.style_menu_button(_speed_btn, 20, 0, 44)
	_speed_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_speed_btn.custom_minimum_size.x = 0
	_speed_btn.pressed.connect(_on_toggle_speed)
	col.add_child(_speed_btn)

	# 5. Start Wave — a double-height button.
	_start_btn = Button.new()
	_start_btn.text = "START WAVE"
	MenuStyle.style_menu_button(_start_btn, 24, 0, 104)
	MenuStyle.style_start_button(_start_btn)
	_start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_btn.custom_minimum_size.x = 0
	_start_btn.pressed.connect(_on_start_wave)
	col.add_child(_start_btn)

	return panel

## Sizes the right column to a clamped fraction of the screen width; the field fills the rest.
func _update_right_column_width() -> void:
	if _right_column != null:
		_right_column.custom_minimum_size.x = clampf(size.x * RIGHT_COL_FRAC, RIGHT_COL_MIN, RIGHT_COL_MAX)

func _build_palette() -> void:
	_palette_buttons.clear()
	var seen: Dictionary = {}
	for card: CardDefinition in _deck:
		if card == null or seen.has(card.id):
			continue
		seen[card.id] = true
		var idx: int = _palette_buttons.size()
		var btn: Button = _make_tower_button(card)
		btn.pressed.connect(func() -> void: _on_palette_pressed(idx, card))
		_palette.add_child(btn)
		_palette_buttons.append(btn)

## A tower palette button showing only the Icon's card art, with the Essence cost as a blue number
## in the corner. Toggling it arms that Icon for placement (a thick cyan frame marks the armed one);
## the affordability pass dims it when the player can't afford it.
func _make_tower_button(card: CardDefinition) -> Button:
	var btn: Button = Button.new()
	btn.toggle_mode = true
	btn.clip_contents = true
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 92)
	btn.tooltip_text = "%s · %s · %d Essence" % [card.card_name, _range_text(card), TDTower.cost_for(card)]
	btn.add_theme_stylebox_override("normal", _tower_btn_style(Color(0.30, 0.32, 0.40, 0.85), 1))
	btn.add_theme_stylebox_override("hover", _tower_btn_style(Color(0.70, 0.78, 0.95), 2))
	btn.add_theme_stylebox_override("pressed", _tower_btn_style(Color("#9CE0FF"), 3))
	btn.add_theme_stylebox_override("focus", _tower_btn_style(Color(0.70, 0.78, 0.95), 2))

	# Card art (or a guild-coloured block when the Icon has no art), inset so the frame stays visible.
	var fill_child: Control
	var tex: Texture2D = _card_texture(card)
	if tex != null:
		var art: TextureRect = TextureRect.new()
		art.texture = tex
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		fill_child = art
	else:
		var block: ColorRect = ColorRect.new()
		block.color = Constants.GUILD_FILL_COLORS.get(card.faction, Color(0.4, 0.4, 0.5))
		fill_child = block
	fill_child.set_anchors_preset(Control.PRESET_FULL_RECT)
	fill_child.offset_left = 3
	fill_child.offset_top = 3
	fill_child.offset_right = -3
	fill_child.offset_bottom = -3
	fill_child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(fill_child)

	# Blue Essence-cost number pinned to the bottom-right corner, heavy black outline for legibility.
	var cost: Label = Label.new()
	cost.text = "⬡%d" % TDTower.cost_for(card)
	cost.add_theme_font_size_override("font_size", 22)
	cost.add_theme_color_override("font_color", Color("#9CE0FF"))
	cost.add_theme_constant_override("outline_size", 7)
	cost.add_theme_color_override("font_outline_color", Color.BLACK)
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cost.anchor_left = 1.0
	cost.anchor_top = 1.0
	cost.anchor_right = 1.0
	cost.anchor_bottom = 1.0
	cost.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cost.grow_vertical = Control.GROW_DIRECTION_BEGIN
	cost.offset_left = -4
	cost.offset_top = -4
	cost.offset_right = -4
	cost.offset_bottom = -2
	btn.add_child(cost)
	return btn

## A tower-button stylebox: dark fill (so the inset 3px frame reads) with a coloured border whose
## width grows with selection state (1 idle, 2 hover, 3 armed).
func _tower_btn_style(border: Color, width: int) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = Color(0.08, 0.09, 0.12, 0.95)
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(6)
	return s

## The card's art texture (by convention), or null when the Icon has no image.
func _card_texture(card: CardDefinition) -> Texture2D:
	if card == null:
		return null
	return CardDatabase.get_card_texture(card.id)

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
	_apply_time_scale()

## Drives the field's simulation speed each frame: 0x (frozen) whenever a blocking overlay is up —
## the pause menu, the quit-confirm dialog, or the end-of-match screen — otherwise the player's
## chosen 1x/2x/3x speed. This is what makes the pause menu actually pause the game.
func _apply_time_scale() -> void:
	if _field == null:
		return
	var paused: bool = _overlay != null \
		or (_pause_overlay != null and is_instance_valid(_pause_overlay)) \
		or (_quit_confirm != null and is_instance_valid(_quit_confirm) and _quit_confirm.visible)
	_field.time_scale = 0.0 if paused else _selected_speed

func _refresh_labels() -> void:
	if _engine == null:
		return
	_essence_label.text = "⬡ %d" % _engine.essence
	_base_label.text = "♥ %d" % _engine.base_hp
	var total: int = _engine.total_waves()
	var shown: int = clampi(_engine.wave_index + 1, 0, total)
	_wave_label.text = "WAVE %d / %d" % [shown, total]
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
	# Mirror every engine status line into the combat log so the match has a timestamped event trail.
	# (The old on-screen status strip — and its "Wave cleared" text, duplicated here — is gone.)
	if _combat_log != null and not text.strip_edges().is_empty():
		_combat_log.add_event(text, "combat", "status")

func _on_board_changed() -> void:
	_refresh_labels()

func _on_start_wave() -> void:
	_engine.start_next_wave()
	if _combat_log != null:
		var total: int = _engine.total_waves()
		var shown: int = clampi(_engine.wave_index + 1, 0, total)
		_combat_log.add_event("Wave %d / %d sent" % [shown, total], "combat", "wave")

## Cycles the play speed 1x → 2x → 3x → 1x. _apply_time_scale() (run each frame) pushes the chosen
## speed onto the field unless the game is paused, so this only records the choice + updates the label.
func _on_toggle_speed() -> void:
	if _selected_speed >= 3.0:
		_selected_speed = 1.0
	elif _selected_speed >= 2.0:
		_selected_speed = 3.0
	else:
		_selected_speed = 2.0
	_speed_btn.text = "%dx" % int(_selected_speed)

# ---------------------------------------------------------------------------
# Exit / forfeit — the top-bar Exit (X) and the pause-menu Quit both confirm first
# ---------------------------------------------------------------------------

## Escape opens the shared pause menu (the combat-log X still forfeits directly). The overlay
## handles its own Escape-to-resume, so this only opens one when none is showing.
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode != KEY_ESCAPE:
		return
	if _pause_overlay != null and is_instance_valid(_pause_overlay):
		return
	get_viewport().set_input_as_handled()
	_show_pause_overlay()

## Builds and shows the shared pause overlay for the Icons TD play context. While it is up,
## _apply_time_scale() freezes the simulation to 0x (a real pause); Resume restores the chosen speed.
## Quit forfeits the level through the same confirm dialog the X button uses.
func _show_pause_overlay() -> void:
	var overlay := PauseOverlay.new()
	overlay.setup(&"td_play", "Forfeit Level")
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	overlay.resumed.connect(func() -> void: _pause_overlay = null)
	overlay.quit_requested.connect(func() -> void:
		_pause_overlay = null
		_confirm_quit()
	)
	add_child(overlay)
	_pause_overlay = overlay

## The combat-log Exit (X). Once the end-of-match overlay is up there is nothing to forfeit, so it
## leaves straight away with the decided result; otherwise it asks before abandoning the level.
func _on_exit_requested() -> void:
	if _overlay != null:
		var won: bool = _engine != null and _engine.won
		match_finished.emit(_level["id"], won, _engine.compute_stars() if won else 0)
		return
	_confirm_quit()

## Pops the shared confirm dialog; confirming forfeits the level (a loss, zero stars).
func _confirm_quit() -> void:
	if _quit_confirm == null:
		_quit_confirm = StyledConfirmDialog.new()
		_quit_confirm.setup("Forfeit Level", "Are you sure you want to leave?\nYou'll forfeit this level.", "Forfeit", "Keep Playing")
		_quit_confirm.process_mode = Node.PROCESS_MODE_ALWAYS
		_quit_confirm.confirmed.connect(func() -> void: match_finished.emit(_level["id"], false, 0))
		add_child(_quit_confirm)
	_quit_confirm.popup()

## The combat log already ran any shared DevCheats cheat and /clear itself; IconsTD has no extra
## commands, so anything emitted here is an unknown command.
func _on_combat_log_command(command: String) -> void:
	if _combat_log != null:
		_combat_log.add_event("unknown command \"/%s\". Type /help for the list." % command, "warning", "dev")

# ---------------------------------------------------------------------------
# End of match
# ---------------------------------------------------------------------------

func _on_level_won() -> void:
	if _combat_log != null:
		_combat_log.add_event("VICTORY — level cleared!", "keywords", "result")
	_show_overlay(true, _engine.compute_stars())

func _on_level_lost() -> void:
	if _combat_log != null:
		_combat_log.add_event("DEFEAT — the base fell.", "error", "result")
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

func _stat_label(text: String, color: Color, font_size: int = 30) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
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
