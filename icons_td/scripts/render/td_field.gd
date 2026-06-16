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

# In-world colors are defined once in TDPalette (shared with the Map Editor's TDMapGrid) and
# aliased here so the _draw routines (and the few external readers of COLOR_VIBRANT_RED /
# COLOR_DEFENSE) keep their familiar names while the literals live in a single place.
const COLOR_BG: Color = TDPalette.BG
const COLOR_GRID: Color = TDPalette.GRID
const COLOR_BUILD: Color = TDPalette.BUILD
const COLOR_PATH: Color = TDPalette.PATH
const COLOR_PATH_EDGE: Color = TDPalette.PATH_EDGE
const COLOR_VIBRANT_GREEN: Color = TDPalette.VIBRANT_GREEN
const COLOR_VIBRANT_RED: Color = TDPalette.VIBRANT_RED
const COLOR_BASE: Color = TDPalette.BASE          # the base you defend (path exit)
const COLOR_SPAWN: Color = TDPalette.SPAWN        # where creeps enter (path entry)
const COLOR_RANGE: Color = TDPalette.RANGE
const COLOR_SLOW: Color = TDPalette.SLOW
const COLOR_DEFENSE: Color = TDPalette.DEFENSE    # DEFENSE-stance tower border / marker
const COLOR_VALID: Color = TDPalette.VALID
const COLOR_INVALID: Color = TDPalette.INVALID

var engine: TDEngine = null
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

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(_on_resized)
	_preview = TDPreviewController.new()
	_preview.attach(self)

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
	_preview.refresh(self, engine, selected_card != null)
	queue_redraw()

# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if engine == null:
		return
	if event is InputEventMouseMotion:
		_hover_cell = engine.world_to_cell(event.position)
		# refresh() (also called each frame) recomputes the hover target from the cursor; calling it
		# here too makes the placement preview / popup respond immediately to the move.
		_preview.refresh(self, engine, selected_card != null)
		queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		var cell: Vector2i = engine.world_to_cell(event.position)
		if event.button_index == MOUSE_BUTTON_LEFT:
			_handle_left_click(cell, event.position)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_handle_right_click(cell, event.shift_pressed)

func _handle_left_click(cell: Vector2i, pos: Vector2) -> void:
	if selected_card != null:
		if engine.try_place_tower(cell, selected_card):
			tower_placed.emit()
		else:
			placement_rejected.emit("Can't build there")
		queue_redraw()
		return
	# No card armed → pin the tower/creep under the cursor so its info popup stays up, and select a
	# tower to show its range ring. Clicking empty ground clears the pin.
	var ent: Object = _preview.entity_at(engine, pos)
	_preview.pin(ent)
	_selected_tower = ent as TDTower
	if _selected_tower != null:
		tower_selected.emit(_selected_tower)
	_preview.refresh(self, engine, selected_card != null)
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
			tower_placed.emit()  # the sold tower is gone; refresh() drops any popup pinned to it
		_preview.refresh(self, engine, selected_card != null)
		queue_redraw()
		return
	if engine.toggle_tower_stance(cell):
		# Keep the toggled tower selected so its range ring reflects the new stance immediately.
		_selected_tower = engine.get_tower_at(cell)
		if _selected_tower != null:
			tower_selected.emit(_selected_tower)
		# Force the popup to rebuild so the flipped stance / ward readout shows.
		_preview.invalidate()
	_preview.refresh(self, engine, selected_card != null)
	queue_redraw()

func set_selected_card(card: CardDefinition) -> void:
	selected_card = card
	_selected_tower = null
	# Arming a card (or clearing on match end) takes over the cursor — drop any info popup.
	_preview.clear()
	_preview.refresh(self, engine, selected_card != null)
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
	var colors: Dictionary = engine.cell_colors()
	var textures: Dictionary = engine.cell_textures()
	var default_build: Color = engine.map_tower_color()
	if default_build.a <= 0.0:
		default_build = COLOR_BUILD
	for y: int in range(engine.rows):
		for x: int in range(engine.cols):
			var cell: Vector2i = Vector2i(x, y)
			if engine.is_path_cell(cell):
				continue
			var r: Rect2 = Rect2(engine.cell_to_world(cell) - Vector2(cs, cs) * 0.5, Vector2(cs, cs))
			_draw_styled_cell(r, cell, default_build, colors, textures)
			draw_rect(r, COLOR_GRID, false, 1.0)

func _draw_path(cs: float) -> void:
	var colors: Dictionary = engine.cell_colors()
	var textures: Dictionary = engine.cell_textures()
	var default_path: Color = engine.map_path_color()
	if default_path.a <= 0.0:
		default_path = COLOR_PATH
	for cell: Vector2i in engine.get_path_cells():
		var r: Rect2 = Rect2(engine.cell_to_world(cell) - Vector2(cs, cs) * 0.5, Vector2(cs, cs))
		_draw_styled_cell(r, cell, default_path, colors, textures)
		draw_rect(r, COLOR_PATH_EDGE, false, 1.0)
	var pts: Array[Vector2] = engine.get_path_points()
	if pts.size() >= 2:
		draw_circle(pts[0], cs * 0.32, COLOR_SPAWN)              # creep spawn
		draw_circle(pts[pts.size() - 1], cs * 0.36, COLOR_BASE)  # the base

## Fills a cell with its authored color/texture override, falling back to the supplied default color.
func _draw_styled_cell(r: Rect2, cell: Vector2i, default_color: Color, colors: Dictionary, textures: Dictionary) -> void:
	var key: String = "%d,%d" % [cell.x, cell.y]
	var fill: Color = colors.get(key, default_color)
	draw_rect(r, fill, true)
	var tex_path: String = String(textures.get(key, ""))
	if tex_path != "":
		var tex: Texture2D = _cell_texture(tex_path)
		if tex != null:
			draw_texture_rect(tex, r, false)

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

func _draw_slow_bubbles(cs: float) -> void:
	for t: TDTower in engine.towers:
		if t.has_slow():
			draw_circle(t.world_pos, t.get_slow_radius_px(cs), COLOR_SLOW)

func _draw_towers(cs: float) -> void:
	var half: float = cs * 0.42
	for t: TDTower in engine.towers:
		var rect: Rect2 = Rect2(t.world_pos - Vector2(half, half), Vector2(half, half) * 2.0)
		var defending: bool = not t.is_attacking()
		var border: Color = COLOR_DEFENSE if defending else TDFormat.element_color(t.get_element())
		var tex: Texture2D = _art_for(t.definition)
		if tex != null:
			draw_texture_rect(tex, rect, false)
			draw_rect(rect, border, false, 3.0 if defending else 2.0)
		else:
			draw_rect(rect, TDFormat.element_color(t.get_element()), true)
			draw_rect(rect, border if defending else Color.WHITE, false, 2.5 if defending else 1.5)
		if defending:
			# Corner marker so a DEFENSE-stance (holding/slowing) tower reads at a glance.
			draw_circle(t.world_pos + Vector2(half, -half) * 0.72, cs * 0.10, COLOR_DEFENSE)
	# Range ring for the selected tower.
	if _selected_tower != null:
		draw_arc(_selected_tower.world_pos, _selected_tower.get_range_px(cs), 0.0, TAU, 48, COLOR_RANGE, 2.0)

func _draw_enemies(cs: float) -> void:
	var radius: float = cs * 0.32
	var border_w: float = maxf(2.5, cs * 0.06)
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
		# Thick faction-coloured border framing the portrait.
		draw_arc(e.world_pos, radius, 0.0, TAU, 24, _faction_color(e), border_w)
		_draw_hp_bar(e, cs)

## Draws the creep's card portrait clipped to a circle at `center`, framed by the card's authored
## ArtFocus EXACTLY like the profile picture (the crop + polygon live in TDCreepPortrait). `tint`
## modulates it (white = untinted). Returns false when no art is available so the caller falls back
## to a coloured disc.
func _draw_creep_portrait(e: TDEnemy, center: Vector2, radius: float, tint: Color) -> bool:
	var card_def: CardDefinition = e.inst.definition if e.inst != null else null
	if card_def == null:
		return false
	return TDCreepPortrait.draw_into(self, _art_for(card_def), card_def.art_focus, center, radius, tint)

func _draw_hp_bar(e: TDEnemy, cs: float) -> void:
	var w: float = cs * 0.72
	var h: float = maxf(4.0, cs * 0.10)
	var top: Vector2 = e.world_pos - Vector2(w * 0.5, cs * 0.56)
	var bar: Rect2 = Rect2(top, Vector2(w, h))
	draw_rect(bar, Color(0, 0, 0, 0.7), true)
	var frac: float = e.hp_fraction()
	var fill: Color = COLOR_VIBRANT_GREEN.lerp(COLOR_VIBRANT_RED, 1.0 - frac)
	draw_rect(Rect2(top, Vector2(w * frac, h)), fill, true)
	# Thick rarity-coloured border around the health bar.
	draw_rect(bar, _rarity_color(e), false, maxf(2.0, cs * 0.045))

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
