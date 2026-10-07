extends RefCounted
## Shared CC0 silhouettes. The manifest owns both games' distinct element ordering.
const MANIFEST_PATH := "res://assets/element_symbols/manifest.json"
static var _manifest: Dictionary = {}
static var _textures: Dictionary = {}

static func symbol_name(domain: String, element: int) -> String:
	if _manifest.is_empty():
		_manifest = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	var names: Array = _manifest.get("mappings", {}).get(domain, [])
	return str(names[element]) if element >= 0 and element < names.size() else ""

static func texture(domain: String, element: int, ink: Color = Color.WHITE) -> Texture2D:
	var key := symbol_name(domain, element)
	if key.is_empty() or key == "none":
		return null
	var variant := "black" if ink.r < 0.5 else "white"
	var path: String = _manifest.symbols[key][variant]
	if not _textures.has(path):
		_textures[path] = load(path)
	return _textures[path] as Texture2D

static func contrasting_ink(background: Color) -> Color:
	# Choose the greater WCAG luminance contrast, including on saturated colors.
	var linear := background.srgb_to_linear()
	var luminance := linear.r * 0.2126 + linear.g * 0.7152 + linear.b * 0.0722
	return Color.BLACK if luminance > 0.179 else Color.WHITE
