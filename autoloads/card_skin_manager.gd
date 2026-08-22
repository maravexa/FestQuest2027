## CardSkinMgr — owns card-art SKIN state: which skins the player has unlocked, and the active skin
## selected per card. Skins change ART ONLY — never stats, abilities, or economy.
##
## "Skin" is the player-facing and code-facing name for this feature. It used to be called a card art
## "variant" (with the skins themselves called "themes"), which collided with two unrelated systems:
## Godot's own `Variant` type, and UIThemeMgr's UI themes — which has its own `set_active_theme`.
## Reading a save written before the rename is still supported; see _load_from_disk.
##
## The set of skins and their on-disk art convention live in CardDatabase (DEFAULT_SKIN +
## SKIN_DISPLAY_NAMES). This manager is the persistent player-state layer on top of that: it gates
## which skins are selectable (unlock state) and remembers each card's chosen art.
##
## Persistence mirrors CurrencyMgr/CardCollectionMgr: an immediate per-profile disk write (independent
## of save slots) AND serialization into save slots via SaveManager.
extends Node

## Emitted when a card's active skin changes (so previews/board art can refresh).
signal active_skin_changed(card_id: StringName, skin: StringName)
## Emitted the first time a skin is unlocked.
@warning_ignore("unused_signal")
signal skin_unlocked(skin: StringName)

## Standalone per-profile persistence file name (resolved against the active profile directory).
const SKINS_FILE: String = "card_skins.json"
## Pre-rename file name, read once as a fallback so profiles created before the rename keep their
## per-card art. Never written — the next save migrates the profile to SKINS_FILE.
const LEGACY_SKINS_FILE: String = "card_variants.json"

## Set of unlocked skin StringNames (skin → true). The DEFAULT/base art is always available and is
## never stored here. Seeded with every registered skin on first run — until dedicated unlock sources
## (shop, datashards, achievements) are wired, every skin the game ships is considered unlocked so the
## shop preview's skin scroller can demonstrate the feature.
var _unlocked_skins: Dictionary = {}
## card_id (StringName) → active skin StringName. An absent entry (or DEFAULT) means the base art.
var _active_skin: Dictionary = {}

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	if _profile().has_profile():
		_load_from_disk()
	# Top up the unlocked set with any newly-registered skins (also seeds first run).
	_ensure_registered_unlocked()

## Reaches ProfileMgr through the scene tree rather than its global autoload identifier, to avoid a
## static inter-autoload dependency cycle (same rationale as CardCollectionMgr._profile).
func _profile() -> Node:
	return get_node("/root/ProfileMgr")

## Skins that are NOT auto-unlocked — they have a real acquisition source and must be won.
##
## Everything else is still blanket-unlocked (see _unlocked_skins) because no source is wired for it
## yet. A skin listed here is deliberately opted OUT of that placeholder, so adding an entry without
## also giving it a source makes it permanently unobtainable. Today: `conceptart` is paid out by the
## post-game slot machine, alongside the concept-art gallery collectables
## (StatsMgr.locked_collectables).
const EARNED_SKINS: Array[StringName] = [&"conceptart"]

## Marks every registered skin as unlocked if it isn't already (placeholder unlock policy — see
## _unlocked_skins), EXCEPT the ones with a real source. Saves once if anything changed.
func _ensure_registered_unlocked() -> void:
	var changed: bool = false
	for skin: StringName in CardDatabase.get_registered_skins():
		if skin in EARNED_SKINS:
			continue
		if not _unlocked_skins.get(skin, false):
			_unlocked_skins[skin] = true
			changed = true
	if changed:
		_save_to_disk()

# ---------------------------------------------------------------------------
# Unlock state
# ---------------------------------------------------------------------------

## True if the skin is selectable (DEFAULT is always unlocked).
func is_skin_unlocked(skin: StringName) -> bool:
	if skin == &"" or skin == CardDatabase.DEFAULT_SKIN:
		return true
	return _unlocked_skins.get(skin, false)

## Unlocks a skin for the player. No-op for DEFAULT or an already-unlocked skin.
func unlock_skin(skin: StringName) -> void:
	if skin == &"" or skin == CardDatabase.DEFAULT_SKIN:
		return
	if not _unlocked_skins.get(skin, false):
		_unlocked_skins[skin] = true
		_save_to_disk()
		skin_unlocked.emit(skin)

## All currently-unlocked (non-default) skins.
func get_unlocked_skins() -> Array[StringName]:
	var result: Array[StringName] = []
	for skin: StringName in _unlocked_skins.keys():
		if _unlocked_skins[skin]:
			result.append(skin)
	return result

# ---------------------------------------------------------------------------
# Per-card active skin
# ---------------------------------------------------------------------------

## The skins the shop scroller may cycle for a card: DEFAULT plus every skin that is BOTH unlocked
## AND has art for the card. Order follows CardDatabase's available-skins order.
func get_selectable_skins_for_card(card_id: StringName) -> Array[StringName]:
	var result: Array[StringName] = []
	for skin: StringName in CardDatabase.get_available_skins(card_id):
		if skin == CardDatabase.DEFAULT_SKIN or is_skin_unlocked(skin):
			result.append(skin)
	return result

## The active skin for a card. Falls back to DEFAULT when the stored skin is no longer unlocked or has
## lost its art (e.g. an art file or skin was removed), so callers never request dead art.
func get_active_skin(card_id: StringName) -> StringName:
	var skin: StringName = _active_skin.get(card_id, CardDatabase.DEFAULT_SKIN)
	if skin == CardDatabase.DEFAULT_SKIN:
		return CardDatabase.DEFAULT_SKIN
	if not is_skin_unlocked(skin) or not CardDatabase.card_has_skin_art(card_id, skin):
		return CardDatabase.DEFAULT_SKIN
	return skin

## Sets a card's active skin. A locked skin is ignored; DEFAULT clears the stored selection.
func set_active_skin(card_id: StringName, skin: StringName) -> void:
	var resolved: StringName = skin if skin != &"" else CardDatabase.DEFAULT_SKIN
	if resolved != CardDatabase.DEFAULT_SKIN and not is_skin_unlocked(resolved):
		return
	if resolved == CardDatabase.DEFAULT_SKIN:
		if not _active_skin.has(card_id):
			return
		_active_skin.erase(card_id)
	else:
		if _active_skin.get(card_id, CardDatabase.DEFAULT_SKIN) == resolved:
			return
		_active_skin[card_id] = resolved
	_save_to_disk()
	active_skin_changed.emit(card_id, resolved)

# ---------------------------------------------------------------------------
# Serialization (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	var active: Dictionary = {}
	for id: StringName in _active_skin.keys():
		active[str(id)] = str(_active_skin[id])
	var unlocked: Array = []
	for skin: StringName in _unlocked_skins.keys():
		if _unlocked_skins[skin]:
			unlocked.append(str(skin))
	return {"unlocked_skins": unlocked, "active_skin": active}

func deserialize(data: Dictionary) -> void:
	_apply_payload(data)
	_ensure_registered_unlocked()
	_save_to_disk()

## Reads either payload shape into memory. The `unlocked_themes`/`active_theme` keys are the
## pre-rename names and are accepted so a save slot or profile file written before the rename still
## restores its per-card art; the new keys win when both are present.
func _apply_payload(data: Dictionary) -> void:
	_unlocked_skins.clear()
	var unlocked: Array = data.get("unlocked_skins", data.get("unlocked_themes", []))
	for skin in unlocked:
		_unlocked_skins[StringName(skin)] = true
	_active_skin.clear()
	var active: Dictionary = data.get("active_skin", data.get("active_theme", {}))
	for key in active.keys():
		_active_skin[StringName(key)] = StringName(active[key])

# ---------------------------------------------------------------------------
# Standalone disk persistence (per-profile, independent of save slots)
# ---------------------------------------------------------------------------

## Re-pulls this profile's skins file, replacing whatever is in memory. Called by ProfileMgr when the
## active profile is refreshed or SWITCHED — without it, the outgoing profile's per-card skins would
## keep painting the incoming profile's cards (and be written into its file on the next edit).
## Discards in-memory state first so a profile with no skins file starts from the defaults rather than
## inheriting the previous profile's choices.
func reload_from_disk() -> void:
	_unlocked_skins.clear()
	_active_skin.clear()
	if _profile().has_profile():
		_load_from_disk()
	_ensure_registered_unlocked()

## Drops every skin choice for a brand-new profile. Mirrors the other managers'
## reset_for_new_profile; the registered skins are re-seeded as unlocked (the current unlock policy)
## and persisted into the new profile's directory.
func reset_for_new_profile() -> void:
	_unlocked_skins.clear()
	_active_skin.clear()
	_ensure_registered_unlocked()
	_save_to_disk()

func _save_to_disk() -> void:
	if not _profile().has_profile():
		return
	var path: String = _profile().get_profile_path(SKINS_FILE)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("CardSkinMgr: cannot write skins to profile dir")
		return
	file.store_string(JSON.stringify(serialize(), "\t"))
	file.close()

func _load_from_disk() -> void:
	var path: String = _profile().get_profile_path(SKINS_FILE)
	if not FileAccess.file_exists(path):
		# Profile predates the skins rename — fall back to the old file name once. Nothing writes it
		# again, so the next _save_to_disk leaves the profile on SKINS_FILE.
		path = _profile().get_profile_path(LEGACY_SKINS_FILE)
		if not FileAccess.file_exists(path):
			return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("CardSkinMgr: cannot read skins from profile dir")
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		_apply_payload(parsed)
