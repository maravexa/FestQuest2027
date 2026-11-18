## IBMatchController — the Icon Brawl match: a nested SubViewport (own_world_3d) holding the 2.5D stage
## + the side camera + the fighters, with a thin HUD drawn over it (a per-fighter damage-% readout, the
## Smash launch meter) and an ESC pause menu. Reports match_finished(stage_id, won) when the player
## leaves / the match is decided.
##
## Mirrors EIMatchController's structure (SubViewportContainer rendering + a STOP input-catcher Control,
## the setup(config) / match_finished / handle_back() contract) but for a side-on platform fighter. Hit
## resolution lives in a dedicated IBCombatResolver (spawned into the SubViewport) that reads each fighter's
## live hitbox each frame; the controller just plays the connect FX (on_hit_connected). The scene tree is
## built in code (no editor to author a complex .tscn safely), so ib_match.tscn is a bare Control with this
## script.
class_name IBMatchController
extends Control

## Theme context for this screen's text roles (Unified Theme Editor → "Icon Brawl — In-Match").
const TEXT_CONTEXT: StringName = &"brawl_play"

signal match_finished(stage_id: StringName, won: bool)

## A KO past these many times ends the match (best-of: first to deplete the opponent's stocks wins).
const START_STOCKS: int = 3

## Clearance kept between the bottom damage-% panels and the screen edge so their stacked lines (name /
## percent / stocks) never spill off the bottom of the screen.
const HUD_SAFE_BOTTOM: float = 32.0
const SEAT_COLORS := [Color("#72caff"), Color("#ff9877"), Color("#c2f28b"), Color("#edb6ff")]

## Feedback tints (also used for the debug impact marker): a counter-hit reads gold, a clash bright yellow,
## a block light-blue, a shield break magenta, a grab purple.
const COUNTER_FX_COLOR: Color = Color(1.0, 0.85, 0.2)
const CLASH_FX_COLOR: Color = Color(1.0, 1.0, 0.55)
const BLOCK_FX_COLOR: Color = Color(0.4, 0.8, 1.0)
const BREAK_FX_COLOR: Color = Color(1.0, 0.3, 1.0)
const GRAB_FX_COLOR: Color = Color(0.75, 0.45, 1.0)

const LocalInput = preload("res://icon_brawl/scripts/input/ib_local_input.gd")
const SpellVisual = preload("res://icon_brawl/scripts/render/ib_spell_visual.gd")
const LanView = preload("res://icon_brawl/scripts/net/ib_lan_view.gd")
const Roster = preload("res://icon_brawl/data/ib_fighter_roster.gd")
const LanSession = preload("res://icon_brawl/scripts/net/ib_lan_session.gd")
enum LanFeedback { HIT, CLASH, BLOCK, BREAK, GRAB, CAST, KO, SOUND, TIMED_GUARD }

var config: Dictionary = {}
var _lan: LanSession
var _lan_view: LanView
var _lan_seat := 0
var _local_versus := false
var _local_pad := -1
var _pad_notice: Label
var _versus_winner := -1
var _dummy_drill := IBFighterAI.Drill.IDLE
var _training_step := false
var _training_steps := 0
var _step_button: Button
var _hurtbox_visuals: Array[MeshInstance3D] = []
var _lan_started := false
var _lan_interrupted := false
var _lan_winner := -1
var _lan_snapshot_tick := 0
var _projectile_id := 0
var _builds: Array[Dictionary] = []
var _projectiles: Array[WeakRef] = []
var spell_fields: Array[Node3D] = []
var _field_id := 0
const FIELD_LIMIT := 12
var _particle_layer: Control
var stage_def: IBStageDef = null

var _vp_container: SubViewportContainer = null
var _vp: SubViewport = null
var _input_catcher: Control = null
var _stage: IBStage = null
var _camera: IBSideCamera = null
## Central per-frame hit resolver (reads each fighter's live hitbox during its ACTIVE window).
var _resolver: IBCombatResolver = null

## The live fighters: [0] = player, [1] = AI opponent. KO stocks parallel this.
var _fighters: Array[IBFighter] = []
var _stocks: Array[int] = []

var _hud: Control = null
## Per-fighter HUD widgets (all parallel to _fighters).
var _name_labels: Array[Label] = []
var _portraits: Array[TextureRect] = []
var _identities: Array = []
var _identity_panels: Array[PanelContainer] = []
var _percent_labels: Array[Label] = []
var _stock_labels: Array[Label] = []
## Per-fighter shield rows: an HBox of little blue squares (one per shield point), below the stocks line.
var _shield_rows: Array[HBoxContainer] = []
## Per-fighter special-meter bars (a thin gold bar below the shield row) + their fill styleboxes (brightened
## when the special is affordable).
var _meter_bars: Array[ProgressBar] = []
var _meter_fills: Array[StyleBoxFlat] = []
var _status_label: Label = null

## Whether the AI opponent is active. Toggled from the pause menu; mirrored onto every non-player fighter
## (false → the AI idles and does nothing, a stationary practice dummy).
var _ai_enabled: bool = true

var _touch: Control = null
var _finished_emitted: bool = false
var _run: Dictionary = {}
var _settlement: Dictionary = {}
var _pause_overlay: Control = null
var _end_overlay: Control = null
var _ended_won: bool = false
var _pending_kos: Array[int] = []
var _start_stocks := 3
var _seconds_left := 180.0
var _training := false
var _result_reason := ""
var _audio: Node
var _debug_hitboxes := false
var _hitbox_visuals: Array[MeshInstance3D] = []
var _using_pad := false
var _clock_label: Label
signal rematch_requested(config: Dictionary)


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_viewport()
	process_physics_priority = 200
	Input.joy_connection_changed.connect(_on_pad_connection)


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

	# A STOP Control above the viewport but below the HUD catches any stray world clicks (none are used
	# in the bootstrap — fighters read the keyboard directly — but it matches the EI pattern and keeps
	# the parent PanelContainer from swallowing future input).
	_input_catcher = Control.new()
	_input_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_input_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_input_catcher)


## Called by IBMainController after instantiation (mirrors EI's match setup contract).
func setup(cfg: Dictionary) -> void:
	config = cfg.duplicate(true)
	_lan = cfg.get("lan_session") as LanSession
	_lan_seat = int(cfg.get("lan_seat", 0))
	_local_pad = int(cfg.get("local_pad", -1))
	_local_versus = _local_pad >= 0 and _lan == null
	if _lan != null:
		_lan_view = LanView.new()
	_build_hud(clampi(config.get("lan_cards", []).size(), 2, LanSession.MAX_PLAYERS))
	_start_stocks = clampi(int(cfg.get("stocks", 3)), 1, 5)
	_seconds_left = clampf(float(cfg.get("time_limit", 180)), 60.0, 600.0)
	_training = bool(cfg.get("training", false)) and not _local_versus
	_builds = []
	for key: String in ["fighter_definition", "opponent_definition"]:
		var data: Variant = cfg.get(key, {})
		if not data is Dictionary or (not data.is_empty() and not preload("res://icon_brawl/data/ib_fighter_catalog.gd").errors(data).is_empty()):
			_status_label.text = "Invalid fighter definition"
			return
		_builds.append(data.duplicate(true))
	_ai_enabled = not _training
	var chosen_stage := StringName(cfg.get("stage_id", &"ib_skybridge"))
	stage_def = IBStageLibrary.get_stage(chosen_stage) if _lan == null else LanSession.STAGES.get(chosen_stage)
	if stage_def == null:
		var all: Array[IBStageDef] = IBStageLibrary.stages()
		if not all.is_empty():
			stage_def = all[0]

	if _lan == null and not _local_versus: _run = IconBrawlSaveManager.begin_run(_stage_id(), not _builds[0].is_empty() or not _builds[1].is_empty() or _training or _start_stocks != 3 or not is_equal_approx(_seconds_left, 180.0) or _stage_id() != &"ib_skybridge" or IBMoveLibrary.has_custom_moves())
	_build_world()
	_spawn_fighters()
	_audio = load("res://icon_brawl/scripts/render/ib_audio_presenter.gd").new()
	add_child(_audio)
	_audio.start()
	_particle_layer = Control.new()
	_particle_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_particle_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_particle_layer)
	move_child(_particle_layer,get_children().find(_hud))
	load("res://shared/util/mini_game_renderer_settings.gd").attach(_vp, _vp, &"brawl")
	_touch = load("res://icon_brawl/scripts/input/ib_touch_controls.gd").new()
	add_child(_touch)
	_touch.setup([&"brawl_move_left", &"brawl_move_right", &"brawl_jump", &"brawl_drop"], {
		&"brawl_attack_weak": "Weak", &"brawl_attack_strong": "Strong", &"brawl_special": "Special",
		&"brawl_jump": "Jump", &"brawl_shield": "Shield", &"brawl_dodge": "Dodge",
		&"brawl_grab": "Grab", &"brawl_drop": "Drop", &"brawl_pause": "Pause",
	})
	if _local_versus:
		_touch.set_enabled(false)
	if _lan != null and _fighters.size() >= 2:
		_vp.process_mode = Node.PROCESS_MODE_DISABLED
		_touch.set_enabled(false)
		_lan.attach_match(self)
		_lan.interrupted.connect(_on_lan_interrupted)
		_status_label.text = "Loading fighters…"
	_refresh_hud()


func _build_world() -> void:
	# Soft ambient light so the unshaded shield ring + per-pixel platforms read without sun shadows.
	var env_holder := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.06, 0.07, 0.11)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.72, 0.8)
	env.ambient_light_energy = 1.0
	env_holder.environment = env
	_vp.add_child(env_holder)

	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(20.0), 0.0)
	sun.light_energy = 0.9
	# Basic shadows ON — an explicit opt-in for the brawl stage (the global default stays off per the
	# scene budget). One cheap orthogonal cascade over a short distance grounds the fighters + platforms.
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 45.0
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	_vp.add_child(sun)

	_stage = IBStage.new()
	_vp.add_child(_stage)
	_stage.build(stage_def)

	_camera = IBSideCamera.new()
	_vp.add_child(_camera)
	if stage_def != null:
		_camera.set_bounds(stage_def.blast_min, stage_def.blast_max)
		var backdrop = preload("res://icon_brawl/scripts/render/ib_stage_backdrop.gd").new()
		_camera.add_child(backdrop)
		backdrop.configure(stage_def.id)


## Spawn the player fighter + an AI opponent from the rostered Icons (falling back to the S25 pool).
func _spawn_fighters() -> void:
	var cards: Array[CardDefinition] = []
	if _lan != null:
		for id: String in config.lan_cards:
			var card := CardDatabase.get_card(StringName(id))
			if not Roster.is_core_icon(card):
				return
			cards.append(card)
	else:
		var roster := _resolve_roster()
		if roster.is_empty():
			_show_no_roster()
			return
		var foe_card := _selected_card(roster, "opponent_id", 1)
		if config.get("campaign", false):
			var candidate := CardDatabase.get_card(StringName(config.get("opponent_id", "")))
			if Roster.is_core_icon(candidate):
				foe_card = candidate
		cards = [_selected_card(roster, "fighter_id", 0), foe_card]

	var floor_top := _stage.main_floor_top()
	for i: int in cards.size():
		var fighter := IBFighter.new()
		_vp.add_child(fighter)
		var center_offset := float(i) - float(cards.size() - 1) * 0.5
		fighter.global_position = floor_top + Vector3(center_offset * (6.0 if cards.size() == 2 else 3.0), 1.0, 0.0)
		fighter.seat = i
		var teams: Array = config.get("teams", [])
		if i < teams.size() and teams[i] is int:
			fighter.team = teams[i]
		fighter.spawn_offset = center_offset * (2.0 if cards.size() == 2 else 1.2)
		fighter.setup(cards[i], i == 0, self, _stage)
		if _lan != null and cards.size() > 2:
			fighter._set_facing(1 if center_offset < 0.0 else -1)
			var insignia := Label3D.new()
			insignia.text = "P%d" % (i + 1)
			insignia.position.y = 2.15
			insignia.font_size = 30
			insignia.pixel_size = 0.012
			insignia.modulate = SEAT_COLORS[i]
			insignia.no_depth_test = true
			fighter.add_child(insignia)
			_name_labels[i].add_theme_color_override("font_color", SEAT_COLORS[i])
		_configure_moves(fighter, _builds[i] if i < _builds.size() else {})
		if _lan != null and i > 0:
			fighter.remote_controlled = true
			fighter.input = _lan.input_for_seat(i)
		_fighters.append(fighter)
		_stocks.append(_start_stocks)
	var player := _fighters[0]
	var foe := _fighters[1]
	if _local_versus:
		player.input = LocalInput.new()
		player.input.keyboard = true
		foe.input = LocalInput.new()
		foe.input.device = _local_pad
		foe.local_second_player = true
	elif _training:
		foe.input.drill = _dummy_drill
	foe.ai_enabled = _ai_enabled
	foe.set_ai_difficulty(int(config.get("ai_difficulty", 2)))
	for fighter: IBFighter in (_fighters if _training else []):
		var visual := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radius = 1.0
		mesh.height = 2.0
		mesh.radial_segments = 12
		mesh.rings = 6
		visual.mesh = mesh
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(1.0, 0.2, 0.1, 0.3)
		visual.material_override = material
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		visual.visible = false
		_vp.add_child(visual)
		_hitbox_visuals.append(visual)
		var hurt := visual.duplicate() as MeshInstance3D
		var hurt_material := material.duplicate() as StandardMaterial3D
		hurt_material.albedo_color = Color(0.18, 0.85, 1.0, 0.32)
		hurt.material_override = hurt_material
		hurt.scale = Vector3.ONE * 0.5
		_vp.add_child(hurt)
		_hurtbox_visuals.append(hurt)
	if _training:
		for fighter: IBFighter in _fighters: fighter.add_meter(100.0)

	# Central per-frame hit resolver: reads each fighter's live hitbox during its ACTIVE window and applies
	# it to the opponent. Lives inside the SubViewport so it freezes with the fighters when the match pauses.
	_resolver = IBCombatResolver.new()
	_vp.add_child(_resolver)
	_resolver.configure(_fighters, self)
	if _lan_seat > 0:
		for fighter: IBFighter in _fighters:
			fighter.set_physics_process(false)
			fighter.collision_layer = 0
			fighter.collision_mask = 0
		_resolver.set_physics_process(false)


func _configure_moves(fighter: IBFighter, build: Dictionary) -> void:
	if not build.is_empty():
		fighter.configure_fighter(build)
	elif not fighter.definition.resource_path.is_empty():
		fighter.configure_core_moves(_lan == null)


## The Icons to field: the player's rostered fighters first, padded from the S25 Icon pool so there are
## always at least two distinct brawlers.
func _selected_card(roster: Array[CardDefinition], key: String, fallback: int) -> CardDefinition:
	for card: CardDefinition in roster:
		if card.id == StringName(config.get(key, "")): return card
	return roster[mini(fallback, roster.size() - 1)]

func _resolve_roster() -> Array[CardDefinition]:
	return IconBrawlSaveManager.resolve_roster()


# ---------------------------------------------------------------------------
# HUD (per-fighter damage-% readout)
# ---------------------------------------------------------------------------

func _build_hud(count: int) -> void:
	var hud := Control.new()
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(hud)
	_hud = hud

	# Two readouts along the bottom (player left, AI right): a card-art portrait square to the LEFT of the
	# stacked stats (name / percent / stocks / shield squares).
	for i: int in count:
		var panel := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.06, 0.09, 0.85)
		sb.set_corner_radius_all(8)
		sb.set_content_margin_all(10)
		panel.add_theme_stylebox_override("panel", sb)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Anchor each readout to its bottom corner and grow UPWARD from a safe margin, so the stacked
		# lines always fit on-screen instead of spilling off the bottom.
		panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT if i == 0 else Control.PRESET_BOTTOM_RIGHT)
		panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
		panel.offset_bottom = -HUD_SAFE_BOTTOM
		if i == 0:
			panel.offset_left = 48.0
		else:
			panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			panel.offset_right = -48.0
		hud.add_child(panel)

		var identity = preload("res://shared/ui/hud_identity.gd").new()
		identity.setup(TEXT_CONTEXT)
		panel.add_child(identity)
		_identities.append(identity)
		_identity_panels.append(panel)
		_portraits.append(identity.portrait)
		_name_labels.append(identity.name_label)
		var col: VBoxContainer = identity.details
		if i == 0:
			var pic := ProfileMgr.get_profile_picture()
			identity.set_identity(ProfileMgr.get_picture_source_texture(pic) if pic != &"" else null,ProfileMgr.get_username(),ProfileMgr.get_picture_focus(pic))

		var pct := Label.new()
		pct.text = "0%"
		pct.add_theme_font_size_override("font_size", 40)
		pct.add_theme_color_override("font_color", Color.WHITE)
		_outline_hud(pct, 40)
		col.add_child(pct)
		_percent_labels.append(pct)

		var stock := Label.new()
		stock.text = "Stocks: %d" % START_STOCKS
		stock.add_theme_font_size_override("font_size", 15)
		stock.add_theme_color_override("font_color", Color(0.78, 0.84, 0.94))
		_outline_hud(stock, 15)
		col.add_child(stock)
		_stock_labels.append(stock)

		# Shield as little blue squares (one per shield point) BELOW the stocks line.
		var shield_row := HBoxContainer.new()
		shield_row.add_theme_constant_override("separation", 3)
		shield_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(shield_row)
		_shield_rows.append(shield_row)

		# Special meter — a thin gold bar below the shield row.
		var meter := ProgressBar.new()
		meter.custom_minimum_size = Vector2(96.0, 7.0)
		meter.max_value = 1.0
		meter.value = 0.0
		meter.show_percentage = false
		meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var mbg := StyleBoxFlat.new()
		mbg.bg_color = Color(0.12, 0.12, 0.18, 0.85)
		mbg.set_corner_radius_all(3)
		meter.add_theme_stylebox_override("background", mbg)
		var mfill := StyleBoxFlat.new()
		mfill.bg_color = Color(0.6, 0.5, 0.2)
		mfill.set_corner_radius_all(3)
		meter.add_theme_stylebox_override("fill", mfill)
		col.add_child(meter)
		_meter_bars.append(meter)
		_meter_fills.append(mfill)

	_status_label = Label.new()
	_status_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_status_label.position = Vector2(-200.0, 20.0)
	_status_label.custom_minimum_size = Vector2(400.0, 0.0)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.offset_left = -200.0
	_status_label.offset_right = 200.0
	_status_label.add_theme_font_size_override("font_size", 18)
	_status_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.7))
	_outline_hud(_status_label, 18)
	_status_label.text = "Move · Jump ×2 · Aim + Attack — Help for recovery"
	hud.add_child(_status_label)
	_clock_label = Label.new()
	_clock_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_clock_label.position = Vector2(-70, 65)
	_clock_label.custom_minimum_size.x = 140
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_outline_hud(_clock_label, 24)
	hud.add_child(_clock_label)
	_status_label.resized.connect(_layout_hud_header)
	_layout_hud_header()


## HUD text sits over the lit 3D stage — the standard outline keeps it readable against bright
## geometry (docs/systems/ui/text.md, STAT role rule).
func _layout_hud_header() -> void:
	if _status_label != null and _clock_label != null:
		_clock_label.position.y = _status_label.position.y + _status_label.size.y + 8.0


func _outline_hud(label: Label, font_size: int) -> void:
	UITextStandard.attach(label, UITextStandard.Role.STAT, {
		"base_size": font_size, "keep_color": true, "context": TEXT_CONTEXT,
	})


func _refresh_hud() -> void:
	for i: int in _fighters.size():
		var f: IBFighter = _fighters[i]
		if not is_instance_valid(f) or f.damage_model == null:
			continue
		if i < _percent_labels.size():
			var pct: float = f.damage_model.damage_percent
			# Append the live combo count (consecutive hits taken) once a combo is going (×2+).
			var combo: int = f.combo_count()
			if combo >= 2:
				_percent_labels[i].text = "%d%%  ×%d" % [int(round(pct)), combo]
			else:
				_percent_labels[i].text = "%d%%" % int(round(pct))
			# The readout is tinted by the damage zone: blue → green → yellow → orange → red as it climbs.
			_percent_labels[i].add_theme_color_override("font_color", f.damage_model.zone_color())
		if i < _stock_labels.size() and i < _stocks.size():
			var grip := f.net_grab_status if _lan_seat > 0 else f.grab_status()
			var status: String = ["", " · Grabbed", " · Holding"][grip]
			_stock_labels[i].text = "Stocks: %d%s" % [_stocks[i], status] if _stocks[i] > 0 else "Eliminated"
		if (_lan != null or _local_versus or i > 0) and i < _name_labels.size() and f.definition != null:
			var fighter_name := str(f.fighter_definition.get("name", f.definition.card_name))
			if _local_versus:
				fighter_name = "P%d · %s" % [i + 1, fighter_name]
			elif _lan != null:
				fighter_name = "P%d · %s%s" % [i + 1, fighter_name, " (You)" if i == _lan_seat else ""]
			if _name_labels[i].text != fighter_name:
				_identities[i].set_identity(CardDatabase.get_card_texture(f.definition.id),fighter_name,f.definition.art_focus)

		if i < _shield_rows.size():
			_update_shield_row(_shield_rows[i], f.shield_points(), f.shield_capacity())
		if i < _meter_bars.size():
			var mr: float = f.meter_ratio()
			_meter_bars[i].value = mr
			# Brighten the fill once the special is affordable (meter ≥ SPECIAL_COST / METER_MAX = 0.4).
			_meter_fills[i].bg_color = Color(1.0, 0.9, 0.35) if mr >= 0.4 else Color(0.6, 0.5, 0.2)


## Draw the shield as `capacity` little squares, the first `lit` of them blue (current shield points) and
## the rest a dim empty slot. The square widgets are (re)built only when the capacity changes (once, when
## the fighter is first known); thereafter only their colour is updated.
func _update_shield_row(row: HBoxContainer, lit: int, capacity: int) -> void:
	if row.get_child_count() != capacity:
		for c: Node in row.get_children():
			row.remove_child(c)
			c.queue_free()
		for _j: int in capacity:
			var sq := ColorRect.new()
			sq.custom_minimum_size = Vector2(10.0, 10.0)
			sq.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(sq)
	for j: int in row.get_child_count():
		var sq: Node = row.get_child(j)
		if sq is ColorRect:
			(sq as ColorRect).color = Color(0.32, 0.65, 1.0, 0.95) if j < lit else Color(0.18, 0.20, 0.28, 0.7)


# ---------------------------------------------------------------------------
# Tick
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _lan_seat > 0 and _lan_started and _end_overlay == null:
		_lan_view.animate(self, delta)
	if _end_overlay == null and _pause_overlay == null and Input.is_action_just_pressed(&"brawl_pause"): _show_pause_menu()
	if _camera != null:
		var positions: Array = []
		for f: IBFighter in _fighters:
			if is_instance_valid(f) and f.visible:
				positions.append(Vector2(f.global_position.x, f.global_position.y))
		_camera.track(positions, delta)
	_refresh_hud()
	_layout_identity_hud()
	for i: int in _hitbox_visuals.size():
		var fighter := _fighters[i]
		_hurtbox_visuals[i].visible = _training and _debug_hitboxes
		_hurtbox_visuals[i].global_position = fighter.hurt_center()
		var hb := fighter.live_hitbox
		_hitbox_visuals[i].visible = _training and _debug_hitboxes and not hb.is_empty()
		if not hb.is_empty():
			_hitbox_visuals[i].global_position = hb.world_pos
			_hitbox_visuals[i].scale = Vector3.ONE * float(hb.radius)
	if _training and _debug_hitboxes and not _fighters.is_empty():
		var move := _fighters[0]._current_move
		_status_label.text = "Training · %s" % ("Ready" if move == null else "%s · %.0f / %.0f / %.0f ms" % [move.id, move.startup * 1000, move.active * 1000, move.recovery * 1000])
	if _clock_label != null:
		_clock_label.text = "TRAINING" if _training else "%d:%02d" % [int(ceil(_seconds_left)) / 60, int(ceil(_seconds_left)) % 60]


func _layout_identity_hud() -> void:
	var count := _identity_panels.size()
	for i: int in count:
		var identity = _identities[i]
		var panel := _identity_panels[i]
		var detail_width := clampf(size.x * 0.18, 180.0, 360.0)
		if count > 2:
			detail_width = maxf(90.0, (size.x - 48.0) / count - identity.portrait_side(size.y) - 48.0)
		identity.set_metrics(size.y, detail_width)
		panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		panel.size = panel.get_combined_minimum_size()
		var left := 24.0 if i == 0 else size.x - 24.0 - panel.size.x
		if count > 2:
			left = 24.0 + (size.x - 48.0) * float(i) / count
		var bottom := size.y - HUD_SAFE_BOTTOM
		if _touch != null and _touch.visible:
			bottom = size.y * (0.30 if count > 2 else 0.55)
		panel.position = Vector2(left, bottom - panel.size.y)


# ---------------------------------------------------------------------------
# Hitbox resolution (called by a fighter when it spawns an attack pulse)
# ---------------------------------------------------------------------------

## Called by the IBCombatResolver when an attack hitbox connects, to play the connect FX. A counter-hit
## reads gold (status tint + marker); an ordinary hit tints the status line by the hit's element and drops a
## red marker. The actual damage / knockback was already applied by the resolver via take_hit.
func on_hit_connected(world_pos: Vector3, element: int, is_counter: bool = false, presentation: Dictionary = {}) -> void:
	_send_lan_feedback(LanFeedback.HIT, world_pos, element, is_counter, presentation)
	if _audio != null:
		AudioMgr.play_ability_hit(StringName(presentation.get("hit_sound", "")), element, 0.0, _audio.get_instance_id())
	_present_particle(world_pos,element,str(presentation.get("hit_particle", "")))
	var marker: Color = COUNTER_FX_COLOR if is_counter else IBDebugFx.HIT_COLOR
	if is_counter:
		_flash_status(COUNTER_FX_COLOR)
	else:
		_flash_element(world_pos, element)
	# A palette impact burst tinted by the hit's element (a fire jab bursts orange, a frost special cyan,
	# etc.), plus the debug sphere where the hitbox connected (the stage is at world origin, so the hitbox
	# world position is also its local position under the stage).
	if _stage != null:
		if str(presentation.get("hit_particle", "")) == "": ImpactBurst.spawn(_stage, world_pos, element, 1.0, 1.0, &"brawl")
		IBDebugFx.spawn_hit_marker(_stage, world_pos, marker)


## Called by the IBCombatResolver on an equal-priority clash: a bright-yellow status flash + marker at the
## midpoint where the two swings met. No damage was dealt (both swings cancelled).
func on_clash(world_pos: Vector3) -> void:
	_send_lan_feedback(LanFeedback.CLASH, world_pos)
	if _audio != null: _audio.cue(&"attack_physical")
	_flash_status(CLASH_FX_COLOR)
	if _stage != null:
		IBDebugFx.spawn_hit_marker(_stage, world_pos, CLASH_FX_COLOR)


## Called by the resolver when a hit is blocked by a raised shield: a light-blue flash + marker (no damage).
func on_blocked(world_pos: Vector3) -> void:
	_send_lan_feedback(LanFeedback.BLOCK, world_pos)
	if _audio != null: _audio.cue(&"attack_physical")
	_flash_status(BLOCK_FX_COLOR)
	if _stage != null:
		IBDebugFx.spawn_hit_marker(_stage, world_pos, BLOCK_FX_COLOR)


## Called by the resolver when a hit overwhelms (breaks) a shield: a magenta flash + marker — the defender
## is now in a long, punishable daze.
func on_timed_guard(world_pos: Vector3) -> void:
	_send_lan_feedback(LanFeedback.TIMED_GUARD, world_pos)
	if _audio != null:
		_audio.cue(&"attack_physical")
	_flash_status(Color("78f7dc"))
	if _stage != null:
		IBDebugFx.spawn_hit_marker(_stage, world_pos, Color("78f7dc"))


func on_shield_break(world_pos: Vector3) -> void:
	_send_lan_feedback(LanFeedback.BREAK, world_pos)
	if _audio != null: _audio.cue(&"shield_break")
	_flash_status(BREAK_FX_COLOR)
	if _stage != null:
		IBDebugFx.spawn_hit_marker(_stage, world_pos, BREAK_FX_COLOR)


## Called by the resolver when a grab connects (and throws): a purple flash + marker at the grab point.
func on_grab(world_pos: Vector3) -> void:
	_send_lan_feedback(LanFeedback.GRAB, world_pos)
	if _audio != null: _audio.cue(&"attack_physical")
	_flash_status(GRAB_FX_COLOR)
	if _stage != null:
		IBDebugFx.spawn_hit_marker(_stage, world_pos, GRAB_FX_COLOR)


## A brief coloured note (the bootstrap's stand-in for a proc VFX): tint the status line by the hit's element.
func _flash_element(_world_pos: Vector3, element: int) -> void:
	_flash_status(Constants.ELEMENT_COLORS.get(element, Color.WHITE))


## Tint the status line a colour for a beat of feedback (element / counter / clash). Non-destructive — only
## the colour changes; the controls-hint text stays.
func _flash_status(col: Color) -> void:
	if _status_label != null:
		_status_label.add_theme_color_override("font_color", col)


## The fighter opposing `who` (the AI's target lookup + the hitbox skip-self).
func opponent_of(who: IBFighter) -> IBFighter:
	for f: IBFighter in _fighters:
		if is_instance_valid(f) and f != who:
			return f
	return null


## A fighter was KO'd (knocked past the blast bounds + respawned). Decrement its stocks; end the match
## when a fighter is out of stocks.
func on_fighter_ko(who: IBFighter) -> void:
	var idx := _fighters.find(who)
	if idx >= 0 and not _pending_kos.has(idx): _pending_kos.append(idx)

func _physics_process(delta: float) -> void:
	if _end_overlay != null or _fighters.is_empty(): return
	if _lan == null and _pause_overlay != null and not _training_step: return
	if _lan != null and (not _lan_started or _lan_seat > 0): return
	if not _training: _seconds_left = maxf(0.0, _seconds_left - delta)
	var kos := _pending_kos.duplicate()
	_pending_kos.clear()
	for idx: int in kos:
		if not _training: _stocks[idx] = maxi(0, _stocks[idx] - 1)
		if _audio != null: _audio.cue(&"creature_death")
		_send_lan_feedback(LanFeedback.KO, _fighters[idx].global_position)
	# Resolve all same-tick KOs before deciding the last remaining seat.
	for idx: int in kos:
		if _training or _stocks[idx] > 0:
			_fighters[idx].respawn()
		else:
			_fighters[idx].eliminate()
	if not _training and _finish_if_last_alive():
		return
	if _training_step:
		_training_step = false
		_training_steps += 1
		_fighters[0].local_input_suspended = false
		_vp.process_mode = Node.PROCESS_MODE_DISABLED
		if is_instance_valid(_step_button):
			_step_button.text = "Step Frame · %d" % _training_steps
	if not _training and _seconds_left <= 0.0:
		var winner := timeout_winner(_stocks, _fighters.map(func(fighter: IBFighter) -> float: return fighter.damage_model.damage_percent))
		_result_reason = "Time — tie, no victory awarded" if winner == -1 else "Time — stocks, then lower damage"
		_finish_round(winner)
		return
	if _lan != null:
		_lan_snapshot_tick += 1
		if _lan_snapshot_tick % 2 == 0:
			_lan.send_snapshot(_lan_view.capture(self))


func _finish_round(winner: int) -> void:
	_versus_winner = winner
	if _lan == null:
		_on_match_over(winner == 0)
		return
	_lan.finish(winner, _result_reason, _lan_view.capture(self))
	lan_finish(winner, _result_reason)

func _finish_if_last_alive() -> bool:
	var remaining := _stocks.count(0)
	if remaining < _stocks.size() - 1:
		return false
	var winner := -1
	for i: int in _stocks.size():
		if _stocks[i] > 0:
			winner = i
			break
	_result_reason = "Simultaneous KO — tie, no victory awarded" if winner < 0 else "Stocks depleted"
	_finish_round(winner)
	return true


func lan_drop_seat(seat: int) -> void:
	if _lan_seat != 0 or seat <= 0 or seat >= _fighters.size() or _stocks[seat] == 0:
		return
	_pending_kos.erase(seat)
	_stocks[seat] = 0
	_fighters[seat].eliminate()
	_status_label.text = "Player %d disconnected." % (seat + 1)
	_finish_if_last_alive()


static func timeout_winner(stocks: Array, damage: Array) -> int:
	var best := -1
	var tied := false
	for i: int in stocks.size():
		if int(stocks[i]) <= 0:
			continue
		if best < 0 or stocks[i] > stocks[best] or (stocks[i] == stocks[best] and float(damage[i]) < float(damage[best]) and not is_equal_approx(float(damage[i]), float(damage[best]))):
			best = i
			tied = false
		elif stocks[i] == stocks[best] and is_equal_approx(float(damage[i]), float(damage[best])):
			tied = true
	return -1 if tied else best


func _reset_training() -> void:
	for field: Node3D in spell_fields:
		if is_instance_valid(field):
			field.queue_free()
	spell_fields.clear()
	for reference: WeakRef in _projectiles:
		if is_instance_valid(reference.get_ref()): reference.get_ref().queue_free()
	_projectiles.clear()
	_pending_kos.clear()
	for f: IBFighter in _fighters:
		f.respawn()
		f.add_meter(100.0)
	_reset_player_intent()

func _on_pad_connection(device: int, connected: bool) -> void:
	if _local_versus and _fighters.size() == 2:
		if connected and _local_pad < 0:
			_local_pad = device
			config.local_pad = device
			_fighters[1].input.device = device
			_fighters[1].input.reset()
		if not connected and device == _local_pad:
			_local_pad = -1
			_fighters[1].input.device = -1
			_show_pause_menu()
		if is_instance_valid(_pause_overlay):
			_pause_overlay._resume_btn.disabled = _local_pad < 0
		if is_instance_valid(_pad_notice):
			_pad_notice.visible = _local_pad < 0
		return
	if not connected and _end_overlay == null:
		_show_pause_menu()


# ---------------------------------------------------------------------------
# End / pause
# ---------------------------------------------------------------------------

func _on_match_over(player_won: bool) -> void:
	if _end_overlay != null:
		return
	_reset_player_intent()
	if _touch != null: _touch.set_enabled(false)
	if _vp != null: _vp.process_mode = Node.PROCESS_MODE_DISABLED
	_ended_won = player_won
	if _audio != null: _audio.finish(player_won)
	if _lan == null and not _local_versus:
		_settle(player_won)
	_present_result()

func _present_result() -> void:
	if is_instance_valid(_end_overlay): _end_overlay.queue_free()
	var saved: bool = _lan != null or _local_versus or _settlement.get("saved", false)
	var opts: Dictionary = _result_opts(_ended_won)
	opts["continue_label"] = "Return to Menu" if saved else "Leave Without Saving"
	opts["show_retry"] = not saved
	opts["retry_label"] = "Retry Save"
	opts["reward_lines"] = [str(_settlement.get("error", ""))] if not saved else ["Progress saved" if _settlement.get("qualified", false) else "Practice result"]
	if _lan != null or _local_versus:
		opts["reward_lines"] = [] if _lan_interrupted else (["Local Versus"] if _local_versus else ["LAN practice"])
	var overlay := MatchResultOverlay.new()
	add_child(overlay)
	overlay.setup(_ended_won, opts)
	if _lan_interrupted:
		overlay.set_result(false, "Disconnected")
	elif _lan != null and _lan_winner < 0:
		overlay.set_result(false, "Draw")
	elif _local_versus:
		overlay.set_result(_versus_winner >= 0, "Draw" if _versus_winner < 0 else "Player %d wins" % (_versus_winner + 1))
	overlay.retry_requested.connect(func() -> void:
		_settle(_ended_won)
		_present_result())
	overlay.continue_requested.connect(func() -> void: _emit_finished(_ended_won, true))
	if saved and _lan == null and (not _local_versus or _local_pad >= 0):
		var rematch := overlay.add_action("Rematch", false)
		rematch.pressed.connect(func() -> void: rematch_requested.emit(config.duplicate(true)))
	_end_overlay = overlay

## This match's numbers, laid into the shared end-of-match screen's three columns: what happened
## (review), what the stocks came to (spoils), and what the fight banked (rewards). See
## `shared/ui/match_result_overlay.gd`. A stage is rebuilt from the menu, so there is no Retry.
func _result_opts(player_won: bool) -> Dictionary:
	if _fighters.size() > 2:
		var rows := []
		for i: int in _fighters.size():
			rows.append([_name_labels[i].text, str(_stocks[i]), _percent_of(i)])
		return {"context": TEXT_CONTEXT, "note": _result_reason,
			"review_headings": ["FIGHTER", "STOCKS", "DAMAGE"], "review_rows": rows,
			"rewards_empty": "LAN practice"}
	var names: Array[String] = ["You", "Opponent"]
	for i: int in range(mini(_fighters.size(), names.size())):
		if i < _name_labels.size() and _name_labels[i] != null and _name_labels[i].text != "":
			names[i] = _name_labels[i].text
	var other := 1 - _lan_seat
	if _lan_seat > 0: names.reverse()
	var kos_dealt: int = _start_stocks - _stock_of(other)
	var kos_taken: int = _start_stocks - _stock_of(_lan_seat)
	return {
		"context": TEXT_CONTEXT,
		"continue_label": "Return to Menu",
		"show_retry": false,
		"subtitle": "%s vs %s" % [names[0], names[1]],
		"note": _result_reason,
		"note_color": Color.WHITE,
		"review_headings": ["STAT", "PLAYER 1", "PLAYER 2"] if _local_versus else ["STAT", "YOU", "OPPONENT"],
		"review_rows": [
			["Stocks Left", str(_stock_of(_lan_seat)), str(_stock_of(other))],
			["KOs Landed", str(kos_dealt), str(kos_taken)],
			["Damage Taken", _percent_of(_lan_seat), _percent_of(other)],
		],
		"spoils_lines": [{
			"text": "%d of %d stocks taken." % [kos_dealt, _start_stocks],
			"color": MatchResultOverlay.WIN_COLOR if player_won else MatchResultOverlay.LOSE_COLOR,
		}],
		"rewards_empty": "Brawl matches bank no spoils yet.",
	}


func _stock_of(index: int) -> int:
	return _stocks[index] if index < _stocks.size() else 0


## A fighter's live damage percent as the HUD prints it, or "—" once the fighter is gone.
func _percent_of(index: int) -> String:
	if index >= _fighters.size():
		return "—"
	var f: IBFighter = _fighters[index]
	if not is_instance_valid(f) or f.damage_model == null:
		return "—"
	return "%d%%" % roundi(f.damage_model.damage_percent)


func _emit_finished(won: bool, allow_unsaved: bool = false) -> void:
	if _finished_emitted: return
	if not allow_unsaved and not _run.is_empty() and not _settlement.get("saved", false):
		_settle(won)
		if not _settlement.get("saved", false):
			if _end_overlay == null: _on_match_over(won)
			return
	_finished_emitted = true
	match_finished.emit(_stage_id(), won)


func _stage_id() -> StringName:
	return stage_def.id if stage_def != null else &"ib_skybridge"


# ---------------------------------------------------------------------------
# No-roster fallback (so an empty roster shows a clear message instead of an empty stage)
# ---------------------------------------------------------------------------

func _show_no_roster() -> void:
	if _status_label != null:
		_status_label.text = "No Icons rostered — add fighters from the DECK / FIGHTER ROSTER first."


# ---------------------------------------------------------------------------
# Pause / back
# ---------------------------------------------------------------------------

## Esc/back hook from the CyberGIRL (and the menu's standalone _unhandled_input). Closes the pause menu
## if open, else toggles it; only the pause menu's Exit (or the end screen) actually leaves the match.
func handle_back() -> bool:
	if _end_overlay != null:
		_emit_finished(_ended_won, _settlement.get("saved", false))
		return true
	if _pause_overlay != null:
		_resume_from_pause()
	else:
		_show_pause_menu()
	return true


func _show_pause_menu() -> void:
	if _pause_overlay != null or _end_overlay != null:
		return
	_reset_player_intent()
	if _touch != null: _touch.set_enabled(false)
	# Freeze the fighters while paused (camera + HUD keep running, they live outside the SubViewport world).
	if _vp != null and _lan == null:
		_vp.process_mode = Node.PROCESS_MODE_DISABLED
	if _particle_layer != null: _particle_layer.process_mode = Node.PROCESS_MODE_DISABLED

	# The shared pause menu, plus this screen's one distinctive entry. The bespoke panel this
	# replaced also used its own dark stylebox rather than MenuStyle's popup frame, so the Brawl
	# pause menu did not even match the other mini-games' chrome.
	var overlay := PauseOverlay.new()
	add_child(overlay)
	overlay.setup(TEXT_CONTEXT, "Exit Match")
	overlay.resumed.connect(_resume_from_pause)
	overlay.quit_requested.connect(func() -> void: _emit_finished(false))

	if _lan != null:
		var notice := Label.new()
		notice.text = "LAN match continues while this menu is open."
		notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UITextStandard.attach(notice, UITextStandard.Role.BODY, {"context": TEXT_CONTEXT})
		overlay.add_extra(notice)
		_pause_overlay = overlay
		if _lan_seat == 0 and _fighters.size() >= 2:
			_fighters[0].local_input_suspended = true
		return

	if _local_versus:
		overlay._resume_btn.disabled = _local_pad < 0
		_pad_notice = Label.new()
		_pad_notice.text = "Reconnect a controller for Player 2."
		_pad_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UITextStandard.attach(_pad_notice, UITextStandard.Role.BODY, {"context": TEXT_CONTEXT})
		overlay.add_extra(_pad_notice)
		_pad_notice.visible = _local_pad < 0
	elif not _training:
		var ai_toggle := CheckButton.new()
		ai_toggle.text = "AI Opponent"
		ai_toggle.button_pressed = _ai_enabled
		ai_toggle.toggled.connect(_set_ai_enabled)
		UITextStandard.attach(ai_toggle, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": TEXT_CONTEXT})
		overlay.add_extra(ai_toggle)
	if _training:
		var drill := ThemedDropdown.make(TEXT_CONTEXT)
		for name_text: String in ["Dummy · Idle", "Dummy · Jump", "Dummy · Guard", "Dummy · Fight"]:
			drill.add_item(name_text)
		drill.selected = _dummy_drill
		drill.item_selected.connect(_set_dummy_drill)
		drill.custom_minimum_size.y = 48.0
		overlay.add_extra(drill)
		_step_button = _menu_button("Step Frame · %d" % _training_steps)
		_step_button.pressed.connect(_step_training_frame)
		overlay.add_extra(_step_button)
		var boxes := CheckButton.new()
		boxes.text = "Show Hit + Hurt Boxes / Timing"
		boxes.button_pressed = _debug_hitboxes
		boxes.toggled.connect(func(on: bool) -> void: _debug_hitboxes = on)
		UITextStandard.attach(boxes, UITextStandard.Role.BODY, {"context": TEXT_CONTEXT})
		overlay.add_extra(boxes)
		var reset := _menu_button("Reset Fighters + Meter")
		reset.pressed.connect(_reset_training)
		overlay.add_extra(reset)
		var damage := HBoxContainer.new()
		for amount: int in [0, 50, 100]:
			var button := Button.new()
			button.text = "Foe %d%%" % amount
			MenuStyle.style_menu_button(button, 18, 110, 44)
			button.pressed.connect(func() -> void:
				if _fighters.size() > 1: _fighters[1].damage_model.damage_percent = amount)
			damage.add_child(button)
		overlay.add_extra(damage)

	_pause_overlay = overlay


## Enable/disable the AI opponent (mirrored onto every non-player fighter). Off → the AI idles.
func _set_dummy_drill(mode: int) -> void:
	if not _training or _fighters.size() < 2:
		return
	_dummy_drill = mode as IBFighterAI.Drill
	_fighters[1].input.drill = _dummy_drill
	_set_ai_enabled(_dummy_drill == IBFighterAI.Drill.COMBAT)


func _step_training_frame() -> void:
	if not _training or _pause_overlay == null or _training_step:
		return
	_training_step = true
	_fighters[0].local_input_suspended = true
	_vp.process_mode = Node.PROCESS_MODE_INHERIT


func _set_ai_enabled(on: bool) -> void:
	_ai_enabled = on
	if not on and not _run.is_empty(): IconBrawlSaveManager.mark_run_assisted(_run)
	for f: IBFighter in _fighters:
		if is_instance_valid(f) and not f.is_human_controlled():
			f.ai_enabled = on


func _resume_from_pause() -> void:
	if _pause_overlay == null or (_local_versus and _local_pad < 0):
		return
	# PauseOverlay frees itself when its own Resume/Quit/Esc fires, but handle_back() also routes
	# here with the overlay still alive — so free it only if it is not already on its way out.
	if is_instance_valid(_pause_overlay) and not _pause_overlay.is_queued_for_deletion():
		_pause_overlay.queue_free()
	_pause_overlay = null
	_training_step = false
	if _training and not _fighters.is_empty(): _fighters[0].local_input_suspended = false
	_reset_player_intent()
	if _touch != null: _touch.set_enabled(not _local_versus and (_lan == null or _lan_started))
	if _vp != null and (_lan == null or _lan_started):
		_vp.process_mode = Node.PROCESS_MODE_INHERIT
	if _lan != null and _lan_seat == 0 and _fighters.size() >= 2:
		_fighters[0].local_input_suspended = false
	if _particle_layer != null: _particle_layer.process_mode = Node.PROCESS_MODE_INHERIT


func _menu_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	MenuStyle.style_menu_button(b, 22, 260, 46)
	return b


func _reset_player_intent() -> void:
	# Snapshot held physical actions before releasing the shared action state.
	# AI recovery gestures are also discarded across a modal interruption.
	for fighter: IBFighter in _fighters:
		if fighter.input != null and not fighter.remote_controlled:
			fighter.cancel_charge()
			fighter.input.reset()
			fighter.clear_buffered_input()
	for action: StringName in IBPlayerInput.TAUNT_ACTIONS + [&"brawl_move_left", &"brawl_move_right", &"brawl_aim_up", &"brawl_jump", &"brawl_drop", &"brawl_attack_weak", &"brawl_attack_strong", &"brawl_special", &"brawl_shield", &"brawl_dodge", &"brawl_grab"]:
		Input.action_release(action)

func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		_using_pad = true
	elif event is InputEventKey:
		_using_pad = false
	if _status_label != null and not (_training and _debug_hitboxes):
		var labels: Array[String] = []
		for action: StringName in [&"brawl_jump", &"brawl_aim_up", &"brawl_attack_weak", &"brawl_attack_strong", &"brawl_special"]:
			labels.append(MiniGameSettings.get_joy_label(&"brawl", action) if _using_pad else MiniGameSettings.get_key_label(&"brawl", action))
		_status_label.text = "Jump %s · Aim Up %s · Weak %s · Strong %s · Special %s" % labels
	if _end_overlay != null or _pause_overlay != null: return
	for action: StringName in IBPlayerInput.TAUNT_ACTIONS + [&"brawl_attack_weak", &"brawl_attack_strong", &"brawl_special", &"brawl_shield", &"brawl_dodge", &"brawl_grab"]:
		if event.is_action(action):
			get_viewport().set_input_as_handled()
			return

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_inside_tree() and not is_queued_for_deletion() and _vp != null and _end_overlay == null:
		_reset_player_intent()
		if _touch != null: _touch.set_enabled(false)
		if _lan == null: _vp.process_mode = Node.PROCESS_MODE_DISABLED
		_show_pause_menu.call_deferred()


func _settle(won: bool) -> void:
	if _settlement.get("saved", false): return
	_settlement = IconBrawlSaveManager.settle_run(_run, won)


func spawn_projectile(owner: IBFighter, hb: Dictionary) -> void:
	var alive: Array[WeakRef] = []
	var count := 0
	for reference: WeakRef in _projectiles:
		var p: Node = reference.get_ref()
		if is_instance_valid(p) and not p.is_queued_for_deletion():
			alive.append(reference)
			if p.owner_fighter == owner: count += 1
	_projectiles = alive
	if count >= 4 or _projectiles.size() >= LanView.PROJECTILE_LIMIT: return
	var projectile = load("res://icon_brawl/scripts/sim/ib_projectile.gd").new()
	_vp.add_child(projectile)
	projectile.configure(owner,self,hb)
	_projectile_id += 1
	projectile.network_id = _projectile_id
	_projectiles.append(weakref(projectile))

func present_cast(pos: Vector3, element: int, presentation: Dictionary) -> void:
	_send_lan_feedback(LanFeedback.CAST, pos, element, false, presentation)
	_present_particle(pos,element,str(presentation.get("cast_particle", "")))
	if _audio != null: _audio.cue(StringName(presentation.get("cast_sound", "")))

func _present_particle(pos: Vector3, _element: int, id: String) -> void:
	if id in ["", "__none__"] or _particle_layer == null or not ParticleQuality.can_spawn(&"brawl"): return
	var preset: Resource = ParticlePresetLibrary.load_by_id(id,&"brawl")
	if preset == null:
		ImpactBurst.spawn(_stage,pos,_element,1.0,1.0,&"brawl")
		return
	var effect = load("res://icon_brawl/scripts/render/ib_particle_effect.gd").new()
	_particle_layer.add_child(effect)
	effect.configure(preset,pos,_camera,_vp_container)


func are_allies(a: IBFighter, b: IBFighter) -> bool:
	return a == b or (a.team >= 0 and a.team == b.team)


func spawn_spell_field(owner: IBFighter, shape: int, center: Vector3, hit: Dictionary, duration: float, healing: bool) -> void:
	_prune_spell_fields()
	if spell_fields.size() >= FIELD_LIMIT:
		return
	var field = load("res://icon_brawl/scripts/sim/ib_spell_field.gd").new()
	_vp.add_child(field)
	_field_id += 1
	field.network_id = _field_id
	field.configure(owner, shape, center, hit, duration, healing)
	spell_fields.append(field)


func _prune_spell_fields() -> void:
	spell_fields.assign(spell_fields.filter(func(field): return is_instance_valid(field) and not field.is_queued_for_deletion()))


func resolve_spell_fields(delta: float, resolver: IBCombatResolver) -> void:
	_prune_spell_fields()
	for field in spell_fields:
		field.resolve(delta, resolver, _fighters)


func intercept_spell_projectile(shot: Node3D) -> bool:
	for field in spell_fields:
		if not is_instance_valid(field) or field.is_queued_for_deletion() or field.shape != SpellVisual.BARRIER or not is_instance_valid(field.caster):
			continue
		if are_allies(field.caster, shot.owner_fighter) or field.contains(shot.previous_position):
			continue
		var closest := Geometry3D.get_closest_point_to_segment(field.global_position, shot.previous_position, shot.global_position)
		if field.contains(closest):
			on_blocked(closest)
			return true
	return false


func arcane_protects(target: IBFighter, attacker: IBFighter) -> bool:
	for field in spell_fields:
		if is_instance_valid(field) and not field.is_queued_for_deletion() and field.shape == SpellVisual.BARRIER and is_instance_valid(field.caster):
			if are_allies(field.caster, target) and not are_allies(target, attacker) and field.contains(target.hurt_center()) and not field.contains(attacker.hurt_center()):
				return true
	return false


func resolve_projectiles(resolver: Node) -> void:
	# Projectile transport publishes its segment at priority 90. The resolver owns
	# contacts after strike/grab arbitration, including projectiles whose owner is stunned.
	for reference: WeakRef in _projectiles:
		var projectile: Node=reference.get_ref()
		if is_instance_valid(projectile):projectile.resolve_contact(resolver)


func lan_begin() -> void:
	_lan_started = true
	_vp.process_mode = Node.PROCESS_MODE_INHERIT
	_touch.set_enabled(_pause_overlay == null)
	_status_label.text = "LAN · You are Player %d" % (_lan_seat + 1)


func lan_accepts_local_input() -> bool:
	return _lan_started and _pause_overlay == null and _end_overlay == null and _stocks[_lan_seat] > 0


func lan_apply_snapshot(snapshot: Array, final := false) -> void:
	_lan_view.apply(self, snapshot, final)


func lan_finish(winner: int, reason: String) -> void:
	_result_reason = reason
	_lan_winner = winner
	if is_instance_valid(_pause_overlay):
		_pause_overlay.hide()
		_pause_overlay.queue_free()
		_pause_overlay = null
	_on_match_over(winner == _lan_seat)


func _on_lan_interrupted(message: String) -> void:
	_lan_interrupted = true
	lan_finish(-1, message)


func _send_lan_feedback(kind: int, point: Vector3, element := 0, counter := false, cues := {}) -> void:
	if _lan != null and _lan_seat == 0:
		_lan.send_feedback(kind, point, element, counter, cues)


func play_fighter_sound(cue: StringName) -> void:
	_audio.cue(cue)
	_send_lan_feedback(LanFeedback.SOUND, Vector3.ZERO, 0, false, {"cast_sound": String(cue)})


func lan_present_feedback(kind: int, point: Vector3, element: int, counter: bool, cues: Dictionary) -> void:
	if not point.is_finite() or element < 0 or element > 10:
		return
	match kind:
		LanFeedback.HIT: on_hit_connected(point, element, counter, cues)
		LanFeedback.CLASH: on_clash(point)
		LanFeedback.BLOCK: on_blocked(point)
		LanFeedback.BREAK: on_shield_break(point)
		LanFeedback.GRAB: on_grab(point)
		LanFeedback.CAST: present_cast(point, element, cues)
		LanFeedback.KO: _audio.cue(&"creature_death")
		LanFeedback.TIMED_GUARD: on_timed_guard(point)
		LanFeedback.SOUND: _audio.cue(StringName(cues.get("cast_sound", "")))
