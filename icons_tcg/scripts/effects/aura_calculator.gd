## AuraCalculator — static utility for computing aura bonuses and descriptions.
## Auras are stateless: they recalculate from board state every refresh.
## No tracking of who applied what — just check current board state.
##
## EVERY broadcaster check here reads TCGCardInstance.has_printed_stance_keyword(), which is both
## stance-aware and aura-blind, and that pairing is deliberate:
##
##   • stance-aware — a broadcast printed on an ATTACK ability switches off the moment its carrier
##     braces into DEFENSE. Reading broadcasters stance-blind is what left VALOR and COMMAND applied
##     permanently. Which slot a keyword sits on therefore decides when its aura is live: Empress
##     Rachel's COMMAND (attack ability) only pays out while she is attacking, her RECRUIT (defense
##     ability) only while she is guarding, and a passive-slot aura — Royal General Daniel's and
##     Royal Captain Tony's INSPIRE — is on in both stances by design.
##   • aura-blind — a keyword this creature was GRANTED by someone else's aura must never broadcast
##     onward, or two TENURE Professors would feed each other without bound.
class_name AuraCalculator

## Turns a TENURE Professor must have held the board before its broadcast aura doubles.
const TENURE_DOUBLE_TURNS: int = 10

## SHD each FERAL_GUARDIAN carrier grants to each friendly creature STANDING NEXT TO IT.
##
## Deliberately larger than INSPIRE's +1 because the reach is so much smaller: INSPIRE pays the whole
## side, while this pays at most the two same-row neighbours the carrier is actually shielding. Round
## 32 swept +2 against +3 to pick this number — see docs/0.5_BALANCE_AUDIT.md.
const FERAL_GUARDIAN_SHIELD: int = 2

## How many of `is_player`'s live RECRUIT carriers are currently paying, which is what feeds the
## side's SP refresh at the start of its turn (TCGMatchManager._execute_draw_phase, step 6c). A
## board-wide keyword read like the aura checks below, so it lives here rather than on the manager.
##
## COUNTED PER CARRIER, so two carriers pay two points — an XL deck fielding both Empress Rachel and
## Bonehunter Squatch in DEFENSE collects +2. This mirrors DESPAWN, whose penalty is counted the same
## way on the other side of the same refresh; the two are the credit and debit of one ledger and
## would read as arbitrary if only one of them stacked.
##
## PORTAL creatures count: an Icon still face-down in its portal is on the board and its keywords
## are already live (that is how BODY_DOUBLE and the stat auras behave), so RECRUIT does not make
## the player wait a turn for a body they have already committed the points to.
##
## Stance matters, like every other broadcast here. Both shipped carriers print RECRUIT on their
## DEFENSE ability, so a point is paid while that carrier is guarding and not while it is swinging —
## which is the whole of the keyword's cost since 0.5.7.
static func count_recruit_carriers(board_state: TCGBoardState, is_player: bool) -> int:
	var carriers: int = 0
	for ally: TCGCardInstance in board_state.get_all_creatures(is_player):
		if ally.has_printed_stance_keyword(&"RECRUIT"):
			carriers += 1
	return carriers

## Returns total aura stat bonuses for a creature from all friendly sources on the board.
## Returned dict: {damage: int, shield: int, speed: int}
static func get_aura_bonuses(creature: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> Dictionary:
	return get_aura_bonuses_batched(creature, board_state, is_player, compute_broadcasts(board_state, is_player))


## Precomputes the side-wide broadcast aura state ONCE for a whole refresh pass.
##
## The broadcast half of every aura (VALOR/COMMAND, INSPIRE, RALLY, TENURE stats, TENURE/MAGNUM_OPUS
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
## and refresh_all_auras() recomputes. Without the guard VALOR, INSPIRE and RALLY kept
## broadcasting from the corpse for the rest of the resolution — and because refresh_all_auras()
## commits a grown effective shield to current_shield, a dead INSPIRE carrier handed out real
## armour that outlived it.
static func compute_broadcasts(board_state: TCGBoardState, is_player: bool) -> Dictionary:
	var allies: Array[TCGCardInstance] = board_state.get_all_creatures(is_player)
	# Research amplification (Crescent Academy): friendly Scholars scale Professor TENURE auras.
	# Same for every Professor on this side, so compute it once.
	var research_mult: float = _research_multiplier(allies)
	var own: Dictionary = {}
	var valor_total: int = 0
	var inspire_total: int = 0
	var rally_total: int = 0
	var tenure_damage: int = 0
	var tenure_shield: int = 0
	var tenure_speed: int = 0
	var kw_entries: Array[Dictionary] = []
	for ally: TCGCardInstance in allies:
		if not ally.is_alive():
			continue

		# VALOR / COMMAND — all friendly creatures get +1 damage.
		# COMMAND used to be a self-buff scaling with the friendly MINION count; it is now simply a
		# second VALOR, so an Empress leading a wide board and one leading a narrow board hand out
		# the same +1 and the keyword stops rewarding going wide on top of the bodies themselves.
		var valor: int = 1 if (ally.has_printed_stance_keyword(&"VALOR") or ally.has_printed_stance_keyword(&"COMMAND")) else 0

		# INSPIRE / INSPIRATION — all friendly creatures get +1 shield
		# Card data uses &"INSPIRE"; check both for compatibility.
		var inspire: int = 1 if (ally.has_printed_stance_keyword(&"INSPIRATION") or ally.has_printed_stance_keyword(&"INSPIRE")) else 0

		# RALLY — friendly front-row MINIONS get +1 damage (receiver-conditional, applied batched)
		var rally: int = 1 if ally.has_printed_stance_keyword(&"RALLY") else 0

		# NOTE: FERAL_GUARDIAN is deliberately NOT precomputed here. Every aura in this dict is
		# side-wide — the same total for every receiver bar its own share — but Feral Guardian is
		# ADJACENCY-scoped, i.e. a genuinely pairwise relation between one carrier and one receiver.
		# There is no single total to subtract a share from, so it is resolved per receiver in
		# get_aura_bonuses_batched() alongside the other board-walking auras (COMPANION,
		# MAGIC_CIRCLE, ENERGY_SIPHON). Those walks are already O(allies) per receiver; this adds no
		# new order of cost, and there is at most one Feral Guardian pair per neighbour slot.

		# TENURE (Crescent Academy) — a tenured Professor broadcasts its ACTIVE-STANCE ability's stat
		# modifiers to EVERY friendly creature (stance-aware: attack modifiers in ATTACK stance,
		# shield in DEFENSE). The stat portion doubles once the Professor has held the board
		# TENURE_DOUBLE_TURNS+ turns (turns_on_board), then scales by research_mult (friendly Scholars).
		# The keyword half is granted via the kw_entries list below. Rounding stays PER BROADCASTER,
		# exactly as the per-receiver walk rounded each ally's contribution.
		var td: int = 0
		var ts: int = 0
		var tsp: int = 0
		var is_tenure: bool = ally.has_printed_stance_keyword(&"TENURE")
		if is_tenure:
			var tab: CardAbility = ally.get_active_ability()
			if tab != null:
				var scale: float = (2.0 if ally.turns_on_board >= TENURE_DOUBLE_TURNS else 1.0) * research_mult
				td = roundi(tab.damage_modifier * scale)
				ts = roundi(tab.shield_modifier * scale)
				tsp = roundi(tab.speed_modifier * scale)

		valor_total += valor
		inspire_total += inspire
		rally_total += rally
		tenure_damage += td
		tenure_shield += ts
		tenure_speed += tsp
		if valor != 0 or inspire != 0 or rally != 0 or td != 0 or ts != 0 or tsp != 0:
			own[ally] = {"valor": valor, "inspire": inspire, "rally": rally,
				"td": td, "ts": ts, "tsp": tsp}

		# Keyword grants (mirrors get_aura_keyword_entries' broadcaster filter, in board order so the
		# receiver-side dedup keeps the same first-occurrence order).
		if is_tenure or ally.has_printed_stance_keyword(&"MAGNUM_OPUS"):
			var kab: CardAbility = ally.get_active_ability()
			if kab != null:
				var kw: StringName = kab.keyword
				if kw != &"" and kw != &"TENURE" and kw != &"MAGNUM_OPUS":
					kw_entries.append({"keyword": kw, "source": ally.definition.card_name, "ally": ally})

	return {
		"allies": allies,
		"research_mult": research_mult,
		"own": own,
		"valor_total": valor_total,
		"inspire_total": inspire_total,
		"rally_total": rally_total,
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

	# RALLY — friendly front-row MINIONS get +1 damage per carrier
	if creature.definition.card_class == Constants.CardClass.MINION:
		var rally: int = int(pre["rally_total"]) - int(own.get("rally", 0))
		if rally > 0 and _is_in_front_row(creature, board_state, is_player):
			bonuses["damage"] += rally

	# FERAL_GUARDIAN — every friendly creature STANDING NEXT TO a carrier gets FERAL_GUARDIAN_SHIELD.
	# No subclass or card-class test: the guardian shields whoever is beside her. Self-exclusion is
	# structural rather than bookkeeping — a creature is never adjacent to itself — so unlike the
	# broadcast auras there is no `own` share to subtract. Two carriers side by side guard each other.
	for ally: TCGCardInstance in allies:
		if ally == creature or not ally.is_alive():
			continue
		if ally.has_printed_stance_keyword(&"FERAL_GUARDIAN") and _are_adjacent(creature, ally, board_state, is_player):
			bonuses["shield"] += FERAL_GUARDIAN_SHIELD

	bonuses["damage"] += int(pre["tenure_damage"]) - int(own.get("td", 0))
	bonuses["shield"] += int(pre["tenure_shield"]) - int(own.get("ts", 0))
	bonuses["speed"] += int(pre["tenure_speed"]) - int(own.get("tsp", 0))

	# COMPANION — the creature with COMPANION gets +3 damage when its partner is on the board.
	# Check if THIS creature has COMPANION, then look for its partner among allies.
	#
	# Raised from +2 in round 10: the bonus needs BOTH named bodies alive simultaneously, and in a
	# 20-25 turn format that pairing lands rarely enough that +2 was not worth building toward.
	# PACK_LEADER below still grants +2 per companion creature — it stacks across every companion
	# on the board rather than requiring one specific partner, so it is not the same trade.
	if creature.has_printed_stance_keyword(&"COMPANION"):
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if _is_companion_target(creature, ally):
				bonuses["damage"] += 3
				break  # only one partner needed

	# PACK_LEADER (the beast-tamer archetype; no shipped card carries it yet) — self-buff:
	# +2 damage per OTHER friendly companion creature.
	# A "companion creature" is any creature whose passive ability carries COMPANION, so new
	# companion cards are counted automatically without hardcoding specific card IDs.
	if creature.has_printed_stance_keyword(&"PACK_LEADER"):
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if ally.is_alive() and _is_companion_creature(ally):
				bonuses["damage"] += 2

	# FORMATION — self-referential: +1 shield per adjacent ally, max +2
	if creature.has_printed_stance_keyword(&"FORMATION"):
		var adjacent_count: int = _count_adjacent(creature, board_state, is_player)
		bonuses["shield"] += adjacent_count

	# MAGIC_CIRCLE — self-buff: +2 damage per OTHER friendly MAGE ICON, +1 per MAGE MINION.
	# The circle is a circle of MAGES, not of allies: counting every ICON made it the strongest
	# damage aura in the game on any board rather than a reward for building the Mages Guild deck
	# it belongs to. Weighting Icons over Minions keeps the named mages the ones worth protecting
	# while still letting the Novice mages — which is what a Mages Guild board is mostly made of —
	# contribute to the circle they are standing in.
	if creature.has_printed_stance_keyword(&"MAGIC_CIRCLE"):
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if ally.is_alive():
				bonuses["damage"] += _magic_circle_value(ally)

	# ENERGY_SIPHON — self-buff: +1 damage per casting ICON and +0.5 per casting MINION ON THE FIELD,
	# either side, rounded DOWN over the whole board. A "caster" is a creature that fights with magic
	# (a SPELL-typed ability or one whose element resolves to MAGIC). Excludes self.
	#
	# Both sides is the point of the name: the siphon drains the ambient magic of the battlefield,
	# so an enemy caster feeds it exactly as a friendly one does — and it makes the keyword scale
	# with the matchup rather than only with your own board. It was previously +1 per FRIENDLY
	# creature of any kind, which rewarded going wide with anything at all rather than rewarding a
	# magical field.
	#
	# The Icon/Minion split (round 14) is the balance pass on the flat +1: a wide magical board is
	# mostly Novice-tier Minions, and paying full rate for each of them made Mara the single largest
	# damage swing in the game on any caster-heavy table. Half-rate Minions keep the named casters
	# the ones that matter while a swarm still feeds the siphon — mirroring the same Icon-over-Minion
	# weighting MAGIC_CIRCLE uses.
	if creature.has_printed_stance_keyword(&"ENERGY_SIPHON"):
		var siphon_halves: int = 0
		for other: TCGCardInstance in _field(board_state, is_player):
			if other != creature and other.is_alive():
				siphon_halves += _siphon_half_points(other)
		bonuses["damage"] += siphon_halves / 2  # integer division = round down

	# COMMAND is no longer a self-buff — it broadcasts +1 DMG to the whole side from the ally loop
	# above, exactly like VALOR, and is therefore stance-agnostic like every other damage aura.

	return bonuses

## Keywords granted to `creature` by friendly aura broadcasters — creatures whose passive ability marks
## them as one: TENURE Professors and Headmistress Mara (MAGNUM_OPUS). Each broadcasts its ACTIVE-STANCE
## ability keyword to every friendly creature (Mara: MOMENTUM in ATTACK, TWILIGHT_WARD in DEFENSE).
## De-duplicated; cached on the receiver and reported by has_keyword() but never by
## has_printed_stance_keyword() — which is the read every broadcaster check in this file uses — so a
## granted keyword drives combat without feeding another aura. The marker keywords are never
## re-broadcast. TWILIGHT_WARD only matters on Undead (checked at the heal-vs-undead site), so it is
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
		if not (ally.has_printed_stance_keyword(&"TENURE") or ally.has_printed_stance_keyword(&"MAGNUM_OPUS")):
			continue
		var tab: CardAbility = ally.get_active_ability()
		if tab == null:
			continue
		var kw: StringName = tab.keyword
		if kw != &"" and kw != &"TENURE" and kw != &"MAGNUM_OPUS" and kw not in seen:
			seen.append(kw)
			entries.append({"keyword": kw, "source": ally.definition.card_name})
	return entries

## Multiplier applied to Professor TENURE aura stats from friendly amplifiers (Crescent Academy):
## - each living RESEARCH Scholar adds +25%; a Scholar STUDYING (DEFENSE stance + STUDY defense
##   ability) doubles its own share to +50% (two studying Scholars = +100%, a x2 aura);
## - Headmistress Mara's MAGNUM_OPUS adds +10% PER TURN she has held the board (turns_on_board),
##   stacking (turn 10 ≈ +100%).
## Returns 1.0 with no amplifiers. Uses intrinsic keyword checks (never aura-granted ones).
static func _research_multiplier(allies: Array[TCGCardInstance]) -> float:
	var frac: float = 0.0
	for a: TCGCardInstance in allies:
		if not a.is_alive():
			continue
		if a.has_printed_stance_keyword(&"RESEARCH"):
			var studying: bool = a.stance == Constants.Stance.DEFENSE and a.has_printed_stance_keyword(&"STUDY")
			frac += 0.25 * (2.0 if studying else 1.0)
		if a.has_printed_stance_keyword(&"MAGNUM_OPUS"):
			frac += 0.10 * a.turns_on_board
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
			entries.append(_ally_entry("VALOR", "+1 DMG", ally_name))
		if ally.has_printed_stance_keyword(&"COMMAND"):
			entries.append(_ally_entry("COMMAND", "+1 DMG", ally_name))
		if ally.has_printed_stance_keyword(&"INSPIRATION") or ally.has_printed_stance_keyword(&"INSPIRE"):
			entries.append(_ally_entry("INSPIRE", "+1 SHD", ally_name))
		if ally.has_printed_stance_keyword(&"RALLY") and creature.definition.card_class == Constants.CardClass.MINION and _is_in_front_row(creature, board_state, is_player):
			entries.append(_ally_entry("RALLY", "+1 DMG", ally_name))
		if ally.has_printed_stance_keyword(&"FERAL_GUARDIAN") and _are_adjacent(creature, ally, board_state, is_player):
			entries.append(_ally_entry("FERAL GUARDIAN", "+%d SHD" % FERAL_GUARDIAN_SHIELD, ally_name))
		if ally.has_printed_stance_keyword(&"TENURE"):
			var tab: CardAbility = ally.get_active_ability()
			if tab != null:
				var doubled: bool = ally.turns_on_board >= TENURE_DOUBLE_TURNS
				var scale: float = (2.0 if doubled else 1.0) * research_mult
				var parts: Array[String] = []
				if tab.damage_modifier != 0: parts.append("+%d DMG" % roundi(tab.damage_modifier * scale))
				if tab.shield_modifier != 0: parts.append("+%d SHD" % roundi(tab.shield_modifier * scale))
				if tab.speed_modifier != 0: parts.append("+%d SPD" % roundi(tab.speed_modifier * scale))
				if tab.keyword != &"" and tab.keyword != &"TENURE": parts.append(str(tab.keyword))
				if not parts.is_empty():
					var tags: String = ""
					if doubled: tags += " (tenured x2)"
					if research_mult > 1.0: tags += " (research x%.2f)" % research_mult
					entries.append(_entry("TENURE", ", ".join(parts), "from %s%s" % [ally_name, tags], ally_name, EffectSource.ALLY))
	# (COMPANION is checked on creature itself below, not on allies)

	if creature.has_printed_stance_keyword(&"COMPANION"):
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if _is_companion_target(creature, ally):
				# Sourced to the PARTNER rather than to the keyword: the bonus exists because that
				# specific ally is on the board, so naming it is what tells the player why.
				entries.append(_entry("COMPANION", "+3 DMG",
					"(partner %s is present)" % ally.definition.card_name,
					ally.definition.card_name, EffectSource.ALLY))
				break

	if creature.has_printed_stance_keyword(&"PACK_LEADER"):
		var companion_count: int = 0
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if ally.is_alive() and _is_companion_creature(ally):
				companion_count += 1
		if companion_count > 0:
			entries.append(_self_entry("PACK LEADER", "+%d DMG" % (companion_count * 2),
				"from %d companion creatures" % companion_count, &"PACK_LEADER"))

	if creature.has_printed_stance_keyword(&"FORMATION"):
		var adj: int = _count_adjacent(creature, board_state, is_player)
		if adj > 0:
			entries.append(_self_entry("FORMATION", "+%d SHD" % adj, "from %d adjacent allies" % adj, &"FORMATION"))

	if creature.has_printed_stance_keyword(&"MAGIC_CIRCLE"):
		var circle_damage: int = 0
		var mage_count: int = 0
		for ally: TCGCardInstance in allies:
			if ally == creature:
				continue
			if not ally.is_alive():
				continue
			var value: int = _magic_circle_value(ally)
			if value > 0:
				circle_damage += value
				mage_count += 1
		if circle_damage > 0:
			entries.append(_self_entry("MAGIC_CIRCLE", "+%d DMG" % circle_damage,
				"from %d friendly mages" % mage_count, &"MAGIC_CIRCLE"))

	if creature.has_printed_stance_keyword(&"ENERGY_SIPHON"):
		var siphon_halves: int = 0
		var caster_count: int = 0
		for other: TCGCardInstance in _field(board_state, is_player):
			if other == creature or not other.is_alive():
				continue
			var halves: int = _siphon_half_points(other)
			if halves > 0:
				siphon_halves += halves
				caster_count += 1
		# Reported only when it actually rounds up to damage: a lone casting Minion is +0.5, which
		# floors to nothing, and an entry claiming "+0 DMG" would read as a bug rather than as the
		# rounding it is.
		if siphon_halves / 2 > 0:
			entries.append(_self_entry("ENERGY_SIPHON", "+%d DMG" % (siphon_halves / 2),
				"from %d casters on the field" % caster_count, &"ENERGY_SIPHON"))

	# COMMAND has no self entry any more — it is reported from the ally loop above like VALOR.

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
## keyword itself, prettified: &"PACK_LEADER" -> "Pack Leader".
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

static func _is_in_front_row(creature: TCGCardInstance, board_state: TCGBoardState, _is_player: bool) -> bool:
	var pos: Dictionary = board_state.find_card_position(creature)
	if pos.is_empty():
		return false
	return pos["row"] == Constants.BoardRow.FRONT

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

## True if a creature is a "companion creature" — i.e. its passive ability carries the
## COMPANION keyword. Used by PACK_LEADER to dynamically count companions
## (Lucy Furr, Stormy Darkcloud, Luna Starpaw, Appa Goldfang, Luna Bloodhound, …) without hardcoding IDs,
## so future companion cards are picked up automatically.
static func _is_companion_creature(creature: TCGCardInstance) -> bool:
	var passive_ability: CardAbility = creature.definition.passive_ability
	return passive_ability != null and passive_ability.keyword == &"COMPANION"

## Every living creature on the board, BOTH sides. ENERGY_SIPHON is the only aura that reaches
## across the table, so this is deliberately not folded into the `allies` list every other rule uses.
static func _field(board_state: TCGBoardState, is_player: bool) -> Array[TCGCardInstance]:
	var everyone: Array[TCGCardInstance] = []
	everyone.append_array(board_state.get_all_creatures(is_player))
	everyone.append_array(board_state.get_all_creatures(not is_player))
	return everyone


## True if a creature fights with magic in EITHER stance: a SPELL-typed ability, or one whose
## element resolves to MAGIC.
##
## Both stances are checked rather than only the live one because the question ENERGY_SIPHON asks is
## what a creature IS, not which way it happens to be facing this frame — a caster that flipped to
## defense has not stopped being a caster, and a siphon that flickered every time an opponent
## changed stance would be unreadable. The element goes through get_element_for_stance so a weapon
## or a LURE-stolen affinity counts exactly as the card's own would.
static func _is_arcane(creature: TCGCardInstance) -> bool:
	for stance: int in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
		var ability: CardAbility = creature.get_ability_for_stance(stance)
		if ability != null and ability.attack_type == Constants.AttackType.SPELL:
			return true
		if creature.get_element_for_stance(stance) == Constants.ElementType.MAGIC:
			return true
	return false


## What one creature contributes to an ENERGY_SIPHON, in HALF-points: 2 (= +1 DMG) for a casting
## ICON, 1 (= +0.5 DMG) for a casting MINION, 0 for anything that does not fight with magic.
##
## Half-points rather than floats so the rounding is defined once and unambiguously: the caller sums
## these over the whole field and integer-divides by 2, which floors the TOTAL. Flooring per-creature
## instead would round every Minion to zero and delete the half-rate rule entirely.
static func _siphon_half_points(other: TCGCardInstance) -> int:
	if not _is_arcane(other):
		return 0
	return 2 if other.definition.card_class == Constants.CardClass.ICON else 1


## What one ally contributes to a MAGIC_CIRCLE: 2 for a MAGE ICON, 1 for a MAGE MINION, 0 for
## anything else.
##
## "Mage" is matched as a subclass SUFFIX (lower-cased, as everywhere else that tests a subclass),
## so both "Mage" and "Arch Mage" count and any future "Battle Mage" joins the circle without a
## code change. A card-id list would have to be maintained forever; the subclass is already the
## archetype tag the rest of the engine keys off.
static func _magic_circle_value(ally: TCGCardInstance) -> int:
	if not ally.definition.subclass.to_lower().ends_with("mage"):
		return 0
	return 2 if ally.definition.card_class == Constants.CardClass.ICON else 1
