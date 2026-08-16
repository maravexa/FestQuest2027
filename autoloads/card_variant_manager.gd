## CardVariantMgr — owns card-art VARIANT state: which art themes the player has unlocked, and the
## active theme selected per card. Variants change ART ONLY — never stats, abilities, or economy.
##
## The set of themes and their on-disk art convention live in CardDatabase (DEFAULT_ART_THEME +
## ART_THEME_DISPLAY_NAMES). This manager is the persistent player-state layer on top of that: it
## gates which themes are selectable (unlock state) and remembers each card's chosen art.
##
## Persistence mirrors CurrencyMgr/CardCollectionMgr: an immediate per-profile disk write (independent
## of save slots) AND serialization into save slots via SaveManager.
extends Node

## Emitted when a card's active art theme changes (so previews/board art can refresh).
signal active_theme_changed(card_id: StringName, theme: StringName)
## Emitted the first time a theme is unlocked.
@warning_ignore("unused_signal")
signal theme_unlocked(theme: StringName)

## Standalone per-profile persistence file name (resolved against the active profile directory).
const VARIANTS_FILE: String = "card_variants.json"

## Set of unlocked theme StringNames (theme → true). The DEFAULT/base art is always available and is
## never stored here. Seeded with every registered theme on first run — until dedicated unlock sources
## (shop, datashards, achievements) are wired, every themed art the game ships is considered unlocked
## so the shop preview's theme scroller can demonstrate the feature.
var _unlocked_themes: Dictionary = {}
## card_id (StringName) → active theme StringName. An absent entry (or DEFAULT) means the base art.
var _active_theme: Dictionary = {}

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	if _profile().has_profile():
		_load_from_disk()
	# Top up the unlocked set with any newly-registered themes (also seeds first run).
	_ensure_registered_unlocked()

## Reaches ProfileMgr through the scene tree rather than its global autoload identifier, to avoid a
## static inter-autoload dependency cycle (same rationale as CardCollectionMgr._profile).
func _profile() -> Node:
	return get_node("/root/ProfileMgr")

## Marks every registered theme as unlocked if it isn't already (placeholder unlock policy — see
## _unlocked_themes). Saves once if anything changed.
func _ensure_registered_unlocked() -> void:
	var changed: bool = false
	for theme: StringName in CardDatabase.get_registered_art_themes():
		if not _unlocked_themes.get(theme, false):
			_unlocked_themes[theme] = true
			changed = true
	if changed:
		_save_to_disk()

# ---------------------------------------------------------------------------
# Unlock state
# ---------------------------------------------------------------------------

## True if the theme is selectable (DEFAULT is always unlocked).
func is_theme_unlocked(theme: StringName) -> bool:
	if theme == &"" or theme == CardDatabase.DEFAULT_ART_THEME:
		return true
	return _unlocked_themes.get(theme, false)

## Unlocks a theme for the player. No-op for DEFAULT or an already-unlocked theme.
func unlock_theme(theme: StringName) -> void:
	if theme == &"" or theme == CardDatabase.DEFAULT_ART_THEME:
		return
	if not _unlocked_themes.get(theme, false):
		_unlocked_themes[theme] = true
		_save_to_disk()
		theme_unlocked.emit(theme)

## All currently-unlocked (non-default) themes.
func get_unlocked_themes() -> Array[StringName]:
	var result: Array[StringName] = []
	for theme: StringName in _unlocked_themes.keys():
		if _unlocked_themes[theme]:
			result.append(theme)
	return result

# ---------------------------------------------------------------------------
# Per-card active theme
# ---------------------------------------------------------------------------

## The themes the shop scroller may cycle for a card: DEFAULT plus every theme that is BOTH unlocked
## AND has art for the card. Order follows CardDatabase's available-themes order.
func get_selectable_themes_for_card(card_id: StringName) -> Array[StringName]:
	var result: Array[StringName] = []
	for theme: StringName in CardDatabase.get_available_art_themes(card_id):
		if theme == CardDatabase.DEFAULT_ART_THEME or is_theme_unlocked(theme):
			result.append(theme)
	return result

## The active art theme for a card. Falls back to DEFAULT when the stored theme is no longer unlocked
## or has lost its art (e.g. an art file or theme was removed), so callers never request dead art.
func get_active_theme(card_id: StringName) -> StringName:
	var theme: StringName = _active_theme.get(card_id, CardDatabase.DEFAULT_ART_THEME)
	if theme == CardDatabase.DEFAULT_ART_THEME:
		return CardDatabase.DEFAULT_ART_THEME
	if not is_theme_unlocked(theme) or not CardDatabase.card_has_theme_art(card_id, theme):
		return CardDatabase.DEFAULT_ART_THEME
	return theme

## Sets a card's active art theme. A locked theme is ignored; DEFAULT clears the stored selection.
func set_active_theme(card_id: StringName, theme: StringName) -> void:
	var resolved: StringName = theme if theme != &"" else CardDatabase.DEFAULT_ART_THEME
	if resolved != CardDatabase.DEFAULT_ART_THEME and not is_theme_unlocked(resolved):
		return
	if resolved == CardDatabase.DEFAULT_ART_THEME:
		if not _active_theme.has(card_id):
			return
		_active_theme.erase(card_id)
	else:
		if _active_theme.get(card_id, CardDatabase.DEFAULT_ART_THEME) == resolved:
			return
		_active_theme[card_id] = resolved
	_save_to_disk()
	active_theme_changed.emit(card_id, resolved)

# ---------------------------------------------------------------------------
# Serialization (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	var active: Dictionary = {}
	for id: StringName in _active_theme.keys():
		active[str(id)] = str(_active_theme[id])
	var unlocked: Array = []
	for theme: StringName in _unlocked_themes.keys():
		if _unlocked_themes[theme]:
			unlocked.append(str(theme))
	return {"unlocked_themes": unlocked, "active_theme": active}

func deserialize(data: Dictionary) -> void:
	_unlocked_themes.clear()
	for theme in data.get("unlocked_themes", []):
		_unlocked_themes[StringName(theme)] = true
	_active_theme.clear()
	var active: Dictionary = data.get("active_theme", {})
	for key in active.keys():
		_active_theme[StringName(key)] = StringName(active[key])
	_ensure_registered_unlocked()
	_save_to_disk()

# ---------------------------------------------------------------------------
# Standalone disk persistence (per-profile, independent of save slots)
# ---------------------------------------------------------------------------

## Re-pulls this profile's variants file, replacing whatever is in memory. Called by ProfileMgr when
## the active profile is refreshed or SWITCHED — without it, the outgoing profile's per-card themes
## would keep painting the incoming profile's cards (and be written into its file on the next edit).
## Discards in-memory state first so a profile with no variants file starts from the defaults rather
## than inheriting the previous profile's choices.
func reload_from_disk() -> void:
	_unlocked_themes.clear()
	_active_theme.clear()
	if _profile().has_profile():
		_load_from_disk()
	_ensure_registered_unlocked()

## Drops every art-theme choice for a brand-new profile. Mirrors the other managers'
## reset_for_new_profile; the registered themes are re-seeded as unlocked (the current unlock policy)
## and persisted into the new profile's directory.
func reset_for_new_profile() -> void:
	_unlocked_themes.clear()
	_active_theme.clear()
	_ensure_registered_unlocked()
	_save_to_disk()

func _save_to_disk() -> void:
	if not _profile().has_profile():
		return
	var path: String = _profile().get_profile_path(VARIANTS_FILE)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("CardVariantMgr: cannot write variants to profile dir")
		return
	file.store_string(JSON.stringify(serialize(), "\t"))
	file.close()

func _load_from_disk() -> void:
	var path: String = _profile().get_profile_path(VARIANTS_FILE)
	if not FileAccess.file_exists(path):
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("CardVariantMgr: cannot read variants from profile dir")
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		var d: Dictionary = parsed
		_unlocked_themes.clear()
		for theme in d.get("unlocked_themes", []):
			_unlocked_themes[StringName(theme)] = true
		_active_theme.clear()
		var active: Dictionary = d.get("active_theme", {})
		for key in active.keys():
			_active_theme[StringName(key)] = StringName(active[key])
