extends RefCounted
## Dormant conversion-mode save compatibility; Original catalogues never read these mappings.
## Creates independent mod definitions. Source resources are never modified.
const ELEMENTS = ["Chroma", "Entropy", "Death", "Gravity", "Earth", "Life", "Fire", "Water", "Light", "Air", "Time", "Darkness", "Aether"]
const ABILITIES = ["none", "firebolt", "icebolt", "lightning", "poison", "heal", "drainlife", "growth", "destroy", "rewind"]
const KINDS = ["creature", "weapon", "shield", "spell"]
const SAVE_PATH = "user://iconic_elements/overrides.json"
var rules: Dictionary = {}
var overrides: Dictionary = {}
var cards: Dictionary = {}
var error: String = ""

func _init() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://mods/iconic_elements/data/conversion_rules.json"))
	if not data is Dictionary:
		error = "Conversion rules are missing or invalid. Include the mod JSON files in this build."
		return
	for key: String in ["element_map", "faction_fallback", "keyword_map", "element_ability", "card_overrides"]:
		if not data.get(key) is Dictionary:
			error = "Conversion rules are missing section: " + key
			return
	rules = data

func load_overrides(path: String = SAVE_PATH) -> bool:
	if not FileAccess.file_exists(path):
		return true
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or data.get("version") != 1 or not data.get("cards") is Dictionary:
		error = "Invalid override file; existing mappings were kept."
		return false
	var validated: Dictionary = {}
	for id: String in data.cards:
		if not valid_override(data.cards[id]):
			error = "Invalid override for %s; existing mappings were kept." % id
			return false
		validated[id] = data.cards[id].duplicate(true)
	overrides = validated
	error = ""
	return true

func valid_override(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	for key: String in value:
		var v: Variant = value[key]
		match key:
			"element", "cost", "attack", "hp", "block":
				if not (v is int or v is float) or not is_finite(float(v)) or float(v) != floor(float(v)):
					return false
				var minimum: int = 1 if key in ["element", "hp"] else 0
				var maximum: int = 12 if key == "element" else 99
				if v < minimum or v > maximum:
					return false
			"kind":
				if not v in KINDS:
					return false
			"ability":
				if not v in ABILITIES:
					return false
			_:
				return false
	return true

func save_overrides(path: String = SAVE_PATH) -> Error:
	for value: Variant in overrides.values():
		if not valid_override(value):
			return ERR_INVALID_DATA
	var result := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if result != OK:
		return result
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify({"version": 1, "cards": overrides}, "\t"))
	file.flush()
	result = file.get_error()
	file.close()
	if result != OK:
		return result
	return DirAccess.rename_absolute(path + ".tmp", path)

func rebuild(sources: Array) -> void:
	cards.clear()
	for source: CardDefinition in sources:
		if source.season in [Constants.Season.S25, Constants.Season.S26]:
			cards[str(source.id)] = convert_card(source)
	for element in range(1, 13):
		var id := "ie_pillar_%d" % element
		cards[id] = {"id": id, "name": ELEMENTS[element] + " Pillar", "kind": "pillar", "source_season": -1,
			"element": element, "cost": 0, "attack": 0, "hp": 1, "block": 0,
			"ability": "pillar", "source_ability": "Generated resource", "notes": "Produces 1 quanta at end of your turn."}

func convert_card(source: CardDefinition) -> Dictionary:
	var ability: CardAbility = source.attack_ability
	var kind := "creature"
	var slot := "ATK"
	if source.card_class == Constants.CardClass.GEAR:
		ability = source.get_gear_ability()
		kind = "shield" if source.defense > source.attack else "weapon"
		slot = "GEAR"
	elif source.card_class == Constants.CardClass.SPECIAL:
		ability = source.get_special_ability()
		kind = "spell"
		slot = "SPECIAL"
	var source_element: String = Constants.ElementType.find_key(ability.element) if ability else "PHYSICAL"
	var faction: String = Constants.GuildFaction.find_key(source.faction)
	var element: int = int(rules.element_map.get(source_element, rules.faction_fallback.get(faction, 4)))
	var keyword := str(ability.keyword) if ability else ""
	var mapped: String = rules.keyword_map.get(keyword, rules.element_ability.get(source_element, "none"))
	var notes := "Prototype conversion; %s only. " % slot
	if not keyword.is_empty() and not rules.keyword_map.has(keyword):
		notes += "Review: %s has no direct mapping; elemental fallback used. " % keyword
	if kind in ["weapon", "shield"]:
		notes += "Gear slot inferred from base ATK/DEF; review classification. "
	if kind == "spell" and mapped == "none":
		mapped = "lightning"
		notes += "Utility spell approximated as lightning. "
	var attack := clampi(source.attack + (ability.damage_modifier if ability else 0), 0, 20)
	var hp := clampi(source.hp + (ability.health_modifier if ability else 0), 1, 30)
	var block := clampi(source.defense + (ability.shield_modifier if ability else 0), 0, 5) if kind == "shield" else 0
	var cost := clampi(ceili((attack + hp * 0.5 + block * 2) / 3.0), 1, 12)
	var card := {"id": str(source.id), "name": source.card_name, "kind": kind, "source_season": int(source.season),
		"element": element, "cost": cost, "attack": attack, "hp": hp, "block": block,
		"ability": mapped, "source_ability": "%s: %s [%s / %s]" % [slot, ability.ability_name if ability else "None", source_element, keyword],
		"notes": notes, "art": source.art_thumbnail if source.art_thumbnail else source.art_battle}
	card.merge(rules.card_overrides.get(str(source.id), {}), true)
	card.merge(overrides.get(str(source.id), {}), true)
	# JSON numbers are floats; quanta dictionaries use integer element keys.
	for key: String in ["element", "cost", "attack", "hp", "block"]:
		card[key] = int(card[key])
	return card

func starter_deck(element: int) -> Array:
	var pool: Array = []
	var ids := cards.keys()
	ids.sort()
	for id: String in ids:
		if cards[id].element == element and cards[id].kind == "creature":
			pool.append(id)
	# Elements with few authored creatures use a documented mixed-element fallback.
	if pool.is_empty():
		for id: String in ids:
			if cards[id].kind == "creature":
				pool.append(id)
	# Lead the demonstration pools with reviewed signature cards when available.
	for id: String in rules.card_overrides:
		if id in pool:
			pool.erase(id)
			pool.push_front(id)
	var deck: Array = []
	if pool.is_empty():
		return deck
	for i in 18:
		deck.append(pool[i % mini(pool.size(), 6)])
	for i in 12:
		deck.append("ie_pillar_%d" % int(cards[deck[i]].element))
	# Include equipment and spells when this element has them.
	var utility: Array = []
	for id: String in ids:
		if cards[id].element == element and cards[id].kind in ["weapon", "shield", "spell"]:
			utility.append(id)
	for i in mini(6, utility.size()):
		deck[i] = utility[i]
	return deck


func level_definitions() -> Array[Dictionary]:
	return [
		{"id": 0, "name": "Level 0", "description": "Learn the elements against an apprentice.", "hp": 60, "mark_power": 1, "draw_power": 1, "ai_strength": 0},
		{"id": 1, "name": "Level 1", "description": "A fair duel against a single-element deck.", "hp": 100, "mark_power": 1, "draw_power": 1, "ai_strength": 1},
		{"id": 2, "name": "Level 2", "description": "An adept who removes threats and protects their field.", "hp": 100, "mark_power": 1, "draw_power": 1, "ai_strength": 2},
		{"id": 3, "name": "Level 3", "description": "A master with a stronger deck and 125 health.", "hp": 125, "mark_power": 1, "draw_power": 1, "ai_strength": 3},
		{"id": 4, "name": "Level 4", "description": "An archmage with 150 health and double mark production.", "hp": 150, "mark_power": 2, "draw_power": 1, "ai_strength": 3},
		{"id": 5, "name": "Top 50", "description": "Elite local challenge: 175 health, two draws and double mark.", "hp": 175, "mark_power": 2, "draw_power": 2, "ai_strength": 4},
		{"id": 6, "name": "False God", "description": "Face 200 health, two draws and triple mark production.", "hp": 200, "mark_power": 3, "draw_power": 2, "ai_strength": 4},
	]

func level_deck(level_id: int, element: int) -> Array:
	if level_id <= 1:
		return starter_deck(element)
	var pool: Array = []
	for id: String in cards:
		if int(cards[id].element) == element and cards[id].kind == "creature":
			pool.append(id)
	if pool.is_empty():
		return starter_deck(element)
	pool.sort_custom(func(a: String, b: String) -> bool:
		var score_a: float = (float(cards[a].attack) + float(cards[a].hp) * 0.65 + (2.0 if cards[a].ability != "none" else 0.0)) / maxf(1.0, float(cards[a].cost))
		var score_b: float = (float(cards[b].attack) + float(cards[b].hp) * 0.65 + (2.0 if cards[b].ability != "none" else 0.0)) / maxf(1.0, float(cards[b].cost))
		return a < b if is_equal_approx(score_a, score_b) else score_a > score_b)
	var deck: Array = []
	var creature_count := 18 if level_id < 5 else 24
	for i in creature_count:
		deck.append(pool[i % mini(pool.size(), 6)])
	var utility: Array = []
	for id: String in cards:
		if int(cards[id].element) == element and cards[id].kind in ["weapon", "shield", "spell"]:
			utility.append(id)
	utility.sort()
	for i in mini(6, utility.size()):
		deck.append(utility[i])
	var pillar_count := 12 if level_id < 5 else 18
	for i in pillar_count:
		deck.append("ie_pillar_%d" % element)
	return deck

static func ability_description(id: String) -> String:
	return {
		"none": "No activated ability.", "pillar": "Produces 1 quanta of its element at the end of your turn.",
		"firebolt": "Deal 3 damage to an enemy player or creature.",
		"lightning": "Deal 3 damage to an enemy player or creature.",
		"icebolt": "Deal 2 damage. Freeze a surviving creature for two attacks.",
		"poison": "Give an enemy player or creature 1 persistent poison.",
		"heal": "Restore up to 5 health to a friendly player or creature.",
		"drainlife": "Deal 2 damage to an enemy and restore that much health to your player.",
		"growth": "Give a friendly creature +2 attack and +2 health.",
		"destroy": "Destroy an enemy pillar, weapon or shield.",
		"rewind": "Return an enemy creature to the top of its owner's deck.",
	}.get(id, "")
