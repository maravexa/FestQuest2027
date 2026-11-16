## Mutable player-deck draft shared by the Deck Builder's Standard and XL UI.
##
## This object owns only an in-memory editing session. DeckMgr remains the persistence and active
## selection authority, DeckSaveWorkflow remains the validation/resource-construction policy, and
## roster and shipped-resource authoring use their separate workflows.
extends RefCounted

const DeckSaveWorkflow = preload("res://icons_tcg/scripts/editor/deck_save_workflow.gd")

var card_ids: Array[StringName] = []
var xl: bool = false
var loaded_name: StringName = &""
var campaign_difficulty: int = 0
var dirty: bool = false
var _content_dirty: bool = false
var profile_id: String = ""
var valid: bool = true
var last_save_error: Error = OK

func bind_profile(id: String) -> void:
	profile_id = id
	valid = not id.is_empty()

func invalidate() -> void:
	valid = false

func set_deck_name(deck_name: String) -> void:
	dirty = _content_dirty or StringName(deck_name.strip_edges()) != loaded_name

func set_format(enabled: bool) -> bool:
	if xl == enabled:
		return false
	xl = enabled
	_content_dirty = true
	dirty = true
	return true

func replace(ids: Array[StringName], mark_dirty: bool = true) -> void:
	card_ids = ids.duplicate()
	_content_dirty = mark_dirty
	dirty = mark_dirty
	if mark_dirty:
		loaded_name = &""
		campaign_difficulty = 0

func load_deck(deck: DeckDefinition) -> void:
	if deck == null:
		return
	if deck.card_ids.size() > DeckSaveWorkflow.DECK_SIZE:
		xl = true
	card_ids = deck.card_ids.duplicate()
	loaded_name = StringName(deck.deck_name)
	campaign_difficulty = deck.campaign_difficulty
	_content_dirty = false
	dirty = false

func append_ids(ids: Array[StringName]) -> void:
	if ids.is_empty():
		return
	card_ids.append_array(ids)
	_content_dirty = true
	dirty = true

func add_card(card_id: StringName) -> void:
	card_ids.append(card_id)
	_content_dirty = true
	dirty = true

func remove_one(card_id: StringName) -> bool:
	var index: int = card_ids.find(card_id)
	if index < 0:
		return false
	card_ids.remove_at(index)
	_content_dirty = true
	dirty = true
	return true

func clear() -> bool:
	if card_ids.is_empty():
		return false
	card_ids.clear()
	_content_dirty = true
	dirty = true
	return true

func blockers(deck_name: String, card_db: Node, owned_count: Callable) -> Array[String]:
	return DeckSaveWorkflow.blockers(deck_name, card_ids, xl, card_db, owned_count)

func build_deck(deck_name: String, portrait: StringName = &"") -> DeckDefinition:
	return DeckSaveWorkflow.build_deck(deck_name, card_ids, portrait, campaign_difficulty)

## Commits the current player draft through DeckMgr's format-specific API. The manager retains
## persistence/schema authority; the session owns choosing the route and advancing draft identity.
func save(deck_name: String, portrait: StringName, deck_mgr: Node,
		current_profile_id: String) -> DeckDefinition:
	last_save_error = OK
	if not valid or profile_id.is_empty() or current_profile_id != profile_id:
		last_save_error = ERR_BUSY
		return null
	var deck: DeckDefinition = build_deck(deck_name, portrait)
	var result: Variant
	if xl:
		result = deck_mgr.save_xl_deck(deck)
	else:
		result = deck_mgr.save_deck(deck)
	if not result is int or int(result) != OK:
		last_save_error = int(result) if result is int else ERR_INVALID_DATA
		_content_dirty = true
		dirty = true
		return null
	mark_saved(StringName(deck.deck_name))
	return deck

func mark_saved(deck_name: StringName) -> void:
	loaded_name = deck_name
	_content_dirty = false
	dirty = false
