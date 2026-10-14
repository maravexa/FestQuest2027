## One eligibility policy for TD roster editing, persistence and launch.
class_name TDRosterPolicy
extends RefCounted

const Rules = preload("res://shared/types/card_roster_rules.gd")
const SEASONS: Array = [Constants.Season.S25, Constants.Season.S26, Constants.Season.MOD]
const ICON_LIMIT: int = 4
const SPECIAL_LIMIT: int = 4
const TOTAL_LIMIT: int = ICON_LIMIT + SPECIAL_LIMIT

static func supports(card: CardDefinition) -> bool:
	if card != null and card.season == Constants.Season.MOD:
		return BuildProfile.has_mods_menu() and card.card_class == Constants.CardClass.SPECIAL and TDSpecialCatalog.supports(card)
	if card == null or not BuildProfile.ships_season(card.season):
		return false
	if card.season != Constants.Season.S25 and not (card.season == Constants.Season.S26 and card.faction == Constants.GuildFaction.REDFANG_ARMADA):
		return false
	if card.card_class == Constants.CardClass.ICON:
		return true
	return card.card_class == Constants.CardClass.SPECIAL and TDSpecialCatalog.supports(card)

static func support_error(card: CardDefinition) -> String:
	if card == null: return "Card is unavailable."
	if card.season == Constants.Season.MOD:
		return TDSpecialCatalog.support_error(card)
	return "" if supports(card) else "TD supports Season 25 and shipped Redfang Armada Icons/Specials."

static func is_eligible(card: CardDefinition, require_owned: bool = true) -> bool:
	return supports(card) and (card.season == Constants.Season.MOD or IconsTDSaveManager.is_season_unlocked(card.season)) and (not require_owned or CardCollectionMgr.has_card(card.id))

static func rules(require_owned: bool = true) -> RefCounted:
	var policy := Rules.new()
	policy.seasons = SEASONS
	policy.total_limit = TOTAL_LIMIT
	policy.class_limits = {Constants.CardClass.ICON: ICON_LIMIT, Constants.CardClass.SPECIAL: SPECIAL_LIMIT}
	policy.require_owned = require_owned
	policy.eligibility = supports
	return policy

static func normalize(ids: Array, require_owned: bool = true) -> Dictionary:
	return rules(require_owned).normalize(ids)

static func resolve(ids: Array, require_owned: bool = true) -> Array[CardDefinition]:
	var result: Array[CardDefinition] = []
	for id: StringName in normalize(ids, require_owned).card_ids:
		var card: CardDefinition = CardDatabase.get_card(id)
		if is_eligible(card, require_owned): result.append(card)
	return result

static func can_add(ids: Array, card_id: StringName, require_owned: bool = true) -> bool:
	return is_eligible(CardDatabase.get_card(card_id), require_owned) and rules(require_owned).add_error(ids, CardDatabase.get_card(card_id)).is_empty()

## A fresh profile uses only owned Icons. Buying/unlocking cards remains the collection's job.
static func starter_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for card: CardDefinition in CardCollectionMgr.get_available_cards([Constants.Season.S25]):
		if card.card_class == Constants.CardClass.ICON and is_eligible(card):
			ids.append(card.id)
		if ids.size() == ICON_LIMIT:
			break
	return ids
