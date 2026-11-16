## ActiveEffectCollector — aggregates every NON-GEAR modifier active on a creature into one
## flat, display-ready list for the card preview's Active Effects column.
##
## Why this exists: a creature's modifiers live in nine separate places on TCGCardInstance
## (aura caches, the buffs array, the dodge/resist scalar triples, kill-trigger bonuses, status
## flags). A player who sees creatures
## suddenly dodging after a Fog of War has to read the combat log to find out why.
##
## The goal is that the panel, not the card text, is the authority on what is true right now: what
## the creature IS (its Living type's intrinsic rules), what it is PRINTED with (its live stance
## ability, its passive, every damage reduction with the engine's REAL coverage), what is DERIVED
## (dodge chance), and what the board and recent turns have added (auras, buffs, bonuses, status).
##
## Deliberately EXCLUDED:
##   - Equipped gear — the preview's right-hand column already lists all five slots. Keywords that
##     gear GRANTS still appear here (a resist worn as an amulet is a live resist), attributed to
##     the gear card by EffectSource.describe_keyword_source.
##   - Nothing about element stacks except the pips themselves: the right-hand column's ELEMENTAL
##     PIPS row shows the coloured dots, and a PIPS row here says in words what each one is doing.
##   - Permanent buffs (AMPLIFY / Tutelage) and Overgrowth — these are baked straight into the
##     base stats with no record kept, so they are unrecoverable by design.
##
## Timed buffs count END boundaries. A stat buff with one boundary remaining expires
## this turn; ordinary multi-boundary durations are converted back to card-facing rounds.
class_name ActiveEffectCollector

## Categories, in the order they are emitted.
## TYPE / ABILITY / DEFENSE / STAT are the ALWAYS-ON half of the list — what the creature is and
## what it is printed with. STATUS / PIPS / AURA / BUFF / BONUS are the SITUATIONAL half — what the
## board and the last few turns have done to it. Emitted in that order so a row's position tells you
## which of the two it is before you read it.
##
## Within the situational half harmful, time-critical conditions precede standing
## bonuses. The inspection list retains all rows and scrolls when necessary.
const CAT_TYPE: String = "TYPE"
const CAT_ABILITY: String = "ABILITY"
const CAT_DEFENSE: String = "DEFENSE"
const CAT_STAT: String = "STAT"
const CAT_AURA: String = "AURA"
const CAT_BUFF: String = "BUFF"
const CAT_BONUS: String = "BONUS"
const CAT_PIP: String = "PIPS"
const CAT_STATUS: String = "STATUS"

## Element stack -> the condition it reads as on the receiving creature. The WORD is what a player
## looks for ("am I poisoned?"); the number and its unit are computed live per element in
## _collect_element_stacks, because the three ticking elements do not agree on either.
const PIP_STATUS: Dictionary = {
	Constants.ElementType.FIRE:     "Burned",
	Constants.ElementType.STORM:    "Shocked",
	Constants.ElementType.POISON:   "Poisoned",
	Constants.ElementType.FROST:    "Chilled",
	Constants.ElementType.SANGUINE: "Bled",
	Constants.ElementType.HEX:      "Hexed",
	Constants.ElementType.SHRED:    "Shredded",
}

## Sentinel for "this effect has no turn limit" (auras, permanent bonuses).
const NO_DURATION: int = -1

## Keywords _collect_mitigation writes a DEFENSE row for, stating the engine's real coverage. An
## ability carrying one of these has its printed text suppressed in its ABILITY row — the DEFENSE
## row supersedes it, and printing both put "Half magic DMG" directly above the line explaining
## that it is not, in fact, only magic.
const MITIGATION_KEYWORDS: Array[StringName] = [
	&"RESIST", &"RESIST_ALL", &"RESIST_MELEE", &"RESIST_RANGED", &"RESIST_BEAST",
	&"RESIST_UNDEAD", &"RESIST_SPELL", &"ANTIDOTE", &"FIRE_IMMUNE",
	&"DUELIST", &"RESIST_LAST_ELEMENT",
]

## Maps TCGCardInstance stat keys to (display abbreviation, StatDisplay palette key).
const STAT_LABELS: Dictionary = {
	"attack":  ["DMG", "dmg"],
	"defense": ["SHD", "shd"],
	"shield":  ["SHD", "shd"],
	"speed":   ["SPD", "spd"],
	"hp":      ["HP",  "hp"],
}

## Collects every active non-gear effect on `creature`.
## Returns Array[Dictionary] of {category, label, detail, turns, source, source_kind} where `detail`
## is BBCode, `turns` is card-facing turns remaining (NO_DURATION = unlimited), and `source` /
## `source_kind` name what granted the effect ("Bloodlust" / EffectSource.SELF) so the column can
## print "(Bloodlust : Self)". A source of "" means the granting card was not recorded and the row
## simply shows no attribution.
## `board_state` may be null (hand cards, deck builder) — aura entries are simply skipped, since
## auras are computed from the live board and cannot be derived without it.
static func collect(creature: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> Array[Dictionary]:
	var effects: Array[Dictionary] = []
	if creature == null:
		return effects

	_collect_living_type(creature, effects)
	_collect_abilities(creature, effects)
	_collect_mitigation(creature, effects)
	if creature.has_keyword(&"MOMENTUM_CANCEL"):
		var threshold: int = maxi(1, creature.get_keyword_count(&"MOMENTUM_CANCEL"))
		var active: bool = board_state != null and preload("res://icons_tcg/scripts/effects/area_geometry.gd").cancels_momentum(board_state, creature)
		effects.append(_entry(CAT_DEFENSE, "Momentum Cancel", "Active: stops Momentum if this creature survives" if active else "Requires %d adjacent friendlies; a lethal hit continues" % threshold, NO_DURATION, creature.definition.card_name, EffectSource.SELF))

	_collect_derived_stats(creature, effects)
	_collect_status(creature, effects)
	_collect_element_stacks(creature, effects)
	_collect_auras(creature, board_state, is_player, effects)
	_collect_buffs(creature, effects)
	if creature.is_immune_to_elemental_stacks():
		effects.append(_entry(CAT_DEFENSE, "Stack immunity", "Ignores new elemental stacks", NO_DURATION))
	if board_state != null:
		var element: int = int(creature.get_active_element())
		var chance: int = board_state.get_element_chance_bonus(is_player, element)
		if chance != 0:
			effects.append(_entry(CAT_BUFF, "Elemental surge", "+%d%% elemental chance for the rest of this turn" % chance, NO_DURATION))
	_collect_permanent_bonuses(creature, effects)
	return effects

# ---------------------------------------------------------------------------
# Always-on: what the creature IS and what it is PRINTED with
# ---------------------------------------------------------------------------

## Intrinsic Living-type rules. These are applied by the engine to EVERY creature of the type —
## resolve_incoming_damage's poison immunity and the shared HealEffMatrix — and are printed on no
## card anywhere, so a player watching an Undead minion burn on a heal had no way to find out why.
## Stated here instead. (UNDEAD's 50% physical resist was removed in 0.5.7: the type now carries the
## heal inversion and poison immunity, nothing more.)
##
## Reads the LIVE type (get_effective_living_type), so a creature raised as Undead by Grave Robbing
## reports the undead rules rather than the ones its card was printed with.
static func _collect_living_type(creature: TCGCardInstance, out: Array[Dictionary]) -> void:
	if creature.definition == null:
		return
	var parts: Array[String] = []
	match creature.get_effective_living_type():
		Constants.LivingType.UNDEAD:
			# ROTBORN overrides the blanket immunity — it accrues poison and heals from every tick.
			if creature.transmutes_poison():
				parts.append("ROTBORN turns POISON into healing")
			else:
				parts.append("immune to POISON damage and to poison stacks")
			# HEAL_IMMUNE is the one thing that switches the heal backlash off.
			if creature.has_keyword(&"HEAL_IMMUNE"):
				parts.append("cannot be healed, but HEAL_IMMUNE stops healing hurting it")
			else:
				parts.append("healing DAMAGES it")
		Constants.LivingType.MECH:
			parts.append("healing does nothing — only REPAIR restores it")
			parts.append("immune to status effects")
		_:
			return  # Living is the baseline: no intrinsic rule to disclose.
	out.append(_entry(CAT_TYPE,
		Constants.LivingType.keys()[creature.get_effective_living_type()].capitalize(),
		" · ".join(parts), NO_DURATION,
		Constants.LivingType.keys()[creature.get_effective_living_type()].capitalize(),
		EffectSource.SELF))

## The creature's own printed abilities: the one its CURRENT stance has live, plus the passive
## (which is live in both stances). The stance-gated half is the point — a player looking at a
## braced creature should see what bracing actually gave it, not have to remember which half of the
## card is switched on right now.
##
## The other combat slot is deliberately NOT listed: it is inert until the creature flips, and
## listing it would put two contradictory ability rows on a panel whose whole job is to say what is
## true at this moment.
static func _collect_abilities(creature: TCGCardInstance, out: Array[Dictionary]) -> void:
	var definition: CardDefinition = creature.definition
	if definition == null:
		return
	var stance_name: String = "ATTACK stance" if creature.stance == Constants.Stance.ATTACK else "DEFENSE stance"
	_append_ability(creature, creature.get_active_ability(), stance_name, out)
	_append_ability(creature, definition.passive_ability, "passive", out)

## One ability row: its stat modifiers, its keyword, and its printed text, with `context` naming
## why it is live ("ATTACK stance" / "passive"). Skipped when the ability carries nothing at all.
static func _append_ability(creature: TCGCardInstance, ability: CardAbility, context: String, out: Array[Dictionary]) -> void:
	if ability == null:
		return
	# A HEAL-element ability spends its damage_modifier on HEALING, not damage (the healing resolver reads the
	# same number), so labelling it "+3 DMG" told the player the opposite of what the swing does.
	var heals: bool = ability.element == Constants.ElementType.HEAL
	var stat_parts: Array[String] = []
	for pair: Array in [
		["attack", ability.damage_modifier], ["shield", ability.shield_modifier],
		["speed", ability.speed_modifier], ["hp", ability.health_modifier],
	]:
		var amount: int = int(pair[1])
		if amount == 0:
			continue
		var labels: Array = STAT_LABELS.get(str(pair[0]), ["", ""])
		if str(pair[0]) == "attack" and heals:
			labels = ["HEAL", "hp"]
		stat_parts.append(StatDisplay.bbcode(str(labels[1]), "%+d %s" % [amount, str(labels[0])]))

	var parts: Array[String] = stat_parts.duplicate()
	# Same path the card face uses (AbilityText.describe): an ability with no authored description
	# states its own keyword parameter, and " xN" stack shorthand becomes pips. Routing both through
	# one helper is what stops this column and the card disagreeing about the same ability — the
	# failure this file's own header warns about.
	var text: String = AbilityText.describe(ability)
	# Keyword matching downstream works on the words, so the pip markup is stripped for comparison
	# only — _restates() and the element-token check would otherwise never match a piped line.
	var upper_text: String = _plain(text).to_upper()
	# The element is only worth a token when this ability actually DELIVERS it — a swing or a pip
	# roll. On a pure keyword passive it is an authoring default (PHYSICAL, or the flavour element
	# of a resist) that says nothing about what the creature does, and it is dropped when the
	# printed text already names it.
	var elem_name: String = Constants.ElementType.keys()[ability.element]
	# The ELEMENT PROC STANDARD number, not the authored one — the panel must show what the engine
	# will actually roll. A Common Minion authoring no chance still procs at 50%, and an Icon says so
	# as a cumulative percentage, including guaranteed pips.
	var proc_pct: int = creature.definition.proc_chance_for(ability) if creature.definition != null else ability.elemental_chance
	if (ability.damage_modifier > 0 or proc_pct > 0) \
			and ability.element != Constants.ElementType.PHYSICAL \
			and ability.element != Constants.ElementType.NONE and not heals \
			and not upper_text.contains(elem_name):
		parts.append(elem_name.capitalize())
	if proc_pct > 0:
		# Named, not "1 pip": "pip" is the coloured dot the board draws, and reads identically for a
		# burn and a shred. Constants.element_pip_label supplies the element's own noun and its
		# plural, so this line follows the ability's element with nothing to keep in sync.
		parts.append("%d%% elemental chance: %s" % [
			proc_pct, AbilityText.proc_pips(ability.element, proc_pct, ability.stack_count)])
	if ability.elemental_stack_immunity:
		parts.append("Immune to elemental stacks")
	if ability.elemental_chance_bonus != 0:
		parts.append("+%d%% elemental chance" % ability.elemental_chance_bonus)
	# Printed text last, unless a DEFENSE row is about to say it better (MITIGATION_KEYWORDS) or it
	# only restates a stat token this row already shows ("Bone Shield: +2 SHD").
	if text != "" and ability.keyword not in MITIGATION_KEYWORDS and not _restates(text, stat_parts):
		parts.append(text)
	if parts.is_empty():
		return
	var name: String = ability.ability_name if ability.ability_name != "" else EffectSource.keyword_label(ability.keyword)
	if name == "":
		name = context.capitalize()
	# One effect per LINE. These used to be middot-joined into a single run, so an Armored Wolf's
	# "Jagged Armor" read as "(defense) +1 SHD · Poison · 50% to apply 1 poison · Melee attackers
	# poisoned x1" — four unrelated facts the eye has to parse apart, with the printed rules text
	# buried at the end of the run. The stat tokens stay together on the opening line (they are a
	# badge row, and the Active Effects column renders them at double size); everything after that
	# gets its own line.
	var head: String = "[color=#9AA4BE](%s)[/color]" % context
	if not stat_parts.is_empty():
		head += " " + " ".join(stat_parts)
	var body: Array[String] = parts.slice(stat_parts.size())
	var detail: String = head if body.is_empty() else head + "\n" + "\n".join(body)
	out.append(_entry(CAT_ABILITY, name, detail, NO_DURATION, name, EffectSource.SELF))

## `text` with its BBCode tags removed, for comparisons that read the WORDS.
##
## Descriptions now arrive from AbilityText.describe(), which may carry pip markup, and every
## downstream check here (keyword matching, the element-token drop, _restates) reasons about the
## prose. Matching against raw markup would silently stop finding words it used to find.
static func _plain(text: String) -> String:
	if text == "":
		return text
	var re := RegEx.new()
	if re.compile("\\[/?[^\\]]+\\]") != OK:
		return text
	return re.sub(text, "", true)


## True when `text` says nothing the stat tokens have not already said — "+2 SHD" beside a +2 shield
## modifier. Compared with whitespace stripped so spacing differences do not defeat it.
static func _restates(text: String, stat_parts: Array[String]) -> bool:
	if stat_parts.is_empty():
		return false
	# Both sides stripped of markup: the description may now carry pip tags and the stat tokens are
	# always BBCode-wrapped, so comparing raw strings would never match.
	var needle: String = _plain(text).to_upper().replace(" ", "")
	var haystack: String = _plain(" ".join(stat_parts)).to_upper().replace(" ", "")
	return needle != "" and haystack.contains(needle)

## Every damage-reduction currently live on the creature, stated with the coverage the ENGINE
## actually applies rather than the coverage its card text implies.
##
## Since 0.6.1 the resist family is read through the STANCE-AWARE finders, matching the contract in
## docs/games/icons-tcg/turns-and-combat.md: a resist printed on the defense ability is live only while braced.
## This function must use the same finders the pipeline does, or the panel would promise a reduction
## the engine has already switched off.
##
## Each row states the real rule, so the panel is the authority even when the card text is not.
static func _collect_mitigation(creature: TCGCardInstance, out: Array[Dictionary]) -> void:
	# One row per LIVE resist, not just the first: a creature can carry two (the Novice Mages ward
	# MAGIC on their defense ability and their own element on their passive) and the pipeline applies
	# whichever one covers the incoming hit, so showing only the first would hide half the card.
	for resist: CardAbility in creature.find_all_active_abilities_with_keyword(&"RESIST"):
		var names: Array[String] = []
		for element: Constants.ElementType in DamagePipeline.resist_elements(resist):
			names.append(Constants.ElementType.keys()[element])
		var coverage: String = "%d%% less %s damage (ticks too)" % [resist.get_resist_pct(), "/".join(names)]
		_append_mitigation(creature, &"RESIST", coverage, out, resist)

	var resist_all: CardAbility = creature.find_active_ability_with_keyword(&"RESIST_ALL")
	if resist_all != null:
		_append_mitigation(creature, &"RESIST_ALL",
			"%d%% less damage of any element from any source" % resist_all.get_resist_pct(), out, resist_all)

	var resist_melee: CardAbility = creature.find_active_ability_with_keyword(&"RESIST_MELEE")
	if resist_melee != null:
		_append_mitigation(creature, &"RESIST_MELEE",
			"%d%% less damage from melee attacks of any element" % resist_melee.get_resist_pct(), out, resist_melee)

	var resist_ranged: CardAbility = creature.find_active_ability_with_keyword(&"RESIST_RANGED")
	if resist_ranged != null:
		_append_mitigation(creature, &"RESIST_RANGED",
			"%d%% less damage from ranged attacks of any element" % resist_ranged.get_resist_pct(), out, resist_ranged)

	var resist_beast: CardAbility = creature.find_active_ability_with_keyword(&"RESIST_BEAST")
	if resist_beast != null:
		_append_mitigation(creature, &"RESIST_BEAST",
			"%d%% less damage from Beast creature attacks" % resist_beast.get_resist_pct(), out, resist_beast)

	var resist_undead: CardAbility = creature.find_active_ability_with_keyword(&"RESIST_UNDEAD")
	if resist_undead != null:
		_append_mitigation(creature, &"RESIST_UNDEAD",
			"%d%% less damage from Undead creature attacks" % resist_undead.get_resist_pct(), out, resist_undead)

	var resist_spell: CardAbility = creature.find_active_ability_with_keyword(&"RESIST_SPELL")
	if resist_spell != null:
		_append_mitigation(creature, &"RESIST_SPELL",
			"%d%% less damage from spell attacks of any element — and ONLY spells" % resist_spell.get_resist_pct(), out, resist_spell)

	if creature.has_keyword(&"ANTIDOTE"):
		var resisted: Array[String] = []
		var blocked: Array[String] = []
		for element: Constants.ElementType in creature.get_antidote_elements():
			if element != Constants.ElementType.POISON:
				resisted.append(Constants.ElementType.keys()[element])
			blocked.append(Constants.element_pip_noun(element))
		var parts: Array[String] = ["immune to POISON damage"]
		if not resisted.is_empty():
			parts.append("%d%% less %s damage" % [
				creature.get_keyword_pct(&"ANTIDOTE"), "/".join(resisted)])
		parts.append("blocks %s entirely" % "/".join(blocked))
		_append_mitigation(creature, &"ANTIDOTE", " · ".join(parts), out)

	# DUELIST only pays out while the PARRY half is also live and the blow is melee.
	if creature.has_keyword(&"DUELIST") and creature.has_keyword(&"PARRY"):
		_append_mitigation(creature, &"DUELIST", "%d%% less damage from a melee blow it parries" % [
			creature.get_keyword_pct(&"DUELIST")], out)

	if creature.has_keyword(&"RESIST_LAST_ELEMENT"):
		var last: String = "the last element that struck it"
		if creature.colorshift_last_hit_element >= 0:
			last = Constants.ElementType.keys()[creature.colorshift_last_hit_element]
		_append_mitigation(creature, &"RESIST_LAST_ELEMENT", "%d%% less repeated damage — currently %s" % [
			creature.get_keyword_pct(&"RESIST_LAST_ELEMENT"), last], out)

	if creature.has_keyword(&"FIRE_IMMUNE"):
		_append_mitigation(creature, &"FIRE_IMMUNE", "takes no FIRE damage at all", out)

## One mitigation row, attributed through EffectSource.describe_keyword_source so a resist worn as
## gear names the gear rather than the keyword.
static func _append_mitigation(creature: TCGCardInstance, keyword: StringName, detail: String,
		out: Array[Dictionary], carrier_hint: CardAbility = null) -> void:
	var src: Dictionary = EffectSource.describe_keyword_source(creature, keyword)
	var name: String = str(src["name"])
	# describe_keyword_source falls back to the KEYWORD ("Resist") for a creature's own ability,
	# which is deliberate where the ability names are uninformative — but a resist ability is always
	# named for the thing it is ("Elemental Attunement", "Mage Robes"), and that name is what the
	# player sees on the card face. Prefer it when the creature prints one.
	#
	# `carrier_hint` is the exact ability the caller already resolved. Passing it matters where a
	# creature carries two of the same keyword: re-deriving would name whichever slot the search
	# order happened to reach first, so both Novice Mage rows would claim the same ability's name.
	if str(src["kind"]) == EffectSource.SELF:
		var carrier: CardAbility = carrier_hint
		if carrier == null:
			carrier = creature.find_active_ability_with_keyword(keyword)
		if carrier != null and carrier.ability_name != "":
			name = carrier.ability_name
	out.append(_entry(CAT_DEFENSE, name, detail, NO_DURATION, name, str(src["kind"])))

## Derived stats that are LIVE but appear on no face of the card — today the accumulated dodge
## chance, which is summed across the printed DODGE, every gear source and every active buff by
## get_dodge_chance() and was previously visible only as attacks mysteriously missing.
##
## The dodge BUFF keeps its own timed row in _collect_buffs; this is the total the engine actually
## rolls against, which is the number the player needs.
static func _collect_derived_stats(creature: TCGCardInstance, out: Array[Dictionary]) -> void:
	var dodge: float = creature.get_dodge_chance()
	if dodge > 0.0:
		var src: Dictionary = EffectSource.describe_keyword_source(creature, &"DODGE")
		var capped: String = ""
		if roundi(dodge * 100.0) >= Constants.MAX_DODGE_CHANCE_PCT:
			capped = " (capped)"
		out.append(_entry(CAT_STAT, "Dodge", "%d%% chance to avoid an incoming attack%s" % [
			roundi(dodge * 100.0), capped], NO_DURATION, str(src["name"]), str(src["kind"])))

	# Attacks left this turn. combat_turns_remaining only means anything once the creature has
	# committed (has_acted_this_combat); before that the card's SPD cell already reads as the count.
	if creature.has_acted_this_combat() and creature.combat_turns_remaining > 0:
		out.append(_entry(CAT_STAT, "Attacks left",
			StatDisplay.bbcode("spd", "%d this turn" % creature.combat_turns_remaining),
			NO_DURATION, "", ""))

	# Match rules decide spawn protection independently for Icons and Minions. Protection is only
	# against the enemy; the controller can still gear, heal, and buff the creature.
	if creature.is_spawn_protected():
		out.append(_entry(CAT_STAT, "Spawning",
			"cannot act, and cannot be attacked or targeted directly by the enemy. Your own gear, potions and specials still reach it.",
			NO_DURATION, "", ""))
	elif creature.is_spawning():
		out.append(_entry(CAT_STAT, "Spawning",
			"cannot act until your next turn. It can still be attacked and takes normal damage.",
			NO_DURATION, "", ""))
	elif creature.is_untargetable():
		out.append(_entry(CAT_STAT, "Untargetable",
			"cannot be attacked, healed, or targeted by gear or a special — %s" % _untargetable_reason(creature),
			NO_DURATION, "", ""))

## Which of the several untargetable sources is actually in force, so the row explains itself rather
## than leaving the player to guess whether it is the keyword or the burrow. Summoning sickness is
## NOT among them any more — it has its own row above, because it is one-sided.
## Ordered to match TCGCardInstance._has_hard_untargetable()'s own precedence.
static func _untargetable_reason(creature: TCGCardInstance) -> String:
	if creature.creature_state == Constants.CreatureState.PORTAL:
		return "still in its portal"
	if creature.has_keyword(&"UNTARGETABLE"):
		return "UNTARGETABLE (and cannot attack — flip stance to drop it)"
	if creature.has_keyword(&"UNTARGETABLE_UNTIL_LAST"):
		return "UNTARGETABLE_UNTIL_LAST, while any other friendly creature stands"
	return "an active keyword"

# ---------------------------------------------------------------------------
# Sources
# ---------------------------------------------------------------------------

## Aura bonuses and aura-granted keywords, read from AuraCalculator's structured entries so each
## row can name the ally broadcasting it (or the creature's own keyword, for self-referential auras
## like FORMATION). Auras are stateless — they last exactly as long as their source holds the
## board, so they always report NO_DURATION.
static func _collect_auras(creature: TCGCardInstance, board_state: TCGBoardState, is_player: bool, out: Array[Dictionary]) -> void:
	if board_state == null:
		return

	var entries: Array[Dictionary] = AuraCalculator.get_aura_entries(creature, board_state, is_player)
	var described: PackedStringArray = []
	for entry: Dictionary in entries:
		var detail: String = str(entry["detail"])
		# The trailing clause is dropped for ally auras — it only repeats the name the attribution
		# line already prints ("from Rachel"). Self-referential auras keep it, since there it
		# carries the COUNT the bonus was derived from ("from 2 adjacent allies").
		if str(entry["source_kind"]) == EffectSource.SELF and str(entry["context"]) != "":
			detail += " " + str(entry["context"])
		described.append(str(entry["label"]) + " " + detail)
		out.append(_entry(CAT_AURA, str(entry["label"]), detail, NO_DURATION,
			str(entry["source"]), str(entry["source_kind"])))

	# Keywords granted by a friendly BROADCAST / BROADCAST broadcast. The entries above already name
	# a granted keyword when the Professor's ability carries one, so only list keywords here that no
	# entry mentioned.
	var described_text: String = "\n".join(described)
	for granted: Dictionary in AuraCalculator.get_aura_keyword_entries(creature, board_state, is_player):
		if described_text.contains(str(granted["keyword"])):
			continue
		out.append(_entry(CAT_AURA, str(granted["keyword"]), "granted by a friendly aura", NO_DURATION,
			str(granted["source"]), EffectSource.ALLY))

## Temporary buffs: the stat-modifier array plus the dodge and damage-resist scalars.
## Stat buffs count END boundaries; a single remaining boundary means this turn.
## Longer durations and dodge/resist use the usual card-facing round conversion.
static func _collect_buffs(creature: TCGCardInstance, out: Array[Dictionary]) -> void:
	for buff: Dictionary in creature.buffs:
		var stat: String = str(buff.get("stat", ""))
		var amount: int = int(buff.get("amount", 0))
		if amount == 0:
			continue
		var pair: Array = STAT_LABELS.get(stat, [stat.to_upper(), ""])
		var text: String = "%+d %s" % [amount, str(pair[0])]
		var detail: String = StatDisplay.bbcode(str(pair[1]), text) if str(pair[1]) != "" else text
		var ticks: int = int(buff.get("turns_remaining", 0))
		if ticks == 1:
			detail += " until end of turn"
		out.append(_entry(
			CAT_BUFF,
			_label_or(str(buff.get("source", "")), "Temporary buff"),
			detail,
			NO_DURATION if ticks == 1 else _to_card_turns(ticks),
			str(buff.get("source", "")),
			str(buff.get("source_kind", ""))
		))

	for aura: Dictionary in creature.board_aura_effects:
		for raw: Variant in aura.get("effects", []):
			var effect: Dictionary = raw as Dictionary
			var stat: String = str(effect.get("stat", ""))
			var amount: int = int(effect.get("amount", 0))
			if amount == 0:
				continue
			var detail: String
			if stat == "lifesteal_multiplier":
				detail = "LIFESTEAL ×%d" % amount
			elif stat == "dodge":
				detail = "+%d%% DODGE" % amount
			elif stat == "resist":
				detail = "%d%% resist to all damage" % amount
			else:
				var pair: Array = STAT_LABELS.get(stat, [stat.to_upper(), ""])
				var text: String = "%+d %s" % [amount, str(pair[0])]
				detail = StatDisplay.bbcode(str(pair[1]), text) if str(pair[1]) != "" else text
			out.append(_entry(
				CAT_BUFF, str(aura.get("source", "Board Aura")), detail,
				_to_card_turns(int(aura.get("ticks_remaining", 0))),
				str(aura.get("source", "")), EffectSource.SPECIAL))

	if creature.dodge_buff_active and creature.dodge_buff_chance > 0.0:
		out.append(_entry(
			CAT_BUFF,
			_label_or(creature.dodge_buff_source, "Dodge buff"),
			"+%d%% DODGE" % roundi(creature.dodge_buff_chance * 100.0),
			_to_card_turns(creature.dodge_buff_turns),
			creature.dodge_buff_source,
			creature.dodge_buff_source_kind
		))

	if creature.damage_resist_buff_active and creature.damage_resist_buff_pct > 0.0:
		out.append(_entry(
			CAT_BUFF,
			_label_or(creature.damage_resist_buff_source, "Damage resist"),
			"%d%% resist to all damage" % roundi(creature.damage_resist_buff_pct * 100.0),
			_to_card_turns(creature.damage_resist_buff_turns),
			creature.damage_resist_buff_source,
			creature.damage_resist_buff_source_kind
		))

	if creature.feast_heal_turns > 0 and creature.feast_heal_amount > 0:
		out.append(_entry(
			CAT_BUFF,
			_label_or(creature.feast_heal_source, "Feast of Champions"),
			"%d HEAL at owner upkeep" % creature.feast_heal_amount,
			creature.feast_heal_turns,
			creature.feast_heal_source,
			creature.feast_heal_source_kind
		))

	for dot: Dictionary in creature.damage_over_time_effects:
		var element: Constants.ElementType = int(dot.get("element", Constants.ElementType.PHYSICAL))
		var amount: int = int(dot.get("amount", 0))
		var source: String = str(dot.get("source", ""))
		out.append(_entry(
			CAT_STATUS,
			_label_or(source, "Damage over time"),
			"%d %s DMG at owner upkeep" % [amount, Constants.ElementType.keys()[element]],
			int(dot.get("turns_remaining", 0)), source, str(dot.get("source_kind", ""))
		))

## Kill-trigger accumulators (BLOODLUST / OVERSHIELD_ON_DEATH). These never expire and survive both
## aura recalculation and Mass Dispel, so they report NO_DURATION. The source names the ability
## that granted them (recorded by TCGCardInstance.add_kill_bonus), so a wolf that grew on kills
## reads "(Bloodlust : Self)".
static func _collect_permanent_bonuses(creature: TCGCardInstance, out: Array[Dictionary]) -> void:
	if creature.bonus_attack > 0:
		out.append(_entry(CAT_BONUS, "Kill bonus", StatDisplay.bbcode("dmg", "+%d DMG" % creature.bonus_attack),
			NO_DURATION, creature.bonus_attack_source, creature.bonus_attack_source_kind))
	if creature.bonus_shield > 0:
		out.append(_entry(CAT_BONUS, "Kill bonus", StatDisplay.bbcode("shd", "+%d SHD" % creature.bonus_shield),
			NO_DURATION, creature.bonus_shield_source, creature.bonus_shield_source_kind))
	# OVERSHIELD_ON_DEATH bone armour. Reported separately from the kill bonus above because it behaves
	# differently and the player needs to see which one they are looking at: this number is a
	# buffer that damage eats and only another corpse restores, not a permanent stat.
	if creature.overshield > 0:
		out.append(_entry(CAT_BONUS, "Bone armour",
			StatDisplay.bbcode("shd", "+%d SHD" % creature.overshield) + " (eroded by damage, not restored)",
			NO_DURATION, creature.overshield_source, creature.overshield_source_kind))
	# Overheal — the HP twin of the bone armour above. Same reason for showing it separately: the
	# player needs to know this part of the HP bar cannot be healed back once it is gone.
	if creature.overheal > 0:
		out.append(_entry(CAT_BONUS, "Overheal",
			StatDisplay.bbcode("hp", "+%d HP" % creature.overheal) + " (eroded by damage, not restored)",
			NO_DURATION, creature.overheal_source, creature.overheal_source_kind))

## What each stack of each element is actually doing to this creature, in words.
##
## The pip ROW on the gear side shows the coloured dots and the count; it cannot say that two fire
## pips are tick damage while Sanguine pips block HP cells, or that a
## ROTBORN creature is being HEALED by the poison on it. Every number here is recomputed with the
## same expression the tick uses (EffectElements.resolve_element_ticks / resolve_poison_tick and the
## get_effective_* getters), so the row cannot drift from what the END phase will actually do.
##
## Stacks decay by exactly one per round (decay_element_stacks), so the stack count IS the number of
## rounds the condition has left — which is what the duration bullet is given.
static func _collect_element_stacks(creature: TCGCardInstance, out: Array[Dictionary]) -> void:
	for element: Constants.ElementType in Constants.STACKING_ELEMENTS:
		var stacks: int = creature.element_stacks.get(element, 0)
		if stacks <= 0:
			continue
		var detail: String = _pip_detail(creature, element, stacks)
		if detail == "":
			continue
		out.append(_entry(CAT_PIP, str(PIP_STATUS.get(element, Constants.ElementType.keys()[element])),
			detail, stacks,
			str(PIP_STATUS.get(element, Constants.ElementType.keys()[element])), EffectSource.ELEMENT))

## The live effect of `stacks` of `element` on this creature. Mirrors the tick math exactly,
## including the modifiers that change it: a FIRE RESIST reduces burn (floored, so a small stack
## really does nothing), ROTBORN turns the poison tick into healing.
static func _pip_detail(creature: TCGCardInstance, element: Constants.ElementType, stacks: int) -> String:
	match element:
		Constants.ElementType.FIRE:
			var burn: int = ceili(stacks * Constants.BURN_TICK_DAMAGE)
			var fire_resist: float = creature.element_resist_fraction(Constants.ElementType.FIRE)
			if fire_resist > 0.0:
				burn = int(burn * (1.0 - fire_resist))
				if burn <= 0:
					return "its FIRE resist smothers a stack this small — no burn damage"
				return "%s (reduced by its FIRE resist)" % StatDisplay.bbcode("dmg", "-%d DMG/turn" % burn)
			return StatDisplay.bbcode("dmg", "-%d DMG/turn" % burn)
		Constants.ElementType.STORM:
			return "Consumes 1 pip per owner upkeep: %s to an adjacent ally, or self if isolated; -%d SHD recharge" % [StatDisplay.bbcode("dmg", "1 STORM shock"), stacks]
		Constants.ElementType.POISON:
			var poison: int = ceili(stacks * Constants.POISON_TICK_DAMAGE)
			if creature.transmutes_poison():
				return "%s — ROTBORN transmutes the tick into healing" % StatDisplay.bbcode(
					"hp", "+%d HP/turn" % poison)
			return "%s, ignores shields" % StatDisplay.bbcode("hp", "-%d HP/turn" % poison)
		Constants.ElementType.SANGUINE:
			return "%d HP cells cannot heal; cells unlock as pips decay" % creature.get_sanguine_blocked_hp()
		Constants.ElementType.FROST:
			var frost: String = StatDisplay.bbcode("spd", "-%d SPD" % stacks)
			if creature.is_frozen:
				return "%s — frozen for this turn" % frost
			if stacks >= Constants.FROST_GUARANTEED_FREEZE_PIPS:
				return "%s — freezes for 1 turn at upkeep" % frost
			return "%s — %d%% chance to freeze for 1 turn at upkeep" % [
				frost, roundi(Constants.FROST_ONE_PIP_FREEZE_CHANCE * 100.0)]
		Constants.ElementType.HEX:
			return StatDisplay.bbcode("dmg", "-%d DMG" % stacks)
		Constants.ElementType.SHRED:
			return StatDisplay.bbcode("shd", "-%d SHD" % stacks)
	return ""

## Negative status. lost_turn_count is already counted in rounds (decremented once per end
## phase for the owning side), so it is NOT halved.
static func _collect_status(creature: TCGCardInstance, out: Array[Dictionary]) -> void:
	if creature.is_stunned:
		var turns: int = creature.lost_turn_count if creature.lost_turn_count > 0 else NO_DURATION
		out.append(_entry(CAT_STATUS, "Stunned", "cannot attack", turns,
			creature.stun_source, creature.stun_source_kind))
	# TAUNT_ON_HIT — the lock is invisible on the board (the creature simply finds it has one legal
	# target), so it is stated here on the creature that is under it.
	if creature.mesmerized_by != null and creature.mesmerized_by.is_alive():
		out.append(_entry(CAT_STATUS, "Mesmerized",
			"can only attack %s while it lives" % creature.mesmerized_by.definition.card_name,
			NO_DURATION, creature.mesmerized_by.definition.card_name, EffectSource.ENEMY))
	if creature.is_frozen:
		out.append(_entry(CAT_STATUS, "Frozen", "speed reduced to 0", NO_DURATION,
			creature.frozen_source, creature.frozen_source_kind))

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

static func _entry(category: String, label: String, detail: String, turns: int,
		source: String = "", source_kind: String = "") -> Dictionary:
	return {
		"category": category,
		"label": label,
		"detail": detail,
		"turns": turns,
		"source": source,
		"source_kind": source_kind,
	}

## Converts a stored (doubled) game-turn counter back into card-facing turns, rounding up so a
## buff with 1 game-turn left still reads as "1 turn" rather than vanishing to 0.
static func _to_card_turns(game_turns: int) -> int:
	if game_turns <= 0:
		return 0
	return ceili(game_turns / 2.0)

static func _label_or(candidate: String, fallback: String) -> String:
	return candidate if candidate != "" else fallback
