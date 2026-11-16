## Wires the TD engine, field, palette and shared match UI.
## The field advances simulation; blocking overlays freeze it. A run settles before
## results are shown, and Continue/Retry handle navigation after that settlement.
class_name TDBattleController
extends PanelContainer

const ResultOverlay = preload("res://icons_td/scripts/ui/td_result_overlay.gd")
const BattleCheats = preload("res://icons_td/scripts/dev/td_battle_cheats.gd")
const TDParticlePreview = preload("res://icons_td/scripts/ui/td_particle_tower_preview.gd")

## Theme context for this screen's text roles (Unified Theme Editor → "Icons TD — In-Match").
const TEXT_CONTEXT: StringName = &"td_play"
const START_WAVE_ACTION: StringName = &"td_start_wave"
const SPECIAL_ACTIONS: Array[StringName] = [&"td_special_1", &"td_special_2", &"td_special_3", &"td_special_4"]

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
var _right_content: VBoxContainer = null
var _right_wrapper: CollapsiblePanel = null
var _compact_hud := false
var _palette: TDTowerPalette = null
## Player-chosen play speed (1x / 2x / 3x). The pause menu freezes the sim to 0x without changing it.
var _selected_speed: float = 1.0
const DirectionNavigation = preload("res://shared/util/action_navigation.gd")
const InputGuard = preload("res://shared/util/gameplay_input_guard.gd")
var _navigation := DirectionNavigation.new()
var _cancel_target: Button
var _input_suspended: bool = false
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
var _run_session: TDRunSession = null
var _settlement: Dictionary = {}
var _tower_actions: HBoxContainer = null
var _system_pause_pending := false
var _base_effects_label: Label = null
var _navigation_requested: bool = false
var _unsaved_confirm: StyledConfirmDialog = null

func setup(def: TDMapDef, deck: Array[CardDefinition], run_session: TDRunSession = null) -> void:
	_def = def
	_deck = deck
	for card: CardDefinition in _deck:
		if card != null and card.season == Constants.Season.MOD and run_session != null:
			run_session.mark_modded()
	_run_session = run_session
	_settlement = {}
	_navigation_requested = false
	_unsaved_confirm = null
	# Re-entrant (used by Retry): tear down any prior run first.
	for child: Node in get_children():
		child.process_mode = Node.PROCESS_MODE_DISABLED
		if child is CanvasItem:
			(child as CanvasItem).hide()
		child.queue_free()
	_selected_speed = 1.0
	_overlay = null
	_overlay_layer = null
	_combat_log = null
	_quit_confirm = null
	_pause_overlay = null
	_right_column = null
	_right_wrapper = null
	_compact_hud = false
	_audio = TDBattleAudioPresenter.new()

	MenuStyle.apply_black_background(self)

	_engine = TDEngine.new()
	_engine.setup(_def, _deck)

	# Build the layout first; it creates the TDField inside the content row (left of the right column).
	_build_hud()
	if not MiniGameSettings.controls_changed.is_connected(_on_controls_changed):
		MiniGameSettings.controls_changed.connect(_on_controls_changed)
	_refresh_control_hints()
	_field.attach(_engine)
	_field.selection_changed.connect(_palette.set_selected_card)
	_field.selected_tower_changed.connect(func(tower: TDTower) -> void:
		_tower_actions.visible = tower != null
		var sell: Button = _tower_actions.get_child(1) as Button
		sell.disabled = tower == null or tower.is_support
		sell.tooltip_text = "Temporary support cannot be sold." if tower != null and tower.is_support else "")
	_field.tower_placed.connect(_on_board_changed)
	_field.tower_sold.connect(_on_board_changed)
	# Board actions the player takes with the MOUSE ON THE FIELD — placing, selling, flipping a
	# stance, a refused placement. None of them is a Button, so AudioMgr's global click hook never
	# sees them and they would otherwise be the only silent controls in the match.
	_field.tower_deployed.connect(_audio.on_tower_placed)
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
	_combat_log.extra_command_help = BattleCheats.HELP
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
	_right_wrapper = CollapsiblePanel.wrap(_right_column, false)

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
	_right_content = col
	col.add_theme_constant_override("separation", 10)
	var hud_scroll := ScrollContainer.new()
	hud_scroll.name = "HUDScroll"
	hud_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	hud_scroll.follow_focus = true
	hud_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(hud_scroll)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hud_scroll.add_child(col)

	# 1. Wave progress.
	_wave_label = _stat_label("WAVE - / -", Color.WHITE, 26)
	_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_wave_label)

	# 2. Essence + Health.
	var stats: HBoxContainer = HBoxContainer.new()
	stats.alignment = BoxContainer.ALIGNMENT_CENTER
	stats.add_theme_constant_override("separation", 8)
	col.add_child(stats)
	_essence_label = _stat_label("⬡ 0", Color("#9CE0FF"), 26)
	stats.add_child(_essence_label)
	_base_label = _stat_label("♥ 0", TDPalette.VIBRANT_RED, 26)
	stats.add_child(_base_label)
	_base_effects_label = Label.new()
	_base_effects_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_base_effects_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITextStandard.attach(_base_effects_label, UITextStandard.Role.CAPTION, {"context": TEXT_CONTEXT})
	var effect_area := Control.new()
	effect_area.name = "BaseEffectsArea"
	effect_area.custom_minimum_size.y = 48
	effect_area.clip_contents = true
	col.add_child(effect_area)
	effect_area.add_child(_base_effects_label)
	_base_effects_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_base_effects_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	# 3. Game speed — above the tower spawn buttons, below the essence/health line.
	_speed_btn = Button.new()
	_speed_btn.text = "1x"
	MenuStyle.style_menu_button(_speed_btn, 18, 0, 56)
	_speed_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_speed_btn.custom_minimum_size.x = 0
	_speed_btn.pressed.connect(_on_toggle_speed)
	col.add_child(_speed_btn)

	# 4. Tower palette — the card-art roster widget. Arming an Icon routes straight to the play field.
	_palette = TDTowerPalette.new()
	# HUDScroll owns vertical scrolling. A nested scrolling palette otherwise
	# reports zero minimum height inside its unconstrained VBox and hides every card.
	_palette.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_palette.setup(_deck)
	_palette.icon_armed.connect(func(card: CardDefinition) -> void: _field.set_selected_card(card))
	col.add_child(_palette)
	_tower_actions = HBoxContainer.new()
	_tower_actions.visible = false
	col.add_child(_tower_actions)
	for action: String in ["Switch Stance", "Sell Tower"]:
		var button := Button.new()
		button.text = action
		MenuStyle.style_menu_button(button, 14, 0, 44)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_tower_actions.add_child(button)
		if action == "Switch Stance":
			button.pressed.connect(func() -> void: _field.toggle_selected_tower_stance())
		else:
			button.pressed.connect(func() -> void: _field.sell_selected_tower())

	_cancel_target = Button.new()
	_cancel_target.text = "Cancel Target"
	_cancel_target.custom_minimum_size.y = 44
	_cancel_target.visible = false
	_cancel_target.pressed.connect(func() -> void: _field.cancel_selection())
	col.add_child(_cancel_target)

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
	_start_label_box.add_child(_start_line_label("SPACE", 15, Color(0.8, 0.8, 0.85, 0.9), 0))

	return panel

## A centered line of the Start Wave button's two-line label (the bright title and the translucent
## SPACEBAR hint share one builder).
func _start_line_label(text: String, font_size: int, color: Color, outline: int) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	var authored := UIThemeMgr.get_text_style(TEXT_CONTEXT, &"text_stat")
	if authored != null and authored.font_size > 0: l.add_theme_font_size_override("font_size",authored.font_size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_constant_override("outline_size", outline)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## Sizes the right column to a clamped fraction of the screen width; the field fills the rest.
func _update_right_column_width() -> void:
	if _right_column != null:
		var usable_width := minf(size.x, get_viewport_rect().size.x)
		_right_column.custom_minimum_size.x = minf(maxf(192, usable_width - 64), clampf(usable_width * RIGHT_COL_FRAC, RIGHT_COL_MIN, RIGHT_COL_MAX))
		var compact := usable_width < 600
		if compact != _compact_hud and is_instance_valid(_right_wrapper):
			_compact_hud = compact
			_right_wrapper.set_collapsed(compact)
	if _start_btn != null:
		_start_btn.custom_minimum_size.y = 96.0 if size.y < 720.0 else 104.0
	if _right_content != null:
		_right_content.add_theme_constant_override("separation", 8 if size.y < 720.0 else 16)

# ---------------------------------------------------------------------------
# Engine wiring
# ---------------------------------------------------------------------------

func _connect_engine() -> void:
	_engine.essence_changed.connect(func(_v: int) -> void: _refresh_labels())
	_engine.base_hp_changed.connect(func(_v: int) -> void: _refresh_labels())
	_engine.wave_changed.connect(func(index: int, _total: int) -> void:
		_refresh_labels()
		if _run_session != null: _run_session.record_wave(index + 1))
	_engine.towers_changed.connect(_refresh_labels)
	_engine.tower_leveled.connect(func(_position: Vector2, level: int) -> void:
		if _run_session != null: _run_session.record_tower_level(level))
	_engine.specials_changed.connect(_refresh_labels)
	_engine.special_cast.connect(func(info: Dictionary) -> void:
		_refresh_labels()
		_on_status(str(info.get("description", "Special cast"))))
	_engine.special_cast.connect(_audio.on_special_cast)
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
	var blocked: bool = _is_blocked()
	if blocked and not _input_suspended:
		_navigation.reset()
		_field.suspend_input()
	_input_suspended = blocked
	if not blocked:
		var direction: Vector2i = _navigation.step(_delta)
		if direction != Vector2i.ZERO: _field.move_controller_cursor(direction)
	if _cancel_target != null: _cancel_target.visible = _field.selected_card != null
	if _tower_actions != null and _tower_actions.visible:
		var selected: TDTower = _field.get_selected_tower()
		var stance_button := _tower_actions.get_child(0) as Button
		var locked := selected != null and selected.stance_switch_remaining > 0.000001
		stance_button.disabled = blocked or locked
		stance_button.text = "Stance %.1fs" % selected.stance_switch_remaining if locked else "Switch Stance"
	_start_btn.disabled = not _engine.can_start_wave() or blocked
	_palette.update_state(_engine.essence, _engine.placed_card_ids(), _engine.next_tower_cost(), _engine)
	var bonus: int = _engine.early_wave_bonus()
	(_start_label_box.get_child(0) as Label).text = "SEND NEXT WAVE" if bonus > 0 else "START WAVE"
	var wave_key: String = MiniGameSettings.get_key_label(&"td", START_WAVE_ACTION)
	(_start_label_box.get_child(1) as Label).text = "%s · +%d ESSENCE" % [wave_key, bonus] if bonus > 0 else wave_key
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
	return _system_pause_pending or InputGuard.blocked(self) or _overlay != null \
		or (_pause_overlay != null and is_instance_valid(_pause_overlay)) \
		or (_quit_confirm != null and is_instance_valid(_quit_confirm) and _quit_confirm.visible)

## The namespaced actions start a wave and arm Specials during live play. Text fields and modal overlays keep their input;
## Tab remains keyboard focus traversal for palette, tower actions and dialog buttons.
func _input(event: InputEvent) -> void:
	if _is_blocked() or _engine == null or _engine.game_over: return
	if event is InputEventKey and (not event.pressed or event.echo or event.ctrl_pressed or event.alt_pressed or event.meta_pressed): return
	if event.is_action_pressed(&"td_pause"):
		_show_pause_overlay()
	elif event.is_action_pressed(&"td_cancel"):
		if not _field.cancel_selection(): _show_pause_overlay()
	elif event.is_action_pressed(&"td_select"):
		_field.confirm_controller_cursor()
	elif event.is_action_pressed(&"td_inspect"):
		_field.inspect_controller_cursor()
	elif event.is_action_pressed(&"td_stance"):
		_field.toggle_selected_tower_stance()
	elif event.is_action_pressed(&"td_sell"):
		_field.sell_selected_tower()
	elif event.is_action_pressed(&"td_next_card"):
		_palette.cycle_card(1)
	elif event.is_action_pressed(&"td_previous_card"):
		_palette.cycle_card(-1)
	elif event.is_action_pressed(START_WAVE_ACTION):
		if _engine.can_start_wave(): _on_start_wave()
	else:
		for index: int in SPECIAL_ACTIONS.size():
			if event.is_action_pressed(SPECIAL_ACTIONS[index]):
				_palette.arm_special(index)
				get_viewport().set_input_as_handled()
				return
		for action: StringName in [&"ui_left", &"ui_right", &"ui_up", &"ui_down"]:
			if event.is_action(action):
				get_viewport().set_input_as_handled()
				return
		return
	get_viewport().set_input_as_handled()

func _on_controls_changed(game: StringName, _action: StringName) -> void:
	if game == &"td":
		_refresh_control_hints()

func _refresh_control_hints() -> void:
	if _start_label_box == null or _start_label_box.get_child_count() < 2:
		return
	(_start_label_box.get_child(1) as Label).text = MiniGameSettings.get_key_label(&"td", START_WAVE_ACTION)

func _refresh_labels() -> void:
	if _engine == null:
		return
	_essence_label.text = "⬡ %d" % _engine.essence
	_base_label.text = "♥ %d" % _engine.base_hp
	var base: Dictionary = _engine.get_base_status()
	var effects: PackedStringArray = []
	if int(base.get("shield", 0)) > 0:
		effects.append("Shield %d" % int(base.shield))
	if int(base.get("overheal", 0)) > 0:
		effects.append("Overheal %d" % int(base.overheal))
	if float(base.get("collection_multiplier", 1.0)) > 1.0:
		effects.append("Essence +%d%%" % roundi((float(base.collection_multiplier) - 1.0) * 100.0))
	if float(base.get("resist", 0.0)) > 0.0:
		effects.append("Leak resistance active")
	if float(base.get("dodge", 0.0)) > 0.0:
		effects.append("Leak dodge active")
	_base_effects_label.text = " · ".join(effects)
	_base_effects_label.tooltip_text = _base_effects_label.text
	_wave_label.text = _engine.wave_label()
	if _palette != null:
		_palette.update_state(_engine.essence, _engine.placed_card_ids(), _engine.next_tower_cost(), _engine)

func _on_status(text: String) -> void:
	# Mirror every engine status line into the combat log so the match has a timestamped event trail.
	# (The old on-screen status strip — and its "Wave cleared" text, duplicated here — is gone.)
	if _combat_log != null and not text.strip_edges().is_empty():
		_combat_log.add_event(text, "combat", "status")

func _on_board_changed() -> void:
	_refresh_labels()

func _on_start_wave() -> void:
	if not _is_blocked(): _engine.start_next_wave()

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
	if _overlay != null or (_quit_confirm != null and _quit_confirm.visible):
		return
	if _pause_overlay != null and is_instance_valid(_pause_overlay):
		return
	get_viewport().set_input_as_handled()
	_show_pause_overlay()

## Builds and shows the shared pause overlay for the Icons TD play context. While it is up,
## _apply_time_scale() freezes the simulation to 0x (a real pause); Resume restores the chosen speed.
## Quit forfeits the level through the same confirm dialog the X button uses.
func _show_pause_overlay() -> void:
	_system_pause_pending = false
	if not is_inside_tree(): return
	if _pause_overlay != null and is_instance_valid(_pause_overlay): return
	_navigation.reset()
	if _field != null: _field.suspend_input()
	var overlay := PauseOverlay.new()
	overlay.setup(&"td_play", "Forfeit Level", true, &"icons_td", _particle_icon_cards,
		Callable(), _make_particle_tower_preview)
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	overlay.resumed.connect(func() -> void: _pause_overlay = null)
	overlay.quit_requested.connect(func() -> void:
		_pause_overlay = null
		_confirm_quit()
	)
	add_child(overlay)
	_pause_overlay = overlay

## The particle browser is an authoring catalogue, not the current four-card loadout: every loaded
## Icon can be inspected as the same square portrait TD deploys on the field.
func _particle_icon_cards() -> Array:
	return CardDatabase.get_all_cards().filter(func(card: CardDefinition) -> bool:
		return card.card_class == Constants.CardClass.ICON)

func _make_particle_tower_preview(definition: CardDefinition) -> Control:
	return TDParticlePreview.new().setup(definition)

## The combat-log Exit (X). Once the end-of-match overlay is up there is nothing to forfeit, so it
## leaves straight away with the decided result; otherwise it asks before abandoning the level.
func _on_exit_requested() -> void:
	if _overlay != null:
		_leave_result()
		return
	_confirm_quit()

## Pops the shared confirm dialog; confirming forfeits the level (a loss, zero stars).
func _confirm_quit() -> void:
	if _quit_confirm == null:
		_quit_confirm = StyledConfirmDialog.new()
		_quit_confirm.setup("Forfeit Level", "Are you sure you want to leave?\nYou'll forfeit this level.", "Forfeit", "Keep Playing")
		_quit_confirm.process_mode = Node.PROCESS_MODE_ALWAYS
		_quit_confirm.confirmed.connect(func() -> void:
			_engine.forfeit()
			_leave_result())
		add_child(_quit_confirm)
	_quit_confirm.popup()

## Shared profile commands run in DevCheats; battle mutations use the TD test adapter.
func _on_combat_log_command(command: String) -> void:
	for entry: Dictionary in BattleCheats.run(command, self):
		_combat_log.add_event(str(entry.text), "warning" if entry.level == "error" else "keywords", "dev")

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
	if _overlay != null or not _engine.game_over:
		return
	_settle_result(won, stars)
	if _field != null:
		_field.set_selected_card(null)
	var overlay := ResultOverlay.new()
	add_child(overlay)
	overlay.setup(won, _result_opts(won, stars))
	if won and not _def.endless and bool(_settlement.get("saved", false)) and bool(_settlement.get("qualified", false)):
		overlay.configure_spoils(_run_session.get_provenance(), _def.tier)
	overlay.retry_requested.connect(_on_retry)
	overlay.continue_requested.connect(_leave_result)
	if _has_unsaved_result():
		overlay.add_action("Retry Save", false).pressed.connect(_retry_result_save)
	_overlay = overlay
	_apply_time_scale()

func _settle_result(won: bool, stars: int) -> void:
	_settlement = _run_session.settle(won, stars, _engine.get_run_summary()) if _run_session != null \
		else {"saved": false, "qualified": false, "reason": "Practice run — no Campaign progress."}

func _has_unsaved_result() -> bool:
	return bool(_settlement.get("qualified", false)) and not bool(_settlement.get("saved", false))

func _retry_result_save() -> void:
	if _overlay != null:
		_overlay.hide()
		_overlay.process_mode = Node.PROCESS_MODE_DISABLED
		_overlay.queue_free()
		_overlay = null
	_show_overlay(_engine.won, _engine.compute_stars())

func _leave_result() -> void:
	if _navigation_requested:
		return
	_navigate_after_result(_emit_result_once)

func _emit_result_once() -> void:
	if _navigation_requested:
		return
	_navigation_requested = true
	match_finished.emit(_def.id, _engine.won, _engine.compute_stars())

func _navigate_after_result(action: Callable) -> void:
	if not _has_unsaved_result():
		action.call()
		return
	if is_instance_valid(_unsaved_confirm) and _unsaved_confirm.visible:
		return
	var confirm := StyledConfirmDialog.new()
	_unsaved_confirm = confirm
	confirm.setup("Result not saved", "Your Campaign progress could not be saved. Leave without saving?", "Leave Unsaved", "Keep Result")
	confirm.confirmed.connect(action)
	confirm.confirmed.connect(confirm.queue_free, CONNECT_ONE_SHOT)
	confirm.canceled.connect(confirm.queue_free, CONNECT_ONE_SHOT)
	add_child(confirm)
	confirm.popup()

## This level's numbers, laid into the shared end-of-match screen's three columns: what happened
## (review), what was at stake (spoils), and what the run banked (rewards). See
## `shared/ui/match_result_overlay.gd`.
func _result_opts(won: bool, stars: int) -> Dictionary:
	var total: int = _engine.total_waves()
	var reached: int = maxi(0, _engine.wave_index + 1)
	var progress: String = "Wave %d · Endless" % reached if _def.endless else "%d / %d waves" % [reached, total]
	var opts: Dictionary = {
		"context": TEXT_CONTEXT,
		"tabbed": true,
		"subtitle": "%s — %s" % [_level_name(), progress],
		"stars_text": TDFormat.stars_text(stars),
		"review_headings": ["STAT", "RESULT"],
		"review_rows": [
			["Waves Cleared", str(_engine.get_run_summary().cleared_waves)],
			["Wave Reached", str(reached)],
			["Enemies Killed", str(_engine.kills)],
			["Base HP Left", str(maxi(_engine.base_hp, 0))],
			["Towers Standing", str(_engine.towers.size())],
			["Essence Unspent", str(_engine.essence)],
		],
		# The star row is this layer's trophy, so it is the one display-sized thing on the screen
		# besides the result word.
		"spoils_lines": [{
			"text": TDFormat.stars_text(stars) if won else ("Endless run finished." if _def.endless else "The base fell before the last wave."),
			"color": MatchResultOverlay.STAR_COLOR if won else MatchResultOverlay.LOSE_COLOR,
			"base_px": 96 if won else MatchResultOverlay.SUBTITLE_PX,
		}],
	}
	if _has_unsaved_result():
		opts["reward_lines"] = ["Progress not saved", str(_settlement.get("reason", "Please try saving again."))]
	elif not bool(_settlement.get("qualified", false)):
		opts["rewards_empty"] = str(_settlement.get("reason", "This run does not grant Campaign progress."))
	elif _def.endless:
		opts["reward_lines"] = ["Endless record saved", "Best wave: %d" % IconsTDSaveManager.get_stat("endless_best_wave")]
	elif won:
		opts["reward_lines"] = [
			{"text": "Level cleared", "color": MatchResultOverlay.WIN_COLOR},
			"%d of 3 stars banked" % stars,
			"%d %s wins" % [IconsTDSaveManager.get_campaign_wins(_def.id), RarityBadge.get_rarity_display_name(_def.tier)],
		]
	else:
		opts["rewards_empty"] = "Campaign attempt saved. Clear the level to earn stars."
	return opts

## The level's display name for the result subtitle, falling back to its id.
func _level_name() -> String:
	if _def == null:
		return "Level"
	return _def.display_name if _def.display_name != "" else String(_def.id)

func _on_retry() -> void:
	if _engine == null or not _engine.game_over or _navigation_requested:
		return
	_navigate_after_result(func() -> void:
		setup(_def, _deck, _run_session.retry() if _run_session != null else null))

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
	# UI36 HUD uses actual allocated canvas units, without 1080p compensation twice.
	l.add_theme_font_size_override("font_size", font_size)
	var authored := UIThemeMgr.get_text_style(TEXT_CONTEXT, &"text_stat")
	if authored != null and authored.font_size > 0: l.add_theme_font_size_override("font_size",authored.font_size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_inside_tree() and _engine != null and not _is_blocked():
		# Focus can leave during scene-tree entry. Freeze now and mount after child setup.
		_system_pause_pending = true
		_apply_time_scale()
		_show_pause_overlay.call_deferred()
