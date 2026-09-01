## audit_card_text.gd — flags cards whose PRINTED TEXT and ACTUAL MECHANICS disagree.
##
## A card's rules text is a promise. This walks every CardDefinition in the CardDatabase and
## compares each ability's `description` against the fields and keyword behaviour the engine
## actually resolves, reporting every place the two say different things.
##
## Run: godot --headless --script tools/audit_card_text.gd [-- --season=S25]
##
## Checks (see the CHECK_* constants for the ids used in the report):
##   ELEM_MISMATCH   an element named in the text is not the ability's `element`
##   PCT_MISMATCH    a percentage in the text is not the keyword's resolved parameter
##   STAT_MISMATCH   a +N SHD/DMG/SPD/HP claim is not the matching modifier field
##   WIDER_THAN_TEXT the keyword covers strictly more than the text promises
##   DEAD_FIELD      data is authored that the engine never reads for this keyword
##   UNDOC_TYPE      an intrinsic Living-type rule applies that no text on the card mentions
##   KEYWORD_CONSTANT a number the text quotes for a keyword whose payout the engine hard-codes
##   NO_TEXT         a mechanical keyword is printed with no description at all
##   INDEX_UNPRINTED a keyword granted only through the top-level `keywords` array (an always-on
##                   grant no ability slot claims) that no text on the card names
##   NAME_COLLISION  an ability named after a DIFFERENT registered keyword ("Loot" on a RECYCLE
##                   ability) — the flavour name is allowed to differ from the id, but it may not
##                   be another id
extends SceneTree

const CONSTS_PATH := "res://autoloads/constants/core_enums.gd"
const TCG_CONSTS_PATH := "res://autoloads/constants/tcg_constants.gd"

var _frames: int = 0
var _season_filter: String = ""
var _findings: Array[Dictionary] = []
var _elem_keys: Array = []
var _antidote_default: Array = []
var _registry: Array = []

func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--season="):
			_season_filter = arg.substr(9).to_upper()

func _process(_delta: float) -> bool:
	# Autoload _ready() has not run on frame 0 — CardDatabase would still be empty.
	_frames += 1
	if _frames < 3:
		return false
	_run()
	return true

func _run() -> void:
	var db: Node = root.get_node_or_null("CardDatabase")
	if db == null:
		printerr("audit_card_text: CardDatabase autoload not found")
		quit(1)
		return
	var core: GDScript = load(CONSTS_PATH)
	_elem_keys = core.ElementType.keys()
	_antidote_default = core.ANTIDOTE_ELEMENTS
	var tcg: GDScript = load(TCG_CONSTS_PATH)
	_registry = tcg.KEYWORD_REGISTRY

	var cards: Array = db.get_all_cards()
	var scanned: int = 0
	for def: CardDefinition in cards:
		if _season_filter != "" and str(core.Season.keys()[def.season]) != _season_filter:
			continue
		scanned += 1
		_audit_card(def, core)

	_report(scanned)

# ---------------------------------------------------------------------------
# Per-card audit
# ---------------------------------------------------------------------------

func _audit_card(def: CardDefinition, core: GDScript) -> void:
	var slots: Array[Dictionary] = [
		{"name": "ATTACK", "ability": def.attack_ability},
		{"name": "DEFENSE", "ability": def.defense_ability},
		{"name": "PASSIVE", "ability": def.passive_ability},
	]
	for slot: Dictionary in slots:
		var ab: CardAbility = slot["ability"] as CardAbility
		if ab == null:
			continue
		_audit_ability(def, str(slot["name"]), ab, core)
		_audit_name_collision(def, str(slot["name"]), ab)
	if def.gear_ability != null:
		_audit_name_collision(def, "GEAR", def.gear_ability)
	_audit_index_only(def)
	_audit_living_type(def, core)

## Keywords in the top-level `keywords` array that no ability slot claims are always-on grants
## (docs/ICONS_AND_MINIONS.md → "Stance decides when a keyword is live"). S26 uses the array as a
## second passive slot on purpose; the convention is that such a grant must be PRINTED somewhere on
## the card, or the player has no way to learn the creature carries it.
func _audit_index_only(def: CardDefinition) -> void:
	var slot_kws: Array[StringName] = []
	for ability: Variant in [def.attack_ability, def.defense_ability, def.passive_ability, def.gear_ability]:
		var ab: CardAbility = ability as CardAbility
		if ab != null and ab.keyword != &"":
			slot_kws.append(ab.keyword)
	var all_text: String = _all_text(def).to_upper()
	for kw: StringName in def.keywords:
		if kw in slot_kws:
			continue
		var token: String = str(kw)
		if all_text.find(token) < 0 and all_text.find(token.replace("_", " ")) < 0:
			_flag(def, "INDEX", "INDEX_UNPRINTED",
				"%s is granted only through the keywords array and nothing on the card names it" % kw)

## An ability's flavour name may differ from its keyword — that is the whole point of the split —
## but it must not BE another registered keyword, or the card reads as carrying a mechanic it does
## not have (twelve RECYCLE abilities were named "Loot").
func _audit_name_collision(def: CardDefinition, slot: String, ab: CardAbility) -> void:
	if ab.ability_name == "":
		return
	var normalised: String = ""
	for ch: String in ab.ability_name.to_upper():
		normalised += ch if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") else "_"
	while normalised.find("__") >= 0:
		normalised = normalised.replace("__", "_")
	normalised = normalised.strip_edges().trim_prefix("_").trim_suffix("_")
	var own: String = str(ab.keyword)
	for entry: Dictionary in _registry:
		var id: String = str(entry["id"])
		if id == normalised and id != own:
			_flag(def, slot, "NAME_COLLISION",
				"ability is named \"%s\" but its keyword is %s — the name is the id of a different keyword" % [
					ab.ability_name, own if own != "" else "(none)"])

func _audit_ability(def: CardDefinition, slot: String, ab: CardAbility, core: GDScript) -> void:
	var text: String = ab.description.strip_edges()
	var upper: String = text.to_upper()

	# --- NO_TEXT: a keyword with a real mechanic and nothing printed about it ------------------
	if text == "" and ab.keyword != &"":
		_flag(def, slot, "NO_TEXT", "%s is printed with no description" % ab.keyword)

	# --- DEAD_FIELD: elemental_resistances is read for ANTIDOTE and RESIST only -----------------
	if not ab.elemental_resistances.is_empty() and ab.keyword != &"ANTIDOTE" and ab.keyword != &"RESIST":
		_flag(def, slot, "DEAD_FIELD",
			"elemental_resistances=%s authored on a %s ability — only ANTIDOTE and RESIST read that field, so it changes nothing" % [
				_elem_list(ab.elemental_resistances), ab.keyword if ab.keyword != &"" else &"(no keyword)"])

	if text == "":
		return

	# --- ELEM_MISMATCH -------------------------------------------------------------------------
	# Only claims the `element` field actually answers are checked: "<ELEM> DMG/damage" and
	# "deals <ELEM>". A passive that merely uses the WORD (Soul Reaper's "Heal half of max HP",
	# High Heat's hard-coded fire) is not making a claim about this ability's element, and flagging
	# those buried the real hits in noise.
	var named: Array[int] = _elements_named_in(upper)
	var claimed_dmg: Array[int] = _damage_elements_named_in(upper)
	if ab.keyword == &"RESIST":
		# A RESIST's coverage is its elemental_resistances, else its `element`; every element the
		# text names AS RESISTED must be covered. An element the text names as what the ability
		# DEALS ("SANGUINE strike", "deals FIRE") is the attack half of a ward-on-an-attack ability
		# (Headmistress Mara's Sunwalker's Blend) and is not a resistance claim.
		var wards: Array = ab.elemental_resistances if not ab.elemental_resistances.is_empty() else [ab.element]
		var uncovered: Array[int] = []
		for e: int in named:
			if e in claimed_dmg or _element_is_struck_with(upper, e):
				continue
			if not (e in wards):
				uncovered.append(e)
		if not uncovered.is_empty():
			_flag(def, slot, "ELEM_MISMATCH",
				"text promises resistance to %s but the RESIST wards %s — that is what the engine reduces" % [
					_elem_list(uncovered), _elem_list(wards)])
	elif ab.keyword != &"ANTIDOTE":
		if not claimed_dmg.is_empty() and not (int(ab.element) in claimed_dmg):
			_flag(def, slot, "ELEM_MISMATCH",
				"text says it deals %s damage but the ability's element is %s" % [
					_elem_list(claimed_dmg), _elem_name(ab.element)])

	# --- ANTIDOTE scope vs the elements the text names ----------------------------------------
	if ab.keyword == &"ANTIDOTE":
		var covered: Array = ab.elemental_resistances if not ab.elemental_resistances.is_empty() else _antidote_default
		var covered_ints: Array[int] = []
		for e: int in covered:
			covered_ints.append(int(e))
		if not named.is_empty():
			var extra: Array[int] = []
			for e: int in covered_ints:
				if e not in named:
					extra.append(e)
			if not extra.is_empty():
				_flag(def, slot, "WIDER_THAN_TEXT",
					"text promises %s but ANTIDOTE also resists %s (and blocks those stacks outright)" % [
						_elem_list(named), _elem_list(extra)])

	# --- WIDER_THAN_TEXT: RESIST's attack-type widening --------------------------------------
	# PHYSICAL is the ONE element that still widens to attack types (DamagePipeline.resist_covers).
	# MAGIC no longer covers spells — that union was removed in the 0.6.1 ward split, and this tool
	# kept flagging it for a full minor version afterwards: keyword semantics re-encoded by hand
	# drift, which is why the registry now carries a `rule` per id.
	if ab.keyword == &"RESIST":
		var wards: Array = ab.elemental_resistances if not ab.elemental_resistances.is_empty() else [ab.element]
		if int(core.ElementType.PHYSICAL) in wards:
			_flag(def, slot, "WIDER_THAN_TEXT",
				"a PHYSICAL resist also covers EVERY melee and ranged attack whatever its element (DamagePipeline.resist_covers) — the text reads as element-only")
	if ab.keyword == &"RESIST_MELEE" and upper.find("RANGED") < 0:
		_flag(def, slot, "WIDER_THAN_TEXT",
			"RESIST_MELEE halves RANGED attacks as well as melee ones — the text mentions only melee")

	# --- PCT_MISMATCH: a percentage in the text vs the keyword's resolved parameter ------------
	_check_percent(def, slot, ab, upper)

	# --- KEYWORD_CONSTANT: a number the text quotes for a keyword the ENGINE fixes -------------
	_check_keyword_constant(def, slot, ab, upper)

	# --- STAT_MISMATCH: a +N SHD/DMG/SPD/HP claim vs the modifier fields -----------------------
	# "+1 SHD PER adjacent ally" / "+2 HP EACH turn" is a RATE an aura or upkeep step computes, not
	# the ability's own modifier, so the modifier field is correctly zero there. Only flat claims
	# are comparable.
	# The same goes for a number the text aims at SOMEONE ELSE or at a trigger: an aura's "+1 DMG to
	# all allies" is a fixed keyword payout (AuraCalculator hard-codes VALOR/INSPIRE at
	# 1 and COMPANION at 3), and "+1 SHD whenever a creature dies" is a per-trigger grant. Neither is
	# the ability's own modifier field, which is what the carrier itself gets in that stance.
	var is_rate_or_broadcast: bool = upper.find(" PER ") >= 0 or upper.find("EACH") >= 0 \
		or upper.find("EVERY") >= 0 or upper.find("/TURN") >= 0 or upper.find("ALLIES") >= 0 \
		or upper.find("ALLY") >= 0 or upper.find("FRIENDLY") >= 0 or upper.find("TO ICONS") >= 0 \
		or upper.find("WITH ") >= 0 or upper.find("WHILE ") >= 0 or upper.find("WHENEVER") >= 0 \
		or upper.find("ON PLAY") >= 0 or upper.find("ON KILL") >= 0
	if not is_rate_or_broadcast:
		_check_stat(def, slot, ab, upper, "SHD", ab.shield_modifier)
		_check_stat(def, slot, ab, upper, "DEF", ab.shield_modifier)
		_check_stat(def, slot, ab, upper, "SHIELD", ab.shield_modifier)
		_check_stat(def, slot, ab, upper, "DMG", ab.damage_modifier)
		_check_stat(def, slot, ab, upper, "SPD", ab.speed_modifier)
		_check_stat(def, slot, ab, upper, "HP", ab.health_modifier)

## The percentage a keyword's text claims, against the value the engine resolves for it.
## "Half X" is read as 50%, matching how the resist family is authored.
func _check_percent(def: CardDefinition, slot: String, ab: CardAbility, upper: String) -> void:
	var claimed: int = -1
	if upper.find("HALF") >= 0:
		claimed = 50
	var pct_re := RegEx.new()
	pct_re.compile("(\\d+)\\s*%")
	var m: RegExMatch = pct_re.search(upper)
	if m != null:
		claimed = int(m.get_string(1))
	if claimed < 0:
		return
	var actual: int = -1
	var label: String = ""
	match ab.keyword:
		&"RESIST", &"RESIST_ALL", &"RESIST_MELEE", &"RESIST_SPELL":
			actual = ab.get_resist_pct()
			label = "resist"
		&"DODGE":
			actual = ab.get_dodge_pct()
			label = "dodge"
		&"STUN":
			actual = ab.get_stun_pct()
			label = "stun"
		_:
			# Only the keywords above take a percentage parameter. A percentage in any other
			# ability's text belongs to a mechanic with a FIXED rate (DUELIST's 50%, LIFESTEAL)
			# and comparing it against elemental_chance just manufactured false hits.
			return
	if actual < 0 or label == "":
		return
	if claimed != actual:
		_flag(def, slot, "PCT_MISMATCH",
			"text claims %d%% but the %s parameter resolves to %d%%" % [claimed, label, actual])

## A "+N STAT" / "-N STAT" claim in the text against the modifier field it names.
func _check_stat(def: CardDefinition, slot: String, ab: CardAbility, upper: String, token: String, actual: int) -> void:
	var re := RegEx.new()
	re.compile("([+-]\\d+)\\s*%s\\b" % token)
	var m: RegExMatch = re.search(upper)
	if m == null:
		return
	var claimed: int = int(m.get_string(1))
	if claimed != actual:
		_flag(def, slot, "STAT_MISMATCH",
			"text claims %+d %s but the field is %+d" % [claimed, token, actual])

## The flat payout AuraCalculator hard-codes for each broadcast/self keyword, as {stat: amount}.
## These numbers live in code, not on the ability, so a card that prints a different one is simply
## wrong — this is what caught COMPANION being raised to +3 without the S26 cards being reprinted.
const KEYWORD_CONSTANTS: Dictionary = {
	&"COMPANION":   {"stat": "DMG", "amount": 3},
	&"VALOR":       {"stat": "DMG", "amount": 1},
	&"INSPIRE":     {"stat": "SHD", "amount": 1},
	# Mirrors AuraCalculator.FERAL_GUARDIAN_SHIELD — keep the two in step.
	&"FERAL_GUARDIAN": {"stat": "SHD", "amount": 2},
}

## A number the text puts against a keyword whose payout the ENGINE fixes, vs that fixed value.
func _check_keyword_constant(def: CardDefinition, slot: String, ab: CardAbility, upper: String) -> void:
	if not KEYWORD_CONSTANTS.has(ab.keyword):
		return
	var spec: Dictionary = KEYWORD_CONSTANTS[ab.keyword]
	var stat: String = str(spec["stat"])
	var tokens: String = "DMG|DAMAGE" if stat == "DMG" else "SHD|SHIELD"
	var re := RegEx.new()
	re.compile("([+-]?\\d+)\\s*(%s)" % tokens)
	var m: RegExMatch = re.search(upper)
	if m == null:
		return
	var claimed: int = int(m.get_string(1))
	var actual: int = int(spec["amount"])
	if claimed != actual:
		_flag(def, slot, "KEYWORD_CONSTANT",
			"text says %s grants +%d %s but AuraCalculator hard-codes +%d" % [
				ab.keyword, claimed, stat, actual])

## Intrinsic Living-type rules the engine applies to EVERY card of that type, which no card text
## anywhere states. Reported per card so the scale of the gap is visible.
func _audit_living_type(def: CardDefinition, core: GDScript) -> void:
	var all_text: String = _all_text(def).to_upper()
	if int(def.living_type) == int(core.LivingType.UNDEAD):
		if all_text.find("UNDEAD") < 0 and all_text.find("POISON") < 0 and all_text.find("HEAL") < 0:
			_flag(def, "CARD", "UNDOC_TYPE",
				"UNDEAD: is wholly immune to POISON damage and stacks, and is DAMAGED by healing — none of it printed anywhere on the card")
	elif int(def.living_type) == int(core.LivingType.MECH):
		if all_text.find("MECH") < 0 and all_text.find("REPAIR") < 0:
			_flag(def, "CARD", "UNDOC_TYPE",
				"MECH: healing does nothing to it (only REPAIR works) and it is immune to status effects — none of it printed anywhere on the card")

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _all_text(def: CardDefinition) -> String:
	var parts: Array[String] = [def.flavor_text]
	for ability: Variant in [def.attack_ability, def.defense_ability, def.passive_ability]:
		var ab: CardAbility = ability as CardAbility
		if ab != null:
			parts.append(ab.ability_name)
			parts.append(ab.description)
	return " ".join(parts)

## Every element NAMED in `upper`, as ints. Word-boundary matched so "HEAL" in "Healing Potion"
## still counts but "PHYSICALLY" would not be a false hit on a substring search.
func _elements_named_in(upper: String) -> Array[int]:
	var out: Array[int] = []
	for i: int in range(_elem_keys.size()):
		var key: String = str(_elem_keys[i])
		var re := RegEx.new()
		re.compile("\\b%s" % key)
		if re.search(upper) != null:
			out.append(i)
	return out

## Elements the text claims this ability DEALS — "<ELEM> DMG", "<ELEM> damage", or "deals <ELEM>".
## Narrower than _elements_named_in on purpose; see the ELEM_MISMATCH comment.
func _damage_elements_named_in(upper: String) -> Array[int]:
	var out: Array[int] = []
	for i: int in range(_elem_keys.size()):
		var key: String = str(_elem_keys[i])
		var re := RegEx.new()
		re.compile("\\b%s\\b\\s*(DMG|DAMAGE)|DEALS\\s+\\b%s\\b" % [key, key])
		if re.search(upper) != null:
			out.append(i)
	return out

## True when the text names element `e` as the thing the ability attacks WITH ("SANGUINE strike",
## "FIRE attack", "MELEE FIRE"), which is not a claim about what it resists.
func _element_is_struck_with(upper: String, e: int) -> bool:
	var key: String = _elem_name(e)
	var re := RegEx.new()
	re.compile("\\b%s\\s+(STRIKE|ATTACK|BOLT|BLOW|SWING|HIT)" % key)
	return re.search(upper) != null

func _elem_name(e: int) -> String:
	return str(_elem_keys[e]) if e >= 0 and e < _elem_keys.size() else str(e)

func _elem_list(elems: Array) -> String:
	var names: Array[String] = []
	for e: Variant in elems:
		names.append(_elem_name(int(e)))
	return "/".join(names)

func _flag(def: CardDefinition, slot: String, check: String, detail: String) -> void:
	_findings.append({
		"card": def.card_name, "id": str(def.id), "slot": slot, "check": check, "detail": detail,
	})

func _report(scanned: int) -> void:
	print("\n=== CARD TEXT vs MECHANICS AUDIT — %d cards scanned, %d findings ===" % [scanned, _findings.size()])
	var by_check: Dictionary = {}
	for f: Dictionary in _findings:
		var k: String = str(f["check"])
		if not by_check.has(k):
			by_check[k] = []
		by_check[k].append(f)
	var keys: Array = by_check.keys()
	keys.sort()
	for k: String in keys:
		var rows: Array = by_check[k]
		print("\n--- %s (%d) ---" % [k, rows.size()])
		for f: Dictionary in rows:
			print("  %-26s %-8s %s" % [str(f["card"]), str(f["slot"]), str(f["detail"])])
