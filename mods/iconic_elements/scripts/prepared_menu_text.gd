extends RefCounted
## Bounded display-only values. Never retain cards, models, textures, controls or callbacks.
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const FactionTheme = preload("res://mods/iconic_elements/scripts/faction_theme.gd")
const MAX_ENTRIES := 256
const MAX_BYTES := 2 * 1024 * 1024
static var _entries: Dictionary = {}
static var _bytes := 0
static var _scope := ""
static var _theme_revision := -1
static var hits := 0
static var misses := 0

static func clear() -> void:
	_entries.clear()
	_bytes = 0

static func values(payload: Dictionary, title: String, compact: bool) -> Dictionary:
	var scope := ProfileMgr.get_profile_dir() if ProfileMgr.has_profile() else ""
	var revision := FactionTheme.revision()
	if scope != _scope or revision != _theme_revision:
		clear()
		_scope = scope
		_theme_revision = revision
	# Compare the complete authored/runtime payload, including unknown future fields. This
	# detects in-place/nested edits without relying on callers to increment a revision.
	var signature := JSON.stringify([payload, title, compact])
	if _entries.has(signature):
		hits += 1
		var entry: Dictionary = _entries[signature]
		_entries.erase(signature)
		_entries[signature] = entry
		return entry.values.duplicate()
	misses += 1
	var element := int(payload.get("element", 0))
	var cost_element := Adapter.cost_element(payload)
	var path := Adapter.pip_path(cost_element)
	if path.is_empty(): path = "res://assets/element_symbols/svg/chroma.svg"
	var amount := int(payload.get("cost", 0))
	var result := {
		"fill": Adapter.card_surface(element, 0.94),
		"accent": Adapter.element_text_color(element),
		"title": title,
		"rules": Adapter.formatted_rules(payload) if compact else Adapter.ability_caption(payload),
		"badges": "  ".join(Adapter.status_lines_bbcode(payload).filter(func(line: String) -> bool: return not line.contains("Charges "))) if compact else "",
		"cost": ("[color=#%s]%d[/color] " % [Adapter.element_text_color(cost_element).to_html(false), amount] if amount > 0 else "") + "[img=14x14]%s[/img]" % path,
		"stats": Adapter.stats_bbcode(payload) if compact else "",
		"type": Catalog.ELEMENTS[element] + (" ↑" if bool(payload.get("upgraded", false)) else ""),
	}
	var weight := signature.to_utf8_buffer().size() + JSON.stringify(result).to_utf8_buffer().size()
	if weight <= MAX_BYTES:
		while not _entries.is_empty() and (_entries.size() >= MAX_ENTRIES or _bytes + weight > MAX_BYTES):
			var oldest: String = _entries.keys()[0]
			_bytes -= int(_entries[oldest].bytes)
			_entries.erase(oldest)
		_entries[signature] = {"values": result.duplicate(), "bytes": weight}
		_bytes += weight
	return result

static func statistics() -> Dictionary:
	return {"entries": _entries.size(), "bytes": _bytes, "hits": hits, "misses": misses}
