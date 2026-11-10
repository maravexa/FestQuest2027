extends RefCounted
## Data-only identities. This contract never loads or registers executable providers.
const VERSION := 1
const CORE_GAMES := ["icons_and_minions", "icons_td", "empire_icon", "icon_brawl", "icon_arena"]

static func safe_id(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.length() > 128: return false
	for ch: String in value:
		if not "abcdefghijklmnopqrstuvwxyz0123456789_".contains(ch): return false
	return true

static func errors(manifest: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if manifest.has("extension"):
		if not safe_id(manifest.get("mod_id")):out.append("hierarchical mod identity must be a safe identifier")
		if manifest.get("mod_id") in CORE_GAMES or manifest.get("mod_id") in ["icons_mini", "overworld", "core_tcg"]: out.append("mod identity is reserved by a core game")
		var value: Variant = manifest.extension
		if not value is Dictionary or value.size() != 3 or value.get("version") != VERSION or value.get("kind") not in ["overworld", "minigame", "tuning"] or not safe_id(value.get("parent")):
			out.append("extension requires only version 1, kind and safe parent")
		elif value.parent == manifest.get("mod_id") or value.parent == "icons_mini":
			out.append("extension cannot parent itself or the launcher")
		elif value.kind == "overworld" and value.parent != "overworld" or value.kind == "minigame" and value.parent not in CORE_GAMES or value.kind == "tuning" and value.parent == "overworld":
			out.append("extension kind and parent disagree")
		if value is Dictionary and (not manifest.get("games") is Array or manifest.games != [value.get("parent")]):out.append("hierarchical packs must target exactly their declared parent")
	if manifest.has("content_contract"):
		var value: Variant = manifest.content_contract
		if not value is Dictionary or value.size() != 4 or value.get("version") != VERSION or not safe_id(value.get("base")) or not value.get("available") is Array or not value.get("planned_unlockable") is Array:
			out.append("content_contract requires version, base, available and planned_unlockable")
		else:
			var seen := {}
			for list: Array in [value.available, value.planned_unlockable]:
				if list.size() > 32: out.append("content season list exceeds 32")
				for id: Variant in list:
					if not safe_id(id) or seen.has(id): out.append("content seasons must be unique safe identities")
					seen[id] = true
			if value.base not in value.available: out.append("base content must be available")
	return out

static func visible_in(mod: Dictionary, scope: StringName) -> bool:
	var value: Dictionary = mod.get("extension", {})
	if scope == &"": return true
	if scope == &"icons_mini": return value.get("kind") == "minigame"
	if not value.is_empty(): return value.get("parent") == str(scope)
	# Legacy all-game packs never leak into a modded minigame's own child list.
	if str(scope) not in CORE_GAMES and scope != &"overworld": return false
	var games: Array = mod.get("games", [])
	return games.is_empty() or str(scope) in games

static func dependency_error(mod: Dictionary, parents: Array[Dictionary]) -> String:
	var extension: Dictionary = mod.get("extension", {})
	if extension.is_empty() or extension.get("parent") in CORE_GAMES or extension.get("parent") == "overworld": return ""
	for parent: Dictionary in parents:
		if parent.get("mod_id") != extension.get("parent"): continue
		if parent.get("extension", {}).get("kind") != "minigame": return "Parent is not a minigame extension."
		if not bool(parent.get("enabled", false)): return "Parent minigame is disabled or unavailable."
		return ""
	return "Parent minigame is missing."
