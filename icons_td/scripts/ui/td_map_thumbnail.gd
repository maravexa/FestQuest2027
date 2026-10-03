## Read-only preview of the same authored cells, colors and lane used by the field.
extends Control

var map: TDMapDef
var _textures: Dictionary = {}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(200, 136)
	if map != null:
		for key: String in map.cell_textures:
			var texture: Texture2D = load(map.cell_textures[key]) as Texture2D
			if texture != null: _textures[key] = texture
	resized.connect(queue_redraw)

func _draw() -> void:
	if map == null or map.cols <= 0 or map.rows <= 0: return
	var cell: float = minf(size.x / map.cols, size.y / map.rows)
	var origin: Vector2 = (size - Vector2(map.cols, map.rows) * cell) * 0.5
	draw_rect(Rect2(Vector2.ZERO, size), TDPalette.BG)
	var lane: Dictionary = {}
	for square: Vector2i in map.path: lane[square] = true
	for y: int in map.rows:
		for x: int in map.cols:
			var key: String = "%d,%d" % [x, y]
			var is_lane: bool = lane.has(Vector2i(x, y))
			var fallback: Color = map.path_color if is_lane else map.tower_color
			if fallback.a <= 0.0: fallback = TDPalette.PATH if is_lane else TDPalette.BUILD
			var rect := Rect2(origin + Vector2(x, y) * cell, Vector2.ONE * cell - Vector2.ONE)
			draw_rect(rect, map.cell_colors.get(key, fallback))
			if _textures.has(key): draw_texture_rect(_textures[key], rect, false)
	if not map.path.is_empty():
		for marker: Array in [[map.path[0], TDPalette.SPAWN], [map.path[-1], TDPalette.BASE]]:
			draw_circle(origin + (Vector2(marker[0]) + Vector2.ONE * 0.5) * cell, cell * 0.4, marker[1])
