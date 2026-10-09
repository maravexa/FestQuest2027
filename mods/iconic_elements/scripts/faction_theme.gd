extends RefCounted
## Profile-local presentation settings for the twelve Original elements.

const VERSION := 2
const ProfileStore = preload("res://shared/util/profile_json.gd")
const DIRECTIONS := ["diagonal", "diagonal_reverse", "horizontal", "vertical", "radial", "square", "diamond"]
const COLOR_KEYS := ["primary", "alt", "highlight", "lowlight"]
const DEFAULT_PRIMARY: Array[Color] = [
	Color.TRANSPARENT, Color("d32fbe"), Color("48206e"), Color("f08a36"),
	Color("684025"), Color("176b37"), Color("ff3426"), Color("092b91"),
	Color("ffffff"), Color("b9f4ff"), Color("f2cc4d"), Color("000000"), Color("008b9f")]
const DEFAULT_ALT: Array[Color] = [
	Color.TRANSPARENT, Color("f6a3e4"), Color("c899f0"), Color("ffd1a8"),
	Color("bd8d5b"), Color("b4ee43"), Color("ffad24"), Color("55b8ff"),
	Color("d3d7df"), Color("289eea"), Color("d2b48c"), Color("747474"), Color("71f5ff")]

static var _scope := ""
static var _data: Dictionary = {}
static var _textures: Dictionary = {}

static func path() -> String:
	return ProfileMgr.get_profile_path("iconic_elements_factions.json") if ProfileMgr.has_profile() else ""


static func default_element(element: int) -> Dictionary:
	var primary := DEFAULT_PRIMARY[clampi(element, 1, 12)]
	var alt := DEFAULT_ALT[clampi(element, 1, 12)]
	return {
		"enabled": false,
		"primary": primary.to_html(false),
		"alt": alt.to_html(false),
		"highlight": primary.lightened(0.35).to_html(false),
		"lowlight": primary.darkened(0.45).to_html(false),
		"gradient_stops": ["primary", "alt"],
		"gradient": "diagonal",
		"sigil_path": "",
		"sigil_color": "highlight",
		"custom_sigil_color": Color.WHITE.to_html(false),
		"orb_scale": 0.72,
		"mark_scale": 0.82,
	}


static func defaults() -> Dictionary:
	var elements := {}
	for element in range(1, 13):
		elements[str(element)] = default_element(element)
	return {"version": VERSION, "enabled": false, "elements": elements}


static func load_profile(force := false) -> Dictionary:
	var current_scope := ProfileMgr.get_profile_dir() if ProfileMgr.has_profile() else ""
	if not force and current_scope == _scope and not _data.is_empty():
		return _data.duplicate(true)
	_scope = current_scope
	_data = defaults()
	_textures.clear()
	var file_path := path()
	if file_path.is_empty() or not FileAccess.file_exists(file_path):
		return _data.duplicate(true)
	var loaded: Dictionary = ProfileStore.read(file_path)
	if loaded.error != OK:
		return _data.duplicate(true)
	var candidate: Dictionary = loaded.data.duplicate(true) if loaded.data is Dictionary else {}
	if int(candidate.get("version", 0)) == 1 and _valid_document(candidate, 1):
		candidate.version = VERSION
		for element in range(1, 13):
			candidate.elements[str(element)].gradient_stops = ["primary", "alt"]
	elif not _valid_document(candidate):
		return _data.duplicate(true)
	_data = candidate
	return _data.duplicate(true)


static func save_profile(value: Dictionary, expected_scope: String = "") -> Error:
	var current_scope: String = ProfileMgr.get_profile_dir() if ProfileMgr.has_profile() else ""
	if not expected_scope.is_empty() and expected_scope != current_scope:
		return ERR_UNAUTHORIZED
	if not _valid_document(value) or current_scope.is_empty():
		return ERR_INVALID_DATA
	var status: Error = ProfileStore.write(current_scope.path_join("iconic_elements_factions.json"), value)
	if status == OK:
		_scope = current_scope
		_data = value.duplicate(true)
		_textures.clear()
	return status


static func settings(element: int) -> Dictionary:
	var document := load_profile()
	return document.elements.get(str(clampi(element, 1, 12)), default_element(element)).duplicate(true)


static func enabled(element: int) -> bool:
	var document := load_profile()
	return bool(document.get("enabled", false)) and bool(document.elements.get(str(element), {}).get("enabled", false))


static func texture(element: int, mark_crop: bool, fallback: Texture2D) -> Texture2D:
	if not enabled(element):
		return fallback
	var config := settings(element)
	var cache_key := "%d:%s:%s" % [element, str(mark_crop), JSON.stringify(config)]
	if _textures.has(cache_key):
		return _textures[cache_key]
	var rendered := make_texture(config, mark_crop, fallback)
	_textures[cache_key] = rendered
	return rendered


static func make_texture(config: Dictionary, mark_crop: bool, fallback: Texture2D) -> Texture2D:
	const EDGE := 256
	var image := Image.create(EDGE, EDGE, false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	var colors: Array[Color] = []
	var selected: Array = config.get("gradient_stops", ["primary", "alt"])
	for key: String in selected:
		if key not in COLOR_KEYS:
			continue
		colors.append(Color.from_string(str(config.get(key, "ffffff")), Color.WHITE))
	if colors.is_empty():
		colors.append(Color.from_string(str(config.get("primary", "ffffff")), Color.WHITE))
	var direction := str(config.get("gradient", "diagonal"))
	for y in EDGE:
		for x in EDGE:
			var uv := Vector2((x + 0.5) / EDGE, (y + 0.5) / EDGE)
			var centered := uv - Vector2(0.5, 0.5)
			if not mark_crop and centered.length_squared() > 0.25:
				continue
			var t := _gradient_amount(uv, direction)
			image.set_pixel(x, y, _sample_gradient(colors, t))
	var custom_path := str(config.get("sigil_path", ""))
	var custom_sigil := not custom_path.is_empty() and FileAccess.file_exists(custom_path)
	var sigil := _sigil_image(custom_path, fallback)
	if sigil != null and not sigil.is_empty():
		var scale := clampf(float(config.get("mark_scale" if mark_crop else "orb_scale", 0.75)), 0.2, 1.5)
		var target := maxi(1, roundi(EDGE * scale))
		sigil.resize(target, target, Image.INTERPOLATE_LANCZOS)
		# The bundled fallback is a complete, already-colored Original orb rather
		# than a bare glyph, so preserve it. Uploaded transparent sigils take the
		# selected quick/custom tint.
		if custom_sigil:
			var tint := _sigil_color(config)
			for y in sigil.get_height():
				for x in sigil.get_width():
					var source := sigil.get_pixel(x, y)
					sigil.set_pixel(x, y, Color(tint.r, tint.g, tint.b, source.a * tint.a))
		var origin := Vector2i((EDGE - sigil.get_width()) / 2, (EDGE - sigil.get_height()) / 2)
		image.blend_rect(sigil, Rect2i(Vector2i.ZERO, sigil.get_size()), origin)
	return ImageTexture.create_from_image(image)


static func _gradient_amount(uv: Vector2, direction: String) -> float:
	var centered := uv - Vector2(0.5, 0.5)
	match direction:
		"diagonal_reverse": return clampf((uv.x + 1.0 - uv.y) * 0.5, 0.0, 1.0)
		"horizontal": return uv.x
		"vertical": return uv.y
		"radial": return clampf(centered.length() * 1.41421356, 0.0, 1.0)
		"square": return clampf(maxf(absf(centered.x), absf(centered.y)) * 2.0, 0.0, 1.0)
		"diamond": return clampf(absf(centered.x) + absf(centered.y), 0.0, 1.0)
		_: return clampf((uv.x + uv.y) * 0.5, 0.0, 1.0)


static func _sample_gradient(colors: Array[Color], amount: float) -> Color:
	if colors.size() == 1:
		return colors[0]
	var scaled := clampf(amount, 0.0, 1.0) * float(colors.size() - 1)
	var index := mini(colors.size() - 2, int(floorf(scaled)))
	return colors[index].lerp(colors[index + 1], scaled - index)


static func _sigil_image(custom_path: String, fallback: Texture2D) -> Image:
	var result := Image.new()
	if not custom_path.is_empty() and FileAccess.file_exists(custom_path) and result.load(custom_path) == OK:
		return result
	if fallback == null:
		return null
	return fallback.get_image()


static func _sigil_color(config: Dictionary) -> Color:
	var choice := str(config.get("sigil_color", "highlight"))
	if choice in COLOR_KEYS:
		return Color.from_string(str(config.get(choice, "ffffff")), Color.WHITE)
	if choice == "black":
		return Color.BLACK
	if choice == "white":
		return Color.WHITE
	return Color.from_string(str(config.get("custom_sigil_color", "ffffff")), Color.WHITE)


static func _valid_document(value: Variant, accepted_version := VERSION) -> bool:
	if not value is Dictionary or int(value.get("version", 0)) != accepted_version or not value.get("enabled") is bool or not value.get("elements") is Dictionary:
		return false
	for element in range(1, 13):
		var config: Variant = value.elements.get(str(element))
		if not config is Dictionary or not config.get("enabled") is bool:
			return false
		for key: String in COLOR_KEYS:
			if not config.get(key) is String or not Color.html_is_valid(str(config[key])):
				return false
		if str(config.get("gradient", "")) not in DIRECTIONS:
			return false
		if accepted_version >= 2:
			var stops: Variant = config.get("gradient_stops")
			if not stops is Array or stops.is_empty():
				return false
			for key: Variant in stops:
				if not key is String or key not in COLOR_KEYS:
					return false
		if str(config.get("sigil_color", "")) not in COLOR_KEYS + ["white", "black", "custom"]:
			return false
		if not config.get("custom_sigil_color") is String or not Color.html_is_valid(str(config.custom_sigil_color)):
			return false
		for scale_key: String in ["orb_scale", "mark_scale"]:
			var scale: Variant = config.get(scale_key)
			if not (scale is int or scale is float) or not is_finite(float(scale)) or float(scale) < 0.2 or float(scale) > 1.5:
				return false
		var sigil_path: Variant = config.get("sigil_path", "")
		if not sigil_path is String:
			return false
	return true
