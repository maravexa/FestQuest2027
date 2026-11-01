extends RefCounted
## Profile-local presentation settings for all core TCG factions.

const OrbRenderer = preload("res://shared/ui/faction_orb_renderer.gd")
const VERSION := 2
const ProfileStore = preload("res://shared/util/profile_json.gd")
const DIRECTIONS := ["diagonal", "diagonal_reverse", "horizontal", "vertical", "radial", "square", "diamond"]
const COLOR_KEYS := ["primary", "alt", "highlight", "lowlight"]
# CC0 PNG templates from assets/element_symbols; indices follow GuildFaction.
const SIGILS := ["sword", "star", "earth", "wind", "flame", "skull",
	"claws", "moon", "drop", "entropy", "earth", "sun", "skull",
	"sword", "bolt", "leaf", "sun", "wind", "chroma", "claws"]
class ChangeEvents extends RefCounted:
	signal changed
static var events := ChangeEvents.new()

static var _scope := ""
static var _data: Dictionary = {}
static var _textures: Dictionary = {}

static func path() -> String:
	return ProfileMgr.get_profile_path("tcg_factions.json") if ProfileMgr.has_profile() else ""


static func default_faction(element: int) -> Dictionary:
	var primary: Color = Constants.GUILD_FILL_COLORS.get(element, Color.GRAY)
	var alt: Color = Constants.GUILD_ALT_COLORS.get(element, Color.WHITE)
	return {
		"enabled": true,
		"primary": primary.to_html(false),
		"alt": alt.to_html(false),
		"highlight": primary.lightened(0.35).to_html(false),
		"lowlight": primary.darkened(0.45).to_html(false),
		"gradient_stops": ["primary", "alt"],
		"gradient": "diagonal",
		"sigil_path": sigil_path(element),
		"sigil_color": "highlight",
		"custom_sigil_color": Color.WHITE.to_html(false),
		"orb_scale": 0.72,
		"mark_scale": 0.82,
	}


static func defaults() -> Dictionary:
	var factions := {}
	for element in Constants.GuildFaction.values():
		factions[str(element)] = default_faction(element)
	return {"version": VERSION, "enabled": true, "factions": factions}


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
	if not _valid_document(candidate):
		return _data.duplicate(true)
	_data = candidate
	return _data.duplicate(true)


static func save_profile(value: Dictionary, expected_scope: String = "") -> Error:
	var current_scope: String = ProfileMgr.get_profile_dir() if ProfileMgr.has_profile() else ""
	if not expected_scope.is_empty() and expected_scope != current_scope:
		return ERR_UNAUTHORIZED
	if not _valid_document(value) or current_scope.is_empty():
		return ERR_INVALID_DATA
	var status: Error = ProfileStore.write(current_scope.path_join("tcg_factions.json"), value)
	if status == OK:
		_scope = current_scope
		_data = value.duplicate(true)
		_textures.clear()
		events.changed.emit()
	return status


static func settings(element: int) -> Dictionary:
	var document := load_profile()
	return document.factions.get(str(element), default_faction(element)).duplicate(true)


static func enabled(element: int) -> bool:
	var document := load_profile()
	return bool(document.get("enabled", false)) and bool(document.factions.get(str(element), {}).get("enabled", false))


static func sigil_path(faction: int) -> String:
	return "res://assets/element_symbols/white/%s.png" % SIGILS[clampi(faction, 0, SIGILS.size() - 1)]


static func texture(faction: int) -> Texture2D:
	var config := settings(faction) if enabled(faction) else default_faction(faction)
	var cache_key := "%d:%s" % [faction, JSON.stringify(config)]
	if not _textures.has(cache_key):
		_textures[cache_key] = OrbRenderer.request_texture(config, false, load(sigil_path(faction)) as Texture2D)
	return _textures[cache_key]


static func make_texture(config: Dictionary, mark_crop: bool, fallback: Texture2D) -> Texture2D:
	return OrbRenderer.make_texture(config, mark_crop, fallback)


static func _valid_document(value: Variant, accepted_version := VERSION) -> bool:
	if not value is Dictionary or int(value.get("version", 0)) != accepted_version or not value.get("enabled") is bool or not value.get("factions") is Dictionary:
		return false
	for element in Constants.GuildFaction.values():
		var config: Variant = value.factions.get(str(element))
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
