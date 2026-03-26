## DataShardManager — companion to SaveManager, NOT a separate autoload.
## Instantiated and owned by SaveManager. Ticked via SaveManager._process().
## Manages the decrypt queue, real-time progress, and lore archive state.
##
## Decryptability is computed live from SaveManager.get_cybergirl_decrypt_level().
## The level gate is checked at QUEUE time, never at completion time.
class_name DataShardManager
extends RefCounted

signal decrypt_completed(lore_shard_id: String)
signal decrypt_progress(shard_id: String, pct: float)
signal set_completed(set_id: String)
signal queue_changed()
signal wiki_article_unlocked(article_id: String)

## Duration in seconds for one shard to decrypt (3s for testing, bump to 5–10 for release).
const DECRYPT_DURATION_SEC := 3.0

## Runtime state — persisted via SaveManager serialize/deserialize.
var encrypted_inventory: Array[String] = []   # shard_ids owned, not yet queued/decrypted
var decrypted_lore: Array[String] = []        # lore_shard_ids unlocked
var decrypt_queue: Array[String] = []         # ordered queue of shard_ids
var active_decrypt_shard: String = ""         # shard_id currently decrypting, "" if none
var active_decrypt_elapsed: float = 0.0       # seconds elapsed on active shard
var completed_sets: Array[String] = []        # set_ids fully collected
var cybergirl_decrypt_level: int = 1          # player progression value
var unlocked_wiki_articles: Array[String] = [] # article_ids whose wiki page is accessible

# ---------------------------------------------------------------------------
# Accessors
# ---------------------------------------------------------------------------

func get_cybergirl_decrypt_level() -> int:
	return cybergirl_decrypt_level


func set_cybergirl_decrypt_level(level: int) -> void:
	cybergirl_decrypt_level = level


# ---------------------------------------------------------------------------
# Tick — called by SaveManager._process(delta)
# ---------------------------------------------------------------------------

func _tick(delta: float) -> void:
	if active_decrypt_shard == "":
		return
	active_decrypt_elapsed += delta
	var pct: float = clampf(active_decrypt_elapsed / DECRYPT_DURATION_SEC, 0.0, 1.0)
	decrypt_progress.emit(active_decrypt_shard, pct)
	if active_decrypt_elapsed >= DECRYPT_DURATION_SEC:
		_complete_decrypt(active_decrypt_shard)


# ---------------------------------------------------------------------------
# Queue management
# ---------------------------------------------------------------------------

## Attempts to queue shard_id for decryption.
## Returns false if the decrypt level gate blocks it, or if already queued/active.
## The gate is checked HERE — never rechecked at completion.
func queue_shard(shard_id: String) -> bool:
	var shard: EncryptedShard = _get_encrypted_shard(shard_id)
	if shard == null:
		push_warning("DataShardManager.queue_shard: unknown shard_id '%s'" % shard_id)
		return false
	if not can_decrypt(shard):
		return false
	if shard_id in decrypt_queue or shard_id == active_decrypt_shard:
		return false
	decrypt_queue.append(shard_id)
	if active_decrypt_shard == "":
		_advance_queue()
	queue_changed.emit()
	return true


## Returns true if the player's current decrypt level is sufficient for this shard's rarity.
func can_decrypt(shard: EncryptedShard) -> bool:
	return cybergirl_decrypt_level >= _rarity_to_min_level(shard.rarity)


# ---------------------------------------------------------------------------
# Internal decrypt flow
# ---------------------------------------------------------------------------

func _complete_decrypt(shard_id: String) -> void:
	var shard: EncryptedShard = _get_encrypted_shard(shard_id)
	if shard == null:
		push_warning("DataShardManager._complete_decrypt: shard '%s' not found in inventory" % shard_id)
		active_decrypt_shard = ""
		active_decrypt_elapsed = 0.0
		_advance_queue()
		return
	encrypted_inventory.erase(shard_id)
	decrypted_lore.append(shard.lore_shard_id)
	active_decrypt_shard = ""
	active_decrypt_elapsed = 0.0
	decrypt_completed.emit(shard.lore_shard_id)
	_check_set_completion(shard.set_id)
	# Unlock the wiki article whose article_id matches this shard's set_id by convention.
	if shard.set_id not in unlocked_wiki_articles:
		unlocked_wiki_articles.append(shard.set_id)
		wiki_article_unlocked.emit(shard.set_id)
	_advance_queue()


func _advance_queue() -> void:
	if decrypt_queue.is_empty():
		queue_changed.emit()
		return
	active_decrypt_shard = decrypt_queue.pop_front()
	active_decrypt_elapsed = 0.0
	queue_changed.emit()


func _check_set_completion(set_id: String) -> void:
	var lore_set: LoreSet = _get_lore_set(set_id)
	if lore_set == null:
		return
	var all_unlocked: bool = lore_set.shard_ids.all(
		func(id: String) -> bool: return id in decrypted_lore
	)
	if all_unlocked and set_id not in completed_sets:
		completed_sets.append(set_id)
		set_completed.emit(set_id)


# ---------------------------------------------------------------------------
# Rarity → minimum decrypt level
# Existing Rarity enum: COMMON=0, ODD=1, RARE=2, EXOTIC=3
# ---------------------------------------------------------------------------

func _rarity_to_min_level(rarity: Constants.Rarity) -> int:
	match rarity:
		Constants.Rarity.COMMON: return 1
		Constants.Rarity.ODD:    return 2
		Constants.Rarity.RARE:   return 3
		Constants.Rarity.EXOTIC: return 4
	return 99


# ---------------------------------------------------------------------------
# Garble — deterministic MD5-based display for locked content
# ---------------------------------------------------------------------------

## Returns a garbled display string derived from the plaintext.
## Used for locked shard names and locked thread entries.
static func garble(plaintext: String) -> String:
	var h: String = plaintext.md5_text()
	return h.substr(0, 8).to_upper() + "-" + h.substr(8, 8).to_upper()


# ---------------------------------------------------------------------------
# Resource lookups — resolved from the generated .tres files at runtime
# ---------------------------------------------------------------------------

func _get_encrypted_shard(shard_id: String) -> EncryptedShard:
	# Look for the shard in the encrypted inventory list.
	# EncryptedShard .tres files live in res://shared/data/shards/encrypted/
	var path: String = "res://shared/data/shards/encrypted/%s.tres" % shard_id
	if ResourceLoader.exists(path):
		return load(path) as EncryptedShard
	# Fallback: scan the generic shards directory for matching shard_id.
	var generic_path: String = "res://shared/data/shards/%s.tres" % shard_id
	if ResourceLoader.exists(generic_path):
		return load(generic_path) as EncryptedShard
	return null


func _get_lore_set(set_id: String) -> LoreSet:
	var path: String = "res://shared/data/lore/sets/%s.tres" % set_id
	if ResourceLoader.exists(path):
		return load(path) as LoreSet
	return null


# ---------------------------------------------------------------------------
# Serialization (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	return {
		"encrypted_inventory":      encrypted_inventory,
		"decrypted_lore":           decrypted_lore,
		"decrypt_queue":            decrypt_queue,
		"active_decrypt_shard":     active_decrypt_shard,
		"active_decrypt_elapsed":   active_decrypt_elapsed,
		"completed_sets":           completed_sets,
		"cybergirl_decrypt_level":  cybergirl_decrypt_level,
		"unlocked_wiki_articles":   unlocked_wiki_articles,
	}


func deserialize(data: Dictionary) -> void:
	encrypted_inventory      = _str_array(data.get("encrypted_inventory", []))
	decrypted_lore           = _str_array(data.get("decrypted_lore", []))
	decrypt_queue            = _str_array(data.get("decrypt_queue", []))
	active_decrypt_shard     = str(data.get("active_decrypt_shard", ""))
	active_decrypt_elapsed   = float(data.get("active_decrypt_elapsed", 0.0))
	completed_sets           = _str_array(data.get("completed_sets", []))
	cybergirl_decrypt_level  = int(data.get("cybergirl_decrypt_level", 1))
	unlocked_wiki_articles   = _str_array(data.get("unlocked_wiki_articles", []))
	# If a shard was mid-decrypt when saved, resume the queue from where it left off.
	if active_decrypt_shard != "" and active_decrypt_elapsed >= DECRYPT_DURATION_SEC:
		_complete_decrypt(active_decrypt_shard)


func _str_array(raw: Variant) -> Array[String]:
	var result: Array[String] = []
	if raw is Array:
		for item: Variant in raw:
			result.append(str(item))
	return result
