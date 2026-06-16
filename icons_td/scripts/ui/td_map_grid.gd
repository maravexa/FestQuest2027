## TDMapGrid — the interactive grid canvas for the IconsTD Map Editor.
##
## Draws a cols×rows board (path squares vs buildable tower squares, plus per-cell color / texture
## overrides) and emits `cell_painted(cell, button)` while the mouse is pressed or dragged so the editor
## can apply the active tool. The editor owns the data; this widget only renders it and reports clicks.
class_name TDMapGrid
extends Control

## Fired on press and on drag-over for every cell the cursor enters while a button is held.
signal cell_painted(cell: Vector2i, button: int)

# Colors are aliased from the shared TDPalette so the editor canvas matches the in-game field
# exactly (one source of truth for both renderers).
const COLOR_GRID: Color = TDPalette.GRID
const COLOR_BUILD: Color = TDPalette.BUILD
const COLOR_PATH: Color = TDPalette.PATH
const COLOR_PATH_EDGE: Color = TDPalette.PATH_EDGE
const COLOR_SPAWN: Color = TDPalette.SPAWN   # vibrant green — matches the in-game spawn marker
const COLOR_BASE: Color = TDPalette.BASE     # vibrant red — matches the in-game base marker
const COLOR_HOVER: Color = TDPalette.HOVER

# Model (kept in sync by the editor).
var cols: int = 14
var rows: int = 9
var path_set: Dictionary = {}      # "x,y" → true
var cell_colors: Dictionary = {}   # "x,y" → Color
var cell_tex: Dictionary = {}      # "x,y" → Texture2D (resolved)
var path_color: Color = Color(0, 0, 0, 0)   # map-wide default path color (a<=0 → COLOR_PATH)
var tower_color: Color = Color(0, 0, 0, 0)  # map-wide default tower color (a<=0 → COLOR_BUILD)
## First / last cell of the ordered path, for the spawn / base markers (Vector2i(-1,-1) = unknown).
var spawn_cell: Vector2i = Vector2i(-1, -1)
var base_cell: Vector2i = Vector2i(-1, -1)

var _cs: float = 0.0
var _origin: Vector2 = Vector2.ZERO
var _hover: Vector2i = Vector2i(-1, -1)
var _painting: int = -1  # the held mouse button while dragging, else -1
var _last_painted: Vector2i = Vector2i(-9999, -9999)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(queue_redraw)


func _key(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]


func _recompute_layout() -> void:
	if cols <= 0 or rows <= 0:
		return
	_cs = floorf(minf(size.x / float(cols), size.y / float(rows)))
	_cs = maxf(_cs, 6.0)
	var grid_w: float = _cs * float(cols)
	var grid_h: float = _cs * float(rows)
	_origin = Vector2((size.x - grid_w) * 0.5, (size.y - grid_h) * 0.5)


func cell_at(pos: Vector2) -> Vector2i:
	if _cs <= 0.0:
		return Vector2i(-1, -1)
	var local: Vector2 = pos - _origin
	return Vector2i(int(floorf(local.x / _cs)), int(floorf(local.y / _cs)))


func _in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < cols and cell.y < rows


func _draw() -> void:
	_recompute_layout()
	if _cs <= 0.0:
		return
	draw_rect(Rect2(Vector2.ZERO, size), TDPalette.BG, true)
	var def_path: Color = path_color if path_color.a > 0.0 else COLOR_PATH
	var def_build: Color = tower_color if tower_color.a > 0.0 else COLOR_BUILD
	for y: int in range(rows):
		for x: int in range(cols):
			var cell: Vector2i = Vector2i(x, y)
			var key: String = _key(cell)
			var is_path: bool = path_set.has(key)
			var r: Rect2 = Rect2(_origin + Vector2(x, y) * _cs, Vector2(_cs, _cs))
			var fill: Color = cell_colors.get(key, def_path if is_path else def_build)
			draw_rect(r, fill, true)
			var tex: Texture2D = cell_tex.get(key, null)
			if tex != null:
				draw_texture_rect(tex, r, false)
			draw_rect(r, COLOR_PATH_EDGE if is_path else COLOR_GRID, false, 1.0)
	# Spawn / base markers on the ordered path ends.
	if _in_bounds(spawn_cell):
		draw_circle(_origin + (Vector2(spawn_cell) + Vector2(0.5, 0.5)) * _cs, _cs * 0.30, COLOR_SPAWN)
	if _in_bounds(base_cell):
		draw_circle(_origin + (Vector2(base_cell) + Vector2(0.5, 0.5)) * _cs, _cs * 0.34, COLOR_BASE)
	if _in_bounds(_hover):
		var hr: Rect2 = Rect2(_origin + Vector2(_hover) * _cs, Vector2(_cs, _cs))
		draw_rect(hr, COLOR_HOVER, true)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			if mb.pressed:
				_painting = mb.button_index
				_last_painted = Vector2i(-9999, -9999)
				_paint_at(mb.position)
			elif mb.button_index == _painting:
				_painting = -1
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_hover = cell_at(mm.position)
		if _painting != -1:
			_paint_at(mm.position)
		queue_redraw()


func _paint_at(pos: Vector2) -> void:
	var cell: Vector2i = cell_at(pos)
	if not _in_bounds(cell) or cell == _last_painted:
		return
	_last_painted = cell
	cell_painted.emit(cell, _painting)
