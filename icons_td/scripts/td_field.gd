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
## Vibrant red / green lifted from the shared menu palette (start-button emerald #2ECC71 and the
## exit-button red family), replacing the old muted in-world reds and greens so the base/spawn
## markers, the creep HP bars, and the placement preview read as boldly as the rest of the menus.
const COLOR_VIBRANT_GREEN: Color = Color("#2ECC71")
const COLOR_VIBRANT_RED: Color = Color("#E74C3C")
const COLOR_BASE: Color = COLOR_VIBRANT_RED      # the base you defend (path exit)
const COLOR_SPAWN: Color = COLOR_VIBRANT_GREEN   # where creeps enter (path entry)
const COLOR_RANGE: Color = Color(0.45, 0.70, 1.0, 0.30)
const COLOR_SLOW: Color = Color(0.45, 0.85, 1.0, 0.10)
## Border / marker tint for a tower held in DEFENSE stance (slow bubble active, not firing).
const COLOR_DEFENSE: Color = Color(0.45, 0.85, 1.0)
const COLOR_VALID: Color = Color(0.18, 0.80, 0.44, 0.40)    # vibrant green @ low alpha
const COLOR_INVALID: Color = Color(0.91, 0.30, 0.24, 0.40)  # vibrant red @ low alpha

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

## Info-popup state. _hover_target is the tower/creep under the cursor (transient); _pinned_target
## is one the player left-clicked (persists until they click elsewhere). The pinned target wins when
## both are set. _popup_shown tracks what the popup currently renders so static rows aren't rebuilt
## every frame (only a creep's live HP/status refreshes).
var _popup: TDPreviewPopup = null
var _hover_target: Object = null
var _pinned_target: Object = null
var _popup_shown: Object = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(_on_resized)
	_popup = TDPreviewPopup.new()
	_popup.visible = false
	add_child(_popup)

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
	_update_popup()
	queue_redraw()

# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if engine == null:
		return
	if event is InputEventMouseMotion:
		_hover_cell = engine.world_to_cell(event.position)
		# _update_popup() (also called each frame) recomputes the hover target from the cursor; calling
		# it here too makes the placement preview / popup respond immediately to the move.
		_update_popup()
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
	var ent: Object = _entity_at(pos)
	_pinned_target = ent
	_selected_tower = ent as TDTower
	if _selected_tower != null:
		tower_selected.emit(_selected_tower)
	_update_popup()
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
			tower_placed.emit()  # the sold tower is gone; _update_popup drops any popup pinned to it
		_update_popup()
		queue_redraw()
		return
	if engine.toggle_tower_stance(cell):
		# Keep the toggled tower selected so its range ring reflects the new stance immediately.
		_selected_tower = engine.get_tower_at(cell)
		if _selected_tower != null:
			tower_selected.emit(_selected_tower)
		# Force the popup to rebuild so the flipped stance / ward readout shows.
		_popup_shown = null
	_update_popup()
	queue_redraw()

func set_selected_card(card: CardDefinition) -> void:
	selected_card = card
	_selected_tower = null
	# Arming a card (or clearing on match end) takes over the cursor — drop any info popup.
	_hover_target = null
	_pinned_target = null
	_update_popup()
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
## focus zoom EXACTLY like the profile picture (ArtFocus): the largest centred-on-focal-point square
## of the source art, sampled into a circular polygon. `tint` modulates it (white = untinted).
## Returns false when no art is available so the caller can draw a coloured fallback disc.
func _draw_creep_portrait(e: TDEnemy, center: Vector2, radius: float, tint: Color) -> bool:
	var card_def: CardDefinition = e.inst.definition if e.inst != null else null
	if card_def == null:
		return false
	var tex: Texture2D = _art_for(card_def)
	if tex == null:
		return false
	var sw: float = float(tex.get_width())
	var sh: float = float(tex.get_height())
	if sw <= 0.0 or sh <= 0.0:
		return false
	# Square focus-crop region in SOURCE pixels (mirrors ArtFocus.make_atlas, target_aspect = 1.0).
	var fp: Vector2 = Vector2(0.5, 0.5)
	var z: float = 1.0
	if card_def.art_focus != null:
		fp = card_def.art_focus.focal_point
		z = maxf(card_def.art_focus.zoom, 0.01)
	var region: float = minf(minf(sw, sh) / z, minf(sw, sh))
	var px: float = clampf(fp.x * sw - region * 0.5, 0.0, sw - region)
	var py: float = clampf(fp.y * sh - region * 0.5, 0.0, sh - region)
	# A circular polygon whose UVs sample that square region of the source texture.
	var seg: int = 24
	var pts: PackedVector2Array = PackedVector2Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	for i: int in range(seg):
		var ang: float = TAU * float(i) / float(seg)
		var dir: Vector2 = Vector2(cos(ang), sin(ang))
		pts.append(center + dir * radius)
		var crel: Vector2 = Vector2(0.5, 0.5) + dir * 0.5  # crop-relative 0..1
		uvs.append(Vector2((px + crel.x * region) / sw, (py + crel.y * region) / sh))
	draw_colored_polygon(pts, tint, uvs, tex)
	return true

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
# Info popup (hover / click preview of a tower or creep)
# ---------------------------------------------------------------------------

## Returns the tower or creep under a field-local point, or null. Creeps win when one sits close to
## the cursor (they overlay the path); otherwise the tower occupying that build cell, if any.
func _entity_at(pos: Vector2) -> Object:
	if engine == null:
		return null
	var hit_r: float = engine.cell_size * 0.45
	var best_creep: TDEnemy = null
	var best_d: float = hit_r
	for e: TDEnemy in engine.enemies:
		if not e.is_alive():
			continue
		var d: float = pos.distance_to(e.world_pos)
		if d <= best_d:
			best_d = d
			best_creep = e
	if best_creep != null:
		return best_creep
	return engine.get_tower_at(engine.world_to_cell(pos))

## True if a tower/creep target is still live on the board (towers placed, creeps alive & marching).
func _target_valid(target: Object) -> bool:
	if target == null or engine == null:
		return false
	if target is TDTower:
		return target in engine.towers
	if target is TDEnemy:
		var e: TDEnemy = target as TDEnemy
		return e.is_alive() and e in engine.enemies
	return false

## Reconciles the popup with the current pinned/hover target each frame: hides it when nothing valid
## is shown (or the match has ended / a card is armed), rebuilds the static rows when the target
## changes, refreshes a shown creep's live HP/status otherwise, and reparks it next to the target.
func _update_popup() -> void:
	if _popup == null:
		return
	# Re-evaluate the hover target from the live mouse position every frame (not just on motion) so a
	# creep that walks under — or out from under — a stationary cursor updates the popup correctly.
	if selected_card == null and Rect2(Vector2.ZERO, size).has_point(get_local_mouse_position()):
		_hover_target = _entity_at(get_local_mouse_position())
	else:
		_hover_target = null
	if not _target_valid(_pinned_target):
		_pinned_target = null
	if not _target_valid(_hover_target):
		_hover_target = null
	var target: Object = _pinned_target if _pinned_target != null else _hover_target
	if target == null or selected_card != null or (engine != null and engine.game_over):
		_popup.visible = false
		_popup_shown = null
		return
	_popup.visible = true
	if target != _popup_shown:
		if target is TDTower:
			_popup.display_tower(target as TDTower)
		elif target is TDEnemy:
			_popup.display_creep(target as TDEnemy)
		_popup_shown = target
	elif target is TDEnemy:
		_popup.update_creep_dynamic(target as TDEnemy)
	_position_popup(target)

## Parks the popup beside the target's world position, flipping to the other side / clamping so it
## stays inside the play area and clear of the top (status) and bottom (palette) HUD strips.
func _position_popup(target: Object) -> void:
	var anchor: Vector2 = Vector2.ZERO
	if target is TDTower:
		anchor = (target as TDTower).world_pos
	elif target is TDEnemy:
		anchor = (target as TDEnemy).world_pos
	var sz: Vector2 = _popup.get_combined_minimum_size()
	var gap: float = engine.cell_size * 0.5 + 10.0
	# The field now occupies its own column (no top status strip / bottom palette over it), so the
	# popup may use nearly the whole height.
	var top_margin: float = 8.0
	var bottom_margin: float = size.y - 8.0
	# Prefer the right of the target; flip left if it would run off the right edge.
	var px: float = anchor.x + gap
	if px + sz.x > size.x - 8.0:
		px = anchor.x - gap - sz.x
	px = clampf(px, 8.0, maxf(8.0, size.x - sz.x - 8.0))
	var py: float = clampf(anchor.y - sz.y * 0.5, top_margin, maxf(top_margin, bottom_margin - sz.y))
	_popup.position = Vector2(px, py)
	_popup.size = sz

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
