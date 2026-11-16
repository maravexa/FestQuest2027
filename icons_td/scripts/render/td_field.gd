## TDField — the interactive play surface for an IconsTD match.
##
## A full-rect Control that (a) drives the TDEngine simulation each frame, (b) renders the
## grid, path, towers, and creeps via _draw, and (c) handles mouse input for placing/selling
## towers. Kept in the Control tree (no Node2D / viewport) so it composes cleanly under the
## CyberGIRL content viewport.
##
## Combat feedback reuses the Icons & Minions overlays wholesale: a tower hit is drawn by the shared
## AttackArrowsOverlay (element colour × damage-type silhouette, thickness scaling with the damage —
## the same look the card game draws) and a FloatingCombatText number on the creep reports exactly
## what landed — damage / shield-absorbed / RESIST / DODGE / heal — driven off the engine's
## hit_landed signal. (The engine no longer renders its own projectiles.) The audio half of the same
## signal is TDBattleAudioPresenter's.
class_name TDField
extends Control

const InputGuard = preload("res://shared/util/gameplay_input_guard.gd")

const TDPresentation = preload("res://icons_td/scripts/render/td_authored_presentation.gd")

## Emitted after a successful placement so the HUD can refresh affordability, and when the player
## selects an existing tower (to surface its stats). A SALE is `tower_sold` rather than a second
## `tower_placed`: both refresh the HUD identically, but they are opposite actions and a presenter
## that sounds a deployment must not also sound the sale that undid it.
signal tower_placed
## Presentation payload for a successful player deployment; the existing board-change
## signal keeps its zero-argument contract for HUD consumers.
signal tower_deployed(card: CardDefinition)
signal tower_sold
## Emitted when a right-click flips a placed tower's stance (ATTACK ⇄ DEFENSE). Right-click is not a
## Button, so nothing else would make the flip audible.
signal tower_stance_toggled
signal tower_selected(tower: TDTower)
signal placement_rejected(reason: String)
signal selection_changed(card: CardDefinition)
signal selected_tower_changed(tower: TDTower)

var _recall_source: Dictionary = {}
var _special_cursor: Vector2 = Vector2.ZERO

# In-world colors are defined once in TDPalette (shared with the Map Editor's TDMapGrid) and aliased
# here so the dynamic _draw routines keep their familiar names while the literals live in a single
# place. (The static board's own colors — BG/GRID/BUILD/PATH/PATH_EDGE/SPAWN/BASE — now live with its
# drawing in TDBoardLayer, which reads TDPalette directly.)
const COLOR_VIBRANT_GREEN: Color = TDPalette.VIBRANT_GREEN
const COLOR_VIBRANT_RED: Color = TDPalette.VIBRANT_RED
const COLOR_RANGE: Color = TDPalette.RANGE
const COLOR_DEFENSE: Color = TDPalette.DEFENSE    # DEFENSE-stance tower border / marker
const COLOR_VALID: Color = TDPalette.VALID
const COLOR_INVALID: Color = TDPalette.INVALID

## One portrait border thickness shared by towers (ATTACK stance) and creeps, so the two read as the
## same family of framed photos. A DEFENSE tower bumps it slightly to carry the extra cyan cue.
const PORTRAIT_BORDER_WIDTH: float = 2.0
const PORTRAIT_BORDER_WIDTH_DEFENSE: float = 3.0
## Tower hit tracers reuse the Icons & Minions flash arrow but at a fraction of its lifetime, so the
## rapid tower fire reads as snappy zaps instead of piling up 2-second beams.
const TRACER_DURATION_SCALE: float = 0.4

## Floating-combat-text colours, matching the Icons & Minions match (DODGE light-grey, shield blue,
## heal green); damage numbers colour by element via CombatTextPalette.
const DODGE_TEXT_COLOR: Color = Color("#CCCCCC")
const SHIELD_TEXT_COLOR: Color = Color("#4488FF")
const HEAL_TEXT_COLOR: Color = Color("#44FF44")
## Amber "STUN" callout floated when a melee tower hit halts a creep (50% ATTACK / 100% DEFENSE).
const STUN_TEXT_COLOR: Color = Color("#FFD54F")
## Orange "CRIT" callout floated when a ranged tower shot crits (+50% damage; 25% ATTACK / 50% DEFENSE).
const CRIT_TEXT_COLOR: Color = Color("#FF7043")

var engine: TDEngine = null
## Shared Icons & Minions combat-feedback overlays (full-rect children, mouse-transparent): the
## damage tracer and the floating damage/heal/dodge numbers, driven by the engine's hit_landed signal.
var _attack_arrows: AttackArrowsOverlay = null
var _floating_text: FloatingCombatText = null
## The Icon the player has armed for placement (from the tower palette), or null.
var selected_card: CardDefinition = null
## Simulation speed multiplier (1x / 2x fast-forward), driven by the HUD.
var time_scale: float = 1.0

var _hover_cell: Vector2i = Vector2i(-1, -1)
var _selected_tower: TDTower = null
## Cache of resolved card-art textures, keyed by card_id, to avoid re-lookups per frame.
var _art_cache: Dictionary = {}
## Cache of resolved per-cell override textures, keyed by res:// path.
var _cell_tex_cache: Dictionary = {}

## The hover/click info popup (its node, target bookkeeping, hit-testing, and positioning) is owned
## by TDPreviewController — TDField just forwards the cursor + armed state to it each frame.
var _preview: TDPreviewController = null
## The static board (background, grid, path) drawn behind us; repaints only on relayout, so an active
## wave's per-frame redraw doesn't re-rasterize the whole grid. See TDBoardLayer.
var _board_layer: TDBoardLayer = null

## Touch-only long-press tracker (the right-click stand-in — stance toggle / clear the armed
## card); null on mouse-driven desktops. Same pattern as the TCG's CardSlot.
var _long_press: UITouch.LongPressTracker = null
## Where the current touch press landed, so the long-press acts on the cell under the FINGER.
var _touch_press_pos: Vector2 = Vector2.ZERO
var _controller_cursor: bool = false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(_on_resized)
	# Touchscreens have no right button, so press-and-hold stands in for it: hold a tower to flip
	# its stance, hold with a card armed to disarm it. The tap itself commits on release. Selling
	# is also available through the selected-tower HUD action.
	if UITouch.is_touch_device():
		_long_press = UITouch.LongPressTracker.new()
		_long_press.on_long_press = func() -> void:
			if engine != null:
				_handle_right_click(engine.world_to_cell(_touch_press_pos), false)
	# Static board first (drawn behind us via show_behind_parent), then the combat-feedback overlays,
	# then the info popup last so the popup draws on top of the tracers/numbers (tree order; all are
	# mouse-transparent so placement still reaches us).
	_build_board_layer()
	_build_overlays()
	_preview = TDPreviewController.new()
	_preview.attach(self)

## Builds the static board layer as a full-rect, mouse-transparent child drawn behind this control.
func _build_board_layer() -> void:
	_board_layer = TDBoardLayer.new()
	_board_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board_layer.show_behind_parent = true
	_board_layer.field = self
	_board_layer.engine = engine  # may already be set if attach() ran before _ready; attach() also sets it
	add_child(_board_layer)

## Builds the shared tracer + floating-text overlays as full-rect, mouse-transparent children.
func _build_overlays() -> void:
	_attack_arrows = AttackArrowsOverlay.new()
	if _attack_arrows.has_method("set_particle_quality_game"):
		_attack_arrows.set_particle_quality_game(&"td")
	_attack_arrows.set_anchors_preset(Control.PRESET_FULL_RECT)
	_attack_arrows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_attack_arrows)
	_floating_text = FloatingCombatText.new()
	_floating_text.set_anchors_preset(Control.PRESET_FULL_RECT)
	_floating_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_floating_text)

func attach(td_engine: TDEngine) -> void:
	engine = td_engine
	if _board_layer != null:
		_board_layer.engine = td_engine
	if engine != null and not engine.hit_landed.is_connected(_on_hit_landed):
		engine.hit_landed.connect(_on_hit_landed)
	if engine != null and not engine.special_cast.is_connected(_on_special_cast):
		engine.special_cast.connect(_on_special_cast)
	if engine != null and not engine.tower_leveled.is_connected(_on_tower_leveled):
		engine.tower_leveled.connect(_on_tower_leveled)
	_relayout()
	# Also relayout once after the control has been sized by its parent, in case the size
	# was not yet resolved (and resized() therefore won't fire) at attach time.
	call_deferred("_relayout")

## Utility Specials have no damage hit to present. Burst their authored impact at the aimed point;
## damaging Specials keep their per-target tracers and impacts from hit_landed.
func _on_special_cast(info: Dictionary) -> void:
	if _attack_arrows == null or bool(info.get("presents_on_hit", false)):
		return
	var xform: Transform2D = get_global_transform()
	var point: Vector2 = xform * (info.get("position", Vector2.ZERO) as Vector2)
	var request := AttackArrowsOverlay.FlashRequest.new(point, point, 0,
		info.get("element", Constants.ElementType.PHYSICAL))
	request.duration_scale = TRACER_DURATION_SCALE
	request.shape = ProjectileShape.Kind.BURST
	request.vfx_scale = float(info.get("vfx_scale", 1.0))
	request.tracer_particle_id = &"__none__"
	request.impact_particle_id = info.get("impact_particle_id", &"")
	request.particle_context = TDPresentation.PRESET_CONTEXT
	request.sound_effect_id = info.get("sound_effect_id", &"")
	request.tracer_options = (info.get("tracer_options", {}) as Dictionary).duplicate()
	request.instant_impact = true
	_attack_arrows.add_flash_request(request)

## Drives the shared overlays from one resolved tower hit: a flash tracer (thickness ∝ damage) plus a
## floating number on the creep that spells out the outcome, so a tracer that lands no damage is never
## ambiguous. Field-local engine positions are lifted to global for the overlays' own crop math.
func _on_hit_landed(info: Dictionary) -> void:
	var xform: Transform2D = get_global_transform()
	var from_g: Vector2 = xform * (info.get("from", Vector2.ZERO) as Vector2)
	var to_g: Vector2 = xform * (info.get("to", Vector2.ZERO) as Vector2)
	var element: Constants.ElementType = info.get("element", Constants.ElementType.PHYSICAL)
	if _attack_arrows != null:
		var shape: int = int(info.get("shape", ProjectileShape.Kind.BOLT))
		var vfx_scale: float = float(info.get("vfx_scale", 1.0))
		# The firing tower's damage type picks the tracer silhouette — a MELEE bar, a run of RANGED
		# darts, or a slithering SPELL wave — exactly as in the card game. Omitting it (the old
		# behaviour) fell back to the overlay's -1 classic arrow, so every tower drew the same line
		# whatever it fired.
		var attack_type: int = int(info.get("attack_type", -1))
		var request := AttackArrowsOverlay.FlashRequest.new(from_g, to_g, int(info.get("damage", 0)), element)
		request.duration_scale = TRACER_DURATION_SCALE
		request.shape = shape
		request.vfx_scale = vfx_scale
		request.attack_type = attack_type
		request.tracer_particle_id = info.get("tracer_particle_id", &"")
		request.impact_particle_id = info.get("impact_particle_id", &"")
		request.particle_context = TDPresentation.PRESET_CONTEXT
		request.sound_effect_id = info.get("sound_effect_id", &"")
		request.tracer_options = (info.get("tracer_options", {}) as Dictionary).duplicate()
		# TD damage and audio are already resolved. Visual arrival never delays rules
		# or schedules a second hit/cast cue.
		_attack_arrows.add_flash_request(request)
	if _floating_text == null:
		return
	if bool(info.get("dodged", false)):
		_floating_text.spawn_text(to_g, "DODGE", DODGE_TEXT_COLOR, 0.8)
		return
	var heal: int = int(info.get("heal", 0))
	if heal > 0:
		_floating_text.spawn_text(to_g, "+%d" % heal, HEAL_TEXT_COLOR, 0.9)
		return
	var col: Color = CombatTextPalette.floating_text_color(element)
	var shield_abs: int = int(info.get("shield_absorbed", 0))
	var hp_lost: int = int(info.get("hp_lost", 0))
	var resisted: int = int(info.get("resisted", 0))
	if shield_abs > 0:
		_floating_text.spawn_text(to_g + Vector2(0, -10), "(%d)" % shield_abs, SHIELD_TEXT_COLOR, 0.7)
	if hp_lost > 0:
		_floating_text.spawn_text(to_g, str(hp_lost), col, 0.9)
	if resisted > 0:
		_floating_text.spawn_text(to_g + Vector2(0, -34), "RESIST %d" % resisted, col, 0.65)
	if bool(info.get("stunned", false)):
		_floating_text.spawn_text(to_g + Vector2(0, -58), "STUN", STUN_TEXT_COLOR, 0.7)
	# CRIT callout (ranged shots). A tower is melee XOR ranged, so STUN and CRIT never co-occur — they
	# share the same vertical slot above the damage number.
	if bool(info.get("crit", false)):
		_floating_text.spawn_text(to_g + Vector2(0, -58), "CRIT", CRIT_TEXT_COLOR, 0.75)
	# Nothing landed and nothing was accounted as resisted (a rare full negation) — float a 0 so the
	# tracer still reads as "hit, no damage" rather than a silent line.
	if hp_lost == 0 and shield_abs == 0 and resisted == 0:
		_floating_text.spawn_text(to_g, "0", col, 0.8)

## Floats a rarity-coloured "LV N" note on a tower the moment it levels up (field-local → global for
## the overlay's own crop math, like _on_hit_landed). The new tier's colour matches the popup XP bar.
func _on_tower_leveled(pos: Vector2, new_level: int) -> void:
	if _floating_text == null:
		return
	var to_g: Vector2 = get_global_transform() * pos
	_floating_text.spawn_text(to_g + Vector2(0, -40), "LV %d" % new_level,
		RarityXPBar.rarity_color_for_level(new_level), 1.2)

func _on_resized() -> void:
	_relayout()

func _relayout() -> void:
	if engine != null and size.x > 0.0 and size.y > 0.0:
		engine.set_layout(size)
		if _controller_cursor: _special_cursor = engine.cell_to_world(_hover_cell)
		if _board_layer != null:
			_board_layer.queue_redraw()  # the static board only needs repainting when the layout changes
		queue_redraw()

func _process(delta: float) -> void:
	if engine == null:
		return
	# Cooldowns and timed effects also advance between waves; pause freezes all simulation time.
	if time_scale <= 0.0: return
	engine.update(delta * time_scale)
	if _selected_tower != null and _selected_tower not in engine.towers:
		_set_selected_tower(null)
	_refresh_preview()
	queue_redraw()

# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if engine == null or time_scale <= 0.0 or InputGuard.blocked(self):
		return
	if event is InputEventMouseMotion:
		_controller_cursor = false
		_special_cursor = event.position
		_hover_cell = engine.world_to_cell(event.position)
		if _long_press != null:
			_long_press.handle_motion((event as InputEventMouseMotion).global_position)
		# refresh() (also called each frame) recomputes the hover target from the cursor; calling it
		# here too makes the placement preview / popup respond immediately to the move.
		_refresh_preview()
		queue_redraw()
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and _long_press != null:
			# Touch path: the tap commits on RELEASE, so a press-and-hold can become the
			# right-click stand-in (stance toggle / disarm) instead of a click.
			if mb.pressed:
				_touch_press_pos = mb.position
				_long_press.handle_press(mb.global_position)
			elif not _long_press.handle_release():
				_handle_left_click(engine.world_to_cell(mb.position), mb.position)
			return
		if not mb.pressed:
			return
		var cell: Vector2i = engine.world_to_cell(mb.position)
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_handle_left_click(cell, mb.position)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_handle_right_click(cell, mb.shift_pressed)

func _handle_left_click(cell: Vector2i, pos: Vector2) -> void:
	if engine == null or engine.game_over or time_scale <= 0.0:
		return
	_special_cursor = pos
	if selected_card != null and selected_card.card_class == Constants.CardClass.SPECIAL:
		var preview: Dictionary = engine.preview_special(selected_card, pos, _recall_source)
		if bool(preview.get("valid", false)) and bool(preview.get("needs_destination", false)):
			_recall_source = {"source_cell": preview.source_cell}
		elif engine.try_cast_special(selected_card, pos, _recall_source):
			set_selected_card(null)
		else:
			placement_rejected.emit(String(preview.get("reason", "No valid targets.")))
		_refresh_preview()
		queue_redraw()
		return
	if selected_card != null:
		if engine.try_place_tower(cell, selected_card):
			tower_placed.emit()
			tower_deployed.emit(selected_card)
			# One of each Icon per match — the just-placed Icon can't be deployed again, so disarm it
			# (the palette also greys it out once it's on the field).
			set_selected_card(null)
		else:
			placement_rejected.emit("Can't build there")
		queue_redraw()
		return
	# No card armed → pin the tower/creep under the cursor so its info popup stays up, and select a
	# tower to show its range ring. Clicking empty ground clears the pin.
	var ent: Object = _preview.entity_at(engine, pos)
	_preview.pin(ent)
	_set_selected_tower(ent as TDTower)
	if _selected_tower != null:
		tower_selected.emit(_selected_tower)
	_refresh_preview()
	queue_redraw()

func _handle_right_click(cell: Vector2i, shift: bool) -> void:
	if engine == null or engine.game_over or time_scale <= 0.0:
		return
	# Right click clears an armed card; otherwise it switches the stance of the tower under the
	# cursor (ATTACK ⇄ DEFENSE). Shift+right-click sells the tower instead (refunding Essence).
	if selected_card != null:
		set_selected_card(null)
		return
	if shift:
		if engine.sell_tower(cell):
			_set_selected_tower(null)
			tower_sold.emit()  # the sold tower is gone; refresh() drops any popup pinned to it
		_refresh_preview()
		queue_redraw()
		return
	if engine.toggle_tower_stance(cell):
		tower_stance_toggled.emit()
		# Keep the toggled tower selected so its range ring reflects the new stance immediately.
		_set_selected_tower(engine.get_tower_at(cell))
		if _selected_tower != null:
			tower_selected.emit(_selected_tower)
		# Force the popup to rebuild so the flipped stance / ward readout shows.
		_preview.invalidate()
	_refresh_preview()
	queue_redraw()

func set_selected_card(card: CardDefinition) -> void:
	selected_card = card
	_recall_source.clear()
	_set_selected_tower(null)
	if _preview != null:
		_preview.clear()
		_refresh_preview()
	selection_changed.emit(card)
	queue_redraw()


func _refresh_preview() -> void:
	if _preview == null or engine == null:
		return
	if selected_card != null and selected_card.card_class == Constants.CardClass.SPECIAL:
		_preview.show_special(self, selected_card, engine.get_special_info(selected_card),
			engine.preview_special(selected_card, _special_cursor, _recall_source), _special_cursor)
	else:
		_preview.refresh(self, engine, selected_card != null)


func _set_selected_tower(tower: TDTower) -> void:
	_selected_tower = tower
	selected_tower_changed.emit(tower)


func get_selected_tower() -> TDTower:
	return _selected_tower


func sell_selected_tower() -> bool:
	if engine == null or engine.game_over or time_scale <= 0.0 or _selected_tower == null:
		return false
	var cell: Vector2i = engine.world_to_cell(_selected_tower.world_pos)
	if not engine.sell_tower(cell):
		return false
	_set_selected_tower(null)
	tower_sold.emit()
	_preview.refresh(self, engine, false)
	queue_redraw()
	return true


func toggle_selected_tower_stance() -> bool:
	if engine == null or engine.game_over or time_scale <= 0.0 or _selected_tower == null:
		return false
	var cell: Vector2i = engine.world_to_cell(_selected_tower.world_pos)
	if not engine.toggle_tower_stance(cell):
		return false
	tower_stance_toggled.emit()
	selected_tower_changed.emit(_selected_tower)
	_preview.invalidate()
	_preview.refresh(self, engine, false)
	queue_redraw()
	return true


# ---------------------------------------------------------------------------
# Rendering
# ---------------------------------------------------------------------------

## Per-frame paint: only the DYNAMIC content (towers, creeps, placement preview). The static board
## (background, grid, path) is painted once per relayout by _board_layer, which sits behind us.
func _draw() -> void:
	if engine == null or engine.cell_size <= 0.0:
		return
	var cs: float = engine.cell_size
	_draw_towers(cs)
	_draw_enemies(cs)
	_draw_placement_preview(cs)
	if _controller_cursor:
		var center: Vector2 = engine.cell_to_world(_hover_cell)
		draw_rect(Rect2(center - Vector2.ONE * cs * 0.47, Vector2.ONE * cs * 0.94), Color(1.0, 0.9, 0.25), false, 3.0)

## Loads (and caches) a per-cell texture by res:// path; tolerant of raw images written by the editor.
func _cell_texture(path: String) -> Texture2D:
	if _cell_tex_cache.has(path):
		return _cell_tex_cache[path]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = ResourceLoader.load(path) as Texture2D
	if tex == null:
		var img := Image.new()
		if img.load(path) == OK:
			tex = ImageTexture.create_from_image(img)
	_cell_tex_cache[path] = tex
	return tex

func _draw_towers(cs: float) -> void:
	var half: float = cs * 0.42
	for t: TDTower in engine.towers:
		var rect: Rect2 = Rect2(t.world_pos - Vector2(half, half), Vector2(half, half) * 2.0)
		var defending: bool = not t.is_attacking()
		var border: Color = COLOR_DEFENSE if defending else TDFormat.element_color(t.get_element())
		var border_w: float = PORTRAIT_BORDER_WIDTH_DEFENSE if defending else PORTRAIT_BORDER_WIDTH
		var card_def: CardDefinition = t.definition
		var focus: ArtFocus = card_def.art_focus if card_def != null else null
		# Square focal crop — the same framing as the profile picture / palette button, not the old
		# stretched full card art.
		if TDCreepPortrait.draw_square_into(self, _art_for(card_def), focus, rect, Color.WHITE):
			draw_rect(rect, border, false, border_w)
		else:
			draw_rect(rect, TDFormat.element_color(t.get_element()), true)
			draw_rect(rect, border if defending else Color.WHITE, false, border_w)
		if defending:
			# Corner marker so a DEFENSE-stance (control) tower reads at a glance.
			draw_circle(t.world_pos + Vector2(half, -half) * 0.72, cs * 0.10, COLOR_DEFENSE)
		# Level pips along the bottom edge (one per level above 1), tier-coloured, so a levelled tower
		# reads on the board at a glance — matching the rarity colour of its info-popup XP bar.
		if t.level > 1:
			var pip_col: Color = RarityXPBar.rarity_color_for_level(t.level)
			var pip_r: float = cs * 0.055
			var gap: float = pip_r * 2.6
			var total_w: float = gap * float(t.level - 2)
			var start_x: float = t.world_pos.x - total_w * 0.5
			var pip_y: float = t.world_pos.y + half - pip_r * 1.4
			for i: int in range(t.level - 1):
				draw_circle(Vector2(start_x + gap * float(i), pip_y), pip_r, pip_col)
	# Range ring for the selected tower.
	if _selected_tower != null:
		draw_arc(_selected_tower.world_pos, _selected_tower.get_range_px(cs), 0.0, TAU, 48, COLOR_RANGE, 2.0)

func _draw_enemies(cs: float) -> void:
	var radius: float = TDEnemy.body_radius_px(cs)
	# Match the tower portrait border so creeps and towers read as the same family of framed photos.
	var border_w: float = PORTRAIT_BORDER_WIDTH
	for e: TDEnemy in engine.enemies:
		if not e.is_alive():
			continue
		# Halted (FROST freeze / STORM shock) creeps wash blue so a stopped creep still reads.
		var tint: Color = Color(0.62, 0.80, 1.0) if e.is_halted() else Color.WHITE
		if not _draw_creep_portrait(e, e.world_pos, radius, tint):
			# Fallback (no card art): the old living-type / status-coloured disc.
			var base_col: Color = _living_type_color(e.inst)
			var col: Color = e.dominant_status_color(base_col)
			if e.is_halted():
				col = col.lerp(Color(0.6, 0.8, 1.0), 0.5)
			draw_circle(e.world_pos, radius, col)
		# Element-stack status ring just inside the faction frame (preserves the old status tint cue).
		if not e.is_halted():
			var status_col: Color = e.dominant_status_color(Color(0, 0, 0, 0))
			if status_col.a > 0.0:
				draw_arc(e.world_pos, radius * 0.80, 0.0, TAU, 20, status_col, maxf(2.0, cs * 0.035))
		# Faction-coloured border framing the portrait (same thickness as the tower border).
		draw_arc(e.world_pos, radius, 0.0, TAU, 24, _faction_color(e), border_w)
		_draw_health_bars(e, cs)

## Draws the creep's card portrait clipped to a circle at `center`, framed by the card's authored
## ArtFocus EXACTLY like the profile picture (the crop + polygon live in TDCreepPortrait). `tint`
## modulates it (white = untinted). Returns false when no art is available so the caller falls back
## to a coloured disc.
func _draw_creep_portrait(e: TDEnemy, center: Vector2, radius: float, tint: Color) -> bool:
	var card_def: CardDefinition = e.inst.definition if e.inst != null else null
	if card_def == null:
		return false
	return TDCreepPortrait.draw_into(self, _art_for(card_def), card_def.art_focus, center, radius, tint)

## Draws the creep's HP bar and, when it has shield capacity, a blue shield bar directly above it.
## Shields are consumed before HP, so stacking the (blue) shield bar on top of the (green→red) HP
## bar shows how much shield AND health is left at a glance.
func _draw_health_bars(e: TDEnemy, cs: float) -> void:
	var w: float = cs * 0.72
	var h: float = maxf(4.0, cs * 0.10)
	var hp_top: Vector2 = e.world_pos - Vector2(w * 0.5, cs * 0.56)
	# Shield bar — sits flush above the HP bar, filled blue, only while the creep has shields.
	if e.has_shield():
		var shield_top: Vector2 = Vector2(hp_top.x, hp_top.y - h - 1.0)
		_draw_stat_bar(shield_top, w, h, e.shield_fraction(), SHIELD_TEXT_COLOR,
			SHIELD_TEXT_COLOR.lightened(0.3), maxf(2.0, cs * 0.03))
	# HP bar — green fading to red as it drops, with a thick rarity-coloured border.
	var frac: float = e.hp_fraction()
	var fill: Color = COLOR_VIBRANT_GREEN.lerp(COLOR_VIBRANT_RED, 1.0 - frac)
	_draw_stat_bar(hp_top, w, h, frac, fill, _rarity_color(e), maxf(2.0, cs * 0.045))

## Draws one creep stat bar: a dark backing, a [fill] fill scaled to [frac] (0..1), and a [border].
func _draw_stat_bar(top: Vector2, w: float, h: float, frac: float, fill: Color, border: Color, border_w: float) -> void:
	var bar: Rect2 = Rect2(top, Vector2(w, h))
	draw_rect(bar, Color(0, 0, 0, 0.7), true)
	draw_rect(Rect2(top, Vector2(w * clampf(frac, 0.0, 1.0), h)), fill, true)
	draw_rect(bar, border, false, border_w)

func _draw_placement_preview(cs: float) -> void:
	if selected_card != null and selected_card.card_class == Constants.CardClass.SPECIAL:
		var preview: Dictionary = engine.preview_special(selected_card, _special_cursor, _recall_source)
		var tint: Color = COLOR_VALID if bool(preview.get("valid", false)) else COLOR_INVALID
		var radius: float = float(preview.get("radius_cells", 0.0)) * cs
		draw_circle(_special_cursor, radius, Color(tint, 0.14))
		draw_arc(_special_cursor, radius, 0.0, TAU, 64, tint, 2.0)
		for enemy: TDEnemy in preview.get("enemies", []):
			draw_arc(enemy.world_pos, TDEnemy.body_radius_px(cs) + 3.0, 0.0, TAU, 32, tint, 2.0)
		for tower: TDTower in preview.get("towers", []):
			draw_rect(Rect2(tower.world_pos - Vector2.ONE * cs * 0.45, Vector2.ONE * cs * 0.9), tint, false, 2.0)
		if bool(preview.get("base", false)) and not engine.get_path_points().is_empty():
			draw_circle(engine.get_path_points()[-1], cs * 0.4, Color(tint, 0.3))
		return
	if selected_card == null or not engine.in_bounds(_hover_cell):
		return
	var center: Vector2 = engine.cell_to_world(_hover_cell)
	var half: float = cs * 0.5
	var valid: bool = engine.is_buildable(_hover_cell)
	draw_rect(Rect2(center - Vector2(half, half), Vector2(cs, cs)), COLOR_VALID if valid else COLOR_INVALID, true)
	if valid:
		# Preview the range a tower of this card would project (no throwaway tower per frame).
		var attack_radius := TDTower.range_px_for(selected_card, cs)
		draw_arc(center, attack_radius, 0.0, TAU, 48, COLOR_RANGE, 1.5)
		draw_arc(center, attack_radius * Constants.TD_DEFENSE_RANGE_MULT, 0.0, TAU, 48, COLOR_DEFENSE, 1.5)
		var attack_heals := selected_card.attack_ability != null and selected_card.attack_ability.element == Constants.ElementType.HEAL
		var defense_heals := selected_card.defense_ability != null and selected_card.defense_ability.element == Constants.ElementType.HEAL
		if attack_heals or defense_heals:
			var heal_radius := attack_radius if attack_heals else attack_radius * Constants.TD_DEFENSE_RANGE_MULT
			var reaches_base := center.distance_to(engine.base_position()) <= heal_radius + TDEnemy.body_radius_px(cs)
			draw_arc(engine.base_position(), cs * 0.4, 0.0, TAU, 32, COLOR_VALID if reaches_base else COLOR_INVALID, 3.0)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _art_for(card_def: CardDefinition) -> Texture2D:
	if card_def == null:
		return null
	if _art_cache.has(card_def.id):
		return _art_cache[card_def.id]
	var tex: Texture2D = CardDatabase.get_card_texture(card_def.id)
	_art_cache[card_def.id] = tex
	return tex

func _living_type_color(inst: TCGCardInstance) -> Color:
	if inst == null:
		return Color(0.7, 0.7, 0.7)
	match inst.get_effective_living_type():
		Constants.LivingType.UNDEAD:
			return Color(0.55, 0.45, 0.70)
		Constants.LivingType.MECH:
			return Color(0.60, 0.62, 0.68)
		_:
			return Color(0.80, 0.55, 0.40)

## The creep's faction colour (vibrant guild fill), used for the thick portrait frame.
func _faction_color(e: TDEnemy) -> Color:
	if e != null and e.inst != null and e.inst.definition != null:
		return Constants.GUILD_FILL_COLORS.get(e.inst.definition.faction, Color(0.7, 0.7, 0.75))
	return Color(0.7, 0.7, 0.75)

## The creep's rarity colour, used for the thick border around its health bar.
func _rarity_color(e: TDEnemy) -> Color:
	if e != null and e.inst != null and e.inst.definition != null:
		return Constants.RARITY_COLORS.get(e.inst.definition.rarity, Color(0.7, 0.7, 0.75))
	return Color(0.7, 0.7, 0.75)


func move_controller_cursor(direction: Vector2i) -> void:
	if engine == null or engine.game_over: return
	if _hover_cell.x < 0: _hover_cell = Vector2i(engine.cols / 2, engine.rows / 2)
	_hover_cell = Vector2i(clampi(_hover_cell.x + direction.x, 0, engine.cols - 1), clampi(_hover_cell.y + direction.y, 0, engine.rows - 1))
	_controller_cursor = true
	_special_cursor = engine.cell_to_world(_hover_cell)
	_refresh_preview()
	queue_redraw()

func confirm_controller_cursor() -> void:
	if not _controller_cursor: move_controller_cursor(Vector2i.ZERO)
	_handle_left_click(_hover_cell, _special_cursor)

func inspect_controller_cursor() -> void:
	if not _controller_cursor: move_controller_cursor(Vector2i.ZERO)
	if _preview == null or engine == null: return
	var entity: Object = _preview.entity_at(engine, _special_cursor)
	_preview.pin(entity)
	_set_selected_tower(entity as TDTower)
	_refresh_preview()

func cancel_selection() -> bool:
	if selected_card != null:
		set_selected_card(null)
		return true
	if _selected_tower != null:
		_set_selected_tower(null)
		_preview.clear()
		_refresh_preview()
		return true
	return false

func suspend_input() -> void:
	_recall_source.clear()
	if _long_press != null: _long_press.handle_release()
