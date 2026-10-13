## AbilityText — the one place an ability's rules line is turned into display text.
##
## Two jobs, both shared so the card face and the Active Effects column cannot drift apart:
##
##   1. PIPS. An element stack is drawn as filled dots, one per stack, in that element's colour —
##      never as "x2" or "[50% x2]". `pips()` is the single code path; every caller goes through it.
##   2. DYNAMIC DESCRIPTION. An ability that carries a parameterised keyword can state itself, so
##      "Silk Climb" reads "20% chance to DODGE" without anyone authoring that sentence. An authored
##      description always wins — see `describe()`.
##
## WHY A PHRASE MAP LIVES HERE. The registry's `rule` is a rules sentence for the master list, not
## card-face copy ("20% chance to DODGE" is what a card says). So the phrasing is written here, keyed
## by the same StringName ids the registry uses (an id typo produces no sentence rather than a wrong
## one), and the number's UNIT comes from the registry's `param` — nothing here re-derives a
## percentage or a count by hand.
class_name AbilityText

## The pip glyph. U+25CF is in the packaged symbol-font subsets (tools/build_symbol_fonts.py), which
## the card slot already relies on for its own pips — so this renders on the web build instead of a
## hex box, and it sits on the text baseline at whatever size the surrounding label is using.
const PIP_GLYPH: String = "●"

## Matches the " xN" stack shorthand in authored text ("Melee attackers poisoned x1", "Burns x2").
## Twenty shipped descriptions still use it; rewriting them as pips at render time keeps the card
## data untouched while the card face shows the same dots the board does.
const STACK_SHORTHAND: String = "\\s+[xX](\\d+)\\b"

## Keyword -> {"text": phrase with %s for the number}. The UNIT of the number (a 0-100 percentage
## or a whole count) is not stated here: it is the registry's `param` for the keyword
## (Constants.keyword_param), so this table can never disagree with the engine about what the
## number means. A keyword absent from this table produces no sentence at all, which is the correct
## outcome for the ones with no natural one-liner (TAUNT, DIRECT...) — better silence than a stub.
const PHRASES: Dictionary = {
	&"DODGE":        {"text": "%s%% chance to DODGE"},
	&"STUN":         {"text": "%s%% chance to STUN"},
	&"PARRY":        {"text": "%s%% chance to counter melee attackers"},
	&"RESIST":        {"text": "+%s%% %s RESIST"},
	&"RESIST_MELEE":  {"text": "+%s%% MELEE RESIST"},
	&"RESIST_RANGED": {"text": "+%s%% RANGED RESIST"},
	&"RESIST_BEAST":  {"text": "+%s%% BEAST RESIST"},
	&"RESIST_UNDEAD": {"text": "+%s%% UNDEAD RESIST"},
	&"RESIST_SPELL":  {"text": "+%s%% SPELL RESIST"},
	&"RESIST_ALL":    {"text": "+%s%% ALL RESIST"},
	&"LIFESTEAL": {"text": "+%s HP on hit"},
	&"OVERSHIELD_ON_KILL": {"text": "+%s OverSHD per kill"},
	&"REGENERATE":   {"text": "Heals %s HP at the start of every turn"},
	&"OVERHEAL_PER_TURN":            {"text": "+%s HP at the start of every turn"},
	&"OVERHEAL_PER_UNSPENT_TURN":    {"text": "+%s HP per unspent turn"},
	&"SP_COST_REDUCTION_GEAR":       {"text": "-%s SP cost for GEAR"},
	&"RECRUIT_IMPERIAL":             {"text": "-%s SP cost for Imperial Legion Minions"},
	&"RECRUIT_SKELETON":             {"text": "-%s SP cost for Skeleton Minions"},
	&"STUN_MELEE":   {"text": "A melee attacker that connects is stunned for %s"},
	&"CLEANSE":      {"text": "Strips %s element token%s"},
	# The pip is substituted in the match arm below, not by with_pips: blade keywords add their named
	# status pip whatever element the carrying ability itself deals.
	&"POISON_BLADES": {"text": "%s%% chance: successful attacks +%s"},
	&"SANGUINE_BLADES": {"text": "%s%% chance: successful attacks +%s"},
}


## `count` pips in `element`'s colour, as BBCode. The ONE renderer for a stack count.
##
## Returns "" for a non-positive count so a caller can concatenate unconditionally.
##
## The colour is lifted through ColorUtil.readable_on_dark first, and it MUST be. Four elements are
## authored too dark to read as text on the card's dark cell — POISON is literally Color(0,0,0),
## and SANGUINE, HEX and SHRED are close behind. ElementPip gets away with the raw value because it
## DRAWS the dot and rings it with a contrasting border; a glyph in a RichTextLabel has no border to
## ring it with, so an unlifted poison pip would be an invisible black dot on a black panel.
static func pips(element: Constants.ElementType, count: int) -> String:
	if count <= 0:
		return ""
	var raw: Color = Constants.ELEMENT_COLORS.get(element, Color.WHITE)
	var color: Color = ColorUtil.readable_on_dark(raw)
	return "[color=#%s]%s[/color]" % [color.to_html(false), PIP_GLYPH.repeat(count)]


## Cumulative chance: full circles for guaranteed applications, a left-filled half for 50%.
static func proc_pips(element: Constants.ElementType, chance: int, stacks: int = 1) -> String:
	var color: Color = ColorUtil.readable_on_dark(Constants.ELEMENT_COLORS.get(element, Color.WHITE))
	var glyphs: String = PIP_GLYPH.repeat(maxi(0, chance / 100) * maxi(1, stacks))
	if chance % 100 > 0:
		glyphs += "◐".repeat(maxi(1, stacks))
	return "[color=#%s]%s[/color]" % [color.to_html(false), glyphs]


## The description to print for `ability`: the authored one when there is one, otherwise the sentence
## the keyword can state about itself.
##
## OVERRIDE IS EXPRESSED AS "ANY AUTHORED TEXT WINS". No schema change, no sentinel — a blank
## description means "say it for me". That is safe because a blank description is not currently
## meaningful anywhere: of 969 shipped abilities only 7 leave it blank while carrying a keyword
## (3 STUN, 2 REGENERATE, 1 DODGE, 1 MAX_HEAL), and every one of those is a parameterised keyword
## that today renders nothing at all. Silk Climb — the designer's example — is one of them.
## The other 85 blank descriptions carry no keyword and still get nothing, exactly as before.
static func describe(ability: CardAbility) -> String:
	if ability == null:
		return ""
	var authored: String = ability.description.strip_edges()
	var text: String = authored if authored != "" else auto_description(ability)
	if ability.elemental_stack_immunity and "immune" not in text.to_lower():
		text += "; immune to elemental stacks"
	return with_pips(text, ability.element)


## The sentence `ability`'s keyword can state about itself, or "" when it has none.
static func auto_description(ability: CardAbility) -> String:
	if ability != null and ability.keyword == &"PIP_MELEE":
		var damage: int = ability.get_keyword_count(0)
		var element_name: String = Constants.ElementType.keys()[ability.element]
		var stacks: String = pips(ability.element, maxi(1, ability.stack_count))
		return "Melee attackers take %d %s DMG and %s" % [damage, element_name, stacks] if damage > 0 else "Melee attackers gain %s" % stacks
	if ability == null or not PHRASES.has(ability.keyword):
		return ""
	var spec: Dictionary = PHRASES[ability.keyword]
	var value: int = _parameter(ability, String(Constants.keyword_param(ability.keyword)))
	if value <= 0:
		return ""
	var template: String = String(spec["text"])
	match ability.keyword:
		# RESIST is element-scoped since the ward split, so its sentence has to name the element it
		# actually covers — "Takes 50% less MAGIC damage", not a bare "less damage".
		&"RESIST":
			var covered: Array[Constants.ElementType] = ability.elemental_resistances
			if covered.is_empty():
				covered = []
				covered.append(ability.element)
			var names: Array[String] = []
			for element: Constants.ElementType in covered:
				names.append(Constants.ElementType.keys()[element])
			return template % [value, "/".join(names)]
		&"CLEANSE":
			return template % [value, "" if value == 1 else "s"]
		# The status name is replaced by the pip itself — always the keyword's fixed status colour,
		# never the carrying weapon/ability's own (usually PHYSICAL) element.
		&"POISON_BLADES", &"SANGUINE_BLADES":
			var pip_element: Constants.ElementType = Constants.ElementType.POISON \
				if ability.keyword == &"POISON_BLADES" else Constants.ElementType.SANGUINE
			return template % [value, pips(pip_element, 1)]
		&"STUN_MELEE":
			return template % ("a turn" if value == 1 else "%d turns" % value)
	return template % value


## Rewrites the " xN" stack shorthand in `text` into N pips of `element`.
##
## Applied to authored and generated text alike, so the twenty shipped descriptions that still say
## "poisoned x1" show a dot without their .tres being touched.
static func with_pips(text: String, element: Constants.ElementType) -> String:
	if text == "":
		return text
	var re := RegEx.new()
	if re.compile(STACK_SHORTHAND) != OK:
		return text
	var out: String = text
	var m: RegExMatch = re.search(out)
	while m != null:
		var count: int = int(m.get_string(1))
		out = out.substr(0, m.get_start()) + " " + pips(element, count) + out.substr(m.get_end())
		m = re.search(out, m.get_start() + 1)
	return out


## The keyword's numeric argument, read through the accessor that owns its unit.
static func _parameter(ability: CardAbility, unit: String) -> int:
	if unit == "count":
		if ability.keyword == &"CLEANSE":
			return ability.get_cleanse_count()
		return ability.get_keyword_count(Constants.keyword_default(ability.keyword))
	match ability.keyword:
		&"DODGE":
			return ability.get_dodge_pct()
		&"STUN":
			return ability.get_stun_pct()
		&"RESIST", &"RESIST_MELEE", &"RESIST_RANGED", &"RESIST_BEAST", \
			&"RESIST_UNDEAD", &"RESIST_SPELL", &"RESIST_ALL":
			return ability.get_resist_pct()
	# PARRY and percentage keywords with no legacy float field of their own use the registry's
	# editor/runtime default. This keeps generated text on the same value as gameplay.
	return ability.get_keyword_pct(Constants.keyword_default(ability.keyword))
