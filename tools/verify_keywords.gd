## verify_keywords.gd — headless gate for the keyword registry and the card data that uses it.
##
##     godot --headless --script tools/verify_keywords.gd
##
## Prints one line per failure and exits non-zero on any, so it drops into CI beside
## verify_tcg_rules.gd. It guards the invariants the 2026-09 keyword audit (docs/KEYWORD_AUDIT.md)
## found rotting, each of which had rotted silently because nothing checked it:
##
##   1. CANONICAL  — every keyword authored in shared/data/cards (the three combat slots, gear and
##                   special abilities, and the top-level `keywords` array) is a registered id and
##                   not an alias from KEYWORD_ALIASES. Aliases are for mods and stale files; the
##                   shipped data is canonical.
##   2. STATUS     — a CODE_ONLY id has no shipped carrier (three had, for a full minor version).
##   3. INDEX      — a keyword granted only through the top-level array (an always-on grant no slot
##                   claims) is NAMED somewhere on the card, or the player cannot know it is there.
##   4. NAMES      — an ability_name is not the id of a DIFFERENT registered keyword ("Loot" on a
##                   RECYCLE ability). Flavour may differ from the id; it may not be another id.
##                   Reported as a WARNING: a flavour name is a readability defect, not an engine
##                   invariant, so it never blocks a build on its own.
##   5. LISTS      — every hand-maintained keyword list in the engine (deck-metric buckets, the
##                   Active Effects mitigation list, the AI standing-effect list, the editor's
##                   parametric list) names only registered canonical ids.
##
## Autoloads are fetched from the tree and engine classes load()ed at run time — the two --script
## gotchas documented in tools/tcg_sim/README.md.
extends SceneTree

const TCG_CONSTS_PATH := "res://autoloads/constants/tcg_constants.gd"
const LISTS: Array = [
	["res://icons_tcg/scripts/stats/tcg_deck_metrics.gd", "DEFENSIVE_KEYWORDS"],
	["res://icons_tcg/scripts/stats/tcg_deck_metrics.gd", "OFFENSIVE_KEYWORDS"],
	["res://icons_tcg/scripts/stats/tcg_deck_metrics.gd", "HP_SCALER_KEYWORDS"],
	["res://icons_tcg/scripts/stats/tcg_deck_metrics.gd", "SUSTAIN_KEYWORDS"],
	["res://icons_tcg/scripts/stats/tcg_deck_metrics.gd", "AURA_KEYWORDS"],
	["res://icons_tcg/scripts/effects/active_effect_collector.gd", "MITIGATION_KEYWORDS"],
	["res://icons_tcg/scripts/ai/ai_threat_model.gd", "ATTACK_STANCE_STANDING_KEYWORDS"],
	["res://icons_tcg/scripts/card_editor_controller.gd", "PARAMETRIC_KEYWORDS"],
]

var _frames: int = 0
var _fails: Array[String] = []
var _warns: Array[String] = []

func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false
	_run()
	return true

func _fail(msg: String) -> void:
	_fails.append(msg)
	print("  FAIL  " + msg)

func _warn(msg: String) -> void:
	_warns.append(msg)
	print("  warn  " + msg)

func _run() -> void:
	var db: Node = root.get_node_or_null("CardDatabase")
	if db == null:
		printerr("verify_keywords: CardDatabase autoload not found")
		quit(1)
		return
	var tcg: GDScript = load(TCG_CONSTS_PATH)
	var registry: Array = tcg.KEYWORD_REGISTRY
	var aliases: Dictionary = tcg.KEYWORD_ALIASES
	var ids: Array[StringName] = []
	var code_only: Array[StringName] = []
	for entry: Dictionary in registry:
		ids.append(entry["id"])
		if entry.get("status", &"AUTHORABLE") == &"CODE_ONLY":
			code_only.append(entry["id"])

	var cards: Array = db.get_all_cards()
	var carriers: Dictionary = {}  # id -> count of shipped cards printing it anywhere
	var shipped: int = 0
	for def: CardDefinition in cards:
		# Mods are registered into the same database; only shipped seasons are held to this gate.
		if def.season == Constants.Season.MOD:
			continue
		shipped += 1
		var printed: Array[StringName] = []
		var slot_kws: Array[StringName] = []
		for slot: Array in [["attack", def.attack_ability], ["defense", def.defense_ability],
				["passive", def.passive_ability], ["gear", def.gear_ability], ["special", def.special_ability]]:
			var ab: CardAbility = slot[1] as CardAbility
			if ab == null:
				continue
			if ab.keyword != &"":
				slot_kws.append(ab.keyword)
				printed.append(ab.keyword)
				_check_canonical(def, str(slot[0]), ab.keyword, ids, aliases)
			_check_name(def, str(slot[0]), ab, ids)
		for kw: StringName in def.keywords:
			printed.append(kw)
			_check_canonical(def, "keywords", kw, ids, aliases)
			if kw not in slot_kws:
				_check_index_printed(def, kw)
		for kw: StringName in printed:
			carriers[kw] = int(carriers.get(kw, 0)) + 1

	for kw: StringName in code_only:
		if int(carriers.get(kw, 0)) > 0:
			_fail("%s is CODE_ONLY but %d shipped card(s) author it" % [kw, int(carriers.get(kw, 0))])

	for spec: Array in LISTS:
		var script: GDScript = load(str(spec[0]))
		if script == null:
			_fail("cannot load %s" % spec[0])
			continue
		var list: Variant = script.get(str(spec[1]))
		if list == null:
			_fail("%s has no %s" % [spec[0], spec[1]])
			continue
		for kw: StringName in list:
			if kw in aliases:
				_fail("%s.%s names the retired alias %s (canonical: %s)" % [str(spec[0]).get_file(), spec[1], kw, aliases[kw]])
			elif kw not in ids:
				_fail("%s.%s names an unregistered keyword %s" % [str(spec[0]).get_file(), spec[1], kw])

	print("")
	print("verify_keywords: %d shipped cards, %d registered ids, %d aliases — %d failure(s), %d warning(s)" % [
		shipped, ids.size(), aliases.size(), _fails.size(), _warns.size()])
	print("RESULT: %s" % ("PASS" if _fails.is_empty() else "FAIL"))
	quit(1 if not _fails.is_empty() else 0)

func _check_canonical(def: CardDefinition, where: String, kw: StringName, ids: Array[StringName], aliases: Dictionary) -> void:
	if kw in aliases:
		_fail("%s [%s] authors the retired alias %s — write %s" % [def.id, where, kw, aliases[kw]])
	elif kw not in ids:
		_fail("%s [%s] authors an unregistered keyword %s" % [def.id, where, kw])

## A keyword only the top-level array grants must be named on the card, as the id or its space form.
func _check_index_printed(def: CardDefinition, kw: StringName) -> void:
	var text: String = def.flavor_text
	for ability: Variant in [def.attack_ability, def.defense_ability, def.passive_ability, def.gear_ability]:
		var ab: CardAbility = ability as CardAbility
		if ab != null:
			text += " " + ab.ability_name + " " + ab.description
	text = text.to_upper()
	var token: String = str(kw)
	if text.find(token) < 0 and text.find(token.replace("_", " ")) < 0:
		_fail("%s grants %s only through its keywords array and nothing on the card names it" % [def.id, kw])

## An ability may be named anything except another registered keyword's id.
func _check_name(def: CardDefinition, where: String, ab: CardAbility, ids: Array[StringName]) -> void:
	if ab.ability_name == "":
		return
	var normalised: String = ""
	for ch: String in ab.ability_name.to_upper():
		normalised += ch if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") else "_"
	while normalised.find("__") >= 0:
		normalised = normalised.replace("__", "_")
	normalised = normalised.trim_prefix("_").trim_suffix("_")
	var own: String = str(ab.keyword)
	if normalised != own and StringName(normalised) in ids:
		_warn("%s [%s] ability \"%s\" is named after the keyword %s but carries %s" % [
			def.id, where, ab.ability_name, normalised, own if own != "" else "(none)"])
