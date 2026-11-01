extends RefCounted
## Profile-local presentation settings for the twelve Original elements.

const OrbRenderer = preload("res://shared/ui/faction_orb_renderer.gd")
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
static var _revision := 0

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
	_revision += 1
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
		_revision += 1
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
	var rendered := OrbRenderer.request_texture(config, mark_crop, fallback)
	_textures[cache_key] = rendered
	return rendered


static func make_texture(config: Dictionary, mark_crop: bool, fallback: Texture2D) -> Texture2D:
	return OrbRenderer.make_texture(config, mark_crop, fallback)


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

## Monotonic process-local revision; avoids copying the complete theme on every binding.
static func revision() -> int:
	var scope := ProfileMgr.get_profile_dir() if ProfileMgr.has_profile() else ""
	if scope != _scope or _data.is_empty(): load_profile()
	return _revision
