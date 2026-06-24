## IBMatchController — the Icon Brawl match: a nested SubViewport (own_world_3d) holding the 2.5D stage
## + the side camera + the fighters, with a thin HUD drawn over it (a per-fighter damage-% readout, the
## Smash launch meter) and an ESC pause menu. Reports match_finished(stage_id, won) when the player
## leaves / the match is decided.
##
## Mirrors EIMatchController's structure (SubViewportContainer rendering + a STOP input-catcher Control,
## the setup(config) / match_finished / handle_back() contract) but for a side-on platform fighter: the
## controller owns the hitbox resolution (apply_hitbox) so a fighter's attack pulse can be tested against
## the opponent without a full Area3D physics-layer dance. The scene tree is built in code (no editor to
## author a complex .tscn safely), so ib_match.tscn is a bare Control with this script.
class_name IBMatchController
extends Control

signal match_finished(stage_id: StringName, won: bool)

## A KO past these many times ends the match (best-of: first to deplete the opponent's stocks wins).
const START_STOCKS: int = 3

## Clearance kept between the bottom damage-% panels and the screen edge so their stacked lines (name /
## percent / stocks) never spill off the bottom of the screen.
const HUD_SAFE_BOTTOM: float = 32.0

var config: Dictionary = {}
var stage_def: IBStageDef = null

var _vp_container: SubViewportContainer = null
var _vp: SubViewport = null
var _input_catcher: Control = null
var _stage: IBStage = null
var _camera: IBSideCamera = null

## The live fighters: [0] = player, [1] = AI opponent. KO stocks parallel this.
var _fighters: Array[IBFighter] = []
var _stocks: Array[int] = []

var _hud: Control = null
## Per-fighter damage-% readout labels (parallel to _fighters).
var _percent_labels: Array[Label] = []
var _stock_labels: Array[Label] = []
var _status_label: Label = null

var _pause_overlay: Control = null
var _end_overlay: Control = null
var _ended_won: bool = false


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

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

	# A STOP Control above the viewport but below the HUD catches any stray world clicks (none are used
	# in the bootstrap — fighters read the keyboard directly — but it matches the EI pattern and keeps
	# the parent PanelContainer from swallowing future input).
	_input_catcher = Control.new()
	_input_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_input_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_input_catcher)


## Called by IBMainController after instantiation (mirrors EI's match setup contract).
func setup(cfg: Dictionary) -> void:
	config = cfg
	stage_def = IBStageLibrary.get_stage(StringName(cfg.get("stage_id", &"ib_skybridge")))
	if stage_def == null:
		var all: Array[IBStageDef] = IBStageLibrary.stages()
		if not all.is_empty():
			stage_def = all[0]

	_build_world()
	_spawn_fighters()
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


## Spawn the player fighter + an AI opponent from the rostered Icons (falling back to the S25 pool).
func _spawn_fighters() -> void:
	var roster: Array[CardDefinition] = _resolve_roster()
	if roster.is_empty():
		_show_no_roster()
		return

	var player_card: CardDefinition = roster[0]
	var foe_card: CardDefinition = roster[1] if roster.size() > 1 else roster[0]

	var floor_top: Vector3 = _stage.main_floor_top() if _stage != null else Vector3.ZERO

	var player := IBFighter.new()
	_vp.add_child(player)
	player.global_position = floor_top + Vector3(-3.0, 1.0, 0.0)
	player.setup(player_card, true, self, _stage)

	var foe := IBFighter.new()
	_vp.add_child(foe)
	foe.global_position = floor_top + Vector3(3.0, 1.0, 0.0)
	foe.setup(foe_card, false, self, _stage)

	_fighters = [player, foe]
	_stocks = [START_STOCKS, START_STOCKS]


## The Icons to field: the player's rostered fighters first, padded from the S25 Icon pool so there are
## always at least two distinct brawlers.
func _resolve_roster() -> Array[CardDefinition]:
	var out: Array[CardDefinition] = []
	var seen: Dictionary = {}
	for id: StringName in IconBrawlSaveManager.get_deck():
		var card: CardDefinition = CardDatabase.get_card(id)
		if card != null and not seen.has(card.id):
			out.append(card)
			seen[card.id] = true
	if out.size() < 2:
		for card: CardDefinition in IconUnitProfile.icon_cards(config.get("season_filter", [Constants.Season.S25])):
			if card != null and not seen.has(card.id):
				out.append(card)
				seen[card.id] = true
			if out.size() >= 2:
				break
	return out


# ---------------------------------------------------------------------------
# HUD (per-fighter damage-% readout)
# ---------------------------------------------------------------------------

func _build_hud() -> void:
	var hud := Control.new()
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(hud)
	_hud = hud

	# Two damage readouts along the bottom (player left, AI right) — the Smash percent display.
	for i: int in 2:
		var panel := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.06, 0.09, 0.85)
		sb.set_corner_radius_all(8)
		sb.set_content_margin_all(10)
		panel.add_theme_stylebox_override("panel", sb)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Anchor each readout to its bottom corner and grow UPWARD from a safe margin, so the stacked
		# name / percent / stock lines always fit on-screen instead of spilling off the bottom.
		panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT if i == 0 else Control.PRESET_BOTTOM_RIGHT)
		panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
		panel.offset_bottom = -HUD_SAFE_BOTTOM
		if i == 0:
			panel.offset_left = 48.0
		else:
			panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			panel.offset_right = -48.0
		hud.add_child(panel)

		var col := VBoxContainer.new()
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(col)

		var name_label := Label.new()
		name_label.text = "Fighter %d" % (i + 1)
		name_label.add_theme_font_size_override("font_size", 16)
		name_label.add_theme_color_override("font_color", Color(0.8, 0.85, 0.95))
		col.add_child(name_label)

		var pct := Label.new()
		pct.text = "0%"
		pct.add_theme_font_size_override("font_size", 40)
		pct.add_theme_color_override("font_color", Color.WHITE)
		col.add_child(pct)
		_percent_labels.append(pct)

		var stock := Label.new()
		stock.text = "Stocks: %d" % START_STOCKS
		stock.add_theme_font_size_override("font_size", 15)
		stock.add_theme_color_override("font_color", Color(0.7, 0.78, 0.9))
		col.add_child(stock)
		_stock_labels.append(stock)

	_status_label = Label.new()
	_status_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_status_label.position = Vector2(-200.0, 20.0)
	_status_label.custom_minimum_size = Vector2(400.0, 0.0)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 18)
	_status_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.7))
	_status_label.text = "A/D move · W jump (×2) · J jab (jab→cross) · K hook · L special · Space shield · S down/drop"
	hud.add_child(_status_label)


func _refresh_hud() -> void:
	for i: int in _fighters.size():
		var f: IBFighter = _fighters[i]
		if not is_instance_valid(f) or f.damage_model == null:
			continue
		if i < _percent_labels.size():
			var pct: float = f.damage_model.damage_percent
			_percent_labels[i].text = "%d%%" % int(round(pct))
			# Red zone (hp*10): the readout glows red as a danger cue (any non-basic hit now KOs).
			_percent_labels[i].add_theme_color_override("font_color",
				Color(1.0, 0.3, 0.25) if f.damage_model.is_red_zone() else _percent_color(pct))
		if i < _stock_labels.size() and i < _stocks.size():
			_stock_labels[i].text = "Stocks: %d" % _stocks[i]
		if i < _percent_labels.size() and is_instance_valid(f) and f.definition != null:
			# Name the readout panel after the fighter's card (parent VBox → name label is child 0).
			var col: Node = _percent_labels[i].get_parent()
			if col != null and col.get_child_count() > 0 and col.get_child(0) is Label:
				(col.get_child(0) as Label).text = f.definition.card_name


## White → yellow → orange as damage climbs (before the red-zone flip handled in _refresh_hud).
func _percent_color(pct: float) -> Color:
	var t: float = clampf(pct / 150.0, 0.0, 1.0)
	return Color(1.0, lerpf(1.0, 0.55, t), lerpf(1.0, 0.2, t))


# ---------------------------------------------------------------------------
# Tick
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _camera != null:
		var positions: Array = []
		for f: IBFighter in _fighters:
			if is_instance_valid(f):
				positions.append(Vector2(f.global_position.x, f.global_position.y))
		_camera.track(positions, delta)
	_refresh_hud()


# ---------------------------------------------------------------------------
# Hitbox resolution (called by a fighter when it spawns an attack pulse)
# ---------------------------------------------------------------------------

## A fighter (`attacker`) spawned an attack hitbox centred at `world_pos` (radius `radius`). Apply the
## hit to any OTHER fighter whose body falls inside the sphere: route strength + element + knock_dir into
## that fighter's take_hit (its shield soaks, percent accrues, knockback launches). Bootstrap-simple: a
## single proximity test, not Area3D physics callbacks.
func apply_hitbox(attacker: IBFighter, world_pos: Vector3, radius: float, strength: float, element: int, _kind: int, knock_dir: Vector3) -> void:
	for f: IBFighter in _fighters:
		if not is_instance_valid(f) or f == attacker:
			continue
		# Torso point of the target (the hitbox is aimed at body height).
		var target: Vector3 = f.global_position + Vector3(0.0, 0.9, 0.0)
		if world_pos.distance_to(target) <= radius + 0.5:
			f.take_hit(strength, element, knock_dir)
			_flash_element(world_pos, element)


## A brief coloured note at the hit point (the bootstrap's stand-in for an element proc VFX).
func _flash_element(_world_pos: Vector3, element: int) -> void:
	# Tint the status line by the hit's element so the player gets feedback on a special's element.
	if _status_label == null:
		return
	var col: Color = Constants.ELEMENT_COLORS.get(element, Color.WHITE)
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
	var idx: int = _fighters.find(who)
	if idx < 0 or idx >= _stocks.size():
		return
	_stocks[idx] = maxi(_stocks[idx] - 1, 0)
	_refresh_hud()
	if _stocks[idx] <= 0:
		# Player is index 0: the player wins when the OPPONENT (idx 1) runs out.
		_on_match_over(idx != 0)


# ---------------------------------------------------------------------------
# End / pause
# ---------------------------------------------------------------------------

func _on_match_over(player_won: bool) -> void:
	if _end_overlay != null:
		return
	_ended_won = player_won
	_end_overlay = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.11, 0.95)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(20)
	_end_overlay.add_theme_stylebox_override("panel", sb)
	_end_overlay.set_anchors_preset(Control.PRESET_CENTER)
	_end_overlay.position = Vector2(-170.0, -90.0)
	_end_overlay.custom_minimum_size = Vector2(340.0, 160.0)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	_end_overlay.add_child(vb)
	var title := Label.new()
	title.text = "VICTORY" if player_won else "DEFEAT"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color(0.3, 1.0, 0.4) if player_won else Color(1.0, 0.3, 0.3))
	vb.add_child(title)
	var ret := _menu_button("Return to Menu")
	ret.pressed.connect(func() -> void: _emit_finished(player_won))
	vb.add_child(ret)
	add_child(_end_overlay)


func _emit_finished(won: bool) -> void:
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
		_emit_finished(_ended_won)
		return true
	if _pause_overlay != null:
		_resume_from_pause()
	else:
		_show_pause_menu()
	return true


func _show_pause_menu() -> void:
	if _pause_overlay != null:
		return
	# Freeze the fighters while paused (camera + HUD keep running, they live outside the SubViewport world).
	if _vp != null:
		_vp.process_mode = Node.PROCESS_MODE_DISABLED

	var overlay := Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	_pause_overlay = overlay

	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(dim)

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.08, 0.12, 0.97)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-170.0, -110.0)
	panel.custom_minimum_size = Vector2(340.0, 220.0)
	overlay.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	panel.add_child(vb)

	var title := Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color.WHITE)
	vb.add_child(title)

	var resume := _menu_button("Resume")
	resume.pressed.connect(_resume_from_pause)
	vb.add_child(resume)

	var quit := _menu_button("Exit Match")
	MenuStyle.style_exit_button(quit)
	quit.pressed.connect(func() -> void: _emit_finished(false))
	vb.add_child(quit)


func _resume_from_pause() -> void:
	if _pause_overlay == null:
		return
	_pause_overlay.queue_free()
	_pause_overlay = null
	if _vp != null:
		_vp.process_mode = Node.PROCESS_MODE_INHERIT


func _menu_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	MenuStyle.style_menu_button(b, 22, 260, 46)
	return b
