## TDBoardLayer — renders the STATIC part of the IconsTD board (background, buildable grid, creep
## path) into its own canvas behind TDField. The grid and path only change on relayout, not per frame,
## so this layer repaints only when TDField calls queue_redraw() from _relayout — whereas TDField's own
## _draw runs every frame during a wave. Splitting the static board out means an active wave no longer
## re-rasterizes the whole grid (~rows×cols draw_rects) every frame; only the towers/creeps/preview do.
##
## Added as a mouse-transparent child of TDField with show_behind_parent = true, so TDField's towers
## and creeps (and the combat overlays) draw on top. Reads the same TDEngine and shares TDField's
## per-cell texture cache.
class_name TDBoardLayer
extends Control

var engine: TDEngine = null
var field: TDField = null  # shares the resolved per-cell texture cache (field._cell_texture)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), TDPalette.BG, true)
	if engine == null or engine.cell_size <= 0.0:
		return
	var cs: float = engine.cell_size
	_draw_grid(cs)
	_draw_path(cs)


func _draw_grid(cs: float) -> void:
	var colors: Dictionary = engine.cell_colors()
	var textures: Dictionary = engine.cell_textures()
	var default_build: Color = engine.map_tower_color()
	if default_build.a <= 0.0:
		default_build = TDPalette.BUILD
	for y: int in range(engine.rows):
		for x: int in range(engine.cols):
			var cell: Vector2i = Vector2i(x, y)
			if engine.is_path_cell(cell):
				continue
			var r: Rect2 = Rect2(engine.cell_to_world(cell) - Vector2(cs, cs) * 0.5, Vector2(cs, cs))
			_draw_styled_cell(r, cell, default_build, colors, textures)
			draw_rect(r, TDPalette.GRID, false, 1.0)


func _draw_path(cs: float) -> void:
	var colors: Dictionary = engine.cell_colors()
	var textures: Dictionary = engine.cell_textures()
	var default_path: Color = engine.map_path_color()
	if default_path.a <= 0.0:
		default_path = TDPalette.PATH
	for cell: Vector2i in engine.get_path_cells():
		var r: Rect2 = Rect2(engine.cell_to_world(cell) - Vector2(cs, cs) * 0.5, Vector2(cs, cs))
		_draw_styled_cell(r, cell, default_path, colors, textures)
		draw_rect(r, TDPalette.PATH_EDGE, false, 1.0)
	var pts: Array[Vector2] = engine.get_path_points()
	if pts.size() >= 2:
		draw_circle(pts[0], cs * 0.32, TDPalette.SPAWN)              # creep spawn
		draw_circle(pts[pts.size() - 1], cs * 0.36, TDPalette.BASE)  # the base


## Fills a cell with its authored color/texture override, falling back to the supplied default color.
func _draw_styled_cell(r: Rect2, cell: Vector2i, default_color: Color, colors: Dictionary, textures: Dictionary) -> void:
	var key: String = "%d,%d" % [cell.x, cell.y]
	var fill: Color = colors.get(key, default_color)
	draw_rect(r, fill, true)
	var tex_path: String = String(textures.get(key, ""))
	if tex_path != "" and field != null:
		var tex: Texture2D = field._cell_texture(tex_path)
		if tex != null:
			draw_texture_rect(tex, r, false)
