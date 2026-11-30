## IAMatchController — the Icon Arena match: a nested SubViewport (own_world_3d) holding the 3D arena
## (IAWorld + IATPSCameraRig), with a 2D HUD drawn over it (crosshair, health + shield bars read from
## the player's card values, ammo readout, a mode/event log line). ESC toggles an in-match pause menu
## (the arena_play theme context); only its Exit button (or ESC at an end screen) actually leaves.
##
## Mirrors EIMatchController's contract: setup(config), match_finished(map_id, won) signal, and
## handle_back() (the CyberGIRL / menu route ESC through it). The scene tree is built in code, so
## ia_match.tscn is just a bare Control with this script attached.
class_name IAMatchController
extends Control

## Theme context for this screen's text roles (Unified Theme Editor → "Icon Arena — In-Match").
const TEXT_CONTEXT: StringName = &"arena_play"

signal setup_failed(reason: String)

const WeaponVisual = preload("res://icon_arena/scripts/render/ia_weapon_visual.gd")

var _view_weapon: Node3D
var _view_spell_fallback: Node3D
var _view_weapon_source: IAWeapon
var _presenter: Node

signal match_finished(map_id: StringName, won: bool)

## Clearance kept between the bottom-anchored HUD clusters and the screen edge so multi-line readouts
## (the two-line ammo label, the stacked health/shield bars) never spill off the bottom of the screen.
const HUD_SAFE_BOTTOM: float = 32.0


var config: Dictionary = {}
var map: IAMapDef = null
var _mode_id: StringName = &"deathmatch"

var _vp_container: SubViewportContainer = null
var _vp: SubViewport = null
var _world: IAWorld = null
var _rig: IATPSCameraRig = null
var _player_input: IAPlayerInput = null

var _hud: Control = null
var _crosshair: Control = null
var _identity
var _weapon_row: HBoxContainer
var _weapon_icon: TextureRect
var _weapon_icon_type := -1
var _health_cluster: VBoxContainer
var _health_bar: ProgressBar = null
var _shield_bar: ProgressBar = null
var _health_value: Label
var _shield_value: Label
var _score_scroll: ScrollContainer
var _ammo_label: Label = null
var _log_label: Label = null
var _mode_label: Label = null

var _touch: Control = null
var _finished_emitted: bool = false
var _run: Dictionary = {}
var _settlement: Dictionary = {}
var _pause_overlay: Control = null
var _end_overlay: Control = null
var _ended: bool = false
var _ended_won: bool = false

## Camera perspective (third- vs first-person), flipped from the pause-menu Perspective toggle.
var _view_mode: IATPSCameraRig.ViewMode = IATPSCameraRig.ViewMode.THIRD_PERSON
## The hold-TAB scoreboard overlay while a key is held; null otherwise.
var _scoreboard: Control = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_viewport()
	_build_hud()


func _build_viewport() -> void:
	_vp_container = SubViewportContainer.new()
	_vp_container.stretch = true
	_vp_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vp_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_vp_container)

	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.handle_input_locally = false
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp_container.add_child(_vp)


## Called by IAMainController after instantiation (mirrors EI's setup contract).
static func admission_error(cfg: Dictionary) -> String:
	if not ProfileMgr.has_profile(): return "Choose a profile before starting."
	var roster := IconArenaSaveManager.resolve_roster()
	if roster.is_empty(): return "Choose an owned Season 25 Icon in Squad Roster before starting."
	var id := StringName(cfg.get("operative_id", roster[0].id))
	if not roster.any(func(card: CardDefinition) -> bool: return card.id == id): return "The selected operative is no longer in your roster."
	if IAMapLibrary.get_map_def(StringName(cfg.get("map_id", IAMapLibrary.PROVING_GROUND_ID))) == null: return "The selected map is no longer available."
	if StringName(cfg.get("mode_id", &"deathmatch")) not in IAModeRegistry.mode_ids(): return "The selected mode is no longer available."
	return ""

func setup(cfg: Dictionary) -> void:
	var reason := admission_error(cfg)
	if reason != "":
		setup_failed.emit(reason)
		return
	config = cfg
	_view_mode = IATPSCameraRig.ViewMode.FIRST_PERSON if int(cfg.get("view_mode", 0)) == 1 else IATPSCameraRig.ViewMode.THIRD_PERSON
	map = IAMapLibrary.get_map_def(StringName(cfg.get("map_id", IAMapLibrary.PROVING_GROUND_ID)))
	if map == null:
		map = IAMapLibrary.default_map()
	_mode_id = StringName(cfg.get("mode_id", map.default_mode if map != null else &"deathmatch"))

	_run = IconArenaSaveManager.begin_run(_map_id_value(), _mode_id != &"deathmatch" or _map_id_value() != IAMapLibrary.PROVING_GROUND_ID)

	if IconArenaSaveManager.resolve_roster().is_empty():
		_set_log("No eligible Icons rostered — choose fighters in the roster before playing.")
		return

	# Build the 3D world + camera in the SubViewport.
	_world = IAWorld.new()
	_vp.add_child(_world)
	var game_mode: IAGameMode = IAModeRegistry.make(_mode_id)
	_presenter = preload("res://icon_arena/scripts/render/ia_battle_presenter.gd").new()
	add_child(_presenter)
	_presenter.bind_world(_world)
	_world.build(map, _resolve_player_card(), _resolve_dummy_cards(), game_mode)
	_world.match_ended.connect(_on_match_ended)
	_world.pawn_respawned.connect(_on_pawn_respawned)
	load("res://shared/util/mini_game_renderer_settings.gd").attach(_world, _vp, &"arena")

	_rig = IATPSCameraRig.new()
	_world.add_child(_rig)
	# Never let the over-the-shoulder boom collapse onto the player's own collider (that would hide the
	# operative entirely — the "no character in third-person" bug).
	if _world.player_pawn != null:
		_rig.exclude_body(_world.player_pawn)

	# Wire player input to the player pawn + camera.
	_player_input = IAPlayerInput.new()
	add_child(_player_input)
	_player_input.setup(_world.player_pawn, _rig)
	_player_input.set_active(true)
	_apply_view_mode()
	_rig.follow(_world.player_pawn.global_position, 1.0)
	_touch = load("res://shared/ui/gameplay_touch_controls.gd").new()
	_touch.responsive_labels = true
	_touch.overlay_toggle = true
	_touch.gui_exclusion = func(_point: Vector2) -> bool:
		return is_instance_valid(_scoreboard)
	add_child(_touch)
	_touch.setup([&"arena_move_left", &"arena_move_right", &"arena_move_forward", &"arena_move_backward"], {
		&"arena_fire": "Fire", &"arena_jump": "Jump", &"arena_ability": "Swap",
		&"arena_roll": "Roll", &"arena_sprint": "Sprint", &"arena_crouch": "Crouch",
		&"arena_pause": "Pause", &"arena_scoreboard": "Scores",
		&"arena_zoom": "Zoom", &"arena_zoom_in": "Zoom +", &"arena_zoom_out": "Zoom −",
	}, [&"arena_look_left", &"arena_look_right", &"arena_look_up", &"arena_look_down"])

	resized.connect(_layout_device_hud)
	_layout_device_hud()

	if _world.player_pawn != null:
		_world.player_pawn.shot_started.connect(func(weapon: IAWeapon) -> void: _on_player_fired(Vector3.ZERO,Vector3.ZERO,weapon))

	_presenter.start_match()
	_set_log("%s — deploy!" % game_mode.display_name())
	_refresh_hud()


## Resolve the admitted operative from the current owned roster.
func _resolve_player_card() -> CardDefinition:
	var roster: Array[CardDefinition] = IconArenaSaveManager.resolve_roster()
	for card: CardDefinition in roster:
		if card.id == StringName(config.get("operative_id", roster[0].id)): return card
	return null

func _resolve_dummy_cards() -> Array:
	return IconUnitProfile.icon_cards([Constants.Season.S25])


# ---------------------------------------------------------------------------
# HUD
# ---------------------------------------------------------------------------

func _build_hud() -> void:
	_hud = Control.new()
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_hud)

	_build_crosshair()

	# Top-left: mode + a one-line event log.
	var top := VBoxContainer.new()
	top.position = Vector2(20.0, 16.0)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(top)
	_mode_label = _hud_label(22, Color(0.85, 0.95, 0.7))
	top.add_child(_mode_label)
	_log_label = _hud_label(16, Color(0.8, 0.84, 0.9))
	top.add_child(_log_label)

	# Vitals retain a quarter-canvas footprint, independent of touch controls.
	_health_cluster = VBoxContainer.new()
	_health_cluster.name = "Vitals"
	_health_cluster.add_theme_constant_override("separation", 8)
	_health_cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_identity = preload("res://shared/ui/hud_identity.gd").new()
	_identity.setup(TEXT_CONTEXT)
	_hud.add_child(_identity)
	var pic := ProfileMgr.get_profile_picture()
	_identity.set_identity(ProfileMgr.get_picture_source_texture(pic) if pic != &"" else null,ProfileMgr.get_username(),ProfileMgr.get_picture_focus(pic))
	_identity.details.add_child(_health_cluster)
	_shield_bar = _make_bar(Color(0.3, 0.55, 0.95))
	_health_cluster.add_child(_shield_bar)
	_shield_value = _bar_value(_shield_bar, "SHIELD")
	_health_bar = _make_bar(Color(0.85, 0.25, 0.25))
	_health_cluster.add_child(_health_bar)
	_health_value = _bar_value(_health_bar, "HEALTH")

	# Bottom-right: ammo readout (weapon name + ammo on two lines). Pinned to the bottom-right corner and
	# grown UP/LEFT from the safe margin so the second line is never clipped off the bottom.
	_ammo_label = _hud_label(28, Color(0.95, 0.92, 0.7))
	_ammo_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ammo_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ammo_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_weapon_row = HBoxContainer.new()
	_weapon_row.add_theme_constant_override("separation",12)
	_weapon_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_weapon_row)
	var frame := PanelContainer.new()
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	frame.custom_minimum_size = Vector2(60,60)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var backing := StyleBoxFlat.new()
	backing.bg_color = Color(0.04,0.05,0.08,0.92)
	backing.set_content_margin_all(8)
	frame.add_theme_stylebox_override("panel",backing)
	_weapon_row.add_child(frame)
	_weapon_icon = TextureRect.new()
	var glyph_material := ShaderMaterial.new()
	glyph_material.shader = preload("res://shared/ui/hud_glyph.gdshader")
	_weapon_icon.material = glyph_material
	_weapon_icon.custom_minimum_size = Vector2(44,44)
	_weapon_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_weapon_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_weapon_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_weapon_icon)
	_weapon_row.add_child(_ammo_label)



func _bar_value(bar: ProgressBar, title: String) -> Label:
	var value := _hud_label(22, Color.WHITE, title)
	value.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(value)
	return value


func _layout_device_hud() -> void:
	if _health_cluster == null or _ammo_label == null: return
	var width := size.x * 0.25
	var height := maxf(32.0, _health_value.get_theme_font("font").get_height(_health_value.get_theme_font_size("font_size")) + 8.0)
	for bar: ProgressBar in [_shield_bar, _health_bar]:
		bar.custom_minimum_size = Vector2(width, height)
	_identity.set_metrics(size.y,width)
	_identity.size.y = _identity.get_combined_minimum_size().y
	_identity.position = Vector2(24,size.y-HUD_SAFE_BOTTOM-_identity.size.y)
	_weapon_row.size = Vector2(size.x*0.32,maxf(60,_weapon_row.get_combined_minimum_size().y))
	_weapon_row.position = Vector2(size.x-28-_weapon_row.size.x,size.y-HUD_SAFE_BOTTOM-_weapon_row.size.y)
	if _touch != null and _touch.visible: _touch.layout_thumb_regions(size.y - minf(_identity.position.y, _weapon_row.position.y))



## A simple plus-shaped crosshair in the screen centre (two thin ColorRects).
func _build_crosshair() -> void:
	_crosshair = Control.new()
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_crosshair)
	var col := Color(0.9, 0.95, 0.9, 0.85)
	var h := ColorRect.new()
	h.color = col
	h.size = Vector2(16.0, 2.0)
	h.position = Vector2(-8.0, -1.0)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.add_child(h)
	var v := ColorRect.new()
	v.color = col
	v.size = Vector2(2.0, 16.0)
	v.position = Vector2(-1.0, -8.0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.add_child(v)


func _make_bar(fill: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0.0, 32.0)
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.value = 1.0
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.09, 0.12, 0.8)
	bg.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", bg)
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill
	fg.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("fill", fg)
	return bar


## Every HUD and scoreboard string is built here, so this is where the layer's text standard and
## its theme context are applied. `font_size` stays the authored per-readout size (the HUD is laid
## out around it); the STAT role supplies the outline — the arena is lit and shadowed, and unoutlined
## text vanished over bright geometry — plus short-window compensation and the contrast floor.
## Themeable via the Unified Theme Editor's "Icon Arena — In-Match" page (&"arena_play").
func _hud_label(font_size: int, color: Color, text: String = "") -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(l, UITextStandard.Role.STAT, {
		"base_size": font_size, "color": color, "context": TEXT_CONTEXT,
	})
	return l


func _set_log(text: String) -> void:
	if _log_label != null:
		_log_label.text = text


## Refresh the live HUD readouts from the player pawn (health / shield fractions + ammo).
func _refresh_hud() -> void:
	var pawn: IAPawn = _world.player_pawn if _world != null else null
	if _mode_label != null and _world != null and _world.mode != null:
		var line: String = _world.mode.hud_line()
		_mode_label.text = _world.mode.display_name() if line == "" else "%s — %s" % [_world.mode.display_name(), line]
	if pawn == null:
		return
	if _health_bar != null:
		_health_value.text = "HEALTH  %d / %d" % [pawn.current_hp, pawn.max_hp]
		_health_bar.value = float(pawn.current_hp) / float(maxi(pawn.max_hp, 1))
	if _shield_bar != null:
		_shield_value.text = "SHIELD  %d / %d" % [pawn.current_shield, pawn.max_shield]
		_shield_bar.value = float(pawn.current_shield) / float(maxi(pawn.max_shield, 1)) if pawn.max_shield > 0 else 0.0
	if _ammo_label != null and pawn.active_weapon != null:
		var w: IAWeapon = pawn.active_weapon
		_ammo_label.text = "%s\n%s  %d" % [w.display_name,Constants.AttackType.keys()[w.ammo_type],pawn.active_ammo()]
		if _weapon_icon_type != w.ammo_type:
			_weapon_icon_type = w.ammo_type
			_weapon_icon.texture = Constants.get_attack_type_icon(w.ammo_type)


func _on_player_fired(_origin: Vector3, _dir: Vector3, weapon: IAWeapon) -> void:
	_refresh_view_weapon() # A pickup/swap may have changed equipment in this physics frame.
	if _view_weapon != null: _view_weapon.strike(1.0 / maxf(weapon.fire_rate,0.01))
	_set_log("Fired %s." % (weapon.display_name if weapon != null else "weapon"))
	_refresh_hud()


# ---------------------------------------------------------------------------
# Tick
# ---------------------------------------------------------------------------

func _process(_delta: float) -> void:
	_refresh_hud()
	_layout_device_hud()
	_refresh_view_weapon()
	if not _ended and _pause_overlay == null and Input.is_action_just_pressed(&"arena_pause"):
		_show_pause_menu()
	if not _ended and _pause_overlay == null:
		if Input.is_action_pressed(&"arena_scoreboard"): _show_scoreboard()
		else: _hide_scoreboard()
	if _score_scroll != null:
		_score_scroll.scroll_vertical += int(Input.get_axis(&"arena_look_up", &"arena_look_down") * 700.0 * _delta)
	# Keep the camera following the player each frame (rig lives in the world, but the follow is driven
	# here so it tracks the pawn position even while the world is paused-but-rendering).
	if _rig != null and _world != null and _world.player_pawn != null:
		# The rig owns the eye/shoulder framing now, so it only needs the pawn's FEET position.
		_rig.follow(_world.player_pawn.get_global_transform_interpolated().origin, _delta)


# ---------------------------------------------------------------------------
# Pause / back
# ---------------------------------------------------------------------------

## ESC/back hook from the CyberGIRL (or the menu's _unhandled_input). A stray ESC must NOT drop the
## player out of the match: it toggles an in-match pause menu first. Only the menu's Exit (or ESC at
## an end screen) actually leaves.
func handle_back() -> bool:
	if _ended:
		_emit_finished(_ended_won, _settlement.get("saved", false))
		return true
	if _pause_overlay != null:
		_resume_from_pause()
	else:
		_show_pause_menu()
	return true


func _map_id_value() -> StringName:
	return map.id if map != null else &""


func _show_pause_menu() -> void:
	if not is_inside_tree() or is_queued_for_deletion() or _ended: return
	if _pause_overlay != null:
		return
	if _touch != null: _touch.set_enabled(false)
	# Drop the scoreboard if it was up, release mouse capture, and freeze the world while paused.
	_hide_scoreboard()
	if _player_input != null:
		_player_input.set_active(false)
	if _world != null:
		_world.process_mode = Node.PROCESS_MODE_DISABLED

	# The shared pause menu, plus this screen's one distinctive entry.
	var overlay := PauseOverlay.new()
	add_child(overlay)
	overlay.setup(TEXT_CONTEXT, "Exit Match")
	overlay.resumed.connect(_resume_from_pause)
	overlay.quit_requested.connect(func() -> void: _emit_finished(false))

	# Perspective toggle (third- ⇄ first-person), per the Icon Arena brief.
	var perspective := Button.new()
	perspective.text = _perspective_label()
	perspective.pressed.connect(func() -> void:
		_toggle_view_mode()
		perspective.text = _perspective_label())
	overlay.add_extra(perspective)

	_pause_overlay = overlay


func _resume_from_pause() -> void:
	if _pause_overlay == null:
		return
	# PauseOverlay frees itself when its own Resume/Quit/Esc fires, but handle_back() also routes
	# here with the overlay still alive — so free it only if it is not already on its way out.
	if is_instance_valid(_pause_overlay) and not _pause_overlay.is_queued_for_deletion():
		_pause_overlay.queue_free()
	_pause_overlay = null
	if _world != null:
		_world.process_mode = Node.PROCESS_MODE_INHERIT
	if _touch != null: _touch.set_enabled(true)
	if _player_input != null:
		_player_input.set_active(true)


# ---------------------------------------------------------------------------
# Perspective (third- / first-person)
# ---------------------------------------------------------------------------

func _perspective_label() -> String:
	return "View: First-Person" if _view_mode == IATPSCameraRig.ViewMode.FIRST_PERSON else "View: Third-Person"


func _toggle_view_mode() -> void:
	if _view_mode == IATPSCameraRig.ViewMode.THIRD_PERSON:
		_view_mode = IATPSCameraRig.ViewMode.FIRST_PERSON
	else:
		_view_mode = IATPSCameraRig.ViewMode.THIRD_PERSON
	_apply_view_mode()


## Push the current perspective to the camera rig. The local model stays VISIBLE in BOTH views: the
## rig nudges the first-person camera forward of the face so it clears the operative's own head, which
## means looking down in first-person now shows the player's own body (the requested fix).
func _apply_view_mode() -> void:
	if _rig != null:
		_rig.set_view_mode(_view_mode)
	if _world != null and _world.player_pawn != null:
		_world.player_pawn.set_model_visible(true)
	_refresh_view_weapon()


# ---------------------------------------------------------------------------
# Scoreboard (hold TAB)
# ---------------------------------------------------------------------------

## TAB is a hold-to-view scoreboard: shown while the key is down, hidden on release. Handled in _input
## (before the UI focus system) and marked handled so TAB doesn't walk focus between controls.
func _input(event: InputEvent) -> void:
	# The poll path below the HUD handles the composed keyboard/touch scoreboard state.
	if event is InputEventAction and event.device == GameplayTouchControls.TOUCH_DEVICE: return
	if _score_scroll != null and event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_score_scroll.scroll_vertical += -80 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 80
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and (event as InputEventKey).echo:
		return
	if not event.is_action(&"arena_scoreboard"):
		return
	if event.is_action_pressed(&"arena_scoreboard"):
		_show_scoreboard()
	elif event.is_action_released(&"arena_scoreboard"):
		_hide_scoreboard()
	else:
		return
	get_viewport().set_input_as_handled()


func _show_scoreboard() -> void:
	if _scoreboard != null or _world == null or _pause_overlay != null or _ended:
		return
	var pawns: Array[IAPawn] = _world.all_pawns()
	pawns.sort_custom(func(a: IAPawn, b: IAPawn) -> bool: return a.kills > b.kills)

	var overlay := Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)
	_scoreboard = overlay

	# Dim the live match behind the board so it reads as a focused overlay.
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(dim)

	# The board fills MOST of the screen, centred via fractional anchors (resolution-independent — no
	# hand-tuned pixel offsets that drift off-centre at other resolutions).
	var panel := PanelContainer.new()
	panel.anchor_left = 0.1
	panel.anchor_right = 0.9
	panel.anchor_top = 0.08
	panel.anchor_bottom = 0.92
	panel.offset_left = 0.0
	panel.offset_right = 0.0
	panel.offset_top = 0.0
	panel.offset_bottom = 0.0
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	MenuStyle.apply_popup_panel(panel)
	overlay.add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 32)
	margin.add_theme_constant_override("margin_bottom", 32)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(margin)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(vb)

	var title := _hud_label(42, Color(0.85, 0.95, 0.7), "SCOREBOARD")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	# Column headers.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 18)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h_pad := Control.new()
	h_pad.custom_minimum_size = Vector2(100.0, 0.0)
	h_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(h_pad)
	var h_name := _hud_label(18, UITextStandard.COLOR_MUTED, "OPERATIVE")
	h_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(h_name)
	var h_kills := _hud_label(18, UITextStandard.COLOR_MUTED, "KILLS")
	h_kills.custom_minimum_size = Vector2(80.0, 0.0)
	h_kills.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	header.add_child(h_kills)
	vb.add_child(header)

	# A bounded scrolling body leaves title and columns visible for large rosters.
	_score_scroll = ScrollContainer.new()
	_score_scroll.name = "ScoreRows"
	_score_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_score_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(_score_scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 10)
	_score_scroll.add_child(rows)
	for p: IAPawn in pawns:
		rows.add_child(_scoreboard_row(p))


## A vertically-expanding spacer (used to centre the row block inside the tall board).
func _v_expand_pad() -> Control:
	var pad := Control.new()
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return pad


## One scoreboard row: the operative's zoomed profile portrait + name + kill score, on a faint panel
## (the local player's row is tinted + bordered so you can pick yourself out).
func _scoreboard_row(p: IAPawn) -> Control:
	var is_you: bool = p != null and p.is_player
	var frame := PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.20, 0.14, 0.7) if is_you else Color(0.10, 0.11, 0.15, 0.6)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(10)
	if is_you:
		sb.set_border_width_all(2)
		sb.border_color = Color(0.55, 0.85, 0.45)
	frame.add_theme_stylebox_override("panel", sb)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(row)

	var portrait := TextureRect.new()
	portrait.custom_minimum_size = Vector2(80.0, 80.0)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex: Texture2D = _portrait_for(p)
	if tex != null:
		portrait.texture = tex
	row.add_child(portrait)

	var name_label := _hud_label(30, Color(0.92, 0.94, 0.98), _pawn_name(p))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.custom_minimum_size.x = 0
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(name_label)

	var score := _hud_label(36, Color(0.95, 0.92, 0.7), str(p.kills))
	score.custom_minimum_size = Vector2(80.0, 0.0)
	score.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	score.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(score)
	return frame


## The operative's ZOOMED SQUARE profile crop (the focus-framed portrait the profile system shows), not
## the full landscape card art — built from the card's art_focus via ArtFocus.make_atlas.
func _portrait_for(p: IAPawn) -> Texture2D:
	if p == null or p.definition == null:
		return null
	var source: Texture2D = CardDatabase.get_card_texture(p.definition.id)
	if source == null:
		return null
	return ArtFocus.make_atlas(source, p.definition.art_focus, 1.0)


func _pawn_name(p: IAPawn) -> String:
	var base: String = p.definition.card_name if p != null and p.definition != null else "Operative"
	return "%s (You)" % base if p != null and p.is_player else base


func _hide_scoreboard() -> void:
	if _scoreboard == null:
		return
	_scoreboard.queue_free()
	_scoreboard = null
	_score_scroll = null


func _make_menu_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	MenuStyle.style_menu_button(b, 24, 260, 48)
	return b


## Release the OS mouse when this match leaves the tree (defensive — the menu re-shows after).
func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _player_input != null: _player_input.set_active(false)


func _on_match_ended(won: bool) -> void:
	if _ended: return
	_ended = true
	_ended_won = won
	_hide_scoreboard()
	if _touch != null: _touch.set_enabled(false)
	if _player_input != null: _player_input.set_active(false)
	if _world != null:
		for pawn: IAPawn in _world.all_pawns(): pawn.cancel_attack()
		_world.process_mode = Node.PROCESS_MODE_DISABLED
	if _presenter != null: _presenter.finish_match(won)
	_settle(won)
	_present_result()

func _present_result() -> void:
	if is_instance_valid(_end_overlay): _end_overlay.queue_free()
	var saved: bool = _settlement.get("saved", false)
	var overlay := MatchResultOverlay.new()
	add_child(overlay)
	_end_overlay = overlay
	overlay.setup(_ended_won, {"context": TEXT_CONTEXT, "continue_label": "Return to Menu" if saved else "Leave Without Saving", "show_retry": not saved, "retry_label": "Retry Save", "review_rows": [["Kills", str(_world.mode.player_kills()) if _world != null and _world.mode is IAModeDeathmatch else "—", ""]], "reward_lines": [str(_settlement.get("error", ""))] if not saved else ["Progress saved" if _settlement.get("qualified", false) else "Practice result"]})
	overlay.retry_requested.connect(func() -> void:
		_settle(_ended_won)
		_present_result())
	overlay.continue_requested.connect(func() -> void: _emit_finished(_ended_won, true))

func _emit_finished(won: bool, allow_unsaved: bool = false) -> void:
	if _finished_emitted: return
	if not allow_unsaved and not _run.is_empty() and not _settlement.get("saved", false):
		_settle(won)
		if not _settlement.get("saved", false):
			if not _ended: _on_match_ended(won)
			return
	_finished_emitted = true
	match_finished.emit(_map_id_value(), won)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_inside_tree() and _world != null and not _ended:
		# Platform notifications can lock child mutation. Freeze now, mount UI next turn.
		if _touch != null: _touch.set_enabled(false)
		if _player_input != null: _player_input.set_active(false)
		_world.process_mode = Node.PROCESS_MODE_DISABLED
		_show_pause_menu.call_deferred()


func _settle(won: bool) -> void:
	if _settlement.get("saved", false): return
	_settlement = IconArenaSaveManager.settle_run(_run, won)

func _refresh_view_weapon() -> void:
	if _world == null or _rig == null: return
	var pawn := _world.player_pawn
	if pawn == null: return
	var camera := _rig.get_camera()
	if _view_weapon_source != pawn.active_weapon:
		if _view_weapon != null:
			_view_weapon.hide()
			_view_weapon.queue_free()
			_view_weapon = null
		if _view_spell_fallback != null:
			_view_spell_fallback.hide()
			_view_spell_fallback.queue_free()
			_view_spell_fallback = null
		_view_weapon_source = pawn.active_weapon
		if pawn.is_spell_equipped():
			if not pawn.has_spell_hand_mounts():
				_view_spell_fallback = Node3D.new()
				_view_spell_fallback.name = "SpellEnergyFallback"
				camera.add_child(_view_spell_fallback)
				for side: float in [-1.0, 1.0]:
					var energy := WeaponVisual.spell_energy(_view_weapon_source.element)
					energy.position = Vector3(side * 0.18, -0.24, -0.54)
					_view_spell_fallback.add_child(energy)
		elif _view_weapon_source != null:
			_view_weapon = WeaponVisual.new()
			_view_weapon.setup(_view_weapon_source)
			camera.add_child(_view_weapon)
			_view_weapon.position = Vector3(0.25, -0.30, -0.7)
			_view_weapon.scale = Vector3.ONE * (0.8 if _view_weapon_source.ammo_type == Constants.AttackType.MELEE else 0.48)
	var first_person := _view_mode == IATPSCameraRig.ViewMode.FIRST_PERSON
	var hip_view := first_person and pawn.is_alive() and not _rig.is_zoomed() and not pawn._motor.is_rolling()
	_rig.spell_hands_framing = hip_view and pawn.is_spell_equipped() and pawn.has_spell_arm_pose()
	pawn.set_weapon_view(first_person, _rig.is_zoomed(), camera)
	if _view_weapon != null: _view_weapon.visible = hip_view
	if _view_spell_fallback != null: _view_spell_fallback.visible = hip_view


func _on_pawn_respawned(pawn: IAPawn) -> void:
	if pawn.is_player and _rig != null:
		_rig.reset_to(pawn.position,pawn.rotation.y)
