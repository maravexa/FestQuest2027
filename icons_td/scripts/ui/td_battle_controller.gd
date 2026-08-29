## TDBattleController — hosts one IconsTD match: the TDField play surface beside a right-side
## column (wave progress, Essence / Base HP, the game-speed button, the card-art tower palette,
## and a double-height Start Wave), under the shared combat-log top bar, plus the end-of-match
## overlay. The right column is laid out so it pushes the field aside rather than overlapping it,
## responsive to the screen size. Drives nothing itself — TDField ticks the TDEngine; this
## controller wires the engine's signals to the HUD, routes the roster into placement, handles the
## SPACEBAR Start-Wave hotkey, and freezes the sim (0x) while the pause menu / quit-confirm / end
## overlay is up.
##
## Reports the result to its host (TDMainController) via match_finished(level_id, won, stars).
class_name TDBattleController
extends PanelContainer

## Theme context for this screen's text roles (Unified Theme Editor → "Icons TD — In-Match").
const TEXT_CONTEXT: StringName = &"td_play"

signal match_finished(level_id: StringName, won: bool, stars: int)

## Height of the shared combat-log top bar; the right column sits below it.
const COMBAT_LOG_BAR_HEIGHT: float = 34.0

## Right-column width: a fraction of the screen width, clamped, so it stays readable but never eats
## the play field. The field fills whatever is left, so the split is responsive to any resolution.
const RIGHT_COL_FRAC: float = 0.24
const RIGHT_COL_MIN: float = 260.0
const RIGHT_COL_MAX: float = 380.0

var _def: TDMapDef = null
var _deck: Array[CardDefinition] = []
var _engine: TDEngine = null
var _field: TDField = null
## The match's audio layer — turns the same engine signals the HUD/field read into sound. Owns no
## state; see TDBattleAudioPresenter (the IconsTD twin of the card game's BattleAudioPresenter).
var _audio: TDBattleAudioPresenter = null

var _essence_label: Label = null
var _base_label: Label = null
var _wave_label: Label = null
var _start_btn: Button = null
## The centered "START WAVE" + translucent "SPACEBAR" label stack overlaid on the Start Wave button
## (dimmed in _process while the button is disabled, since a Button doesn't dim its child controls).
var _start_label_box: VBoxContainer = null
var _speed_btn: Button = null
## The right-side column hosting the wave/essence/health readouts, the tower palette, and the
## speed / start-wave controls — the old top status strip + bottom bar, consolidated.
var _right_column: PanelContainer = null
var _palette: TDTowerPalette = null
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

func setup(def: TDMapDef, deck: Array[CardDefinition]) -> void:
	_def = def
	_deck = deck
	# Re-entrant (used by Retry): tear down any prior run first.
	for child: Node in get_children():
		child.queue_free()
	_selected_speed = 1.0
	_overlay = null
	_overlay_layer = null
	_combat_log = null
	_quit_confirm = null
	_pause_overlay = null
	_right_column = null
	_audio = TDBattleAudioPresenter.new()

	MenuStyle.apply_black_background(self)

	_engine = TDEngine.new()
	_engine.setup(_def)

	# Build the layout first; it creates the TDField inside the content row (left of the right column).
	_build_hud()
	_field.attach(_engine)
	_field.tower_placed.connect(_on_board_changed)
	_field.tower_sold.connect(_on_board_changed)
	# Board actions the player takes with the MOUSE ON THE FIELD — placing, selling, flipping a
	# stance, a refused placement. None of them is a Button, so AudioMgr's global click hook never
	# sees them and they would otherwise be the only silent controls in the match.
	_field.tower_placed.connect(_audio.on_tower_placed)
	_field.tower_sold.connect(_audio.on_tower_sold)
	_field.tower_stance_toggled.connect(_audio.on_tower_stance_toggled)
	_field.placement_rejected.connect(_audio.on_placement_rejected)

	_connect_engine()
	_refresh_labels()
	_audio.on_match_started()
	if _combat_log != null:
		_combat_log.add_event("Match started — build your towers, then Start Wave.", "normal", "match")

## Hands the music back to the menu loop on the way out. The presenter starts the battle track but
## cannot stop it: it is a RefCounted with no tree notifications, so this controller is the one node
## that reliably learns the screen is gone — and this covers the exits that never produce a result
## (forfeit, the CyberGIRL popping the layer) as well as the ones that do. Mirrors
## CardBattleController._exit_tree; play_music() no-ops if the menu loop is already the track.
func _exit_tree() -> void:
	AudioMgr.play_music(&"menu")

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
	# The column folds to a slim slice (see CollapsiblePanel), handing the field its full width —
	# SPACE still starts waves while it is away. Its width clamp keeps writing the CONTENT's
	# minimum size, which the wrapper forwards while expanded.
	CollapsiblePanel.wrap(_right_column, false)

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

## Builds the right column: wave progress, essence + health, the game-speed button, the tower palette
## (card-art buttons), and a double-height Start Wave button — top to bottom.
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
	_wave_label.add_theme_font_size_override("font_size", UITouch.font_px(26))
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
	_base_label = _stat_label("♥ 0", TDPalette.VIBRANT_RED, 26)
	stats.add_child(_base_label)

	# 3. Game speed — above the tower spawn buttons, below the essence/health line.
	_speed_btn = Button.new()
	_speed_btn.text = "1x"
	MenuStyle.style_menu_button(_speed_btn, 20, 0, 44)
	_speed_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_speed_btn.custom_minimum_size.x = 0
	_speed_btn.pressed.connect(_on_toggle_speed)
	col.add_child(_speed_btn)

	# 4. Tower palette — the card-art roster widget. Arming an Icon routes straight to the play field.
	_palette = TDTowerPalette.new()
	_palette.setup(_deck)
	_palette.icon_armed.connect(func(card: CardDefinition) -> void: _field.set_selected_card(card))
	col.add_child(_palette)

	# 5. Start Wave — a double-height button. SPACEBAR is a hotkey for it (see _input), so the button
	# stacks "START WAVE" over a translucent-grey "SPACEBAR" hint. The labels are mouse-transparent
	# children so the button still takes the click; the green button frame stays from style_start_button.
	_start_btn = Button.new()
	_start_btn.text = ""
	MenuStyle.style_menu_button(_start_btn, 24, 0, 104)
	MenuStyle.style_start_button(_start_btn)
	_start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_btn.custom_minimum_size.x = 0
	_start_btn.pressed.connect(_on_start_wave)
	col.add_child(_start_btn)

	_start_label_box = VBoxContainer.new()
	_start_label_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_start_label_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_start_label_box.add_theme_constant_override("separation", 0)
	_start_label_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_start_btn.add_child(_start_label_box)
	_start_label_box.add_child(_start_line_label("START WAVE", 24, Color("#2ECC71"), 4))
	_start_label_box.add_child(_start_line_label("SPACEBAR", 15, Color(0.8, 0.8, 0.85, 0.9), 0))

	return panel

## A centered line of the Start Wave button's two-line label (the bright title and the translucent
## SPACEBAR hint share one builder).
func _start_line_label(text: String, font_size: int, color: Color, outline: int) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", UITouch.font_px(font_size))
	l.add_theme_color_override("font_color", color)
	if outline > 0:
		l.add_theme_constant_override("outline_size", outline)
		l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## Sizes the right column to a clamped fraction of the screen width; the field fills the rest.
func _update_right_column_width() -> void:
	if _right_column != null:
		_right_column.custom_minimum_size.x = clampf(size.x * RIGHT_COL_FRAC, RIGHT_COL_MIN, RIGHT_COL_MAX)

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
	# Audio. Connected here beside the HUD wiring, the way CardBattleController connects
	# BattleAudioPresenter beside BattleResultsPresenter — the visual half of hit_landed is TDField's.
	_engine.wave_changed.connect(_audio.on_wave_started)
	_engine.hit_landed.connect(_audio.on_hit_landed)
	_engine.creep_killed.connect(_audio.on_creep_killed)
	_engine.base_leaked.connect(_audio.on_base_leaked)
	_engine.tower_leveled.connect(_audio.on_tower_leveled)

func _process(_delta: float) -> void:
	if _engine == null or _start_btn == null:
		return
	_start_btn.disabled = not _engine.can_start_wave()
	# A Button doesn't dim its child controls, so dim the overlaid label stack to match the disabled
	# (no-wave-available) state.
	if _start_label_box != null:
		_start_label_box.modulate.a = 0.5 if _start_btn.disabled else 1.0
	_apply_time_scale()

## Drives the field's simulation speed each frame: 0x (frozen) whenever a blocking overlay is up —
## the pause menu, the quit-confirm dialog, or the end-of-match screen — otherwise the player's
## chosen 1x/2x/3x speed. This is what makes the pause menu actually pause the game.
func _apply_time_scale() -> void:
	if _field == null:
		return
	_field.time_scale = 0.0 if _is_blocked() else _selected_speed

## True while a blocking overlay (pause menu / quit-confirm / end-of-match) is up — the sim freezes
## and the SPACEBAR Start-Wave hotkey is suppressed.
func _is_blocked() -> bool:
	return _overlay != null \
		or (_pause_overlay != null and is_instance_valid(_pause_overlay)) \
		or (_quit_confirm != null and is_instance_valid(_quit_confirm) and _quit_confirm.visible)

## Keyboard hotkeys, handled in _input (ahead of focus traversal) so they fire no matter which widget
## holds focus:
##   * TAB always toggles the combat log and NEVER cycles UI focus — it is consumed unconditionally so
##     focus traversal never sees it, and only toggles when the player isn't typing in the chat box.
##   * SPACE is the Start Wave hotkey — suppressed while typing in the chat, while a blocking overlay
##     is up, or when no wave can currently be started.
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var keycode: int = (event as InputEventKey).keycode
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	var typing: bool = focus_owner is LineEdit or focus_owner is TextEdit
	if keycode == KEY_TAB:
		# Swallow TAB always (so it can't tab through the HUD); toggle the log unless typing.
		get_viewport().set_input_as_handled()
		if not typing and _combat_log != null:
			_combat_log.toggle_expanded()
		return
	if keycode != KEY_SPACE:
		return
	if typing:
		return  # let the combat-log chat type a space
	if _is_blocked():
		return  # let the pause / quit / end overlay own its own input
	# Reserve the space bar for the hotkey during live play so it never leaks to a focused palette
	# toggle; only actually launch when a wave can currently be started.
	get_viewport().set_input_as_handled()
	if _engine != null and _engine.can_start_wave():
		_on_start_wave()

func _refresh_labels() -> void:
	if _engine == null:
		return
	_essence_label.text = "⬡ %d" % _engine.essence
	_base_label.text = "♥ %d" % _engine.base_hp
	var total: int = _engine.total_waves()
	var shown: int = clampi(_engine.wave_index + 1, 0, total)
	_wave_label.text = "WAVE %d / %d" % [shown, total]
	if _palette != null:
		_palette.update_state(_engine.essence, _engine.placed_card_ids(), _engine.next_tower_cost())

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
	# ui_cancel rather than a raw KEY_ESCAPE, so a gamepad's B pauses exactly like Esc does.
	if not event.is_action_pressed(&"ui_cancel"):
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
		match_finished.emit(_def.id, won, _engine.compute_stars() if won else 0)
		return
	_confirm_quit()

## Pops the shared confirm dialog; confirming forfeits the level (a loss, zero stars).
func _confirm_quit() -> void:
	if _quit_confirm == null:
		_quit_confirm = StyledConfirmDialog.new()
		_quit_confirm.setup("Forfeit Level", "Are you sure you want to leave?\nYou'll forfeit this level.", "Forfeit", "Keep Playing")
		_quit_confirm.process_mode = Node.PROCESS_MODE_ALWAYS
		_quit_confirm.confirmed.connect(func() -> void: match_finished.emit(_def.id, false, 0))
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
	_audio.on_match_ended(true)
	_show_overlay(true, _engine.compute_stars())

func _on_level_lost() -> void:
	if _combat_log != null:
		_combat_log.add_event("DEFEAT — the base fell.", "error", "result")
	_audio.on_match_ended(false)
	_show_overlay(false, 0)

func _show_overlay(won: bool, stars: int) -> void:
	if _overlay != null:
		return
	if _field != null:
		_field.set_selected_card(null)
	var overlay := MatchResultOverlay.new()
	add_child(overlay)
	overlay.setup(won, _result_opts(won, stars))
	overlay.retry_requested.connect(_on_retry)
	overlay.continue_requested.connect(func() -> void: match_finished.emit(_def.id, won, stars))
	_overlay = overlay

## This level's numbers, laid into the shared end-of-match screen's three columns: what happened
## (review), what was at stake (spoils), and what the run banked (rewards). See
## `shared/ui/match_result_overlay.gd`.
func _result_opts(won: bool, stars: int) -> Dictionary:
	var total: int = _engine.total_waves()
	var reached: int = clampi(_engine.wave_index + 1, 0, total)
	var opts: Dictionary = {
		"context": TEXT_CONTEXT,
		"subtitle": "%s — %d / %d waves" % [_level_name(), reached, total],
		"stars_text": TDFormat.stars_text(stars),
		"review_headings": ["STAT", "RESULT"],
		"review_rows": [
			["Waves Survived", "%d / %d" % [reached, total]],
			["Enemies Killed", str(_engine.kills)],
			["Base HP Left", str(maxi(_engine.base_hp, 0))],
			["Towers Standing", str(_engine.towers.size())],
			["Essence Unspent", str(_engine.essence)],
		],
		# The star row is this layer's trophy, so it is the one display-sized thing on the screen
		# besides the result word.
		"spoils_lines": [{
			"text": TDFormat.stars_text(stars) if won else "The base fell before the last wave.",
			"color": MatchResultOverlay.STAR_COLOR if won else MatchResultOverlay.LOSE_COLOR,
			"base_px": 96 if won else MatchResultOverlay.SUBTITLE_PX,
		}],
	}
	if won:
		opts["reward_lines"] = [
			{"text": "Level cleared", "color": MatchResultOverlay.WIN_COLOR},
			"%d of 3 stars banked" % stars,
		]
	else:
		opts["rewards_empty"] = "Clear the level to bank its stars."
	return opts

## The level's display name for the result subtitle, falling back to its id.
func _level_name() -> String:
	if _def == null:
		return "Level"
	return _def.display_name if _def.display_name != "" else String(_def.id)

func _on_retry() -> void:
	# Persist a win before retrying so progress isn't lost, then rebuild the match.
	if _engine != null and _engine.won:
		match_finished.emit(_def.id, true, _engine.compute_stars())
		return
	setup(_def, _deck)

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

## The HUD strip's readouts (wave / essence / base HP). STAT role: outlined over the live field,
## floor-clamped, short-window compensated, and themeable through the Unified Theme Editor's
## "Icons TD — In-Match" page. `font_size` stays the authored per-readout size.
func _stat_label(text: String, color: Color, font_size: int = 30) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UITextStandard.attach(l, UITextStandard.Role.STAT, {
		"base_size": font_size, "color": color, "context": TEXT_CONTEXT,
	})
	return l
