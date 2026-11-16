## AuraCalculator — static utility for computing aura bonuses and descriptions.
## Auras are stateless: they recalculate from board state every refresh.
## No tracking of who applied what — just check current board state.
##
## EVERY broadcaster check here reads TCGCardInstance.has_printed_stance_keyword(), which is both
## stance-aware and aura-blind, and that pairing is deliberate:
##
##   • stance-aware — a broadcast printed on an ATTACK ability switches off the moment its carrier
##     braces into DEFENSE. Reading broadcasters stance-blind is what left VALOR applied
##     permanently. Which slot a keyword sits on therefore decides when its aura is live: Empress
##     Rachel's VALOR (attack ability) only pays out while she is attacking, and a passive-slot aura — Royal General Daniel's and
##     Royal Captain Tony's INSPIRE — is on in both stances by design.
##   • aura-blind — a keyword this creature was GRANTED by someone else's aura must never broadcast
##     onward, or two BROADCAST Professors would feed each other without bound.
class_name AuraCalculator

const AuthoredActions = preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd")

## Turns a BROADCAST Professor must have held the board before its broadcast aura doubles.
## Total SP supplied by `is_player`'s live legacy/mod SP_GAIN carriers. Shipped Recruit
## cards no longer use this path; their scoped discounts are captured by TCGMatchManager.
##
## PORTAL creatures count: an Icon still face-down in its portal is on the board and its keywords
## are already live (that is how UNTARGETABLE_UNTIL_LAST and the stat auras behave), so SP_GAIN does not make
## the player wait a turn for a body they have already committed the points to.
##
static func count_recruit_carriers(board_state: TCGBoardState, is_player: bool) -> int:
	var carriers: int = 0
	for ally: TCGCardInstance in board_state.get_all_creatures(is_player):
		if ally.has_printed_stance_keyword(&"SP_GAIN"):
			carriers += ally.get_keyword_count(&"SP_GAIN")
	return carriers

## Returns total aura stat bonuses for a creature from all friendly sources on the board.
## Returned dict: {damage: int, shield: int, speed: int}
static func get_aura_bonuses(creature: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> Dictionary:
	return get_aura_bonuses_batched(creature, board_state, is_player, compute_broadcasts(board_state, is_player))


## Precomputes the side-wide broadcast aura state ONCE for a whole refresh pass.
##
## The broadcast half of every aura (VALOR, INSPIRE, BROADCAST stats, BROADCAST/BROADCAST
## keyword grants) is identical for every receiver on the side except that a receiver never counts
## its OWN broadcast — so computing it per receiver made a full-board refresh O(creatures²) keyword
## scans. This computes the totals (and each broadcaster's own share, for that exclusion) once;
## get_aura_bonuses_batched() then applies them per receiver in O(1). The dict lives only for the
## duration of one refresh pass — nothing is cached across board mutations, so there is no
## invalidation to get wrong.
##
## A corpse broadcasts nothing (the is_alive guard). Dead creatures are cleared by
## TCGMatchManager._cleanup_dead_creatures(), but that runs at phase boundaries, so a creature
## killed mid-combat is still sitting in its board slot when the death handler marks auras dirty
## and refresh_all_auras() recomputes. Without the guard VALOR and INSPIRE kept
## broadcasting from the corpse for the rest of the resolution — and because refresh_all_auras()
## commits a grown effective shield to current_shield, a dead INSPIRE carrier handed out real
## armour that outlived it.
static func compute_broadcasts(board_state: TCGBoardState, is_player: bool) -> Dictionary:
	var allies: Array[TCGCardInstance] = board_state.get_all_creatures(is_player)
	# Research amplification (Crescent Academy): friendly Scholars scale Professor BROADCAST auras.
	# Same for every Professor on this side, so compute it once.
	var research_mult: float = _research_multiplier(allies)
	var own: Dictionary = {}
	var valor_total: int = 0
	var inspire_total: int = 0
	var tenure_damage: int = 0
	var tenure_shield: int = 0
	var tenure_speed: int = 0
	var kw_entries: Array[Dictionary] = []
	for ally: TCGCardInstance in allies:
		if not ally.is_alive():
			continue

		# VALOR — all friendly creatures get the carrying ability's damage value.
		# (Empress Rachel's old COMMAND was the same mechanic
		# under a second id; it was folded into VALOR in the 2026-09 audit and loads as VALOR.)
		var valor: int = _keyword_count(ally, &"VALOR") \
			if ally.has_printed_stance_keyword(&"VALOR") else 0

		# INSPIRE — all friendly creatures get the carrying ability's shield value. (INSPIRATION, the spelling one shipped card
		# still used, is a retired alias mapped to INSPIRE at load.)
		var inspire: int = _keyword_count(ally, &"INSPIRE") \
			if ally.has_printed_stance_keyword(&"INSPIRE") and not AuthoredActions.uses_timed_inspire(ally) else 0

		# NOTE: FERAL_GUARDIAN is deliberately NOT precomputed here. Every aura in this dict is
		# side-wide — the same total for every receiver bar its own share — but Feral Guardian is
		# ADJACENCY-scoped, i.e. a genuinely pairwise relation between one carrier and one receiver.
		# There is no single total to subtract a share from, so it is resolved per receiver in
		# get_aura_bonuses_batched() alongside the other board-walking auras (COMPANION,
		# ATTACK_PER_MAGE, ATTACK_PER_CASTER). Those walks are already O(allies) per receiver; this adds no
		# new order of cost, and there is at most one Feral Guardian pair per neighbour slot.

		# BROADCAST (Crescent Academy) — a tenured Professor broadcasts its ACTIVE-STANCE ability's stat
		# modifiers to EVERY friendly creature (stance-aware: attack modifiers in ATTACK stance,
		# shield in DEFENSE). The stat portion doubles once the Professor has held the board
		# its authored BROADCAST threshold, then scales by research_mult (friendly Scholars).
		# The keyword half is granted via the kw_entries list below. Rounding stays PER BROADCASTER,
		# exactly as the per-receiver walk rounded each ally's contribution.
		var td: int = 0
		var ts: int = 0
		var tsp: int = 0
		var is_tenure: bool = ally.has_printed_stance_keyword(&"BROADCAST")
		if is_tenure:
			var tab: CardAbility = ally.get_active_ability()
			if tab != null:
				var tenure_turns: int = _keyword_count(ally, &"BROADCAST")
				var scale: float = (2.0 if ally.turns_on_board >= tenure_turns else 1.0) * research_mult
				td = roundi(tab.damage_modifier * scale)
				ts = roundi(tab.shield_modifier * scale)
				tsp = roundi(tab.speed_modifier * scale)

		valor_total += valor
		inspire_total += inspire
		tenure_damage += td
		tenure_shield += ts
		tenure_speed += tsp
		if valor != 0 or inspire != 0 or td != 0 or ts != 0 or tsp != 0:
			own[ally] = {"valor": valor, "inspire": inspire, "td": td, "ts": ts, "tsp": tsp}

		# Keyword grants (mirrors get_aura_keyword_entries' broadcaster filter, in board order so the
		# receiver-side dedup keeps the same first-occurrence order).
		if is_tenure:
			var kab: CardAbility = ally.get_active_ability()
			if kab != null:
				var kw: StringName = kab.keyword
				if kw != &"" and kw != &"BROADCAST":
					kw_entries.append({"keyword": kw, "source": ally.definition.card_name, "ally": ally, "ability": kab})

	return {
		"allies": allies,
		"research_mult": research_mult,
		"own": own,
		"valor_total": valor_total,
		"inspire_total": inspire_total,
		"tenure_damage": tenure_damage,
		"tenure_shield": tenure_shield,
		"tenure_speed": tenure_speed,
		"kw_entries": kw_entries,
	}


## The batched form of get_aura_bonuses(): applies the precomputed side-wide broadcast totals
## (minus this receiver's own contribution — a creature never buffs itself through a broadcast),
## then runs the self-referential auras, which only walk the board when the receiver actually
## carries the keyword. Must return exactly what the per-receiver walk returned.
static func get_aura_bonuses_batched(
	creature: TCGCardInstance,
	board_state: TCGBoardState,
	is_player: bool,
	pre: Dictionary
) -> Dictionary:
	var bonuses: Dictionary = {"damage": 0, "shield": 0, "speed": 0}
	var allies: Array[TCGCardInstance] = pre["allies"]
	var own: Dictionary = pre["own"].get(creature, {})

	bonuses["damage"] += int(pre["valor_total"]) - int(own.get("valor", 0))
	bonuses["shield"] += int(pre["inspire_total"]) - int(own.get("inspire", 0))

	# FERAL_GUARDIAN — every friendly creature STANDING NEXT TO a carrier gets that ability's SHD value.
	# No subclass or card-class test: the guardian shields whoever is beside her. Self-exclusion is
	# structural rather than bookkeeping — a creature is never adjacent to itself — so unlike the
	# broadcast auras there is no `own` share to subtract. Two carriers side by side guard each other.
	for ally: TCGCardInstance in allies:
		if ally == creature or not ally.is_alive():
			continue
		if ally.has_printed_stance_keyword(&"FERAL_GUARDIAN") and _are_adjacent(creature, ally, board_state, is_player):
			bonuses["shield"] += _keyword_count(ally, &"FERAL_GUARDIAN")

	bonuses["damage"] += int(pre["tenure_damage"]) - int(own.get("td", 0))
	bonuses["shield"] += int(pre["tenure_shield"]) - int(own.get("ts", 0))
	bonuses["speed"] += int(pre["tenure_speed"]) - int(own.get("tsp", 0))

	# COMPANION — the creature with COMPANION gets the authored damage value when its partner is present.
	# Check if THIS creature has COMPANION, then look for its partner among allies.
	#
	# Raised from +2 in round 10: the bonus needs BOTH named bodies alive simultaneously, and in a
	# 20-25 turn format that pairing lands rarely enough that +2 was not worth building toward.
	if creature.has_printed_stance_keyword(&"COMPANION"):
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if _is_companion_target(creature, ally):
				bonuses["damage"] += _keyword_count(creature, &"COMPANION")
				break  # only one partner needed

	# FORMATION — self-referential: authored shield per adjacent ally, max two allies.
	if creature.has_printed_stance_keyword(&"FORMATION"):
		var adjacent_count: int = _count_adjacent(creature, board_state, is_player)
		bonuses["shield"] += adjacent_count * _keyword_count(creature, &"FORMATION")

	# ATTACK_PER_MAGE — self-buff: authored damage per OTHER friendly MAGE ICON.
	# The circle is a circle of MAGES, not of allies: counting every ICON made it the strongest
	# damage aura in the game on any board rather than a reward for building the Mages Guild deck
	# it belongs to. Mage Minions no longer contribute: this keeps the named mages as the pieces worth
	# protecting and prevents the deck's wide Novice boards from turning the passive into free damage.
	if creature.has_printed_stance_keyword(&"ATTACK_PER_MAGE"):
		var damage_per_mage: int = _keyword_count(creature, &"ATTACK_PER_MAGE")
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if ally.is_alive():
				bonuses["damage"] += _magic_circle_value(ally, damage_per_mage)

	# ATTACK_PER_CASTER / Energy Siphon — the carrier gets its authored damage for EVERY living creature on either
	# side whose CURRENT stance ability is SPELL-typed, including Mara herself. This is intentionally
	# live: changing a creature from a SPELL stance to a melee/ranged stance removes its contribution
	# immediately. Element alone and equipped weapons do not qualify; the rule asks what ability the
	# creature currently has active.
	if creature.has_printed_stance_keyword(&"ATTACK_PER_CASTER"):
		var damage_per_caster: int = _keyword_count(creature, &"ATTACK_PER_CASTER")
		for other: TCGCardInstance in _field(board_state, is_player):
			if other.is_alive() and _has_active_spell_ability(other):
				bonuses["damage"] += damage_per_caster

	if creature.definition.id == &"mg_arch_mage_mara" and creature.has_printed_stance_keyword(&"ATTACK_PER_CASTER"):
		# The S25 siphon has a bounded contribution independent of the opponent’s board width.
		var caster_count: int = 0
		for other: TCGCardInstance in _field(board_state, is_player):
			if other.is_alive() and _has_active_spell_ability(other): caster_count += 1
		bonuses["damage"] -= maxi(0, caster_count - 4) * _keyword_count(creature, &"ATTACK_PER_CASTER")
	return bonuses

## Keywords granted to `creature` by friendly BROADCAST carriers — the Professors and Headmistress
## Mara. Each broadcasts its ACTIVE-STANCE ability keyword to every friendly creature (Mara: a FIRE
## RESIST in ATTACK, HEAL_IMMUNE in DEFENSE).
## De-duplicated; cached on the receiver and reported by has_keyword() but never by
## has_printed_stance_keyword() — which is the read every broadcaster check in this file uses — so a
## granted keyword drives combat without feeding another aura. The marker keywords are never
## re-broadcast. HEAL_IMMUNE only matters on Undead (checked at the heal-vs-undead site), so it is
## granted broadly and simply lies inert on non-Undead.
static func get_aura_keywords(creature: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> Array[StringName]:
	var granted: Array[StringName] = []
	for entry: Dictionary in get_aura_keyword_entries(creature, board_state, is_player):
		granted.append(entry["keyword"] as StringName)
	return granted


## The batched form of get_aura_keywords(): reads the broadcaster list collected by
## compute_broadcasts() instead of re-walking the board per receiver. Skips the receiver's own
## broadcast and de-duplicates in the same board order as get_aura_keyword_entries().
static func get_aura_keywords_batched(creature: TCGCardInstance, pre: Dictionary) -> Array[StringName]:
	var granted: Array[StringName] = []
	for entry: Dictionary in pre["kw_entries"]:
		if entry["ally"] == creature:
			continue
		var kw: StringName = entry["keyword"]
		if kw not in granted:
			granted.append(kw)
	return granted

## The granting ABILITIES behind get_aura_keywords(), one per keyword (first broadcaster in board
## order wins, matching the id de-duplication). This is what lets a parameterised keyword travel:
## a broadcast RESIST arrives with the element and percentage the Professor authored.
static func get_aura_abilities(creature: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> Array[CardAbility]:
	var granted: Array[CardAbility] = []
	for entry: Dictionary in get_aura_keyword_entries(creature, board_state, is_player):
		granted.append(entry["ability"] as CardAbility)
	return granted

## The batched form of get_aura_abilities().
static func get_aura_abilities_batched(creature: TCGCardInstance, pre: Dictionary) -> Array[CardAbility]:
	var granted: Array[CardAbility] = []
	var seen: Array[StringName] = []
	for entry: Dictionary in pre["kw_entries"]:
		if entry["ally"] == creature:
			continue
		var kw: StringName = entry["keyword"]
		if kw not in seen:
			seen.append(kw)
			granted.append(entry["ability"] as CardAbility)
	return granted

## The same granted keywords as get_aura_keywords(), each paired with the name of the ally
## broadcasting it: Array[Dictionary] of {keyword: StringName, source: String}. Used by
## ActiveEffectCollector so the preview can attribute a granted keyword to the Professor
## responsible. get_aura_keywords() is this list with the names dropped, so the two can never
## disagree about which keywords are granted.
static func get_aura_keyword_entries(creature: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var seen: Array[StringName] = []
	for ally: TCGCardInstance in board_state.get_all_creatures(is_player):
		if ally == creature or not ally.is_alive():
			continue
		if not ally.has_printed_stance_keyword(&"BROADCAST"):
			continue
		var tab: CardAbility = ally.get_active_ability()
		if tab == null:
			continue
		var kw: StringName = tab.keyword
		if kw != &"" and kw != &"BROADCAST" and kw not in seen:
			seen.append(kw)
			entries.append({"keyword": kw, "source": ally.definition.card_name, "ability": tab})
	return entries

## Multiplier applied to Professor BROADCAST aura stats from friendly amplifiers (Crescent Academy):
## - each living AMPLIFY Scholar adds its authored percentage; a Scholar STUDYING (DEFENSE stance +
##   AMPLIFY_X2 defense ability) multiplies its own share by that keyword's authored count;
## - Headmistress Mara's AMPLIFY_PER_TURN adds its authored percentage PER TURN on the board.
## Returns 1.0 with no amplifiers. Uses intrinsic keyword checks (never aura-granted ones).
static func _research_multiplier(allies: Array[TCGCardInstance]) -> float:
	var frac: float = 0.0
	for a: TCGCardInstance in allies:
		if not a.is_alive():
			continue
		if a.has_printed_stance_keyword(&"AMPLIFY"):
			var studying: bool = a.stance == Constants.Stance.DEFENSE and a.has_printed_stance_keyword(&"AMPLIFY_X2")
			var study_mult: int = a.get_keyword_count(&"AMPLIFY_X2") if studying else 1
			frac += float(a.get_keyword_pct(&"AMPLIFY")) / 100.0 * study_mult
		if a.has_printed_stance_keyword(&"AMPLIFY_PER_TURN"):
			frac += float(a.get_keyword_pct(&"AMPLIFY_PER_TURN")) / 100.0 * a.turns_on_board
	return 1.0 + frac

## Returns human-readable descriptions of active aura effects on a creature.
## Used by the card preview hover panel's inline aura line ("VALOR: +1 DMG from Rachel").
## Thin wrapper over get_aura_entries() so the strings and the structured entries can never drift.
static func get_aura_descriptions(creature: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> Array[String]:
	var descriptions: Array[String] = []
	for entry: Dictionary in get_aura_entries(creature, board_state, is_player):
		var body: String = str(entry["detail"])
		var context: String = str(entry["context"])
		if context != "":
			body += " " + context
		descriptions.append("%s: %s" % [entry["label"], body])
	return descriptions

## Every aura currently affecting `creature`, as structured entries the UI can attribute:
##   {label: String, detail: String, context: String, source: String, source_kind: String}
## `label` is the keyword ("VALOR"), `detail` the bare stat effect ("+1 DMG"), `context` the trailing
## clause the legacy description string carries ("from Rachel", "from 2 adjacent allies"), and
## `source`/`source_kind` name WHO is granting it — a broadcasting ally (EffectSource.ALLY) or the
## creature's own keyword (EffectSource.SELF). The stat totals themselves still come from
## get_aura_bonuses(); this list is display-only and must mirror that function's conditions.
static func get_aura_entries(creature: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var allies: Array[TCGCardInstance] = board_state.get_all_creatures(is_player)
	var research_mult: float = _research_multiplier(allies)

	for ally: TCGCardInstance in allies:
		if ally == creature or not ally.is_alive():
			continue  # mirrors the corpse guard in get_aura_bonuses()
		var ally_name: String = ally.definition.card_name
		if ally.has_printed_stance_keyword(&"VALOR"):
			entries.append(_ally_entry("VALOR", "+%d DMG" % _keyword_count(ally, &"VALOR"), ally_name))
		if ally.has_printed_stance_keyword(&"INSPIRE") and not AuthoredActions.uses_timed_inspire(ally):
			entries.append(_ally_entry("INSPIRE", "+%d SHD" % _keyword_count(ally, &"INSPIRE"), ally_name))
		if ally.has_printed_stance_keyword(&"FERAL_GUARDIAN") and _are_adjacent(creature, ally, board_state, is_player):
			entries.append(_ally_entry("FERAL GUARDIAN", "+%d SHD" % _keyword_count(ally, &"FERAL_GUARDIAN"), ally_name))
		if ally.has_printed_stance_keyword(&"BROADCAST"):
			var tab: CardAbility = ally.get_active_ability()
			if tab != null:
				var doubled: bool = ally.turns_on_board >= _keyword_count(ally, &"BROADCAST")
				var scale: float = (2.0 if doubled else 1.0) * research_mult
				var parts: Array[String] = []
				if tab.damage_modifier != 0: parts.append("+%d DMG" % roundi(tab.damage_modifier * scale))
				if tab.shield_modifier != 0: parts.append("+%d SHD" % roundi(tab.shield_modifier * scale))
				if tab.speed_modifier != 0: parts.append("+%d SPD" % roundi(tab.speed_modifier * scale))
				if tab.keyword != &"" and tab.keyword != &"BROADCAST": parts.append(str(tab.keyword))
				if not parts.is_empty():
					var tags: String = ""
					if doubled: tags += " (tenured x2)"
					if research_mult > 1.0: tags += " (research x%.2f)" % research_mult
					entries.append(_entry("BROADCAST", ", ".join(parts), "from %s%s" % [ally_name, tags], ally_name, EffectSource.ALLY))
	# (COMPANION is checked on creature itself below, not on allies)

	if creature.has_printed_stance_keyword(&"COMPANION"):
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if _is_companion_target(creature, ally):
				# Sourced to the PARTNER rather than to the keyword: the bonus exists because that
				# specific ally is on the board, so naming it is what tells the player why.
				entries.append(_entry("COMPANION", "+%d DMG" % _keyword_count(creature, &"COMPANION"),
					"(partner %s is present)" % ally.definition.card_name,
					ally.definition.card_name, EffectSource.ALLY))
				break

	if creature.has_printed_stance_keyword(&"FORMATION"):
		var adj: int = _count_adjacent(creature, board_state, is_player)
		if adj > 0:
			entries.append(_self_entry("FORMATION", "+%d SHD" % (adj * _keyword_count(creature, &"FORMATION")), "from %d adjacent allies" % adj, &"FORMATION"))

	if creature.has_printed_stance_keyword(&"ATTACK_PER_MAGE"):
		var circle_damage: int = 0
		var mage_count: int = 0
		var damage_per_mage: int = _keyword_count(creature, &"ATTACK_PER_MAGE")
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if not ally.is_alive():
				continue
			var value: int = _magic_circle_value(ally, damage_per_mage)
			if value > 0:
				circle_damage += value
				mage_count += 1
		if circle_damage > 0:
			entries.append(_self_entry("ATTACK_PER_MAGE", "+%d DMG" % circle_damage,
				"from %d friendly mages" % mage_count, &"ATTACK_PER_MAGE"))

	if creature.has_printed_stance_keyword(&"ATTACK_PER_CASTER"):
		var spell_count: int = 0
		for other: TCGCardInstance in _field(board_state, is_player):
			if other.is_alive() and _has_active_spell_ability(other):
				spell_count += 1
		var counted_spells: int = mini(spell_count, 4) if creature.definition.id == &"mg_arch_mage_mara" else spell_count
		if spell_count > 0:
			entries.append(_self_entry("ATTACK_PER_CASTER", "+%d DMG" % (counted_spells * _keyword_count(creature, &"ATTACK_PER_CASTER")),
				"from %d active SPELL abilities on the field" % spell_count, &"ATTACK_PER_CASTER"))

	return entries

# ---------------------------------------------------------------------------
# Entry builders
# ---------------------------------------------------------------------------

static func _entry(label: String, detail: String, context: String, source: String, source_kind: String) -> Dictionary:
	return {"label": label, "detail": detail, "context": context, "source": source, "source_kind": source_kind}

## An aura broadcast BY an ally — the legacy description reads "... from <Ally>", so the context is
## derived from the same name the attribution uses.
static func _ally_entry(label: String, detail: String, ally_name: String) -> Dictionary:
	return _entry(label, detail, "from %s" % ally_name, ally_name, EffectSource.ALLY)

## A self-referential aura (the creature's own keyword counting the board). Attributed to the
## keyword itself, prettified: &"ATTACK_PER_MAGE" -> "Magic Circle".
static func _self_entry(label: String, detail: String, context: String, keyword: StringName) -> Dictionary:
	return _entry(label, detail, context, EffectSource.keyword_label(keyword), EffectSource.SELF)

# ---------------------------------------------------------------------------
# Placement helpers
# ---------------------------------------------------------------------------

## True when two friendly creatures stand in NEIGHBOURING SLOTS OF THE SAME ROW — the receiver test
## for FERAL_GUARDIAN. Same relation _count_adjacent() counts for FORMATION, expressed pairwise:
## a front-row body and a back-row body are never adjacent, however their slots line up.
static func _are_adjacent(a: TCGCardInstance, b: TCGCardInstance, board_state: TCGBoardState, _is_player: bool) -> bool:
	var pa: Dictionary = board_state.find_card_position(a)
	var pb: Dictionary = board_state.find_card_position(b)
	if pa.is_empty() or pb.is_empty():
		return false
	if pa["row"] != pb["row"]:
		return false
	return absi(int(pa["slot"]) - int(pb["slot"])) == 1

## True if a creature carries an adjacency-based aura and therefore benefits from being placed next
## to allies. The AI uses this to decide between clustering (return true) and spacing out (return
## false) on spawn — the default is spaced, to dilute splash damage.
##
## Both directions of the relation belong here:
##   FORMATION       — the carrier gains shield per adjacent ally (it wants neighbours FOR itself).
##   FERAL_GUARDIAN  — the carrier GRANTS shield to each adjacent ally (it wants neighbours TO GUARD).
##
## FERAL_GUARDIAN was missing at first and the omission was measurable, not cosmetic: with Mama
## spawned under the spaced rule her aura almost never had a neighbour to pay, and a sweep of +2 vs
## +3 SHD came back indistinguishable (Trashfighters +0.1, no z above 0.3) — a null result produced
## by placement, not by the balance of the number. Any future adjacency keyword must be added here
## or it will be swept against an AI that actively avoids building the board it needs.
static func wants_adjacent_placement(card: TCGCardInstance) -> bool:
	return card.has_printed_stance_keyword(&"FORMATION") \
		or card.has_printed_stance_keyword(&"FERAL_GUARDIAN")

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

static func _count_adjacent(creature: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> int:
	var pos: Dictionary = board_state.find_card_position(creature)
	if pos.is_empty():
		return 0

	var row_array: Array
	if pos["row"] == Constants.BoardRow.FRONT:
		row_array = board_state.get_front_row(is_player)
	else:
		row_array = board_state.get_back_row(is_player)

	var slot: int = pos["slot"]
	var count: int = 0

	if slot > 0 and row_array[slot - 1] != null:
		count += 1
	if slot < row_array.size() - 1 and row_array[slot + 1] != null:
		count += 1

	return mini(count, 2)

## Directional companion check: companion_creature HAS the COMPANION keyword;
## potential_partner is the card whose presence on the board activates the bonus.
## The partner does NOT need COMPANION — only the creature receiving the buff does.
## Partner IDs are read from companion_creature.definition.companion_partner_ids,
## making COMPANION fully data-driven and moddable.
static func _is_companion_target(companion_creature: TCGCardInstance, potential_partner: TCGCardInstance) -> bool:
	return potential_partner.definition.id in companion_creature.definition.companion_partner_ids

## Every living creature on the board, BOTH sides. ATTACK_PER_CASTER is the only aura that reaches
## across the table, so this is deliberately not folded into the `allies` list every other rule uses.
static func _field(board_state: TCGBoardState, is_player: bool) -> Array[TCGCardInstance]:
	var everyone: Array[TCGCardInstance] = []
	everyone.append_array(board_state.get_all_creatures(is_player))
	everyone.append_array(board_state.get_all_creatures(not is_player))
	return everyone


## Whether this creature contributes one point to Energy Siphon right now. Deliberately asks for
## the stance ability, not get_active_attack_type(): a SPELL weapon does not turn a melee stance
## into an active SPELL ability, and a MAGIC element does not imply the SPELL attack type.
static func _has_active_spell_ability(creature: TCGCardInstance) -> bool:
	var ability: CardAbility = creature.get_active_ability()
	return ability != null and ability.attack_type == Constants.AttackType.SPELL


## Whether one ally qualifies for ATTACK_PER_MAGE; the carrying ability owns the amount.
##
## "Mage" is matched as a subclass SUFFIX (lower-cased, as everywhere else that tests a subclass),
## so both "Mage" and "Arch Mage" count and any future "Battle Mage" joins the circle without a
## code change. A card-id list would have to be maintained forever; the subclass is already the
## archetype tag the rest of the engine keys off.
static func _magic_circle_value(ally: TCGCardInstance, damage_per_mage: int) -> int:
	if not ally.definition.subclass.to_lower().ends_with("mage"):
		return 0
	return damage_per_mage if ally.definition.card_class == Constants.CardClass.ICON else 0

## Resolves a live aura's card-authored magnitude, falling back to the registry default for old
## cards and top-level-only grants that predate keyword_value.
static func _keyword_count(card: TCGCardInstance, keyword: StringName) -> int:
	return card.get_keyword_count(keyword)
