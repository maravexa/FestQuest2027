## ProfileMgr — owns the player's PROFILES: the set of saved accounts on this device, which one is
## active, and the per-profile storage directory under which that account's progress is saved
## (currency, custom decks, the unlocked-card collection, card art skins, and custom cards).
##
## MANY profiles may exist side by side; exactly ONE is active at a time and every per-profile
## manager reads/writes through the active profile's directory (get_profile_path). Switching is a
## live operation — switch_profile() repoints the directory and re-pulls every manager from disk
## (see _resync_managers), so no restart is needed. The game is in its "first run" state whenever no
## profile is active (has_profile() == false); the Icons & Minions splash screen detects this and
## prompts for a username + starter deck, then calls create_profile().
##
## Storage layout:
##   user://profiles/_active.json           → { "active": <profile_id> } — the pointer, nothing else
##   user://profiles/<id>/profile.json      → THIS profile's identity + cosmetics (username, picture,
##                                            banner, board colours, last_played)
##   user://profiles/<id>/currency.json     → CurrencyMgr
##   user://profiles/<id>/decks.json        → DeckMgr
##   user://profiles/<id>/collection.json   → CardCollectionMgr (owned cards)
##   user://profiles/<id>/card_skins.json → CardSkinMgr
##   user://profiles/<id>/_custom_cards/    → Card Editor mod (cards.json, mod.json, art/)
##
## `<id>` is a filesystem-safe slug derived from the username at creation time and never changes
## afterwards; two profiles may not share one (see _unique_profile_id). The username is display text
## stored INSIDE the profile, so two players may share one and renaming would never move files.
##
## Legacy layout (single profile): _active.json held the username under "active" plus the cosmetic
## marker fields inline, and there was no per-profile profile.json. _load_active migrates such an
## install in place on first launch — see _migrate_legacy_marker.
##
## Registered as an autoload BEFORE CardCollectionMgr/CurrencyMgr/DeckMgr so those
## managers can query the active profile path in their own _ready().
extends Node

signal profile_created(username: String)
signal profile_deleted
## Emitted after switch_profile() has repointed storage and re-synced every manager. Screens that
## cache profile-derived data (the ProfileBar, the Player Profile tabs) rebuild on this.
signal profile_switched(profile_id: String, username: String)
## Emitted whenever the SET of profiles on this device changes — one created, deleted or imported.
## The Profile Manager list rebuilds on it.
signal profile_list_changed
## Emitted when the picture ITSELF changes, and also whenever its framing does (see
## set_picture_focus_override): every listener re-resolves the same source-plus-focus pair either
## way, so one signal covers both and no consumer can repaint for a new picture but miss a re-crop.
signal profile_picture_changed(card_id: StringName)
signal banner_changed(banner_id: StringName)
## Emitted whenever the profile-name typography drawn over the banner changes.
signal banner_text_style_changed(style: Dictionary)
## Emitted once per banner the moment it newly satisfies its unlock condition (see
## check_banner_unlocks). The in-game unlock popup listens for this to showcase the new banner.
signal banner_unlocked(banner_id: StringName, label: String, color: Color)
## Emitted whenever the custom player-board colors change — either color is repicked, or the override
## is toggled on/off (Profile → Board tab). Carries the current primary/alt and whether the override
## is active so any open Board UI (and, in principle, a live board) can re-sync.
signal board_colors_changed(primary: Color, alt: Color, enabled: bool)
## Emitted when the image painted beneath the player's half-board changes. The value is a roster id,
## never a resource path, so multiplayer peers can safely exchange it and resolve it locally.
signal board_background_changed(background_id: StringName)

const PROFILES_ROOT: String = "user://profiles/"
const ACTIVE_FILE: String = "user://profiles/_active.json"

## Break ties between profile selections within the same wall-clock second.
var _last_played_usec: int = 0

## Per-profile identity + cosmetics file, written inside each profile's own directory. Kept there
## rather than in the shared _active.json so every profile carries its own username/picture/banner —
## the shared file holds nothing but the pointer, and listing profiles is a directory scan.
const PROFILE_FILE: String = "profile.json"

## Directory names under PROFILES_ROOT that are never profiles. Anything starting with "_" is
## bookkeeping (the _active.json pointer, an _restore_backup_<id> left behind by an import that was
## killed mid-swap), so the scan skips the whole prefix rather than a fixed list. Every temporary
## directory this file creates must therefore be named with the prefix.
const RESERVED_PREFIX: String = "_"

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

## Directory slug of the active profile ("" in the first-run state). This — not the username — is
## what _active.json points at and what get_profile_dir() resolves, so renaming a profile never has
## to move files and two players called "Mara" can coexist.
var _profile_id: String = ""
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

## Per-profile formatting for the username rendered over the banner in every ProfileBar. These
## defaults reproduce the historical bar exactly; older profiles simply inherit them.
const DEFAULT_BANNER_TEXT_COLOR: Color = Color(0.8, 0.8, 0.82)
const DEFAULT_BANNER_TEXT_BORDER_COLOR: Color = Color(0, 0, 0, 0.8)
var _banner_text_font: StringName = &"default"
var _banner_text_color: Color = DEFAULT_BANNER_TEXT_COLOR
var _banner_text_weight: float = 0.0
var _banner_text_border_enabled: bool = true
var _banner_text_border_color: Color = DEFAULT_BANNER_TEXT_BORDER_COLOR
var _banner_text_border_thickness: int = 12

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

## Optional cosmetics supplied by enabled mods. Providers keep mod card identities out of the
## core CardDatabase while allowing their earned art and banners to appear in the shared profile.
## Picture ids use `external:<provider>:<local id>` so they cannot collide with core cards.
var _external_picture_providers: Dictionary = {}
var _external_banner_providers: Dictionary = {}

## Custom player-board colors (Profile → Board tab). When _use_custom_board_colors is true, the
## player's half of the board in Icons & Minions matches is painted with _board_primary_color (the
## fill/primary) and _board_alt_color (the accent/alt) instead of inheriting the active deck's guild
## palette. The opponent's half always keeps its deck-derived guild colors. Off by default so existing
## profiles keep the deck-derived board look until the player opts in. Persisted in _active.json.
const DEFAULT_BOARD_PRIMARY: Color = Color("#2E5C8A")  # muted blue
const DEFAULT_BOARD_ALT: Color = Color("#5FA8D3")      # lighter blue accent
var _board_primary_color: Color = DEFAULT_BOARD_PRIMARY
var _board_alt_color: Color = DEFAULT_BOARD_ALT
var _use_custom_board_colors: bool = false

## Optional art beneath one player's half of an Icons & Minions board. `none` preserves the match's
## procedural parchment/cyber theme. Every authored image uses the same 9:2 player-side ratio.
const DEFAULT_BOARD_BACKGROUND: StringName = &"none"
const BOARD_BACKGROUNDS: Array[Dictionary] = [
	{"id": &"none", "label": "Theme Default", "texture": ""},
	{"id": &"parchment_table", "label": "Parchment Table",
		"texture": "res://assets/board_backgrounds/parchment_table.png"},
	{"id": &"cyber_grid", "label": "Cyber Grid",
		"texture": "res://assets/board_backgrounds/cyber_grid.png",
		"unlock_season": Constants.Season.S27},
]
var _board_background: StringName = DEFAULT_BOARD_BACKGROUND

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
	return _profile_id != "" and DirAccess.dir_exists_absolute(get_profile_dir())

func get_username() -> String:
	return _username

## Directory slug of the active profile, or "" in the first-run state. This is the handle every
## multi-profile API takes (switch_profile, delete_profile, export) — usernames are display text and
## may collide, ids never do.
func get_profile_id() -> String:
	return _profile_id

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


## Rewrites an achievement picture id whose achievement has since been RENAMED
## (AchievementMgr.LEGACY_IDS) — a picture stored as "achievement:sabrina" resolves to
## "achievement:bewitched". Without this the wearer keeps a picture id that no roster entry matches,
## so the picker stops highlighting it as worn and any re-crop override is orphaned. Card ids are
## returned untouched.
func _migrate_picture_id(pic_id: StringName) -> StringName:
	if not is_achievement_picture(pic_id):
		return pic_id
	var old_id: StringName = StringName(str(pic_id).substr(ACHIEVEMENT_PICTURE_PREFIX.length()))
	var new_id: StringName = _sibling("AchievementMgr").migrate_id(old_id)
	return pic_id if new_id == old_id else achievement_picture_id(new_id)

## The raw source texture for a profile-picture id: the achievement photo for an "achievement:<id>"
## id, otherwise the card art for a card_id. Null when nothing resolves (no such card / no art).
## Pair with get_picture_focus() through ArtFocus.make_atlas to render the square the UI shows.
func get_picture_source_texture(pic_id: StringName) -> Texture2D:
	if pic_id == &"":
		return null
	if is_achievement_picture(pic_id):
		var achievement_id: StringName = StringName(str(pic_id).substr(ACHIEVEMENT_PICTURE_PREFIX.length()))
		return _sibling("AchievementMgr").get_icon_texture(achievement_id)
	var external := _external_picture_parts(pic_id)
	if not external.is_empty():
		var provider: Dictionary = _external_picture_providers.get(external.provider, {})
		var resolver: Callable = provider.get("texture", Callable())
		return resolver.call(external.local_id) as Texture2D if resolver.is_valid() else null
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
	if not _external_picture_parts(pic_id).is_empty():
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
	var external := _external_picture_parts(pic_id)
	if not external.is_empty():
		var provider: Dictionary = _external_picture_providers.get(external.provider, {})
		var resolver: Callable = provider.get("focus", Callable())
		return resolver.call(external.local_id) as ArtFocus if resolver.is_valid() else null
	var card: CardDefinition = get_node("/root/CardDatabase").get_card(pic_id)
	return card.art_focus if card != null else null

func register_picture_provider(provider_id: String, entries: Callable, texture: Callable,
		focus: Callable = Callable()) -> void:
	if provider_id.is_empty() or not entries.is_valid() or not texture.is_valid():
		return
	_external_picture_providers[provider_id] = {"entries": entries, "texture": texture, "focus": focus}

func get_external_picture_entries() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for provider_id: String in _external_picture_providers:
		var provider: Dictionary = _external_picture_providers[provider_id]
		var source: Callable = provider.get("entries", Callable())
		if not source.is_valid():
			continue
		for raw: Variant in source.call():
			if not raw is Dictionary or str(raw.get("id", "")).is_empty():
				continue
			var entry: Dictionary = raw.duplicate(true)
			entry["pic_id"] = StringName("external:%s:%s" % [provider_id, str(raw.id)])
			entry.erase("id")
			result.append(entry)
	return result

func _external_picture_parts(pic_id: StringName) -> Dictionary:
	var value := str(pic_id)
	if not value.begins_with("external:"):
		return {}
	var parts := value.split(":", true, 2)
	if parts.size() != 3 or not _external_picture_providers.has(parts[1]):
		return {}
	return {"provider": parts[1], "local_id": parts[2]}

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
	for provider: Dictionary in _external_banner_providers.values():
		var entries: Callable = provider.get("entries", Callable())
		if entries.is_valid():
			all.append_array(entries.call())
	return all

func register_banner_provider(provider_id: String, entries: Callable, unlocked: Callable) -> void:
	if provider_id.is_empty() or not entries.is_valid() or not unlocked.is_valid():
		return
	_external_banner_providers[provider_id] = {"entries": entries, "unlocked": unlocked}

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
	for provider: Dictionary in _external_banner_providers.values():
		var entries: Callable = provider.get("entries", Callable())
		var unlocked: Callable = provider.get("unlocked", Callable())
		if entries.is_valid() and unlocked.is_valid() and entries.call().any(
				func(entry: Dictionary) -> bool: return str(entry.get("id", "")) == str(banner_id)):
			return bool(unlocked.call(banner_id))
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
	return dir_for_id(_profile_id)

func get_profile_path(filename: String) -> String:
	return get_profile_dir() + filename

## The directory ANY profile id resolves to, active or not. The one place the id-to-path mapping
## lives, so the profile list, the export picker and the live managers can never disagree about
## where a profile's files are.
func dir_for_id(profile_id: String) -> String:
	return PROFILES_ROOT + profile_id + "/"

## Directory holding the active profile's Card Editor custom-card mod.
func get_custom_cards_dir() -> String:
	return get_profile_dir() + "_custom_cards/"

# ---------------------------------------------------------------------------
# Profile lifecycle
# ---------------------------------------------------------------------------

## Creates and activates a NEW profile alongside any that already exist, seeding the chosen faction
## starter deck into the collection and resetting currency/decks to a clean slate. Called by the
## splash screen's first-run prompt and by the Profile Manager's "New Profile" action.
##
## The new profile always gets its own directory (_unique_profile_id), so creating a second "Mara"
## can never overwrite the first one's cards, decks or doubloons — the classic single-profile
## failure mode this call used to have.
func create_profile(username: String, starter_deck_path: String) -> void:
	# [PERSIST-DIAG] If this fires on a RELAUNCH (not a deliberate new game), the splash
	# wrongly believed it was first-run — reset_for_new_profile below will overwrite the
	# saved currency.json/collection.json with defaults, erasing the player's progress.
	DebugLog.persist("[PERSIST-DIAG] ProfileMgr.create_profile ENTRY — username='%s' had_profile_before=%s" % [username, str(has_profile())])
	# Any framing edit still sitting on the debounce belongs to the OUTGOING profile — flush it into
	# that profile's file before the active id moves, or it would land in the new profile instead.
	_flush_marker_save()
	_username = username.strip_edges()
	if _username == "":
		_username = "Player"
	_profile_id = _unique_profile_id(_username)
	_profile_picture = &""
	_picture_focus_override = null
	_banner = DEFAULT_BANNER
	_reset_banner_text_style()
	_announced_banners.clear()
	_banner_announce_seeded = false
	_forced_banners.clear()
	_board_primary_color = DEFAULT_BOARD_PRIMARY
	_board_alt_color = DEFAULT_BOARD_ALT
	_use_custom_board_colors = false
	_board_background = DEFAULT_BOARD_BACKGROUND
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
	# Art-theme choices belong to the profile that made them; without this the outgoing profile's
	# per-card themes would be inherited and then written into the new profile's variants file.
	_sibling("CardSkinMgr").reset_for_new_profile()
	_sibling("MatchHistoryMgr").reset_for_new_profile()
	_sibling("IconsTDSaveManager").reset_for_new_profile()
	_reset_mini_game_progress()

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
		if deck_mgr.save_deck(deck) == OK:
			deck_mgr.set_active_deck(StringName(deck.deck_name))

	# The new profile has no custom cards yet; clear any previously-loaded ones.
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader != null and mod_loader.has_method("reload_profile_mod_prefs"):
		mod_loader.reload_profile_mod_prefs()
	if mod_loader != null and mod_loader.has_method("reload_profile_custom_cards"):
		mod_loader.reload_profile_custom_cards()
	_reload_dev_tools_for_profile()

	profile_created.emit(_username)
	profile_list_changed.emit()

# ---------------------------------------------------------------------------
# The profile roster (Profile Manager)
# ---------------------------------------------------------------------------

## Every profile saved on this device, newest-played first with the active one pinned to the front.
##
## Each entry is { id, username, picture, banner, last_played, is_active }. Built by scanning
## PROFILES_ROOT and reading each directory's profile.json, so it costs one small read per profile
## and never disturbs live state — the Profile Manager can describe a profile it is not playing.
## The ACTIVE profile is described from memory instead of from disk, so an unsaved cosmetic change
## (a picture mid-debounce) still shows the value the player just picked.
func list_profiles() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var dir: DirAccess = DirAccess.open(PROFILES_ROOT)
	if dir == null:
		return out
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if dir.current_is_dir() and entry != "." and entry != ".." and not entry.begins_with(RESERVED_PREFIX):
			var info: Dictionary = describe_profile(entry)
			if not info.is_empty():
				out.append(info)
		entry = dir.get_next()
	dir.list_dir_end()
	# Active first, then most recently played. Ties fall back to the username so the order is stable
	# across launches rather than following the filesystem's arbitrary directory order.
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a["is_active"]) != bool(b["is_active"]):
			return bool(a["is_active"])
		if str(a["last_played"]) != str(b["last_played"]):
			return str(a["last_played"]) > str(b["last_played"])
		if int(a["last_played_usec"]) != int(b["last_played_usec"]):
			return int(a["last_played_usec"]) > int(b["last_played_usec"])
		return str(a["username"]).naturalnocasecmp_to(str(b["username"])) < 0)
	return out

## Describes one profile by id without activating it, or {} when the id is not a profile (no
## directory, or a directory with no readable profile.json). Shape matches list_profiles' entries.
func describe_profile(profile_id: String) -> Dictionary:
	if profile_id == "" or not DirAccess.dir_exists_absolute(dir_for_id(profile_id)):
		return {}
	var marker: Dictionary = _read_profile_marker(profile_id)
	if profile_id == _profile_id:
		return {
			"id": _profile_id,
			"username": _username,
			"picture": str(_profile_picture),
			"banner": str(_banner),
			"last_played": marker.get("last_played", ""),
			"last_played_usec": int(marker.get("last_played_usec", 0)),
			"is_active": true,
		}
	if marker.is_empty():
		return {}
	return {
		"id": profile_id,
		# A profile.json with no username (hand-edited, or truncated mid-write) still lists — under
		# its directory id — rather than vanishing from the manager with no way to delete it.
		"username": str(marker.get("username", profile_id)),
		"picture": str(marker.get("picture", "")),
		"banner": str(marker.get("banner", str(DEFAULT_BANNER))),
		"last_played": str(marker.get("last_played", "")),
		"last_played_usec": int(marker.get("last_played_usec", 0)),
		"is_active": false,
	}

## Number of profiles saved on this device.
func profile_count() -> int:
	return list_profiles().size()

## Makes `profile_id` the active profile and re-syncs every manager to its files. Returns false —
## changing nothing — when the id is not a profile on this device; returns true (a no-op) when it is
## already active.
##
## This is a LIVE swap, not a restart: the outgoing profile's pending writes are flushed first, the
## pointer moves, and _resync_managers re-pulls currency/collection/decks/stats/achievements/variants
## plus the custom-card mod from the new directory. Callers should not be mid-match — the Profile
## Manager is only reachable from the menus.
func switch_profile(profile_id: String) -> bool:
	if profile_id == "" or not DirAccess.dir_exists_absolute(dir_for_id(profile_id)):
		return false
	if profile_id == _profile_id:
		return true
	# Flush the outgoing profile's debounced marker write BEFORE the id moves, or it would be
	# written into the incoming profile's file.
	_flush_marker_save()
	var marker: Dictionary = _read_profile_marker(profile_id)
	_profile_id = profile_id
	_username = str(marker.get("username", profile_id))
	_apply_marker_fields(marker)
	# The banner announcer is per-profile: reseed from the incoming profile's unlocks so its earned
	# banners don't replay as popups and a banner it has NOT earned still pops when it does.
	_announced_banners.clear()
	_banner_announce_seeded = false
	_save_active()
	_resync_managers()
	_seed_banner_unlocks()
	profile_switched.emit(_profile_id, _username)
	profile_list_changed.emit()
	return true

## Permanently deletes a profile by id — its cards, decks, doubloons, stats, achievements and custom
## cards. Returns false when the id is not a profile.
##
## Deleting a profile that is NOT active only removes files. Deleting the ACTIVE one hands play to
## the most recently played profile that remains (emitting profile_switched); when it was the last
## profile on the device the game drops back to its first-run state (emitting profile_deleted), which
## is what the splash screen watches for.
func delete_profile(profile_id: String) -> bool:
	if profile_id == "" or not DirAccess.dir_exists_absolute(dir_for_id(profile_id)):
		return false
	# Recovery workers must finish before removing either an active or inactive scope.
	preload("res://shared/persistence/async_session_writer.gd").drain_profile(profile_id, dir_for_id(profile_id))
	var was_active: bool = (profile_id == _profile_id)
	if not was_active:
		_remove_dir_recursive(dir_for_id(profile_id))
		profile_list_changed.emit()
		return true

	# Drop the pending marker write first: it targets the directory about to be removed, and left
	# queued it would recreate a stray profile.json a moment later.
	_marker_save_queued = false
	_remove_dir_recursive(dir_for_id(profile_id))
	_clear_active_state()

	var remaining: Array[Dictionary] = list_profiles()
	if not remaining.is_empty():
		_save_active()
		var adopted: bool = switch_profile(str(remaining[0]["id"]))
		if adopted:
			return true
		# The fallback profile turned out to be unreadable; fall through to first-run rather than
		# leaving the game pointing at nothing.
		_clear_active_state()

	_save_active()
	# Drop all in-memory progress so the next first run starts clean.
	_sibling("CurrencyMgr").reset_for_new_profile(0)
	_sibling("StatsMgr").reset_for_new_profile()
	_sibling("AchievementMgr").reset_for_new_profile()
	_sibling("DeckMgr").reload_for_profile()
	_sibling("CardCollectionMgr").reset_for_new_profile("")
	_sibling("CardSkinMgr").reset_for_new_profile()
	_sibling("MatchHistoryMgr").reset_for_new_profile()
	_sibling("IconsTDSaveManager").reset_for_new_profile()
	_reset_mini_game_progress()
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader != null and mod_loader.has_method("reload_profile_mod_prefs"):
		mod_loader.reload_profile_mod_prefs()
	if mod_loader != null and mod_loader.has_method("reload_profile_custom_cards"):
		mod_loader.reload_profile_custom_cards()
	_reload_dev_tools_for_profile()

	profile_deleted.emit()
	profile_list_changed.emit()
	return true

## Resets the in-memory active-profile state to the first-run blank. Does NOT touch disk or emit —
## callers decide what happens next (adopt another profile, or go first-run).
func _clear_active_state() -> void:
	_profile_id = ""
	_username = ""
	_profile_picture = &""
	_picture_focus_override = null
	_banner = DEFAULT_BANNER
	_reset_banner_text_style()
	_announced_banners.clear()
	_banner_announce_seeded = false
	_forced_banners.clear()
	_board_primary_color = DEFAULT_BOARD_PRIMARY
	_board_alt_color = DEFAULT_BOARD_ALT
	_use_custom_board_colors = false
	_board_background = DEFAULT_BOARD_BACKGROUND

## Re-reads every per-profile file from disk and re-syncs all managers. This is the manual
## recovery path behind the Profile Manager's Refresh: if any manager's startup load was skipped
## (e.g. an autoload-order regression left ProfileMgr unavailable during its _ready), pressing
## Refresh re-pulls the marker (username/picture/banner) plus currency, collection, decks, stats,
## achievements and card variants from the active profile directory and re-broadcasts them to the UI.
## Returns true when a profile was active and reloaded, false in the first-run / no-profile state.
func reload_all_profile_data() -> bool:
	_load_active()
	if not has_profile():
		return false
	_resync_managers()
	return true

## Points every per-profile manager at the active profile directory and re-broadcasts the
## marker-derived visuals. The single body shared by Refresh (same profile, re-read) and
## switch_profile (different profile, re-read) — so the two can never drift apart and leave one
## manager still serving the profile the player just left.
func _resync_managers() -> void:
	_sibling("CurrencyMgr").reload_from_disk()
	_sibling("CardCollectionMgr").reload_from_disk()
	_sibling("DeckMgr").reload_for_profile()
	_sibling("StatsMgr").reload_from_disk()
	_sibling("AchievementMgr").reload_from_disk()
	_sibling("CardSkinMgr").reload_from_disk()
	_sibling("MatchHistoryMgr").reload_from_disk()
	# Custom cards, mod toggles and developer-tool toggles all live inside the profile directory,
	# so they belong to the profile too. Mod toggles are re-applied BEFORE the custom-card pack,
	# which owns its own registration and must land last.
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader != null and mod_loader.has_method("reload_profile_mod_prefs"):
		mod_loader.reload_profile_mod_prefs()
	if mod_loader != null and mod_loader.has_method("reload_profile_custom_cards"):
		mod_loader.reload_profile_custom_cards()
	_reload_dev_tools_for_profile()
	_sibling("IconsTDSaveManager").reload_from_disk()
	_reload_mini_game_progress()
	# Re-broadcast the marker-derived visuals so any open profile UI re-syncs its picture/banner/colors.
	profile_picture_changed.emit(_profile_picture)
	banner_changed.emit(_banner)
	banner_text_style_changed.emit(get_banner_text_style())
	board_colors_changed.emit(_board_primary_color, _board_alt_color, _use_custom_board_colors)
	board_background_changed.emit(_board_background)

## Optional adapters are reached by path so stripped products do not import 3D code.
func _reset_mini_game_progress() -> void:
	for name: String in ["EmpireIconSaveManager", "IconArenaSaveManager", "IconBrawlSaveManager"]:
		var manager: Node = get_node_or_null("/root/" + name)
		if manager != null and manager.has_method("reset_for_new_profile"): manager.reset_for_new_profile()

func _reload_mini_game_progress() -> void:
	for name: String in ["EmpireIconSaveManager", "IconArenaSaveManager", "IconBrawlSaveManager"]:
		var manager: Node = get_node_or_null("/root/" + name)
		if manager != null and manager.has_method("reload_from_disk"): manager.reload_from_disk()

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
# Profile banner name text
# ---------------------------------------------------------------------------

func get_banner_text_style() -> Dictionary:
	return {
		"font": _banner_text_font,
		"font_color": _banner_text_color,
		"font_weight": _banner_text_weight,
		"font_border_enabled": _banner_text_border_enabled,
		"font_border_color": _banner_text_border_color,
		"font_border_thickness": _banner_text_border_thickness,
	}

## Stores a complete banner-name style. UI changes can arrive continuously from a ColorPicker, so
## use the same coalesced marker write as crop dragging instead of writing once per mouse movement.
func set_banner_text_style(style: Dictionary) -> void:
	if not has_profile():
		return
	_banner_text_font = StringName(str(style.get("font", _banner_text_font)))
	if _banner_text_font not in [&"default", &"sans", &"serif", &"mono"]:
		_banner_text_font = &"default"
	_banner_text_color = style.get("font_color", _banner_text_color)
	_banner_text_weight = clampf(float(style.get("font_weight", _banner_text_weight)), 0.0, 1.0)
	_banner_text_border_enabled = bool(style.get("font_border_enabled", _banner_text_border_enabled))
	_banner_text_border_color = style.get("font_border_color", _banner_text_border_color)
	_banner_text_border_thickness = clampi(int(style.get("font_border_thickness", _banner_text_border_thickness)), 0, 32)
	_queue_marker_save()
	banner_text_style_changed.emit(get_banner_text_style())

func _reset_banner_text_style() -> void:
	_banner_text_font = &"default"
	_banner_text_color = DEFAULT_BANNER_TEXT_COLOR
	_banner_text_weight = 0.0
	_banner_text_border_enabled = true
	_banner_text_border_color = DEFAULT_BANNER_TEXT_BORDER_COLOR
	_banner_text_border_thickness = 12

# ---------------------------------------------------------------------------
# Custom board colors
# ---------------------------------------------------------------------------

## The player's chosen primary (fill) board color. Only painted onto the board while the override is
## enabled (use_custom_board_colors); otherwise it is just the value the Board tab remembers.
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

## Board-background roster in display order. Callers should use is_board_background_unlocked before
## selection; the texture paths stay centralized here so network payloads contain only safe ids.
func get_board_backgrounds() -> Array[Dictionary]:
	return BOARD_BACKGROUNDS.duplicate(true)

func get_board_background() -> StringName:
	return _board_background

func is_board_background_unlocked(background_id: StringName) -> bool:
	for entry: Dictionary in BOARD_BACKGROUNDS:
		if entry["id"] != background_id:
			continue
		if not entry.has("unlock_season"):
			return true
		return _sibling("StatsMgr").is_season_unlocked(int(entry["unlock_season"]))
	return false

func get_board_background_texture_path(background_id: StringName = &"") -> String:
	var selected: StringName = _board_background if background_id == &"" else background_id
	for entry: Dictionary in BOARD_BACKGROUNDS:
		if entry["id"] == selected:
			return str(entry.get("texture", ""))
	return ""

## Resolves a roster id to its local texture. Resolution deliberately does not apply the local
## profile's unlock gate: a remote opponent's valid selection must remain visible. Selection is
## still gated by set_board_background. Unknown and `none` ids return null.
func get_board_background_texture(background_id: StringName = &"") -> Texture2D:
	var path := get_board_background_texture_path(background_id)
	return load(path) as Texture2D if not path.is_empty() else null

func set_board_background(background_id: StringName) -> void:
	if not has_profile() or not is_board_background_unlocked(background_id):
		return
	_board_background = background_id
	_save_active()
	board_background_changed.emit(_board_background)

# ---------------------------------------------------------------------------
# _active.json persistence
# ---------------------------------------------------------------------------

## Restores the active profile from disk: the pointer file says WHICH profile, that profile's own
## profile.json says who it is and what it looks like. Falls back to the first-run state whenever the
## pointer names a profile whose directory is gone.
func _load_active() -> void:
	if not FileAccess.file_exists(ACTIVE_FILE):
		# [PERSIST-DIAG] No marker on disk → game correctly treats this as first-run.
		DebugLog.persist("[PERSIST-DIAG] ProfileMgr._load_active — marker ABSENT at '%s' → first-run state" % ProjectSettings.globalize_path(ACTIVE_FILE))
		return
	var pointer: Dictionary = _read_json(ACTIVE_FILE)
	# [PERSIST-DIAG] Raw marker contents actually read back.
	DebugLog.persist("[PERSIST-DIAG] ProfileMgr._load_active raw='%s'" % JSON.stringify(pointer))
	var raw_active: String = str(pointer.get("active", ""))
	if raw_active == "":
		_clear_active_state()
		return

	# A legacy pointer stored the USERNAME here and a current one stores the directory id. _sanitize
	# maps a username to its id and leaves an id untouched, so one call resolves both shapes.
	var candidate_id: String = _sanitize(raw_active)
	var pdir: String = dir_for_id(candidate_id)
	var dir_ok: bool = DirAccess.dir_exists_absolute(pdir)
	# [PERSIST-DIAG] The decisive check: does the profile dir resolve as existing?
	DebugLog.persist("[PERSIST-DIAG] ProfileMgr._load_active — pointer='%s' profile_id='%s' profile_dir='%s' abs='%s' dir_exists_absolute=%s" % [raw_active, candidate_id, pdir, ProjectSettings.globalize_path(pdir), str(dir_ok)])
	if not dir_ok:
		# [PERSIST-DIAG] If this fires when the dir actually exists on disk, it is the bug:
		# the marker is wrongly discarded, has_profile() goes false, saved data is ignored.
		DebugLog.persist("[PERSIST-DIAG] ProfileMgr._load_active — STALE-MARKER GUARD FIRED: clearing active profile (profile_dir reported missing)")
		_clear_active_state()
		return

	_profile_id = candidate_id
	var marker: Dictionary = _read_profile_marker(candidate_id)
	if marker.is_empty():
		marker = _migrate_legacy_marker(candidate_id, raw_active, pointer)
	_username = str(marker.get("username", raw_active))
	_apply_marker_fields(marker)


## Adopts a pre-multi-profile install: the cosmetics used to live inline in the shared _active.json
## and the username was the pointer, so there is no profile.json to read. Writes one from those
## inline fields (and rewrites the pointer to the directory id), then returns the marker so the
## caller can carry on as if it had been there all along. Idempotent — after this runs once the
## profile.json exists and this path is never taken again.
func _migrate_legacy_marker(profile_id: String, legacy_username: String, pointer: Dictionary) -> Dictionary:
	DebugLog.persist("[PERSIST-DIAG] ProfileMgr._migrate_legacy_marker — adopting legacy single-profile install as id='%s'" % profile_id)
	var marker: Dictionary = pointer.duplicate(true)
	marker.erase("active")
	marker["username"] = legacy_username
	_write_profile_marker(profile_id, marker)
	# Rewrite the pointer in its new shape. Done directly rather than through _save_active because
	# the live fields have not been applied yet at this point in the load.
	_write_json(ACTIVE_FILE, {"active": profile_id})
	return marker


## Persists the active profile: the pointer file (which profile is active) and that profile's own
## profile.json (who it is and what it looks like). One call writes both, so the two can never
## disagree about the active profile's identity.
func _save_active() -> void:
	# Any debounced write is satisfied by this one — it serialises the same marker.
	_marker_save_queued = false
	if not _write_json(ACTIVE_FILE, {"active": _profile_id}):
		DebugLog.persist("[PERSIST-DIAG] ProfileMgr._save_active — pointer write FAILED")
		push_warning("ProfileMgr: cannot write '%s'" % ACTIVE_FILE)
		return
	if _profile_id != "":
		var marker: Dictionary = get_marker_snapshot()
		marker["username"] = _username
		marker["last_played"] = Time.get_datetime_string_from_system(true)
		_last_played_usec = maxi(_last_played_usec + 1, int(Time.get_unix_time_from_system() * 1000000.0))
		marker["last_played_usec"] = _last_played_usec
		_write_profile_marker(_profile_id, marker)
	# [PERSIST-DIAG] Confirm the marker that gates next launch was persisted.
	DebugLog.persist("[PERSIST-DIAG] ProfileMgr._save_active — wrote '%s' profile_id='%s' username='%s' file_exists=%s" % [ProjectSettings.globalize_path(ACTIVE_FILE), _profile_id, _username, str(FileAccess.file_exists(ACTIVE_FILE))])


## Reads one profile's profile.json. Returns {} when the profile has none (a legacy install, or a
## directory that is not a profile at all).
func _read_profile_marker(profile_id: String) -> Dictionary:
	return _read_json(dir_for_id(profile_id) + PROFILE_FILE)


func _write_profile_marker(profile_id: String, marker: Dictionary) -> void:
	if profile_id == "":
		return
	DirAccess.make_dir_recursive_absolute(dir_for_id(profile_id))
	if not _write_json(dir_for_id(profile_id) + PROFILE_FILE, marker):
		push_warning("ProfileMgr: cannot write profile marker for '%s'" % profile_id)


## Parses a JSON object file, returning {} for anything missing, unreadable or not an object. Every
## profile read goes through this so a corrupt file degrades to "no data" instead of crashing the
## load — the caller's defaults then apply.
func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	return parsed as Dictionary if parsed is Dictionary else {}


func _write_json(path: String, data: Dictionary) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return true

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
		"banner_text": {
			"font": str(_banner_text_font),
			"font_color": _banner_text_color.to_html(true),
			"font_weight": _banner_text_weight,
			"font_border_enabled": _banner_text_border_enabled,
			"font_border_color": _banner_text_border_color.to_html(true),
			"font_border_thickness": _banner_text_border_thickness,
		},
		"forced_banners": _forced_banners.keys(),
		"board_primary": _board_primary_color.to_html(false),
		"board_alt": _board_alt_color.to_html(false),
		"use_custom_board_colors": _use_custom_board_colors,
		"board_background": str(_board_background),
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
## failing: profiles predating banners get the default bronze, profiles predating the Board tab
## get the default board with the override off.
func _apply_marker_fields(data: Dictionary) -> void:
	_profile_picture = _migrate_picture_id(StringName(str(data.get("picture", ""))))
	_banner = StringName(str(data.get("banner", str(DEFAULT_BANNER))))
	_reset_banner_text_style()
	var text_style: Dictionary = data.get("banner_text", {}) as Dictionary
	_banner_text_font = StringName(str(text_style.get("font", "default")))
	if _banner_text_font not in [&"default", &"sans", &"serif", &"mono"]:
		_banner_text_font = &"default"
	_banner_text_color = _parse_color(str(text_style.get("font_color", DEFAULT_BANNER_TEXT_COLOR.to_html(true))), DEFAULT_BANNER_TEXT_COLOR)
	_banner_text_weight = clampf(float(text_style.get("font_weight", 0.0)), 0.0, 1.0)
	_banner_text_border_enabled = bool(text_style.get("font_border_enabled", true))
	_banner_text_border_color = _parse_color(str(text_style.get("font_border_color", DEFAULT_BANNER_TEXT_BORDER_COLOR.to_html(true))), DEFAULT_BANNER_TEXT_BORDER_COLOR)
	_banner_text_border_thickness = clampi(int(text_style.get("font_border_thickness", 12)), 0, 32)
	_forced_banners.clear()
	for fid: Variant in data.get("forced_banners", []):
		_forced_banners[str(fid)] = true
	_board_primary_color = _parse_color(str(data.get("board_primary", DEFAULT_BOARD_PRIMARY.to_html(false))), DEFAULT_BOARD_PRIMARY)
	_board_alt_color = _parse_color(str(data.get("board_alt", DEFAULT_BOARD_ALT.to_html(false))), DEFAULT_BOARD_ALT)
	_use_custom_board_colors = bool(data.get("use_custom_board_colors", false))
	var restored_background := StringName(str(data.get("board_background", str(DEFAULT_BOARD_BACKGROUND))))
	_board_background = restored_background if BOARD_BACKGROUNDS.any(
		func(entry: Dictionary) -> bool: return entry["id"] == restored_background) \
		else DEFAULT_BOARD_BACKGROUND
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
# Restore (Profile Manager -> Import Profile; see shared/util/profile_archive.gd)
# ---------------------------------------------------------------------------

## The id of the local profile using `username`, or "" when no profile does. Lets the import flow
## offer "replace that one" as well as "add a second profile" when an archive's name is already here.
func find_profile_by_username(username: String) -> String:
	var wanted: String = username.strip_edges().to_lower()
	if wanted == "":
		return ""
	for info: Dictionary in list_profiles():
		if str(info["username"]).strip_edges().to_lower() == wanted:
			return str(info["id"])
	return ""


## The cosmetic marker of ANY profile, active or not, in get_marker_snapshot()'s shape. Used by the
## export path, which must be able to archive a profile the player is not currently playing.
func get_marker_snapshot_for(profile_id: String) -> Dictionary:
	if profile_id == _profile_id:
		var live: Dictionary = get_marker_snapshot()
		live["username"] = _username
		return live
	return _read_profile_marker(profile_id)


## Swaps a profile that ProfileArchive has unpacked into `staged_dir` into place, makes it active,
## and re-syncs every manager. Returns false (leaving everything untouched) if the swap could not be
## completed.
##
## `replace_profile_id` picks the destination: pass an existing id to RESTORE OVER that profile
## (its files are replaced wholesale), or "" to add the archive as a brand-new profile beside the
## ones already here. Adding is the safe default — nothing on the device is overwritten.
##
## The swap is deliberately paranoid, because the failure mode here is destroying a real player's
## save: the existing directory is MOVED ASIDE rather than deleted, the staged copy is moved in, and
## only once that succeeds is the old one removed. If the move in fails, the original is put back.
func adopt_restored_profile(username: String, marker: Dictionary, staged_dir: String, replace_profile_id: String = "") -> bool:
	var name: String = username.strip_edges()
	if name == "" or not DirAccess.dir_exists_absolute(staged_dir):
		return false

	var target_id: String = replace_profile_id
	if target_id == "" or not DirAccess.dir_exists_absolute(dir_for_id(target_id)):
		target_id = _unique_profile_id(name)
	# Imported 3D documents are a copy of the same profile, not a foreign gameplay slot.
	if not _rebind_staged_mini_game_progress(staged_dir, target_id): return false
	var target: String = dir_for_id(target_id)
	# The move-aside copy is a full profile directory, so it MUST sit behind RESERVED_PREFIX: an
	# import killed between the two renames would otherwise leave it enumerable, and the Profile
	# Manager would list a ghost duplicate of the profile being replaced.
	var backup: String = dir_for_id(RESERVED_PREFIX + "restore_backup_" + target_id)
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

	# A pending framing write belongs to the OUTGOING profile's directory; drop it rather than let it
	# land in the profile just restored.
	_marker_save_queued = false
	# Point at the restored profile and re-read everything from the files just moved into place. The
	# archive's marker wins over any profile.json inside it, since the marker is what the exporting
	# device actually had live.
	_profile_id = target_id
	_username = name
	_apply_marker_fields(marker)
	_announced_banners.clear()
	_banner_announce_seeded = false
	_save_active()
	var ok: bool = reload_all_profile_data()
	_seed_banner_unlocks()
	profile_created.emit(_username)
	profile_switched.emit(_profile_id, _username)
	profile_list_changed.emit()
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

## Re-applies the active profile's developer-tool toggles. Reached by node path and guarded by
## has_method for the same reason ModLoader is: DevTools registers AFTER ProfileMgr, so it may not
## exist yet during an early call, and a headless tool can run without it entirely.
func _reload_dev_tools_for_profile() -> void:
	var dev_tools: Node = get_node_or_null("/root/DevTools")
	if dev_tools != null and dev_tools.has_method("reload_for_profile"):
		dev_tools.reload_for_profile()

## Parses a stored hex color string (e.g. "2e5c8a"), returning `fallback` when it isn't a valid
## HTML color so a corrupt or hand-edited marker can never crash the load.
static func _parse_color(text: String, fallback: Color) -> Color:
	return Color.html(text) if Color.html_is_valid(text) else fallback

## Allocates a directory id for a NEW profile: the username's slug, suffixed with the first free
## "_2", "_3", … when that slug is already taken. This is what keeps a second profile called "Mara"
## from moving into the first one's directory and inheriting (then overwriting) its save.
##
## The suffix search is bounded — after PROFILE_ID_ATTEMPTS tries it falls back to a timestamped
## slug, so a pathological profiles directory cannot spin here forever.
func _unique_profile_id(username: String) -> String:
	var base: String = _sanitize(username)
	if not DirAccess.dir_exists_absolute(dir_for_id(base)):
		return base
	for n: int in range(2, PROFILE_ID_ATTEMPTS + 2):
		var candidate: String = "%s_%d" % [base, n]
		if not DirAccess.dir_exists_absolute(dir_for_id(candidate)):
			return candidate
	return "%s_%d" % [base, Time.get_unix_time_from_system()]

## How many "<slug>_N" variants _unique_profile_id tries before falling back to a timestamp.
const PROFILE_ID_ATTEMPTS: int = 999

## Maps a username to a filesystem-safe directory id. Lossy by design (punctuation is dropped, case
## is folded), which is exactly why it only ever SEEDS an id — collisions are resolved by
## _unique_profile_id rather than by trusting the slug to be distinct.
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


func _rebind_staged_mini_game_progress(staged_dir: String, target_id: String) -> bool:
	for name: String in ["EmpireIconSaveManager", "IconArenaSaveManager", "IconBrawlSaveManager", "IconsTDSaveManager"]:
		var manager: Node = get_node_or_null("/root/" + name)
		if manager != null and manager.has_method("rebind_imported_document"):
			if not manager.rebind_imported_document(staged_dir, target_id): return false
	return true
