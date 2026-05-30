## SaveManager — serializes and restores the full game state across all managers.
## Uses FileAccess + JSON. Can be upgraded to binary format later.
extends Node

const SAVE_DIR: String = "user://saves/"
const SAVE_VERSION: int = 3
const THUMB_WIDTH: int = 384
const THUMB_HEIGHT: int = 216

## Cached viewport thumbnail captured when CyberGIRL opens.
var _cached_thumbnail: Image = null

## DataShardManager — companion object, owned here and ticked in _process.
## Not a separate autoload. Access via SaveManager.datashard.
var datashard: DataShardManager = DataShardManager.new()

## WikiDatabase — companion object that loads and queries WikiArticle resources.
## Not a separate autoload. Access via SaveManager.wiki_db.
var wiki_db: WikiDatabase = WikiDatabase.new()

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	wiki_db.load_all()
	if Constants.LORE_FULL_UNLOCK_DEBUG:
		for shard_id: String in Constants.DEBUG_ENCRYPTED_INVENTORY:
			if shard_id not in datashard.encrypted_inventory:
				datashard.encrypted_inventory.append(shard_id)


func _process(delta: float) -> void:
	datashard._tick(delta)


# ---------------------------------------------------------------------------
# DataShard decrypt level accessors (thin wrappers over the companion)
# ---------------------------------------------------------------------------

func get_cybergirl_decrypt_level() -> int:
	return datashard.get_cybergirl_decrypt_level()


func set_cybergirl_decrypt_level(level: int) -> void:
	datashard.set_cybergirl_decrypt_level(level)


# ---------------------------------------------------------------------------
# Wiki article accessors
# ---------------------------------------------------------------------------

## Article IDs that are unlocked at game start, regardless of shard progress.
const DEFAULT_UNLOCKED_ARTICLES: Array[String] = ["game_overview"]


## Returns true if the given article_id is accessible to the player.
## When WIKI_FULL_UNLOCK_DEBUG is true, always returns true.
func is_wiki_article_unlocked(article_id: String) -> bool:
	if Constants.WIKI_FULL_UNLOCK_DEBUG:
		return true
	if article_id in DEFAULT_UNLOCKED_ARTICLES:
		return true
	return article_id in datashard.unlocked_wiki_articles


## Returns the list of article_ids that have been explicitly unlocked via shard decryption.
## Does not include DEFAULT_UNLOCKED_ARTICLES; callers should check is_wiki_article_unlocked().
func get_unlocked_wiki_articles() -> Array[String]:
	return datashard.unlocked_wiki_articles.duplicate()


## Directly unlocks a wiki article by id (e.g. for dev/debug purposes).
## Has no effect if the article is already unlocked.
func unlock_wiki_article(article_id: String) -> void:
	if article_id not in datashard.unlocked_wiki_articles:
		datashard.unlocked_wiki_articles.append(article_id)
		datashard.wiki_article_unlocked.emit(article_id)

# ---------------------------------------------------------------------------
# Path helpers
# ---------------------------------------------------------------------------

func get_save_path(slot: int) -> String:
	return SAVE_DIR + "slot_%d.save" % slot


func get_thumb_path(slot: int) -> String:
	return SAVE_DIR + "slot_%d_thumb.png" % slot


## Returns true if a save file exists for the given slot.
func has_save(slot: int) -> bool:
	return FileAccess.file_exists(get_save_path(slot))


## Maps a slot index to the FF27SaveManager string slot name.
func get_ff27_slot_name(slot: int) -> String:
	if slot == 0:
		return "autosave"
	return "manual_%d" % slot

# ---------------------------------------------------------------------------
# Thumbnail
# ---------------------------------------------------------------------------

## Stores a viewport image to use as thumbnail for the next save.
func set_cached_thumbnail(img: Image) -> void:
	_cached_thumbnail = img


## Writes the cached thumbnail to disk for the given slot.
## Returns the saved path or "" on failure.
func _save_thumbnail(slot: int) -> String:
	if _cached_thumbnail == null:
		return ""
	var path: String = get_thumb_path(slot)
	var err: int = _cached_thumbnail.save_png(path)
	if err != OK:
		push_warning("SaveManager: failed to save thumbnail for slot %d" % slot)
		return ""
	return path

# ---------------------------------------------------------------------------
# Metadata
# ---------------------------------------------------------------------------

## Reads only the metadata section from a slot without loading full game state.
## Returns an empty Dictionary if the slot has no save or no metadata.
func get_slot_metadata(slot: int) -> Dictionary:
	if not has_save(slot):
		return {}
	var file: FileAccess = FileAccess.open(get_save_path(slot), FileAccess.READ)
	if file == null:
		return {}
	var json_string: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(json_string)
	if parsed == null or not parsed is Dictionary:
		return {}
	var data: Dictionary = parsed as Dictionary
	if data.has("metadata"):
		return data["metadata"]
	# Legacy save — build minimal metadata from top-level fields.
	return {
		"slot_index": slot,
		"is_auto": slot == 0,
		"timestamp": data.get("timestamp", ""),
		"playtime_seconds": 0,
		"active_layer": "unknown",
		"screenshot_path": "",
	}


## Detects which layer the player was using before opening CyberGIRL.
func _detect_active_layer() -> String:
	if GameLayerMgr.layer_stack.size() > 0:
		var top_path: String = GameLayerMgr.layer_stack.back().get("scene_path", "")
		if "icons_tcg" in top_path:
			return "icons_tcg"
		if "festquest" in top_path:
			return "festquest"
	return "ff27"


## Returns FF27 play time in seconds, or 0 if FF27SaveManager is unavailable.
func _get_playtime_seconds() -> int:
	var ff27: Node = get_node_or_null("/root/FF27SaveManager")
	if ff27 != null and "_play_time" in ff27:
		return int(ff27._play_time)
	return 0

# ---------------------------------------------------------------------------
# Save
# ---------------------------------------------------------------------------

## Serializes all manager state and writes to the given slot.
## Returns true on success.
## Note: GameLayerMgr layer stack is NOT saved — on load the player always starts fresh
## with the CyberGIRL closed. Only decryption_level persists.
func save_game(slot: int) -> bool:
	var thumb_path: String = _save_thumbnail(slot)
	var ts: String = Time.get_datetime_string_from_system()
	var data: Dictionary = {
		"version": SAVE_VERSION,
		"timestamp": ts,
		"metadata": {
			"slot_index": slot,
			"is_auto": slot == 0,
			"timestamp": ts,
			"playtime_seconds": _get_playtime_seconds(),
			"active_layer": _detect_active_layer(),
			"screenshot_path": thumb_path,
		},
		"card_collection": CardCollectionMgr.serialize(),
		"deck_mgr": DeckMgr.serialize(),
		"currency": CurrencyMgr.serialize(),
		"stats": StatsMgr.serialize(),
		"tournament": TournamentMgr.serialize(),
		"game_layer_mgr": GameLayerMgr.get_save_data(),
		"shop_manager": ShopManager.serialize(),
		"festquest": _serialize_festquest(),
		"datashard": datashard.serialize(),
		# Stub keys for future systems (0.3.0+)
		"character_identity": {},
		"compute_ram": {},
		"minigame_unlocks": {},
	}
	# Collect per-plugin save data via SaveOrchestrator (plugin_api pattern).
	var orch: Node = get_node_or_null("/root/SaveOrchestrator")
	if orch != null:
		data["plugins"] = orch.extract_all()

	var json_string: String = JSON.stringify(data, "\t")
	var file: FileAccess = FileAccess.open(get_save_path(slot), FileAccess.WRITE)
	if file == null:
		push_warning("SaveManager.save_game: failed to open '%s' for writing" % get_save_path(slot))
		return false
	file.store_string(json_string)
	file.close()
	return true

# ---------------------------------------------------------------------------
# Load
# ---------------------------------------------------------------------------

## Loads the save file for the given slot and restores all manager state.
## Returns true on success.
func load_game(slot: int) -> bool:
	if not has_save(slot):
		push_warning("SaveManager.load_game: no save in slot %d" % slot)
		return false
	var file: FileAccess = FileAccess.open(get_save_path(slot), FileAccess.READ)
	if file == null:
		push_warning("SaveManager.load_game: failed to open '%s' for reading" % get_save_path(slot))
		return false
	var json_string: String = file.get_as_text()
	file.close()
	var parsed = JSON.parse_string(json_string)
	if parsed == null or not parsed is Dictionary:
		push_warning("SaveManager.load_game: invalid JSON in slot %d" % slot)
		return false
	var data: Dictionary = parsed as Dictionary

	# Migrate v1 saves to v2 layout.
	var version: int = data.get("version", 1)
	if version < SAVE_VERSION:
		data = _migrate(data, version)

	if data.has("card_collection"):
		CardCollectionMgr.deserialize(data["card_collection"])
	if data.has("deck_mgr"):
		DeckMgr.deserialize(data["deck_mgr"])
	elif data.get("card_collection", {}).has("player_decks"):
		# v1 migration: decks were embedded in card_collection
		DeckMgr.deserialize({"player_decks": data["card_collection"]["player_decks"]})
	if data.has("currency"):
		CurrencyMgr.deserialize(data["currency"])
	if data.has("stats"):
		StatsMgr.deserialize(data["stats"])
	if data.has("tournament"):
		TournamentMgr.deserialize(data["tournament"])
	if data.has("game_layer_mgr"):
		GameLayerMgr.load_save_data(data["game_layer_mgr"])
	if data.has("shop_manager"):
		ShopManager.deserialize(data["shop_manager"])
	var icons_save_mgr: Node = get_node_or_null("/root/IconsSaveManager")
	if icons_save_mgr != null and data.has("icons_tcg"):
		icons_save_mgr.deserialize(data["icons_tcg"])
	# FestQuest state is restored when the FestQuest layer is pushed;
	# store it so the layer context can read it on setup().
	if data.has("festquest"):
		_festquest_save_data = data["festquest"]
	if data.has("datashard"):
		datashard.deserialize(data["datashard"])

	# Restore per-plugin save data via SaveOrchestrator (plugin_api pattern).
	var orch: Node = get_node_or_null("/root/SaveOrchestrator")
	if orch != null:
		orch.restore_all(data.get("plugins", {}))

	return true

# ---------------------------------------------------------------------------
# Save file migration
# ---------------------------------------------------------------------------

## Migrates older save data to the current version layout.
func _migrate(data: Dictionary, from_version: int) -> Dictionary:
	if from_version == 1:
		# v1 → v2: bracket_progress key renamed to tournament.
		if data.has("bracket_progress") and not data.has("tournament"):
			data["tournament"] = data["bracket_progress"]
			data.erase("bracket_progress")
		# v1 → v2: deck_mgr split from card_collection.
		# Handled during load via the elif branch above.
		data["version"] = 2
	# v2 → v3: Move plugin saves under "plugins" namespace.
	if data.get("version", 1) < 3:
		var plugins: Dictionary = {}
		# Migrate any existing "minigames" entries (plugin API PR format) to v3 format.
		# "minigames" used save_version/payload keys; v3 uses version/data.
		if data.has("minigames"):
			for game_id: String in data["minigames"]:
				var entry: Dictionary = data["minigames"][game_id]
				plugins[game_id] = {
					"version": entry.get("save_version", 1),
					"data": entry.get("payload", {}),
				}
			data.erase("minigames")
		# Migrate legacy icons_tcg top-level key → plugins/icons_and_minions.
		# Skip if already present from the minigames migration above.
		if data.has("icons_tcg"):
			if not plugins.has("icons_and_minions"):
				plugins["icons_and_minions"] = {
					"version": 1,
					"data": data["icons_tcg"],
				}
			data.erase("icons_tcg")
		data["plugins"] = plugins
		data["version"] = 3
		push_warning("SaveManager: Migrated save v2 → v3 (plugin namespace)")
	return data

# ---------------------------------------------------------------------------
# FestQuest state
# ---------------------------------------------------------------------------

## Cached FestQuest save data — stored here so it can be passed to FestQuestManager
## via context when the layer is pushed.
var _festquest_save_data: Dictionary = {}

## Serializes the active FestQuest layer state if one is found.
func _serialize_festquest() -> Dictionary:
	var active: Node = GameLayerMgr.get_active_layer()
	if active != null and active.has_method("get_save_data"):
		var save_data: Dictionary = active.get_save_data()
		# Also save party runtime state for consistency
		if active.has_method("get_party_members"):
			var party_state: Array = []
			for member: JRPGPartyMember in active.get_party_members():
				party_state.append({
					"member_id": str(member.member_id),
					"current_hp": member.current_hp,
					"current_mp": member.current_mp,
				})
			save_data["party_state"] = party_state
		return save_data
	# Fall back to cached data if FestQuest is not active
	return _festquest_save_data

## Returns the cached FestQuest save data for use in layer context.
func get_festquest_save_data() -> Dictionary:
	return _festquest_save_data
