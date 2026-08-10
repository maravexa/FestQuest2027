## ActiveEffectCollector — aggregates every NON-GEAR modifier active on a creature into one
## flat, display-ready list for the card preview's Active Effects column.
##
## Why this exists: a creature's modifiers live in nine separate places on TCGCardInstance
## (aura caches, the buffs array, the dodge/resist scalar triples, kill-trigger bonuses, status
## flags) and only auras had a description API. Without this, a player who sees creatures
## suddenly dodging after a Fog of War has to read the combat log to find out why.
##
## Deliberately EXCLUDED:
##   - Equipped gear — the preview's right-hand column already lists all five slots.
##   - Element stacks — the right-hand column's ELEMENTAL PIPS row already shows them.
##   - Permanent buffs (RESEARCH / Tutelage) and Overgrowth — these are baked straight into the
##     base stats with no record kept, so they are unrecoverable by design.
##
## Turn units: `buffs`, the dodge buff and the resist buff all store DOUBLED game-turns (see
## TCGCardInstance.apply_buff), so they are converted back to card-facing turns here. Anything
## already counted in rounds is passed through untouched.
class_name ActiveEffectCollector

## Categories, in the order they are emitted.
const CAT_AURA: String = "AURA"
const CAT_BUFF: String = "BUFF"
const CAT_BONUS: String = "BONUS"
const CAT_STATUS: String = "STATUS"

## Sentinel for "this effect has no turn limit" (auras, permanent bonuses).
const NO_DURATION: int = -1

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

	_collect_auras(creature, board_state, is_player, effects)
	_collect_buffs(creature, effects)
	_collect_permanent_bonuses(creature, effects)
	_collect_status(creature, effects)
	return effects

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

	# Keywords granted by a friendly TENURE / MAGNUM_OPUS broadcast. The entries above already name
	# a granted keyword when the Professor's ability carries one, so only list keywords here that no
	# entry mentioned.
	var described_text: String = "\n".join(described)
	for granted: Dictionary in AuraCalculator.get_aura_keyword_entries(creature, board_state, is_player):
		if described_text.contains(str(granted["keyword"])):
			continue
		out.append(_entry(CAT_AURA, str(granted["keyword"]), "granted by a friendly aura", NO_DURATION,
			str(granted["source"]), EffectSource.ALLY))

## Temporary buffs: the stat-modifier array plus the dodge and damage-resist scalars.
## All three store doubled game-turns, so all three are converted with _to_card_turns().
static func _collect_buffs(creature: TCGCardInstance, out: Array[Dictionary]) -> void:
	for buff: Dictionary in creature.buffs:
		var stat: String = str(buff.get("stat", ""))
		var amount: int = int(buff.get("amount", 0))
		if amount == 0:
			continue
		var pair: Array = STAT_LABELS.get(stat, [stat.to_upper(), ""])
		var text: String = "%+d %s" % [amount, str(pair[0])]
		var detail: String = StatDisplay.bbcode(str(pair[1]), text) if str(pair[1]) != "" else text
		out.append(_entry(
			CAT_BUFF,
			_label_or(str(buff.get("source", "")), "Temporary buff"),
			detail,
			_to_card_turns(int(buff.get("turns_remaining", 0))),
			str(buff.get("source", "")),
			str(buff.get("source_kind", ""))
		))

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

## Kill-trigger accumulators (BLOODLUST / BONEHUNTER). These never expire and survive both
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

## Negative status. lost_turn_count is already counted in rounds (decremented once per end
## phase for the owning side), so it is NOT halved.
static func _collect_status(creature: TCGCardInstance, out: Array[Dictionary]) -> void:
	if creature.is_stunned:
		var turns: int = creature.lost_turn_count if creature.lost_turn_count > 0 else NO_DURATION
		out.append(_entry(CAT_STATUS, "Stunned", "cannot attack", turns,
			creature.stun_source, creature.stun_source_kind))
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
