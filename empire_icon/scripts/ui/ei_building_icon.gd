## EIBuildingIcon — generates a small pictograph texture for an Empire Icon building or ship, so the
## HUD build bar (and the Dock's ship menu) can show a "picture of the building" on big square
## buttons. There is no authored building art, so each icon is drawn procedurally onto an Image:
## a distinct, recognizable silhouette per structure tinted with the faction fill color. Cheap,
## deterministic, and zero runtime cost (baked once into an ImageTexture, then reused).
class_name EIBuildingIcon
extends RefCounted

const SIZE: int = 96

const _BG := Color(0.10, 0.12, 0.16, 1.0)
const _GROUND := Color(0.20, 0.17, 0.12, 1.0)
const _ROOF := Color(0.45, 0.20, 0.16, 1.0)
const _DARK := Color(0.0, 0.0, 0.0, 0.35)
const _WOOD := Color(0.46, 0.32, 0.18, 1.0)
const _WATER := Color(0.18, 0.36, 0.55, 1.0)
const _SAIL := Color(0.92, 0.92, 0.95, 1.0)

## card_id-style key → cached ImageTexture.
static var _cache: Dictionary = {}


## Texture for a building def, tinted to the faction. Cached per (id, faction).
static func building_texture(def: EIBuildingDef, faction: int) -> ImageTexture:
	if def == null:
		return _solid_texture(_BG)
	var key: String = "b_%s_%d" % [str(def.id), faction]
	if _cache.has(key):
		return _cache[key]
	var fill: Color = Constants.GUILD_FILL_COLORS.get(faction, Color(0.55, 0.55, 0.6))
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	img.fill(_BG)
	match def.id:
		&"command_center": _draw_keep(img, fill)
		&"barracks": _draw_barracks(img, fill)
		&"camp": _draw_tent(img, fill, false)
		&"outpost": _draw_tower(img, fill)
		&"farm": _draw_farm(img, fill)
		&"tent": _draw_tent(img, fill, true)
		&"dock": _draw_dock(img, fill)
		_: _draw_keep(img, fill)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


## Texture for a ship def, tinted to the faction. Cached per (id, faction).
static func ship_texture(def: EIShipDef, faction: int) -> ImageTexture:
	if def == null:
		return _solid_texture(_BG)
	var key: String = "s_%s_%d" % [str(def.id), faction]
	if _cache.has(key):
		return _cache[key]
	var fill: Color = Constants.GUILD_FILL_COLORS.get(faction, Color(0.55, 0.55, 0.6))
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	img.fill(_BG)
	_fill_rect(img, 0, 70, SIZE, SIZE, _WATER)  # sea
	match def.id:
		&"light_boat": _draw_boat(img, fill, 0.7, true)
		&"transport_ship": _draw_boat(img, fill, 1.0, false)
		&"war_ship": _draw_warship(img, fill)
		_: _draw_boat(img, fill, 0.8, false)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


# ---------------------------------------------------------------------------
# Building pictographs (96×96, y grows downward)
# ---------------------------------------------------------------------------

static func _draw_keep(img: Image, fill: Color) -> void:
	_ground(img)
	_fill_rect(img, 26, 34, 70, 84, fill)        # keep body
	# Battlements (three merlons) along the top.
	for mx in [26, 44, 62]:
		_fill_rect(img, mx, 26, mx + 8, 34, fill)
	_fill_rect(img, 42, 60, 54, 84, _DARK)       # door
	_fill_rect(img, 30, 42, 38, 50, _DARK)       # windows
	_fill_rect(img, 58, 42, 66, 50, _DARK)


static func _draw_barracks(img: Image, fill: Color) -> void:
	_ground(img)
	_fill_rect(img, 22, 48, 74, 84, fill)        # hall body
	_fill_tri(img, Vector2(18, 48), Vector2(78, 48), Vector2(48, 24), _ROOF)  # gable roof
	_fill_rect(img, 42, 62, 54, 84, _DARK)       # door
	_fill_rect(img, 47, 12, 49, 26, _WOOD)       # flagpole
	_fill_tri(img, Vector2(49, 12), Vector2(64, 17), Vector2(49, 22), fill)   # flag


static func _draw_tower(img: Image, fill: Color) -> void:
	_ground(img)
	_fill_rect(img, 36, 22, 60, 84, fill)        # tall tower
	for mx in [36, 48]:
		_fill_rect(img, mx, 16, mx + 8, 22, fill)  # crenellations
	_fill_rect(img, 43, 34, 53, 48, _DARK)       # arrow slit / window
	_fill_rect(img, 43, 66, 53, 84, _DARK)       # base door


static func _draw_farm(img: Image, fill: Color) -> void:
	_fill_rect(img, 0, 56, SIZE, SIZE, Color(0.32, 0.46, 0.22))  # tilled field
	for fy in range(62, SIZE, 8):                # furrows
		_fill_rect(img, 6, fy, SIZE - 6, fy + 2, Color(0.22, 0.33, 0.15))
	_fill_rect(img, 50, 30, 84, 56, fill)        # barn body
	_fill_tri(img, Vector2(46, 30), Vector2(88, 30), Vector2(67, 16), _ROOF)  # barn roof
	_fill_rect(img, 62, 40, 72, 56, _DARK)       # barn door


static func _draw_tent(img: Image, fill: Color, small: bool) -> void:
	_ground(img)
	var apex: float = 26.0 if not small else 36.0
	var base_y: float = 84.0
	var hw: float = 34.0 if not small else 24.0
	_fill_tri(img, Vector2(48.0 - hw, base_y), Vector2(48.0 + hw, base_y), Vector2(48.0, apex), fill)
	_fill_tri(img, Vector2(44, base_y), Vector2(52, base_y), Vector2(48, apex + 14.0), _DARK)  # flap


static func _draw_dock(img: Image, fill: Color) -> void:
	_fill_rect(img, 0, 54, SIZE, SIZE, _WATER)   # sea fills the lower half
	_fill_rect(img, 0, 0, SIZE, 40, Color(0.30, 0.40, 0.22))  # land at the top
	_fill_rect(img, 0, 40, SIZE, 54, _GROUND)    # shoreline band
	# Pier planks running out from the shore into the water.
	_fill_rect(img, 30, 44, 66, 78, _WOOD)
	for py in range(48, 78, 8):
		_fill_rect(img, 30, py, 66, py + 2, _DARK)
	# Mooring posts.
	_fill_rect(img, 28, 70, 33, 86, _WOOD)
	_fill_rect(img, 63, 70, 68, 86, _WOOD)
	# A small moored boat with a sail.
	_fill_tri(img, Vector2(16, 80), Vector2(40, 80), Vector2(28, 90), fill)
	_fill_rect(img, 27, 64, 29, 80, _WOOD)       # mast
	_fill_tri(img, Vector2(29, 64), Vector2(40, 78), Vector2(29, 78), _SAIL)


# ---------------------------------------------------------------------------
# Ship pictographs
# ---------------------------------------------------------------------------

static func _draw_boat(img: Image, fill: Color, scale: float, fishing: bool) -> void:
	var cx: float = 48.0
	var hw: float = 26.0 * scale
	var top: float = 58.0
	var bot: float = 78.0
	_fill_tri(img, Vector2(cx - hw, top), Vector2(cx + hw, top), Vector2(cx, bot), fill)  # hull
	_fill_rect(img, int(cx) - 1, 30, int(cx) + 1, int(top), _WOOD)  # mast
	_fill_tri(img, Vector2(cx + 1, 30), Vector2(cx + 1 + hw * 0.8, top - 2), Vector2(cx + 1, top - 2), _SAIL)
	if fishing:
		# A fishing line dangling off the bow.
		_fill_rect(img, int(cx - hw) + 4, int(top), int(cx - hw) + 6, 88, Color(0.85, 0.85, 0.85, 0.9))


static func _draw_warship(img: Image, fill: Color) -> void:
	var cx: float = 48.0
	var hw: float = 34.0
	var top: float = 54.0
	var bot: float = 80.0
	_fill_tri(img, Vector2(cx - hw, top), Vector2(cx + hw, top), Vector2(cx, bot), fill)  # big hull
	_fill_rect(img, int(cx - hw) + 4, int(top) - 8, int(cx + hw) - 4, int(top), Color(fill.r * 0.7, fill.g * 0.7, fill.b * 0.7))  # gun deck
	for gx in [cx - 22, cx - 7, cx + 8, cx + 18]:  # cannon muzzles
		_fill_rect(img, int(gx), int(top) - 6, int(gx) + 5, int(top) - 2, _DARK)
	_fill_rect(img, int(cx) - 1, 22, int(cx) + 1, int(top), _WOOD)  # mast
	_fill_tri(img, Vector2(cx + 1, 22), Vector2(cx + 1 + 24.0, top - 2), Vector2(cx + 1, top - 2), _SAIL)


# ---------------------------------------------------------------------------
# Drawing primitives
# ---------------------------------------------------------------------------

static func _ground(img: Image) -> void:
	_fill_rect(img, 0, 84, SIZE, SIZE, _GROUND)


static func _fill_rect(img: Image, x0: int, y0: int, x1: int, y1: int, col: Color) -> void:
	var ax: int = clampi(mini(x0, x1), 0, SIZE)
	var ay: int = clampi(mini(y0, y1), 0, SIZE)
	var bx: int = clampi(maxi(x0, x1), 0, SIZE)
	var by: int = clampi(maxi(y0, y1), 0, SIZE)
	for y in range(ay, by):
		for x in range(ax, bx):
			_blend(img, x, y, col)


static func _fill_tri(img: Image, a: Vector2, b: Vector2, c: Vector2, col: Color) -> void:
	var min_x: int = clampi(int(floor(min(a.x, min(b.x, c.x)))), 0, SIZE - 1)
	var max_x: int = clampi(int(ceil(max(a.x, max(b.x, c.x)))), 0, SIZE - 1)
	var min_y: int = clampi(int(floor(min(a.y, min(b.y, c.y)))), 0, SIZE - 1)
	var max_y: int = clampi(int(ceil(max(a.y, max(b.y, c.y)))), 0, SIZE - 1)
	var area: float = _edge(a, b, c)
	if absf(area) < 0.0001:
		return
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			var p := Vector2(float(x) + 0.5, float(y) + 0.5)
			var w0: float = _edge(b, c, p)
			var w1: float = _edge(c, a, p)
			var w2: float = _edge(a, b, p)
			# Inside if all edge functions share the triangle's winding sign.
			if (w0 >= 0.0 and w1 >= 0.0 and w2 >= 0.0) or (w0 <= 0.0 and w1 <= 0.0 and w2 <= 0.0):
				_blend(img, x, y, col)


static func _edge(a: Vector2, b: Vector2, p: Vector2) -> float:
	return (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)


## Alpha-composite col over the existing pixel (so semi-transparent accents like _DARK read as shade).
static func _blend(img: Image, x: int, y: int, col: Color) -> void:
	if x < 0 or y < 0 or x >= SIZE or y >= SIZE:
		return
	if col.a >= 0.999:
		img.set_pixel(x, y, col)
		return
	var dst: Color = img.get_pixel(x, y)
	img.set_pixel(x, y, dst.lerp(Color(col.r, col.g, col.b, 1.0), col.a))


static func _solid_texture(col: Color) -> ImageTexture:
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	img.fill(col)
	return ImageTexture.create_from_image(img)
