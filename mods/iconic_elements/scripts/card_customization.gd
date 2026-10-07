extends RefCounted
## The editable subset is shared by persistence, native setup and the LAN boundary.
const RANGES := {"element": [0, 12], "attack": [-99, 99], "hp": [-99, 99], "block": [-99, 99], "cost": [0, 75], "cost_element": [0, 12], "cast_cost": [0, 75], "cast_element": [0, 12]}

static func valid(changes: Variant) -> bool:
	if not changes is Dictionary:
		return false
	for key: Variant in changes:
		if RANGES.has(key):
			var value: Variant = changes[key]
			if not (value is int or value is float) or not is_finite(float(value)) or float(value) != floorf(float(value)) or value < RANGES[key][0] or value > RANGES[key][1]:
				return false
		else:
			return false
	return true

static func apply(card: Dictionary, changes: Dictionary) -> void:
	for key: String in changes:
		card[key] = int(changes[key]) if RANGES.has(key) else changes[key]
	if card.kind == "shield":
		card.hp = int(changes.get("block", card.hp))
		card.block = card.hp
static func native_overrides(cards: Dictionary) -> Array:
	var result: Array = []
	for card: Dictionary in cards.values():
		var changes: Dictionary = card.get("mod_override", {})
		var entry := {"code": int(card.code)}
		for key: String in RANGES:
			if key != "block" and (changes.has(key) or key == "hp" and changes.has("block")):
				entry[key] = int(card[key])
		if entry.size() > 1:
			result.append(entry)
	return result
