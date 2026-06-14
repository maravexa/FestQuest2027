## TDField — the interactive play surface for an IconsTD match.
##
## A full-rect Control that (a) drives the TDEngine simulation each frame, (b) renders the
## grid, path, towers, ward bubbles, creeps, and projectiles via _draw, and (c) handles
## mouse input for placing/selling towers. Kept in the Control tree (no Node2D / viewport)
## so it composes cleanly under the CyberGIRL content viewport.
class_name TDField
extends Control

## Emitted after a successful placement / sale so the HUD can refresh affordability, and
## when the player selects an existing tower (to surface its stats).
signal tower_placed
signal tower_selected(tower: TDTower)
signal placement_rejected(reason: String)

const COLOR_BG: Color = Color(0.06, 0.07, 0.10)
const COLOR_GRID: Color = Color(0.16, 0.18, 0.24)
const COLOR_BUILD: Color = Color(0.12, 0.16, 0.20)
const COLOR_PATH: Color = Color(0.28, 0.22, 0.16)
const COLOR_PATH_EDGE: Color = Color(0.42, 0.34, 0.22)
const COLOR_BASE: Color = Color(0.85, 0.30, 0.30)
const COLOR_SPAWN: Color = Color(0.30, 0.75, 0.45)
const COLOR_RANGE: Color = Color(0.45, 0.70, 1.0, 0.30)
const COLOR_SLOW: Color = Color(0.45, 0.85, 1.0, 0.10)
## Border / marker tint for a tower held in DEFENSE stance (slow bubble active, not firing).
const COLOR_DEFENSE: Color = Color(0.45, 0.85, 1.0)
const COLOR_VALID: Color = Color(0.40, 0.90, 0.50, 0.35)
const COLOR_INVALID: Color = Color(0.90, 0.35, 0.35, 0.35)

var engine: TDEngine = null
## The Icon the player has armed for placement (from the tower palette), or null.
var selected_card: CardDefinition = null
## Simulation speed multiplier (1x / 2x fast-forward), driven by the HUD.
var time_scale: float = 1.0

var _hover_cell: Vector2i = Vector2i(-1, -1)
var _selected_tower: TDTower = null
## Cache of resolved card-art textures, keyed by card_id, to avoid re-lookups per frame.
var _art_cache: Dictionary = {}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(_on_resized)

func attach(td_engine: TDEngine) -> void:
	engine = td_engine
	_relayout()
	# Also relayout once after the control has been sized by its parent, in case the size
	# was not yet resolved (and resized() therefore won't fire) at attach time.
	call_deferred("_relayout")

func _on_resized() -> void:
	_relayout()

func _relayout() -> void:
	if engine != null and size.x > 0.0 and size.y > 0.0:
		engine.set_layout(size)
		queue_redraw()

func _process(delta: float) -> void:
	if engine == null:
		return
	engine.update(delta * time_scale)
	queue_redraw()

# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if engine == null:
		return
	if event is InputEventMouseMotion:
		_hover_cell = engine.world_to_cell(event.position)
		queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		var cell: Vector2i = engine.world_to_cell(event.position)
		if event.button_index == MOUSE_BUTTON_LEFT:
			_handle_left_click(cell)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_handle_right_click(cell, event.shift_pressed)

func _handle_left_click(cell: Vector2i) -> void:
	if selected_card != null:
		if engine.try_place_tower(cell, selected_card):
			tower_placed.emit()
		else:
			placement_rejected.emit("Can't build there")
		queue_redraw()
		return
	# No card armed → select the tower under the cursor to show its range/stats.
	var t: TDTower = engine.get_tower_at(cell)
	_selected_tower = t
	if t != null:
		tower_selected.emit(t)
	queue_redraw()

func _handle_right_click(cell: Vector2i, shift: bool) -> void:
	# Right click clears an armed card; otherwise it switches the stance of the tower under the
	# cursor (ATTACK ⇄ DEFENSE). Shift+right-click sells the tower instead (refunding Essence).
	if selected_card != null:
		selected_card = null
		queue_redraw()
		return
	if shift:
		if engine.sell_tower(cell):
			_selected_tower = null
			tower_placed.emit()
		queue_redraw()
		return
	if engine.toggle_tower_stance(cell):
		# Keep the toggled tower selected so its range ring reflects the new stance immediately.
		_selected_tower = engine.get_tower_at(cell)
		if _selected_tower != null:
			tower_selected.emit(_selected_tower)
	queue_redraw()

func set_selected_card(card: CardDefinition) -> void:
	selected_card = card
	_selected_tower = null
	queue_redraw()

# ---------------------------------------------------------------------------
# Rendering
# ---------------------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), COLOR_BG, true)
	if engine == null or engine.cell_size <= 0.0:
		return
	var cs: float = engine.cell_size
	_draw_grid(cs)
	_draw_path(cs)
	_draw_slow_bubbles(cs)
	_draw_towers(cs)
	_draw_enemies(cs)
	_draw_projectiles()
	_draw_placement_preview(cs)

func _draw_grid(cs: float) -> void:
	for y: int in range(engine.rows):
		for x: int in range(engine.cols):
			var cell: Vector2i = Vector2i(x, y)
			if engine.is_path_cell(cell):
				continue
			var r: Rect2 = Rect2(engine.cell_to_world(cell) - Vector2(cs, cs) * 0.5, Vector2(cs, cs))
			draw_rect(r, COLOR_BUILD, true)
			draw_rect(r, COLOR_GRID, false, 1.0)

func _draw_path(cs: float) -> void:
	var pts: Array[Vector2] = engine.get_path_points()
	for i: int in range(pts.size()):
		var r: Rect2 = Rect2(pts[i] - Vector2(cs, cs) * 0.5, Vector2(cs, cs))
		draw_rect(r, COLOR_PATH, true)
		draw_rect(r, COLOR_PATH_EDGE, false, 1.0)
	if pts.size() >= 2:
		draw_circle(pts[0], cs * 0.32, COLOR_SPAWN)              # creep spawn
		draw_circle(pts[pts.size() - 1], cs * 0.36, COLOR_BASE)  # the base

func _draw_slow_bubbles(cs: float) -> void:
	for t: TDTower in engine.towers:
		if t.has_slow():
			draw_circle(t.world_pos, t.get_slow_radius_px(cs), COLOR_SLOW)

func _draw_towers(cs: float) -> void:
	var half: float = cs * 0.42
	for t: TDTower in engine.towers:
		var rect: Rect2 = Rect2(t.world_pos - Vector2(half, half), Vector2(half, half) * 2.0)
		var defending: bool = not t.is_attacking()
		var border: Color = COLOR_DEFENSE if defending else _element_color(t.get_element())
		var tex: Texture2D = _art_for(t.definition)
		if tex != null:
			draw_texture_rect(tex, rect, false)
			draw_rect(rect, border, false, 3.0 if defending else 2.0)
		else:
			draw_rect(rect, _element_color(t.get_element()), true)
			draw_rect(rect, border if defending else Color.WHITE, false, 2.5 if defending else 1.5)
		if defending:
			# Corner marker so a DEFENSE-stance (holding/slowing) tower reads at a glance.
			draw_circle(t.world_pos + Vector2(half, -half) * 0.72, cs * 0.10, COLOR_DEFENSE)
	# Range ring for the selected tower.
	if _selected_tower != null:
		draw_arc(_selected_tower.world_pos, _selected_tower.get_range_px(cs), 0.0, TAU, 48, COLOR_RANGE, 2.0)

func _draw_enemies(cs: float) -> void:
	var radius: float = cs * 0.30
	for e: TDEnemy in engine.enemies:
		if not e.is_alive():
			continue
		var base_col: Color = _living_type_color(e.inst)
		var col: Color = e.dominant_status_color(base_col)
		if e.is_halted():
			col = col.lerp(Color(0.6, 0.8, 1.0), 0.5)  # frozen / shocked tint
		draw_circle(e.world_pos, radius, col)
		draw_arc(e.world_pos, radius, 0.0, TAU, 16, Color.BLACK, 1.0)
		_draw_hp_bar(e, cs)

func _draw_hp_bar(e: TDEnemy, cs: float) -> void:
	var w: float = cs * 0.7
	var h: float = maxf(3.0, cs * 0.08)
	var top: Vector2 = e.world_pos - Vector2(w * 0.5, cs * 0.45)
	draw_rect(Rect2(top, Vector2(w, h)), Color(0, 0, 0, 0.6), true)
	var frac: float = e.hp_fraction()
	var fill: Color = Color(0.30, 0.85, 0.35).lerp(Color(0.90, 0.30, 0.30), 1.0 - frac)
	draw_rect(Rect2(top, Vector2(w * frac, h)), fill, true)

func _draw_projectiles() -> void:
	for p: Dictionary in engine.projectiles:
		var col: Color = p["color"]
		var prog: float = clampf(float(p["t"]) / float(p["life"]), 0.0, 1.0)
		col.a = 1.0 - prog
		# Beam thickness equals the damage dealt (set in TDEngine._fire), so a heavier hit
		# draws a visibly fatter beam. Floor at 1px so it always renders.
		var width: float = maxf(1.0, float(p.get("width", 2.0)))
		draw_line(p["from"], p["to"], col, width)
		var splash_px: float = float(p.get("splash_px", 0.0))
		if splash_px > 0.0:
			var ring: Color = col
			ring.a = (1.0 - prog) * 0.5
			draw_arc(p["to"], splash_px, 0.0, TAU, 32, ring, 2.0)

func _draw_placement_preview(cs: float) -> void:
	if selected_card == null or not engine.in_bounds(_hover_cell):
		return
	var center: Vector2 = engine.cell_to_world(_hover_cell)
	var half: float = cs * 0.5
	var valid: bool = engine.is_buildable(_hover_cell)
	draw_rect(Rect2(center - Vector2(half, half), Vector2(cs, cs)), COLOR_VALID if valid else COLOR_INVALID, true)
	if valid:
		# Preview the range a tower of this card would project.
		var preview: TDTower = TDTower.new(selected_card)
		draw_arc(center, preview.get_range_px(cs), 0.0, TAU, 48, COLOR_RANGE, 1.5)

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

func _element_color(element: Constants.ElementType) -> Color:
	return Constants.ELEMENT_COLORS.get(element, Color(0.7, 0.7, 0.8))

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
