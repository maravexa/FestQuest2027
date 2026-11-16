## DeckDefinition — a named list of card IDs that forms a playable deck.
class_name DeckDefinition
extends Resource

@export_group("Identity")
@export var deck_name: String = ""
## Zero retains legacy name-derived AI difficulty.
@export_range(0, 4) var campaign_difficulty: int = 0
## Optional player-selected Icon portrait. Missing/removed/non-Icon choices use the derived portrait.
@export var profile_card_id: StringName = &""

@export_group("Contents")
## Ordered list of card IDs in this deck.
@export var card_ids: Array[StringName] = []

# ---------------------------------------------------------------------------
# Computed properties
# ---------------------------------------------------------------------------

## Returns a Vector3i counting [Living, Undead, Mech] cards in the deck.
## Requires access to CardDatabase autoload.
func get_type_vector(card_db: Node) -> Vector3i:
	var vec: Vector3i = Vector3i.ZERO
	for cid: StringName in card_ids:
		var card: CardDefinition = card_db.get_card(cid)
		if card == null:
			continue
		match card.living_type:
			Constants.LivingType.LIVING:
				vec.x += 1
			Constants.LivingType.UNDEAD:
				vec.y += 1
			Constants.LivingType.MECH:
				vec.z += 1
	return vec

## Returns the normalized type composition as a Vector3 (ratios summing to 1.0).
func get_normalized_vector(card_db: Node) -> Vector3:
	var iv: Vector3i = get_type_vector(card_db)
	var total: int = iv.x + iv.y + iv.z
	if total == 0:
		return Vector3.ZERO
	return Vector3(float(iv.x), float(iv.y), float(iv.z)) / float(total)

## Returns an Array of unique Constants.Season values present in the deck.
func get_season_set(card_db: Node) -> Array:
	var seasons: Array = []
	for cid: StringName in card_ids:
		var card: CardDefinition = card_db.get_card(cid)
		if card == null:
			continue
		if card.season not in seasons:
			seasons.append(card.season)
	return seasons

## Returns true if the deck's card count is within [min_cards, max_cards].
func is_legal(min_cards: int, max_cards: int) -> bool:
	var count: int = card_ids.size()
	return count >= min_cards and count <= max_cards

# ---------------------------------------------------------------------------
# Profile picture
# ---------------------------------------------------------------------------

## Returns the card id whose art represents this deck as a profile picture.
## The deck's rarity tier is read from its name prefix (e.g. "COMMON -- Bards College"):
##   COMMON → first COMMON minion, ODD → first ODD minion,
##   RARE → first RARE Icon, EXOTIC → first EXOTIC Icon.
## Any deck without a recognized tier prefix (themed/custom decks) — and any tiered deck with
## no matching card — falls back to its first Icon, then its first minion, and only then to the
## first card in the list, so a profile picture is never a Special or Gear card.
## Requires access to the CardDatabase autoload.
func get_profile_card_id(card_db: Node) -> StringName:
	if profile_card_id != &"" and profile_card_id in card_ids:
		var chosen: CardDefinition = card_db.get_card(profile_card_id)
		if chosen != null and (chosen.card_class == Constants.CardClass.ICON or bool(get_meta("allow_any_portrait", false))):
			return profile_card_id
	if card_ids.is_empty():
		return &""

	var tier: String = _name_tier()
	var match_id: StringName = &""
	match tier:
		"COMMON":
			match_id = _first_card_matching(card_db, Constants.Rarity.COMMON, Constants.CardClass.MINION)
		"ODD":
			match_id = _first_card_matching(card_db, Constants.Rarity.ODD, Constants.CardClass.MINION)
		"RARE":
			match_id = _first_card_matching(card_db, Constants.Rarity.RARE, Constants.CardClass.ICON)
		"EXOTIC":
			match_id = _first_card_matching(card_db, Constants.Rarity.EXOTIC, Constants.CardClass.ICON)

	if match_id != &"":
		return match_id
	# Fallback: prefer an Icon, then a minion, so a profile picture is only ever a creature —
	# never a Special or Gear card. Only when the deck has neither does it use the first card.
	var icon_id: StringName = _first_card_of_class(card_db, Constants.CardClass.ICON)
	if icon_id != &"":
		return icon_id
	var minion_id: StringName = _first_card_of_class(card_db, Constants.CardClass.MINION)
	if minion_id != &"":
		return minion_id
	return card_ids[0]

## Returns the full "playlist" of distinct card ids whose art can represent this deck for the
## given rarity tier — every Common/Odd minion or Rare/Exotic Icon the deck runs — so a caller
## (e.g. a campaign bounty poster) can rotate through them and show a different creature each
## time rather than always the same one. Cards keep deck order with duplicate copies collapsed
## (decks often run several copies of a minion). When the deck holds no card of the requested
## rarity+class it falls back to all its Icons, then all its minions, and only then to its whole
## card list — so a profile picture is only ever a Special or Gear card when the deck has nothing
## else. Requires access to the CardDatabase autoload.
func get_profile_card_ids(card_db: Node, rarity: Constants.Rarity, card_class: Constants.CardClass) -> Array[StringName]:
	var matches: Array[StringName] = _cards_matching(card_db, rarity, card_class)
	if not matches.is_empty():
		return matches
	# Same Icon → minion → any fallback as get_profile_card_id, kept in lockstep so the playlist
	# and the single-card pick never disagree on what counts as a valid profile picture.
	var icons: Array[StringName] = _cards_of_class(card_db, Constants.CardClass.ICON)
	if not icons.is_empty():
		return icons
	var minions: Array[StringName] = _cards_of_class(card_db, Constants.CardClass.MINION)
	if not minions.is_empty():
		return minions
	return _unique_card_ids(card_ids)

## Returns this deck's rarity tier as an uppercase string parsed from deck_name
## ("COMMON", "ODD", "RARE", "EXOTIC"), or "" when the name carries no tier prefix.
func _name_tier() -> String:
	var upper: String = deck_name.strip_edges().to_upper()
	for tier: String in ["COMMON", "ODD", "RARE", "EXOTIC"]:
		if upper.begins_with(tier):
			return tier
	return ""

## Returns the id of the first card in the list with the given rarity and card class,
## or &"" if none is present.
func _first_card_matching(card_db: Node, rarity: Constants.Rarity, card_class: Constants.CardClass) -> StringName:
	var ids: Array[StringName] = _cards_matching(card_db, rarity, card_class)
	return ids[0] if not ids.is_empty() else &""

## Returns the id of the first card in the list with the given card class (any rarity),
## or &"" if none is present.
func _first_card_of_class(card_db: Node, card_class: Constants.CardClass) -> StringName:
	var ids: Array[StringName] = _cards_of_class(card_db, card_class)
	return ids[0] if not ids.is_empty() else &""

## Returns every distinct card id in the list with the given rarity and card class, in deck
## order with duplicate copies collapsed.
func _cards_matching(card_db: Node, rarity: Constants.Rarity, card_class: Constants.CardClass) -> Array[StringName]:
	var out: Array[StringName] = []
	for cid: StringName in card_ids:
		if cid in out:
			continue
		var card: CardDefinition = card_db.get_card(cid)
		if card == null:
			continue
		if card.rarity == rarity and card.card_class == card_class:
			out.append(cid)
	return out

## Returns every distinct card id in the list with the given card class (any rarity), in deck
## order with duplicate copies collapsed.
func _cards_of_class(card_db: Node, card_class: Constants.CardClass) -> Array[StringName]:
	var out: Array[StringName] = []
	for cid: StringName in card_ids:
		if cid in out:
			continue
		var card: CardDefinition = card_db.get_card(cid)
		if card == null:
			continue
		if card.card_class == card_class:
			out.append(cid)
	return out

## Returns the given card ids with duplicates collapsed, preserving first-seen order.
func _unique_card_ids(ids: Array[StringName]) -> Array[StringName]:
	var out: Array[StringName] = []
	for cid: StringName in ids:
		if cid not in out:
			out.append(cid)
	return out

# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------

## Validates the deck against a specific mode's rules.
## Returns {valid: bool, errors: Array[String]}.
## Checks: deck size, guild count, copy limits, Icon uniqueness, card ID validity.
func validate(mode: Constants.DeckMode, card_db: Node) -> Dictionary:
	var errors: Array[String] = []
	var rules: Dictionary = Constants.DECK_RULES.get(mode, {})

	# --- Deck size check ---
	var deck_size: int = card_ids.size()
	if rules.has("size"):
		var required_size: int = rules["size"]
		if deck_size != required_size:
			errors.append("Deck size %d does not match required %d for mode %s" % [deck_size, required_size, Constants.DeckMode.keys()[mode]])
	elif rules.has("size_options"):
		var size_options: Array = rules["size_options"]
		if deck_size not in size_options:
			errors.append("Deck size %d not in allowed sizes %s for mode %s" % [deck_size, str(size_options), Constants.DeckMode.keys()[mode]])

	# --- Resolve all cards and track counts ---
	var card_counts: Dictionary = {}  # StringName → int
	var guild_set: Dictionary = {}    # GuildFaction → bool
	var icon_counts: Dictionary = {}  # StringName → int (Icon IDs only)

	for cid: StringName in card_ids:
		var card: CardDefinition = card_db.get_card(cid)
		if card == null:
			errors.append("Card ID '%s' not found in CardDatabase" % cid)
			continue

		card_counts[cid] = card_counts.get(cid, 0) + 1
		guild_set[card.faction] = true

		if card.card_class == Constants.CardClass.ICON:
			icon_counts[cid] = icon_counts.get(cid, 0) + 1

	# --- Guild count check ---
	var max_guilds: int = rules.get("max_guilds", 6)
	if guild_set.size() > max_guilds:
		errors.append("Deck uses %d guilds, max allowed is %d for mode %s" % [guild_set.size(), max_guilds, Constants.DeckMode.keys()[mode]])

	# --- Copy count checks ---
	# DeckXL doubles every copy cap via the mode's "copy_multiplier" (RAINBOW resolves
	# it from deck size), so any two individually legal Standard decks can be combined.
	var copy_mult: int = int(rules.get("copy_multiplier", 1))
	var mult_by_size: Dictionary = rules.get("copy_multiplier_by_size", {})
	if mult_by_size.has(deck_size):
		copy_mult = int(mult_by_size[deck_size])
	for cid: StringName in card_counts:
		var card: CardDefinition = card_db.get_card(cid)
		if card == null:
			continue
		var count: int = card_counts[cid]
		# Minions cap far looser than gear/specials — the twenty minion slots are the deck's
		# chassis, not its toolbox. See Constants.MAX_COPIES_MINION.
		var cap_table: Dictionary = Constants.MAX_COPIES_MINION \
			if card.card_class == Constants.CardClass.MINION else Constants.MAX_COPIES
		var max_copies: int = cap_table.get(card.rarity, 1)
		max_copies *= copy_mult
		if count > max_copies:
			errors.append("Card '%s' (%s) has %d copies, max allowed is %d" % [cid, Constants.Rarity.keys()[card.rarity], count, max_copies])

	# --- Icon uniqueness: one per Standard-sized component of the deck ---
	for icon_id: StringName in icon_counts:
		if icon_counts[icon_id] > copy_mult:
			errors.append("Icon '%s' has %d copies, max allowed is %d" % [icon_id, icon_counts[icon_id], copy_mult])

	return {"valid": errors.is_empty(), "errors": errors}
