## DatashardOpener — resolves and distributes contents when a datashard is opened.
## Called from the CyberGIRL menu. Routes items to appropriate managers.
class_name DatashardOpener
extends Node

signal shard_opened(contents: DatashardContents)

## Opens a datashard, resolves its contents, and routes items to managers.
## Returns the DatashardContents resource.
func open_shard(shard: Datashard) -> DatashardContents:
	if not shard.can_open(GameLayerMgr.get_decryption_level()):
		push_warning("DatashardOpener: cannot open shard of rarity %d at decryption level %d" % [
			shard.rarity, GameLayerMgr.get_decryption_level()])
		return null

	var contents: DatashardContents = DatashardContents.new()

	# Resolve card if flagged at drop time
	if shard.contains_card and shard.card_creature_tag != &"":
		var pool: Array[CardDefinition] = CardDatabase.get_cards_by_creature(shard.card_creature_tag)
		# Filter by valid seasons
		var filtered: Array[CardDefinition] = []
		for c: CardDefinition in pool:
			if c.matches_season_filter(shard.card_seasons):
				filtered.append(c)
		if not filtered.is_empty():
			contents.card = LootRoller.roll_card_from_pool(filtered, {})

	# Route card to collection
	if contents.card != null:
		CardCollectionMgr.add_card(contents.card.id, "datashard")

	# Route credits (placeholder amount based on rarity)
	var base_credits: int = [0, 50, 150, 400][shard.rarity]
	if base_credits > 0:
		contents.credits = base_credits + randi() % (base_credits / 2 + 1)
		CurrencyMgr.add_credits(contents.credits, "Datashard reward", "ff27")

	# Resolve code snippets (the cyber-loot that replaced pre-made hacks). Gated by shard
	# rarity: a shard only yields snippets of its rarity or lower (invariant #9 — rarity
	# gates power). Routed to ScriptForge for compiling into Scripts.
	contents.code_snippet_ids = _roll_snippets(shard, contents.card != null)
	for snippet_id: StringName in contents.code_snippet_ids:
		ScriptForge.add_snippet(snippet_id, 1)

	DatashardInventory.remove_shard(shard)
	shard_opened.emit(contents)
	return contents


## Rolls the code-snippet portion of a shard's loot. Picks uniformly from snippets whose
## rarity is ≤ the shard's rarity. Count fills the shard's remaining item slots after any
## card. Resolved at open time (the specific snippets are not sealed at drop time).
func _roll_snippets(shard: Datashard, has_card: bool) -> Array[StringName]:
	var rolled: Array[StringName] = []
	var count: int = maxi(0, shard.item_count - (1 if has_card else 0))
	if count <= 0:
		return rolled
	var pool: Array[CodeSnippet] = []
	for snip: CodeSnippet in SnippetDatabase.get_all():
		if int(snip.rarity) <= int(shard.rarity):
			pool.append(snip)
	if pool.is_empty():
		return rolled
	for _i: int in count:
		rolled.append(pool[randi() % pool.size()].snippet_id)
	return rolled
