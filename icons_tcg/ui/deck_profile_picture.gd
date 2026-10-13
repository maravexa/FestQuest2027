## Resolves the picture and faction used by every shared deck-selection surface.
## Detached catalogues attach their already-resolved texture/faction to the display deck; core
## decks continue through DeckMgr and CardDatabase. This keeps grids and equipped-deck squares on
## one presentation path without registering mod cards in the core catalogue.
class_name DeckProfilePicture
extends RefCounted

const TEXTURE_META: StringName = &"deck_profile_texture"
const GUILD_META: StringName = &"deck_profile_guild"


static func configure(deck: DeckDefinition, texture: Texture2D, guild: int) -> DeckDefinition:
	if deck == null:
		return deck
	deck.set_meta(TEXTURE_META, texture)
	deck.set_meta(GUILD_META, guild)
	return deck


static func card_id(deck: DeckDefinition, xl: bool = false) -> StringName:
	if deck == null:
		return &""
	# Detached catalogues cannot validate their identities through CardDatabase. Their adapter has
	# already constrained the choice to this display deck, so preserve it directly.
	if bool(deck.get_meta("use_local_portrait", false)):
		if deck.profile_card_id != &"" and deck.profile_card_id in deck.card_ids:
			return deck.profile_card_id
		return deck.card_ids[0] if not deck.card_ids.is_empty() else &""
	return DeckMgr.resolve_profile_card_id(deck, xl)


static func texture(deck: DeckDefinition, xl: bool = false) -> Texture2D:
	if deck == null:
		return null
	var supplied: Variant = deck.get_meta(TEXTURE_META) if deck.has_meta(TEXTURE_META) else null
	if supplied is Texture2D:
		return supplied
	var id: StringName = card_id(deck, xl)
	return CardDatabase.get_card_texture(id) if id != &"" else null


static func guild(deck: DeckDefinition) -> int:
	if deck != null and deck.has_meta(GUILD_META):
		return int(deck.get_meta(GUILD_META))
	return MultiplayerSession.deck_guild_of(deck)
