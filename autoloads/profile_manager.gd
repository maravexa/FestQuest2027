## ProfileMgr — owns the active player profile (username + profile picture) and the
## per-profile storage directory under which the player's progress is saved:
## currency, custom decks, the unlocked-card collection, and custom cards.
##
## Exactly ONE profile is active at a time. The game is in its "first run" state
## whenever no profile is active (has_profile() == false); the Icons & Minions
## splash screen detects this and prompts for a username + starter deck, then calls
## create_profile(). "Delete account" wipes the active profile's directory and
## returns the game to the first-run state so fresh starts can be tested.
##
## Storage layout:
##   user://profiles/_active.json          → { "active": <username>, "picture": <card_id> }
##   user://profiles/<id>/currency.json     → CurrencyMgr
##   user://profiles/<id>/decks.json        → DeckMgr
##   user://profiles/<id>/collection.json   → CardCollectionMgr (owned cards)
##   user://profiles/<id>/_custom_cards/    → Card Editor mod (cards.json, mod.json, art/)
##
## Registered as an autoload BEFORE CardCollectionMgr/CurrencyMgr/DeckMgr so those
## managers can query the active profile path in their own _ready().
extends Node

signal profile_created(username: String)
signal profile_deleted
## Emitted when the picture ITSELF changes, and also whenever its framing does (see
## set_picture_focus_override): every listener re-resolves the same source-plus-focus pair either
## way, so one signal covers both and no consumer can repaint for a new picture but miss a re-crop.
signal profile_picture_changed(card_id: StringName)
signal banner_changed(banner_id: StringName)
## Emitted once per banner the moment it newly satisfies its unlock condition (see
## check_banner_unlocks). The in-game unlock popup listens for this to showcase the new banner.
signal banner_unlocked(banner_id: StringName, label: String, color: Color)
## Emitted whenever the custom player-board colors change — either color is repicked, or the override
## is toggled on/off (Profile → Colors tab). Carries the current primary/alt and whether the override
## is active so any open Colors UI (and, in principle, a live board) can re-sync.
signal board_colors_changed(primary: Color, alt: Color, enabled: bool)

const PROFILES_ROOT: String = "user://profiles/"
const ACTIVE_FILE: String = "user://profiles/_active.json"

## Prefix marking a profile-picture id that points to an Icons & Minions achievement photo
## (assets/achievements/iconstcg/) rather than a card. Achievement pictures are stored as
## "achievement:<achievement_id>" so they never collide with a card_id, and the picture resolver
## (get_picture_source_texture) routes them to AchievementMgr's art instead of CardDatabase. They
## are locked until the matching achievement is unlocked — the profile-picture picker only offers
## the ones the player has earned.
const ACHIEVEMENT_PICTURE_PREFIX: String = "achievement:"

## Profile banners — a button-style frame behind the profile row in the ProfileBar (a thick
## coloured border over a tinted fill). Each banner mirrors a Campaign bounty rarity: its id
## matches the bounty tier id, its colour is copied from the bounty poster (see
## CampaignMainController.TIERS), and it is unlocked exactly when that bounty rarity unlocks
## (StatsMgr.is_tier_unlocked). The bronze "common" banner is the always-unlocked default a
## fresh profile starts with.
##
## "color" tints the fill (and is the default border colour). An optional "border" overrides just
## the frame colour while keeping the fill tint — the two premium banners (Exotic, Tournament) wear
## a gold frame (MenuStyle.COIN_GOLD #FFD24A) over their purple/red fill. Use get_banner_border() to
## resolve the effective frame colour (falls back to "color" when no override is set).
const DEFAULT_BANNER: StringName = &"common"
const BANNER_GOLD_BORDER: Color = Color("#FFD24A")  # premium gold frame (matches MenuStyle.COIN_GOLD)
const BANNERS: Array[Dictionary] = [
	{"id": &"common", "label": "Common", "color": Color("#CD7F32")},      # bronze
	{"id": &"odd", "label": "Odd", "color": Color("#AAB2BD")},            # silver
	{"id": &"rare", "label": "Rare", "color": Color("#E8B923")},          # gold
	{"id": &"exotic", "label": "Exotic", "color": Color("#8E44AD"), "border": BANNER_GOLD_BORDER},      # purple fill, gold frame
	{"id": &"tournament", "label": "Tournament", "color": Color("#C0392B"), "border": BANNER_GOLD_BORDER},  # red fill, gold frame
]

## Campaign wins (against a given Season 25 faction) required to unlock that faction's banner.
## Mirrored by AchievementMgr.FACTION_BEAT_WINS — the "FactionBeat" achievements unlock on the
## same threshold, so the banner and its achievement light up together.
const FACTION_BANNER_WINS: int = 10

## Doubloons granted to a brand-new profile. Kept at 0 so currency functions can be
## tested from a true clean slate (the dev doubloon editor on the splash screen tops
## this up); match wins and selling cards are the in-game income sources.
const STARTER_DOUBLOONS: int = 0

var _username: String = ""
var _profile_picture: StringName = &""

## The player's own crop framing for their CURRENT profile picture, or null to use the picture's
## standard framing (a card's authored `art_focus`; the centred identity crop for an achievement
## photo). Set from the Profile → Picture sub-tab's zoom/focal controls.
##
## Scoped to the active picture rather than kept per picture id: this is "how my profile picture is
## framed", one image's worth of state, so it lives in the marker as one small object and is cleared
## whenever a different picture is chosen (that image has its own standard framing to start from).
var _picture_focus_override: ArtFocus = null

## Framing edits arrive continuously — a dragged zoom slider or focal point fires per mouse-move —
## so the marker write is coalesced onto a short timer instead of hitting the disk each frame. Any
## other setter's immediate _save_active() absorbs a pending write, and _exit_tree flushes one that
## is still outstanding, so the debounce can only ever delay a write, never drop it.
const MARKER_SAVE_DEBOUNCE: float = 0.5
var _marker_save_queued: bool = false
## The selected profile banner id (one of BANNERS' ids). Defaults to the always-unlocked bronze
## "common" banner so a fresh profile already wears one.
var _banner: StringName = DEFAULT_BANNER

## Banner ids already announced via banner_unlocked this run, stored as a set { id_string: true }.
## In-memory only: each launch the first check_banner_unlocks seeds it from the already-unlocked
## banners silently, so earned banners announce exactly once — in the session they unlock — and
## never replay on relaunch.
var _announced_banners: Dictionary = {}
## False until the first check_banner_unlocks adopts the current unlock state silently (so neither
## a fresh profile's default banner nor a returning profile's earned banners replay as popups).
var _banner_announce_seeded: bool = false

## Banner ids force-unlocked by a cheat (the Dev Console's opensesame), stored as a set
## { id_string: true }. These bypass the normal stat-based unlock conditions in is_banner_unlocked
## and persist in _active.json, so cheated faction banners (which have no stat shortcut) stay
## available across relaunches.
var _forced_banners: Dictionary = {}

## Custom player-board colors (Profile → Colors tab). When _use_custom_board_colors is true, the
## player's half of the board in Icons & Minions matches is painted with _board_primary_color (the
## fill/primary) and _board_alt_color (the accent/alt) instead of inheriting the active deck's guild
## palette. The opponent's half always keeps its deck-derived guild colors. Off by default so existing
## profiles keep the deck-derived board look until the player opts in. Persisted in _active.json.
const DEFAULT_BOARD_PRIMARY: Color = Color("#2E5C8A")  # muted blue
const DEFAULT_BOARD_ALT: Color = Color("#5FA8D3")      # lighter blue accent
var _board_primary_color: Color = DEFAULT_BOARD_PRIMARY
var _board_alt_color: Color = DEFAULT_BOARD_ALT
var _use_custom_board_colors: bool = false

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(PROFILES_ROOT)
	# [PERSIST-DIAG] Show where the profile marker lives and whether it survived the last run.
	DebugLog.persist("[PERSIST-DIAG] ProfileMgr._ready — profiles_root_abs='%s' active_file_abs='%s' active_exists=%s" % [ProjectSettings.globalize_path(PROFILES_ROOT), ProjectSettings.globalize_path(ACTIVE_FILE), str(FileAccess.file_exists(ACTIVE_FILE))])
	_load_active()
	# [PERSIST-DIAG] Final restored state — this is what gates every Currency/Collection load.
	DebugLog.persist("[PERSIST-DIAG] ProfileMgr._ready DONE — username='%s' has_profile=%s" % [_username, str(has_profile())])

# ---------------------------------------------------------------------------
# Queries
# ---------------------------------------------------------------------------

## True when a profile is active. False means the game is in its first-run state.
func has_profile() -> bool:
	return _username != "" and DirAccess.dir_exists_absolute(get_profile_dir())

func get_username() -> String:
	return _username

## The card_id (or "achievement:<id>" photo id) used as the profile picture, or &"" when none
## has been chosen.
func get_profile_picture() -> StringName:
	return _profile_picture

## The profile-picture id for an achievement photo ("achievement:<id>"). The picture picker stores
## this when the player selects an unlocked achievement photo as their picture.
func achievement_picture_id(achievement_id: StringName) -> StringName:
	return StringName(ACHIEVEMENT_PICTURE_PREFIX + str(achievement_id))

## True when a profile-picture id points to an achievement photo rather than a card.
func is_achievement_picture(pic_id: StringName) -> bool:
	return str(pic_id).begins_with(ACHIEVEMENT_PICTURE_PREFIX)

## The raw source texture for a profile-picture id: the achievement photo for an "achievement:<id>"
## id, otherwise the card art for a card_id. Null when nothing resolves (no such card / no art).
## Pair with get_picture_focus() through ArtFocus.make_atlas to render the square the UI shows.
func get_picture_source_texture(pic_id: StringName) -> Texture2D:
	if pic_id == &"":
		return null
	if is_achievement_picture(pic_id):
		var achievement_id: StringName = StringName(str(pic_id).substr(ACHIEVEMENT_PICTURE_PREFIX.length()))
		return _sibling("AchievementMgr").get_icon_texture(achievement_id)
	return get_node("/root/CardDatabase").get_card_texture(pic_id)

## Async counterpart of get_picture_source_texture, for UI that opens onto a picture it has not
## shown before. A card's art routes through CardDatabase's threaded loader (and shares its cache);
## an achievement photo is small and resolves inline, so `apply` runs immediately for those.
## `apply` receives the Texture2D or null, exactly like the sync getter's return.
func get_picture_source_texture_async(pic_id: StringName, apply: Callable) -> void:
	if pic_id == &"":
		apply.call(null)
		return
	if is_achievement_picture(pic_id):
		apply.call(get_picture_source_texture(pic_id))
		return
	get_node("/root/CardDatabase").get_card_texture_async(pic_id, apply)

## The square-crop framing a profile-picture id renders with: the player's own override when they
## have re-framed the picture they are currently wearing, otherwise its standard framing. This is
## the single read point for every consumer that paints the avatar (the ProfileBar, the match
## identity squares, the Empire Icon HUD), so a re-crop follows the picture everywhere it appears.
func get_picture_focus(pic_id: StringName) -> ArtFocus:
	if _picture_focus_override != null and pic_id == _profile_picture:
		return _picture_focus_override
	return get_standard_picture_focus(pic_id)

## The picture's framing as AUTHORED, ignoring any player override: a card's art_focus, or null for
## an achievement photo (already a square, so the centered identity crop shows the whole image).
## The framing controls seed from this and reset back to it.
func get_standard_picture_focus(pic_id: StringName) -> ArtFocus:
	if pic_id == &"" or is_achievement_picture(pic_id):
		return null
	var card: CardDefinition = get_node("/root/CardDatabase").get_card(pic_id)
	return card.art_focus if card != null else null

## True when the player has re-framed their current profile picture (so the UI can offer a Reset
## and show that the standard framing is not what is on screen).
func has_picture_focus_override() -> bool:
	return _picture_focus_override != null

## Re-frames the current profile picture with the player's own focal point + zoom. A framing equal
## to the picture's standard one clears the override instead of storing a redundant copy, so Reset
## and "dragged it back to where it started" leave the same state behind.
##
## Persists on a debounce (see MARKER_SAVE_DEBOUNCE) because this is called continuously while a
## control is dragged; the picture-changed signal fires immediately so the preview and the top bar
## track the drag live.
func set_picture_focus_override(focus: ArtFocus) -> void:
	if not has_profile() or _profile_picture == &"":
		return
	var standard: ArtFocus = get_standard_picture_focus(_profile_picture)
	if focus == null or _framing_matches(focus, standard):
		_picture_focus_override = null
	else:
		_picture_focus_override = ArtFocus.copy_of(focus)
	_queue_marker_save()
	profile_picture_changed.emit(_profile_picture)

## Drops the player's re-framing, restoring the picture's standard crop.
func clear_picture_focus_override() -> void:
	set_picture_focus_override(null)

## True when two framings crop identically. A null stands for the identity crop on both sides, so
## an achievement photo (no standard framing) compares against centred-and-unzoomed.
func _framing_matches(a: ArtFocus, b: ArtFocus) -> bool:
	if a == null or b == null:
		return ArtFocus.is_identity(a) and ArtFocus.is_identity(b)
	return a.focal_point == b.focal_point and is_equal_approx(a.zoom, b.zoom)

## The selected profile banner id (one of BANNERS' ids).
func get_banner() -> StringName:
	return _banner

## The banner roster, in display order. Copy, safe to iterate. Each entry carries an `id`
## (StringName), a `label`, and the `color` (rarity banners copy the matching Campaign bounty;
## faction banners use the guild's vibrant colour). The Season 25 faction banners follow the
## five rarity banners.
func get_banners() -> Array[Dictionary]:
	var all: Array[Dictionary] = BANNERS.duplicate(true)
	all.append_array(_faction_banners())
	return all

## The effective frame colour for a banner: its "border" override when present (Exotic and
## Tournament wear a gold frame), otherwise its fill "color". Falls back to bronze for an unknown id.
func get_banner_border(banner_id: StringName) -> Color:
	for banner: Dictionary in get_banners():
		if banner["id"] == banner_id:
			return banner.get("border", banner["color"]) as Color
	return Color("#CD7F32")

## The Season 25 faction banners, built from the Constants guild palette. Each mirrors a rarity
## banner's shape ({id, label, color}) plus the unlock data ({faction, wins}) consumed by
## is_banner_unlocked. Built at runtime because the guild colours live on the Constants autoload
## (not available in a const initialiser). The id encodes the GuildFaction enum int ("faction_<n>").
func _faction_banners() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for faction: int in Constants.GuildFaction.values():
		if Constants.GUILD_SEASON_MAP.get(faction, -1) != Constants.Season.S25:
			continue
		out.append({
			"id": StringName("faction_%d" % faction),
			"label": Constants.GUILD_DISPLAY_NAMES.get(faction, "Faction"),
			"color": Constants.GUILD_FILL_COLORS.get(faction, Color("#CD7F32")),
			"faction": faction,
			"wins": FACTION_BANNER_WINS,
		})
	return out

## True when the banner with the given id is unlocked on this profile. The bronze "common" banner is
## always unlocked; the rarity banners unlock with their matching Campaign bounty rarity (banner ids ==
## bounty tier ids); the faction banners unlock by Campaign wins against that faction.
func is_banner_unlocked(banner_id: StringName) -> bool:
	if banner_id == DEFAULT_BANNER:
		return true
	if _forced_banners.has(str(banner_id)):
		return true
	if str(banner_id).begins_with("faction_"):
		return _faction_banner_unlocked(banner_id)
	return _sibling("StatsMgr").is_tier_unlocked(str(banner_id))

## True when a faction banner ("faction_<enum int>") has met its Campaign-win requirement against
## that faction (StatsMgr.get_wins_by_faction). Unknown ids report locked.
func _faction_banner_unlocked(banner_id: StringName) -> bool:
	for banner: Dictionary in _faction_banners():
		if banner["id"] == banner_id:
			var wins: Dictionary = _sibling("StatsMgr").get_wins_by_faction()
			return int(wins.get(int(banner["faction"]), 0)) >= int(banner["wins"])
	return false

## Announces banners that have newly met their unlock condition since the last check, emitting
## banner_unlocked (and so an unlock popup) for each. Mirrors AchievementMgr.check_all()'s call
## sites — invoked at every checkpoint where progress may have advanced (gamemode load / exit,
## buying cards). The FIRST call on a given run adopts whatever is already unlocked silently, so a
## fresh profile's default banner and a returning profile's previously-earned banners never replay
## as popups; only banners that cross their threshold afterwards are showcased. No-op without a
## profile.
func check_banner_unlocks() -> void:
	if not has_profile():
		return
	var newly: Array[Dictionary] = []
	for banner: Dictionary in get_banners():
		var id_str: String = str(banner["id"])
		if not is_banner_unlocked(banner["id"]):
			continue
		if _announced_banners.has(id_str):
			continue
		_announced_banners[id_str] = true
		newly.append(banner)
	if newly.is_empty():
		return
	# The first check just adopts the current state; later checks announce anything new.
	var seed_only: bool = not _banner_announce_seeded
	_banner_announce_seeded = true
	if seed_only:
		return
	for banner: Dictionary in newly:
		banner_unlocked.emit(banner["id"], str(banner["label"]), banner["color"] as Color)

## Seeds the banner announce state from whatever banners are already unlocked, WITHOUT announcing
## them, and marks the announcer seeded. Called when a profile is created so the baseline is set up
## front: the first banner a player later unlocks — or a cheat unlocks — is then detected as
## genuinely new and fires its popup, instead of being silently swallowed as the first-ever seed.
## (Returning profiles seed the same way via the first check_banner_unlocks at the title screen.)
func _seed_banner_unlocks() -> void:
	if not has_profile():
		return
	for banner: Dictionary in get_banners():
		if is_banner_unlocked(banner["id"]):
			_announced_banners[str(banner["id"])] = true
	_banner_announce_seeded = true

## Cheat: force-unlocks every banner (used by the Dev Console's opensesame), announcing each one
## not already announced via banner_unlocked so it slides up an unlock popup — exactly as
## AchievementMgr.unlock_all does for achievements. The always-unlocked default banner is never
## announced. Each banner is recorded in the persisted force-unlock set so cheated faction banners
## (which have no stat shortcut) stay available. Returns the number newly announced. No-op without a
## profile.
func unlock_all_banners() -> int:
	if not has_profile():
		return 0
	var newly: Array[Dictionary] = []
	for banner: Dictionary in get_banners():
		var id_str: String = str(banner["id"])
		_forced_banners[id_str] = true
		if banner["id"] == DEFAULT_BANNER:
			continue
		if _announced_banners.has(id_str):
			continue
		_announced_banners[id_str] = true
		newly.append(banner)
	# Anything announced here is now adopted, so the normal check never replays it.
	_banner_announce_seeded = true
	_save_active()
	for banner: Dictionary in newly:
		banner_unlocked.emit(banner["id"], str(banner["label"]), banner["color"] as Color)
	return newly.size()

## Auto-selects a random profile picture from the cards the active profile owns (on a fresh profile,
## its starter deck), so a new profile shows a portrait immediately instead of an empty slot. Only
## cards with art are eligible (matching the picture picker). No-op when nothing qualifies; the
## caller persists. Does not emit profile_picture_changed (no profile screen is open yet at creation).
func _auto_pick_profile_picture() -> void:
	var collection: Node = _sibling("CardCollectionMgr")
	var card_db: Node = get_node("/root/CardDatabase")
	# Untyped Array: the call goes through an untyped /root node, so the typed return can't be
	# assigned straight into an Array[CardDefinition] without a conversion error.
	var all_cards: Array = card_db.get_all_cards()
	var candidates: Array[StringName] = []
	for card: CardDefinition in all_cards:
		if not collection.has_card(card.id):
			continue
		if card_db.get_card_texture(card.id) == null:
			continue
		candidates.append(card.id)
	if candidates.is_empty():
		return
	_profile_picture = candidates[randi() % candidates.size()]

## Absolute directory for the active profile's saved data. Only meaningful while a
## profile is active; callers should gate on has_profile().
func get_profile_dir() -> String:
	return PROFILES_ROOT + _sanitize(_username) + "/"

func get_profile_path(filename: String) -> String:
	return get_profile_dir() + filename

## Directory holding the active profile's Card Editor custom-card mod.
func get_custom_cards_dir() -> String:
	return get_profile_dir() + "_custom_cards/"

# ---------------------------------------------------------------------------
# Profile lifecycle
# ---------------------------------------------------------------------------

## Creates and activates a new profile, seeding the chosen faction starter deck into
## the collection and resetting currency/decks to a clean slate. Called by the
## splash screen's first-run prompt.
func create_profile(username: String, starter_deck_path: String) -> void:
	# [PERSIST-DIAG] If this fires on a RELAUNCH (not a deliberate new game), the splash
	# wrongly believed it was first-run — reset_for_new_profile below will overwrite the
	# saved currency.json/collection.json with defaults, erasing the player's progress.
	DebugLog.persist("[PERSIST-DIAG] ProfileMgr.create_profile ENTRY — username='%s' had_profile_before=%s" % [username, str(has_profile())])
	_username = username.strip_edges()
	if _username == "":
		_username = "Player"
	_profile_picture = &""
	_picture_focus_override = null
	_banner = DEFAULT_BANNER
	_announced_banners.clear()
	_banner_announce_seeded = false
	_forced_banners.clear()
	_board_primary_color = DEFAULT_BOARD_PRIMARY
	_board_alt_color = DEFAULT_BOARD_ALT
	_use_custom_board_colors = false
	DirAccess.make_dir_recursive_absolute(get_profile_dir())
	DirAccess.make_dir_recursive_absolute(get_custom_cards_dir())
	_save_active()

	# Point the standalone managers at the new (empty) profile, then seed it. These
	# siblings are reached by node path rather than their autoload identifiers — see
	# _sibling() for why.
	_sibling("CurrencyMgr").reset_for_new_profile(STARTER_DOUBLOONS)
	_sibling("StatsMgr").reset_for_new_profile()
	_sibling("AchievementMgr").reset_for_new_profile()
	_sibling("DeckMgr").reload_for_profile()
	_sibling("CardCollectionMgr").reset_for_new_profile(starter_deck_path)

	# The collection now holds the starter deck, so give the new profile a portrait straight away
	# (a random owned card) rather than an empty slot, then persist it. Seed the banner announcer
	# from the fresh profile's default-only unlocks so the first banner earned later pops correctly.
	_auto_pick_profile_picture()
	_seed_banner_unlocks()
	_save_active()

	# Also save the chosen starter as a ready-to-play deck in the Deck Builder, and
	# mark it the active deck so Campaign matches have a deck to play with until the
	# player picks a different one in the Deck Builder.
	var starter: DeckDefinition = load(starter_deck_path) as DeckDefinition
	if starter != null:
		var deck: DeckDefinition = DeckDefinition.new()
		deck.deck_name = starter.deck_name
		deck.card_ids = starter.card_ids.duplicate()
		var deck_mgr: Node = _sibling("DeckMgr")
		deck_mgr.save_deck(deck)
		deck_mgr.set_active_deck(StringName(deck.deck_name))

	# The new profile has no custom cards yet; clear any previously-loaded ones.
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader != null and mod_loader.has_method("reload_profile_custom_cards"):
		mod_loader.reload_profile_custom_cards()

	profile_created.emit(_username)

## Permanently deletes the active profile and returns the game to its first-run state.
func delete_active_profile() -> void:
	if not has_profile():
		return
	_remove_dir_recursive(get_profile_dir())
	_username = ""
	_profile_picture = &""
	_picture_focus_override = null
	_banner = DEFAULT_BANNER
	_announced_banners.clear()
	_banner_announce_seeded = false
	_forced_banners.clear()
	_board_primary_color = DEFAULT_BOARD_PRIMARY
	_board_alt_color = DEFAULT_BOARD_ALT
	_use_custom_board_colors = false
	_save_active()

	# Drop all in-memory progress so the next first run starts clean.
	_sibling("CurrencyMgr").reset_for_new_profile(0)
	_sibling("StatsMgr").reset_for_new_profile()
	_sibling("AchievementMgr").reset_for_new_profile()
	_sibling("DeckMgr").reload_for_profile()
	_sibling("CardCollectionMgr").reset_for_new_profile("")
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader != null and mod_loader.has_method("reload_profile_custom_cards"):
		mod_loader.reload_profile_custom_cards()

	profile_deleted.emit()

## Re-reads every per-profile file from disk and re-syncs all managers. This is the manual
## recovery path behind Settings → Refresh Profile: if any manager's startup load was skipped
## (e.g. an autoload-order regression left ProfileMgr unavailable during its _ready), pressing
## Refresh re-pulls the marker (username/picture/banner) plus currency, collection, decks, stats
## and achievements from the active profile directory and re-broadcasts them to the UI.
## Returns true when a profile was active and reloaded, false in the first-run / no-profile state.
func reload_all_profile_data() -> bool:
	_load_active()
	if not has_profile():
		return false
	_sibling("CurrencyMgr").reload_from_disk()
	_sibling("CardCollectionMgr").reload_from_disk()
	_sibling("DeckMgr").reload_for_profile()
	_sibling("StatsMgr").reload_from_disk()
	_sibling("AchievementMgr").reload_from_disk()
	# Re-broadcast the marker-derived visuals so any open profile UI re-syncs its picture/banner/colors.
	profile_picture_changed.emit(_profile_picture)
	banner_changed.emit(_banner)
	board_colors_changed.emit(_board_primary_color, _board_alt_color, _use_custom_board_colors)
	return true

## Sets the profile picture to a card_id (any card image is allowed). Persists it.
##
## Any framing the player applied is dropped: the override belongs to the image it was drawn on, and
## a focal point that centred one card's face lands somewhere arbitrary on the next one. The new
## picture starts from its own standard framing, which is what the controls seed from.
func set_profile_picture(card_id: StringName) -> void:
	if not has_profile():
		return
	_profile_picture = card_id
	_picture_focus_override = null
	_save_active()
	profile_picture_changed.emit(card_id)

## Selects a profile banner. Ignored when no profile is active or the banner has not been
## unlocked yet (its Campaign bounty rarity is still locked). Persists it.
func set_banner(banner_id: StringName) -> void:
	if not has_profile():
		return
	if not is_banner_unlocked(banner_id):
		return
	_banner = banner_id
	_save_active()
	banner_changed.emit(banner_id)

# ---------------------------------------------------------------------------
# Custom board colors
# ---------------------------------------------------------------------------

## The player's chosen primary (fill) board color. Only painted onto the board while the override is
## enabled (use_custom_board_colors); otherwise it is just the value the Colors tab remembers.
func get_board_primary_color() -> Color:
	return _board_primary_color

## The player's chosen alt (accent) board color — borders, identity outline, deck/graveyard frames.
func get_board_alt_color() -> Color:
	return _board_alt_color

## True when the player has opted to override their side of the board with the custom colors instead
## of the active deck's guild palette.
func use_custom_board_colors() -> bool:
	return _use_custom_board_colors

## Stores the player's custom primary/alt board colors and persists them. Takes effect on the next
## match setup when the override is enabled. No-op without an active profile.
func set_board_colors(primary: Color, alt: Color) -> void:
	if not has_profile():
		return
	_board_primary_color = primary
	_board_alt_color = alt
	_save_active()
	board_colors_changed.emit(_board_primary_color, _board_alt_color, _use_custom_board_colors)

## Toggles whether the player's side of the board uses the custom colors (true) or inherits the
## active deck's guild palette (false). Persists the choice. No-op without an active profile.
func set_use_custom_board_colors(enabled: bool) -> void:
	if not has_profile():
		return
	_use_custom_board_colors = enabled
	_save_active()
	board_colors_changed.emit(_board_primary_color, _board_alt_color, _use_custom_board_colors)

# ---------------------------------------------------------------------------
# _active.json persistence
# ---------------------------------------------------------------------------

func _load_active() -> void:
	if not FileAccess.file_exists(ACTIVE_FILE):
		# [PERSIST-DIAG] No marker on disk → game correctly treats this as first-run.
		DebugLog.persist("[PERSIST-DIAG] ProfileMgr._load_active — marker ABSENT at '%s' → first-run state" % ProjectSettings.globalize_path(ACTIVE_FILE))
		return
	var file: FileAccess = FileAccess.open(ACTIVE_FILE, FileAccess.READ)
	if file == null:
		DebugLog.persist("[PERSIST-DIAG] ProfileMgr._load_active — open(READ) returned null open_error=%d" % FileAccess.get_open_error())
		return
	var text: String = file.get_as_text()
	file.close()
	# [PERSIST-DIAG] Raw marker contents actually read back.
	DebugLog.persist("[PERSIST-DIAG] ProfileMgr._load_active raw='%s'" % text)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		var data: Dictionary = parsed as Dictionary
		_username = str(data.get("active", ""))
		_apply_marker_fields(data)
		# [PERSIST-DIAG] The decisive check: does the profile dir resolve as existing?
		var pdir: String = get_profile_dir()
		var dir_ok: bool = DirAccess.dir_exists_absolute(pdir)
		DebugLog.persist("[PERSIST-DIAG] ProfileMgr._load_active — parsed username='%s' profile_dir='%s' abs='%s' dir_exists_absolute=%s" % [_username, pdir, ProjectSettings.globalize_path(pdir), str(dir_ok)])
		# Guard against a stale marker pointing at a deleted directory.
		if _username != "" and not dir_ok:
			# [PERSIST-DIAG] If this fires when the dir actually exists on disk, it is the bug:
			# the marker is wrongly discarded, has_profile() goes false, saved data is ignored.
			DebugLog.persist("[PERSIST-DIAG] ProfileMgr._load_active — STALE-MARKER GUARD FIRED: clearing username (profile_dir reported missing)")
			_username = ""
			_profile_picture = &""
			_picture_focus_override = null
			_banner = DEFAULT_BANNER
			_forced_banners.clear()
			_board_primary_color = DEFAULT_BOARD_PRIMARY
			_board_alt_color = DEFAULT_BOARD_ALT
			_use_custom_board_colors = false

func _save_active() -> void:
	# Any debounced write is satisfied by this one — it serialises the same marker.
	_marker_save_queued = false
	var file: FileAccess = FileAccess.open(ACTIVE_FILE, FileAccess.WRITE)
	if file == null:
		DebugLog.persist("[PERSIST-DIAG] ProfileMgr._save_active — open(WRITE) returned null open_error=%d" % FileAccess.get_open_error())
		push_warning("ProfileMgr: cannot write '%s'" % ACTIVE_FILE)
		return
	var payload: Dictionary = get_marker_snapshot()
	payload["active"] = _username
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	# [PERSIST-DIAG] Confirm the marker that gates next launch was persisted.
	DebugLog.persist("[PERSIST-DIAG] ProfileMgr._save_active — wrote '%s' username='%s' file_exists=%s" % [ProjectSettings.globalize_path(ACTIVE_FILE), _username, str(FileAccess.file_exists(ACTIVE_FILE))])

## Schedules a marker write a moment from now, coalescing the burst a dragged framing control emits
## into one. Re-entrant by design: while a write is already pending this is a no-op, so a drag of any
## length costs exactly one save.
func _queue_marker_save() -> void:
	if _marker_save_queued:
		return
	_marker_save_queued = true
	get_tree().create_timer(MARKER_SAVE_DEBOUNCE).timeout.connect(_flush_marker_save)

func _flush_marker_save() -> void:
	if _marker_save_queued:
		_save_active()

## Flushes a pending framing write on the way out, so a tweak made in the last half-second before
## quitting still lands.
func _exit_tree() -> void:
	_flush_marker_save()

# ---------------------------------------------------------------------------
# Marker fields (the per-profile cosmetics stored in the shared _active.json)
# ---------------------------------------------------------------------------

## The active profile's cosmetic marker fields, WITHOUT the "active" username key. One definition
## shared by three callers: _save_active (which adds "active" and writes it), ProfileArchive's
## export (these fields live outside the profile DIRECTORY, so a directory-only copy would lose the
## picture, banner and board colours), and adopt_restored_profile on the way back in.
func get_marker_snapshot() -> Dictionary:
	var snapshot: Dictionary = {
		"picture": str(_profile_picture),
		"banner": str(_banner),
		"forced_banners": _forced_banners.keys(),
		"board_primary": _board_primary_color.to_html(false),
		"board_alt": _board_alt_color.to_html(false),
		"use_custom_board_colors": _use_custom_board_colors,
	}
	# Written only when the player has actually re-framed their picture, so a marker from a profile
	# that never touched the framing controls is byte-identical to a pre-feature one.
	if _picture_focus_override != null:
		snapshot["picture_focus"] = {
			"x": _picture_focus_override.focal_point.x,
			"y": _picture_focus_override.focal_point.y,
			"zoom": _picture_focus_override.zoom,
		}
	return snapshot


## Applies a marker dictionary (get_marker_snapshot's shape) onto the live fields. Every key is
## optional so an older or hand-edited marker degrades to the documented defaults rather than
## failing: profiles predating banners get the default bronze, profiles predating the Colors tab
## get the default board with the override off.
func _apply_marker_fields(data: Dictionary) -> void:
	_profile_picture = StringName(str(data.get("picture", "")))
	_banner = StringName(str(data.get("banner", str(DEFAULT_BANNER))))
	_forced_banners.clear()
	for fid: Variant in data.get("forced_banners", []):
		_forced_banners[str(fid)] = true
	_board_primary_color = _parse_color(str(data.get("board_primary", DEFAULT_BOARD_PRIMARY.to_html(false))), DEFAULT_BOARD_PRIMARY)
	_board_alt_color = _parse_color(str(data.get("board_alt", DEFAULT_BOARD_ALT.to_html(false))), DEFAULT_BOARD_ALT)
	_use_custom_board_colors = bool(data.get("use_custom_board_colors", false))
	_picture_focus_override = _parse_picture_focus(data.get("picture_focus", null))

## Reads the marker's optional picture framing back into an ArtFocus. Anything missing or
## malformed degrades to "no override" (the picture's standard crop) rather than to a broken frame.
func _parse_picture_focus(raw: Variant) -> ArtFocus:
	if typeof(raw) != TYPE_DICTIONARY:
		return null
	var data: Dictionary = raw
	var focus: ArtFocus = ArtFocus.new()
	focus.focal_point = Vector2(
		clampf(float(data.get("x", 0.5)), 0.0, 1.0),
		clampf(float(data.get("y", 0.5)), 0.0, 1.0))
	focus.zoom = maxf(float(data.get("zoom", 1.0)), 0.01)
	return focus

# ---------------------------------------------------------------------------
# Restore (Settings -> Import Profile; see shared/util/profile_archive.gd)
# ---------------------------------------------------------------------------

## The profile directory a username WOULD resolve to, without making it active. Lets the import
## flow tell the player whether restoring will overwrite an existing local profile.
func profile_dir_for(username: String) -> String:
	return PROFILES_ROOT + _sanitize(username) + "/"


## Swaps a profile that ProfileArchive has unpacked into `staged_dir` into place under `username`,
## makes it active, and re-syncs every manager. Returns false (leaving everything untouched) if the
## swap could not be completed.
##
## The swap is deliberately paranoid, because the failure mode here is destroying a real player's
## save: the existing directory is MOVED ASIDE rather than deleted, the staged copy is moved in, and
## only once that succeeds is the old one removed. If the move in fails, the original is put back.
func adopt_restored_profile(username: String, marker: Dictionary, staged_dir: String) -> bool:
	var name: String = username.strip_edges()
	if name == "" or not DirAccess.dir_exists_absolute(staged_dir):
		return false

	var target: String = profile_dir_for(name)
	var backup: String = target.trim_suffix("/") + "_restore_backup/"
	_remove_dir_recursive(backup)  # stale backup from an interrupted earlier restore

	var had_existing: bool = DirAccess.dir_exists_absolute(target)
	if had_existing and DirAccess.rename_absolute(target, backup) != OK:
		return false

	DirAccess.make_dir_recursive_absolute(PROFILES_ROOT)
	if DirAccess.rename_absolute(staged_dir, target) != OK:
		# Put the player's original profile back exactly as it was.
		if had_existing:
			DirAccess.rename_absolute(backup, target)
		return false
	if had_existing:
		_remove_dir_recursive(backup)

	# Point the marker at the restored profile and re-read everything from the files just written.
	_username = name
	_apply_marker_fields(marker)
	_announced_banners.clear()
	_banner_announce_seeded = false
	_save_active()
	var ok: bool = reload_all_profile_data()
	# Custom cards live inside the profile directory, so they were swapped too — re-register them.
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader != null and mod_loader.has_method("reload_profile_custom_cards"):
		mod_loader.reload_profile_custom_cards()
	profile_created.emit(_username)
	return ok

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## Reaches a sibling autoload by node path. Referencing those managers through their
## global autoload identifiers here would make ProfileMgr statically depend on
## CurrencyMgr/StatsMgr/DeckMgr/CardCollectionMgr — each of which depends on ProfileMgr
## in turn. That cyclic autoload dependency surfaces as non-deterministic
## "Identifier not found" compile errors. The /root/ lookup is resolved at runtime and
## breaks the cycle (ModLoader is reached the same way, above).
func _sibling(autoload_name: String) -> Node:
	return get_node("/root/" + autoload_name)

## Parses a stored hex color string (e.g. "2e5c8a"), returning `fallback` when it isn't a valid
## HTML color so a corrupt or hand-edited marker can never crash the load.
static func _parse_color(text: String, fallback: Color) -> Color:
	return Color.html(text) if Color.html_is_valid(text) else fallback

## Maps a username to a filesystem-safe directory id.
static func _sanitize(username: String) -> String:
	var safe: String = ""
	for c: String in username.to_lower():
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			safe += c
		elif c == " " or c == "_" or c == "-":
			safe += "_"
	if safe == "":
		safe = "player"
	return safe

## Recursively deletes a directory and everything inside it.
func _remove_dir_recursive(path: String) -> void:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry == "." or entry == "..":
			entry = dir.get_next()
			continue
		var child: String = path.path_join(entry)
		if dir.current_is_dir():
			_remove_dir_recursive(child + "/")
		else:
			DirAccess.remove_absolute(child)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(path)
