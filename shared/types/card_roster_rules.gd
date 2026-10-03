## Rules for distinct-card rosters shared by mini-game editors and their persistence owners.
extends RefCounted

var seasons: Array = [Constants.Season.S25]
var class_limits: Dictionary = {Constants.CardClass.ICON: 4}
var total_limit: int = 4
var require_owned: bool = true
var eligibility: Callable = Callable()

func accepts(card: CardDefinition) -> bool:
	return card != null and card.season in seasons and class_limits.has(int(card.card_class)) \
		and (not eligibility.is_valid() or bool(eligibility.call(card)))

func add_error(ids: Array, card: CardDefinition) -> String:
	if not accepts(card):
		return "This card is not supported by this roster."
	if card.id in ids:
		return "'%s' is already in your roster." % card.card_name
	if require_owned and not CardCollectionMgr.has_card(card.id):
		return "You do not own '%s'." % card.card_name
	if ids.size() >= total_limit:
		return "Your roster is full (%d cards)." % total_limit
	var count: int = 0
	for id: Variant in ids:
		var existing: CardDefinition = CardDatabase.get_card(StringName(str(id)))
		if existing != null and existing.card_class == card.card_class:
			count += 1
	if count >= int(class_limits.get(int(card.card_class), 0)):
		return "Your roster allows at most %d %s." % [class_limits[int(card.card_class)], class_label(int(card.card_class))]
	return ""

func normalize(ids: Array) -> Dictionary:
	var active: Array[StringName] = []
	var reserve: Array[StringName] = []
	var errors: Array[String] = []
	for raw: Variant in ids:
		var id := StringName(str(raw))
		if id == &"" or id in active or id in reserve:
			continue
		var card: CardDefinition = CardDatabase.get_card(id)
		var error: String = add_error(active, card)
		if error.is_empty():
			active.append(id)
		else:
			reserve.append(id)
			errors.append("%s: %s" % [id, error])
	return {"card_ids": active, "reserve_ids": reserve, "errors": errors}

func summary(ids: Array) -> String:
	var parts: PackedStringArray = []
	for card_class: int in class_limits:
		var count: int = 0
		for id: Variant in ids:
			var card: CardDefinition = CardDatabase.get_card(StringName(str(id)))
			if card != null and int(card.card_class) == card_class:
				count += 1
		parts.append("%s %d/%d" % [class_label(card_class), count, int(class_limits[card_class])])
	return " · ".join(parts)

func limit_description() -> String:
	var parts: PackedStringArray = []
	for card_class: int in class_limits:
		parts.append("%d %s" % [int(class_limits[card_class]), class_label(card_class)])
	return " and ".join(parts)

static func class_label(card_class: int) -> String:
	match card_class:
		Constants.CardClass.ICON: return "Icons"
		Constants.CardClass.SPECIAL: return "Specials"
		Constants.CardClass.MINION: return "Minions"
		Constants.CardClass.GEAR: return "Gear"
		_: return "cards"
